--!strict
-- Tests for src/client/WeatherApplier.luau and the source-text ownership rules (single writer per property).
-- Subject: { DR, WD, ZM, MB, WA, WAKit... } built by tests/run.luau; see moodSubject.
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-9
end

-- A proxy object whose every assignment is counted (an empty proxy so even repeated keys hit __newindex).
local function recorder(): any
	local data: { [string]: any } = {}
	local object: any = { writes = 0, data = data }
	local proxy = setmetatable({}, {
		__index = data,
		__newindex = function(_, key: string, value: any)
			object.writes += 1
			data[key] = value
		end,
	})
	object.proxy = proxy
	return object
end

local function newRig(s: any, zoneWeights: (() -> { [string]: number })?, zones: any?)
	local rig: any = {
		time = 5000,
		clock = 12,
		state = { state = "Clear", prev = "Clear", seq = 1, start = 0, duration = 10 },
		atmosphere = recorder(),
		clouds = recorder(),
		lighting = recorder(),
		step = nil,
		disconnects = 0,
		warns = {},
		present = { Atmosphere = true, Clouds = true },
	}
	local weather = s.WD.build(s.DR)
	local zoneSet = zones or s.ZM.build(s.DR)
	rig.deps = {
		MoodBlend = s.MB,
		defs = s.WD,
		weather = weather,
		zones = zoneSet,
		readState = function()
			return rig.state
		end,
		now = function()
			return rig.time
		end,
		clockTime = function()
			return rig.clock
		end,
		zoneWeights = zoneWeights,
		find = function(class: string)
			if class == "Atmosphere" then
				return if rig.present.Atmosphere then rig.atmosphere.proxy else nil
			elseif class == "Clouds" then
				return if rig.present.Clouds then rig.clouds.proxy else nil
			end
			return rig.lighting.proxy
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

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "WeatherApplier: " .. name, run = run })
end

add("first update writes all six owned properties with the Clear parity values", function(s)
	local rig = newRig(s)
	local applier = s.WA.start(rig.deps)
	rig.step(0.1)
	expect(rig.atmosphere.data.Density == 0.35 and rig.atmosphere.data.Haze == 1.5, "atmosphere")
	expect(rig.atmosphere.data.Glare == 0.2, "glare")
	expect(rig.clouds.data.Cover == 0.35 and rig.clouds.data.Density == 0.6, "clouds")
	local dayFactor = math.clamp(math.sin((12 - 6) / 12 * math.pi), 0, 1)
	expect(rig.lighting.data.Brightness == 2.5 * (0.35 + 0.65 * dayFactor), "brightness formula")
	expect(rig.atmosphere.writes + rig.clouds.writes + rig.lighting.writes == 6, "exactly six writes")
	applier:stop()
end)

add("no writes when nothing changed", function(s)
	local rig = newRig(s)
	local applier = s.WA.start(rig.deps)
	rig.step(0.1)
	local before = rig.atmosphere.writes + rig.clouds.writes + rig.lighting.writes
	for _ = 1, 50 do
		rig.step(0.1)
	end
	expect(
		rig.atmosphere.writes + rig.clouds.writes + rig.lighting.writes == before,
		"steady state is write-free"
	)
	applier:stop()
end)

add("updates run at the fixed rate, not per frame", function(s)
	local rig = newRig(s)
	local applier = s.WA.start(rig.deps)
	rig.step(0.016) -- first frame updates
	rig.clock = 13
	rig.step(0.016)
	rig.step(0.016)
	expect(
		rig.lighting.data.Brightness == 2.5 * (0.35 + 0.65 * math.sin((12 - 6) / 12 * math.pi)),
		"no update before 0.1 s"
	)
	for _ = 1, 5 do
		rig.step(0.016)
	end
	expect(
		rig.lighting.data.Brightness ~= 2.5 * (0.35 + 0.65 * math.sin((12 - 6) / 12 * math.pi)),
		"updated after 0.1 s"
	)
	applier:stop()
end)

add("transition eases Quad Out over 10 s and ends on the old table's end values", function(s)
	local rig = newRig(s)
	rig.state = { state = "Storm", prev = "Clear", seq = 2, start = rig.time, duration = 10 }
	local applier = s.WA.start(rig.deps)
	rig.step(0.1)
	expect(near(rig.atmosphere.data.Density, 0.35), "starts at the previous state")
	local stormDay = 1.2 * (0.35 + 0.65 * math.clamp(math.sin((12 - 6) / 12 * math.pi), 0, 1))
	expect(rig.lighting.data.Brightness == stormDay, "brightness steps at once to the new weather")
	rig.time += 5
	rig.step(0.1)
	expect(near(rig.atmosphere.data.Density, 0.35 + (0.62 - 0.35) * 0.75), "Quad Out at 5 s")
	rig.time += 5
	rig.step(0.1)
	expect(rig.atmosphere.data.Density == 0.62 and rig.atmosphere.data.Haze == 4.5, "end values equal Storm")
	expect(
		rig.clouds.data.Cover == 1.0 and rig.clouds.data.Density == 1.0 and rig.atmosphere.data.Glare == 0,
		"clouds end"
	)
	applier:stop()
end)

