-- Run: lune run tests/studio-tools/dwarf-kit-library.test.luau
-- Dry run of tools/studio/vr_dwarf_kit_library.luau on lune instances; InsertService:LoadAsset is a stub that answers like the
-- uploads measured in a scratch place (geometry turned by 180 degrees against the glTF axes, grey, colliding).
-- Not covered: the real LoadAsset, its real orientation, the look, Studio. Embedded offsets are compared with the manifest.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("dwarf-kit-library")

local CFrame, Vector3, Instance, Enum, Color3 =
	roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum, roblox.Color3
local place = Instance.new("DataModel")
local storage, world = place:GetService("ServerStorage"), place:GetService("Workspace")
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)

local manifest = luau.load(fs.readFile("tools/studio/vr_kit_manifest_toydwarf3.luau"))()
local bundle = manifest.bundles[1]
local function vec(v): any
	return Vector3.new(v[1], v[2], v[3])
end
local function near(a, b, eps: number?): boolean
	return (a - b).Magnitude <= (eps or 1e-3)
end

local turned, offline, dropMesh, loads = true, nil, nil, {}
local function mesh(parent, name: string, position, size, cf)
	local part = Instance.new("MeshPart")
	part.Name = name
	part.Size = size
	part.CFrame = cf
		or CFrame.new(if turned then Vector3.new(-position.X, position.Y, -position.Z) else position)
	part.CanCollide = true
	part.Color = Color3.new(0.64, 0.64, 0.65)
	local wrap = Instance.new("Model")
	part.Parent = wrap
	wrap.Parent = parent
	return part
end

