--!strict
-- Tests for src/shared/Eldoria/MoodBlend.luau (pure blend, easing, composition, write plan, late joiner).
-- Subject: { DR, WD, ZM, MB } (modules loaded by tests/run.luau).
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-9
end

local function sum(weights: { [string]: number }): number
	local total = 0
	for _, w in pairs(weights) do
		total += w
	end
	return total
end

local function zoneSet(s: any): any
	local env = s.ZM.content()
	table.insert(env.definitions, {
		id = "wet",
		displayName = "Wet",
		densityOffset = 0.2,
		hazeOffset = 2,
		glareOffset = 0,
		coverOffset = 0.1,
		cloudDensityOffset = -0.2,
		brightnessMult = 0.5,
	})
	local set, problems = s.ZM.build(s.DR, env)
	expect(set ~= nil, "zone set builds: " .. tostring(problems[1] and problems[1].message))
	return set
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "MoodBlend: " .. name, run = run })
end

add("module has no requires and no engine access", function(s)
	for _, needle in ipairs({
		"require(",
		"Instance.",
		"game:",
		"workspace",
		"task.",
		"os.clock",
		"os.time",
		"math.random",
	}) do
		expect(not string.find(s.MBSource, needle, 1, true), "MoodBlend must not contain " .. needle)
	end
end)

add("normalize makes weights sum to 1 and drops bad entries", function(s)
	local w = s.MB.normalize({ a = 2, b = 6, c = -1, d = 0, e = 0 / 0, f = math.huge })
	expect(near(sum(w), 1), "sum is 1")
	expect(near(w.a, 0.25) and near(w.b, 0.75), "proportions")
	expect(w.c == nil and w.d == nil and w.e == nil and w.f == nil, "invalid dropped")
	expect(next(s.MB.normalize({ a = 0, b = -2 })) == nil, "nothing positive -> empty")
end)

add("blendOffsets weights sum to 1 across overlapping zones", function(s)
	local set = zoneSet(s)
	local o = s.MB.blendOffsets(set.byId, { default = 1, wet = 3 }, "default")
	expect(near(o.density, 0.15) and near(o.haze, 1.5), "75% wet")
	expect(near(o.brightnessMult, 0.25 * 1 + 0.75 * 0.5), "brightness mult blends")
end)

add("blendOffsets falls back to neutral for empty, zero or unknown weights", function(s)
	local set = zoneSet(s)
	for _, weights in ipairs({ {}, { wet = 0 }, { nowhere = 1 } }) do
		local o = s.MB.blendOffsets(set.byId, weights, "default")
		expect(o.density == 0 and o.haze == 0 and o.cover == 0 and o.brightnessMult == 1, "neutral")
	end
	local o = s.MB.blendOffsets(set.byId, { wet = 1, nowhere = 5 }, "default")
	expect(near(o.density, 0.2), "unknown dropped, rest renormalised")
end)

add("blend result does not depend on table iteration order", function(s)
	local set = zoneSet(s)
	local a = s.MB.blendOffsets(set.byId, { default = 0.1, wet = 0.2 }, "default")
	local b = s.MB.blendOffsets(set.byId, { wet = 0.2, default = 0.1 }, "default")
	expect(
		a.density == b.density and a.haze == b.haze and a.brightnessMult == b.brightnessMult,
		"bit-identical"
	)
end)

add("parity: neutral zone composes exactly the old weather end values", function(s)
	local set = s.WD.build(s.DR)
	local zones = zoneSet(s)
	local neutral = s.MB.blendOffsets(zones.byId, { default = 1 }, "default")
	for _, state in ipairs(set.states) do
		local t = s.MB.compose(state, neutral)
		expect(t.density == state.density, state.id .. " density")
		expect(t.haze == state.haze and t.glare == state.glare, state.id .. " haze/glare")
		expect(t.cover == state.cover and t.cloudDensity == state.cloudDensity, state.id .. " clouds")
		expect(t.brightnessBase == state.brightness, state.id .. " brightness base")
	end
end)

add("parity: Brightness equals the old loop formula at every clock time", function(s)
	local set = s.WD.build(s.DR)
	local zones = zoneSet(s)
	local neutral = s.MB.blendOffsets(zones.byId, { default = 1 }, "default")
	for _, state in ipairs(set.states) do
		local target = s.MB.compose(state, neutral)
		for tenth = 0, 239 do
			local clock = tenth / 10
			local oldDay = math.clamp(math.sin((clock - 6) / 12 * math.pi), 0, 1)
			local old = state.brightness * (0.35 + 0.65 * oldDay)
			expect(s.MB.desired(target, clock).Lighting.Brightness == old, state.id .. " at " .. clock)
		end
	end
end)

add("compose clamps to engine ranges", function(s)
	local set = s.WD.build(s.DR)
	local t = s.MB.compose(
		set.byId.Fog,
		{ density = 1, haze = 5, glare = -5, cover = 1, cloudDensity = 1, brightnessMult = 4 }
	)
	expect(t.density == 1 and t.haze == 10 and t.glare == 0, "atmosphere clamped")
	expect(t.cover == 1 and t.cloudDensity == 1 and t.brightnessBase <= 10, "clouds/brightness clamped")
end)

