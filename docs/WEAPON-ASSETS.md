# Weapon assets

How a weapon of the environment library becomes a single Roblox weapon asset.
Status: one candidate (the Human longsword), exported headless only. **Nothing here is
imported into Studio or uploaded.**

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
4. **Local Studio import test** - in a disposable test place only (see below). Not done.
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

Run with `PYTHONDONTWRITEBYTECODE=1`. The candidate was generated with Blender 5.3.1;
`mise.toml` pins Blender 5.2.5 (discrepancy not resolved here).

## Conventions

- 1 Blender unit = 1 m; 1 stud = 0.28 m. Stud values assume the 3D Importer's
  **Mesh Scale Unit = Meter** (unverified). Raw FBX vertices are centimetres
  (`UnitScaleFactor` 1.0 = cm), e.g. the blade tip is raw z = -105.0.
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
melee session (planned Sword Rx(-70)). This slice does not author `Tool.Grip` and does not
change `src/server/EldoriaServer.server.luau` (its prototype still uses Rx(-50)).

The Roblox importer centres a MeshPart on its bounding box (assumption also used in
`assets/specs/characters-human-v2-attachments.json`). The mesh alone therefore cannot put
the Handle pivot at the hand: **the pivot is the bbox centre**. The Grip owner must use the
offsets relative to the bbox centre recorded in the spec (`exportedCoordinates.relativeToBboxCentre`).
For the longsword (exported axes, Studio-unverified):

| Point | Exported (m) | Relative to bbox centre (m) | Relative (studs) |
| --- | --- | --- | --- |
| bbox centre | (-0.0055, 0, -0.4175) | 0 | 0 |
| grip | (0, 0, 0) | (0.0055, 0, 0.4175) | (0.02, 0, 1.491) |
| bladeBase | (0, 0, -0.17) | (0.0055, 0, 0.2475) | (0.02, 0, 0.884) |
| bladeTip | (0, 0, -1.05) | (0.0055, 0, -0.6325) | (0.02, 0, -2.259) |

bladeBase/bladeTip are the min/max along the blade axis of the vertices with the material
named exactly `Neutral | steel` (matches the builder's loft from 0.17 to 1.05 m).

### Studio import steps (to do, disposable test place only)

1. 3D Importer, Mesh Scale Unit = Meter; check size (about 0.33 x 1.46 x 4.52 studs) and
   that the blade points along -Z.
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

### Unknowns (to test in Studio, not claimed)

- SurfaceAppearance combined with vertex colours (the v2 mesh has no colour attribute);
  whether the importer ignores FBX material colours when SurfaceAppearance is used.
- Pivot / bounding-box centring of a re-exported textured mesh.
- ViewportFrame with PBR maps (reportedly only albedo + normal reliable): a metalness-1
  blade may read differently there than in the Eevee icon.
- SurfaceAppearance cannot be changed by scripts at runtime; it has to be set on the
  MeshPart in Studio/importer.

### Plan for the Studio test (Slice T2, separate step)

Only with the owner's explicit approval for the upload: export FBX/glTF of the v2 mesh,
import into a **disposable** test place, add a SurfaceAppearance with the four maps, and
check vertex colours vs. SurfaceAppearance, ViewportFrame icon look, LightingStyle and
frame time. Record asset IDs, licence and moderation in the asset catalog. Lighting
writers stay the two existing owners (EldoriaDayNight / EldoriaWeatherFX).

## Not done

- No Studio import, no upload, no `Tool`/`Tool.Grip`, no attachments, no Luau or registry
  changes, no other weapons.
- Orientation, pivot centring, import scale and vertex-colour appearance are verified in
  Blender/FBX space only, not in Studio.
- `--blade-axis +Y` is not verified. `--roll 180` was run once headless (guard gem on
  exported +X, blade still -Z); no output of it is kept.
