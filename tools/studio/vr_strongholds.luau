--[[
	Eldoria - strongholds of the combined place "Vier Reiche" (Studio tool, NOT shipped): the dwarf fortress "Nachtstollen"
	and six elf tree settlements. Not mapped in default.project.json or tests.project.json. Mounted like vr_landscape,
	as ServerStorage._VR_Tools.Strongholds, and required from the command bar.

	  local S = require(game.ServerStorage._VR_Tools.Strongholds)
	  S.preview("dwarves")   S.build("dwarves")   S.build("elves")   S.size()   S.clear("elves")

	  size()          -> { ok, dwarves, elves, total }              serialized MB (1 MB = 1,000,000 bytes)
	  preview(region) -> { ok, sites, skipped, parts, lights, ... } looks for the sites and counts; writes nothing
	  build(region)   -> { ok, sites, skipped, parts, lights, guards, chests, plantsRemoved }
	  clear(region)   -> { ok, removed }
	region = "dwarves" | "elves". Expected problems return ok = false and error = text.

	Nothing happens at require time. Edit mode only. Deterministic: fixed centres and seeds, no random numbers. The exact
	spot near a centre is found by raycasts and then kept as an attribute (Site_<id>) of the output folder, so clear and
	build give the same place again. build refuses while the region still has output.
	NOT undone by clear: the removed plants, and in the mountain the moved terrain (the fortress fills rock around its
	halls and then hollows them out). Keep a backup of the place.

	OUTPUT  workspace.VierReiche_Festung / workspace.VierReiche_Baumhaeuser. workspace.VierReiche is only read. Of
	workspace.VierReiche_Natur only plants inside a footprint are removed; the path records (<region>_Pfade) stay.

	MARKERS (invisible parts, tags as in RealmWorld, attributes as in RealmLayout / RealmPlan)
	  EnemyCamp       GuardSite, optional Boss, GuardKind, AggroRange, LeashRange, WanderRadius; children "SpawnPoint"
	  LootContainer   GuardSite of its guards; Authored = true under a roof or inside the mountain
	All sizes are placeholders until playtests. The lava is only decoration: every pit has a ramp out.
]]

local M = {}

local ROOTS = { dwarves = "VierReiche_Festung", elves = "VierReiche_Baumhaeuser" }

-- Centres picked on the design height map (docs/maps/four-realms), away from places, roads, rivers, starts and exits.
-- Fortress: the gate in front of a rising slope, yaw 0 looks north into the mountain. The first usable one is taken.
local FORTRESS_SITES = {
	{ x = 1300, z = -4400, yaw = 300 },
	{ x = 4550, z = -4400, yaw = 90 },
	{ x = -5550, z = -4150, yaw = 330 },
}
local ELF_SITES = {
	{ id = "Goldlaubkron", x = -5920, z = -1960, main = true },
	{ id = "Silberrast", x = -4360, z = 740 },
	{ id = "Lichtwipfel", x = -2740, z = 20 },
	{ id = "Hainstern", x = -3880, z = 3760 },
	{ id = "Wisperkron", x = -6880, z = 6260 },
	{ id = "Taublick", x = -4960, z = -580 },
}
-- The roads within 560 studs of these centres, "width:x,z,x,z,..." (same source as ROADS in vr_landscape).
local ROADS = {
	"28:-5500,0,-3750,-875",
	"28:-4125,4250,-4204,4092,-4226,4041,-4241,3995,-4249,3956,-4250,3500",
	"28:-4250,3500,-4250,3052,-4259,3005,-4283,2938,-4328,2844,-4365,2792,-4410,2746,-4468,2704,-4625,2625",
	"28:-4000,4625,-4000,4545,-4011,4498,-4024,4460,-4046,4408,-4125,4250",
	"20:-6500,4625,-5547,4625,-5507,4617,-5462,4602,-5287,4523,-5241,4508,-5210,4501,-4801,4500,-4754,4491,-4708,4476,-4657,4453,-4349,4299,-4290,4274,-4244,4258,-4205,4250,-4125,4250",
	"20:-6400,6400,-6500,6250",
	"20:-6500,6250,-6500,4625",
	"14:-6500,6750,-6500,6250",
	"14:-6855,6770,-6750,6750",
	"14:-6750,6750,-6500,6750",
	"14:-2728,3547,-2820,3518,-2851,3510,-2890,3503,-2922,3500,-4250,3500",
	"14:-6317,-4246,-6276,-4324,-6256,-4349,-6237,-4363,-6230,-4367,-6207,-4374,-6167,-4376,-6128,-4384,-6082,-4400,-6031,-4422,-5974,-4451,-5947,-4469,-5914,-4492,-5869,-4537,-5824,-4603,-5798,-4653,-5776,-4705,-5758,-4758,-5750,-4797,-5750,-4949,-5733,-4985,-5705,-5014,-5659,-5045,-5553,-5102,-5492,-5141,-5454,-5171,-5375,-5250",
	"14:1351,-4968,1446,-4909,1475,-4895,1513,-4881,1552,-4875,1576,-4875,1616,-4882,1661,-4898,1720,-4923,1785,-4954,1833,-4960,1878,-4947,1885,-4943,1919,-4909,1952,-4845,1985,-4799,1995,-4786,2040,-4741,2092,-4704,2250,-4625",
	"14:-6730,7088,-6743,7033,-6749,6984,-6750,6750",
}

local START_CLEARANCE, EXIT_CLEARANCE, CAMP_CLEARANCE, LOOT_CLEARANCE = 230, 60, 110, 20

-- ---------------------------------------------------------------------------------------------- helpers

local lastYield = 0
local function breathe()
	if os.clock() - lastYield > 0.03 then
		task.wait()
		lastYield = os.clock()
	end
end

local function fail(message)
	return { ok = false, error = message }
end

local function style(material, r, g, b, extra)
	local out = { material = Enum.Material[material], color = Color3.fromRGB(r, g, b) }
	for key, value in extra or {} do
		out[key] = value
	end
	return out
end

local GHOST = { ghost = true }
local GLOW = { ghost = true, noShadow = true }
local S = {
	wall = style("Slate", 58, 61, 68),
	dark = style("Basalt", 36, 37, 43),
	floor = style("Slate", 72, 75, 82),
	trim = style("Granite", 96, 100, 110),
	iron = style("Metal", 62, 64, 70),
	gold = style("Metal", 196, 154, 66),
	wood = style("WoodPlanks", 84, 62, 44),
	cloth = style("Fabric", 92, 34, 32, GHOST),
	paper = style("Fabric", 146, 122, 84),
	lava = style("Neon", 232, 92, 28, { noShadow = true }),
	flame = style("Neon", 255, 158, 66, GLOW),
	rune = style("Neon", 84, 138, 158, { ghost = true, noShadow = true, transparency = 0.55 }),
	runeGold = style("Neon", 206, 150, 70, GLOW),
	shaft = style("Neon", 186, 206, 226, { ghost = true, noShadow = true, transparency = 0.94 }),
	water = style("Glass", 10, 16, 22, { reflectance = 0.25 }),
	bone = style("Limestone", 142, 138, 126),
	bark = style("Wood", 178, 184, 188),
	barkDark = style("Wood", 142, 150, 158, GHOST),
	root = style("Wood", 158, 164, 168),
	plank = style("WoodPlanks", 170, 150, 116),
	step = style("Wood", 186, 172, 142),
	pale = style("WoodPlanks", 206, 200, 182),
	rail = style("Wood", 214, 214, 208),
	roof = style("WoodPlanks", 74, 112, 96),
	rope = style("Fabric", 176, 158, 118),
	stone = style("Limestone", 170, 176, 174),
	moss = style("Grass", 104, 130, 70),
	silver = style("Neon", 206, 226, 240, GLOW),
	amber = style("Neon", 255, 206, 112, GLOW),
	flowerGold = style("SmoothPlastic", 238, 196, 74, GLOW),
	flowerWhite = style("SmoothPlastic", 240, 240, 232, GLOW),
	leaf = {
		style("Grass", 176, 168, 64, GHOST),
		style("Grass", 146, 158, 62, GHOST),
		style("Grass", 198, 172, 72, GHOST),
		style("Grass", 120, 146, 66, GHOST),
	},
}

