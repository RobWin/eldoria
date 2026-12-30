-- Run: lune run tests/studio-tools/toyplants.test.luau
-- The passes { shrubs }, { showcase } and { floor } of tools/studio/vr_toytrees.luau and their restore() on a synthetic
-- place with made-up uploads. Not covered: the real uploads and place, the real ApplyMesh and LoadAsset, the look.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Support = require("./support")
local check, finish = Support.runner("toyplants")

local CFrame, Vector3, Color3, Instance, Enum =
	roblox.CFrame, roblox.Vector3, roblox.Color3, roblox.Instance, roblox.Enum
local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local replicated = place:GetService("ReplicatedStorage")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace

local running, applyLimit = false, math.huge
roblox.implementMethod("RunService", "IsRunning", function()
	return running
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)
roblox.implementMethod("MeshPart", "ApplyMesh", function(self, source)
	applyLimit -= 1
	if applyLimit < 0 then
		error("ApplyMesh refused")
	end
	self.MeshId = source.MeshId
end)
-- A painted path crosses the showcase at x = 2000 .. 2010.
roblox.implementMethod("WorldRoot", "Raycast", function(_, from)
	local onPath = from.X > 2000 and from.X < 2010
	return {
		Position = Vector3.new(from.X, 0, from.Z),
		Material = if onPath then Enum.Material.Ground else Enum.Material.LeafyGrass,
	}
end)

local tool: any = luau.load(fs.readFile("tools/studio/vr_toytrees.luau"), {
	debugName = "vr_toytrees",
	environment = {
		game = place,
		workspace = workspace,
		Instance = Instance,
		CFrame = CFrame,
		Color3 = Color3,
		Vector3 = Vector3,
		Enum = Enum,
		RaycastParams = {
			new = function()
				return {}
			end,
		},
		task = { wait = function() end },
	},
	injectGlobals = true,
})()

local function make(class: string, name: string, parent: any): any
	local inst = Instance.new(class)
	inst.Name = name
	inst.Parent = parent
	return inst
end
local function near(a: number, b: number): boolean
	return math.abs(a - b) < 0.01
end
local WHITE = Color3.new(1, 1, 1)

-- ------------------------------------------------------------------------------------------ names and tables
for _, row in
	{
		{ "Berry Bush A (red berries) | MOD mesh", "berry-bush-a" },
		{ "Berry Bush B (blue-black berries) | MOD mesh.003", "berry-bush-b" },
		{ "Berry Bush C (orange berries) | MOD mesh", "berry-bush-a" },
		{ "env-veg-berry-bush-b-v2", "berry-bush-b" },
		{ "Holly A | MOD mesh", "holly-a" },
		{ "env-veg-holly-a", "holly-a" },
		{ "Hazel C | MOD mesh", "hazel-b" },
		{ "Starberry Bush B (violet glow berries) | MOD mesh", "elf-starberry-bush-b" },
		{ "Lumen Hazel | MOD mesh", "elf-lumen-hazel-a" },
		{ "env-veg-lumen-hazel", "elf-lumen-hazel-a" },
		{ "Alpine Willow Shrub B | MOD mesh", "dwarf-alpine-willow-b" },
		{ "Alpine Willow Shrub A (snow) | MOD mesh", "dwarf-alpine-willow-a-snow" },
		{ "env-veg-alpine-willow-b-snow", "dwarf-alpine-willow-b-snow" },
		{ "Ash Scrub B | MOD mesh", "orc-thorn-bush-a" },
		{ "Ash Scrub A | MOD mesh", "orc-thorn-bush-a" },
		{ "Greenvale Berry Bush | MOD mesh", "berry-bush-a" },
		{ "env-greenvale-bush", "berry-bush-a" },
		{ "Bramble A | MOD mesh", "bramble-a" },
		{ "Bramble B | MOD mesh", "bramble-b" },
		{ "Bramble C | MOD mesh", "bramble-a" },
		{ "env-veg-bramble-c", "bramble-a" },
		{ "Ember Thorn C | MOD mesh", "orc-thorn-bush-a" },
		{ "env-veg-sapling-silver", "elf-silver-sapling-a" },
	} :: { any }
do
	local got = tool.shrubAssetFor(row[1])
	check(row[1] .. " -> " .. row[2], got == "env-toy-" .. row[2], got)
