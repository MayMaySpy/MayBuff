-- Buff changes that cannot matter are skipped; every one that can is noticed.
local T = dofile("tests/check.lua")
local G = dofile("tests/game.lua")
local U, ns = G.U, G.ns
local check = T.check
local AI = "Spell 1459"

-- Auras with IDs, and events that say what changed, as the game sends them.
local up, nextID = { player = {} }, 0
local reads = 0
local function find(unit, key, v)
  reads = reads + 1
  for _, a in pairs(up[unit] or {}) do if a[key] == v then return a end end
end
C_UnitAuras.GetAuraDataBySpellName = function(unit, name) return find(unit, "name", name) end
C_UnitAuras.GetPlayerAuraBySpellID = function(id) return find("player", "spellId", id) end
local function add(unit, spell, name)
  nextID = nextID + 1
  local a = { auraInstanceID = nextID, spellId = spell, name = name or "Spell " .. spell, expirationTime = 0 }
  up[unit] = up[unit] or {}
  up[unit][nextID] = a
  U.event("UNIT_AURA", unit, { addedAuras = { a } })
  return nextID
end
local function drop(unit, id)
  up[unit][id] = nil
  U.event("UNIT_AURA", unit, { removedAuraInstanceIDs = { id } })
end
local function busy(fn) -- whether fn made MayBuff look again
  U.pump(1)
  reads = 0
  fn()
  U.pump(1)
  return reads > 0
end

ns.Refresh()
check(G.icon("raid:ai") ~= nil, "Intellect is missing")
check(not busy(function() add("player", 99999) end), "an unrelated buff on you: no new look")
check(not busy(function() add("party1", 1459) end), "a groupmate's buff while alone: no new look")
local id
check(busy(function() id = add("player", 1459) end) and not G.icon("raid:ai"), "Intellect cast: the icon goes")
check(busy(function() drop("player", id) end) and G.icon("raid:ai"), "Intellect gone: the icon is back")
check(busy(function() U.event("UNIT_AURA", "player") end), "an event without details: look again")
check(busy(function() U.event("UNIT_AURA", "player", { isFullUpdate = true }) end), "a full update: look again")
local hidden = {}
issecretvalue = function(v) return v == hidden end
check(busy(function() U.event("UNIT_AURA", "player", { addedAuras = { { name = hidden, spellId = hidden } } }) end),
  "details the game hides: look again")
check(busy(function() U.event("UNIT_AURA", "player", { removedAuraInstanceIDs = hidden }) end), "a hidden list: look again")
issecretvalue = nil

-- A burst is answered at most twice a second.
local n, real = 0, C_UnitAuras.GetAuraDataBySpellName
C_UnitAuras.GetAuraDataBySpellName = function(...) n = n + 1 return real(...) end
U.pump(1)
ns.Refresh()
local per = n
n = 0
for _ = 1, 40 do U.event("UNIT_AURA", "player") U.pump(0.05) end
check(n <= per * 5, "2 seconds of constant events: at most 5 looks (" .. n / per .. ")")
C_UnitAuras.GetAuraDataBySpellName = real

-- The 2-second look only where something changes without an event.
U.pump(1)
check(not busy(function() U.tick() end), "alone, nothing running out: the ticker rests")
up.party1 = nil
G.group = { party1 = "PRIEST", party2 = "WARRIOR" } -- a warrior has no use for Intellect
U.event("GROUP_ROSTER_UPDATE") U.pump(1)
check(not busy(function() U.tick() end), "in a group, nobody moved: nothing is read again")
local far = {}
UnitInRange = function(u) return not far[u], true end
check(G.icon("raid:ai").count == "0/2", "both in range")
far.party1 = true
U.tick() U.pump(1)
check(G.icon("raid:ai").count == nil, "a groupmate walks off: not counted")
far.party1 = nil
U.tick() U.pump(1)
check(G.icon("raid:ai").count == "0/2", "and back: counted")
check(not busy(function() add("party1", 99999) end), "an unrelated buff on a groupmate: no new look")
check(busy(function() id = add("party1", 1459) end) and G.icon("raid:ai").count == "1/2", "Intellect on a groupmate counts")
check(busy(function() drop("party1", id) end) and G.icon("raid:ai").count == "0/2", "and no longer once it is gone")

