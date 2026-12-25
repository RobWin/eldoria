# Weapon assets

How a weapon of the environment library becomes a single Roblox weapon asset.
Status (labels used below: MEASURED = observed in this session, in Studio or by script;
REPORTED = stated by another session or the catalog, not checked by this session; UNKNOWN =
not tested):

**Superseding note (2026-12-25):** the melee models of all 52 `WeaponDefs` items are uploaded (asset and mesh ids in
`assets/catalog/roblox-landscape-asset-ids.md`). "not uploaded" statements below for these models describe the state when
they were written. Their look in Studio remains unverified.

- v1 Human longsword: imported in a disposable Studio place and uploaded to the owner's
  account (asset 127547414040683, **superseded**, wrong orientation). REPORTED (owner's Studio
  session, catalog `assets/catalog/roblox-landscape-asset-ids.md`).
- v2 (textures pilot): local candidate only, **not imported, not uploaded**.
- v3 (hero, see "v3 hero"): uploaded on 2026-12-21 to the owner's account, with the owner's
  approval, and imported in a disposable code-only Studio place; the measurements are in
  "v3 hero" ("Studio import and upload record"). Not in the Eldoria place; no item template yet.
- Inventory icons (local files only, not uploaded): see "Inventory icons".

## Pipeline

1. **Library** - `assets/source/eldoria-environment-library-v2.blend` (generator
   `tools/gen/upgrade_existing.py`) holds GEAR-001..008 as collections `WEAPON | <name>`.
   The library is only read; it is never saved by the weapon export.
