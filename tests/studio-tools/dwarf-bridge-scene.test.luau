-- Run: lune run tests/studio-tools/dwarf-bridge-scene.test.luau
-- Dry run of tools/studio/vr_dwarf_bridge_scene.luau on lune instances with a fake Terrain that only records its fills.
-- Not covered: real Terrain voxels, the look, the real kit meshes and uploads (LoadAsset is a stub), real bounding boxes and
-- scaling, a missing camera, Studio.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("dwarf-bridge-scene")

local CFrame, Vector3, Instance, Enum, Color3 =
	roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum, roblox.Color3
local place = Instance.new("DataModel")
local storage, world, lighting =
	place:GetService("ServerStorage"), place:GetService("Workspace"), place:GetService("Lighting")
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)

-- Model placement is not in lune: the pivot is kept as an attribute; the bounding box is SIZE, standing on the pivot.
local SIZE = Vector3.new(10, 4, 6)
local scaleFails = nil
roblox.implementMethod("Model", "PivotTo", function(self, cf)
	self:SetAttribute("Pivot", cf)
end)
roblox.implementMethod("Model", "GetPivot", function(self)
	return self:GetAttribute("Pivot") or CFrame.new()
end)
roblox.implementMethod("Model", "ScaleTo", function(self, scale)
	if self.Name == scaleFails then
		error("cannot scale " .. self.Name)
	end
	self:SetAttribute("Scale", scale)
end)
roblox.implementMethod("Model", "GetBoundingBox", function(self)
	local size = SIZE * (self:GetAttribute("Scale") or 1)
	return (self:GetAttribute("Pivot") or CFrame.new()) * CFrame.new(0, size.Y / 2, 0), size
end)
roblox.implementMethod("Model", "GetExtentsSize", function(self)
	return Vector3.new(56, 40, 56) * (self:GetAttribute("Scale") or 1)
end)

-- Uploads: the four snow ridges and the three pines.
local UPLOADS = {
	[72058334050157] = "ENV706",
	[87289802036224] = "ENV707",
	[91997393184823] = "ENV708",
	[139353437960604] = "ENV709",
	[116196814404331] = "PineA",
	[93009795501826] = "PineB",
	[110407609743758] = "PineC",
}
local online, loads = false, {}
roblox.implementMethod("InsertService", "LoadAsset", function(_, id)
	local name = UPLOADS[id] or tostring(id)
	loads[name] = (loads[name] or 0) + 1
	if not online or UPLOADS[id] == nil then
		error("asset " .. id .. " is not available", 0)
	end
	local model, part = Instance.new("Model"), Instance.new("MeshPart")
	model.Name = name
	part.CanCollide = true
	part.Color = Color3.new(0.6, 0.6, 0.6)
	part.Parent = model
	return model
end)

-- Fake Terrain: one material per 4 stud cell, FillBlock exact on the cells it touches, ReadVoxels like the engine.
local fills, cells, blocks, failAfter, markerAtFirstFill = {}, {}, 0, nil, nil
local function key(x: number, y: number, z: number)
	return x .. "," .. y .. "," .. z
