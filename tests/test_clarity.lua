-- What the settings window tells each class, and why a section is quiet.
local T = dofile("tests/check.lua")
local G = dofile("tests/game.lua")
local U, ns, check = G.U, G.ns, T.check

-- One window per class: the lists are built for the character playing.
G.class = arg and arg[1] or "MAGE"
SlashCmdList.MAYBUFF("")
local gui = MayBuffFrame
local tabs = {}
for _, o in ipairs(U.all) do if o.SetSelected then tabs[#tabs + 1] = o end end

local function text(part)
  for _, o in ipairs(U.all) do
    if o.kind == "FontString" and U.vis(o) and U.inside(o, gui) and U.plain(o.text):find(part, 1, true) then
      return o
    end
  end
end
local function box(part) -- the tick box a text belongs to
  for _, o in ipairs(U.all) do
    if o.kind == "CheckButton" and U.vis(o) and o.text and U.plain(o.text.text):find(part, 1, true) then return o end
  end
end

check(text("Arcane Intellect") and text("Mark of the Wild"), "own and groupmates' buffs are listed")
check(not text("Divine Spirit"), "a talent of another class is not (it never shows)")
check(not text("Battle Shout"), "nor a buff that does nothing for a mage")
check(box("Arcane Intellect").enabled, "own buff can be switched")
check(not box("Mark of the Wild").enabled, "groupmates' buffs are greyed out while that is off")
check(not ns.IsOn("raid:motw") and ns.IsOn("raid:ai"), "and stay out of the preview")
box("Show buffs a groupmate"):Click()
ns.DB().raid.fromOthers = true
ns.RefreshOptions()
check(box("Mark of the Wild").enabled and ns.IsOn("raid:motw"), "switched on: usable and in the preview")
check(not ns.IsOn("raid:bshout"), "what a mage can't use still is not")
check(U.overlaps(gui, "raid page") == 0, "raid page: nothing overlaps")
check(not text("Hidden right now"), "raid buffs show in the open world: no notice")

tabs[2]:Click()
check(text("you're in the open world"), "consumables say why they are hidden")
check(U.overlaps(gui, "consumables page") == 0, "consumables page: nothing overlaps")
G.instance = "party"
U.event("ZONE_CHANGED_NEW_AREA") U.pump()
check(not text("Hidden right now"), "in a dungeon the notice goes away by itself")
ns.DB().cons.where.dungeon = false
ns.RefreshOptions()
check(text("you're in a dungeon"), "dungeons unticked")
G.instance = "pvp"
U.event("ZONE_CHANGED_NEW_AREA") U.pump()
check(text("battleground"), "battleground")
G.instance = "none"
ns.DB().cons.where.world, ns.DB().cons.where.citiesOnly = true, true
U.event("ZONE_CHANGED_NEW_AREA") U.pump()
check(not text("Hidden right now"), "cities only, in Stormwind")
ns.DB().enabled = false
ns.RefreshOptions()
check(text("switched off"), "MayBuff switched off")
ns.DB().cons.enabled = false
ns.RefreshOptions()
check(not text("Hidden right now"), "no notice for a section you switched off yourself")
ns.DB().cons.enabled, ns.DB().enabled = true, true
check(text("Remind me early"), "points to the early reminder")
tabs[3]:Click()
check(text("Remind me early (minutes)"), "which has that name under Rows & order")
T.done()
