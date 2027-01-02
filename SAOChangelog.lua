-- Generated from CHANGELOG.md by tools/make_changelog.py - do not edit by hand.
local _, ns = ...
ns.CHANGELOG_TEXT = [=[
|cff66d9ffv1.6.5|r
|cffffffffFIXES|r
  • Rare markers no longer get stuck on normal mobs or players after a rare's nameplate is reused.
  • The RARE tag and the rare SYSTEM NOTICE are much easier to read (plain font, no heavy outline).
  • Flight timer: about 40 more known routes from InFlight's latest data, including Hyjal (Nordrassil) and the new Forever flight points, so fewer flights say "learning".
  • Clicking the rare alert no longer triggers a "blocked action" error: the skull is now placed by the click itself.
|cffffffffNEW|r
  • Full SAO action bars (opt-in): five bars with SAO styling, grid (any rows or columns) or arc layouts, automatic paging for forms, stances and stealth, vehicle bars, keybinds and drag & drop, cyan proc glow, range and mana tints, cooldown numbers and an optional out-of-combat fade. Turn it on in Settings > Action Bars (reloads the UI); stays off while Bartender, Dominos or ElvUI bars are loaded.
  • Better frame snapping while unlocked: frames snap to equal gaps between neighbours (with a "24 px" guide), the pull is gentler and less jumpy, and holding Alt while dragging places a frame freely. Click a frame, then nudge it with the arrow keys (Shift: 10 px, Esc: deselect); a readout shows its position from the screen centre. The SNAP button shows the grid size with - / + buttons beside it.
  • Alliance / Horde crest on player targets and focus, plus an optional race name (/sao faction, /sao race) - no more trying to heal the wrong faction.
  • Show yourself in the frames: your own frame at the top of the party column (optional) and a switch to leave yourself out of the raid frames (/sao partyself, /sao raidself).
  • Pet frames: small pet bars under party members and pet frames below the raid groups, clickable and Clique-ready (/sao partypets, /sao raidpets).
  • Player cast bar can be SAO, Blizzard's or none, and the target and focus cast bars can be switched off (/sao castbar, /sao targetcast, /sao focuscast).
  • SAO stance bar for forms, stances and stealth, and an SAO totem bar with timers - both movable while unlocked (/sao stance, /sao totems).
  • SAO whisper popup: a message card with the sender and message when someone whispers you; press your reply key to answer (/sao whisper, /sao whispertest).
  • Leader marker: a crown on the party or raid leader's frame, and an assist marker on raid assistants (/sao leader).
  • Rare notice is clickable: click it to target the rare (when it's in range) and mark it with a skull. Works out of combat; if the rare shows up mid-fight, it becomes clickable once combat ends. The notice now stays up for 8 seconds.
  • Shields on healthy targets: when a shield is bigger than the missing health, the whole shield now shows over the health bar from the right end, so you can see how much is left.
|cffffffffNEW COMMANDS|r
  • |cffffd27f/sao leader|r, |cffffd27f/sao faction|r, |cffffd27f/sao race|r, |cffffd27f/sao partyself|r, |cffffd27f/sao raidself|r, |cffffd27f/sao partypets|r, |cffffd27f/sao raidpets|r, |cffffd27f/sao targetcast|r, |cffffd27f/sao focuscast|r, |cffffd27f/sao stance|r, |cffffd27f/sao totems|r, |cffffd27f/sao whisper|r, |cffffd27f/sao whispertest|r
  • |cffffd27f/sao bars|r turns the SAO action bars on or off (takes effect after a /reload); |cffffd27f/sao bars fade|r, |cffffd27f/sao bars grid|r, |cffffd27f/sao bars reset|r
  • |cffffd27f/sao reset|r also puts the SAO action bars back in their default spots (positions only; |cffffd27f/sao bars reset|r resets their layouts too)
  • |cffffd27f/sao castbar|r now cycles SAO / Blizzard / none (or |cffffd27f/sao castbar sao||blizzard||none|r)

|cff66d9ffv1.6.4|r
|cffffffffFIXES|r
  • |cffffffffFixed: parts of the screen becoming unclickable in dungeons.|r Blizzard's empty loot-roll holder above the action bars and its hidden damage meter rows kept catching clicks after group loot and fights; both are now click-through. Party frames also only take clicks on their name and bars, not the empty space around them.
  • Nameplate HP % no longer lags about half a second behind.
  • Cast bars no longer end early when you press another spell during a cast.
  • Threat: mobs stunned or charged at the pull no longer show as someone else's; arrows and the % now simply mean "it's on you".
  • Raid frames show shields and incoming heals straight away.
  • The RARE tag no longer sticks to normal mobs after a rare.
  • Dozens of smaller fixes from a full code review: fewer errors in dungeons, vendor tab labels and quest button text with those skins off, |cffffd27f/sao loot|r toggling, the trade preview, and more.
|cffffffffNEW|r
  • New tabbed settings window (General, Unit Frames, Nameplates, Windows, Extras) with on/off switches and descriptions.
  • Minimap button (left-click settings, right-click lock/unlock) and an in-game "What's new" changelog.
  • Flight timer: destination, time left and progress while flying. Route times come from InFlight's data, unknown routes are learned, the Frequent Flier bonus is included, and it survives a /reload mid-flight.
  • Movable SAO player cast bar, and a seconds-left counter on every cast bar.
  • Rare mobs get silver (rare) or gold (rare elite) diamond tips and a RARE tag, plus an optional on-screen SYSTEM NOTICE and chime.
  • Slim power bar under enemy nameplates for mobs that use mana, rage, energy and so on.
  • Damage meter: dropdown menus for the view and the fight, including past fights.
  • Works with click-casting addons like Clique: your click bindings now apply on SAO player, target, focus, party and raid frames.
  • Support for a bold SAO font file (|cffffd27fFonts\SAOUI-Bold.ttf|r, you supply it).
|cffffffffCHANGES|r
  • Health and mana numbers show two decimals (e.g. 2.87K); percentages stay whole numbers.
  • Bigger, centred health bars; taller damage meter bars; a bigger cast bar with a lighter border.
  • Loot rolls say why when you can only Pass (for example a unique item you already carry).
|cffffffffNEW COMMANDS|r
  • |cffffd27f/sao flight|r, |cffffd27f/sao castbar|r, |cffffd27f/sao casttime|r, |cffffd27f/sao platemana|r, |cffffd27f/sao minimap|r, |cffffd27f/sao changelog|r (or |cffffd27f/sao news|r), |cffffd27f/sao rarenotice|r, |cffffd27f/sao raresound|r, |cffffd27f/sao font on||off|r.
  • |cffffd27f/sao under|r lists every frame under the cursor, to track down anything blocking clicks.

|cff66d9ffv1.6.3|r
|cffffffffFIXES|r
  • |cffffffffFixed: invisible boxes building up on screen and blocking clicks.|r Over a play session, nameplate buff/debuff rows could be left behind when their nameplate went away, staying invisible but still catching clicks, until large parts of the screen couldn't be clicked without a /reload. They now always disappear with their nameplate and never take mouse clicks.
  • Closed a remaining gap where a hidden Blizzard damage meter row could stay clickable.
  • Disabling or logging out no longer resets nameplate settings the addon never changed (e.g. Blizzard's class-coloured friendly names).
  • Errors in frequently-running code are now caught and logged once (|cffffd27f/sao errors|r) instead of repeating and triggering the game's "large number of errors" warning.
  • The target frame's red bar works even when the game hides whether a mob is attackable.
  • Quest window buttons can no longer lose their position.
|cffffffffCHANGES|r
  • Frame placement: while unlocked, a |cffffffffSNAP: ON / OFF|r button sits at the top of the screen. Dragged frames show red guide lines when an edge or center lines up with another SAO frame or the screen center (like Blizzard's Edit Mode), and snap to it when close. Otherwise they snap by their nearest edge or center to the grid. A blue outline shows where the frame will land. Default grid is now 16.
  • Friendly nameplates in dungeons and raids (Blizzard's own) use class-coloured health bars and hide realm names (|cffffd27f/sao dungeonplates|r).
|cffffffffNEW COMMANDS|r
  • |cffffd27f/sao blockers|r lists any invisible frames catching clicks; |cffffd27f/sao blockers fix|r makes them click-through until /reload.

|cff66d9ffv1.6.2|r
|cffffffffFIXES|r
  • Right-click (targeting, looting) no longer randomly stops working until a /reload. Blizzard's hidden damage meter kept adding invisible rows that caught clicks.
  • Mobs tagged by another player stay grey on their nameplate when threat colouring kicks in, instead of turning green.
  • Threat colours on nameplates you haven't targeted now show the full green / yellow / orange / red range.
  • Quest window: Accept / Decline (and turn-in) buttons are centred under the text and no longer cut off.
  • Loot roll dialog: proper round item icon and a tighter layout.
  • Nameplate settings the addon changes are put back at logout, so disabling SAO Frames leaves your plates as they were.
|cffffffffCHANGES|r
  • Friendly nameplates in dungeons and raids keep the game's health bars instead of switching to names only.
  • Friendly nameplates are click-through, so they don't block clicks on mobs behind your group (|cffffd27f/sao clickthrough|r to turn off).
  • The target frame's health bar is always red on an enemy (|cffffd27f/sao targetred|r to turn off). Nameplates keep their threat colours.
  • Raid markers on enemy nameplates sit centred above the health bar.
  • Nameplate HP % updates faster (about 30 times a second, same as the unit frames).
|cffffffffNEW COMMANDS|r
  • |cffffd27f/sao clicks|r shows what your last right-clicks landed on; |cffffd27f/sao mouse|r shows what is under the cursor. Handy if a click ever doesn't go through.

|cff66d9ffv1.6.1|r
  • First public release on CurseForge.
  • Guild names under player names (frames and nameplates); pulsing "z Z Z" on the player frame while resting.
  • SAO-style quest windows (pickup, progress, turn-in, greeting) and NPC gossip window.
  • Softer steel-gray "white box" palette for vendor, trade, loot and roll windows; clean price digits.
  • Trade window item dividers; vendor tabs restyled; target-of-target moved above the target.
  • Full code review pass (meter, chat, social, loot, frames, nameplates) with all confirmed bugs fixed.

|cff66d9ffv1.5.0|r
  • SAO loot window, trade window and vendor window skins.

|cff66d9ffv1.4.0|r
  • SAO chat skin, social ring menu, need/greed/pass roll dialogs, raid markers, ready checks.
]=]
