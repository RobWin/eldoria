--!strict
--[[
	Eldoria - Hub hideout building recipes (pure, PROVISIONAL, session-only; slice C).
	Part lists (size, offset, colour, material) for the three stages. No Roblox services, no requires: the server
	builder (src/server/HideoutBuilder.luau) turns them into anchored parts on a land plot, tests pin the numbers.

	  HideoutBuild.recipe(stage)          -> recipe or nil: { parts, lights, stash, footprint, door? }
	  HideoutBuild.footprint(stage)       -> halfX, halfZ (studs around the plot centre; nil for an unknown stage)
	  HideoutBuild.contains(stage, dx, dz, margin) -> boolean (is the offset inside the footprint plus margin)
	  HideoutBuild.landing()              -> x, y, z (offset from the plot centre at ground level, in front of every
	                                         footprint; the same for every stage)
	  HideoutBuild.extent(part)           -> hx, hy, hz (half size of the world-aligned box around a rotated part)

	Offsets are relative to the plot centre at ground level (x right, y up, z towards the landing/door). A part:
	{ name, shape = "Block" | "Cylinder" | "Ball" | "Wedge", size = {x,y,z}, offset = {x,y,z} (its CENTRE), color = {r,g,b},
	  material = Enum.Material name, rotY, tilt (radians; CFrame.Angles(0,rotY,0) * CFrame.Angles(tilt,0,0)),
	  collide = false for decoration, transparency, stash = true (the stash chest), fire = true (flame) }.
	A Cylinder lies along its X axis (Roblox). A light: { part, color, brightness, range }.
]]

local HideoutBuild = {}

HideoutBuild.PLOT_SIZE = 96
HideoutBuild.STAGES = table.freeze({ "campfire", "tent", "house" })
HideoutBuild.MATERIALS = table.freeze({
	Slate = true,
	Cobblestone = true,
	WoodPlanks = true,
	Wood = true,
	Fabric = true,
	Neon = true,
	Glass = true,
	Brick = true,
	Ground = true,
	Rock = true,
})
-- Per stage: most parts and most lights.
HideoutBuild.BUDGET = table.freeze({
	campfire = table.freeze({ parts = 30, lights = 2 }),
	tent = table.freeze({ parts = 45, lights = 2 }),
	house = table.freeze({ parts = 130, lights = 3 }),
})
HideoutBuild.LANDING = table.freeze({ 0, 0, 34 })
HideoutBuild.HOUSE_SIZE = table.freeze({ 48, 40 }) -- outer walls (x, z)
HideoutBuild.DOOR = table.freeze({ width = 8, height = 10 })
HideoutBuild.CHEST_SIZE = table.freeze({ 4, 2.5, 2.5 })

local STONE = { 118, 116, 110 }
local STONE_DARK = { 86, 84, 80 }
local WOOD_DARK = { 82, 56, 34 }
local WOOD_MID = { 138, 98, 58 }
local WOOD_LIGHT = { 178, 138, 88 }
local ROOF = { 118, 54, 42 }
local CANVAS = { 198, 180, 140 }
local CANVAS_DARK = { 156, 66, 52 }

type Part = { [string]: any }
type Builder = { parts: { Part }, lights: { any }, stash: any }

local function newBuilder(): Builder
	return { parts = {}, lights = {}, stash = nil }
end

-- A box standing on y0 with its centre at (cx, cz).
local function add(
	b: Builder,
	name: string,
	shape: string,
	cx: number,
	y0: number,
	cz: number,
	sx: number,
	sy: number,
	sz: number,
	color: { number },
	material: string,
	extra: Part?
): Part
	local part: Part = {
		name = name,
		shape = shape,
		size = { sx, sy, sz },
		offset = { cx, y0 + sy / 2, cz },
		color = color,
		material = material,
		rotY = 0,
		tilt = 0,
	}
	if extra then
		for key, value in pairs(extra) do
			part[key] = value
		end
	end
	table.insert(b.parts, part)
	return part
end

