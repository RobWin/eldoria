--!strict
-- Tests for the region mood of the combined place "four": RealmRegions (weights, dominant, borders, bounds),
-- the region mood rows and grade blend, the region sky mapping and the RegionGrade applier lifecycle.
-- Subject: { DR, WD, ZM, MB, SK, RR, RG, NavRealmData, WeatherClientSources, read } (tests/run.luau).
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 1e-9)
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "region mood " .. name, run = run })
end

local REGIONS = { "humans", "elves", "dwarves", "orcs" }

local function sum(weights: any): number
	local total = 0
	for _, region in ipairs(REGIONS) do
		total += weights[region]
	end
	return total
end

-- ---------------------------------------------------------------------------------------------------------
-- RealmRegions
-- ---------------------------------------------------------------------------------------------------------

add("weights sum to 1 and are never all zero over a grid, also outside the map", function(s)
	for x = -9000, 9000, 750 do
		for z = -9000, 9000, 750 do
			local w = s.RR.weights(x, z)
			expect(near(sum(w), 1, 1e-9), "sum at " .. x .. "," .. z)
			for _, region in ipairs(REGIONS) do
				expect(w[region] >= 0 and w[region] <= 1, region .. " in range at " .. x .. "," .. z)
			end
		end
	end
end)

add("a point deep in each realm is fully that realm", function(s)
	local deep = {
		humans = { 0, 2000 },
		elves = { -6500, 3000 },
		dwarves = { 0, -7000 },
		orcs = { 6000, 3000 },
	}
	for region: string, point in pairs(deep) do
		local w = s.RR.weights(point[1], point[2])
		expect(near(w[region], 1, 1e-9), region .. " weight is 1")
		expect(s.RR.dominant(point[1], point[2], nil) == region, region .. " dominant")
		expect(s.RR.contains(region, point[1], point[2]), region .. " contains its deep point")
	end
end)

add("the four castle POIs of NavRealmData four map to their own realm", function(s)
	local expected = {
		castle_crownkeep = "humans",
		castle_lumenhold = "elves",
		castle_eisenherz = "dwarves",
		castle_schwarzhauer = "orcs",
	}
	local seen = 0
	for _, poi in ipairs(s.NavRealmData.realms.four.pois) do
		local region = expected[poi.id]
		if region ~= nil then
			seen += 1
			expect(s.RR.dominant(poi.x, poi.z, nil) == region, poi.id .. " dominant is " .. region)
			expect(s.RR.contains(region, poi.x, poi.z), poi.id .. " lies inside " .. region)
			expect(s.RR.weights(poi.x, poi.z)[region] > 0.9, poi.id .. " is almost fully " .. region)
		end
	end
	expect(seen == 4, "all four castles found")
end)

add("border blend is linear over 500 studs and symmetric", function(s)
	-- The humans/dwarves border near x = -500 is the segment (-2200,-3500)-(1200,-4200); use the flat orc/dwarf
	-- edge at the east side instead: (4200,-3600)-(8000,-4300), probed at x = 6100 (y = -3950).
	local x = 6100
	local borderZ = -3600 + (x - 4200) * (-4300 + 3600) / (8000 - 4200)
	local slope = math.sqrt(1 + ((-700 / 3800) ^ 2)) -- z offset -> perpendicular distance factor
	local onBorder = s.RR.weights(x, borderZ)
	expect(near(onBorder.orcs, 0.5, 1e-6) and near(onBorder.dwarves, 0.5, 1e-6), "even on the border")
	local inside = s.RR.weights(x, borderZ + 250 * slope)
	expect(near(inside.orcs, 0.75, 1e-3) and near(inside.dwarves, 0.25, 1e-3), "250 studs in: 0.75 / 0.25")
	local edge = s.RR.weights(x, borderZ + 500 * slope + 1)
	expect(near(edge.orcs, 1, 1e-3) and near(edge.dwarves, 0, 1e-3), "500 studs in: pure")
	local across = s.RR.weights(x, borderZ - 250 * slope)
	expect(near(across.dwarves, 0.75, 1e-3), "250 studs across: dwarves 0.75")
end)

