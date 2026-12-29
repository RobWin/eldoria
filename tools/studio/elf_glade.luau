--[[
	Eldoria - look-development scene "elf glade" (Studio tool for Edit mode, NOT shipped, not mapped in any project file; it is
	a mood study, not game evidence). Composition: a broad flagstone path to a giant elf tree with spiral decks, a stream with
	waterfalls and a bridge on the left, blossom trees, closed forest all round. Behind the bridge a root arch leads to a
	second clearing: moon pool, moon shrine, statues, rune stones and a treasure spot. Far snowy mountains stand outside.
	Shrine station (+Z end of the path): a gorge with water, falls and a wooden bridge, a shrine stone, lantern posts.

	Use it in an own local place, as a ModuleScript (for example ServerStorage.ElfGlade):
	  local G = require(game.ServerStorage.ElfGlade:Clone())
	  return G.build()          loads the uploaded models and builds workspace.ElfGlade and the terrain below it
	  return G.build(Vector3.new(x, y, z))   the same somewhere else; the origin must lie on the 4 stud grid
	  return G.mood()           GLOBAL settings: Lighting, Atmosphere, Sky, effects, clouds, terrain colours, water look
	  return G.remove()         deletes the scene and puts the terrain back that was there before build
	  return G.unmood()         restores the global settings that mood changed
	  return G.camera()         puts the edit camera on the hero viewpoint
	  return G.camera(nil, "shrine")   the same for the shrine station, looking back towards the glade
	BE CAREFUL IN A REAL MAP: build OVERWRITES all terrain in the box X -220..220, Y -20..100, Z -260..240 around the origin
	(440 x 120 x 500 studs) and adds a neutral, invisible SpawnLocation on the path. It first copies that box to
	ServerStorage.ElfGlade_TerrainBackup; remove pastes the copy back, so every terrain edit made in the box after build is
	LOST. If a copy from another origin is still there, build stops before it changes anything.
	build and remove never touch global settings; mood never touches the scene. Needs the Studio login of the asset owner.
	Axes: X right, Z towards the hero camera, the path runs along -Z. Yaws are degrees about +Y.
]]

local M = {}

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local Lighting = game:GetService("Lighting")
local ServerStorage = game:GetService("ServerStorage")

local SCENE, TEMPLATES, BACKUP, MOOD =
	"ElfGlade", "ElfGlade_Templates", "ElfGlade_TerrainBackup", "ElfGlade_MoodBackup"
local PACK = 106184607872081
local STREAKS, PETAL = "rbxassetid://130784236609312", "rbxassetid://107704404242979"

-- assets/catalog/models/env-toy-<name>.json
local TOYS = {
	["elf-lumen-blossom-tree-a"] = 72441098333671,
	["elf-petal-litter-a"] = 80463843792668,
	["elf-bush-a"] = 102319730213340,
	["elf-flower-a"] = 82816116689539,
	["bush-a"] = 75586948956763,
	["bush-flowering-a"] = 110351329945803,
	["birch-a"] = 84451487130879,
	["cattails-a"] = 109063612109653,
	["clover-a"] = 110766635425825,
	["daisy-a"] = 84155504849219,
	["fern-a"] = 108099477484943,
	["fern-b"] = 104422984735163,
	["flower-pink-a"] = 129093372830152,
	["flower-white-a"] = 80271967214604,
	["foxglove-a"] = 93390789037988,
	["grass-tuft-a"] = 92699923201286,
	["hazel-a"] = 133026740159167,
	["lily-pads-a"] = 76481261323476,
	["moss-patch-a"] = 91367354310692,
	["oak-a"] = 93750386902869,
	["oak-b"] = 127816647784002,
	["oak-large-a"] = 102541649472448,
	["pebbles-a"] = 120218549216313,
	["reeds-a"] = 135073839870093,
	["rock-boulder-a"] = 81686797221258,
	["rock-chunk-a"] = 120789872498352,
	["rock-group-a"] = 98440846072262,
	["rock-outcrop-a"] = 97100721619286,
	["rock-standing-a"] = 92809241078546,
	["spruce-a"] = 102842833502354,
	["spruce-b"] = 131813423782189,
	["spruce-small-a"] = 89526317735217,
	["tall-grass-a"] = 95382416520857,
	["wildmix-a"] = 91637030121706,
	["wildmix-b"] = 92435161424957,
}

-- generated from the manifest of tools/gen/elfland_pack.py: [module] = { meshes { name, offset xyz }, colliders { kind (0 block, 1 wedge,
-- 2 cylinder), centre xyz, size xyz, yaw, rotX } }, in studs and degrees from the module origin
local KIT = {
	["banner-leaf"] = {
		meshes = {
			{ "elfland_banner_leaf", 0, 9.35, 0 },
		},
		colliders = {
			{ 0, 0, 8.25, 0, 2.8, 16.5, 2.8, 0, 0 },
		},
	},
	["bridge-arched-32"] = {
		meshes = {
			{ "elfland_bridge_arched_32", 0, 4.138, 0 },
		},
		colliders = {
			{ 0, 0, 1.2, 8, 10, 1.6, 16.492, 0, 14.036 },
			{ 0, 0, 1.2, -8, 10, 1.6, 16.492, 0, -14.036 },
		},
	},
	["bridge-portal"] = {
		meshes = {
			{ "elfland_bridge_portal", 0, 10.786, 0 },
			{ "elfland_bridge_portal_Neon", 0, 11.886, 1.05 },
		},
		colliders = {
			{ 0, 0, -0.6, 0, 10, 1.2, 8, 0, 0 },
		},
	},
	["bridge-rope-32"] = {
		meshes = {
			{ "elfland_bridge_rope_32", -0.064, 1.75, 0 },
		},
		colliders = {
			{ 0, 0, -1.5, 8, 8.4, 0.8, 16.151, 0, -7.829 },
			{ 0, 0, -1.5, -8, 8.4, 0.8, 16.151, 0, 7.829 },
		},
	},
	["fairy-ring"] = {
		meshes = {
			{ "elfland_fairy_ring", 0, 2.275, 0 },
			{ "elfland_fairy_ring_Neon", 0, 2.925, 0 },
		},
	},
	["fern-giant"] = {
		meshes = {
			{ "elfland_fern_giant", 0.095, 1.817, -0.429 },
		},
	},
	["lantern-hanging"] = {
		meshes = {
			{ "elfland_lantern_hanging", 0, -4.15, 0 },
			{ "elfland_lantern_hanging_Neon", 0, -4.85, 0 },
		},
	},
	["lantern-post"] = {
		meshes = {
			{ "elfland_lantern_post", 0, 6.75, 0 },
			{ "elfland_lantern_post_Neon", 0, 10.1, 0 },
		},
		colliders = {
			{ 0, 0, 4.2, 0, 2.4, 8.4, 2.4, 0, 0 },
		},
	},
	["moon-shrine"] = {
		meshes = {
			{ "elfland_moon_shrine", 0.017, 3.7, -0.013 },
			{ "elfland_moon_shrine_Neon", 0, 8.15, 0 },
		},
		colliders = {
			{ 2, 0, 1.05, 0, 18.4, 2.1, 18.4, 0, 0 },
			{ 0, 0, 2.35, 0, 4, 4.7, 4, 0, 0 },
		},
	},
	["mushroom-glow-a"] = {
		meshes = {
			{ "elfland_mushroom_glow_a", 0.4, 2.7, 1.3 },
			{ "elfland_mushroom_glow_a_Neon", 0.538, 5.025, 0.837 },
		},
	},
	["platform-deck-16"] = {
		meshes = {
			{ "elfland_platform_deck_16", 0, -3.7, 0 },
		},
		colliders = {
			{ 0, 0, -0.75, 0, 16, 1.5, 16, 0, 0 },
		},
	},
	["platform-railing-16"] = {
		meshes = {
			{ "elfland_platform_railing_16", 0, 2.225, 0 },
		},
	},
	["platform-railing-8"] = {
		meshes = {
			{ "elfland_platform_railing_8", 0, 2.225, 0 },
		},
	},
	["platform-railing-gate"] = {
		meshes = {
			{ "elfland_platform_railing_gate", 0, 5.304, -2.44 },
		},
	},
	["platform-ring-quarter"] = {
		meshes = {
			{ "elfland_platform_ring_quarter", 12.605, 0.491, -12.605 },
		},
		colliders = {
			{ 0, 18.353, -0.75, -4.918, 13, 1.5, 13.2, 15, 0 },
			{ 0, 13.435, -0.75, -13.435, 13, 1.5, 13.2, 45, 0 },
			{ 0, 4.918, -0.75, -18.353, 13, 1.5, 13.2, 75, 0 },
		},
	},
	["root-arch"] = {
		meshes = {
			{ "elfland_root_arch", 0, 13.257, 0 },
		},
		colliders = {
			{ 2, -17, 11, 2.5, 11, 22, 11, 0, 0 },
			{ 2, -17, 11, -2.5, 11, 22, 11, 0, 0 },
			{ 0, -17, 11, 0, 11, 22, 5, 0, 0 },
			{ 2, 17, 11, 2.5, 11, 22, 11, 0, 0 },
			{ 2, 17, 11, -2.5, 11, 22, 11, 0, 0 },
			{ 0, 17, 11, 0, 11, 22, 5, 0, 0 },
		},
	},
	["root-ground-a"] = {
		meshes = {
			{ "elfland_root_ground_a", 0.048, 1.54, 0.358 },
		},
	},
	["root-ground-b"] = {
		meshes = {
			{ "elfland_root_ground_b", -0.13, 1.65, 0.593 },
		},
	},
	["rune-stone"] = {
		meshes = {
			{ "elfland_rune_stone", -0.057, 5.5, 0.791 },
			{ "elfland_rune_stone_Neon", -0.125, 6.5, 1.29 },
		},
		colliders = {
			{ 2, -0.9, 5.5, 0, 3.6, 11, 3.6, 0, 0 },
			{ 2, 0.9, 5.5, 0, 3.6, 11, 3.6, 0, 0 },
			{ 0, 0, 5.5, 0, 1.8, 11, 3.6, 0, 0 },
		},
	},
	["spirit-totem"] = {
		meshes = {
			{ "elfland_spirit_totem", 0, 12.9, 0.025 },
			{ "elfland_spirit_totem_Neon", 0, 10.65, 1.875 },
		},
		colliders = {
			{ 0, 0, 4, 0, 6.8, 8, 6.8, 0, 0 },
		},
	},
	["stair-landing-end"] = {
		meshes = {
			{ "elfland_stair_landing_end", 0, 1.075, 0 },
			{ "elfland_stair_landing_end_Neon", 0, 5.4, -2.5 },
		},
		colliders = {
			{ 0, 0, -3, 0, 11.8, 6, 6.6, 0, 0 },
		},
	},
	["stair-spiral-quarter"] = {
		meshes = {
			{ "elfland_stair_spiral_quarter", 12.605, 5.175, -12.605 },
		},
		colliders = {
			{ 0, 18.909, -0.2, -1.862, 13, 2.4, 4.999, 5.625, 0 },
			{ 0, 18.182, 0.8, -5.515, 13, 2.4, 4.999, 16.875, 0 },
			{ 0, 16.757, 1.8, -8.957, 13, 2.4, 4.999, 28.125, 0 },
			{ 0, 14.687, 2.8, -12.053, 13, 2.4, 4.999, 39.375, 0 },
			{ 0, 12.053, 3.8, -14.687, 13, 2.4, 4.999, 50.625, 0 },
			{ 0, 8.957, 4.8, -16.757, 13, 2.4, 4.999, 61.875, 0 },
			{ 0, 5.515, 5.8, -18.182, 13, 2.4, 4.999, 73.125, 0 },
			{ 0, 1.862, 6.8, -18.909, 13, 2.4, 4.999, 84.375, 0 },
		},
	},
	["stair-straight"] = {
		meshes = {
			{ "elfland_stair_straight", 0, 5.484, -8 },
		},
		colliders = {
			{ 1, 0, 4, -8, 10, 8, 16, 0, 0 },
		},
	},
	["statue-warden"] = {
		meshes = {
			{ "elfland_statue_warden", -1.1, 12.7, -0.061 },
			{ "elfland_statue_warden_Neon", 0, 16.1, 1.265 },
		},
		colliders = {
			{ 0, 0, 1.5, 0, 8, 3, 8, 0, 0 },
			{ 0, 0, 10.5, 0, 6, 15, 4, 0, 0 },
		},
	},
	["tree-crown-blossom"] = {
		meshes = {
			{ "elfland_tree_crown_blossom", -0.261, 16.322, 0.193 },
		},
	},
	["tree-crown-gold"] = {
		meshes = {
			{ "elfland_tree_crown_gold", 0.993, 16.236, 0.571 },
		},
	},
	["tree-crown-green"] = {
		meshes = {
			{ "elfland_tree_crown_green", -1.152, 16.194, -0.312 },
		},
	},
	["tree-crown-lobe-blossom"] = {
		meshes = {
			{ "elfland_tree_crown_lobe_blossom", -0.729, 10.168, -0.132 },
		},
	},
	["tree-crown-lobe-gold"] = {
		meshes = {
			{ "elfland_tree_crown_lobe_gold", -0.134, 10.09, 0.453 },
		},
	},
	["tree-crown-lobe-green"] = {
		meshes = {
			{ "elfland_tree_crown_lobe_green", 0.002, 10.322, -0.382 },
		},
	},
	["tree-fork-top"] = {
		meshes = {
			{ "elfland_tree_fork_top", 0.647, 12.347, -0.64 },
		},
		colliders = {
			{ 2, 0, 12, 0, 30, 24, 30, 0, 0 },
		},
	},
	["tree-limb-b"] = {
		meshes = {
			{ "elfland_tree_limb_b", 24.435, 7.517, -0.004 },
		},
		colliders = {
			{ 0, 22, 6, 0, 44, 12, 10, 0, 0 },
		},
	},
	["tree-root-base"] = {
		meshes = {
			{ "elfland_tree_root_base", -0.408, 11.704, -2.558 },
			{ "elfland_tree_root_base_Neon", 1.988, 7.1, 16.505 },
		},
		colliders = {
			{ 2, 0, 12, 0, 28, 24, 28, 0, 0 },
		},
	},
	["tree-trunk-a"] = {
		meshes = {
			{ "elfland_tree_trunk_a", 0.54, 16, 0.117 },
		},
		colliders = {
			{ 2, 0, 16, 0, 28, 32, 28, 0, 0 },
		},
	},
	["tree-trunk-b"] = {
		meshes = {
			{ "elfland_tree_trunk_b", -0.401, 16, 0.117 },
		},
		colliders = {
			{ 2, 0, 16, 0, 28, 32, 28, 0, 0 },
		},
	},
	["vine-hanging"] = {
		meshes = {
			{ "elfland_vine_hanging", -0.018, 12.308, -0.038 },
		},
	},
	["walkway-straight-16"] = {
		meshes = {
			{ "elfland_walkway_straight_16", 0, 0.925, 0 },
		},
		colliders = {
			{ 0, 0, -0.6, 0, 10, 1.2, 16, 0, 0 },
		},
	},
}

