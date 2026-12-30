# Animation pipeline (tools/anim)

Converts licence-gated CC0 humanoid clips into procedural R15 keyframe modules (`src/shared/Eldoria/AnimationClips/*.luau`,
format of `PoseSample`). Presentation only: the server decides nothing here. No clip is uploaded to Roblox
(`robloxAssetId` is nil on purpose; see the header of `src/shared/Eldoria/AnimationRegistry.luau`).

Files: `tools/anim/fetch.py` (sources table, download, checks), `convert.py` (Blender headless retarget),
`profiles/*.json` (skeleton to R15), `assets/animations/jobs.json` (what to convert), `assets/animations/manifest.json`
(generated record), `preview.py` / `preview_all.sh` / `dump_clip.luau` (renders), `tests/` (`py -I tools/anim/tests/run.py`).

## Fetch

    py -I tools/anim/fetch.py kaykit
    py -I tools/anim/fetch.py quaternius-ual1
    py -I tools/anim/fetch.py quaternius-ual2
    py -I tools/anim/fetch.py quaternius-ual2 --archive PATH/TO/archive.zip   # already downloaded bytes

`SOURCES` in `fetch.py` holds per source the expected archive name, size, sha256 and expected licence file. The downloaded
(or `--archive`) bytes must match size and sha256, otherwise the archive is refused before anything is written or extracted;
a new pack version is a reviewed edit of that table. When a page lists several uploads the one with the expected name is
chosen (none or several matches: refused). The licence file of that source INSIDE the archive must state CC0 and no
narrowing term. Output goes to the git-ignored `.cache/anim/<source>/` (`source.json`, `extracted/`). Nothing from an
archive is executed; extraction refuses `..`, absolute paths and symlinks.

## Convert and preview

    mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
        --python tools/anim/convert.py -- [--suggest] [--only harvest.chop,reaction.knockback]
    sh tools/anim/preview_all.sh OUTDIR     # or dump_clip.luau + preview.py per clip

`convert.py` re-checks licence, record, sha256 and the table for every source used, samples the action over the job's
`frameRange` at 30 fps, retargets with the job's profile (world delta against the rest pose, constant rest alignment),
strips root motion, raises the pelvis so no sole is below -0.05 studs (`clamp_root_height`), decimates with a slerp error
tolerance, writes the module and the manifest. `--suggest` prints hand speed per source frame to find the swing range and
the impact frame. `preview.py` renders front and side contact sheets (source mannequin left, R15 block rig right, marker
frame red) from the module as PoseSample reads it; look at them (arms and wrists must not twist) before committing.

## Add a clip

1. Make sure the source is in `fetch.SOURCES` and fetched (or add a row after reviewing licence and bytes).
2. Add a job to `assets/animations/jobs.json`: `source`, `profile`, `file` (relative to the archive root), `clip`,
   `frameRange` (source frames), `category` (`harvest`, `movement`, `combat`, `combo`, `shield`, `enemy`, `reaction` or `attack`), `loop`, `markers` (harvest: `GatheringImpact` and `End`; movement:
   `End` only; combat: `TrailOn`, `Hit`, `TrailOff`, `End` plus a `grip`, see Combat clips; combo: numbered markers, see Gripped UAL2 sword cuts; shield: `End` only, mandatory `weaponType`, no `grip`, no `rmFile`, see Shield clips; enemy: `End`, attacks also `Impact`, see Enemy clips; reaction: `End`, optional `Impact`, no grip; attack: `Impact` + `End` (a recovery `...Rec`: `End` only), no grip, see Reaction and sword clips; source frames, `End` = range end). A loop job (`loop: true`) also needs `rmFile`, see Loop clips.
3. `--suggest` for the range/impact, convert, preview, then add the id to `AnimationRegistry` (clip module, markers) and
   `harvestIds` if it is a harvest kind, update the notices, and raise `EXPECTED_CACHE_FREE` in `tests/run.py` only if you
   added cache-free tests.
4. A new skeleton needs a profile (`parts` bone map, `align` rest directions MEASURED from the rest pose, `pelvis.bone`,
   `impactBones`, `r15Rig`). UAL2 rest was measured: T-pose, arms along -X (right) and +X (left), legs straight down.

## Loop clips and speed