add("positions outside the map are clamped to the edge; bad numbers stay valid", function(s)
	local edge = s.RR.weights(8000, 8000)
	local out = s.RR.weights(90000, 123456)
	for _, region in ipairs(REGIONS) do
		expect(near(edge[region], out[region]), region .. " equals the edge value")
	end
	expect(near(s.RR.weights(-1e9, -1e9).dwarves, 1), "far north-west is dwarves")
	for _, bad in ipairs({ 0 / 0, math.huge, -math.huge }) do
		expect(near(sum(s.RR.weights(bad, bad)), 1), "non-finite input keeps weights valid")
	end
	expect(s.RR.dominant(0 / 0, 0 / 0, nil) == s.RR.dominant(0, 0, nil), "non-finite is the map centre")
end)

add("dominant keeps the previous region until another leads by the hysteresis margin", function(s)
	local x = 6100
	local borderZ = -3600 + (x - 4200) * (-4300 + 3600) / (8000 - 4200)
	-- Just inside orcs (weight ~0.52 vs 0.48): within the margin, the previous dwarves stays.
	expect(s.RR.dominant(x, borderZ + 20, "dwarves") == "dwarves", "within margin: previous stays")
	expect(s.RR.dominant(x, borderZ + 20, nil) == "orcs", "without previous: plain maximum")
	expect(s.RR.dominant(x, borderZ + 20, "orcs") == "orcs", "no flip back")
	-- Far enough inside: the margin is beaten.
	expect(s.RR.dominant(x, borderZ + 200, "dwarves") == "orcs", "beyond margin: switches")
	expect(s.RR.dominant(x, borderZ + 200, "not-a-region") == "orcs", "unknown previous is ignored")
end)

-- ---------------------------------------------------------------------------------------------------------
-- Mood rows and grade
-- ---------------------------------------------------------------------------------------------------------

add("region mood rows build, differ from each other and keep every weather state in range", function(s)
	local zones, problems = s.ZM.build(s.DR)
	expect(zones ~= nil, "zone set builds: " .. tostring(problems[1] and problems[1].message))
	local set: any = zones
	local weather: any = s.WD.build(s.DR)
	local seenDensity: { [number]: boolean } = {}
	for _, region in ipairs(REGIONS) do
		local id = s.ZM.REGION_MOODS[region]
		expect(id ~= nil and set.byId[id] ~= nil, region .. " has a mood row")
		local offsets = s.MB.blendOffsets(set.byId, { [id] = 1 }, "default")
		seenDensity[offsets.brightnessMult] = true
		for _, state in ipairs(weather.states) do
			local t = s.MB.compose(state, offsets)
			expect(
				t.density >= 0 and t.density <= 1 and t.haze >= 0 and t.haze <= 10,
				region .. " atmosphere"
			)
			expect(
				t.cover >= 0 and t.cover <= 1 and t.cloudDensity >= 0 and t.cloudDensity <= 1,
				region .. " clouds"
			)
			expect(t.brightnessBase >= 0.5 * state.brightness, region .. " stays playable in " .. state.id)
			if state.id == "Clear" then
				expect(t.density <= 0.25 + 1e-9, region .. " Clear density keeps the backdrop visible")
			end
		end
	end
	expect(
		next(seenDensity) ~= nil
			and set.byId.region_orcs.brightnessMult < set.byId.region_elves.brightnessMult,
		"orcs darker"
	)
	expect(set.byId.region_dwarves.coverOffset > set.byId.region_humans.coverOffset, "dwarves more cover")
	expect(set.byId.region_orcs.hazeOffset > set.byId.region_elves.hazeOffset, "orcs hazier than elves")
end)

