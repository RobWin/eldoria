--[[
	Eldoria - landscape generator of the combined place "Vier Reiche" (Studio tool, NOT shipped).
	Not mapped in default.project.json or tests.project.json. A temporary Rojo project mounts it as
	ServerStorage._VR_Tools.Landscape next to its siblings "vegetation" and "RealmRegions".

	Nothing happens at require time. Edit mode only. Every call yields regularly, stops itself after opts.maxSeconds
	(default 150) and is resumable: repeat the same call until result.remaining == 0. Deterministic (fixed seeds).
	All functions return a table with ok = true, or ok = false and error = text; they only throw on a programming
	mistake. region = "humans" | "elves" | "dwarves" | "orcs".

	  size(opts?)            -> { ok, vierReiche, natur, terrain, total }     serialized MB (1 MB = 1,000,000 bytes)
	  preview(region)        -> { ok, cells, objects, instances, estimatedMB, budget, camps, ... }   writes nothing
	  paint(region, opts?)   -> { ok, remaining, paths, patches, ... }        footpaths first, then forest floor
	  scatter(region, opts?) -> { ok, remaining, placed, instances, budgetReached, ... }
	  debris(region, opts?)  -> { ok, remaining, pieces, parts, ... }         only "orcs"
	  clear(region, opts?)   -> { ok, removed }      keeps the footpath record unless opts.paths = true (paint itself
	                                                 cannot be undone: terrain has no history here, keep a backup)
	opts:
	  maxSeconds  number     all three generators
	  pilot       boolean    scatter only: one sector (1024 x 1024 studs), the densest one that is still missing
	  terrainMB   number     size, scatter, debris: use this value instead of serializing the terrain (tens of MB, slow)

	ORDER PER REGION: paint (until remaining = 0), scatter, debris. scatter refuses without a finished paint, because the
	footpaths are kept as a record in workspace.VierReiche_Natur.<region>_Pfade and are left free of plants.

	OUTPUT  workspace.VierReiche_Natur.<region> / <region>_Truemmer / <region>_Pfade. workspace.VierReiche is only read.

	ENEMY SAFETY  An EnemyCamp marker carries no enemy types: RealmPlan puts the enemies on rings around it, up to 32
	studs away for a normal camp and up to 80 for a guard camp (attribute GuardSite), and RealmEnemies picks the pack by
	camp index. The enemy brain (EnemyBrain, ADR 0026) holds every enemy to a horizontal "area" around the marker; the
	vendor leashRange is not read. ForestScatterRules.areaOf/enemyReach say how far that reaches. So per camp:
	  spawn radius  = attribute Radius if present, never below 32 / 80
	  exclusion     = enemyReach(areaOf(GuardRadius, LeashRange, spawn radius)) = area x 1.5 x 1.3 + 8, from the marker
	                  no rock and no solid debris; tree trunks at least 14 studs apart
	  trunk free    = spawn radius + wander radius (20)       no tree at all, only bushes
	A start (SpawnZone, RunStart) keeps its radius + 8 free of rock and solid debris.
	Without normal EnemyCamp markers the game computes camps at unguarded loot containers, so each of those counts as one.

	Terrain grass blades are not scripted here: Terrain.Decoration can only be switched in the Properties window.
]]

local M = {}

