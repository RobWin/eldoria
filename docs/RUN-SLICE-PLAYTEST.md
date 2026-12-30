# Playtest plan: gated extraction-run test slice

Status: **prepared, NOT yet run.** Nothing in this document is evidence. It tells a human (or an agent with a Studio instance) how to produce evidence for the slice described in [EXPEDITION-DESIGN.md](EXPEDITION-DESIGN.md) section 5a (interim, non-durable, test place only). It does not close #1 or #3.

## Rules

- Scratch place only. Never the persisted `Eldoria` (now the hub place), `Zentrum`, `Reich-*` places, never a production universe, never publish. No player data.
- The shipped flag stays `ENABLED = false` in git. The setup tool turns it on in the scratch copy only.
- Watch the Rojo trap in [TEST-STRATEGY.md](TEST-STRATEGY.md): before measuring, compare the script sources in the scratch place with the commit under test. Another session's `rojo serve` can overwrite scripts with older code.

## Preparation

1. Copy the baseline: `copy Eldoria-original.rbxl builds\run-slice-scratch.rbxl` (never open or edit the original file; `builds/` is git-ignored). A place opened from a file has `PlaceId 0`, which the setup tool requires.
2. In the worktree of the commit under test run `rojo serve default.project.json`, open `builds\run-slice-scratch.rbxl` in Studio and connect the Rojo plugin. Rojo manages code only; the world and the Studio-authored remotes come from the baseline copy.
3. Compare `ReplicatedStorage.Eldoria.ExpeditionConfig`, `ServerScriptService` `RunController`, `ExpeditionWorld`, `ExpeditionStash` and the client `EldoriaExpedition` with the commit (sizes and a few lines).
4. In the Studio command bar, in Edit mode, run `tools/studio/run-slice-setup.luau`. It sets the flag on (scratch copy only) and creates `ExpeditionStart` (blue) and `ExpeditionExtract` (green) near the spawn.

The scratch place is a sandbox: in Studio every join also gets the bow test kit ([RANGED-ANIMATION.md](RANGED-ANIMATION.md) section 9), and a start is refused until it is dropped too.

## Checks, one client (Play)

Record screenshots and the exact output lines. Mark each as PASS, FAIL or NOT RUN.

| # | Step | Expected |
|---|------|----------|
| 1 | Join. Output shows no error from `ExpeditionWorld`, `RunController` or `EldoriaExpedition`. | No warning like "staying off" |
| 2 | Walk to the blue part, use "Start run" while holding Wood/Herb/HealingSalve. | Refused: "Drop everything except your starter kit", no run |
| 3 | Drop or use the extras, start again. | "Run started"; HUD chip at the right edge shows the exit arrow and distance, and the time left |
| 4 | Collect loot (chest or pickup). Start the extract prompt away from the green part. | "Move into the extraction zone" |
| 5 | Stand in the green zone, extract; leave the zone after 2 s. | "Extraction cancelled: you left the zone", loot unchanged |
| 6 | Extract again and stay 5 s. | "Extracted to the TEST stash", loot gone from the grid, starter tools still there, HUD gone |
| 7 | Start a second run, collect loot, die. | Ground bag as today, "Your run has ended", no second drop or stash entry |
| 8 | Start a run, press the prompt twice quickly. | Second press refused (cooldown or channelling), one extraction at most |
| 9 | Start a run and wait or fast-forward 60 minutes (temporarily lower `RUN_TIMEOUT_SECONDS` in the scratch copy only). | Character dies, same ground-bag path, run ends |
| 10 | Leave the game during a channel (Studio Stop). | No error; nothing persisted (saves are OFF) |

## Checks, two clients (Local Server, 2 players)

Needed for any claim about concurrency; a single client cannot close #3.

| # | Step | Expected |
|---|------|----------|
| 11 | Both players start runs at the same time. | Two independent runs, two run ids |
| 12 | Both extract in the zone at once. | Each stash holds only that player's loot; no item appears twice |
| 13 | Player A dies while B extracts. | A's death does not affect B |
| 14 | A disconnects during the channel. | B unaffected; A's run and stash entry are gone (this sandbox slice only; in a realm a disconnect counts like a death, ADR 0024) |