add("grade fields are optional with neutral defaults and validated", function(s)
	local zones: any = s.ZM.build(s.DR)
	local neutral = s.ZM.gradeOf(zones.byId.default)
	expect(neutral.tintR == 1 and neutral.tintG == 1 and neutral.tintB == 1, "neutral tint")
	expect(neutral.saturation == 0 and neutral.contrast == 0, "neutral saturation and contrast")
	local greenvale = s.ZM.gradeOf(zones.byId.greenvale)
	expect(greenvale.tintR == 1 and greenvale.saturation == 0, "existing rows stay neutral")
	local orcs = s.ZM.gradeOf(zones.byId.region_orcs)
	expect(orcs.saturation < 0 and orcs.tintB < orcs.tintR, "orc grade is desaturated and warm")
	local env = s.ZM.content()
	env.definitions[1].saturation = 2
	local set, problems = s.ZM.build(s.DR, env)
	expect(set == nil and #problems > 0, "out-of-range saturation is rejected")
	env = s.ZM.content()
	env.definitions[1].tintR = "red"
	set = s.ZM.build(s.DR, env)
	expect(set == nil, "non-number tint is rejected")
end)

add("blendGrade weights the grades, falls back to neutral and renormalises", function(s)
	local zones: any = s.ZM.build(s.DR)
	local function blend(weights: any): any
		return s.MB.blendGrade(zones.byId, weights, "default", s.ZM.gradeOf)
	end
	local half = blend({ region_orcs = 1, region_elves = 1 })
	local orcs, elves = s.ZM.gradeOf(zones.byId.region_orcs), s.ZM.gradeOf(zones.byId.region_elves)
	expect(near(half.saturation, (orcs.saturation + elves.saturation) / 2), "even saturation blend")
	expect(near(half.tintG, (orcs.tintG + elves.tintG) / 2), "even tint blend")
	local pure = blend({ region_dwarves = 3 })
	expect(near(pure.contrast, s.ZM.gradeOf(zones.byId.region_dwarves).contrast), "weights are normalised")
	local none = blend({})
	expect(none.tintR == 1 and none.saturation == 0 and none.contrast == 0, "no weights: neutral")
	local unknown = blend({ nope = 1 })
	expect(unknown.tintB == 1, "unknown ids dropped: neutral")
	local mixed = blend({ nope = 5, region_orcs = 1 })
	expect(near(mixed.saturation, orcs.saturation), "unknown ids dropped, the rest renormalised")
end)

add("moodWeights maps region weights to mood ids", function(s)
	local mapped = s.ZM.moodWeights({ humans = 0.25, elves = 0.75, dwarves = 0, orcs = 0, other = 1 })
	expect(near(mapped.region_humans, 0.25) and near(mapped.region_elves, 0.75), "mapped")
	expect(mapped.region_dwarves == nil and mapped.other == nil, "zero and unknown dropped")
	expect(next(s.ZM.moodWeights(nil)) == nil, "bad input gives nothing")
end)

-- ---------------------------------------------------------------------------------------------------------
-- Region skies
-- ---------------------------------------------------------------------------------------------------------

add("region sky table validates against the sky ids", function(s)
	local set: any = s.SK.build(s.DR)
	expect(set ~= nil, "sky set builds")
	for _, region in ipairs(REGIONS) do
		expect(set.regionSkies[region] ~= nil, region .. " has a row")
	end
	local table1 = s.SK.regionSkies()
	table1.elves.sky = "Nope"
	local bad, problems = s.SK.build(s.DR, nil, nil, table1)
	expect(bad == nil and problems[1].code == "unknown-sky", "unknown sky id rejected")
	table1 = s.SK.regionSkies()
	table1.orcs.rain = "Epoch"
	bad, problems = s.SK.build(s.DR, nil, nil, table1)
	expect(bad == nil and problems[1].code == "unpooled-sky", "unpooled sky rejected")
	table1 = s.SK.regionSkies()
	table1.dwarves = nil
	bad, problems = s.SK.build(s.DR, nil, nil, table1)
	expect(bad == nil and problems[1].code == "missing-region-sky", "missing row rejected")
	table1 = s.SK.regionSkies()
	table1.sea = {}
	bad = s.SK.build(s.DR, nil, nil, table1)
	expect(bad == nil, "unknown region rejected")
end)

add("skyFor: humans unchanged, elves Sunset, dwarves Morning, orcs Gloomy, rain rules", function(s)
	local set: any = s.SK.build(s.DR)
	local rain = s.SK.rainSky(set, s.SK.DEFAULT_POOL)
	expect(rain == "Gloomy", "the default pool rain sky is Gloomy")
	for _, base in ipairs({ "Morning", "Original", "Sunset" }) do
		expect(s.SK.skyFor(set, "humans", base) == base, "humans keep " .. base)
		expect(s.SK.skyFor(set, "elves", base) == "Sunset", "elves Sunset over " .. base)
		expect(s.SK.skyFor(set, "dwarves", base) == "Morning", "dwarves Morning over " .. base)
		expect(s.SK.skyFor(set, "orcs", base) == "Gloomy", "orcs Gloomy over " .. base)
	end
	expect(s.SK.skyFor(set, "humans", rain) == rain, "humans in rain")
	expect(s.SK.skyFor(set, "elves", rain) == rain, "elves in rain keep the rain sky")
	expect(s.SK.skyFor(set, "dwarves", rain) == "Gloomy", "dwarves rain -> Gloomy")
	expect(s.SK.skyFor(set, "orcs", rain) == "Gloomy", "orcs rain -> Gloomy")
	expect(s.SK.skyFor(set, "unknown", "Morning") == "Morning", "unknown region keeps the server sky")
	expect(s.SK.skyFor(set, nil, nil) == nil, "nothing stays nothing")
end)

-- ---------------------------------------------------------------------------------------------------------
-- RegionGrade applier
-- ---------------------------------------------------------------------------------------------------------

local function newRig(s: any)
	local zones: any = s.ZM.build(s.DR)
	local rig: any = {
		created = 0,
		destroyed = 0,
		disconnects = 0,
		applied = {},
		enabled = {},
		step = nil,
		submerged = false,
		weights = { region_humans = 1 },
		warns = {},
		createFails = false,
	}
	rig.deps = {
		MoodBlend = s.MB,
		zones = zones,
		defaultId = "default",
		gradeOf = s.ZM.gradeOf,
		weights = function()
			return rig.weights
		end,
		isSubmerged = function()
			return rig.submerged
		end,
		create = function()
			if rig.createFails then
				error("no lighting")
			end
			rig.created += 1
			return {
				apply = function(grade: any)
					table.insert(rig.applied, table.clone(grade))
				end,
				setEnabled = function(value: boolean)
					table.insert(rig.enabled, value)
				end,
				destroy = function()
					rig.destroyed += 1
				end,
			}
		end,
		connectStep = function(fn: (number) -> ())
			rig.step = fn
			return function()
				rig.disconnects += 1
				rig.step = nil
			end
		end,
		warn = function(message: string)
			table.insert(rig.warns, message)
		end,
	}
	return rig
end

add("applier creates one effect on start, writes at 10 Hz and the first write is the target", function(s)
	local rig = newRig(s)
	expect(rig.created == 0, "nothing before start")
	local applier = s.RG.start(rig.deps)
	expect(rig.created == 1, "one effect created")
	rig.step(0.016)
	expect(#rig.applied == 1, "first frame writes at once")
	local target = s.ZM.gradeOf(rig.deps.zones.byId.region_humans)
	expect(near(rig.applied[1].tintG, target.tintG), "first write equals the target (no ramp from nothing)")
	for _ = 1, 6 do
		rig.step(0.016) -- 0.096 s in total: below the interval
	end
	expect(#rig.applied == 1, "no write below 0.1 s")
	rig.step(0.016)
	expect(#rig.applied == 2, "next write after 0.1 s")
	applier:stop()
end)

add("applier eases toward a new target without jumping", function(s)
	local rig = newRig(s)
	local applier = s.RG.start(rig.deps)
	rig.step(0.1)
	rig.weights = { region_orcs = 1 }
	rig.step(0.1)
	local humans = s.ZM.gradeOf(rig.deps.zones.byId.region_humans)
	local orcs = s.ZM.gradeOf(rig.deps.zones.byId.region_orcs)
	local first = rig.applied[#rig.applied]
	expect(
		first.saturation < humans.saturation and first.saturation > orcs.saturation,
		"partway after one tick"
	)
	for _ = 1, 200 do
		rig.step(0.1)
	end
	expect(near(rig.applied[#rig.applied].saturation, orcs.saturation, 1e-4), "converges to the target")
	expect(near((applier:grade() :: any).contrast, orcs.contrast, 1e-4), "grade() reports the current grade")
	applier:stop()
end)

add("applier disables its effect while submerged, writes nothing then, and re-enables", function(s)
	local rig = newRig(s)
	local applier = s.RG.start(rig.deps)
	rig.step(0.1)
	expect(rig.enabled[#rig.enabled] == true, "enabled while dry")
	rig.submerged = true
	local before = #rig.applied
	rig.step(0.1)
	expect(rig.enabled[#rig.enabled] == false, "disabled while submerged")
	rig.step(0.1)
	expect(#rig.applied == before, "no grade writes while submerged")
	local flips = #rig.enabled
	rig.step(0.1)
	expect(#rig.enabled == flips, "enabled flag only written on change")
	rig.submerged = false
	rig.step(0.1)
	expect(rig.enabled[#rig.enabled] == true, "re-enabled when dry")
	expect(#rig.applied == before + 1, "writes resume")
	applier:stop()
end)

add("applier stop disconnects, destroys the effect once and stops writing", function(s)
	local rig = newRig(s)
	local applier = s.RG.start(rig.deps)
	rig.step(0.1)
	applier:stop()
	expect(rig.disconnects == 1 and rig.destroyed == 1 and rig.step == nil, "disconnected and destroyed")
	applier:stop()
	expect(rig.disconnects == 1 and rig.destroyed == 1, "stop is idempotent")
end)

add("applier survives a failing create and a failing weight source", function(s)
	local rig = newRig(s)
	rig.createFails = true
	local applier = s.RG.start(rig.deps)
	rig.step(0.1)
	expect(#rig.applied == 0 and #rig.warns >= 1, "no effect: nothing written, one warning")
	applier:stop()
	expect(rig.disconnects == 1 and rig.destroyed == 0, "stop still disconnects")
	local second = newRig(s)
	second.deps.weights = function()
		error("boom")
	end
	local again = s.RG.start(second.deps)
	second.step(0.1)
	expect(#second.warns == 1, "an update error is reported, not thrown")
	again:stop()
end)

add("source: the root gates on the place key four and nothing is created elsewhere", function(s)
	local root = s.WeatherClientSources.WeatherApplierRoot
	expect(string.find(root, 'PlaceConfig.realmOf(game.PlaceId) == "four"', 1, true) ~= nil, "gate on four")
	local gradeAt = string.find(root, "RegionGrade.start", 1, true)
	local gateAt = string.find(root, "if isFour then\n\tlocal ok, result = pcall", 1, true)
	expect(
		gradeAt ~= nil and gateAt ~= nil and gateAt < gradeAt,
		"RegionGrade.start only inside the isFour branch"
	)
	expect(
		string.find(root, "ZoneMoodDefs.moodWeights", 1, true) ~= nil,
		"zone weights come from the regions"
	)
	expect(string.find(root, "SkyDefs.skyFor", 1, true) ~= nil, "sky comes from the regions")
	expect(string.find(root, "{ default = 1 }", 1, true) ~= nil, "other places keep the neutral mood")
	local grade = s.read("src/client/RegionGrade.luau")
	for _, needle in ipairs({ "require(", "Instance.", "game:", "workspace" }) do
		expect(string.find(grade, needle, 1, true) == nil, "RegionGrade must not contain " .. needle)
	end
end)

return cases
