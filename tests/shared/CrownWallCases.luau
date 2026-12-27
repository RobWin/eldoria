--!strict
-- Tests for the generated Crown castle wall data (tools/studio/crown_wall_data.luau): the tower base as a House for the pure container layout
-- (src/shared/Eldoria/HouseLayout.luau), box names, climb volumes and the placement lists. No Studio execution.
type Case = { name: string, run: (any) -> () }

local SEEDS = 24

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 0.001
end

local function boxOf(raw: any): any
	local p, s = raw.position, raw.size
	return {
		name = raw.name or "",
		x = p[1],
		z = p[3],
		hx = s[1] / 2,
		hz = s[3] / 2,
		y0 = p[2] - s[2] / 2,
		y1 = p[2] + s[2] / 2,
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

local function overlaps(a: any, b: any): boolean
	return math.abs(a.x - b.x) < a.hx + b.hx and math.abs(a.z - b.z) < a.hz + b.hz
end

local cases: { Case } = {
	{
		name = "crown wall: only the tower base is a House; no other module has a box named wall or floor",
		run = function(s)
			local count = 0
			for name, module in pairs(s.wallKit.modules) do
				count += 1
				local floors, walls = 0, 0
				for _, list in ipairs({ module.boxes, module.plugBoxes or {} }) do
					for _, box in ipairs(list) do
						if string.sub(box.name, 1, 5) == "floor" then
							floors += 1
						elseif string.sub(box.name, 1, 4) == "wall" then
							walls += 1
						end
					end
				end
				if name == "tower-base" then
					check(
						module.house == true and floors == 1 and walls == 5,
						"tower-base: one floor, five wall boxes"
					)
				else
					check(
						not module.house and floors == 0 and walls == 0,
						name .. " must not look like a House"
					)
				end
			end
			check(count == 8, "eight modules, got " .. count)
		end,
	},
	{
		name = "crown wall: the tower base room is readable, containers stay clear of the climb column and the door opens outward",
		run = function(s)
			local base = s.wallKit.modules["tower-base"]
			local input = inputOf(base)
			local room = s.layout.room(input)
			check(room, "the tower base has no readable room")
			check(near(room.x1 - room.x0, 13) and near(room.z1 - room.z0, 13), "interior is 13 x 13")
			local column = { x = 0, z = -4, hx = 1.5, hz = 1.5 }
			local placed = 0
			for seed = 1, SEEDS do
				for _, piece in ipairs(s.layout.plan(input, seed, 3)) do
					if piece.container then
						placed += 1
					end
					check(piece.x - piece.hx >= room.x0 and piece.x + piece.hx <= room.x1, piece.kind .. " x")
					check(piece.z - piece.hz >= room.z0 and piece.z + piece.hz <= room.z1, piece.kind .. " z")
					check(not overlaps(piece, column), piece.kind .. " stands in the climb column")
				end
			end
			check(placed >= 1, "no container placed over " .. SEEDS .. " seeds")
			check(base.openables[1].leaves[1].hingeSign == -1, "the leaf opens outward")
			check(base.openables[1].leaves[1].asset == "env-crown-watchtower-door", "door asset is reused")
		end,
	},
	{
		name = "crown wall: climb volumes share one position and end 0.5 above the served deck",
		run = function(s)
			local modules = s.wallKit.modules
			for _, name in ipairs({ "tower-base", "tower-mid" }) do
				check(#modules[name].ladders == 1, name .. " has one ladder")
				local truss = modules[name].ladders[1]
				check(near(truss.position[1], 0) and near(truss.position[3], -6.5), name .. " truss position")
				check(
					near(truss.position[2] + truss.size[2] / 2, s.wallKit.grid.storey + 0.5),
					name .. " truss top"
				)
			end
			check(modules["tower-crown"].ladders == nil, "the lookout serves no further deck")
		end,
	},
	{
		name = "crown wall: every placement of the examples is on the grid, with a known module and complete towers",
		run = function(s)
			local grid, modules = s.wallKit.grid, s.wallKit.modules
			for label, composition in pairs(s.wallKit.compositions) do
				local stacks: { [string]: { any } } = {}
				for _, placement in ipairs(composition.placements) do
					local module = modules[placement.module]
					check(module, label .. ": unknown module " .. placement.module)
					check(placement.yaw % 90 == 0, label .. ": yaw")
					check(near(placement.position[2], placement.level * grid.storey), label .. ": height")
					-- The pivot is the middle of the footprint: on a half cell along an odd axis, on a cell line along the axis of a pair.
					local deep = placement.module == "stair"
					local wide = placement.module == "gate"
					if placement.yaw % 180 ~= 0 then
						deep, wide = wide, deep
					end
					check(
						near(placement.position[1] % grid.cell, if wide then 0 else grid.cell / 2),
						label .. ": x"
					)
					check(
						near(placement.position[3] % grid.cell, if deep then 0 else grid.cell / 2),
						label .. ": z"
					)
					if string.sub(placement.module, 1, 6) == "tower-" then
						local key = placement.cell[1] .. "," .. placement.cell[2]
						stacks[key] = stacks[key] or {}
						table.insert(stacks[key], placement)
					end
				end
				local towers = 0
				for _, stack in pairs(stacks) do
					towers += 1
					check(
						#stack == 4
							and stack[1].module == "tower-base"
							and stack[2].first == true
							and stack[3].module == "tower-crown"
							and stack[4].module == "tower-roof",
						label .. ": tower grammar"
					)
				end
				check(towers == (if label == "gate_line" then 2 else 1), label .. ": towers")
				check(#composition.endcaps == (if label == "gate_line" then 2 else 0), label .. ": endcaps")
			end
		end,
	},
}

return cases