-- Main (28), side (20) and camp (14) roads of the map plan, "width:x,z,x,z,...". Simplified to 1.5 studs from the design
-- file docs/maps/four-realms/world.json; NavRealmData has only a 62.5 stud grid in which roads look like bare ground.
local ROADS = {
	"28:-698,-5103,-730,-5039,-738,-5017,-746,-4986,-750,-4954,-750,-4125",
	"28:0,-2625,0,-1750",
	"28:-375,-3375,0,-2625",
	"28:0,-1750,0,-125",
	"28:0,-125,85,13",
	"28:-625,-3875,-375,-3375",
	"28:-750,-4125,-625,-3875",
	"28:4893,-2574,4750,-2625",
	"28:4750,-2625,4670,-2625,4631,-2633,4586,-2649,4541,-2668,4470,-2703,4400,-2719,4344,-2719,4282,-2703,4217,-2671,4166,-2649,4120,-2634,4081,-2626,3794,-2626,3754,-2634,3724,-2644,3658,-2671,3250,-2875",
	"28:2000,-2875,1625,-2875",
	"28:1250,-2750,1093,-2672,1042,-2650,989,-2632,949,-2625,0,-2625",
	"28:1625,-2875,1545,-2875,1498,-2864,1460,-2851,1408,-2829,1250,-2750",
	"28:3250,-2875,3093,-2797,3042,-2775,2989,-2757,2950,-2750,2798,-2750,2759,-2758,2691,-2782,2539,-2852,2494,-2867,2455,-2875,2000,-2875",
	"28:-5796,318,-5625,250",
	"28:-5500,0,-3750,-875",
	"28:-3625,-1125,-3468,-1204,-3415,-1241,-3365,-1292,-3328,-1345,-3174,-1653,-3146,-1701,-3111,-1755,-3070,-1804,-3048,-1827,-3010,-1857,-2964,-1889,-2908,-1921,-2844,-1953,-2802,-1977,-2742,-2016,-2704,-2046,-2625,-2125",
	"28:-2125,-2500,-1875,-2625",
	"28:-5625,250,-5500,0",
	"28:-3750,-875,-3625,-1125",
	"28:-1875,-2625,-1474,-2825,-1412,-2861,-1365,-2892,-1334,-2917,-1294,-2956,-1256,-2986,-1209,-3016,-1154,-3048,-1090,-3080,-1034,-3113,-994,-3139,-963,-3164,-922,-3203,-878,-3237,-825,-3272,-740,-3317,-660,-3353,-614,-3368,-583,-3374,-375,-3375",
	"28:-2625,-2125,-2468,-2204,-2412,-2236,-2366,-2267,-2328,-2297,-2125,-2500",
	"28:-146,-1628,0,-1750",
	"28:6161,-696,6125,-875",
	"28:6000,-875,5796,-1283,5764,-1339,5737,-1379,5702,-1423,5425,-1700,5394,-1737,5355,-1797,5267,-1959,5236,-2006,5206,-2044,5172,-2078,5135,-2108,5088,-2139,5033,-2171,4875,-2250",
	"28:6125,-875,6000,-875",
	"28:4875,-2250,4796,-2408,4774,-2460,4761,-2498,4750,-2545,4750,-2625",
	"28:-6693,-1731,-6625,-1625",
	"28:-6000,-375,-5796,-172,-5759,-142,-5713,-110,-5657,-79,-5500,0",
	"28:-6625,-1625,-6000,-375",
	"28:-4582,-2738,-4500,-2625",
	"28:-4500,-2625,-4375,-2375",
	"28:-4375,-2375,-4172,-2172,-4142,-2134,-4111,-2088,-4075,-2025,-3625,-1125",
	"28:-3000,-4300,-3000,-4125",
	"28:-3000,-4125,-2423,-2972,-2392,-2916,-2361,-2869,-2331,-2831,-2287,-2785,-2267,-2760,-2236,-2713,-2200,-2650,-2125,-2500",
	"28:-5518,-5316,-5375,-5250",
	"28:-4375,-4625,-4374,-4545,-4360,-4517,-4326,-4483,-4293,-4461,-4280,-4452,-4215,-4421,-4153,-4406,-4097,-4406,-4035,-4421,-3970,-4452,-3908,-4468,-3845,-4469,-3837,-4467,-3783,-4454,-3711,-4418,-3667,-4400,-3622,-4384,-3583,-4376,-3543,-4374,-3512,-4368,-3458,-4350,-3400,-4325,-3000,-4125",
	"28:-5125,-5375,-4967,-5296,-4909,-5253,-4870,-5213,-4836,-5168,-4827,-5155,-4794,-5090,-4757,-5038,-4712,-4993,-4686,-4974,-4653,-4951,-4595,-4923,-4543,-4886,-4492,-4835,-4454,-4783,-4375,-4625",
	"28:-5375,-5250,-5125,-5375",
	"28:-1437,2310,-1375,2125",
	"28:-1375,2125,-1296,1967,-1274,1915,-1261,1877,-1250,1830,-1250,1750",
	"28:-1250,1750,-1046,1343,-1009,1291,-958,1240,-906,1203,-835,1166,-790,1133,-744,1088,-702,1030,-670,966,-642,917,-612,870,-577,827,-549,799,-528,774,-487,715,-455,660,-423,595,-395,547,-360,493,-330,456,-297,422,-258,371,-236,338,-204,282,0,-125",
	"28:2264,-4703,2250,-4625",
	"28:2250,-4625,2328,-4467,2342,-4413,2344,-4405,2343,-4341,2330,-4287,2298,-4222,2262,-4159,2236,-4119,2211,-4088,2172,-4047,2142,-4010,2111,-3963,2079,-3908,1922,-3593,1906,-3530,1907,-3466,1920,-3412,1977,-3288,1992,-3243,2000,-3203,2000,-2875",
	"28:-4613,2800,-4625,2625",
	"28:-4625,2625,-4625,2125",
	"28:-4875,1625,-5330,715,-5358,666,-5389,619,-5419,582,-5458,541,-5483,510,-5514,463,-5546,408,-5625,250",
	"28:-4625,2125,-4875,1625",
	"28:-3684,5518,-3750,5375",
	"28:-4125,4250,-4204,4092,-4226,4041,-4241,3995,-4249,3956,-4250,3500",
	"28:-4250,3500,-4250,3052,-4259,3005,-4283,2938,-4328,2844,-4365,2792,-4410,2746,-4468,2704,-4625,2625",
	"28:-4000,4750,-4000,4625",
	"28:-3750,5375,-3750,5295,-3758,5256,-3774,5210,-3799,5151,-4000,4750",
	"28:-4000,4625,-4000,4545,-4011,4498,-4024,4460,-4046,4408,-4125,4250",
	"28:545,4408,500,4250",
	"28:500,4250,375,4125",
	"28:375,4125,38,3453,14,3412,-17,3365,-47,3328,-81,3294,-110,3256,-142,3210,-173,3154,-202,3097,-243,3038,-295,2988,-340,2956,-404,2923,-460,2891,-507,2860,-544,2830,-578,2797,-616,2767,-662,2736,-718,2704,-875,2625",
	"28:-875,2625,-1032,2546,-1084,2510,-1095,2499,-1134,2459,-1171,2407,-1204,2343,-1227,2301,-1266,2241,-1296,2204,-1375,2125",
	"28:7000,3200,7000,3000",
	"28:7000,3000,7000,2875",
	"28:7000,2875,7000,1178,6992,1131,6976,1086,6948,1020,6557,240,6515,163,6484,116,6454,79,6425,50,6382,15,6335,-16,6287,-44,6222,-76,6167,-108,6120,-139,6076,-174,6048,-202,6023,-233,5986,-286,5954,-341,5922,-406,5897,-464,5882,-510,5875,-550,5876,-581,5884,-620,5902,-673,5921,-718,6000,-875",
	"28:5342,5904,5375,5750",
	"28:5375,5750,5500,5500",
	"28:6125,4250,6204,4171,6247,4114,6296,4032,6375,3875",
	"28:6375,3875,6454,3718,6485,3663,6531,3598,6546,3579,6580,3545,6610,3508,6656,3434,6732,3293,6767,3240,6797,3203,7000,3000",
	"28:5500,5500,6125,4250",
	"20:800,-113,593,-125,250,-125",
	"20:250,-125,0,-125",
	"20:1302,4274,1125,4250",
	"20:1125,4250,500,4250",
	"20:252,-4366,140,-4262,48,-4173,10,-4142,-36,-4111,-92,-4079,-250,-4000",
	"20:-250,-4000,-408,-3921,-460,-3899,-498,-3886,-545,-3875,-625,-3875",
	"20:1437,3190,1375,3375",
	"20:1375,3375,1375,3500",
	"20:1375,3750,1125,4250",
	"20:1375,3500,1375,3750",
	"20:1821,2084,1750,2250",
	"20:1250,2750,1171,2908,1156,2971,1157,3035,1174,3097,1202,3155,1234,3211,1265,3258,1296,3295,1375,3375",
	"20:1750,2250,1250,2750",
	"20:1711,5421,1625,5250",
	"20:1625,5250,1125,4250",
	"20:1077,-3115,1141,-2970,1250,-2750",
	"20:2703,3736,2625,3750",
	"20:2625,3750,1375,3750",
	"20:2437,6810,2399,6696,2363,6606,2329,6533,2250,6375",
	"20:2250,6375,2250,5927,2243,5887,2226,5834,2204,5783,2046,5468,2009,5416,1970,5376,1958,5365,1906,5328,1834,5293,1790,5274,1744,5258,1705,5250,1625,5250",
	"20:1750,-2100,1750,-2196,1740,-2244,1726,-2290,1704,-2342,1625,-2500",
	"20:1625,-2500,1625,-2875",
	"20:-7700,600,-7500,625",
	"20:-7500,625,-7047,172,-7010,142,-6963,111,-6908,79,-6500,-125",
	"20:-6500,-125,-6000,-375",
	"20:6500,7700,6500,7580,6493,7524,6476,7463,6452,7403,6407,7318,6360,7244,6331,7206,6297,7172,6267,7134,6236,7088,6204,7032,6125,6875",
	"20:6125,6875,5922,6468,5890,6413,5859,6366,5829,6329,5750,6250",
	"20:5750,6250,5671,6171,5641,6134,5610,6087,5523,5926,5484,5866,5454,5829,5375,5750",
	"20:7700,-2200,7500,-2125",
	"20:7500,-2125,7421,-2046,7384,-2016,7324,-1977,7282,-1954,7218,-1921,7160,-1879,7116,-1834,7078,-1782,7000,-1625",
	"20:7000,-1625,6922,-1468,6890,-1413,6859,-1366,6829,-1329,6671,-1171,6633,-1141,6594,-1114,6532,-1078,6125,-875",
	"20:-200,7700,0,7625",
	"20:1500,6750,2250,6375",
	"20:0,7625,407,7421,463,7389,496,7367,547,7328,750,7125",
	"20:750,7125,907,7047,958,7025,1011,7007,1050,7000,1082,6999,1121,6991,1166,6976,1225,6950,1324,6898,1384,6859,1421,6829,1500,6750",
	"20:-3500,-7600,-3375,-7500",
	"20:-4000,-5750,-4000,-5500",
	"20:-3125,-7000,-3125,-6920,-3133,-6881,-3152,-6828,-3174,-6777,-3203,-6720,-3228,-6661,-3242,-6615,-3249,-6584,-3250,-6544,-3257,-6513,-3274,-6460,-3299,-6401,-3453,-6094,-3490,-6042,-3501,-6030,-3541,-5991,-3593,-5954,-4000,-5750",
	"20:-3375,-7500,-3125,-7000",
	"20:-4000,-5500,-4326,-4848,-4339,-4819,-4351,-4790,-4366,-4744,-4375,-4705,-4375,-4625",
	"20:-7700,4600,-7542,4619,-7454,4625,-7000,4625",
	"20:-6500,4625,-5547,4625,-5507,4617,-5462,4602,-5287,4523,-5241,4508,-5210,4501,-4801,4500,-4754,4491,-4708,4476,-4657,4453,-4349,4299,-4290,4274,-4244,4258,-4205,4250,-4125,4250",
	"20:-7000,4625,-6500,4625",
	"20:1900,7000,1750,6875",
	"20:1750,6875,1500,6750",
	"20:-7500,-1400,-7419,-1464,-7392,-1480,-7355,-1495,-7324,-1500,-7125,-1500",
	"20:-7125,-1500,-6926,-1500,-6886,-1507,-6833,-1524,-6782,-1546,-6625,-1625",
	"20:-5400,-6300,-5500,-6125",
	"20:-5375,-5750,-5375,-5550,-5358,-5514,-5329,-5486,-5283,-5454,-5125,-5375",
	"20:-5500,-6125,-5421,-5967,-5399,-5915,-5386,-5877,-5375,-5830,-5375,-5750",
	"20:-4300,-6500,-4267,-6418,-4231,-6338,-4049,-5973,-4024,-5915,-4008,-5869,-4000,-5830,-4000,-5750",
	"20:6200,-3000,6375,-2875",
	"20:7125,-2750,7282,-2672,7334,-2634,7384,-2584,7421,-2532,7454,-2468,7476,-2416,7491,-2371,7499,-2332,7500,-2125",
	"20:6375,-2875,6455,-2875,6494,-2867,6539,-2852,6568,-2839,6655,-2798,6714,-2773,6759,-2758,6798,-2750,7125,-2750",
	"20:7500,-500,7421,-579,7398,-611,7387,-632,7375,-670,7375,-750",
	"20:7250,-1125,7000,-1625",
	"20:7375,-750,7375,-830,7364,-877,7351,-915,7329,-967,7250,-1125",
	"20:7300,-4300,7250,-4125",
	"20:7250,-4125,7250,-3875",
	"20:7250,-3875,7250,-3375",
	"20:7250,-3375,7250,-3045,7242,-3006,7226,-2960,7204,-2908,7125,-2750",
	"20:-7500,2500,-7500,2170,-7492,2131,-7476,2085,-7454,2033,-7375,1875",
	"20:-7375,1875,-7375,926,-7382,886,-7400,833,-7422,782,-7500,625",
	"20:7500,6000,7375,6125",
	"20:7375,6125,7125,6250",
	"20:7125,6250,6968,6328,6886,6378,6829,6421,6750,6500",
	"20:6750,6500,6671,6579,6634,6609,6587,6640,6532,6672,6125,6875",
	"20:-1500,-7400,-1625,-7250",
	"20:-1625,-7250,-1705,-7171,-1742,-7156,-1790,-7156,-1844,-7172,-1908,-7204,-1970,-7219,-2027,-7219,-2050,-7214,-2096,-7202,-2154,-7173,-2224,-7156,-2280,-7156,-2334,-7169,-2349,-7175,-2406,-7203,-2469,-7219,-2525,-7219,-2540,-7216,-2595,-7203,-2659,-7171,-2722,-7156,-2786,-7157,-2847,-7174,-2905,-7202,-2960,-7211,-3006,-7196,-3046,-7157,-3125,-7000",
	"20:-2200,7500,-2000,7500",
	"20:-2000,7500,-1920,7500,-1888,7507,-1835,7524,-1784,7546,-1217,7829,-1162,7861,-1115,7892,-1078,7922,-1049,7951,-1005,7969,-957,7968,-903,7952,-846,7923,-802,7904,-742,7883,-702,7875,-670,7875,-639,7868,-585,7851,-519,7822,-125,7625",
	"20:-125,7625,0,7625",
	"20:-6400,6400,-6500,6250",
	"20:-6500,6250,-6500,4625",
	"14:-4993,-5999,-5125,-5875",
	"14:-5125,-5875,-5375,-5750",
	"14:-5819,-5897,-5750,-6000",
	"14:-5750,-6000,-5500,-6125",
	"14:-1261,-7006,-1375,-7125",
	"14:-1375,-7125,-1625,-7250",
	"14:-1633,-6835,-1625,-7000",
	"14:-1625,-7000,-1375,-7125",
	"14:-4575,-6013,-4606,-6005,-4628,-5996,-4780,-5922,-4839,-5897,-4885,-5882,-4924,-5875,-5125,-5875",
	"14:-4364,-7197,-4371,-7308,-4360,-7330,-4354,-7334,-4331,-7340,-4323,-7339,-4284,-7329,-4220,-7298,-4158,-7282,-4094,-7281,-4032,-7297,-3718,-7453,-3667,-7475,-3621,-7491,-3574,-7500,-3375,-7500",
	"14:7264,-4768,7375,-4625",
	"14:7375,-4625,7375,-4426,7368,-4386,7350,-4333,7328,-4282,7250,-4125",
	"14:7506,-3942,7428,-3902,7384,-3886,7361,-3880,7329,-3875,7250,-3875",
	"14:7128,-1023,7250,-1125",
	"14:6776,-605,6835,-691,6862,-720,6888,-738,6918,-749,7375,-750",
	"14:7450,6472,7402,6408,7390,6387,7380,6357,7375,6325,7375,6125",
	"14:7061,6386,7125,6250",
	"14:2269,7300,2256,7189,2239,7153,2224,7135,2202,7111,2157,7079,2000,7000",
	"14:2000,7000,1750,6875",
	"14:1631,7515,1735,7394,1829,7296,1859,7259,1890,7212,1921,7157,2000,7000",
	"14:-2660,7526,-2500,7500",
	"14:-2500,7500,-2000,7500",
	"14:-2639,7120,-2500,7250",
	"14:-2500,7250,-2500,7500",
	"14:-6484,6855,-6500,6750",
	"14:-6500,6750,-6500,6250",
	"14:-6855,6770,-6750,6750",
	"14:-6750,6750,-6500,6750",
	"14:-7532,1959,-7375,1875",
	"14:-7172,1941,-7221,1900,-7242,1888,-7264,1880,-7296,1875,-7375,1875",
	"14:-7045,-1285,-7125,-1375",
	"14:-7125,-1375,-7125,-1500",
	"14:-7223,-888,-7240,-959,-7248,-1015,-7250,-1079,-7245,-1103,-7226,-1164,-7204,-1216,-7125,-1375",
	"14:6342,-2556,6362,-2675,6372,-2747,6375,-2795,6375,-2875",
	"14:6814,-3331,7000,-3375",
	"14:7000,-3375,7250,-3375",
	"14:-3854,-962,-3750,-875",
	"14:-2728,3547,-2820,3518,-2851,3510,-2890,3503,-2922,3500,-4250,3500",
	"14:-5570,2248,-5526,2172,-5499,2142,-5455,2108,-5407,2079,-5343,2046,-5287,2014,-5241,1983,-5203,1953,-4875,1625",
	"14:-4364,5152,-4292,5056,-4236,4989,-4203,4953,-4000,4750",
	"14:-2500,6960,-2500,7250",
	"14:-3876,-5402,-4000,-5500",
	"14:-6317,-4246,-6276,-4324,-6256,-4349,-6237,-4363,-6230,-4367,-6207,-4374,-6167,-4376,-6128,-4384,-6082,-4400,-6031,-4422,-5974,-4451,-5947,-4469,-5914,-4492,-5869,-4537,-5824,-4603,-5798,-4653,-5776,-4705,-5758,-4758,-5750,-4797,-5750,-4949,-5733,-4985,-5705,-5014,-5659,-5045,-5553,-5102,-5492,-5141,-5454,-5171,-5375,-5250",
	"14:1351,-4968,1446,-4909,1475,-4895,1513,-4881,1552,-4875,1576,-4875,1616,-4882,1661,-4898,1720,-4923,1785,-4954,1833,-4960,1878,-4947,1885,-4943,1919,-4909,1952,-4845,1985,-4799,1995,-4786,2040,-4741,2092,-4704,2250,-4625",
	"14:-1749,-2535,-1875,-2625",
	"14:952,2529,1056,2587,1103,2617,1171,2672,1250,2750",
	"14:-288,7059,-265,7177,-249,7231,-223,7299,-149,7460,-134,7505,-126,7545,-125,7625",
	"14:1247,3615,1375,3500",
	"14:3202,-817,3250,-1000",
	"14:3250,-1000,3329,-1079,3367,-1109,3434,-1152,3533,-1204,3589,-1236,3635,-1268,3673,-1298,3707,-1331,3758,-1370,3840,-1420,3904,-1452,3960,-1484,4013,-1520,4044,-1545,4078,-1578,4122,-1613,4162,-1640,4204,-1664,4282,-1704,4331,-1732,4384,-1767,4422,-1797,4750,-2125",
	"14:4750,-2125,4875,-2250",
	"14:3893,848,3807,789,3772,756,3738,712,3700,651,3662,571,3634,496,3626,457,3625,425,3618,386,3600,333,3581,289,3296,-285,3281,-347,3282,-411,3296,-466,3344,-567,3365,-627,3375,-674,3375,-698,3366,-745,3351,-791,3329,-842,3250,-1000",
	"14:3342,2591,3245,2629,3094,2703,3042,2740,3030,2751,2991,2791,2954,2843,2921,2907,2899,2959,2884,3004,2876,3043,2875,3075,2868,3114,2850,3168,2828,3219,2671,3534,2649,3585,2634,3631,2625,3670,2625,3750",
	"14:7306,2928,7190,2894,7143,2884,7080,2875,7000,2875",
	"14:6173,4346,6125,4250",
	"14:4365,6928,4491,6877,4599,6826,5750,6250",
	"14:6891,-3112,6960,-3200,6981,-3234,6990,-3256,7000,-3295,7000,-3375",
	"14:3642,-3742,3550,-3666,3529,-3642,3508,-3607,3500,-3577,3500,-3545,3493,-3513,3476,-3460,3454,-3409,3416,-3329,3400,-3293,3384,-3247,3376,-3208,3375,-3176,3371,-3153,3366,-3129,3353,-3091,3329,-3032,3250,-2875",
	"14:-1987,1123,-1875,1250",
	"14:-1875,1250,-1796,1329,-1758,1359,-1691,1402,-1592,1454,-1537,1486,-1472,1532,-1453,1547,-1250,1750",
	"14:4899,-6849,5000,-6750",
	"14:5000,-6750,5079,-6593,5111,-6537,5137,-6497,5172,-6453,5206,-6420,5244,-6390,5290,-6359,5346,-6327,6154,-5923,6207,-5887,6235,-5858,6249,-5830,6250,-5798,6256,-5775,6272,-5738,6295,-5706,6328,-5672,6358,-5634,6390,-5588,6421,-5532,6579,-5218,6607,-5169,6633,-5129,6672,-5078,6949,-4801,6992,-4766,7039,-4734,7094,-4703,7159,-4671,7210,-4649,7256,-4633,7295,-4625,7375,-4625",
	"14:360,-272,250,-125",
	"14:1212,-2629,1250,-2750",
	"14:-7075,4401,-7028,4464,-7013,4492,-7006,4515,-7000,4546,-7000,4625",
	"14:3223,4777,3162,4683,3134,4644,3082,4583,3043,4542,3014,4505,2983,4458,2948,4395,2625,3750",
	"14:-895,4823,-882,4777,-866,4759,-827,4730,-779,4702,375,4125",
	"14:-3867,-3166,-3951,-3140,-3986,-3123,-4020,-3100,-4050,-3075,-4078,-3047,-4122,-3012,-4162,-2986,-4210,-2958,-4282,-2922,-4334,-2884,-4384,-2834,-4421,-2782,-4500,-2625",
	"14:-1714,-4570,-1736,-4444,-1728,-4405,-1702,-4365,-1652,-4326,-1344,-4172,-1285,-4147,-1240,-4132,-1201,-4125,-1169,-4126,-1130,-4134,-1084,-4149,-1033,-4171,-968,-4203,-914,-4219,-867,-4218,-830,-4204,-750,-4125",
	"14:-5453,311,-5625,250",
	"14:745,-6830,671,-6781,643,-6766,612,-6756,581,-6750,549,-6750,502,-6760,434,-6785,340,-6829,278,-6844,214,-6842,160,-6829,95,-6797,41,-6782,-7,-6781,-44,-6796,-79,-6829,-116,-6859,-163,-6890,-219,-6922,-283,-6954,-335,-6976,-380,-6991,-420,-7000,-452,-7000,-499,-7010,-551,-7029,-653,-7076,-668,-7081,-723,-7094,-779,-7094,-841,-7079,-906,-7047,-968,-7032,-1032,-7031,-1094,-7047,-1166,-7082,-1210,-7101,-1256,-7116,-1295,-7125,-1375,-7125",
	"14:-3776,1978,-3838,1992,-3868,2002,-3920,2024,-4035,2080,-4086,2102,-4131,2117,-4170,2125,-4625,2125",
	"14:-4635,7131,-4710,7047,-4734,7026,-4769,7007,-4800,7000,-4953,7000,-4992,6992,-5038,6977,-5198,6904,-5258,6883,-5298,6875,-5578,6875,-5594,6872,-5617,6867,-5670,6849,-5838,6773,-5884,6758,-5923,6750,-6500,6750",
	"14:-6868,-7301,-6872,-7189,-6866,-7142,-6850,-7088,-6827,-7028,-6673,-6720,-6641,-6665,-6605,-6612,-6580,-6581,-6546,-6546,-6512,-6502,-6485,-6462,-6461,-6421,-6421,-6343,-6390,-6296,-6362,-6268,-6334,-6253,-6326,-6250,-6294,-6250,-6255,-6241,-6210,-6226,-6158,-6204,-5750,-6000",
	"14:2190,1160,2250,1250",
	"14:2250,1250,2171,1408,2156,1470,2157,1534,2171,1589,2202,1654,2227,1713,2242,1759,2250,1798,2250,1830,2242,1869,2226,1915,2183,2010,2172,2031,2129,2090,2084,2134,2031,2172,1959,2207,1915,2226,1870,2241,1830,2250,1750,2250",
	"14:4636,-2133,4750,-2125",
	"14:-158,-3891,-250,-4000",
	"14:-1564,-600,-1676,-615,-1719,-634,-1762,-670,-1795,-716,-1847,-815,-1890,-882,-1920,-920,-1954,-954,-1984,-992,-2019,-1045,-2047,-1094,-2330,-1660,-2358,-1709,-2389,-1756,-2419,-1793,-2458,-1834,-2483,-1865,-2514,-1912,-2546,-1967,-2625,-2125",
	"14:5127,3118,5203,3200,5246,3235,5292,3267,5460,3359,5507,3390,5544,3420,5578,3453,5616,3483,5662,3514,5732,3554,6375,3875",
	"14:-796,2798,-875,2625",
	"14:-5139,-2108,-5051,-2119,-4988,-2124,-4795,-2125,-4756,-2133,-4710,-2149,-4652,-2174,-4594,-2203,-4539,-2235,-4499,-2261,-4454,-2296,-4375,-2375",
	"14:-2760,5227,-2828,5315,-2857,5343,-2890,5365,-2920,5374,-3750,5375",
	"14:-6810,-435,-6773,-321,-6743,-274,-6709,-240,-6657,-204,-6500,-125",
	"14:3202,-5933,3308,-5897,3360,-5877,3412,-5855,3534,-5796,3588,-5781,3628,-5781,3636,-5782,3672,-5798,3706,-5832,3736,-5869,3767,-5916,3794,-5964,3827,-6029,3864,-6081,3914,-6132,3927,-6142,3972,-6174,4280,-6327,4335,-6359,4401,-6405,4425,-6425,4454,-6453,4491,-6483,4537,-6514,4593,-6546,5000,-6750",
	"14:-2117,-5972,-2039,-5992,-2010,-6005,-1983,-6022,-1952,-6048,-1794,-6206,-1765,-6244,-1738,-6284,-1702,-6346,-1548,-6654,-1523,-6712,-1508,-6758,-1500,-6797,-1500,-6829,-1508,-6860,-1527,-6895,-1546,-6921,-1625,-7000",
	"14:617,7088,750,7125",
	"14:-2072,134,-2026,209,-2013,238,-2004,268,-2000,300,-1999,332,-1991,371,-1976,416,-1954,468,-1922,532,-1900,583,-1884,628,-1876,668,-1875,1250",
	"14:-435,2065,-475,2178,-495,2222,-526,2270,-551,2301,-875,2625",
	"14:-3644,4460,-3709,4562,-3736,4592,-3768,4615,-3799,4625,-4000,4625",
	"14:2705,755,2632,869,2547,1032,2504,1090,2459,1134,2407,1171,2250,1250",
	"14:6878,6687,6876,6568,6868,6537,6856,6517,6850,6511,6829,6500,6750,6500",
	"14:-6730,7088,-6743,7033,-6749,6984,-6750,6750",
	"14:1508,-2399,1625,-2500",
	"14:5117,5338,5202,5362,5269,5388,5342,5421,5500,5500",
}

