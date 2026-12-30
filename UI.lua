local _, ns = ...
-- The Restocker page in the NgcFarm window (Modules -> Restocker / the module menu), NgcFarm look
-- (NgcFarmAPI.UI), and the Restocker window that opens beside the bank and vendors.
-- Page: settings, add an item (drop / Shift-click / name / ID + Target), the list with a preview
-- per item (bags, bank, missing, what the open vendor can sell, why not), Take from bank and Buy.
-- Buying happens only in the OnClick of the Buy buttons; nothing here hooks input.
local R = ns.R
local UI = {}
R.UI = UI

local API = _G.NgcFarmAPI
local MEDIA = 'Interface\\AddOns\\NgcFarm_Restocker\\Media\\'
R.ICON, R.LOGO = MEDIA .. 'restocker', MEDIA .. 'restocker_logo'
local WHITE = 'Interface\\Buttons\\WHITE8X8'
local QUESTION = 'Interface\\Icons\\INV_Misc_QuestionMark'
local ROW, ROWS = 26, 12
local LIST_X, LIST_Y, LIST_W = 16, -206, 980
local COL = {name = 34, target = 300, bags = 372, bank = 438, missing = 512, vendor = 588, note = 730, up = 898, down = 920, x = 952}
local GOLD_HEX, GREEN_HEX, DIM_HEX, RED_HEX, ORANGE_HEX = 'd9a16b', '8bd5ab', '8f8f94', 'ff6b6b', 'ffb35c'
local DEFAULT_THEME = {bg = {.055, .055, .06, .97}, card = {.11, .11, .12, 1}, line = {.2, .2, .22, 1},
    control = {.13, .13, .14, 1}, controlEdge = {.27, .27, .29, 1}, text = {.92, .92, .92}, dim = {.58, .58, .6},
    accent = {.85, .63, .42}}

local function try(obj, method, ...)
    local fn = obj and obj[method]
    if type(fn) == 'function' then return fn(obj, ...) end
end
local function kit() return API and API.UI or {} end
local function theme() return kit().THEME or DEFAULT_THEME end
local function gold() return kit().GOLD or theme().accent or DEFAULT_THEME.accent end
local function place(w, ...) try(w, 'ClearAllPoints'); w:SetPoint(...) end
local function skin(f, bg, edge)
    if kit().skin then return kit().skin(f, bg, edge) end
    try(f, 'SetBackdrop', {bgFile = WHITE, edgeFile = WHITE, edgeSize = 1})
    try(f, 'SetBackdropColor', bg[1], bg[2], bg[3], bg[4] or 1)
    try(f, 'SetBackdropBorderColor', edge[1], edge[2], edge[3], edge[4] or 1)
end
local function label(parent, text, x, y, width, size)
    if kit().label then return kit().label(parent, text, x, y, width, size) end
    local f = parent:CreateFontString(nil, 'OVERLAY', 'GameFontNormal')
    f:SetPoint('TOPLEFT', x, y); try(f, 'SetWidth', width); try(f, 'SetJustifyH', 'LEFT')
    try(f, 'SetFont', STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF', size or 14)
    f:SetText(text); return f
end
local function dim(fs) local T = theme(); try(fs, 'SetTextColor', T.dim[1], T.dim[2], T.dim[3]); return fs end
local function button(parent, text, x, y, w, fn)
    if kit().button then return kit().button(parent, text, x, y, w, fn) end
    local b = CreateFrame('Button', nil, parent, 'UIPanelButtonTemplate')
    b:SetPoint('TOPLEFT', x, y); b:SetSize(w, 25); b:SetText(text); b:SetScript('OnClick', fn)
    return b
end
local function toggle(parent, x, y)
    if kit().toggle then return kit().toggle(parent, x, y - 2) end
    local c = CreateFrame('CheckButton', nil, parent, 'UICheckButtonTemplate'); c:SetPoint('TOPLEFT', x, y); return c
end
local function setEnabled(b, on)
    if type(b.SetEnabled) == 'function' then b:SetEnabled(on and true or false)
    elseif on then try(b, 'Enable') else try(b, 'Disable') end
    try(b, 'SetAlpha', on and 1 or .4)
end
local function tip(owner, title, lines)
    if not GameTooltip then return end
    if kit().tooltip then return kit().tooltip(owner, title, lines or {}) end
    GameTooltip:SetOwner(owner, 'ANCHOR_RIGHT'); GameTooltip:SetText(title)
    for _, l in ipairs(lines or {}) do GameTooltip:AddLine(type(l) == 'table' and l[1] or l, 1, 1, 1, true) end
    GameTooltip:Show()
end
local function hideTip() if GameTooltip then GameTooltip:Hide() end end
local function hover(f, title, lines)
    f:SetScript('OnEnter', function(self)
        local t, l = title, lines
        if type(t) == 'function' then t, l = t(self) elseif type(l) == 'function' then l = l(self) end
        if t then tip(self, t, l) end
    end)
    f:SetScript('OnLeave', hideTip)
end
local function edit(parent, x, y, w, numeric)
    local e
    if kit().edit then e = kit().edit(parent, x, y, w) else
        e = CreateFrame('EditBox', nil, parent, 'InputBoxTemplate'); e:SetSize(w, 23); e:SetPoint('TOPLEFT', x, y)
        try(e, 'SetAutoFocus', false)
    end
    if numeric then try(e, 'SetNumeric', true); try(e, 'SetMaxLetters', 4); try(e, 'SetJustifyH', 'CENTER') end
    return e
end
local function hex(h, text) return ('|cff%s%s|r'):format(h, text) end
local function shortMoney(c)
    if type(c) ~= 'number' then return hex(DIM_HEX, '—') end
    c = math.floor(c + .5)
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return ('%d|cffffd700g|r %d|cffc7c7cfs|r'):format(g, s) end
    if s > 0 then return ('%d|cffc7c7cfs|r %d|cffeda55fc|r'):format(s, cc) end
    return ('%d|cffeda55fc|r'):format(cc)
end
UI.ShortMoney = shortMoney

local function itemData(id)
    local info = C_Item and C_Item.GetItemInfo or GetItemInfo
    local name, link
    if info then name, link = info(id) end
    if not name and C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(id) end
    local icon = (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id))
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return name, link, icon
end
UI.ItemData = itemData
local function itemText(id)
    local name, link = itemData(id)
    return link and (link:gsub('[%[%]]', '')) or name or ('item:' .. id)
