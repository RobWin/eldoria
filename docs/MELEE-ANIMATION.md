# Melee animation (BB-045)

> Ranged weapons (bow, crossbow) are not covered here: see [RANGED-ANIMATION.md](RANGED-ANIMATION.md) (bow pose data, grips and prototype parts exist since slice 3c, played by `src/client/EldoriaBow.client.luau` since slice 3d on the same joint writer, layer order 100; `EldoriaCombat` ignores ranged Tools; nothing was run in Studio). The keyframe sampling and easing is shared: `src/shared/Eldoria/PoseSample.luau`.

Client presentation for sword, axe, hammer, spear and dagger swings, PC first (mouse click via `Tool.Activated`; no touch, gamepad
or Input Action System yet). SurvivorCore Combat stays the single damage authority and no remote is added.
Status: code exists, no authored animation exists. Sword, axe, hammer, spear and dagger steps run ONE procedural driver at runtime
(no upload needed): `MeleePoseDriver` samples the R15 pose data in `MeleePoseData.luau` and `MeleeAnimator`
writes the joint Transforms. The procedural driver ran in Studio on 2026-12-20/21 (see Studio round on the merged build below); the look is still only checked in single-instant stills.
Earlier Studio checks used placeholders only: first against a fake server, then in a scratch place against the
real SurvivorCore: first at commit 405e866 (with a patch), then a fresh re-run on the committed content
(6e2f5e3 = 31c2326, unpatched) on 2026-12-20 (see Studio verification and Integration scenario); those runs
covered the placeholder-track path, not the procedural driver. The strict buffered-gap assertion was removed after
the re-run and that change is not re-run. The buffered gap margin (about 32 ms to the 0.6 s cooldown) is an open
risk with unknown cause. It was measured with 0.6 s weapons only; per-weapon cooldowns keep the same nominal 50 ms on
top of each weapon's own cooldown (Lune, all 52 rows), so it should be no smaller for them: UNVERIFIED in Studio.

Merge provenance: ideas from the other session's branch `feat/melee-swing-pose` (the -50 deg prototype
`Tool.Grip`, the StoneAxe Blade weld fix and the procedural runtime swing idea) were merged into this branch; that
branch itself is untouched. Option A: its two-joint `MeleeSwingPose` curve and the `pose` keyframes in
`MeleeAnimations` were deleted; the driver samples `MeleePoseData` instead. Its getConfig/hasAnimation rules and the
grip/weld source guards moved to `tests/shared/MeleeDriverCases.luau`.

Magic staff (cast gesture): ElderStaff has `weaponType "staff"` with a generic cast pose, tuned offline only (not Studio-verified); status and open decisions in [CASTING-ANIMATION.md](CASTING-ANIMATION.md).

## Pieces

- `src/shared/Eldoria/MeleeCombo.luau`: pure combo state machine (tested in `tests/shared/MeleeComboCases.luau`).
- `src/shared/Eldoria/MeleeAnimations.luau`: per `weaponType` and combo step
  `{animationId, hitDelay, duration, procedural}`; no require (loaded standalone in tests).
- `src/shared/Eldoria/MeleePoseData.luau`: the thirteen R15 swings (sword 3, axe 2, hammer 2, spear 3, dagger 3) as pose data plus `validate` and a linear
  `sample` (tested in `tests/shared/MeleePoseDataCases.luau`). Read by the driver at runtime and by the Studio builder.
