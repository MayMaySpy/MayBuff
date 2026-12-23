-- MayBuff: reminders for missing raid buffs and consumables (WoW Forever).
--
-- Rows of icons show what is missing; each row moves on its own, and each
-- reminder can be put in any row. Click an icon to cast the buff or use the
-- item, middle-click it to hide it until the next loading screen. The rows
-- hide in combat (clickable icons cannot change there) and fill in again as
-- soon as combat ends.
--
-- /maybuff          open settings
-- /maybuff unlock   show boxes to drag the rows; /maybuff lock to fix them
-- /maybuff reset    put the rows back in the middle of the screen

local ADDON, ns = ...
local D = ns.D
local TAG = "|cff66ccffMayBuff:|r "
ns.TAG = TAG

local DEFAULTS = {
  enabled = true,
  locked = true,
  assign = {},        -- reminder key -> row number (rows themselves: SetupRows)
  order = {},         -- reminder keys in the order their icons show (ns.OrderedKeys)
  cats = {},          -- the user's changes to the item categories (ns.CatEntries)
  raid = {
    enabled = true,
    buffs = { fort = true, motw = true, thorns = true, ai = true, spirit = true, shadowprot = false,
      bshout = true },
    checkGroup = true,   -- count groupmates in range, not just yourself
    countStyle = "have", -- in a group: "have" shows buffed/total (12/15), "missing" how many lack it
    fromOthers = false,  -- remind me of buffs a groupmate of that class can give
    where = { world = true, dungeon = true, raid = true }, -- also citiesOnly: open world only in capitals
  },
  cons = {
    enabled = true,
    wellFed = true,
    foodHideNone = true, -- no Well Fed reminder while you carry no Well Fed food
    flask = true,
    drink = true,        -- Rumsey Rum, Gordok Green Grog, Kreeg's Stout
    elixirs = true,
    weapon = true,
    weaponOH = true,     -- also the off hand (when it holds a weapon)
    chili = false,       -- Dragonbreath Chili (stacks with Well Fed)
    force = false,       -- Minor Force / Bogling Root (+1 melee damage, stacks with the rest)
    camp = false,
    censer = true,
    where = { world = false, dungeon = true, raid = true },
  },
}
local CHAR_DEFAULTS = {
  stats = {},          -- stat key -> true: remind me of that elixir or scroll
  weapon = "auto",     -- main hand: weapon item group key, "auto", or "order"
  weaponOH = "auto",   -- off hand: weapon item group key, "auto", or "order"
  drink = "auto",      -- drink item ID, or "auto"
  flask = "auto",      -- flask item ID to use, "auto" (the first one in your bags), or "order"
  -- "My order" lists: { { key, on }, ... } top first; nil = every choice, in
  -- the usual order. Keys: weapon group keys, or flask item IDs.
  orders = {},
}

local DB, CDB
local myClass
local dismissed = {}   -- entry key -> true until the next loading screen

---------------------------------------------------------------------------
-- Game API helpers (each guarded: this client mixes old and new APIs)
---------------------------------------------------------------------------

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

local function SpellName(id)
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
  return GetSpellInfo and (GetSpellInfo(id))
end

local function SpellIcon(id)
  if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
  return GetSpellTexture and GetSpellTexture(id)
end

local function ItemIcon(id)
  if C_Item and C_Item.GetItemIconByID then return C_Item.GetItemIconByID(id) end
  return GetItemIcon and GetItemIcon(id)
end

local function Known(id)
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    return C_SpellBook.IsSpellKnown(id)
      or (C_SpellBook.IsSpellInSpellBook and Enum and Enum.SpellBookSpellBank
        and C_SpellBook.IsSpellInSpellBook(id, Enum.SpellBookSpellBank.Player, false))
  end
  return IsSpellKnown and IsSpellKnown(id)
end

-- The highest known spell of a list ordered lowest rank first.
-- Kept until the next full look (StartWatch).
local highest = {}
local function Highest(list)
  local best = highest[list]
  if best == nil then
    best = false
    for i = #list, 1, -1 do
      if Known(list[i]) then best = list[i] break end
    end
    highest[list] = best
  end
  return best or nil
end

local function SpellUsable(id)
  local f = (C_Spell and C_Spell.IsSpellUsable) or IsUsableSpell
  if not f then return true end
  local usable, noMana = f(id)
  if secret(usable) or secret(noMana) then return false end
  return usable or noMana
end

local counts = {} -- item ID -> how many you carry, kept until the bags change
local function ItemCount(id)
  local n = counts[id]
  if not n then
    local f = (C_Item and C_Item.GetItemCount) or GetItemCount
    n = f and f(id) or 0
    counts[id] = n
  end
  return n
end

local function ItemUsable(id)
  local f = (C_Item and C_Item.IsUsableItem) or IsUsableItem
  if not f then return true end
  local usable, noMana = f(id)
  return usable or noMana
end

-- The best item of a list ({ itemID, ... } entries, strongest first) that is
-- in the bags and usable at this level.
local function BestItem(list)
  for _, e in ipairs(list) do
    local id = type(e) == "table" and e[1] or e
    if ItemCount(id) > 0 and ItemUsable(id) then return id end
  end
end

-- What the reminders looked at, noted as they read it: the buffs they asked
-- for (on you by name or spell ID, on groupmates by name) and the auras they
-- found. A buff change that touches none of these cannot change a reminder, so
-- it needs no new refresh (AuraMatters). The answers are kept per unit and
-- used again until such a change; a full look (StartWatch) starts over.
--   blind  an aura was found without an ID to know it by again
--   ticks  something could not be read: look again every 2 seconds
--   at     when time alone changes something (a buff starts running out)
--   range  spell -> unit -> whether they could be given it
local watch = { mine = {}, ids = {}, group = {}, found = {}, range = {}, blind = false, ticks = false }
local auras = {} -- unit -> name or spell ID -> aura or false
local lastFull = 0

local function StartWatch(full)
  watch.ticks, watch.at = false, nil
  wipe(watch.range)
  if not full then return end
  lastFull = GetTime()
  watch.blind = false
  for _, t in ipairs({ watch.mine, watch.ids, watch.group, watch.found, auras, highest, counts }) do wipe(t) end
end

-- Asks for a look at that time.
local function LookAt(at)
  if not watch.at or at < watch.at then watch.at = at end
end

-- Forgets what we know about a unit's buffs. In a raid you are also one of
-- the raid units, so then a change on you forgets everyone.
local function ForgetAuras(unit)
  if unit == "player" and IsInRaid() then wipe(auras) else auras[unit] = nil end
end

local function Keep(unit, key, aura)
  auras[unit] = auras[unit] or {}
  auras[unit][key] = aura
  return aura
end

local function Found(aura)
  local id = aura.auraInstanceID
  if id == nil or secret(id) then watch.blind = true else watch.found[id] = true end
  return aura
end

-- Whether one of a list of aura IDs is one we found.
local function AnyFound(list)
  if secret(list) then return true end
  if not list then return false end
  for _, id in ipairs(list) do
    if watch.blind or secret(id) or watch.found[id] then return true end
  end
  return false
end

-- Whether a UNIT_AURA event can change a reminder. info is the game's list of
-- what changed; without one, or when we may not read it, the answer is yes.
local function AuraMatters(unit, info)
  local mine = unit == "player"
  if not next(watch.group) and not (mine and (next(watch.mine) or next(watch.ids))) then return false end
  if info == nil or secret(info) or secret(info.isFullUpdate) or info.isFullUpdate then return true end
  if AnyFound(info.removedAuraInstanceIDs) or AnyFound(info.updatedAuraInstanceIDs) then return true end
  local added = info.addedAuras
  if secret(added) then return true end
  for _, a in ipairs(added or {}) do
    if secret(a) or secret(a.name) or secret(a.spellId) then return true end
    if a.name and (watch.group[a.name] or (mine and watch.mine[a.name])) then return true end
    if mine and a.spellId and watch.ids[a.spellId] then return true end
  end
  return false
end

-- Aura reads: the aura's data, false while it is not up, nil while the game
-- does not let us read it (then no reminder shows: no false alarms).
local function AuraByName(unit, name)
  if not name then
    watch.ticks = true
    return nil
  end
  watch[unit == "player" and "mine" or "group"][name] = true
  local kept = auras[unit] and auras[unit][name]
  if kept ~= nil then return kept end
  if C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName then
    local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, name, "HELPFUL")
    if not ok or secret(aura) then
      watch.ticks = true
      return nil
    end
    return Keep(unit, name, aura and Found(aura) or false)
  end
  watch.blind = true
  if AuraUtil and AuraUtil.FindAuraByName then
    local n, _, _, _, duration, expirationTime = AuraUtil.FindAuraByName(name, unit, "HELPFUL")
    if n then return { duration = duration, expirationTime = expirationTime } end
    return false
  end
end

local function PlayerAura(id)
  if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
    watch.ids[id] = true
    local kept = auras.player and auras.player[id]
    if kept ~= nil then return kept end
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
    if not ok or secret(aura) then
      watch.ticks = true
      return nil
    end
    return Keep("player", id, aura and Found(aura) or false)
  end
  return AuraByName("player", SpellName(id))
end

-- The first of a list of spell IDs that is up on the player.
local function AnyPlayerAura(list)
  local unknown = false
  for _, id in ipairs(list) do
    local a = PlayerAura(id)
    if a then return a end
    if a == nil then unknown = true end
  end
  if unknown then return nil end
  return false
end

-- Whether a unit has a raid buff (any rank, group version, any caster).
local famNames = {}
local function BuffOn(unit, b)
  local names = famNames[b]
  if not names then
    names = {}
    for i, id in ipairs(b.names) do
      local n = SpellName(id)
      if not n then -- not loaded yet: ask again next time
        watch.ticks = true
        return nil
      end
      names[i] = n
    end
    famNames[b] = names
  end
  local unknown = false
  for _, n in ipairs(names) do
    local a = AuraByName(unit, n)
    if a then return a end
    if a == nil then unknown = true end
  end
  if unknown then return nil end
  return false
end

local function BuffByKey(key)
  for _, b in ipairs(D.RAID_BUFFS) do
    if b.key == key then return b end
  end
end

local function Serves(b, class) return not b.serves or b.serves[class] == true end