local function box(
	b: Builder,
	name: string,
	cx: number,
	y0: number,
	cz: number,
	sx: number,
	sy: number,
	sz: number,
	color: { number },
	material: string,
	extra: Part?
): Part
	return add(b, name, "Block", cx, y0, cz, sx, sy, sz, color, material, extra)
end

local function chest(b: Builder, cx: number, y0: number, cz: number)
	local size = HideoutBuild.CHEST_SIZE
	box(b, "Stash", cx, y0, cz, size[1], size[2], size[3], WOOD_MID, "WoodPlanks", { stash = true })
	box(
		b,
		"StashBand",
		cx,
		y0 + size[2] - 0.7,
		cz,
		size[1] + 0.2,
		0.5,
		size[3] + 0.2,
		STONE_DARK,
		"Slate",
		{ collide = false }
	)
	b.stash = { cx, y0 + size[2] / 2, cz }
end

-- Turns a built tent a quarter turn so that its entrance (+x) faces +z, the side of the landing.
local function turnQuarter(b: Builder)
	for _, part in ipairs(b.parts) do
		local o = part.offset
		part.offset = { -o[3], o[2], o[1] }
		part.rotY = part.rotY - math.pi / 2
	end
	if b.stash then
		b.stash = { -b.stash[3], b.stash[2], b.stash[1] }
	end
end

local function campfire(): Builder
	local b = newBuilder()
	box(b, "Ash", 0, 0, 0, 5.6, 0.25, 5.6, STONE_DARK, "Ground", { collide = false })
	for i = 1, 10 do
		local angle = (i - 1) / 10 * math.pi * 2
		local h = 1.1 + (i % 3) * 0.25
		box(
			b,
			"RingStone" .. i,
			math.cos(angle) * 3.4,
			0,
			math.sin(angle) * 3.4,
			1.9,
			h,
			1.6,
			if i % 2 == 0 then STONE else STONE_DARK,
			"Cobblestone",
			{ rotY = -angle }
		)
	end
	for i = 0, 2 do
		add(
			b,
			"Log" .. (i + 1),
			"Cylinder",
			0,
			0.25 + i * 0.4,
			0,
			4.6,
			0.9,
			0.9,
			WOOD_DARK,
			"Wood",
			{ rotY = i * math.pi / 3, collide = false }
		)
	end
	add(
		b,
		"Flame",
		"Ball",
		0,
		1.3,
		0,
		2.2,
		2.6,
		2.2,
		{ 255, 128, 36 },
		"Neon",
		{ collide = false, fire = true }
	)
	add(b, "FlameCore", "Ball", 0, 1.1, 0, 1.2, 1.6, 1.2, { 255, 224, 120 }, "Neon", { collide = false })
	add(b, "SeatLog1", "Cylinder", 5.8, 0, 2.6, 4, 1.4, 1.4, WOOD_MID, "Wood", { rotY = 1.2 })
	add(b, "SeatLog2", "Cylinder", -3.6, 0, 5.6, 4, 1.4, 1.4, WOOD_MID, "Wood", { rotY = -0.3 })
	chest(b, -5.6, 0, -4.4)
	table.insert(b.lights, { part = "Flame", color = { 255, 170, 80 }, brightness = 2, range = 28 })
	return b
end

