-- Run: lune run tests/studio-tools/woodhouses.test.luau
-- Dry run of tools/studio/vr_woodhouses.luau with the generated manifest and house data on a turned copy of the bundle.
-- Not covered: real meshes, textures, looks, streaming, the prompts of the running game.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Support = require("./support")
local check, finish = Support.runner("woodhouses")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local place = Instance.new("DataModel")
local storage = place:GetService("ServerStorage")
local running = false
roblox.implementMethod("RunService", "IsRunning", function()
	return running
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)

local mounted: { [string]: any } = {}
local function load(path: string): any
	return luau.load(fs.readFile(path), {
		debugName = path,
		environment = {
			game = place,
			Instance = Instance,
			CFrame = CFrame,
			Vector3 = Vector3,
			Color3 = roblox.Color3,
			Enum = Enum,
			task = { wait = function() end },
			require = function(module)
				return mounted[module.Name]
			end,
		},
		injectGlobals = true,
	})()
end

local manifest = load("tools/studio/vr_kit_manifest_wood.luau")
local data = load("tools/studio/vr_woodhouse_data.luau")
local wood = load("tools/studio/vr_woodhouses.luau")

local tools = Instance.new("Folder")
tools.Name = "_VR_Tools"
tools.Parent = storage
check("check needs the mounted modules", wood.check().ok == false)
for name, value in { KitManifestWood = manifest, WoodHouseData = data } do
	local module = Instance.new("ModuleScript")
	module.Name = name
	module.Parent = tools
	mounted[name] = value
end
check("check needs the bundle", string.find(wood.check().error, "KitWoodhouse1", 1, true) ~= nil)

local function import(scale: number)
	local old = storage:FindFirstChild("KitWoodhouse1")
	if old then
		old.Parent = nil
	end
	local model = Instance.new("Model")
	model.Name = "KitWoodhouse1"
	local spin = CFrame.new(310, 22, -95) * CFrame.Angles(0, math.rad(156.8), 0)
	for _, list in { manifest.bundles[1].markers, manifest.bundles[1].meshes } do
		for _, mesh in list do
			local part = Instance.new("MeshPart")
			part.Name = mesh.name
			part.Size = Vector3.new(table.unpack(mesh.size)) * scale
			part.CFrame = spin * CFrame.new(Vector3.new(table.unpack(mesh.center)) * scale)
			part.Parent = model
		end
	end
	model.Parent = storage
end
import(1.1)
check("another scale is refused", wood.prepare().ok == false and storage:FindFirstChild("VR_WoodLib") == nil)
import(1)
local other = Instance.new("Folder")
other.Name = "VR_KitLib"
other.Parent = storage
check("assemble needs the library", pcall(wood.assemble, "house-a", CFrame.identity) == false)
check("check", wood.check().ok, wood.check().error)
check("check writes nothing", storage:FindFirstChild("VR_WoodLib") == nil)
running = true
check("no prepare in a playtest", wood.prepare().ok == false)
running = false
local prepared = wood.prepare()
check("prepare", prepared.ok and prepared.residual < 0.05, prepared.error)
check("the library of the other kits stays", other.Parent == storage)

-- Texture ids are the ones of the uploaded sheets.
local ids = serde.decode("json", fs.readFile("assets/studio/trim-sheet-ids.json"))
local sheetOf = {}
for _, mesh in manifest.bundles[1].meshes do
	sheetOf[mesh.name] = ids[mesh.sheet]
end
local wrongSheet = nil
for _, part in storage.VR_WoodLib:GetDescendants() do
	if part:IsA("MeshPart") then
		local look, sheet = part:FindFirstChildWhichIsA("SurfaceAppearance"), sheetOf[part.Name]
		if
			look == nil
			or look.ColorMap ~= "rbxassetid://" .. sheet.albedo
			or look.NormalMap ~= "rbxassetid://" .. sheet.normal
			or look.RoughnessMap ~= "rbxassetid://" .. sheet.roughness
		then
			wrongSheet = part.Name
		end
	end
end
check("trim sheets", wrongSheet == nil, wrongSheet)

local function near(a: any, b: any, tolerance: number): boolean
	return (a - b).Magnitude <= tolerance
end
-- Low and high corner of parts in the frame of the house.
local function box(parts: { any }, frame: any): (any, any)
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, part in parts do
		local cf, half = frame:Inverse() * part.CFrame, part.Size / 2
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local p = cf * Vector3.new(sx * half.X, sy * half.Y, sz * half.Z)
					low, high = low:Min(p), high:Max(p)
				end
			end
		end
	end
	return low, high
end

