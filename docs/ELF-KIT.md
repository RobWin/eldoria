# Elf tree-house kit (`env-elfkit-*`) and shared modules (`env-sharedkit-*`)

Status 2026-12-24: **candidate, built in Blender only.** Not imported, not uploaded, not placed, not walk-tested. Owner review of the renders is open.

This kit supersedes the blockout models `ENV-2xx` (silverwood-kit) and the part-built look pieces `env-surprise-elf-*` for elf settlements. Direct replacements exist for `ENV-201` to `ENV-205`, `ENV-207`, `ENV-209`, `ENV-210` and for `env-surprise-elf-hollow-tree-door`, `-canopy-platform`, `-rope-bridge`, `-root-portal`. This kit has no counterpart for the mushrooms (`ENV-206`), the floor tile (`ENV-208`) and the elf furniture, shrines and ruins (chest, bed, shelf, table, moon shrine and so on). They stay in the repository and in the catalogue; do not use them for new elf settlements. The part-built look of `tools/studio/vr_strongholds.luau` (cylinder trunk, ball crown, box houses) is meant to be hidden behind these models; its invisible parts stay the collision. The Studio builder does not place the kit yet.

Landscape pieces (gates, arches, shrines, totem, beds, portal, hanger, mound) also have newer toy-style replacements `env-elfland-*`; see docs/ELFLAND-KIT.md, section "Old models and their replacements".

## Files

