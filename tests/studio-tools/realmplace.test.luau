-- Run: lune run tests/studio-tools/realmplace.test.luau
-- Dry run of tools/studio/vr_realmplace.luau on a synthetic terrain with kit bundles made from the manifest. No Studio:
-- meshes, textures, real terrain and pathfinding are not covered.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("realmplace")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum

local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace

-- Terrain: gentle waves at y = 20. Water and slopes are switched on per test.
local river, lake, slope = nil :: any, nil :: any, 0
local function ground(x: number, z: number): (number, any)
	if river then
		local across = (x - river.x) * river.nx + (z - river.z) * river.nz
		if math.abs(across) < 30 and math.abs(x - river.x) + math.abs(z - river.z) < 600 then
			return 0, Enum.Material.Water
		end
	end
	if lake and z > lake.z then
		return lake.y, Enum.Material.Water
	end
	return 20 + math.sin(x / 70) * 2 + math.cos(z / 90) * 2 + x * slope, Enum.Material.Grass
end
roblox.implementMethod("WorldRoot", "Raycast", function(_, from)
	local y, material = ground(from.X, from.Z)
	return { Position = Vector3.new(from.X, y, from.Z), Material = material }
end)
roblox.implementMethod("RunService", "IsRunning", function()
	return false
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)
roblox.implementMethod("Model", "GetExtentsSize", function(self)
	return self:FindFirstChildWhichIsA("BasePart").Size
end)
roblox.implementMethod("PVInstance", "GetPivot", function(self)
	return if self:IsA("Model") then self:FindFirstChildWhichIsA("BasePart").CFrame else self.CFrame
end)
local tagged: { [string]: { any } } = {}
-- Lune's own Instance.AddTag hides the one of the service, so the tool gets this stand-in for CollectionService.
local tags = {}
function tags:AddTag(inst, tag)
	tagged[tag] = tagged[tag] or {}
	table.insert(tagged[tag], inst)
end
function tags:GetTagged(tag)
	local list = {}
	for _, inst in tagged[tag] or {} do
		if pcall(inst.IsDescendantOf, inst, workspace) then -- destroyed instances lose their tags
			table.insert(list, inst)
		end
	end
	return list
end

local function load(path: string, patch: ((string) -> string)?): any
	local source = fs.readFile(path)
	return luau.load(if patch then patch(source) else source, {
		debugName = path,
		environment = {
			game = place,
			tags = tags,
			workspace = workspace,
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
		},
		injectGlobals = true,
	})()
end

local manifest = load("tools/studio/vr_kit_manifest2.luau")
local collision = load("tools/studio/vr_kit_collision.luau")
local regions = load("src/shared/Eldoria/RealmRegions.luau")
local chestPlacement = load("src/shared/Eldoria/ChestPlacement.luau")
local realm = load("tools/studio/vr_realmplace.luau", function(source)
	source = string.gsub(source, 'game:GetService%("CollectionService"%)', "tags")
	return (
		string.gsub(source, "return M%s*$", "M.sites, M.frames = SITES, { siteFrame, fortFrame }\nreturn M")
	)
end)

local function bundles(yaw: number, scale: number)
	for _, bundle in manifest.bundles do
		local name = ({ town = "KitTown1", fort = "KitFort1", mark = "KitMark1" })[bundle.kit]
		local old = storage:FindFirstChild(name)
		if old then
			old.Parent = nil
		end
		local model = Instance.new("Model")
		model.Name = name
		local spin = CFrame.new(310, 22, -95) * CFrame.Angles(0, math.rad(yaw), 0)
		for _, list in { bundle.markers, bundle.meshes } do
			for _, mesh in list do
				local node = Instance.new("Model")
				node.Name = mesh.name .. "_Node"
				node.Parent = model
				local part = Instance.new("MeshPart")
				part.Name = mesh.name
				part.Size = Vector3.new(table.unpack(mesh.size)) * scale
				part.CFrame = spin * CFrame.new(Vector3.new(table.unpack(mesh.center)) * scale)
				part.Parent = node
			end
		end
		model.Parent = storage
	end
end

check("prepare needs the bundles", realm.prepare(manifest, collision).ok == false)
bundles(22.29, 1.1)
check("prepare refuses another scale", realm.prepare(manifest, collision).ok == false)
bundles(22.29, 1)
check("build needs the library", realm.build("town").ok == false)
local prepared = realm.prepare(manifest, collision)
check("prepare", prepared.ok, prepared.error)
for _, bundle in prepared.bundles or {} do
	check("residual " .. bundle.name, bundle.residual < 0.05, bundle.residual)
end

check("plan needs the place", realm.plan().ok == false)
local world = Instance.new("Folder")
world.Name = "VierReiche"
world.Parent = workspace
local warden = realm.sites.wardens[1]
local yaw = math.rad(warden.yaw)
river = { x = warden.x, z = warden.z, nx = math.sin(yaw), nz = math.cos(yaw) }

