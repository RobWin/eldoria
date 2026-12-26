--[[
	Eldoria - dresses the inside of the dwarf fortress "Nachtstollen" of the combined place "Vier Reiche" with the Blender
	dwarf kit, warm light and four small houses (Studio tool, NOT shipped, not mapped in any project file). Edit mode only.

	  local H = require(game.ServerStorage._VR_Tools.DwarfHalls)
	  H.plan()    -> { ok, placements, meshes, parts, lights, shadowLights, houses, ... }   writes nothing
	  H.build()   -> the same, plus hiddenParts and dimmedLights
	  H.clear()   -> { ok, removed, restoredParts, restoredLights }
	  H.layout()  -> footprints, guards and chests in the local frame (for the test and the floor plan)

	NEEDS   vr_strongholds build("dwarves") (attribute Site_Nachtstollen) and vr_kitplace prepare() (ServerStorage.VR_KitLib).
	OUTPUT  workspace.VierReiche_Hallen, one folder per room. Kit meshes are visual only; the houses, their furniture and
	        the open door leaves have collision parts of their own. Deterministic, no random numbers.
	HIDING  In the *_Ausbau folders of VierReiche_Festung only: pillars, braziers, the pale light shafts with their ceiling
	        panels, and the emblem behind the throne get Transparency 1, the cool spot lights are switched off. Old values
	        are kept in HallenPrevTransparency / HallenPrevEnabled and restored by clear. Walls, floors and ceilings are
	        never touched, so they keep stopping the camera (it ignores parts with a transparency of 0.25 or more).
	        Clear the halls BEFORE the fortress is rebuilt.
	MARKERS Same contract as vr_strongholds: EnemyCamp with GuardSite and SpawnPoint children, LootContainer with Authored.

	Local frame as in vr_strongholds: x to the right, y up from the gate floor, d into the mountain.
	Lune test: tests/studio-tools/dwarfhalls.test.luau
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")
local FORTRESS, SITE = "VierReiche_Festung", "Site_Nachtstollen"
local OUT, LIB = "VierReiche_Hallen", "VR_KitLib"
local KEEP, KEEP_LIGHT = "HallenPrevTransparency", "HallenPrevEnabled"
local CAPS = { meshes = 1400, parts = 500, lights = 48, shadowLights = 4 }

-- Same numbers as ROOMS in vr_strongholds. relief = depth scale of the wall panels (their front is 3 studs deep);
-- doors { side, at, width, height }; gaps { side, at, half width } stay bare, for the runes on the wall.
local ROOMS = {
	{
		name = "Torhalle",
		x0 = -50,
		x1 = 50,
		d0 = 84,
		d1 = 174,
		h = 50,
		relief = 0.4,
		portals = true,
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
		relief = 0.4,
		portals = true,
		ledge = 14, -- cornice of battlement pieces below the ceiling
		doors = {
			{ "front", 0, 20, 30 },
			{ "back", 0, 16, 24 },
			{ "left", 210, 10, 14 },
			{ "left", 296, 10, 14 },
			{ "right", 210, 10, 14 },
			{ "right", 296, 10, 14 },
		},
	},
	{
		name = "Thronsaal",
		x0 = -35,
		x1 = 35,
		d0 = 332,
		d1 = 402,
		h = 50,
		relief = 0.25,
		portals = true,
		doors = { { "front", 0, 16, 24 } },
	},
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
		passage = true,
		doors = { { "right", 140, 10, 12 } },
		gaps = { { "left", 40, 1.5 }, { "left", 76, 1.5 }, { "left", 112, 1.5 } },
	},
	{ name = "Quergang", x0 = -85, x1 = -54, d0 = 134, d1 = 146, h = 14, passage = true, doors = {} },
}

-- Pillars of vr_strongholds: x (both sides), d, height, width.
local PILLARS = {
	{ group = "Torhalle", x = { 30 }, d = { 98, 119, 161 }, h = 50, wide = 6 },
	{
		group = "GrosseHalle",
		x = { 26, 50 },
		d = { 184, 199, 221, 236, 270, 285, 307, 322 },
		h = 80,
		wide = 7,
	},
	{ group = "Thronsaal", x = { 22 }, d = { 348, 372 }, h = 50, wide = 6 },
}
local BRAZIERS = {
	{ group = "Torhalle", x = 14, d = { 129 } },
	{ group = "GrosseHalle", x = 38, d = { 230, 313 } },
	{ group = "Thronsaal", x = 11, d = { 370 } },
}
local SHAFTS = { x = 13, d = { 223, 281 } }

-- Floor fields { room, x0, x1, d0, d1, y } tiled with slabs.
local FLOORS = {
	{ "Torhalle", -50, 50, 84, 174, 0 },
	{ "GrosseHalle", -75, 75, 178, 244, 0 },
	{ "GrosseHalle", -75, 75, 260, 328, 0 },
	{ "GrosseHalle", -6.8, 6.8, 244, 260, 0 },
	{ "GrosseHalle", 65, 75, 244, 260, 0 },
	{ "Thronsaal", -35, 35, 332, 402, 0 },
	{ "Thronsaal", -14, 14, 384, 402, 4 },
	{ "Schmiede", -129, -79, 182, 238, 0 },
	{ "Ruestkammer", -129, -79, 268, 324, 0 },
	{ "Gruft", 79, 129, 182, 238, 0 },
	{ "Archiv", 79, 129, 268, 324, 0 },
	{ "Quartier", 54, 104, 96, 164, 0 },
	{ "Seitengang", -101, -89, 10, 148, 0 },
	{ "Quergang", -85, -54, 134, 146, 0 },
}

-- Houses in the side strips of the great hall. Only the four corners fit: between the side doors and the lava cleft the
-- guards at d 226 / 280 and the ramp exit need the floor. The pillars stand too close for a door towards the nave, so
-- every door faces the court in front of a side door. House frame: u from the door inwards, v from the nave to the wall.
-- The depth fills the strip from the end of the hall to the lamps, which stand at the edge of the free court (d 205 / 301).
local HOUSE =
	{ near = 57, width = 18, depth = 24, wall = 16, doorFrom = 4.5, doorTo = 13.5, doorHeight = 11.5 }
local HOUSES = {
	{ id = "Haus_Sued_links", side = -1, door = 202, into = -1, loot = "Haeuser_Sued" },
	{ id = "Haus_Sued_rechts", side = 1, door = 202, into = -1 },
	{ id = "Haus_Nord_links", side = -1, door = 304, into = 1 },
	{ id = "Haus_Nord_rechts", side = 1, door = 304, into = 1, loot = "Haeuser_Nord" },
}
local HOUSE_CHEST = { u = 8.5, v = 4 }

-- Five extra guards in the aisles between the pillar rows.
local CAMPS = {
	{ id = "Haeuser_Sued", spots = { { -38, 210 }, { 38, 210 } } },
	{ id = "Haeuser_Nord", spots = { { -38, 296 }, { 38, 296 }, { 0, 318 } } },
}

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

local S = {
	wall = style("Slate", 74, 72, 74),
	roof = style("Slate", 58, 54, 54),
	trim = style("Granite", 96, 100, 110),
	iron = style("Metal", 62, 64, 70),
	gold = style("Metal", 196, 154, 66),
	wood = style("WoodPlanks", 92, 66, 44),
	woodDark = style("WoodPlanks", 66, 48, 34),
	linen = style("Fabric", 158, 140, 108),
	blanket = style("Fabric", 104, 40, 34, { ghost = true }),
	rug = style("Fabric", 96, 38, 34, { ghost = true }),
	flame = style("Neon", 255, 158, 66, { ghost = true, noShadow = true }),
	collider = style("SmoothPlastic", 255, 0, 255, { noShadow = true, transparency = 1 }),
}
local TORCH = Color3.fromRGB(255, 164, 84)
local HEARTH = Color3.fromRGB(255, 136, 62)

local function turnY(degrees)
	return CFrame.Angles(0, math.rad(degrees), 0)
end

local function abs(v)
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

local function near(a, b)
	return math.abs(a - b) < 0.1
end

local function guardRun()
	if game:GetService("RunService"):IsRunning() then
		return "run this in Edit mode, not during a playtest"
	end
	return nil
end

local function readFrame()
	local root = workspace:FindFirstChild(FORTRESS)
	local text = root and root:GetAttribute(SITE)
	if type(text) ~= "string" then
		return nil, "workspace." .. FORTRESS .. " with the attribute " .. SITE .. " is missing"
	end
	local n = string.split(text, ",")
	local x, y, z, yaw = tonumber(n[1]), tonumber(n[2]), tonumber(n[3]), tonumber(n[4])
	if not (x and y and z and yaw) then
		return nil, SITE .. " cannot be read"
	end
	local F = CFrame.new(x, y, z) * turnY(yaw)
	-- The attribute must describe the built rooms: the ceiling of the great hall has to sit where it says.
	local hall = root:FindFirstChild("GrosseHalle")
	local ceiling = F * Vector3.new(0, 81.5, -253)
	for _, part in if hall then hall:GetChildren() else {} do
		if part:IsA("BasePart") and (part.CFrame.Position - ceiling).Magnitude < 0.1 then
			return F, nil, root
		end
	end
	return nil, "the great hall does not stand at its stored site: rebuild the fortress first"
end

-- Everything goes into a detached folder; the workspace is only changed after all checks.
local function newStage(F, lib)
	local out = Instance.new("Folder")
	out.Name = OUT
	local stage = {
		out = out,
		folder = out,
		modules = {},
		placements = 0,
		meshes = 0,
		parts = 0,
		lights = 0,
		shadowLights = 0,
		guards = 0,
		chests = 0,
	}
	function stage.group(name)
		local folder = out:FindFirstChild(name)
		if folder == nil then
			folder = Instance.new("Folder")
			folder.Name = name
			folder.Parent = out
		end
		stage.folder = folder
	end
	-- yaw 0 looks out of the mountain (-d), 90 to +x, 180 into the mountain, -90 to -x.
	function stage.kit(name, x, y, d, yaw, sx, sy, sz)
		local id = "env-dwarfkit-" .. name
		local model = lib:FindFirstChild(id)
		if model == nil then
			error("module " .. id .. " is not in ServerStorage." .. LIB .. ": run KitPlace.prepare()", 0)
		end
		local frame = F * CFrame.new(x, y, -d) * turnY(yaw or 0)
		local by = Vector3.new(sx or 1, sy or 1, sz or 1)
		for _, source in model:GetChildren() do
			local part = source:Clone()
			local cf = source.CFrame
			local turn = cf - cf.Position
			part.Size = source.Size * abs(turn:VectorToObjectSpace(by))
			part.CFrame = frame * CFrame.new(cf.Position * by) * turn
			part.Parent = stage.folder
			stage.meshes += 1
		end
		stage.modules[name] = (stage.modules[name] or 0) + 1
		stage.placements += 1
		breathe()
	end
	function stage.block(frame, size, look)
		local part = Instance.new("Part")
		part.Anchored = true
		part.CanTouch = false
		part.Size = size
		part.CFrame = F * frame
		part.Material = look.material
		part.Color = look.color
		part.Transparency = look.transparency or 0
		part.CastShadow = not look.noShadow
		if look.ghost then
			part.CanCollide = false
			part.CanQuery = false
		end
		part.Parent = stage.folder
		stage.parts += 1
		breathe()
		return part
	end
	function stage.box(x0, x1, y0, y1, d0, d1, look)
		return stage.block(
			CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, -(d0 + d1) / 2),
			Vector3.new(math.abs(x1 - x0), y1 - y0, math.abs(d1 - d0)),
			look
		)
	end
	function stage.light(part, range, brightness, color, shadows)
		local light = Instance.new("PointLight")
		light.Range = range
		light.Brightness = brightness
		light.Color = color
		light.Shadows = shadows == true
		light.Parent = part
		stage.lights += 1
		stage.shadowLights += if shadows then 1 else 0
	end
	function stage.marker(tag, name, x, d, parent, attributes)
		local part = Instance.new("Part")
		part.Name = name
		part.Size = Vector3.new(2, 1, 2)
		part.CFrame = CFrame.new((F * CFrame.new(x, 0, -d)).Position + Vector3.yAxis)
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
		part.Transparency = 1
		for key, value in attributes do
			part:SetAttribute(key, value)
		end
		if tag then
			part:AddTag(tag)
		end
		part.Parent = parent
		return part
	end
	return stage