local CELL = 128 -- one vegetation.plan() area
local SECTOR = 8 -- cells per sector side; one sector is planned, applied and finished as a whole
local HALF = 8000
local MAP_EDGE = 7940
local GRID = 8 -- grid of the building mask
local APPLY_LIMIT = 1200 -- items per vegetation.apply(); the module caps a plan at 1500

local HARD_STOP_MB = 93
local BYTES_PER_INSTANCE = 55 -- measured: 25,269 scattered instances serialize to 1.33 MB
local MAX_SECONDS = 150

local WANDER = 20 -- Adapter.ENEMY_WANDER_RADIUS
local TRUNK_GAP = 14
local MAX_SLOPE_Y = math.cos(math.rad(30))

local START_RADIUS, EXTRACTION_RADIUS, LOOT_RADIUS = 40, 40, 14

local GROVE_SHARE = 0.25 -- part of the budget for woods away from roads and places
local INSTANCES = { tree = 3, bush = 2, rock = 2 } -- estimate per object: model, one mesh, trunk collider

-- Densities are objects per 100 x 100 studs. threshold: forest where the noise is above it. budget and debrisBudget
-- are instances; fill asks for more than the budget because water, slopes and the camp rules drop a part (measured on
-- the design height map). All budgets together are 174,000 (9.6 MB at BYTES_PER_INSTANCE); size() stops at the limit.
local REGIONS = {
	humans = {
		realm = "Menschen",
		seed = 1101,
		fill = 1.2,
		budget = 60000,
		threshold = -0.02,
		tree = 6,
		bush = 5,
		rock = 0.4,
		meadowBush = 1.2,
		meadowRock = 0.1,
		roadMaterials = { "Cobblestone", "Ground", "Mud" },
		path = "Ground",
		pathSources = { "Grass", "LeafyGrass", "Mud", "Sand" },
		floor = "LeafyGrass",
		floorSources = { "Grass" },
	},
	elves = {
		realm = "Elfen",
		seed = 2203,
		fill = 1.15,
		budget = 60000,
		threshold = -0.1,
		tree = 7,
		bush = 5,
		rock = 0.3,
		meadowBush = 1.5,
		meadowRock = 0.1,
		roadMaterials = { "Cobblestone", "Ground", "Mud" },
		path = "Ground",
		pathSources = { "Grass", "LeafyGrass", "Mud", "Sand" },
		floor = "LeafyGrass",
		floorSources = { "Grass" },
	},
	dwarves = {
		realm = "Zwerge",
		seed = 3307,
		fill = 2.2,
		budget = 22000,
		threshold = 0.05,
		tree = 6,
		bush = 2,
		rock = 1.2,
		meadowBush = 0.5,
		meadowRock = 0.4,
		roadMaterials = { "Cobblestone", "Mud" },
		path = "Mud",
		pathSources = { "Grass", "LeafyGrass", "Ground", "Rock", "Slate", "Snow" },
		floor = "Ground",
		floorSources = { "Grass", "LeafyGrass" },
	},
	orcs = {
		realm = "Orks",
		seed = 4409,
		fill = 1.3,
		budget = 22000,
		debrisBudget = 10000,
		threshold = 0.05,
		tree = 4,
		bush = 3,
		rock = 1,
		meadowBush = 0.6,
		meadowRock = 0.4,
		roadMaterials = { "Cobblestone" }, -- bare ground and mud are the natural floor of the Ashland
		path = "Sandstone",
		pathSources = { "Ground", "Mud", "Basalt", "Grass", "LeafyGrass", "Rock" },
		floor = "Basalt",
		floorSources = { "Ground", "Mud", "Sandstone", "Grass", "LeafyGrass" },
	},
}
local NEVER_PLANT = { Water = true, CrackedLava = true, Ice = true, Glacier = true }

-- ---------------------------------------------------------------------------------------------- small helpers

local lastYield = 0
local function breathe()
	if os.clock() - lastYield > 0.03 then
		task.wait()
		lastYield = os.clock()
	end
end

local function newRng(seed)
	local state = math.floor(seed) % 2147483646 + 1
	local rng = {}
	function rng.float()
		state = state * 48271 % 2147483647
		return state / 2147483647
	end
	function rng.range(a, b)
		return a + (b - a) * rng.float()
	end
	for _ = 1, 4 do
		rng.float()
	end
	return rng
end

-- 0..1, the same for the same cell.
local function cellHash(ix, iz, seed)
	return newRng(seed * 7919 + ix * 5003 + iz * 104729).float()
end

local function noise(x, z, size, seed)
	return math.noise(x / size + 0.37, z / size + 0.61, seed * 0.137)
end

-- Large connected woods with ragged edges.
local function woodNoise(spec, x, z)
	return noise(x, z, 430, spec.seed) + 0.45 * noise(x, z, 140, spec.seed + 1)
end

local function segmentDistance(s, x, z)
	local t = if s.len2 > 0 then math.clamp(((x - s.x) * s.dx + (z - s.z) * s.dz) / s.len2, 0, 1) else 0
	local dx, dz = x - s.x - s.dx * t, z - s.z - s.dz * t
	return math.sqrt(dx * dx + dz * dz)
end

