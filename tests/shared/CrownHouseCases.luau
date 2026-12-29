--!strict
-- Tests for the generated Crown house kit data (tools/studio/crown_house_data.luau) against the pure HouseLayout: the room of the hut and both barns spans
-- the whole interior and gets containers for every seed, the smithy with its open bay is no closed room. No Studio execution.
type Case = { name: string, run: (any) -> () }

local SEEDS = 12
local SEGMENTS: { [string]: number } = { hut = 2, smithy = 3, barn_small = 3, barn = 4 }
local CLOSED = { "hut", "barn_small", "barn" }
local MODULES = {
	"floor",
	"wall-stone",
	"wall-plaster",
	"wall-timber",
	"wall-timber-brace",
	"wall-window",
	"wall-door",
	"wall-open",
	"corner-post",
	"roof-bay",
	"gable-end",
}

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 0.01
end

-- Half sizes of a box of the data in the house frame, tilted roof slabs included.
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

local function boxesOf(list: { any }): { any }
	local out = {}
	for _, raw in ipairs(list) do
		table.insert(out, boxOf(raw))
	end
	return out
end

local function inputOf(house: any): any
	local spot = house.chestSpot
	return {
		spot = { x = spot[1], y = spot[2], z = spot[3] },
		footprint = { w = house.footprint[1], d = house.footprint[2] },
		boxes = boxesOf(house.boxes),
		doors = boxesOf(house.doors),
		windows = boxesOf(house.windows),
		leaves = boxesOf(house.leaves),
		reserved = house.reserved,
	}
end

local function overlap(a: any, b: any): boolean
	return math.abs(a.x - b.x) < a.hx + b.hx - 0.001 and math.abs(a.z - b.z) < a.hz + b.hz - 0.001
end

local cases: { Case } = {
	{
		name = "crown house: eleven modules with their own asset ids, four houses built from known modules on the grid",
		run = function(s)
			local kit = s.houseKit
			local count = 0
			for _ in pairs(kit.modules) do
				count += 1
			end
			check(count == #MODULES, "eleven modules, got " .. count)
			for _, name in ipairs(MODULES) do
				check(kit.modules[name], "missing module " .. name)
				check(kit.modules[name].asset == "env-crownhouse-" .. name, name .. ": asset id")
			end
			for id, segments in pairs(SEGMENTS) do
				local house = kit.houses[id]
				check(house, "missing house " .. id)
				local bays = 0
				for _, placement in ipairs(house.placements) do
					check(kit.modules[placement.module], id .. ": unknown module " .. placement.module)
					check(placement.yaw % 90 == 0, id .. ": yaw")
					check(
						near(placement.position[1] % 4, 0) and near(placement.position[3] % 4, 0),
						id .. ": " .. placement.module .. " is off the grid"
					)
					local roof = placement.module == "roof-bay" or placement.module == "gable-end"
					check(near(placement.position[2], if roof then kit.grid.storey else 0), id .. ": level")
					if placement.module == "roof-bay" then
						bays += 1
					end
				end
				check(bays == segments, id .. ": one roof bay per segment")
			end
			for id in pairs(kit.houses) do
				check(SEGMENTS[id], "house " .. id .. " is not covered by these tests")
			end
		end,
	},
	{
		name = "crown house: the doorway is at least 9 x 12, has one leaf that opens outwards, and no collider stands in it",
		run = function(s)
			local kit = s.houseKit
			check(kit.doorway.width >= 9 and kit.doorway.height >= 12, "doorway size")
			for id in pairs(SEGMENTS) do
				local house = kit.houses[id]
				check(#house.openables == 1 and #house.doors == 1, id .. ": one door record")
				local record = house.openables[1]
				check(#record.leaves == 1 and record.leaves[1].name == "Leaf1", id .. ": leaf")
				check(record.leaves[1].hingeSign == -1, id .. ": opens outwards")
				check(record.clearWidth >= 9 and record.clearHeight >= 12, id .. ": clear opening")
				local closed = boxOf(record.collider)
				local way = table.clone(closed)
				way.hz = 3
				for _, box in ipairs(boxesOf(house.boxes)) do
					check(
						box.name == "floor"
							or not overlap(box, way)
							or box.y0 >= closed.y1 - 0.01
							or box.y1 <= closed.y0 + 0.01,
						id .. ": " .. box.name .. " stands in the doorway"
					)
				end
				check(boxOf(house.leaves[1]).z > closed.z, id .. ": the open leaf is outside")
			end
		end,
	},
	{
		name = "crown house: one merged floor box, and the room of hut and both barns spans the whole interior",
		run = function(s)
			for id, segments in pairs(SEGMENTS) do
				local floors = 0
				for _, box in ipairs(s.houseKit.houses[id].boxes) do
					floors += if box.name == "floor" then 1 else 0
				end
				check(floors == 1, id .. ": one floor box, got " .. floors .. " for " .. segments)
			end
			for _, id in ipairs(CLOSED) do
				local room = s.layout.room(inputOf(s.houseKit.houses[id]))
				check(room, id .. ": no room")
				local half = SEGMENTS[id] * 4 - 0.5
				check(near(room.x0, -half) and near(room.x1, half), id .. ": room width")
				check(near(room.z0, -7.5) and near(room.z1, 7.5), id .. ": room depth")
				check(near(room.y, s.houseKit.grid.floor), id .. ": floor height")
			end
		end,
	},
	{
		name = "crown house: hut and both barns get containers inside the room and clear of the chest for every seed",
		run = function(s)
			for _, id in ipairs(CLOSED) do
				local input = inputOf(s.houseKit.houses[id])
				local room = s.layout.room(input)
				for seed = 1, SEEDS do
					local containers = 0
					for _, piece in ipairs(s.layout.plan(input, seed, 3)) do
						local label = string.format("%s seed %d: %s", id, seed, piece.kind)
						check(
							piece.x - piece.hx >= room.x0 - 0.001
								and piece.x + piece.hx <= room.x1 + 0.001
								and piece.z - piece.hz >= room.z0 - 0.001
								and piece.z + piece.hz <= room.z1 + 0.001,
							label .. " leaves the room"
						)
						if piece.container then
							containers += 1
							for _, chest in ipairs(input.reserved) do
								check(not overlap(piece, chest), label .. " stands in the chest")
							end
						end
					end
					check(containers == 3, string.format("%s seed %d: %d containers", id, seed, containers))
				end
			end
		end,
	},
	{
		name = "crown house: the smithy with its open bay is no closed room and gets nothing",
		run = function(s)
			local house = s.houseKit.houses.smithy
			check(house.closed == false, "smithy is marked open")
			local input = inputOf(house)
			check(s.layout.room(input) == nil, "the open smithy must not be a room")
			check(#s.layout.plan(input, 1, 3) == 0, "no pieces in the open smithy")
		end,
	},
}

return cases
