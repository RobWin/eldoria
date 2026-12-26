-- Run: lune run tests/studio-tools/dwarfhalls.test.luau
-- Dry run of tools/studio/vr_dwarfhalls.luau against the fortress that vr_strongholds.luau really builds and a kit library
-- made from the manifest. No Studio: looks, light, walking and the runtime chests are not covered.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("dwarfhalls")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum

local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace
roblox.implementMethod("WorldRoot", "Raycast", function(_, from)
	return { Position = Vector3.new(from.X, -6, from.Z), Material = Enum.Material.Grass }
end)
roblox.implementMethod("RunService", "IsRunning", function()
	return false
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)

local function load(path: string, patch: ((string) -> string)?): any
	local source = fs.readFile(path)
	return luau.load(if patch then patch(source) else source, {
		debugName = path,
		environment = {
			game = place,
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

local strongholds = load("tools/studio/vr_strongholds.luau", function(source)
	source =
		string.gsub(source, 'game:GetService%("CollectionService"%):AddTag%(part, tag%)', "part:AddTag(tag)")
	source = string.gsub(
		source,
		"return M%s*$",
		"M.sink, M.construct, M.encode = newSink, construct, encodeSite\nreturn M"
	)
	return source
end)
local halls = load("tools/studio/vr_dwarfhalls.luau")

check("build needs the fortress", halls.build().ok == false)
local fortress = Instance.new("Folder")
fortress.Name = "VierReiche_Festung"
fortress.Parent = workspace
local site = { x = 1300, y = 8, z = -4400, yaw = 315 }
fortress:SetAttribute("Site_Nachtstollen", strongholds.encode(site))
strongholds.construct(strongholds.sink(fortress, false), { id = "Nachtstollen", site = site })
local F = CFrame.new(site.x, site.y, site.z) * CFrame.Angles(0, math.rad(site.yaw), 0)
check("build needs the kit library", halls.build().ok == false)

-- Kit library as KitPlace.prepare() leaves it (unturned meshes).
local lib = Instance.new("Folder")
lib.Name = "VR_KitLib"
for _, bundle in load("tools/studio/vr_kit_manifest.luau").bundles do
	for _, mesh in if bundle.kit == "dwarf" then bundle.meshes else {} do
		local model = lib:FindFirstChild(mesh.module)
		if model == nil then
			model = Instance.new("Model")
			model.Name = mesh.module
			model.Parent = lib
		end
		local part = Instance.new("MeshPart")
		part.Name = mesh.name
		part.Size = Vector3.new(table.unpack(mesh.size))
		part.CFrame =
			CFrame.new(Vector3.new(table.unpack(mesh.center)) - Vector3.new(table.unpack(mesh.pivot)))
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Parent = model
	end
end
lib.Parent = storage

local before = {}
for _, inst in fortress:GetDescendants() do
	if inst:IsA("BasePart") then
		before[inst] = inst.Transparency
	elseif inst:IsA("Light") then
		before[inst] = inst.Enabled
	end
end
local fortressCount = #fortress:GetDescendants()

local plan = halls.plan()
check("plan", plan.ok, plan.error)
check("plan writes nothing", workspace:FindFirstChild("VierReiche_Hallen") == nil)
local result = halls.build()
check("build", result.ok, result.error)
if not result.ok then
	finish()
	return
end
check("plan and build agree", plan.meshes == result.meshes and plan.parts == result.parts)
check("second build is refused", halls.build().ok == false)
check("light budget", result.lights <= 48 and result.shadowLights <= 4, result.lights)

-- Local box of a part: x, y, d.
local function extent(part: any)
	local cf = F:Inverse() * part.CFrame
	local r, u, l, s = cf.RightVector, cf.UpVector, cf.LookVector, part.Size
	local function half(axis: string): number
		return (math.abs(r[axis]) * s.X + math.abs(u[axis]) * s.Y + math.abs(l[axis]) * s.Z) / 2
	end
	local p, hx, hy, hz = cf.Position, half("X"), half("Y"), half("Z")
	return {
		x0 = p.X - hx,
		x1 = p.X + hx,
		y0 = p.Y - hy,
		y1 = p.Y + hy,
		d0 = -p.Z - hz,
		d1 = -p.Z + hz,
	}
end
local EPS = 0.02
local function overlaps(a: any, b: any): boolean
	return a.x0 < b.x1 - EPS and a.x1 > b.x0 + EPS and a.d0 < b.d1 - EPS and a.d1 > b.d0 + EPS
end

local out = workspace:FindFirstChild("VierReiche_Hallen")
local solids, badMesh = {}, nil
for _, part in out:GetDescendants() do
	if part.ClassName == "MeshPart" then
		if part.CanCollide or part.CanQuery or not part.Anchored then
			badMesh = part.Name
		end
	elseif part:IsA("BasePart") and part.CanCollide then
		table.insert(solids, { box = extent(part), group = part.Parent.Name })
	end
end
check("kit meshes are visual only", badMesh == nil, badMesh)

-- Zones that must stay free of new collision and of house footprints.
local zones = {}
local function zone(name: string, x0: number, x1: number, d0: number, d1: number)
	table.insert(zones, { name = name, x0 = x0, x1 = x1, d0 = d0, d1 = d1 })
end
for _, side in { -1, 1 } do
	local function mirrored(name: string, a: number, b: number, d0: number, d1: number)
		zone(name, math.min(side * a, side * b), math.max(side * a, side * b), d0, d1)
	end
	for _, d in { 184, 199, 221, 236, 270, 285, 307, 322 } do
		mirrored("pillar", 44, 56, d - 6, d + 6) -- the kit base is 12 wide
	end
	mirrored("side door", 54, 90, 205, 215)
	mirrored("side door", 54, 90, 291, 301)
	mirrored("spawn point", 56, 68, 220, 232)
	mirrored("spawn point", 56, 68, 274, 286)
end
zone("lava walkway", 65, 77, 240, 264)

local layout = halls.layout()
local clash = nil
for _, house in layout.houses do
	for _, area in zones do
		if overlaps(house, area) then
			clash = house.id .. " in " .. area.name
		end
	end
	if house.x0 < -75 or house.x1 > 75 or house.d0 < 178 or house.d1 > 328 then
		clash = house.id .. " leaves the hall"
	end
	-- The room as the solid parts leave it: from the middle to the first wall, and up to the roof.
	local mx, md = (house.x0 + house.x1) / 2, (house.d0 + house.d1) / 2
	local function free(dx: number, dd: number, dy: number, d: number, y: number): number
		for t = 0, 40, 0.1 do
			local x, dHere, yHere = mx + dx * t, d + dd * t, y + dy * t
			for _, solid in solids do
				local b = solid.box
				if
					solid.group == house.id
					and x > b.x0
					and x < b.x1
					and dHere > b.d0
					and dHere < b.d1
					and yHere > b.y0
					and yHere < b.y1
				then
					return t
				end
			end
		end
		return 40
	end
	local width = free(1, 0, 0, md, 12) + free(-1, 0, 0, md, 12)
	local depth = free(0, 1, 0, md, 12) + free(0, -1, 0, md, 12)
	local height = 12 + free(0, 0, 1, md, 12)
	-- The chimney takes 1.4 of the depth above the hearth.
	check(
		house.id .. " has room for the camera",
		width >= 15.4 and depth >= 20 and height >= 15.9,
		string.format("%.1f x %.1f x %.1f", width, depth, height)
	)
	check(house.id .. " has a wide door", house.doorWidth >= 8 and house.doorHeight >= 11)
end
check("house footprints keep every clearance", #layout.houses == 4 and clash == nil, clash)
for _, solid in solids do
	for _, area in zones do
		if solid.box.y0 < 8 and overlaps(solid.box, area) then
			clash = solid.group .. " in " .. area.name
		end
	end
end
check("new collision keeps every clearance", clash == nil, clash)

-- Walk line: 8 wide and 11 high through each house door, from the court to four studs behind the leaves.
local blocked = nil
for _, house in layout.houses do
	local middle = (house.x0 + house.x1) / 2
	local into = if house.door == house.d0 then 1 else -1
	local a, b = house.door - into * 4, house.door + into * 6
	local lane = { x0 = middle - 4, x1 = middle + 4, d0 = math.min(a, b), d1 = math.max(a, b) }
	for _, solid in solids do
		if solid.box.y0 < 11 and overlaps(solid.box, lane) then
			blocked = house.id .. " " .. solid.group
		end
	end
end
check("house doors are open", blocked == nil, blocked)

-- Guards and chests: new sites, known guard ids, free floor.
local camps, spawns, chests, oldSpots, newSpots = {}, 0, 0, {}, {}
for _, root in { fortress, out } do
	for _, inst in root:GetDescendants() do
		if string.sub(inst.Name, 1, 10) == "EnemyCamp_" then
			local id = inst:GetAttribute("GuardSite")
			check("camp id is unique: " .. id, camps[id] == nil)
			camps[id] = root
		elseif inst.Name == "SpawnPoint" then
			table.insert(if root == out then newSpots else oldSpots, { box = extent(inst), pad = 1 })
			spawns += if root == out then 1 else 0
		end
	end
end
local orphan = nil
for _, inst in out:GetDescendants() do
	local id = inst:GetAttribute("GuardSite")
	if id ~= nil and camps[id] == nil then
		orphan = id
	end
	if string.sub(inst.Name, 1, 14) == "LootContainer_" then
		chests += 1
		check(
			"chest is authored and tagged",
			inst:GetAttribute("Authored") == true and inst:HasTag("LootContainer")
		)
		table.insert(newSpots, { box = extent(inst), pad = 1.4 })
	end
end
check("every GuardSite names a camp", orphan == nil, orphan)
check("at most five extra guards", spawns == result.guards and spawns <= 5 and spawns > 0, spawns)
check("two chests", chests == 2 and result.chests == 2, chests)
local standing = {}
for _, part in fortress:GetDescendants() do
	if part:IsA("BasePart") and part.CanCollide then
		table.insert(standing, { box = extent(part), group = part.Parent.Name })
	end
end
local stuck = nil
for index, list in { oldSpots, newSpots } do
	for _, spot in list do
		local b, pad = spot.box, spot.pad
		local area = { x0 = b.x0 - pad, x1 = b.x1 + pad, d0 = b.d0 - pad, d1 = b.d1 + pad }
		for _, set in if index == 1 then { solids } else { solids, standing } do
			for _, solid in set do
				if solid.box.y0 < b.y0 + 5 and solid.box.y1 > b.y0 + 0.2 and overlaps(solid.box, area) then
					stuck = string.format("%s at %.0f, %.0f", solid.group, b.x0 + 1, b.d0 + 1)
				end
			end
		end
	end
end
check("guards and chests stand free", stuck == nil, stuck)

-- Hidden: only replaced parts in the *_Ausbau folders; the shells that stop the camera stay opaque.
local hidden, wrong, uncovered = 0, nil, nil
local meshes = {}
for _, part in out:GetDescendants() do
	if part.ClassName == "MeshPart" then
		table.insert(meshes, extent(part))
	end
end
for inst, old in before do
	if inst:IsA("BasePart") and inst.Transparency ~= old then
		hidden += 1
		if string.sub(inst.Parent.Name, -7) ~= "_Ausbau" then
			wrong = inst.Parent.Name
		end
		if inst.Material ~= Enum.Material.Neon then -- the light shafts go without a mesh
			local b = extent(inst)
			local x, y, d, found = (b.x0 + b.x1) / 2, (b.y0 + b.y1) / 2, (b.d0 + b.d1) / 2, false
			for _, m in meshes do
				found = found
					or (
						x > m.x0
						and x < m.x1
						and y > m.y0 - 1
						and y < m.y1 + 1
						and d > m.d0 - 1
						and d < m.d1 + 1
					)
			end
			if not found then
				uncovered = string.format("%s %.0f, %.0f, %.0f", inst.Parent.Name, x, y, d)
			end
		end
	end
end
check("only furnishing is hidden", wrong == nil and hidden > 200, wrong or hidden)
check("every hidden solid has a mesh in its place", uncovered == nil, uncovered)
local thin = nil
for _, name in
	{ "Torhalle", "GrosseHalle", "Thronsaal", "Schmiede", "Ruestkammer", "Gruft", "Archiv", "Quartier" }
do
	for _, part in fortress:FindFirstChild(name):GetChildren() do
		if part.Transparency >= 0.25 or not part.CanCollide then
			thin = name
		end
	end
end
check("walls and ceilings stay opaque and solid", thin == nil, thin)
local pale = nil
for _, part in fortress:FindFirstChild("GrosseHalle_Ausbau"):GetChildren() do
	local see = part.Transparency
	if part:IsA("BasePart") and see > 0 and see < 1 then
		pale = part.Name
	end
end
check("no translucent shaft is left", pale == nil, pale)

-- clear() brings back the old state and leaves nothing.
local foreign = Instance.new("Part")
foreign:SetAttribute("KitPrevTransparency", 0)
foreign.Transparency = 1
foreign.Parent = fortress
local cleared = halls.clear()
check("clear", cleared.ok and workspace:FindFirstChild("VierReiche_Hallen") == nil, cleared.error)
local broken = nil
for inst, old in before do
	local now = if inst:IsA("BasePart") then inst.Transparency else inst.Enabled
	if
		now ~= old
		or next(inst:GetAttributes()) ~= nil
			and string.find(tostring(next(inst:GetAttributes())), "^Hallen")
	then
		broken = inst.Parent.Name
	end
end
check("clear restores parts and lights", broken == nil and cleared.restoredParts == hidden, broken)
check(
	"clear ignores the marks of other tools",
	foreign.Transparency == 1 and foreign:GetAttribute("KitPrevTransparency") == 0
)
foreign.Parent = nil
check("fortress has the same instances", #fortress:GetDescendants() == fortressCount)
local again = halls.build()
check("build after clear is the same", again.ok and again.meshes == result.meshes, again.error)

print(
	string.format(
		"%d placements, %d meshes, %d parts, %d lights (%d with shadows), %d hidden, %d dimmed, %d guards, %d chests",
		result.placements,
		result.meshes,
		result.parts,
		result.lights,
		result.shadowLights,
		result.hiddenParts,
		result.dimmedLights,
		result.guards,
		result.chests
	)
)
finish()