`jobs.json` holds `loopTolerance` (`degrees` 1.0, `studs` 0.02; asserted in `tests/test_pipeline.py`, never widened to make a clip
pass). For a `loop: true` job `convert.py` compares the first and last emitted key: the largest rotation difference of any of
the 15 parts and the LowerTorso position difference must stay inside it. Otherwise the whole run FAILS and nothing is written (all
modules and the manifest are written only after every selected job passed). The seam is recorded in the manifest
(`loopSeamDegrees`, `loopSeamStuds`). `rmFile` names the root-motion twin of the same pack (`UAL1_Standard_RM.glb`): the horizontal
root travel over the job's frame range there, times `positionScale`, divided by the duration is `speedStudsPerSecond` in the manifest
and the `speed` field of the registry entry (a test asserts both agree). The twin must be the same clip with equal duration and
action range, else the run fails. The twin is never converted. Source packs with root motion baked into a clip are not used for poses.

Movement clips (`movement.*`, source `quaternius-ual1`, in-place `UAL1_Standard.glb`, profile `quaternius_ual_to_r15.json`): the UAL1
rest pose was measured with `blender_inspect.py` and is identical to UAL2 (every mapped bone head and tail equal), so the UAL2
profile is shared.

| id | source clip | loop | speed (studs/s) |
| --- | --- | --- | --- |
| movement.idle | Idle_Loop | yes | 0 |
| movement.walk | Walk_Loop | yes | 2.055 |
| movement.jog | Jog_Fwd_Loop | yes | 11.293 |
| movement.sprint | Sprint_Loop | yes | 17.392 |
| movement.jumpStart | Jump_Start | no | - |
| movement.fall | Jump_Loop | yes | 0 |
| movement.land | Jump_Land | no | - |

The speeds are the authored root travel of the source (walk 0.975, jog 5.36, sprint 8.25 m/s) times 2.108 studs per metre; they
are not tuned to Roblox WalkSpeed; `MovementClips` turns them into playback rates. The registry entries use the lowest joint layer
(priority 35, under the race guard 40). They play only with the switch below, see Library movement.

## Combat clips

`combat.*` jobs are one-shots without `rmFile`. Their markers are exactly the names `TrailMarkers.luau` listens to, in the order
TrailOn < Hit < TrailOff <= End (`validate_job`). Melee uses `MeleePoseData`; the sword combo
plays these clips only with the switch below, see Library sword cuts.

Grip: a combat job names a `grip` of its profile (`grips.sword` in `kaykit_medium_to_r15.json`). KayKit hangs the weapon on its own
bone, which is animated against the hand (up to 26 degrees), with the blade at 90 degrees to the hand and the leading edge towards
the fingers. Our Handle rule with the sword pitch of -70 (`WeaponGrips.luau`) tilts the blade 20 degrees (pitch + 90) towards the
fingers. So for these clips the weapon bone drives `RightHand`, turned by the constant `correctionDeg` Rx(+20) in the hand's own
frame; no roll is needed. A test ties the correction to the pitch in `WeaponGrips.luau`: changing that pitch means converting
again. The manifest records the worst error of blade and edge against the source and the largest wrist bend.

Markers come from the retargeted blade (`blade_markers`, printed by `--suggest` in seconds and source frames; a test recomputes them
from the committed modules): the strike is the run of 30 fps samples around the fastest one in which the tip (4.4 studs from the
fist) keeps 15% of its peak speed, TrailOn and TrailOff are its ends, Hit is the sample inside it where the blade points most
forward. `preview.py` draws the blade on both figures (red = forward edge) and adds a top view.

| id | source clip | TrailOn | Hit | TrailOff | End (s) |
| --- | --- | --- | --- | --- | --- |
| combat.chop | Melee_1H_Attack_Chop | 0.5333 | 0.6 | 0.6333 | 1.0667 |
| combat.sliceDiagonal | Melee_1H_Attack_Slice_Diagonal | 0.3333 | 0.4 | 0.4667 | 1 |
| combat.sliceHorizontal | Melee_1H_Attack_Slice_Horizontal | 0.2 | 0.2667 | 0.3667 | 1.3667 |

## Gripped UAL2 sword cuts

`combat.swordRight`, `combat.swordLeft`, `combat.swordOverhead` and `combo.sword` (`UAL2_Standard.glb`) are converted with
`grips.sword` of `quaternius_ual_to_r15.json`. Nothing plays them yet; the three single cuts are prepared for the directional
sword, see Directional library cuts. "Right" and "left" name the side
the cut starts from.