-- layout --------------------------------------------------------------------------------------------------------------
local X0, X1, Z0, Z1, Y0, Y1 = -220, 220, -260, 160, -20, 100
-- Z1 stays the end of the glade (cliffs, forest and their random sequence depend on it); the shrine station lies beyond
local BOX_Z1 = 240
local WATER = -1.4
local PATH = { { 2, 64 }, { -2, 40 }, { 0, 20 }, { 0, 0 }, { 3, -16 }, { 9, -36 } }
local SIDE_PATH = { { 2, -30 }, { -8, -46 }, { -13, -66 }, { -17, -88 } }
local FAR_PATH = { { -50, -88 }, { -62, -89 }, { -78, -92 }, { -96, -92 }, { -110, -91 }, { -126, -92 } }
-- second clearing: middle and radius, pool with ring path, pond below its waterfall
local MOON = { x = -150, z = -92, r = 37 }
local POOL = { x = -144, z = -92, r = 12.5, ring = 19 }
local POND = { x = -173, z = -69, r = 9 }
-- x, z, half width
local STREAM = {
	{ -48, -141, 9 },
	{ -44, -118, 8 },
	{ -34, -88, 9 },
	{ -31, -62, 11 },
	{ -34, -36, 15 },
	{ -39, -8, 11 },
	{ -36, 20, 10 },
	{ -58, 60, 9 },
	{ -100, 110, 9 },
}
-- terrace streams: points and water level
local UPPER = {
	{ level = 14.6, floor = 11, points = { { -110, -52, 4 }, { -80, -44, 4 }, { -50, -40, 4 } } },
	{ level = 32.6, floor = 29, points = { { -30, -190, 6 }, { -40, -165, 6 }, { -47, -134, 6 } } },
	{ level = 58.6, floor = 55, points = { { -10, -258, 5 }, { -22, -215, 5 }, { -28, -176, 5 } } },
	{ level = 34.6, floor = 31, points = { { -216, -34, 4 }, { -197, -46, 4 }, { -179, -63, 4 } } },
}
-- lip x, z, y; foot x, z, y; width
local FALLS = {
	{ -51, -40, 14.6, -47, -39.4, WATER, 8 },
	{ -46.6, -139, 32.6, -45.6, -134, WATER, 12 },
	{ -28.5, -181, 58.6, -29, -176, 32.6, 10 },
	{ -179.2, -62.8, 34.6, -174.6, -67.4, WATER, 9 },
}
local HERO = { x = 25, z = -74, y = 0, facing = 249 }

local rng = Random.new(20261229)
local function r(a, b)
	return rng:NextNumber(a, b)