- Generator: `tools/gen/elf_kit.py` (modules), `tools/gen/elf_kit_geo.py` (sweeps, leaves, trim-sheet UVs), `tools/gen/elf_kit_preview.py` (assembled renders; its `layout()` holds the placement rules).
- Per id: `assets/specs/<id>.json`, `assets/source/<id>.blend`, `assets/catalog/models/<id>.json`; generated and ignored by Git: `assets/export/<id>.glb`, `assets/previews/<id>/`.
- Texture: the existing Silverwood exterior sheet (`silverwood-trim`, image ids in `assets/catalog/roblox-trim-sheet-ids.md`). No new texture. Glowing panes and lamps are separate meshes with a flat `_Neon` material.

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/elf_kit.py -- --only env-elfkit-house-gable --replace
node tools/assets.mjs prepare env-elfkit-house-gable
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --factory-startup --python-exit-code 1 --python tools/gen/elf_kit_preview.py -- [--large] [--dusk] [--views three-quarter,front]
```

## Modules

1 unit = 1 stud. Every mesh has one material and at most 3000 triangles, and is under 64 studs long. S and L are the shapes `SMALL` and `LARGE` of the builder.

| Id | Meshes | Triangles | Largest mesh | Size x, y, z (Blender, z up) | What |
| --- | ---: | ---: | ---: | --- | --- |
| `env-elfkit-bracket-low` | 1 | 1104 | 1104 | 3.8 x 32.5 x 24.1 | Long support bracket that passes below the stair, angles 200 to 325. |
| `env-elfkit-bracket-slim` | 1 | 888 | 888 | 2.5 x 14.9 x 13.4 | Support bracket of the neighbour deck. |
| `env-elfkit-bracket` | 1 | 1032 | 1032 | 3.7 x 31.1 x 20.3 | Curved support bracket for the outer deck, angles 25 to 100. |
| `env-elfkit-bridge-half` | 5 | 8922 | 2880 | 12.7 x 31.5 x 16.5 | Half bridge, 30 of 60 studs, on the builder's sag, with woven rails and living arches. |
| `env-elfkit-bridge-portal` | 3 | 4340 | 2500 | 17.3 x 4.7 x 19.0 | Gate of two grown trees with lanterns for the bridge heads. |
| `env-elfkit-canopy-gold-a` | 2 | 5960 | 2980 | 41.0 x 41.6 x 22.2 | Leaf pad, gold. |
| `env-elfkit-canopy-silver-a` | 2 | 5960 | 2980 | 42.7 x 42.0 x 20.5 | Leaf pad, silver green, A: folded single leaves on flat lobes. |
| `env-elfkit-canopy-silver-b` | 2 | 5960 | 2980 | 42.4 x 43.5 x 21.1 | Leaf pad, silver green, B. |
| `env-elfkit-hanger` | 1 | 820 | 820 | 1.7 x 33.6 x 27.5 | Twisted hanger from the trunk to the deck rim, angles 100 to 200. |
| `env-elfkit-house-gable` | 7 | 11147 | 2880 | 24.1 x 24.2 x 38.1 | House with swooping gable roof, pointed windows and open arched door; hollow shell. |
| `env-elfkit-house-spire` | 8 | 11745 | 2472 | 22.0 x 20.9 x 39.1 | House with twisted concave spire roof; same shell and door. |
| `env-elfkit-lantern-hanging` | 2 | 382 | 326 | 1.8 x 1.5 x 7.4 | Hanging tear-shaped lantern. |
| `env-elfkit-lantern-post` | 2 | 1094 | 1038 | 3.0 x 5.4 x 11.4 | Lantern post of three woven stems. |
| `env-elfkit-mound-l` | 1 | 1236 | 1236 | 53.5 x 53.5 x 7.4 | Quarter of the foot mound L. |
| `env-elfkit-mound-s` | 1 | 1236 | 1236 | 49.5 x 49.5 x 7.4 | Quarter of the foot mound S: paving, ashlar rim, mossy terraces. |
| `env-elfkit-platform-inner-l` | 1 | 376 | 376 | 11.4 x 13.9 x 1.4 | Inner deck sector L, 20 degrees. |
| `env-elfkit-platform-inner-s` | 1 | 376 | 376 | 10.0 x 13.8 x 1.4 | Inner deck sector S, 20 degrees, trunk to inner ring. |
| `env-elfkit-platform-l` | 1 | 1482 | 1482 | 19.1 x 21.6 x 4.9 | Outer deck sector L, 20 degrees. |
| `env-elfkit-platform-s` | 1 | 1482 | 1482 | 17.1 x 19.5 x 4.9 | Outer deck sector S, 20 degrees: radial boards, gold inlay, carved rim with pointed lace arches. |
| `env-elfkit-platform-slim` | 1 | 1350 | 1350 | 12.8 x 16.0 x 4.9 | Deck sector of the neighbour tree, 30 degrees. |
| `env-elfkit-railing-l` | 1 | 1216 | 1216 | 19.1 x 1.7 x 5.1 | Railing for one deck sector L (chord 18.4). |
| `env-elfkit-railing-s` | 1 | 1112 | 1112 | 17.0 x 1.7 x 5.1 | Railing for one deck sector S (chord 16.3). |
| `env-elfkit-railing-slim` | 1 | 1008 | 1008 | 12.6 x 1.7 x 5.1 | Railing for the neighbour deck (chord 11.9) and, scaled, the stair opening. |
| `env-elfkit-root-door-l` | 2 | 3060 | 2948 | 23.0 x 9.0 x 20.3 | Root arch with lanterns around the root door L. |
| `env-elfkit-root-door-s` | 2 | 3060 | 2948 | 20.6 x 9.0 x 20.3 | Root arch with lanterns around the root door S. |
| `env-elfkit-slimtree-foot` | 1 | 2460 | 2460 | 48.1 x 45.3 x 19.0 | Root collar of the neighbour tree. |
| `env-elfkit-slimtree` | 5 | 6924 | 1944 | 48.9 x 48.0 x 147.1 | Neighbour tree (radius 9) with six limbs, runs 60 studs below its deck. |
| `env-elfkit-stair-end-l` | 2 | 1476 | 904 | 10.2 x 14.9 x 9.1 | Spiral stair L, last two steps. |
| `env-elfkit-stair-end-s` | 2 | 1476 | 904 | 10.7 x 15.0 x 9.1 | Spiral stair S, last two steps. |
| `env-elfkit-stair-l` | 2 | 1852 | 1008 | 14.6 x 15.9 x 10.1 | Spiral stair L, three steps with stringer and rail. |
| `env-elfkit-stair-s` | 2 | 1956 | 1112 | 15.2 x 16.1 x 10.1 | Spiral stair S, three steps with stringer and rail. |
| `env-elfkit-trunk-l` | 22 | 26346 | 2852 | 99.4 x 107.7 x 178.3 | Great tree L: as S for the main settlement (trunk radius 20, height 205). |
| `env-elfkit-trunk-s` | 22 | 26346 | 2852 | 92.9 x 96.0 x 159.7 | Great tree S: silver trunk with hollow root room, pointed door cut, twisting roots and eleven limbs. |
| `env-elfkit-vine` | 1 | 950 | 950 | 8.7 x 1.8 x 10.8 | Hanging leaf strands for deck edges and limbs. |
| `env-sharedkit-lamp-base` | 1 | 400 | 400 | 3.1 x 3.1 x 3.0 | Neutral octagonal lamp base. |
| `env-sharedkit-railing-post` | 1 | 308 | 308 | 1.3 x 1.3 x 4.0 | Neutral railing post, stone and timber. |
| `env-sharedkit-stair-step` | 1 | 200 | 200 | 10.5 x 2.9 x 1.0 | Neutral straight step, 10 wide, 1 high, 3 deep. |

## Placement

Angles are the angles of the builder (0 = root door, rising with the stair). `outward(angle, radius, y)` is its frame: -Z points away from the trunk. Ring modules are built for exactly this frame (+Y in Blender = -Z in glTF). Trunk and mound have their door at glTF +Z: `outward(0, 0, y) * CFrame.Angles(0, math.pi, 0)`. Whether the Studio import keeps this front and pivot is not verified (earlier imports arrived yawed).

| Id | Pivot |
| --- | --- |
| `env-elfkit-bracket-low` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius R - 1, deck surface; L: scale 1.07 |
| `env-elfkit-bracket-slim` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius 8, deck surface |
| `env-elfkit-bracket` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius R - 1, deck surface; L: scale 1.07 |
| `env-elfkit-bridge-half` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius outer - 1, deck surface; second half turned by 180 degrees at the far end |
| `env-elfkit-bridge-portal` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; bridge head, deck surface |
| `env-elfkit-canopy-gold-a` | middle of the pad; use at the canopy snap points of the trunks |
| `env-elfkit-canopy-silver-a` | middle of the pad; use at the canopy snap points of the trunks |
| `env-elfkit-canopy-silver-b` | middle of the pad; use at the canopy snap points of the trunks |
| `env-elfkit-hanger` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius R - 2, deck surface; L: scale 1.06 |
| `env-elfkit-house-gable` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius shape.house, deck surface; door at -Y, towards the trunk |
| `env-elfkit-house-spire` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius shape.house, deck surface; door at -Y, towards the trunk |
| `env-elfkit-lantern-hanging` | top of the chain, hangs down |
| `env-elfkit-lantern-post` | foot, arm towards +Y |
| `env-elfkit-mound-l` | tree axis at ground level (site.y), door at -Y (glTF +Z); covers builder angles 0 to 90, use four |
| `env-elfkit-mound-s` | tree axis at ground level (site.y), door at -Y (glTF +Z); covers builder angles 0 to 90, use four |
| `env-elfkit-platform-inner-l` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius 26.5, deck surface |
| `env-elfkit-platform-inner-s` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius (R + inner) / 2 = 22.5, deck surface |
| `env-elfkit-platform-l` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius 43.5, deck surface |
| `env-elfkit-platform-s` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius (inner + outer) / 2 = 38.5, deck surface |
| `env-elfkit-platform-slim` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; radius 16 from the neighbour axis, deck surface |
| `env-elfkit-railing-l` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; chord middle, radius 53 cos 10 = 52.2 |
| `env-elfkit-railing-s` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; chord middle, radius 47 cos 10 = 46.3 |
| `env-elfkit-railing-slim` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; chord middle, radius 23 cos 15 = 22.2 |
| `env-elfkit-root-door-l` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; angle 0, radius R, ground |
| `env-elfkit-root-door-s` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; angle 0, radius R, ground |
| `env-elfkit-slimtree-foot` | tree axis at ground height |
| `env-elfkit-slimtree` | tree axis at deck height |
| `env-elfkit-stair-end-l` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; angle 35 + 33 * 8.2857, radius R, y = 33 |
| `env-elfkit-stair-end-s` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; angle 305, radius R, y = 27 |
| `env-elfkit-stair-l` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; angle 35 + 3 k * 8.2857, radius R, y = 3 k (k = 0 to 10) |
| `env-elfkit-stair-s` | in the frame of the builder's outward(angle, radius, y): +Y (glTF -Z) points away from the trunk; angle 35 + 30 k, radius R, y = 3 k (k = 0 to 8) |
| `env-elfkit-trunk-l` | tree axis at ground level (site.y), door at -Y (glTF +Z) |
| `env-elfkit-trunk-s` | tree axis at ground level (site.y), door at -Y (glTF +Z) |
| `env-elfkit-vine` | top middle, hangs down |
| `env-sharedkit-lamp-base` | foot middle; a post sits at z = 2.95 |
| `env-sharedkit-railing-post` | foot middle |
| `env-sharedkit-stair-step` | foot middle, nose at -Y |

Dimensions taken from `vr_strongholds.luau`:

| Constant | S | L | Neighbour |
| --- | ---: | ---: | ---: |
| Trunk radius / height | 16 / 180 | 20 / 205 | 9 / 130 |
| Deck height | 30 | 36 | as its tree |
| Deck inner / outer radius | 29 / 48 | 33 / 54 | 9 / 24 |
| House radius | 39 | 45 | - |
| Stair | 29 steps of 10 degrees | 35 steps of 8.2857 degrees | - |

- Root door: opening 35 degrees wide (9.6 studs at S, 12.0 at L), 13 high, pointed. The root room is hollow, radius R - 2.5.
- House: shell 14 x 12.8, walls 0.8 thick, door 8.4 wide and 12.1 high towards the trunk; free floor for the builder's chest position. The roof overhangs to about 20 x 20.
- Bridge: two halves on the builder's sag (60 long, 2.5 deep). The neighbour's centre lies at outer + 58 + 24.
- Leaf crowns: at the `snapPoints` (`canopy-*`: position, scale, silver or gold) in the specs of the trunks and `env-elfkit-slimtree`.
- Brackets: `bracket` for angles 25 to 100 (below 25 its foot would stand in the root door), `bracket-low` for 200 to 345, `hanger` between; elsewhere they would cut the stair.

## Rules for the import

- Leaf meshes (`leaves`, `strands`, `foliage`) are single-sided polygons, not alpha cards (the sheet has no alpha): set `DoubleSided = true`. They never collide.
- `env-sharedkit-*` use only the cells 0, 3 and 13, so the same UVs show ashlar, dark oak and flagstone when the Ironpeak sheet is assigned.
- Lights are not part of the models; the builder has to add PointLights at the lamps.

## Known weak points

- The normal map of the sheet is strong: beams and boards look rough at arm's length. The texture density is 15 px per stud (see TRIM-SHEET-CONVENTION).
- Tints (silver green, grey-green roof, dark furrows) use vertex colour. If Studio ignores it, the leaves turn ivory and green and the roofs a brighter green.
- No LODs were made. One S settlement with one neighbour tree is about 0.6 million triangles, more than half of it leaves.
- No model for the ring wall and gate of the main settlement.

Landscape modules for the elf realm (giant tree, platforms, bridges, stairs, roots, ground tiles; this kit has no houses) are in [ELFLAND-KIT.md](ELFLAND-KIT.md).
