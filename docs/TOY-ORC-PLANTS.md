# Toy orc plant kit (env-toyorc-*)

16 orc-only plant modules in the blocky low-poly toy style of the [toy orc landscape kit](TOY-ORC-LANDSCAPE.md): ember and ash fungi, a thorn hedge on the 16 stud grid, a root arch,
vines for palisades and ramparts, a trophy tree, ember pods and mushroom farms. Built from code; the colour is the vertex attribute `Col` (COLOR_0), no texture.
Small orc plants (ash grass, ferns, scrub, thorn bushes, thorn tree) are a different kit, `env-toy-orc-*`, and are not repeated here.
The mood follows private images and design sheets of the owner; nothing of them is copied, traced or stored in the repository.

**Status (2026-12-29): uploaded 2026-12-29 (all 16 models, moderation Approved; ids in assets/catalog/roblox-model-ids-toyorc.md), placed in a local test place, not walk-tested, no owner approval.**

## Files and commands

| File | Content |
| --- | --- |
| `tools/gen/toy_orc_plants_layout.py` | Single source without Blender: ids, sizes, sockets, colliders, compositions, sample scene, checks; reuses the rules of `toy_orc_landscape_layout.py` |
| `tools/gen/toy_orc_plants.py` | One builder per id; build pipeline, palette and part helpers come from `toy_orc_landscape.py` and `toy_orc_landscape_geo.py` |
| `tools/gen/toy_orc_plants_preview.py` | Renders only, output outside the repository |
| `tools/studio/toy_orc_plants_data.luau` | Generated colliders, sockets, vine mounts and sample placements in the Roblox frame |
| `tests/toy-orc-plants.test.mjs` | Layout check, negative selftest, jump and headroom rule, spec and catalogue entries, GLB and mesh checks (skipped without exports) |

```
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_plants.py -- --replace [--only pod-plant-a,root-arch]
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/toy_orc_plants_preview.py -- --views --contact | --scene | --compose
py -I tools/gen/toy_orc_plants_layout.py --check | --selftest | --write | --check-data | --check-mesh [--require-glb] [ids] | --table
node tools/scrub-blend-paths.mjs assets/source/env-toyorc-*.blend
node --test tests/toy-orc-plants.test.mjs
```

## Rules

- Frame, pivot, grid, status texts and the extra yaw of 180 degrees for imported visuals are those of the landscape kit. Limit: 3000 triangles per mesh; larger pieces are split into `body-1`, `body-2`, ...; the glow is a separate mesh `fire` (material Neon in Studio).
- Thorn hedge: socket `hedge` on the centre line of the cell edge, pieces turn in steps of 90 degrees. Colliders are 15 high and closed at the joints, well above the highest jump (10.4). The briars cross every cell edge on the centre line at
  the same heights, so a piece may be turned by 180 degrees. The line is the same as that of the palisade, so a hedge can stand flush against a palisade cell; the check does not treat that as a closed joint.
- Passages: `thorn-hedge-arch` 8 wide and 9.5 high, `root-arch` 10 wide and 8.6 high (needed: 7.9). `--check` fails on a collider, `--check-mesh` on mesh inside them.
- Vines (`vine-wall-*`) have no collision and hang on the front of another piece at the same x and yaw. Pivot y in the frame of that piece: `palisade-straight` -2.1, `palisade-tall` -2.9, `rampart-straight` -7
  (z of the Roblox frame in `mounts` of the data file). Their ids contain "wall" as requested; they must not be put into a house layout, where names with that word are read as room parts.
- No collision on purpose: `fungus-ember-a`, `fungus-ember-b` (at most 3 high) and the vines. Everything else has boxes that are compared with the exported mesh at body height (at most 1.25 mesh outside, at most 2.0 box without mesh);
  leaves and thorn tips within 1.25 of a box can be brushed through.
- Glow is never one flat tone: spots and cracks run from a dark red rim to an amber core, pods show a deep red to orange body behind dark shell plates.
- `trophy-tree` is a landmark for camps; the hanging skulls and banners end above head height and have no collider.

## Modules