-- Spatial hash for anything with an x, z anchor; near() returns what may lie within bucket size.
local function newIndex(size)
	local buckets = {}
	local index = {}
	local function key(ix, iz)
		return ix * 65536 + iz
	end
	function index.add(item, x, z)
		local k = key(math.floor(x / size), math.floor(z / size))
		buckets[k] = buckets[k] or {}
		table.insert(buckets[k], item)
	end
	-- Calls fn(item) for the 3 x 3 buckets around the point; stops when fn returns true.
	function index.any(x, z, fn)
		local cx, cz = math.floor(x / size), math.floor(z / size)
		for ix = cx - 1, cx + 1 do
			for iz = cz - 1, cz + 1 do
				local bucket = buckets[key(ix, iz)]
				if bucket ~= nil then
					for _, item in bucket do
						if fn(item) then
							return true
						end
					end
				end
			end
		end
		return false
	end
	return index
end

-- Polylines { half, points = { x, z, ... } } as pieces of at most 80 studs; reach of the index is 320 studs.
local LINE_REACH = 320
local function newLines()
	local index = newIndex(LINE_REACH + 80)
	local lines = {}
	function lines.add(half, points)
		for i = 1, #points - 3, 2 do
			local dx, dz = points[i + 2] - points[i], points[i + 3] - points[i + 1]
			local n = math.max(1, math.ceil(math.sqrt(dx * dx + dz * dz) / 80))
			for k = 0, n - 1 do
				local s =
					{ x = points[i] + dx * k / n, z = points[i + 1] + dz * k / n, dx = dx / n, dz = dz / n }
				s.half = half
				s.len2 = s.dx * s.dx + s.dz * s.dz
				index.add(s, s.x + s.dx / 2, s.z + s.dz / 2)
			end
		end
	end
	-- Distance to the nearest edge (negative on the line); LINE_REACH when nothing is that near.
	function lines.distance(x, z)
		local best = LINE_REACH
		index.any(x, z, function(s)
			best = math.min(best, segmentDistance(s, x, z) - s.half)
			return false
		end)
		return best
	end
	return lines
end

local function parseNumbers(text)
	local out = {}
	for number in string.gmatch(text, "-?[%d%.]+") do
		table.insert(out, tonumber(number))
	end
	return out
end

local function materialSet(names)
	local set = {}
	for _, name in names do
		set[name] = true
	end
	return set
end

local function fail(message)
	return { ok = false, error = message }
end

-- ---------------------------------------------------------------------------------------------- world access

local function sibling(name)
	return require(script.Parent[name])
end

local function eldoria(name)
	return require(game:GetService("ReplicatedStorage").Eldoria[name])
end

local terrainParams
-- First terrain or water surface from above.
local function groundHit(x, z)
	if terrainParams == nil then
		terrainParams = RaycastParams.new()
		terrainParams.FilterType = Enum.RaycastFilterType.Include
		terrainParams.FilterDescendantsInstances = { workspace.Terrain }
		terrainParams.IgnoreWater = false
	end
	return workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), terrainParams)
end

local function natureFolder(create)
	local root = workspace:FindFirstChild("VierReiche_Natur")
	if root == nil and create then
		root = Instance.new("Folder")
		root.Name = "VierReiche_Natur"
		root.Parent = workspace
	end
	return root
end

local function outputFolder(name, create)
	local root = natureFolder(create)
	local folder = if root then root:FindFirstChild(name) else nil
	if folder == nil and create then
		folder = Instance.new("Folder")
		folder.Name = name
		folder.Parent = root
	end
	return folder
end

local function guardRun(region)
	if REGIONS[region] == nil then
		return "unknown region " .. tostring(region)
	end
	if game:GetService("RunService"):IsRunning() then
		return "run this in Edit mode, not during a playtest"
	end
	if workspace:FindFirstChild("VierReiche") == nil then
		return "workspace.VierReiche is missing: buildings and places could not be avoided"
	end
	return nil
end

local function markersOf(tag)
	local out = {}
	for _, inst in game:GetService("CollectionService"):GetTagged(tag) do
		if inst:IsDescendantOf(workspace) then
			local at = if inst:IsA("BasePart")
				then inst.CFrame.Position
				elseif inst:IsA("Model") then inst:GetPivot().Position
				else nil
			if at ~= nil then
				local radius = inst:GetAttribute("Radius")
				table.insert(out, {
					x = at.X,
					z = at.Z,
					radius = if type(radius) == "number" then radius else 0,
					guard = inst:GetAttribute("GuardSite"),
					instance = inst,
				})
			end
		end
	end
	return out
end

local START_MARGIN = 8 -- a start keeps this much free beyond its radius (no enemy anchors there)

-- The area an enemy camp holds its enemies to, as the game computes it (ForestScatterRules.areaOf / RealmPlan).
local function campReach(marker, spawnRadius)
	local rules = eldoria("ForestScatterRules")
	local farthest = spawnRadius
	if marker.instance ~= nil then
		for _, child in marker.instance:GetChildren() do
			if child.Name == "SpawnPoint" and child:IsA("BasePart") then
				local p = child.CFrame.Position
				farthest = math.max(farthest, math.sqrt((p.X - marker.x) ^ 2 + (p.Z - marker.z) ^ 2))
			end
		end
	end
	local inst = marker.instance
	local own = if inst ~= nil then inst:GetAttribute("GuardRadius") else nil
	local leash = if inst ~= nil then inst:GetAttribute("LeashRange") else nil
	return rules.enemyReach(rules.areaOf(own, leash, farthest))
end

-- An unguarded loot container is where RealmPlan would compute a camp (guard link as in RealmLayout.guardOf).
local function isGuarded(container, sites)
	if type(container.guard) == "string" and container.guard ~= "" then
		return true
	end
	local ancestor = container.instance.Parent
	while ancestor ~= nil do
		if sites[ancestor.Name] then
			return true
		end
		ancestor = ancestor.Parent
	end
	return false
end

local function readCamps(loot)
	local camps, sites, normal = {}, {}, 0
	local function add(marker, spawnRadius)
		local radius = math.max(marker.radius, spawnRadius)
		table.insert(camps, {
			x = marker.x,
			z = marker.z,
			trunkFree = radius + WANDER,
			exclusion = campReach(marker, spawnRadius),
		})
	end
	for _, marker in markersOf("EnemyCamp") do
		if type(marker.guard) == "string" and marker.guard ~= "" then
			sites[marker.guard] = true
			add(marker, 80)
		else
			normal += 1
			add(marker, 32)
		end
	end
	if normal == 0 then
		for _, container in loot do
			if not isGuarded(container, sites) then
				add(container, 32)
			end
		end
	end
	return camps
end

-- Buildings of workspace.VierReiche: an occupancy grid of every part, and one disc per place.
local function readBuildings()
	local occupied, discs, byId = {}, {}, {}
	for _, child in workspace.VierReiche:GetChildren() do
		local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
		local list = child:GetDescendants()
		table.insert(list, child)
		for _, part in list do
			if part:IsA("BasePart") then
				local cf, size = part.CFrame, part.Size
				local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
				local hx = (math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(l.X) * size.Z) / 2
				local hz = (math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(l.Z) * size.Z) / 2
				local x, z = cf.Position.X, cf.Position.Z
				x0, x1 = math.min(x0, x - hx), math.max(x1, x + hx)
				z0, z1 = math.min(z0, z - hz), math.max(z1, z + hz)
				for ix = math.floor((x - hx - 2) / GRID), math.floor((x + hx + 2) / GRID) do
					for iz = math.floor((z - hz - 2) / GRID), math.floor((z + hz + 2) / GRID) do
						occupied[ix * 65536 + iz] = true
					end
				end
			end
			breathe()
		end
		-- Places are named after their POI id. Everything else (surroundings, bridges, markers) only counts by part.
		local kind = string.match(child.Name, "^(%l+)_")
		local isPlace = kind ~= nil and kind ~= "forest"
		if isPlace and x1 > x0 then
			local disc = { id = child.Name, x = (x0 + x1) / 2, z = (z0 + z1) / 2 }
			disc.r = math.max(x1 - x0, z1 - z0) / 2
			byId[disc.id] = disc
			table.insert(discs, disc)
		end
	end
	for _, poi in eldoria("NavRealmData").realms.four.pois do
		local disc = byId[poi.id]
		if disc == nil then
			table.insert(discs, { id = poi.id, x = poi.x, z = poi.z, r = poi.radius })
		else
			disc.x, disc.z, disc.r = poi.x, poi.z, math.max(poi.radius, disc.r)
		end
	end
	table.sort(discs, function(a, b)
		return a.id < b.id
	end)
	return occupied, discs
end

-- Everything that keeps the ground free. Built fresh per call, so moved markers and new buildings count.
local function newContext(region)
	local spec = REGIONS[region]
	local regions = sibling("RealmRegions")
	local occupied, discs = readBuildings()
	local loot = markersOf("LootContainer")
	local ctx = {
		region = region,
		spec = spec,
		discs = discs,
		camps = readCamps(loot),
		spawns = {},
		points = {}, -- spawns, extraction points and loot with their own keep-out radius
		roads = newLines(),
		paths = newLines(),
	}
	for _, text in ROADS do
		local width, points = string.match(text, "^(%d+):(.*)$")
		ctx.roads.add(tonumber(width) / 2, parseNumbers(points))
	end
	for _, tag in { "SpawnZone", "RunStart" } do
		for _, m in markersOf(tag) do
			local r = math.max(m.radius, START_RADIUS)
			table.insert(ctx.points, { x = m.x, z = m.z, r = r })
			table.insert(ctx.spawns, { x = m.x, z = m.z, trunkFree = r, exclusion = r + START_MARGIN })
		end
	end
	for _, m in markersOf("ExtractionPoint") do
		table.insert(ctx.points, { x = m.x, z = m.z, r = math.max(m.radius, EXTRACTION_RADIUS) })
	end
	for _, m in loot do
		table.insert(ctx.points, { x = m.x, z = m.z, r = LOOT_RADIUS })
	end
	for _, camp in ctx.camps do
		table.insert(ctx.points, { x = camp.x, z = camp.z, r = LOOT_RADIUS })
	end

	local discIndex, pointIndex, zoneIndex = newIndex(1024), newIndex(256), newIndex(512)
	for _, disc in discs do
		discIndex.add(disc, disc.x, disc.z)
	end
	for _, point in ctx.points do
		pointIndex.add(point, point.x, point.z)
	end
	for _, list in { ctx.camps, ctx.spawns } do
		for _, zone in list do
			zoneIndex.add(zone, zone.x, zone.z)
		end
	end

	function ctx.occupied(x, z)
		return occupied[math.floor(x / GRID) * 65536 + math.floor(z / GRID)] == true
	end
	-- Distance to the edge of the nearest place (negative inside), at most 1024.
	function ctx.placeDistance(x, z)
		local best = 1024
		discIndex.any(x, z, function(disc)
			best = math.min(best, math.sqrt((x - disc.x) ^ 2 + (z - disc.z) ^ 2) - disc.r)
			return false
		end)
		return best
	end
	-- True when a spawn, extraction point, loot container or camp marker is nearer than its keep-out + pad.
	function ctx.nearPoint(x, z, pad)
		return pointIndex.any(x, z, function(p)
			return (x - p.x) ^ 2 + (z - p.z) ^ 2 < (p.r + pad) ^ 2
		end)
	end
	-- True when (x, z) lies inside zone[field] + pad of a camp or spawn.
	function ctx.inZone(field, x, z, pad)
		return zoneIndex.any(x, z, function(zone)
			return (x - zone.x) ^ 2 + (z - zone.z) ^ 2 < (zone[field] + pad) ^ 2
		end)
	end
	function ctx.inRegion(x, z)
		return math.abs(x) <= MAP_EDGE
			and math.abs(z) <= MAP_EDGE
			and regions.contains(region, x - 7, z)
			and regions.contains(region, x + 7, z)
			and regions.contains(region, x, z - 7)
			and regions.contains(region, x, z + 7)
	end
	-- Free ground as far as the plan data knows; pad = half size of what should stand there.
	function ctx.free(x, z, pad)
		return ctx.inRegion(x, z)
			and not ctx.occupied(x, z)
			and ctx.placeDistance(x, z) >= 6 + pad
			and not ctx.nearPoint(x, z, 6 + pad)
			and ctx.roads.distance(x, z) >= 3 + pad
			and ctx.paths.distance(x, z) >= 2 + pad
	end

	local banned = materialSet(spec.roadMaterials)
	-- The sampleHeight of vegetation.plan(): terrain height, or nil where nothing may grow.
	function ctx.sampleHeight(x, z)
		if not ctx.free(x, z, 0) then
			return nil
		end
		local hit = groundHit(x, z)
		if hit == nil or hit.Normal.Y < MAX_SLOPE_Y then
			return nil
		end
		local name = hit.Material.Name
		if NEVER_PLANT[name] or banned[name] then
			return nil
		end
		return hit.Position.Y
	end
	return ctx