local function InstanceKind()
  local _, t = IsInInstance()
  if t == "party" then return "dungeon" end
  if t == "raid" then return "raid" end
  if t == "pvp" or t == "arena" then return "pvp" end
  return "world"
end

local function InCapital()
  local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  if map and D.CAPITAL_MAPS[map] then return true end
  local zone = GetRealZoneText and GetRealZoneText()
  return zone ~= nil and D.CAPITAL_ZONES[zone] == true
end

-- Why a section's reminders are not wanted where you are, or nil when they are.
local function WhereNot(where)
  local kind = InstanceKind()
  if kind == "pvp" then return "you're in a battleground or arena" end
  if where[kind] ~= true then
    return kind == "world" and "you're in the open world" or "you're in a " .. kind
  end
  if kind == "world" and where.citiesOnly and not InCapital() then return "you're not in a capital city" end
end

local function WhereOK(where) return WhereNot(where) == nil end

-- For the settings window: why a switched-on section ("raid" or "cons") shows
-- nothing right now, or nil.
function ns.HiddenWhy(section)
  if not DB[section].enabled then return nil end
  if not DB.enabled then return "MayBuff is switched off" end
  if InCombatLockdown() then return "you're in combat" end
  return WhereNot(DB[section].where)
end

---------------------------------------------------------------------------
-- Group
---------------------------------------------------------------------------

local units = {}
local function GroupUnits()
  wipe(units)
  if IsInRaid() then
    for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
  else
    units[1] = "player"
    for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
  end
  return units
end

local function MySubgroup()
  if not IsInRaid() then return nil end
  for i = 1, GetNumGroupMembers() do
    if UnitIsUnit("raid" .. i, "player") then
      return select(3, GetRaidRosterInfo(i))
    end
  end
end

-- Has the tank role, or is one of the raid's main tanks. A role the game
-- keeps from us counts as no tank.
local function IsTank(unit)
  if UnitGroupRolesAssigned then
    local ok, role = pcall(UnitGroupRolesAssigned, unit)
    if ok and not secret(role) and role == "TANK" then return true end
  end
  if GetPartyAssignment and IsInRaid() then
    local ok, main = pcall(GetPartyAssignment, "MAINTANK", unit)
    if ok and not secret(main) and main then return true end
  end
  return false
end

-- Whether a buff is meant for this unit: its class, and tanks only for some.
local function Wants(b, unit)
  return Serves(b, select(2, UnitClass(unit))) and (not b.tank or IsTank(unit))
end

-- In range for the buff: the spell's own range when the game tells us, else
-- the usual group range check.
local function InRange(unit, spell)
  if UnitIsUnit(unit, "player") then return true end
  if spell and C_Spell and C_Spell.IsSpellInRange then
    local ok, r = pcall(C_Spell.IsSpellInRange, spell, unit)
    if ok and not secret(r) and r ~= nil then return r == true end
  end
  local ok, inRange, checked = pcall(UnitInRange, unit)
  if ok and not secret(inRange) and not secret(checked) and checked then
    return inRange and true or false
  end
  -- Range can't be told: count them if they are near enough to be seen.
  local vok, vis = pcall(UnitIsVisible, unit)
  return vok and not secret(vis) and vis and true or false
end

-- Seconds left on an aura when that is under its row's warning time, else
-- nil (no warning set, no end time, or plenty left).
local function Expiring(aura, key)
  if type(aura) ~= "table" or not ns.RowOf then return nil end
  local row = DB.rows[ns.RowOf(key)]
  local warn = row and (row.warn or 0) * 60 or 0
  if warn <= 0 then return nil end
  local exp = aura.expirationTime
  if not exp or secret(exp) or exp <= 0 then return nil end
  local left = exp - GetTime()
  if left <= 0 then return nil end
  -- When this answer changes: at the warning time, then with each minute shown
  -- and, in the last minute, all the time.
  local at = exp - warn
  if left < warn then at = left > 60 and exp - (math.ceil(left / 60) - 1) * 60 or GetTime() end
  LookAt(at)
  if left < warn then return left end
end

local function FmtLeft(left)
  if left >= 60 then return math.ceil(left / 60) .. "m" end
  return math.floor(left) .. "s"
end

local function Buffable(unit)
  return UnitExists(unit) and UnitIsPlayer(unit) and UnitIsConnected(unit)
    and not UnitIsDeadOrGhost(unit)
end

local function CanGive(unit, spell) return Buffable(unit) and InRange(unit, spell) and true or false end

-- Whether a groupmate came into range or left it (or died, went offline...)
-- since the last refresh; no event tells us. Their buffs are read afresh.
local function RangeChanged()
  local changed = false
  for spell, list in pairs(watch.range) do
    for unit, could in pairs(list) do
      if CanGive(unit, spell) ~= could then
        ForgetAuras(unit)
        changed = true
      end
    end
  end
  return changed
end

-- Groupmates in range who benefit: how many have the buff, how many in all,
-- and the first one without it.
local function Coverage(b, rangeSpell, key)
  local have, total, first = 0, 0, nil
  local sub = b.party and MySubgroup()
  watch.range[rangeSpell] = watch.range[rangeSpell] or {}
  for i, u in ipairs(GroupUnits()) do
    local ok = UnitExists(u) and (not sub or select(3, GetRaidRosterInfo(i)) == sub) and Wants(b, u)
    if ok then
      ok = CanGive(u, rangeSpell)
      watch.range[rangeSpell][u] = ok
    end
    if ok then
      local on = BuffOn(u, b)
      if on and Expiring(on, key) then on = false end -- running out: counts as missing
      if on ~= nil then
        total = total + 1
        if on then have = have + 1 elseif not first then first = u end
      end
    end
  end
  return have, total, first
end

-- Classes of the other groupmates (connected).
local function GroupClasses()
  local set = {}
  for _, u in ipairs(GroupUnits()) do
    if not UnitIsUnit(u, "player") and UnitExists(u) and UnitIsConnected(u) then
      local _, c = UnitClass(u)
      if c then set[c] = true end
    end
  end
  return set
end

---------------------------------------------------------------------------
-- Collecting what is missing
--   entry = { key, type ("spell"/"item"/"macro"/nil), spell, unit, item,
--             macro, icon, label, count, tipSpell, tipItem, note }
---------------------------------------------------------------------------

-- /maybuff debug: how each raid buff you cast counts the group.
function ns.DebugGroup()
  print(TAG .. string.format("group: %s, raid %s, %d members, count groupmates %s",
    tostring(IsInGroup()), tostring(IsInRaid()), GetNumGroupMembers() or 0, tostring(DB.raid.checkGroup)))
  for _, b in ipairs(D.RAID_BUFFS) do
    local single = b.class == myClass and Highest(b.single)
    local group = b.class == myClass and Highest(b.group)
    if single or group then
      local n, gone, notYou, far, has, lacks, unknown = 0, 0, 0, 0, 0, 0, 0
      for _, u in ipairs(GroupUnits()) do
        n = n + 1
        if not Buffable(u) then gone = gone + 1
        elseif not Wants(b, u) then notYou = notYou + 1
        elseif not InRange(u, single or group) then far = far + 1
        else
          local on = BuffOn(u, b)
          if on then has = has + 1 elseif on == false then lacks = lacks + 1 else unknown = unknown + 1 end
        end
      end
      print(string.format("  %s: %d units; offline/dead %d, not for them %d, out of range %d; "
        .. "have %d, missing %d, can't tell %d", b.label, n, gone, notYou, far, has, lacks, unknown))
    end
  end
end

local GROUP_CAST_MIN = 3 -- missing members before the group version (and its reagent) is used

local function CollectRaid(out)
  local rb = DB.raid
  if not rb.enabled or not WhereOK(rb.where) then return end
  local grouped = IsInGroup()
  local others = rb.fromOthers and grouped and GroupClasses() or nil
  for _, b in ipairs(D.RAID_BUFFS) do
    local key = "raid:" .. b.key
    if rb.buffs[b.key] and not dismissed[key] then
      local single = b.class == myClass and Highest(b.single)
      local group = b.class == myClass and Highest(b.group)
      local left
      if single or group then
        local have, total, first
        if grouped and rb.checkGroup then
          have, total, first = Coverage(b, single or group, key)
        elseif Wants(b, "player") then
          local on = BuffOn("player", b)
          left = Expiring(on, key)
          if left then on = false end
          if on ~= nil then
            have, total = on and 1 or 0, 1
            first = not on and "player" or nil
          end
        end
        if total and total > 0 and have < total then
          local missing = total - have
          local spell, unit
          if b.self then
            spell, unit = single, "player"
          elseif group and grouped and first and (missing >= GROUP_CAST_MIN or not single)
              and SpellUsable(group) then
            spell, unit = group, first -- buffs that member's whole party
          else
            spell, unit = single, first or "player"
          end
          if spell then
            out[#out + 1] = {
              key = key, type = "spell", spell = spell, unit = unit,
              icon = SpellIcon(b.single[1]), label = b.label, tipSpell = spell,
              count = total > 1 and (rb.countStyle == "missing" and missing or (have .. "/" .. total))
                or (left and FmtLeft(left)) or nil,
              note = total > 1 and string.format("%d of %d in range are missing it or have it running out.",
                missing, total) or (left and "It is running out.") or nil,
            }
          end
        end
      elseif others and others[b.class] and not b.talent and Wants(b, "player")
          and (function()
            local on = BuffOn("player", b)
            left = Expiring(on, key)
            return on == false or left ~= nil
          end)() then
        out[#out + 1] = {
          key = key, icon = SpellIcon(b.single[1]), label = b.label, tipSpell = b.single[1],
          count = left and FmtLeft(left) or nil,
          note = left and "It is running out. A groupmate can renew it." or "A groupmate can give you this.",
          info = true,
          ask = SpellName(b.single[1]) or b.label,
        }
      end
    end
  end
end

