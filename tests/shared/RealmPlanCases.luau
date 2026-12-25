--!strict
-- Tests for src/server/RealmPlan.luau (pure): the acceptance rules of a realm's fixed layout.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local function dist(a: any, b: any): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

-- 100 marker clusters ("villages") on a 16000 x 16000 map, three containers each.
local function villages(): { any }
	local out = {}
	for i = 0, 9 do
		for j = 0, 9 do
			local x, z = -7000 + i * 1500 + (j % 3) * 90, -7000 + j * 1500 + (i % 4) * 70
			for k = 0, 2 do
				table.insert(out, { x = x + k * 200, y = 10, z = z + (k % 2) * 190 })
			end
		end
	end
	return out
end

local function probes(options: any?): any
	local o = options or {}
	return {
		terrainAt = function(x: number, z: number): number?
			if o.water and o.water(x, z) then
				return nil
			end
			return if o.height then o.height(x, z) else 10
		end,
		firstSolidIsTerrain = function(x: number, z: number): boolean
			return not (o.covered and o.covered(x, z))
		end,
	}
end

local function input(options: any?): any
	local base = { containers = villages(), starts = {}, camps = {}, extraction = {} }
	for key, value in pairs(options or {}) do
		base[key] = value
	end
	return base
end

local function hasProblem(plan: any, text: string): boolean
	for _, problem in ipairs(plan.problems) do
		if string.find(problem, text, 1, true) then
			return true
		end
	end
	return false
end

