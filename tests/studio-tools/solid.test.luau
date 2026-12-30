-- Run: lune run tests/studio-tools/solid.test.luau
-- The collision repair module on lune instances. The overlap query is a box test on part bounds. Not covered: the real
-- physics shapes, the collision fidelity Studio computes, the window.
local roblox = require("@lune/roblox")
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local Support = require("./support")
local check, finish = Support.runner("solid")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)

local checkModule = Support.load("modules/check.luau")
local solid = luau.load(fs.readFile("tools/studio/eldoria-tools/modules/solid.luau"), {
	debugName = "solid",
	environment = {
		script = { Parent = { check = checkModule } },
		require = function(module: any): any
			return module
		end,
		CFrame = CFrame,
		Vector3 = Vector3,
		Instance = Instance,
		Enum = Enum,
	},
	injectGlobals = true,
})()

local function newWorld(): (any, any)
	local place = Instance.new("DataModel")
	local world = place:GetService("Workspace")
	local services = { Workspace = world, Terrain = world.Terrain }
	function services.partsInBox(box: any, ignore: any): { any }
		local hits = {}
		for _, part in world:GetDescendants() do
			if part:IsA("BasePart") and not part:IsA("Terrain") and part ~= ignore[1] then
				local at, size = part.CFrame.Position, part.Size
				if
					math.abs(at.X - box.cx) < (size.X + box.sx) / 2
					and math.abs(at.Y - box.cy) < (size.Y + box.sy) / 2
					and math.abs(at.Z - box.cz) < (size.Z + box.sz) / 2
				then
					table.insert(hits, part)
				end
			end
		end
		return hits
	end
	return world, services
end

local spot = 0
local function put(parent: any, name: string, x: number, y: number, z: number, class: string?): any
	spot += 100
	local part = Instance.new(class or "MeshPart")
	part.Name = name
	part.Size = Vector3.new(x, y, z)
	part.CFrame = CFrame.new(spot, y / 2, 0)
	part.Anchored, part.CanCollide, part.CanQuery = true, false, false
	part.Parent = parent
	return part
end
local function model(parent: any, name: string): any
	local out = Instance.new("Model")
	out.Name = name
	out.Parent = parent
	return out
end
local function run(services: any, params: any): any
	return solid.apply(solid.plan(params), services)
end
local function kind(partName: string, modelName: string, size: number?): string
	local s = size or 6
	return solid.classify({ partName = partName, modelName = modelName, width = s, height = s, depth = s })
end

check("names: soft", kind("OakLeaves", "") == "soft" and kind("Mesh", "env-townkit-bunting") == "soft")
check("names: door leaf stays passable", kind("Door", "env-crown-house") == "soft")
check("names: tree", kind("Mesh", "env-toy-oak-a") == "tree" and kind("env-veg-spruce-b", "") == "tree")
check(
	"names: stump and trunk are solid themselves",
	kind("tree-stump", "") == "prop" and kind("Trunk", "Oak") == "prop"
)
check("names: tree house is a building", kind("Mesh", "elf-tree-house") == "structure")
check("names: crown is not a crow, wall is a building", kind("env-crown-wall-a", "") == "structure")
check("names: prop and rock", kind("barrel", "") == "prop" and kind("env-boulder", "", 40) == "rock")
check("names: large unknown is a building", kind("Mesh", "thing", 40) == "structure")
check(
	"flat ground cover is no obstacle",
	solid.classify({ partName = "slab", modelName = "", width = 20, height = 0.8, depth = 20 }) == "soft"
)

for _, name in
	{
		"elf-petal-litter-a",
		"BlossomCore",
		"clover-a",
		"daisy-a",
		"foxglove-a",
		"hazel-a",
		"cattails-a",
		"WildFlowers",
	}
do
	check("names: plant " .. name, kind(name, "") == "soft" and kind("Mesh", "env-toy-" .. name) == "soft")
end
for _, name in { "wild", "env-veg-ember-bloom", "env-veg-spore-cap-a", "env-veg-stone-cap" } do
	check("names: plant " .. name, kind(name, "") == "soft" and kind("Mesh", name) == "soft")
end
check("names: thorns stay hard", kind("ember-thorn", "") == "prop")
check("names: a cap on a wall is a building", kind("wall-stone-cap", "") == "structure")
local function roots(name: string, height: number): string
	return solid.classify({ partName = name, modelName = "", width = 11, height = height, depth = 12 })
end
for _, name in { "root", "root-patch", "silver-roots", "charred-roots" } do
	check("names: flat " .. name, roots(name, 1.5) == "soft")