local frame = CFrame.new(120, 9, -340) * CFrame.Angles(0, math.rad(37), 0)
for _, row in wood.houses() do
	local id, house = row.id, data.houses[row.id]
	local model = wood.assemble(id, frame)
	check(id .. " is a model streamed as a whole", model.ModelStreamingMode == Enum.ModelStreamingMode.Atomic)
	check(id .. " instance count", wood.count(id) == 1 + #model:GetDescendants(), #model:GetDescendants())
	check(
		id .. " footprint",
		near(model:GetAttribute("Footprint"), Vector3.new(row.w, house.height, row.d), 1e-3)
	)
	check(id .. " door", near(model:GetAttribute("DoorPoint"), Vector3.new(row.doorX, 0, row.doorZ), 1e-3))
	local foundation = model:FindFirstChild("Foundation")
	local low, high = box({ foundation }, frame)
	check(id .. " foundation ends at the ground", math.abs(high.Y) < 0.01 and low.Y < -3)
	check(
		id .. " foundation is the footprint without the eaves",
		math.abs(foundation.Size.X + 2.2 - row.w) < 0.01 and math.abs(foundation.Size.Z + 2.2 - row.d) < 0.01
	)

	-- The meshes with closed leaves fill the footprint of the data: pivots, turn and leaf positions are right.
	local visual, bad = {}, nil
	for _, part in model:GetDescendants() do
		if part:IsA("MeshPart") then
			table.insert(visual, part)
			if part.CanCollide or part.CanQuery or part.CanTouch or not part.Anchored then
				bad = part.Name
			end
		elseif part:IsA("Part") and part ~= foundation then
			if part.Transparency ~= 1 or not part.CanCollide or not part.Anchored then
				bad = part.Name
			end
		end
	end
	check(id .. " meshes do not collide, boxes are invisible", bad == nil, bad)
	low, high = box(visual, frame)
	check(
		id .. " meshes fill the footprint",
		math.abs(high.X - row.w / 2) < 0.15
			and math.abs(low.X + row.w / 2) < 0.15
			and math.abs(high.Z - row.d / 2) < 0.15
			and math.abs(low.Z + row.d / 2) < 0.15
			and math.abs(high.Y - house.height) < 0.6,
		tostring(low) .. " / " .. tostring(high)
	)
	check(id .. " collision boxes", #model.Collision:GetChildren() == #house.boxes)

	check(id .. " openables", #model.Openables:GetChildren() == #house.openables)
	for _, spec in house.openables do
		local openable = model.Openables:FindFirstChild(spec.id)
		local name = id .. " " .. spec.id
		check(
			name .. " is tagged and streamed as a whole",
			openable:HasTag("EldoriaOpenable")
				and openable.ModelStreamingMode == Enum.ModelStreamingMode.Atomic
				and openable:GetAttribute("OpenAngle") == spec.openAngle
				and openable:GetAttribute("Label") == spec.label
		)
		local collider = openable:FindFirstChild("Collider")
		check(name .. " collider", collider ~= nil and collider:IsA("BasePart") and collider.CanCollide)
		for _, leafSpec in spec.leaves do
			local leaf = openable:FindFirstChild(leafSpec.name)
			local hinge = leaf and leaf:FindFirstChild("Hinge")
			check(name .. " leaf", hinge ~= nil and leaf:GetAttribute("HingeSign") == leafSpec.hingeSign)
			local pivot = leaf.CFrame * hinge.CFrame
			check(
				name .. " hinge",
				near(pivot.Position, frame * Vector3.new(table.unpack(leafSpec.position)), 0.01)
					and near(
						pivot.YVector,
						frame:VectorToWorldSpace(Vector3.new(table.unpack(leafSpec.hingeY))),
						0.01
					)
			)
			-- Same formula as src/client/EldoriaDoors.client.luau: an open leaf leaves the opening.
			local turn = CFrame.Angles(0, math.rad(spec.openAngle * leafSpec.hingeSign), 0)
			local open = pivot * turn * hinge.CFrame:Inverse()
			local moved = collider.CFrame:PointToObjectSpace(open.Position)
			local half = collider.Size / 2
			check(
				name .. " opens",
				math.abs(moved.X) > half.X or math.abs(moved.Y) > half.Y or math.abs(moved.Z) > half.Z,
				tostring(moved)
			)
			check(
				name .. " leaf lies in its opening",
				near(leaf.CFrame.Position, collider.CFrame.Position, 4)
			)
		end
	end

	local missing, shifted = nil, 0
	for yaw = 0, 355, 5 do
		local point = wood.chestPoint(id, yaw)
		if point == nil then
			missing = yaw
		else
			shifted = math.max(shifted, (point - model:GetAttribute("ChestSpot")).Magnitude)
		end
	end
	check(id .. " has room for a chest at every turn", missing == nil, missing)
	print(string.format("%s: chest up to %.1f studs from its spot", id, shifted))
end

for id in data.props do
	local model = wood.prop(id, frame)
	check(id .. " count", wood.count(id) == 1 + #model:GetDescendants())
	local low, high = box(model.Visual:GetChildren(), frame)
	local w, d = wood.propSize(id)
	check(
		id .. " fills its footprint",
		math.abs(high.X - low.X - w) < 0.2 and math.abs(high.Z - low.Z - d) < 0.2,
		tostring(high - low)
	)
end
check("unknown house", pcall(wood.assemble, "house-z", frame) == false)
check("clear", wood.clear().removed and storage:FindFirstChild("VR_WoodLib") == nil)
check(
	"clear keeps the bundle and the other library",
	storage:FindFirstChild("KitWoodhouse1") ~= nil and other.Parent == storage
)
finish()
