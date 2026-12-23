"""Metadata for the war damage vegetation set (pure python)."""
from veg_realm_meta import g

H_, D_, E_ = "human", "dwarf", "elf"
HX = {"sheet": "ash"}
ITEMS = [
 ("stump-a", "trees", H_, "burnt villages, war-torn forest edge, felled and burnt orchards", "Burnt stump A: a broken, blackened trunk stub about 0.9 m high with splinters.", HX, ["bark oak"]),
 ("stump-b", "trees", H_, "burnt villages, war-torn forest edge", "Burnt stump B: slimmer broken stub about 1.6 m high with a limb stub.", HX, ["bark oak"]),
 ("snapped-tree-a", "trees", H_, "burnt villages, battlefields, war-torn forest", "Snapped burnt tree A: oak trunk torn off at about 4.4 m, with limb stubs.", HX, ["bark oak"]),
 ("snapped-tree-b", "trees", H_, "burnt villages, battlefields, war-torn forest", "Snapped burnt tree B: slim burnt birch trunk about 3 m high.", HX, ["bark birch"]),
 ("snapped-spruce", "trees", D_, "burnt mountain villages, ironpeak battle slopes", "Snapped sooty spruce: blackened conifer trunk about 5.8 m with stubs, soot over frost.", {"sheet": "frost"}, ["bark conifer"]),
 ("stump-dwarf", "trees", D_, "burnt mountain villages, felled mountain wood", "Sooty mountain stump about 1.1 m, snow on the foot.", {"sheet": "frost"}, ["bark conifer"]),
 ("snapped-silverleaf", "trees", E_, "burnt elven groves, silverwood battle sites", "Snapped ashen silverleaf: pale grey burnt trunk about 4.8 m, glow gone.", {"sheet": "lumen"}, ["bark oak"]),
 ("stump-elf", "trees", E_, "burnt elven groves", "Ashen silverleaf stump about 1 m.", {"sheet": "lumen"}, ["bark oak"]),
 ("fallen-log-a", "ground", H_, "burnt villages, battlefields", "Burnt fallen oak log, 4.2 m, broken ends and limb stubs.", HX, ["bark oak"]),
 ("fallen-log-b", "ground", H_, "burnt villages, battlefields", "Burnt fallen birch log, 2.8 m.", HX, ["bark birch"]),
 ("fallen-log-dwarf", "ground", D_, "burnt mountain villages", "Sooty fallen spruce log, 4.6 m.", {"sheet": "frost"}, ["bark conifer"]),
 ("fallen-log-elf", "ground", E_, "burnt elven groves", "Ashen fallen silverleaf log, 3.8 m.", {"sheet": "lumen"}, ["bark oak"]),
 ("ash-patch", "ground", H_, "burnt villages, razed houses, camp fires", "Flat patch of ash and cinder with charred sticks, about 3.6 m wide.", HX, ["litter"]),
 ("ash-patch-dwarf", "ground", D_, "burnt mountain villages", "Sooty snow patch with charred sticks.", {"sheet": "frost"}, ["litter"]),
 ("ash-patch-elf", "ground", E_, "burnt elven groves", "Ashen moss patch with charred sticks.", {"sheet": "lumen"}, ["litter"]),
 ("burnt-crops", "ground", H_, "burnt farmland around villages", "Rows of burnt crop stubble.", HX, ["blade stem"]),
 ("trampled-crops", "ground", H_, "raided farmland, battlefields", "Rows of trampled, flattened crops (green-brown).", {"sheet": "base"}, ["blade stem"]),
 ("burnt-hedge", "shrubs", H_, "burnt villages, garden hedges", "Burnt hedge: 2.4 m long row of blackened stems with few dry leaves.", HX, ["bark dead", "leaf light", "leaf oak"]),
 ("charred-sapling", "trees", H_, "burnt villages, orchards, forest edge", "Charred sapling: thin burnt young trunk about 1.9 m, torn top.", HX, ["bark birch"]),
 ("charred-sapling-b", "trees", H_, "burnt villages, orchards, forest edge", "Charred sapling B: short leaning burnt trunk about 1.3 m.", HX, ["bark oak"]),
 ("fallen-log-c", "ground", H_, "burnt villages, battlefields", "Big burnt fallen oak log, 6.2 m, thick with limb stubs.", HX, ["bark oak"]),
 ("branch-pile", "ground", H_, "burnt villages, razed houses", "Heap of charred branches about 2 m wide.", HX, ["bark dead", "litter"]),
 ("scorched-grass", "ground", H_, "burnt meadows, camp sites, village edges", "Brown scorched ground patch with burnt sticks, about 5 m wide.", HX, ["litter"]),
 ("burnt-crops-b", "ground", H_, "burnt farmland around villages", "Shorter rows of burnt crop stubble.", HX, ["blade stem"]),
 ("trampled-crops-b", "ground", H_, "raided farmland", "Shorter rows of trampled crops.", {"sheet": "base"}, ["blade stem"]),
 ("burnt-bush", "shrubs", H_, "burnt gardens and village edges", "Burnt bush: blackened stems, few dry leaves, about 1.2 m.", HX, ["bark dead", "leaf light", "leaf oak"]),
]
for id_, group, realm, biome, desc, extra, cells in ITEMS:
    ids = [i[0] for i in ITEMS if i[2] == realm and i[0] != id_][:4]
    g(id_ and "war-" + id_, group, "war-" + id_, realm, biome, desc, (1, 6), (0.8, 1.3), 40, "ash, scorched earth, rubble, burnt grass",
      ["war-" + i for i in ids], "accent" if group != "shrubs" else "barrier", 6,
      "War damage set: scatter irregularly around razed buildings and battle sites; combine with ash patches.", cells=cells, extra=extra)
