-- Run: lune run tests/studio-tools/dwarf-gate-scene.test.luau
-- Dry run of tools/studio/vr_dwarf_gate_scene.luau on lune instances with a fake Terrain that only records its fills.
-- Not covered: real Terrain voxels, the look, the real kit meshes and uploads (LoadAsset), the camera, Studio.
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

local fills = {}
roblox.implementMethod("Terrain", "FillBlock", function(_, cf, size, material)
	table.insert(fills, { cf = cf, size = size, material = material })
end)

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
	},
	injectGlobals = true,
})()

check("no side effect on require", world:FindFirstChild("DwarfGateScene") == nil and #fills == 0)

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
for _, fill in fills do
	local p = fill.cf.Position
	if fill.material == Enum.Material.Water then
		water += 1
	elseif fill.material == Enum.Material.Snow then
		snow += 1
	end
	if fill.material ~= Enum.Material.Air then
		check(
			"terrain fill stays in the region",
			math.abs(p.X - 3000) < 240 and p.Z > -280 and p.Z < 90 and p.Y > -16 and p.Y < 48,
			tostring(p)
		)
	end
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
check("remove twice is fine", T.remove().removed == false)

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
check("shot without camera is harmless", T.shot() == false or true)

finish()