end

-- ---------------------------------------------------------------------------------------------- walls and floors

local function dressWall(stage, room, side)
	local along = side == "left" or side == "right"
	local from, to = if along then room.d0 else room.x0, if along then room.d1 else room.x1
	local relief = room.relief or 0.2
	local function put(name, at, y, sx, sy, sz)
		if side == "front" then
			stage.kit(name, at, y, room.d0, 180, sx, sy, sz)
		elseif side == "back" then
			stage.kit(name, at, y, room.d1, 0, sx, sy, sz)
		elseif side == "left" then
			stage.kit(name, room.x0, y, at, 90, sx, sy, sz)
		else
			stage.kit(name, room.x1, y, at, -90, sx, sy, sz)
		end
	end
	local function run(name, a, b, y0, y1, width, height)
		if b - a < 1 or y1 - y0 < 2 then
			return
		end
		local sy = (y1 - y0) / height
		local count = math.max(1, math.round((b - a) / (width * math.clamp(sy, 0.5, 1.2))))
		local step = (b - a) / count
		for index = 1, count do
			put(name, a + step * (index - 0.5), y0, step / width, sy, relief)
		end
	end
	local top = room.h - (room.ledge or 0)
	local openings = {}
	for _, door in room.doors do
		if door[1] == side then
			local wide, high = door[3], door[4]
			if room.passage then
				table.insert(openings, { door[2], wide / 2, high })
			else
				-- The gate portal has an opening of 24 x 34 and is 54.6 wide and 57.6 high.
				local sx, sy = wide / 24, math.min(high / 34, room.h / 57.6)
				put("gate-portal", door[2], 0, sx, sy, 0.2)
				table.insert(openings, { door[2], 27.3 * sx, 57.6 * sy })
			end
		end
	end
	for _, gap in room.gaps or {} do
		if gap[1] == side then
			table.insert(openings, { gap[2], gap[3], top })
		end
	end
	local cursor = from
	for _, opening in openings do -- in ascending order per side
		run("wall-panel", cursor, opening[1] - opening[2], 0, top, 22, 57)
		run("wall-panel", opening[1] - opening[2], opening[1] + opening[2], opening[3], top, 22, 57)
		cursor = opening[1] + opening[2]
	end
	run("wall-panel", cursor, to, 0, top, 22, 57)
	if room.ledge then
		run("battlement-ledge", from, to, top, room.h, 24, 13.4)
	end
