# Combat hit feedback (BB-041)

Client-only presentation in `src/client/EldoriaHitFeedback.client.luau` with pure maths in
`src/shared/Eldoria/HitFeedback.luau` (tests: `tests/shared/HitFeedbackCases.luau`). It adds no remotes
and makes no damage decision; damage stays server-authoritative (SurvivorCore Combat).

## How it works

The client watches the Humanoids of models in `Workspace.Enemies` and of the local character. Because
Health and MaxHealth may replicate in either order, `HealthChanged` and the `MaxHealth` property signal only
mark the target dirty; both values are sampled on the next Heartbeat. `HealthTracker.sample` returns the
damage dealt: 0 on the first sample, when health did not drop, or when MaxHealth changed in the same step
(rebaseline, e.g. race apply lowers MaxHealth to 80). A drop to 0 (killing blow) counts. Each character gets
a fresh baseline on respawn. Effects are throttled per target with `CooldownGate`; its key is forgotten and
connections are disconnected when the model leaves the DataModel (enemies are destroyed 3 s after death).

## Effects

- Highlight flash: white on enemies, red on the local character. Pooled Highlights live in
  `Workspace.EldoriaHitFX` (outside enemy models) and use `Adornee`; the pool is capped (Roblox limit is 31).
- Floating damage number (BillboardGui, rises and fades, Debris), rounded integer, minimum 1.
- Small ParticleEmitter burst created in code (no external asset ids).
- Own damage: red edge vignette (ScreenGui, fades) and a short camera shake via
  `BindToRenderStep` after the Camera priority; bound only while active, no persistent offsets.
- Hitstop: when `CombatResult` reports `source == "melee"` and `hit == true`, the local player's playing
  tracks with `AnimationPriority.Action` are set to speed 0 for about 0.06 s and then restored.
- Sounds: cues `hitEnemy`, `hitSelf`, `shieldBlock` and `shieldBreak` through `SoundHub` ([AUDIO](AUDIO.md)), silent while they have no ids.

## Tuning

All values are in the `CONFIG` table at the top of the client script: flash colours/duration, pool size,
per-target throttle, number colours/lifetime/rise, particle count/lifetime, vignette duration/alpha/edge/colour,
shake duration and min/max peak (studs), hitstop duration and minimum gap.

## Limits and open items

- Presentation is derived from health drops, so damage over time and non-melee damage also trigger it.
  Heals and MaxHealth changes do not.
- (a) Real R15 attack animations do not exist yet. Pose data for the seven sword/axe/hammer swings is in
  `src/shared/Eldoria/MeleePoseData.luau`; at runtime the client plays it procedurally through
  `MeleePoseDriver` (ran in Studio, see `docs/MELEE-ANIMATION.md`), and the user may build and publish it in Studio (`docs/MELEE-ANIMATION.md`).
  The weapon trail is on from `TrailOn` (or `Hit`, fallback) to `TrailOff`/`End`/track stop; `Hit` sits at
  `hitDelay`. Nothing here replaces the animations; their look is unverified.
