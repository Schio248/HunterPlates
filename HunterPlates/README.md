# HunterPlates 1.1.4

Enemy nameplates for hunters on **WoW: Forever 1.60.x** (`## Interface: 16001`). Pure Lua, no libraries. Settings are saved account-wide in `HunterPlatesDB`.

## What it does

| Part | Behaviour |
|---|---|
| Damage | The health bar drops at once. The lost part flashes white (0.08 s), fades to metallic silver (0.22 s), a shine sweeps across it, then after 0.35 s it drains down over 0.45 s with a bright edge and sparks. Quick hits merge into one silver part. Hits of 15% max health or more shake the bar for 0.18 s. |
| Death | The last silver part drains, the whole bar flashes white, 18 silver shards burst out and fall, the level turns into a skull, and the plate sinks 8 px and fades out over 0.6 s. |
| HP text | Current health on the left of the bar (`1,234`), percentage on the right (`82%`). |
| Range (hunters only) | A pill above the bar: **Melee** (blue), **Dead zone** (red), **Auto Shot range** (green), **Out of range** (gray). |
| Fade | Beyond Auto Shot range (35 yd) the plate fades to 35% over 0.3 s. |
| Target | White rim around the target's bar. |
| Colors | Hostile red, neutral yellow, tapped gray. |

HunterPlates hides everything Blizzard draws on an enemy plate (its whole UnitFrame, or every part of the plate if there is no UnitFrame), Blizzard's cast bar and debuff icons included. Hidden means fully transparent, including parts set to ignore their parent's transparency; if Blizzard changes a part's transparency, HunterPlates sets it back at once and checks again every frame. HunterPlates never calls Show or Hide on Blizzard's frames: that would run Blizzard's own scripts from addon code, which broke Blizzard's plates in 1.0.4. When the plate goes away, every part gets its original transparency back. Friendly plates are left to Blizzard.

## Install

Copy the `HunterPlates` folder (with `HunterPlates.toc` and `HunterPlates.lua`) to:

```
World of Warcraft\_forever_\Interface\AddOns\HunterPlates\
```

Tick HunterPlates in the AddOns list on the character screen. Enemy nameplates must be on (default key **V**).

## Commands

| Command | Does |
|---|---|
| `/hplates options` | Settings window (also `/hplates config`). Drag it by the title bar; Esc closes it. |
| `/hplates test` | Preview plate in the middle of the screen: 3 boars, one hit every 0.8 s, range bands cycling, fade and death. Run it again to stop. |
| `/hplates test hidden` | The same preview through the hidden-health code path (see below). |
| `/hplates probe` | Opens a window with what this client allows: APIs, every range check and its answer, the target's values, Blizzard plate parts and the last 40 notes (deaths, the target's raw range answers). The text is selected: **Ctrl+C** copies it. |
| `/hplates debug` | Shows the raw range answers under every plate: `melee / shot / 10yd / 28yd`, each yes, no or `-`. Run it again to hide them. |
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
- **Range hidden:** the pill shows only **Auto Shot range** / **Can't shoot** (through `SetAlphaFromBoolean`), and the plate does not fade.

`/hplates probe` in combat shows which case your client uses.

## How death is seen

The game removes a mob's plate the moment it dies, so HunterPlates plays the death on a copy on the normal UI layer below your windows. The copy is a separate frame: the living plate frame goes straight back to its pool, and a copy is always removed after 4 s at the latest, or at once if Blizzard reuses its plate for another mob.

Where the copy goes:

- Pinned to Blizzard's base plate frame, at the same spot as the living plate. Blizzard hides that frame when the mob dies, but it keeps its place, so the copy stays where the plate was.
- No frame tied to a nameplate is ever moved or frozen: on Forever that fails with `Can't move restricted frames` (what broke 1.0.4 and 1.0.5).
- Without a plate frame: the plate's last screen position (recorded every 0.1 s, when the game allows reading it).
- One frame later the copy is checked: if its position can be read and it is off screen or more than 40 px from the saved position, it moves to the saved position.

For the first 3 kills after each login or `/reload`, chat shows one line on what HunterPlates saw, e.g. `kill seen (UnitIsDead, plate still on screen): copy pinned to the plate's spot; plate position while alive readable; copy now at 812,455 of 1920x1080.` or `a mob hit 0.4 s ago lost its plate; counted as alive (…)`. `/hplates probe` lists all of them.

A plate counts as dead when any of these holds:

- `UnitIsDead` says so (on a health change, a flag change or the removal);
- the last visible health was 0;
- your target, your pet's target, focus, mouseover or soft target is the same mob (same GUID) and dead;
- the plate was your target (or your pet's target) and that target is now dead.

A plate removed with none of these waits 0.15 s and checks again. If there is still no sign, it counts as killed when its health changed in the last 8 s, its pill did not say Out of range, and fewer than 3 plates vanished in the same frame. Many plates vanish at once when enemy nameplates are switched off (the nameplate key, V in WoW's default key bindings) or a loading screen starts; those are not kills.

## Errors

Every event handler, timer and animation runs protected: a Lua error stops only the plate it happens on (a death copy is removed), and the first 3 errors per session are written to chat as `HunterPlates: Lua error in … (please send a screenshot): …`. WoW hides Lua errors by default, so this is the only place you see them. `/hplates probe` counts them and lists them in its notes.

## Settings

`/hplates options` opens the settings window. Each setting is a slider with a **Reset** button; changes apply at once and are saved account-wide in `HunterPlatesDB` (the game writes it at logout or `/reload`).

| Setting | Range | Default | Effect |
|---|---|---|---|
| Plate size | 50–200 %, 5 % steps (mouse wheel works too) | 100 % | Scales the whole HunterPlates plate: bar, HP number and %, name, level, range label. The death copy and `/hplates test` use the same size. At 100 % the bar is 150 × 16 px. |

If the saved file is missing or a value is broken, the default is used. More settings go in the same window: one row in the `OPTIONS` table at the top of `HunterPlates.lua`.

Other numbers are still edited at the top of `HunterPlates.lua` (then `/reload`): fade alpha (0.35), fade time, hold and drain times, shake threshold, spark rate.

## Not covered

- Exact yards (the API has none); the fade switches at the Auto Shot range edge.
- Friendly plates, the personal resource bar, raid icons and threat colors are Blizzard's.
- Cast bars and debuff icons on enemy plates: Blizzard's are hidden with the rest of its plate, and HunterPlates has none of its own.

## Tested

- 302 offline tests against a fake WoW client under Lua 5.1: hits, merged hits, heals, shake threshold, drain timing, range bands and fade, target rim, death seen in `UNIT_HEALTH`, in `UNIT_FLAGS`, at removal, through the target's GUID, through the target or pet's target without GUIDs, 0.15 s after removal and by the mid-fight guess, the guess's limits (3 plates at once, last hit 9 s ago, beyond 35 yd), the death copy pinned to Blizzard's base plate, moved to the saved position when off screen or away from it, placed with no readable or a hidden screen position, removed when Blizzard reuses its plate, a failed copy still putting the live frame away, a fake client that rejects moving frames tied to nameplates like Forever does (it reproduces the 1.0.4 error; 1.0.6 makes no such call), Blizzard's whole plate hidden (UnitFrame or every part), kept hidden against SetAlpha, Show, SetAlphaFromBoolean and changes behind its back, parts made later, restore of each part's own transparency, parts that ignore their parent's transparency, no Show/Hide on Blizzard's frames through a whole fight, the death copy as a separate frame, error isolation (an error in one copy, in a timer, in an event handler), the 4 s limit, frame reuse over 6 kills, the chat notes and their limit of 3, frame reuse, faction changes, `/hplates off`/`on`, the probe window and its target log, debug readout, both previews, hidden health, hidden range, missing APIs, non-hunters, Raptor Strike known and on a bar (its check says "in range" everywhere, as on Forever) never giving Melee, action-button range for the target with the action bars from the in-game probe, a working shot check being kept, the options window (slider limits and 5 % steps, live resize of plates on their Blizzard plate, new plates, death copy and preview at the same size, Reset, saved size after a reload, broken saved values), 30 targets at 30 yd out of combat with action buttons and with spell checks (fails on 1.1.0 with 18 of 30 wrong), a big mob whose Auto Shot dead zone reaches 12 yd: targeted at 11 yd for 5 s and 6 of them in a row (fail on 1.1.2, which showed Within / Beyond 28 yd after 0.3 s at 11 yd), a replay of the in-game probe session: 40 targets each from 40 yd to melee (every 3rd big, every 2nd in combat) with 5 other plates at fixed distances, every label right, with and without action bars. The fake client answers like build 70938: Raptor Strike always in range, the 10/28 yd checks readable in combat. On that fake client the installed 1.1.3 fails 40 of the 302 tests.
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
- 1.1.4: **not yet tested in game**.

## Changes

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