end

local function dressRooms(stage)
	for _, room in ROOMS do
		stage.group(room.name)
		-- The short ends of a passage are doors from wall to wall.
		local quer = room.x1 - room.x0 > room.d1 - room.d0
		local sides = { "front", "back", "left", "right" }
		if room.passage then
			sides = if quer then { "front", "back" } else { "left", "right" }
		end
		for _, side in sides do
			dressWall(stage, room, side)
		end
	end
	for _, field in FLOORS do
		stage.group(field[1])
		local wide, deep = field[3] - field[2], field[5] - field[4]
		local nx, nd = math.max(1, math.round(wide / 26)), math.max(1, math.round(deep / 20))
		for ix = 1, nx do
			for id = 1, nd do
				local x = field[2] + wide * (ix - 0.5) / nx
				local d = field[4] + deep * (id - 0.5) / nd
				stage.kit("floor-slab", x, field[6], d, 0, wide / nx / 26, 1, deep / nd / 20)
			end
		end
	end
	for _, row in PILLARS do
		stage.group(row.group)
		local s = row.wide / 7
		for _, px in row.x do
			for _, side in { -1, 1 } do
				for _, d in row.d do
					local x, y0, y1 = side * px, 10 * s, row.h - 14 * s
					local shafts = math.round((y1 - y0) / 28)
					local tall = (y1 - y0) / shafts
					stage.kit("pillar-base", x, 0, d, 0, s, s, s)
					for index = 0, shafts - 1 do
						stage.kit("pillar-shaft", x, y0 + index * tall, d, 0, s, tall / 28, s)
					end
					stage.kit("pillar-capital", x, y1, d, 0, s, s, s)
				end
			end
		end
	end
	for _, row in BRAZIERS do
		stage.group(row.group)
		for _, d in row.d do
			stage.kit("brazier", -row.x, 0, d)
			stage.kit("brazier", row.x, 0, d)
		end
	end
