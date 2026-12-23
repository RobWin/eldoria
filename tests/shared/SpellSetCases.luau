--!strict
-- Tests for the 13 spell visuals: SpellCatalog (data + validation), SpellLayout (pure layout and timeline maths),
-- SpellBudget (per owner cap plus total cost) and the REAL client modules SpellFxCore, SpellFx and SpellFxSpells run
-- against the fake client world of SpellFxWorld (instances, Heartbeat, clock; see that file for its limits).
-- Subject: { catalog, layout, budget, defs, logic, makeWorld: () -> world, read: (string) -> string }
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number, epsilon: number?): boolean
	return math.abs(a - b) <= (epsilon or 1e-9)
end

local function deepClone(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy: { [any]: any } = {}
	for key, item in pairs(value) do
		copy[key] = deepClone(item)
	end
	return copy
end

local function has(list: { string }, needle: string): boolean
	for _, item in ipairs(list) do
		if string.find(item, needle, 1, true) ~= nil then
			return true
		end
	end
	return false
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "Spell set: " .. name, run = run })
end

-- Catalogue ----------------------------------------------------------------------------------------------------------

add("catalog: 13 stable ids validate clean against the element palettes", function(s)
	local c = s.catalog
	expect(#c.IDS == 13, "13 spells")
	local problems = c.validate(s.defs.elements)
	expect(#problems == 0, "validate: " .. tostring(problems[1]))
	local expected = {
		"ember_lance",
		"storm_thread",
		"shard_rain",
		"moon_crescent",
		"thorn_grasp",
		"prism_ward",
		"rime_ring",
		"bark_mantle",
		"leaf_wall",
		"light_thread",
		"dew_blessing",
		"silver_pool",
		"grove_bloom",
	}
	for index, id in ipairs(expected) do
		expect(c.IDS[index] == id, "id " .. index .. " is " .. id)
		expect(c.spells[id] ~= nil and c.spells[id].id == id, id .. " has a row")
	end
end)

add("catalog: groups, categories and elements match the design", function(s)
	local c = s.catalog
	local function row(id: string): any
		return c.spells[id]
	end
	local layout: { [string]: { string } } = {
		ember_lance = { "mage", "attack", "fire" },
		storm_thread = { "mage", "attack", "storm" },
		shard_rain = { "mage", "attack", "frost" },
		moon_crescent = { "druid", "attack", "moon" },
		thorn_grasp = { "druid", "attack", "nature" },
		prism_ward = { "mage", "defence", "arcane" },
		rime_ring = { "mage", "defence", "frost" },
		bark_mantle = { "druid", "defence", "nature" },
		leaf_wall = { "druid", "defence", "nature" },
		light_thread = { "mage", "heal", "arcane" },
		dew_blessing = { "druid", "heal", "nature" },
		silver_pool = { "druid", "heal", "moon" },
		grove_bloom = { "druid", "heal", "nature" },
	}
	for id, want in pairs(layout) do
		local r = row(id)
		expect(r.group == want[1] and r.category == want[2] and r.element == want[3], id .. " classification")
	end
end)

add("catalog: visual only, no display names and no gameplay fields", function(s)
	local allowed: { [string]: boolean } = {
		id = true,
		group = true,
		category = true,
		element = true,
		duration = true,
		phases = true,
		params = true,
		budget = true,
	}
	local forbidden = { "damage", "mana", "cooldown", "heal", "target", "remote", "price", "name", "title" }
	for _, id in ipairs(s.catalog.IDS) do
		local r = s.catalog.spells[id]
		for key in pairs(r) do
			expect(allowed[key] == true, id .. " has an unexpected field " .. tostring(key))
		end
		for key in pairs(r.params) do
			for _, word in ipairs(forbidden) do
				expect(
					string.find(string.lower(key), word, 1, true) == nil,
					id .. ".params." .. key .. " looks like gameplay data"
				)
			end
		end
	end
end)

add("catalog: durations and phases are bounded and shields and pools last longer", function(s)
	local c = s.catalog
	for _, id in ipairs(c.IDS) do
		local r = c.spells[id]
		expect(r.duration > 0 and r.duration <= c.limits.maxDuration, id .. " duration bound")
		local flexible = 0
		for _, p in ipairs(r.phases) do
			if p.seconds == nil then
				flexible += 1
			end
		end
		expect(flexible <= 1, id .. " has at most one flexible phase")
	end
	expect(c.spells.prism_ward.duration > 6 and c.spells.bark_mantle.duration > 6, "shields last longer")
	expect(c.spells.silver_pool.duration > 8, "the pool lasts longest")
	expect(
		c.limits.fade >= s.defs.budgets.aura.fade and c.limits.fade >= s.defs.budgets.impact.fade,
		"spell fade covers the longest particle life"
	)
end)

add("catalog: validate catches broken data", function(s)
	local function mutate(change: (any) -> ()): { string }
		local clone = deepClone(s.catalog)
		clone.GROUPS = s.catalog.GROUPS
		clone.CATEGORIES = s.catalog.CATEGORIES
		clone.BUDGET_KINDS = s.catalog.BUDGET_KINDS
		clone.IDS = s.catalog.IDS
		change(clone)
		return s.catalog.validate(s.defs.elements, clone)
	end
	expect(
		has(
			mutate(function(c)
				c.spells.ember_lance.element = "void"
			end),
			"unknown element"
		),
		"unknown element"
	)
	expect(
		has(
			mutate(function(c)
				c.spells.shard_rain.duration = 99
			end),
			"duration"
		),
		"duration above the limit"
	)
	expect(
		has(
			mutate(function(c)
				c.spells.prism_ward.duration = 1
			end),
			"exceed duration"
		),
		"phases longer than the duration"
	)
	expect(
		has(
			mutate(function(c)
				c.spells.ember_lance.params.maxRange = 5000
			end),
			"exceed duration"
		),
		"flight longer than the duration"
	)
	expect(
		has(
			mutate(function(c)
				c.spells.rime_ring.group = "bard"
			end),
			"group"
		),
		"unknown group"
	)
	expect(
		has(
			mutate(function(c)
				c.spells.silver_pool.budget.cost = 0
			end),
			"budget"
		),
		"zero cost"
	)
	expect(
		has(
			mutate(function(c)
				c.spells.leaf_wall.params.radius = 100
			end),
			"radius"
		),
		"radius outside its bounds"
	)
	expect(
		has(
			mutate(function(c)
				c.spells.dew_blessing.params.drops = 0 / 0
			end),
			"finite"
		),
		"NaN parameter"
	)
	expect(
		has(
			mutate(function(c)
				c.spells.grove_bloom = nil
			end),
			"missing"
		),
		"missing row"
	)
end)

-- Layout -------------------------------------------------------------------------------------------------------------

add("layout: timeline spans, phaseAt, shorten and resolveTotal", function(s)
	local l = s.layout
	local phases: { any } =
		{ { name = "form", seconds = 0.5 }, { name = "hold" }, { name = "break", seconds = 1 } }
	local spans = l.timeline(phases, 10)
	expect(spans ~= nil and #spans == 3, "three spans")
	expect(near(spans[2].start, 0.5) and near(spans[2].finish, 9), "the flexible phase takes the rest")
	expect(near(l.totalTime(spans), 10), "total")
	local name, u, index = l.phaseAt(spans, 0.25)
	expect(name == "form" and near(u, 0.5) and index == 1, "inside form")
	name, u = l.phaseAt(spans, 9.5)
	expect(name == "break" and near(u, 0.5), "inside break")
	name, u = l.phaseAt(spans, 99)
	expect(name == "break" and u == 1, "after the end is the last phase at 1")
	name, u = l.phaseAt(spans, -3)
	expect(name == "form" and u == 0, "before the start")
	name = l.phaseAt(spans, 0 / 0)
	expect(name == "form", "NaN time is the start")
	expect(l.timeline(phases, 1) == nil, "fixed phases longer than the total")
	expect(l.timeline(phases, 0 / 0) == nil and l.timeline({}, 5) == nil, "bad input")
	expect(l.timeline({ { name = "a" }, { name = "b" } }, 5) == nil, "two flexible phases are refused")
	local short = l.shorten(spans, "hold", 3)
	expect(
		near(short[2].finish, 3) and near(short[3].start, 3) and near(l.totalTime(short), 4),
		"shorten moves the outro up"
	)
	expect(near(l.shorten(spans, "hold", 0.1)[2].finish, 0.5), "never before the phase start")
	expect(near(l.shorten(spans, "hold", 50)[2].finish, 9), "never after the phase end")
	expect(near(l.fixedSeconds(phases), 1.5), "fixed seconds")
	expect(near(l.resolveTotal(nil, phases, 10, 0.3), 10), "default is the maximum")
	expect(near(l.resolveTotal(4, phases, 10, 0.3), 4), "shorter run allowed")
	expect(near(l.resolveTotal(99, phases, 10, 0.3), 10), "never above the maximum")
	expect(near(l.resolveTotal(0.2, phases, 10, 0.3), 1.8), "never below the outro plus the minimum hold")
end)

add("layout: flight seconds, point cleaning and the finite helpers", function(s)
	local l = s.layout
	expect(near(l.flightSeconds(68, 34, 0.15, 120), 2), "68 studs at 34/s")
	expect(near(l.flightSeconds(0, 34, 0.15, 120), 0.15), "minimum")
	expect(near(l.flightSeconds(9999, 34, 0.15, 120), 120 / 34), "maximum is the range time")
	expect(
		near(l.flightSeconds(0 / 0, 34, 0.15, 120), 0.15) and near(l.flightSeconds(5, 0, 0.15, 120), 0.15),
		"bad numbers"
	)
	local raw: { any } = {
		{ x = 0, y = 0, z = 0 },
		{ x = 0, y = 0, z = 0.1 },
		{ x = 5, y = 0, z = 0 },
		{ x = 0 / 0, y = 0, z = 0 },
		{ x = 1, y = 2 },
		{ x = 9, y = 0, z = 0 },
		{ x = 12, y = 0, z = 0 },
		"x",
	}
	local points = l.cleanPoints(raw, 3, 0.5)
	expect(#points == 3, "capped at the maximum, invalid and duplicate points dropped")
	expect(points[2].x == 5 and points[3].x == 9, "order kept")
	expect(#l.cleanPoints(nil, 3, 0.5) == 0 and #l.cleanPoints(5, 3, 0.5) == 0, "non-table input")
	expect(l.clamp01(0 / 0) == 0 and l.clamp01(2) == 1 and l.clamp01(-1) == 0, "clamp01")
	expect(near(l.easeOut(0.5), 0.75) and l.smooth(0) == 0 and l.smooth(1) == 1, "easing")
end)

add("layout: jagged path keeps the hop points and stays inside the amplitude", function(s)
	local l = s.layout
	local seed = 7
	local function rng(): number
		seed = (seed * 48271) % 2147483647
		return seed / 2147483647
	end
	local points = { { x = 0, y = 0, z = 0 }, { x = 20, y = 0, z = 0 }, { x = 20, y = 0, z = -20 } }
	local path = l.jaggedPath(points, 4, 1.5, rng)
	expect(#path == 2 * 4 + 1, "(legs * segments) + 1 points")
	expect(path[1].x == 0 and path[5].x == 20 and path[5].z == 0 and path[9].z == -20, "hop points are exact")
	for i = 2, #path - 1 do
		if i ~= 5 then
			local p = path[i]
			expect(l.vecLength({ x = 0, y = 0, z = 0 }) == 0, "vecLength")
			expect(p.x == p.x and p.y == p.y and p.z == p.z, "finite")
			-- the first leg runs along x: the sideways offset (y, z) stays within sqrt(2) * amplitude
			if i < 5 then
				expect(
					math.abs(p.y) <= 1.5 + 1e-9 and math.abs(p.z) <= 1.5 + 1e-9,
					"inside the amplitude " .. i
				)
			end
		end
	end
	local again = l.jaggedPath(points, 4, 1.5, function()
		return 0.5
	end)
	expect(near(again[2].y, 0) and near(again[3].z, 0), "a constant 0.5 rng gives the straight line")
	local straight = l.jaggedPath(points, 4, 0, rng)
	expect(near(straight[3].x, 10) and near(straight[3].y, 0), "zero amplitude is the straight line")
	expect(#l.jaggedPath({ { x = 0, y = 0, z = 0 } }, 4, 1, rng) == 0, "one point is no path")
	local vertical = l.jaggedPath({ { x = 0, y = 0, z = 0 }, { x = 0, y = 30, z = 0 } }, 3, 1, rng)
	expect(#vertical == 4 and vertical[2].x == vertical[2].x, "a vertical leg works")
	local sameSeed = {}
	local function counter(): number
		sameSeed[#sameSeed + 1] = 1
		return 0.25
	end
	l.jaggedPath(points, 4, 1, counter)
	expect(#sameSeed == 2 * 3 * 2, "two random numbers per inner point")
	expect(near(l.taper(1, 5), 0.35) and near(l.taper(3, 5), 1) and l.taper(1, 1) == 1, "taper")
end)

add("layout: rings, panes, crescent, vines, leaves, drops, shards and ripples", function(s)
	local l = s.layout
	local angles = l.evenAngles(4, 0)
	expect(#angles == 4 and near(angles[3], math.pi), "even angles")
	local c = l.onCircle(2, 0, 1)
	expect(near(c.x, 2) and near(c.y, 1) and near(c.z, 0), "on circle")
	local pull, angle = l.orbitPane(1, 6, 0, 3, 1, 0)
	expect(
		near(l.vecLength({ x = pull.x, y = 0, z = pull.z }), 6),
		"a forming pane starts at twice the radius"
	)
	local home = l.orbitPane(1, 6, 0, 3, 1, 1)
	expect(near(l.vecLength({ x = home.x, y = 0, z = home.z }), 3) and angle == 0, "and ends on the radius")
	local gone, spin, fade = l.breakMotion(2, 6, 1, 5)
	expect(
		near(l.vecLength({ x = gone.x, y = 0, z = gone.z }), 5) and fade == 1 and spin > 0,
		"break flies outward and fades"
	)
	local still, _, none = l.breakMotion(2, 6, 0, 5)
	expect(still.x == 0 and none == 0, "no motion at the start")
	local blocks = l.crescentBlocks(1.5, 210, 7, 0.5)
	expect(#blocks == 7, "block count")
	expect(
		blocks[1].width < blocks[4].width and blocks[7].width < blocks[4].width,
		"thin horns, thick middle"
	)
	expect(near(blocks[1].x, -blocks[7].x, 1e-6) and near(blocks[1].y, blocks[7].y, 1e-6), "symmetric")
	expect(blocks[4].y > blocks[1].y, "the middle sits on top, the horns hang down")
	local vine = l.vineSegments(4, 4, 0.45)
	expect(#vine == 4 and vine[1].width > vine[4].width, "vine narrows")
	expect(near(vine[4].y1, 4) and vine[4].x1 < 0, "rises to the height and curls inward")
	expect(vine[1].x0 == 0 and vine[1].y0 == 0, "starts at the ground")
	expect(l.staggered(0, 3, 6, 0.5) == 0 and l.staggered(1, 6, 6, 0.5) == 1, "staggered growth bounds")
	expect(l.staggered(0.4, 1, 6, 0.5) > l.staggered(0.4, 6, 6, 0.5), "earlier vines grow first")
	expect(
		l.segmentGrowth(0.5, 1, 4) == 1
			and l.segmentGrowth(0.5, 3, 4) == 0
			and near(l.segmentGrowth(0.375, 2, 4), 0.5),
		"segment growth"
	)
	for i = 1, 12 do
		local pos, _, roll = l.leafState(i, 12, i * 0.37, 4.5, 7, 1.3, 1)
		local r = l.vecLength({ x = pos.x, y = 0, z = pos.z })
		expect(r > 4.5 * 0.9 and r < 4.5 * 1.1, "leaf stays on the wall")
		expect(pos.y >= 0 and pos.y <= 7 and roll == roll, "leaf height")
	end
	local low = l.leafState(3, 12, 1, 4.5, 7, 1.3, 0)
	expect(low.y == 0, "an unrisen wall is flat")
	for i = 1, 10 do
		local p, scale = l.dropState(i, 10, 0.7 * i, 1.7, 5, 1.7)
		expect(p.y >= 0 and p.y <= 5 and scale >= 0 and scale <= 1, "drop inside its column")
	end
	local seed = 3
	local function rng(): number
		seed = (seed * 48271) % 2147483647
		return seed / 2147483647
	end
	local shards = l.shardSchedule(14, 7, 1.3, rng)
	expect(#shards == 14, "shard count")
	local last = 0
	local seen: { [number]: boolean } = {}
	for _, shard in ipairs(shards) do
		expect(l.vecLength({ x = shard.x, y = 0, z = shard.z }) <= 7, "shard inside the radius")
		expect(shard.landAt >= 0 and shard.landAt <= 1.3 + 1e-9, "landing inside the window")
		seen[math.floor(shard.landAt * 1000)] = true
		last = math.max(last, shard.landAt)
	end
	expect(near(last, 1.3), "the last shard lands at the end of the window")
	local n = 0
	for _ in pairs(seen) do
		n += 1
	end
	expect(n == 14, "every landing time is different")
	expect(l.shardHeight(0, 1, 0.35, 24) == nil, "not there yet")
	expect(near(l.shardHeight(0.65, 1, 0.35, 24) :: number, 24), "starts at the height")
	expect(
		near(l.shardHeight(1, 1, 0.35, 24) :: number, 0) and near(l.shardHeight(5, 1, 0.35, 24) :: number, 0),
		"lands and stays"
	)
	local a, b = l.ripples(0.9, 1.8)
	expect(near(a, 0.5) and near(b, 0, 1e-9), "two ripples half a period apart")
	local a2, b2 = l.ripples(0.1, 0)
	expect(a2 >= 0 and a2 < 1 and b2 >= 0 and b2 < 1, "a zero period is bounded")
end)

-- Budget -------------------------------------------------------------------------------------------------------------

local function item(id: number, owner: any, startedAt: number, cost: number): any
	return { id = id, owner = owner, startedAt = startedAt, cost = cost }
end
local LIMITS = { maxPerOwner = 4, maxTotalCost = 24 }

add("budget: room means no eviction", function(s)
	local plan = s.budget.plan({ item(1, 1, 1, 5), item(2, 1, 2, 5) }, 1, 5, LIMITS, 1)
	expect(plan.admitted and #plan.evict == 0, "fits")
end)

add("budget: per owner cap evicts that owner's oldest first", function(s)
	local items = { item(1, 1, 5, 2), item(2, 1, 1, 2), item(3, 1, 3, 2), item(4, 1, 4, 2), item(5, 2, 0, 2) }
	local plan = s.budget.plan(items, 1, 2, LIMITS, 1)
	expect(
		plan.admitted and #plan.evict == 1 and plan.evict[1] == 2,
		"oldest of the owner, not the global oldest"
	)
	local other = s.budget.plan(items, 2, 2, LIMITS, 1)
	expect(other.admitted and #other.evict == 0, "another owner has its own cap")
end)

add("budget: total cost evicts the requester's oldest, then the owner with the most", function(s)
	local items = {
		item(1, 1, 1, 6),
		item(2, 2, 2, 6),
		item(3, 2, 3, 6),
		item(4, 3, 4, 6),
	}
	-- 24 used, the requester (owner 3) has one entry: its own oldest goes first
	local own = s.budget.plan(items, 3, 6, LIMITS, nil)
	expect(own.admitted and #own.evict == 1 and own.evict[1] == 4, "own oldest first")
	-- a requester without entries: the owner with the most entries (owner 2) loses its oldest
	local fresh = s.budget.plan(items, 9, 6, LIMITS, nil)
	expect(fresh.admitted and #fresh.evict == 1 and fresh.evict[1] == 2, "oldest of the fullest owner")
	-- more cost needed: first that owner's oldest, then the next
	local big = s.budget.plan(items, 9, 13, LIMITS, nil)
	expect(big.admitted and #big.evict == 3, "several evictions")
end)

add("budget: the local owner is never evicted for someone else", function(s)
	local items = { item(1, 1, 1, 6), item(2, 1, 2, 6), item(3, 1, 3, 6), item(4, 1, 4, 6) }
	local plan = s.budget.plan(items, 2, 6, LIMITS, 1)
	expect(not plan.admitted and #plan.evict == 0, "rejected, nothing evicted")
	local mine = s.budget.plan(items, 1, 6, LIMITS, 1)
	expect(mine.admitted and #mine.evict >= 1 and mine.evict[1] == 1, "the local owner may evict its own")
	local mixed = { item(1, 1, 1, 12), item(2, 2, 2, 8), item(3, 2, 3, 4) }
	local fits = s.budget.plan(mixed, 3, 6, LIMITS, 1)
	expect(fits.admitted and #fits.evict == 1 and fits.evict[1] == 2, "a remote owner's entry makes room")
end)

add("budget: a request that cannot fit or is malformed is rejected without evictions", function(s)
	local items = { item(1, 2, 1, 6) }
	expect(not s.budget.plan(items, 1, 99, LIMITS, nil).admitted, "cost above the total limit")
	expect(not s.budget.plan(items, 1, 0 / 0, LIMITS, nil).admitted, "NaN cost")
	expect(not s.budget.plan(items, 1, -2, LIMITS, nil).admitted, "negative cost")
	expect(
		not s.budget.plan(items, 1, 2, { maxPerOwner = 0 / 0, maxTotalCost = 24 }, nil).admitted,
		"bad limits"
	)
	expect(items[1].id == 1 and #items == 1, "input untouched")
end)

-- Behaviour of the real client modules ---------------------------------------------------------------------------------

local function contextFor(w: any, id: string): any
	local V = w.Vector3
	local center = V.new(0, 0, -30)
	local contexts: { [string]: any } = {
		ember_lance = { from = V.new(0, 5, -30), to = V.new(0, 5, -70) },
		moon_crescent = { from = V.new(0, 5, -30), to = V.new(30, 5, -60) },
		storm_thread = {
			from = V.new(0, 5, -30),
			points = { V.new(10, 6, -35), V.new(-5, 4, -45), V.new(8, 5, -55) },
		},
		shard_rain = { center = center },
		thorn_grasp = { center = center },
		rime_ring = { center = center, radius = 6 },
		leaf_wall = { center = w.newPart(V.new(0, 4, -30)) },
		silver_pool = { center = center },
		prism_ward = { target = w.newModel(V.new(0, 4, -30)) },
		bark_mantle = { target = w.newModel(V.new(0, 4, -30)) },
		light_thread = { from = V.new(0, 5, -30), target = w.newPart(V.new(15, 4, -30)) },
		dew_blessing = { target = w.newPart(V.new(0, 4, -30)) },
		grove_bloom = {
			targets = { w.newPart(V.new(-5, 4, -30)), w.newModel(V.new(0, 4, -33)), V.new(5, 0, -30) },
		},
	}
	return contexts[id]
end

-- Steps frames until the handle is inactive; returns the seconds it took.
local function runToEnd(w: any, handle: any, limit: number): number
	local passed = 0
	while handle.isActive() and passed < limit do
		w.step(1 / 30)
		passed += 1 / 30
	end
	return passed
end

local function expectClean(w: any, label: string)
	expect(w.effectInstances() == 0, label .. ": no instance is left (" .. w.effectInstances() .. ")")
	expect(w.folderCount() == 0, label .. ": the folder is gone")
	expect(w.connections() == 0, label .. ": no frame connection is left")
	expect(w.Core.activeCount() == 0, label .. ": the registry is empty")
	expect(w.destroyedWrites == 0, label .. ": nothing was written to a destroyed instance")
	expect(#w.warnings == 0, label .. ": no warning (" .. tostring(w.warnings[1]) .. ")")
end

add("spells: every spell plays through all its phases and leaves nothing behind", function(s)
	for _, reduced in ipairs({ false, true }) do
		for _, id in ipairs(s.catalog.IDS) do
			local w = s.makeWorld()
			w.gui.ReducedMotionEnabled = reduced
			local row = s.catalog.spells[id]
			local handle = w.Spells.playSpell(id, contextFor(w, id))
			expect(handle.isActive(), id .. " starts")
			expect(w.connections() == 1, id .. " has exactly one frame connection while active")
			expect(w.folderCount() == 1, id .. " uses one folder")
			expect(w.effectInstances() > 1, id .. " creates instances")
			w.run(0.5)
			expect(handle.isActive(), id .. " is still running after 0.5 s")
			local seconds = runToEnd(w, handle, row.duration + s.catalog.limits.fade + 3)
			expect(
				not handle.isActive(),
				id .. " ends on its own" .. (if reduced then " (reduced motion)" else "")
			)
			expect(
				seconds + 0.5 <= row.duration + s.catalog.limits.fade + 1,
				id .. " respects its catalogue duration"
			)
			local label = id .. (if reduced then " (reduced motion)" else "")
			expect(
				w.effectInstances() == 0 and w.folderCount() == 0,
				label .. ": no effect instance and no folder is left"
			)
			expect(
				w.connections() == 0 and w.Core.activeCount() == 0,
				label .. ": frame connection and registry are empty"
			)
			expect(w.destroyedWrites == 0, label .. ": no write to a destroyed instance")
			expect(#w.warnings == 0, label .. ": no warning: " .. tostring(w.warnings[1]))
		end
	end
end)

add("spells: stop() removes everything at once, at any phase", function(s)
	for _, id in ipairs(s.catalog.IDS) do
		for _, at in ipairs({ 0.05, 0.6, 1.4 }) do
			local w = s.makeWorld()
			local handle = w.Spells.playSpell(id, contextFor(w, id))
			w.run(at)
			handle.stop()
			expect(not handle.isActive(), id .. " is inactive right after stop at " .. at)
			expect(w.folderCount() == 0, id .. " the folder is gone right after stop")
			expect(w.connections() == 0, id .. " the connection is gone right after stop")
			w.run(0.5)
			expect(w.destroyedWrites == 0 and #w.warnings == 0, id .. " nothing happens after stop")
		end
	end
end)

add("spells: shields and pools offer hit() and a visible break outro; others do not", function(s)
	local withHit = { prism_ward = true, bark_mantle = true, silver_pool = true }
	for _, id in ipairs(s.catalog.IDS) do
		local w = s.makeWorld()
		local handle = w.Spells.playSpell(id, contextFor(w, id))
		expect((handle.hit ~= nil) == (withHit[id] == true), id .. " hit() only where it means something")
		w.run(1.2)
		if handle.hit ~= nil then
			handle.hit()
			handle.hit()
			w.run(0.3)
			expect(handle.isActive(), id .. " survives hits")
		end
		w.Spells.stopAll()
	end
	-- the break outro of a shield: the parts are still there during the outro and gone afterwards
	local w = s.makeWorld()
	local handle = w.Spells.playSpell("prism_ward", contextFor(w, "prism_ward"))
	local row = s.catalog.spells.prism_ward
	w.run(row.duration - 0.4)
	expect(handle.isActive() and w.folderCount() == 1, "still there during the break")
	local visible = 0
	for _, part in ipairs(w.folder():GetChildren()) do
		if string.sub(part.Name, 1, 4) == "Pane" and part.Transparency < 1 then
			visible += 1
		end
	end
	expect(visible > 0, "panes are still visible during the break outro")
	w.run(row.duration + 0.5)
	expect(not handle.isActive(), "gone after the outro and fade")
end)

add("spells: finish() plays the outro early and the shield then ends", function(s)
	local w = s.makeWorld()
	local handle = w.Spells.playSpell("bark_mantle", contextFor(w, "bark_mantle"))
	expect(handle.finish ~= nil, "shields offer finish")
	w.run(1.5)
	local finish = handle.finish :: () -> ()
	finish()
	local seconds = runToEnd(w, handle, 8)
	expect(
		seconds < s.catalog.spells.bark_mantle.phases[3].seconds + s.catalog.limits.fade + 0.8,
		"ended soon after finish"
	)
	expectClean(w, "after finish")
	local shot = s.makeWorld()
	local bolt = shot.Spells.playSpell("ember_lance", contextFor(shot, "ember_lance"))
	expect(bolt.finish == nil, "a projectile has no finish")
	shot.Spells.stopAll()
end)

add("spells: a shorter requested duration is honoured, a longer one is capped", function(s)
	local w = s.makeWorld()
	local ctx = contextFor(w, "silver_pool")
	ctx.duration = 3
	local handle = w.Spells.playSpell("silver_pool", ctx)
	local seconds = runToEnd(w, handle, 30)
	expect(seconds < 3 + s.catalog.limits.fade + 1, "ends near the requested time plus the fade")
	local w2 = s.makeWorld()
	local ctx2 = contextFor(w2, "silver_pool")
	ctx2.duration = 9999
	local handle2 = w2.Spells.playSpell("silver_pool", ctx2)
	local seconds2 = runToEnd(w2, handle2, 40)
	expect(
		seconds2 < s.catalog.spells.silver_pool.duration + s.catalog.limits.fade + 1,
		"capped by the catalogue"
	)
	expect(seconds2 > 8, "the longer pool really runs longer")
end)

add("spells: bad input returns an inert handle and creates nothing", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local nan = 0 / 0
	local bad: { { any } } = {
		{ "nope", {} },
		{ 5, {} },
		{ nil, {} },
		{ "ember_lance", nil },
		{ "ember_lance", { from = V.new(nan, 0, 0), to = V.new(1, 0, 0) } },
		{ "ember_lance", { from = V.new(0, 0, 0) } },
		{ "storm_thread", { from = V.new(0, 5, -30), points = {} } },
		{ "storm_thread", { from = V.new(0, 5, -30), points = "x" } },
		{ "storm_thread", { from = V.new(0, 5, -30), points = { V.new(nan, 0, 0) } } },
		{ "shard_rain", { center = V.new(0, nan, 0) } },
		{ "shard_rain", { center = "here" } },
		{ "prism_ward", { target = V.new(math.huge, 0, 0) } },
		{ "light_thread", { from = V.new(0, 5, -30), target = V.new(0, 5, -30) } },
		{ "light_thread", { from = V.new(0, 5, -30), target = V.new(0, 5, -130) } },
		{ "grove_bloom", { targets = {} } },
		{ "grove_bloom", { targets = 5 } },
		{ "dew_blessing", { target = w.workspace } },
	}
	for index, row in ipairs(bad) do
		local handle = w.Spells.playSpell(row[1], row[2])
		expect(not handle.isActive(), "inert for bad input " .. index)
		handle.stop()
	end
	expect(w.effectInstances() == 0 and w.connections() == 0 and w.folderCount() == 0, "nothing was created")
	-- a NaN radius falls back to the default, extreme radii are clamped
	local ok = w.Spells.playSpell("shard_rain", { center = V.new(0, 0, -30), radius = nan })
	local big = w.Spells.playSpell("rime_ring", { center = V.new(0, 0, -30), radius = 1e9 })
	expect(ok.isActive() and big.isActive(), "bad radii are sanitised")
	w.Spells.stopAll()
end)

add(
	"spells: beyond the distance clamp shields and areas are inert, a projectile keeps its timing",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local far = V.new(0, 0, -500)
		expect(not w.Spells.playSpell("silver_pool", { center = far }).isActive(), "pool beyond the clamp")
		expect(not w.Spells.playSpell("prism_ward", { target = far }).isActive(), "shield beyond the clamp")
		expect(w.effectInstances() == 0 and w.connections() == 0, "nothing created")
		local arrived = 0
		local handle = w.Spells.playSpell("ember_lance", {
			from = V.new(0, 5, -400),
			to = V.new(0, 5, -440),
			onArrive = function()
				arrived += 1
			end,
		})
		expect(handle.isActive(), "the bolt keeps its timing")
		expect(w.effectInstances() == 0, "without any instance")
		runToEnd(w, handle, 10)
		expect(arrived == 1, "onArrive ran once")
		expectClean(w, "far bolt")
	end
)

add("spells: onArrive runs once at the end of the flight and never after stop()", function(s)
	for _, id in ipairs({ "ember_lance", "moon_crescent" }) do
		local w = s.makeWorld()
		local ctx = contextFor(w, id)
		local arrived = 0
		ctx.onArrive = function()
			arrived += 1
			w.step(0) -- a callback that re-enters the frame loop must not run twice
		end
		local row = s.catalog.spells[id]
		local handle = w.Spells.playSpell(id, ctx)
		w.run(row.phases[1].seconds - 0.1)
		expect(arrived == 0, id .. " not during the wind-up")
		runToEnd(w, handle, 12)
		expect(arrived == 1, id .. " arrived exactly once")
		local w2 = s.makeWorld()
		local ctx2 = contextFor(w2, id)
		local count = 0
		ctx2.onArrive = function()
			count += 1
		end
		local h2 = w2.Spells.playSpell(id, ctx2)
		w2.run(0.2)
		h2.stop()
		w2.run(8)
		expect(count == 0, id .. " no arrival after stop")
	end
end)

add("spells: an unequipped tool ends the wind-up follow but the bolt still arrives", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local tool = w.newTool(V.new(0, 5, -20))
	local arrived = 0
	local handle = w.Spells.playSpell("ember_lance", {
		from = tool,
		to = V.new(0, 5, -60),
		onArrive = function()
			arrived += 1
		end,
	})
	expect(handle.isActive(), "a tool tip works as a source")
	w.run(0.3)
	tool:Destroy()
	runToEnd(w, handle, 12)
	expect(arrived == 1, "the bolt still arrived")
	expectClean(w, "tool bolt")
end)

add(
	"spells: a held staff resolves as an anchor (Tool is a Model, but checked first) and drives light_thread/storm_thread",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local tool = w.newTool(V.new(0, 5, -20))
		expect(tool:IsA("Model") and tool:IsA("Tool"), "the fake Tool is a Model like in Roblox")
		local anchor = w.Core.resolveAnchor(tool, false)
		expect(anchor ~= nil, "a held Tool is a usable anchor")
		expect(anchor ~= nil and (anchor.position - V.new(0, 5, -22)).Magnitude < 1e-4, "at the staff tip")
		expect(
			anchor ~= nil and anchor.current ~= nil and anchor.lost ~= nil,
			"followed and with a lost check"
		)
		local target = w.newPart(V.new(10, 4, -30))
		local heal = w.Spells.playSpell("light_thread", { from = tool, target = target })
		expect(heal.isActive(), "light_thread plays from a staff")
		local storm = w.Spells.playSpell("storm_thread", {
			from = tool,
			points = { V.new(10, 6, -35), V.new(-5, 4, -45) },
			seed = 4,
		})
		expect(storm.isActive(), "storm_thread plays from a staff")
		w.run(0.3)
		w.Spells.stopAll()
		w.run(6)
		expectClean(w, "staff anchors")
	end
)

add("spells: a staff lying in the workspace is not held (Workspace is a Model too)", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local tool = w.newDroppedTool(V.new(0, 5, -20))
	expect(tool.Parent == w.workspace, "dropped directly into the workspace")
	expect(w.Core.resolveAnchor(tool, false) == nil, "a dropped Tool is no anchor")
	expect(w.Core.trackSource(tool) == nil, "a dropped Tool is no charge source")
	local held = w.newTool(V.new(0, 5, -20))
	local anchor = w.Core.resolveAnchor(held, false)
	expect(anchor ~= nil and anchor.lost ~= nil and not anchor.lost(), "a held Tool is alive")
	held.Parent = w.workspace
	expect(anchor ~= nil and anchor.lost ~= nil and anchor.lost(), "dropping it ends the follow")
end)

add("spells: followed targets that are destroyed end the effect without errors", function(s)
	local w = s.makeWorld()
	local part = w.newPart(w.Vector3.new(0, 4, -30))
	local pool = w.Spells.playSpell("dew_blessing", { target = part })
	w.run(0.5)
	part:Destroy()
	runToEnd(w, pool, 6)
	expect(not pool.isActive(), "gone with its target")
	local model = w.newModel(w.Vector3.new(0, 4, -30))
	local ward = w.Spells.playSpell("prism_ward", { target = model })
	w.run(0.5)
	model:Destroy()
	runToEnd(w, ward, 8)
	expect(not ward.isActive(), "a shield ends with its target")
	expect(w.destroyedWrites == 0 and #w.warnings == 0, "no writes after destruction, no warnings")
end)

add("spells: the budget caps one owner, protects the local player and evicts oldest first", function(s)
	local w = s.makeWorld()
	local ids = { "shard_rain", "thorn_grasp", "leaf_wall", "silver_pool" }
	local mine: { any } = {}
	for _, id in ipairs(ids) do
		table.insert(mine, w.Spells.playSpell(id, contextFor(w, id)))
		w.step(0.05)
	end
	for _, handle in ipairs(mine) do
		expect(handle.isActive(), "four effects of one owner fit (cost 19 of 24)")
	end
	-- a fifth of the same (local) owner evicts that owner's oldest
	local fifth = w.Spells.playSpell("dew_blessing", contextFor(w, "dew_blessing"))
	expect(fifth.isActive(), "the new effect runs")
	expect(not mine[1].isActive(), "the oldest of the owner was evicted")
	expect(mine[2].isActive() and mine[3].isActive() and mine[4].isActive(), "the others stay")
	w.Spells.stopAll()
	-- the local player's effects are never evicted for someone else's
	local local1: { any } = {}
	for _, id in ipairs({ "shard_rain", "thorn_grasp", "leaf_wall", "grove_bloom" }) do
		table.insert(local1, w.Spells.playSpell(id, contextFor(w, id)))
		w.step(0.05)
	end
	local remote = w.Spells.playSpell(
		"storm_thread",
		(function()
			local ctx = contextFor(w, "storm_thread")
			ctx.owner = 2
			return ctx
		end)()
	)
	expect(remote.isActive(), "a remote effect fits next to the local ones (cost 24 of 24)")
	local another = contextFor(w, "moon_crescent")
	another.owner = 3
	local third = w.Spells.playSpell("moon_crescent", another)
	expect(third.isActive(), "a cheaper remote effect is admitted by evicting the other remote owner")
	expect(not remote.isActive(), "the remote owner's effect made room")
	for _, handle in ipairs(local1) do
		expect(handle.isActive(), "no local effect was evicted for a remote owner")
	end
	local blocked = contextFor(w, "ember_lance")
	blocked.owner = 4
	third.stop()
	local rejected = w.Spells.playSpell("ember_lance", blocked)
	expect(not rejected.isActive(), "a remote request is rejected when only local effects could make room")
	for _, handle in ipairs(local1) do
		expect(handle.isActive(), "local effects survive the rejected request")
	end
	w.Spells.stopAll()
	expectClean(w, "budget test")
end)

add(
	"spells: an evicted projectile goes virtual, still arrives once and writes to nothing destroyed",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local arrived = 0
		local lance = w.Spells.playSpell("ember_lance", {
			from = V.new(0, 5, -30),
			to = V.new(0, 5, -80),
			onArrive = function()
				arrived += 1
			end,
		})
		expect(lance.isActive(), "the lance runs")
		w.run(0.3)
		local before = w.effectInstances()
		for _ = 1, 4 do
			w.Spells.playSpell("dew_blessing", { target = V.new(0, 0, -30) })
			w.step(0.02)
		end
		expect(lance.isActive(), "the evicted lance is still registered (timing only)")
		local lanceParts = 0
		for _, child in ipairs(w.folder():GetChildren()) do
			if string.sub(child.Name, 1, 5) == "Spell" and child.Name == "SpellBody" then
				lanceParts += 1
			end
		end
		expect(lanceParts == 0, "its instances are gone")
		expect(before > 0, "it had instances before")
		runToEnd(w, lance, 12)
		expect(arrived == 1, "onArrive still ran exactly once")
		expect(w.destroyedWrites == 0, "the virtual step never wrote to a destroyed part")
		w.Spells.stopAll()
		expectClean(w, "virtual bolt")
	end
)

add("spells: the virtual cap makes the oldest virtual bolt arrive early", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local cap = w.Defs.virtualCap
	local arrived = 0
	local fits = math.floor(w.Catalog.limits.maxTotalCost / w.Catalog.spells.ember_lance.budget.cost) -- 3 lances at cost 8
	local total = fits + cap + 3
	-- every owner fits one lance (cost 8) until the total limit (24) is full; each further request evicts the oldest
	-- lance, which turns virtual; beyond the cap the oldest virtual one arrives early
	for owner = 2, total + 1 do
		w.Spells.playSpell("ember_lance", {
			owner = owner,
			from = V.new(0, 5, -30),
			to = V.new(0, 5, -60),
			onArrive = function()
				arrived += 1
			end,
		})
	end
	expect(arrived == 3, "three bolts arrived early (" .. arrived .. ")")
	expect(w.Core.activeCount() <= fits + cap, "live plus virtual entries stay within bounds")
	w.run(10)
	expect(arrived == total, "every callback ran exactly once (" .. arrived .. " of " .. total .. ")")
	expectClean(w, "virtual cap")
end)

add("spells: distance-culled bolts obey the virtual cap too", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local cap = w.Defs.virtualCap
	local arrived = 0
	for index = 1, cap + 4 do
		w.Spells.playSpell("ember_lance", {
			from = V.new(0, 5, -400),
			to = V.new(0, 5, -440),
			onArrive = function()
				arrived += 1
			end,
		})
		w.step(0.01)
		expect(w.Core.activeCount() <= cap, "far bolts stay within the cap at " .. index)
	end
	expect(arrived == 4, "the four oldest arrived early (" .. arrived .. ")")
	w.run(10)
	expect(arrived == cap + 4, "every callback ran exactly once (" .. arrived .. ")")
	expectClean(w, "far cap")
end)

add("spells: one huge frame still delivers onArrive once, live and virtual", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local arrived = 0
	local function count()
		arrived += 1
	end
	w.Spells.playSpell("ember_lance", { from = V.new(0, 5, -30), to = V.new(0, 5, -70), onArrive = count })
	w.Spells.playSpell("ember_lance", { from = V.new(0, 5, -400), to = V.new(0, 5, -440), onArrive = count })
	w.SpellFx.playProjectile(V.new(0, 5, -20), V.new(0, 5, -50), "fire", count)
	w.step(0.05)
	w.step(30)
	expect(arrived == 3, "all three arrivals happened in the one frame (" .. arrived .. ")")
	w.run(10)
	expect(arrived == 3, "and never twice")
	expectClean(w, "huge frame")
end)

add(
	"spells: onArrive may stop() its own bolt or cast at the owner cap without touching destroyed parts",
	function(s)
		for _, id in ipairs({ "ember_lance", "moon_crescent" }) do
			local w = s.makeWorld()
			local handle: any = nil
			local arrived = 0
			local ctx = contextFor(w, id)
			ctx.onArrive = function()
				arrived += 1
				handle.stop()
			end
			handle = w.Spells.playSpell(id, ctx)
			w.run(12)
			expect(arrived == 1, id .. " arrived once and stopped itself")
			expectClean(w, id .. " self stop")
			-- recasting from the callback with the owner cap full evicts the bolt that is arriving
			local w2 = s.makeWorld()
			local arrived2 = 0
			local ctx2 = contextFor(w2, id)
			ctx2.onArrive = function()
				arrived2 += 1
				for _, filler in ipairs({
					"shard_rain",
					"thorn_grasp",
					"leaf_wall",
					"silver_pool",
					"dew_blessing",
				}) do
					w2.Spells.playSpell(filler, contextFor(w2, filler))
				end
			end
			w2.Spells.playSpell(id, ctx2)
			w2.run(12)
			w2.Spells.stopAll()
			expect(arrived2 == 1, id .. " arrived once while recasting")
			expectClean(w2, id .. " recast")
		end
	end
)

add("spells: stopAll of one module leaves the other, both share one folder and one connection", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	w.Spells.playSpell("shard_rain", { center = V.new(0, 0, -30) })
	w.SpellFx.playAura(V.new(5, 0, -30), 6, "storm")
	w.SpellFx.playImpact(V.new(-5, 1, -30), "moon")
	expect(w.folderCount() == 1, "one folder for both modules")
	expect(w.connections() == 1, "one connection for both modules")
	w.SpellFx.stopAll()
	expect(
		w.Core.activeCount() == 1 and w.folderCount() == 1 and w.connections() == 1,
		"the spell survives SpellFx.stopAll"
	)
	w.Spells.playSpell("silver_pool", { center = V.new(0, 0, -30) })
	w.Spells.stopAll()
	expect(w.Core.activeCount() == 0 and w.folderCount() == 0 and w.connections() == 0, "everything is gone")
	w.Spells.stopAll()
	w.SpellFx.stopAll()
	expectClean(w, "stopAll")
end)

add("spells: legacy SpellFx works for all six elements and keeps its API", function(s)
	for _, element in ipairs(s.defs.ELEMENTS) do
		local w = s.makeWorld()
		local V = w.Vector3
		local arrived = 0
		local handles = {
			w.SpellFx.playCharge(V.new(0, 5, -20), element),
			w.SpellFx.playProjectile(V.new(0, 5, -20), V.new(0, 5, -60), element, function()
				arrived += 1
			end),
			w.SpellFx.playImpact(V.new(3, 1, -30), element),
			w.SpellFx.playAura(V.new(-6, 0, -30), 7, element),
		}
		for index, handle in ipairs(handles) do
			expect(handle.isActive(), element .. " legacy effect " .. index .. " starts")
		end
		w.run(0.4)
		for _, handle in ipairs(handles) do
			handle.stop()
		end
		w.run(10)
		expect(arrived == 0 or arrived == 1, element .. " onArrive at most once")
		expectClean(w, "legacy " .. element)
	end
	local w = s.makeWorld()
	expect(
		w.SpellFx.tipPosition(w.newTool(w.Vector3.new(0, 5, 0))) ~= nil,
		"tipPosition still resolves a tool"
	)
	expect(w.SpellFx.tipPosition(5) == nil, "and refuses junk")
end)

add(
	"spells: an evicted legacy bolt keeps onArrive and a yielding callback causes no second impact",
	function(s)
		local w = s.makeWorld()
		local V = w.Vector3
		local cap = w.Defs.budgets.projectile.maxActive
		local arrived: { [number]: number } = {}
		for index = 1, cap + 1 do
			w.SpellFx.playProjectile(V.new(0, 5, -20), V.new(0, 5, -50 - index), "fire", function()
				arrived[index] = (arrived[index] or 0) + 1
			end)
			w.step(0.01)
		end
		w.run(6)
		for index = 1, cap + 1 do
			expect(
				arrived[index] == 1,
				"bolt " .. index .. " arrived exactly once (the evicted first one too)"
			)
		end
		expectClean(w, "evicted bolt")
		local second = s.makeWorld()
		local impacts = 0
		second.SpellFx.playProjectile(V.new(0, 5, -20), V.new(0, 5, -30), "frost", function()
			impacts = second.created.SpellImpact or 0
			second.step(0) -- the callback re-enters the frame loop (as a yield would let it)
			second.step(0)
		end)
		second.run(3)
		expect((second.created.SpellImpact or 0) == 1 and impacts == 1, "one impact only")
	end
)

add("spells: a long run with many starts stays bounded", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local peak = 0
	for i = 1, 120 do
		local id = s.catalog.IDS[(i % #s.catalog.IDS) + 1]
		local ctx = contextFor(w, id)
		ctx.owner = (i % 3) + 1
		w.Spells.playSpell(id, ctx)
		w.SpellFx.playImpact(V.new(0, 1, -30), "storm")
		w.run(0.1)
		peak = math.max(peak, w.effectInstances())
	end
	expect(w.Core.activeCount() < 60, "the registry stays small")
	w.Spells.stopAll()
	w.SpellFx.stopAll()
	expect(w.folderCount() == 0 and w.connections() == 0 and w.Core.activeCount() == 0, "all cleaned up")
	expect(
		w.destroyedWrites == 0 and #w.warnings == 0,
		"no stray write, no warning: " .. tostring(w.warnings[1])
	)
	expect(peak < 4000, "instances stayed bounded (" .. peak .. ")")
end)

add("anchors: a character's ground anchor sits at the soles, stable while the feet animate", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local feet =
		{ { name = "LeftFoot", dy = -2.5, height = 1 }, { name = "RightFoot", dy = -2.2, height = 1 } }
	local model = w.newModel(V.new(0, 3, -30), feet)
	local anchor = w.Core.resolveAnchor(model, true)
	expect(
		anchor ~= nil and near(anchor.position.Y, 0),
		"the lowest foot sole is the floor (root 3, lowest foot bottom 0)"
	)
	-- animate: the feet swing, the anchor must not follow them
	for _, child in ipairs(model:GetChildren()) do
		if child.Name == "LeftFoot" then
			child.Position = V.new(0, 1.4, -30)
		elseif child.Name == "RightFoot" then
			child.Position = V.new(0, 0.5, -30)
		end
	end
	expect(near(anchor.current().Y, 0), "no per-frame foot height: the offset was read once")
	model.PrimaryPart.Position = V.new(4, 3.2, -30)
	expect(near(anchor.current().Y, 0.2, 1e-4) and near(anchor.current().X, 4), "the anchor follows the root")
	local centre = w.Core.resolveAnchor(model, false)
	expect(
		centre ~= nil and near(centre.position.Y, 3.2, 1e-4),
		"a non-ground anchor stays at the root centre"
	)
end)

add("anchors: no feet fall back to the root part's bottom, one removed foot still works", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local bare = w.newModel(V.new(0, 3, -30))
	local anchor = w.Core.resolveAnchor(bare, true)
	expect(anchor ~= nil and near(anchor.position.Y, 2), "today's PrimaryPart bottom (size 2)")
	local one = w.newModel(V.new(0, 3, -30), { { name = "RightFoot", dy = -2.5, height = 1 } })
	local single = w.Core.resolveAnchor(one, true)
	expect(single ~= nil and near(single.position.Y, 0), "the remaining foot is used")
	local legs = w.newModel(V.new(0, 3, -30), { { name = "Left Leg", dy = -2, height = 2 } })
	local rig = w.Core.resolveAnchor(legs, true)
	expect(rig ~= nil and near(rig.position.Y, 0), "R6-like legs count as feet")
	local part = w.newPart(V.new(0, 4, -30))
	local bottom = w.Core.resolveAnchor(part, true)
	expect(bottom ~= nil and near(bottom.position.Y, 3.0), "a plain part keeps its bottom")
end)

add("spells: ground layers are lifted once and the set plays with feet-anchored characters", function(s)
	local w = s.makeWorld()
	local V = w.Vector3
	local feet =
		{ { name = "LeftFoot", dy = -2.5, height = 1 }, { name = "RightFoot", dy = -2.5, height = 1 } }
	for _, id in ipairs({ "rime_ring", "shard_rain", "silver_pool", "dew_blessing", "bark_mantle" }) do
		local model = w.newModel(V.new(0, 3, -30), feet)
		local ctx: { [string]: any } = { center = model, target = model }
		local handle = w.Spells.playSpell(id, ctx)
		expect(handle.isActive(), id .. " accepts a character")
		runToEnd(w, handle, 14)
		w.run(3)
		expectClean(w, id)
	end
end)

-- Particle caps (active-only upper bound: rate * longest life + bursts alive; the fake world models it, see SpellFxWorld) ----

-- Context of one spell with its largest radius.
local function maxRadiusContext(w: any, s: any, id: string): any
	local ctx = contextFor(w, id)
	local maxRadius = s.catalog.spells[id].params.maxRadius
	if maxRadius ~= nil then
		ctx.radius = maxRadius
	end
	return ctx
end

-- Plays one spell to its end (handle gone), returns the highest bound seen.
local function peakBound(w: any, handle: any, limit: number): number
	local peak = w.particleBound()
	local passed = 0
	while passed < limit do
		w.step(1 / 30)
		passed += 1 / 30
		peak = math.max(peak, w.particleBound())
		if not handle.isActive() then
			break
		end
	end
	return peak
end

add("particle caps: every spell stays within 62 x its budget cost at its largest radius", function(s)
	local per = s.catalog.limits.particlesPerCost
	expect(per == 62, "62 particles per cost point")
	expect(s.catalog.spells.ember_lance.budget.cost * per == 496, "ember_lance: 496")
	for _, reduced in ipairs({ false, true }) do
		for _, id in ipairs(s.catalog.IDS) do
			local w = s.makeWorld()
			w.gui.ReducedMotionEnabled = reduced
			local cost = s.catalog.spells[id].budget.cost
			local handle = w.Spells.playSpell(id, maxRadiusContext(w, s, id))
			local peak = peakBound(w, handle, 30)
			expect(peak <= per * cost, id .. ": " .. peak .. " particles above " .. per * cost)
			w.Spells.stopAll()
			expectClean(w, id)
		end
	end
end)

add("particle caps: all slots full at the largest radius stay within 62 x the total cost", function(s)
	local w = s.makeWorld()
	local per, total = s.catalog.limits.particlesPerCost, s.catalog.limits.maxTotalCost
	local owner = 10
	for _, id in ipairs(s.catalog.IDS) do
		owner += 1
		local ctx = maxRadiusContext(w, s, id)
		ctx.owner = owner
		w.Spells.playSpell(id, ctx)
	end
	local peak = 0
	for _ = 1, 600 do
		w.step(1 / 30)
		local used = 0
		for _, entry in ipairs(w.Core.activeEntries()) do
			if entry.group == "spell" and not entry.virtual then
				used += entry.cost
			end
		end
		expect(used <= total, "the spell cost stays within the budget (" .. used .. ")")
		peak = math.max(peak, w.particleBound())
		expect(w.particleBound() <= per * total, "bound " .. w.particleBound() .. " above " .. per * total)
	end
	expect(peak > 0, "particles were emitted")
	w.Spells.stopAll()
	expectClean(w, "all slots")
end)

-- Plays every legacy effect up to its budget (charge 2, projectile 8, impact 10, aura 3), all at once.
local function fillLegacy(w: any)
	local V = w.Vector3
	for i = 1, 3 do
		w.SpellFx.playCharge(V.new(i, 5, -20), "fire")
	end
	for i = 1, 9 do
		w.SpellFx.playProjectile(V.new(i, 5, -20), V.new(i, 5, -50), "storm", nil)
	end
	for i = 1, 11 do
		w.SpellFx.playImpact(V.new(-i, 1, -30), "frost")
	end
	for i = 1, 4 do
		w.SpellFx.playAura(V.new(i * 4, 0, -30), 14, "nature")
	end
end

add(
	"particle caps: the legacy effects together never exceed 1500 and the spells stay out of that account",
	function(s)
		expect(s.defs.maxLegacyParticles == 1500, "1500")
		local free = s.makeWorld()
		free.Defs.maxLegacyParticles = 1e9
		fillLegacy(free)
		local unbounded = 0
		for _ = 1, 150 do
			free.step(1 / 30)
			unbounded = math.max(unbounded, free.particleBound())
		end
		free.SpellFx.stopAll()
		expect(unbounded > 1500, "without the account the legacy effects exceed 1500 (" .. unbounded .. ")")
		local w = s.makeWorld()
		fillLegacy(w)
		local peak = 0
		for _ = 1, 150 do
			w.step(1 / 30)
			peak = math.max(peak, w.particleBound())
			expect(w.Core.legacyParticles() <= 1500, "the account is " .. w.Core.legacyParticles())
			expect(w.particleBound() <= 1500, "bound " .. w.particleBound())
		end
		expect(peak > 1000, "the cap leaves most of the effects (" .. peak .. ")")
		w.SpellFx.stopAll()
		expectClean(w, "legacy cap")
		local v = s.makeWorld()
		local V = v.Vector3
		v.Spells.playSpell("ember_lance", { from = V.new(0, 5, -30), to = V.new(0, 5, -70) })
		v.run(1)
		expect(v.Core.legacyParticles() == 0, "a spell entry never counts as legacy")
		v.Spells.stopAll()
		expectClean(v, "spell not legacy")
	end
)

add("particle caps: at zero legacy budget a burst is skipped, not forced to one particle", function(s)
	local w = s.makeWorld()
	w.Defs.maxLegacyParticles = 1
	w.SpellFx.playImpact(w.Vector3.new(0, 1, -30), "fire")
	local first = w.emitted
	expect(first <= 1 and w.particleBound() <= 1, "the first fits the one-particle account")
	w.SpellFx.playImpact(w.Vector3.new(5, 1, -30), "fire")
	w.SpellFx.playCharge(w.Vector3.new(0, 5, -20), "fire")
	expect(w.emitted == first, "no further burst was emitted (" .. w.emitted .. ")")
	expect(w.particleBound() <= 1, "bound " .. w.particleBound())
	w.SpellFx.stopAll()
	expectClean(w, "zero budget")
end)

return cases
