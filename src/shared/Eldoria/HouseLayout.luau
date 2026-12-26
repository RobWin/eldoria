--!strict
-- Pure, seeded placement of containers and furnishings inside one house (no Roblox services). Everything is in the frame
-- of the house: x right, z towards the street, floor at spot.y. The same input and seed always give the same layout.
-- Rules: a piece stands with its back to a wall, inside the room and the footprint; it touches no box of the house, no
-- reserved chest, no open door leaf, no window and no other piece; the way in stays free, and the front of every
-- container and every reserved chest can still be reached on foot from the door.

local HousePieces = require(script.Parent.HousePieces)

-- Axis-parallel in the house frame; hx, hz = half sizes.
export type Box = { name: string, x: number, z: number, hx: number, hz: number, y0: number, y1: number }
-- turn: radians about +Y (a loot chest is never turned with its house).
export type Reserved = { x: number, z: number, hx: number, hz: number, turn: number }
export type Input = {
	spot: { x: number, y: number, z: number }, -- a floor point inside the room (attribute ChestSpot)
	footprint: { w: number, d: number },
	boxes: { Box }, -- collision boxes; "wall ..." and "floor" are read by name
	doors: { Box }, -- closed door leaves, at least one
	windows: { Box }, -- closed shutters
	leaves: { Box }, -- door leaves in the open position
	reserved: { Reserved },
}
export type Room = { x0: number, x1: number, z0: number, z1: number, y: number }
export type Placed = {
	kind: string,
	container: boolean,
	x: number,
	y: number, -- bottom of the piece
	z: number,
	yaw: number, -- degrees; 0 = front towards +Z
	hx: number, -- half sizes in the house frame
	hz: number,
	y1: number,
}

local HouseLayout = {}

HouseLayout.MAX_PER_HOUSE = 3
HouseLayout.MAX_PER_SERVER = 150
HouseLayout.DOOR_DEPTH = 4 -- free floor behind a door
HouseLayout.FRONT_DEPTH = 2.2 -- free floor in front of a container

local WALL_GAP = 0.05
local STEP = 0.5
local TOLERANCE = 0.05 -- a wall read from the place is off by rounding; one that only touches the room is not in it
local BODY = 0.9 -- half width of a walking character
local WINDOW_DEPTH = 1.2
local STOOL_GAP = 1.9 -- the stool at the long side of a table, towards the room, is only a mesh without a box
local HEARTH_HEIGHT = 6 -- pot and tripod above the hearth box are only a mesh

local CONTAINER_KINDS = { "barrel", "chest", "crate", "cupboard", "drawers" }
local FURNISHING_KINDS = { "crockery", "tools", "bucket" }

-- Containers a house may still get when the server already has `used`.
function HouseLayout.allowance(used: number): number
	return math.clamp(HouseLayout.MAX_PER_SERVER - used, 0, HouseLayout.MAX_PER_HOUSE)
end

-- Park-Miller generator: only whole numbers below 2^53, so every machine gives the same row. Returns [0, 1).
function HouseLayout.random(seed: number): () -> number
	local state = math.floor(math.abs(seed)) % 2147483646 + 1
	return function(): number
		state = state * 16807 % 2147483647
		return (state - 1) / 2147483646
	end
end

local function shuffled<T>(list: { T }, rng: () -> number): { T }
	local out = table.clone(list)
	for i = #out, 2, -1 do
		local j = math.floor(rng() * i) + 1
		out[i], out[j] = out[j], out[i]
	end
	return out
end