end

-- Cells shared by the page and the window ----------------------------------------------------
local NOTE_HEX = {stocked = GREEN_HEX, notInBank = ORANGE_HEX, bankShort = ORANGE_HEX, notSold = DIM_HEX, currency = ORANGE_HEX,
    unavailable = RED_HEX, stock = ORANGE_HEX, gold = RED_HEX, space = RED_HEX, loading = DIM_HEX, failed = RED_HEX,
    refused = RED_HEX, target = DIM_HEX}
function UI.NoteCell(row)
    local key = row.note
    if not key then
        local inBank = (row.bank or 0) > 0 and hex(DIM_HEX, (' · in bank: %d'):format(row.bank)) or ''
        if row.missing > 0 and row.buy > 0 then return hex(GOLD_HEX, 'Buy ' .. row.buy) .. inBank end
        if row.missing > 0 and row.fromBank > 0 and R.UseBank() and not R.merchantOpen then return hex(GOLD_HEX, 'Take ' .. row.fromBank .. ' from bank') end
        if row.missing > 0 and (row.bank or 0) > 0 then return hex(GOLD_HEX, ('In bank: %d'):format(row.bank)) end
        return ''
    end
    return hex(NOTE_HEX[key] or 'e0e0e0', R.NoteText(key))
end
function UI.BankCell(row)
    if row.bank == nil then return hex(DIM_HEX, '?') end
    local t = tostring(row.bank)
    if row.bankFrom ~= 'live' then t = hex(DIM_HEX, t) end
    return t
end
function UI.VendorCell(row)
    if not R.merchantOpen then return hex(DIM_HEX, '—') end
    local o = row.offer
    if not o then return hex(DIM_HEX, 'not sold') end
    if o.extended or not o.price then return hex(ORANGE_HEX, 'currency') end
    local each = o.price / o.bundle
    if row.buy > 0 then return ('%d · %s'):format(row.buy, shortMoney(row.cost)) end
    return hex(DIM_HEX, '0 · ') .. shortMoney(each) .. hex(DIM_HEX, ' ea')
