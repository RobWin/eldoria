# Model catalogue

Generated on main after each merge (.github/workflows/model-catalog.yml). Do not edit it or commit it in a pull request.

How to use it:
- Query full records (JSON): `node tools/model-catalog.mjs find --category weapon --realm human --status uploaded`
  (also `--tag oak`, `--id env-veg-oak-a`; filters combine).
- Add a model: add its spec, then `node tools/model-catalog.mjs seed` (or write `assets/catalog/models/<id>.json`), record Roblox ids
  in an `assets/catalog/*.md` table and the sidecar, then `node --test tests/*.test.mjs`.
- Preview it locally with `node tools/model-catalog.mjs generate`, then drop the change: `git checkout -- docs/MODEL-CATALOG.md`.
- Merge conflict in this file: take the version from main.
- [MODEL-INVENTORY.md](MODEL-INVENTORY.md) is a dated audit of game definitions and templates (races, creatures, items in code);
  this file lists 3D models (specs, uploaded ids, planned ones).

Line format: `id` | size W x D x H in studs | status | realms | tags | summary. Sizes use the source frame named in `find` output;
`?` is unknown. Status is derived: planned, built (spec exists, or, while there is none, built on an unmerged branch, marked "unmerged"), uploaded
(current Model or Mesh id), placed (sidecar evidence). "placed" rests on catalogue text, not on a Studio check.

## Counts by status

| Category | planned | built | uploaded | placed | total |
|---|---:|---:|---:|---:|---:|
| vegetation | 0 | 14 | 128 | 59 | 201 |
| rock | 0 | 5 | 13 | 5 | 23 |
| terrain | 0 | 10 | 0 | 0 | 10 |
| structure | 0 | 33 | 61 | 8 | 102 |
| prop | 0 | 25 | 52 | 0 | 77 |
| weapon | 47 | 64 | 9 | 0 | 120 |
| ammunition | 0 | 4 | 0 | 0 | 4 |
| accessory | 0 | 12 | 0 | 0 | 12 |
| character-kit | 0 | 8 | 5 | 0 | 13 |
| character-body | 0 | 3 | 1 | 0 | 4 |
| creature | 0 | 2 | 0 | 0 | 2 |
| **all** | 47 | 180 | 269 | 72 | 568 |

## Gaps

- **missing summary** (0): none
- **missing placement or usage** (262): ENV-001, ENV-002, ENV-003, ENV-004, ENV-005, ENV-006, ENV-007, ENV-008, ENV-009, ENV-010, ENV-011, ENV-012, ...
- **missing Model/Mesh id (planned included)** (227): ENV-001, ENV-002, ENV-003, ENV-004, ENV-005, ENV-006, ENV-007, ENV-008, ENV-009, ENV-010, ENV-011, ENV-012, ...
- **categories without a planned list** (10): vegetation, rock, terrain, structure, prop, ammunition, accessory, character-kit, character-body, creature

## Part kits

- `characters-human-people-v1`: parts in `assets/characters/human-people.parts.json`
- `characters-orc-variants-v1`: parts in `assets/characters/orc-variants.parts.json`

## vegetation

