--!strict
-- Client-only forest of the combined place "four" (pure, no Instances): a floor layer (litter, ferns, shrubs, logs) and
-- a tree layer, both planned per cell and shown around the camera only (ForestScatter), and in the elf realm a coarse
-- layer of giant trees with a long range. The map file carries templates, one mask per baked tile, the enemy zones and
-- the elf sites (tools/studio/vr_forestscatter.luau). Nothing here decides anything; the trunks collide on the client
-- only.
--
--   field(masks, options?)          -> what a plan depends on; only rectangles with a mask are planted
--   plan(field, ix, iz)             -> floor items of one 32 stud cell
--   trees(field, ix, iz)            -> trees of one 64 stud cell, spaced across cell and tile borders
--   giants(field, ix, iz)           -> giant trees of one 128 stud cell; the trees make room for them
--   floorLayer / treeLayer / giantLayer(field) -> the same with ranges and budgets, for ForestScatter
--   familyAt(realm, x, z)           -> "broadleaf" | "conifer" | "burnt": one family per forest area
--   leafColor(x, z, tint)           -> r, g, b of a broadleaf crown without a texture
--   encodeMask / decodeMask         -> baked buildings, doors, markers, footpaths, saved trunks and what is built high up
--                                      in the elf trees, 8 stud grid
--   groundAllowed(material, ny, realm)
--
-- Cells are counted from the map origin and seeded per realm, so a plan never depends on the tile it lies in, on the
-- order of loading or on streamed parts. Roads, places and forest floor materials are ForestScatterMap (generated).
-- Where rectangles overlap the first one counts. Densities and caps are placeholders until somebody has looked at them.

local Map = require(script.Parent.ForestScatterMap)
local RealmRegions = require(script.Parent.RealmRegions)

export type Species = {
	assetId: number,
	source: string, -- id in assets/catalog
	size: { number }, -- studs: X, height, Z
	triangles: number,
	lie: string, -- "stand" = upright, "flat" = turned to the ground normal, "log" = laid over four ground points
	sink: number, -- part of the height below the ground
	scale: number?, -- toy uploads: uniform factor from the upload to size
	color: { number }?, -- part colour (0..255) of a toy species that is not white
}
export type Item = {
	id: string,
	realm: string,
	x: number,
	z: number,
	yaw: number,
	scale: number,
	radius: number,
	trunk: number?, -- trees: trunk diameter
	tint: number?, -- trees: 0..1, brightness of the crown
	gap: number?, -- giants: distance to the next giant
}
export type Rect = { id: string, x0: number, z0: number, x1: number, z1: number }
-- high: built above the ground (decks, bridges, stairs, houses); free for the floor, closed for trees.
export type Mask = {
	floor: { [number]: boolean },
	trunks: { [number]: boolean },
	high: { [number]: boolean }?,
}
-- A tree template, measured at a saved tree of the realm.
export type Tree = {
	id: string,
	realm: string,
	family: string,
	triangles: number,
	width: number,
	depth: number,
	height: number,
	trunk: number,
	weight: number,
	scaleMin: number,
	scaleMax: number,
}
export type Zone = { x: number, z: number, r: number }
export type Realm = {
	seed: number,
	woodBias: number, -- lowers the threshold of the planted woods: more forest than vr_landscape planted
	treeDensity: number, -- trees per 100 x 100 studs, saved ones included
	families: { string }, -- the first one, or the second one where the family noise is above coniferAbove
	coniferAbove: number?,
	minHeight: number?, -- no client tree is lower
	giants: boolean?,
	mix: { { any } },
	carpet: { { any } }?,
}
export type Field = any

local Rules = {}

Rules.PLACE = "four"
Rules.FOLDER = "EldoriaForestScatter" -- in ReplicatedStorage, written by the bake tool
Rules.VERSION = 3

Rules.CELL = 32
Rules.MAX_PER_CELL = 24
Rules.MASK_GRID = 8
Rules.ROAD_PAD = 3
Rules.PART_PAD = 3
Rules.DOOR_RADIUS = 14
Rules.MIN_NORMAL_Y = math.cos(math.rad(30))
Rules.FADE = 96 -- thinning towards ground without a mask

-- Range and budgets per layer. radius: camera to the middle of a cell; a shown cell stays until keep.
Rules.FLOOR = table.freeze({
	CELL = Rules.CELL,
	RADIUS = 150,
	KEEP_RADIUS = 174,
	MAX_PLANTS = 1600, -- shown at the same time; one MeshPart (and its SurfaceAppearance) each
	MAX_TRIANGLES = 2000000, -- of the full meshes; Roblox draws fewer in the distance
	MAX_POOL = 400, -- hidden plants kept for reuse, all species together
	RAYS_PER_STEP = 40,
	PLACES_PER_STEP = 12,
	SECONDS_PER_STEP = 0.001,
	RETRY_SECONDS = 1, -- for a cell whose terrain is not streamed in yet
	LOG_MAX_GAP = 1.2, -- studs between a log and the ground under its ends
})
Rules.TREES = table.freeze({
	CELL = 64,
	RADIUS = 420,
	KEEP_RADIUS = 470,
	MAX_PLANTS = 1200, -- one MeshPart and one invisible trunk cylinder each
	MAX_TRIANGLES = 2800000,
	MAX_POOL = 200,
	RAYS_PER_STEP = 24,
	PLACES_PER_STEP = 6,
	SECONDS_PER_STEP = 0.001,
	RETRY_SECONDS = 2,
	LOG_MAX_GAP = 1.2,
})
-- Giants: 2.5 to 3 times the size of an ungrown saved broadleaf tree, but still below the trees of the elf city (205).
Rules.GIANTS = table.freeze({
	CELL = 128,
	RADIUS = 700,
	KEEP_RADIUS = 770,
	MAX_PLANTS = 420,
	MAX_TRIANGLES = 1600000,
	MAX_POOL = 60,
	RAYS_PER_STEP = 8,
	PLACES_PER_STEP = 2,
	SECONDS_PER_STEP = 0.0007,
	RETRY_SECONDS = 3,
	LOG_MAX_GAP = 1.2,
})
Rules.GIANT_HEIGHT = { 90, 130 }
Rules.GIANT_CROWN = 50 -- largest crown radius; a wide species stays lower instead
Rules.GIANT_LOWEST = 80
Rules.GIANT_GAP = { 45, 60 }
Rules.GIANT_SAVED_GAP = 14 -- to a saved trunk
Rules.GIANT_TREE_GAP = 18 -- from the middle of a giant to a tree of the tree layer
Rules.GIANTS_PER_CELL = 5
Rules.GIANT_TRIES = 10
Rules.HIGH_CROWN = 0.75 -- part of the crown radius that keeps out of decks, bridges and houses in the trees
Rules.TREE_SINK = 0.02
Rules.TREE_GAP_MIN = 12 -- between two trunks; 0.8 x crown radius in between
Rules.TREE_GAP_MAX = 24
Rules.TREE_TRIES = 8

-- Keep-out radius of a marker (CollectionService tag); a larger Radius attribute wins.
Rules.MARKERS = table.freeze({
	RunStart = 40,
	SpawnZone = 40,
	ExtractionPoint = 40,
	EnemyCamp = 60,
	LootContainer = 14,
	EldoriaOpenable = Rules.DOOR_RADIUS,
} :: { [string]: number })
Rules.GUARD_CAMP = 20 -- a camp with a GuardSite: its trees are kept away by the zones, only its middle stays bare
Rules.MARKER_ABOVE = 20 -- a marker higher above the ground stands on a deck and keeps nothing free below it
function Rules.markerRadius(tag: string, radius: any, guard: any): number
	local smallest = Rules.MARKERS[tag]
	if tag == "EnemyCamp" and type(guard) == "string" and guard ~= "" then
		smallest = Rules.GUARD_CAMP
	end
	return if type(radius) == "number" then math.max(radius, smallest) else smallest
