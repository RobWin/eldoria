-- Run: lune run tests/studio-tools/toytrees.test.luau
-- tools/studio/vr_toytrees.luau on a synthetic place with made-up uploads, and vr_forestscatter / vr_landscape on the
-- swapped trees. Not covered: the real uploads and place, the real ApplyMesh and LoadAsset, the look.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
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
check("31 assets, each with its own id", assets == 31 and distinct == 31, assets)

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
	return table.concat(out, "\n")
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
running = true
check("refused in a playtest", tool.dryRun().ok == false and tool.apply().ok == false)
finish()
