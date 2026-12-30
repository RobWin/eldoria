--[[
	Eldoria - replaces the old trees of the combined place "Vier Reiche" with the toy trees (env-toy-*)
	(Studio tool, NOT shipped, not mapped in any project file). Edit mode only, no other module needed.

	RUN     Paste this whole file into the command bar / execute-code tool and replace the last line "return M" by the call:
	          return M.dryRun()
	          return M.apply({ sectors = { "humans/Sektor_03_07" } })      a trial
	          return M.apply({ templates = true })                         every saved tree and the client forest
	          return M.dryRun({ villages = true })                         the trees of the villages, then M.apply
	        or mount it as ServerStorage._VR_Tools.ToyTrees and require it. LoadAsset needs the login of the asset owner.

	  M.dryRun(opts?)  writes and loads nothing -> { ok, trees, marked, counts = { [name] = { [asset] = n } }, clamped,
	                   keptOldWidth, floorCases + floorList, widest (up to 20), tooWide, unmapped + unmappedList,
	                   withoutTrunk, segments = { [realm] = n }, templates = { .. }, sizes in studs }
	  M.apply(opts?)   -> the same, plus changed, changedTemplates, remaining (old trees left in the whole place),
	                   remainingTemplates. Can be run again: what carries Spielzeug = true is skipped, a tree that an
	                   interrupted run left half done is finished from its record.
	  OPTS    sectors    list of "<realm>/Sektor_XX_YY", nil = all
	          templates  true = also ReplicatedStorage.EldoriaForestScatter.Baum_*  (dryRun always reports them)
	          maxTrunk   accepted collider width instead of 20. apply() refuses, and changes nothing, when one is wider.
	          batch      trees between two task.wait(), default 50
	          villages   true = only the trees below workspace.VierReiche, see VILLAGES; not together with sectors, templates
	RESULT  { ok = true, .. } or { ok = false, error = text }. Plain tables, numbers and strings only.

	TREE    Mesh, size, colour and texture change in place. The old height, the middle of the bottom and the yaw stay.
	Asset: family (attribute Familie, else the name), size (the name, else the height), season (VorFarbe, else Color).
	SNOW    only conifers of the dwarves that stand on Snow or Glacier, and the frost birches. Templates stand nowhere.
	TRUNK   The collider follows the trunk proxy of the asset spec and keeps its bottom and its place. It ends PATH_GAP
	studs before the nearest footpath (all realms), but never gets narrower than it was: floorList names those trees.
	No footpaths in one of the realms = error, because then nothing could be kept free.
	RECORD  At each part: ToyVorMesh, ToyVorSize, ToyVorColor, ToyVorCFrame, ToyVorTrunkSize, ToyVorTrunkCFrame (template:
	ToyVorTrunkSize = TrunkHeight, Trunk, Trunk), where needed ToyVorTexture, ToyVorPaint and ToyVorLook = name of the
	SurfaceAppearance in ServerStorage.VR_ToyTreeBackup. There is no undo function yet.
	vr_forestscatter (unify, restore) and vr_landscape (repair, grow) leave trees with Spielzeug = true alone.

	VILLAGES  { villages = true } handles the MeshParts "<Name> | MOD mesh" below workspace.VierReiche and nothing else.
	RESULT    also: remaining (villages only, with the skipped trees), untouched and unmappedNames = { [name] = n },
	          extraParts = { [name] = n } (glow1 and the like of a swapped tree, they stay visible), collideMeshes,
	          skippedCollide, blocked, scaled, tilted, keptForBuilding, each with a complete ..List; obstacles.
	COLLIDER  Only the TrunkCollider in a model that holds no other tree. It keeps its old width when the new one would
	          run into a part it did not touch before. A tree without one gets none. A mesh that collides itself loses
	          that (ToyVorCollide) when it has a solid TrunkCollider, else the tree is left alone (skippedCollide).
	BUILDING  If the visible trunk would run into a part that the old trunk did not touch, the tree shrinks to 0.75
	          (ToyVorScale, always recorded); if that does not help the old tree stays (blocked). Parts are compared by
	          their boxes. Plants, rocks, invisible parts without collision and everything that ends less than
	          GROUND_STEP above the foot (paving, floors) do not count.
	TILTED    More than 5 degrees: the full rotation stays, height and foot are measured along the tree.
	SNOW      "(snow)" in the name, or a conifer on Snow or Glacier in any realm.
	Lune test: tests/studio-tools/toytrees.test.luau
]]

local M = {}

local REALMS = { "humans", "elves", "dwarves", "orcs" }
local NATURE = "VierReiche_Natur"
local TEMPLATES = "EldoriaForestScatter"
local BACKUP = "VR_ToyTreeBackup"
local PATH_GAP = 2.5 + 1 -- half a footpath and one stud
local MAX_TRUNK = 20
local LIST = 20 -- entries per list in the report