end
for name, want in
	{
		["Lumen Hazel | MOD mesh | glow1"] = "extra",
		["Bramble A | MOD mesh"] = "shrub",
		["Bramble D | MOD mesh"] = "unmapped",
		["Bramble C | MOD mesh"] = "shrub",
		["env-greenvale-bush"] = "shrub",
		["Greenvale Berry Bush | MOD mesh"] = "shrub",
		["Ash Scrub A | MOD mesh"] = "shrub",
		["Moon Willow | MOD mesh"] = "none",
		["Thorn Tree | MOD mesh"] = "none",
		["Hedge wall"] = "none",
		["env-toy-holly-a"] = "none",
		["fern-a"] = "none",
		["Holly"] = "unmapped",
	}
do
	check(name .. " is " .. want, (tool.shrubKind(name) or "none") == want, tool.shrubKind(name))
end
local _, tint = tool.shrubAssetFor("Ash Scrub A | MOD mesh")
local _, plainTint = tool.shrubAssetFor("Holly A | MOD mesh")
check("no shrub has a colour (ash scrub is white, no tint)", tint == nil and plainTint == nil)

local ids = {}
local catalog = fs.readFile("assets/catalog/roblox-vegetation-asset-ids.md")
for name, spec in tool.PLANTS do
	ids[spec[1]] = spec
	local size = serde.decode("json", fs.readFile("assets/specs/" .. name .. ".json")).dimensions
	local row = "| " .. name .. " | " .. string.format("%d", spec[1]) .. " | Approved |"
	check("approved id of " .. name, string.find(catalog, row, 1, true) ~= nil)
	check(
		"spec of " .. name,
		near(size[3], spec[2]) and near(math.max(size[1], size[2]), spec[3]) and tool.ASSETS[name] == nil
	)
end
for _, spec in tool.ASSETS do
	ids[spec[1]] = spec
end

local function pure(name: string): any
	return luau.load(fs.readFile("src/shared/Eldoria/" .. name .. ".luau"), { injectGlobals = true })()
end
local rules: any = luau.load(fs.readFile("src/shared/Eldoria/ForestScatterRules.luau"), {
	environment = {
		script = {
			Parent = { ForestScatterMap = pure("ForestScatterMap"), RealmRegions = pure("RealmRegions") },
		},
		require = function(target: any): any
			return target
		end,
	},
	injectGlobals = true,
})()
for id, spec in rules.SPECIES do
	local row, r, g, b = tool.FLOOR[id], rules.colorOf(id)
	if string.sub(spec.source, 1, 8) ~= "env-toy-" then
		check("old species " .. id, row == nil and r == nil and spec.scale == nil)
		continue
	end
	local plant = tool.PLANTS[row[1]]
	local color = row[3] or WHITE
	check(
		"tool and rules agree on " .. id,
		row[1] == spec.source
			and row[2] == spec.scale
			and plant[1] == spec.assetId
			and near(plant[2] * row[2], spec.size[2])
			and near(plant[3] * row[2], math.max(spec.size[1], spec.size[3]))
			and near(color.R, r / 255)
			and near(color.G, g / 255)
			and near(color.B, b / 255)
			and color == WHITE
	)
end

roblox.implementMethod("InsertService", "LoadAsset", function(_, id)
	local spec = ids[id]
	local model = make("Model", "upload", nil)
	local mesh = make("MeshPart", "mesh", model)
	mesh.MeshId = "rbxassetid://9" .. string.format("%d", id)
	mesh.Size = Vector3.new(spec[3], spec[2], spec[3] * 0.95)
	mesh.CFrame = CFrame.new(3, 4, 5)
	return model
end)

-- Every part with its place, look and attributes. Lune turns -0 into 0 when a CFrame is written back.
local function snapshot(root: any): string
	local out = {}
	for _, inst in root:GetDescendants() do
		if inst:IsA("BasePart") then
			local attributes = {}
			for key, value in inst:GetAttributes() do
				table.insert(attributes, key .. "=" .. tostring(value))
			end
			table.sort(attributes)
			local looks = {}
			for _, child in inst:GetChildren() do
				table.insert(looks, child.Name)
			end
			table.insert(
				out,
				table.concat({
					inst:GetFullName(),
					if inst:IsA("MeshPart") then inst.MeshId else "",
					tostring(inst.Size),
					tostring(inst.CFrame),
					tostring(inst.Color),
					tostring(inst.CanCollide) .. tostring(inst.CanQuery) .. tostring(inst.CanTouch),
					table.concat(looks, ","),
					table.concat(attributes, ","),
				}, " ")
			)
		end
	end
	table.sort(out)
	return (string.gsub(table.concat(out, "\n"), " %-0([, ])", " 0%1"))