-- One output. dry = true only counts, so preview and build use the same code.
local function newSink(root, dry)
	local sink = { parts = 0, lights = 0, guards = 0, chests = 0, dry = dry, folder = nil, markers = nil }
	function sink.group(name)
		if not dry then
			sink.folder = Instance.new("Folder")
			sink.folder.Name = name
			sink.folder.Parent = root
		end
	end
	-- class: "Part" | "WedgePart"; shape: nil | "Cylinder" (axis = X) | "Ball"
	function sink.add(class, shape, size, frame, look)
		sink.parts += 1
		breathe()
		if dry then
			return nil
		end
		local part = Instance.new(class)
		if shape then
			part.Shape = Enum.PartType[shape]
		end
		part.Anchored = true
		part.CanTouch = false
		part.Size = size
		part.CFrame = frame
		part.Material = look.material
		part.Color = look.color
		if look.ghost then
			part.CanCollide = false
			part.CanQuery = false
		end
		if look.noShadow then
			part.CastShadow = false
		end
		if look.transparency then
			part.Transparency = look.transparency
		end
		if look.reflectance then
			part.Reflectance = look.reflectance
		end
		part.Parent = sink.folder
		return part
	end
	function sink.light(part, range, brightness, color, spot)
		sink.lights += 1
		if part then
			local light = Instance.new(if spot then "SpotLight" else "PointLight")
			light.Range = range
			light.Brightness = brightness
			light.Color = color
			light.Shadows = false
			if spot then
				light.Face = Enum.NormalId.Bottom
				light.Angle = spot
			end
			light.Parent = part
		end
	end
	local function marker(tag, name, at, parent, attributes)
		if dry then
			return nil
		end
		local part = Instance.new("Part")
		part.Name = name
		part.Size = Vector3.new(2, 1, 2)
		part.CFrame = CFrame.new(at)
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
		part.Transparency = 1
		for key, value in attributes do
			part:SetAttribute(key, value)
		end
		part.Parent = parent
		if tag then
			game:GetService("CollectionService"):AddTag(part, tag)
		end
		return part
	end
	-- points: at most 5 positions on a floor. All positions are floor level; the parts float one stud above.
	function sink.camp(site, points, attributes)
		assert(#points >= 1 and #points <= 5, "a camp has 1 to 5 SpawnPoints")
		local centre = Vector3.zero
		for _, point in points do
			centre += point / #points
		end
		attributes.GuardSite = site
		local camp =
			marker("EnemyCamp", "EnemyCamp_" .. site, centre + Vector3.yAxis, sink.folder, attributes)
		for _, point in points do
			marker(nil, "SpawnPoint", point + Vector3.yAxis, camp, {})
			sink.guards += 1
		end
	end
	function sink.chest(site, at, covered)
		marker("LootContainer", "LootContainer_" .. site, at + Vector3.yAxis, sink.folder, {
			GuardSite = site,
			Authored = if covered then true else nil,
		})
		sink.chests += 1
	end
	return sink
end

-- ---------------------------------------------------------------------------------------------- world access

local terrainParams
local function groundHit(x, z)
	if terrainParams == nil then
		terrainParams = RaycastParams.new()
		terrainParams.FilterType = Enum.RaycastFilterType.Include
		terrainParams.FilterDescendantsInstances = { workspace.Terrain }
		terrainParams.IgnoreWater = false
	end
	return workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), terrainParams)
end

-- Height of dry ground, or nil (no terrain, water, lava).
local function groundY(x, z)
	local hit = groundHit(x, z)
	if hit == nil or hit.Material == Enum.Material.Water or hit.Material == Enum.Material.CrackedLava then
		return nil
	end
	return hit.Position.Y
end

local function segmentDistance(ax, az, bx, bz, x, z)
	local dx, dz = bx - ax, bz - az
	local len2 = dx * dx + dz * dz
	local t = if len2 > 0 then math.clamp(((x - ax) * dx + (z - az) * dz) / len2, 0, 1) else 0
	return math.sqrt((x - ax - dx * t) ^ 2 + (z - az - dz * t) ^ 2)
end

local function horizontalHalf(part)
	local cf, size = part.CFrame, part.Size
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	return (math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(l.X) * size.Z) / 2,
		(math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(l.Z) * size.Z) / 2
end

-- Everything a stronghold must keep away from. blocked(x, z, r) -> reason or nil for a disc.
local function readObstacles()
	local boxes, discs, lines = {}, {}, {}
	for _, part in workspace.VierReiche:GetDescendants() do
		if part:IsA("BasePart") then
			local hx, hz = horizontalHalf(part)
			local at = part.CFrame.Position
			table.insert(boxes, { at.X - hx, at.X + hx, at.Z - hz, at.Z + hz })
		end
		breathe()
	end
	local ok, nav = pcall(function()
		return require(game:GetService("ReplicatedStorage").Eldoria.NavRealmData).realms.four.pois
	end)
	if not ok then
		return nil, "the place list (ReplicatedStorage.Eldoria.NavRealmData, realm four) could not be read"
	end
	for _, poi in nav do
		table.insert(discs, { x = poi.x, z = poi.z, r = poi.radius, name = poi.id })
	end
	local clearances = {
		SpawnZone = START_CLEARANCE,
		RunStart = START_CLEARANCE,
		ExtractionPoint = EXIT_CLEARANCE,
		EnemyCamp = CAMP_CLEARANCE,
		LootContainer = LOOT_CLEARANCE,
	}
	local own = {}
	for _, name in ROOTS do
		own[name] = workspace:FindFirstChild(name)
	end
	for tag, clearance in clearances do
		for _, inst in game:GetService("CollectionService"):GetTagged(tag) do
			local mine = false
			for _, folder in own do
				mine = mine or inst:IsDescendantOf(folder)
			end
			if
				inst:IsDescendantOf(workspace)
				and not mine
				and (inst:IsA("BasePart") or inst:IsA("Model"))
			then
				local at = inst:GetPivot().Position
				table.insert(discs, { x = at.X, z = at.Z, r = clearance, name = tag })
			end
		end
	end
	for _, text in ROADS do
		local width, list = string.match(text, "^(%d+):(.*)$")
		local points = {}
		for number in string.gmatch(list, "-?%d+") do
			table.insert(points, tonumber(number))
		end
		for i = 1, #points - 3, 2 do
			table.insert(
				lines,
				{ points[i], points[i + 1], points[i + 2], points[i + 3], tonumber(width) / 2 + 4 }
			)
		end
	end
	return function(x, z, r)
		for _, disc in discs do
			if (x - disc.x) ^ 2 + (z - disc.z) ^ 2 < (r + disc.r) ^ 2 then
				return disc.name
			end
		end
		for _, line in lines do
			if segmentDistance(line[1], line[2], line[3], line[4], x, z) < r + line[5] then
				return "road"
			end
		end
		for _, box in boxes do
			local dx = math.max(box[1] - x, 0, x - box[2])
			local dz = math.max(box[3] - z, 0, z - box[4])
			if dx * dx + dz * dz < r * r then
				return "building"
			end
		end
		return nil
	end
end

-- Removes plants whose foot is inside. inside(x, z, pad) -> boolean; pad = up to 16 studs of the crown.
local function clearPlants(inside)
	local nature = workspace:FindFirstChild("VierReiche_Natur")
	local removed = 0
	local function visit(inst)
		breathe()
		if inst:IsA("Model") or inst:IsA("BasePart") then
			local at, pad
			if inst:IsA("Model") then
				local size = inst:GetExtentsSize()
				at, pad = inst:GetPivot().Position, math.max(size.X, size.Z) / 2
			else
				at, pad = inst.CFrame.Position, math.max(horizontalHalf(inst))
			end
			if inside(at.X, at.Z, math.min(pad, 16)) then
				inst:Destroy()
				removed += 1
			end
		else
			for _, child in inst:GetChildren() do
				visit(child)
			end
		end
	end
	if nature then
		for _, folder in nature:GetChildren() do
			if string.sub(folder.Name, -6) ~= "_Pfade" then
				visit(folder)
			end
		end
	end
	return removed
end

local function encodeSite(site)
	return string.format("%.3f,%.3f,%.3f,%.3f", site.x, site.y, site.z, site.yaw)
end

local function savedSite(region, id)
	local root = workspace:FindFirstChild(ROOTS[region])
	local text = root and root:GetAttribute("Site_" .. id)
	if type(text) ~= "string" then
		return nil
	end
	local n = string.split(text, ",")
	local x, y, z, yaw = tonumber(n[1]), tonumber(n[2]), tonumber(n[3]), tonumber(n[4])
	return if x and y and z and yaw then { x = x, y = y, z = z, yaw = yaw } else nil
end

-- ---------------------------------------------------------------------------------------------- dwarf fortress
-- Local frame: x to the right, y up from the gate floor, d into the mountain (d = 0 is the face of the cliff wall).

local T = 2 -- thickness of a room wall; neighbouring rooms are 2 * T apart, so their walls touch
local PIT, LAVA = 36, 24 -- depth of the entrance chasm and of the lava cleft in the great hall

-- x0, x1, d0, d1 = inside; h = height; low = how far the walls go below the floor; noFloor = the floor is built apart;
-- doors: { side, at, width, height }, at = x for front / back, d for left / right.
local ROOMS = {
	{
		name = "Schlucht",
		x0 = -44,
		x1 = 44,
		d0 = 10,
		d1 = 80,
		h = 60,
		low = PIT + 3,
		noFloor = true,
		doors = { { "front", 0, 24, 34 }, { "back", 0, 20, 26 } },
	},
	{
		name = "Torhalle",
		x0 = -50,
		x1 = 50,
		d0 = 84,
		d1 = 174,
		h = 50,
		doors = {
			{ "front", 0, 20, 26 },
			{ "back", 0, 20, 30 },
			{ "left", 140, 10, 12 },
			{ "right", 130, 10, 13 },
		},
	},
	{
		name = "GrosseHalle",
		x0 = -75,
		x1 = 75,
		d0 = 178,
		d1 = 328,
		h = 80,
		low = LAVA + 3,
		noFloor = true,
		doors = {
			{ "front", 0, 20, 30 },
			{ "back", 0, 16, 24 },
			{ "left", 210, 10, 14 },
			{ "left", 296, 10, 14 },
			{ "right", 210, 10, 14 },
			{ "right", 296, 10, 14 },
		},
	},
	{ name = "Thronsaal", x0 = -35, x1 = 35, d0 = 332, d1 = 402, h = 50, doors = { { "front", 0, 16, 24 } } },
	{
		name = "Schmiede",
		x0 = -129,
		x1 = -79,
		d0 = 182,
		d1 = 238,
		h = 24,
		doors = { { "right", 210, 10, 14 } },
	},
	{
		name = "Ruestkammer",
		x0 = -129,
		x1 = -79,
		d0 = 268,
		d1 = 324,
		h = 24,
		doors = { { "right", 296, 10, 14 } },
	},
	{ name = "Gruft", x0 = 79, x1 = 129, d0 = 182, d1 = 238, h = 24, doors = { { "left", 210, 10, 14 } } },
	{ name = "Archiv", x0 = 79, x1 = 129, d0 = 268, d1 = 324, h = 24, doors = { { "left", 296, 10, 14 } } },
	{ name = "Quartier", x0 = 54, x1 = 104, d0 = 96, d1 = 164, h = 22, doors = { { "left", 130, 10, 13 } } },
	{
		name = "Seitengang",
		x0 = -101,
		x1 = -89,
		d0 = 10,
		d1 = 148,
		h = 14,
		doors = { { "front", -95, 10, 12 }, { "right", 140, 10, 12 } },
	},
	{
		name = "Quergang",
		x0 = -85,
		x1 = -54,
		d0 = 134,
		d1 = 146,
		h = 14,
		doors = { { "left", 140, 10, 12 }, { "right", 140, 10, 12 } },
	},
}

