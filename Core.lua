local addonName, ns = ...
-- NgcFarm_Restocker: an NgcFarm module (NgcFarm window -> Modules -> Restocker, or the module menu)
-- that keeps YOUR list of supplies (Flash Powder, Blinding Powder, reagents...) at a target count.
--  * the list starts EMPTY: nothing is ever added for you. Add an item by dropping it on the page,
--    Shift-clicking its link, or typing its name (an item you carry, see in the bank or at the open
--    vendor, or one the client knows) or ID. Each entry has its own Target.
--  * Take from bank (off unless turned on): while the bank is open the missing pieces are moved
--    from the bank (bank, bank bags or tabs, Reagent Bank and Warband bank where the client has
--    them) into your bags: automatically when the bank opens (Automatically, on by default) or
--    with the Take from bank button. Only while the bank is open; it stops when it closes.
--    Moving uses the plain container functions (pick up / split / put down), one stack at a time,
--    waiting for the game to confirm each move. Nothing protected is called.
--  * Buy at vendors (off unless turned on): at an open vendor the Buy button shows what it will buy
--    and what it costs; only a click on it buys (BuyMerchantItem from that click). Never on its own.
--    Buys up to the target: whole bundles of what the vendor sells, limited by its stock, your gold
--    and your free bag space. Items that cost currency or other items are never bought.
--  * Buying is never held back by the bank: Buy buys everything missing from your bags; what the
--    bank holds is only shown next to it ("in bank: N").
-- Each character has its own list, settings and what the bank held at the last visit
-- (NgcFarmDB.modules.restocker.chars["First-Surname"] / ["Name-Realm"], the NgcFarm module pattern);
-- only the window position is kept for the account.
local R = {VERSION = '1.2.2'}
ns.R = R
_G.NgcFarmRestocker = R

local API = _G.NgcFarmAPI
R.TARGET_MAX, R.TARGET_DEFAULT = 9999, 20
R.STEP_DELAY = .15                 -- seconds between two checks of a bank run
R.MOVE_TIMEOUT = 3                 -- seconds to wait for the bags to show a move or a purchase
R.MAX_FAILS = 2                    -- failed moves of one item before a run gives it up
R.BUY_TIMEOUT = 4

local function trim(s) return type(s) == 'string' and (s:gsub('^%s+', ''):gsub('%s+$', '')) or '' end
local function now() return GetTime and GetTime() or 0 end
local function readable(v) return not (type(issecretvalue) == 'function' and issecretvalue(v)) end
local function num(v) return readable(v) and type(v) == 'number' and v or nil end
R.Trim, R.Now = trim, now
local function say(msg)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage('|cffd9a06bRestocker|r: ' .. msg) end
end
R.Say = say
local function later(delay, fn)
    if C_Timer and C_Timer.After then C_Timer.After(delay, fn) else fn() end
end
R.Later = later

