# Human plate R15 sword review (#440, continuation of #442)

Offline candidate only. Use the project mise environment. The [CC0 Standard
archive](../THIRD-PARTY-NOTICES.md#quaternius-universal-animation-library-2-standard)
is verified by the existing fetcher. No gameplay registry, live place, audio
catalog, Roblox upload or damage rule changes.

```sh
mise exec -- python -I tools/anim/fetch.py quaternius-ual2
mise exec -- blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python tools/anim/ual2_sword_proof.py -- builds/ual2-sword --render
mise exec -- python -I tools/anim/check_sword_review.py builds/ual2-sword
mise exec -- python -I tools/anim/tests/run.py
cd builds/ual2-sword
ffmpeg -framerate 60 -i three-quarter/%04d.png -framerate 60 -i side/%04d.png \
  -filter_complex hstack -an -c:v libx264 -pix_fmt yuv420p sword-a.mp4
ffmpeg -i sword-a.mp4 -vf "select='eq(n,0)+eq(n,9)+eq(n,12)+eq(n,14)+eq(n,16)+eq(n,18)+eq(n,21)+eq(n,26)+eq(n,34)+eq(n,41)+eq(n,60)+eq(n,84)',scale=480:240,tile=3x4" -frames:v 1 sheet.png
```

The Blender scene bakes editable part tracks for human_m_plate_v1. The Luau
and JSON contain joint-local transforms. Compare both views at zero-based
samples 0, 9, 12, 14, 16, 18, 21, 26, 34, 41, 60 and 84. The source attack
runs through sample 26. The existing enemy.attack recovery range supplies
Sword_Regular_A_Rec. The last 12 intervals ease the pelvis toward the
starting tip. The right foot centre is anchored via pelvis translation at
samples 13–41, with a smooth release. Neither foot is guaranteed planted
outside that window. This does not solve toe roll or weight transfer.

The generator uses main's sword grip correction, then checks the rendered
4.4-stud tip against FK with a diagnostic -0.158 stud hand offset. The grip
speed summary uses the profile hand centre before that offset. Shoulder and
torso widths and forearm lengths are fitted to standard R15 dimensions.
BVH tests cover the entire weapon surface against plate and body meshes
except the gripping hand at every sample. They cannot rule out containment,
between-sample contacts or seams on a different rig. The gate checks blade
and edge direction, support deviation, floor, tip travel, recovery and event
order. It does not certify Studio fit or implement an in-engine IK writer.

Keep combat.swordRight presentation markers TrailOn, Hit and TrailOff at
0.2, 0.2667 and 0.3 seconds. End is 1.4 seconds for this review only.
Use #441's builder aliases TrailStart, HitStart, HitEnd/TrailEnd/ComboWindowOpen
and ComboWindowClose/RecoveryEnd respectively. Do not dispatch both sets as
separate sounds. Server hit and combo eligibility remain independent.

Before activation, test in a disposable Studio place on the actual armored
Human with the real grip. Register a local KeyframeSequence through the
existing builder, inspect marker counts, interrupt and chain into the stock
hold at gameplay speed. Verify hit, block, miss and rejected duplicate input
with two clients. The longer review End must not delay gameplay recovery.

## Studio review tools

Build the source with the usual Rojo entry point and review in a
never-published local place. Add three temporary ModuleScripts to
ServerStorage containing `tools/studio/melee-pose-builder.luau`,
`tools/studio/ual2-sword-review.luau` and the generated
`UAL2SwordRegularAProof.luau`. Use the real armored Human with the
equipped sword in Workspace. From the server command bar in Play mode,
substitute your actual rig and ModuleScript names:

```luau
local storage = game:GetService("ServerStorage")
require(storage.SwordReview).play(
    require(storage.MeleePoseBuilder), require(storage.UAL2SwordRegularAProof), workspace.ReviewHuman
)
```

Record the eleven marker counts and any differences between observed and
authored times. Repeat uninterrupted first, then interrupt at the hit and
watch the transition back to the stock hold. An interrupted run will report
the expected missing later markers. Observe the wrist, shoulder and right
sole from the side and front. Use the existing integration scenario in
[MELEE-ANIMATION.md](MELEE-ANIMATION.md) for the real combat path, then repeat
with two local clients for hit, block, miss and duplicate input. The preview
track exercises native animation and markers. The combat scenario exercises
the stock client and server path until the candidate is wired for a
disposable integration test.

## Open Cloud sequence check

Use a version of a separate private Roblox test experience containing
`ReplicatedStorage.Eldoria`. Keep the test API key restricted to that
experience and grant only Luau Execution access
(`universe.place.luau-execution-session:write`). Set
`ELDORIA_ROBLOX_TEST_API_KEY` through the cloud runner's secret environment.

```sh
mise exec -- python -I tools/anim/open_cloud_sword_review.py \
  --universe TEST_UNIVERSE_ID --place TEST_PLACE_ID --version TEST_PLACE_VERSION \
  --clip builds/ual2-sword/UAL2SwordRegularAProof.luau
```

Add `--emit-script` for offline inspection without a key. The task uses
the Studio builder and review helper to check 85 Keyframes and all 11
markers in Roblox's DataModel. It prints the task path and JSON result.
It uses a versioned Luau Execution endpoint and never saves the place.
A successful task verifies sequence construction. Playback, audio,
combat and multi-client checks need a playtest.

[Roblox Open Cloud Luau Execution](https://create.roblox.com/docs/cloud/reference/features/luau-execution)

## Registered Robelior preview

The standard-R15 plate render above is for contact QC. For a visual review,
use the Robelior render with the existing upload exports. The base and
knight GLBs are the v4 assets registered by FigureLibrary (125711025222852
and 101360452151432). The sword is the vertex-colour FBX export associated
with the IronSword code mesh 140629651417842 in CodeWeaponMeshes.

```powershell
mise exec -- blender -b --factory-startup --disable-autoexec --python-exit-code 1 `
  --python tools/anim/ual2_robelior_preview.py -- "$env:USERPROFILE/Documents/EldoriaUpload" `
  builds/ual2-sword/ual2-sword-a-pose.json builds/robelior-sword
```

The renderer checks each mesh against the kit manifest dimensions, uses
the selected Scout face, hair and skin tones, and assembles the registered
knight outfit. It poses the meshes on the manifest's rig attachments.
The sword uses the registered Handle dimensions, grip translation and
pitch. The RightGripAttachment orientation follows the offline converter
convention and still needs comparison against the actual equipped Tool.

This is an offline Blender render of local game asset exports. The
knight wears the runtime rigid cape fallback. Cloth simulation, native
material rendering, the exact equipped grip and contacts on the new rig
remain unverified in Studio. The standard-R15 QC reflects the original
diagnostic rig only and runs independently from this visual review.

## Elf, Dwarf and Orc native review

In the unpublished local `gegner-test.rbxl`, FigureLibrary assembled the
registered Robelior Elf, Dwarf and Orc figure presets on R15. Each had
15 Motor6Ds. The Elf's 10-bone cloak loaded. Trials used anchored review
NPCs and native Animator playback. The IronSword used the production
code-mesh size and Grip. The Elf shortsword, Dwarf broadsword and Orc
war axe used the registered model exports with the weapon specs'
provisional mesh dimensions and predicted grip offsets.

`tools/studio/ual2-race-review.luau` builds via the existing sequence
builder and records native marker counts, the two R15 foot bounding
boxes and weapon collision-geometry overlaps. An overlap is a candidate
for visual review, since the Roblox query tests collision shapes.

| Model and weapon | Original UAL motion | Native result |
| --- | --- | --- |
| Elf and shortsword | UAL2 `Sword_Regular_B` | 4 markers once each. 14/31 samples flagged. Both ±12° yaw trials also flagged 14/31. |
| Dwarf and broadsword | UAL2 `Sword_Heavy_Combo` final overhead | 4 markers once each. +0.15 studs on the pelvis raised the minimum foot-box height from −0.133 to +0.017 studs on fresh rigs. 7/37 frames still flagged the right forearm. +0.25 left +0.117 studs of clearance. |
| Orc and war axe | UAL2 `Sword_Heavy_Combo` final overhead | 4 markers once each. 2/37 frames flagged and the second hand is off the haft. This sword-animation stress test is unsuitable as a two-handed axe move. |
| Elf and IronSword | UAL1 `Sword_Attack` via `EnemySlashAttack` | Impact and End once each. 33/92 frames flagged the right forearm. |
| Elf and IronSword | UAL2 `Sword_Regular_Combo` | 10 markers once each. 96/152 samples flagged. |
| Dwarf and IronSword | UAL2 `Sword_Block` | End once. 29/73 samples flagged. |
| Orc and IronSword | UAL2 `Sword_Regular_C` | Impact and End once each. 97/120 samples flagged. |
| Dwarf and IronSword | UAL2 `Sword_Heavy_Combo`, full | End once. 217/259 samples flagged. Minimum foot-box height −0.147 studs. |
| Orc and IronSword | UAL2 `Sword_Heavy_Combo`, full | End once. 184/259 samples flagged. Minimum foot-box height −0.195 studs. |

The full CC0 heavy combo spans 4.3333 seconds (261 source samples at
60 Hz). It uses the project grip-aware retargeter and standard R15
floor clamp. Its only marker is End. Hit timings and integration as a
super attack are pending. To generate the local candidate:

```sh
mise exec -- blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python tools/anim/ual2_heavy_combo_review.py -- builds/native-studio
```

The supported UAL1 Standard archive contains Sword_Attack and Sword_Idle
as its sword-named clips. The native tests above cover the attack.
The test place has no stock combat code, so these checks cover playback,
grip and fit. Damage, chain eligibility and replication require a
game-enabled scratch place. The +0.15-stud dwarf candidate is retained
for review pending forearm clearance and recovery checks.

## Heavy combo floor comparison on four rigs

Native Studio A/B on fresh anchored Robelior Human Lion Knight, Elf, Dwarf
and Orc rigs with the registered IronSword and the same complete UAL2
Sword_Heavy_Combo. Shoulder rolls of ±12 degrees and wrist-pitch variants
up to ±16 degrees did not produce a meaningful reduction in observed
weapon collision geometry on any rig. Those arm variants were rejected.

The review helper records each native foot sample with its animation
timestamp. It changes LowerTorso vertical translation around dips, with
a 30 ms guard and a taper out to 95 ms around a low sample. Each trial
keeps the original markers and retests on a pristine copy.

| Figure | Minimum foot box Y before and after (studs) | Maximum lift (studs) | Weapon overlap before and after |
| --- | --- | --- | --- |
| Human | −0.050 → −0.017 | 0.058 | 123/258 → 120/255 |
| Elf | −0.082 → +0.061 | 0.090 | 64/258 → 64/256 |
| Dwarf | −0.182 → +0.037 | 0.190 | 219/258 → 214/256 |
| Orc | −0.157 → +0.045 | 0.165 | 186/258 → 180/256 |

End fired once in every corrected run. An in-Studio assertion verified
that the correction changes only nearby pelvis keys, preserves markers
and leaves the original clip intact. Foot-box clearance is a diagnostic
measurement. The corrected Elf, Dwarf and Orc still need visual contact
review for hovering. The Human retains a small floor dip, and weapon
overlaps remain across all four races. These poses are review candidates.

## Synchronized race comparison and KayKit hatchet

For the local Studio comparison, equip all four registered Robelior R15
figures with the production IronSword and the native RightGrip. Use
`Review.measureTogether(builder, poseData, clip, entries)` in
`tools/studio/ual2-race-review.luau`. Provide entries in Human, Elf, Dwarf,
Orc order, each containing `rig`, `handle`, and the test floor's `floorY`
(default zero). Set `captureFloor` if individual foot samples are useful.

Use two separate runs, one with the same Sword A proof on all four
rigs and one with the same full Heavy Combo. The helper registers one
native sequence per run, waits for all tracks to load, and releases
them in one simulation frame at speed 1. It reports maximum sampled
playhead skew, marker arrival times, grip alignment, minimum foot
box height and horizontal drift within the 0.06-stud support band.

For the comparison videos use the same camera offset, look-at height,
field of view and character framing for each angle and race, with
clear race labels and a shared timeline. Keep original playback speed
and show the full recovery. Repeat the side and three-quarter views
on both clips. This capture has not yet been run.

For IronSword mesh 140629651417842, the native test additionally checks
blade and hilt volumes independently and reports time intervals and
body parts. The five overlapping boxes follow the rings and overall
extents in `tools/gen/build_longsword_v3.py`. They query Roblox
collision geometry, so a flag needs a visual or surface-mesh check.
The intentional gripping hand is excluded. No hit or damage is
generated. Offline regression:

```sh
python3 -I tools/studio/tests/test_ual2_race_review.py --luau /path/to/luau
```

The project-verified UAL Standard Godot GLBs contain Sword_Attack and
Sword_Idle in UAL1, and Sword_Block, Sword_Dash, Sword_Heavy_Combo,
Sword_Regular_A/B/C, the A/B recovery clips, and Sword_Regular_Combo
in UAL2. These are the names in the local animation data.

The verified CC0 KayKit 1.1 Medium GLB contains
`Melee_1H_Attack_Chop`, `Melee_1H_Attack_Slice_Diagonal`,
`Melee_1H_Attack_Slice_Horizontal`, `Melee_1H_Attack_Stab`,
`Melee_2H_Attack_Chop`, `Melee_2H_Attack_Slice`,
`Melee_2H_Attack_Stab`, `Melee_2H_Attack_Spin` and
`Melee_2H_Attack_Spinning`. The actual Large GLB uses different names,
including `Melee_1H_Slash`, `Melee_1H_Stab`, `Melee_2H_Attack`
and `Melee_2H_Slam`. Reuse the Medium profile, since its rest pose and
weapon-bone hand correction are already pinned. Reserve the 2H chop
for battle axe with a verified off-hand grip. For the dagger and spear
compare the 1H and 2H stab after verifying each item's hand count.

The first new weapon candidate is the Medium one-handed chop adapted
for `AxeHumanHatchet`. It reuses Eldoria's retargeter and axe grip pitch,
plus the actual asset's predicted head axis, edge axis, grip offset and
working reach. The candidate itself stays local. Run:

```sh
mise exec -- python -I tools/anim/fetch.py kaykit
mise exec -- blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python tools/anim/kaykit_hatchet_review.py -- builds/kaykit-hatchet
```

Blender 5.2.5 generated identical Luau and JSON on two runs. Duration
1.0667 seconds, 65 samples, source directional error 1.00° for the
working axis and 0.88° for the edge. Only End is authored for this test.
The published hatchet mesh is 97240490765732. The provisional grip
and wrist fit, actual model geometry, marker delivery and contacts
need native testing on the four original Robelior rigs. No paid UAL
edition was accessed.

## Offline weapon slices and native test commands

The verified CC0 KayKit Character Animations 1.1 Medium combat GLB
contains both `Melee_2H_Attack_Chop` and `Melee_1H_Attack_Stab`.
Medium also contains `Melee_2H_Attack_Stab`; the selected Eldoria spear
has a one-handed registry entry. The Large GLB has `Melee_2H_Attack`,
`Melee_2H_Slam` and `Melee_1H_Stab`, which would require its own
rest-pose profile. UAL1 Standard's project GLB has `Sword_Attack`, but no
named axe, dagger or spear action. UAL2 Standard adds sword combos and
`TreeChopping_Loop`, a harvest action. It has no named axe attack, dagger
attack or spear thrust. These results describe the verified GLBs, across
the Standard root-motion and in-place editions inspected here.
Paid Pro/Source files were neither acquired nor inspected.

| Test case | Registered Eldoria model / mesh | Verified KayKit source | Result |
| --- | --- | --- | --- |
| Battle axe | `AxeOrcWar` / 121498115759447 | `Melee_2H_Attack_Chop`, 99 samples | 1.6333 s. Uses the -70° axe grip and the actual row's 3.9-stud mesh and grip translation. |
| Dagger | `DaggerHumanHunting` / 89061487158987 | `Melee_1H_Attack_Stab`, 97 samples | 1.6000 s. Uses the -70° dagger grip and the 1.9-stud registered blade assembly. |
| Spear | `SpearHuman` / 84420358714065 | `Melee_1H_Attack_Stab`, 97 samples | 1.6000 s. Standalone retarget with -20° pitch and the registered 4.8-stud mesh and 2-stud grip offset. |

All share KayKit archive SHA-256
`65882f31f905ad2e953819648a59287cdeab8f623908d5ef701971d3758be20f`
and the project's Medium rest-pose conversion. The first Studio run for
each case uses the identical shared candidate on all four R15 figures.
Only End was authored. Neither the archive motion nor the proposed fit
establishes gameplay hit timing.

Separate variants use the actual Robelior attachment positions and part
sizes from the registered Human Lion Knight, Elf, Dwarf and Orc
manifests. The variants bake local pelvis lifts around low foot boxes.
All 12 offline variants cleared the foot-box floor with minima of +0.0074
to +0.0084 studs. These values do not establish planted contact on visible
boots or in Studio.

The battle-axe variant also solves the left elbow and wrist toward a
point 0.65 studs along the registered haft from the right grip, with its
source palm rotation and the original left arm lengths. The unchanged
right-hand trajectory limits reach. Maximum off-hand errors improve from
2.996 to 1.645 studs (Human), 2.697 to 1.306 (Elf), 3.107 to 1.555
(Dwarf) and 3.524 to 1.858 (Orc). None meet the 0.12-stud review
tolerance. The shared motion and these variants are review candidates,
with the two-handed hold blocked pending changes to the right-arm route.

Generate and bundle one weapon at a time:

```sh
# Pick one pair:
case_name=battle-axe; module=KayKitBattleAxeReview
# case_name=dagger; module=KayKitDaggerReview
# case_name=spear; module=KayKitSpearReview

mise exec -- blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python tools/anim/kaykit_weapon_review.py -- "$case_name" builds/weapon-review

mise exec -- python -I tools/studio/bundle_kaykit_weapon_review.py \
  "builds/weapon-review/$module.luau" "builds/weapon-review/$case_name-review.json" \
  "builds/weapon-review/Studio-$case_name.luau"
```

Send the generated `Studio-<case>.luau` to Studio MCP `execute_luau`
on the Server DataModel of the running, unpublished local
`gegner-test.rbxl`. The payload checks the place identity, builds the
original R15 figures with `FigureLibrary`, constructs the held asset
with the existing code-mesh equip path, and measures the shared clip
synchronously. It reuses the pre-inserted race assets when present.
Otherwise it asks Studio for those registered model IDs. There are no
new uploads. It identifies the four reports in Human, Elf, Dwarf, Orc
order and removes its runtime fixtures on completion. Access and
rendered weapon fit still need native verification.

Generate again to `builds/weapon-review-repeat`, then use
`python -I tools/anim/tests/verify_kaykit_weapon_exports.py builds/weapon-review builds/weapon-review-repeat --compiler /path/to/luau-compile`.
The regression compares bytes, checks original registry mesh/grip
identity and checks all four rig fit measurements per weapon.

### Battle-axe secondary grip comparison

Eldoria's existing `axe2h` poses use 0.80 studs towards the head from the
right grip (`MeleePoseData.luau`). The registered Orc war axe v3 spec puts
that point inside the leather grip band, which extends 0.814 studs towards
the head. The fit uses the registered Tool grip translation and the four
Robelior rigs' actual hand and joint positions. The 0.80-stud point comes
from the existing pose convention and mesh dimensions. A separate Studio
attachment and finger contact have yet to be verified.

Both experimental bakes retain the source weapon orientation and project
the right palm into the shared reach of both wrists. One follows the source
elbow poles. The other uses outward elbow poles and biases the primary
grip forward. Both keep the previous pelvis and foot tracks. The table
compares the outward-elbow trial with the existing left-arm-only fit,
measured against the same 0.80-stud point after Luau quantization.

| Race | Maximum off-hand error (studs) | Worst shaft clearance (studs) | Shaft overlap samples | Maximum wrist step (°) | Lowest foot box (studs) | Max planted foot step (studs) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Human | 1.6953 → 0.0285 | −0.0678 → −0.5325 | 89 → 133 | 6.935 → 18.374 | +0.0079 | 0.1508 |
| Elf | 1.3593 → 0.0250 | −0.0582 → −0.3858 | 62 → 116 | 6.935 → 19.018 | +0.0084 | 0.1525 |
| Dwarf | 1.6064 → 0.0279 | −0.0759 → −0.5630 | 57 → 128 | 6.935 → 19.215 | +0.0081 | 0.1460 |
| Orc | 1.9062 → 0.0408 | +0.0462 → −0.6660 | 0 → 125 | 6.935 → 20.685 | +0.0076 | 0.1676 |

The measurements cover 197 samples at 120 Hz across the 60 Hz exports.
Negative clearance means a sampled point from the source haft geometry
is inside a posed R15 part box. The shaft check excludes both hands
because the grip is intentional. The blade check includes the hands.
None of the measured blade samples entered those boxes. The measurements
cover core part boxes. Armor, fingers and native engine interpolation
still need visual verification. Adjacent foot positions count as planted
when both foot boxes are within 0.05 studs of the floor.

Both trials failed the shaft clearance and joint continuity gates. The
source-elbow trial also missed the grip tolerance on Orc. The original
review exports remain the available comparison. The next native check
needs the registered axe on all four models with a close view of the
left hand and shaft. To retain two-hand contact through the whole chop,
the pose needs a coupled change to the weapon trajectory and upper-body
motion with shaft clearance as a constraint.

### R15 skill trial and loot eligibility

The project skill applies the same weapon and action to every supported
playable R15 body, including different joint or grip layouts within a race.
Loot provenance and equipment eligibility are checked separately from
animation fit. The Lune loot suite exercises the registered melee loot
definitions through the real equipment planner in both player weapon
slots and checks that `AxeOrcWar` remains eligible for an Orc Raider drop.
This exercise covers item and slot rules. Actual pickup, equip, holster and
combat with each body still require the regular server flow in Studio.

For the first animation trial, the reviewed CC0 KayKit axe clip kept the
original timing, weapon orientation and floor-fitted foot tracks. Two
further bakes turned the chest left or right by up to 20° before solving
both wrists. The offset rises and falls smoothly and is zero at both clip
boundaries. The right-turn trial kept every off-hand sample within the
0.12-stud tolerance. Against the left-arm-only baseline it measured:

| R15 body | Maximum off-hand error, baseline → trial (studs) | Shaft overlap samples, baseline → trial | Maximum wrist step, baseline → trial (°) |
| --- | ---: | ---: | ---: |
| Human | 1.6953 → 0.0360 | 89 → 122 | 6.935 → 21.002 |
| Elf | 1.3593 → 0.0377 | 62 → 112 | 6.935 → 20.481 |
| Dwarf | 1.6064 → 0.0355 | 57 → 120 | 6.935 → 20.301 |
| Orc | 1.9062 → 0.0402 | 0 → 117 | 6.935 → 21.658 |

Neither trial had blade-box overlap or changed the foot metrics. The
left-turn trial also missed the grip tolerance on Orc (0.1321 studs).
Both failed shaft clearance and joint continuity. Both stay in the
deterministic measurement report and are excluded from the review
exports. A subsequent fit must be allowed to change the weapon's route
and orientation while keeping the same contact timing. Studio still
needs to confirm actual armour, hands and visible clearance.

### Original AxeOrcWar overhead chop

The previous shared KayKit `Melee_2H_Attack_Chop` remains the before
clip. The after clip is an original guide with a lift, accelerated
overhead strike and braced follow-through. One guide drives the
registered Human, Elf, Dwarf and Orc R15 definitions. Each bake solves
both hands against that rig's attachment positions and the registered
`AxeOrcWar` geometry. The final bake adds measured armor-space offsets for Human, Dwarf and Orc.
The 0.80-stud secondary grip stays inside the
documented wrap. This is a standing review. There is no runtime
registration or change to gameplay.

The pilot uses the first production `axe2h` step's markers and timing.
TrailOn is 0.09 s, Hit 0.15 s, TrailOff 0.30 s and End 0.52 s. The
server step remains 0.55 s with a 0.15 s hit delay. The intended
start and end hold uses identical guide coordinates.

| Rig | Peak grip gap, before → after (studs) | Lowest foot box, before → after (studs) | Min shaft clearance, before → after (studs) | After wrist / elbow max step (°) | After peak tip speed (studs/s) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Human | 2.9675 → 0.0248 | −0.0977 → +0.0080 | −0.0678 → +0.0335 | 19.408 / 17.385 | 93.42 |
| Elf | 2.6698 → 0.0257 | −0.1121 → +0.0081 | −0.0582 → +0.0307 | 19.033 / 17.420 | 94.45 |
| Dwarf | 3.0772 → 0.0179 | −0.1909 → +0.0079 | −0.0759 → +0.0578 | 19.288 / 18.236 | 92.45 |
| Orc | 3.4901 → 0.0234 | −0.2354 → +0.0080 | +0.0462 → +0.0962 | 17.405 / 19.207 | 94.06 |

These are 120 Hz forward-kinematics samples of the exported keyframes.
The baseline has 197 samples per body. The 0.52 s overhead has 64.
All four peak tip speeds occur at 0.125 s, between TrailOn and Hit.
The after tip falls 3.34–4.21 studs from crest to follow-through.
Shaft and head probes have zero body-box overlaps and the planted
foot positions have zero measured drift in the after set. Wrist steps
are faster than the shared KayKit clip's 10.257° peak. Native playback
must confirm the transitions and hand orientation. The foot check is
for a stationary braced base and does not cover locomotion blending.

The first overhead bake cleared the core boxes but still intersected
assembled figure meshes. Clearance corrections to the same motion guide
gave these counts for the whole axe against the non-hand mesh surfaces:

| Rig | KayKit before (of 197) | First overhead (of 64) | Corrected overhead (of 64) |
| --- | ---: | ---: | ---: |
| Human | 70 | 14 | 0 |
| Elf | 30 | 0 | 0 |
| Dwarf | 109 | 58 | 0 |
| Orc | 30 | 52 | 0 |

These checks used the project character generators with the lion knight
and the Robelior race presets. The Workbench comparison uses their
vertex colors and the rigid capes from the sources. Blender 4.3.2
regenerated the axe from the registered first-party mesh generator,
verified its bounds and triangle counts against the spec, and used
per-material median colors recorded in that spec. This is an offline
geometry review. It does not test native cloth, finger closure,
production tool setup or rendered material response. The counts detect
triangle intersections at the measured samples. Grip contact with both
hands is intentional and is measured separately.

The axe head section conversion now includes the attachment-origin
shift with the correct sign. A bounds gate rejects sample points
outside the registered mesh extent. Both sets in the table were
regenerated with that correction. The previous native Studio values
for grip gaps and foot minima match the offline before set. Studio's
older broad collision boxes and these point-to-box distances measure
different things.

```sh
python3 -I tools/anim/fetch.py kaykit
blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python tools/anim/kaykit_weapon_review.py -- battle-axe builds/overhead-baseline
for out in builds/overhead-axe builds/overhead-axe-repeat; do
  blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/anim/overhead_axe_review.py -- "$out"
done
python3 -I tools/anim/tests/verify_overhead_axe.py builds/overhead-axe \
  builds/overhead-axe-repeat builds/overhead-baseline/battle-axe-review.json \
  --compiler luau-compile
python3 -I tools/studio/bundle_kaykit_weapon_review.py \
  builds/overhead-axe/OverheadAxeReviewHuman.luau \
  builds/overhead-axe/overhead-axe-review.json \
  builds/overhead-axe/Studio-overhead-axe.luau --overhead-variants
```

For a matched Blender comparison, generate the candidate scene first.
Use the resulting scene as the baseline template so the equipment,
character geometry, framing and lighting stay identical:

```sh
review=builds/overhead-axe
blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python tools/anim/preview_overhead_axe.py -- \
  "$review/overhead-axe-poses.json" "$review/after" --probe-meshes --render
blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python tools/anim/preview_overhead_axe.py -- \
  builds/overhead-baseline/battle-axe-poses.json "$review/before" \
  --template "$review/after/R15-Axe-Review.blend" --probe-meshes --render
python3 -I tools/anim/tests/verify_overhead_axe.py "$review" \
  builds/overhead-axe-repeat builds/overhead-baseline/battle-axe-review.json \
  --compiler luau-compile --mesh-reports \
  "$review/before/mesh-intersections.json" "$review/after/mesh-intersections.json"
```

The two editable scenes are named `R15-Axe-Review.blend`. The full-speed
comparison starts both clips together. The shorter after clip holds its
last frame through the end of the KayKit clip. The 0.25× comparison
repeats frames and preserves the timing ratio. Both are offline.

The Studio payload loads each R15 bake but validates duration and marker
parity before the tracks can play in sync. The local native fixture and
the scripted client/server acceptance run remain separate. PC-Robert
was offline. Normal pickup, two-client playback, interruption, live
outcomes and equipment fit in Studio are pending.
