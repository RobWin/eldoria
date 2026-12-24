--!strict
-- Tests for src/server/WeatherService.luau with a fake clock, RNG, scheduler and state instance.
-- Subject: { DR, WD, WS, ZM, MB, WSSource } (modules loaded by tests/run.luau).
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

-- Fake scheduler: advance(dt) fires due one-shot timers in time order; pending() counts live timers.
local function newWorld(s: any, rolls: { number }?)
	local world: any = { time = 1000, timers = {}, attrs = {}, logs = {}, nextId = 0 }
	local rollIndex = 0
	world.lighting = { ClockTime = 0 }
	world.instance = {
		SetAttribute = function(_: any, name: string, value: any)
			world.attrs[name] = value
		end,
	}
	world.deps = {
		weather = (s.WD.build(s.DR)),
		defs = s.WD,
		lighting = world.lighting,
		stateInstance = world.instance,
		now = function()
			return world.time
		end,
		rng = function()
			if rolls == nil then
				return 0.5
			end
			rollIndex += 1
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
		seed = 12345,
	}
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

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "WeatherService: " .. name, run = run })
end

add("start publishes Clear as seq 1 with equal prev, start time and duration", function(s)
	local w = newWorld(s)
	local h = s.WS.start(w.deps)
	local A = s.WD.ATTR
	expect(w.attrs[A.state] == "Clear" and w.attrs[A.prev] == "Clear", "state and prev")
	expect(
		w.attrs[A.seq] == 1 and w.attrs[A.start] == 1000 and w.attrs[A.duration] == 10,
		"seq/start/duration"
	)
	expect(h:current() == "Clear" and h:isRunning(), "handle state")
	h:stop()
end)

add("the seed is logged at start", function(s)
	local w = newWorld(s)
	local h = s.WS.start(w.deps)
	local found = false
	for _, line in ipairs(w.logs) do
		found = found or string.find(line, "seed 12345", 1, true) ~= nil
	end
	expect(found, "seed line logged")
	h:stop()
end)

add("ClockTime starts at 8 when 0 and advances 24/720 per second", function(s)
	local w = newWorld(s)
	local h = s.WS.start(w.deps)
	expect(w.lighting.ClockTime == 8, "initial 8")
	w.advance(30)
	expect(math.abs(w.lighting.ClockTime - (8 + 30 * 24 / 720)) < 1e-9, "after 30 s")
	w.advance(720 - 30)
	expect(math.abs(w.lighting.ClockTime - 8) < 1e-6, "full day wraps back")
	h:stop()
end)

add("an existing ClockTime is kept and wraps past 24", function(s)
	local w = newWorld(s)
	w.lighting.ClockTime = 23.99
	local h = s.WS.start(w.deps)
	w.advance(1)
	expect(w.lighting.ClockTime < 0.1, "wrapped")
	h:stop()
end)

add("rotation changes weather after the seeded delay, never to the same state", function(s)
	local w = newWorld(s, { 0, 0.05, 0.5, 0.9 })
	local h = s.WS.start(w.deps)
	local A = s.WD.ATTR
	local before = w.attrs[A.state]
	-- first rng roll 0 -> delay 150 s; before that nothing changes
	w.advance(149)
	expect(w.attrs[A.seq] == 1, "no change before the delay")
	w.advance(1)
	expect(w.attrs[A.seq] == 2, "changed at 150 s")
	expect(w.attrs[A.prev] == before and w.attrs[A.state] ~= before, "prev kept, new state differs")
	expect(w.attrs[A.start] == 1150, "transition start is the server time of the change")
	local last = w.attrs[A.state]
	local changes = 0
	local lastSeq = w.attrs[A.seq]
	for _ = 1, 20000 do
		w.advance(1)
		if w.attrs[A.seq] ~= lastSeq then
			expect(w.attrs[A.seq] == lastSeq + 1, "seq grows by one")
			expect(w.attrs[A.state] ~= last and w.attrs[A.prev] == last, "never repeats the current state")
			last = w.attrs[A.state]
			lastSeq = w.attrs[A.seq]
			changes += 1
		end
	end
	expect(changes >= 60, "many rotations observed: " .. changes)
	h:stop()
end)

add("stop cancels every timer and nothing changes afterwards", function(s)
	local w = newWorld(s)
	local h = s.WS.start(w.deps)
	w.advance(5)
	expect(w.pending() > 0, "timers pending while running")
	h:stop()
	expect(w.pending() == 0, "no live timers after stop")
	expect(not h:isRunning(), "not running")
	local clock, seq = w.lighting.ClockTime, w.attrs[s.WD.ATTR.seq]
	w.advance(2000)
	expect(w.lighting.ClockTime == clock and w.attrs[s.WD.ATTR.seq] == seq, "no writes after stop")
	h:stop()
end)

add("a timer that fires after stop is ignored", function(s)
	local w = newWorld(s)
	local h = s.WS.start(w.deps)
	-- Simulate a scheduler whose cancel arrives too late: flip running without cancelling.
	for _, t in ipairs(w.timers) do
		t.live = true
	end
	h:stop()
	for _, t in ipairs(w.timers) do
		t.live = true
	end
	local clock = w.lighting.ClockTime
	w.advance(10)
	expect(w.lighting.ClockTime == clock, "late callbacks do nothing")
end)

add("at most two timers are live at any moment (no loop leak)", function(s)
	local w = newWorld(s)
	local h = s.WS.start(w.deps)
	for _ = 1, 200 do
		w.advance(7)
		expect(w.pending() == 2, "exactly the tick and the rotation timer")
	end
	h:stop()
end)

add("the server module writes no Atmosphere, Clouds or Brightness values", function(s)
	local code = string.gsub(s.WSSource, "%-%-[^\n]*", "")
	for _, needle in ipairs({
		"Atmosphere",
		"Clouds",
		".Brightness",
		".Cover",
		"TweenService",
		"WeatherChanged",
		"FireAllClients",
		"math.random",
		"task.",
		"require(",
	}) do
		expect(not string.find(code, needle, 1, true), "WeatherService must not contain " .. needle)
	end
end)

return cases