end

-- The server does not know the client's trunks, so none may stand where an enemy can walk. An enemy
-- stays in the "area" of its camp, a horizontal (2D) circle around the camp MARKER (EnemyBrain: post.radius, EnemyGeometry.distance).
-- The vendor Mobs keeps leashRange but the hostile brain never reads it (ADR 0026), so LeashRange only matters through
-- RealmPlan.areaRadius: GuardRadius as given (25..250), else LeashRange (10..250), else 90; the last two grow to the
-- farthest enemy place + 5. An enemy may fight up to PROVOKED_FACTOR x area for a while after a hit, and a player
-- standing close keeps it fighting up to EDGE_FACTOR x that: reach = area x 1.5 x 1.3 + margin, from the marker.
Rules.ENEMY = table.freeze({
	camp = 32,
	guard = 80,
	area = 90,
	areaMin = 10,
	areaMax = 250,
	guardMin = 25,
	provoked = 1.5,
	edge = 1.3,
	margin = 8,
})

-- RealmPlan.areaRadius. `farthest` = horizontal distance from the marker to its farthest enemy place (32 for a normal
-- camp, 80 for a guard camp without SpawnPoint parts, the real distance with them).
function Rules.areaOf(guardRadius: any, leash: any, farthest: number): number
	local E = Rules.ENEMY
	if type(guardRadius) == "number" and guardRadius == guardRadius then
		return math.clamp(guardRadius, E.guardMin, E.areaMax)
	end
	local valid = type(leash) == "number" and leash >= 1 and leash <= 500 and leash % 1 == 0 -- RealmPlan.mobOverrides
	local radius = if valid then math.clamp(leash, E.areaMin, E.areaMax) else E.area
	return if farthest > radius then farthest + 5 else radius
end

-- How far from the marker a trunk would stand in an enemy's way, for an area as areaOf gives it.
function Rules.enemyReach(area: number): number
	return math.ceil(area * Rules.ENEMY.provoked * Rules.ENEMY.edge) + Rules.ENEMY.margin
end

-- Elf settlements lie in the wood: only their middle stays open (houses, doors and paths come from the mask), and the
-- wood is closed around them.
Rules.ELF_CORE = 0.35
Rules.ELF_GROVE = 250
Rules.SITE_GROVE = 350 -- closed wood in and around the tree city and the tree houses; no open middle

-- ---------------------------------------------------------------------------------------------- tree families

-- Every forest area has one family. Where a realm has two, noise with this wave length draws the border.
Rules.FAMILY_SIZE = 1100
Rules.FAMILY_ORDER = { "broadleaf", "conifer", "burnt" }
Rules.MAX_KINDS = 3 -- species per realm and family
Rules.TRIANGLES = { broadleaf = 3800, conifer = 2300, burnt = 3800 } -- upper bounds, assets/specs/env-veg-*.json

-- First match counts; nil = not a tree of a known family.
local SPECIES_FAMILY = {
	{ "scorched", "burnt" },
	{ "charred", "burnt" },
	{ "dead%-tree", "burnt" },
	{ "thorn%-tree", "burnt" },
	{ "spruce", "conifer" },
	{ "pine", "conifer" },
	{ "oak", "broadleaf" },
	{ "birch", "broadleaf" },
	{ "silver", "broadleaf" },
	{ "blossom", "broadleaf" },
	{ "maple", "broadleaf" },
	{ "willow", "broadleaf" },
	{ "fruit%-tree", "broadleaf" },
}
function Rules.familyOf(species: string): string?
	for _, row in SPECIES_FAMILY do
		if string.find(species, row[1]) then
			return row[2]
		end
	end
	return nil
end

local function species(
	assetId: number,
	source: string,
	x: number,
	y: number,
	z: number,
	triangles: number,
	lie: string,
	sink: number
): Species
	return {
		assetId = assetId,
		source = source,
		size = { x, y, z },
		triangles = triangles,
		lie = lie,
		sink = sink,
	}
end

-- A toy upload (env-toy-*): x, y, z as uploaded, then a uniform scale.
local function toy(
	assetId: number,
	source: string,
	x: number,
	y: number,
	z: number,
	triangles: number,
	lie: string,
	sink: number,
	scale: number,
	color: { number }?
): Species
	local out = species(assetId, source, x * scale, y * scale, z * scale, triangles, lie, sink)
	out.scale, out.color = scale, color
	return out
end

-- Current uploads of the catalog. No tree or sapling: trees come from the saved ones (field.trees).
-- Toy species have the footprint of the plant they replaced, so the spacing stays; the bluebell would get twice as tall
-- by that and is smaller. No approved toy upload yet: root, charredRoot, mushroom, stoneCap, ashFern, cinderLitter, logs.
Rules.SPECIES = {
	litter = toy(113065586888588, "env-toy-leaf-litter-a", 8.829, 0.202, 6.836, 264, "flat", 0, 1.03),
	moss = toy(91367354310692, "env-toy-moss-patch-a", 10.641, 0.842, 9.191, 154, "flat", 0.15, 1.03),
	root = species(118950044912968, "env-veg-root-patch", 10.89, 1.51, 12.32, 557, "flat", 0.15),
	fernA = toy(108099477484943, "env-toy-fern-a", 7.624, 2.464, 7.995, 624, "stand", 0.06, 0.89),
	fernB = toy(104422984735163, "env-toy-fern-b", 6.757, 1.285, 7.288, 490, "stand", 0.06, 1.13),
	berry = toy(103906662077666, "env-toy-berry-bush-b", 5.697, 3.663, 5.675, 336, "stand", 0.05, 1.69),
	holly = toy(71258404560303, "env-toy-holly-a", 7.782, 7.067, 7.028, 498, "stand", 0.05, 1.23),
	mushroom = species(109298413761237, "env-veg-mushroom-cluster", 4.3, 1.09, 5.64, 1248, "stand", 0.08),
	log = species(121662082124646, "env-greenvale-log", 14.61, 3.86, 5.17, 216, "log", 0.12),
	bluebell = toy(114079701935761, "env-toy-bluebell-a", 3.576, 2.094, 3.24, 288, "stand", 0.06, 1.5),
	petals = toy(80463843792668, "env-toy-elf-petal-litter-a", 9.16, 0.282, 9.37, 576, "flat", 0, 0.92),
	moonbell = toy(125671025172348, "env-toy-elf-moonbell-a", 5.531, 2.305, 5.82, 440, "stand", 0.06, 1.14),
	starberry = toy(
		126450030871312,
		"env-toy-elf-starberry-bush-a",
		8.769,
		5.989,
		8.923,
		348,
		"stand",
		0.05,
		1.04
	),
	lumenHazel = toy(
		133025473013378,
		"env-toy-elf-lumen-hazel-a",
		14.314,
		11.645,
		13.852,
		644,
		"stand",
		0.03,
		1.08
	),
	silverLog = species(81005046341528, "env-veg-war-fallen-log-elf", 15.53, 3.07, 10.22, 281, "log", 0.12),
	frostFern = toy(
		136114330957894,
		"env-toy-dwarf-frost-fern-a",
		8.598,
		2.101,
		9.158,
		546,
		"stand",
		0.06,
		0.62
	),
	frostHeather = toy(
		101944185228524,
		"env-toy-dwarf-frost-heather-a",
		4.716,
		2.346,
		4.762,
		732,
		"stand",
		0.06,
		1.13
	),
	alpineWillow = toy(
		78080749263203,
		"env-toy-dwarf-alpine-willow-b",
		12.454,
		6.183,
		12.209,
		620,
		"stand",
		0.05,
		0.74
	),
	pineLitter = toy(
		88584771905234,
		"env-toy-dwarf-pine-litter-a",
		8.477,
		1.014,
		7.303,
		772,
		"flat",
		0,
		1.08
	),
	lichen = toy(
		112131531990064,
		"env-toy-dwarf-lichen-patch-a",
		12.506,
		0.58,
		10.791,
		416,
		"flat",
		0.15,
		0.87
	),
	stoneCap = species(115648804205821, "env-veg-stone-cap", 4.98, 1.83, 4.55, 588, "stand", 0.08),
	frostLog = species(105442902145925, "env-veg-war-fallen-log-dwarf", 18.37, 2.23, 12.2, 311, "log", 0.12),
	ashFern = species(139338249539331, "env-veg-ash-fern", 5.88, 1.14, 5.91, 464, "stand", 0.06),
	ashScrub = toy(
		75586948956763,
		"env-toy-bush-a",
		5.469,
		3.447,
		5.527,
		276,
		"stand",
		0.05,
		2.18,
		{ 150, 130, 140 }
	),
	emberThorn = toy(
		105049002691466,
		"env-toy-orc-thorn-bush-a",
		6.466,
		3.647,
		6.908,
		189,
		"stand",
		0.05,
		1.14
	),
	charredRoot = species(109276936776361, "env-veg-charred-roots", 10.89, 1.51, 12.32, 557, "flat", 0.15),
	cinderLitter = species(94728821658590, "env-veg-cinder-litter", 8.79, 0.22, 7.83, 112, "flat", 0),
	ashLog = species(123963808483452, "env-veg-war-fallen-log-a", 17.03, 3.3, 11.08, 281, "log", 0.12),
} :: { [string]: Species }