-- Upload id (assets/catalog/roblox-vegetation-asset-ids.md); height, width, trunk width and trunk height in studs from
-- dimensions and collision.proxies of assets/specs/<name>.json. Only their ratios are used.
local ASSETS = {
	["env-toy-broadleaf-small-summer"] = { 117646703447961, 13, 13.298, 3.72, 4.53 },
	["env-toy-broadleaf-small-spring"] = { 118568242567718, 13.368, 13.298, 3.72, 4.53 },
	["env-toy-broadleaf-small-autumn"] = { 114425171866629, 13, 13.298, 3.72, 4.53 },
	["env-toy-broadleaf-small-snow"] = { 118236776007518, 13, 12.58, 3.72, 4.53 },
	["env-toy-broadleaf-small-burnt"] = { 128374277707741, 13, 11.589, 3.72, 4.53 },
	["env-toy-broadleaf-medium-summer"] = { 92840385172876, 27, 27.62, 7.73, 9.42 },
	["env-toy-broadleaf-medium-spring"] = { 106163257698803, 27.764, 27.62, 7.73, 9.42 },
	["env-toy-broadleaf-medium-autumn"] = { 73657250449639, 27, 27.62, 7.73, 9.42 },
	["env-toy-broadleaf-medium-snow"] = { 122096183260288, 27, 26.127, 7.73, 9.42 },
	["env-toy-broadleaf-medium-burnt"] = { 123458378188426, 27, 24.07, 7.73, 9.42 },
	["env-toy-broadleaf-large-summer"] = { 109101832934232, 38, 38.873, 10.89, 13.26 },
	["env-toy-broadleaf-large-spring"] = { 119843834202508, 39.075, 38.873, 10.89, 13.26 },
	["env-toy-broadleaf-large-autumn"] = { 138744011810306, 38, 38.873, 10.89, 13.26 },
	["env-toy-broadleaf-large-snow"] = { 82497250608285, 38, 36.771, 10.89, 13.26 },
	["env-toy-broadleaf-large-burnt"] = { 117205901877070, 38, 33.877, 10.89, 13.26 },
	["env-toy-conifer-small-summer"] = { 129378339947176, 14, 8.608, 2, 3.1 },
	["env-toy-conifer-small-spring"] = { 125127149288527, 14, 8.744, 2, 3.1 },
	["env-toy-conifer-small-autumn"] = { 80530226189041, 14, 8.608, 2, 3.1 },
	["env-toy-conifer-small-snow"] = { 107197374636731, 14, 8.486, 2, 3.1 },
	["env-toy-conifer-medium-summer"] = { 139392688595491, 26, 15.986, 3.71, 5.76 },
	["env-toy-conifer-medium-spring"] = { 84578152339192, 26, 16.238, 3.71, 5.76 },
	["env-toy-conifer-medium-autumn"] = { 129399075695046, 26, 15.986, 3.71, 5.76 },
	["env-toy-conifer-medium-snow"] = { 78281215813676, 26, 15.76, 3.71, 5.76 },
	["env-toy-conifer-large-summer"] = { 121777590513324, 45, 27.667, 6.43, 9.96 },
	["env-toy-conifer-large-spring"] = { 83171990763864, 45, 28.105, 6.43, 9.96 },
	["env-toy-conifer-large-autumn"] = { 119742932762735, 45, 27.667, 6.43, 9.96 },
	["env-toy-conifer-large-snow"] = { 123427803701903, 45, 27.278, 6.43, 9.96 },
	["env-toy-birch-a"] = { 84451487130879, 28.501, 9.255, 2.2, 18 },
	["env-toy-birch-b"] = { 138551681945130, 19.435, 14.033, 2, 12 },
	["env-toy-elf-silverleaf-tree-a"] = { 98789990278053, 35.727, 29.797, 4.4, 21 },
	["env-toy-elf-silverleaf-tree-b"] = { 107730962017952, 42.598, 17.56, 3.4, 28 },
	-- villages only
	["env-toy-oak-large-a"] = { 102541649472448, 37, 39.008, 10, 26 },
	["env-toy-oak-small-a"] = { 92439538092860, 12.758, 13.542, 3.6, 7 },
	["env-toy-birch-small-a"] = { 115010487769059, 11.131, 5.883, 1.4, 6 },
	["env-toy-spruce-small-a"] = { 89526317735217, 14, 8.869, 2.2, 3 },
	["env-toy-fruit-tree-a"] = { 116583098691263, 13.145, 14.313, 3, 6 },
	["env-toy-willow-a"] = { 92670139865077, 18.527, 22.386, 4.6, 9 },
	["env-toy-elf-moon-willow-a"] = { 85426799429873, 25.801, 32.958, 5.3, 17 },
	["env-toy-elf-lumen-blossom-tree-a"] = { 72441098333671, 19.596, 26.63, 3.6, 12 },
	["env-toy-elf-silver-sapling-a"] = { 115657264402724, 13.369, 9.09, 1.9, 6.4 },
}
local NOMINAL = {
	broadleaf = { { "small", 13 }, { "medium", 27 }, { "large", 38 } },
	conifer = { { "small", 14 }, { "medium", 26 }, { "large", 45 } },
}

local SUFFIX = " | MOD mesh"
-- Name of the MeshPart without SUFFIX -> family.
local FAMILY = {
	["Broadleaf Oak A"] = "broadleaf",
	["Broadleaf Oak B"] = "broadleaf",
	["Birch A"] = "broadleaf",
	["Birch B"] = "broadleaf",
	["Blossom Tree"] = "broadleaf",
	["Silverleaf Tree A"] = "broadleaf",
	["Silverleaf Tree B"] = "broadleaf",
	["Silverleaf Sapling"] = "broadleaf",
	["Frost Birch"] = "broadleaf",
	["Spruce small"] = "conifer",
	["Spruce large"] = "conifer",
	["Mountain Pine B"] = "conifer",
	["Gnarled Dead Tree A"] = "burnt",
	["Gnarled Dead Tree B"] = "burnt",
	["Charred Tree A"] = "burnt",
	["Thorn Tree"] = "burnt",
}
local OWN_ASSET = {
	["Birch A"] = "env-toy-birch-a",
	["Birch B"] = "env-toy-birch-b",
	["Silverleaf Tree A"] = "env-toy-elf-silverleaf-tree-a",
	["Silverleaf Tree B"] = "env-toy-elf-silverleaf-tree-b",
	["Silverleaf Sapling"] = "env-toy-elf-silverleaf-tree-a", -- the compact one; the slim b would be a pole
}
-- vr_landscape.repair gave several species the same mesh, so for templates the realm decides: { elves, all others }.
local MESH_NAME = {
	["107267292667142"] = { "Silverleaf Tree A", "Broadleaf Oak A" },
	["111355945067939"] = { "Broadleaf Oak B", "Broadleaf Oak B" },
	["91388072772592"] = { "Silverleaf Tree B", "Birch A" },
	["131282044518679"] = { "Blossom Tree", "Birch B" },
	["116896149781494"] = { "Silverleaf Sapling", "Silverleaf Sapling" },
	["124371315304496"] = { "Spruce small", "Spruce small" },
}

local VILLAGES = "VierReiche"
local OUTSIDE = { [NATURE] = true, VR_Showcase = true, ElflandPack_City = true }
local TILT = 5 -- degrees
local SMALLER = 0.75
local GROUND_STEP = 1.5
local OLD_TRUNK = 0.09 -- trunk / crown width and
local OLD_TRUNK_HEIGHT = 0.4 -- trunk / tree height of the old trees (addTrunk in vegetation.luau)
-- Name without SUFFIX and "(snow)" -> asset, "broadleaf" | "conifer", or the season of a broadleaf tree.
local VILLAGE = {
	["Broadleaf Oak A"] = "broadleaf",
	["Broadleaf Oak B"] = "broadleaf",
	["Broadleaf Oak C"] = "env-toy-oak-large-a",
	["Birch A"] = "env-toy-birch-a",
	["Birch B"] = "env-toy-birch-b",
	["Spruce small"] = "conifer",
	["Spruce large"] = "conifer",
	["Mountain Pine B"] = "conifer",
	["Apple Tree"] = "env-toy-fruit-tree-a",
	["Moon Willow"] = "env-toy-elf-moon-willow-a",
	["Lumen Blossom Tree"] = "env-toy-elf-lumen-blossom-tree-a",
	["Weeping Willow"] = "env-toy-willow-a",
	["Autumn Maple A"] = "autumn",
	["Autumn Maple B"] = "autumn",
	["Blossom Tree"] = "spring",
	["Frost Birch"] = "snow",
	["Silverleaf Tree A"] = "env-toy-elf-silverleaf-tree-a",
	["Silverleaf Tree B"] = "env-toy-elf-silverleaf-tree-b",
	["Birch Sapling"] = "env-toy-birch-small-a",
	["Oak Sapling"] = "env-toy-oak-small-a",
	["Spruce Sapling"] = "env-toy-spruce-small-a",
	["Mountain Pine Sapling"] = "env-toy-spruce-small-a",
	["Silverleaf Sapling"] = "env-toy-elf-silver-sapling-a",
	["Charred Tree A"] = "burnt",
	["Charred Tree B"] = "burnt",
	["Charred Dead Tree A"] = "burnt",
	["Charred Dead Tree B"] = "burnt",
	["Scorched Oak"] = "burnt",
	["Gnarled Dead Tree A"] = "burnt",
	["Gnarled Dead Tree B"] = "burnt",
	["Thorn Tree"] = "burnt",
}
local UNTOUCHED = { ["Ancient Oak"] = true, ["Giant Lumen Tree"] = true }
local function set(text)
	local out = {}
	for _, word in string.split(text, " ") do
		out[word] = true
	end
	return out