end

-- An open leaf with a thin collision part. yaw 90 opens to +d, -90 to -d, 0 to +x, 180 to -x.
local function leaf(stage, x, d, yaw, width, height)
	stage.kit("door-leaf", x, 0, d, yaw, width / 12, height / 33, 0.4)
	stage.block(
		CFrame.new(x, 0, -d) * turnY(yaw) * CFrame.new(width / 2, height / 2, 0),
		Vector3.new(width, height, 0.4),
		S.collider
	)
end

-- A statue with a plinth that can be bumped into.
local function statue(stage, x, d, yaw, scale)
	stage.kit("statue-warrior", x, 0, d, yaw, scale, scale, scale)
	stage.box(x - 11 * scale, x + 11 * scale, 0, 30 * scale, d - 10 * scale, d + 10 * scale, S.collider)
end

local function furnishRooms(stage)
	stage.group("GrosseHalle")
	for _, side in { -1, 1 } do
		leaf(stage, side * 10.4, 179.6, 90, 10, 29.5)
	end
	stage.group("Thronsaal")
	for _, side in { -1, 1 } do
		leaf(stage, side * 8.4, 333.6, 90, 8, 23.5)
		statue(stage, side * 28.5, 337.5, 180, 0.4)
	end
	stage.kit("face-relief", 0, 5, 402, 0, 1.05, 1, 0.35)
	stage.group("Torhalle")
	for _, side in { -1, 1 } do
		statue(stage, side * 42, 90, 180, 0.45)
	end
	for _, room in
		{ { "Schmiede", -1, 210 }, { "Ruestkammer", -1, 296 }, { "Gruft", 1, 210 }, { "Archiv", 1, 296 } }
	do
		stage.group(room[1])
		for _, off in { -5.4, 5.4 } do
			leaf(stage, room[2] * 80.4, room[3] + off, if room[2] > 0 then 0 else 180, 5, 13.6)
		end
	end

	-- The quarters stay a dormitory: made beds, a locker for every bunk, a long rug.
	stage.group("Quartier")
	for _, off in { -5.4, 5.4 } do
		leaf(stage, 55.4, 130 + off, 0, 5, 12.6)
	end
	for _, x in { 64, 76, 88, 99 } do
		for _, d in { 100, 160 } do
			local inwards = if d < 130 then 1 else -1
			stage.box(
				x - 2.2,
				x + 2.2,
				2.2,
				2.45,
				d - 1.8 + inwards * 1.4,
				d + 1.8 + inwards * 1.4,
				S.blanket
			)
			stage.box(x - 2.1, x + 2.1, 6.8, 7.3, d - 3.3, d + 3.3, S.linen)
			stage.box(x - 2.2, x + 2.2, 7.3, 7.5, d - 1.8 + inwards * 1.4, d + 1.8 + inwards * 1.4, S.blanket)
			local at = d + inwards * 5.2
			stage.box(x - 1.6, x + 1.6, 0, 1.7, at - 1, at + 1, S.woodDark)
			stage.box(x - 1.7, x + 1.7, 1.7, 2, at - 1.1, at + 1.1, S.iron)
		end
	end
	stage.box(64, 88, 0.14, 0.24, 126, 134, S.rug)
