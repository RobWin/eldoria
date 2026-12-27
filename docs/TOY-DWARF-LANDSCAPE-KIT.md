# Toy dwarf landscape kit (`env-toydwarf-*`)

Status 2026-12-28: pilot, built and validated in Blender. **Not uploaded, not imported, not in Studio.** Renders were reviewed only by the agent that built the kit; the owner review is open.

Modular mountain-fortress landscape for the dwarf realm in the blocky toy style of the `env-toy-*` nature kit: lavender-grey granite with chamfered stones, living rock between dressed masonry, gold rune bands, navy hammer banners, amber lanterns, snow. The private concept sheets were looked at only; nothing from them is in the repository.

## Files

| What | Where |
|---|---|
| Generator | `tools/gen/toy_dwarf_landscape.py` (`-- [--only id,id] [--list]`) |
| Coloured previews and sample scene | `tools/gen/toy_dwarf_landscape_render.py` (output outside the repository) |
| Per asset | `assets/source/<id>.blend`, `assets/specs/<id>.json`, `assets/catalog/models/<id>.json` |
| Test | `tests/toy-dwarf-landscape.test.mjs` |

## Modules

One unit is one stud, z up, front = -Y, pivot at the bottom centre of the footprint. Sizes, triangles, collision proxies and light positions are in the specs.

| Id `env-toydwarf-...` | Fit | Use |
|---|---|---|
| `cliff-wall-a` | 32 wide, 16 high, 16 deep | straight cliff, masonry broken by living rock |
| `cliff-corner-out` | 16 x 16, 16 high | outer corner, open faces -Y and +X |
| `cliff-cap-snow` | 16 x 16 cell, about 2 high | snow on the flat top of any cliff piece |
| `cliff-hall-gate` | 32 wide, 32 high, 16 deep | fortress gate, arch opening 14 wide and 18 high, passage through |
| `viaduct-span` | 32 long, deck 16 wide at z 16 | arch, 26 clear, parapets 3 high |
| `viaduct-pier` | 16 long, same deck | solid pier with banners, between spans or at a cliff edge |
| `stairs-carved` | 16 wide, rise 16, run 32 | 16 steps from one level to the next |
| `rail-straight` | 16 long along y, gauge 4 | mine track, rail top at z 1.1 |
| `ore-cart` | gauge 4, along y | stands on the rail: place it at rail z + 1.1 |
| `ore-crystal-blue` | free | crystal cluster, small ones glow |
| `tile-paving` | 8 x 8 x 0.5 | paving on the 8-stud grid |
| `snow-mound` | free | snow heap |

## Fit rules

- Cliff level and grid are 16 studs. The back of a cliff piece is flat at y = +8, its top is flat, so levels stack.
- **Shared seam:** every joining side face of a cliff piece has exactly the vertices of `SEAM` in the generator. Any two pieces chain without gap or step. The generator refuses a piece that differs, and the test repeats the check from the specs.
- The gate is two levels high and carries the seam on both. Put two stacked walls beside it.
- A row to the right ends with `cliff-corner-out` unturned; the next wall is turned by +90 degrees and stands 24 studs behind the corner. A row to the left ends with the same corner turned by -90 degrees.
- Two snow caps cover one wall. On a corner lay two caps, the second turned by 90 degrees and 0.12 higher, so both open faces get an overhang.
- `viaduct-span` and `viaduct-pier` share the end section `VIADUCT_END` and chain in any order along x. The deck is level with one cliff level: the gorge floor is z = 0, the court is z = 16.
- `stairs-carved` ends flush at y = +16, z = 16. Walk on the ramp proxy, not on the visual steps.
- Lay paving tops flush with a cliff top by sinking the tile 0.45 to 0.5.
- `*_Neon` meshes need the Neon material and the lights listed under `lights` in the spec; both are set in Studio.

## What not to build again

Natural caves, rocks, the waterfall and the wooden bridge come from the mountains kit (`ENV-6xx`; do not use that number range here), trees, bushes, grass and dirt from `env-toy-*`. Towers, battlements and mountain peaks are made elsewhere. In the sample scene the rock massif, peaks, water and clouds are stand-ins, not kit pieces.

## Commands

```
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_dwarf_landscape.py --
mise exec -- node tools/scrub-blend-paths.mjs assets/source/env-toydwarf-*.blend
node tools/assets.mjs prepare env-toydwarf-cliff-wall-a          # per id: export, validate, plain renders
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_dwarf_landscape_render.py --
node --test tests/toy-dwarf-landscape.test.mjs tests/model-catalog.test.mjs tests/blend-paths.test.mjs
```

The generator uses fixed seeds and no clock. The renderer accepts `--parts`, `--overview`, `--scene`, `--compare`, `--samples N` and `--reference "FILE|x0,y0,x1,y1"`.

## Limits

- One straight wall variant only, so long stacks repeat visibly. There is no inner corner and no 16 stud wall; a gap of 16 studs cannot be filled with a straight piece.
- Collision is a list of simple proxies in the spec. No collision GLB is exported and nothing was walked in Studio.
- Light on stone next to lanterns is baked into the vertex colours and does not react to the time of day.
- Import scale, vertex colours, Neon look and lights in Studio are unverified.
