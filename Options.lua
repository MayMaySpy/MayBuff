-- MayBuff settings window (/maybuff), plus a small entry in Options -> AddOns.
--
-- Four tabs: Raid Buffs, Consumables, Rows & order, Edit categories. Every
-- reminder is one line: on/off, icon, name, and the row it shows in.

local _, ns = ...
local D = ns.D

local NAV_W = 168            -- sidebar width
local W, H = NAV_W + 716, 680
local PAD = 16

-- The game's own window, buttons, tick boxes and menus; these are the few
-- colours used on top.
local C = {
  line = { 1, 1, 1, 0.15 },
  gold = { 1, 0.82, 0 },
  text = { 1, 1, 1 },
  dim  = { 0.60, 0.62, 0.67 },
}
local function paint(tex, c, a) tex:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1) end

local gui
local pages, tabs = {}, {}
local current = 1
-- Functions that copy the saved settings into the controls: the top bar's,
-- and each tab's own (only the visible tab is synced). Widgets add theirs to
-- whichever list is being built.
local topSyncs = {}
local syncs = topSyncs

local function DB() return ns.DB() end
local function CDB() return ns.CDB() end

---------------------------------------------------------------------------
-- Small widgets
---------------------------------------------------------------------------

local function label(parent, text, template)
  local fs = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlightSmall")
  fs:SetText(text or "")
  fs:SetJustifyH("LEFT")
  return fs
end

local function grey(fs) fs:SetTextColor(C.dim[1], C.dim[2], C.dim[3]) return fs end

local function button(parent, text, width, height)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, height or 22)
  b:SetText(text)
  return b
end

local function editbox(parent, width)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(width, 22)
  e:SetAutoFocus(false)
  return e
end

-- A small up or down arrow, as on the game's scroll bars. dir: "Up"/"Down".
local function arrow(parent, dir)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(20, 18)
  local base = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. dir .. "Button-"
  for _, state in ipairs({ "Normal", "Pushed", "Disabled", "Highlight" }) do
    b["Set" .. state .. "Texture"](b, base .. (state == "Normal" and "Up" or state == "Pushed" and "Down" or state))
    local t = b["Get" .. state .. "Texture"](b)
    if t then t:SetTexCoord(0.2, 0.8, 0.25, 0.75) end
  end
  return b
end

local function tooltip(frame, title, text)
  frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function divider(parent, y)
  local t = parent:CreateTexture(nil, "ARTWORK")
  paint(t, C.line)
  t:SetHeight(1)
  t:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
  t:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
end

local function changed()
  ns.RequestRefresh()
  ns.RefreshOptions()
end

-- A tick box bound to get/set; text to its right (also clickable), optional
-- tooltip.
local BOX = 24
local function check(parent, text, x, y, get, set, tipTitle, tipText)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(BOX, BOX)
  cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x - 3, y + 1)
  local fs = label(parent, text, "GameFontHighlightSmall")
  fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
  cb.text = fs
  -- The label widens the click area.
  if text and text ~= "" then
    cb:SetHitRectInsets(0, -(fs:GetStringWidth() + 4), 0, 0)
  end
  cb:SetScript("OnClick", function(s)
    set(s:GetChecked() and true or false)
    changed()
  end)
  if tipTitle then
    tooltip(cb, tipTitle, tipText)
  end
  syncs[#syncs + 1] = function() cb:SetChecked(get() and true or false) end
  return cb
end

-- "-  value  +"
local function stepper(parent, text, x, y, min, max, step, get, set, labelW, fmt)
  local fs = label(parent, text)
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 5)
  local minus = button(parent, "-", 24, 22)
  if labelW then
    minus:SetPoint("TOPLEFT", parent, "TOPLEFT", x + labelW, y)
  else
    minus:SetPoint("LEFT", fs, "RIGHT", 8, 0)
  end
  local val = label(parent, "", "GameFontHighlight")
  val:SetWidth(40)
  val:SetJustifyH("CENTER")
  val:SetPoint("LEFT", minus, "RIGHT", 2, 0)
  local plus = button(parent, "+", 24, 22)
  plus:SetPoint("LEFT", val, "RIGHT", 2, 0)
  local function show() val:SetText(fmt and fmt(get()) or get()) end
  minus:SetScript("OnClick", function() set(math.max(min, get() - step)); changed() end)
  plus:SetScript("OnClick", function() set(math.min(max, get() + step)); changed() end)
  syncs[#syncs + 1] = show
  return plus
end

---------------------------------------------------------------------------
-- Dropdown: the game's own menu button. choices = { { value, text }, ... }, or
-- a function returning one.
---------------------------------------------------------------------------

local editor -- the "My order" list editor (below)

local function CloseEditor()
  if editor then editor:Hide() end
end

local MENU_LINES, MENU_H = 18, 360 -- longer menus scroll

local function dropdown(parent, width, x, y, choices, get, set)
  local d = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
  d:SetWidth(width)
  d:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y + 1)
  local function list() return type(choices) == "function" and choices() or choices end
  -- The menu's content and pick as text: it is built again only when that
  -- changed (another row or category, item names that loaded).
  local function state()
    local t = { tostring(get()) }
    for _, c in ipairs(list()) do t[#t + 1] = tostring(c[1]) .. "=" .. c[2] end
    return table.concat(t, "\n")
  end
  local built
  function d.sync()
    local now = state()
    if now == built then return end
    built = now
    d:GenerateMenu()
  end
  local function isPicked(v) return get() == v end
  local function pick(v)
    set(v, d)
    changed()
  end
  if d.SetDefaultText then d:SetDefaultText("?") end
  d:SetupMenu(function(_, root)
    local cs = list()
    if #cs > MENU_LINES and root.SetScrollMode then root:SetScrollMode(MENU_H) end
    for _, c in ipairs(cs) do root:CreateRadio(c[2], isPicked, pick, c[1]) end
  end)
  syncs[#syncs + 1] = d.sync
  return d
end

local function RowChoices()
  local t = {}
  for i = 1, #DB().rows do t[i] = { i, "Row " .. i } end
  return t
end

---------------------------------------------------------------------------
-- Item names (they load from the server the first time)
---------------------------------------------------------------------------

local requested = {} -- item IDs asked from the server once already
local function ItemName(id)
  local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id))
    or (GetItemInfo and GetItemInfo(id))
  if not name and not requested[id] and C_Item and C_Item.RequestLoadItemDataByID then
    requested[id] = true
    C_Item.RequestLoadItemDataByID(id)
  end
  return name
end

local function ItemIcon(id)
  return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id))
    or (GetItemIcon and GetItemIcon(id))
end

local function SpellName(id)
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
  return GetSpellInfo and (GetSpellInfo(id))
end

local function SpellIcon(id)
  if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
  return GetSpellTexture and GetSpellTexture(id)
end

---------------------------------------------------------------------------
-- "My order" editor: a list you switch on and sort; the first switched-on
-- one you carry is used. list: "weapon", "weaponOH" or "flask".
---------------------------------------------------------------------------

local ORDER_W, ORDER_LH, ORDER_TOP = 330, 26, 66

