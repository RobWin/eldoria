--!strict
-- Tests for the generated Crown castle wall data (tools/studio/crown_wall_data.luau): the tower base and the keep hall as Houses for the pure container layout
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

-- Bounding box in the house frame, turned parts included, as HouseContainers.boxOf reads them.
local function boxOf(raw: any): any
	local p, s = raw.position, raw.size
	local x, y = raw.xAxis or { 1, 0, 0 }, raw.yAxis or { 0, 1, 0 }
	local z = { x[2] * y[3] - x[3] * y[2], x[3] * y[1] - x[1] * y[3], x[1] * y[2] - x[2] * y[1] }
	local function half(axis: number): number
		return (math.abs(x[axis]) * s[1] + math.abs(y[axis]) * s[2] + math.abs(z[axis]) * s[3]) / 2
	end
	return {
		name = raw.name or "",
		x = p[1],
		z = p[3],
		hx = half(1),
		hz = half(3),
		y0 = p[2] - half(2),
		y1 = p[2] + half(2),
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

-- Adds the boxes of keep-plinth and keep-stair to the input of the hall, at the offsets of the castle example.
local function addRaisedFront(s: any, input: any)
	local hall: any, parts = nil, {}
	for _, placement in ipairs(s.wallKit.compositions.castle.placements) do
		if placement.module == "keep-base" then
			hall = placement
		elseif placement.module == "keep-plinth" or placement.module == "keep-stair" then
			table.insert(parts, placement)
		end
	end
	check(hall and #parts == 2, "the castle has a raised keep")
	check(near(hall.lift, hall.position[2]) and hall.lift > 0, "the hall stands on the podium")
	for _, placement in ipairs(parts) do
		check(placement.yaw == 0 and hall.yaw == 0, "the example keep is not turned")
		for _, raw in ipairs(s.wallKit.modules[placement.module].boxes) do
			local box = boxOf(raw)
			box.x += placement.position[1] - hall.position[1]
			box.z += placement.position[3] - hall.position[3]
			box.y0 += placement.position[2] - hall.position[2]
			box.y1 += placement.position[2] - hall.position[2]
			table.insert(input.boxes, box)
		end
	end
end

local cases: { Case } = {
	{
		name = "crown wall: only the square tower base and the keep hall are Houses; no other module has a box named wall or floor",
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
				if name == "tower-base" or name == "keep-base" then
					check(
						module.house == true and floors == 1 and walls == 5,
						name .. ": one floor, five wall boxes"
					)
				else
					check(
						not module.house and floors == 0 and walls == 0,
						name .. " must not look like a House"
					)
				end
			end
			check(count == 19, "nineteen modules, got " .. count)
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
		name = "crown wall: the keep hall is a House with a real double door, and HouseLayout places containers clear of the stair and the portal, on the ground and raised",
		run = function(s)
			for _, raised in ipairs({ false, true }) do
				local base = s.wallKit.modules["keep-base"]
				check(#base.openables == 1, "one openable record")
				local portal = base.openables[1]
				check(
					string.sub(portal.id, 1, 4) == "door",
					"HouseContainers reads only openables named door* as doors"
				)
				check(#portal.leaves == 2, "two leaves")
				local input = inputOf(base)
				if raised then -- the podium and the outer stair of the castle example, seen from the hall
					addRaisedFront(s, input)
				end
				for index, leaf in ipairs(portal.leaves) do
					check(leaf.name == "Leaf" .. index and leaf.mesh == leaf.name, "leaf " .. index)
					check(leaf.asset == "env-crownwall-keep-base", "the leaf is a mesh of the hall")
					-- Open position as HouseContainers.openLeaf turns it: about +Y by openAngle * hingeSign.
					local turn = math.rad(portal.openAngle * leaf.hingeSign)
					local tipZ = leaf.position[3] - math.sin(turn) * leaf.runsX * leaf.leafLength
					check(tipZ > leaf.position[3] + 4, "leaf " .. index .. " opens outward")
					table.insert(input.leaves, {
						name = "leaf",
						x = leaf.position[1],
						z = (leaf.position[3] + tipZ) / 2,
						hx = leaf.leafThickness / 2,
						hz = (tipZ - leaf.position[3]) / 2,
						y0 = leaf.position[2],
						y1 = leaf.position[2] + portal.collider.size[2],
					})
				end
				local room = s.layout.room(input)
				check(room, "the keep hall has no readable room")
				check(near(room.x1 - room.x0, 28) and near(room.z1 - room.z0, 28), "interior is 28 x 28")
				-- Roblox frame: front = +Z, stair along the +X wall with its foot at the front.
				local stair = { x = 12, z = 1.25, hx = 2, hz = 8.25 }
				local foot = { x = 10.5, z = 11.75, hx = 3.5, hz = 2.25 }
				local entry = { x = 0, z = 12, hx = 5, hz = 2 }
				local marks = {}
				for _, box in ipairs(input.boxes) do
					if string.match(box.name, "^nocontainer_window") or box.name == "nocontainer_banner" then
						table.insert(marks, box)
					end
				end
				check(#marks == 7, "six windows and the banner are kept free")
				for seed = 1, SEEDS do
					local containers = 0
					for _, piece in ipairs(s.layout.plan(input, seed, 3)) do
						containers += if piece.container then 1 else 0
						check(
							piece.x - piece.hx >= room.x0 and piece.x + piece.hx <= room.x1,
							piece.kind .. " x"
						)
						check(
							piece.z - piece.hz >= room.z0 and piece.z + piece.hz <= room.z1,
							piece.kind .. " z"
						)
						for _, zone in ipairs({ stair, foot, entry }) do
							check(not overlaps(piece, zone), piece.kind .. " blocks the stair or the portal")
						end
						for _, mark in ipairs(marks) do
							local clear = piece.y1 <= mark.y0 + 0.05 or piece.y >= mark.y1 - 0.05
							check(
								clear or not overlaps(piece, mark),
								piece.kind .. " covers a window or the banner"
							)
						end
					end
					check(containers == 3, "seed " .. seed .. ": three containers, got " .. containers)
				end
				input.doors = {}
				check(#s.layout.plan(input, 1, 3) == 0, "without a door the hall gets no containers")
			end
		end,
	},
	{
		name = "crown wall: the keep stair is one flight per storey at the same place, below 45 degrees, without a ladder",
		run = function(s)
			local modules = s.wallKit.modules
			local at: any = nil
			for _, name in ipairs({ "keep-base", "keep-mid" }) do
				local flights = 0
				for _, box in ipairs(modules[name].boxes) do
					if box.name == "flight" then
						flights += 1
						check(box.yAxis[2] >= math.cos(math.rad(45)), name .. ": flight is too steep")
						at = at or box.position
						for axis = 1, 3 do
							check(near(at[axis], box.position[axis]), name .. ": flight moved")
						end
					end
				end
				check(flights == 1, name .. ": one flight")
			end
			for _, name in ipairs({ "keep-base", "keep-mid", "keep-crown", "keep-turret" }) do
				check(modules[name].ladders == nil, name .. " has no ladder")
			end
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
		name = "crown wall: every opening of a round tower can be closed, only the base has doors, and its stair stays below 45 degrees",
		run = function(s)
			local modules = s.wallKit.modules
			for _, name in ipairs({ "round-base", "round-mid" }) do
				local module = modules[name]
				check(#module.sides == 3, name .. " has three possible openings")
				for index, side in ipairs(module.sides) do
					check(side.angle == (index - 1) * 90, name .. " side angle")
					check(#side.plugParts == 2 and #side.plugBoxes == 1, name .. " plug")
					check((side.doorParts ~= nil) == (name == "round-base"), name .. " door parts")
					check((side.doorBoxes ~= nil) == (name == "round-base"), name .. " door boxes")
				end
				local flights = 0
				for _, box in ipairs(module.boxes) do
					if string.sub(box.name, 1, 6) == "flight" then
						flights += 1
						check(
							box.yAxis[2] >= math.cos(math.rad(45)),
							name .. ": " .. box.name .. " is too steep"
						)
					end
				end
				check(flights == 12, name .. ": flight boxes")
				check(module.ladders == nil, name .. " has no ladder")
			end
		end,
	},
	{
		name = "crown wall: the side flags of a round tower agree through the stack and match its neighbours",
		run = function(s)
			local step = { [0] = { 1, 0 }, [90] = { 0, -1 }, [180] = { -1, 0 }, [270] = { 0, 1 } }
			local placements = s.wallKit.compositions.round_ring.placements
			local walls: { [string]: boolean } = {}
			for _, placement in ipairs(placements) do
				if not string.match(placement.module, "^round%-") then
					local x, z = placement.position[1], placement.position[3]
					for dx = -8, 8, 16 do
						for dz = -8, 8, 16 do
							walls[math.floor((x + dx * 0.9) / 16) .. "," .. math.floor((z + dz * 0.9) / 16)] =
								true
						end
					end
				end
			end
			local flags: { [string]: string } = {}
			local checked = 0
			for _, placement in ipairs(placements) do
				if placement.sides then
					local key = placement.cell[1] .. "," .. placement.cell[2]
					local text = ""
					for _, side in ipairs(placement.sides) do
						text ..= side.use .. ";"
						local d = step[(side.angle + placement.yaw) % 360]
						local x, z = placement.position[1] + d[1] * 12, placement.position[3] + d[2] * 12
						local neighbour = walls[math.floor(x / 16) .. "," .. math.floor(z / 16)] == true
						check(neighbour == (side.use == "wall"), key .. ": side " .. side.angle)
						checked += 1
					end
					check(flags[key] == nil or flags[key] == text, key .. ": flags differ")
					flags[key] = text
				end
			end
			check(checked == 39, "39 sides checked, got " .. checked)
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
					-- lift: podium height under every storey and turret of a raised keep; plinth and stair stand on the ground.
					local raised = label == "castle"
						and string.match(placement.module, "^keep%-") ~= nil
						and placement.module ~= "keep-plinth"
						and placement.module ~= "keep-stair"
					local lift = placement.lift or 0
					local podium = modules["keep-plinth"].boxes[1].size[2]
					check(near(lift, if raised then podium else 0), label .. ": lift of " .. placement.module)
					check(
						near(placement.position[2], placement.level * grid.storey + lift),
						label .. ": height"
					)
					-- The pivot is the middle of the footprint: on a half cell along an odd axis, on a cell line along the axis of a pair.
					local deep = placement.module == "stair"
					local wide = placement.module == "gate" or placement.module == "keep-stair"
					if
						string.match(placement.module, "^keep%-")
						and placement.module ~= "keep-turret"
						and placement.module ~= "keep-stair"
					then
						deep, wide = true, true
					end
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
					if
						string.match(placement.module, "^tower%-")
						or string.match(placement.module, "^round%-")
					then
						local key = placement.cell[1] .. "," .. placement.cell[2]
						stacks[key] = stacks[key] or {}
						table.insert(stacks[key], placement)
					end
				end
				local towers = 0
				for _, stack in pairs(stacks) do
					towers += 1
					local kind = string.match(stack[1].module, "^(%a+)%-base$") or ""
					check(
						kind == (if label == "round_ring" or label == "castle" then "round" else "tower"),
						label .. ": tower kind"
					)
					local last = #stack
					local roofed = stack[last].module == kind .. "-roof"
					check(roofed or kind == "round", label .. ": only a round tower may end with its crown")
					local crown = if roofed then last - 1 else last
					check(crown >= 3 and stack[crown].module == kind .. "-crown", label .. ": crown")
					for index = 2, crown - 1 do
						check(stack[index].module == kind .. "-mid", label .. ": mid")
						check(
							stack[index].first == (index == 2),
							label .. ": only the lowest mid is the first one"
						)
					end
				end
				local wanted = { gate_line = 2, ring = 1, round_ring = 6, castle = 6 }
				check(towers == wanted[label], label .. ": towers")
				check(#composition.endcaps == (if label == "gate_line" then 2 else 0), label .. ": endcaps")
			end
		end,
	},
}

return cases