local function tent(): Builder
	local b = newBuilder()
	local depth, rise, halfLength = 5.5, 6.5, 7
	local slope = math.atan2(rise, depth)
	local length = math.sqrt(depth * depth + rise * rise) + 0.5
	-- Built with the ridge along x and the entrance at +x; turned at the end.
	for _, side in ipairs({ 1, -1 }) do
		box(
			b,
			if side == 1 then "RoofFront" else "RoofBack",
			0,
			0.2 + rise / 2 - 0.175,
			side * depth / 2,
			halfLength * 2,
			0.35,
			length,
			if side == 1 then CANVAS else CANVAS_DARK,
			"Fabric",
			{ tilt = side * slope }
		)
	end
	add(b, "RidgePole", "Cylinder", 0, rise + 0.1, 0, halfLength * 2 + 1.4, 0.5, 0.5, WOOD_DARK, "Wood")
	-- The closed back end: stepped bands that follow the slope.
	for i = 0, 3 do
		local band = rise / 4
		local width = 2 * depth * (1 - (i + 0.75) / 4)
		box(
			b,
			"BackBand" .. (i + 1),
			-halfLength + 0.15,
			0.2 + i * band,
			0,
			0.3,
			band,
			math.max(width, 0.6),
			CANVAS,
			"Fabric"
		)
	end
	-- The entrance: two flaps folded back, open between them.
	local flapDz = depth * 0.95 - 0.9
	local flapDy = rise * 0.86
	local flapLength = math.sqrt(flapDz * flapDz + flapDy * flapDy)
	for _, side in ipairs({ 1, -1 }) do
		box(
			b,
			if side == 1 then "FlapRight" else "FlapLeft",
			halfLength - 0.15,
			0.2 + flapDy / 2 - flapLength / 2,
			side * (depth * 0.95 + 0.9) / 2,
			0.3,
			flapLength,
			1.7,
			CANVAS_DARK,
			"Fabric",
			{ tilt = -side * math.atan2(flapDz, flapDy), collide = false }
		)
	end
	box(
		b,
		"Groundsheet",
		0,
		0,
		0,
		halfLength * 2 - 0.6,
		0.18,
		depth * 2 - 1.4,
		{ 74, 62, 50 },
		"Fabric",
		{ collide = false }
	)
	box(b, "Bedroll", -2.4, 0.18, 0, 5, 0.6, 2.2, { 120, 70, 60 }, "Fabric", { collide = false })
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			box(
				b,
				"Peg" .. (sx > 0 and "R" or "L") .. (sz > 0 and "F" or "B"),
				sx * (halfLength + 0.6),
				0,
				sz * (depth + 0.9),
				0.4,
				1.2,
				0.4,
				WOOD_DARK,
				"Wood",
				{ collide = false }
			)
		end
	end
	chest(b, 10, 0, -3.4)
	box(b, "LanternPost", 10, 0, 3.6, 0.4, 4.6, 0.4, WOOD_DARK, "Wood")
	box(b, "Lantern", 10, 4.6, 3.6, 0.9, 1.1, 0.9, { 255, 196, 110 }, "Neon", { collide = false })
	table.insert(b.lights, { part = "Lantern", color = { 255, 190, 110 }, brightness = 1.6, range = 24 })
	turnQuarter(b)
	return b
end

-- Wall pieces along x (alongX) or z at the fixed coordinate, with openings { c = centre, w, b = bottom, t = top } (heights
-- above the wall foot) left free. Sills and lintels close the rest.
local function wall(
	b: Builder,
	prefix: string,
	alongX: boolean,
	fixed: number,
	a0: number,
	a1: number,
	thick: number,
	foot: number,
	height: number,
	openings: { any },
	color: { number },
	material: string
)
	table.sort(openings, function(p, q)
		return p.c < q.c
	end)
	local count = 0
	local function piece(from: number, to: number, y0: number, y1: number)
		if to - from < 0.05 or y1 - y0 < 0.05 then
			return
		end
		count += 1
		local centre = (from + to) / 2
		local name = prefix .. count
		if alongX then
			box(b, name, centre, y0, fixed, to - from, y1 - y0, thick, color, material)
		else
			box(b, name, fixed, y0, centre, thick, y1 - y0, to - from, color, material)
		end
	end
	local cursor = a0
	for _, o in ipairs(openings) do
		local o0, o1 = o.c - o.w / 2, o.c + o.w / 2
		piece(cursor, o0, foot, foot + height)
		if o.b > 0.3 then
			piece(o0, o1, foot, foot + o.b)
		end
		piece(o0, o1, foot + o.t, foot + height)
		cursor = o1
	end
	piece(cursor, a1, foot, foot + height)
end