local function fortressFrame(site)
	return CFrame.new(site.x, site.y, site.z) * CFrame.Angles(0, math.rad(site.yaw), 0)
end

local function buildFortress(sink, site)
	local F = fortressFrame(site)
	local torch = Color3.fromRGB(255, 164, 84)

	local function at(x, y, d)
		return F * CFrame.new(x, y, -d)
	end
	local function box(x0, x1, y0, y1, d0, d1, look)
		return sink.add(
			"Part",
			nil,
			Vector3.new(x1 - x0, y1 - y0, d1 - d0),
			at((x0 + x1) / 2, (y0 + y1) / 2, (d0 + d1) / 2),
			look
		)
	end
	-- Centre, size and a local rotation in degrees.
	local function block(x, y, d, sx, sy, sd, look, rx, ry, rz)
		local spin = CFrame.Angles(math.rad(rx or 0), math.rad(ry or 0), math.rad(rz or 0))
		return sink.add("Part", nil, Vector3.new(sx, sy, sd), at(x, y, d) * spin, look)
	end
	-- turn 0: the high side points out of the mountain; 90: to +x; 180: into the mountain; 270: to -x.
	local function wedge(x, y, d, width, height, length, look, turn)
		return sink.add(
			"WedgePart",
			nil,
			Vector3.new(width, height, length),
			at(x, y, d) * CFrame.Angles(0, math.rad(turn or 0), 0),
			look
		)
	end
	local function drum(x, y, d, height, diameter, look)
		return sink.add(
			"Part",
			"Cylinder",
			Vector3.new(height, diameter, diameter),
			at(x, y, d) * CFrame.Angles(0, 0, math.pi / 2),
			look
		)
	end
	local function lamp(x, y, d, range)
		block(x, y - 1.6, d, 1, 2.6, 1, S.iron)
		sink.light(block(x, y, d, 1.3, 1.8, 1.3, S.flame, 0, 45), range or 26, 1.6, torch)
	end
	local function brazier(x, d, range)
		block(x, 1.6, d, 2, 3.2, 2, S.iron, 0, 45)
		block(x, 3.6, d, 4.4, 0.9, 4.4, S.iron)
		sink.light(block(x, 4.7, d, 2.4, 1.6, 2.4, S.flame, 0, 45), range or 34, 1.8, torch)
	end
	-- A solid parapet from (xa, da) to (xb, db), axis aligned.
	local function parapet(xa, da, xb, db)
		box(
			math.min(xa, xb) - 0.6,
			math.max(xa, xb) + 0.6,
			0,
			3.2,
			math.min(da, db) - 0.6,
			math.max(da, db) + 0.6,
			S.trim
		)
	end
	local function pillar(x, d, height, wide)
		block(x, 1.5, d, wide * 1.5, 3, wide * 1.5, S.trim)
		block(x, height / 2, d, wide, height - 6, wide, S.wall)
		block(x, height / 2, d, wide, height - 6, wide, S.dark, 0, 45)
		block(x, height - 5, d, wide * 1.35, 4, wide * 1.35, S.trim, 0, 45)
		block(x, height - 1.5, d, wide * 1.7, 3, wide * 1.7, S.trim)
		block(x, 9, d, wide * 1.12, 0.8, wide * 1.12, S.gold)
	end
	-- One wall with openings: solid pieces beside the doors and a lintel above each.
	local function wall(room, side)
		local along = side == "left" or side == "right"
		local from = if along then room.d0 else room.x0 - T
		local to = if along then room.d1 else room.x1 + T
		local low, top = -(room.low or 0), room.h
		local function piece(a, b, y0, y1)
			if b - a < 0.05 or y1 - y0 < 0.05 then
				return
			elseif side == "front" then
				box(a, b, y0, y1, room.d0 - T, room.d0, S.wall)
			elseif side == "back" then
				box(a, b, y0, y1, room.d1, room.d1 + T, S.wall)
			elseif side == "left" then
				box(room.x0 - T, room.x0, y0, y1, a, b, S.wall)
			else
				box(room.x1, room.x1 + T, y0, y1, a, b, S.wall)
			end
		end
		local cursor = from
		for _, door in room.doors do -- in ascending order per side
			if door[1] == side then
				local a, b = door[2] - door[3] / 2, door[2] + door[3] / 2
				piece(cursor, a, low, top)
				piece(a, b, door[4], top)
				piece(a, b, low, 0)
				cursor = b
			end
		end
		piece(cursor, to, low, top)
	end

	for _, room in ROOMS do
		sink.group(room.name)
		for _, side in { "front", "back", "left", "right" } do
			wall(room, side)
		end
		box(room.x0 - T, room.x1 + T, room.h, room.h + 3, room.d0 - T, room.d1 + T, S.dark)
		if not room.noFloor then
			box(room.x0 - T, room.x1 + T, -3, 0, room.d0 - T, room.d1 + T, S.floor)
		end
	end

	-- Cliff wall: three set-back tiers with the gate and, far to the left, the small side door.
	sink.group("Fassade")
	box(-110, -100, 0, 56, 0, 8, S.dark)
	box(-100, -90, 12, 56, 0, 8, S.dark)
	box(-90, -12, 0, 56, 0, 8, S.dark)
	box(12, 110, 0, 56, 0, 8, S.dark)
	box(-12, 12, 34, 56, 0, 8, S.dark)
	box(-110, 110, -30, 0, 0, 8, S.dark)
	box(-84, 84, 56, 100, 2, 10, S.wall)
	box(-52, 52, 100, 140, 4, 12, S.dark)
	for _, side in { -1, 1 } do
		-- Sloping shoulders, so the tiers read as one rising cliff.
		wedge(side * 97, 69, 6, 8, 26, 26, S.dark, if side < 0 then 90 else 270)
		wedge(side * 68, 114, 8, 8, 28, 32, S.wall, if side < 0 then 90 else 270)
		for _, x in { 20, 44, 72, 106 } do
			block(side * x, 29, -1, 6, 58, 4, S.wall)
			block(side * x, 59, -1, 8, 4, 6, S.trim)
			wedge(side * x, 4, -5, 6, 8, 5, S.trim, 180)
		end
		for _, x in { 26, 60 } do
			block(side * x, 80, 1, 5, 46, 4, S.dark)
			block(side * x, 104, 1, 7, 4, 6, S.trim)
		end
		-- Angular eyes high in the wall, a faint glow from inside.
		for step = 0, 2 do
			block(side * (32 + step * 12), 44 - step * 2, -0.2, 5, 1.6, 0.8, S.runeGold, 0, 0, side * 24)
		end
		block(side * 14, 17, -1.5, 4, 34, 5, S.trim)
		block(side * 8, 39, -1.5, 18, 3, 5, S.trim, 0, 0, side * -18)
		block(side * 9, 48, -0.4, 15, 1.4, 1.2, S.gold, 0, 0, side * -30)
		-- Gate leaves, swung open against the inner wall.
		block(side * 18.2, 16.5, 11, 12, 33, 1.6, S.iron)
		for _, y in { 7, 17, 27 } do
			block(side * 18.2, y, 12, 11, 2, 0.6, S.gold)
		end
	end
	block(0, 118, 3, 14, 14, 4, S.trim, 0, 0, 45)
	block(0, 118, 1, 8, 8, 2, S.gold, 0, 0, 45)
	box(-110, 110, 54, 57, -2, 0, S.trim)
	box(-84, 84, 98, 101, 0, 2, S.trim)

	-- Terrace, bridge over the ditch and steps down to the slope.
	sink.group("Vorplatz")
	box(-52, 52, -24, 0, -60, 0, S.floor)
	box(-10, 10, -3, 0, -130, -60, S.floor)
	for _, d in { -76, -95, -114 } do
		box(-9, 9, -30, -3, d - 3, d + 3, S.wall)
	end
	for _, side in { -1, 1 } do
		parapet(side * 9.4, -130, side * 9.4, -60.6)
		parapet(side * 10, -59.4, side * 51.4, -59.4)
		for _, d in { -128, -95, -62 } do
			block(side * 9.4, 3.5, d, 2.6, 7, 2.6, S.trim)
			lamp(side * 9.4, 9.6, d, 24)
		end
		brazier(side * 20, -46)
	end
	parapet(51.4, -58.8, 51.4, -0.6)
	parapet(-51.4, -58.8, -51.4, -22) -- open near the wall: the way to the side door
	local steps = 0
	while steps < 60 do
		local d = -131 - 2 * steps
		local open = false
		for _, x in { -8, 0, 8 } do
			local spot = at(x, 0, d).Position
			local ground = groundY(spot.X, spot.Z)
			open = open or (ground ~= nil and ground < site.y - steps - 0.5)
		end
		if not open then
			break
		end
		steps += 1
		box(-10, 10, -steps - 6, -steps, d - 1, d + 1, S.floor)
	end

	-- Two guardians of stone, leaning on hammers.
	for _, side in { -1, 1 } do
		sink.group(if side < 0 then "Waechter_links" else "Waechter_rechts")
		local x, d = side * 34, -14
		block(x, 3, d, 20, 6, 16, S.trim)
		block(x, 7, d, 17, 2, 13, S.dark)
		for _, leg in { -1, 1 } do
			block(x + leg * 4, 14, d, 5.6, 12, 7, S.wall)
			block(x + leg * 4, 9, d - 2, 6.4, 3, 9, S.trim)
			block(x + leg * 9.6, 33, d, 7, 7, 9, S.trim, 0, 0, leg * 14)
			block(x + leg * 8.6, 26, d - 3, 4.6, 12, 5, S.wall, 28, 0, leg * -10)
			block(x + leg * 2.6, 40.6, d - 4.6, 1.8, 0.7, 0.5, S.runeGold, 0, 0, leg * 14)
		end
		block(x, 21, d, 15, 4, 9.5, S.trim)
		block(x, 28, d, 16, 12, 9, S.wall)
		block(x, 40, d, 8.5, 8, 8, S.wall)
		wedge(x, 47, d, 9.5, 7, 9, S.trim, 180)
		wedge(x, 31.5, d - 6.2, 8, 11, 4, S.bone, 180)
		block(x, 20, d - 9, 1.8, 26, 1.8, S.iron)
		block(x, 9.5, d - 9, 11, 5, 5, S.iron)
	end

	-- Side door: a dark pool, rock teeth that hide it, and a faint band of runes.
	sink.group("Seitentor")
	for _, side in { -1, 1 } do
		block(-95 + side * 6, 6, -0.6, 2, 12, 2, S.wall)
		for step = 0, 3 do
			block(
				-95 + side * 6,
				2.5 + step * 2.6,
				-1.7,
				0.3,
				1.3,
				0.2,
				S.rune,
				0,
				0,
				side * (20 + step * 25)
			)
		end
		block(-95 + side * 2.7, 14.2, -0.4, 6.4, 0.3, 0.2, S.rune, 0, 0, side * -24)
	end
	block(-95, 16.4, -0.4, 1.3, 1.3, 0.2, S.rune, 0, 0, 45)
	box(-108, -80, 0, 0.35, -32, -16, S.water)
	for _, edge in
		{ { -109, -79, -33, -32 }, { -109, -79, -16, -15 }, { -109, -108, -32, -16 }, { -80, -79, -32, -16 } }
	do
		box(edge[1], edge[2], -1, 0.9, edge[3], edge[4], S.wall)
	end
	for index, tooth in { { -82, -4, 15 }, { -74, -25, 20 }, { -66, -6, 13 }, { -107, -8, 17 } } do
		block(tooth[1], tooth[3] / 2 - 2, tooth[2], 6, tooth[3] + 4, 5, S.dark, 6, index * 37, 9 - index * 4)
	end

	-- Entrance chasm: a narrow bridge is the only way in, a ramp leads out of the depth.
	sink.group("Schluchtbruecke")
	box(-46, 46, -PIT - 3, 0, 8, 20, S.floor)
	box(-46, 46, -PIT - 3, 0, 68, 82, S.floor)
	box(-46, 46, -PIT - 3, -PIT, 20, 68, S.lava)
	box(-5, 5, -2.5, 0, 20, 68, S.floor)
	for _, side in { -1, 1 } do
		parapet(side * 4.4, 20, side * 4.4, 68)
		wedge(0, -8, if side < 0 then 27 else 61, 6, 11, 14, S.wall, if side < 0 then 0 else 180)
		parapet(side * 5.6, 67.4, side * 43.4, 67.4)
		block(side * 24, -PIT + 3, 44 + side * 8, 9, 9, 11, S.dark, 12, 30 * side, 9)
		lamp(side * 5, 7.5, 18.5, 26)
		lamp(side * 5, 7.5, 69.5, 26)
		block(side * 5, 2.6, 18.5, 2, 5.2, 2, S.trim)
		block(side * 5, 2.6, 69.5, 2, 5.2, 2, S.trim)
	end
	parapet(5.6, 20.6, 43.4, 20.6)
	parapet(-34.6, 20.6, -5.6, 20.6)
	wedge(-40, -PIT / 2, 41, 8, PIT, 42, S.wall, 0)
	for _, x in { -20, 24 } do
		sink.light(block(x, -PIT + 0.6, 44, 6, 1, 6, S.lava), 44, 2.2, Color3.fromRGB(255, 110, 40))
	end

	-- Gate hall.
	sink.group("Torhalle_Ausbau")
	for _, x in { -30, 30 } do
		for _, d in { 98, 119, 161 } do
			pillar(x, d, 50, 6)
		end
		box(x - 2, x + 2, 44, 47, 84, 174, S.trim)
		for _, d in { 98, 161 } do
			lamp(x - math.sign(x) * 5.4, 12, d, 28)
		end
		block(x * 1.63, 24, 110, 0.6, 26, 8, S.cloth)
	end
	block(0, 0.05, 129, 14, 0.12, 84, S.dark)
	brazier(-14, 129)
	brazier(14, 129)

	-- Great hall: double pillar rows, shafts of pale light, the lava cleft with its bridge.
	sink.group("GrosseHalle_Ausbau")
	box(-77, 77, -LAVA - 3, 0, 176, 244, S.floor)
	box(-77, 77, -LAVA - 3, 0, 260, 330, S.floor)
	box(-77, 65, -LAVA - 3, -LAVA, 244, 260, S.lava)
	box(65, 77, -LAVA - 3, 0, 244, 260, S.floor)
	wedge(45, -LAVA / 2, 252, 16, LAVA, 40, S.wall, 90)
	box(-8, 8, -3, 0, 244, 260, S.floor)
	for _, side in { -1, 1 } do
		parapet(side * 7.4, 244, side * 7.4, 260)
		parapet(side * 8.6, if side < 0 then 243.4 else 260.6, side * 64, if side < 0 then 243.4 else 260.6)
		parapet(side * 8.6, if side < 0 then 260.6 else 243.4, side * 64, if side < 0 then 260.6 else 243.4)
		for _, d in { 184, 199, 221, 236, 270, 285, 307, 322 } do
			pillar(side * 26, d, 80, 7)
			pillar(side * 50, d, 80, 7)
		end
		for _, x in { 26, 50 } do
			box(side * x - 2, side * x + 2, 73, 77, 178, 328, S.trim)
		end
		for _, d in { 230, 313 } do
			brazier(side * 38, d, 40)
		end
		for _, d in { 223, 281 } do
			local eye = block(side * 13, 79.2, d, 9, 1, 9, S.silver)
			sink.light(eye, 60, 3, Color3.fromRGB(196, 212, 232), 34)
			block(side * 13, 39.5, d, 8, 78, 8, S.shaft, 0, 45)
			block(side * 13, 39.5, d, 4.5, 78, 4.5, S.shaft)
		end
	end
	for _, x in { -40, 12 } do
		sink.light(block(x, -LAVA + 0.6, 252, 5, 1, 5, S.lava), 40, 2, Color3.fromRGB(255, 110, 40))
	end
	for _, d in { 194, 306 } do
		block(0, 0.05, d, 18, 0.12, 30, S.dark)
		block(0, 0.12, d, 9, 0.14, 9, S.gold, 0, 45)
	end

	-- Throne room with the hoard.
	sink.group("Thronsaal_Ausbau")
	for step = 1, 4 do
		box(-22 + step * 2, 22 - step * 2, step - 1, step, 372 + step * 3, 402, S.trim)
	end
	block(0, 7, 396, 9, 6, 7, S.dark)
	block(0, 16, 399, 11, 24, 3, S.dark)
	for _, side in { -1, 1 } do
		block(side * 5, 9, 395, 2, 6, 8, S.trim)
		block(side * 4, 28, 397, 2.4, 12, 1.2, S.gold, 0, 0, side * -24)
		pillar(side * 22, 348, 50, 6)
		pillar(side * 22, 372, 50, 6)
		brazier(side * 11, 370, 36)
		block(side * 34.4, 26, 360, 0.6, 30, 9, S.cloth)
		for index = 0, 5 do
			local x, d = side * (24 + index % 3 * 3.5), 388 + index * 2.1
			block(x, 0.8 + index % 2 * 0.7, d, 4.5, 2.2, 4, S.gold, 9, index * 33, 7)
		end
		drum(side * 25, 1.4, 382, 2.8, 3, S.gold)
	end
	block(0, 38, 401, 9, 9, 1, S.gold, 0, 0, 45)

	-- Side rooms.
	sink.group("Schmiede_Ausbau")
	for _, d in { 192, 228 } do
		box(-129, -118, 0, 13, d - 7, d + 7, S.dark)
		sink.light(block(-117.6, 4, d, 1, 5, 7, S.lava), 30, 2, torch)
		wedge(-123.5, 17, d, 14, 8, 11, S.dark, 270)
	end
	for _, d in { 196, 210, 224 } do
		block(-101, 1.4, d, 3, 2.8, 3, S.wood)
		block(-101, 3.4, d, 5.4, 1.4, 2.2, S.iron)
		block(-97.6, 3.6, d, 2, 0.8, 1.2, S.iron)
	end
	box(-112, -96, 0, 2.6, 234, 237.6, S.wood)
	box(-111, -97, 2.6, 2.75, 234.6, 237, S.water)
	for index = 0, 4 do
		block(-110 + index * 4.5, 7, 182.6, 0.7, 6, 0.6, S.iron, 0, 0, index * 9 - 18)
	end

	sink.group("Ruestkammer_Ausbau")
	for _, d in { 274, 318 } do
		box(-126, -88, 0, 1, d - 1.5, d + 1.5, S.wood)
		box(-126, -88, 6, 6.6, d - 0.6, d + 0.6, S.wood)
		for index = 0, 7 do
			local x = -123 + index * 4.6
			block(x, 4.8, d, 0.5, 8, 0.5, if index % 2 == 0 then S.iron else S.wood, 0, 0, 5)
			block(x, 9, d, 1.8, 2, 0.5, S.iron, 0, 0, 45)
		end
	end
	for index = 0, 2 do
		local d = 284 + index * 12
		block(-126, 3, d, 1.2, 6, 1.2, S.wood)
		block(-126, 6, d, 2.4, 4.4, 4, S.iron)
		block(-126, 9.4, d, 2, 2, 2, S.trim, 0, 45)
	end
	lamp(-104, 10, 269.5)
	lamp(-104, 10, 322.5)

	sink.group("Gruft_Ausbau")
	for _, x in { 95, 117 } do
		for _, d in { 189, 231 } do
			block(x, 1, d, 7, 2, 12, S.trim)
			block(x, 2.8, d, 5.6, 1.8, 10.5, S.wall)
			block(x + 0.6, 4.1, d, 6.2, 0.9, 11, S.bone, 0, if d < 210 then 7 else 0)
		end
		block(x, 9, 182.5, 0.3, 7, 0.4, S.rune)
		block(x, 9, 237.5, 0.3, 7, 0.4, S.rune)
	end
	sink.light(block(128.3, 11, 210, 0.6, 4, 4, S.rune, 45), 34, 0.9, Color3.fromRGB(110, 160, 190))
	block(126, 2, 210, 5, 4, 14, S.dark)

	sink.group("Archiv_Ausbau")
	for _, d in { 271, 321 } do
		for _, x in { 90, 104, 118 } do
			box(x - 6, x + 6, 0, 14, d - 1.4, d + 1.4, S.wood)
			local out = if d < 296 then 1.6 else -1.6
			for shelf = 0, 2 do
				block(x, 3 + shelf * 4.2, d + out, 10.6, 2.6, 0.6, S.paper)
			end
		end
	end
	for _, x in { 100, 116 } do
		block(x, 1.6, 296, 8, 0.6, 5, S.wood)
		block(x, 0.7, 296, 5, 1.4, 3, S.wood)
		block(x, 2.1, 296, 3, 0.3, 2.2, S.paper, 0, 18)
	end
	lamp(128, 10, 282)
	lamp(128, 10, 310)

	sink.group("Quartier_Ausbau")
	for _, d in { 100, 160 } do
		for _, x in { 64, 76, 88, 99 } do
			box(x - 2.4, x + 2.4, 0, 1.6, d - 3.6, d + 3.6, S.wood)
			box(x - 2.1, x + 2.1, 1.6, 2.2, d - 3.3, d + 3.3, S.paper)
			box(x - 2.4, x + 2.4, 6, 6.8, d - 3.6, d + 3.6, S.wood)
			box(x - 2.4, x - 1.8, 1.6, 6, d - 3.6, d - 3, S.wood)
			box(x + 1.8, x + 2.4, 1.6, 6, d + 3, d + 3.6, S.wood)
		end
	end
	box(90, 95, 2.6, 3.2, 122, 138, S.wood)
	box(91.5, 93.5, 0, 2.6, 124, 136, S.wood)
	lamp(102.8, 10, 112)
	lamp(102.8, 10, 148)

	sink.group("Seitengang_Ausbau")
	for _, d in { 40, 76, 112 } do
		block(-101, 6, d, 0.3, 5, 0.3, S.rune, 24)
		box(-101, -99.4, 0, 14, d + 8, d + 11, S.trim)
		box(-90.6, -89, 0, 14, d + 8, d + 11, S.trim)
	end
	lamp(-100, 9, 144, 18)

	-- Guards and loot. All guards stand on wide floors, none on a bridge or on steps.
	sink.group("Marker")
	local function spots(list)
		local out = {}
		for _, spot in list do
			table.insert(out, at(spot[1], spot[2], spot[3]).Position)
		end
		return out
	end
	local function camp(name, list, attributes)
		sink.camp("Nachtstollen_" .. name, spots(list), attributes)
	end
	local function chest(name, x, y, d, covered)
		sink.chest("Nachtstollen_" .. name, at(x, y, d).Position, covered)
	end
	camp(
		"Vorplatz",
		{ { -20, 0, -30 }, { 0, 0, -22 }, { 20, 0, -30 } },
		{ WanderRadius = 8, LeashRange = 60 }
	)
	chest("Vorplatz", 46, 0, -52, false)
	camp(
		"Torhalle",
		{ { -40, 0, 108 }, { 40, 0, 108 }, { 0, 0, 142 }, { -18, 0, 162 }, { 18, 0, 162 } },
		{ WanderRadius = 6, LeashRange = 60 }
	)
	chest("Torhalle", -44, 0, 168, true)
	camp(
		"Quartier",
		{ { 72, 0, 130 }, { 84, 0, 114 }, { 84, 0, 146 } },
		{ WanderRadius = 4, LeashRange = 50 }
	)
	chest("Quartier", 100, 0, 130, true)
	camp(
		"Halle_Sued",
		{ { -38, 0, 188 }, { 38, 0, 188 }, { 0, 0, 214 }, { -62, 0, 226 }, { 62, 0, 226 } },
		{ WanderRadius = 6, LeashRange = 60 }
	)
	chest("Halle_Sued", -110, 0, 210, true) -- forge
	chest("Halle_Sued", 119, 0, 210, true) -- crypt
	camp(
		"Halle_Nord",
		{ { -38, 0, 272 }, { 38, 0, 272 }, { 0, 0, 296 }, { -62, 0, 280 }, { 62, 0, 280 } },
		{ WanderRadius = 6, LeashRange = 60 }
	)
	chest("Halle_Nord", -118, 0, 296, true) -- armoury
	chest("Halle_Nord", 108, 0, 284, true) -- records room
	camp(
		"Thron",
		{ { 0, 0, 364 }, { -12, 0, 346 }, { 12, 0, 346 }, { -28, 0, 360 }, { 28, 0, 360 } },
		{ Boss = true, WanderRadius = 5, LeashRange = 55 }
	)
	chest("Thron", -29, 0, 379, true)
	chest("Thron", 29, 0, 379, true)
	chest("Thron", 9, 4, 393, true)
	return steps