end
local function vendorTip(row)
    local o = row and row.offer
    if not R.merchantOpen then return 'Vendor', {'Talk to a vendor to check availability.'} end
    if not o then return 'Vendor', {'This vendor does not sell it.'} end
    local lines = {('Price: %s for %d.'):format(R.MoneyText(o.price), o.bundle),
        o.available >= 0 and ('In stock: %d.'):format(o.available * o.bundle) or 'Unlimited stock.'}
    if row.buy > 0 then lines[#lines + 1] = ('Planned purchase: %d for %s.'):format(row.buy, R.MoneyText(row.cost)) end
    if (row.bank or 0) > 0 then lines[#lines + 1] = ('Bank: %d. Buy missing counts only items in your bags.'):format(row.bank) end
    for _, n in ipairs(row.notes) do lines[#lines + 1] = {R.NoteText(n) .. '.', warn = true} end
    if o.bundle > 1 then lines[#lines + 1] = 'Sold in bundles: the last one may go a little over the target.' end
    return 'Vendor', lines
end
local function bankTip(row)
    if not row then return nil end
    local from = {live = 'Bank open: what it holds now.', seen = 'What it held at your last visit.',
        count = 'What the game counts (bank closed).'}
    local lines = {from[row.bankFrom] or 'Unknown until you open your bank.'}
    if not R.UseBank() then lines[#lines + 1] = 'Take from bank is off: the bank is only shown.' end
    return 'Bank', lines
end

---------------------------------------------------------------------------------------------
-- Adding: drop an item on the + slot or on the list, Shift-click a link while the box has the
-- focus, or type a name or an item ID.
---------------------------------------------------------------------------------------------
local function message(text, bad)
    local page = UI.page
    if page then page.addMsg:SetText(text and hex(bad and RED_HEX or DIM_HEX, text) or '') end
end
UI.Message = message
local function targetInput()
    local page = UI.page
    local t = page and page.addTarget and R.ParseCount(page.addTarget:GetText())
    return t
end
function UI.Add(input)
    local t = targetInput()
    local ok, res, existed = R.Add(input, t)
    if not ok then message(res, true); return false end
    message(existed and (itemText(res) .. ' is already listed.') or ('Added ' .. itemText(res) .. '.'))
    UI.ScrollTo(res)
    UI.Paint()
    return true
end
local function acceptDrop()
    local kind, id = GetCursorInfo()
    if kind ~= 'item' or not id then return end
    ClearCursor()                                   -- the item goes back where it was
    UI.Add(id)
end
UI.AcceptDrop = acceptDrop
local function dropTarget(f)
    f:SetScript('OnReceiveDrag', acceptDrop)
    if f.HookScript then f:HookScript('OnMouseUp', function() if GetCursorInfo() == 'item' then acceptDrop() end end) end
end
local lastLink, lastLinkAt
local function onInsertLink(link)
    local page = UI.page
    if type(link) ~= 'string' or not (page and page.addBox) or not try(page.addBox, 'HasFocus') then return end
    local t = GetTime and GetTime() or 0
    if link == lastLink and lastLinkAt == t then return end
    lastLink, lastLinkAt = link, t
    if R.ParseItem(link) then page.addBox:SetText(''); UI.Add(link) end
end
local hooked
local function hookInsertLink()
    if hooked or not hooksecurefunc then return end
    hooked = true
    if ChatFrameUtil and type(ChatFrameUtil.InsertLink) == 'function' then pcall(hooksecurefunc, ChatFrameUtil, 'InsertLink', onInsertLink) end
    if type(ChatEdit_InsertLink) == 'function' then pcall(hooksecurefunc, 'ChatEdit_InsertLink', onInsertLink) end
end

---------------------------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------------------------
local function smallButton(parent, w, h, texture)
    local b = CreateFrame('Button', nil, parent)
    b:SetSize(w, h)
    if texture then
        try(b, 'SetNormalTexture', texture .. '-Up'); try(b, 'SetPushedTexture', texture .. '-Down')
        try(b, 'SetDisabledTexture', texture .. '-Disabled')
    end
    try(b, 'SetHighlightTexture', WHITE)
    local hl = try(b, 'GetHighlightTexture'); if hl then try(hl, 'SetVertexColor', 1, 1, 1, .1) end
    return b
end
local function commitTarget(e)
    local id = e.row and e.row.id
    if not id then return end
    if not R.SetTarget(id, e:GetText()) then
        local _, entry = R.Find(id)
        e:SetText(tostring(entry and entry.target or 0))
        message(('Target: a whole number, 0 to %d.'):format(R.TARGET_MAX), true)
    end
end
local function cell(r, x, w)
    local l = label(r, '', x, -7, w, 12); try(l, 'SetJustifyH', 'RIGHT'); try(l, 'SetWordWrap', false)
    local hit = CreateFrame('Frame', nil, r); hit:SetSize(w, ROW); place(hit, 'TOPLEFT', x, 0); try(hit, 'EnableMouse', true)
    return l, hit
end
local function newRow(list, i)
    local g = gold()
    local r = CreateFrame('Frame', nil, list)
    r:SetSize(LIST_W - 10, ROW)
    place(r, 'TOPLEFT', 0, -(i - 1) * ROW)
    local bg = r:CreateTexture(nil, 'BACKGROUND'); try(bg, 'SetAllPoints')
    try(bg, 'SetColorTexture', 1, 1, 1, i % 2 == 0 and .03 or 0)
    r.sel = r:CreateTexture(nil, 'BORDER'); try(r.sel, 'SetAllPoints')
    try(r.sel, 'SetColorTexture', g[1], g[2], g[3], .16); r.sel:Hide()
    r.iconButton = CreateFrame('Button', nil, r)
    r.iconButton:SetSize(22, 22); place(r.iconButton, 'LEFT', 6, 0)
    r.icon = r.iconButton:CreateTexture(nil, 'ARTWORK'); try(r.icon, 'SetAllPoints')
    try(r.icon, 'SetTexCoord', .07, .93, .07, .93)
    r.iconButton:SetScript('OnEnter', function(self)
        if not (r.id and GameTooltip) then return end
        GameTooltip:SetOwner(self, 'ANCHOR_RIGHT')
        if GameTooltip.SetItemByID then GameTooltip:SetItemByID(r.id) else GameTooltip:SetHyperlink('item:' .. r.id) end
        GameTooltip:Show()
    end)
    r.iconButton:SetScript('OnLeave', hideTip)
    dropTarget(r.iconButton)
    r.name = label(r, '', COL.name, -6, COL.target - COL.name - 12, 13)
    try(r.name, 'SetWordWrap', false); try(r.name, 'SetHeight', 15)
    r.target = edit(r, COL.target, -2, 52, true)
    r.target.row = r
    r.target:SetScript('OnEnterPressed', function(self) commitTarget(self); try(self, 'ClearFocus') end)
    r.target:SetScript('OnEditFocusLost', function(self) commitTarget(self) end)
    r.target:SetScript('OnEscapePressed', function(self)
        local _, entry = R.Find(r.id or 0)
        if entry then self:SetText(tostring(entry.target)) end
        try(self, 'ClearFocus')
    end)
    hover(r.target, 'Target', {'Pieces you want in your bags.', '0 = keep it on the list, restock nothing.'})
    r.bags = cell(r, COL.bags - 10, 50)
    local bankHit
    r.bank, bankHit = cell(r, COL.bank - 10, 56)
    hover(bankHit, function() return bankTip(r.data) end)
    r.missing = cell(r, COL.missing - 10, 56)
    local vendorHit
    r.vendor, vendorHit = cell(r, COL.vendor - 30, 126)
    hover(vendorHit, function() return vendorTip(r.data) end)
    r.note = label(r, '', COL.note, -7, COL.up - COL.note - 8, 12); try(r.note, 'SetWordWrap', false)
    r.up = smallButton(r, 20, 20, 'Interface\\ChatFrame\\UI-ChatIcon-ScrollUp'); place(r.up, 'TOPLEFT', COL.up, -3)
    r.down = smallButton(r, 20, 20, 'Interface\\ChatFrame\\UI-ChatIcon-ScrollDown'); place(r.down, 'TOPLEFT', COL.down, -3)
    r.up:SetScript('OnClick', function() if r.id then R.Move(r.id, -1); UI.ScrollTo(r.id); UI.Paint() end end)
    r.down:SetScript('OnClick', function() if r.id then R.Move(r.id, 1); UI.ScrollTo(r.id); UI.Paint() end end)
    hover(r.up, 'Move up', {'Earlier items are taken and bought first.'}); hover(r.down, 'Move down', {'Earlier items are taken and bought first.'})
    r.remove = smallButton(r, 20, 20); place(r.remove, 'TOPLEFT', COL.x, -3)
    r.remove.text = label(r.remove, hex('ff3b3b', 'x'), 0, 0, 20, 13); place(r.remove.text, 'CENTER', r.remove, 'CENTER', 0, 0)
    try(r.remove.text, 'SetJustifyH', 'CENTER')
    r.remove:SetScript('OnClick', function() if r.id then hideTip(); R.Remove(r.id); UI.Paint() end end)
    hover(r.remove, 'Remove', {'Takes the item off your list. Your bags and bank stay as they are.'})
    r:Hide()
    return r
end
local function makeList(parent)
    local L = CreateFrame('Frame', nil, parent)
    place(L, 'TOPLEFT', LIST_X, LIST_Y)
    L:SetSize(LIST_W, ROW * ROWS)
    L.rows, L.offset = {}, 0
    try(L, 'EnableMouse', true)
    dropTarget(L)
    local g = gold()
    L.track = L:CreateTexture(nil, 'BACKGROUND'); place(L.track, 'TOPRIGHT', 0, 0); L.track:SetSize(3, ROW * ROWS)
    try(L.track, 'SetColorTexture', 1, 1, 1, .06)
    L.thumb = L:CreateTexture(nil, 'ARTWORK'); L.thumb:SetWidth(3)
    try(L.thumb, 'SetColorTexture', g[1], g[2], g[3], .8)
    try(L, 'EnableMouseWheel', true)
    L:SetScript('OnMouseWheel', function(self, delta) self.offset = self.offset - (delta or 0) * 3; UI.Paint() end)
    for i = 1, ROWS do L.rows[i] = newRow(L, i) end
    L.empty = dim(label(L, 'Your list is empty. Drag an item here from your bags, Shift-click its link into the box above, or type its name or ID.',
        8, -10, LIST_W - 20, 12))
    return L
end
function UI.ScrollTo(id)
    local page = UI.page
    if not page then return end
    local i = R.Find(id)
    if not i then return end
    local L = page.list
    if i <= L.offset then L.offset = i - 1 elseif i > L.offset + ROWS then L.offset = i - ROWS end
end

---------------------------------------------------------------------------------------------
-- Painting
---------------------------------------------------------------------------------------------
local function lastText()
    local last = R.last
    if not last then return 'Last: —' end
    local what = last.kind == 'bank' and 'Took from bank' or 'Bought'
    local s = ('Last: %s %d piece%s'):format(what, last.total or 0, (last.total or 0) == 1 and '' or 's')
    if last.kind == 'buy' and (last.total or 0) > 0 then s = s .. ' for ' .. R.MoneyText(last.cost) end
    local short = 0
    for _, n in pairs(last.left or {}) do short = short + n end
    if short > 0 then s = s .. (' · %d still missing'):format(short) end
    if last.kind == 'bank' and last.reason ~= 'done' then s = s .. ' · ' .. (R.BANK_END[last.reason] or last.reason) end
    return s
end
UI.LastText = lastText
local function appendPreview(lines, items)
    for i = 1, math.min(5, #items) do lines[#lines + 1] = items[i] end
    if #items > 5 then lines[#lines + 1] = {('… %d more'):format(#items - 5), note = true} end
end

local function lastTip()
    local last = R.last
    if not last then return 'Last result', {'Nothing taken or bought yet.'} end
    local lines = {lastText()}
    appendPreview(lines, R.ResultLines(last))
    return 'Last result', lines
end

local function paintRows(page, plan)
    local L = page.list
    local rows = plan.rows
    L.offset = math.max(0, math.min(L.offset, #rows - ROWS))
    for i = 1, ROWS do
        local idx = L.offset + i
        local r, d = L.rows[i], rows[idx]
        r.id, r.data = d and d.id, d
        if d then
            local _, _, icon = itemData(d.id)
            try(r.icon, 'SetTexture', icon or QUESTION)
            r.name:SetText(itemText(d.id))
            if not try(r.target, 'HasFocus') then r.target:SetText(tostring(d.target)) end
            r.bags:SetText(d.bags >= d.target and hex(GREEN_HEX, d.bags) or tostring(d.bags))
            r.bank:SetText(UI.BankCell(d))
            r.missing:SetText(d.missing > 0 and hex(RED_HEX, d.missing) or hex(DIM_HEX, '0'))
            r.vendor:SetText(UI.VendorCell(d))
            r.note:SetText(UI.NoteCell(d))
            setEnabled(r.up, idx > 1); setEnabled(r.down, idx < #rows)
            if R.selected == d.id then r.sel:Show() else r.sel:Hide() end
            r:Show()
        else
            r:Hide()
        end
    end
    if #rows == 0 then L.empty:Show() else L.empty:Hide() end
    if #rows > ROWS then
        local h = ROW * ROWS
        local th = math.max(16, h * ROWS / #rows)
        L.thumb:SetHeight(th)
        place(L.thumb, 'TOPRIGHT', 0, -(h - th) * L.offset / (#rows - ROWS))
        L.thumb:Show(); L.track:Show()
    else
        L.thumb:Hide(); L.track:Hide()
    end
end

-- Status line and the two action buttons (the page and the window use the same words).
function UI.Actions(plan)
    local a = {}
    local empty = #R.Items() == 0
    a.takeOn = R.UseBank() and R.bankOpen and not empty and not R.bankRun
    a.take = R.bankRun and 'Taking...' or (plan.bankable > 0 and ('Take %d from bank'):format(plan.bankable) or 'Take from bank')
    a.buyOn = R.UseVendor() and R.merchantOpen and plan.buyCount > 0 and not R.pendingBuy
    a.buy = R.pendingBuy and 'Buying...' or (plan.buyCount > 0 and ('Buy %d · %s'):format(plan.buyCount, R.MoneyText(plan.cost)) or 'Buy missing')
    if empty then a.status = hex(DIM_HEX, 'Add items to restock.')
    elseif not R.Active() then a.status = hex(ORANGE_HEX, 'Off on this character.')
    elseif plan.missing == 0 then a.status = hex(GREEN_HEX, 'Everything stocked.')
    else
        local where = {}
        if R.bankOpen then where[#where + 1] = 'bank open' end
        if R.merchantOpen then where[#where + 1] = 'vendor open' end
        a.status = hex(ORANGE_HEX, ('%d missing'):format(plan.missing)) .. (where[1] and hex(DIM_HEX, ' · ' .. table.concat(where, ', ')) or '')
    end
    return a
end
local function takeTip()
    if not R.UseBank() then return 'Take from bank', {'Turn on Take from bank first.'} end
    if #R.Items() == 0 then return 'Take from bank', {'Your list is empty.'} end
    if R.bankRun then return 'Take from bank', {'Already taking items from the bank.'} end
    if not R.bankOpen then
        local auto = R.BankAuto() and R.Active()
        return 'Take from bank', {auto and 'Open your bank to take missing items automatically.' or 'Open your bank, then click Take from bank.'}
    end
    return 'Take from bank', {'Moves missing items into your bags, one stack at a time.'}
end
local function buyTip()
    local plan, why = R.BuyPlan()
    if not plan then return 'Buy missing', {{why, warn = true}} end
    local lines = {('Click to buy %d %s for %s.'):format(plan.buyCount, plan.buyCount == 1 and 'unit' or 'units', R.MoneyText(plan.cost))}
    local items, over = {}, false
    for _, row in ipairs(plan.rows) do
        if row.buy > 0 then
            if row.buy > row.need then over = true end
            items[#items + 1] = ('%s: %d for %s'):format(R.ItemLabel(row.id), row.buy, R.MoneyText(row.cost))
        end
    end
    if over then lines[#lines + 1] = {'Whole bundles will put some items above target.', warn = true} end
    appendPreview(lines, items)
    return 'Buy missing', lines
end
UI.TakeTip, UI.BuyTip = takeTip, buyTip

local function doTake()
    local ok, why = R.TakeFromBank(false)
    if not ok and why then message(why, true); if UI.WindowMessage then UI.WindowMessage(why) end end
    UI.PaintAll()
end
local function doBuy()
    local ok, why = R.BuyMissing()
    if not ok and why then message(why, true); if UI.WindowMessage then UI.WindowMessage(why) end end
    UI.PaintAll()
end
UI.DoTake, UI.DoBuy = doTake, doBuy

function UI.Paint()
    local page = UI.page
    if not page or try(page, 'IsVisible') == false then return end
    for key, t in pairs(page.toggles) do t:SetChecked(t.get()); try(t, 'Paint') end
    setEnabled(page.toggles.bankAuto, R.UseBank())
    local plan = R.Plan()
    paintRows(page, plan)
    local a = UI.Actions(plan)
    page.status:SetText(a.status)
    try(page.take, 'SetText', a.take); setEnabled(page.take, a.takeOn)
    try(page.buy, 'SetText', a.buy); setEnabled(page.buy, a.buyOn)
    page.last:SetText(lastText())
    page.money:SetText('Gold: ' .. shortMoney(R.Money()))
end
function UI.PaintAll()
    UI.Paint()
    if UI.UpdateWindow then UI.UpdateWindow() end
end
UI.Refresh = function() UI.PaintAll() end

---------------------------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------------------------
local SETTINGS = {
    {key = 'useBank', text = 'Take from bank', get = R.UseBank, set = R.SetUseBank,
        tip = {'While your bank is open, missing pieces move from the bank into your bags.', 'Bank, Reagent Bank and Warband bank, where the game has them.'}},
    {key = 'bankAuto', text = 'Automatically when the bank opens', get = R.BankAuto, set = R.SetBankAuto,
        tip = {'On: opening the bank takes what is missing.', 'Off: only the Take from bank button does.'}},
    {key = 'useVendor', text = 'Buy at vendors', get = R.UseVendor, set = R.SetUseVendor,
        tip = {'At a vendor that sells items from your list, Buy missing buys what is missing.', 'Only when you click it. Never items that cost currency or other items.'}},
    {key = 'window', text = 'Window at bank and vendors', get = R.WindowOn, set = R.SetWindow,
        tip = {'Opens beside the bank or a vendor when it has something you are missing.', 'Shift-drag moves it.'}},
    {key = 'report', text = 'Report in chat', get = R.ReportOn, set = R.SetReport,
        tip = {'One line in your chat after each Take from bank and Buy.', 'Only you see it.'}},
    {key = 'active', text = 'Active on this character', get = R.Active, set = R.SetActive,
        tip = {'Off: no automatic bank moves and no window on this character.', 'Each character has its own list and settings.'}},
}
function UI.Build(page)
    UI.page = page
    local g, T = gold(), theme()
    page.logo = page:CreateTexture(nil, 'ARTWORK')
    page.logo:SetSize(40, 40); place(page.logo, 'TOPLEFT', 20, -10)
    try(page.logo, 'SetTexture', R.LOGO)
    local title = label(page, 'RESTOCKER', 70, -16, 400, 15); try(title, 'SetTextColor', g[1], g[2], g[3])
    dim(label(page, 'Keeps your supplies at a target: from the bank, or bought at vendors when you click Buy.', 70, -36, 700, 12))
    page.money = label(page, '', 780, -20, 200, 12); try(page.money, 'SetJustifyH', 'RIGHT')

    -- settings: two rows of switches
    page.toggles = {}
    local spots = {{22, -70}, {250, -70}, {560, -70}, {22, -100}, {250, -100}, {560, -100}}
    local widths = {150, 240, 130, 170, 120, 170}
    for i, s in ipairs(SETTINGS) do
        local x, y = spots[i][1], spots[i][2]
        label(page, s.text, x, y - 4, widths[i], 13)
        local t = toggle(page, x + widths[i] + 4, y)
        t.get = s.get
        t:SetScript('OnClick', function(self) try(self, 'Paint'); s.set(self:GetChecked()); UI.PaintAll() end)
        hover(t, s.text, s.tip)
        page.toggles[s.key] = t
    end

    -- add an item
    local y = -140
    local drop = CreateFrame('Button', nil, page, 'BackdropTemplate')
    drop:SetSize(30, 30); place(drop, 'TOPLEFT', 22, y + 3)
    skin(drop, {.08, .08, .09, 1}, {g[1], g[2], g[3], .7})
    drop.plus = label(drop, '+', 0, 0, 30, 18); place(drop.plus, 'CENTER', drop, 'CENTER', 0, 0); try(drop.plus, 'SetJustifyH', 'CENTER')
    try(drop.plus, 'SetTextColor', g[1], g[2], g[3])
    dropTarget(drop)
    drop:SetScript('OnClick', acceptDrop)
    hover(drop, 'Add item', {'Drop an item from your bags or bank here.'})
    page.drop = drop
    page.addBox = edit(page, 62, y, 280)
    try(page.addBox, 'SetMaxLetters', 255)
    local function add()
        if UI.Add(page.addBox:GetText()) then page.addBox:SetText('') end
    end
    page.addBox:SetScript('OnEnterPressed', function(self) add(); try(self, 'ClearFocus') end)
    page.addBox:SetScript('OnEscapePressed', function(self) self:SetText(''); try(self, 'ClearFocus') end)
    hover(page.addBox, 'Item name, link or ID', {'Shift-click an item while typing here, or type its ID.',
        'A name works for items in your bags, the open bank or vendor, or known to the game.'})
    page.addHint = dim(label(page.addBox, 'Item name, link or ID', 8, -5, 260, 12))
    page.addBox:SetScript('OnTextChanged', function(self) if self:GetText() == '' then page.addHint:Show() else page.addHint:Hide() end end)
    label(page, 'Target', 352, y - 4, 50, 13)
    page.addTarget = edit(page, 402, y, 52, true)
    page.addTarget:SetText(tostring(R.TARGET_DEFAULT))
    hover(page.addTarget, 'Target', {'Pieces you want in your bags. You can change it in the list.'})
    page.addButton = button(page, 'Add', 462, y, 64, add)
    hover(page.addButton, 'Add', {'Adds the item with this target.'})
    page.addMsg = label(page, '', 536, y - 5, 460, 12); try(page.addMsg, 'SetWordWrap', false)

    -- column heads
    local hy = LIST_Y + 18
    local function head(text, x, w, right)
        local l = label(page, text, LIST_X + x, hy, w, 11); try(l, 'SetTextColor', g[1], g[2], g[3])
        if right then try(l, 'SetJustifyH', 'RIGHT') end
        return l
    end
    head('ITEM', COL.name, 200); head('TARGET', COL.target + 4, 60); head('BAGS', COL.bags - 10, 50, true)
    head('BANK', COL.bank - 10, 56, true); head('MISSING', COL.missing - 10, 56, true); head('VENDOR', COL.vendor - 30, 126, true)
    head('STATUS', COL.note, 150); head('ORDER', COL.up - 4, 60); head('X', COL.x + 6, 20)
    page.list = makeList(page)

    -- bottom: status, Take from bank, Buy, the last result
    local by = LIST_Y - ROW * ROWS - 14
    local line = page:CreateTexture(nil, 'ARTWORK'); line:SetSize(LIST_W, 1); place(line, 'TOPLEFT', LIST_X, by + 6)
    try(line, 'SetColorTexture', T.line[1], T.line[2], T.line[3], 1)
    page.status = label(page, '', 22, by - 6, 330, 13); try(page.status, 'SetWordWrap', false)
    page.take = button(page, 'Take from bank', 560, by - 2, 190, doTake)
    hover(page.take, takeTip)
    page.buy = button(page, 'Buy missing', 758, by - 2, 238, doBuy)
    hover(page.buy, buyTip)
    page.last = dim(label(page, '', 22, by - 34, 900, 12))
    page.lastHit = CreateFrame('Frame', nil, page); page.lastHit:SetSize(600, 18); place(page.lastHit, 'TOPLEFT', 22, by - 32)
    try(page.lastHit, 'EnableMouse', true)
    hover(page.lastHit, lastTip)
    dim(label(page, 'Chat: /restock (this page), /restock bank, /restock buy, /restock add <item> [target].', 22, by - 56, 900, 11))

    hookInsertLink()
    if page.HookScript then page:HookScript('OnShow', function() UI.PaintAll() end) end
    UI.Paint()
end

---------------------------------------------------------------------------------------------
-- The Restocker window: beside the bank or the vendor when it has something missing from your bags.
-- The rows that need something, the Take from bank / Buy button, Open list. Shift-drag moves it
-- (the place is kept for the account); X closes it until the next visit.
---------------------------------------------------------------------------------------------
local WIN_ROWS, WIN_W = 8, 380
local win
local function winPos() return R.ModuleDB().windowPos end
local function anchorWindow(f)
    local p = winPos()
    try(f, 'ClearAllPoints')
    if p.point then f:SetPoint(p.point, UIParent, p.point, p.x or 0, p.y or 0); return end
    local host = (R.bankOpen and (_G.BankFrame or _G.AccountBankPanel)) or (R.merchantOpen and _G.MerchantFrame)
    if host and try(host, 'IsShown') then f:SetPoint('TOPLEFT', host, 'TOPRIGHT', 12, 0)
    else f:SetPoint('CENTER', UIParent, 'CENTER', 260, 80) end
end
local function makeWindow()
    local g, T = gold(), theme()
    local f = CreateFrame('Frame', 'NgcFarmRestockerWindow', UIParent, 'BackdropTemplate')
    f:SetSize(WIN_W, 120)
    f:SetFrameStrata('HIGH')
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    try(f, 'EnableMouse', true)
    skin(f, T.bg, {g[1], g[2], g[3], .9})
    f.logo = f:CreateTexture(nil, 'ARTWORK'); f.logo:SetSize(22, 22); place(f.logo, 'TOPLEFT', 8, -6)
    try(f.logo, 'SetTexture', R.ICON)
    f.title = label(f, 'Restocker', 36, -10, 200, 13); try(f.title, 'SetTextColor', g[1], g[2], g[3])
    f.close = smallButton(f, 20, 20); place(f.close, 'TOPRIGHT', -6, -6)
    f.close.text = label(f.close, hex('ff3b3b', 'x'), 0, 0, 20, 13); place(f.close.text, 'CENTER', f.close, 'CENTER', 0, 0)
    try(f.close.text, 'SetJustifyH', 'CENTER')
    f.close:SetScript('OnClick', function() f.dismissed = true; f:Hide() end)
    hover(f.close, 'Close', {'Until you open the bank or a vendor again.'})
    f.rows = {}
    for i = 1, WIN_ROWS do
        local r = {}
        r.icon = f:CreateTexture(nil, 'ARTWORK'); r.icon:SetSize(16, 16); place(r.icon, 'TOPLEFT', 10, -32 - (i - 1) * 20)
        try(r.icon, 'SetTexCoord', .07, .93, .07, .93)
        r.name = label(f, '', 30, -33 - (i - 1) * 20, 150, 12); try(r.name, 'SetWordWrap', false)
        r.count = label(f, '', 180, -33 - (i - 1) * 20, 50, 12); try(r.count, 'SetJustifyH', 'RIGHT')
        r.note = label(f, '', 240, -33 - (i - 1) * 20, 132, 11); try(r.note, 'SetWordWrap', false)
        f.rows[i] = r
    end
    f.more = dim(label(f, '', 10, 0, 300, 11))
    f.status = label(f, '', 10, 0, WIN_W - 20, 11); try(f.status, 'SetWordWrap', false)
    f.action = button(f, 'Take from bank', 10, 0, 230, function()
        if f.mode == 'bank' then doTake() else doBuy() end
    end)
    hover(f.action, function() if f.mode == 'bank' then return takeTip() end return buyTip() end)
    f.open = button(f, 'Open list', 248, 0, 122, function()
        if API and API.Open and API.Open('restocker') then return end
        R.Say('NgcFarm is not loaded: the list page lives in the NgcFarm window.')
    end)
    hover(f.open, 'Open list', {'Opens the Restocker page in the NgcFarm window.'})
    f:RegisterForDrag('LeftButton')
    f:SetScript('OnDragStart', function(self) if IsShiftKeyDown and IsShiftKeyDown() then self.moving = true; self:StartMoving() end end)
    f:SetScript('OnDragStop', function(self)
        if not self.moving then return end
        self.moving = nil
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint(1)
        local p = winPos(); p.point, p.x, p.y = point, x, y
    end)
    f:Hide()
    return f
end
function UI.WindowMessage(text)
    if win and win:IsShown() then win.status:SetText(hex(RED_HEX, text)); win.msgAt = R.Now() end
end
-- Does the open bank hold, or the open vendor sell (in stock), something that is missing?
local function availableHere(plan)
    for _, row in ipairs(plan.rows) do
        if row.missing > 0 then
            if R.bankOpen and (row.bank or 0) > 0 then return true end
            if R.merchantOpen and row.offer and row.offer.available ~= 0 then return true end
        end
    end
    return false
end
-- Should the window be up? bank or vendor open, window on, active, list not empty, and either
-- the bank / vendor has something that is missing or a run / purchase is on.
function UI.WantWindow(plan)
    if not (R.bankOpen or R.merchantOpen) then return false end
    if not (R.WindowOn() and R.Active()) or #R.Items() == 0 then return false end
    return R.bankRun ~= nil or R.pendingBuy ~= nil or availableHere(plan)
end
function UI.UpdateWindow()
    local plan = R.Plan()
    local want = UI.WantWindow(plan)
    if not want or (win and win.dismissed) then
        if win then win:Hide() end
        return
    end
    local shown = win and win:IsShown()
    win = win or makeWindow()
    win.mode = R.bankOpen and 'bank' or 'merchant'
    local list = {}
    for _, row in ipairs(plan.rows) do if row.missing > 0 then list[#list + 1] = row end end
    for i, r in ipairs(win.rows) do
        local d = list[i]
        if d then
            local _, _, icon = itemData(d.id)
            try(r.icon, 'SetTexture', icon or QUESTION); r.icon:Show()
            r.name:SetText(itemText(d.id))
            r.count:SetText(('%d/%d'):format(d.bags, d.target))
            local note = UI.NoteCell(d)
            if win.mode == 'bank' and not d.note and R.UseBank() then
                note = d.fromBank > 0 and hex(GOLD_HEX, ('bank %d → take %d'):format(d.bank or 0, d.fromBank)) or hex(ORANGE_HEX, R.NoteText('notInBank'))
            end
            r.note:SetText(note)
            r.name:Show(); r.count:Show(); r.note:Show()
        else
            r.icon:Hide(); r.name:Hide(); r.count:Hide(); r.note:Hide()
        end
    end
    local n = math.max(1, math.min(#list, WIN_ROWS))
    local y = -32 - n * 20 - 4
    if #list > WIN_ROWS then win.more:SetText(('+%d more on the list page'):format(#list - WIN_ROWS)); place(win.more, 'TOPLEFT', 10, y); y = y - 16; win.more:Show()
    else win.more:Hide() end
    if #list == 0 then win.rows[1].name:SetText(hex(GREEN_HEX, 'Everything stocked.')); win.rows[1].name:Show() end
    local a = UI.Actions(plan)
    if not (win.msgAt and R.Now() - win.msgAt < 4) then
        local s = a.status
        if win.mode == 'bank' and not R.UseBank() then s = hex(DIM_HEX, 'Take from bank is off (Restocker page).')
        elseif win.mode == 'merchant' and not R.UseVendor() then s = hex(DIM_HEX, 'Buy at vendors is off (Restocker page).') end
        if R.last and R.last.finished and R.Now() - R.last.finished < 8 then s = hex(DIM_HEX, lastText()) end
        win.status:SetText(s)
    end
    place(win.status, 'TOPLEFT', 10, y); y = y - 20
    place(win.action, 'TOPLEFT', 10, y); place(win.open, 'TOPLEFT', 248, y)
    if win.mode == 'bank' then try(win.action, 'SetText', a.take); setEnabled(win.action, a.takeOn)
    else try(win.action, 'SetText', a.buy); setEnabled(win.action, a.buyOn) end
    win:SetHeight(-y + 34)
    if not shown then anchorWindow(win) end
    win:Show()
end

R.OnChange(function(what)
    if (what == 'bank' or what == 'merchant') and win then win.dismissed = nil end   -- a new visit: X lasts one visit
    UI.PaintAll()
end)

if API and API.RegisterModule then
    API.RegisterModule({id = 'restocker', name = 'Restocker', icon = R.ICON,
        description = 'Keeps your supplies at a target: from the bank, or bought at vendors.',
        Build = UI.Build, OnShow = UI.Refresh,
        shortcut = {label = 'Restocker', action = 'Open restock list', Open = function() return API.Open('restocker') end,
            Hint = function()
                if #R.Items() == 0 then return 'Your list is empty.' end
                local plan = R.Plan()
                return plan.missing > 0 and ('%d missing.'):format(plan.missing) or 'Everything stocked.'
            end}})
end

-- Only a new key in SlashCmdList: never assign the global SlashCmdList itself (that taints it and
-- gets Blizzard's own slash commands blocked).
SLASH_NGCFARMRESTOCKER1, SLASH_NGCFARMRESTOCKER2 = '/restock', '/ngcrs'
function UI.Slash(msg)
    msg = R.Trim(msg)
    local cmd, rest = msg:match('^(%S+)%s*(.*)$')
    cmd = cmd and cmd:lower()
    if cmd == 'bank' then
        local ok, why = R.TakeFromBank(false); if not ok then R.Say(why) end
    elseif cmd == 'buy' then
        local ok, why = R.BuyMissing(); if not ok then R.Say(why) end
    elseif cmd == 'add' then
        local item, target = rest:match('^(.-)%s+(%d+)$')
        if not item then item = rest end
        local ok, res, existed = R.Add(item, target and tonumber(target) or nil)
        if not ok then R.Say(res) else R.Say((existed and '%s is already listed.' or 'Added %s.'):format(R.ItemLabel(res))) end
    elseif cmd == 'list' then
        local plan = R.Plan()
        if not plan.rows[1] then R.Say('Your list is empty.') end
        for _, row in ipairs(plan.rows) do
            R.Say(('%s: %d/%d, bank %s, missing %d'):format(R.ItemLabel(row.id), row.bags, row.target, row.bank and tostring(row.bank) or '?', row.missing))
        end
    else
        if API and API.Open and API.Open('restocker') then return end
        R.Say('Needs NgcFarm: the list page lives in the NgcFarm window.')
    end
    UI.PaintAll()
end
if SlashCmdList then SlashCmdList.NGCFARMRESTOCKER = UI.Slash end