-- Part colour of a floor template: white for every toy species (its colours are vertex colours, an upload imports grey)
-- unless the species names another one; nil = keep the colour of the upload.
function Rules.colorOf(id: string): (number?, number?, number?)
	local spec = Rules.SPECIES[id]
	if string.sub(spec.source, 1, 8) ~= "env-toy-" then
		return nil, nil, nil
	end
	local color = spec.color or { 255, 255, 255 }
	return color[1], color[2], color[3]
end

-- Mix rows: { species, plants per full cell, smallest scale, largest scale }. Order = who gets the space first.
Rules.REALMS = {
	humans = {
		seed = 5101,
		woodBias = 0,
		treeDensity = 18,
		families = { "broadleaf", "conifer" },
		coniferAbove = 0.08,
		mix = {
			{ "log", 0.4, 0.8, 1.4 },
			{ "berry", 1.4, 0.7, 1.2 },
			{ "holly", 0.8, 0.7, 1.1 },
			{ "root", 0.6, 0.7, 1.1 },
			{ "fernB", 4, 0.7, 1.3 },
			{ "fernA", 5, 0.8, 1.4 },
			{ "mushroom", 0.6, 0.8, 1.2 },
			{ "moss", 1.6, 0.7, 1.2 },
			{ "litter", 5, 0.9, 1.5 },
		},
	},
	elves = {
		seed = 5203,
		woodBias = 0.2,
		treeDensity = 15, -- plus the giants
		families = { "broadleaf" },
		minHeight = 45,
		giants = true,
		mix = {
			{ "silverLog", 0.3, 0.8, 1.3 },
			{ "lumenHazel", 0.4, 0.6, 1 },
			{ "starberry", 1, 0.7, 1.2 },
			{ "bluebell", 2.5, 0.8, 1.2 },
			{ "fernB", 3, 0.7, 1.3 },
			{ "fernA", 4, 0.8, 1.4 },
			{ "moonbell", 1, 0.8, 1.2 },
			{ "moss", 2, 0.7, 1.2 },
			{ "petals", 1.5, 0.9, 1.4 },
			{ "litter", 2, 0.9, 1.4 },
		},
		-- The bluebell carpet: large connected patches between the ferns.
		carpet = {
			{ "silverLog", 0.2, 0.8, 1.3 },
			{ "bluebell", 17, 0.85, 1.25 },
			{ "fernA", 2, 0.8, 1.2 },
			{ "moonbell", 0.8, 0.8, 1.2 },
			{ "petals", 1.5, 0.9, 1.4 },
			{ "moss", 1, 0.7, 1.2 },
		},
	},
	dwarves = {
		seed = 5307,
		woodBias = 0,
		treeDensity = 18,
		families = { "conifer" },
		mix = {
			{ "frostLog", 0.4, 0.7, 1.2 },
			{ "alpineWillow", 1.8, 0.7, 1.2 },
			{ "root", 0.5, 0.7, 1.1 },
			{ "frostHeather", 2.5, 0.8, 1.3 },
			{ "frostFern", 5, 0.8, 1.4 },
			{ "stoneCap", 0.6, 0.8, 1.2 },
			{ "lichen", 1.5, 0.7, 1.2 },
			{ "pineLitter", 5, 0.9, 1.5 },
		},
	},
	orcs = {
		seed = 5409,
		woodBias = 0,
		treeDensity = 14,
		families = { "burnt" },
		mix = {
			{ "ashLog", 0.5, 0.7, 1.2 },
			{ "ashScrub", 1.6, 0.6, 1.1 },
			{ "emberThorn", 1, 0.7, 1.2 },
			{ "charredRoot", 0.8, 0.7, 1.1 },
			{ "ashFern", 5, 0.8, 1.4 },
			{ "cinderLitter", 5, 0.9, 1.5 },
		},
	},
} :: { [string]: Realm }

-- The first bake: one human and one elf wood. The tiles after them cover the whole map.
Rules.TRIAL = { "human", "elf" }
Rules.RECTS = {
	{ id = "human", x0 = -2560, z0 = 6784, x1 = -1536, z1 = 7808 },
	{ id = "elf", x0 = -7552, z0 = -1664, x1 = -6528, z1 = -640 },
} :: { Rect }
Rules.TILE = 1600
Rules.MAP_HALF = RealmRegions.HALF_EXTENT
for row = 0, 2 * Rules.MAP_HALF / Rules.TILE - 1 do
	for column = 0, 2 * Rules.MAP_HALF / Rules.TILE - 1 do
		local x0, z0 = column * Rules.TILE - Rules.MAP_HALF, row * Rules.TILE - Rules.MAP_HALF
		table.insert(Rules.RECTS, {
			id = string.format("t_%d_%d", column, row),
			x0 = x0,
			z0 = z0,
			x1 = x0 + Rules.TILE,
			z1 = z0 + Rules.TILE,
		})
	end
end

-- ---------------------------------------------------------------------------------------------- lookups

local BUCKET, REACH = 256, 64 -- an index finds everything up to REACH studs away
local BLOCK = 64 -- all rectangles lie on this grid

