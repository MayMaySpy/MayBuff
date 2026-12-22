-- Thorns: a druid's buff that only tanks should get.
local T = dofile("tests/check.lua")
local G = dofile("tests/game.lua")
local U, ns, check = G.U, G.ns, T.check
local THORNS = "Spell 467"

local function group(units, roles)
  G.group, G.roles = units, roles or {}
  U.event("GROUP_ROSTER_UPDATE") U.pump()
end

group({ party1 = "WARRIOR" }, { party1 = "TANK" })
check(G.icon("raid:thorns") == nil, "not for a mage")

G.class = "DRUID"
U.event("PLAYER_LOGIN") U.pump()
local e = G.icon("raid:thorns")
check(e and e.type == "spell" and e.unit == "party1", "a tank without it: a click casts it on the tank")
check(e and e.spell == 9910 and e.count == nil, "highest rank, no count for a single tank")

G.unitAuras.party1 = { [THORNS] = true }
U.event("UNIT_AURA", "party1") U.pump()
check(G.icon("raid:thorns") == nil, "gone once the tank has it")
G.unitAuras = {}

group({ party1 = "WARRIOR", party2 = "PRIEST" }, { party1 = "DAMAGER", party2 = "HEALER" })
check(G.icon("raid:thorns") == nil, "nobody is tank: no reminder")
check(G.icon("raid:motw") ~= nil, "Mark of the Wild still counts everyone")
group({})
check(G.icon("raid:thorns") == nil, "alone: no reminder")

group({ party1 = "ROGUE" }, { player = "TANK" })
e = G.icon("raid:thorns")
check(e and e.unit == "player", "you are the tank: casts it on you")

G.roles = { party1 = "TANK" }
U.event("PLAYER_ROLES_ASSIGNED") U.pump()
e = G.icon("raid:thorns")
check(e and e.unit == "party1", "a role change is picked up")

G.raid = true
G.mainTanks = { raid2 = true }
group({ raid1 = "DRUID", raid2 = "WARRIOR", raid3 = "PALADIN", raid4 = "MAGE" }, { raid3 = "TANK" })
e = G.icon("raid:thorns")
check(e and e.count == "0/2" and e.unit == "raid2", "raid: main tanks count as well as the tank role")
G.raid, G.mainTanks = false, {}

issecretvalue = function(v) return v == "hidden" end
group({ party1 = "WARRIOR" }, { party1 = "hidden" })
check(G.icon("raid:thorns") == nil, "a role the game hides is not taken for a tank")

group({ party1 = "WARRIOR" }, { party1 = "TANK" })
ns.DB().raid.checkGroup = false
U.event("GROUP_ROSTER_UPDATE") U.pump()
check(G.icon("raid:thorns") == nil, "counting groupmates off: only you, if you are the tank")
ns.DB().raid.checkGroup = true
ns.DB().raid.buffs.thorns = false
U.event("GROUP_ROSTER_UPDATE") U.pump()
check(G.icon("raid:thorns") == nil, "can be switched off")
T.done()