local cases: { Case } = {
	{
		name = "realmplan guard camps: added to the computed camps, all linked containers, none for others",
		run = function(p)
			local before = p.build(input(), probes())
			-- A site far away from every village.
			local containers: { any } = villages()
			for index = 1, 4 do
				table.insert(containers, {
					x = 12000 + index * 70,
					y = 10,
					z = 12000,
					guard = "Wreck",
					instance = "wreck" .. index,
				})
			end
			table.insert(containers, { x = 12010, y = 10, z = 12010, instance = "well" })
			local plan = p.build(
				input({
					containers = containers,
					camps = { { x = 12000, y = 10, z = 12000, guard = "Wreck", guardKind = "shipwreck" } },
				}),
				probes()
			)
			expect(#plan.camps == #before.camps + 1, "additive")
			for index, camp in ipairs(before.camps) do
				local same = plan.camps[index]
				expect(same.x == camp.x and same.z == camp.z and same.boss == camp.boss, "others unchanged")
				expect(same.guard == nil, "others guard no site")
			end
			local guard = plan.camps[#plan.camps]
			expect(guard.guard == "Wreck" and guard.guardKind == "shipwreck" and not guard.boss)
			expect(#guard.containers == 4, "no radius and no cap: " .. #guard.containers)
			expect(#guard.spawns == p.MAX_SPAWNS)
			for index = 1, 4 do
				expect(plan.guards["wreck" .. index] == "Wreck", "linked")
			end
			expect(plan.guards.well == nil, "a well beside the wreck stays open")
			expect(not hasProblem(plan, "guard"), table.concat(plan.problems, "; "))
		end,
	},
	{
		name = "realmplan guard camps: no computed camp or start near them, no other camp claims their loot",
		run = function(p)
			local base = p.build(input(), probes())
			local near = base.camps[1]
			local guard = { x = near.x + 100, y = 10, z = near.z, guard = "Mound" }
			local plan = p.build(input({ camps = { guard } }), probes())
			for _, camp in ipairs(plan.camps) do
				expect(camp.guard ~= nil or dist(camp, guard) >= p.SITE_SPACING, "computed camp too near")
			end
			expect(#plan.starts > 0, "starts")
			for _, start in ipairs(plan.starts) do
				expect(dist(start, guard) >= p.SAFE_RADIUS, "start next to the guards")
			end
			local containers: { any } = {
				{ x = 0, y = 10, z = 0, guard = "Mound", instance = "a" },
				{ x = 30, y = 10, z = 0, instance = "b" },
			}
			local authoredCamps: { any } =
				{ { x = 10, y = 10, z = 0 }, { x = 0, y = 10, z = 0, guard = "Mound" } }
			local authored = p.build(
				input({
					containers = containers,
					camps = authoredCamps,
				}),
				probes()
			)
			expect(#authored.camps == 2 and authored.camps[1].guard == nil, "plain camps first")
			expect(#authored.camps[1].containers == 1 and authored.camps[1].containers[1].instance == "b")
			expect(#authored.camps[2].containers == 1 and authored.camps[2].containers[1].instance == "a")
			expect(hasProblem(authored, "camp (10, 0): only 10 studs from guard camp Mound"), "reported only")
		end,
	},
	{
		name = "realmplan guard camps: kept near fallback starts; explicit links without a camp are locked",
		run = function(p)
			local plan = p.build(
				input({
					containers = {
						{ x = 0, y = 10, z = 0, guard = "Mound", instance = "a" },
						{ x = 1000, y = 10, z = 0, guard = "Typo", instance = "b" },
						{ x = 1010, y = 10, z = 0, guard = "Typo", instance = "c" },
					},
					camps = { { x = 0, y = 10, z = 0, guard = "Mound" } },
					fallbackStarts = { { x = 100, y = 0, z = 0 } },
				}),
				probes()
			)
			expect(#plan.starts == 1 and #plan.camps == 1, "the guard camp stays, no camp for the typo")
			expect(plan.guards.b == "Typo" and plan.guards.c == "Typo", "stays locked")
			local lines = 0
			for _, problem in ipairs(plan.problems) do
				lines += if string.find(problem, "Typo has no camp", 1, true) then 1 else 0
			end
			expect(lines == 1, "one line per site: " .. lines)
		end,
	},
	{
		name = "realmplan guard camps: wider rings, and what is wrong is reported by name",
		run = function(p)
			local camps: { any } = {
				{ x = 0, y = 10, z = 0, guard = "Wreck" },
				{ x = 3000, y = 10, z = 0, guard = "Twin" },
				{ x = 6000, y = 10, z = 0, guard = "Twin" },
				{ x = 0, y = 10, z = 3000 },
			}
			local function build(radius: number): any
				return p.build(
					input({
						containers = { { x = 0, y = 10, z = 0, guard = "Wreck", instance = "a" } },
						camps = camps,
					}),
					probes({
						covered = function(x: number, z: number): boolean
							return dist({ x = x, z = z }, { x = 0, z = 0 }) < radius
								or dist({ x = x, z = z }, { x = 0, z = 3000 }) < 40
						end,
					})
				)
			end
			local function wreck(plan: any): any
				for _, camp in ipairs(plan.camps) do
					if camp.guard == "Wreck" then
						return camp
					end
				end
				return nil
			end
			local wide = build(60)
			expect(#wreck(wide).spawns == p.MAX_SPAWNS, "around the wreck")
			for _, spot in ipairs(wreck(wide).spawns) do
				local d = dist(spot, wreck(wide))
				expect(d >= 60 and d <= 81, "on the outer rings: " .. d)
			end
			expect(#wide.camps[1].spawns == 0 and hasProblem(wide, "camp (0, 3000): no enemy place"), "plain")
			expect(hasProblem(wide, "guard site Twin: several camps"), "duplicate")
			expect(hasProblem(wide, "guard camp Twin: no linked loot container"), "no loot")
			local none = build(200)
			expect(#wreck(none).spawns == 0 and hasProblem(none, "guard camp Wreck: no enemy place"))
		end,
	},
	{
		name = "realmplan camps: a guarded area within the limits and a round over ground one can stand on",
		run = function(p)
			local function camp(radius: any, options: any?): any
				local camps = { { x = 0, y = 10, z = 0, radius = radius } }
				return p.build(input({ containers = {}, camps = camps }), probes(options)).camps[1]
			end
			expect(camp(nil).radius == p.GUARD_RADIUS, "default")
			expect(camp(0 / 0).radius == p.GUARD_RADIUS, "not a number")
			expect(camp(5).radius == p.GUARD_RADIUS_MIN and camp(1e9).radius == p.GUARD_RADIUS_MAX, "limits")
			local open = camp(60)
			expect(#open.round == 8 and open.loop, "a closed round")
			for _, point in ipairs(open.round) do
				expect(dist(point, open) <= open.radius, "inside its own area")
			end
			local shore = camp(60, {
				water = function(x: number, _z: number): boolean
					return x > 10
				end,
			})
			expect(#shore.round >= 4 and #shore.round < 8, "not through the water: " .. #shore.round)
			for _, point in ipairs(shore.round) do
				expect(point.x <= 10, "dry")
			end
			local islet = camp(60, {
				water = function(x: number, z: number): boolean
					return dist({ x = x, z = z }, { x = 0, z = 0 }) > 30
				end,
			})
			expect(#islet.round == 0 and #islet.spawns > 0, "no room for a round, still guarded")
		end,
	},
	{
		name = "realmplan patrols: added to the computed camps, start at the first point, away from the starts",
		run = function(p)
			local before = p.build(input(), probes())
			local target = before.starts[1]
			local points = {
				{ x = target.x, y = 10, z = target.z },
				{ x = target.x + 120, y = 10, z = target.z },
			}
			local patrol = { name = "Road", points = points, loop = false, boss = false }
			local plan = p.build(input({ patrols = { patrol } }), probes())
			local found: any = nil
			for _, camp in ipairs(plan.camps) do
				if camp.route == "Road" then
					expect(found == nil, "once")
					found = camp
				end
			end
			expect(found and #plan.camps > 1, "beside the computed camps")
			expect(
				found.guardKind == "bandit" and #found.round == 2 and not found.loop,
				"bandits, both points"
			)
			expect(#found.spawns >= 3, "room for the column")
			for _, spot in ipairs(found.spawns) do
				expect(dist(spot, points[1]) <= 19, "at the first point")
			end
			expect(#plan.starts == 20, "still twenty starts")
			for _, start in ipairs(plan.starts) do
				for _, point in ipairs(points) do
					expect(dist(start, point) >= p.SAFE_RADIUS, "nobody starts on the way of a patrol")
				end
			end
		end,
	},
	{
		name = "realmplan patrols: a way too long for the enemies to stay alive is reported by name",
		run = function(p)
			local function build(length: number): any
				local points = { { x = 0, y = 10, z = 0 }, { x = length, y = 10, z = 0 } }
				local patrol = { name = "Long", points = points, loop = false, boss = false }
				return p.build(input({ patrols = { patrol } }), probes())
			end
			expect(not hasProblem(build(2 * p.PATROL_REACH), "patrol Long"), "at the limit")
			expect(hasProblem(build(2 * p.PATROL_REACH + 10), "patrol Long"), "beyond")
		end,
	},
	{
		name = "realmplan starts: twenty fixed points, apart from each other and away from every camp",
		run = function(p)
			local plan = p.build(input(), probes())
			expect(#plan.starts == 20, "starts " .. #plan.starts)
			for i, start in ipairs(plan.starts) do
				expect(start.y == 10, "ground height")
				for j = i + 1, #plan.starts do
					expect(dist(start, plan.starts[j]) >= p.START_SPACING, "starts too close")
				end
				for _, camp in ipairs(plan.camps) do
					expect(dist(start, camp) >= p.SAFE_RADIUS, "start next to a camp")
					for _, spawn in ipairs(camp.spawns) do
						expect(dist(start, spawn) >= 150, "start next to an enemy")
					end
				end
			end
		end,
	},
	{
		name = "realmplan camps: every start has guarded loot and a boss in reach",
		run = function(p)
			local plan = p.build(input(), probes())
			for _, start in ipairs(plan.starts) do
				local camps, bosses = 0, 0
				for _, camp in ipairs(plan.camps) do
					if dist(start, camp) <= p.LOOT_RADIUS then
						camps += 1
						bosses += if camp.boss then 1 else 0
					end
				end
				expect(
					camps >= p.MIN_CAMPS_PER_START and bosses >= 1,
					camps .. " camps, " .. bosses .. " bosses"
				)
			end
			for _, camp in ipairs(plan.camps) do
				expect(#camp.spawns >= 1 and #camp.spawns <= p.MAX_SPAWNS, "enemy places")
				expect(#camp.containers >= 1, "a camp guards at least one container")
			end
		end,
	},
	{
		name = "realmplan extraction: every start has two points at a fair distance, none next to a camp",
		run = function(p)
			local plan = p.build(input(), probes())
			for _, start in ipairs(plan.starts) do
				local near = 0
				for _, point in ipairs(plan.extraction) do
					local d = dist(start, point)
					expect(d >= p.EXTRACT_MIN / 2, "extraction on top of a start")
					if d >= p.EXTRACT_MIN and d <= p.EXTRACT_MAX then
						near += 1
					end
				end
				expect(near >= 2, "extraction points in reach: " .. near)
			end
			for _, point in ipairs(plan.extraction) do
				for _, camp in ipairs(plan.camps) do
					expect(dist(point, camp) >= p.EXTRACT_CLEARANCE, "extraction inside a camp")
				end
			end
			expect(#plan.problems == 0, table.concat(plan.problems, "; "))
		end,
	},
	{
		name = "realmplan extraction: computed points stay on the map, authored ones are kept where they are",
		run = function(p)
			local limit = { minX = -7000, maxX = 7000, minZ = -7000, maxZ = 7000 }
			local function outside(plan: any): number
				local count = 0
				for _, point in ipairs(plan.extraction) do
					local edge = 7000 - p.EXTRACT_MAP_MARGIN
					if not point.authored and (math.abs(point.x) > edge or math.abs(point.z) > edge) then
						count += 1
					end
				end
				return count
			end
			-- Starts at the edges, where a ring around the start crosses the border.
			local starts = { { x = -6500, y = 10, z = 0 }, { x = 0, y = 10, z = -6500 } }
			local free = p.build(input({ containers = {}, starts = starts }), probes())
			expect(outside(free) > 0, "without bounds a point lies off the map")
			local authored = { { x = 7500, y = 10, z = 7500 } }
			local plan = p.build(
				input({ containers = {}, starts = starts, bounds = limit, extraction = authored }),
				probes()
			)
			expect(outside(plan) == 0, "all computed points on the map")
			local kept = false
			for _, point in ipairs(plan.extraction) do
				kept = kept or (point.authored and point.x == 7500)
			end
			expect(kept, "authored point kept")
			for _, start in ipairs(starts) do
				local near = 0
				for _, point in ipairs(plan.extraction) do
					local d = dist(start, point)
					near += if d >= p.EXTRACT_MIN and d <= p.EXTRACT_MAX then 1 else 0
				end
				expect(near >= 2, "still two ways out: " .. near)
			end
		end,
	},
	{
		name = "realmplan is predefined: same map, same plan, whatever the order of the markers",
		run = function(p)
			local shuffled = villages()
			for i = 1, math.floor(#shuffled / 2) do
				local j = #shuffled - i + 1
				shuffled[i], shuffled[j] = shuffled[j], shuffled[i]
			end
			local a = p.build(input(), probes())
			local b = p.build(input({ containers = shuffled }), probes())
			for _, key in ipairs({ "starts", "camps", "extraction" }) do
				expect(#a[key] == #b[key], key .. " count")
				for i, point in ipairs(a[key]) do
					expect(point.x == b[key][i].x and point.z == b[key][i].z, key .. " differ")
				end
			end
		end,
	},
	{
		name = "realmplan ground: no start, enemy or extraction in water, on a slope or under a roof",
		run = function(p)
			local bad = {
				water = function(x: number, _z: number): boolean
					return x > 2000 and x < 2600
				end,
				covered = function(_x: number, z: number): boolean
					return z > 0 and z < 500
				end,
				height = function(x: number, _z: number): number
					return if x < -4000 then -x * 1.5 else 10
				end,
			}
			local plan = p.build(input(), probes(bad))
			expect(#plan.starts >= 8, "enough usable ground is left")
			local function check(point: any, what: string)
				expect(not bad.water(point.x, point.z), what .. " in water")
				expect(not bad.covered(point.x, point.z), what .. " under a roof")
			end
			for _, start in ipairs(plan.starts) do
				check(start, "start")
				expect(start.x >= -4010, "start on a slope")
			end
			for _, point in ipairs(plan.extraction) do
				check(point, "extraction")
			end
			for _, camp in ipairs(plan.camps) do
				for _, spawn in ipairs(camp.spawns) do
					check(spawn, "enemy")
				end
			end
		end,
	},
	{
		name = "realmplan extraction: a river across the direct way is avoided when a dry way exists",
		run = function(p)
			-- An endless river; both sides are playable.
			local river = function(x: number, _z: number): boolean
				return x > 100 and x < 900
			end
			local plan = p.build(input(), probes({ water = river }))
			for _, start in ipairs(plan.starts) do
				local dry = false
				for _, point in ipairs(plan.extraction) do
					local d = dist(start, point)
					if d <= p.EXTRACT_MAX and (start.x < 500) == (point.x < 500) then
						dry = true
					end
				end
				expect(dry, "no extraction point on the player's side")
			end
		end,
	},
	{
		name = "realmplan authored markers win: starts and camps as placed, extraction points kept",
		run = function(p)
			local plan = p.build(
				input({
					starts = { { x = 50, y = 1, z = 60 }, { x = 5000, y = 1, z = 5000 } },
					camps = { { x = 900, y = 1, z = 60, boss = true } },
					extraction = { { x = 1600, y = 7, z = 60 } },
				}),
				probes()
			)
			expect(#plan.starts == 2 and plan.starts[1].x == 50 and plan.starts[1].z == 60)
			expect(#plan.camps == 1 and plan.camps[1].x == 900 and plan.camps[1].boss)
			local kept = false
			for _, point in ipairs(plan.extraction) do
				kept = kept or (point.x == 1600 and point.z == 60 and point.authored == true)
			end
			expect(kept, "authored extraction point")
		end,
	},
	{
		name = "realmplan authored start in danger is reported, not silently moved",
		run = function(p)
			local plan = p.build(
				input({ starts = { { x = 50, y = 1, z = 60 } }, camps = { { x = 90, y = 1, z = 60 } } }),
				probes()
			)
			expect(#plan.starts == 1 and plan.starts[1].x == 50)
			expect(#plan.problems >= 1, "a problem is reported")
		end,
	},
	{
		name = "realmplan empty or unusable map: an empty plan, no error, bounded probing",
		run = function(p)
			local empty = p.build({ containers = {}, starts = {}, camps = {}, extraction = {} }, probes())
			expect(#empty.starts == 0 and #empty.camps == 0 and #empty.extraction == 0)
			local calls = 0
			local none = p.build(input(), {
				terrainAt = function(_x: number, _z: number): number?
					calls += 1
					return nil
				end,
				firstSolidIsTerrain = function(_x: number, _z: number): boolean
					return false
				end,
			})
			expect(#none.starts == 0 and #none.camps == 0)
			expect(calls <= 20000, "probes: " .. calls)
		end,
	},
	{
		name = "realmplan fallback starts: used only when none can be computed, camps near them are dropped",
		run = function(p)
			-- One village only: too few camps around any ring point for a computed start.
			local one = { { x = 0, y = 10, z = 0 }, { x = 1000, y = 10, z = 0 } }
			local fallback = { { x = 100, y = 0, z = 0 }, { x = 600, y = 0, z = 0 } }
			local plan = p.build(input({ containers = { one[1] }, fallbackStarts = fallback }), probes())
			expect(#plan.starts == 2, "fallback starts " .. #plan.starts)
			expect(plan.starts[1].y == 10, "ground height, not the marker's")
			expect(#plan.camps == 0, "the only camp is closer than the safe radius")
			local far = p.build(
				input({ containers = { one[2] }, fallbackStarts = { { x = 400, y = 0, z = 0 } } }),
				probes()
			)
			expect(#far.starts == 1 and #far.camps == 1 and far.camps[1].boss, "a camp around the fallback")
			expect(#far.extraction >= 1, "and a way out")
			local normal = p.build(input({ fallbackStarts = fallback }), probes())
			expect(#normal.starts == p.START_COUNT, "computed starts win")
		end,
	},
	{
		name = "realmplan containers keep their marker instance",
		run = function(p)
			local containers = villages()
			for index, container in ipairs(containers) do
				container.instance = "marker" .. index
			end
			local plan = p.build(input({ containers = containers }), probes())
			expect(#plan.camps > 0, "camps")
			for _, camp in ipairs(plan.camps) do
				for _, container in ipairs(camp.containers) do
					expect(type(container.instance) == "string", "instance carried")
				end
			end
		end,
	},
	{
		name = "realmplan problems: too few starts, no camps, a camp without enemy places, a wet start",
		run = function(p)
			local function has(plan: any, text: string): boolean
				for _, problem in ipairs(plan.problems) do
					if string.find(problem, text, 1, true) then
						return true
					end
				end
				return false
			end
			local empty = p.build({ containers = {}, starts = {}, camps = {}, extraction = {} }, probes())
			expect(has(empty, "only 0 of 20 starts"), "few starts")
			expect(has(empty, "no camps"), "no camps")
			local wet = function(x: number, _z: number): boolean
				return x > 4000
			end
			local plan = p.build(
				input({
					starts = { { x = 5000, y = 1, z = 0 } },
					camps = { { x = 6000, y = 1, z = 0 } },
				}),
				probes({ water = wet })
			)
			expect(has(plan, "no dry terrain"), "wet authored start")
			expect(has(plan, "no enemy place"), "camp without spawns")
			expect(not has(plan, "only 1 of 20"), "authored starts may be few")
		end,
	},
	{
		name = "realmplan problems: a nearest extraction point across water is reported in one line",
		run = function(p)
			local function lines(water: ((number, number) -> boolean)?): { string }
				local plan = p.build(
					input({
						starts = { { x = 0, y = 1, z = 0 }, { x = 0, y = 1, z = 50 } },
						camps = { { x = 0, y = 1, z = 800 } },
						extraction = { { x = 600, y = 10, z = 0 } },
					}),
					probes({ water = water })
				)
				local out = {}
				for _, problem in ipairs(plan.problems) do
					if string.find(problem, "nearest extraction point", 1, true) then
						table.insert(out, problem)
					end
				end
				return out
			end
			local wet = lines(function(x: number, _z: number): boolean
				return x > 100 and x < 500
			end)
			expect(#wet == 1, "one aggregated line: " .. #wet)
			expect(string.find(wet[1], "2 starts", 1, true) ~= nil, wet[1])
			expect(string.find(wet[1], "(0, 0)", 1, true) ~= nil, "names one of them: " .. wet[1])
			expect(#lines(nil) == 0, "dry ways: nothing to report")
		end,
	},
	{
		name = "realmplan cliffs: a steep wall is no way out, a gentle slope is",
		run = function(p)
			local start = { x = 0, y = 10, z = 0 }
			local authored = { x = 1600, y = 10, z = 0 }
			local function sameSide(height: (number, number) -> number): number
				local plan = p.build(
					input({ starts = { start }, extraction = { authored } }),
					probes({ height = height })
				)
				local added = 0
				for _, point in ipairs(plan.extraction) do
					added += if point.authored then 0 else 1
				end
				return added
			end
			local cliff = sameSide(function(x: number, _z: number): number
				return if x > 800 then 200 else 10
			end)
			expect(cliff == p.EXTRACT_PER_START, "the point behind the wall does not count: " .. cliff)
			local slope = sameSide(function(x: number, _z: number): number
				return 10 + 0.5 * math.abs(x)
			end)
			expect(slope == p.EXTRACT_PER_START - 1, "a slope is walkable: " .. slope)
		end,
	},
	{
		name = "realmplan SpawnPoints: replace the computed places, sorted, at most MAX_SPAWNS",
		run = function(p)
			local function build(points: any): any
				local marker: any = { x = 0, y = 10, z = 0, guard = "Hall", points = points }
				local chest: any = { x = 5, y = 10, z = 0, guard = "Hall", instance = "chest" }
				return p.build(input({ containers = { chest }, camps = { marker } }), probes())
			end
			local a, b, c = { x = 4, y = 50, z = 1 }, { x = 4, y = 20, z = 1 }, { x = -4, y = 30, z = 9 }
			for _, points in ipairs({ { a, b, c }, { c, b, a }, { b, a, c } }) do
				local camp = build(points).camps[1]
				expect(camp.authored == true and camp.dropped == nil and #camp.spawns == 3, "all three")
				expect(camp.spawns[1] == c and camp.spawns[2] == b and camp.spawns[3] == a, "x, z, then y")
			end
			local many = {}
			for n = 1, p.MAX_SPAWNS + 2 do
				table.insert(many, { x = -n, y = 10, z = 0 })
			end
			local plan = build(many)
			expect(#plan.camps[1].spawns == p.MAX_SPAWNS and #many == p.MAX_SPAWNS + 2, "cut, input kept")
			expect(hasProblem(plan, "guard camp Hall: 2 SpawnPoint parts too many"), "reported")

			local before = build(nil)
			local empty = build({})
			for index, spot in ipairs(before.camps[1].spawns) do
				local same = empty.camps[1].spawns[index]
				expect(same.x == spot.x and same.y == spot.y and same.z == spot.z, "no points: computed")
			end
			expect(before.camps[1].authored == nil and empty.camps[1].authored == nil)
		end,
	},
	{
		name = "realmplan SpawnPoints: without a GuardSite they are ignored and reported",
		run = function(p)
			local function build(points: any): any
				return p.build(input({ camps = { { x = 0, y = 10, z = 0, points = points } } }), probes())
			end
			local before, plan = build(nil), build({ { x = 1, y = 90, z = 1 } })
			expect(#plan.camps[1].spawns == #before.camps[1].spawns and plan.camps[1].authored == nil)
			expect(plan.camps[1].spawns[1].y == 10, "computed place on the terrain")
			expect(hasProblem(plan, "need the attribute GuardSite"), "reported")
			expect(not hasProblem(before, "GuardSite"), "silent without points")
		end,
	},
	{
		name = "realmplan mob attributes: whole numbers from 1 to the limit, anything else is reported",
		run = function(p)
			local function read(values: any): (any, any)
				return p.mobOverrides(function(name: string): any
					return values[name]
				end)
			end
			local none, silent = read({})
			expect(none == nil and #silent == 0, "nothing set")
			local good = read({ AggroRange = 30, LeashRange = 1, WanderRadius = p.MOB_LIMITS.WanderRadius })
			expect(good.AggroRange == 30 and good.LeashRange == 1 and good.WanderRadius == 100)
			local bad: { any } = { 0, -1, 2.5, 101, 0 / 0, math.huge, "4", true }
			for _, value in ipairs(bad) do
				local out, problems = read({ WanderRadius = value, AggroRange = 7 })
				expect(out.WanderRadius == nil and out.AggroRange == 7, "only the valid one")
				expect(#problems == 1 and string.find(problems[1], "WanderRadius", 1, true), "reported")
			end
			local marker: any = { x = 0, y = 10, z = 0, mob = good, problems = { "attribute X ignored" } }
			local plan = p.build(input({ camps = { marker } }), probes())
			expect(plan.camps[1].mob == good and hasProblem(plan, "camp marker (0, 0): attribute X ignored"))
		end,
	},
	{
		name = "realmplan area: GuardRadius wins, else LeashRange, grown to the farthest enemy place",
		run = function(p)
			local function build(fields: any): any
				local marker: any = { x = 0, y = 10, z = 0, guard = "Hall" }
				for key, value in pairs(fields) do
					marker[key] = value
				end
				local chest: any = { x = 5, y = 10, z = 0, guard = "Hall", instance = "chest" }
				return p.build(input({ containers = { chest }, camps = { marker } }), probes())
			end
			local near = { { x = 4, y = 50, z = 0 }, { x = 0, y = 50, z = -8 } }
			local far = { { x = 4, y = 50, z = 0 }, { x = 0, y = 50, z = 40 } }
			local deck = build({ points = near, mob = { LeashRange = 14 } }).camps[1]
			expect(deck.radius == 14 and #deck.round == 0, "LeashRange, no round on the terrain below")
			expect(build({ points = near, mob = { LeashRange = 1 } }).camps[1].radius == p.LEASH_RADIUS_MIN)
			expect(build({ mob = { LeashRange = 500 } }).camps[1].radius == p.GUARD_RADIUS_MAX)
			expect(build({ points = far, mob = { LeashRange = 14 } }).camps[1].radius == 45, "grown")
			expect(build({ points = far }).camps[1].radius == p.GUARD_RADIUS, "the default reaches them")

			local grass = build({ mob = { LeashRange = 14 } }).camps[1]
			local farthest = 0
			for _, spot in ipairs(grass.spawns) do
				farthest = math.max(farthest, dist(spot, grass))
			end
			expect(farthest > 14 and math.abs(grass.radius - farthest - 5) < 1e-6, "computed places too")
			expect(#grass.round >= 4, "a computed camp keeps its round")
			local plain = { x = 0, y = 10, z = 0, mob = { LeashRange = 14 } }
			local loose = p.build(input({ containers = {}, camps = { plain } }), probes()).camps[1]
			expect(loose.guard == nil and loose.radius > 14, "also without a GuardSite")

			local own = build({ points = far, radius = 30, mob = { LeashRange = 80 } })
			expect(own.camps[1].radius == 30, "set by hand: unchanged")
			expect(
				hasProblem(own, "camp marker (0, 0): a SpawnPoint is 40 studs away, outside GuardRadius 30")
			)
			expect(not hasProblem(build({ points = far, radius = 40 }), "outside GuardRadius"), "inside")
			expect(not hasProblem(build({ points = far }), "outside GuardRadius"), "no GuardRadius")
		end,
	},
}

return cases