2. **Single asset** - `tools/gen/export_weapon.py` (Blender's bundled Python, headless)
   appends one collection into an empty scene, joins it into one mesh object `Handle`,
   applies the blade-axis pre-rotation and writes a new `.blend` under `assets/source/`
   (it refuses to overwrite) plus a spec under `assets/specs/`. It checks that the
   library's SHA-256 is unchanged.
3. **FBX** - the `Handle` mesh alone is exported through
   `tools/gen/export_vertex_colors.py` `export(..., bake_space_transform=True)`, so colours
   travel as vertex colours (Roblox ignores FBX material colours, see
   `docs/CHARACTER-PIPELINE.md`) and the FBX node carries no rotation. The script reads the
   written FBX back with Blender's `io_scene_fbx.parse_fbx` and asserts one Model `Handle`,
   no Lcl Rotation, a colour layer and (for blade axis -Z) the blade tip at negative z.
   FBX and previews go to the git-ignored `assets/export/handoff/<asset-id>/` and
   `assets/previews/<asset-id>/`.
4. **Local Studio import test** - in a disposable test place only (see below). Done for v1
   by the owner (see "Conventions", Studio-measured items) and for the v3 vertex-coloured and
   textured models (see "v3 hero", "Studio import and upload record"); not done for v2.
5. **Upload** - only with the owner's explicit approval, each time. Uploads are permanent
   and moderated. Record asset ID, provenance and moderation in the asset catalog.

```sh
blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
  --python tools/gen/export_weapon.py -- \
  --asset-id eldoria-weapon-longsword-v1 \
  --out-blend assets/source/eldoria-weapon-longsword-v1.blend \
  --spec-out assets/specs/eldoria-weapon-longsword-v1.json
# throwaway read-back (raw FBX parse + Blender re-import):
blender ... --python tools/gen/export_weapon.py -- --verify-fbx \
  assets/export/handoff/eldoria-weapon-longsword-v1/eldoria-weapon-longsword-v1.fbx
```

Run with `PYTHONDONTWRITEBYTECODE=1`. The candidates and the icons were generated with
Blender 5.3.1 (`C:\Program Files\Blender Foundation\Blender 5.3\blender.exe`, not on PATH);
`mise.toml` pins Blender 5.2.5 (discrepancy not resolved here; the pinned version was not
run, so the mesh hashes and icon pixels are only known for 5.3.1).

## Conventions

- 1 Blender unit = 1 m; 1 stud = 0.28 m. Raw FBX vertices are centimetres
  (`UnitScaleFactor` 1.0 = cm), e.g. the v1 blade tip is raw z = -105.0. **Studio-measured
  (v1):** the FBX arrives 28x too big (cm read as studs); `ScaleTo(1/28)` gives the spec
  size. Stud values in the specs are the intended size after that correction.
- **Studio-measured importer flip (v1):** the RENDERED blade tip lands on part-local +Z
  although the FBX blade is on exported -Z, i.e. the importer effectively rotates 180
  degrees about Y (X and Z mirrored; the guard gem exported on -X appears on +X).
  EditableMesh vertex data does not show this; only rendering does. Vertex colours render;
  MeshParts are centred on the bbox.
- The FBX export uses `axis_forward=-Z, axis_up=Y`: Blender (x, y, z) becomes exported
  (x, z, -y).
- **Grip** - in the source and in Blender the hand grip is at the origin (ROOT empty at
  the origin; the library ROOT sits at (0, 76, 0) and is zeroed in the new file).
- **Blade axis** (`--blade-axis`, default `-Z`): the blade lies along Blender +Y, the blade
  width along Blender Z and the thickness along Blender X, so the export has the blade
  along **-Z**, the width along **Y** and the flat faces facing **+/-X**.
  `--roll 0` maps the library's (x, y, z) to (y, z, x) and puts the guard gem on exported
  **-X**; `--roll 180` is turned 180 degrees about the blade (gem on +X). The candidate uses
  roll 0. `--blade-axis +Y` keeps the library orientation (the plain standard conversion,
  blade along Roblox +Y, flat faces +/-Z); it is implemented but not verified.
- **Characters differ** - `tools/gen/characters/chars_common.py` (`blender_to_roblox`)
  assumes Roblox = (-x, z, y) for characters, 180 degrees from the weapon convention above.
  Characters and weapons must not share an orientation helper.

## Pivot and Grip (open item, owner: melee session)

The weapon-in-hand convention is **preliminary, confirmation pending**; the melee session
owns it and will verify any imported Handle in Studio. Its preliminary target: blade along
Handle-local -Z, flat faces +/-X, Handle origin at the hand grip, `Tool.Grip` authored by the
melee session. Merged on `main` (PR 79, PR 90): `src/shared/Eldoria/WeaponGrips.luau`
sets the sword pitch to Rx(-70) (Rx(-50) remains only for the LEGACY prototype path), and
`src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau` holds an interim code-mesh
longsword v3 (mesh 140629651417842, `gripPosZ = 1.491`) for `IronSword`, built into a
`Tool.Grip` by `src/server/EldoriaServer.server.luau`. This slice does not author
`Tool.Grip` and does not change those files.

The Roblox importer centres a MeshPart on its bounding box (measured in Studio for v1 by
the owner; the same convention is used in
`assets/specs/characters-human-v2-attachments.json`). The mesh alone therefore cannot put
the Handle pivot at the hand: **the pivot is the bbox centre**. The Grip owner must use the
offsets relative to the bbox centre recorded in the spec (`exportedCoordinates.relativeToBboxCentre`).
For the longsword v1 (exported axes; bbox centring and the X/Z flip were later measured in Studio, see above):

| Point | Exported (m) | Relative to bbox centre (m) | Relative (studs) |
| --- | --- | --- | --- |
| bbox centre | (-0.0055, 0, -0.4175) | 0 | 0 |
| grip | (0, 0, 0) | (0.0055, 0, 0.4175) | (0.02, 0, 1.491) |
| bladeBase | (0, 0, -0.17) | (0.0055, 0, 0.2475) | (0.02, 0, 0.884) |
| bladeTip | (0, 0, -1.05) | (0.0055, 0, -0.6325) | (0.02, 0, -2.259) |

bladeBase/bladeTip are the min/max along the blade axis of the vertices with the material
named exactly `Neutral | steel` (matches the builder's loft from 0.17 to 1.05 m).

### Studio import steps (recipe; done for v1 and v3 in a disposable place, disposable test place only)

1. 3D Importer; correct the measured 28x scale (`ScaleTo(1/28)`), then check size (about
   0.33 x 1.46 x 4.52 studs for v1). v1 renders with the blade on part-local +Z (importer
   flip, see Conventions); v3 is exported pre-flipped (see "v3 hero").
2. Name the MeshPart `Handle`; it is vertex-coloured, not textured. There is no emissive
   material on this asset (the gems are plain `Greenvale | steel blue`), so no Neon step.
3. Add an Attachment `Blade` at the bladeTip offset (or between base and tip as the melee
   trail needs) and optionally `GripPoint` at the grip offset. FBX cannot carry attachments
   and no dummy geometry is added.
4. Put it in a Tool named after the ItemData key; the melee session authors `Tool.Grip`.

## Item mapping (PROPOSED)

The registry items below exist only on the unmerged branch `origin/feat/item-registry`;
`main` has `IronSword` and `OldSword`. No `ItemData`/registry change is made here.

| Item id | Library asset | Note |
| --- | --- | --- |
| HuntersLongsword | GEAR-001 Human longsword | verified fit; exported as `eldoria-weapon-longsword-v1` |
| ThornwoodDagger | GEAR-008 | the asset is a pair; needs a single-dagger split |
| IronboundMace | GEAR-003 Dwarven rune warhammer | mismatch: mace vs hammer |
| AshgroveShortbow | GEAR-002 Elven yew recurve bow | mismatch: long recurve, not short |
| StormcallerStaff | GEAR-007 arcane staff | - |
| (none) | shield, crossbow, cleaver | no registry items |

Visual review notes from the earlier contact sheet (not re-reviewed here): the longsword is
the best weapon; the dagger asset is a pair; the cleaver is weak.

## Textures (pilot)

Slice T1 of the texture pilot: the longsword gets one UV set and baked PBR maps, previewed
locally. **No FBX export, no Studio import, no upload and no `src/` edits in this slice.**
Asset id `eldoria-weapon-longsword-v2-textured`, status `candidate - not uploaded`.

```sh
PYTHONDONTWRITEBYTECODE=1 blender --background --factory-startup --disable-autoexec \
  --python-exit-code 1 --python tools/gen/bake_weapon_textures.py --
# second-process determinism check (bakes the saved v2 file into any directory):
blender ... --python tools/gen/bake_weapon_textures.py -- --bake-only <dir>
```

- **Source** - reads `assets/source/eldoria-weapon-longsword-v1.blend` (unchanged, SHA-256
  checked before/after; the library is checked too) and writes the new
  `assets/source/eldoria-weapon-longsword-v2-textured.blend` (refuses to overwrite) and
  `assets/specs/eldoria-weapon-longsword-v2-textured.json`. The v2 file is saved with
  `common.save_blend` before any image node exists and is never re-saved; it holds the
  procedural bake materials (no image nodes, no absolute paths).
- **Mesh / UV** - triangulated (BEAUTY) before unwrap: still 634 triangles. One UV layer
  `UVMap` (smart project 66 deg, then `pack_islands`), all UVs in 0..1, 0 overlapping
  triangle pairs, 56 islands, 266 seam edges (11.0 m), coverage 0.47, texel density
  about 1232 px/m at 1024 (islands 994..1297).
- **Materials** - the four slot names and their order are kept (`export_weapon.py` keys on
  them). Colour: painted mottling, honed light cutting edges and darker fuller on the
  blade (from the measured blade cross-section), helical leather wrap, Bevel-node edge
  wear with a warm tint and local-AO cavity darkening. Normal: Bevel node (+ bump on
  leather wrap and a faint hammered bump on gold). **Metalness deviates from v1:**
  v1 uses Metallic 0.5 for steel/gold/gem; v2 bakes steel 1, gold 1, leather 0, gem 0 so
  the MetalnessMap is binary.
- **Maps** - `assets/export/textures/<id>/<id>_{color,normal,roughness,metalness}.png`
  (git-ignored), 1024x1024, 8-bit, no alpha; colour RGB sRGB, normal RGB Non-Color,
  roughness/metalness 1-channel grey Non-Color. Cycles CPU, 64 samples, seed 0, no
  adaptive sampling, no denoise; colour/roughness/metalness via EMIT passes. Every run
  bakes twice into separate temp dirs and compares SHA-256 (identical).
- **Assertions** - normal map OpenGL (+X right, +Y up = +V, +Z out): bake axes
  POS_X/POS_Y/POS_Z, and a sign test at bevelled convex edges of flat-shaded faces
  (green channel agrees with +V in 123 of 128 samples, the DirectX reading in 5); flat
  blade texels far from creases are exactly (128,128,255); the metalness map has only
  0 and 255.
- **Previews** - `assets/previews/<id>/` (git-ignored): Eevee front/side/rear/three-quarter
  with the baked maps (grey studio world, warm key + warm rim + cool fill) and a
  ViewportFrame-like icon (uniform ambient + one directional light approximating the
  ViewportFrame default Ambient/LightColor, transparent, `icon-256.png`, `icon-512.png`).
  Eevee is not Roblox rendering.
- **Provenance** - procedural, generated by `tools/gen/bake_weapon_textures.py`; no
  concept-board pixels used. Licence string = `export_weapon.LICENSE`. The concept boards
  are local style references for judging only; they are not in the repository.
- **Deviation from AGENTS.md** - `mise run assets prepare` / `tools/blender_asset.py` is
  not run for the v2 id: it would overwrite the previews with untextured renders. `mise
  exec` fails (installed mise older than `min_version`); the run used Blender 5.3.1
  directly while `mise.toml` pins 5.2.5.

### Unknowns after the v3 Studio test (not claimed)

The v3 test (see "v3 hero", "Studio import and upload record") answered: the textured
import carries no SurfaceAppearance (it must be added), a SurfaceAppearance with the four
maps renders, and a re-exported textured mesh keeps the same size and 28x scale. Still
UNKNOWN:

- Effect of the normal and metalness maps inside a ViewportFrame (reportedly only albedo +
  normal are reliable there); the one ViewportFrame test was a lossy screenshot with one
  light setting. A metalness-1 blade may read differently than in the Cycles icon.
- Behaviour under the real game lighting (Future / Soft / Realistic) and frame time.
- SurfaceAppearance combined with vertex colours: not applicable to the textured FBX (it has
  no colour layer); not tested for the vertex-coloured one.
- The grip in the real game with an item template (not built in this batch).
- SurfaceAppearance cannot be changed by scripts at runtime; it has to be set on the
  MeshPart in Studio/importer.

### Plan for the Studio test (Slice T2, historical)

T2 was planned for the v2 mesh. It was carried out for v3 instead (see "v3 hero"): FBX
import into a **disposable** test place, SurfaceAppearance with the four maps added by hand.
Not yet done: LightingStyle and frame time checks. Record asset IDs, licence and moderation
in the asset catalog (the Landschaft session owns
`assets/catalog/roblox-landscape-asset-ids.md`; this document only mirrors it). Lighting
writers stay the two existing owners (EldoriaDayNight / EldoriaWeatherFX).

## v3 hero

Asset id `eldoria-weapon-longsword-v3`, status `uploaded to the owner's account and imported
into a disposable Studio place (2026-12-21); no item template, not in the Eldoria place`.
Owner decision 2026-12-21: improve the sword first, then export once with the corrected
orientation; no second upload of v1. Note: `assets/specs/eldoria-weapon-longsword-v3.json` is
generator output and is **stale** against this section (it predates the upload and Studio
measurements, e.g. it still says not uploaded and predicted orientation); it is not
hand-edited, a regeneration would refresh it. Generator `tools/gen/build_longsword_v3.py` (imports
`bake_weapon_textures.py`, `export_weapon.py` and `export_vertex_colors.py` unedited).

```sh
PYTHONDONTWRITEBYTECODE=1 blender --background --factory-startup --disable-autoexec \
  --python-exit-code 1 --python tools/gen/build_longsword_v3.py -- [--force] [--single-bake]
```

- **Geometry** - built from scratch (procedural tables, own design), not from the library
  or v1/v2. 1096 triangles (cap 1500), four material slots in the v1 order. Blade 0.132 m
  wide (v1 0.096, +37.5%) with a clipped-diamond section, honed edge bevels and a geometric
  fuller that runs out before the point; crossguard 0.448 m (v1 0.408, +9.8%) with flared,
  scrolled ends and a raised emblem plate with a cabochon on BOTH faces (identical, so the
  importer flip does not move it); faceted octagonal pommel with cabochons on both faces;
  oval smooth leather grip between two gold ferrules. Length 1.315 m (v1 1.265, +4%).
  Two builds give the same mesh hash before UV/bake.
- **Dropped to stay well inside 1500 triangles** - grip ridge/wrap geometry and engraving
  geometry (both in the maps instead), rivets/pins, separate finial knobs on the guard
  ends, a second gem pair on the guard arms.
- **Surface** - own v3 bake materials, v2 bake recipe otherwise (one UV layer, Cycles CPU
  seed 0, 64 samples, no denoise, no adaptive sampling, OpenGL normal, 1024 PNG, two bakes
  hashed identical). Gold: procedural arc/scroll engraving and sunburst rays around the
  emblem cabochon in colour, roughness and normal (gold only); edge wear as a soft
  10 mm Bevel-node gradient. Steel: scratches in colour and roughness only (flat steel
  normal texels stay exactly (128,128,255)), lighter honed edges and rim gradient, darker
  fuller. All materials: painted warm key / cool shadow tint and a wide-AO gradient in the
  colour map. Checks: UVs 0..1, 0 overlaps, 99 islands; OpenGL sign test 624/655 (Y) and
  640/668 (X); metalness only 0/255.
- **Orientation** - the .blend keeps the v1/v2 axes (blade Blender +Y). The export copy is
  turned 180 degrees about Blender Z, so the FBX has the blade on exported **+Z** (raw tip
  z = +107.5 cm, asserted against the steel tip and the full predicted bbox). With the
  Studio-measured X/Z flip this predicted the rendered blade tip on part-local **-Z**,
  flat faces +/-X, width along Y. Predicted rendered offsets from the bbox centre (pivot):
  grip (0, 0, +1.491) studs, bladeBase (0, 0, +0.902), bladeTip (0, 0, -2.348). The tip on
  -Z is now MEASURED for v3 (marker test, see the record below). The bladeBase offset is
  predicted, the tip -2.348 is half the measured length (DERIVED), and the grip offset
  (0, 0, +1.491) is reported by the weapon-pose session as Studio-measured (see REPORTED).
- **Exports** (git-ignored) - `assets/export/handoff/<id>/<id>.fbx` (vertex colours via
  `export_vertex_colors.export(bake_space_transform=True)`, 4 materials, 4 distinct colours)
  and `<id>-textured.fbx` (own export call, `colors_type="NONE"`, one material slot, one UV
  layer, no colour layer). Both: one Model `Handle`, no Lcl properties, cm units. Maps in
  `assets/export/textures/<id>/`, previews in `assets/previews/<id>/`.
- **Concept comparison (words only, rule LS-5)** - shape: v3 closes most of the blade gap
  (broad, fullered blade) and adds flared/scrolled guard ends, an emblem plate and a more
  ornate pommel, but the guard arms are still slimmer and less chunky than the concept and
  the scrolls read as thin hooks; the pommel is faceted rather than sculpted. Surface: the
  painted gradients and engraving help, but the engraving reads as generic procedural
  circles, not designed ornament, the blade rim-light is still weaker than the concept's
  painted highlight, and the blade value range is grey rather than bright silver.
### Studio import and upload record (2026-12-21)

All uploads are on the owner's account, moderation `Approved`, each with the owner's
approval. The catalog rows live in `assets/catalog/roblox-landscape-asset-ids.md` (the
Landschaft session owns them; the catalog notes the source commit is not recorded for the
two FBX models). The status `Approved` of the two Landschaft uploads (`124338075600887`,
`114076018418256`) was read by the weapons session through an Open Cloud metadata GET on
2026-12-21 (owner account, state Active); no artifact stored. The catalog's own Open Cloud
note (lines ~64-65) covers the weapons session's uploads.

| Item | Asset ID | Note |
| --- | --- | --- |
| v1 Model | `127547414040683` | Superseded (wrong orientation). |
| v3 vertex-coloured Model | `70744798453707` | Uploaded by the weapons session. Mesh `rbxassetid://140629651417842`. |
| v3 vertex-coloured Model (duplicate) | `124338075600887` | Uploaded by the Landschaft session, duplicate of the above. |
| v3 textured Model | `114076018418256` | Landschaft session upload; the source FBX is not recorded in the catalog. MeshPart.MeshId `rbxassetid://117587647627923`. |
| v3 colour map (Image) | `125457486561526` | Procedural, own design. |
| v3 normal map (Image) | `73738136587520` | The first check showed moderation "Reviewing", then Approved minutes later. |
| v3 roughness map (Image) | `122277018913106` | |
| v3 metalness map (Image) | `81224006258778` | |

- **MEASURED** (this session, Studio, disposable code-only place, 2026-12-21; I imported and
  inspected `114076018418256` and `70744798453707` myself; **no artifact stored**: no
  screenshot or log is committed):
  - v3 vertex-coloured Model `70744798453707`: the FBX imports 28x too big; `ScaleTo(1/28)`
    gives 0.339 x 1.599 x 4.696 studs, which equals the spec. The rendered tip lies on
    part-local -Z (marker test). Vertex colours render.
  - v3 textured Model `114076018418256`: the import brings **no SurfaceAppearance** and an
    empty TextureID; same size and the same 28x scale. MeshPart.MeshId read via a Studio
    script: `rbxassetid://117587647627923`.
  - A SurfaceAppearance with the four Image assets on that MeshPart renders (silver blade,
    fuller, gold guard, leather grip, blue gems) in the 3D view and inside a ViewportFrame
    (lossy screenshot test, one light setting).
- **DERIVED**: tip -2.348 and pommel +2.348 studs are 4.696 / 2 (half the measured length),
  not separately read from Studio.
- **REPORTED** (weapon-pose session; `docs/MELEE-ANIMATION.md` lines ~608-615 record it as
  Studio-measured, read only, `LoadAsset` of `70744798453707`; this session did not
  re-measure it): scaled size 0.339 x 1.599 x 4.696, tip on part-local -Z, flats X, guard
  and edge axis Y, grip point (0, 0, +1.491) from the centre, no extra rotation, 2945
  vertices. Pose clearance with a pitch-only Rx(-70) grip comes from a box-proxy
  approximation (pommel to torso 0.34-0.50 studs, blade 1.04 above terrain, no
  penetration), not from the real mesh. So the grip offset (0, 0, +1.491) is REPORTED as
  Studio-measured by that session; the bladeBase offset stays predicted.
- **REPORTED** (catalog and this session): the two Landschaft uploads were checked only by
  Open Cloud metadata (Approved, owner account); their import was checked only as listed
  under MEASURED above.
- **UNKNOWN**: see "Unknowns after the v3 Studio test".

## Inventory icons

`tools/gen/render_weapon_icon.py` renders inventory icons from a textured FBX plus its four
baked maps (Blender bundled Python, headless, Cycles CPU). Local files only: **not uploaded,
not in the catalog, not wired to UiKit**; an upload needs the owner's explicit approval per
upload and a catalog entry (`docs/UI-DESIGN.md`).

```sh
PYTHONDONTWRITEBYTECODE=1 blender --background --factory-startup --disable-autoexec \
  --python-exit-code 1 --python tools/gen/render_weapon_icon.py -- \
  --fbx assets/export/handoff/<id>/<id>-textured.fbx \
  --textures assets/export/textures/<id> --asset-id <id> [--spin 90] [--tilt 38]
```

- **Outputs** - only `assets/previews/icons/<id>/` (git-ignored; the script refuses paths
  outside it and never uses the `assets/previews/<id>/` directory that the generators wipe
  with `--force`): `icon-<id>-1024.png` (RGBA, transparent), `icon-<id>-256.png`, `-128.png`,
  `-64.png`, and the required `preview-dark-1024.png` (opaque, dark backdrop).
- **Look (pinned)** - fixed rig: three area lights (key (-3,-4,4) 450 W warm, fill (4,-4,1)
  120 W cool, rim (3,3,3) 300 W warm), world colour (0.5, 0.55, 0.65) strength 1.3, spin 90,
  tilt 38 (the former prototype environment defaults, now explicit argparse defaults), camera
  lens fitted to the tilted bounding box. Cycles CPU, seed 7, 96 samples, adaptive sampling
  on (threshold 0.01), no denoise, AgX view transform, look None, exposure 0, gamma 1,
  dither 1.0.
- **Transparency** - the dark preview is rendered first; the backdrop plane is then hidden
  from camera rays only (it still bounces light) and the sword is rendered ONCE at 1024 with a
  transparent film. The 256/128/64 icons are a premultiplied box downsample of that render
  (un-premultiplied afterwards).
- **Longsword v3 check results (Blender 5.3.1)** - the dark preview matches the owner-approved
  `icon-render-1024.png` exactly over the sword mask (62970 px, mean 0, max 0 of 255; and
  also over the full frame). Two complete runs give pixel-equal outputs (all five files, max
  difference 0; file hashes are not compared because PNG metadata varies). At 64 px there are
  197 partially transparent pixels; premultiplied downsampling keeps their mean luminance
  at 148.8 against 97.9 for a plain straight-alpha average, i.e. no dark fringe from the
  filter (the darkest partial pixel with alpha > 0.1 has RGB about 57/48/51 at alpha 0.17;
  the 1024 render itself has opaque pixels as dark as luminance 22-33, so dark edges are
  plausibly real shading, not checked pixel by pixel). No visual check on light and dark
  slot backgrounds beyond the composite numbers was made.
- **Honest limits** - Cycles, not Roblox rendering: UiKit/ViewportFrame draws will look
  different (lighting, no AgX, no real normal/metalness response, see Unknowns). One pose
  (spin/tilt) per weapon, chosen for the longsword; other weapons need their own pose review.
  The downsample runs in display-encoded (sRGB) values, not linear. No glow/emissive. Rendered so far: the longsword v3 and the Orc iron cleaver v3 (see below). The
  mise-pinned Blender 5.2.5 was not run; results are only known for 5.3.1. Icons have not
  been compared in a real inventory slot (UiKit draws code icons at 64 px, grid cells are
  about 51 px).

## Orc iron cleaver v3

Asset id `eldoria-weapon-cleaver-v3`; status `candidate - not uploaded, not imported in Studio`.
Generator `tools/gen/build_cleaver_v3.py`, shared module `tools/gen/weapon_bake_lib.py` (per-material
table, generic material builder, `check_maps`, `fbx_asserts`, `frames`; imports the generic parts of
`bake_weapon_textures.py` unedited; the longsword v3 files are untouched and no equivalence with a
longsword re-bake is claimed). Run like the longsword generator (`--force`, `--single-bake`).
Spec: `assets/specs/eldoria-weapon-cleaver-v3.json` (generator output); source
`assets/source/eldoria-weapon-cleaver-v3.blend`.

- **Geometry** - rebuilt from scratch (own design); the library collection `WEAPON | Orc iron
  cleaver` (library SHA unchanged) is a proportion/orientation reference only. 1916 triangles, cap
  3000 (owner decision for accessories, `docs/ASSET-PIPELINE.md:13`; the owner should confirm the weapon
  budget). Five materials: iron, steel (cutting bevel, 0.03 m wide), bone haft/rivet/spine tooth, hide
  wrap, fur tuft; no rust material (rust exists only in the baked colour/roughness maps, so the
  vertex-colour FBX has no rust). Squared toe and a hooked spine corner; no through-hole (the loft cannot).
  Size 0.546 x 1.211 x 4.471 studs (0.153 x 0.339 x 1.252 m), one `Handle`, one UV layer (151 islands,
  0 overlaps, all in 0..1). No emission (none in the library). Mesh SHA-256 `163350e3ba6a77e6...`.
- **Orientation (PREDICTED, provisional: only sword/axe holds exist in game)** - library head +Z, edge
  +X, thickness Y; build frame = library (y, z, x): head +Y, edge +Z. FBX raw: head on +Z, cutting edge
  on +Y (both asserted from the read-back). Predicted rendered: head -Z, edge +Y, flats +/-X. Predicted
  grip offset (-0.001, -0.173, +1.479) studs from the bbox centre. Which flank carries the edge in a hold
  is unverified.
- **Maps** - iron/steel metalness 1, others 0 (map only 0/255). Iron albedo `#454342` (FIX run: was
  `#5F5A56`; painted key/gradient light cut because the baked iron came out pale) instead of the
  library's 0.04 (black at metalness 1). Measured at the iron triangle centroids: baked iron median
  64/58/56 (was about 93/85/82 to 120/110/100), roughness median 0.43 (was 0.61); steel 136/138/141.
  UNVERIFIED: an albedo <= ~75 at metalness 1 may render very dark in Roblox; nothing is verified in
  Studio. Rust is noise/cavity-masked in colour + roughness only and stays metal 1 (simplification).
  Checks: OpenGL sign test 556/577 (Y), 680/751 (X); flat steel texels pass; metalness binary. Two
  bakes give identical PNG hashes. `mise run test:assets` could not run (mise 2026.12.4 is older than
  required); `node --test tests/glb.test.mjs` passed 5/5 on Node 20.17; `assets prepare` skipped.
- **Honest gaps** - still a heavy saw-backed slab rather than a hero cleaver: faces are flat and plain,
  the head is a squared slab with one step, rust is blotchy noise, hammer marks are weak, the fur is a
  spiky ring, no hang hole, no glow. Icon: `assets/previews/icons/eldoria-weapon-cleaver-v3/` with spin
  90 / tilt 38 (spin 60 / tilt 30 renders pale grey, spin 90 / tilt 20 is more upright but narrower).
  Local only, not uploaded.

## Dagger set

Generator `tools/gen/build_dagger_set.py` (one parametric builder, per-dagger `PARAMS` table; run with
`--only <id>`), shared module `tools/gen/weapon_bake_lib.py`. Status: **models built locally, not uploaded,
not imported in Studio** (WEAPON-ARSENAL state `wip`). Stage 2a-1 covers H05 and H06 only; D05 and G03 follow.

| Arsenal | Asset id | Tris | Predicted rendered size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs, X, Y, Z) | Mesh SHA-256 | PNG SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- |
| H05 | `eldoria-weapon-hunting-dagger-v3` | 536 | 0.093 x 0.357 x 1.9 | (0, 0, 0.6) | `76be582ad88d7267` | c `6cffa51725d13120` n `e3a115193dd473c9` r `e62176d380fe7240` m `38f351d0379c43e9` |
| H06 | `eldoria-weapon-rondel-dagger-v3` | 386 | 0.252 x 0.252 x 1.9 | (0, 0, 0.668) | `bd3d714531f9e192` | c `12a1e00604ac0b0e` n `aaec9136e07b8306` r `947d2bf503c5873b` m `df86fa7ee52c3cee` |

- Frame and signs as the cleaver: tip on rendered -Z (raw FBX +Z, asserted), flats +/-X, guard axis Y,
  origin at the middle of the grip; offsets are PREDICTED from `frames()`, not Studio-measured. The "edge
  on raw +Y" assert is switched off for daggers (symmetric about the guard axis, `check_edge_y=False`).
- Grip position: the hilt is built at natural proportions, so the grip middle sits about 0.15-0.18 x length
  from the pommel, not the 0.25-0.30 of the brief. The melee session's dagger pitch -70 / gripPosZ 0 is their
  data and UNVERIFIED against these models.
- Looks: H05 steel clip-point blade, brass bar guard and pommel cap, wood grip with brass pins; H06 dark steel
  diamond blade, disc guard and disc pommel, dark wood grip with brass collars. No emission (no glow).
- Bevels scale with the blade width (geometric edge bevel 8-9 % of width; node bevels 0.0014-0.0018 m,
  recipe radii x0.4); steel albedo medians (sampled) are below 140, dark metal around 75-80.
- Checks: two builds and two bakes give identical hashes, OpenGL sign test and flat-texel check pass,
  metalness binary, one UV layer in 0..1 without overlaps, FBX read-back asserts pass. `mise run test:assets`
  was not runnable (mise too old); `node --test tests/glb.test.mjs` passed 5/5; `assets prepare` skipped.
- Honest gaps: no fuller, engraving or glow; H05 clip point is a plain slab cut; scratch noise reads as cracks on
  large flat faces (visible on both daggers: the H05 brass guard and blade flats, and the H06 discs); the rondel discs are plain; icons (spin 90 / tilt 38, local only
  in `assets/previews/icons/<id>/`) read as daggers at 64 px but the small guard is weak on dark backgrounds
  for H06. Nothing is verified in Roblox (orientation, grip, dark metal albedo).

## Sword set

Generator `tools/gen/build_sword_set.py` (parametric straight-sword core) plus ONE param file per sword in
`tools/gen/sword_params/<name>.py` (geometry, "Sword | ..." materials, icon pose); the spec records SHA-256 of the
core, that sword's param file and `tools/gen/weapon_bake_lib.py` (unedited). `--mesh-only` prints dims, tris, UV
islands and the flat-candidate count and writes nothing under `assets/source`. Status: **models built locally,
not uploaded, not imported in Studio** (WEAPON-ARSENAL state `wip`). H02 Arming sword and H03 Bastard sword
(`bastard_sword.py`: ridge blade, brass guard, welded-torus ring pommel) are built; each spec records its own param
SHA (H03 was added without touching the core or the H02 param/outputs).

| Arsenal | Asset id | Tris | Predicted rendered size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs, X, Y, Z) | Mesh SHA-256 | PNG SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- |
| H02 | `eldoria-weapon-arming-sword-v3` | 302 | 0.147 x 0.643 x 3.7 | (0, 0, 1.571) | `4263bc18255b9d3e` | c `b4084c37e2d853ca` n `10c8e28e7f225844` r `49032193140efb6a` m `d41bd0d6e6c84deb` |
| H03 | `eldoria-weapon-bastard-sword-v3` | 578 | 0.073 x 0.821 x 4.299 | (0, 0, 1.383) | `c7921eefd6e5ef4e` | c `7ab043880b4c9537` n `057c711228d8535a` r `cadaff6d9bd7c21f` m `588f964839bfe660` |

