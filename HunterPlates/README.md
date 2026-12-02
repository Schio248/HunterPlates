# HunterPlates 1.13.0

Enemy nameplates for hunters on **WoW: Forever 1.60.x** (`## Interface: 16001`). Pure Lua, no libraries. Settings are saved account-wide in `HunterPlatesDB`.

## What it does

| Part | Behaviour |
|---|---|
| Damage | (Setting: Full, Simple or Off. Simple: no shine, shake or sparks. Off: the bar just drops.) The health bar drops at once. The lost part flashes white (0.08 s), fades to metallic silver (0.22 s), a shine sweeps across it, then after 0.35 s it drains down over 0.45 s with a bright edge and sparks. Quick hits merge into one silver part. Hits of 15% max health or more shake the bar for 0.18 s. |
| Death | (Setting: on/off; off: the plate just goes.) The last silver part drains, the whole bar flashes white, 18 silver shards burst out and fall, the level turns into a skull, and the plate sinks 8 px and fades out over 0.6 s. |
| HP text | Current health on the left of the bar (`1,234`), percentage on the right (`82%`). |
| Range (hunters only) | By default the bar's border (2 px, setting: 1–6 px) takes the band's color: **Melee** blue, **Dead zone** red, **Auto Shot range** green, **Out of range** gray. Setting: border, label, or both. Without a range to show (label only, other plates with "Range only on my target", non-hunters) there is no border (up to 1.5.2 it was black). The label sits under the bar: the band's name in white on its color, 13-point text, 18 px tall at 100% (label size setting: 50–200%). |
| Fade | Beyond Auto Shot range (35 yd) the plate fades to 70% (setting: 20–100%). The game's own dimming of its plates (not targeted, far, behind walls) does not reach HunterPlates' plates (since 1.3.1). |
| Aggro | While the mob targets you (not your pet): 3 short red lines fanning out of each side of the bar, starting 1 px outside the target rim. Setting: Side lines, a small red "!" box at the right end of the name row, or Off. If the game hides whom the mob targets, its hidden answer drives the marker's visibility. |
| Raid marks | Blizzard's own raid target icon (the game picks the mark, hidden values included), 22 px at 100 % plate size and growing with it, left of the bar past the aggro side lines, drawn above HunterPlates' plate. The game anchors it to its own, narrower health bar, where HunterPlates' bar would cover it; HunterPlates anchors it to the game's plate frame at the bar's left edge instead (the bar sits centered on the plate), so it stays put when the mob dies, and puts it back when the game lays the plate out again. The game shows no raid marks on enemy players. Up to 1.12.0 raid marks were invisible (hidden with the rest of Blizzard's plate). No setting. |
| Target | White 1 px rim around the target's bar: outside the border, or right around the bar when there is no border. |
| Cast bar | Blizzard's own cast bar with the spell icon, where Blizzard puts it (under its health bar), drawn above HunterPlates' plate; the game draws it, hidden values included. Settings: on/off, size (50–200 %). |
| Debuffs | Blizzard's own debuff icons stay visible where Blizzard puts them, drawn above HunterPlates' plate (since 1.5.2; before, the bar covered them): the game draws the icons and their timers (by default your own debuffs), hidden values included. Setting: on/off. |
| Colors | Enemy players in their class color (setting, on by default; red if the game hides the class). Mobs red; with the neutral/tapped setting on: neutral yellow, tapped gray. |

HunterPlates hides everything Blizzard draws on an enemy plate (its whole UnitFrame, or every part of the plate if there is no UnitFrame), Blizzard's cast bar included; Blizzard's debuff icons stay visible unless the Debuffs setting is off. Hidden means fully transparent, including parts set to ignore their parent's transparency; if Blizzard changes a part's transparency, HunterPlates sets it back at once and checks again every frame. HunterPlates never calls Show or Hide on Blizzard's frames: that would run Blizzard's own scripts from addon code, which broke Blizzard's plates in 1.0.4. When the plate goes away, every part gets its original transparency back. Friendly plates are left to Blizzard.

## Install

Copy the `HunterPlates` folder (with `HunterPlates.toc` and `HunterPlates.lua`) to:

```
World of Warcraft\_forever_\Interface\AddOns\HunterPlates\
```

Tick HunterPlates in the AddOns list on the character screen. Enemy nameplates must be on (default key **V**).

## Commands