Grip: the UAL2 rig has no weapon bone, so the hand bone `hand_r` itself drives `RightHand`: blade along Blender -Y, leading edge
along -X (the fingers) in the rest pose, with the same constant correction Rx(+20) as KayKit. The manifest records the worst error of
blade and edge against that source direction; the test also checks that the forward edge leads the cut at every hit.

Markers are recomputed from the committed blade motion like those of the other combat clips, with two differences for a job that
has `trailOnShare`: TrailOn is the start of the run above that share of the peak tip speed (TrailOff keeps 15%), because these clips
wind up fast and a share of 15% would start the trail with the wind-up; and the end sample of the strike may be the Hit (the overhead cut stops dead
at contact), TrailOff is then one sample later. TrailOn is never 0 (`validate_job`). The overhead cut uses 0.3, not 0.5: its tip
slows to 31% of the peak in the middle of the swing.

A combo (category `combo`, `validate_combo_job`) names one source frame window per damaging strike in `strikes`. Its markers are flat
and numbered (`TrailOn1`, `Hit1`, `TrailOff1`, `TrailOn2`, ... `End`). The third motion of `Sword_Regular_Combo` (about 1.0 to 1.4 s) is
a spin without damage and has no window and no markers; `Hit3` is the fourth motion, from above.

| id | source clip (source frames) | share | TrailOn | Hit | TrailOff | End (s) |
| --- | --- | --- | --- | --- | --- | --- |
| combat.swordRight | Sword_Regular_A (0-8) | 0.5 | 0.2 | 0.2667 | 0.3 | 0.3333 |
| combat.swordLeft | Sword_Regular_B (0-12.8) | 0.5 | 0.2 | 0.2667 | 0.3 | 0.5333 |
| combat.swordOverhead | Sword_Heavy_Combo (54.4-69.6) | 0.3 | 0.2667 | 0.3667 | 0.4 | 0.6333 |
| combo.sword | Sword_Regular_Combo (0-60.8) | 0.5 | 0.2 / 0.6667 / 1.5 | 0.2667 / 0.7333 / 1.6 | 0.3 / 0.7667 / 1.7 | 2.5333 |

The single cuts end after the strike, without a way back to a guard, so playback must blend out.

## Shield clips

`shield.*` (source `quaternius-ual2`, `UAL2_Standard.glb`, profile `quaternius_ual_to_r15.json`, in place, no `rmFile`): `shield.idle`
(`Idle_Shield_Loop`, loop, frames 0-60) and `shield.hit` (`Shield_OneShot`, one-shot, frames 0-20). Rules in `validate_job`: loop
allowed (needs `loopTolerance`; the seam check is unchanged), no `grip`, markers exactly `End` at the range end, `weaponType`
mandatory. Registry priority `SHIELD_PRIORITY = 90` is PROVISIONAL: the clips are full-body, so a layer over the melee/harvest
poses would override legs and torso; a left-arm mask or a lower layer is decided when playback is wired in. Nothing plays these
clips yet (pipeline data only). Measured left arm: idle holds a guard (upper arm ry -74, rz -64, lower arm ry 74, rz 71, nearly
constant); the one-shot starts from the relaxed arm (ry 0, rz -18), raises the guard to ry -109 at 0.17 s, holds ~0.3 s and lowers
by 0.83 s, so it reads as raise-and-hold block, not a forward bash, and does not start from the idle guard pose.

## Enemy clips

`enemy.*` clips are pipeline data for humanoid enemies; the pipeline does not wire them into the game. The client plays them
on the enemy rigs (`EldoriaEnemyClips`), which exist only with the switch `EldoriaEnemyRigs` ([ENEMY-AI.md](ENEMY-AI.md)):
it **ships off**, and visibility in a published place is **not yet verified**. Non-undead enemies reuse
`movement.idle` and `movement.walk`. Rules (`validate_enemy_job`): no `grip`; loops follow the movement loop rules (`rmFile`,
`loopTolerance`, `End` only); one-shots carry `End`, and an id ending in "attack" must also have `Impact` inside the range.
`Impact` is the sample inside `frameRange` (without the recovery) in which the striking hand is furthest forward (a test recomputes
it): the right hand, unless the job names `strikingHand` (the jab: `LeftHand`). It is a visual cue: damage and its time stay with the server.

