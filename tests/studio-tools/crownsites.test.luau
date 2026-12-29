-- Run: lune run tests/studio-tools/crownsites.test.luau
-- Dry run of tools/studio/vr_crownsites.luau with the real position list, house data, vr_crownswap and vr_villages. The uploads
-- are stand-ins built from the mesh table of vr_crownswap. Not covered: the real uploads, the real terrain, looks, doors in play.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("crownsites")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local NAME = "village_muehlfurt"

local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace

-- ---------------------------------------------------------------------------------------------- engine stand-ins

local rays, material = 0, Enum.Material.Grass
local function flatPad(_: number, _: number): number?
	return 9.8
end
local height = flatPad -- nil: no terrain there
roblox.implementMethod("WorldRoot", "Raycast", function(_, from)
	rays += 1
	local y = height(from.X, from.Z)
	return if y then { Position = Vector3.new(from.X, y, from.Z), Material = material } else nil
end)
-- A part counts when its middle or a corner is in the box, or a point of the box in the part.
roblox.implementMethod("WorldRoot", "GetPartBoundsInBox", function(_, frame, size, params)
	assert(params.FilterDescendantsInstances[1]:IsA("Terrain"), "the terrain is not a thing in the way")
	local out = {}
	local function touches(a, aSize, b, bSize): boolean
		for x = -1, 1, 0.5 do
			for y = -1, 1, 0.5 do
				for z = -1, 1, 0.5 do
					local p = b:PointToObjectSpace(a * (Vector3.new(x, y, z) * (aSize / 2)))
					if
						math.abs(p.X) < bSize.X / 2
						and math.abs(p.Y) < bSize.Y / 2
						and math.abs(p.Z) < bSize.Z / 2
					then
						return true
					end
				end
			end
		end
		return false
	end
	for _, part in workspace:GetDescendants() do
		if
			part:IsA("BasePart")
			and not part:IsA("Terrain")
			and (part.CFrame.Position - frame.Position).Magnitude < (part.Size.Magnitude + size.Magnitude) / 2
			and (touches(part.CFrame, part.Size, frame, size) or touches(frame, size, part.CFrame, part.Size))
		then
			table.insert(out, part)
		end
	end
	return out
end)
local running = false
roblox.implementMethod("RunService", "IsRunning", function()
	return running
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)

local mounted: { [string]: any } = {} -- what require(ModuleScript) returns, by name
local function params()
	return {
		new = function()
			return {}
		end,
	}
end
local function load(file: string): any
	return luau.load(fs.readFile("tools/studio/" .. file .. ".luau"), {
		debugName = file,
		environment = {
			game = place,
			workspace = workspace,
			Instance = Instance,
			CFrame = CFrame,
			Vector3 = Vector3,
			Color3 = roblox.Color3,
			Enum = Enum,
			RaycastParams = params(),
			OverlapParams = params(),
			require = function(module)
				return mounted[module.Name]
			end,
			task = { wait = function() end },
		},
		injectGlobals = true,
	})()
end

local function part(name: string, size: any, frame: any, parent: any): any
	local out = Instance.new("Part")
	out.Name = name
	out.Size = size
	out.CFrame = frame
	out.Parent = parent
	return out
end

local sites = load("vr_crownsites")
local loads, broken, ids = 0, "", {}
roblox.implementMethod("AssetService", "LoadAssetAsync", function(_, id)
	loads += 1
	ids[id] = true
	for asset, spec in mounted.CrownSwap.assets do
		if spec.id == id then
			assert(asset ~= broken, "no access")
			local model = Instance.new("Model")
			local base = CFrame.new(7, -3, 11) * CFrame.Angles(0, math.pi, 0) -- an import looks to -Z
			for index, mesh in spec.meshes do
				local copy = Instance.new("MeshPart")
				copy.Name = "Mesh" .. index
				copy.Size = Vector3.new(mesh[4], mesh[5], mesh[6])
				copy.CFrame = base * CFrame.new(mesh[1], mesh[2], mesh[3])
				copy.Parent = model
			end
			return model
		end
	end
	error("unknown asset " .. id)
end)

local function says(result: any, text: string): boolean
	return result.ok == false and string.find(result.error, text, 1, true) ~= nil
end
local function names(): string
	local list = {}
	for _, root in { workspace, storage } do
		for _, inst in root:GetDescendants() do
			table.insert(list, inst:GetFullName())
		end
	end
	table.sort(list)
	return table.concat(list, "\n")
end
local function near(a: any, b: any): boolean
	return (a - b).Magnitude < 0.02
end

-- ---------------------------------------------------------------------------------------------- mounting

check("the missing module is named", says(sites.report(NAME), "vr_villages.luau"))
local tools = Instance.new("Folder")
tools.Name = "_VR_Tools"
tools.Parent = storage
for name, file in
	{
		Villages = "vr_villages",
		CrownSwap = "vr_crownswap",
		CrownHouseData = "crown_house_data",
		CrownSitesData = "crown_sites_data",
	}
