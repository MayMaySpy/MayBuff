-- When reminders show, hide and what a click does.
local T = dofile("tests/check.lua")
local G = dofile("tests/game.lua")
local U = G.U
local check = T.check
local AI = "Spell 1459"

local e = G.icon("raid:ai")
check(e and e.type == "spell" and e.unit == "player", "missing Intellect shows, a click casts it on you")
check(G.icon("raid:fort") == nil, "no Fortitude reminder for a mage")
check(G.icon("cons:flask") == nil, "no consumables in the open world by default")

G.auras[AI] = true
U.event("UNIT_AURA", "player") U.pump()
check(G.icon("raid:ai") == nil, "gone once you have the buff")

U.combat = true
G.auras[AI] = nil
U.event("PLAYER_REGEN_DISABLED")
U.event("UNIT_AURA", "player") U.pump()
check(G.icon("raid:ai") == nil, "nothing changes in combat")
U.combat = false
U.event("PLAYER_REGEN_ENABLED") U.pump()
check(G.icon("raid:ai") ~= nil, "back right after combat")

G.auras[AI] = true
G.group = { party1 = "PRIEST", party2 = "WARRIOR" }
U.event("GROUP_ROSTER_UPDATE") U.pump()
e = G.icon("raid:ai")
check(e and e.unit == "party1" and e.count == "1/2", "in a group: counts who benefits, targets who lacks it")
G.group = {}
U.event("GROUP_ROSTER_UPDATE") U.pump()

G.instance = "party"
U.event("PLAYER_ENTERING_WORLD") U.pump()
e = G.icon("cons:flask")
check(e and e.type == "item", "in a dungeon: flask reminder, a click uses it")
local _, button = G.icon("cons:flask")
U.fire(button, "PostClick", "MiddleButton")
U.pump()
check(G.icon("cons:flask") == nil, "middle-click hides it")
U.event("PLAYER_ENTERING_WORLD") U.pump()
check(G.icon("cons:flask") ~= nil, "until the next loading screen")

G.ns.DB().enabled = false
G.ns.RequestRefresh() U.pump()
check(G.icon("cons:flask") == nil, "nothing shows while switched off")
T.done()
