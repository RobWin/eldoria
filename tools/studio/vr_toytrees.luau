--[[
	Eldoria - replaces the old trees of the combined place "Vier Reiche" with the toy trees (env-toy-*)
	(Studio tool, NOT shipped, not mapped in any project file). Edit mode only, no other module needed.

	RUN     Paste this whole file into the command bar / execute-code tool and replace the last line "return M" by the call:
	          return M.dryRun()
	          return M.apply({ sectors = { "humans/Sektor_03_07" } })      a trial
	          return M.apply({ templates = true })                         every saved tree and the client forest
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
	table.sort(colliders, function(a, b)
		if a.width ~= b.width then
			return a.width > b.width
		end
		return if a.x ~= b.x then a.x < b.x else a.z < b.z
	end)
	for i = 1, math.min(LIST, #colliders) do
		report.widest[i] = colliders[i]
	end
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
	part.CFrame = CFrame.new(plan.x, plan.bottom + plan.height / 2, plan.z)
		* CFrame.Angles(0, yawOf(plan.cf), 0)
		* mesh.part.CFrame.Rotation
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
	swapMesh(part, plan, mesh, backup)
	if trunk ~= nil then
		trunk.Size = plan.trunkSize
		trunk.CFrame = plan.trunkCf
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