local function windowDressing(
	b: Builder,
	name: string,
	alongX: boolean,
	fixed: number,
	c: number,
	w: number,
	foot: number,
	bottom: number,
	top: number,
	outward: number
)
	local glassY, glassH = foot + bottom, top - bottom
	local out = fixed + outward * 1.15
	if alongX then
		box(
			b,
			name .. "Glass",
			c,
			glassY,
			fixed,
			w,
			glassH,
			0.25,
			{ 170, 205, 225 },
			"Glass",
			{ transparency = 0.55 }
		)
		box(b, name .. "Sill", c, glassY - 0.35, out, w + 1, 0.4, 1, WOOD_DARK, "Wood", { collide = false })
		box(
			b,
			name .. "ShutterL",
			c - w / 2 - 0.45,
			glassY,
			out,
			0.8,
			glassH,
			0.3,
			WOOD_DARK,
			"WoodPlanks",
			{ collide = false }
		)
		box(
			b,
			name .. "ShutterR",
			c + w / 2 + 0.45,
			glassY,
			out,
			0.8,
			glassH,
			0.3,
			WOOD_DARK,
			"WoodPlanks",
			{ collide = false }
		)
	else
		box(
			b,
			name .. "Glass",
			fixed,
			glassY,
			c,
			0.25,
			glassH,
			w,
			{ 170, 205, 225 },
			"Glass",
			{ transparency = 0.55 }
		)
		box(b, name .. "Sill", out, glassY - 0.35, c, 1, 0.4, w + 1, WOOD_DARK, "Wood", { collide = false })
		box(
			b,
			name .. "ShutterL",
			out,
			glassY,
			c - w / 2 - 0.45,
			0.3,
			glassH,
			0.8,
			WOOD_DARK,
			"WoodPlanks",
			{ collide = false }
		)
		box(
			b,
			name .. "ShutterR",
			out,
			glassY,
			c + w / 2 + 0.45,
			0.3,
			glassH,
			0.8,
			WOOD_DARK,
			"WoodPlanks",
			{ collide = false }
		)
	end
end