end

local function loadPaths(region, ctx)
	local folder = outputFolder(region .. "_Pfade", false)
	if folder == nil then
		return nil
	end
	local list = {}
	for i = 1, #folder:GetChildren() do
		local value = folder:FindFirstChild("Pfad_" .. i)
		if value ~= nil then
			local points = parseNumbers(value.Value)
			table.insert(list, points)
			ctx.paths.add(2.5, points)
		end
	end
	return list, folder:GetAttribute("Fertig") == true
end

-- ---------------------------------------------------------------------------------------------- layout

local function fade(distance, full, zero)
	return math.clamp((zero - distance) / (zero - full), 0, 1)
end

-- Cells to plant, best first, cut at the instance budget. Woods and meadows lie along roads and around places; far from
-- both only the strongest woods stay as lone groves, up to GROVE_SHARE.
local function buildLayout(ctx)
	local spec = ctx.spec
	local all = {}
	local units = CELL * CELL / 10000
	for ix = 0, 2 * HALF / CELL - 1 do
		for iz = 0, 2 * HALF / CELL - 1 do
			local x, z = -HALF + (ix + 0.5) * CELL, -HALF + (iz + 0.5) * CELL
			local near = math.max(
				fade(ctx.roads.distance(x, z), 90, 300),
				fade(ctx.placeDistance(x, z), 110, 320),
				fade(ctx.paths.distance(x, z), 50, 200)
			)
			local threshold = spec.threshold + (if near > 0.05 then 0 else 0.3)
			local wood, meadow = 0, 0
			for i = 0, 4 do
				for j = 0, 4 do
					local sx, sz = x + (i - 2) * CELL / 5, z + (j - 2) * CELL / 5
					if ctx.free(sx, sz, 0) then
						if woodNoise(spec, sx, sz) > threshold then
							wood += 1 / 25
						else
							meadow += 1 / 25
						end
					end
				end
			end
			if near <= 0.05 then
				meadow = 0
			end
			if wood + meadow > 0 then
				local dense = 0.75 + 0.5 * near
				local cell =
					{ ix = ix, iz = iz, x = x, z = z, threshold = threshold, dense = dense, wood = wood }
				cell.meadow = meadow
				cell.objects = units
					* dense
					* (
						wood * (spec.tree + spec.bush + spec.rock)
						+ meadow * (spec.meadowBush + spec.meadowRock)
					)
				cell.instances = units
					* dense
					* (
						wood
							* (spec.tree * INSTANCES.tree + spec.bush * INSTANCES.bush + spec.rock * INSTANCES.rock)
						+ meadow * (spec.meadowBush * INSTANCES.bush + spec.meadowRock * INSTANCES.rock)
					)
				if near > 0.05 then
					cell.rank = near + 0.35 * wood + 0.05 * cellHash(ix, iz, spec.seed)
				else -- groves are chosen in blocks of 3 x 3 cells, so they spread over the open land
					cell.grove = true
					cell.rank = cellHash(math.floor(ix / 3), math.floor(iz / 3), spec.seed)
				end
				table.insert(all, cell)
			end
		end
		breathe()
	end
	table.sort(all, function(a, b)
		if a.rank ~= b.rank then
			return a.rank > b.rank
		end
		return a.ix * 1000 + a.iz < b.ix * 1000 + b.iz
	end)
	local limit = spec.budget * spec.fill
	local cells, sum, objects = {}, 0, 0
	for _, groves in { true, false } do
		local stop = if groves then limit * GROVE_SHARE else limit
		for _, cell in all do
			if (cell.grove == true) == groves then
				if sum + cell.instances > stop then
					break
				end
				sum += cell.instances
				objects += cell.objects
				table.insert(cells, cell)
			end
		end
	end
	return cells, { candidates = #all, instances = sum, objects = objects }
end
local function sectorsOf(cells)
	local byName, list = {}, {}
	for _, cell in cells do
		local sx, sz = math.floor(cell.ix / SECTOR), math.floor(cell.iz / SECTOR)
		local name = string.format("Sektor_%02d_%02d", sx, sz)
		local sector = byName[name]
		if sector == nil then
			sector = { name = name, cells = {}, objects = 0 }
			sector.x = -HALF + (sx + 0.5) * SECTOR * CELL
			sector.z = -HALF + (sz + 0.5) * SECTOR * CELL
			sector.half = SECTOR * CELL / 2 - TRUNK_GAP / 2
			byName[name] = sector
			table.insert(list, sector)
		end
		table.insert(sector.cells, cell)
		sector.objects += cell.objects
	end
	table.sort(list, function(a, b)
		return if a.objects ~= b.objects then a.objects > b.objects else a.name < b.name
	end)
	return list
end

-- ---------------------------------------------------------------------------------------------- size

function M.size(opts)
	opts = opts or {}
	local out = { ok = true, total = 0 }
	local service = game:GetService("SerializationService")
	for key, inst in
		{
			vierReiche = workspace:FindFirstChild("VierReiche") or false,
			natur = natureFolder(false) or false,
			terrain = if type(opts.terrainMB) == "number" then false else workspace.Terrain,
		}
	do
		out[key] = 0
		if inst then
			local ok, result = pcall(function()
				return buffer.len(service:SerializeInstancesAsync({ inst })) / 1000000
			end)
			if not ok then
				return fail(string.format("size of %s could not be measured: %s", key, tostring(result)))
			end
			out[key] = result
		end
		task.wait()
	end
	if type(opts.terrainMB) == "number" then
		out.terrain = opts.terrainMB
	end
	out.total = out.vierReiche + out.natur + out.terrain
	return out
end

local function roomFor(opts)
	local size = M.size(opts)
	if size.ok and size.total >= HARD_STOP_MB then
		return fail(string.format("refused: %.1f MB, the hard stop is %d MB", size.total, HARD_STOP_MB))
	end
	return size
end

local function estimatedMB(instances)
	return instances * BYTES_PER_INSTANCE / 1000000
end

function M.preview(region)
	local problem = guardRun(region)
	if problem then
		return fail(problem)
	end
	local ctx = newContext(region)
	local paths, painted = loadPaths(region, ctx)
	local cells, sum = buildLayout(ctx)
	return {
		ok = true,
		cells = #cells,
		candidates = sum.candidates,
		sectors = #sectorsOf(cells),
		objects = math.floor(sum.objects),
		instances = math.floor(sum.instances),
		estimatedMB = estimatedMB(ctx.spec.budget + (ctx.spec.debrisBudget or 0)),
		budget = ctx.spec.budget,
		debrisBudget = ctx.spec.debrisBudget or 0,
		camps = #ctx.camps,
		spawns = #ctx.spawns,
		places = #ctx.discs,
		paths = if paths then #paths else 0,
		painted = painted == true,
	}
end

-- ---------------------------------------------------------------------------------------------- paint

local TERRAIN_CELL = 4

-- Paints a set of 4 stud columns { [key] = { ix, iz } }. Only ReplaceMaterial with listed source materials: the shape,
-- water and every other material (cobblestone roads) stay as they are.
local function paintColumns(ctx, columns, target, sources, stats)
	local allowed = materialSet(sources)
	local rows, seen = {}, {}
	for _, c in columns do
		local x, z = (c.ix + 0.5) * TERRAIN_CELL, (c.iz + 0.5) * TERRAIN_CELL
		if
			ctx.inRegion(x, z)
			and not ctx.occupied(x, z)
			and ctx.roads.distance(x, z) > TERRAIN_CELL
			and ctx.placeDistance(x, z) > 0
		then
			local hit = groundHit(x, z)
			local name = if hit then hit.Material.Name else nil
			if name ~= nil and allowed[name] then
				seen[name] = true
				rows[c.iz] = rows[c.iz] or {}
				table.insert(rows[c.iz], {
					ix = c.ix,
					low = math.floor((hit.Position.Y - 6) / TERRAIN_CELL),
					high = math.ceil((hit.Position.Y + 3) / TERRAIN_CELL),
				})
			end
		end
		breathe()
	end
	for iz, row in rows do
		table.sort(row, function(a, b)
			return a.ix < b.ix
		end)
		local from = 1
		for i = 1, #row do
			local here, after = row[i], row[i + 1]
			if
				after == nil
				or after.ix ~= here.ix + 1
				or after.low ~= here.low
				or after.high ~= here.high
			then
				local low = Vector3.new(row[from].ix, here.low, iz) * TERRAIN_CELL
				local high = Vector3.new(here.ix + 1, here.high, iz + 1) * TERRAIN_CELL
				for name in seen do
					local source = (Enum.Material :: any)[name]
					workspace.Terrain:ReplaceMaterial(
						Region3.new(low, high),
						TERRAIN_CELL,
						source,
						(Enum.Material :: any)[target]
					)
				end
				stats.columns += here.ix - row[from].ix + 1
				from = i + 1
			end
		end
		breathe()
	end
end

local function addDisc(columns, x, z, radius)
	for ix = math.floor((x - radius) / TERRAIN_CELL), math.floor((x + radius) / TERRAIN_CELL) do
		for iz = math.floor((z - radius) / TERRAIN_CELL), math.floor((z + radius) / TERRAIN_CELL) do
			local dx, dz = (ix + 0.5) * TERRAIN_CELL - x, (iz + 0.5) * TERRAIN_CELL - z
			if dx * dx + dz * dz <= radius * radius then
				columns[ix * 65536 + iz] = { ix = ix, iz = iz }
			end
		end
	end
end

-- A gently bent way from the edge of place a to the edge of place b, or nil when the ground does not allow it.
local function routePath(ctx, a, b, bend, seed)
	local dx, dz = b.x - a.x, b.z - a.z
	local length = math.sqrt(dx * dx + dz * dz)
	local ux, uz = dx / length, dz / length
	local from, to = a.r + 2, length - b.r - 2
	local steps = math.ceil((to - from) / 16)
	local points, lastY = {}, nil
	for i = 0, steps do
		local t = i / steps
		local along = from + (to - from) * t
		local side = math.sin(math.pi * t) * (bend * length + 22 * noise(along, seed * 3, 90, seed))
		local x, z = a.x + ux * along - uz * side, a.z + uz * along + ux * side
		local hit = groundHit(x, z)
		if
			hit == nil
			or NEVER_PLANT[hit.Material.Name]
			or not ctx.inRegion(x, z)
			or (i > 0 and i < steps and ctx.placeDistance(x, z) < 0)
			or (lastY ~= nil and math.abs(hit.Position.Y - lastY) > 11)
		then
			return nil
		end
		lastY = hit.Position.Y
		table.insert(points, math.floor(x + 0.5))
		table.insert(points, math.floor(z + 0.5))
	end
	return points
end

-- Footpaths between neighbouring places that no road joins directly.
local function planPaths(ctx)
	local own, pairsFound = {}, {}
	for _, disc in ctx.discs do
		if ctx.inRegion(disc.x, disc.z) then
			table.insert(own, disc)
		end
	end
	for i = 1, #own do
		for j = i + 1, #own do
			local a, b = own[i], own[j]
			local gap = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) - a.r - b.r
			if gap > 60 and gap < 1700 then
				table.insert(pairsFound, { a = a, b = b, gap = gap, order = i * 1000 + j })
			end
		end
	end
	table.sort(pairsFound, function(p, q)
		return if p.gap ~= q.gap then p.gap < q.gap else p.order < q.order
	end)
	local used, paths, skipped = {}, {}, 0
	for _, pair in pairsFound do
		local a, b = pair.a, pair.b
		if (used[a.id] or 0) < 3 and (used[b.id] or 0) < 3 then
			-- Nearly all of the way next to a road or an earlier footpath: no second way.
			local beside = 0
			for k = 1, 19 do
				local x, z = a.x + (b.x - a.x) * k / 20, a.z + (b.z - a.z) * k / 20
				if math.min(ctx.roads.distance(x, z), ctx.paths.distance(x, z)) < 45 then
					beside += 1
				end
			end
			if beside < 10 then
				local seed = ctx.spec.seed + pair.order
				local sign = if cellHash(pair.order, 1, ctx.spec.seed) < 0.5 then -1 else 1
				local points
				for _, bend in
					{ 0.08 * sign, -0.08 * sign, 0.18 * sign, -0.18 * sign, 0, 0.3 * sign, -0.3 * sign }
				do
					points = routePath(ctx, a, b, bend, seed)
					if points ~= nil then
						break
					end
				end
				if points ~= nil then
					table.insert(paths, points)
					ctx.paths.add(2.5, points)
					used[a.id] = (used[a.id] or 0) + 1
					used[b.id] = (used[b.id] or 0) + 1
				else
					skipped += 1
				end
			end
		end
		breathe()
	end
	return paths, skipped