-- The first candidates of every landmark must hold on easy ground: roads, places, realm borders and the elf city.
local plan = realm.plan()
check("plan finds all sites", plan.ok, plan.error)
check("plan writes nothing", workspace:FindFirstChild("VierReiche_Reiche") == nil)
local homes = { town = "humans", fortress = "orcs" }
for which, list in realm.sites do
	for _, centre in list do
		local inside = homes[which] == nil or regions.contains(homes[which], centre.x, centre.z)
		check(which .. " candidate in its realm", inside, centre.x .. "," .. centre.z)
	end
end

-- Refusals.
local function refused(name: string, which: string, override: any, word: string)
	local result = realm.build(which, { [which] = override })
	check(name, not result.ok and string.find(result.error, word) ~= nil, result.error or "was built")
end
refused("elf city is avoided", "town", { x = -5700, z = -1500, yaw = 0 }, "elf city")
refused("override needs numbers", "town", { x = 1 }, "numbers")
refused("wardens need a river", "wardens", { x = warden.x + 300, z = warden.z, yaw = warden.yaw }, "river")
slope = 0.3
local steep = realm.build("town")
check("steep ground is refused", not steep.ok, steep.error)
slope = 0
local t = plan.sites.town
local fortress = Instance.new("Folder")
fortress.Name = "VierReiche_Festung"
fortress.Parent = workspace
local tower = Instance.new("Part")
tower.Size = Vector3.new(20, 40, 20)
tower.CFrame = CFrame.new(t.x + 40, 40, t.z)
tower.Parent = fortress
refused("strongholds are avoided", "town", { x = t.x, z = t.z, yaw = t.yaw }, "building")
fortress.Parent = nil
check("refused calls leave nothing", workspace:FindFirstChild("VierReiche_Reiche") == nil)

-- Vegetation: one tree on every site, one next to it, one path record.
local nature = Instance.new("Folder")
nature.Name = "VierReiche_Natur"
nature.Parent = workspace
local sector = Instance.new("Folder")
sector.Name = "humans"
sector.Parent = nature
local function tree(x: number, z: number): any
	local model = Instance.new("Model")
	model.Name = "Baum"
	local part = Instance.new("Part")
	part.Size = Vector3.new(6, 30, 6)
	part.CFrame = CFrame.new(x, 30, z)
	part.Parent = model
	model.Parent = sector
	return model
end
local f = plan.sites.fortress
local standing = { tree(t.x, t.z), tree(f.x, f.z) }
local far = tree(t.x + 1200, t.z)

local result = realm.build()
check("build", result.ok, result.error)
check("second build is refused", realm.build("town").ok == false)
for _, plant in standing do
	check("plant is stored", plant.Parent ~= nil and plant:IsDescendantOf(storage))
end
check("other plants stay", far.Parent == sector)

local out = workspace:FindFirstChild("VierReiche_Reiche")
local solids: { any } = {}
for _, part in out:GetDescendants() do
	if part:IsA("BasePart") then
		check("anchored " .. part.Name, part.Anchored)
		if part:IsA("MeshPart") then
			check("mesh without collision", not (part.CanCollide or part.CanQuery or part.CanTouch))
		elseif part.CanCollide then
			table.insert(solids, { part = part, inverse = part.CFrame:Inverse(), half = part.Size / 2 })
		end
	end
end

local function near(at: any, reach: number): { any }
	local found = {}
	for _, solid in solids do
		if (solid.part.CFrame.Position - at).Magnitude < solid.half.Magnitude + reach then
			table.insert(found, solid)
		end
	end
	return found
end
local function inside(solid: any, at: any): boolean
	local p, half = solid.inverse * at, solid.half
	if math.abs(p.X) >= half.X or math.abs(p.Y) >= half.Y or math.abs(p.Z) >= half.Z then
		return false
	end
	return solid.part.ClassName ~= "WedgePart" or p.Y / half.Y < p.Z / half.Z -- the high side of a wedge is +Z
end
local function hit(list: { any }, at: any): string?
	for _, solid in list do
		if inside(solid, at) then
			return solid.part.Name
		end
	end
	return nil
end
-- First floor below y, in steps of 0.05, terrain included; nil when the start is inside something.
local function floorBelow(x: number, y: number, z: number, depth: number): number?
	local list = near(Vector3.new(x, y, z), depth + 8)
	if hit(list, Vector3.new(x, y, z)) then
		return nil
	end
	for step = 0, depth, 0.05 do
		if hit(list, Vector3.new(x, y - step, z)) or (ground(x, z)) >= y - step then
			return y - step
		end
	end
	return nil
end

-- Markers: the runtime contract (RealmLayout, RealmEnemies, EldoriaLootChests).
local camps: { [string]: boolean } = {}
local function inOut(tag: string): { any }
	local list = {}
	for _, inst in tagged[tag] or {} do
		if inst:IsDescendantOf(out) then
			table.insert(list, inst)
		end
	end
	return list
