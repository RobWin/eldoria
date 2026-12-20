# Melee animation (BB-045)

Client presentation for sword and axe swings, PC first (mouse click via `Tool.Activated`; no touch, gamepad
or Input Action System yet). SurvivorCore Combat stays the single damage authority and no remote is added.
Status: code exists, no authored animation exists; since the procedural default (below) sword and axe steps
play a code-driven pose instead of the default toolslash. The procedural pose is NOT yet verified in Studio.
Earlier Studio checks used placeholders only: first against a fake server, then in a scratch place against the
real SurvivorCore: first at commit 405e866 (with a patch), then a fresh re-run on the committed content
(6e2f5e3 = 31c2326, unpatched) on 2026-12-20 (see Studio verification and Integration scenario); those runs
covered the default toolslash path, not the procedural pose. The strict buffered-gap assertion was removed after
the re-run and that change is not re-run. The buffered gap margin (about 32 ms to the 0.6 s cooldown) is an open
risk with unknown cause.
Pose data for all five swings also exists as `MeleePoseData.luau` (first-guess numbers, validated by unit tests only,
tuned values pending); it is the basis for authored animations (user publishes) and for the procedural driver.

## Pieces

- `src/shared/Eldoria/MeleeCombo.luau`: pure combo state machine (tested in `tests/shared/MeleeComboCases.luau`).
- `src/shared/Eldoria/MeleeAnimations.luau`: per `weaponType` and combo step `{animationId, hitDelay, duration}`.
- `src/shared/Eldoria/MeleePoseData.luau`: the five R15 swings as pose data plus `validate` and a linear
  `sample` (tested in `tests/shared/MeleePoseDataCases.luau`). Pure, mapped with the other shared modules but
  not read by game code; the Studio builder reads it.
- `src/shared/Eldoria/TrailMarkers.luau`: pure trail marker state machine used by `MeleeAnimator`.
- `src/client/MeleeAnimator.luau`: plays the track, schedules the send, optional blade trail.
- `src/client/EldoriaCombat.client.luau`: the one `Tool.Activated` listener; unchanged behaviour when no id is set.
- `ItemData.weaponType` (`sword` or `axe`) selects the config; pickaxe, staff and others have none and keep `toolslash`.
- `src/shared/Eldoria/MeleeSwingPose.luau`: pure keyframe evaluation (smoothstep, degrees in, radians out).

## Procedural default swing

Every step in `MeleeAnimations` carries a `pose`: keyframes `{t, pitch, roll, yaw, waist}` in degrees
(pitch = RightShoulder X, roll = Z, yaw = Y, waist = Waist Y). With all `animationId`s empty the previous
default `toolslash` is no longer played for sword/axe (it had no windup and the tip moved backwards); instead
`MeleeAnimator` multiplies the offsets onto `joint.Transform` of `RightShoulder` and `Waist` every
`RunService.PreSimulation` (after the Animator; never C0/C1; skipped when the Humanoid is dead, has no
Animator or `Animator.EvaluationThrottled`). An authored `animationId` still wins over the pose for that step.
`hasAnimation` is true when any step has an id or a pose; a step with neither keeps hitDelay 0 and the toolslash.

Measured in Studio (R15, AnimationConstraint joints): RightShoulder +70 deg pitch raises the sword overhead,
-70 deg swings it down/forward; roll -60 deg moves the tip right (+3.5 studs), +60 left; Waist +40 deg yaw twists
left, -40 right. Prototype swords and the axe/other melee prototype use `Tool.Grip = CFrame.Angles(-50 deg, 0, 0)`
(blade about 45 deg up-forward); template weapons keep their authored grip.

Rules (tested): first and last keyframe all zero, last time == `duration` < 0.6 s, times strictly increasing,
`hitDelay <= 0.15` and inside the strike phase (windup keyframe time - 0.02 up to the next keyframe time). The
trail runs over the same strike phase. Sword steps: 0.50/0.50/0.55 s; axe steps 0.55 s.

Limits: client-only, other players do not see the procedural pose (replicate via an attribute later); the exact
feel and the tuned values are NOT yet verified in Studio.

## Authority: hitDelay, not the marker