- H02 look: plain narrow flat-hexagon blade (no fuller), simple iron crossguard, dark leather wrap, small iron disc
  pommel; clearly narrower and plainer than H01 (gold guard, gem pommel, broad fullered blade). Frame and signs as
  the cleaver/daggers (tip rendered -Z, raw FBX +Z asserted); offsets PREDICTED, not Studio-measured.
- Numbers: 23 UV islands, ~1411 px/m, node bevel 0.0024 m (steel) / 0.0022 (iron), steel albedo median 120,
  iron 61, leather 32; two builds and two bakes identical, sign test 115/115 (X) and 130/130 (Y), flat-texel
  deviation 0, metalness binary, FBX read-back asserts pass, `check_asset` ok. `mise run test:assets` not
  runnable (mise too old); `node --test tests/glb.test.mjs` passed 5/5; `assets prepare` skipped.
- Icon: spin 90 / tilt 38, local only (`assets/previews/icons/eldoria-weapon-arming-sword-v3/`). Reviewed at 256 and
  64 px on light and dark backgrounds next to H01: the blade and guard read, the dark iron guard and pommel are
  weak on a dark background at 64 px.
- Honest gaps: no fuller, engraving or glow; very simple silhouette (302 tris); the leather wrap is texture only;
  nothing is verified in Roblox (orientation, grip, dark-metal albedo at metalness 1). Blade scratches read as crack-like
  "Y" marks near the guard; the pommel disc reads as a bolt head in profile; the geometric edge bevel is about 15% of the
  blade width per side (bevelFrac 0.30 of half-width), wider than the 8-9% of the brief; guard and pommel nearly vanish at
  64 px on dark; icon determinism was rendered once and not re-run.
- H03 look: tapered ridge (octagon) blade with a central ridge on each face, brass crossguard, long dark leather
  two-hand grip (about 0.18 m), welded-torus ring pommel in brass; 4.30 studs; differs from H01 (gold guard, gem pommel,
  broad fullered blade) and H02 (iron guard, disc pommel). Numbers: 33 UV islands, ~1290 px/m, node bevel 0.0024 m
  (steel) / 0.0022 (brass), steel albedo median 119, brass 90, leather 35; two builds and two bakes identical, sign
  test 54/56 (X) and 82/84 (Y), flat-texel deviation 0 (12 flat candidates), metalness binary, FBX asserts and
  `check_asset` pass. SHAs in the spec: core `ad301c37`, param `9b42239b`, lib `8ddb19dc`. Tests before the run:
  stylua ok, source inventory OK (93 files), lune 869 passed / 0 failed, `node --test tests/glb.test.mjs` 5/5;
  `mise run test:assets` not runnable, `assets prepare` skipped.
- H03 icon: spin 90 / tilt 38 (the param values), local only. At 64 px on light and dark next to H01/H02 the thin blade,
  brass guard and grip read; the ring pommel is only a few pixels and faint, and the leather grip is dark on dark.
