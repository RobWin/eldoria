# Elven moonwood staff (E15)

Status: candidate model, uploaded on 2026-12-25 (asset ids in `assets/catalog/roblox-landscape-asset-ids.md`). Not wired into `src/`, look in Studio unverified. Generator:
`tools/gen/build_staff_elf.py` (one parameter table `PARAMS` per asset id; a sibling staff copies the file and changes the
table and, where the silhouette differs, `build_staff()`). Spec: `assets/specs/eldoria-weapon-staff-elf-moonwood-v1.json`.

| id | people | arsenal id | class | length | triangles (cap) | size x, y, z (studs) |
|---|---|---|---|---|---|---|
| `eldoria-weapon-staff-elf-moonwood-v1` | elf | E15 | mage | 5.60 studs (1.568 m) | 2432 (3000) | 0.358, 0.419, 5.600 |

## Design

A slender pale moonwood shaft with a gentle S-curve (about 6 cm peak to peak, in the Y-Z plane), a green cord grip
between two thin mithril bands, a tapered mithril butt cap, a mithril collar and a thin band below the head. The top is
an open crook: a thick front arm sweeps up and curls back over the head and ends in a leaf blade; a shorter, thinner rear
arm ends in a small leaf, so the head is open toward the rear. A faceted pale cyan/white crystal (6-sided, alternating
ring phases) sits in a mithril calyx and is held by a thin mithril ring between the arms. Two wooden sepals splay from the
foot of the head. Two small leaf buds sprout from the shaft; a green leaf and a pale feather hang from the collar on cords.
It is deliberately slender and curved, unlike the human elder moon staff (6.0 studs, straight twisted shaft, four-tine
crown). The glow is only brighter vertex colour toward the middle of the crystal: no Neon material, no particles.

## Frames

| Frame | Head (crystal) | Crook | Thin dimension | Status |
|---|---|---|---|---|
| Blender build | +Z | opens toward +Y | X | origin = centre of the cord grip |
| raw FBX (cm) | +Z | +Y | X | asserted on the written file |
| rendered in Roblox | -Z | +Y | X (mirrored sign) | PREDICTED from the other weapon sets, not measured |

Conventions follow the merged bow set (`docs/BOW-SET.md`): FBX in cm (UnitScaleFactor 1, 1 stud = 28 cm), one triangulated
mesh `Handle`, colour attribute `EldoriaBake` (BYTE_COLOR, face corner, sRGB on export), five materials. The empty
`SpellOrigin` (crystal centre) is in the .blend only, not in the FBX; its predicted position is in the spec.

## Regenerate

```
set PYTHONDONTWRITEBYTECODE=1
"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --factory-startup --disable-autoexec --python-exit-code 1 ^
  --python tools/gen/build_staff_elf.py -- --only eldoria-weapon-staff-elf-moonwood-v1 --force
```

`--force` is required to overwrite the existing .blend, spec, previews and FBX (refused otherwise). Output: `.blend` in
`assets/source/`, spec in `assets/specs/`, previews in `assets/previews/<id>/` (front, side, rear, three-quarter,
detail-head, detail-grip, contact-sheet; git-ignored), FBX in `assets/export/handoff/<id>/<id>.fbx` (git-ignored).
Reproducibility check without writing anything: `... -- --only <id> --hash-only`.

`--hash-only` result (Blender 5.3.1, run after the final build, separate process):
`HASH OK eldoria-weapon-staff-elf-moonwood-v1 53aef37034cd86152815b94babee20e49b268e1713752ce2bca8861f84a1a11b`.
The generator also builds twice per run and aborts on a different mesh hash. Blender 5.3.1 was used; `mise.toml` pins 5.2.5.

## Not verified

- Orientation, scale, pivot, attachments and `Tool.Grip` in Studio (nothing was imported).
- Vertex colours in Roblox and how the crystal glow reads (Workbench previews only, not Roblox rendering).
- Crook and crystal facing and the working end on -Z (PREDICTED).
- Grip fit in the hand; collision geometry; texture/UV; icon.

## Weaknesses (honest)

- Flat and vertex colours only. In the Workbench previews the crystal looks pale grey-blue, not glowing, because the studio
  light shades it; the vertex colours themselves are near white in the middle.
- The S-curve is gentle (about 0.2 stud peak to peak) and may be lost at icon size or game distance.
- Leaf blades are diamond-section lofts without veins; the big crook leaf renders olive-dark in some views.
- Charms and buds are rigid and overlap the shaft; the pale feather has low contrast against the pale wood.
- The grip wrap is one helical strand with dark gaps, not separate cords.
- Crystal facets are a simple lofted shape, not a cut gem; collar and calyx read slightly bulb-like.
- The front view is slender but plain; the crook reads only from side and three-quarter.
- All shells overlap, the mesh is not one manifold shell.

## Open follow-up

Row in the `docs/WEAPON-ITEMS.md` model table not added (shared doc, left untouched on purpose).