end
roblox.implementMethod("Terrain", "FillBlock", function(_, cf, size, material)
	blocks += 1
	if #fills == 0 then
		markerAtFirstFill = storage:FindFirstChild("DwarfBridgeTerrainMarker") ~= nil
	end
	if failAfter and blocks > failAfter then
		failAfter = nil -- the cleanup must work
		error("terrain exploded")
	end
	table.insert(fills, { cf = cf, size = size, material = material })
	local lo, hi = cf.Position - size / 2, cf.Position + size / 2
	for x = math.floor((lo.X + 1e-4) / 4), math.ceil((hi.X - 1e-4) / 4) - 1 do
		for y = math.floor((lo.Y + 1e-4) / 4), math.ceil((hi.Y - 1e-4) / 4) - 1 do
			for z = math.floor((lo.Z + 1e-4) / 4), math.ceil((hi.Z - 1e-4) / 4) - 1 do
				cells[key(x, y, z)] = if material == Enum.Material.Air then nil else material
			end
		end
	end
end)
roblox.implementMethod("Terrain", "ReadVoxels", function(_, region)
	local lo, hi = region.min, region.max
	assert(lo.X % 4 == 0 and lo.Y % 4 == 0 and lo.Z % 4 == 0, "region is not aligned to the 4 stud grid")
	assert(hi.X % 4 == 0 and hi.Y % 4 == 0 and hi.Z % 4 == 0, "region is not aligned to the 4 stud grid")
	local out = { Size = Vector3.new((hi.X - lo.X) // 4, (hi.Y - lo.Y) // 4, (hi.Z - lo.Z) // 4) }
	for ix = 1, (hi.X - lo.X) // 4 do
		out[ix] = {}
		for iy = 1, (hi.Y - lo.Y) // 4 do
			out[ix][iy] = {}
			for iz = 1, (hi.Z - lo.Z) // 4 do
				out[ix][iy][iz] = cells[key(lo.X // 4 + ix - 1, lo.Y // 4 + iy - 1, lo.Z // 4 + iz - 1)]
					or Enum.Material.Air
			end
		end
	end
	return out
end)
local function cellCount(): number
	local n = 0
	for _ in cells do
		n += 1
	end
	return n
end
local function put(x: number, y: number, z: number)
	cells[key(x // 4, y // 4, z // 4)] = Enum.Material.Rock
end
local function marker(): any
	return storage:FindFirstChild("DwarfBridgeTerrainMarker")
end

local T = luau.load(fs.readFile("tools/studio/vr_dwarf_bridge_scene.luau"), {
	debugName = "vr_dwarf_bridge_scene",
	environment = {
		game = place,
		workspace = world,
		Instance = Instance,
		CFrame = CFrame,
		Vector3 = Vector3,
		Enum = Enum,
		Color3 = Color3,
		Vector2 = roblox.Vector2,
		NumberRange = roblox.NumberRange,
		NumberSequence = roblox.NumberSequence,
		NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
		ColorSequence = roblox.ColorSequence,
		Region3 = {
			new = function(a, b)
				return { min = a, max = b }
			end,
		},
	},
	injectGlobals = true,
})()

-- The box this test expects, on the 4 stud grid.
local X0, X1, Y0, Y1, Z0, Z1 = 4800, 5200, -24, 48, -272, 64
local BOX = Vector3.new(X1 - X0, Y1 - Y0, Z1 - Z0)
local function fillsOutside(): string?
	for _, fill in fills do
		local lo, hi = fill.cf.Position - fill.size / 2, fill.cf.Position + fill.size / 2
		if
			lo.X < X0 - 1e-6
			or hi.X > X1 + 1e-6
			or lo.Y < Y0 - 1e-6
			or hi.Y > Y1 + 1e-6
			or lo.Z < Z0 - 1e-6
			or hi.Z > Z1 + 1e-6
		then
			return `{fill.material} {lo} .. {hi}`
		end
	end
	return nil
end
local function scenes(): number
	local n = 0
	for _, child in world:GetChildren() do
		n += if child.Name == "DwarfBridgeScene" then 1 else 0
	end
	return n
end
local function count(name: string): number
	local n = 0
	for _, child in world.DwarfBridgeScene:GetChildren() do
		n += if child.Name == name then 1 else 0
	end
	return n
end

check("no side effect on load", scenes() == 0 and #fills == 0 and #storage:GetChildren() == 0)

-- A foreign terrain cell anywhere in the box: build refuses without any fill.
for name, spot in
	{
		middle = { 5000, 0, 0 },
		cornerLow = { X0, Y0, Z0 },
		cornerHigh = { X1 - 4, Y1 - 4, Z1 - 4 },
	}
do
	cells, fills = {}, {}
	put(spot[1], spot[2], spot[3])
	local refused = T.build()
	check(
		"build refuses on foreign terrain (" .. name .. "), zero fills",
		refused.ok == false and #fills == 0 and scenes() == 0 and marker() == nil,
		refused.error
	)
	local nothing = T.remove()
	check(
		"remove without marker and scene does nothing (" .. name .. ")",
		nothing.ok and nothing.removed == false and #fills == 0 and cellCount() == 1
	)
end

-- nothing available: Parts stand in or pieces are left out, everything is reported
cells, fills = {}, {}
put(X0 - 4, 0, 0) -- just outside the box: not in the way and left alone
local report = T.build()
check("build without any source is ok", report.ok, report.error)
check(
	"marker in ServerStorage, set before the first fill, carries the region",
	markerAtFirstFill == true and marker():GetAttribute("Region") == "4800,-24,-272,5200,48,64"
)
check(
	"region: on the 4 stud grid, floor at or below -20, clear of the gate scene at x 2760..3240",
	X0 % 4 == 0
		and X1 % 4 == 0
		and Y0 % 4 == 0
		and Y1 % 4 == 0
		and Z0 % 4 == 0
		and Z1 % 4 == 0
		and Y0 <= -20
		and X0 > 3240
)
check(
	"every fill stays in the region with its full extent",
	#fills > 0 and fillsOutside() == nil,
	fillsOutside()
)
local perMaterial = {}
for _, fill in fills do
	perMaterial[fill.material.Name] = (perMaterial[fill.material.Name] or 0) + 1
end
check(
	"terrain: snow ground, river, two water bodies of the big fall",
	#fills == 4 and perMaterial.Snow == 1 and perMaterial.Water == 3
)
check(
	"missing kit modules are left out and recorded",
	report.fallbacks["env-toydwarf-viaduct-span"] == 10
		and report.fallbacks["env-toydwarf-viaduct-pier"] == 10
		and report.fallbacks["env-toydwarf-tile-paving"] == 80
		and report.fallbacks["env-toydwarf-parapet-straight"] == 18
		and report.fallbacks["env-toydwarf-lamp-post"] == 14
		and report.fallbacks["env-toydwarf-brazier"] == 1
		and report.fallbacks["env-toypeak-gate-slot-a"] == 2
		and report.fallbacks["env-toypeak-castle-tower-a"] == 3
		and report.fallbacks["env-toypeak-turret-a"] == 1
)
check(
	"missing uploads: Parts instead, one try per id, error recorded by name",
	report.fallbacks.ridge == 18
		and count("Ridge") == 18
		and report.fallbacks.pine == 34
		and count("PineTrunk") == 34
		and count("Rock") == 26
		and loads.ENV706 == 1
		and loads.PineA == 1
		and string.find(report.errors.ENV706, "not available", 1, true) ~= nil
		and storage:FindFirstChild("RidgeLib") == nil
)
check(
	"no lamp light and no shrine fire without lamp and brazier",
	count("LampLight") == 0 and count("FireFx") == 1
)

-- everything available
local rocks = Instance.new("Folder")
rocks.Name = "VR_ToyDwarfLib"
local kit = Instance.new("Folder")
kit.Name = "ZwergenBaukasten"
local group = Instance.new("Folder")
group.Parent = kit
local function module(name: string, parent: any)
	local model = Instance.new("Model")
	model.Name = name
	Instance.new("MeshPart").Parent = model
	model.Parent = parent
end
module("env-toydwarf-rock-snow-large", rocks)
module("env-toydwarf-rock-snow-small", rocks)
for name in report.fallbacks do
	if string.find(name, "^env%-") and not string.find(name, "rock-snow", 1, true) then
		module(name, group)
	end
end
rocks.Parent = storage
kit.Parent = storage
online, loads, fills = true, {}, {}
local full = T.build()
check(
	"build with all sources: no fallback, no error, replaces the first build",
	full.ok and next(full.errors) == nil and next(full.fallbacks) == nil and scenes() == 1,
	full.error or next(full.errors) or next(full.fallbacks)
)
check(
	"rebuild clears the box first; its fills stay in the region",
	#fills == 5 and fillsOutside() == nil,
	fillsOutside()
)
check(
	"first fill of a rebuild is the clearing box",
	fills[1].material == Enum.Material.Air and fills[1].size == BOX
)
check(
	"kit modules are cloned",
	count("env-toydwarf-viaduct-span") == 10
		and count("env-toydwarf-tile-paving") == 80
		and count("env-toydwarf-lamp-post") == 14
		and count("LampLight") == 10
		and count("Ridge") == 0
		and count("PineTrunk") == 0
		and count("Rock") == 0
)
local cache = storage:FindFirstChild("RidgeLib")
check(
	"ridges: one load per id, cached; placed white, anchored, without collision; the cached source is untouched",
	cache ~= nil
		and #cache:GetChildren() == 4
		and loads.ENV706 == 1
		and loads.ENV709 == 1
		and count("ENV706") + count("ENV707") + count("ENV708") + count("ENV709") == 18
		and world.DwarfBridgeScene.ENV709.MeshPart.Color == Color3.new(1, 1, 1)
		and world.DwarfBridgeScene.ENV709.MeshPart.Anchored
		and not world.DwarfBridgeScene.ENV709.MeshPart.CanCollide
		and cache.ENV709.MeshPart.CanCollide
)
local slots = {}
for _, child in world.DwarfBridgeScene:GetChildren() do
	if child.Name == "env-toypeak-gate-slot-a" then
		table.insert(slots, child:GetAttribute("Pivot").Position)
	end
end
check(
	"gate slots: shrine on its floor, far gate on the deck",
	#slots == 2
		and (slots[1] - Vector3.new(4959, 28.8, -34)).Magnitude < 1e-3
		and (slots[2] - Vector3.new(5000, 22, -116)).Magnitude < 1e-3
)

-- shrine opening: landing, six steps, seven equal rises, nothing buried in the floor
local sceneModel = world.DwarfBridgeScene
local landing, floor, steps = nil, nil, {}
for _, d in sceneModel:GetChildren() do
	if d.Name == "ShrineLanding" then
		landing = d
	elseif d.Name == "ShrineFloor" then
		floor = d
	elseif d.Name == "ShrineStep" then
		table.insert(steps, d)
	end
end
table.sort(steps, function(a, b)
	return a.CFrame.Position.X > b.CFrame.Position.X
end)
local function topOf(part: any): number
	return part.CFrame.Position.Y + part.Size.Y / 2
end
local function minX(part: any): number
	return part.CFrame.Position.X - part.Size.X / 2
end
local function maxX(part: any): number
	return part.CFrame.Position.X + part.Size.X / 2
end
local rises, previous = {}, landing and topOf(landing)
if landing and floor and #steps == 6 then
	for _, step in steps do
		table.insert(rises, topOf(step) - previous)
		previous = topOf(step)
	end
	table.insert(rises, topOf(floor) - previous)
end
local risesOk = #rises == 7
for _, r in rises do
	risesOk = risesOk and math.abs(r - 6.7 / 7) < 0.001
end
check(
	"shrine landing: x -16..-19.5, z -49..-15, top at the deck base top",
	landing ~= nil
		and math.abs(minX(landing) - 4980.5) < 1e-6
		and math.abs(maxX(landing) - 4984) < 1e-6
		and math.abs(landing.CFrame.Position.Z + 32) < 1e-6
		and math.abs(landing.Size.Z - 34) < 1e-6
		and math.abs(topOf(landing) - 22.1) < 1e-4
)
check(
	"shrine: six steps, seven rises of about 0.96 from landing top 22.1 to floor top 28.8",
	risesOk,
	table.concat(rises, ",")
)
-- the floor starts at scene x -25 (world 4975): the steps stay between it and the landing edge (4980.5), none inside it
local between = #steps == 6
for _, step in steps do
	between = between and minX(step) >= 4975 - 1e-6 and maxX(step) <= 4980.5 + 1e-6
end
check(
	"shrine steps lie between landing and floor, none inside ShrineFloor",
	between and floor ~= nil and minX(floor) >= 4975 - 1e-6 - 22
)
local merlons = {}
for _, d in sceneModel:GetChildren() do
	if d.Name == "Merlon" and math.abs(d.CFrame.Position.X - 4983.4) < 1e-2 then
		merlons[math.floor(d.CFrame.Position.Z + 0.5)] = true
	end
end
check(
	"left merlon at z -32 is gone, the one at z -48 (deck lamp) stays",
	merlons[-32] == nil and merlons[-48] == true
)

-- moving water, fire and smoke only: emitters on invisible carriers, no Part that plays water, foam or flame
local emitters, still, loose, stray = {}, nil, nil, nil
for _, d in world.DwarfBridgeScene:GetDescendants() do
	if d:IsA("ParticleEmitter") then
		emitters[d.Parent.Name] = (emitters[d.Parent.Name] or 0) + 1
		if not (d.Rate > 0 and d.Parent.Transparency == 1 and not d.Parent.CanCollide) then
			still = d.Parent.Name
		end
	elseif d:IsA("BasePart") then
		loose = if d.Anchored then loose else d.Name
		local lower = string.lower(d.Name)
		for _, word in { "water", "foam", "river", "flame", "smoke", "splash", "fire", "fallfx" } do
			if string.find(lower, word, 1, true) and d.Transparency ~= 1 then
				still = d.Name
			end
		end
		if d.Material == Enum.Material.Neon then
			still = d.Name
		end
		if d.ClassName == "Part" and math.abs(d.CFrame.Position.X - 5000) > 300 then
			stray = d.Name
		end
	end
end
check(
	"two falls, the big fall in three layers, two fires with smoke; no water or fire plates",
	emitters.FallFx == 2
		and emitters.SplashFx == 2
		and emitters.BigFallFx == 3
		and emitters.FireFx == 4
		and still == nil,
	still
)
check("everything anchored and around X=5000", loose == nil and stray == nil, loose or stray)

-- a module that breaks while it is placed is recorded, cleaned up and does not stop the build
scaleFails = "env-toydwarf-lamp-post"
local broken = T.build()
check(
	"broken kit module: recorded, no half clone, no light without a lamp",
	broken.ok
		and broken.fallbacks["env-toydwarf-lamp-post"] == 14
		and broken.errors["env-toydwarf-lamp-post"] ~= nil
		and count("env-toydwarf-lamp-post") == 0
		and count("LampLight") == 0
)
scaleFails = "ENV708"
broken = T.build()
check(
	"broken ridge: Part instead, error by name, no new load",
	broken.ok
		and count("ENV708") == 0
		and count("Ridge") == broken.fallbacks.ridge
		and broken.errors["ridge ENV708"] ~= nil
		and loads.ENV708 == 1
)
scaleFails = nil

-- remove
fills = {}
local removed = T.remove()
check(
	"remove deletes the model and marker and clears exactly the box",
	removed.ok
		and removed.removed
		and scenes() == 0
		and marker() == nil
		and #fills == 1
		and fills[1].material == Enum.Material.Air
		and fills[1].size == BOX
		and fills[1].cf.Position == Vector3.new((X0 + X1) / 2, (Y0 + Y1) / 2, (Z0 + Z1) / 2)
		and cellCount() == 1 -- the cell outside the box is still there
)
check(
	"remove keeps RidgeLib and both libraries",
	storage:FindFirstChild("RidgeLib") == cache and rocks.Parent == storage and kit.Parent == storage
)
fills = {}
check("remove twice is fine, no fill", T.remove().removed == false and #fills == 0)

-- a failed build cleans up after itself, with the marker already there at the first fill
cells, fills, blocks, markerAtFirstFill = {}, {}, 0, nil
failAfter = 2
local failed = T.build()
check(
	"failed build: reported, terrain, model and marker cleaned up",
	failed.ok == false
		and cellCount() == 0
		and scenes() == 0
		and marker() == nil
		and markerAtFirstFill == true
		and fills[#fills].material == Enum.Material.Air,
	failed.error
)

-- scene without marker: build and remove refuse, no fill, nothing deleted; the gate scene's marker is no proof
local gateMarker = Instance.new("Folder")
gateMarker.Name = "DwarfGateTerrainMarker"
gateMarker.Parent = storage
local foreign = Instance.new("Model")
foreign.Name = "DwarfBridgeScene"
Instance.new("Part").Parent = foreign
foreign.Parent = world
for _, occupied in { true, false } do
	cells, fills = {}, {}
	if occupied then
		put(5000, 0, 0)
	end
	for name, call in { build = T.build, remove = T.remove } do
		local refused = call()
		check(
			`{name} refuses a scene without marker (terrain: {occupied}): error, zero fills, nothing deleted`,
			refused.ok == false
				and string.find(refused.error, "DwarfBridgeTerrainMarker", 1, true) ~= nil
				and #fills == 0
				and cellCount() == (if occupied then 1 else 0)
				and scenes() == 1
				and foreign.Parent == world
				and #foreign:GetChildren() == 1
				and marker() == nil,
			refused.error
		)
	end
end
foreign:Destroy()

-- marker without scene (the cleanup failed before): remove and build still clear the terrain
local function markerOnly()
	cells, fills = {}, {}
	put(5000, 0, 0)
	local left = Instance.new("Folder")
	left.Name = "DwarfBridgeTerrainMarker"
	left.Parent = storage
end
markerOnly()
local retried = T.remove()
check(
	"marker without scene: remove clears the terrain and the marker",
	retried.ok and retried.cleared and #fills == 1 and cellCount() == 0 and marker() == nil
)
markerOnly()
check(
	"marker without scene: build clears first, then builds",
	T.build().ok and fills[1].material == Enum.Material.Air and scenes() == 1 and marker() ~= nil
)
check("own scene: remove works", T.remove().removed and cellCount() == 0 and scenes() == 0)
check("the gate scene's marker is untouched", gateMarker.Parent == storage)

-- camera: shot() saves it once under its own name, restoreCamera() puts it back; lighting is never touched
local cam = world.CurrentCamera
cam.CameraType = Enum.CameraType.Custom
cam.FieldOfView = 65
cam.CFrame = CFrame.new(1, 2, 3)
check("nothing to restore before a shot", T.restoreCamera() == false and cam.FieldOfView == 65)
check(
	"shot sets the hero camera",
	T.shot() == true
		and cam.CameraType == Enum.CameraType.Scriptable
		and cam.FieldOfView == 70
		and cam.CFrame.Position == Vector3.new(5005, 37, 40)
		and storage:FindFirstChild("DwarfBridgeCameraBackup") ~= nil
		and storage:FindFirstChild("DwarfGateCameraBackup") == nil
)
T.shot()
check(
	"restoreCamera brings back the first camera, also after a second shot",
	T.restoreCamera() == true
		and cam.CameraType == Enum.CameraType.Custom
		and cam.FieldOfView == 65
		and cam.CFrame.Position == Vector3.new(1, 2, 3)
		and storage:FindFirstChild("DwarfBridgeCameraBackup") == nil
)
check("lighting is untouched", #lighting:GetChildren() == 0)

finish()
