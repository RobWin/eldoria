--!strict
-- Tests for src/shared/Eldoria/WeatherDefs.luau and ZoneMoodDefs.luau (pure content + validation).
-- Subject: { DR, WD, ZM, MB } (modules loaded by tests/run.luau).
type Case = { name: string, run: (any) -> () }

-- The former EldoriaDayNight table, copied verbatim: the parity oracle.
local OLD = {
	{
		Id = "Clear",
		Weight = 40,
		Density = 0.35,
		Haze = 1.5,
		Glare = 0.2,
		Cover = 0.35,
		CloudDensity = 0.6,
		Brightness = 2.5,
	},
	{
		Id = "Cloudy",
		Weight = 25,
		Density = 0.45,
		Haze = 2.5,
		Glare = 0,
		Cover = 0.75,
		CloudDensity = 0.8,
		Brightness = 2.0,
	},
	{
		Id = "Rain",
		Weight = 20,
		Density = 0.50,
		Haze = 3.5,
		Glare = 0,
		Cover = 0.90,
		CloudDensity = 1.0,
		Brightness = 1.6,
	},
	{
		Id = "Storm",
		Weight = 10,
		Density = 0.62,
		Haze = 4.5,
		Glare = 0,
		Cover = 1.00,
		CloudDensity = 1.0,
		Brightness = 1.2,
	},
	{
		Id = "Fog",
		Weight = 5,
		Density = 0.72,
		Haze = 9.0,
		Glare = 0,
		Cover = 0.60,
		CloudDensity = 0.7,
		Brightness = 2.2,
	},
}

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local function hasCode(problems: { any }, code: string, field: string?): boolean
	for _, p in ipairs(problems) do
		if p.code == code and (field == nil or p.field == field) then
			return true
		end
	end
	return false
end

local function mutated(WD: any, change: (any) -> ()): any
	local envelope = WD.content()
	change(envelope.definitions)
	return envelope
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "WeatherDefs: " .. name, run = run })
end

