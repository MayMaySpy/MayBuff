-- luacheck settings (https://luacheck.readthedocs.io). WoW runs Lua 5.1.
-- A name missing from these lists is reported: a typo, a forgotten "local",
-- or a game function used for the first time (then add it below).
std = "lua51"
max_line_length = 140
exclude_files = { "tests" }
ignore = { "212" } -- unused arguments: the game decides what callbacks get

-- Names the addon creates: saved settings, key bindings, slash commands.
globals = {
  "MayBuffCharDB", "MayBuffDB", "SLASH_MAYBUFF1", "SLASH_MAYBUFF2", "SlashCmdList",
}

-- What it uses from the game.
read_globals = {
  "AuraUtil", "C_ChatInfo", "C_Container", "C_Item", "C_Map", "C_PaperDollInfo", "C_Spell",
  "C_SpellBook", "C_Timer", "C_UnitAuras", "ChatEdit_InsertLink", "ChatFrameUtil", "CreateFrame",
  "Enum", "GameTooltip", "GameTooltip_Hide", "GetContainerItemID", "GetContainerNumSlots",
  "GetInventoryItemID", "GetItemCount", "GetItemIcon", "GetItemInfo", "GetItemInfoInstant",
  "GetItemSpell", "GetNumGroupMembers", "GetNumSubgroupMembers", "GetPartyAssignment", "GetRaidRosterInfo",
  "GetRealZoneText", "GetSpellInfo", "GetSpellTexture", "GetTime", "GetWeaponEnchantInfo",
  "HideUIPanel", "INVSLOT_MAINHAND", "InCombatLockdown", "InterfaceOptionsFrame",
  "InterfaceOptions_AddCategory", "IsInGroup", "IsInInstance", "IsInRaid", "IsSpellKnown",
  "IsUsableItem", "IsUsableSpell", "Item", "LE_PARTY_CATEGORY_HOME",
  "LE_PARTY_CATEGORY_INSTANCE", "NUM_BAG_SLOTS", "RegisterStateDriver", "SendChatMessage",
  "Settings", "SettingsPanel", "UIParent", "UISpecialFrames", "UnitClass", "UnitExists", "UnitGroupRolesAssigned",
  "UnitInRange", "UnitIsConnected", "UnitIsDeadOrGhost", "UnitIsPlayer", "UnitIsUnit",
  "UnitIsVisible", "UnitOnTaxi", "UnregisterStateDriver", "debugprofilestop", "hooksecurefunc", "issecretvalue",
  "strtrim", "tinsert", "wipe",
}
