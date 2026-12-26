# Crown townhouse (env-crown-townhouse-*)

Two-storey half-timbered town house with a low left wing and an open right porch, flat toy colours (no texture). Uploaded 2026-12-26 (ids: assets/catalog/roblox-model-ids-crown.md) and
walked in an unpublished Studio test place; placed in the Vier Reiche draft v110 (not published). Generator `tools/gen/crown_kit.py` (+ `crown_kit_geo.py`, `crown_kit_layout.py`, `crown_kit_preview.py`).

```
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/crown_kit.py -- --replace
mise exec -- node tools/assets.mjs prepare env-crown-townhouse-<shell|roof|props|door>
py -I tools/gen/crown_kit_layout.py --check        # door swing, passage, headroom, collider and dressing volumes (also exit code)
py -I tools/gen/crown_kit_layout.py --selftest     # the same check must FAIL for the old porch x0 = 13.5 and the old wing roof hull
mise exec -- blender --background --factory-startup --python-exit-code 1 --python tools/gen/crown_kit_preview.py -- --views crop,front,side,rear,threequarter,top --out DIR
```

## 2D floor plan, ground floor (studs, +Y up, door gable at the bottom, origin = middle of the main body)

```
y=+17 +--------------------------------------------------------+   walls 1 thick, ceiling beams hang 0.8
      |                      HEARTH x0.8 (3.5,13.5)            |
      |  WING (x -40..-16, y -17..+3)    |                SHELF |  shelf (14.3,7) faces west   (loot)
y=+3  +----------------------------+     |    TABLE x0.9 (4.5,2)|
      | SHELF(-29.5,1.3)  (loot)   |     |                      |
      |  BED (-34,-9)              | PASSAGE  y -9..0, 9 x 12    |   open archway in the wall x = -16
y=-9  |                            |=====+                      |
      |  TABLE x0.8   CRATES x0.8  |  landing 6 deep each side   |
      |  (-29,-13)    (-23,-13.9)  |      +-----(door swing)--+  |
y=-17 +---------win-----------------+-----[ DOOR 10 wide ]-----+  CRATES x0.7 (11.5,-14.4) (loot)
      x=-40                      x=-16   hinge x=-5  x=+5   x=+16        PORCH x 16..26.5, y 4..17 on the right wall:
                                                                          posts on stone footings, counter, bench (props)
```

- Main body 32 x 34, wing 24 x 20 (wall top 14.4, roof pitch 46, flush with the door gable) with a lit dormer 9.4 wide on its front slope, porch lean-to 10.5 x 13 on the +X wall, stone pillar at the front-right corner. Upper floor is sealed (one solid box), jettied 2 at the front.
- Door: arched opening 10 wide, straight sides to z = 10.5, arch top 13.0 (clear 12.5, 9.17 wide at z = 11); the leaf module `env-crown-townhouse-door` has its pivot at the
  hinge (x = -5, y = -16.5, z = 0.5 of the house), swings inward 90 deg about it; no collider in the doorway (the Studio model adds the `Collider` of docs/OPENABLES.md).
- Passage main -> wing: 9 wide x 12 high in the wall x = -16, y -9..0; wing headroom under the beams 11.7, main room 13.7.
- Furniture and loot spots are the existing `env-surprise-hum-*` modules (cottage-bed/hearth/shelf/table, crate-stack), placed unchanged except a uniform scale; coordinates in
  `crown_kit_layout.py` (single source: plan, meshes and check share the numbers).
- Collision: one box per wall and floor (shell), porch posts and counter, two convex hulls (main roof, wing roof) and one box for the porch roof; none in door or passage, none on
  dressing (banner, lanterns, barrel, planters, bench, stone pillar, dormer). All boxes, hulls and the dressing volumes are defined in the bpy-free `crown_kit_layout.py` (the generator
  only consumes them). `check()` verifies that no collider (hull AABBs, conservative) and no dressing volume intrudes into the main room (floor to ceiling), the wing room, the passage or
  the doorway. The porch starts at the outer face of the main right wall (x = 16, derived from the house width); the wing roof hull starts at the wing wall top (z 14.4, above
  the wing ceiling) and stops at the main wall plane (x = -16), so it leaves the passage and the 11 stud R15 headroom free. `tests/crown-kit.test.mjs` runs `--check` and `--selftest`
  (the real `check()` with the old porch and the old wing hull injected must report errors) with `py -I` / `python3 -I`; it needs no GLB and no Blender and does not skip.

## Modules

| Id | Content | Pivot |
| --- | --- | --- |
| `env-crown-townhouse-shell` | walls, plinth, timber, windows (`_Neon` panes), interior, porch | middle of the main body, z = 0 |
| `env-crown-townhouse-roof` | blue chunky tiles, ridge/verge beams, gables, chimney, wing roof, dormer, porch roof | same |
| `env-crown-townhouse-props` | banner with lion, lanterns (`_Neon`), barrel, bench, planters | same |
| `env-crown-townhouse-door` | arched plank leaf with iron straps | hinge |

Colour: face cell name -> flat palette (`PAL`), vertex attribute `Col` = sRGB(colour x AO x tint), exported as COLOR_0 (default glTF export; test `tests/crown-kit.test.mjs`).
Black notches at window-frame corners and beam joints (Cycles) were caused by coplanar faces of overlapping beams (jamb and lintel fronts, studs against plates): the shadow ray of the
visible face started inside the other beam. `cbeam` now adds a tiny deterministic per-beam offset (<= 0.07 stud) so no two faces are coplanar; flat (unlit) renders were used to prove it
was lighting, not geometry or vertex colour.

Preview (`crown_kit_preview.py`): warm low sun, procedural cobbled ground, trees hidden when they stand between camera and house, `crop` view framed like the design sheet,
`closeup`/`wingjoin` detail views, `--flat` (unlit colour) and `--debug-back` (back faces magenta) debug switches. Furniture of other kits (`env-surprise-hum-*`) renders dark in the preview:
their texture sheets are not found by the preview loader (preview only, not part of the kit).

## Review record

- Reviewer: Claude worker (automated renders opened and looked at), 2026-12-26. Views: crop (design-sheet angle), front, side, rear, three-quarter, top cutaway (z > 12 removed);
  none blocked by trees. Compared side by side with the owner's design sheet crop (private, not in the repo).
- Remaining differences to the sheet: flat toy shading instead of painted texture; roof tiles are chunkier and more regular; the wing roof is smaller than on the sheet; the dormer
  is a plain gable (no wide eaves); smoke is two spheres; flower boxes are low-poly blobs; no rear/side view exists on the sheet, so those are free design.
- Catalog state: `placed` (draft only). Imported and walk-tested (main room, wing) in an unpublished test place with collision parts from `crown_kit_layout.colliders()`; placed in the Vier Reiche draft v110 as `village_muehlfurt/Buildings/b32_env-crown-townhouse` (door tagged EldoriaOpenable; HouseContainers adds containers at server start; no own furniture). Terrain under the house repainted Grass to Ground; a few blades may still show at the back wall. Two play starts only, no seed sweep; containers vary per start (server cap 150). An enemy can stand in the wing passage.

Limits (2026-12-26): vertex colours and 1:1 import scale were confirmed in Studio; MeshPart.Color must be set to white.
