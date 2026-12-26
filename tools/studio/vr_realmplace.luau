--[[
	Eldoria - three landmarks of the combined place "Vier Reiche" from the wave 2 kits (Studio tool, NOT shipped, not
	mapped in any project file): a human market town, the orc war fortress and two warden statues at a river pass.

	  local R = require(game.ServerStorage._VR_Tools.RealmPlace)
	  R.prepare()              ServerStorage.KitTown1 / KitFort1 / KitMark1  ->  ServerStorage.VR_KitLib2
	  R.plan()                 looks for the sites and counts; writes nothing
	  R.build("town")          R.build("fortress")   R.build("wardens")   R.build() = all three
	  R.clear("town")          R.clear() = all three; brings the moved plants back
	Site override, for plan(opts) and build(which, opts): opts = { town = { x =, z =, yaw = }, fortress = { ... },
	wardens = { x =, z =, yaw =, distance = } }. x, z = centre of the square, of the courtyard, of the river between the
	statues; yaw turns the front (town quay, fortress gate) away from +Z. An override passes the same tests.

	MODULES  prepare(manifest, collision) takes the tables of vr_kit_manifest2.luau and vr_kit_collision.luau; without them it
	requires ServerStorage._VR_Tools.KitManifest2 and .KitCollision.
	RESULT  { ok = true, ... } or { ok = false, error = text }. Edit mode only, deterministic, no random numbers. A build is
	put together outside the workspace after a dry pass, so a refused call leaves the place as it was.

	OUTPUT  workspace.VierReiche_Reiche.<Marktstadt | Kriegsfestung | Waechter>. Kit meshes are visual only; the invisible
	parts in the folder "Kollision" carry the collision (one per wall, so houses can be entered). The shape of the terrain
	is only read: foundations and ramps reach down to it. Plants inside a footprint move to ServerStorage.VR_RealmMoved
	until clear.
GRASS    The blades of the terrain material Grass would stand in the houses and between the paving of the town, so the Grass
	voxels below the town foundation and GRASS_MARGIN around it become LeafyGrass, which has no blades. Exactly these
	voxels are listed in ServerStorage.VR_RealmGrass.<which>; clear() turns them back, except where the material was
	changed since. No other voxel and no shape is touched.

	MARKERS  The contract of vr_strongholds: invisible parts with the tags EnemyCamp (GuardSite, optional Boss, GuardKind,
	LeashRange, WanderRadius; children "SpawnPoint") and LootContainer (GuardSite; Authored = true under a roof).
	The two wardens get simple hand-made boxes instead of entries in the collision table: nobody can climb them.
	The gate uses the ruined gatehouse: in the closed one the portcullis is part of the single mesh and cannot be opened.
	All sizes are placeholders until playtests.
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")
local LIB, OUT, MOVED = "VR_KitLib2", "VierReiche_Reiche", "VR_RealmMoved"
local GRASS_STORE = "VR_RealmGrass"
local ORDER = { "town", "fortress", "wardens" }
local FOLDERS = { town = "Marktstadt", fortress = "Kriegsfestung", wardens = "Waechter" }
local MAX_RESIDUAL = 0.5
local TK, AF, MK = "env-townkit-", "env-ashlands-fortress-", "env-markkit-"

-- Copy of assets/studio/trim-sheet-ids.json (only the sheets that the manifest uses).
local SHEETS = {
	["Greenvale | trim sheet"] = { "126207011386430", "134052661089823", "136156692739639" },
	["Blacktusk | trim sheet"] = { "127342333705056", "74919007232022", "82821100374960" },
	["Ironpeak | trim sheet"] = { "75113428166577", "115035732617073", "101943364208111" },
	["Ironpeak | interior trim sheet"] = { "97686266708488", "84713881357593", "120509505807452" },
}

-- Picked on the design height map (docs/maps/four-realms) with the same tests as below; checked again by raycasts.
local SITES = {
	town = {
		{ x = 1075, z = 6650, yaw = 225 }, -- quay on the south-east shore of the Weidensee
		{ x = -700, z = 700, yaw = 0 },
		{ x = -1300, z = 1200, yaw = 90 },
		{ x = -1900, z = -2300, yaw = 180 },
	},
	fortress = {
		{ x = 6500, z = 4200, yaw = -120 },
		{ x = 5800, z = 4300, yaw = 60 },
		{ x = 6600, z = 3000, yaw = 45 },
		{ x = 6800, z = 0, yaw = -60 },
		{ x = 5000, z = 5700, yaw = 75 },
	},
	wardens = {
		{ x = -664, z = -3112, yaw = -75, distance = 180 },
		{ x = -1182, z = -636, yaw = -114, distance = 210 },
		{ x = -897, z = 7212, yaw = -98, distance = 180 },
	},
}

-- The elf city around Goldlaubkron is planned apart; nothing may stand in this circle.
local ELF_CITY = { x = -5920, z = -1960, r = 700 }

local TOWN_SPREAD, FORT_SPREAD, WARDEN_SPREAD = 14, 26, 34 -- largest height difference of the ground, in studs
local PIER_DROP, PIER_TOLERANCE = 3.2, 6 -- the pier is flush when the water is 3.2 below; steps bridge up to 6 more
local START_CLEARANCE, EXIT_CLEARANCE, CAMP_CLEARANCE, LOOT_CLEARANCE = 230, 60, 110, 20

-- Same source as ROADS in vr_landscape, simplified to 6 studs (added again as clearance): "width:x,z,x,z,...".
local ROADS = {
	"28:-698,-5103,-738,-5017,-750,-4954,-750,-4125",
	"28:0,-2625,0,-1750",
	"28:-375,-3375,0,-2625",
	"28:0,-1750,0,-125",
	"28:0,-125,85,13",
	"28:-625,-3875,-375,-3375",
	"28:-750,-4125,-625,-3875",
	"28:4893,-2574,4750,-2625",
	"28:4750,-2625,4631,-2633,4470,-2703,4400,-2719,4344,-2719,4282,-2703,4166,-2649,4081,-2626,3794,-2626,3658,-2671,3250,-2875",
	"28:2000,-2875,1625,-2875",
	"28:1250,-2750,1042,-2650,949,-2625,0,-2625",
	"28:1625,-2875,1545,-2875,1498,-2864,1250,-2750",
	"28:3250,-2875,3042,-2775,2950,-2750,2798,-2750,2759,-2758,2539,-2852,2455,-2875,2000,-2875",
	"28:-5796,318,-5625,250",
	"28:-5500,0,-3750,-875",
	"28:-3625,-1125,-3468,-1204,-3415,-1241,-3365,-1292,-3328,-1345,-3146,-1701,-3048,-1827,-2964,-1889,-2742,-2016,-2625,-2125",
	"28:-2125,-2500,-1875,-2625",
	"28:-5625,250,-5500,0",
	"28:-3750,-875,-3625,-1125",
	"28:-1875,-2625,-1412,-2861,-1256,-2986,-1034,-3113,-878,-3237,-740,-3317,-660,-3353,-583,-3374,-375,-3375",
	"28:-2625,-2125,-2468,-2204,-2366,-2267,-2125,-2500",
	"28:-146,-1628,0,-1750",
	"28:6161,-696,6125,-875",
	"28:6000,-875,5796,-1283,5737,-1379,5394,-1737,5267,-1959,5206,-2044,5088,-2139,4875,-2250",
	"28:6125,-875,6000,-875",
	"28:4875,-2250,4761,-2498,4750,-2545,4750,-2625",
	"28:-6693,-1731,-6625,-1625",
	"28:-6000,-375,-5759,-142,-5657,-79,-5500,0",
	"28:-6625,-1625,-6000,-375",
	"28:-4582,-2738,-4500,-2625",
	"28:-4500,-2625,-4375,-2375",
	"28:-4375,-2375,-4172,-2172,-4111,-2088,-3625,-1125",
	"28:-3000,-4300,-3000,-4125",
	"28:-3000,-4125,-2423,-2972,-2361,-2869,-2236,-2713,-2125,-2500",
	"28:-5518,-5316,-5375,-5250",
	"28:-4375,-4625,-4374,-4545,-4360,-4517,-4280,-4452,-4215,-4421,-4153,-4406,-4097,-4406,-3908,-4468,-3845,-4469,-3783,-4454,-3622,-4384,-3512,-4368,-3458,-4350,-3000,-4125",
	"28:-5125,-5375,-4967,-5296,-4909,-5253,-4836,-5168,-4757,-5038,-4686,-4974,-4543,-4886,-4492,-4835,-4454,-4783,-4375,-4625",
	"28:-5375,-5250,-5125,-5375",
	"28:-1437,2310,-1375,2125",
	"28:-1375,2125,-1261,1877,-1250,1830,-1250,1750",
	"28:-1250,1750,-1046,1343,-1009,1291,-958,1240,-835,1166,-744,1088,-612,870,-487,715,-360,493,-236,338,0,-125",
	"28:2264,-4703,2250,-4625",
	"28:2250,-4625,2328,-4467,2344,-4405,2343,-4341,2330,-4287,2236,-4119,2142,-4010,2079,-3908,1922,-3593,1906,-3530,1907,-3466,1920,-3412,1977,-3288,2000,-3203,2000,-2875",
	"28:-4613,2800,-4625,2625",
	"28:-4625,2625,-4625,2125",
	"28:-4875,1625,-5330,715,-5389,619,-5514,463,-5625,250",
	"28:-4625,2125,-4875,1625",
	"28:-3684,5518,-3750,5375",
	"28:-4125,4250,-4226,4041,-4249,3956,-4250,3500",
	"28:-4250,3500,-4250,3052,-4283,2938,-4328,2844,-4410,2746,-4468,2704,-4625,2625",
	"28:-4000,4750,-4000,4625",
	"28:-3750,5375,-3750,5295,-3774,5210,-4000,4750",
	"28:-4000,4625,-4000,4545,-4011,4498,-4125,4250",
	"28:545,4408,500,4250",
	"28:500,4250,375,4125",
	"28:375,4125,38,3453,-17,3365,-142,3210,-243,3038,-295,2988,-507,2860,-662,2736,-875,2625",
	"28:-875,2625,-1032,2546,-1084,2510,-1171,2407,-1266,2241,-1375,2125",
	"28:7000,3200,7000,3000",
	"28:7000,3000,7000,2875",
	"28:7000,2875,7000,1178,6992,1131,6948,1020,6557,240,6484,116,6382,15,6167,-108,6076,-174,6023,-233,5954,-341,5882,-510,5876,-581,5902,-673,6000,-875",
	"28:5342,5904,5375,5750",
	"28:5375,5750,5500,5500",
	"28:6125,4250,6204,4171,6247,4114,6375,3875",
	"28:6375,3875,6485,3663,6610,3508,6767,3240,7000,3000",
	"28:5500,5500,6125,4250",
	"20:800,-113,593,-125,250,-125",
	"20:250,-125,0,-125",
	"20:1302,4274,1125,4250",
	"20:1125,4250,500,4250",
	"20:252,-4366,10,-4142,-92,-4079,-250,-4000",
	"20:-250,-4000,-498,-3886,-545,-3875,-625,-3875",
	"20:1437,3190,1375,3375",
	"20:1375,3375,1375,3500",
	"20:1375,3750,1125,4250",
	"20:1375,3500,1375,3750",
	"20:1821,2084,1750,2250",
	"20:1250,2750,1171,2908,1156,2971,1157,3035,1174,3097,1234,3211,1296,3295,1375,3375",
	"20:1750,2250,1250,2750",
	"20:1711,5421,1625,5250",
	"20:1625,5250,1125,4250",
	"20:1077,-3115,1250,-2750",
	"20:2703,3736,2625,3750",
	"20:2625,3750,1375,3750",
	"20:2437,6810,2363,6606,2250,6375",
	"20:2250,6375,2250,5927,2243,5887,2204,5783,2046,5468,1970,5376,1906,5328,1744,5258,1625,5250",
	"20:1750,-2100,1750,-2196,1726,-2290,1625,-2500",
	"20:1625,-2500,1625,-2875",
	"20:-7700,600,-7500,625",
	"20:-7500,625,-7010,142,-6908,79,-6500,-125",
	"20:-6500,-125,-6000,-375",
	"20:6500,7700,6493,7524,6452,7403,6360,7244,6236,7088,6125,6875",
	"20:6125,6875,5890,6413,5829,6329,5750,6250",
	"20:5750,6250,5641,6134,5484,5866,5375,5750",
	"20:7700,-2200,7500,-2125",
	"20:7500,-2125,7384,-2016,7160,-1879,7078,-1782,7000,-1625",
	"20:7000,-1625,6922,-1468,6859,-1366,6671,-1171,6532,-1078,6125,-875",
	"20:-200,7700,0,7625",
	"20:1500,6750,2250,6375",
	"20:0,7625,463,7389,547,7328,750,7125",
	"20:750,7125,958,7025,1011,7007,1121,6991,1225,6950,1384,6859,1500,6750",
	"20:-3500,-7600,-3375,-7500",
	"20:-4000,-5750,-4000,-5500",
	"20:-3125,-7000,-3133,-6881,-3228,-6661,-3274,-6460,-3453,-6094,-3501,-6030,-3593,-5954,-4000,-5750",
	"20:-3375,-7500,-3125,-7000",
	"20:-4000,-5500,-4339,-4819,-4375,-4705,-4375,-4625",
	"20:-7700,4600,-7454,4625,-7000,4625",
	"20:-6500,4625,-5547,4625,-5462,4602,-5287,4523,-5210,4501,-4801,4500,-4754,4491,-4657,4453,-4290,4274,-4205,4250,-4125,4250",
	"20:-7000,4625,-6500,4625",
	"20:1900,7000,1750,6875",
	"20:1750,6875,1500,6750",
	"20:-7500,-1400,-7419,-1464,-7355,-1495,-7125,-1500",
	"20:-7125,-1500,-6886,-1507,-6782,-1546,-6625,-1625",
	"20:-5400,-6300,-5500,-6125",
	"20:-5375,-5750,-5375,-5550,-5358,-5514,-5283,-5454,-5125,-5375",
	"20:-5500,-6125,-5386,-5877,-5375,-5830,-5375,-5750",
	"20:-4300,-6500,-4231,-6338,-4024,-5915,-4000,-5830,-4000,-5750",
	"20:6200,-3000,6375,-2875",
	"20:7125,-2750,7282,-2672,7334,-2634,7421,-2532,7476,-2416,7499,-2332,7500,-2125",
	"20:6375,-2875,6494,-2867,6714,-2773,6798,-2750,7125,-2750",
	"20:7500,-500,7421,-579,7387,-632,7375,-670,7375,-750",
	"20:7250,-1125,7000,-1625",
	"20:7375,-750,7375,-830,7364,-877,7250,-1125",
	"20:7300,-4300,7250,-4125",
	"20:7250,-4125,7250,-3875",
	"20:7250,-3875,7250,-3375",
	"20:7250,-3375,7250,-3045,7204,-2908,7125,-2750",
	"20:-7500,2500,-7500,2170,-7454,2033,-7375,1875",
	"20:-7375,1875,-7375,926,-7400,833,-7500,625",
	"20:7500,6000,7375,6125",
	"20:7375,6125,7125,6250",
	"20:7125,6250,6886,6378,6829,6421,6750,6500",
	"20:6750,6500,6671,6579,6587,6640,6125,6875",
	"20:-1500,-7400,-1625,-7250",
	"20:-1625,-7250,-1705,-7171,-1742,-7156,-1790,-7156,-1908,-7204,-1970,-7219,-2050,-7214,-2154,-7173,-2224,-7156,-2280,-7156,-2334,-7169,-2406,-7203,-2469,-7219,-2525,-7219,-2595,-7203,-2659,-7171,-2722,-7156,-2786,-7157,-2905,-7202,-2960,-7211,-3006,-7196,-3046,-7157,-3125,-7000",
	"20:-2200,7500,-2000,7500",
	"20:-2000,7500,-1920,7500,-1784,7546,-1217,7829,-1115,7892,-1049,7951,-1005,7969,-957,7968,-742,7883,-670,7875,-585,7851,-125,7625",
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
	"14:-4575,-6013,-4885,-5882,-5125,-5875",
	"14:-4364,-7197,-4371,-7308,-4354,-7334,-4331,-7340,-4284,-7329,-4220,-7298,-4158,-7282,-4094,-7281,-4032,-7297,-3718,-7453,-3621,-7491,-3574,-7500,-3375,-7500",
	"14:7264,-4768,7375,-4625",
	"14:7375,-4625,7368,-4386,7328,-4282,7250,-4125",
	"14:7506,-3942,7384,-3886,7329,-3875,7250,-3875",
	"14:7128,-1023,7250,-1125",
	"14:6776,-605,6862,-720,6918,-749,7375,-750",
	"14:7450,6472,7402,6408,7380,6357,7375,6125",
	"14:7061,6386,7125,6250",
	"14:2269,7300,2256,7189,2224,7135,2157,7079,2000,7000",
	"14:2000,7000,1750,6875",
	"14:1631,7515,1859,7259,2000,7000",
	"14:-2660,7526,-2500,7500",
	"14:-2500,7500,-2000,7500",
	"14:-2639,7120,-2500,7250",
	"14:-2500,7250,-2500,7500",
	"14:-6484,6855,-6500,6750",
	"14:-6500,6750,-6500,6250",
	"14:-6855,6770,-6750,6750",
	"14:-6750,6750,-6500,6750",
	"14:-7532,1959,-7375,1875",
	"14:-7172,1941,-7221,1900,-7264,1880,-7375,1875",
	"14:-7045,-1285,-7125,-1375",
	"14:-7125,-1375,-7125,-1500",
	"14:-7223,-888,-7248,-1015,-7250,-1079,-7226,-1164,-7125,-1375",
	"14:6342,-2556,6372,-2747,6375,-2875",
	"14:6814,-3331,7000,-3375",
	"14:7000,-3375,7250,-3375",
	"14:-3854,-962,-3750,-875",
	"14:-2728,3547,-2851,3510,-2922,3500,-4250,3500",
	"14:-5570,2248,-5499,2142,-5407,2079,-5287,2014,-5203,1953,-4875,1625",
	"14:-4364,5152,-4236,4989,-4000,4750",
	"14:-2500,6960,-2500,7250",
	"14:-3876,-5402,-4000,-5500",
	"14:-6317,-4246,-6276,-4324,-6237,-4363,-6128,-4384,-6031,-4422,-5914,-4492,-5869,-4537,-5798,-4653,-5758,-4758,-5750,-4797,-5750,-4949,-5733,-4985,-5659,-5045,-5492,-5141,-5375,-5250",
	"14:1351,-4968,1475,-4895,1552,-4875,1616,-4882,1785,-4954,1833,-4960,1878,-4947,1919,-4909,1985,-4799,2040,-4741,2092,-4704,2250,-4625",
	"14:-1749,-2535,-1875,-2625",
	"14:952,2529,1103,2617,1250,2750",
	"14:-288,7059,-249,7231,-134,7505,-125,7625",
	"14:1247,3615,1375,3500",
	"14:3202,-817,3250,-1000",
	"14:3250,-1000,3367,-1109,3589,-1236,3758,-1370,4013,-1520,4162,-1640,4384,-1767,4750,-2125",
	"14:4750,-2125,4875,-2250",
	"14:3893,848,3772,756,3700,651,3634,496,3618,386,3600,333,3296,-285,3281,-347,3282,-411,3296,-466,3365,-627,3375,-698,3351,-791,3250,-1000",
	"14:3342,2591,3094,2703,3030,2751,2954,2843,2884,3004,2868,3114,2850,3168,2649,3585,2625,3670,2625,3750",
	"14:7306,2928,7143,2884,7000,2875",
	"14:6173,4346,6125,4250",
	"14:4365,6928,4599,6826,5750,6250",
	"14:6891,-3112,6981,-3234,7000,-3295,7000,-3375",
	"14:3642,-3742,3550,-3666,3508,-3607,3476,-3460,3384,-3247,3353,-3091,3250,-2875",
	"14:-1987,1123,-1875,1250",
	"14:-1875,1250,-1758,1359,-1537,1486,-1453,1547,-1250,1750",
	"14:4899,-6849,5000,-6750",
	"14:5000,-6750,5137,-6497,5172,-6453,5244,-6390,5346,-6327,6154,-5923,6207,-5887,6249,-5830,6250,-5798,6272,-5738,6390,-5588,6579,-5218,6672,-5078,6949,-4801,7039,-4734,7159,-4671,7256,-4633,7375,-4625",
	"14:360,-272,250,-125",
	"14:1212,-2629,1250,-2750",
	"14:-7075,4401,-7013,4492,-7000,4546,-7000,4625",
	"14:3223,4777,3134,4644,3043,4542,2983,4458,2625,3750",
	"14:-895,4823,-882,4777,-866,4759,-779,4702,375,4125",
	"14:-3867,-3166,-3986,-3123,-4122,-3012,-4334,-2884,-4421,-2782,-4500,-2625",
	"14:-1714,-4570,-1736,-4444,-1728,-4405,-1702,-4365,-1652,-4326,-1344,-4172,-1240,-4132,-1169,-4126,-1084,-4149,-968,-4203,-914,-4219,-867,-4218,-830,-4204,-750,-4125",
	"14:-5453,311,-5625,250",
	"14:745,-6830,643,-6766,581,-6750,502,-6760,340,-6829,278,-6844,214,-6842,41,-6782,-7,-6781,-44,-6796,-163,-6890,-283,-6954,-380,-6991,-499,-7010,-668,-7081,-723,-7094,-779,-7094,-841,-7079,-906,-7047,-968,-7032,-1032,-7031,-1094,-7047,-1256,-7116,-1295,-7125,-1375,-7125",
	"14:-3776,1978,-3868,2002,-4086,2102,-4170,2125,-4625,2125",
	"14:-4635,7131,-4710,7047,-4769,7007,-4992,6992,-5258,6883,-5298,6875,-5594,6872,-5670,6849,-5838,6773,-5923,6750,-6500,6750",
	"14:-6868,-7301,-6866,-7142,-6827,-7028,-6641,-6665,-6512,-6502,-6390,-6296,-6334,-6253,-6255,-6241,-6158,-6204,-5750,-6000",
	"14:2190,1160,2250,1250",
	"14:2250,1250,2171,1408,2156,1470,2157,1534,2171,1589,2227,1713,2250,1798,2242,1869,2183,2010,2129,2090,2031,2172,1870,2241,1750,2250",
	"14:4636,-2133,4750,-2125",
	"14:-158,-3891,-250,-4000",
	"14:-1564,-600,-1676,-615,-1719,-634,-1762,-670,-1795,-716,-1890,-882,-2019,-1045,-2330,-1660,-2389,-1756,-2514,-1912,-2625,-2125",
	"14:5127,3118,5246,3235,5507,3390,5662,3514,6375,3875",
	"14:-796,2798,-875,2625",
	"14:-5139,-2108,-4988,-2124,-4795,-2125,-4710,-2149,-4594,-2203,-4499,-2261,-4375,-2375",
	"14:-2760,5227,-2857,5343,-2920,5374,-3750,5375",
	"14:-6810,-435,-6773,-321,-6743,-274,-6657,-204,-6500,-125",
	"14:3202,-5933,3360,-5877,3534,-5796,3588,-5781,3628,-5781,3672,-5798,3736,-5869,3864,-6081,3927,-6142,3972,-6174,4335,-6359,4491,-6483,4593,-6546,5000,-6750",
	"14:-2117,-5972,-2039,-5992,-1983,-6022,-1794,-6206,-1702,-6346,-1548,-6654,-1508,-6758,-1500,-6829,-1508,-6860,-1546,-6921,-1625,-7000",
	"14:617,7088,750,7125",
	"14:-2072,134,-2013,238,-1991,371,-1900,583,-1876,668,-1875,1250",
	"14:-435,2065,-475,2178,-526,2270,-875,2625",
	"14:-3644,4460,-3709,4562,-3768,4615,-3799,4625,-4000,4625",
	"14:2705,755,2632,869,2547,1032,2504,1090,2407,1171,2250,1250",
	"14:6878,6687,6876,6568,6856,6517,6829,6500,6750,6500",
	"14:-6730,7088,-6749,6984,-6750,6750",
	"14:1508,-2399,1625,-2500",
	"14:5117,5338,5269,5388,5500,5500",
}
-- All places of the realm map (NavRealmData, realm four): "x,z,radius".
local POIS = {
	"200,200,220",
	"-6000,400,220",
	"-600,-5300,220",
	"5100,-2500,220",
	"-300,-1500,200",
	"-1500,2500,200",
	"600,4600,200",
	"-4700,-2900,200",
	"-4600,3000,200",
	"-6800,-1900,200",
	"-3600,5700,200",
	"-3000,-4500,200",
	"2300,-4900,200",
	"-5700,-5400,200",
	"6200,-500,200",
	"5300,6100,200",
	"7000,3400,200",
	"1000,-3300,200",
	"1750,-1900,200",
	"1000,-100,200",
	"1900,1900,200",
	"1500,3000,200",
	"1500,4300,200",
	"2900,3700,200",
	"1800,5600,200",
	"2500,7000,200",
	"400,-4500,200",
}

-- ---------------------------------------------------------------------------------------------- helpers

local lastYield = 0
local function breathe()
	if os.clock() - lastYield > 0.03 then
		task.wait()
		lastYield = os.clock()
	end
end

local function fail(message)
	return { ok = false, error = message }
end

local function guardRun()
	if game:GetService("RunService"):IsRunning() then
		return "run this in Edit mode, not during a playtest"
	end
	return nil
end

local function vec(list)
	return Vector3.new(list[1], list[2], list[3])
end

local function abs(v)
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

local function turnY(degrees)
	return CFrame.Angles(0, math.rad(degrees), 0)
end

-- Layout coordinates of the generators (x east, y north, z up) in a part frame; yaw has the same sense in both.
local function at(x, y, z, yaw)
	return CFrame.new(x, z or 0, -y) * turnY(yaw or 0)
end

local function style(material, r, g, b, extra)
	local out = { material = Enum.Material[material], color = Color3.fromRGB(r, g, b) }
	for key, value in extra or {} do
		out[key] = value
	end
	return out
end

local S = {
	stone = style("Cobblestone", 132, 128, 118),
	cap = style("Limestone", 164, 158, 144),
	wood = style("WoodPlanks", 104, 74, 48),
	beam = style("Wood", 78, 56, 40),
	cloth = style("Fabric", 150, 52, 44),
	linen = style("Fabric", 206, 196, 170),
	iron = style("Metal", 58, 56, 58),
	fire = style("Neon", 255, 142, 52, { ghost = true, noShadow = true }),
	basalt = style("Basalt", 44, 40, 42),
	ash = style("Slate", 62, 58, 58),
	bone = style("Limestone", 168, 158, 134),
	hide = style("Fabric", 88, 48, 38),
}
local FIRE_LIGHT = Color3.fromRGB(255, 166, 92)

-- ---------------------------------------------------------------------------------------------- library

-- Rigid transform from bundle space to the place, from the marker centres.
local function solve(markers, parts)
	local from, to = {}, {}
	for index, marker in markers do
		from[index] = vec(marker.center)
		to[index] = parts[marker.name].CFrame.Position
	end
	local function basis(p)
		local x = (p[2] - p[1]).Unit
		local z = x:Cross(p[3] - p[1]).Unit
		return CFrame.fromMatrix(Vector3.zero, x, z:Cross(x), z)
	end
	local turn = basis(to) * basis(from):Inverse()
	local shift = Vector3.zero
	for index in from do
		shift += (to[index] - turn * from[index]) / #from
	end
	return CFrame.new(shift) * turn
end

-- Rotation snapped to whole quarter turns, or nil when it is anything else.
local function snapped(cf)
	local axes = {}
	for index, axis in { cf.XVector, cf.YVector, cf.ZVector } do
		local round = Vector3.new(math.round(axis.X), math.round(axis.Y), math.round(axis.Z))
		if (axis - round).Magnitude > 0.02 then
			return nil
		end
		axes[index] = round
	end
	return CFrame.fromMatrix(Vector3.zero, axes[1], axes[2], axes[3])
end

local function readBundle(bundle)
	local kit, number = string.match(bundle.name, "^eldoria%-kit%-(%a+)%-(%d+)$")
	if kit == nil then
		return nil, "unexpected bundle name " .. tostring(bundle.name)
	end
	local name = "Kit" .. string.upper(string.sub(kit, 1, 1)) .. string.sub(kit, 2) .. number
	local source = ServerStorage:FindFirstChild(name)
	if source == nil then
		return nil, "ServerStorage." .. name .. " is missing"
	end
	local parts = {}
	for _, inst in source:GetDescendants() do
		if inst:IsA("MeshPart") then
			if parts[inst.Name] then
				return nil, name .. ": two meshes are called " .. inst.Name
			end
			parts[inst.Name] = inst
		end
	end
	for _, list in { bundle.markers, bundle.meshes } do
		for _, mesh in list do
			if parts[mesh.name] == nil then
				return nil, name .. ": mesh " .. mesh.name .. " is missing"
			end
		end
	end
	local toBundle = solve(bundle.markers, parts):Inverse()
	local worst, found = 0, {}
	for _, list in { bundle.markers, bundle.meshes } do
		for _, mesh in list do
			local part = parts[mesh.name]
			local cf = toBundle * part.CFrame
			local residual = (cf.Position - vec(mesh.center)).Magnitude
			worst = math.max(worst, residual)
			if residual > MAX_RESIDUAL then
				return nil,
					string.format("%s: %s is %.2f studs off (scale or mirroring?)", name, mesh.name, residual)
			end
			local turn = snapped(cf)
			if turn == nil then
				return nil, name .. ": " .. mesh.name .. " is turned against its bundle"
			end
			local size = abs(turn:VectorToWorldSpace(part.Size))
			if (size - vec(mesh.size)).Magnitude > MAX_RESIDUAL then
				return nil, string.format("%s: %s has size %s", name, mesh.name, tostring(size))
			end
			if mesh.module then
				if mesh.sheet and SHEETS[mesh.sheet] == nil then
					return nil, "no texture ids for the sheet " .. mesh.sheet
				end
				table.insert(found, { mesh = mesh, part = part, turn = turn })
			end
		end
	end
	return { name = name, residual = worst, found = found }, nil
end

local collisionTable = nil

local function sibling(name)
	local tools = ServerStorage:FindFirstChild("_VR_Tools")
	local module = tools and tools:FindFirstChild(name)
	return if module then (require :: any)(module) else nil
end

local function loadCollision(given)
	collisionTable = given or collisionTable or sibling("KitCollision")
	return collisionTable ~= nil
end

local NO_COLLISION = "pass the collision table to prepare or mount it as ServerStorage._VR_Tools.KitCollision"

function M.prepare(manifest, collision)
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	manifest = manifest or sibling("KitManifest2")
	if manifest == nil then
		return fail("pass the manifest table or mount it as ServerStorage._VR_Tools.KitManifest2")
	elseif not loadCollision(collision) then
		return fail(NO_COLLISION)
	end
	local bundles, report = {}, {}
	for _, bundle in manifest.bundles do
		local result, reason = readBundle(bundle)
		if result == nil then
			return fail(reason)
		end
		table.insert(bundles, result)
		table.insert(report, { name = result.name, meshes = #result.found, residual = result.residual })
	end
	local lib, models, modules = Instance.new("Folder"), {}, 0
	lib.Name = LIB
	for _, bundle in bundles do
		for _, entry in bundle.found do
			local mesh = entry.mesh
			local model = models[mesh.module]
			if model == nil then
				model = Instance.new("Model")
				model.Name = mesh.module
				model.WorldPivot = CFrame.identity
				model.Parent = lib
				models[mesh.module] = model
				modules += 1
			end
			local part = entry.part:Clone()
			part:ClearAllChildren()
			part.CFrame = CFrame.new(vec(mesh.center) - vec(mesh.pivot)) * entry.turn
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Transparency = 0
			part.Color = Color3.new(mesh.color[1], mesh.color[2], mesh.color[3])
			part.Material = if mesh.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
			part.DoubleSided = mesh.doubleSided
			part.CastShadow = not mesh.doubleSided and not mesh.neon
			if mesh.sheet then
				local ids = SHEETS[mesh.sheet]
				local look = Instance.new("SurfaceAppearance")
				look.ColorMap = "rbxassetid://" .. ids[1]
				look.NormalMap = "rbxassetid://" .. ids[2]
				look.RoughnessMap = "rbxassetid://" .. ids[3]
				look.Parent = part
			end
			part.Parent = model
			breathe()
		end
	end
	local old = ServerStorage:FindFirstChild(LIB)
	if old then
		old:Destroy()
	end
	lib.Parent = ServerStorage
	return { ok = true, modules = modules, bundles = report }
end

-- ---------------------------------------------------------------------------------------------- output

-- container = nil only counts, so plan and build use the same code. Every position is a CFrame.
local function newSink(container)
	local lib = ServerStorage:FindFirstChild(LIB)
	local sink = { parts = 0, meshes = 0, lights = 0, guards = 0, chests = 0, modules = {}, problems = {} }
	local folder, solid = container, nil
	if container then
		solid = Instance.new("Folder")
		solid.Name = "Kollision"
		solid.Parent = container
	end
	function sink.group(name)
		if container then
			folder = Instance.new("Folder")
			folder.Name = name
			folder.Parent = container
		end
	end
	function sink.add(class, size, frame, look, shape)
		sink.parts += 1
		breathe()
		if container == nil then
			return nil
		end
		local part = Instance.new(class)
		if shape then
			part.Shape = Enum.PartType[shape]
		end
		part.Anchored = true
		part.CanTouch = false
		part.Size = size
		part.CFrame = frame
		part.Material = look.material
		part.Color = look.color
		if look.ghost then
			part.CanCollide = false
			part.CanQuery = false
		end
		if look.noShadow then
			part.CastShadow = false
		end
		part.Parent = folder
		return part
	end
	function sink.solid(name, class, size, frame)
		sink.parts += 1
		if container == nil then
			return
		end
		local part = Instance.new(class)
		part.Name = name
		part.Anchored = true
		part.CanTouch = false
		part.CastShadow = false
		part.Transparency = 1
		part.Size = size
		part.CFrame = frame
		part.Parent = solid
	end
	-- One kit module with its collision; the statues of the mark kit bring their own boxes. scale: a Vector3 in the axes
	-- of the module or nil. A piece that is turned by anything but quarter turns would be skewed, so that is an error.
	function sink.put(id, frame, scale)
		local by = scale or Vector3.one
		local function scaled(size, turn)
			if scale == nil then
				return size
			end
			local own = abs(turn:VectorToObjectSpace(by))
			for _, axis in { turn.XVector, turn.YVector, turn.ZVector } do
				local straight = math.max(math.abs(axis.X), math.abs(axis.Y), math.abs(axis.Z)) > 0.9999
				if not straight then
					error("module " .. id .. " has a turned piece and cannot be scaled", 0)
				end
			end
			return size * own
		end
		sink.modules[id] = (sink.modules[id] or 0) + 1
		breathe()
		local model = lib and lib:FindFirstChild(id)
		local shapes = collisionTable.modules[id]
		if model == nil then
			sink.problems["module " .. id .. " is not in ServerStorage." .. LIB .. ": run prepare()"] = true
		elseif container then
			for _, source in model:GetChildren() do
				local part = source:Clone()
				local cf = source.CFrame
				local turn = cf - cf.Position
				part.Size = scaled(source.Size, turn)
				part.CFrame = frame * CFrame.new(cf.Position * by) * turn
				part.Parent = folder
			end
		end
		sink.meshes += if model then #model:GetChildren() else 0
		if shapes then
			for _, row in shapes do
				sink.solid(
					id .. " " .. row[1],
					if row[2] == "wedge" then "WedgePart" else "Part",
					scaled(Vector3.new(row[6], row[7], row[8]), turnY(row[9])),
					frame * CFrame.new(Vector3.new(row[3], row[4], row[5]) * by) * turnY(row[9])
				)
			end
		elseif not collisionTable.cosmetic[id] and string.sub(id, 1, #MK) ~= MK then
			sink.problems["module " .. id .. " has no collision entry"] = true
		end
	end
	function sink.light(frame, range, brightness, color)
		sink.lights += 1
		if container then
			local host = Instance.new("Part")
			host.Name = "Licht"
			host.Anchored = true
			host.CanCollide = false
			host.CanQuery = false
			host.CanTouch = false
			host.CastShadow = false
			host.Transparency = 1
			host.Size = Vector3.one * 0.5
			host.CFrame = frame
			host.Parent = folder
			local light = Instance.new("PointLight")
			light.Range = range
			light.Brightness = brightness
			light.Color = color
			light.Shadows = false
			light.Parent = host
		end
	end
	local function marker(tag, name, position, parent, attributes)
		if container == nil then
			return nil
		end
		local part = Instance.new("Part")
		part.Name = name
		part.Size = Vector3.new(2, 1, 2)
		part.CFrame = CFrame.new(position)
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
		part.Transparency = 1
		for key, value in attributes do
			part:SetAttribute(key, value)
		end
		part.Parent = parent
		if tag then
			game:GetService("CollectionService"):AddTag(part, tag)
		end
		return part
	end
	-- points: at most 5 positions on a floor. All positions are floor level; the parts float one stud above.
	function sink.camp(site, points, attributes)
		assert(#points >= 1 and #points <= 5, "a camp has 1 to 5 SpawnPoints")
		local centre = Vector3.zero
		for _, point in points do
			centre += point / #points
		end
		attributes.GuardSite = site
		local camp = marker("EnemyCamp", "EnemyCamp_" .. site, centre + Vector3.yAxis, folder, attributes)
		for _, point in points do
			marker(nil, "SpawnPoint", point + Vector3.yAxis, camp, {})
			sink.guards += 1
		end
	end
	function sink.chest(site, position, covered)
		marker("LootContainer", "LootContainer_" .. site, position + Vector3.yAxis, folder, {
			GuardSite = site,
			Authored = if covered then true else nil,
		})
		sink.chests += 1
	end
	return sink
end

-- ---------------------------------------------------------------------------------------------- world access

local terrainParams
local function groundHit(x, z)
	if terrainParams == nil then
		terrainParams = RaycastParams.new()
		terrainParams.FilterType = Enum.RaycastFilterType.Include
		terrainParams.FilterDescendantsInstances = { workspace.Terrain }
		terrainParams.IgnoreWater = false
	end
	return workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), terrainParams)
end

-- Height of dry ground, or nil (no terrain, water, lava).
local function groundY(x, z)
	local hit = groundHit(x, z)
	if hit == nil or hit.Material == Enum.Material.Water or hit.Material == Enum.Material.CrackedLava then
		return nil
	end
	return hit.Position.Y
end

local function waterY(x, z)
	local hit = groundHit(x, z)
	return if hit and hit.Material == Enum.Material.Water then hit.Position.Y else nil
end

local function segmentDistance(ax, az, bx, bz, x, z)
	local dx, dz = bx - ax, bz - az
	local len2 = dx * dx + dz * dz
	local t = if len2 > 0 then math.clamp(((x - ax) * dx + (z - az) * dz) / len2, 0, 1) else 0
	return math.sqrt((x - ax - dx * t) ^ 2 + (z - az - dz * t) ^ 2)
end

local function numbers(text)
	local out = {}
	for number in string.gmatch(text, "-?%d+") do
		table.insert(out, tonumber(number))
	end
	return out
end

local function horizontalHalf(part)
	local cf, size = part.CFrame, part.Size
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	return (math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(l.X) * size.Z) / 2,
		(math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(l.Z) * size.Z) / 2
end

local CELL = 128

-- Everything a landmark must keep away from: every workspace folder "VierReiche..." except plants, backdrop and the
-- output of this tool. blocked(x, z, r) -> reason or nil for a disc.
local function readObstacles()
	local cells, large, discs, lines = {}, {}, {}, {}
	local function addBox(box)
		if box[2] - box[1] > 2048 or box[4] - box[3] > 2048 then
			table.insert(large, box)
			return
		end
		for ix = math.floor(box[1] / CELL), math.floor(box[2] / CELL) do
			for iz = math.floor(box[3] / CELL), math.floor(box[4] / CELL) do
				local key = ix * 65536 + iz
				cells[key] = cells[key] or {}
				table.insert(cells[key], box)
			end
		end
	end
	local function read(inst)
		if inst:IsA("BasePart") then
			local hx, hz = horizontalHalf(inst)
			local p = inst.CFrame.Position
			addBox({ p.X - hx, p.X + hx, p.Z - hz, p.Z + hz })
		end
	end
	for _, root in workspace:GetChildren() do
		local name = root.Name
		if
			string.sub(name, 1, 10) == "VierReiche"
			and name ~= OUT
			and name ~= "VierReiche_Natur"
			and name ~= "VierReiche_Kulisse"
		then
			for _, child in root:GetChildren() do
				if string.sub(child.Name, 1, 7) ~= "forest_" then -- woods of the place builder count as plants
					read(child)
					for _, inst in child:GetDescendants() do
						read(inst)
						breathe()
					end
				end
			end
		end
	end
	for _, text in POIS do
		local n = numbers(text)
		table.insert(discs, { x = n[1], z = n[2], r = n[3], name = "place" })
	end
	table.insert(discs, { x = ELF_CITY.x, z = ELF_CITY.z, r = ELF_CITY.r, name = "elf city" })
	local clearances = {
		SpawnZone = START_CLEARANCE,
		RunStart = START_CLEARANCE,
		ExtractionPoint = EXIT_CLEARANCE,
		EnemyCamp = CAMP_CLEARANCE,
		LootContainer = LOOT_CLEARANCE,
	}
	local own = workspace:FindFirstChild(OUT)
	for tag, clearance in clearances do
		for _, inst in game:GetService("CollectionService"):GetTagged(tag) do
			if
				inst:IsDescendantOf(workspace)
				and not (own and inst:IsDescendantOf(own))
				and (inst:IsA("BasePart") or inst:IsA("Model"))
			then
				local p = inst:GetPivot().Position
				table.insert(discs, { x = p.X, z = p.Z, r = clearance, name = tag })
			end
		end
	end
	for _, text in ROADS do
		local width, list = string.match(text, "^(%d+):(.*)$")
		local n = numbers(list)
		for i = 1, #n - 3, 2 do
			table.insert(lines, { n[i], n[i + 1], n[i + 2], n[i + 3], tonumber(width) / 2 + 10 })
		end
	end
	local function hits(box, x, z, r)
		local dx = math.max(box[1] - x, 0, x - box[2])
		local dz = math.max(box[3] - z, 0, z - box[4])
		return dx * dx + dz * dz < r * r
	end
	return function(x, z, r)
		for _, disc in discs do
			if (x - disc.x) ^ 2 + (z - disc.z) ^ 2 < (r + disc.r) ^ 2 then
				return disc.name
			end
		end
		for _, line in lines do
			if segmentDistance(line[1], line[2], line[3], line[4], x, z) < r + line[5] then
				return "road"
			end
		end
		for _, box in large do
			if hits(box, x, z, r) then
				return "building"
			end
		end
		for ix = math.floor((x - r) / CELL), math.floor((x + r) / CELL) do
			for iz = math.floor((z - r) / CELL), math.floor((z + r) / CELL) do
				for _, box in cells[ix * 65536 + iz] or {} do
					if hits(box, x, z, r) then
						return "building"
					end
				end
			end
		end
		return nil
	end
end

-- A Model or a BasePart is one plant. visit(plant, x, z, pad); pad = up to 16 studs of the crown.
local function eachPlant(visit)
	local function walk(inst, top)
		breathe()
		if not top and (inst:IsA("Model") or inst:IsA("BasePart")) then
			local p, pad
			if inst:IsA("Model") then
				local size = inst:GetExtentsSize()
				p, pad = inst:GetPivot().Position, math.max(size.X, size.Z) / 2
				visit(inst, p.X, p.Z, math.min(pad, 16), size.Y)
			else
				p, pad = inst.CFrame.Position, math.max(horizontalHalf(inst))
				visit(inst, p.X, p.Z, math.min(pad, 16), inst.Size.Y)
			end
		else
			for _, child in inst:GetChildren() do
				walk(child, false)
			end
		end
	end
	local nature = workspace:FindFirstChild("VierReiche_Natur")
	for _, folder in if nature then nature:GetChildren() else {} do
		if string.sub(folder.Name, -6) ~= "_Pfade" then
			walk(folder, true)
		end
	end
	local place = workspace:FindFirstChild("VierReiche")
	for _, child in if place then place:GetChildren() else {} do
		if string.sub(child.Name, 1, 7) == "forest_" then
			walk(child, true)
		end
	end
end

-- Moves the plants inside the footprint to ServerStorage.VR_RealmMoved.<which>, one folder per old parent.
local function movePlants(which, inside)
	local root = ServerStorage:FindFirstChild(MOVED)
	if root == nil then
		root = Instance.new("Folder")
		root.Name = MOVED
		root.Parent = ServerStorage
	end
	local list = {}
	eachPlant(function(inst, x, z, pad)
		if inside(x, z, pad) then
			table.insert(list, inst)
		end
	end)
	local folder, homes = root:FindFirstChild(which), {}
	if folder == nil then
		folder = Instance.new("Folder")
		folder.Name = which
		folder.Parent = root
	end
	for _, inst in list do
		local home = inst.Parent
		local store = homes[home]
		if store == nil then
			store = Instance.new("Folder")
			store.Name = home.Name
			local link = Instance.new("ObjectValue")
			link.Name = "Heimat"
			link.Value = home
			link.Parent = store
			local items = Instance.new("Folder")
			items.Name = "Pflanzen"
			items.Parent = store
			store.Parent = folder
			homes[home] = store
		end
		inst.Parent = store:FindFirstChild("Pflanzen")
		breathe()
	end
	return #list
end

-- Plants whose old folder is gone (the vegetation was cleared since) stay in the storage and are counted as lost.
local function returnPlants(which)
	local root = ServerStorage:FindFirstChild(MOVED)
	local folder = root and root:FindFirstChild(which)
	local back, lost = 0, 0
	for _, store in if folder then folder:GetChildren() else {} do
		local home, items = store:FindFirstChild("Heimat").Value, store:FindFirstChild("Pflanzen")
		if home and home:IsDescendantOf(workspace) then
			for _, inst in items:GetChildren() do
				inst.Parent = home
				back += 1
				breathe()
			end
			store:Destroy()
		else
			lost += #items:GetChildren()
		end
	end
	if folder and #folder:GetChildren() == 0 then
		folder:Destroy()
	end
	if root and #root:GetChildren() == 0 then
		root:Destroy()
	end
	return back, lost
end

-- ---------------------------------------------------------------------------------------------- sites

local function siteFrame(site)
	return CFrame.new(site.x, site.y or 0, site.z) * turnY(site.yaw)
end

-- Tests the rectangle { x0, x1, y0, y1 } (layout axes): free of obstacles, dry, and flat within spread.
local function judgeRect(blocked, F, rect, spread)
	local function spot(x, y)
		local p = F * Vector3.new(x, 0, -y)
		return p.X, p.Z
	end
	local width, depth = rect[2] - rect[1], rect[4] - rect[3]
	local columns, rows = math.ceil(width / 48), math.ceil(depth / 48)
	local radius = math.sqrt((width / columns) ^ 2 + (depth / rows) ^ 2) / 2
	for i = 1, columns do
		for j = 1, rows do
			local x, z = spot(rect[1] + (i - 0.5) * width / columns, rect[3] + (j - 0.5) * depth / rows)
			local reason = blocked(x, z, radius)
			if reason then
				return nil, nil, reason
			end
		end
	end
	local low, high = math.huge, -math.huge
	columns, rows = math.ceil(width / 12), math.ceil(depth / 12)
	for i = 0, columns do
		for j = 0, rows do
			local y = groundY(spot(rect[1] + i * width / columns, rect[3] + j * depth / rows))
			if y == nil then
				return nil, nil, "water or lava"
			end
			low, high = math.min(low, y), math.max(high, y)
			if high - low > spread then
				return nil, nil, "not flat enough"
			end
		end
	end
	breathe()
	return low, high, nil
end

-- A ramp from the edge (x, y) of a platform at height F.Y outwards (dy = 1 north, -1 south) until it meets the ground.
local function findRamp(F, x, y, dy)
	for length = 6, 72, 3 do
		local p = F * Vector3.new(x, 0, -(y + dy * length))
		local ground = groundY(p.X, p.Z)
		if ground == nil then
			return nil
		elseif math.abs(F.Y - ground) <= 0.38 * length then
			return { x = x, y = y, dy = dy, length = length, drop = F.Y - ground }
		end
	end
	return nil
end

local function buildRamp(sink, F, ramp, width, look)
	local top = F * Vector3.new(ramp.x, 0, -ramp.y)
	local foot = F * Vector3.new(ramp.x, -ramp.drop - 0.2, -(ramp.y + ramp.dy * ramp.length))
	local way = foot - top
	sink.add(
		"Part",
		Vector3.new(width, 4, way.Magnitude + 2),
		CFrame.lookAt((top + foot) / 2, foot) * CFrame.new(0, -2, 0),
		look
	)
end

local TOWN_RECT = { -117, 117, -53, 74 }
local PIER_WATER = { { 0, -62 }, { 0, -74 }, { 0, -88 }, { -44, -72 }, { -44, -86 } }

local function judgeTown(blocked, x, z, yaw)
	local site = { x = x, y = 0, z = z, yaw = yaw }
	local low, high, reason = judgeRect(blocked, siteFrame(site), TOWN_RECT, TOWN_SPREAD)
	if low == nil then
		return nil, reason
	end
	site.y, site.low, site.score = high + 0.3, low, high - low
	-- Waterside: only where the water that is there already has the right height below the paving.
	local water, first = 0, nil
	for _, point in PIER_WATER do
		local p = siteFrame(site) * Vector3.new(point[1], 0, -point[2])
		local level = waterY(p.X, p.Z)
		if level and (first == nil or math.abs(level - first) < 0.5) then
			first = first or level
			water += 1
		end
	end
	if water == #PIER_WATER then
		local wanted = first + PIER_DROP
		if site.y <= wanted + PIER_TOLERANCE and wanted - site.y <= 6 then
			site.y, site.water = math.max(site.y, wanted), first
			site.score -= 20
		end
	end
	local F = siteFrame(site)
	site.north = findRamp(F, 0, TOWN_RECT[4], 1)
	site.south = if site.water then nil else findRamp(F, 0, TOWN_RECT[3], -1)
	if site.north == nil or (site.south == nil and site.water == nil) then
		return nil, "no ground for the ramps"
	end
	return site
end

-- The fortress layout starts at its west tower; the site is the middle of the courtyard.
local FORT_X, FORT_Y, GATE_X = 176, 80, 152
local FORT_RECT = { -3, 355, -5, 163 }

local function fortFrame(site)
	return siteFrame(site) * CFrame.new(-FORT_X, 0, FORT_Y)
end

local function judgeFortress(blocked, x, z, yaw, trees)
	local site = { x = x, y = 0, z = z, yaw = yaw }
	local low, high, reason = judgeRect(blocked, fortFrame(site), FORT_RECT, FORT_SPREAD)
	if low == nil then
		return nil, reason
	end
	site.y, site.low = high + 0.3, low
	site.gate = findRamp(fortFrame(site), GATE_X, FORT_RECT[3], -1)
	if site.gate == nil then
		return nil, "no ground for the ramp"
	end
	-- Trees between 100 and 450 studs in front of the gate side: the forest the fortress stands behind.
	local inverse, count = fortFrame(site):Inverse(), 0
	for _, tree in trees do
		local p = inverse * Vector3.new(tree[1], site.y, tree[2])
		if p.X > -120 and p.X < 470 and p.Z > 100 and p.Z < 450 then
			count += 1
		end
	end
	site.trees = count
	site.score = high - low - math.min(count, 80) / 2
	return site
end

local PLINTH = { -80, 80, -74, 62 } -- layout axes: the front of the statue is -y

local function judgeWardens(blocked, x, z, yaw, distance)
	if waterY(x, z) == nil then
		return nil, "no river between the statues"
	end
	local site = { x = x, y = 0, z = z, yaw = yaw, distance = distance, score = 0 }
	for index, side in { -1, 1 } do
		-- Local +Z is the front, so the statue at -distance looks across the river as it is and the other one is turned.
		local F = siteFrame(site) * CFrame.new(0, 0, side * distance) * turnY(if side > 0 then 180 else 0)
		local low, high, reason = judgeRect(blocked, F, PLINTH, WARDEN_SPREAD)
		if low == nil then
			return nil, reason
		end
		site[index] = low - 1 -- the foot of the plinth is sunk to the lowest ground
		site.score += high - low
	end
	if math.abs(site[1] - site[2]) > 24 then
		return nil, "the banks differ too much"
	end
	return site
end

local function orcTrees()
	local trees = {}
	eachPlant(function(_, x, z, _, height)
		if height > 14 then
			table.insert(trees, { x, z })
		end
	end)
	return trees
end

-- Best place around the candidates; the first candidate with a result wins, for the fortress the best of all.
local function search(which, blocked, override)
	local judge, extra, all = judgeTown, nil, false
	if which == "fortress" then
		judge, extra, all = judgeFortress, orcTrees(), true
	elseif which == "wardens" then
		judge = judgeWardens
	end
	local centres = SITES[which]
	if override then
		for _, key in { "x", "z", "yaw" } do
			if type(override[key]) ~= "number" then
				return nil, "the override needs the numbers x, z and yaw"
			end
		end
		centres = { override }
	end
	local best, last = nil, "none"
	for _, centre in centres do
		for reach = 0, if override then 0 else 60, 15 do
			for step = 0, if reach == 0 then 0 else 7 do
				local x = centre.x + math.sin(math.rad(step * 45)) * reach
				local z = centre.z + math.cos(math.rad(step * 45)) * reach
				local site, reason = judge(blocked, x, z, centre.yaw, extra or centre.distance or 180)
				if site and (best == nil or site.score < best.score) then
					best = site
				end
				last = reason or last
			end
		end
		if best and not all then
			break
		end
	end
	if best == nil then
		return nil, "no usable site for " .. which .. ": " .. last
	end
	return best, nil
end

-- inside(x, z, pad) for the plants of a landmark.
local function footprint(which, site)
	local rects = {}
	local function rect(F, x0, x1, y0, y1)
		table.insert(rects, { F:Inverse(), x0, x1, y0, y1 })
	end
	if which == "town" then
		rect(siteFrame(site), -121, 121, if site.water then -92 else -60, 78)
		rect(siteFrame(site), -18, 18, -126, 146)
	elseif which == "fortress" then
		rect(fortFrame(site), -7, 359, -9, 167)
		rect(fortFrame(site), GATE_X - 28, GATE_X + 28, -100, 0)
	else
		for _, side in { -1, 1 } do
			local turn = turnY(if side > 0 then 180 else 0)
			rect(siteFrame(site) * CFrame.new(0, 0, side * site.distance) * turn, -84, 84, -78, 66)
		end
	end
	return function(x, z, pad)
		for _, r in rects do
			local p = r[1] * Vector3.new(x, 0, z)
			if p.X > r[2] - pad and p.X < r[3] + pad and -p.Z > r[4] - pad and -p.Z < r[5] + pad then
				return true
			end
		end
		return false
	end
end

-- ---------------------------------------------------------------------------------------------- market town

-- Interior plan of tools/gen/town_kit_layout.py: { module, x, y, yaw, scale } in the house frame, door wall at -y.
-- chest and guard are free spots of the same plan. depth = D. All of it in the unscaled house: the built one is HOUSE_WIDE
-- times as wide and deep and HOUSE_TALL times as high, because the camera needs the room. The positions of the furniture
-- grow with it, its size does not.
local HOUSE_WIDE, HOUSE_TALL = 1.35, 1.15
local HOUSES = {
	s = {
		depth = 18,
		chest = { -1, 0.4 },
		furniture = {
			{ "cottage-bed", -2.2, 5.6, 90, 1 },
			{ "cottage-shelf", -6.25, 0.5, 90, 1 },
			{ "crate-stack", 5.3, 3, 90, 0.8 },
		},
	},
	m = {
		depth = 20,
		chest = { 4.5, -0.4 },
		guard = { -4, -5 },
		furniture = {
			{ "cottage-hearth", 5.2, 6.5, 0, 0.8 },
			{ "cottage-bed", -7.6, 4.2, 0, 1 },
			{ "cottage-table", -2.3, 1.7, 0, 0.9 },
			{ "cottage-shelf", 9.25, -0.5, -90, 1 },
			{ "crate-stack", 5.6, -6.8, 0, 1 },
		},
	},
	l = {
		depth = 22,
		chest = { 0.1, -6 },
		guard = { -7, -5.5 },
		furniture = {
			{ "inn-bar", 6, 4.9, 0, 1 },
			{ "cottage-hearth", -10.5, 4, 90, 0.8 },
			{ "tavern-table", -4.5, 2.6, 0, 0.8 },
			{ "tavern-table", 6, -5.4, 0, 0.8 },
			{ "crate-stack", 11, -6.8, 90, 0.7 },
		},
	},
}
-- Width, height, depth from assets/specs/env-surprise-hum-*.json; boxes of the stand-in in fractions of that size:
-- { x, y, z, width, height, depth, style }, x and z from the middle (front = +z), y = lower edge.
local FURNITURE = {
	["cottage-bed"] = {
		size = { 4.643, 4.107, 9.464 },
		{ 0, 0.1, 0, 1, 0.22, 1, "beam" },
		{ 0, 0.32, 0.03, 0.88, 0.16, 0.9, "cloth" },
		{ 0, 0.48, -0.36, 0.7, 0.12, 0.16, "linen" },
		{ 0, 0, -0.48, 1, 1, 0.04, "wood" },
	},
	["cottage-hearth"] = {
		size = { 11.446, 15.821, 6.25 },
		{ -0.38, 0, 0, 0.24, 0.42, 1, "stone" },
		{ 0.38, 0, 0, 0.24, 0.42, 1, "stone" },
		{ 0, 0, -0.42, 0.52, 0.42, 0.16, "stone" },
		{ 0, 0.42, 0, 1, 0.12, 1, "cap" },
		{ 0, 0.54, -0.15, 0.5, 0.46, 0.7, "stone" },
		{ 0, 0.02, 0, 0.3, 0.1, 0.3, "fire" },
	},
	["cottage-shelf"] = {
		size = { 5, 7.26, 1.429 },
		{ -0.47, 0, 0, 0.06, 1, 1, "beam" },
		{ 0.47, 0, 0, 0.06, 1, 1, "beam" },
		{ 0, 0.1, 0, 0.9, 0.04, 1, "wood" },
		{ 0, 0.5, 0, 0.9, 0.04, 1, "wood" },
		{ 0, 0.94, 0, 0.9, 0.04, 1, "wood" },
	},
	["cottage-table"] = {
		size = { 6.071, 3.786, 6.214 },
		{ 0, 0.86, 0, 0.8, 0.14, 0.56, "wood" },
		{ 0, 0, 0, 0.14, 0.86, 0.14, "beam" },
		{ 0, 0.4, 0.42, 0.7, 0.12, 0.14, "wood" },
		{ 0, 0.4, -0.42, 0.7, 0.12, 0.14, "wood" },
	},
	["crate-stack"] = {
		size = { 7.208, 4.696, 4.02 },
		{ -0.24, 0, 0, 0.5, 0.6, 0.9, "wood" },
		{ 0.28, 0, 0, 0.42, 0.5, 0.8, "beam" },
		{ -0.2, 0.6, 0, 0.34, 0.4, 0.6, "wood" },
	},
	["inn-bar"] = {
		size = { 13.571, 7.143, 10.196 },
		{ 0, 0, 0.34, 0.96, 0.5, 0.2, "beam" },
		{ 0, 0.5, 0.34, 1, 0.05, 0.28, "wood" },
		{ 0, 0, -0.44, 0.96, 1, 0.12, "wood" },
	},
	["tavern-table"] = {
		size = { 8.265, 3.643, 8.973 },
		{ 0, 0.88, 0, 0.9, 0.12, 0.5, "wood" },
		{ -0.3, 0, 0, 0.1, 0.88, 0.3, "beam" },
		{ 0.3, 0, 0, 0.1, 0.88, 0.3, "beam" },
		{ 0, 0.44, 0.4, 0.9, 0.12, 0.16, "wood" },
		{ 0, 0.44, -0.4, 0.9, 0.12, 0.16, "wood" },
	},
}

-- An env-surprise-hum module that is already in the place, as { part, frame } list around its floor centre, or nil.
-- Its size must fit the specification, so a scaled or differently turned import falls back to the stand-in.
local function findFurniture(name)
	local id = "env-surprise-hum-" .. name
	local source = nil
	for _, service in { ServerStorage, game:GetService("ReplicatedStorage"), workspace } do
		source = source or service:FindFirstChild(id, true)
	end
	if source == nil then
		return nil
	end
	local parts = {}
	for _, inst in { source, table.unpack(source:GetDescendants()) } do
		if inst:IsA("MeshPart") then
			table.insert(parts, inst)
		end
	end
	if #parts == 0 then
		return nil
	end
	local base = parts[1].CFrame
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, part in parts do
		local cf = base:ToObjectSpace(part.CFrame)
		local half = (
			abs(cf.RightVector) * part.Size.X
			+ abs(cf.UpVector) * part.Size.Y
			+ abs(cf.LookVector) * part.Size.Z
		) / 2
		low, high = low:Min(cf.Position - half), high:Max(cf.Position + half)
	end
	local size = high - low
	local offset = abs(size - vec(FURNITURE[name].size))
	if math.max(offset.X, offset.Y, offset.Z) > 0.6 then
		return nil
	end
	local origin = CFrame.new((low.X + high.X) / 2, low.Y, (low.Z + high.Z) / 2):Inverse()
	local out = {}
	for _, part in parts do
		table.insert(out, { part = part, frame = origin * base:ToObjectSpace(part.CFrame) })
	end
	return out
end

local function furnish(sink, found, name, frame, scale)
	local plan = FURNITURE[name]
	local size = vec(plan.size) * scale
	if found[name] then
		for _, entry in found[name] do
			sink.mesh(entry.part, frame, entry.frame, scale)
		end
	else
		for _, box in ipairs(plan) do
			local part = Vector3.new(box[4] * size.X, box[5] * size.Y, box[6] * size.Z)
			local look = S[box[7]]
			sink.add(
				"Part",
				part,
				frame * CFrame.new(box[1] * size.X, box[2] * size.Y + part.Y / 2, box[3] * size.Z),
				{ material = look.material, color = look.color, ghost = true, noShadow = look.noShadow }
			)
		end
	end
	-- One plain box, a little smaller than the piece, so nobody gets stuck on legs and corners.
	sink.solid(
		"Moebel " .. name,
		"Part",
		size * Vector3.new(0.94, 1, 0.94),
		frame * CFrame.new(0, size.Y / 2, 0)
	)
	if name == "cottage-hearth" then
		sink.light(frame * CFrame.new(0, 3, size.Z / 2 + 0.6), 20, 0.9, FIRE_LIGHT)
	end
end

local function buildTown(sink, site)
	local F = siteFrame(site)
	local function put(name, x, y, z, yaw, scale)
		sink.put(name, F * at(x, y, z, yaw), scale)
	end
	local function floor(x, y)
		return (F * at(x, y, 0.6)).Position
	end
	local found = {}
	for name in FURNITURE do
		found[name] = findFurniture(name)
	end
	sink.stats.furnitureMeshes = 0
	for _ in found do
		sink.stats.furnitureMeshes += 1
	end

	sink.group("Fundament")
	local x0, x1, y0, y1 = table.unpack(TOWN_RECT)
	local depth = site.y - site.low + 5 + (if site.water then 8 else 0)
	sink.add(
		"Part",
		Vector3.new(x1 - x0, depth, y1 - y0),
		F * at((x0 + x1) / 2, (y0 + y1) / 2, -depth / 2),
		S.stone
	)
	buildRamp(sink, F, site.north, 16, S.stone)
	if site.south then
		buildRamp(sink, F, site.south, 34, S.stone)
	end

	sink.group("Platz")
	for x = -64, 64, 16 do
		for y = -40, 40, 16 do
			put(TK .. "paving-tile", x, y)
		end
	end
	put(TK .. "fountain", 0, 0)
	for _, side in { -1, 1 } do
		put(TK .. "paving-tile", side * 81, 40, 0, 0, Vector3.new(1.125, 1, 1)) -- up to the house beside the tower
		for _, y in { -30, 14, 34 } do
			put(TK .. "lamp-post", side * 30, y)
			sink.light(F * at(side * 30, y, 11.2), 34, 1, FIRE_LIGHT)
		end
		for k = 0, 2 do
			put(TK .. "low-wall", side * (32 + 16 * k), -52)
		end
	end
	put(TK .. "banner-pole-red", -16, 40)
	put(TK .. "banner-pole-blue", 16, 40)
	put(TK .. "stall-produce", -40, -26)
	put(TK .. "stall-cloth", 40, -26)
	put(TK .. "handcart", -22, -34, 0, 20)

	-- The crownkeep walls of the layout are not in the uploaded kits; plain stone stands in for them.
	sink.group("Tor")
	put(TK .. "clock-tower-base", 0, 58)
	put(TK .. "clock-tower-shaft", 0, 58, 26)
	put(TK .. "clock-tower-clock", 0, 58, 60)
	put(TK .. "clock-tower-spire", 0, 58, 82)
	for _, side in { -1, 1 } do
		sink.add("Part", Vector3.new(50, 18, 5), F * at(side * 36, 62, 9), S.stone)
		sink.add("Part", Vector3.new(50, 1.2, 6.4), F * at(side * 36, 62, 18.6), S.cap)
		for k = 0, 5 do
			sink.add("Part", Vector3.new(4, 3, 1.6), F * at(side * (15 + 8.4 * k), 64.2, 20.7), S.stone)
		end
		sink.add("Part", Vector3.new(18, 30, 18), F * at(side * 70, 62, 15), S.stone)
		sink.add("Part", Vector3.new(20, 2, 20), F * at(side * 70, 62, 31), S.cap)
		for _, corner in { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } } do
			local x, y = side * 70 + corner[1] * 8, 62 + corner[2] * 8
			sink.add("Part", Vector3.new(4, 4, 4), F * at(x, y, 34), S.stone)
		end
	end

	-- { size, y of the middle, x of the door wall }. The gables are 44.5, 36.4 and 28.3 wide and reach 9.1 in front of the
	-- door wall, so the row is longer than the square: its last house stands back behind the corner tower.
	local rows = {
		{ "West", 90, -1, { { "l", -29.2, 72 }, { "m", 11.4, 72 }, { "s", 43.9, 90 } } },
		{ "Ost", -90, 1, { { "m", -33.2, 72 }, { "l", 7.4, 72 }, { "s", 43.9, 90 } } },
	}
	local scale = Vector3.new(HOUSE_WIDE, HOUSE_TALL, HOUSE_WIDE)
	for _, row in rows do
		local id = "Marktstadt_" .. row[1]
		local guards = { floor(row[3] * 62, -14), floor(row[3] * 62, 14) }
		for _, house in row[4] do
			local key, y = house[1], house[2]
			local plan = HOUSES[key]
			local H = F * at(row[3] * (house[3] + plan.depth * HOUSE_WIDE / 2), y, 0, row[2])
			local function inHouse(px, py, yaw)
				return H * at(px * HOUSE_WIDE, py * HOUSE_WIDE, 0.5 * HOUSE_TALL, yaw)
			end
			sink.group("Haus_" .. row[1] .. "_" .. key)
			sink.put(TK .. "house-ground-" .. key, H, scale)
			sink.put(TK .. "house-upper-" .. key, H, scale)
			sink.put(TK .. "house-roof-" .. key, H, scale)
			for _, item in plan.furniture do
				furnish(sink, found, item[1], inHouse(item[2], item[3], item[4]), item[5])
			end
			sink.chest(id, inHouse(plan.chest[1], plan.chest[2]).Position, true)
			if plan.guard then
				table.insert(guards, inHouse(plan.guard[1], plan.guard[2]).Position)
			end
		end
		sink.group("Wache_" .. row[1])
		sink.camp(id, guards, { GuardKind = "bandit", WanderRadius = 4, LeashRange = 60 })
	end

	if site.water then
		sink.group("Steg")
		local W = site.water - site.y
		local drop = 0.6 - (W + 4)
		local steps = math.ceil(drop / 1.3 - 0.1)
		for k = 1, steps - 1 do -- from the paving down to the deck
			local height = drop * (steps - k) / steps
			sink.add(
				"Part",
				Vector3.new(14, height, 1.8),
				F * at(0, -52.1 - 1.8 * k, W + 4 + height / 2),
				S.stone
			)
		end
		for k = 0, 2 do
			put(TK .. "pier-deck", 0, -54 - 12 * k, W)
		end
		for _, side in { -1, 1 } do
			put(TK .. "bollard", side * 9, -50)
			put(TK .. "pile", side * 12, -88, W + 4)
		end
		put(TK .. "stilt-platform", -44, -78, W)
		put(TK .. "ladder", -44, -86.2, W + 7)
		put(TK .. "pile", -22, -66, W + 4)
	end

	sink.group("Wache_Platz")
	sink.camp(
		"Marktstadt_Platz",
		{ floor(0, -20), floor(-17, -6), floor(17, -6), floor(-15, 17), floor(15, 17) },
		{ Boss = true, GuardKind = "bandit", WanderRadius = 8, LeashRange = 70 }
	)
	sink.chest("Marktstadt_Platz", floor(-44, -40), false)
	sink.chest("Marktstadt_Platz", floor(44, -40), false)
	sink.camp(
		"Marktstadt_Tor",
		{ floor(-6, 34), floor(6, 34), floor(0, 40) },
		{ GuardKind = "bandit", WanderRadius = 6, LeashRange = 60 }
	)
	sink.chest("Marktstadt_Tor", floor(-44, 42), false)
end

-- ---------------------------------------------------------------------------------------------- war fortress

local function buildFortress(sink, site)
	local F = fortFrame(site)
	local function put(name, x, y, yaw)
		sink.put(name, F * at(x, y, 0, yaw))
	end
	local function floor(x, y, z)
		return (F * at(x, y, z or 0)).Position
	end
	local function box(w, h, d, x, y, z, look)
		sink.add("Part", Vector3.new(w, h, d), F * at(x, y, z + h / 2), look)
	end
	sink.stats.forestTrees = site.trees

	sink.group("Fundament")
	local x0, x1, y0, y1 = table.unpack(FORT_RECT)
	local depth = site.y - site.low + 5
	box(x1 - x0, depth, y1 - y0, (x0 + x1) / 2, (y0 + y1) / 2, -depth, S.basalt)
	buildRamp(sink, F, site.gate, 30, S.basalt)

	sink.group("Mauern")
	put(AF .. "corner-tower", 0, 0)
	put(AF .. "wall", 32, 0)
	put(AF .. "wall-stair", 80, 0)
	put(AF .. "gatehouse-broken", 128, 0)
	put(AF .. "wall", 176, 0)
	put(AF .. "wall-broken", 224, 0)
	put(AF .. "wall", 272, 0)
	put(AF .. "corner-tower", 352, 0, 90)
	put(AF .. "wall", 32, 32, 90)
	put(AF .. "wall", 32, 80, 90)
	put(AF .. "wall", 352, 32, 90)
	put(AF .. "wall-broken", 352, 80, 90)
	put(AF .. "corner-tower", 0, 160, -90)
	put(AF .. "corner-tower", 352, 160, 180)
	for k = 1, 6 do
		put(AF .. "wall", 32 + 48 * k, 160, 180)
	end

	-- Outworks follow the ground. The layout leaves its gap in the spikes beside the gate; here it is in front of it.
	sink.group("Vorwerk")
	local function outwork(name, x, y, yaw, reach, spread)
		local low, high = math.huge, -math.huge
		for t = 0, 1, 0.5 do
			local p = F * at(x, y, 0, yaw) * Vector3.new(reach * t, 0, -reach / 2)
			local ground = groundY(p.X, p.Z)
			if ground == nil or site.blocked(p.X, p.Z, reach / 2) then
				sink.stats.outworksSkipped += 1
				return
			end
			low, high = math.min(low, ground), math.max(high, ground)
		end
		if high - low > spread then
			sink.stats.outworksSkipped += 1
			return
		end
		sink.put(name, F * at(x, y, low - 0.2 - site.y, yaw))
	end
	sink.stats.outworksSkipped = 0
	for k = 0, 24 do
		if k < 8 or k > 10 then
			outwork(AF .. "spike-row", k * 16, -80, 0, 16, 4)
		end
	end
	outwork(AF .. "palisade-end", -144, -48, 0, 26, 7)
	outwork(AF .. "palisade-corner", 384, -96, 90, 30, 7)

	sink.group("Hof")
	for _, spot in { { 62, 60 }, { 118, 100 }, { 234, 100 }, { 292, 60 } } do
		box(5, 3, 5, spot[1], spot[2], 0, S.iron)
		box(3.4, 1.8, 3.4, spot[1], spot[2], 3, S.fire)
		sink.light(F * at(spot[1], spot[2], 7), 46, 1.4, FIRE_LIGHT)
	end
	for index, x in { 70, 282 } do -- open plank sheds against the back wall
		for _, corner in { { -13, 116 }, { 13, 116 }, { -13, 131 }, { 13, 131 } } do
			box(1.6, 14, 1.6, x + corner[1], corner[2], 0, S.beam)
		end
		box(30, 1.2, 20, x, 123.5, 14, S.hide)
		box(27, 12, 1, x, 131.5, 0, S.wood)
		box(6, 4, 4, x - 9, 128, 0, S.wood)
		box(4, 5, 4, x + 10, 128, 0, S.beam)
		local id = "Kriegsfestung_Hof_" .. (if index == 1 then "West" else "Ost")
		sink.camp(id, {
			floor(x, 108),
			floor(x - 16, 96),
			floor(x + 16, 96),
			floor(x - 10, 74),
			floor(x + 10, 74),
		}, { WanderRadius = 10, LeashRange = 80 })
		sink.chest(id, floor(x, 125), true)
	end
	box(40, 2, 24, 176, 120, 0, S.ash) -- the warlord's place
	box(26, 2, 14, 176, 123, 2, S.basalt)
	box(8, 9, 2, 176, 129, 4, S.beam)
	box(8, 2, 5, 176, 126, 4, S.hide)
	for _, side in { -1, 1 } do
		box(2, 16, 2, 176 + side * 16, 129, 2, S.beam)
		box(5, 7, 0.6, 176 + side * 16, 127.6, 9, S.cloth)
		box(3, 2.4, 3, 176 + side * 16, 129, 18, S.bone)
	end
	sink.light(F * at(176, 116, 14), 50, 1.2, FIRE_LIGHT)

	sink.group("Wachen")
	sink.camp("Kriegsfestung_Warlord", {
		floor(176, 102),
		floor(158, 98),
		floor(194, 98),
		floor(150, 112),
		floor(202, 112),
	}, { Boss = true, WanderRadius = 6, LeashRange = 80 })
	sink.chest("Kriegsfestung_Warlord", floor(167, 122, 4), false)
	sink.chest("Kriegsfestung_Warlord", floor(185, 122, 4), false)
	sink.camp(
		"Kriegsfestung_Tor",
		{ floor(136, 46), floor(172, 46), floor(154, 58) },
		{ WanderRadius = 8, LeashRange = 70 }
	)
	sink.chest("Kriegsfestung_Tor", floor(206, 40), false)
	local watch = {}
	for _, spot in { { 134, -72 }, { 172, -72 }, { 152, -88 } } do
		local p = F * at(spot[1], spot[2])
		local ground = groundY(p.X, p.Z)
		if ground then
			table.insert(watch, Vector3.new(p.X, ground, p.Z))
		end
	end
	if #watch > 0 then
		sink.camp("Kriegsfestung_Vorfeld", watch, { WanderRadius = 10, LeashRange = 80 })
	end
end

-- ---------------------------------------------------------------------------------------------- wardens

-- Simple boxes { centre, size } in the frame that all modules of one statue share.
local WARDENS = {
	{
		name = "Speerwaechter",
		modules = {
			"plinth-a",
			"warden-spear-robe",
			"warden-spear-body",
			"warden-spear-head",
			"warden-spear-spear",
			"warden-spear-lantern",
		},
		boxes = {
			{ { 0, 25, 6 }, { 146, 50, 120 } },
			{ { 0, 135, 2 }, { 120, 170, 90 } },
			{ { 0, 285, 2 }, { 96, 130, 56 } },
			{ { -60, 260, 27 }, { 12, 420, 12 } },
		},
		lantern = { 59, 162, 56 },
	},
	{
		name = "Schildwaechter",
		modules = {
			"plinth-b",
			"warden-shield-robe",
			"warden-shield-body",
			"warden-shield-head",
			"warden-shield-shield",
		},
		boxes = {
			{ { 0, 25, 6 }, { 146, 50, 120 } },
			{ { 0, 135, 2 }, { 116, 170, 88 } },
			{ { 0, 285, 2 }, { 100, 130, 56 } },
			{ { 38, 150, 64 }, { 100, 200, 24 } },
			{ { -39, 150, 35 }, { 60, 204, 12 } },
		},
	},
}

local function buildWardens(sink, site)
	for index, side in { -1, 1 } do
		local warden = WARDENS[index]
		local turn = turnY(if side > 0 then 180 else 0)
		local F = siteFrame(site) * CFrame.new(0, site[index] - site.y, side * site.distance) * turn
		sink.group(warden.name)
		for _, module in warden.modules do
			sink.put(MK .. module, F)
		end
		for _, box in warden.boxes do
			sink.solid(warden.name, "Part", vec(box[2]), F * CFrame.new(vec(box[1])))
		end
		if warden.lantern then
			sink.light(F * CFrame.new(vec(warden.lantern)), 60, 2, FIRE_LIGHT)
		end
	end
end

-- ---------------------------------------------------------------------------------------------- grass

local TERRAIN_CELL = 4
local GRASS_MARGIN = 6 -- studs around the foundation: the blades lean out of their voxel
local BARE = Enum.Material.LeafyGrass -- same colour family as Grass, but without blades
local STORE_TEXT = 100000 -- characters per StringValue (the engine allows 200,000)

-- One run of voxels { ix, iy, iz, count } along z. ReplaceMaterial leaves shape, water and other materials alone.
local function swapRun(run, from, to)
	local low = Vector3.new(run[1], run[2], run[3]) * TERRAIN_CELL
	local size = Vector3.new(1, 1, run[4]) * TERRAIN_CELL
	workspace.Terrain:ReplaceMaterial(Region3.new(low, low + size), TERRAIN_CELL, from, to)
	breathe()
end

-- Runs of Grass voxels below the foundation of the town, near the surface.
local function grassRuns(site)
	local F = siteFrame(site)
	local inverse, columns = F:Inverse(), {}
	local x0, x1, y0, y1 = table.unpack(TOWN_RECT)
	local reach = math.max(-x0, x1, -y0, y1) * 1.5 + GRASS_MARGIN
	local low, high = math.huge, -math.huge
	local ix0, ix1 = math.floor((site.x - reach) / TERRAIN_CELL), math.floor((site.x + reach) / TERRAIN_CELL)
	local iz0, iz1 = math.floor((site.z - reach) / TERRAIN_CELL), math.floor((site.z + reach) / TERRAIN_CELL)
	for ix = ix0, ix1 do
		for iz = iz0, iz1 do
			local x, z = (ix + 0.5) * TERRAIN_CELL, (iz + 0.5) * TERRAIN_CELL
			local p = inverse * Vector3.new(x, site.y, z)
			if
				p.X > x0 - GRASS_MARGIN
				and p.X < x1 + GRASS_MARGIN
				and -p.Z > y0 - GRASS_MARGIN
				and -p.Z < y1 + GRASS_MARGIN
			then
				local ground = groundY(x, z)
				if ground then
					columns[ix * 65536 + iz] = true
					low, high = math.min(low, ground), math.max(high, ground)
				end
			end
		end
		breathe()
	end
	local runs = {}
	if low > high then
		return runs
	end
	local iy0, iy1 = math.floor((low - 6) / TERRAIN_CELL), math.ceil((high + 3) / TERRAIN_CELL)
	for from = ix0, ix1, 16 do
		local to = math.min(from + 16, ix1 + 1)
		local materials = workspace.Terrain:ReadVoxels(
			Region3.new(
				Vector3.new(from, iy0, iz0) * TERRAIN_CELL,
				Vector3.new(to, iy1, iz1 + 1) * TERRAIN_CELL
			),
			TERRAIN_CELL
		)
		for ix = from, to - 1 do
			for iy = iy0, iy1 - 1 do
				local row, run = materials[ix - from + 1][iy - iy0 + 1], nil
				for iz = iz0, iz1 do
					if columns[ix * 65536 + iz] and row[iz - iz0 + 1] == Enum.Material.Grass then
						if run == nil then
							run = { ix, iy, iz, 0 }
							table.insert(runs, run)
						end
						run[4] += 1
					else
						run = nil
					end
				end
			end
		end
		breathe()
	end
	return runs
end

-- Turns the recorded voxels back; the ones with another material by now stay as they are. Returns their number.
local function restoreGrass(which)
	local root = ServerStorage:FindFirstChild(GRASS_STORE)
	local folder = root and root:FindFirstChild(which)
	local count = 0
	for _, value in if folder then folder:GetChildren() else {} do
		for _, text in string.split(value.Value, ";") do
			local run = numbers(text)
			if #run == 4 then
				swapRun(run, BARE, Enum.Material.Grass)
				count += run[4]
			end
		end
	end
	if folder then
		folder:Destroy()
	end
	if root and #root:GetChildren() == 0 then
		root:Destroy()
	end
	return count
end

-- The record is complete before the first voxel changes, so clear() also repairs an interrupted build.
local function coverGrass(which, site)
	restoreGrass(which) -- a record without a town: its folder was deleted by hand
	local runs, texts, length, count = grassRuns(site), { {} }, 0, 0
	for _, run in runs do
		local text = table.concat(run, ",")
		if length + #text + 1 > STORE_TEXT then
			table.insert(texts, {})
			length = 0
		end
		table.insert(texts[#texts], text)
		length += #text + 1
		count += run[4]
	end
	if count == 0 then
		return 0
	end
	local root = ServerStorage:FindFirstChild(GRASS_STORE)
	if root == nil then
		root = Instance.new("Folder")
		root.Name = GRASS_STORE
	end
	local folder = Instance.new("Folder")
	folder.Name = which
	for index, list in texts do
		local value = Instance.new("StringValue")
		value.Name = tostring(index)
		value.Value = table.concat(list, ";")
		value.Parent = folder
	end
	folder.Parent = root
	root.Parent = ServerStorage
	for _, run in runs do
		swapRun(run, Enum.Material.Grass, BARE)
	end
	return count
end

-- ---------------------------------------------------------------------------------------------- public functions

local BUILDERS = { town = buildTown, fortress = buildFortress, wardens = buildWardens }

local function construct(which, site, container)
	local sink = newSink(container)
	sink.stats = {}
	function sink.mesh(source, frame, offset, scale)
		sink.meshes += 1
		if container then
			local part = source:Clone()
			part.Size = source.Size * scale
			part.CFrame = frame * CFrame.new(offset.Position * scale) * (offset - offset.Position)
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Parent = container
		end
	end
	BUILDERS[which](sink, site)
	return sink
end

local function selection(which)
	if which == nil then
		return ORDER, nil
	elseif BUILDERS[which] == nil then
		return nil, "unknown landmark " .. tostring(which) .. ' (use "town", "fortress" or "wardens")'
	end
	return { which }, nil
end

local function describe(site, sink)
	local problems = {}
	for text in sink.problems do
		table.insert(problems, text)
	end
	table.sort(problems)
	return {
		x = site.x,
		y = if site.distance then site[1] else site.y,
		z = site.z,
		yaw = site.yaw,
		distance = site.distance,
		pier = site.water ~= nil,
		parts = sink.parts,
		meshes = sink.meshes,
		lights = sink.lights,
		guards = sink.guards,
		chests = sink.chests,
		details = sink.stats,
		problems = problems,
	}
end

-- Sites and dry pass of the chosen landmarks: { which = { site, row } } or nil and a reason.
local function prepareSites(list, opts)
	if workspace:FindFirstChild("VierReiche") == nil then
		return nil, "workspace.VierReiche is missing: places could not be avoided"
	elseif not loadCollision(nil) then
		return nil, NO_COLLISION
	end
	local blocked = readObstacles()
	local out = {}
	for _, which in list do
		local site, reason = search(which, blocked, opts and opts[which])
		if site then
			site.blocked = blocked
			out[which] = { site = site, row = describe(site, construct(which, site, nil)) }
		else
			out[which] = { error = reason }
		end
	end
	return out, nil
end

function M.plan(opts)
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	local found, reason = prepareSites(ORDER, opts)
	if found == nil then
		return fail(reason)
	end
	local result = { ok = true, sites = {}, skipped = {} }
	for which, entry in found do
		if entry.site then
			result.sites[which] = entry.row
		else
			result.skipped[which] = entry.error
			result.ok, result.error = false, result.error or entry.error
		end
	end
	return result
end

function M.build(which, opts)
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	local list, unknown = selection(which)
	if list == nil then
		return fail(unknown)
	end
	local root = workspace:FindFirstChild(OUT)
	for _, name in list do
		if root and root:FindFirstChild(FOLDERS[name]) then
			return fail(FOLDERS[name] .. ' is there already: clear("' .. name .. '") first')
		end
	end
	local found, reason = prepareSites(list, opts)
	if found == nil then
		return fail(reason)
	end
	for _, name in list do
		local entry = found[name]
		if entry.site == nil then
			return fail(entry.error)
		elseif #entry.row.problems > 0 then
			return fail(table.concat(entry.row.problems, "; "))
		end
	end
	local containers = {}
	for _, name in list do
		local container = Instance.new("Folder")
		container.Name = FOLDERS[name]
		containers[name] = container
		local ok, message = pcall(construct, name, found[name].site, container)
		if not ok then
			for _, made in containers do
				made:Destroy()
			end
			return fail(tostring(message))
		end
	end
	if root == nil then
		root = Instance.new("Folder")
		root.Name = OUT
		root.Parent = workspace
	end
	local result = { ok = true, sites = {} }
	for _, name in list do
		local row = found[name].row
		row.plantsMoved = movePlants(name, footprint(name, found[name].site))
		containers[name].Parent = root
		row.grassCovered = if name == "town" then coverGrass(name, found[name].site) else 0
		result.sites[name] = row
	end
	return result
end

function M.clear(which)
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	local list, unknown = selection(which)
	if list == nil then
		return fail(unknown)
	end
	local root = workspace:FindFirstChild(OUT)
	local result = { ok = true, removed = 0, plantsReturned = 0, plantsLost = 0, grassRestored = 0 }
	for _, name in list do
		local folder = root and root:FindFirstChild(FOLDERS[name])
		if folder then
			folder:Destroy()
			result.removed += 1
		end
		local back, lost = returnPlants(name)
		result.plantsReturned += back
		result.plantsLost += lost
		result.grassRestored += restoreGrass(name)
	end
	if root and #root:GetChildren() == 0 then
		root:Destroy()
	end
	return result
end

return M
