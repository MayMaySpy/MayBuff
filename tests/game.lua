-- A small fake game around MayBuff: a mage in Stormwind with the usual bags.
-- G.auras[name] = true gives the player a buff, G.unitAuras[unit] = { [name] =
-- true } a groupmate; G.group lists party units (raid1.. with G.raid).
local U = dofile("tests/uistub.lua")
local G = { U = U, ns = {}, auras = {}, group = {}, instance = "none", known = true,
  class = "MAGE", roles = {}, mainTanks = {}, unitAuras = {} }

local function yes() return true end
local function no() return false end
UnitClass = function(u) local c = G.group[u] or G.class return c, c end
UnitExists = function(u) return u == "player" or G.group[u] ~= nil end
UnitIsPlayer, UnitIsConnected, UnitIsVisible = yes, yes, yes
UnitIsUnit = function(a, b) return a == b end
UnitIsDeadOrGhost, UnitOnTaxi = no, no
UnitInRange = function() return true, true end
IsInRaid = function() return G.raid == true end
UnitGroupRolesAssigned = function(u) return G.roles[u] or "NONE" end
GetPartyAssignment = function(what, u) return what == "MAINTANK" and G.mainTanks[u] == true end
GetRaidRosterInfo = function(i) return "raid" .. i, 0, 1 end
IsInGroup = function() return next(G.group) ~= nil end
GetNumSubgroupMembers = function() local n = 0 for _ in pairs(G.group) do n = n + 1 end return n end
GetNumGroupMembers = GetNumSubgroupMembers
IsInInstance = function() return G.instance ~= "none", G.instance end
GetRealZoneText = function() return "Stormwind City" end
RegisterStateDriver, UnregisterStateDriver, hooksecurefunc = no, no, no
IsSpellKnown = function() return G.known end
C_Spell = { GetSpellName = function(i) return "Spell " .. i end, GetSpellTexture = function() return 1 end }
C_UnitAuras = {
  GetAuraDataBySpellName = function(unit, name)
    local has = unit == "player" and G.auras or G.unitAuras[unit] or {}
    if has[name] then return { expirationTime = 0 } end
  end,
  GetPlayerAuraBySpellID = function(id) if G.auras["Spell " .. id] then return { expirationTime = 0 } end end,
}
C_Map = { GetBestMapForUnit = function() return 1453 end }
C_Item = {
  GetItemNameByID = function(i) return "Item " .. i end, GetItemIconByID = function() return 1 end,
  GetItemCount = function() return 3 end, IsUsableItem = yes,
  GetItemInfoInstant = function(i) return i, "", "", "", 1, 2, 1 end,
  GetItemSpell = function(i) return "Use " .. i, i + 1 end,
  GetItemInfo = function(i) return "Item " .. i, nil, 1, 1, 1 end,
}
GetInventoryItemID = function() return 1 end
GetWeaponEnchantInfo = no
C_Container = { GetContainerNumSlots = function() return 0 end, GetContainerItemID = no }

for _, file in ipairs({ "Data", "MayBuff", "Options" }) do
  assert(loadfile(file .. ".lua"))("MayBuff", G.ns)
end
U.event("ADDON_LOADED", "MayBuff")
U.event("PLAYER_LOGIN")
U.event("PLAYER_ENTERING_WORLD")
U.pump()

-- The reminder shown for a key, or nil.
function G.icon(key)
  for _, o in ipairs(U.all) do
    if o.entry and o.entry.key == key and U.vis(o) then return o.entry, o end
  end
end
return G
