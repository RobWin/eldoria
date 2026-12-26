--[[
	Eldoria - "Karsgrund", the dwarf city below the fortress "Nachtstollen" of the combined place "Vier Reiche" (Studio
	tool, NOT shipped, not mapped in any project file). Mount it like the others and use the command bar in Edit mode.

	  local C = require(game.ServerStorage._VR_Tools.DwarfCity)
	  C.plan()    -> { ok, site, levels, size, parts, lights, kitMeshes, ... }   writes nothing
	  C.build()   -> the same, plus terrainTiles
	  C.clear()   -> { ok, removed, terrainTiles }    removes the city and puts the old terrain back

	NEEDS   vr_strongholds build("dwarves") (attribute Site_Nachtstollen; there is no default place) and
	        vr_kitplace prepare() (ServerStorage.VR_KitLib).
	OUTPUT  workspace.VierReiche_Karsgrund: one Model per district. ServerStorage.VR_Karsgrund_Terrain: the old terrain.
	        No part of the fortress is read or changed. Clear the city BEFORE the fortress is rebuilt: clear() writes the
	        recorded terrain back, also at the edge of the ditch.
	ENTRY   The lava chasm behind the gate is closed on all sides by fortress parts, so the stair starts in the open
	        ditch below the forecourt bridge (left side), the nearest pit with a way into the rock.
	MARKERS Same contract as vr_strongholds. There is no loot tier attribute in the game: deeper levels have more chests,
	        more guards and a boss. Lava is only decoration. Lune test: tests/studio-tools/dwarfcity.test.luau

	Local frame as in vr_strongholds: x to the right, y up from the gate floor, d into the mountain.
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")
local FORTRESS, SITE = "VierReiche_Festung", "Site_Nachtstollen"
local OUT, STORE, LIB = "VierReiche_Karsgrund", "VR_Karsgrund_Terrain", "VR_KitLib"

-- Hard budgets: build() refuses to start above them.
local CAPS = { parts = 5000, lights = 260, shadowLights = 12, kitMeshes = 1600, terrainTiles = 2400 }
local COVER = 20 -- rock above every shell
local VOID_MARGIN = 50 -- lowest floor above FallenPartsDestroyHeight
local CEILING_Y = 90 -- world height that the top of the city must not exceed
local FORTRESS_BOTTOM = -39 -- lowest fortress part
local T = 4 -- thickness of the shells; neighbouring rooms are 2 * T apart
local LEVEL = 96 -- between two city levels: two turns of the stair
local CITY_HEIGHT = 72
local FRONT = -56 -- d of the front wall of the city, before a shift
local PORTAL_X, TUNNEL_D = -64, -104
local STAIR = 22 -- half width of the stair shaft

-- Terrain that belongs to the fortress; recorded tiles must not touch it.
local FORTRESS_VOLUMES = {
	{ x0 = -141, x1 = 141, y0 = -47, y1 = 400, d0 = -62, d1 = 416 },
	{ x0 = -16, x1 = 16, y0 = -47, y1 = 400, d0 = -150, d1 = -62 },
}

local MODULES = {
	"pillar-base",
	"pillar-shaft",
	"pillar-capital",
	"wall-panel",
	"niche",
	"statue-warrior",
	"brazier",
	"lamp-post",
	"parapet",
	"bridge-segment",
	"gate-portal",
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

local GLOW = { ghost = true, noShadow = true }
local S = {
	wall = style("Slate", 58, 61, 68),
	dark = style("Basalt", 36, 37, 43),
	floor = style("Slate", 72, 75, 82),
	trim = style("Granite", 96, 100, 110),
	iron = style("Metal", 62, 64, 70),
	gold = style("Metal", 196, 154, 66),
	wood = style("WoodPlanks", 84, 62, 44),
	cloth = style("Fabric", 92, 34, 32, { ghost = true }),
	paper = style("Fabric", 146, 122, 84),
	lava = style("Neon", 232, 92, 28, { noShadow = true }),
	flame = style("Neon", 255, 158, 66, GLOW),
	window = style("Neon", 226, 160, 78, GLOW),
	crystal = style("Neon", 92, 170, 206, GLOW),
	water = style(
		"Glass",
		22,
		54,
		66,
		{ ghost = true, noShadow = true, transparency = 0.35, reflectance = 0.2 }
	),
	roofs = { style("Slate", 70, 58, 50), style("Slate", 52, 62, 70), style("Slate", 64, 66, 58) },
}
local TORCH, CRYSTAL, LAVA =
	Color3.fromRGB(255, 164, 84), Color3.fromRGB(110, 190, 225), Color3.fromRGB(255, 110, 40)

local function turnY(degrees)
	return CFrame.Angles(0, math.rad(degrees), 0)
end

local function abs(v)
	return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
end

local function readSite()
	local root = workspace:FindFirstChild(FORTRESS)
	local text = root and root:GetAttribute(SITE)
	if type(text) ~= "string" then
		return nil
	end
	local n = string.split(text, ",")
	local x, y, z, yaw = tonumber(n[1]), tonumber(n[2]), tonumber(n[3]), tonumber(n[4])
	return if x and y and z and yaw then { x = x, y = y, z = z, yaw = yaw } else nil
end

local function frameOf(site)
	return CFrame.new(site.x, site.y, site.z) * turnY(site.yaw)
end

-- ---------------------------------------------------------------------------------------------- place and size

-- Terrain surface relative to the gate floor, or nil. Water is ignored: its bed is the lower, safe value.
local function newProbe(site)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { workspace.Terrain }
	params.IgnoreWater = true
	local F, memo = frameOf(site), {}
	return function(x, d)
		local key = x .. ":" .. d
		if memo[key] == nil then
			local p = F * Vector3.new(x, 0, -d)
			local hit = workspace:Raycast(Vector3.new(p.X, 2000, p.Z), Vector3.new(0, -4000, 0), params)
			memo[key] = if hit then hit.Position.Y - site.y else false
			breathe()
		end
		return memo[key] or nil
	end
end

-- Lowest surface over a rectangle (whole grid cells outward), or nil where terrain is missing.
local function lowest(probe, x0, x1, d0, d1, step)
	local low = math.huge
	for x = math.floor(x0 / step), math.ceil(x1 / step) do
		for d = math.floor(d0 / step), math.ceil(d1 / step) do
			local y = probe(x * step, d * step)
			if y == nil then
				return nil
			end
			low = math.min(low, y)
		end
	end
	return low
end

local function tryLayout(site, probe, entry, bays, rows, cx, shift)
	local half, d0 = bays * 42 + 8, FRONT + shift
	local depth = rows * 96 + 16
	local ground = lowest(probe, cx - half - 4, cx + half + 24, d0 - T, d0 + depth + T, 40)
	if ground == nil then
		return nil, "no terrain above the city"
	end
	local top = math.floor(math.min(CEILING_Y - site.y, FORTRESS_BOTTOM - COVER - 1, ground - COVER))
	local l2 = top - T - CITY_HEIGHT
	local l4 = l2 - 2 * LEVEL
	if site.y + l4 - 10 <= workspace.FallenPartsDestroyHeight + VOID_MARGIN then
		return nil, "the lowest floor would be too close to FallenPartsDestroyHeight"
	end
	-- The stair starts as high as the rock allows, whole turns above the city.
	for turns = math.floor((entry - 26 - l2) / 48), 0, -1 do
		local head = l2 + 48 * turns
		local run = 1.5 * (entry - head)
		local sx, sd = PORTAL_X - run - 6 - T - STAIR, TUNNEL_D - 17
		local door = sx + 17
		if door - 9 < math.max(cx - half + 40, cx - half) or door + 9 > cx - 64 then
			return nil, "the stair would miss the districts"
		end
		local reach = STAIR + T
		local rock = lowest(probe, sx - reach, sx + reach, sd - reach, sd + reach, 10)
		if rock and head + 16 + T <= rock - COVER then
			return {
				site = site,
				bays = bays,
				rows = rows,
				cx = cx,
				half = half,
				d0 = d0,
				depth = depth,
				top = top,
				l2 = l2,
				l3 = l2 - LEVEL,
				l4 = l4,
				entry = entry,
				head = head,
				run = run,
				sx = sx,
				sd = sd,
				door = door,
				cover = math.min(ground - top, rock - head - 16 - T),
			}
		end
	end
	return nil, "not enough rock above the stair shaft"
end

local function findLayout(site)
	local probe = newProbe(site)
	local ditch = probe(PORTAL_X + 4, TUNNEL_D)
	if ditch == nil then
		return nil, "no ground in the ditch where the stair starts"
	end
	local entry, last = math.floor(ditch + 0.5), "none"
	for _, size in { { 8, 5 }, { 8, 4 }, { 7, 4 }, { 6, 4 }, { 6, 3 } } do
		for _, shift in { 0, 40, 80 } do
			for _, cx in { 0, -40, 40, -80, 80 } do
				local layout, reason = tryLayout(site, probe, entry, size[1], size[2], cx, shift)
				if layout then
					return layout
				end
				last = reason
			end
		end
	end
	return nil, "no usable place for the city: " .. last
end

-- Inside of every room, relative to the gate floor. doors: { side, at, width, height, y }, y = its threshold;
-- low = how far the walls go below the floor; noFloor = the floor is built apart; open = without front and back wall.
local function roomsOf(p)
	local x0, x1, d0, cx, door = p.cx - p.half, p.cx + p.half, p.d0, p.cx, p.door
	local mines = (cx + 64 + x1) / 2
	local function room(name, a, b, y, h, from, to, doors, extra)
		local out = { name = name, x0 = a, x1 = b, y = y, h = h, d0 = from, d1 = to, doors = doors, low = 4 }
		for key, value in extra or {} do
			out[key] = value
		end
		return out
	end
	local list = {
		room(
			"EndloseTreppe",
			p.sx - STAIR,
			p.sx + STAIR,
			p.l4,
			p.head + 16 - p.l4,
			p.sd - STAIR,
			p.sd + STAIR,
			{
				{ "right", TUNNEL_D, 9, 12, p.head },
				{ "back", door, 9, 11, p.l2 },
				{ "back", door, 9, 11, p.l3 },
				{ "back", door, 9, 11, p.l4 },
			}
		),
		room("Saeulenstadt", x0, x1, p.l2, CITY_HEIGHT, d0, d0 + p.depth, {
			{ "front", door, 10, 12, p.l2 },
			{ "right", d0 + 250, 10, 12, p.l2 },
		}),
		room("TiefeRampe", x1 + 8, x1 + 20, p.l3, LEVEL + 14, d0 + 20, d0 + 260, {
			{ "left", d0 + 250, 10, 12, p.l2 },
			{ "left", d0 + 30, 10, 12, p.l3 },
		}),
		room("Schmiedetiefe", x0, cx - 64, p.l3, 56, d0, d0 + 220, {
			{ "front", door, 10, 12, p.l3 },
			{ "right", d0 + 110, 10, 14, p.l3 },
			{ "right", d0 + 208, 10, 14, p.l3 },
		}, { noFloor = true, low = 14 }),
		room("Kluft", cx - 56, cx + 56, p.l4, LEVEL + 56, d0, d0 + 220, {
			{ "left", d0 + 110, 10, 14, p.l3 },
			{ "left", d0 + 208, 10, 14, p.l3 },
			{ "left", d0 + 210, 10, 14, p.l4 },
			{ "right", d0 + 110, 10, 14, p.l3 },
			{ "right", d0 + 180, 10, 14, p.l4 },
		}),
		room("AlteMinen", cx + 64, x1, p.l3, 30, d0, d0 + 130, {
			{ "left", d0 + 110, 10, 14, p.l3 },
			{ "right", d0 + 30, 10, 12, p.l3 },
			{ "back", mines, 12, 14, p.l3 },
		}),
		room("Archiv", cx + 64, x1, p.l3, 36, d0 + 138, d0 + 220, { { "front", mines, 12, 14, p.l3 } }),
		room("Schatzgewoelbe", x0 + 40, cx - 64, p.l4, 50, d0, d0 + 220, {
			{ "front", door, 10, 12, p.l4 },
			{ "right", d0 + 210, 10, 14, p.l4 },
		}),
		room(
			"TieferSee",
			cx + 64,
			x1 - 20,
			p.l4,
			50,
			d0,
			d0 + 220,
			{ { "left", d0 + 180, 10, 14, p.l4 } },
			{ noFloor = true, low = 10 }
		),
	}
	for index, y in { p.l2, p.l3, p.l4 } do
		table.insert(
			list,
			room(
				"Gang_" .. index + 1,
				door - 5,
				door + 5,
				y,
				12,
				p.sd + STAIR + T,
				d0 - T,
				{},
				{ open = true }
			)
		)
	end
	return list
end

-- ---------------------------------------------------------------------------------------------- output

-- dry = true only counts, so plan and build use the same code.
local function newSink(root, dry, F)
	local lib = ServerStorage:FindFirstChild(LIB)
	local sink = { parts = 0, lights = 0, shadowLights = 0, kitMeshes = 0, guards = 0, camps = 0, chests = 0 }
	sink.spots, sink.districts = {}, {}
	local folder, district = nil, nil
	function sink.group(name)
		district = { name = name, parts = 0, lights = 0 }
		table.insert(sink.districts, district)
		if not dry then
			folder = Instance.new("Model")
			folder.Name = name
			folder.Parent = root
		end
	end
	function sink.add(class, shape, size, frame, look)
		sink.parts += 1
		district.parts += 1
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
		part.CFrame = F * frame
		part.Material = look.material
		part.Color = look.color
		if look.ghost then
			part.CanCollide = false
			part.CanQuery = false
		end
		if look.noShadow then
			part.CastShadow = false
		end
		part.Transparency = look.transparency or 0
		part.Reflectance = look.reflectance or 0
		part.Parent = folder
		return part
	end
	function sink.light(part, range, brightness, color, shadow)
		sink.lights += 1
		district.lights += 1
		if shadow then
			sink.shadowLights += 1
		end
		if part then
			local light = Instance.new("PointLight")
			light.Range = range
			light.Brightness = brightness
			light.Color = color
			light.Shadows = shadow == true
			light.Parent = part
		end
	end
	-- A module of the dwarf kit; scale in module axes (x along, y up, z to the front). yaw 0 faces the gate.
	function sink.kit(id, x, y, d, yaw, sx, sy, sz)
		local model = lib and lib:FindFirstChild("env-dwarfkit-" .. id)
		if model == nil then
			return
		end
		local by = Vector3.new(sx or 1, sy or 1, sz or 1)
		for _, source in model:GetChildren() do
			sink.kitMeshes += 1
			if not dry then
				local part = source:Clone()
				local cf = source.CFrame
				local turn = cf - cf.Position
				part.Size = source.Size * abs(turn:VectorToObjectSpace(by))
				part.CFrame = F * CFrame.new(x, y, -d) * turnY(yaw or 0) * CFrame.new(cf.Position * by) * turn
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.Parent = folder
			end
		end
		breathe()
	end
	local function marker(tag, name, at, parent, attributes)
		if dry then
			return nil
		end
		local part = Instance.new("Part")
		part.Name = name
		part.Size = Vector3.new(2, 1, 2)
		part.CFrame = CFrame.new(F * Vector3.new(at[1], at[2] + 1, -at[3]))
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
			part:AddTag(tag)
		end
		return part
	end
	-- A place that a player must be able to reach; the test walks to all of them.
	function sink.spot(name, x, y, d)
		table.insert(sink.spots, { name = name, x = x, y = y, d = d })
	end
	-- points: 1 to 5 floor positions { x, y, d }; the markers float one stud above.
	function sink.camp(name, points, attributes)
		assert(#points >= 1 and #points <= 5, "a camp has 1 to 5 SpawnPoints")
		local site, centre = "Karsgrund_" .. name, { 0, 0, 0 }
		for _, point in points do
			for axis = 1, 3 do
				centre[axis] += point[axis] / #points
			end
			sink.spot("guard " .. name, point[1], point[2], point[3])
		end
		attributes.GuardSite = site
		local camp = marker("EnemyCamp", "EnemyCamp_" .. site, centre, folder, attributes)
		for _, point in points do
			marker(nil, "SpawnPoint", point, camp, {})
		end
		sink.guards += #points
		sink.camps += 1
	end
	function sink.chest(name, x, y, d)
		local site = "Karsgrund_" .. name
		marker(
			"LootContainer",
			"LootContainer_" .. site,
			{ x, y, d },
			folder,
			{ GuardSite = site, Authored = true }
		)
		sink.spot("chest " .. name, x, y, d)
		sink.chests += 1
	end
	return sink
end

-- ---------------------------------------------------------------------------------------------- city

local function construct(sink, p)
	local function box(x0, x1, y0, y1, d0, d1, look)
		return sink.add(
			"Part",
			nil,
			Vector3.new(x1 - x0, y1 - y0, d1 - d0),
			CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, -(d0 + d1) / 2),
			look
		)
	end
	-- Centre, size and a local rotation in degrees.
	local function block(x, y, d, sx, sy, sd, look, rx, ry, rz)
		local spin = CFrame.Angles(math.rad(rx or 0), math.rad(ry or 0), math.rad(rz or 0))
		return sink.add("Part", nil, Vector3.new(sx, sy, sd), CFrame.new(x, y, -d) * spin, look)
	end
	-- turn 0: the high side points to the gate; 90: to +x; 180: into the mountain; 270: to -x.
	local function wedge(x, y, d, width, height, length, look, turn)
		return sink.add(
			"WedgePart",
			nil,
			Vector3.new(width, height, length),
			CFrame.new(x, y, -d) * turnY(turn or 0),
			look
		)
	end
	local function drum(x, y, d, height, diameter, look)
		return sink.add(
			"Part",
			"Cylinder",
			Vector3.new(height, diameter, diameter),
			CFrame.new(x, y, -d) * CFrame.Angles(0, 0, math.pi / 2),
			look
		)
	end
	local function parapet(xa, da, xb, db, y)
		if math.max(math.abs(xb - xa), math.abs(db - da)) < 1 then
			return
		end
		box(
			math.min(xa, xb) - 0.5,
			math.max(xa, xb) + 0.5,
			y,
			y + 3.2,
			math.min(da, db) - 0.5,
			math.max(da, db) + 0.5,
			S.trim
		)
	end
	local function lantern(x, y, d, range)
		sink.light(block(x, y, d, 1.3, 1.8, 1.3, S.flame, 0, 45), range or 28, 1.5, TORCH)
	end
	local function brazier(x, y, d, range, shadow)
		block(x, y + 2, d, 3, 4, 3, S.iron)
		sink.kit("brazier", x, y, d)
		sink.light(block(x, y + 4.8, d, 2.2, 1.6, 2.2, S.flame, 0, 45), range or 50, 2, TORCH, shadow)
	end
	local function crystals(x, y, d, size, lit)
		for index = 0, 2 do
			local part = block(
				x + (index - 1) * size * 0.5,
				y + size * (0.8 - index % 2 * 0.3),
				d + index % 2 * size * 0.4,
				size * 0.4,
				size * (2 - index * 0.4),
				size * 0.4,
				S.crystal,
				(index - 1) * 14,
				index * 31,
				(1 - index) * 22
			)
			if lit and index == 0 then
				sink.light(part, 50, 1.4, CRYSTAL)
			end
		end
	end
	-- Pillar from floor to ceiling: two colliding cores inside the three modules (10 + 28 + 14 high).
	local function pillar(x, y, d, height)
		block(x, y + 4.5, d, 11, 9, 11, S.trim)
		block(x, y + height / 2, d, 8.4, height, 8.4, S.wall)
		sink.kit("pillar-base", x, y, d)
		sink.kit("pillar-shaft", x, y + 10, d, 0, 1, (height - 24) / 28)
		sink.kit("pillar-capital", x, y + height - 14, d)
	end
	local function statue(x, y, d, yaw, scale)
		block(x, y + 3 * scale, d, 20 * scale, 6 * scale, 16 * scale, S.trim)
		block(x, y + 24 * scale, d, 13 * scale, 40 * scale, 8 * scale, S.wall)
		sink.kit("statue-warrior", x, y, d, yaw, scale, scale, scale)
	end
	-- Visual bays along both long walls of a room.
	local function panels(room, height)
		for _, side in { "front", "back" } do
			local count = math.floor((room.x1 - room.x0) / 44)
			local width = (room.x1 - room.x0) / count
			for index = 1, count do
				local x = room.x0 + (index - 0.5) * width
				local free = true
				for _, door in room.doors do
					free = free and not (door[1] == side and math.abs(door[2] - x) < 18)
				end
				if free then
					local d, yaw =
						if side == "front" then room.d0 else room.d1, if side == "front" then 180 else 0
					sink.kit(
						if index % 3 == 0 then "niche" else "wall-panel",
						x,
						room.y,
						d,
						yaw,
						1,
						height / 58
					)
				end
			end
		end
	end

	-- One wall with openings at any height: vertical strips between all door edges.
	local function wall(room, side)
		local along = side == "left" or side == "right"
		local from = if along then room.d0 else room.x0 - T
		local to = if along then room.d1 else room.x1 + T
		local low, top = room.y - room.low, room.y + room.h
		local cuts, doors = { from, to }, {}
		for _, door in room.doors do
			if door[1] == side then
				table.insert(doors, door)
				table.insert(cuts, door[2] - door[3] / 2)
				table.insert(cuts, door[2] + door[3] / 2)
			end
		end
		table.sort(cuts)
		table.sort(doors, function(a, b)
			return a[5] < b[5]
		end)
		local function piece(a, b, y0, y1)
			if y1 - y0 < 0.05 then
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
		for index = 1, #cuts - 1 do
			local a, b = cuts[index], cuts[index + 1]
			if b - a > 0.05 then
				local y = low
				for _, door in doors do
					if math.abs((a + b) / 2 - door[2]) < door[3] / 2 then
						piece(a, b, y, door[5])
						y = door[5] + door[4]
					end
				end
				piece(a, b, y, top)
			end
		end
	end
	local rooms = {}
	local function shell(name)
		local room = rooms[name]
		sink.group(name)
		wall(room, "left")
		wall(room, "right")
		local d0, d1 = room.d0, room.d1
		if not room.open then
			wall(room, "front")
			wall(room, "back")
			d0, d1 = d0 - T, d1 + T
		end
		box(room.x0 - T, room.x1 + T, room.y + room.h, room.y + room.h + T, d0, d1, S.dark)
		if not room.noFloor then
			box(room.x0 - T, room.x1 + T, room.y - room.low, room.y, d0, d1, S.floor)
		end
		return room
	end
	for _, room in roomsOf(p) do
		rooms[room.name] = room
	end
	local cx, d0 = p.cx, p.d0
	local l2, l3, l4 = p.l2, p.l3, p.l4

	-- Entry: a portal in the ditch and a covered flight down to the shaft.
	sink.group("Einstieg")
	local drop = p.entry - p.head
	for _, side in { -1, 1 } do
		block(PORTAL_X + 1, p.entry + 5, TUNNEL_D + side * 7.5, 5, 16, 5, S.trim)
		lantern(PORTAL_X + 4.2, p.entry + 8, TUNNEL_D + side * 7.5, 26)
	end
	block(PORTAL_X + 1, p.entry + 14.5, TUNNEL_D, 6, 4, 22, S.trim)
	block(PORTAL_X + 4.2, p.entry + 14.5, TUNNEL_D, 0.6, 2.4, 2.4, S.gold, 45)
	for step = 1, drop do
		local x, y = PORTAL_X - 1.5 * step, p.entry - step
		box(x, x + 1.5, y - 4, y, TUNNEL_D - 5, TUNNEL_D + 5, S.floor)
	end
	local function vaulting(x0, x1, low, high)
		box(x0, x1, high + 12, high + 21, TUNNEL_D - 5, TUNNEL_D + 5, S.dark)
		for _, side in { -6.5, 6.5 } do
			box(x0, x1, low - 4, high + 21, TUNNEL_D + side - 1.5, TUNNEL_D + side + 1.5, S.wall)
		end
	end
	for step = 0, drop - 1, 8 do
		local to = math.min(step + 8, drop)
		vaulting(PORTAL_X - 1.5 * to, PORTAL_X - 1.5 * step, p.entry - to, p.entry - step)
		if step % 16 == 8 then
			lantern(PORTAL_X - 1.5 * step, p.entry - step + 5, TUNNEL_D + 4.4, 24)
		end
	end
	local flat = PORTAL_X - p.run
	vaulting(flat - 6, flat, p.head, p.head)
	box(flat - 6, flat, p.head - 4, p.head, TUNNEL_D - 5, TUNNEL_D + 5, S.floor)
	sink.spot("Einstieg", PORTAL_X - 0.75, p.entry - 1, TUNNEL_D)

	-- Stair around an open well: four flights of twelve steps per turn.
	shell("EndloseTreppe")
	local corners = { { 17, 17 }, { -17, 17 }, { -17, -17 }, { 17, -17 } }
	local tilt = math.deg(math.atan(0.5))
	for flight = 0, (p.head - l4) / 12 - 1 do
		local from, to = corners[flight % 4 + 1], corners[(flight + 1) % 4 + 1]
		local y = p.head - 12 * flight
		local ux, ud = (to[1] - from[1]) / 34, (to[2] - from[2]) / 34
		box(p.sx + from[1] - 5, p.sx + from[1] + 5, y - 2, y, p.sd + from[2] - 5, p.sd + from[2] + 5, S.trim)
		for step = 1, 12 do
			local along = 4 + 2 * step
			block(
				p.sx + from[1] + ux * along,
				y - step - 1,
				p.sd + from[2] + ud * along,
				if ux ~= 0 then 2 else 10,
				2,
				if ux ~= 0 then 10 else 2,
				S.floor
			)
		end
		local mx, md = (from[1] + to[1]) / 2, (from[2] + to[2]) / 2
		local inner = 12.4 / 17
		block(
			p.sx + mx * inner,
			y - 4.8,
			p.sd + md * inner,
			if ux ~= 0 then 26.8 else 0.8,
			3,
			if ux ~= 0 then 0.8 else 26.8,
			S.trim,
			-ud * tilt,
			0,
			-ux * tilt
		)
		if flight % 2 == 0 then
			lantern(p.sx + from[1] * 1.24, y + 7, p.sd + from[2] * 0.95, 36)
		end
	end
	sink.spot("EndloseTreppe unten", p.sx, l4, p.sd)
	for index = 2, 4 do
		local room = shell("Gang_" .. index)
		lantern(room.x0 + 0.7, room.y + 8, (room.d0 + room.d1) / 2, 30)
	end

	-- Level 2: the pillar city.
	local city = shell("Saeulenstadt")
	panels(city, CITY_HEIGHT)
	for i = 1, p.bays - 1 do
		local x = city.x0 + 8 + 84 * i
		box(x - 3, x + 3, l2 + CITY_HEIGHT - 5, l2 + CITY_HEIGHT, city.d0, city.d1, S.trim)
		for j = 1, p.rows - 1 do
			local d = d0 + 8 + 96 * j
			pillar(x, l2, d, CITY_HEIGHT)
			sink.light(block(x + 6.4, l2 + 13, d, 1.4, 3, 1.4, S.flame), 56, 1.6, TORCH)
		end
	end
	for index = 1, 4 do
		brazier(p.door + (index - 2.5) * 12, l2, d0 + (if index % 3 == 1 then 8 else 20), 46)
	end
	-- The elevated way: a ramp at each end, beside the pillar line behind the market.
	local middle = math.ceil(p.rows / 2)
	local way = d0 + 8 + 96 * middle + 11
	local wx0, wx1 = city.x0 + 90, city.x1 - 90
	sink.group("Hochweg")
	box(wx0 + 60, wx1 - 60, l2 + 27, l2 + 30, way - 5, way + 5, S.floor)
	wedge(wx0 + 30, l2 + 15, way, 10, 30, 60, S.wall, 90)
	wedge(wx1 - 30, l2 + 15, way, 10, 30, 60, S.wall, 270)
	for _, side in { -4.5, 4.5 } do
		parapet(wx0 + 60, way + side, wx1 - 60, way + side, l2 + 30)
	end
	local spans = p.bays - 3
	for index = 0, spans do
		local x = wx0 + 63 + (wx1 - wx0 - 126) * index / spans
		box(x - 3, x + 3, l2, l2 + 27, way - 4, way + 4, S.wall)
		lantern(x, l2 + 34.2, way + 4.5, 36)
	end
	sink.spot("Hochweg", cx, l2 + 30, way)

	-- Two storeys, closed walls, one door with an open leaf, a stair inside. Local: hx along the front, hd from the
	-- door inwards; facing 1 looks to the gate, mirror flips left and right.
	local function house(x, d, w, l, facing, mirror, kind, number)
		local y = l2
		local function hbox(a, b, y0, y1, from, to, look)
			local xa, xb, da, db = x + mirror * a, x + mirror * b, d + facing * from, d + facing * to
			return box(
				math.min(xa, xb),
				math.max(xa, xb),
				y + y0,
				y + y1,
				math.min(da, db),
				math.max(da, db),
				look
			)
		end
		local iw, il = w - 1.5, l - 1.5
		hbox(-w, -iw, 0, 26, -l, l, S.wall)
		hbox(iw, w, 0, 26, -l, l, S.wall)
		hbox(-iw, iw, 0, 26, il, l, S.wall)
		hbox(-iw, -4, 0, 26, -l, -il, S.wall)
		hbox(4, iw, 0, 26, -l, -il, S.wall)
		hbox(-4, 4, 10, 26, -l, -il, S.wall)
		-- Door frame, open leaf, windows, storey band.
		hbox(-5.2, -4, 0, 11, -l - 0.6, -l, S.trim)
		hbox(4, 5.2, 0, 11, -l - 0.6, -l, S.trim)
		hbox(-5.2, 5.2, 10, 11.4, -l - 0.7, -l, S.trim)
		hbox(4.2, 4.8, 0.2, 9.8, -il, -il + 7.4, S.wood)
		hbox(-w - 0.3, w + 0.3, 13, 14.2, -l - 0.3, -l, S.trim)
		for _, hole in { { -13, 4.5 }, { 13, 4.5 }, { -11, 17.5 }, { 11, 17.5 } } do
			hbox(hole[1] - 2, hole[1] + 2, hole[2], hole[2] + 4, -l - 0.15, -l, S.window)
		end
		-- Upper floor around the stair opening.
		hbox(-iw + 6, iw, 13, 14, -il, il, S.wood)
		hbox(-iw, -iw + 6, 13, 14, 9.4, il, S.wood)
		hbox(-iw, -iw + 6, 13, 14, -il, -13, S.wood)
		hbox(-iw + 6, -iw + 6.5, 14, 17, -13, 7.8, S.wood)
		for step = 1, 14 do
			local at = -13 + 1.6 * (step - 1)
			hbox(-iw, -iw + 6, step - 1, step, at, at + 1.6, S.trim)
		end
		-- Roof: closed slab and a low gable.
		hbox(-w - 1, w + 1, 26, 27.5, -l - 1, l + 1, S.dark)
		local roof = S.roofs[number % 3 + 1]
		wedge(x, y + 31.5, d - (l + 1) / 2, 2 * w + 2, 8, l + 1, roof, 180)
		wedge(x, y + 31.5, d + (l + 1) / 2, 2 * w + 2, 8, l + 1, roof, 0)
		-- Ground floor.
		sink.light(hbox(-0.6, 0.6, 10.6, 12.2, 1.4, 2.6, S.flame), 30, 1.4, TORCH)
		hbox(-6, 6, 0, 0.1, -6, 6, S.cloth)
		if kind == "tavern" then
			hbox(4, iw - 6, 0, 3.6, il - 6, il - 4, S.wood)
			hbox(4, iw, 4, 9, il - 1.4, il, S.wood)
			for index = 0, 3 do
				hbox(6 + index * 4.4, 9 + index * 4.4, 0.4, 3.4, il - 3.6, il - 1.5, S.wood)
			end
			for _, spot in { { 14, -9 }, { 14, 2 }, { -6, 11 } } do
				hbox(spot[1] - 5, spot[1] + 5, 2.6, 3.2, spot[2] - 1.8, spot[2] + 1.8, S.wood)
				hbox(spot[1] - 1, spot[1] + 1, 0, 2.6, spot[2] - 1, spot[2] + 1, S.wood)
				hbox(spot[1] - 5, spot[1] + 5, 0, 1.6, spot[2] - 4, spot[2] - 2.8, S.wood)
				hbox(spot[1] - 5, spot[1] + 5, 0, 1.6, spot[2] + 2.8, spot[2] + 4, S.wood)
			end
		else
			hbox(6, 7, 0, 13, -il, -3, S.wood)
			hbox(6, 7, 0, 13, 4, il, S.wood)
			hbox(6, 7, 10, 13, -3, 4, S.wood)
			hbox(iw - 3, iw, 0, 7, 9, 15, S.dark)
			hbox(iw - 3.3, iw - 3, 1, 4, 10.5, 13.5, S.flame)
			hbox(iw - 2.2, iw, 0, 7, -14, -6, S.wood)
			hbox(iw - 2.4, iw - 2.2, 3.4, 5.6, -13, -7, S.paper)
			if kind == "smith" then
				hbox(-5, -2, 0, 2.6, 8, 11, S.wood)
				hbox(-6, -1, 2.6, 4, 8.6, 10.4, S.iron)
				hbox(0.5, 5, 0, 2.6, il - 3, il, S.iron)
			else
				hbox(-6, 2, 2.6, 3.2, 8, 12, S.wood)
				hbox(-4, 0, 0, 2.6, 9, 11, S.wood)
				hbox(-6, 2, 0, 1.5, 13.4, 14.8, S.wood)
				hbox(-3, -1.6, 3.2, 4.2, 9.4, 10.8, S.gold)
			end
			drum(x + mirror * 10, y + 1.8, d + facing * (il - 2.4), 3.6, 3, S.wood)
		end
		-- Upper floor: a chamber with beds behind a partition.
		hbox(3, 4, 14, 26, -il, -1, S.wood)
		hbox(3, 4, 14, 26, 6, il, S.wood)
		hbox(3, 4, 24, 26, -1, 6, S.wood)
		for index = 0, 1 do
			local from = if index == 0 then -il else il - 8
			hbox(iw - 5, iw, 14, 15.6, from, from + 8, S.wood)
			hbox(iw - 4.6, iw - 0.4, 15.6, 16.3, from + 0.4, from + 7.6, S.paper)
		end
		hbox(4.4, 9, 14, 19, il - 2, il, S.wood)
		hbox(-9, -3, 16.4, 17, il - 3, il, S.wood)
		hbox(-8, -4, 14, 16.4, il - 2.4, il - 0.6, S.wood)
		if number % 2 == 0 then
			sink.light(hbox(-0.6, 0.6, 24, 25.6, 1.4, 2.6, S.flame), 26, 1.2, TORCH)
		end
		sink.spot(
			"Haus " .. number .. " unten",
			x + mirror * (if kind == "tavern" then 5 else 11),
			y,
			d + facing * 1
		)
		sink.spot("Haus " .. number .. " oben", x + mirror * 9, y + 14, d + facing * 2)
	end

	-- Cells: market in the middle, tavern behind it, two smithies beside it, a fountain square, houses everywhere else.
	local centreBay = math.floor(p.bays / 2)
	local function cell(i, j)
		return city.x0 + 8 + 84 * (i - 0.5), d0 + 8 + 96 * (j - 0.5)
	end
	local number, houses = 0, 0
	for i = 1, p.bays do
		sink.group("Viertel_" .. i)
		for j = 1, p.rows do
			local x, d = cell(i, j)
			local market = j == middle and (i == centreBay or i == centreBay + 1)
			local square = i == p.bays and j == 1
			if not market and not square then
				number += 1
				houses += 1
				local tavern = i == centreBay and j == middle + 1
				local smith = j == middle and (i == centreBay - 1 or i == centreBay + 2)
				local kind = if tavern then "tavern" elseif smith then "smith" else "home"
				house(
					x,
					d + (if tavern then 6 else 0),
					if tavern then 28 else 20,
					if tavern then 22 else 18,
					if (i + j) % 2 == 0 or tavern then 1 else -1,
					if i % 2 == 0 then 1 else -1,
					kind,
					number
				)
				if number % 7 == 3 then
					sink.chest(
						if d < d0 + p.depth / 2 then "Stadttor" else "Oberstadt",
						x + (if i % 2 == 0 then 1 else -1) * 11,
						l2 + 14,
						d + (if (i + j) % 2 == 0 or tavern then 1 else -1) * 1
					)
				end
			elseif square then
				drum(x, l2 + 1, d, 2, 24, S.trim)
				drum(x, l2 + 2.2, d, 0.4, 20, S.water)
				drum(x, l2 + 5, d, 10, 5, S.trim)
				crystals(x, l2 + 10, d, 5, true)
			end
		end
	end
	sink.group("Markt")
	local mx, md = city.x0 + 8 + 84 * centreBay, d0 + 8 + 96 * (middle - 0.5)
	statue(mx, l2, md, 0, 0.9)
	for index = 0, 7 do
		local x, d = mx + (index % 4 - 1.5) * 34, md + (if index < 4 then -24 else 24)
		block(x, l2 + 1.6, d, 11, 3.2, 4, S.wood)
		block(x, l2 + 3.5, d, 9, 0.6, 3, if index % 2 == 0 then S.gold else S.paper)
		block(x, l2 + 10, d, 14, 0.5, 9, S.cloth, 10)
		for _, side in { -6, 6 } do
			block(x + side, l2 + 5, d, 0.7, 10, 0.7, S.wood)
		end
	end
	for _, side in { -1, 1 } do
		brazier(mx + side * 26, l2, md, 60, true)
	end
	local guardRow = d0 + 8 + 96
	local function row(x, y, d, count, gap)
		local out = {}
		for index = 1, count do
			table.insert(out, { x + (index - (count + 1) / 2) * gap, y, d })
		end
		return out
	end
	sink.camp("Stadttor", row(p.door, l2, d0 + 14, 4, 11), { WanderRadius = 5, LeashRange = 60 })
	sink.camp("Markt", row(mx, l2, md - 14, 5, 16), { WanderRadius = 6, LeashRange = 70 })
	sink.chest("Markt", mx - 12, l2, md + 13)
	sink.chest("Markt", mx + 12, l2, md + 13)
	local tx, td = cell(centreBay, middle + 1)
	sink.camp("Schenke", row(tx, l2, td - 24, 3, 12), { WanderRadius = 5, LeashRange = 50 })
	sink.chest("Schenke", tx + (if centreBay % 2 == 0 then 1 else -1) * 11, l2 + 14, td + 8)
	sink.camp("Oberstadt", row(cx + 126, l2, city.d1 - 9, 4, 10), { WanderRadius = 5, LeashRange = 70 })
	sink.camp("Brunnen", row(city.x1 - 60, l2, guardRow, 3, 9), { WanderRadius = 5, LeashRange = 60 })
	sink.chest("Brunnen", city.x1 - 20, l2, d0 + 14)
	sink.chest("Oberstadt", cx, l2 + 30, way)

	-- Great ramp from the city to the mines.
	local ramp = shell("TiefeRampe")
	local rx = (ramp.x0 + ramp.x1) / 2
	wedge(rx, l3 + LEVEL / 2, d0 + 140, 12, LEVEL, 200, S.wall, 180)
	box(ramp.x0, ramp.x1, l2 - 4, l2, d0 + 240, d0 + 260, S.trim)
	for index = 0, 4 do
		lantern(ramp.x1 - 0.7, l3 + 10 + index * 24, d0 + 44 + index * 48, 44)
	end

	-- Level 3: forges with two lava channels; a ramp at the end of each leads out.
	local forge = shell("Schmiedetiefe")
	panels(forge, 56)
	for _, strip in { { -T, 60 }, { 74, 146 }, { 160, 220 + T } } do
		box(forge.x0 - T, forge.x1 + T, l3 - 14, l3, d0 + strip[1], d0 + strip[2], S.floor)
	end
	local crossings = { forge.x0 + (forge.x1 - forge.x0) * 0.3, forge.x1 - 40 }
	for index, channel in { d0 + 60, d0 + 146 } do
		box(forge.x0 - T, forge.x1 + T, l3 - 14, l3 - 10, channel, channel + 14, S.lava)
		wedge(forge.x1 - 10, l3 - 5, channel + 7, 14, 10, 20, S.wall, 90)
		for _, edge in { channel - 0.5, channel + 14.5 } do
			parapet(forge.x0 + 1, edge, crossings[1] - 6.5, edge, l3)
			parapet(crossings[1] + 6.5, edge, crossings[2] - 6.5, edge, l3)
			parapet(crossings[2] + 6.5, edge, forge.x1 - 21, edge, l3)
		end
		for _, x in crossings do
			box(x - 6, x + 6, l3 - 2, l3, channel, channel + 14, S.trim)
			sink.light(block(x - 24, l3 - 9.4, channel + 7, 8, 1, 8, S.lava), 58, 2.2, LAVA, index == 1)
		end
		sink.spot("Lavarinne " .. index, (crossings[1] + crossings[2]) / 2, l3 - 10, channel + 7)
	end
	for index = 0, 2 do
		local x = forge.x0 + (forge.x1 - forge.x0) * (index + 0.5) / 3
		box(x - 11, x + 11, l3, l3 + 24, forge.d1 - 14, forge.d1, S.dark)
		box(x - 5, x + 5, l3 + 24, l3 + 56, forge.d1 - 10, forge.d1, S.dark)
		sink.light(block(x, l3 + 5, forge.d1 - 14.2, 9, 8, 0.8, S.lava), 44, 2, LAVA)
		for _, side in { -7, 7 } do
			block(x + side, l3 + 1.4, forge.d1 - 28, 3, 2.8, 3, S.wood)
			block(x + side, l3 + 3.5, forge.d1 - 28, 5.4, 1.4, 2.2, S.iron)
		end
		box(x - 8, x + 8, l3, l3 + 2.6, d0 + 134, d0 + 138, S.iron)
		block(x, l3 + 2.7, d0 + 136, 14, 0.3, 3, S.lava)
		for _, side in { -5, 5 } do
			block(x + side, l3 + 38, d0 + 110, 0.8, 36, 0.8, S.iron)
		end
		block(x, l3 + 19, d0 + 110, 13, 3, 3, S.iron)
		box(x + 15, x + 23, l3, l3 + 6, forge.d0, forge.d0 + 3, S.wood)
	end
	for _, d in { d0 + 40, d0 + 92, d0 + 180 } do
		pillar(forge.x0 + 22, l3, d, 56)
		pillar(forge.x1 - 20, l3, d, 56)
	end
	statue(forge.x0 + 60, l3, d0 + 14, 180, 0.8)
	brazier(p.door - 14, l3, d0 + 12)
	brazier(p.door + 14, l3, d0 + 12)
	sink.camp("Schmiede", row((forge.x0 + forge.x1) / 2, l3, d0 + 88, 5, 14), {
		WanderRadius = 5,
		LeashRange = 70,
		AggroRange = 60,
	})
	sink.chest("Schmiede", forge.x0 + 10, l3, d0 + 212)
	sink.chest("Schmiede", forge.x1 - 10, l3, d0 + 190)
	sink.chest("Schmiede", forge.x0 + 10, l3, d0 + 110)

	-- The chasm: a narrow bridge at level 3, the ground at level 4, a long ramp between them.
	local chasm = shell("Kluft")
	local bridge = d0 + 110
	box(chasm.x0, chasm.x1, l3 - 3, l3, bridge - 4, bridge + 4, S.trim)
	for _, side in { -3.7, 3.7 } do
		box(chasm.x0, chasm.x1, l3, l3 + 1.2, bridge + side - 0.3, bridge + side + 0.3, S.trim)
	end
	for index = 0, 5 do
		sink.kit(
			"bridge-segment",
			chasm.x0 + 112 * (index + 0.5) / 6,
			l3 - 0.1,
			bridge,
			90,
			0.36,
			0.5,
			112 / 114
		)
	end
	wedge(chasm.x0 + 7, l4 + LEVEL / 2, d0 + 103, 14, LEVEL, 190, S.wall, 180)
	block(
		chasm.x0 + 13.6,
		l4 + LEVEL / 2 + 0.6,
		d0 + 103,
		0.8,
		1.6,
		212,
		S.trim,
		math.deg(math.atan(LEVEL / 190))
	)
	box(chasm.x0, chasm.x0 + 14, l3 - 3, l3, d0 + 198, d0 + 220, S.floor)
	parapet(chasm.x0 + 13.5, d0 + 198, chasm.x0 + 13.5, d0 + 219, l3)
	for index = 0, 5 do
		local x, d = cx - 20 + index * 53 % 64, d0 + 16 + index * 37
		block(x, l4 + 3, d, 9, 10, 8, S.dark, 14, index * 41, 9)
		crystals(x + 9, l4, d + 4, 4 + index % 3, index % 2 == 0)
	end
	for _, x in { chasm.x0 + 3, chasm.x1 - 3 } do
		for _, d in { bridge - 9, bridge + 9 } do
			sink.light(block(x, l3 + 6, d, 1.4, 2, 1.4, S.flame), 50, 1.8, TORCH, d < bridge)
			block(x, l3 + 4, d, 2.6, 1.2, 2.6, S.iron)
		end
	end
	sink.spot("Bruecke", cx, l3, bridge)
	sink.camp(
		"Kluft",
		row(cx + 8, l4, d0 + 192, 4, 13),
		{ WanderRadius = 5, LeashRange = 70, AggroRange = 60 }
	)
	sink.chest("Kluft", cx + 48, l4, d0 + 8)
	sink.chest("Kluft", cx + 48, l4, d0 + 212)

	-- Old mines and archive.
	local mines = shell("AlteMinen")
	local bays = math.floor((mines.x1 - mines.x0) / 40)
	for index = 1, bays do
		local x = mines.x0 + (mines.x1 - mines.x0) * (index - 0.5) / bays
		for _, side in { -9, 9 } do
			block(x, l3 + 9, bridge + side, 2, 18, 2, S.wood)
		end
		block(x, l3 + 19, bridge, 2.4, 2, 22, S.wood)
		block(x + 12, l3 + 15, d0 + 66, 16, 30, 18, S.dark, 0, index * 23)
		crystals(x - 4, l3, d0 + 60 + index % 2 * 14, 5, index % 2 == 1)
		crystals(x, l3, d0 + 5, 6, index % 2 == 0)
		if index % 2 == 0 then
			block(x, l3 + 2.6, bridge - 14, 7, 3.4, 4.6, S.iron)
			block(x, l3 + 4.4, bridge - 14, 6, 1, 3.8, S.gold, 0, 12)
		else
			lantern(x, l3 + 16.5, bridge, 40)
		end
	end
	for _, side in { -1.6, 1.6 } do
		box(
			mines.x0 + 4,
			mines.x1 - 4,
			l3,
			l3 + 0.3,
			bridge - 14 + side - 0.2,
			bridge - 14 + side + 0.2,
			S.iron
		)
	end
	sink.camp("Minen", row((mines.x0 + mines.x1) / 2, l3, d0 + 30, 5, 13), {
		WanderRadius = 5,
		LeashRange = 70,
		AggroRange = 60,
	})
	sink.chest("Minen", mines.x0 + 8, l3, d0 + 20)
	sink.chest("Minen", mines.x1 - 8, l3, d0 + 122)

	local archive = shell("Archiv")
	local shelves = math.floor((archive.x1 - archive.x0 - 40) / 34)
	for index = 0, shelves - 1 do
		local x = archive.x0 + 24 + index * 34
		box(x - 11, x + 11, l3, l3 + 20, archive.d1 - 4, archive.d1, S.wood)
		box(x - 10, x + 10, l3 + 3, l3 + 18, archive.d1 - 4.4, archive.d1 - 4, S.paper)
		box(x - 2, x + 2, l3, l3 + 16, archive.d1 - 44, archive.d1 - 16, S.wood)
		box(x + 2, x + 2.4, l3 + 2, l3 + 14, archive.d1 - 43, archive.d1 - 17, S.paper)
		if index % 2 == 0 then
			lantern(x + 17, l3 + 14, archive.d1 - 2, 44)
			block(x + 17, l3 + 1.6, archive.d1 - 26, 7, 3.2, 4, S.wood)
			block(x + 17, l3 + 3.4, archive.d1 - 26, 3, 0.4, 2.4, S.paper, 0, 18)
		end
	end
	sink.camp("Archiv", row((archive.x0 + archive.x1) / 2, l3, archive.d0 + 22, 4, 13), {
		WanderRadius = 4,
		LeashRange = 60,
		AggroRange = 60,
	})
	sink.chest("Archiv", archive.x0 + 8, l3, archive.d1 - 12)
	sink.chest("Archiv", archive.x1 - 8, l3, archive.d1 - 12)

	-- Level 4: treasure vault, the guardian behind an inner gate.
	local vault = shell("Schatzgewoelbe")
	panels(vault, 50)
	local gate = (vault.x0 + vault.x1) / 2
	box(vault.x0, gate - 10, l4, l4 + 50, d0 + 100, d0 + 104, S.wall)
	box(gate + 10, vault.x1, l4, l4 + 50, d0 + 100, d0 + 104, S.wall)
	box(gate - 10, gate + 10, l4 + 27, l4 + 50, d0 + 100, d0 + 104, S.wall)
	sink.kit("gate-portal", gate, l4, d0 + 100, 0, 0.86, 0.86, 0.5)
	for _, side in { -1, 1 } do
		statue(gate + side * 34, l4, d0 + 90, 0, 0.8)
		brazier(gate + side * 16, l4, d0 + 88, 56, true)
		for _, d in { d0 + 124, d0 + 164 } do
			pillar(gate + side * 32, l4, d, 50)
		end
		brazier(gate + side * 18, l4, d0 + 170, 56, true)
		for index = 0, 6 do
			block(
				gate + side * (12 + index % 4 * 6),
				l4 + 1.4,
				d0 + 206 + index % 3 * 4,
				6,
				2.8 + index % 3,
				5,
				S.gold,
				0,
				index * 33
			)
		end
		drum(gate + side * 44, l4 + 1.4, d0 + 150, 2.8, 4, S.gold)
	end
	box(gate - 10, gate + 10, l4, l4 + 1, d0 + 196, d0 + 216, S.trim)
	box(gate - 8, gate + 8, l4 + 1, l4 + 2, d0 + 199, d0 + 216, S.trim)
	sink.light(block(gate, l4 + 40, d0 + 150, 5, 8, 5, S.crystal, 0, 45), 60, 1.6, CRYSTAL)
	sink.camp(
		"Gewoelbe",
		row(gate, l4, d0 + 60, 5, 13),
		{ WanderRadius = 5, LeashRange = 70, AggroRange = 70 }
	)
	sink.chest("Gewoelbe", vault.x0 + 8, l4, d0 + 12)
	sink.chest("Gewoelbe", vault.x0 + 8, l4, d0 + 80)
	sink.camp("Waechter_der_Tiefe", {
		{ gate, l4, d0 + 184 },
		{ gate - 14, l4, d0 + 146 },
		{ gate + 14, l4, d0 + 146 },
		{ gate - 16, l4, d0 + 128 },
		{ gate + 16, l4, d0 + 128 },
	}, { Boss = true, WanderRadius = 5, LeashRange = 80, AggroRange = 80 })
	for _, spot in
		{ { gate, 2, 208 }, { vault.x0 + 8, 0, 112 }, { vault.x0 + 8, 0, 190 }, { vault.x1 - 8, 0, 112 } }
	do
		sink.chest("Waechter_der_Tiefe", spot[1], l4 + spot[2], d0 + spot[3])
	end

	-- Underground lake: wading depth, ramps on two sides, an island at the end of a causeway.
	local lake = shell("TieferSee")
	local bx0, bx1, bd0, bd1 = lake.x0 + 24, lake.x1 - 16, d0 + 24, d0 + 200
	box(lake.x0 - T, bx0, l4 - 10, l4, lake.d0 - T, lake.d1 + T, S.floor)
	box(bx1, lake.x1 + T, l4 - 10, l4, lake.d0 - T, lake.d1 + T, S.floor)
	box(bx0, bx1, l4 - 10, l4, lake.d0 - T, bd0, S.floor)
	box(bx0, bx1, l4 - 10, l4, bd1, lake.d1 + T, S.floor)
	box(bx0, bx1, l4 - 10, l4 - 6, bd0, bd1, S.dark)
	box(bx0, bx1, l4 - 1.8, l4 - 1.6, bd0, bd1, S.water)
	local ix, id = (bx0 + bx1) / 2, (bd0 + bd1) / 2
	box(ix - 18, ix + 18, l4 - 6, l4, id - 18, id + 18, S.trim)
	box(ix - 4, ix + 4, l4 - 6, l4, bd0, id - 18, S.trim)
	wedge(bx0 + 7, l4 - 3, id, 30, 6, 14, S.wall, 270)
	wedge(bx1 - 7, l4 - 3, id, 30, 6, 14, S.wall, 90)
	for _, side in { -1, 1 } do
		for _, d in { bd0 + 30, bd1 - 30 } do
			block(ix + side * 38, l4 + 22, d, 9, 56, 9, S.dark, 0, 45)
			crystals(ix + side * 38, l4 - 3, d - 10, 6, true)
		end
		brazier(ix + side * 14, l4, id + 14, 50, side == 1)
		sink.spot("Seebecken", ix + side * 24, l4 - 6, id)
	end
	brazier(lake.x0 + 6, l4, d0 + 168, 46)
	sink.camp("See", row((lake.x0 + lake.x1) / 2, l4, d0 + 11, 5, 13), {
		WanderRadius = 4,
		LeashRange = 80,
		AggroRange = 70,
	})
	sink.chest("See", ix, l4, id + 10)
	sink.chest("See", lake.x1 - 7, l4, d0 + 212)
	sink.chest("See", lake.x0 + 8, l4, d0 + 8)
	return houses
end

-- ---------------------------------------------------------------------------------------------- terrain

-- Outer boxes of everything that must be free of rock.
local function hollows(p)
	local out = {}
	for _, room in roomsOf(p) do
		local pad = if room.open then 0 else T
		table.insert(out, {
			x0 = room.x0 - T,
			x1 = room.x1 + T,
			y0 = room.y - room.low,
			y1 = room.y + room.h + T,
			d0 = room.d0 - pad,
			d1 = room.d1 + pad,
		})
	end
	local drop = p.entry - p.head
	for step = 0, drop - 1, 8 do
		local to = math.min(step + 8, drop)
		table.insert(out, {
			x0 = PORTAL_X - 1.5 * to - (if to == drop then 6 else 0),
			x1 = PORTAL_X - 1.5 * step + (if step == 0 then 6 else 0),
			y0 = p.entry - to - (if step == 0 then 0 else 4),
			y1 = p.entry - step + (if step == 0 then 14 else 21),
			d0 = TUNNEL_D - 8,
			d1 = TUNNEL_D + 8,
		})
	end
	return out
end

-- World tiles that cover the hollows, or nil and the reason when one of them would touch the fortress. Boxes near the
-- fortress level get small tiles, so that no tile reaches over to it.
local function tilesOf(p)
	local F = frameOf(p.site)
	local inverse, base = F:Inverse(), p.site.y
	local tiles, count = {}, 0
	local function corners(x0, x1, z0, z1)
		return {
			Vector3.new(x0, 0, z0),
			Vector3.new(x0, 0, z1),
			Vector3.new(x1, 0, z0),
			Vector3.new(x1, 0, z1),
		}
	end
	local function flatBounds(frame, points)
		local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
		for _, point in points do
			local q = frame * point
			x0, x1, z0, z1 = math.min(x0, q.X), math.max(x1, q.X), math.min(z0, q.Z), math.max(z1, q.Z)
		end
		return x0, x1, z0, z1
	end
	local function cover(b, y0, y1, size)
		if y1 <= y0 then
			return
		end
		local x0, x1, z0, z1 = flatBounds(F, corners(b.x0 - 4, b.x1 + 4, -b.d1 - 4, -b.d0 + 4))
		local low, high = math.floor((base + y0) / 4 - 1) * 4, math.ceil((base + y1) / 4 + 1) * 4
		for tx = math.floor(x0 / size), math.ceil(x1 / size) - 1 do
			for tz = math.floor(z0 / size), math.ceil(z1 / size) - 1 do
				local lx0, lx1, lz0, lz1 =
					flatBounds(inverse, corners(tx * size, (tx + 1) * size, tz * size, (tz + 1) * size))
				if lx1 > b.x0 - 4 and lx0 < b.x1 + 4 and -lz0 > b.d0 - 4 and -lz1 < b.d1 + 4 then
					for ty = math.floor(low / 64), math.ceil(high / 64) - 1 do
						local key = size .. ":" .. tx .. ":" .. ty .. ":" .. tz
						local tile = tiles[key]
						if tile == nil then
							tile =
								{ x = tx * size, z = tz * size, size = size, y0 = math.huge, y1 = -math.huge }
							tile.lx0, tile.lx1, tile.ld0, tile.ld1 = lx0, lx1, -lz1, -lz0
							tiles[key] = tile
							count += 1
						end
						tile.y0 = math.min(tile.y0, math.max(low, ty * 64))
						tile.y1 = math.max(tile.y1, math.min(high, ty * 64 + 64))
					end
				end
			end
		end
		breathe()
	end
	for _, b in hollows(p) do
		cover(b, b.y0, math.min(b.y1, -60), 64)
		cover(b, math.max(b.y0, -60), b.y1, 16)
	end
	local list = {}
	for key, tile in tiles do
		for _, v in FORTRESS_VOLUMES do
			if
				tile.lx1 > v.x0
				and tile.lx0 < v.x1
				and tile.ld1 > v.d0
				and tile.ld0 < v.d1
				and tile.y1 - base > v.y0
				and tile.y0 - base < v.y1
			then
				return nil, "recorded terrain would touch the fortress"
			end
		end
		tile.key = key
		table.insert(list, tile)
	end
	table.sort(list, function(a, b)
		return a.key < b.key
	end)
	return list
end

local function record(tiles, store)
	for index, tile in tiles do
		local cell = Vector3.new(tile.x / 4, tile.y0 / 4, tile.z / 4)
		local size = Vector3.new(tile.size / 4, (tile.y1 - tile.y0) / 4, tile.size / 4)
		local last = cell + size - Vector3.one -- the region includes its last cell
		local saved = workspace.Terrain:CopyRegion(
			Region3int16.new(
				Vector3int16.new(cell.X, cell.Y, cell.Z),
				Vector3int16.new(last.X, last.Y, last.Z)
			)
		)
		local got = saved.SizeInCells
		assert(got.X == size.X and got.Y == size.Y and got.Z == size.Z, "a recorded tile has the wrong size")
		saved.Name = tostring(index)
		saved:SetAttribute("Corner", cell)
		saved.Parent = store
		breathe()
	end
end

local function carve(p)
	local F = frameOf(p.site)
	for _, b in hollows(p) do
		for x = b.x0, b.x1 - 0.01, 120 do
			for d = b.d0, b.d1 - 0.01, 120 do
				local x1, d1 = math.min(x + 120, b.x1), math.min(d + 120, b.d1)
				workspace.Terrain:FillBlock(
					F * CFrame.new((x + x1) / 2, (b.y0 + b.y1) / 2, -(d + d1) / 2),
					Vector3.new(x1 - x, b.y1 - b.y0, d1 - d),
					Enum.Material.Air
				)
				breathe()
			end
		end
	end
end

-- ---------------------------------------------------------------------------------------------- calls

local function prepare()
	if game:GetService("RunService"):IsRunning() then
		return nil, "run this in Edit mode, not during a playtest"
	end
	local site = readSite()
	if site == nil then
		return nil,
			"workspace."
				.. FORTRESS
				.. " has no valid attribute "
				.. SITE
				.. ": build the dwarf fortress first"
	end
	local lib = ServerStorage:FindFirstChild(LIB)
	for _, id in MODULES do
		local model = lib and lib:FindFirstChild("env-dwarfkit-" .. id)
		if model == nil or #model:GetChildren() == 0 then
			return nil,
				"module env-dwarfkit-"
					.. id
					.. " is not in ServerStorage."
					.. LIB
					.. ": run vr_kitplace prepare()"
		end
	end
	local p, reason = findLayout(site)
	if p == nil then
		return nil, reason
	end
	local tiles, problem = tilesOf(p)
	if tiles == nil then
		return nil, problem
	end
	local sink = newSink(nil, true, frameOf(site))
	local houses = construct(sink, p)
	local result = {
		ok = true,
		site = site,
		size = { x = 2 * p.half, d = p.depth },
		shift = { x = p.cx, d = p.d0 - FRONT },
		levels = { entry = site.y + p.entry, l2 = site.y + p.l2, l3 = site.y + p.l3, l4 = site.y + p.l4 },
		top = site.y + p.top,
		lowest = site.y + p.l4 - 10,
		cover = p.cover,
		houses = houses,
		parts = sink.parts,
		lights = sink.lights,
		shadowLights = sink.shadowLights,
		kitMeshes = sink.kitMeshes,
		terrainTiles = #tiles,
		caps = CAPS,
		camps = sink.camps,
		guards = sink.guards,
		chests = sink.chests,
		districts = sink.districts,
		spots = sink.spots,
	}
	for name, cap in CAPS do
		if result[name] > cap then
			return nil, string.format("%d %s are above the cap of %d", result[name], name, cap)
		end
	end
	return p, result, tiles
end

local function printBudget(r)
	print(
		string.format(
			"[Karsgrund] %dx%d, floors y %d / %d / %d, cover %.0f, %d houses; parts %d/%d, lights %d/%d (shadow %d/%d), "
				.. "kit meshes %d/%d, terrain tiles %d/%d; %d guards in %d camps, %d chests",
			r.size.x,
			r.size.d,
			r.levels.l2,
			r.levels.l3,
			r.levels.l4,
			r.cover,
			r.houses,
			r.parts,
			CAPS.parts,
			r.lights,
			CAPS.lights,
			r.shadowLights,
			CAPS.shadowLights,
			r.kitMeshes,
			CAPS.kitMeshes,
			r.terrainTiles,
			CAPS.terrainTiles,
			r.guards,
			r.camps,
			r.chests
		)
	)
end

function M.plan()
	local p, result = prepare()
	if p == nil then
		return fail(result)
	end
	printBudget(result)
	return result
end

function M.clear()
	if game:GetService("RunService"):IsRunning() then
		return fail("run this in Edit mode, not during a playtest")
	end
	local store, pasted = ServerStorage:FindFirstChild(STORE), 0
	if store then
		for _, saved in store:GetChildren() do
			local corner = saved:GetAttribute("Corner")
			workspace.Terrain:PasteRegion(saved, Vector3int16.new(corner.X, corner.Y, corner.Z), true)
			pasted += 1
			breathe()
		end
		store:Destroy() -- only after every tile is back
	end
	local root, removed = workspace:FindFirstChild(OUT), 0
	if root then
		removed = #root:GetChildren()
		root:Destroy()
	end
	return { ok = true, removed = removed, terrainTiles = pasted }
end

function M.build()
	if workspace:FindFirstChild(OUT) or ServerStorage:FindFirstChild(STORE) then
		return fail("the city or its recorded terrain exists already: clear() first")
	end
	local p, result, tiles = prepare()
	if p == nil then
		return fail(result)
	end
	-- Everything is recorded before the first voxel changes; the store counts only when it is complete.
	local store = Instance.new("Folder")
	store.Name = STORE
	local ok, problem = pcall(record, tiles, store)
	if not ok then
		store:Destroy()
		return fail("terrain could not be recorded, nothing was changed: " .. tostring(problem))
	end
	store.Parent = ServerStorage
	local root = Instance.new("Folder")
	root.Name = OUT
	root.Parent = workspace
	ok, problem = pcall(function()
		carve(p)
		construct(newSink(root, false, frameOf(p.site)), p)
	end)
	if not ok then
		M.clear()
		return fail("build failed and was undone: " .. tostring(problem))
	end
	printBudget(result)
	return result
end

return M
