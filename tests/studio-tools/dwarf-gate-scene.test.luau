-- Run: lune run tests/studio-tools/dwarf-gate-scene.test.luau
-- Dry run of tools/studio/vr_dwarf_gate_scene.luau on lune instances with a fake Terrain that only records its fills.
-- Not covered: real Terrain voxels, the look, the real kit meshes and uploads (LoadAsset is a stub), scale and orientation of
-- the loaded modules, a missing camera, Studio.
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
local pivots, scaleFails = {}, nil
roblox.implementMethod("Model", "PivotTo", function(self, cf)
	table.insert(pivots, { name = self.Name, cf = cf })
end)
roblox.implementMethod("Model", "ScaleTo", function(self)
	if self.Name == scaleFails then
		error("cannot scale " .. self.Name)
	end
end)
roblox.implementMethod("Model", "GetExtentsSize", function()
	return Vector3.new(56, 40, 56)
end)

-- Uploads: only the four snow ridges and the six gate rock modules (visual and collision) can load, everything else (the pines) fails like a missing permission.
local RIDGES = {
	[72058334050157] = "ENV706",
	[87289802036224] = "ENV707",
	[91997393184823] = "ENV708",
	[139353437960604] = "ENV709",
	[101208276334443] = "ENV710",
	[93737300522578] = "ENV711",
	[82937033451029] = "ENV712",
	[133986453894361] = "ENV713",
	[75672342232156] = "ENV714",
	[136743908321484] = "ENV715",
	[94337464046665] = "ENV710Collision",
	[139715761856790] = "ENV711Collision",
	[108667552959176] = "ENV712Collision",
	[114153190516811] = "ENV713Collision",
	[100246175744615] = "ENV714Collision",
	[80464705052982] = "ENV715Collision",
}
local ridgesOnline, ridgeLoads = false, {}
local offline, hollow = {}, {} -- by name: does not load / loads as a model without a part
roblox.implementMethod("InsertService", "LoadAsset", function(_, id)
	local name = RIDGES[id]
	if name then
		ridgeLoads[name] = (ridgeLoads[name] or 0) + 1
	end
	if name == nil or not ridgesOnline or offline[name] then
		error("asset " .. id .. " is not available", 0)
	end
	local model, part = Instance.new("Model"), Instance.new("MeshPart")
	if hollow[name] then
		return model
	end
	part.Name = "Rock.001"
	part.CanCollide = true
	part.Color = Color3.new(0.6, 0.6, 0.6)
	part.CFrame = CFrame.new(1, 2, 3)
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
	report.fallbacks["env-toydwarf-brazier"] ~= nil and report.fallbacks["env-toydwarf-cliff-wall-a"] == nil
)
local rockBoxes, solidBoxes, solidBad = {}, 0, nil
for _, d in world.DwarfGateScene:GetChildren() do
	if string.find(d.Name, "^ENV71%dBox$") then
		table.insert(rockBoxes, d)
	elseif string.find(d.Name, "^ENV71%dCollisionBox$") then
		solidBoxes += 1
		local shown
		for _, other in world.DwarfGateScene:GetChildren() do
			if other.Name == string.gsub(d.Name, "Collision", "") and other.CFrame == d.CFrame then
				shown = other
			end
		end
		if not (shown and shown.Size == d.Size and d.CanCollide and d.Transparency == 1 and d.Anchored) then
			solidBad = d.Name
		end
	end