add("ease: monotonic, endpoints exact, quadOut matches Quad Out", function(s)
	for _, kind in ipairs({ "linear", "quadOut", "smoothstep" }) do
		expect(s.MB.ease(kind, 0) == 0 and s.MB.ease(kind, 1) == 1, kind .. " endpoints")
		local last = 0
		for step = 1, 100 do
			local v = s.MB.ease(kind, step / 100)
			expect(v >= last, kind .. " monotonic at " .. step)
			last = v
		end
	end
	expect(near(s.MB.ease("quadOut", 0.5), 0.75), "Quad Out at half time")
	expect(s.MB.ease("quadOut", -3) == 0 and s.MB.ease("quadOut", 7) == 1, "clamped")
end)

add("progress uses the server clock and tolerates bad input", function(s)
	expect(s.MB.progress(100, 100, 10) == 0, "start")
	expect(s.MB.progress(100, 105, 10) == 0.5, "half")
	expect(s.MB.progress(100, 500, 10) == 1, "long done")
	expect(s.MB.progress(100, 90, 10) == 0, "clock behind start")
	expect(s.MB.progress(nil, 5, 10) == 1 and s.MB.progress(100, 105, 0) == 1, "bad inputs finish")
end)

add("transition: Atmosphere/Clouds ease, brightness base steps instantly, end equals target", function(s)
	local set = s.WD.build(s.DR)
	local zones = zoneSet(s)
	local neutral = s.MB.blendOffsets(zones.byId, { default = 1 }, "default")
	local from = s.MB.compose(set.byId.Clear, neutral)
	local to = s.MB.compose(set.byId.Storm, neutral)
	local start = s.MB.transition(from, to, 0)
	expect(start.density == from.density and start.cover == from.cover, "starts at from")
	expect(start.brightnessBase == to.brightnessBase, "brightness steps at once")
	local mid = s.MB.transition(from, to, s.MB.ease("quadOut", 0.5))
	expect(near(mid.density, 0.35 + (0.62 - 0.35) * 0.75), "mid density")
	local done = s.MB.transition(from, to, 1)
	expect(
		done.density == to.density and done.haze == to.haze and done.cloudDensity == to.cloudDensity,
		"end values equal"
	)
end)

add("plan: no writes when nothing changed, only changed properties otherwise", function(s)
	local set = s.WD.build(s.DR)
	local zones = zoneSet(s)
	local neutral = s.MB.blendOffsets(zones.byId, { default = 1 }, "default")
	local desired = s.MB.desired(s.MB.compose(set.byId.Rain, neutral), 12)
	local first = s.MB.plan(nil, desired)
	expect(#first == 6, "everything unknown -> six writes")
	local current = {
		Atmosphere = {
			Density = desired.Atmosphere.Density,
			Haze = desired.Atmosphere.Haze,
			Glare = desired.Atmosphere.Glare,
		},
		Clouds = { Cover = desired.Clouds.Cover, Density = desired.Clouds.Density },
		Lighting = { Brightness = desired.Lighting.Brightness },
	}
	expect(#s.MB.plan(current, desired) == 0, "unchanged -> zero writes")
	current.Atmosphere.Density += 5e-5
	expect(#s.MB.plan(current, desired) == 0, "below epsilon -> zero writes")
	current.Clouds.Cover += 0.1
	local writes = s.MB.plan(current, desired)
	expect(
		#writes == 1 and writes[1].class == "Clouds" and writes[1].property == "Cover",
		"one changed property"
	)
	expect(writes[1].value == desired.Clouds.Cover, "write carries the desired value")
end)

add("resolveState reconstructs a late joiner from attribute values", function(s)
	local set = s.WD.build(s.DR)
	local r = s.MB.resolveState(
		{ state = "Storm", prev = "Rain", seq = 7, start = 1000, duration = 10 },
		set.byId,
		"Clear",
		10,
		1004
	)
	expect(
		r.state == "Storm" and r.prev == "Rain" and r.seq == 7 and r.start == 1000 and r.duration == 10,
		"fields"
	)
	expect(s.MB.progress(r.start, 1004, r.duration) == 0.4, "mid-transition progress for the joiner")
	local late = s.MB.resolveState(
		{ state = "Fog", prev = "Clear", seq = 2, start = 1000, duration = 10 },
		set.byId,
		"Clear",
		10,
		5000
	)
	expect(s.MB.progress(late.start, 5000, late.duration) == 1, "old transition is finished: no replay")
end)

add("resolveState falls back safely for missing or malformed attributes", function(s)
	local set = s.WD.build(s.DR)
	local r = s.MB.resolveState({}, set.byId, "Clear", 10, 50)
	expect(r.state == "Clear" and r.prev == "Clear" and r.seq == 0, "defaults")
	expect(s.MB.progress(r.start, 50, r.duration) == 1, "no start -> finished")
	local bad = s.MB.resolveState(
		{ state = "Blizzard", prev = 5, seq = -2, start = 0 / 0, duration = -1 },
		set.byId,
		"Clear",
		10,
		50
	)
	expect(
		bad.state == "Clear" and bad.prev == "Clear" and bad.seq == 0 and bad.duration == 10,
		"bad values replaced"
	)
	local none = s.MB.resolveState(nil, set.byId, "Clear", 10, 50)
	expect(none.state == "Clear", "nil raw table tolerated")
	local prevOnly =
		s.MB.resolveState({ state = "Rain", prev = "Blizzard", seq = 3.7 }, set.byId, "Clear", 10, 50)
	expect(prevOnly.prev == "Rain" and prevOnly.seq == 3, "unknown prev -> state; seq floored")
end)

return cases
