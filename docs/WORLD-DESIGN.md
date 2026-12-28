# World and asset design

Basis: the four owner-provided concept boards (overview/PRD, worlds/features, enemy variants, races/classes). They are kept **out of the public repository** in the ignored `.local/concept/` because their rights are unrecorded; SHA-256: overview-prd `5fe98d8b…`, worlds-features `c1873b84…`, enemies-variants `b811358e…`, races-classes `c5d07a6f…`. Tone: Lord of the Rings inspired high fantasy, stylized for Roblox. The boards are the visual target for Blender models; they are reference only, not game assets. Their origin and rights are not recorded and must be clarified before any commercial use.

## Shared visual language (from the boards)

- **Shapes:** chunky, readable silhouettes with soft bevels on every edge; blocky Roblox-compatible bodies, but with sculpted armor plates, fur trims and layered cloth.
- **Materials:** matte painted look, no mirror metal. Metal is dark iron or steel with **brass/gold trim**. Wood is warm oak/brown. Stone is mossy grey with painted edge wear.
- **Light accents:** one glowing accent colour per culture, used sparingly (emissive on runes, crystals, lanterns).
- **Readability:** the culture must be recognisable from the silhouette first, colour second.
- **Budget:** modular pieces 100-1,500 triangles, hero props up to 3,000, flat colour or one small shared atlas per world kit. Mobile first.

## The worlds

| World | People | Terrain | Architecture | Accent | Palette |
| --- | --- | --- | --- | --- | --- |
| **Greenvale** | Humans | green rolling meadows, broadleaf oaks, bushes, hedges, fields, rivers | timber-frame villages, stone castles, bridges, watchtowers, barns | blue banners with lion crest, warm brass | meadow green, oak brown, plaster cream, red tile, steel blue |
| **Silverwood** | Elves | dense old forest, silver-barked giant trees, glowing mushrooms | large tree houses on platforms, rope and wood bridges, moon temple, living-wood arches | leaf gold, teal-blue glow (great tree) | deep forest green, silver bark, leaf gold, teal |
| **Ironpeak** | Dwarves | snowy mountains, scree, cliffs | a fortress built into the mountain face (carved gate, no free-standing castle), mines with rails, forges | amber rune glow, brass trim | slate, snow white, dark iron, copper, amber |
| **Ashlands** | Orcs | volcano, basalt, lava rivers, ash | underground fortresses and cave halls, bone and iron palisades, dragon caves | lava orange, red banners | basalt black, ash grey, lava orange, rust red, olive |
| **Shadowmarsh** | none (neutral, dangerous) | swamp, bog, mist | boardwalks, rotten huts, ghost ruins | ghost green | murky green, peat brown, ghost cyan |
| Skyrealm (later) | none | floating islands | ancient temples | sky blue | planned, not in this phase |

Decision recorded: the owner asked for four worlds (human, orc, elf, dwarf). Shadowmarsh and Skyrealm appear on the boards; Shadowmarsh is kept as a **neutral danger zone** between the home worlds, Skyrealm is deferred.

## Kit plan per world (candidate IDs, first pass)

Each kit uses one shared grid: the module is **16 studs = 4.48 m** (1 stud = 0.28 m), so pieces snap in Studio. Asset IDs: existing ENV-001..035, GEAR-001..008, ITEM-001..003 keep their IDs and are owned by the upgrade pass; new ones use reserved ranges Greenvale ENV-100.., Silverwood ENV-200.., Ironpeak ENV-300.., Ashlands ENV-400.., Shadowmarsh ENV-500.., RobelioR rock kit ENV-600... Emissive accents are named `*_Neon` (Roblox does not import emissive; Neon material is set in Studio). At most 6 materials per asset. Existing ENV assets are reused or upgraded, not duplicated.

- **Greenvale:** meadow tile (ENV-001), broadleaf oak (ENV-005, upgrade), bush, hedge, timber cottage (ENV-010), red barn (ENV-024), stone bridge (ENV-006), curtain wall/corner/end cap/stairs (ENV-009/018/019/020), gatehouse (ENV-007), watchtower (ENV-008), blue lion banner, market stall.
- **Silverwood:** forest floor tile, giant silver tree trunk, treehouse platform + hut, rope bridge, spiral stair around trunk, moon temple arch, glowing mushroom cluster, hanging lantern.
- **Ironpeak:** snow/scree tile (ENV-002), cliff wall with carved dwarven gate, great hall door, rune brazier, mine entrance (ENV-013, upgrade), mine cart + rails, forge (anvil ENV-029), stone stair.
- **Ashlands:** basalt tile (ENV-004), lava river tile, volcanic rock spires, orc palisade, bone gate, fortress cave mouth, spiked banner post, war drum, dragon-cave entrance.
- **Shadowmarsh:** bog tile (ENV-003), dead tree, reed cluster, boardwalk segment, ruined hut, ghost lantern.
- **Shared gear:** the eight weapons and three items (GEAR/ITEM) are redesigned to match the boards (blades with fuller and guard, orc cleaver with proper blade, potion bottle, ration bundle).

## Prototype quality problems found in the existing 46 assets

Rendered review of the Codex previews shows primitives that do not match the boards: foliage and the orc cleaver blade are bare icospheres, the healing potion is an orange ball, the ration bundle is a flat box, towers and walls are plain cuboids without bevels, trim or colour variation. The optimisation pass fixes silhouette, bevels, trim and colour zones first; texture painting and rigging come later.

## Not in this pass

Characters, creatures and rigs (R15 compatible) need Studio avatar setup and are a separate work package; animations, LODs and final textures likewise.
