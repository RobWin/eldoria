--!strict
-- Tests for rotating skies: SkyDefs content and rules, the WeatherService sky publication, the client SkyApplier,
-- the single-writer ownership rule and the asset catalogue rows.
-- Subject: { DR, WD, SK, WS, SA, WSSource, DayNightSource, WeatherClientSources, read, listAll } (tests/run.luau).
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "sky " .. name, run = run })
end

local function strip(source: string): string
	local code = string.gsub(source, "%-%-%[%[.-%]%]", "")
	code = string.gsub(code, "%-%-[^\n]*", "")
	return code
end

local function hasCode(problems: { any }, code: string): boolean
	for _, problem in ipairs(problems) do
		if problem.code == code then
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------------------------------------------------
-- SkyDefs
-- ---------------------------------------------------------------------------------------------------------

local function row(envelope: any, id: string): any
	for _, definition in ipairs(envelope.definitions) do
		if definition.id == id then
			return definition
		end
	end
	error("no row " .. id)
end

add("content builds with Original and four six-face skies", function(s)
	local set, problems = s.SK.build(s.DR)
	expect(set ~= nil, "must build: " .. tostring(problems[1] and problems[1].message))
	local skies = set :: any
	expect(#skies.ids == 5, "five skies")
	expect(skies.byId.Original ~= nil and skies.byId.Original.SkyboxBk == nil, "Original has no faces")
	for _, id in ipairs({ "Morning", "Sunset", "Gloomy", "Epoch" }) do
		for _, face in ipairs(s.SK.FACES) do
			expect(
				string.match(skies.byId[id][face] or "", "^rbxassetid://%d+$") ~= nil,
				id .. "." .. face .. " must be an asset id"
			)
		end
	end
	expect(skies.byId.Morning.SkyboxBk == "rbxassetid://15535934988", "Morning back")
	expect(skies.byId.Morning.SkyboxUp == "rbxassetid://15535948838", "Morning up")
	expect(skies.byId.Sunset.SkyboxFt == "rbxassetid://15502891255", "Sunset front")
	expect(skies.byId.Gloomy.SkyboxLf == "rbxassetid://18703237556", "Gloomy left")
	expect(skies.byId.Epoch.SkyboxRt == "rbxassetid://88521201497458", "Epoch right")
	expect(s.SK.ATTR == "SkyId", "attribute name")
end)

add("build rejects partial face sets, empty strings and faces on Original", function(s)
	local function reject(mutate: (any) -> (), code: string)
		local envelope = s.SK.content()
		mutate(envelope)
		local set, problems = s.SK.build(s.DR, envelope)
		expect(set == nil and hasCode(problems, code), "expected " .. code)
	end
	reject(function(e)
		row(e, "Morning").SkyboxUp = nil
	end, "partial-faces")
	reject(function(e)
		local r = row(e, "Sunset")
		r.SkyboxBk, r.SkyboxDn, r.SkyboxFt, r.SkyboxLf, r.SkyboxRt, r.SkyboxUp = nil, nil, nil, nil, nil, nil
		r.SkyboxBk = "rbxassetid://1"
	end, "partial-faces")
	reject(function(e)
		row(e, "Gloomy").SkyboxLf = ""
	end, "bad-face")
	reject(function(e)
		row(e, "Gloomy").SkyboxLf = "http://example.com/x.png"
	end, "bad-face")
	reject(function(e)
		row(e, "Original").SkyboxBk = "rbxassetid://5"
	end, "original-has-faces")
	reject(function(e)
		local r = row(e, "Original")
		for _, face in ipairs(s.SK.FACES) do
			r[face] = "rbxassetid://5"
		end
	end, "original-has-faces")
	reject(function(e)
		local list = {}
		for _, definition in ipairs(e.definitions) do
			if definition.id ~= "Original" then
				table.insert(list, definition)
			end
		end
		e.definitions = list
	end, "missing-original")
end)

local function pair(id: string, weight: number): any
	return { id :: any, weight :: any }
end

add("build rejects bad pools", function(s)
	local function reject(mutate: (any) -> (), code: string)
		local pools = s.SK.pools()
		mutate(pools)
		local set, problems = s.SK.build(s.DR, nil, pools)
		expect(set == nil and hasCode(problems, code), "expected " .. code)
	end
	reject(function(p: any)
		p.Humans.entries = { pair("Nope", 1) }
	end, "unknown-sky")
	reject(function(p: any)
		p.Elves.rainSky = "Nope"
	end, "unknown-sky")
	reject(function(p: any)
		p.Orcs.entries = { pair("Gloomy", 0) }
	end, "zero-total-weight")
	reject(function(p: any)
		p.Orcs.entries = {}
	end, "zero-total-weight")
	reject(function(p: any)
		p.Dwarves.entries = { pair("Morning", 60), pair("Epoch", 5) }
	end, "unpooled-sky")
	reject(function(p: any)
		p.Humans.rainSky = "Epoch"
	end, "unpooled-sky")
	reject(function(p: any)
		p.Humans = nil
	end, "missing-pool")
	reject(function(p: any)
		p.Elves.entries = { pair("Sunset", -1), pair("Morning", 2) }
	end, "bad-weight")
end)

add("pools match the design: Epoch in none, rain sky only for Humans and Hub", function(s)
	local set = s.SK.build(s.DR) :: any
	local function weights(key: string): { [string]: number }
		local out: { [string]: number } = {}
		for _, entry in ipairs(set.pools[key].entries) do
			out[entry.id] = entry.weight
		end
		return out
	end
	for _, key in ipairs({ "Humans", "Hub" }) do
		local w = weights(key)
		expect(w.Morning == 50 and w.Original == 25 and w.Sunset == 25 and w.Gloomy == nil, key .. " weights")
		expect(s.SK.rainSky(set, key) == "Gloomy", key .. " rain sky")
	end
	local elves = weights("Elves")
	expect(elves.Sunset == 50 and elves.Morning == 50 and elves.Original == nil, "Elves weights")
	local dwarves = weights("Dwarves")
	expect(dwarves.Morning == 60 and dwarves.Gloomy == 40, "Dwarves weights")
	expect(weights("Orcs").Gloomy == 1 and set.pools.Orcs.total == 1, "Orcs weights")
	for _, key in ipairs({ "Elves", "Dwarves", "Orcs" }) do
		expect(s.SK.rainSky(set, key) == nil, key .. " has no rain sky")
	end
	for key, pool in pairs(set.pools) do
		expect(pool.rainSky ~= "Epoch", key .. " rain sky")
		for _, entry in ipairs(pool.entries) do
			expect(entry.id ~= "Epoch", key .. " contains Epoch")
		end
	end
end)

add("poolKey maps realm, hub and everything else", function(s)
	expect(s.SK.poolKey("realm", "Humans") == "Humans", "humans")
	expect(s.SK.poolKey("realm", "Elves") == "Elves", "elves")
	expect(s.SK.poolKey("realm", "Dwarves") == "Dwarves", "dwarves")
	expect(s.SK.poolKey("realm", "Orcs") == "Orcs", "orcs")
	expect(s.SK.poolKey("hub", nil) == "Hub", "hub")
	expect(s.SK.poolKey("sandbox", nil) == "Humans", "sandbox")
	expect(s.SK.poolKey("sandbox", "Orcs") == "Humans", "sandbox ignores realm name")
	expect(s.SK.poolKey("realm", nil) == "Humans", "realm without a name")
	expect(s.SK.poolKey("realm", "four") == "Humans", "combined place")
	expect(s.SK.poolKey("realm", "Atlantis") == "Humans", "unknown realm")
	expect(s.SK.poolKey(nil, nil) == "Humans", "nil role")
end)

add("pickBase is weighted, allows repeats and never returns Epoch", function(s)
	local set = s.SK.build(s.DR) :: any
	local pick = s.SK.pickBase
	expect(pick(set, "Humans", 0) == "Morning", "roll 0")
	expect(pick(set, "Humans", 0.49) == "Morning", "below 50")
	expect(pick(set, "Humans", 0.5) == "Original", "at 50")
	expect(pick(set, "Humans", 0.74) == "Original", "below 75")
	expect(pick(set, "Humans", 0.75) == "Sunset", "at 75")
	expect(pick(set, "Humans", 1) == "Sunset", "roll 1 maps to the last entry")
	expect(pick(set, "Hub", 0.6) == "Original", "hub shares the Humans weights")
	expect(pick(set, "Elves", 0.49) == "Sunset" and pick(set, "Elves", 0.5) == "Morning", "elves")
	expect(pick(set, "Dwarves", 0.59) == "Morning" and pick(set, "Dwarves", 0.6) == "Gloomy", "dwarves")
	expect(pick(set, "Orcs", 0) == "Gloomy" and pick(set, "Orcs", 1) == "Gloomy", "orcs")
	expect(pick(set, "Nowhere", 0.6) == "Original", "unknown pool falls back to Humans")
	expect(pick(set, "Humans", 0.3) == pick(set, "Humans", 0.3), "the same roll repeats the same sky")
	local counts: { [string]: number } = {}
	for i = 0, 999 do
		local id = pick(set, "Humans", i / 999)
		counts[id] = (counts[id] or 0) + 1
	end
	expect(counts.Epoch == nil, "Epoch is never picked")
	expect(math.abs((counts.Morning or 0) - 500) <= 2, "Morning about 50%")
	expect(math.abs((counts.Original or 0) - 250) <= 2, "Original about 25%")
	expect(math.abs((counts.Sunset or 0) - 250) <= 2, "Sunset about 25%")
end)

-- ---------------------------------------------------------------------------------------------------------
-- WeatherService with the sky dependency
-- ---------------------------------------------------------------------------------------------------------

-- rolls: the weather rng cycles through them (start: delay, then per rotation: pick, delay). Delay roll 0 gives
-- 150 s; pick roll 0.5 from Clear gives Rain, 0.1 from Rain gives Clear, 0.1 from Clear gives Cloudy and 0.1 from
-- Cloudy gives Clear.
local function newWorld(s: any, rolls: { number }, skyRolls: { number }?, skyOverride: any?)
	local world: any = {
		time = 1000,
		timers = {},
		attrs = {},
		logs = {},
		nextId = 0,
		skySets = {},
		states = {},
		rngCalls = 0,
		skyRngCalls = 0,
	}
	local rollIndex, skyIndex = 0, 0
	world.instance = {
		SetAttribute = function(_: any, name: string, value: any)
			world.attrs[name] = value
			if name == "SkyId" then
				table.insert(world.skySets, { value = value, at = world.time })
			elseif name == "WeatherState" then
				table.insert(world.states, value)
			end
		end,
	}
	local set = s.SK.build(s.DR)
	world.deps = {
		weather = (s.WD.build(s.DR)),
		defs = s.WD,
		lighting = { ClockTime = 0 },
		stateInstance = world.instance,
		now = function()
			return world.time
		end,
		rng = function()
			rollIndex += 1
			world.rngCalls += 1
			return rolls[(rollIndex - 1) % #rolls + 1]
		end,
		schedule = function(seconds: number, fn: () -> ())
			world.nextId += 1
			local timer = { at = world.time + seconds, fn = fn, id = world.nextId, live = true }
			table.insert(world.timers, timer)
			return function()
				timer.live = false
			end
		end,
		log = function(message: string)
			table.insert(world.logs, message)
		end,
	}
	if skyRolls ~= nil then
		world.deps.sky = skyOverride
			or {
				defs = s.SK,
				set = set,
				poolKey = "Humans",
				rng = function()
					skyIndex += 1
					world.skyRngCalls += 1
					return (skyRolls :: any)[(skyIndex - 1) % #(skyRolls :: any) + 1]
				end,
			}
	end
	function world.pending(): number
		local n = 0
		for _, t in ipairs(world.timers) do
			if t.live then
				n += 1
			end
		end
		return n
	end
	function world.advance(dt: number)
		local target = world.time + dt
		while true do
			local best
			for _, t in ipairs(world.timers) do
				if
					t.live
					and t.at <= target
					and (best == nil or t.at < best.at or (t.at == best.at and t.id < best.id))
				then
					best = t
				end
			end
			if best == nil then
				break
			end
			best.live = false
			world.time = best.at
			best.fn()
		end
		world.time = target
	end
	return world
end

local TO_RAIN = { 0, 0.5, 0, 0.1 } -- Clear -> Rain at +150, Rain -> Clear at +300, then repeats

add("service: start publishes a picked base sky on the state instance", function(s)
	local w = newWorld(s, TO_RAIN, { 0.6 })
	local h = s.WS.start(w.deps)
	expect(w.attrs.SkyId == "Original", "roll 0.6 picks Original from the Humans pool")
	expect(#w.skySets == 1, "published once")
	h:stop()
end)

add("service: entering rain publishes the rain sky only after the transition", function(s)
	local w = newWorld(s, TO_RAIN, { 0 })
	local h = s.WS.start(w.deps)
	expect(w.attrs.SkyId == "Morning", "base")
	w.advance(150)
	expect(w.attrs.WeatherState == "Rain", "rain started")
	expect(w.attrs.SkyId == "Morning", "clouds are still closing")
	w.advance(9)
	expect(w.attrs.SkyId == "Morning", "9 s later still the base sky")
	w.advance(1)
	expect(w.attrs.SkyId == "Gloomy", "10 s later the rain sky")
	h:stop()
end)

add("service: leaving rain restores the base sky at once", function(s)
	local w = newWorld(s, TO_RAIN, { 0 })
	local h = s.WS.start(w.deps)
	w.advance(160)
	expect(w.attrs.SkyId == "Gloomy", "rain sky")
	w.advance(140) -- t = 300: Rain -> Clear
	expect(w.attrs.WeatherState == "Clear", "dry again")
	expect(w.attrs.SkyId == "Morning", "base sky published in the same step")
	local last = w.skySets[#w.skySets]
	expect(last.at == w.time, "no delay when leaving rain")
	h:stop()
end)

add("service: neither side rainy never swaps the sky", function(s)
	local w = newWorld(s, { 0, 0.1 }, { 0 }) -- Clear <-> Cloudy
	local h = s.WS.start(w.deps)
	w.advance(1800)
	expect(w.attrs.WeatherSeq > 5, "weather kept rotating")
	expect(#w.skySets == 1, "only the start publication")
	expect(w.attrs.SkyId == "Morning", "base sky unchanged")
	h:stop()
end)

add("service: base re-roll needs 600 s and a rainy side", function(s)
	-- Sky rolls: 0 (Morning) at start, then 0.6 (Original) on the first allowed re-roll.
	local w = newWorld(s, { 0, 0.5, 0, 0.1, 0, 0.1, 0, 0.6, 0, 0.1 }, { 0, 0.6 })
	-- Weather: t150 Clear->Rain, t300 Rain->Clear, t450 Clear->Cloudy, t600 Cloudy->Rain, t750 Rain->Clear
	local h = s.WS.start(w.deps)
	w.advance(300)
	expect(w.skyRngCalls == 1, "t300: only 300 s since the roll, no re-roll")
	expect(w.attrs.SkyId == "Morning", "base kept")
	w.advance(150)
	expect(w.skyRngCalls == 1, "t450: no rain side, no re-roll")
	w.advance(150)
	expect(w.attrs.WeatherState == "Rain" and w.skyRngCalls == 2, "t600: 600 s and rainy, re-rolled")
	w.advance(10)
	expect(w.attrs.SkyId == "Gloomy", "rain sky after the transition")
	w.advance(140)
	expect(w.attrs.WeatherState == "Clear", "t750 dry")
	expect(w.attrs.SkyId == "Original", "the re-rolled base sky is shown after the rain")
	h:stop()
end)

add("service: stop cancels a delayed sky publication", function(s)
	local w = newWorld(s, TO_RAIN, { 0 })
	local h = s.WS.start(w.deps)
	w.advance(150)
	h:stop()
	expect(w.pending() == 0, "no live timers")
	w.advance(60)
	expect(w.attrs.SkyId == "Morning", "the delayed rain sky never arrives")
end)

add("service: the weather sequence for a seed is identical with a sky dependency", function(s)
	local rolls = { 0, 0.5, 0.3, 0.1, 0.7, 0.2, 0.9, 0.05, 0.4, 0.6 }
	local plain = newWorld(s, rolls)
	local withSky = newWorld(s, rolls, { 0.1, 0.8, 0.3, 0.6, 0.95 })
	local a = s.WS.start(plain.deps)
	local b = s.WS.start(withSky.deps)
	plain.advance(5000)
	withSky.advance(5000)
	expect(#plain.states > 5, "enough rotations")
	expect(#plain.states == #withSky.states, "same number of states")
	for index, id in ipairs(plain.states) do
		expect(withSky.states[index] == id, "state " .. index .. " differs")
	end
	expect(plain.rngCalls == withSky.rngCalls, "the weather rng is consumed identically")
	expect(plain.attrs.WeatherSeq == withSky.attrs.WeatherSeq, "same sequence number")
	expect(plain.attrs.SkyId == nil and withSky.attrs.SkyId ~= nil, "only the sky world has a sky")
	a:stop()
	b:stop()
end)

add("service: a throwing sky dependency never stops weather rotation", function(s)
	local function throwing(where: string): any
		return {
			defs = {
				ATTR = "SkyId",
				REROLL_SECONDS = 600,
				pickBase = function(): string
					if where == "start" then
						error("boom at start")
					end
					return "Morning"
				end,
				rainSky = function(): string?
					error("boom in rotation")
				end,
			},
			set = {},
			poolKey = "Humans",
			rng = function()
				return 0
			end,
		}
	end
	for _, where in ipairs({ "start", "rotation" }) do
		local w = newWorld(s, { 0, 0.5, 0, 0.1 }, { 0 }, throwing(where))
		local h = s.WS.start(w.deps)
		expect(w.attrs.WeatherState == "Clear", where .. ": start survived")
		w.advance(150)
		expect(w.attrs.WeatherState == "Rain", where .. ": rotation ran")
		w.advance(150)
		expect(w.attrs.WeatherState == "Clear" and w.attrs.WeatherSeq == 3, where .. ": rotation continues")
		expect(w.pending() == 2, where .. ": tick and rotation timers still live")
		local failed = false
		for _, line in ipairs(w.logs) do
			failed = failed or string.find(line, "Sky step failed", 1, true) ~= nil
		end
		expect(failed, where .. ": failure logged")
		h:stop()
	end
end)

add("service: without the sky dependency nothing sky related is published", function(s)
	local w = newWorld(s, TO_RAIN)
	local h = s.WS.start(w.deps)
	w.advance(400)
	expect(w.attrs.SkyId == nil and #w.skySets == 0, "no SkyId")
	expect(w.pending() == 2, "tick and rotation only")
	h:stop()
end)

-- ---------------------------------------------------------------------------------------------------------
-- SkyApplier
-- ---------------------------------------------------------------------------------------------------------

local PLACE = {
	SkyboxBk = "rbxassetid://901",
	SkyboxDn = "rbxassetid://902",
	SkyboxFt = "rbxassetid://903",
	SkyboxLf = "rbxassetid://904",
	SkyboxRt = "rbxassetid://905",
	SkyboxUp = "rbxassetid://906",
}

local function newSky(faces: { [string]: string }): any
	local object: any = { writes = 0, data = table.clone(faces) }
	object.proxy = setmetatable({}, {
		__index = object.data,
		__newindex = function(_, key: string, value: any)
			object.writes += 1
			object.data[key] = value
		end,
	})
	return object
end

local function newRig(s: any, withSky: boolean?)
	local rig: any = {
		skyId = nil,
		sky = if withSky == false then nil else newSky(PLACE),
		created = {},
		destroyed = 0,
		requests = {},
		disconnects = 0,
		warns = {},
		throwPreload = false,
	}
	rig.deps = {
		defs = s.SK,
		skies = s.SK.build(s.DR),
		readSkyId = function()
			return rig.skyId
		end,
		find = function()
			return if rig.sky ~= nil then rig.sky.proxy else nil
		end,
		create = function()
			local made = newSky({})
			table.insert(rig.created, made)
			rig.sky = made
			return made.proxy
		end,
		destroy = function(_: any)
			rig.destroyed += 1
			rig.sky = nil
		end,
		preload = function(ids: { string }, done: (any?) -> ())
			if rig.throwPreload then
				error("preload exploded")
			end
			table.insert(rig.requests, { ids = ids, done = done })
		end,
		connectStep = function(fn: (number) -> ())
			rig.step = fn
			return function()
				rig.disconnects += 1
			end
		end,
		warn = function(message: string)
			table.insert(rig.warns, message)
		end,
	}
	function rig.run(seconds: number)
		local steps = math.floor(seconds / 0.5 + 0.5)
		for _ = 1, steps do
			rig.step(0.5)
		end
	end
	return rig
end

local function faceIds(s: any, id: string): { string }
	local set = s.SK.build(s.DR) :: any
	local out = {}
	for _, face in ipairs(s.SK.FACES) do
		table.insert(out, set.byId[id][face])
	end
	return out
end

add("applier: Original at start writes nothing and does not preload", function(s)
	local rig = newRig(s)
	rig.skyId = "Original"
	local applier = s.SA.start(rig.deps)
	rig.run(2)
	expect(rig.sky.writes == 0 and #rig.requests == 0, "no write, no preload")
	expect(applier:applied() == "Original", "applied")
	applier:stop()
end)

add("applier: a sky id preloads the six faces first, then writes them", function(s)
	local rig = newRig(s)
	rig.skyId = "Morning"
	local applier = s.SA.start(rig.deps)
	rig.run(1)
	expect(#rig.requests == 1, "one preload request")
	local ids = faceIds(s, "Morning")
	for index, id in ipairs(ids) do
		expect(rig.requests[1].ids[index] == id, "preload id " .. index)
	end
	expect(rig.sky.writes == 0 and applier:applied() == nil, "nothing written before the textures loaded")
	rig.requests[1].done(nil)
	rig.run(0.5)
	expect(rig.sky.writes == 6 and applier:applied() == "Morning", "six writes")
	for index, face in ipairs(s.SK.FACES) do
		expect(rig.sky.data[face] == ids[index], face)
	end
	rig.run(5)
	expect(rig.sky.writes == 6 and #rig.requests == 1, "steady state is write-free")
	applier:stop()
end)

add("applier: the place sky is captured once and Original restores it", function(s)
	local rig = newRig(s)
	rig.skyId = "Morning"
	local applier = s.SA.start(rig.deps)
	rig.run(0.5)
	rig.requests[1].done(nil)
	rig.run(0.5)
	rig.skyId = "Sunset"
	rig.run(0.5)
	rig.requests[2].done(nil)
	rig.run(0.5)
	expect(applier:applied() == "Sunset", "sunset applied")
	rig.skyId = "Original"
	rig.run(0.5)
	expect(applier:applied() == "Original", "original applied at once, no preload")
	for _, face in ipairs(s.SK.FACES) do
		expect(rig.sky.data[face] == (PLACE :: any)[face], "restored " .. face)
	end
	expect(#rig.requests == 2, "Original needs no preload")
	applier:stop()
end)

add("applier: unknown and missing ids mean Original", function(s)
	local rig = newRig(s)
	local applier = s.SA.start(rig.deps)
	rig.run(1)
	expect(applier:applied() == "Original" and rig.sky.writes == 0, "missing id: nothing to do")
	rig.skyId = "Morning"
	rig.run(0.5)
	rig.requests[1].done(nil)
	rig.run(0.5)
	expect(rig.sky.writes == 6, "morning applied")
	rig.skyId = "NoSuchSky"
	rig.run(1)
	expect(applier:applied() == "Original", "unknown id restores")
	expect(rig.sky.data.SkyboxBk == PLACE.SkyboxBk, "place back face restored")
	local unknownWarns = 0
	for _, message in ipairs(rig.warns) do
		if string.find(message, "NoSuchSky", 1, true) then
			unknownWarns += 1
		end
	end
	expect(unknownWarns == 1, "warned once")
	rig.skyId = 42 :: any
	rig.run(1)
	expect(applier:applied() == "Original", "a non-string id is Original")
	applier:stop()
end)

add("applier: no Sky is created before 30 s and never for Original", function(s)
	local original = newRig(s, false)
	original.skyId = "Original"
	local a = s.SA.start(original.deps)
	original.run(60)
	expect(#original.created == 0, "Original never creates a Sky")
	a:stop()

	local rig = newRig(s, false)
	rig.skyId = "Morning"
	local applier = s.SA.start(rig.deps)
	rig.run(1)
	rig.requests[1].done(nil)
	rig.run(28)
	expect(#rig.created == 0, "not created at 29 s")
	rig.run(2)
	expect(#rig.created == 1, "created after 30 s")
	expect(rig.created[1].writes == 6 and applier:applied() == "Morning", "six faces written to the new Sky")
	applier:stop()
end)

add("applier: Original removes a Sky the applier created", function(s)
	local rig = newRig(s, false)
	rig.skyId = "Morning"
	local applier = s.SA.start(rig.deps)
	rig.run(1)
	rig.requests[1].done(nil)
	rig.run(31)
	expect(#rig.created == 1, "created")
	rig.skyId = "Original"
	rig.run(1)
	expect(rig.destroyed == 1 and rig.sky == nil, "removed again")
	expect(applier:applied() == "Original", "applied")
	applier:stop()
end)

add("applier: a Sky found late is captured before the first write and then gets the faces", function(s)
	local rig = newRig(s, false)
	rig.skyId = "Morning"
	local applier = s.SA.start(rig.deps)
	rig.run(1)
	rig.requests[1].done(nil)
	rig.run(9)
	expect(applier:applied() == nil and #rig.created == 0, "waiting for the place sky")
	rig.sky = newSky(PLACE)
	rig.run(1)
	expect(applier:applied() == "Morning" and rig.sky.writes == 6, "applied to the late sky")
	rig.skyId = "Original"
	rig.run(1)
	expect(rig.sky.data.SkyboxUp == PLACE.SkyboxUp and #rig.created == 0, "late sky restored, none created")
	applier:stop()
end)

add("applier: the latest requested id wins over earlier pending preloads", function(s)
	local rig = newRig(s)
	rig.skyId = "Morning"
	local applier = s.SA.start(rig.deps)
	rig.run(1)
	rig.skyId = "Sunset"
	rig.run(1)
	expect(#rig.requests == 2, "second request")
	rig.requests[1].done(nil) -- the stale Morning preload finishes
	rig.run(1)
	expect(rig.sky.writes == 0, "stale preload applies nothing")
	rig.requests[2].done(nil)
	rig.run(1)
	expect(applier:applied() == "Sunset" and rig.sky.data.SkyboxBk == faceIds(s, "Sunset")[1], "Sunset wins")
	-- Original while a preload is pending also wins and ignores the late callback.
	rig.skyId = "Gloomy"
	rig.run(1)
	rig.skyId = "Original"
	rig.run(1)
	expect(applier:applied() == "Original", "Original applied")
	local writes = rig.sky.writes
	rig.requests[3].done(nil)
	rig.run(1)
	expect(rig.sky.writes == writes and applier:applied() == "Original", "late Gloomy callback ignored")
	applier:stop()
end)

add("applier: a preload error or a throwing preload still applies the sky", function(s)
	local rig = newRig(s)
	rig.skyId = "Morning"
	local applier = s.SA.start(rig.deps)
	rig.run(1)
	rig.requests[1].done("asset failed")
	rig.run(1)
	expect(applier:applied() == "Morning" and rig.sky.writes == 6, "applied after a preload error")
	expect(#rig.warns >= 1, "warned")
	applier:stop()

	local thrower = newRig(s)
	thrower.throwPreload = true
	thrower.skyId = "Sunset"
	local second = s.SA.start(thrower.deps)
	thrower.run(1)
	expect(second:applied() == "Sunset" and thrower.sky.writes == 6, "applied although preload threw")
	second:stop()
end)

add("applier: a preload that is not done after 15 s applies anyway; a late callback is harmless", function(s)
	local rig = newRig(s)
	rig.skyId = "Morning"
	local applier = s.SA.start(rig.deps)
	rig.run(14.5)
	expect(rig.sky.writes == 0, "still waiting at 14.5 s")
	rig.run(1)
	expect(applier:applied() == "Morning" and rig.sky.writes == 6, "applied at 15 s")
	rig.requests[1].done(nil)
	rig.run(2)
	expect(rig.sky.writes == 6, "the late callback changes nothing")
	applier:stop()
end)

add("applier: the timeout counts from the latest request", function(s)
	local rig = newRig(s)
	rig.skyId = "Morning"
	local applier = s.SA.start(rig.deps)
	rig.run(10)
	rig.skyId = "Sunset"
	rig.run(10)
	expect(rig.sky.writes == 0, "20 s after the first request but only 10 s after the latest")
	rig.run(5.5)
	expect(applier:applied() == "Sunset", "latest request timed out and applied")
	applier:stop()
end)

add("applier: stop disconnects once and ignores later steps and late preload callbacks", function(s)
	local rig = newRig(s)
	rig.skyId = "Morning"
	local applier = s.SA.start(rig.deps)
	rig.run(1)
	applier:stop()
	applier:stop()
	expect(rig.disconnects == 1, "disconnected once")
	rig.requests[1].done(nil)
	rig.run(30)
	expect(rig.sky.writes == 0 and #rig.created == 0, "nothing after stop")
end)

-- ---------------------------------------------------------------------------------------------------------
-- Ownership and wiring
-- ---------------------------------------------------------------------------------------------------------

add("source: only SkyApplier writes Skybox properties and it is pure", function(s)
	local applier = strip(s.SASource)
	for _, needle in ipairs({ "require(", "Instance.", "game:", "workspace", "task.", "Skybox", "Lighting" }) do
		expect(not string.find(applier, needle, 1, true), "SkyApplier must not contain " .. needle)
	end
	expect(string.find(applier, "[face] =", 1, true) ~= nil, "SkyApplier writes the faces")
	local scanned = 0
	for _, path in ipairs(s.listAll("src")) do
		if string.match(path, "%.luau$") and path ~= "src/client/SkyApplier.luau" then
			scanned += 1
			local code = strip(s.read(path))
			expect(
				not string.find(code, "%.Skybox%u%l%s*=[^=]")
					and not string.find(code, 'Skybox%u%l"%]%s*=[^=]'),
				path .. " writes a Skybox property"
			)
			if path ~= "src/client/EldoriaWeatherApplier.client.luau" then
				expect(not string.find(code, 'Instance.new("Sky")', 1, true), path .. " creates a Sky")
			end
		end
	end
	expect(scanned > 50, "the scan covered src (" .. scanned .. " files)")
	expect(not string.find(s.WSSource, "Skybox", 1, true), "WeatherService writes no Skybox values")
	expect(not string.find(s.DayNightSource, "Skybox", 1, true), "EldoriaDayNight writes no Skybox values")
end)

add("source: the roots wire the sky and isolate its failures", function(s)
	local client = s.WeatherClientSources.WeatherApplierRoot
	expect(string.find(client, "SkyApplier.start", 1, true) ~= nil, "client root starts SkyApplier")
	expect(string.find(client, "ContentProvider", 1, true) ~= nil, "client preloads with ContentProvider")
	expect(string.find(client, "PreloadAsync", 1, true) ~= nil, "PreloadAsync")
	local spawnAt = string.find(client, "task.spawn", 1, true)
	local preloadAt = string.find(client, "PreloadAsync", 1, true)
	expect(spawnAt ~= nil and preloadAt ~= nil and spawnAt < preloadAt, "PreloadAsync runs inside task.spawn")
	expect(string.find(client, "pcall(function()", 1, true) ~= nil, "client sky setup is isolated by pcall")
	local server = s.DayNightSource
	expect(string.find(server, "PlaceConfig.role(game.PlaceId, game.GameId)", 1, true) ~= nil, "role")
	expect(string.find(server, "PlaceConfig.realmOf(game.PlaceId)", 1, true) ~= nil, "realm")
	expect(string.find(server, "Random.new(", 2, true) ~= nil, "a Random exists")
	local _, randoms = string.gsub(server, "Random%.new%(", "")
	expect(randoms == 2, "weather and sky use separate Random objects")
	expect(string.find(server, "pcall(function()", 1, true) ~= nil, "server sky setup is isolated by pcall")
end)

-- ---------------------------------------------------------------------------------------------------------
-- Asset catalogue
-- ---------------------------------------------------------------------------------------------------------

local CATALOG = "assets/catalog/roblox-asset-ids.md"

-- Problems of every sky model in `skies`, given the catalogue text.
local function catalogProblems(skies: any, catalog: string): { string }
	local problems = {}
	for _, id in ipairs(skies.ids) do
		local sky = skies.byId[id]
		if id ~= "Original" then
			local line: string? = nil
			for candidate in string.gmatch(catalog, "[^\n]+") do
				if
					string.sub(candidate, 1, 1) == "|"
					and sky.model ~= nil
					and string.find(candidate, "`" .. tostring(sky.model) .. "`", 1, true)
				then
					line = candidate
				end
			end
			if sky.model == nil then
				table.insert(problems, id .. ": no model id")
			elseif line == nil then
				table.insert(problems, id .. ": no catalogue row for model " .. tostring(sky.model))
			else
				local text: string = line
				if
					not string.find(text, "create.roblox.com/store/asset/" .. tostring(sky.model), 1, true)
				then
					table.insert(problems, id .. ": source URL missing")
				end
				if not string.find(text, "Creator Store free model", 1, true) then
					table.insert(problems, id .. ": licence missing")
				end
				for _, face in ipairs({
					"SkyboxBk",
					"SkyboxDn",
					"SkyboxFt",
					"SkyboxLf",
					"SkyboxRt",
					"SkyboxUp",
				}) do
					local number = string.match(sky[face] :: string, "(%d+)$") :: string
					if not string.find(text, "`" .. number .. "`", 1, true) then
						table.insert(
							problems,
							id .. ": texture " .. face .. " " .. number .. " not in the row"
						)
					end
				end
			end
		end
	end
	return problems
end

add("catalogue: every sky model has a complete row in the asset catalogue", function(s)
	local skies = s.SK.build(s.DR)
	expect(skies ~= nil, "content must build")
	local problems = catalogProblems(skies, s.read(CATALOG))
	expect(#problems == 0, table.concat(problems, "; "))
end)

add("catalogue: the check finds a missing row, a wrong texture and a missing licence", function(s)
	local skies = s.SK.build(s.DR) :: any
	local complete = s.read(CATALOG)
	expect(#catalogProblems(skies, "") == 4, "an empty catalogue misses all four models")
	local wrongTexture = string.gsub(complete, "`15535934988`", "`1`")
	expect(#catalogProblems(skies, wrongTexture) == 1, "one wrong texture id")
	local noLicence = string.gsub(complete, "Creator Store free model, image origin not verifiable", "x")
	expect(#catalogProblems(skies, noLicence) == 4, "licence text missing everywhere")
end)

return cases