local function starts(text: string, prefix: string): boolean
	return string.sub(text, 1, #prefix) == prefix
end

-- The free rectangle between the walls around the spot, or nil when the spot is not in a closed room.
function HouseLayout.room(input: Input): Room?
	local spot = input.spot
	local hw, hd = input.footprint.w / 2, input.footprint.d / 2
	local x0, x1, z0, z1 = -hw, hw, -hd, hd
	local floor = false
	local seen = { false, false, false, false }
	for _, box in ipairs(input.boxes) do
		if
			box.name == "floor"
			and math.abs(box.x - spot.x) < box.hx
			and math.abs(box.z - spot.z) < box.hz
		then
			floor = true
			x0, x1 = math.max(x0, box.x - box.hx), math.min(x1, box.x + box.hx)
			z0, z1 = math.max(z0, box.z - box.hz), math.min(z1, box.z + box.hz)
		end
	end
	-- Side walls first: the ones beside the spot. Then the walls in front of and behind it, at any place of the room.
	for _, box in ipairs(input.boxes) do
		if starts(box.name, "wall") and math.abs(box.z - spot.z) < box.hz then
			if box.x + box.hx <= spot.x then
				x0, seen[1] = math.max(x0, box.x + box.hx), true
			elseif box.x - box.hx >= spot.x then
				x1, seen[2] = math.min(x1, box.x - box.hx), true
			else
				return nil
			end
		end
	end
	for _, box in ipairs(input.boxes) do
		if
			starts(box.name, "wall")
			and math.abs(box.z - spot.z) >= box.hz
			and box.x + box.hx > x0 + TOLERANCE
			and box.x - box.hx < x1 - TOLERANCE
		then
			if box.z < spot.z then
				z0, seen[3] = math.max(z0, box.z + box.hz), true
			else
				z1, seen[4] = math.min(z1, box.z - box.hz), true
			end
		end
	end
	if not (floor and seen[1] and seen[2] and seen[3] and seen[4]) then
		return nil
	end
	return { x0 = x0, x1 = x1, z0 = z0, z1 = z1, y = spot.y }
end

local function overlaps(a: any, b: any): boolean
	return math.abs(a.x - b.x) < a.hx + b.hx - 1e-6 and math.abs(a.z - b.z) < a.hz + b.hz - 1e-6
end

-- Does an axis-parallel rectangle touch a turned one? (separating axes)
local function touches(a: any, b: Reserved): boolean
	local c, s = math.cos(b.turn), math.sin(b.turn)
	local dx, dz = b.x - a.x, b.z - a.z
	local ac, as = math.abs(c), math.abs(s)
	return math.abs(dx) < a.hx + b.hx * ac + b.hz * as
		and math.abs(dz) < a.hz + b.hx * as + b.hz * ac
		and math.abs(dx * c - dz * s) < b.hx + a.hx * ac + a.hz * as
		and math.abs(dx * s + dz * c) < b.hz + a.hx * as + a.hz * ac
end

-- The rectangle from a door or window to `depth` studs inside the room.
local function inward(room: Room, box: Box, depth: number): Box
	local out = table.clone(box)
	if box.hz <= box.hx then
		local face = if box.z > (room.z0 + room.z1) / 2 then room.z1 - depth else room.z0 + depth
		out.z, out.hz = (box.z + face) / 2, math.abs(box.z - face) / 2
	else
		local face = if box.x > (room.x0 + room.x1) / 2 then room.x1 - depth else room.x0 + depth
		out.x, out.hx = (box.x + face) / 2, math.abs(box.x - face) / 2
	end
	return out
end

-- What a new piece may not touch.
local function blockers(room: Room, input: Input): { Box }
	local out: { Box } = {}
	for _, box in ipairs(input.boxes) do
		if box.name ~= "floor" then
			local copy = table.clone(box)
			if box.name == "table" then
				if box.hx >= box.hz then
					copy.z += math.sign((room.z0 + room.z1) / 2 - box.z) * STOOL_GAP / 2
					copy.hz += STOOL_GAP / 2
				else
					copy.x += math.sign((room.x0 + room.x1) / 2 - box.x) * STOOL_GAP / 2
					copy.hx += STOOL_GAP / 2
				end
			elseif box.name == "hearth" then
				copy.y1 = math.max(copy.y1, room.y + HEARTH_HEIGHT)
			end
			table.insert(out, copy)
		end
	end
	for _, box in ipairs(input.leaves) do
		table.insert(out, box)
	end
	for _, box in ipairs(input.windows) do
		table.insert(out, inward(room, box, WINDOW_DEPTH))
	end
	for _, box in ipairs(input.doors) do
		local way = inward(room, box, HouseLayout.DOOR_DEPTH)
		way.y0, way.y1 = room.y, math.huge
		table.insert(out, way)
	end
	return out
end

-- Walks from the doors over a grid; returns reached(x, z, radius).
local function walk(room: Room, input: Input, pieces: { Placed }): (number, number, number) -> boolean
	local nx = math.floor((room.x1 - room.x0) / STEP)
	local nz = math.floor((room.z1 - room.z0) / STEP)
	local function centre(i: number, k: number): (number, number)
		return room.x0 + (i - 0.5) * STEP, room.z0 + (k - 0.5) * STEP
	end
	local solid: { any } = {}
	for _, box in ipairs(input.boxes) do
		if box.name ~= "floor" and box.y0 < room.y + 5 and box.y1 > room.y + 0.6 then
			table.insert(solid, box)
		end
	end
	for _, piece in ipairs(pieces) do
		if piece.container then
			table.insert(solid, piece)
		end
	end
	local free: { [number]: boolean } = {}
	for i = 1, nx do
		for k = 1, nz do
			local x, z = centre(i, k)
			local me = { x = x, z = z, hx = BODY, hz = BODY }
			local ok = true
			for _, box in ipairs(solid) do
				if overlaps(me, box) then
					-- The walls themselves only keep the middle of the body out: the room ends there anyway.
					ok = starts(box.name or "", "wall")
					if not ok then
						break
					end
				end
			end
			if ok then
				for _, chest in ipairs(input.reserved) do
					if touches(me, chest) then
						ok = false
						break
					end
				end
			end
			free[i * 1000 + k] = ok
		end
	end
	local reached: { [number]: boolean } = {}
	local queue: { { number } } = {}
	for _, door in ipairs(input.doors) do
		local way = inward(room, door, 1.5)
		for i = 1, nx do
			for k = 1, nz do
				local x, z = centre(i, k)
				local key = i * 1000 + k
				if
					free[key]
					and not reached[key]
					and math.abs(x - way.x) <= way.hx - BODY
					and math.abs(z - way.z) <= way.hz
				then
					reached[key] = true
					table.insert(queue, { i, k })
				end
			end
		end
	end
	local at = 1
	while at <= #queue do
		local i, k = queue[at][1], queue[at][2]
		at += 1
		for _, step in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
			local a, b = i + step[1], k + step[2]
			local key = a * 1000 + b
			if a >= 1 and a <= nx and b >= 1 and b <= nz and free[key] and not reached[key] then
				reached[key] = true
				table.insert(queue, { a, b })
			end
		end
	end
	return function(x: number, z: number, radius: number): boolean
		for _, cell in ipairs(queue) do
			local cx, cz = centre(cell[1], cell[2])
			if (cx - x) ^ 2 + (cz - z) ^ 2 <= radius ^ 2 then
				return true
			end
		end
		return false
	end
end

local FRONT: { [number]: { number } } =
	{ [0] = { 0, 1 }, [90] = { 1, 0 }, [180] = { 0, -1 }, [270] = { -1, 0 } }

-- The floor in front of a container.
function HouseLayout.front(piece: Placed): { x: number, z: number, hx: number, hz: number }
	local dir = FRONT[piece.yaw]
	local half = HouseLayout.FRONT_DEPTH / 2
	return {
		x = piece.x + dir[1] * (piece.hx + half),
		z = piece.z + dir[2] * (piece.hz + half),
		hx = if dir[1] ~= 0 then half else piece.hx,
		hz = if dir[2] ~= 0 then half else piece.hz,
	}
end

-- Every place along the four walls, in random order.
local function candidates(room: Room, kind: string, container: boolean, rng: () -> number): { Placed }
	local shape = if container then HousePieces.CONTAINERS[kind] else HousePieces.FURNISHINGS[kind]
	local out: { Placed } = {}
	local y = room.y + (shape.lift or 0)
	local function add(x: number, z: number, yaw: number, hx: number, hz: number)
		table.insert(out, {
			kind = kind,
			container = container,
			x = x,
			y = y,
			z = z,
			yaw = yaw,
			hx = hx,
			hz = hz,
			y1 = y + shape.h,
		})
	end
	local hw, hd = shape.w / 2, shape.d / 2
	for x = room.x0 + hw + WALL_GAP, room.x1 - hw - WALL_GAP, STEP do
		add(x, room.z0 + hd + WALL_GAP, 0, hw, hd)
		add(x, room.z1 - hd - WALL_GAP, 180, hw, hd)
	end
	for z = room.z0 + hw + WALL_GAP, room.z1 - hw - WALL_GAP, STEP do
		add(room.x0 + hd + WALL_GAP, z, 90, hd, hw)
		add(room.x1 - hd - WALL_GAP, z, 270, hd, hw)
	end
	return shuffled(out, rng)
end

local function fits(piece: Placed, room: Room, blocked: { Box }, input: Input, placed: { Placed }): boolean
	local function clear(rect: any, y0: number, y1: number): boolean
		for _, box in ipairs(blocked) do
			if box.y0 < y1 - 0.05 and box.y1 > y0 + 0.05 and overlaps(rect, box) then
				return false
			end
		end
		return true
	end
	if not clear(piece, piece.y, piece.y1) then
		return false
	end
	for _, chest in ipairs(input.reserved) do
		if piece.y < room.y + 4 and touches(piece, chest) then
			return false
		end
	end
	for _, other in ipairs(placed) do
		if overlaps(piece, other) and piece.y < other.y1 and other.y < piece.y1 then
			return false
		end
		-- Nothing stands in front of a container, and nothing that is there already in front of this one.
		if other.container and piece.y < room.y + 2 and overlaps(piece, HouseLayout.front(other)) then
			return false
		end
		if piece.container and other.y < room.y + 2 and overlaps(HouseLayout.front(piece), other) then
			return false
		end
	end
	if piece.container then
		local front = HouseLayout.front(piece)
		if
			front.x - front.hx < room.x0
			or front.x + front.hx > room.x1
			or front.z - front.hz < room.z0
			or front.z + front.hz > room.z1
		then
			return false
		end
		for _, box in ipairs(input.boxes) do
			if
				box.name ~= "floor"
				and box.y0 < room.y + 5
				and box.y1 > room.y + 0.05
				and overlaps(front, box)
			then
				return false
			end
		end
		for _, chest in ipairs(input.reserved) do
			if touches(front, chest) then
				return false
			end
		end
	end
	return true
end

-- Places up to maxContainers containers of different kinds, then the furnishings. An unreadable room gives nothing.
function HouseLayout.plan(input: Input, seed: number, maxContainers: number): { Placed }
	local placed: { Placed } = {}
	local room = HouseLayout.room(input)
	if room == nil or #input.doors == 0 then
		return placed
	end
	local rng = HouseLayout.random(seed)
	local blocked = blockers(room, input)
	-- A chest the furniture of the house already cuts off is not the fault of a new piece.
	local before = walk(room, input, {})
	local chests: { Reserved } = {}
	for _, chest in ipairs(input.reserved) do
		if before(chest.x, chest.z, chest.hx + BODY + 1) then
			table.insert(chests, chest)
		end
	end
	local function reachable(piece: Placed): boolean
		local with = table.clone(placed)
		table.insert(with, piece)
		local reached = walk(room, input, with)
		for _, one in ipairs(with) do
			if one.container then
				local front = HouseLayout.front(one)
				if not reached(front.x, front.z, 0.8) then
					return false
				end
			end
		end
		for _, chest in ipairs(chests) do
			if not reached(chest.x, chest.z, chest.hx + BODY + 1) then
				return false
			end
		end
		return true
	end
	local function try(kind: string, container: boolean): boolean
		for _, piece in ipairs(candidates(room, kind, container, rng)) do
			if fits(piece, room, blocked, input, placed) and (not container or reachable(piece)) then
				table.insert(placed, piece)
				return true
			end
		end
		return false
	end
	local limit = math.clamp(math.floor(maxContainers), 0, HouseLayout.MAX_PER_HOUSE)
	for _, kind in ipairs(shuffled(CONTAINER_KINDS, rng)) do
		if limit <= 0 then
			break
		elseif try(kind, true) then
			limit -= 1
		end
	end
	for _, kind in ipairs(FURNISHING_KINDS) do
		try(kind, false)
	end
	return placed
end

return HouseLayout