end

-- ---------------------------------------------------------------------------------------------- light

local function chandelier(stage, x, d, ceiling, y, reach, range, shadows)
	stage.box(x - 0.2, x + 0.2, y, ceiling, d - 0.2, d + 0.2, S.iron)
	stage.box(x - reach, x + reach, y - 0.4, y + 0.4, d - 0.4, d + 0.4, S.iron)
	stage.box(x - 0.4, x + 0.4, y - 0.4, y + 0.4, d - reach, d + reach, S.iron)
	for _, side in { -1, 1 } do
		stage.box(x + side * reach - 0.6, x + side * reach + 0.6, y + 0.4, y + 2, d - 0.6, d + 0.6, S.flame)
		stage.box(x - 0.6, x + 0.6, y + 0.4, y + 2, d + side * reach - 0.6, d + side * reach + 0.6, S.flame)
	end
	local hub = stage.block(CFrame.new(x, y - 1, -d) * turnY(45), Vector3.new(1.8, 1.8, 1.8), S.gold)
	hub.CastShadow = false -- the light sits inside
	stage.light(hub, range, 1.9, TORCH, shadows)
end

local function sconce(stage, x, y, d, range)
	stage.box(x - 0.5, x + 0.5, y - 2.4, y, d - 0.5, d + 0.5, S.iron)
	local flame = stage.block(CFrame.new(x, y + 0.9, -d) * turnY(45), Vector3.new(1.2, 1.8, 1.2), S.flame)
	stage.light(flame, range, 1.5, TORCH)
end

local function lightRooms(stage)
	stage.group("GrosseHalle")
	for _, side in { -1, 1 } do
		for _, d in SHAFTS.d do
			chandelier(stage, side * SHAFTS.x, d, 80, 40, 6, 60, d == SHAFTS.d[1])
		end
		for _, d in { 199, 236, 270, 307 } do
			sconce(stage, side * 20.2, 14, d, 30)
		end
		for _, d in { 221, 285 } do
			sconce(stage, side * 55.8, 14, d, 30)
		end
	end
	stage.group("Torhalle")
	chandelier(stage, 0, 108, 50, 28, 5, 50, true)
	stage.group("Thronsaal")
	chandelier(stage, 0, 354, 50, 28, 5, 46, true)
	for _, side in { -1, 1 } do
		stage.group("Torhalle")
		sconce(stage, side * 24.9, 12, 119, 28)
		stage.group("Thronsaal")
		sconce(stage, side * 16.9, 12, 348, 28)
	end
	for _, room in ROOMS do
		if not room.passage and room.h < 30 then
			stage.group(room.name)
			chandelier(stage, (room.x0 + room.x1) / 2, (room.d0 + room.d1) / 2, room.h, 15.5, 2.6, 34, false)
		end
	end
	stage.group("Seitengang")
	for _, d in { 58, 96 } do
		sconce(stage, -90, 9, d, 20)
	end