end
check(
	"gate rock that does not load: one visible box of the listed size per placement, fallback and error recorded",
	#rockBoxes == 7
		and report.fallbacks["gate-rock:ENV714"] == 2
		and report.fallbacks["gate-rock:ENV710"] == 1
		and string.find(report.errors.ENV710, "not available", 1, true) ~= nil
		and world.DwarfGateScene.ENV710Box.Size == Vector3.new(20, 60, 28)
		and world.DwarfGateScene.ENV710Box.CFrame.Position == Vector3.new(2966.5, 30, -76)
		and world.DwarfGateScene.ENV715Box.CFrame.Position == Vector3.new(3006, 16 + 17.5, -90)
		and world.DwarfGateScene.ENV713Box.Size == Vector3.new(24, 12, 20)
		and world.DwarfGateScene.ENV713Box.CFrame.Position == Vector3.new(3015, 79 + 6, -79)
		and world.DwarfGateScene.ENV712Box.Size == Vector3.new(63, 30, 28)
		and world.DwarfGateScene.ENV715Box.Size == Vector3.new(30, 35, 32)
		and world.DwarfGateScene.ENV712Box.Transparency == 0
		and not world.DwarfGateScene.ENV712Box.CanCollide
)
check(
	"collision that does not load: an invisible solid box of the same size and place, own fallback and error name",
	solidBoxes == 7
		and solidBad == nil
		and report.fallbacks["gate-rock:ENV714Collision"] == 2
		and string.find(report.errors.ENV710Collision, "not available", 1, true) ~= nil
		and ridgeLoads.ENV710Collision == 1
		and ridgeLoads.ENV714Collision == 1,
	solidBad
)
check(
	"statue and pine fall back to Parts",
	report.fallbacks["wave3:statue"] == 2 and report.fallbacks.pine ~= nil
)

check(
	"no kit library: parapets, lamps, brazier and castle are left out and recorded",
	report.fallbacks["env-toydwarf-parapet-straight"] == 10
		and report.fallbacks["env-toydwarf-lamp-post"] == 8
		and report.fallbacks["env-toypeak-castle-wall-a"] == 8
		and report.fallbacks["env-toypeak-castle-tower-a"] == 3
		and report.fallbacks["env-toydwarf-brazier"] == 1
		and report.fallbacks["env-toypeak-gate-slot-a"] == 1
)
check(
	"ridges that do not load: Parts instead, one try per id and build, error recorded by name",
	report.fallbacks.ridge == 21
		and ridgeLoads.ENV706 == 1
		and ridgeLoads.ENV709 == 1
		and string.find(report.errors.ENV706, "not available", 1, true) ~= nil
		and storage:FindFirstChild("RidgeLib") == nil,
	`{report.fallbacks.ridge} {ridgeLoads.ENV706} {ridgeLoads.ENV709} {report.errors.ENV706}`
)

local root = world.DwarfGateScene
local function at(name: string): any
	return root:FindFirstChild(name).CFrame.Position
end
check(
	"sack and pickaxe stay together",
	at("SackTop").X == at("Sack").X and math.abs(at("PickHead").X - at("PickHandle").X) < 1
)
local emitters, still = {}, nil
for _, d in root:GetDescendants() do
	if d:IsA("ParticleEmitter") then
		emitters[d.Parent.Name] = (emitters[d.Parent.Name] or 0) + 1
		if not (d.Rate > 0 and d.Parent.Transparency == 1 and not d.Parent.CanCollide) then
			still = d.Parent.Name
		end
	elseif d:IsA("BasePart") then
		for _, word in { "Fall%d", "Foam", "Bank[LR]", "RiverStone" } do
			still = if string.find(d.Name, word) then d.Name else still
		end
	end
end
check(
	"three falls and two gate fires are particles, no water or bank plates are left",
	emitters.FallFx == 3 and emitters.SplashFx == 3 and emitters.FireFx == 2 and still == nil,
	still
)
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

local water, snow, slate = 0, 0, 0
local X0, X1, Y0, Y1, Z0, Z1 = 2760, 3240, -16, 48, -280, 92
for _, fill in fills do
	if fill.material == Enum.Material.Water then
		water += 1
	elseif fill.material == Enum.Material.Snow then
		snow += 1
	elseif fill.material == Enum.Material.Slate then
		slate += 1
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
check(
	"river water in four steps, a snow ground, two raised beds and three pairs of rock banks",
	water == 4 and snow == 5 and slate == 8,
	water .. "/" .. snow .. "/" .. slate
)