`hitDelay` in `MeleeAnimations` is the single authority for WHEN `CombatSwing` is sent (swing start plus
`hitDelay`). KeyframeMarkers are only presentation signals for the weapon trail (`TrailMarkers.luau`):
`TrailOn` (start of the strike) switches it on, `Hit` (contact) also switches it on (idempotent; fallback for
older sequences that only have `Hit`/`End`), `TrailOff` (end of the follow-through), `End` (last keyframe) and
the track stopping switch it off. Marker timing never triggers a send. Keep `hitDelay` at or below about
0.15 s; the `Hit` marker sits exactly at `hitDelay` (enforced by `MeleePoseData.validate`) so look and send
agree.

## Cooldown rules

The server drops a swing silently when it arrives less than 0.6 s after the previous accepted one (no
`CombatResult`). `MeleeCombo` therefore gates on SEND time: a swing is sendable only when
`sendAt >= lastSendAt + 0.6 + 0.05`. A step with a shorter `hitDelay` than the previous one cannot undercut
this. A click up to 0.40 s early is buffered and fires when ready; further early clicks are ignored; unequip,
death or character removal cancels the buffer and a pending send. The combo advances only on accepted swings
and restarts after `resetAfter` (1.2 s) idle. A track longer than `min(duration, 0.6)` is sped up so it never
outlasts the cooldown (`MeleeCombo.playbackSpeed`; track length is used only once loaded, else `duration`).

## Authoring

- R15 rig, priority `Action`, not looped. Names: `sword_1..3`, `axe_1..2` (builder output).
- Markers: `TrailOn` at the start of the strike, `Hit` at contact (== `hitDelay`), `TrailOff` at the end of
  the follow-through, `End` at the last keyframe; each at a keyframe time.
- Length at most the step `duration` (0.5/0.5/0.55 sword, 0.55/0.55 axe) and below 0.6 s (server cooldown).
- Poses are authored as data in `src/shared/Eldoria/MeleePoseData.luau` (joint-local Motor6D.Transform
  relative to rest, Euler order YXZ, degrees and studs; conventions and tuning notes at the top of the file).
  Each swing: neutral ready pose at 0, wind-up 0.06-0.09 s (`TrailOn`), strike 0.04-0.06 s ending at `Hit`,
  overshoot hold about 0.05 s, settle (`TrailOff`), recovery to the neutral pose (`End`).

### From data to an uploaded animation (user step)

Runtime `RegisterKeyframeSequence` ids are temporary and Studio-only, so shipped code registers nothing. Ids
come only from the USER's upload under the game's account; agents upload nothing.

1. Open a disposable place built with `rojo build default.project.json` (or copy `MeleePoseData` and
   `MeleeAnimations` into `ReplicatedStorage.Eldoria`), add an R15 rig (Avatar > Rig Builder).
2. Run `tools/studio/melee-pose-builder.luau` (not shipped, not mapped): `build()` validates the data against
   `MeleeAnimations` and creates `ServerStorage.MeleePoseSequences` (`sword_1..3`, `axe_1..2`) with
   KeyframeMarker instances; `toAnimSaves(rig)` copies them into the rig's `AnimSaves`. Optional in a playtest:
   `preview(name, rig)` and `probe(name, rig, times)` (engine `Motor6D.Transform` vs the sampler, C0/C1 identity
   check). The `AnimSaves` route into the Animation Editor is expected, not yet observed.
