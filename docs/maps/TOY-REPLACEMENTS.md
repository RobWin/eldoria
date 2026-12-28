# Toy-style replacements for the old mountain, fortress-rock and cave models

Status: built and rendered in Blender; uploaded 2026-12-28 after the owner's yes (14 Model assets, moderation Approved, ids in
`assets/catalog/toy-replacement-models.md`). Only the visual GLBs are uploaded, not the collision GLBs. Load check with InsertService in an
unsaved test window: bounding boxes match, bottom y = 0, colours right with `MeshPart.Color` white; `_Neon` parts need Material Neon.
Not placed, not published; collision, placement and walking not checked. Owner design review pending.
No manifest, placement tool, surprise manifest or `src/` file was changed; the old models stay in place and are not deleted.

Generator: `tools/gen/toy_peak_replacements.py` (renders: `tools/gen/toy_peak_replacements_render.py`, output in the git-ignored
`assets/previews/toypeak-replacements/<id>-compare.png`; the same script writes `assets/previews/<id>/front.png` and
`three-quarter.png` for the asset catalogue). Test: `tests/toypeak-replacements.test.mjs`. Collision GLBs are git-ignored, written by the generator and not uploaded.

## Old to new

| Old | New | Kind |
| --- | --- | --- |
| `env-peak-a` .. `env-peak-d` | `env-toypeak-backdrop-a` .. `-d` | backdrop range, 4 meshes, no collision |
| `env-dwarfkit-rock-brow` | `env-toypeak-crag-brow` | overhang |
| `env-dwarfkit-rock-flank-a`, `-flank-b` | `env-toypeak-crag-flank-a`, `-flank-b` | cliff buttress |
| `env-dwarfkit-rock-shoulder` | `env-toypeak-crag-shoulder` | rock shoulder |
| `env-dwarfkit-rock-talus` | `env-toypeak-crag-talus` | fallen blocks |
| `env-dwarfkit-rock-postern` | `env-toypeak-crag-postern` | cliff around the 10 x 12 side door |
| `env-dwarfkit-turret` | `env-toypeak-turret-a` | engaged turret |
| `env-dwarfkit-battlement-ledge` | `env-toypeak-battlement-ledge-a` | battlement ledge |
| `env-dwarfkit-crown-gable` | `env-toypeak-crown-gable-a` | crown gable |
| `env-surprise-elf-glow-cave-mouth` | `env-surprise-elf-glow-cave-mouth-b` | elf cave mouth |

Each new model keeps the pivot, front (-Y) and bounds of the old one (tolerance 1 stud; backdrop 2 %), and the collision policy:
the fortress pieces export the same Box proxies, the backdrop has none, the cave keeps the tunnel lane and snap points (its proxy
boxes are new: wall L, wall R, roof). The cave is open at the back like the old one. Openings are checked against the visual mesh: the postern volume is x -5..5, y -14..1,
z 0..12 (the old declared door volume, extended to just before the old back of the mouth at y 1.2), the cave volume is the old
declared tunnel lane.

## What a later swap needs (not done here)

The 13 old peak and dwarf models ship inside the uploaded bundles `eldoria-kit-peak-1` and `eldoria-kit-dwarf-1`
(`assets/catalog/roblox-kit-bundle-ids.md`). Replacing them needs, in this order:

1. upload of the single models (done 2026-12-28; the collision GLBs are not uploaded);
2. a new bundle (`tools/gen/bundle_kit.py`: the id prefixes must select the new ids) and a new manifest;
3. edits in `tools/studio/vr_kitplace.luau` (around lines 340, 622, 764 and 1042);
4. review of `tools/studio/vr_strongholds.luau` and `tools/studio/vr_dwarfhalls.luau` (around lines 417 and 646: scaled battlement
   ledge and crown gable);
5. review of `tools/design/fortress_plans.py` and `tools/gen/dwarf_assembly_preview.py`.

For the cave additionally: `tools/gen/surprise_manifest.py` and `docs/maps/SURPRISES-MANIFEST-elves.json`, and a new row in
`assets/catalog/roblox-surprise-asset-ids.md` (the visual model is already uploaded, its collision GLB is not).

## Surprise tooling

`env-surprise-elf-glow-cave-mouth-b` is checked like every surprise piece (`tools/collision-spec.mjs`), but it is not on a trim
sheet. Its visual model is uploaded, its collision GLB is not. `tools/gen/fill_surprise_catalog.py` (would overwrite its sidecar) and `tools/gen/surprise_assets_table.py`
(would list it as uploaded and on a trim sheet) skip specs whose generator is `toy_peak_replacements.py`.

## Known limits

- Collision proxies are the old boxes; they were shaped for the old rock, so invisible collision can stick out of the new silhouettes
  and parts of the new rock can be walked into. `surfaceCoverage` per asset is in the specs.
- The walk to the side door: in the assembled fortress the postern rock reaches into the strip x -90..-60, y -12..-6 (the old rock
  does too); the door volume itself is free.
- The new masonry is light grey with gold; the old dwarf facade modules that are not replaced here are dark, so a partial swap mixes
  two styles.
- Rear sides that sit against rock or a wall (turret, crown gable) are plain.
- The cave has moss where the fortress rock has snow. It is a short open passage: through it one sees what stands behind.
- The backdrop ranges use 3000 to 4500 triangles per range (old: about 11700); the foot is a low flat apron.
- `Col` holds sRGB numbers (Roblox is assumed to read COLOR_0 as sRGB, the glTF specification says linear). The render script
  converts them for the previews; `assets prepare` renders (`back.png`, `side.png`) do not and look paler. In the Studio load check
  the colours were right with `MeshPart.Color` white.
- The load check covered bounding boxes (scale) and vertex colour only. Glow parts need Material Neon set by hand; collision,
  placement and walking are unchecked.
