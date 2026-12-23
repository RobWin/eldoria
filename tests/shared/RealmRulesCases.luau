--!strict
-- Tests for src/server/RealmRules.luau (pure; seeded or scripted rng, fake ground probes).
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local function seeded(seed: number): () -> number
	local state = seed
	return function(): number
		state = (state * 16807) % 2147483647
		return state / 2147483647
	end
end

local function ground(height: number?, open: boolean)
	return {
		terrainAt = function(_x: number, _z: number): number?
			return height
		end,
		firstSolidIsTerrain = function(_x: number, _z: number): boolean
			return open
		end,
	}
end

local ZONES = {
	{ x = 1000, z = -2000, radius = 80 },
	{ x = -500, z = 300, radius = 40 },
	{ x = 0, z = 0, radius = 4000 },
}

local cases: { Case } = {
	{
		name = "realmrules spawn: always inside the small part of one zone, height from the terrain",
		run = function(r)
			local rng = seeded(7)
			local used: { [number]: boolean } = {}
			for _ = 1, 300 do
				local point = r.pickSpawn(ZONES, rng, ground(123, true))
				local index, distance = r.nearest(ZONES, point.x, point.z)
				expect(distance <= r.spawnRadius(ZONES[index].radius) + 1e-6, "outside the zone part")
				expect(point.y == 123, "terrain height")
				used[index] = true
			end
			expect(used[1] and used[2] and used[3], "every zone is used")
		end,
	},
	{
		name = "realmrules spawn: radius is a bounded fraction; a bad radius means the centre",
		run = function(r)
			expect(r.spawnRadius(80) == 20 and r.spawnRadius(4000) == 30)
			for _, bad in ipairs({ -1, 0, 0 / 0, math.huge, "5", false } :: { any }) do
				expect(r.spawnRadius(bad) == 0)
			end
			local point = r.pickSpawn({ { x = 3, z = 4, radius = 0 } }, seeded(1), ground(9, true))
			expect(point.x == 3 and point.z == 4)
		end,
	},
	{
		name = "realmrules spawn: open terrain beats covered terrain; covered is the fallback",
		run = function(r)
			local calls = 0
			local probes = ground(5, true)
			probes.firstSolidIsTerrain = function(_x: number, _z: number): boolean
				calls += 1
				return calls == 4
			end
			expect(
				r.pickSpawn(ZONES, seeded(3), probes) ~= nil and calls == 4,
				"keeps looking for open ground"
			)
			expect(r.pickSpawn(ZONES, seeded(3), ground(5, false)).y == 5, "covered fallback")
		end,
	},
	{
		name = "realmrules spawn: no zone or no terrain gives nil after a bounded number of attempts",
		run = function(r)
			expect(r.pickSpawn({}, seeded(1), ground(5, true)) == nil)
			local calls = 0
			local probes = ground(nil, true)
			probes.terrainAt = function(_x: number, _z: number): number?
				calls += 1
				return if calls % 2 == 0 then 0 / 0 else nil
			end
			expect(r.pickSpawn(ZONES, seeded(1), probes) == nil and calls == r.SPAWN_ATTEMPTS)
		end,
	},
	{
		name = "realmrules extraction: only Free counts, distance is horizontal, nearest wins",
		run = function(r)
			expect(r.isFreeExtraction("Free"))
			for _, kind in ipairs({ "Key", "CoOp", "Hidden", "free" }) do
				expect(not r.isFreeExtraction(kind), kind)
			end
			expect(not r.isFreeExtraction(nil))
			local index, distance = r.nearest({ { x = 10, z = 0 }, { x = 3, z = 4 } }, 0, 0)
			expect(index == 2 and distance == 5)
			local none, far = r.nearest({}, 0, 0)
			expect(none == nil and far == math.huge)
		end,
	},
	{
		name = "realmrules chests: the sample is distinct, bounded, random and leaves the input alone",
		run = function(r)
			local list: { number } = {}
			for i = 1, 300 do
				list[i] = i
			end
			local picked = r.sample(list, r.CHEST_COUNT, seeded(11))
			local seen: { [number]: boolean } = {}
			local beyond = false
			for _, value in ipairs(picked) do
				expect(not seen[value] and value >= 1 and value <= 300, "distinct members")
				seen[value] = true
				beyond = beyond or value > r.CHEST_COUNT
			end
			expect(#picked == 40 and beyond, "not simply the first entries")
			for i = 1, 300 do
				expect(list[i] == i, "input unchanged")
			end
		end,
	},
	{
		name = "realmrules chests: short lists and extreme rng values stay in range",
		run = function(r)
			expect(#r.sample({}, 40, seeded(1)) == 0)
			for _, value in ipairs({ 0, 0.999999999, 1 }) do
				local all = r.sample({ "a", "b", "c" }, 40, function(): number
					return value
				end)
				table.sort(all)
				expect(table.concat(all) == "abc", "every entry once")
			end
		end,
	},
	{
		name = "realmrules chests: every container a camp guards comes first, once; the rest stay samplable",
		run = function(rules)
			local a, b, c, d = {}, {}, {}, {}
			local markers = { { instance = a }, { instance = b }, { instance = c }, { instance = d } }
			local camps: { any } = {
				{ containers = { { instance = c }, { instance = a } } },
				{ containers = { { instance = c } } },
				{ containers = { {} } },
			}
			local guarded, others = rules.splitGuarded(markers, camps)
			assert(#guarded == 2 and guarded[1] == markers[1] and guarded[2] == markers[3], "guarded")
			assert(#others == 2 and others[1] == markers[2] and others[2] == markers[4], "others")
			local none, all = rules.splitGuarded(markers, {})
			assert(#none == 0 and #all == 4, "no plan: the random sample of everything")
		end,
	},
}

return cases
