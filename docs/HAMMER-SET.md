# One-handed hammer set (8 models, local only)

Status: candidate models built and baked locally. Nothing is uploaded, imported in Studio or wired into `src/`.
Generator: `tools/gen/build_hammer_set.py` (PARAMS table plus one builder per head family). Specs: `assets/specs/<id>.json`.
The ogre club is omitted on purpose: it is not a one-handed weapon.

## Batch table

Lengths and sizes are in studs (1 stud = 0.28 m). `expectedMeshSize` is the bounding box of the exported FBX on raw FBX axes
(thickness, head axis, length). The FBX is in cm: an unscaled import is 28x too large. Grip: grip centre from the butt /
implied gripPosZ-equivalent (distance of the grip from the bbox centre toward the butt).

| id | people | arsenal id (arsenal studs) | studs | triangles | vertices | expectedMeshSize | grip (studs) | double bake |
|---|---|---|---|---|---|---|---|---|
| `eldoria-weapon-hammer-human-warhammer-v1` | human | H12 (3.5) | 3.1 | 1822 | 1087 | 0.333, 0.947, 3.1 | 0.55 / 1.0 | yes |
| `eldoria-weapon-hammer-dwarf-greathammer-v1` | dwarf | D11 (3.6) | 3.3 | 1190 | 750 | 0.381, 0.839, 3.3 | 0.55 / 1.1 | no (single bake) |
| `eldoria-weapon-hammer-orc-maul-v1` | orc | O12 (3.8) | 3.3 | 988 | 631 | 0.491, 0.884, 3.3 | 0.55 / 1.1 | no (single bake) |
| `eldoria-weapon-hammer-goblin-clubhammer-v1` | goblin | G09 (2.5) | 2.5 | 740 | 477 | 0.681, 0.45, 2.5 | 0.55 / 0.7 | no (single bake) |
| `eldoria-weapon-hammer-bandit-mace-v1` | bandit | B08 (3.0) | 3.0 | 1010 | 653 | 0.471, 0.433, 3.0 | 0.55 / 0.95 | no (single bake) |
| `eldoria-weapon-hammer-elf-oakmace-v1` | elf | E11 (3.1) | 3.1 | 1034 | 594 | 0.404, 0.406, 3.1 | 0.55 / 1.0 | no (single bake) |
| `eldoria-weapon-hammer-undead-gravemaul-v1` | undead | U07 (3.8) | 3.3 | 1436 | 852 | 0.432, 0.844, 3.3 | 0.55 / 1.1 | no (single bake) |
| `eldoria-weapon-hammer-human-flangedmace-v1` | human | H11 (3.2) | 3.2 | 1866 | 1074 | 0.549, 0.563, 3.2 | 0.55 / 1.05 | no (single bake) |

Triangle cap: 3000. Built lengths follow the owner brief (2.5-3.4 studs), so they differ from the arsenal lengths in places.

## Conventions

- Build frame: Y = length (head at +Y, butt at -Y), Z = head axis, X = flats. Origin = grip centre, 0.55 studs (0.154 m) from the butt.
- Export copy is rotated pi about Z: build (x, y, z) becomes FBX (-x, z, y), head on raw +Z (asserted).
- Symmetric heads (dwarf, bandit, elf, flanged mace) cannot satisfy the stock assert "raw max y > -(raw min y)". The local wrapper
  `fbx_asserts_local` drops only that error and records it in the spec (`orientation.relaxedChecksActuallyDropped`).
- Each asset has a `flat=True` steel/iron material with real flat areas, binary metalness, 4 baked 1024 maps, OpenGL normals.
- Frozen shared files (`weapon_bake_lib.py`, `bake_weapon_textures.py`, `export_weapon.py`, ...) are untouched; the generator checks their hashes.

## How to rebuild

From the repository root (Blender 5.3.1; `mise run` was not usable here because the installed mise is older than required):

```
PYTHONDONTWRITEBYTECODE=1 "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe" --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/build_hammer_set.py -- --only eldoria-weapon-hammer-<variant>-v1 --force
```

Add `--single-bake` to skip the second bake. Icon:

```
... --python tools/gen/render_weapon_icon.py -- --fbx assets/export/handoff/<id>/<id>-textured.fbx --textures assets/export/textures/<id> --asset-id <id> --spin 90 --tilt 38
```

A bake takes 15-45 minutes. Never run two processes for the same id.

## Determinism

Only the human warhammer was baked twice with identical PNG hashes (`determinism.identical = true`), and that was before later generator
edits that do not change its geometry or materials (mesh hash re-checked). The other seven were baked once; their spec
`determinism.note` says so and makes no identical-second-bake claim.

## Known limits

- Dark metal albedo at metalness 1 (rust/grave/dark iron, medians 62-71) is UNVERIFIED in Roblox; it may look near-black.
- Grip interpretation: built as "grip 0.55 studs from the butt". The other reading (PR #99 gripPosZ 0.55 from the part centre) would put the
  hand about 1.0 stud from the butt. Not changed in `src/`, not verified.
- Nothing is Studio-verified: import scale, pivot, orientation, SurfaceAppearance look, icon look in a ViewportFrame, melee grip fit.
- Local Eevee previews only; the GLB path and `mise run test:assets` were not run.
- Several lathes are still visibly faceted; triangle budget (740-1866 of 3000) leaves room.