-- idempotent
local firstParts = report.parts
local again = T.build()
check(
	"second build replaces the first",
	again.ok and modelCount() == 1 and again.parts == firstParts,
	again.parts
)

-- ridges load, kit library present
local FRONT = { "env-toydwarf-parapet-straight", "env-toydwarf-lamp-post", "env-toydwarf-brazier" }
local CASTLE = {
	"env-toypeak-castle-wall-a",
	"env-toypeak-castle-tower-a",
	"env-toypeak-gate-slot-a",
	"env-toypeak-turret-a",
}
local baukasten = Instance.new("Folder")
baukasten.Name = "ZwergenBaukasten"
for _, list in { FRONT, CASTLE } do
	local group = Instance.new("Folder")
	group.Parent = baukasten
	for _, name in list do
		local model = Instance.new("Model")
		model.Name = name
		Instance.new("MeshPart").Parent = model
		model.Parent = group
	end
end
baukasten.Parent = storage
local function count(name: string): number
	local n = 0
	for _, child in world.DwarfGateScene:GetChildren() do
		n += if child.Name == name then 1 else 0
	end
	return n
end
ridgesOnline, ridgeLoads, pivots = true, {}, {}
local full = T.build()
check("build with ridges and kit library: no errors", full.ok and next(full.errors) == nil, full.error)
check(
	"kit modules are cloned, nothing of them is a fallback",
	count("env-toydwarf-parapet-straight") == 10
		and count("env-toydwarf-lamp-post") == 8
		and count("LampLight") == 8
		and count("env-toypeak-castle-wall-a") == 8
		and count("env-toypeak-castle-tower-a") == 3
		and count("env-toypeak-gate-slot-a") == 1
		and count("env-toydwarf-brazier") == 1
		and count("FireFx") == 3 -- beacon and two gate fires
		and full.fallbacks["env-toydwarf-lamp-post"] == nil
		and full.fallbacks.ridge == nil
)
local ridgeLib = storage:FindFirstChild("RidgeLib")
check(
	"21 ridges from four loads, cached as ENV706..709",
	count("ENV706") + count("ENV707") + count("ENV708") + count("ENV709") == 21
		and ridgeLoads.ENV706 == 1
		and ridgeLoads.ENV707 == 1
		and ridgeLoads.ENV708 == 1
		and ridgeLoads.ENV709 == 1
		and #ridgeLib:GetChildren() == 16 -- four ridges, six gate rock modules and their six collision models
)
local lintel, leftCliff =
	world.DwarfGateScene:FindFirstChild("ENV715"), world.DwarfGateScene:FindFirstChild("ENV710")
local flip = world.DwarfGateScene:GetChildren()
local backfills = {}
for _, child in flip do
	if child.Name == "ENV714" then
		table.insert(backfills, child:FindFirstChildWhichIsA("MeshPart").CFrame)
	end
end
local turned = CFrame.new(3000 + 6, 16, -90) * CFrame.Angles(0, math.pi, 0) * CFrame.new(1, 2, 3)
check(
	"gate rock: loaded once each, placed with at * part.CFrame (yaw plus 180 degrees), white, anchored, the visual without collision",
	lintel ~= nil
		and leftCliff ~= nil
		and ridgeLoads.ENV710 == 1
		and ridgeLoads.ENV714 == 1
		and ridgeLoads.ENV715 == 1
		and #backfills == 2
		and (lintel:FindFirstChildWhichIsA("MeshPart").CFrame.Position - turned.Position).Magnitude < 1e-3
		and (leftCliff:FindFirstChildWhichIsA("MeshPart").CFrame.Position - Vector3.new(
			2966.5 - 1,
			2,
			-76 - 3
		)).Magnitude < 1e-3
		and (backfills[1].Position - backfills[2].Position).Magnitude > 50
		and lintel:FindFirstChildWhichIsA("MeshPart").Color == Color3.new(1, 1, 1)
		and lintel:FindFirstChildWhichIsA("MeshPart").Anchored
		and not lintel:FindFirstChildWhichIsA("MeshPart").CanCollide
		and ridgeLib["ENV715_136743908321484"]:FindFirstChildWhichIsA("MeshPart").CFrame == CFrame.new(
			1,
			2,
			3
		)
		and count("ENV710Box") == 0
		and full.fallbacks["gate-rock:ENV710"] == nil
)
local solidCount, unmatched = 0, nil
for _, child in world.DwarfGateScene:GetChildren() do
	if string.find(child.Name, "^ENV71%dCollision$") then
		solidCount += 1
		local part = child:FindFirstChildWhichIsA("MeshPart")
		local twin = false
		for _, other in world.DwarfGateScene:GetChildren() do
			if other.Name .. "Collision" == child.Name then
				twin = twin or other:FindFirstChildWhichIsA("MeshPart").CFrame == part.CFrame
			end
		end
		if not (twin and part.CanCollide and part.Transparency == 1 and part.Anchored) then
			unmatched = child.Name
		end
	end