end

-- Rock around every room first, then the hollow for its shell, then the open ground in front.
local function carveFortress(site)
	local F = fortressFrame(site)
	local terrain = workspace.Terrain
	local AIR, ROCK = Enum.Material.Air, Enum.Material.Rock
	local function fill(x0, x1, y0, y1, d0, d1, material)
		-- Slices of 60 studs, so one call never blocks for long.
		local d = d0
		while d < d1 do
			local to = math.min(d + 60, d1)
			terrain:FillBlock(
				F * CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, -(d + to) / 2),
				Vector3.new(x1 - x0, y1 - y0, to - d),
				material
			)
			d = to
			breathe()
		end
	end
	local function ball(x, y, d, radius, material)
		terrain:FillBall((F * CFrame.new(x, y, -d)).Position, radius, material)
		breathe()
	end
	for index, room in ROOMS do
		local low = -(room.low or 3) - 8
		fill(room.x0 - 12, room.x1 + 12, low, room.h + 13, math.max(room.d0 - 12, 10), room.d1 + 12, ROCK)
		-- Uneven tops instead of a box.
		for step = 0, 5 do
			local x = room.x0 + (room.x1 - room.x0) * ((step * 5 + index) % 7) / 6
			local d = room.d0 + 22 + (room.d1 - room.d0 - 22) * step / 5
			ball(x, room.h + 4, d, 16 + (step * 7 + index * 3) % 9, ROCK)
		end
	end
	fill(-112, -52, -14, -0.6, -44, 8, ROCK) -- shelf in front of the side door
	for _, room in ROOMS do
		local low = -(room.low or 3)
		fill(room.x0 - T - 1, room.x1 + T + 1, low, room.h + 4, room.d0 - T, room.d1 + T + 1, AIR)
	end
	fill(-112, 112, 0, 150, -62, 10, AIR) -- up to the walls of the first rooms, so both passages are open
	fill(-16, 16, 0, 40, -150, -60, AIR)
	-- Ditch below the bridge, round so that everybody can climb out.
	terrain:FillCylinder(F * CFrame.new(0, 10, 95) * CFrame.Angles(0, 0, math.pi / 2), 100, 26, AIR)
	ball(-50, 10, -95, 26, AIR)
	ball(50, 10, -95, 26, AIR)
