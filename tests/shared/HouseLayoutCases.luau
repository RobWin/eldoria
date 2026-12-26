--!strict
-- Tests for src/shared/Eldoria/HouseLayout.luau and HousePieces.luau (pure) over the real data of the wooden houses
-- (tools/studio/vr_woodhouse_data.luau). No Studio execution.
type Case = { name: string, run: (any) -> () }

local SEEDS = 12

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function overlap(a: any, b: any): boolean
	return math.abs(a.x - b.x) < a.hx + b.hx - 0.001 and math.abs(a.z - b.z) < a.hz + b.hz - 0.001
end

-- Half sizes of a box of the data in the house frame, turned ones included.
local function boxOf(raw: any): any
	local p, s = raw.position, raw.size
	local x = raw.xAxis or { 1, 0, 0 }
	local y = raw.yAxis or { 0, 1, 0 }
	local z = { x[2] * y[3] - x[3] * y[2], x[3] * y[1] - x[1] * y[3], x[1] * y[2] - x[2] * y[1] }
	local h = {}
	for i = 1, 3 do
		h[i] = (math.abs(x[i]) * s[1] + math.abs(y[i]) * s[2] + math.abs(z[i]) * s[3]) / 2
	end
	return {
		name = raw.name or "",
		x = p[1],
		z = p[3],
		hx = h[1],
		hz = h[3],
		y0 = p[2] - h[2],
		y1 = p[2] + h[2],
	}
end

-- The input HouseContainers reads from the place, here straight from the data.
local function inputOf(house: any, yaw: number?): any
	local spot = house.chestSpot
	local input: any = {
		spot = { x = spot[1], y = spot[2], z = spot[3] },
		footprint = { w = house.footprint[1], d = house.footprint[2] },
		boxes = {},
		doors = {},
		windows = {},
		leaves = {},
		reserved = { { x = spot[1], z = spot[3], hx = 2.35, hz = 1.6, turn = math.rad(-(yaw or 0)) } },
	}
	for _, raw in ipairs(house.boxes) do
		table.insert(input.boxes, boxOf(raw))
	end
	for _, openable in ipairs(house.openables) do
		local closed = boxOf(openable.collider)
		if string.sub(openable.id, 1, 4) == "door" then
			table.insert(input.doors, closed)
			local leaf = openable.leaves[1]
			-- One leaf hinged at its left: a positive sign swings it into the room.
			if #openable.leaves == 1 and leaf.hingeSign == 1 then
				local at = leaf.position
				table.insert(input.leaves, {
					name = "leaf",
					x = at[1],
					z = at[3] - 4.5,
					hx = 0.3,
					hz = 4.5,
					y0 = closed.y0,
					y1 = closed.y1,
				})
			end
		else
			table.insert(input.windows, closed)
		end
	end
	return input
end

local function eachPlan(s: any, run: (string, any, any, { any }) -> ())
	for id, house in pairs(s.houses) do
		for seed = 1, SEEDS do
			local input = inputOf(house, seed * 37)
			local ok, err: any = pcall(function(): any
				run(id, input, s.layout.room(input), s.layout.plan(input, seed, 3))
				return nil
			end)
			check(ok, string.format("%s seed %d: %s", id, seed, tostring(err)))
		end
	end
end