end
local function pick(list)
	return list[rng:NextInteger(1, #list)]
end
local function smooth(a, b, v)
	local t = math.clamp((v - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end
local function noise(x, z)
	return math.noise(x + 0.37, z + 0.71, 4.3)
end

-- distance to a polyline and the interpolated third value there
local function along(points, x, z)
	local best, third = math.huge, 0
	for k = 1, #points - 1 do
		local a, b = points[k], points[k + 1]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local t = math.clamp(((x - a[1]) * dx + (z - a[2]) * dz) / (dx * dx + dz * dz), 0, 1)
		local d = math.sqrt((a[1] + t * dx - x) ^ 2 + (a[2] + t * dz - z) ^ 2)
		if d < best then
			best, third = d, (a[3] or 0) + t * ((b[3] or 0) - (a[3] or 0))
		end
	end
	return best, third
end

local function away(spot, x, z)
	return math.sqrt((x - spot.x) ^ 2 + (z - spot.z) ^ 2)
end

local function pathDistance(x, z)
	return math.min(
		(along(PATH, x, z)) - 9,
		(along(SIDE_PATH, x, z)) - 4.5,
		(along(FAR_PATH, x, z)) - 4.5,
		math.abs(away(POOL, x, z) - POOL.ring) - 3
	)
end
-- the same with the whole second clearing, for forest and cliffs
local function openDistance(x, z)
	return math.min(pathDistance(x, z), away(MOON, x, z) - MOON.r + 3)
end
-- 0 at the bank line, negative in the water
local function streamDistance(x, z)
	local d, w = along(STREAM, x, z)
	return d - w
end

-- ground height, water level (or nil)
local function shape(x, z)
	local flat = math.clamp(pathDistance(x, z) / 14, 0, 1)
	local h = (noise(x / 38, z / 38) * 2.2 + 0.3)
		* flat
		* smooth(30, 60, math.sqrt((x - HERO.x) ^ 2 + (z - HERO.z) ^ 2))
	h += smooth(62, 170, x + noise(z / 40, 3) * 12) * 34
	h += smooth(50, 150, z + noise(x / 40, 9) * 10) * 30
	local edge1 = -53 + noise(z / 17, 1) * 7 - 34 * smooth(2, 40, z)
	local t1 = smooth(0, 5, edge1 - x) * (1 - smooth(60, 110, z))
	h = math.max(h, 16 * t1 + smooth(-85, -190, x) * 26)
	local fade = 1 - smooth(8, 70, x + noise(z / 20, 5) * 8)
	local edge2 = -136 + noise(x / 19, 2) * 8
	h = math.max(h, 34 * smooth(0, 5, edge2 - z) * fade)
	local edge3 = -178 + noise(x / 23, 7) * 9
	h = math.max(h, 60 * smooth(0, 6, edge3 - z) * (1 - smooth(-6, 46, x)) * smooth(-70, -52, x))
	h = math.max(h, smooth(-110, -230, z) * 46)
	-- a gap in the left terrace for the path behind the bridge
	h *= smooth(6, 13, (along(FAR_PATH, x, z))) * smooth(MOON.r, MOON.r + 7, away(MOON, x, z))
	local level
	local pool, pond = away(POOL, x, z), away(POND, x, z)
	if pool < POOL.r + 2 then
		h = -9 * (1 - smooth(POOL.r - 4, POOL.r + 1, pool))
		level = if pool < POOL.r + 1 then 0.6 else nil
	elseif pond < POND.r * 1.25 then
		h += (-6 - h) * (1 - smooth(0.6, 1.25, pond / POND.r))
		level = WATER
	end
	local d, w = along(STREAM, x, z)
	local carve = 1 - smooth(0.72, 1.12, d / w)
	if carve > 0 and d < w * 1.12 then
		h += (-7 - h) * carve
		level = WATER
	end
	for _, s in UPPER do
		local du, wu = along(s.points, x, z)
		if h > s.floor - 1 and h < s.level + 14 and du < wu * 1.3 then
			h += (s.floor - h) * (1 - smooth(0.6, 1.3, du / wu))
			level = s.level
		end
	end
	return h, level
end

-- instances -----------------------------------------------------------------------------------------------------------
local function make(class, props, parent)
	local inst = Instance.new(class)
	for key, value in props do
		inst[key] = value
	end
	inst.Parent = parent
	return inst
end
local function part(props, parent)
	local p = Instance.new(props.Class or "Part")
	props.Class = nil
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		p[key] = value
	end
	p.Parent = parent
	return p
end

local function fetch(id)
	local ok, result = pcall(AssetService.LoadAssetAsync, AssetService, id)
	if not ok then
		result = InsertService:LoadAsset(id)
	end
	return result
end

-- tints on top of the vertex colours of single plants
local TINT = {
	["elf-petal-litter-a"] = Color3.fromRGB(255, 150, 196),
	["lily-pads-a"] = Color3.fromRGB(206, 222, 210),
	["rock-boulder-a"] = Color3.fromRGB(226, 220, 232),
}

local function keep(mesh, name, parent)
	local t = mesh:Clone()
	t:ClearAllChildren()
	t.Name = name
	t.Color = TINT[name] or Color3.new(1, 1, 1)
	t.Anchored = true
	t.CanCollide = false
	t.CanTouch = false
	t.CanQuery = false
	if name:sub(-5) == "_Neon" then
		t.Material = Enum.Material.Neon
	end
	t.Parent = parent
end

-- Loads what is missing in the template folder.
local function templates()
	local folder = ServerStorage:FindFirstChild(TEMPLATES)
		or make("Folder", { Name = TEMPLATES }, ServerStorage)
	local wanted = {}
	for _, module in KIT do
		for _, mesh in module.meshes do
			if not folder:FindFirstChild(mesh[1]) then
				wanted[mesh[1]] = true
			end
		end
	end
	if next(wanted) then
		local pack = fetch(PACK)
		for _, d in pack:GetDescendants() do
			if d:IsA("MeshPart") and wanted[d.Name] then
				keep(d, d.Name, folder)
				wanted[d.Name] = nil
			end
		end
		pack:Destroy()
		assert(next(wanted) == nil, "missing in the pack: " .. tostring((next(wanted))))
	end
	for name, id in TOYS do
		if not folder:FindFirstChild(name) then
			local model = fetch(id)
			local mesh = assert(model:FindFirstChildWhichIsA("MeshPart", true), "no mesh in " .. name)
			keep(mesh, name, folder)
			model:Destroy()
		end
	end
	return folder
end

local ctx

-- tints on top of the vertex colours: decks and stairs read as warm wood, bark as brown
local WOOD, BARK = Color3.fromRGB(180, 152, 132), Color3.fromRGB(214, 200, 190)
local function tint(name)
	if name:find("^stair") or name:find("^platform") or name:find("^walkway") then
		return WOOD
	elseif name:find("trunk") or name:find("fork") or name:find("limb") or name:find("root") then
		return BARK
	end
	return Color3.fromRGB(240, 234, 228)
end

local GROUND = RaycastParams.new()
GROUND.FilterType = Enum.RaycastFilterType.Include
GROUND.IgnoreWater = true

-- height above the origin
local function ground(x, z)
	local o = ctx.origin
	local hit = workspace:Raycast(o + Vector3.new(x, 300, z), Vector3.new(0, -500, 0), GROUND)
	return if hit then hit.Position.Y - o.Y else (shape(x, z))
end

local function kit(name, x, y, z, yaw, parent)
	local module = KIT[name]
	local frame = CFrame.new(ctx.origin + Vector3.new(x, y, z)) * CFrame.Angles(0, math.rad(yaw), 0)
	local parts = {}
	for _, mesh in module.meshes do
		local p = ctx.templates[mesh[1]]:Clone()
		-- loaded pack meshes stand turned by 180 degrees
		p.CFrame = frame * CFrame.new(mesh[2], mesh[3], mesh[4]) * CFrame.Angles(0, math.pi, 0)
		p.Color = tint(name)
		p.Parent = parent
		table.insert(parts, p)
	end
	for _, c in module.colliders or {} do
		local cf = frame
			* CFrame.new(c[2], c[3], c[4])
			* CFrame.Angles(0, math.rad(c[8]), 0)
			* CFrame.Angles(math.rad(c[9]), 0, 0)
		local size = Vector3.new(c[5], c[6], c[7])
		if c[1] == 1 then
			cf *= CFrame.Angles(0, math.pi, 0)
		elseif c[1] == 2 then
			cf *= CFrame.Angles(0, 0, math.pi / 2)
			size = Vector3.new(size.Y, size.X, size.X)
		end
		local p = part({
			Class = if c[1] == 1 then "WedgePart" else "Part",
			Name = "COL " .. name,
			Size = size,
			CFrame = cf,
			Transparency = 1,
			CastShadow = false,
		}, ctx.colliders)
		if c[1] == 2 then
			p.Shape = Enum.PartType.Cylinder
		end
	end
	return parts
end

-- o: y (else the ground), sink, sx, sy, sz (factors on top of scale), solid, trunk (collider radius), tilt
local function toy(name, x, z, scale, yaw, parent, o)
	o = o or {}
	local p = ctx.templates[name]:Clone()
	local size = p.Size * scale * Vector3.new(o.sx or 1, o.sy or 1, o.sz or 1)
	local y = (o.y or ground(x, z)) - (o.sink or 0.15)
	p.Size = size
	p.CFrame = CFrame.new(ctx.origin + Vector3.new(x, y + size.Y / 2, z))
		* CFrame.Angles(0, math.rad(yaw), 0)
		* CFrame.Angles(math.rad(o.tilt or 0), 0, 0)
	p.CanCollide = o.solid == true
	if o.shadow == false then
		p.CastShadow = false
	end
	p.Parent = parent
	if o.trunk then
		part({
			Name = "COL trunk",
			Size = Vector3.new(o.trunk * 2, 14, o.trunk * 2),
			CFrame = CFrame.new(ctx.origin + Vector3.new(x, y + 7, z)),
			Transparency = 1,
			CastShadow = false,
		}, ctx.colliders)
	end
	return p
end

local function folder(name)
	return make("Folder", { Name = name }, ctx.model)
end

-- terrain -------------------------------------------------------------------------------------------------------------
local function boxCorner(o)
	return Vector3int16.new((o.X + X0) / 4, (o.Y + Y0) / 4, (o.Z + Z0) / 4)
end

local function boxSize()
	return Vector3.new((X1 - X0) / 4, (Y1 - Y0) / 4, (BOX_Z1 - Z0) / 4)
end

-- A copy from another origin or of another box must never be pasted back here, nor be reused for this box.
local function checkBackup(o)
	local old = ServerStorage:FindFirstChild(BACKUP)
	local c = boxCorner(o)
	if
		old
		and (
			old:GetAttribute("corner") ~= Vector3.new(c.X, c.Y, c.Z)
			or old:GetAttribute("size") ~= boxSize()
		)
	then
		error(
			string.format(
				"%s belongs to corner %s size %s (cells), this build needs %d, %d, %d size %s: run remove first. Nothing was changed.",
				BACKUP,
				tostring(old:GetAttribute("corner")),
				tostring(old:GetAttribute("size")),
				c.X,
				c.Y,
				c.Z,
				tostring(boxSize())
			),
			0
		)
	end
end

local function backup()
	local o = ctx.origin
	if not ServerStorage:FindFirstChild(BACKUP) then
		local corner = boxCorner(o)
		local far = Vector3int16.new((o.X + X1) / 4 - 1, (o.Y + Y1) / 4 - 1, (o.Z + BOX_Z1) / 4 - 1)
		local old = workspace.Terrain:CopyRegion(Region3int16.new(corner, far))
		old.Name = BACKUP
		old:SetAttribute("corner", Vector3.new(corner.X, corner.Y, corner.Z))
		old:SetAttribute("size", boxSize())
		old.Parent = ServerStorage
	end
end

-- writes the ground of the rectangle from the height function
local function paint(xa, xb, za, zb, height)
	local o, t = ctx.origin, workspace.Terrain
	local ny = (Y1 - Y0) / 4
	for bx = xa, xb - 1, 40 do
		local width = math.min(40, xb - bx)
		local nx, nz = width / 4, (zb - za) / 4
		local mat, solid, liquid = {}, {}, {}
		local h, level = {}, {}
		for i = 0, nx + 1 do
			h[i], level[i] = {}, {}
			for k = 0, nz + 1 do
				h[i][k], level[i][k] = height(bx + i * 4 - 2, za + k * 4 - 2)
			end
		end
		for i = 1, nx do
			mat[i], solid[i], liquid[i] = {}, {}, {}
			for j = 1, ny do
				local mj, sj, lj = {}, {}, {}
				local bottom = Y0 + (j - 1) * 4
				for k = 1, nz do
					-- a full voxel shows its surface half a voxel above its top
					local top = h[i][k] - 2
					local steep =
						math.max(math.abs(h[i + 1][k] - h[i - 1][k]), math.abs(h[i][k + 1] - h[i][k - 1]))
					local occ = math.clamp((top - bottom) / 4, 0, 1)
					local wet = level[i][k]
					sj[k] = occ
					if occ <= 0 then
						mj[k] = Enum.Material.Air
					elseif wet and top + 2 < wet + 0.6 then
						mj[k] = Enum.Material.Sand
					elseif steep > 11 or top - bottom > 8 then
						mj[k] = Enum.Material.Concrete
					else
						mj[k] = Enum.Material.Grass
					end
					lj[k] = if wet and occ < 1 then math.clamp((wet - bottom) / 4, 0, 1) else 0
				end
				mat[i][j], solid[i][j], liquid[i][j] = mj, sj, lj
			end
		end
		local region = Region3.new(o + Vector3.new(bx, Y0, za), o + Vector3.new(bx + width, Y1, zb))
		t:WriteVoxelChannels(
			region,
			4,
			{ SolidMaterial = mat, SolidOccupancy = solid, LiquidOccupancy = liquid }
		)
		task.wait()
	end
end

-- flagstones ----------------------------------------------------------------------------------------------------------
local STONE = {
	Color3.fromRGB(150, 145, 160),
	Color3.fromRGB(138, 133, 150),
	Color3.fromRGB(160, 154, 166),
	Color3.fromRGB(130, 126, 144),
	Color3.fromRGB(156, 147, 156),
}

-- even samples of a smooth curve through the points
local function curve(points)
	local out = {}
	for k = 1, #points - 1 do
		local a, b = points[math.max(k - 1, 1)], points[k]
		local c, d = points[k + 1], points[math.min(k + 2, #points)]
		for t = 0, 0.98, 0.02 do
			local function axis(i)
				return 0.5
					* (
						2 * b[i]
						+ (c[i] - a[i]) * t
						+ (2 * a[i] - 5 * b[i] + 4 * c[i] - d[i]) * t * t
						+ (3 * b[i] - a[i] - 3 * c[i] + d[i]) * t ^ 3
					)
			end
			table.insert(out, Vector3.new(axis(1), 0, axis(2)))
		end
	end
	table.insert(out, Vector3.new(points[#points][1], 0, points[#points][2]))
	return out
end

local function flagstones(points, width, parent)
	local line = curve(points)
	local at, walked, row = 1, 0, r(3.4, 4.6)
	local travelled = 0
	while at < #line do
		-- one row of stones, centred row / 2 further on
		local from = line[at]
		while at < #line and walked < row do
			walked += (line[at + 1] - line[at]).Magnitude
			at += 1
		end
		local to = line[at]
		if (to - from).Magnitude < 1 then
			break
		end
		local ahead = (to - from).Unit
		local frame = CFrame.lookAt((from + to) / 2, (from + to) / 2 + ahead)
		local w = width + r(-1.6, 1.6)
		local x = -w / 2 + r(-1.4, 0.8)
		part({
			Name = "Joint",
			Size = Vector3.new(w - 2.4, 0.5, row + 0.5),
			CFrame = ctx.at * frame * CFrame.new(0, 0.02, 0),
			Color = Color3.fromRGB(88, 84, 98),
			Material = Enum.Material.Slate,
			CastShadow = false,
		}, parent)
		while x < w / 2 - 1 do
			local long = math.min(r(3.6, 7.4), w / 2 + 1.2 - x)
			if w / 2 - (x + long) < 2 then
				long = w / 2 + r(-0.6, 1) - x
			end
			if long > 1.2 then
				local turn =
					CFrame.Angles(math.rad(r(-0.5, 0.5)), math.rad(r(-1.4, 1.4)), math.rad(r(-0.5, 0.5)))
				part({
					Name = "Flagstone",
					Size = Vector3.new(long - 0.34, 0.9, row - 0.34),
					CFrame = ctx.at * frame * CFrame.new(x + long / 2, r(-0.02, 0.1), r(-0.08, 0.08)) * turn,
					Color = pick(STONE):Lerp(Color3.new(1, 1, 1), r(0, 0.08)),
					Material = Enum.Material.Concrete,
				}, parent)
			end
			x += long
		end
		travelled += row
		walked, row = 0, r(3.4, 4.8)
	end
end

-- giant trees ---------------------------------------------------------------------------------------------------------
-- A soft halo that breathes: large, faint, additive particles that stay in place.
local function glow(at, colour, size, clear)
	make("ParticleEmitter", {
		Name = "Glow",
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(colour),
		Size = NumberSequence.new(size * 0.8, size),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, clear),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Lifetime = NumberRange.new(2.4, 3.2),
		Rate = 1.6,
		Speed = NumberRange.new(0),
		Rotation = NumberRange.new(0, 360),
		LightEmission = 1,
		LightInfluence = 0,
		ZOffset = 0.6,
		LockedToPart = true,
	}, at)
end

-- Glass with a bright core inside instead of one flat glowing block.
local function lanternLight(parts, range)
	for _, p in parts do
		if p.Name:sub(-5) == "_Neon" then
			p.Material = Enum.Material.Glass
			p.Color = Color3.fromRGB(255, 178, 84)
			p.Transparency = 0.35
			local core = p.Size
			local flame = part({
				Name = "Flame",
				Size = Vector3.new(core.X * 0.45, core.Y * 0.6, core.Z * 0.45),
				CFrame = p.CFrame,
				Color = Color3.fromRGB(255, 214, 140),
				Material = Enum.Material.Neon,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				CastShadow = false,
			}, p.Parent)
			make("PointLight", {
				Color = Color3.fromRGB(255, 170, 86),
				Brightness = 0.32,
				Range = range or 16,
				Shadows = false,
			}, flame)
			glow(flame, Color3.fromRGB(255, 176, 92), 5.5, 0.55)
		end
	end
end

-- polar place around a tree; angle counter clockwise from +X seen from above
local function polar(tree, angle, radius)
	local a = math.rad(angle)
	return tree.x + radius * math.cos(a), tree.z - radius * math.sin(a)
end

-- spec: x, z, y, facing (angle of the open quarter), foot, trunks, crown, helix { { "stair" | "ring", quarter, height } }, limbs
local function giant(name, spec)
	local f = folder(name)
	local x, z, y, yaw = spec.x, spec.z, spec.y, spec.facing - 45
	local top = y
	if spec.foot then
		kit("tree-root-base", x, top, z, spec.foot, f)
		top += 24
	end
	for k = 1, spec.trunks do
		kit(if k % 2 == 1 then "tree-trunk-a" else "tree-trunk-b", x, top, z, yaw, f)
		top += 32
	end
	kit("tree-fork-top", x, top, z, yaw, f)
	kit(spec.crown, x, top + 24, z, yaw + 20, f)
	for _, item in spec.helix do
		kit(
			if item[1] == "stair" then "stair-spiral-quarter" else "platform-ring-quarter",
			x,
			y + item[3],
			z,
			yaw + 90 * item[2],
			f
		)
		if item[1] == "ring" then
			local middle = yaw + 90 * item[2] + 45
			if item[4] ~= "open" then
				local rx, rz = polar(spec, middle, 23.6)
				kit("platform-railing-16", rx, y + item[3], rz, middle + 90, f)
			end
			for _, off in { -31, 31 } do
				local lx, lz = polar(spec, middle + off, 23.6)
				lanternLight(kit("lantern-post", lx, y + item[3], lz, 0, f), 20)
			end
		end
	end
	for _, limb in spec.limbs do
		kit("tree-limb-b", x, y + limb[1], z, limb[2], f)
		local lx, lz = polar(spec, limb[2], 44)
		for _, p in kit(limb[3], lx, y + limb[1] + 17.8, lz, limb[2] * 7 % 360, f) do
			table.insert(ctx.lobes, p)
		end
	end
	return f
end

-- water and light -----------------------------------------------------------------------------------------------------
local function beam(props, a, b, parent)
	local base = {
		Attachment0 = a,
		Attachment1 = b,
		FaceCamera = false,
		Segments = 16,
		LightInfluence = 0.6,
		LightEmission = 0.15,
	}
	for key, value in props do
		base[key] = value
	end
	return make("Beam", base, parent)
end

local function fall(spec, parent)
	local lip = ctx.origin + Vector3.new(spec[1], spec[3] + 0.3, spec[2])
	local foot = ctx.origin + Vector3.new(spec[4], spec[6] - 0.4, spec[5])
	local width = spec[7]
	local out = Vector3.new(foot.X - lip.X, 0, foot.Z - lip.Z).Unit
	local drop = lip.Y - foot.Y
	local holder = part({
		Name = "Waterfall",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(lip),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	}, parent)
	local up = Vector3.yAxis
	local side = out:Cross(up)
	local function pair(forward, shift, narrow)
		local a = make("Attachment", {}, holder)
		local b = make("Attachment", {}, holder)
		a.WorldCFrame =
			CFrame.fromMatrix(lip - out * 1.5 + out * forward + side * shift, out, side, out:Cross(side))
		b.WorldCFrame =
			CFrame.fromMatrix(foot + out * forward + side * shift * 1.1, -up, side, (-up):Cross(side))
		return a, b, narrow
	end
	local curveOut, curveIn = 2.6, drop * 0.7
	local function sheet(forward, shift, wide, props)
		local a, b = pair(forward, shift)
		props.Width0, props.Width1 = wide, wide * 1.12
		props.CurveSize0, props.CurveSize1 = curveOut, curveIn
		return beam(props, a, b, holder)
	end
	sheet(0, 0, width, {
		Color = ColorSequence.new(Color3.fromRGB(112, 188, 232), Color3.fromRGB(70, 150, 212)),
		Transparency = NumberSequence.new(0.12),
	})
	sheet(0.35, 0, width, {
		Texture = STREAKS,
		TextureMode = Enum.TextureMode.Wrap,
		TextureLength = 14,
		TextureSpeed = 0.9,
		Color = ColorSequence.new(Color3.new(1, 1, 1)),
		Transparency = NumberSequence.new(0.45),
		LightEmission = 0,
	})
	for _ = 1, math.floor(width / 2.4) do
		local wide = r(0.5, 1.3)
		sheet(r(0.5, 0.9), r(-width / 2 + 0.8, width / 2 - 0.8), wide, {
			Color = ColorSequence.new(Color3.fromRGB(206, 234, 248)),
			Transparency = NumberSequence.new(r(0.15, 0.45)),
		})
	end
	local spray = part({
		Name = "Spray",
		Size = Vector3.new(width * 1.1, 1, 4),
		CFrame = CFrame.lookAt(foot + out * 0.6 + up * 0.9, foot + out * 3 + up * 0.9),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	}, parent)
	make("ParticleEmitter", {
		Name = "Foam",
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(244, 251, 255)),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 3) }),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Lifetime = NumberRange.new(0.8, 1.6),
		Rate = 5 * width,
		Speed = NumberRange.new(1.5, 4),
		SpreadAngle = Vector2.new(50, 50),
		EmissionDirection = Enum.NormalId.Top,
		LightInfluence = 0.7,
	}, spray)
end

local function petals(x, y, z, size, rate, parent)
	local box = part({
		Name = "Petals",
		Size = size,
		CFrame = CFrame.new(ctx.origin + Vector3.new(x, y, z)),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	}, parent)
	make("ParticleEmitter", {
		Texture = PETAL,
		Color = ColorSequence.new(Color3.fromRGB(255, 176, 214)),
		Size = NumberSequence.new(0.42),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.08, 0),
			NumberSequenceKeypoint.new(0.9, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Lifetime = NumberRange.new(7, 11),
		Rate = rate,
		Speed = NumberRange.new(1, 2.4),
		EmissionDirection = Enum.NormalId.Bottom,
		SpreadAngle = Vector2.new(35, 35),
		Acceleration = Vector3.new(0.5, -0.12, 0.25),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-90, 90),
		LightEmission = 0.1,
		LightInfluence = 0.8,
	}, box)
end

-- a soft light shaft through the canopy
local function shaft(from, to, w0, w1, parent, colour)
	local holder = part({
		Name = "LightShaft",
		Size = Vector3.new(1, 1, 1),
		CFrame = CFrame.new(ctx.origin + from),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	}, parent)
	local a, b = make("Attachment", {}, holder), make("Attachment", {}, holder)
	a.WorldPosition, b.WorldPosition = ctx.origin + from, ctx.origin + to
	-- several faint beams of falling width add up to a shaft without hard edges
	for k = 1, 7 do
		local wide = 1.5 * (1 - (k - 1) / 7) ^ 0.8
		beam({
			FaceCamera = true,
			Width0 = w0 * wide,
			Width1 = w1 * wide,
			Segments = 4,
			Color = ColorSequence.new(colour or Color3.fromRGB(255, 238, 184)),
			LightEmission = 1,
			LightInfluence = 0,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.2, 0.972),
				NumberSequenceKeypoint.new(0.65, 0.982),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, a, b, holder)
	end
end

-- dressing ------------------------------------------------------------------------------------------------------------
local function treeDistance(x, z)
	local best = math.huge
	for _, t in ctx.trees do
		best = math.min(best, math.sqrt((x - t.x) ^ 2 + (z - t.z) ^ 2))
	end
	return best
end

-- Block rocks in front of every steep terrain step.
local function cliffs()
	local f = folder("Cliffs")
	local n = 0
	for x = X0 + 12, X1 - 12, 5.5 do
		for z = Z0 + 12, Z1 - 12, 5.5 do
			local px, pz = x + r(-1.5, 1.5), z + r(-1.5, 1.5)
			local h, level = shape(px, pz)
			local low, high = h, h
			local moon = away(MOON, px, pz)
			local reach = if moon < MOON.r + 14 then 7.5 else 4.5
			for a = 0, 315, 45 do
				local v = shape(px + reach * math.cos(math.rad(a)), pz + reach * math.sin(math.rad(a)))
				low, high = math.min(low, v), math.max(high, v)
			end
			if moon < MOON.r + 9 then
				low = -2
			end
			local wet = level and h < level + 1
			if
				high - low > 8
				and not wet
				and pathDistance(px, pz) > 7
				and moon > MOON.r + 1
				and away({ x = -178, z = -64 }, px, pz) > 8
				and treeDistance(px, pz) > 30
			then
				local tall = (high - low) * r(0.8, 1.04) + 2
				local name = if rng:NextNumber() < 0.6 then "rock-standing-a" else "rock-boulder-a"
				local size = ctx.templates[name].Size
				local wide = r(9, 14)
				toy(name, px, pz, 1, rng:NextInteger(0, 3) * 90 + r(-14, 14), f, {
					y = low - 1,
					sink = 0,
					sx = wide / size.X,
					sy = tall / size.Y,
					sz = r(9, 13) / size.Z,
					solid = true,
				})
				n += 1
				if rng:NextNumber() < 0.35 then
					toy(
						pick({ "bush-a", "fern-a", "bush-flowering-a", "hazel-a" }),
						px + r(-3, 3),
						pz + r(-3, 3),
						r(0.9, 1.4),
						r(0, 360),
						f,
						{ y = low + tall - 1.6 }
					)
				end
			end
		end
		task.wait()
	end
	return n
end

local function forest()
	local f = folder("Forest")
	local n = 0
	local tall =
		{ "spruce-a", "spruce-a", "spruce-b", "oak-a", "oak-b", "birch-a", "spruce-a", "oak-large-a" }
	local close = { "spruce-a", "spruce-b", "birch-a", "spruce-a", "oak-b" }
	for gx = X0 + 6, X1 - 6, 10.5 do
		for gz = Z0 + 6, Z1 - 6, 10.5 do
			local x, z = gx + r(-3.6, 3.6), gz + r(-3.6, 3.6)
			local h, level = shape(x, z)
			local open = x > -58 and x < 58 and z > -140 and z < 34
			local terrace = x < 30 and z < -134 and z > -205 and x > -110
			local chance = if open
				then 0
				elseif terrace then 0.12
				elseif x < -53 and x > -80 and z > -110 and z < 20 then 0.3
				else 1
			local near = treeDistance(x, z)
			local slope = math.abs(shape(x + 3, z) - h) + math.abs(shape(x, z + 3) - h)
			if
				rng:NextNumber() < chance
				and not level
				and near > 32
				and slope < 7
				and openDistance(x, z) > 9
				and streamDistance(x, z) > 5
			then
				local name = pick(if x > -100 and x < 90 and z > -200 and z < 70 then close else tall)
				if terrace then
					name = "spruce-small-a"
				end
				local scale = r(1, 1.5) * (if name == "oak-large-a" then 0.85 else 1)
				toy(name, x, z, scale, r(0, 360), f, { sink = 0.6, trunk = 1.4 })
				n += 1
				if rng:NextNumber() < 0.45 then
					local ux, uz = x + r(-5, 5), z + r(-5, 5)
					if openDistance(ux, uz) > 4 and streamDistance(ux, uz) > 2 then
						toy(
							pick({
								"bush-a",
								"hazel-a",
								"fern-a",
								"spruce-small-a",
								"elf-bush-a",
								"bush-flowering-a",
							}),
							ux,
							uz,
							r(1, 1.6),
							r(0, 360),
							f
						)
					end
				end
			end
		end
		task.wait()
	end
	return n
end

local function meadow()
	local f = folder("Plants")
	local n = 0
	local function put(name, x, z, scale, o)
		toy(name, x, z, scale, r(0, 360), f, o)
		n += 1
	end
	-- path edges: dense and mixed, so that the stones do not end on bare grass
	for _, way in { { PATH, 9.6 }, { SIDE_PATH, 5 }, { FAR_PATH, 5 } } do
		local line = curve(way[1])
		for k = 3, #line - 2, 3 do
			local ahead = (line[k + 1] - line[k - 1]).Unit
			local side = Vector3.new(-ahead.Z, 0, ahead.X)
			for _, s in { -1, 1 } do
				local at = line[k] + side * s * (way[2] + r(0.2, 2.2))
				if
					pathDistance(at.X, at.Z) > -0.2
					and streamDistance(at.X, at.Z) > 1
					and treeDistance(at.X, at.Z) > 27
				then
					local dice = rng:NextNumber()
					if dice < 0.5 then
						put("grass-tuft-a", at.X, at.Z, r(1, 1.9))
					elseif dice < 0.62 then
						put("flower-pink-a", at.X, at.Z, r(1.1, 1.6))
					elseif dice < 0.72 then
						put("flower-white-a", at.X, at.Z, r(1.1, 1.6))
					elseif dice < 0.8 then
						put("fern-b", at.X, at.Z, r(0.6, 0.9))
					elseif dice < 0.86 then
						put("rock-group-a", at.X, at.Z, r(0.8, 1.4))
					elseif dice < 0.92 then
						put("daisy-a", at.X, at.Z, r(1, 1.5))
					end
				end
			end
		end
	end
	-- glade floor
	for _ = 1, 900 do
		local x, z = r(-70, 62), r(-138, 60)
		local h, level = shape(x, z)
		local d = streamDistance(x, z)
		if not level and pathDistance(x, z) > 1.5 and d > 1.5 and treeDistance(x, z) > 14 and h < 24 then
			local dice = rng:NextNumber()
			if dice < 0.48 then
				put("grass-tuft-a", x, z, r(1.1, 2.2))
			elseif dice < 0.56 then
				put("clover-a", x, z, r(0.7, 1.1))
			elseif dice < 0.63 then
				put(pick({ "wildmix-a", "wildmix-b" }), x, z, r(0.7, 1))
			elseif dice < 0.72 then
				put("flower-pink-a", x, z, r(1.2, 1.8))
			elseif dice < 0.78 then
				put("elf-flower-a", x, z, r(1, 1.6))
			elseif dice < 0.84 then
				put(pick({ "fern-a", "fern-b" }), x, z, r(0.7, 1.1))
			elseif dice < 0.88 then
				put("moss-patch-a", x, z, r(0.6, 1), { sink = 0.3 })
			elseif dice < 0.92 then
				put(pick({ "bush-a", "bush-flowering-a" }), x, z, r(0.7, 1.1))
			elseif dice < 0.95 then
				put("foxglove-a", x, z, r(0.7, 1))
			else
				put("elf-petal-litter-a", x, z, r(0.8, 1.2), { sink = 0.02, shadow = false })
			end
		end
	end
	-- banks: rocks, reeds and tufts close the water edge
	for k = 1, #STREAM - 2 do
		local a, b = STREAM[k], STREAM[k + 1]
		local length = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
		local nx, nz = -(b[2] - a[2]) / length, (b[1] - a[1]) / length
		for s = 0, length, 3.4 do
			local t = s / length
			local w = a[3] + (b[3] - a[3]) * t
			for _, side in { -1, 1 } do
				local off = w + r(-1.6, 1.4)
				local x, z =
					a[1] + (b[1] - a[1]) * t + nx * side * off, a[2] + (b[2] - a[2]) * t + nz * side * off
				if pathDistance(x, z) > 2 and (shape(x, z)) < 7 then
					local dice = rng:NextNumber()
					if dice < 0.42 then
						local name =
							pick({ "rock-boulder-a", "rock-outcrop-a", "rock-chunk-a", "rock-standing-a" })
						put(name, x, z, r(0.55, 1.15), { y = WATER - 1.4, sink = 0, solid = true })
					elseif dice < 0.6 then
						put(pick({ "reeds-a", "cattails-a" }), x, z, r(0.7, 1), { sink = 0.6 })
					elseif dice < 0.85 then
						put("grass-tuft-a", x, z, r(1.6, 2.6))
					else
						put("fern-a", x, z, r(0.8, 1.1))
					end
				end
			end
		end
	end
	for _, spot in
		{
			{ -30, -48, 1 },
			{ -39, -30, 1.1 },
			{ -28, -20, 0.8 },
			{ -37, -4, 0.9 },
			{ -31, -72, 0.7 },
			{ -26, -38, 0.6 },
		}
	do
		put("lily-pads-a", spot[1], spot[2], spot[3], { y = WATER, sink = 0.15 })
	end
	return n
end

-- Balls covered with patches of loose petals, plus some single blossoms. balls { centre, radius }; what would sit inside a
-- neighbour ball is left out. look: core and petal colours
local PINK = {
	core = Color3.fromRGB(206, 112, 160),
	Color3.fromRGB(255, 142, 178),
	Color3.fromRGB(250, 126, 168),
	Color3.fromRGB(255, 162, 192),
	Color3.fromRGB(250, 134, 180),
}
local MOONLIT = {
	core = Color3.fromRGB(160, 142, 206),
	Color3.fromRGB(236, 178, 240),
	Color3.fromRGB(216, 166, 240),
	Color3.fromRGB(240, 214, 255),
	Color3.fromRGB(226, 184, 248),
}
local function clumps(balls, detail, parent, look)
	for index, ball in balls do
		local centre, radius = ball[1], ball[2]
		part({
			Name = "BlossomCore",
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * radius * 1.84,
			CFrame = CFrame.new(centre),
			Color = look.core,
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
		}, parent)
		local turn, count = r(0, 6), detail.patches
		for k = 1, count do
			local up = 1 - 2 * (k - 0.5) / count
			local flat, a = math.sqrt(1 - up * up), turn + k * 2.39996
			local way = (Vector3.new(flat * math.cos(a), up, flat * math.sin(a)) + Vector3.new(
				r(-0.14, 0.14),
				r(-0.14, 0.14),
				r(-0.14, 0.14)
			)).Unit
			local at = centre + way * radius * r(0.96, 1.02)
			local free = true
			for other, entry in balls do
				if other ~= index and (at - entry[1]).Magnitude < entry[2] * 0.86 then
					free = false
					break
				end
			end
			if free then
				local right = way:Cross(Vector3.new(r(-1, 1), r(-1, 1), r(-1, 1))).Unit
				local p = ctx.templates["elf-petal-litter-a"]:Clone()
				local scale = radius * detail.size * r(0.85, 1.2)
				p.Color = look[rng:NextInteger(1, #look)]
				p.Size *= Vector3.new(scale, scale * 3, scale)
				p.CFrame = CFrame.fromMatrix(at, right, way)
					* CFrame.Angles(r(-0.25, 0.25), 0, r(-0.25, 0.25))
				p.CastShadow = false
				p.Parent = parent
				if detail.flowers and k % detail.flowers == 0 then
					local q = ctx.templates["flower-white-a"]:Clone()
					q.Color = look[3]
					q.Size *= detail.flower
					q.CFrame = CFrame.fromMatrix(at, right, way)
					q.CastShadow = false
					q.Parent = parent
					-- covers the yellow middle of the flower
					part({
						Name = "BlossomHeart",
						Shape = Enum.PartType.Ball,
						Size = Vector3.one * 0.42 * detail.flower,
						CFrame = CFrame.new(at + way * q.Size.Y * 0.42),
						Color = look.core,
						CanCollide = false,
						CanQuery = false,
						CanTouch = false,
						CastShadow = false,
					}, parent)
				end
			end
		end
	end
end

-- balls per crown, patches per ball, patch size per radius, every n-th patch with a blossom, blossom scale
local NEAR = { balls = 17, patches = 28, size = 0.14, flowers = 3, flower = 1.7 }
local FAR = { balls = 11, patches = 16, size = 0.19 }

-- Forked trunk from the kit, crown of blossom balls
local function blossomTree(x, z, scale, detail, parent, look)
	local y = ground(x, z) - 0.4
	local base = ctx.origin + Vector3.new(x, y, z)
	local trunk = ctx.templates.elfland_tree_fork_top:Clone()
	trunk.Size *= Vector3.new(0.17 * scale ^ 0.6, 0.56 * scale, 0.17 * scale ^ 0.6)
	trunk.Color = Color3.fromRGB(236, 222, 214)
	trunk.CFrame = CFrame.new(base + Vector3.new(0, trunk.Size.Y / 2, 0)) * CFrame.Angles(0, r(0, 6), 0)
	trunk.Parent = parent
	part({
		Name = "COL trunk",
		Size = Vector3.new(4 * scale ^ 0.6, 12, 4 * scale ^ 0.6),
		CFrame = CFrame.new(base + Vector3.new(0, 6, 0)),
		Transparency = 1,
		CastShadow = false,
	}, ctx.colliders)
	local balls, list = detail.balls, {}
	for k = 1, balls do
		local out = math.sqrt((k - 0.5) / balls)
		local a = k * 2.39996
		local radius = (4.1 - 1.1 * out) * scale * r(0.9, 1.12)
		local at = Vector3.new(
			math.cos(a) * out * 9.4,
			17.4 - 4.4 * out * out + r(-0.8, 0.8),
			math.sin(a) * out * 9.4
		) * scale
		table.insert(list, { base + at, radius })
	end
	clumps(list, detail, parent, look or PINK)
end

local function blossomBush(x, z, scale, parent, look)
	toy("bush-a", x, z, scale * 1.2, r(0, 360), parent)
	local y, list = ground(x, z), {}
	for k = 1, 5 do
		local a = k * 1.7
		local at = Vector3.new(
			x + math.cos(a) * 1.7 * scale,
			y + (2.3 + 0.7 * (k % 2)) * scale,
			z + math.sin(a) * 1.7 * scale
		)
		table.insert(list, { ctx.origin + at, 1.5 * scale })
	end
	clumps(list, { patches = 18, size = 0.17, flowers = 3, flower = 1.15 }, parent, look or PINK)
end

local function heroPieces()
	local f = folder("Hero")
	-- blossom trees: x, z, scale
	for _, t in
		{
			{ -26, -3, 2.4 },
			{ 34, -22, 1.5 },
			{ 24, 8, 1.1 },
			{ -52, -68, 1.4 },
			{ -20, -106, 1.3 },
			{ -54, -14, 1.7 },
			{ -14, -128, 1.5 },
			{ 4, -146, 1.7 },
			{ -62, -146, 1.6 },
			{ -66, -62, 1.5 },
			{ -60, 8, 1.6 },
			{ 58, -48, 1.6 },
			{ 60, -100, 1.5 },
			{ -14, -190, 1.6 },
			{ -44, -196, 1.4 },
			{ 22, 36, 1.6 },
			{ -24, 40, 1.5 },
		}
	do
		local near = math.sqrt(t[1] ^ 2 + (t[2] - 12) ^ 2) < 52
		blossomTree(t[1], t[2], t[3] * 0.82, if near then NEAR else FAR, f)
		for _ = 1, 3 do
			local x, z = t[1] + r(-9, 9), t[2] + r(-9, 9)
			if streamDistance(x, z) > 2 then
				toy("elf-petal-litter-a", x, z, r(0.7, 1.1), r(0, 360), f, { sink = 0.03, shadow = false })
			end
		end
	end
	-- framing rocks like in the reference: x, z, name, scale
	for _, s in
		{
			{ -14.5, -6, "rock-boulder-a", 0.85 },
			{ -15, -19, "rock-standing-a", 0.75 },
			{ -13.5, -29, "rock-boulder-a", 0.8 },
			{ 17, -9, "rock-boulder-a", 0.95 },
			{ 21, -5, "rock-chunk-a", 0.9 },
			{ 23, -31, "rock-outcrop-a", 0.9 },
			{ -2, -52, "rock-chunk-a", 0.8 },
		}
	do
		toy(s[3], s[1], s[2], s[4], r(0, 360), f, { sink = 0.6, solid = true })
	end
	for _, b in
		{
			{ 19, -13, 1.3 },
			{ 25, -11, 1.5 },
			{ 16, 3, 1.1 },
			{ -17, 8, 1.2 },
			{ 27, -27, 1.3 },
			{ -5, -56, 1.1 },
		}
	do
		blossomBush(b[1], b[2], b[3], f)
	end
	-- petals on the stones
	local way = curve(PATH)
	for _ = 1, 16 do
		local s = pick(way)
		-- only the blossom of the flower shows above the stone
		toy(
			"flower-pink-a",
			s.X + r(-8.5, 8.5),
			s.Z,
			r(0.8, 1.2),
			r(0, 360),
			f,
			{ y = 0.5, sink = 0.95, shadow = false }
		)
	end
	for _ = 1, 190 do
		local s = pick(way)
		part({
			Name = "Petal",
			Size = Vector3.new(r(0.3, 0.6), 0.06, r(0.22, 0.4)),
			CFrame = ctx.at
				* CFrame.new(s.X + r(-9, 9), 0.55, s.Z + r(-2, 2))
				* CFrame.Angles(r(-0.1, 0.1), r(0, 6), r(-0.1, 0.1)),
			Color = pick({
				Color3.fromRGB(246, 160, 204),
				Color3.fromRGB(236, 138, 190),
				Color3.fromRGB(252, 190, 220),
			}),
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
			CastShadow = false,
		}, f)
	end
	-- roots that come out below the platform
	for _, a in { 175, 300, 335, 30, 110 } do
		local x, z = polar(HERO, a, 30)
		kit(pick({ "root-ground-a", "root-ground-b" }), x, ground(x, z) - 0.4, z, a, f)
	end
	for _, l in { { -11.5, -40 }, { -24, -96 }, { -11, 12 }, { 12, 14 } } do
		lanternLight(kit("lantern-post", l[1], ground(l[1], l[2]), l[2], 0, f), 18)
	end
end

-- Bright leaf blocks at the lower rim of the hero crown: the sun stands behind the camera, so the crown itself is dark there.
local LEAF = {
	Color3.fromRGB(128, 184, 56),
	Color3.fromRGB(156, 204, 66),
	Color3.fromRGB(188, 220, 84),
	Color3.fromRGB(214, 228, 104),
	Color3.fromRGB(104, 164, 50),
}
local function sunlitLeaves(lobes)
	local f = folder("SunlitLeaves")
	for _, lobe in lobes do
		local c, half = lobe.Position, lobe.Size / 2
		-- the lobes behind the trunk are not seen from the glade
		for _ = 1, if c.Z - ctx.origin.Z > HERO.z - 12 then 130 else 0 do
			local a, up = r(0, 2 * math.pi), r(-0.95, 0.2)
			local flat = math.sqrt(1 - up * up)
			local way = Vector3.new(flat * math.cos(a), up, flat * math.sin(a))
			part({
				Name = "Leaf",
				Size = Vector3.new(r(2.6, 4.8), r(1.6, 3), r(2.6, 4.8)),
				CFrame = CFrame.new(c + way * half * r(0.92, 1.1))
					* CFrame.Angles(r(-0.7, 0.7), r(0, 6), r(-0.7, 0.7)),
				Color = pick(LEAF),
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				CastShadow = false,
			}, f)
		end
		local lamp = make("Attachment", {}, lobe)
		lamp.WorldPosition = c - Vector3.new(0, half.Y + 7, 0)
		make("PointLight", {
			Name = "SunThroughLeaves",
			Color = Color3.fromRGB(255, 232, 140),
			Brightness = 1.1,
			Range = 50,
			Shadows = false,
		}, lamp)
	end
end

-- second clearing -----------------------------------------------------------------------------------------------------
local MOONLIGHT = Color3.fromRGB(150, 214, 255)
local IVORY, GOLD = Color3.fromRGB(178, 172, 170), Color3.fromRGB(214, 168, 84)

local function moonLamp(at, range, bright, parent)
	local p = part({
		Name = "MoonLight",
		Size = Vector3.one,
		CFrame = CFrame.new(ctx.origin + at),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	}, parent)
	make("PointLight", { Color = MOONLIGHT, Brightness = bright, Range = range, Shadows = false }, p)
	return p
end

-- Stone rim round the terrain water. The moon-pool module of the kit has a closed floor just below its rim, nobody could
-- swim in it.
local function moonPool(f)
	local n = 16
	local long = 2 * (POOL.r + 2.4) * math.tan(math.pi / n)
	for k = 1, n do
		local turn = CFrame.new(ctx.origin + Vector3.new(POOL.x, 0, POOL.z))
			* CFrame.Angles(0, 2 * math.pi * k / n, 0)
		part({
			Name = "PoolRim",
			Size = Vector3.new(3, 3.4, long),
			CFrame = turn * CFrame.new(POOL.r + 0.9, -0.1, 0),
			Color = if k % 2 == 0 then IVORY else Color3.fromRGB(162, 157, 160),
			Material = Enum.Material.SmoothPlastic,
		}, f)
		part({
			Name = "PoolGold",
			Size = Vector3.new(0.7, 0.2, long * 0.93),
			CFrame = turn * CFrame.new(POOL.r + 0.9, 1.68, 0),
			Color = GOLD,
			CanCollide = false,
			CastShadow = false,
		}, f)
		if k % 4 == 2 then
			part({
				Name = "MoonstoneFoot",
				Size = Vector3.new(2, 1.5, 2),
				CFrame = turn * CFrame.new(POOL.r + 0.9, 2.3, 0),
				Color = IVORY,
			}, f)
			local stone = part({
				Name = "Moonstone",
				Size = Vector3.new(1.1, 2.3, 1.1),
				CFrame = turn * CFrame.new(POOL.r + 0.9, 4.1, 0) * CFrame.Angles(0, math.pi / 4, 0),
				Color = Color3.fromRGB(120, 188, 232),
				Material = Enum.Material.Glass,
				Transparency = 0.2,
				CastShadow = false,
			}, f)
			make("PointLight", { Color = MOONLIGHT, Brightness = 0.35, Range = 18, Shadows = false }, stone)
			glow(stone, MOONLIGHT, 5, 0.86)
		end
	end
	-- ramps at the path and at the shrine: without them a swimmer cannot get over the rim again
	for _, side in { -1, 1 } do
		local at = ctx.origin + Vector3.new(POOL.x + side * (POOL.r - 3.9), -0.9, POOL.z)
		part({
			Class = "WedgePart",
			Name = "PoolRamp",
			Size = Vector3.new(7, 5, 7),
			CFrame = CFrame.lookAt(at, at - Vector3.new(side, 0, 0)),
			Color = IVORY,
			Material = Enum.Material.SmoothPlastic,
		}, f)
	end
	moonLamp(Vector3.new(POOL.x, -3, POOL.z), 22, 0.8, f)
end

-- Look only: nothing opens and nothing is inside.
local function treasure(x, z, yaw, f)
	local base = CFrame.new(ctx.origin + Vector3.new(x, ground(x, z), z)) * CFrame.Angles(0, math.rad(yaw), 0)
	local wood, dark = Color3.fromRGB(150, 98, 62), Color3.fromRGB(116, 74, 48)
	local function box(name, size, at, colour, o)
		o = o or {}
		return part({
			Name = name,
			Size = size,
			CFrame = base * at,
			Color = colour,
			Material = o.material or Enum.Material.SmoothPlastic,
			CanCollide = o.solid == true,
		}, f)
	end
	box("Dais", Vector3.new(12, 1.2, 9), CFrame.new(0, 0.3, 0), IVORY, { solid = true })
	box(
		"Dais",
		Vector3.new(9, 1.2, 6.4),
		CFrame.new(0, 1.3, 0),
		Color3.fromRGB(162, 157, 160),
		{ solid = true }
	)
	box("Chest", Vector3.new(4.8, 2.2, 3), CFrame.new(0, 3, 0), wood, { solid = true })
	local lid = box("ChestLid", Vector3.new(4.8, 3, 3), CFrame.new(0, 4.1, 0), wood, { solid = true })
	lid.Shape = Enum.PartType.Cylinder
	for _, side in { -1.7, 1.7 } do
		box("ChestBand", Vector3.new(0.5, 2.24, 3.12), CFrame.new(side, 3, 0), GOLD)
		box("ChestBand", Vector3.new(0.5, 3.14, 3.14), CFrame.new(side, 4.1, 0), GOLD).Shape =
			Enum.PartType.Cylinder
	end
	box("ChestSeam", Vector3.new(4.9, 0.24, 3.08), CFrame.new(0, 4.1, 0), dark)
	box("ChestLock", Vector3.new(0.9, 1.1, 0.4), CFrame.new(0, 3.9, 1.6), GOLD)
	local gem = box(
		"ChestGem",
		Vector3.new(0.45, 0.45, 0.3),
		CFrame.new(0, 3.9, 1.8) * CFrame.Angles(0, 0, math.pi / 4),
		MOONLIGHT
	)
	glow(gem, MOONLIGHT, 2.6, 0.7)
	make("PointLight", { Color = MOONLIGHT, Brightness = 0.4, Range = 12, Shadows = false }, gem)
	for k = 1, 9 do
		box(
			"Coin",
			Vector3.new(0.12, 0.6, 0.6),
			CFrame.new(r(-3.6, 3.6), 1.97 + k % 3 * 0.04, r(2, 2.9)) * CFrame.Angles(0, r(0, 6), math.pi / 2),
			GOLD
		).Shape =
			Enum.PartType.Cylinder
	end
end

local function moonGlade()
	local f = folder("MoonGlade")
	moonPool(f)
	kit("moon-shrine", -174, 0, -92, 90, f)
	moonLamp(Vector3.new(-172, 11, -92), 26, 0.5, f)
	for _, s in { { -119, -106 }, { -119, -78 } } do
		kit("statue-warden", s[1], 0, s[2], 90, f)
	end
	kit("spirit-totem", -152, 0, -61, 180, f)
	treasure(-150, -122, 0, f)
	for _, s in
		{
			{ -160, -124, 20 },
			{ -139, -124, -20 },
			{ -172, -113, 60 },
			{ -127, -118, -40 },
			{ -131, -64, 215 },
		}
	do
		kit("rune-stone", s[1], -0.3, s[2], s[3], f)
	end
	kit("fairy-ring", -168, 0, -108, 0, f)
	for _, s in { { -185, -78 }, { -141, -60 }, { -183, -106 }, { -130, -121 }, { -124, -72 } } do
		kit("mushroom-glow-a", s[1], ground(s[1], s[2]) - 0.2, s[2], r(0, 360), f)
		moonLamp(Vector3.new(s[1], 5, s[2]), 14, 0.4, f)
	end
	for _, l in
		{ { -72, -97.5 }, { -103, -86 }, { -124.5, -99 }, { -124.5, -85 }, { -160, -74.5 }, { -160, -109.5 } }
	do
		lanternLight(kit("lantern-post", l[1], ground(l[1], l[2]), l[2], 0, f), 18)
	end
	for _, t in { { -128, -57, 1.5 }, { -186, -118, 1.7 }, { -140, -132, 1.6 }, { -192, -84, 1.5 } } do
		blossomTree(
			t[1],
			t[2],
			t[3] * 0.82,
			{ balls = 13, patches = 20, size = 0.17, flowers = 5, flower = 1.6 },
			f,
			MOONLIT
		)
	end
	for _, b in
		{
			{ -183, -101, 1.2 },
			{ -161, -119, 1.1 },
			{ -138, -118, 1 },
			{ -160, -63, 1.1 },
			{ -122, -112, 1.1 },
		}
	do
		blossomBush(b[1], b[2], b[3], f, MOONLIT)
	end
	-- floor
	for _ = 1, 330 do
		local a, d = r(0, 2 * math.pi), MOON.r * math.sqrt(r(0, 1))
		local x, z = MOON.x + d * math.cos(a), MOON.z + d * math.sin(a)
		if
			pathDistance(x, z) > 0.8
			and away(POOL, x, z) > POOL.ring
			and away(POND, x, z) > POND.r + 1
			and away({ x = -174, z = -92 }, x, z) > 10
			and away({ x = -150, z = -122 }, x, z) > 7
		then
			local dice = rng:NextNumber()
			local name = if dice < 0.45
				then "grass-tuft-a"
				elseif dice < 0.58 then "elf-flower-a"
				elseif dice < 0.68 then "flower-white-a"
				elseif dice < 0.8 then "fern-b"
				elseif dice < 0.88 then "clover-a"
				elseif dice < 0.94 then "foxglove-a"
				else "moss-patch-a"
			toy(
				name,
				x,
				z,
				r(0.9, 1.6) * (if name == "clover-a" or name == "fern-b" then 0.6 else 1),
				r(0, 360),
				f
			)
		end
	end
	-- bank of the pond
	for a = 0, 345, 15 do
		local d = POND.r + r(-0.4, 1.2)
		local x, z = POND.x + d * math.cos(math.rad(a)), POND.z + d * math.sin(math.rad(a))
		if shape(x, z) < 6 then
			local rock = rng:NextNumber() < 0.55
			toy(
				if rock
					then pick({ "rock-boulder-a", "rock-chunk-a", "rock-outcrop-a" })
					else pick({ "grass-tuft-a", "fern-a", "reeds-a" }),
				x,
				z,
				if rock then r(0.5, 0.9) else r(0.9, 1.5),
				r(0, 360),
				f,
				if rock then { y = WATER - 1.2, sink = 0, solid = true } else nil
			)
		end
	end
	-- light in the air
	local motes = part({
		Name = "Motes",
		Size = Vector3.new(62, 10, 62),
		CFrame = CFrame.new(ctx.origin + Vector3.new(MOON.x, 7, MOON.z)),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	}, f)
	make("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(190, 232, 255)),
		Size = NumberSequence.new(0.35),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.3, 0.1),
			NumberSequenceKeypoint.new(0.7, 0.1),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Lifetime = NumberRange.new(4, 7),
		Rate = 14,
		Speed = NumberRange.new(0.3, 0.9),
		SpreadAngle = Vector2.new(180, 180),
		LightEmission = 1,
		LightInfluence = 0,
	}, motes)
	petals(MOON.x, 24, MOON.z, Vector3.new(56, 4, 56), 9, f)
	shaft(Vector3.new(-150, 58, -76), Vector3.new(-168, 0, -92), 4, 13, f, Color3.fromRGB(206, 232, 255))
	shaft(Vector3.new(-128, 58, -84), Vector3.new(-146, 0, -94), 4, 14, f, Color3.fromRGB(206, 232, 255))
end

-- Far scenery outside the terrain box, only to be looked at: pyramids of four corner wedges with a snow top.
local function mountains()
	local f = folder("FarMountains")
	local function pyramid(x, y, z, wide, tall, yaw, colour, name)
		for k = 0, 3 do
			part({
				Class = "CornerWedgePart",
				Name = name,
				Size = Vector3.new(wide / 2, tall, wide / 2),
				CFrame = CFrame.new(ctx.origin + Vector3.new(x, y + tall / 2, z))
					* CFrame.Angles(0, yaw + k * math.pi / 2, 0)
					* CFrame.new(-wide / 4, 0, wide / 4),
				Color = colour,
				Material = Enum.Material.SmoothPlastic,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				CastShadow = false,
			}, f)
		end
	end
	local function peak(x, z, wide, tall)
		local yaw = r(0, 1.5)
		local rock = Color3.fromRGB(112, 122, 150)
		pyramid(x, -40, z, wide, tall, yaw, rock, "Peak")
		local cap = r(0.2, 0.32)
		pyramid(
			x,
			-40 + tall * (1 - cap) + 3,
			z,
			wide * cap * 1.03,
			tall * cap,
			yaw,
			Color3.fromRGB(240, 244, 252),
			"Snow"
		)
	end
	for a = 58, 218, 10 do
		local d = r(860, 1000)
		local x, z = d * math.cos(math.rad(a)), -d * math.sin(math.rad(a)) - 60
		local tall = r(440, 640)
		peak(x, z, tall * r(1, 1.25), tall)
		peak(x + r(90, 170), z + r(-60, 60), tall * 0.9, tall * r(0.6, 0.8))
		peak(x - r(60, 110), z + r(-60, 20), tall * 0.7, tall * r(0.7, 0.86))
	end
end

-- shrine station ------------------------------------------------------------------------------------------------------
-- The path leaves the glade towards +Z, crosses a gorge on a wooden bridge and ends at a shrine stone. It is seen from
-- the shrine side looking back (-Z), so the sun is behind the viewer. Built after the glade with its own random
-- sequence and terrain pass; only what stands inside the station footprint is taken away again.
local WOODS = { Color3.fromRGB(128, 82, 52), Color3.fromRGB(116, 72, 46), Color3.fromRGB(140, 92, 60) }
local BEAM, TIMBER = Color3.fromRGB(98, 58, 38), Color3.fromRGB(78, 48, 34)
local ROCKS = {
	Color3.fromRGB(112, 108, 118),
	Color3.fromRGB(96, 93, 106),
	Color3.fromRGB(128, 122, 130),
}
local PALE, BRIGHT, TEAL =
	Color3.fromRGB(148, 142, 148), Color3.fromRGB(214, 160, 64), Color3.fromRGB(30, 100, 106)
-- gorge: banks at z 98 and 126, water surface and bed
local BANK0, BANK1, DEEP, LEVEL = 98, 126, -14, -5.5

-- 1 inside the station, 0 where the glade stays as it was
local function stationWeight(x, z)
	local dx, dz = math.max(-54 - x, x - 48, 0), math.max(76 - z, z - 196, 0)
	local w = 1 - smooth(0, 10, math.sqrt(dx * dx + dz * dz))
	if z >= 60 and z <= 196 then
		w = math.max(w, 1 - smooth(11, 18, math.abs(x - 1)))
	end
	return w
end

local function stationShape(x, z)
	local h0, level0 = shape(x, z)
	local w = stationWeight(x, z)
	if w <= 0 then
		return h0, level0
	end
	local h, level = 0, nil
	if z < BANK0 then
		if x < -13 then
			h = if x < -30 then 17 else 14
			-- two pools above the gorge: the steps of the falls
			if x > -27 and z > 86 then
				h, level = 0, 3.4
			elseif x > -27 and z > 72 then
				h, level = 7, 10.4
			end
		elseif x > 16 then
			h = if x > 30 then 14 else 7
		end
	elseif z > BANK1 then
		if z < BANK1 + 11 and math.abs(x) > 14 and x > -52 and x < 44 then
			h, level = DEEP, LEVEL
		elseif x < -23 then
			h = if x < -40 then 16 else 9
		elseif x > 25 then
			h = if x > 38 then 14 else 7
		end
	elseif x > -52 and x < 44 then
		h, level = DEEP, LEVEL
	else
		h = 11
	end
	h = h0 + (h - h0) * w
	return h, if w > 0.6 then level else level0
end

local function block(name, size, cf, colour, parent, o)
	o = o or {}
	return part({
		Class = o.class,
		Name = name,
		Size = size,
		CFrame = ctx.at * cf,
		Color = colour,
		Material = o.material or Enum.Material.SmoothPlastic,
		CanCollide = o.open ~= true,
		CastShadow = o.shadow ~= false,
	}, parent)
end

-- square beam from a to b
local function bar(name, a, b, wide, tall, colour, parent, o)
	local cf = CFrame.lookAt((a + b) / 2, b)
	return block(name, Vector3.new(wide, tall, (b - a).Magnitude), cf, colour, parent, o)
end

-- grey blocks in front of a terrain step, with a moss cap
local function rockRow(x0, z0, x1, z1, bottom, top, parent)
	local from, to = Vector3.new(x0, 0, z0), Vector3.new(x1, 0, z1)
	local length = (to - from).Magnitude
	local ahead = (to - from).Unit
	local at = 0
	while at < length - 1 do
		local wide = math.min(r(4.5, 8), length - at)
		local p = from + ahead * (at + wide / 2)
		local yaw = math.atan2(-ahead.Z, ahead.X)
		local crest = top + r(-0.5, 0.9)
		local split = bottom + (crest - bottom) * r(0.45, 0.65)
		for _, step in { { bottom, split, 5.6 }, { split, crest, 4.4 } } do
			block(
				"Rock",
				Vector3.new(wide + 0.3, step[2] - step[1], step[3] + r(-0.6, 0.8)),
				CFrame.new(p.X + r(-0.5, 0.5), (step[1] + step[2]) / 2, p.Z + r(-0.5, 0.5))
					* CFrame.Angles(r(-0.06, 0.06), yaw + r(-0.14, 0.14), r(-0.06, 0.06)),
				pick(ROCKS),
				parent
			)
		end
		if top > 0.6 and rng:NextNumber() < 0.9 then
			block(
				"Moss",
				Vector3.new(wide * r(0.6, 0.95), 0.7, r(3, 4.6)),
				CFrame.new(p.X, crest + 0.15, p.Z) * CFrame.Angles(0, yaw + r(-0.2, 0.2), 0),
				Color3.fromRGB(104, 158, 62),
				parent,
				{ material = Enum.Material.Grass }
			)
			if rng:NextNumber() < 0.3 then
				toy("bush-a", p.X, p.Z, r(0.7, 1.1), r(0, 360), parent, { y = crest + 0.3 })
			end
		end
		at += wide
	end
end

local function boulder(x, y, z, size, parent)
	block(
		"Rock",
		size,
		CFrame.new(x, y + size.Y * 0.36, z) * CFrame.Angles(r(-0.16, 0.16), r(0, 6), r(-0.16, 0.16)),
		pick(ROCKS),
		parent
	)
end

-- deck height of the bridge, t 0 at the glade bank and 1 at the shrine bank
local BRIDGE0, BRIDGE1 = 93, 131
local function deck(t)
	return 0.45 + 4.6 * (1 - (2 * t - 1) ^ 2)
end

local function woodBridge(f)
	local n = 20
	local function point(x, t, lift)
		return Vector3.new(x, deck(t) + lift, BRIDGE0 + (BRIDGE1 - BRIDGE0) * t)
	end
	for k = 1, n do
		local a, b = point(0, (k - 1) / n, -0.5), point(0, k / n, -0.5)
		bar("Plank", a, b + (b - a).Unit * 0.12, 16, 1, WOODS[k % 3 + 1], f)
	end
	for _, side in { -1, 1 } do
		local x = side * 8.7
		-- two humps of thick curved timber on each side, closed below so that nobody slips through
		for _, hump in { { 0.02, 0.5 }, { 0.5, 0.98 } } do
			local steps = 8
			local function top(k)
				local t = hump[1] + (hump[2] - hump[1]) * k / steps
				return point(x, t, 1.1 + 2.3 * math.sin(math.pi * k / steps) ^ 0.7)
			end
			for k = 1, steps do
				local a, b = top(k - 1), top(k)
				bar("Parapet", a, b + (b - a).Unit * 0.45, 2, 1.5, BEAM, f)
				local t = hump[1] + (hump[2] - hump[1]) * (k - 0.5) / steps
				local high = (a.Y + b.Y) / 2 - deck(t)
				block(
					"ParapetBoard",
					Vector3.new(1, high + 0.6, (b - a).Magnitude),
					CFrame.new(x, deck(t) + high / 2 - 0.4, (a.Z + b.Z) / 2),
					if k % 2 == 0 then TIMBER else Color3.fromRGB(88, 54, 36),
					f
				)
			end
			for _, k in { 0, steps } do
				local base = top(k)
				block("ParapetKnot", Vector3.new(2.4, 2.1, 1.6), CFrame.new(x, base.Y - 0.2, base.Z), BEAM, f)
			end
		end
		-- the arch under the deck
		for k = 1, n do
			local function under(j)
				local t = j / n
				return Vector3.new(side * 7.8, deck(t) * 1.25 - 1.7, BRIDGE0 + (BRIDGE1 - BRIDGE0) * t)
			end
			bar("Arch", under(k - 1), under(k), 1.6, 1.8, TIMBER, f)
		end
	end
	-- stone abutments under both ends
	for _, z in { BANK0 - 1.6, BANK1 + 1.6 } do
		block("Abutment", Vector3.new(20, 12, 4.4), CFrame.new(0, -6.1, z), ROCKS[1], f)
	end
end

local function lantern(x, y, z, parent)
	bar(
		"Chain",
		Vector3.new(x, y + 1.9, z),
		Vector3.new(x, y + 1, z),
		0.18,
		0.18,
		TIMBER,
		parent,
		{ open = true }
	)
	local open = { open = true }
	for k, s in { { 2.1, 1.25 }, { 1.4, 1.6 } } do
		block(
			"LanternRoof",
			Vector3.new(s[1], 0.3, s[1]),
			CFrame.new(x, s[2] - 0.45 + y, z),
			BEAM,
			parent,
			open
		)
		if k == 1 then
			block("LanternBase", Vector3.new(1.8, 0.3, 1.8), CFrame.new(x, y - 1.15, z), BEAM, parent, open)
		end
	end
	for _, dx in { -0.72, 0.72 } do
		for _, dz in { -0.72, 0.72 } do
			block(
				"LanternFrame",
				Vector3.new(0.22, 1.8, 0.22),
				CFrame.new(x + dx, y - 0.2, z + dz),
				BEAM,
				parent,
				open
			)
		end
	end
	local glass =
		block("Lantern_Neon", Vector3.new(1.3, 1.6, 1.3), CFrame.new(x, y - 0.2, z), BRIGHT, parent, open)
	glass.CanQuery = false
	lanternLight({ glass }, 18)
end

-- wooden post on a stone foot, the lantern hangs towards the path
local function lanternPost(x, z, parent)
	local towards = if x > 0 then -1 else 1
	block("PostFoot", Vector3.new(3, 3.4, 3), CFrame.new(x, 1.7, z), PALE, parent)
	block("PostFootCap", Vector3.new(3.5, 0.6, 3.5), CFrame.new(x, 3.5, z), PALE, parent)
	block("PostBand", Vector3.new(2.1, 0.9, 2.1), CFrame.new(x, 4.2, z), BRIGHT, parent)
	block("Post", Vector3.new(1.4, 8, 1.4), CFrame.new(x, 8.5, z), BEAM, parent)
	block("PostBand", Vector3.new(1.8, 0.5, 1.8), CFrame.new(x, 12.4, z), BRIGHT, parent)
	block(
		"PostTip",
		Vector3.new(0.8, 0.8, 0.8),
		CFrame.new(x, 13.1, z) * CFrame.Angles(0, math.pi / 4, 0),
		BRIGHT,
		parent
	)
	bar("Arm", Vector3.new(x, 11.4, z), Vector3.new(x + towards * 3.9, 11.4, z), 0.7, 0.7, BEAM, parent)
	bar("Brace", Vector3.new(x, 8.8, z), Vector3.new(x + towards * 2.3, 11.3, z), 0.5, 0.5, TIMBER, parent)
	lantern(x + towards * 3.3, 9.2, z, parent)
end

local function fence(x, z0, z1, parent)
	local n = math.max(1, math.floor((z1 - z0) / 7 + 0.5))
	for k = 1, n do
		local z = z0 + (z1 - z0) * k / n
		block("FencePost", Vector3.new(1.3, 4.6, 1.3), CFrame.new(x, 2.3, z), BEAM, parent)
		block("FenceCap", Vector3.new(1.7, 0.7, 1.7), CFrame.new(x, 4.9, z), BRIGHT, parent)
	end
	for _, y in { 1.7, 3.5 } do
		bar("Rail", Vector3.new(x, y, z0), Vector3.new(x, y, z1), 0.6, 0.85, WOODS[2], parent)
	end
end

-- shrine stone: pale pointed slab, gold leaf emblem over a blue gem, two side stones with teal banners
local function shrineStone(x, z, yaw, parent)
	local frame = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yaw), 0)
	local k0 = 0.86
	local function box(name, size, at, colour, o)
		return block(name, size * k0, frame * CFrame.new(at.Position * k0) * at.Rotation, colour, parent, o)
	end
	local function line(a, b, thick)
		bar(
			"ShrineGold",
			frame:PointToWorldSpace(a * k0),
			frame:PointToWorldSpace(b * k0),
			thick * k0,
			thick * k0,
			BRIGHT,
			parent,
			{ open = true }
		)
	end
	box("ShrineStep", Vector3.new(13.6, 1.2, 5.4), CFrame.new(0, 0.6, 0.4), PALE)
	box("ShrineSlab", Vector3.new(7.6, 7, 2.2), CFrame.new(0, 4.7, -0.3), PALE)
	-- gable of two wedges, rising towards the middle
	for _, side in { -1, 1 } do
		box(
			"ShrineGable",
			Vector3.new(2.2, 3.8, 3.8),
			CFrame.new(side * 1.9, 10.1, -0.3) * CFrame.Angles(0, -side * math.pi / 2, 0),
			PALE,
			{ class = "WedgePart" }
		)
	end
	local outline = {
		Vector3.new(-3.5, 4.4, 0.95),
		Vector3.new(-3.5, 8.3, 0.95),
		Vector3.new(0, 11.8, 0.95),
		Vector3.new(3.5, 8.3, 0.95),
		Vector3.new(3.5, 4.4, 0.95),
		Vector3.new(0, 1.6, 0.95),
		Vector3.new(-3.5, 4.4, 0.95),
	}
	for k = 1, #outline - 1 do
		line(outline[k], outline[k + 1], 0.55)
	end
	local heart = Vector3.new(0, 4.6, 0.95)
	for k = 1, 16 do
		local a, b = math.pi * 2 * k / 16, math.pi * 2 * (k + 1) / 16
		line(
			heart + Vector3.new(math.cos(a), math.sin(a), 0) * 1.6,
			heart + Vector3.new(math.cos(b), math.sin(b), 0) * 1.6,
			0.42
		)
	end
	local gem = box("ShrineGem", Vector3.one * 2.8, CFrame.new(0, 4.6, 0.45), Color3.fromRGB(70, 150, 236), {
		material = Enum.Material.Glass,
		open = true,
	})
	gem.Shape = Enum.PartType.Ball
	gem.Transparency = 0.15
	local core =
		box("ShrineGemCore", Vector3.one * 1.3, CFrame.new(0, 4.6, 0.55), Color3.fromRGB(150, 208, 255), {
			material = Enum.Material.Neon,
			open = true,
			shadow = false,
		})
	core.Shape = Enum.PartType.Ball
	make(
		"PointLight",
		{ Color = Color3.fromRGB(110, 180, 255), Brightness = 0.6, Range = 10, Shadows = false },
		core
	)
	-- emblem: three leaves on a stem
	line(Vector3.new(0, 6.3, 0.95), Vector3.new(0, 7.6, 0.95), 0.36)
	for _, leaf in { { 0, 8.9, 0, 3 }, { -1.3, 7.9, 40, 2.4 }, { 1.3, 7.9, -40, 2.4 } } do
		local p = box(
			"ShrineLeaf",
			Vector3.new(leaf[4] * 0.42, leaf[4], 0.5),
			CFrame.new(leaf[1], leaf[2], 0.85) * CFrame.Angles(0, 0, math.rad(leaf[3])),
			BRIGHT,
			{ open = true }
		)
		make("SpecialMesh", { MeshType = Enum.MeshType.Sphere }, p)
	end
	for _, side in { -1, 1 } do
		local px = side * 5.1
		box("ShrinePillar", Vector3.new(2.8, 5, 3), CFrame.new(px, 3.7, 0), PALE)
		box("ShrinePillarCap", Vector3.new(3.4, 0.7, 3.6), CFrame.new(px, 6.55, 0), PALE)
		box("ShrinePillarTop", Vector3.new(2, 1, 2.2), CFrame.new(px, 7.4, 0), PALE)
		box("ShrineTrim", Vector3.new(3, 0.3, 3.2), CFrame.new(px, 6.05, 0), BRIGHT, { open = true })
		box("BannerRim", Vector3.new(2, 3, 0.2), CFrame.new(px, 4.3, 1.55), BRIGHT, { open = true })
		box("Banner", Vector3.new(1.5, 2.8, 0.2), CFrame.new(px, 4.4, 1.64), TEAL, { open = true })
		local turned = CFrame.Angles(0, 0, math.pi / 4)
		box(
			"BannerRim",
			Vector3.new(1.4, 1.4, 0.19),
			CFrame.new(px, 2.8, 1.55) * turned,
			BRIGHT,
			{ open = true }
		)
		box(
			"Banner",
			Vector3.new(1.05, 1.05, 0.19),
			CFrame.new(px, 2.9, 1.64) * turned,
			TEAL,
			{ open = true }
		)
	end
end

-- stone steps from below the water up to the shrine bank: the way out for a swimmer
local function gorgeStairs(f)
	for k = 0, 9 do
		local top = 0.4 - k * 1
		block(
			"GorgeStep",
			Vector3.new(2.4, top - DEEP, 6),
			CFrame.new(11 + k * 2.2, (top + DEEP) / 2, BANK1 + 3.4),
			if k % 2 == 0 then PALE else Color3.fromRGB(166, 160, 168),
			f
		)
	end
end

local function shrineFalls(f)
	for _, spec in
		{
			{ -20, 86.5, 10.4, -20, 90, 3.4, 8 },
			{ -19.5, 98, 3.4, -19.5, 102, LEVEL, 9 },
			{ -40, 98, 16, -40, 101, LEVEL, 6 },
		}
	do
		fall(spec, f)
	end
	-- stone lips that hold the pools
	for _, lip in { { -20, 3.4, 98.4 }, { -20, 10.4, 86.6 } } do
		block("FallLip", Vector3.new(14, 2.6, 2), CFrame.new(lip[1], lip[2] - 1.6, lip[3] - 0.6), ROCKS[2], f)
	end
end

local function shrinePlanting(f)
	local crown = { balls = 13, patches = 18, size = 0.2, flowers = 6, flower = 1.7 }
	-- x, z, scale
	for _, t in { { -32, 134, 1.15 }, { 31, 139, 0.85 }, { 24, 84, 0.85 }, { -36, 78, 0.9 } } do
		blossomTree(t[1], t[2], t[3], crown, f)
		for _, p in f:GetChildren() do
			if p.Name == "elfland_tree_fork_top" then
				p.Color = Color3.fromRGB(176, 128, 108)
			end
		end
	end
	for _, b in { { 5, 184, 1.2 }, { -12, 182, 1 }, { 17, 156, 1 }, { -24, 158, 1.1 }, { 30, 142, 0.8 } } do
		blossomBush(b[1], b[2], b[3], f)
	end
	-- flowers and petals beside the path
	for _, s in
		{
			{ -11.5, 156 },
			{ -13, 154.5 },
			{ -11, 144 },
			{ 11.5, 157 },
			{ 13, 155 },
			{ 12, 160 },
			{ -12, 160 },
			{ 14, 150 },
			{ 14.5, 143 },
			{ 13.8, 152 },
			{ -12.5, 150 },
			{ -22, 141 },
			{ 15, 141 },
		}
	do
		toy("flower-pink-a", s[1], s[2], r(1.5, 2.1), r(0, 360), f)
		toy("grass-tuft-a", s[1] + r(-1.5, 1.5), s[2] + r(-1.5, 1.5), r(1.4, 2), r(0, 360), f)
	end
	for _ = 1, 34 do
		local x, z = r(-13, -5), r(138, 160)
		block(
			"Petal",
			Vector3.new(r(0.4, 0.8), 0.08, r(0.3, 0.55)),
			CFrame.new(x, 0.55, z) * CFrame.Angles(0, r(0, 6), 0),
			pick({ Color3.fromRGB(246, 160, 204), Color3.fromRGB(252, 190, 220) }),
			f,
			{ open = true, shadow = false }
		)
	end
	-- meadow
	for _ = 1, 500 do
		local x, z = r(-50, 46), r(68, 194)
		local h, level = stationShape(x, z)
		local free = math.abs(x) > (if z > BANK1 then 12.5 else 10)
			and (z < BANK0 - 3 or z > BANK1 + 13 or (z > BANK1 + 1 and math.abs(x) < 13.5))
			and not (x > -28 and x < -12 and z < BANK0 and z > 70)
			and (x < -26 or x > -8 or z < 142 or z > 155)
		if free and not level and h > -1 then
			local dice = rng:NextNumber()
			local name = if dice < 0.5
				then "grass-tuft-a"
				elseif dice < 0.6 then "flower-pink-a"
				elseif dice < 0.68 then "flower-white-a"
				elseif dice < 0.77 then "fern-b"
				elseif dice < 0.86 then "clover-a"
				elseif dice < 0.93 then "bush-a"
				else "moss-patch-a"
			toy(name, x, z, r(0.8, 1.5) * (if name == "fern-b" then 0.6 else 1), r(0, 360), f)
		end
	end
	-- spruces on the terraces and the forest that closes the new ground behind the shrine
	for _, s in
		{
			{ -46, 150 },
			{ -44, 170 },
			{ -31, 172 },
			{ 44, 134 },
			{ 46, 164 },
			{ 34, 176 },
			{ 36, 78 },
			{ 42, 90 },
			{ -46, 90 },
			{ -20, 189 },
			{ -8, 192 },
			{ 7, 188 },
			{ 19, 192 },
			{ -40, 70 },
			{ 26, 68 },
		}
	do
		toy("spruce-a", s[1], s[2], r(0.9, 1.3), r(0, 360), f, { sink = 0.6, trunk = 1.4 })
	end
	for gx = -150, 150, 15 do
		for gz = 164, BOX_Z1 - 12, 14 do
			local x, z = gx + r(-4, 4), gz + r(-4, 4)
			if stationWeight(x, z) < 0.3 then
				toy(pick({ "spruce-a", "spruce-b", "oak-b", "birch-a" }), x, z, r(1.1, 1.6), r(0, 360), f, {
					sink = 0.8,
					trunk = 1.4,
					shadow = math.abs(x) < 70,
				})
			end
		end
	end
end

-- Returns the number of instances of the station and of old parts taken out of its footprint.
local function shrineStation()
	rng = Random.new(20261230)
	paint(-80, 80, 56, Z1, stationShape)
	paint(X0, X1, Z1, BOX_Z1, stationShape)

	local cleared = 0
	local model = ctx.model
	for _, name in { "Colliders", "Cliffs", "Forest", "Plants", "Hero" } do
		for _, p in model:FindFirstChild(name):GetDescendants() do
			if p:IsA("BasePart") then
				local at = p.Position - ctx.origin
				if
					math.max(
						stationWeight(at.X, at.Z),
						stationWeight(at.X - 5, at.Z),
						stationWeight(at.X + 5, at.Z)
					) > 0.05
				then
					p:Destroy()
					cleared += 1
				end
			end
		end
	end

	local f = folder("ShrineStation")
	local function sub(name)
		return make("Folder", { Name = name }, f)
	end
	local old = ctx.colliders
	ctx.colliders = sub("Colliders")

	local paths = sub("Flagstones")
	flagstones({ { 2, 64 }, { 0, 80 }, { 0, BRIDGE0 + 0.5 } }, 15, paths)
	flagstones({ { 0, BRIDGE1 - 0.5 }, { 0, 150 }, { 0, 168 }, { 0, 180 } }, 21, paths)
	for _, p in paths:GetChildren() do
		if p.Name == "Flagstone" then
			p.Color = p.Color:Lerp(Color3.fromRGB(190, 180, 172), 0.45)
		end
	end
	woodBridge(sub("Bridge"))
	gorgeStairs(sub("GorgeStairs"))

	local rocks = sub("Rocks")
	-- shrine bank, glade bank, both ends of the gorge
	rockRow(-14, BANK1 + 0.8, -9.5, BANK1 + 0.8, DEEP, -0.6, rocks)
	for _, x in { -13.6, 13.6 } do
		rockRow(x, BANK1 + 1, x, BANK1 + 11, DEEP, -0.6, rocks)
	end
	rockRow(-23, BANK1 + 11.6, -14, BANK1 + 11.6, DEEP, -0.4, rocks)
	rockRow(14, BANK1 + 11.6, 25, BANK1 + 11.6, DEEP, -0.4, rocks)
	rockRow(25, BANK1 + 11.6, 44, BANK1 + 11.6, DEEP, 7.4, rocks)
	rockRow(-52, BANK1 + 11.6, -23, BANK1 + 11.6, DEEP, 9, rocks)
	rockRow(-52, BANK0 - 0.6, -27, BANK0 - 0.6, DEEP, 15, rocks)
	rockRow(-27, BANK0 - 1, -8.5, BANK0 - 1, DEEP, 0.4, rocks)
	rockRow(8.5, BANK0 - 0.6, 17, BANK0 - 0.6, DEEP, -0.4, rocks)
	rockRow(17, BANK0 - 0.6, 31, BANK0 - 0.6, DEEP, 7, rocks)
	rockRow(31, BANK0 - 0.6, 44, BANK0 - 0.6, DEEP, 13, rocks)
	rockRow(-52, BANK0, -52, BANK1 + 11, DEEP, 11, rocks)
	rockRow(44, BANK0, 44, BANK1 + 11, DEEP, 11, rocks)
	-- terraces
	rockRow(-23.5, 139, -23.5, 180, -1, 9, rocks)
	rockRow(-40, 140, -40, 180, 8, 16, rocks)
	rockRow(25.5, 139, 25.5, 186, -1, 7, rocks)
	rockRow(38.5, 140, 38.5, 186, 6, 14, rocks)
	rockRow(-12.6, 74, -12.6, 95, -1, 13.6, rocks)
	rockRow(-28, 74, -28, 95, 2, 15.5, rocks)
	rockRow(-27, 72, -13, 72, 6, 14, rocks)
	rockRow(16.5, 68, 16.5, 95, -1, 7, rocks)
	rockRow(31, 74, 31, 95, 6, 14, rocks)
	-- the hill that ends the station behind the shrine
	rockRow(-44, 197, 44, 197, -1, 11, rocks)
	rockRow(-44, 202, 44, 202, 9, 22, rocks)
	-- loose blocks: in the water and beside the path
	for _, s in
		{
			{ 15, 103 },
			{ 22, 108 },
			{ -13, 104 },
			{ -30, 110 },
			{ 12, 100 },
			{ -34, 120 },
			{ -18, 132 },
		}
	do
		boulder(s[1], LEVEL - 1.8, s[2], Vector3.new(r(3, 6), r(2.4, 4), r(3, 5)), rocks)
	end
	for _, s in
		{
			{ -15.5, 160, 5, 3.6 },
			{ -20, 155, 6, 4.6 },
			{ 16, 161, 6, 4 },
			{ 19, 150, 4.5, 3 },
			{ -21, 150, 5, 4 },
			{ 16.5, 146, 4.6, 3 },
			{ -14.6, 152.5, 4.4, 2.8 },
		}
	do
		boulder(s[1], 0, s[2], Vector3.new(s[3], s[4], s[3] * 0.85), rocks)
	end

	shrineFalls(sub("Water"))
	shrineStone(-15.6, 142, 22, sub("Shrine"))
	local posts = sub("Posts")
	for _, x in { -12.4, 12.4 } do
		lanternPost(x, 135, posts)
		lanternPost(x * 0.84, 89, posts)
	end
	-- no rail between the bridge and the right post: the stairs out of the gorge arrive there
	fence(-12.4, 127.5, 134, posts)
	fence(12.4, 135, 151, posts)
	shrinePlanting(sub("Planting"))
	petals(-20, 26, 138, Vector3.new(34, 4, 40), 7, f)

	ctx.colliders = old
	return #f:GetDescendants() + 1, cleared
end

-- true where the station changed the ground or took old parts away (for comparisons with a build without it)
function M.inStation(x, z)
	return math.max(stationWeight(x, z), stationWeight(x - 5, z), stationWeight(x + 5, z)) > 0.05
end

function M.build(origin)
	origin = origin or Vector3.zero
	assert(
		origin.X % 4 == 0 and origin.Y % 4 == 0 and origin.Z % 4 == 0,
		"the origin must lie on the 4 stud grid"
	)
	assert(not workspace:FindFirstChild(SCENE), SCENE .. " exists: run remove first")
	checkBackup(origin)
	rng = Random.new(20261229)
	local model = Instance.new("Model")
	model.Name = SCENE
	ctx = { origin = origin, at = CFrame.new(origin), model = model, templates = templates(), lobes = {} }
	ctx.colliders = folder("Colliders")
	GROUND.FilterDescendantsInstances = { workspace.Terrain }
	model.Parent = workspace
	backup()
	paint(X0, X1, Z0, Z1, shape)

	local back = { x = -78, z = -196, y = 34, facing = 285, foot = 285 }
	local right = { x = 104, z = -150, y = 0, facing = 215, foot = 215 }
	ctx.trees = { HERO, back, right }
	back.y = ground(back.x, back.z) - 0.5
	right.y = ground(right.x, right.z) - 1.5

	-- ramp from the path to the lowest deck
	local rx, rz = polar(HERO, HERO.facing, 41.5)
	local ramp = folder("Ramp")
	kit("stair-straight", rx, 0.2, rz, HERO.facing + 90, ramp)
	for _, side in { -1, 1 } do
		local a = math.rad(HERO.facing + 90)
		local lx, lz = rx + side * 7.6 * math.cos(a), rz - side * 7.6 * math.sin(a)
		lanternLight(kit("lantern-post", lx, 0, lz, 0, ramp), 20)
	end
	local hero = table.clone(HERO)
	hero.trunks, hero.crown = 2, "tree-crown-green"
	hero.helix = {
		{ "ring", 0, 8, "open" },
		{ "ring", 1, 8 },
		{ "ring", 2, 8 },
		{ "ring", 3, 8 },
		{ "stair", 1, 8 },
		{ "stair", 2, 16 },
		{ "ring", 3, 24 },
		{ "stair", 0, 24 },
		{ "ring", 1, 32 },
		{ "ring", 2, 32 },
	}
	hero.limbs = {
		{ 48, 170, "tree-crown-lobe-green" },
		{ 48, 235, "tree-crown-lobe-gold" },
		{ 44, 285, "tree-crown-lobe-green" },
		{ 40, 330, "tree-crown-lobe-green" },
		{ 48, 20, "tree-crown-green" },
		{ 48, 90, "tree-crown-green" },
	}
	giant("HeroTree", hero)
	sunlitLeaves(ctx.lobes)
	back.trunks, back.crown = 1, "tree-crown-blossom"
	back.helix = {
		{ "stair", 0, 0 },
		{ "stair", 1, 8 },
		{ "stair", 2, 16 },
		{ "stair", 3, 24 },
		{ "ring", 0, 32 },
		{ "ring", 1, 32 },
		{ "ring", 3, 32 },
	}
	back.limbs = {
		{ 36, 330, "tree-crown-lobe-blossom" },
		{ 36, 210, "tree-crown-lobe-blossom" },
		{ 40, 270, "tree-crown-lobe-blossom" },
		{ 40, 90, "tree-crown-green" },
	}
	giant("BackTree", back)
	right.trunks, right.crown = 2, "tree-crown-gold"
	right.helix = {
		{ "stair", 0, 0 },
		{ "stair", 1, 8 },
		{ "stair", 2, 16 },
		{ "stair", 3, 24 },
		{ "ring", 0, 32 },
		{ "ring", 1, 32 },
		{ "ring", 3, 32 },
	}
	right.limbs = {
		{ 56, 160, "tree-crown-green" },
		{ 52, 230, "tree-crown-lobe-gold" },
		{ 56, 300, "tree-crown-green" },
		{ 60, 40, "tree-crown-green" },
	}
	giant("RightTree", right)
	task.wait()

	local paths = folder("Flagstones")
	flagstones(PATH, 18, paths)
	flagstones(SIDE_PATH, 8.5, paths)
	flagstones(FAR_PATH, 8.5, paths)
	local ring = {}
	for a = 0, 360, 30 do
		table.insert(
			ring,
			{ POOL.x + POOL.ring * math.cos(math.rad(a)), POOL.z + POOL.ring * math.sin(math.rad(a)) }
		)
	end
	flagstones(ring, 6, paths)

	local water = folder("Water")
	for _, spec in FALLS do
		fall(spec, water)
	end
	kit("bridge-arched-32", -34, 0.1, -88, 90, folder("Bridge"))
	local arch = folder("RootArch")
	kit("root-arch", -84, ground(-84, -92) - 0.6, -92, 90, arch)
	heroPieces()
	moonGlade()
	mountains()
	local rocks = cliffs()
	local trees = forest()
	local plants = meadow()

	local air = folder("Air")
	-- fill light below the hero canopy, which shades the front of its own tree
	local fill = part({
		Name = "CanopyFill",
		Size = Vector3.one,
		CFrame = ctx.at * CFrame.new(8, 30, -38),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	}, air)
	make(
		"PointLight",
		{ Color = Color3.fromRGB(255, 226, 184), Brightness = 0.6, Range = 60, Shadows = false },
		fill
	)
	petals(0, 26, -20, Vector3.new(60, 4, 70), 16, air)
	petals(-40, 30, -90, Vector3.new(60, 4, 80), 14, air)
	shaft(Vector3.new(6, 62, -60), Vector3.new(-8, 0, -34), 4, 13, air)
	shaft(Vector3.new(-2, 60, -70), Vector3.new(-17, 0, -48), 3, 10, air)
	shaft(Vector3.new(14, 62, -48), Vector3.new(4, 0, -20), 2, 8, air)

	part({
		Class = "SpawnLocation",
		Name = "Spawn",
		Size = Vector3.new(6, 1, 6),
		CFrame = ctx.at * CFrame.new(0, 0.1, 0),
		Transparency = 1,
		CanCollide = false,
		Neutral = true,
		Duration = 0,
		Enabled = true,
	}, model)
	local station, cleared = shrineStation()
	return string.format(
		"built: %d cliff rocks, %d forest trees, %d plants, %d instances (shrine station %d, %d old parts cleared)",
		rocks,
		trees,
		plants,
		#model:GetDescendants(),
		station,
		cleared
	)
end

function M.remove()
	local model = workspace:FindFirstChild(SCENE)
	if model then
		model:Destroy()
	end
	local old = ServerStorage:FindFirstChild(BACKUP)
	if old then
		local c = old:GetAttribute("corner")
		workspace.Terrain:PasteRegion(old, Vector3int16.new(c.X, c.Y, c.Z), true)
		old:Destroy()
	end
	local loaded = ServerStorage:FindFirstChild(TEMPLATES)
	if loaded then
		loaded:Destroy()
	end
	return if model or old or loaded then "removed" else "nothing to remove"
end

-- global mood ---------------------------------------------------------------------------------------------------------
local GRASS, ROCK, SAND =
	Color3.fromRGB(104, 158, 62), Color3.fromRGB(96, 95, 114), Color3.fromRGB(168, 158, 140)
local LOOK = {
	Lighting = {
		LightingStyle = Enum.LightingStyle.Realistic,
		PrioritizeLightingQuality = true,
		ClockTime = 9.6,
		GeographicLatitude = 58,
		Brightness = 2.35,
		Ambient = Color3.fromRGB(136, 126, 144),
		OutdoorAmbient = Color3.fromRGB(172, 160, 180),
		ColorShift_Top = Color3.fromRGB(255, 226, 190),
		ColorShift_Bottom = Color3.fromRGB(0, 0, 0),
		EnvironmentDiffuseScale = 1,
		EnvironmentSpecularScale = 0.4,
		ExposureCompensation = -0.05,
		ShadowSoftness = 0.25,
		GlobalShadows = true,
	},
	Terrain = {
		WaterColor = Color3.fromRGB(44, 126, 176),
		WaterTransparency = 0.5,
		WaterReflectance = 0.45,
		WaterWaveSize = 0.12,
		WaterWaveSpeed = 9,
		Decoration = false,
	},
	Effects = {
		{
			"Atmosphere",
			{
				Density = 0.36,
				Offset = 0.05,
				Color = Color3.fromRGB(246, 216, 228),
				Decay = Color3.fromRGB(226, 180, 200),
				Glare = 0.2,
				Haze = 1.7,
			},
		},
		{ "Sky", { CelestialBodiesShown = false } },
		{
			"ColorCorrectionEffect",
			{
				Brightness = 0.02,
				Contrast = 0.08,
				Saturation = 0.08,
				TintColor = Color3.fromRGB(255, 247, 246),
			},
		},
		{ "BloomEffect", { Intensity = 0.45, Size = 26, Threshold = 1.5 } },
		{ "SunRaysEffect", { Intensity = 0.1, Spread = 0.8 } },
	},
	Colors = {
		{ Enum.Material.Grass, GRASS },
		{ Enum.Material.Concrete, ROCK },
		{ Enum.Material.Sand, SAND },
	},
}

function M.mood()
	if ServerStorage:FindFirstChild(MOOD) then
		M.unmood()
	end
	local old = make("Folder", { Name = MOOD }, ServerStorage)
	local t = workspace.Terrain
	local saved = make("Configuration", { Name = "Values" }, old)
	for key, value in LOOK.Lighting do
		saved:SetAttribute(
			"L_" .. key,
			if typeof(Lighting[key]) == "EnumItem" then Lighting[key].Name else Lighting[key]
		)
		Lighting[key] = value
	end
	for key, value in LOOK.Terrain do
		saved:SetAttribute("T_" .. key, t[key])
		t[key] = value
	end
	for _, entry in LOOK.Colors do
		saved:SetAttribute("C_" .. entry[1].Name, t:GetMaterialColor(entry[1]))
		t:SetMaterialColor(entry[1], entry[2])
	end
	for _, entry in LOOK.Effects do
		for _, child in Lighting:GetChildren() do
			if child.ClassName == entry[1] then
				child.Parent = old
			end
		end
		make(entry[1], entry[2], Lighting):SetAttribute("ElfGlade", true)
	end
	for _, child in t:GetChildren() do
		if child:IsA("Clouds") then
			child.Parent = old
		end
	end
	make("Clouds", { Cover = 0.52, Density = 0.5, Color = Color3.fromRGB(255, 240, 246) }, t):SetAttribute(
		"ElfGlade",
		true
	)
	return "mood set"
end

function M.unmood()
	local old = ServerStorage:FindFirstChild(MOOD)
	if not old then
		return "no mood to undo"
	end
	local t = workspace.Terrain
	for _, home in { Lighting, t } do
		for _, child in home:GetChildren() do
			if child:GetAttribute("ElfGlade") then
				child:Destroy()
			end
		end
	end
	for key, value in old.Values:GetAttributes() do
		local kind, name = key:match("^(%u)_(.+)$")
		if kind == "L" then
			Lighting[name] = value
		elseif kind == "T" then
			t[name] = value
		else
			t:SetMaterialColor(Enum.Material[name], value)
		end
	end
	for _, child in old:GetChildren() do
		if child.Name ~= "Values" then
			child.Parent = if child:IsA("Clouds") then t else Lighting
		end
	end
	old:Destroy()
	return "mood undone"
end

function M.camera(origin, view)
	local cam = workspace.CurrentCamera
	origin = origin or Vector3.zero
	cam.FieldOfView = 70
	local from, to = Vector3.new(-1, 10.5, 13), Vector3.new(3, 12.5, -40)
	if view == "shrine" then
		from, to = Vector3.new(0.5, 13.5, 162), Vector3.new(-0.5, 3, 124)
	end
	cam.CFrame = CFrame.lookAt(origin + from, origin + to)
	return "camera set"
end

return M
