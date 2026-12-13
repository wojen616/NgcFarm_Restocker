"""NgcFarm_Restocker inside the real NgcFarm window: NgcFarm's own test harness (tools/test_main_window.lua,
mocked WoW API, Lua 5.1) loads NgcFarm's UI and Modules, then Restocker registers, its page is built with
the real NgcFarm look (NgcFarmAPI.UI), it keeps its data in NgcFarmDB.modules.restocker and the module
menu shortcut opens its page.
NgcFarm checkout: $NGCFARM or ../NgcFarm. Skipped when it is not there.
Run: python3 -m unittest tools/test_with_ngcfarm.py"""
import os
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
NGCFARM = pathlib.Path(os.environ.get('NGCFARM', ROOT.parent / 'NgcFarm'))
HARNESS = NGCFARM / 'tools' / 'test_main_window.lua'
RUNNER = 'local failed = 0\nfor _, name in ipairs(order) do'

TEST = r'''
test('Restocker: page in the NgcFarm window', function()
    for _, name in ipairs({'MapOverlay.lua', 'Modules.lua', 'UI.lua'}) do
        assert(loadchunk(read(name), '@' .. name))('NgcFarm', ns)
    end
    local M = getmetatable(UIParent)
    for _, k in ipairs({'EnableKeyboard', 'SetPropagateKeyboardInput', 'EnableMouseWheel', 'SetTexCoord',
        'SetWordWrap', 'SetDisabledTexture', 'SetAlpha', 'SetDrawLayer', 'SetHeight', 'SetJustifyH'}) do M[k] = M[k] or function() end end
    function M:GetHighlightTexture() return CreateFrame() end
    function M:IsVisible() return self.shown ~= false end
    NUM_BAG_SLOTS, NUM_REAGENTBAG_SLOTS = 4, 0
    local bag = {{id = 5140, n = 5}}
    C_Container = {GetContainerNumSlots = function(b) return b == 0 and 4 or 0 end,
        GetContainerNumFreeSlots = function(b) return 3, 0 end,
        GetContainerItemInfo = function(b, s) local it = b == 0 and bag[s]; if it then return {itemID = it.id, stackCount = it.n, isLocked = false} end end}
    C_Item = {GetItemInfoInstant = function(id) return id end, GetItemInfo = function(id) return 'Item ' .. id, nil, 1, 1, 1, 'x', 'y', 20 end,
        GetItemIconByID = function() return 'icon' end}
    local rns = {}
    local root = RS_ROOT
    for _, name in ipairs({'Core.lua', 'UI.lua'}) do
        local f = assert(io.open(root .. '/' .. name, 'rb')); local text = f:read('*a'); f:close()
        assert(loadchunk(text, '@' .. name))('NgcFarm_Restocker', rns)
    end
    local R = rns.R
    R._events.scripts.OnEvent(R._events, 'PLAYER_LOGIN')
    assert(NgcFarmDB.modules.restocker and #NgcFarmDB.modules.restocker.items == 0, 'empty list in NgcFarmDB.modules.restocker')
    ns.UI:Toggle()
    local panel = ns.UI.panel
    local button
    for _, b in ipairs(panel.moduleButtons) do if b.moduleID == 'restocker' then button = b end end
    assert(button and button:GetText():find('Restocker', 1, true) and button:GetText():find('NgcFarm_Restocker\\Media\\restocker', 1, true), 'Modules entry with icon')
    button.scripts.OnClick(button)
    local page = panel.modulePages.restocker
    assert(panel.tab == 'module:restocker' and page and not page.error, page and page.error and page.error:GetText())
    assert(page.logo and page.list and page.take and page.buy and page.toggles.useBank, 'page built')
    assert(R.Add(5140, 20))
    R.UI.Paint()
    assert(page.list.rows[1].missing:GetText():find('15', 1, true), page.list.rows[1].missing:GetText())
    assert(NgcFarmDB.modules.restocker.items[1].id == 5140)
    local sc = ns.Modules.Shortcut and ns.Modules.Shortcut('restocker')
    if sc then
        assert(sc.label == 'Restocker' and sc.action == 'Open restock list' and sc.state == 'ready', 'shortcut')
        panel.tabs.history.scripts.OnClick()
        assert(ns.Modules.OpenShortcut('restocker') == true and panel.tab == 'module:restocker', 'opens the page')
    end
end)
'''


@unittest.skipUnless(HARNESS.exists(), 'NgcFarm checkout not found')
class WithNgcFarmTest(unittest.TestCase):
    def test_page_in_ngcfarm(self):
        from lupa.lua51 import LuaRuntime
        text = HARNESS.read_text(encoding='utf-8')
        self.assertIn(RUNNER, text)
        text = text.replace(RUNNER, TEST + "\norder = {'Restocker: page in the NgcFarm window'}\n" + RUNNER)
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.globals().ROOT = str(NGCFARM).replace('\\', '/')
        lua.globals().RS_ROOT = str(ROOT).replace('\\', '/')
        lua.globals().NO_EXIT = True
        lua.execute(text)
        self.assertEqual(lua.globals().TEST_FAILURES, 0)


if __name__ == '__main__':
    unittest.main()