-- Listeners (page, window): what = 'list', 'settings', 'state', 'items', 'result'.
local listeners = {}
function R.OnChange(fn) listeners[#listeners + 1] = fn end
function R.Notify(what)
    for _, fn in ipairs(listeners) do
        local ok, err = pcall(fn, what)
        if not ok then say('|cffff5555' .. tostring(err) .. '|r') end
    end
end

-- A whole number 0..max from text or a number; nil for anything else ("", "-1", "2.5", "x").
function R.ParseCount(v, max)
    if type(v) == 'string' then
        v = trim(v)
        if not v:match('^%d+$') then return nil end
        v = tonumber(v)
    end
    if type(v) ~= 'number' or v ~= v or v < 0 or v ~= math.floor(v) then return nil end
    return math.min(v, max or R.TARGET_MAX)
end

-- Item id from an item link, "item:123" or "123".
function R.ParseItem(text)
    if type(text) == 'number' then text = tostring(text) end
    text = trim(text)
    local id = tonumber(text:match('|Hitem:(%d+)') or text:match('^item:(%d+)') or text:match('^(%d+)$'))
    if id and id > 0 and id < 10000000 then return id end
end

---------------------------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------------------------
local function realm()
    local r = GetNormalizedRealmName and GetNormalizedRealmName()
    if type(r) ~= 'string' or r == '' then r = GetRealmName and GetRealmName() end
    return ((type(r) == 'string' and r or ''):gsub('%s+', ''))
end
-- Who is logged in: "First-Surname" on WoW Forever (no realms; a character has a first name and a
-- surname, unique in the region), "Name-Realm" elsewhere. The same key as NgcFarm_Mailer.
function R.CharKey()
    local name = UnitName and UnitName('player')
    if type(name) ~= 'string' or name == '' or name == UNKNOWNOBJECT then return nil end
    local first, second = name, nil
    if name:find(' ') then first, second = name:match('^(%S+)%s+(.+)$') end
    local function take(s) if not second and type(s) == 'string' and trim(s) ~= '' then second = trim(s) end end
    if UnitFullName then local _, s = UnitFullName('player'); take(s) end
    if UnitName then local _, s = UnitName('player'); take(s) end
    if GetPlayerInfoByGUID and UnitGUID then
        local ok, _, _, _, _, _, _, s = pcall(GetPlayerInfoByGUID, UnitGUID('player'))
        if ok then take(s) end
    end
    local r = realm()
    if second then second = second:gsub('%s+', '') end
    if second == '' or (second and second:lower() == r:lower()) then second = nil end
    return second and (first .. '-' .. second) or (first .. '-' .. r)
end

local cleaned = setmetatable({}, {__mode = 'k'})
local SETTINGS = {'useBank', 'bankAuto', 'useVendor', 'window', 'report'}
local function cleanItems(list)
    local items, seen = {}, {}
    for _, e in ipairs(type(list) == 'table' and list or {}) do
        local id = type(e) == 'table' and tonumber(e.id)
        if id and id > 0 and id == math.floor(id) and not seen[id] then
            seen[id] = true
            items[#items + 1] = {id = id, target = R.ParseCount(e.target) or R.TARGET_DEFAULT}
        end
    end
    return items
end
-- Up to 1.1.1 one list and one set of settings served the whole account. 1.2.0 gives them to the
-- characters: every known character keeps the settings, and the list goes to the characters that
-- have used the bank with it (a saved bank visit). If there is none, m.old keeps both for the first
-- character that logs in.
local function migrate(m)
    local items, given = cleanItems(m.items), false
    local function give(c, withItems)
        for _, k in ipairs(SETTINGS) do if c[k] == nil then c[k] = m[k] end end
        if withItems and c.items == nil then c.items = cleanItems(items); given = true end
    end
    for _, c in pairs(m.chars) do
        if type(c) == 'table' then give(c, c.bankAt ~= nil) end
    end
    if #items > 0 and not given then
        m.old = {items = items}
        for _, k in ipairs(SETTINGS) do m.old[k] = m[k] end
    end
    m.items, m.bankFirst = nil, nil
    for _, k in ipairs(SETTINGS) do m[k] = nil end
end
local function clean(m)
    if type(m.windowPos) ~= 'table' then m.windowPos = {} end
    if type(m.chars) ~= 'table' then m.chars = {} end
    if m.version ~= 2 then migrate(m) end
    m.version = 2
    cleaned[m] = true
end
local function cleanChar(c)
    c.items = cleanItems(c.items)             -- empty unless you added something: no examples
    c.useBank = c.useBank == true             -- Take from bank: off unless turned on
    c.bankAuto = c.bankAuto ~= false          -- ... automatically when the bank opens: on unless turned off
    c.useVendor = c.useVendor == true         -- Buy at vendors: off unless turned on
    c.window = c.window ~= false              -- Show the window at the bank and vendors
    c.report = c.report ~= false              -- a chat line after each run / purchase
    if type(c.bank) ~= 'table' then c.bank = {} end
    cleaned[c] = true
end
function R.ModuleDB()
    local m = API and API.DB and API.DB('restocker') or R._db
    if not m then m = {}; R._db = m end
    if not cleaned[m] then clean(m) end
    return m
end
local scratch = {}                    -- before the character is known
-- The list, the settings and the last bank visit of the character you play.
function R.CharDB()
    local m, key = R.ModuleDB(), R.CharKey()
    local c = scratch
    if key then
        if type(m.chars[key]) ~= 'table' then m.chars[key] = {} end
        c = m.chars[key]
        if m.old then
            for k, v in pairs(m.old) do c[k] = v end
            m.old, cleaned[c] = nil, nil
        end
    end
    if not cleaned[c] then cleanChar(c) end
    return c
end

function R.Items() return R.CharDB().items end
function R.UseBank() return R.CharDB().useBank == true end
function R.BankAuto() return R.CharDB().bankAuto ~= false end
function R.UseVendor() return R.CharDB().useVendor == true end
function R.WindowOn() return R.CharDB().window ~= false end
function R.ReportOn() return R.CharDB().report ~= false end
function R.Active() return R.CharDB().off ~= true end
local function setter(key) return function(on) R.CharDB()[key] = on and true or false; R.Changed('settings') end end
R.SetUseBank, R.SetBankAuto, R.SetUseVendor = setter('useBank'), setter('bankAuto'), setter('useVendor')
R.SetWindow, R.SetReport = setter('window'), setter('report')
function R.SetActive(on) R.CharDB().off = (not on) and true or nil; R.Changed('settings') end

function R.Find(id)
    for i, e in ipairs(R.Items()) do if e.id == id then return i, e end end
end

---------------------------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------------------------
local function itemInfo(id)
    local f = C_Item and C_Item.GetItemInfo or GetItemInfo
    if not f then return nil end
    return f(id)
end
function R.ItemName(id)
    local name = itemInfo(id)
    if not name and C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(id) end
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return readable(name) and name or nil
end
function R.ItemLabel(id) return R.ItemName(id) or ('item ' .. id) end
-- Pieces per stack; nil while the item data is not loaded.
function R.StackSize(id)
    local n
    if C_Item and C_Item.GetItemMaxStackSizeByID then n = num(C_Item.GetItemMaxStackSizeByID(id)) end
    if not n then n = num(select(8, itemInfo(id))) end
    if n and n >= 1 then return n end
end
-- May go into the Reagent Bag: crafting reagents only (what the game itself allows there).
function R.IsReagent(id) return select(17, itemInfo(id)) == true end
local function itemKnown(id)
    if C_Item and C_Item.GetItemInfoInstant then return C_Item.GetItemInfoInstant(id) ~= nil end
    if GetItemInfoInstant then return GetItemInfoInstant(id) ~= nil end
    return true
end
local function linkName(link) return type(link) == 'string' and readable(link) and link:match('%[(.-)%]') or nil end

-- An item from what you typed: link, "item:123", ID, or a name. A name is found in the item data
-- the client has, in your bags, in the bank (open) and at the open vendor. nil, reason otherwise.
function R.Resolve(input)
    if type(input) == 'number' then return R.ParseItem(input) end
    local text = trim(input)
    if text == '' then return nil, 'Type an item name, link or ID, or drop an item here.' end
    local id = R.ParseItem(text)
    if id then return id end
    local want = text:lower():gsub('^%[', ''):gsub('%]$', '')
    local _, link = itemInfo(text)
    id = link and R.ParseItem(link)
    if id then return id end
    local function scan(stacks)
        for _, st in ipairs(stacks or {}) do
            local n = linkName(st.link) or R.ItemName(st.id)
            if n and n:lower() == want then return st.id end
        end
    end
    id = scan(R.ScanBags().stacks)
    if not id and R.bankOpen then id = scan(R.ScanBank().stacks) end
    if not id and R.merchantOpen then
        for _, o in pairs(R.MerchantOffers()) do
            if o.name and o.name:lower() == want then id = o.id; break end
        end
    end
    if id then return id end
    return nil, ('"%s" not found. Drop the item here, Shift-click its link, or use its ID.'):format(text)
end

-- Add an entry. Returns ok, id or error text, existed (already listed: it is selected).
function R.Add(input, target)
    local id, why = R.Resolve(input)
    if not id then return false, why or 'Use an item name, link or ID.' end
    local t = target == nil and R.TARGET_DEFAULT or R.ParseCount(target)
    if not t then return false, ('Target: a whole number, 0 to %d.'):format(R.TARGET_MAX) end
    if R.Find(id) then R.selected = id; R.Notify('list'); return true, id, true end
    if not itemKnown(id) then return false, 'Unknown item ID ' .. id .. '.' end
    local items = R.Items()
    items[#items + 1] = {id = id, target = t}
    R.selected = id
    R.Changed('list')
    return true, id, false
end
function R.Remove(id)
    local i = R.Find(id)
    if not i then return false end
    table.remove(R.Items(), i)
    if R.selected == id then R.selected = nil end
    R.Changed('list')
    return true
end
function R.SetTarget(id, value)
    local _, e = R.Find(id)
    local t = R.ParseCount(value)
    if not (e and t) then return false end
    e.target = t
    R.Changed('list')
    return true
end
function R.Move(id, delta)
    local items, i = R.Items(), R.Find(id)
    local j = i and i + delta
    if not (j and j >= 1 and j <= #items) then return false end
    items[i], items[j] = items[j], items[i]
    R.Changed('list')
    return true
end

---------------------------------------------------------------------------------------------
-- Bags (what you carry): backpack, bags and the Reagent Bag. Profession and soul bags count for
-- the pieces you carry and take only the items the game lets in.
---------------------------------------------------------------------------------------------
local function constant(key, global)
    local c = type(Constants) == 'table' and type(Constants.InventoryConstants) == 'table' and Constants.InventoryConstants[key]
    if type(c) == 'number' then return c end
    local g = _G[global]
    return type(g) == 'number' and g or nil
end
local function bagIndex(key)
    local e = type(Enum) == 'table' and type(Enum.BagIndex) == 'table' and Enum.BagIndex[key]
    return type(e) == 'number' and e or nil
end
local function numSlots(bag)
    local n
    if C_Container and C_Container.GetContainerNumSlots then n = C_Container.GetContainerNumSlots(bag)
    elseif GetContainerNumSlots then n = GetContainerNumSlots(bag) end
    return num(n) or 0
end
local function bagFamily(bag)
    local _, family
    if C_Container and C_Container.GetContainerNumFreeSlots then _, family = C_Container.GetContainerNumFreeSlots(bag)
    elseif GetContainerNumFreeSlots then _, family = GetContainerNumFreeSlots(bag) end
    return num(family) or 0
end
local function slotInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local i = C_Container.GetContainerItemInfo(bag, slot)
        if not i then return nil end
        return {id = i.itemID, count = i.stackCount or 1, locked = i.isLocked and true or false, link = i.hyperlink}
    end
    if GetContainerItemInfo then
        local icon, count, locked, _, _, _, link, _, _, itemID = GetContainerItemInfo(bag, slot)
        if not (icon or link) then return nil end
        return {id = itemID or (link and tonumber(link:match('item:(%d+)'))), count = count or 1, locked = locked and true or false, link = link}
    end
end
function R.CarriedBags()
    local list, isReagent = {}, {}
    local first = bagIndex('ReagentBag')
    local reagent = {}
    if first then
        for i = 0, (constant('NumReagentBagSlots', 'NUM_REAGENTBAG_SLOTS') or 1) - 1 do reagent[#reagent + 1] = first + i; isReagent[first + i] = true end
    end
    local backpack = bagIndex('Backpack') or (type(BACKPACK_CONTAINER) == 'number' and BACKPACK_CONTAINER) or 0
    for id = backpack, backpack + (constant('NumBagSlots', 'NUM_BAG_SLOTS') or 4) do
        if not isReagent[id] then list[#list + 1] = {bag = id} end
    end
    for _, id in ipairs(reagent) do list[#list + 1] = {bag = id, reagent = true} end
    return list
end

-- scan = {stacks = {{bag, slot, id, count, locked, link, box}}, totals[id], empty = {{bag, slot, box}},
--   boxes = {{bag, family, reagent, kind}}, unreadable}
local function scanBoxes(boxes)
    local s = {stacks = {}, totals = {}, empty = {}, boxes = {}, locked = {}}
    for _, b in ipairs(boxes) do
        local n = numSlots(b.bag)
        if n > 0 then
            local box = {bag = b.bag, reagent = b.reagent, kind = b.kind, family = b.reagent and 0 or bagFamily(b.bag)}
            s.boxes[#s.boxes + 1] = box
            for slot = 1, n do
                local info = slotInfo(b.bag, slot)
                if not info then
                    s.empty[#s.empty + 1] = {bag = b.bag, slot = slot, box = box}
                elseif not (readable(info.id) and readable(info.count)) then
                    s.unreadable = true
                elseif info.id then
                    local st = {bag = b.bag, slot = slot, id = info.id, count = info.count, locked = info.locked, link = info.link, box = box}
                    s.stacks[#s.stacks + 1] = st
                    s.totals[st.id] = (s.totals[st.id] or 0) + st.count
                    if st.locked then s.locked[st.id] = true end
                end
            end
        end
    end
    return s
end
function R.ScanBags() return scanBoxes(R.CarriedBags()) end

-- Can this bag hold the item? Ordinary bags: anything. Reagent Bag: crafting reagents.
-- Profession / soul bags: what their family takes (GetItemFamily).
local function fits(box, id)
    if box.reagent then return R.IsReagent(id) end
    if (box.family or 0) == 0 then return true end
    local fam = GetItemFamily and num(GetItemFamily(id))
    return fam ~= nil and bit ~= nil and bit.band(fam, box.family) ~= 0
end
R.Fits = fits

-- Room for an item in your bags: partial stacks of it first, then free slots it may go into
-- (special bags first: they keep ordinary slots free). taken = {["bag:slot"] = true} empty slots
-- already promised to other items (buying several items at once).
function R.Room(scan, id, stack, taken)
    local partial, slots = 0, {}
    for _, st in ipairs(scan.stacks) do
        if st.id == id and not st.locked and fits(st.box, id) and st.count < stack then partial = partial + stack - st.count end
    end
    for pass = 1, 2 do
        for _, e in ipairs(scan.empty) do
            local special = e.box.reagent or (e.box.family or 0) ~= 0
            if (pass == 1) == special and not (taken and taken[e.bag .. ':' .. e.slot]) and fits(e.box, id) then slots[#slots + 1] = e end
        end
    end
    return partial + #slots * stack, partial, slots
end
-- Where one move (bank -> bags) puts its pieces: a partial stack of the item, else a free slot.
function R.FindDest(scan, id, stack)
    for _, st in ipairs(scan.stacks) do
        if st.id == id and not st.locked and fits(st.box, id) and st.count < stack then
            return {bag = st.bag, slot = st.slot, room = stack - st.count}
        end
    end
    local _, _, slots = R.Room(scan, id, stack)
    if slots[1] then return {bag = slots[1].bag, slot = slots[1].slot, room = stack} end
end

---------------------------------------------------------------------------------------------
-- Bank: read only while it is open. Character bank (main slots + bank bags, or bank tabs),
-- Reagent Bank and Warband (account) bank, whichever the client has.
---------------------------------------------------------------------------------------------
R.bankOpen, R.merchantOpen = false, false
function R.BankBags()
    local list, seen = {}, {}
    local function add(id, kind)
        if type(id) == 'number' and not seen[id] and numSlots(id) > 0 then seen[id] = true; list[#list + 1] = {bag = id, kind = kind} end
    end
    local BT = type(Enum) == 'table' and type(Enum.BankType) == 'table' and Enum.BankType or nil
    if C_Bank and C_Bank.FetchPurchasedBankTabIDs and BT then
        for _, t in ipairs({{BT.Character, 'bank'}, {BT.Account, 'warband'}}) do
            local usable = true
            if t[1] ~= nil and C_Bank.CanUseBank then local ok, v = pcall(C_Bank.CanUseBank, t[1]); usable = not ok or v ~= false end
            if t[1] ~= nil and usable then
                local ok, ids = pcall(C_Bank.FetchPurchasedBankTabIDs, t[1])
                if ok and type(ids) == 'table' then for _, id in ipairs(ids) do add(id, t[2]) end end
            end
        end
    end
    add(bagIndex('Bank') or (type(BANK_CONTAINER) == 'number' and BANK_CONTAINER) or -1, 'bank')
    local bankBags = constant('NumBankBagSlots', 'NUM_BANKBAGSLOTS')
    if bankBags then
        local offset = type(ITEM_INVENTORY_BANK_BAG_OFFSET) == 'number' and ITEM_INVENTORY_BANK_BAG_OFFSET
            or ((constant('NumBagSlots', 'NUM_BAG_SLOTS') or 4) + (constant('NumReagentBagSlots', 'NUM_REAGENTBAG_SLOTS') or 0))
        for i = offset + 1, offset + bankBags do add(i, 'bank') end
    end
    local unlocked = not IsReagentBankUnlocked or IsReagentBankUnlocked() ~= false
    if unlocked then add(bagIndex('Reagentbank') or (type(REAGENTBANK_CONTAINER) == 'number' and REAGENTBANK_CONTAINER) or nil, 'reagent') end
    return list
end
function R.ScanBank()
    if not R.bankOpen then return {stacks = {}, totals = {}, empty = {}, boxes = {}, locked = {}} end
    return scanBoxes(R.BankBags())
end
R.BANK_NAMES = {bank = 'Bank', reagent = 'Reagent Bank', warband = 'Warband bank'}

-- Remember what the bank held of the listed items (shown while the bank is closed).
function R.RememberBank(scan)
    local c = R.CharDB()
    scan = scan or R.ScanBank()
    if scan.unreadable then return end
    local seen = {}
    for _, e in ipairs(R.Items()) do seen[e.id] = scan.totals[e.id] or 0 end
    c.bank, c.bankAt = seen, time and time() or nil
end
-- Pieces in the bank: live while it is open, else what it held at your last visit, else what the
-- game counts (GetItemCount with the bank). nil = unknown.
function R.BankCount(id, bankScan)
    if R.bankOpen then return ((bankScan or R.ScanBank()).totals[id] or 0), 'live' end
    local c = R.CharDB()
    if c.bank and c.bank[id] ~= nil then return c.bank[id], 'seen' end
    local f = C_Item and C_Item.GetItemCount or GetItemCount
    if f then
        local all, carried = num(f(id, true, false, true)), num(f(id))
        if all and carried then return math.max(0, all - carried), 'count' end
    end
end

---------------------------------------------------------------------------------------------
-- Vendor: what the open vendor sells of your list.
-- offer = {index, id, name, price (for one bundle), bundle (pieces per purchase), available
--   (bundles in stock, -1 unlimited), purchasable, extended (costs currency / items), maxStack}
---------------------------------------------------------------------------------------------
function R.MerchantOffers()
    local out = {}
    if not R.merchantOpen or not GetMerchantNumItems then return out end
    for i = 1, num(GetMerchantNumItems()) or 0 do
        local id = GetMerchantItemID and num(GetMerchantItemID(i))
        if not id and GetMerchantItemLink then id = R.ParseItem(GetMerchantItemLink(i) or '') end
        local o
        if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
            local info = C_MerchantFrame.GetItemInfo(i)
            if type(info) == 'table' then
                o = {name = info.name, price = num(info.price), bundle = num(info.stackCount), available = num(info.numAvailable),
                    purchasable = info.isPurchasable, extended = info.hasExtendedCost == true or info.currencyID ~= nil}
            end
        end
        if not o and GetMerchantItemInfo then
            local name, _, price, quantity, available, purchasable, _, extended = GetMerchantItemInfo(i)
            o = {name = name, price = num(price), bundle = num(quantity), available = num(available), purchasable = purchasable,
                extended = extended == true}
        end
        if id and o then
            o.index, o.id = i, id
            o.name = readable(o.name) and o.name or nil
            o.bundle = math.max(1, o.bundle or 1)
            o.available = o.available or -1
            o.purchasable = o.purchasable ~= false
            o.maxStack = GetMerchantItemMaxStack and num(GetMerchantItemMaxStack(i)) or o.bundle
            local old = out[id]
            if not old or (old.extended and not o.extended) then out[id] = o end
        end
    end
    return out
end

---------------------------------------------------------------------------------------------
-- The plan: one row per listed item, for the page, the window, Take from bank and Buy.
-- row = {id, target, bags, bank, bankFrom ('live'|'seen'|'count'), missing, fromBank (Take from bank
--   would move), need (left to buy = missing: the bank never holds back buying), offer, buy (pieces the Buy button buys), cost, note, notes{}}
---------------------------------------------------------------------------------------------
R.NOTES = {
    stocked = 'Stocked',
    notInBank = 'Not in your bank',
    bankShort = 'Bank has only part of it',
    notSold = 'Not sold by this vendor',
    currency = 'Costs currency or items: buy it yourself',
    unavailable = 'This vendor will not sell it to you',
    stock = 'Vendor stock too low',
    gold = 'Not enough gold',
    space = 'Not enough bag space',
    loading = 'Item data loading',
    noVendor = 'No vendor open',
    off = 'Turn on Buy at vendors',
    target = 'Target 0',
}
function R.Money() return GetMoney and num(GetMoney()) or 0 end

function R.Plan(bags, offers)
    bags = bags or R.ScanBags()
    offers = offers or R.MerchantOffers()
    local useBank = R.UseBank()
    local money, taken, rows = R.Money(), {}, {}
    local bankScan = R.bankOpen and R.ScanBank() or nil
    local plan = {rows = rows, bags = bags, buyCount = 0, cost = 0, missing = 0, bankable = 0, money = money}
    for _, e in ipairs(R.Items()) do
        local have = bags.totals[e.id] or 0
        local bank, from = R.BankCount(e.id, bankScan)
        local row = {id = e.id, target = e.target, bags = have, bank = bank, bankFrom = from, notes = {},
            missing = math.max(0, e.target - have), buy = 0, cost = 0, offer = offers[e.id]}
        row.fromBank = (useBank and bank) and math.min(row.missing, bank) or 0
        row.need = row.missing
        plan.missing = plan.missing + row.missing
        plan.bankable = plan.bankable + row.fromBank
        local o = row.offer
        if row.missing > 0 and R.merchantOpen and row.need > 0 then
            local stack = R.StackSize(e.id)
            if not o then row.notes[#row.notes + 1] = 'notSold'
            elseif o.extended or not o.price then row.notes[#row.notes + 1] = 'currency'
            elseif not o.purchasable then row.notes[#row.notes + 1] = 'unavailable'
            elseif not stack then row.notes[#row.notes + 1] = 'loading'
            else
                -- whole bundles up to the target (a bundle may go a few pieces over it)
                local want = math.ceil(row.need / o.bundle)
                local n = want
                if o.available >= 0 and n > o.available then n = o.available; row.notes[#row.notes + 1] = 'stock' end
                local cap = R.Room(bags, e.id, stack, taken)
                if n * o.bundle > cap then n = math.floor(cap / o.bundle); row.notes[#row.notes + 1] = 'space' end
                local left = money - plan.cost
                if n * o.price > left then n = math.floor(left / o.price); row.notes[#row.notes + 1] = 'gold' end
                n = math.max(0, n)
                row.buy, row.cost = n * o.bundle, n * o.price
                if row.buy > 0 then
                    -- promise the free slots these pieces take
                    local _, partial, slots = R.Room(bags, e.id, stack, taken)
                    local rest = math.max(0, row.buy - partial)
                    for k = 1, math.ceil(rest / stack) do local s = slots[k]; if s then taken[s.bag .. ':' .. s.slot] = true end end
                end
                plan.buyCount, plan.cost = plan.buyCount + row.buy, plan.cost + row.cost
            end
        end
        if e.target == 0 then row.note = 'target'
        elseif row.missing == 0 then row.note = 'stocked'
        elseif row.notes[1] then row.note = row.notes[1]
        elseif useBank and row.bank == 0 and row.need > 0 and not R.merchantOpen then row.note = 'notInBank'
        end
        rows[#rows + 1] = row
    end
    return plan
end
function R.NoteText(key) return R.NOTES[key] or key end

---------------------------------------------------------------------------------------------
-- Take from bank. Only while the bank is open; started by opening the bank (Automatically) or by
-- the button. One move at a time: pick up the stack (or split off the pieces needed), put it on a
-- partial stack of the item or in a free slot, then wait until the bags show it.
---------------------------------------------------------------------------------------------
local function pickup(bag, slot)
    if C_Container and C_Container.PickupContainerItem then return C_Container.PickupContainerItem(bag, slot) end
    if PickupContainerItem then return PickupContainerItem(bag, slot) end
end
local function split(bag, slot, n)
    if C_Container and C_Container.SplitContainerItem then return C_Container.SplitContainerItem(bag, slot, n) end
    if SplitContainerItem then return SplitContainerItem(bag, slot, n) end
end
local function cursorBusy()
    if CursorHasItem and CursorHasItem() then return true end
    local kind = GetCursorInfo and GetCursorInfo()
    return kind ~= nil
end

function R.TakeFromBank(auto)
    if not R.UseBank() then return false, 'Turn on Take from bank first.' end
    if not R.bankOpen then return false, 'Open your bank first.' end
    if #R.Items() == 0 then return false, 'Your list is empty.' end
    if auto and not R.Active() then return false, 'Restocker is off on this character.' end
    if R.bankRun then return false, 'Already taking items from the bank.' end
    R.bankRun = {moved = {}, notes = {}, fails = {}, started = now(), auto = auto}
    R.Notify('state')
    R.BankStep()
    return true
end
local function queue()
    local run = R.bankRun
    if not run or run.queued then return end
    run.queued = true
    later(R.STEP_DELAY, function() if R.bankRun == run then run.queued = nil; R.BankStep() end end)
end
function R.BankStep()
    local run = R.bankRun
    if not run then return end
    if not R.bankOpen then return R.FinishBank('closed') end
    local t = now()
    local bags = R.ScanBags()
    local w = run.wait
    if w then
        if (bags.totals[w.id] or 0) >= w.expect then
            run.moved[w.id] = (run.moved[w.id] or 0) + w.amount
            run.fails[w.id], run.wait = 0, nil
        elseif t - w.at > R.MOVE_TIMEOUT then
            if cursorBusy() and ClearCursor then ClearCursor() end
            run.fails[w.id], run.wait = (run.fails[w.id] or 0) + 1, nil
            if run.fails[w.id] >= R.MAX_FAILS then run.notes[w.id] = 'failed' end
        else
            return queue()
        end
    end
    if cursorBusy() then
        run.cursorAt = run.cursorAt or t
        if t - run.cursorAt > R.MOVE_TIMEOUT then return R.FinishBank('cursor') end
        return queue()
    end
    run.cursorAt = nil
    local bank = R.ScanBank()
    if bank.unreadable or bags.unreadable then return R.FinishBank('unreadable') end
    for _, e in ipairs(R.Items()) do
        local need = e.target - (bags.totals[e.id] or 0)
        if need > 0 and not run.notes[e.id] then
            -- the smallest stack that covers the need (no split), else the largest
            local src
            for _, st in ipairs(bank.stacks) do
                if st.id == e.id and not st.locked then
                    if st.count >= need then
                        if not src or src.count < need or st.count < src.count then src = st end
                    elseif not src or (src.count < need and st.count > src.count) then src = st end
                end
            end
            if not src then
                if bank.locked[e.id] then return queue() end
                run.notes[e.id] = (run.moved[e.id] or 0) > 0 and 'bankShort' or 'notInBank'
            else
                local stack = R.StackSize(e.id)
                local dst = stack and R.FindDest(bags, e.id, stack)
                if not stack then
                    run.notes[e.id] = 'loading'
                elseif not dst then
                    run.notes[e.id] = 'space'
                else
                    local amount = math.min(need, src.count, dst.room)
                    if amount < src.count then split(src.bag, src.slot, amount) else pickup(src.bag, src.slot) end
                    pickup(dst.bag, dst.slot)
                    if cursorBusy() and ClearCursor then ClearCursor() end   -- not placed: back to the bank slot
                    run.wait = {id = e.id, amount = amount, expect = (bags.totals[e.id] or 0) + amount, at = t}
                    return queue()
                end
            end
        end
    end
    R.FinishBank('done')
end
R.BANK_END = {done = 'Done', closed = 'Bank closed: stopped', cursor = 'Your cursor holds an item: stopped',
    unreadable = 'The game does not show the bags now'}
R.NOTES.failed = 'The game did not move it'

-- Summary lines of a bank run or a purchase: "Flash Powder +12 (8 missing: Not in your bank)".
function R.ResultLines(res)
    local lines = {}
    for _, e in ipairs(R.Items()) do
        local got, note = res.moved[e.id] or 0, res.notes[e.id]
        if got > 0 or note then
            local left = res.left and res.left[e.id]
            local s = ('%s +%d'):format(R.ItemLabel(e.id), got)
            if note then s = s .. (' (%s%s)'):format(left and left > 0 and (left .. ' missing: ') or '', R.NoteText(note)) end
            lines[#lines + 1] = s
        end
    end
    return lines
end
function R.FinishBank(reason)
    local run = R.bankRun
    if not run then return end
    R.bankRun = nil
    if cursorBusy() and ClearCursor and run.wait then ClearCursor() end
    local bags = R.ScanBags()
    run.left = {}
    for _, e in ipairs(R.Items()) do run.left[e.id] = math.max(0, e.target - (bags.totals[e.id] or 0)) end
    run.reason, run.kind, run.finished = reason, 'bank', now()
    local moved = 0
    for _, n in pairs(run.moved) do moved = moved + n end
    run.total = moved
    R.last = run
    if R.bankOpen then R.RememberBank() end
    if R.ReportOn() and (moved > 0 or next(run.notes) or reason ~= 'done') then
        local lines = R.ResultLines(run)
        local head = moved > 0 and ('Took %d piece%s from the bank'):format(moved, moved == 1 and '' or 's') or 'Nothing taken from the bank'
        if reason ~= 'done' then head = head .. ' - ' .. (R.BANK_END[reason] or reason) end
        say(head .. (lines[1] and (': ' .. table.concat(lines, ', ')) or '.'))
    end
    R.Notify('result')
    R.Notify('state')
end

---------------------------------------------------------------------------------------------
-- Buy at the open vendor: only from the click on Buy (the page or the window).
---------------------------------------------------------------------------------------------
function R.BuyPlan()
    if not R.UseVendor() then return false, 'Turn on Buy at vendors first.' end
    if not R.merchantOpen then return false, 'Talk to a vendor first.' end
    if #R.Items() == 0 then return false, 'Your list is empty.' end
    if R.pendingBuy then return false, 'Still buying: wait a moment.' end
    if cursorBusy() then return false, 'Your cursor holds an item.' end
    local bags = R.ScanBags()
    local plan = R.Plan(bags)
    if plan.buyCount == 0 then
        local why
        for _, row in ipairs(plan.rows) do if row.need > 0 and row.notes[1] then why = R.NoteText(row.notes[1]) .. ': ' .. R.ItemLabel(row.id); break end end
        return false, why or (plan.missing == 0 and 'Everything is stocked.' or 'Nothing to buy here.')
    end
    return plan
end
function R.BuyMissing()
    local plan, why = R.BuyPlan()
    if not plan then return false, why end
    local bags = plan.bags
    local res = {moved = {}, notes = {}, expect = {}, bought = {}, kind = 'buy', cost = plan.cost, at = now()}
    for _, row in ipairs(plan.rows) do
        if row.buy > 0 then
            local o = row.offer
            local per = math.max(o.bundle, math.floor((o.maxStack or o.bundle) / o.bundle) * o.bundle)
            local left = row.buy
            while left > 0 do
                local q = math.min(left, per)
                BuyMerchantItem(o.index, q)
                left = left - q
            end
            res.bought[row.id] = row.buy
            res.expect[row.id] = (bags.totals[row.id] or 0) + row.buy
        end
        if row.need > row.buy and row.notes[1] then res.notes[row.id] = row.notes[1] end
    end
    R.pendingBuy = res
    R.Notify('state')
    later(R.BUY_TIMEOUT, function() if R.pendingBuy == res then R.FinishBuy(true) end end)
    return true
end
function R.CheckBuy()
    local res = R.pendingBuy
    if not res then return end
    local bags = R.ScanBags()
    for id, n in pairs(res.expect) do if (bags.totals[id] or 0) < n then return end end
    R.FinishBuy(false)
end
function R.FinishBuy(timedOut)
    local res = R.pendingBuy
    if not res then return end
    R.pendingBuy = nil
    local bags = R.ScanBags()
    local total = 0
    for id, n in pairs(res.bought) do
        local got = math.max(0, math.min(n, (bags.totals[id] or 0) - (res.expect[id] - n)))
        res.moved[id] = got
        total = total + got
        if got < n and not res.notes[id] then res.notes[id] = 'refused' end
    end
    res.left = {}
    for _, e in ipairs(R.Items()) do res.left[e.id] = math.max(0, e.target - (bags.totals[e.id] or 0)) end
    res.total, res.finished, res.timedOut = total, now(), timedOut
    R.last = res
    if R.ReportOn() then
        local lines = R.ResultLines(res)
        local head = total > 0 and ('Bought %d piece%s for %s'):format(total, total == 1 and '' or 's', R.MoneyText(res.cost))
            or 'Nothing bought'
        say(head .. (lines[1] and (': ' .. table.concat(lines, ', ')) or '.'))
    end
    R.Notify('result')
    R.Notify('state')
end
R.NOTES.refused = 'The vendor did not sell all of it'

function R.MoneyText(c)
    if type(c) ~= 'number' then return '—' end
    if API and API.Money then return API.Money(c) end
    c = math.floor(c + .5)
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return ('%dg %ds %dc'):format(g, s, cc) end
    if s > 0 then return ('%ds %dc'):format(s, cc) end
    return ('%dc'):format(cc)
end

function R.Changed(what) R.Notify(what) end

---------------------------------------------------------------------------------------------
-- Events: bank and vendor open / close (also the interaction manager events of newer clients),
-- bag changes. Nothing here buys.
---------------------------------------------------------------------------------------------
local function interactionKind(kind)
    local P = type(Enum) == 'table' and Enum.PlayerInteractionType
    if type(P) ~= 'table' then return nil end
    if kind == P.Banker or (P.AccountBanker and kind == P.AccountBanker) or (P.CharacterBanker and kind == P.CharacterBanker) then return 'bank' end
    if kind == P.Merchant then return 'merchant' end
end
function R.SetBankOpen(open)
    open = open and true or false
    if R.bankOpen == open then return end
    R.bankOpen = open
    if open then
        -- the bank's contents arrive with the frame; give the client a moment, then remember and
        -- (Automatically) take what is missing
        later(.4, function()
            if not R.bankOpen then return end
            R.RememberBank()
            if R.UseBank() and R.BankAuto() and R.Active() and #R.Items() > 0 then
                local plan = R.Plan()
                if plan.bankable > 0 then R.TakeFromBank(true) end
            end
            R.Notify('state')
        end)
    elseif R.bankRun then
        R.FinishBank('closed')
    end
    R.Notify('bank')
    R.Notify('state')
end
function R.SetMerchantOpen(open)
    open = open and true or false
    if R.merchantOpen == open then return end
    R.merchantOpen = open
    R.Notify('merchant')
    R.Notify('state')
end

local events = CreateFrame('Frame')
for _, e in ipairs({'PLAYER_LOGIN', 'BANKFRAME_OPENED', 'BANKFRAME_CLOSED', 'MERCHANT_SHOW', 'MERCHANT_CLOSED', 'MERCHANT_UPDATE',
        'PLAYER_INTERACTION_MANAGER_FRAME_SHOW', 'PLAYER_INTERACTION_MANAGER_FRAME_HIDE', 'BAG_UPDATE_DELAYED',
        'PLAYERBANKSLOTS_CHANGED', 'PLAYERREAGENTBANKSLOTS_CHANGED', 'ITEM_LOCK_CHANGED', 'PLAYER_MONEY', 'GET_ITEM_INFO_RECEIVED'}) do
    pcall(events.RegisterEvent, events, e)
end
local soonPending
local function soon()
    if soonPending then return end
    soonPending = true
    later(.1, function() soonPending = nil; R.Notify('state') end)
end
events:SetScript('OnEvent', function(_, event, a1)
    if event == 'PLAYER_LOGIN' then
        R.loaded = true
        R.ModuleDB()
        R.Notify('state')
    elseif event == 'BANKFRAME_OPENED' then R.SetBankOpen(true)
    elseif event == 'BANKFRAME_CLOSED' then R.SetBankOpen(false)
    elseif event == 'MERCHANT_SHOW' then R.SetMerchantOpen(true)
    elseif event == 'MERCHANT_CLOSED' then R.SetMerchantOpen(false)
    elseif event == 'PLAYER_INTERACTION_MANAGER_FRAME_SHOW' or event == 'PLAYER_INTERACTION_MANAGER_FRAME_HIDE' then
        local k = interactionKind(a1)
        local open = event == 'PLAYER_INTERACTION_MANAGER_FRAME_SHOW'
        if k == 'bank' then R.SetBankOpen(open) elseif k == 'merchant' then R.SetMerchantOpen(open) end
    elseif event == 'BAG_UPDATE_DELAYED' then
        if R.bankRun then R.BankStep() end
        if R.pendingBuy then R.CheckBuy() end
        soon()
    elseif event == 'ITEM_LOCK_CHANGED' then
        if R.bankRun then queue() end
    elseif event == 'PLAYERBANKSLOTS_CHANGED' or event == 'PLAYERREAGENTBANKSLOTS_CHANGED' then
        if R.bankOpen and not R.bankRun then later(.2, function() if R.bankOpen then R.RememberBank() end end) end
        soon()
    else
        soon()
    end
end)
R._events = events
