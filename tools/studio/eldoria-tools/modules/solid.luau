--!nonstrict
-- Module "Kollision": makes visible hard objects solid that a player can walk through today (issue #588). It uses the
-- same candidate and core rules as the module "Prüfung" (check.luau): a visible part without collision and without a
-- colliding part in the core of its box.
--   tree         one invisible TrunkCollider like the one of vegetation.luau; the crown stays passable
--   prop, rock   the part itself collides, with a hull (large rocks: decomposition)
--   structure    walls, houses, gates and everything large: only counted, unless "Gebäude" is on. A hull would close
--                doors and rooms, so these get the precise decomposition and need a walk test.
--   soft         plants, cloth, light, water, doors that move, flat ground covers: never touched
-- Every change is marked with an attribute, so remove() also works in a later Studio session and a second run finds
-- nothing more to do. Names decide; a wrong name gives a wrong result, so look at the list of the preview first.
-- Works without the window: solid.apply(solid.plan({ preview = true }), { Workspace = workspace, Terrain = workspace.Terrain })

local check = require(script.Parent.check)

local M = {}

M.id = "solid"
M.title = "Kollision"
M.inputs = "none"

M.params = {
	{ key = "preview", label = "Nur anzeigen, nichts ändern", type = "boolean", default = true },
	{ key = "structures", label = "Auch Gebäude und Mauern", type = "boolean", default = false },
	{ key = "minSize", label = "Mindestgröße (Studs)", type = "number", default = 2.5, min = 1, max = 50 },
}

local MARK = "EldoriaSolid" -- on a changed part: "part", on a created one: "trunk"
local OLD_QUERY, OLD_FIDELITY = "EldoriaSolidQuery", "EldoriaSolidFidelity"
local LARGE = 24 -- studs; a hull around something larger closes too much
local LOW = 1.2 -- studs; lower than this is a step, not an obstacle
local LOW_ROCK = 0.8 -- a low rock is no obstacle either, but nobody should wade through it
local MIN_ROCK = 1.5 -- studs; rocks and trees are searched from this size, everything else from minSize
local FLAT_ROOT = 0.25 -- height to the longer side: flatter roots are ground cover
local MAX_NOTES = 200
local YIELD_EVERY = 200
-- Trunk like vegetation.luau: share of the crown width and of the tree height.
local TRUNK_WIDTH, TRUNK_HEIGHT = 0.09, 0.4

-- Names are split into lower case words ("ToyOakLeaves" = toy, oak, leaves), so "crown-wall" is no "crow".
local function set(list)
	local out = {}
	for _, word in list do
		out[word] = true
	end
	return out
end
local SOFT = set({
	"leaves",
	"leaf",
	"foliage",
	"vine",
	"vines",
	"ivy",
	"moss",
	"fern",
	"shrub",
	"mushroom",
	"mushrooms",
	"hedge",
	"cloth",
	"flag",
	"curtain",
	"rope",
	"chain",
	"bunting",
	"smoke",
	"fire",
	"flame",
	"glow",
	"neon",
	"light",
	"beam",
	"mist",
	"foam",
	"fog",
	"cloud",
	"waterfall",
	"river",
	"lava",
	"path",
	"road",
	"door",
	"shutter",
	"portcullis",
	"marker",
	"bird",
})
-- Plants that are soft unless the name is that of a tree (env-elfland-tree-blossom-a has a trunk).
local PLANT = set({
	"petal",
	"blossom",
	"clover",
	"daisy",
	"buttercup",
	"foxglove",
	"hazel",
	"cattail",
	"flower",
	"wildflower",
	"wildmix",
	"heather",
	"lavender",
	"lily",
	"poppy",
	"bluebell",
	"sunflower",
	"starflower",
	"moonbell",
	"gentian",
	"edelweiss",
	"bramble",
	"holly",
	"tuft",
	"weed",
	"plant",
	"crop",
	"lichen",
	"scrub",
	"creeper",
	"starvine",
	"wild",
	"bloom",
})
local TREE = set({
	"tree",
	"oak",
	"birch",
	"spruce",
	"pine",
	"maple",
	"willow",
	"fir",
	"conifer",
	"sapling",
})
local WOOD = set({ "stump", "log", "logs", "trunk", "root", "roots" }) -- parts of a tree that are solid as they are
local STRUCTURE = set({
	"treehouse",
	"house",
	"hut",
	"hall",
	"keep",
	"tower",
	"watchtower",
	"gate",
	"gatehouse",
	"castle",
	"arch",
	"bridge",
	"viaduct",
	"stair",
	"stairs",
	"steps",
	"tunnel",
	"cave",
	"mine",
	"entrance",
	"roof",
	"wall",
	"palisade",
	"fence",
	"ruin",
	"dome",
	"tent",
	"stall",
	"platform",
	"deck",
	"pier",
	"floor",
	"interior",
	"room",
	"doorway",
	"shell",
	"window",
})
local ROCK = set({ "rock", "rocks", "boulder", "cliff", "stone", "crystal" })

local function wordsOf(name)
	local out = {}
	local spaced = string.gsub(tostring(name), "(%l)(%u)", "%1 %2")
	for word in string.gmatch(string.lower(spaced), "%a+") do
		out[word] = true
	end
	return out
end

local function anyIn(words, wanted)
	for word in words do
		if wanted[word] or wanted[string.match(word, "^(.+)s$") or ""] then
			return true
		end
	end
	return false
end

-- "stone-cap" and "spore-cap" are mushrooms, not rock. A cap on a wall keeps its structure rule.
local function isCapMushroom(words)
	return words.cap and (words.stone or words.spore) and not anyIn(words, STRUCTURE)
end

-- A root patch lies flat on the ground; a thick root of a tree stays solid.
local function isFlatRoot(words, f)
	return (words.root or words.roots) and f.height < FLAT_ROOT * math.max(f.width, f.depth)
end

-- Pure decision for a part that check.collisionCandidate calls a candidate.
-- f = { partName, modelName, width, height, depth } (world box) -> "soft" | "tree" | "structure" | "rock" | "prop"
function M.classify(f)
	local part, model = wordsOf(f.partName), wordsOf(f.modelName)
	local rock = anyIn(part, ROCK) or anyIn(model, ROCK)
	local tree = anyIn(part, TREE) or anyIn(model, TREE)
	if anyIn(part, SOFT) or anyIn(model, SOFT) or f.height < (if rock then LOW_ROCK else LOW) then
		return "soft"
	elseif part.tree and part.crown or model.tree and model.crown then
		return "soft" -- the crown of a tree that is built from modules
	elseif not tree and (anyIn(part, PLANT) or anyIn(model, PLANT)) then
		return "soft"
	elseif isCapMushroom(part) or isCapMushroom(model) or isFlatRoot(part, f) or isFlatRoot(model, f) then
		return "soft"
	end
	-- Before the trees: a tree house or a stair around a trunk is a building.
	if anyIn(part, STRUCTURE) or anyIn(model, STRUCTURE) then
		return "structure"
	elseif anyIn(part, WOOD) or anyIn(model, WOOD) then
		return "prop"
	elseif tree then
		return "tree"
	elseif rock then
		return "rock"
	elseif math.max(f.width, f.height, f.depth) > LARGE then
		return "structure"
	end
	return "prop"
end

function M.plan(params)
	local p = params or {}
	local size = tonumber(p.minSize)
	if size == nil or size ~= size then
		size = 2.5
	end
	return {
		preview = p.preview ~= false,
		structures = p.structures == true,
		minSize = math.clamp(size, 1, 50),
	}
end

local function boundsOf(part)
	local size = part.Size
	local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = part.CFrame:GetComponents()
	local ex = (math.abs(r00) * size.X + math.abs(r01) * size.Y + math.abs(r02) * size.Z) / 2
	local ey = (math.abs(r10) * size.X + math.abs(r11) * size.Y + math.abs(r12) * size.Z) / 2
	local ez = (math.abs(r20) * size.X + math.abs(r21) * size.Y + math.abs(r22) * size.Z) / 2
	return x - ex, y - ey, z - ez, x + ex, y + ey, z + ez
end

local function defaultPartsInBox(services)
	return function(box, ignore)
		local params = OverlapParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = ignore
		local size = Vector3.new(box.sx, box.sy, box.sz)
		return services.Workspace:GetPartBoundsInBox(CFrame.new(box.cx, box.cy, box.cz), size, params)
	end
end

-- Every BasePart of the world that belongs to the scenery: not Terrain, characters, tools, or tagged markers.
local function scenery(services, visit)
	local function walk(container)
		for _, child in container:GetChildren() do
			if
				child:IsA("Terrain")
				or child:IsA("Camera")
				or child:IsA("Tool")
				or child.Name == "EldoriaTools" and child:IsA("Folder")
				or child:IsA("Model") and child:FindFirstChildOfClass("Humanoid") ~= nil
			then
				continue
			end
			if child:IsA("BasePart") and not child:IsA("SpawnLocation") and #child:GetTags() == 0 then
				visit(child)
			end
			walk(child)
		end
	end
	walk(services.Workspace)
end

local function modelOf(part, world)
	local model = part:FindFirstAncestorWhichIsA("Model")
	return if model ~= nil and model ~= world then model else nil
end

-- The model is this one tree, not a scene or a forest that has the tree as a loose part.
local function isTreeModel(model)
	return model ~= nil and anyIn(wordsOf(model.Name), TREE)
end

-- Where a tree has its trunk: a thin column in the middle of the lower half. The core box of check.luau is so wide that
-- it finds the trunk of the neighbour in a dense forest.
local function trunkBox(x0, y0, z0, x1, y1, z1)
	local across = math.max(2, 0.2 * math.min(x1 - x0, z1 - z0))
	return {
		cx = (x0 + x1) / 2,
		cy = y0 + (y1 - y0) / 4,
		cz = (z0 + z1) / 2,
		sx = across,
		sy = (y1 - y0) / 2,
		sz = across,
	}
end

local function hasSolid(model)
	for _, inst in model:GetDescendants() do
		if inst:IsA("BasePart") and inst.CanCollide then
			return true
		end
	end
	return false
end

local function addTrunk(services, part, model, box)
	local width, height = math.max(box.x1 - box.x0, box.z1 - box.z0), box.y1 - box.y0
	local across, up = math.max(1, TRUNK_WIDTH * width), TRUNK_HEIGHT * height
	local trunk = (services.newInstance or Instance.new)("Part")
	trunk.Name = "TrunkCollider"
	trunk.Shape = Enum.PartType.Cylinder
	trunk.Size = Vector3.new(up, across, across)
	trunk.CFrame = CFrame.new((box.x0 + box.x1) / 2, box.y0 + up / 2, (box.z0 + box.z1) / 2)
		* CFrame.Angles(0, 0, math.pi / 2)
	trunk.Anchored = true
	trunk.CanCollide = true
	trunk.CanQuery = true
	trunk.CanTouch = false
	trunk.CastShadow = false
	trunk.Transparency = 1
	trunk:SetAttribute(MARK, "trunk")
	trunk.Parent = model or part.Parent
end

-- Sets the collision shape and returns the name of the old one. Only Studio may write it; refused, the part keeps the
-- shape it was imported with and this returns nil.
local function setFidelity(part, name)
	if not part:IsA("MeshPart") then
		return nil
	end
	local ok, old = pcall(function()
		local before = part.CollisionFidelity.Name
		part.CollisionFidelity = Enum.CollisionFidelity[name]
		return before
	end)
	return if ok then old else nil
end

local function harden(part, precise, services)
	part:SetAttribute(MARK, "part")
	part:SetAttribute(OLD_QUERY, part.CanQuery)
	local change = services.setFidelity or setFidelity
	part:SetAttribute(OLD_FIDELITY, change(part, if precise then "PreciseConvexDecomposition" else "Hull"))
	part.CanCollide = true
	part.CanQuery = true
end

function M.apply(plan, services)
	local partsInBox = services.partsInBox or defaultPartsInBox(services)
	local count = { tree = 0, prop = 0, rock = 0, structure = 0, soft = 0, skipped = 0 }
	local found, visited = {}, 0
	scenery(services, function(part)
		visited += 1
		if visited % YIELD_EVERY == 0 and services.yield then
			services.yield()
		end
		local model = modelOf(part, services.Workspace)
		local modelName = if model then model.Name else ""
		local size = part.Size
		local words, modelWords = wordsOf(part.Name), wordsOf(modelName)
		local natural = anyIn(words, ROCK)
			or anyIn(words, TREE)
			or anyIn(modelWords, ROCK)
			or anyIn(modelWords, TREE)
		local verdict = check.collisionCandidate({
			transparency = part.Transparency,
			canCollide = part.CanCollide,
			sizeX = size.X,
			sizeY = size.Y,
			sizeZ = size.Z,
			minSize = if natural then math.min(MIN_ROCK, plan.minSize) else plan.minSize,
			partName = part.Name,
			modelName = modelName,
		})
		if verdict == "ignored" then
			count.soft += 1
		end
		if verdict ~= "candidate" then
			return
		end
		local x0, y0, z0, x1, y1, z1 = boundsOf(part)
		local kind = M.classify({
			partName = part.Name,
			modelName = modelName,
			width = x1 - x0,
			height = y1 - y0,
			depth = z1 - z0,
		})
		if kind == "soft" then
			count.soft += 1
			return
		end
		local core = if kind == "tree"
			then trunkBox(x0, y0, z0, x1, y1, z1)
			else check.coreBox(x0, y0, z0, x1, y1, z1)
		for _, hit in partsInBox(core, { part, services.Terrain }) do
			if hit.CanCollide then
				return
			end
		end
		table.insert(found, {
			part = part,
			model = model,
			kind = kind,
			box = { x0 = x0, y0 = y0, z0 = z0, x1 = x1, y1 = y1, z1 = z1 },
		})
	end)

	-- Changes only after the whole search: a part that is solid now must not hide its neighbour.
	local notes, changed, trees = {}, 0, {}
	for _, item in found do
		local part, model, kind = item.part, item.model, item.kind
		if kind == "tree" and isTreeModel(model) then
			-- One trunk per tree; a tree that already has something solid keeps it.
			if trees[model] == nil then
				trees[model] = not hasSolid(model)
			end
			if not trees[model] then
				count.skipped += 1
				continue
			end
			trees[model] = false
		end
		count[kind] += 1
		local act = not plan.preview and (kind ~= "structure" or plan.structures)
		if act then
			if kind == "tree" then
				addTrunk(services, part, model, item.box)
			else
				local box = item.box
				local large = math.max(box.x1 - box.x0, box.y1 - box.y0, box.z1 - box.z0) > LARGE
				harden(part, kind == "structure" or large, services)
			end
			changed += 1
		end
		if #notes < MAX_NOTES then
			table.insert(
				notes,
				string.format("%s: %s%s", kind, part:GetFullName(), if act then "" else " (nicht geändert)")
			)
		end
	end
	return {
		summary = string.format(
			"%d geändert. Gefunden: %d Bäume, %d Felsen, %d Gegenstände, %d Gebäudeteile; %d weiche Teile übersprungen%s",
			changed,
			count.tree,
			count.rock,
			count.prop,
			count.structure,
			count.soft,
			if plan.preview then " (nur Anzeige)" else ""
		),
		changed = changed,
		counts = count,
		notes = notes,
	}
end

-- Puts back everything this module changed in the place, also in an earlier session.
function M.remove(_record, services)
	local marked = {}
	for _, inst in services.Workspace:GetDescendants() do
		if inst:IsA("BasePart") and inst:GetAttribute(MARK) ~= nil then
			table.insert(marked, inst)
		end
	end
	for _, part in marked do
		if part:GetAttribute(MARK) == "trunk" then
			part:Destroy()
			continue
		end
		part.CanCollide = false
		part.CanQuery = part:GetAttribute(OLD_QUERY) == true
		local fidelity = part:GetAttribute(OLD_FIDELITY)
		if fidelity ~= nil then
			(services.setFidelity or setFidelity)(part, fidelity)
		end
		for _, name in { MARK, OLD_QUERY, OLD_FIDELITY } do
			part:SetAttribute(name, nil)
		end
	end
	return { summary = string.format("%d Teile zurückgesetzt", #marked) }
end

return M