end
check(
	"collision models: loaded once each, same transform as the visual, invisible, solid, anchored, no fallback box",
	solidCount == 7
		and unmatched == nil
		and ridgeLoads.ENV714Collision == 1
		and ridgeLib:FindFirstChild("ENV714Collision_100246175744615") ~= nil
		and ridgeLib["ENV714Collision_100246175744615"]:FindFirstChildWhichIsA("MeshPart").Transparency == 0
		and count("ENV714CollisionBox") == 0
		and full.fallbacks["gate-rock:ENV714Collision"] == nil,
	unmatched
)
local rock = world.DwarfGateScene.ENV709:FindFirstChildWhichIsA("MeshPart", true)
check(
	"ridge meshes: white, anchored, no collision; the cached source is untouched",
	rock.Color == Color3.new(1, 1, 1)
		and rock.Anchored
		and not rock.CanCollide
		and ridgeLib.ENV709:FindFirstChildWhichIsA("MeshPart", true).CanCollide
)
local gateSlot = nil
for _, pivot in pivots do
	gateSlot = if pivot.name == "env-toypeak-gate-slot-a" then pivot.cf.Position else gateSlot
end
check("gate slot stands on the platform in front of the hall gate", gateSlot == Vector3.new(3006, 3, -69.5))

-- an old cache entry named plain ENV710 (earlier version) is not reused; v3 still loads under its own key
local oldEntry = Instance.new("Model")
oldEntry.Name = "ENV710"
local oldPart = Instance.new("MeshPart")
oldPart.Name = "OldVersion"
oldPart.Parent = oldEntry
oldEntry.Parent = ridgeLib
ridgeLib["ENV710_101208276334443"]:Destroy()
ridgeLoads.ENV710 = nil
local stale = T.build()
local placed = world.DwarfGateScene:FindFirstChild("ENV710")
check(
	"old cache entry ENV710 is not reused: v3 is loaded again under its id key, the clone is named ENV710",
	stale.ok
		and ridgeLoads.ENV710 == 1
		and placed ~= nil
		and placed:FindFirstChild("OldVersion", true) == nil
		and placed:FindFirstChildWhichIsA("MeshPart") ~= nil
		and ridgeLib:FindFirstChild("ENV710") == oldEntry
		and ridgeLib:FindFirstChild("ENV710_101208276334443") ~= nil
		and stale.fallbacks["gate-rock:ENV710"] == nil
)
oldEntry:Destroy()

-- visual and collision fail independently of each other; a collision model without a part counts as failed
ridgeLib["ENV710_101208276334443"]:Destroy()
ridgeLib["ENV711Collision_139715761856790"]:Destroy()
ridgeLib["ENV712Collision_108667552959176"]:Destroy()
offline = { ENV710 = true, ENV711Collision = true }
hollow = { ENV712Collision = true }
local mixed = T.build()
check(
	"only the visual fails: visible box without collision, the collision model still stands",
	mixed.ok
		and mixed.errors.ENV710 ~= nil
		and count("ENV710Box") == 1
		and count("ENV710Collision") == 1
		and count("ENV710CollisionBox") == 0
)
check(
	"only the collision fails (no load, or no part in it): the rock stands, solid invisible box of the listed size",
	count("ENV711") == 1
		and count("ENV711Box") == 0
		and count("ENV711Collision") == 0
		and world.DwarfGateScene.ENV711CollisionBox.Size == Vector3.new(40, 60, 26)
		and world.DwarfGateScene.ENV711CollisionBox.CanCollide
		and count("ENV712") == 1
		and count("ENV712Collision") == 0
		and count("ENV712CollisionBox") == 1
		and mixed.errors["gate rock ENV712Collision"] ~= nil
)
offline, hollow = {}, {}