- `ENV-005` | 23.7x20.1x23 | built | - | environment-library-v2 | Greenvale broadleaf oak
- `ENV-016` | 2.9x3x3.1 | built | - | environment-library-v2 | Moonbloom healing herb
- `ENV-025` | 14.3x12.1x14.3 | built | - | environment-library-v2 | Harvestable wheat patch
- `ENV-033` | 6.5x5.9x4.9 | built | - | environment-library-v2 | Harvested oak stump
- `ENV-101` | 16x5.1x6.3 | built | human | greenvale-kit | Greenvale hedge segment. Clipped hedge on a low stone base; 1 module along X,...
- `ENV-102` | 10.3x6.8x5 | built | human | greenvale-kit | Greenvale flowering bush cluster. Four leaf clumps with pink, white and yello...
- `ENV-107` | 13.2x10.6x10.3 | built | human | greenvale-kit | Greenvale haystack with pitchfork. Layered haystack with pole, bale, loose ha...
- `ENV-201` | 16x14.6x32 | built | elf | silverwood-kit | Silverwood giant trunk module. 1 module footprint, 2 modules tall, flat top f...
- `ENV-206` | 7.3x7x6.2 | built | elf | silverwood-kit | Silverwood glowing mushroom cluster
- `ENV-210` | 48x42x56.5 | built | elf | silverwood-kit | Silverwood great glowing tree. hero prop
- `ENV-308` | 14.8x14.3x25 | built | dwarf | ironpeak-kit | Ironpeak snowy pine tree
- `ENV-410` | 10.4x8.7x16.8 | built | orc | ashlands-kit | Ashlands charred dead tree
- `env-ashlands-dead-tree-a` | 27.3x14.5x43.2 | uploaded | orc | ashlands,dead,tree | Ashlands Charred Dead Tree A: tall forked snag with hooked, kinked limbs, abo...
- `env-ashlands-dead-tree-b` | 24.1x15x26.5 | uploaded | orc | ashlands,dead,tree | Ashlands Charred Dead Tree B: split, burnt-out stump with two splinters and a...
- `env-greenvale-bush` | 11.5x7.9x3.9 | uploaded | human | bush,greenvale | Greenvale berry bush: four faceted leaf clumps with red berries; LOD0/1/2 pro...
- `env-greenvale-fern` | 8.2x9.2x2.5 | placed | human | fern,greenvale | Greenvale fern: radial fronds as thin closed ribbons (no double-sided cards n...
- `env-greenvale-log` | 14.6x5.2x3.9 | uploaded | human | greenvale,log | Greenvale fallen oak log (14 studs long) with two branch stubs and a moss str...
- `env-greenvale-oak-a` | 37.1x36.8x35.2 | built | human | greenvale,oak | Greenvale Greenvale Oak A: broad spreading crown, about 10 m tall; LOD0/1/2 p...
- `env-greenvale-oak-b` | 31.3x27.5x42.9 | built | human | greenvale,oak | Greenvale Greenvale Oak B: taller, narrower crown with a leaning trunk and a...
- `env-greenvale-stump` | 6.3x6.1x3 | uploaded | human | greenvale,stump | Greenvale oak stump with five root flares and a moss tuft; LOD0/1/2 provided.
- `env-surprise-elf-fairy-ring` | 23.4x26.2x4.8 | uploaded | elf | elf,fairy,ring,site | Ring of eleven mushrooms around four centre stones and a glow gem (ELF-06).
- `env-veg-alpine-cushion` | 8.2x6.2x1 | uploaded | dwarf | alpine,cushion,flower,groundcover | Alpine cushion plants: three lichen-green mounds with tiny white and yellow f...
- `env-veg-alpine-willow-a` | 6.7x7.1x3.6 | uploaded | dwarf | alpine,shrub,vegetation,willow | Alpine willow shrub A (0.7 m): dense low shrub of small round leaves.
- `env-veg-alpine-willow-a-snow` | 5.6x6x3.8 | uploaded | dwarf | alpine,shrub,snow,understory | Alpine willow shrub A with frosted leaves and a snow drift at its base.
- `env-veg-alpine-willow-b` | 9.3x8.8x5.4 | uploaded | dwarf | alpine,shrub,vegetation,willow | Alpine willow shrub B (1.1 m): dense low shrub of small round leaves.
- `env-veg-alpine-willow-b-snow` | 8.2x9.2x5.4 | uploaded | dwarf | alpine,shrub,snow,understory | Alpine willow shrub B with frosted leaves and a snow drift at its base.
- `env-veg-ash-fern` | 5.9x5.9x1.1 | uploaded | orc | ash,fern,ground,understory | Withered fern: dry grey-brown fronds.
- `env-veg-ash-grass-a` | 3.1x3.1x2.2 | uploaded | orc | ash,grass,ground,groundcover | Ash grass A: medium dry blades, grey-brown.
- `env-veg-ash-grass-b` | 2.7x2.9x2.4 | uploaded | orc | ash,grass,ground,groundcover | Ash grass B: short tuft with seed heads, grey-brown.
- `env-veg-ash-grass-c` | 5.3x5.8x2.5 | uploaded | orc | ash,grass,ground,groundcover | Ash grass C: long lazy blades, grey-brown.
- `env-veg-ash-scrub-a` | 8.5x9.2x5.2 | placed | orc | ash,scrub,shrub,vegetation | Ash scrub A (about 1 m): grey stems with dry yellow-brown leaves.
- `env-veg-ash-scrub-b` | 11.5x12x8 | uploaded | orc | ash,scrub,shrub,vegetation | Ash scrub B (about 1.6 m): grey stems with dry yellow-brown leaves.
- `env-veg-berry-bush-a` | 6.5x8.5x5.2 | placed | human | berry,bush,shrub,vegetation | Berry bush A (about 1 m, red berries in triplets).
- `env-veg-berry-bush-b` | 9.6x9.6x6.8 | uploaded | human | berry,bush,shrub,vegetation | Berry bush B (about 1.3 m, blue-black berries in triplets).
- `env-veg-berry-bush-c` | 13.1x12.2x8.6 | uploaded | human | berry,bush,shrub,vegetation | Berry bush C (about 1.6 m, orange berries in triplets).
- `env-veg-birch-a` | 20.1x22.5x34.2 | placed | human | birch,canopy,tree,vegetation | Birch A: slender white trunk, hanging light-green foliage tufts.
- `env-veg-birch-b` | 29x30x29 | placed | human | birch,canopy,tree,vegetation | Birch B: slender white trunk, hanging light-green foliage tufts.
- `env-veg-bldg-ash-creeper-wall` | 20.8x2.2x13.3 | uploaded | orc | ash,bldg,building-growth,creeper | Ash creeper panel, dead brown vines with sparse dry leaves; faces -Y.
- `env-veg-bldg-ash-weeds-strip` | 16.5x1.9x1 | uploaded | orc | ash,bldg,building-growth,foundation | Dry weed strip 4.5 m, grey-brown blades; runs along +X.
- `env-veg-bldg-frost-creeper-wall` | 21.6x2.2x14.6 | uploaded | dwarf | bldg,building-growth,creeper,frost | Frost creeper panel, 4.5 m wide, thin grey-green leaves, half of the stem bar...
- `env-veg-bldg-frost-moss-strip` | 18.9x5.1x2.9 | uploaded | dwarf | bldg,building-growth,foundation,frost | Frost lichen strip 4.5 m, creeps 0.8 m up the wall; runs along +X.
- `env-veg-bldg-grass-fringe` | 16.7x2.7x1.5 | uploaded | human | bldg,building-growth,foundation,fringe | Grass fringe along a foundation, 4.5 m long, tufts of mixed height; runs alon...
- `env-veg-bldg-ivy-wall-a` | 21.8x2.1x15.9 | uploaded | human | bldg,building-growth,ground,ivy | Large ivy wall panel, 4.5 m wide and 4.5 m high, six climbing vines with bran...
- `env-veg-bldg-ivy-wall-b` | 25.5x2.2x29.1 | uploaded | human | bldg,building-growth,ground,ivy | Tall ivy panel, 3 m wide and 8 m high, for towers and castle walls; faces -Y.
- `env-veg-bldg-moss-strip-a` | 17.5x4.6x1 | uploaded | human | bldg,building-growth,foundation,ground | Foundation moss strip, 4.5 m long, low mounds and a few blades; runs along +X.
- `env-veg-bldg-moss-strip-b` | 18.4x4.9x4.8 | uploaded | human | bldg,building-growth,foundation,ground | Foundation moss that creeps 1.3 m up the wall; 4.5 m long, runs along +X.
- `env-veg-bldg-moss-strip-elf` | 18.3x4.5x3.9 | uploaded | elf | bldg,building-growth,elf,foundation | Glowing moss strip 4.5 m, creeps 1 m up the wall; runs along +X.
- `env-veg-bldg-roof-moss-a` | 6.3x5.2x1 | uploaded | human | bldg,building-growth,ground,groundcover | Roof moss patch about 3 m wide with a few grass tufts; lies flat, tilt to the...
- `env-veg-bldg-roof-moss-b` | 10.6x9.8x0.6 | uploaded | human | bldg,building-growth,ground,groundcover | Larger roof moss patch about 4.5 m wide; lies flat, tilt to the roof pitch.
- `env-veg-bldg-rose-wall` | 18.7x2.2x11.6 | uploaded | human | bldg,building-growth,ground,rose | Climbing rose panel, 3.5 m square, pink blossoms among light leaves; faces -Y.
- `env-veg-bldg-shrub-row` | 20.8x11.6x5.6 | uploaded | human | barrier,bldg,building-growth,foundation | Row of three foundation shrubs about 1 m high, 4.8 m long, pushed against the...
- `env-veg-bldg-starvine-wall-large` | 19.2x2.2x14.4 | uploaded | elf | bldg,building-growth,ground,large | Large starlight vine panel, 4.5 m, pale glowing leaves and small blossoms; fa...
- `env-veg-bldg-vine-curtain` | 15x0.3x14.6 | uploaded | human | bldg,building-growth,curtain,ground | Hanging vine curtain: a ledge band at 4 m with eleven strands down to the gro...
- `env-veg-bldg-wall-weeds` | 16.1x2.3x1.7 | uploaded | human | bldg,building-growth,foundation,ground | Weeds and small white flowers at the foot of a wall, 4.5 m long; runs along +X.
- `env-veg-blossom-tree` | 21.8x23.2x18.7 | placed | elf | accent,blossom,tree,vegetation | Blossom tree: pink and white petal polygons over a few green leaves.
- `env-veg-bluebell` | 7.8x6.9x2.1 | placed | human | bluebell,flower,forest-floor,vegetation | Bluebell patch: arching stems with five blue bells each and strap leaves.
- `env-veg-bone-thorns` | 8.2x7.5x7.9 | uploaded | orc | accent,bone,prop,thorn | Bone thorn spikes: a cluster of pale bone-grey spikes on a dark mound (no col...
- `env-veg-bramble-a` | 7.4x6.5x4.3 | uploaded | human | barrier,bramble,shrub,vegetation | Bramble A (arching canes to 0.9 m): leaf clusters, white flowers and blackber...
- `env-veg-bramble-b` | 11.7x10.9x5.6 | uploaded | human | barrier,bramble,shrub,vegetation | Bramble B (arching canes to 1.3 m): leaf clusters, white flowers and blackber...
- `env-veg-bramble-c` | 13x12.1x6.7 | uploaded | human | barrier,bramble,shrub,vegetation | Bramble C (arching canes to 1.7 m): leaf clusters, white flowers and blackber...
- `env-veg-buttercup` | 7.5x7.6x1.8 | uploaded | human | buttercup,flower,meadow,vegetation | Buttercup patch: nine small yellow cups on short stems.
- `env-veg-cattails` | 6.4x6.3x7.7 | uploaded | human | cattails,ground,shoreline,vegetation | Cattails: stems with brown heads and long leaves.
- `env-veg-charred-roots` | 10.9x12.3x1.5 | uploaded | orc | accent,charred,ground,root | Charred root patch: six exposed roots with ember cracks.
- `env-veg-charred-tree-a` | 20x18.3x32.4 | placed | orc | accent,charred,tree,vegetation | Charred tree A: tall burnt trunk with broken limbs, about 8 m, glowing ember...
- `env-veg-charred-tree-b` | 23.8x26.3x21.9 | placed | orc | accent,charred,tree,vegetation | Charred tree B: short broken trunk with splintered crown, about 4.5 m.
- `env-veg-cinder-litter` | 8.8x7.8x0.2 | uploaded | orc | cinder,ground,groundcover,litter | Cinder litter: ash disc with scattered cinder leaves.
- `env-veg-clover-patch` | 7.4x7x1 | uploaded | human | clover,ground,groundcover,patch | Clover patch: low moss mat with trifoliate leaves and small white heads.
- `env-veg-daisy` | 6.2x6.7x2.5 | placed | human | daisy,flower,meadow,vegetation | Daisy patch: seven plants with white-petalled yellow-eyed heads and leaf rose...
- `env-veg-dead-tree-a` | 19.2x22x28.8 | placed | orc | accent,dead,tree,vegetation | Gnarled dead tree A: bleached bark, twisting trunk and broken branches.
- `env-veg-dead-tree-b` | 23.7x26.1x23.1 | placed | orc | accent,dead,tree,vegetation | Gnarled dead tree B: bleached bark, twisting trunk and broken branches.
- `env-veg-edelweiss` | 5.6x5.9x1.8 | placed | dwarf | accent,edelweiss,flower,vegetation | Edelweiss patch: cream star flowers with yellow centres.
- `env-veg-ember-bloom` | 6x5.3x2.4 | uploaded | orc | accent,bloom,ember,flower | Ember bloom patch: orange and gold six-petal flowers on dark stems.
- `env-veg-ember-crust` | 10.9x10.3x0.6 | uploaded | orc | crust,ember,ground,groundcover | Ember crust patch: low dark mounds with glowing cracks.
- `env-veg-ember-reeds` | 9.4x9.5x5.6 | uploaded | orc | ember,ground,reeds,shoreline | Ember reeds: dry dark strap leaves for lava margins and ash marsh.
- `env-veg-ember-thorn-a` | 7.9x7.7x4.1 | placed | orc | barrier,ember,shrub,thorn | Ember thorn A (canes to 0.9 m): thorny canes, sparse dry leaves, ember pods a...
- `env-veg-ember-thorn-b` | 11x11.3x5.2 | uploaded | orc | barrier,ember,shrub,thorn | Ember thorn B (canes to 1.3 m): thorny canes, sparse dry leaves, ember pods a...
- `env-veg-ember-thorn-c` | 12.3x13.1x6.8 | uploaded | orc | barrier,ember,shrub,thorn | Ember thorn C (canes to 1.7 m): thorny canes, sparse dry leaves, ember pods a...
- `env-veg-fern-a` | 6x7.1x1.6 | uploaded | human | fern,ground,understory,vegetation | Fern A: broad spreading lady fern.
- `env-veg-fern-b` | 8.2x7.7x3.3 | uploaded | human | fern,ground,understory,vegetation | Fern B: upright sword fern.
- `env-veg-fern-c` | 5.6x5.1x0.7 | uploaded | human | fern,ground,understory,vegetation | Fern C: low bracken-like fern with large leaflets.
- `env-veg-fire-cap-a` | 5x4.7x1.8 | placed | orc | accent,cap,fire,ground | Fire cap mushrooms: glowing ember caps with bright spots on charcoal stems.
- `env-veg-fire-cap-b` | 5x4.5x1.8 | uploaded | orc | accent,cap,fire,ground | Fire cap mushrooms: red, brown and grey caps on a crust tuft.
- `env-veg-fire-poppy` | 5.1x6x2.6 | uploaded | orc | accent,fire,flower,poppy | Fire poppy patch: red and dark-red cups over dry leaves.
- `env-veg-foxglove` | 4.8x5.5x6.6 | placed | human | accent,flower,foxglove,vegetation | Foxglove spikes about 1.2 m tall with magenta bells and leaf rosettes.
- `env-veg-frost-birch` | 18.6x18.3x25.5 | placed | dwarf | birch,canopy,frost,tree | Frost birch: pale silver trunk with sparse grey-green leaves, about 5.5 m tall.
- `env-veg-frost-birch-snow` | 20.7x16.3x25.4 | uploaded | dwarf | birch,canopy,frost,snow | Frost birch with frosted pale leaves and a clean snow drift at the foot, abou...
- `env-veg-frost-fern` | 5.3x5.7x1.3 | uploaded | dwarf | fern,frost,ground,understory | Frost fern: pale blue-green fronds with rime.
- `env-veg-frost-heather-a` | 5.4x5.3x1.6 | placed | dwarf | frost,groundcover,heather,shrub | Frost heather A (purple): low rimed mat with spikes of tiny bells.
- `env-veg-frost-heather-b` | 6.1x7x1.7 | uploaded | dwarf | frost,groundcover,heather,shrub | Frost heather B (pink): low rimed mat with spikes of tiny bells.
- `env-veg-fruit-tree` | 25.4x25.1x17.3 | placed | human | fruit,orchard,tree,vegetation | Apple tree with red apples (20 triangles each).
- `env-veg-gentian` | 6.4x6.3x1.6 | uploaded | dwarf | flower,gentian,meadow,vegetation | Gentian patch: deep-blue upright cups on short stems.
- `env-veg-giant-lumen-tree` | 69.8x63.4x74.7 | placed | elf | giant,landmark,lumen,tree | Giant lumen tree, about 75 studs: huge fluted silver trunk, buttress roots an...
- `env-veg-giant-mushroom-a` | 19.9x12.2x11.2 | uploaded | elf | accent,giant,ground,mushroom | Giant spore mushrooms (cyan): three glowing caps up to about 12 studs tall.
- `env-veg-giant-mushroom-b` | 19.9x12x11.2 | uploaded | elf | accent,giant,ground,mushroom | Giant spore mushrooms (violet): three glowing caps up to about 12 studs tall.
- `env-veg-giant-mushroom-stone` | 19.8x12.6x11.2 | uploaded | dwarf | accent,giant,ground,mushroom | Giant stone cap mushrooms: three brown and tan caps up to about 12 studs tall.
- `env-veg-glow-fern` | 6.1x6.4x1.6 | placed | elf | fern,glow,ground,understory | Glow fern: luminous mint fronds.
- `env-veg-glow-moss` | 10.9x10.3x0.6 | uploaded | elf | glow,ground,groundcover,moss | Glow moss patch: luminous teal mounds.
- `env-veg-grass-tuft-a` | 2.7x3.5x2.2 | placed | human | grass,ground,groundcover,tuft | Grass tuft A: medium blades, slight curl.
- `env-veg-grass-tuft-b` | 2.9x2.9x2.4 | uploaded | human | grass,ground,groundcover,tuft | Grass tuft B: short dense tuft with seed heads.
- `env-veg-grass-tuft-c` | 4.4x5x2.4 | uploaded | human | grass,ground,groundcover,tuft | Grass tuft C: long lazy blades.
- `env-veg-hazel-a` | 12.8x11.7x10.5 | placed | human | hazel,shrub,understory,vegetation | Hazel A (about 2.2 m): arching stems, large round leaves, yellow catkins.
- `env-veg-hazel-b` | 14.1x16.9x13.3 | uploaded | human | hazel,shrub,understory,vegetation | Hazel B (about 2.9 m): arching stems, large round leaves, yellow catkins.
- `env-veg-hazel-c` | 19.1x19.9x17.2 | uploaded | human | hazel,shrub,understory,vegetation | Hazel C (about 3.6 m): arching stems, large round leaves, yellow catkins.
- `env-veg-heart-tree` | 30.8x31.8x29.2 | placed | elf | heart,landmark,tree,vegetation | Heart tree: pale bark and rose-gold star leaves.
- `env-veg-heather-a` | 5.2x5.4x1.7 | placed | dwarf | groundcover,heather,shrub,vegetation | Heather A (purple): low mat of wiry stems with spikes of tiny bells.
- `env-veg-heather-b` | 6.4x7.3x1.9 | uploaded | dwarf | groundcover,heather,shrub,vegetation | Heather B (pink): low mat of wiry stems with spikes of tiny bells.
- `env-veg-heather-c` | 4.5x4.5x1.4 | uploaded | dwarf | groundcover,heather,shrub,vegetation | Heather C (lavender): low mat of wiry stems with spikes of tiny bells.
- `env-veg-holly-a` | 9.6x8.6x7.6 | uploaded | human | holly,shrub,vegetation | Holly A (about 1.6 m): dense dark glossy leaves and red berries.
- `env-veg-holly-b` | 12.5x11.7x11.1 | uploaded | human | holly,shrub,vegetation | Holly B (about 2.3 m): dense dark glossy leaves and red berries.
- `env-veg-holly-c` | 16.4x14.7x16 | uploaded | human | holly,shrub,vegetation | Holly C (about 3.2 m): dense dark glossy leaves and red berries.
- `env-veg-ivy-a` | 7.9x0.1x9.9 | uploaded | human | ground,ivy,vegetation,wall-dressing | Ivy wall panel: four climbing vines with leaves, 2.5 m high, facing -Y.
- `env-veg-ivy-b` | 9.3x0.3x7.8 | uploaded | human | ground,ivy,vegetation,wall-dressing | Ivy hanging vines: five draping strands from a ledge at 2 m, facing -Y.
- `env-veg-lavender` | 4.7x2.2x3.8 | placed | human | flower,garden,lavender,vegetation | Lavender clump: two mounds of grey-green leaves and purple flower spikes.
- `env-veg-leaf-litter-a` | 9.1x8.8x0.2 | uploaded | human | ground,groundcover,leaf,litter | Leaf litter patch (oak): soil disc with 46 brown and ochre leaves.
- `env-veg-leaf-litter-b` | 8.8x9.5x0.4 | uploaded | human | ground,groundcover,leaf,litter | Leaf litter patch (maple): soil disc with orange and red maple leaves.
- `env-veg-lichen-patch` | 10.9x10.3x0.6 | uploaded | dwarf | ground,groundcover,lichen,patch | Lichen patch: low grey-green mounds.
- `env-veg-lily-pads` | 11.2x12.4x0.4 | placed | human | ground,lily,pads,vegetation | Lily pads (6) with two white blossoms; sits at water level (z = 0).
- `env-veg-lumen-blossom-tree` | 25.7x26.6x19.2 | placed | elf | accent,blossom,lumen,tree | Lumen blossom tree: cyan, pink and white petals over an amethyst trunk.
- `env-veg-lumen-hazel` | 14x15.4x12.3 | uploaded | elf | hazel,lumen,shrub,understory | Lumen hazel: arching stems with large mint leaves and gold catkins.
- `env-veg-maple-autumn-a` | 29.4x31.6x27.8 | placed | human | autumn,canopy,maple,tree | Autumn maple orange: palmate leaf polygons in autumn colours.
- `env-veg-maple-autumn-b` | 28.5x30.9x28.5 | placed | human | autumn,canopy,maple,tree | Autumn maple red: palmate leaf polygons in autumn colours.
- `env-veg-moon-lily-pads` | 11x10.4x0.6 | uploaded | elf | ground,lily,moon,pads | Moon lily pads (6) with two glowing blossoms; sits at water level.
- `env-veg-moon-willow` | 42.5x33.5x27.1 | placed | elf | moon,shoreline,tree,vegetation | Moon willow: silver trunk with mint glowing curtains.
- `env-veg-moonbell` | 6x6.6x2.2 | uploaded | elf | flower,forest-floor,moonbell,vegetation | Moonbell patch: arching stems with glowing cyan and violet bells.
- `env-veg-moss-patch` | 10.9x10.3x0.6 | uploaded | human | ground,groundcover,moss,patch | Moss patch: four overlapping low mounds with a moss/clover texture.
- `env-veg-mountain-pine-a` | 26.8x26.6x32.4 | placed | dwarf | canopy,mountain,pine,tree | Mountain pine A, about 7.5 m, wide and low: layered boughs on a red-brown trunk.
- `env-veg-mountain-pine-a-snow` | 26.8x26.6x32.4 | placed | dwarf | canopy,mountain,pine,snow | Mountain pine A, about 7.5 m, wide and low, snow-laden boughs: layered boughs...
- `env-veg-mountain-pine-b` | 22.9x22.2x43.6 | placed | dwarf | canopy,mountain,pine,tree | Mountain pine B, about 11 m, tall and layered: layered boughs on a red-brown...
- `env-veg-mountain-pine-b-snow` | 22.9x22.2x43.6 | placed | dwarf | canopy,mountain,pine,snow | Mountain pine B, about 11 m, tall and layered, snow-laden boughs: layered bou...
- `env-veg-mushroom-brown` | 4.7x4.3x1.8 | uploaded | human | accent,brown,ground,mushroom | Brown mushrooms: three caps.
- `env-veg-mushroom-cluster` | 4.3x5.6x1.1 | uploaded | human | accent,cluster,ground,mushroom | Mushroom cluster: nine small tan and brown caps on a moss tuft.
- `env-veg-mushroom-glow` | 5x4.9x1.8 | placed | elf | accent,glow,ground,mushroom | Glowing elven mushrooms: pale cyan caps with bright spots (emissive mask prov...
- `env-veg-mushroom-red` | 5.4x3.9x2.2 | placed | human | accent,ground,mushroom,red | Red spotted mushrooms: three caps of different sizes.
- `env-veg-oak-a` | 35.6x29.5x33.6 | placed | human | canopy,oak,tree,vegetation | Broadleaf oak A: broad spreading crown, about 10 m tall; layered leaf-polygon...
- `env-veg-oak-ancient` | 56.3x47.4x57.2 | placed | human | ancient,landmark,oak,tree | Ancient oak landmark, about 60 studs tall: massive fluted trunk, buttress roo...
- `env-veg-oak-b` | 27.4x30.3x41.2 | placed | human | canopy,oak,tree,vegetation | Broadleaf oak B: tall narrow crown on a leaning trunk, about 12 m tall; layer...
- `env-veg-oak-c` | 43.9x38.8x34.4 | placed | human | canopy,oak,tree,vegetation | Broadleaf oak C: twin-leader wind-bent crown, about 10 m tall; layered leaf-p...
- `env-veg-petal-litter` | 8.6x8.3x0.2 | uploaded | elf | ground,groundcover,litter,petal | Petal litter: pale pink disc with fallen leaves.
- `env-veg-pine-litter` | 9.2x8.1x0.2 | uploaded | dwarf | ground,groundcover,litter,pine | Pine litter: grey-brown disc with fallen leaves.
- `env-veg-poppy` | 7.6x7.3x3.8 | placed | human | flower,meadow,poppy,vegetation | Poppy patch: six red cupped flowers on thin stems, some buds.
- `env-veg-reeds` | 12.3x8.4x7.6 | placed | human | ground,reeds,shoreline,vegetation | Reeds up to 2.7 m with strap leaves.
- `env-veg-root-patch` | 10.9x12.3x1.5 | uploaded | human | accent,ground,patch,root | Root patch: six sinuous exposed roots with a moss mound.
- `env-veg-sapling-birch` | 9.1x9.5x12.5 | placed | human | birch,sapling,tree,understory | Birch sapling for understory, roughly 2.5 m tall.
- `env-veg-sapling-oak` | 7.7x8.4x11.2 | placed | human | oak,sapling,tree,understory | Oak sapling for understory, roughly 2.5 m tall.
- `env-veg-sapling-pine` | 7.4x6.8x13.2 | placed | dwarf | pine,sapling,tree,understory | Mountain pine sapling, about 2.8 m.
- `env-veg-sapling-silver` | 9.4x8.4x12.8 | placed | elf | sapling,silver,tree,understory | Silverleaf sapling, about 2.6 m.
- `env-veg-sapling-spruce` | 8.3x8x11.3 | placed | dwarf | sapling,spruce,tree,understory | Spruce sapling for understory, roughly 2.5 m tall.
- `env-veg-scorched-oak` | 32.5x37.9x30.7 | placed | orc | canopy,oak,scorched,tree | Scorched oak: spreading crown with a few dry brown leaves over a blackened tr...
- `env-veg-silver-grass-a` | 3.1x3.2x2.3 | uploaded | elf | grass,ground,groundcover,silver | Silver grass A: medium silver blades with sparkles.
- `env-veg-silver-grass-b` | 4.1x4.7x4.6 | uploaded | elf | grass,ground,groundcover,silver | Silver grass B: tall arching blades with sparkles.
- `env-veg-silver-reeds` | 8.7x11.8x10.8 | uploaded | elf | ground,reeds,shoreline,silver | Silver reeds up to about 3 m with pale strap leaves.
- `env-veg-silver-roots` | 10.9x12.3x1.5 | uploaded | elf | accent,ground,root,silver | Silver root patch: six exposed silver roots with a moss mound.
- `env-veg-silverleaf-tree-a` | 30.8x37x37.2 | placed | elf | canopy,silverleaf,tree,vegetation | Silverleaf tree A (about 8.5 m, round crown): pale silver bark, teal and mint...
- `env-veg-silverleaf-tree-b` | 29.3x30.1x45.5 | placed | elf | canopy,silverleaf,tree,vegetation | Silverleaf tree B (about 11 m, slender): pale silver bark, teal and mint leav...
- `env-veg-snow-grass-a` | 2.7x2.6x3.1 | uploaded | dwarf | grass,ground,groundcover,snow | Snow grass A: short dense frost tuft, pale blue-green with rime.
- `env-veg-snow-grass-b` | 4.2x4.5x2.6 | uploaded | dwarf | grass,ground,groundcover,snow | Snow grass B: taller windswept tuft, pale blue-green with rime.
- `env-veg-spirit-lily` | 3.3x4.6x4.4 | uploaded | elf | accent,flower,lily,spirit | Spirit lily: three tall six-petal lilies, about 1.3 m with leaves.
- `env-veg-spore-cap-a` | 5x5.1x1.8 | uploaded | elf | accent,cap,ground,spore | Spore cap mushrooms: glowing cyan and violet caps.
- `env-veg-spore-cap-b` | 5x4.7x1.8 | uploaded | elf | accent,cap,ground,spore | Spore cap mushrooms: magenta, gold and mint glowing caps.
- `env-veg-spruce-large` | 27.3x28x60.3 | placed | dwarf | canopy,large,spruce,tree | Spruce, about 15.5 m, green needles: drooping spiky boughs in closed layers,...
- `env-veg-spruce-large-snow` | 27.3x28.6x60.2 | placed | dwarf | canopy,large,snow,spruce | Spruce, about 15.5 m, snow-dusted needles: drooping spiky boughs in closed la...
- `env-veg-spruce-small` | 17.7x18.8x33.8 | placed | dwarf | canopy,small,spruce,tree | Spruce, about 8.5 m, green needles: drooping spiky boughs in closed layers, v...
- `env-veg-spruce-small-snow` | 17.7x18.8x33.8 | placed | dwarf | canopy,small,snow,spruce | Spruce, about 8.5 m, snow-dusted needles: drooping spiky boughs in closed lay...
- `env-veg-starberry-bush-a` | 9.2x7x5.7 | uploaded | elf | bush,shrub,starberry,vegetation | Starberry bush A: dark glossy leaves with cyan glowing berries.
- `env-veg-starberry-bush-b` | 11.9x11.8x7.6 | uploaded | elf | bush,shrub,starberry,vegetation | Starberry bush B: dark glossy leaves with violet glowing berries.
- `env-veg-starflower` | 6x7.5x2.4 | placed | elf | flower,meadow,starflower,vegetation | Starflower patch: eleven-petal daisy-like blooms in white, pink and violet.
- `env-veg-starlight-vine-a` | 7.6x0.1x9.9 | uploaded | elf | ground,starlight,vegetation,vine | Starlight vine (wall panel, four vines, 2.5 m): mint leaves on silver stems,...
- `env-veg-starlight-vine-b` | 9x0.3x7.8 | uploaded | elf | ground,starlight,vegetation,vine | Starlight vine (hanging vines from a ledge at 2 m): mint leaves on silver ste...
- `env-veg-stone-cap` | 5x4.5x1.8 | uploaded | dwarf | accent,cap,ground,stone | Stone cap mushrooms: pale, brown and red caps.
- `env-veg-sunflower` | 3.2x4.1x6.4 | uploaded | human | accent,flower,sunflower,vegetation | Sunflower trio about 1.7 m tall with tilted heads.
- `env-veg-tall-grass` | 6.1x6.3x7 | placed | human | grass,ground,groundcover,tall | Tall grass clump with seed heads, about 1.2 m.
- `env-veg-thorn-tree` | 33.8x33.7x24.7 | placed | orc | accent,thorn,tree,vegetation | Thorn tree: twisted trunk of dark purple bark with a few ember-red star leaves.
- `env-veg-war-ash-patch` | 12x11.4x0.5 | uploaded | human | accent,ash,burnt,ground | Flat patch of ash and cinder with charred sticks, about 3.6 m wide.
- `env-veg-war-ash-patch-dwarf` | 11.7x12x0.5 | uploaded | dwarf | accent,ash,burnt,dwarf | Sooty snow patch with charred sticks.
- `env-veg-war-ash-patch-elf` | 11.8x11.3x0.5 | uploaded | elf | accent,ash,burnt,elf | Ashen moss patch with charred sticks.
- `env-veg-war-branch-pile` | 7.1x6.9x2 | uploaded | human | accent,branch,burnt,ground | Heap of charred branches about 2 m wide.
- `env-veg-war-burnt-bush` | 10.6x11.6x5.2 | uploaded | human | barrier,burnt,bush,shrub | Burnt bush: blackened stems, few dry leaves, about 1.2 m.
- `env-veg-war-burnt-crops` | 12x8.9x1.2 | uploaded | human | accent,burnt,crops,ground | Rows of burnt crop stubble.
- `env-veg-war-burnt-crops-b` | 10x7x1.2 | uploaded | human | accent,burnt,crops,ground | Shorter rows of burnt crop stubble.
- `env-veg-war-burnt-hedge` | 18.9x18.1x4.3 | uploaded | human | barrier,burnt,hedge,shrub | Burnt hedge: 2.4 m long row of blackened stems with few dry leaves.
- `env-veg-war-charred-sapling` | 4x3.5x11.9 | uploaded | human | accent,burnt,charred,sapling | Charred sapling: thin burnt young trunk about 1.9 m, torn top.
- `env-veg-war-charred-sapling-b` | 3.8x3.4x8 | uploaded | human | accent,burnt,charred,sapling | Charred sapling B: short leaning burnt trunk about 1.3 m.
- `env-veg-war-fallen-log-a` | 17x11.1x3.3 | uploaded | human | accent,burnt,fallen,ground | Burnt fallen oak log, 4.2 m, broken ends and limb stubs.
- `env-veg-war-fallen-log-b` | 11.7x7.6x2.5 | uploaded | human | accent,burnt,fallen,ground | Burnt fallen birch log, 2.8 m.
- `env-veg-war-fallen-log-c` | 24x15.9x3.9 | uploaded | human | accent,burnt,fallen,ground | Big burnt fallen oak log, 6.2 m, thick with limb stubs.
- `env-veg-war-fallen-log-dwarf` | 18.4x12.2x2.2 | uploaded | dwarf | accent,burnt,dwarf,fallen | Sooty fallen spruce log, 4.6 m.
- `env-veg-war-fallen-log-elf` | 15.5x10.2x3.1 | uploaded | elf | accent,burnt,elf,fallen | Ashen fallen silverleaf log, 3.8 m.
- `env-veg-war-scorched-grass` | 17.9x16.6x0.5 | uploaded | human | accent,burnt,grass,ground | Brown scorched ground patch with burnt sticks, about 5 m wide.
- `env-veg-war-snapped-silverleaf` | 12.3x11x22.7 | uploaded | elf | accent,burnt,silverleaf,snapped | Snapped ashen silverleaf: pale grey burnt trunk about 4.8 m, glow gone.
- `env-veg-war-snapped-spruce` | 10.2x13.4x25.3 | uploaded | dwarf | accent,burnt,snapped,spruce | Snapped sooty spruce: blackened conifer trunk about 5.8 m with stubs, soot ov...
- `env-veg-war-snapped-tree-a` | 14.6x12x22.5 | uploaded | human | accent,burnt,snapped,tree | Snapped burnt tree A: oak trunk torn off at about 4.4 m, with limb stubs.
- `env-veg-war-snapped-tree-b` | 8.6x8.6x17.6 | uploaded | human | accent,burnt,snapped,tree | Snapped burnt tree B: slim burnt birch trunk about 3 m high.
- `env-veg-war-stump-a` | 16.8x16x6 | uploaded | human | accent,burnt,stump,tree | Burnt stump A: a broken, blackened trunk stub about 0.9 m high with splinters.
- `env-veg-war-stump-b` | 11.9x9.2x9.4 | uploaded | human | accent,burnt,stump,tree | Burnt stump B: slimmer broken stub about 1.6 m high with a limb stub.
- `env-veg-war-stump-dwarf` | 16.4x19.6x6.8 | uploaded | dwarf | accent,burnt,dwarf,stump | Sooty mountain stump about 1.1 m, snow on the foot.
- `env-veg-war-stump-elf` | 15.6x12.9x6.3 | uploaded | elf | accent,burnt,elf,stump | Ashen silverleaf stump about 1 m.
- `env-veg-war-trampled-crops` | 13.9x11.5x1.7 | uploaded | human | accent,burnt,crops,ground | Rows of trampled, flattened crops (green-brown).
- `env-veg-war-trampled-crops-b` | 12.4x8.9x1.8 | uploaded | human | accent,burnt,crops,ground | Shorter rows of trampled crops.
- `env-veg-wildmix-a` | 11.7x13.6x2.7 | uploaded | human | flower,meadow,vegetation,wildmix | Wildflower meadow patch A: daisy, buttercup, bluebell and poppy plus blades.
- `env-veg-wildmix-b` | 11.7x11.7x2.7 | uploaded | human | flower,meadow,vegetation,wildmix | Wildflower meadow patch B: buttercup, daisy and poppy plus blades.
- `env-veg-willow` | 32.9x35.8x26.9 | placed | human | shoreline,tree,vegetation,willow | Weeping willow: leaning trunk, dome crown and hanging leaf curtains.

## rock

- `ENV-015` | 8.7x6.7x7.1 | built | - | environment-library-v2 | Ore and crystal vein
- `ENV-402` | 18.8x15.7x25.9 | built | orc | ashlands-kit | Ashlands volcanic rock spire cluster
- `env-ashlands-ash-boulder` | 19.1x16.1x8.1 | uploaded | orc | ash,ashlands,boulder | Ashlands ash boulder: a large faceted boulder with two satellites, ash-light...
- `env-ashlands-basalt-columns` | 29.4x32.2x24.2 | uploaded | orc | ashlands,basalt,columns | Ashlands basalt columns: cluster of 12 hexagonal columns (one tall, rings of...
- `env-ashlands-lava-crust-rock` | 21.7x16.7x4.4 | uploaded | orc | ashlands,crust,lava,rock | Ashlands lava-crust rock: broken dark crust plates; the glowing-lava crack ne...
- `env-ashlands-obsidian-shards` | 18.3x20.9x19.3 | uploaded | orc | ashlands,obsidian,shards | Ashlands obsidian shards: seven crooked glossy-black blades leaning out of a...
- `env-ashlands-obsidian-spire` | 40.2x44.8x117.5 | uploaded | orc | ashlands,obsidian,spire | Ashlands obsidian forge spire: a 31 m crooked obsidian needle on a basalt cra...
- `env-greenvale-rock-a` | 14.2x10x5.7 | built | human | greenvale,rock | Greenvale Greenvale Boulder: rounded mossy boulder with two small satellites;...
- `env-greenvale-rock-b` | 15.8x8.6x4.8 | built | human | greenvale,rock | Greenvale Greenvale Outcrop: flat layered outcrop: slab, capstone and a leani...
- `env-greenvale-rock-c` | 8.5x7.2x11.3 | built | human | greenvale,rock | Greenvale Greenvale Standing Stone: tall weathered standing stone with rubble...
- `env-greenvale-rock-d` | 9.3x6.3x1.5 | placed | human | greenvale,rock | Greenvale Greenvale Fieldstones: cluster of six small fieldstones for path ed...
- `env-greenvale-rock-e` | 22.1x13.2x8 | placed | human | greenvale,rock | Greenvale Greenvale Cliff Slab: large tilted cliff slab with a rubble block,...
- `env-greenvale-rock-f` | 10.1x7.9x5.9 | placed | human | greenvale,rock | Greenvale Greenvale Split Boulder: boulder split into two halves with a gap,...
- `env-greenvale-rock-g` | 16.8x5.6x0.9 | placed | human | greenvale,rock | Greenvale Greenvale Stepping Stones: four flat stepping stones in a gently cu...
- `env-surprise-dwa-collapsed-rubble` | 16.9x21.1x14.4 | uploaded | dwarf | collapsed,dwa,rubble,site | Collapsed mine mouth filled with rubble, broken timber and bent rail (DWA-01).
- `env-surprise-dwa-ore-outcrop` | 29x16.9x14.9 | uploaded | dwarf | dwa,ore,outcrop,site | Rock cluster with brass, copper and glowing amber crystal veins (DWA-06).
- `env-surprise-orc-obsidian-ring` | 39.3x35.3x17.1 | uploaded | orc | obsidian,orc,ring,site | Nine obsidian shards around a glowing core crystal on a basalt pedestal (ORC-...
- `env-veg-ember-crystal` | 6.6x6.5x4.7 | uploaded | orc | accent,crystal,ember,prop | Ember crystal cluster: orange, gold and amber crystals on a dark rock mound.
- `env-veg-ice-crystal-a` | 7x6.4x4.1 | uploaded | dwarf | accent,crystal,ice,prop | Ice crystal cluster A: pointed hexagonal crystals (pale ice blue and sky blue...
- `env-veg-ice-crystal-b` | 6.8x6.3x4.3 | uploaded | dwarf | accent,crystal,ice,prop | Ice crystal cluster B: pointed hexagonal crystals (sky blue, deep blue and ic...
- `env-veg-moonstone-crystal` | 6.3x6.5x4.4 | uploaded | elf | accent,crystal,moonstone,prop | Moonstone crystal cluster: cyan, violet and pink crystals on a mossy mound.
- `env-veg-snow-pile-a` | 19.6x14.3x3.5 | placed | dwarf | groundcover,pile,prop,snow | Snow pile A: three overlapping rounded drifts.
- `env-veg-snow-pile-b` | 19.2x13.9x3.3 | uploaded | dwarf | groundcover,pile,prop,snow | Snow pile B: three overlapping rounded drifts.

## terrain

- `ENV-001` | 14.3x16.1x7.1 | built | - | environment-library-v2 | Greenvale meadow tile
- `ENV-002` | 14.3x16.1x7.1 | built | - | environment-library-v2 | Ironpeak snow and scree tile
- `ENV-003` | 14.3x16.1x7.1 | built | - | environment-library-v2 | Shadowmarsh bog tile
- `ENV-004` | 14.3x16.1x7.1 | built | - | environment-library-v2 | Ashlands basalt tile
- `ENV-022` | 14.1x11.8x12.7 | built | - | environment-library-v2 | Greenvale cliff ledge
- `ENV-208` | 16x16x3.4 | built | elf | silverwood-kit | Silverwood forest floor tile. tile edges flat at 0.25 m
- `ENV-401` | 16x16x3.3 | built | orc | ashlands-kit | Ashlands lava river tile
- `env-ashlands-lava-bank` | 16.2x18x6.6 | built | orc | ashlands,bank,lava | Ashlands lava river segment, one 16-stud module: a 1.9 m crust channel with a...
- `env-ashlands-volcano-cone` | 114.8x114.4x60 | built | orc | ashlands,cone,landmark,volcano | Volcano cone landmark in nine modules with a lava gully and crater lake (bake...
- `env-ashlands-volcano-rim` | 50.6x31.3x17 | built | orc | ashlands,rim,volcano | Ashlands volcano crater-rim wall segment, 48 studs long: ash-grey outer slope...

## structure

- `ENV-006` | 16.1x5.7x6.9 | built | - | environment-library-v2 | River stone bridge
- `ENV-007` | 35.8x19.4x30.2 | built | - | environment-library-v2 | Fortified oak gatehouse
- `ENV-008` | 16.4x17x48.4 | built | - | environment-library-v2 | Round watchtower
- `ENV-009` | 16x5.4x21.5 | built | - | environment-library-v2 | Castle curtain wall
- `ENV-010` | 26.7x19.6x24.8 | built | - | environment-library-v2 | Greenvale timber cottage
- `ENV-011` | 12.7x6.1x10.6 | built | - | environment-library-v2,ruin | Overgrown ruin arch
- `ENV-012` | 9.3x7.5x9.2 | built | - | environment-library-v2 | Ancient rune shrine
- `ENV-013` | 24.1x18.9x17.4 | built | - | environment-library-v2 | Ironpeak mine entrance
- `ENV-017` | 8.1x6.9x11.7 | built | - | environment-library-v2 | Village stone well
- `ENV-018` | 12.6x12.6x22.2 | built | - | environment-library-v2 | Castle wall corner
- `ENV-019` | 17.5x9x24.3 | built | - | environment-library-v2 | Castle wall end cap
- `ENV-020` | 11.7x16.4x10.2 | built | - | environment-library-v2 | Castle stair flight
- `ENV-021` | 17.7x17.2x7.1 | built | - | environment-library-v2 | Forest path bend
- `ENV-023` | 14.3x0.9x6.5 | built | - | environment-library-v2 | Village split rail fence
- `ENV-024` | 26.9x37.2x33.6 | built | - | environment-library-v2 | Greenvale red barn
- `ENV-105` | 20.7x22.2x32.1 | built | human | greenvale-kit | Greenvale two-storey townhouse. Stone ground floor, jettied timber-frame uppe...
- `ENV-106` | 16x17.4x38.1 | built | human | greenvale-kit | Greenvale castle keep tower. Body exactly 4.48 m square; joins ENV-009 on +/-...
- `ENV-108` | 16x3.7x3 | built | human | greenvale-kit | Greenvale low fieldstone wall segment. Dry fieldstone wall, 1 module along X,...
- `ENV-110` | 19.8x18x17.2 | built | human | greenvale-kit | Greenvale stone mill with water wheel. Small stone mill, red roof, undershot...
- `ENV-202` | 16.4x17.7x34.6 | built | elf | silverwood-kit | Silverwood treehouse hut. deck top at 4.48 m; railing gaps +X/-X for bridges,...
- `ENV-203` | 16.1x6.6x5.7 | built | elf | silverwood-kit | Silverwood rope bridge segment. 1 module along X; origin at deck underside ce...
- `ENV-204` | 15x12.5x22 | built | elf | silverwood-kit | Silverwood spiral trunk stair. pivot on the trunk axis (grid-cell centre), so...
- `ENV-205` | 16.6x4.2x22.7 | built | elf | silverwood-kit | Silverwood moon temple arch
- `ENV-209` | 20.7x7.3x22.2 | built | elf | silverwood-kit | Silverwood elven gate
- `ENV-301` | 48x20.5x39.6 | built | dwarf | ironpeak-kit | Ironpeak mountain fortress front
- `ENV-302` | 16.1x5x20.5 | built | dwarf | ironpeak-kit | Ironpeak great hall door
- `ENV-307` | 16x16x10.3 | built | dwarf | ironpeak-kit | Ironpeak carved stone stair
- `ENV-309` | 13.9x5.1x13.1 | built | dwarf | ironpeak-kit | Ironpeak mine timber support frame
- `ENV-403` | 16.2x9.5x13.7 | built | orc | ashlands-kit | Ashlands orc palisade segment
- `ENV-404` | 31.8x8.7x30.9 | built | orc | ashlands-kit | Ashlands bone gate
- `ENV-405` | 47.9x17.1x29.8 | built | orc | ashlands-kit | Ashlands underground fortress cave mouth
- `ENV-408` | 17.3x20.4x15.2 | built | orc | ashlands-kit | Ashlands hide tent orc hut
- `ENV-409` | 46.1x40.7x32.1 | built | orc | ashlands-kit | Ashlands dragon cave entrance
- `env-ashlands-bone-spike-fence` | 16x3.9x8.8 | uploaded | orc | ashlands,bone,fence,spike | Ashlands bone and spike fence, one 16-stud module: charred posts with skulls,...
- `env-ashlands-hide-tent` | 14.3x14.3x12.7 | uploaded | orc | ashlands,hide,tent | Ashlands orc hide tent: a conical red hide tent (about 4 m across, 2.6 m high...
- `env-ashlands-war-gate` | 148.3x32x54.9 | uploaded | orc | ashlands,gate,war | Ashlands orc war gate: asymmetric battered basalt towers with a spiked log li...
- `env-greenvale-abbey-crypt` | 16x16.3x10.6 | uploaded | human | abbey,crypt,greenvale,ruin | Walkable half-ruined crypt chamber on one 16-stud cell with a doorway (5 x 7...
- `env-greenvale-abbey-roof` | 16x35.2x22.7 | uploaded | human | abbey,greenvale,roof,ruin | Roof remnant for one Sunken Abbey nave bay: two oak trusses, slate patches, b...
- `env-greenvale-crownkeep-corner-tower` | 31.7x31.9x62.9 | uploaded | human | corner,crownkeep,greenvale,tower | Crownkeep corner tower with two wall stubs and a leaning conical roof.
- `env-greenvale-crownkeep-corner-tower-b` | 33.6x33.7x47.2 | uploaded | human | corner,crownkeep,greenvale,tower | Crownkeep corner tower variant b: roofless, partly collapsed crenellated top...
- `env-greenvale-crownkeep-distant` | 110.7x110.7x61.4 | uploaded | human | crownkeep,distant,greenvale | Crownkeep distant vista version: whole 7x7-cell castle as 9 low-poly single-m...
- `env-greenvale-crownkeep-gatehouse` | 49.9x29.3x58.1 | uploaded | human | crownkeep,gatehouse,greenvale | Crownkeep gatehouse: flanking towers, arched passage along Y, portcullis.
- `env-greenvale-crownkeep-keep` | 47.2x49.1x62.9 | uploaded | human | crownkeep,greenvale,keep | Crownkeep keep: battered square tower keep with turrets, forebuilding and sta...
- `env-greenvale-crownkeep-rampart-stair` | 47.6x10.7x31.1 | uploaded | human | crownkeep,greenvale,rampart,stair | Crownkeep rampart stair: one straight flight up to the wall walk.
- `env-greenvale-crownkeep-wall-breach` | 48x16.8x31.4 | uploaded | human | breach,crownkeep,greenvale,wall | Crownkeep wall with a collapsed section, 3 grid cells long, ends compatible w...
- `env-greenvale-crownkeep-wall-straight` | 48x13.4x31.7 | uploaded | human | crownkeep,greenvale,straight,wall | Crownkeep straight curtain wall, 3 grid cells long, walk at 7.0 m with crenel...
- `env-greenvale-fence-broken` | 15.8x2.3x4.4 | placed | human | broken,fence,greenvale | Greenvale damaged picket fence: missing and leaning pickets, a hanging rail a...
- `env-greenvale-fence-rail` | 16x0.8x3.9 | placed | human | fence,greenvale,rail | Greenvale post-and-rail pasture fence, one 16-stud module with a diagonal bra...
- `env-greenvale-fence-wood` | 16x1x4.9 | placed | human | fence,greenvale,wood | Greenvale wooden picket fence, one 16-stud module, snaps end to end; LOD0/1/2...
- `env-greenvale-house-walkable` | ?x?x? | placed (no spec) | human | greenvale,house,walkable | Walkable Greenvale house prototype (6 visual modules, separate collision model)
- `env-greenvale-kingsbridge` | 176.2x56.3x28.3 | placed | human | greenvale,kingsbridge | Kingsbridge: modular stone arch bridge (approach ramps, 2-module segmental ar...
- `env-greenvale-sunken-abbey` | 71.5x48x41.5 | placed | human | abbey,greenvale,ruin,sunken | Sunken Abbey: overgrown ruined abbey nave: ruined west gable wall with tracer...
- `env-greenvale-wall-ruin` | 15.9x3.7x4.4 | placed | human | greenvale,ruin,wall | Greenvale ruined stone wall remnant, one 16-stud module, three courses that b...
- `env-greenvale-willowmill` | 82.2x52.2x32.1 | placed | human | greenvale,willowmill | Willowmill: timber-frame water mill (millhouse, static overshot wheel, headra...
- `env-surprise-dwa-chain-lift` | 21.4x17.9x30.5 | uploaded | dwarf | chain,dwa,lift,site | Timber winch frame with chain-hung platform, stone pit rim, ore crates (wheel...
- `env-surprise-dwa-chasm-bridge` | 15x62.9x11.2 | uploaded | dwarf | bridge,chasm,dwa,site | Rail-less arched stone slab bridge, 16 m, with abutments and edge runes.
- `env-surprise-dwa-chasm-bridge-broken` | 15x62.9x12 | uploaded | dwarf | bridge,broken,chasm,dwa | Broken variant of the stone bridge: two spans missing, one tilted, fallen blo...
- `env-surprise-dwa-cliff-facade` | 58.4x32.9x49.1 | uploaded | dwarf | cliff,dwa,facade,site | Three-tier carved fortress facade with parapets, slit windows lit by forge gl...
- `env-surprise-dwa-cliff-hut` | 24.3x20.7x29.4 | uploaded | dwarf | cliff,dwa,hut,site | Slate hut on a rock ledge with stilted balcony, chimney and snow roof (DWA-04).
- `env-surprise-dwa-forge-furnace` | 26.4x21.8x22.9 | uploaded | dwarf | dwa,forge,furnace,site | Furnace with glowing mouth and flue into the rock, lava channel, anvils, bell...
- `env-surprise-dwa-forge-ruin` | 26.1x24.9x14.5 | uploaded | dwarf | dwa,forge,ruin,site | Ruined forge: broken slate walls, tall chimney, hearth, anvil, bellows and qu...
- `env-surprise-dwa-frozen-wreck` | 33.4x51.4x16.4 | uploaded | dwarf | dwa,frozen,site,surprise | Ice-locked timber longship: ribs, keel, strakes, prow post, mast stump, shiel...
- `env-surprise-dwa-gate-portal` | 34.3x25x52 | uploaded | dwarf | dwa,gate,portal,site | Monumental dwarven gate: two pylons, stepped lintel, ajar stone doors, rune b...
- `env-surprise-dwa-gate-recess` | 58.6x44.6x42.9 | uploaded | dwarf | dwa,gate,recess,site | Funnel of carved cliff walls narrowing to a gate, stepped forecourt and rune...
- `env-surprise-dwa-hall-column` | 10x10x35.5 | uploaded | dwarf | column,dwa,hall,site | Stone hall column (1:6) with bronze bands, rune accents, capital and abacus.
- `env-surprise-dwa-hall-corner` | 15.9x17x17.3 | uploaded | dwarf | corner,dwa,hall,site | Two stone walls meeting at a corner pier with rune dashes, a wall brazier and...
- `env-surprise-dwa-hall-wall` | 44.3x5.7x33.9 | uploaded | dwarf | dwa,hall,site,surprise | Hall wall segment with four piers, three arched bays, flame torches and a run...
- `env-surprise-dwa-ice-cave-mouth` | 32.8x24.2x27.2 | uploaded | dwarf | cave,dwa,ice,mouth | Frozen cave arch with icicles, ice crystals, snow drift and boulder (DWA-07/08).
- `env-surprise-dwa-king-statue` | 22.5x27.3x40 | uploaded | dwarf | dwa,king,site,statue | Colossal seated king statue (11 m seated) with axes, runed beard and throne (...
- `env-surprise-dwa-mine-shaft-entrance` | 39.5x37.4x27.4 | uploaded | dwarf | dwa,entrance,mine,shaft | Timber-framed mine mouth in a rock face with rails, sleepers, lantern and sig...
- `env-surprise-dwa-rock-stair` | 17.9x37.3x14.1 | uploaded | dwarf | dwa,rock,site,stair | Fourteen-step carved stair with rune risers, side walls and landing.
- `env-surprise-dwa-switchback-landing` | 34.3x48.2x11.8 | uploaded | dwarf | dwa,landing,site,surprise | Parapeted stone landing joining two opposed stair flights, with rune dashes a...
- `env-surprise-dwa-terrace-ledge` | 45x23.2x18.2 | uploaded | dwarf | dwa,ledge,site,surprise | Two-step carved terrace with crenellated parapets, end stairs, runes and a br...
- `env-surprise-dwa-vault-door` | 28.2x18.9x26.7 | uploaded | dwarf | door,dwa,site,surprise | Stone vault door in a stepped frame with rune bands and three bronze lock pla...
- `env-surprise-elf-canopy-platform` | 33.6x33.9x42.9 | uploaded | elf | canopy,elf,platform,site | Tree trunk with a round timber deck 8 m up, rope ladder, rail and leaf awning...
- `env-surprise-elf-crystal-vault-door` | 24.7x17.6x24.6 | uploaded | elf | crystal,door,elf,site | Round stone vault door in a cliff face with three crystal sockets (ELF-04).
- `env-surprise-elf-glow-cave-mouth` | 38.3x31.2x23.5 | uploaded | elf | cave,elf,glow,mouth | Cliff arch with crystal clusters and moss cap (ELF-03/09).
- `env-surprise-elf-hollow-tree-door` | 28.6x30.1x42.1 | uploaded | elf | door,elf,hollow,site | Giant hollow trunk with carved glowing door slit, roots, spiral carvings and...
- `env-surprise-elf-moon-shrine` | 23.8x22.4x22 | uploaded | elf | elf,moon,shrine,site | Pool with moon arch, crescent, altar gem and rim stones (ELF-05).
- `env-surprise-elf-root-portal` | 24.7x26x16.9 | uploaded | elf | elf,portal,root,site | Two roots forming an arch with a glowing portal disc (ELF-07).
- `env-surprise-elf-rope-bridge` | 6.9x54.7x10.7 | uploaded | elf | bridge,elf,rope,site | 15 m sagging plank bridge with end posts and rope rails (ELF-02).
- `env-surprise-elf-ruined-moon-arch` | 22.1x19.1x27.4 | uploaded | elf | arch,elf,moon,ruined | Broken moon arch with fallen blocks and two mirror plinths with gems (ELF-08).
- `env-surprise-hum-bandit-tent` | 12.7x15.7x8.1 | uploaded | human | bandit,enterable,hum,hum-10 | Ridge tent in thatch-brown and red cloth with bedroll, crate and lamp (bandit...
- `env-surprise-hum-bandit-watch` | 20.7x20.6x21.6 | uploaded | human | bandit,hum,hum-10,site | Timber watch platform with ladder, awning and palisade stubs (HUM-10).
- `env-surprise-hum-cellar-hatch` | 22.8x12.1x6.8 | uploaded | human | cellar,hatch,hum,hum-08 | Bulkhead cellar doors on a brick plinth, barrels and haystack as cover (HUM-08).
- `env-surprise-hum-crypt-entrance` | 29.4x39.6x12.3 | uploaded | human | crypt,entrance,hum,hum-03 | Grass barrow mound with stone facade, sealed wooden door, lintel and flank st...
- `env-surprise-hum-far-chapel-hill` | 47x39.2x34.4 | uploaded | human | chapel,far,far-lod,hill | Far-LOD horizon silhouette of a ruined chapel with bell gable on a grassy hil...
- `env-surprise-hum-far-village` | 57.1x55.8x33.6 | uploaded | human | far,far-lod,hum,surprise | Far-LOD horizon silhouette of a village: eight houses, a chapel with spire, w...
- `env-surprise-hum-hermit-hut` | 20.7x19x18 | uploaded | human | enterable,hermit,hum,hum-07 | Enterable one-room plaster hut with thatch roof, chimney, herb rack and log p...
- `env-surprise-hum-inn-house` | 31.3x28.1x22.2 | uploaded | human | enterable,house,hum,hum-interior | Plaster inn with double door, eight windows, sign and lantern; large room for...
- `env-surprise-hum-old-well` | 14.6x14.4x15.4 | uploaded | human | hum,hum-09,old,site | Stone well ring with timber frame, winch, bucket and tiled roof (HUM-09).
- `env-surprise-hum-ruin-chapel` | 25.9x37.9x25.3 | uploaded | human | chapel,hum,hum-01,ruin | Ruined chapel shell with bell gable, round-headed door arch, broken nave wall...
- `env-surprise-hum-rune-dais` | 18.5x18.5x6.3 | uploaded | human | dais,hum,hum-06,rune | Octagonal stone dais with glowing rune ring and three pedestal crystals (HUM-...
- `env-surprise-hum-shipwreck` | 23x58.1x18.4 | uploaded | human | hum,hum-05,shipwreck,site | Beached hulk: ribs, partial planking, keel, mast stump, torn sail, cargo (HUM...
- `env-surprise-hum-smithy-house` | 24.2x26.1x18.6 | uploaded | human | enterable,house,hum,hum-interior | Stone smithy with wide double door, windows, big chimney and a front awning:...
- `env-surprise-hum-standing-stones` | 37.7x38.3x12.4 | uploaded | human | hum,hum-06,site,standing | Ring of seven menhirs with one lintel pair and a centre slab (HUM-06).
- `env-surprise-hum-wayshrine` | 8.4x7x9.6 | uploaded | human | hum,hum-02,site,surprise | Small roadside votive shrine with niche, candle bowl and tiled roof (HUM-01/02).
- `env-surprise-orc-ash-cave-mouth` | 46.7x29.4x24.5 | uploaded | orc | ash,cave,mouth,orc | Basalt cliff with tusk-and-jaw gate around a glowing cave mouth and a geyser...
- `env-surprise-orc-iron-gate` | 62.6x19.8x39.9 | uploaded | orc | gate,iron,orc,site | Isengard-style gate: two basalt towers with spikes, lintel with skull, spiked...
- `env-surprise-orc-raider-tent` | 26.2x24.2x15.4 | uploaded | orc | orc,raider,site,surprise | Hide tent with crates, barrel, spear rack and fire ring (ORC-05).
- `env-surprise-orc-scaffold-lift` | 17.9x14.3x39.3 | uploaded | orc | lift,orc,scaffold,site | Timber scaffold with wheel-and-chain lift platform, banner and stone footing.
- `env-surprise-orc-spiked-tower` | 29.8x30.6x57.6 | uploaded | orc | orc,site,spiked,surprise | Tapering basalt tower with iron bands, radiating spikes, toothed spiked crown...

## prop

- `ENV-014` | 4x2.5x2.9 | built | - | environment-library-v2 | Treasure chest
- `ENV-026` | 9.3x7.2x4.5 | built | - | environment-library-v2 | Barrels and trade crate
- `ENV-027` | 11.9x5x6.5 | built | - | environment-library-v2 | Handcart transport prop
- `ENV-028` | 9.6x4.9x6.4 | built | - | environment-library-v2 | Crafting workbench
- `ENV-029` | 4.4x3.2x3.9 | built | - | environment-library-v2 | Dwarven blacksmith anvil
- `ENV-030` | 2.6x1.8x8.6 | built | - | environment-library-v2 | Village lantern post
- `ENV-031` | 7x6.8x7.1 | built | - | environment-library-v2 | Campfire cooking station
- `ENV-032` | 5.2x5.4x6.8 | built | - | environment-library-v2 | Alchemy cauldron
- `ENV-034` | 6.5x6.7x13.2 | built | - | environment-library-v2 | Forgotten knight statue
- `ENV-035` | 12x6.2x7.9 | built | - | environment-library-v2 | Abandoned broken wagon
- `ENV-103` | 15.2x7.9x9.1 | built | human | greenvale-kit | Greenvale market stall. Striped blue/cream awning, plank counter, produce, cr...
- `ENV-104` | 4.9x3x14.2 | built | human | greenvale-kit | Greenvale lion banner standard. Blue banner with brass lion crest on a pole a...
- `ENV-109` | 6.8x5.7x10.1 | built | human | greenvale-kit | Greenvale signpost with three arms. Oak post with three arrow arms (blue band...
- `ENV-207` | 5x2.9x10.7 | built | elf | silverwood-kit | Silverwood hanging lantern. lantern hangs from a living-wood crook post; pivo...
- `ENV-303` | 3.8x3.8x9.2 | built | dwarf | ironpeak-kit | Ironpeak rune brazier
- `ENV-304` | 6.9x16x1.5 | built | dwarf | ironpeak-kit | Ironpeak mine rail segment
- `ENV-305` | 4.4x6.5x5.3 | built | dwarf | ironpeak-kit | Ironpeak mine cart with ore
- `ENV-306` | 15.3x9.5x16.9 | built | dwarf | ironpeak-kit | Ironpeak forge
- `ENV-310` | 6.8x6.8x15.6 | built | dwarf | ironpeak-kit | Ironpeak dwarven king statue pillar
- `ENV-406` | 9.3x4.2x18.9 | built | orc | ashlands-kit | Ashlands spiked banner post
- `ENV-407` | 5.2x6.2x5.7 | built | orc | ashlands-kit | Ashlands war drum on a stand
- `ITEM-001` | 0.8x0.8x1.2 | built | - | environment-library-v2,item | Minor healing potion
- `ITEM-002` | 1x0.2x1.4 | built | - | environment-library-v2,item | Silver moonstone amulet
- `ITEM-003` | 1.5x1.4x1.1 | built | - | environment-library-v2,item | Wilderness ration bundle
- `env-ashlands-banner-post` | 15x6x19.1 | uploaded | orc | ashlands,banner,post | Ashlands banner post: a tall charred pole with an iron crossbar, a red war ba...
- `env-ashlands-pyre` | 15.9x16.1x12.3 | built | orc | ashlands,camp,pyre | Orc pyre: cross-hatched charred logs over an ember bed with a skull post, unlit
- `env-ashlands-war-drum` | 7.6x7.8x6 | uploaded | orc | ashlands,drum,war | Ashlands orc war drum: a charred wood drum with a red hide skin, iron bands,...
- `env-surprise-dwa-barrel` | 3.6x3.5x3.7 | uploaded | dwarf | barrel,dwa,interior-prop,surprise | Iron-hooped ale barrel with a brass hoop: loot container 'barrel', tier low.
- `env-surprise-dwa-bunk` | 5.4x8.2x7.1 | uploaded | dwarf | bunk,dwa,interior-prop,surprise | Two-tier timber bunk on a stone footing with leather bedding (barracks prop).
- `env-surprise-dwa-great-throne` | 28.9x22.9x19.6 | uploaded | dwarf | dwa,great,site,surprise | Stone throne on a three-step dais with pillars, banners, braziers and rune da...
- `env-surprise-dwa-hall-table` | 28.6x12.5x5.9 | uploaded | dwarf | dwa,hall,site,surprise | Eight-metre stone feast table with benches, tankards, platter and runner cloth.
- `env-surprise-dwa-kitchen-hearth` | 10.7x9.5x13.4 | uploaded | dwarf | dwa,hearth,interior-prop,kitchen | Stone hearth with hood and chimney, spit rod, cauldron, prep table with pots...
- `env-surprise-dwa-mine-cart` | 5x23x5.4 | uploaded | dwarf | cart,dwa,mine,site | Timber ore cart with iron straps and brass ore on a wooden rail section with...
- `env-surprise-dwa-ore-crates` | 9.1x4x4.8 | uploaded | dwarf | crates,dwa,interior-prop,ore | Stack of iron-strapped ore crates with ore and a sack.
- `env-surprise-dwa-rune-chest` | 4.3x2.8x3.5 | uploaded | dwarf | chest,dwa,interior-prop,rune | Iron-banded stone chest with rune locks (rare loot container).
- `env-surprise-dwa-rune-stone` | 18.3x17.2x20.4 | uploaded | dwarf | dwa,rune,site,stone | Tall monolith with three glowing rune panels, base ring and plinths (DWA-03).
- `env-surprise-dwa-tool-locker` | 7x2.8x7.5 | uploaded | dwarf | dwa,interior-prop,locker,surprise | Iron locker with slate doors, brass bands, rune dash and a pick on the wall:...
- `env-surprise-dwa-vault-hoard` | 28.6x28.6x17 | uploaded | dwarf | dwa,hoard,site,surprise | Sunken vault floor with coin heaps, gilded pillars, chests and rune gems (gol...
- `env-surprise-dwa-vent-face` | 21.1x13.7x37.3 | uploaded | dwarf | dwa,face,site,surprise | Rock face with a vent hood cut into it, soot streaks, ember glow and rune das...
- `env-surprise-dwa-weapon-rack` | 7.9x1.1x6.8 | uploaded | dwarf | dwa,interior-prop,rack,surprise | Timber rack with axes, hammers and a bronze shield.
- `env-surprise-elf-carved-chest` | 3.9x2.7x3.3 | uploaded | elf | carved,chest,elf,interior-prop | Silver-wood chest with leaf-gold bands, moonstone lock and root feet: loot co...
- `env-surprise-elf-leaf-shelf` | 6.4x1.4x7.1 | uploaded | elf | elf,interior-prop,leaf,shelf | Three-level shelf with jars, scrolls, books and a moon glow: loot container '...
- `env-surprise-elf-root-table` | 12.3x7.2x4 | uploaded | elf | elf,interior-prop,root,surprise | Round table on four living-root legs with bowls, a moonstone lantern and stum...
- `env-surprise-elf-spirit-totem` | 18.4x17.4x20.4 | uploaded | elf | elf,site,spirit,surprise | Stag statue on an octagonal plinth with ring stones and glow stone (ELF-07).
- `env-surprise-elf-talan-bed` | 7.9x7.9x9.6 | uploaded | elf | bed,elf,interior-prop,surprise | Round moss bed on a wooden dais under a drape canopy with a moon lamp (talan...
- `env-surprise-hum-barrel` | 3.4x3.3x3.9 | uploaded | human | barrel,hum,interior,loot-container | Hooped oak barrel with lid and ladle: loot container variant 'barrel', tier low.
- `env-surprise-hum-captain-desk` | 9.9x8.3x4.5 | uploaded | human | captain,desk,hum,interior | Desk with chart, quill, spyglass and lamp, chair and sea chest (wreck captain...
- `env-surprise-hum-cottage-bed` | 4.6x9.5x4.1 | uploaded | human | bed,cottage,hum,interior | Plain timber bed with straw tick, blanket, pillow and chest at the foot (cott...
- `env-surprise-hum-cottage-hearth` | 11.4x6.3x15.8 | uploaded | human | cottage,hearth,hum,interior | Stone hearth with mantel, chimney breast, crane and pot, stool and broom: cot...
- `env-surprise-hum-cottage-shelf` | 5x1.4x7.3 | uploaded | human | cottage,hum,interior,prop | Four-shelf wall unit with jars, books, a crock and a sack (cottage/study dres...
- `env-surprise-hum-cottage-table` | 6.1x6.2x3.8 | uploaded | human | cottage,hum,interior,prop | Plank table, two benches, bowl, loaf and candle (cottage/inn dining prop).
- `env-surprise-hum-crate-stack` | 7.2x4x4.7 | uploaded | human | crate,hum,interior,loot-container | Strapped crates and two sacks: loot container variant 'crate', tier low-mid.
- `env-surprise-hum-giant-ribcage` | 28.9x55.1x17.2 | uploaded | human | giant,hum,hum-04,ribcage | Giant skeleton: skull, spine and eight pairs of arched ribs, scattered verteb...
- `env-surprise-hum-hermit-cauldron` | 7.5x7.8x6.9 | uploaded | human | cauldron,hermit,hum,interior | Fire ring with tripod and cauldron plus a herb drying rack (hermit hut, HUM-0...
- `env-surprise-hum-inn-bar` | 13.6x10.2x7.1 | uploaded | human | bar,hum,inn,interior | Inn counter with kegs, tankards, stools, lamp and sign board (inn focal prop).
- `env-surprise-hum-ornate-chest` | 4.8x3x3.7 | uploaded | human | chest,hum,interior,ornate | Oak chest with brass bands, lock and corners (noble manor container).
- `env-surprise-hum-prisoner-cage` | 7.1x7.2x7.8 | uploaded | human | cage,hum,hum-10,prisoner | Iron-barred cage with straw, bucket and a brass lock (bandit camp variant B,...
- `env-surprise-hum-reliquary` | 4.3x3.1x7.7 | uploaded | human | hum,interior,prop,reliquary | Stone-based chapel reliquary with brass-roofed shrine box, candles and donati...
- `env-surprise-hum-sarcophagus` | 7.1x9.2x3.9 | uploaded | human | hum,interior,prop,sarcophagus | Stone coffin on a plinth with a carved cross lid, grave candle and rubble (ba...
- `env-surprise-hum-smithy-anvil` | 12.1x8.6x12.7 | uploaded | human | anvil,hum,interior,prop | Anvil on a stump, brick forge with hood and flue, bellows, quench barrel, ton...
- `env-surprise-hum-tavern-table` | 8.3x9x3.6 | uploaded | human | hum,interior,prop,surprise | Round pedestal table, three stools, tankards and a lantern (inn dining prop).
- `env-surprise-hum-wardrobe` | 7.3x3.5x8.9 | uploaded | human | hum,interior,prop,surprise | Farmhouse wardrobe with moulding, handles and hanging cloth.
- `env-surprise-orc-armoury-rack` | 9.7x1.7x8.6 | uploaded | orc | armoury,interior-prop,orc,rack | Crooked timber rack with notched rusted blades, a club, a shield and a skull:...
- `env-surprise-orc-barrel` | 3.6x3.5x3.7 | uploaded | orc | barrel,interior-prop,orc,surprise | Blackened barrel with iron hoops and a pitch drip: loot container 'barrel', t...
- `env-surprise-orc-bone-pit` | 32.9x34.9x15.8 | uploaded | orc | bone,orc,pit,site | Pit with rib arches, skulls, plank ramp and blood stain (ORC-04).
- `env-surprise-orc-burnt-wagon` | 17.9x29.9x9 | uploaded | orc | burnt,orc,site,surprise | Charred wagon with broken wheels, crates and ash piles (ORC-06).
- `env-surprise-orc-catapult` | 10.7x22.7x20.7 | uploaded | orc | catapult,orc,site,surprise | Crude timber catapult on wheels with winch, bucket and boulders.
- `env-surprise-orc-fire-altar` | 21.7x20.2x10.8 | uploaded | orc | altar,fire,orc,site | Basalt altar with brazier, four skull pillars and blood ring (ORC-01/08).
- `env-surprise-orc-forge-pit` | 23.6x19.1x9.3 | uploaded | orc | forge,orc,pit,site | Crude open forge: coal pit, hide bellows, anvil on a stump, quench barrel and...
- `env-surprise-orc-giant-skull` | 34.3x31x25.6 | uploaded | orc | giant,orc,site,skull | Half-buried giant skull with glowing eye sockets, jaw and teeth (ORC-02C).
- `env-surprise-orc-gibbet-cage` | 15.4x8.4x19.9 | uploaded | orc | cage,gibbet,orc,site | Gibbet post with hanging cage, skull and bone scatter (ORC-06/05).
- `env-surprise-orc-loot-chest` | 4.6x3x3.1 | uploaded | orc | chest,interior-prop,loot,orc | Crude timber chest wrapped in hide with iron straps and a bone latch: loot co...
- `env-surprise-orc-prison-cage` | 10.7x10.7x15.7 | uploaded | orc | cage,orc,prison,site | Square iron-bar cage with spiked roof, chain, bones and skull.
- `env-surprise-orc-siege-ram` | 11.4x35.4x13.9 | uploaded | orc | orc,ram,siege,site | Wheeled timber ram with hide roof and horned iron cap.
- `env-surprise-orc-skull-totem` | 14.4x13.2x23.8 | uploaded | orc | orc,site,skull,surprise | Pole of four horned skulls with crossbar banner, cairn base and skull heap (O...
- `env-surprise-orc-war-brazier` | 8.9x9x11.7 | uploaded | orc | brazier,interior-prop,orc,surprise | Spiked iron tripod brazier with flames and skulls (co-op extraction brazier).
- `env-surprise-orc-war-table` | 12.5x5.4x3.7 | uploaded | orc | interior-prop,orc,surprise,table | Rough table with a hide map, daggers, a skull cup and a candle stub, flanked...

## weapon

- `GEAR-001` | 1.5x0.3x4.5 | built | human | environment-library-v2,gear,weapon | Human longsword
- `GEAR-002` | 0.7x0.2x5.3 | built | elf | environment-library-v2,gear,weapon | Elven yew recurve bow
- `GEAR-003` | 1.7x0.7x5.2 | built | dwarf | environment-library-v2,gear,weapon | Dwarven rune warhammer
- `GEAR-004` | 1.2x0.4x4.5 | built | orc | environment-library-v2,gear,weapon | Orc iron cleaver
- `GEAR-005` | 3.1x1x3.1 | built | human | environment-library-v2,gear,weapon | Human heraldic round shield
- `GEAR-006` | 2.5x0.7x3.9 | built | human | environment-library-v2,gear,weapon | Human hunting crossbow
- `GEAR-007` | 0.6x0.6x7.1 | built | - | environment-library-v2,gear,weapon | Arcane amethyst staff
- `GEAR-008` | 1x0.1x1.8 | built | elf | environment-library-v2,gear,weapon | Paired elven daggers
- `eldoria-weapon-arming-sword-v3` | 0.1x3.7x0.6 | built | human | arming,human,sword,weapon | Arming sword v3
- `eldoria-weapon-bastard-sword-v3` | 0.1x4.3x0.8 | built | human | bastard,human,sword,weapon | Bastard sword v3
- `eldoria-weapon-bow-bandit-shortbow-v1` | 0.2x0.7x4 | built | - | bandit,bow,shortbow,weapon | Bandit short bow v1
- `eldoria-weapon-bow-elf-yewrecurve-v1` | 0.2x0.7x5 | built | elf | bow,elf,weapon,yewrecurve | Elven yew recurve bow v1
- `eldoria-weapon-cleaver-v3` | 0.5x4.5x1.2 | built | orc | cleaver,weapon | Orc iron cleaver v3
- `eldoria-weapon-crossbow-human-hunting-v1` | 2.1x0.5x3 | built | human | crossbow,human,hunting,weapon | Human hunting crossbow v1
- `eldoria-weapon-dagger-bandit-boot-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | - | bandit,boot,dagger,weapon | Bandit boot knife
- `eldoria-weapon-dagger-bandit-short-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | - | bandit,dagger,short,weapon | Bandit short working knife
- `eldoria-weapon-dagger-bandit-stiletto-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | - | bandit,dagger,stiletto,weapon | Bandit stiletto
- `eldoria-weapon-dagger-bandit-v1` | ?x?x? | uploaded (no spec) | - | bandit,dagger,weapon | Bandit dagger
- `eldoria-weapon-dagger-dwarf-chisel-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | dwarf | chisel,dagger,dwarf,weapon | Dwarf chisel dagger
- `eldoria-weapon-dagger-dwarf-mining-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | dwarf | dagger,dwarf,mining,weapon | Dwarf mining knife
- `eldoria-weapon-dagger-dwarf-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | dwarf | dagger,dwarf,weapon | Dwarf rune dagger
- `eldoria-weapon-dagger-elf-stiletto-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | elf | dagger,elf,stiletto,weapon | Elf silk stiletto
- `eldoria-weapon-dagger-elf-thorn-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | elf | dagger,elf,thorn,weapon | Elf thorn knife
- `eldoria-weapon-dagger-elf-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | elf | dagger,elf,weapon | Elf leaf dagger
- `eldoria-weapon-dagger-goblin-hook-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | - | dagger,goblin,hook,weapon | Goblin hook knife
- `eldoria-weapon-dagger-goblin-shiv-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | - | dagger,goblin,shiv,weapon | Goblin rusty shiv
- `eldoria-weapon-dagger-goblin-v1` | ?x?x? | uploaded (no spec) | - | dagger,goblin,weapon | Goblin dagger
- `eldoria-weapon-dagger-human-short-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | human | dagger,human,short,weapon | Human short baselard dagger
- `eldoria-weapon-dagger-human-throwing-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | human | dagger,human,throwing,weapon | Human throwing knife
- `eldoria-weapon-dagger-human-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | human | dagger,human,weapon | Human baselard dagger
- `eldoria-weapon-dagger-orc-bone-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | orc | bone,dagger,orc,weapon | Orc bone knife
- `eldoria-weapon-dagger-orc-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | orc | dagger,orc,weapon | Orc jagged dirk
- `eldoria-weapon-dagger-tusk-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | orc | dagger,orc,tusk,weapon | Tusk dagger
- `eldoria-weapon-dagger-undead-v1` | ?x?x? | built (built on branch claude/model-dagger-8f252a, unmerged) | - | dagger,undead,weapon | Undead grave dagger
- `eldoria-weapon-dwarf-bearded-axe-v3` | 0.1x3.7x0.9 | built | dwarf | axe,bearded,dwarf,weapon | Dwarf bearded axe v3
- `eldoria-weapon-dwarf-broadsword-v3` | 0.1x3.3x0.6 | built | dwarf | broadsword,dwarf,sword,weapon | Dwarf broad sword v3
- `eldoria-weapon-dwarf-shortsword-v3` | 0.2x2.9x0.5 | built | dwarf | dwarf,shortsword,sword,weapon | Dwarf short sword v3
- `eldoria-weapon-elven-shortsword-v3` | 0.1x3.1x0.5 | built | elf | elf,shortsword,sword,weapon | Elven shortsword v3
- `eldoria-weapon-goblin-rusty-shortsword-v3` | 0.1x2.4x0.4 | built | - | goblin,rusty,shortsword,sword | Goblin rusty shortsword v3
- `eldoria-weapon-goblin-scrap-sword-v3` | 0.2x2.6x0.4 | built | - | goblin,scrap,sword,weapon | Goblin scrap sword v3
- `eldoria-weapon-hammer-bandit-mace-v1` | ?x?x? | uploaded (no spec) | - | bandit,hammer,mace,weapon | Bandit mace
- `eldoria-weapon-hammer-dwarf-greathammer-v1` | ?x?x? | built (built on branch claude/model-hammer-a63811, unmerged) | dwarf | dwarf,greathammer,hammer,weapon | Dwarf greathammer
- `eldoria-weapon-hammer-elf-oakmace-v1` | ?x?x? | built (built on branch claude/model-hammer-a63811, unmerged) | elf | elf,hammer,oakmace,weapon | Elf oak mace
- `eldoria-weapon-hammer-goblin-clubhammer-v1` | ?x?x? | uploaded (no spec) | - | clubhammer,goblin,hammer,weapon | Goblin clubhammer
- `eldoria-weapon-hammer-human-flangedmace-v1` | ?x?x? | built (built on branch claude/model-hammer-a63811, unmerged) | human | flangedmace,hammer,human,weapon | Human flanged mace
- `eldoria-weapon-hammer-human-warhammer-v1` | ?x?x? | built (built on branch claude/model-hammer-a63811, unmerged) | human | hammer,human,warhammer,weapon | Human warhammer
- `eldoria-weapon-hammer-orc-maul-v1` | ?x?x? | built (built on branch claude/model-hammer-a63811, unmerged) | orc | hammer,maul,orc,weapon | Orc maul
- `eldoria-weapon-hammer-undead-gravemaul-v1` | ?x?x? | uploaded (no spec) | - | gravemaul,hammer,undead,weapon | Undead gravemaul
- `eldoria-weapon-hatchet-v3` | 0.1x2.8x0.5 | built | human | hatchet,human,weapon | Hatchet v3
- `eldoria-weapon-hunting-dagger-v3` | 0.1x1.9x0.4 | built | human | dagger,human,hunting,weapon | Hunting dagger v3
- `eldoria-weapon-leaf-blade-sword-v3` | 0.1x4.3x0.7 | built | elf | blade,elf,leaf,sword | Leaf-blade sword v3
- `eldoria-weapon-longsword-v1` | 0.3x4.5x1.5 | built | human | longsword,weapon | Human longsword (single asset)
- `eldoria-weapon-longsword-v2-textured` | ?x?x? | built | human | longsword,textured,weapon | Human longsword, textured (texture pilot T1)
- `eldoria-weapon-longsword-v3` | 0.3x1.6x4.7 | uploaded | human | longsword,weapon | Human longsword v3 (hero candidate)
- `eldoria-weapon-orc-slab-sword-v3` | 0.2x4x0.3 | built | orc | orc,slab,sword,weapon | Orc slab sword v3
- `eldoria-weapon-orc-war-axe-v3` | 0.2x3.9x1.3 | built | orc | axe,orc,war,weapon | Orc war axe v3
- `eldoria-weapon-rondel-dagger-v3` | 0.3x1.9x0.3 | built | human | dagger,human,rondel,weapon | Rondel dagger v3
- `eldoria-weapon-shield-dwarf-ironbound-v1` | 1.9x1.6x1.9 | built | dwarf | dwarf,iron,ironbound,ironpeak | Thick round dwarven oak shield: heavy riveted iron rim, three iron bars, octa...
- `eldoria-weapon-shield-elf-leaf-v1` | 1.1x1.6x2 | built | elf | elf,green,leaf,offhand | Slender keeled elven leaf shield: green board with silver midrib, veins and r...
- `eldoria-weapon-shield-human-heater-v1` | 1.5x1.4x1.7 | built | human | blue,greenvale,heater,human | Curved human heater shield: blue painted board with one cream chevron edged i...
- `eldoria-weapon-shield-orc-scrapwood-v1` | 1.6x1.6x1.9 | built | orc | ashlands,offhand,orc,planks | Crude orcish shield: five uneven planks nailed together with scrap iron, a pi...
- `eldoria-weapon-spear-bandit-v1` | ?x?x? | uploaded (no spec) | - | bandit,spear,weapon | Bandit spear
- `eldoria-weapon-spear-elf-v1` | ?x?x? | built (built on branch claude/model-spear-68757f, unmerged) | elf | elf,spear,weapon | Elven spear
- `eldoria-weapon-spear-goblin-v1` | ?x?x? | uploaded (no spec) | - | goblin,spear,weapon | Goblin spear
- `eldoria-weapon-spear-halberd-v1` | ?x?x? | built (built on branch claude/model-spear-68757f, unmerged) | dwarf | dwarf,halberd,spear,weapon | Dwarf halberd
- `eldoria-weapon-spear-human-v1` | ?x?x? | built (built on branch claude/model-spear-68757f, unmerged) | human | human,spear,weapon | Human spear
- `eldoria-weapon-spear-orc-v1` | ?x?x? | built (built on branch claude/model-spear-68757f, unmerged) | orc | orc,spear,weapon | Orc barbed spear
- `eldoria-weapon-spear-wraith-v1` | ?x?x? | built (built on branch claude/model-spear-68757f, unmerged) | - | spear,undead,weapon,wraith | Wraith spear
- `eldoria-weapon-staff-dwarf-runic-v1` | ?x?x? | built (built on branch claude/model-staff-dwarf, unmerged) | dwarf | dwarf,runic,staff,weapon | Dwarven runic staff
- `eldoria-weapon-staff-elder-v1` | 0.5x0.5x6 | built | human | elder,human,mage,staff | Elder moon staff: upright elderwood shaft with twining vine, leather grip and...
- `eldoria-weapon-staff-elf-moonwood-v1` | 0.4x0.4x5.6 | built | elf | elf,moonwood,staff,weapon | Elven moonwood staff v1
- `eldoria-weapon-staff-human-archmage-v1` | 1x1.1x6.5 | built | human | archmage,boss,human,staff | Human archmage boss staff: ebony shaft, tarnished gold wire, armillary orb he...
- `eldoria-weapon-undead-grave-sword-v3` | 0.2x4x1.1 | uploaded | - | grave,sword,undead,weapon | Rusted grave sword v3
- `planned-weapon-b01` | ?x?x? | planned | - | bandit,sword,weapon | Cutlass: curved blade, shell guard, wood grip
- `planned-weapon-b02` | ?x?x? | planned | - | bandit,sword,weapon | Notched shortsword: cheap blade with chips, wrapped grip
- `planned-weapon-b03` | ?x?x? | planned | - | bandit,sword,weapon | Duelling blade: slim blade, cup guard
- `planned-weapon-b06` | ?x?x? | planned | - | axe,bandit,weapon | Cleaving axe: wide cheap head, long haft, burn marks (claimed by hammer sessi...
- `planned-weapon-b07` | ?x?x? | planned | - | axe,bandit,weapon | Hand axe: small head (claimed by hammer session; no spec on any local ref)
- `planned-weapon-d03` | ?x?x? | planned | dwarf | dwarf,sword,weapon | Rune sword: rune-line inlay along the blade
- `planned-weapon-d04` | ?x?x? | planned | dwarf | dwarf,sword,weapon | Cleft blade: notched heavy single edge
- `planned-weapon-d09` | ?x?x? | planned | dwarf | axe,dwarf,weapon | Double-bit axe: two symmetric blades, short haft (claimed by hammer session;...
- `planned-weapon-d10` | ?x?x? | planned | dwarf | axe,dwarf,weapon | Great bearded axe: oversized head, long haft
- `planned-weapon-d12` | ?x?x? | planned | dwarf | dwarf,hammer,weapon | Forge hammer: smith's hammer, short haft
- `planned-weapon-d14` | ?x?x? | planned | dwarf | dwarf,ranged,weapon | Heavy crossbow: iron prod, thick stock
- `planned-weapon-e03` | ?x?x? | planned | elf | elf,sword,weapon | Moon sabre: gently curved blade, open basket guard
- `planned-weapon-e04` | ?x?x? | planned | elf | elf,sword,weapon | Ranger's blade: straight narrow blade, leaf-carved hilt
- `planned-weapon-e08` | ?x?x? | planned | elf | axe,elf,weapon | Elven hatchet: light crescent head, carved pale haft (claimed by hammer sessi...
- `planned-weapon-e09` | ?x?x? | planned | elf | axe,elf,weapon | Crescent axe: moon-shaped head (claimed by hammer session; no spec on any loc...
- `planned-weapon-e10` | ?x?x? | planned | elf | axe,elf,weapon | Glade axe: leaf-shaped head, long haft
- `planned-weapon-e12` | ?x?x? | planned | elf | elf,hammer,weapon | Briar club: thorny wooden club
- `planned-weapon-g06` | ?x?x? | planned | - | axe,goblin,weapon | Notched hatchet: chipped head, cord binding (claimed by hammer session; no sp...
- `planned-weapon-g07` | ?x?x? | planned | - | axe,goblin,weapon | Kitchen cleaver: stolen cleaver, dented (claimed by hammer session; no spec o...
- `planned-weapon-g08` | ?x?x? | planned | - | goblin,hammer,weapon | Nail club: club with nails
- `planned-weapon-h04` | ?x?x? | planned | human | human,sword,weapon | Rapier: thin long blade, swept hilt
- `planned-weapon-h09` | ?x?x? | planned | human | axe,human,weapon | Woodsman axe: longer haft, heavier head (claimed by hammer session; no spec o...
- `planned-weapon-h10` | ?x?x? | planned | human | axe,human,weapon | Battle axe: broad crescent head, banded haft
- `planned-weapon-h15` | ?x?x? | planned | human | human,staff,weapon | Quarterstaff: iron-capped wood
- `planned-weapon-l01` | ?x?x? | planned | - | legendary,sword,weapon | Ember greatsword: blade with glowing ember cracks, flame-shaped fuller (Fire)
- `planned-weapon-l02` | ?x?x? | planned | - | legendary,sword,weapon | Tide sabre: wave-curved blade, pearl inlay (Water)
- `planned-weapon-l03` | ?x?x? | planned | - | axe,legendary,weapon | Frostbite axe: crystalline edge, pale blue steel (Frost)
- `planned-weapon-l04` | ?x?x? | planned | - | legendary,spear,weapon | Stormcaller spear: jagged lightning-line engraving (Storm)
- `planned-weapon-l05` | ?x?x? | planned | - | legendary,staff,weapon | Dawnlight staff: white-gold rays, bright head (Holy)
- `planned-weapon-o02` | ?x?x? | planned | orc | orc,sword,weapon | Notched scimitar: curved blade with notches
- `planned-weapon-o03` | ?x?x? | planned | orc | orc,sword,weapon | Jagged blade: serrated edge, bone grip
- `planned-weapon-o04` | ?x?x? | planned | orc | orc,sword,weapon | Hookblade: hook at the tip
- `planned-weapon-o10` | ?x?x? | planned | orc | axe,orc,weapon | Skull axe: head with a skull relief
- `planned-weapon-o11` | ?x?x? | planned | orc | hammer,orc,weapon | Spiked club: club with iron spikes
- `planned-weapon-o14` | ?x?x? | planned | orc | orc,ranged,weapon | Horn bow: crude short bow with horn tips
- `planned-weapon-o15` | ?x?x? | planned | orc | orc,staff,weapon | Totem staff: shaman staff with bones and a skull
- `planned-weapon-t01` | ?x?x? | planned | - | hammer,ogre,weapon | Tree-trunk club: gnarled trunk club
- `planned-weapon-t02` | ?x?x? | planned | - | axe,ogre,weapon | Giant's cleaver: huge slab cleaver
- `planned-weapon-t03` | ?x?x? | planned | - | hammer,ogre,weapon | Boulder hammer: boulder bound to a log
- `planned-weapon-t04` | ?x?x? | planned | - | ogre,sword,weapon | Bone-shard sword: oversized crude blade
- `planned-weapon-t05` | ?x?x? | planned | - | ogre,spear,weapon | Ogre spear: whole sapling with a stone head
- `planned-weapon-u02` | ?x?x? | planned | - | sword,undead,weapon | Cursed bone blade: blade of bone with cracks
- `planned-weapon-u03` | ?x?x? | planned | - | sword,undead,weapon | Broken longsword: snapped blade, jagged break
- `planned-weapon-u05` | ?x?x? | planned | - | axe,undead,weapon | Executioner's axe: broad flat head, long haft (claimed by hammer session; no...
- `planned-weapon-u06` | ?x?x? | planned | - | axe,undead,weapon | Rotted hatchet: rotten haft, rusty head (claimed by hammer session; no spec o...
- `planned-weapon-u08` | ?x?x? | planned | - | hammer,undead,weapon | Bone club: club from a large bone
- `planned-weapon-u10` | ?x?x? | planned | - | staff,undead,weapon | Lich staff: skull-topped staff

## ammunition

- `eldoria-weapon-arrow-fire-v1` | 0.1x0.1x2.7 | built | - | arrow,fire,weapon | Fire arrow v1
- `eldoria-weapon-arrow-plain-v1` | 0.1x0.1x2.7 | built | - | arrow,plain,weapon | Plain arrow v1
- `eldoria-weapon-arrow-war-v1` | 0.1x0.1x2.7 | built | - | arrow,war,weapon | War arrow v1
- `eldoria-weapon-bolt-crossbow-v1` | 0.1x0.1x1.4 | built | - | bolt,crossbow,weapon | Crossbow bolt v1

## accessory

- `eldoria-accessory-quiver-dwarf-empty-v1` | 2.3x2.1x1.5 | built | dwarf | accessory,amber,back,bronze | Dwarf back quiver on a girth strap: riveted dark iron tube with bronze bands...
- `eldoria-accessory-quiver-dwarf-few-v1` | 2.3x2.1x1.9 | built | dwarf | accessory,amber,back,bronze | Dwarf back quiver on a girth strap: riveted dark iron tube with bronze bands...
- `eldoria-accessory-quiver-dwarf-full-v1` | 2.3x2.1x2 | built | dwarf | accessory,amber,back,bronze | Dwarf back quiver on a girth strap: riveted dark iron tube with bronze bands...
- `eldoria-accessory-quiver-elf-empty-v1` | 2.1x2.1x1.7 | built | elf | accessory,elf,empty,quiver | Elf quiver, empty v1
- `eldoria-accessory-quiver-elf-few-v1` | 2.2x2.1x2 | built | elf | accessory,elf,few,quiver | Elf quiver, few v1
- `eldoria-accessory-quiver-elf-full-v1` | 2.1x2.1x2.1 | built | elf | accessory,elf,full,quiver | Elf quiver, full v1
- `eldoria-accessory-quiver-human-empty-v1` | 2x2x1.7 | built | human | accessory,empty,human,quiver | Human quiver, empty v1
- `eldoria-accessory-quiver-human-few-v1` | 2.1x2x2.1 | built | human | accessory,few,human,quiver | Human quiver, few v1
- `eldoria-accessory-quiver-human-full-v1` | 2.1x2x2.1 | built | human | accessory,full,human,quiver | Human quiver, full v1
- `eldoria-accessory-quiver-orc-empty-v1` | 2.3x2.5x1.7 | built | orc | accessory,ashlands,back,bone | Orc back quiver on a girth strap: hide sack with bone rim, fur ruff, rusted h...
- `eldoria-accessory-quiver-orc-few-v1` | 2.3x2.6x2.1 | built | orc | accessory,ashlands,back,bone | Orc back quiver on a girth strap: hide sack with bone rim, fur ruff, rusted h...
- `eldoria-accessory-quiver-orc-full-v1` | 2.3x2.6x2.1 | built | orc | accessory,ashlands,back,bone | Orc back quiver on a girth strap: hide sack with bone rim, fur ruff, rusted h...

## character-kit

- `characters-dwarf-v2` | ?x?x? | uploaded | dwarf | Eisenwaechter,characters,dwarf | Stage 2 Dwarf accessory kit 'Eisenwaechter' for the standard R15 avatar (rigi...
- `characters-elf-v2` | ?x?x? | uploaded | elf | Silberwacht,characters,elf | Stage 2 Elf accessory kit 'Silberwacht' for the standard R15 avatar (rigid ac...
- `characters-hero-dwarf-v1` | ?x?x? | uploaded | dwarf | characters,dwarf,hero,modular | Selectable dwarf characters on the R15 rig: the thane hero_dwarf_v1 plus eigh...
- `characters-hero-elf-f-v1` | ?x?x? | built | elf | characters,elf,female,hero | Modular female elf hero kit on the R15 rig: elf blade lady hero_elf_f_v1 plus...
- `characters-hero-elf-m-v1` | ?x?x? | built | elf | characters,elf,hero,leaf | Modular male elf hero kit on the R15 rig: elf blade lord hero_elf_m_v1 plus 8...
- `characters-hero-human-f-v1` | ?x?x? | built | human | characters,female,hero,human | Modular female human hero kit on the R15 rig: human_f_hero_v1 plus 8 presets....
- `characters-hero-human-m-v1` | ?x?x? | built | human | characters,hero,human,male | Modular male human hero kit on the R15 rig: human_m_hero_v1 plus 8 presets. S...
- `characters-human-bandits-v1` | ?x?x? | built | - | bandit,characters,clothing,human | Bandit clothing (no armour) as closed shells, one R15 host part each. DRAFT g...
- `characters-human-mage-v1` | ?x?x? | built | human | beard,boss,characters,cloak | Dark gaunt old-sorcerer clothing kit fitted to the tall human body: charcoal...
- `characters-human-v2` | ?x?x? | uploaded | human | Baumeister,Krieger,Magier,Schmied | Stage 1 Human accessory kit for the standard R15 avatar (rigid accessories, f...
- `characters-orc-v2` | ?x?x? | uploaded | orc | Aschenkrieger,characters,orc | Stage 2 Orc accessory kit 'Aschenkrieger' (Ashlands) for the standard R15 ava...
- `characters-orc-variants-v1` | ?x?x? | built | orc | characters,enemy,modular,orc | Modular orc R15 kit with assembled enemy variants: body shapes, heads, injuri...
- `characters-race-heroes-v1` | ?x?x? | built | orc | characters,hero,heroes,modular | Selectable orc characters on the R15 rig: the war-leader hero_orc_v1 plus eig...

## character-body

- `characters-human-base-v1` | ?x?x? | built | human | base,characters,human,r15-body | Adult human base bodies, male and female, in painted underwear (undershirt an...
- `characters-human-body-v1` | ?x?x? | built | human | body,characters,human,r15-body | Modular human body: 15 R15-named meshes, head/injury variants, body-type scal...
- `characters-human-people-v1` | ?x?x? | built | human | characters,human,people,r15-body | Modular human people: female and heavy bodies, heads, hair, beards and bandit...
- `characters-orc-body-v2` | ?x?x? | uploaded | orc | body,characters,orc,r15-body | Stage 3 trial: Orc full body as 15 rigid R15 body-part meshes (replace the vi...

## creature

- `creatures-goblin-v1` | ?x?x4 | built | - | creatures,goblin | Goblin creature
- `creatures-wolf-v1` | 1.5x7.5x4.5 | built | - | creatures,wolf | Grey timber wolf for Greenvale: lean, long-legged, thick neck ruff, pointed e...
