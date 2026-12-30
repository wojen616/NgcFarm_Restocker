-- Tests for NgcFarm_Restocker with a mocked WoW API (bags, bank, vendor, cursor, money, timers).
-- Run: python3 -m unittest tools/test_restocker.py   (Lua 5.1 through lupa, from the repository root)
local noop = function() end
local F = {}
local FM = {__index = function(_, k) return F[k] or (type(k) == 'string' and k:match('^%u') and noop) or nil end}
function F:SetScript(k, v) self.scripts[k] = v end
function F:GetScript(k) return self.scripts[k] end
function F:HookScript(k, v)
    local old = self.scripts[k]
    self.scripts[k] = function(...) if old then old(...) end v(...) end
end
function F:RegisterEvent(e) self.events[e] = true end
function F:SetText(t) self.text = t end
function F:GetText() return self.text end
function F:SetChecked(v) self.checked = v end
function F:GetChecked() return self.checked end
function F:SetEnabled(v) self.enabledFlag = v end
function F:IsVisible() return self.visible ~= false end
function F:IsShown() return self.shown end
function F:Show() self.shown = true end
function F:Hide() self.shown = false end
function F:HasFocus() return self.focus == true end
function F:CreateTexture() return CreateFrame('Texture', nil, self) end
function F:CreateFontString() return CreateFrame('FontString', nil, self) end
function F:SetTexture(t) self.texture = t end
function F:SetPoint(...) self.point = {...} end
function F:GetPoint() return 'CENTER', nil, 'CENTER', 10, 20 end
function F:SetHeight(h) self.height = h end
function CreateFrame(kind, name, parent)
    local f = setmetatable({kind = kind, parent = parent, scripts = {}, events = {}, shown = true}, FM)
    if name then _G[name] = f end
    return f
