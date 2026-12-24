-- Run: lune run tests/studio-tools/dwarfcity.test.luau
-- Builds the real parts of tools/studio/vr_dwarfcity.luau over stub terrain and walks through them on a 2-stud grid.
-- No Studio: engine physics, real voxels, meshes, lighting, streaming and pathfinding are not covered.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Support = require("./support")
local check, finish = Support.runner("dwarfcity")

local CFrame, Vector3, Instance, Enum = roblox.CFrame, roblox.Vector3, roblox.Instance, roblox.Enum
local SITE = { x = 1300, y = 150, z = -4400, yaw = 315 }
local F = CFrame.new(SITE.x, SITE.y, SITE.z) * CFrame.Angles(0, math.rad(SITE.yaw), 0)
local inverse = F:Inverse()

-- World
local place = Instance.new("DataModel")
local workspace = place:GetService("Workspace")
local storage = place:GetService("ServerStorage")
Instance.new("Terrain").Parent = workspace
local surface: (number, number) -> number?
workspace.FallenPartsDestroyHeight = -500
roblox.implementMethod("WorldRoot", "Raycast", function(_, from)
	local p = inverse * Vector3.new(from.X, SITE.y, from.Z)
	local y = surface(p.X, -p.Z)
	return y and { Position = Vector3.new(from.X, SITE.y + y, from.Z) }
end)
local function mountain(_, d: number): number?
	return if d < -60 then -14 else 20
end
surface = mountain