- H03 gaps: the blade edge comes from the octagon taper (bevelFrac 0), so the geometric edge bevel is not at the 8-9%
  target (node bevel 0.0024 m is about 3.9% of the 0.062 m full blade width); crack-like Voronoi scratches are visible on
  the brass guard ends and as pale streaks on the blade; the central ridge is barely visible in renders; the 64 px ring pommel is a faint blob; the worker did not re-view the final renders (the acceptance review did); no fuller/engraving/glow; the grip wrap is texture only; icon determinism rendered once, not
  re-run; one tuning single-bake plus the final run, pose not tuned further; the spec keeps the core's strings
  "fuller (H02 plain by design)" and "(stage 3a run)" (frozen core, not hand-edited); nothing is Studio-verified
  (orientation, grip, scale, dark-metal albedo at metalness 1).

### Sword core v2 + E01

Generator `tools/gen/build_sword_set_v2.py` is a copy of the frozen v1 core (`build_sword_set.py`, untouched) with
its own param dir `tools/gen/sword_params_v2/<name>.py` (`--sword <name>`, `--mesh-only`, `--force`, `--single-bake`,
success marker `SWORD_OK <id>`). It derives its paths from `__file__`, refuses `--force` on protected outputs, and its
static PROTECTED list covers the accepted v1 sword, dagger and cleaver files and the hatchet blend/spec (build_sword_set_v2.py:66), but NOT the v2 outputs of E01, E02, D01, D02, O01, G01, U01 and G02; the axe core (build_axe_set.py:53-64) does not protect the axe outputs of H08, O09 and D08 (--force can delete them; their textures/previews are git-ignored and unrecoverable). Status: **E01 built locally, not uploaded, not
imported in Studio** (WEAPON-ARSENAL `wip`). **E02 Elven shortsword was built later, see "Sword batch S1"
below.**

| Arsenal | Asset id | Tris | Size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs) | UV islands | Mesh SHA-256 | Texture SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| E01 | `eldoria-weapon-leaf-blade-sword-v3` | 1600 | 0.084 x 0.656 x 4.30 | (0, 0, 1.418) | 34 | `2d84ba351594eec2` | c `34237b5d5c25740d` n `29c75d4ec613bbf6` r `4e42a5dbda86e941` m `70b44b73eb6b3e55` |

- Other hashes: `.blend` `0a54b02b56d1b0bb`, vertex-coloured FBX `ad49326edf1065f1`, textured FBX `c8c52995e53a94d6`.
  Grip frames (PREDICTED, importer-centred rendered frame): grip 0, 0, +1.418 from the bbox centre, tip -2.15, pommel
  end +2.15, guard centre +1.391 (all studs); gripFromPommelEndFraction 0.17. Nothing is Studio-measured.
- SHAs (first 8) recorded in the spec and equal to the files on disk: core v2 `49edc2e6`, E01 param `694910a0`,
  lib `8ddb19dc` (unedited). (The E02 draft param was `2440f880` at that time, it was edited and built in
  batch S1. The draft-stage values 78ae22d3 / 8a0afc38 / 19790279
  changed because the final edits touched the core docstring and status string and put the test results into the two
  params' `testStatus`.) Unchanged: v1 core `ad301c37`, arming `a4c5a05c`, bastard `9b42239b`, axe core `fd365e6a`,
  hatchet `fd14ebf3`, battle_axe `58666008`.
- Numbers: texel density ~1282 px/m (islands 1155-1329), node bevel 0.0024 m steel / 0.0022 silver, steel albedo median
  128, silver 133, leather 42; steel/silver roughness 0.36 / 0.34; two builds and two bakes identical
  (`determinism.identical` true, bake hashes equal the draft single-bake's), sign test 144/144 (X) and 127/127 (Y),
  flat-texel deviation 0, metalness binary, FBX asserts and `check_asset` pass. Final run: Blender 5.3.1, process exit
  code 0 and `SWORD_OK eldoria-weapon-leaf-blade-sword-v3` in the log. Pre-run checks: stylua ok, source inventory OK
  (93 files), lune 869 passed / 0 failed, `node --test tests/glb.test.mjs` 5/5; `mise run test:assets` not run.
- Look: slender leaf blade widest in the upper third with a shallow fuller, silver guard with swept (curled) quillons,
  green leather grip, small leaf-shaped silver pommel; hands oneAndHalf. Icon: spin 90 / tilt 38 (the param pose),
  local only (`assets/previews/icons/eldoria-weapon-leaf-blade-sword-v3/`).
- What v2 adds over v1: guard style `curled` (chamfered tube along a heading-integrated path), pommel style `leaf`
  (lathe profile, oval section), an optional shallow fuller (depth ramps; the width never collapses, otherwise UVs
  degenerate), and the spec keys `itemId`, `weaponType`, `lengthStuds` (from `measure()` of the mesh, gate +/-0.05),
  `hands` (one|two|oneAndHalf), `gripOffsetStuds` (from `frames()`), `edge` ("-Y" = neutral for a double-edged blade)
  and `wearOverlay`; `testStatus`/`droppedOrNotModelled` are read from the param.
- Icon review at 64 px next to H01/H02/H03: on a light background the blade reads, the curled guard is pale and the leaf pommel is only a few-pixel blob (acceptance review); the blade silhouette is close to H02/H03;
  on a dark background the silver guard and pommel are faint and the green grip nearly vanishes (blade still reads).
  Documented, not tuned (no loop). The spec testStatus does not mention that test:assets was not run (not runnable here: mise too old); the spec is frozen, noted here.
- Honest gaps: the guard is a smooth C-hook, not an ornate curl; Voronoi scratches show end-on in the close-up views
  (crack-like marks); the fuller lands too narrow for the 8x bevel rule, so the flat-texel candidates come from the
  unfullered swell (0 candidates inside the fuller zone); the fuller ends are plain linear ramps (no rounded run-out);
  the agreed spec keys are UNVERIFIED: there is no repo evidence, the key names come from a message of the
  combat-animation session; the wearOverlay is a spec field only; no engraving/glow, grip wrap is texture only; the
  icon was rendered once (determinism not re-run); nothing is Studio-verified (orientation, grip, scale, dark-metal
  albedo at metalness 1, `-Y` edge note); the spec draft backup of the earlier single-bake is outside the repo.

### Sword batch S1

Param-only batch on the frozen core v2 (`build_sword_set_v2.py`, `49edc2e6`, unedited) and the unedited lib; new or
edited files: `tools/gen/sword_params_v2/elven_shortsword.py` (E02, was an unbuilt draft, the DRAFT strings were removed
before the first bake), `dwarf_broadsword.py` (D01, new). Both: models built locally, not uploaded, not imported in
Studio (WEAPON-ARSENAL `wip`). D02 was built later, see "Sword batch S2".

| Arsenal | Asset id | Tris | Size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs) | UV islands | Mesh SHA-256 | Texture SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| E02 | `eldoria-weapon-elven-shortsword-v3` | 944 | 0.096 x 0.502 x 3.10 | (0, 0, 1.139) | 29 | `206323cbd727e224` | c `c7e424b0f8310610` n `074f72f9b799ddb2` r `f393fb28b9afed7f` m `ee93a4a9372bf768` |
| D01 | `eldoria-weapon-dwarf-broadsword-v3` | 384 | 0.138 x 0.586 x 3.30 | (0, 0, 1.293) | 23 | `250863fdba2dd447` | c `cc6682841d88ea7e` n `87cf546732f14dc8` r `4c1a0990585bb1ab` m `fc61d827aa6cb36c` |

- E02 other hashes: `.blend` `8dc72289f7b9c501`, vertex-coloured FBX `8c9313c1b3209b75`, textured FBX `76fb5d53ce062796`
  (FBX SHAs change per run because of the Blender header timestamp). Grip frames (PREDICTED, importer-centred rendered
  frame): grip 0, 0, +1.139 from the bbox centre, tip -1.55, pommel end +1.55, guard centre +1.064 (studs);
  gripFromPommelEndFraction 0.132. Nothing is Studio-measured.
- E02 SHAs (first 8, recorded in the spec, equal to disk): core `49edc2e6`, param `b61efaa1`, lib `8ddb19dc`.
  Texel density ~1714 px/m (islands 1524-1768), node bevel 0.0024 steel / 0.0022 silver, steel albedo median 129,
  silver 134, leather 41; two builds and two bakes identical, sign test 81/82 (X) and 86/86 (Y), flat-texel
  deviation 0 (8 samples), metalness binary, FBX asserts and `check_asset` pass. Final run: Blender 5.3.1, exit code 0
  and `SWORD_OK eldoria-weapon-elven-shortsword-v3`; the first bake ran without `--force` (no "refusing"), two
  `--single-bake` iterations before (param tweaks only: stronger leaf swell, more curved guard).
- E02 look: short slim leaf blade (hex section, widest at ~0.64 of the blade), silver guard with swept quillons, green
  leather wrap, round silver ball pommel, one hand. No fuller (differs from E01 by length, no fuller, round pommel).
  Pre-run checks (in the param testStatus, commands actually run): stylua exit 0, source inventory OK (93 files), lune
  869 passed / 0 failed, `node --test tests/glb.test.mjs` 5/5; `mise run test:assets` NOT run (mise too old).
- E02 icon: spin 90 / tilt 38 (param pose), local only (`assets/previews/icons/eldoria-weapon-elven-shortsword-v3/`),
  rendered once. 64 px strip next to H01/H02/E01 (light and dark, viewed): the short leaf blade and the swept guard
  read on light, but the silhouette is close to E01/H02 and the silver guard, ball pommel and green wrap are faint on
  dark (documented, not tuned).
- E02 honest gaps: the guard is a smooth hook, no ornate curl; Voronoi scratches show as crack-like marks in the
  close-up views; the leaf swell is moderate (the blade still reads as a narrow sword at icon size); no engraving/glow,
  wrap is texture only; the agreed spec keys (itemId, weaponType, lengthStuds, hands, gripOffsetStuds, edge,
  wearOverlay) are UNVERIFIED (no repo evidence, names from the combat-animation session); nothing is Studio-verified
  (orientation, grip, scale, dark-metal albedo at metalness 1).
- D01 other hashes: `.blend` `f716506af442aab1`, vertex-coloured FBX `e8c07bf8a550870b`, textured FBX `b24ebf0ab9be29c4`.
  Grip frames (PREDICTED, importer-centred rendered frame): grip 0, 0, +1.293 from the bbox centre, tip -1.65, pommel
  end +1.65, guard centre +1.107 (studs); gripFromPommelEndFraction 0.108. SHAs (first 8, recorded in the spec, equal
  to disk): core `49edc2e6`, param `ee249547`, lib `8ddb19dc`. Texel density ~1507 px/m (islands 1348-1538), node bevel
  0.0024 blade / 0.0022 guard and pommel, albedo medians dark iron 64, guard iron 58, bronze 91, leather 33; two
  builds and two bakes identical, sign test 56/56 (X) and 88/90 (Y), flat-texel deviation 0 (8 samples), metalness
  binary, FBX asserts and `check_asset` pass. Final run: Blender 5.3.1, exit code 0 and
  `SWORD_OK eldoria-weapon-dwarf-broadsword-v3`; first bake without `--force`, two `--single-bake` iterations (second:
  blade widened). Same pre-run checks as E02 in the param testStatus; `mise run test:assets` NOT run.
- D01 look: wide short blade (flat hexagonal section, half width up to 0.040 m, long taper), heavy flat blackened-iron
  bar guard (v2 bar path, identical to v1), bronze ball pommel, leather grip, one hand; dark iron blade with
  `hammer=False`, no rust/pits, flat normal texels (`flat=True`), distinct base colours per material. Icon spin 90 /
  tilt 38, local only, rendered once. 64 px strip H01/H02/E01/E02/D01 (viewed): D01 reads as the widest, darkest blade
  with a visible guard on light; on dark the iron blade is low-contrast but still shows its outline.
- D01 NOT modelled: the rune inlay of the dwarf look (not expressible: the core has one material per role and the
  recipe features are wrap/hammer/grain/rust/pits/streak/gradient/scratches; listed in `droppedOrNotModelled`, not a
  stop), emission, engraving. Gaps: only 384 triangles, so the blade is a plain tapered slab whose tip is visibly pinched (the blade narrows concavely into a thin neck with a nib-like point; found in acceptance review, not fixed) (no fuller, no hammered
  look because flat texels are required); the guard is a plain box-like bar; Voronoi scratch marks as for E02; the
  dark iron albedo (<= 75 at metalness 1) may render very dark in Roblox (UNVERIFIED); agreed spec keys UNVERIFIED;
  nothing is Studio-verified. Both swords: the specs' `testStatus` names the commands run and that `test:assets` was not.

### Sword batch S2

Param-only batch on the frozen core v2 (`build_sword_set_v2.py`, `49edc2e6`, unedited) and the unedited lib. New file:
`tools/gen/sword_params_v2/dwarf_shortsword.py` (D02). Built locally, not uploaded, not imported in Studio (WEAPON-ARSENAL
`wip`). O01 Orc slab sword was NOT started in this batch (tool-use budget); it was built later, see "Sword batch S3".

| Arsenal | Asset id | Tris | Size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs) | UV islands | Mesh SHA-256 | Texture SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| D02 | `eldoria-weapon-dwarf-shortsword-v3` | 318 | 0.210 x 0.529 x 2.90 | (0, 0, 1.218) | 21 | `38eff32f909ecb16` | c `5af63ff8fd4cf190` n `8e389dc583b0dc98` r `e73a262a5fd3b6e3` m `f05e6c27863f5b39` |

