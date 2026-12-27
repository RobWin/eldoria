--!strict
-- Tests for the generated Crown watchtower data (tools/studio/crown_tower_data.luau) against the pure container layout
-- (src/shared/Eldoria/HouseLayout.luau). Own subject key (tower); the wooden-house cases keep their own subject and count. No Studio execution.
type Case = { name: string, run: (any) -> () }

local SEEDS = 24

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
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

-- The leaf of the open door as HouseContainers would read it: the leaf turns about its hinge by angle * sign (CFrame.Angles about +Y).
local function openLeaf(openable: any): any
	local leaf = openable.leaves[1]
	local theta = math.rad(openable.openAngle * leaf.hingeSign)
	local c, s = math.cos(theta), math.sin(theta)
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, u in ipairs({ -leaf.leafBack, leaf.leafLength }) do
		for _, v in ipairs({ -leaf.leafThickness / 2, leaf.leafThickness / 2 }) do
			local x = leaf.position[1] + u * c + v * s
			local z = leaf.position[3] - u * s + v * c
			minX, maxX, minZ, maxZ =
				math.min(minX, x), math.max(maxX, x), math.min(minZ, z), math.max(maxZ, z)
		end
	end
	return {
		x = (minX + maxX) / 2,
		z = (minZ + maxZ) / 2,
		hx = (maxX - minX) / 2,
		hz = (maxZ - minZ) / 2,
		minZ = minZ,
	}
end

local function inputOf(house: any): any
	local spot = house.chestSpot
	local input: any = {
		spot = { x = spot[1], y = spot[2], z = spot[3] },
		footprint = { w = house.footprint[1], d = house.footprint[2] },
		boxes = {},
		doors = {},
		windows = {},
		leaves = {},
		reserved = { { x = spot[1], z = spot[3], hx = 2.35, hz = 1.6, turn = 0 } },
	}
	for _, raw in ipairs(house.boxes) do
		table.insert(input.boxes, boxOf(raw))
	end
	for _, openable in ipairs(house.openables) do
		table.insert(input.doors, boxOf(openable.collider))
	end
	return input
end

local cases: { Case } = {
	{
		name = "crown tower: one floor, four wall sides, a ladder marker without collision, an outward door and a TrussPart",
		run = function(s)
			local tower = s.tower
			local floors, walls, marker = 0, {}, nil
			for _, box in ipairs(tower.boxes) do
				if box.name == "floor" then
					floors += 1
				end
				if string.sub(box.name, 1, 4) == "wall" then
					table.insert(walls, box.name)
				end
				if box.name == "nocontainer_ladder" then
					marker = box
				end
			end
			check(floors == 1, "exactly one floor box")
			check(#walls == 5, "four sides, the front in two pieces: " .. #walls)
			check(marker and marker.canCollide == false and marker.canQuery == false, "ladder marker flags")
			check(#tower.ladders == 1, "one ladder")
			local truss = tower.ladders[1]
			check(truss.size[1] == 2 and truss.size[3] == 2, "truss is 2 x 2")
			-- Half sunk into the back wall: its centre lies on the inner face (z = -7), it runs from the floor to 0.5 above the deck.
			check(math.abs(truss.position[3] + 7) < 0.001, "truss centre on the back wall inner face")
			check(math.abs(truss.position[2] - truss.size[2] / 2 - 0.6) < 0.001, "truss starts at the floor")
			check(
				math.abs(truss.position[2] + truss.size[2] / 2 - 35.5) < 0.001,
				"truss ends 0.5 above the deck"
			)
			-- Regression: a climb volume reaching the railing top (38.5) let a player climb over the rail and fall.
			local trussTop = truss.position[2] + truss.size[2] / 2
			check(
				trussTop - 35 <= 0.6 and trussTop < 38.5 - 1,
				"truss top at most 0.6 above the deck, clearly below the railing top"
			)
			local leaf = tower.openables[1].leaves[1]
			check(leaf.hingeSign == -1, "the leaf opens outward")
			check(s.doorway.width >= 8 and s.doorway.height >= 11, "door size")
		end,
	},
	{
		name = "crown tower: the room is readable and a container is placed over several seeds; nothing stands in the climb column or the hatch",
		run = function(s)
			local tower = s.tower
			local input = inputOf(tower)
			local room = s.layout.room(input)
			check(room, "the tower has no readable room")
			check(
				math.abs((room.x1 - room.x0) - 14) < 0.01 and math.abs((room.z1 - room.z0) - 14) < 0.01,
				"interior is 14 x 14"
			)
			local placed, plans = 0, 0
			for seed = 1, SEEDS do
				local pieces = s.layout.plan(input, seed, 3)
				plans += 1
				for _, piece in ipairs(pieces) do
					if piece.container then
						placed += 1
					end
					check(piece.x - piece.hx >= room.x0 and piece.x + piece.hx <= room.x1, piece.kind .. " x")
					check(piece.z - piece.hz >= room.z0 and piece.z + piece.hz <= room.z1, piece.kind .. " z")
					-- Climb column (x +-1.5, 3 studs in front of the back wall, Roblox frame z = -y) and the ladder foot marker stay free.
					local column = { x = 0, z = -4.5, hx = 1.5, hz = 1.5 }
					check(
						math.abs(piece.x - column.x) >= piece.hx + column.hx
							or math.abs(piece.z - column.z) >= piece.hz + column.hz,
						piece.kind .. " stands in the climb column"
					)
					for _, box in ipairs(input.boxes) do
						if box.name == "nocontainer_ladder" then
							check(
								math.abs(piece.x - box.x) >= piece.hx + box.hx
									or math.abs(piece.z - box.z) >= piece.hz + box.hz,
								piece.kind .. " stands on the ladder foot"
							)
						end
					end
				end
			end
			check(plans == SEEDS and placed >= 1, "no container placed over " .. SEEDS .. " seeds")
		end,
	},
	{
		name = "crown tower: the open door leaf lies outside the room and the door collider closes the opening",
		run = function(s)
			local tower = s.tower
			local input = inputOf(tower)
			local room = s.layout.room(input)
			check(room, "room")
			local open = openLeaf(tower.openables[1])
			-- The front is +Z: the open leaf must be beyond the front wall inner face.
			check(
				open.minZ >= room.z1 - 0.001,
				"the open leaf reaches z = " .. open.minZ .. " inside the room (z1 = " .. room.z1 .. ")"
			)
			local door = input.doors[1]
			check(door.hx * 2 >= 8.9 and door.y1 - door.y0 >= 11.9, "door collider covers the opening")
		end,
	},
}

return cases
