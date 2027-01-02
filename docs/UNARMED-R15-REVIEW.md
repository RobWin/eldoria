# Robelior unarmed animation review

The production source rows in `assets/animations/jobs.json` identify
the licensed reference clips. This comparison reads the checked-in
retargets through `PoseSample` with their original timing.

| Action | Checked-in clip | Source | Impact | End |
| --- | --- | --- | ---: | ---: |
| Left jab | `EnemyJabAttack` | Quaternius UAL1 Standard `Punch_Jab` | 0.2000 s | 0.8667 s |
| Right cross | `EnemyCrossAttack` | Quaternius UAL1 Standard `Punch_Cross`, including the separate recovery range of the same action | 0.2667 s | 1.0000 s |
| Right hook | `EnemyHookAttack` | Quaternius UAL2 Standard `Melee_Hook` | 0.2667 s | 0.4667 s |

See [THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md) for the CC0
archive records. The source clips provide the before take. The after
take uses three first-party wrist paths and chest turns, with an
outward guard, a clear active arc and return to the same guard. The
four rigs use the same guide and timing for each action. The solver
uses each one's registered joints and arm lengths. The lower body is
stationary for this standing comparison.

## Runtime path

`EldoriaEnemyClips.client.luau` uses these clips for models with
`RigStyle = "Clips"`. `EnemyClipSelector` chooses the jab or cross
for the Zombie quick slot, while the hook also appears in the Zombie
strike and heavy slots and the giant strike, quick and charge slots.
The client maps the visual Impact to the server's `AttackStamp +
AttackWindup`. The regular player input path starts in
`EldoriaCombat.client.luau` with a Tool's `Activated` signal and its
registered item ID. There is no dedicated player unarmed action in
that path. These review exports are local presentation candidates.
They define no new hit, range, cooldown or player activation.

## Reproduce

Run from the repository root with Blender 4.3.2, Lune 0.11.2, and
the project geometry generators. The matched scenes reconstruct the
Robelior Human Lion Knight, Elf, Dwarf and Orc geometry and vertex
colors. Cloth stays rigid in this offline review. The comparison
has no opponent or impact effects.

```sh
mkdir -p builds/unarmed/baseline
for action in Jab Cross Hook; do
  lune run tools/anim/dump_clip.luau \
    "src/shared/Eldoria/AnimationClips/Enemy${action}Attack.luau" \
    > "builds/unarmed/baseline/$action.json"
done
for out in builds/unarmed/bake builds/unarmed/repeat; do
  blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/anim/unarmed_review.py -- builds/unarmed/baseline "$out"
done
blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python tools/anim/preview_unarmed.py -- builds/unarmed/models.blend --create-models
blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python tools/anim/preview_unarmed.py -- builds/unarmed/models.blend \
  --poses builds/unarmed/bake/unarmed-poses.json --output builds/unarmed/probe --probe
for side in before after; do
  blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
    --python tools/anim/preview_unarmed.py -- builds/unarmed/models.blend \
    --poses builds/unarmed/bake/unarmed-poses.json \
    --output "builds/unarmed/$side" --render "$side"
done
python3 -I tools/anim/tests/verify_unarmed_review.py \
  builds/unarmed/bake builds/unarmed/repeat --lune lune \
  --mesh-report builds/unarmed/probe/unarmed-mesh-contacts.json
```

The mesh check samples hand and forearm surface intersections against
the head, torso and opposite hand/forearm at 120 Hz. It excludes
adjacent joints in the same arm, whose skin/armor seams touch by
design. This is a self-clearance check. Native Studio playback,
locomotion and guard blending, interruption, two-client visibility
and server outcomes remain separate acceptance steps.

## Measured comparison

The table reports mesh intersection samples per body in Human, Elf,
Dwarf and Orc order. The same tests and camera are used for both sets.

| Action | Samples per body | Reference intersections | First-party intersections |
| --- | ---: | --- | --- |
| Jab | 106 | 49 / 67 / 69 / 106 | 0 / 0 / 0 / 0 |
| Cross | 121 | 121 / 121 / 121 / 121 | 0 / 0 / 0 / 0 |
| Hook | 58 | 50 / 51 / 51 / 50 | 0 / 0 / 0 / 0 |

All four new rigs hold the planted position with 0.000 studs measured
drift. The lowest foot box is 0.0079–0.0081 studs above the floor.
The three fists recover to their own start positions. The old hook
ends 2.39–2.87 studs away. The authored hook's fist travels 2.65–3.17
studs laterally from the prepared pose to Impact, with different
silhouettes for the forward jab, turning cross and sweeping hook.
Peak fist speed is 35.5–42.8 studs/s for Jab, 36.3–43.4 for Cross and
49.4–58.8 for Hook. These are offline trajectories. The standing
pose test does not characterize a lunge, range, hit detection or
locomotion blending.
