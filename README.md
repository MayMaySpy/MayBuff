# MayBuff

**Rows of icons show the raid buffs and consumables you are missing. Click one to fix it.**

Made for **WoW: Forever**.

> **Made with AI:** this addon was written with the help of an AI coding
> assistant (Claude). If something behaves oddly, please open an issue on
> GitHub.

## What it reminds you of

**Raid buffs** your class can cast: Power Word: Fortitude, Mark of the Wild,
Thorns, Arcane Intellect, Divine Spirit, Shadow Protection and Battle Shout. In a group
the icon shows how many groupmates in range have it (12/15, or just the
number missing if you prefer), and a click buffs the first one without it (with the group version once three or more are missing and
you carry the reagent).

**Thorns** is for tanks only: groupmates with the tank role, and a raid's main
tanks. Alone, or while nobody is set as tank, it never shows.

Optionally it also shows buffs a groupmate's class could give you, as grey
icons. Click one and MayBuff asks your party or raid in chat, naming every such
buff you are missing ("Could I get Arcane Intellect and Mark of the Wild,
please? Thanks!"), at most once every 15 seconds.

**Consumables:**

- **Well Fed**: missing, or running out (see the warning time below).
  The click eats the best Well Fed food in your bags (MayBuff finds them
  itself). With no such food it hides, or shows a grey reminder if you prefer.
- **Flask**: no flask active and you carry one. Pick a flask, or let it take
  the best for where you are: one of the Hyjal flasks (Flask of Natural
  Accuracy, Aggression, Precision or Swiftness) in Mount Hyjal, Hyjal Summit
  and the Barrow Deeps, a classic flask everywhere else.
- **Drink**: none of Rumsey Rum Black Label, Gordok Green Grog or Kreeg's Stout
  Beatdown is up and you carry one. They stack with elixirs and flasks.
- **Dragonbreath Chili** (off until you switch it on): its own buff, on top of
  Well Fed. Eat your food first, then use the chili near the pull.
- **+1 melee damage** (off until you switch it on): Minor Force or the Alliance
  Bogling Root. They share one buff, which stacks with everything else.
- **Elixirs and scrolls**: tick the stats this character uses (Intellect,
  Agility, Spell Power, ...). A stat shows while none of its elixirs or scrolls
  is active and you carry one; the click uses the best one you have.
- **Weapon stone or oil** on your main hand and off hand: the click applies
  it. Pick one per hand (say an Elemental Sharpening Stone on the main hand and
  a Dense Sharpening Stone on the off hand) or let it take the first that fits.
  Each hand has its own icon (MH and OH), side by side.
- **Camp Benefits** and the **Arcane Censer** (in dungeons).

Each section can be limited to the open world, dungeons and raids.

## Settings

`/maybuff` (or `/mbuff`) opens the settings window. Its sidebar has four
sections, the Enabled switch, and the Preview and Lock buttons:

- **Raid Buffs** and **Consumables**: switch each reminder on or off and pick
  its icon row. Hover a reminder to see when it shows and what a click does.
  Raid Buffs lists your own class's buffs first, then what groupmates can give
  you. While a section shows nothing because of where you are, it says so.
- **Rows & order**: pick a row to change its icon size, spacing, grow
  direction, names under the icons, icons per line (after that many the row
  wraps onto a new line, going down or up), glow (marching ants, soft pulse or thin
  border, in a colour you choose) and "Remind me early": how many minutes before a
  buff, flask, elixir, drink or weapon oil runs out its icon shows again, with
  the time left on it. Add up to 6 rows or remove any of them. Each row
  shows its icons in order: click one, then move it left or right.
- **Edit categories**: change what is inside a category, such as the flasks,
  the drinks, the elixirs of a stat, the weapon oils, the Well Fed foods to eat,
  or the food buffs that count as Well Fed. Remove items you never want offered, add new ones (shift-click an item
  into the box; its buff is found automatically), or restore the defaults.

**Preview** (in the sidebar) shows every switched-on reminder in its row, whether
or not it is missing, so you can see the layout and drag the rows into place.
It ends when you close the window.

## In game

- **Click** a coloured icon to cast the buff or use the item.
- **Grey** icons only remind you (Camp, Well Fed with no food), or ask your
  group for a buff.
- **Middle-click** an icon to hide it until the next loading screen.
- The icons hide in combat (the game allows no changes to clickable icons
  there) and come back when it ends.
- `/maybuff unlock` shows a strip above every row that you can drag; `/maybuff lock`
  fixes them in place. `/maybuff reset` puts the rows back in the middle of
  the screen. `/maybuff debug` shows how each raid buff you cast counts the
  group (who is out of range, who has it), if the count looks wrong.

## Credits

MayBuff is modelled on the **Aura Buff Reminders** module of
EllesmereUI by Ellesmere.
How it decides what to remind you of, and the spell and item IDs in
`Data.lua`, follow that module. MayBuff is its own code, not a fork, and is
not made or endorsed by the EllesmereUI author. If you use EllesmereUI, its
reminders do the same job and more.

## License

MIT for MayBuff's own code. Made by Maylane.