end

local function fortressInside(site)
	local F = fortressFrame(site)
	return function(x, z, pad)
		local p = F:PointToObjectSpace(Vector3.new(x, site.y, z))
		local d = -p.Z
		if d >= -66 and d <= 416 then
			return math.abs(p.X) <= 146 + pad
		end
		return d >= -200 - pad and d <= 416 + pad and math.abs(p.X) <= 80 + pad
	end
end

local FRONT = {}
for _, x in { -40, 0, 40 } do
	for _, d in { -125, -90, -50, -10 } do
		table.insert(FRONT, { x, d })
	end
end
local COVER = {
	{ 0, 45, 63 },
	{ -95, 60, 16 },
	{ 0, 130, 53 },
	{ 80, 130, 25 },
	{ -70, 200, 83 },
	{ 70, 200, 83 },
	{ -110, 210, 27 },
	{ 110, 210, 27 },
	{ -70, 300, 83 },
	{ 70, 300, 83 },
	{ -110, 300, 27 },
	{ 110, 300, 27 },
	{ 0, 370, 53 },
}
local FORTRESS_DISCS =
	{ { -170, 40 }, { -95, 60 }, { -20, 116 }, { 60, 110 }, { 160, 130 }, { 260, 146 }, { 360, 90 } }

local function judgeFortress(blocked, x, z, yaw)
	local F = CFrame.new(x, 0, z) * CFrame.Angles(0, math.rad(yaw), 0)
	local function spot(sx, d)
		local p = F * Vector3.new(sx, 0, -d)
		return p.X, p.Z
	end
	for _, disc in FORTRESS_DISCS do
		local px, pz = spot(0, disc[1])
		local reason = blocked(px, pz, disc[2])
		if reason then
			return nil, reason
		end
	end
	local front = {}
	for _, point in FRONT do
		local y = groundY(spot(point[1], point[2]))
		if y == nil then
			return nil, "water or lava"
		end
		table.insert(front, y)
	end
	table.sort(front)
	local spread = front[#front] - front[1]
	if spread > 30 then
		return nil, "front too steep"
	end
	local floorY = math.ceil(front[#front - 2])
	local missing = 0
	for _, point in COVER do
		local y = groundY(spot(point[1], point[2]))
		if y == nil then
			return nil, "water or lava"
		end
		missing += math.max(0, floorY + point[3] - y)
	end
	if missing > 420 then
		return nil, "mountain too low"
	end
	return { x = x, y = floorY, z = z, yaw = yaw, score = missing + 3 * spread }
end

local function findFortress(blocked)
	local saved = savedSite("dwarves", "Nachtstollen")
	if saved then
		return saved
	end
	local last = "none"
	for _, centre in FORTRESS_SITES do
		local best = nil
		for dx = -40, 40, 20 do
			for dz = -40, 40, 20 do
				for turn = -15, 15, 15 do
					local site, reason =
						judgeFortress(blocked, centre.x + dx, centre.z + dz, centre.yaw + turn)
					if site and (best == nil or site.score < best.score) then
						best = site
					end
					last = reason or last
					breathe()
				end
			end
		end
		if best then
			return best
		end
	end
	return nil, last
end

-- ---------------------------------------------------------------------------------------------- elf settlements

local SMALL = {
	trunk = 16,
	height = 180,
	deck = 30,
	inner = 29,
	outer = 48,
	house = 39,
	bridges = { 250 },
	canopy = 32,
}
local LARGE = {
	trunk = 20,
	height = 205,
	deck = 36,
	inner = 33,
	outer = 54,
	house = 45,
	bridges = { 230, 290 },
	canopy = 44,
}
local NEIGHBOUR = { trunk = 9, height = 130, inner = 24, gap = 58 }
local WALL_RADIUS = 176
local GATE = 135 -- degrees from +x to +z: south-west

local function shapeOf(centre)
	return if centre.main then LARGE else SMALL
end

local function polar(angle, radius)
	local a = math.rad(angle)
	return math.cos(a) * radius, math.sin(a) * radius
end

local function neighbourSpot(shape, site, bridge)
	local x, z = polar(site.yaw + bridge, shape.outer + NEIGHBOUR.gap + NEIGHBOUR.inner)
	return site.x + x, site.z + z
end

-- site.yaw = direction of the root door in degrees from +x to +z.
local function buildTree(sink, shape, site, id)
	local function put(angle, radius, y)
		local x, z = polar(site.yaw + angle, radius)
		return Vector3.new(site.x + x, site.y + y, site.z + z)
	end
	-- Frame whose -Z points away from the trunk: size = (along the ring, up, outwards).
	local function outward(angle, radius, y)
		local x, z = polar(site.yaw + angle, 1)
		local p = put(angle, radius, y)
		return CFrame.lookAt(p, p + Vector3.new(x, 0, z))
	end
	local function ring(angle, radius, y, along, up, out, look, spin)
		return sink.add(
			"Part",
			nil,
			Vector3.new(along, up, out),
			outward(angle, radius, y) * (spin or CFrame.identity),
			look
		)
	end
	local function drum(p, height, diameter, look)
		return sink.add(
			"Part",
			"Cylinder",
			Vector3.new(height, diameter, diameter),
			CFrame.new(p) * CFrame.Angles(0, 0, math.pi / 2),
			look
		)
	end
	local function beam(a, b, thick, look)
		return sink.add(
			"Part",
			nil,
			Vector3.new(thick, thick, (b - a).Magnitude),
			CFrame.lookAt((a + b) / 2, b),
			look
		)
	end
	local function ball(p, size, look)
		return sink.add("Part", "Ball", Vector3.one * size, CFrame.new(p), look)
	end
	local lampCount = 0
	local function lantern(p, size, lit)
		lampCount += 1
		local bulb = ball(p, size, if lampCount % 2 == 0 then S.silver else S.amber)
		if lit then
			sink.light(bulb, 30, 1.1, Color3.fromRGB(255, 222, 160))
		end
	end
	-- Two beams and a post per section, following any two points.
	local function railing(a, b, post)
		local up = Vector3.yAxis
		beam(a + up * 3.2, b + up * 3.2, 0.5, S.rail)
		beam(a + up * 1.6, b + up * 1.6, 0.4, S.rail)
		if post then
			sink.add("Part", nil, Vector3.new(0.7, 3.8, 0.7), CFrame.new(a + up * 1.9), S.rail)
		end
	end

	local R, P, inner, outer = shape.trunk, shape.deck, shape.inner, shape.outer
	local first = 35 -- the stair starts here and climbs 290 degrees; the door (0) stays free
	local count = P - 1
	local turn = 290 / count
	local top = first + 290 -- the deck begins where the stair ends ...
	local hole = 200 -- ... and is open above the last part of the stair, from here to `top`

	-- Foot: round steps of one stud, the hollow root room and the trunk.
	sink.group(id .. "_Stamm")
	for step = 0, 6 do
		drum(put(0, 0, -step - 2), 4, 2 * (inner + 5 + step * 3), if step == 0 then S.stone else S.moss)
	end
	local wide = 2 * (R - 1.25) * math.tan(math.rad(18))
	for index = 1, 9 do
		ring(index * 36, R - 1.25, 11, wide + 0.3, 22, 2.5, S.bark)
	end
	ring(0, R - 1.25, 17.5, wide + 0.3, 9, 2.5, S.bark)
	local tiers = { { 22, P + 12, 1 }, { P + 12, 0.45, 0.9 }, { 0.45, 0.72, 0.74 }, { 0.72, 0.95, 0.5 } }
	for _, tier in tiers do
		local y0 = if tier[1] < 1 then tier[1] * shape.height else tier[1]
		local y1 = if tier[2] < 1 then tier[2] * shape.height else tier[2]
		drum(put(0, 0, (y0 + y1) / 2), y1 - y0, 2 * R * tier[3], S.bark)
	end
	for index = 0, 8 do
		-- Ridges of bark; the lower end stays above the deck.
		local y = P + 24 + index % 3 * 14
		ring(
			index * 40 + 10,
			R * 0.9,
			y,
			2.2,
			34,
			1.6,
			S.barkDark,
			CFrame.Angles(0, 0, math.rad(index % 2 * 6 - 3))
		)
	end
	for index = 0, 4 do
		-- Roots only below the higher part of the stair.
		local angle = 175 + index * 34
		local height = math.min((angle - first) / turn - 5, 18)
		sink.add(
			"WedgePart",
			nil,
			Vector3.new(4.5, height, 11),
			outward(angle, R + 5, height / 2) * CFrame.Angles(0, 0, 0),
			S.root
		)
	end
	for _, side in { -1, 1 } do
		ring(side * 21, R + 0.6, 7, 1.2, 14, 1.2, S.root, CFrame.Angles(0, 0, math.rad(side * 5)))
		lantern(put(side * 21, R + 1.6, 13), 1.3, side < 0)
	end
	-- Root room: a table, a shelf, moss and a lamp.
	lantern(put(0, 0, 18), 2, true)
	drum(put(180, R - 9, 1.2), 2.4, 4.5, S.root)
	ring(110, R - 4, 3, 6, 6, 1.4, S.plank)

	sink.group(id .. "_Treppe")
	for step = 1, count do
		local angle = first + (step - 0.5) * turn
		ring(
			angle,
			(R + inner) / 2 - 0.5,
			step - 0.6,
			2 * inner * math.tan(math.rad(turn / 2)) + 0.5,
			1.2,
			inner - R + 1,
			S.step
		)
		if step % 3 == 1 and step + 3 <= count + 1 then
			local a = put(angle, inner - 0.6, step)
			railing(a, put(angle + 3 * turn, inner - 0.6, step + 3), true)
			if step % 6 == 1 then
				lantern(a + Vector3.new(0, 4.3, 0), 0.9, false)
			end
		end
	end

	-- Deck: an outer ring of 18 sections and an inner ring that leaves the stair open.
	sink.group(id .. "_Plattform")
	for index = 0, 17 do
		local angle = index * 20 + 10
		ring(
			angle,
			(inner + outer) / 2,
			P - 0.75 - index % 2 * 0.05,
			2 * outer * math.tan(math.rad(10)),
			1.5,
			outer - inner,
			S.plank
		)
		local open = false
		for _, bridge in shape.bridges do
			open = open or angle == bridge or math.abs(angle - bridge) < 10
		end
		if not open then
			railing(put(angle - 10, outer - 1, P), put(angle + 10, outer - 1, P), true)
		end
		if index % 2 == 0 then
			lantern(put(angle - 10, outer - 1, P + 4.4), 1.1, index % 6 == 0)
		end
		if index % 3 == 0 then
			if angle < 100 then
				beam(put(angle, R - 1, P - 16), put(angle, outer - 5, P - 1.5), 1.8, S.root)
			else -- a strut would block the stair here: hung from the trunk
				beam(put(angle + 10, R - 2, P + 26), put(angle + 10, outer - 1, P + 3), 0.6, S.barkDark)
			end
			lantern(put(angle, outer - 2, P - 4), 1.2, false)
		end
	end
	for index = 0, 11 do
		local angle = top + index * 20 + 10
		ring(
			angle,
			(R + inner) / 2 - 0.25,
			P - 0.8 - index % 2 * 0.05,
			2 * (R + inner) / 2 * math.tan(math.rad(10)) + (if index == 0 then 0 else 1.6),
			1.5,
			inner - R + 1.5,
			S.plank
		)
	end
	for index = 0, 5 do
		railing(put(hole + index * 20, inner + 0.6, P), put(hole + index * 20 + 20, inner + 0.6, P), true)
	end
	railing(put(hole, R, P), put(hole, inner + 0.6, P), false)

	-- Three small houses, their doors towards the trunk.
	sink.group(id .. "_Haeuser")
	for index, angle in { 0, 80, 160 } do
		local base = outward(angle, shape.house, P)
		local function piece(class, x, y, out, sx, sy, sz, look, spin)
			return sink.add(
				class,
				nil,
				Vector3.new(sx, sy, sz),
				base * CFrame.new(x, y, -out) * (spin or CFrame.identity),
				look
			)
		end
		piece("Part", 0, 6.75, 6, 14, 13.5, 0.8, S.pale)
		for _, side in { -1, 1 } do
			piece("Part", side * 6.6, 6.75, 0, 0.8, 13.5, 11.2, S.pale)
			piece("Part", side * 5.6, 6.75, -6, 2.8, 13.5, 0.8, S.pale)
			piece("Part", side * 7.1, 7, 0, 0.3, 3.4, 2, S.amber)
			-- Steep gable: two wedges back to back.
			piece(
				"WedgePart",
				side * 4,
				21,
				0,
				13.6,
				15,
				8,
				S.roof,
				CFrame.Angles(0, math.rad(side * -90), 0)
			)
			piece("Part", side * 6.9, 1, -6.2, 0.9, 2, 0.9, S.rail)
		end
		piece("Part", 0, 12.8, -6, 8.4, 1.4, 0.8, S.pale)
		piece("Part", 0, 30, 0, 0.7, 4, 0.7, S.rail)
		lantern((base * CFrame.new(0, 11.4, 0)).Position, 1.2, index == 2)
		piece("Part", 4.2, 1.2, 3.6, 3.4, 2.4, 3, S.plank)
	end

	sink.group(id .. "_Krone")
	for index = 0, shape.canopy - 1 do
		local share = index / (shape.canopy - 1)
		local angle = index * 137.5
		local radius = (if share < 0.75 then 38 else 14) * (0.55 + index % 4 * 0.22) * R / 16
		local y = shape.height * (0.6 + 0.4 * share)
		local crown = put(angle, radius, y)
		ball(crown, 26 + index * 11 % 23, S.leaf[index % #S.leaf + 1])
		if index % 5 == 0 and share < 0.75 then
			beam(put(angle, 2, y - 34), crown, 4.5 - share * 2, S.barkDark)
		end
	end

	-- Rope bridges to the neighbour trees.
	for number, bridge in shape.bridges do
		sink.group(id .. "_Bruecke_" .. number)
		local cx, cz = neighbourSpot(shape, site, bridge)
		local low = groundY(cx, cz) or site.y
		local centre = Vector3.new(cx, site.y, cz)
		local span = NEIGHBOUR.gap
		local function rope(t)
			return put(bridge, outer - 1 + (span + 2) * t, P - 10 * t * (1 - t) + 0.05)
		end
		local sideways = outward(bridge, 0, 0).RightVector
		for index = 0, 11 do
			local a, b = rope(index / 12), rope((index + 1) / 12)
			sink.add(
				"Part",
				nil,
				Vector3.new(9, 0.7, (b - a).Magnitude + 0.25),
				CFrame.lookAt((a + b) / 2, b) * CFrame.new(0, -0.35, 0),
				S.step
			)
			if index % 2 == 0 then
				local c = rope((index + 2) / 12)
				for _, side in { -1, 1 } do
					local off = sideways * (side * 4.6)
					beam(a + off + Vector3.new(0, 3.4, 0), c + off + Vector3.new(0, 3.4, 0), 0.45, S.rope)
					beam(a + off + Vector3.new(0, 1.7, 0), c + off + Vector3.new(0, 1.7, 0), 0.4, S.rope)
				end
			end
		end
		for _, t in { 0, 1 } do
			for _, side in { -1, 1 } do
				local foot = rope(t) + sideways * (side * 5)
				sink.add("Part", nil, Vector3.new(1, 5, 1), CFrame.new(foot + Vector3.new(0, 2.5, 0)), S.rail)
				lantern(foot + Vector3.new(0, 5.6, 0), 1.1, false)
			end
		end
		-- Neighbour: a slimmer tree with one round deck.
		local r, h = NEIGHBOUR.trunk, NEIGHBOUR.height
		local foot = low - site.y - 4
		drum(centre + Vector3.new(0, (foot + P + 20) / 2, 0), P + 20 - foot, 2 * r, S.bark)
		drum(centre + Vector3.new(0, (P + 20 + h) / 2, 0), h - P - 20, 1.4 * r, S.bark)
		drum(centre + Vector3.new(0, P - 0.75, 0), 1.5, 2 * NEIGHBOUR.inner, S.plank)
		local function around(angle, radius, y)
			local x, z = polar(site.yaw + bridge + 180 + angle, radius)
			return centre + Vector3.new(x, y, z)
		end
		for index = 0, 10 do -- the twelfth section faces the bridge
			local angle = 15 + index * 30
			railing(around(angle, NEIGHBOUR.inner - 1, P), around(angle + 30, NEIGHBOUR.inner - 1, P), true)
			if index % 3 == 1 then
				lantern(around(angle, NEIGHBOUR.inner - 1, P + 4.4), 1.1, index == 4)
				beam(around(angle, r - 1, P - 12), around(angle, NEIGHBOUR.inner - 4, P - 1.5), 1.4, S.root)
			end
		end
		for index = 0, 12 do
			local crown =
				around(index * 137.5, if index < 9 then 10 + index % 3 * 7 else 5, h * (0.7 + index * 0.028))
			ball(crown, 19 + index * 5 % 13, S.leaf[(index + number) % #S.leaf + 1])
		end
		sink.group(id .. "_Marker_" .. number)
		sink.chest(id .. "_Krone", around(0, -17, P), true)
	end

	-- Flowers around the foot.
	sink.group(id .. "_Blumen")
	for index = 0, 23 do
		local p = put(index * 137.5, inner + 27 + index * 5 % 23, 0)
		local y = groundY(p.X, p.Z)
		if y then
			drum(
				Vector3.new(p.X, y + 0.5, p.Z),
				0.3,
				1 + index % 3 * 0.4,
				if index % 2 == 0 then S.flowerGold else S.flowerWhite
			)
		end
	end

	-- Guards: five on the wide railed deck, two on the ground before the root door.
	sink.group(id .. "_Marker")
	local deck = {}
	for _, angle in { 40, 120, 195, 325 } do
		table.insert(deck, put(angle, (inner + outer) / 2, P))
	end
	table.insert(deck, put(100, (R + inner) / 2, P))
	local boss = if shape == LARGE then true else nil
	sink.camp(id .. "_Krone", deck, { Boss = boss, GuardKind = "bandit", WanderRadius = 3, LeashRange = 14 })
	sink.chest(id .. "_Krone", put(80, shape.house + 2, P), true)
	local gateGuards = {}
	for _, side in { -1, 1 } do
		local p = put(side * 14, inner + 20, 0)
		table.insert(gateGuards, Vector3.new(p.X, groundY(p.X, p.Z) or site.y, p.Z))
	end
	sink.camp(id .. "_Wurzel", gateGuards, { GuardKind = "bandit", WanderRadius = 8, LeashRange = 50 })
	sink.chest(id .. "_Wurzel", put(250, R - 7, 0), true)
end

-- The low ring wall of the main settlement; the gate faces south-west.
local function buildRingWall(sink, site, id)
	sink.group(id .. "_Ringwall")
	local function ringSpot(angle, radius)
		local x, z = polar(angle, radius)
		return site.x + x, site.z + z
	end
	local width = 2 * WALL_RADIUS * math.tan(math.rad(5)) + 0.6
	local function frame(angle, radius, y)
		local x, z = ringSpot(angle, radius)
		local ox, oz = polar(angle, 1)
		return CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(x + ox, y, z + oz))
	end
	for index = 0, 35 do
		local angle = index * 10 + 5
		if angle ~= GATE then
			local low, high = math.huge, -math.huge
			for _, off in { -5, 0, 5 } do
				local y = groundY(ringSpot(angle + off, WALL_RADIUS)) or site.y
				low, high = math.min(low, y), math.max(high, y)
			end
			local top = high + 8
			sink.add(
				"Part",
				nil,
				Vector3.new(width, top - low + 3, 4),
				frame(angle, WALL_RADIUS, (top + low - 3) / 2),
				S.stone
			)
			sink.add("Part", nil, Vector3.new(width, 1, 5.4), frame(angle, WALL_RADIUS, top + 0.5), S.pale)
			if index % 3 == 0 then
				sink.add(
					"Part",
					"Ball",
					Vector3.one * 1.8,
					frame(angle, WALL_RADIUS, top + 1.9),
					if index % 2 == 0 then S.silver else S.amber
				)
			end
		end
	end
	local gx, gz = ringSpot(GATE, WALL_RADIUS)
	local base = groundY(gx, gz) or site.y
	local gate = frame(GATE, WALL_RADIUS, base)
	for _, side in { -1, 1 } do
		sink.add("Part", nil, Vector3.new(5, 30, 6), gate * CFrame.new(side * 14, 11, 0), S.stone)
		sink.add(
			"WedgePart",
			nil,
			Vector3.new(4, 10, 14),
			gate * CFrame.new(side * 7, 27, 0) * CFrame.Angles(0, math.rad(side * -90), 0),
			S.pale
		)
		local bulb =
			sink.add("Part", "Ball", Vector3.one * 2.4, gate * CFrame.new(side * 14, 27.4, 0), S.amber)
		sink.light(bulb, 34, 1.2, Color3.fromRGB(255, 222, 160))
	end
	sink.add("Part", nil, Vector3.new(28, 2, 4), gate * CFrame.new(0, 21, 0), S.pale)
	local guards = {}
	for _, off in { -4, 0, 4 } do
		local x, z = ringSpot(GATE + off, WALL_RADIUS - 24)
		table.insert(guards, Vector3.new(x, groundY(x, z) or site.y, z))
	end
	sink.camp(id .. "_Tor", guards, { GuardKind = "bandit", WanderRadius = 8, LeashRange = 60 })
	local cx, cz = ringSpot(GATE + 14, WALL_RADIUS - 14)
	sink.chest(id .. "_Tor", Vector3.new(cx, groundY(cx, cz) or site.y, cz), false)
end

local function judgeTree(blocked, centre, x, z, yaw)
	local shape = shapeOf(centre)
	local reason = blocked(x, z, if centre.main then WALL_RADIUS + 10 else shape.outer + 30)
	if reason then
		return nil, reason
	end
	local low, high = math.huge, -math.huge
	local function sample(px, pz)
		local y = groundY(px, pz)
		if y == nil then
			return false
		end
		low, high = math.min(low, y), math.max(high, y)
		return true
	end
	for index = 0, 8 do
		local ox, oz = polar(index * 45, if index == 8 then 0 else shape.inner + 5)
		if not sample(x + ox, z + oz) then
			return nil, "water or lava"
		end
	end
	if high - low > 6 then
		return nil, "not flat enough"
	end
	local site = { x = x, y = high + 0.2, z = z, yaw = yaw }
	for _, bridge in shape.bridges do
		local nx, nz = neighbourSpot(shape, site, bridge)
		local y = groundY(nx, nz)
		reason = blocked(nx, nz, NEIGHBOUR.inner + 20)
		if y == nil or math.abs(y - site.y) > shape.deck - 14 or reason then
			return nil, reason or "no ground for the neighbour tree"
		end
	end
	if centre.main then
		for index = 0, 35 do
			local ox, oz = polar(index * 10, WALL_RADIUS)
			if not sample(x + ox, z + oz) then
				return nil, "water below the ring wall"
			end
		end
		if high - low > 30 then
			return nil, "ring wall too steep"
		end
	end
	return site
end

local function findTree(blocked, centre, order)
	local saved = savedSite("elves", centre.id)
	if saved then
		return saved
	end
	local last = "none"
	for reach = 0, 120, 30 do
		for step = 0, if reach == 0 then 0 else 7 do
			local ox, oz = polar(step * 45, reach)
			for turn = 0, if centre.main then 0 else 11 do
				local yaw = if centre.main then GATE else (order * 70 + turn * 30) % 360
				local site, reason = judgeTree(blocked, centre, centre.x + ox, centre.z + oz, yaw)
				if site then
					return site
				end
				last = reason
				breathe()
			end
		end
	end
	return nil, last
end

local function treeInside(centre, site)
	local shape = shapeOf(centre)
	local radius = if centre.main then WALL_RADIUS + 6 else shape.outer + 6
	return function(x, z, pad)
		if (x - site.x) ^ 2 + (z - site.z) ^ 2 <= (radius + pad) ^ 2 then
			return true
		end
		for _, bridge in shape.bridges do
			local nx, nz = neighbourSpot(shape, site, bridge)
			if segmentDistance(site.x, site.z, nx, nz, x, z) <= 10 + pad then
				return true
			elseif (x - nx) ^ 2 + (z - nz) ^ 2 <= (NEIGHBOUR.inner + 4 + pad) ^ 2 then
				return true
			end
		end
		return false
	end
end

-- ---------------------------------------------------------------------------------------------- public functions

local function guardRun(region)
	if ROOTS[region] == nil then
		return "unknown region " .. tostring(region) .. ' (use "dwarves" or "elves")'
	end
	if game:GetService("RunService"):IsRunning() then
		return "run this in Edit mode, not during a playtest"
	end
	return nil
end

-- All sites of a region: { { id, site, centre } } and { { id, reason } }.
local function findSites(region)
	if workspace:FindFirstChild("VierReiche") == nil then
		return nil, "workspace.VierReiche is missing: places and roads could not be avoided"
	end
	local blocked, problem = readObstacles()
	if blocked == nil then
		return nil, problem
	end
	local found, skipped = {}, {}
	if region == "dwarves" then
		local site, reason = findFortress(blocked)
		if site then
			table.insert(found, { id = "Nachtstollen", site = site })
		else
			table.insert(skipped, { id = "Nachtstollen", reason = reason })
		end
	else
		for order, centre in ELF_SITES do
			local site, reason = findTree(blocked, centre, order)
			if site then
				table.insert(found, { id = centre.id, site = site, centre = centre })
			else
				table.insert(skipped, { id = centre.id, reason = reason })
			end
		end
	end
	if #found == 0 then
		return nil, "no usable site: " .. tostring(skipped[1] and skipped[1].reason)
	end
	return found, skipped
end

local function construct(sink, entry)
	if entry.centre == nil then
		buildFortress(sink, entry.site)
	else
		buildTree(sink, shapeOf(entry.centre), entry.site, entry.id)
		if entry.centre.main then
			buildRingWall(sink, entry.site, entry.id)
		end
	end
end

local function report(sink, found, skipped)
	local sites = {}
	for _, entry in found do
		table.insert(
			sites,
			{ id = entry.id, x = entry.site.x, y = entry.site.y, z = entry.site.z, yaw = entry.site.yaw }
		)
	end
	return {
		ok = true,
		sites = sites,
		skipped = skipped,
		parts = sink.parts,
		lights = sink.lights,
		guards = sink.guards,
		chests = sink.chests,
	}
end

function M.preview(region)
	local problem = guardRun(region)
	if problem then
		return fail(problem)
	end
	local found, skipped = findSites(region)
	if found == nil then
		return fail(skipped)
	end
	local sink = newSink(nil, true)
	for _, entry in found do
		construct(sink, entry)
	end
	return report(sink, found, skipped)
end

function M.build(region)
	local problem = guardRun(region)
	if problem then
		return fail(problem)
	end
	local root = workspace:FindFirstChild(ROOTS[region])
	if root and #root:GetChildren() > 0 then
		return fail("workspace." .. ROOTS[region] .. " is not empty: clear(region) first")
	end
	local found, skipped = findSites(region)
	if found == nil then
		return fail(skipped)
	end
	if root == nil then
		root = Instance.new("Folder")
		root.Name = ROOTS[region]
		root.Parent = workspace
	end
	local sink = newSink(root, false)
	local insides = {}
	for _, entry in found do
		root:SetAttribute("Site_" .. entry.id, encodeSite(entry.site))
		table.insert(
			insides,
			if entry.centre then treeInside(entry.centre, entry.site) else fortressInside(entry.site)
		)
	end
	local removed = clearPlants(function(x, z, pad)
		for _, inside in insides do
			if inside(x, z, pad) then
				return true
			end
		end
		return false
	end)
	for _, entry in found do
		if entry.centre == nil then
			carveFortress(entry.site)
		end
		construct(sink, entry)
	end
	local result = report(sink, found, skipped)
	result.plantsRemoved = removed
	return result
end

function M.clear(region)
	local problem = guardRun(region)
	if problem then
		return fail(problem)
	end
	local root = workspace:FindFirstChild(ROOTS[region])
	local removed = 0
	for _, child in if root then root:GetChildren() else {} do
		child:Destroy()
		removed += 1
		breathe()
	end
	return { ok = true, removed = removed } -- the empty folder keeps the site attributes
end

function M.size()
	local service = game:GetService("SerializationService")
	local out = { ok = true, total = 0 }
	for region, name in ROOTS do
		out[region] = 0
		local root = workspace:FindFirstChild(name)
		if root then
			local ok, result = pcall(function()
				return buffer.len(service:SerializeInstancesAsync({ root })) / 1000000
			end)
			if not ok then
				return fail(string.format("size of %s could not be measured: %s", name, tostring(result)))
			end
			out[region] = result
			out.total += result
		end
		task.wait()
	end
	return out
end

return M