end

-- ---------------------------------------------------------------------------------------------- houses

local function houseRect(house)
	local a, b = house.side * HOUSE.near, house.side * (HOUSE.near + HOUSE.width)
	local c = house.door + house.into * HOUSE.depth
	return {
		x0 = math.min(a, b),
		x1 = math.max(a, b),
		d0 = math.min(house.door, c),
		d1 = math.max(house.door, c),
	}
end

local function houseSpot(house, u, v)
	return house.side * (HOUSE.near + v), house.door + house.into * u
end

local function buildHouse(stage, house)
	stage.group(house.id)
	local U, V, H = HOUSE.depth, HOUSE.width, HOUSE.wall
	local far = U - 1.5 -- inner face of the end wall: bed and hearth stand against it
	local v0, v1, doorTop = HOUSE.doorFrom, HOUSE.doorTo, HOUSE.doorHeight
	local out = if house.into > 0 then 0 else 180 -- yaw that looks out of the door
	local nave = house.side * -90
	local function box(ua, ub, va, vb, ya, yb, look)
		local x0, d0 = houseSpot(house, ua, va)
		local x1, d1 = houseSpot(house, ub, vb)
		return stage.box(x0, x1, ya, yb, d0, d1, look)
	end
	local function kit(name, u, y, v, yaw, sx, sy, sz)
		local x, d = houseSpot(house, u, v)
		stage.kit(name, x, y, d, yaw, sx, sy, sz)
	end

	-- Shell: front with the door, nave side, far end, side to the hall wall, flat roof.
	box(0, 1, 0, v0, 0, H, S.wall)
	box(0, 1, v1, V, 0, H, S.wall)
	box(0, 1, v0, v1, doorTop, H, S.wall)
	box(1, U, 0, 1, 0, H, S.wall)
	box(far, U, 1, 16.5, 0, H, S.wall)
	box(1, U, 16.5, V, 0, H, S.wall)
	box(0, U, 0, V, H, H + 1, S.roof)

	-- Kit cladding: panels at a quarter of their size, gable above the door, parapet along the nave.
	for _, v in { v0 / 2, (v1 + V) / 2 } do
		kit("wall-panel", 0, 0, v, out, 4.5 / 22, H / 57, 0.25)
	end
	for index = 0, 3 do
		kit("wall-panel", (index + 0.5) * U / 4, 0, 0, nave, U / 4 / 22, H / 57, 0.25)
	end
	kit("crown-gable", 0.6, H - 0.4, V / 2, out, V / 52, 0.25, 0.25)
	local merlon = (U - 2.2) / 3
	for index = 0, 2 do
		kit("parapet", 2.2 + (index + 0.5) * merlon, H + 1, 0.7, nave, merlon / 10.35, 0.5, 0.6)
	end
	for _, v in { v0 - 0.1, v1 + 0.1 } do
		local x, d = houseSpot(house, 1, v)
		leaf(stage, x, d, house.into * 90, 4.4, 11.3)
	end
	for _, v in { 2, 16 } do
		kit("lamp-post", -2, 0, v, out, 0.75, 0.75, 0.75)
		box(-3, -1, v - 1, v + 1, 0, 7, S.collider)
	end
	stage.light(box(-2.2, -1.8, 15.8, 16.2, 6, 6.4, S.flame), 24, 1.4, TORCH)

	-- Bed.
	box(far - 7, far, 1.2, 6.2, 0, 1.4, S.wood)
	box(far - 6.7, far - 0.4, 1.5, 5.9, 1.4, 2.1, S.linen)
	box(far - 6.7, far - 2.6, 1.4, 6, 2.1, 2.35, S.blanket)
	box(far - 2, far - 0.5, 2.2, 5.2, 2.1, 2.7, S.linen)
	box(far - 0.4, far, 1.2, 6.2, 1.4, 4, S.woodDark)
	-- Hearth with chimney.
	box(far - 2, far, 8.5, 9.8, 0, 4.5, S.trim)
	box(far - 2, far, 12.7, 14, 0, 4.5, S.trim)
	box(far - 2.2, far, 8.3, 14.2, 4.5, 5.4, S.trim)
	box(far - 1.4, far, 9.3, 13.2, 5.4, H, S.wall)
	box(far - 1.6, far - 0.2, 10, 12.5, 0, 0.6, S.woodDark)
	stage.light(box(far - 1.3, far - 0.3, 10.4, 12.1, 0.6, 2.2, S.flame), 22, 1.7, HEARTH)
	-- Table with a stool and two cups.
	box(10.5, 14, 11, 15, 2.4, 2.8, S.wood)
	box(11.6, 12.9, 11.6, 12.2, 0, 2.4, S.woodDark)
	box(11.6, 12.9, 13.8, 14.4, 0, 2.4, S.woodDark)
	box(11.4, 13, 9, 10.4, 0, 1.6, S.wood)
	box(11.4, 11.9, 12, 12.5, 2.8, 3.5, S.gold)
	box(12.6, 13.1, 13.4, 13.9, 2.8, 3.5, S.gold)
	-- Shelf on the wall side.
	box(6, 7.5, 15.3, 16.5, 0, 7, S.woodDark)
	for _, y in { 0.4, 2.6, 4.8 } do
		box(2, 6, 15.3, 16.5, y, y + 0.3, S.wood)
		box(2.6, 5, 15.6, 16.4, y + 0.3, y + 1.5, if y == 2.6 then S.linen else S.iron)
	end
	box(1.6, 2, 15.3, 16.5, 0, 7, S.woodDark)
	box(8, 18, 6.8, 9, 0.14, 0.24, S.rug)
	-- A loot chest appears at the marker when the game runs; the other houses get a chest as furniture.
	if house.loot then
		local x, d = houseSpot(house, HOUSE_CHEST.u, HOUSE_CHEST.v)
		local site = "Nachtstollen_" .. house.loot
		stage.marker(
			"LootContainer",
			"LootContainer_" .. site,
			x,
			d,
			stage.folder,
			{ GuardSite = site, Authored = true }
		)
		stage.chests += 1
	else
		box(7, 10, 1.2, 3.4, 0, 1.6, S.wood)
		box(6.9, 10.1, 1.1, 3.5, 1.6, 2.2, S.woodDark)
		box(8.2, 8.8, 3.5, 3.7, 1.2, 2, S.gold)
	end