| Id | Size (w x d x h) | Collision | Content |
| --- | --- | --- | --- |
| `env-toyorc-fungus-ember-a` | 5 x 4.1 x 2.9 | none (soft) | Group of five ember mushrooms: dark red faceted caps with sunken glowing spots, glowing gill slits between dark ribs, charcoal stems on an ash clod; no collision |
| `env-toyorc-fungus-ember-b` | 5.6 x 4.4 x 2.1 | none (soft) | Low spreading group of seven flat ember mushrooms in burnt orange, brown and ash grey, two of them glowing, on a crust of cinders; no collision |
| `env-toyorc-fungus-ash-cluster` | 7.4 x 6.4 x 6.2 | 1 box | Chunky cluster of tall ash grey mushrooms with warty pale caps, glowing gill slits and a few ember spots, a rope ring and a bone at the foot, solid |
| `env-toyorc-fungus-giant` | 14 x 13.6 x 16.4 | 5 boxes | Giant dark red mushroom as a landmark: thick bent stem with a rope ring and tusks, shelf fungi, a small mushroom at its foot and a tiered cap with ember spots and glowing gill slits; the cap is above head height |
| `env-toyorc-thorn-hedge-straight` | 16.9 x 6.9 x 17.1 | 1 box | High hedge segment of thick interwoven black briars with long pale thorns, dry red leaves and a few ember buds; blocks like a palisade |
| `env-toyorc-thorn-hedge-corner` | 11.7 x 11.8 x 17.8 | 2 boxes | Corner of the thorn hedge round a gnarled root post; arms to the -X and the +Y edge |
| `env-toyorc-thorn-hedge-end` | 14.2 x 6.9 x 16.7 | 1 box | End piece of the thorn hedge: the briars wind down round a bone-hung stake, open end at +X |
| `env-toyorc-thorn-hedge-arch` | 18.1 x 6.9 x 18.1 | 3 boxes | Passage through the thorn hedge: the briars sweep up and over an opening 8 wide and 9.5 high with a horned skull at the crest |
| `env-toyorc-root-arch` | 25.6 x 7.9 x 17 | 8 boxes | Huge charred root that leaves the ground and dives back into it, wound round by a second root, with ember cracks and claw-like rootlets; opening 10 wide and 8.6 high |
| `env-toyorc-vine-wall-a` | 16.5 x 2.4 x 14.4 | none (the piece behind it blocks) | Dead brown vines climbing from the ground in a fan, with dry red leaves, thorns and ember buds; hangs flat on a palisade or rampart, no collision |
| `env-toyorc-vine-wall-b` | 16.6 x 1.6 x 15.6 | none (the piece behind it blocks) | Curtain of hanging vines from a rope with bone hooks, strands of different length with dark seed pods, two of them reaching the ground; no collision |
| `env-toyorc-trophy-tree` | 24.2 x 8 x 24.6 | 4 boxes | Bare tree with wide crooked arms used by the clan as a trophy gallows: horned skull and round shield on the trunk, skulls on ropes, two ragged red banners, spears rammed in at the foot |
| `env-toyorc-pod-plant-a` | 6.7 x 6.6 x 9.4 | 1 box | Plant with three upright pods on bent stems: dark split shell plates, behind the slits an ember body in deep red and orange; hooked red leaves |
| `env-toyorc-pod-plant-b` | 7.5 x 7.3 x 3.9 | 1 box | Low clump of five fat pods close to the ground, one burst open with an ember core, between broad hooked leaves |
| `env-toyorc-mushroom-farm-a` | 12.5 x 6.4 x 8.6 | 5 boxes | Orc mushroom rack: rotten logs leaning on a timber frame with rope bindings, rows of ember and ash mushrooms growing on them, basket with the harvest |
| `env-toyorc-mushroom-farm-b` | 12.2 x 9.1 x 7.2 | 5 boxes | Stepped mushroom bed in plank frames filled with ash soil, rows of small caps, corner stakes with a skull and a bone hoe |

## Old models

| Old id | New id | Note |
| --- | --- | --- |
| `env-veg-bldg-ash-creeper-wall` | `env-toyorc-vine-wall-a` | drop-in; 4 narrower: one 16 stud cell; no collider, hangs on the piece behind it; variant vine-wall-b |
| `env-veg-charred-roots` | `env-toyorc-root-arch` | needs re-layout; a 17 high arch as a landmark instead of a flat root patch: not for scattering, place single ones by hand |
| `env-veg-fire-cap-a` | `env-toyorc-fungus-ember-a` | drop-in; 1 higher |
| `env-veg-fire-cap-b` | `env-toyorc-fungus-ember-b` | drop-in |

The full tables are in [TOY-ORC-LANDSCAPE.md](TOY-ORC-LANDSCAPE.md) and [TOY-VEGETATION-REPLACEMENTS.md](TOY-VEGETATION-REPLACEMENTS.md). Old files, uploads and scatter rules in the game code are untouched.

## Review record

Reviewed by a Claude worker on 2026-12-29 on Blender renders: front, side, rear and three-quarter of every id, the hedge run, the closed hedge ring and one composed yard.
Corrected after the review: hedges that looked like stacked crates (thin core, braided briars), a rocket-shaped corner post, a shield lying flat on the trophy tree, glow specks beside the harvest basket, pods with see-through slits, a burst pod that looked like an umbrella.

Known limits:

- The sheets show no mushrooms, pods or thorn hedges; the design crops named in the catalogue give only material and style.
- Hedge pieces are heavy for repeated use (3400 to 4400 triangles in three meshes); there are no LODs. The core between the briars is a plain dark filling.
- `root-arch` replaces the flat root patch only in look and theme: it must not be scattered in its place.
- The rear sides of the vines are plain, they are meant to be covered by the piece behind them.