end
-- Runs apply with a stop after every mesh until it is through -> number of stops.
local function interrupted(call: string, opts: any): number
	for stops = 0, 60 do
		applyLimit = 1
		local ok = tool[call](opts).ok
		applyLimit = math.huge
		if ok then
			return stops
		end
	end
	return -1
end

-- ------------------------------------------------------------------------------------------ shrubs
local SHRUBS = { shrubs = true }
check("refused in an empty place", not tool.dryRun(SHRUBS).ok and not tool.apply(SHRUBS).ok)
local nature = make("Folder", "VierReiche_Natur", workspace)
local villages = make("Folder", "VierReiche", workspace)
local sector = make("Folder", "Sektor_01_01", make("Folder", "humans", nature))
local village = make("Folder", "Umgebung_Dorf", villages)
local silberwurzel = make("Folder", "village_silberwurzel", make("Folder", "VR_Showcase", workspace))
local boden, wald = make("Folder", "Boden", silberwurzel), make("Folder", "Wald", silberwurzel)

-- 8 high, 10 x 10 wide, foot on y = 5.
local function shrub(name: string, x: number, parent: any, turn: any?): any
	local part = make("MeshPart", name, make("Model", "env-veg-shrub", parent))
	part.MeshId = "rbxassetid://" .. (if string.find(name, "Holly", 1, true) then "501" else "502")
	part.Size = Vector3.new(10, 8, 10)
	part.CFrame = (turn or CFrame.Angles(0, 0.6, 0)) * CFrame.new(0, 4, 0) + Vector3.new(x, 5, 0)
	part.Color = Color3.fromRGB(90, 120, 60)
	part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
	return part
end
local holly = shrub("Holly A | MOD mesh", 0, sector)
local look = make("SurfaceAppearance", "Blaetter", holly)
holly.CanQuery = true
local scrub = shrub("Ash Scrub A | MOD mesh", 100, sector)
scrub.CanCollide = true
local tilted = shrub("Hazel A | MOD mesh", 200, sector, CFrame.Angles(math.rad(20), 0, 0))
shrub("Silverleaf Sapling | MOD mesh", 300, sector)
shrub("Bramble D | MOD mesh", 400, sector)
-- A thorn bush of 8 studs height is 15.2 wide, the old one 10: contained at 0.66. The wall stands 6 beside the middle.
local beside = shrub("Ember Thorn A | MOD mesh", 500, village, CFrame.new())
local wall = make("Part", "Wall", village)
wall.Size, wall.CFrame = Vector3.new(1, 20, 30), CFrame.new(506.5, 10, 0)
local slim = shrub("Ember Thorn B | MOD mesh", 600, village, CFrame.new())
slim.Size = Vector3.new(8, 8, 8)
local wall2 = make("Part", "Wall", village)
wall2.Size, wall2.CFrame = Vector3.new(1, 20, 30), CFrame.new(606.5, 10, 0)
local planted = shrub("env-veg-holly-a", 700, boden)
local sapling = shrub("env-veg-sapling-silver", 800, boden)
shrub("env-greenvale-bush", 900, boden)
shrub("Holly B | MOD mesh", 1000, make("Folder", "Dunkelwald_Pflanzen", workspace))
shrub("env-veg-berry-bush-b", 1100, make("Folder", "Ambiente_VierReiche", workspace))
local tinted = pcall(function()
	(look :: any).Color = Color3.new(0.5, 1, 0.5)
end)