-- a module that breaks while it is placed is recorded, cleaned up and does not stop the build
scaleFails = "ENV708"
local broken = T.build()
check(
	"broken ridge: Part instead, error by name, cache used without a new load",
	broken.ok
		and broken.fallbacks.ridge > 0
		and count("ENV708") == 0
		and count("Ridge") == broken.fallbacks.ridge
		and broken.errors["ridge ENV708"] ~= nil
		and ridgeLoads.ENV708 == 1
)
scaleFails = "env-toydwarf-lamp-post"
broken = T.build()
check(
	"broken kit module: recorded, no half lamp, no light without a lamp",
	broken.ok
		and broken.fallbacks["env-toydwarf-lamp-post"] == 8
		and broken.errors["env-toydwarf-lamp-post"] ~= nil
		and count("env-toydwarf-lamp-post") == 0
		and count("LampLight") == 0
)
scaleFails = nil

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
check(
	"remove keeps RidgeLib and the kit library",
	storage:FindFirstChild("RidgeLib") == ridgeLib and storage:FindFirstChild("ZwergenBaukasten") == baukasten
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

-- scene without marker (legacy or someone else's): build and remove refuse, no fill, nothing deleted
cells, fills = {}, {}
put(3000, 0, 0)
local foreign = Instance.new("Model")
foreign.Name = "DwarfGateScene"
Instance.new("Part").Parent = foreign
foreign.Parent = world
for name, call in { build = T.build, remove = T.remove } do
	local refused = call()
	check(
		name .. " refuses a scene without marker: error, zero fills, nothing deleted",
		refused.ok == false
			and string.find(refused.error, "DwarfGateTerrainMarker", 1, true) ~= nil
			and #fills == 0
			and cellCount() == 1
			and modelCount() == 1
			and foreign.Parent == world
			and #foreign:GetChildren() == 1
			and marker() == nil,
		refused.error
	)
end
cells = {}
check(
	"build refuses a scene without marker on empty terrain too",
	T.build().ok == false and #fills == 0 and foreign.Parent == world and marker() == nil
)
foreign:Destroy()

-- marker without scene (the cleanup failed before): remove and build still clear the terrain
local function markerOnly()
	cells, fills = {}, {}
	put(3000, 0, 0)
	local left = Instance.new("Folder")
	left.Name = "DwarfGateTerrainMarker"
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
	T.build().ok == true and fills[1].material == Enum.Material.Air and modelCount() == 1 and marker() ~= nil
)
check(
	"own scene with marker: remove works",
	T.remove().removed == true and cellCount() == 0 and modelCount() == 0 and marker() == nil
)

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
-- VR_ToyDwarfLib, ZwergenBaukasten, RidgeLib and the one mood backup
check("mood twice keeps one backup", T.mood() == "mood set" and #storage:GetChildren() == 4)
check(
	"unmood restores lighting and effects",
	T.unmood() == "mood undone" and lighting.ClockTime == 9 and lighting.Brightness == 3
)
local lightCount = #lighting:GetChildren()
check(
	"unmood restores the old Sky and Bloom, removes ours",
	lighting:FindFirstChild("OldSky") == oldSky
		and lighting:FindFirstChild("OldBloom") == oldBloom
		and lightCount == 2,
	lightCount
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
	T.shot() == true and cam.CameraType == Enum.CameraType.Scriptable and cam.FieldOfView == 60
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
