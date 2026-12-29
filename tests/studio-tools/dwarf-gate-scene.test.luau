-- Run: lune run tests/studio-tools/dwarf-gate-scene.test.luau
-- Dry run of tools/studio/vr_dwarf_gate_scene.luau on lune instances with a fake Terrain that only records its fills.
-- Not covered: real Terrain voxels, the look, the real kit meshes and uploads (LoadAsset), a missing camera, Studio.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("dwarf-gate-scene")

local CFrame, Vector3, Instance, Enum, Color3 =
	roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum, roblox.Color3
local place = Instance.new("DataModel")
local storage, world, lighting =
	place:GetService("ServerStorage"), place:GetService("Workspace"), place:GetService("Lighting")
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)

-- Model placement is not in lune: the test only records that it was asked for.
roblox.implementMethod("Model", "PivotTo", function() end)
roblox.implementMethod("Model", "ScaleTo", function() end)

-- Fake Terrain: one material per 4 stud cell, FillBlock exact on the cells it touches, ReadVoxels like the engine.
local fills, cells, blocks, failAfter, markerAtFirstFill = {}, {}, 0, nil, nil
local function key(x: number, y: number, z: number)
	return x .. "," .. y .. "," .. z
end
roblox.implementMethod("Terrain", "FillBlock", function(_, cf, size, material)
	blocks += 1
	if #fills == 0 then
		markerAtFirstFill = storage:FindFirstChild("DwarfGateTerrainMarker") ~= nil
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
	return storage:FindFirstChild("DwarfGateTerrainMarker")
end

local T = luau.load(fs.readFile("tools/studio/vr_dwarf_gate_scene.luau"), {
	debugName = "vr_dwarf_gate_scene",
	environment = {
		game = place,
		workspace = world,
		Instance = Instance,
		CFrame = CFrame,
		Vector3 = Vector3,
		Enum = Enum,
		Color3 = Color3,
		Region3 = {
			new = function(a, b)
				return { min = a, max = b }
			end,
		},
	},
	injectGlobals = true,
})()

check("no side effect on require", world:FindFirstChild("DwarfGateScene") == nil and #fills == 0)

-- A foreign terrain cell inside the box (also at the corners and at the new z edge): build refuses without any fill.
for name, spot in
	{
		middle = { 3000, 0, 0 },
		cornerLow = { 2760, -16, -280 },
		cornerHigh = { 3236, 44, 88 },
		river = { 2976, 0, 88 },
	}
do
	cells = {}
	put(spot[1], spot[2], spot[3])
	fills = {}
	local refused = T.build()
	check(
		"build refuses on foreign terrain (" .. name .. "), zero fills",
		refused.ok == false
			and #fills == 0
			and world:FindFirstChild("DwarfGateScene") == nil
			and marker() == nil,
		refused.error
	)
	local nothing = T.remove()
	check(
		"remove without marker and scene does nothing (" .. name .. ")",
		nothing.removed == false and #fills == 0 and cellCount() == 1
	)
end
cells = {}
put(3000, 0, 96) -- just outside the box (z1 = 92): not in the way
put(2756, 0, 0)
fills = {}
check("remove outside the box proof: still zero fills", T.remove().cleared == false and #fills == 0)
cells = {}

-- A tiny kit library: the hall gate with door leaves and a collider that must be stripped.
local library = Instance.new("Folder")
library.Name = "VR_ToyDwarfLib"
local gate = Instance.new("Model")
gate.Name = "env-toydwarf-cliff-hall-gate"
for _, name in { "gate_body", "door_l", "door_r", "COL door" } do
	local part = Instance.new("Part")
	part.Name = name
	part.Parent = gate
end
gate.Parent = library
library.Parent = storage

local function modelCount(): number
	local n = 0
	for _, child in world:GetChildren() do
		n += if child.Name == "DwarfGateScene" then 1 else 0
	end
	return n
end

local report = T.build()
check("build ok", report.ok, report.error)
check(
	"marker in ServerStorage, set before the first fill, not on the model",
	markerAtFirstFill == true and marker() ~= nil
)
check(
	"marker is not on the scene model",
	world.DwarfGateScene:FindFirstChild("DwarfGateTerrainMarker") == nil
)
check("one model, many parts", modelCount() == 1 and report.parts > 600, report.parts)
check("uses the library gate", report.fallbacks["env-toydwarf-cliff-hall-gate"] == nil)
check(
	"falls back for missing kit pieces and reports it",
	report.fallbacks["env-toydwarf-cliff-wall-a"] ~= nil
)
check(
	"statue and pine fall back to Parts",
	report.fallbacks["wave3:statue"] == 2 and report.fallbacks.pine ~= nil
)

local root = world.DwarfGateScene
local bad, doors, anchoredAll = nil, 0, true
for _, d in root:GetDescendants() do
	if d:IsA("BasePart") then
		anchoredAll = anchoredAll and d.Anchored
		if string.find(string.lower(d.Name), "door", 1, true) then
			doors += 1
		end
		if d.CFrame.Position.X < 2000 and d.Name ~= "gate_body" then
			bad = d.Name
		end
	end
end
check("everything anchored and at X=3000", anchoredAll and bad == nil, bad)
check("door leaves and collider stripped from the gate", doors == 0)
local gateModel = root:FindFirstChild("env-toydwarf-cliff-hall-gate")
check("gate kept its body", gateModel ~= nil and gateModel:FindFirstChild("gate_body") ~= nil)

local water, snow = 0, 0
local X0, X1, Y0, Y1, Z0, Z1 = 2760, 3240, -16, 48, -280, 92
for _, fill in fills do
	if fill.material == Enum.Material.Water then
		water += 1
	elseif fill.material == Enum.Material.Snow then
		snow += 1
	end
	-- every fill, Air included, with its whole extent, stays in the box
	local lo, hi = fill.cf.Position - fill.size / 2, fill.cf.Position + fill.size / 2
	check(
		"terrain fill extent stays in the region",
		lo.X >= X0 - 1e-6
			and hi.X <= X1 + 1e-6
			and lo.Y >= Y0 - 1e-6
			and hi.Y <= Y1 + 1e-6
			and lo.Z >= Z0 - 1e-6
			and hi.Z <= Z1 + 1e-6,
		tostring(fill.cf.Position) .. tostring(fill.size)
	)
end
check("river water in four steps and a snow ground", water == 4 and snow == 5, water .. "/" .. snow)

-- idempotent
local firstParts = report.parts
local again = T.build()
check(
	"second build replaces the first",
	again.ok and modelCount() == 1 and again.parts == firstParts,
	again.parts
)

-- remove
fills = {}
local removed = T.remove()
local last = fills[#fills]
check(
	"remove deletes the model and clears the region",
	removed.removed and modelCount() == 0 and last.material == Enum.Material.Air and last.size.X == 480
)
check(
	"the clearing fill covers the whole box on the grid; terrain and marker are gone",
	last.size == Vector3.new(480, 64, 372)
		and last.cf.Position == Vector3.new(3000, 16, -94)
		and cellCount() == 0
		and marker() == nil
)
fills = {}
check("remove twice is fine, no fill", T.remove().removed == false and #fills == 0)

-- a failed build cleans up after itself, with the marker already there at the first fill
cells, fills, blocks, markerAtFirstFill = {}, {}, 0, nil
failAfter = 3
local failed = T.build()
check(
	"failed build: reported, terrain, model and marker cleaned up",
	failed.ok == false
		and cellCount() == 0
		and modelCount() == 0
		and marker() == nil
		and markerAtFirstFill == true,
	failed.error
)
check("failed build: the clearing fill ran", fills[#fills].material == Enum.Material.Air)

-- legacy scene (model only, no marker): counts as own, builds over foreign-looking terrain and removes it
cells, fills = {}, {}
put(3000, 0, 0)
local legacy = Instance.new("Model")
legacy.Name = "DwarfGateScene"
legacy.Parent = world
check("legacy scene: build is allowed", T.build().ok == true and #fills > 0 and marker() ~= nil)
legacy = nil
cells, fills = {}, {}
put(3000, 0, 0)
marker():Destroy()
check("legacy scene, no marker: remove clears the terrain", T.remove().removed == true and cellCount() == 0)
check("legacy scene gone", modelCount() == 0 and marker() == nil)

-- mood
local oldSky = Instance.new("Sky")
oldSky.Name = "OldSky"
oldSky.Parent = lighting
local oldBloom = Instance.new("BloomEffect")
oldBloom.Name = "OldBloom"
oldBloom.Parent = lighting
lighting.ClockTime = 9
lighting.Brightness = 3
check("mood", T.mood() == "mood set" and lighting.ClockTime ~= 9 and lighting:FindFirstChild("OldSky") == nil)
check("mood twice keeps one backup", T.mood() == "mood set" and #storage:GetChildren() == 2)
check(
	"unmood restores lighting and effects",
	T.unmood() == "mood undone" and lighting.ClockTime == 9 and lighting.Brightness == 3
)
local count = #lighting:GetChildren()
check(
	"unmood restores the old Sky and Bloom, removes ours",
	lighting:FindFirstChild("OldSky") == oldSky
		and lighting:FindFirstChild("OldBloom") == oldBloom
		and count == 2,
	count
)
check("unmood twice", T.unmood() == "no mood to undo")

-- camera: shot() saves it once, unmood() restores it even without a mood backup
-- (lune always supplies a default camera, so "no camera" cannot be faked here)
local cam = world.CurrentCamera
cam.CameraType = Enum.CameraType.Custom
cam.FieldOfView = 70
cam.CFrame = CFrame.new(1, 2, 3)
check(
	"shot works",
	T.shot() == true and cam.CameraType == Enum.CameraType.Scriptable and cam.FieldOfView == 68
)
local savedCount = #storage:GetChildren()
cam.FieldOfView = 55
check(
	"second shot does not overwrite the saved camera",
	T.shot() == true and #storage:GetChildren() == savedCount
)
check(
	"unmood restores the camera without a mood backup",
	T.unmood() == "camera restored"
		and cam.CameraType == Enum.CameraType.Custom
		and cam.FieldOfView == 70
		and cam.CFrame.Position == Vector3.new(1, 2, 3)
		and storage:FindFirstChild("DwarfGateCameraBackup") == nil
)
check("unmood after camera restore", T.unmood() == "no mood to undo")

finish()