local before = snapshot(workspace)
local dry = tool.dryRun(SHRUBS)
check(
	"shrub dry run",
	dry.ok and dry.shrubs == 8 and dry.mapped == 7,
	dry.error or (dry.shrubs .. "," .. dry.mapped)
)
check("shrub dry run writes nothing", snapshot(workspace) == before and #storage:GetChildren() == 0)
check(
	"shrub counts",
	dry.counts["Holly A | MOD mesh"]["env-toy-holly-a"] == 1
		and dry.counts["env-veg-holly-a"]["env-toy-holly-a"] == 1
		and dry.places["VR_Showcase.village_silberwurzel"] == 3
		and dry.places["VierReiche_Natur.humans"] == 3
)
check(
	"shrubs that are left out are named",
	dry.unmapped == 1
		and dry.unmappedNames["Bramble D | MOD mesh"] == 1
		and dry.unmappedNames["env-greenvale-bush"] == nil
		and dry.treePass == 1
		and dry.onlyCounted.Dunkelwald_Pflanzen["Holly B | MOD mesh"] == 1
		and dry.onlyCounted.Ambiente_VierReiche["env-veg-berry-bush-b"] == 1
)
check(
	"one scaled, one blocked",
	dry.scaled == 1 and dry.blocked == 1 and dry.tilted == 1 and string.find(dry.blockedList[1], "Thorn B"),
	dry.blockedList[1]
)
check(
	"one pass per run",
	not tool.dryRun({ shrubs = true, floor = true }).ok
		and not tool.apply({ shrubs = true, villages = true }).ok
		and not tool.dryRun({ showcase = true, templates = true }).ok
		and not tool.restore({}).ok
)

local result = tool.apply(SHRUBS)
check("shrub apply", result.ok and result.changed == 7 and result.remaining == 1, result.error)
local TOY_HOLLY = "rbxassetid://9" .. string.format("%d", tool.PLANTS["env-toy-holly-a"][1])
check(
	"old height, foot and yaw",
	holly.MeshId == TOY_HOLLY
		and near(holly.Size.Y, 8)
		and near(holly.CFrame.Position.Y, 9)
		and near(holly.Size.X, 7.782 / 7.067 * 8)
		and holly.CFrame.LookVector:Dot((CFrame.Angles(0, 0.6, 0) :: any).LookVector) > 0.9999
)
check(
	"flags stay, colours",
	holly.CanQuery
		and not holly.CanCollide
		and scrub.CanCollide
		and holly.Color == WHITE
		and scrub.Color == WHITE
		and scrub.MeshId == "rbxassetid://9" .. string.format(
			"%d",
			tool.PLANTS["env-toy-orc-thorn-bush-a"][1]
		)
		and #holly:GetChildren() == 0
)
check("a leaning shrub leans on", tilted.CFrame.UpVector:Dot(Vector3.new(0, 1, 0)) < 0.95)
check(
	"as narrow as the old one beside a wall",
	near(beside.Size.X, 10) and near(beside.CFrame.Position.Y - beside.Size.Y / 2, 5)
)
check("the old one stays", slim.MeshId == "rbxassetid://502" and next(slim:GetAttributes()) == nil)
check("the showcase floor", planted.MeshId == TOY_HOLLY and near(sapling.Size.Y, 8))
local state = snapshot(workspace)
local again = tool.apply(SHRUBS)
check(
	"a second shrub run changes nothing",
	again.ok and again.changed == 0 and again.marked == 7 and snapshot(workspace) == state
)

local samples = storage:FindFirstChild("VR_ToyMeshBackup")
check(
	"one bare sample per old mesh",
	#samples:GetChildren() == 2 and next(samples.Mesh_501:GetAttributes()) == nil
)
samples.Parent = nil
local refused = tool.restore(SHRUBS)
check("no restore without the samples", not refused.ok and snapshot(workspace) == state, refused.error)
samples.Parent = storage
check("restore can be interrupted", interrupted("restore", SHRUBS) == 6)
check("shrub restore gives the old place back", snapshot(workspace) == before)
if tinted then
	local copy: any = holly:FindFirstChildOfClass("SurfaceAppearance")
	check(
		"the tint of the texture is back",
		copy ~= nil and near(copy.Color.R, 0.5) and near(copy.Color.G, 1)
	)
end
check("nothing left to restore", tool.restore(SHRUBS).restored == 0)
check("apply can be interrupted", interrupted("apply", SHRUBS) == 6 and snapshot(workspace) == state)
tool.restore(SHRUBS)

-- ------------------------------------------------------------------------------------------ the forest
local FOREST = { showcase = true }
-- As vr_showcase builds it: the crown stands beside the trunk by `off`, both have the same bottom.
local function tree(
	x: number,
	z: number,
	height: number,
	bottom: number,
	off: number?,
	more: { number }?
): (any, any)
	local crown = nil
	for i, tall in { height, table.unpack(more or {}) } do
		local part = make("MeshPart", "Krone", wald)
		part.MeshId = "rbxassetid://601"
		part.Size = Vector3.new(55, tall, 55)
		part.CFrame = CFrame.new(x + (off or 0), bottom + tall / 2, z) * CFrame.Angles(0, x, 0)
		part.Color = Color3.fromRGB(180, 124, 58)
		part.CanCollide = false
		crown = if i == 1 then part else crown
	end
	local stem = make("Part", "Stamm", wald)
	stem.Size = Vector3.new(height * 0.4, 5, 5)
	stem.CFrame = CFrame.new(x, bottom + height * 0.2, z) * CFrame.Angles(0, 0, math.pi / 2)
	stem.Transparency, stem.CanCollide = 1, true
	return stem, crown
end
local alone, aloneCrown = tree(1000, 0, 110, 5)
-- 15 studs apart; every crown stands nearer to the neighbour's trunk than to its own.
local dense = {}
for i = 0, 4 do
	local stem, crown = tree(1200 + 15 * i, 0, 90 + 7 * i, 5 + 0.3 * i, 9)
	table.insert(
		dense,
		{ stem = stem, crown = crown, x = 1200 + 15 * i, height = 90 + 7 * i, bottom = 5 + 0.3 * i }
	)
end
local _, double = tree(1400, 0, 110, 5, 0, { 70, 60 })
local function built(name: string, x: number, solid: boolean?): any
	local part = make("Part", name, silberwurzel)
	part.Size, part.CFrame = Vector3.new(2, 60, 20), CFrame.new(x, 35, 0)
	part.CanCollide = solid == true
	return part
end
-- Visible trunk at 110: 8.78 wide, half 4.39.
local _, squeezed = tree(1500, 0, 110, 5)
built("Haus", 1504.8) -- its face is 3.8 from the middle: 0.7 fits, the square trunk is turned
local stuckStem, stuckCrown = tree(1600, 0, 110, 5)
built("Plattform", 1603.6) -- 2.6 from the middle: not even 0.6 fits
local _, leafy = tree(1700, 0, 110, 5)
built("env-elfkit-canopy__leaves_up", 1703.6)
-- Thin trunk 4.6 beside a painted path, 120 high: half 4.79, allowed 1 + 2.5.
local pathStem, pathCrown = tree(1995.4, 0, 120, 5)
pathStem.Size = Vector3.new(48, 2.6, 2.6)
local bareStem = tree(2200, 0, 110, 5)
wald:GetChildren()[#wald:GetChildren() - 1].Parent = nil -- its crown

local forestBefore = snapshot(workspace)
local plan = tool.dryRun(FOREST)
check("forest dry run", plan.ok and plan.trees == 12 and plan.mapped == 10, plan.error or plan.mapped)
check("forest dry run writes nothing", snapshot(workspace) == forestBefore)
check(
	"forest counts",
	plan.surplusCrowns == 2
		and plan.loneCrowns == 0
		and plan.withoutCrown == 1
		and plan.blocked == 1
		and string.find(plan.blockedList[1], "Plattform", 1, true) ~= nil
		and plan.scaled == 2,
	table.concat(plan.scaledList, "; ") .. " / " .. table.concat(plan.blockedList, "; ")
)
check("widest trunk", near(plan.widestTrunk, 9.42), plan.widestTrunk)

local forest = tool.apply(FOREST)
check("forest apply", forest.ok and forest.changed == 10 and forest.remaining == 2, forest.error)
check(
	"one tree on the trunk",
	near(aloneCrown.Size.Y, 110)
		and (aloneCrown.CFrame.Position - Vector3.new(1000, 60, 0)).Magnitude < 0.01
		and aloneCrown.Color == WHITE
		and not aloneCrown.CanCollide
		and near(alone.Size.X, 44)
		and alone.CanCollide
)
for i, entry in dense do
	check(
		"dense group, trunk " .. i,
		near(entry.crown.Size.Y, entry.height)
			and near(entry.crown.CFrame.Position.X, entry.x)
			and near(entry.crown.CFrame.Position.Y, entry.bottom + entry.height / 2)
			and entry.crown:GetAttribute("ToyVorGruppe") == entry.stem:GetAttribute("ToyVorGruppe")
	)
end
local store = storage.VR_ToyCrownBackup.village_silberwurzel
check("surplus crowns are kept", near(double.Size.Y, 110) and #store:GetChildren() == 2)
check(
	"smaller beside a house, never on a path",
	near(squeezed.Size.Y, 77) and near(pathCrown.Size.Y, 120 * 3.8 / (120 * 3.4 / 42.598 / 2)),
	squeezed.Size.Y .. " " .. pathCrown.Size.Y .. " " .. table.concat(plan.scaledList, "; ")
)
check(
	"the old tree stays where nothing fits",
	near(stuckCrown.Size.X, 55)
		and next(stuckStem:GetAttributes()) == nil
		and next(bareStem:GetAttributes()) == nil
)
check("loose leaves do not count", near(leafy.Size.Y, 110))
state = snapshot(workspace)
local second = tool.apply(FOREST)
check(
	"a second forest run changes nothing",
	second.ok and second.changed == 0 and second.marked == 10 and snapshot(workspace) == state
)

check("forest restore can be interrupted", interrupted("restore", FOREST) == 9)
check("forest restore gives every crown back", snapshot(workspace) == forestBefore)
check("the crown store is gone", storage:FindFirstChild("VR_ToyCrownBackup") == nil)
check("forest apply can be interrupted", interrupted("apply", FOREST) == 9 and snapshot(workspace) == state)

-- A new forest after vr_showcase.clear(): the stored crowns belong to nobody and are neither lost nor mixed in.
for _, part in wald:GetChildren() do
	part.Parent = nil
end
local newStem, newCrown = tree(1400, 0, 100, 5)
local fresh = tool.apply(FOREST)
check(
	"stored crowns of an earlier forest",
	fresh.ok and fresh.changed == 1 and fresh.loneCrowns == 2 and near(newCrown.Size.Y, 100),
	fresh.error
)
local back = tool.restore(FOREST)
check(
	"they stay in the store",
	back.ok
		and back.crowns == 0
		and back.crownsLeft == 2
		and #storage.VR_ToyCrownBackup.village_silberwurzel:GetChildren() == 2
		and next(newStem:GetAttributes()) == nil
		and newCrown.MeshId == "rbxassetid://601"
)
wald.Parent = nil
check("no showcase", not tool.dryRun(FOREST).ok and not tool.apply(FOREST).ok and not tool.restore(FOREST).ok)

-- ------------------------------------------------------------------------------------------ floor templates
local FLOOR = { floor = true }
check("no templates", not tool.dryRun(FLOOR).ok)
local templates = make("Folder", "EldoriaForestScatter", replicated)
for index, name in { "fernB", "ashScrub", "root", "Baum_1" } do
	local part = make("MeshPart", name, templates)
	part.MeshId = "rbxassetid://70" .. index
	part.Size = Vector3.new(8, 4, 8)
	part.CFrame = CFrame.new(0, 2, 0)
	part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
	make("SurfaceAppearance", "Look", part)
end
before = snapshot(templates)
local floorDry = tool.dryRun(FLOOR)
check(
	"floor dry run",
	floorDry.ok
		and floorDry.mapped == 2
		and floorDry.counts.fernB == "env-toy-fern-b"
		and table.concat(floorDry.keptOld, ",") == "root"
		and snapshot(templates) == before
)
local floor = tool.apply(FLOOR)
local fern, ash = templates.fernB, templates.ashScrub
check("floor apply", floor.ok and floor.changed == 2 and floor.remaining == 0, floor.error)
check(
	"uniform scale, bottom on the origin",
	near(fern.Size.Y, rules.SPECIES.fernB.size[2])
		and near(fern.Size.X, rules.SPECIES.fernB.size[3])
		and near(fern.CFrame.Position.Y, fern.Size.Y / 2)
		and fern.Color == WHITE
		and #fern:GetChildren() == 0
		and ash.Color == WHITE
)
check(
	"the others stay",
	templates.root.MeshId == "rbxassetid://703" and templates.Baum_1.MeshId == "rbxassetid://704"
)
check("a second floor run changes nothing", tool.apply(FLOOR).changed == 0)
check("floor restore", tool.restore(FLOOR).restored == 2 and snapshot(templates) == before)

running = true
check(
	"refused in a playtest",
	not tool.dryRun(SHRUBS).ok and not tool.apply(FLOOR).ok and not tool.restore(SHRUBS).ok
)
finish()