end
local TREE_WORDS = set("tree trees oak birch spruce pine willow maple sapling fir larch conifer broadleaf")
local NO_TREE_WORDS = set("bush bushes shrub stump stumps litter log logs root roots branch")
-- Never an obstacle: by name of a part unless it also has a BUILT word, or by name of any folder or model above it.
local PLANT_WORDS = set(
	"tree trees sapling bush bushes shrub stump litter roots root branch hazel holly fern grass heather bramble ivy vine "
		.. "moss lily reeds cattails flower daisy poppy bluebell buttercup foxglove lavender clover sunflower mushroom "
		.. "mushrooms thorns thorn scrub edelweiss gentian lichen moonbell starflower crops rock rocks boulder pebbles "
		.. "crop furrow flowers meadow wildflower"
)
local BUILT_WORDS = set(
	"wall house hall hut roof tower gate fence door beam plank stair stairs bridge floor palisade platform deck"
)
local PLANT_FOLDERS = {
	[NATURE] = true,
	Dunkelwald_Pflanzen = true,
	Ambiente_VierReiche = true,
	EldoriaForestFloor = true,
	EldoriaForestTrees = true,
}
local PLANT_PREFIX = { "env-veg-", "env-toy-", "env-peak-" }

local function fail(message)
	return { ok = false, error = message }
end

local function round(value)
	return math.floor(value * 100 + 0.5) / 100
end

-- ---------------------------------------------------------------------------------------------- pure rules

-- "Birch A | MOD mesh" -> "Birch A"; nil for everything that does not end like that.
function M.baseName(partName)
	local name = string.gsub(partName, "%.%d+$", "")
	if string.sub(name, -#SUFFIX) ~= SUFFIX then
		return nil
	end
	return string.sub(name, 1, -#SUFFIX - 1)
end

-- "autumn" | "spring" | "summer" from a part colour (vr_landscape.LEAF and PINK).
function M.seasonOf(color)
	if color ~= nil then
		local r, g, b = color.R, color.G, color.B
		if r > g and g > b and r - b > 0.25 and g < r * 0.85 then
			return "autumn"
		elseif r > b and b > g and r - g > 0.15 then
			return "spring"
		end
	end
	return "summer"
end

-- The name decides while the height is within half and double of that size, else the nearest size.
function M.sizeOf(kind, height, name)
	local list = NOMINAL[kind]
	local word = string.lower(name or "")
	local said = if string.find(word, "small", 1, true) or string.find(word, "sapling", 1, true)
		then list[1]
		elseif string.find(word, "large", 1, true) then list[3]
		else nil
	if said ~= nil and height >= said[2] / 2 and height <= said[2] * 2 then
		return said[1]
	end
	local best, bestOff = list[1], math.huge
	for _, entry in list do
		local off = math.abs(math.log(height / entry[2]))
		if off < bestOff then
			best, bestOff = entry, off
		end
	end
	return best[1]
end

-- tree = { name?, family?, height, color?, realm?, onSnow?, swapped? } -> asset name, or nil when it is no known tree.
-- swapped = vr_forestscatter.unify changed the mesh, so the size in the name says nothing any more.
function M.assetFor(tree)
	local name = tree.name or ""
	local family = tree.family or FAMILY[name]
	local sizeName = if tree.swapped then nil else name
	if family == "burnt" then
		return "env-toy-broadleaf-" .. M.sizeOf("broadleaf", tree.height, sizeName) .. "-burnt"
	elseif family ~= "broadleaf" and family ~= "conifer" then
		return nil
	elseif family == "broadleaf" and OWN_ASSET[name] then
		return OWN_ASSET[name]
	end
	local season = M.seasonOf(tree.color)
	if name == "Blossom Tree" then
		season = "spring"
	end
	local frosty = family == "broadleaf" and name == "Frost Birch"
	local snowed = family == "conifer" and tree.realm == "dwarves" and tree.onSnow
	if frosty or snowed then
		season = "snow"
	end
	return "env-toy-" .. family .. "-" .. M.sizeOf(family, tree.height, sizeName) .. "-" .. season
end

-- learned = { [mesh number] = name } from the saved trees, for meshes MESH_NAME does not know.
function M.templateName(meshNumber, realm, learned)
	local known = MESH_NAME[meshNumber]
	if known ~= nil then
		return known[if realm == "elves" then 1 else 2]
	end
	return if learned then learned[meshNumber] else nil
end

-- "x,z,x,z,.." -> list of { x0, z0, x1, z1 }, or nil when the text is broken.
function M.segments(text)
	local numbers = {}
	for _, word in string.split(text, ",") do
		local number = tonumber(word)
		if number == nil or number ~= number or math.abs(number) == math.huge then
			return nil
		end
		table.insert(numbers, number)
	end
	if #numbers % 2 ~= 0 then
		return nil
	end
	local out = {}
	for i = 1, #numbers - 3, 2 do
		table.insert(out, { numbers[i], numbers[i + 1], numbers[i + 2], numbers[i + 3] })
	end
	return out
end

function M.pathDistance(segments, x, z)
	local best = math.huge
	for _, s in segments do
		local dx, dz = s[3] - s[1], s[4] - s[2]
		local length = dx * dx + dz * dz
		local t = if length > 0 then math.clamp(((x - s[1]) * dx + (z - s[2]) * dz) / length, 0, 1) else 0
		local ox, oz = x - s[1] - dx * t, z - s[2] - dz * t
		best = math.min(best, ox * ox + oz * oz)
	end
	return math.sqrt(best)
end

-- Collider width -> width, "clamped" | "floor" (the path asks for less than the old width) | "old" | nil
function M.trunkWidth(wanted, old, distance)
	local room = 2 * (distance - PATH_GAP)
	if wanted <= room then
		return math.max(wanted, old), if wanted < old then "old" else nil
	elseif room < old then
		return old, "floor"
	end
	return room, "clamped"
end

-- Trunk width and height of an asset at a tree height.
function M.proxyFor(asset, height)
	local spec = ASSETS[asset]
	return spec[4] / spec[2] * height, spec[5] / spec[2] * height
end

M.ASSETS = ASSETS

local function hasWord(name, words)
	for word in string.gmatch(string.lower(name), "%a+") do
		if words[word] then
			return true
		end
	end
	return false
end

-- "Spruce large (snow)" -> "Spruce large", true
function M.villageName(name)
	local plain, count = string.gsub(name, "%s*%(snow%)", "")
	return plain, count > 0
end

-- tree = { name, height, color?, onSnow?, swapped? } -> asset name or nil
function M.villageAssetFor(tree)
	local name, snowed = M.villageName(tree.name or "")
	local rule = VILLAGE[name]
	if rule == nil or ASSETS[rule] ~= nil then
		return rule
	end
	local kind, season = "broadleaf", rule
	if rule == "conifer" or rule == "broadleaf" then
		kind = rule
		season = if snowed or (kind == "conifer" and tree.onSnow) then "snow" else M.seasonOf(tree.color)
	end
	return "env-toy-"
		.. kind
		.. "-"
		.. M.sizeOf(kind, tree.height, if tree.swapped then nil else name)
		.. "-"
		.. season
end

-- "tree" = swapped in the villages, "untouched", "unmapped" = looks like a tree, nil = something else
function M.villageKind(name)
	local plain = M.villageName(name)
	if VILLAGE[plain] ~= nil then
		return "tree"
	elseif UNTOUCHED[plain] then
		return "untouched"
	end
	return if hasWord(plain, TREE_WORDS) and not hasWord(plain, NO_TREE_WORDS) then "unmapped" else nil
end

function M.isPlant(partName)
	local name = M.villageName(string.match(partName, "^(.-) | MOD") or partName)
	if VILLAGE[name] ~= nil or UNTOUCHED[name] then
		return true
	end
	return hasWord(name, PLANT_WORDS) and not hasWord(name, BUILT_WORDS)
end

-- The box seen along its axis nearest to the vertical: that axis (1 X, 2 Y, 3 Z), up, height, width, tilt, foot.
function M.upright(cf, size)
	local axes = {
		{ cf.RightVector, size.X, math.max(size.Y, size.Z) },
		{ cf.UpVector, size.Y, math.max(size.X, size.Z) },
		{ cf.LookVector, size.Z, math.max(size.X, size.Y) },
	}
	local best = 2
	for i, axis in axes do
		if math.abs(axis[1].Y) > math.abs(axes[best][1].Y) + 1e-4 then
			best = i
		end
	end
	local up, height = axes[best][1], axes[best][2]
	if up.Y < 0 then
		up = up * -1
	end
	return {
		axis = best,
		up = up,
		height = height,
		width = axes[best][3],
		tilt = math.deg(math.acos(math.min(1, up.Y))),
		foot = cf.Position - up * (height / 2),
	}
end

-- Two turned boxes; touching is no overlap.
function M.boxesOverlap(a, b)
	local ax = { a.cf.RightVector, a.cf.UpVector, a.cf.LookVector }
	local bx = { b.cf.RightVector, b.cf.UpVector, b.cf.LookVector }
	local ah = { a.size.X / 2, a.size.Y / 2, a.size.Z / 2 }
	local bh = { b.size.X / 2, b.size.Y / 2, b.size.Z / 2 }
	local offset = b.cf.Position - a.cf.Position
	local function apart(line)
		local length = line.Magnitude
		if length < 1e-3 then
			return false
		end
		local reach = 0
		for i = 1, 3 do
			reach += ah[i] * math.abs(ax[i]:Dot(line)) + bh[i] * math.abs(bx[i]:Dot(line))
		end
		return math.abs(offset:Dot(line)) >= reach - 0.05 * length
	end
	for i = 1, 3 do
		if apart(ax[i]) or apart(bx[i]) then
			return false
		end
	end
	for i = 1, 3 do
		for j = 1, 3 do
			if apart(ax[i]:Cross(bx[j])) then
				return false
			end
		end
	end
	return true
end

-- Areas are { x0, z0, x1, z1 }. want() opens cells, add() stores an item only in open cells -> stored?, near() finds the
-- items around an area. An item lies in the level whose cells are at least its size, so in four cells at most.
function M.newGrid()
	local steps, levels = { 32, 128, 512, 2048 }, { {}, {}, {}, {} }
	local function visit(level, area, call)
		local step = steps[level]
		for ix = math.floor(area[1] / step), math.floor(area[3] / step) do
			for iz = math.floor(area[2] / step), math.floor(area[4] / step) do
				call(ix * 1000000 + iz)
			end
		end
	end
	local grid = {}
	function grid.want(area)
		for level, cells in levels do
			visit(level, area, function(key)
				cells[key] = cells[key] or {}
			end)
		end
	end
	function grid.add(area, item)
		local level, extent, stored = 1, math.max(area[3] - area[1], area[4] - area[2]), false
		while level < #steps and steps[level] < extent do
			level += 1
		end
		visit(level, area, function(key)
			if levels[level][key] ~= nil then
				table.insert(levels[level][key], item)
				stored = true
			end
		end)
		return stored
	end
	function grid.near(area)
		local out, seen = {}, {}
		for level, cells in levels do
			visit(level, area, function(key)
				for _, item in cells[key] or {} do
					if not seen[item] then
						seen[item] = true
						table.insert(out, item)
					end
				end
			end)
		end
		return out
	end
	return grid
end

-- ---------------------------------------------------------------------------------------------- the place

local lastYield = 0
local function breathe()
	if os.clock() - lastYield > 0.03 then
		task.wait()
		lastYield = os.clock()
	end
end

local function halfExtents(cf, size)
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	return (math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(l.X) * size.Z) / 2,
		(math.abs(r.Y) * size.X + math.abs(u.Y) * size.Y + math.abs(l.Y) * size.Z) / 2,
		(math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(l.Z) * size.Z) / 2
end

-- Also for meshes whose own Y axis lies on the side.
local function yawOf(cf)
	local look, right = cf.LookVector, cf.RightVector
	if look.X * look.X + look.Z * look.Z >= 0.25 then
		return math.atan2(-look.X, -look.Z)
	end
	return math.atan2(-right.Z, right.X)
end

local function meshNumber(id)
	return string.match(tostring(id), "%d+") or tostring(id)
end

local terrainParams = nil
local function standsOnSnow(x, bottom, z)
	if terrainParams == nil then
		terrainParams = RaycastParams.new()
		terrainParams.FilterType = Enum.RaycastFilterType.Include
		terrainParams.FilterDescendantsInstances = { workspace.Terrain }
		terrainParams.IgnoreWater = true
	end
	-- First from just above the foot, because rock may hang over the tree.
	local hit = workspace:Raycast(Vector3.new(x, bottom + 20, z), Vector3.new(0, -60, 0), terrainParams)
		or workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), terrainParams)
	return hit ~= nil and (hit.Material == Enum.Material.Snow or hit.Material == Enum.Material.Glacier)
