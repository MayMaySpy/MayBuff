-- MayBuff data: the spell and item IDs the reminders look for (WoW Forever).
-- Lists of ranks are lowest first; lists of consumables are strongest first.

local _, ns = ...
local D = {}
ns.D = D

-- Classes with a mana bar, and classes that use attack power.
local MANA = { DRUID = true, HUNTER = true, MAGE = true, PALADIN = true, PRIEST = true,
  SHAMAN = true, WARLOCK = true }
local MELEE = { WARRIOR = true, ROGUE = true, HUNTER = true, PALADIN = true, SHAMAN = true,
  DRUID = true }

---------------------------------------------------------------------------
-- Raid buffs
--   names   spells whose names cover every rank and the group version
--           (presence is read by name, so another caster's rank counts too)
--   single  trainable ranks of the single-target buff
--   group   trainable ranks of the group version (cast on a groupmate, it
--           buffs that groupmate's party)
--   serves  classes that benefit (nil = everyone)
--   self    cast on yourself only (shouts)
--   party   reaches only your own party, also in a raid
--   tank    only for tanks: the tank role, or a raid's main tank
--   talent  a talent: a groupmate of the class may not have it
---------------------------------------------------------------------------
D.RAID_BUFFS = {
  { key = "fort", class = "PRIEST", label = "Fort",
    names = { 1243, 21562 },
    single = { 1243, 1244, 1245, 2791, 10937, 10938 }, group = { 21562, 21564 } },
  { key = "motw", class = "DRUID", label = "Mark",
    names = { 1126, 21849 },
    single = { 1126, 5232, 6756, 5234, 8907, 9884, 9885 }, group = { 21849, 21850 } },
  { key = "thorns", class = "DRUID", label = "Thorns", tank = true,
    names = { 467 },
    single = { 467, 782, 1075, 8914, 9756, 9910 }, group = {} },
  { key = "ai", class = "MAGE", label = "Int",
    names = { 1459, 23028 },
    single = { 1459, 1460, 1461, 10156, 10157 }, group = { 23028 }, serves = MANA },
  { key = "spirit", class = "PRIEST", label = "Spirit", talent = true,
    names = { 14752, 27681 },
    single = { 14752, 14818, 14819, 27841 }, group = { 27681 }, serves = MANA },
  { key = "shadowprot", class = "PRIEST", label = "Shadow",
    names = { 976, 27683 },
    single = { 976, 10957, 10958 }, group = { 27683 } },
  { key = "bshout", class = "WARRIOR", label = "Shout", self = true, party = true,
    names = { 6673 },
    single = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 }, group = {}, serves = MELEE },
}

---------------------------------------------------------------------------
-- Consumables
---------------------------------------------------------------------------
D.WELL_FED = 19705
-- Food buffs with a name other than Well Fed.
D.FOOD_BUFFS = { 18192, 18194, 22730, 25661, 18125, 18141 }
-- The "eating" auras of every food rank: no Well Fed reminder while eating.
D.EATING = { 433, 434, 435, 1127, 1129, 1131, 2639, 5004, 5006, 5007, 6410, 7737,
  10256, 24005, 24707, 24869, 25660, 29008, 29073, 470362, 470369, 1225769, 1225771, 1225772 }

D.CAMP_BENEFITS = 1229741

-- Arcane Censer and the Horde's Elemental Attractor: Magical Awareness for
-- 2 hours, wanted in dungeons. Not used up.
D.CENSER_ITEMS = { 275730, 281371 }
D.CENSER_BUFF = 1297774

-- Elixirs and scrolls, one reminder per stat you tick. items = { itemID, auraID },
-- strongest first. family = a raid buff of the same slot: while it is up the
-- stat counts as covered (the game will not stack them).
D.STATS = {
  { key = "int", short = "Int", label = "Intellect", icon = 1459, family = "ai", items = {
    { 12458, 16327 }, -- Juju Guile (+30)
    { 9179, 11396 }, { 250328, 1250918 }, { 13447, 17535 }, { 10308, 12176 }, { 4419, 8098 },
    { 250354, 1250989 }, { 2290, 8097 }, { 250353, 1250988 }, { 955, 8096 }, { 3383, 3166 } } },
  { key = "str", short = "Str", label = "Strength", icon = 8118, items = {
    { 12451, 16323 }, -- Juju Power (+30)
    { 250351, 1250986 }, { 9206, 11405 }, { 250350, 1250985 }, { 10310, 12179 }, { 4426, 8120 },
    { 250349, 1250984 }, { 2289, 8119 }, { 3391, 3164 }, { 6662, 8212 }, { 954, 8118 }, { 2454, 2367 } } },
  { key = "agi", short = "Agi", label = "Agility", icon = 8115, items = {
    { 13452, 17538 }, { 250328, 1250918 }, { 9187, 11334 }, { 250350, 1250985 }, { 10309, 12174 },
    { 8949, 11328 }, { 4425, 8117 }, { 1477, 8116 }, { 3390, 3160 }, { 3012, 8115 }, { 2457, 2374 } } },
  { key = "sta", short = "Stam", label = "Stamina", icon = 8099, family = "fort", items = {
    { 10307, 12178 }, { 4422, 8101 }, { 1711, 8100 }, { 1180, 8099 } } },
  { key = "hp", short = "Health", label = "Max Health", icon = 3593, items = {
    { 250335, 1250931 }, { 250334, 1250928 }, { 3825, 3593 }, { 2458, 2378 } } },
  { key = "spi", short = "Spirit", label = "Spirit", icon = 8112, family = "spirit", items = {
    { 250348, 1250981 }, { 250338, 1250941 }, { 13447, 17535 }, { 250347, 1250979 }, { 10306, 12177 },
    { 4424, 8114 }, { 250346, 1250978 }, { 1712, 8113 }, { 250345, 1250976 }, { 1181, 8112 },
    { 250344, 1250974 } } },
  { key = "armor", short = "Armor", label = "Armor", icon = 8091, items = {
    { 250329, 1250920 }, { 13445, 11348 }, { 8951, 11349 }, { 10305, 12175 }, { 4421, 8095 },
    { 3389, 3220 }, { 1478, 8094 }, { 3013, 8091 }, { 5997, 673 } } },
  { key = "sp", short = "Spell", label = "Spell Power", icon = 1245244, items = {
    { 13454, 17539 }, { 9155, 11390 }, { 250342, 1250971 }, { 247754, 1245244 } } },
  { key = "heal", short = "Heal", label = "Healing", icon = 1250926, items = {
    { 250333, 1250926 }, { 250332, 1250925 }, { 250331, 1250924 }, { 250330, 1250922 } } },
  { key = "mp5", short = "Mana", label = "Mana Regen", icon = 24363, items = {
    { 250341, 1250948 }, { 20007, 24363 }, { 250336, 1250932 }, { 250340, 1250944 }, { 250339, 1250942 } } },
  { key = "hp5", short = "Regen", label = "Health Regen", icon = 24361, items = {
    { 20004, 24361 }, { 3826, 3223 }, { 250336, 1250932 }, { 3388, 3222 }, { 3382, 3219 } } },
  { key = "ap", short = "AP", label = "Attack Power", icon = 17038, items = {
    { 12460, 16329 }, -- Juju Might (+40)
    { 246948, 17038 }, { 12820, 17038 } } },
  { key = "shadow", short = "Shadow", label = "Shadow Power", icon = 11474, items = { { 9264, 11474 } } },
  { key = "fire", short = "Fire", label = "Fire Power", icon = 7844, items = { { 6373, 7844 } } },
  { key = "frost", short = "Frost", label = "Frost Power", icon = 21920, items = { { 17708, 21920 } } },
  { key = "nature", short = "Nature", label = "Nature Power", icon = 1250972, items = { { 250343, 1250972 } } },
  { key = "holy", short = "Holy", label = "Holy Power", icon = 1310077, items = { { 21546, 1310077 } } },
  { key = "speed", short = "Speed", label = "Attack Speed", icon = 16322,
    items = { { 12450, 16322 } } }, -- Juju Flurry
  { key = "fireres", short = "Fire Res", label = "Fire Resistance", icon = 16326,
    items = { { 12455, 16326 } } }, -- Juju Ember
  { key = "frostres", short = "Frost Res", label = "Frost Resistance", icon = 16325,
    items = { { 12457, 16325 } } }, -- Juju Chill
}

-- Weapon stones and oils for the main hand. kind: "sharp" needs a bladed
-- weapon, "blunt" a blunt one, nil any weapon. Items strongest first.
D.WEAPON_ITEMS = {
  { key = "wizardoil", label = "Wizard Oil", items = { 20749, 20750, 287979, 20746, 20744 } },
  { key = "manaoil", label = "Mana Oil", items = { 20748, 20747, 20745 } },
  { key = "blessedoil", label = "Blessed Wizard Oil", items = { 23123 } },
  { key = "elemental", label = "Elemental Sharpening Stone", items = { 18262, 287980 } },
  { key = "consecrated", label = "Consecrated Sharpening Stone", items = { 23122 } },
  { key = "sharpening", label = "Sharpening Stone", kind = "sharp",
    items = { 12404, 7964, 2871, 2863, 287978, 2862 } },
  { key = "weightstone", label = "Weightstone", kind = "blunt", items = { 12643, 7965, 3241, 3240, 3239 } },
  { key = "shadowoil", label = "Shadow Oil", items = { 3824 } },
  { key = "frostoil", label = "Frost Oil", items = { 3829 } },
}

-- Weapon subclasses (item class 2) by edge: sharpening stones need a bladed
-- weapon, weightstones a blunt one. Fist weapons take either.
D.SHARP = { [0] = true, [1] = true, [6] = true, [7] = true, [8] = true, [13] = true, [15] = true }
D.BLUNT = { [4] = true, [5] = true, [10] = true, [13] = true }

-- Flasks: { itemID, auraID }, in the order "auto" tries them. One flask at a
-- time; any of these auras counts as flasked.
D.FLASKS = {
  { 13510, 17626 }, -- Flask of the Titans
  { 13512, 17628 }, -- Flask of Supreme Power
  { 13511, 17627 }, -- Flask of Distilled Wisdom
  { 13513, 17629 }, -- Flask of Chromatic Resistance
  -- WoW: Forever's Hyjal flasks (patch 1.60.1): Stamina everywhere, a bonus in
  -- Mount Hyjal, Hyjal Summit and the Barrow Deeps. Their buff IDs are not
  -- known: MayBuff finds the buff by the name of the flask's use spell.
  { 274273 }, -- Flask of Natural Accuracy (hit)
  { 274274 }, -- Flask of Natural Aggression (crit)
  { 274275 }, -- Flask of Natural Precision (no dodge or parry)
  { 274276 }, -- Flask of Natural Swiftness (haste)
}
D.NATURAL_FLASKS = { [274273] = true, [274274] = true, [274275] = true, [274276] = true }

-- Capital cities, for "in the open world, only in capital cities". Matched by
-- map ID, or else by the zone's English name.
D.CAPITAL_MAPS = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }
D.CAPITAL_ZONES = { ["Stormwind City"] = true, ["Ironforge"] = true, ["Darnassus"] = true,
  ["Orgrimmar"] = true, ["Thunder Bluff"] = true, ["Undercity"] = true }