UAL2 keeps a swing and its return in two actions, so an enemy one-shot may name a `recovery` (`clip`, `frameRange`) of the same
file. It may also be the rest of the same action, where the hand comes forward again on the way back. It is appended after `frameRange`; the run fails when the two poses do not meet within `loopTolerance`. `End` in
`jobs.json` stays the end of `frameRange`; in the module it is the end of the recovery.

| id | source clip | loop | Impact (s) | End (s) | speed (studs/s) |
| --- | --- | --- | --- | --- | --- |
| enemy.zombieIdle | UAL2 Zombie_Idle_Loop | yes | - | 1.3333 | 0 |
| enemy.zombieWalk | UAL2 Zombie_Walk_Fwd_Loop | yes | - | 1.3333 | 2.213 |
| enemy.zombieAttack | UAL2 Zombie_Scratch | no | 0.6 | 1.8 | - |
| enemy.attack | UAL2 Sword_Regular_A + Sword_Regular_A_Rec | no | 0.2333 | 1.4 | - |
| enemy.hit | UAL1 Hit_Chest | no | - | 0.3333 | - |
| enemy.jabAttack | UAL1 Punch_Jab (left hand) | no | 0.2 | 0.8667 | - |
| enemy.crossAttack | UAL1 Punch_Cross | no | 0.2667 | 1 | - |
| enemy.slashAttack | UAL1 Sword_Attack | no | 0.4333 | 1.5333 | - |
| enemy.hookAttack | UAL2 Melee_Hook | no | 0.2667 | 0.4667 | - |
| enemy.backhandAttack | UAL2 Sword_Regular_B + Sword_Regular_B_Rec | no | 0.2333 | 1.5667 | - |
| enemy.overheadAttack | UAL2 Sword_Regular_C (8-37.6) | no | 0.3333 | 1.2333 | - |
| enemy.smashAttack | UAL2 Sword_Heavy_Combo (52-92.8) | no | 0.4333 | 1.7 | - |
| enemy.sweepAttack | UAL2 Sword_Heavy_Combo (0-16) | no | 0.4667 | 0.6667 | - |
| enemy.bowAttack | KayKit Ranged_Bow_Draw + Ranged_Bow_Release (0-16) | no | 1.3 | 2.0667 | - |
| enemy.spellAttack | UAL1 Spell_Simple_Enter + Spell_Simple_Shoot (left hand) | no | 0.5 | 1.1 | - |

**Release.** The bow and the spell are no swing: the shot leaves at the end of the aim. Such a job says `release: true` and needs a
`recovery`, which is the shot itself. `Impact` is the last sample before the end of `frameRange`. The string or hand snaps, so the two
source actions do not meet within `loopTolerance` (bow 9 degrees, spell 26). The recovery therefore begins two source frames later with its own first
pose; more than 30 degrees fails the run. `Spell_Simple_Shoot` alone has no wind-up, its hand is out from the first frame.

The attack starts and ends in its own guard pose and `enemy.hit` does not return to its start pose, so playback must blend in and out.
The hook and the sweep have no recovery: `Melee_Hook_Rec` starts 7.1 degrees away from the end of `Melee_Hook` (tolerance 1), and the
sweep runs on into the next strike of its source combo. The backhand and the overhead start in the pose of the cut before them.

### Which attack an enemy plays

`EnemyClipSelector.attackClip` maps the enemy type and the replicated `AttackMove` to equivalent clips; `AttackStamp` picks one, the
same on every client. The move is latched when a stamp is first seen. An unknown or missing move and a clip that is not loaded give the
plain attack: `EnemyZombieAttack` for the zombie, `EnemyAttack` for all others. A feint arrives as `strike`. The wind-up is
stretched to `AttackWindup`; after the impact the clip runs at 1 to 2.5 times the source speed and blends out over 0.3 s. Damage, range and timing are the server's and unchanged.

| Enemy type | strike | quick | heavy | sweep | charge |
| --- | --- | --- | --- | --- | --- |
| Orc Raider, Bandit, Skeleton, Skeleton Archer and all types not listed | attack, slash | backhand | overhead, smash | sweep | slash |
| Goblin (also the Warlord), Kobold | attack, backhand | attack, backhand | overhead | sweep | slash |
| Minotaur, Cave Troll | hook, slash | hook | smash, overhead | sweep | hook |
| Zombie | zombieAttack, hook | jab, cross | hook | zombieAttack | zombieAttack |
| Orc Shaman, Shadow Cultist, Necromancer (without a shot) | attack | attack | attack | attack | attack |