end

local function addGuards(stage)
	stage.group("Marker")
	for _, camp in CAMPS do
		assert(#camp.spots >= 1 and #camp.spots <= 5, "a camp has 1 to 5 SpawnPoints")
		local x, d = 0, 0
		for _, spot in camp.spots do
			x += spot[1] / #camp.spots
			d += spot[2] / #camp.spots
		end
		local site = "Nachtstollen_" .. camp.id
		local marker = stage.marker(
			"EnemyCamp",
			"EnemyCamp_" .. site,
			x,
			d,
			stage.folder,
			{ GuardSite = site, WanderRadius = 5, LeashRange = 60 }
		)
		for _, spot in camp.spots do
			stage.marker(nil, "SpawnPoint", spot[1], spot[2], marker, {})
			stage.guards += 1
		end
	end
end

-- ---------------------------------------------------------------------------------------------- hiding

-- The parts of the old look that the kit replaces, and the cool lights in them.
local function collectOld(F, root)
	local parts, lights = {}, {}
	local function sweep(group, expected, match)
		local folder = root:FindFirstChild(group .. "_Ausbau")
		local count = 0
		for _, part in if folder then folder:GetChildren() else {} do
			if part:IsA("BasePart") then
				local p = F:PointToObjectSpace(part.CFrame.Position)
				if match(part, math.abs(p.X), p.Y, -p.Z) then
					table.insert(parts, part)
					count += 1
				end
			end
		end
		if count ~= expected then
			error(
				string.format(
					"%s_Ausbau: %d old parts found, %d expected: rebuild the fortress",
					group,
					count,
					expected
				),
				0
			)
		end
	end
	for _, row in PILLARS do
		sweep(row.group, #row.x * #row.d * 2 * 6, function(_, x, _, d)
			for _, px in row.x do
				for _, pd in row.d do
					if near(x, px) and near(d, pd) then
						return true
					end
				end
			end
			return false
		end)
	end
	for _, row in BRAZIERS do
		sweep(row.group, #row.d * 2 * 3, function(_, x, _, d)
			return near(x, row.x) and table.find(row.d, math.round(d)) ~= nil
		end)
	end
	sweep("Thronsaal", 1, function(_, x, y, d)
		return near(x, 0) and near(y, 38) and near(d, 401)
	end)
	sweep("GrosseHalle", #SHAFTS.d * 2 * 3, function(part, x, _, d)
		if near(x, SHAFTS.x) and table.find(SHAFTS.d, math.round(d)) then
			for _, light in part:GetChildren() do
				if light:IsA("Light") then
					table.insert(lights, light)
				end
			end
			return true
		end
		return false
	end)
	return parts, lights
end

-- ---------------------------------------------------------------------------------------------- public functions

local function stageAll()
	local problem = guardRun()
	if problem then
		return nil, problem
	end
	local F, reason, root = readFrame()
	if F == nil then
		return nil, reason
	end
	local lib = ServerStorage:FindFirstChild(LIB)
	if lib == nil then
		return nil, "ServerStorage." .. LIB .. " is missing: run KitPlace.prepare() first"
	end
	local stage = newStage(F, lib)
	local ok, result = pcall(function()
		dressRooms(stage)
		furnishRooms(stage)
		lightRooms(stage)
		for _, house in HOUSES do
			buildHouse(stage, house)
		end
		addGuards(stage)
		for key, cap in CAPS do
			if stage[key] > cap then
				error(string.format("%d %s are more than the budget of %d", stage[key], key, cap), 0)
			end
		end
		stage.oldParts, stage.oldLights = collectOld(F, root)
	end)
	if not ok then
		stage.out:Destroy()
		return nil, tostring(result)
	end
	return stage, nil
end

local function report(stage)
	return {
		ok = true,
		modules = stage.modules,
		placements = stage.placements,
		meshes = stage.meshes,
		parts = stage.parts,
		lights = stage.lights,
		shadowLights = stage.shadowLights,
		houses = #HOUSES,
		guards = stage.guards,
		chests = stage.chests,
	}
end

function M.layout()
	local houses, chests = {}, {}
	for _, house in HOUSES do
		local rect: any = houseRect(house)
		rect.id = house.id
		rect.door = house.door
		rect.doorWidth, rect.doorHeight = HOUSE.doorTo - HOUSE.doorFrom, HOUSE.doorHeight
		table.insert(houses, rect)
		if house.loot then
			local x, d = houseSpot(house, HOUSE_CHEST.u, HOUSE_CHEST.v)
			table.insert(chests, { x = x, d = d, site = "Nachtstollen_" .. house.loot })
		end
	end
	return { houses = houses, chests = chests, camps = CAMPS }
end

function M.plan()
	local stage, problem = stageAll()
	if stage == nil then
		return fail(problem)
	end
	stage.out:Destroy()
	return report(stage)
end

function M.build()
	if workspace:FindFirstChild(OUT) then
		return fail("workspace." .. OUT .. " exists: clear() first")
	end
	local stage, problem = stageAll()
	if stage == nil then
		return fail(problem)
	end
	stage.out.Parent = workspace
	for _, part in stage.oldParts do
		if part:GetAttribute(KEEP) == nil then
			part:SetAttribute(KEEP, part.Transparency)
		end
		part.Transparency = 1
	end
	for _, light in stage.oldLights do
		if light:GetAttribute(KEEP_LIGHT) == nil then
			light:SetAttribute(KEEP_LIGHT, light.Enabled)
		end
		light.Enabled = false
	end
	local out: any = report(stage)
	out.hiddenParts, out.dimmedLights = #stage.oldParts, #stage.oldLights
	return out
end

function M.clear()
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	local parts, lights = 0, 0
	local fortress = workspace:FindFirstChild(FORTRESS)
	for _, inst in if fortress then fortress:GetDescendants() else {} do
		local old = inst:GetAttribute(KEEP)
		if old ~= nil and inst:IsA("BasePart") then
			inst.Transparency = old
			inst:SetAttribute(KEEP, nil)
			parts += 1
		end
		local enabled = inst:GetAttribute(KEEP_LIGHT)
		if enabled ~= nil and inst:IsA("Light") then
			inst.Enabled = enabled
			inst:SetAttribute(KEEP_LIGHT, nil)
			lights += 1
		end
		breathe()
	end
	local root = workspace:FindFirstChild(OUT)
	local removed = 0
	if root then
		removed = #root:GetDescendants() + 1
		root:Destroy()
	end
	return { ok = true, removed = removed, restoredParts = parts, restoredLights = lights }
end

return M