- D02 other hashes: `.blend` `73ee8f3c2030b7ec`, vertex-coloured FBX `a122f1ae0f9f72fa`, textured FBX `f26daf85552be42f` (FBX
  SHAs change per run because of the Blender header timestamp). Grip frames (PREDICTED, importer-centred rendered
  frame): grip 0, 0, +1.218 from the bbox centre, tip -1.45, pommel end +1.45, guard centre +1.036 (studs);
  gripFromPommelEndFraction 0.08. Nothing is Studio-measured. SHAs (first 8, recorded in the spec, equal to disk): core
  `49edc2e6`, param `cfc13f0c`, lib `8ddb19dc`.
- D02 numbers: texel density ~1624 px/m (islands 1507-1653), node bevel 0.0024 blade / 0.0022 bronze, albedo medians
  dark iron 66, bronze 98, leather 38; two builds and two bakes identical, sign test 127/127 (X) and 102/103 (Y, OpenGL),
  flat-texel deviation 0, metalness binary (0 non-binary texels), FBX asserts and `check_asset` pass. Final run: Blender
  5.3.1, exit code 0 and `SWORD_OK eldoria-weapon-dwarf-shortsword-v3`; first bake without `--force` (no "refusing"), two
  `--single-bake` runs in total (second: wider blade, bigger pommel, shorter grip). Pre-run checks (param testStatus,
  commands actually run): stylua exit 0, source inventory OK (93 files), lune 869 passed / 0 failed,
  `node --test tests/glb.test.mjs` 5/5; `mise run test:assets` NOT run (mise too old).
- D02 tip rule (convex taper, no concave nib): last `half` y (0.675) equals last `thick` y (0.675); union stations =
  half stations 0, 0.30, 0.52, 0.60, 0.645, 0.675 + apex at 0.700 (tip - y0); narrowing rates from the widest station
  (0.30): 0.0023, 0.0438, 0.2444, 0.400, apex 0.520 (computed by hand from the PARAM, non-decreasing). The side view in
  the contact sheet was viewed: straight parallel flanks and a short triangular tip, no pinch.
- D02 look: stubby, almost parallel-sided hexagonal-section blade (half width up to 0.040 m on a 0.70 m blade), dark
  iron (`hammer=False`, no rust, `flat=True`), flat bronze bar guard (half-span 0.074 m), round bronze disc pommel
  (core kind "disc", a flat disc and not a sphere), leather grip, one hand. Icon spin 90 / tilt 38, local only,
  rendered once. 64 px strip H01/H02/E01/E02/D01/D02 (viewed on light and dark): D02 reads as the short, wide dark
  blade with a bronze guard, close to D01 in colour but shorter; on dark the iron blade is low-contrast and only its edge
  outline and the bronze guard show.
- D02 NOT modelled: the rune inlay of the dwarf look (not expressible: one material per role, no inlay feature; in
  `droppedOrNotModelled`, not a stop), emission, engraving. Gaps: only 318 triangles, plain box-like guard, Voronoi
  scratch marks read as crack-like lines on the bronze guard and pommel in the close-up views, the dark iron albedo
  (<= 75 at metalness 1) may render very dark in Roblox (UNVERIFIED), agreed spec keys UNVERIFIED (no repo evidence),
  wearOverlay is a spec field only, nothing is Studio-verified. Added at acceptance: the D02 grip is only ~0.084 m long
  (~0.30 studs, the shortest of the sword params, it looks undersized next to the guard and pommel), and the flat disc
  pommel reads as a small rectangle when seen side-on.

### Sword batch S3

Param-only batch on the frozen core v2 (`build_sword_set_v2.py`, `49edc2e6`, unedited) and the unedited lib. New file:
`tools/gen/sword_params_v2/orc_slab_sword.py` (O01). Built locally, not uploaded, not imported in Studio (WEAPON-ARSENAL
`wip`). G01 Scrap sword was built later, see "Sword batch S4".

| Arsenal | Asset id | Tris | Size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs) | UV islands | Mesh SHA-256 | Texture SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| O01 | `eldoria-weapon-orc-slab-sword-v3` | 282 | 0.182 x 0.329 x 4.00 | (0, 0, 1.196) | 23 | `07d4b8265e26d821` | c `4937ac21067bdea0` n `19a7e9f348927747` r `9afeba1997f002cc` m `df8a6415e65a399f` |

- O01 other hashes: `.blend` `f9609f830e2368ca`, vertex-coloured FBX `49224f8f288ae9ea`, textured FBX `63dd4954816e2c6d` (FBX
  SHAs change per run because of the Blender header timestamp). Grip frames (PREDICTED, importer-centred rendered
  frame): grip 0, 0, +1.196 from the bbox centre, tip -3.196 (from the grip), pommel end +0.804, guard centre -0.307
  (studs); gripFromPommelEndFraction 0.201; origin at the lead hand (hands two). Nothing is Studio-measured. SHAs (first
  8, recorded in the spec, equal to disk): core `49edc2e6`, param `31e98274`, lib `8ddb19dc`.
- O01 numbers: texel density ~1379 px/m overall (islands 1241-1423), node bevel 0.0024 blade / 0.0022 collar, albedo
  medians (gray) blackened iron 61 (base raised to `#454342` before the first bake: rule 3 of weapon_bake_lib, linear 0.045
  was too close to 0.04), collar 64, hide 48, bone 142; two builds and two bakes identical, sign test 97/97 (X) and
  119/119 (Y, OpenGL), flat-texel deviation 0 (22 flat candidates reported by the worker; no mesh-only log kept, unproven), metalness binary (0
  non-binary texels), FBX asserts and `check_asset` pass. Final run: Blender 5.3.1, exit code 0 and `SWORD_OK
  eldoria-weapon-orc-slab-sword-v3`; first bake without `--force` (no "refusing"), ONE `--single-bake` run (no param
  change after it), then the final `--force` run. Pre-run checks (param testStatus, commands actually run in this run):
  stylua exit 0, source inventory OK (93 files), lune 869 passed / 0 failed, `node --test tests/glb.test.mjs` 5/5;
  `mise run test:assets` NOT run (mise too old).
- O01 tip rule (AMENDMENTS 31): last `half` y (0.795) equals last `thick` y (0.795); union stations = half stations 0,
  0.15, 0.55, 0.65, 0.72, 0.77, 0.795 + apex at 0.812 (tip - y0); narrowing rate 0.0 between the two widest stations
  (0.15 and 0.55, half 0.046) and from the last widest station 0.55: 0.030, 0.1286, 0.250, 0.420, apex 0.647 (computed
  by hand from the PARAM, non-decreasing, convex). The side (face) view was viewed: parallel flanks and a short
  convex point tip, no pinch.
- O01 look: long straight broad slab (half width 0.046 m on a 0.81 m blade, hexagonal section), blackened iron with
  rust patches and pits as colour/roughness noise only (`flat=True`, `hammer=False`, `gradient=False`; normals flat),
  minimal rusty bar collar (Z half-span 0.040 m <= blade root half width 0.044 m: there is NO real guard, the core
  has no "none" guard), hide-wrapped grip (~0.28 m), small bone disc pommel (the core has no "none" pommel), hands
  two. Icon spin 90 / tilt 38, local only, rendered once. 64 px strip H01/H02/E01/E02/D01/D02/O01 on light and dark
  (viewed): O01 reads as a broad rusty slab on a thin stick; the collar and the pommel are almost invisible at 64 px.
  Viewed next to the cleaver O08 icon (256 px): the cleaver is a short jagged chopper with a notched spine, O01 is a
  smooth straight slab; H03 was not compared.
- O01 NOT modelled and gaps: real guard (collar only), asymmetry, notches, chips and hanging corners (core blade is
  mirror-symmetric), hide tang, engraving, emission; only 282 triangles; the disc pommel reads as a small rectangle
  side-on (same as D02) and the grip is thin against the slab (looks like a plank on a stick); iron albedo ~61 at
  metalness 1 may render very dark in Roblox (UNVERIFIED); Voronoi scratch marks are crack-like in close-ups; agreed spec
  keys UNVERIFIED (no repo evidence); wearOverlay is a spec field only; nothing is Studio-verified.

### Sword batch S4

Param-only batch on the frozen core v2 (`build_sword_set_v2.py`, `49edc2e6`, unedited) and the unedited lib. New file:
`tools/gen/sword_params_v2/scrap_sword.py` (G01 Goblin scrap sword, itemId `goblin_scrap_sword`, hands one). Built
locally, not uploaded, not imported in Studio (WEAPON-ARSENAL `wip`).

| Arsenal | Asset id | Tris | Size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs) | UV islands | Mesh SHA-256 | Texture SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| G01 | `eldoria-weapon-goblin-scrap-sword-v3` | 286 | 0.154 x 0.429 x 2.60 | (0, 0, 1.05) | 21 | `fe3d901e3f55a81e` | c `6171ad49c6dffe80` n `ba13376905f5f35c` r `e3483cebb47b29b1` m `c7024551333768ea` |

- G01 other hashes: `.blend` `b744bbd90fc64ff1`, vertex-coloured FBX `86cce9b48d9e47ba`, textured FBX `7580a92128ee71f0` (FBX
  SHAs change per run because of the Blender header timestamp). Grip frames (PREDICTED, importer-centred rendered
  frame): grip 0, 0, +1.05 from the bbox centre, tip -2.35 (from the grip), pommel end +0.25, guard centre -0.20
  (studs); gripFromPommelEndFraction 0.096. Nothing is Studio-measured. SHAs (first 8, recorded in the spec, equal to
  disk): core `49edc2e6`, param `5e7fca6a`, lib `8ddb19dc`.
- G01 numbers: texel density ~1887 px/m overall (islands 1763-1935), node bevel 0.0024 blade / 0.0022 guard, grip 0.100 m
  (>= 0.09 m), albedo medians (gray, RGB) rusty iron blade 93 (129, 89, 61), guard 88, rag wrap 53 (54, 66, 38: G > R,
  green), pommel 82; two builds and two bakes identical (determinism.identical true), sign test 140/140 (X) and 109/109
  (Y, OpenGL), flat-texel deviation 0 (30 flat candidates in `--mesh-only`), metalness binary (0 non-binary texels), FBX
  asserts and `check_asset` pass.
- G01 bake runs, as logged (run count and single-bake vs final proven by the logs; `--force` use is inferred, the logs record no command line): one `--mesh-only`; ONE `--single-bake` run without `--force` (no "refusing", exit 0,
  `SWORD_OK`; blade median 93 was inside the 65-100 target, so no param change followed); the final
  `--sword scrap_sword --force` run (exit code 0, Blender 5.3.1, `SWORD_OK eldoria-weapon-goblin-scrap-sword-v3`, two
  bakes). Pre-run checks (param testStatus, commands actually run in this run): stylua exit 0, source inventory OK (93
  files), lune 869 passed / 0 failed, `node --test tests/glb.test.mjs` 5/5; `mise run test:assets` NOT run (mise too
  old). The albedo median is not a code gate for this blade (the core only gates names containing "steel", > 140); the
  65-100 target was checked by hand from the spec.
- G01 rust: the lib rust defaults (`#5A2A14`/`#8A4A22`) were overridden (rust colours `#8E5A34`/`#A8744A`, shade
  `#6A4C38`, blade base `#7A5A44`) so heavy rust and pits keep the median above 58; rust and pits only change colour and
  roughness (blade `flat=True`, `hammer=False`, `gradient=False`, normals flat). All six hide colours were overridden
  (the default key `#C9925A` would brown the green); the baked wrap median RGB has G > R.