local function house(): Builder
	local b = newBuilder()
	local plinth, wallHeight = 1.2, 14
	local floorTop = plinth + 0.2
	local wallTop = plinth + wallHeight
	local halfW, halfD = HideoutBuild.HOUSE_SIZE[1] / 2, HideoutBuild.HOUSE_SIZE[2] / 2 -- 24, 20
	local door = HideoutBuild.DOOR

	box(b, "Plinth", 0, 0, 0, halfW * 2 + 2, plinth, halfD * 2 + 2, STONE, "Cobblestone")
	box(b, "Floor", 0, plinth, 0, halfW * 2 - 4, 0.2, halfD * 2 - 4, WOOD_LIGHT, "WoodPlanks")

	-- Front wall (+z) with the door and two windows, back wall with one window, side walls with two each.
	wall(b, "FrontWall", true, halfD - 1, -halfW, halfW, 2, plinth, wallHeight, {
		{ c = 0, w = door.width, b = 0, t = door.height },
		{ c = -14, w = 6, b = 4, t = 10 },
		{ c = 14, w = 6, b = 4, t = 10 },
	}, WOOD_MID, "WoodPlanks")
	wall(
		b,
		"BackWall",
		true,
		-(halfD - 1),
		-halfW,
		halfW,
		2,
		plinth,
		wallHeight,
		{ { c = 10, w = 6, b = 4, t = 10 } },
		WOOD_MID,
		"WoodPlanks"
	)
	for _, side in ipairs({ 1, -1 }) do
		local prefix = if side == 1 then "EastWall" else "WestWall"
		wall(b, prefix, false, side * (halfW - 1), -(halfD - 2), halfD - 2, 2, plinth, wallHeight, {
			{ c = -8, w = 6, b = 4, t = 10 },
			{ c = 8, w = 6, b = 4, t = 10 },
		}, WOOD_MID, "WoodPlanks")
	end
	windowDressing(b, "FrontWinL", true, halfD - 1, -14, 6, plinth, 4, 10, 1)
	windowDressing(b, "FrontWinR", true, halfD - 1, 14, 6, plinth, 4, 10, 1)
	windowDressing(b, "BackWin", true, -(halfD - 1), 10, 6, plinth, 4, 10, -1)
	for _, side in ipairs({ 1, -1 }) do
		local prefix = if side == 1 then "EastWin" else "WestWin"
		windowDressing(b, prefix .. "A", false, side * (halfW - 1), -8, 6, plinth, 4, 10, side)
		windowDressing(b, prefix .. "B", false, side * (halfW - 1), 8, 6, plinth, 4, 10, side)
	end

	-- Corner posts and the door frame.
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			box(
				b,
				"Post" .. (sx > 0 and "E" or "W") .. (sz > 0 and "F" or "B"),
				sx * (halfW - 0.5),
				plinth,
				sz * (halfD - 0.5),
				3,
				wallHeight + 0.4,
				3,
				WOOD_DARK,
				"Wood"
			)
		end
	end
	for _, sx in ipairs({ -1, 1 }) do
		box(
			b,
			"DoorJamb" .. (sx > 0 and "R" or "L"),
			sx * (door.width / 2 + 0.4),
			plinth,
			halfD - 1,
			0.8,
			door.height,
			2.5,
			WOOD_DARK,
			"Wood"
		)
	end

	-- The roof: two slabs from the eaves (overhang 3) to the ridge, gables as stepped bands, a ridge beam.
	local reach, rise, thick = halfD + 3, 10, 1.2
	local eaveY = wallTop - 0.6
	local slope = math.atan2(rise, reach)
	local slab = math.sqrt(reach * reach + rise * rise) + 0.8
	for _, side in ipairs({ 1, -1 }) do
		box(
			b,
			if side == 1 then "RoofFront" else "RoofBack",
			0,
			eaveY + rise / 2 - thick / 2,
			side * reach / 2,
			halfW * 2 + 4,
			thick,
			slab,
			ROOF,
			"Slate",
			{ tilt = side * slope }
		)
	end
	box(b, "RidgeBeam", 0, eaveY + rise - 0.1, 0, halfW * 2 + 4.4, 1, 1.8, WOOD_DARK, "Wood")
	-- Gable ends: two wedges per end meeting at the ridge line (z = 0). A wedge's tall face is local +Z, so the
	-- +z half is turned by pi to put it at z = 0.
	for _, side in ipairs({ 1, -1 }) do
		for _, half in ipairs({ 1, -1 }) do
			add(
				b,
				(if side == 1 then "GableE" else "GableW") .. (if half == 1 then "F" else "B"),
				"Wedge",
				side * (halfW - 1),
				wallTop,
				half * 10,
				1.8,
				8.7,
				20,
				WOOD_MID,
				"WoodPlanks",
				{ rotY = if half == 1 then math.pi else 0 }
			)
		end
	end

	-- Chimney against the back wall, inside; it pierces the roof.
	local chimneyTop = eaveY + rise + 2.6
	box(b, "Chimney", -14, plinth, -(halfD - 3.5), 5, chimneyTop - plinth, 4, STONE, "Brick")
	box(b, "ChimneyCap", -14, chimneyTop, -(halfD - 3.5), 6, 0.9, 5, STONE_DARK, "Slate")
	box(
		b,
		"Ember",
		-14,
		floorTop + 0.6,
		-(halfD - 5.5),
		2.6,
		0.9,
		0.6,
		{ 255, 120, 40 },
		"Neon",
		{ collide = false }
	)
	box(b, "Hearth", -14, floorTop, -(halfD - 6.4), 7, 0.4, 2, STONE_DARK, "Slate")
	table.insert(b.lights, { part = "Ember", color = { 255, 160, 80 }, brightness = 2, range = 30 })

	-- Furniture (kept out of the line from the door to the middle of the room).
	box(b, "TableTop", 11, floorTop + 2.6, 1, 6, 0.5, 3.4, WOOD_LIGHT, "WoodPlanks")
	box(b, "TableLegL", 9, floorTop, 1, 0.8, 2.6, 2.6, WOOD_DARK, "Wood")
	box(b, "TableLegR", 13, floorTop, 1, 0.8, 2.6, 2.6, WOOD_DARK, "Wood")
	box(b, "BedFrame", -17.5, floorTop, 9, 6, 1.2, 10, WOOD_DARK, "Wood")
	box(
		b,
		"Mattress",
		-17.5,
		floorTop + 1.2,
		9,
		5.4,
		0.8,
		9.4,
		{ 168, 150, 120 },
		"Fabric",
		{ collide = false }
	)
	box(
		b,
		"Pillow",
		-17.5,
		floorTop + 2,
		12.8,
		3.4,
		0.6,
		1.6,
		{ 220, 214, 200 },
		"Fabric",
		{ collide = false }
	)
	box(b, "Rug", 8, floorTop, -4, 10, 0.1, 8, CANVAS_DARK, "Fabric", { collide = false })
	chest(b, 15, floorTop, -(halfD - 4.5))

	-- A lantern beside the door, outside.
	box(
		b,
		"LanternBracket",
		7,
		wallTop - 5.4,
		halfD + 0.5,
		0.4,
		0.4,
		1.4,
		WOOD_DARK,
		"Wood",
		{ collide = false }
	)
	box(
		b,
		"Lantern",
		7,
		wallTop - 6.8,
		halfD + 1.1,
		0.9,
		1.2,
		0.9,
		{ 255, 196, 110 },
		"Neon",
		{ collide = false }
	)
	table.insert(b.lights, { part = "Lantern", color = { 255, 190, 110 }, brightness = 1.4, range = 22 })
	return b
