# Bow set (1 model, local only)

Status: candidate model built locally. Nothing is uploaded, imported in Studio or wired into `src/`.
Generator: `tools/gen/build_bow_set.py` (one parameter table per asset id, one builder per family; further bows and
crossbows can be added there). Specs: `assets/specs/<id>.json`.

| id | people | arsenal id | length | triangles (cap) | size x, y, z (studs) |
|---|---|---|---|---|---|
| `eldoria-weapon-bow-bandit-shortbow-v1` | bandit | B09 | 4.00 studs (1.12 m) | 1444 (1500) | 0.220, 0.717, 4.000 |

The short bow is a rough wooden stave with slightly recurved tips, a leather-wrapped grip, hemp bindings and a straight
hemp string between two nock grooves. The arrow-rest notch and its leather pad sit above the grip on one side only.
Five flat materials; the colours (with grain and wear variation) are carried as vertex colours.

## Axes

| Frame | Limbs | String / arrow | Arrow rest | Status |
|---|---|---|---|---|
| Blender | Z, upper tip +Z | string -Y, arrow toward +Y | -X (left for a right-handed archer) | origin = grip centre |
| raw FBX | upper tip +Z | string -Y | -X | asserted on the written file |
| rendered in Roblox | upper tip -Z | string -Y | +X | PREDICTED from the other weapon sets, not measured |

- The FBX is in cm (1 stud = 28 cm): an unscaled import is 28x too large.
- `ArrowNock` (string centre) and `Muzzle` (arrow rest) are empties in the `.blend` and are not in the FBX. Their offsets are
  in the spec under `attachments`; use `fromBboxCentre` for an Attachment, because a MeshPart pivots on its box centre.
- The rest lies 0.262 studs above the string centre, so an arrow from `ArrowNock` to `Muzzle` would tilt upward by about
  23.5 degrees (atan(0.262 / 0.601)). Recommendation: put `ArrowNock` at the spec point `stringLevelWithRest` for a level arrow.

## Regenerate

From the repository root (built with Blender 5.3.1; `mise.toml` pins 5.2.5):

```
PYTHONDONTWRITEBYTECODE=1 "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/build_bow_set.py -- --only eldoria-weapon-bow-bandit-shortbow-v1 --force
```

Without `--force` an existing `.blend` or spec is not overwritten. `--hash-only` rebuilds in memory and compares the mesh
hash with the spec. Every build reads its FBX back and checks the model count, transforms, size, triangle count, colours and
the side of the string and the arrow rest. FBX and previews go to the git-ignored `assets/export/handoff/<id>/` and
`assets/previews/<id>/`.

## Limits

- No UV map, texture bake, textured FBX or icon. A later bake needs UVs first.
- The string is part of the single mesh, so it cannot be drawn or animated. There is no arrow model.
- Nothing is verified in Studio: scale, orientation, pivot, attachments, vertex colours and grip fit.

## Next steps (owner)

1. Review the previews. Upload only with the owner's approval, and only into a disposable test place.
2. For that test, copy the FBX to the owner upload folder `Documents\EldoriaUpload\weapons\bows\` (not done yet).
3. Check in Studio that the size matches the table, the upper tip points to -Z and the string to -Y. Report a mismatch
   instead of rotating the part.
4. Item, grip and attachment data follow after that check; see [RANGED-ANIMATION.md](RANGED-ANIMATION.md).