end

local function readPaths(nature)
	local all, counts = {}, {}
	for _, realm in REALMS do
		local folder = nature:FindFirstChild(realm .. "_Pfade")
		if folder == nil then
			return nil, nil, NATURE .. "." .. realm .. "_Pfade is missing: footpaths could not be kept free"
		end
		counts[realm] = 0
		for _, value in folder:GetChildren() do
			if value:IsA("StringValue") and string.sub(value.Name, 1, 5) == "Pfad_" then
				local list = M.segments(value.Value)
				if list == nil then
					return nil, nil, realm .. "_Pfade." .. value.Name .. " is not a list of x,z pairs"
				end
				for _, segment in list do
					table.insert(all, segment)
				end
				counts[realm] += #list
			end
		end
		if counts[realm] == 0 then
			return nil, nil, realm .. "_Pfade has no segments: footpaths could not be kept free"
		end
	end
	return all, counts, nil
end

-- Every saved tree { part, trunk?, name, realm, sector, marked } and the names of meshes with a trunk that are unknown.
local function readTrees(nature)
	local trees, unknown = {}, {}
	for _, realm in REALMS do
		local root = nature:FindFirstChild(realm)
		for _, sector in if root then root:GetChildren() else {} do
			for _, part in sector:GetDescendants() do
				breathe()
				if not part:IsA("MeshPart") then
					continue
				end
				local model, trunk = part.Parent, nil
				while model ~= sector and trunk == nil do
					trunk = model:FindFirstChild("TrunkCollider")
					model = model.Parent
				end
				local name = M.baseName(part.Name)
				if name ~= nil and FAMILY[name] ~= nil then
					table.insert(trees, {
						part = part,
						trunk = trunk,
						name = name,
						realm = realm,
						sector = realm .. "/" .. sector.Name,
						marked = part:GetAttribute("Spielzeug") == true,
					})
				elseif trunk ~= nil then
					table.insert(unknown, realm .. "/" .. sector.Name .. ": " .. part.Name)
				end
			end
		end
	end
	return trees, unknown