- G01 shape (blade-local length L = tip - y0 = 0.610 m): half stations (y, half) (0, 0.0240) (0.10, 0.0285) (0.21, 0.0265)
  (0.30, 0.0310) (0.40, 0.0340) (0.50, 0.0325) (0.555, 0.0265) (0.585, 0.0150), apex at 0.610; thick (0, 0.0055)
  (0.585, 0.0040) (linear). The union stations are the half stations. The widest station (0.0340 at y 0.40 = 65.6 % of L)
  is a unique maximum, the root half-width is 70.6 % of it, last half y (0.585) = last thick y (0.585). Narrowing rates
  from the widest station to the apex: 0.015, 0.109, 0.383, apex 0.600 (non-decreasing, computed by hand from the
  PARAM); the unevenness (width wobble 0.0285, 0.0265, 0.0310) lies only before the widest station. The side view in
  the contact sheet was viewed: wavy lower blade, widest in the upper part, then a straight taper and a short convex
  tip, no pinch.
- Distinctness: the blade is taper-heavy and widest at 66 % of its length with a wobbling lower edge (E01 peaks at about 67 % and E02 at about 63 %, so the position alone does not separate them; width, wobble, colour and the green wrap do), whereas E01 and E02
  are slender leaf blades, D02 is a near-parallel stubby blade (widest at 43 % of its blade), H02 is a narrow blade that
  is widest at the root (half 0.018 m, tapering from there) and O01 is a long parallel slab (widest plateau 0.15-0.55); the guard is a symmetric bar like D02/H02/O01 and the pommel a disc
  like D02/H02/O01, so the distinction rests on blade shape, rusty brown colour and the green rag wrap.
- G01 look: crude short scrap-iron blade (half width up to 0.034 m), rusty brown with mottled rust and pits, a short
  thick symmetric bar guard (half-span 0.060 m, greyer iron), dull green rag-wrapped grip, small dull-brass disc pommel
  (radius 0.022 m, core kind "disc"), one hand. Icon spin 90 / tilt 38, local only, rendered once. 64 px strip
  H02/D02/O01/G01/E02 on light and dark (viewed): G01 reads as an orange-brown, broad, short blade with a small green
  grip; the rusty brown separates it from the dark D02/O01 and the pale E02; guard and pommel are small at 64 px.
- G01 NOT modelled (dropped list in the spec): bend, nails and wire, chips and notches, asymmetry (blade and guard; the
  core is mirror-symmetric and guard asymmetry was not used), geometry pitting, emission, rag geometry. Gaps: only 286
  triangles; the "mismatched" guard is only a differently coloured plain bar; the rust reads as mottled orange-brown
  rather than heavy flaking rust; Voronoi scratch marks are crack-like in close-ups; the flat disc pommel reads as a
  small rectangle side-on (same as D02/O01); the albedo (blade median 93 at metalness 1) may render differently in
  Roblox (UNVERIFIED); agreed spec keys UNVERIFIED (no repo evidence); wearOverlay is a spec field only; nothing is
  Studio-verified.

### Sword batch S5

Param-only batch on the frozen core v2 (`build_sword_set_v2.py`, `49edc2e6`, unedited) and the unedited lib. New file:
`tools/gen/sword_params_v2/grave_sword.py` (U01 Rusted grave sword, itemId `undead_grave_sword`, hands `oneAndHalf`,
PREDICTION). Built locally, not uploaded, not imported in Studio (WEAPON-ARSENAL `wip`).

| Arsenal | Asset id | Tris | Size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs) | UV islands | Mesh SHA-256 | Texture SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| U01 | `eldoria-weapon-undead-grave-sword-v3` | 326 | 0.168 x 1.071 x 4.00 | (0, 0, 1.436) | 23 | `9d9db454ea22c3fb` | c `27aca296aeb151e5` n `0fb4783077e7552e` r `928a9b27dedcf569` m `1187819f269d703f` |

- U01 other hashes: `.blend` `a97059c4b0b6b3ae`, vertex-coloured FBX `164d9814b81213e8`, textured FBX `87b88a6ad1be2ae0` (FBX
  SHAs change per run because of the Blender header timestamp). Grip frames (PREDICTED, importer-centred rendered
  frame): grip 0, 0, +1.436 from the bbox centre, tip -3.436 (from the grip), pommel end +0.564, guard centre -0.137,
  grip low end +0.500, grip high end -0.107 (studs); gripFromPommelEndFraction 0.141. Nothing is Studio-measured. SHAs (first
  8, recorded in the spec, equal to disk): core `49edc2e6`, param `d45d5f8a`, lib `8ddb19dc`.
- U01 numbers: texel density ~1342 px/m overall (islands 1215-1372), node bevel 0.0024 blade / 0.0022 guard, grip 0.170 m
  (>= 0.15 m for oneAndHalf), albedo medians (gray, RGB) rusty grey iron blade 99 (123, 97, 80), guard 90 (116, 88, 67),
  grey-brown cloth wrap 60 (66, 61, 54), pommel 70 (76, 70, 65); two builds and two bakes identical (determinism.identical
  true), sign test 137/137 (X) and 110/110 (Y, OpenGL), flat-texel deviation 0 (26 flat candidates in `--mesh-only`),
  metalness binary (0 non-binary texels), FBX asserts and `check_asset` pass. Triangles per material: blade 94, guard 108,
  wrap 76, pommel 48.