With the switch `EldoriaEnemyRanged` the Skeleton Archer plays `EnemyBowAttack` for the move `arrow` and the three casters `EnemySpellAttack` for `bolt`.

The skeleton keeps the undead idle and walk. The table is complete on purpose; which moves a type really uses is in
`EnemyPersonalities.luau`. The weapon in the hand is not considered: a spear is slashed, not thrust, and a two-handed weapon is swung with one hand.

## Reaction and sword clips

`reaction.*` and `attack.*` (UAL1/UAL2, in place, one-shots, no `rmFile`, no `recovery`, profile `quaternius_ual_to_r15.json`) are
player-side pipeline data; nothing plays them yet. `validate_reaction_job`: no `grip`, markers `End` plus an optional `Impact` inside
the range. `validate_attack_job` adds: a swing needs `Impact` (right hand furthest forward, a test recomputes it, a visual cue only),
a recovery (id ends in `Rec`) has `End` only. `--only a,b,c` converts just those jobs and merges their manifest entries by id.
The registry layer `REACTION_PRIORITY` (110) is PROVISIONAL (above the melee layer, decided when playback is wired in).

| id | source clip | Impact (s) | End (s) |
| --- | --- | --- | --- |
| reaction.hitChest (player twin of enemy.hit) | UAL1 Hit_Chest | - | 0.3333 |
| reaction.hitHead | UAL1 Hit_Head | - | 0.4333 |
| reaction.knockback | UAL2 Hit_Knockback | - | 0.8333 |
| reaction.getUp | UAL2 LayToIdle | - | 1.5333 |
| reaction.shieldBreak | UAL2 Idle_Shield_Break | - | 1.0667 |
| reaction.swordBlock | UAL2 Sword_Block | - | 1.2333 |
| attack.swordA / swordARec | UAL2 Sword_Regular_A / _A_Rec | 0.2333 / - | 0.4333 / 0.9667 |
| attack.swordB / swordBRec | UAL2 Sword_Regular_B / _B_Rec | 0.2333 / - | 0.5333 / 1.0333 |
| attack.swordC | UAL2 Sword_Regular_C (no Rec in the pack) | 0.6667 | 2.0 |

The `attack.*` cuts and `reaction.swordBlock` are converted without a grip, so there is no blade or grip check for them: a sword in
the hand was NOT verified against them. The gripped and checked versions of cuts A and B are `combat.swordRight` and
`combat.swordLeft`, see Gripped UAL2 sword cuts. Knockback: the in-place clip
keeps the body at the origin; the root-motion twin travels 3.0 m (about 6.3 studs) backward in 0.83 s, which the game would have to
add itself. Feet drift 2 to 2.9 studs from the pelvis in the knockback, get-up and the cuts (steps and lunges that the stripped root
motion no longer carries), so playback must move the character or accept foot slide. `getUp` and `knockback` raise the pelvis by
0.64 and 0.46 studs (sole clamp), the lying poses were not looked at.

## Library sword cuts

Off by default. To switch them on, set the attribute `EldoriaLibraryCombat` (boolean) of ServerStorage to true, in Studio before
Play or on the server while it runs; false or removing it switches them off from the next swing on.
`EldoriaLibraryCombat.server.luau` mirrors it to a Workspace attribute of the same name. Set only the ServerStorage one.

On, steps 1, 2 and 3 of the non-directional one-handed sword combo play CombatSliceDiagonal, CombatSliceHorizontal and CombatChop,
for the own character and for other players. `MeleeAnimator` chooses the clip when a swing starts (variant `library` of
`MeleePoseDriver`). Unchanged: directional melee, other weapon types, a sneaking character and every step that has a shield clip
(step 3 with a shield; steps 1 and 2 with a shield do play the library cut, the shield arm lies over it as before).