end
UIParent = CreateFrame('Frame', 'UIParent')
GameTooltip = CreateFrame('GameTooltip', 'GameTooltip')
local chat = {}
DEFAULT_CHAT_FRAME = {AddMessage = function(_, m) chat[#chat + 1] = m end}
local function lastChat() return chat[#chat] or '' end
local clock = 100
function GetTime() return clock end
function time() return 1797000000 + clock end
local timers = {}
C_Timer = {After = function(d, fn) timers[#timers + 1] = {at = clock + d, fn = fn} end}
-- run due timers; advance the clock by step until nothing is left (max n rounds)
local function flush(n, step)
    for _ = 1, n or 200 do
        if #timers == 0 then return end
        clock = clock + (step or .2)
        local due = {}
        for i = #timers, 1, -1 do if timers[i].at <= clock then due[#due + 1] = table.remove(timers, i) end end
        for i = #due, 1, -1 do due[i].fn() end
    end
end
local player, surname = 'Ada', 'Bank'
function UnitName() return player end
function UnitFullName() return player, surname end
function GetNormalizedRealmName() return '' end
function GetRealmName() return '' end
function InCombatLockdown() return false end
SlashCmdList = {}
function hooksecurefunc(a, b, c)
    if type(a) == 'string' then local old = _G[a]; _G[a] = function(...) local r = old(...); b(...); return r end
    else local old = a[b]; a[b] = function(...) local r = old(...); c(...); return r end end
end
function ChatEdit_InsertLink() return false end
function IsShiftKeyDown() return false end
bit = {band = function(a, b)
    local r, p = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + p end
        a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
    end
    return r
end}

-- Items: name, stack size, crafting reagent
local ITEMS = {[5140] = {'Flash Powder', 20}, [5530] = {'Blinding Powder', 20}, [2928] = {'Dust of Decay', 20},
    [8923] = {'Essence of Agony', 20}, [6948] = {'Hearthstone', 1}, [2589] = {'Linen Cloth', 20, true}, [159] = {'Refreshing Spring Water', 20},
    [3371] = {'Empty Vial', 20}, [4470] = {'Simple Wood', 20}}
local unloaded = {}
C_Item = {
    GetItemInfoInstant = function(id) return ITEMS[id] and id or nil end,
    GetItemInfo = function(id)
        if type(id) == 'string' then
            for k, v in pairs(ITEMS) do if v[1] == id then id = k end end
            if type(id) == 'string' then return nil end
        end
        local it = ITEMS[id]
        if not it or unloaded[id] then return nil end
        return it[1], '|cffffffff|Hitem:' .. id .. '|h[' .. it[1] .. ']|h|r', 1, 1, 1, 'Reagent', 'Reagent', it[2], '', 'icon' .. id, 10,
            5, 0, 0, 0, nil, it[3] == true
    end,
    GetItemNameByID = function(id) return ITEMS[id] and ITEMS[id][1] end,
    GetItemIconByID = function(id) return 'icon' .. id end,
    RequestLoadItemDataByID = noop,
}
-- 'Dust of Decay' is unknown to the client by name until it is in the bags (tests name lookup)
local origInfo = C_Item.GetItemInfo
C_Item.GetItemInfo = function(id)
    if id == 'Dust of Decay' then return nil end
    return origInfo(id)
end

Enum = {BagIndex = {Backpack = 0, ReagentBag = 5, Bank = -1, Reagentbank = -3}}
Constants = {InventoryConstants = {NumBagSlots = 4, NumReagentBagSlots = 1}}
NUM_BANKBAGSLOTS = 2
ITEM_INVENTORY_BANK_BAG_OFFSET = 5
-- containers: bag -> {slots, family, items = {[slot] = {id, n, locked}}}
local C = {}
local function setBags(t)
    C = {}
    for bag, b in pairs(t) do C[bag] = {slots = b.slots, family = b.family or 0, items = b.items or {}} end
end
local function count(id, bags)
    local n = 0
    for _, bag in ipairs(bags) do
        local b = C[bag]
        if b then for _, it in pairs(b.items) do if it.id == id then n = n + it.n end end end
    end
    return n
end
local CARRIED, BANK = {0, 1, 2, 3, 4, 5}, {-1, 6, 7, -3}
local cursor
local moveDelay = false           -- true: moves wait for release() (server confirmation)
local pendingMoves = {}
local function doPlace(src, n, bag, slot)
    local it = C[bag].items[slot]
    local s = C[src.bag].items[src.slot]
    if it and it.id ~= src.id then return false end
    if it then it.n = it.n + n else C[bag].items[slot] = {id = src.id, n = n} end
    s.n = s.n - n; s.locked = nil
    if s.n <= 0 then C[src.bag].items[src.slot] = nil end
    return true
end
C_Container = {
    GetContainerNumSlots = function(bag) return C[bag] and C[bag].slots or 0 end,
    GetContainerNumFreeSlots = function(bag)
        local b = C[bag]
        if not b then return 0, 0 end
        local free = 0
        for s = 1, b.slots do if not b.items[s] then free = free + 1 end end
        return free, b.family
    end,
    GetContainerItemInfo = function(bag, slot)
        local it = C[bag] and C[bag].items[slot]
        if not it then return nil end
        return {itemID = it.id, stackCount = it.n, isLocked = it.locked or false, hyperlink = '|Hitem:' .. it.id .. '|h[' .. ITEMS[it.id][1] .. ']|h'}
    end,
    PickupContainerItem = function(bag, slot)
        local it = C[bag].items[slot]
        if cursor then
            local src, n = cursor, cursor.n
            if moveDelay then
                pendingMoves[#pendingMoves + 1] = {src = src, n = n, bag = bag, slot = slot}
                cursor = nil
                return
            end
            if doPlace(src, n, bag, slot) then cursor = nil end
            return
        end
        if not it or it.locked then return end
        it.locked = true
        cursor = {bag = bag, slot = slot, id = it.id, n = it.n}
    end,
    SplitContainerItem = function(bag, slot, n)
        local it = C[bag].items[slot]
        if cursor or not it or it.locked or n >= it.n then return end
        it.locked = true
        cursor = {bag = bag, slot = slot, id = it.id, n = n}
    end,
}
local function release()
    for _, m in ipairs(pendingMoves) do doPlace(m.src, m.n, m.bag, m.slot) end
    pendingMoves = {}
end
function CursorHasItem() return cursor ~= nil end
local cursorItem
function GetCursorInfo()
    if cursorItem then return 'item', cursorItem end
    if cursor then return 'item', cursor.id end
end
function ClearCursor()
    if cursor then C[cursor.bag].items[cursor.slot].locked = nil end
    cursor, cursorItem = nil, nil
end
function GetItemFamily(id) return id == 4470 and 8 or 0 end
local itemCountCalls = 0
function GetItemCount(id, bank)
    itemCountCalls = itemCountCalls + 1
    return count(id, CARRIED) + (bank and count(id, BANK) or 0)
end
C_Item.GetItemCount = nil

-- Money and vendor
local money = 100000
function GetMoney() return money end
local goods = {}            -- {id, price, bundle, available, extended, purchasable, maxStack}
local bought = {}
function GetMerchantNumItems() return #goods end
function GetMerchantItemID(i) return goods[i] and goods[i].id end
C_MerchantFrame = {GetItemInfo = function(i)
    local g = goods[i]
    return {name = ITEMS[g.id][1], price = g.price, stackCount = g.bundle or 1, numAvailable = g.available or -1,
        isPurchasable = g.purchasable ~= false, hasExtendedCost = g.extended or false}
end}
function GetMerchantItemMaxStack(i) return goods[i].maxStack or 20 end
local buyFails = false
function BuyMerchantItem(i, q)
    local g = goods[i]
    bought[#bought + 1] = {id = g.id, q = q}
    if buyFails then return end
    local cost = q / (g.bundle or 1) * g.price
    assert(cost <= money, 'bought without gold')
    money = money - cost
    if g.available and g.available >= 0 then g.available = g.available - q / (g.bundle or 1) end
    -- into bags: partial stacks, then empty ordinary slots
    local left = q
    for _, bag in ipairs(CARRIED) do
        local b = C[bag]
        if b and b.family == 0 and bag ~= 5 then
            for s = 1, b.slots do
                local it = b.items[s]
                if left > 0 and it and it.id == g.id and it.n < 20 then local add = math.min(left, 20 - it.n); it.n = it.n + add; left = left - add end
            end
            for s = 1, b.slots do
                if left > 0 and not b.items[s] then local add = math.min(left, 20); b.items[s] = {id = g.id, n = add}; left = left - add end
            end
        end
    end
    assert(left == 0, 'bought more than fits')
end

-- NgcFarm API stub: NgcFarmDB.modules + RegisterModule
NgcFarmDB = {}
local registered
NgcFarmAPI = {
    DB = function(id)
        NgcFarmDB.modules = NgcFarmDB.modules or {}
        NgcFarmDB.modules[id] = NgcFarmDB.modules[id] or {}
        return NgcFarmDB.modules[id]
    end,
    RegisterModule = function(info) registered = info end,
    Open = function(id) return id == 'restocker' end,
}

local function read(name)
    local f = assert(io.open(name, 'rb')); local text = f:read('*a'); f:close(); return text
end
local R, ns
local function load()
    ns = {}
    for _, name in ipairs({'Core.lua', 'UI.lua'}) do assert(loadstring(read(name), '@' .. name))('NgcFarm_Restocker', ns) end
    R = ns.R
    R._events.scripts.OnEvent(R._events, 'PLAYER_LOGIN')
end
local function event(e, ...) R._events.scripts.OnEvent(R._events, e, ...) end
local function openBank() event('BANKFRAME_OPENED'); flush(60) end
local function closeBank() event('BANKFRAME_CLOSED'); flush(5) end
local function openVendor(list) goods = list; event('MERCHANT_SHOW'); flush(2) end
local function closeVendor() event('MERCHANT_CLOSED'); goods = {} end
local function std(bags, bank)
    local t = {[0] = {slots = 16, items = bags or {}}, [1] = {slots = 0}, [2] = {slots = 0}, [3] = {slots = 0}, [4] = {slots = 0},
        [5] = {slots = 0}, [-1] = {slots = 24, items = bank or {}}, [6] = {slots = 0}, [7] = {slots = 0}, [-3] = {slots = 0}}
    setBags(t)
end
local function row(plan, id) for _, r in ipairs(plan.rows) do if r.id == id then return r end end end

local tests, order = {}, {}
local function test(name, fn) tests[name] = fn; order[#order + 1] = name end

test('default list is empty, settings default, saved in NgcFarmDB', function()
    NgcFarmDB = {}; std(); load()
    local m = NgcFarmDB.modules.restocker.chars['Ada-Bank']
    assert(m and #m.items == 0, 'no example items')
    assert(m.useBank == false and m.useVendor == false and m.bankAuto == true and m.bankFirst == nil and m.window == true)
    assert(#R.Plan().rows == 0)
    local ok, why = R.TakeFromBank(); assert(not ok and why:find('Take from bank'), why)
    R.SetUseBank(true); R.SetUseVendor(true)
    ok, why = R.TakeFromBank(); assert(not ok and why:find('Open your bank'), why)
    openBank()
    ok, why = R.TakeFromBank(); assert(not ok and why == 'Your list is empty.', why)
    closeBank()
    openVendor({{id = 5140, price = 25}})
    ok, why = R.BuyMissing(); assert(not ok and why == 'Your list is empty.', why)
    assert(#bought == 0)
    closeVendor()
end)

test('add by ID, link, name, drop; duplicates; target; remove; survives reload', function()
    NgcFarmDB = {}; std({[1] = {id = 2928, n = 3}}); load()
    assert(R.Add(5140) == true)
    local ok, id, existed = R.Add('|cffffffff|Hitem:5530::::::::|h[Blinding Powder]|h|r', 10)
    assert(ok and id == 5530 and not existed)
    ok, id = R.Add('Dust of Decay')                        -- not in item cache by name: found in the bags
    assert(ok and id == 2928, tostring(id))
    ok, id = R.Add('essence of agony', '5')                -- client item data by name (case-insensitive)
    assert(not ok and id:find('not found'), id)
    ok, id = R.Add('Essence of Agony', '5'); assert(ok and id == 8923)
    ok, id, existed = R.Add('5140'); assert(ok and existed and R.selected == 5140)
    ok, id = R.Add(999999); assert(not ok and id:find('Unknown'), id)
    ok, id = R.Add(6948, 'x'); assert(not ok and id:find('Target'), id)
    assert(#R.Items() == 4 and R.Items()[1].target == 20 and R.Items()[2].target == 10 and R.Items()[4].target == 5)
    assert(R.SetTarget(5140, '35') and R.Items()[1].target == 35)
    assert(not R.SetTarget(5140, '-1') and not R.SetTarget(5140, '2.5') and R.Items()[1].target == 35)
    assert(R.Move(8923, -1) and R.Items()[3].id == 8923)
    assert(R.Remove(2928) and #R.Items() == 3)
    -- drop an item held on the cursor on the page's + slot
    local page = CreateFrame('Frame'); ns.R.UI.Build(page)
    cursorItem = 159
    page.drop.scripts.OnReceiveDrag(page.drop)
    assert(R.Find(159) and cursorItem == nil, 'dropped item added')
    -- /reload: a new load reads the same table
    load()
    assert(#R.Items() == 4 and R.Items()[1].target == 35 and R.Find(159))
    -- typing in the box with a target
    page = CreateFrame('Frame'); R.UI.Build(page)
    page.addBox:SetText('6948'); page.addTarget:SetText('2')
    page.addButton = page.addButton
    assert(R.UI.Add(page.addBox:GetText()) and select(2, R.Find(6948)).target == 2)
end)

test('preview: bags, bank (live, last visit, game count), missing', function()
    NgcFarmDB = {}; std({[1] = {id = 5140, n = 4}}, {[1] = {id = 5140, n = 10}, [2] = {id = 5530, n = 5}}); load()
    R.Add(5140, 20); R.Add(5530, 10); R.Add(2928, 5)
    local plan = R.Plan()
    local a, b, c = row(plan, 5140), row(plan, 5530), row(plan, 2928)
    assert(a.bags == 4 and a.missing == 16 and a.bank == 10 and a.bankFrom == 'count', a.bankFrom)
    assert(b.bags == 0 and b.missing == 10 and b.bank == 5 and c.bank == 0)
    openBank()                    -- Take from bank is off: nothing moves, but the bank is remembered
    plan = R.Plan()
    assert(row(plan, 5140).bankFrom == 'live' and row(plan, 5140).bags == 4, 'nothing moved')
    closeBank()
    plan = R.Plan()
    assert(row(plan, 5140).bankFrom == 'seen' and row(plan, 5140).bank == 10)
    local key = R.CharKey(); assert(key == 'Ada-Bank', key)
    assert(NgcFarmDB.modules.restocker.chars['Ada-Bank'].bank[5530] == 5)
end)

test('take from bank: automatic on open, split, partial, not in bank', function()
    NgcFarmDB = {}; std({[1] = {id = 5140, n = 4}}, {[1] = {id = 5140, n = 20}, [2] = {id = 5140, n = 3}, [3] = {id = 5530, n = 6}}); load()
    R.Add(5140, 25); R.Add(5530, 10); R.Add(2928, 5)
    R.SetUseBank(true)
    chat = {}
    openBank()
    assert(not R.bankRun, 'run finished')
    assert(count(5140, CARRIED) == 25 and count(5140, BANK) == 2, count(5140, CARRIED) .. '/' .. count(5140, BANK))
    assert(count(5530, CARRIED) == 6 and count(5530, BANK) == 0)
    assert(R.last.kind == 'bank' and R.last.total == 27 and R.last.notes[5530] == 'bankShort' and R.last.notes[2928] == 'notInBank')
    assert(lastChat():find('Took 27 pieces from the bank', 1, true), lastChat())
    -- every bags stack <= stack size
    for _, bag in ipairs(CARRIED) do for _, it in pairs(C[bag] and C[bag].items or {}) do assert(it.n <= 20) end end
    -- nothing more to do: the button says so via the plan
    local plan = R.Plan()
    assert(plan.bankable == 0 and row(plan, 5140).missing == 0 and row(plan, 5140).note == 'stocked')
    closeBank()
end)

test('take from bank: waits for the game to confirm, stops when the bank closes', function()
    NgcFarmDB = {}; std({}, {[1] = {id = 5140, n = 20}, [2] = {id = 5140, n = 20}}); load()
    R.Add(5140, 30); R.SetUseBank(true); R.SetBankAuto(false)
    openBank()
    assert(count(5140, CARRIED) == 0, 'Automatically off: nothing moved')
    moveDelay = true
    assert(R.TakeFromBank() == true)
    assert(#pendingMoves == 1 and R.bankRun and R.bankRun.wait, 'one move, waiting')
    flush(3)
    assert(#pendingMoves == 1, 'no second move before the first is confirmed')
    release(); flush(3)
    assert(#pendingMoves == 1 and count(5140, CARRIED) == 20, 'second move after confirmation')
    closeBank()                                       -- bank closes mid-run
    release()
    assert(not R.bankRun and R.last.reason == 'closed', tostring(R.last.reason))
    moveDelay = false
    local ok, why = R.TakeFromBank(); assert(not ok and why:find('Open your bank'))
end)

test('take from bank: bags full, cursor busy, inactive character', function()
    local full = {}
    for s = 1, 16 do full[s] = {id = 6948, n = 1} end
    NgcFarmDB = {}; std(full, {[1] = {id = 5140, n = 20}}); load()
    R.Add(5140, 10); R.SetUseBank(true)
    openBank()
    assert(count(5140, CARRIED) == 0 and R.last.notes[5140] == 'space')
    closeBank()
    std({}, {[1] = {id = 5140, n = 20}})
    R.SetActive(false)
    openBank()
    assert(count(5140, CARRIED) == 0, 'inactive: no automatic move')
    assert(R.TakeFromBank() == true and count(5140, CARRIED) == 10, 'the button still works')
    closeBank()
    assert(NgcFarmDB.modules.restocker.chars['Ada-Bank'].off == true)
    -- another character: active, its own empty list and default settings
    player, surname = 'Bob', 'Stone'
    assert(R.Active() and #R.Items() == 0 and not R.UseBank())
    R.Add(5530, 7); R.SetUseVendor(true)
    player, surname = 'Ada', 'Bank'
    assert(#R.Items() == 1 and R.Find(5140) and not R.Find(5530) and R.UseBank() and not R.UseVendor())
    R.SetActive(true)
    -- cursor busy: the run gives up after the timeout
    std({}, {[1] = {id = 5140, n = 20}})
    openBank(); closeBank()
    std({}, {[1] = {id = 5140, n = 20}, [2] = {id = 3371, n = 1}})
    event('BANKFRAME_OPENED')
    C_Container.PickupContainerItem(-1, 2)           -- you hold an item
    flush(60)
    assert(R.last.reason == 'cursor', tostring(R.last.reason))
    ClearCursor(); closeBank()
end)

test('the shared list of 1.1.1 moves to the characters', function()
    local function old(chars)
        NgcFarmDB = {modules = {restocker = {version = 1, items = {{id = 5530, target = 20}, {id = 5140, target = 15}}, useBank = true,
            useVendor = true, bankAuto = false, window = true, report = false, windowPos = {x = 3}, chars = chars}}}
        std(); load()
        return NgcFarmDB.modules.restocker
    end
    -- the character with a saved bank visit gets the list; the other known one only the settings
    local m = old({['Ada-Bank'] = {bank = {}}, ['Bob-Stone'] = {bank = {[5530] = 64}, bankAt = 5, off = true}})
    assert(#R.Items() == 0 and R.UseBank() and R.UseVendor() and not R.BankAuto() and not R.ReportOn())
    assert(m.items == nil and m.useBank == nil and m.old == nil and m.version == 2 and m.windowPos.x == 3)
    player, surname = 'Bob', 'Stone'
    assert(#R.Items() == 2 and R.Items()[2].target == 15 and not R.Active() and R.CharDB().bank[5530] == 64)
    player, surname = 'Eve', 'New'
    assert(#R.Items() == 0 and not R.UseBank() and R.BankAuto())
    player, surname = 'Ada', 'Bank'
    -- two characters used it: separate copies
    old({['Ada-Bank'] = {bankAt = 1}, ['Bob-Stone'] = {bankAt = 2}})
    R.SetTarget(5530, 3)
    player, surname = 'Bob', 'Stone'
    assert(R.Items()[1].target == 20)
    player, surname = 'Ada', 'Bank'
    -- nobody did: the first character that logs in gets it, once; it survives a reload
    m = old({})
    R.CharDB()
    load()
    assert(#R.Items() == 2 and R.UseBank() and not R.BankAuto() and m.old == nil)
    player, surname = 'Bob', 'Stone'
    assert(#R.Items() == 0)
    player, surname = 'Ada', 'Bank'
end)

test('special bags: Reagent Bag only for reagents, profession bags by family', function()
    NgcFarmDB = {}
    local full = {}
    for s = 1, 16 do full[s] = {id = 6948, n = 1} end
    setBags({[0] = {slots = 16, items = full}, [1] = {slots = 4, family = 8}, [5] = {slots = 4},
        [-1] = {slots = 10, items = {[1] = {id = 5140, n = 20}, [2] = {id = 2589, n = 20}, [3] = {id = 4470, n = 20}}}})
    load()
    R.Add(5140, 5); R.Add(2589, 5); R.Add(4470, 5); R.SetUseBank(true)
    openBank()
    assert(count(5140, CARRIED) == 0 and R.last.notes[5140] == 'space', 'powder: no room (Reagent Bag is for reagents)')
    assert(C[5].items[1] and C[5].items[1].id == 2589, 'linen into the Reagent Bag')
    assert(C[1].items[1] and C[1].items[1].id == 4470, 'wood into the profession bag (family 8)')
    closeBank()
end)

test('bank tabs (C_Bank) and Reagent Bank', function()
    NgcFarmDB = {}
    Enum.BankType = {Character = 0, Account = 2}
    C_Bank = {FetchPurchasedBankTabIDs = function(t) return t == 0 and {6, 7} or {12} end, CanUseBank = function(t) return true end}
    setBags({[0] = {slots = 16}, [6] = {slots = 10, items = {[1] = {id = 5140, n = 4}}}, [7] = {slots = 10},
        [12] = {slots = 10, items = {[1] = {id = 5140, n = 6}}}, [-3] = {slots = 10, items = {[4] = {id = 5140, n = 5}}}})
    load()
    R.Add(5140, 15); R.SetUseBank(true)
    openBank()
    assert(count(5140, {0}) == 15, count(5140, {0}))
    local kinds = {}
    for _, b in ipairs(R.BankBags()) do kinds[b.bag] = b.kind end
    assert(kinds[6] == 'bank' and kinds[12] == 'warband' and kinds[-3] == 'reagent' and kinds[-1] == nil)
    closeBank()
    Enum.BankType, C_Bank = nil, nil
end)

test('Buy tooltip keeps a long plan short and reports the same block as a click', function()
    load()
    local _, lines = R.UI.BuyTip()
    local ok, why = R.BuyMissing()
    assert(not ok and lines[1].warn and lines[1][1] == why)
    local original = R.BuyPlan
    local plan = {rows = {}, buyCount = 30, cost = 300}
    for i = 1, 30 do plan.rows[i] = {id = 5140, need = 1, buy = 1, cost = 10} end
    R.BuyPlan = function() return plan end
    _, lines = R.UI.BuyTip()
    R.BuyPlan = original
    assert(#lines == 7 and lines[7][1]:find('25 more', 1, true))
end)

test('vendor: plan, bundles, stock, gold, space, currency, not sold', function()
    NgcFarmDB = {}; money = 100000; bought = {}
    std({[1] = {id = 5140, n = 4}})
    load()
    R.Add(5140, 20); R.Add(5530, 10); R.Add(2928, 7); R.Add(8923, 3); R.Add(159, 5)
    R.SetUseVendor(true)
    openVendor({{id = 5140, price = 25}, {id = 2928, price = 100, bundle = 5}, {id = 8923, price = 50, available = 1},
        {id = 159, price = 1, extended = true}})
    local plan = R.Plan()
    local a, b, c, d, e = row(plan, 5140), row(plan, 5530), row(plan, 2928), row(plan, 8923), row(plan, 159)
    assert(a.buy == 16 and a.cost == 400, a.buy)
    assert(b.buy == 0 and b.note == 'notSold')
    assert(c.buy == 10 and c.cost == 200, 'two bundles of 5 for 7 missing')
    assert(d.buy == 1 and d.note == 'stock')
    assert(e.buy == 0 and e.note == 'currency')
    assert(plan.buyCount == 27 and plan.cost == 650)
    local _, lines = R.UI.BuyTip()
    assert(lines[1]:find('27 units for ' .. R.MoneyText(650), 1, true))
    assert(lines[2].warn and lines[2][1]:find('bundles', 1, true))
    assert(#bought == 0, 'nothing bought without a click')
    chat = {}
    assert(R.BuyMissing() == true)
    assert(#bought == 3 and bought[1].id == 5140 and bought[1].q == 16 and bought[2].q == 10)
    event('BAG_UPDATE_DELAYED')
    assert(not R.pendingBuy and R.last.kind == 'buy' and R.last.total == 27, tostring(R.last and R.last.total))
    assert(lastChat():find('Bought 27 pieces', 1, true), lastChat())
    assert(money == 100000 - 650)
    local ok, why = R.BuyMissing(); assert(not ok and why:find('Not sold'), why)
    closeVendor()
    ok, why = R.BuyMissing(); assert(not ok and why:find('vendor'), why)
end)

test('vendor: not enough gold, bags full, max per purchase, bank first', function()
    NgcFarmDB = {}; bought = {}
    std({}, {[1] = {id = 5530, n = 8}})
    load()
    R.Add(5140, 40); R.Add(5530, 10)
    R.SetUseVendor(true)
    money = 30 * 25
    openVendor({{id = 5140, price = 25, maxStack = 20}, {id = 5530, price = 50}})
    local plan = R.Plan()
    assert(row(plan, 5140).buy == 30 and row(plan, 5140).note == 'gold', row(plan, 5140).buy)
    assert(row(plan, 5530).buy == 0 and row(plan, 5530).note == 'gold')
    assert(R.BuyMissing() == true)
    assert(#bought == 2 and bought[1].q == 20 and bought[2].q == 10, 'split by max per purchase')
    event('BAG_UPDATE_DELAYED')
    assert(R.last.total == 30 and R.last.notes[5140] == 'gold')
    -- the bank never holds back buying (1.1.0): Blinding Powder in the bank (8) is only shown
    money = 100000
    R.SetUseBank(true)
    plan = R.Plan()
    assert(row(plan, 5530).bank == 8 and row(plan, 5530).need == 10 and row(plan, 5530).buy == 10, row(plan, 5530).buy)
    local note = R.UI.NoteCell(row(plan, 5530))
    assert(note:find('Buy 10', 1, true) and note:find('in bank: 8', 1, true), note)
    R.SetUseBank(false)
    assert(row(R.Plan(), 5530).buy == 10)
    -- bags full: buys what fits (15 free slots after 30 powder? backpack 16: 2 used -> 14 * 20)
    local full = {}
    for s = 1, 15 do full[s] = {id = 6948, n = 1} end
    full[16] = {id = 5140, n = 15}
    std(full)
    plan = R.Plan()
    assert(row(plan, 5140).buy == 5 and row(plan, 5140).note == 'space', row(plan, 5140).buy)
    closeVendor()
end)

test('vendor did not sell (no gold change): result says so', function()
    NgcFarmDB = {}; bought = {}; money = 100000
    std({})
    load()
    R.Add(5140, 5); R.SetUseVendor(true)
    openVendor({{id = 5140, price = 25}})
    buyFails = true
    assert(R.BuyMissing() == true)
    flush(30)
    buyFails = false
    assert(not R.pendingBuy and R.last.total == 0 and R.last.notes[5140] == 'refused' and R.last.timedOut)
    closeVendor()
end)

test('UI: page builds standalone and paints; window at bank and vendor; module registered', function()
    NgcFarmDB = {}; bought = {}; money = 100000
    std({[1] = {id = 5140, n = 4}}, {[1] = {id = 5140, n = 3}})
    load()
    assert(registered and registered.id == 'restocker' and registered.name == 'Restocker' and registered.icon:find('Media\\restocker', 1, true))
    assert(registered.shortcut.label == 'Restocker' and registered.shortcut.Hint() == 'Your list is empty.')
    assert(SlashCmdList.NGCFARMRESTOCKER and SLASH_NGCFARMRESTOCKER1 == '/restock')
    local page = CreateFrame('Frame'); registered.Build(page)
    assert(page.list.empty.shown == true, 'empty list message')
    assert(page.take.enabledFlag == false and page.buy.enabledFlag == false)
    -- the window does not open for an empty list
    openVendor({{id = 5140, price = 25}})
    assert(not NgcFarmRestockerWindow or not NgcFarmRestockerWindow.shown)
    closeVendor()
    R.UI.Slash('add Flash Powder 20')
    assert(R.Find(5140) and registered.shortcut.Hint() == '16 missing.')
    R.SetUseVendor(true); R.SetUseBank(true); R.SetBankAuto(false)
    openVendor({{id = 5140, price = 25}})
    local w = NgcFarmRestockerWindow
    assert(w and w.shown and w.mode == 'merchant', 'window at the vendor')
    assert(w.action:GetText():find('Buy 16', 1, true), w.action:GetText())   -- bank has 3: only shown
    assert(page.list.rows[1].shown and page.list.rows[1].vendor:GetText():find('16', 1, true))
    assert(page.list.rows[1].note:GetText():find('in bank: 3', 1, true), page.list.rows[1].note:GetText())
    w.action.scripts.OnClick(w.action)
    event('BAG_UPDATE_DELAYED'); flush(5)
    assert(count(5140, CARRIED) == 20, count(5140, CARRIED))
    closeVendor()
    assert(not w.shown, 'closed with the vendor')
    R.SetTarget(5140, 25)
    openBank()
    assert(w.shown and w.mode == 'bank' and w.action:GetText():find('Take 3', 1, true), w.action:GetText())
    w.close.scripts.OnClick(w.close)
    assert(not w.shown)
    R.UI.Slash('bank'); flush(20)
    assert(count(5140, CARRIED) == 23 and not w.shown)
    closeBank()
    R.UI.Slash('list')
    assert(lastChat():find('Flash Powder: 23/25', 1, true), lastChat())
end)

test('window only where the bank or vendor has a missing item', function()
    NgcFarmDB = {}; bought = {}; money = 100000
    std({[1] = {id = 5530, n = 5}}, {[1] = {id = 3371, n = 5}, [2] = {id = 5530, n = 5}})
    NgcFarmRestockerWindow = nil
    load()
    R.Add(5140, 20); R.Add(5530, 5)                        -- powder missing, blinding powder stocked
    local function shown() return NgcFarmRestockerWindow ~= nil and NgcFarmRestockerWindow.shown == true end
    openVendor({{id = 159, price = 1}}); assert(not shown(), 'vendor sells nothing from the list'); closeVendor()
    openVendor({{id = 5530, price = 1}}); assert(not shown(), 'vendor sells only a stocked item'); closeVendor()
    openVendor({{id = 5140, price = 25, available = 0}}); assert(not shown(), 'sold out'); closeVendor()
    openBank(); assert(not shown(), 'bank has nothing missing'); closeBank()
    openVendor({}); assert(not shown())
    goods = {{id = 5140, price = 25}}; event('MERCHANT_UPDATE'); flush(2)
    assert(shown(), 'goods that load late open it'); closeVendor()
    assert(not shown())
    C[-1].items[3] = {id = 5140, n = 2}
    openBank(); assert(shown(), 'bank has a missing item'); closeBank()
end)

local passed, failed = 0, {}
for _, name in ipairs(order) do
    timers, cursor, cursorItem, moveDelay, pendingMoves = {}, nil, nil, false, {}
    local ok, err = pcall(tests[name])
    if ok then passed = passed + 1 else failed[#failed + 1] = name .. ': ' .. tostring(err) end
end
return passed, #order, table.concat(failed, '\n')
