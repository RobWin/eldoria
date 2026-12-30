--!strict
-- Tests for the region atmosphere of the combined place "four": AtmosphereDefs (content, budget, blend) and the
-- RegionAtmosphere controller with fakes, plus source guards. Subject: { AD, RA, RR, read } (tests/run.luau).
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
	table.insert(cases, { name = "region atmosphere " .. name, run = run })
end

add("content is valid, uses only the three built-in sprites and fits the budget", function(s)
	local problems = s.AD.validate()
	expect(#problems == 0, "valid: " .. tostring(problems[1]))
	expect(s.AD.PARTICLES_MAX + s.AD.LEAVES_MAX <= 400, "at most 400 alive")
	local allowed = { fire_main = true, smoke_main = true, sparkles_main = true }
	for _, path in pairs(s.AD.textures) do
		local name = string.match(path, "^rbxasset://textures/particles/([%w_]+)%.dds$")
		expect(name ~= nil and allowed[name] == true, "texture " .. path)
	end
	local layersOf: { [string]: number } = {}
	for _, layer in ipairs(s.AD.layers) do
		layersOf[layer.region] = (layersOf[layer.region] or 0) + 1
		expect(layer.emitter.drag > 0, layer.key .. " has Drag for the wind")
	end
	for _, region in ipairs(s.AD.REGIONS) do
		expect((layersOf[region] or 0) >= 2, region .. " has at least two layers")
		expect(s.AD.steadyParticles(region) <= s.AD.PARTICLES_MAX, region .. " fits the budget")
	end
end)

add("night is 0 by day, 1 at night, half at 18 and safe for bad input", function(s)
	expect(s.AD.night(12) == 0 and s.AD.night(8) == 0 and s.AD.night(16.9) == 0, "day")
	expect(s.AD.night(0) == 1 and s.AD.night(23) == 1 and s.AD.night(4) == 1 and s.AD.night(24) == 1, "night")
	expect(near(s.AD.night(18), 0.5) and near(s.AD.night(6), 0.5), "dusk and dawn")
	expect(s.AD.night(0 / 0) == 0, "NaN")
end)

add("mix blends by normalised weights and reuses its output", function(s)
	local out, humans, dwarves = s.AD.newMix(), s.AD.newMix(), s.AD.newMix()
	expect(s.AD.mix({ humans = 1 }, 12, humans) and s.AD.mix({ dwarves = 1 }, 12, dwarves), "pure mixes")
	local rates, wind = out.rates, out.wind
	expect(s.AD.mix({ humans = 2, dwarves = 2 }, 12, out), "usable weights")
	expect(out.rates == rates and out.wind == wind, "same tables")
	for index in ipairs(s.AD.layers) do
		expect(near(out.rates[index], (humans.rates[index] + dwarves.rates[index]) / 2), "rate " .. index)
	end
	expect(near(out.wind.x, (humans.wind.x + dwarves.wind.x) / 2), "wind")
	expect(near(out.bloom.threshold, (humans.bloom.threshold + dwarves.bloom.threshold) / 2), "bloom")
	expect(near(out.rays.intensity, (humans.rays.intensity + dwarves.rays.intensity) / 2), "rays")
	expect(out.leaves == humans.leaves / 2, "leaves")
	for index, layer in ipairs(s.AD.layers) do
		if layer.region ~= "humans" then
			expect(humans.rates[index] == 0, layer.key .. " is off in human lands")
		end
	end
	for _, bad in ipairs({ {}, { humans = 0 }, { humans = -1 }, { humans = 0 / 0 }, { sea = 1 } } :: { any }) do
		expect(not s.AD.mix(bad, 12, out), "no usable weight")
		expect(out.leaves == 0 and out.rates[1] == 0 and out.wind.x == 0, "all zero")
	end
end)

add("fireflies are stronger at night", function(s)
	local day, night = s.AD.newMix(), s.AD.newMix()
	s.AD.mix({ elves = 1 }, 12, day)
	s.AD.mix({ elves = 1 }, 22, night)
	for index, layer in ipairs(s.AD.layers) do
		if layer.key == "ElvesFireflies" then
			expect(night.rates[index] > 2 * day.rates[index], "more than twice as many")
			expect(near(night.rates[index], layer.emitter.rate), "full rate at night")
			return
		end
	end
	error("no firefly layer")
end)

add("leaf colours come only from regions with leaves", function(s)
	expect(s.AD.leafColour({ orcs = 1, dwarves = 1 }, 0.5) == nil, "no leaves in the wastes and the snow")
	for _, roll in ipairs({ 0, 0.3, 0.999, 1 }) do
		local colour = s.AD.leafColour({ elves = 0.5, orcs = 0.5 }, roll)
		expect(table.find(s.AD.regions.elves.leafColours, colour) ~= nil, "elf palette at " .. roll)
	end
end)

-- Controller rig ------------------------------------------------------------------------------------------------------

local function newRig(s: any, shipped: boolean?): any
	local rig: any = {
		x = 0,
		z = 2000,
		weights = { humans = 1 },
		clockTime = 12,
		submerged = false,
		scale = 1,
		layers = {},
		leavesShown = 0,
		leavesCreated = 0,
		leavesDestroyed = 0,
		flushes = 0,
		windSets = 0,
		wind = "authored",
		light = { exposure = 0, outdoor = { r = 70, g = 70, b = 70 }, ambient = { r = 70, g = 70, b = 70 } },
		lightSets = 0,
		lightRestores = 0,
		post = { applied = 0, enabled = true, destroyed = 0 },
		disconnects = 0,
		warns = {},
		step = nil,
	}
	local shown: { [number]: boolean } = {}
	local seed = 0
	-- The shipped defs create only the fog layers; the controller maths is tested with every layer switched on.
	local defs = table.clone(s.AD)
	local all: { [string]: boolean } = {}
	for _, layer in ipairs(s.AD.layers) do
		all[layer.key] = true
	end
	defs.ACTIVE_LAYERS = all
	rig.deps = {
		defs = if shipped then s.AD else defs,
		weights = function()
			return rig.weights
		end,
		focus = function(): ...any
			if rig.noCamera then
				return
			end
			return rig.x, 10, rig.z, rig.x, 0, rig.z
		end,
		clockTime = function()
			return rig.clockTime
		end,
		isSubmerged = function()
			return rig.submerged
		end,
		scale = function()
			return rig.scale
		end,
		random = function()
			seed = (seed * 0.731 + 0.377) % 1
			return seed
		end,
		createLayer = function(layer: any)
			local record: any = { layer = layer, rate = 0, clears = 0, destroyed = 0 }
			table.insert(rig.layers, record)
			return {
				setRate = function(rate: number)
					record.rate = rate
				end,
				place = function(x: number, y: number, z: number)
					record.x, record.y, record.z = x, y, z
				end,
				clear = function()
					record.clears += 1
				end,
				destroy = function()
					record.destroyed += 1
				end,
			}
		end,
		createLeaves = function(count: number)
			rig.leavesCreated += count
			return {
				show = function(i: number)
					if not shown[i] then
						shown[i] = true
						rig.leavesShown += 1
					end
				end,
				hide = function(i: number)
					if shown[i] then
						shown[i] = false
						rig.leavesShown -= 1
					end
				end,
				move = function() end,
				flush = function()
					rig.flushes += 1
				end,
				destroy = function()
					rig.leavesDestroyed += 1
				end,
			}
		end,
		createPost = function()
			return {
				apply = function()
					rig.post.applied += 1
				end,
				setEnabled = function(value: boolean)
					rig.post.enabled = value
				end,
				destroy = function()
					rig.post.destroyed += 1
				end,
			}
		end,
		wind = {
			get = function()
				return rig.wind
			end,
			set = function(x: number)
				rig.wind = x
				rig.windSets += 1
			end,
			restore = function(saved: any)
				rig.wind = saved
			end,
		},
		lighting = {
			get = function()
				return rig.light
			end,
			set = function(
				exposure: number,
				outR: number,
				outG: number,
				outB: number,
				ambR: number,
				ambG: number,
				ambB: number
			)
				rig.lightSets += 1
				rig.lit = { exposure = exposure, out = { outR, outG, outB }, amb = { ambR, ambG, ambB } }
			end,
			restore = function(saved: any)
				rig.lightRestores += 1
				rig.light = saved
				rig.lit = nil
			end,
		},
		connectStep = function(fn: any)
			rig.step = fn
			return function()
				rig.disconnects += 1
			end
		end,
		warn = function(message: string)
			table.insert(rig.warns, message)
		end,
	}
	function rig.run(seconds: number, dt: number, each: (() -> ())?)
		for _ = 1, math.floor(seconds / dt + 0.5) do
			rig.step(dt)
			if each ~= nil then
				each()
			end
		end
	end
	function rig.totalRate(): number
		local total = 0
		for _, record in ipairs(rig.layers) do
			total += record.rate
		end
		return total
	end
	return rig
end

add("runs the region's layers at 5 Hz and creates its pools once", function(s)
	local rig = newRig(s)
	local controller = s.RA.start(rig.deps)
	rig.run(20, 1 / 60)
	expect(#rig.warns == 0, "no warning: " .. tostring(rig.warns[1]))
	expect(rig.post.applied >= 90 and rig.post.applied <= 101, "about 5 updates per second")
	for _, record in ipairs(rig.layers) do
		expect((record.rate > 0) == (record.layer.region == "humans"), record.layer.key .. " rate")
	end
	expect(rig.leavesShown == s.AD.regions.humans.leaves, "leaf count")
	expect(rig.flushes > 1000, "leaves move every frame")
	expect(#rig.layers == #s.AD.layers and rig.leavesCreated == s.AD.LEAVES_MAX, "fixed pools")
	expect(rig.windSets == 1, "an unchanged wind is written once")
	controller:stop()
end)

-- Independent simulation: every emitted particle lives for the longest lifetime.
add("never exceeds 400 alive, also with fast region changes, late frames and teleports", function(s)
	local rig = newRig(s)
	local controller = s.RA.start(rig.deps)
	rig.clockTime = 0
	local emitted: { any } = {}
	local now, worst = 0, 0
	local dts = { 1 / 60, 1 / 30, 0.25, 0.4, 1 / 144 }
	for frame = 1, 6000 do
		local dt = dts[frame % #dts + 1]
		for _, record in ipairs(rig.layers) do
			table.insert(emitted, {
				record = record,
				clears = record.clears,
				count = record.rate * dt,
				dies = now + dt + record.layer.emitter.lifetime.max,
			})
		end
		now += dt
		if frame % 15 == 0 then
			rig.weights = { [s.AD.REGIONS[(frame // 15) % 4 + 1]] = 1 }
		end
		if frame % 700 == 0 then
			rig.x += 5000
		end
		rig.step(dt)
		local alive, write = rig.leavesShown, 0
		for _, entry in ipairs(emitted) do
			if entry.dies > now and entry.clears == entry.record.clears then
				alive += entry.count
				write += 1
				emitted[write] = entry
			end
		end
		for i = #emitted, write + 1, -1 do
			emitted[i] = nil
		end
		worst = math.max(worst, alive)
		expect(controller:alive() >= alive - 1e-6, "the ledger is an upper bound at frame " .. frame)
	end
	expect(worst <= s.AD.ALIVE_MAX, "worst case " .. worst)
	expect(worst > 200, "the simulation really fills up: " .. worst)
	expect(#rig.warns == 0, "no warning: " .. tostring(rig.warns[1]))
	controller:stop()
end)

add("pauses while submerged and resumes", function(s)
	local rig = newRig(s)
	local controller = s.RA.start(rig.deps)
	rig.run(3, 0.1)
	rig.submerged = true
	rig.run(1, 0.1)
	expect(rig.totalRate() == 0 and rig.leavesShown == 0, "nothing in the air")
	expect(controller:alive() == 0 and rig.layers[1].clears == 1, "cleared once")
	expect(rig.post.enabled == false, "post effects off")
	rig.submerged = false
	rig.run(1, 0.1)
	expect(rig.totalRate() > 0 and rig.leavesShown > 0 and rig.post.enabled, "resumed")
	controller:stop()
end)

add("a teleport clears the air, walking does not; leaves run out in leafless regions", function(s)
	local rig = newRig(s)
	local controller = s.RA.start(rig.deps)
	rig.run(3, 0.1, function()
		rig.x += 5
	end)
	expect(rig.layers[1].clears == 0, "walking keeps the particles")
	rig.weights = { orcs = 1 }
	rig.run(30, 0.1)
	expect(rig.leavesShown == 0, "the last leaves have fallen")
	rig.x += 4000
	rig.run(0.4, 0.1)
	expect(rig.layers[1].clears == 1, "cleared after the jump")
	controller:reset()
	expect(rig.layers[1].clears == 2 and controller:alive() == 0, "reset clears (respawn)")
	controller:stop()
end)

add("reduced motion lowers rates and leaves; no camera or weights is harmless", function(s)
	local full, reduced = newRig(s), newRig(s)
	reduced.scale = s.AD.REDUCED_MOTION_SCALE
	local a, b = s.RA.start(full.deps), s.RA.start(reduced.deps)
	full.run(1, 0.1)
	reduced.run(1, 0.1)
	expect(near(reduced.totalRate(), full.totalRate() * s.AD.REDUCED_MOTION_SCALE, 1e-6), "scaled rates")
	expect(reduced.leavesShown < full.leavesShown, "fewer leaves")
	full.weights = {}
	full.run(1, 0.1)
	expect(full.totalRate() == 0 and #full.warns == 0, "no weights: off")
	reduced.noCamera = true
	reduced.run(1, 0.1)
	expect(#reduced.warns == 0, "no camera: no error")
	a:stop()
	b:stop()
end)

add("stop destroys everything once and restores the wind", function(s)
	local rig = newRig(s)
	local controller = s.RA.start(rig.deps)
	rig.run(1, 0.1)
	expect(rig.wind ~= "authored", "wind written")
	controller:stop()
	controller:stop()
	expect(rig.wind == "authored", "wind restored")
	expect(rig.disconnects == 1 and rig.leavesDestroyed == 1 and rig.post.destroyed == 1, "released once")
	for _, record in ipairs(rig.layers) do
		expect(record.destroyed == 1, record.layer.key .. " destroyed once")
	end
	local flushes = rig.flushes
	rig.step(1)
	expect(rig.flushes == flushes, "no work after stop")
end)

add(
	"night lift curve: 0 until 16:30, 1 from 18:00 to 6:00, 0 from 7:30, own ramp, bad clock is 0",
	function(s)
		local lift = s.AD.nightLift
		for _, hour in ipairs({ 0, 3, 6, 7.5, 9, 12, 15, 16.5 }) do
			local expected = if hour <= 6 then 1 else 0
			if hour > 6 and hour < 7.5 then
				expected = -1
			end
			if expected >= 0 then
				expect(near(lift(hour), expected), "lift at " .. hour)
			end
		end
		expect(near(lift(18), 1) and near(lift(22), 1) and near(lift(23.99), 1), "full from 18")
		expect(near(lift(17.25), 0.5) and near(lift(6.75), 0.5), "half way up and down")
		expect(near(lift(30), lift(6)) and near(lift(-6), lift(18)), "wraps around 24")
		expect(lift(0 / 0) == 0 and lift(math.huge) == 0, "non-finite clock")
		expect(lift(18) > s.AD.night(18) and s.AD.night(18) == 0.5, "earlier than the particle night()")
		local previous = lift(12)
		for step = 1, 240 do
			local value = lift(12 + step * 0.05)
			expect(value >= previous - 1e-9, "monotonic into the evening")
			previous = value
		end
	end
)

local function lightRig(s: any, base: any?)
	local rig = newRig(s)
	if base ~= nil then
		rig.light = base
	end
	return rig
end

add(
	"night lift: captures the base, blends towards the targets, never darkens, no write when unchanged",
	function(s)
		local rig = lightRig(s)
		local controller = s.RA.start(rig.deps)
		rig.clockTime = 12
		rig.run(1, 0.1)
		expect(rig.lightSets == 0, "no write by day")
		rig.clockTime = 17.25
		rig.run(1, 0.1)
		expect(rig.lightSets == 1, "one write for the first change")
		expect(near(rig.lit.exposure, 0.3, 1e-6), "half exposure")
		expect(
			near(rig.lit.out[1], 95) and near(rig.lit.out[2], 97.5) and near(rig.lit.out[3], 107.5),
			"half outdoor"
		)
		expect(near(rig.lit.amb[1], 82.5) and near(rig.lit.amb[3], 90), "half ambient")
		rig.run(2, 0.1)
		expect(rig.lightSets == 1, "unchanged clock: no further write")
		rig.clockTime = 22
		rig.run(1, 0.1)
		expect(
			rig.lightSets == 2 and near(rig.lit.exposure, 0.6) and near(rig.lit.out[3], 145),
			"full night targets"
		)
		rig.run(2, 0.1)
		expect(rig.lightSets == 2, "steady night: no further write")
		rig.clockTime = 12
		rig.run(1, 0.1)
		expect(
			rig.lightSets == 3 and near(rig.lit.exposure, 0) and near(rig.lit.amb[1], 70),
			"back to the base by day"
		)
		controller:stop()
		expect(rig.lightRestores == 1, "restored")
	end
)

add("night lift: a brighter baseline channel is never darkened", function(s)
	local rig = lightRig(s, {
		exposure = 1.2,
		outdoor = { r = 200, g = 100, b = 100 },
		ambient = { r = 70, g = 150, b = 70 },
	})
	local controller = s.RA.start(rig.deps)
	rig.clockTime = 0
	rig.run(1, 0.1)
	expect(near(rig.lit.exposure, 1.2), "exposure stays")
	expect(
		near(rig.lit.out[1], 200) and near(rig.lit.out[2], 125) and near(rig.lit.out[3], 145),
		"outdoor per channel"
	)
	expect(
		near(rig.lit.amb[1], 95) and near(rig.lit.amb[2], 150) and near(rig.lit.amb[3], 110),
		"ambient per channel"
	)
	controller:stop()
end)

add("night lift: applies without camera and without usable weights, and restores on stop", function(s)
	local rig = newRig(s)
	rig.noCamera = true
	local controller = s.RA.start(rig.deps)
	rig.clockTime = 0
	rig.run(1, 0.1)
	expect(rig.lightSets == 1 and near(rig.lit.exposure, 0.6), "lifted without a camera")
	rig.noCamera = false
	rig.weights = {}
	rig.clockTime = 23
	rig.run(1, 0.1)
	expect(rig.lightSets == 1, "unusable weights: still lifted, nothing new to write")
	controller:stop()
	controller:stop()
	expect(rig.lightRestores == 1 and rig.light.exposure == 0, "restored once to the captured values")
	rig.clockTime = 0
	rig.step(1)
	expect(rig.lightSets == 1, "no write after stop")
end)

add("night lift: a day-only session never writes or restores", function(s)
	local rig = newRig(s)
	local controller = s.RA.start(rig.deps)
	rig.run(2, 0.1)
	controller:stop()
	expect(rig.lightSets == 0 and rig.lightRestores == 0, "untouched")
end)

add("the shipped defs allow only the three fog layers and the leaves, keep the other layer data", function(s)
	local keys = {}
	for key in s.AD.ACTIVE_LAYERS do
		table.insert(keys, key)
	end
	table.sort(keys)
	expect(
		table.concat(keys, ",") == "DwarvesMist,ElvesMist,OrcsHaze",
		"allow-list: " .. table.concat(keys, ",")
	)
	expect(s.AD.LEAVES_ENABLED == true, "leaves on")
	expect(#s.AD.layers > 3 and #s.AD.validate() == 0, "data kept and valid")
end)

add("shipped layers: each fog key emits its own rate, not another layer's", function(s)
	local expectedKey: { [string]: string } =
		{ elves = "ElvesMist", dwarves = "DwarvesMist", orcs = "OrcsHaze" }
	for region, key in pairs(expectedKey) do
		local rig = newRig(s, true)
		rig.weights = { [region] = 1 }
		local controller = s.RA.start(rig.deps)
		rig.run(3, 0.1)
		expect(#rig.layers == 3, "three fog layers")
		for _, record in ipairs(rig.layers) do
			if record.layer.key == key then
				expect(
					record.rate > 0 and record.rate <= record.layer.emitter.rate,
					key .. " emits in " .. region
				)
			else
				expect(record.rate == 0, record.layer.key .. " silent in " .. region)
			end
		end
		controller:stop()
	end
	local rig = newRig(s, true)
	rig.weights = { elves = 1 }
	local controller = s.RA.start(rig.deps)
	rig.run(3, 0.1)
	expect(
		rig.leavesCreated == s.AD.LEAVES_MAX and rig.leavesShown == s.AD.regions.elves.leaves,
		"leaf pool runs"
	)
	controller:stop()
end)

add("leaves off and no layers: nothing created, post effects, wind and night lift still work", function(s)
	local rig = newRig(s, true)
	rig.deps.defs = table.clone(s.AD)
	rig.deps.defs.ACTIVE_LAYERS = {}
	rig.deps.defs.LEAVES_ENABLED = false
	local controller = s.RA.start(rig.deps)
	rig.clockTime = 22
	rig.run(5, 0.1)
	expect(#rig.layers == 0 and rig.leavesCreated == 0 and rig.leavesShown == 0, "nothing created")
	expect(rig.totalRate() == 0 and controller:alive() == 0, "nothing alive")
	expect(rig.post.applied > 0, "bloom and rays still applied")
	expect(rig.wind ~= "authored" and rig.windSets == 1, "wind still written")
	expect(rig.lightSets == 1 and near(rig.lit.exposure, 0.6), "night lift still applied")
	rig.submerged = true
	rig.run(1, 0.1)
	rig.submerged = false
	rig.weights = {}
	rig.run(1, 0.1)
	controller:reset()
	expect(#rig.warns == 0, "no warning: " .. tostring(rig.warns[1]))
	controller:stop()
	expect(rig.wind == "authored" and rig.lightRestores == 1, "restored")
end)

add("source: gated on four, one wind writer, foreign lighting owners untouched", function(s)
	local root = s.read("src/client/EldoriaAtmosphere.client.luau")
	local controller = s.read("src/client/RegionAtmosphere.luau")
	local gate = string.find(root, "PlaceConfig.realmOf(game.PlaceId) ~= AtmosphereDefs.PLACE", 1, true)
	local first = string.find(root, "Instance.new", 1, true)
	expect(s.AD.PLACE == "four" and gate ~= nil and first ~= nil and gate < first, "gate before any instance")
	expect(string.find(root, "UnderwaterState.isSubmerged", 1, true) ~= nil, "shared underwater state")
	expect(string.find(root, "WindAffectsDrag = true", 1, true) ~= nil, "wind moves the particles")
	for _, needle in ipairs({
		'"Atmosphere"',
		'"Clouds"',
		'"Sky"',
		".Brightness =",
		"ClockTime =",
		"ReadVoxel",
	}) do
		expect(string.find(root, needle, 1, true) == nil, "root must not contain " .. needle)
	end
	for _, needle in ipairs({ "require(", "Instance.", "game:", "workspace" }) do
		expect(string.find(controller, needle, 1, true) == nil, "controller must not contain " .. needle)
	end
	expect(string.find(controller, "ClockTime =", 1, true) == nil, "controller must not write ClockTime")
	for _, path in ipairs(s.listAll("src")) do
		if path ~= "src/client/EldoriaAtmosphere.client.luau" then
			local text = s.read(path)
			expect(string.find(text, "GlobalWind%s*=[^=]") == nil, path .. " writes the wind")
			expect(
				string.find(text, "Lighting%.ExposureCompensation%s*=[^=]") == nil,
				path .. " writes exposure"
			)
			expect(
				string.find(text, "Lighting%.OutdoorAmbient%s*=[^=]") == nil,
				path .. " writes outdoor ambient"
			)
			expect(string.find(text, "Lighting%.Ambient%s*=[^=]") == nil, path .. " writes ambient")
		end
	end
end)

return cases