local cases: { Case } = {
	{
		name = "house layout: every wooden house has a readable room inside its footprint",
		run = function(s)
			local count = 0
			for id, house in pairs(s.houses) do
				count += 1
				local input = inputOf(house)
				local room = s.layout.room(input)
				check(room, id .. " has no room")
				check(room.x1 - room.x0 > 12 and room.z1 - room.z0 > 11, id .. " room is too small")
				check(room.x0 > -input.footprint.w / 2 and room.x1 < input.footprint.w / 2, id .. " width")
				check(room.z0 > -input.footprint.d / 2 and room.z1 < input.footprint.d / 2, id .. " depth")
				for _, box in ipairs(input.boxes) do
					if string.sub(box.name, 1, 4) == "wall" then
						local inside = {
							x = (room.x0 + room.x1) / 2,
							z = (room.z0 + room.z1) / 2,
							hx = (room.x1 - room.x0) / 2,
							hz = (room.z1 - room.z0) / 2,
						}
						check(not overlap(inside, box), id .. ": " .. box.name .. " stands in the room")
					end
				end
			end
			check(count == 6, "six houses")
		end,
	},
	{
		name = "house layout: pieces stay in the room and touch no box of the house and no other piece",
		run = function(s)
			eachPlan(s, function(_id, input, room, pieces)
				for index, piece in ipairs(pieces) do
					check(piece.x - piece.hx >= room.x0 and piece.x + piece.hx <= room.x1, piece.kind .. " x")
					check(piece.z - piece.hz >= room.z0 and piece.z + piece.hz <= room.z1, piece.kind .. " z")
					for _, box in ipairs(input.boxes) do
						if box.y0 < piece.y1 - 0.05 and box.y1 > piece.y + 0.05 then
							check(not overlap(piece, box), piece.kind .. " in " .. box.name)
						end
					end
					for _, leaf in ipairs(input.leaves) do
						check(not overlap(piece, leaf), piece.kind .. " in an open door leaf")
					end
					for other = 1, index - 1 do
						local b = pieces[other]
						local apart = piece.y >= b.y1 or b.y >= piece.y1
						check(apart or not overlap(piece, b), piece.kind .. " in " .. b.kind)
					end
				end
			end)
		end,
	},
	{
		name = "house layout: the way in stays free and every container can be reached from the door",
		run = function(s)
			eachPlan(s, function(_id, input, room, pieces)
				local door = input.doors[1]
				local way = { x = door.x, z = room.z1 - 2, hx = door.hx, hz = 2 }
				for _, piece in ipairs(pieces) do
					check(not overlap(piece, way), piece.kind .. " blocks the door")
					if piece.container then
						local front = s.layout.front(piece)
						for _, box in ipairs(input.boxes) do
							if box.name ~= "floor" and box.y0 < room.y + 5 and box.y1 > room.y + 0.1 then
								check(not overlap(front, box), box.name .. " in front of the " .. piece.kind)
							end
						end
						for _, other in ipairs(pieces) do
							check(
								other == piece or other.y > room.y + 2 or not overlap(front, other),
								other.kind .. " in front of the " .. piece.kind
							)
						end
					end
				end
				-- An own, coarser walk: a body of 1.6 studs from the door to the front of every container.
				local seen: { [string]: boolean } = {}
				local queue = { { door.x, room.z1 - 1 } }
				local fronts = {}
				local head = 1
				while head <= #queue do
					local x, z = queue[head][1], queue[head][2]
					head += 1
					local key = math.round(x * 4) .. ":" .. math.round(z * 4)
					local me = { x = x, z = z, hx = 0.8, hz = 0.8 }
					local free = not seen[key] and x > room.x0 and x < room.x1 and z > room.z0 and z < room.z1
					seen[key] = true
					for _, box in ipairs(if free then input.boxes else {}) do
						local low = box.y0 < room.y + 5 and box.y1 > room.y + 0.6 and box.name ~= "floor"
						if low and string.sub(box.name, 1, 4) ~= "wall" and overlap(me, box) then
							free = false
						end
					end
					for index, piece in ipairs(if free then pieces else {}) do
						if piece.container and overlap(me, piece) then
							free = false
						elseif piece.container and overlap(me, s.layout.front(piece)) then
							fronts[index] = true
						end
					end
					if free then
						for _, step in ipairs({ { 0.5, 0 }, { -0.5, 0 }, { 0, 0.5 }, { 0, -0.5 } }) do
							table.insert(queue, { x + step[1], z + step[2] })
						end
					end
				end
				for index, piece in ipairs(pieces) do
					check(not piece.container or fronts[index], piece.kind .. " cannot be reached")
				end
			end)
		end,
	},
	{
		name = "house layout: the chest spot and a chest that is not turned with the house stay free",
		run = function(s)
			eachPlan(s, function(_id, input, room, pieces)
				local chest = input.reserved[1]
				local c, sn = math.cos(chest.turn), math.sin(chest.turn)
				for _, piece in ipairs(pieces) do
					if piece.y < room.y + 4 then
						-- Points all over the turned chest, none of them inside the piece.
						for a = -1, 1, 0.25 do
							for b = -1, 1, 0.25 do
								local u, v = a * chest.hx, b * chest.hz
								local x, z = chest.x + u * c + v * sn, chest.z - u * sn + v * c
								check(
									math.abs(x - piece.x) >= piece.hx - 0.001
										or math.abs(z - piece.z) >= piece.hz - 0.001,
									piece.kind .. " in the reserved chest"
								)
							end
						end
					end
				end
			end)
		end,
	},
	{
		name = "house layout: one to three containers of different kinds and the missing furnishings in every house",
		run = function(s)
			local containers, plans, furnishings = 0, 0, 0
			eachPlan(s, function(_id, _input, _room, pieces)
				local kinds: { [string]: boolean } = {}
				local count = 0
				for _, piece in ipairs(pieces) do
					check(not kinds[piece.kind], "twice: " .. piece.kind)
					kinds[piece.kind] = true
					if piece.container then
						count += 1
					else
						furnishings += 1
					end
				end
				check(count >= 1 and count <= 3, "containers: " .. count)
				containers += count
				plans += 1
			end)
			check(containers / plans >= 2, "houses need much more inside")
			check(furnishings / plans >= 1.5, "furnishings")
		end,
	},
	{
		name = "house layout: the same seed gives the same house, other seeds give others",
		run = function(s)
			local input = inputOf(s.houses["house-a"])
			local function text(seed: number): string
				local out = {}
				for _, piece in ipairs(s.layout.plan(input, seed, 3)) do
					table.insert(
						out,
						string.format("%s %.2f %.2f %d", piece.kind, piece.x, piece.z, piece.yaw)
					)
				end
				return table.concat(out, "; ")
			end
			check(text(7) == text(7), "repeatable")
			local different: { [string]: boolean } = {}
			local count = 0
			for seed = 1, 10 do
				local one = text(seed)
				count += if different[one] then 0 else 1
				different[one] = true
			end
			check(count >= 8, "variety, got " .. count)
			local rng = s.layout.random(0)
			for _ = 1, 1000 do
				local u = rng()
				check(u >= 0 and u < 1, "random number out of range")
			end
		end,
	},
	{
		name = "house layout: caps per house and server; an unreadable house gets nothing",
		run = function(s)
			local layout = s.layout
			check(layout.MAX_PER_HOUSE == 3 and layout.MAX_PER_SERVER == 150, "caps")
			check(layout.allowance(0) == 3 and layout.allowance(147) == 3, "full allowance")
			check(
				layout.allowance(149) == 1 and layout.allowance(150) == 0 and layout.allowance(400) == 0,
				"rest"
			)
			local function containers(input: any, limit: number): number
				local n = 0
				for _, piece in ipairs(layout.plan(input, 3, limit)) do
					n += if piece.container then 1 else 0
				end
				return n
			end
			local input = inputOf(s.houses["house-a"])
			check(
				containers(input, 0) == 0 and containers(input, 1) == 1 and containers(input, 99) <= 3,
				"limit"
			)
			local noDoor = inputOf(s.houses["house-a"])
			noDoor.doors = {}
			check(#layout.plan(noDoor, 3, 3) == 0, "no door")
			local noWalls = inputOf(s.houses["house-a"])
			noWalls.boxes = { noWalls.boxes[1] }
			check(#layout.plan(noWalls, 3, 3) == 0, "no room")
		end,
	},
	{
		name = "house pieces: at most 8 parts, every container has a moving leaf, closed parts stay in the box",
		run = function(s)
			local pieces = s.pieces
			check(pieces.MAX_PARTS == 8, "limit")
			local function each(list: any, container: boolean)
				for kind, piece in pairs(list) do
					check(#piece.parts <= 8, kind .. " has too many parts")
					local leaves = 0
					local names: { [string]: boolean } = {}
					for _, part in ipairs(piece.parts) do
						local label = kind .. "." .. part.name
						check(not names[part.name], label .. " twice")
						names[part.name] = true
						check(pieces.LOOKS[part.look], label .. " look")
						local limits =
							{ { -piece.w / 2, piece.w / 2 }, { 0, piece.h }, { -piece.d / 2, piece.d / 2 } }
						for axis = 1, 3 do
							local half = part.size[axis] / 2
							check(half > 0, label .. " size")
							check(
								part.at[axis] - half >= limits[axis][1] - 0.001
									and part.at[axis] + half <= limits[axis][2] + 0.001,
								label .. " leaves the box on axis " .. axis
							)
						end
						check(not part.cylinder or part.size[1] == part.size[3], label .. " is not round")
						if string.sub(part.name, 1, 4) == "Leaf" then
							leaves += 1
							check(
								(part.slide ~= nil)
									~= (part.hinge ~= nil and part.axis ~= nil and part.sign ~= nil),
								label .. " turns or slides"
							)
						end
					end
					check((leaves > 0) == container, kind .. " leaves")
					check(not container or piece.lift == nil, kind .. " stands on the floor")
				end
			end
			each(pieces.CONTAINERS, true)
			each(pieces.FURNISHINGS, false)
			for _, kind in ipairs({ "cupboard", "chest", "crate", "barrel", "drawers" }) do
				check(pieces.CONTAINERS[kind], kind)
			end
		end,
	},
}

return cases
