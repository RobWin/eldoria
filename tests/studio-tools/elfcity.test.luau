-- Run: lune run tests/studio-tools/elfcity.test.luau
-- Dry run of tools/studio/vr_elfcity.luau: the plan (graph, spans, headroom, walkability, budget) and a real build next
-- to the parts that vr_strongholds.luau and vr_kitplace.luau create, with a flat terrain stub. No Studio: the look of
-- the meshes, physics, streaming and the enemy movement are not covered.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Support = require("./support")
local check, finish = Support.runner("elfcity")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local GROUND = 6

local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace
roblox.implementMethod("WorldRoot", "Raycast", function(_, from)
	return { Position = Vector3.new(from.X, GROUND, from.Z), Material = Enum.Material.Grass }
end)
roblox.implementMethod("RunService", "IsRunning", function()
	return false
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)
roblox.implementMethod("CollectionService", "GetTagged", function(_, tag)
	local out = {}
	for _, inst in workspace:GetDescendants() do
		if inst:HasTag(tag) then
			table.insert(out, inst)
		end
	end
	return out
end)
roblox.implementMethod("PVInstance", "GetPivot", function(self)
	return self.CFrame
end)

-- The place list of the game, as the builders read it.
local shared = Instance.new("Folder")
shared.Name = "Eldoria"
shared.Parent = place:GetService("ReplicatedStorage")
local navModule = Instance.new("ModuleScript")
navModule.Name = "NavRealmData"
navModule.Parent = shared
local nav = luau.load(fs.readFile("src/shared/Eldoria/NavRealmData.luau"), { debugName = "NavRealmData" })()

local function load(path: string, patch: ((string) -> string)?): any
	local source = fs.readFile(path)
	-- Lune has the tag methods of Instance, but CollectionService:AddTag would tag the service itself.
	source =
		string.gsub(source, 'game:GetService%("CollectionService"%):AddTag%(part, tag%)', "part:AddTag(tag)")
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
			require = function()
				return nav
			end,
		},
		injectGlobals = true,
	})()
end

local city = load("tools/studio/vr_elfcity.luau", function(source)
	return (string.gsub(source, "return M%s*$", "M.triangles = TRIANGLES\nreturn M"))
end)
local plan = city.plan()
check("plan", plan.ok, plan.error)

-- ---------------------------------------------------------------------------------------------- numbers

local wrong = nil
for id, text in city.triangles do
	local spec = serde.decode("json", fs.readFile("assets/specs/env-elfkit-" .. id .. ".json"))
	local expected = {}
	for _, mesh in spec.modules do
		expected[string.gsub(mesh.name, " ", "_")] = mesh.triangles
	end
	for name, count in string.gmatch(text, "([%w_]+)=(%d+)") do
		if expected[name] ~= tonumber(count) then
			wrong = id .. "." .. name
		end
		expected[name] = nil
	end
	wrong = if next(expected) then id .. " misses " .. next(expected) else wrong
end
check("triangle counts match assets/specs", wrong == nil, wrong)
check("triangle budget", plan.counts.triangles <= 3000000, plan.counts.triangles)

local trees, kinds = {}, {}
for _, tree in plan.trees do
	trees[tree.id] = tree
	kinds[tree.kind] = (kinds[tree.kind] or 0) + 1
end
check(
	"37 trees",
	#plan.trees == 37 and kinds.great == 1 and kinds.inner == 8 and kinds.middle == 14 and kinds.outer == 14
)

wrong = nil
for _, bridge in plan.bridges do
	local a, b = trees[bridge.a], trees[bridge.b]
	local free = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) - a.outer - b.outer + 2
	if math.abs(free - 60 * bridge.spans) > 0.01 or a.decks[bridge.level].y ~= b.decks[bridge.level].y then
		wrong = bridge.id
	end
end
check("bridges are level and whole spans", wrong == nil, wrong)

-- Graph: from the ground by stairs and bridges to every deck.
local links = {}
local function link(a: string, b: string)
	links[a], links[b] = links[a] or {}, links[b] or {}
	table.insert(links[a], b)
	table.insert(links[b], a)
