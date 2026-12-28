# Dwarf peak castle: castle built into a mountain (first slice)

Status: preview candidate. Not uploaded, not imported, not walk-tested in Studio. Owner review pending.

## Scope

A small excerpt of the owner's request for a dwarf castle carved into a snowy mountain: castle front in the rock (towers, walls, gate slot),
three hall bays behind it, a walkable approach from the ground. Four new modules (`env-toypeak-*`, generator `tools/gen/toy_peak_landscape.py`)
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

## Interface to the dwarf landscape kit (`env-toydwarf-*`, other branch)

Both kits use the 16 stud grid and a facade back face at y = +8. The dwarf kit's hall gate (32 x 32, passage 14 wide x 18 high, round arch, into a
two-level cliff row) goes into the slot of `gate-slot-a` (x -16 .. 16, z 0 .. 32, y -8 .. +8). Their cliffs, stairs (rise 16 over run 32) and viaduct
(`env-toydwarf-cliff-*`, `-stairs-carved`, `-viaduct-*`) can replace the rock-kit ledges and stairs of the sample; the rock-kit stairs have the same rise and run.
The sample uses a non-exported stand-in gate made of boxes (opening 14 x 18) instead.

## Reuse

| Part | Decision | Why |
| --- | --- | --- |
| `toy_nature.py` (Part, hull_part, obox, ring, material, JSON writer) | reused, imported unchanged | same vertex-colour technique |
| masonry, banner, window, snow, lantern, brazier builders | adapted copies in `toy_peak_landscape.py` | the dwarf kit file lives in another branch; palettes are equal |
| RobelioR rock kit: massif face / corner / cap / buttress / terrace ledge / rock stairs / rock peak / peak top / massif (ENV-664..668, 604, 618, 619, 622) | reused in the sample only, recoloured to grey rock and snow, scaled by 1/0.28 | proven modules, ledge and stairs proxies |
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
- One hall level only; the concept shows many levels, a statue pair, waterfalls and bridges. Hall side doorways of the end bays are plugged by a stand-in.
- The mountain blocks are the rock kit's; a few of its modules have small black cave pits that are inherited.
- Wall and tower tops are not walkable (solid boxes); stairs inside the towers are not modelled.
- Concept images are private and not committed. Catalog "design" pictures are not set (see below).
