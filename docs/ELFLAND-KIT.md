# Elf realm landscape kit (`env-elfland-*`)

Status 2026-12-28: **Uploaded and test-placed 2026-12-29 (see "Studio pack and test city"); nothing is swapped or published.** 55 uploaded modules (the frozen list `UPLOADED`): the 43 of batch 1 plus 12 of batch 2 (gate-arch, hollow-door, moon-ruin-arch, moon-shrine, spirit-totem, fairy-ring, statue-warden, garden-bed, bridge-portal, stair-landing-end, hanger, mound). The renders were reviewed by the implementing agent; owner review is pending. Added 2026-12-29: 10 [scene modules](#scene-modules), uploaded as a second pack (95194269317258) and checked in a local Studio test place; not in a game map.

Chunky blocky toy look (flat bright vertex colours, no texture), the elf counterpart of the human toy nature kit. Elves live only in giant trees: this kit has the trees, the platforms, walkways, stairs, roots, water and glow plants of an elf settlement, and since the scene modules also a ground path, a wooden bridge, a rail fence, a shrine stone, two blossom trees and a waterfall rim. It has no houses, walls, furniture or other normal trees (other teams). Mood: lively sunlit giant-tree forest; no film or book assets or names.

## Files

- `tools/gen/elfland_geo.py` primitives and writers (adapted from `toy_nature.py` of `origin/claude/toy-nature-kit` ba51198c; replace with `toy_common` once merged), `tools/gen/elfland_kit.py` builders, constants and the `ASSETS` table, `tools/gen/elfland_walkcheck.py` (walking surfaces), `tools/gen/elfland_facecheck.py` (flipped and overlapping faces), `tools/gen/elfland_scene.py` (sample settlement), `tools/gen/elfland_glade.py` with `elfland_layout_shrine.json` (composed scene modules), `tools/gen/elfland_render.py` and `elfland_preview.py` (coloured previews), `tools/gen/elfland_layout.json` (the sample layout as data), `tools/gen/elfland_city.py` with `elfland_city_baum1.json` and `elfland_city_baum2.json` (two tree cities, see [Tree cities](#tree-cities)), `tests/elfland.test.mjs`.
- Per id: `assets/source/<id>.blend`, `assets/specs/<id>.json` (sockets, light sockets, walk paths, collision proxies), `assets/catalog/models/<id>.json`; ignored by Git: `assets/export/<id>.glb`, `assets/previews/<id>/`.
- Design picture crops: `assets/catalog/catalog-pictures.json` (`design` entries; the sheet itself stays private in `Documents\EldoriaBackup\robelior-design\kit-elf-silverwood.webp`).

```powershell
mise exec -- blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/elfland_kit.py -- [--only id,id] [--list]
mise run assets prepare <id>                      # GLB export, validation, plain four-view renders
mise exec -- blender --background --factory-startup --python tools/gen/elfland_walkcheck.py -- [--layout tools/gen/elfland_layout.json] [--self-test]
mise exec -- blender --background --factory-startup --python-exit-code 1 --python tools/gen/elfland_facecheck.py -- [--only id,id] [--self-test]
mise exec -- blender --background --factory-startup --python tools/gen/elfland_scene.py -- [--write-layout] [--render hero,ground,top,dusk] [--compare] [--mountains DIR] [--toy DIR]
py -I tools/gen/elfland_city.py                    # writes both tree cities (CI: python3 -I); same input, same bytes
mise exec -- blender --background --factory-startup --python tools/gen/elfland_scene.py -- --layout tools/gen/elfland_city_baum1.json --render top,plan,oblique,ground,canopy
mise exec -- blender --background --factory-startup --python tools/gen/elfland_preview.py -- [--parts] [--overview] [--contact] [--tree]
node --test tests/elfland.test.mjs
```

Order after a change: rebuild the kit, run both checks, `assets prepare` for the changed ids, previews, and last `mise exec -- node tools/scrub-blend-paths.mjs assets/source/env-elfland-*.blend` followed by `--check` (every rebuild writes the local folder into the .blend again).

Preview renders (coloured, with a vertex-colour material) go to `%USERPROFILE%\Documents\EldoriaBackup\toy-elf-preview\`, never into the repository.

## Conventions

1 Blender unit = 1 stud, z up, front = -Y. Every mesh object <= 4000 triangles (ground tiles <= 500) and <= 64 studs per axis. Mesh objects per id: `<id>` (body), optional `<id>_Neon` (glowing parts, material name ends with `_Neon`) and `<id>_Water` (material ends with `_Water`; set it transparent in Studio; no module uses it any more, see Water rule). Walking surfaces of platforms, stairs and bridges are at z = 0 of the module (pivot on the surface). Collision proxies (Box, Wedge, Hull) are in the spec only.

## Snap rules

Sockets (name, type, position, yawDeg) are computed from the generator constants. Two modules join when the types are mates and the world positions coincide (<= 0.5 stud): `trunk-top`/`trunk-bottom`, `trunk-deck`/`trunk-mount` (platforms, stairs, limbs, brackets on the 8 stud grid of the trunk), `ring-end`/`ring-start` (four ring quarters or four stair quarters make a ring or a 32 stud full turn), `walk-end` facing `walk-end` (ring edge, walkway, bridge, deck, stair), `support-tip`/`deck-support` (limb-a or bracket under a deck-32), `crown-mount`/`crown-base`, `rail-mount-8`/`-16`, `gate-mount`, `hang-mount`/`hang-seat`, `bed-end` facing `bed-end`. A deck-32 has a `housePad` socket (24 x 24 studs, floor on the gold outline) for another team's house. Giant tree: root base 24 + trunks of 32 + fork 24 + crown 35: 4 trunks give 176 studs to the crown seat and about 211 studs in total, trunk about 28 studs across. Step rise 1 stud, 8 risers per module, walking width >= 10, slope <= 27 degrees at the walking line.

## Modules

Triangles per mesh object (body+Neon+Water), size of the whole asset in studs.

| Id | Triangles | Size x, y, z | Sockets | What |
| --- | --- | --- | ---: | --- |
| `env-elfland-banner-leaf` | 166 | 8.3 x 2.8 x 18.7 | 0 | Green banner with a gold leaf emblem on a wooden pole with a gold finial, 18.7 studs high. |
| `env-elfland-bridge-arched-32` | 964 | 13.5 x 34.3 x 12.3 | 2 | Arched elven bridge 32 studs long, ivory deck with gold inlay, parapets with gold rail and leaf ornament, finial posts. |
| `env-elfland-bridge-portal` | 906+36 | 18.8 x 8.0 x 26.8 | 2 | Bridge head portal: 8 stud deck piece with a pointed ivory and gold arch on two pillars over it, two lanterns and a lit leaf; joins ring edges, walkways and bridges. |
| `env-elfland-bridge-rope-32` | 912 | 11.3 x 34.0 x 9.5 | 2 | Sagging wood-and-rope bridge 32 studs long with leaf bunches on the rails. |
| `env-elfland-fairy-ring` | 256+380 | 18.5 x 18.5 x 5.5 | 0 | Fairy ring on a moss disc, 19 studs across: eight standing stones with glowing caps, eight glowing mushrooms between them and a big teal mushroom in the middle. |
| `env-elfland-fern-giant` | 2080 | 22.4 x 17.8 x 3.5 | 0 | Giant fern: ten arching fronds with chunky leaflets, about 20 studs across. |
| `env-elfland-garden-bed` | 468 | 17.2 x 9.2 x 3.0 | 2 | Raised garden bed frame 16 x 8 studs: wooden boards, ivory capping rail with gold studs, corner posts with gold caps and an empty soil bed (no plants); beds chain end to end. |
| `env-elfland-gate-arch` | 774+24 | 25.6 x 6.1 x 28.2 | 0 | Ivory and gold pointed gate arch on two pillars, 24 studs wide and 28.2 high, free passage 15 studs wide and 10 high, two lanterns; replaces ENV-209. |
| `env-elfland-ground-leaf-litter` | 226 | 8.0 x 8.0 x 0.5 | 0 | Leaf litter ground tile: 8 x 8 studs, 0.5 thick, brown earth with scattered gold, ochre and green leaves. |
| `env-elfland-ground-moss` | 158 | 8.0 x 8.0 x 0.5 | 0 | Moss ground tile: 8 x 8 studs, 0.5 thick, patchwork of mossy greens, seamless on the 8-stud grid. |
| `env-elfland-ground-paving-ivory` | 120 | 8.0 x 8.0 x 0.5 | 0 | Ivory paving tile: 8 x 8 studs, four slabs with a gold border line and a gold leaf in the middle, seamless on the 8-stud grid. |
| `env-elfland-ground-roots` | 258 | 8.0 x 8.0 x 0.6 | 0 | Root ground tile: 8 x 8 studs, dark earth with low roots crossing the tile, seamless on the 8-stud grid (0.1 relief above the 0.5 slab). |
| `env-elfland-hanger` | 180 | 23.2 x 6.4 x 11.0 | 4 | Hanging support: a gooseneck arm of bark that reaches 29 studs from the trunk axis (15 studs visible), with a knee brace, an ivory plate and three gold hooks that hold hanging lanterns. |
| `env-elfland-hollow-door` | 200+12 | 3.8 x 12.8 x 12.7 | 1 | Trunk door piece: pointed wooden frame with a dark hollow panel, gold studs and a lit leaf window, 6 studs wide and 12 high, to mount on a giant tree trunk at deck height. |
| `env-elfland-lantern-hanging` | 132+12 | 2.4 x 2.4 x 8.3 | 1 | Hanging gold lantern on a chain, glowing glass, about 8 studs long. |
| `env-elfland-lantern-post` | 158+12 | 3.2 x 3.2 x 13.5 | 0 | Ivory lantern post with gold collar and a warm glowing lantern, 14 studs high. |
| `env-elfland-moon-pool` | 916+48 | 23.2 x 23.2 x 8.2 | 0 | Octagonal moon pool, 24 studs across, ivory rim with gold inlay, four moonstone lamps and an empty basin (rim and floor only); the water is real animated water built in Studio from the spec field `water`. |
| `env-elfland-moon-ruin-arch` | 288+96 | 19.0 x 12.4 x 17.7 | 0 | Ruined ivory arch with one broken pillar, fallen blocks, moss and a glowing crescent moon on a pedestal. |
| `env-elfland-moon-shrine` | 360+44 | 17.7 x 17.7 x 11.6 | 0 | Round three-tier moon shrine, 18 studs across, ivory with gold ring, four posts with moonstones and a glowing moon crystal on a pedestal. |
| `env-elfland-mound` | 138+40 | 27.4 x 26.6 x 7.6 | 0 | Low grassy mound, 27 studs across and 2.8 high, slopes about 20 degrees with a flat top, rocks at the foot, a small standing stone and two glowing mushrooms. |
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
| `env-elfland-spirit-totem` | 330+72 | 12.1 x 6.8 x 25.8 | 0 | Carved wooden spirit totem on a stone plinth, 26 studs high: owl-like lower body with wings, leaf-eyed middle, antlered head with glowing teal eyes and a gold leaf crest. |
| `env-elfland-spring-spout` | 380+12 | 11.8 x 24.3 x 11.2 | 0 | Ivory and gold spring: pedestal with a leaf spout and an empty octagonal basin (rim and floor only); the water and the fall are real animated water built in Studio from the spec field `water`. |
| `env-elfland-stair-landing-end` | 528+24 | 12.4 x 6.9 x 14.2 | 1 | Stair landing that ends a stair run: 10 x 6 stud deck on a stone plinth with side curbs and railings, the far end is closed, lanterns on the far posts. |
| `env-elfland-stair-spiral-quarter` | 776 | 26.3 x 26.3 x 14.6 | 3 | Quarter turn of a spiral stair around the trunk: 8 risers of 1 stud, 12 wide, outer railing; four make one full turn (32 studs). |
| `env-elfland-stair-straight` | 504 | 12.4 x 16.5 x 13.8 | 2 | Straight stair, 10 wide, 8 risers of 1 stud (rises 8 over 16 studs), ivory risers, wooden treads, gold nosing and railings. |
| `env-elfland-statue-warden` | 378+24 | 10.4 x 8.1 x 25.4 | 0 | Ivory stone statue of an elf warden (original figure) with spear, leaf shield and a leaf crest helm on a stone plinth, 25 studs high; mossy cloak and teal eyes. |
| `env-elfland-tree-crown-blossom` | 1740 | 62.5 x 63.2 x 35.8 | 1 | Giant pale pink blossom crown with pink and lilac leaf blocks and small white petal cubes. |
| `env-elfland-tree-crown-gold` | 1452 | 61.3 x 61.8 x 35.5 | 1 | Giant golden-green crown, same shape as the green one with warm yellow-green leaf blocks. |
| `env-elfland-tree-crown-green` | 1452 | 61.8 x 63.2 x 35.5 | 1 | Giant green crown: stepped layers of leaf blocks with lighter top leaves, gap-filling cubes and a few hanging tufts, about 62 studs wide and 34 high. |
| `env-elfland-tree-crown-lobe-blossom` | 960 | 39.4 x 38.7 x 22.3 | 1 | Smaller pink blossom lobe (about 38 studs). |
| `env-elfland-tree-crown-lobe-gold` | 864 | 37.7 x 38.2 x 22.1 | 1 | Smaller golden-green leaf lobe (about 38 studs). |
| `env-elfland-tree-crown-lobe-green` | 864 | 37.4 x 40.0 x 22.6 | 1 | Smaller green leaf lobe (about 38 studs) for limb tips and for widening a canopy. |
| `env-elfland-tree-fork-top` | 1024 | 33.7 x 33.3 x 24.7 | 2 | Giant tree fork: the trunk splits into three grooved limbs with cut branch stubs, buttress ribs and moss, and a flat crown seat, 24 studs high. |
| `env-elfland-tree-limb-a` | 386 | 41.5 x 16.7 x 13.3 | 2 | Heavy horizontal limb, about 46 studs, grooved two-tone bark with knots, moss and a hanging vine, whose tip carries a deck-32 support point. |
| `env-elfland-tree-limb-b` | 376 | 42.3 x 27.0 x 28.3 | 2 | Rising limb, 34 studs, grooved bark with knots and moss, two cut-end twigs and a stub; its tip takes a crown lobe. |
| `env-elfland-tree-root-base` | 1322+24 | 59.4 x 55.5 x 24.6 | 1 | Giant tree root base: flared trunk foot with grooved two-tone bark, knots, buttress ribs, moss, 11 twisting roots with rootlets, a pointed door recess with lanterns and two steps, about 24 studs high and 60 wide. |
| `env-elfland-tree-trunk-a` | 836 | 29.9 x 30.4 x 32.0 | 6 | Giant tree trunk segment A: 32 studs of twisted bark with inward grooves, light and dark bark faces, knots, plates, moss patches and hanging vines, 28 studs across; stacks on the 8 stud grid. |
| `env-elfland-tree-trunk-b` | 836 | 29.8 x 30.4 x 32.0 | 6 | Giant tree trunk segment B: 32 studs with the same grooved bark, knots, moss and vines, twists the other way than A so stacked trunks look grown rather than extruded. |
| `env-elfland-vine-hanging` | 432 | 5.9 x 4.9 x 24.8 | 0 | Hanging vine, 24 studs long, with leaf plates and a few pink buds. |
| `env-elfland-walkway-straight-16` | 840 | 12.9 x 17.1 x 7.0 | 2 | Straight 16 stud wooden walkway, 10 wide, with ivory side beams, gold trim and railings on both sides. |

Batch 2 sockets: `hollow-door` and `hanger` mount on a trunk `trunk-deck` socket (type `trunk-mount`, as limbs do); `bridge-portal` and `stair-landing-end` use `walk-end`; `garden-bed` has two `bed-end` sockets (new type, mates itself, beds chain 16 studs apart); `hanger` has three `hang-seat` sockets (new type) that mate with the existing `hang-mount` of `lantern-hanging` (axis z). `stair-landing-end` has no `stair` key (it is a flat landing). `mound` is category `rock`, walkable (ramp path, slope about 20 degrees) and needs `grounded` in a layout. `hollow-door` reaches only x = 15.4 from the trunk axis so it fits inside the inner walking line (r = 16) of a ring platform; its recess is decoration, not a passage.

Sample layout additions (batch 2): a bridge-portal at the free ring edge of tree A, a landing - straight stair - landing run at (60..82, -30), a hanger on tree A with three hanging lanterns, a hollow-door on the ring of tree D, a gate-arch on the path, two garden beds chained, a mound, and spirit-totem, moon-shrine, moon-ruin-arch, fairy-ring and statue-warden as free standing pieces.

## Giant tree detail pass (2026-12-28)

Trunks, fork, limbs, root base and crowns got blocky bark and leaf detail without moving any id, socket, joint or walk path. The limits below were measured on the geometry before the pass (max over vertices of `part.faces`), are written into each spec as `envelope` (limits, measured values) and hard-fail in `elfland_kit.py main()`; `tests/elfland.test.mjs` asserts them.

| Module | Detail | Envelope limit |
| --- | --- | --- |
| trunk-a, trunk-b | calm brown bark: inward grooves on the same sides of every ring (continuous vertical ridges, one tone per ridge column), knots, plates, moss patches, hanging vines; no taper | vertex radius <= 15.7 at every z (measured max 15.59 before), end rings at z = 0 and 32 identical to the canonical ring, z 0..32 |
| fork-top | grooved arms and ring, buttress ribs, cut branch stubs, moss | vertex radius <= 17.6, z <= 24.7 (as before), bottom ring canonical |
| limb-a | grooved two-tone limb, knots, moss on the sides, hanging vine below | nothing above z = 6.9 (today measured 6.896; LIMB_TIP_Z is 6.5) |
| limb-b | grooved limbs, cut-end twigs, knots, moss, one stub | z <= 21.7, |y| <= 13.5, x <= 45.6 |
| root-base | grooved foot, two-tone bark, knots, buttress ribs, moss on roots, rootlets | stair quadrant 0..90 degrees: radius <= 16.5; door sector 240..300 degrees: radius <= 26.1; roots at 90..180 degrees stay at z <= 8.2 where r > 16 (below the stair treads from z = 9) |
| crowns, lobes | lighter top leaves, gap-filling cubes, a few hanging tufts (budget aware) | width <= 64, underside not lower than before (green -1.557, gold -1.531, blossom -1.558, lobes -0.985, -0.98, -0.965), top at most 0.8 above the old top |

Bark rule (polish 2): the bark of trunks, fork, limbs and root base must read as continuous vertical ridges in a calm brown, never as a diamond chequerboard. Groove side indices are the same on every ring (`groove_rings` with a constant shift; one groove set in `grooved_sweep`), ridge faces take one tone per column, no random pale patches; knots and a few moss patches stay. `grooved_sweep` still draws its random numbers by the OLD alternating groove mask, so plates, moss and vines keep their positions. In the root base only sides 10, 14 and 22 are grooved, outside the door sector and the stair quadrant.

Triangle budgets are unchanged (trunks 836/900, fork 1024/1200, limbs 386 and 376, root 1322+24, crowns 1452/1500, blossom 1740/1800, lobes 864/900 and 960/1000). Weak points: bark grooves are shallow (<= 1.5 studs) and read mainly through colour; the crowns are still cube piles; owner review of the look against the design sheet is pending.

## Scene modules

Added 2026-12-29 for a path-bridge-shrine scene (look reference: private atmosphere mockups, nothing traced or committed; shapes follow the Part builders of a look-dev scene). **Uploaded 2026-12-29 as the scene pack 95194269317258** (moderation Approved; `elfland_pack.py --pack scene`; ids in [roblox-elfland-asset-ids.md](../assets/catalog/roblox-elfland-asset-ids.md)). Checked in a local throwaway place: 12 meshes, offsets and 180 degree yaw, a composed scene, and a walk in Play without jumping over the bridge (deck about 3.7 studs above its ends), across the plaza and along the path bend. Not placed in a game map, not published; water, falls and phones not checked. Owner review is pending.

| Id | Triangles | Size x, y, z | Sockets | What |
| --- | --- | --- | ---: | --- |
| `env-elfland-bridge-wood-arched-32` | 1224 | 13.3 x 32.1 x 11.2 | 2 | Arched bridge of brown timber, 32 studs long and 10 wide: plank deck, two thick curved parapet humps on each side with gold-capped knots, arch beams below. |
| `env-elfland-fence-rail-8` | 72 | 8.0 x 1.8 x 5.1 | 2 | Wooden rail fence segment, 8 studs long: two rails between a half post at each end, gold caps; two neighbours make one whole post. |
| `env-elfland-lantern-post-wood` | 216+12 | 6.4 x 3.5 x 14.1 | 0 | Wooden post on a pale stone foot with a braced arm and a hanging warm lantern, 14 studs high. |
| `env-elfland-path-curve-90` | 312 | 22.0 x 22.0 x 0.6 | 2 | Flagstone path bend of 90 degrees, 12 wide, centre line radius 16. |
| `env-elfland-path-plaza-24` | 488 | 24.0 x 24.0 x 0.6 | 4 | Square flagstone plaza, 24 x 24, with an ivory diamond and a gold leaf sprig in the middle; path ends on all four sides. |
| `env-elfland-path-straight-16` | 192 | 12.5 x 16.0 x 0.6 | 2 | Straight flagstone path, 16 long and 12 wide: irregular pale grey slabs on a dark joint bed. |
| `env-elfland-shrine-stone` | 612+36 | 13.6 x 5.4 x 13.3 | 0 | Wayside shrine stone, 13 studs high: pale pointed slab with a gold outline, a gold three-leaf emblem over a faceted blue gem, two side pillars with teal banners on a low step. |
| `env-elfland-tree-blossom-a` | 3964 | 22.4 x 17.6 x 22.2 | 0 | Broad pink blossom tree, about 22 studs high: leaning gnarled trunk, four branches and clouds of five-petal flowers. |
| `env-elfland-tree-blossom-b` | 2942 | 14.7 x 10.1 x 18.2 | 0 | Smaller lilac-pink blossom tree, about 18 studs high: two twisting stems under a tall flower crown. |
| `env-elfland-waterfall-rim` | 588 | 28.4 x 21.3 x 14.7 | 0 | Stepped grey rock frame for a two-step waterfall with mossy flanks and a low pool kerb; rim only, no water. |

- **Joining**: path pieces, plaza and wooden bridge use `walk-end` sockets, walking surface z = 0; under a path piece, cut the ground out or lift the piece about 0.08 studs (ground coplanar with z = 0 hides the path). `fence-rail-8` has two `fence-end` sockets (new type, mates itself); its half posts make one whole post between neighbours, a run ends at a `lantern-post-wood`.
- **Composed test**: `tools/gen/elfland_layout_shrine.json` (walk check with `--layout`), rendered by `tools/gen/elfland_glade.py` to `modules-*.png` in the preview folder. Grass, gorge, water and falls in those pictures are render stand-ins.
- **Water**: `waterfall-rim` is rim only; lips, feet and pool are in the spec field `water`.
- **Reuse check** (model catalogue, 2026-12-29): `env-elfland-bridge-arched-32` (ivory, not brown timber), `env-elfland-lantern-post` (ivory, lantern on top, not hanging), `env-toy-elf-blossom-tree-a` and `env-toy-elf-lumen-blossom-tree-a` (block crowns on straight trunks, no flowers), `env-toy-paving-flagstone` (8 x 8 tile, no sockets, no bend; it can still fill large areas), `ENV-608`/`ENV-625` (have their own water meshes) and the Greenvale and crown fences (picket fences and walls of other realms) did not fit. The shrine stone is a different piece from `env-elfland-moon-shrine`.
- **Weak points**: parapet and rock collision is coarse boxes; the fence has no corner or slope piece; the path has one bend and no junction smaller than the plaza; blossom flowers are flat plates and use most of the triangle budget of the trees; the rim needs a slope or cliff behind it.

## Old models and their replacements

The modules are uploaded (2026-12-29) but nothing is swapped in Studio; this table only says which new module could replace an old id once the owner approves. Old models are not deleted. The mapping is by what the old model is, one row per old id, and not checked piece by piece against Studio.

| Old id | Replacement | Reason / owner |
| --- | --- | --- |
| `ENV-201` | `env-elfland-tree-trunk-a`, `env-elfland-tree-trunk-b` | giant trunk segment; landscape kit |
| `ENV-202` | none | house on a platform; buildings session (houses/furniture); the platform under it is `platform-deck-32` |
| `ENV-203` | `env-elfland-bridge-rope-32` | rope bridge; landscape kit |
| `ENV-204` | `env-elfland-stair-spiral-quarter` | spiral stair around the trunk; landscape kit |
| `ENV-205` | `env-elfland-moon-ruin-arch` | moon arch (nearest: `moon-shrine`); landscape kit |
| `ENV-206` | `env-elfland-mushroom-glow-a`, `env-elfland-mushroom-glow-b` | glowing mushrooms; landscape kit |
| `ENV-207` | `env-elfland-lantern-hanging` | hanging lantern (`hanger` holds it); landscape kit |
| `ENV-208` | `env-elfland-ground-moss`, `env-elfland-ground-leaf-litter`, `env-elfland-ground-roots`, `env-elfland-ground-paving-ivory` | floor tile; landscape kit |
| `ENV-209` | `env-elfland-gate-arch` | same job, pointed arch; landscape kit |
| `ENV-210` | `env-elfland-tree-root-base`, `env-elfland-tree-trunk-a`, `env-elfland-tree-trunk-b`, `env-elfland-tree-fork-top`, `env-elfland-tree-crown-green` | hero tree is an assembled giant tree; landscape kit |
| `env-elfkit-bracket` | `env-elfland-platform-bracket` | closest role; landscape kit, size and look differ |
| `env-elfkit-bracket-low` | `env-elfland-platform-bracket` | closest role; landscape kit, size and look differ |
| `env-elfkit-bracket-slim` | `env-elfland-platform-bracket` | closest role; landscape kit, size and look differ |
| `env-elfkit-bridge-half` | `env-elfland-bridge-arched-32` | closest role; landscape kit, size and look differ |
| `env-elfkit-bridge-portal` | `env-elfland-bridge-portal` | closest role; landscape kit, size and look differ |
| `env-elfkit-canopy-gold-a` | `env-elfland-tree-crown-gold` | closest role; landscape kit, size and look differ |
| `env-elfkit-canopy-silver-a` | `env-elfland-tree-crown-green` | closest role; landscape kit, size and look differ |
| `env-elfkit-canopy-silver-b` | `env-elfland-tree-crown-blossom` | closest role; landscape kit, size and look differ |
| `env-elfkit-hanger` | `env-elfland-hanger` | closest role; landscape kit, size and look differ |
| `env-elfkit-house-gable` | none | house; buildings session (houses/furniture) |
| `env-elfkit-house-spire` | none | house; buildings session (houses/furniture) |
| `env-elfkit-lantern-hanging` | `env-elfland-lantern-hanging` | closest role; landscape kit, size and look differ |
| `env-elfkit-lantern-post` | `env-elfland-lantern-post` | closest role; landscape kit, size and look differ |
| `env-elfkit-mound-l` | `env-elfland-mound` | closest role; landscape kit, size and look differ |
| `env-elfkit-mound-s` | `env-elfland-mound` | closest role; landscape kit, size and look differ |
| `env-elfkit-platform-inner-l` | `env-elfland-platform-ring-quarter` | closest role; landscape kit, size and look differ |
| `env-elfkit-platform-inner-s` | `env-elfland-platform-ring-quarter` | closest role; landscape kit, size and look differ |
| `env-elfkit-platform-l` | `env-elfland-platform-deck-32` | closest role; landscape kit, size and look differ |
| `env-elfkit-platform-s` | `env-elfland-platform-deck-16` | closest role; landscape kit, size and look differ |
| `env-elfkit-platform-slim` | `env-elfland-walkway-straight-16` | closest role; landscape kit, size and look differ |
| `env-elfkit-railing-l` | `env-elfland-platform-railing-16` | closest role; landscape kit, size and look differ |
| `env-elfkit-railing-s` | `env-elfland-platform-railing-8` | closest role; landscape kit, size and look differ |
| `env-elfkit-railing-slim` | `env-elfland-platform-railing-8` | closest role; landscape kit, size and look differ |
| `env-elfkit-root-door-l` | `env-elfland-hollow-door` | closest role; landscape kit, size and look differ |
| `env-elfkit-root-door-s` | `env-elfland-hollow-door` | closest role; landscape kit, size and look differ |
| `env-elfkit-slimtree` | none | living slim tree; vegetation session (living plants) |
| `env-elfkit-slimtree-foot` | none | living slim tree; vegetation session (living plants) |
| `env-elfkit-stair-end-l` | `env-elfland-stair-landing-end` | closest role; landscape kit, size and look differ |
| `env-elfkit-stair-end-s` | `env-elfland-stair-landing-end` | closest role; landscape kit, size and look differ |
| `env-elfkit-stair-l` | `env-elfland-stair-straight` | closest role; landscape kit, size and look differ |
| `env-elfkit-stair-s` | `env-elfland-stair-straight` | closest role; landscape kit, size and look differ |
| `env-elfkit-trunk-l` | `env-elfland-tree-trunk-a` | closest role; landscape kit, size and look differ |
| `env-elfkit-trunk-s` | `env-elfland-tree-trunk-b` | closest role; landscape kit, size and look differ |
| `env-elfkit-vine` | `env-elfland-vine-hanging` | closest role; landscape kit, size and look differ |
| `env-sharedkit-lamp-base` | `env-elfland-lantern-post` | lamp base; landscape kit (the post includes its base) |
| `env-sharedkit-railing-post` | none | single post part, not a module; buildings session |
| `env-sharedkit-stair-step` | `env-elfland-stair-straight` | single step; landscape kit (8 risers per module) |
| `env-surprise-elf-canopy-platform` | `env-elfland-platform-deck-16` | same piece; landscape kit |
| `env-surprise-elf-carved-chest` | none | furniture; buildings session (houses/furniture) |
| `env-surprise-elf-crystal-vault-door` | none | crystal vault door; mountains session (caves/crystals) |
| `env-surprise-elf-fairy-ring` | `env-elfland-fairy-ring` | same piece; landscape kit |
| `env-surprise-elf-glow-cave-mouth` | none | cave mouth; mountains session (caves/crystals) |
| `env-surprise-elf-hollow-tree-door` | `env-elfland-hollow-door` | same piece; landscape kit |
| `env-surprise-elf-leaf-shelf` | none | furniture; buildings session (houses/furniture) |
| `env-surprise-elf-moon-shrine` | `env-elfland-moon-shrine` | same piece; landscape kit |
| `env-surprise-elf-root-portal` | none | portal in a cliff; mountains session (caves/crystals) |
| `env-surprise-elf-root-table` | none | furniture; buildings session (houses/furniture) |
| `env-surprise-elf-rope-bridge` | `env-elfland-bridge-rope-32` | same piece; landscape kit |
| `env-surprise-elf-ruined-moon-arch` | `env-elfland-moon-ruin-arch` | same piece; landscape kit |
| `env-surprise-elf-spirit-totem` | `env-elfland-spirit-totem` | same piece; landscape kit |
| `env-surprise-elf-talan-bed` | none | furniture (bed); buildings session (houses/furniture) |
| `placeholder-elf-garden` | `env-elfland-garden-bed` | frame only, no plants (plants: vegetation session); landscape kit |
| `placeholder-elf-moon-pool` | `env-elfland-moon-pool` | landscape kit |
| `placeholder-elf-statue` | `env-elfland-statue-warden` | landscape kit |
| `placeholder-elf-herb-store` | none | house; buildings session (houses/furniture) |
| `placeholder-elf-star-library` | none | house; buildings session (houses/furniture) |
| `placeholder-elf-watch-talan` | none | house; buildings session (houses/furniture) |

## Sample scene

`tools/gen/elfland_layout.json` places four giant-tree settlement trees: a ground stair up to a ring at 32.5, an arched bridge to a second tree with a stair to a ring at 64.5, an arched bridge to a third tree, and a rope bridge to a fourth. Three trees carry a walkway and a deck-32 on two limb supports with a scene-only placeholder hut (not part of the kit). Around them: a path of ivory tiles with spring, moon pool, root arch, rune stone, lanterns, banners, glow plants, moss/litter/root ground tiles and a forest of far giant trees.

The scene also uses pieces of two kits that are not in this repository state. They are marked `external` in the layout, and the scene script takes their export folders from `--mountains` / `--toy` or the environment variables `ELFLAND_MOUNTAINS` / `ELFLAND_TOY`:

| Kit | Where | Files | Missing without it |
| --- | --- | --- | --- |
| Mountains kit | local branch only, not merged | `ENV-602-cliff_wall.glb`, `ENV-608-waterfall.glb` | cliff wall and waterfall behind the settlement |
| Toy nature kit | branch `claude/toy-nature-kit`, not merged | `env-toy-oak-a.glb`, `env-toy-spruce-a.glb` | the normal trees between the giant trees; only the far giant trees remain |

Without a folder or file the script prints a warning and skips those pieces; all `env-elfland-*` modules, the walk check and the tests work without them.

## Tree cities

Status 2026-12-28: **two layouts as data plus Blender previews.** City `baum2` was placed once on a test stage on 2026-12-29 and one stair walked (see below); `baum1` is not placed; neither is placed on real terrain or published. They use only the 55 existing modules; elves have no ground houses here. `tools/gen/elfland_city.py` (plain Python, deterministic) writes them for the zones `z_elf_baum1` and `z_elf_baum2` of the [master plan](maps/masterplan/README.md); position, size and reserve are read from `overlay.json`.

| | `elfland_city_baum1.json` | `elfland_city_baum2.json` |
| --- | --- | --- |
| Shape | eight giant trees in a ring around a heart tree | chain of seven giant trees in two rows over a glade with four moon pools (rim only, no water plate) |
| Platform levels (layout z) | 48.5 low, 80.5 main, 112.5 top | 48.5 main, 80.5 top |
| Items / joints | 1207 / 692 | 881 / 457 |
| House pads with hut placeholder | 10 | 7 |
| Ground stairs | 3 (`sw`, `se` to the low level, `ne` to the main level) | 3 (`a1`, `a4`, `b1` to the main level) |
| Districts (tree levels + junction decks) | 15 + 14 | 9 + 7 |
| Forest placeholders | 426 | 483 |
| Markers: loot / enemy groups / entries | 25 / 17 (52 enemies) / 3 | 21 / 16 (44 enemies) / 3 |
| Flattest window: turn, shift, planned height spread over the core | 0 degrees, (-48, -48), 39 studs | 90 degrees, (48, -8), 14 studs |

**Heights are planned.** The compact map is not built in Studio. The generator samples its height map (`load_heights` in `tools/design/masterplan.py`), puts the core on the window with the smallest height spread that keeps every crown inside the zone, and sets every tree base on an 8 stud step. `pads` are the grading requests for the next terrain build: position, radius, wanted height `z`, planned height, delta at the centre and the largest cut and fill inside the pad. Tree deltas are at most 4 studs at the centre, but slopes under the 34 to 40 stud pads need up to 10.8 studs of cut and 10.3 of fill in city 1 and 11.6 / 7.6 in city 2. When the terrain plan changes, run the generator again.

**Coordinates.** Layout: studs, x east, y north, z up, origin = zone centre. Map: x east, y up, z south. `transform` records the origin and the axes: map = (origin.x + x, origin.y + z, origin.z - y), yaw keeps its value (counter clockwise seen from above). It is a proper rotation (determinant 1) and no piece is mirrored or scaled.

**File keys.** `items` and `joints` as in the sample layout, kit modules only. Everything that belongs to other work is separate: `huts` (on `housePad` sockets), `forest` (the vegetation kit replaces it), `markers` (`loot`, `enemies`, `entries`), `paths` (lanes kept free of forest). Markers are proposals; no game code reads them yet. `districts` lists the platform districts for the tests, `terrain` the planned height grid, `playerViews` the preview cameras. The JSON is generated; change the generator instead.

**Checks** (`tests/elfland.test.mjs`): joints meet and mate, nothing floats, every ground item stands on its pad or on the planned ground, all pieces inside the zone, only existing ids, transform, byte-identical regeneration. A graph test over walking joints only (no trunk mounts, limbs, rails) proves two item-disjoint routes from the ground to the top level, and for every district at least two exits and two item-disjoint routes to the ground. House decks and closed balconies count as part of the district of their tree: they are dead ends by design. `elfland_walkcheck.py --layout` reports 0 failures for both files.

Previews: `elfland_scene.py --layout FILE --render top,plan,oblique,ground,canopy` writes `city-<name>-<view>.png` to the preview folder (`plan` hides the crowns). The stepped ground, forest, huts and pool water in the pictures are stand-ins.

Weak points: ring platforms open only every 90 degrees, so both cities follow a rectangular grid in plan; junction decks (`deck-16`) between trees hang without a support module; the lanes from the entries to the stairs follow the planned slope and are not checked for steepness; the walk check does not cover the ground between the trees; three trees of city 1 (heart, east, west) are about 242 studs tall, above the 150 to 220 of a normal giant tree, because they carry the top level; and there is no exit marker, the exits belong to the master plan.

## Studio pack and test city

Status 2026-12-29: uploaded as pack 106184607872081 and placed once on a test stage (Y 230, `ground="stage"`, `anchorY=230`) in the Vier Reiche draft v191, because the terrain there spans 87 to 210 studs; one spiral stair walked in Play. Not published. Ids: [roblox-elfland-asset-ids.md](../assets/catalog/roblox-elfland-asset-ids.md). `tools/gen/elfland_pack.py` joins the 55 exported GLBs into one pack without re-encoding them (all 73 meshes at the origin) and writes the numbers for `tools/studio/elfland_place.luau`: city `baum2`, plus one row with the 16 modules that city does not use. Everything goes to `builds/elfland-pack/` (ignored by Git); the format and the axes are described at the top of the script.

```powershell
py -I tools/gen/elfland_pack.py                # pack, manifest.json, data.txt, chunks/ (--data-only: without the GLBs)
py -I tools/gen/elfland_pack.py --pack scene   # the ten scene modules in one row, no city -> builds/elfland-scene-pack/
node --test tests/elfland-pack.test.mjs        # the pack test needs the GLBs, the Studio tool test needs lune; both skip without
```

Run the snippets `chunks/01` to `11-install` in Studio in that order (or `http.luau`, only where HttpEnabled is already on), then one step per call: `probe`, `prepare(assetId)`, `test`, `place`, `remove`. Calls and options are at the top of the Luau file. The city stands at layout z = 0 on the highest measured ground; every pad gets a solid round plinth down to its lowest ground.

- **Collision** comes from the proxies in the specs. Round hulls are cylinders; the walkable mound is four flat cylinders. Railings have no collision, so a player can walk off every platform and bridge. Ground tiles have none either: feet sink 0.5 stud into them.
- **Water**: the basins stay dry; terrain water is a separate step (see [Water rule](#water-rule)).
- **Access**: the plinths of `a1` and `b1` are 16 and 8 studs high in the draft and have no way up, so the stair of `a4` is the only access from the ground. Its plinth is level with the highest ground and can stand above lower ground around it: compare the pad lines of `probe`.
- `elfland_walkcheck.py` walks on the visible meshes and does not check these collision shapes.

## Look-dev scene "elf glade"

Status 2026-12-29: **look development only, not game evidence.** Built in a local, unpublished place to study mood (light, water, blossoms, stone path). The owner liked the first version ("keep building in this style"); the second version below has no owner review yet, and nothing is placed in a game map. `tools/studio/elf_glade.luau` rebuilds it in any empty place from uploaded models (this pack and `env-toy-*`): `build(origin)`, `remove()`, and separately `mood()` / `unmood()` for the global settings (Lighting, Atmosphere, Sky, effects, clouds, terrain colours, water look). Usage is at the top of the file.

- **First clearing**: flagstone path of Parts to a giant tree with a ring at 8, spiral stairs and decks up to 32, stream and pond of terrain water, arched bridge, three waterfalls (Beams with the `water_streaks` texture plus foam particles), 17 blossom trees, closed forest, two more giant trees. No ground houses.
- **Second clearing** behind the root arch: moon pool with terrain water, ring path, `moon-shrine`, two `statue-warden`, `spirit-totem`, `fairy-ring`, five `rune-stone`, a fourth waterfall with a pond, lilac blossom trees, glowing mushrooms and a treasure spot. The chest is made of Parts and is look only: it does not open and holds nothing.
- **Far mountains**: wedge pyramids roughly 850 to 1,100 studs away (main peaks 860 to 1,000), outside the terrain box, without collision.
- **In a real map**: `build` overwrites all terrain in a box of 440 x 120 x 500 studs and adds a neutral SpawnLocation. `remove` pastes the saved copy back, so terrain edits made in the box after `build` are lost; it also deletes the loaded templates. `build` stops before any change when a saved copy from another origin or with another box size exists.
- **Moon pool**: `env-elfland-moon-pool` is NOT used, because its floor is part of the mesh, 1.1 studs below the water line, so nobody could swim in it. The scene has its own rim of Parts (inner radius about 12) around a carved terrain basin, with two ramps; without a ramp a swimmer did not get over the rim.
- **Reuse notes**: loaded pack meshes need 180 degrees of yaw; terrain shows a full voxel half a voxel above its top, so solid heights are written 2 studs lower (water is not); a Beam without FaceCamera is wide along the Y axis of its attachments; `platform-*` and `stair-*` are tinted darker here to read as wood; blossom crowns are balls covered with tinted `elf-petal-litter-a` patches.
- **Checked** in one local Play test of this version, by script and without a jump: path, bridge, root arch, ring path, shrine, chest dais, back again and up the spiral to the 32 deck; into the pool and out over both ramps. 13,471 instances, 50 to 60 frames per second on the development PC. In Edit mode: `remove` restored the terrain cell count, and `build` refused a saved copy from another origin.
- **Open**: no performance budget, no test on phones, railings still have no collision, the decks of the other two trees were not walked, the plunge pond of the fourth waterfall was not swum.
- **Shrine station** (added 2026-12-29, look study only, no owner review): the path leaves the first clearing towards +Z, crosses a gorge of terrain water with three falls on an arched bridge of brown wood and ends at a shrine stone (gold leaf emblem, blue gem) with lantern posts, rail fences and blossom trees. All of it is Parts plus the toy meshes and crown helpers of the script; the ivory `bridge-arched-32` is not used here (wrong colour, no parapet collision). The bridge parapets are solid. Stone steps beside the shrine-side abutment lead out of the water. It has its own random sequence and terrain pass, runs after the glade and takes away the 260 old parts in its footprint. The terrain box grew to 440 x 120 x 500 studs (Z up to 240); a saved copy with another size is refused. `camera(nil, "shrine")` gives the viewpoint.
- **Shrine station checked** in the local look-dev place: 2,898 instances in the station (16,109 in all). Compared with a build of the previous script, inside the old box (Z up to 160) no part and no terrain column outside the station footprint differs (one column at -50, 66 may change its material only); the strip beyond Z 160 is new terrain and forest. `remove` gave back every terrain column of the enlarged box. In Play, by script and without a jump: from the first clearing over the bridge to the shrine, and out of the water over the steps from four starting points (the routes steer round the rocks in the gorge). Not checked: frame rate, phones, a swim by hand.

## Checks

- `elfland_walkcheck.py` casts rays on the walking surfaces of every module and, with `--layout`, of the assembled settlement: gaps, rise per step, ramp slope, deck flatness, headroom, walk-under clearance. All rays use one merged tree in world space. `--self-test` must reject a too high riser, a missing tread, low ceilings and a moved stair whose world matrix is ignored.
- `elfland_facecheck.py` looks at all ids: no back side of a face may be visible from outside, and no two faces that look the same way may overlap in one plane. Open sheets (none in the kit any more, `OPEN` is empty; the self-test registers a private sheet) and flat inlays (gold lines, leaf flecks) must be visible from their intended side instead. `--self-test` must reject a flipped face, a flipped sheet, a flipped inlay and a coplanar pair.

## Water rule

Owner rule: ponds and falls must be real, enterable, animated water; no solid water plates. `env-elfland-moon-pool` and `env-elfland-spring-spout` therefore have no `_Water` mesh and no stream mesh: rim and basin floor only. Their spec field `water` holds the basin volume (octagon: centre, circumradius, yaw, floor z, surface z, depth; z relative to the pivot) and, for the spout, the fall (start and end point, half widths); the sidecar only points to it. Collision is the floor (0.3 high) plus eight rim boxes, so the basin interior is open. `elfland_scene.py` draws a scene-only placeholder slab from the spec volume (not part of any module, not exported). Building the real water in Studio is not done; the `_Water` convention stays in `elfland_geo.py` for future modules.

The look-dev scene (above) solves it with its own rim and a deeper basin instead of this module. UNVERIFIED in Studio for the modules themselves: whether Terrain water fits (voxels are 4 studs, the pool is about 1.1 studs deep, the basin 1.2 studs and the spout rim 1.2 studs wide). It may need a water part, a deeper basin or a different approach.

## Pending and decisions

- Done 2026-12-29: upload (pack), import, one test placement with colliders, one stair walked. Pending: a full walk test, placement on real terrain, water, railing collision, owner review. Every further upload needs the owner's yes.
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
- Vertex colours, `_Neon` materials and scale looked right in the one test placement; no systematic check of every module.
- The collision of the fence, the lantern post, the shrine stone and the blossom trees was not tested in Studio by walking into them.