end
local groundStairs = 0
for _, tree in plan.trees do
	for _, stair in tree.stairs do
		groundStairs += if stair.from == 0 then 1 else 0
		link(if stair.from == 0 then "ground" else tree.id .. stair.from, tree.id .. stair.to)
	end
end
for _, bridge in plan.bridges do
	link(bridge.a .. bridge.level, bridge.b .. bridge.level)
end
local reached, queue = { ground = true }, { "ground" }
while #queue > 0 do
	for _, other in links[table.remove(queue)] or {} do
		if not reached[other] then
			reached[other] = true
			table.insert(queue, other)
		end
	end
end
wrong = nil
local decks = 0
for _, tree in plan.trees do
	for level in tree.decks do
		decks += 1
		wrong = if reached[tree.id .. level] then wrong else tree.id .. " level " .. level
	end
end
check("every deck is reachable from the ground", wrong == nil, wrong)
check("several stairs from the ground", groundStairs >= 5, groundStairs)

-- ---------------------------------------------------------------------------------------------- collision model

local CELL = 24
local grid = {}
local function cellKey(x: number, z: number): number
	return math.floor(x / CELL) * 100000 + math.floor(z / CELL)
end
for _, solid in plan.solids do
	solid.inverse = solid.cf:Inverse()
	solid.half = solid.size / 2
	local r, u, l = solid.cf.RightVector, solid.cf.UpVector, solid.cf.LookVector
	local at = solid.cf.Position
	local hx = math.abs(r.X) * solid.half.X + math.abs(u.X) * solid.half.Y + math.abs(l.X) * solid.half.Z + 2
	local hz = math.abs(r.Z) * solid.half.X + math.abs(u.Z) * solid.half.Y + math.abs(l.Z) * solid.half.Z + 2
	for x = math.floor((at.X - hx) / CELL), math.floor((at.X + hx) / CELL) do
		for z = math.floor((at.Z - hz) / CELL), math.floor((at.Z + hz) / CELL) do
			local key = x * 100000 + z
			grid[key] = grid[key] or {}
			table.insert(grid[key], solid)
		end
	end
end
-- The solid that contains the point, grown by pad to the sides.
local function solidAt(p: any, pad: number): any
	for _, solid in grid[cellKey(p.X, p.Z)] or {} do
		local q, h = solid.inverse * p, solid.half
		if solid.shape == "Cylinder" then
			if math.abs(q.X) <= h.X and q.Y * q.Y + q.Z * q.Z <= (h.Y + pad) ^ 2 then
				return solid
			end
		elseif math.abs(q.X) <= h.X + pad and math.abs(q.Y) <= h.Y and math.abs(q.Z) <= h.Z + pad then
			return solid
		end
	end
	return nil
end
-- Standing place: floor just below, nothing up to `height`. Returns a text when it is not.
local function blockedAt(p: any, height: number, pad: number, floor: boolean): string?
	if floor and solidAt(p - Vector3.new(0, 0.5, 0), 0) == nil then
		return "no floor"
	end
	for y = 1.4, height, 1.7 do
		local solid = solidAt(p + Vector3.new(0, y, 0), pad)
		if solid then
			return solid.owner .. "." .. solid.what .. " at height " .. y
		end
	end
	local solid = solidAt(p + Vector3.new(0, height, 0), pad)
	return if solid then solid.owner .. "." .. solid.what .. " above" else nil
end
local function direction(angle: number): any
	return Vector3.new(math.cos(math.rad(angle)), 0, math.sin(math.rad(angle)))
end
local base = plan.centre.y

wrong = nil
for _, bridge in plan.bridges do
	local along = direction(bridge.direction)
	local side = Vector3.new(-along.Z, 0, along.X)
	for t = 1, bridge.length - 1, 4 do
		local s = t % 60 / 60
		local p = Vector3.new(bridge.x, base + bridge.y - 10 * s * (1 - s), bridge.z) + along * t
		for _, off in { -4, 0, 4 } do
			local why = blockedAt(p + side * off, 10, 0, true)
			wrong = if why then bridge.id .. " at " .. t .. ": " .. why else wrong
		end
	end