local T = luau.load(fs.readFile("tools/studio/vr_dwarf_kit_library.luau"), {
	debugName = "vr_dwarf_kit_library",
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
local singles, ridges = {}, {}
for _, single in T.data.singles do
	singles[single.id] = single
end
for name, id in T.data.ridges do
	ridges[id] = name
end

roblox.implementMethod("InsertService", "LoadAsset", function(_, id)
	loads[id] = (loads[id] or 0) + 1
	if id == offline then
		error("no permission for " .. id, 0)
	end
	local model = Instance.new("Model")
	if id == T.data.bundle3.id then
		for _, list in { bundle.meshes, bundle.markers } do
			for _, m in list do
				if m.name ~= dropMesh then
					mesh(model, m.name, vec(m.center), vec(m.size))
				end
			end
		end
	elseif singles[id] then
		local offset = singles[id].offset or Vector3.new(1, 10, 4) -- without an offset: main mesh off the origin
		mesh(model, singles[id].name, offset, Vector3.new(16, 20, 16))
		mesh(model, singles[id].name .. "_Neon", offset + Vector3.new(0, 0, 8), Vector3.new(4, 4, 1))
	elseif ridges[id] then
		mesh(model, "Rock.001", Vector3.new(0, 20, 0), Vector3.new(56, 40, 56))
	else
		error("unknown id " .. id)
	end
	return model
end)

-- ---------------------------------------------------------------- embedded numbers against the manifest
local embedded = {}
for _, m in T.data.bundle3.meshes do
	embedded[m.name] = m
end
check("same number of meshes as the manifest", #bundle.meshes == 9 and #T.data.bundle3.meshes == 9)
for _, m in bundle.meshes do
	local own = embedded[m.name]
	check(
		"offset and module of " .. m.name,
		own ~= nil and own.module == m.module and near(own.offset, vec(m.center) - vec(m.pivot), 1e-4),
		own and tostring(own.offset)
	)
	check("category of " .. m.module, T.data.bundle3.categories[m.module] ~= nil)
end
check(
	"marker step",
	near(T.data.bundle3.markerStep, vec(bundle.markers[2].center) - vec(bundle.markers[1].center), 1e-4)
)

-- ---------------------------------------------------------------- missing sources and foreign folders
local function lib(): any
	return storage:FindFirstChild("ZwergenBaukasten")
end
check("no side effect on load", #storage:GetChildren() == 0 and next(loads) == nil)
local report = T.build()
check(
	"missing sources are named and nothing is swapped in",
	report.ok == false
		and lib() == nil
		and table.concat(report.missing, " ")
			== "ServerStorage.VR_ToyDwarfLib Workspace.ToyDwarfLandscape.Wave3",
	table.concat(report.missing, " ")
)
report = T.build({ partial = true })
check(
	"partial build without bundle 1 and 2: 5 + 6 + 4 modules",
	report.ok and report.modules == 15,
	report.modules
)
T.remove()

local lib1 = Instance.new("Folder")
lib1.Name = "VR_ToyDwarfLib"
for _, name in
	{
		"env-toydwarf-tile-paving",
		"env-toydwarf-cliff-hall-gate",
		"env-toydwarf-ore-cart",
		"env-toydwarf-cliff-wall-a",
	}
do
	local model = Instance.new("Model")
	model.Name = name
	Instance.new("MeshPart").Parent = model
	model.Parent = lib1
end
lib1.Parent = storage
local landscape, wave3 = Instance.new("Model"), Instance.new("Folder")
landscape.Name, wave3.Name = "ToyDwarfLandscape", "Wave3"
wave3.Parent = landscape
landscape.Parent = world
for i, name in T.data.wave3 do
	local model = Instance.new("Model")
	model.Name = name
	local at = Vector3.new(i * 50, 17, -35)
	local half = CFrame.Angles(0, math.pi, 0)
	mesh(model, "m__trim", at, Vector3.new(4, 4, 4), CFrame.new(at + Vector3.new(0, 0, 3)) * half)
	mesh(model, "m__body", at, Vector3.new(16, 32, 16), CFrame.new(at) * half)
	local col = Instance.new("Part")
	col.Name = "Col"
	col.CFrame = CFrame.new(at)
	col.Parent = model
	model.Parent = wave3
end

local foreign = Instance.new("Folder")
foreign.Name = "ZwergenBaukasten"
foreign.Parent = storage
loads = {}
report = T.build()
check(
	"an untagged folder is not touched, nothing is loaded",
	report.ok == false and lib() == foreign and next(loads) == nil,
	report.error
)
check("remove leaves an untagged folder alone", T.remove().removed == false and lib() == foreign)
report = T.build({ replace = true })
check("replace = true swaps it", report.ok and report.replaced and lib() ~= foreign, report.error)
check("all modules", report.modules == 5 + 6 + 4 + 4 + 7 and #report.missing == 0, report.modules)
check("the ridges came from RidgeLib, not from a second load", loads[T.data.ridges.ENV706] == nil)

-- ---------------------------------------------------------------- content
local function find(name: string): any
	return lib():FindFirstChild(name, true)
end
for name, group in
	{
		["env-toydwarf-brazier"] = "05 Lampen und Feuer",
		["env-toydwarf-parapet-corner"] = "02 Mauern und Tuerme",
		["env-toypeak-gate-slot-a"] = "03 Tore",
		["env-toypeak-turret-a"] = "02 Mauern und Tuerme",
		["env-toydwarf-cliff-hall-gate"] = "03 Tore",
		["env-toydwarf-cliff-wall-a"] = "01 Fels und Berge",
		["env-toydwarf-tile-paving"] = "06 Boden",
		["env-toydwarf-ore-cart"] = "08 Minen Requisiten",
		["env-toydwarf-statue-guardian"] = "07 Hallen Saeulen Statuen",
		["env-toydwarf-rock-door-frame"] = "03 Tore",
		ENV709 = "01 Fels und Berge",
	}
do
	check(name .. " is in " .. group, find(name) ~= nil and find(name).Parent.Name == group)
end
local function checkBundle(label: string, halfTurn: boolean)
	for _, m in bundle.meshes do
		local part = find(m.name)
		check(
			label .. ": " .. m.name .. " sits at centre minus pivot",
			part ~= nil
				and part.Parent.Name == m.module
				and near(part.CFrame.Position, vec(m.center) - vec(m.pivot))
				and near(part.CFrame.LookVector, Vector3.new(0, 0, if halfTurn then 1 else -1)),
			part and tostring(part.CFrame.Position)
		)
		check(
			label .. ": " .. m.name .. " style",
			part.Anchored
				and not part.CanCollide
				and part.Color == Color3.new(1, 1, 1)
				and part.Transparency == (if m.name == "toydwarf_brazier__neon" then 1 else 0)
				and (part.Material == Enum.Material.Neon)
					== (string.find(m.name, "__neon", 1, true) ~= nil)
		)
	end
end
check("turned geometry is noticed", report.flipped == true)
checkBundle("turned", true)
check(
	"castle wall: main mesh at its offset, windows in front and see-through",
	near(
		find("env-toypeak-castle-wall-a"):FindFirstChild("env-toypeak-castle-wall-a").CFrame.Position,
		Vector3.new(0, 16, -0.001)
	)
		and near(find("env-toypeak-castle-wall-a_Neon").CFrame.Position, Vector3.new(0, 16, 7.999))
		and find("env-toypeak-castle-wall-a_Neon").Material == Enum.Material.Glass
)
check(
	"turret without an offset: floor centre of the main mesh",
	near(
		find("env-toypeak-turret-a"):FindFirstChild("env-toypeak-turret-a").CFrame.Position,
		Vector3.new(0, 10, 0)
	)
)
local statue = find("env-toydwarf-statue-guardian")
check(
	"wave 3 copy: floor centre at the origin, turn and collider kept, original untouched",
	near(statue:FindFirstChild("m__body", true).CFrame.Position, Vector3.new(0, 16, 0))
		and near(statue:FindFirstChild("m__trim", true).CFrame.Position, Vector3.new(0, 16, 3))
		and statue:FindFirstChild("Col").CanCollide
		and near(
			wave3:FindFirstChild(statue.Name):FindFirstChild("m__body", true).CFrame.Position,
			Vector3.new(50, 17, -35)
		)
)
check(
	"ridge stands on its floor centre; the cached source keeps its collider flag",
	near(find("ENV706"):FindFirstChildWhichIsA("MeshPart", true).CFrame.Position, Vector3.new(0, 20, 0))
		and storage.RidgeLib.ENV706:FindFirstChildWhichIsA("MeshPart", true).CanCollide
)

-- ---------------------------------------------------------------- rebuild and failures
local first = lib()
report = T.build()
check("an own library is replaced without a flag", report.ok and report.replaced and lib() ~= first)
first = lib()
offline = 140514538336432
report = T.build()
check(
	"a failed load is recorded by name and keeps the old library",
	report.ok == false
		and lib() == first
		and string.find(report.errors["env-toypeak-gate-slot-a"], "no permission", 1, true) ~= nil
)
offline = T.data.bundle3.id
report = T.build()
check(
	"a failed bundle load keeps the old library",
	report.ok == false and lib() == first and report.errors.bundle3 ~= nil
)
offline, dropMesh = nil, "toydwarf_brazier__neon"
report = T.build()
check(
	"a missing mesh keeps the old library",
	report.ok == false and lib() == first and report.errors["env-toydwarf-brazier"] ~= nil
)
dropMesh = "marker_2"
report = T.build()
check(
	"missing markers keep the old library",
	report.ok == false and lib() == first and report.errors.bundle3 ~= nil
)
dropMesh = nil

-- the same bundle, loaded in glTF axes: the modules end up in the same place
turned = false
report = T.build()
check("unturned geometry is noticed", report.ok and report.flipped == false, report.error)
checkBundle("unturned", false)

local ridgeLib = storage:FindFirstChild("RidgeLib")
check("remove", T.remove().removed == true and lib() == nil)
check(
	"RidgeLib and the sources stay",
	#ridgeLib:GetChildren() == 4 and ridgeLib.Parent == storage and lib1.Parent == storage
)

finish()
