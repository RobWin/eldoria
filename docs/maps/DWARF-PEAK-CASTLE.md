# Dwarf peak castle: castle built into a mountain (second slice)

Status: preview candidate. Not uploaded, not imported, not walk-tested in Studio. Owner review pending.

## Scope

A small excerpt of the owner's request for a dwarf castle carved into a snowy mountain: castle front in the rock (towers, walls, gate slot),
three hall bays behind it, a walkable approach from the ground. Ten `env-toypeak-*` modules (four castle modules below and six mountain
modules, generator `tools/gen/toy_peak_landscape.py`; the later drop-in replacements are listed in `TOY-REPLACEMENTS.md`)
and a sample scene (`tools/gen/toy_peak_sample.py`) that reuses the RobelioR rock kit for the mountain. Style: blocky low-poly, flat vertex colours,
palettes identical to the toy dwarf landscape kit. The private concept sheets were looked at only; nothing was traced or copied.

## New modules (grid 16 studs, 1 unit = 1 stud, z up, front -Y, pivot bottom centre, facade back face flat at y = +8)

| Module | Size (w x d x h) | Notes |
| --- | --- | --- |
| `env-toypeak-castle-wall-a` | 16 x 16 x 32 | masonry, gold cornice, snow-capped crenellations, 3 lit windows |
| `env-toypeak-castle-tower-a` | 16 x 16 x 48 | navy hammer banner, lit windows, crenellations, slate roof |
| `env-toypeak-gate-slot-a` | 64 x 16 x 48 | empty slot 32 wide x 32 high at the bottom centre over the whole depth, rune lintel, shield, banners |
| `env-toypeak-hall-bay-a` | 32 x 32 x 24 (+1 floor slab below) | floor top z = 0, open front at y = -16, doorways 8 x 12 in both side walls, 4 columns, 2 braziers |

Castle row in the sample: tower, wall, gate slot, wall, tower at x = -64 .. 64 on the platform (z = 32), facade back at y = +8. Hall bays at
x = -32, 0, 32, y centre 24 (behind the facade from y = +8), floor top at the platform height. The gate slot and the hall bays use multi-box
collision proxies (see the specs); proxies are to be built in Studio.

## Mountain modules (own, slice 2)

Irregular faceted rock, flat base at z = 0, snow as white faces of the same mesh, every mesh 48 (brow 48 x 32 x 32) studs, 88 to 152 triangles,
three stacked collision boxes each, same grey/snow colour ramp. Generator: `rock_mass` in `tools/gen/toy_peak_landscape.py`.

| Module | Size | Notes |
| --- | --- | --- |
| `env-toypeak-massif-a` | 48 x 48 x 48 | broad block with a ridged shelf, 3 spurs |
| `env-toypeak-massif-b` | 48 x 48 x 48 | tapering, leaning, jagged |
| `env-toypeak-peak-a` | 48 x 48 x 48 | pointed summit, snow from 1/3 height |
| `env-toypeak-flank-a` | 48 x 48 x 48 | steep on one side, long slope on the other |
| `env-toypeak-flank-b` | 48 x 48 x 48 | own mesh (not a mirror): terrace, front-to-back ridge |
| `env-toypeak-brow-a` | 48 x 32 x 32 | overhang leaning to -Y over the upper tier |

Sample rules (asserted by `--check`, with negative controls): every rock piece (own and reused kit ledges/stairs, backdrop included) has base sample
points that lie inside the ground or another piece 2 studs above the base (control: a piece lifted by 6 studs fails). No visual rock mesh inside the hall
levels, castle tier 2, gate passage, front of the facade or the route corridor (control: a massif dropped into the halls is caught). The brow rests on
the rock column behind tier 2 (not on the flanks) and leans out over it.

Layout: platform z = 27.8 (kit ledges sunk 2 studs, route heights 0 / 14 / 27.8). Hall level 1 (walkable, in the walk route) at z 27.8, hall level 2
(decor only, no walk route, collision off) at z 52.8, castle tier 2 (3 towers, 3 walls, decor) on the roofs at z 76.8, y = 14. The gate stand-in has a
stepped gold arch and a warm light; sky is darker blue, sun stronger.