end

-- { [mesh number] = most frequent tree name }, only from trees that still have the mesh of their name.
local function learnNames(trees)
	local counts, out = {}, {}
	for _, tree in trees do
		if tree.part:GetAttribute("VorMesh") == nil then
			local key = meshNumber(tree.part:GetAttribute("ToyVorMesh") or tree.part.MeshId)
			counts[key] = counts[key] or {}
			counts[key][tree.name] = (counts[key][tree.name] or 0) + 1
		end
	end
	for key, names in counts do
		local best = nil
		for name, count in names do
			if best == nil or count > names[best] or (count == names[best] and name < best) then
				best = name
			end
		end
		out[key] = best
	end
	return out
end

local function familyAttribute(tree)
	local inst = tree.part
	while inst ~= nil and inst.Name ~= NATURE do
		local family = inst:GetAttribute("Familie")
		if family ~= nil then
			return family
		end
		inst = inst.Parent
	end
	return nil
end

-- What a saved tree becomes. After an interrupted run the record counts, not the half-changed part.
local function planTree(tree, segments)
	local part, trunk = tree.part, tree.trunk
	local size = part:GetAttribute("ToyVorSize") or part.Size
	local cf = part:GetAttribute("ToyVorCFrame") or part.CFrame
	local _, half = halfExtents(cf, size)
	local at = cf.Position
	local plan = { height = 2 * half, bottom = at.Y - half, cf = cf, x = at.X, z = at.Z }
	local family = familyAttribute(tree) or FAMILY[tree.name]
	plan.asset = M.assetFor({
		name = tree.name,
		family = family,
		height = plan.height,
		color = part:GetAttribute("VorFarbe") or part:GetAttribute("ToyVorColor") or part.Color,
		realm = tree.realm,
		onSnow = family == "conifer" and tree.realm == "dwarves" and standsOnSnow(at.X, plan.bottom, at.Z),
		swapped = part:GetAttribute("VorMesh") ~= nil,
	})
	if plan.asset == nil then
		return nil
	end
	if trunk ~= nil then
		-- A cylinder whose X axis points up.
		local oldSize = part:GetAttribute("ToyVorTrunkSize") or trunk.Size
		local oldCf = part:GetAttribute("ToyVorTrunkCFrame") or trunk.CFrame
		local wanted, height = M.proxyFor(plan.asset, plan.height)
		local foot = oldCf.Position
		local oldWidth = math.max(oldSize.Y, oldSize.Z)
		plan.distance = M.pathDistance(segments, foot.X, foot.Z)
		plan.width, plan.limit = M.trunkWidth(wanted, oldWidth, plan.distance)
		plan.oldWidth, plan.wanted = oldWidth, wanted
		plan.trunkSize = Vector3.new(height, plan.width, plan.width)
		plan.trunkCf = oldCf.Rotation + Vector3.new(foot.X, foot.Y - oldSize.X / 2 + height / 2, foot.Z)
	end
	return plan
end

local function planTemplate(part, learned)
	local size = part:GetAttribute("ToyVorSize") or part.Size
	local cf = part:GetAttribute("ToyVorCFrame") or part.CFrame
	local _, half = halfExtents(cf, size)
	local height = part:GetAttribute("Height") or 2 * half
	local realm = part:GetAttribute("Realm")
	local name = M.templateName(meshNumber(part:GetAttribute("ToyVorMesh") or part.MeshId), realm, learned)
	local asset = M.assetFor({
		name = name,
		family = part:GetAttribute("Family"),
		height = height,
		color = part:GetAttribute("ToyVorColor") or part.Color,
		realm = realm,
	})
	if asset == nil then
		return nil
	end
	local width, trunkHeight = M.proxyFor(asset, height)
	return {
		asset = asset,
		name = name,
		height = height,
		bottom = cf.Position.Y - half,
		cf = cf,
		x = cf.Position.X,
		z = cf.Position.Z,
		width = width,
		trunkHeight = trunkHeight,
	}
end

local function templateParts()
	local folder = game:GetService("ReplicatedStorage"):FindFirstChild(TEMPLATES)
	local out = {}
	for _, part in if folder then folder:GetChildren() else {} do
		if part:IsA("MeshPart") and string.match(part.Name, "^Baum_%d+$") then
			table.insert(out, part)
		end
	end
	return out
end

local function noteCollider(report, colliders, tree, limit)
	local plan = tree.plan
	local entry = {
		sector = tree.sector,
		name = tree.name,
		asset = plan.asset,
		x = round(plan.x),
		y = round(plan.bottom),
		z = round(plan.z),
		height = round(plan.height),
		width = round(plan.width),
		oldWidth = round(plan.oldWidth),
		wantedWidth = round(plan.wanted),
		pathDistance = round(plan.distance),
	}
	table.insert(colliders, entry)
	report.tooWide += if plan.width > limit then 1 else 0
	if plan.limit == "clamped" then
		report.clamped += 1
	elseif plan.limit == "old" then
		report.keptOldWidth += 1
	elseif plan.limit == "floor" then
		report.floorCases += 1
		if #report.floorList < LIST then
			table.insert(report.floorList, entry)
		end
	end
end

