# Race locomotion (BB-058)

Per-race movement character for Human, Elf, Dwarf and Orc: idle, walk, run, jump, landing and melee style.
Status: PR1 (data `RaceMotion.luau`, server-side per-race jump power) and PR2b of #68 (weapon-drawn guard per race and the
race lean of swings, Lune-tested, not seen in Studio). Idle, walk, run and landing have no client animation yet. Studio
evidence is limited to the jump measurement below.

## Purpose and scope

- Make the four playable races read differently in motion without new skeletons (players stay R15).
- PR1 (this change): pure tuning data `src/shared/Eldoria/RaceMotion.luau` plus its validator and tests; a per-race
  `JumpMult` in `RaceData` applied on the server through the existing Layer 6 Movement path (Humanoid attribute
  `EldoriaJumpMult`, read only by the vendor helper `desiredJumpPower`).
- Not in PR1: any client script, the Animate script, animation uploads, mobs, hit reactions, swing playback speed.
- Gameplay stays server-authoritative. Nothing here changes damage, health, cooldowns or loot (ADR-0005). The motion
  profiles are presentation parameters only; `JumpMult` is the one gameplay-relevant number and it lives in
  `RaceData`, validated and clamped on the server.

## Sourced facts vs own synthesis

| Sourced (external) | Own synthesis (unverified) |
| --- | --- |
| The Fellowship of the Ring production notes describe distinct stunt-fighting styles per race. | Every number in `RaceMotion.luau` and every `JumpMult`. |
| Tolkien Gateway: elves are light of foot; dwarves are stout and hardy. | The mapping from those descriptions to bob, stride, lean, landing depth and swing amplitude. |
| Roblox DevForum (community-sourced, not official): the default Animate script scales playback speed with `walkSpeed / 16`. | All signature-move ideas, the PR2 ownership rule and the PR3 plan below. |

The values are starting guesses. They have not been seen on a character, measured or playtested.

## Design table

Values are multipliers relative to Human (1.0) unless noted. `lean` is degrees, positive forward.

| Aspect | Human | Elf | Dwarf | Orc |
| --- | --- | --- | --- | --- |
| Idle | neutral, spine 0 | upright, stance 0.9 | wide stance 1.4 | hunched spine 12 deg, long arm hang 1.4 |
| Walk | all 1.0, lean 0 | cadence 0.9, stride 1.1, bob 0.5, arm swing 0.6, lean 2 | cadence 1.15, stride 0.8, bob 1.2, arm swing 1.3, lean -2 | cadence 0.95, bob 1.2, arm swing 1.4, lean 9 |
| Run | lean 15 | cadence 1.0, bob 0.6, arm swing 0.7, lean 12 | cadence 1.3, bob 1.3, arm swing 1.3, lean 10 | cadence 0.95, bob 1.1, arm swing 1.4, lean 20 |
| Jump (server, `JumpMult`) | 1.0 -> 50 | 1.15 -> 57.5 | 0.85 -> 42.5 | 0.95 -> 47.5 |
| Land | crouch 1.0, recover 0.2 s | crouch 0.3, recover 0.15 s | crouch 1.2, recover 0.3 s | crouch 1.5, recover 0.4 s |
| Melee style (not consumed) | swing amplitude 1.0 | 0.9 (light, precise) | 0.85 (short, chopping) | 1.2 (wide, heavy) |
| Follow-through lean / twist, degrees (`followLeanDeg`, `followTwistDeg`) | 0 / 0 | -5 / 5 | 7 / -4 | 9 / 11 |
| Weapon guard | upright, weapon forward, off-hand forward; sword beside the head | upright, side-on, blade light; sword raised high | bent low, weapon close | hunched, wide, weapon raised |
| Combat legs (standing, weapon drawn) | one foot ahead | narrow, rear foot turned side-on | wide, square, low | wide, long, low, rear heel up |
| Guard with shield (one-handed) | shield forward | light, beside the body | hunched behind it | shield to the side, weapon high |
| Bow ready (held, not drawn) | bow low in front | upright, side-on, bow vertical | bent low, arms close | hunched, arms wide |
| Crossbow ready | across the hip, muzzle low | muzzle up | level at the belly | slung low |
| Hit reaction (future) | not designed | not designed | not designed | not designed |

Jump values are JumpPower at the shipped base 50 before any clamp (factor clamp 0.5..1.2, so at most 60).

## Signature-move ideas

Joint-offset-cheap (a few Motor6D transform offsets on the upper body, no new animation asset):

- Elf: soft landing (small crouch), slightly raised chin and long stride walk.
- Dwarf: arms-crossed idle, hard-landing crouch, short quick steps.
- Orc: hunched idle, long hanging arms, chest beat (arm offsets over time), heavy stomp landing crouch.
- Human: sword-resting idle (weapon on the shoulder).

Needs a real animation (authored keyframes, PR3 uploads):

- Elf: backflip dodge, one-hand-nock running shot.
- Dwarf: low axe sweep.
- Orc: roar (full body and jaw), heavy stomp landing with ground effect.
- Human: roll dodge, parry-riposte.

## PR2 ownership rule (runtime joint writer)