## What a result may and may not claim

- A pass means: the listed behaviour was observed once in this scratch place at this commit.
- It does not mean: durable, saved, exactly-once across servers or restarts, crash recovery (#12), or anything about the live game.
- Item loss paths that are known limits: the stash has no withdrawal (worn equipment goes into it at extraction, too) and is lost on leave, a fresh player must drop the join-default items before a start.

## Record

Commit under test, date, Studio build, which table rows were run, screenshots, output excerpts, deviations. Update the implementation-plan comments of #1 and #3 only with what was actually observed.

## Hub to Humans realm and back

Status: **prepared, NOT yet run.** Nothing of this has run in Studio. The expected results come from the code. All numbers are placeholders. The rules above apply, except that this test needs the two real cloud places below.

### Prerequisites

- Hub place `139294693100935` (the old hub `88476492267325` also resolves to "hub") and Humans realm place `75514499572181` (universe `10791440766`), both synced with Rojo from this branch. [DEVELOPMENT.md](DEVELOPMENT.md) asks for a `servePlaceIds` allowlist before live sync; `default.project.json` has none yet.
- Both saved to the cloud. A teleport loads the cloud version of the target place, not the open Studio file, so expect to need File > Publish to Roblox. Publishing is Robert's decision. Nothing in the repo publishes. [DEPLOYMENT.md](DEPLOYMENT.md) says never to publish unfinished changes to production, so decide first that these places are not live for players.
- The hub has `RealmGate` parts with a prompt. The Humans realm has `LootContainer`, `ExtractionPoint` (`Kind = "Free"`) and `SpawnZone` markers.
- Experience Settings > Security > "Allow Mesh / Image APIs". Without it, published places show the map terrain only through the Frame fallback (up to 128 x 128 cells merged into runs, height in 8 shades, 64 x 64 when a noisy map needs more than 4096 Frames); it is coarser than the image.
- Game Settings > Security > Studio access to API services: probably needed for the profile load and MemoryStore. With it, Studio can read the universe's real DataStores (saves are OFF). Use a test account.

### Bow test kit (Studio only)

In Studio a fresh join of the hub or a realm grants the bow test kit (Shortbow, HuntingCrossbow, WoodenShield, one `SpearHuman` for the spear throw with key `X`, one `ElderStaff` for the spell cast preview with `Q` and `T` ([CASTING-ANIMATION.md](CASTING-ANIMATION.md)), 40 of each ammunition; [RANGED-ANIMATION.md](RANGED-ANIMATION.md) section 9). In the Roblox client there is no kit and no working bow, so the fallback of step 1 cannot test the bow.

- The kit goes through the gate as carried gear. An arrival by teleport grants no second one: count one bow after steps 1 and 13.
- With the kit you always have something to extract. For the "nothing to extract yet" part of step 12, drop it first.
- "Abort run" loses the carried part of the kit, a death puts it into your bag; what you wear stays. Stop and play again for a new one.
- **Testing the spear throw in the Humans realm (Studio only, UNVERIFIED):** go through the Humans gate (step 1), or open the realm place directly if the Studio teleport does not work (kit is granted there too; caveats in "Only the realm place, opened directly" below). Press `B` to open the backpack, right-click the `SpearHuman` and choose "Equip", close the backpack (the cursor must be locked: `X` is ignored while it is free), draw the spear with `1` or `2` (the hotbar slot of the worn piece), aim at an enemy within about 60 studs and press `X`. Expected: the arm goes up beside the head, 0.2 s later it comes forward and the spear leaves the hand (the aim counts at that moment), then the empty hand swings down and returns to rest; the spear flies visibly on a short arc (plain prototype parts, also for other players nearby; damage and bag come at the throw, before it lands) and ends with a hit sound; it damages the target through the normal damage rules and lies as a bag on the ground; take it back from the bag (it lands in the backpack, equip and draw it again). The bag, and the spear in it, disappears after 120 s. A second throw within 1.5 s does nothing, a mouse click during the throw or in those 1.5 s shows no swing, and a spear that is only in the backpack (not equipped and drawn) cannot be thrown. A refused throw shows no message and flies nothing: the arm goes up, waits and returns (also for `X` right after a melee swing). Raising the shield, dodging, putting the spear away or freeing the cursor in the first 0.2 s stops the throw and the spear stays. Another player nearby sees the arm come forward when the spear flies, without the wind-up before it. In the Roblox client (not Studio) the throw does not exist.

### Steps

| # | Step | Expected |
|---|------|----------|
| 1 | **Decide this first.** Play in the hub in Studio, choose a race at a gate, go through the Humans gate. | You arrive in the Humans realm with the chosen race. If Studio refuses ("This Studio session cannot travel between places"), does not load the realm, or you arrive without the race, stop. Fallback: publish both places as private and run steps 2 to 14 in the Roblox client. |
| 2 | Join the hub again. | You are in the hub. No race window at the spawn, only near a gate. If it opens at the spawn, record the distance from the spawn to the gate. |
| 3 | Walk to a gate. | A ring lies around the nearest gate. At about 20 studs from the gate the race window opens, with the current race marked and "Keep <race>" if one is known. |
| 4 | Choose a race. | The window closes and you get that race. It stays closed while you are in the zone. |
| 5 | Leave the zone, enter again, choose another race. | The window opens again. The new race is applied and no parts of the old one remain. The starter kit is not granted twice. |
| 6 | Leave, enter again, press "Keep <race>". | The window closes, the race is unchanged. |
| 7 | Put on a shield and a piece of armor, then hold the gate prompt "Enter (solo)" for 1 s. Items may stay in the backpack. | You travel to an own Humans realm server; the backpack goes along, and the equipment is worn again in the realm (equipment panel, visible armor, the shield blocks). Without a race: "Choose your race in front of the gate first". |
| 8 | Arrive. Note the server output. | You stand on dry terrain at one of up to 20 starts, with the chosen race, and a run starts. No enemy within 60 studs. One line `[RealmLayout] N starts, N camps (N boss), N extraction points, N problems in N s`, plus one warning per problem. Record the line and all warnings. With guard markers a second line lists the guard camps; compare it with "Guarded sites of the Humans realm" below. |
| 9 | Look at the HUD and turn the camera. | Arrow and distance to the nearest extraction point, a thin light beam there with a ring of neon segments on the ground (radius 12 studs, following the terrain; ground hits more than 8 studs from the point height are ignored, so segments on very steep slopes stay flat), four wooden posts with cyan pennants and the label "Extraction", and the run time (60:00). The arrow updates every 0.5 s. The arrow shows the nearest exit by straight line, so water may be in between; then use another way or report the start. |
| 9a | Open the map with M, close it, open it with Tab. Note the server output line `[NavigationSurvey] ...` and any warning about an extraction point outside the map. | The cursor is free while the map is open. The terrain appears (parchment first if the survey is still running). Every extraction point of the run is a ring labelled "Exit" inside the map. |
| 9b | Left click on an exit that is not the nearest one, close the map, turn the camera. In Normal mode also look at the compass. | The compass shows the waypoint dot (Normal only) and distance; the HUD arrow, distance and ring marker now show that exit. No second beam when `EldoriaNavBeam` is on. |
| 9c | Open the map, right click (or "Clear waypoint"), close it. | The HUD goes back to the nearest exit. |
| 9d | Check for overlaps at the top of the screen while a notification shows: compass, notification, run panel; and the progress of "Abort run" / extraction. | Record what covers what. Notifications can cover the compass while shown; the run panel stays readable. |
| 10 | Walk to a camp (enemies appear within 350 studs). Find a boss camp. Fight. | Up to 4 enemies per camp. A boss has an outline and a health bar (Bandit Captain, Goblin Warlord or Grave Knight) and drops a weapon when killed. A killed enemy does not come back for 600 s. |
| 11 | Open a chest at a camp (hold 0.8 s). | A chest stands at the guarded containers. It refills after 180 s. At a camp without `GuardSite` it opens even while the enemies live; for guarded sites see step 11a. |
| 11a | At a shipwreck or burial mound with guards, try the chest before the fight, after killing some guards, and after killing all of them. Then go more than 500 studs away and come back within 10 minutes. Also open a chest at a well or hidden cellar. | "Die Wachen leben noch. Besiege sie zuerst!" until the last guard is dead (up to 1 s later), then the chest opens. On an early return it is still open (or empty until its refill). More than 600 s after the kills the guards are back when you come from outside 500 studs, and the chest is locked again. Wells and cellars open at once. |
| 12 | With at least one looted item, follow the arrow to an extraction point. Use "Extract" (hold 0.5 s) and stay within 12 studs for 5 s. | "Extracting: stay inside the zone". After 5 s "Extracted: your loot and gear come with you to the hub (not saved)". Leaving the zone cancels it. With nothing looted you get "Extraction cancelled: you have nothing to extract yet" after the 5 s; use "Abort run" to leave. |
| 12a | Keep the equipment on for the extraction of step 12. In another run extract with nothing but worn equipment. | The extraction is accepted. Back in the hub the same pieces are worn, none of them is also in the backpack or the chest. |
| 12b | Note the notice of a looted weapon ("Rare Dagger, damage 21, 78/102"). Right after "Extracted", open a chest, walk into a bag and take from it, and harvest. | Nothing is taken: the chest stays closed with its content, bags and nodes keep theirs. |
| 13 | Wait. | About 4 s later you travel back to the hub. You have your race. With a hideout (campfire or higher) you arrive directly at it, once; without one you stay at the plaza and read a notice that a campfire gives you a hideout. Not moved if you already walked away. The extracted loot is in your backpack ("Your items are in your backpack."), what does not fit is in the settlement chest with what it held before. A looted weapon is announced with the same rarity, damage and durability. |
| 13a | Store the loot and a surplus starter tool, if you have one, in the chest. Try to store your last one. | The surplus is accepted, the last one is not offered. |
| 14 | Go through the gate again. Collect something, press "Abort run" (key H), confirm, do not take damage. | A 10 s countdown. It cannot start within 10 s after damage, and damage cancels it. Then you return to the hub and arrive at your hideout when you have one; the run loot and everything carried beyond the starter kit are gone, the equipment you wore is worn again, the chest content is unchanged. |
| 15 | Start another run, wear something, collect something, die. | A ground bag drops where you fell and a message says so. You do NOT return to the hub: you respawn in the same realm at a start point, still wear your equipment, and a new run starts. No new bandages. |
| 15a | Go back to the bag (within 5 minutes only you can open it, after 10 it is gone), take everything and extract. | The items are back in your backpack and come home once; nothing exists twice, three bandages at most stay behind. |
| 15b | Die again and press `H` before the respawn; in another try press `H` during the new run. | Before the respawn: "Return to hub", at once. During the new run: "Abort run" with the 10 s countdown. Both times the worn equipment is worn again in the hub, the content of the bag is lost. Open: log the arrival origin against the SpawnLocation to confirm the engine spawn order. |
| 16 | **Second run with a looted weapon.** After 13, keep the weapon in the backpack and go through the gate again. | It is in your backpack in the realm, announced with the same rarity and damage. A run starts although you carry it. |
| 17 | Hit enemies with it, many times, then extract. | Its durability sinks by one per landed hit (seen in the notice on return); at 25 % "badly worn", at 0 "broken" and half damage. It is never destroyed. |
| 18 | Take a looted weapon into a run in the backpack, die and return to the hub without fetching the bag. | It is lost; the chest content from before the departure is unchanged. |
| 19 | Drop a weapon in the hub and take it again. Then go through the gate and find a new one of the same kind in a chest in the realm (the hub has no loot chests). | The retaken one has its old values; the new find has its own. |

### Guarded sites of the Humans realm

Expected at boot with the markers the realm-building session reported (counted in Studio Edit mode, not seen in a server log): 25 guard camps, and 39 containers in 26 sites. `Shipwreck_61_v1` has containers but no guard marker (no ground for enemies), so its loot is open and the `[RealmLayout]` line does not count it: the number of linked containers there is 39 minus those of `Shipwreck_61_v1`. The exact site names include their suffixes, for example `Shipwreck_53_v1` or `Burial mound_8_v1`; `GuardSite` must match them exactly. No guard camp may show `(0)`. The markers were not saved when this was written; save the place first. Warnings about other camps within 180 studs of a guard camp are information only: record them.

### Equipment and values

| # | Step | Expected |
|---|------|----------|
| E1 | Choose each race, open the inventory, wear nothing. | Shirt, shorts, bare lower legs and feet (the Orc shows its war kilt instead of shirt and shorts); hair and race features stay; no armor, boots, helmet, pauldrons, cloak or belt. The race preview looks the same. |
| E2 | Loot chests and humanoid enemies, then equip an armor piece, a shield, a ring and an amulet; take each off again. | It shows on the figure (ring and amulet barely) and disappears again; the hair returns after the helmet. |
| E3 | Select a weapon stack; press "Equip" (also right-click and double-click). | It is in the hand, also with a full hotbar; a two-handed weapon with a shield is refused. |
| E4 | Watch the footer while selecting and deselecting armor and weapons. | Attack and Defense change preview in green or red; no overlap at 1280x720. |

### Healing items

Health does not refill by itself in a realm or in the sandbox (the scratch place above); in the hub it still does. Key `G` uses the best fitting healing item: the largest that does not overheal, else the smallest one held. The hint "[G] Heal" stands right of the health bar and counts the cooldown down. To use a particular item, open the inventory grid (`E`) and right-click it, or select it and press "Use" (the same works for food and water).

| Item | Heals | Time | Recipe |
|---|---|---|---|
| Bandage | 25 % | 2 s | 1 Glowfern |
| Healing Salve | 50 % | 3 s | 3 Glowfern |
| Moon Salve | 100 % | 5 s | 2 Moonpetal, 1 Glowcap |

| # | Step | Expected |
|---|------|----------|
| H1 | Enter a realm without bandages. | Three bandages in the backpack once the first run of the visit has started (none again after a death), and a notice that names `G`. With two you get one, with three or more none. |
| H2 | Lose some health, wait 30 s without healing. | Health stays where it is. Stamina refills while you stand (14/s) and more slowly while you walk (6/s). |
| H3 | Press `G`, keep walking, hold Shift. | A bar with the item name and the time left; half walk speed, no sprint. After the time the health rises, one item is gone, "Used Bandage.". Sprint works again with Shift still held. |
| H4 | Press `G` again at once. | "You can heal again in N s." (10 s after a completed use). |
| H5 | Start a use and take a hit; attack; roll (`V`); raise the shield. One use each. | "Healing stopped: ..." with the reason, the item is still there, no cooldown. |
| H6 | Draw a bow, press `G` while drawing, then release the mouse button. | The draw ends without a shot and the use continues. |
| H7 | Press `G` at full health, and without any healing item. | "You are at full health." and "You carry no healing item." |
| H8 | Start a use shortly before the extraction completes. | The use stops, the item is not consumed. |
| H9 | Extract with only the starter kit and up to three bandages, then with five. | "you have nothing to extract yet"; with five, two reach the hub. The first three always stay behind, also when you brought them yourself. |
| H10 | With the starter kit and up to three bandages, open a ground bag. | "Take all" is enabled. |

### Only the realm place, opened directly

This works for everything except travel: start, camps, chests, HUD, extraction and the bow test kit. There is no way back; the message says the realm was not reached through the hub and the stash is kept. No race window exists in a realm, so you may have no race and no weapon tools. For fight tests, come through the hub.

### Known gaps

- The Humans map extents (8000 studs from the origin) are assumed; record the `[NavigationSurvey]` line so they can be corrected.
- Saves are off. Leaving the game or a server crash loses the chest content.
- The layout was tested against fake terrain only. Check that starts, camps and extraction points are reachable. To move them, run `tools/studio/realm-layout-bake.luau` in the realm place in Edit mode and move the markers in `workspace.RunLayout`. Never delete that whole folder: it also holds the hand-placed guard markers (attribute `GuardSite`).
- Record commit, date, Studio build, steps run, output lines and deviations, as in "Record" above.

## Enemies

Camps, patrols, characters and bosses have their own list of checks: [ENEMY-AI.md](ENEMY-AI.md#check-in-studio). **Not run.**