local function listWidest(report, colliders)
	table.sort(colliders, function(a, b)
		if a.width ~= b.width then
			return a.width > b.width
		end
		return if a.x ~= b.x then a.x < b.x else a.z < b.z
	end)
	for i = 1, math.min(LIST, #colliders) do
		report.widest[i] = colliders[i]
	end
end

-- ---------------------------------------------------------------------------------------------- the villages

-- The trees below workspace.VierReiche { part, name, sector, marked, frame } and what else looks like one. A frame is a
-- folder or model with the number of tree meshes and the trunk colliders anywhere below it.
local function readVillages()
	local trees, found = {}, { unmapped = {}, untouched = {}, extra = {} }
	local function count(list, name)
		list[name] = (list[name] or 0) + 1
	end
	local function visit(inst, frame, sector)
		breathe()
		if OUTSIDE[inst.Name] then
			return
		end
		local inner = frame
		if not inst:IsA("BasePart") then
			inner = { above = frame, isModel = inst:IsA("Model"), trees = 0, trunks = {} }
		elseif inst.Name == "TrunkCollider" then
			local trunk, at = { part = inst, used = false }, frame
			while at ~= nil do
				table.insert(at.trunks, trunk)
				at = at.above
			end
		elseif inst:IsA("MeshPart") then
			local name = M.baseName(inst.Name)
			local kind = M.villageKind(name or inst.Name)
			if name ~= nil and kind ~= nil then
				local at = frame
				while at ~= nil do
					at.trees += 1
					at = at.above
				end
			end
			if name ~= nil and kind == "tree" then
				table.insert(trees, {
					part = inst,
					name = name,
					sector = sector,
					marked = inst:GetAttribute("Spielzeug") == true,
					frame = frame,
				})
			elseif kind == "untouched" then
				count(found.untouched, name or inst.Name)
			else
				local owner = string.match(inst.Name, "^(.-) | MOD")
				if owner ~= nil and M.villageKind(owner) == "tree" then
					count(found.extra, inst.Name)
				elseif kind ~= nil and string.sub(inst.Name, 1, 8) ~= "env-toy-" then
					count(found.unmapped, name or inst.Name)
				end
			end
		end
		for _, child in inst:GetChildren() do
			visit(child, inner, sector)
		end
	end
	local root = workspace:FindFirstChild(VILLAGES)
	for _, child in if root then root:GetChildren() else {} do
		visit(child, nil, child.Name)
	end
	return trees, found
end

-- The nearest collider in the innermost model that has one and holds no other tree; not farther off than the crown.
local function ownTrunk(tree, foot, crown)
	local frame, recorded = tree.frame, tree.part:GetAttribute("ToyVorTrunkCFrame") ~= nil
	while frame ~= nil and frame.trees == 1 do
		local best, bestOff = nil, if recorded then math.huge else math.max(2, crown / 2)
		for _, trunk in if frame.isModel then frame.trunks else {} do
			local at = trunk.part.CFrame.Position
			local off = math.sqrt((at.X - foot.X) ^ 2 + (at.Z - foot.Z) ^ 2)
			if not trunk.used and off <= bestOff then
				best, bestOff = trunk, off
			end
		end
		if best ~= nil then
			best.used = true
			return best.part
		end
		frame = frame.above
	end
	return nil
end

local function areaOf(box)
	local hx, _, hz = halfExtents(box.cf, box.size)
	local at = box.cf.Position
	return { at.X - hx, at.Z - hz, at.X + hx, at.Z + hz }
end

-- The visible trunk of the new tree.
local function trunkBox(plan, scale)
	local width, height = M.proxyFor(plan.asset, plan.fullHeight * scale)
	return { cf = plan.base * CFrame.new(0, height / 2, 0), size = Vector3.new(width, height, width) }
end

local function sizeCollider(plan, width, height)
	local old = plan.oldTrunk
	plan.width = width
	plan.trunkSize = Vector3.new(
		if old.axis == 1 then height else width,
		if old.axis == 2 then height else width,
		if old.axis == 3 then height else width
	)
	plan.trunkCf = plan.oldBox.cf.Rotation + (old.foot + old.up * (height / 2))
end

-- Everything that depends on the size of the tree.
local function scalePlan(plan, scale)
	plan.scale, plan.height = scale, plan.fullHeight * scale
	plan.stand = plan.base * CFrame.new(0, plan.height / 2, 0)
	if plan.oldTrunk ~= nil then
		local wanted, height = M.proxyFor(plan.asset, plan.height)
		plan.wanted = wanted
		local width, limit = M.trunkWidth(wanted, plan.oldWidth, plan.distance)
		plan.limit = limit
		sizeCollider(plan, width, height)
	end
end

-- From the record when an interrupted run left one. The buildings come later, in fitTree.
local function planVillageTree(tree, segments)
	local part = tree.part
	local size = part:GetAttribute("ToyVorSize") or part.Size
	local cf = part:GetAttribute("ToyVorCFrame") or part.CFrame
	local box = M.upright(cf, size)
	local height, foot, turn = box.height, box.foot, nil
	if box.tilt > TILT then
		local lean = CFrame.fromAxisAngle(Vector3.new(0, 1, 0):Cross(box.up).Unit, math.rad(box.tilt))
		turn = lean * CFrame.Angles(0, yawOf(lean:Inverse() * cf.Rotation), 0)
	else
		local _, half = halfExtents(cf, size)
		height, foot = 2 * half, cf.Position - Vector3.new(0, half, 0)
		turn = CFrame.Angles(0, yawOf(cf), 0)
	end
	local plan = {
		cf = cf,
		x = foot.X,
		z = foot.Z,
		bottom = foot.Y,
		tilt = box.tilt,
		fullHeight = height,
		base = turn + foot,
	}
	plan.asset = M.villageAssetFor({
		name = tree.name,
		height = height,
		color = part:GetAttribute("VorFarbe") or part:GetAttribute("ToyVorColor") or part.Color,
		onSnow = VILLAGE[(M.villageName(tree.name))] == "conifer" and standsOnSnow(foot.X, foot.Y, foot.Z),
		swapped = part:GetAttribute("VorMesh") ~= nil,
	})
	tree.trunk = ownTrunk(tree, foot, box.width)
	plan.collide = part.CanCollide or part:GetAttribute("ToyVorCollide") == true
	if tree.trunk ~= nil then
		plan.oldBox = {
			cf = part:GetAttribute("ToyVorTrunkCFrame") or tree.trunk.CFrame,
			size = part:GetAttribute("ToyVorTrunkSize") or tree.trunk.Size,
		}
		plan.oldTrunk = M.upright(plan.oldBox.cf, plan.oldBox.size)
		plan.oldWidth = plan.oldTrunk.width
		plan.distance = M.pathDistance(segments, plan.oldTrunk.foot.X, plan.oldTrunk.foot.Z)
	else
		local width, tall = OLD_TRUNK * box.width, OLD_TRUNK_HEIGHT * height
		plan.oldBox = { cf = plan.base * CFrame.new(0, tall / 2, 0), size = Vector3.new(width, tall, width) }
	end
	scalePlan(plan, 1)
	return plan
end

-- Puts every part that can be in the way into the open cells of the grid -> how many. No spatial query, because the
-- kit buildings have CanQuery = false.
local function collectObstacles(grid)
	local stack, stored = workspace:GetChildren(), 0
	while #stack > 0 do
		breathe()
		local inst = table.remove(stack)
		local name = inst.Name
		local plant = PLANT_FOLDERS[name] == true or inst:IsA("Terrain") or inst:IsA("Camera")
		for _, prefix in PLANT_PREFIX do
			plant = plant or string.sub(name, 1, #prefix) == prefix
		end
		if plant then
			continue
		end
		if inst:IsA("BasePart") and name ~= "TrunkCollider" and not M.isPlant(name) then
			if inst.Transparency < 1 or inst.CanCollide then
				local cf, size = inst.CFrame, inst.Size
				local _, half = halfExtents(cf, size)
				local item = { cf = cf, size = size, top = cf.Position.Y + half, name = name }
				stored += if grid.add(areaOf(item), item) then 1 else 0
			end
		end
		for _, child in inst:GetChildren() do
			table.insert(stack, child)
		end
	end
	return stored
end

-- Name of a part that the box runs into and the old trunk did not, or nil.
local function newlyHit(grid, plan, box)
	for _, item in grid.near(areaOf(box)) do
		if
			item.top > plan.bottom + GROUND_STEP
			and M.boxesOverlap(box, item)
			and not M.boxesOverlap(plan.oldBox, item)
		then
			return item.name
		end
	end
	return nil
end

-- Shrinks the tree and its collider until they fit -> true, or false and the part that is in the way.
local function fitTree(tree, grid)
	local plan = tree.plan
	local recorded = tree.part:GetAttribute("ToyVorScale")
	if recorded ~= nil then
		scalePlan(plan, recorded)
	else
		plan.reason = newlyHit(grid, plan, trunkBox(plan, 1))
		if plan.reason ~= nil then
			local still = newlyHit(grid, plan, trunkBox(plan, SMALLER))
			if still ~= nil then
				return false, still
			end
			scalePlan(plan, SMALLER)
		end
	end
	if plan.width ~= nil and plan.width > plan.oldWidth then
		plan.keptFor = newlyHit(grid, plan, { cf = plan.trunkCf, size = plan.trunkSize })
		if plan.keptFor ~= nil then
			local _, height = M.proxyFor(plan.asset, plan.height)
			sizeCollider(plan, plan.oldWidth, height)
			plan.limit = "building"
		end
	end
	return true, nil
end

local function surveyVillages(opts, segments, segmentCounts)
	if opts.sectors ~= nil or opts.templates then
		return fail("villages = true does not go together with sectors or templates")
	elseif workspace:FindFirstChild(VILLAGES) == nil then
		return fail("workspace." .. VILLAGES .. " is missing")
	end
	local trees, found = readVillages()
	local report = {
		ok = true,
		trees = #trees,
		marked = 0,
		counts = {},
		clamped = 0,
		keptOldWidth = 0,
		floorCases = 0,
		floorList = {},
		widest = {},
		tooWide = 0,
		withoutTrunk = 0,
		unmapped = 0,
		unmappedNames = found.unmapped,
		untouched = found.untouched,
		extraParts = found.extra,
		segments = segmentCounts,
		collideMeshes = 0,
		skippedCollide = 0,
		skippedCollideList = {},
		blocked = 0,
		blockedList = {},
		scaled = 0,
		scaledList = {},
		tilted = 0,
		tiltedList = {},
		keptForBuilding = 0,
		keptForBuildingList = {},
	}
	for _, count in found.unmapped do
		report.unmapped += count
	end
	local function note(key, tree, extra)
		local plan = tree.plan
		report[key] += 1
		table.insert(
			report[key .. "List"],
			string.format(
				"%s: %s at %.1f, %.1f, %.1f%s",
				tree.sector,
				tree.name,
				plan.x,
				plan.bottom,
				plan.z,
				extra
			)
		)
	end
	local grid, open = M.newGrid(), {}
	for _, tree in trees do
		breathe()
		if tree.marked then
			report.marked += 1
			continue
		end
		tree.plan = planVillageTree(tree, segments)
		if tree.plan.collide then
			report.collideMeshes += 1
			if tree.trunk == nil or not tree.trunk.CanCollide then
				note("skippedCollide", tree, "")
				continue
			end
		end
		grid.want(areaOf(trunkBox(tree.plan, 1)))
		if tree.trunk ~= nil then
			grid.want(areaOf({ cf = tree.plan.trunkCf, size = tree.plan.trunkSize }))
		end
		table.insert(open, tree)
	end
	report.obstacles = collectObstacles(grid)
	local jobs, colliders, limit = {}, {}, opts.maxTrunk or MAX_TRUNK
	for _, tree in open do
		breathe()
		local plan = tree.plan
		local fits, part = fitTree(tree, grid)
		if not fits then
			note("blocked", tree, ", in the way: " .. tostring(part))
			continue
		end
		if plan.scale ~= 1 then
			note("scaled", tree, ", in the way: " .. (plan.reason or "recorded"))
		end
		if plan.tilt > TILT then
			note("tilted", tree, string.format(", %.0f degrees", plan.tilt))
		end
		if plan.keptFor ~= nil then
			note("keptForBuilding", tree, ", in the way: " .. plan.keptFor)
		end
		table.insert(jobs, tree)
		report.counts[tree.name] = report.counts[tree.name] or {}
		report.counts[tree.name][plan.asset] = (report.counts[tree.name][plan.asset] or 0) + 1
		if plan.width == nil then
			report.withoutTrunk += 1
		else
			noteCollider(report, colliders, tree, limit)
		end
	end
	listWidest(report, colliders)
	return report, jobs, {}
end

-- Reads everything and writes nothing -> report, jobs, template jobs; or a failure.
local function survey(opts)
	if game:GetService("RunService"):IsRunning() then
		return fail("run this in Edit mode, not during a playtest")
	end
	local nature = workspace:FindFirstChild(NATURE)
	if nature == nil then
		return fail("workspace." .. NATURE .. " is missing")
	end
	local segments, segmentCounts, problem = readPaths(nature)
	if segments == nil then
		return fail(problem)
	end
	if opts.villages then
		return surveyVillages(opts, segments, segmentCounts)
	end
	local trees, unknown = readTrees(nature)
	local wanted = nil
	if opts.sectors ~= nil then
		wanted = {}
		for _, id in opts.sectors do
			local parts = string.split(id, "/")
			local root = if table.find(REALMS, parts[1]) then nature:FindFirstChild(parts[1]) else nil
			if #parts ~= 2 or root == nil or root:FindFirstChild(parts[2]) == nil then
				return fail("unknown sector " .. tostring(id) .. ', use "humans/Sektor_XX_YY"')
			end
			wanted[id] = true
		end
	end
	local limit = opts.maxTrunk or MAX_TRUNK
	local report = {
		ok = true,
		trees = 0,
		marked = 0,
		counts = {},
		clamped = 0,
		keptOldWidth = 0,
		floorCases = 0,
		floorList = {},
		widest = {},
		tooWide = 0,
		withoutTrunk = 0,
		unmapped = 0,
		unmappedList = {},
		segments = segmentCounts,
		templates = {},
	}
	local jobs, templateJobs, colliders = {}, {}, {}
	local function unmapped(text)
		report.unmapped += 1
		if #report.unmappedList < LIST then
			table.insert(report.unmappedList, text)
		end
	end
	for _, text in unknown do
		if wanted == nil or wanted[string.match(text, "^[^:]+")] then
			unmapped(text)
		end
	end
	for _, tree in trees do
		breathe()
		if wanted ~= nil and not wanted[tree.sector] then
			continue
		end
		report.trees += 1
		if tree.marked then
			report.marked += 1
			continue
		end
		local plan = planTree(tree, segments)
		if plan == nil then
			unmapped(tree.sector .. ": " .. tree.part.Name)
			continue
		end
		tree.plan = plan
		table.insert(jobs, tree)
		report.counts[tree.name] = report.counts[tree.name] or {}
		report.counts[tree.name][plan.asset] = (report.counts[tree.name][plan.asset] or 0) + 1
		if plan.width == nil then
			report.withoutTrunk += 1
			continue
		end
		noteCollider(report, colliders, tree, limit)
	end
	listWidest(report, colliders)
	local learned = learnNames(trees)
	for _, part in templateParts() do
		local entry: any = { template = part.Name, realm = part:GetAttribute("Realm") }
		table.insert(report.templates, entry)
		if part:GetAttribute("Spielzeug") == true then
			entry.marked = true
			continue
		end
		local plan = planTemplate(part, learned)
		if plan == nil then
			entry.asset = "unmapped"
			unmapped(TEMPLATES .. "." .. part.Name)
			continue
		end
		entry.name, entry.asset = plan.name or "by family", plan.asset
		entry.height, entry.trunk = round(plan.height), round(plan.width)
		-- Client trunks grow with the tree; the forest rules keep their own distance to paths.
		entry.trunkAtScaleMax = round(plan.width * (part:GetAttribute("ScaleMax") or 1))
		if opts.templates then
			report.tooWide += if plan.width > limit then 1 else 0
			table.insert(templateJobs, { part = part, plan = plan })
		end
	end
	return report, jobs, templateJobs
end

function M.dryRun(opts)
	local report = survey(opts or {})
	return report
end

-- ---------------------------------------------------------------------------------------------- change

local function loadMesh(asset)
	local spec = ASSETS[asset]
	local ok, model = pcall(function()
		return game:GetService("InsertService"):LoadAsset(spec[1])
	end)
	if not ok or model == nil then
		return nil, string.sub(tostring(model), 1, 160)
	end
	local found = {}
	for _, part in model:GetDescendants() do
		if part:IsA("MeshPart") then
			table.insert(found, part)
		end
	end
	if #found ~= 1 then
		return nil, string.format("%d MeshParts, exactly one is needed", #found)
	end
	local part = found[1]
	local hx, hy, hz = halfExtents(part.CFrame, part.Size)
	local ratio = (math.max(hx, hz) / hy) / (spec[3] / spec[2])
	if ratio < 0.85 or ratio > 1.18 then
		return nil, "the proportions differ from the spec: other upload or not upright"
	end
	return { part = part, height = 2 * hy, crown = 2 * math.max(hx, hz) }, nil
end

-- backup(look, mesh number) -> name of its only copy in ServerStorage
local function newBackup()
	local storage = game:GetService("ServerStorage")
	local folder = storage:FindFirstChild(BACKUP)
	local known, count = {}, 0
	for _, look in if folder then folder:GetChildren() else {} do
		known[look:GetAttribute("Key")] = look.Name
		count += 1
	end
	return function(look, number)
		local key = table.concat({
			number,
			tostring(look.ColorMap),
			tostring(look.NormalMap),
			tostring(look.RoughnessMap),
			tostring(look.MetalnessMap),
		}, "|")
		if known[key] == nil then
			if folder == nil then
				folder = Instance.new("Folder")
				folder.Name = BACKUP
				folder.Parent = storage
			end
			count += 1
			local copy = look:Clone()
			copy.Name = "Look_" .. count
			copy:SetAttribute("Key", key)
			copy.Parent = folder
			known[key] = copy.Name
		end
		return known[key]
	end
end

local function swapMesh(part, plan, mesh, backup)
	if part:GetAttribute("ToyVorMesh") == nil then
		part:SetAttribute("ToyVorSize", part.Size)
		part:SetAttribute("ToyVorColor", part.Color)
		part:SetAttribute("ToyVorCFrame", part.CFrame)
		if part.TextureID ~= "" then
			part:SetAttribute("ToyVorTexture", part.TextureID)
		end
		part:SetAttribute("ToyVorMesh", part.MeshId) -- last: it says that the record is complete
	end
	local number = meshNumber(part:GetAttribute("ToyVorMesh"))
	for _, look in part:GetChildren() do
		if look:IsA("SurfaceAppearance") then
			part:SetAttribute("ToyVorLook", backup(look, number))
			look:Destroy()
		end
	end
	part:ApplyMesh(mesh.part)
	part.Size = mesh.part.Size * (plan.height / mesh.height)
	local stand = plan.stand
		or CFrame.new(plan.x, plan.bottom + plan.height / 2, plan.z) * CFrame.Angles(0, yawOf(plan.cf), 0)
	part.CFrame = stand * mesh.part.CFrame.Rotation
	part.Color = Color3.new(1, 1, 1)
	part.TextureID = ""
end

local function mark(part)
	part:SetAttribute("Repaired", 2)
	part:SetAttribute("Spielzeug", true)
end

local function changeTree(tree, mesh, backup)
	local part, trunk, plan = tree.part, tree.trunk, tree.plan
	if trunk ~= nil and part:GetAttribute("ToyVorTrunkCFrame") == nil then
		part:SetAttribute("ToyVorTrunkSize", trunk.Size)
		part:SetAttribute("ToyVorTrunkCFrame", trunk.CFrame)
	end
	if plan.scale ~= nil then
		part:SetAttribute("ToyVorScale", plan.scale)
	end
	if plan.collide then
		part:SetAttribute("ToyVorCollide", true)
	end
	swapMesh(part, plan, mesh, backup)
	if trunk ~= nil then
		trunk.Size = plan.trunkSize
		trunk.CFrame = plan.trunkCf
	end
	if plan.collide then
		part.CanCollide = false -- the trunk is solid
	end
	mark(part)
end

local function changeTemplate(part, plan, mesh, backup)
	if part:GetAttribute("ToyVorTrunkSize") == nil then
		local width, height = part:GetAttribute("Trunk") or 0, part:GetAttribute("TrunkHeight") or 0
		part:SetAttribute("ToyVorPaint", part:GetAttribute("Paint") == true)
		part:SetAttribute("ToyVorTrunkSize", Vector3.new(height, width, width))
	end
	swapMesh(part, plan, mesh, backup)
	part:SetAttribute("Crown", mesh.crown * plan.height / mesh.height)
	part:SetAttribute("Trunk", plan.width)
	part:SetAttribute("TrunkHeight", plan.trunkHeight)
	part:SetAttribute("Paint", false)
	mark(part)
end

function M.apply(opts)
	opts = opts or {}
	local report, jobs, templateJobs = survey(opts)
	if not report.ok then
		return report
	end
	local limit = opts.maxTrunk or MAX_TRUNK
	if report.tooWide > 0 then
		report.ok = false
		report.error = string.format(
			"%d trunks are wider than %g studs (see widest and templates); opts.maxTrunk accepts more",
			report.tooWide,
			limit
		)
		return report
	end
	-- Every mesh is there before the first tree changes.
	local meshes = {}
	for _, list in { jobs, templateJobs } do
		for _, job in list do
			local asset = job.plan.asset
			if meshes[asset] == nil then
				local mesh, reason = loadMesh(asset)
				if mesh == nil then
					return fail(string.format("%s (%d): %s", asset, ASSETS[asset][1], tostring(reason)))
				end
				meshes[asset] = mesh
			end
		end
	end
	local backup, batch = newBackup(), opts.batch or 50
	report.changed, report.changedTemplates = 0, 0
	local ok, problem = pcall(function()
		for _, tree in jobs do
			changeTree(tree, meshes[tree.plan.asset], backup)
			report.changed += 1
			if report.changed % batch == 0 then
				task.wait()
			end
		end
		for _, job in templateJobs do
			changeTemplate(job.part, job.plan, meshes[job.plan.asset], backup)
			report.changedTemplates += 1
		end
	end)
	if not ok then
		report.ok, report.error = false, "stopped, run apply again: " .. tostring(problem)
	end
	if opts.villages then
		report.remaining = 0
		for _, tree in (readVillages()) do
			report.remaining += if tree.marked then 0 else 1
		end
		return report
	end
	report.remaining, report.remainingTemplates = 0, 0
	for _, tree in (readTrees(workspace:FindFirstChild(NATURE))) do
		report.remaining += if tree.marked then 0 else 1
	end
	for _, part in templateParts() do
		report.remainingTemplates += if part:GetAttribute("Spielzeug") == true then 0 else 1
	end
	return report
end

return M