do
	local module = Instance.new("ModuleScript")
	module.Name = name
	module.Parent = tools
	mounted[name] = load(file)
end
local list, data, crown = mounted.CrownSitesData, mounted.CrownHouseData, mounted.CrownSwap
mounted.CrownSwap = { assets = crown.assets }
check("an old copy of vr_crownswap is refused", says(sites.apply(NAME), "old copy"))
mounted.CrownSwap = crown
check("unknown village", says(sites.apply("village_nowhere"), "unknown village"))
check("unknown option", says(sites.report(NAME, { ofset = Vector3.zero }), "unknown option"))
check("offset is a Vector3", says(sites.report(NAME, { offset = 5 }), "Vector3"))
check("flat is a finite number", says(sites.report(NAME, { flat = 0 / 0 }), "flat"))
running = true
check("nothing in a playtest", says(sites.apply(NAME), "playtest") and says(sites.clear(NAME), "playtest"))
running = false
check("the eaves of the kit", mounted.Villages.shared.EAVES == 2.2)

-- ---------------------------------------------------------------------------------------------- the list

-- Every slot of the plan once, placed or skipped, in all three villages; the doors of Aehrenfeld against the exported plan.
local plan = load("vr_settlement_data").village_aehrenfeld
local slots, count = {}, 0
for _, row in plan.buildings do
	slots[string.split(row, "|")[1]] = string.split(row, "|")
	count += 1