end
check("bridges: 8 wide, 10 headroom, floor without holes", wrong == nil, wrong)

wrong = nil
for _, tree in plan.trees do
	for _, stair in tree.stairs do
		local from = if stair.from == 0 then 0 else plan.levels[stair.from]
		local rise, mid = plan.levels[stair.to] - from, (tree.R + tree.inner) / 2
		for step = 3, 97 do
			local share = step / 100
			for _, off in { -4, 0, 4 } do
				local p = Vector3.new(tree.x, base + from + rise * share, tree.z)
					+ direction(tree.yaw + 35 + 290 * share) * (mid + off)
				local why = blockedAt(p, 10, 0, true)
				wrong = if why
					then tree.id .. " from " .. stair.from .. " at " .. step .. " %: " .. why
					else wrong
			end
		end
	end
end
check("ramps: 8 wide, 10 headroom, floor without holes", wrong == nil, wrong)

wrong = nil
for _, path in plan.paths do
	for index = 1, #path.points - 1 do
		local p, q = path.points[index], path.points[index + 1]
		local length = math.sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2)
		for t = 0, length - (if index == #path.points - 1 then 6 else 0), 4 do
			local at = Vector3.new(p[1] + (q[1] - p[1]) * t / length, base, p[2] + (q[2] - p[2]) * t / length)
			local why = blockedAt(at, 10, 2, false)
			wrong = if why then path.id .. ": " .. why else wrong
		end
	end
end
check("ground paths are free", wrong == nil, wrong)

-- ---------------------------------------------------------------------------------------------- houses and decks

local camps, chests = {}, {}
for _, camp in plan.camps do
	camps[camp.site] = camp
end
for _, chest in plan.chests do
	chests[chest.site] = (chests[chest.site] or 0) + 1
end
local noGuard, noLoot, badDoor, crossing = nil, nil, nil, nil
local perSite = {}
for _, house in plan.houses do
	noGuard = if camps[house.site] then noGuard else house.site
	perSite[house.site] = (perSite[house.site] or 0) + 1
	if house.door.width < 8 or house.door.height < 11 then
		badDoor = house.site
	end
	if not house.root then
		-- Through the door, 12 wide and 14 high, from the walkway into the room.
		for z = 20, 4, -1 do
			for _, x in { -5.4, 0, 5.4 } do
				local why = blockedAt(
					(house.frame * CFrame.new(x, 0, z)).Position,
					if z < 9 then 12 else 14,
					0.6,
					true
				)
				badDoor = if why then house.site .. ": " .. why else badDoor
			end
		end
		-- Nothing foreign inside the walls or the roof.
		for _, solid in plan.solids do
			if (solid.cf.Position - house.frame.Position).Magnitude < 80 then
				for _, share in { -1, -0.5, 0, 0.5, 1 } do
					local s = solid.size
					local axis = if s.X >= s.Y and s.X >= s.Z
						then Vector3.xAxis * s.X
						elseif s.Y >= s.Z then Vector3.yAxis * s.Y
						else Vector3.zAxis * s.Z
					local p = house.frame:Inverse() * (solid.cf * (axis * share / 2))
					local inBase = p.Y > 0.3 and p.Y < 15.6 and math.abs(p.X) < 10.4 and math.abs(p.Z) < 9.5
					local inRoof = p.Y > 16.3 and p.Y < 44 and math.abs(p.X) < 16.5 and math.abs(p.Z) < 16.5
					local own = solid.what:find("^Haus")
						or solid.what == "Bett"
						or solid.what == "Schrank"
						or solid.what == "Regal"
					if (inBase or inRoof) and not (own and solid.owner == house.tree) then
						crossing = house.site .. ": " .. solid.owner .. "." .. solid.what
					end
				end
			end
		end
	end
end
for site, count in perSite do
	noLoot = if (chests[site] or 0) >= count then noLoot else site
end
check("every house has guards", noGuard == nil, noGuard)
check("every house has loot", noLoot == nil, noLoot)
check("every house has an open door of 8 x 11", badDoor == nil, badDoor)
check("nothing passes through a house", crossing == nil, crossing)

local short, small, hollow = nil, nil, nil
local placed = 0
for _, tree in plan.trees do
	for _, deck in tree.decks do
		short = if #deck.houses == deck.want then short else deck.id
	end
end
for _, house in plan.houses do
	if not house.root then
		placed += 1
		-- The free room, measured from the middle to the first wall or ceiling.
		local function free(axis: any, from: any): number
			for t = 0, 30, 0.1 do
				local solid = solidAt((house.frame * CFrame.new(from + axis * t)).Position, 0)
				if solid and solid.what:find("^Haus") then
					return t
				end
			end
			return 30
		end
		local middle = Vector3.new(0, 3, 0)
		local width = free(Vector3.xAxis, middle) + free(-Vector3.xAxis, middle)
		local side = Vector3.new(8, 3, 0) -- beside the door
		local depth = free(Vector3.zAxis, side) + free(-Vector3.zAxis, side)
		local height = 3 + free(Vector3.yAxis, middle)
		if width < 18.4 or depth < 16.6 or height < 15.4 then
			small = string.format("%s: %.1f x %.1f x %.1f", house.site, width, depth, height)
		end
		-- The whole frame of the kit house, posts included, stands on a floor.
		for x = -14, 14, 2 do
			for z = -10.5, 12.5, 1 do
				local at = (house.frame * CFrame.new(x, -0.5, z)).Position
				hollow = if solidAt(at, 0)
					then hollow
					else string.format("%s at %.0f, %.1f", house.site, x, z)
			end
		end
	end
end
check("all 72 houses are placed", placed == 72 and short == nil, short or placed)
check("rooms are at least 18.4 x 16.6 x 15.4", small == nil, small)
check("a floor below every house", hollow == nil, hollow)

-- Struts have no collision, but they must not be seen inside a room, a roof, a doorway or above a bridge.
local pierced = nil
for _, strut in plan.struts do
	for step = 0, 40 do
		local at = strut.a + (strut.b - strut.a) * (step / 40)
		for _, house in plan.houses do
			if not house.root and (at - house.frame.Position).Magnitude < 60 then
				local p = house.frame:Inverse() * at
				local wide, deep = math.abs(p.X), math.abs(p.Z)
				local slope = 13.1 + 31.2 * (1 - math.max(wide, 0) / 18.3) -- a gable roof, ridge along the depth
				if
					(p.Y > -0.5 and p.Y < 16.2 and wide < 14.1 and deep < 12.6)
					or (p.Y > 0 and p.Y < 14.5 and wide < 6.3 and p.Z > 0 and p.Z < 20)
					or (p.Y > 13 and p.Y < slope and deep < 18.1)
				then
					pierced = strut.owner .. " level " .. strut.level .. " in " .. house.site
				end
			end
		end
		for _, bridge in plan.bridges do
			local along = direction(bridge.direction)
			local way = at - Vector3.new(bridge.x, base + bridge.y, bridge.z)
			local t, off = way:Dot(along), math.abs(way.X * along.Z - way.Z * along.X)
			if t > 0 and t < bridge.length and off < 5.5 and way.Y > -2.5 and way.Y < 10 then
				pierced = strut.owner .. " level " .. strut.level .. " in " .. bridge.id
			end
		end
	end
end
check("struts cross no house, door or bridge", pierced == nil, pierced)

-- Flood fill per deck: bridge heads, ramps, houses, guards and chests are one connected walkway.
wrong = nil
local leak = nil
local STEP = 2
for _, tree in plan.trees do
	for level, deck in tree.decks do
		local y, state = base + deck.y, {}
		local function free(ix: number, iz: number): boolean
			local key = ix * 1000 + iz
			if state[key] == nil then
				local p = Vector3.new(tree.x + ix * STEP, y, tree.z + iz * STEP)
				state[key] = solidAt(p - Vector3.new(0, 0.6, 0), 0) ~= nil
					and solidAt(p + Vector3.new(0, 2, 0), 1.2) == nil
					and solidAt(p + Vector3.new(0, 5, 0), 1.2) == nil
			end
			return state[key]
		end
		-- Cells beyond the edge count only at the houses that reach over it.
		local function atHouse(x: number, z: number, wide: number, back: number): boolean
			for _, house in plan.houses do
				if house.site == deck.id then
					local p = house.frame:Inverse()
						* Vector3.new(tree.x + x * STEP, house.frame.Position.Y, tree.z + z * STEP)
					if math.abs(p.X) < wide and p.Z > -back and p.Z < 13 then
						return true
					end
				end
			end
			return false
		end
		local goals = {}
		local function goal(name: string, p: any)
			table.insert(goals, { name = name, x = p.X, z = p.Z })
		end
		local here = Vector3.new(tree.x, 0, tree.z)
		for _, bridge in deck.bridges do
			goal("bridge", here + direction(bridge) * (tree.outer - 3))
		end
		for _, stair in tree.stairs do
			if stair.to == level then
				goal("ramp end", here + direction(tree.yaw + 333) * ((tree.R + tree.inner) / 2))
			elseif stair.from == level then
				goal("ramp start", here + direction(tree.yaw + 27) * ((tree.R + tree.inner) / 2))
			end
		end
		for _, house in plan.houses do
			if house.site == deck.id then
				goal("house", (house.frame * CFrame.new(-1, 0, 1)).Position)
			end
		end
		for _, chest in plan.chests do
			if chest.site == deck.id then
				goal("chest", chest.at)
			end
		end
		for _, point in if camps[deck.id] then camps[deck.id].points else {} do
			goal("guard", point)
		end
		local first = goals[1]
		local sx, sz = math.round((first.x - tree.x) / STEP), math.round((first.z - tree.z) / STEP)
		local seen, open = { [sx * 1000 + sz] = true }, { { sx, sz } }
		while #open > 0 do
			local at = table.remove(open) :: any
			for _, by in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local x, z = at[1] + by[1], at[2] + by[2]
				local inside = x * x + z * z <= (tree.outer / STEP) ^ 2
				if (inside or atHouse(x, z, 15, 12)) and not seen[x * 1000 + z] and free(x, z) then
					if not inside and not atHouse(x, z, 10.5, 9.6) then
						leak = deck.id
					end
					seen[x * 1000 + z] = true
					table.insert(open, { x, z })
				end
			end
		end
		for _, entry in goals do
			local ok = false
			for x = -1, 1 do
				for z = -1, 1 do
					local ix = math.round((entry.x - tree.x) / STEP) + x
					local iz = math.round((entry.z - tree.z) / STEP) + z
					ok = ok or seen[ix * 1000 + iz] == true
				end
			end
			wrong = if ok then wrong else deck.id .. " " .. entry.name
		end
	end
end
check("each deck is one connected walkway", wrong == nil, wrong)
check("nobody gets past the railing beside a house", leak == nil, leak)

-- Loot chests need a free box; the game tests 4.7 x 3.3 x 3.2 in world axes.
wrong = nil
for _, chest in plan.chests do
	for _, x in { -2.3, 0, 2.3 } do
		for _, z in { -1.5, 0, 1.5 } do
			local solid = solidAt(chest.at + Vector3.new(x, 1.5, z), 0)
			wrong = if solid then chest.site .. ": " .. solid.what else wrong
		end
	end
end
check("chests stand free", wrong == nil, wrong)
wrong = nil
for _, camp in plan.camps do
	wrong = if #camp.points >= 1 and #camp.points <= 5 then wrong else camp.site
end
check("camps have 1 to 5 guards", wrong == nil, wrong)
local tiers = { 0, 0, 0 }
for _, tree in plan.trees do
	for level, deck in tree.decks do
		if tree.kind == "great" then
			tiers[level] = chests[deck.id] * 100 + #camps[deck.id].points
		end
	end
end
check(
	"the top deck has the most loot and guards",
	tiers[3] > tiers[1] and #camps.Elfenstadt_Mitte_E3.points == 5
)

-- ---------------------------------------------------------------------------------------------- real build

local manifest = load("tools/studio/vr_kit_manifest.luau")
local strongholds = load("tools/studio/vr_strongholds.luau", function(source)
	return (
		string.gsub(
			source,
			"return M%s*$",
			"M.sink, M.construct, M.encode = newSink, construct, encodeSite\nreturn M"
		)
	)
end)
local kit = load("tools/studio/vr_kitplace.luau")
for _, bundle in manifest.bundles do
	local name = ({ elf = "KitElf1", dwarf = "KitDwarf1", peak = "KitPeak1" })[bundle.kit]
	if name then
		local model = Instance.new("Model")
		model.Name = name
		for _, list in { bundle.markers, bundle.meshes } do
			for _, mesh in list do
				local part = Instance.new("MeshPart")
				part.Name = mesh.name
				part.Size = Vector3.new(table.unpack(mesh.size))
				part.CFrame = CFrame.new(Vector3.new(table.unpack(mesh.center)))
				part.Parent = model
			end
		end
		model.Parent = storage
	end
end
local places = Instance.new("Folder")
places.Name = "VierReiche"
places.Parent = workspace
local elves = Instance.new("Folder")
elves.Name = "VierReiche_Baumhaeuser"
elves.Parent = workspace
for id, entry in
	{
		Goldlaubkron = { centre = { main = true }, site = { x = -5920, y = 6.2, z = -1960, yaw = 135 } },
		Silberrast = { centre = {}, site = { x = -4360, y = 6.2, z = 740, yaw = 100 } },
	}
do
	elves:SetAttribute("Site_" .. id, strongholds.encode(entry.site))
	strongholds.construct(
		strongholds.sink(elves, false),
		{ id = id, site = entry.site, centre = entry.centre }
	)
end
local nature = Instance.new("Folder")
nature.Name = "VierReiche_Natur"
nature.Parent = workspace
local wood = Instance.new("Folder")
wood.Name = "elves"
wood.Parent = nature
local function plant(name: string, x: number, z: number, height: number)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = Vector3.new(6, height, 6)
	part.CFrame = CFrame.new(x, GROUND + height / 2, z)
	part.Parent = wood
end
plant("tall_inside", -5920 + 280, -1960, 40)
plant("low_between", -5920 + 150, -1960 + 45, 4)
plant("low_on_trunk", -5920 + 10, -1960, 4)
plant("tall_outside", -5920 + 700, -1960, 40)

check("build needs the kit library", city.build().ok == false)
check("prepare", kit.prepare(manifest).ok)
check("old kit visuals", kit.build("elves").ok)

local function snapshot(): { [string]: number }
	local out = {}
	for _, root in { elves, nature, workspace:FindFirstChild("VierReiche_KitVisuals") } do
		for _, inst in root:GetDescendants() do
			local key = inst:GetFullName()
				.. (if inst:IsA("BasePart") then tostring(inst.Transparency) else "")
			out[key] = (out[key] or 0) + 1
		end
	end
	return out
end
local before = snapshot()

-- An obstacle refuses the build and changes nothing.
local start = Instance.new("Part")
start.CFrame = CFrame.new(-5920 + 650, 8, -1960)
start:AddTag("RunStart")
start.Parent = workspace
local refused = city.build()
check(
	"a start point too near refuses",
	not refused.ok and refused.error:find("RunStart") ~= nil,
	refused.error
)
start.Parent = nil
check("a refused build moves nothing", storage:FindFirstChild("VierReiche_Elfenstadt_Ablage") == nil)

local result = city.build()
check("build", result.ok, result.error)
local out = workspace:FindFirstChild("VierReiche_Elfenstadt")
if result.ok then
	check("build and plan have the same counts", result.counts.triangles == plan.counts.triangles)
	check("second build is refused", city.build().ok == false)
	local visuals, solidWalls, shadows, far = 0, 0, 0, 0
	for _, part in out:GetDescendants() do
		if part:IsA("MeshPart") then
			visuals += if part.CanCollide or part.CanQuery or part.CanTouch or not part.Anchored then 1 else 0
			shadows += if part.Name:find("leaves") and part.CastShadow then 1 else 0
			far = math.max(far, part.Size.X, part.Size.Y, part.Size.Z)
		elseif part.Name == "Hauswand" and not (part.CanCollide and part.Transparency == 0) then
			solidWalls += 1
		end
	end
	check("kit meshes are only visual", visuals == 0, visuals)
	check("leaves cast no shadow", shadows == 0, shadows)
	check("house walls are solid and opaque", solidWalls == 0, solidWalls)
	check("mesh size limit", far <= 2048, far)
	check("one model per tree", out:FindFirstChild("Elfenstadt_Mitte").ClassName == "Model")
	check("the old settlement is away", elves:FindFirstChild("Goldlaubkron_Stamm") == nil)
	check("the other settlement stays", elves:FindFirstChild("Silberrast_Stamm") ~= nil)
	check("tall plant inside is away", wood:FindFirstChild("tall_inside") == nil)
	check("low plant below a trunk is away", wood:FindFirstChild("low_on_trunk") == nil)
	check("low plant between the trees stays", wood:FindFirstChild("low_between") ~= nil)
	check("plant outside stays", wood:FindFirstChild("tall_outside") ~= nil)

	-- Leaves of all trees against the walkways below the roofs: rough test with 80 % of the leaf boxes.
	local leaves = 0
	for _, part in out:GetDescendants() do
		if part:IsA("MeshPart") and part.Name:find("leaves") then
			local inverse, half = part.CFrame:Inverse(), part.Size * 0.4
			for _, house in plan.houses do
				for _, y in { 6, 24, 41 } do
					local p = inverse * (house.frame * CFrame.new(0, y, 0)).Position
					if
						not house.root
						and math.abs(p.X) < half.X
						and math.abs(p.Y) < half.Y
						and math.abs(p.Z) < half.Z
					then
						leaves += 1
					end
				end
			end
		end
	end
	check("no canopy hangs into a house", leaves == 0, leaves)

	-- A re-run of the older builders leaves the old site empty.
	check("old kit visuals cleared", kit.clear("elves").ok)
	check("old parts cleared", strongholds.clear("elves").ok)
	local again = strongholds.preview("elves")
	local skipped = false
	for _, entry in again.skipped or {} do
		skipped = skipped or entry.id == "Goldlaubkron"
	end
	check("vr_strongholds skips the old site", again.ok and skipped, again.error)
	strongholds.construct(
		strongholds.sink(elves, false),
		{ id = "Silberrast", site = { x = -4360, y = 6.2, z = 740, yaw = 100 }, centre = {} }
	)
	local dressed = kit.build("elves")
	check("vr_kitplace skips the old site", dressed.ok and #dressed.regions.elves.details.skippedSites == 5)
end

local cleared = city.clear()
check("clear", cleared.ok and workspace:FindFirstChild("VierReiche_Elfenstadt") == nil, cleared.error)
check("nothing is left in the stash", storage:FindFirstChild("VierReiche_Elfenstadt_Ablage") == nil)
check("the stored site is back", type(elves:GetAttribute("Site_Goldlaubkron")) == "string")
local lost = nil
local after = snapshot()
for key, count in before do
	lost = if after[key] == count then lost else key
end
for key in after do
	lost = if before[key] then lost else key
end
check("clear restores everything", lost == nil, lost)

local counts = plan.counts
print(
	string.format(
		"%d trees, %d decks, %d bridges, %d ground stairs, %d houses, %d camps, %d guards, %d chests",
		#plan.trees,
		decks,
		#plan.bridges,
		groundStairs,
		counts.houses,
		counts.camps,
		counts.guards,
		counts.chests
	)
)
print(
	string.format(
		"%d triangles of 3000000, %d parts, %d meshes, %d lights",
		counts.triangles,
		counts.parts,
		counts.meshes,
		counts.lights
	)
)
finish()
