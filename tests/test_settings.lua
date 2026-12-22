-- The settings window: every control on every page, with the real addon code.
local T = dofile("tests/check.lua")
local G = dofile("tests/game.lua")
local U, ns = G.U, G.ns

ns.CDB().flask, ns.CDB().weapon = "order", "order"
ns.AddRow()
SlashCmdList.MAYBUFF("")
local gui = MayBuffFrame
T.check(gui and gui:IsShown(), "/maybuff opens the window")

local tabs = {}
for _, o in ipairs(U.all) do if o.SetSelected then tabs[#tabs + 1] = o end end
T.check(#tabs == 4, "four pages")
for i, t in ipairs(tabs) do
  t:Click()
  U.pump()
  T.check(U.overlaps(gui, "page " .. i) == 0, "page " .. i .. ": nothing overlaps")
end

tabs[2]:Click()
U.find(gui, "Edit"):Click()
local editor = MayBuffOrderEditor
T.check(editor and editor:IsShown(), "Edit opens the My order list")
T.check(U.overlaps(editor, "My order") == 0, "My order: nothing overlaps")
local first = ns.OrderList("flask")[1][1]
for _, o in ipairs(U.all) do -- the first row's down arrow
  if o.parent and o.parent.down == o and U.vis(o) and o.enabled then o:Click() break end
end
T.check(ns.OrderList("flask")[2][1] == first, "the arrows sort the list")
editor:Hide()

local clicks = 0
for _, t in ipairs(tabs) do
  t:Click()
  clicks = clicks + U.clickAll(gui, function(o)
    if editor:IsShown() then editor:Hide() end
    return o.SetSelected
  end)
end
T.check(clicks > 200, "every control and menu entry works (" .. clicks .. " clicks)")

gui:Show()
ns.SetPreview(true)
gui:Hide()
T.check(not ns.IsPreviewing(), "closing the window ends the preview")
gui:Show()
ns.RefreshOptions()
local before = U.menus
for _ = 1, 20 do ns.RefreshOptions() end
T.check(U.menus == before, "menus are not rebuilt while nothing changes")
T.done()