3. In the Animation Editor open each sequence, check the markers, and publish it ("Publish to Roblox" / "Save to
   Roblox") under the game's owner account.
4. Verify after publish that `Hit`, `TrailOn`, `TrailOff` and `End` exist and the length matches (Animation
   Editor or the builder's `checkPublished(id)`).
5. Set `animationId` in `MeleeAnimations.luau` only after a loaded track reports `Length > 0` for that id in a
   playtest, ideally also on a second client (an unauthorized id plays nothing and is not detected).
- Register ids by editing `animationId` of the step in `MeleeAnimations.weapons` (read per swing).
  An empty id with a `pose` plays the procedural swing and keeps `hitDelay`; an empty id without a pose means default `toolslash`, `hitDelay` 0 and immediate send. A non-empty id keeps its `hitDelay`. If `LoadAnimation` throws, that swing falls back to the default slash but still uses the configured `hitDelay`. `LoadAnimation` does not throw for a bad or unauthorized id: the track then plays nothing, no slash is shown and the send is still delayed by `hitDelay` (not detected, known limitation).
- Every `CombatSwing` the client sends (also non-animated tools such as the pickaxe) is recorded in the shared gate, because the server cooldown is per player across all tools.
- Placeholders for a Studio session: `tools/studio/melee-animation-harness.luau` (not shipped, not mapped;
  its sequences have only `Hit`/`End`, which the trail still handles).
- Melee animation ids come from the user's own publish under the game's account (above), never from an agent
  upload; record id, creator and test evidence in [model inventory](MODEL-INVENTORY.md).

## Studio verification (2026-12-20)

Disposable place `eldoria-playtest.rbxl`, placeholder KeyframeSequences from the harness, and a fake server
that only logs swings and applies a 0.6 s per-player drop. No latency was simulated. Observed:

- Single swing: Action-priority track, `Hit` marker at about +0.22 s, `End` at about +0.50 s, Trail enabled
  only between them (as polled), send at about click + 0.15 s.
- 3-step combo and wrap back to step 1.
- A buffered click arrived 0.650 s after the previous one; none was dropped.
- Unequip cancels the pending send and the buffer.
- One respawn mid-swing: no errors and no leftover Trails.
- Empty ids keep the old `toolslash` and the immediate send.

The `bufferWindow` raise to 0.40 s was re-tested the same day in the same disposable place (placeholder animations, fake logging server, no latency): a second click 0.30 s after the first was buffered and reached the server 0.666 s after the first receipt with no drop; a click 0.10 s after was ignored (outside the window); six clicks at 0.1 s spacing produced exactly two receipts (one buffered swing, gap 0.649 s, about 1 ms under the nominal 0.65 s because of clock and timer jitter); a buffered click did not fire after unequip, tool destruction or death/respawn; empty ids kept the old toolslash path with an immediate send. The margin to the server's 0.6 s drop threshold is about 50 ms. That run used the fake server only; real SurvivorCore, axe, damage and latency were covered later by the integration scenario below (scratch-place runs at commit 405e866 and the re-run on the committed content).

Findings: `RegisterKeyframeSequence` works at runtime and returns bare 32-character hashes that
`LoadAnimation` accepts. The harness must be a LocalScript (a client `execute_luau` has its own module
cache). The placeholder send (`hitDelay` 0.12) preceded the `Hit` marker (0.2), so real animations need the
`Hit` marker near `hitDelay`.

## Not verified

The visual look of the trail, the `MeleePoseData` poses (first guess; the builder, `AnimSaves` import, publish,
marker survival after publish, `probe` and the C0/C1 identity assumption were never run in Studio), the
`TrailOn`/`TrailOff` path in a real track, real uploaded animations (none exist), imported Blender weapon models, real mouse
input, multi-client/PvP, packet loss, more than one latency profile, repeated runs per condition (only 1 + 3 runs in total), the WaitForChild fallback branch and the load-order race
itself (not exercised in the re-run), and the strict-assertion removal (not re-run). See Integration scenario results.

## Integration scenario (manual Studio tools)

Three manual tools in `tools/studio/` (not mapped in `default.project.json` or `tests.project.json`, not CI, not
shipped) run the melee controller against the REAL vendored SurvivorCore for `OldSword`, `IronSword` and
`StoneAxe`. They run only in a scratch place and only against a pinned commit.

Setup (executor, for example Studio MCP `execute_luau`):

1. `git archive <SHA>` into a fresh directory, `rojo build default.project.json --output <scratch>.rbxl`, open it
   in Studio. The place must have `PlaceId == 0` and `GameId == 0` (never published). Record the SHA.
2. EDIT mode, once: run `melee-integration-install.luau` after replacing `NONCE` with a random string. It aborts
   unless the IDs are 0, writes a nonce marker (`ServerStorage.MeleeIntegrationNonce`; a re-run must match),
   creates `ReplicatedStorage.Eldoria.Remotes` (Notify, SyncInventory, CraftRequest, UseItemRequest, SelectRace,
   WeatherChanged), empty `ServerStorage.EldoriaAssets.Bodies/Weapons/Creatures`, Terrain under the three slime
   spawns and the origin, and an anchored `SpawnLocation` floor.
3. The installer cannot read repo files, so it does not embed the scenario scripts (least error-prone choice).
   Create them as real instances by pasting each file's text into `Script.Source` with a long-bracket string such
   as `[==[ ... ]==]` (none of the files contains `]==]`): Script `MeleeIntegrationServer` in ServerScriptService
   from `melee-integration-server.luau`; LocalScripts `MeleeIntegrationClient` (from `melee-integration-client.luau`)
   and `MeleeHarness` (from `melee-animation-harness.luau`) in StarterPlayerScripts. The server and client scripts
   also error unless `PlaceId`/`GameId` are 0 and the nonce marker exists.
4. Start a playtest with one player and read the output. Lines carry the prefix `[IT]`, each check prints
   `PASS`/`FAIL`, the last line is `[IT] SUMMARY pass=N fail=M`. The server sets the attribute `Done` on
   `ReplicatedStorage.MeleeIntegration` when finished.

What it checks, per weapon, against the real SurvivorCore (observed in a few scratch-place runs, see results below): the game boots (`Server systems
online.`, no `server halted`); the starter kit comes from the real `SelectRace` path (`IronSword` through the
game's own `EldoriaPickupCollected` and `EldoriaEquipTool` bridges); raw `CombatSwing` probes at 0.2 s spacing show
the real silent cooldown drop (accepted swings at least 0.6 s apart, no `CombatResult` and no health change for
dropped ones); controller clicks through `tool:Activate()` (three clicks 0.8 s apart, two clicks 0.3 s apart with
the buffered click accepted and never dropped and a logged gap of about 0.65 s (INFO only, not asserted), six clicks 0.1 s apart) are never dropped
by the server; the mob loses exactly the weapon damage per accepted hit; the client sees `CombatResult` with source
`melee` and `hit = true`; the minimum server-side gap between accepted swings.

What it cannot prove: imported Blender models (the Weapons folder is empty, so tools are the procedural fallback),
real authored animations (placeholders only), real mouse input (`Tool:Activate()` is used), multi-client behaviour,
the look and feel of the trail, packet loss, or more than one latency profile.

The server script has a `LATENCY_MODE` flag (default `false`, the executor sets it `true` when
`settings().Network` delay is enabled). It only labels the SUMMARY (`mode=strict|latency`). The former strict
`buffered gap >= 0.64` assertion was REMOVED (after the re-run below): StoneAxe showed 0.632 s even without latency,
so the 0.64 threshold was not a stable invariant and the cause of the shrunken gap is unknown (not stated as
latency jitter). The buffered gap is now logged as an `INFO` line in both modes (value, nominal 0.65, server
cooldown 0.6). Never-dropped, min server gap >= 0.6 - 0.01 and accepted == `CombatResult` remain assertions. The
final line reads `[IT] SUMMARY pass=N fail=M mode=... minServerGap=...` (the `pass=N fail=M` prefix is unchanged).
In strict mode the expected total is one assertion per buffered scenario lower than in the runs below
(expected, not observed).

### Results (observed, commit 405e866, scratch place, one player)

Scratch place built from `git archive 405e866`, real vendored SurvivorCore, placeholder KeyframeSequences,
procedural fallback tools, PlaceId 0 plus nonce guard. The three SUMMARY lines verbatim (full logs were not kept):

```
[IT] SUMMARY pass=58 fail=49
[IT] SUMMARY pass=107 fail=0
[IT] SUMMARY pass=104 fail=3
```

- Run 1, unmodified game code, 58/49: every controller check failed. Client console:
  `MeleeAnimator is not a valid member of PlayerScripts - Script EldoriaCombat, Line 25`. Cause: the non-waiting
  `require(script.Parent.MeleeAnimator)` ran before the sibling ModuleScript existed (load-order race; seen once,
  not reproducible on demand). Fix in `src/client/EldoriaCombat.client.luau`: `WaitForChild("MeleeAnimator", 10)`,
  and if absent a one-time warning and the old path (default slash, immediate send). This fix was edited after the
  runs; the committed content was re-run unpatched on 2026-12-20 (see the re-run section), but the race itself and
  the WaitForChild fallback branch were not exercised.
- Run 1 also showed `P1 axe probes no CombatResult for dropped swings` with clientResults=4 vs accepted=3. Not
  reproduced in runs 2 and 3. UNEXPLAINED. One plausible but unproven reading: an accepted swing that missed
  (vendor `Combat.luau:217` sends `hit=false`) while the harness counts accepted swings by health drop.
- Run 2, require patched with `WaitForChild` in the scratch copy only, 107/0: raw probes (sword and axe, 12 swings
  at 0.2 s) gave 4 accepted and 8 silently dropped (no `CombatResult`, no health change), min server gap 0.633 s
  (sword) / 0.616 s (axe). Controller: 3 clicks 0.8 s apart accepted 3 (gaps 0.767-0.799 s); 2 clicks 0.3 s apart
  (buffered) accepted 2 (gap 0.650-0.666 s); 6 clicks 0.1 s apart accepted 2, none dropped (single buffer slot).
  Damage 22 (IronSword), 10 (OldSword), 8 (StoneAxe) matched. `CombatResult` source `melee` with `hit=true` equalled
  accepted swings; damage-number anchors equalled hits; longest hitstop about 0.05 s and no track left at speed 0.
- Run 3, `settings().Network` 100 ms minimum delay plus 40 ms jitter each way, ping about 255 ms, loss 0, 104/3:
  min server gap 0.616 s (P1 axe); controller min gap 0.633 s (buffered scenarios 0.633 / 0.634 / 0.634); zero
  drops, zero stray hits, `CombatResult` == accepted. The 3 FAILs were only the strict `buffered gap >= 0.64`
  assertion (since removed, now `INFO` in both modes). This is a SINGLE latency profile and one run: a controller min gap of
  0.633 s leaves only about 33 ms margin to the 0.6 s cooldown under +/-40 ms jitter, so it is NOT a robustness
  proof.

Finding (now fixed in `EldoriaServer.server.luau`: tip placed before parenting, weld parented; source-guard tested, not re-run in Studio): the `StoneAxe` fallback tool's `Blade` was never welded.
`src/server/EldoriaServer.server.luau:228-232` creates the `WeldConstraint` but never sets `weld.Parent`, so the
Blade ends about 209 studs from the Handle and the trail ends up on the Handle. Swords: Blade welded, distance 2.7,
trail ok.

Not covered: imported Blender models (Weapons folder empty, procedural fallback tools), real animations, real mouse
input (`tool:Activate()`), multi-client/PvP, packet loss, any second latency profile, repeated runs per condition,
more than one player. These runs were on 405e866; the committed content was re-run below.

### Re-run on the committed state (6e2f5e3 content = 31c2326)

Observed on 2026-12-20. Build method: `git archive` of 6e2f5e3, `rojo build` with an extra scratch rojo project
(`it.project.json`, NOT committed) that mapped byte-identical copies of the three `tools/studio` scripts instead of
the documented paste procedure. Game code unpatched (the diff of `src` and `tools` between 6e2f5e3 and 31c2326 is
empty).

```
A (no latency, strict):  [IT] SUMMARY pass=106 fail=1 mode=strict minServerGap=0.616
B (latency, see below):  [IT] SUMMARY pass=104 fail=0 mode=latency minServerGap=0.617
C (same profile again):  [IT] SUMMARY pass=104 fail=0 mode=latency minServerGap=0.600
```

- Run A: the single FAIL was the old strict check on the StoneAxe buffered gap, 0.632 < 0.64 (other buffered gaps
  0.651 IronSword, 0.666 OldSword). So the shrunken gap also appears WITHOUT latency; the cause is unknown.
- Runs B and C: 100 ms minimum delay, +/-40 ms jitter each way, loss 0, `LATENCY_MODE` flipped to `true` in the
  scratch server copy. In C the raw-probe sword gap was exactly 0.600 s (no margin on raw probes). Controller
  buffered gaps were 0.632-0.683 s across A-C, so the margin to the 0.6 s cooldown is about 32 ms: an open risk.
- No `MeleeAnimator not found` or `not a valid member` warning and no Luau error seen (console mixed client and
  server, not searched exhaustively). The WaitForChild fallback branch and the race itself were NOT exercised.
- The P1 axe `clientResults` vs accepted flake from run 1 was not reproduced in 3 runs and is still unexplained.
- StoneAxe Blade unwelded finding confirmed: 206.0 / 231.4 / 221.5 studs from the Handle; swords welded at 2.7.
- The removal of the strict buffered-gap assertion happened AFTER these runs and is itself not re-run. The strict
  mode expected total changes (one assertion fewer per buffered scenario): expected, not observed.

Limits unchanged: procedural fallback tools (no Blender models), placeholder KeyframeSequences, `tool:Activate()`
(no real mouse), one player, one latency profile, loss 0, raw logs not saved.
