-- Run: lune run tests/studio-tools/toytrees.test.luau
-- tools/studio/vr_toytrees.luau on a synthetic place with made-up uploads, and vr_forestscatter / vr_landscape on the
-- swapped trees. Not covered: the real uploads and place, the real ApplyMesh and LoadAsset, the look.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Support = require("./support")
local check, finish = Support.runner("toytrees")

local CFrame, Vector3, Color3, Instance, Enum =
	roblox.CFrame, roblox.Vector3, roblox.Color3, roblox.Instance, roblox.Enum
local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local replicated = place:GetService("ReplicatedStorage")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace

local running, applyLimit, loads = false, math.huge, {}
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
roblox.implementMethod("WorldRoot", "Raycast", function(_, from)
	return {
		Position = Vector3.new(from.X, 20, from.Z),
		Material = if from.X > 5000 then Enum.Material.Snow else Enum.Material.Rock,
	}
end)

local function load(file: string): any
	return luau.load(fs.readFile("tools/studio/" .. file .. ".luau"), {
		debugName = file,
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
end
local tool = load("vr_toytrees")

local function make(class: string, name: string, parent: any): any
	local inst = Instance.new(class)
	inst.Name = name
	inst.Parent = parent
	return inst
end
local function near(a: number, b: number): boolean
	return math.abs(a - b) < 0.01
end

-- ------------------------------------------------------------------------------------------ pure functions
local ORANGE, PINK, GREEN =
	Color3.fromRGB(184, 108, 42), Color3.fromRGB(225, 130, 170), Color3.fromRGB(122, 146, 56)
local function asset(name: string?, height: number, extra: any?): string?
	local tree = { name = name, height = height }
	for key, value in extra or {} do
		tree[key] = value
	end
	return tool.assetFor(tree)
end
for _, row in
	{
		{ "Broadleaf Oak A", 33, nil, "broadleaf-large-summer" },
		{ "Broadleaf Oak A", 30, { color = ORANGE }, "broadleaf-medium-autumn" },
		{ "Blossom Tree", 24, { color = GREEN }, "broadleaf-medium-spring" },
		{ "Birch A", 40, { color = ORANGE }, "birch-a" },
		{ "Birch B", 24, nil, "birch-b" },
		{ "Birch A", 40, { family = "conifer", swapped = true }, "conifer-large-summer" },
		{ "Silverleaf Tree A", 76, nil, "elf-silverleaf-tree-a" },
		{ "Silverleaf Tree B", 76, nil, "elf-silverleaf-tree-b" },
		{ "Silverleaf Tree B", 26, { family = "conifer", swapped = true }, "conifer-medium-summer" },
		{ "Spruce small", 22, nil, "conifer-small-summer" },
		{ "Spruce small", 50, nil, "conifer-large-summer" },
		{ "Spruce large", 30, nil, "conifer-large-summer" },
		{ "Spruce large", 30, { family = "broadleaf", swapped = true }, "broadleaf-medium-summer" },
		{ "Mountain Pine B", 25, { realm = "dwarves", onSnow = true }, "conifer-medium-snow" },
		{ "Mountain Pine B", 25, { realm = "humans", onSnow = true }, "conifer-medium-summer" },
		{ "Frost Birch", 25, nil, "broadleaf-medium-snow" },
		{ "Charred Tree A", 12, nil, "broadleaf-small-burnt" },
		{ "Thorn Tree", 26, nil, "broadleaf-medium-burnt" },
		{ "Gnarled Dead Tree B", 40, { color = ORANGE }, "broadleaf-large-burnt" },
		{ "Spruce small", 14, { family = "burnt" }, "broadleaf-small-burnt" },
	} :: { any }
do
	local got = asset(row[1], row[2], row[3])
	check(row[1] .. " " .. row[2] .. " -> " .. row[4], got == "env-toy-" .. row[4], got)
end
check("a rock is no tree", asset("Rock D", 5) == nil and asset(nil, 5) == nil)
check(
	"seasons",
	tool.seasonOf(ORANGE) == "autumn"
		and tool.seasonOf(PINK) == "spring"
		and tool.seasonOf(GREEN) == "summer"
		and tool.seasonOf(Color3.fromRGB(150, 195, 205)) == "summer"
		and tool.seasonOf(Color3.new(1, 1, 1)) == "summer"
		and tool.seasonOf(nil) == "summer"
)
check(
	"part names",
	tool.baseName("Birch A | MOD mesh") == "Birch A"
		and tool.baseName("Birch A | MOD mesh_Node") == nil
		and tool.baseName("Birch A") == nil
)
check(
	"one mesh, two realms",
	tool.templateName("91388072772592", "humans") == "Birch A"
		and tool.templateName("91388072772592", "elves") == "Silverleaf Tree B"
		and tool.templateName("5", "orcs", { ["5"] = "Thorn Tree" }) == "Thorn Tree"
)
local ids, assets = {}, 0
local catalog = fs.readFile("assets/catalog/roblox-vegetation-asset-ids.md")
for name, spec in tool.ASSETS do
	assets += 1
	ids[spec[1]] = name
	check(
		"id in the catalogue: " .. name,
		string.find(catalog, "| " .. name .. " | " .. string.format("%d", spec[1]) .. " |", 1, true) ~= nil
	)
end
local distinct = 0
for _ in ids do
	distinct += 1
end
check("40 assets, each with its own id", assets == 40 and distinct == 40, assets)

local line = tool.segments("-10,0,10,0,10,30.5")
check("path text", #line == 2 and line[2][4] == 30.5 and line[1][1] == -10)
check("broken path text", tool.segments("1,2,x,4") == nil and tool.segments("1,2,3") == nil)
check("a single point is no segment", #tool.segments("1,2") == 0)
check(
	"distance to the path",
	near(tool.pathDistance(line, 0, 7), 7)
		and near(tool.pathDistance(line, -13, 4), 5)
		and near(tool.pathDistance(line, 14, 20), 4)
)
check("no path is far away", tool.pathDistance({}, 0, 0) == math.huge)
local function trunk(wanted: number, old: number, distance: number, width: number, limit: string?): boolean
	local gotWidth, gotLimit = tool.trunkWidth(wanted, old, distance)
	return near(gotWidth, width) and gotLimit == limit
end
check("trunk far from a path", trunk(10, 3, 50, 10, nil))
check("trunk clamped", trunk(10, 3, 6.5, 6, "clamped"))
check("trunk never below the old width", trunk(10, 3, 4, 3, "floor") and trunk(10, 3, 0, 3, "floor"))
check("a thinner proxy keeps the old width", trunk(2, 3, 50, 3, "old"))

-- ------------------------------------------------------------------------------------------ the place
check("refused without the nature folder", tool.dryRun().ok == false)
local nature = make("Folder", "VierReiche_Natur", workspace)
local SPRUCE = "rbxassetid://124371315304496"
local function savedTree(realm: string, sector: string, name: string, mesh: string, x: number, height: number)
	local root = nature:FindFirstChild(realm) or make("Folder", realm, nature)
	local folder = root:FindFirstChild(sector) or make("Folder", sector, root)
	local model = make("Model", "env-veg-tree", folder)
	local part = make("MeshPart", name .. " | MOD mesh", make("Model", name .. " | MOD mesh_Node", model))
	part.MeshId = mesh
	part.Size = Vector3.new(height * 0.7, height, height * 0.7)
	part.CFrame = CFrame.new(x, 20 + height / 2, 100) * CFrame.Angles(0, 1, 0)
	local collider = make("Part", "TrunkCollider", model)
	collider.Size = Vector3.new(height * 0.4, height * 0.08, height * 0.08)
	collider.CFrame = CFrame.new(x, 19 + height * 0.2, 100) * CFrame.Angles(0, 0, math.pi / 2)
	-- Lune does not derive Position from CFrame; vr_landscape reads it.
	part.Position, collider.Position = part.CFrame.Position, collider.CFrame.Position
	return part, collider
end
local oak, oakTrunk =
	savedTree("humans", "Sektor_01_01", "Broadleaf Oak A", "rbxassetid://107267292667142", 0, 38)
oak.Color = ORANGE
local atPath, atPathTrunk =
	savedTree("humans", "Sektor_01_01", "Broadleaf Oak A", "rbxassetid://107267292667142", 200, 38)
local spruce = savedTree("humans", "Sektor_01_02", "Spruce small", SPRUCE, 400, 20)
local spruce2 = savedTree("humans", "Sektor_01_02", "Spruce small", SPRUCE, 440, 20)
for _, part in { spruce, spruce2 } do
	make("SurfaceAppearance", "Look", part)
end
local pine = savedTree("dwarves", "Sektor_05_05", "Mountain Pine B", "rbxassetid://77", 6000, 26)
local giant = savedTree("elves", "Sektor_02_02", "Silverleaf Tree B", "rbxassetid://91388072772592", 800, 90)
local dead = savedTree("orcs", "Sektor_03_03", "Charred Tree A", "rbxassetid://88", 1200, 26)
local bush =
	make("MeshPart", "Hazel A | MOD mesh", make("Model", "env-veg-hazel", nature.humans.Sektor_01_01))
bush.MeshId = "rbxassetid://99"

check("refused without footpaths", tool.dryRun().ok == false and tool.apply().ok == false)
for _, realm in { "humans", "elves", "dwarves", "orcs" } do
	make("Folder", realm .. "_Pfade", nature)
end
local none = tool.dryRun()
check("refused with empty footpaths", none.ok == false and tool.apply().ok == false, none.error)
for _, realm in { "humans", "elves", "dwarves" } do
	make("StringValue", "Pfad_1", nature[realm .. "_Pfade"]).Value = "-9000,-9000,-8000,-9000"
end
check("one realm without footpaths is enough", tool.dryRun().ok == false)
-- The path of another realm passes 4 studs beside the second oak.
make("StringValue", "Pfad_1", nature.orcs_Pfade).Value = "204,0,204,300"

local scatter = make("Folder", "EldoriaForestScatter", replicated)
local function template(name: string, realm: string, family: string, mesh: string, height: number, color: any)
	local part = make("MeshPart", name, scatter)
	part.MeshId = mesh
	part.Size = Vector3.new(height * 0.7, height, height * 0.7)
	part.CFrame = CFrame.new(0, height / 2, 0)
	part.Color = color
	for key, value in
		{
			Realm = realm,
			Family = family,
			Height = height,
			Crown = height * 0.7,
			Trunk = height * 0.08,
			TrunkHeight = height * 0.4,
			ScaleMin = 0.8,
			ScaleMax = 1.2,
			Weight = 5,
			Paint = family == "broadleaf",
		}
	do
		part:SetAttribute(key, value)
	end
	return part
end
local WHITE = Color3.new(1, 1, 1)
template("Baum_1", "humans", "conifer", SPRUCE, 20, WHITE)
template("Baum_4", "elves", "broadleaf", "rbxassetid://131282044518679", 50, PINK)
template("Baum_5", "elves", "broadleaf", "rbxassetid://91388072772592", 60, GREEN)
template("Baum_6", "elves", "broadleaf", "rbxassetid://107267292667142", 60, GREEN)
template("Baum_7", "humans", "broadleaf", "rbxassetid://91388072772592", 40, GREEN)
template("Baum_9", "humans", "broadleaf", "rbxassetid://111355945067939", 40, ORANGE)
template("Baum_12", "dwarves", "conifer", "rbxassetid://77", 26, WHITE)
template("Baum_15", "orcs", "burnt", "rbxassetid://88", 26, WHITE)
make("MeshPart", "bluebell", scatter).MeshId = "rbxassetid://55"

local function snapshot(root: any): string
	local out = {}
	for _, inst in root:GetDescendants() do
		if inst:IsA("BasePart") then
			local attributes = {}
			for key, value in inst:GetAttributes() do
				table.insert(attributes, key .. "=" .. tostring(value))
			end
			table.sort(attributes)
			local mesh = if inst:IsA("MeshPart") then inst.MeshId else ""
			table.insert(
				out,
				table.concat({
					inst.Name,
					mesh,
					tostring(inst.Size),
					tostring(inst.CFrame),
					tostring(inst.Color),
					#inst:GetChildren(),
					table.concat(attributes, ","),
				}, " ")
			)
		end
	end
	-- Lune turns -0 into 0 when a CFrame is written back.
	return (string.gsub(table.concat(out, "\n"), " %-0([, ])", " 0%1"))
end
local before, beforeTemplates = snapshot(nature), snapshot(scatter)
local dry = tool.dryRun()
check("dry run", dry.ok and dry.trees == 7 and dry.unmapped == 0, dry.error or dry.trees)
check(
	"dry run writes nothing",
	snapshot(nature) == before and snapshot(scatter) == beforeTemplates and #storage:GetChildren() == 0
)
check(
	"counts per name and asset",
	dry.counts["Broadleaf Oak A"]["env-toy-broadleaf-large-autumn"] == 1
		and dry.counts["Broadleaf Oak A"]["env-toy-broadleaf-large-summer"] == 1
		and dry.counts["Mountain Pine B"]["env-toy-conifer-medium-snow"] == 1
		and dry.counts["Hazel A"] == nil
)
check("the path of the other realm hits the floor", dry.floorCases == 1 and dry.floorList[1].x == 200)
check("the widest comes first", near(dry.widest[1].width, 10.89) and dry.widest[1].x == 0)
local mapped = {}
for _, entry in dry.templates do
	mapped[entry.template] = entry.asset
end
for name, want in
	{
		Baum_1 = "conifer-small-summer",
		Baum_4 = "broadleaf-large-spring",
		Baum_5 = "elf-silverleaf-tree-b",
		Baum_6 = "elf-silverleaf-tree-a",
		Baum_7 = "birch-a",
		Baum_9 = "broadleaf-large-autumn",
		Baum_12 = "conifer-medium-summer",
		Baum_15 = "broadleaf-medium-burnt",
	}
do
	check(name .. " -> " .. want, mapped[name] == "env-toy-" .. want, mapped[name])
end
check("only the tree templates", #dry.templates == 8)

local wrongSize = false
roblox.implementMethod("InsertService", "LoadAsset", function(_, id)
	loads[id] = (loads[id] or 0) + 1
	local spec = tool.ASSETS[ids[id]]
	local model = make("Model", "upload", nil)
	local mesh = make("MeshPart", "mesh", model)
	mesh.MeshId = "rbxassetid://9" .. string.format("%d", id)
	mesh.Size = Vector3.new(spec[3], if wrongSize then spec[2] * 2 else spec[2], spec[3] * 0.9)
	mesh.CFrame = CFrame.new(3, 4, 5)
	return model
end)
wrongSize = true
check("an upload with other proportions is refused", tool.apply().ok == false and snapshot(nature) == before)
wrongSize = false
check("unknown sector", tool.apply({ sectors = { "humans/Sektor_99_99" } }).ok == false)
local refused = tool.apply({ maxTrunk = 10 })
check(
	"too wide is refused and changes nothing",
	refused.ok == false and refused.tooWide == 1 and snapshot(nature) == before,
	refused.error
)

-- The second spruce stops the run; the next run finishes it from its record.
applyLimit = 1
local broken = tool.apply({ sectors = { "humans/Sektor_01_02" } })
applyLimit = math.huge
check("a run that stops says so", broken.ok == false and broken.changed == 1 and broken.remaining == 6)
table.clear(loads)
local result = tool.apply({ templates = true })
check(
	"apply",
	result.ok and result.changed == 6 and result.marked == 1 and result.remaining == 0,
	result.error or result.changed
)
check("templates", result.changedTemplates == 8 and result.remainingTemplates == 0)
local once = true
for _, count in loads do
	once = once and count == 1
end
check("every asset is loaded once", once)
check(
	"the oak keeps height, foot, name and yaw",
	near(oak.Size.Y, 38)
		and (oak.CFrame.Position - Vector3.new(0, 39, 100)).Magnitude < 0.01
		and oak.CFrame.LookVector:Dot((CFrame.Angles(0, 1, 0) :: any).LookVector) > 0.9999
		and oak.Name == "Broadleaf Oak A | MOD mesh"
		and near(oak.Size.X, 38.873)
)
check(
	"colour and marks",
	oak.Color == WHITE and oak:GetAttribute("Spielzeug") == true and oak:GetAttribute("Repaired") == 2
)
check(
	"undo record",
	oak:GetAttribute("ToyVorMesh") == "rbxassetid://107267292667142"
		and near(oak:GetAttribute("ToyVorSize").X, 38 * 0.7)
		and near(oak:GetAttribute("ToyVorColor").R, ORANGE.R)
		and oak:GetAttribute("ToyVorCFrame") ~= nil
		and near(oak:GetAttribute("ToyVorTrunkSize").Y, 38 * 0.08)
		and oak:GetAttribute("ToyVorTrunkCFrame") ~= nil
)
check(
	"the collider grows from its old bottom",
	near(oakTrunk.Size.Y, 10.89)
		and near(oakTrunk.Size.X, 13.26)
		and near(oakTrunk.CFrame.Position.Y - 13.26 / 2, 19)
		and math.abs(oakTrunk.CFrame.RightVector.Y) > 0.999
)
check(
	"the collider at the path stays narrow",
	near(atPathTrunk.Size.Y, 38 * 0.08) and near(atPath.Size.Y, 38)
)
for name, part in { first = spruce, second = spruce2 } do
	check(
		"the " .. name .. " spruce",
		near(part.Size.Y, 20)
			and part:FindFirstChildOfClass("SurfaceAppearance") == nil
			and near(part:GetAttribute("ToyVorSize").X, 14)
			and part:GetAttribute("ToyVorMesh") == SPRUCE
			and part:GetAttribute("ToyVorLook") == "Look_1"
	)
end
check("one copy of the texture", #storage.VR_ToyTreeBackup:GetChildren() == 1)
check("snow pine and burnt tree", pine.MeshId ~= "rbxassetid://77" and dead.MeshId ~= "rbxassetid://88")
check("the bush is left alone", bush.MeshId == "rbxassetid://99" and bush:GetAttribute("Spielzeug") == nil)
local baum = scatter.Baum_9
check(
	"template attributes",
	baum:GetAttribute("Height") == 40
		and near(baum:GetAttribute("Crown"), 38.873 * 40 / 38)
		and near(baum:GetAttribute("Trunk"), 10.89 * 40 / 38)
		and near(baum:GetAttribute("TrunkHeight"), 13.26 * 40 / 38)
		and baum:GetAttribute("Paint") == false
		and baum:GetAttribute("Weight") == 5
		and near(baum.CFrame.Position.Y, 20)
)
local after, afterTemplates = snapshot(nature), snapshot(scatter)
local again = tool.apply({ templates = true })
check(
	"a second run changes nothing",
	again.ok
		and again.changed == 0
		and again.changedTemplates == 0
		and again.marked == 7
		and snapshot(nature) == after
		and snapshot(scatter) == afterTemplates
)

-- ------------------------------------------------------------------------------------------ the other tools
local landscape = load("vr_landscape")
oak:SetAttribute("Repaired", nil) -- only the mark protects it now
local kept = snapshot(nature)
local repaired = landscape.repair()
check("repair skips toy trees", repaired.ok and repaired.changed == 0 and snapshot(nature) == kept)
local plain = savedTree("elves", "Sektor_02_02", "Silverleaf Tree A", "rbxassetid://1", 900, 30)
plain:SetAttribute("Repaired", 2)
local giantSize = giant.Size
local grown = landscape.grow()
check(
	"grow skips toy trees",
	grown.ok and grown.changed == 1 and giant.Size == giantSize and plain.Size.Y > 40,
	grown.changed
)

-- ------------------------------------------------------------------------------------------ villages: rules
for _, row in
	{
		{ "Broadleaf Oak A", 38, nil, "broadleaf-large-summer" },
		{ "Broadleaf Oak B", 27, { color = ORANGE }, "broadleaf-medium-autumn" },
		{ "Broadleaf Oak C", 20, nil, "oak-large-a" },
		{ "Birch A", 30, nil, "birch-a" },
		{ "Birch B", 30, nil, "birch-b" },
		{ "Spruce large", 40, nil, "conifer-large-summer" },
		{ "Spruce large (snow)", 40, nil, "conifer-large-snow" },
		{ "Spruce small (snow)", 15, nil, "conifer-small-snow" },
		{ "Spruce small", 15, { onSnow = true }, "conifer-small-snow" },
		{ "Mountain Pine B", 26, nil, "conifer-medium-summer" },
		{ "Mountain Pine B (snow)", 26, nil, "conifer-medium-snow" },
		{ "Apple Tree", 14, nil, "fruit-tree-a" },
		{ "Moon Willow", 24, nil, "elf-moon-willow-a" },
		{ "Lumen Blossom Tree", 24, nil, "elf-lumen-blossom-tree-a" },
		{ "Weeping Willow", 24, nil, "willow-a" },
		{ "Autumn Maple A", 27, { color = GREEN }, "broadleaf-medium-autumn" },
		{ "Autumn Maple B", 38, nil, "broadleaf-large-autumn" },
		{ "Frost Birch", 27, nil, "broadleaf-medium-snow" },
		{ "Frost Birch (snow)", 27, nil, "broadleaf-medium-snow" },
		{ "Broadleaf Oak A", 27, { onSnow = true }, "broadleaf-medium-summer" },
		{ "Silverleaf Tree A", 40, nil, "elf-silverleaf-tree-a" },
		{ "Silverleaf Tree B", 40, nil, "elf-silverleaf-tree-b" },
		{ "Birch Sapling", 9, nil, "birch-small-a" },
		{ "Oak Sapling", 9, nil, "oak-small-a" },
		{ "Spruce Sapling", 9, nil, "spruce-small-a" },
		{ "Mountain Pine Sapling", 9, nil, "spruce-small-a" },
		{ "Silverleaf Sapling", 9, nil, "elf-silver-sapling-a" },
		{ "Charred Tree A", 13, nil, "broadleaf-small-burnt" },
		{ "Charred Tree B", 27, nil, "broadleaf-medium-burnt" },
		{ "Charred Dead Tree A", 38, nil, "broadleaf-large-burnt" },
		{ "Charred Dead Tree B", 27, { color = ORANGE }, "broadleaf-medium-burnt" },
		{ "Scorched Oak", 27, nil, "broadleaf-medium-burnt" },
		{ "Gnarled Dead Tree A", 27, nil, "broadleaf-medium-burnt" },
		{ "Gnarled Dead Tree B", 27, nil, "broadleaf-medium-burnt" },
		{ "Thorn Tree", 27, nil, "broadleaf-medium-burnt" },
	} :: { any }
do
	local tree = { name = row[1], height = row[2] }
	for key, value in row[3] or {} do
		tree[key] = value
	end
	local got = tool.villageAssetFor(tree)
	check("village " .. row[1] .. " " .. row[2] .. " -> " .. row[4], got == "env-toy-" .. row[4], got)
end
for name, want in
	{
		["Ancient Oak"] = "untouched",
		["Giant Lumen Tree"] = "untouched",
		["Snapped Tree A"] = "unmapped",
		["Mountain Pine A (snow)"] = "unmapped",
		["Hazel Bush A"] = "none",
		["Oak Stump A"] = "none",
		["Pine Litter"] = "none",
		["Charred Root Patch"] = "none",
		["Fallen Log A"] = "none",
		["Stone cloak"] = "none",
	}
do
	check(name .. " is " .. want, (tool.villageKind(name) or "none") == want)
	check(name .. " gets no asset", tool.villageAssetFor({ name = name, height = 20 }) == nil)
end
check(
	"plants are no obstacles, buildings are",
	tool.isPlant("Hazel A | MOD mesh")
		and tool.isPlant("Moon Willow | MOD mesh | glow1")
		and not tool.isPlant("Tree house wall")
		and not tool.isPlant("Oak door | MOD mesh")
)
for name, spec in tool.ASSETS do
	local file = fs.readFile("assets/specs/" .. name .. ".json")
	local dims = serde.decode("json", file)
	local proxy = dims.collision.proxies[1].sizeStuds
	local size = dims.dimensions
	check(
		"spec of " .. name,
		math.abs(size[3] - spec[2]) < 0.02
			and math.abs(math.max(size[1], size[2]) - spec[3]) < 0.02
			and math.abs(math.max(proxy[1], proxy[2]) - spec[4]) < 0.02
			and math.abs(proxy[3] - spec[5]) < 0.02
	)
end
check(
	"garden beds and meadows are no obstacles",
	tool.isPlant("Crop furrow")
		and tool.isPlant("Garden flowers")
		and tool.isPlant("Meadow patch")
		and tool.isPlant("Wildflower | MOD mesh")
		and not tool.isPlant("Meadow house wall")
)
local function box(x: number, size: number, turn: number): any
	return { cf = CFrame.new(x, 0, 0) * CFrame.Angles(0, turn, 0), size = Vector3.new(size, size, size) }
end
check(
	"turned boxes",
	tool.boxesOverlap(box(0, 2, 0), box(1.9, 2, 0))
		and not tool.boxesOverlap(box(0, 2, 0), box(2, 2, 0))
		and tool.boxesOverlap(box(0, 2, 0), box(2.3, 2, math.pi / 4))
		and not tool.boxesOverlap(box(0, 2, 0), box(2.5, 2, math.pi / 4))
)
local grid = tool.newGrid()
grid.want({ -5, -5, 5, 5 })
local inside, big = {}, {}
check(
	"grid",
	grid.add({ -40, -1, 1, 1 }, inside)
		and grid.add({ -900, -900, 900, 900 }, big)
		and not grid.add({ 500, 500, 510, 510 }, {})
		and #grid.near({ -5, -5, 5, 5 }) == 2
		and #grid.near({ 5000, 0, 5010, 5 }) == 0
)

-- ------------------------------------------------------------------------------------------ villages: the place
check("refused without the villages", tool.dryRun({ villages = true }).ok == false)
local realms = make("Folder", "VierReiche", workspace)
local village = make("Folder", "Dorf_A", realms)
-- Upright, 27 high, 20 wide, foot on y = 0, path far away; collider 2 wide.
local function villageTree(name: string, x: number, collider: boolean, turn: any?): (any, any, any)
	local model = make("Model", "env-veg-tree", village)
	local part = make("MeshPart", name .. " | MOD mesh", make("Model", name .. " | MOD mesh_Node", model))
	part.MeshId = "rbxassetid://4711"
	part.Size = Vector3.new(20, 27, 20)
	part.CFrame = (turn or CFrame.new()) * CFrame.new(0, 13.5, 0) + Vector3.new(x, 0, 3000)
	part.CanCollide = false
	local trunkPart = nil
	if collider then
		trunkPart = make("Part", "TrunkCollider", model)
		trunkPart.Size = Vector3.new(11, 2, 2)
		trunkPart.CFrame = CFrame.new(x, 5.5, 3000) * CFrame.Angles(0, 0, math.pi / 2)
		trunkPart.CanCollide = true
	end
	return part, trunkPart, model
end
-- A wall whose near face is `gap` studs beside the middle of the tree.
local function wall(x: number, gap: number, height: number?): any
	local part = make("Part", "Wall", village)
	part.Size = Vector3.new(1, height or 20, 30)
	part.CFrame = CFrame.new(x + gap + 0.5, (height or 20) / 2, 3000)
	part.CanCollide, part.CanQuery = false, false -- like the kit buildings
	return part
end
local free, freeTrunk = villageTree("Broadleaf Oak A", 0, true)
local bare = villageTree("Broadleaf Oak A", 200, false)
-- Two trees and one collider in one model: it belongs to neither.
local pairA, _, pairModel = villageTree("Broadleaf Oak A", 400, false)
local pairB = villageTree("Ancient Oak", 430, false)
pairB.Parent = pairModel
local shared = make("Part", "TrunkCollider", pairModel)
shared.Size, shared.CFrame =
	Vector3.new(11, 2, 2), CFrame.new(400, 5.5, 3000) * CFrame.Angles(0, 0, math.pi / 2)
local solid, solidTrunk = villageTree("Broadleaf Oak A", 600, true)
solid.CanCollide = true
local solidBare = villageTree("Broadleaf Oak A", 800, false)
solidBare.CanCollide = true
-- Visible trunk 7.73 wide: half 3.87, at 0.75 half 2.9.
local shrunk, shrunkTrunk = villageTree("Broadleaf Oak A", 1000, true)
wall(1000, 3.3)
local stuck, stuckTrunk = villageTree("Broadleaf Oak A", 1200, true)
wall(1200, 2)
local inWall = villageTree("Broadleaf Oak A", 1400, true)
wall(1400, 0.5) -- the old trunk stands in it already
local paved = villageTree("Broadleaf Oak A", 1600, true)
wall(1600, 2, 1)
-- The collider stands 2.5 beside the tree: the wall is clear of the visible trunk only.
local beside, besideTrunk = villageTree("Broadleaf Oak A", 1800, true)
besideTrunk.CFrame = besideTrunk.CFrame + Vector3.new(2.5, 0, 0)
wall(1800, 4.5)
local nearPath, nearPathTrunk = villageTree("Broadleaf Oak A", 2000, true)
make("StringValue", "Pfad_2", nature.orcs_Pfade).Value = "2006,2900,2006,3100"
local LEAN = CFrame.Angles(0, 0.7, 0) * CFrame.Angles(math.rad(20), 0, 0)
local leaning = villageTree("Broadleaf Oak A", 2200, false, LEAN)
local onSide = villageTree("Broadleaf Oak A", 2400, false)
onSide.Size = Vector3.new(20, 20, 27) -- local Z points up
onSide.CFrame = CFrame.new(2400, 13.5, 3000) * LEAN * CFrame.Angles(-math.pi / 2, 0, 0)
local snowPine = villageTree("Mountain Pine B (snow)", 2600, false)
local onSnow = villageTree("Spruce large", 5200, false)
local willow = villageTree("Moon Willow", 2800, false)
make("MeshPart", "Moon Willow | MOD mesh | glow1", willow.Parent)
villageTree("Snapped Tree A", 3000, false)
make("MeshPart", "Hazel A | MOD mesh", village)
local showcase = make("Folder", "VR_Showcase", realms)
make("MeshPart", "Birch A | MOD mesh", showcase)

-- The nature run knows nothing of villages and buildings.
local natureWall = make("Part", "Wall", workspace)
natureWall.Size, natureWall.CFrame = Vector3.new(1, 60, 30), CFrame.new(903, 30, 100)
plain.CanCollide = true
local villagesBefore = snapshot(realms)
local natureRun = tool.apply()
check(
	"nature mode does not change with villages and buildings around",
	natureRun.ok
		and natureRun.changed == 1
		and natureRun.remaining == 0
		and natureRun.remainingTemplates == 0
		and natureRun.blocked == nil
		and natureRun.obstacles == nil
		and snapshot(realms) == villagesBefore
		and plain:GetAttribute("Spielzeug") == true
		and plain:GetAttribute("ToyVorScale") == nil
		and plain:GetAttribute("ToyVorCollide") == nil
		and plain.CanCollide
		and near(plain.Size.Y, plain:GetAttribute("ToyVorSize").Y),
	natureRun.error
)

local function has(list: any, name: string, x: number): boolean
	for _, text in list do
		if string.find(text, string.format("%s at %.1f,", name, x), 1, true) then
			return true
		end
	end
	return false
end
local natureBefore = snapshot(nature)
local dryVillages = tool.dryRun({ villages = true })
check("village dry run", dryVillages.ok and dryVillages.trees == 16, dryVillages.error or dryVillages.trees)
check("village dry run writes nothing", snapshot(realms) == villagesBefore)
check(
	"not together with sectors or templates",
	not tool.dryRun({ villages = true, templates = true }).ok
		and not tool.dryRun({ villages = true, sectors = {} }).ok
)
check(
	"unmapped, untouched and glow parts are named",
	dryVillages.unmapped == 1
		and dryVillages.unmappedNames["Snapped Tree A"] == 1
		and dryVillages.untouched["Ancient Oak"] == 1
		and dryVillages.extraParts["Moon Willow | MOD mesh | glow1"] == 1
)
check(
	"skipped, scaled, tilted",
	dryVillages.collideMeshes == 2
		and dryVillages.skippedCollide == 1
		and has(dryVillages.skippedCollideList, "Broadleaf Oak A", 800)
		and dryVillages.blocked == 1
		and has(dryVillages.blockedList, "Broadleaf Oak A", 1200)
		and dryVillages.scaled == 1
		and has(dryVillages.scaledList, "Broadleaf Oak A", 1000)
		and dryVillages.tilted == 2
		and dryVillages.keptForBuilding == 1
		and has(dryVillages.keptForBuildingList, "Broadleaf Oak A", 1800),
	table.concat(dryVillages.blockedList, "; ") .. " / " .. table.concat(dryVillages.scaledList, "; ")
)
local narrow = tool.apply({ villages = true, maxTrunk = 7 })
check(
	"too wide is refused in the villages",
	not narrow.ok and narrow.tooWide > 0 and snapshot(realms) == villagesBefore
)

-- Interrupted at every tree: the result is the one of a single run.
local originals = {}
for _, inst in realms:GetDescendants() do
	if inst:IsA("BasePart") then
		table.insert(originals, {
			inst,
			inst.Size,
			inst.CFrame,
			inst.Color,
			inst.CanCollide,
			inst:IsA("MeshPart") and inst.MeshId,
		})
	end
end
local whole = tool.apply({ villages = true })
check(
	"village apply",
	whole.ok and whole.changed == 14 and whole.remaining == 2,
	whole.error or whole.changed
)
local wholeState = snapshot(realms)
for _, entry in originals do
	local part = entry[1]
	if part.Name ~= "TrunkCollider" and part:GetAttribute("ToyVorMesh") == nil then
		continue
	end
	part.Size, part.CFrame, part.Color, part.CanCollide = entry[2], entry[3], entry[4], entry[5]
	if entry[6] then
		part.MeshId = entry[6]
	end
	for key in part:GetAttributes() do
		part:SetAttribute(key, nil)
	end
end
check("the test starts over", snapshot(realms) == villagesBefore)
local stops = 0
for _ = 1, 40 do
	applyLimit = 1
	if tool.apply({ villages = true }).ok then
		break
	end
	stops += 1
end
applyLimit = math.huge
check(
	"reruns after interruptions give the same result",
	stops == 13 and snapshot(realms) == wholeState,
	stops
)
local rerun = tool.apply({ villages = true })
check(
	"a second village run changes nothing",
	rerun.ok
		and rerun.changed == 0
		and rerun.marked == 14
		and rerun.remaining == 2
		and snapshot(realms) == wholeState
)
check("village mode leaves the nature alone", snapshot(nature) == natureBefore)

local function swapped(part: any): boolean
	return part:GetAttribute("Spielzeug") == true and part:GetAttribute("ToyVorMesh") == "rbxassetid://4711"
end
check(
	"collider from the own model",
	swapped(free)
		and near(freeTrunk.Size.Y, 7.73)
		and near(freeTrunk.CFrame.Position.Y - freeTrunk.Size.X / 2, 0)
)
check("no collider is added", swapped(bare) and #bare.Parent.Parent:GetChildren() == 1)
check(
	"a collider between two trees belongs to none",
	swapped(pairA) and pairB.MeshId == "rbxassetid://4711" and near(shared.Size.Y, 2)
)
check(
	"solid mesh with a collider",
	swapped(solid)
		and not solid.CanCollide
		and solid:GetAttribute("ToyVorCollide") == true
		and solidTrunk.CanCollide
)
check(
	"solid mesh without a collider is left alone",
	not swapped(solidBare) and solidBare.CanCollide and next(solidBare:GetAttributes()) == nil
)
check(
	"smaller beside a wall",
	near(shrunk.Size.Y, 27 * 0.75)
		and near(shrunk.CFrame.Position.Y, 27 * 0.75 / 2)
		and shrunk:GetAttribute("ToyVorScale") == 0.75
		and near(shrunkTrunk.Size.Y, 7.73 * 0.75)
)
check(
	"the old tree stays when it cannot fit",
	stuck.MeshId == "rbxassetid://4711" and near(stuckTrunk.Size.Y, 2) and next(stuck:GetAttributes()) == nil
)
check("a wall the old trunk touched does not count", swapped(inWall) and near(inWall.Size.Y, 27))
check("paving does not count", swapped(paved) and near(paved.Size.Y, 27))
check("the collider keeps its width at a wall", near(beside.Size.Y, 27) and near(besideTrunk.Size.Y, 2))
check("the path clamps in the villages too", near(nearPath.Size.Y, 27) and near(nearPathTrunk.Size.Y, 5))
for name, part in { leaning = leaning, ["on its side"] = onSide } do
	local x = if part == leaning then 2200 else 2400
	local up = (LEAN :: any).UpVector
	local foot = if part == leaning then Vector3.new(x, 0, 3000) else Vector3.new(x, 13.5, 3000) - up * 13.5
	check(
		"tilted tree " .. name,
		near(part.Size.Y, 27)
			and part.CFrame.UpVector:Dot(up) > 0.99999
			and part.CFrame.LookVector:Dot((LEAN :: any).LookVector) > 0.99999
			and (part.CFrame.Position - up * 13.5 - foot).Magnitude < 0.01,
		tostring(part.CFrame)
	)
end
check(
	"snow by name and by ground",
	whole.counts["Mountain Pine B (snow)"]["env-toy-conifer-medium-snow"] == 1
		and whole.counts["Spruce large"]["env-toy-conifer-large-snow"] == 1
		and swapped(snowPine)
		and swapped(onSnow)
)
check("the showcase is left alone", showcase:GetChildren()[1]:GetAttribute("Spielzeug") == nil)

running = true
check("refused in a playtest", tool.dryRun().ok == false and tool.apply().ok == false)
finish()
