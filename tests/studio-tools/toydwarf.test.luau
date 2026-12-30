-- Run: lune run tests/studio-tools/toydwarf.test.luau
-- Dry run of tools/studio/vr_toydwarf.luau with the generated manifest and data on a turned copy of the bundle.
-- Not covered: real meshes, vertex colours, looks, physics, streaming, the prompts of the running game.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("toydwarf")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local place = Instance.new("DataModel")
local storage, world = place:GetService("ServerStorage"), place:GetService("Workspace")
local running, heightAt, waterAt = false, nil, nil
roblox.implementMethod("RunService", "IsRunning", function()
	return running
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)
local rayBox = { 1e9, -1e9, 1e9, -1e9 }
roblox.implementMethod("Workspace", "Raycast", function(_, from, _, params)
	rayBox = {
		math.min(rayBox[1], from.X),
		math.max(rayBox[2], from.X),
		math.min(rayBox[3], from.Z),
		math.max(rayBox[4], from.Z),
	}
	if not params.IgnoreWater and waterAt then
		return {
			Position = Vector3.new(from.X, waterAt, from.Z),
			Instance = { Name = "Terrain" },
			Material = Enum.Material.Water,
		}
	end
	local y = heightAt(from.X)
	return if y
		then {
			Position = Vector3.new(from.X, y, from.Z),
			Instance = { Name = "Terrain" },
			Material = Enum.Material.Grass,
		}
		else nil
end)

local mounted: { [string]: any } = {}
local function load(path: string): any
	return luau.load(fs.readFile(path), {
		debugName = path,
		environment = {
			game = place,
			workspace = world,
			Instance = Instance,
			CFrame = CFrame,
			Vector3 = Vector3,
			Color3 = roblox.Color3,
			Enum = Enum,
			RaycastParams = {
				new = function()
					return {}
				end,
			},
			task = { wait = function() end },
			require = function(module)
				return mounted[module.Name]
			end,
		},
		injectGlobals = true,
	})()
end

local manifest = load("tools/studio/vr_kit_manifest_toydwarf.luau")
local data = load("tools/studio/vr_toydwarf_data.luau")
local dwarf = load("tools/studio/vr_toydwarf.luau")
local function flat()
	return 12
end
heightAt = flat

local function refused(label: string, options: any, text: string)
	local result = dwarf.build(options)
	check(
		label,
		result.ok == false
			and string.find(result.error, text, 1, true) ~= nil
			and world:FindFirstChild("ToyDwarfLandscape") == nil
			and storage:FindFirstChild("VR_ToyDwarfLib") == nil,
		result.error
	)
end

refused("needs the mounted modules", nil, "vr_toydwarf_data.luau")
local tools = Instance.new("Folder")
tools.Name = "_VR_Tools"
tools.Parent = storage
for name, value in { KitManifestToyDwarf = manifest, ToyDwarfData = data } do
	local module = Instance.new("ModuleScript")
	module.Name = name
	module.Parent = tools
	mounted[name] = value
end
refused("needs the bundle", nil, "pass assetId")
refused("a wrong asset id", { assetId = "abc" }, "not a number")

local function bundle(scale: number): any
	local model = Instance.new("Model")
	model.Name = "KitToydwarf1"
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
	return model
end
local asset, loaded = bundle(1.1), {}
roblox.implementMethod("InsertService", "LoadAsset", function(_, id)
	table.insert(loaded, id)
	return asset
end)
refused("another scale", { assetId = 77 }, "scale 1.1000")
asset = bundle(1)

running = true
refused("a playtest", { assetId = 77 }, "Edit mode")
running = false
heightAt = function(x)
	return 12 + (x - 4500) / 50
end
refused("uneven ground", { assetId = 77 }, "the ground is uneven")
heightAt = function(x)
	return if x > 4600 then nil else 12
end
refused("a hole in the ground", { assetId = 77 }, "no ground at")
heightAt = flat
refused("a tolerance below the foundations", { assetId = 77, tolerance = 9 }, "tolerance is at most")
check(
	"the rays stay in the area",
	rayBox[1] > 4200 and rayBox[2] < 4800 and rayBox[3] > -6300 and rayBox[4] < -5700,
	table.concat(rayBox, " ")
)

local other = Instance.new("Folder")
other.Name = "VR_KitLib"
other.Parent = storage
waterAt = 20
heightAt = function(x)
	return if x > 4500 then 12.75 else 12
