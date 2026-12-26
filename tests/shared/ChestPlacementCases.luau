--!strict
-- Tests for src/shared/Eldoria/ChestPlacement.luau (pure; probes are fakes).
type Case = { name: string, run: (any) -> () }

local function flat(height: number)
	return {
		terrainAt = function(_x: number, _z: number): number?
			return height
		end,
		firstSolidIsTerrain = function(_x: number, _z: number): boolean
			return true
		end,
		isClear = function(_centre: any): boolean
			return true
		end,
	}
end

-- A flat floor at `height` above terrain at `terrain`.
local function floor(height: number, terrain: number)
	return {
		terrainAt = function(_x: number, _z: number): number?
			return terrain
		end,
		floorBelow = function(_x: number, _y: number, _z: number, _depth: number): number?
			return height
		end,
		isClear = function(_centre: any): boolean
			return true
		end,
	}
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

local cases: { Case } = {
	{
		name = "chestplacement flat ground keeps the configured spot, bottom on the terrain",
		run = function(cp)
			local pos = cp.select(10, 20, flat(7))
			assert(
				pos and pos.x == 10 and pos.z == 20 and near(pos.y, 7),
				"configured spot at terrain height"
			)
		end,
	},
	{
		name = "chestplacement covered spot (canopy or roof) moves on",
		run = function(cp)
			local probes = flat(0)
			-- Anything within 3 studs of (0, 0) lies under a canopy.
			probes.firstSolidIsTerrain = function(x: number, z: number): boolean
				return math.max(math.abs(x), math.abs(z)) > 3
			end
			local pos = cp.select(0, 0, probes)
			assert(pos, "a free spot exists")
			assert(not (pos.x == 0 and pos.z == 0), "moved off the covered spot")
			-- Ring 4 corners still reach into the covered area (footprint half 2.25), ring 8 is clear.
			assert(math.max(math.abs(pos.x), math.abs(pos.z)) == 8, "first ring whose footprint is uncovered")
		end,
	},
	{
		name = "chestplacement blocked volume moves on and the centre passed is the body centre",
		run = function(cp)
			local probes = flat(5)
			local seen: { any } = {}
			probes.isClear = function(centre: any): boolean
				table.insert(seen, centre)
				return #seen > 1
			end
			local pos = cp.select(0, 0, probes)
			assert(pos and not (pos.x == 0 and pos.z == 0), "moved off the blocked spot")
			assert(near(seen[1].y, 5 + 1.25), "isClear gets the body centre (bottom + half height)")
		end,
	},
	{
		name = "chestplacement rejects a slope steeper than the allowed spread",
		run = function(cp)
			local probes = flat(0)
			-- 1 stud per stud along X: footprint spread 4.5 studs > 2 everywhere.
			probes.terrainAt = function(x: number, _z: number): number?
				return x
			end
			assert(cp.select(0, 0, probes) == nil, "slope everywhere gives nil")
			-- Gentle slope (0.2 per stud): spread 0.9 is accepted.
			probes.terrainAt = function(x: number, _z: number): number?
				return x * 0.2
			end
			assert(cp.select(0, 0, probes) ~= nil, "gentle slope accepted")
		end,
	},
	{
		name = "chestplacement uses the lowest footprint terrain height as the chest bottom",
		run = function(cp)
			local probes = flat(0)
			probes.terrainAt = function(x: number, z: number): number?
				if x > 1 and z > 1 then
					return 1.5 -- one raised corner
				end
				return 0.25
			end
			local pos = cp.select(0, 0, probes)
			assert(pos and near(pos.y, 0.25), "bottom at the lowest sample")
		end,
	},
	{
		name = "chestplacement a missing terrain sample (hole or water) rejects the spot",
		run = function(cp)
			local probes = flat(0)
			probes.terrainAt = function(x: number, z: number): number?
				if x > 1 and z < -1 then
					return nil
				end
				return 0
			end
			local pos = cp.select(0, 0, probes)
			assert(pos and not (pos.x == 0 and pos.z == 0), "one nil corner rejects the spot")
		end,
	},
	{
		name = "chestplacement nothing free gives nil",
		run = function(cp)
			local probes = flat(0)
			probes.isClear = function(_centre: any): boolean
				return false
			end
			assert(cp.select(0, 0, probes) == nil, "no free spot")
			local water = flat(0)
			water.terrainAt = function(_x: number, _z: number): number?
				return nil
			end
			assert(cp.select(0, 0, water) == nil, "all water")
		end,
	},
	{
		name = "chestplacement candidate order is deterministic and bounded",
		run = function(cp)
			local a = cp.candidateOffsets()
			local b = cp.candidateOffsets()
			assert(#a == 441, "1 + 8 * (1 + ... + 10) candidates, got " .. #a)
			assert(#a == #b, "stable length")
			assert(a[1][1] == 0 and a[1][2] == 0, "configured spot first")
			local lastRing = 0
			for i, offset in ipairs(a) do
				assert(offset[1] == b[i][1] and offset[2] == b[i][2], "stable order")
				local ring = math.max(math.abs(offset[1]), math.abs(offset[2]))
				assert(ring <= 40 and ring % 4 == 0, "within 40 studs, 4 stud steps")
				assert(ring >= lastRing, "rings never go back inward")
				lastRing = ring
			end
			local calls = 0
			local probes = flat(0)
			probes.terrainAt = function(_x: number, _z: number): number?
				calls += 1
				return nil
			end
			assert(cp.select(0, 0, probes) == nil, "nothing found")
			assert(calls == 441, "one terrain probe per candidate at most, got " .. calls)
		end,
	},
	{
		name = "chestplacement floor: an indoor marker keeps the floor it stands on, not the terrain",
		run = function(cp)
			local pos = cp.selectOnFloor({ x = 10, y = 21, z = 5 }, floor(20, 7))
			assert(pos and pos.x == 10 and pos.z == 5 and near(pos.y, 20), "floor below the marker")
		end,
	},
	{
		name = "chestplacement floor: furniture and blocked spots move the chest a few studs only",
		run = function(cp)
			local probes = floor(20, 7)
			probes.isClear = function(centre: any): boolean
				return math.abs(centre.x) >= 4
			end
			local pos = cp.selectOnFloor({ x = 0, y = 21, z = 0 }, probes)
			assert(pos and math.abs(pos.x) == 4 and math.abs(pos.z) <= 4, "nearest free ring")
			probes.isClear = function(_centre: any): boolean
				return false
			end
			assert(cp.selectOnFloor({ x = 0, y = 21, z = 0 }, probes) == nil, "nothing free")
		end,
	},
	{
		name = "chestplacement floor: a buried, floating or sloped marker is refused",
		run = function(cp)
			assert(cp.selectOnFloor({ x = 0, y = 10, z = 0 }, floor(9, 42)) == nil, "32 studs under ground")
			local probes = floor(0, 0)
			probes.floorBelow = function(_x: number, _y: number, _z: number, _d: number): number?
				return nil
			end
			assert(cp.selectOnFloor({ x = 0, y = 99, z = 0 }, probes) == nil, "no floor within reach")
			probes.floorBelow = function(x: number, _y: number, _z: number, _d: number): number?
				return x
			end
			assert(cp.selectOnFloor({ x = 0, y = 1, z = 0 }, probes) == nil, "slope")
		end,
	},
	{
		name = "chestplacement floor: Authored skips only the under-terrain rejection",
		run = function(cp)
			local at = { x = 0, y = 10, z = 0 }
			assert(cp.selectOnFloor(at, floor(9, 42)) == nil, "not authored: refused as before")
			assert(cp.selectOnFloor(at, floor(9, 42), false) == nil, "false is not authored")
			local pos = cp.selectOnFloor(at, floor(9, 42), true)
			assert(pos and near(pos.y, 9), "a hall inside the mountain keeps its floor")
			local open = floor(9, 42)
			open.terrainAt = function(_x: number, _z: number): number?
				return nil
			end
			for _, authored in ipairs({ true, false }) do
				local found = cp.selectOnFloor(at, open, authored)
				assert(found and near(found.y, 9), "no terrain surface at all")
			end
			local blocked = floor(9, 42)
			blocked.isClear = function(_centre: any): boolean
				return false
			end
			assert(cp.selectOnFloor(at, blocked, true) == nil, "blocked")
			local sloped = floor(9, 42)
			sloped.floorBelow = function(x: number, _y: number, _z: number, _d: number): number?
				return x
			end
			assert(cp.selectOnFloor(at, sloped, true) == nil, "slope")
			sloped.floorBelow = function(_x: number, _y: number, _z: number, _d: number): number?
				return nil
			end
			assert(cp.selectOnFloor(at, sloped, true) == nil, "no floor within reach")
		end,
	},
}

return cases