local function OrderText(list, key)
  if list == "flask" then return ItemName(key) or ("Item " .. key), ItemIcon(key) end
  for _, g in ipairs(D.WEAPON_ITEMS) do
    if g.key == key then return g.label, ItemIcon(g.items[1]) end
  end
  return tostring(key)
end

local function RenderOrder()
  local list = editor.list
  local entries = ns.OrderList(list)
  local function save()
    ns.SetOrderList(list, entries)
    changed()
    RenderOrder()
  end
  for _, r in ipairs(editor.rows) do r:Hide() end
  for i, e in ipairs(entries) do
    local r = editor.rows[i]
    if not r then
      r = CreateFrame("Frame", nil, editor)
      r:SetHeight(ORDER_LH)
      r:SetPoint("LEFT", editor, "LEFT", 14, 0)
      r:SetPoint("RIGHT", editor, "RIGHT", -14, 0)
      r.tick = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
      r.tick:SetSize(22, 22)
      r.tick:SetPoint("LEFT", 0, 0)
      r.num = grey(label(r, ""))
      r.num:SetPoint("LEFT", r.tick, "RIGHT", 6, 0)
      r.num:SetWidth(16)
      r.icon = r:CreateTexture(nil, "ARTWORK")
      r.icon:SetSize(20, 20)
      r.icon:SetPoint("LEFT", r.num, "RIGHT", 2, 0)
      r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      r.down = arrow(r, "Down")
      r.down:SetPoint("RIGHT", 0, 0)
      r.up = arrow(r, "Up")
      r.up:SetPoint("RIGHT", r.down, "LEFT", -4, 0)
      r.name = label(r, "")
      r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
      r.name:SetPoint("RIGHT", r.up, "LEFT", -6, 0)
      r.name:SetWordWrap(false)
      editor.rows[i] = r
    end
    r:SetPoint("TOP", editor, "TOP", 0, -ORDER_TOP - (i - 1) * ORDER_LH)
    local text, icon = OrderText(list, e[1])
    r.name:SetText(text)
    r.icon:SetTexture(icon or 134400)
    r.icon:SetDesaturated(not e[2])
    if e[2] then r.name:SetTextColor(C.text[1], C.text[2], C.text[3])
    else r.name:SetTextColor(C.dim[1], C.dim[2], C.dim[3]) end
    r.num:SetText(e[2] and i or "")
    r.tick:SetChecked(e[2])
    r.tick:SetScript("OnClick", function() e[2] = not e[2]; save() end)
    r.up:SetEnabled(i > 1)
    r.down:SetEnabled(i < #entries)
    r.up:SetScript("OnClick", function() entries[i], entries[i - 1] = entries[i - 1], entries[i]; save() end)
    r.down:SetScript("OnClick", function() entries[i], entries[i + 1] = entries[i + 1], entries[i]; save() end)
    r:Show()
  end
  editor:SetSize(ORDER_W, ORDER_TOP + #entries * ORDER_LH + 12)
end

local function OpenOrderEditor(owner, list, title)
  if not editor then
    editor = CreateFrame("Frame", "MayBuffOrderEditor", UIParent, "BasicFrameTemplateWithInset")
    editor:SetFrameStrata("FULLSCREEN_DIALOG")
    editor:SetClampedToScreen(true)
    editor:EnableMouse(true)
    editor.title = label(editor, "", "GameFontHighlight")
    editor.title:SetPoint("TOP", editor, "TOP", 0, -5)
    editor.hint = grey(label(editor, "Ticked ones are used, top first: the first one you carry wins. "
      .. "Unticked ones are never used."))
    editor.hint:SetPoint("TOPLEFT", editor, "TOPLEFT", 14, -34)
    editor.hint:SetPoint("RIGHT", editor, "RIGHT", -14, 0)
    editor.rows = {}
    editor:Hide()
    -- A click anywhere else closes it.
    editor:SetScript("OnShow", function(self) pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN") end)
    editor:SetScript("OnHide", function(self) self:UnregisterAllEvents() end)
    editor:SetScript("OnEvent", function(self)
      if not self:IsMouseOver() and not (self.owner and self.owner:IsMouseOver()) then self:Hide() end
    end)
  end
  editor.list = list
  editor.owner = owner
  editor.title:SetText(title)
  RenderOrder()
  editor:ClearAllPoints()
  editor:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
  editor:Show()
end

-- For a "use" dropdown: picking "My order" opens its editor, and so does the
-- Edit button shown beside it while "My order" is picked.
local function orderUse(field, list, title, choices, width)
  return {
    width = width, choices = choices,
    get = function() return CDB()[field] end,
    set = function(v, owner)
      CDB()[field] = v
      if v == "order" and owner then OpenOrderEditor(owner, list, title) end
    end,
    edit = function(owner)
      if editor and editor:IsShown() and editor.owner == owner then editor:Hide() return end
      OpenOrderEditor(owner, list, title)
    end,
  }
end

---------------------------------------------------------------------------
-- One reminder line: [x] (icon) Name ........ [Row 1 v]
---------------------------------------------------------------------------

local DESC = {
  raid = "Shows while you, or someone in range, is missing it and your class can cast it. "
    .. "Click the icon to cast it on them.",
  others = "Shows as a grey icon while you are missing it and someone in your group can cast it. Click the icon to "
    .. "ask for it in chat.",
  ["raid:thorns"] = "Shows while a tank in range is missing Thorns. Click the icon to cast it on them. Tanks are "
    .. "groupmates with the tank role, and a raid's main tanks. It never shows while you are alone or while nobody "
    .. "is set as tank.",
  ["cons:food"] = "Shows while you have no Well Fed buff (or, if set, shortly before it runs out). "
    .. "Click the icon to eat the best Well Fed food in your bags. To always eat a certain food first, "
    .. "add it under Edit categories, Well Fed foods.",
  ["cons:flask"] = "Shows while no flask is active and you carry one. Click the icon to drink it. \"Best for "
    .. "where I am\" takes a Hyjal (Natural) flask in Mount Hyjal, Hyjal Summit and the Barrow Deeps, and a "
    .. "classic flask everywhere else. \"My order\" uses the first flask you tick that you carry.",
  ["cons:force"] = "Shows while the +1 melee damage buff of Minor Force or Bogling Root (Alliance) is not "
    .. "up and you carry one of them. It is its own buff and stacks with your food, flask and elixirs.",
  ["cons:chili"] = "Shows while Dragonbreath Chili's buff is not up and you carry some. It stacks with Well "
    .. "Fed: eat your food first, then use the chili close to the pull, as it lasts only 10 minutes.",
  ["cons:drink"] = "Shows while none of these drink buffs is up (Rumsey Rum Black Label, Gordok Green Grog, "
    .. "Kreeg's Stout Beatdown) and you carry one. They stack with elixirs and flasks. Click the icon to "
    .. "drink it. Edit the list under Edit categories, Drinks.",
  ["cons:weapon"] = "Shows while your main hand has no stone or oil on it (or it is running out) and you "
    .. "carry one that fits. Click the icon to put it on. \"My order\" uses the first stone or oil you tick "
    .. "that fits your weapon and that you carry.",
  ["cons:weaponoh"] = "The same for your off hand, when it holds a weapon. It can use a different stone or oil "
    .. "than the main hand (for example an Elemental Sharpening Stone on the main hand and a Dense Sharpening "
    .. "Stone on the off hand).",
  ["cons:camp"] = "Shows while you have no Camp Benefits. Only a reminder: the icon can't be clicked.",
  ["cons:censer"] = "In dungeons, shows while Magical Awareness is missing and you carry the Arcane Censer "
    .. "(or Elemental Attractor). Click the icon to use it.",
  stat = "Shows while none of this stat's elixirs or scrolls is active and you carry one. Click the "
    .. "icon to use the best one. Change the list on the Edit categories tab.",
}

-- Layout: pages hold sections (a gold title over a line), lines are LH apart.
local LH = 34
local GAP = 16    -- between cards
local IN = 6      -- section inner padding

local function card(parent, y, height, title, hint)
  local c = CreateFrame("Frame", nil, parent)
  c:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
  c:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
  c:SetHeight(height)
  if title then
    c.title = label(c, title, "GameFontNormal")
    c.title:SetPoint("TOPLEFT", c, "TOPLEFT", IN, -14)
    divider(c, -30)
    if hint then
      c.hint = grey(label(c, hint))
      c.hint:SetPoint("TOPLEFT", c, "TOPLEFT", IN, -37)
      c.hint:SetPoint("RIGHT", c, "RIGHT", -IN, 0)
    end
  end
  return c
end

-- Content top inside a card (below its title and hint).
local function top(c) return c.hint and -60 or -46 end

local ROW_W = 84 -- the "Row n" dropdown

-- One reminder: tick box, icon, name; optionally a "use" dropdown; its row.
-- usable (optional): a function; while it says no, the line is greyed out.
local function reminderLine(parent, r, x, y, rowX, use, usable)
  local cb = check(parent, "", x, y, function() return r.on() end, function(v) r.set(v) end)
  local icon = parent:CreateTexture(nil, "ARTWORK")
  icon:SetSize(22, 22)
  icon:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  cb.text:ClearAllPoints()
  cb.text:SetPoint("LEFT", icon, "RIGHT", 8, 0)
  local name = r.label
  if r.talent then name = name .. " |cff999999(talent)|r" end
  if r.tank then name = name .. " |cff999999(tanks only)|r" end
  cb.text:SetText(name)
  cb:SetHitRectInsets(0, -(cb.text:GetStringWidth() + 36), 0, 0)
  tooltip(cb, r.label, usable and DESC.others or DESC[r.key] or DESC[r.section])
  syncs[#syncs + 1] = function() icon:SetTexture(r.icon() or 134400) end
  if use then
    local d = dropdown(parent, use.width, rowX - 12 - use.width, y, use.choices, use.get, use.set)
    if use.edit then
      local e = button(parent, "Edit", 48)
      e:SetPoint("RIGHT", d, "LEFT", -6, 0)
      e:SetScript("OnClick", function() use.edit(e) end)
      tooltip(e, "My order", "Tick the ones you want and sort them.")
      syncs[#syncs + 1] = function() e:SetShown(use.get() == "order") end
    end
  end
  local rows = dropdown(parent, ROW_W, rowX, y, RowChoices,
    function() return ns.RowOf(r.key) end, function(v) ns.SetRowOf(r.key, v) end)
  if usable then
    syncs[#syncs + 1] = function()
      local on = usable() and true or false
      local c = on and C.text or C.dim
      cb:SetEnabled(on)
      rows:SetEnabled(on)
      icon:SetDesaturated(not on)
      cb.text:SetTextColor(c[1], c[2], c[3])
    end
  end
  return cb
end

local function reminder(key)
  for _, r in ipairs(ns.REMINDERS) do
    if r.key == key then return r end
  end
end

-- "Show in:  (o) the open world   (o) dungeons   (o) raids", spaced by width.
local function whereRow(parent, x, y, where)
  local fs = label(parent, "Show in")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 5)
  local cx = x + fs:GetStringWidth() + 20
  for _, w in ipairs({ { "world", "the open world" }, { "dungeon", "dungeons" }, { "raid", "raids" } }) do
    local cb = check(parent, w[2], cx, y, function() return where()[w[1]] end, function(v) where()[w[1]] = v end)
    cx = cx + BOX + cb.text:GetStringWidth() + 28
  end
end

-- Small grey column heading above the row dropdowns of a card.
local function rowHead(c, rowX, text)
  local h = grey(label(c, text or "Icon row"))
  h:SetPoint("TOPLEFT", c, "TOPLEFT", rowX + 2, -15)
end

-- A section's on/off and where, as the first card of a page.
-- section: "raid" or "cons".
local function sectionCard(page, section, title, hint, onText)
  local function get() return DB()[section].enabled end
  local function set(v) DB()[section].enabled = v end
  local function where() return DB()[section].where end
  local c = card(page, 0, 0, title, hint)
  local y = top(c)
  check(c, onText, IN, y, get, set)
  -- Says why nothing shows, so a quiet section does not look broken.
  local why = label(c, "")
  why:SetPoint("TOPLEFT", c, "TOPLEFT", IN + 220, y - 5)
  why:SetPoint("RIGHT", c, "RIGHT", -IN, 0)
  why:SetTextColor(1, 0.6, 0.15)
  syncs[#syncs + 1] = function()
    local reason = ns.HiddenWhy(section)
    why:SetText(reason and "Hidden right now: " .. reason .. "." or "")
  end
  whereRow(c, IN, y - LH, where)
  check(c, "In the open world, only in capital cities", IN, y - 2 * LH,
    function() return where().citiesOnly end, function(v) where().citiesOnly = v end,
    "Capital cities only",
    "On: in the open world these reminders only show in Stormwind, Ironforge, Darnassus, Orgrimmar, "
      .. "Thunder Bluff and Undercity, where you buff up before heading out. Dungeons and raids are not affected.")
  local early = grey(label(c, "Want a reminder before something runs out? Set \"Remind me early\" under Rows & order."))
  early:SetPoint("TOPLEFT", c, "TOPLEFT", IN, y - 3 * LH - 2)
  c:SetHeight(-(y - 3 * LH) + 24)
  return c
end

---------------------------------------------------------------------------
-- Page: Raid Buffs
---------------------------------------------------------------------------

local function BuildRaidPage(page)
  local width = page:GetWidth()
  local rowX = width - IN - ROW_W
  local c1 = sectionCard(page, "raid", "Raid buffs",
    "Reminders for the buffs your own class can cast. Clicking an icon casts it.",
    "Show raid buff reminders")
  local y = -c1:GetHeight() - GAP

  -- Your own class's buffs, then the ones only groupmates can give you. A
  -- buff that can never show for this character is left out.
  local own, others = {}, {}
  for _, r in ipairs(ns.REMINDERS) do
    if r.section == "raid" then
      if ns.IsOwn(r) then own[#own + 1] = r elseif ns.CanGet(r) then others[#others + 1] = r end
    end
  end

  local c2 = card(page, y, 0, "Your buffs")
  local ly = top(c2)
  if #own > 0 then
    rowHead(c2, rowX)
  else
    grey(label(c2, "Your class has no raid buff to cast.")):SetPoint("TOPLEFT", c2, "TOPLEFT", IN, ly - 5)
    ly = ly - LH
  end
  for _, r in ipairs(own) do
    reminderLine(c2, r, IN, ly, rowX)
    ly = ly - LH
  end
  c2:SetHeight(-ly + 10)
  y = y - c2:GetHeight() - GAP

  local c4 = card(page, y, 0, "From groupmates")
  rowHead(c4, rowX)
  ly = top(c4)
  local function fromOthers() return DB().raid.fromOthers end
  check(c4, "Show buffs a groupmate can give me (click one to ask in chat)", IN, ly,
    fromOthers, function(v) DB().raid.fromOthers = v end,
    "Buffs from groupmates",
    "Shows a grey icon for a buff you are missing that a class in your group can cast. Clicking it asks "
      .. "your party or raid for your missing buffs in chat (at most every 15 seconds).")
  ly = ly - LH
  for _, r in ipairs(others) do
    reminderLine(c4, r, IN + 20, ly, rowX, nil, fromOthers)
    ly = ly - LH
  end
  c4:SetHeight(-ly + 10)
  y = y - c4:GetHeight() - GAP

  local c3 = card(page, y, 0, "In a group")
  ly = top(c3)
  check(c3, "Count groupmates in range", IN, ly,
    function() return DB().raid.checkGroup end, function(v) DB().raid.checkGroup = v end,
    "Count groupmates",
    "On: in a group the icon counts the groupmates in range (see the group count below), and a click buffs "
      .. "the first one missing it. Off: only your own buff is checked.")
  grey(label(c3, "Group count on the icon")):SetPoint("TOPLEFT", c3, "TOPLEFT", IN + 23, ly - LH - 5)
  dropdown(c3, 230, IN + 210, ly - LH,
    { { "have", "Buffed / total (12/15)" }, { "missing", "Missing only (3)" } },
    function() return DB().raid.countStyle end, function(v) DB().raid.countStyle = v end)
  c3:SetHeight(-(ly - LH) + LH + 6)
  y = y - c3:GetHeight()
  return -y
end

---------------------------------------------------------------------------
-- Page: Consumables
---------------------------------------------------------------------------

local ORDER_CHOICE = { "order", "My order" }

local function FlaskChoices()
  local t = { { "auto", "Best for where I am" }, ORDER_CHOICE }
  for _, e in ipairs(ns.CatEntries("flask")) do
    if e.item then t[#t + 1] = { e.item, ItemName(e.item) or ("Item " .. e.item) } end
  end
  return t
end

local function DrinkChoices()
  local t = { { "auto", "Strongest drink in my bags" } }
  for _, e in ipairs(ns.CatEntries("drink")) do
    if e.item then t[#t + 1] = { e.item, ItemName(e.item) or ("Item " .. e.item) } end
  end
  return t
end

local function WeaponChoices()
  local t = { { "auto", "Any that fits my weapon" }, ORDER_CHOICE }
  for _, g in ipairs(D.WEAPON_ITEMS) do t[#t + 1] = { g.key, g.label } end
  return t
end

local USE_W = 200

local function BuildConsPage(page)
  local width = page:GetWidth()
  local rowX = width - IN - ROW_W
  local c1 = sectionCard(page, "cons", "Consumables",
    "Food, flasks, drinks, elixirs and weapon oils. Clicking an icon uses the item for you.",
    "Show consumable reminders")
  local y = -c1:GetHeight() - GAP

  -- Food and drink
  local c2 = card(page, y, 0, "Food and drink")
  rowHead(c2, rowX)
  grey(label(c2, "Use")):SetPoint("TOPLEFT", c2, "TOPLEFT", rowX - 12 - USE_W + 2, -15)
  local ly = top(c2)
  reminderLine(c2, reminder("cons:food"), IN, ly, rowX)
  ly = ly - LH
  check(c2, "Hide it when I carry no Well Fed food", IN + 40, ly,
    function() return DB().cons.foodHideNone end, function(v) DB().cons.foodHideNone = v end,
    "No food in your bags",
    "On: the Food reminder only shows when you carry a Well Fed food it can eat for you. Off: it also "
      .. "shows as a grey reminder when you have none.")
  ly = ly - LH
  reminderLine(c2, reminder("cons:flask"), IN, ly, rowX, orderUse("flask", "flask", "Flask: my order", FlaskChoices, USE_W))
  ly = ly - LH
  reminderLine(c2, reminder("cons:drink"), IN, ly, rowX, { width = USE_W, choices = DrinkChoices,
    get = function() return CDB().drink end, set = function(v) CDB().drink = v end })
  ly = ly - LH
  reminderLine(c2, reminder("cons:chili"), IN, ly, rowX)
  c2:SetHeight(-ly + LH + 4)
  y = y - c2:GetHeight() - GAP

  -- Weapon and the rest
  local c3 = card(page, y, 0, "Weapon and more")
  rowHead(c3, rowX)
  ly = top(c3)
  reminderLine(c3, reminder("cons:weapon"), IN, ly, rowX, orderUse("weapon", "weapon", "Main hand: my order", WeaponChoices, USE_W))
  ly = ly - LH
  local ohRow = rowX
  reminderLine(c3, reminder("cons:weaponoh"), IN, ly, ohRow, orderUse("weaponOH", "weaponOH", "Off hand: my order", WeaponChoices, USE_W))
  ly = ly - LH
  reminderLine(c3, reminder("cons:force"), IN, ly, rowX)
  ly = ly - LH
  reminderLine(c3, reminder("cons:camp"), IN, ly, rowX)
  ly = ly - LH
  reminderLine(c3, reminder("cons:censer"), IN, ly, rowX)
  c3:SetHeight(-ly + LH + 4)
  y = y - c3:GetHeight() - GAP

  -- Elixirs and scrolls, two columns
  local c4 = card(page, y, 0, "Elixirs and scrolls",
    "Switch on the stats you want for this character. A click uses the best one in your bags.")
  ly = top(c4)
  check(c4, "Show elixir and scroll reminders", IN, ly,
    function() return DB().cons.elixirs end, function(v) DB().cons.elixirs = v end,
    "Elixirs and scrolls", "Switches all elixir and scroll reminders on or off. Which stats you want is "
      .. "saved for each character.")
  ly = ly - LH - 8
  local colW = (width - IN * 2) / 2
  local cols = { { x = IN, rowX = IN + colW - 24 - ROW_W }, { x = IN + colW + 8, rowX = rowX } }
  local stats = {}
  for _, r in ipairs(ns.REMINDERS) do if r.section == "stat" then stats[#stats + 1] = r end end
  local perCol = math.ceil(#stats / 2)
  for i, r in ipairs(stats) do
    local col = cols[i <= perCol and 1 or 2]
    local row = (i - 1) % perCol
    reminderLine(c4, r, col.x, ly - row * LH, col.rowX)
  end
  ly = ly - perCol * LH
  c4:SetHeight(-ly + 10)
  y = y - c4:GetHeight()
  return -y
end

---------------------------------------------------------------------------
-- Page: Rows & order
---------------------------------------------------------------------------

local function BuildRowsPage(page)
  local width = page:GetWidth()
  local sel = 1          -- the row being edited
  local selected         -- reminder key picked in the order strip
  local function Row() return DB().rows[sel] end

  -- Row picker
  local c1 = card(page, 0, 0, "Rows",
    "Each row is its own bar of icons that you can move. Pick a row to change it.")
  local ly = top(c1)
  local picks = {}
  for i = 1, ns.MAX_ROWS do
    local b = button(c1, "Row " .. i, 62, 26)
    b:SetPoint("TOPLEFT", c1, "TOPLEFT", IN + (i - 1) * 68, ly)
    b:SetScript("OnClick", function() sel = i; selected = nil; ns.RefreshOptions() end)
    picks[i] = b
  end
  local addBtn = button(c1, "+ Add row", 90, 26)
  addBtn:SetScript("OnClick", function()
    local n = ns.AddRow()
    if n then sel = n end
    changed()
  end)
  local resetBtn = button(c1, "Reset positions", 120, 26)
  resetBtn:SetPoint("TOPRIGHT", c1, "TOPRIGHT", -IN, ly)
  resetBtn:SetScript("OnClick", function() ns.ResetPosition(); changed() end)
  tooltip(resetBtn, "Reset positions", "Puts every row back in the middle of the screen, one under another.")
  c1:SetHeight(-ly + 26 + IN)
  syncs[#syncs + 1] = function()
    local n = #DB().rows
    if sel > n then sel = n end
    for i, b in ipairs(picks) do
      b:SetShown(i <= n)
      if i == sel then b:LockHighlight() else b:UnlockHighlight() end
    end
    addBtn:ClearAllPoints()
    addBtn:SetPoint("TOPLEFT", c1, "TOPLEFT", IN + n * 68 + 8, ly)
    addBtn:SetShown(n < ns.MAX_ROWS)
  end
  local y = -c1:GetHeight() - GAP

  -- The picked row's settings, in two columns
  local c2 = card(page, y, 0, "Row 1")
  local del = button(c2, "Remove row", 100, 22)
  del:SetPoint("TOPRIGHT", c2, "TOPRIGHT", -IN, -5)
  del:SetScript("OnClick", function() ns.RemoveRow(sel); selected = nil; changed() end)
  tooltip(del, "Remove row", "Its reminders go back to their usual row; the rows after it move up.")
  ly = top(c2)
  local x2 = math.floor(width / 2) + 8
  local labelW, labelR = 120, 150
  local function name(text, x, yy)
    local fs = label(c2, text)
    fs:SetPoint("TOPLEFT", c2, "TOPLEFT", x, yy - 5)
    return fs
  end
  -- left column
  stepper(c2, "Icon size", IN, ly, 20, 80, 2,
    function() return Row() and Row().size or 0 end, function(v) Row().size = v end, labelW)
  stepper(c2, "Spacing", IN, ly - LH, 0, 30, 1,
    function() return Row() and Row().spacing or 0 end, function(v) Row().spacing = v end, labelW)
  name("Grow", IN, ly - LH * 2)
  dropdown(c2, 130, IN + labelW, ly - LH * 2,
    { { "CENTER", "From the centre" }, { "RIGHT", "To the right" }, { "LEFT", "To the left" } },
    function() return Row() and Row().grow or "CENTER" end, function(v) Row().grow = v end)
  check(c2, "Names under the icons", IN, ly - LH * 3,
    function() return Row() and Row().labels end, function(v) Row().labels = v end,
    "Names", "Shows a short name under each icon of this row.")
  local perPlus = stepper(c2, "Icons per line", IN, ly - LH * 4, 0, 20, 1,
    function() return Row() and Row().perLine or 0 end, function(v) Row().perLine = v end, labelW,
    function(v) return v == 0 and "All" or v end)
  tooltip(perPlus, "Icons per line", "After this many icons the row starts a new line. "
    .. "\"All\" keeps every icon on one line.")
  -- right column
  stepper(c2, "Remind me early (minutes)", x2, ly, 0, 60, 1,
    function() return Row() and Row().warn or 0 end, function(v) Row().warn = v end, labelR)
  local wh = grey(label(c2, "Shows a buff again this long before it runs out. 0: only once it is gone."))
  wh:SetPoint("TOPLEFT", c2, "TOPLEFT", x2, ly - 28)
  wh:SetPoint("RIGHT", c2, "RIGHT", -IN, 0)
  name("Glow", x2, ly - LH * 2)
  dropdown(c2, 130, x2 + labelR, ly - LH * 2, ns.GLOW_STYLES,
    function() return Row() and Row().glowStyle or "none" end, function(v) Row().glowStyle = v end)
  name("Glow colour", x2, ly - LH * 3)
  local colours = {}
  for _, g in ipairs(ns.GLOW_COLORS) do
    colours[#colours + 1] = { g[1], string.format("|cff%02x%02x%02x%s|r",
      math.floor(g[3] * 255 + 0.5), math.floor(g[4] * 255 + 0.5), math.floor(g[5] * 255 + 0.5), g[2]) }
  end
  local colourDrop = dropdown(c2, 130, x2 + labelR, ly - LH * 3, colours,
    function() return Row() and Row().glowColor or "gold" end, function(v) Row().glowColor = v end)
  name("New lines go", x2, ly - LH * 4)
  local dirDrop = dropdown(c2, 130, x2 + labelR, ly - LH * 4, { { "DOWN", "Down" }, { "UP", "Up" } },
    function() return Row() and Row().lineDir or "DOWN" end, function(v) Row().lineDir = v end)
  c2:SetHeight(-(ly - LH * 4) + LH + 8)
  syncs[#syncs + 1] = function()
    c2.title:SetText("Row " .. sel)
    del:SetEnabled(#DB().rows > 1)
    colourDrop:SetEnabled(Row() and Row().glowStyle ~= "none")
    dirDrop:SetEnabled(Row() and (Row().perLine or 0) > 0)
  end
  y = y - c2:GetHeight() - GAP

  -- Icon order of the picked row
  local c3 = card(page, y, 0, "Icon order",
    "The switched-on reminders of this row, left to right. Click one, then move it.")
  ly = top(c3)
  local STEP = 34
  local stripMax = math.floor((width - IN * 2) / STEP)
  local icons = {}
  for n = 1, stripMax do
    local ib = CreateFrame("Button", nil, c3)
    ib:SetSize(28, 28)
    ib:SetPoint("TOPLEFT", c3, "TOPLEFT", IN + (n - 1) * STEP, ly)
    ib.tex = ib:CreateTexture(nil, "ARTWORK")
    ib.tex:SetAllPoints()
    ib.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    ib.sel = ib:CreateTexture(nil, "BACKGROUND")
    ib.sel:SetPoint("TOPLEFT", -3, 3)
    ib.sel:SetPoint("BOTTOMRIGHT", 3, -3)
    paint(ib.sel, C.gold)
    local hl = ib:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.2)
    ib:SetScript("OnClick", function(self)
      selected = (selected ~= self.key) and self.key or nil
      ns.RefreshOptions()
    end)
    ib:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(ns.LabelOf(self.key))
      GameTooltip:AddLine("Click to pick it, then move it left or right.", 1, 1, 1, true)
      GameTooltip:Show()
    end)
    ib:SetScript("OnLeave", GameTooltip_Hide)
    icons[n] = ib
  end
  local empty = grey(label(c3, ""))
  empty:SetPoint("TOPLEFT", c3, "TOPLEFT", IN, ly - 6)
  empty:SetPoint("RIGHT", c3, "RIGHT", -IN, 0)
  local left = button(c3, "< Move left", 110, 24)
  left:SetPoint("TOPLEFT", c3, "TOPLEFT", IN, ly - 44)
  left:SetScript("OnClick", function() ns.MoveKey(selected, -1); changed() end)
  local right = button(c3, "Move right >", 110, 24)
  right:SetPoint("LEFT", left, "RIGHT", 8, 0)
  right:SetScript("OnClick", function() ns.MoveKey(selected, 1); changed() end)
  local more = grey(label(c3, ""))
  more:SetPoint("LEFT", right, "RIGHT", 16, 0)
  c3:SetHeight(-(ly - 44) + 24 + IN)
  syncs[#syncs + 1] = function()
    local keys = {}
    for _, key in ipairs(ns.OrderedKeys()) do
      if ns.RowOf(key) == sel and ns.IsOn(key) then keys[#keys + 1] = key end
    end
    local selIn = false
    for m, ib in ipairs(icons) do
      local key = keys[m]
      ib.key = key
      if key then
        local r = reminder(key)
        ib.tex:SetTexture(r and r.icon() or 134400)
        ib.sel:SetShown(key == selected)
        if key == selected then selIn = true end
        ib:Show()
      else
        ib:Hide()
      end
    end
    empty:SetText(#keys == 0 and ("Nothing in row " .. sel .. " yet. Pick \"Row " .. sel .. "\" for a reminder "
      .. "on the Raid Buffs or Consumables page.") or "")
    more:SetText(#keys > stripMax and ("+" .. (#keys - stripMax) .. " more") or "")
    left:SetShown(#keys > 1)
    right:SetShown(#keys > 1)
    left:SetEnabled(selIn and keys[1] ~= selected)
    right:SetEnabled(selIn and keys[#keys] ~= selected)
  end
  y = y - c3:GetHeight()
  return -y
end

---------------------------------------------------------------------------
-- Tab: Edit categories
---------------------------------------------------------------------------

local KIND_HELP = {
  items = "MayBuff offers the first item of this list that you carry, top first (your additions go on "
    .. "top). While any of their buffs is active, the reminder stays away.",
  weapon = "MayBuff puts the first item of this list that you carry on the weapon, top first "
    .. "(your additions go on top).",
  buffs = "Buffs that count as Well Fed besides the one named Well Fed (for foods whose buff has its own name).",
  eat = "MayBuff finds the Well Fed foods in your bags by itself and eats the highest-level one. Add a food "
    .. "to always eat it first; remove one to never have it eaten.",
}

local LIST_LINES = 13

local function BuildEditPage(page)
  local catKey = ns.CAT_LIST[1].key
  local offset = 0
  local status

  grey(label(page, "Category")):SetPoint("TOPLEFT", page, "TOPLEFT", 4, -5)
  local catChoices = {}
  for _, c in ipairs(ns.CAT_LIST) do catChoices[#catChoices + 1] = { c.key, c.label } end
  dropdown(page, 300, 64, 0, catChoices, function() return catKey end,
    function(v) catKey = v; offset = 0; status:SetText("") end)
  local restore = button(page, "Restore defaults", 130)
  restore:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
  restore:SetScript("OnClick", function()
    ns.CatRestore(catKey)
    status:SetText("Restored the built-in list.")
    changed()
  end)
  tooltip(restore, "Restore defaults", "Removes your additions and brings back removed items, for this category only.")

  local help = grey(label(page, ""))
  help:SetPoint("TOPLEFT", page, "TOPLEFT", 4, -30)
  help:SetPoint("RIGHT", page, "RIGHT", -4, 0)

  -- The list
  local listTop = -62
  local lines = {}
  for i = 1, LIST_LINES do
    local l = CreateFrame("Frame", nil, page)
    l:SetHeight(22)
    l:SetPoint("TOPLEFT", page, "TOPLEFT", 0, listTop - (i - 1) * 23)
    l:SetPoint("RIGHT", page, "RIGHT", 0, 0)
    l.bg = l:CreateTexture(nil, "BACKGROUND")
    l.bg:SetAllPoints()
    l.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetSize(20, 20)
    l.icon:SetPoint("LEFT", 4, 0)
    l.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    l.name = label(l, "", "GameFontHighlightSmall")
    l.name:SetPoint("LEFT", l.icon, "RIGHT", 6, 0)
    l.name:SetWidth(250)
    l.name:SetWordWrap(false)
    l.ids = grey(label(l, ""))
    l.ids:SetPoint("LEFT", l, "LEFT", 290, 0)
    l.tag = label(l, "")
    l.tag:SetPoint("LEFT", l, "LEFT", 440, 0)
    l.btn = button(l, "", 80, 20)
    l.btn:SetPoint("RIGHT", l, "RIGHT", 0, 0)
    lines[i] = l
  end
  page:EnableMouseWheel(true)
  page:SetScript("OnMouseWheel", function(_, delta)
    offset = math.max(0, offset - delta * 3)
    ns.RefreshOptions()
  end)
  local scrollHint = grey(label(page, ""))
  scrollHint:SetPoint("TOPLEFT", page, "TOPLEFT", 4, listTop - LIST_LINES * 23 - 2)

  -- Adding
  local addY = listTop - LIST_LINES * 23 - 22
  divider(page, addY + 4)
  local itemLabel = label(page, "Item ID or link")
  itemLabel:SetPoint("TOPLEFT", page, "TOPLEFT", 4, addY - 8)
  local itemBox = editbox(page, 150)
  itemBox:SetPoint("TOPLEFT", page, "TOPLEFT", 100, addY - 4)
  local buffLabel = label(page, "Buff spell ID")
  buffLabel:SetPoint("TOPLEFT", page, "TOPLEFT", 266, addY - 8)
  local buffBox = editbox(page, 90)
  buffBox:SetPoint("TOPLEFT", page, "TOPLEFT", 346, addY - 4)
  local addBtn = button(page, "Add", 80)
  addBtn:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, addY - 3)
  status = label(page, "")
  status:SetPoint("TOPLEFT", page, "TOPLEFT", 4, addY - 32)
  status:SetPoint("RIGHT", page, "RIGHT", -4, 0)
  local addHelp = grey(label(page, ""))
  addHelp:SetPoint("TOPLEFT", page, "TOPLEFT", 4, addY - 48)
  addHelp:SetPoint("RIGHT", page, "RIGHT", -4, 0)
  for _, box in ipairs({ itemBox, buffBox }) do
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", function() addBtn:Click() end)
  end
  -- Shift-click an item (bags, chat) while the item box has focus.
  local function onLink(link)
    if itemBox:HasFocus() and type(link) == "string" then itemBox:SetText(link) end
  end
  if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", onLink) end
  if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", onLink) end

  local function idFrom(text)
    text = text or ""
    return tonumber(text:match("item:(%d+)") or text:match("spell:(%d+)") or text:match("^%s*(%d+)%s*$"))
  end

  local function finishAdd(kind, item, buff)
    ns.CatAdd(catKey, item, buff)
    itemBox:SetText("")
    buffBox:SetText("")
    local what = item and (ItemName(item) or ("item " .. item)) or (SpellName(buff) or ("spell " .. buff))
    if kind == "items" and not buff then
      status:SetText("|cffffcc00Added " .. what .. ", but MayBuff could not find the buff it gives. Remove it "
        .. "and add it again with its buff spell ID, or the reminder can't tell when it is active.|r")
    else
      status:SetText("|cff66ff66Added " .. what .. ".|r")
    end
    changed()
  end

  addBtn:SetScript("OnClick", function()
    local c = ns.CATS[catKey]
    itemBox:ClearFocus()
    buffBox:ClearFocus()
    if c.kind == "buffs" then
      local buff = idFrom(buffBox:GetText())
      if not buff or not SpellName(buff) then
        status:SetText("|cffff6666Enter a buff spell ID (a number) that exists.|r")
        return
      end
      finishAdd(c.kind, nil, buff)
      return
    end
    local item = idFrom(itemBox:GetText())
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not item or (instant and not instant(item)) then
      status:SetText("|cffff6666Enter an item ID or shift-click an item into the box.|r")
      return
    end
    local buff = idFrom(buffBox:GetText())
    if c.kind == "weapon" or c.kind == "eat" or buff then
      finishAdd(c.kind, item, c.kind == "items" and buff or nil)
      return
    end
    -- Find the buff from the item's use effect, once the item has loaded.
    buff = ns.ItemBuff(item)
    if buff or not (Item and Item.CreateFromItemID) then
      finishAdd(c.kind, item, buff)
      return
    end
    status:SetText("Looking up the item...")
    local key = catKey
    Item:CreateFromItemID(item):ContinueOnItemLoad(function()
      if key == catKey then finishAdd(c.kind, item, ns.ItemBuff(item)) end
    end)
  end)

  syncs[#syncs + 1] = function()
    local c = ns.CATS[catKey]
    help:SetText(KIND_HELP[c.kind] or "")
    local isBuffs, isWeapon = c.kind == "buffs", c.kind == "weapon" or c.kind == "eat"
    itemLabel:SetShown(not isBuffs)
    itemBox:SetShown(not isBuffs)
    buffLabel:SetShown(not isWeapon)
    buffBox:SetShown(not isWeapon)
    buffLabel:ClearAllPoints()
    buffBox:ClearAllPoints()
    local bx = isBuffs and 4 or 266
    buffLabel:SetPoint("TOPLEFT", page, "TOPLEFT", bx, addY - 8)
    buffBox:SetPoint("TOPLEFT", page, "TOPLEFT", bx + 80, addY - 4)
    addHelp:SetText(isBuffs and "Find a buff's spell ID on a database site, or in its tooltip with an ID addon."
      or isWeapon and "Shift-click an item from your bags into the box, or type its ID."
      or "Shift-click an item from your bags into the box, or type its ID. The buff ID is found "
        .. "automatically; fill it in only if that fails.")

    -- Entries in use, then removed ones (to put back).
    local rows = {}
    for _, e in ipairs(ns.CatEntries(catKey)) do rows[#rows + 1] = e end
    local removed = DB().cats[catKey] and DB().cats[catKey].remove or {}
    local buffOf = {}
    for _, e in ipairs(c.builtin) do
      if e.item then buffOf[e.item] = e.buff end
    end
    local gone = {}
    for id in pairs(removed) do gone[#gone + 1] = id end
    table.sort(gone)
    for _, id in ipairs(gone) do
      local kind, num = id:sub(1, 1), tonumber(id:sub(2))
      if num then
        if kind == "i" then rows[#rows + 1] = { item = num, buff = buffOf[num], removed = true }
        else rows[#rows + 1] = { buff = num, removed = true } end
      end
    end
    offset = math.max(0, math.min(offset, #rows - LIST_LINES))
    for i, l in ipairs(lines) do
      local e = rows[i + offset]
      if e then
        local name, icon
        if e.item then
          name = ItemName(e.item) or ("Item " .. e.item .. " (loading...)")
          icon = ItemIcon(e.item)
        else
          name = SpellName(e.buff) or ("Spell " .. tostring(e.buff))
          icon = SpellIcon(e.buff)
        end
        l.icon:SetTexture(icon or 134400)
        l.icon:SetDesaturated(e.removed == true)
        l.name:SetText(name)
        l.name:SetTextColor(e.removed and 0.5 or 1, e.removed and 0.5 or 1, e.removed and 0.5 or 1)
        local ids = {}
        if e.item then ids[#ids + 1] = "item " .. e.item end
        if e.buff then ids[#ids + 1] = "buff " .. e.buff
        elseif c.kind == "items" then ids[#ids + 1] = "|cff999999buff found by name|r" end
        l.ids:SetText(table.concat(ids, "  "))
        if e.removed then
          l.tag:SetText("|cff888888removed|r")
          l.btn:SetText("Put back")
          l.btn:SetScript("OnClick", function() ns.CatAdd(catKey, e.item, e.buff); changed() end)
        else
          l.tag:SetText(e.added and "|cff66ff66your addition|r" or e.found and "|cff88ccffin your bags|r" or "")
          l.btn:SetText("Remove")
          l.btn:SetScript("OnClick", function() ns.CatRemove(catKey, e); changed() end)
        end
        l:Show()
      else
        l:Hide()
      end
    end
    scrollHint:SetText(#rows > LIST_LINES and "Scroll with the mouse wheel to see the whole list." or "")
    restore:SetEnabled(ns.CatChanged(catKey))
  end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function ShowTab(i)
  current = i
  for n, p in ipairs(pages) do
    p:SetShown(n == i)
    tabs[n]:SetSelected(n == i)
  end
  CloseEditor()
  ns.RefreshOptions()
end

function ns.RefreshOptions()
  if not gui or not gui:IsShown() then return end
  for _, fn in ipairs(topSyncs) do fn() end
  for _, fn in ipairs(pages[current].syncs) do fn() end
  gui.preview:SetText(ns.IsPreviewing() and "End preview" or "Preview")
  gui.lock:SetText(DB().locked and "Unlock rows" or "Lock rows")
end

-- One sidebar entry, highlighted like a line in the quest log.
local function navButton(parent, text, sub, y)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(40)
  b:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, y)
  b:SetPoint("RIGHT", parent, "RIGHT", -4, 0)
  local function glow(layer, alpha)
    local g = b:CreateTexture(nil, layer)
    g:SetAllPoints()
    g:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    g:SetBlendMode("ADD")
    g:SetAlpha(alpha)
    return g
  end
  local bg = glow("BACKGROUND", 0.8)
  glow("HIGHLIGHT", 0.4)
  local t = label(b, text, "GameFontNormal")
  t:SetPoint("TOPLEFT", 10, -7)
  local st = grey(label(b, sub, "GameFontHighlightSmall"))
  st:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -2)
  function b:SetSelected(on)
    bg:SetShown(on)
    local c = on and C.text or C.gold
    t:SetTextColor(c[1], c[2], c[3])
  end
  return b
end

local PAGE_TOP = 34 -- below the title bar
local BAR = 24      -- room for the scroll bar

function ns.BuildOptions()
  if gui then return end
  gui = CreateFrame("Frame", "MayBuffFrame", UIParent, "BasicFrameTemplateWithInset")
  gui:SetSize(W, H)
  gui:SetPoint("CENTER")
  gui:SetFrameStrata("DIALOG")
  gui:SetToplevel(true)
  gui:SetClampedToScreen(true)
  gui:EnableMouse(true)
  gui:SetMovable(true)
  gui:RegisterForDrag("LeftButton")
  gui:SetScript("OnDragStart", gui.StartMoving)
  gui:SetScript("OnDragStop", gui.StopMovingOrSizing)
  tinsert(UISpecialFrames, "MayBuffFrame") -- Esc closes it
  gui:Hide()
  gui:SetScript("OnShow", ns.RefreshOptions)
  gui:SetScript("OnHide", function()
    CloseEditor()
    if ns.IsPreviewing() then ns.SetPreview(false) end
  end)
  -- Item names arrive from the server, and going elsewhere can hide a section:
  -- show both when they happen (one refresh for a burst).
  local namesPending = false
  for _, event in ipairs({ "GET_ITEM_INFO_RECEIVED", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    pcall(gui.RegisterEvent, gui, event)
  end
  gui:SetScript("OnEvent", function()
    if namesPending or not gui:IsShown() then return end
    namesPending = true
    C_Timer.After(0.3, function()
      namesPending = false
      ns.RefreshOptions()
    end)
  end)

  local title = label(gui, "MayBuff", "GameFontHighlight")
  title:SetPoint("TOP", gui, "TOP", 0, -5)

  -- Sidebar: sections, and the switches that apply everywhere.
  local nav = CreateFrame("Frame", nil, gui)
  nav:SetPoint("TOPLEFT", 6, -26)
  nav:SetPoint("BOTTOMLEFT", 6, 6)
  nav:SetWidth(NAV_W - 6)
  local navEdge = nav:CreateTexture(nil, "ARTWORK")
  navEdge:SetPoint("TOPRIGHT", 0, -6)
  navEdge:SetPoint("BOTTOMRIGHT", 0, 6)
  navEdge:SetWidth(1)
  paint(navEdge, C.line)

  -- Settings in the sidebar belong to every page.
  syncs = topSyncs
  check(nav, "Enabled", 14, -14,
    function() return DB().enabled end, function(v) DB().enabled = v end,
    "Enable MayBuff", "Switches every reminder on or off.")

  local names = {
    { "Raid Buffs", "What you cast and get" },
    { "Consumables", "Food, flasks, elixirs" },
    { "Rows & order", "Layout of the icons" },
    { "Edit categories", "What counts as what" },
  }
  local builders = { BuildRaidPage, BuildConsPage, BuildRowsPage, BuildEditPage }
  for i, n in ipairs(names) do
    local t = navButton(nav, n[1], n[2], -48 - (i - 1) * 44)
    t:SetScript("OnClick", function() ShowTab(i) end)
    tabs[i] = t
  end

  local preview = button(nav, "Preview", NAV_W - 30, 24)
  preview:SetPoint("BOTTOMLEFT", nav, "BOTTOMLEFT", 12, 40)
  preview:SetScript("OnClick", function()
    ns.SetPreview(not ns.IsPreviewing())
    ns.RefreshOptions()
  end)
  tooltip(preview, "Preview",
    "Shows every reminder that is switched on, in its row, whether or not it is missing, so you can see "
      .. "the layout. Drag the blue strip above a row to move it. Ends when you close this window.")
  gui.preview = preview
  local lock = button(nav, "Unlock rows", NAV_W - 30, 24)
  lock:SetPoint("BOTTOMLEFT", nav, "BOTTOMLEFT", 12, 10)
  lock:SetScript("OnClick", function()
    ns.SetLocked(not DB().locked)
    ns.RefreshOptions()
  end)
  tooltip(lock, "Unlock rows", "Shows a blue strip above every row so you can drag it, also after this window "
    .. "closes. Lock them again when you are done.")
  gui.lock = lock

  -- Pages scroll when they are taller than the window (the Edit categories
  -- page has its own scrolling list instead).
  local viewW, viewH = W - NAV_W - PAD * 2, H - PAGE_TOP - 58
  for i = 1, #names do
    local scrolls = builders[i] ~= BuildEditPage
    local holder = CreateFrame(scrolls and "ScrollFrame" or "Frame", nil, gui,
      scrolls and "UIPanelScrollFrameTemplate" or nil)
    holder:SetPoint("TOPLEFT", gui, "TOPLEFT", NAV_W + PAD, -PAGE_TOP)
    holder:SetSize(scrolls and viewW - BAR or viewW, viewH)
    local p = holder
    if scrolls then
      p = CreateFrame("Frame", nil, holder)
      p:SetSize(viewW - BAR - 6, viewH)
      holder:SetScrollChild(p)
    end
    holder:Hide()
    holder.syncs = {}
    pages[i] = holder
    syncs = holder.syncs
    local h = builders[i](p)
    syncs = topSyncs
    if scrolls then
      p:SetHeight(math.max(h or viewH, viewH))
      holder:HookScript("OnVerticalScroll", CloseEditor)
    end
  end

  -- What the icons in game do
  local legend = grey(label(gui, "In game: click a coloured icon to cast or use it. Grey icons only remind you "
    .. "(Camp, Well Fed with no food) or, for a groupmate's buff, ask your group in chat. Middle-click hides "
    .. "an icon until the next loading screen."))
  legend:SetPoint("BOTTOMLEFT", gui, "BOTTOMLEFT", NAV_W + PAD, 14)
  legend:SetPoint("RIGHT", gui, "RIGHT", -PAD, 0)
  local legendLine = gui:CreateTexture(nil, "ARTWORK")
  paint(legendLine, C.line)
  legendLine:SetHeight(1)
  legendLine:SetPoint("BOTTOMLEFT", gui, "BOTTOMLEFT", NAV_W + PAD, 50)
  legendLine:SetPoint("RIGHT", gui, "RIGHT", -PAD, 0)

  ShowTab(1)
end

-- Options -> AddOns gets a small page with a button that opens the window.
local entryDone = false
function ns.RegisterOptionsEntry()
  if entryDone then return end
  entryDone = true
  -- Small entry in Options -> AddOns that opens this window.
  local opt = CreateFrame("Frame")
  opt.name = "MayBuff"
  local ot = label(opt, "MayBuff", "GameFontNormalLarge")
  ot:SetPoint("TOPLEFT", PAD, -PAD)
  local od = label(opt, "Settings open in their own window. You can also type /maybuff.")
  od:SetPoint("TOPLEFT", ot, "BOTTOMLEFT", 0, -8)
  local ob = button(opt, "Open MayBuff settings", 200)
  ob:SetPoint("TOPLEFT", od, "BOTTOMLEFT", 0, -14)
  ob:SetScript("OnClick", function()
    if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
    if InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then HideUIPanel(InterfaceOptionsFrame) end
    if not gui then ns.BuildOptions() end
    gui:Show()
  end)
  if Settings and Settings.RegisterCanvasLayoutCategory then
    local category = Settings.RegisterCanvasLayoutCategory(opt, opt.name)
    Settings.RegisterAddOnCategory(category)
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(opt)
  end
end

function ns.ToggleOptions()
  if not gui then ns.BuildOptions() end
  gui:SetShown(not gui:IsShown())
end