-- Where the Natural flasks' bonus works (English zone names; matched as part
-- of the zone's name).
D.HYJAL_ZONES = { "Hyjal", "Barrow Deeps" }

-- Every food and drink that gives Well Fed here uses a spell of one of these
-- two names ("Nutritious Food" / "Nutritious Drink" families): MayBuff finds
-- such items in the bags by that name.
D.FOOD_SPELLS = { 1248377, 1249919 }

-- Drinks whose buff stacks with elixirs and flasks (each gives you some
-- drunkenness). Strongest first; { item, aura }.
D.DRINKS = {
  { 21151, 25804 }, -- Rumsey Rum Black Label (Stamina)
  { 18269, 22789 }, -- Gordok Green Grog (Stamina)
  { 18284, 22790 }, -- Kreeg's Stout Beatdown (Spirit)
}

-- Dragonbreath Chili: its own 10-minute buff, on top of Well Fed. { item, aura }.
-- MayBuff also looks for the buff by the name of the item's use spell, in
-- case the aura ID differs.
D.CHILI = {
  { 12217, 15852 }, -- Dragonbreath Chili
}

-- +1 melee damage: Minor Force (WoW: Forever) and the Alliance Bogling Root
-- share one buff that stacks with the rest. Their buff IDs are not known:
-- MayBuff finds the buff by the names of the items' use spells. { item }.
D.MINOR_FORCE = {
  { 247755 }, -- Minor Force
  { 5206 },   -- Bogling Root (Alliance; item ID from memory)
}