add("a late joiner starts mid-transition and one past the end snaps", function(s)
	local rig = newRig(s)
	rig.state = { state = "Fog", prev = "Rain", seq = 9, start = rig.time - 5, duration = 10 }
	local applier = s.WA.start(rig.deps)
	rig.step(0.1)
	expect(near(rig.atmosphere.data.Density, 0.50 + (0.72 - 0.50) * 0.75), "joins at 5 s of 10")
	applier:stop()
	local late = newRig(s)
	late.state = { state = "Fog", prev = "Rain", seq = 9, start = late.time - 600, duration = 10 }
	local second = s.WA.start(late.deps)
	late.step(0.1)
	expect(late.atmosphere.data.Density == 0.72, "old transition: no replay")
	second:stop()
end)

add("missing or malformed state renders the default weather without erroring", function(s)
	local rig = newRig(s)
	rig.state = { state = "Blizzard", seq = "x" }
	local applier = s.WA.start(rig.deps)
	rig.step(0.1)
	expect(rig.atmosphere.data.Density == 0.35, "Clear values")
	applier:stop()
end)

add("a zone mood layers offsets on the weather and the weights drive the blend", function(s)
	local env = s.ZM.content()
	table.insert(env.definitions, {
		id = "wet",
		displayName = "Wet",
		densityOffset = 0.2,
		hazeOffset = 2,
		glareOffset = 0,
		coverOffset = 0,
		cloudDensityOffset = 0,
		brightnessMult = 0.5,
	})
	local zones = s.ZM.build(s.DR, env)
	local weights = { default = 1 }
	local rig = newRig(s, function()
		return weights
	end, zones)
	local applier = s.WA.start(rig.deps)
	rig.step(0.1)
	expect(rig.atmosphere.data.Density == 0.35, "neutral first")
	weights = { default = 1, wet = 1 }
	rig.step(0.1)
	expect(near(rig.atmosphere.data.Density, 0.45) and near(rig.atmosphere.data.Haze, 2.5), "half wet")
	applier:stop()
end)

add("waits for a missing Atmosphere, writes it once it exists, never touches absent classes", function(s)
	local rig = newRig(s)
	rig.present.Atmosphere = false
	local applier = s.WA.start(rig.deps)
	rig.step(0.1)
	expect(rig.atmosphere.writes == 0 and rig.clouds.writes == 2, "clouds written, atmosphere skipped")
	rig.present.Atmosphere = true
	rig.step(0.1)
	expect(rig.atmosphere.writes == 3, "atmosphere written after it appears")
	applier:stop()
end)

