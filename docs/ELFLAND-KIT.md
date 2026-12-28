# Elf realm landscape kit (`env-elfland-*`)

Status 2026-12-28: **Blender only. Not uploaded, not imported, not placed, not walk-tested in Studio.** The renders were reviewed by the implementing agent; owner review is pending.

Chunky blocky toy look (flat bright vertex colours, no texture), the elf counterpart of the human toy nature kit. Elves live only in giant trees: this kit has the trees, the platforms, walkways, stairs, roots, water and glow plants of an elf settlement, and no houses, walls, fences, furniture or normal trees (other teams). Mood: lively sunlit giant-tree forest; no film or book assets or names.

## Files

- `tools/gen/elfland_geo.py` primitives and writers (adapted from `toy_nature.py` of `origin/claude/toy-nature-kit` ba51198c; replace with `toy_common` once merged), `tools/gen/elfland_kit.py` builders, constants and the `ASSETS` table, `tools/gen/elfland_walkcheck.py` (walking surfaces), `tools/gen/elfland_facecheck.py` (flipped and overlapping faces), `tools/gen/elfland_scene.py` (sample settlement), `tools/gen/elfland_render.py` and `elfland_preview.py` (coloured previews), `tools/gen/elfland_layout.json` (the sample layout as data), `tests/elfland.test.mjs`.
- Per id: `assets/source/<id>.blend`, `assets/specs/<id>.json` (sockets, light sockets, walk paths, collision proxies), `assets/catalog/models/<id>.json`; ignored by Git: `assets/export/<id>.glb`, `assets/previews/<id>/`.
- Design picture crops: `assets/catalog/catalog-pictures.json` (`design` entries; the sheet itself stays private in `Documents\EldoriaBackup\robelior-design\kit-elf-silverwood.webp`).

```powershell
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/elfland_kit.py -- [--only id,id] [--list]
mise run assets prepare <id>                      # GLB export, validation, plain four-view renders
mise exec -- blender --background --factory-startup --python tools/gen/elfland_walkcheck.py -- [--layout tools/gen/elfland_layout.json] [--self-test]
mise exec -- blender --background --factory-startup --python-exit-code 1 --python tools/gen/elfland_facecheck.py -- [--only id,id] [--self-test]
mise exec -- blender --background --factory-startup --python tools/gen/elfland_scene.py -- [--write-layout] [--render hero,ground,top,dusk] [--compare] [--mountains DIR] [--toy DIR]
mise exec -- blender --background --factory-startup --python tools/gen/elfland_preview.py -- [--parts] [--overview] [--contact] [--tree]
node --test tests/elfland.test.mjs
```

Order after a change: rebuild the kit, run both checks, `assets prepare` for the changed ids, previews, and last `mise exec -- node tools/scrub-blend-paths.mjs assets/source/env-elfland-*.blend` followed by `--check` (every rebuild writes the local folder into the .blend again).

