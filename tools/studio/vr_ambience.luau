--[[
	Eldoria - ground plants, particles and small lights for the landmarks of the combined place "Vier Reiche" (Studio tool,
	NOT shipped, not mapped in any project file). Edit mode only. Run it LAST, after all landmarks are built.

	  local A = require(game.ServerStorage._VR_Tools.Ambience)
	  A.plan()      -> { ok, areas, plants, emitters, lights, maxInstances, skipped }   writes nothing, loads nothing
	  A.build()     -> the same, plus instances (counted), missing, dropped, sizeMB
	  A.clear()     -> { ok, removed }
	  A.size(opts?) -> { ok, total, ... } serialized MB of all VierReiche folders, this output and the terrain
	opts for plan and build: elfCity = the module table of vr_elfcity.luau (default: _VR_Tools.ElfCity);
	for size and build: terrainMB = number, used instead of serializing the terrain (tens of MB, slow).

	No prepare step: build() loads the approved uploads of assets/catalog/roblox-vegetation-asset-ids.md by itself
	(AssetService, else InsertService), so it needs the Studio login of the asset owner. Scripts in them are dropped.
	RESULT  { ok = true, ... } or { ok = false, error = text }. Deterministic (fixed seeds). The output is put together
	outside the workspace; a refused call leaves the place as it was.

	AREAS   elfcity (ElfCity.plan() and the built city), town, lake (shore and water near the town), fortress, wardens
	        (their built foundations), karsgrund and halls (the rooms as they are built). The positions are read from the
	        place where a plan depends on the ground: vr_dwarfcity.plan() finds another ditch depth once it is carved.
	        A landmark that is not there is reported in skipped.
	FREE    Roads, footpaths, city paths, doors (every part that hangs like a lintel over an opening), chests, guards,
	        starts, exits, stairs, bridges and everything built stay free. Indoors only places beside a wall, a pillar
	        or a rock are planted. Plants stand on what a ray downwards hits.
	OUTPUT  workspace.Ambiente_VierReiche, one Folder per area. The name does not begin with "VierReiche" on purpose:
	        the other tools take every such folder for a building and would refuse their own site. clear() removes this
	        folder and nothing else. Clear it BEFORE a landmark is rebuilt or cleared, or its plants hang in the air.
	        Everything is anchored, without collision, touch, query and shadow.
	All densities, rates and colours are placeholders until somebody has looked at them.
	Lune test: tests/studio-tools/ambience.test.luau
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")
local OUT = "Ambiente_VierReiche"
local MAX_INSTANCES = 8000 -- everything below workspace, the folders included
local PER_PLANT = 2 -- planned: one MeshPart and its SurfaceAppearance; build() counts the real ones
local HARD_STOP_MB = 98 -- above vr_landscape's 93: the built map already measures 96 MB, of that 77 MB terrain
local BYTES_PER_INSTANCE = 55 -- measured by vr_landscape for scattered plants
local CELL = 32

-- id = { asset id, width, depth, height (studs, assets/specs), flat = lies on the ground }
local PLANTS = {
	["fern-a"] = { 107779797942188, 5.98, 7.1, 1.63 },
	["fern-b"] = { 119889635506776, 8.2, 7.67, 3.28 },
	["fern-c"] = { 76306754004817, 5.63, 5.11, 0.75 },
	["moss-patch"] = { 112150641702501, 10.93, 10.29, 0.62, flat = true },
	["root-patch"] = { 118950044912968, 10.89, 12.32, 1.51, flat = true },
	["leaf-litter-a"] = { 98929012624070, 9.13, 8.81, 0.21, flat = true },
	["grass-tuft-b"] = { 113224116215848, 2.9, 2.86, 2.43 },
	["grass-tuft-c"] = { 116740158667918, 4.4, 4.98, 2.43 },
	["clover-patch"] = { 99391474881212, 7.43, 7.05, 1.05, flat = true },
	["buttercup"] = { 99381930550801, 7.52, 7.58, 1.81 },
	["wildmix-a"] = { 87078053123836, 11.7, 13.56, 2.73 },
	["wildmix-b"] = { 87426705489970, 11.67, 11.7, 2.73 },
	["sunflower"] = { 125439262122275, 3.2, 4.13, 6.42 },
	["berry-bush-b"] = { 134184671208510, 9.62, 9.58, 6.83 },
	["cattails"] = { 99007486667473, 6.38, 6.26, 7.73 },
	["mushroom-brown"] = { 110605200986653, 4.65, 4.33, 1.83 },
	["mushroom-cluster"] = { 109298413761237, 4.3, 5.64, 1.09 },
	["heather-b"] = { 99873563556869, 6.37, 7.32, 1.89 },
	["heather-c"] = { 73002161998366, 4.51, 4.53, 1.36 },
	["silver-grass-a"] = { 129921450131346, 3.11, 3.2, 2.26 },
	["silver-grass-b"] = { 99986834171522, 4.13, 4.73, 4.56 },
	["silver-roots"] = { 101235238109608, 10.89, 12.32, 1.51, flat = true },
	["petal-litter"] = { 89890818743236, 8.65, 8.27, 0.23, flat = true },
	["glow-moss"] = { 91445088397123, 10.93, 10.29, 0.62, flat = true },
	["moonbell"] = { 101662922082118, 5.98, 6.63, 2.19 },
	["spirit-lily"] = { 78390845058575, 3.26, 4.59, 4.38 },
	["spore-cap-a"] = { 80319463393810, 4.99, 5.1, 1.83 },
	["spore-cap-b"] = { 117552732168447, 4.96, 4.69, 1.83 },
	["starberry-bush-a"] = { 86380342453646, 9.24, 7.03, 5.72 },
	["moonstone-crystal"] = { 104167957668795, 6.33, 6.46, 4.4 },
	["giant-mushroom-a"] = { 130237300356157, 19.91, 12.25, 11.19 },
	["giant-mushroom-stone"] = { 96657741261565, 19.78, 12.6, 11.16 },
	["stone-cap"] = { 115648804205821, 4.98, 4.55, 1.83 },
	["lichen-patch"] = { 130012718860362, 10.93, 10.29, 0.62, flat = true },
	["ice-crystal-a"] = { 140702967027234, 7, 6.44, 4.09 },
	["ice-crystal-b"] = { 91655484122903, 6.79, 6.25, 4.35 },
	["ash-fern"] = { 139338249539331, 5.88, 5.91, 1.14 },
	["ash-grass-a"] = { 72294141915651, 3.1, 3.07, 2.21 },
	["ash-grass-b"] = { 97675286766724, 2.69, 2.86, 2.42 },
	["ash-grass-c"] = { 125666265527751, 5.34, 5.76, 2.49 },
	["ash-scrub-b"] = { 76115835060914, 11.49, 12.03, 7.95 },
	["bone-thorns"] = { 72980431270767, 8.2, 7.54, 7.91 },
	["charred-roots"] = { 109276936776361, 10.89, 12.32, 1.51, flat = true },
	["cinder-litter"] = { 94728821658590, 8.79, 7.83, 0.22, flat = true },
	["ember-bloom"] = { 114744223280698, 5.96, 5.34, 2.4 },
	["ember-crust"] = { 126246556518383, 10.93, 10.29, 0.62, flat = true },
	["ember-crystal"] = { 100280468536728, 6.6, 6.53, 4.74 },
	["ember-thorn-b"] = { 71222615539843, 10.99, 11.27, 5.19 },
	["fire-cap-b"] = { 102510366012570, 4.97, 4.54, 1.83 },
	["fire-poppy"] = { 124813623302720, 5.14, 6.04, 2.64 },
}

local BLUE, TEAL, EMBER = { 120, 190, 235 }, { 110, 225, 190 }, { 255, 130, 60 }

-- Groups of plants: weight, spread (radius), then { id, from, to, smallest scale, largest scale }. The first entries
-- stand in the middle. light = colour of the small light on the first plant, given to the first groups of an area.
local GROUPS = {
	elf = {
		{
			weight = 6,
			spread = 13,
			{ "moss-patch", 1, 1, 0.8, 1.4 },
			{ "fern-b", 1, 3, 0.8, 1.3 },
			{ "fern-a", 2, 3, 0.8, 1.4 },
			{ "fern-c", 0, 2, 0.8, 1.4 },
		},
		{
			weight = 4,
			spread = 9,
			light = TEAL,
			{ "spore-cap-a", 1, 2, 0.9, 1.5 },
			{ "glow-moss", 1, 1, 0.7, 1.1 },
			{ "spore-cap-b", 1, 3, 0.8, 1.3 },
			{ "mushroom-cluster", 0, 1, 0.8, 1.3 },
		},
		{
			weight = 4,
			spread = 12,
			{ "silver-grass-b", 2, 4, 0.7, 1.3 },
			{ "silver-grass-a", 3, 5, 0.7, 1.4 },
			{ "moonbell", 0, 2, 0.8, 1.3 },
		},
		{
			weight = 3,
			spread = 10,
			{ "spirit-lily", 2, 4, 0.8, 1.2 },
			{ "moonbell", 1, 2, 0.8, 1.3 },
			{ "petal-litter", 0, 1, 0.9, 1.4 },
		},
		{
			weight = 3,
			spread = 12,
			{ "silver-roots", 1, 1, 0.8, 1.3 },
			{ "leaf-litter-a", 1, 2, 0.9, 1.5 },
			{ "fern-a", 1, 2, 0.8, 1.2 },
		},
		{
			weight = 2,
			spread = 12,
			{ "starberry-bush-a", 1, 2, 0.8, 1.3 },
			{ "grass-tuft-c", 2, 3, 0.8, 1.4 },
			{ "petal-litter", 0, 1, 0.9, 1.4 },
		},
		{
			weight = 1,
			spread = 9,
			light = BLUE,
			{ "moonstone-crystal", 1, 2, 0.8, 1.4 },
			{ "glow-moss", 1, 1, 0.7, 1.2 },
		},
		{
			weight = 1,
			spread = 14,
			light = TEAL,
			{ "giant-mushroom-a", 1, 1, 0.8, 1.2 },
			{ "spore-cap-b", 2, 3, 0.9, 1.5 },
			{ "moss-patch", 1, 1, 0.8, 1.2 },
		},
	},
	meadow = {
		{
			weight = 6,
			spread = 12,
			{ "grass-tuft-c", 2, 4, 0.8, 1.4 },
			{ "grass-tuft-b", 3, 5, 0.7, 1.4 },
			{ "clover-patch", 0, 1, 0.8, 1.3 },
		},
		{
			weight = 3,
			spread = 13,
			{ "wildmix-a", 0, 1, 0.8, 1.2 },
			{ "wildmix-b", 1, 1, 0.8, 1.2 },
			{ "buttercup", 1, 2, 0.8, 1.3 },
			{ "grass-tuft-b", 1, 3, 0.8, 1.3 },
		},
		{
			weight = 2,
			spread = 12,
			{ "berry-bush-b", 1, 2, 0.8, 1.2 },
			{ "fern-b", 1, 2, 0.8, 1.2 },
			{ "grass-tuft-c", 1, 3, 0.8, 1.3 },
		},
		{ weight = 1, spread = 7, { "sunflower", 3, 5, 0.8, 1.2 }, { "clover-patch", 1, 1, 0.8, 1.2 } },
		{
			weight = 2,
			spread = 9,
			{ "moss-patch", 1, 1, 0.7, 1.2 },
			{ "mushroom-brown", 1, 3, 0.8, 1.4 },
			{ "fern-a", 1, 2, 0.8, 1.2 },
		},
	},
	shore = {
		{ weight = 5, spread = 9, { "cattails", 3, 5, 0.8, 1.3 }, { "grass-tuft-b", 1, 2, 0.8, 1.4 } },
		{
			weight = 2,
			spread = 10,
			{ "buttercup", 1, 2, 0.8, 1.2 },
			{ "grass-tuft-c", 2, 3, 0.8, 1.4 },
			{ "cattails", 0, 2, 0.8, 1.1 },
		},
	},
	ash = {
		{
			weight = 6,
			spread = 12,
			{ "ash-grass-c", 2, 3, 0.8, 1.4 },
			{ "ash-grass-a", 1, 3, 0.7, 1.4 },
			{ "ash-grass-b", 1, 3, 0.7, 1.4 },
			{ "cinder-litter", 0, 1, 0.9, 1.5 },
		},
		{
			weight = 3,
			spread = 12,
			{ "charred-roots", 1, 1, 0.8, 1.4 },
			{ "ash-fern", 1, 3, 0.8, 1.3 },
			{ "fire-cap-b", 0, 2, 0.8, 1.4 },
		},
		{
			weight = 2,
			spread = 10,
			light = EMBER,
			{ "ember-crystal", 1, 1, 0.8, 1.4 },
			{ "ember-crust", 1, 1, 0.8, 1.4 },
			{ "ember-bloom", 1, 3, 0.8, 1.3 },
		},
		{
			weight = 2,
			spread = 13,
			{ "ember-thorn-b", 1, 1, 0.8, 1.2 },
			{ "ash-scrub-b", 0, 1, 0.8, 1.1 },
			{ "bone-thorns", 0, 1, 0.8, 1.3 },
			{ "fire-poppy", 1, 2, 0.8, 1.3 },
		},
	},
	rocky = {
		{
			weight = 5,
			spread = 12,
			{ "moss-patch", 1, 2, 0.8, 1.4 },
			{ "fern-b", 1, 2, 0.8, 1.3 },
			{ "fern-c", 1, 3, 0.8, 1.3 },
		},
		{
			weight = 3,
			spread = 12,
			{ "heather-b", 1, 2, 0.8, 1.3 },
			{ "heather-c", 1, 3, 0.8, 1.3 },
			{ "lichen-patch", 0, 1, 0.7, 1.3 },
		},
		{ weight = 3, spread = 11, { "grass-tuft-c", 2, 3, 0.8, 1.4 }, { "grass-tuft-b", 2, 4, 0.7, 1.4 } },
		{ weight = 2, spread = 11, { "root-patch", 1, 1, 0.8, 1.3 }, { "mushroom-brown", 1, 3, 0.8, 1.4 } },
	},
	cave = {
		{
			weight = 6,
			spread = 8,
			light = TEAL,
			{ "stone-cap", 1, 2, 0.8, 1.5 },
			{ "glow-moss", 0, 1, 0.5, 0.8 },
			{ "spore-cap-a", 1, 2, 0.7, 1.2 },
		},
		{
			weight = 4,
			spread = 9,
			{ "lichen-patch", 1, 1, 0.5, 0.9 },
			{ "moss-patch", 0, 1, 0.5, 0.9 },
			{ "mushroom-cluster", 1, 2, 0.8, 1.4 },
		},
		{
			weight = 3,
			spread = 8,
			light = BLUE,
			{ "ice-crystal-a", 1, 1, 0.7, 1.3 },
			{ "ice-crystal-b", 0, 1, 0.6, 1.1 },
			{ "lichen-patch", 0, 1, 0.5, 0.8 },
		},
		{
			weight = 1,
			spread = 10,
			light = TEAL,
			{ "giant-mushroom-stone", 1, 1, 0.7, 1 },
			{ "stone-cap", 1, 2, 0.8, 1.3 },
		},
	},
	hall = {
		{ weight = 4, spread = 6, { "moss-patch", 1, 1, 0.4, 0.7 }, { "mushroom-cluster", 1, 2, 0.7, 1.1 } },
		{
			weight = 3,
			spread = 6,
			light = TEAL,
			{ "stone-cap", 1, 2, 0.7, 1.1 },
			{ "glow-moss", 0, 1, 0.4, 0.6 },
		},
		{
			weight = 2,
			spread = 6,
			light = BLUE,
			{ "ice-crystal-b", 1, 1, 0.5, 0.8 },
			{ "lichen-patch", 0, 1, 0.4, 0.6 },
		},
	},
}

-- Plants per area; together with the particles and lights they stay below MAX_INSTANCES at PER_PLANT.
local AREAS = {
	{ name = "elfcity", seed = 101, plants = 1650, gap = 15, lights = 24, groups = "elf" },
	{ name = "town", seed = 202, plants = 620, gap = 15, lights = 0, groups = "meadow" },
	{ name = "lake", seed = 303, plants = 190, gap = 12, lights = 0, groups = "shore" },
	{ name = "fortress", seed = 404, plants = 450, gap = 16, lights = 6, groups = "ash" },
	{ name = "wardens", seed = 505, plants = 280, gap = 15, lights = 0, groups = "rocky" },
	{ name = "karsgrund", seed = 606, plants = 380, gap = 14, lights = 30, groups = "cave" },
	{ name = "halls", seed = 707, plants = 110, gap = 12, lights = 8, groups = "hall" },
}

-- Rooms with their inner height; the largest dark slab of a room is its ceiling. The numbers are those of ROOMS in
-- vr_strongholds and of roomsOf() in vr_dwarfcity. Rooms that are only a way (stairs, ramps, corridors) are left out.
local HALLS = { Torhalle = 50, GrosseHalle = 80, Thronsaal = 50, Gruft = 24, Archiv = 24, Seitengang = 14 }
local DEEP = {
	Saeulenstadt = 72,
	Schmiedetiefe = 56,
	Kluft = 152,
	AlteMinen = 30,
	Archiv = 36,
	Schatzgewoelbe = 50,
	TieferSee = 50,
}

-- Pieces of ROADS in vr_landscape near the town, the fortress and the wardens, "width:x,z,x,z,...".
local ROADS = {
	"28:-375,-3375,0,-2625",
	"28:-625,-3875,-375,-3375",
	"28:-1090,-3080,-1034,-3113,-994,-3139,-963,-3164,-922,-3203,-878,-3237,-825,-3272,-740,-3317,-660,-3353,-614,-3368,-583,-3374,-375,-3375",
	"28:6125,4250,6204,4171,6247,4114,6296,4032,6375,3875",
	"28:6375,3875,6454,3718",
	"28:5500,5500,6125,4250",
	"14:6173,4346,6125,4250",
	"14:5732,3554,6375,3875",
}

local SPARKLE, SMOKE =
	"rbxasset://textures/particles/sparkles_main.dds", "rbxasset://textures/particles/smoke_main.dds"
-- rate is per second and emitter; size and transparency are { time, value } lists.
local EFFECTS = {
	fireflies = {
		texture = SPARKLE,
		colour = { 214, 255, 150 },
		glow = 1,
		rate = 3,
		life = { 5, 8 },
		speed = { 0.4, 1.2 },
		spread = 180,
		size = { { 0, 0 }, { 0.2, 0.3 }, { 0.5, 0.12 }, { 0.75, 0.32 }, { 1, 0 } },
		fade = { { 0, 1 }, { 0.2, 0.1 }, { 0.5, 0.7 }, { 0.75, 0.1 }, { 1, 1 } },
	},
	leaves = { -- small flat specks; there is no leaf sprite among the built-in textures
		texture = SMOKE,
		colour = { 222, 184, 92 },
		glow = 0.1,
		rate = 2,
		life = { 12, 16 },
		speed = { 2.5, 4 },
		spread = 25,
		down = true,
		spin = 90,
		squash = -1.2,
		size = { { 0, 0.5 }, { 1, 0.5 } },
		fade = { { 0, 1 }, { 0.08, 0 }, { 0.9, 0 }, { 1, 1 } },
	},
	mist = {
		texture = SMOKE,
		colour = { 206, 218, 226 },
		glow = 0,
		rate = 0.6,
		life = { 14, 20 },
		speed = { 0.4, 1 },
		spread = 180,
		spin = 4,
		size = { { 0, 18 }, { 1, 34 } },
		fade = { { 0, 1 }, { 0.3, 0.9 }, { 0.7, 0.9 }, { 1, 1 } },
	},
	embers = {
		texture = SPARKLE,
		colour = { 255, 138, 52 },
		glow = 1,
		rate = 4,
		life = { 3, 5 },
		speed = { 3, 6 },
		spread = 22,
		size = { { 0, 0.3 }, { 1, 0.05 } },
		fade = { { 0, 0 }, { 0.7, 0.2 }, { 1, 1 } },
	},
	smoke = {
		texture = SMOKE,
		colour = { 66, 62, 62 },
		glow = 0,
		rate = 1.2,
		life = { 7, 10 },
		speed = { 3, 5 },
		spread = 10,
		spin = 12,
		size = { { 0, 3 }, { 1, 12 } },
		fade = { { 0, 1 }, { 0.15, 0.65 }, { 1, 1 } },
	},
	dust = {
		texture = SPARKLE,
		colour = { 236, 214, 176 },
		glow = 0.3,
		rate = 5,
		life = { 8, 12 },
		speed = { 0.2, 0.6 },
		spread = 180,
		size = { { 0, 0.09 }, { 1, 0.09 } },
		fade = { { 0, 1 }, { 0.3, 0.45 }, { 0.7, 0.45 }, { 1, 1 } },
	},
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
	function rng.int(a, b)
		return math.min(a + math.floor(rng.float() * (b - a + 1)), b)
	end
	for _ = 1, 4 do
		rng.float()
	end
	return rng
end

local function halfOf(part)
	local cf, size = part.CFrame, part.Size
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	return Vector3.new(
		(math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(l.X) * size.Z) / 2,
		(math.abs(r.Y) * size.X + math.abs(u.Y) * size.Y + math.abs(l.Y) * size.Z) / 2,
		(math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(l.Z) * size.Z) / 2
	)
end

local function segmentDistance(line, x, z)
	local ax, az, bx, bz = line[1], line[2], line[3], line[4]
	local dx, dz = bx - ax, bz - az
	local len2 = dx * dx + dz * dz
	local t = if len2 > 0 then math.clamp(((x - ax) * dx + (z - az) * dz) / len2, 0, 1) else 0
	return math.sqrt((x - ax - dx * t) ^ 2 + (z - az - dz * t) ^ 2)
end

-- Adds the pieces of a polyline { x, z, x, z, ... } that come near an area: { ax, az, bx, bz, half width }.
local function addLine(lines, points, half)
	for i = 1, #points - 3, 2 do
		table.insert(lines, { points[i], points[i + 1], points[i + 2], points[i + 3], half })
	end
end

local function parseNumbers(text)
	local out = {}
	for number in string.gmatch(text, "-?[%d%.]+") do
		table.insert(out, tonumber(number))
	end
	return out
end

local terrainRays = {}
-- First terrain below the sky; with water = true the surface of the water counts as well.
local function terrainHit(x, z, water)
	local params = terrainRays[water]
	if params == nil then
		params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { workspace.Terrain }
		params.IgnoreWater = not water
		terrainRays[water] = params
	end
	return workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), params)
end

local function isWater(hit)
	return hit ~= nil and hit.Material == Enum.Material.Water
end

-- ---------------------------------------------------------------------------------------------- what stands there

-- Parts of the landmarks near the areas in a grid, and the points and openings that stay free.
local function readWorld(zones)
	local cells, keep = {}, {}
	local world = { parts = 0 }
	local function addKeep(x, y, z, r)
		table.insert(keep, { x = x, y = y, z = z, r = r })
	end
	local function read(part)
		local cf, half = part.CFrame, halfOf(part)
		local at = cf.Position
		local reach = math.sqrt(half.X ^ 2 + half.Z ^ 2)
		local near = false
		for _, zone in zones do
			near = near or (at.X - zone.x) ^ 2 + (at.Z - zone.z) ^ 2 < (zone.r + reach) ^ 2
		end
		if not near then
			return
		end
		local name = part.Name
		if name == "SpawnPoint" then
			return addKeep(at.X, at.Y - 1, at.Z, 4)
		end
		local radius = part:GetAttribute("Radius")
		for _, tag in part:GetTags() do
			if tag == "LootContainer" then
				return addKeep(at.X, at.Y - 1, at.Z, 6)
			elseif tag == "SpawnZone" or tag == "RunStart" or tag == "ExtractionPoint" then
				return addKeep(
					at.X,
					at.Y - 1,
					at.Z,
					math.max(if type(radius) == "number" then radius else 0, 40)
				)
			elseif tag == "EnemyCamp" then
				return nil -- its guards stand at the SpawnPoints
			end
		end
		local entry = {
			inverse = cf:Inverse(),
			half = part.Size / 2,
			-- The axes that point sideways are widened by the radius of a plant, the upright ones are not.
			wide = {
				math.abs(cf.RightVector.Y) < 0.5,
				math.abs(cf.UpVector.Y) < 0.5,
				math.abs(cf.LookVector.Y) < 0.5,
			},
			low = at.Y - half.Y,
			high = at.Y + half.Y,
			solid = part.CanCollide,
		}
		world.parts += 1
		for ix = math.floor((at.X - half.X) / CELL), math.floor((at.X + half.X) / CELL) do
			for iz = math.floor((at.Z - half.Z) / CELL), math.floor((at.Z + half.Z) / CELL) do
				local key = ix * 65536 + iz
				cells[key] = cells[key] or {}
				table.insert(cells[key], entry)
			end
		end
		-- A lintel: a thin upright part as wide as a door. Its height above the floor is tested in opening().
		local size = part.Size
		if entry.solid and math.abs(cf.UpVector.Y) > 0.99 then
			local thin, long = math.min(size.X, size.Z), math.max(size.X, size.Z)
			if thin <= 5 and long >= 7.5 and long <= 24 then
				table.insert(keep, { x = at.X, z = at.Z, r = long / 2 + 5, under = entry.low })
			end
		end
	end
	for _, root in workspace:GetChildren() do
		local name = root.Name
		if
			string.sub(name, 1, 10) == "VierReiche"
			and name ~= "VierReiche_Natur"
			and name ~= "VierReiche_Kulisse"
		then
			for _, inst in root:GetDescendants() do
				if inst:IsA("BasePart") then
					read(inst)
				end
				breathe()
			end
		end
	end
	local keepCells = {}
	for _, point in keep do
		local reach = point.r + 14 -- and the radius of the largest plant
		for ix = math.floor((point.x - reach) / 64), math.floor((point.x + reach) / 64) do
			for iz = math.floor((point.z - reach) / 64), math.floor((point.z + reach) / 64) do
				local key = ix * 65536 + iz
				keepCells[key] = keepCells[key] or {}
				table.insert(keepCells[key], point)
			end
		end
	end

	-- Does the upright line (x, z) from y0 to y1, r studs thick, meet a part? solidOnly leaves out what has no collision.
	function world.hit(x, z, y0, y1, r, solidOnly)
		local seen = {}
		for ix = math.floor((x - r) / CELL), math.floor((x + r) / CELL) do
			for iz = math.floor((z - r) / CELL), math.floor((z + r) / CELL) do
				for _, entry in cells[ix * 65536 + iz] or {} do
					if
						not seen[entry]
						and entry.low < y1
						and entry.high > y0
						and (entry.solid or not solidOnly)
					then
						seen[entry] = true
						local a = entry.inverse * Vector3.new(x, y0, z)
						local b = entry.inverse * Vector3.new(x, y1, z)
						local from, to = 0, 1
						for axis, pair in
							{
								{ a.X, b.X, entry.half.X },
								{ a.Y, b.Y, entry.half.Y },
								{ a.Z, b.Z, entry.half.Z },
							}
						do
							local reach = pair[3] + (if entry.wide[axis] then r else 0)
							local way = pair[2] - pair[1]
							if math.abs(way) < 1e-6 then
								if math.abs(pair[1]) >= reach then
									to = -1
								end
							else
								local t0, t1 = (-reach - pair[1]) / way, (reach - pair[1]) / way
								from, to = math.max(from, math.min(t0, t1)), math.min(to, math.max(t0, t1))
							end
						end
						if from < to then
							return entry
						end
					end
				end
			end
		end
		return nil
	end
	-- Chests, guards, starts, exits and doors, each with its own radius.
	function world.kept(x, y, z, r)
		for _, point in keepCells[math.floor(x / 64) * 65536 + math.floor(z / 64)] or {} do
			local near = (x - point.x) ^ 2 + (z - point.z) ^ 2 < (point.r + r) ^ 2
			if near then
				if point.under then
					near = point.under > y + 7 and point.under < y + 31
				else
					near = math.abs(point.y - y) < 12
				end
			end
			if near then
				return true
			end
		end
		return false
	end
	return world
end

-- Trunks and rocks of the landscape generator. Only its collision counts, the crowns may hang over a plant.
local natureRays
local function inNature(x, y, z, r)
	local nature = workspace:FindFirstChild("VierReiche_Natur")
	if nature == nil then
		return false
	end
	if natureRays == nil then
		natureRays = OverlapParams.new()
		natureRays.FilterType = Enum.RaycastFilterType.Include
	end
	natureRays.FilterDescendantsInstances = { nature }
	for _, part in workspace:GetPartBoundsInRadius(Vector3.new(x, y + 1, z), r, natureRays) do
		if part.CanCollide then
			return true
		end
	end
	return false
end

-- Largest part of a folder, seen from above; with material only the ones made of it, the highest of equals.
local function slabOf(folder, material)
	local best, bestArea = nil, 0
	for _, part in if folder then folder:GetChildren() else {} do
		if
			part:IsA("BasePart")
			and part.ClassName == "Part"
			and (material == nil or part.Material == material)
		then
			local area = part.Size.X * part.Size.Z
			local higher = best ~= nil and part.CFrame.Position.Y > best.CFrame.Position.Y
			if area > bestArea * 1.02 or (area > bestArea * 0.98 and higher) then
				best, bestArea = part, area
			end
		end
	end
	return best
end

-- ---------------------------------------------------------------------------------------------- areas

local BANNED = {
	elfcity = { "Water", "CrackedLava", "Cobblestone" },
	town = { "Water", "CrackedLava", "Cobblestone", "Ground", "Mud" },
	lake = { "CrackedLava", "Cobblestone" },
	fortress = { "Water", "CrackedLava", "Cobblestone", "Sandstone" },
	wardens = { "Water", "CrackedLava", "Cobblestone" },
}

-- Every area: zones (where parts are read), ground(x, z, room) -> hit or nil, free(x, z, r) -> boolean,
-- pick(rng) -> x, z, room, and effects { kind, CFrame, size }. Returns nil and a reason when the landmark is missing.
local function outdoor(area)
	local banned = {}
	for _, name in BANNED[area.name] do
		banned[name] = true
	end
	function area.ground(x, z)
		local hit = terrainHit(x, z, true)
		if hit == nil or banned[hit.Material.Name] or hit.Normal.Y < 0.8 then
			return nil
		end
		return hit
	end
	area.effects = {}
	function area.effect(kind, x, y, z, sx, sy, sz)
		table.insert(area.effects, { kind = kind, at = CFrame.new(x, y, z), size = Vector3.new(sx, sy, sz) })
	end
	return area
end

-- A point beside a rectangle (frame of a foundation, half sizes) at a distance from 4 to `ring`, nearer ones more often.
local function besideRect(rng, frame, hx, hz, ring)
	while true do
		local x, z = rng.range(-hx - ring, hx + ring), rng.range(-hz - ring, hz + ring)
		local out = math.sqrt(math.max(math.abs(x) - hx, 0) ^ 2 + math.max(math.abs(z) - hz, 0) ^ 2)
		if out > 4 and rng.float() > out / ring * 0.8 and out < ring then
			local p = frame * Vector3.new(x, 0, z)
			return p.X, p.Z
		end
	end
end

local BUILD = {}

function BUILD.elfcity(area, opts)
	if workspace:FindFirstChild("VierReiche_Elfenstadt") == nil then
		return nil, "workspace.VierReiche_Elfenstadt is missing"
	end
	local module = opts.elfCity
	if module == nil then
		local tools = ServerStorage:FindFirstChild("_VR_Tools")
		local source = tools and tools:FindFirstChild("ElfCity")
		if source == nil then
			return nil, "pass opts.elfCity or mount vr_elfcity.luau as ServerStorage._VR_Tools.ElfCity"
		end
		module = (require :: any)(source)
	end
	local city = module.plan()
	if not city.ok then
		return nil, "ElfCity.plan(): " .. tostring(city.error)
	end
	outdoor(area)
	local centre = city.centre
	area.zones = { { x = centre.x, z = centre.z, r = city.radius + 20 } }
	area.lines = {}
	for _, path in city.paths do
		local points = {}
		for _, point in path.points do
			table.insert(points, point[1])
			table.insert(points, point[2])
		end
		addLine(area.lines, points, if path.id == "Weg_Allee" then 9 else 6.5)
	end
	-- The ground stair and the root door of a tree: free to walk up to.
	local stairs, doors = {}, {}
	for _, tree in city.trees do
		for _, stair in tree.stairs do
			if stair.from == 0 then
				table.insert(stairs, tree)
			end
		end
		if tree.kind == "great" or tree.kind == "inner" then
			local a = math.rad(tree.yaw)
			local dx, dz = math.cos(a), math.sin(a)
			local from, to = tree.R - 4, tree.inner + 22
			table.insert(
				doors,
				{ tree.x + dx * from, tree.z + dz * from, tree.x + dx * to, tree.z + dz * to, 7 }
			)
		end
	end
	function area.free(x, z, r)
		for _, tree in stairs do
			if (x - tree.x) ^ 2 + (z - tree.z) ^ 2 < (tree.inner + 5 + r) ^ 2 then
				return false
			end
		end
		for _, line in doors do
			if segmentDistance(line, x, z) < line[5] + r then
				return false
			end
		end
		return true
	end
	-- Mostly in the shade of the decks, the rest anywhere in the city.
	function area.pick(rng)
		local angle = rng.range(0, 2 * math.pi)
		if rng.float() < 0.75 then
			local tree = city.trees[rng.int(1, #city.trees)]
			local reach = rng.range(tree.R + 4, tree.outer + 28)
			return tree.x + math.cos(angle) * reach, tree.z + math.sin(angle) * reach
		end
		local reach = math.sqrt(rng.float()) * city.radius
		return centre.x + math.cos(angle) * reach, centre.z + math.sin(angle) * reach
	end
	for index, tree in city.trees do
		local a = math.rad(tree.yaw + 160)
		local reach = tree.inner + 14
		local x, z = tree.x + math.cos(a) * reach, tree.z + math.sin(a) * reach
		local hit = terrainHit(x, z, false)
		local y = if hit then hit.Position.Y else centre.y
		if tree.kind ~= "outer" or index % 2 == 0 then
			area.effect("fireflies", x, y + 7, z, 56, 10, 56)
		end
		if tree.kind == "inner" or (tree.kind == "middle" and index % 2 == 0) then
			area.effect("leaves", tree.x, y + 62, tree.z, 2 * tree.outer + 30, 2, 2 * tree.outer + 30)
		end
	end
	return area
end

local function kingdom(name)
	local root = workspace:FindFirstChild("VierReiche_Reiche")
	return root and root:FindFirstChild(name)
end

-- The way through both gates and over the pier stays free, as in footprint() of vr_realmplace.
local function besideTownWay(slab)
	local inverse, y, half = slab.CFrame:Inverse(), slab.CFrame.Position.Y, slab.Size.Z / 2
	return function(x, z, r)
		local p = inverse * Vector3.new(x, y, z)
		return math.abs(p.X) > 20 + r or math.abs(p.Z) > half + 80
	end
end

function BUILD.town(area)
	local town = kingdom("Marktstadt")
	local slab = slabOf(town and town:FindFirstChild("Fundament"))
	if slab == nil then
		return nil, "workspace.VierReiche_Reiche.Marktstadt is missing"
	end
	outdoor(area)
	local frame, hx, hz = slab.CFrame, slab.Size.X / 2, slab.Size.Z / 2
	local at, ring = frame.Position, 130
	area.zones = { { x = at.X, z = at.Z, r = hx + ring + 60 } }
	area.free = besideTownWay(slab)
	function area.pick(rng)
		return besideRect(rng, frame, hx, hz, ring)
	end
	return area
end

function BUILD.lake(area)
	local town = kingdom("Marktstadt")
	local slab = slabOf(town and town:FindFirstChild("Fundament"))
	if slab == nil then
		return nil, "workspace.VierReiche_Reiche.Marktstadt is missing: the lake is looked for around it"
	end
	outdoor(area)
	local at, reach = slab.CFrame.Position, 420
	area.zones = { { x = at.X, z = at.Z, r = reach + 20 } }
	-- Where rays from the town leave the land: points { x, z } of the shore, exact to half a stud.
	local shore, water = {}, {}
	for index = 0, 359 do
		local a = math.rad(index)
		local dx, dz, before = math.cos(a), math.sin(a), nil
		for far = 0, reach, 10 do
			local wet = isWater(terrainHit(at.X + dx * far, at.Z + dz * far, true))
			if before ~= nil and wet ~= before then
				local low, high = far - 10, far
				for _ = 1, 5 do
					local mid = (low + high) / 2
					if isWater(terrainHit(at.X + dx * mid, at.Z + dz * mid, true)) == before then
						low = mid
					else
						high = mid
					end
				end
				table.insert(shore, { at.X + dx * low, at.Z + dz * low })
			end
			before = wet
		end
		breathe()
	end
	if #shore == 0 then
		return nil, "no water within 420 studs of the town"
	end
	-- On land the surface, in shallow water the bed.
	function area.ground(x, z)
		local top = terrainHit(x, z, true)
		if not isWater(top) then
			return if top
					and top.Material ~= Enum.Material.CrackedLava
					and top.Normal.Y > 0.7
				then top
				else nil
		end
		local bed = terrainHit(x, z, false)
		return if bed and top.Position.Y - bed.Position.Y < 2 then bed else nil
	end
	area.free = besideTownWay(slab)
	function area.pick(rng)
		local spot = shore[rng.int(1, #shore)]
		return spot[1] + rng.range(-3, 3), spot[2] + rng.range(-3, 3)
	end
	for gx = -4, 4 do
		for gz = -4, 4 do
			local x, z = at.X + gx * 100, at.Z + gz * 100
			local hit = terrainHit(x, z, true)
			if isWater(hit) and #water < 14 then
				table.insert(water, hit)
				area.effect("mist", x, hit.Position.Y + 3, z, 90, 2, 90)
			end
		end
		breathe()
	end
	return area
end

function BUILD.fortress(area)
	local fort = kingdom("Kriegsfestung")
	local slab = slabOf(fort and fort:FindFirstChild("Fundament"))
	if slab == nil then
		return nil, "workspace.VierReiche_Reiche.Kriegsfestung is missing"
	end
	outdoor(area)
	local frame, hx, hz = slab.CFrame, slab.Size.X / 2, slab.Size.Z / 2
	local at, inverse, ring = frame.Position, frame:Inverse(), 120
	area.zones = { { x = at.X, z = at.Z, r = hx + ring + 60 } }
	-- The ramp and the way to the gate: 24 studs left of the middle, on the +Z side.
	function area.free(x, z, r)
		local p = inverse * Vector3.new(x, at.Y, z)
		return p.Z < 0 or math.abs(p.X + 24) > 30 + r
	end
	function area.pick(rng)
		return besideRect(rng, frame, hx, hz, ring)
	end
	-- Fires of the courtyard, and smouldering ground outside.
	local court = fort:FindFirstChild("Hof")
	for _, part in if court then court:GetChildren() else {} do
		if part:IsA("BasePart") and part.Material == Enum.Material.Neon then
			local p = part.CFrame.Position
			area.effect("embers", p.X, p.Y + 1, p.Z, 3, 1, 3)
			area.effect("smoke", p.X, p.Y + 2, p.Z, 2, 1, 2)
		end
	end
	local rng, made = newRng(area.seed + 9), 0
	for _ = 1, 60 do
		local x, z = besideRect(rng, frame, hx, hz, ring)
		local hit = area.ground(x, z)
		if hit and area.free(x, z, 10) and made < 6 then
			made += 1
			area.effect("embers", x, hit.Position.Y + 0.6, z, 14, 0.5, 14)
			area.effect("smoke", x, hit.Position.Y + 1, z, 8, 0.5, 8)
		end
	end
	return area
end

function BUILD.wardens(area)
	local folder = kingdom("Waechter")
	local boxes = folder and folder:FindFirstChild("Kollision")
	local plinths = {}
	for _, name in { "Speerwaechter", "Schildwaechter" } do
		local best = nil
		for _, part in if boxes then boxes:GetChildren() else {} do
			if
				part.Name == name and (best == nil or part.Size.X * part.Size.Z > best.Size.X * best.Size.Z)
			then
				best = part
			end
		end
		if best then
			table.insert(plinths, best)
		end
	end
	if #plinths == 0 then
		return nil, "workspace.VierReiche_Reiche.Waechter is missing"
	end
	outdoor(area)
	area.zones = {}
	for _, part in plinths do
		table.insert(area.zones, { x = part.CFrame.Position.X, z = part.CFrame.Position.Z, r = 180 })
	end
	function area.free()
		return true
	end
	function area.pick(rng)
		local part = plinths[rng.int(1, #plinths)]
		return besideRect(rng, part.CFrame, part.Size.X / 2, part.Size.Z / 2, 85)
	end
	return area
end

-- Rooms below a ceiling slab. The slab gives the frame and the size, the known height the floor.
local function indoor(area, root, heights, dustHeight)
	local rooms, total = {}, 0
	area.zones, area.effects, area.lines = {}, {}, {}
	for name, height in heights do
		local slab = slabOf(root:FindFirstChild(name), Enum.Material.Basalt)
		if slab then
			local size = slab.Size
			table.insert(rooms, {
				name = name,
				frame = slab.CFrame - Vector3.new(0, size.Y / 2 + height, 0),
				hx = size.X / 2 - 4,
				hz = size.Z / 2 - 4,
				height = height,
			})
			total += size.X * size.Z
		end
	end
	if #rooms == 0 then
		return nil, "no rooms with a ceiling below workspace." .. root.Name
	end
	table.sort(rooms, function(a, b)
		return a.name < b.name
	end)
	for _, room in rooms do
		local at = room.frame.Position
		table.insert(area.zones, { x = at.X, z = at.Z, r = math.sqrt(room.hx ^ 2 + room.hz ^ 2) + 12 })
		-- Dust in boxes of at most 120 studs, at the height of the player.
		local nx, nz = math.ceil(room.hx / 60), math.ceil(room.hz / 60)
		local sx, sz = 2 * room.hx / nx, 2 * room.hz / nz
		local tall = math.min(room.height - 4, dustHeight)
		for ix = 1, nx do
			for iz = 1, nz do
				table.insert(area.effects, {
					kind = "dust",
					at = room.frame
						* CFrame.new((ix - 0.5) * sx - room.hx, 2 + tall / 2, (iz - 0.5) * sz - room.hz),
					size = Vector3.new(sx, tall, sz),
				})
			end
		end
	end
	function area.ground(x, z, room)
		local floor = room.frame.Position.Y
		local hit = workspace:Raycast(Vector3.new(x, floor + 3, z), Vector3.new(0, -4, 0))
		return if hit and math.abs(hit.Position.Y - floor) < 0.4 then hit else nil
	end
	function area.free()
		return true
	end
	function area.pick(rng)
		local share = rng.float() * total
		local room = rooms[#rooms]
		for _, entry in rooms do
			share -= (2 * entry.hx + 8) * (2 * entry.hz + 8)
			if share <= 0 then
				room = entry
				break
			end
		end
		local p = room.frame * Vector3.new(rng.range(-room.hx, room.hx), 0, rng.range(-room.hz, room.hz))
		return p.X, p.Z, room
	end
	area.indoor = true
	return area
end

function BUILD.karsgrund(area)
	local root = workspace:FindFirstChild("VierReiche_Karsgrund")
	if root == nil then
		return nil, "workspace.VierReiche_Karsgrund is missing"
	end
	return indoor(area, root, DEEP, 26)
end

function BUILD.halls(area)
	local root = workspace:FindFirstChild("VierReiche_Festung")
	if root == nil then
		return nil, "workspace.VierReiche_Festung is missing"
	end
	return indoor(area, root, HALLS, 30)
end

-- ---------------------------------------------------------------------------------------------- placing

local function mayStand(area, world, x, z, r, tall, room)
	local hit = area.ground(x, z, room)
	if hit == nil then
		return nil
	end
	local y = hit.Position.Y
	if not area.free(x, z, r) or world.kept(x, y, z, r) then
		return nil
	end
	for _, line in area.lines do
		if segmentDistance(line, x, z) < line[5] + r then
			return nil
		end
	end
	if world.hit(x, z, y + 0.4, y + math.max(tall, 1), r, false) then
		return nil
	end
	if area.indoor then
		-- Nothing between the plant and the ceiling (houses, bridges, ramps), and something high to lean on.
		local ceiling = room.frame.Position.Y + room.height
		if
			world.hit(x, z, y + 1, ceiling - 6, 0, true)
			or world.hit(x, z, y + 6, y + 6.5, r + 5, true) == nil
		then
			return nil
		end
	elseif inNature(x, y, z, r) then
		return nil
	end
	return hit
end

-- Plants of one area in the order of their groups; the groups come in random order, so a shorter list stays even.
local function plantArea(area, world)
	local rng, groups, weights = newRng(area.seed), GROUPS[area.groups], 0
	for _, group in groups do
		weights += group.weight
	end
	local items, near, centres, lights = {}, {}, {}, 0
	local function around(list, x, z, size, visit)
		local cx, cz = math.floor(x / size), math.floor(z / size)
		for ix = cx - 1, cx + 1 do
			for iz = cz - 1, cz + 1 do
				for _, other in list[ix * 65536 + iz] or {} do
					if visit(other) then
						return true
					end
				end
			end
		end
		return false
	end
	local function remember(list, size, entry)
		local key = math.floor(entry.x / size) * 65536 + math.floor(entry.z / size)
		list[key] = list[key] or {}
		table.insert(list[key], entry)
	end
	for _ = 1, area.plants * 25 do
		if #items >= area.plants then
			break
		end
		breathe()
		local cx, cz, room = area.pick(rng)
		local share, group = rng.float() * weights, groups[#groups]
		for _, entry in groups do
			share -= entry.weight
			if share <= 0 then
				group = entry
				break
			end
		end
		local taken = around(centres, cx, cz, area.gap, function(other)
			return other.room == room and (other.x - cx) ^ 2 + (other.z - cz) ^ 2 < area.gap ^ 2
		end)
		if not taken and mayStand(area, world, cx, cz, 1, 1, room) then
			remember(centres, area.gap, { x = cx, z = cz, room = room })
			local lit, order = nil, 0
			for _, row in ipairs(group) do
				local id, spec = row[1], PLANTS[row[1]]
				for _ = 1, rng.int(row[2], row[3]) do
					local scale = rng.range(row[4], row[5])
					local r = math.max(spec[2], spec[3]) * scale * 0.45
					for _ = 1, 4 do -- a few tries beside the middle of the group
						local angle = rng.range(0, 2 * math.pi)
						local far = if order == 0 then 0 else math.sqrt(rng.float()) * group.spread
						local x, z = cx + math.cos(angle) * far, cz + math.sin(angle) * far
						local crowded = around(near, x, z, 24, function(other)
							local both = if spec.flat == other.flat then 0.75 else 0.3
							return other.room == room
								and (other.x - x) ^ 2 + (other.z - z) ^ 2 < ((other.r + r) * both) ^ 2
						end)
						local hit = if crowded
							then nil
							else mayStand(area, world, x, z, r, spec[4] * scale, room)
						if hit and #items < area.plants then
							local item = {
								id = id,
								x = x,
								y = hit.Position.Y,
								z = z,
								r = r,
								yaw = rng.range(0, 360),
								scale = scale,
								flat = spec.flat,
								normal = hit.Normal,
								room = room,
							}
							table.insert(items, item)
							remember(near, 24, item)
							if group.light and lit == nil and lights < area.lights then
								lit = item
								item.light = group.light
								lights += 1
							end
							order += 1
							break
						end
						order += 1
					end
				end
			end
		end
	end
	return items, lights
end

-- Everything as data: { areas = { { name, items, effects, lights } }, skipped, counts } or nil and a reason.
local function makePlan(opts)
	local problem = guardRun()
	if problem then
		return nil, problem
	end
	opts = opts or {}
	local found, skipped, zones = {}, {}, {}
	for _, spec in AREAS do
		local area: any = table.clone(spec)
		area.lines = {}
		local result, reason = BUILD[spec.name](area, opts)
		if result then
			table.insert(found, area)
			for _, zone in area.zones do
				table.insert(zones, zone)
			end
		else
			skipped[spec.name] = reason
		end
		breathe()
	end
	if #found == 0 then
		local reasons = {}
		for name, reason in skipped do
			table.insert(reasons, name .. ": " .. reason)
		end
		table.sort(reasons)
		return nil, "none of the landmarks is there: " .. table.concat(reasons, "; ")
	end
	-- Roads and the footpaths that vr_landscape recorded.
	local roads = {}
	for _, text in ROADS do
		local width, points = string.match(text, "^(%d+):(.*)$")
		addLine(roads, parseNumbers(points), tonumber(width) :: number / 2 + 3)
	end
	local nature = workspace:FindFirstChild("VierReiche_Natur")
	for _, folder in if nature then nature:GetChildren() else {} do
		if string.sub(folder.Name, -6) == "_Pfade" then
			for _, value in folder:GetChildren() do
				if value:IsA("StringValue") then
					addLine(roads, parseNumbers(value.Value), 5)
				end
			end
		end
	end
	local world = readWorld(zones)
	local plan = { areas = {}, skipped = skipped, plants = 0, emitters = 0, lights = 0 }
	for _, area in found do
		if not area.indoor then
			for _, line in roads do
				for _, zone in area.zones do
					if segmentDistance(line, zone.x, zone.z) < zone.r + line[5] then
						table.insert(area.lines, line)
						break
					end
				end
			end
		end
		local items, lights = plantArea(area, world)
		table.insert(plan.areas, { name = area.name, items = items, effects = area.effects, lights = lights })
		plan.plants += #items
		plan.emitters += #area.effects
		plan.lights += lights
	end
	-- Folders, one part and one emitter per effect, lights, plants.
	plan.fixed = 1 + #plan.areas + 2 * plan.emitters + plan.lights
	plan.maxInstances = plan.fixed + PER_PLANT * plan.plants
	if plan.maxInstances > MAX_INSTANCES then
		return nil, string.format("%d instances are over the cap of %d", plan.maxInstances, MAX_INSTANCES)
	end
	return plan, nil
end

local function report(plan)
	local areas = {}
	for _, area in plan.areas do
		areas[area.name] = {
			plants = #area.items,
			emitters = #area.effects,
			lights = area.lights,
			maxInstances = 1 + 2 * #area.effects + area.lights + PER_PLANT * #area.items,
		}
	end
	return {
		ok = true,
		areas = areas,
		skipped = plan.skipped,
		plants = plan.plants,
		emitters = plan.emitters,
		lights = plan.lights,
		maxInstances = plan.maxInstances,
	}
end

-- ---------------------------------------------------------------------------------------------- building

local function dropScripts(root)
	for _, inst in root:GetDescendants() do
		if inst:IsA("LuaSourceContainer") then
			inst:Destroy()
		end
	end
end

local function loadAsset(id)
	local reason = "no loader"
	for _, way in { { "AssetService", "LoadAssetAsync" }, { "InsertService", "LoadAsset" } } do
		local ok, result = pcall(function()
			local service: any = game:GetService(way[1])
			return service[way[2]](service, id)
		end)
		if ok and result ~= nil then
			return result
		end
		reason = string.sub(tostring(result), 1, 120)
	end
	return nil, reason
end

-- The visible parts of an upload around the middle of its bottom: { cost, parts = { part, offset } } or nil, reason.
local function newTemplate(id)
	local source, reason = loadAsset(PLANTS[id][1])
	if source == nil then
		return nil, reason
	end
	dropScripts(source)
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	local template = { cost = 0, parts = {}, source = source }
	for _, part in source:GetDescendants() do
		if part:IsA("BasePart") then
			local at, half = part.CFrame.Position, halfOf(part)
			low, high = low:Min(at - half), high:Max(at + half)
			table.insert(template.parts, { part = part })
		end
	end
	if #template.parts == 0 then
		return nil, "the asset has no parts"
	end
	local bottom = Vector3.new((low.X + high.X) / 2, low.Y, (low.Z + high.Z) / 2)
	for _, entry in template.parts do
		local part = entry.part:Clone()
		for _, child in part:GetChildren() do
			-- A nested part has its own entry; everything but the look is not needed.
			if not child:IsA("SurfaceAppearance") then
				child:Destroy()
			end
		end
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
		entry.offset = part.CFrame - bottom
		entry.part = part
		template.cost += 1 + #part:GetDescendants()
	end
	return template
end

local function placePlant(item, template, folder)
	local height = PLANTS[item.id][4] * item.scale
	local sink = if item.room then 0 else math.min(0.2, height * 0.15)
	local frame = CFrame.new(item.x, item.y - sink, item.z)
	local up = item.normal
	if item.flat and up and up.Y < 0.999 then
		-- Patches lie on the slope instead of standing out of it.
		local right = up:Cross(Vector3.zAxis).Unit
		frame = CFrame.fromMatrix(frame.Position, right, up, right:Cross(up))
	end
	frame *= CFrame.Angles(0, math.rad(item.yaw), 0)
	local first = nil
	for _, entry in template.parts do
		local part = entry.part:Clone()
		local offset = entry.offset
		part.Size = entry.part.Size * item.scale
		part.CFrame = frame * CFrame.new(offset.Position * item.scale) * (offset - offset.Position)
		part.Name = item.id
		part.Parent = folder
		first = first or part
	end
	if item.light and first then
		local light = Instance.new("PointLight")
		light.Range = 13
		light.Brightness = 0.7
		light.Color = Color3.fromRGB(item.light[1], item.light[2], item.light[3])
		light.Shadows = false
		light.Parent = first
	end
end

local function sequence(points)
	local keys = {}
	for _, point in points do
		table.insert(keys, NumberSequenceKeypoint.new(point[1], point[2]))
	end
	return NumberSequence.new(keys)
end

local function placeEffect(effect, folder)
	local look = EFFECTS[effect.kind]
	local part = Instance.new("Part")
	part.Name = effect.kind
	part.Size = effect.size
	part.CFrame = effect.at
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = effect.kind
	emitter.Texture = look.texture
	emitter.Color = ColorSequence.new(Color3.fromRGB(look.colour[1], look.colour[2], look.colour[3]))
	emitter.LightEmission = look.glow
	emitter.LightInfluence = 1 - look.glow
	emitter.Rate = look.rate
	emitter.Lifetime = NumberRange.new(look.life[1], look.life[2])
	emitter.Speed = NumberRange.new(look.speed[1], look.speed[2])
	emitter.SpreadAngle = Vector2.new(look.spread, look.spread)
	emitter.EmissionDirection = if look.down then Enum.NormalId.Bottom else Enum.NormalId.Top
	emitter.Shape = Enum.ParticleEmitterShape.Box
	emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	emitter.Size = sequence(look.size)
	emitter.Transparency = sequence(look.fade)
	if look.squash then
		emitter.Squash = NumberSequence.new(look.squash)
	end
	if look.spin then
		emitter.Rotation = NumberRange.new(0, 360)
		emitter.RotSpeed = NumberRange.new(-look.spin, look.spin)
	end
	emitter.Parent = part
	part.Parent = folder
end

-- ---------------------------------------------------------------------------------------------- public functions

function M.size(opts)
	opts = opts or {}
	local out = { ok = true, total = 0, parts = 0, terrain = 0 }
	local service = game:GetService("SerializationService")
	local list = {}
	for _, root in workspace:GetChildren() do
		if string.sub(root.Name, 1, 10) == "VierReiche" or root.Name == OUT then
			table.insert(list, { "parts", root })
		end
	end
	if type(opts.terrainMB) == "number" then
		out.terrain = opts.terrainMB
	else
		table.insert(list, { "terrain", workspace.Terrain })
	end
	for _, entry in list do
		local ok, result = pcall(function()
			return buffer.len(service:SerializeInstancesAsync({ entry[2] })) / 1000000
		end)
		if not ok then
			return fail(
				string.format("size of %s could not be measured: %s", entry[2].Name, tostring(result))
			)
		end
		out[entry[1]] += result
		task.wait()
	end
	out.total = out.parts + out.terrain
	return out
end

function M.plan(opts)
	local plan, problem = makePlan(opts)
	if plan == nil then
		return fail(problem)
	end
	return report(plan)
end

function M.build(opts)
	local problem = guardRun()
	if problem then
		return fail(problem)
	elseif workspace:FindFirstChild(OUT) then
		return fail("workspace." .. OUT .. " exists: clear() first")
	end
	local size = M.size(opts)
	if not size.ok then
		return size
	end
	local expected = size.total + MAX_INSTANCES * BYTES_PER_INSTANCE / 1000000
	if expected >= HARD_STOP_MB then
		return fail(
			string.format(
				"refused: %.1f MB and up to %.1f MB more, the hard stop is %d MB",
				size.total,
				expected - size.total,
				HARD_STOP_MB
			)
		)
	end
	local plan, reason = makePlan(opts)
	if plan == nil then
		return fail(reason)
	end

	local templates, missing, loaded = {}, {}, 0
	for _, area in plan.areas do
		for _, item in area.items do
			if templates[item.id] == nil and missing[item.id] == nil then
				local template, why = newTemplate(item.id)
				templates[item.id], missing[item.id] = template, why
				loaded += if template then 1 else 0
				breathe()
			end
		end
	end
	if loaded == 0 then
		local id, why = next(missing)
		return fail("no plant could be loaded, first " .. tostring(id) .. ": " .. tostring(why))
	end

	local root = Instance.new("Folder")
	root.Name = OUT
	local result: any = report(plan)
	result.missing, result.dropped, result.plants, result.lights = missing, 0, 0, 0
	local ok, message = pcall(function()
		for _, area in plan.areas do
			local folder = Instance.new("Folder")
			folder.Name = area.name
			local row = result.areas[area.name]
			-- An upload with more instances than planned must not push the total over the cap.
			local budget = PER_PLANT * #area.items
			row.plants, row.lights = 0, 0
			for _, effect in area.effects do
				placeEffect(effect, folder)
			end
			for _, item in area.items do
				local template = templates[item.id]
				if template and template.cost <= budget then
					budget -= template.cost
					placePlant(item, template, folder)
					row.plants += 1
					row.lights += if item.light then 1 else 0
				else
					result.dropped += 1
				end
				breathe()
			end
			row.instances = 1 + #folder:GetDescendants()
			result.plants += row.plants
			result.lights += row.lights
			folder.Parent = root
		end
		result.instances = 1 + #root:GetDescendants()
		assert(result.instances <= MAX_INSTANCES, "too many instances: " .. result.instances)
	end)
	for _, template in templates do
		for _, entry in template.parts do
			entry.part:Destroy()
		end
		template.source:Destroy()
	end
	if not ok then
		root:Destroy()
		return fail(tostring(message))
	end
	-- Area by area into the workspace, so that no single frame gets all of it.
	local folders = root:GetChildren()
	for _, folder in folders do
		folder.Parent = nil
	end
	root.Parent = workspace
	for _, folder in folders do
		folder.Parent = root
		task.wait()
	end
	result.sizeMB = size.total
	return result
end

function M.clear()
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	local root, removed = workspace:FindFirstChild(OUT), 0
	if root then
		removed = 1 + #root:GetDescendants()
		root:Destroy()
	end
	return { ok = true, removed = removed }
end

return M