`CombatClips.luau` retimes each clip to the step it replaces: TrailOn, Hit, TrailOff, End and the duration stay those of
`MeleePoseData`, so send time, damage, trail and sound do not change. The warp is linear between the markers; the clip starts 0.03 s
after the swing and ends 0.08 s before its End, with blends from and to the pose below. So the source wind-up of 0.2 to 0.53 s
passes in 0.03 to 0.06 s. The swing path log shows these cuts as `poseRev=101`. In the combat stance the legs stay those of the
stance; while walking they stay with the walk cycle.

## Directional library cuts

Played by the directional melee prototype (Studio only, behind `EldoriaDirectionalMelee`), for the own character and for other
players. `CombatClips.getDirectional` retimes the gripped UAL2 cuts for the directional one-handed sword (weapon type
`swordDirectional`): step 1 CombatSwordRight, 2 CombatSwordLeft, 3 CombatSwordOverhead. The thrust (step 4) has no clip; lookup,
markers and revision fall back to `DirectionalPoseData`. `MeleePoseDriver` knows them as the variant `directionalLibrary`
(`directionalLibraryVariant`, `poseRev(weaponType, variant, stepIndex)` = 103). `MeleeAnimator` selects it when a swing starts,
for a character that does not sneak and wears no shield; without the `ShieldWatch` module the clips of `DirectionalPoseData`
stay. The attribute `EldoriaLibraryCombat` has nothing to do with it. The clips do not own the body (`ownsBody` is off): in the
stance the legs stay those of the stance. While walking, legs and pelvis stay with the walk cycle and nothing carries the waist
turn of the clip yet.

Hit lies exactly on `DirectionalMeleeRules.WINDUP`. TrailOn and TrailOff keep their distance to Hit from the clip, so the strike
runs at source speed. Before it the wind-up of right and left is stretched, after it the follow-through of left and overhead is shortened. The clips
start and end turned (pelvis up to 117 degrees), so each has a long blend from and to the pose below. Times in seconds after the
start of the swing:

| step | clip | first pose | TrailOn | Hit | TrailOff | last pose | End |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 right | CombatSwordRight | 0.2 | 0.5333 | 0.6 | 0.6333 | 0.67 | 0.87 |
| 2 left | CombatSwordLeft | 0.2 | 0.5333 | 0.6 | 0.6333 | 0.71 | 0.87 |
| 3 overhead | CombatSwordOverhead | 0.32 | 0.5 | 0.6 | 0.6333 | 0.71 | 0.87 |

The overhead clip starts later because its first pose is furthest from the guard: with 0.2 s the tip moved at up to 201
(Human), 192 (Elf), 245 (Dwarf) and 132 studs/s (Orc) on the way there, now 119, 107, 145 and 79. Its wind-up up to TrailOn runs at 1.5 times the source speed instead.

Corrections: `CombatClips.correct` turns single joints on top of the retimed poses (`DIRECTIONAL[step].corrections`: per time and
part `{ rx, ry, rz }`, joint-local degrees, linear in between, held outside). It writes a key of every corrected part at every
key time. `CombatClips.retime` alone still equals the source, and the KayKit cuts are not corrected. The clips needed it because
standing in the stance the sword went through the ground (right, overhead) and through head, torso and left arm (left).
Smallest distance of the sword in studs from 0.2 to 0.71 s, over all races and 22 block and measured bodies, before and after:

| step | ground | trunk and legs | head | left arm | largest joint turn | blade at Hit moved |
| --- | --- | --- | --- | --- | --- | --- |
| 1 right | -0.07 / 0.47 | -0.15 / 0.36 | -0.24 / 0.39 | 0.56 / 0.70 | 17 deg | 1 deg |
| 2 left | 1.11 / 1.70 | -0.29 / 0.79 | -0.48 / 0.34 | -0.53 / 0.36 | 41 deg | 1 deg |
| 3 overhead | -1.65 / 0.40 | 0.76 / 0.38 | 0.11 / 0.38 | 1.61 / 1.23 | 31 deg | 8 deg |

The left cut needs more than 30 degrees in shoulder, elbow and wrist between 0.42 and 0.57 s, because its source lays the blade
over the shoulder. The tests hold 0.3 studs on a block and a measured body per race, the blade direction at Hit, the pop limits of
the swings (joint 60, roll 45, total 90 degrees per frame) and the wrist bend, standing, with the clip `MeleeAnimator` chooses
itself, for the Orc also with his turned `Tool.Grip` and `EldoriaGripTurn`. The clearance is proven standing only, not walking,
and offline only, not in Studio.