| Command | Does |
|---|---|
| `/hplates options` | Opens or closes the settings window (also `/hplates config`, or the game's **Options → AddOns → HunterPlates → Open HunterPlates options**). Drag it by the title bar; the close button or Esc closes it. |
| `/hplates test` | Preview plate in the middle of the screen: 3 boars, one hit every 0.8 s, range bands cycling, fade and death. Run it again to stop. |
| `/hplates test hidden` | The same preview through the hidden-health code path (see below). |
| `/hplates probe` | Opens a window with what this client allows: APIs, every range check and its answer, the target's values, Blizzard plate parts, the target's debuffs as the client gives them to addons, and the last 80 notes (deaths, debuffs seen in combat). The text is selected: **Ctrl+C** copies it. |
| `/hplates debug` | Shows the raw range answers under every plate: `melee / shot / 10yd / 28yd`, each yes, no or `-`. Run it again to hide them. |
| `/hplates minimap` | Shows the minimap button again after it was hidden in the settings. |
| `/hplates off` / `on` | Turns the plates off or on until `/reload`. |

## How range works

WoW gives addons no distance to an enemy, only "is this spell in range" and a few fixed interact distances (about 10 yd and 28 yd). HunterPlates checks every 0.1 s:

- **Melee:** Wing Clip or Mongoose Bite in range (5 yd). Raptor Strike is not used: on Forever its range check says "in range" at every distance.
- **Auto Shot range:** Auto Shot in range (8–35 yd); if Auto Shot can't be checked, Arcane Shot, Serpent Sting or Concussive Shot.
- **Dead zone:** can't shoot, but the 28 yd interact check says close. The dead zone can reach past the 10 yd interact check (seen in game). If a client blocks the interact check in combat, a mob that leaves melee counts as Dead zone; Forever does not block it.
- **Out of range:** can't shoot and beyond 28 yd: farther than 35 yd.

Where the answers come from:

- **Your target's plate:** first the range check of your action buttons (the one that turns them red), for Wing Clip, Mongoose Bite, Auto Shot, Arcane Shot, Serpent Sting or Concussive Shot on any action bar; then the spell checks against `target`.
- **Every other plate:** the spell checks against its nameplate unit.

Each spell is checked twice: by the ID of its highest known rank and by name, in that order. The first check that answers is used.

**No check is tested or dropped.** Up to 1.1.3 HunterPlates tested its checks against the 10 yd and 28 yd interact distances and dropped the ones that seemed wrong. Those tests caused every range bug:

- Raptor Strike's check says "in range" at every distance, so plates said **Melee** everywhere until the test dropped it, and in 1.1.1 (no tests on the target) for good.
- Auto Shot's dead zone reaches past the 10 yd check, so a working Auto Shot check said "out of range" at what the test took for 10–28 yd and was dropped; the plates then showed **Within / Beyond 28 yd** (1.0.1, 1.1.2; 1.1.0 by a similar rule beyond 28 yd).

The probe of build 70938 (1.1.2, in game) showed every Wing Clip, Mongoose Bite, Auto Shot, Arcane Shot, Serpent Sting and Concussive Shot check right, on the action button, against `target` and against nameplate units, in and out of combat; Raptor Strike's checks said "in range" at every distance. 1.1.4 uses exactly that.

Fallbacks, only if no check answers: no melee check (Wing Clip and Mongoose Bite not known and not on a bar) makes the band near the mob **Too close** (melee and dead zone together); no shot check makes the bands **Within 28 yd** / **Beyond 28 yd**.

## Hidden values (Forever's "secret values")

Forever has retail's combat restrictions: the client can hide health and other values from addons (`issecretvalue`). HunterPlates handles both cases:

- **Values visible:** the full animation runs in Lua, as described above.
- **Health hidden:** the bars get the hidden values directly; the silver bar is set 0.35 s after each health change, using the client's own bar easing if it has one. Flash, shine, sparks and death still play. The shake is skipped (it needs the damage size), and a heal also plays the flash. HP text uses `AbbreviateNumbers`, the percentage uses `UnitHealthPercent`; if the client refuses, the text stays empty.
- **Range hidden:** the range label shows only **Auto Shot range** / **Can't shoot** (through `SetAlphaFromBoolean`), and the plate does not fade.

`/hplates probe` in combat shows which case your client uses.

## How death is seen

The game removes a mob's plate the moment it dies, so HunterPlates plays the death on a copy on the normal UI layer below your windows. The copy is a separate frame: the living plate frame goes straight back to its pool, and a copy is always removed after 4 s at the latest, or at once if Blizzard reuses its plate for another mob.

Where the copy goes:

- Pinned to Blizzard's base plate frame, at the same spot as the living plate. Blizzard hides that frame when the mob dies, but it keeps its place, so the copy stays where the plate was.
- No frame tied to a nameplate is ever moved or frozen: on Forever that fails with `Can't move restricted frames` (what broke 1.0.4 and 1.0.5).
- Without a plate frame: the plate's last screen position (recorded every 0.1 s, when the game allows reading it).
- One frame later the copy is checked: if its position can be read and it is off screen or more than 40 px from the saved position, it moves to the saved position.

Each kill leaves a note on what HunterPlates saw, e.g. `kill seen (UnitIsDead, plate still on screen): copy pinned to the plate's spot; …` or `a mob hit 0.4 s ago lost its plate; counted as alive (…)`. Since 1.3.0 these notes are only in `/hplates probe`, not in chat (up to 1.2.0 the first 3 per session also went to chat).

A plate counts as dead when any of these holds:

- `UnitIsDead` says so (on a health change, a flag change or the removal);
- the last visible health was 0;
- your target, your pet's target, focus, mouseover or soft target is the same mob (same GUID) and dead;
- the plate was your target (or your pet's target) and that target is now dead.

A plate removed with none of these waits 0.15 s and checks again. If there is still no sign, it counts as killed when its health changed in the last 8 s, its range label did not say Out of range, and fewer than 3 plates vanished in the same frame. Many plates vanish at once when enemy nameplates are switched off (the nameplate key, V in WoW's default key bindings) or a loading screen starts; those are not kills.

## Errors

Every event handler, timer and animation runs protected: a Lua error stops only the plate it happens on (a death copy is removed), and the first 3 errors per session are written to chat (the only thing HunterPlates writes to chat by itself) as `HunterPlates: Lua error in … (please send a screenshot): …`. WoW hides Lua errors by default, so this is the only place you see them. `/hplates probe` counts them and lists them in its notes.

## Settings

`/hplates options` (or the game's Options → AddOns → HunterPlates) opens the settings window, in two columns (sizes and cast bar on the left; debuffs, aggro, range, bar text, effects, colors and the minimap button on the right; 760 × 506 px): sliders with a **Reset** button (5 % steps, the mouse wheel works too), checkboxes (click anywhere on the row) and choice buttons (each click steps to the next choice). Changes apply at once and are saved account-wide in `HunterPlatesDB` (the game writes it at logout or `/reload`).

| Setting | Range | Default | Effect |
|---|---|---|---|
| Plate size: your target | 50–200 % | 100 % | Scales your target's HunterPlates plate: bar, HP number and %, name, level, range label. It switches the moment you target a mob or switch away; your target's death copy keeps it. A saved plate size from 1.9.1 or older goes to both plate sliders. |
| Plate size: other mobs | 50–200 % | 100 % | The same for every plate except your target's; their death copies and `/hplates test` (at 130 %) use it. At 100 % the bar is 150 × 16 px. |
| Name size: your target | 8–16 pt, 1 pt steps | 10 pt | Your target's name. It switches the moment you target a mob; your target's death copy keeps it. Up to 1.10.0 it was a fixed 10 pt. |
| Name size: other mobs | 8–16 pt, 1 pt steps | 10 pt | The name of mobs you haven't targeted. Up to 1.9.1 the level text had the same size. |
| Level size: your target | 8–16 pt, 1 pt steps | 10 pt | The level text on your target's plate; the death skull in its place follows it. |
| Level size: other mobs | 8–16 pt, 1 pt steps | 10 pt | The level text on the other plates. A saved name size from 1.9.1 or older becomes this size, so the level keeps the size it had. |
| Cast bar length / Cast bar width (thickness) / Cast bar text size | 50–200 % each | 100 % | Blizzard's cast bar, relative to the size the game gives it (on top of the game's own scale for it). **Width** is the container's scale: bar, frame art, spell icon, spark and text grow alike. **Length** is its width (the game's width × length / width, so on screen × length); the classic style's frame art (`castBar.Border`, a fixed-size texture) is stretched the same way, so with length and width far apart the art's icon slot no longer matches the icon exactly. **Text** is the spell name's and its target name's text height (`NamePlateSetupOptions.castBarFontHeight` × text / width); in the classic style the name filled the bar with two anchors, and a font taller than its region is not drawn, so it is anchored left and right only. A saved cast bar size from 1.10.0–1.12.1 goes to all three (the same look). The game pins the cast bar container's width to its plate with two anchors (`Blizzard_NamePlates`, camelot build), so a scale alone grew only the name, icon and border (1.10.0 and 1.11.0 in game). Since 1.12.0 the container hangs from one point, its top edge where the game puts it, with the game's width as its own, so it grows downwards evenly. When the game lays the plate out again (it calls the cast bar's `ApplyStyleAndAnchoring`, or its two anchors are seen), it is hung again within 0.1 s. At 100 % and never moved, the game's layout is untouched. Its anchors, scale, level, frame art width and text height come back when the plate goes or the cast bar setting is turned off (the name's anchors when the game lays the plate out again). |
| Range shows on | Border / Label / Border and label | Border | Where the range band shows: the bar's border color, the label under the bar, or both. |
| Range only on my target | on / off | off | On: only your target's plate shows the range (border color and label); other plates have no border. Fading out of range still applies to all plates. |
| Border thickness | 1–6 px, 1 px steps | 2 px | Thickness of the border around the bar (at 100 % plate size); the target's white rim stays 1 px outside it, and the name row above and the range label below keep 1 px clear of the rim. |
| Range label size | 50–200 % | 100 % | Scales the range label under the bar (on top of the plate size). |
| Opacity out of range | 20–100 % | 70 % | How visible a plate stays beyond Auto Shot range. 100 % turns the fading off. |
| Bar text | Number and % / Number / % / None | Number and % | Which numbers the bar shows. |
| Number format | 12,345 / 12.3k | 12,345 | How the HP number is written: 12.3k, 1.5m. While the game hides health values, the client's own short format or a plain number is used. |
| Damage effect | Full / Simple (no sparks) / Off | Full | Full: flash, rim glow, silver part with a shine, shake on big hits, sparks while it drains. Simple: flash, rim glow and the silver part draining; no shine, shake or sparks (also not in the death drain). Off: the bar just drops. A saved "off" from the 1.2.0–1.5.3 checkbox becomes Off. |
| Death effect | on / off | on | Off: the plate just goes when the mob dies; no copy, no shards. |
| Debuffs above the plate (Blizzard's icons) | on / off | on | On: Blizzard's debuff frame (the UnitFrame's `AurasFrame`) ignores its parent's transparency and stays visible; the rest of Blizzard's plate stays invisible. Its own setting is put back when the plate goes. Off: hidden with the rest. |
| Cast bar under the plate (Blizzard's) | on / off | on | Blizzard's cast bar (CastBarsContainer) ignores its parent's transparency and is drawn above HunterPlates' plate; its own settings come back when the plate goes. Off: hidden with the rest. |
| Aggro (the mob targets you) | Side lines / "!" box / Off | Side lines | Side lines: 3 red lines on each side of the bar. "!" box: a red box next to the name (the name leaves 15 px for it). A saved "off" from the 1.7.0–1.8.0 checkbox becomes Off. |
| Class colors for enemy players | on / off | on | Enemy players' bars in their class color; a class the game hides stays red. Mobs are not affected. |
| Neutral yellow, tapped gray (off: all red) | on / off | off | Off: every bar is red. On: neutral mobs yellow, mobs tapped by someone else gray. |
| Minimap button | on / off | on | A round button with a bow icon on the minimap's edge (31 px, the usual tracking-border ring): click opens or closes the settings, drag moves it around the edge (bottom left at first; its angle is saved as `minimapAngle`; on a square minimap it goes out to the edge). Off hides it; `/hplates minimap` shows it again. |

If the saved file is missing or a value is broken, the default is used. More settings go in the same window: one row in the `OPTIONS` table at the top of `HunterPlates.lua`.

Other numbers are still edited at the top of `HunterPlates.lua` (then `/reload`): fade time, hold and drain times, shake threshold, spark rate.

## Not covered

- Exact yards (the API has none); the fade switches at the Auto Shot range edge.
- Friendly plates, the personal resource bar and threat colors are Blizzard's.
- Cast bars: Blizzard's own (see Cast bar); its look and position are Blizzard's. HunterPlates has none of its own: addons most likely can't read casts in combat on Forever, like debuffs (`/hplates probe` shows the target's cast answers).
- Debuff icons: Blizzard's own (see Debuffs); which debuffs, their look and their position are Blizzard's. They don't fade with the plate out of range. HunterPlates can't draw or filter debuffs itself: in combat Forever blocks addons from reading them (build 71139: `GetAuraDataByIndex(): Auras cannot be accessed when secret while tainted by 'HunterPlates'`), so excluding skills or showing only your own debuffs is not possible.

## Tested

- Up to 1.1.4: 302 offline tests against a fake WoW client under Lua 5.1 (that harness was lost in a temp-folder cleanup): hits, merged hits, heals, shake threshold, drain timing, range bands and fade, target rim, death seen in `UNIT_HEALTH`, in `UNIT_FLAGS`, at removal, through the target's GUID, through the target or pet's target without GUIDs, 0.15 s after removal and by the mid-fight guess, the guess's limits (3 plates at once, last hit 9 s ago, beyond 35 yd), the death copy pinned to Blizzard's base plate, moved to the saved position when off screen or away from it, placed with no readable or a hidden screen position, removed when Blizzard reuses its plate, a failed copy still putting the live frame away, a fake client that rejects moving frames tied to nameplates like Forever does (it reproduces the 1.0.4 error; 1.0.6 makes no such call), Blizzard's whole plate hidden (UnitFrame or every part), kept hidden against SetAlpha, Show, SetAlphaFromBoolean and changes behind its back, parts made later, restore of each part's own transparency, parts that ignore their parent's transparency, no Show/Hide on Blizzard's frames through a whole fight, the death copy as a separate frame, error isolation (an error in one copy, in a timer, in an event handler), the 4 s limit, frame reuse over 6 kills, the chat notes and their limit of 3, frame reuse, faction changes, `/hplates off`/`on`, the probe window and its target log, debug readout, both previews, hidden health, hidden range, missing APIs, non-hunters, Raptor Strike known and on a bar (its check says "in range" everywhere, as on Forever) never giving Melee, action-button range for the target with the action bars from the in-game probe, a working shot check being kept, the options window (slider limits and 5 % steps, live resize of plates on their Blizzard plate, new plates, death copy and preview at the same size, Reset, saved size after a reload, broken saved values), 30 targets at 30 yd out of combat with action buttons and with spell checks (fails on 1.1.0 with 18 of 30 wrong), a big mob whose Auto Shot dead zone reaches 12 yd: targeted at 11 yd for 5 s and 6 of them in a row (fail on 1.1.2, which showed Within / Beyond 28 yd after 0.3 s at 11 yd), a replay of the in-game probe session: 40 targets each from 40 yd to melee (every 3rd big, every 2nd in combat) with 5 other plates at fixed distances, every label right, with and without action bars. The fake client answers like build 70938: Raptor Strike always in range, the 10/28 yd checks readable in combat. On that fake client the installed 1.1.3 fails 40 of the 302 tests.
- 1.2.0: 59 offline tests in a new, smaller harness (`tests/` next to the addon folder, not shipped): defaults and broken saved values for all 6 settings, the range label (under the bar, 13-point white text, background in the band's color, the name keeping the whole bar width), range bands at 40/30/20/6/3 yd, opacity 70 % by default and live at 40 % and 100 %, Reset, label size live and on new plates and its 50 % limit, the color checkbox on and off, the damage effect on and off (flash, silver part, drain, HP text), the death effect on and off (copy or none, also at plate removal, no chat note), the probe's settings line, the preview with the death effect on and off, settings after a reload. Not covered offline: hidden (secret) health with the damage effect off, and how the window and label look in the real client.
- 1.3.0: 104 offline tests in that harness: the 1.2.0 ones plus range on the border by default (2 px, band colors, gray at 40 yd, the target rim outside it), Label and Border and label, the choice button text, `/hplates options` closing the open window, the close buttons of the options and probe windows, Bar text (number, %, none, both, also on new plates), Number format (123,456 / 123.5k / 1.5m / 12k / 999 / 1m), no kill notes or 'loaded' line in chat (but in the probe), the Options → AddOns entry and its button, a client without that API, the probe's debuff lines (plain and hidden fields, GetAuraDuration) and the in-combat debuff notes (at most every 2 s), broken saved choice values, the new settings after a reload. The fake client's close-button template does nothing by itself, like the real one did in game.
- 1.3.1: 110 offline tests: the 1.3.0 ones plus the game dimming its plate to 50 % (HunterPlates' plate stays at 100 % in range and 70 % out of range; 1.3.0 gives 50 % and 35 %), plates back in the pool, and the probe's transparency lines.
- 1.4.0: 127 offline tests: the 1.3.1 ones plus Blizzard's debuff frame visible by default while the rest of Blizzard's plate stays invisible, the checkbox off and on live, its own setting put back when the plate goes, a debuff frame that ignores its parent by itself (hidden with the setting off, shown with it on), 8 plates with hits and 4 kills leaving no debuff frame changed, the probe's debuff-frame line. On 1.3.1 the debuff frame is at 0 % in the same test. How the icons look and sit in the real game is not covered offline.
- 1.5.0: 137 offline tests: the 1.4.0 ones plus border thickness (default 2 px, 5 px live with the target rim outside it, new plates, the 1 px and 6 px limits, Reset, after a reload).
- 1.5.1: 139 offline tests: plus the name row and label positions at 2 px and 6 px borders (1.5.0 fails both).
- 1.5.2: 149 offline tests: plus the debuff frame drawn 12 levels above the plate, raised again when the game resets it, its own level back when the setting is off or the plate goes; Range only on my target (other plates black, the target keeps its color and label, the color moves with a new target, fading still on other plates, off again); no debuff reads in combat; the probe's debuff-frame geometry line.
- 1.5.3: 150 offline tests: the black-border checks now expect no border (label mode, other plates with Range only on my target, after a reload, plates back in the pool), plus the target rim's position with and without a border. 1.5.2 fails 7 of them.
- 1.6.0: 169 offline tests: plus Full (flash, shine, shake on a big hit, sparks while draining), Simple (flash, no shine, no shake, no sparks, still drains), Off, the old saved checkbox value becoming Off, a broken value becoming Full; class colors (mage, warrior, a hidden class red, mobs red, checkbox off and on, a neutral player keeps its class color, the death copy keeps it).
- 1.7.0: 188 offline tests: plus name size (10 pt default, 14 pt live with the skull, new plates, the 16 pt limit, Reset, the death copy), the aggro marker (a mob on you, on your pet, on nobody, turning to you and away within 0.1 s, a hidden yes and no answer, the name's room, the checkbox, the probe line, no marker on the death copy).
- 1.8.0: 205 offline tests: plus the name size on targeted and untargeted mobs (swapping with the target, both death copies), Blizzard's cast bar (visible by default, drawn above the plate and raised again, the checkbox off and on without touching the debuff icons and the other way round, both parts restored when the plate goes, the probe's cast bar lines).
- 1.9.0: 212 offline tests: the aggro tests for side lines (both sides, 3 lines fanning out, 1 px outside the rim and moving with the border, a mob on you, your pet or nobody, turning, hidden yes and no answers), the "!" box and Off, the name's room, the old saved checkbox becoming Off, no aggro on death copies.
- 1.9.1: 221 offline tests: plus plates whose `namePlateUnitToken` can't be read (build 71139): the probe finds the target's plate unit from the plate list and fills its plate checks and HunterPlates plate lines, `/hplates on` picks up both plates again, the field is still used when it is there.
- 1.10.0: 255 offline tests: plus both plate sizes (no target, your target, swapping, a plate appearing for your target, a new plate, the 200 % limit, Reset, the plate staying on its anchor, death copies of your target and of other mobs, the preview), both level sizes (swapping with the target, the skull, the name's room, the 16 pt limit), the cast bar size (default, 150 % without touching the debuff icons, set again when the game resets it, new plates, off and on, on top of the game's own scale and restored when the plate goes), saved values from 1.9.x carried over and 1.10.0 values kept, the two-column window, the probe's size settings, scales and target plate scale.
- 1.11.0: 267 offline tests: plus your target's name size (10 pt by default and after an update from 1.10.0, 14 pt on your target only with the level and the other mob unchanged, the name's width, swapping with the target, a plate appearing for your target, the 8 and 16 pt limits, Reset, the death copy, the probe line).
- 1.12.0: 302 offline tests: plus the cast bar size fix against a fake of the game's layout (two anchors along the plate's bottom that fix the width on screen): the game's layout untouched at 100 %, the cast bar itself above HunterPlates' plate, hung from its top edge with the game's width at 150 % and 50 %, hung again after the game lays the plate out (with and without the hook), the game's anchors, scale and level back when the setting is off and when the plate goes, the probe line; the minimap button (default spot, click open and close, tooltip, dragging along the edge, the saved spot after a reload, checkbox off, `/hplates minimap`, saved off at login, a broken saved spot, a square minimap, a client without a minimap, the probe line). The file compiles under Lua 5.1's limit of 200 local variables (1.11.0 had 2 to spare; the probe code is now in its own block).
- 1.12.1: 314 offline tests: plus raid marks (a marked mob's icon visible while the rest of the game's plate stays invisible, an unmarked mob's icon left to the game, left of the bar past the aggro lines on the game's plate frame, above HunterPlates' plate, placed again after the game lays the plate out, plate size 150 %, a thicker border, staying put when the mob dies, the game's anchor, level, size and transparency back when the plate goes, the probe lines).
- 1.13.0: 330 offline tests: plus cast bar length, width and text (the old size carried to all three, values saved by 1.13.0 kept, length 200 % with the frame art stretched and the name on left and right anchors, width 200 % keeping the length and the name's size on screen, text 150 % for the name and its target's name, set again after the game lays the plate out, all of it back when the setting is off and when the plate goes, a name on one anchor left in place, the probe line); the earlier cast bar tests run through all three sliders.
- In game, 1.0.0 (build 70862): the damage animation worked; the range pill showed only Melee and never faded; the death animation didn't show.
- In game, 1.0.1: the pill showed the 28 yd fallback (Within / Beyond 28 yd), too coarse; the death animation still didn't show.
- In game, 1.0.2: range works; the death animation still didn't show.
- In game, 1.0.3: deaths were seen (`UnitIsDead`), but the copy pinned to Blizzard's plate was not visible; Blizzard's own plate was visible next to HunterPlates' the whole time.
- In game, 1.0.4: the death copy appeared but stayed on screen, and plates were broken for the next mob.
- In game, 1.0.5: `Lua error in UNIT_FLAGS: Frame:SetMovable(): … Can't move restricted frames` at each kill; no death animation; stale bars left on Blizzard's plates.
- In game, 1.0.6: mostly working (no details reported).
- In game, 1.1.0: the target's range pill switched to Within / Beyond 28 yd after a while.
- In game, 1.1.1: the target's pill said Melee at every distance.
- In game, 1.1.2: the target's Melee was fixed, then its pill switched to Within / Beyond 28 yd again.
- In game, 1.1.2 probe (build 70938): Raptor Strike's checks "in range" everywhere; every other check right; Auto Shot "out of range" with the 10 yd check "no" and the 28 yd check "yes" as mobs charged in; the 10/28 yd checks answer in combat. All shot checks dropped by the 10–28 yd test.
- 1.1.3: not tested in game.
- 1.1.4: not reported back from the game.
- In game, 1.2.0: the options window's close button did not close it, and typing `/hplates options` again did not close it either.
- In game, 1.3.0: the bars were still faded: HunterPlates' plate inherited the game's dimming of its plate frame. No debuffs shown (not built yet; 1.3.0 only collects the data for them).
- In game, 1.3.0: no debuffs shown (1.3.0 drew none: Blizzard's debuff frame was invisible with the rest of its plate).
- 1.3.1: not tested in game.
- 1.4.0: not reported back from the game yet.
- In game, 1.4.0/1.5.0: the debuff icons were partly covered by the bar, and the bar covered the name partly.
- In game, 1.5.0 probe (build 71139, in combat): every debuff read failed with `Auras cannot be accessed when secret while tainted by 'HunterPlates'`.
- 1.5.1: not reported back yet.
- In game, 1.5.2: the black border on plates without a range color was not wanted.
- 1.5.3: not reported back yet.
- In game, 1.6.0 (friend): neutral mobs red (the neutral/tapped colors setting is off by default); names small unless the mob is targeted (the game likely draws the targeted plate bigger).
- 1.7.0: not reported back yet.
- 1.8.0: not reported back yet.
- In game, 1.9.0 probe (build 71139, out of combat): no Lua errors, 4 plates. The target plate's `namePlateUnitToken` wasn't readable, so the probe's plate checks showed "-" and it said there was no HunterPlates plate on the target (the probe's blind spot, fixed in 1.9.1). Blizzard's debuff frame was 142.5 x 53.2 at frame level 113 and the cast bar container 124.2 x 12.5 at level 2, both without anchor points.
- 1.9.1: not reported back yet.
- 1.10.0: not reported back yet.
- In game, 1.10.0/1.11.0: the cast bar size changed only the spell name's size, not the bar (fixed in 1.12.0).
- 1.11.0: not reported back otherwise.
- In game, 1.12.0 and before: raid marks on enemy plates were invisible.
- 1.12.0: not reported back otherwise.
- 1.12.1: not reported back yet.
- 1.13.0: **not yet tested in game**.

## Changes

- **1.13.0:** cast bar length, width (thickness) and text size instead of one cast bar size; debuffs and aggro moved to the right column.
- **1.12.1:** raid marks visible: Blizzard's raid target icon left of the bar; `/hplates probe` shows the raid icon and the target's mark.
- **1.12.0:** cast bar size grows or shrinks the whole cast bar (before: only its name, icon and border); the cast bar is drawn above HunterPlates' plate; minimap button (setting, `/hplates minimap`); `/hplates probe` shows the cast bar's own level and the minimap button.
- **1.11.0:** name size for your target (before: a fixed 10 pt).
- **1.10.0:** plate size and level size each for your target and for other mobs; cast bar size; the options window in two columns; `/hplates probe` shows the size settings, the scale of Blizzard's debuff frame and cast bar, and HunterPlates' target plate scale.
- **1.9.1:** `/hplates probe` and the scan for plates already on screen (login, reload, `/hplates on`) find a plate's unit without its `namePlateUnitToken` (asking nameplate1–40); the probe shows the target's plate unit and where it came from.
- **1.9.0:** aggro shown as red side lines by default (setting: Side lines, "!" box, Off).
- **1.8.0:** name size only for mobs you haven't targeted (your target keeps 10 pt); Blizzard's cast bar with its spell icon shown under the plate (setting); `/hplates probe` shows the cast bar's size and anchor and the target's cast answers.
- **1.7.0:** Name size setting (8–16 pt); aggro marker while the mob targets you (setting); `/hplates probe` shows whether the target targets you.
- **1.6.0:** Damage effect setting Full / Simple / Off (Simple: no sparks, shine or shake); class colors for enemy players (setting, on by default).
- **1.5.3:** no border where it was black (no range to show); the target rim moves in to the bar then.
- **1.5.2:** Blizzard's debuff icons are drawn above HunterPlates' plate (the bar covered them); setting "Range only on my target"; no debuff reads in combat any more (the game blocks them); `/hplates probe` shows the debuff frame's size and anchor.
- **1.5.1:** the name row and the range label move with the border thickness (a border of 3 px or more covered the name, which sat at a fixed 3 px).
- **1.5.0:** Border thickness setting (1–6 px, default 2).
- **1.4.0:** Blizzard's debuff icons show above the plate (setting, on by default); `/hplates probe` shows the debuff frame's state.
- **1.3.1:** HunterPlates' plates ignore the game's dimming of its plate frames; `/hplates probe` shows the game's plate transparency settings and the target plate's transparency.
- **1.3.0:** range shown as the bar's border color by default (setting: border, label or both); settings for bar text (number and %, number, %, none) and number format (12,345 or 12.3k); chat shows only Lua errors (kill notes and the login line are in `/hplates probe` only); an entry in the game's Options → AddOns; the close buttons close their windows and `/hplates options` toggles; `/hplates probe` shows the target's debuffs as the client gives them, and in combat they go to its notes (for the debuff feature); the target's range answers are no longer logged to the notes.
- **1.2.0:** settings for range label size, opacity out of range (default 70 %, was 35 %), damage effect on/off, death effect on/off, neutral/tapped colors (default off: all bars red); the range label is bigger, under the bar, white text on the band's color; the window has checkboxes.
- **1.1.4:** Raptor Strike removed from the range checks; every self-test and drop rule removed; the probe shows each check's answer only. Built from the in-game probe of build 70938.
- **1.1.3:** your target's own shot checks are never dropped; the other plates' shot checks are dropped only if they never gave a working answer, are checked against every plate shown first, and come back when they give one; mobs are counted, not checks per 0.1 s.
- **1.1.2:** your target's checks are tested again (melee "in range" beyond 28 yd, Auto Shot "out of range" at 10–28 yd), every 0.1 s, together with the plate checks for its unit; the 12-mob rule stays off for the target's own checks.
- **1.1.1:** your target's range checks are no longer self-tested, so they can't be dropped; the 12-mob rule runs only on the other plates.
- **1.1.0:** `/hplates options` window with a plate size slider (50–200 %); settings saved account-wide in `HunterPlatesDB`.
- **1.0.6:** no moving or freezing of frames (Forever forbids it for frames tied to nameplates); the death copy is pinned to Blizzard's base plate; a failed copy can no longer leave a stale bar; the copy is removed when Blizzard reuses its plate.
- **1.0.5:** Blizzard's plate hidden by transparency only (no Show/Hide, which broke Blizzard's plates in 1.0.4), checked every frame; the death animation runs on a separate copy frame, removed after 4 s at the latest; errors are caught per plate and shown in chat.
- **1.0.4:** Blizzard's whole plate is hidden and kept hidden (it stayed visible before); the death copy is frozen at Blizzard's plate position by the game; chat notes say where the copy is; the probe shows hidden Blizzard parts and plate positions.
- **1.0.3:** the death copy is pinned to Blizzard's plate frame instead of placed by a screen position read from the game; the mid-fight guess also counts kills in the Beyond 28 yd band; chat notes for the first 3 kills per session.

- **1.0.2:** the target's plate takes its range from the action buttons, then from spell checks against `target`; dead zone and out of range split by the 28 yd check; death through the target or pet's target without GUIDs and a mid-fight guess; the death copy is on UIParent; the probe notes log the target's raw range answers.

- **1.0.1:** range checks by spell ID and name, tested against the interact distances and dropped when wrong; Too close / Within 28 yd / Beyond 28 yd fallbacks; death seen through flags, the target's GUID and a 0.15 s recheck, and the death copy uses the last recorded position; `/hplates probe` opens a copyable window; `/hplates debug`.
- **1.0.0:** first version.
