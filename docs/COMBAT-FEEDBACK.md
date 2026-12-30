# Combat hit feedback (BB-041)

Client-only presentation in `src/client/EldoriaHitFeedback.client.luau` with pure maths in
`src/shared/Eldoria/HitFeedback.luau` (tests: `tests/shared/HitFeedbackCases.luau`,
`tests/shared/CombatFeedbackCases.luau`). It sends nothing and makes no damage decision; damage stays
server-authoritative (SurvivorCore Combat). Two server messages add the outcome of a hit, see
[Outcome of a hit](#outcome-of-a-hit-attacker-and-victim).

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
- Own damage: red edge vignette (ScreenGui, fades), a direction indicator toward the attacker and a short camera
  shake (`ScreenFx`); the render step is bound only while active, no persistent offsets.
- Hitstop: when `CombatResult` reports a melee hit that was neither blocked nor dodged, the local player's playing
  tracks with `AnimationPriority.Action` are set to speed 0 for about 0.06 s and then restored.
- Sounds: cues `hitEnemy`, `hitSelf`, `shieldBlock`, `swordBlock`, `shieldBreak`, the grunt of the damaged character
  (`SoundDefs.hurtCue`) and the own cry `heroHurt` through `SoundHub` ([AUDIO](AUDIO.md#cries-and-grunts)). All have ids
  in `SoundDefs`; how they sound is not judged here. The results of an own attack are heard up to 450 studs away, those of
  others as far as the cue reaches ([AUDIO](AUDIO.md#range-of-the-own-attacks)).

## Tuning

All values are in the `CONFIG` table at the top of the client script: flash colours/duration, pool size,
per-target throttle, number colours/lifetime/rise, particle count/lifetime, vignette duration/alpha/edge/colour,
direction indicator (count, duration, radius, size, colour), block and guard break texts (font, colours,
durations; their size, outline and rows are in `HitFeedback.CUE`), marks at the target of a shot (colours, duration,
distance), block kick, guard break pulse, shake duration and min/max peak
(studs), hitstop duration and minimum gap. The recoil length is `MeleePoseDriver.RECOIL_SECONDS`.

## Outcome of a hit (attacker and victim)

Applies to every melee, bow and spear hit, not only to the directional prototype. Lune evidence only; the look, the
sound mix and the timing over a real network are UNVERIFIED in Studio.

**Server.** `IncomingDamage.apply` answers the damage and an outcome: `hit`, `blocked`, `guardBreak` (blocked, and the
guard broke) or `dodged`. A block with damage above 0 is a partial one ([DIRECTIONAL-MELEE](DIRECTIONAL-MELEE.md)).
Combat keeps one order per accepted attack, without a yield: decide (`decideHit`), shot
broadcast, `CombatResult`, then the damage (`landHit`). Health and death are therefore never delayed by feedback.

| Message | To | Content |
|---|---|---|
| `CombatResult` (extended) | attacker | as before, plus `victim`, `outcome` and, for a player victim, `damage`; bow and spear also `speed` |
| `IncomingHit` (new, server to client only) | victim of a player's or mob's hit | `outcome`, `damage`, `from` (attacker position) |

`hit` stays true for a blocked or dodged hit. A mob victim has no `damage`: the client reads its health. A `ForceField`
makes both damages 0. `IncomingHit` is sent by `Combat.tellVictim`, called from the Port's `IncomingDamage` hook in its
own `pcall`; a dead victim gets none.

**Victim, never delayed.**

- Damage: vignette, number, flash, shake and `hitSelf` come from the health drop, as for every other damage.
  `IncomingHit` adds the indicator and the cry `heroHurt`, so nothing plays twice, and hunger or a lower maximum health
  has no cry. The indicator turns with the camera; at most four attackers.
- Block: a light camera kick and the large outlined text "Geblockt" ("Blocked" for other languages, `Loc`). Spark and
  sound are the shield feedback below.
- Guard break: the text "Deine Deckung ist gebrochen!" ("Your guard is broken!") in orange and a short pale colour pulse
  (`ScreenFx.pulse`, exempt from the limits for spells), not the red vignette of damage. Its one sound stays
  `shieldBreak` of the shield feedback. A dodge shows nothing.

**Attacker.**

- Hit on a player: flash, number, particles and `hitEnemy` from `CombatResult`. Hit on a mob: from the health drop.
- Block: sparks at the shield and `shieldBlock`, `swordBlock` or `shieldBreak`, and no hit effect. Both sides hear the
  same cue. `EldoriaGuardDir` of the victim, read when the message or counter arrives, tells the sword (set) from the
  shield: until the arrow lands the guard may be down again. The own procedural swing bounces back (`MeleeAnimator:recoil`), only after its `Hit` marker. Authored tracks,
  the default slash and the copy other players see have no recoil.
- Block text for melee: "Gegner blockt" ("Enemy blocked"), for a guard break "Deckung durchbrochen!" ("Guard broken!"), on a label of its own
  below the one for the own guard, so both can show at once. It also shows when the victim is not streamed in; sparks
  and sound need the character.
- Marks of an own arrow or spear (`HitFeedback.rangedMark`), a text in the world above the victim or, without one, where
  the path ends: "Daneben" ("Miss"), "Ausgewichen" ("Dodged") and "Geblockt" ("Blocked", also for a guard break). They
  replace "Gegner blockt" on the screen; "Deckung durchbrochen!" stays there, because it says something else. Up to
  40 studs from the camera as large as the block texts, beyond that smaller in proportion to the distance, but at least 28 px
  (`HitFeedback.markSize`), so a far target is not hidden. The size is set once, when the mark appears. Shown for 0.9 s when the shot arrives, up to 450 studs from the camera (longest shot 300 plus the
  farthest zoom 128). A hit without damage (ForceField) has no mark. Melee and spells never have one.
- Bow and spear: only these effects of the attacker wait until the visible shot arrives (`ShotPath.duration`: path and
  speed, at most 1.5 s), with the `arrowHit` of a bow shot. The next health drop of the announced mob within 0.5 s is
  taken for the own hit (`HitFeedback.Arrivals`), so another player's hit in that moment may be the one that waits.
  The own bow arrow is shown from the release on, before this message; the wait is shorter by that lead
  (`ShotLead.wait`, [RANGED-ANIMATION](RANGED-ANIMATION.md) section 16), for the hit effects and `arrowHit` alike.
- `EldoriaBlockSeq` and `EldoriaGuardBreakSeq` play the block effect for everybody. To show it once, a block of another
  player waits 0.1 s for a `CombatResult` that claims it (`HitFeedback.BlockClaims`). A claim that comes later than that
  leaves two effects.

**Block text size and rows** (`HitFeedback.cueLayout`, numbers in `HitFeedback.CUE`).

- The four texts and the near marks of a shot share one size: 60 px, or less when the longest text of the current language would not fit the screen
  width minus 16 px margin and 3 px outline per side. Both labels are as wide as that longest text plus its outline;
  `TextScaled` is off, so no text is shrunk on its own.
- The width is measured per event with `TextService:GetTextSize` at text size 100. It does not yield;
  `GetTextBoundsAsync` would. The tests use a fake width, so the real width of the font is UNVERIFIED in Studio.
- Row centres are at 62 % and 72 % of the screen height. The second row is at least text size + 8 px below the first,
  which takes effect below 680 px height at 60 px text.
- Both rows move up together as far as needed to end above the boss bar (`UiLayout.bottomStack`), whether one shows or
  not. The own row (outline included) does not move above 18 px below the screen centre. The rows never move down or
  shrink. The HUD counts inside the device safe area; the empty GUI `EldoriaSafeArea` measures it.
- Known limit: where the room is too small the rows stay at that limit and draw above the HUD (`DisplayOrder` 50). Cues
  may then briefly cover HUD elements on phones and small windows. The attack row also covers the boss bar at 1280x720
  and 1366x768 with mouse or gamepad. The own row is clear of the boss bar at 1280x720, both rows at 1600x900 and
  1920x1080 (computed, not seen in Studio).

A spear plays `arrowHit` where it lands for everybody (`EldoriaSpearThrow`), except when it was blocked or broke the guard:
`SpearShot` says so with `blocked` ([RANGED-ANIMATION](RANGED-ANIMATION.md) section 14).

Known gap: a dodged spear still plays `arrowHit`, a dodged arrow does not. `blocked` means only a block or a guard break,
and `SpearShot` does not tell a dodge.

## Knockback of enemies

A melee hit or a thrown spear pushes an enemy back a little; rules and numbers: [ENEMY-AI](ENEMY-AI.md#knockback). It is
movement on the server, no effect of this client: nothing here waits for it or announces it. Known gap: the push of a thrown
spear starts at once with the damage, while the visible spear and its effects need their flight time, so the enemy may
already move before the spear is seen to land. NOT RUN in Studio.

## Limits and open items

- A shot that stops at a player while friendly fire is off is a "Miss": the server reports no hit.
- Damage numbers are hidden beyond 150 studs, so an own hit from farther away has only the flash and its sounds.
- Reduced motion (`GuiService.ReducedMotionEnabled`, read per event): the guard-break screen pulse is skipped and its
  text stays. Known gap: the camera shakes (`EldoriaBlockKick`, the damage shake) still run under reduced motion.
- Presentation is derived from health drops, so damage over time and non-melee damage also trigger it.
  Heals and MaxHealth changes do not.
- (a) Real R15 attack animations do not exist yet. Pose data for the seven sword/axe/hammer swings is in
  `src/shared/Eldoria/MeleePoseData.luau`; at runtime the client plays it procedurally through
  `MeleePoseDriver` (ran in Studio, see `docs/MELEE-ANIMATION.md`), and the user may build and publish it in Studio (`docs/MELEE-ANIMATION.md`).
  The weapon trail is on from `TrailOn` (or `Hit`, fallback) to `TrailOff`/`End`/track stop; `Hit` sits at
  `hitDelay`. Nothing here replaces the animations; their look is unverified.
- (b) The hit sounds have catalogued Creator Store ids; whether they fit has not been judged ([AUDIO](AUDIO.md)).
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
continue across respawns.

Client (`EldoriaHitFeedback.client.luau`, decision in `HitFeedback.sequenceStep`): per character and per
attribute a baseline is kept (missing = 0, first read never plays, a lower value resets without effect). A
rise plays one effect at the shield (left forearm): a short spark plus the cue `shieldBlock` or `shieldBreak`.
A guard break uses another colour, a bigger burst and its own sound. Anchor and emitter are
removed by `Debris`; connections are dropped when the character leaves. No client input, no upload. The attacker sees
the block of his own hit from the `CombatResult` instead (see above).
The look and sound are UNVERIFIED in Studio. The Studio-only test kit now also grants one `WoodenShield`
(see `docs/RANGED-ANIMATION.md`, slice 3b).