end
check("names: a thick root is solid", roots("root", 5) == "prop")
check("names: a blossom tree has a trunk", kind("Mesh", "env-elfland-tree-blossom-a") == "tree")
check("names: a crown module has none", kind("elfland_tree_crown_green", "") == "soft")
local function flatRock(height: number): string
	return solid.classify({ partName = "rock-group-a", modelName = "", width = 4, height = height, depth = 3 })
end
check("names: a low rock counts, a pebble does not", flatRock(1) == "rock" and flatRock(0.5) == "soft")

-- A scene is one model with loose meshes; the neighbour's trunk must not hide a small spruce.
do
	local world, services = newWorld()
	local scene = model(world, "ElfGlade")
	local spruce = put(scene, "spruce-small-a", 9, 14, 9)
	local x = spruce.CFrame.Position.X
	local neighbour = put(scene, "COL trunk", 2.8, 14, 2.8, "Part")
	neighbour.CanCollide, neighbour.CFrame = true, CFrame.new(x + 3, 7, 3)
	local small = put(scene, "rock-group-a", 3, 1.1, 2)
	function services.setFidelity(): string
		return "Default"
	end
	local record = run(services, { preview = false })
	check("scene: spruce and small rock", record.counts.tree == 1 and record.counts.rock == 1, record.summary)
	local trunk = scene:FindFirstChild("TrunkCollider")
	check(
		"scene: the spruce has its own trunk",
		trunk ~= nil and math.abs(trunk.CFrame.Position.X - x) < 1e-3
	)
	check("scene: the small rock is solid", small.CanCollide)
	check("scene: a second run changes nothing", run(services, { preview = false }).changed == 0)
end

local world, services = newWorld()
local oak = model(world, "env-toy-oak-a")
local crown = put(oak, "Mesh", 20, 30, 20)
local covered = model(world, "env-veg-birch")
local birch = put(covered, "Mesh", 20, 30, 20)
local trunk = put(covered, "TrunkCollider", 2, 12, 2, "Part")
trunk.CanCollide, trunk.Transparency, trunk.CFrame = true, 1, CFrame.new(birch.CFrame.Position.X, 6, 0)
local barrel = put(world, "barrel", 3, 4, 3)
local rock = put(world, "env-rock-big", 40, 30, 30)
local house = put(model(world, "env-crown-house"), "Shell", 20, 20, 20)
local bush = put(world, "SmallBush", 6, 6, 6)
local marker = put(world, "Block", 6, 6, 6)
marker:AddTag("LootContainer")
local npc = model(world, "Guard")
Instance.new("Humanoid").Parent = npc
local body = put(npc, "Body", 6, 6, 6)
-- lune cannot read CollisionFidelity
local shapes = { [barrel] = "Box" }
function services.setFidelity(part: any, name: string): string
	local old = shapes[part] or "Default"
	shapes[part] = name
	return old
end

local preview = run(services, {})
check("preview is the default and changes nothing", preview.changed == 0 and not barrel.CanCollide)
check("preview finds one tree", preview.counts.tree == 1, preview.summary)
check("preview lists the house", preview.counts.structure == 1 and #preview.notes == 4, preview.summary)

local record = run(services, { preview = false })
check("tree, rock and barrel changed", record.changed == 3, record.summary)
local collider = oak:FindFirstChild("TrunkCollider")
check("the tree has a trunk", collider ~= nil and collider.CanCollide and collider.Transparency == 1)
check("the crown stays passable", not crown.CanCollide)
check(
	"the trunk stands on the ground in the middle",
	collider ~= nil
		and math.abs(collider.CFrame.Position.Y - collider.Size.X / 2) < 1e-3
		and math.abs(collider.CFrame.Position.X - crown.CFrame.Position.X) < 1e-3
		and math.abs(collider.CFrame.RightVector.Y) > 0.999
)
check("a tree with a trunk keeps it", #covered:GetChildren() == 2)
check("the barrel is solid, as a hull", barrel.CanCollide and shapes[barrel] == "Hull")
check("also for shots", barrel.CanQuery)
check("the large rock is decomposed", rock.CanCollide and shapes[rock] == "PreciseConvexDecomposition")
check("the house waits for the option", not house.CanCollide)
check("bush, marker and person untouched", not (bush.CanCollide or marker.CanCollide or body.CanCollide))
check("a second run changes nothing", run(services, { preview = false }).changed == 0)

run(services, { preview = false, structures = true })
check("the option includes the house", house.CanCollide)

-- Without the record, as in a later session.
solid.remove(nil, services)
check("remove deletes the trunk", oak:FindFirstChild("TrunkCollider") == nil)
check("remove keeps the older trunk", covered:FindFirstChild("TrunkCollider") == trunk)
check(
	"remove restores every part",
	not (barrel.CanCollide or barrel.CanQuery or rock.CanCollide or house.CanCollide)
		and shapes[barrel] == "Box"
		and barrel:GetAttribute("EldoriaSolid") == nil
)
finish()