end
local spawnPoints = 0
for _, camp in inOut("EnemyCamp") do
	local site = camp:GetAttribute("GuardSite")
	check("guard site is unique " .. tostring(site), type(site) == "string" and not camps[site])
	camps[site] = true
	local count = 0
	for _, point in camp:GetChildren() do
		if point.Name == "SpawnPoint" then
			count += 1
			local p = point.CFrame.Position
			local floor = floorBelow(p.X, p.Y + 2, p.Z, 14)
			check("floor below a guard of " .. site, floor and math.abs(floor - (p.Y - 1)) < 0.4, floor)
			local body = hit(near(p, 8), p + Vector3.new(0, 2, 0))
			check("room for a guard of " .. site, body == nil, body)
		end
	end
	check("1 to 5 guards at " .. site, count >= 1 and count <= 5, count)
	spawnPoints += count
end
local chests = inOut("LootContainer")
for _, chest in chests do
	local site = chest:GetAttribute("GuardSite")
	check("chest is guarded " .. tostring(site), camps[site] == true)
	local p = chest.CFrame.Position
	-- The real placement rule with the body box of EldoriaLootChests (4.7 x 3.3 x 3.2, not turned).
	local found = chestPlacement.selectOnFloor({ x = p.X, y = p.Y, z = p.Z }, {
		terrainAt = function(x: number, z: number)
			return (ground(x, z))
		end,
		floorBelow = floorBelow,
		isClear = function(centre: any): boolean
			local list = near(Vector3.new(centre.x, centre.y, centre.z), 8)
			for dx = -2.35, 2.35, 0.47 do
				for dy = -0.95, 2.35, 0.55 do
					for dz = -1.6, 1.6, 0.4 do
						if hit(list, Vector3.new(centre.x + dx, centre.y + dy, centre.z + dz)) then
							return false
						end
					end
				end
			end
			return true
		end,
	}, chest:GetAttribute("Authored") == true)
	check(
		"room for a chest of " .. site,
		found ~= nil
			and math.abs(found.y - (p.Y - 1)) < 0.4
			and math.abs(found.x - p.X) + math.abs(found.z - p.Z) <= 6,
		found and `{found.x - p.X} {found.y - p.Y} {found.z - p.Z}`
	)
end

-- Doors and gates: a body 3 wide and 7 high walks along the line, layout axes (x east, y north).
local function walk(name: string, frame: any, x0: number, y0: number, x1: number, y1: number, floor: number)
	local bad = nil
	local along = Vector3.new(x1 - x0, 0, -(y1 - y0))
	local side = Vector3.new(-along.Z, 0, along.X).Unit * 1.5
	for t01 = 0, 1, 0.5 / along.Magnitude do
		for _, off in { -1, 0, 1 } do
			for y = floor + 1.3, floor + 7, 1.1 do
				local at = frame * (Vector3.new(x0, y, -y0) + along * t01 + side * off)
				bad = bad or hit(near(at, 1), at)
			end
		end
	end
	check("way is free: " .. name, bad == nil, bad)
end
local siteFrame, fortFrame = table.unpack(realm.frames)
local T, W = siteFrame(result.sites.town), fortFrame(result.sites.fortress)
for _, house in { { -1, 22, -28, -7.5 }, { -1, 20, 2, -4 }, { -1, 18, 26, 0 } } do
	walk("west house", T, -64, house[3] + house[4], -75, house[3] + house[4], 0.6)
end
for _, house in { { 20, -26, -4 }, { 22, 2, -7.5 }, { 18, 28, 0 } } do
	walk("east house", T, 64, house[2] - house[3], 75, house[2] - house[3], 0.6)
end
walk("clock tower", T, 0, 44, 0, 73, 0.6)
walk("south entrance", T, 0, -20, 0, -52.5, 0.6)
walk("fortress gate", W, 155, -4, 155, 60, 1.1)
walk("stair to the wall walk", W, 82, 50, 82, 27, 0)

-- Pier only with water at the right height.
check("no pier without water", result.sites.town.pier == false)
local cleared = realm.clear()
check("clear", cleared.ok and cleared.plantsReturned == 2 and cleared.plantsLost == 0, cleared.plantsReturned)
check("clear leaves nothing", workspace:FindFirstChild("VierReiche_Reiche") == nil)
check("clear empties the plant store", storage:FindFirstChild("VR_RealmMoved") == nil)
for _, plant in standing do
	check("plant is back", plant.Parent == sector)
end
local home = { town = { x = t.x, z = t.z, yaw = 0 } }
lake = { z = t.z + 54, y = 21 }
local shore = realm.build("town", home)
check("pier at a fitting shore", shore.ok and shore.sites.town.pier == true, shore.error)
realm.clear("town")
lake = { z = t.z + 54, y = 17 }
shore = realm.build("town", home)
check("pier with steps", shore.ok and shore.sites.town.pier == true, shore.error)
realm.clear("town")
lake = { z = t.z + 54, y = 10 }
check("no pier and no ramp at low water", realm.build("town", home).ok == false)

for which, row in result.sites do
	print(
		string.format(
			"%s: x %d z %d y %.1f yaw %d, %d parts, %d meshes, %d lights, %d guards, %d chests",
			which,
			row.x,
			row.z,
			row.y,
			row.yaw,
			row.parts,
			row.meshes,
			row.lights,
			row.guards,
			row.chests
		)
	)
end
check(
	"guards are counted",
	spawnPoints == result.sites.town.guards + result.sites.fortress.guards,
	spawnPoints
)
finish()
