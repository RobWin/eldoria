# Starter mission "Erster Erfolg" (issue #443, first slice)

## Flags

`src/shared/Eldoria/FirstSuccessConfig.luau`: `STUDIO_ENABLED = true`, `LIVE_ENABLED = false`. The mission runs only in a
realm place (`role == "realm"`); on a published server it creates nothing until `LIVE_ENABLED` is set by the owner.
With the mission off, `FirstSuccessWorld.start` returns an inert handle.

## Flow

1. A run starts (`ExpeditionWorld` calls `onRunStarted`, pcall wrapped). The start point is read and
   `FirstSuccessPlacement.plan` runs once. The chest, cart and guard circles are reserved on the encounter at once so
   other encounters avoid them; `close` releases them.
2. Without waiting for figures the cart and the chest are built 30 to 36 studs from the start (the chest locked through
   `CampGuards.hold`, bound to its owner and to a finished UserId via `LootContainerService.attach`). Only then a short wait
   for the bandit figures (the Robelior human kit in a dark brown outfit; at most `FIGURE_WAIT_SECONDS`); after it the closed check and the character check run again, and
   the bandit guard (sentry, the values of a normal bandit: 60 health, 12 damage) is made. Chest prompt texts come from `Loc` (`mission.first.chest_*`, German
   and English by the player's `LocaleId`); the reward item name and general popups are unchanged.
3. The guard is gone when it dies, is removed, or `FirstSuccessGuardWatch` finds it a husk (check once per second, per
   encounter, cancelled in `close`). A husk is a parented model without `HumanoidRootPart` or `Humanoid` (parts lost
   below `FallenPartsDestroyHeight`); it is destroyed. A guard with `Health <= 0` that is not yet marked `Dead` is left to
   `makeEnemy`'s Died handler (loot first, `Dead` last). The chest unlocks exactly once (`FirstSuccessRules.guardGone`).
4. Opening the chest gives the fixed reward (`LeatherCap`, no roll, no refill). The step attribute `EldoriaMissionStep`
   ("guard" | "chest" | "exit" | "exit_far") is what the client reads; after the loot it is "exit" when the Lantern
   Bridge stands, else "exit_far".
   Order in the looted path (after a successful grant, `onEmptied`): first `FirstSuccessRules.finishUser` marks the
   `UserId` finished whatever the encounter id (it writes only the finished set, no entry for a departed player; the
   chest's `allowed` refuses a finished UserId, so an abandoned encounter's chest cannot pay twice), then
   `rules.looted`, the way home (see "Lantern Bridge"), the lid and the removal timer, and LAST `equipArrived(player, "head", "LeatherCap")` inside a pcall,
   only while the encounter is open. It fills an empty slot only, never swaps a worn piece, and a refusal changes
   nothing. A refused grant never reaches `onEmptied`, so the mission stays repeatable.
5. Run end, death or leaving removes everything of the encounter and re-arms an unfinished mission.
   A finished mission is remembered by `UserId` for the server session; unfinished state is per player object.

## Lantern Bridge (the way home)

- Built after the loot from code-only parts in the encounter folder: a low deck with two arches, four lanterns, a name
  billboard, one ProximityPrompt and small lanterns beside the way from behind the chest. Everything goes with `close`
  (run end, death, leaving, shutdown).
- Place: `FirstSuccessPlacement.exit`, 80 to 120 studs from the start along the look of the Start marker (old
  placement: past the chest, away from the start), turned by at most 60 degrees. The ground is dry, open and nearly
  level, the box is clear, the `avoid()` circles are respected and its own circle is reserved. The terrain on the way has
  no cliff; a dry way is preferred, a way through water is taken only when there is no dry one. No spot: no bridge,
  step "exit_far", the normal extraction points stay the target.
- Extraction stays the one system of `ExpeditionWorld`/`RunController`. `bind` hands the mission the common request, the
  prompt calls it. The range check accepts the global points or `extractPoint(player)` of that player (`MissionPoint`,
  pcall; a throw means no point), so nobody else can extract there: the prompt ignores everyone but the owner, without a message. `ExpeditionExtractPoints` of the owner contains the
  point while the bridge stands, so the run display and the map lead there.
- `onRunEnded(player, outcome, lots)`: only for "extracted", after the loot in this run, and only when the granted lots
  contain the `LeatherCap`, the player attribute `EldoriaMissionResult` is set (cleared at the next run start). The cap
  is worn, but the lots contain it: `RunController` adds every worn piece to the granted loot.
- A sign near the start ("Bandit at the cart. Follow the lanterns home.") is built with the chest when there is room.
  Sign, label and prompt texts use the owner's `LocaleId`; other players see the same text.

## Mini tutorial (switchable)

Owner decision (2026-12-28): the first mission gets an optional mini tutorial with step hints, direction guidance and an
easier fight. This replaces the wording "no separate tutorial mode" and "no quest arrows" of issue #443. Off means every
aid is gone and the fight is clearly harder.

**Setting.** The server owns the player attribute `EldoriaTutorial` (`TutorialSetting.luau`, started by
`FirstSuccessWorld`, so it does not exist while the mission is off). It is true on join and is not saved. The client asks
through the RemoteEvent `ReplicatedStorage.Eldoria.SetTutorial` with exactly one boolean; anything else, a request that
changes nothing and a request within 0.3 s of the last accepted one are ignored.

**Difficulty.** The guard has the values of a normal bandit. `makeEnemy`'s model gets the attribute
`EldoriaQuestGuardOwner` (UserId). `FirstSuccessConfig.tutorialFactors` decides per player by that player's own setting, and
only against a quest guard:

| Tutorial | Damage from the guard | Damage to the guard |
|---|---|---|
| On | x0.5 (after armor) | x2 (after defence) |
| Off | unchanged | unchanged |

Damage from the guard: `Mobs.landHit` passes the mob model to `IncomingDamage.apply` (sixth argument), the port's single
hook multiplies the mitigated damage. The cost of a shield block still follows the raw damage. Damage to the guard: the
`factor` of the port's damage probe in `Adapter.resolveHit`; melee, bow and throw all arrive there through `Mobs.damage`
(there is no damage over time and no spell damage in the game yet).

**Target.** `FirstSuccessWorld.publishStep` sets `EldoriaMissionTarget` (Vector3) just before the step: the guard post, then
the bounding-box centre of the chest this player opens (`encounter.accessKey`: the `SampleChest` for the claimant of the
sample area, else the built chest). It is cleared after the loot and in `close()`.

**Hints.** `TutorialRules.decide` (pure, time passed in): walk, follow the arrow, attack (within 16 studs), heal (below half
health, only with a healing item that is held, off cooldown and not in use), hold at the chest, open the inventory (only
observed on the client; gives way after 30 s), Lantern Bridge, hold there, stay close. After 20 s in one step the hint turns
orange and the ground chevrons larger (x1.25) and brighter. Key names come from `GetStringForKeyCode`, so they follow the keyboard layout and the pad.
The keys of weapon (`hotbar1`, on a pad `hotbarNext` = R1), healing (`quickHeal`: G, D-Pad left) and inventory (`inventory`: B,
D-Pad down) are read from `InputMap` (`mapKey` in `EldoriaFirstSuccess`), not hard-coded. Not in `InputMap`: the attack (R2 or
left mouse button, `Tool.Activated`) and the prompts of the mission (keyboard E, the ProximityPrompt default; gamepad Y, set by `EldoriaInput`). The D-pad shortcuts do
nothing while a UI button is selected; the pad hints say so.

**Pointers.** `TutorialGuide.luau` draws three flat ">" chevrons on the ground (replacing the earlier small SurfaceGui arrow, which sat too close to the body, was seen through it because of AlwaysOnTop, was badly oriented and too small). Each chevron is two anchored Neon bars (about 3 studs long x 2.2 wide, bars 0.4 thick) meeting at a tip that points at the target, on a slightly larger dark underlay (12 Parts, created once per character, not AlwaysOnTop, no collision/query/touch, no shadow; only moved, recoloured and shown or hidden per frame; destroyed by `clear()`). Centres 6, 9 and 12 studs ahead of the root towards the target. Ground: one `RaycastParams` per character (Exclude character and guide folder, `RespectCanCollide`, water counts); per chevron a ray from head height (root + 1.5) down 12 studs, hits accepted only in a window around the feet (8 below, 3.5 above), on a miss one retry from 6 studs higher (down 20, 9 above, for uphill slopes), then flat at the estimated feet height, so the guide never vanishes while it says follow. Tilted to `hit.Normal`, lifted 0.5 more on Grass and LeafyGrass. The colour pulses outward (about 1.2 s cycle, by `Color`, never Transparency), steady with `GuiService.ReducedMotionEnabled`. A chevron whose tip plus 1 stud would pass the target is hidden; all are hidden within 16 studs of the guard / 10 of the chest, the same ground distance and constants as the hints (`TutorialRules.chevronShown`, `chevronBar`, `pulse`, `groundAccepted`). The design follows the onboarding techniques of the Roblox Creator docs (https://create.roblox.com/docs/production/game-design/onboarding-techniques); all concrete numbers are our own starting values, not from that source. Besides the chevrons the guide shows a Highlight (AlwaysOnTop) and, while the target is out of view, an
edge arrow with its name; only for the guard and the chest. The Lantern Bridge keeps the marker of `EldoriaExpedition`. The
guard is found by its owner attribute. The chest is the visible one within 6 studs of the target, the `SampleChest` before
the built one. Nothing streamed in: arrows use the position alone; a look every 0.25 s picks up the model later.

**Switch.** A button on the objective card (44 px high, reachable while off), and the key Y (Z on a German keyboard, the label
shows it), which is the `InputMap` action `tutorial` (Menus context, listener through `EldoriaInput.on`; the script creates no
`InputContext` or `InputBinding` of its own). The handler asks only while a mission step is set; the Menus context is off while
typing. There is no gamepad key (none is free; D-Pad up is the action `special`): on a gamepad the switch is the selectable card
button, the label reads "[View/Select, then A]". With the mouse the button needs the free cursor (hold Alt).

With the tutorial off the card shows the objective and its sub-line only; the sign, the lanterns and the extraction marker
belong to the mission and stay.

## Test

`tests/shared/TutorialCases.luau`: the pure rules, texts and card layout, `TutorialSetting` on fakes, and the real
`EldoriaFirstSuccess` and `TutorialGuide` on fake Instances (hints, target choice, stream-in, switch, respawn, cleanup). The
multipliers run through the real port in `PortMovementCases`.

`lune run tests/run.luau` (cases in `tests/shared/FirstSuccessCases.luau`: rules, placement with fake probes, the guard
watch with a fake scheduler and the real `FirstSuccessRules`, source pins). In Studio: run a realm place directly, start a
run, kill the bandit, open the chest.

## Client layout

The objective card (objective, then the sub-line or the tutorial hint for mouse, touch or gamepad by `PreferredInput`, and
the tutorial switch at the right end, `UiLayout.missionObjective`), the "Erfolg!" banner
(6 s after the loot) and the result card (20 s: "Extracted: Leather Cap", "Return to hub pending", the next goal) are
shown one at a time. `UiLayout.missionCard` gives the rows; below 260 px width the middle line is left out. They sit in the free band `UiLayout.RUN_PANEL_TOP` (52 px high, toasts start below it at
122). Text wraps and scales down inside its box (`TextScaled` with size constraints). On touch devices
`UiLayout.missionLayout` (pure, tested) keeps 206 px plus an 8 px gap clear at the right for the run chip, which uses
`DeviceSafeInsets` while this GUI uses the default insets; the client passes a zero right offset, which only reserves
more room than needed.

## Start sample area (Studio place only)

The mission can run inside a hand-built area that exists only in the place, not in the repository:
`workspace.VierReiche.StartSample` (a Model) with the marker parts `SampleSpot_Start`, `SampleSpot_Cart`,
`SampleSpot_Chest`, `SampleSpot_Bandit` and the static models `SampleCart` and `SampleChest` (open lid, visible sword,
no prompt). Names live in `FirstSuccessConfig` (`SAMPLE_*`).

Server (`FirstSuccessWorld`): the area is used only when `StartSample` (found by name, no class check), the Start,
Chest and Bandit markers and `SampleChest` all exist, `GroundProbe.terrainAt` finds terrain under the Start, Chest and
Bandit markers (`FirstSuccessConfig.sampleUsable`, checked before the character is held), the mission applies as before and no
other encounter holds the area (exactly one claimant; the claim is freed only after `close()` has unregistered the
access entry). Otherwise the old placement runs unchanged.

- The character is moved by the server: `RealmWorld.hold`, `stream` (in a `pcall`), `place` at the terrain height under
  the Start marker, then turned to the marker's look direction. Closed, character and finished-user are rechecked after
  every yield; `close()` releases the anchor only for the captured character and only while the mission still holds it.
- No own cart. The mission chest (Body, Lid, ProximityPrompt as before) is built in the encounter folder at the
  `SampleChest` position and facing, all parts `Transparency = 1`, `CanCollide = false`, `CanQuery = false`. The static
  `SampleChest` model is the key for `ContainerAccess.register` and `LootContainerService.attach` (`encounter.accessKey`,
  unregistered in `close()` and when looted), so its walls do not block the access ray. Static sample parts are never
  destroyed or changed. The guard stands at the Bandit marker. No RunStart tags; RealmEntry, RealmPlan and RealmLayout
  are untouched.

Client (`SampleMood`, used by `EldoriaFirstSuccess.client.luau`): while the local character is within 120 studs of the
`SampleSpot_Start` part of the area (leaves beyond 150; lazy lookup, cached once found, inactive while missing) and the
run has begun (`ExpeditionState` is set) and `EldoriaAtmosphere.client.luau` has captured its light base (local player
attribute `EldoriaAtmosphereReady`, set after `RegionAtmosphere.start`, cleared on destroy), a sunny late-morning look is written at the
last render priority (`BindToRenderStep`): ClockTime 11, latitude 35, Brightness 2.6, exposure 0.15, Ambient,
OutdoorAmbient, ColorShift_Top, Atmosphere Density/Haze/Color/Decay, moderate Clouds, plus an own
`ColorCorrectionEffect`. The values other owners write are tracked by comparing the property with the value read back
after the module's own last write (float32 safe); on leave the latest external value is restored, the step is unbound
and the grade destroyed. While active the sky applier shows "Morning" (attribute `EldoriaSampleMood`). The module
starts only after the run began and the atmosphere base exists, so RegionAtmosphere's night-lift base never captures
sample values.

## Unverified

The mini tutorial has not run in Studio: the look and readability of the ground chevrons in Studio (colour against grass and snow, size at running speed, pulse, lift on grass, behaviour on steep slopes and under canopies; the Lune tests measure real CFrames assigned to the Parts against a fake ground, not the engine's raycasts or rendering), look and readability of highlight, edge arrow and card, the Input Action
binding of the `tutorial` action (Y), the key names of real gamepads, whether the Select button really puts the selection on
the switch button (and A presses it) on a gamepad, replication of the target and
the owner attribute under streaming, and how the fight feels with both settings.

The Lantern Bridge, the lanterns, the sign, the result card and the hints have not run in Studio: where the bridge lands in
the sample area (pond and waterfall ahead), whether buildings or client-only trees block the way (only terrain is checked
there), the look, and the extraction with a real character are open.

Studio has not run the sample area, the server move or the sample mood: only the unit tests (`FirstSuccessCases`,
fake probes, a float32 fake for the mood) and source pins ran. The client layout (cut-off, phone chip clearance), the
real wearing of the cap, the look of the mood, the chest facing taken from the `SampleChest` pivot (+Z), and the real
`hold`/`stream`/`place` sequence on a real character are unverified until a Studio run. Not checked: the real
placement on terrain and trees (old path), guard AI and loot on a real `makeEnemy` guard, the husk case after a real
fall, chest and prompt behaviour, the client banner, rejoin with two real `Player` objects, several players starting at
once, persistence (saves are off).