add("warns once after the timeout and still picks up a late Clouds", function(s)
	local rig = newRig(s)
	rig.present.Clouds = false
	local applier = s.WA.start(rig.deps)
	for _ = 1, 400 do
		rig.step(0.1)
	end
	expect(#rig.warns == 1, "exactly one warning, got " .. #rig.warns)
	expect(rig.clouds.writes == 0, "no clouds writes while missing")
	rig.present.Clouds = true
	for _ = 1, 60 do
		rig.step(0.1)
	end
	expect(rig.clouds.writes == 2 and #rig.warns == 1, "late Clouds written, no second warning")
	applier:stop()
end)

add(
	"after the lookup timeout found instances still update at 10 Hz and self-heal within one interval",
	function(s)
		local rig = newRig(s)
		rig.present.Clouds = false -- one class stays missing and throttled
		local applier = s.WA.start(rig.deps)
		for _ = 1, 400 do
			rig.step(0.1)
		end
		local before = rig.lighting.writes
		rig.clock = 14
		rig.step(0.1)
		expect(rig.lighting.writes == before + 1, "Brightness follows ClockTime on the next 0.1 s update")
		local atmosphereBefore = rig.atmosphere.writes
		rig.atmosphere.proxy.Density = 0.9
		rig.step(0.1)
		expect(
			rig.atmosphere.data.Density == 0.35 and rig.atmosphere.writes == atmosphereBefore + 2,
			"restored within 0.1 s"
		)
		applier:stop()
	end
)

add("an outside write to an owned property is corrected at the next update", function(s)
	local rig = newRig(s)
	local applier = s.WA.start(rig.deps)
	rig.step(0.1)
	local before = rig.atmosphere.writes
	rig.atmosphere.proxy.Density = 0.9
	rig.step(0.1)
	expect(
		rig.atmosphere.data.Density == 0.35 and rig.atmosphere.writes == before + 2,
		"restored to the planned value"
	)
	applier:stop()
end)

add("a replaced instance is rewritten in full", function(s)
	local rig = newRig(s)
	local applier = s.WA.start(rig.deps)
	rig.step(0.1)
	rig.atmosphere = recorder()
	rig.step(0.1)
	expect(rig.atmosphere.writes == 3, "fresh Atmosphere receives all three values")
	applier:stop()
end)

add("stop disconnects once and later steps do nothing", function(s)
	local rig = newRig(s)
	local applier = s.WA.start(rig.deps)
	local step = rig.step
	applier:stop()
	applier:stop()
	expect(rig.disconnects == 1, "disconnected exactly once")
	rig.clock = 3
	step(1)
	expect(rig.lighting.writes == 0, "no writes after stop")
end)

-- Optional fog overlay (underwater FX): absent, nil, alpha 0, malformed or throwing = output identical to today.
local function overlayRun(s: any, overlay: (() -> any)?, ticks: number?): any
	local rig = newRig(s)
	rig.deps.overlay = overlay
	local applier = s.WA.start(rig.deps)
	for _ = 1, ticks or 1 do
		rig.step(0.1)
	end
	applier:stop()
	return rig
end

local function sameOutput(a: any, b: any): boolean
	for _, key in ipairs({ "Density", "Haze", "Glare" }) do
		if a.atmosphere.data[key] ~= b.atmosphere.data[key] then
			return false
		end
	end
	return a.atmosphere.writes == b.atmosphere.writes
		and a.clouds.writes == b.clouds.writes
		and a.lighting.writes == b.lighting.writes
		and a.clouds.data.Cover == b.clouds.data.Cover
		and a.lighting.data.Brightness == b.lighting.data.Brightness
end

add("overlay: absent, nil, alpha 0 and malformed overlays leave the output identical", function(s)
	local base = overlayRun(s, nil, 3)
	local fog = { Density = 0.9, Haze = 3, Glare = 0.1 }
	local variants: { [string]: () -> any } = {
		returnsNil = function()
			return nil
		end,
		alphaZero = function()
			return { alpha = 0, Atmosphere = fog }
		end,
		alphaNegative = function()
			return { alpha = -1, Atmosphere = fog }
		end,
		alphaNaN = function()
			return { alpha = 0 / 0, Atmosphere = fog }
		end,
		alphaString = function()
			return { alpha = "1", Atmosphere = fog }
		end,
		noAtmosphere = function()
			return { alpha = 1 }
		end,
		notATable = function()
			return 5
		end,
	}
	for name, overlay in pairs(variants) do
		expect(
			sameOutput(base, overlayRun(s, overlay, 3)),
			"overlay variant " .. name .. " changed the output"
		)
	end
	expect(
		base.atmosphere.data.Density == 0.35 and base.atmosphere.data.Haze == 1.5,
		"baseline is the Clear parity"
	)
end)

add("overlay: an overlay that mutates and then throws leaks nothing", function(s)
	local base = overlayRun(s, nil, 3)
	local leaked = { Density = 0.9, Haze = 3, Glare = 0.1 }
	local result = overlayRun(s, function()
		local overlay = { alpha = 1, Atmosphere = leaked }
		overlay.Atmosphere.Density = 5
		overlay.alpha = 0.5
		error("overlay failed after mutating")
	end, 3)
	expect(sameOutput(base, result), "a throwing overlay must not change the output")
	-- A metatable that throws on read is also contained.
	local hostile = overlayRun(s, function()
		return setmetatable({}, {
			__index = function()
				error("hostile")
			end,
		})
	end, 3)
	expect(sameOutput(base, hostile), "a hostile overlay table is contained")
end)

add("overlay: alpha 1 writes the overlay values to Density, Haze and Glare only", function(s)
	local base = overlayRun(s, nil, 1)
	local rig = overlayRun(s, function()
		return { alpha = 1, Atmosphere = { Density = 0.9, Haze = 3, Glare = 0.05 } }
	end, 1)
	expect(rig.atmosphere.data.Density == 0.9, "density")
	expect(rig.atmosphere.data.Haze == 3, "haze")
	expect(rig.atmosphere.data.Glare == 0.05, "glare")
	expect(
		rig.clouds.data.Cover == base.clouds.data.Cover
			and rig.clouds.data.Density == base.clouds.data.Density,
		"clouds untouched"
	)
	expect(rig.lighting.data.Brightness == base.lighting.data.Brightness, "brightness untouched")
end)

add(
	"overlay: a fractional alpha lerps, alpha above 1 clamps, bad targets are skipped per property",
	function(s)
		local half = overlayRun(s, function()
			return { alpha = 0.5, Atmosphere = { Density = 0.95, Haze = 3.5, Glare = 0.6 } }
		end, 1)
		expect(near(half.atmosphere.data.Density, 0.35 + (0.95 - 0.35) * 0.5), "density lerp")
		expect(near(half.atmosphere.data.Haze, 1.5 + (3.5 - 1.5) * 0.5), "haze lerp")
		expect(near(half.atmosphere.data.Glare, 0.2 + (0.6 - 0.2) * 0.5), "glare lerp")
		local clamped = overlayRun(s, function()
			return { alpha = 4, Atmosphere = { Density = 0.9, Haze = 3, Glare = 0.05 } }
		end, 1)
		expect(clamped.atmosphere.data.Density == 0.9, "alpha above 1 acts as 1")
		local partial = overlayRun(s, function()
			return { alpha = 1, Atmosphere = { Density = 0.9, Haze = 0 / 0, Glare = "x" } }
		end, 1)
		expect(partial.atmosphere.data.Density == 0.9, "valid property applied")
		expect(
			partial.atmosphere.data.Haze == 1.5 and partial.atmosphere.data.Glare == 0.2,
			"invalid targets keep the weather values"
		)
	end
)

add("overlay: follows the dependency over time and heals back to the weather values", function(s)
	local rig = newRig(s)
	local active = true
	rig.deps.overlay = function(): any
		if active then
			return { alpha = 1, Atmosphere = { Density = 0.9, Haze = 3, Glare = 0.05 } }
		end
		return nil
	end
	local applier = s.WA.start(rig.deps)
	rig.step(0.1)
	expect(rig.atmosphere.data.Density == 0.9, "overlay applied")
	active = false
	applier:update()
	expect(
		rig.atmosphere.data.Density == 0.35 and rig.atmosphere.data.Haze == 1.5,
		"weather values return when the overlay ends"
	)
	applier:stop()
end)

local function strip(source: string): string
	local code = string.gsub(source, "%-%-%[%[.-%]%]", "")
	code = string.gsub(code, "%-%-[^\n]*", "")
	return code
end

add("source: the applier is pure and owns the visual properties", function(s)
	local code = strip(s.WASource)
	for _, needle in ipairs({
		"require(",
		"Instance.",
		"game:",
		"workspace",
		"task.",
		"TweenService",
		"math.random",
	}) do
		expect(not string.find(code, needle, 1, true), "WeatherApplier must not contain " .. needle)
	end
end)

add("source: server files no longer write Atmosphere, Clouds values or Brightness", function(s)
	local owned: { [string]: string } = { service = s.WSSource, root = s.DayNightSource }
	for name, source in pairs(owned) do
		local code = strip(source)
		for _, needle in ipairs({
			"Atmosphere",
			".Brightness",
			".Cover",
			".Density",
			".Haze",
			".Glare",
			"TweenService",
			"WeatherChanged",
			"FireAllClients",
			"math.random",
		}) do
			expect(not string.find(code, needle, 1, true), name .. " must not contain " .. needle)
		end
	end
	expect(
		string.find(s.DayNightSource, 'Instance.new("Clouds")', 1, true) ~= nil,
		"server still creates Clouds"
	)
end)

add("source: the WeatherChanged remote is gone from src", function(s)
	local sources: { [string]: string } = s.WeatherClientSources
	for name, source in pairs(sources) do
		expect(
			not string.find(strip(source), "WeatherChanged", 1, true),
			name .. " still references WeatherChanged"
		)
	end
end)

add("source: WeatherFX connects RenderStepped only inside the precipitation path", function(s)
	local code = strip(s.WeatherFXSource)
	local _, count = string.gsub(code, "RenderStepped", "")
	expect(count == 1, "one RenderStepped site")
	local connectAt = string.find(code, "RenderStepped:Connect", 1, true)
	local rateAt = string.find(code, "if rate > 0 then", 1, true)
	local returnAt = string.find(code, "\treturn\n\tend", rateAt or 1, true)
	expect(
		connectAt ~= nil and rateAt ~= nil and returnAt ~= nil and connectAt > rateAt and connectAt < returnAt,
		"connect inside the rate > 0 branch"
	)
	expect(string.find(code, "RATES", 1, true) == nil, "no local RATES table")
	expect(string.find(code, "precipitationRate", 1, true) ~= nil, "rates come from WeatherDefs")
end)

return cases