add("shipped content validates with the five states in the old order", function(s)
	local set, problems = s.WD.build(s.DR)
	expect(set ~= nil, "build failed: " .. tostring(problems[1] and problems[1].message))
	expect(#set.states == 5, "five states")
	for index, old in ipairs(OLD) do
		expect(set.states[index].id == old.Id, "order " .. index)
	end
	expect(set.totalWeight == 100, "weights sum to 100, got " .. tostring(set.totalWeight))
end)

add("state values equal the old table field for field", function(s)
	local set = s.WD.build(s.DR)
	for _, old in ipairs(OLD) do
		local state = set.byId[old.Id]
		expect(state.weight == old.Weight, old.Id .. " weight")
		expect(state.density == old.Density, old.Id .. " density")
		expect(state.haze == old.Haze, old.Id .. " haze")
		expect(state.glare == old.Glare, old.Id .. " glare")
		expect(state.cover == old.Cover, old.Id .. " cover")
		expect(state.cloudDensity == old.CloudDensity, old.Id .. " cloudDensity")
		expect(state.brightness == old.Brightness, old.Id .. " brightness")
	end
end)

add("precipitation rates equal the old RATES table", function(s)
	local set = s.WD.build(s.DR)
	expect(set.byId.Rain.precipitationRate == 350, "rain 350")
	expect(set.byId.Storm.precipitationRate == 700, "storm 700")
	expect(set.byId.Clear.precipitationRate == 0 and set.byId.Fog.precipitationRate == 0, "dry states 0")
end)

add("validator rejects out-of-range density, cover and haze", function(s)
	local cases2: { { field: string, value: number } } = {
		{ field = "density", value = 1.5 },
		{ field = "cover", value = -0.1 },
		{ field = "haze", value = 11 },
		{ field = "cloudDensity", value = 2 },
		{ field = "brightness", value = -1 },
	}
	for _, entry in ipairs(cases2) do
		local set, problems = s.WD.build(
			s.DR,
			mutated(s.WD, function(defs)
				defs[1][entry.field] = entry.value
			end)
		)
		expect(set == nil, entry.field .. " must be rejected")
		expect(hasCode(problems, "out-of-range", entry.field), entry.field .. " out-of-range problem")
	end
end)

add("validator rejects NaN, duplicate ids and missing fields", function(s)
	local set, problems = s.WD.build(
		s.DR,
		mutated(s.WD, function(defs)
			defs[2].id = "Clear"
		end)
	)
	expect(set == nil and hasCode(problems, "duplicate-id"), "duplicate id")
	set, problems = s.WD.build(
		s.DR,
		mutated(s.WD, function(defs)
			defs[1].density = 0 / 0
		end)
	)
	expect(set == nil and hasCode(problems, "non-finite"), "NaN rejected")
	set, problems = s.WD.build(
		s.DR,
		mutated(s.WD, function(defs)
			defs[1].weight = nil
		end)
	)
	expect(set == nil and hasCode(problems, "missing-required", "weight"), "missing weight")
end)

add("validator rejects zero total weight and a missing default", function(s)
	local set, problems = s.WD.build(
		s.DR,
		mutated(s.WD, function(defs)
			for _, def in ipairs(defs) do
				def.weight = 0
			end
		end)
	)
	expect(set == nil and hasCode(problems, "zero-total-weight"), "zero total weight")
	set, problems = s.WD.build(
		s.DR,
		mutated(s.WD, function(defs)
			table.remove(defs, 1)
		end)
	)
	expect(set == nil and hasCode(problems, "missing-default"), "missing Clear")
end)

add("pick follows weights with a fake roll, including 0 and the maximum", function(s)
	local set = s.WD.build(s.DR)
	local function id(exclude: string?, roll: number): string
		return s.WD.pick(set, exclude, roll).id
	end
	expect(id(nil, 0) == "Clear", "roll 0 -> first")
	expect(id(nil, 0.39) == "Clear", "0.39*100=39 < 40")
	expect(id(nil, 0.40) == "Cloudy", "boundary 40 -> Cloudy")
	expect(id(nil, 0.65) == "Rain", "65 -> Rain")
	expect(id(nil, 0.85) == "Storm", "85 -> Storm")
	expect(id(nil, 0.95) == "Fog", "95 -> Fog")
	expect(id(nil, 1) == "Fog", "roll == total -> last, never nil")
	expect(id(nil, 5) == "Fog" and id(nil, -3) == "Clear", "out-of-range rolls are clamped")
end)

add("pick excludes the current state and renormalises", function(s)
	local set = s.WD.build(s.DR)
	for step = 0, 20 do
		local roll = step / 20
		expect(s.WD.pick(set, "Clear", roll).id ~= "Clear", "never Clear at " .. roll)
	end
	-- without Clear the total is 60: 0 -> Cloudy (25), 0.5 -> 30 -> Rain, 1 -> Fog
	expect(s.WD.pick(set, "Clear", 0).id == "Cloudy", "first remaining")
	expect(s.WD.pick(set, "Clear", 0.5).id == "Rain", "middle")
	expect(s.WD.pick(set, "Clear", 1).id == "Fog", "last remaining")
end)

add("pick falls back to the only state when exclusion leaves nothing", function(s)
	local envelope = s.WD.content()
	envelope.definitions = { envelope.definitions[1] }
	local set = s.WD.build(s.DR, envelope)
	expect(set ~= nil, "single state set builds")
	expect(s.WD.pick(set, "Clear", 0.5).id == "Clear", "returns the current state")
end)

add("a weighted sequence from a fixed fake RNG is deterministic and never repeats", function(s)
	local set = s.WD.build(s.DR)
	local function run(): { string }
		local rolls = { 0.1, 0.5, 0.9, 0.3, 0.7, 0.99, 0.0, 0.42 }
		local out, current = {}, "Clear"
		for _, roll in ipairs(rolls) do
			current = s.WD.pick(set, current, roll).id
			table.insert(out, current)
		end
		return out
	end
	local a, b = run(), run()
	for index = 1, #a do
		expect(a[index] == b[index], "same sequence")
		expect(a[index] ~= (a[index - 1] or "Clear"), "no immediate repeat")
	end
end)

add("nextDelay stays within 150..300 for rolls 0 and 1", function(s)
	expect(s.WD.nextDelay(0) == 150, "min")
	expect(s.WD.nextDelay(1) == 300, "max")
	expect(s.WD.nextDelay(0.5) >= 150 and s.WD.nextDelay(0.5) <= 300, "mid")
end)

add("registry output is frozen", function(s)
	local set = s.WD.build(s.DR)
	local ok = pcall(function()
		(set.byId.Clear :: any).weight = 1
	end)
	expect(not ok, "state definitions are read-only")
end)

local function addZone(name: string, run: (any) -> ())
	table.insert(cases, { name = "ZoneMoodDefs: " .. name, run = run })
end

addZone("shipped content validates and has a neutral default", function(s)
	local set, problems = s.ZM.build(s.DR)
	expect(set ~= nil, "build failed: " .. tostring(problems[1] and problems[1].message))
	local mood = set.byId.default
	expect(mood.densityOffset == 0 and mood.hazeOffset == 0 and mood.glareOffset == 0, "neutral atmosphere")
	expect(
		mood.coverOffset == 0 and mood.cloudDensityOffset == 0 and mood.brightnessMult == 1,
		"neutral clouds"
	)
end)

addZone("greenvale is defined, distinct from neutral and keeps every composed value in range", function(s)
	local zones = s.ZM.build(s.DR)
	local weather = s.WD.build(s.DR)
	expect(zones.byId.greenvale ~= nil and zones.byId.greenvale.densityOffset ~= 0, "greenvale present")
	local offsets = s.MB.blendOffsets(zones.byId, { greenvale = 1 }, "default")
	for _, state in ipairs(weather.states) do
		local t = s.MB.compose(state, offsets)
		expect(
			t.density >= 0 and t.density <= 1 and t.haze >= 0 and t.haze <= 10,
			state.id .. " atmosphere in range"
		)
		expect(t.cover >= 0 and t.cloudDensity <= 1 and t.cloudDensity >= 0, state.id .. " clouds in range")
	end
	local neutral = s.MB.blendOffsets(zones.byId, { default = 1 }, "default")
	expect(
		s.MB.compose(weather.byId.Clear, neutral).density == 0.35,
		"neutral zone still equals the old Clear value"
	)
end)

addZone("rejects out-of-range offsets, duplicates and a missing default", function(s)
	local env = s.ZM.content()
	env.definitions[1].densityOffset = 2
	local set, problems = s.ZM.build(s.DR, env)
	expect(set == nil and hasCode(problems, "out-of-range", "densityOffset"), "offset range")
	env = s.ZM.content()
	table.insert(env.definitions, table.clone(env.definitions[1]))
	set, problems = s.ZM.build(s.DR, env)
	expect(set == nil and hasCode(problems, "duplicate-id"), "duplicate")
	env = s.ZM.content()
	env.definitions[1].id = "other"
	set, problems = s.ZM.build(s.DR, env)
	expect(set == nil and hasCode(problems, "missing-default"), "missing default")
end)

return cases
