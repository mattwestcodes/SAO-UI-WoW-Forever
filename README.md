# SAO Frames (WoW Forever)

SAO-style unit frames: angled health bar that turns green → yellow → red, name on the left,
`HP / MaxHP   HP%   LV: xx` underneath, a class-colored badge with your class icon, a power bar
(mana / rage / energy / focus / runic power, colored by type), and debuff icons.

- **Player, target, party** – full-size frames. Debuffs show under the player and target frames
  and to the right of party frames. Party frames hide automatically in a raid.
- **Raid** – compact frames, one row per group (5 across, up to 8 rows): name, HP %, class-colored
  badge, up to 4 debuffs, out-of-range fading, and a power bar for healers.
- **Debuffs** – border colored by type (blue magic, purple curse, brown disease, green poison,
  red other), duration swipe, stack count, hover for the tooltip. On an enemy target only
  your own debuffs are shown by default.

## Install
Copy the `SAOFrames` folder into `World of Warcraft\_forever_\Interface\AddOns\`
(Battle.net → WoW Forever → gear icon → Show in Explorer/Finder). The folder must contain `SAOFrames.toc` directly.

## Settings window
Type `/sao` (or click the minimap button, SAO Frames in the minimap addon menu, or Esc > Options > AddOns)
to open the settings. Every setting is an on/off switch with a short description, split over six tabs:
- **General** – lock/unlock, reset positions, grid and snapping, grid spacing, frame and raid frame size,
  SAO font, dark background, smooth bars, minimap button, hiding Blizzard's frames and raid tools tab.
- **Unit Frames** – incoming heals, shields, red target bar, guild names, resting Z's, elite/rare borders,
  level colors, "only my debuffs" on enemies, raid power bars, cast bar options.
- **Nameplates** – SAO nameplates, enemy power bars, friendly player/NPC bars, dungeon friendly plates,
  click-through friendly plates, threat glow, threat-colored bars, threat role.
- **Windows** – damage meter, chat, social button, loot rolls, loot / trade / vendor / quest windows, plus previews.
- **Action Bars** – the optional SAO action bars: on/off, out-of-combat fade, empty slots, proc glow,
  range / mana tints, cooldown numbers, and per bar its buttons, columns, size, spacing, scale and layout.
- **Extras** – rare notice and chime, flight timer, debug report, command list and "What's new".

Settings that reload the UI ask first. The window remembers the last tab; Escape closes it. Each switch runs
the matching `/sao` command, so the two always agree.

While unlocked, a grid is drawn on screen (red center lines). With snapping on, a frame you drop
lands on the nearest grid point.

## Minimap button and What's new
Left-click the minimap button for the settings, right-click to lock/unlock frames, drag it around the
minimap edge. `/sao minimap` hides or shows it. After an update, chat mentions it once and the settings'
"What's new" button is marked NEW until you open it. `/sao changelog` (or `/sao news`) opens the
changelog any time.

## Commands
`/sao help` lists every command with its current setting.
- `/sao unlock` – shows blue "drag to move" handles on every frame (plus a raid placeholder); drag them
- `/sao lock` – lock them again
- `/sao scale 1.2` – player/target/party size (0.5–2)
- `/sao raidscale 0.7` – raid frame size (0.4–2)
- `/sao smooth` – animate bar changes (off by default so bars always show exact health)
- `/sao threat` – toggle threat glow on bar edges
- `/sao tank` – threat role: auto (default) → tank → dps
- `/sao bg` – toggle a dark panel behind player/target/party (off by default)
- `/sao raidpower` – raid power bars for healers only (default) or everyone
- `/sao targetdebuffs` – enemy target: only your debuffs (default) or all
- `/sao leader` – crown on the party/raid leader and assist marker on raid assists (on by default)
- `/sao blizz` – toggle hiding Blizzard's own unit and raid frames (reloads the UI).
- `/sao raidtools` – show/hide Blizzard's raid tools tab on the left edge (markers, ready check);
  hidden by default (reloads the UI)
- `/sao grid` / `/sao snap` / `/sao gridsize 32` – grid while unlocked, snapping, grid spacing
- `/sao castbar` – SAO player cast bar instead of Blizzard's (needs a /reload)
- `/sao casttime` – seconds-left counter on cast bars
- `/sao platemana` – power bar under enemy nameplates
- `/sao flight` – flight timer on/off
- `/sao bars` – SAO action bars on/off (takes effect after a /reload); `/sao bars fade` – fade bars 2-5
  out of combat; `/sao bars grid` – always show empty slots; `/sao bars reset` – bar positions and layouts back to default
- `/sao rarenotice` / `/sao raresound` – rare SYSTEM NOTICE / its chime
- `/sao minimap` – show/hide the minimap button
- `/sao changelog` (or `/sao news`) – what's new in this version
- `/sao errors` – list Lua errors this addon has caused (`/sao clearerrors` resets the log)
- `/sao reset` – reset positions and scale (SAO action bars: positions only)
- `/sao debug` – report what the debuff scan sees (works in combat)

Frames lock themselves automatically when combat starts.

If a click ever doesn't go through:
- `/sao mouse` – which frame is under the cursor
- `/sao under` – everything under the cursor (focus, clickable frames, nameplate hit box)
- `/sao clicks` – what your last clicks landed on
- `/sao blockers` – list invisible frames catching clicks; `/sao blockers fix` makes them click-through until /reload
- `/sao hplag` – measures for 20 s how long your target's health takes to update after each hit

Left-click a frame to target, right-click for the unit menu.

## Badge
- You and group members: class icon cut into a slanted chip with a class-colored outline (red outline while you're in combat).
- Target: red hostile / yellow neutral / green friendly, with the class icon if it's a player.

## Health and mana
Health refreshes about 30 times a second. Health and mana numbers show two decimals (2.87K, 1.25M);
rage, energy and the like are whole numbers. The % is a whole number, rounded down (19% means under 20%).
Incoming heals show as a pale green fill (`/sao heals`), shields as a pale blue layer (`/sao absorbs`).

## Nameplates
Mob nameplates use the SAO look: bold name with health % above an angled bar colored by reaction
(red = hostile, will attack if you get close; yellow = neutral; green = friendly; grey = tapped), a level badge
(colored by reaction), your debuffs with timers above the name, and threat glow + aggro arrows on
enemies only. Your current target's plate is slightly larger. Under the bar is an SAO cast bar with spell
icon and name: gold = interruptible, grey = can't be interrupted, red flash = interrupted.
Blizzard's own plate art is hidden. `/sao plates` turns them off (reloads). Turn off other nameplate addons such
as Threat Plates so they don't draw on top.

Enemies that use mana, rage, energy and so on get a slim power bar under the health bar (`/sao platemana`).

## Friendly nameplates
Friendly plates show the unit's debuffs and then its buffs in two rows under the bar.
The game hides friendly nameplates by default (friendly units only get name labels), so SAO Frames
turns friendly player health bars on (`/sao friendly`); friendly NPC bars are optional
(`/sao friendlynpcs`, off by default). Friendly plates are click-through, so they don't block clicks
on mobs behind your group (`/sao clickthrough`). In dungeons and raids the game locks friendly plates to
Blizzard's own style, so they won't be SAO-styled there; they keep Blizzard's health bars, with class
colours and no realm names (`/sao dungeonplates`).

## Cast bars
Every cast bar can show the seconds left on the right (`/sao casttime`). Your own casts use a movable
SAO cast bar instead of Blizzard's; drag it in `/sao unlock`. `/sao castbar` switches back to
Blizzard's (needs a /reload).

## Action bars
Optional (off by default): five SAO-styled action bars replace Blizzard's. Bar 1 pages for forms, stances,
stealth and vehicles like the default main bar; bars 2-4 use the Bottom Left / Right / Left bar slots and
bar 5 (Bottom Right slots) sits in an arc. Keybinds and drag & drop work as usual. Procs glow cyan, icons
turn red out of range and blue when you're short on mana, and cooldowns count down in seconds. Turn them on
in Settings > Action Bars (reloads the UI), where each bar's buttons, columns, size, spacing, scale and
layout (grid with any rows or columns, or arc) can be changed; drag the bars in `/sao unlock`.
`/sao reset` puts the bars back in their default spots (positions only). They stay off while Bartender, Dominos or ElvUI's
action bars are loaded.

## Flight timer
While on a flight path, a bar shows where you're headed, the time left and your progress. Route times
come from InFlight's data (see Credits); a route it doesn't know is timed on your first flight and
remembered. The Frequent Flier bonus is included, and a /reload mid-flight keeps the countdown going.
Drag it in `/sao unlock`; `/sao flight` turns it off.

## Focus
A focus frame (set focus as usual) styled like the target frame, a bit smaller, with its own
debuffs/buffs, threat glow and aggro arrows. Drag it in `/sao unlock`.

## Target of target
A compact frame under the right side of the target frame shows who your target is targeting
(name, health %, class/reaction badge, aggro glow). Click it to target that unit; it moves with the
target frame.

## Roles
Party members show a tank / healer / DPS icon next to their name (from the role they picked);
raid frames show a small one too.
The party or raid leader gets a crown on their player/target/focus/party/raid frame, and raid assistants
get Blizzard's assist marker (`/sao leader` turns both off).

## Names
Players show their first name and surname (stacked on two lines on the big frames), in bold.

## Buffs and debuffs
On clients with the game's aura containers (12.1+), buff/debuff rows are drawn by the game itself
(the only way to show enemy debuffs in combat there); rows sit in fixed positions; debuff borders are coloured by dispel type by the game
(magic, curse, disease, poison...), plain red for debuffs without a type such as stuns. Older clients use the addon's own rows. `/sao debug` says which mode is active.

- Your frame: your buffs, then your debuffs, in rows under the frame.
- Target: your debuffs on it, then its buffs (up to 7 each, leaving room for target of target).
- Party: debuffs to the right. Raid: up to 4 small debuffs.

## Threat glow and aggro arrows
Enemies only (target frame and nameplates). Arrows and edge glow share one color:
- DPS/healer, by your threat % on the mob: green < 50%, yellow 50-79%, orange 80-99%,
  red = you have aggro (pulsing).
- Tank: green = solidly yours, yellow = slipping, orange = about to lose it, red = lost
  (orange/red pulse).
While you're on an enemy's threat list its health bars (nameplate, target, focus) take the same
threat color; out of combat nameplates show reaction color and frames show health color.
`/sao threatbars` turns this off. The target frame always shows a red bar on an enemy (nameplates
keep their threat colors; tapped mobs stay grey); `/sao targetred` turns that off.
Role is detected automatically: Defensive Stance, Bear/Dire Bear Form or Righteous Fury = tank;
otherwise your spec, then your group role. Your own, party and raid frames glow when that
person has aggro.

## Damage / heal meter
An SAO-styled meter window built on the game's own C_DamageMeter data (addons can't read
the combat log). Click the title for a dropdown of what to show (damage, DPS, healing, HPS,
damage taken, interrupts, dispels, deaths). Click the fight on the right of the header for current
fight, overall or a past fight. `R` resets, `X` closes. Unlock with `/sao unlock` to drag it (grid snap applies).
- `/sao meter` show/hide, `/sao meterreset` reset all fights, `/sao meterdebug` diagnostics
- Blizzard's built-in meter is faded out and shrunk out of the way while this one is shown (never hidden, so its data keeps flowing).
- In combat the numbers are secret values: they display fine, but there are no percentages or totals row.
- Needs the game's damage meter setting turned on; `/sao meterdebug` tells you if it's unavailable.

## SAO font
Drop a font named `SAOUI.ttf` into `Fonts\` (see `Fonts\README.txt`) and restart the game (new font
files aren't picked up by a /reload). An optional bold weight named `SAOUI-Bold.ttf` is used for bold
text. No font is bundled; you supply it.
Suggested: "SAO UI" by DarkBlackSwords (fan font of the anime UI) or Rajdhani (Google Fonts, OFL).
Turn it on or off with `/sao font on|off` (reloads) or in the settings. Missing/broken file = normal fonts.

## Elite / rare borders and level colors
- Enemy elite = gold outline, rare = silver, rare elite = gold + silver, boss = red + gold (`/sao elite`).
- Rares also get a diamond at each tip of the bar (silver for rare, gold for rare elite) and a RARE / RARE ELITE
  tag in front of the name. When a rare's nameplate appears, an SAO "SYSTEM NOTICE" pops up with a chime
  (each rare at most once per 5 minutes; `/sao rarenotice`, `/sao raresound` for the chime).
- Enemy levels are colored by difficulty: gray (no XP), green, white (within 2 of you), orange (+3/+4), red (+5 or more).
  Mobs too high for the client to reveal ("??") show a red "your level + 10" with a "+", e.g. 30+ (`/sao levels`).
- `/sao debug` lists, per nameplate, whether the aggro arrows are shown and why not.

## Chat, social menu, loot and other windows
- **Chat** (`/sao chat`): dark SAO glass panels, flat uppercase tabs (orange = selected), cyan input bar, SAO font.
- **Social menu** (`/sao social`, or click the round button; drag it while unlocked): Party / Friend / Guild / Raid / Whisper
  lists with sub-actions. Macro keybind: `/click SAOFrames_SocialButton`. `/sao socialtoggle` hides the button.
- **Loot rolls** (`/sao loot`): SAO message boxes with round NEED / GREED / DISENCHANT / PASS buttons and a countdown.
  `/sao loottest` shows a preview. If an SAO roll window ever fails, that roll falls back to Blizzard's window.
- **Loot, trade, vendor and quest windows** (`/sao lootwindow`, `/sao trade`, `/sao merchant`, `/sao quest`): SAO-styled
  windows in a soft steel-gray glass look. `/sao lootwindowtest` and `/sao tradetest` show previews.

## Credits

- Flight path times: from [InFlight](https://github.com/LudiusMaximus/InFlight) by TotalPackage, Deranjata and LudiusMaximus, used under the MIT License (notice in `SAOFlightData.lua`).
