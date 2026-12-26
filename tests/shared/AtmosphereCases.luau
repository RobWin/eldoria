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

local function newRig(s: any): any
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
		post = { applied = 0, enabled = true, destroyed = 0 },
		disconnects = 0,
		warns = {},
		step = nil,
	}
	local shown: { [number]: boolean } = {}
	local seed = 0
	rig.deps = {
		defs = s.AD,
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
	for _, path in ipairs(s.listAll("src")) do
		if path ~= "src/client/EldoriaAtmosphere.client.luau" then
			expect(string.find(s.read(path), "GlobalWind%s*=[^=]") == nil, path .. " writes the wind")
		end
	end
end)

return cases