-- Buffs come and go at random, in and out of fights: what shows is always
-- what a fresh look would show.
G.instance = "party"
ns.DB().cons.chili, ns.DB().cons.force, ns.DB().cons.camp = true, true, true
for i, s in ipairs(ns.D.STATS) do ns.CDB().stats[s.key] = i <= 4 or nil end
U.event("PLAYER_ENTERING_WORLD") U.pump(1)
local pool = { 1459, 99999, 88888 }
local function pick(list)
  for _, e in ipairs(list) do
    local id = type(e) == "table" and e[2] or e
    if type(id) == "number" then pool[#pool + 1] = id end
  end
end
pick(ns.D.FLASKS) pick(ns.D.DRINKS) pick(ns.D.CHILI) pick(ns.D.MINOR_FORCE) pick(ns.D.FOOD_BUFFS) pick(ns.D.EATING)
pool[#pool + 1] = ns.D.WELL_FED
pool[#pool + 1] = ns.D.CAMP_BENEFITS
for i = 1, 4 do pick(ns.D.STATS[i].items) end
for _, b in ipairs(ns.D.RAID_BUFFS) do pick(b.names) end
local dead, carried, slots = {}, {}, { [0] = {}, {} }
for _, e in ipairs(ns.D.FLASKS) do slots[0][e[1]] = true end
C_Container.GetContainerNumSlots = function(bag) return slots[bag] and 40 or 0 end
C_Container.GetContainerItemID = function(bag, slot)
  local ids = {}
  for id in pairs(slots[bag]) do ids[#ids + 1] = id end
  table.sort(ids)
  return ids[slot]
end
UnitIsDeadOrGhost = function(u) return dead[u] == true end
C_Item.GetItemCount = function(i) return carried[i] == nil and 3 or carried[i] end
local function shown()
  local t = {}
  for _, o in ipairs(U.all) do
    if o.entry and U.vis(o) then t[#t + 1] = o.entry.key .. "=" .. tostring(o.entry.count) .. ":" .. tostring(o.entry.unit) end
  end
  table.sort(t)
  return table.concat(t, " ")
end
math.randomseed(7)
local wrong, seen, kinds = 0, {}, 0
for step = 1, 3000 do
  local unit = ({ "player", "player", "party1", "party2" })[math.random(4)]
  local ids = {}
  for k in pairs(up[unit] or {}) do ids[#ids + 1] = k end
  table.sort(ids)
  if #ids > 0 and math.random() < 0.3 + #ids / 12 then drop(unit, ids[math.random(#ids)])
  elseif math.random() < 0.1 then add(unit, 77777, "Use " .. ns.D.FLASKS[1][1]) -- known by name only
  else add(unit, pool[math.random(#pool)]) end
  if math.random() < 0.02 then
    U.combat = not U.combat
    U.event(U.combat and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
  end
  local r = math.random()
  if r < 0.05 then far.party1 = not far.party1
  elseif r < 0.1 then dead.party2 = not dead.party2
  elseif r < 0.12 then
    dead.player = not dead.player
    U.event(dead.player and "PLAYER_DEAD" or "PLAYER_ALIVE")
  elseif r < 0.2 then
    local f = ns.D.FLASKS[math.random(#ns.D.FLASKS)][1]
    carried[f] = carried[f] ~= 0 and 0 or 2
    local bag = math.random(0, 1)
    for b = 0, 1 do slots[b][f] = nil end
    if carried[f] > 0 then slots[bag][f] = true end
    U.event("BAG_UPDATE", 0) U.event("BAG_UPDATE", 1)
    U.event("BAG_UPDATE_DELAYED")
  elseif r < 0.22 then
    G.group.party3 = not G.group.party3 and "MAGE" or nil
    U.event("GROUP_ROSTER_UPDATE")
  end
  if math.random() < 0.5 then
    U.pump(0.6)
    U.tick()
    U.pump(0.6)
    if not U.combat then
      local was = shown()
      ns.Refresh()
      if was ~= shown() then wrong = wrong + 1 end
      if not seen[was] then seen[was] = true kinds = kinds + 1 end
    end
  end
end
check(wrong == 0 and kinds > 50, "3000 random changes: never out of date (" .. wrong .. " wrong, " .. kinds .. " different states)")
U.combat = false
dead, far, carried = {}, {}, {}
U.event("PLAYER_REGEN_ENABLED")

-- The kept item lists follow the user's changes.
up = { player = {} }
G.group = {}
ns.Refresh()
check(G.icon("cons:flask") ~= nil, "a flask is missing")
ns.CatAdd("flask", 4242, 4243)
ns.Refresh()
check(G.icon("cons:flask").item == 4242, "an added flask is offered at once")
check(busy(function() id = add("player", 4243) end) and not G.icon("cons:flask"), "and its buff counts")
drop("player", id)
ns.CatRemove("flask", { item = 4242, buff = 4243 })
U.pump(1)
check(G.icon("cons:flask").item ~= 4242, "a removed one is not")

-- Loot: only what a reminder uses makes it look.
local looks = 0
local collect = GetRealZoneText
GetRealZoneText = function() looks = looks + 1 return collect() end -- read while picking a flask
local function loot(id, n)
  U.pump(1)
  looks = 0
  slots[1][id], carried[id] = n > 0 or nil, n
  U.event("BAG_UPDATE", 1) U.event("BAG_UPDATE_DELAYED") U.pump(1)
  return looks > 0
end
loot(31337, 1)
check(not loot(31338, 1) and not loot(31338, 5), "junk looted: no new look")
local flask = G.icon("cons:flask").item
check(loot(flask, 7) and G.icon("cons:flask").count == 7, "the flask it offers: counted again")
check(loot(flask, 0) and G.icon("cons:flask").item ~= flask, "used up: the next one is offered")
GetRealZoneText = collect

-- A buff that runs out: shown from the row's warning time on, in time.
ns.DB().rows[ns.RowOf("cons:flask")].warn = 2
id = add("player", ns.D.FLASKS[1][2])
up.player[id].expirationTime = U.now + 200
ns.Refresh()
local function run(sec) for _ = 1, sec / 2 do U.pump(2) U.tick() end U.pump(0.6) end
run(60)
check(not G.icon("cons:flask"), "140 seconds left: nothing yet")
run(24)
check(G.icon("cons:flask") and G.icon("cons:flask").count == "2m", "under 2 minutes: it shows")
run(60)
local left = G.icon("cons:flask").count:match("^(%d+)s$")
check(left and math.abs(left - (up.player[id].expirationTime - U.now)) <= 3, "the last minute counts down (" .. tostring(left) .. "s)")

-- An item or spell the game has no data for is asked for once, not for ever.
local asks, bagItem = 0, 5555
C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end
C_Container.GetContainerItemID = function() return bagItem end
C_Item.GetItemInfoInstant = function(i) return i, "", "", "", 1, i >= 5555 and 0 or 2, 1 end
C_Item.IsItemDataCachedByID = function() return false end
local answer = false
C_Item.RequestLoadItemDataByID = function(i)
  asks = asks + 1
  C_Timer.After(0.05, function() U.event("ITEM_DATA_LOAD_RESULT", i, answer) end)
end
U.event("PLAYER_ENTERING_WORLD") U.pump(20)
check(asks == 1, "data that never loads: asked once (" .. asks .. ")")
answer = true
U.event("PLAYER_ENTERING_WORLD") U.pump(20)
check(asks == 2, "and again after a loading screen")
C_Item.IsItemDataCachedByID = function() return true end
U.event("PLAYER_ENTERING_WORLD") U.pump(1)
C_Item.GetItemSpell = function() return "Spell " .. ns.D.FOOD_SPELLS[1], 1 end
bagItem = 5556
U.event("BAG_UPDATE_DELAYED") U.pump(1)
check(G.icon("cons:food") and G.icon("cons:food").item == 5556, "food that did load is offered")
U.chat = {}
SlashCmdList.MAYBUFF("perf")
check(U.said("looks"), "/maybuff perf says how often it looked")
T.done()
