"""Metadata for the building-growth vegetation set (pure python)."""
from veg_realm_meta import g

SH = {"human": "base", "elf": "lumen", "dwarf": "frost", "orc": "ash"}
ITEMS = [
 ("ivy-wall-a", "ground", "human", "walls of houses, barns, mills, ruins", "Large ivy wall panel, 4.5 m wide and 4.5 m high, six climbing vines with branches; faces -Y, stands against the wall plane.", ["leaf oak", "bark dead"], "wall-dressing"),
 ("ivy-wall-b", "ground", "human", "castle towers, keeps, tall house gables", "Tall ivy panel, 3 m wide and 8 m high, for towers and castle walls; faces -Y.", ["leaf oak", "bark dead"], "wall-dressing"),
 ("rose-wall", "ground", "human", "cottages, inns, gardens, house fronts", "Climbing rose panel, 3.5 m square, pink blossoms among light leaves; faces -Y.", ["leaf light", "petals", "bark dead"], "wall-dressing"),
 ("vine-curtain", "ground", "human", "castle walls, arches, bridges, ledges", "Hanging vine curtain: a ledge band at 4 m with eleven strands down to the ground; faces -Y.", ["leaf oak", "bark dead"], "wall-dressing"),
 ("moss-strip-a", "ground", "human", "foundations, wall bases, damp north sides", "Foundation moss strip, 4.5 m long, low mounds and a few blades; runs along +X.", ["moss clover", "blade stem"], "groundcover"),
 ("moss-strip-b", "ground", "human", "stone foundations, old castle walls, mills near water", "Foundation moss that creeps 1.3 m up the wall; 4.5 m long, runs along +X.", ["moss clover", "blade stem"], "groundcover"),
 ("grass-fringe", "ground", "human", "all building foundations in grass land", "Grass fringe along a foundation, 4.5 m long, tufts of mixed height; runs along +X.", ["blade stem"], "groundcover"),
 ("shrub-row", "shrubs", "human", "house fronts, manor walls, village gardens", "Row of three foundation shrubs about 1 m high, 4.8 m long, pushed against the wall (offset 0.75 m).", ["leaf light", "leaf oak", "bark oak"], "barrier"),
 ("roof-moss-a", "ground", "human", "old thatch and shingle roofs, barns, ruins", "Roof moss patch about 3 m wide with a few grass tufts; lies flat, tilt to the roof pitch.", ["moss clover", "blade stem"], "groundcover"),
 ("roof-moss-b", "ground", "human", "old roofs, wall tops, ruin crowns", "Larger roof moss patch about 4.5 m wide; lies flat, tilt to the roof pitch.", ["moss clover"], "groundcover"),
 ("wall-weeds", "ground", "human", "stone bases, cracks, ruin walls, castle foot", "Weeds and small white flowers at the foot of a wall, 4.5 m long; runs along +X.", ["blade stem", "petals"], "groundcover"),
 ("starvine-wall-large", "ground", "elf", "silverwood buildings, tree houses, shrine walls", "Large starlight vine panel, 4.5 m, pale glowing leaves and small blossoms; faces -Y.", ["leaf oak", "petals", "bark dead"], "wall-dressing"),
 ("moss-strip-elf", "ground", "elf", "silverwood foundations and wall bases", "Glowing moss strip 4.5 m, creeps 1 m up the wall; runs along +X.", ["moss clover", "blade stem"], "groundcover"),
 ("frost-creeper-wall", "ground", "dwarf", "ironpeak halls, stone houses, gate walls", "Frost creeper panel, 4.5 m wide, thin grey-green leaves, half of the stem bare; faces -Y.", ["leaf light", "bark dead"], "wall-dressing"),
 ("frost-moss-strip", "ground", "dwarf", "ironpeak foundations, stairs, forge walls", "Frost lichen strip 4.5 m, creeps 0.8 m up the wall; runs along +X.", ["moss clover"], "groundcover"),
 ("ash-creeper-wall", "ground", "orc", "orc palisades, burnt walls, ruined forts", "Ash creeper panel, dead brown vines with sparse dry leaves; faces -Y.", ["leaf oak", "bark dead"], "wall-dressing"),
 ("ash-weeds-strip", "ground", "orc", "orc camps, wall bases in ashlands", "Dry weed strip 4.5 m, grey-brown blades; runs along +X.", ["blade stem"], "groundcover"),
]
for id_, group, realm, biome, desc, cells, role in ITEMS:
    mates = [i[0] for i in ITEMS if i[2] == realm and i[0] != id_][:4]
    wall = role == "wall-dressing"
    g("bldg-" + id_, group, "bldg-" + id_, realm, biome, desc, (0, 6) if wall else (0, 10), (0.9, 1.2), 90 if wall else 30,
      "vertical wall plane (yaw to the wall, never mirror)" if wall else "ground at the foot of a wall or on a roof",
      ["bldg-" + m for m in mates], role, 10,
      "Building integration: place against a wall, overlap neighbouring segments by about 0.3 m and vary scale and rotate 180 degrees. Not freestanding.",
      cells=cells, extra={"sheet": SH[realm]})