end
local villagesInList = 0
for name, site in list.sites do
	villagesInList += 1
	local seen, total = {}, 0
	for _, rows in { site.houses, site.skipped } do
		for _, row in rows do
			total += if slots[row.slot] and not seen[row.slot] then 1 else 0
			seen[row.slot] = true
		end
	end
	check(name .. " covers the plan", total == count and #site.houses + #site.skipped == count, total)
	local wrong = nil
	local angle = math.rad(site.turn)
	for _, row in site.houses do
		local f = slots[row.slot]
		local x, y = tonumber(f[10]) :: number, tonumber(f[11]) :: number
		local door = Vector3.new(
			site.x + x * math.cos(angle) - y * math.sin(angle),
			0,
			site.z - x * math.sin(angle) - y * math.cos(angle)
		)
		local house = data.houses[row.kind]
		local at = CFrame.new(row.x, 0, row.z) * CFrame.Angles(0, math.rad(row.yaw), 0)
		local new = at * Vector3.new(house.doorPoint[1], 0, house.footprint[2] / 2)
		if (new - door).Magnitude > 3 then
			wrong = row.slot
		end
	end
	check(name .. ": every door is at the door of the plan", wrong == nil, wrong)
end
check("three villages", villagesInList == 3)

-- ---------------------------------------------------------------------------------------------- report

local site = list.sites[NAME]
local empty = names()
local report = sites.report(NAME)
check("report", report.ok, report.error)
check(
	"every house of the list fits on the flat pad",
	report.placed == #site.houses and report.planned == report.placed and #report.skipped == 0
)
check("no warning on the flat pad", #report.warnings == 0, report.warnings[1])
check("the empty slots of the plan are named", report.openSlots == site.skipped)
check("report writes and loads nothing", names() == empty and loads == 0)

local first, second, third = site.houses[1], site.houses[2], site.houses[3]
local function reason(result: any, slot: string): string
	for _, row in result.skipped do
		if row.slot == slot then
			return row.why
		end
	end
	return ""
end
local function around(row: any, value: (number, number) -> number?)
	height = function(x: number, z: number): number?
		return if math.abs(x - row.x) < 15 and math.abs(z - row.z) < 15
			then value(x - row.x, z - row.z)
			else 9.8
	end
end
around(first, function(x: number)
	return 9.8 + x * 0.3
end)
local slope = sites.report(NAME)
check(
	"a slope keeps one house out",
	slope.placed == #site.houses - 1 and string.find(reason(slope, first.slot), "differs", 1, true) ~= nil
)
around(first, function(x: number): number?
	return if x > 5 then nil else 9.8
end)
check("no ground", string.find(reason(sites.report(NAME), first.slot), "wet", 1, true) ~= nil)
height = flatPad
material = Enum.Material.Water
check("water", sites.report(NAME).placed == 0)
local nothing = sites.apply(NAME)
check("nothing to place writes nothing", nothing.ok and nothing.placed == 0 and names() == empty)
material = Enum.Material.Grass
height = function()
	return 60
end
check("ground away from the pad is mentioned", #sites.report(NAME).warnings == #site.houses)
height = flatPad

local cart = part("Cart", Vector3.new(4, 4, 4), CFrame.new(second.x + 3, 12, second.z), workspace)
local road = part("Road", Vector3.new(60, 0.4, 60), CFrame.new(third.x, 10, third.z), workspace)
local at = CFrame.new(third.x, 9.8, third.z) * CFrame.Angles(0, math.rad(third.yaw), 0)
local barrel = part("Barrel", Vector3.new(3, 3, 3), at * CFrame.new(0, 2.5, 14), workspace)
local blocked = sites.report(NAME)
check("a thing in the way", string.find(reason(blocked, second.slot), "Cart", 1, true) ~= nil)
check(
	"flat parts do not count, a barrel at the door is a warning",
	#blocked.skipped == 1
		and #blocked.warnings == 1
		and string.find(blocked.warnings[1], "Barrel", 1, true) ~= nil
		and string.sub(blocked.warnings[1], 1, #third.slot) == third.slot
)
for _, thing in { cart, road, barrel } do
	thing.Parent = nil
end

-- ---------------------------------------------------------------------------------------------- apply and clear

broken = "env-crownhouse-roof-bay"
local failed = sites.apply(NAME)
check("a module that cannot be loaded changes nothing", says(failed, broken) and names() == empty)
broken = ""
local foreign = Instance.new("Folder")
foreign.Name = "VR_CrownSites"
foreign.Parent = workspace
check(
	"a foreign folder is left alone",
	says(sites.apply(NAME), "not from this tool")
		and says(sites.clear(NAME), "not from this tool")
		and foreign.Parent == workspace
)
foreign.Parent = nil

local keep = part("Keep", Vector3.new(2, 2, 2), CFrame.new(site.x, 11, site.z), workspace)
local before = names()
local done = sites.apply(NAME)
check("apply", done.ok and done.placed == #site.houses, done.error)
local folder = workspace:FindFirstChild("VR_CrownSites"):FindFirstChild(NAME)
check("one model per house", #folder:GetChildren() == #site.houses)
check("the lock and the loaded modules are gone", #storage:GetChildren() == 1)
local instances = 0
local wrong = nil
for _, row in site.houses do
	local model = folder:FindFirstChild(row.slot .. "_env-crownhouse-" .. row.kind)
	local house = data.houses[row.kind]
	if model == nil then
		wrong = row.slot
		continue
	end
	instances += 1 + #model:GetDescendants()
	local frame = CFrame.new(row.x, 9.8, row.z) * CFrame.Angles(0, math.rad(row.yaw), 0)
	local foundation = model.PrimaryPart
	local door = model.Openables["door-1"]
	local collider = house.openables[1].collider.position
	if
		not near(foundation.CFrame.Position, Vector3.new(row.x, 7.8, row.z))
		or not near(foundation.Size, Vector3.new(house.footprint[1] - 2.2, 4, house.footprint[2] - 2.2))
		or not near(door.Collider.CFrame.Position, frame * Vector3.new(table.unpack(collider)))
		or not door:HasTag("EldoriaOpenable")
		or (model:GetAttribute("House") == "crown-" .. row.kind) ~= house.closed
	then
		wrong = row.slot
	end
end
check("every house stands on its place, front and door as listed", wrong == nil, wrong)
check("the forecast of instances is right", instances == done.newInstances, instances)
local oldGlass = 0
for _, inst in folder:GetDescendants() do
	if inst:IsA("MeshPart") and string.find(inst.Name, "^wall%-window_1$") then
		oldGlass += if inst.Material == Enum.Material.Glass and inst.Transparency > 0.5 then 0 else 1
	end
end
check("clear panes, not the old amber upload", oldGlass == 0 and not ids[120449618281396])
local placedNames = names()
loads = 0
check(
	"a second apply does nothing",
	sites.apply(NAME).already == true and names() == placedNames and loads == 0
)
check("report after apply says so", says(sites.report(NAME), "placed already"))

-- A trial of another village in an empty scene: no rays, moved to the origin, both villages next to each other.
local other = "village_aehrenfeld"
local far = list.sites[other]
rays = 0
local trial = sites.apply(other, { flat = 2, offset = Vector3.new(-far.x, 0, -far.z) })
check("flat trial with an offset", trial.ok and trial.placed == #far.houses and rays == 0, trial.error)
check(
	"it stands around the origin on the given height",
	trial.buildings[1].y == 2
		and math.abs(trial.buildings[1].x - (far.houses[1].x - far.x)) < 0.01
		and math.abs(trial.buildings[1].z - (far.houses[1].z - far.z)) < 0.01
)
check("clear of one village", sites.clear(other).removed == #far.houses and names() == placedNames)
check("clear", sites.clear(NAME).removed == #site.houses and names() == before and keep.Parent == workspace)
local again = sites.clear(NAME)
check("clear twice", again.ok and again.removed == 0 and names() == before)
finish()
