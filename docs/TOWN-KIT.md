# Town kit (env-townkit-*)

Half-timbered Greenvale town: three house widths, clock-tower gate, fountain, stalls, banners, lamps, plus paving and waterside modules.
Generators: `tools/gen/town_kit.py` (houses, registry), `town_kit_square.py` (tower, fountain, stalls, banners), `town_kit_pier.py`
(paving, low wall, pier, stilt platform), `town_kit_geo.py` (mesh helpers), `town_kit_layout.py` (square layout and furniture plan),
`town_kit_preview.py` (renders). Built only: nothing is uploaded, imported or placed in Studio.

```
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/town_kit.py -- [--only id,id] --replace
mise exec -- blender --background --factory-startup --python-exit-code 1 --python tools/gen/town_kit_preview.py -- --single <id,id> [--az 30,210] [--res 700x560]
mise exec -- blender --background --factory-startup --python-exit-code 1 --python tools/gen/town_kit_preview.py -- --square [--views overview,street,tower,west,water]
py -I tools/gen/town_kit_layout.py --check          # furniture plan: inside the room, no overlap, door apron clear
```

Pinned Blender 5.2.5 (`mise exec -- blender`). Only the uploaded Greenvale exterior trim sheet is used; lit panes and lamps are separate flat `_Neon` meshes.
Units: studs (0.28 m), z up, ground z = 0, front (street side, door) = -Y (glTF +Z).

## Modules (31)

| Group | Ids | Notes |
| --- | --- | --- |
| House, 3 widths s/m/l (16/22/28 wide) | `house-ground-{s,m,l}`, `house-upper-{s,m,l}`, `house-roof-{s,m,l}` | stack at x/y of the ground storey, all at z = 0 (upper starts at 13, roof at 24); ground is a hollow enterable shell, door 9 x 12 (R15 needs 8 x 11), one collision box per wall |
| Clock tower, 4 stages | `clock-tower-base` (passage 9 x 12), `-shaft` (z 26), `-clock` (z 60), `-spire` (z 82) | |
| Square | `fountain`, `stall-produce`, `stall-cloth`, `handcart` | |
| Banners, lamps | `banner-pole-{red,blue}`, `banner-wall-{red,blue}`, `bunting`, `lamp-post`, `sign-hanging` | wall pieces: wall plane at y = 0 |
| Paving, wall | `paving-tile` (16 x 16, top 0.8), `low-wall` (16 x 1.8 x 4.6) | tiles in any grid |
| Waterside (z = 0 is the water surface) | `pier-deck` (16 x 12, top 4), `pile` (16 tall, 8 below water), `stilt-platform` (16 x 16, deck 9), `ladder` (12), `bollard` (4.4; ground module) | pier deck top is flush with the paving when placed at z = -3.2 |

## 2D floor plan of the ground storey

Plan view, +Y up (back wall at the top), door in the front wall at the bottom. Walls 1 thick, interior = footprint minus 1 on each side,
ceiling beams at 12.2-13.25. `A` = door apron: door width + 1 stud each side, 7.5 deep, kept free of furniture. Furniture comes from
the existing `env-surprise-hum-*` modules, unchanged except for a uniform scale where noted; coordinates are in the house frame (centre of the footprint).

```
Medium house, 22 x 20 (door at x = -4, 9 wide)
 +-----------------------------------------+  y = +10
 | BED     |      .        | HEARTH x0.8   |
 | (-7.6,  |   TABLE x0.9  | (5.2, 6.5)    |
 |  4.2)   |   (-2.3,1.7)  |               |
 |         |               |           SH   |  shelf (9.25,-0.5), faces west
 |   AAAAAAAAAA            |  CRATES        |  crates (5.6,-6.8)
 |   AAAAAAAAAA            |                |
 +--------[ DOOR ]--------------------------+  y = -10
```

| House | Module | x, y | yaw | scale |
| --- | --- | --- | --- | --- |
| s 16 x 18 (door x = 0) | cottage-bed | -2.2, 5.6 | 90 | 1.0 |
| | cottage-shelf | -6.25, 0.5 | 90 | 1.0 |
| | crate-stack | 5.3, 3.0 | 90 | 0.8 |
| m 22 x 20 (door x = -4) | cottage-hearth (back wall) | 5.2, 6.5 | 0 | 0.8 |
| | cottage-bed (left wall) | -7.6, 4.2 | 0 | 1.0 |
| | cottage-table | -2.3, 1.7 | 0 | 0.9 |
| | cottage-shelf (right wall) | 9.25, -0.5 | -90 | 1.0 |
| | crate-stack | 5.6, -6.8 | 0 | 1.0 |
| l 28 x 22 (door x = -7.5) | inn-bar (back wall) | 6.0, 4.9 | 0 | 1.0 |
| | cottage-hearth (left wall) | -10.5, 4.0 | 90 | 0.8 |
| | tavern-table | -4.5, 2.6 | 0 | 0.8 |
| | tavern-table | 6.0, -5.4 | 0 | 0.8 |
| | crate-stack | 11.0, -6.8 | 90 | 0.7 |

Yaw: 0 = front towards -Y (into the room from the back wall), 90 = towards +X, -90 = towards -X. The hearth is scaled to 0.8 because the
full hearth (15.8 tall) breaks the 13.25 ceiling. `town_kit_layout.py --check` verifies room bounds, overlaps and the clear apron for all three plans.

## Town square layout

`town_kit_layout.layout()` is the reference list for a Studio builder: 144 x 96 studs of paving, fountain in the middle, two stalls, handcart, six
lamps and two banner poles; the clock tower (four stacked stages) forms the north gate between two `env-greenvale-crownkeep-wall-straight` runs
and two `corner-tower` pieces; houses (l, m, s) line the west and east sides facing the square; the south is a quay of `low-wall` with a gap, three
`pier-deck` modules, piles, bollards and a stilt platform with a ladder. Renders: `assets/previews/town-kit-assembly/square-*.png`.

## Known limits

- The trim sheet's normal map is strong (Cycles shows it bumpy; previews use strength 0.22). The sheet is shared with Greenvale and not changed here.
- The upper storey is sealed, so furniture exists only on the ground floor. Hearth chimney and roof chimney are not aligned in detail.
- Collision proxies are boxes (stilt platform: deck plus three rails; ladder: one thin box); the climbing volume is gameplay, not authored.
- No Studio import, upload or playtest has happened; nothing here is verified in Roblox.