end

local BUILDERS: { [string]: () -> Builder } = { campfire = campfire, tent = tent, house = house }

function HideoutBuild.extent(part: any): (number, number, number)
	local sx, sy, sz = part.size[1] / 2, part.size[2] / 2, part.size[3] / 2
	local tilt, yaw = part.tilt or 0, part.rotY or 0
	local hy = math.abs(math.cos(tilt)) * sy + math.abs(math.sin(tilt)) * sz
	local hz = math.abs(math.sin(tilt)) * sy + math.abs(math.cos(tilt)) * sz
	local hx = math.abs(math.cos(yaw)) * sx + math.abs(math.sin(yaw)) * hz
	local hzz = math.abs(math.sin(yaw)) * sx + math.abs(math.cos(yaw)) * hz
	return hx, hy, hzz
end

local cache: { [string]: any } = {}

function HideoutBuild.recipe(stage: any): any
	if type(stage) ~= "string" or BUILDERS[stage] == nil then
		return nil
	end
	local hit = cache[stage]
	if hit ~= nil then
		return hit
	end
	local built = BUILDERS[stage]()
	local halfX, halfZ = 0, 0
	for _, part in ipairs(built.parts) do
		local hx, _, hz = HideoutBuild.extent(part)
		halfX = math.max(halfX, math.abs(part.offset[1]) + hx)
		halfZ = math.max(halfZ, math.abs(part.offset[3]) + hz)
	end
	local recipe = {
		stage = stage,
		parts = built.parts,
		lights = built.lights,
		stash = built.stash,
		footprint = { math.ceil(halfX + 1), math.ceil(halfZ + 1) },
		door = if stage == "house" then HideoutBuild.DOOR else nil,
	}
	cache[stage] = recipe
	return recipe
end

function HideoutBuild.footprint(stage: any): (number?, number?)
	local recipe = HideoutBuild.recipe(stage)
	if recipe == nil then
		return nil, nil
	end
	return recipe.footprint[1], recipe.footprint[2]
end

function HideoutBuild.contains(stage: any, dx: number, dz: number, margin: number): boolean
	local halfX, halfZ = HideoutBuild.footprint(stage)
	if halfX == nil or halfZ == nil then
		return false
	end
	return math.abs(dx) <= halfX + margin and math.abs(dz) <= halfZ + margin
end

function HideoutBuild.landing(): (number, number, number)
	return HideoutBuild.LANDING[1], HideoutBuild.LANDING[2], HideoutBuild.LANDING[3]
end

return HideoutBuild