Castle-to-mountain ratio (castle 128 wide, top at 125 now / 80 before; mountain without backdrop): before 0.414 width, 0.282 height; after
0.43 width, 0.69 height (mountain 299 wide, 181 high). The width ratio barely moved: the mountain got lower and broader flanks, the castle got taller.

## Interface to the dwarf landscape kit (`env-toydwarf-*`, other branch)

Both kits use the 16 stud grid and a facade back face at y = +8. Statues, braziers, lamp posts, pillars and parapets come from the
dwarf session's `env-toydwarf-*` kit, not from this one. The dwarf kit's hall gate (32 x 32, passage 14 wide x 18 high, round arch, into a
two-level cliff row) goes into the slot of `gate-slot-a` (x -16 .. 16, z 0 .. 32, y -8 .. +8). Their cliffs, stairs (rise 16 over run 32) and viaduct
(`env-toydwarf-cliff-*`, `-stairs-carved`, `-viaduct-*`) can replace the rock-kit ledges and stairs of the sample; the rock-kit stairs have the same rise and run.
The sample uses a non-exported stand-in gate made of boxes (opening 14 x 18) instead.

## Reuse

| Part | Decision | Why |
| --- | --- | --- |
| `toy_nature.py` (Part, hull_part, obox, ring, material, JSON writer) | reused, imported unchanged | same vertex-colour technique |
| masonry, banner, window, snow, lantern, brazier builders | adapted copies in `toy_peak_landscape.py` | the dwarf kit file lives in another branch; palettes are equal |
| RobelioR rock kit: terrace ledge and rock stairs | reused in the sample only (platform, hall foundation, approach), scaled by 1/0.28 | proven modules with ramp proxies |
| RobelioR massif face / corner / cap / peak / peak top / massif | no longer used | cube stacks read as a symmetric stepped pile and the snow tips floated: replaced by the own massif, peak, flank and brow modules |
| castle wall, tower, gate slot, hall bay | new | no existing module fits |
| gate stand-in, doorway plugs, ground, spruces (`env-toy-spruce-a` builder) | scene dressing in the sample, not exported | render and walk check only |

Rock kit: commit `9cd29bea` (toy-nature branch). Extract it with
`git archive 9cd29bea tools/gen assets/specs assets/source/eldoria-robelior-rock-kit.blend | tar -x -C <dir>`, then pass `<dir>` to the sample:

    mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 \
        --python tools/gen/toy_peak_sample.py -- <dir> --scene --walk [--parts] [--save <outside-repo>.blend]

The sample `.blend` embeds rock-kit meshes: save it outside the repository, never commit it. Previews go to `assets/previews/toypeak-sample/` (git-ignored).

## Walk check (sample)

`--walk` drops rays on the collision proxies (not the visual meshes) along ground, stairs 1, landing, stairs 2, platform, gate (14 x 18), central hall, doorway,
right hall bay, every 0.5 studs, and runs three negative controls (stairs 2 removed, gate closed, doorway plugged) that must fail. Limits: proxies only, point
probes instead of a swept capsule, no jumping, thin proxies below 0.2 stud can be missed, the corridor width is capped at 14 + 14 studs.

## Limits and open points

- Not uploaded, not imported, not walk-tested in Studio; the 1 unit = 1 stud import is assumed.
- The gate slot is exactly 64 studs wide (the toy kit streams below 64): check in Studio.
- Two hall levels (upper one decor only, not walkable); the concept shows many levels, a statue pair, waterfalls and bridges. Hall side doorways of the end bays are plugged by a stand-in.
- Mountain is piles of rounded lumps: the rear and side read as stacked boulders, no cliff faces, waterfalls, bridges or statues. Distant mountains are small clusters of the same pieces.
- Wall and tower tops are not walkable (solid boxes); stairs inside the towers are not modelled.
- Concept images are private and not committed. Catalog "design" pictures are not set (see below).