- `src/shared/Eldoria/MeleePoseDriver.luau`: pure sampler `evaluate(weaponType, stepIndex, elapsed)`,
  `weight(elapsed, duration, fadeIn, fadeOut)`, `stepDuration`, `markers`, `ease` (tested in
  `tests/shared/MeleeDriverCases.luau`). The type `swordDirectional` plays the four clips of `DirectionalPoseData.luau`
  instead ([DIRECTIONAL-MELEE](DIRECTIONAL-MELEE.md#client), tested in `tests/shared/DirectionalPoseCases.luau`). Every lookup takes the variant of the clip last: `"shield"`, or nil
  for the normal one (see Overhead strike with a shield).
- `src/shared/Eldoria/TrailMarkers.luau`: pure trail marker state machine used by `MeleeAnimator`.
- `src/shared/Eldoria/WeaponGrips.luau`: prototype held-weapon grip numbers per `weaponType`, read by the server's
  `makeToolInstance` (tested in `tests/shared/WeaponGripCases.luau`; see Held-weapon grip below).
- `src/client/MeleeAnimator.luau`: plays the authored track or the procedural swing, schedules the send, blade trail.
- `src/client/CharacterJointWriter.luau`: the one per-character joint writer; the procedural swing is a layer on it
  (see Character joint writer below; tested in `tests/shared/CharacterJointWriterCases.luau`).
- `src/client/EldoriaCombat.client.luau`: the one `Tool.Activated` listener; takes the character's shared writer
  (`CharacterJointWriter.forCharacter`) and injects it into `MeleeAnimator.new` (otherwise unchanged).
- `ItemData.weaponType` (`sword`, `axe`, `hammer`, `dagger`, `spear` or `staff`) selects the config; the pickaxe and others have none and keep `toolslash`.
  `MeleeAnimations`, `MeleePoseData` and `WeaponGrips` also define `hammer`, `spear` and `dagger`, and 52 placeholder items (swords and axes included; items with `twoHanded` play the variants `axe2h`, `hammer2h`, `spear2h`, `sword2h`, see Two-handed variants) now carry them (`WeaponDefs`, docs/WEAPON-ITEMS.md; prototype builds until a mesh id exists; see Warhammer, Spear and Dagger below).

## Procedural driver (runtime default)

Order per step: an authored `animationId` wins (track path unchanged); else a step with `procedural = true` runs
the driver; else the default `toolslash`. `procedural = true` is set exactly for the steps that have
`MeleePoseData` (tested both ways). `hasAnimation` is true when any step has an id or is procedural; `getConfig`
keeps `hitDelay` for both and gives hitDelay 0 to a step with neither.

Sampling: per part only the keyframes that key it are used; the segment easing is the one of the keyframe leaving
it. Each key is composed as `CFrame.new(x, y, z) * CFrame.fromEulerAnglesYXZ(rad(rx), rad(ry), rad(rz))` and the
client uses `keyFrom:Lerp(keyTo, alpha)` (rotation slerp, as the engine does between Poses); the rx..z numbers that
`evaluate` returns are the per-component interpolation with the same alpha (equal at keyframe times, an
approximation in between). Easing: only `Linear` and `CubicV2` (CubicV2 approximated by the TweenService cubic
curves In/Out/InOut, not measured between keyframes); `Elastic`, `Bounce`, `Constant` and legacy `Cubic` are
unsupported and rejected by `validate`. Outside the keyframe range the first/last (neutral) pose is held.

Writing (every `RunService.PreSimulation`, after the Animator): per joint the module keeps `lastWritten` and
`baseline`. If `joint.Transform == lastWritten`, the Animator did not rewrite the joint and the cached baseline is
reused; otherwise `baseline = joint.Transform`. Then `joint.Transform = baseline:Lerp(target, weight)` (never
C0/C1, never multiplied deltas). `weight` fades 0 -> 1 over 0.05 s and 1 -> 0 over 0.08 s after the last keyframe.
`LowerTorso` (and legs, none keyed now) is skipped while `Humanoid.MoveDirection.Magnitude > 0` so the walk cycle
is not frozen. Nothing is written while `Animator.EvaluationThrottled`. On end, cancel, death, unequip, character
removal or a new swing the cached baseline is written once, then writing stops. The trail follows the driver's
marker times (`TrailOn`, `Hit` idempotent, `TrailOff`, `End`) by a per-frame clock check and is off on cleanup.
`hitDelay` stays the single send authority. `MeleeAnimator.setClock(fn)` lets a Studio harness step the pose clock
(default `os.clock`; combo send timing keeps `os.clock`).

Since PR2a of #68 the writing above is done by `CharacterJointWriter` (see Character joint writer below); the values written are
unchanged (differential test).

Fallback: joints are resolved per swing via a part -> joint map (RightShoulder, RightElbow, RightWrist, Waist, Root,
Neck, LeftShoulder, LeftElbow, LeftWrist, optional hips/knees/ankles); `AnimationConstraint` (current R15
players) and `Motor6D` are both accepted. If a keyed arm/torso joint is missing (non-R15, the Orc/Troll body
trial), the procedural swing does not run: with no authored id `swing()` returns false and the caller keeps the
default slash with an immediate send, as when no animation exists. It never errors.

Replication (fact): joint Transforms written by the client are not replicated; only published animations are. So
that other players see the procedural swing, the server counts every accepted swing in the character attribute
`EldoriaSwingSeq` (+1 in vendor `Combat.onMeleeSwing` right after the cooldown is set; wraps from 2^30 to 1; refused
swings never change it; no new remote), and each client re-simulates the swing locally on the other characters:
`src/client/EldoriaSwingObserver.client.luau` with the pure rules in `src/shared/Eldoria/SwingObserver.luau`, played by
`MeleeAnimator:playRemote` (no send, no default slash, no path log).

- First sight: a missing counter counts as 0, so the first swing plays; an existing counter is only remembered, so a
  late joiner replays nothing. The own character is skipped.
- The weapon type comes from the held Tool as in `EldoriaCombat`. Ranged weapons, tools without procedural steps and
  steps with an authored animation (its track replicates by itself) play nothing.
- The pose starts after the owner's `hitDelay` plus network latency, because the server counts the swing when
  `CombatSwing` arrives. It is therefore still winding up when the damage lands.
- The combo step is not sent. Each client counts it from the changes it sees (reset after `resetAfter`), so it can
  differ from the owner's after swings the server dropped, after changes merged into one, for a late joiner in the
  middle of a combo, or at the edge of `resetAfter`.
- Beyond 150 studs from the camera the step advances but nothing plays.
- A new swing replaces a running one. Tool gone, shield up, action lock, death and removal end it. Leg and root keys
  are skipped by root velocity (above 2 studs/s), not `MoveDirection`.
- Evidence: `tests/shared/SwingObserverCases.luau` (Lune, fakes). NOT verified in Studio: replication latency of the
  attribute, the joint writer on remote characters, Animator throttling of remote characters, the look.
- Staff: ElderStaff (`weaponType "staff"`, which has a config in `MeleeAnimations.weapons`) goes through the "weapon type as in EldoriaCombat" loop in `SwingObserverCases` (compared with `MeleeAnimations.typeFor`; no ElderStaff-specific assertion), so observers replicate the staff cast; not Studio-verified.

Hitstop (`EldoriaHitFeedback`) pauses `Action` tracks only,
so it is a no-op for procedural swings (left as is). A blocked procedural swing bounces back
instead ([COMBAT-FEEDBACK](COMBAT-FEEDBACK.md#outcome-of-a-hit-attacker-and-victim)).

## Held-weapon grip (prototype tools)

> The sword_1/2/3 key values, contact elevations, clearances and Studio runs in this section belong to the OLD sword keys
> (POSE_REV 1). They were replaced, see [Sword cuts](#sword-cuts-pose_rev-2). The old keys stay as frozen literals in
> `tests/shared/WeaponGripCases.luau`, because the offline model is calibrated against their Studio numbers. The grip, the edge
> axis contract and the axe text are current.

Grip rule: `Handle = RightHand * Rx(-90) * Grip^-1`, so the blade tilt from the hand's vertical is `Grip pitch + 90
deg`. How it was measured: the R15 hand and grip parts were reproduced in a scratch Studio place and the rule was
read off there, then checked in one full-path verification run on the real tool path; the scratch-run records are
not committed. The former -50 deg grip tilted the blade about 39-40 deg forward, which the owner's playtest called
unnatural, and the StoneAxe butt clipped belly/thigh.

- Data: `src/shared/Eldoria/WeaponGrips.luau` (pure, numbers only, no CFrame): per `ItemData.weaponType`
  `gripPitchDeg`, `gripPosX/Y/Z`. `sword`, `axe`, `hammer` and `dagger` = -70 deg, no offset (blade about 19-20 deg forward of
  vertical); the dagger has `gripPosZ = 0` (short blade; the code-mesh path ignores posZ); the axe and the hammer have `gripPosZ = 0.55` (1.0 -> 0 -> 0.55, see Axe below; hammer: Warhammer below); the spear (presentation only) has -20 deg and `gripPosZ = 2` (Spear below). `get()` returns a copy; any other
  value (nil, unknown, non-string) returns `LEGACY` = -50 deg, no offset, i.e. exactly the old grip, without error.
- Use: `makeToolInstance` in `src/server/EldoriaServer.server.luau` composes
  `CFrame.new(gripPosX, gripPosY, gripPosZ) * CFrame.Angles(rad(gripPitchDeg), 0, 0)` in the two prototype branches
  only: the prototype sword branch, and the generic prototype branch gated by `weaponType ~= nil` (the pickaxe
  still gets no Grip; the staff has its own type grip). The type grip has no roll; a per-item override (`WeaponGrips.byItem`, read by `WeaponGrips.getForItem`) may add `gripRollDeg`, composed as `CFrame.new(pos) * CFrame.Angles(0, 0, roll) * CFrame.Angles(pitch, 0, 0)` so the roll does not swing the blade (only entry: `AxeOrcCleaver`, roll 180, because its model edge is on +Y). The code-mesh branch takes its position from the mesh entry (`gripPosZ`, optional `gripPosY`), not from `WeaponGrips`. `MeleeAnimations.itemAnimationType` (empty) + `typeFor` aliases an item to another animation set. Hammer, spear, dagger, sword and axe items now exist in `WeaponDefs` (46 placeholder items) and use prototype builds until a mesh id is entered; none of this is verified in Studio. `MeleePoseDriver` does not require it.
- Hold contract of the Approved-template branch (`VisualAssets.GetWeapon`, unchanged): the template's own
  `Tool.Grip` is kept as authored and `WeaponGrips` is NOT applied (one exception, next bullet). An imported weapon must therefore bring a Grip
  that puts its blade along the Handle's -Z with the same tilt rule (pitch + 90 from the hand's vertical) and the
  butt clear of the body, otherwise the compensated swing keys below point it elsewhere.
- Exception for the existing sword templates (`WeaponGrips.uprightTemplateTurn`): only for `OldSword` and `IronSword`,
  and only when the authored Grip rotation is Rx(+90) (within about 1 deg), the player Tool gets
  `Grip = CFrame.new(authoredPosition) * Ry(-90) * Rx(sword pitch + 90)`, so a blade along Handle +Y is held like the
  prototype's, flats facing +-X and Handle +X forward. The Tool carries `BladeAlongHandleY` and `MeleeAnimator` lays
  the trail along that axis. Enemy weapons keep the authored Grip. The templates' mesh axes are inferred from the
  authored Grip and size and are NOT yet verified in Studio.
- Edge axis contract: the edge axis is the Handle axis perpendicular to both the blade axis (-Z) and the flat
  normal. Prototype sword: Handle Y (blade 0.12 X x 0.3 Y x 3.4 Z, guard 0.25 X x 1.6 Y x 0.3 Z; before this change
  the edge was Handle X). Handle -Y is the edge that faces forward at idle. Blender imports (blade along -Z, flats
  facing +-X) put the edge on +-Y after the grip (roll 0, or 180 for the cleaver): UNVERIFIED in Studio.
- Pose compensation (offline, exact): going -50 -> -70 rotates the held blade by Rx(-20) inside the hand frame, so
  every non-neutral `RightHand` key in `MeleePoseData` was rewritten as `newKey = oldKey * Rx(-20 deg)` (joint-local
  Pose.CFrame, Euler YXZ, right-multiplied so `newKey * Rx(-90) * Rx(70) = oldKey * Rx(-90) * Rx(50)`) and stored
  re-decomposed to YXZ numbers (2 decimals, < 0.005 deg error). No runtime transform, no new pose fields. One manual
  retune: the `axe_1` wind-up would have bent the wrist about 96 deg, so its elbow went 50 -> 30 deg and the hand to
  `Rx(20) * oldKey * Rx(-20)` (same blade direction, wrist about 76 deg as before). The neutral first/last keys stay
  zero, so the ready hold now carries the blade 20 deg more upright.
- Edge twist rule: `newKey = key * Rx(-20) * Rz(s * 90) * Rx(+20)` on the non-neutral hand keys of a step. The
  Handle frame is `key * Rx(-20)`, so the twist is a pure roll about the blade axis: blade direction and tip path are
  unchanged (`slerp(A Q, B Q) = slerp(A, B) Q` between twisted keys) and the new forward edge -Y lies on `s *` the old
  Handle X. Sign rule: s makes that edge lead the tip velocity at contact, computed in the offline model below as
  `sign(dot(old Handle X, tip velocity))` (central difference +-1/240 s around Hit): sword_1 -0.96 -> s = -1,
  sword_2 +0.89 -> s = +1. sword_1 (s = -1, keys kf2-kf5: (-54.06, -8.67, 21.17) -> (-54.92, -57.86,
  -24.4); (-65.86, -2.5, 25.57) -> (-59.77, -65.16, -3.94); (-47.59, -22.37, 32.86) -> (-45.14, -63.26, -23.37);
  (-59.55, -1.73, 15.22) -> (-60.8, -59.87, -19.72)). The twist lands mostly in ry (forearm-axis roll); the wrist
  bend (hand long axis vs forearm) stays 50-63 deg, no Euler flip. sword_3 is not twisted: its -Y edge already leads
  (model 16.6 deg on the old keys, Studio 13.2 at 625d086; retuned keys: model 9.0 deg, Studio 3.9 at f0a91c9).
- sword_2 twist (s = +1, all four hand keys; Studio at f0a91c9: edge 18.3 deg, roll 41.8 deg/frame): (-69.86, -9.97, 9.36) ->
  (-73.21, 89.17, -0.37); (-68, 0, 0) -> (-69.9, 84.52, 5.83); (-71.85, -5.49, 9.92) -> (-72.95, 100.7, -7.18);
  (-63, 0, 0) -> (-68.86, 71.49, 19.75). The first segment (neutral -> wind-up, 0.06 s) changed from CubicV2 Out
  to Linear; times, markers, hitDelay 0.10 and every other part are unchanged. Why it works: the untwisted swing
  already rolled the handle about -109 deg in the wind-up and +88 deg in the strike; the +90 twist cancels the
  wind-up roll (3-6 deg/frame) and leaves the strike roll as before. Offline model: per-Euler-field pop guard
  (`MeleeDriverCases`) 58.2 -> 27.5 (limit 60; with CubicV2 Out kept: 74.3); handle roll per frame 43.8 over the
  whole step (limit 45; recovery settle -> neutral 29.4); total 59.9; forward edge (-Y) vs tip velocity at contact
  71.7 -> 20.1 deg (limit 25). The new keys match the frozen pre-twist edge baseline within 0.005 deg and the blade
  direction drifts <= 0.005 deg (no baseline regenerated). Rejected: twisting the neutral keys (breaks the
  neutral-end validation), a longer wind-up (wind-up + strike already equal hitDelay 0.10), partial wind-up twists
  with CubicV2 (guard or roll limit fails, theta 30: roll 69.1). Using the +Y back edge (s = -1 with the wind-up
  untouched) also passes the model (roll 43.7, the +Y edge about 18 deg from the tip velocity) but breaks the "-Y leads"
  contract; kept as fallback only. Studio at f0a91c9 showed: edge-vs-velocity 18.3 (<= 25), handle roll 41.8 (<= 45) deg/frame over
  the whole step including recovery, contact elevation 6.3, sword_1 unchanged (27.8).
- Wrist spin: the neutral keys are untwisted, so sword_1 rolls the blade about 90 deg during neutral -> wind-up
  (0.07 s) and back during settle -> neutral (sword_2 now too in the recovery): visible wrist spin likely, Studio
  verification pending.
- Handle roll per frame (offline, `WeaponGripCases`): frames at k/60 s from the swing start, the procedural pose
  blended over the neutral hold with the driver fade-in (`below:Lerp(target, t / 0.05)`), roll = twist about the
  blade axis (Handle Z) of the frame-to-frame Handle rotation, total = the whole frame-to-frame angle. Calibrated
  against Studio at f6ef170: sword_1 model 28.4 (Studio 27.8, reported for its wind-up; the model peak is at t 0.10,
  just after the wind-up key), sword_2 model 43.8 (Studio 42.4, measured on the untwisted keys: the test runs on
  frozen pre-twist sword_2 data), tolerance 2 deg; totals 51.2 / 59.9 deg. The sampling phase alone moves the
  model by up to 7 deg (sword_1 28.4-35.1, sword_2 43.8-47.5). Limit checked on the current twisted sword_2:
  <= 45 deg/frame over the whole step and separately over the recovery (29.4).
- Axe (prototype, `weaponType == "axe"` only; the pickaxe keeps the 1x1x4 + 0.6x0.6x2 build): handle 1x1x4 ->
  0.35 x 0.35 x 2.8 (4c555f7 -> f6ef170) -> 0.35 x 0.35 x 1.7 (this slice), head ("Blade") 0.45 x 0.45 x 1.0 at
  z -1.9 -> -1.35, `gripPosZ` 1.0 -> 0 -> 0.55. The right hand still has the head tip 2.4 studs in front of it, but
  the handle now ends 0.3 behind it (was 1.4), because Studio measured the butt touching the body. Consequence: the
  left hand, about 1.1 behind the right hand along the axis in Studio, is now beyond the butt (see "One-handed
  axe" below).
- Studio findings measured at f6ef170, before this slice (one run): axe_1 head tip above the terrain surface at
  contact / overshoot / settle 0.17 / 0.19 / 0.02 (target >= 0.3); butt to LowerTorso / UpperTorso / right thigh:
  axe_1 contact 0.03 / 0.14 / 0.07, overshoot 0.05 / 0.15 / 0.04, settle 0.05 / 0.15 / 0.08; axe_2 contact 0.23 /
  0.14 / 0.41, overshoot inside the UpperTorso (0), settle 0.39 / 0.14 / 0.57; idle 0.94 / 0.92 / 0.90. Left hand
  0.5-0.8 off the handle axis, about 1.1 along it. sword_3 tip 0.66 below the terrain at contact; overshoot blade
  clips the right thigh at t = 0.21. Handle roll per frame: see above.
- Model recalibration (only `GROUND_Y` fitted, -2.76 -> -2.57, mean of the four ground numbers): residuals axe_1
  head +0.02 / -0.01 / +0.02, sword_3 tip -0.03. Butt residuals (model minus Studio, butt-end centre box distance
  minus the handle half width, not fitted): axe_1 contact +0.24 / +0.11 / +0.21, overshoot +0.20 / +0.11 / +0.21,
  settle +0.21 / +0.11 / +0.21; axe_2 contact +0.41 / +0.10 / +0.32, overshoot UpperTorso -0.02, settle +0.35 /
  +0.12 / +0.28; idle -0.14 / -0.11 / -0.08. The model is optimistic in the swing and pessimistic at idle
  (approximate block-rig sizes, not the game avatar). E = largest residual rounded up = 0.42 studs.
- Axe retune against targets with margin E (head >= 0.72 above the ground, handle from grip to butt >= 0.62 from
  LowerTorso, UpperTorso and both thighs, every sample from the wind-up key to settle, axe_1 and axe_2): constants
  first (above), then `axe_1` hand rx for head height only: contact -42.9 -> -27.9, overshoot -36.92 -> -21.92,
  settle -38.91 -> -19.91 (blade 15 / 15 / 19 deg higher; the contact chop is now about 13 deg below horizontal
  instead of 28). Frozen blade vectors axe_1[3], [4], [5] replaced (reasons in `WeaponGripCases`); axe_2[4] not
  needed (the constants alone clear the butt). Model result: axe_1 head 0.77 / 0.79 / 0.78 (min 0.77 on the path),
  handle >= 0.69 from the body; axe_2 head >= 2.6, handle >= 0.77. Studio at 625d086: see "Studio verification at
  625d086" below.
- One-handed axe (owner decision): the left hand cannot reach the shortened handle (Studio at f6ef170/625d086:
  0.5-0.89 off the handle axis, past the butt), the offline model has no calibrated left-arm chain and there is no
  runtime IK. So `axe_1` and `axe_2` replace their Left* keys with the sword balance keys, copied as literals
  (`axe_1` <- `sword_3`, `axe_2` <- `sword_1`, values at the time of copy). Before -> after, LeftUpperArm /
  LeftLowerArm per wind-up, contact, overshoot, settle: axe_1 (65, -90, 30) / 50, (60, -70, 20) / 20, (60, -60,
  30) / rest, (65, -60, 30) / rest -> (80, 15, 0) / 40, (60, 20, 0) / 20, (45, 20, 0) / 20, (45, 15, 0) / 25;
  axe_2 (95, -90, 30) / 10, (50, -80, 10) / 60, (35, -80, 10) / 90, (55, -70, 20) / 60 -> (40, 30, 0) / 40, (20,
  0, -35) / 20, (15, 0, -40) / 25, (15, 0, -30) / 25 (rx, ry, rz). Test: no axe key has LeftUpperArm.ry <= -30
  (the old keys fail it) and both steps still key LeftUpperArm on every non-neutral keyframe. The left arm:
  Studio at f0a91c9: the left arm never comes nearer than about 2.4 to the `axe_2` or `axe_1` head, its hand stays 0.12 from the LowerTorso at the closest; the forearm and upper arm overlap the torso boxes (box approximation).
- sword_3 retune (owner decision: contact elevation target -35 -> about -15). Cause: with the hand 1.83 above the
  ground at contact and a 4.4 reach, -35 cannot be reached without the blade entering the terrain. Studio facts of
  the OLD keys (measured at f6ef170): tip 0.66 below the terrain at contact, overshoot blade clipping the right thigh
  at t = 0.21. kf3 / kf4 / kf5 (contact / overshoot / settle): RightUpperArm rx 75 / 55 / 60 -> 80 / 75 / 75 plus
  rz 0 -> 20 (abducted), RightHand rx -69.86 / -34.91 / -46.9 -> -57.2 / -29.91 / -41.9 and rz 9.36 / 5.89 / 6.53
  -> -15 (ry unchanged). Offline scratch runs of the worker (not a committed test) found the abduction needed for the pommel: arm and hand rx alone leave the pommel at most
  0.48 from the UpperTorso in the model (target 0.2 + E); the hand rz turns the chop back toward the centre
  (UpperTorso-frame blade azimuth at contact 3 deg right old, 23 deg right with the abduction alone, 15 deg right
  now). Offline model (extended clearance metric: blade edge corners, tip, guard corners and the handle from the
  grip to the pommel against the ground, LowerTorso, UpperTorso and both thighs, wind-up key to End): lowest sample
  0.80 above the ground (old keys -0.94; target 0.3 + E = 0.72), nearest sample 0.63 from the body (pommel to the
  UpperTorso, between wind-up and contact; old keys 0.35; target 0.2 + E = 0.62), E = MODEL_E 0.42 (>= max(largest calibrated
  residual 0.415, 0.1)). World contact elevation -15.0 (pinned within 1 deg; old -34.8), overshoot -1.5, settle
  -4.2; forward edge (-Y) 9.0 deg from the tip velocity at contact (limit 25); handle roll 10.1 deg/frame (total
  44.2) over the whole step; pop guard unchanged. Wind-up key and neutral End hold alone meet the targets (the
  nearest point at the hold is the handle, 0.97 from the UpperTorso; the guard ends are farther). The model does
  NOT reproduce the Studio thigh clip of the old keys (old blade >= 1.7 from the right-thigh box at t = 0.21); the
  old keys fail the extended metric through the ground only. Studio at f0a91c9 (see below): the
  new keys have no thigh clip at t = 0.21 (0.69), lowest blade 0.97 above terrain at contact, nearest body 0.62; the
  off-centre look (blade 11.8 deg right of forward) is only judged from stills.
- Offline model (`tests/shared/WeaponGripCases.luau`): approximate default R15 block-rig attachment offsets, torso
  keys, CFrame slerp and the driver easing, legs at an assumed 22 deg idle hip flexion. Calibrated against Studio
  numbers measured BEFORE the twist/axe change: edge-vs-tip-velocity at contact 8.2 / 19.0 / 76.8 deg (sword_1/2/3,
  0 = edge leads; model 12.4 / 19.8 / 76.9; sword_2 on the frozen pre-twist data), idle Handle +Y about (0.06, 0.33, 0.94) (model (0, 0.31, 0.95), old
  edge X 86.7 deg from forward); and against the f6ef170 numbers above (ground, butt, handle roll). The earlier
  ground calibration (sword_3 tip 0.5 and old axe_1 head 1.35 below, plane -2.76) is superseded: the same sword_3
  keys measured 0.66 below at f6ef170, so the terrain spot differed. It is not Studio evidence.
- Evidence (pure tests): the 20 frozen blade-direction vectors stay identical except the replaced axe_1[3]/[4]/[5]
  and sword_3[3]/[4]/[5] (old sword_3 vectors anchored to the frozen old keys, which feed the ground and edge
  calibration); sword_3 mutations: old keys fail the extended clearance (lowest -0.94), hand-only +20 fails it
  (lowest 0.33, pommel 0.37 from the right thigh), contact hand rx -3 deg fails the elevation pin (-12.1);
  the sword_1 and sword_2 edge-axis baselines are frozen from the PRE-twist keys (s * old Handle X) and failed when
  the twist was omitted (90 deg) and with the sign flipped (180 deg); model cases check the calibration (edge angles,
  ground and butt within E, handle roll; sword_2 on frozen pre-twist data), the leading edge (sword_1/2/3), the
  sword_2 roll limit (whole step and recovery) and the axe head/handle clearance (server geometry and grip pinned).
  sword_2 mutations: first segment back to CubicV2 Out fails the pop guard (74.3); Linear without the twist fails
  roll (50.6) and edge (71.7); flipped sign fails the edge baseline (180 deg), roll (93.7) and edge (160.5);
  untwisted wind-up with twisted later keys fails roll (81.7). Mutations: the f6ef170 axe_1 hand keys fail (head 0.26, blade
  vectors 15-19 deg), the settle key alone fails (head 0.70), gripPosZ 0 and the old server geometry fail, the old
  2.8 handle with the new keys fails the handle clearance (0.60 from the UpperTorso at the wind-up).
- Studio verification at 625d086 (scratch place, PlaceId 0, one run; poses from an own animator instance with a
  frozen clock, not the game's Activate path; scratch-run logs are not committed; the sword numbers are unchanged
  since f6ef170, the axe numbers are from this run). The terrain under the axe was at y = 4.02 here, so heights are
  against the terrain under the head. Sword: idle tilt 18.7-19.1 deg from vertical, the -Y edge faces forward (19.0
  deg off forward, +Y 161.0); edge-vs-tip-velocity at contact (0 = forward edge leads) sword_1 9.1, sword_2 71.0
  (untwisted then; twisted since, Studio at f0a91c9: 18.3), sword_3 13.2 (old kf3-kf5 keys; retuned since, Studio at f0a91c9: 3.9);
  contact elevations 5.5 / 6.3 / -34.8 (targets +6 / +6 / -35; sword_3 target -15 since, Studio at f0a91c9: -15.0); handle roll per
  frame sword_1 27.8, sword_2 42.4. Integration scenario (procedural, strict), run on the 625d086 build (sources
  checked in Studio: AXE_HANDLE_SIZE 1.7, AXE_HEAD_Z -1.35, gripPosZ 0.55; it covers the StoneAxe): `pass=105
  fail=0`, minServerGap 0.616 (the f6ef170 build also gave 105/0, gap 0.600), with two scratch-only harness edits (a Slime target; the mob root moved by `HumanoidRootPart.CFrame`
  because `PivotTo` no longer moves the mob root on this base; the repo script
  `tools/studio/melee-integration-server.luau` still has the old code). Axe (head = lowest head corner above the
  terrain; handle clearance = grip-to-butt to LowerTorso / UpperTorso / right thigh / left thigh, the butt end was
  the nearest point everywhere, no penetration): idle head 3.04, clearance 1.44 / 1.25 / 1.66 / 1.86; axe_1 contact
  head 0.73, clearance 0.87 / 0.93 / 0.61 / 1.17; overshoot 0.78, 0.77 / 0.89 / 0.49 / 1.11; settle 0.74, 0.72 /
  0.85 / 0.44 / 1.09; axe_2 contact head 2.45, clearance 1.30 / 0.97 / 1.29 / 1.50; overshoot 2.44, 0.98 / 0.96 /
  1.29 / 1.10; settle 2.57, 1.14 / 0.95 / 1.34 / 1.31. Against the model targets with margin E: axe_1 head met
  (margin 0.01 at contact), axe_1 handle to the right thigh NOT met (0.61 / 0.49 / 0.44 vs 0.62), axe_2 head NOT
  met (2.45 / 2.44 / 2.57 vs 2.6). The model error was about 0.04 on head height and up to 0.25 on the axe_1
  handle-to-thigh distance (optimistic). Even so nothing penetrates the body or the ground, which is the
  requirement. Left hand: gap to the handle 0.55-0.89, 1.4-1.7 along the handle axis, past the butt (+0.85): it
  never touches the handle. Stills: the axe reads as an axe or hatchet from the side; from the front the head is a
  flat slab (no bit or bevel in the prototype); axe_1 contact looks like a chopping swing, the head level with the
  ground. The frozen axe_1[3]/[4]/[5] baselines come from the retuned keys themselves (only the offline model guards
  them).
- Studio verification at f0a91c9 (scratch place, PlaceId 0, one run; own animator instance with a frozen clock and
  the default idle sway frozen, 1/60 s sampling; not the game's Activate path; scratch logs and stills are not
  committed; terrain under the weapon at y = 4.02, heights are above the terrain under the point): sword idle tilt
  19.2 deg, the -Y edge faces forward (19.5 deg off forward). Edge-vs-tip-velocity at contact (0 = forward edge
  leads, -Y): sword_1 9.1, sword_2 18.3 (was 71.0 untwisted; limit 25), sword_3 3.9 (retuned; was 13.2 on the old
  keys). Contact elevations 5.5 / 6.3 / -15.0 (targets +6 / +6 / -15). Handle roll per frame over the whole step
  incl. recovery: sword_2 41.8 (limit 45; total 59.9), sword_1 27.8 (unchanged). sword_3 blade turns 11.8 deg to the
  right of forward in the torso frame at contact (offline model: about 15). sword_3 clearance (no penetration at any
  phase; the old overshoot clip at t = 0.21 is gone): lowest blade point above the terrain at contact 0.97 (guard
  1.22, handle 1.86), overshoot 1.68 / 1.12 / 1.73; nearest body distance 0.62 (LowerTorso and UpperTorso at
  contact), right thigh 0.69 at overshoot; the nearest part is always the handle. One-handed axe: head and handle
  clearances as at 625d086 (axe_1 head 0.73 / 0.78 / 0.74; handle to the right thigh 0.63 / 0.50 / 0.44, was 0.61 / 0.49 / 0.44;
  axe_2 head 2.45 / 2.44 / 2.57); the left arm never comes nearer than about 2.4 to the axe head; hand 0.12 from the
  LowerTorso at its closest, forearm and upper arm overlap the torso boxes at the shoulder and for t = 0.18-0.37
  (axe_1, box approximation, exaggerates against the real limbs); stills read as a one-handed hatchet with the free
  arm at the hip. Integration scenario (procedural, strict): `pass=105 fail=0`, minServerGap 0.616 (same two
  scratch-only harness edits as above).
- Status: verified in Studio at f6ef170/625d086/f0a91c9 (one run each, frozen frames and per-phase numbers, not
  real-time feel): idle and contact edge direction of sword_1/2/3, blade elevations, handle roll per frame of sword_1/sword_2 (sword_3 roll only in an unfrozen run), sword_3
  clearance incl. the thigh at t = 0.21, axe ground and body clearance (no penetration), left arm vs axe head,
  integration `105/0`. NOT verified: the game's own Activate path, the latency variant, real-time motion feel and
  wrist spin (neutral -> first key) as motion, any sword look beyond stills, the sword_3 end-of-step snap (an
  unfrozen run showed an 80 deg roll at t = 0.533, 0.017 s before the end; not re-checked frozen, may be a sampling
  artefact), imported (Blender) weapon models. OPEN: axe_1 right-thigh handle clearance 0.44-0.50 at overshoot and
  settle and axe_2 head 2.44-2.57 are below the conservative model targets (0.62 / 2.6) without penetration; the left
  arm overlaps the torso boxes in the balance pose.

Measured conventions: see the header of `tools/studio/melee-pose-builder.luau`.

## Sword cuts (POSE_REV 2)

**NOT verified in Studio.** The keys and every number here come from the offline R15 model only: no real avatar, no
real-time look or feel, no trail, no running legs.

Reason: in a playtest the sword pointed forward and did not cut downward. In the model the old `sword_1` and `sword_2` were
flat slashes (after the contact the tip moved -8 and +8 deg below horizontal) and the old `sword_3` rose again after the
contact and stayed level and forward for 0.15 s. The idle hold (71 deg) and the raised wind-ups were not the fault.

- `sword_1`: diagonal cut, upper right to lower left. `sword_2`: reverse diagonal, upper left to lower right. `sword_3`:
  overhead chop from behind the head down the front.
- Unchanged: step count, `hitDelay`, durations, markers, key times and easing, neutral ends, `resetAfter`, the left-arm balance
  keys, the send path and every other weapon type.
- The keys were found by an offline solver that is not in the repository. Torso and right arm work together: changing
  one key alone usually breaks a limit below.

| Model result (standing / walking) | sword_1 | sword_2 | sword_3 | Limit |
| --- | --- | --- | --- | --- |
| Tip path below horizontal, frame before the Hit (deg) | 44.8 / 50.5 | 41.3 / 47.2 | 62.8 / 59.1 | 30-60; sword_3 >= 50 |
| Same, frame after the Hit | 54.2 / 55.0 | 41.7 / 43.8 | 81.1 / 84.8 | as above |
| Tip travels | left | right | within 12 of straight ahead | side; sword_3 <= 20 |
| Wind-up elevation (over 90 = tilted back) | 113 / 110 | 101 / 100 | 139 / 139 | 90-150 |
| Contact elevation | 18.7 / 19.7 | 8.3 / 10.2 | 12.0 / 17.6 | sword_3 standing -10..15 |
| Contact azimuth (+ = left) | 17.6 / 9.7 | -11.6 / -9.5 | 10.3 / 5.2 | - |
| TrailOff elevation | -19.9 / -19.0 | -22.0 / -20.4 | -17.0 / -16.4 | sword_3 standing -22..-16 |
| TrailOff azimuth | 62.6 / 51.4 | -62.1 / -56.2 | 14.8 / 9.2 | - |
| Tip height, Hit to TrailOff (studs) | 4.21 to 0.91 / 4.32 to 1.02 | 3.54 to 0.94 / 3.73 to 1.05 | 3.34 to 1.01 / 4.07 to 1.14 | drop >= 0.3 |
| Rise after the contact (deg / studs) | 0 / 0 | 0 / 0 | 0 / 0.02 | 5 / 0.1 |
| Blade raised (>= 60 deg) before the Hit (s) | 0.095 / 0.094 | 0.074 / 0.073 | 0.071 / 0.071 | >= 0.03 |
| Level and forward after the Hit (s; only |elevation| < 15 deg counts, sword_3 stays at about -17 deg, so within 20 deg from the Hit to End it is 0.254 s new against 0.246 s old) | 0.008 / 0.035 | 0.016 / 0.021 | 0.036 / 0.041 | <= 0.05 |
| Edge to tip path at contact (deg) | 16.9 / 13.8 | 12.8 / 13.6 | 3.7 / 4.4 | <= 25, also one frame before and after |
| Handle roll per frame (deg) | 14.2 / 11.9 | 25.3 / 17.7 | 19.3 / 19.0 | <= 45 |
| Wrist bend (deg) | 55.9 | 66.2 | 66.9 | <= 70 |

Smallest distances in studs from the start to End, standing (E = 0.42). Walking changes only the ground distance, which is larger.

| Sword | Step | Ground (>= 0.72) | Torso, pommel included (>= 0.62) | Thighs (>= 0.62) | Head (>= 0.42) | Right arm to blade (>= 0.42) | Left arm (>= 0.42) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Prototype | sword_1 | 0.75 | 0.66 | 1.02 | 0.78 | 0.67 | 2.20 |
| Prototype | sword_2 | 0.82 | 0.85 | 1.02 | 0.67 | 0.67 | 2.34 |
| Prototype | sword_3 | 0.84 | 0.65 | 1.19 | 0.95 | 0.67 | 2.52 |
| IronSword mesh, old to new | sword_1 | 2.41 to 0.99 | 0.31 to 0.71 | 1.11 to 1.08 | 0.48 to 0.76 | 0.31 to 0.31 | 1.42 to 2.24 |
| IronSword mesh, old to new | sword_2 | 2.41 to 1.13 | 0.37 to 0.82 | 1.23 to 1.09 | -0.07 to 0.69 | 0.31 to 0.31 | 1.30 to 2.31 |
| IronSword mesh, old to new | sword_3 | 0.93 to 1.04 | 0.69 to 0.71 | 1.02 to 1.26 | 0.70 to 0.98 | 0.31 to 0.31 | 2.43 to 2.53 |

- For the mesh the nearest body part is farther away than with the old keys in every step. The thigh distance of `sword_1` and
  `sword_2` is slightly smaller and their ground distance much smaller, because a downward cut ends low. The right-arm 0.31
  is the shared neutral hold, below E and not changed by the keys. The model numbers are not comparable to the Studio
  box-proxy numbers of the code mesh (0.34 / 0.50).
- `sword_3` still points forward at the end, 17 deg below horizontal: with a 4.4 stud reach a deeper end would put the tip into
  the ground.
- Limits of the model: approximate block rig; the ground is flat (on rising terrain the low end of a cut can enter the ground);
  while walking the legs are modelled standing; the left arm and the head turn were not tuned.
- Tests: `tests/shared/WeaponGripCases.luau`, SWORD CUT BLOCK. The frozen old steps fail there (`sword_1` and `sword_2` on the
  cut direction, `sword_3` on the rise after the contact), and changed keys are caught.

### Overhead strike with a shield

While a shield is worn, `sword_3` and the directional `overhead` play a clip of their own: `MeleePoseData.shieldAnimations` and
`DirectionalPoseData.shieldClips`. Times, markers, `hitDelay` and the lunge are those of the normal clips; all other steps and
weapon types play what they always played. The key poses follow a video study of a fencer striking from behind a shield.

| Key | `sword_3` | `overhead` | Pose (offline model, standing) |
| --- | --- | --- | --- |
| Chamber (`TrailOn`) | 0.090 s | 0.480 s | Fist beside the head, elbow folded to 59 degrees, blade hanging down behind, 24-25 degrees below level |
| Hand first | 0.105 s | 0.517 s | Fist ahead of the face, blade still pointing back (159 degrees; 90 = upright, 180 = level backward) |
| Upright | 0.124 s | 0.547 s | Fist in front of the chest, blade at 81 / 84 degrees |
| Contact (`Hit`) | 0.150 s | 0.600 s | Elbow at 161 / 162 degrees, blade 22 degrees above level (27-28 walking), chest leaning 15-16 degrees, right shoulder ahead |
| Recovery | 0.300 - 0.520 s | 0.720 - 0.870 s | The elbow folds first and the point stays up; longer than the strike |

- Choice: `MeleeAnimator` asks `ShieldWatch.wears(character)` when a swing starts and keeps the answer in `run.variant` for the
  whole swing. The own swing, the directional swing and the swings of other players take the same path. `EldoriaRaceGuard`
  reads `run.variant` for the side of the race lean. Without the `ShieldWatch` module every swing plays its normal clip.
- The clips have no left-arm keys: standing and walking the shield layer holds that arm, sneaking the crouch does. The chest
  turns at most 13.1 degrees, so the shield stays in front.
- The swing path log shows `SHIELD_REV` of the clip as `poseRev`. Both clips have their own revision and checksum;
  `POSE_REV` and the checksums of the normal clips are unchanged.
- `directional_overhead_shield` is at `SHIELD_REV` 2: the chest turn of the hand-first key (0.517 s) is -3 degrees instead of +7.7,
  which cuts the sideways swing of the tip there from 3.6 to 3.07 studs standing (2.91 walking); asserted at most 3.2 from
  `TrailOn` to `Hit`. Contact (0.72 studs) is unchanged. `sword_3_shield` stays at revision 1.
- The fist of the hand-first key is at the height of the nose (0.5 studs above the chin), not of the chin: lower, the blade comes
  closer than 0.42 studs to the upper arm on the model.

Evidence: `tests/shared/ShieldStrikeCases.luau` (Lune): the key poses, cut direction and edge, at most 60 degrees per joint and
less than 90 for the sword in ANY 1/60 s (a swing does not start on a frame boundary), the clearances of the sword cuts, and
every race and body standing, walking, crouched and crouched walking through the real client scripts (except the upright Orc
with the directional sword, who plays his own clips, measured in `OrcSwordPoseCases`). Smallest distances there
in studs, asserted (measured): blade to disc 0.1 (0.11) and to the shield arm 0.25 (0.39), right forearm and hand to the disc 0.1 (0.40) and to the
shield arm 0.15 (0.40), sword to the ground 0.6 (1.16), to torso and legs 0.2 (0.23) and to the head 0.05 (0.10).

Known limits: NOT verified in Studio. These margins too are smaller than the error of the model. The right arm itself is not checked against
the head and the chest.

## Warhammer (hammer)

Presentation-only weapon type `hammer` (warhammer / mace, dwarven, heavy crushing) beside `sword` and `axe`.
Server damage code, `ItemData`, icons, loot and prices are unchanged; `hitDelay` stays the single send authority.

- Config (`MeleeAnimations.weapons.hammer`): 2 procedural steps, `hitDelay` 0.15 / 0.15, `duration` 0.58 / 0.58
  (below the 0.95 s cooldown), `resetAfter` 1.3. Grip (`WeaponGrips.byType.hammer`): -70 deg, `gripPosZ` 0.55 as the
  axe (unchanged rule; the offline check below keeps the assumed butt 0.3 behind the hand and clear of the body).
- `hitDelay` stays 0.15 (the tests limit every step to <= 0.15), so the wind-up is as short as the axe's
  (0.09 s, strike 0.06 s). The weight comes from the pose data instead: a deeper wind-up (torso counter-rotation
  `UpperTorso` ry -25 / -60 vs the axe's -15 / -50, `LowerTorso` ry -10 / -20), a held impact pose (contact 0.15 ->
  impact hold 0.22 turns the haft only 3 / 12 deg in the model) and a long slow recovery (`TrailOff` 0.30 -> `End`
  0.58, CubicV2 InOut; the axe and sword_3 recover in 0.22). A really slower hit (later send) needs an owner decision
  plus per-weapon `hitDelay` test limits (`MeleeDriverCases`, `MeleePoseDataCases`); not done here.
- `hammer_1` overhead smash, keys 0 / 0.09 / 0.15 / 0.22 / 0.30 / 0.58: wind-up `RightUpperArm` rx 165 ry -15 rz 10,
  elbow 30, hand as the axe_1 wind-up, `UpperTorso` rx 20 ry -25; contact `RightUpperArm` rx 82, elbow 10, hand rx
  -60, `UpperTorso` rx -18, `LowerTorso` rx -6 y -0.08 z -0.34; hold `UpperTorso` rx -20, `LowerTorso` y -0.09 z
  -0.36. Model: haft elevation +52 (wind-up, head above the hand) -> -12 (contact) -> -15 (hold) -> -2 (settle),
  azimuth 4 deg; head velocity at contact 24.5 deg from straight down. The fold is shallower than axe_1 (rx -18 vs
  -30) because the larger assumed head would otherwise enter the terrain (first draft: lowest head point -0.17).
- `hammer_2` sideways swing right -> left: first segment Linear (with CubicV2 Out the deep wind-up rolled the
  handle 53 deg/frame in the model, limit 45), wind-up `UpperTorso` rx 6 ry -60, `RightUpperArm` rx 80 ry -75,
  elbow 60, hand as the axe_2 wind-up; contact `UpperTorso` ry 18, `RightUpperArm` rx 80, hand as axe_2 contact.
  Model: haft elevation 0.5 at contact, azimuth 20 deg left of forward, head velocity leftward and 17.5 deg off
  horizontal.
- One-handed like the axe: the left arm keys only balance poses (no IK). Upper body only (`LowerTorso`,
  `UpperTorso`, `Head`, arms); legs are not keyed. `LowerTorso` stays within the axe envelope (y >= -0.10,
  z >= -0.40).
- ASSUMED geometry (test-local, no item, no mesh): haft 0.35 x 0.35 x 1.7 as the prototype axe handle, head box
  0.9 x 0.9 x 1.1 at the -Z end (z -0.85 .. -1.95). Offline model (`WeaponGripCases`, same `GROUND_Y` and
  E = 0.42 as the axe): lowest of 27 head samples above the ground 0.92 / 2.04 (target 0.3 + E = 0.72), nearest
  head/haft sample to the torso and thigh boxes 0.81 / 0.81 (target 0.2 + E = 0.62), wind-up to `End`; handle
  roll 21.6 / 41.1 deg/frame (limit 45); per-field pop-guard bound 47.8 / 21.7 deg/frame (limit 60, from the `MeleeDriverCases` formula by hand; the test itself passes). The design
  targets (smash haft -5 .. -35 deg and within 20 deg of forward, head moving mostly down; side swing level within
  20 deg, across the front within 30 deg, head moving left within 25 deg of horizontal; strike turns >= 60 deg,
  impact hold <= 15 deg; recovery longer than axe and sword_3; wind-up counter-rotation larger than the axe) are
  pinned as ranges, not copied from the output. In-memory mutations (hand rx -80 / -30, CubicV2 first segment,
  hold = settle arm, a leg key, `LowerTorso` z -0.5, `gripPosZ` 0, shallower wind-up) each fail a hammer case.
- Reachable since WeaponDefs (52 placeholder items, 8 of them hammers, docs/WEAPON-ITEMS.md; originally `ItemData` had no `weaponType = "hammer"`): the
  `makeToolInstance` builds a dedicated hammer prototype (1.7 haft + head of at most 1.1 studs, `WeaponDefs.prototypeParts`) with this grip; it was only checked offline, never in Studio.
- NOT VERIFIED: anything in Studio (look, real-time feel, weight, wrist spin, trail); clearance to the character's
  own head (the offline model has no Head frame); knees and legs (not keyed, idle/run stance assumed); no mesh; the geometry is a prototype assumption; the model error E was calibrated on the
  sword/axe only.

## Spear (presentation data only, offline FK evidence)

weaponType `"spear"` exists as client presentation data only: `WeaponGrips.byType.spear`, three procedural steps in
`MeleePoseData` / `MeleeAnimations.weapons.spear` (`resetAfter` 1.2). Spear items now exist (`WeaponDefs`, placeholder prototype build, no model uploaded): `EldoriaCombat.client.luau` (about :83-84) passes `item.weaponType` to the animator and catalog items with `weaponType = "spear"` now select it. Server reach, damage and cooldown are unchanged
(`Adapter.MELEE_RANGE = 9`, pinned in `tests/shared/WeaponGripCases.luau`). The `ItemData.luau:9` comment
(`"sword" | "axe"`) is stale (it never listed the spear) and was left untouched on purpose.

- **Assumed visual geometry** (no asset exists): shaft plus head 4.8 studs along Handle Z, tip at part-local -Z,
  half length 2.4. The module bound `|gripPosZ| <= 2` stays; a 5.6 stud spear would need gripPosZ above it.
- **Grip**: pitch -20, gripPosX/Y 0, gripPosZ 2.0. The butt trails 0.4 behind the fist (2.4 - 2.0); hand-to-tip reach
  is 2.4 + 2.0 = 4.4, the same as the sword (4.4), not longer. Neutral hold: shaft 22.0 deg above horizontal, straight
  ahead (FK, not the formula `2 - pitch`; the formula only picked the starting value).
- **Steps** (hitDelay / duration / markers TrailOn, Hit, TrailOff, End): spear_1 straight thrust at chest height
  0.13 / 0.5 / 0.08, 0.13, 0.28, 0.46; spear_2 quicker jab with a shorter draw 0.10 / 0.42 / 0.06, 0.10, 0.23, 0.36;
  spear_3 horizontal sweep right to left 0.15 / 0.55 / 0.09, 0.15, 0.32, 0.52. The step forward is `LowerTorso z`
  (-0.3 .. -0.45); there are no leg keys (see MeleePoseData NEUTRAL). Left arm: balance keys, off the shaft (one-handed).
  Shaft elevation at contact 6.0 / 10.0 / 6.0 deg; fist travel draw -> contact 1.16 / 0.76 studs (tip 1.37 / 1.07) for the two thrusts.
- **Handle roll** about the shaft per 1/60 s frame (model, recovery included): 1.0 / 0.7 / 5.9 deg (limit 45); total
  rotation 4.8 / 6.0 / 15.7 deg per frame (limit 90). The generic gates (per-frame bound < 60, marker windows) apply.
- **Clearance** (`tests/shared/WeaponGripCases.luau`, SPEAR BLOCK; samples every 1/60 s plus every keyframe, shaft
  radius 0.1, head 0.15): lowest shaft point above the modelled ground 2.91 / 2.98 / 2.85 (target 0.3 + E);
  distance to LowerTorso/UpperTorso 0.65 / 0.79 / 0.89 (target 0.2 + E = 0.62; spear_1 draw at t = 0.08 is the
  tightest); thighs 1.24 / 1.42 / 1.51. MODEL_E = 0.42 is added as margin to the ground, torso and thigh targets only.
  Arm boxes (RightUpperArm, RightLowerArm, LeftLowerArm; RightHand is the only excluded part) are NOT calibrated, so
  E is not applied to them; the frozen result is a real penetration: shaft (radius included) vs forearm -0.28 / -0.27 /
  -0.27 studs (butt end about 0.18 inside the forearm box, tolerance 0.02), limit -0.3. Overhang 0.4 was chosen over
  0.25 (penetration about -0.10) to reach the sword's 4.4. A mutation case shows that pitch -70, pitch 0 and
  gripPosZ 0.5 / 1.4 violate the assertions.
- **Evidence level**: offline FK model only (calibrated against Studio numbers of the sword and axe, not the spear).
  The numbers were never measured in Studio.

NOT verified: any Studio run or screenshot; visual look, real spear model, mesh, icon or item (an item would need the
`CatalogCases` weaponType whitelist (:63-70) and item count 38, the `UiKitCases` icon count, `ItemIcons` and a
`makeToolInstance` branch); arm box sizes (default R15 widths assumed, unmeasured); lower legs and feet are not
modelled; the left hand never holds the shaft; the head tip against the ground only through the model ground plane;
whether pitch -20 looks right with a real model; swing speed and feel.

## Two-handed variants (#184 T10, presentation data only, offline FK evidence)

The seven `hands = 2` rows (AxeDwarfBearded, AxeOrcWar, HammerDwarfGreathammer, HammerOrcMaul, HammerUndeadGravemaul,
SpearHalberd, SwordOrcSlab) play their own pose sets with the left hand on the haft. `EldoriaCombat` passes
`item.twoHanded` to `MeleeAnimations.typeFor`, which maps the base type through `twoHandedType` (an item alias wins; bows,
daggers and items without a weaponType are unchanged). Step count, hitDelay, duration, markers and `resetAfter` equal the
base type (tested), so the send time and the server are untouched. The Tool grip stays `WeaponGrips.byType[base]`.

- **Left hand:** the baked left arm below is the default-body fallback. At runtime `HaftHand` (client layer, order 125,
  `src/shared/Eldoria/HaftHand.luau`) solves the left arm to the haft of a held axe2h, hammer2h or sword2h on the body the
  character really wears (BowIK.solveArm for shoulder and elbow, the wrist turned to the haft, measured like the bow fit):
  from the finished right arm of the frame (`writer:composed`), in the guard and in every swing. The
  grip slides along the haft within `HaftHand.HAFTS` (min..max) where the nominal point is out of reach; the wanted grip
  moves at most `HaftHand.SLIDE_RATE` (6 studs/s) from the previous frame's grip (previous grip and dt are optional
  arguments of `solve`; reset on a new weapon type, a new measurement and when the guard is seen again), and the reach
  still wins afterwards, so the documented gaps are unchanged (Dwarf/Orc sword2h can still move the grip by up to 0.94
  studs in one frame where the arm is stretched). The layer has its own eased weight (0.09 s; 0.1 s around a harvest or
  spear-throw clip, which it yields to via writer tags) advanced once per frame. On unequip, a swap to a one-handed
  weapon or a yield it fades out holding the arm it showed last (CFrames only, no Tool reference); on a 2h/2h swap, a
  re-measure, a re-equip mid-fade, a replaced joint (the guard restarts and carries weight and last arm) it crossfades from
  that arm to the live solution. The cache is dropped at weight 0, on respawn and despawn. It lies under the block (150).
  spear2h keeps its baked arm. Verified only with Lune tests against fakes (HaftHandCases, "client: haft hand" cases of
  RaceGuardCases), not in Studio. The idle guard rows (RaceGuard) were re-solved with
  `lune run tools/anim/guard_solver.luau` so that weapon, forearms and hands stay out of the front view of the face box.
  Before: no runtime IK. The left arm was baked so that the fingers sit on the weapon axis 0.8 (axe2h, hammer2h) or
  1.1 (spear2h) studs ahead of the right fist, or 0.5 behind it (sword2h). The offsets fit the prototype and the mesh
  length of every row. With the left hand ahead, the torso stays turned about 45 deg to the right in the strike.
- **Data:** 10 close Linear keys from wind-up to TrailOff, every key lists every part; generated once by an offline solver
  that is not in the repository. Changing the torso or right arm alone takes the haft away from the left hand.
- **Model results** (`tests/shared/WeaponGripCases.luau`, TWO-HANDED BLOCK; ground, body and head cover start to End):

| Step | Left hand off the haft (max, limit 0.25) | Lowest point above ground (min 0.72) | To torso/thighs, to head (min 0.42) | Roll per frame (limit 45) | Contact elevation / azimuth (+ = left) |
| --- | --- | --- | --- | --- | --- |
| axe2h_1 | 0.02 | 1.39 | 0.47 / 0.46 | 9.9 | -7.6 / 14.7 |
| axe2h_2 | 0.03 | 1.78 | 0.47 / 0.53 | 27.4 | 9.8 / 16.5 |
| hammer2h_1 | 0.03 | 1.53 | 0.48 / 0.48 | 6.7 | -11.9 / 14.8 |
| hammer2h_2 | 0.03 | 2.20 | 0.49 / 0.54 | 36.8 | 4.9 / 16.3 |
| spear2h_1 | 0.01 | 2.49 | 0.49 / 0.65 | 6.9 | 4.7 / 7.0 |
| spear2h_2 | 0.00 | 2.55 | 0.50 / 0.70 | 5.5 | 5.7 / 6.8 |
| spear2h_3 | 0.01 | 2.41 | 0.49 / 0.72 | 14.0 | 4.5 / 13.2 |
| sword2h_1 | 0.02 | 1.82 | 0.44 / 0.58 | 14.0 | 12.2 / 6.4 |
| sword2h_2 | 0.06 | 1.77 | 0.43 / 0.49 | 34.8 | 13.1 / -4.4 |
| sword2h_3 | 0.00 | 1.31 | 0.43 / 0.50 | 21.3 | -5.8 / -5.6 |

- **Body margin:** the limit is E = 0.42 (the largest known model error), not 0.2 + E as for the one-handed steps: with
  both hands on the haft the arms cannot hold the butt further out.
- **Known overlap:** the left forearm (0.7 wide core) lies up to 0.09 .. 0.32 inside the torso or head box of the model
  (frozen in the test).
- **NOT verified:** any Studio run; the look and feel; avatars with other proportions than the approximated R15 rig (the
  left hand is then off by the difference); the left hand rests at the side between swings, so it lets go of the haft
  after TrailOff and grips again in the next wind-up; where the mesh axe heads start (WeaponDefs has no such number).

## Character joint writer (#68 PR2a, behaviour-preserving extraction)

`src/client/CharacterJointWriter.luau` is the only module that writes character joint `Transform`s, so another
layer (crouch and roll, see below; later the planned race posture layer of #68 PR2b) cannot be read as a foreign
write by the melee swing. `EldoriaCombat` waits for the sibling module (`WaitForChild`, 10 s), takes the shared
writer from `CharacterJointWriter.forCharacter(character)` and passes it as the trailing parameter
`MeleeAnimator.new(character, fireSwing, playDefault, writer)`. `forCharacter` returns the same writer to every
user of a character; the module itself destroys and forgets it when the character's parent becomes nil, users
only remove their own layers. Without the module the writer is nil and the procedural swing does not run
(no error; authored tracks and the default slash are unaffected).

- Resolution: `resolve(requests)` looks joints up by name per call (`drives()`: `Motor6D.Part1` or
  `AnimationConstraint.Attachment1.Parent` is the part); a missing required joint returns nil (soft fail), a
  missing optional one is left out. There is NO per-character joint cache: `MeleeAnimator` still resolves per
  swing, because `ApplyDescriptionResetAsync` can replace the joints.
- Per held joint the writer keeps `baseline` and `lastWritten` (the foreign-write rule above, unchanged).
- Layers run in ascending `order` (equal order: insertion order). `apply(key, below)` receives the value below
  it (the baseline for the lowest layer) and returns a CFrame; the melee layer (order 100) returns
  `below:Lerp(target, weight)` with the unchanged fades (0.05 s in, 0.08 s out). `skip(key)` true means no
  contribution this frame; a joint no layer contributes to is handed back once (the `LowerTorso`-while-walking
  rule). A lower-order additive layer can therefore sit underneath the melee pose later. `watch(key, below)` sees the
  value below its layer in every written frame, also while the layer is skipped, and contributes nothing (strafe hips).
- ONE `RunService.PreSimulation` connection per writer, connected with the first layer and disconnected with the
  last. Every frame each layer's `step(writing)` runs first, also while `Animator.EvaluationThrottled` (then
  `writing = false`: trail markers and the end check still tick, nothing is written). A layer may remove itself
  inside its step.
- `removeLayer` restores synchronously: each joint no other layer still holds gets its cached baseline written
  once (if the writer wrote it) and its state is dropped. Exception: while `Humanoid.Health <= 0` nothing is written
  or restored, so a dead body keeps its last pose; `settle(joint, value)` is the one explicit write for the death
  hand-over (see Death ragdoll). `destroy` removes all layers and disconnects; later
  calls return nil.

Evidence: `tests/shared/CharacterJointWriterCases.luau` (Lune, fake joints, fake clock, fake PreSimulation). A
frozen copy of the pre-refactor procedural code (origin/main d479e2a) runs side by side with the refactored
`MeleeAnimator` + writer for every sword/axe step, three Animator rewrite patterns (every frame, never,
alternating) and three event scripts (natural end, re-swing/cancel, cancel/removal/destroy; death differs on purpose
since the ragdoll and has its own case) with
`MoveDirection` toggling and `EvaluationThrottled` windows, plus an AnimationConstraint rig and missing
optional/required joints; per frame the Transform of every joint, its write count, the trail state, the
connection count and the send/default-slash counts must be identical. Writer unit cases cover baseline capture,
foreign-write detection, layer order, synchronous restore, hand-back, throttled ticks, in-frame self-removal,
missing joints, no joint cache and disconnect on cleanup. Not run in Studio for this change (issue #68 T04 is
open).

The earlier procedural integration SUMMARY lines (`pass=101`-`103` in the Studio round below) are NOT a
baseline for a re-run of this extraction: they were produced with other tool settings (`POSE_JOINTS` including
Neck/LeftShoulder/LeftElbow, restore threshold 8 deg, see the notes at the `PROCEDURAL` flag and after the
SUMMARY block); the committed combination (4 asserted joints, 25 deg) was first run in Studio during the held-weapon work (f6ef170, 625d086, f0a91c9; scratch place, PROCEDURAL = true, the committed 4 joints + 25 deg, two scratch-only harness edits): pass=105 fail=0.

## Crouch and roll layers (visible stance, presentation only)

`src/client/EldoriaMovementPose.client.luau` poses EVERY player's character on each client (Transforms do not
replicate) from the server-published character attributes; it sends nothing and changes no gameplay value. The
maths is the pure module `src/shared/Eldoria/MovementPose.luau`. No animation assets are used.

| Order | Layer | Joints | Composition |
| --- | --- | --- | --- |
| 40 | race guard | Waist, Neck, arms | torso and head `turn * below`, arms `below:Lerp(guard, weight)`; see [Race guard](#race-guard-issue-68-pr2b) |
| 50 | crouch upper | Waist, Neck, arms | `offset * below`; a melee swing (100) covers it |
| 100 | melee swing | keyed parts | `below:Lerp(target, weight)`, unchanged |
| 100 | spear throw | Waist, Neck, arms | `RangedPose.resolve` over `below`; never together with an own swing, no `swing()`; see [RANGED-ANIMATION.md](RANGED-ANIMATION.md) section 15 |
| 105 | race lean | Waist | `below * lean` while a swing runs, outside the strike |
| 107 | strafe hips | Root, Waist | Root turned toward the travel (at most 75 degrees from the chest), Waist takes the same turn out; see [Strafe hips](#strafe-hips) |
| 110 | crouch lower and combat stance, one IK solve | Root, hips, knees, ankles | legs `below:Lerp(full crouch, weight)`; Root keeps rotation and X/Z of `below`, its height goes from `below.Y` (weight 0) to `-drop` (weight 1) |
| 120 | shield arm of the race guard | left shoulder, elbow, wrist | `below:Lerp(shield arm, guard weight * shield weight)`; see [Shield arm and shield block](#shield-arm-and-shield-block) |
| 150 | block | left shoulder, elbow, wrist | `below:Lerp(raised arm, weight)`; without a shield relative to the upper torso, with one the race's block, forward in root space |
| 160 | shield block of the Orc per direction | all | `below` to the pose of `EldoriaBlockDir`, legs and Root only while standing, UpperTorso in root space; see [DIRECTIONAL-MELEE.md](DIRECTIONAL-MELEE.md#client) |
| 200 | roll | all | Root `offset(angle) * below`, other joints `below:Lerp(tuck, weight)` |

- Crouch while `EldoriaSneaking` is true. The bones and joint offsets are measured from the character when the layer
  starts. The full crouch lowers the root by 0.446 of the leg length (0.78 studs at scale 1, hard cap 0.9; it was 0.65
  at most and did not read as a crouch), with about 62 degrees mean hip pitch, 27 degrees torso lean, the head pitched
  back by 20 and the arms slightly in front. Standing, the left foot is ahead and flat, the right one behind on its toes.
- Legs: `solveCrouch` runs once per frame in the step of the upper layer. It solves a two-bone IK from the lowered,
  upright pelvis to foot targets on the floor (reach clamped). The writer applies joints in no fixed order, so no joint
  relies on the Root being applied first. The melee root offset is not part of the IK; its only source is `below` of
  the Root. Twist and lunge are kept and move the feet with the pelvis, as in a standing swing.
- Partial weight interpolates the joint rotations, and the root drop is computed from exactly those. The legs blend
  toward the crouch instead of adding to the pose below (adding made the feet float 0.33 studs in Studio); a root that
  the pose below lowers counts as bent legs of that depth.
- Sneak walk: the weight stays 1. Direction and speed come from the root velocity in root space (forward, backward,
  strafe; replicated for remote characters), the phase from the distance travelled. Each foot is planted for 55 % of the cycle and
  moves back exactly as fast as the body moves; the other one is lifted 0.22 studs. Strides are shorter and the feet
  wider and turned out sideways, so the legs do not cross. Below 1 stud/s the walk fades into the standing pose (gone
  at 0.4, where the phase restarts). Airborne (vertical speed above 4 studs/s and above 1.2 x the horizontal speed,
  plus 0.15 s) and rolling freeze the phase.
- Deep swings: `MeleeAnimator` publishes its running swing (weapon type, moving) on its writer layer, for the own and
  for remote characters; `CharacterJointWriter:swing()` returns it. For swords and axes the crouch is solved shallower
  (`SWING_RAISE`: sword 0.3 studs, 0.2 while walking; axe 0.6, 0 while walking): up in 0.08 s, held through the combo
  until 0.4 s after the last swing, down in 0.25 s. The weight stays 1. A standing axe swing therefore almost
  straightens the legs: the 3.7 studs reach of the Orc cleaver needs it. Other weapons clear the floor at full depth. Known limit: stopping in the middle of a walking axe swing can briefly dip the blade below the floor.
- Roll once per increase of `EldoriaDodgeSeq` (first sight and stale confirmations never play). One full turn about
  up x direction around the tucked-ball centre; forward kinematics of the part boxes lowers the centre so the lowest
  body point stays at the ground. The direction is latched once: own character = the dash inputs, others = horizontal
  velocity above 2 studs/s, otherwise backward.
- Length `clamp(1.8 * EldoriaDodgeDuration, 0.4, 0.6)`, i.e. 0.45 s, about 70 % turned when the 0.25 s dash ends. The
  roll is VISUAL ONLY and lasts longer than the 0.35 s i-frames: the end of the roll is not protected.
- Block while `EldoriaBlocking` is true, for every player. With a worn shield it is the block of the race (below), for a standing
  Orc with a one-handed sword the pose of its direction (order 160); the
  plain block without one is unchanged: the left forearm lies across the chest. The shield disc (a Cylinder, axis = part X) is turned 90 degrees about Y by the optional
  `rotation` of its `EquipmentVisualDefs` part (applied to `part.CFrame` and `weld.C0` in `EquipmentVisuals`), so its
  face points along the limb's Z axis: forward at rest, not a thin stick seen from the front. The block pose
  (`BLOCK_UPPER` yaw -60 degrees, `BLOCK_FOREARM` 75 degrees about Z) keeps the limb facing and rolls only the hand toward the right hip. The arm blends in and out with the crouch time constant (0.07 s). The offsets are tuned on
  the block rig in Lune; the look on real avatars is not verified in Studio.
- Health 0, character removal and leaving stop all layers; at Health 0 without restoring the upright pose. Replaced joints are resolved again; an incomplete body is
  retried on `DescendantAdded` (debounced). Bodies without the R15 leg joints are skipped.
- Known limits: ground contact is exact at weight 1 over an unanimated body; an axe or overhead swing still pitches the root (up to 12 degrees) and tilts the feet; at partial weight (fading)
  one foot is off by up to about 0.02 studs over the default idle; a wide block shin dips up to 0.17 studs below the sole; the foot slips while the speed or the raise changes;
  a held blade is not part of the ground fit of the roll; held bows were not checked against the floor; a remote dodge whose velocity has not replicated yet rolls backward or along the old velocity.

Evidence: `tests/shared/MovementPoseCases.luau` (Lune): kinematics at scales 0.9/1.0/1.1, layer composition on the
real writer, and the client script run against fakes. Lune numbers of the deep crouch: stance foot slip 0.01 studs at
constant speed, ankle distance while strafing at least 0.68 studs, lowest weapon point over all swings (longest weapon of each type, real
client script, `MeleeAnimator` and writer) 0.25 studs (axe) and 0.40 (sword) above the floor on the block body, 0.004 and 0.17 on
the body with the root height measured in Studio (2.57), which has shorter legs. The deep crouch, the sneak walk and
the raise during swings are NOT verified in Studio; the look is open. The Studio numbers below belong to the former, shallower crouch.
The 0.33 studs float over the default idle was measured in
Studio and re-measured after the fix (one local R15 AnimationConstraint avatar, flat part floor): foot bottoms
standing 0.02, crouched 0.02 to 0.05, crouch-walk median 0.00 and minimum -0.06 studs. One backward roll ran with the
dash, within about 0.25 studs of the floor (measured before the fix). Not verified in Studio: remote players, other
body scales and races, a swing while crouched, slopes, walls, death mid-roll, roll from crouch.

## Race guard (issue #68 PR2b)

With a melee weapon in hand every race stands in its own guard and swings from it. Presentation only: hit timing, range,
cooldown, combo and the server are untouched, `MeleePoseData` too.

| Race | One-handed | Two-handed |
| --- | --- | --- |
| Human | upright, weapon forward at waist height, off-hand (shield arm) in front of the chest; sword raised beside the head (fist at jaw height, elbow bent and low), blade up and forward, ready to strike | upright, weapon pointed forward from the hip |
| Elf | side-on with the weapon shoulder ahead, blade light and extended, rear arm lifted behind; sword raised high, fist level with the top of the head, blade up and forward, overhead-ready; spear level at the chest, other shoulder ahead | side-on, blade or haft nearly upright; spear level at the chest |
| Dwarf | bent 32 to 34 degrees, weapon across the chest, left fist low and close; spear low at the hip | bent, haft low across the belly |
| Orc | hunched, left arm wide, weapon up over the right shoulder pointing back; spear and dagger raised | hunched, weapon raised in front (spear: held at the chest) |

- Data: `src/shared/Eldoria/RaceGuard.luau`, 4 races x 9 types of `MeleeAnimations.typeFor` (no staff, tools; unknown
  race = Human). Bow and crossbow have a ready stance in a table of their own ([RANGED-ANIMATION](RANGED-ANIMATION.md), Ready stance). UpperTorso, Head, arms and hands only. The arms were solved offline for the grips of `WeaponGrips`; the
  two arms of a two-handed guard and the torso belong together, do not change one alone.
- Client: `src/client/EldoriaRaceGuard.client.luau`, for the own and all other players, from the held Tool and the
  character attribute `RaceId`. Events (Tool, `RaceId`, `EldoriaSneaking`) choose the stance; a change blends. It fades out
  while sneaking and on unequip, stops at Health 0 (the pose stays for the ragdoll), resolves replaced joints and streamed
  bodies again, and writes nothing beyond 150 studs. Bodies without the arm and waist joints are skipped.
- Running: a free left arm keeps 30 % of the guard, the rest is the run cycle, so it swings; torso and head keep 60 %. The
  weapon arm and a left hand on a haft stay in the guard.
- Hand-over: `CharacterJointWriter:guard()` names the parts a visible guard holds. `MeleeAnimator` latches it at the start of
  a swing and resolves the `neutral` keys of those parts to the value below (`Sample.fromNeutral` / `toNeutral`). Without a
  guard the fixed NEUTRAL stays, as the frozen differential test shows. The same applies to the staff cast and to parts the
  guard does not drive (LowerTorso).
- Race lean: `RaceMotion.swingOffset` turns the UpperTorso in the follow-through (30 % reversed in the wind-up): Human 0, Elf
  8 degrees back and 8 further round, Dwarf 7 forward and 5 less round, Orc 9 forward and 11 further round (all inside
  `RaceMotion.BOUNDS` 12 / 15). Exactly 0 at the start, from TrailOn to TrailOff and at End, so the strike keeps its tuned
  path. The values are capped by the offline gates of `RaceGuardCases`: Dwarf lean 8 or Orc twist 12 or lean 10 lowered the
  weapon below the hand-over ground floor. Not seen in Studio.
- Race sweep of the weapon arm: `MeleePoseDriver.sweep(raceId, weaponType, variant)` is `combat.swingAmplitudeMult` of the
  race (clamped 0.85 - 1.15), `evaluate(..., variant, sweep)` multiplies the rotation (rx, ry, rz, not the position) of the
  `RightUpperArm` keys by it, so the arm swings wider (>1) or narrower (<1) around the neutral pose. `MeleeAnimator` latches
  it per swing from the character attribute `RaceId` (missing = Human) like the variant, for the own and remote characters.
  It is 1 for Human and unknown races, for the two-handed types, the staff, the axe (its tuned strike sits at both gate
  limits: lowest point 0.057 above the ground, handle roll 45.6 deg per frame) and for every variant clip (shield, library,
  race and directional clips, `ownsBody`); the neutral keys, the other parts, markers and durations are untouched. Values:
  Human 1.0, Elf 1.03, Dwarf 0.995 (the wind-up ground floor of the guard gate allows no more narrowing: 0.98 and 0.96
  already fail it), Orc 1.12. Only the plain one-handed sword, spear, hammer and dagger clips get it; where the sword
  plays as the directional clip (`swordDirectional`) or a variant, only the lean applies. Gates on the composed pose:
  `tests/shared/RaceStrikeCases.luau`. Not seen in Studio.

The raised sword stances of Human and Elf must not look like one of the four directional guards or wind-ups
([DIRECTIONAL-MELEE](DIRECTIONAL-MELEE.md), Swing from the raised stances). Their blades point forward, the Orc's lies back over the shoulder.

### Combat legs

| Race | Feet | Pelvis drop (reference leg) |
| --- | --- | --- |
| Human | one foot ahead, hip-wide | 0.17 |
| Elf | nearly on one line, rear foot turned out 60 degrees | 0.16 |
| Dwarf | widest, almost square, flat | 0.36 |
| Orc | wide and long, rear heel up | 0.42 |

- Data: `RaceGuard.stances`, foot targets in studs of the reference leg, scaled with the measured one. The foot under the
  shoulder that the guard turns forward is ahead (`RaceGuard.legs`), so it can change with the weapon; the feet then slide.
- The guard layer publishes the legs (`CharacterJointWriter:stance()`), `EldoriaMovementPose` solves them. Crouch and stance
  share one IK solve in layer 110: foot targets and pelvis height are blended, so both feet stay down on the way into and
  out of the crouch. Below the swing (100) the stance would lose its pelvis height to the swing's LowerTorso key.
- Shown while the guard shows and the character stands still on the ground: below 0.6 studs/s, vertical speed below 1.5 and
  0.15 s after a jump, not rolling, seated, climbing or swimming, and not during a swing that began while walking. Ground
  contact and jump state are read for the own character only. Otherwise the legs ease back to the Animator (0.07 s).
- Axe swings reuse the raise of the crouch: the drop is at most 0.18 studs, on the short measured legs 0, so the legs straighten
  and the feet move in for the swing. The longest axe needs that.
- The roll gets the solved stance like the crouch, so the body does not sink.

Evidence: `tests/shared/LegStanceCases.luau` (Lune; the real movement, guard, swing and writer scripts), block body and the
legs measured in Studio, the Orc also at its body scales. Feet within 0.002 studs of the ground at full weight (0.003 in the
crouch transition), knees never inverted. Weapon in the guard at least 0.72 from the ground and 0.42 from torso, thighs and
shins; in the swings 0.1 (measured 0.12, axe_1) and 0.2 (measured 0.25). Per 1/60 s frame no leg joint turns more than 35
degrees and the pelvis moves at most 0.2 studs, except in the roll. Known limits: NOT verified in Studio; a swing's root
twist and lunge still move the feet with the pelvis; slopes and steps are not followed; partly faded one foot is up to
0.16 studs off; whether `Humanoid:GetState()` reports climbing and swimming of other players is not checked.

### Shield arm and shield block

With a worn shield and a one-handed weapon the left arm of the guard is replaced (presentation only, no gameplay value):

| Race | Guard with shield | Disc to look direction (sword; limit for all types) |
| --- | --- | --- |
| Human | disc straight ahead of the left half of the chest | 4 (6) degrees |
| Elf | light, elbow out, disc beside the body; with a spear the shield shoulder is ahead | 15 (18) |
| Dwarf | bent close behind the low disc, the weapon across the chest next to it; one arm pose per weapon | 5 (12) |
| Orc | disc wide to the side and turned outward, weapon high | 30 (32) |

- Detection: `src/client/ShieldWatch.luau` reads `EldoriaArmor/Armor_offhand` of the character; its `ItemId` must be a row of
  `ShieldDefs`. Event-driven, collected for 0.1 s: `EquipmentVisuals` rebuilds the whole folder for every slot, and only a
  changed answer reaches the poses, so other equipment does not restart a blend.
- Data: `RaceGuard.shields` (race x one-handed type, relative to the torso key of that guard) and `RaceGuard.blocks` (race).
  `twist` turns the forearm about its length. The angle is measured in ROOT space, torso yaw and pitch included, and holds
  OUTSIDE swings only: in a swing the disc turns with the torso.
- Layer 120 lies over the swing and its left-arm keys, so the shield is held through the whole combo. No step cuts through the
  disc or the shield arm, so no step yields the arm and no strike key changed. The arm fades with the guard (sneaking, unequip,
  distance), stays at death and lies under block and roll. Running keeps it up fully (a free arm without a shield keeps 30 %);
  the torso part of the guard is then 60 %, so the disc angle shifts by the missing torso turn. Two-handed weapons and
  bows ignore the shield: the left hand stays on the haft or the string.
- Weapon change: layer 120 would fade out over the new swing or draw. So when the next weapon has no shield arm, or the hands are
  empty, the shown arm moves at once into the guard layer (40) at full weight and is at the pose of the next weapon after 0.15 s
  (`FOLD_TIME`; about 0.1 s before the weapon arm, whose smoothing it does not share because its way is longer). If the next weapon takes the shield,
  as when the old Tool leaves first in a change from sword to axe, layer 120 takes the arm back from the same pose, without a dip.
  While the same Tool still swings (shield taken off, sneaking) the arm keeps fading in layer 120.
- Block: the upper arm of `RaceGuard.blocks` is a direction in root space. `MovementPose.shieldBlock` takes the torso out of it,
  which the writer composes in the same frame (`CharacterJointWriter:composed(joint)`, each joint once per frame whatever the
  order). So the disc stays forward with every weapon, crouched, running or empty-handed. The race is latched per block.
  The turn of a roll is left out of that torso, so the arm rolls with the body instead of turning against it.

Evidence: `tests/shared/ShieldPoseCases.luau` (Lune; the real guard, movement, watch, swing and writer scripts), block and
Studio-measured legs, the Orc also at its body scales, combat legs included. Smallest distances in studs, asserted (measured):

| | Disc to torso, head, legs | Weapon to disc | Right forearm and hand to disc | Weapon to shield arm | Right arm to shield arm |
| --- | --- | --- | --- | --- | --- |
| Guard, 5 types | 0.2 (0.23) | 0.1 (0.11) | 0.15 (0.19) | 0.25 (0.28) | 0.2 (0.23) |
| Every frame of the 13 one-handed steps | 0.05 (0.06) | 0.1 (0.11) | 0.1 (0.13) | 0.25 (0.28) | 0.15 (0.20) |
| Block, one-handed or empty; standing, walking, into the crouch, crouched | 0.25 (0.26) | 0.07 (0.08) | 0.3 (0.34) | 0.3 (0.32) | 0.35 (0.40) |

The block faces within 10 degrees of forward (measured 6.8) in all of these states and with two-handed weapons.

Known limits: NOT verified in Studio. The margins are smaller than the error of the weapon model (0.42), so they prove "not cut on
the model", not a gap on real avatars. A block with a two-handed weapon takes the left hand off the haft, and the haft then
reaches up to 0.25 studs into the disc. The forearm box may overlap the chest box (the arm itself is not checked against the
body). Only the WoodenShield disc is modelled; swings while running and the run cycle's own torso and legs are not checked.

### Guard evidence

Evidence: `tests/shared/RaceGuardCases.luau` (Lune, the offline model of `WeaponGripCases`, the real client scripts with
fakes), STANDING only. Asserted for all 36 race and weapon guards, for the Orc on the default body and on its body scales:

- Guard: the weapon stays at least 0.72 above the ground and 0.42 from torso, thighs and head, the left hand at most 0.25
  off the haft.
- From the guard into the wind-up and back (every combo step): the weapon does not pass through torso, thighs, head or
  ground. The margin is small: frozen limits body 0.2 and head 0.05; ground 0.6, or for a strike that is lower itself its
  lowest point minus 0.05 (measured 0.02 for the longest axe in axe_1).
- Strike (TrailOn to TrailOff): only the weapon above the ground (limit 0.05, Orc body scales 0.15; measured 0.057 and 0.186,
  axe_1) and the left hand on the haft (table). Strike clearance from body and head is NOT checked here.
- Pops, per 1/60 s frame from the start until the fade-out is over, race lean included: no joint turns more than 60 degrees;
  the weapon rolls at most 45 degrees about its blade axis and turns less than 90 in total. Measured maxima: roll 44.7 (Elf
  axe_2), total 62.3 (Dwarf axe_2). The unguarded axe_2 rolls 45.6 in frame 3; that swing is not part of this gate.

| Left hand off the haft: limit (measured) | Hand-over | Strike |
| --- | --- | --- |
| Human, Elf, Dwarf | 0.3 (0.26) | 0.1 (0.06) |
| Orc, default body | 0.5 (0.48) | 0.1 (0.06) |
| Orc, body scales | 0.53 (0.51) | 0.5 (0.49) |

Known limits: NOT verified in Studio (look, feel, remote players, real meshes and armour). At the Orc body scales the left hand
is visibly off the haft, also in the untouched strike keys. The Dwarf hides a short weapon behind its body when seen from
behind. Not checked: running, crouching, other avatar proportions, arms against the body or weapon, frames that are not
aligned to 1/60 s; a worn shield is checked in `ShieldPoseCases`. The cases of `RaceGuardCases` use the idle legs; the combat legs
are checked in `LegStanceCases`.

## Strafe hips

The character faces the camera and the stock Animate script only plays forward cycles, so walking sideways looked like walking
forward. `src/client/EldoriaStrafe.client.luau` turns the hips and legs toward the travel, for the own and all other players,
and leaves the chest on the aim. The cycle stays Animate's, only its direction changes in a backpedal. Presentation only. Pure
rules: `src/shared/Eldoria/StrafeYaw.luau`.

- Yaw from the root velocity in root space (right = +x, positive yaw = left): along the travel, at most 55 degrees, so a
  forward diagonal gets 45 and pure sideways 55. It fades in from 1 to 3 studs/s and moves by at most 360 degrees per second.
- Travel counts as backward beyond 110 degrees from forward and as sideways again below 100, so strafing along the boundary
  does not flip the hips.
- Backpedal, own character only: before each animation step (`RunService.PreAnimation`) Animate's playing `WalkAnim` and
  `RunAnim` tracks with a positive speed get `AdjustSpeed(-math.abs(Speed))`. Only a wrong sign is written, because
  `AdjustSpeed` replicates. Animate sets a positive speed again only when the walking speed changes. The positive sign comes back when the travel is
  no longer backward, at a stop, in a full crouch, roll or the air, at death, and when the layer or the script ends:
  Animate reuses its tracks, so one left negative could stay so. `Animate` itself is not edited.
- Back-diagonals, every character: the hips are mirrored onto the travel line (45 degrees at a diagonal) only while a walk or run
  track of that character has `Speed < 0`, else yaw 0. Replicated tracks are also found by the asset id of `Animate`.
- Twist: at most 75 degrees between chest and hips once settled. The chest twist is the yaw of the Waist value below layer
  107, taken from the frame before (`watch` of the writer, also while standing). It makes the wanted yaw smaller, before the
  rate limit, and never turns it over. A swing that turns the chest faster than 360 degrees per second passes 75 briefly, and a
  chest that is turned further than 75 by itself stays so.
- Layer 107 on Root and Waist, both or neither (one skip condition; no Waist joint, no yaw). The Root turns about its own
  place: `R' = position(R) * yaw * rotation(R)`. The Waist becomes `D^-1 * R'^-1 * R * D * W`, `D = Root.C1^-1 * Waist.C0`, so
  the chest keeps position and rotation for every R. `R'` is what THIS layer gave the Root, not the finished Root: the
  pelvis height of layer 110 must still reach the chest. Swings, shield, head and bow therefore do not change. `BowIK` reads the
  Animator's Root (`animated`), which is right for the same reason.
- Off, with the same rate, in the air (`MovementPose.stepAir`), while seated, climbing or swimming, and as far as another layer
  holds the legs: `CharacterJointWriter:legs()` gives the weight of crouch and combat stance, 1 in a roll.
- The layer stays while the character lives, because no event reports the velocity of other players; standing or running
  straight it writes nothing.

Evidence: `tests/shared/StrafeYawCases.luau` (Lune; the real strafe, movement, guard, bow, swing and writer scripts, played with
and without the strafe script): from the chest up nothing differs by more than 0.0001 (studs or matrix entry) over a tilted run
cycle, the stance and crouch transitions, every one-handed and directional swing, one two-handed set and the fitted bow draw on
the measured bodies. The hips turn at most 6 degrees per 1/60 s frame. Backpedal, twist limit, respawn, streaming and script end run
against fake tracks.

Studio, own character, before the backpedal and the twist limit existed (foot slip = slide of the planted foot per distance
travelled): forward diagonals good, pure sideways slip 0.6, straight back 1.9 (moonwalk), chest to hips up to 107 degrees on the bad
side of a guard. A separate spike with reversed tracks gave slip 0.15 straight back, and the speed reached the server.

Known limits:

- NOT verified in Studio: the backpedal, the mirrored back-diagonals and the twist limit of this code, and remote players at all.
- Open until Studio: whether a reversed track keeps looping (Animate restarts its cycle at the end of a loop), and whether other
  clients see `Speed < 0`. If they do not, remote back-diagonals keep yaw 0.
- At pure sideways 35 degrees between hips and travel are left. On the side where the twist limit acts it is more, and the feet
  slip more: with a chest turned 52 degrees away the hips get 23 and 67 degrees are left, slip about 0.9 (estimated as the
  sine of the rest, which fits the measured 0.6).
- In the first frames of a roll the tuck takes over the Waist while the yaw still runs out, so the chest turns a little.
- A remote player who dies while strafing: the death ragdoll clears the local Root offset, so the pelvis turns by the
  strafe yaw (up to 55 degrees) in one frame, until the owner's root part arrives. Not seen in Studio.
- Disabling the script (`Enabled = false`) instead of destroying it cuts its connections without a clean-up.

## Death ragdoll (players)

A dying player collapses from the pose it is in (standing, crouched, mid-roll) as a physics ragdoll. No animation
assets, no gameplay change: loot, death drop and respawn stay in `hookDeath` and do not depend on handler order.

- Rules: `src/shared/Eldoria/DeathRagdoll.luau`. Only the 15 R15 parts and their joints are changed (whitelist). The 14
  AnimationConstraints except `Root` are disabled, the body's own BallSocketConstraints hold the limbs, the 15 parts
  collide, the root part and held Tool parts do not, and linear speed is capped at 40 studs/s. Race outfit and
  armor parts are untouched. R6, Motor6D rigs, a missing part or a missing/disabled ball socket: nothing is changed.
- Server (`EldoriaDeathRagdoll.server.luau`): `BreakJointsOnDeath = false` and the rules above on `Humanoid.Died`; it
  replicates to everyone, including characters that existed before the script started.
- Client (`EldoriaDeathRagdoll.client.luau`): `Root` has no ball socket and stays enabled, but crouch and roll drive its
  Transform. The owner releases the limbs, sets `Root.Transform` to identity and moves `HumanoidRootPart` to
  `pelvis * C1 * C0^-1`, so the pelvis stays where it was. Other clients only clear their local `Root` offset.
- `applyRace` returns early for a dead Humanoid, and again after the description yield: no refill, no rebuild.
- Known limits: other clients clear the `Root` offset before the owner's moved root part arrives, so a crouched or
  rolling remote body can jump by that offset for about one round trip. A character that dies while
  `ApplyDescriptionResetAsync` is running may get new, enabled joints and then does not go limp.

Evidence: `tests/shared/DeathRagdollCases.luau` (Lune, fake rigs) and the dead-character case in
`CharacterJointWriterCases`. A server-side Studio spike with the same property changes collapsed and lay stable within
1 s. NOT verified in Studio with this code: the two scripts, the owner hand-over while crouched or mid-roll, how it looks
to a second player, race bodies and armor, slopes and walls, respawn afterwards.

## Authority: hitDelay, not the marker

`hitDelay` in `MeleeAnimations` is the single authority for WHEN `CombatSwing` is sent (swing start plus
`hitDelay`). KeyframeMarkers are only presentation signals for the weapon trail (`TrailMarkers.luau`):
`TrailOn` (start of the strike) switches it on, `Hit` (contact) also switches it on (idempotent; fallback for
older sequences that only have `Hit`/`End`), `TrailOff` (end of the follow-through), `End` (last keyframe) and
the track stopping switch it off. Marker timing never triggers a send. Keep `hitDelay` at or below about
0.15 s; the `Hit` marker sits exactly at `hitDelay` (enforced by `MeleePoseData.validate`) so look and send
agree.

The trail itself is a narrow coloured streak (muted steel, half transparent, 0.12 s) over the outer blade only:
`TrailMarkers.bladeSpan` ends it at the tip and makes it min(35% of the blade-axis length, 1.0 stud) wide.
Not verified in Studio.

## Cooldown rules

The server drops a swing silently when it arrives earlier than the previous accepted one plus the cooldown of the
weapon that swung THEN (no `CombatResult`); the weapon held now does not matter. Cooldowns: dagger 0.45 s, sword 0.6,
axe 0.7, spear 0.85, hammer 0.95, tools without their own value 0.6 (docs/WEAPON-ITEMS.md). `MeleeCombo` therefore
gates on SEND time and stores the earliest next send at the send itself: `readyAt = sendAt + cooldown + 0.05` with the
item's `weaponCooldown`. After a hammer swing a dagger waits for the hammer. A step with a shorter `hitDelay` than the previous one cannot undercut
this. A click up to 0.40 s early is buffered and fires when ready; further early clicks are ignored; unequip,
death or character removal cancels the buffer and a pending send. The combo advances only on accepted swings
and restarts after `resetAfter` (1.2 s sword, axe, spear and dagger, 1.3 s hammer) idle. That time counts from the last
swing start, so slow weapons have a short combo window once they are ready: about 0.3 s for the hammer (ready after
1.0 s) and the spear (0.9 s of 1.2 s). A track longer than `min(duration, cooldown)` is sped up so it never
outlasts the cooldown (`MeleeCombo.playbackSpeed`; track length is used only once loaded, else `duration`).

## Authoring

- R15 rig, priority `Action`, not looped. Names: `sword_1..3`, `axe_1..2`, `hammer_1..2`, `spear_1..3`, `dagger_1..3` (builder output).
- Markers: `TrailOn` at the start of the strike, `Hit` at contact (== `hitDelay`), `TrailOff` at the end of
  the follow-through, `End` at the last keyframe; each at a keyframe time.
- Length at most the step `duration` (0.5/0.5/0.55 sword, 0.55/0.55 axe, 0.58/0.58 hammer, 0.40/0.40/0.45 dagger), below 0.6 s and at most the cooldown of the weapon (0.45 s dagger; tested over all rows).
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
   `MeleeAnimations` and creates `ServerStorage.MeleePoseSequences` (`sword_1..3`, `axe_1..2`, `hammer_1..2`, `spear_1..3`, `dagger_1..3`) with
   KeyframeMarker instances; `toAnimSaves(rig)` copies them into the rig's `AnimSaves`. Optional in a playtest:
   `preview(name, rig)` and `probe(name, rig, times)` (engine joint `Transform` (AnimationConstraint on R15 players, Motor6D fallback) vs the sampler, C0/C1 identity
   check). The `AnimSaves` route into the Animation Editor is expected, not yet observed.
3. In the Animation Editor open each sequence, check the markers, and publish it ("Publish to Roblox" / "Save to
   Roblox") under the game's owner account.
4. Verify after publish that `Hit`, `TrailOn`, `TrailOff` and `End` exist and the length matches (Animation
   Editor or the builder's `checkPublished(id)`).
5. Set `animationId` in `MeleeAnimations.luau` only after a loaded track reports `Length > 0` for that id in a
   playtest, ideally also on a second client (an unauthorized id plays nothing and is not detected).
- Register ids by editing `animationId` of the step in `MeleeAnimations.weapons` (read per swing).
  An empty id on a `procedural` step plays the procedural swing and keeps `hitDelay`; an empty id on a step without it means default `toolslash`, `hitDelay` 0 and immediate send. A non-empty id keeps its `hitDelay`. If `LoadAnimation` throws, that swing falls back to the default slash but still uses the configured `hitDelay`. `LoadAnimation` does not throw for a bad or unauthorized id: the track then plays nothing, no slash is shown and the send is still delayed by `hitDelay` (not detected, known limitation).
- Every `CombatSwing` the client sends (also non-animated tools such as the pickaxe) is recorded in the shared gate, because the server cooldown is per player across all tools.
- The own spear throw (`X`, Studio only) locks melee: while the client-local character attribute `EldoriaThrowing` is true, `EldoriaCombat` starts no swing and drops a buffered click, as for `EldoriaBlocking` and `EldoriaActionLockUntil`.
  `CombatResult` with source `throw` that is `ok` or `not_thrown` is recorded in the same gate with the 1.5 s of the throw. See [RANGED-ANIMATION.md](RANGED-ANIMATION.md) section 15.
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

The visual look of the trail, the `MeleePoseData` poses (tuned once in Studio from still images, see the Studio round below; the builder, `AnimSaves` import, publish,
marker survival after publish and the committed `probe` function itself were never run in Studio; the C0/C1 identity and the engine-Transform-equals-sampler result were measured in earlier scratch runs with ad-hoc scripts, not with the committed builder, and are not recorded as output files), the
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
game's own `EldoriaGrantItem` (BindableFunction, all or nothing since G2b-2b-2) and `EldoriaEquipTool` bridges); raw `CombatSwing` probes at 0.2 s spacing show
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

`PROCEDURAL` flag (server and client, default `false`, asserted equal): run without `MeleeHarness` (no id
injection, the server asserts 0 ids). The client snapshots the keyed joint Transforms before each click series; the
server asserts a deviation of at least 10 deg during the swings and at most 8 deg after the settle time.
Send/cooldown, `CombatResult`, damage and never-dropped assertions are unchanged; the Action-track assertions
(placeholder tracks, P3 hitstop restored) run only in animated mode. The SUMMARY adds `anim=procedural|animated`.
Procedural mode ran in Studio (see Studio round on the merged build); the restore threshold was raised from 8 to 25 deg from measured idle-animation sway, and that committed combination (4 asserted joints + 25 deg) was first run in Studio during the held-weapon work (f6ef170, 625d086, f0a91c9; scratch place, PROCEDURAL = true, the committed 4 joints + 25 deg, two scratch-only harness edits): pass=105 fail=0.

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

## Studio round on the merged build (procedural driver, observed 2026-12-20/21)

Observed in the Studio session of this branch, in scratch places built from the worktree (grip -50 deg on the
prototype tools, blade weld fix, the real `MeleePoseDriver` and `MeleeAnimator`), one player, placeholder/procedural
tools, `tool:Activate()` instead of a real mouse. Only what was observed is listed.

Driver behaviour:

- Standing swing: the keyed joints deviated up to 62 deg from the baseline; the right-arm joints were back at
  0.0 deg about 0.1 s after `End`.
- Walking swing: the walk cycle was not frozen (Root, hip and knee Transforms kept varying; `LowerTorso` is skipped).
- Unequip mid-swing: restored within one frame (100 deg to 1 deg).
- Death mid-swing: no error; respawn and re-equip worked.
- The Animator rewrites idle joints every frame (junk written into 5 joints was replaced before the next
  `PreAnimation`). The Animator-then-driver order INSIDE a swing could not be isolated.
- 20 consecutive swings: `RightShoulder`, `RightElbow` and `RightWrist` at exactly 0.0 deg afterwards, the other
  joints 0.4-1.5 deg (idle noise, no accumulation).
- Trail on at 0.083 s and off at 0.265 s for `sword_1` (markers at 0.07 / 0.25): the markers fire one frame late.
- Hitstop is a no-op for procedural swings (tracks=0, no error). Fade-in weights were observed.

Integration scenario in procedural mode (SUMMARY lines verbatim):

```
procedural run 1: [IT] SUMMARY pass=103 fail=2 mode=strict anim=procedural minServerGap=0.616
procedural run 2: [IT] SUMMARY pass=101 fail=4 mode=strict anim=procedural minServerGap=0.616
procedural run 3: [IT] SUMMARY pass=102 fail=3 mode=strict anim=procedural minServerGap=0.601
animated regression: [IT] SUMMARY pass=105 fail=0 mode=strict anim=animated minServerGap=0.616
```

Run 3 used a scratch copy with Neck, LeftShoulder and LeftElbow removed from `POSE_JOINTS`. The FAIL labels per run
were NOT all recorded verbatim. Runs 1 and 2 failed the 8 deg 'back near baseline' check (residuals about 40 and
58 deg, matching the stock Animate idle2 'look around': Neck 40-59 deg, LeftShoulder 22 deg); that attribution is a
strong inference, not proven for every failing check. Run 3 failed 'OldSword spam series Waist 18 deg after settle'
(cause unproven) and the dropped-swing accepted-count and never-dropped checks: one buffered StoneAxe swing was
dropped (accepted=1, the known buffered-gap margin of about 32 ms); this is not shown to be caused by the driver,
the other 3 runs had no drops. Measured basis for the new threshold: idle noise 3-4 deg, idle2 moves Neck up to
59 deg, LeftShoulder 22 deg, Waist up to 11 deg; right-arm joints returned to exactly 0.0 deg in the standalone
driver tests. The committed tool combination (asserted joints `RightShoulder`, `RightElbow`, `RightWrist`, `Waist`,
restore threshold 25 deg, the 10 deg 'moved' check unchanged) was first run in Studio during the held-weapon work (f6ef170, 625d086, f0a91c9; scratch place, PROCEDURAL = true, the committed 4 joints + 25 deg, two scratch-only harness edits): pass=105 fail=0. Restore of Neck/LeftShoulder/LeftElbow
is no longer asserted (coverage loss); their deviation is only logged as INFO lines.

Visual results (still images):

- Contact blade pitch measured before tuning +52 / +54 / +20 / +15 / +37 deg (sword_1, sword_2, sword_3, axe_1,
  axe_2) versus target 0 / 0 / -35 / -35 / 0; after tuning +6 / +6 / -35 / -35 / 0.
- sword_3: lowest tip 1.4 studs above ground. The axe's left hand stays on the handle axis.
- OPEN finding: the axe butt overlaps belly/thigh at contact (grip at tool centre, handle 1x1x4). An experiment with
  `Grip = CFrame.new(0, 0, 1.3) * CFrame.Angles(-50 deg, 0, 0)` moved the butt about 1.1 studs forward, but the tip was then only
  about 0.5 above ground and the left hand ended past the butt. Server code unchanged in that round. Since then:
  the -70 deg `WeaponGrips` grip with `gripPosZ = 1.0` was measured with the head about 1.35 studs below the
  ground at axe_1 contact and the butt clipping the right thigh; replaced by the smaller prototype axe and the axe_1
  retune (see Held-weapon grip, Axe); measured once at 625d086 (see "Studio verification at 625d086").
- Measured on the -70 deg grip BEFORE the edge twist and the axe change: sword edge (Handle X) 86.7 deg from forward
  at idle; edge-vs-tip-velocity at contact 8.2 / 19.0 / 76.8 deg (sword_1/2/3, sword_3 chop strikes flat); sword_3
  tip about 0.5 studs below the ground at contact; axe_1 head about 1.35 below the ground at contact.
- `Humanoid.MoveDirection` is 0 under `Humanoid:MoveTo` (click-to-move): measured (the character moved 16 studs/s
  while it read 0); keyboard/thumbstick movement read 1. Known limit: `LowerTorso` would be written while
  MoveTo-moving. No velocity/RootPart skip was added (untested, cosmetic; pinned in `tests/shared/MeleeDriverCases.luau`).
- Client-written Transforms are not replicated; other clients re-simulate the swing (see Replication above).

Limits: stills are single instants and the swing speed was never reviewed visually; day/night changed the lighting
between shots; Studio loopback latency of about 0.15 s each way (unknown cause) distorts hit timing; procedural tools,
`tool:Activate()`, one player. The sword_2 and axe_2 windups, torso keys and left-arm placement beyond the axe check
were not iterated.

## Dagger (presentation data only)

Added: `WeaponGrips.byType.dagger`, `MeleePoseData.animations.dagger` (3 steps) and `MeleeAnimations.weapons.dagger`.
`ItemData` now has 20 placeholder dagger items (`WeaponDefs`, docs/WEAPON-ITEMS.md), no model yet (prototype build), with drops and chest loot; the pose data applies to them.

- Grip: `gripPitchDeg -70`, `gripPosX/Y/Z 0` (same pitch as the sword; short blade, the code-mesh path ignores posZ).
- Design: low crouching stance (UpperTorso rx -10..-20, LowerTorso y >= -0.10 and z >= -0.40; legs are not keyed, so
  they stay at rest at start and end). Right-hand keys carry rx only (no ry/rz), so the blade does not roll. Left arm =
  literal copies of the sword balance keys (steps 1 and 3: sword_1, step 2: sword_2). Short tight wind-ups.
- Steps (hitDelay / duration / markers TrailOn, Hit, TrailOff, End):
  1. `dagger_1` forward stab: 0.10 / 0.40; 0.06, 0.10, 0.22, 0.40. Right arm shoulder/elbow/hand rx wind-up
     35/60/-70, contact 70/10/-60, overshoot 78/5/-55, settle 60/25/-45.
  2. `dagger_2` short diagonal slash: 0.10 / 0.40; 0.06, 0.10, 0.22, 0.40. Wind-up 100/60/-65 (arm ry -25, torso
     ry -25), contact 80/20/-60 (arm ry 5, torso ry 8), overshoot 72/25/-55, settle 70/25/-40.
  3. `dagger_3` lunging stab: 0.12 / 0.45; 0.07, 0.12, 0.26, 0.45. Wind-up 30/65/-70, contact 80/8/-55 (LowerTorso
     y -0.10, z -0.40, UpperTorso rx -20), overshoot 86/5/-50, settle 70/20/-40.
- First segments are CubicV2 Out; the largest hand delta (70 deg in 0.06/0.07 s) stays inside the pop-guard bound
  (72 / 84 deg); all later segments are far below their bounds.
- Cadence: the 0.45 s dagger cooldown and `MeleeCombo` (`readyAt = sendAt + 0.45 + 0.05`) set the cadence: 0.50 s
  between sends. The 0.40-0.45 s swings fit unscaled, with 0.07 to 0.10 s left before the next one can start, so there is
  hardly a ready hold between fast swings (the 0.08 s fade-out after `dagger_3` is cut slightly short). How this looks is UNVERIFIED in Studio.
- Offline FK (`tests/shared/WeaponGripCases.luau`, assumed 0.9-stud blade, tip at part-local -Z, hand grip at the
  Handle origin): at each Hit marker the blade is 16.6 / 18.5 / 10.6 deg off forward at elevation -14 / +8 / -7 deg;
  nearest torso/head box 2.02 / 2.07 / 2.09 studs at the tip (test threshold 0.5); handle roll 4.8 / 23.4 / 4.8 deg per frame
  (limit 45). The cones in the test are stated from intent (stabs within 25 deg, slash within 45 deg), not read off
  the data.

NOT verified: no Studio visual verification of any dagger swing (nothing was run in Studio, so no motion feel, no
real-time look, no trail); no dagger model, no `ItemData` item or prototype tool exists (the grip is untested on a real
Handle); no balance (damage, cooldown, range) was touched or reviewed; hand/forearm and body clearance exists only as
offline FK against approximate R15 boxes (the torso-box thresholds are not Studio-calibrated for these keys); the
pose builder (KeyframeSequence output) was not run for the dagger steps.

## v3 longsword, code mesh path

INTERIM. `makeToolInstance` builds the IronSword visual from the uploaded Blender longsword v3 when the server has
preloaded it. Precedence: Approved Studio template (`VisualAssets.GetWeapon`) > code mesh > prototype. The ledger gate
and the duplicate check run first; `CodeWeapons.get` is non-yielding and returns a fresh clone or nil. The preload is
called once from the composition root, returns immediately (work in `task.spawn`), makes one attempt with a 15 s timeout
and discards a result that arrives after the timeout. A MeshSize outside 2 % of the raw size per axis counts as failure.
Tools created before the preload finishes or after a failure use the prototype parts. The code-mesh tool has attribute
`EldoriaVisualStatus = "CodeMesh"`, Handle = the mesh (Massless, no collision, no Blade/Guard children; the client
animator falls back to the Handle), and `Grip = CFrame.new(0, 0, gripPosZ) * Rx(WeaponGrips sword pitch)`, the pitch
always read from `WeaponGrips`.

Measured facts (Studio, read only, `InsertService:LoadAsset` of Model 70744798453707, MeshPart MeshId
`rbxassetid://140629651417842`): raw MeshSize 9.5 x 44.781 x 131.5 (28x too big for studs), scaled Size
0.339 x 1.599 x 4.696, tip at part-local -Z, flats face X, guard and edge axis Y, grip point (0, 0, +1.491) from the
centre (PivotOffset z 41.75 raw), no extra rotation, 2945 vertices.

Box-proxy Studio numbers (one run on 2026-12-21 in a PlaceId-0 scratch place, harness recovered from the f0a91c9 round, control reproduced the f0a91c9 numbers; raw logs were kept only in the local scratchpad and are not committed; boxes approximate the mesh): sword_3
pommel to torso 0.50 studs (prototype 0.62), sword_1 pommel to UpperTorso 0.34, blade 1.04 above terrain, no
penetration.

PR 79's Studio evidence covers the PROTOTYPE geometry only, not this mesh.

NOT verified: live permission of the asset for the Eldoria experience (the owner's account upload was only loaded in
test places); replication to clients and the mesh colour/texture; the `Activate` path with this Handle; motion feel;
exact clearances (box proxy only); that `CreateMeshPartAsync` succeeds in a live server. Runs in a place with PlaceId 0
prove none of live permission or replication. Tests: `tests/shared/CodeWeaponVisualCases.luau` (fakes and source pins
only, no engine).

## Swing path log

The client prints ONE diagnostic line per character, and again only when the path category changes (never per
combo step, never per frame; the weapon type is not part of the change key):

```
[Eldoria] melee swing path: <category> <weaponType> | poseRev=<n> | visual=<EldoriaVisualStatus or none> | gripPitch=<deg or none>
```

- `category` is `procedural`, `authored-track` or `default-slash (<reason>)`.
- `poseRev` is `MeleePoseData.POSE_REV`. A test pins it to a checksum of the sword, axe, hammer, dagger, spear and staff pose
  data; editing that data fails the test until `POSE_REV` is bumped and the checksum updated. `swordDirectional` swings
  show `DirectionalPoseData.POSE_REV`, pinned the same way.
- `visual` is the tool attribute `EldoriaVisualStatus`, `gripPitch` the rotation about X of `Tool.Grip` in degrees.
- Reasons of a default slash: `no-animator-module` (MeleeAnimator did not load), `no-writer` (no joint writer),
  `no-pose-data` (step without pose data), `joint-missing:<part>` (first missing required part), `layer-refused`
  (the writer returned no layer), `swing-false` (the animator returned false without its own reason),
  `no-animation-config` (weapon without animation config or procedural step).

How to read it: no such line after a swing click most likely means the place runs stale scripts (code reaches a published
place only through Rojo/Studio sync and publish); it also stays silent when the combat remotes are missing, for blocking or
locked clicks, ranged weapons and tools without `_ItemId`. `procedural` means the writer layer started, not that joints were
written (a throttled or missing Animator writes nothing). The checksum covers sword, axe, hammer, dagger, spear and staff, not the
`*2h` sets. A destroyed writer reports `joint-missing:unknown`. `default-slash (...)` means the procedural swing soft-failed to
Roblox's default slash and names why. Code: `shared/Eldoria/MeleePathReport.luau` (pure), reports from
`MeleeAnimator` (injectable `report` option) and the fallbacks in `EldoriaCombat.client.luau`.

Status: unit-tested with fakes only. NOT verified in Studio.

Known limit of the remote swing: after a character streams in again, a counter that changed while it was away may play one stale swing. Not verified in Studio.