Pinned known gap (to be fixed later): a sword guard raised into one of the cuts right, left or overhead breaks the limits of
`SwordGuardCases` in the first two frames of the 0.1 s fade (roll up to 68.9 of 45 degrees per frame, sword down to -0.14 of 0.6
studs above the ground, head -0.02 of 0). The sword visibly jumps when the guard is raised in the middle of a cut; not seen in
Studio. The case pins the measured worst values per cut for those frames, so they cannot get worse; thrust, later frames and the
joint and total-turn limits stay strict.

## Library movement

Off by default. To switch it on, set the attribute `EldoriaLibraryMovement` (boolean) of ServerStorage to true, in Studio before
Play or on the server while it runs; false or removing it switches it off at once. `EldoriaLibraryMovement.server.luau` mirrors it
to a Workspace attribute of the same name, because ServerStorage does not replicate. Set only the ServerStorage one. Off, no layer
exists and the stock Animate pose shows as before.

`EldoriaLibraryMovement.client.luau` poses every player's character (no enemies) on every client, others only within 150 studs of
the camera, through one `CharacterJointWriter` layer (35). The rules are in `src/shared/Eldoria/MovementClips.luau`:

- idle below 0.5 studs/s, walk below 6 (rate speed / 2.055, 0.5-2), jog (speed / 11.293, 0.7-1.8), sprint (speed / 17.392, 0.7-1.6)
  above 1.2 times the own base speed (16 x `RaceData` WalkSpeedMult) until below 1.1 times. Cross-fade 0.2 s on one shared phase.
- `MovementPose.stepAir` decides the air: jumpStart when rising faster than 10 studs/s, then fall, then land. jumpStart and land
  run at twice the source speed, land ends after 0.12 s while moving. These three numbers are guesses, not seen in Studio.
- Backward: the clip runs backward while Animate's walk cycle does (`src/client/WalkCycle.luau`, shared with `EldoriaStrafe`).
- It fades out (0.15 s) while a track plays whose asset id is not in Animate's idle, walk, run, jump, fall or toolnone set, while
  sneaking, blocking or in a sword guard, during a melee swing, with a bow, crossbow, staff or throwable (one-handed) spear in the
  hand, and while seated, climbing, swimming or ragdolled. With any Tool the right arm is left to Animate and the weapon guard.
- Tracks and Tool are looked at every 0.1 s and after `AnimationPlayed` or a Tool change, not in every frame.

## Switch it on (harvest)

The server only announces harvest hits when the ServerStorage switch `EldoriaHarvestAnims` exists and is true (default off).
The client `EldoriaHarvest.client.luau` then plays the clip on every client: a cue with another harvest id restarts at once,
the same id is ignored until the run reached 90% of its duration (`AnimationRegistry.shouldRestart`; hits come every
~0.45 s, clips are longer), with a short smoothstep blend in/out (`blendWeight`, 0.08 s / 0.12 s). Tested with fake times.

## Licence rule

Only sources whose own licence file inside the archive says CC0 produce committed files. Every source has a section in
`THIRD-PARTY-NOTICES.md` naming exactly the modules derived from it (KayKit: HarvestMine, CombatChop, CombatSliceDiagonal, CombatSliceHorizontal and EnemyBowAttack; Quaternius UAL2: HarvestChop,
HarvestGather, the two Shield* modules, EnemyZombieIdle, EnemyZombieWalk, EnemyZombieAttack, EnemyAttack, EnemyHookAttack,
EnemyBackhandAttack, EnemyOverheadAttack, EnemySmashAttack, EnemySweepAttack, ReactionKnockback, ReactionGetUp,
ReactionShieldBreak, ReactionSwordBlock the five AttackSword* modules, the three CombatSword* modules and ComboSword; Quaternius UAL1: the seven Movement* modules, EnemyHit,
EnemyJabAttack, EnemyCrossAttack, EnemySlashAttack, EnemySpellAttack,
ReactionHitChest and ReactionHitHead). The web page of a store is not the licence. Quaternius also publishes a general text at
quaternius.com/license.html; the file in the archive is what is checked and cited.

## Tests

`py -I tools/anim/tests/run.py` (CI: `python3 -I`, mise `test:anim`). Cache-free: maths, emitter, fetch checks, jobs,
profiles, committed modules against manifest and registry, markers, soles, notices. Real-source tests (records vs table,
archive hash, job files) skip with a notice without `.cache`; the runner fails if fewer than the expected number of
cache-free tests ran.

