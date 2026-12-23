# Changelog

## 0.1.5 (2026-12-23)

- Uses much less CPU: MayBuff only looks again when something changes that can
  affect a reminder, at most twice a second, and only reads what changed.
  Loot it has no use for is ignored, and it does nothing in combat.
- Fixed: item or spell data the game could not load was asked for over and over.
- `/maybuff perf` prints how often MayBuff looked since the last time you typed
  it, why, and how long it took.

## 0.1.4 (2026-12-22)

- New raid buff: Thorns, for druids. It only looks at tanks (the tank role, or
  a raid's main tanks) and never shows while nobody is set as tank.
- The settings window now uses the game's own look: window, buttons, tick
  boxes, menus and scroll bar.
- Raid Buffs lists your own class's buffs first and what groupmates can give you
  below. Buffs that can never show for your class are no longer listed or
  previewed.
- A section that is hidden because of where you are now says so.
- Clearer names: "Icon row" (was "Shows in") and "Remind me early" (was "Warn").
- "My order" has an Edit button next to it that opens the list.
- MayBuff has its own icon in the addon list.

## 0.1.3

- Weapon stones and oils, and flasks: a new "My order" choice. Tick the ones
  you want and sort them; MayBuff uses the first ticked one you carry (and,
  for weapons, that fits). Main hand, off hand and flask each have their own
  order, saved per character. "Any" and a single fixed pick work as before.
- Raid buffs and consumables each have a new switch, "In the open world, only
  in capital cities": with it on, that section's reminders show in the open
  world only in Stormwind, Ironforge, Darnassus, Orgrimmar, Thunder Bluff and
  Undercity. Dungeons and raids are not affected.

## 0.1.2

- Removed the look-only icons in combat. The icons now simply hide in combat
  and come back when it ends.
- Raid buffs: groupmates whose range can't be told are counted when they are
  near enough to be seen, so the group count (12/15) no longer goes missing.
- New reminder: +1 melee damage from Minor Force or Bogling Root (Alliance),
  its own buff that stacks with the rest. Off until you switch it on, under
  Consumables, Weapon and more.
- Preview shows a sample group count on the raid buffs.
- `/maybuff debug` lists how each raid buff you cast counts the group.

## 0.1.1

First version. Modelled on the Aura Buff Reminders of EllesmereUI (see Credits
in the README).

- Raid buff reminders for the buffs you can cast, counting groupmates in range
  (12/15 on the icon, or the number missing).
- Click a buff a groupmate can give you to ask your party or raid for your
  missing buffs in chat.
- Consumable reminders: Well Fed (a click eats the best Well Fed food in your
  bags), flasks (including the Hyjal flasks, preferred in their zones), drinks (Rumsey Rum, Gordok Green Grog, Kreeg's Stout),
  Dragonbreath Chili,
  elixirs and scrolls per stat, weapon stones and oils for the main hand and off
  hand (an icon each, MH and OH), Camp Benefits and the
  Arcane Censer.
- Click an icon to cast or use it, middle-click to hide it until the next
  loading screen.
- In combat, look-only icons for buffs that run out during the fight.
- Icons sit in rows that each move on their own (up to 6). Every reminder picks
  its row, each row has its own icon size, spacing, grow direction, icons per
  line (wraps onto new lines), labels,
  glow (style and colour) and a warning time that shows a buff again shortly
  before it runs out,
  and you set the order of the icons in each row.
- Settings window with `/maybuff`: a flat dark window with a sidebar, toggle
  switches and a Preview that shows every
  switched-on reminder so you can see and arrange the layout.
- Edit what is inside each category: add or remove flasks, drinks, elixirs,
  weapon oils, foods and food buffs, or restore the defaults.