local function newIndex(): any
	local buckets: { [number]: { any } } = {}
	local index = {}
	function index.add(item: any, x0: number, x1: number, z0: number, z1: number)
		for ix = (x0 - REACH) // BUCKET, (x1 + REACH) // BUCKET do
			for iz = (z0 - REACH) // BUCKET, (z1 + REACH) // BUCKET do
				local key = ix * 4096 + iz
				buckets[key] = buckets[key] or {}
				table.insert(buckets[key], item)
			end
		end
	end
	function index.at(x: number, z: number): { any }
		return buckets[x // BUCKET * 4096 + z // BUCKET] or {}
	end
	return index
end

local function roadIndex(roads: { string }): any
	local index = newIndex()
	for _, text in roads do
		local width, points = string.match(text, "^(%d+):(.*)$")
		local half = tonumber(width) :: number / 2
		local n: { number } = {}
		for number in string.gmatch(points :: string, "[^,]+") do
			table.insert(n, tonumber(number) :: number)
		end
		for i = 1, #n - 3, 2 do
			local dx, dz = n[i + 2] - n[i], n[i + 3] - n[i + 1]
			local pieces = math.max(1, math.ceil(math.sqrt(dx * dx + dz * dz) / BUCKET))
			dx, dz = dx / pieces, dz / pieces
			for k = 0, pieces - 1 do
				local x, z = n[i] + dx * k, n[i + 1] + dz * k
				index.add(
					{ x = x, z = z, dx = dx, dz = dz, len2 = dx * dx + dz * dz, half = half },
					math.min(x, x + dx) - half,
					math.max(x, x + dx) + half,
					math.min(z, z + dz) - half,
					math.max(z, z + dz) + half
				)
			end
		end
	end
	return index
end

-- places are rows of ForestScatterMap. floor / tree: radius that stays free of plants / trunks.
local function discIndex(places: { { any } }, zones: { Zone }, sites: { Zone }): (any, any)
	local discs, groves = newIndex(), newIndex()
	local function add(index: any, x: number, z: number, r: number, floor: number, tree: number)
		index.add({ x = x, z = z, r = r, floor = floor, tree = tree }, x - r, x + r, z - r, z + r)
	end
	for _, row in places do
		local kind, realm, x, z, r = row[2], row[3], row[4], row[5], row[6]
		if kind == "camp" then
			local tree = math.max(r, Rules.enemyReach(Rules.areaOf(nil, nil, Rules.ENEMY.camp)))
			add(discs, x, z, tree, r, tree)
		elseif realm == "elves" and (kind == "village" or kind == "castle") then
			add(discs, x, z, r * Rules.ELF_CORE, r * Rules.ELF_CORE, r * Rules.ELF_CORE)
			add(groves, x, z, r + Rules.ELF_GROVE, 0, 0)
		else
			add(discs, x, z, r, r, r)
		end
	end
	for _, zone in zones do
		add(discs, zone.x, zone.z, zone.r, 0, zone.r)
	end
	for _, site in sites do
		add(groves, site.x, site.z, site.r + Rules.SITE_GROVE, 0, 0)
	end
	return discs, groves
end

-- The tree templates per realm and family, with the sum of their weights.
local function sortKinds(trees: { [string]: { Tree } }): any
	local out = {}
	for realm, list in trees do
		if #list == 0 then
			continue
		end
		out[realm] = {}
		for _, kind in list do
			local group = out[realm][kind.family] or { weights = 0, list = {} }
			group.weights += kind.weight
			table.insert(group.list, kind)
			out[realm][kind.family] = group
		end
	end
	return out
end

local sharedRoads: any = nil

-- masks: { [rect.id] = decoded mask }.
-- options (all optional): trees { [realm] = { Tree } }, zones (enemy reach around the baked camps), sites (elf city and
-- tree houses); for tests rects, roads, places, threshold, mix.
function Rules.field(masks: { [string]: Mask }, options: any?): Field
	local o = options or {}
	local active = {}
	for _, rect in o.rects or Rules.RECTS do
		if masks[rect.id] ~= nil then
			table.insert(active, rect)
		end
	end
	local roads = if o.roads then roadIndex(o.roads) else sharedRoads or roadIndex(Map.roads)
	if o.roads == nil then
		sharedRoads = roads
	end
	local discs, groves = discIndex(o.places or Map.places, o.zones or {}, o.sites or {})
	local hasHigh = false
	for _, rect in active do
		local high = masks[rect.id].high
		hasHigh = hasHigh or (high ~= nil and next(high) ~= nil)
	end
	return {
		rects = active,
		masks = masks,
		treeKinds = o.trees or {},
		groups = sortKinds(o.trees or {}),
		hasHigh = hasHigh,
		giantCells = {},
		giantHere = {},
		giantCount = 0,
		threshold = o.threshold,
		mix = o.mix,
		roads = roads,
		discs = discs,
		groves = groves,
		blocks = {},
		cells = {},
		cellCount = 0,
	}
end

-- The rectangle that counts at a position, nil where nothing is baked.
function Rules.rectAt(field: Field, x: number, z: number): Rect?
	local key = x // BLOCK * 4096 + z // BLOCK
	local found = field.blocks[key]
	if found == nil then
		found = false
		for _, rect in field.rects do
			if x >= rect.x0 and x < rect.x1 and z >= rect.z0 and z < rect.z1 then
				found = rect
				break
			end
		end
		field.blocks[key] = found
	end
	return found or nil
end

function Rules.realmAt(x: number, z: number): string
	for _, realm in RealmRegions.ORDER do
		if RealmRegions.contains(realm, x, z) then
			return realm
		end
	end
	return "humans" -- the polygons tile the map; only a point exactly on a border can get here
end

-- Distance to the nearest road edge, negative on the road; huge when none is within REACH.
function Rules.roadDistance(field: Field, x: number, z: number): number
	local best = math.huge
	for _, s in field.roads.at(x, z) do
		local t = if s.len2 > 0 then math.clamp(((x - s.x) * s.dx + (z - s.z) * s.dz) / s.len2, 0, 1) else 0
		local dx, dz = x - s.x - s.dx * t, z - s.z - s.dz * t
		best = math.min(best, math.sqrt(dx * dx + dz * dz) - s.half)
	end
	return best
end

-- ---------------------------------------------------------------------------------------------- mask

-- Numbers in base 32, low digits first; the characters from 32 on say that another digit follows.
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
local VALUE: { [number]: number } = {}
for i = 1, #DIGITS do
	VALUE[string.byte(DIGITS, i)] = i - 1
end

local function writeNumbers(numbers: { number }): string
	local out: { string } = {}
	for _, number in numbers do
		repeat
			local digit = number % 32
			number //= 32
			local at = digit + (if number > 0 then 32 else 0) + 1
			table.insert(out, string.sub(DIGITS, at, at))
		until number == 0
	end
	return table.concat(out)
end

local function readNumbers(text: string): { number }?
	local out: { number } = {}
	local number, factor = 0, 1
	for i = 1, #text do
		local value = VALUE[string.byte(text, i)]
		if value == nil or factor > 32 ^ 5 then
			return nil
		end
		number += value % 32 * factor
		factor *= 32
		if value < 32 then
			table.insert(out, number)
			number, factor = 0, 1
		end
	end
	return if factor == 1 then out else nil
end

local function maskColumns(rect: Rect): (number, number)
	return (rect.x1 - rect.x0) // Rules.MASK_GRID, (rect.z1 - rect.z0) // Rules.MASK_GRID
end

-- "<floor>.<trunks>.<high>", rows from north to south. floor, high: number of runs, then their lengths free, blocked,
-- free, ..; trunks: their number, then the free fields before each one.
function Rules.encodeMask(
	rect: Rect,
	isBlocked: (ix: number, iz: number) -> boolean,
	isTrunk: ((ix: number, iz: number) -> boolean)?,
	isHigh: ((ix: number, iz: number) -> boolean)?
): string
	local columns, rows = maskColumns(rect)
	local function runsOf(test: (ix: number, iz: number) -> boolean): string
		local runs: { number } = { 0 }
		local state, length = false, 0
		for iz = 0, rows - 1 do
			for ix = 0, columns - 1 do
				if test(ix, iz) ~= state then
					table.insert(runs, length)
					state, length = not state, 0
				end
				length += 1
			end
		end
		table.insert(runs, length)
		runs[1] = #runs - 1
		return writeNumbers(runs)
	end
	local trunks: { number }, gap = { 0 }, 0
	for iz = 0, rows - 1 do
		for ix = 0, columns - 1 do
			if isTrunk ~= nil and isTrunk(ix, iz) then
				trunks[1] += 1
				table.insert(trunks, gap)
				gap = 0
			else
				gap += 1
			end
		end
	end
	local high = runsOf(isHigh or function()
		return false
	end)
	return runsOf(isBlocked) .. "." .. writeNumbers(trunks) .. "." .. high
end

-- The blocked fields of a list of runs; nil when the lengths do not fill the rectangle.
local function readRuns(text: string, size: number): { [number]: boolean }?
	local runs = readNumbers(text)
	if runs == nil or runs[1] ~= #runs - 1 then
		return nil
	end
	local out: { [number]: boolean }, at = {}, 0
	for i = 2, #runs do
		local length = runs[i]
		if at + length > size then
			return nil
		end
		if i % 2 == 1 then
			for index = at, at + length - 1 do
				out[index] = true
			end
		end
		at += length
	end
	return if at == size then out else nil
end

-- nil when the text does not belong to this rectangle; the caller then shows nothing there.
function Rules.decodeMask(rect: Rect, text: any): Mask?
	if type(text) ~= "string" then
		return nil
	end
	local first, second, third = string.match(text, "^([%w%-_]+)%.([%w%-_]+)%.([%w%-_]+)$")
	if first == nil or second == nil or third == nil then
		return nil
	end
	local columns, rows = maskColumns(rect)
	local size = columns * rows
	local floor, trunks, high = readRuns(first, size), readNumbers(second), readRuns(third, size)
	if floor == nil or high == nil or trunks == nil or trunks[1] ~= #trunks - 1 then
		return nil
	end
	local mask: Mask = { floor = floor, trunks = {}, high = high }
	local at = -1
	for i = 2, #trunks do
		at += trunks[i] + 1
		if at >= size then
			return nil
		end
		mask.trunks[at] = true
	end
	return mask
end

-- Text that ties a baked mask to this data; a changed rectangle needs a new bake.
function Rules.maskKey(rect: Rect): string
	return string.format("%d:%d,%d,%d,%d", Rules.VERSION, rect.x0, rect.z0, rect.x1, rect.z1)
end

function Rules.encodeZones(zones: { Zone }): string
	local out = {}
	for _, zone in zones do
		table.insert(out, string.format("%.0f,%.0f,%.0f", zone.x, zone.z, math.ceil(zone.r)))
	end
	return table.concat(out, ";")
end

-- nil when unreadable: without the enemy zones no tree may be shown.
function Rules.decodeZones(text: any): { Zone }?
	if type(text) ~= "string" then
		return nil
	end
	local zones: { Zone } = {}
	for part in string.gmatch(text, "[^;]+") do
		local x, z, r = string.match(part, "^(%-?%d+),(%-?%d+),(%d+)$")
		if x == nil then
			return nil
		end
		table.insert(
			zones,
			{ x = tonumber(x) :: number, z = tonumber(z) :: number, r = tonumber(r) :: number }
		)
	end
	return zones
end

-- The measures of a baked tree template, from the attributes of its MeshPart; nil when one is missing.
function Rules.readTree(template: any): Tree?
	local realm = template:GetAttribute("Realm")
	local family = template:GetAttribute("Family")
	if type(family) ~= "string" or Rules.TRIANGLES[family] == nil then
		return nil
	end
	local out: any =
		{ id = template.Name, realm = realm, family = family, triangles = Rules.TRIANGLES[family] }
	for key, name in
		{
			width = "Crown",
			depth = "Crown",
			height = "Height",
			trunk = "Trunk",
			weight = "Weight",
			scaleMin = "ScaleMin",
			scaleMax = "ScaleMax",
		}
	do
		local value = template:GetAttribute(name)
		if type(value) ~= "number" or not (value > 0 and value < 1e6) then
			return nil
		end
		out[key] = value
	end
	local height = template:GetAttribute("TrunkHeight")
	return if type(height) == "number" and (Rules.REALMS :: any)[realm] ~= nil then out else nil
end

-- Field of the mask that holds the position: rectangle, its mask and the index.
local function maskAt(field: Field, x: number, z: number): (Mask?, number)
	local rect = Rules.rectAt(field, x, z)
	if rect == nil then
		return nil, 0
	end
	local grid = Rules.MASK_GRID
	return field.masks[rect.id], (z - rect.z0) // grid * ((rect.x1 - rect.x0) // grid) + (x - rect.x0) // grid
end

-- Is a field of the plane set within radius? missing = the answer for ground without a mask.
local function planeHit(
	field: Field,
	x: number,
	z: number,
	radius: number,
	plane: string,
	missing: boolean
): boolean
	local grid = Rules.MASK_GRID
	local ix0, ix1, iz0, iz1 =
		(x - radius) // grid, (x + radius) // grid, (z - radius) // grid, (z + radius) // grid
	local rect = Rules.rectAt(field, ix0 * grid, iz0 * grid)
	if rect ~= nil and rect == Rules.rectAt(field, ix1 * grid, iz1 * grid) then
		if
			rect == Rules.rectAt(field, ix0 * grid, iz1 * grid)
			and rect == Rules.rectAt(field, ix1 * grid, iz0 * grid)
		then
			-- All in one tile, the normal case.
			local set = field.masks[rect.id][plane]
			if set == nil then
				return false
			end
			local columns = (rect.x1 - rect.x0) // grid
			local left = ix0 - rect.x0 // grid
			for iz = iz0 - rect.z0 // grid, iz1 - rect.z0 // grid do
				for index = iz * columns + left, iz * columns + left + ix1 - ix0 do
					if set[index] then
						return true
					end
				end
			end
			return false
		end
	end
	for ix = ix0, ix1 do
		for iz = iz0, iz1 do
			local mask, index = maskAt(field, ix * grid, iz * grid)
			if mask == nil then
				if missing then
					return true
				end
			else
				local set = (mask :: any)[plane]
				if set ~= nil and set[index] then
					return true
				end
			end
		end
	end
	return false
end

-- Ground without a mask counts as blocked, the seam between two baked tiles does not.
local function maskHit(field: Field, x: number, z: number, radius: number): boolean
	return planeHit(field, x, z, radius, "floor", true)
end

-- Anything built above the ground, whatever its height.
local function highHit(field: Field, x: number, z: number, radius: number): boolean
	return field.hasHigh and planeHit(field, x, z, radius, "high", false)
end

local function discHit(field: Field, x: number, z: number, radius: number, layer: string): boolean
	for _, disc in field.discs.at(x, z) do
		local r = disc[layer]
		if r > 0 and (x - disc.x) ^ 2 + (z - disc.z) ^ 2 < (r + radius) ^ 2 then
			return true
		end
	end
	return false
end

function Rules.blocked(field: Field, x: number, z: number, radius: number): boolean
	return maskHit(field, x, z, radius)
		or discHit(field, x, z, radius, "floor")
		or Rules.roadDistance(field, x, z) < Rules.ROAD_PAD + radius
end

-- Crowns may hang over the edge of a road or a place, but hardly over a roof.
function Rules.treeBlocked(field: Field, x: number, z: number, crown: number, trunk: number): boolean
	return discHit(field, x, z, trunk / 2 + 0.35 * crown, "tree")
		or Rules.roadDistance(field, x, z) < Rules.ROAD_PAD + trunk / 2 + 0.35 * crown
		or maskHit(field, x, z, 0.6 * crown)
		or highHit(field, x, z, Rules.HIGH_CROWN * crown)
end

-- Forest floor of the realm only: roads, footpaths, water, lava and rock are other materials.
function Rules.groundAllowed(material: string, normalY: number, realm: string): boolean
	return normalY >= Rules.MIN_NORMAL_Y and table.find((Map.realms :: any)[realm].ground, material) ~= nil
end

-- ---------------------------------------------------------------------------------------------- plan

local function newRng(seed: number): () -> number
	local state = seed % 2147483646 + 1
	local function float(): number
		state = state * 48271 % 2147483647
		return state / 2147483647
	end
	for _ = 1, 4 do
		float()
	end
	return float
end

local function noise(x: number, z: number, size: number, seed: number): number
	return math.noise(x / size + 0.37, z / size + 0.61, seed * 0.137)
end

-- The wood noise of vr_landscape, so the forest closes around the planted woods.
function Rules.isWood(field: Field, realm: string, x: number, z: number): boolean
	local data = (Map.realms :: any)[realm]
	local threshold = field.threshold or data.threshold - Rules.REALMS[realm].woodBias
	if noise(x, z, 430, data.woodSeed) + 0.45 * noise(x, z, 140, data.woodSeed + 1) > threshold then
		return true
	end
	for _, disc in field.groves.at(x, z) do
		if (x - disc.x) ^ 2 + (z - disc.z) ^ 2 < disc.r * disc.r then
			return true
		end
	end
	return false
end

-- The tree family of a position: the same everywhere in an area of several hundred studs.
function Rules.familyAt(realm: string, x: number, z: number): string
	local spec = Rules.REALMS[realm]
	local above = spec.coniferAbove
	if above ~= nil and noise(x, z, Rules.FAMILY_SIZE, spec.seed + 17) > above then
		return spec.families[2]
	end
	return spec.families[1]
end

-- Leaf green: two related greens that change slowly over the land, and a little brightness per tree.
local GREEN_A, GREEN_B = { 72, 110, 48 }, { 100, 134, 58 }
function Rules.leafColor(x: number, z: number, tint: number): (number, number, number)
	local t = math.clamp(0.5 + noise(x, z, 600, 61), 0, 1)
	local light = 0.93 + 0.14 * tint
	local function channel(i: number): number
		return math.floor((GREEN_A[i] + (GREEN_B[i] - GREEN_A[i]) * t) * light + 0.5)
	end
	return channel(1), channel(2), channel(3)
end

function Rules.isCarpet(realm: string, x: number, z: number): boolean
	return Rules.REALMS[realm].carpet ~= nil and noise(x, z, 170, Rules.REALMS[realm].seed) > 0.02
end

function Rules.itemRadius(id: string, scale: number): number
	local size = Rules.SPECIES[id].size
	return math.max(size[1], size[3]) / 2 * scale
end

-- 1 inside the baked ground, less within FADE studs of ground without a mask; borders between tiles do not count.
function Rules.edgeFade(field: Field, x: number, z: number): number
	local steps = Rules.FADE / 32
	for k = 1, steps do
		local d = k * 32
		for dx = -d, d, d do
			for dz = -d, d, d do
				if Rules.rectAt(field, x + dx, z + dz) == nil then
					return (k - 0.5) / steps
				end
			end
		end
	end
	return 1
end

-- ---------------------------------------------------------------------------------------------- trees

local MAX_CACHED = 3000

local function treeGap(crown: number): number
	return math.clamp(0.8 * crown, Rules.TREE_GAP_MIN, Rules.TREE_GAP_MAX)
end

local function crowded(items: { Item }, x: number, z: number, gap: number): boolean
	for _, other in items do
		local need = (gap + treeGap(other.radius)) / 2
		if (x - other.x) ^ 2 + (z - other.z) ^ 2 < need * need then
			return true
		end
	end
	return false
end

-- The templates for a position. A family without a template is replaced as a whole, never mixed.
local function groupAt(field: Field, realm: string, x: number, z: number): any
	local groups = field.groups[realm]
	if groups == nil then
		return nil
	end
	local group = groups[Rules.familyAt(realm, x, z)]
	for _, family in if group == nil then Rules.FAMILY_ORDER else {} do
		group = group or groups[family]
	end
	return group
end

local function pickKind(group: any, share: number): Tree
	local pick = share * group.weights
	for _, entry in group.list do
		pick -= entry.weight
		if pick <= 0 then
			return entry
		end
	end
	return group.list[#group.list]
end

-- Saved trunks in and around a cell; the mask only knows the field, not the exact spot.
local function savedTrunks(field: Field, x0: number, z0: number, size: number): ({ { number } }, number)
	local grid = Rules.MASK_GRID
	local saved: { { number } }, inside = {}, 0
	for x = x0 - 32 + grid / 2, x0 + size + 32, grid do
		for z = z0 - 32 + grid / 2, z0 + size + 32, grid do
			local mask, index = maskAt(field, x, z)
			if mask ~= nil and mask.trunks[index] then
				table.insert(saved, { x, z })
				if x > x0 and x < x0 + size and z > z0 and z < z0 + size then
					inside += 1
				end
			end
		end
	end
	return saved, inside
end

local function nearAny(points: { any }, x: number, z: number, need: number): boolean
	for _, at in points do
		if (x - at[1]) ^ 2 + (z - at[2]) ^ 2 < need * need then
			return true
		end
	end
	return false
end

-- Can giants stand in this cell at all?
local function hasGiants(field: Field, ix: number, iz: number): boolean
	local key = ix * 4096 + iz
	local known = field.giantHere[key]
	if known == nil then
		known = false
		local size = Rules.GIANTS.CELL
		for _, at in { { 0.5, 0.5 }, { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } } do
			local x, z = (ix + at[1]) * size, (iz + at[2]) * size
			local realm = Rules.realmAt(x, z)
			known = known or (Rules.REALMS[realm].giants == true and field.groups[realm] ~= nil)
		end
		known = known and Rules.rectAt(field, (ix + 0.5) * size, (iz + 0.5) * size) ~= nil
		field.giantHere[key] = known
	end
	return known
end

-- Giants are planned like the trees below (four phases), before them and without knowing them.
function Rules.giants(field: Field, ix: number, iz: number): { Item }
	local key = ix * 4096 + iz
	local known = field.giantCells[key]
	if known ~= nil then
		return known
	end
	local items: { Item } = {}
	if not hasGiants(field, ix, iz) then
		return items
	end
	do
		local size = Rules.GIANTS.CELL
		local x0, z0 = ix * size, iz * size
		local phase = ix % 2 + 2 * (iz % 2)
		local others: { Item } = {}
		for nx = ix - 1, ix + 1 do
			for nz = iz - 1, iz + 1 do
				if nx % 2 + 2 * (nz % 2) < phase then
					for _, item in Rules.giants(field, nx, nz) do
						table.insert(others, item)
					end
				end
			end
		end
		local saved = savedTrunks(field, x0, z0, size)
		local float = newRng(9001 + ix * 7001 + iz * 92821)
		local fade = Rules.edgeFade(field, x0 + size / 2, z0 + size / 2)
		local target = math.floor(Rules.GIANTS_PER_CELL * fade + float())
		local function tooNear(list: { Item }, x: number, z: number, gap: number): boolean
			for _, other in list do
				local need = (gap + other.gap :: number) / 2
				if (x - other.x) ^ 2 + (z - other.z) ^ 2 < need * need then
					return true
				end
			end
			return false
		end
		for _ = 1, target * Rules.GIANT_TRIES do
			local x, z = x0 + float() * size, z0 + float() * size
			local share, tall, yaw, tint = float(), float(), float() * 2 * math.pi, float()
			local gap = Rules.GIANT_GAP[1] + (Rules.GIANT_GAP[2] - Rules.GIANT_GAP[1]) * float()
			local realm = Rules.realmAt(x, z)
			local group = if Rules.REALMS[realm].giants then groupAt(field, realm, x, z) else nil
			if group == nil or tooNear(items, x, z, gap) or tooNear(others, x, z, gap) then
				continue
			end
			local kind = pickKind(group, share)
			local height = Rules.GIANT_HEIGHT[1] + (Rules.GIANT_HEIGHT[2] - Rules.GIANT_HEIGHT[1]) * tall
			local half = math.max(kind.width, kind.depth) / 2
			local scale = math.min(height / kind.height, Rules.GIANT_CROWN / half)
			local crown, trunk = half * scale, kind.trunk * scale
			if
				kind.height * scale >= Rules.GIANT_LOWEST
				and Rules.isWood(field, realm, x, z)
				and not nearAny(saved, x, z, Rules.GIANT_SAVED_GAP + Rules.MASK_GRID * 0.71)
				and not Rules.treeBlocked(field, x, z, crown, trunk)
			then
				table.insert(items, {
					id = kind.id,
					realm = realm,
					x = x,
					z = z,
					yaw = yaw,
					scale = scale,
					radius = crown,
					trunk = trunk,
					tint = tint,
					gap = gap,
				})
				if #items >= target then
					break
				end
			end
		end
	end
	if field.giantCount >= MAX_CACHED then
		table.clear(field.giantCells)
		field.giantCount = 0
	end
	field.giantCells[key] = items
	field.giantCount += 1
	return items
end

-- Middles of the giants whose cells reach into the box.
local function giantsIn(field: Field, x0: number, z0: number, x1: number, z1: number): { { number } }
	local size, out = Rules.GIANTS.CELL, {}
	for ix = x0 // size, x1 // size do
		for iz = z0 // size, z1 // size do
			for _, giant in if hasGiants(field, ix, iz) then Rules.giants(field, ix, iz) else {} do
				table.insert(out, { giant.x, giant.z, giant.trunk :: number })
			end
		end
	end
	return out
end

-- Cells are filled in four phases (even/odd column and row). A cell respects its neighbours of the earlier phases, the
-- later ones respect it, and cells of one phase are farther apart than any gap: the result does not depend on the order
-- in which cells are asked for.
function Rules.trees(field: Field, ix: number, iz: number): { Item }
	local key = ix * 4096 + iz
	local known = field.cells[key]
	if known ~= nil then
		return known
	end
	local size = Rules.TREES.CELL
	local x0, z0 = ix * size, iz * size
	local cx, cz = x0 + size / 2, z0 + size / 2
	local items: { Item } = {}
	local realm = Rules.realmAt(cx, cz)
	if field.groups[realm] ~= nil and Rules.rectAt(field, cx, cz) ~= nil then
		local phase = ix % 2 + 2 * (iz % 2)
		local others: { Item } = {}
		for nx = ix - 1, ix + 1 do
			for nz = iz - 1, iz + 1 do
				if nx % 2 + 2 * (nz % 2) < phase then
					for _, item in Rules.trees(field, nx, nz) do
						table.insert(others, item)
					end
				end
			end
		end
		local fieldSlack = Rules.MASK_GRID * 0.71
		local saved, inside = savedTrunks(field, x0, z0, size)
		local reach = Rules.GIANT_TREE_GAP
		local giants = giantsIn(field, x0 - reach, z0 - reach, x0 + size + reach, z0 + size + reach)
		local spec = Rules.REALMS[realm]
		local float = newRng(spec.seed * 6101 + ix * 7001 + iz * 92821)
		local wanted = spec.treeDensity * size * size / 10000 * (0.85 + 0.3 * float())
		local target = math.floor(wanted * Rules.edgeFade(field, cx, cz) + float()) - inside
		for _ = 1, target * Rules.TREE_TRIES do
			local x, z = x0 + float() * size, z0 + float() * size
			local kind = pickKind(groupAt(field, realm, x, z), float())
			local scale = kind.scaleMin + (kind.scaleMax - kind.scaleMin) * float()
			scale = math.max(scale, (spec.minHeight or 0) / kind.height)
			local yaw, tint = float() * 2 * math.pi, float()
			local crown = math.max(kind.width, kind.depth) / 2 * scale
			local trunk = kind.trunk * scale
			local gap = treeGap(crown)
			local free = not crowded(items, x, z, gap)
				and not crowded(others, x, z, gap)
				and Rules.isWood(field, realm, x, z)
				and not nearAny(saved, x, z, gap + fieldSlack)
				and not nearAny(giants, x, z, reach)
			if free and not Rules.treeBlocked(field, x, z, crown, trunk) then
				table.insert(items, {
					id = kind.id,
					realm = realm,
					x = x,
					z = z,
					yaw = yaw,
					scale = scale,
					radius = crown,
					trunk = trunk,
					tint = tint,
				})
				if #items >= target then
					break
				end
			end
		end
	end
	if field.cellCount >= MAX_CACHED then
		table.clear(field.cells)
		field.cellCount = 0
	end
	field.cells[key] = items
	field.cellCount += 1
	return items
end

-- Plans at most one missing giant cell per call; true when (ix, iz) is there.
function Rules.prepareGiants(field: Field, ix: number, iz: number): boolean
	if field.giantCells[ix * 4096 + iz] ~= nil or not hasGiants(field, ix, iz) then
		return true
	end
	local phase = ix % 2 + 2 * (iz % 2)
	for nx = ix - 1, ix + 1 do
		for nz = iz - 1, iz + 1 do
			if nx % 2 + 2 * (nz % 2) < phase and not Rules.prepareGiants(field, nx, nz) then
				return false
			end
		end
	end
	Rules.giants(field, ix, iz)
	return false
end

-- One cell can need many neighbours. This plans at most one missing cell per call; true when (ix, iz) is there.
function Rules.prepareTrees(field: Field, ix: number, iz: number): boolean
	if field.cells[ix * 4096 + iz] ~= nil then
		return true
	end
	local phase = ix % 2 + 2 * (iz % 2)
	for nx = ix - 1, ix + 1 do
		for nz = iz - 1, iz + 1 do
			if nx % 2 + 2 * (nz % 2) < phase and not Rules.prepareTrees(field, nx, nz) then
				return false
			end
		end
	end
	local size, reach, coarse = Rules.TREES.CELL, Rules.GIANT_TREE_GAP, Rules.GIANTS.CELL
	for gx = (ix * size - reach) // coarse, ((ix + 1) * size + reach) // coarse do
		for gz = (iz * size - reach) // coarse, ((iz + 1) * size + reach) // coarse do
			if not Rules.prepareGiants(field, gx, gz) then
				return false
			end
		end
	end
	Rules.trees(field, ix, iz)
	return false
end

local function hitsTrunk(field: Field, x: number, z: number, radius: number): boolean
	for _, giant in giantsIn(field, x - radius - 8, z - radius - 8, x + radius + 8, z + radius + 8) do
		if nearAny({ giant }, x, z, radius + giant[3] / 2) then
			return true
		end
	end
	local size = Rules.TREES.CELL
	for ix = (x - radius - 8) // size, (x + radius + 8) // size do
		for iz = (z - radius - 8) // size, (z + radius + 8) // size do
			for _, tree in Rules.trees(field, ix, iz) do
				local need = radius + tree.trunk :: number / 2
				if (x - tree.x) ^ 2 + (z - tree.z) ^ 2 < need * need then
					return true
				end
			end
		end
	end
	return false
end

-- ---------------------------------------------------------------------------------------------- floor

function Rules.plan(field: Field, ix: number, iz: number): { Item }
	local cell = Rules.CELL
	local x0, z0 = ix * cell, iz * cell
	local cx, cz = x0 + cell / 2, z0 + cell / 2
	local items: { Item } = {}
	if Rules.rectAt(field, cx, cz) == nil then
		return items
	end
	local realm = Rules.realmAt(cx, cz)
	local spec = Rules.REALMS[realm]
	local float = newRng(spec.seed * 7919 + ix * 5003 + iz * 104729)
	local dense = Rules.edgeFade(field, cx, cz) * (0.8 + 0.4 * float())
	local mix = field.mix or (if Rules.isCarpet(realm, cx, cz) then spec.carpet :: { { any } } else spec.mix)
	for _, row in mix do
		local id = row[1] :: string
		local lie = Rules.SPECIES[id].lie
		local count = math.floor(row[2] * dense + float())
		for _ = 1, count do
			for _ = 1, 4 do -- tries to find a free spot
				local x, z = x0 + float() * cell, z0 + float() * cell
				local scale = row[3] + (row[4] - row[3]) * float()
				local yaw = float() * 2 * math.pi
				local radius = Rules.itemRadius(id, scale)
				local free = Rules.isWood(field, realm, x, z) and not Rules.blocked(field, x, z, radius)
				if free and lie ~= "flat" then
					for _, other in items do
						local otherLie = Rules.SPECIES[other.id].lie
						-- Foliage may interlock; flat patches lie below everything.
						local need = (radius + other.radius)
							* (if lie == "log" or otherLie == "log" then 0.8 else 0.5)
						if otherLie ~= "flat" and (x - other.x) ^ 2 + (z - other.z) ^ 2 < need * need then
							free = false
							break
						end
					end
				end
				if free and lie == "log" and hitsTrunk(field, x, z, radius) then
					free = false
				end
				if free then
					table.insert(items, {
						id = id,
						realm = realm,
						x = x,
						z = z,
						yaw = yaw,
						scale = scale,
						radius = radius,
					})
					break
				end
			end
			if #items >= Rules.MAX_PER_CELL then
				return items
			end
		end
	end
	return items
end

-- Species the floor of these rectangles can need, as a set.
function Rules.speciesOf(rects: { Rect }): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for _, rect in rects do
		for x = rect.x0 + BLOCK / 2, rect.x1, BLOCK do
			for z = rect.z0 + BLOCK / 2, rect.z1, BLOCK do
				out[Rules.realmAt(x, z)] = true
			end
		end
	end
	local names: { [string]: boolean } = {}
	for realm in out do
		for _, mix in { Rules.REALMS[realm].mix, Rules.REALMS[realm].carpet or {} } do
			for _, row in mix do
				names[row[1] :: string] = true
			end
		end
	end
	return names
end

-- ---------------------------------------------------------------------------------------------- layers

-- Baked cells whose middle is within radius of (x, z), nearest first: { ix, iz, x, z, distance }.
function Rules.cellsNear(field: Field, cell: number, x: number, z: number, radius: number): { any }
	local list = {}
	for ix = (x - radius) // cell, (x + radius) // cell do
		for iz = (z - radius) // cell, (z + radius) // cell do
			local cx, cz = (ix + 0.5) * cell, (iz + 0.5) * cell
			local distance = math.sqrt((cx - x) ^ 2 + (cz - z) ^ 2)
			if distance <= radius and Rules.rectAt(field, cx, cz) ~= nil then
				table.insert(list, { ix = ix, iz = iz, x = cx, z = cz, distance = distance })
			end
		end
	end
	table.sort(list, function(a, b)
		if a.distance ~= b.distance then
			return a.distance < b.distance
		end
		return a.ix * 4096 + a.iz < b.ix * 4096 + b.iz
	end)
	return list
end

local function layer(field: Field, budget: any, kinds: any): any
	local out = table.clone(budget)
	out.SPECIES = kinds
	out.groundAllowed = Rules.groundAllowed
	function out.cells(x: number, z: number): { any }
		return Rules.cellsNear(field, budget.CELL, x, z, budget.RADIUS)
	end
	return out
end

-- plan() of a layer gives nil while the trees around the cell are still being planned: ask again in the next step.
function Rules.floorLayer(field: Field): any
	local out = layer(field, Rules.FLOOR, Rules.SPECIES)
	function out.plan(ix: number, iz: number): { Item }?
		local size, reach = Rules.TREES.CELL, 24 -- as far as a log looks for trunks
		for tx = (ix * Rules.CELL - reach) // size, ((ix + 1) * Rules.CELL + reach) // size do
			for tz = (iz * Rules.CELL - reach) // size, ((iz + 1) * Rules.CELL + reach) // size do
				if not Rules.prepareTrees(field, tx, tz) then
					return nil
				end
			end
		end
		return Rules.plan(field, ix, iz)
	end
	return out
end

local function treeSizes(field: Field): any
	local sizes = {}
	for _, kinds in field.treeKinds do
		for _, kind in kinds do
			sizes[kind.id] = {
				size = { kind.width, kind.height, kind.depth },
				lie = "stand",
				sink = Rules.TREE_SINK,
				triangles = kind.triangles,
			}
		end
	end
	return sizes
end

function Rules.giantLayer(field: Field): any
	local out = layer(field, Rules.GIANTS, treeSizes(field))
	local near = out.cells
	function out.cells(x: number, z: number): { any }
		local list = {}
		for _, cell in near(x, z) do
			if hasGiants(field, cell.ix, cell.iz) then
				table.insert(list, cell)
			end
		end
		return list
	end
	function out.plan(ix: number, iz: number): { Item }?
		return if Rules.prepareGiants(field, ix, iz) then Rules.giants(field, ix, iz) else nil
	end
	return out
end

function Rules.treeLayer(field: Field): any
	local out = layer(field, Rules.TREES, treeSizes(field))
	function out.plan(ix: number, iz: number): { Item }?
		return if Rules.prepareTrees(field, ix, iz) then Rules.trees(field, ix, iz) else nil
	end
	return out
end

return Rules