end

local function storePaths(region, paths)
	local folder = outputFolder(region .. "_Pfade", true)
	folder:ClearAllChildren()
	for i, points in paths do
		local value = Instance.new("StringValue")
		value.Name = "Pfad_" .. i
		value.Value = table.concat(points, ",")
		value.Parent = folder
	end
	folder:SetAttribute("Weiter", 1)
	folder:SetAttribute("Fertig", false)
	return folder
end

function M.paint(region, opts)
	opts = opts or {}
	local problem = guardRun(region)
	if problem then
		return fail(problem)
	end
	local began, limit = os.clock(), opts.maxSeconds or MAX_SECONDS
	local ctx = newContext(region)
	local spec = ctx.spec
	local stats = { ok = true, columns = 0, patches = 0, noRoute = 0 }
	local paths, finished = loadPaths(region, ctx)
	if finished then
		stats.paths, stats.remaining = #paths, 0
		stats.note = "already painted; clear(region, { paths = true }) allows a new run"
		return stats
	end
	if paths == nil then
		paths, stats.noRoute = planPaths(ctx)
		storePaths(region, paths)
	end
	stats.paths = #paths
	local folder = outputFolder(region .. "_Pfade", true)
	local cells = buildLayout(ctx)
	local jobs = #paths + #cells
	local index = folder:GetAttribute("Weiter") or 1
	while index <= jobs and os.clock() - began < limit do
		local columns = {}
		if index <= #paths then
			local points = paths[index]
			for i = 1, #points - 3, 2 do
				local dx, dz = points[i + 2] - points[i], points[i + 3] - points[i + 1]
				local n = math.max(1, math.ceil(math.sqrt(dx * dx + dz * dz) / 3))
				for k = 0, n do
					local x, z = points[i] + dx * k / n, points[i + 1] + dz * k / n
					addDisc(columns, x, z, 3 + 0.8 * noise(x, z, 18, spec.seed))
				end
			end
			paintColumns(ctx, columns, spec.path, spec.pathSources, stats)
		else
			local cell = cells[index - #paths]
			local rng = newRng(spec.seed * 31 + cell.ix * 5003 + cell.iz * 104729)
			for _ = 1, 2 do
				local x, z = cell.x + rng.range(-50, 50), cell.z + rng.range(-50, 50)
				local radius = rng.range(12, 24)
				if woodNoise(spec, x, z) > cell.threshold and ctx.free(x, z, 0) then
					for k = 0, 2 do -- three overlapping discs make an uneven patch
						local angle = rng.range(0, 2 * math.pi) + k
						local off = radius * 0.6
						addDisc(
							columns,
							x + math.cos(angle) * off,
							z + math.sin(angle) * off,
							radius * rng.range(0.5, 0.8)
						)
					end
					stats.patches += 1
				end
			end
			-- Keep the forest floor off the footpaths.
			for key, c in columns do
				if ctx.paths.distance((c.ix + 0.5) * TERRAIN_CELL, (c.iz + 0.5) * TERRAIN_CELL) < 3 then
					columns[key] = nil
				end
			end
			paintColumns(ctx, columns, spec.floor, spec.floorSources, stats)
		end
		index += 1
		folder:SetAttribute("Weiter", index)
	end
	stats.remaining = jobs - index + 1
	folder:SetAttribute("Fertig", stats.remaining == 0)
	stats.seconds = os.clock() - began
	return stats
end

-- ---------------------------------------------------------------------------------------------- scatter

-- Drops what the height sampler could not see: rules that depend on the kind and size of an object. Also keeps items of
-- different plans of one sector apart. kept: items already accepted in this sector (extended).
local function filterItems(ctx, items, byId, sector, kept, stats)
	local out = {}
	for _, item in items do
		local entry = byId[item.id]
		local kind = item.category
		local half = math.max(entry.width, entry.depth) / 2 * item.scale
		local x, z = item.x, item.z
		local reason = nil
		if math.abs(x - sector.x) > sector.half or math.abs(z - sector.z) > sector.half then
			reason = "sectorEdge"
		elseif
			ctx.roads.distance(x, z) < half
			or ctx.nearPoint(x, z, half)
			or ctx.placeDistance(x, z) < half
			-- Crowns may hang over a narrow footpath; only the trunk stays off it.
			or ctx.paths.distance(x, z) < (if kind == "tree" then 4 else half * 0.8)
		then
			reason = "clearance"
		elseif kind == "rock" and ctx.inZone("exclusion", x, z, half) then
			reason = "rockNearCamp"
		elseif kind == "tree" and ctx.inZone("trunkFree", x, z, half) then
			reason = "treeNearCamp"
		else
			local wide = kind == "tree" and ctx.inZone("exclusion", x, z, 0)
			local crowded = kept.index.any(x, z, function(other)
				local gap = item.radius + other.radius
				if kind == "tree" and other.category == "tree" and (wide or other.wide) then
					gap = math.max(gap, TRUNK_GAP)
				end
				return (x - other.x) ^ 2 + (z - other.z) ^ 2 < gap * gap
			end)
			if crowded then
				reason = "crowded"
			else
				item.wide = wide
				kept.index.add(item, x, z)
				table.insert(out, item)
			end
		end
		if reason ~= nil then
			stats.dropped[reason] = (stats.dropped[reason] or 0) + 1
		end
	end
	return out
end

-- Crowns and bushes never take part in physics or raycasts; the invisible TrunkCollider and rocks stay solid.
local function setFlags(folder)
	local count = 0
	for _, model in folder:GetChildren() do
		local isTree = model:FindFirstChild("TrunkCollider") ~= nil
		for _, part in model:GetDescendants() do
			count += 1
			if part:IsA("BasePart") then
				part.CanTouch = false
				if part.Name == "TrunkCollider" then
					part.CanCollide, part.CanQuery = true, true
				elseif isTree or not part.CanCollide then -- the module leaves only rocks collidable
					part.CanCollide = false
					part.CanQuery = false
					if not isTree then
						part.CastShadow = false
					end
				end
			end
		end
		count += 1
		breathe()
	end
	return count
end

-- vegetation.apply() prefers models of the same name in the place and then leaves their flags alone.
local function findInplace(vegetation, realm)
	for _, root in { game:GetService("ServerStorage"), workspace:FindFirstChild("_Landscape") or false } do
		if root then
			for _, kind in { "tree", "bush", "rock" } do
				for _, entry in vegetation.realms[realm][kind] do
					local found = root:FindFirstChild(entry.id, true)
					if found ~= nil and found:IsA("Model") then
						return found:GetFullName()
					end
				end
			end
		end
	end
	return nil
end

local function planCell(ctx, vegetation, cell)
	local spec = ctx.spec
	local plans = {}
	local h = CELL / 2
	local area = {
		{ x = cell.x - h, z = cell.z - h },
		{ x = cell.x + h, z = cell.z - h },
		{ x = cell.x + h, z = cell.z + h },
		{ x = cell.x - h, z = cell.z + h },
	}
	for index, wooded in { true, false } do
		if (if wooded then cell.wood else cell.meadow) <= 0 then
			continue
		end
		local function sample(x, z)
			if (woodNoise(spec, x, z) > cell.threshold) ~= wooded then
				return nil
			end
			return ctx.sampleHeight(x, z)
		end
		-- The plan fills its target into whatever is left of the area, so the target follows the usable share.
		local usable = 0
		for i = 0, 5 do
			for j = 0, 5 do
				if sample(cell.x + (i - 2.5) * CELL / 6, cell.z + (j - 2.5) * CELL / 6) ~= nil then
					usable += 1 / 36
				end
			end
		end
		if usable > 0 then
			local k = usable * cell.dense
			local params = {
				realm = spec.realm,
				seed = spec.seed * 100000 + (cell.ix * 125 + cell.iz) * 2 + index,
				treeDensity = if wooded then spec.tree * k else 0,
				bushDensity = (if wooded then spec.bush else spec.meadowBush) * k,
				rockDensity = (if wooded then spec.rock else spec.meadowRock) * k,
				maxSlope = 30,
				budget = 1500,
			}
			table.insert(plans, vegetation.plan(params, { area = area }, sample))
			breathe()
		end
	end
	return plans
end

local function applyItems(vegetation, template, items, target, stats)
	local plan = table.clone(template)
	plan.items = items
	local ok, record = pcall(vegetation.apply, plan, {})
	if not ok then
		return "vegetation.apply failed: " .. tostring(record)
	end
	if record.placeholders > 0 then
		vegetation.remove(record)
		return "aborted, models could not be loaded: " .. table.concat(record.notes, "; ")
	end
	stats.instances += setFlags(record.container)
	stats.placed += record.placed
	stats.skipped += record.skipped
	for _, model in record.container:GetChildren() do
		model.Parent = target
	end
	vegetation.remove(record) -- only the empty run container and its helper folders are left
	return nil
end

local function buildSector(ctx, vegetation, byId, sector, target, stats, room)
	local kept = { index = newIndex(64) }
	local batch, template = {}, nil
	for _, cell in sector.cells do
		for _, plan in planCell(ctx, vegetation, cell) do
			template = template or plan
			for _, item in filterItems(ctx, plan.items, byId, sector, kept, stats) do
				-- room = instances left in the region budget
				if room >= INSTANCES[item.category] then
					room -= INSTANCES[item.category]
					table.insert(batch, item)
				else
					stats.budgetReached = true
				end
			end
		end
		if #batch >= APPLY_LIMIT then
			local problem = applyItems(vegetation, template, batch, target, stats)
			if problem then
				return problem
			end
			batch = {}
		end
	end
	if #batch > 0 then
		return applyItems(vegetation, template, batch, target, stats)
	end
	return nil
end

function M.scatter(region, opts)
	opts = opts or {}
	local problem = guardRun(region)
	if problem then
		return fail(problem)
	end
	local began, limit = os.clock(), opts.maxSeconds or MAX_SECONDS
	local ctx = newContext(region)
	local paths, painted = loadPaths(region, ctx)
	if paths == nil or not painted then
		return fail("paint(region) must be finished first")
	end
	local vegetation = sibling("vegetation")
	local inplace = findInplace(vegetation, ctx.spec.realm)
	if inplace then
		return fail(
			"aborted: vegetation would use the local template "
				.. inplace
				.. "; rename or move it for this run"
		)
	end
	local size = roomFor(opts)
	if not size.ok then
		return size
	end
	local byId = {}
	for _, entry in vegetation.catalog do
		byId[entry.id] = entry
	end

	local folder = outputFolder(region, true)
	for _, child in folder:GetChildren() do
		if child:GetAttribute("Fertig") ~= true then
			child:Destroy() -- left over from an interrupted run
		end
	end
	local before = #folder:GetDescendants()
	local stats = {
		ok = true,
		placed = 0,
		skipped = 0,
		instances = 0,
		dropped = {},
		sectors = {},
		budgetReached = false,
	}
	local pending = {}
	for _, sector in sectorsOf((buildLayout(ctx))) do
		if folder:FindFirstChild(sector.name) == nil then
			table.insert(pending, sector)
		end
	end
	local made, longest, done = {}, 0, 0
	for _, sector in pending do
		local started = os.clock()
		if done > 0 and (opts.pilot or started - began + longest > limit) then
			break
		end
		local room = ctx.spec.budget - before - stats.instances
		if size.total + estimatedMB(stats.instances + sector.objects * 3) >= HARD_STOP_MB then
			stats.sizeReached = true
			break
		elseif room < 50 then
			stats.budgetReached = true
			break
		end
		local target = Instance.new("Folder")
		target.Name = sector.name
		target.Parent = folder
		table.insert(made, target)
		local ok, err = pcall(buildSector, ctx, vegetation, byId, sector, target, stats, room)
		if not ok or err ~= nil then
			for _, inst in made do
				inst:Destroy()
			end
			return fail(string.format("%s (everything placed by this call was removed)", tostring(err)))
		end
		target:SetAttribute("Fertig", true)
		table.insert(
			stats.sectors,
			{ name = sector.name, x = sector.x, z = sector.z, objects = #target:GetChildren() }
		)
		done += 1
		longest = math.max(longest, os.clock() - started)
	end
	stats.remaining = if stats.budgetReached then 0 else #pending - done
	stats.regionInstances = before + stats.instances + done
	stats.seconds = os.clock() - began
	return stats
end

-- ---------------------------------------------------------------------------------------------- debris

local CHAR, CHAR_LIGHT, WOOD = { 34, 30, 28 }, { 62, 54, 49 }, { 84, 62, 46 }
local STONE, SOOT, IRON = { 112, 106, 100 }, { 74, 69, 66 }, { 66, 62, 62 }
local BONE, EMBER = { 196, 186, 164 }, { 255, 104, 32 }

-- Each piece calls part(x, y, z, sizeX, sizeY, sizeZ, pitch, yaw, roll, colour, material, look). x, z are local, y is the
-- centre above the ground at that spot, angles are degrees. look: "round" = cylinder along x, "ball", "soft" = never solid.
local PIECES = {
	{
		name = "Mauerrest",
		radius = 13,
		weight = 3,
		build = function(part, rng)
			local x = -11
			while x < 11 do
				local w = rng.range(3.5, 7)
				if rng.float() > 0.28 then -- the rest are gaps
					local h = rng.range(2, 9)
					part(
						x + w / 2,
						h / 2 - 0.8,
						0,
						w,
						h,
						rng.range(1.8, 2.4),
						0,
						rng.range(-3, 3),
						rng.range(-4, 4),
						STONE,
						"Slate"
					)
				end
				x += w + 0.3
			end
			for _ = 1, 3 do
				local s = rng.range(1, 2.4)
				local px, pz = rng.range(-10, 10), rng.range(2, 6)
				part(
					px,
					s * 0.3,
					pz,
					s * 1.4,
					s,
					s,
					rng.range(0, 40),
					rng.range(0, 180),
					rng.range(0, 40),
					SOOT,
					"Slate",
					"soft"
				)
			end
			part(rng.range(-6, 6), 2.2, 1.8, 9, 0.8, 0.8, 0, rng.range(50, 130), 28, CHAR, "Wood")
		end,
	},
	{
		name = "Verkohlte Balken",
		radius = 9,
		weight = 3,
		build = function(part, rng)
			for i = 1, 5 do
				local tone = if i % 2 == 0 then CHAR else CHAR_LIGHT
				local px, pz = rng.range(-3, 3), rng.range(-3, 3)
				part(
					px,
					0.5 + i * 0.35,
					pz,
					rng.range(7, 13),
					0.9,
					0.9,
					0,
					rng.range(0, 180),
					rng.range(-14, 14),
					tone,
					"Wood"
				)
			end
			part(
				0,
				0.2,
				0,
				rng.range(5, 8),
				0.5,
				rng.range(5, 8),
				0,
				rng.range(0, 90),
				0,
				CHAR,
				"Basalt",
				"soft"
			)
			if rng.float() < 0.5 then
				part(
					rng.range(-2, 2),
					0.6,
					rng.range(-2, 2),
					1,
					0.5,
					0.8,
					0,
					rng.range(0, 90),
					0,
					EMBER,
					"Neon",
					"soft"
				)
			end
		end,
	},
	{
		name = "Wagenwrack",
		radius = 8,
		weight = 2,
		build = function(part, rng)
			local tilt = rng.range(10, 24) * (if rng.float() < 0.5 then -1 else 1)
			part(0, 1.8, 0, 9, 0.6, 5, 0, 0, tilt, WOOD, "WoodPlanks")
			part(0, 2.8, 2.4, 8.4, 1.8, 0.4, rng.range(-15, 15), 0, tilt, CHAR_LIGHT, "WoodPlanks")
			part(-2.5, 1.7, -3, 0.5, 3.8, 3.8, 0, 90, 0, WOOD, "Wood", "round")
			part(
				rng.range(3, 6),
				0.4,
				rng.range(3, 5),
				0.5,
				3.8,
				3.8,
				0,
				rng.range(0, 90),
				82,
				CHAR_LIGHT,
				"Wood",
				"round"
			)
			part(6.5, 0.8, rng.range(-2, 2), 6, 0.5, 0.5, 0, rng.range(-25, 25), 8, CHAR, "Wood", "soft")
			part(
				rng.range(-5, 5),
				0.7,
				-5,
				2,
				1.7,
				2,
				rng.range(0, 30),
				rng.range(0, 90),
				0,
				IRON,
				"CorrodedMetal",
				"soft"
			)
		end,
	},
	{
		name = "Pfahlreihe",
		radius = 10,
		weight = 2,
		build = function(part, rng)
			for i = -3, 3 do
				if rng.float() > 0.2 then
					local tone = if rng.float() < 0.5 then CHAR else WOOD
					local length = rng.range(5, 8)
					part(
						i * 2.6,
						length * 0.3,
						rng.range(-0.6, 0.6),
						length,
						0.8,
						0.8,
						0,
						90,
						rng.range(35, 60),
						tone,
						"Wood",
						"round"
					)
				end
			end
			part(
				rng.range(-3, 3),
				1.6,
				0.6,
				rng.range(6, 10),
				0.6,
				0.6,
				0,
				rng.range(-8, 8),
				rng.range(-6, 6),
				CHAR_LIGHT,
				"Wood",
				"soft"
			)
		end,
	},
	{
		name = "Knochenhaufen",
		radius = 5,
		weight = 2,
		build = function(part, rng)
			for _ = 1, 6 do
				local px, pz = rng.range(-2.5, 2.5), rng.range(-2.5, 2.5)
				local length = rng.range(1.8, 4)
				part(
					px,
					0.4,
					pz,
					length,
					0.4,
					0.4,
					0,
					rng.range(0, 180),
					rng.range(-20, 20),
					BONE,
					"Limestone",
					"round soft"
				)
			end
			part(
				rng.range(-1, 1),
				0.7,
				rng.range(-1, 1),
				1.5,
				1.5,
				1.5,
				0,
				0,
				0,
				BONE,
				"Limestone",
				"ball soft"
			)
		end,
	},
	{
		name = "Hausgerippe",
		radius = 11,
		weight = 2,
		build = function(part, rng)
			for _, corner in { { -7, -5 }, { 7, -5 }, { -7, 5 }, { 7, 5 } } do
				if rng.float() > 0.2 then
					local h = rng.range(3, 11)
					part(
						corner[1],
						h / 2 - 0.8,
						corner[2],
						1.1,
						h,
						1.1,
						rng.range(-7, 7),
						0,
						rng.range(-7, 7),
						CHAR,
						"Wood"
					)
				end
			end
			part(0, 3.6, -5, 14, 0.9, 0.9, 0, rng.range(-6, 6), rng.range(12, 24), CHAR_LIGHT, "Wood")
			part(rng.range(-3, 3), 0.9, 2, 11, 0.9, 0.9, 0, rng.range(20, 70), rng.range(-6, 6), CHAR, "Wood")
			part(0, 0.2, 0, 11, 0.6, 8, 0, rng.range(-8, 8), 0, SOOT, "Basalt", "soft")
			if rng.float() < 0.4 then
				part(
					rng.range(-3, 3),
					0.6,
					rng.range(-2, 2),
					1.2,
					0.5,
					0.9,
					0,
					rng.range(0, 90),
					0,
					EMBER,
					"Neon",
					"soft"
				)
			end
		end,
	},
}

local function pickPiece(rng)
	local sum = 0
	for _, piece in PIECES do
		sum += piece.weight
	end
	local at = rng.float() * sum
	for _, piece in PIECES do
		at -= piece.weight
		if at <= 0 then
			return piece
		end
	end
	return PIECES[#PIECES]
end

-- Spots beside roads and around places, thinned by noise so they form clusters. Deterministic order.
local function debrisSpots(ctx)
	local spots = {}
	local rng = newRng(ctx.spec.seed * 53)
	local function offer(x, z, chance)
		local roll = rng.float()
		local cluster = math.clamp(0.5 + 1.6 * noise(x, z, 190, ctx.spec.seed + 9), 0, 1)
		if roll < chance * cluster and ctx.inRegion(x, z) then
			local spot = { x = x, z = z, rank = rng.float() - 0.6 * chance, seed = rng.float() * 2000000000 }
			table.insert(spots, spot)
		end
	end
	for _, text in ROADS do
		local width, list = string.match(text, "^(%d+):(.*)$")
		local points = parseNumbers(list)
		for i = 1, #points - 3, 2 do
			local dx, dz = points[i + 2] - points[i], points[i + 3] - points[i + 1]
			local length = math.sqrt(dx * dx + dz * dz)
			local n = math.floor(length / 13 + rng.float())
			for _ = 1, n do
				local t = rng.float()
				local side = (tonumber(width) / 2 + rng.range(12, 52)) * (if rng.float() < 0.5 then -1 else 1)
				local x, z =
					points[i] + dx * t - dz / length * side, points[i + 1] + dz * t + dx / length * side
				offer(x, z, 0.6)
			end
		end
		breathe()
	end
	for _, disc in ctx.discs do
		local burnt = string.sub(disc.id, 1, 6) == "burnt_"
		for _ = 1, if burnt then 90 else 30 do
			local angle, off = rng.range(0, 2 * math.pi), disc.r + rng.range(16, if burnt then 190 else 110)
			offer(disc.x + math.cos(angle) * off, disc.z + math.sin(angle) * off, if burnt then 1 else 0.6)
		end
	end
	table.sort(spots, function(a, b)
		return if a.rank ~= b.rank then a.rank < b.rank else a.x < b.x
	end)
	return spots
end

local function debrisFits(ctx, spot, radius, placed, overlap)
	if not ctx.free(spot.x, spot.z, radius) then
		return false
	end
	if
		placed.any(spot.x, spot.z, function(other)
			return (spot.x - other.x) ^ 2 + (spot.z - other.z) ^ 2 < (radius + other.radius + 3) ^ 2
		end)
	then
		return false
	end
	local low, high = math.huge, -math.huge
	for k = 0, 8 do
		local off = if k == 0 then 0 else radius * 0.8
		local x, z = spot.x + math.cos(k * math.pi / 4) * off, spot.z + math.sin(k * math.pi / 4) * off
		local hit = groundHit(x, z)
		if hit == nil or NEVER_PLANT[hit.Material.Name] or ctx.occupied(x, z) then
			return false
		end
		low, high = math.min(low, hit.Position.Y), math.max(high, hit.Position.Y)
	end
	if high - low > radius * 0.55 then
		return false
	end
	local centre = Vector3.new(spot.x, (low + high) / 2, spot.z)
	return #workspace:GetPartBoundsInRadius(centre, radius, overlap) == 0
end

local function buildPiece(piece, spot, solid, parent)
	local rng = newRng(spot.seed)
	local model = Instance.new("Model")
	model.Name = piece.name
	local turn = rng.range(0, 360)
	local c, s = math.cos(math.rad(turn)), math.sin(math.rad(turn))
	local count = 1
	local function part(x, y, z, sx, sy, sz, pitch, yaw, roll, colour, material, look)
		look = look or ""
		local wx, wz = spot.x + x * c + z * s, spot.z - x * s + z * c
		local hit = groundHit(wx, wz)
		if hit == nil then
			return
		end
		local p = Instance.new("Part")
		p.Name = material
		p.Anchored = true
		if string.find(look, "round") then
			p.Shape = Enum.PartType.Cylinder
		elseif string.find(look, "ball") then
			p.Shape = Enum.PartType.Ball
		end
		p.Size = Vector3.new(sx, sy, sz)
		p.CFrame = CFrame.new(wx, hit.Position.Y + y, wz)
			* CFrame.Angles(0, math.rad(turn + yaw), 0)
			* CFrame.Angles(math.rad(pitch), 0, math.rad(roll))
		local tint = if material == "Neon" then 1 else rng.range(0.8, 1.18)
		p.Color = Color3.fromRGB(
			math.clamp(colour[1] * tint, 0, 255),
			math.clamp(colour[2] * tint, 0, 255),
			math.clamp(colour[3] * tint, 0, 255)
		)
		p.Material = (Enum.Material :: any)[material]
		local hard = solid and not string.find(look, "soft")
		p.CanCollide = hard
		p.CanQuery = hard
		p.CanTouch = false
		p.CastShadow = math.max(sx, sy, sz) >= 5
		p.Parent = model
		count += 1
	end
	piece.build(part, rng)
	model.Parent = parent
	return count
end

local function radiusOfPiece(name)
	for _, piece in PIECES do
		if piece.name == name then
			return piece.radius
		end
	end
	return 13
end

function M.debris(region, opts)
	opts = opts or {}
	local problem = guardRun(region)
	if problem then
		return fail(problem)
	end
	local budget = REGIONS[region].debrisBudget
	if budget == nil then
		return fail("debris is only planned for orcs")
	end
	local began, limit = os.clock(), opts.maxSeconds or MAX_SECONDS
	local ctx = newContext(region)
	local _, painted = loadPaths(region, ctx)
	if not painted then
		return fail("paint(region) must be finished first")
	end
	local size = roomFor(opts)
	if not size.ok then
		return size
	end
	local folder = outputFolder(region .. "_Truemmer", true)
	local before = #folder:GetDescendants()
	local spots = debrisSpots(ctx)
	local placed = newIndex(64)
	for _, model in folder:GetChildren() do
		local at = model:GetPivot().Position
		placed.add({ x = at.X, z = at.Z, radius = radiusOfPiece(model.Name) }, at.X, at.Z)
	end
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = { workspace.Terrain }
	local stats = { ok = true, pieces = 0, solid = 0, instances = 0, rejected = 0, budgetReached = false }
	local index = folder:GetAttribute("Weiter") or 1
	while index <= #spots and os.clock() - began < limit do
		if before + stats.instances + 14 > budget then
			stats.budgetReached = true
			break
		elseif size.total + estimatedMB(stats.instances) >= HARD_STOP_MB then
			stats.sizeReached = true
			break
		end
		local spot = spots[index]
		local piece = pickPiece(newRng(spot.seed + 1))
		if debrisFits(ctx, spot, piece.radius, placed, overlap) then
			local solid = not ctx.inZone("exclusion", spot.x, spot.z, piece.radius)
			stats.instances += buildPiece(piece, spot, solid, folder)
			placed.add({ x = spot.x, z = spot.z, radius = piece.radius }, spot.x, spot.z)
			stats.pieces += 1
			stats.solid += if solid then 1 else 0
		else
			stats.rejected += 1
		end
		index += 1
		folder:SetAttribute("Weiter", index)
		breathe()
	end
	stats.remaining = if stats.budgetReached then 0 else #spots - index + 1
	stats.regionInstances = before + stats.instances
	stats.seconds = os.clock() - began
	return stats
end

-- ---------------------------------------------------------------------------------------------- clear

function M.clear(region, opts)
	if REGIONS[region] == nil then
		return fail("unknown region " .. tostring(region))
	end
	local names = { region, region .. "_Truemmer", region .. "_Boden" }
	if opts and opts.paths then
		table.insert(names, region .. "_Pfade")
	end
	local removed = {}
	for _, name in names do
		local folder = outputFolder(name, false)
		if folder ~= nil then
			folder:Destroy()
			table.insert(removed, name)
		end
	end
	return { ok = true, removed = removed }
end

-- The broadleaf trees render white with their texture atlas in this place. Gives them the mesh of the human realm
-- upload, no SurfaceAppearance, and a part colour (a few oaks autumnal, elf species silver blue or pink). After scatter.
local SILVER, PINK = Color3.fromRGB(150, 195, 205), Color3.fromRGB(225, 130, 170)
local LEAF = {
	Color3.fromRGB(86, 128, 52),
	Color3.fromRGB(104, 142, 58),
	Color3.fromRGB(70, 112, 50),
	Color3.fromRGB(96, 134, 66),
	Color3.fromRGB(122, 146, 56),
	Color3.fromRGB(184, 108, 42),
}
local GOOD_MESH = {
	["env-veg-oak-a"] = { "107267292667142", Vector3.new(36.15, 33.11, 31.37) },
	["env-veg-oak-b"] = { "111355945067939", Vector3.new(36.01, 52.04, 38.33) },
	["env-veg-birch-a"] = { "91388072772592", Vector3.new(25.45, 40.88, 27.43) },
	["env-veg-birch-b"] = { "131282044518679", Vector3.new(25.25, 23.81, 25.98) },
	["env-veg-silverleaf-tree-a"] = { "107267292667142", Vector3.new(36.15, 33.11, 31.37), SILVER },
	["env-veg-silverleaf-tree-b"] = { "91388072772592", Vector3.new(25.45, 40.88, 27.43), SILVER },
	["env-veg-blossom-tree"] = { "131282044518679", Vector3.new(25.25, 23.81, 25.98), PINK },
	["env-veg-sapling-silver"] = { "116896149781494", Vector3.new(12.14, 16.35, 12.75), SILVER },
}

-- "env-veg-oak-a-v2" -> "env-veg-oak-a"
local function speciesOf(name)
	local id = string.match(name, "(env%-veg%-[%w%-]+)") or ""
	return (string.gsub(id, "%-v%d+$", ""))
end

function M.repair(target)
	local root = target or natureFolder(false)
	if root == nil then
		return fail("nothing scattered yet")
	end
	local AssetService = game:GetService("AssetService")
	local sources, changed, seen = {}, 0, 0
	for _, part in root:GetDescendants() do
		if not part:IsA("MeshPart") or part:GetAttribute("Repaired") == 2 then
			continue
		elseif part:GetAttribute("Spielzeug") == true then
			continue -- vr_toytrees
		end
		local model = part.Parent
		while model ~= nil and model ~= root and GOOD_MESH[speciesOf(model.Name)] == nil do
			model = model.Parent
		end
		if model == nil or model == root then
			continue
		end
		local spec = GOOD_MESH[speciesOf(model.Name)]
		local source = sources[spec[1]]
		if source == nil then
			source = AssetService:CreateMeshPartAsync(Content.fromUri("rbxassetid://" .. spec[1]))
			sources[spec[1]] = source
		end
		local bottom = part.Position.Y - part.Size.Y / 2
		local scale = part.Size.Y / spec[2].Y
		part:ApplyMesh(source)
		part.Size = spec[2] * scale
		part.CFrame = part.CFrame + Vector3.new(0, bottom + part.Size.Y / 2 - part.Position.Y, 0)
		local appearance = part:FindFirstChildOfClass("SurfaceAppearance")
		if appearance then
			appearance:Destroy()
		end
		local pick = math.floor(math.abs(part.Position.X * 7 + part.Position.Z * 13)) % #LEAF
		part.Color = spec[3] or LEAF[pick + 1]
		part:SetAttribute("Repaired", 2)
		changed += 1
		seen += 1
		if seen % 200 == 0 then
			task.wait()
		end
	end
	return { ok = true, changed = changed }
end

-- Roots, moss and undergrowth so that trees do not look set down on the ground (meshes of the human realm, coloured
-- by the part colour). Everything is non-colliding and one instance per piece.
local GROWTH = {
	root = { "93272286531738", Color3.fromRGB(120, 92, 66) },
	moss = { "129800981508435", Color3.fromRGB(104, 140, 62) },
	litter = { "104337921591311", Color3.fromRGB(176, 132, 84) },
	fernA = { "90423472349656", Color3.fromRGB(128, 165, 86) },
	fernB = { "77222955547573", Color3.fromRGB(112, 150, 74) },
	grass = { "114585695240289", Color3.fromRGB(140, 170, 92) },
	wild = { "102946977981052", Color3.fromRGB(190, 195, 170) },
	flower = { "123155595407346", Color3.fromRGB(215, 215, 205) },
	mushroom = { "134131778895510", Color3.fromRGB(205, 195, 180) },
	clover = { "122400615028671", Color3.fromRGB(132, 168, 88) },
}
local AROUND =
	{ "fernA", "fernB", "grass", "wild", "grass", "flower", "clover", "litter", "mushroom", "fernA" }

-- limit = pieces for this region; spread evenly over its broadleaf trees. Replaces an earlier run.
function M.decorate(region, limit)
	if REGIONS[region] == nil then
		return fail("unknown region " .. tostring(region))
	end
	local root = natureFolder(false)
	local own = root and root:FindFirstChild(region)
	if own == nil then
		return fail("scatter(region) and repair() first")
	end
	local trees = {}
	for _, part in own:GetDescendants() do
		if part:IsA("MeshPart") and part:GetAttribute("Repaired") == 2 then
			table.insert(trees, part)
		end
	end
	if #trees == 0 then
		return fail("no repaired trees in " .. region)
	end
	local AssetService = game:GetService("AssetService")
	local templates = {}
	for name, spec in GROWTH do
		local part = AssetService:CreateMeshPartAsync(Content.fromUri("rbxassetid://" .. spec[1]))
		part.Name = name
		part.Color = spec[2]
		part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow =
			true, false, false, false, false
		templates[name] = part
	end
	local folder = outputFolder(region .. "_Boden", true)
	folder:ClearAllChildren()
	local random = Random.new(REGIONS[region].seed + 991)
	local perTree = limit / #trees
	local made, owed, batch = 0, 0, Instance.new("Folder")
	local function put(name, x, z, scale)
		local hit = groundHit(x, z)
		if hit == nil or NEVER_PLANT[hit.Material.Name] then
			return
		end
		local piece = templates[name]:Clone()
		piece.Size = piece.Size * scale
		piece.CFrame = CFrame.new(x, hit.Position.Y + piece.Size.Y * (if name == "root" then 0.2 else 0.3), z)
			* CFrame.Angles(0, random:NextNumber(0, 6.28), 0)
		piece.Parent = batch
		made += 1
	end
	for index, tree in trees do
		owed += perTree
		local x, z = tree.Position.X, tree.Position.Z
		local reach = math.max(tree.Size.X, tree.Size.Z) / 2
		if owed >= 1 then
			put("root", x, z, math.clamp(reach / 11, 0.6, 3.6))
			owed -= 1
		end
		if owed >= 1 then
			put(
				"moss",
				x + random:NextNumber(-3, 3),
				z + random:NextNumber(-3, 3),
				random:NextNumber(0.55, 0.95)
			)
			owed -= 1
		end
		while owed >= 1 do
			local angle, out = random:NextNumber(0, 6.28), random:NextNumber(5, reach + 16)
			local name = AROUND[random:NextInteger(1, #AROUND)]
			put(name, x + math.cos(angle) * out, z + math.sin(angle) * out, random:NextNumber(0.7, 1.25))
			owed -= 1
		end
		if index % 100 == 0 then
			batch.Name = "Teil_" .. index
			batch.Parent = folder
			batch = Instance.new("Folder")
			task.wait()
		end
	end
	batch.Name = "Teil_Rest"
	batch.Parent = folder
	for _, part in templates do
		part:Destroy()
	end
	return { ok = true, trees = #trees, pieces = made }
end

-- Elf forest: most broadleaf trees become giants (crown and trunk collider grow from the ground). After repair.
function M.grow()
	local root = natureFolder(false)
	local elves = root and root:FindFirstChild("elves")
	if elves == nil then
		return fail('scatter("elves") and repair() first')
	end
	local changed = 0
	local function fromGround(part, factor, height)
		local low = part.Position.Y - height / 2
		part.Size *= factor
		part.CFrame = part.CFrame.Rotation
			+ Vector3.new(part.Position.X, low + height * factor / 2, part.Position.Z)
	end
	for _, part in elves:GetDescendants() do
		if part:GetAttribute("Spielzeug") == true then
			continue -- vr_toytrees
		end
		if part:IsA("MeshPart") and part:GetAttribute("Repaired") == 2 and not part:GetAttribute("Grown") then
			local factor = if math.floor(math.abs(part.Position.X * 3 + part.Position.Z * 5)) % 10 < 7
				then 2.3
				else 1.4
			local model = part.Parent
			while model ~= elves and not model:FindFirstChild("TrunkCollider", true) do
				model = model.Parent
			end
			local trunk = if model ~= elves then model:FindFirstChild("TrunkCollider", true) else nil
			fromGround(part, factor, part.Size.Y)
			-- The collider is a cylinder whose X axis points up.
			if trunk then
				fromGround(trunk, factor, trunk.Size.X)
			end
			part:SetAttribute("Grown", factor)
			changed += 1
			if changed % 200 == 0 then
				task.wait()
			end
		end
	end
	return { ok = true, changed = changed }
end

return M