end
local first = dwarf.build({ assetId = "rbxassetid://77" })
check("build", first.ok and first.residual < 0.05, first.error)
check("loads by number", loaded[#loaded] == 77)
check(
	"one base height above all samples, not the water",
	first.baseY == 12.75 and first.water > 0,
	first.baseY
)
waterAt, heightAt = nil, flat
local again = dwarf.build()
check(
	"builds again from the library",
	again.ok and again.replaced and again.instances == first.instances,
	again.error
)
local count = 0
for _, child in world:GetChildren() do
	if child.Name == "ToyDwarfLandscape" then
		count += 1
	end
end
check("only one folder", count == 1, count)
check("the library of the other kits stays", other.Parent == storage)

local root = world.ToyDwarfLandscape
local frame = CFrame.new(4500, 12.5, -6000)
check(
	"a model per placement",
	#root.Modules:GetChildren() == #data.layout and #root.Fills:GetChildren() == #data.fills
)
local bad, neon, wedges, outside = nil, 0, 0, nil
for _, part in root:GetDescendants() do
	if part:IsA("BasePart") then
		local at = part.CFrame.Position
		if math.abs(at.X - 4500) > 300 or math.abs(at.Z + 6000) > 300 then
			outside = part.Name
		end
		if not part.Anchored or part.CanTouch then
			bad = part.Name
		end
		if part:IsA("MeshPart") then
			local glows = part.Material == Enum.Material.Neon
			neon += if glows then 1 else 0
			local white = part.Color.R == 1 and part.Color.G == 1 and part.Color.B == 1
			if
				part.CanCollide
				or part.CanQuery
				or not white
				or glows ~= (string.find(part.Name, "__neon", 1, true) ~= nil)
			then
				bad = part.Name
			end
		elseif not part.CanCollide or (part.Transparency == 1) == (part.Parent.Name == "Fills") then
			bad = part.Name
		end
		wedges += if part:IsA("WedgePart") then 1 else 0
	end
end
check("flags, colours and materials", bad == nil, bad)
check("everything in the area", outside == nil, outside)
check("glowing parts and wedges", neon > 50 and wedges > 10, neon .. " " .. wedges)

-- The visible meshes of a placement fill the bounds of its module at the place of the data, also when scaled.
local shifted = nil
for index, item in data.layout do
	local model = root.Modules:GetChildren()[index]
	local at = frame * CFrame.new(Vector3.new(table.unpack(item.p))) * CFrame.Angles(0, math.rad(item.yaw), 0)
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, part in model:GetDescendants() do
		if part:IsA("MeshPart") then
			local cf = at:Inverse() * part.CFrame
			local half = cf:VectorToWorldSpace(part.Size / 2)
			half = Vector3.new(math.abs(half.X), math.abs(half.Y), math.abs(half.Z))
			low, high = low:Min(cf.Position - half), high:Max(cf.Position + half)
		end
	end
	local bounds, scale = data.modules[item.id].bounds, item.scale or 1
	if
		model.Name ~= item.id
		or ((low + high) / 2 - Vector3.new(table.unpack(bounds.p)) * scale).Magnitude > 0.05
		or (high - low - Vector3.new(table.unpack(bounds.s)) * scale).Magnitude > 0.05
	then
		shifted = item.id .. " " .. tostring(low) .. " " .. tostring(high)
	end
end
check("meshes fill the bounds of their modules", shifted == nil, shifted)

local ramp
for _, part in root:GetDescendants() do
	if part.Name == "COL ramp" then
		ramp = part
	end
end
-- The upright face (+Z of a wedge) of the only flight points to world +X, where the landing stands.
check(
	"the ramp rises towards the landing",
	ramp:IsA("WedgePart") and ramp.CFrame.ZVector.X > 0.99 and ramp.CFrame.YVector.Y > 0.99
)

local doors = 0
for _, model in root:GetDescendants() do
	if model:IsA("Model") and model:HasTag("EldoriaOpenable") then
		doors += 1
		local collider = model:FindFirstChild("Collider")
		check(
			"door " .. doors,
			collider ~= nil
				and collider.CanCollide
				and collider.CanQuery
				and model:GetAttribute("Open") == false
				and model:GetAttribute("OpenAngle") == 90
				and model:GetAttribute("Range") <= 30
				and model.ModelStreamingMode == Enum.ModelStreamingMode.Atomic
		)
		for _, name in { "Leaf1", "Leaf2" } do
			local leaf = model[name]
			-- Same formula as src/client/EldoriaDoors.client.luau: an open leaf stands beside the opening, behind the gate line.
			local turn = CFrame.Angles(0, math.rad(90 * leaf:GetAttribute("HingeSign")), 0)
			local open = leaf.CFrame * leaf.Hinge.CFrame * turn * leaf.Hinge.CFrame:Inverse()
			local moved = collider.CFrame:PointToObjectSpace(open.Position)
			check(
				"door " .. doors .. " " .. name .. " opens inwards",
				moved.Z < -2 and math.abs(moved.X) > 7,
				tostring(moved)
			)
		end
	end
end
check("three gates", doors == 3, doors)

-- yaw 180: layout, footprint and fills turn together about the centre.
local badYaw, badGround = dwarf.build({ yaw = 90 }), dwarf.ground({ yaw = 90 })
check(
	"a yaw of 90 is refused and the build stays",
	badYaw.ok == false
		and badGround.ok == false
		and string.find(badYaw.error, "yaw is 0 or 180", 1, true) ~= nil
		and world:FindFirstChild("ToyDwarfLandscape") ~= nil,
	badYaw.error
)
local straight = dwarf.ground()
check(
	"ground gives the footprint",
	straight.ok
		and math.abs(straight.minX - (4500 + data.bounds.p[1] - data.bounds.s[1] / 2)) < 1e-6
		and math.abs(straight.maxZ - (-6000 + data.bounds.p[3] + data.bounds.s[3] / 2)) < 1e-6,
	straight.error
)
rayBox = { 1e9, -1e9, 1e9, -1e9 }
local turned = dwarf.build({ yaw = 180 })
local swing = dwarf.ground({ yaw = 180 })
check(
	"the footprint turns about the centre",
	turned.ok
		and swing.ok
		and math.abs(turned.minX + straight.maxX - 9000) < 1e-6
		and math.abs(turned.maxX + straight.minX - 9000) < 1e-6
		and math.abs(turned.minZ + straight.maxZ + 12000) < 1e-6
		and math.abs(turned.maxZ + straight.minZ + 12000) < 1e-6
		and swing.minX == turned.minX,
	turned.error
)
check(
	"the turned rays stay in the area",
	rayBox[1] > 4200 and rayBox[2] < 4800 and rayBox[3] > -6300 and rayBox[4] < -5700,
	table.concat(rayBox, " ")
)
local spun, stray = world.ToyDwarfLandscape, nil
for _, part in spun:GetDescendants() do
	if part:IsA("BasePart") and part.Parent.Name == "Fills" then
		local at = part.CFrame.Position
		if
			at.X < turned.minX - 0.05
			or at.X > turned.maxX + 0.05
			or at.Z < turned.minZ - 0.05
			or at.Z > turned.maxZ + 0.05
		then
			stray = part.Name
		end
	end
end
check("the fills stay in the turned footprint", stray == nil, stray)
local mirrored = nil
for index, item in data.layout do
	local model = spun.Modules:GetChildren()[index]
	local want = CFrame.new(4500, turned.baseY - data.ground, -6000)
		* CFrame.Angles(0, math.rad(180), 0)
		* CFrame.new(Vector3.new(table.unpack(item.p)))
		* CFrame.Angles(0, math.rad(item.yaw), 0)
	if (model.WorldPivot.Position - want.Position).Magnitude > 0.01 then
		mirrored = item.id
	end
end
check("every placement is turned about the centre", mirrored == nil, mirrored)

heightAt = function()
	return nil
end
check(
	"a refused call keeps the old build",
	dwarf.build().ok == false and world:FindFirstChild("ToyDwarfLandscape") == spun
)
local removed = dwarf.remove()
check(
	"remove",
	removed.ok
		and removed.removed
		and world:FindFirstChild("ToyDwarfLandscape") == nil
		and storage:FindFirstChild("VR_ToyDwarfLib") ~= nil
)
check(
	"remove twice",
	dwarf.remove({ library = true }).removed == false and storage:FindFirstChild("VR_ToyDwarfLib") == nil
)
print(string.format("%d placements, %d instances", #data.layout, first.instances))
finish()