Implemented for the weapon guard and the swing lean as layers 40 (also the bow and crossbow ready stance) and 105 (with a worn shield also 120) of `CharacterJointWriter` (see
[MELEE-ANIMATION](MELEE-ANIMATION.md), Race guard); idle, walk, run and landing offsets are still planned. The original rule:
there must be ONE shared joint writer on the client: the Animator pose first, then the
race additive offset, then the melee pose on top, in one `PreSimulation` connection, upper body only. No Root or
leg offsets (feet sink into the floor). The current `MeleeAnimator` detects a foreign write by
`current ~= entry.lastWritten`; with two independent writers on the same Motor6D that detection breaks (each treats the
other's write as an external change). So the race offset must be folded into the melee writer's pipeline, not added as a
second writer. Clean-up on respawn, despawn and disconnect is required (ADR-0008, QR-022).

Explicit exception to "no Root or leg offsets": the crouch and the dodge roll (`EldoriaMovementPose`, implemented) do write Root and legs, because they compensate for the feet: the crouch blends
the legs toward an absolute pose (not additive over the idle), derives the root drop from the measured leg lengths
and puts the feet on the floor by two-bone IK (Lune only; the deeper crouch and its sneak walk are not seen in Studio), the roll fits the lowest body point to the ground. They
are layers on the shared `CharacterJointWriter`, not a second writer.

Second exception, race-specific: the combat legs (`RaceGuard.stances`). They are no offsets on Root or legs either, but foot
targets for the same IK solve and the same layer (110) as the crouch, which lowers the pelvis to match, so the feet stay on
the floor. They show only while a race guard shows and the character stands still on the ground.

Third exception, for every race: the strafe hips (layer 107) turn the Root toward the travel and take the turn out again at the
Waist. A yaw does not change the pelvis height, so the feet do not sink. The rule stays in force for
every additive race offset (idle, walk, run, landing). See [MELEE-ANIMATION](MELEE-ANIMATION.md), section Crouch and roll layers.

## PR3 note (uploaded animations)

Planned, not implemented. Swap the Animate animation ids inside `applyRace` after `ApplyDescriptionResetAsync`.
Test `AvatarAnimationRules` precedence in `Eldoria-original.rbxl` first. Swapping ids on a live character is
unverified. Uploads go to a disposable test place only; rights and moderation are recorded in the asset catalog
(ADR-0012).

## Open questions

- Does `AdjustSpeed` apply before or after `Play` for the playback-speed scaling?
- Orc body scale versus walk playback speed: does the larger body need a slower cadence than `cadenceMult` suggests?
- Does the Animate script exist in the live place (not checked)?
- Are the numbers right? Nobody has seen them on a character.

## Status

| Item | State |
| --- | --- |
| `RaceMotion.luau` data, `getProfile`, `validate` | implemented; Lune tests pass |
| `RaceData.JumpMult` + `EldoriaJumpMult` attribute + vendor `desiredJumpPower` | implemented; Lune tests and source guards pass |
| Weapon-drawn guard per race (`RaceGuard.luau`, `EldoriaRaceGuard.client.luau`) and swing lean (`RaceMotion.swingOffset`) | implemented (#68 PR2b); Lune tests pass; NOT verified in Studio |
| Combat legs per race (`RaceGuard.stances`, solved in `MovementPose.solveCrouch`) | implemented; Lune tests pass; NOT verified in Studio |
| Shield arm and shield block per race (`RaceGuard.shields`, `RaceGuard.blocks`, `ShieldWatch.luau`) | implemented; Lune tests pass; NOT verified in Studio. See [MELEE-ANIMATION](MELEE-ANIMATION.md), Shield arm and shield block |
| Client use of the idle, walk, run and land profiles (`swingAmplitudeMult` is used by `MeleePoseDriver.sweep`) | NOT implemented |
| Animate swap, uploaded animations, mobs, hit reactions, swing timeScale | NOT implemented |
| Anything verified in Studio | PARTIAL: Jump readback and standing jump heights were observed at commit 0ae9524 in a scratch place (Human 7.27, Elf 9.59, Dwarf 5.27, Orc 6.56 studs, mean of 3; ratios 1.32 / 0.725 / 0.903 against JumpPower-squared ratios 1.3225 / 0.7225 / 0.9025). Method: ServerStorage.EldoriaSetRace, not the real SelectRace remote; one player re-assigned per race; standing jumps only. Sprint, Energy, the WalkSpeed/JumpPower readback tolerance and everything else are NOT verified; the tolerance change was not re-measured |
| sys42 BB-058 page and index text | NOT written: needs owner approval of the text (`sys42/method/AGENTS.md` is absent in this checkout) |

## Traceability

- Requirements: FR-001, FR-026 (race choice), FR-030 (server melee), FR-032 (attack communication). FR-026 has no
  delivery issue and no implementation-plan comment yet; the owner must name one before this is checked off.
- Quality: QR-005 (server authority, no client-trusted values), QR-016 (immediate local feedback; PR2), QR-022 (lifecycle clean-up; PR2).
- Decisions: ADR-0004 (modular monolith), ADR-0005 (server boundary), ADR-0006 (data-driven content), ADR-0008
  (engine scheduling), ADR-0011 (presentation prediction only), ADR-0012 (asset provenance), ADR-0015 (tests),
  ADR-0017 (adopted SurvivorCore; one Movement owner).
- Building blocks: BB-014 (race application), BB-035 (animation catalog, target), BB-050 (client melee animation
  controller), BB-053 (Layer 6 movement; gains the jump helper), BB-058 (this slice).
- Migration plan: Layer 6 in [SURVIVORCORE-MIGRATION-PLAN](evaluation/SURVIVORCORE-MIGRATION-PLAN.md).
- Related: [MELEE-ANIMATION](MELEE-ANIMATION.md), [CHARACTER-DESIGN](CHARACTER-DESIGN.md).