local log = { copy = {}, paste = {}, fill = {} }
local copyFails = false
roblox.implementMethod("Terrain", "FillBlock", function(_, frame, size)
	table.insert(log.fill, { frame = frame, size = size, copies = #log.copy })
end)
roblox.implementMethod("Terrain", "CopyRegion", function(_, region)
	assert(not copyFails, "no memory")
	table.insert(log.copy, region)
	local saved = Instance.new("Folder") -- Lune cannot read SizeInCells of a real TerrainRegion
	saved:SetAttribute("Size", region.Max - region.Min + Vector3.one)
	return saved
end)
roblox.implementProperty("Folder", "SizeInCells", function(self)
	return self:GetAttribute("Size")
end, function() end)
roblox.implementMethod("Terrain", "PasteRegion", function(_, _, corner)
	table.insert(log.paste, corner)
end)
roblox.implementMethod("RunService", "IsRunning", function()
	return false
end)
roblox.implementMethod("Instance", "Destroy", function(self)
	self.Parent = nil
end)

local city = luau.load(fs.readFile("tools/studio/vr_dwarfcity.luau"), {
	debugName = "vr_dwarfcity",
	environment = {
		game = place,
		workspace = workspace,
		Instance = Instance,
		CFrame = CFrame,
		Vector3 = Vector3,
		Vector3int16 = Vector3,
		Region3int16 = {
			new = function(a, b)
				return { Min = a, Max = b }
			end,
		},
		Color3 = roblox.Color3,
		Enum = Enum,
		RaycastParams = {
			new = function()
				return {}
			end,
		},
		task = { wait = function() end },
		print = print,
	},
	injectGlobals = true,
})()

-- Refusals: no site, no kit; nothing may be written.
local function refused(name: string, word: string)
	local result = city.build()
	check(name, result.ok == false and string.find(result.error, word, 1, true) ~= nil, result.error)
	check(
		name .. " writes nothing",
		workspace:FindFirstChild("VierReiche_Karsgrund") == nil and #log.fill == 0
	)
end
refused("site is required", "Site_Nachtstollen")
local fortress = Instance.new("Folder")
fortress.Name = "VierReiche_Festung"
fortress.Parent = workspace
fortress:SetAttribute(
	"Site_Nachtstollen",
	string.format("%.3f,%.3f,%.3f,%.3f", SITE.x, SITE.y, SITE.z, SITE.yaw)
)
refused("kit is required", "prepare()")

-- Kit library made from the manifest, as vr_kitplace.prepare does it (its meshes are not turned here).
local manifest = luau.load(fs.readFile("tools/studio/vr_kit_manifest.luau"), { injectGlobals = true })()
local lib = Instance.new("Folder")
lib.Name = "VR_KitLib"
lib.Parent = storage
for _, bundle in manifest.bundles do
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
		part.Parent = model
	end
end

-- Other terrain: lower ceiling, shifted or smaller city, or a refusal.
surface = function(_, d)
	return if d < -60 then -14 else -70
end
local low = city.plan()
check("a low mountain pushes the city down", low.ok and low.top <= SITE.y - 90 and low.cover >= 20, low.error)
surface = function(x, d)
	return if x > 340 then -330 else mountain(x, d)
end
local small = city.plan()
check(
	"a valley shrinks or shifts the city",
	small.ok and (small.size.x < 688 or small.shift.x ~= 0),
	small.error
)
surface = function(x, d)
	return if d > 100 then -400 else mountain(x, d)
end
refused("no rock, no city", "no usable place")
surface = mountain
workspace.FallenPartsDestroyHeight = -150
refused("the void stays away", "FallenPartsDestroyHeight")
workspace.FallenPartsDestroyHeight = -500
copyFails = true
refused("terrain must be recorded first", "recorded")
copyFails = false

local plan = city.plan()
check("plan", plan.ok, plan.error)
local built = city.build()
check("build", built.ok, built.error)
if not built.ok then
	finish()
end
check("second build is refused", city.build().ok == false)
check("full size", built.size.x == 688 and built.size.d == 496, built.size.x .. "x" .. built.size.d)
check("top below y 90 and below the fortress", built.top <= 90 and built.top <= SITE.y - 59, built.top)
check("lowest floor above the void", built.lowest > -450, built.lowest)
check("rock cover", built.cover >= 20, built.cover)
check("many houses", built.houses >= 30, built.houses)

-- Real counts against the report and the caps.
local root = workspace:FindFirstChild("VierReiche_Karsgrund")
local parts, meshes, lights, shadows, loose = {}, 0, 0, 0, nil
local camps, chests = {}, {}
for _, inst in root:GetDescendants() do
	if inst.ClassName == "MeshPart" then
		meshes += 1
		if inst.CanCollide or inst.CanQuery then
			loose = inst.Name
		end
	elseif inst.ClassName == "PointLight" then
		lights += 1
		shadows += if inst.Shadows then 1 else 0
	elseif inst:IsA("BasePart") then
		if inst:HasTag("EnemyCamp") then
			table.insert(camps, inst)
		elseif inst:HasTag("LootContainer") then
			table.insert(chests, inst)
		elseif inst.Name ~= "SpawnPoint" then
			table.insert(parts, inst)
		end
	end
end
check("parts", #parts == plan.parts and #parts <= plan.caps.parts, #parts .. " / " .. plan.parts)
check("lights", lights == plan.lights and lights <= plan.caps.lights, lights)
check("shadow lights", shadows == plan.shadowLights and shadows <= plan.caps.shadowLights, shadows)
check("kit meshes", meshes == plan.kitMeshes and meshes <= plan.caps.kitMeshes, meshes)
check("kit has no collision", loose == nil, loose)
for _, child in root:GetChildren() do
	if child.ClassName ~= "Model" then
		loose = child.Name
	end
end
check("one Model per district", loose == nil and #root:GetChildren() == #plan.districts, loose)

-- Marker contract.
local sites, bad = {}, nil
for _, camp in camps do
	local count = #camp:GetChildren()
	sites[camp:GetAttribute("GuardSite")] = true
	if count < 1 or count > 5 then
		bad = camp.Name
	end
end
for _, chest in chests do
	if chest:GetAttribute("Authored") ~= true or not sites[chest:GetAttribute("GuardSite")] then
		bad = chest.Name
	end
end
check("camps and chests", bad == nil and #camps == plan.camps and #chests == plan.chests, bad)

-- Terrain: recorded first, then carved, never in the fortress; clear() brings every tile back.
local early, touching = nil, nil
for _, fill in log.fill do
	if fill.copies ~= #log.copy then
		early = true
	end
	local at = inverse * fill.frame.Position
	local top, d0, d1 = at.Y + fill.size.Y / 2, -at.Z - fill.size.Z / 2, -at.Z + fill.size.Z / 2
	if top > -59 and d1 > -62 and d0 < 416 and math.abs(at.X) - fill.size.X / 2 < 141 then
		touching = tostring(at)
	end
end
check("terrain is recorded before carving", early == nil and #log.copy == plan.terrainTiles, #log.copy)
check("carving stays out of the fortress", touching == nil, touching)

-- Walk: vertical line against every colliding part, columns of 2 studs in the local frame.
local function inspect(label: string, plan: any, parts: { any })
	local bad = nil
	local STEP, HEAD, CLIMB, PAD, BUCKET = 2, 5.5, 2.3, 0.9, 8
	local solids, buckets = {}, {}
	for _, part in parts do
		if part.CanCollide then
			local cf = inverse * part.CFrame
			local r, u, l, half = cf.RightVector, cf.UpVector, cf.LookVector, part.Size / 2
			local hx = math.abs(r.X) * half.X + math.abs(u.X) * half.Y + math.abs(l.X) * half.Z + PAD
			local hz = math.abs(r.Z) * half.X + math.abs(u.Z) * half.Y + math.abs(l.Z) * half.Z + PAD
			local solid =
				{ cf = cf, half = half, r = r, u = u, b = -l, wedge = part.ClassName == "WedgePart" }
			solid.straight = math.abs(u.Y) > 0.9999
			table.insert(solids, solid)
			for bx = (cf.X - hx) // BUCKET, (cf.X + hx) // BUCKET do
				for bz = (cf.Z - hz) // BUCKET, (cf.Z + hz) // BUCKET do
					local key = bx * 4096 + bz
					buckets[key] = buckets[key] or {}
					table.insert(buckets[key], solid)
				end
			end
		end
	end
	-- The part of the line x, z inside a solid, or nil. The body width is added only to walls (straight parts).
	local function interval(solid: any, x: number, z: number, pad: number): (number?, number?)
		local px, pz = x - solid.cf.X, z - solid.cf.Z
		local low, high = -math.huge, math.huge
		local r, u, b, half = solid.r, solid.u, solid.b, solid.half
		local function slab(ax, ay, az, limit)
			local at = ax * px + az * pz
			if math.abs(ay) < 1e-4 then
				return math.abs(at) <= limit
			end
			local a, c = (-limit - at) / ay, (limit - at) / ay
			low, high = math.max(low, math.min(a, c)), math.min(high, math.max(a, c))
			return low < high
		end
		if
			not slab(r.X, r.Y, r.Z, half.X + pad)
			or not slab(b.X, b.Y, b.Z, half.Z + pad)
			or not slab(u.X, u.Y, u.Z, half.Y)
		then
			return nil, nil
		end
		if solid.wedge then
			local along = math.clamp((b.X * px + b.Z * pz) / half.Z, -1, 1) -- the high side is +Z of the part
			high = half.Y * along
		end
		return solid.cf.Y + low, solid.cf.Y + high
	end
	-- Floors of one column on which a body fits: { y, ... }.
	local floorsMemo = {}
	local function floors(ix: number, iz: number): { number }
		local key = ix * 100000 + iz
		if floorsMemo[key] then
			return floorsMemo[key]
		end
		local x, z, out = ix * STEP + 0.37, iz * STEP + 0.37, {}
		local tops, points, walls = {}, {}, {}
		for _, solid in buckets[(x // BUCKET) * 4096 + z // BUCKET] or {} do
			local a, b = interval(solid, x, z, 0)
			if a and b then
				table.insert(tops, b)
				table.insert(points, { a, b })
			end
			if solid.straight then
				a, b = interval(solid, x, z, PAD)
				if a and b then
					table.insert(walls, { a, b })
				end
			end
		end
		for _, top in tops do
			local free = not table.find(out, top)
			for _, span in walls do
				free = free and not (span[2] > top + CLIMB and span[1] < top + HEAD)
			end
			-- The point itself must be free directly above the floor.
			for _, span in points do
				free = free and not (span[2] > top + 0.05 and span[1] < top + HEAD)
			end
			if free then
				table.insert(out, top)
			end
		end
		floorsMemo[key] = out
		return out
	end
	local function cellOf(x: number, d: number): (number, number)
		return math.round((x - 0.37) / STEP), math.round((-d - 0.37) / STEP)
	end
	-- Both directions must work, so a step counts only when its height difference is small.
	local seen, queue = {}, {}
	local function visit(ix, iz, y)
		local key = ix .. ":" .. iz .. ":" .. math.round(y * 4)
		if not seen[key] then
			seen[key] = true
			table.insert(queue, { ix, iz, y })
		end
	end
	local function near(spot: any, reach: number, found: (number, number, number) -> boolean): boolean
		local sx, sz = cellOf(spot.x, spot.d)
		for dx = -reach, reach do
			for dz = -reach, reach do
				for _, y in floors(sx + dx, sz + dz) do
					if math.abs(y - spot.y) < 1.3 and found(sx + dx, sz + dz, y) then
						return true
					end
				end
			end
		end
		return false
	end
	local entry = plan.spots[1]
	check(label .. ": entry spot", entry.name == "Einstieg", entry.name)
	check(
		label .. ": entry is walkable",
		near(entry, 1, function(ix, iz, y)
			visit(ix, iz, y)
			return true
		end)
	)
	local head = 1
	while head <= #queue do
		local ix, iz, y = table.unpack(queue[head])
		head += 1
		for _, side in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			for _, other in floors(ix + side[1], iz + side[2]) do
				if math.abs(other - y) <= CLIMB then
					visit(ix + side[1], iz + side[2], other)
				end
			end
		end
	end
	local missed = {}
	for _, spot in plan.spots do
		local reached = near(spot, 1, function(ix, iz, y)
			return seen[ix .. ":" .. iz .. ":" .. math.round(y * 4)] == true
		end)
		if not reached then
			table.insert(missed, string.format("%s (%.0f, %.0f, %.0f)", spot.name, spot.x, spot.y, spot.d))
		end
	end
	check(
		label .. ": every district, floor, pit, guard and chest is reached on foot",
		#missed == 0,
		table.concat(missed, "; ")
	)
	print(string.format("     walked %d cells, %d spots", #queue, #plan.spots))

	-- The walk must not leave the shells: no reached cell without a roof above it.
	local open = nil
	for _, item in queue do
		local x, z, covered = item[1] * STEP + 0.37, item[2] * STEP + 0.37, false
		for _, solid in buckets[(x // BUCKET) * 4096 + z // BUCKET] or {} do
			local a = interval(solid, x, z, 0)
			covered = covered or (a ~= nil and a > item[3] + 3)
		end
		if not covered and x < -66 then
			open = string.format("%.0f, %.0f, %.0f", x, item[3], -z)
		end
	end
	check(label .. ": the shells are closed above every walked cell", open == nil, open)

	-- Chest body (4.7 x 3.3 x 3.2 above the floor, as in EldoriaLootChests) and guards stand free.
	for _, spot in plan.spots do
		if string.sub(spot.name, 1, 5) == "chest" or string.sub(spot.name, 1, 5) == "guard" then
			local rx = if string.sub(spot.name, 1, 5) == "chest" then 2.4 else 1
			for dx = -rx, rx, rx do
				for dz = -rx, rx, rx do
					local x, z = spot.x + dx, -spot.d + dz
					for _, solid in buckets[(x // BUCKET) * 4096 + z // BUCKET] or {} do
						local a, b = interval(solid, x, z, 0)
						if a and b and b > spot.y + 0.4 and a < spot.y + 3.4 then
							bad = string.format("%s (%.0f, %.0f, %.0f)", spot.name, spot.x, spot.y, spot.d)
						end
					end
				end
			end
		end
	end
	check(label .. ": chests and guards stand free", bad == nil, bad)
end
inspect("8x5", plan, parts)

local cleared = city.clear()
check(
	"clear",
	cleared.ok and cleared.terrainTiles == plan.terrainTiles and #log.paste == #log.copy,
	cleared.error
)
local same = true
for index, region in log.copy do
	same = same and table.find(log.paste, region.Min) ~= nil and index > 0
end
check("every tile goes back to its corner", same)
check(
	"clear leaves only the fortress",
	workspace:FindFirstChild("VierReiche_Karsgrund") == nil
		and storage:FindFirstChild("VR_Karsgrund_Terrain") == nil
		and workspace:FindFirstChild("VierReiche_Festung") ~= nil
)

-- The smaller layouts are other cities: build and walk them too.
for _, case in { { "7x4", 370, 370, 604 }, { "6x3", 330, 290, 520 } } do
	surface = function(x, d)
		return if math.abs(x) > case[2] or d > case[3] then -400 else mountain(x, d)
	end
	local result = city.build()
	check(case[1] .. " build", result.ok and result.size.x == case[4], result.error or result.size.x)
	local list = {}
	for _, inst in if result.ok then workspace:FindFirstChild("VierReiche_Karsgrund"):GetDescendants() else {} do
		if inst:IsA("BasePart") and inst.ClassName ~= "MeshPart" then
			table.insert(list, inst) -- markers do not collide
		end
	end
	if result.ok then
		inspect(case[1], result, list)
		city.clear()
	end
end
finish()