- U01 runs, as logged (the logs show run counts and bakes, not command-line flags; `--force` use is inferred from the
  existing outputs): one `--mesh-only`; a first `--single-bake` run on a fresh id (no "refusing", exit 0, `SWORD_OK`; blade
  median 104, above the 65-100 target); a second `--single-bake` run after lowering the blade base colour and raising the wrap base colour (#5E574A to #665E50, wrap median 56 to 60)
  (exit 0, `SWORD_OK`; blade median 101, wrap 60); the blade base was lowered once more (`#6C6862` to `#64605A`) (shade also #56524C to #524E48) WITHOUT a
  further test bake; then the final `--sword grave_sword --force` run (exit code 0, Blender 5.3.1, `SWORD_OK
  eldoria-weapon-undead-grave-sword-v3`, two bakes), blade median 99. Pre-run checks (param testStatus, commands actually
  run in this run): stylua exit 0, source inventory OK (93 files), lune 869 passed / 0 failed, `node --test
  tests/glb.test.mjs` 5/5; `mise run test:assets` NOT run (mise too old). The albedo median is not a code gate for this
  blade (the core only gates names containing "steel", > 140); the 65-100 target was checked by hand from the spec.
- U01 rust and colour: lib rust defaults overridden (rust colours `#8A5E3C`/`#A47850`, blade base `#64605A`, shade `#524E48`);
  rust and pits only change colour and roughness (blade `flat=True`, `hammer=False`, `gradient=False`, normals flat). All
  six hide colours were overridden for the cloth (base `#665E50`); only the baked RGB is stated (no G > R rule applies).
- U01 shape (blade-local length L = tip - y0 = 0.923 m): half stations (y, half) (0, 0.0225) (0.18, 0.0250) (0.37, 0.0270)
  (0.60, 0.0255) (0.74, 0.0235) (0.82, 0.0200) (0.87, 0.0140) (0.90, 0.0070), apex at 0.923; thick (0, 0.0042) (0.90, 0.0028)
  (linear). The union stations are the half stations. Widest half 0.0270 m at 0.37 = 40.1 % of L, a unique maximum
  (no plateau); half at 80 % of L (0.738) = 0.0235 = 87.1 % of the max. Last half y (0.90) = last thick y (0.90).
  Narrowing rates from the widest station to the apex: 0.0065, 0.0143, 0.0438, 0.120, 0.233, apex 0.304
  (non-decreasing, computed by hand from the PARAM). Guard: symmetric bar, half-span 0.150 m (bar, no flared terminals),
  hx 0.0078, thickness 0.017 m. Pommel: core kind `disc`, radius 0.024 m. Origin: 0.03 m below the grip top
  (originY 0.158 vs grip y1 0.188). The side view (contact sheet and `side.png`) was viewed: parallel flanks, a gentle taper
  and a short convex point, no pinch.
- Distinctness, computed from the PARAM files with the true maxima (width at 80 % of L as a share of the widest half; widest
  position as a share of L): H02 75.4 % (widest at the root, half 0.018, guard half-span 0.090, hx 0.0075), H03 50.6 %
  (widest at the root, half 0.031, guard 0.115, hx 0.0080), E01 86.5 % (widest 66.6 %), O01 93.5 % (plateau 18-68 %), G01 96.1 %
  (widest 65.6 %), D01 68.0 % (widest 38.9 %), D02 94.4 % (widest 42.9 %; recomputed in acceptance). The widest position of U01 (40.1 %) is the same as
  D01/D02: position alone does NOT separate them, and flank parallelism separates U01 only from D01 (D02 is also near-parallel at 94 %); length 4.00 vs 3.30/2.90 studs, a narrower widest half (0.027 vs the
  broader dwarf blades), grey-brown rust colour, the wide crossguard and the cloth wrap do. Against
  H02, its closest twin (hex blade, bar guard, disc pommel), U01 is longer (4.00 vs about 3.7 studs), keeps 87 % of its width
  at 80 % of L instead of 75 %, and has a 0.150 m guard instead of 0.090 m.
- U01 look: long slim straight blade, grey iron under heavy brown rust and pits, a very wide thin bar crossguard, a
  grey-brown cloth wrap (grip 0.17 m), disc pommel (rusty grey iron). Icon spin 90 / tilt 38, local only, rendered once.
  64 px strip H02/H03/O01/G01/U01/E01 on light and dark (viewed): U01 reads as a long thin brown sword with a wide
  crossguard; the brown rust colour is close to G01 at 64 px (G01 is broader and shorter with a green grip), and the
  wide guard is the clearest separator from H02/H03.
- U01 NOT modelled (dropped list in the spec): broken tip, chips and notches, tatters and fraying as geometry, asymmetry,
  geometry pitting, emission, cold tint beyond the baked colours, wrap geometry. Gaps: only 326 triangles; the "tattered"
  grip is a plain wrap texture; the guard has no flared terminals; the rust reads as mottled orange-brown patches over
  grey rather than flaking pits; Voronoi scratch marks are crack-like in close-ups; the flat disc pommel reads as a small
  rectangle side-on (same as D02/O01/G01); the blade median 99 and the wrap median 60 at these metalness values may render
  differently in Roblox (UNVERIFIED); hands `oneAndHalf` and the grip fit are a PREDICTION; agreed spec keys UNVERIFIED (no
  repo evidence); wearOverlay is a spec field only; nothing is Studio-verified.

### Sword batch S6

Param-only batch on the frozen core v2 (`build_sword_set_v2.py`, `49edc2e6`, unedited) and the unedited lib. New file:
`tools/gen/sword_params_v2/rusty_shortsword.py` (G02 Goblin rusty shortsword, itemId `goblin_rusty_shortsword`, hands
`one`, PREDICTION). Built locally, not uploaded, not imported in Studio (WEAPON-ARSENAL `wip`).

| Arsenal | Asset id | Tris | Size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs) | UV islands | Mesh SHA-256 | Texture SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| G02 | `eldoria-weapon-goblin-rusty-shortsword-v3` | 282 | 0.14 x 0.393 x 2.40 | (0, 0, 0.893) | 23 | `f09a5ba85b583f61` | c `2a2540d8d88fe4f8` n `27ee808f2454e68d` r `ff80d91922c914dd` m `9e8f6010dcb98c93` |

- G02 other hashes: `.blend` `db777dd1954535a3`, vertex-coloured FBX `b865018b648b1d8c`, textured FBX `76621fdca206d80d` (FBX
  SHAs change per run because of the Blender header timestamp). Grip frames (PREDICTED, importer-centred rendered frame):
  grip 0, 0, +0.893 from the bbox centre, tip -2.093 (from the grip), pommel end +0.307,
  guard centre -0.132, grip low end +0.250, grip high end -0.107 (studs); gripFromPommelEndFraction 0.128. Nothing is
  Studio-measured. SHAs (first 8, recorded in the spec, equal to disk): core `49edc2e6`, param `fb55e603`, lib `8ddb19dc`.
- G02 numbers: texel density ~2139 px/m overall (islands 1952-2220), node bevel 0.0024 blade / 0.0022 guard, grip 0.100 m
  (>= 0.09 m), albedo medians (gray, RGB) dark iron-grey blade 97 (104, 94, 89) (R-B 15), guard 83 (98, 80, 71), khaki wrap
  60 (72, 68, 42), pommel 68 (81, 70, 55); two builds and two bakes identical (determinism.identical true), sign test 120/120
  (X) and 152/152 (Y, OpenGL), flat-texel deviation 0 (22 flat candidates in `--mesh-only`, 8 samples, crease distance
  0.0089-0.0103 m), metalness binary (0 non-binary texels), FBX asserts and `check_asset` pass. Triangles per material:
  blade 82, guard 76, wrap 76, pommel 48. Length 2.40 studs from `measure()`. Origin 0.03 m below the grip top (originY 0.086 vs
  grip y1 0.116). The blade median 97 is a by-hand check against the 65-100 target (the core's median gate only applies to
  names containing "steel"; the spec's "steel median <= 140 enforced" is core wording that does not apply to this blade).
- G02 runs, as logged (the logs show run counts and bakes, not command-line flags; `--force` use is inferred from the
  existing outputs): one `--mesh-only`; a first `--single-bake` run on a fresh id (no "refusing", exit 0, `SWORD_OK`; blade
  median 100 (108, 98, 93), guard 83, wrap 58 (69, 66, 40), pommel 68); a second `--single-bake` run after four base/shade colour
  edits (exit 0, `SWORD_OK`): blade base `#6E6C6A` to `#686664` and shade `#5A5856` to `#545250` (darker), wrap base `#7A7448` to
  `#807A4C` and shade `#3C3920` to `#403C22` (lighter); medians after: blade 97 (104, 94, 89), wrap 60 (72, 68, 42); then the
  final `--sword rusty_shortsword --force` run (exit code 0, Blender 5.3.1, `SWORD_OK
  eldoria-weapon-goblin-rusty-shortsword-v3`, two bakes), no param edit after the second single-bake, so the final run bakes
  the tested values. Pre-run checks (param testStatus, commands actually run in this run): stylua exit 0, source inventory OK (93
  files), lune 869 passed / 0 failed, `node --test tests/glb.test.mjs` 5/5; `mise run test:assets` NOT run (mise too old).
- G02 rust and colour: lib rust defaults overridden (rust colours `#9A5C30`/`#B8743C`, rustLo 0.50, rustHi 0.60, blade base
  `#686664`, shade `#545250`, G01 uses 0.40/0.54 and U01 0.40/0.55); rust and pits only change colour and roughness (blade
  `flat=True`, `hammer=False`, `gradient=False`, normals flat). The result is a grey blade with separate orange spots. All six
  hide colours were overridden for the rag (base `#807A4C`, olive-khaki, R 72 >= G 68 > B 42 baked; no G > R rule).
- G02 shape (blade-local length L = tip - y0 = 0.550 m): half stations (y, half) (0, 0.0190) (0.14, 0.0205) (0.28, 0.0220)
  (0.40, 0.0212) (0.46, 0.0195) (0.505, 0.0150) (0.535, 0.0080), apex at 0.550; thick (0, 0.0050) (0.535, 0.0042) (linear).
  The union stations are the half stations. Widest half 0.0220 m at 0.28 = 50.9 % of L, a unique maximum; root half
  0.0190 = 86.4 % of it; half at 80 % of L (0.44) = 0.0201 = 91.2 % of the max. Last half y (0.535) = last thick y (0.535).
  Narrowing rates from the widest station to the apex: 0.0067, 0.0283, 0.100, 0.233, apex 0.533 (non-decreasing, computed by
  hand from the PARAM). Guard: symmetric bar, half-span 0.055 m (G01 0.060, D02 0.074, H02 0.090, O01 0.040, U01 0.150), hx
  0.0090 at the centre, thickness 0.014 m. Pommel: core kind `disc`, radius 0.020 m. The side view (contact sheet and `side.png`) was
  viewed: near-parallel narrow blade, short convex point, no pinch.
- Distinctness, recomputed from the PARAM files (width at 80 % of L as a share of the widest half; root half as a share of the
  widest half; widest position as a share of L; absolute widest half in m): G02 91.2 %, root 86.4 %, widest 50.9 %, 0.0220;
  G01 96.1 %, root 70.6 %, widest 65.6 %, 0.0340; D02 94.4 %, root 95.0 %, widest 42.9 %, 0.0400; H02 75.4 %, root 100 % (widest
  at the root), 0.0180; O01 93.5 %, root 95.7 %, plateau 18.5-67.7 %, 0.0460; U01 87.1 %, root 83.3 %, widest 40.1 %,
  0.0270. The width at 80 % of L does not separate G02 from G01/D02/O01, and the root share separates it only from G01
  (U01 83.3 % is just below G02's 86.4 %, so it is no real separator either). The separators are the absolute narrow
  width (0.022 against 0.027-0.046 for U01/G01/D02/O01 and 0.018 for H02, which is longer and taper-heavier), the length
  (2.40 studs, the shortest sword so far), the grey-with-orange-spots colour (G01 is orange-brown, U01 brown; O01 is also dark grey with orange spots, so against O01 only width, length and the guard separate it) and the khaki
  wrap (G01 green).
- G02 look: short narrow stub blade, dark iron-grey with orange rust spots and pits, a small thin bar guard (browner),
  khaki rag wrap (grip 0.10 m), small disc pommel (baked 81/70/55, renders bronze-brown rather than olive-grey). Icon spin 90 / tilt 38, local only, rendered once.
  64 px strip G01/D02/H02/U01/G02/O01 on light and dark (viewed): G02 reads as a grey sword (icons are length-normalised, so the 2.40 length does not show at 64 px) with orange flecks and a
  yellow-green grip, clearly different from the orange-brown G01 and the brown U01 at 64 px; on dark the pale-grey blade
  is fairly bright and the rust spots are only a few pixels.
- G02 NOT modelled (dropped list in the spec): bend, chips and notches, corrosion holes as geometry, asymmetry, geometry
  pitting, emission, rag geometry. Gaps: only 282 triangles; the rust is a few large orange patches over smooth grey, not
  flaking corrosion; Voronoi scratch marks are crack-like in close-ups (blade scratches 0.04); the flat disc pommel reads as
  a small rectangle side-on (same as D02/O01/G01/U01); the grip (0.10 m, ~0.36 studs) is short; the medians at metalness 1
  may render differently in Roblox (UNVERIFIED); agreed spec keys UNVERIFIED (no repo evidence); wearOverlay is a spec field
  only; nothing is Studio-verified.

## Axe set

Generator `tools/gen/build_axe_set.py` (parametric axe core) plus ONE param file per axe in
`tools/gen/axe_params/<name>.py` (haft profile, head stations, bands, "Axe | ..." materials, hands, length target,
wearOverlay note, icon pose). Same CLI as the sword core (`--axe <name>`, `--mesh-only`, `--force`, `--single-bake`),
success marker `AXE_OK <id>`; the spec records SHA-256 of the core, that axe's param file and `weapon_bake_lib.py`
(unedited). The head is a loft of rectangular stations along the bit axis, so cheeks are planar; the haft is a separate
oval lathe that runs through the head (no fused eye or wedge). Status: **H08 Hatchet built locally, not uploaded, not
imported in Studio** (WEAPON-ARSENAL state `wip`); O09 Orc war axe followed in "Axe batch A1" and D08 Dwarf bearded axe in "Axe batch A2" below. `tools/gen/axe_params/battle_axe.py` (H10) is a DRAFT used only with
`--mesh-only` to exercise a larger head (1.06 m, 4 materials, 4 iron bands; 656 tris, 42 UV islands, 35 flat candidates):
H10 was never baked and has no spec or .blend.

| Arsenal | Asset id | Tris | Predicted rendered size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs, X, Y, Z) | Mesh SHA-256 | PNG SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- |
| H08 | `eldoria-weapon-hatchet-v3` | 352 | 0.121 x 0.534 x 2.8 | (0, 0.174, 1.0) | `4a20150117df2bf7` | c `a4836f6ccefe7216` n `31c477c4b6b86788` r `b15afccdadd530b6` m `9f23bc15e7ab76ad` |

- H08 look: ash haft (oval section, butt knob) with a dark leather grip band, a small steel head with planar cheeks, an
  arc bit and a small beard, plain. Length is taken from `measure()` (2.800 studs = 0.784 m, gate +/-0.05), origin 0.40
  studs from the butt end inside the grip band (predicted reach 2.40 studs).
- Orientation (PREDICTED, nothing Studio-verified): build X head thickness, build Y haft, build Z bit axis; the bit
  faces build -Z via PARAM `edgeSign` -1, i.e. rendered/part-local -Y (docs/MELEE-ANIMATION.md:100-103 and :226 give Handle
  -Y as the forward edge). Working end rendered -Z, raw FBX +Z; edge on raw -Y. The lib's `fbx_asserts` runs with
  `check_edge_y=False` (it only accepts +Y); the core's own `edge_check` asserts raw -Y on both FBX files. `edgeSign` 0
  skips that assert (reserved for a double-bit axe).
- OPEN QUESTION: the cleaver v3 has its edge on +Y (cleaver spec) while MELEE-ANIMATION.md says -Y is the forward edge.
  Unresolved and not regenerated; the melee session has to decide which convention holds. Which flank leads in the game,
  the swing edge-lead (axe swings have none measured, MELEE-ANIMATION.md:244-245) and bit protrusion vs the ground clearance of the melee target
  (MELEE-ANIMATION.md:239-240; the spec text "0.01 ground margin" is imprecise, that margin is to the model target, and this head sat 0.73 above terrain) are UNVERIFIED.
- Numbers: 18 UV islands, ~1234 px/m (below the 1400-2000 aimed at; a result, not a gate), node bevel 0.0024 m (steel),
  albedo medians steel 114 (<= 140 enforced), wood 83, leather 36; roughness 0.42 / 0.72 / 0.78; two builds and two bakes
  identical; sign test 23/23 (X) and 24/24 (Y), flat-texel deviation 0 (26 flat candidates), metalness binary, FBX
  read-back asserts and `check_asset` pass. SHAs in the spec: core `fd365e6a`, param `fd14ebf3`, lib `8ddb19dc`. Tests
  before the final run: stylua ok, source inventory OK (93 files), lune 869 passed / 0 failed,
  `node --test tests/glb.test.mjs` 5/5; `mise run test:assets` not runnable, `assets prepare` skipped. The spec's
  length, hands (1), edge note and `wearOverlay` text (which materials would carry rust or wear; base maps baked with
  rust=False; single-layer UV allows a tint or overlay) are written from PARAM keys, worded UNVERIFIED; no overlay exists.
- Icon: spin 90 / tilt 38 (the param values), local only (`assets/previews/icons/eldoria-weapon-hatchet-v3/`), rendered
  once after `AXE_OK`. A 64 px strip H01/H02/H03/cleaver/H08 on light and dark was viewed: the hatchet reads as an
  axe (thin haft plus a bluish head about 11-12 px wide); the light-wood haft is low contrast on a light background; the
  head is small by design.
- Honest gaps: 352 triangles and a very plain silhouette (no hook, no engraving, no glow); crack-like Voronoi scratches
  are visible on the steel head in the end-on previews and on the cheek (preview-dark-1024); the haft is not fused with the head (eye and wedge not modelled);
  the leather band is texture-wrapped geometry only; the geometric honed bevel is the last two stations (about 0.0115 m (stations 0.112 to 0.1235)
  wide) and the edge face is 1 mm wide; the baked texture density is lower than the swords' target; no rust or wear
  (spec field only); nothing is verified in Roblox (orientation, grip, scale, dark-metal albedo at metalness 1);
  the worker used one tuning `--single-bake` and the final run; icon determinism rendered once, not re-run.

### Axe batch A1

Param-only batch on the frozen axe core (`build_axe_set.py`, `fd365e6a`, unedited) and the unedited lib: one new file
`tools/gen/axe_params/orc_war_axe.py` (O09, `eldoria-weapon-orc-war-axe-v3`, models built locally, not uploaded, not
imported in Studio; WEAPON-ARSENAL `wip`). **O10 Skull axe was NOT built and stays `new`**: its skull relief is not
expressible, the axe head is a four-point rectangular loft (core `head_rings`) and the core hard-codes
`droppedOrNotModelled`; it needs a later core extension (separate staged worker). H10 (`battle_axe.py`) stays an unbuilt
mesh-only draft. Pre-checks before the first bake (commands actually run): `stylua --check src tests scripts` exit 0,
`validate-source-inventory` OK (93 files), `lune run tests/run.luau` 869 passed / 0 failed,
`node --test tests/glb.test.mjs` 5/5; `mise run test:assets` NOT run (mise too old). They are recorded here, not in the
spec: the spec's `testStatus` is a core constant of the stage-3c run.

| Arsenal | Asset id | Tris | Predicted rendered size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs, X, Y, Z) | UV islands | Mesh SHA-256 | PNG SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| O09 | `eldoria-weapon-orc-war-axe-v3` | 480 | 0.154 x 1.334 x 3.9 | (0, 0.113, 1.55) | 26 | `6d01594813ca2cdf` | c `4eb1505419516ea1` n `480d31eb59422da7` r `1c0a8b1f3547503b` m `49a30c6b8b195712` |

- O09 look: heavy single-bit head of blackened iron (cheek half thickness 0.0215 m at the eye, planar cheeks, bit axis
  span 0.37 m with the bearded lower corner, back spike 0.155 m long against the 0.2185 m bit extreme: the core's edge
  assert needs the bit to be the longest end), dark ash haft (mid-haft radius 0.0152 m, slightly thicker than the hatchet 0.0136) (1.092 m = 3.900 studs from `measure()`, gate +/-0.05),
  hide grip wrap (0.04-0.34 m from the butt) and a bone lashing band below the head (0.70-0.80 m). hands 2 (int), origin
  0.40 studs from the butt end (0.112 m, inside the grip band like the hatchet; the hands-two grip is a prediction). Distinct
  from H08 (small steel head, no spike) and the cleaver O08 (notched, jagged chopper). 4 materials, all used: iron 92
  tris, wood 236, hide 76, bone 76.
- Head material: derived from `Neutral | steel` only (no rust, pits, hammer or gradient), `flat=True` (core:441,
  lib:444), base `#4A4846` (>= `#454342`), roughness 0.46; named "Axe | iron". The core's median gate (core:514) only fires
  for names containing "steel", so it did NOT apply to this head; the measured median is 69 anyway. Bone and hide come
  from `Ashlands | bone` / `Ashlands | hide` (scaled, k 0.9); distinct base colours per material (lib:530).
- Numbers: albedo medians (gray) iron 69 (RGB 71/69/68), wood 51, hide 35, bone 144; roughness 0.46 / 0.74 / 0.78 / 0.62;
  texel density ~893 px/m overall (islands 792-923; a result, not a gate; lower than the hatchet's 1234); node bevel
  0.0024 (iron) / 0.0018 / 0.0016 / 0.0014; two builds and two bakes identical; sign test 20/20 (X) and 33/33 (Y,
  OpenGL), flat-texel deviation 0 (62 flat candidates in `--mesh-only`), metalness binary (0 non-binary texels), FBX
  asserts (head raw +Z, edge raw -Y by the core's own `edge_check`) and `check_asset` pass. Vertex-colour FBX SHA `0a7ef862`,
  textured FBX `73fca152` (the Blender header timestamp changes them per run). Final run: Blender 5.3.1, exit code 0 and
  `AXE_OK eldoria-weapon-orc-war-axe-v3`; first bake without `--force` (no "refusing"), ONE `--single-bake` run (no param
  change after it), then the final `--force` run. SHAs in the spec (equal to disk): core `fd365e6a`, param `162b2fc1`,
  lib `8ddb19dc`.
- Spec facts to know (core behaviour, not edited): axe specs do NOT contain `itemId`, `weaponType`, `edge` or
  `gripOffsetStuds` (only `hands`, `length`, `wearOverlay`, `orientation.edgeAxis...`, `gripOffsetPredictedRenderedStuds`);
  the spec `testStatus` is the core's stage-3c constant and the `gripNote`/`edgeFlankStatus` wording (core:566, :613) is
  hard-coded; the second-hand position is not specified; `wearOverlay` is a PARAM text (UNVERIFIED, no overlay exists).
  The core hard-codes `rust=False`: **rust is NOT modelled** (not even as colour noise) and is listed as not modelled
  here. The O09 `wearOverlay` says which materials would carry rust or wear; the base maps are not "baked clean" claims.
- Icon: spin 90 / tilt 38 (the param values), local only (`assets/previews/icons/eldoria-weapon-orc-war-axe-v3/`), rendered
  once after `AXE_OK` (a 60/30 pose was tried before the final run, it made the iron look lighter and showed the spike less clearly; 90/38
  kept). A 64 px strip H01 / cleaver O08 / hatchet H08 / O09 on light and dark was viewed: O09 reads as an axe with a
  dark wedge head and a visible spike; contrast of the dark iron on the dark background is low; the thin haft and the
  bone lashing are barely visible at 64 px.
- Honest gaps: only 480 triangles; the head is a faceted trapezoid (straight edge line, loft stations only, no curved
  bit arc, no hook, no notches, no skull, no engraving, no glow); crack-like Voronoi scratches are visible on the iron in
  the end-on previews; eye and wedge not modelled (haft is a separate shell through the head, its stub shows above the
  head); no rust, pits or wear; the bone lashing is a plain white band; iron albedo ~69 at metalness 1 may render very
  dark in Roblox (UNVERIFIED); nothing is verified in Roblox or Studio (orientation, grip, scale, edge flank, ground
  clearance); icon determinism rendered once, not re-run.

### Axe batch A2

Param-only batch on the frozen axe core (`build_axe_set.py`, `fd365e6a`, unedited) and the unedited lib: one new file
`tools/gen/axe_params/dwarf_bearded_axe.py` (D08, `eldoria-weapon-dwarf-bearded-axe-v3`, model built locally, not
uploaded, not imported in Studio; WEAPON-ARSENAL `wip`). Pre-checks before the first bake (commands actually run):
`stylua --check src tests scripts` exit 0, `validate-source-inventory` OK (93 files), `lune run tests/run.luau` 869 passed /
0 failed, `node --test tests/glb.test.mjs` 5/5; `mise run test:assets` NOT run (mise too old). They are recorded here,
not in the spec: the spec's `testStatus` is a core constant of the stage-3c run.

| Arsenal | Asset id | Tris | Predicted rendered size (studs, X x Y x Z) | Predicted grip offset from bbox centre (studs, X, Y, Z) | UV islands | Mesh SHA-256 | PNG SHA-256 (first 16) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| D08 | `eldoria-weapon-dwarf-bearded-axe-v3` | 684 | 0.146 x 0.923 x 3.7 | (0, 0.319, 1.45) | 44 | `867713d3930e1bdf` | c `0ac84dc0ee11d630` n `37c565415019ef67` r `045334260ee91108` m `5af48599ae72699c` |

- D08 look: classic bearded head of dark iron with a short blunt poll (0.04 m behind the eye, NO back spike) and a long
  beard: the lower edge drops from d = 0.030 on, so the head runs from +0.115 m above to -0.290 m below the eye centre
  (0.405 m tall; bit axis span 0.2585 m, bit extreme 0.2185 m, planar cheeks, half thickness 0.0205 m at the eye).
  Dark wood haft (length 1.036 m = 3.700 studs from `measure()`, gate +/-0.05; mid-haft radius 0.0148 m, X scaled 0.82, a
  little thicker than the hatchet's 0.0136 and thinner than O09's 0.0152), hide grip wrap (0.04-0.34 m from the butt) and
  four iron bands on the haft (0.40, 0.52, 0.64 and 0.725 m, 28 mm each, role `band`, own material "Axe | band",
  steel-derived, `flat=False`, base `#5E5C5B`, distinct from the head's `#4C4A48`). Origin 0.40 studs from the butt end
  (0.112 m, inside the grip band like the hatchet). Distinct from H08 (small steel head), O08 (notched cleaver) and
  O09 (wedge head with back spike). The beard drop starts at d = 0.030, outside the band shells (radius about 0.022 m),
  so the bands do not cut into the head. 4 materials, all used: iron 68 tris, wood 236, hide 76, band 304.
- hands = 2 (int) is a PREDICTION (WEAPON-ARSENAL:119 has no hands column). **Discrepancy for the melee/item session:**
  `src/shared/Eldoria/WeaponGrips.luau:26-27` records the owner decision "the axe is one-handed"; this spec says 2 and
  was not reconciled (that file was not edited).
- Materials: the head derives from `Neutral | steel` only (no rust, pits, hammer or gradient), `flat=True` (core:441,
  lib:444), base `#4C4A48` (>= `#454342`), roughness 0.44, named "Axe | iron"; the bands derive from the same steel
  recipe (`Axe | band`, roughness 0.40). The core's median gate (core:514) only fires for names containing "steel", so it
  was NOT applied to head or bands; the measured medians are 71 and 83 anyway. Wood and hide come from `Ashlands | bone`
  / `Ashlands | hide` (scaled, k 0.9). Bronze is not used, and no bone material is used (dropped, with the `wrap` role).
  Every material is used and has a distinct base colour (lib:530-533). This is the first baked axe-core model with TWO
  metalness-1 materials; the lib's metalness check (lib:451-455) passed on the first bake (0 non-binary texels, all four
  materials match their table entry).
- Numbers: albedo medians (gray) iron 71 (RGB 73/71/70), band 83 (84/82/82), wood 45 (57/42/35), hide 35 (46/31/29);
  roughness 0.44 / 0.74 / 0.78 / 0.40; texel density ~954 px/m overall (islands 894-976, a result, not a gate); node
  bevel 0.0024 (iron) / 0.0018 / 0.0016 / 0.0020; two builds identical, bake A = bake B (all four PNGs); sign test
  20/20 (X) and 18/18 (Y, OpenGL), flat-texel deviation 0 (51 flat candidates in `--mesh-only`), metalness binary,
  FBX asserts (head raw +Z, edge raw -Y by the core's own `edge_check`) and `check_asset` pass. Blend SHA `f27aece6`;
  vertex-colour FBX `46c76db5`, textured FBX `7194e409` (the Blender header timestamp changes them per run).
- Bake runs, exactly: (1) `--mesh-only`; (2) ONE `--single-bake` run without `--force` (no "refusing", `AXE_OK`, one
  bake); no param change after it; (3) the final `--axe dwarf_bearded_axe --force` run (exit code 0, Blender 5.3.1,
  `AXE_OK eldoria-weapon-dwarf-bearded-axe-v3` in the log; two bakes, identical). Spec SHAs equal disk: core `fd365e6a`,
  param `a3e57bce`, lib `8ddb19dc`.
- Spec facts to know (core behaviour, not edited): axe specs do NOT contain `itemId`, `weaponType`, `edge` or
  `gripOffsetStuds` (only `hands`, `length`, `wearOverlay`, `orientation.edgeAxis...`, `gripOffsetPredictedRenderedStuds`);
  the spec `testStatus` is the core's stage-3c constant (the pre-check results above are NOT in the spec); the core
  hard-codes `rust=False`: **rust is NOT modelled** (not even as colour noise); `wearOverlay` is a PARAM text (UNVERIFIED,
  no overlay exists). The spec text "steel median <= 140 enforced" is core wording: the gate applies only to names
  containing "steel", so it is not enforced for this axe.
- Icon: spin 90 / tilt 38 (the param values; no other pose tried), local only
  (`assets/previews/icons/eldoria-weapon-dwarf-bearded-axe-v3/`), rendered once after `AXE_OK`. A 64 px strip arming
  sword / H08 / O08 / O09 / D08 on light and dark was viewed: D08 reads as an axe with a tall dark head (the beard is
  visible as the hanging lower lobe); the dark iron has low contrast on the dark background and the iron bands are not
  visible at 64 px (they show in the 256 px icon and the side view).
- Honest gaps: only 684 triangles; the head is a faceted loft (straight edge line, no curved bit arc, no hook or
  upturned beard tip, no beard notch, no engraving, no rune, no glow); in the side view the head reads as a tall
  rectangular blade with a chamfered lower corner more than as a graceful bearded curve; eye and wedge not modelled (the
  haft is a separate shell through the head and its stub shows above the head); no rust, pits or wear; iron albedo ~71
  at metalness 1 may render very dark in Roblox (UNVERIFIED); nothing is verified in Roblox or Studio (orientation, grip,
  scale, edge flank, ground clearance); icon determinism rendered once, not re-run.

## Not done

- This slice adds no `Tool.Grip` data (the melee session owns it; its interim code-mesh
  `IronSword` grip is on `main`, see "Pivot and Grip"), no attachments, no Luau or
  registry changes, no Studio item template, no weapons beyond longsword v3 and cleaver v3, no icons uploaded or wired.
  The frozen v1 spec still reads "not imported, not uploaded" because it is not edited,
  and the v3 spec JSON is stale (see "v3 hero").
- Studio-measured: v1 import scale (28x), the X/Z flip, bbox centring and vertex colours
  (owner); v3 scale, size, tip on -Z, vertex colours and a SurfaceAppearance render (this
  session, no stored artifact). v2 and the v3 grip/pivot offsets are verified in
  Blender/FBX space only, or REPORTED as above.
- `--blade-axis +Y` is not verified. `--roll 180` was run once headless (guard gem on
  exported +X, blade still -Z); no output of it is kept.