- (b) Hit sounds need licensed asset ids; see [AUDIO](AUDIO.md#adding-a-sound).
- (c) The enemy attack animation cue (FR-032 / QR-016, `docs/PRD.md` lines 48 and 92) is now partly covered
  (not yet verified in a Studio playtest): attacks have a server wind-up (`mob:windup`, `mob:whiff`), factory
  enemies get a `Body` part on a `Root` Motor6D with a client-side body cue, and the Goblin has a client-side
  part rig. Per-limb poses for the other enemies are still open. See `docs/CREATURE-DESIGN.md`. Factory
  enemies no longer fall apart on death (`BreakJointsOnDeath = false`): they stay rigid until the server
  destroys them after about 3 s.
- (d) Only the integration scenario ran in Studio (scratch place, commit 405e866 plus a re-run on the committed
  content 2026-12-20, placeholder animations; see below). The look of highlight, vignette gradients and camera
  shake is unverified at runtime; hitstop was only observed through track speeds (longest about 0.05 s, none left
  at 0).

## Alignment with melee animations (BB-045)

When a sword, axe or hammer swing animation is configured (`docs/MELEE-ANIMATION.md`), `CombatSwing` is sent
`hitDelay` seconds after the swing starts (at most about 0.15 s windup) instead of on the click. The server
therefore applies damage, and the health drop that drives the flash, numbers and hitstop here is observed
slightly after the click, near the animation's strike frame, so feedback lines up with the visible hit.
Hitstop pauses `Action` tracks, which includes an authored melee track. With no animation ids configured, sword
and axe steps run the procedural driver (client-written joint Transforms, `docs/MELEE-ANIMATION.md`): the send is
still delayed by `hitDelay`, but hitstop is a no-op for that swing (no Action track; left as is), and other
players see a locally re-simulated copy (Replication in that document). Weapons without any configuration keep the immediate send. Observed in the integration scenario at commit 405e866 (placeholder animations; the re-run on the committed content did not fail these checks, but its P3 lines were not logged separately):
damage-number anchors equalled the accepted hits. The look of the alignment was not judged.

## Integration scenario (manual Studio tools)

`tools/studio/melee-integration-*.luau` (manual, scratch place only, not CI, not shipped; setup in
[MELEE-ANIMATION.md](MELEE-ANIMATION.md#integration-scenario-manual-studio-tools)) also exercise this feedback
against the real SurvivorCore. Phase P3 checks, after real accepted hits, that the client `workspace.EldoriaHitFX`
folder receives a `HitFXAnchor` damage-number part per hit and that no `Action` animation track is left at speed 0
after the hitstop (the longest zero-speed stretch must stay below 0.3 s; the hitstop itself is 0.06 s).

It cannot prove the look of the flash, numbers, particles, vignette or camera shake, real animations, imported
Blender models, real mouse input, multi-client behaviour, packet loss or more than one latency profile.

Observed with commit 405e866 (one player, scratch place): run 2 (107/0) and run 3 (100 ms +/-40 ms latency, 104/3,
the 3 FAILs only the old strict buffered-gap check, since removed) both showed damage-number anchors equal to hits,
hitstop longest about 0.05 s and no track left at speed 0. A fresh re-run on the committed content (2026-12-20,
unpatched: 106/1 without latency, 104/0 twice with latency) did not fail the P3 checks (inferred from 104/0 and from run A's only FAIL being the buffered-gap check; the P3 lines were not logged separately). Details, the unexplained P1
anomaly and the limits are in
[MELEE-ANIMATION.md](MELEE-ANIMATION.md#results-observed-commit-405e866-scratch-place-one-player). The removal of
the strict buffered-gap assertion is not re-run.

## Shield block feedback

Server: `Movement.tryBlock` raises exactly one character attribute per blocked hit, after the Energy is
absorbed: `EldoriaBlockSeq` (+1, normal block) or `EldoriaGuardBreakSeq` (+1, the hit that breaks the guard;
the break raises only this one). Rear and side hits, hits during the 0.15 s raise time and dodged hits (i-frames)
are not blocked and raise neither. The counters live in the per-player movement state like `dodgeSeq`, so they
continue across respawns. The Port IncomingDamage hook, `resolveHit` and `Mobs.damage` are unchanged.

Client (`EldoriaHitFeedback.client.luau`, decision in `HitFeedback.sequenceStep`): per character and per
attribute a baseline is kept (missing = 0, first read never plays, a lower value resets without effect). A
rise plays one effect at the shield (left forearm): a short spark plus the cue `shieldBlock` or `shieldBreak`.
A guard break uses another colour, a bigger burst and its own sound. Anchor and emitter are
removed by `Debris`; connections are dropped when the character leaves. No remote, no client input, no upload.
The look and sound are UNVERIFIED in Studio. The Studio-only test kit now also grants one `WoodenShield`
(see `docs/RANGED-ANIMATION.md`, slice 3b).