---------------------------------------------------------------------------
-- Editable categories
--   Built-in lists live in Data.lua; what the user changes is saved as
--   overrides, DB.cats[key] = { add = { { item =, buff = }, ... },
--   remove = { ["i<itemID>"] = true, ["b<spellID>"] = true } }, so fixes to
--   the built-in lists still reach everyone. Kinds:
--     items   items to use, each with the buff it gives (elixirs, flasks)
--     weapon  items to put on the weapon (no buff: the enchant is read)
--     buffs   buffs that count (Well Fed's food buffs)
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Well Fed foods in the bags: any item whose use spell carries one of the
-- names in D.FOOD_SPELLS. An item whose data has not loaded yet is asked for
-- and counted once it arrives.
---------------------------------------------------------------------------

-- The item lists as the reminders use them, kept until the bags, the item data
-- or the user's changes make them out of date (ForgetLists).
local lists = { entries = {}, buffs = {}, items = {} }
local function ForgetLists()
  for _, t in pairs(lists) do wipe(t) end
end

-- Item and spell data we asked the game for: "waiting" until its answer comes,
-- then "loaded", or "failed" when it has none. Asked once, so data the game cannot
-- give never keeps us asking.
local askedItem, askedSpell = {}, {}

local foodNames
local isFood, foodScan, foodPending = {}, nil, false

local function FoodNames()
  if foodNames then return foodNames end
  local names, waiting = {}, false
  for _, id in ipairs(D.FOOD_SPELLS) do
    local n = SpellName(id)
    if n then
      names[n] = true
    elseif not askedSpell[id] or askedSpell[id] == "waiting" then
      if not askedSpell[id] and C_Spell and C_Spell.RequestLoadSpellData then
        askedSpell[id] = "waiting"
        C_Spell.RequestLoadSpellData(id)
      end
      waiting = true
    end
  end
  if waiting then return nil end
  foodNames = names
  return names
end

local function IsWellFedFood(id)
  local v = isFood[id]
  if v ~= nil then return v end
  local names = FoodNames()
  if not names then return nil end
  local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  local classID = instant and select(6, instant(id))
  if classID and classID ~= 0 then -- not a consumable
    isFood[id] = false
    return false
  end
  if askedItem[id] ~= "loaded" and C_Item and C_Item.IsItemDataCachedByID
      and not C_Item.IsItemDataCachedByID(id) then
    if askedItem[id] == "failed" then return nil end
    if not askedItem[id] and C_Item.RequestLoadItemDataByID then
      askedItem[id] = "waiting"
      C_Item.RequestLoadItemDataByID(id)
    end
    foodPending = true
    return nil
  end
  local f = (C_Item and C_Item.GetItemSpell) or GetItemSpell
  local spell = f and f(id)
  v = spell ~= nil and names[spell] == true
  isFood[id] = v
  return v
end

-- The Well Fed foods in the bags, each once (cached until the bags change).
local function BagFoods()
  if foodScan then return foodScan end
  local list = {}
  if not FoodNames() then return list end
  local C = C_Container
  local numSlots = (C and C.GetContainerNumSlots) or GetContainerNumSlots
  local itemID = (C and C.GetContainerItemID) or GetContainerItemID
  if not numSlots or not itemID then return list end
  local seen = {}
  local lastBag = type(NUM_BAG_SLOTS) == "number" and NUM_BAG_SLOTS or 4
  for bag = 0, lastBag do
    for slot = 1, numSlots(bag) or 0 do
      local id = itemID(bag, slot)
      if id and not seen[id] and IsWellFedFood(id) then
        seen[id] = true
        list[#list + 1] = id
      end
    end
  end
  foodScan = list
  return list
end

-- Whether a bag change matters: the count of an item we asked about changed,
-- or a Well Fed food came or went. Most loot is neither. Reads only the bags
-- the game named (BAG_UPDATE), or all of them when it named none.
local inBag, changedBags = {}, {} -- bag -> set of the item IDs last seen in it; bag -> true
local function BagsMatter()
  local C = C_Container
  local numSlots = (C and C.GetContainerNumSlots) or GetContainerNumSlots
  local itemID = (C and C.GetContainerItemID) or GetContainerItemID
  if not numSlots or not itemID then
    wipe(counts)
    return true
  end
  local matters, all = false, next(changedBags) == nil
  local function look(id, moved)
    local had = counts[id]
    if had then
      counts[id] = nil
      if ItemCount(id) ~= had then matters = true end
    end
    if moved and IsWellFedFood(id) then
      foodScan, matters = nil, true
      for _, t in pairs(lists) do t.foods = nil end
    end
  end
  for bag = 0, type(NUM_BAG_SLOTS) == "number" and NUM_BAG_SLOTS or 4 do
    if all or changedBags[bag] or not inBag[bag] then
      local old, new = inBag[bag] or {}, {}
      for slot = 1, numSlots(bag) or 0 do
        local id = itemID(bag, slot)
        if id then new[id] = true end
      end
      for id in pairs(new) do look(id, not old[id]) end
      for id in pairs(old) do
        if not new[id] then look(id, true) end
      end
      inBag[bag] = new
    end
  end
  wipe(changedBags)
  return matters
end

local CAT_LIST, CATS = {}, {}
local function AddCat(key, label, kind, builtin, group)
  local c = { key = key, label = label, kind = kind, builtin = builtin, group = group }
  CAT_LIST[#CAT_LIST + 1] = c
  CATS[key] = c
end
do
  local function pairsOf(list)
    local t = {}
    for _, e in ipairs(list) do t[#t + 1] = { item = e[1], buff = e[2] } end
    return t
  end
  AddCat("flask", "Flasks", "items", pairsOf(D.FLASKS), "Consumables")
  AddCat("drink", "Drinks (Rumsey Rum, Gordok Grog...)", "items", pairsOf(D.DRINKS), "Consumables")
  AddCat("chili", "Dragonbreath Chili", "items", pairsOf(D.CHILI), "Consumables")
  AddCat("force", "+1 melee damage", "items", pairsOf(D.MINOR_FORCE), "Consumables")
  AddCat("foods", "Well Fed: foods to eat", "eat", {}, "Consumables")
  -- Its entries beyond your additions: the Well Fed foods found in the bags.
  CATS.foods.extra = function()
    local t = {}
    for _, id in ipairs(BagFoods()) do t[#t + 1] = { item = id } end
    return t
  end
  local food = {}
  for _, id in ipairs(D.FOOD_BUFFS) do food[#food + 1] = { buff = id } end
  AddCat("food", "Well Fed: buffs that count", "buffs", food, "Consumables")
  for _, s in ipairs(D.STATS) do
    AddCat("stat:" .. s.key, s.label .. " elixirs and scrolls", "items", pairsOf(s.items), "Elixirs and scrolls")
  end
  for _, g in ipairs(D.WEAPON_ITEMS) do
    local items = {}
    for _, id in ipairs(g.items) do items[#items + 1] = { item = id } end
    AddCat("weapon:" .. g.key, g.label, "weapon", items, "Weapon stones and oils")
  end
end
ns.CAT_LIST, ns.CATS = CAT_LIST, CATS

local function EntryId(e) return e.item and ("i" .. e.item) or ("b" .. tostring(e.buff)) end
ns.EntryId = EntryId

local function Edits(key)
  ForgetLists() -- whoever asks is about to change them
  local ed = DB.cats[key]
  if not ed then
    ed = { add = {}, remove = {} }
    DB.cats[key] = ed
  end
  ed.add = ed.add or {}
  ed.remove = ed.remove or {}
  return ed
end

-- The buff an item gives (its use spell), once the game has the item loaded.
local function ItemBuff(item)
  local f = (C_Item and C_Item.GetItemSpell) or GetItemSpell
  if not f then return nil end
  local _, spellID = f(item)
  return spellID
end
ns.ItemBuff = ItemBuff

-- The category as it is used: the user's additions first (tried first),
-- then the built-in entries not removed. Each entry gets .added or .builtin.
function ns.CatEntries(key)
  local c, ed, out = CATS[key], DB.cats[key], {}
  if not c then return out end
  local removed = ed and ed.remove or {}
  if ed and ed.add then
    for _, e in ipairs(ed.add) do
      out[#out + 1] = { item = e.item, buff = e.buff or (e.item and ItemBuff(e.item)), added = true }
    end
  end
  for _, e in ipairs(c.builtin) do
    if not removed[EntryId(e)] then out[#out + 1] = { item = e.item, buff = e.buff, builtin = true } end
  end
  if c.extra then
    local listed = {}
    for _, e in ipairs(out) do listed[EntryId(e)] = true end
    for _, e in ipairs(c.extra()) do
      local id = EntryId(e)
      if not removed[id] and not listed[id] then out[#out + 1] = { item = e.item, found = true } end
    end
  end
  return out
end

-- ns.CatEntries, kept. Not while it is incomplete: an added item whose buff
-- the game has not loaded yet, or bags not fully read.
local function Entries(key)
  local list = lists.entries[key]
  if list then return list end
  list = ns.CatEntries(key)
  if CATS[key] and CATS[key].extra and (not foodScan or foodPending) then return list end
  if CATS[key] and CATS[key].kind == "items" then
    for _, e in ipairs(list) do
      if e.added and not e.buff then return list end
    end
  end
  lists.entries[key] = list
  return list
end

-- Every buff that counts for a category. A removed item's buff still counts
-- (you only stop being offered the item); a removed food buff does not.
local function CatBuffs(key)
  if lists.buffs[key] then return lists.buffs[key] end
  local c, list = CATS[key], {}
  if not c then return list end
  local seen = {}
  local function add(id)
    if id and not seen[id] then seen[id] = true; list[#list + 1] = id end
  end
  for _, e in ipairs(Entries(key)) do add(e.buff) end
  if c.kind == "items" then
    for _, e in ipairs(c.builtin) do add(e.buff) end
  end
  if lists.entries[key] then lists.buffs[key] = list end
  return list
end

local function CatItems(key)
  if lists.items[key] then return lists.items[key] end
  local list = {}
  for _, e in ipairs(Entries(key)) do
    if e.item then list[#list + 1] = e.item end
  end
  if lists.entries[key] then lists.items[key] = list end
  return list
end

function ns.CatAdd(key, item, buff)
  local c = CATS[key]
  if not c then return end
  local e = { item = item, buff = buff }
  local id = EntryId(e)
  local ed = Edits(key)
  local wasRemoved = ed.remove[id] ~= nil
  ed.remove[id] = nil
  for _, b in ipairs(c.builtin) do
    if EntryId(b) == id then return true end -- built-in again: un-removing was enough
  end
  if c.extra and wasRemoved then
    for _, b in ipairs(c.extra()) do
      if EntryId(b) == id then return true end -- found in the bags again
    end
  end
  for _, a in ipairs(ed.add) do
    if EntryId(a) == id then return true end
  end
  table.insert(ed.add, 1, e)
  return true
end

function ns.CatRemove(key, entry)
  local id = EntryId(entry)
  local ed = Edits(key)
  for i, a in ipairs(ed.add) do
    if EntryId(a) == id then table.remove(ed.add, i) return end
  end
  ed.remove[id] = true
end

function ns.CatRestore(key)
  DB.cats[key] = nil
  ForgetLists()
end

function ns.CatChanged(key)
  local ed = DB.cats[key]
  return ed ~= nil and (#(ed.add or {}) > 0 or next(ed.remove or {}) ~= nil)
end

local function StatCovered(s)
  local unknown = false
  for _, id in ipairs(CatBuffs("stat:" .. s.key)) do
    local a = PlayerAura(id)
    if a then return a end
    if a == nil then unknown = true end
  end
  if s.family then
    local b = BuffByKey(s.family)
    local on = b and BuffOn("player", b)
    if on then return true end
    if on == nil then unknown = true end
  end
  if unknown then return nil end
  return false
end

-- A hand's stone or oil (slot 16 main hand, 17 off hand). Returns nil when
-- that hand holds no weapon, else whether it has one, and the seconds left
-- when the game says.
local function HandEnchant(slot)
  local id = GetInventoryItemID("player", slot)
  if not id then return nil end
  local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if slot == 17 and info and select(6, info(id)) ~= 2 then return nil end -- shield, held item
  if GetWeaponEnchantInfo then
    local hasMH, msMH, _, _, hasOH, msOH = GetWeaponEnchantInfo()
    local has, ms = hasMH, msMH
    if slot == 17 then has, ms = hasOH, msOH end
    if secret(has) then return nil end
    local left = has and type(ms) == "number" and not secret(ms) and ms > 0 and ms / 1000 or nil
    if left then LookAt(GetTime() + left) end
    return has and true or false, left
  end
  if slot == 16 and C_PaperDollInfo and C_PaperDollInfo.GetTemporaryEnchantmentInfo then
    local ok, data = pcall(C_PaperDollInfo.GetTemporaryEnchantmentInfo, INVSLOT_MAINHAND or 16)
    if ok and not secret(data) then return data ~= nil end
  end
end

-- Whether a hand needs a stone or oil: none on it, or it runs out within the
-- warning time of key's row. Second value: seconds left.
local function HandNeeds(slot, key)
  local has, secs = HandEnchant(slot)
  if has == nil then return false end
  if not has then return true end
  local left = secs and Expiring({ expirationTime = GetTime() + secs }, key)
  return left ~= nil, left
end

local function WeaponFits(group, slot)
  if not group.kind then return true end
  local id = GetInventoryItemID("player", slot)
  local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if not id or not info then return true end
  local _, _, _, _, _, classID, subID = info(id)
  if classID ~= 2 then return false end
  if group.kind == "sharp" then return D.SHARP[subID] == true end
  return D.BLUNT[subID] == true
end

-- The choices a "My order" list can hold, in the usual order.
local function OrderChoices(list)
  local t = {}
  if list == "flask" then
    for _, e in ipairs(Entries("flask")) do if e.item then t[#t + 1] = e.item end end
  else
    for _, g in ipairs(D.WEAPON_ITEMS) do t[#t + 1] = g.key end
  end
  return t
end

-- A "My order" list (list: "weapon", "weaponOH" or "flask"): { { key, on } },
-- the saved order first, then choices it does not hold yet (switched off,
-- except while nothing is saved: then all are on, as in "auto").
function ns.OrderList(list)
  local saved, out, seen = CDB.orders[list], {}, {}
  local valid = {}
  for _, k in ipairs(OrderChoices(list)) do valid[k] = true end
  for _, e in ipairs(saved or {}) do
    if valid[e[1]] and not seen[e[1]] then
      seen[e[1]] = true
      out[#out + 1] = { e[1], e[2] == true }
    end
  end
  for _, k in ipairs(OrderChoices(list)) do
    if not seen[k] then out[#out + 1] = { k, saved == nil } end
  end
  return out
end

function ns.SetOrderList(list, entries) CDB.orders[list] = entries end

-- The stone or oil for a hand: the picked group, the first that fits
-- ("auto"), or the first switched-on one of your order that fits ("order").
local function PickWeaponItem(slot, choice, list)
  if choice == "order" then
    local byKey = {}
    for _, g in ipairs(D.WEAPON_ITEMS) do byKey[g.key] = g end
    for _, e in ipairs(ns.OrderList(list)) do
      local g = byKey[e[1]]
      if e[2] and g and WeaponFits(g, slot) then
        local item = BestItem(CatItems("weapon:" .. g.key))
        if item then return item, g end
      end
    end
    return
  end
  for _, g in ipairs(D.WEAPON_ITEMS) do
    if (choice == "auto" or choice == g.key) and WeaponFits(g, slot) then
      local item = BestItem(CatItems("weapon:" .. g.key))
      if item then return item, g end
    end
  end
end

-- The buff of an item category that is up: by its buff IDs, else by the
-- names of its items' use spells (for items whose buff ID is not known, like
-- the Hyjal flasks, or that differs). A removed built-in still counts.
local useNames = {} -- item ID -> name of its use spell, once loaded
local function CatAura(key)
  local a = AnyPlayerAura(CatBuffs(key))
  if a then return a end
  local c = CATS[key]
  local f = (C_Item and C_Item.GetItemSpell) or GetItemSpell
  if not c or not f then return a end
  local seen = {}
  local function look(id)
    local name = id and (useNames[id] or f(id))
    if not name or seen[name] then return end
    useNames[id], seen[name] = name, true
    local b = AuraByName("player", name)
    if b == nil then a = nil end -- not sure
    return b
  end
  for _, id in ipairs(CatItems(key)) do
    local b = look(id)
    if b then return b end
  end
  for _, e in ipairs(c.builtin) do
    local b = look(e.item)
    if b then return b end
  end
  return a
end

local function ChiliAura() return CatAura("chili") end

local function InHyjal()
  local zone = GetRealZoneText and GetRealZoneText() or ""
  for _, z in ipairs(D.HYJAL_ZONES) do
    if zone:find(z, 1, true) then return true end
  end
  return false
end

local function WellFedAura()
  local a = AuraByName("player", SpellName(D.WELL_FED))
  if a == false then a = AnyPlayerAura(CatBuffs("food")) end
  return a
end

-- fn's answer when on, else nil (never false: false means "missing").
local function When(on, fn)
  if on then return fn() end
  return nil
end

local function CollectCons(out)
  local c = DB.cons
  if not c.enabled or not WhereOK(c.where) then return end

  if c.wellFed and not dismissed["cons:food"] and AnyPlayerAura(D.EATING) == false then
    local aura = WellFedAura()
    local left = Expiring(aura, "cons:food")
    local show = aura == false or left ~= nil
    if show then
      -- The food a click eats: your own additions first, else the found food
      -- with the highest level you can eat.
      local item, best
      for _, e in ipairs(Entries("foods")) do
        if e.item and ItemCount(e.item) > 0 and ItemUsable(e.item) then
          if e.added then item = e.item break end
          local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
          local minLevel = info and select(5, info(e.item)) or 0
          if not best or minLevel > best then item, best = e.item, minLevel end
        end
      end
      local note = left and "Well Fed is running out." or "You are not Well Fed."
      if item then
        out[#out + 1] = {
          key = "cons:food", type = "macro", macro = "/use [nocombat] item:" .. item, item = item,
          icon = ItemIcon(item), label = "Food", tipItem = item,
          count = left and FmtLeft(left) or ItemCount(item), note = note,
        }
      elseif not c.foodHideNone then
        out[#out + 1] = {
          key = "cons:food", icon = SpellIcon(D.WELL_FED), label = "Food", tipSpell = D.WELL_FED,
          count = left and FmtLeft(left) or nil, info = true,
          note = note .. " You carry no Well Fed food.",
        }
      end
    end
  end

  if c.elixirs then
    local used = {} -- an item listed under two ticked stats shows once
    for _, s in ipairs(D.STATS) do
      local key = "stat:" .. s.key
      local cov = When(CDB.stats[s.key] and not dismissed[key], function() return StatCovered(s) end)
      local left = Expiring(cov, key)
      if cov == false or left then
        local item = BestItem(CatItems(key))
        if item and not used[item] then
          used[item] = true
          out[#out + 1] = {
            key = key, type = "macro", macro = "/use [@player] item:" .. item, item = item,
            icon = ItemIcon(item) or SpellIcon(s.icon), label = s.short or s.label, tipItem = item,
            count = left and FmtLeft(left) or ItemCount(item),
            note = left and (s.label .. " is running out.") or nil,
          }
        end
      end
    end
  end

  local flaskAura = When(c.flask and not dismissed["cons:flask"],
    function() return CatAura("flask") end)
  local flaskLeft = Expiring(flaskAura, "cons:flask")
  if flaskAura == false or flaskLeft then
    local item
    local flasks = CatItems("flask")
    for _, id in ipairs(flasks) do
      if id == CDB.flask and ItemCount(id) > 0 and ItemUsable(id) then item = id end
    end
    -- "My order": the first switched-on flask you carry, nothing else.
    local ordered = CDB.flask == "order"
    if ordered then
      for _, e in ipairs(ns.OrderList("flask")) do
        if e[2] and ItemCount(e[1]) > 0 and ItemUsable(e[1]) then item = e[1] break end
      end
    end
    -- "Any": a Hyjal (Natural) flask in its zones, a classic one elsewhere,
    -- else whichever you carry.
    if not item and not ordered then
      local hyjal, fit = InHyjal(), {}
      for _, id in ipairs(flasks) do
        if (D.NATURAL_FLASKS[id] == true) == hyjal then fit[#fit + 1] = id end
      end
      item = BestItem(fit) or BestItem(flasks)
    end
    if item then
      out[#out + 1] = {
        key = "cons:flask", type = "item", item = item, icon = ItemIcon(item), label = "Flask",
        tipItem = item, count = flaskLeft and FmtLeft(flaskLeft) or ItemCount(item),
        note = flaskLeft and "Your flask is running out." or nil,
      }
    end
  end

  -- A picked drink is checked on its own buff (Grog and Kreeg's give
  -- different stats); "any" is happy with any drink buff.
  local pickedDrink
  for _, e in ipairs(Entries("drink")) do
    if e.item == CDB.drink and e.buff then pickedDrink = e end
  end
  local drinkUp = When(c.drink and not dismissed["cons:drink"], function()
    if pickedDrink then return PlayerAura(pickedDrink.buff) end
    return CatAura("drink")
  end)
  local drinkLeft = Expiring(drinkUp, "cons:drink")
  if drinkUp == false or drinkLeft then
    local item
    local drinks = CatItems("drink")
    if pickedDrink and ItemCount(pickedDrink.item) > 0 and ItemUsable(pickedDrink.item) then
      item = pickedDrink.item
    end
    item = item or BestItem(drinks)
    if item then
      out[#out + 1] = {
        key = "cons:drink", type = "item", item = item, icon = ItemIcon(item), label = "Drink",
        tipItem = item, count = drinkLeft and FmtLeft(drinkLeft) or ItemCount(item),
        note = drinkLeft and "Your drink buff is running out." or nil,
      }
    end
  end

  -- Weapons: an icon for each hand that has no stone or oil (or runs out).
  local function Hand(slot, key, choice, label, name)
    if dismissed[key] then return end
    local need, left = HandNeeds(slot, key)
    if not need then return end
    local item = PickWeaponItem(slot, choice, slot == 17 and "weaponOH" or "weapon")
    if not item then return end
    out[#out + 1] = {
      key = key, type = "macro", macro = "/use item:" .. item .. "\n/use " .. slot, item = item,
      icon = ItemIcon(item), label = label, tipItem = item,
      count = left and FmtLeft(left) or ItemCount(item),
      note = name .. (left and " is running out." or " has no stone or oil.") .. " Click to put it on.",
    }
  end
  if c.weapon then Hand(16, "cons:weapon", CDB.weapon, "MH", "Your main hand") end
  if c.weaponOH then Hand(17, "cons:weaponoh", CDB.weaponOH, "OH", "Your off hand") end

  local chili = When(c.chili and not dismissed["cons:chili"], ChiliAura)
  local chiliLeft = Expiring(chili, "cons:chili")
  if chili == false or chiliLeft then
    local item = BestItem(CatItems("chili"))
    if item then
      out[#out + 1] = {
        key = "cons:chili", type = "item", item = item, icon = ItemIcon(item), label = "Chili",
        tipItem = item, count = chiliLeft and FmtLeft(chiliLeft) or ItemCount(item),
        note = chiliLeft and "Dragonbreath Chili is running out."
          or "Stacks with Well Fed. Use it last, close to the pull: it lasts only 10 minutes.",
      }
    end
  end

  local force = When(c.force and not dismissed["cons:force"], function() return CatAura("force") end)
  local forceLeft = Expiring(force, "cons:force")
  if force == false or forceLeft then
    local item = BestItem(CatItems("force"))
    if item then
      out[#out + 1] = {
        key = "cons:force", type = "item", item = item, icon = ItemIcon(item), label = "Force",
        tipItem = item, count = forceLeft and FmtLeft(forceLeft) or ItemCount(item),
        note = forceLeft and "Your +1 melee damage is running out."
          or "+1 melee damage. It stacks with your other buffs.",
      }
    end
  end

  local camp = When(c.camp and not dismissed["cons:camp"], function() return PlayerAura(D.CAMP_BENEFITS) end)
  local campLeft = Expiring(camp, "cons:camp")
  if camp == false or campLeft then
    out[#out + 1] = {
      key = "cons:camp", icon = SpellIcon(D.CAMP_BENEFITS), label = "Camp",
      tipSpell = D.CAMP_BENEFITS, info = true, count = campLeft and FmtLeft(campLeft) or nil,
    }
  end

  local censer = When(c.censer and not dismissed["cons:censer"] and InstanceKind() == "dungeon",
    function() return PlayerAura(D.CENSER_BUFF) end)
  local censerLeft = Expiring(censer, "cons:censer")
  if censer == false or censerLeft then
    local item = BestItem(D.CENSER_ITEMS)
    if item then
      out[#out + 1] = {
        key = "cons:censer", type = "item", item = item, icon = ItemIcon(item),
        label = "Censer", tipItem = item, count = censerLeft and FmtLeft(censerLeft) or nil,
      }
    end
  end
end

---------------------------------------------------------------------------
-- Rows
--   DB.rows    the bars, each { pos, size, spacing, grow, labels }
--   DB.assign  reminder key -> row number (unset: raid buffs row 1, the
--              rest row 2). A row number past the last row means row 1.
---------------------------------------------------------------------------

local MAX_ROWS = 6
ns.MAX_ROWS = MAX_ROWS
-- warn: minutes before a buff runs out that its reminder shows again (0:
-- only once it is gone). glowStyle/glowColor: see ns.GLOW_STYLES/COLORS.
-- perLine: icons on a line before the row starts a new one (0: no limit);
-- lineDir: whether new lines go "DOWN" or "UP".
local ROW_DEFAULTS = { size = 40, spacing = 8, grow = "CENTER", labels = true, warn = 0,
  glowStyle = "none", glowColor = "gold", perLine = 0, lineDir = "DOWN" }

local function NewRow(i)
  local r = { pos = { "CENTER", "CENTER", 0, 200 - (i - 1) * 84 } }
  for k, v in pairs(ROW_DEFAULTS) do r[k] = v end
  return r
end

-- The row a reminder goes into (key like "raid:fort", "cons:food", "stat:int").
function ns.RowOf(key)
  local r = DB.assign[key]
  if not r then r = key:find("^raid:") and 1 or 2 end
  if r > #DB.rows then r = 1 end
  return r
end

function ns.SetRowOf(key, r) DB.assign[key] = r end

-- Every reminder, in the default icon order: the name the settings show,
-- the short label under its icon, a preview icon, and where it is switched
-- on (on/set read and write the saved settings).
local RAID_NAMES = {
  fort = "Power Word: Fortitude", motw = "Mark of the Wild", thorns = "Thorns", ai = "Arcane Intellect",
  spirit = "Divine Spirit", shadowprot = "Shadow Protection", bshout = "Battle Shout",
}
ns.RAID_NAMES = RAID_NAMES
local REMINDERS = {}
local function AddReminder(r) REMINDERS[#REMINDERS + 1] = r end
for _, b in ipairs(D.RAID_BUFFS) do
  local k = b.key
  AddReminder({ key = "raid:" .. k, label = RAID_NAMES[k] or k, short = b.label, section = "raid",
    talent = b.talent, tank = b.tank, class = b.class, serves = b.serves,
    icon = function() return SpellIcon(b.single[1]) end,
    on = function() return DB.raid.buffs[k] == true end,
    set = function(v) DB.raid.buffs[k] = v end })
end
local function ConsReminder(key, field, label, short, icon)
  AddReminder({ key = "cons:" .. key, label = label, short = short, section = "cons", icon = icon,
    on = function() return DB.cons[field] == true end,
    set = function(v) DB.cons[field] = v end })
end
ConsReminder("food", "wellFed", "Well Fed", "Food", function() return SpellIcon(D.WELL_FED) end)
ConsReminder("flask", "flask", "Flask", "Flask", function() return ItemIcon(D.FLASKS[1][1]) end)
ConsReminder("drink", "drink", "Drink (Rumsey Rum, Grog...)", "Drink",
  function() return ItemIcon(D.DRINKS[2][1]) end)
ConsReminder("chili", "chili", "Dragonbreath Chili", "Chili", function() return ItemIcon(D.CHILI[1][1]) end)
ConsReminder("weapon", "weapon", "Main hand stone or oil", "MH",
  function() return ItemIcon(D.WEAPON_ITEMS[1].items[1]) end)
ConsReminder("weaponoh", "weaponOH", "Off hand stone or oil", "OH",
  function() return ItemIcon(D.WEAPON_ITEMS[6].items[1]) end)
ConsReminder("force", "force", "+1 melee damage (Minor Force, Bogling Root)", "Force", function() return ItemIcon(D.MINOR_FORCE[1][1]) end)
ConsReminder("camp", "camp", "Camp Benefits", "Camp", function() return SpellIcon(D.CAMP_BENEFITS) end)
ConsReminder("censer", "censer", "Arcane Censer (in dungeons)", "Censer",
  function() return ItemIcon(D.CENSER_ITEMS[1]) end)
for _, st in ipairs(D.STATS) do
  local k = st.key
  AddReminder({ key = "stat:" .. k, label = st.label, short = st.short or st.label, section = "stat",
    icon = function() return ItemIcon(st.items[1][1]) or SpellIcon(st.icon) end,
    on = function() return CDB.stats[k] == true end,
    set = function(v) CDB.stats[k] = v or nil end })
end
local BY_KEY = {}
for _, r in ipairs(REMINDERS) do BY_KEY[r.key] = r end
ns.REMINDERS = REMINDERS
function ns.LabelOf(key) return BY_KEY[key] and BY_KEY[key].label or key end

-- A raid buff of your own class, and one a groupmate of another class can give
-- you (a talent is left out: that groupmate may not have it).
function ns.IsOwn(r) return r.class == select(2, UnitClass("player")) end
function ns.CanGet(r)
  return not ns.IsOwn(r) and not r.talent and Serves(r, select(2, UnitClass("player")))
end

-- Whether a reminder is switched on and can show for this character, its
-- section included (elixirs also need "Elixirs and scrolls").
function ns.IsOn(key)
  local r = BY_KEY[key]
  if not r or not r.on() then return false end
  if r.section == "raid" then
    return DB.raid.enabled and (ns.IsOwn(r) or (DB.raid.fromOthers and ns.CanGet(r)))
  end
  if r.section == "stat" then return DB.cons.enabled and DB.cons.elixirs end
  return DB.cons.enabled
end

-- DB.order cleaned up: every reminder once. One it does not list yet goes
-- right after the reminder before it in the built-in order (so a new off
-- hand lands next to the main hand). Kept until the order changes.
local rank, ordered = {}, nil
function ns.OrderedKeys()
  if ordered and DB.order == ordered then return ordered end
  local list, seen = {}, {}
  for _, key in ipairs(DB.order) do
    if BY_KEY[key] and not seen[key] then
      list[#list + 1] = key
      seen[key] = true
    end
  end
  for i, r in ipairs(REMINDERS) do
    if not seen[r.key] then
      local at = #list + 1
      local prev = REMINDERS[i - 1] and REMINDERS[i - 1].key
      if prev then
        for n, key in ipairs(list) do
          if key == prev then at = n + 1 break end
        end
      end
      table.insert(list, at, r.key)
      seen[r.key] = true
    end
  end
  DB.order, ordered = list, list
  wipe(rank)
  for i, key in ipairs(list) do rank[key] = i end
  return list
end

-- Moves a reminder one place earlier (dir -1) or later (dir 1) among the
-- switched-on reminders of its own row.
function ns.MoveKey(key, dir)
  if not key then return end
  local list = ns.OrderedKeys()
  local row = ns.RowOf(key)
  local i = rank[key]
  if not i then return end
  local j = i + dir
  while list[j] and (ns.RowOf(list[j]) ~= row or not ns.IsOn(list[j])) do j = j + dir end
  if not list[j] then return end
  list[i], list[j] = list[j], list[i]
  for n, k in ipairs(list) do rank[k] = n end
end

-- Preview: every switched-on reminder in its row, not clickable, with the
-- drag boxes shown. Ends when combat starts or the settings window closes.
local previewing = false
function ns.IsPreviewing() return previewing end

local function CollectPreview(out)
  for _, r in ipairs(REMINDERS) do
    if ns.IsOn(r.key) then
      out[#out + 1] = {
        key = r.key, icon = r.icon(), label = r.short, preview = true,
        note = "Preview of the " .. r.label .. " reminder.",
        -- a sample group count, as it shows in a group
        count = r.key:find("^raid:") and DB.raid.checkGroup
          and (DB.raid.countStyle == "missing" and (r.tank and 1 or 3) or r.tank and "1/2" or "12/15") or nil,
      }
    end
  end
end

local function ByOrder(a, b)
  return (rank[a.key] or 0) < (rank[b.key] or 0)
end

local bars = {}   -- per row: { anchor, mover, buttons, shown, sig }

local function OnEnter(self)
  local e = self.entry
  if not e then return end
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  if e.tipItem then GameTooltip:SetItemByID(e.tipItem)
  elseif e.tipSpell then GameTooltip:SetSpellByID(e.tipSpell)
  else GameTooltip:SetText(e.label or "") end
  if e.note then GameTooltip:AddLine(e.note, 1, 0.82, 0, true) end
  if e.preview then
    GameTooltip:Show()
    return
  end
  if e.ask then
    GameTooltip:AddLine("Click to ask your group for your missing buffs.", 0.6, 0.9, 0.6)
  elseif not e.info then
    GameTooltip:AddLine("Click to " .. (e.type == "spell" and "cast" or "use") .. ".", 0.6, 0.9, 0.6)
  end
  GameTooltip:AddLine("Middle-click to hide until the next loading screen.", 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

local RequestRefresh
local buttonCount = 0

-- Asking the group: a click on a buff a groupmate can give sends one line
-- to party or raid chat naming every such buff you are missing right now.
local askNames = {}   -- filled by each refresh
local lastAsk = 0
local ASK_COOLDOWN = 15

local function GroupChannel()
  if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
      and not IsInGroup(LE_PARTY_CATEGORY_HOME) then
    return "INSTANCE_CHAT"
  end
  if IsInRaid() then return "RAID" end
  if IsInGroup() then return "PARTY" end
end

local function AskForBuffs()
  local channel = GroupChannel()
  if not channel or #askNames == 0 then return end
  local now = GetTime()
  if now - lastAsk < ASK_COOLDOWN then
    print(TAG .. "you just asked. Give your group a moment.")
    return
  end
  lastAsk = now
  local list = askNames[1]
  if #askNames > 1 then
    list = table.concat(askNames, ", ", 1, #askNames - 1) .. " and " .. askNames[#askNames]
  end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  send("Could I get " .. list .. ", please? Thanks!", channel)
end

local function MakeButton(bar)
  buttonCount = buttonCount + 1
  local b = CreateFrame("Button", "MayBuffButton" .. buttonCount, bar.anchor, "SecureActionButtonTemplate")
  b:RegisterForClicks("LeftButtonDown", "LeftButtonUp", "MiddleButtonUp")
  b:Hide()
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("TOPLEFT", -1, 1)
  bg:SetPoint("BOTTOMRIGHT", 1, -1)
  bg:SetColorTexture(0, 0, 0, 0.9)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  b.count:SetPoint("BOTTOMRIGHT", -2, 2)
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  b.label:SetPoint("TOP", b, "BOTTOM", 0, -2)
  b.label:SetJustifyH("CENTER")
  b.label:SetJustifyV("TOP")
  b.label:SetWordWrap(true)
  if b.label.SetMaxLines then b.label:SetMaxLines(2) end
  b:SetScript("OnEnter", OnEnter)
  b:SetScript("OnLeave", GameTooltip_Hide)
  -- Left clicks arrive twice (down and up, both registered for the secure
  -- action), so the ask fires on the release only.
  b:HookScript("PostClick", function(self, button, down)
    if not self.entry or self.entry.preview then return end
    if button == "MiddleButton" then
      dismissed[self.entry.key] = true
      RequestRefresh()
    elseif button == "LeftButton" and not down and self.entry.ask then
      AskForBuffs()
    end
  end)
  bar.buttons[#bar.buttons + 1] = b
  return b
end

-- Only out of combat: sets the secure click action.
local SetGlow
-- Glow around the icons of a row, on a plain child frame of each button (so
-- nothing secure is touched). Styles: marching ants (the game's spell-alert
-- ants), a soft pulse, or a thin solid border; in one of a few colours.
ns.GLOW_STYLES = {
  { "none", "None" }, { "ants", "Marching ants" }, { "pulse", "Soft pulse" }, { "border", "Thin border" },
}
local GLOW_COLORS = {
  { "gold", "Gold", 1, 0.82, 0 }, { "blue", "Blue", 0.27, 0.6, 1 }, { "green", "Green", 0.3, 1, 0.4 },
  { "red", "Red", 1, 0.3, 0.3 }, { "purple", "Purple", 0.75, 0.45, 1 }, { "white", "White", 1, 1, 1 },
}
ns.GLOW_COLORS = GLOW_COLORS

local ANTS_COLS, ANTS_FRAMES, ANTS_STEP = 5, 22, 0.02
local function GlowUpdate(self, elapsed)
  self.t = (self.t or 0) + elapsed
  if self.style == "pulse" then
    self.soft:SetAlpha(0.45 + 0.55 * (0.5 + 0.5 * math.sin(self.t * 4)))
    return
  end
  if self.t < ANTS_STEP then return end
  self.frame = ((self.frame or 0) + math.floor(self.t / ANTS_STEP)) % ANTS_FRAMES
  self.t = self.t % ANTS_STEP
  local cw, ch = 48 / 256, 48 / 256
  local l, t = (self.frame % ANTS_COLS) * cw, math.floor(self.frame / ANTS_COLS) * ch
  self.ants:SetTexCoord(l, l + cw, t, t + ch)
end

local function SizeGlow(b)
  local g = b.mbGlow
  if not g then return end
  local w = b:GetWidth()
  g.ants:SetSize(w * 1.3, w * 1.3)
  g.soft:SetSize(w * 1.45, w * 1.45)
end

SetGlow = function(b, style, colorKey)
  style = style or "none"
  if style ~= "none" and not b.mbGlow then
    local g = CreateFrame("Frame", nil, b)
    g:SetAllPoints()
    g:SetFrameLevel(b:GetFrameLevel() + 3)
    g.soft = g:CreateTexture(nil, "OVERLAY")
    g.soft:SetTexture("Interface\\SpellActivationOverlay\\IconAlert")
    g.soft:SetTexCoord(0.0078125, 0.5078125, 0.27734375, 0.52734375)
    g.soft:SetBlendMode("ADD")
    g.soft:SetPoint("CENTER")
    g.ants = g:CreateTexture(nil, "OVERLAY")
    g.ants:SetTexture("Interface\\SpellActivationOverlay\\IconAlertAnts")
    g.ants:SetBlendMode("ADD")
    g.ants:SetPoint("CENTER")
    -- Thin border: four 2px edges just outside the icon.
    g.edges = {}
    for i, pts in ipairs({
      { "TOPLEFT", -2, 2, "TOPRIGHT", 2, 2 }, { "BOTTOMLEFT", -2, -2, "BOTTOMRIGHT", 2, -2 },
      { "TOPLEFT", -2, 2, "BOTTOMLEFT", -2, -2 }, { "TOPRIGHT", 2, 2, "BOTTOMRIGHT", 2, -2 },
    }) do
      local e = g:CreateTexture(nil, "OVERLAY")
      e:SetPoint(pts[1], pts[2], pts[3])
      e:SetPoint(pts[4], pts[5], pts[6])
      if i <= 2 then e:SetHeight(2) else e:SetWidth(2) end
      g.edges[i] = e
    end
    g:SetScript("OnUpdate", GlowUpdate)
    b.mbGlow = g
    SizeGlow(b)
  end
  local g = b.mbGlow
  if not g then return end
  if style == "none" then g:Hide() return end
  local cr, cg, cb = 1, 0.82, 0
  for _, c in ipairs(GLOW_COLORS) do
    if c[1] == colorKey then cr, cg, cb = c[3], c[4], c[5] end
  end
  g.style = style
  g.ants:SetShown(style == "ants")
  g.soft:SetShown(style == "pulse")
  for _, e in ipairs(g.edges) do
    e:SetShown(style == "border")
    e:SetColorTexture(cr, cg, cb, 1)
  end
  for _, t in ipairs({ g.ants, g.soft }) do
    t:SetDesaturated(true)
    t:SetVertexColor(cr, cg, cb, 1)
  end
  g:SetScript("OnUpdate", style ~= "border" and GlowUpdate or nil)
  g:Show()
end

local function Apply(b, e, row)
  b.entry = e
  b:SetAttribute("type1", e.type)
  b:SetAttribute("spell1", e.type == "spell" and e.spell or nil)
  b:SetAttribute("unit1", e.type == "spell" and e.unit or nil)
  b:SetAttribute("item1", e.type == "item" and ("item:" .. e.item) or nil)
  b:SetAttribute("macrotext1", e.type == "macro" and e.macro or nil)
  b.icon:SetTexture(e.icon or 134400)
  b.icon:SetDesaturated(e.info == true or e.ask ~= nil)
  local text = e.count and tostring(e.count) or ""
  -- Long counts (12/15) get the smaller font so they stay inside the icon.
  b.count:SetFontObject(#text > 3 and "NumberFontNormalSmall" or "NumberFontNormal")
  b.count:SetText(text)
  b.label:SetText(row.labels and e.label or "")
  SetGlow(b, row.glowStyle, row.glowColor)
  b:Show()
end

-- A row's lines: how many icons fit on one, and how far apart lines are
-- (an icon, the gap, and room for the names that hang below it).
local function Lines(row, n)
  local per = (row.perLine or 0) > 0 and math.min(row.perLine, math.max(n, 1)) or math.max(n, 1)
  local lineStep = row.size + row.spacing + (row.labels and 22 or 0)
  return per, lineStep, math.max(math.ceil(n / per), 1)
end

-- Puts icon i of n in its place in the row: lines of up to row.perLine
-- icons, each line grown like the row (centred lines centre on their own).
local function PlaceIcon(f, anchor, row, i, n)
  local size, gap = row.size, row.spacing
  local per, lineStep = Lines(row, n)
  local line, col = math.floor((i - 1) / per), (i - 1) % per
  local x = col * (size + gap)
  local y = line * lineStep * (row.lineDir == "UP" and 1 or -1)
  f:ClearAllPoints()
  if row.grow == "RIGHT" then
    f:SetPoint("LEFT", anchor, "LEFT", x, y)
  elseif row.grow == "LEFT" then
    f:SetPoint("RIGHT", anchor, "RIGHT", -x, y)
  else
    local inLine = math.min(per, n - line * per)
    local width = inLine * size + (inLine - 1) * gap
    f:SetPoint("CENTER", anchor, "CENTER", -width / 2 + size / 2 + x, y)
  end
end

local function Layout(bar, row)
  local size, gap = row.size, row.spacing
  local n = bar.shown
  local per, lineStep, lines = Lines(row, n)
  local width = per * size + math.max(per - 1, 0) * gap
  bar.anchor:SetSize(size, size)
  for i = 1, n do
    local b = bar.buttons[i]
    b:SetSize(size, size)
    -- A label gets the icon's width plus the gap, centred, on up to two lines,
    -- so it never runs into its neighbour.
    b.label:SetWidth(size + gap)
    SizeGlow(b)
    PlaceIcon(b, bar.anchor, row, i, n)
  end
  local side = row.grow == "RIGHT" and "LEFT" or row.grow == "LEFT" and "RIGHT" or "CENTER"
  -- The drag handle is a strip just above the icons (their labels hang
  -- below), so it never covers them; above the top line when lines go up.
  local up = row.lineDir == "UP" and (lines - 1) * lineStep or 0
  bar.mover:ClearAllPoints()
  bar.mover:SetPoint("BOTTOM" .. (side == "CENTER" and "" or side), bar.anchor,
    "TOP" .. (side == "CENTER" and "" or side), 0, 2 + up)
  bar.mover:SetSize(math.max(width, 140), 16)
end

-- What a bar showed last time: a refresh that finds the same leaves its
-- buttons alone.
local function Signature(list, row)
  local parts = { row.size, row.spacing, row.grow, tostring(row.labels), tostring(row.glowStyle),
    tostring(row.perLine), tostring(row.lineDir),
    tostring(row.glowColor), tostring(row.warn), tostring(previewing) }
  for _, e in ipairs(list) do
    parts[#parts + 1] = table.concat({ e.key, tostring(e.type), tostring(e.spell), tostring(e.unit),
      tostring(e.item), tostring(e.count), tostring(e.icon) }, ",")
  end
  return table.concat(parts, ";")
end

local function PlaceAnchor(bar, row)
  local p = row.pos
  bar.anchor:ClearAllPoints()
  bar.anchor:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

-- Ends a drag and saves the spot, relative to the screen centre so it
-- survives resolution changes. Also called as combat starts mid-drag.
local function StopMoving()
  for i, bar in ipairs(bars) do
    if bar.moving then
      bar.moving = false
      bar.anchor:StopMovingOrSizing()
      local row = DB.rows[i]
      if row then
        local cx, cy = bar.anchor:GetCenter()
        local ux, uy = UIParent:GetCenter()
        row.pos = { "CENTER", "CENTER", math.floor(cx - ux + 0.5), math.floor(cy - uy + 0.5) }
        PlaceAnchor(bar, row)
      end
    end
  end
end

local function MakeBar(i)
  local bar = { buttons = {}, shown = 0 }
  local anchor = CreateFrame("Frame", "MayBuffRow" .. i, UIParent)
  anchor:SetClampedToScreen(true)
  anchor:SetFrameStrata("MEDIUM")
  -- Hidden in combat by the game's secure state driver, so the clickable
  -- icons inside never have to be touched there.
  RegisterStateDriver(anchor, "visibility", "[combat] hide; show")
  bar.anchor = anchor

  local mover = CreateFrame("Frame", nil, anchor)
  mover:SetFrameLevel(anchor:GetFrameLevel() + 20)
  local t = mover:CreateTexture(nil, "OVERLAY")
  t:SetAllPoints()
  t:SetColorTexture(0.2, 0.6, 1, 0.6)
  local txt = mover:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  txt:SetPoint("CENTER")
  txt:SetText("Row " .. i .. ": drag here")
  mover:Hide()
  -- The box takes the drag and moves the anchor (and with it the icons).
  mover:EnableMouse(true)
  mover:RegisterForDrag("LeftButton")
  mover:SetScript("OnDragStart", function()
    if (not DB.locked or previewing) and not InCombatLockdown() then
      anchor:SetMovable(true)
      anchor:StartMoving()
      bar.moving = true
    end
  end)
  mover:SetScript("OnDragStop", StopMoving)
  bar.mover = mover
  bars[i] = bar
  return bar
end

-- Out of combat: one bar per row, placed and locked as saved; bars of rows
-- that were removed stay empty and hidden.
local function SyncBars()
  for i, row in ipairs(DB.rows) do
    local bar = bars[i] or MakeBar(i)
    bar.sig = nil
    PlaceAnchor(bar, row)
    bar.mover:SetShown(not DB.locked or previewing)
    bar.anchor:Show()
    RegisterStateDriver(bar.anchor, "visibility", "[combat] hide; show")
  end
  for i = #DB.rows + 1, #bars do
    local bar = bars[i]
    for _, b in ipairs(bar.buttons) do b.entry = nil; b:Hide() end
    bar.shown, bar.sig = 0, nil
    bar.mover:Hide()
    UnregisterStateDriver(bar.anchor, "visibility")
    bar.anchor:Hide()
  end
end

-- Buff changes are only asked for on the units we look at (two to a frame,
-- as the game allows), and not at all in a fight. OnAura is set further down.
local OnAura
local auraFrames, auraKind = {}, "none"
local AURA_PAIRS = { player = { { "player" } }, party = { { "party1", "party2" }, { "party3", "party4" } }, raid = {} }
for i = 1, 39, 2 do AURA_PAIRS.raid[#AURA_PAIRS.raid + 1] = { "raid" .. i, "raid" .. i + 1 } end

local function WatchAuras(off)
  local kind = "player"
  if off then kind = "none" elseif next(watch.group) then kind = IsInRaid() and "raid" or "party" end
  if kind == auraKind then return end
  auraKind = kind
  for name, pairsOf in pairs(AURA_PAIRS) do
    local on = name == kind or (name == "player" and kind ~= "none")
    for i, units2 in ipairs(pairsOf) do
      local key = name .. i
      local fr = auraFrames[key]
      if on and not fr then
        fr = CreateFrame("Frame")
        fr:SetScript("OnEvent", function(_, _, unit, info) OnAura(unit, info) end)
        auraFrames[key] = fr
      end
      if on then fr:RegisterUnitEvent("UNIT_AURA", units2[1], units2[2])
      elseif fr then fr:UnregisterEvent("UNIT_AURA") end
    end
  end
end

local lastRefresh = 0
-- keep: use again what is known to be unchanged (see watch); else read it all.
local function Look(keep)
  lastRefresh = GetTime()
  StartWatch(not keep)
  local shown = {} -- per row: its entries
  for i = 1, #DB.rows do shown[i] = {} end
  wipe(askNames)
  if previewing or (DB.enabled and not UnitIsDeadOrGhost("player") and not UnitOnTaxi("player")) then
    local out = {}
    if previewing then
      CollectPreview(out)
    else
      CollectRaid(out)
      CollectCons(out)
    end
    for _, e in ipairs(out) do
      if e.ask then askNames[#askNames + 1] = e.ask end
      local list = shown[ns.RowOf(e.key)]
      list[#list + 1] = e
    end
    ns.OrderedKeys()
    for _, list in ipairs(shown) do table.sort(list, ByOrder) end
  elseif DB.enabled then
    watch.ticks = true -- dead or on a flight: cheap to look, and quick to be back
  end
  for i, row in ipairs(DB.rows) do
    local bar, list = bars[i], shown[i]
    local sig = Signature(list, row)
    if sig ~= bar.sig then
      bar.sig = sig
      for n, e in ipairs(list) do Apply(bar.buttons[n] or MakeButton(bar), e, row) end
      for n = #list + 1, #bar.buttons do
        bar.buttons[n].entry = nil
        bar.buttons[n]:Hide()
      end
      bar.shown = #list
      Layout(bar, row)
    end
  end
end

-- For /maybuff perf: how often we looked and why, and the time it took.
local perf = { since = GetTime(), n = 0, full = 0, ms = 0, max = 0, why = {} }
local clock = debugprofilestop or function() return 0 end

local function Refresh(keep, why)
  if not DB or not bars[1] or InCombatLockdown() then return end -- combat end refreshes
  local start = clock()
  Look(keep)
  local ms = clock() - start
  why = why or "you or combat end"
  perf.n, perf.ms, perf.max = perf.n + 1, perf.ms + ms, math.max(perf.max, ms)
  perf.full = perf.full + (keep and 0 or 1)
  perf.why[why] = (perf.why[why] or 0) + 1
  WatchAuras()
end
ns.Refresh = function() Refresh() end

function ns.Perf()
  print(TAG .. string.format("%d looks (%d full) in %.0f seconds, %.3f ms each, longest %.3f ms.",
    perf.n, perf.full, GetTime() - perf.since, perf.ms / math.max(perf.n, 1), perf.max))
  local list = {}
  for why, n in pairs(perf.why) do list[#list + 1] = why .. " " .. n end
  table.sort(list)
  print(TAG .. table.concat(list, ", "))
  perf = { since = GetTime(), n = 0, full = 0, ms = 0, max = 0, why = {} }
end

-- Game events come in bursts: the first one is answered at once, the rest
-- together, at most every REFRESH_EVERY seconds.
local REFRESH_EVERY = 0.5
-- full: something other than a buff, the bags or time changed.
local pending, pendingFull = false, false
local function EventRefresh(why, full)
  if InCombatLockdown() then return end -- combat end refreshes
  pendingFull = pendingFull or full == true
  if pending then return end
  pending = true
  C_Timer.After(math.max(0.05, REFRESH_EVERY - (GetTime() - lastRefresh)), function()
    local keep = not pendingFull
    pending, pendingFull = false, false
    Refresh(keep, why)
  end)
end

-- For what the user does (settings, hiding an icon): without that wait.
local asked = false
RequestRefresh = function()
  if asked then return end
  asked = true
  C_Timer.After(0.05, function()
    asked = false
    Refresh()
  end)
end
ns.RequestRefresh = RequestRefresh

---------------------------------------------------------------------------
-- Changing rows, position, lock
---------------------------------------------------------------------------

local function NotInCombat()
  if InCombatLockdown() then
    print(TAG .. "can't change the icon rows in combat.")
    return false
  end
  return true
end

function ns.SetPreview(on)
  if on and not NotInCombat() then return end
  previewing = on and true or false
  if InCombatLockdown() then return end -- combat end refreshes
  SyncBars()
  Refresh()
end

function ns.SetLocked(locked)
  if not NotInCombat() then return end
  DB.locked = locked
  SyncBars()
  Refresh()
  if not locked then print(TAG .. "drag the boxes to move the rows, then lock them in /maybuff.") end
end

function ns.AddRow()
  if #DB.rows >= MAX_ROWS or not NotInCombat() then return end
  DB.rows[#DB.rows + 1] = NewRow(#DB.rows + 1)
  SyncBars()
  Refresh()
  return #DB.rows
end

-- Removes a row (default: the last). Its reminders go back to their default
-- row (raid buffs row 1, the rest row 2, or row 1 when only one row is
-- left); the rows after it move up one place.
function ns.RemoveRow(index)
  local n = #DB.rows
  index = index or n
  if n <= 1 or index < 1 or index > n or not NotInCombat() then return end
  table.remove(DB.rows, index)
  for key, r in pairs(DB.assign) do
    if r == index then DB.assign[key] = nil
    elseif r > index then DB.assign[key] = r - 1 end
  end
  SyncBars()
  Refresh()
  return #DB.rows
end

function ns.ResetPosition()
  if not NotInCombat() then return end
  for i, row in ipairs(DB.rows) do row.pos = NewRow(i).pos end
  SyncBars()
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------

local function Merge(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      Merge(dst[k], v)
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
  return dst
end

-- Rows are not in DEFAULTS (a merge would bring back removed rows): two to
-- start with, the first one built from the single row of version 0.1.0.
local function SetupRows()
  if type(DB.rows) ~= "table" or #DB.rows == 0 then
    DB.rows = { NewRow(1), NewRow(2) }
    local r1 = DB.rows[1]
    if DB.pos then r1.pos = DB.pos end
    for k in pairs(ROW_DEFAULTS) do
      if DB[k] ~= nil then r1[k] = DB[k] end
    end
  end
  DB.pos, DB.size, DB.spacing, DB.grow, DB.labels = nil, nil, nil, nil, nil
  for i, row in ipairs(DB.rows) do
    if row.glow ~= nil then -- 0.1.0 had glow on/off
      if row.glowStyle == nil then row.glowStyle = row.glow and "ants" or "none" end
      row.glow = nil
    end
    Merge(row, ROW_DEFAULTS)
    if type(row.pos) ~= "table" then row.pos = NewRow(i).pos end
  end
  -- The off hand was first added at the end of the order: put it after the
  -- main hand, and drop the short-lived shift-click setting.
  if DB.cons then DB.cons.ohShift = nil end
  DB.combatWarn = nil -- the in-combat icons were removed in 0.1.2
  if not DB.ohPlaced and type(DB.order) == "table" then
    for n = #DB.order, 1, -1 do
      if DB.order[n] == "cons:weaponoh" then table.remove(DB.order, n) end
    end
    DB.ohPlaced = true
  end
  -- Well Fed's own warning time became its row's.
  local warn = DB.cons and DB.cons.wellFedWarn
  if warn then
    local row = DB.rows[ns.RowOf("cons:food")]
    if warn > 0 and row and (row.warn or 0) == 0 then row.warn = warn end
    DB.cons.wellFedWarn = nil
  end
end

function ns.DB() return DB end
function ns.CDB() return CDB end
ns.DEFAULTS = DEFAULTS

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local f = CreateFrame("Frame")
local function reg(event) pcall(f.RegisterEvent, f, event) end

reg("ADDON_LOADED")
reg("PLAYER_LOGIN")
reg("PLAYER_ENTERING_WORLD")
reg("PLAYER_REGEN_ENABLED")
reg("PLAYER_REGEN_DISABLED")
reg("GROUP_ROSTER_UPDATE")
reg("PLAYER_ROLES_ASSIGNED")
reg("BAG_UPDATE")
reg("BAG_UPDATE_DELAYED")
reg("GET_ITEM_INFO_RECEIVED")
reg("ITEM_DATA_LOAD_RESULT")
reg("SPELL_DATA_LOAD_RESULT")
reg("UNIT_INVENTORY_CHANGED")
reg("PLAYER_EQUIPMENT_CHANGED")
reg("SPELLS_CHANGED")
reg("PLAYER_LEVEL_UP")
reg("ZONE_CHANGED_NEW_AREA")
reg("PLAYER_ALIVE")
reg("PLAYER_UNGHOST")
reg("PLAYER_DEAD")
reg("PLAYER_CONTROL_GAINED")
reg("UNIT_CONNECTION")

local GROUP_UNIT = { player = true }
for i = 1, 4 do GROUP_UNIT["party" .. i] = true end
for i = 1, 40 do GROUP_UNIT["raid" .. i] = true end

-- What changes without an event is looked at every 2 seconds, and all of it
-- again now and then, to be safe.
local FULL_EVERY = 30
local function Tick()
  if InCombatLockdown() or pending then return end
  if GetTime() - lastFull >= FULL_EVERY then EventRefresh("safety", true)
  elseif watch.ticks then EventRefresh("unreadable")
  elseif watch.at and GetTime() >= watch.at then EventRefresh("time")
  elseif RangeChanged() then EventRefresh("range") end
end

OnAura = function(unit, info)
  if not DB or InCombatLockdown() then return end
  if pending then
    ForgetAuras(unit)
  elseif AuraMatters(unit, info) then
    ForgetAuras(unit)
    EventRefresh("buffs")
  end
end

-- Whether this is the answer to a question of ours; notes how it went.
local function Answered(list, id, ok)
  if list[id] ~= "waiting" then return false end
  list[id] = ok == false and "failed" or "loaded"
  return true
end

f:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "ADDON_LOADED" then
    if arg1 ~= ADDON then return end
    MayBuffDB = Merge(MayBuffDB or {}, DEFAULTS)
    MayBuffCharDB = Merge(MayBuffCharDB or {}, CHAR_DEFAULTS)
    DB, CDB = MayBuffDB, MayBuffCharDB
    SetupRows()
    return
  end
  if not DB then return end

  if event == "PLAYER_LOGIN" then
    _, myClass = UnitClass("player")
    SyncBars()
    C_Timer.NewTicker(2, Tick)
    EventRefresh("login", true)
    -- The settings window itself is built on first /maybuff.
    if ns.RegisterOptionsEntry then ns.RegisterOptionsEntry() end
  elseif event == "PLAYER_ENTERING_WORLD" then
    wipe(dismissed) -- middle-click hides last until the next loading screen
    wipe(askedItem) -- and what did not load gets another try
    wipe(askedSpell)
    foodScan, foodPending = nil, false
    ForgetLists()
    EventRefresh("loading screen", true)
  elseif event == "PLAYER_REGEN_DISABLED" then
    StopMoving() -- fires just before the lockdown starts
    WatchAuras(true) -- a flood in a fight, and nothing we show then
    if previewing then
      previewing = false
      if ns.RefreshOptions then ns.RefreshOptions() end
    end
  elseif event == "PLAYER_REGEN_ENABLED" then
    SyncBars() -- a preview that combat ended leaves its drag boxes to hide
    Refresh()
  elseif event == "UNIT_CONNECTION" then
    if GROUP_UNIT[arg1] then
      ForgetAuras(arg1)
      EventRefresh("connection")
    end
  elseif event == "BAG_UPDATE" then
    if arg1 then changedBags[arg1] = true end
  elseif event == "BAG_UPDATE_DELAYED" then
    if BagsMatter() then EventRefresh("bags") end
  elseif event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT"
      or event == "SPELL_DATA_LOAD_RESULT" then
    -- Only a food scan that was waiting for this needs redoing.
    if Answered(event == "SPELL_DATA_LOAD_RESULT" and askedSpell or askedItem, arg1, arg2) then
      foodPending = false
      foodScan = nil
      ForgetLists()
      EventRefresh("item data")
    end
  elseif event == "UNIT_INVENTORY_CHANGED" then
    if arg1 == "player" then EventRefresh("gear") end
  else
    EventRefresh(event, true)
  end
end)

---------------------------------------------------------------------------
-- Slash command
---------------------------------------------------------------------------

SLASH_MAYBUFF1 = "/maybuff"
SLASH_MAYBUFF2 = "/mbuff"
SlashCmdList.MAYBUFF = function(msg)
  if not DB then return end
  msg = strtrim(msg or ""):lower()
  if msg == "lock" or msg == "unlock" then
    ns.SetLocked(msg == "lock")
    if ns.RefreshOptions then ns.RefreshOptions() end
  elseif msg == "debug" then
    ns.DebugGroup()
  elseif msg == "perf" then
    ns.Perf()
  elseif msg == "reset" then
    ns.ResetPosition()
    print(TAG .. "rows moved back to the middle of the screen.")
  elseif ns.ToggleOptions then
    ns.ToggleOptions()
  end
end