Preview renders (coloured, with a vertex-colour material) go to `%USERPROFILE%\Documents\EldoriaBackup\toy-elf-preview\`, never into the repository.

## Conventions

1 Blender unit = 1 stud, z up, front = -Y. Every mesh object <= 4000 triangles (ground tiles <= 500) and <= 64 studs per axis. Mesh objects per id: `<id>` (body), optional `<id>_Neon` (glowing parts, material name ends with `_Neon`) and `<id>_Water` (material ends with `_Water`; set it transparent in Studio). Walking surfaces of platforms, stairs and bridges are at z = 0 of the module (pivot on the surface). Collision proxies (Box, Wedge, Hull) are in the spec only.

## Snap rules

Sockets (name, type, position, yawDeg) are computed from the generator constants. Two modules join when the types are mates and the world positions coincide (<= 0.5 stud): `trunk-top`/`trunk-bottom`, `trunk-deck`/`trunk-mount` (platforms, stairs, limbs, brackets on the 8 stud grid of the trunk), `ring-end`/`ring-start` (four ring quarters or four stair quarters make a ring or a 32 stud full turn), `walk-end` facing `walk-end` (ring edge, walkway, bridge, deck, stair), `support-tip`/`deck-support` (limb-a or bracket under a deck-32), `crown-mount`/`crown-base`, `rail-mount-8`/`-16`, `gate-mount`. A deck-32 has a `housePad` socket (24 x 24 studs, floor on the gold outline) for another team's house. Giant tree: root base 24 + trunks of 32 + fork 24 + crown 35: 4 trunks give 176 studs to the crown seat and about 211 studs in total, trunk about 28 studs across. Step rise 1 stud, 8 risers per module, walking width >= 10, slope <= 27 degrees at the walking line.

## Modules

Triangles per mesh object (body+Neon+Water), size of the whole asset in studs.

| Id | Triangles | Size x, y, z | Sockets | What |
| --- | --- | --- | ---: | --- |
| `env-elfland-banner-leaf` | 166 | 8.3 x 2.8 x 18.7 | 0 | Green banner with a gold leaf emblem on a wooden pole with a gold finial, 18.7 studs high. |
| `env-elfland-bridge-arched-32` | 964 | 13.5 x 34.3 x 12.3 | 2 | Arched elven bridge 32 studs long, ivory deck with gold inlay, parapets with gold rail and leaf ornament, finial posts. |
| `env-elfland-bridge-rope-32` | 912 | 11.3 x 34.0 x 9.5 | 2 | Sagging wood-and-rope bridge 32 studs long with leaf bunches on the rails. |
| `env-elfland-fern-giant` | 2080 | 22.4 x 17.8 x 3.5 | 0 | Giant fern: ten arching fronds with chunky leaflets, about 20 studs across. |
| `env-elfland-ground-leaf-litter` | 226 | 8.0 x 8.0 x 0.5 | 0 | Leaf litter ground tile: 8 x 8 studs, 0.5 thick, brown earth with scattered gold, ochre and green leaves. |
| `env-elfland-ground-moss` | 158 | 8.0 x 8.0 x 0.5 | 0 | Moss ground tile: 8 x 8 studs, 0.5 thick, patchwork of mossy greens, seamless on the 8-stud grid. |
| `env-elfland-ground-paving-ivory` | 120 | 8.0 x 8.0 x 0.5 | 0 | Ivory paving tile: 8 x 8 studs, four slabs with a gold border line and a gold leaf in the middle, seamless on the 8-stud grid. |
| `env-elfland-ground-roots` | 258 | 8.0 x 8.0 x 0.6 | 0 | Root ground tile: 8 x 8 studs, dark earth with low roots crossing the tile, seamless on the 8-stud grid (0.1 relief above the 0.5 slab). |
| `env-elfland-lantern-hanging` | 132+12 | 2.4 x 2.4 x 8.3 | 1 | Hanging gold lantern on a chain, glowing glass, about 8 studs long. |
| `env-elfland-lantern-post` | 158+12 | 3.2 x 3.2 x 13.5 | 0 | Ivory lantern post with gold collar and a warm glowing lantern, 14 studs high. |
| `env-elfland-moon-pool` | 916+48+6 | 23.2 x 23.2 x 8.2 | 0 | Octagonal moon pool, 24 studs across, ivory rim with gold inlay, four moonstone lamps and a water surface. |
| `env-elfland-mushroom-glow-a` | 112+312 | 13.2 x 10.9 x 8.8 | 0 | Glowing teal mushroom with stepped cap, white spots and three small ones around it. |
| `env-elfland-mushroom-glow-b` | 84+204 | 12.3 x 8.2 x 10.3 | 0 | Cluster of three violet glowing mushrooms, 9, 5.6 and 3.6 studs high. |
| `env-elfland-platform-bracket` | 100 | 17.4 x 5.6 x 9.9 | 2 | Curved wooden knee with ivory plates that carries a deck edge from the trunk (14 studs out, 6.5 up). |
| `env-elfland-platform-deck-16` | 180 | 16.5 x 16.5 x 7.4 | 16 | Square wooden deck 16 x 16 with ivory fascia and a pylon underneath, walkway sockets on all four edges. |
| `env-elfland-platform-deck-32` | 900 | 32.5 x 32.5 x 12.6 | 31 | Deck 32 x 32 with a marked 24 x 24 ivory house pad (housePad socket) for another team's house. |
| `env-elfland-platform-railing-16` | 288 | 17.1 x 1.1 x 4.5 | 3 | Ivory railing 16 studs long, gold rail and leaf ornament, 4 studs high. |
| `env-elfland-platform-railing-8` | 168 | 9.1 x 1.1 x 4.5 | 3 | Ivory railing 8 studs long, gold rail and leaf ornament, 4 studs high. |
| `env-elfland-platform-railing-gate` | 228 | 14.5 x 6.4 x 10.6 | 1 | Open elven railing gate, 12.9 studs wide, closes the opening of a ring quarter. |
| `env-elfland-platform-ring-quarter` | 732 | 26.3 x 26.3 x 10.8 | 5 | Quarter of a round deck that wraps the trunk (four make a ring, 51 studs across), ivory curb with gold trim and a railing that is open between 30 and 60 degrees. |
| `env-elfland-root-arch` | 984 | 54.9 x 23.9 x 27.3 | 0 | Arch of three twisted giant roots to walk under (14 wide, 12+ high), moss on top and hanging vines. |
| `env-elfland-root-curtain` | 1352 | 39.3 x 13.4 x 26.9 | 0 | Curtain of roots, moss and vines that drapes over a cliff face, 32 wide and 24 high, backing against the cliff at +Y. |
| `env-elfland-root-ground-a` | 264 | 27.5 x 19.1 x 5.6 | 0 | Low ground roots A: three meandering roots half buried in the ground with moss on top. |
| `env-elfland-root-ground-b` | 236 | 25.4 x 20.1 x 6.0 | 0 | Low ground roots B: another set of three roots, different bends. |
| `env-elfland-rune-stone` | 52+72 | 7.3 x 5.0 x 11.0 | 0 | Standing stone, 11 studs high, with softly glowing runes on its front. |
| `env-elfland-signpost` | 134 | 7.8 x 3.4 x 11.9 | 0 | Wooden signpost with two arrow boards and a gold leaf finial on a stone foot. |
| `env-elfland-spring-spout` | 380+12+102 | 11.8 x 24.3 x 11.2 | 0 | Ivory and gold spring: pedestal with a leaf spout, a falling water ribbon and a round basin. |
| `env-elfland-stair-spiral-quarter` | 776 | 26.3 x 26.3 x 14.6 | 3 | Quarter turn of a spiral stair around the trunk: 8 risers of 1 stud, 12 wide, outer railing; four make one full turn (32 studs). |
| `env-elfland-stair-straight` | 504 | 12.4 x 16.5 x 13.8 | 2 | Straight stair, 10 wide, 8 risers of 1 stud (rises 8 over 16 studs), ivory risers, wooden treads, gold nosing and railings. |
| `env-elfland-tree-crown-blossom` | 1140 | 62.5 x 63.4 x 35.7 | 1 | Giant pale pink blossom crown with pink and lilac leaf blocks and small white petal cubes. |
| `env-elfland-tree-crown-gold` | 732 | 61.4 x 61.7 x 35.8 | 1 | Giant golden-green crown, same shape as the green one with warm yellow-green leaf blocks. |
| `env-elfland-tree-crown-green` | 732 | 62.0 x 62.4 x 35.5 | 1 | Giant green crown: stepped layers of leaf blocks about 62 studs wide and 34 high. |
| `env-elfland-tree-crown-lobe-blossom` | 816 | 39.4 x 38.7 x 21.8 | 1 | Smaller pink blossom lobe (about 38 studs). |
| `env-elfland-tree-crown-lobe-gold` | 624 | 37.7 x 38.7 x 21.7 | 1 | Smaller golden-green leaf lobe (about 38 studs). |
| `env-elfland-tree-crown-lobe-green` | 624 | 37.4 x 40.0 x 21.9 | 1 | Smaller green leaf lobe (about 38 studs) for limb tips and for widening a canopy. |
| `env-elfland-tree-fork-top` | 412 | 33.0 x 33.0 x 24.7 | 2 | Giant tree fork: the trunk splits into three limbs and a flat crown seat, 24 studs high. |
| `env-elfland-tree-limb-a` | 156 | 41.5 x 16.7 x 13.3 | 2 | Heavy horizontal limb, about 46 studs, whose tip carries a deck-32 support point. |
| `env-elfland-tree-limb-b` | 148 | 42.3 x 27.0 x 28.3 | 2 | Rising limb, 34 studs, with a side twig; its tip takes a crown lobe. |
| `env-elfland-tree-root-base` | 978+24 | 59.0 x 55.5 x 24.6 | 1 | Giant tree root base: flared trunk foot with seven twisting roots, a pointed door recess with lanterns and two steps, about 24 studs high and 60 wide. |
| `env-elfland-tree-trunk-a` | 284 | 30.3 x 30.4 x 32.0 | 6 | Giant tree trunk segment A: 32 studs of twisted bark with plates and a burl, 28 studs across; stacks on the 8 stud grid. |
| `env-elfland-tree-trunk-b` | 284 | 29.8 x 30.4 x 32.0 | 6 | Giant tree trunk segment B: 32 studs, twists the other way than A so stacked trunks look grown rather than extruded. |
| `env-elfland-vine-hanging` | 432 | 5.9 x 4.9 x 24.8 | 0 | Hanging vine, 24 studs long, with leaf plates and a few pink buds. |
| `env-elfland-walkway-straight-16` | 840 | 12.9 x 17.1 x 7.0 | 2 | Straight 16 stud wooden walkway, 10 wide, with ivory side beams, gold trim and railings on both sides. |

## Sample scene

`tools/gen/elfland_layout.json` places four giant-tree settlement trees: a ground stair up to a ring at 32.5, an arched bridge to a second tree with a stair to a ring at 64.5, an arched bridge to a third tree, and a rope bridge to a fourth. Three trees carry a walkway and a deck-32 on two limb supports with a scene-only placeholder hut (not part of the kit). Around them: a path of ivory tiles with spring, moon pool, root arch, rune stone, lanterns, banners, glow plants, moss/litter/root ground tiles and a forest of far giant trees.

The scene also uses pieces of two kits that are not in this repository state. They are marked `external` in the layout, and the scene script takes their export folders from `--mountains` / `--toy` or the environment variables `ELFLAND_MOUNTAINS` / `ELFLAND_TOY`:

| Kit | Where | Files | Missing without it |
| --- | --- | --- | --- |
| Mountains kit | local branch only, not merged | `ENV-602-cliff_wall.glb`, `ENV-608-waterfall.glb` | cliff wall and waterfall behind the settlement |
| Toy nature kit | branch `claude/toy-nature-kit`, not merged | `env-toy-oak-a.glb`, `env-toy-spruce-a.glb` | the normal trees between the giant trees; only the far giant trees remain |

Without a folder or file the script prints a warning and skips those pieces; all `env-elfland-*` modules, the walk check and the tests work without them.

## Checks

- `elfland_walkcheck.py` casts rays on the walking surfaces of every module and, with `--layout`, of the assembled settlement: gaps, rise per step, ramp slope, deck flatness, headroom, walk-under clearance. All rays use one merged tree in world space. `--self-test` must reject a too high riser, a missing tread, low ceilings and a moved stair whose world matrix is ignored.
- `elfland_facecheck.py` looks at all ids: no back side of a face may be visible from outside, and no two faces that look the same way may overlap in one plane. Open sheets (water surfaces) and flat inlays (gold lines, leaf flecks) must be visible from their intended side instead. `--self-test` must reject a flipped face, a flipped sheet, a flipped inlay and a coplanar pair.

## Pending and decisions

- Pending: upload, Studio import, vertex-colour check in Studio (COLOR_0), placement, walk test, collision parts built in Studio, owner review of renders. Nothing here is uploaded; every upload still needs the owner's yes.
- Assigned draft area: Vier Reiche draft, X = -6000, Z = 1500. At placement time the new modules replace the old `env-elfkit-*` pieces (see ELF-KIT.md) in that area.
- Reuse decision: own bmesh generator with the toy_nature technique (no new dependency). The mountains kit supplies cliffs and waterfalls (this kit has none); `elfland_geo.py` is to be replaced by `toy_common` once the toy nature kit is merged.

## Known weak points

- The trunk has no taper: every stack joint uses the same ring, so a giant tree is equally thick from the root base to the fork (only a slight waist per segment).
- The layout walk check skips `clearance` paths: the root arch and the railing gate are checked for walk-under height as single modules only, not with their surroundings.
- The walk check measures the surface on three lines but headroom only on the middle line, and it ignores the width of a character. It is not a walk test with a Roblox avatar.
- The face check looks at one module at a time. Faces of two different modules that meet in the assembled scene (ring quarters, stacked trunks, tiles) are not compared.
- The door recess of the root base is decoration (about 10 studs deep, no interior). Roots, moss, vines and railings have no collision, so the settlement needs extra parts against falling off.
- Ring platforms stay open between 30 and 60 degrees. Openings without a bridge or walkway need `platform-railing-gate`, which is an OPEN gate and does not stop a fall.
- Leaf masses, roots and bark are plain blocks; the design sheet shows rounder leaves and finer ornaments (curved arches, crescent moon).
- The forest between the giant trees uses only two normal tree models, and both come from another kit. The huts are placeholders.
- Vertex colours, `_Neon` / `_Water` materials and scale are unverified in Studio.
