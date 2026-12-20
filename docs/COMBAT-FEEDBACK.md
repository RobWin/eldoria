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
- Sounds: `SOUND_IDS = {}` hook (`enemyHit`, `selfHit`), skipped while empty.

## Tuning

All values are in the `CONFIG` table at the top of the client script: flash colours/duration, pool size,
per-target throttle, number colours/lifetime/rise, particle count/lifetime, vignette duration/alpha/edge/colour,
shake duration and min/max peak (studs), hitstop duration and minimum gap.

## Limits and open items

- Presentation is derived from health drops, so damage over time and non-melee damage also trigger it.
  Heals and MaxHealth changes do not.
- (a) Real R15 keyframe attack animations with a `KeyframeMarker` named `Hit` must be authored in Studio
  (Animation Editor or Moon Animator) and then hooked; nothing here replaces them.
- (b) Hit sounds need licensed asset ids; record them in the asset catalog and fill `SOUND_IDS`.
- (c) The enemy attack animation cue (FR-032 / QR-016, `docs/PRD.md` lines 48 and 92) stays uncovered:
  enemies are weld-only rigs (`src/shared/Eldoria/CreatureFactory.luau:46`). Seams are
  `src/shared/SurvivorCore/systems/Mobs.luau:179` and `:217` (vendor is not edited here).
- (d) No Studio playtest was done. Highlight, vignette gradients, hitstop and camera shake are unverified at
  runtime; only static checks and the pure-module tests have run.

## Alignment with melee animations (BB-045)

When a sword or axe swing animation is configured (`docs/MELEE-ANIMATION.md`), `CombatSwing` is sent
`hitDelay` seconds after the swing starts (at most about 0.15 s windup) instead of on the click. The server
therefore applies damage, and the health drop that drives the flash, numbers and hitstop here is observed
slightly after the click, near the animation's strike frame, so feedback lines up with the visible hit.
Hitstop pauses `Action` tracks, which includes the melee track. With no animation ids configured nothing
changes (immediate send). This alignment is unverified in Studio.