## Unverified

- None of the clips was played in Roblox Studio; the previews are Blender block-rig renders, not real avatars (real
  avatars differ from the block R15 used for FK).
- Wrist twist was judged on box renders only; a twist of a few degrees is not visible there.
- The Quaternius expected upload name `Universal Animation Library 2[Standard].zip` is a guess (the verified bytes came from a
  local archive); the size and sha256 are verified, a download by upload name was not tried.
- Library movement was tested in Lune with fake characters only (`tests/shared/MovementClipsCases.luau`): look, foot slide, the
  take-off and landing speeds, the cost with many players and the hand-over to guard, swing and strafe hips were not seen in Studio.
  The UAL1 upload name `Universal Animation Library[Standard].zip` is taken from the itch page; a download by that
  name was not tried (verified bytes came from a local archive).
- Library sword cuts were played in Lune with fake characters only (`tests/shared/CombatClipsCases.luau`): the look, the very short
  wind-up, blade against floor and body, and the race grips were not seen in Studio.
- Directional library cuts: played in the directional prototype (not sneaking, no shield), checked as numbers only (`tests/shared/CombatClipsCases.luau`), and the corrected
  poses were not looked at. Not checked: the sword against floor and body while walking, sneaking or with a shield, reach, the race grips other than the turned Orc grip, and the turned pelvis when the legs stay with the stance or the walk cycle.
- Combat clips: wrist bend reaches 62 to 71 degrees (hand against lower arm); not judged on real avatars. The cuts are 2 to 5
  samples long, so trails and hit timing were not seen in motion. sliceHorizontal does not end in its start pose.
- Foot slide/centre drift (0.1-0.2 studs) is measured, not corrected. The mine clip keeps the source hold after the hit.
- A native AnimationTrack would replicate; these procedural clips are played per client from the counter attribute.

- Gripped UAL2 cuts and the combo: looked at as block-rig sheets only, not on real avatars or in motion. A strike is 3 to 6 samples
  long; the feet drift up to 2.6 studs because the root motion is not in the clip; the overhead cut holds the blade low at its end.
- Enemy attack clips: looked at as block-rig sheets only, not in motion, not on the enemy models and not in Studio. Converted without
  a grip, so no weapon was checked against body or floor. Lunges and steps keep the body in place, so feet slide.
- Reaction and sword clips (`reaction.*`, `attack.*`): not played in Studio and not previewed; no grip check (converted without a grip);
  knockback travel and foot drift see Reaction and sword clips.

## Coverage

| Category | Have | Missing |
| --- | --- | --- |
| Harvest | chop wood (UAL2), mine (KayKit), gather from ground (UAL2) | fishing, skinning, digging, drinking |
| Melee | procedural poses in `MeleePoseData` (not from this pipeline); converted sword chop, diagonal and horizontal slice (KayKit, played with the switch `EldoriaLibraryCombat`, default off); gripped cuts right, left, overhead (UAL2, retimed; played by the directional sword without shield, not sneaking; clearance proven standing only); converted but not played yet: a three-strike combo (UAL2) | converted axe/heavy attacks, stab, blocks, parries |
| Ranged | procedural bow and throw poses | spell casts, crossbow, reload |
| Movement | procedural `MovementPose` (crouch, stance, block, roll); converted idle, walk, jog, sprint, jump start, fall, land (UAL1, played with the switch `EldoriaLibraryMovement`, default off) | crouch, swim, climb, roll, strafe/backward variants |
| Reactions | converted but not played: hit chest/head, knockback, get up, shield break, sword block (UAL1/2) | wiring, death, stagger |
| Enemies (humanoid) | converted undead idle, walk and claw attack; plain, backhand, overhead, smash, sweep and hook attacks (UAL2); slash, jab, cross and hit reaction (UAL1); idle and walk of the Movement row for the others | death, stagger, run, ranged attacks, spells, spear thrust |
| Interaction | none | open door/chest, loot, pick up item, use lever, craft at bench |
| Social | none | emotes, wave, sit, greet |
| NPC/creature | none | animals, goblin, mount |

UAL2 and KayKit contain clips for several of the missing rows; none is converted or reviewed yet.
