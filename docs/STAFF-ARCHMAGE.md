# Human archmage boss staff

Status: candidate model, uploaded on 2026-12-25 (asset ids in `assets/catalog/roblox-landscape-asset-ids.md`). Not wired into `src/`, look in Studio unverified. Generator:
`tools/gen/build_staff_archmage.py` (one parameter table `PARAMS` per asset id; structure copied from
`tools/gen/build_staff_elf.py`). Spec: `assets/specs/eldoria-weapon-staff-human-archmage-v1.json`. No arsenal id: this is
the staff of the end boss of the human map, not a player arsenal row.

| id | people | class | length | triangles (cap) | size x, y, z (studs) |
|---|---|---|---|---|---|
| `eldoria-weapon-staff-human-archmage-v1` | human | mage (boss) | 6.50 studs (1.82 m) | 2598 (3000) | 0.991, 1.108, 6.500 |

## Design

For a tall, gaunt, sinister old archmage. A blackened ebony shaft with a gnarled slight bend (about 5 cm), knots and a
spiral of tarnished dark-gold wire on the upper shaft, tarnished gold bands on the grip, an iron band and an iron-shod butt
spike. The head is an armillary sphere: a floating faceted crystal orb (10-sided, alternating ring phases; cold cyan with
brighter vertex colour toward the middle and a violet hint toward the lower and edge facets) with a small inner glow core,
inside two tilted tarnished-gold rings and one thin glow ring, held by three slender curved barbed prongs that rise from a
gold collar and kink near their tips. Orb, core and glow ring do not touch the prongs (separate shells inside the one
`Handle` mesh). The silhouette differs from the elf moonwood staff (curved crook) and the elder moon staff (four-tine
crown); the design copies no film or book staff. No Neon, no particles. Five materials: ebony, tarnished gold, iron,
crystal, glow. Scale is 1: the generator does not rescale; it aborts if the length leaves 1.82 m by more than 4 mm.

## Frames

| Frame | Head (orb) | Bend plane | Origin | Status |
|---|---|---|---|---|
| Blender build | +Z | Y-Z (three-fold head, no crook) | centre of the grip | |
| raw FBX (cm) | +Z | Y-Z | same | asserted on the written file |
| rendered in Roblox | -Z | Y-Z | | PREDICTED from the other weapon sets, not measured |

FBX in cm (UnitScaleFactor 1, 1 stud = 28 cm), one triangulated mesh `Handle`, colour attribute `EldoriaBake`
(BYTE_COLOR, face corner, sRGB on export). `SpellOrigin` (orb centre, raw z 0.985 m from the grip) is in the .blend only;
predicted positions are in the spec. FBX read-back asserts: lowest vertex is iron, highest vertex is not orb or glow, orb
centre is above the middle of the bbox and within 2 mm of `SpellOrigin`.

## Regenerate

```
set PYTHONDONTWRITEBYTECODE=1
"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --factory-startup --disable-autoexec --python-exit-code 1 ^
  --python tools/gen/build_staff_archmage.py -- --only eldoria-weapon-staff-human-archmage-v1 --force
```

`--force` is required to overwrite the existing files. Previews (front, side, rear, three-quarter, detail-head,
detail-head-front, detail-grip, contact-sheet) and the FBX are git-ignored. Check without writing: `... -- --only <id> --hash-only`.

`--hash-only` result (Blender 5.3.1, separate process, after the final build):
`HASH OK eldoria-weapon-staff-human-archmage-v1 54bb08192e7ce1df948cd64decb3f94e5da8f58ba0f042339f3bbdfbc57953f4`.
The generator also builds twice per run and aborts on a different hash. Blender 5.3.1 was used; `mise.toml` pins 5.2.5.

Fit check (local, not Studio): the human mage kit preview (PR #253, commit 864672c, `human_mage.py --showcase --staff`) rendered
the staff in the hold and bent poses; the staff reads as intended next to the body. Evidence only, not a Studio result.

## Not verified

- Orientation, scale, pivot, attachments and `Tool.Grip` in Studio (nothing was imported).
- Vertex colours in Roblox and how the orb glow reads (Workbench previews only).
- Head facing and the working end on -Z (PREDICTED).
- Grip fit in the hand; collision geometry; texture/UV; icon.

## Weaknesses (honest)

- Vertex colours only; in the Workbench previews the orb reads cool pale blue, not glowing, and the violet hint is faint.
- The orb is a simple 10-sided faceted shape (about 120 triangles); the inner core sits inside an opaque shell and is invisible.
- Ebony is near black: against dark scenes the silhouette relies on the gold rings; the gnarl and the bend are subtle at distance.
- Two of three prongs touch a ring; the third holds nothing and the glow ring floats free.
- Tarnish and grain are noise-painted per vertex; barbs are plain cones and the prongs smooth tubes.
- The head is about 0.28 x 0.31 m on a 1.82 m staff: slim for a boss prop.
- All shells overlap, the mesh is not one manifold shell.

## Follow-ups

- Boss scale: apply one uniform Studio-side scale to the staff together with the body; the model is not rescaled.
- Studio import test in a disposable place, then `Tool.Grip` and `Attachment` for `SpellOrigin`.
