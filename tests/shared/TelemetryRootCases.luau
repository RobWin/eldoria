--!strict
-- Lune-only cases for TelemetryRoot (issue #19). Fake telemetry, players, scheduler and
-- bindToClose; the real Players, task and game:BindToClose are not exercised.
type Case = { name: string, run: (any) -> () }

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function setup(subject: any)
	local log = {
		start = 0,
		shutdown = 0,
		flush = 0,
		flushed = {} :: { any },
		disconnects = 0,
		connects = 0,
		cancels = 0,
		bound = 0,
	}
	local failing = { flushPlayer = false, flush = false }
	local telemetry = {
		start = function()
			log.start += 1
		end,
		shutdown = function()
			log.shutdown += 1
		end,
		flush = function()
			log.flush += 1
			if failing.flush then
				error("flush down")
			end
		end,
		flushPlayer = function(player: any)
			if failing.flushPlayer then
				error("flushPlayer down")
			end
			table.insert(log.flushed, player)
		end,
	}
	local listener: ((any) -> ())? = nil
	local signal = {}
	function signal.Connect(self: any, fn: (any) -> ()): any
		assert(self == signal, "Connect must be a colon call")
		log.connects += 1
		listener = fn
		local connection = {}
		function connection.Disconnect(selfConn: any)
			assert(selfConn == connection, "Disconnect must be a colon call")
			log.disconnects += 1
		end
		return connection
	end
	-- Manual scheduler: tasks fire only through advance.
	local now = 0
	local tasks: { { at: number, fn: () -> (), live: boolean } } = {}
	local scheduler = {
		delay = function(seconds: number, fn: () -> ())
			local entry = { at = now + seconds, fn = fn, live = true }
			table.insert(tasks, entry)
			return entry
		end,
		cancel = function(handle: any)
			log.cancels += 1
			handle.live = false
		end,
	}
	local function advance(seconds: number)
		now += seconds
		for _, entry in ipairs(table.clone(tasks)) do
			if entry.live and entry.at <= now then
				entry.live = false
				entry.fn()
			end
		end
	end
	local closeFn: (() -> ())? = nil
	local deps = {
		telemetry = telemetry,
		players = { PlayerRemoving = signal },
		scheduler = scheduler,
		bindToClose = function(fn: () -> ())
			log.bound += 1
			closeFn = fn
		end,
		flushIntervalSeconds = 30,
	}
	local function pendingTimers(): number
		local n = 0
		for _, entry in ipairs(tasks) do
			if entry.live then
				n += 1
			end
		end
		return n
	end
	return {
		root = subject,
		deps = deps,
		log = log,
		failing = failing,
		advance = advance,
		pendingTimers = pendingTimers,
		tasks = tasks,
		fireRemoving = function(player: any)
			assert(listener ~= nil, "no PlayerRemoving listener")
			listener(player)
		end,
		fireClose = function()
			assert(closeFn ~= nil, "bindToClose not called")
			closeFn()
		end,
	}
end

local cases: { Case } = {
	{
		name = "TelemetryRoot start starts telemetry, connects PlayerRemoving and binds close once",
		run = function(subject)
			local t = setup(subject)
			t.root.start(t.deps)
			eq(t.log.start, 1, "telemetry started")
			eq(t.log.connects, 1, "connected")
			eq(t.log.bound, 1, "bound")
			eq(t.pendingTimers(), 1, "one timer pending")
		end,
	},
	{
		name = "TelemetryRoot flushes a leaving player",
		run = function(subject)
			local t = setup(subject)
			t.root.start(t.deps)
			local player = { UserId = 3 }
			t.fireRemoving(player)
			eq(#t.log.flushed, 1, "flushed count")
			eq(t.log.flushed[1], player, "flushed player")
		end,
	},
	{
		name = "TelemetryRoot periodic flush reschedules itself",
		run = function(subject)
			local t = setup(subject)
			t.root.start(t.deps)
			t.advance(29)
			eq(t.log.flush, 0, "not yet")
			t.advance(1)
			eq(t.log.flush, 1, "first flush")
			eq(t.pendingTimers(), 1, "rescheduled")
			t.advance(30)
			eq(t.log.flush, 2, "second flush")
			eq(t.pendingTimers(), 1, "rescheduled again")
		end,
	},
	{
		name = "TelemetryRoot stop cancels the timer, disconnects and shuts down once",
		run = function(subject)
			local t = setup(subject)
			local handle = t.root.start(t.deps)
			handle.stop()
			eq(t.log.disconnects, 1, "disconnected")
			eq(t.log.cancels, 1, "timer cancelled")
			eq(t.pendingTimers(), 0, "no timer left")
			eq(t.log.shutdown, 1, "shutdown")
			t.advance(100)
			eq(t.log.flush, 0, "no flush after stop")
		end,
	},
	{
		name = "TelemetryRoot stop is idempotent",
		run = function(subject)
			local t = setup(subject)
			local handle = t.root.start(t.deps)
			handle.stop()
			handle.stop()
			eq(t.log.shutdown, 1, "shutdown once")
			eq(t.log.disconnects, 1, "disconnect once")
			eq(t.log.cancels, 1, "cancel once")
		end,
	},
	{
		name = "TelemetryRoot shutdown runs once when BindToClose fires after stop",
		run = function(subject)
			local t = setup(subject)
			local handle = t.root.start(t.deps)
			handle.stop()
			t.fireClose()
			eq(t.log.shutdown, 1, "shutdown once")
		end,
	},
	{
		name = "TelemetryRoot shutdown runs once when stop runs after BindToClose",
		run = function(subject)
			local t = setup(subject)
			local handle = t.root.start(t.deps)
			t.fireClose()
			eq(t.log.shutdown, 1, "closed")
			eq(t.log.disconnects, 1, "disconnected by close")
			eq(t.pendingTimers(), 0, "timer cancelled by close")
			handle.stop()
			eq(t.log.shutdown, 1, "still once")
		end,
	},
	{
		name = "TelemetryRoot a fired timer callback after stop does nothing",
		run = function(subject)
			local t = setup(subject)
			local handle = t.root.start(t.deps)
			local entry = t.tasks[1]
			handle.stop()
			-- A callback that was already running when stop was called (cancel cannot recall it).
			entry.fn()
			eq(t.log.flush, 0, "no flush")
			eq(t.pendingTimers(), 0, "no reschedule")
			t.fireRemoving({ UserId = 1 })
			eq(#t.log.flushed, 0, "late PlayerRemoving ignored")
		end,
	},
	{
		name = "TelemetryRoot isolates throwing telemetry calls",
		run = function(subject)
			local t = setup(subject)
			t.root.start(t.deps)
			t.failing.flushPlayer = true
			t.failing.flush = true
			t.fireRemoving({ UserId = 1 })
			t.advance(30)
			eq(t.log.flush, 1, "flush attempted")
			eq(t.pendingTimers(), 1, "chain survives a throwing flush")
			t.advance(30)
			eq(t.log.flush, 2, "next flush still runs")
		end,
	},
	{
		name = "TelemetryRoot start twice with the same deps returns the same handle",
		run = function(subject)
			local t = setup(subject)
			local first = t.root.start(t.deps)
			local second = t.root.start(t.deps)
			eq(second, first, "same handle")
			eq(t.log.start, 1, "started once")
			eq(t.log.connects, 1, "connected once")
			eq(t.log.bound, 1, "bound once")
			eq(t.pendingTimers(), 1, "one timer")
		end,
	},
	{
		name = "TelemetryRoot rejects a non-positive flush interval",
		run = function(subject)
			local t = setup(subject)
			t.deps.flushIntervalSeconds = 0
			local ok = pcall(t.root.start, t.deps)
			eq(ok, false, "rejected")
			eq(t.log.start, 0, "nothing started")
		end,
	},
}

return cases
