--!strict
-- Lune-only cases for the pure PlayerLoadGate (issue #12 slice 1a) plus a static scan of its
-- wiring in EldoriaPersistence.server.luau. Fake clock/scheduler only; no Roblox runtime.
-- Subject: { gate = PlayerLoadGate module, io = guard io (read) }.
type Case = { name: string, run: (any) -> () }

local PERSISTENCE = "src/server/EldoriaPersistence.server.luau"
local GATE_SOURCE = "src/server/PlayerLoadGate.luau"
local KEY = 101

-- Fake world: virtual time, task.delay-like timers fired in deadline order while time advances.
type Timer = { at: number, fn: () -> () }
type World = {
	t: number,
	timers: { Timer },
	sleeps: { number },
	now: () -> number,
	schedule: (number, () -> ()) -> (),
	advance: (number) -> (),
	sleep: (number) -> (),
}

local function newWorld(): World
	local w = {} :: World
	w.t = 0
	w.timers = {}
	w.sleeps = {}
	function w.now(): number
		return w.t
	end
	function w.schedule(seconds: number, fn: () -> ())
		table.insert(w.timers, { at = w.t + seconds, fn = fn })
	end
	function w.advance(dt: number)
		local target = w.t + dt
		while true do
			local index, at = nil, math.huge
			for i, timer in ipairs(w.timers) do
				if timer.at <= target and timer.at < at then
					index, at = i, timer.at
				end
			end
			if index == nil then
				break
			end
			local timer = table.remove(w.timers, index) :: Timer
			w.t = timer.at
			timer.fn()
		end
		w.t = target
	end
	function w.sleep(seconds: number)
		table.insert(w.sleeps, seconds)
		w.advance(seconds)
	end
	return w
end

-- Scripted read: each step may take time (advancing the world) and then return or throw.
type Step = { took: number?, value: any?, throws: boolean? }

local function scriptedRead(world: World, steps: { Step }): (() -> any, () -> number)
	local calls = 0
	local function getAsync(): any
		calls += 1
		local step = steps[calls] or steps[#steps]
		if step.took then
			world.advance(step.took)
		end
		if step.throws then
			error("DataStore request failed")
		end
		return step.value
	end
	return getAsync, function(): number
		return calls
	end
end

local function sameList(a: { any }, b: { any }, label: string)
	local shown = {}
	for i, value in ipairs(a) do
		shown[i] = tostring(value)
	end
	assert(
		#a == #b,
		label .. ": expected " .. #b .. " entries, got " .. #a .. " (" .. table.concat(shown, ",") .. ")"
	)
	for i = 1, #b do
		assert(
			a[i] == b[i],
			label .. ": entry " .. i .. " is " .. tostring(a[i]) .. ", expected " .. tostring(b[i])
		)
	end
end

-- Runs PlayerLoadGate.run against a fake player whose attributes and callbacks are logged.
type Harness = {
	log: { string },
	attrs: { [string]: any },
	applied: { any },
	present: boolean,
	gate: any,
	ticket: number,
	world: World,
}

local function harness(mod: any, isStudio: boolean): Harness
	local h = {} :: Harness
	h.log = {}
	h.attrs = {}
	h.applied = {}
	h.present = true
	h.world = newWorld()
	h.gate = mod.new({ isStudio = isStudio })
	h.ticket = h.gate.begin(KEY)
	return h
end

type Overrides = { apply: ((any) -> any)?, validate: ((any) -> boolean)? }

local function runLoad(
	mod: any,
	h: Harness,
	getAsync: () -> any,
	unavailable: boolean?,
	overrides: Overrides?
): (string, boolean, any)
	local over: Overrides = overrides or {}
	return mod.run(h.gate, KEY, h.ticket, {
		schedule = h.world.schedule,
		deadlineSeconds = 6,
		getAsync = getAsync,
		sleep = h.world.sleep,
		now = h.world.now,
		isPresent = function(): boolean
			return h.present
		end,
		isUnavailable = function(): boolean
			return unavailable == true
		end,
		publish = function(state: string, canSave: boolean)
			h.attrs.EldoriaCanSave = canSave
			table.insert(h.log, "CanSave=" .. tostring(canSave))
			h.attrs.EldoriaLoadState = state
			table.insert(h.log, "LoadState=" .. state)
		end,
		validate = over.validate,
		apply = function(data: any): any
			table.insert(h.applied, data or "nil")
			table.insert(h.log, "apply")
			if over.apply then
				return over.apply(data)
			end
			h.attrs.HasSavedRace = type(data) == "table" and data.Race ~= nil
			return {
				ok = true,
				fired = { inventory = false, race = h.attrs.HasSavedRace, equipped = 0 },
			}
		end,
		noSavedData = function()
			h.attrs.HasSavedRace = false
			table.insert(h.log, "noSaved")
		end,
		onFailed = function(outcome: string)
			table.insert(h.log, "failed:" .. outcome)
		end,
	})
end

-- Fake dependencies for applyLoadedProfile: every send, warning and scheduling call is logged.
type ApplyFake = {
	log: { string },
	warns: { string },
	hasSavedRace: { boolean },
	delays: { () -> () },
	spawns: number,
	deps: { [string]: any },
}

local function applyFake(options: { [string]: any }?): ApplyFake
	local opts: { [string]: any } = options or {} :: { [string]: any }
	local f = {} :: ApplyFake
	f.log = {}
	f.warns = {}
	f.hasSavedRace = {}
	f.delays = {}
	f.spawns = 0
	local function failing(name: string): boolean
		return opts.throw == name
	end
	local deps: { [string]: any } = {
		label = "Tester",
		warn = function(message: string)
			table.insert(f.warns, message)
		end,
		fireInventory = function(_inventory: any)
			if failing("inventory") then
				error("inventory bridge failed")
			end
			table.insert(f.log, "inventory")
		end,
		fireRace = function(race: any)
			if failing("race") then
				error("race bridge failed")
			end
			table.insert(f.log, "race:" .. tostring(race))
		end,
		fireEquipped = function(itemId: any)
			if failing("equipped") and itemId == opts.throwItem then
				error("equip bridge failed")
			end
			table.insert(f.log, "equip:" .. tostring(itemId))
		end,
		isValidRace = function(race: any): boolean
			return race == "Elf" or race == "Dwarf" or race == "Human" or race == "Orc"
		end,
		setHasSavedRace = function(sent: boolean)
			table.insert(f.hasSavedRace, sent)
		end,
		makeVector = function(x: number, y: number, z: number): any
			if failing("vector") then
				error("Vector3.new failed")
			end
			return { x, y, z }
		end,
		connectCharacterAdded = function(_handler: any): any
			if failing("connect") then
				error("connect failed")
			end
			table.insert(f.log, "connect")
			if opts.nilConnection then
				return nil
			end
			return "conn"
		end,
		currentCharacter = function(): any
			return opts.character
		end,
		spawn = function(fn: (any) -> (), character: any)
			f.spawns += 1
			fn(character)
		end,
		delay = function(seconds: number, fn: () -> ())
			table.insert(f.log, "delay:" .. seconds)
			table.insert(f.delays, fn)
		end,
		disconnect = function(connection: any)
			table.insert(f.log, "disconnect:" .. tostring(connection))
		end,
		awaitRoot = function(_character: any): boolean
			return true
		end,
		teleport = function(character: any, target: any)
			table.insert(f.log, "teleport:" .. tostring(character) .. "@" .. table.concat(target, ","))
		end,
	}
	for name, value in pairs(opts.deps or {}) do
		deps[name] = value
	end
	if opts.missing then
		deps[opts.missing] = nil
	end
	f.deps = deps
	return f
end

local function noSends(f: ApplyFake, label: string)
	for _, entry in ipairs(f.log) do
		assert(
			not (string.find(entry, "inventory", 1, true) or string.find(entry, "race:", 1, true))
				and not string.find(entry, "equip:", 1, true),
			label .. ": unexpected send " .. entry
		)
	end
end

local OUTCOMES = { "data", "none", "unavailable", "error", "invalid", "cancelled", "timeout" }
-- outcome -> { live state, live canSave, studio state, studio canSave }; nil state = no transition.
local MAPPING: { [string]: { any } } = {
	data = { "Ready", true, "Ready", true },
	none = { "Ready", true, "Ready", true },
	unavailable = { "Failed", false, "Ready", false },
	error = { "Failed", false, "Failed", false },
	invalid = { "Failed", false, "Failed", false },
	timeout = { "Failed", false, "Failed", false },
	cancelled = { false, false, false, false },
}

local cases: { Case } = {
	{
		name = "load gate: begin is Loading, data completes to Ready with canSave",
		run = function(s)
			local gate = s.gate.new({ isStudio = false })
			assert(gate.state(KEY) == nil and not gate.isReady(KEY) and not gate.canSave(KEY), "unknown key")
			local ticket = gate.begin(KEY)
			assert(gate.state(KEY) == "Loading" and gate.isPending(KEY, ticket), "begin must be Loading")
			assert(not gate.isReady(KEY) and not gate.canSave(KEY), "Loading is neither ready nor savable")
			assert(gate.complete(KEY, ticket, "data") == true, "current ticket must complete")
			assert(gate.state(KEY) == "Ready" and gate.isReady(KEY) and gate.canSave(KEY), "Ready + canSave")
			assert(not gate.isPending(KEY, ticket), "no longer pending")
		end,
	},
	{
		name = "load gate: complete is idempotent and forward-only",
		run = function(s)
			local gate = s.gate.new({ isStudio = false })
			local ticket = gate.begin(KEY)
			assert(gate.complete(KEY, ticket, "timeout"), "timeout completes")
			for _, outcome in ipairs(OUTCOMES) do
				assert(
					gate.complete(KEY, ticket, outcome) == false,
					"terminal state must not move: " .. outcome
				)
			end
			assert(gate.state(KEY) == "Failed" and not gate.canSave(KEY), "stays Failed")
			local t2 = gate.begin(KEY + 1)
			assert(gate.complete(KEY + 1, t2, "none") and not gate.complete(KEY + 1, t2, "none"), "once only")
			assert(gate.state(KEY + 1) == "Ready", "stays Ready")
		end,
	},
	{
		name = "load gate: stale ticket after re-begin is ignored",
		run = function(s)
			local gate = s.gate.new({ isStudio = false })
			local old = gate.begin(KEY)
			local new = gate.begin(KEY)
			assert(old ~= new, "re-begin issues a new ticket")
			assert(gate.complete(KEY, old, "data") == false, "stale complete must be refused")
			assert(gate.state(KEY) == "Loading", "stale complete must not change state")
			assert(gate.release(KEY, old) == false and gate.state(KEY) == "Loading", "stale release ignored")
			assert(gate.complete(KEY, new, "error") == true and gate.state(KEY) == "Failed", "current wins")
			assert(gate.complete(KEY + 7, new, "data") == false, "ticket of another key is refused")
		end,
	},
	{
		name = "load gate: outcome mapping table, live versus Studio",
		run = function(s)
			for index, isStudio in ipairs({ false, true }) do
				for _, outcome in ipairs(OUTCOMES) do
					local expected = MAPPING[outcome]
					local wantState = expected[index * 2 - 1]
					local wantSave = expected[index * 2]
					local state, canSave = s.gate.resolve(outcome, isStudio)
					local label = outcome .. (if isStudio then " (Studio)" else " (live)")
					assert((state or false) == wantState and canSave == wantSave, "resolve " .. label)
					local gate = s.gate.new({ isStudio = isStudio })
					local ticket = gate.begin(KEY)
					assert(gate.complete(KEY, ticket, outcome) == (wantState ~= false), "complete " .. label)
					assert(gate.state(KEY) == (wantState or "Loading"), "state " .. label)
					assert(gate.canSave(KEY) == wantSave, "canSave " .. label)
				end
			end
		end,
	},
	{
		name = "load gate: cancelled causes no transition; release clears only the current ticket",
		run = function(s)
			local gate = s.gate.new({ isStudio = true })
			local ticket = gate.begin(KEY)
			assert(gate.complete(KEY, ticket, "cancelled") == false, "cancelled returns false")
			assert(gate.state(KEY) == "Loading" and gate.isPending(KEY, ticket), "cancelled leaves Loading")
			assert(gate.release(KEY, ticket) == true and gate.state(KEY) == nil, "release clears")
			assert(gate.complete(KEY, ticket, "data") == false, "complete after release is refused")
			assert(gate.release(KEY, ticket) == false, "second release is a no-op")
		end,
	},
	{
		name = "load gate: unknown outcomes and non-number keys are rejected",
		run = function(s)
			local gate = s.gate.new({ isStudio = false })
			local ticket = gate.begin(KEY)
			assert(not pcall(gate.complete, KEY, ticket, "ok"), "unknown outcome must error")
			assert(not pcall(s.gate.resolve, nil, false), "nil outcome must error")
			assert(gate.state(KEY) == "Loading", "error leaves state unchanged")
			assert(not pcall(gate.begin, "p_101"), "string key must error")
		end,
	},
	{
		name = "loadWithRetry: success on the first attempt, no sleep",
		run = function(s)
			local world = newWorld()
			local getAsync, calls = scriptedRead(world, { { value = { Race = "Elf" } } })
			local outcome, data = s.gate.loadWithRetry({
				getAsync = getAsync,
				sleep = world.sleep,
				now = world.now,
				isActive = function(): boolean
					return true
				end,
			})
			assert(outcome == "data" and data.Race == "Elf", "data returned")
			assert(calls() == 1 and #world.sleeps == 0, "one call, no sleep")
		end,
	},
	{
		name = "loadWithRetry: success on the 2nd and 3rd attempt waits exactly 1 then 2",
		run = function(s)
			for failures = 1, 2 do
				local world = newWorld()
				local steps: { Step } = {}
				for _ = 1, failures do
					table.insert(steps, { throws = true })
				end
				table.insert(steps, { value = {} })
				local getAsync, calls = scriptedRead(world, steps)
				local outcome = s.gate.loadWithRetry({
					getAsync = getAsync,
					sleep = world.sleep,
					now = world.now,
					isActive = function(): boolean
						return true
					end,
				})
				assert(outcome == "data" and calls() == failures + 1, "success after " .. failures)
				sameList(world.sleeps, if failures == 1 then { 1 } else { 1, 2 }, "backoff")
			end
		end,
	},
	{
		name = "loadWithRetry: exhaustion is error (bounded to 3), unavailable only when known",
		run = function(s)
			for _, unavailable in ipairs({ false, true }) do
				local world = newWorld()
				local getAsync, calls = scriptedRead(world, { { throws = true } })
				local outcome = s.gate.loadWithRetry({
					getAsync = getAsync,
					sleep = world.sleep,
					now = world.now,
					isActive = function(): boolean
						return true
					end,
					isUnavailable = function(): boolean
						return unavailable
					end,
				})
				assert(outcome == (if unavailable then "unavailable" else "error"), "exhausted outcome")
				assert(calls() == 3, "exactly three attempts")
				sameList(world.sleeps, { 1, 2 }, "backoff")
			end
			-- A success is never reported as unavailable.
			local world = newWorld()
			local getAsync = scriptedRead(world, { { value = nil } })
			local outcome = s.gate.loadWithRetry({
				getAsync = getAsync,
				sleep = world.sleep,
				now = world.now,
				isActive = function(): boolean
					return true
				end,
				isUnavailable = function(): boolean
					return true
				end,
			})
			assert(outcome == "none", "nil read is a new player")
		end,
	},
	{
		name = "loadWithRetry: non-table data is invalid",
		run = function(s)
			for _, value in ipairs({ "corrupt", 42, true } :: { any }) do
				local world = newWorld()
				local getAsync = scriptedRead(world, { { value = value } })
				local outcome, data = s.gate.loadWithRetry({
					getAsync = getAsync,
					sleep = world.sleep,
					now = world.now,
					isActive = function(): boolean
						return true
					end,
				})
				assert(outcome == "invalid" and data == nil, "invalid for " .. tostring(value))
			end
		end,
	},
	{
		name = "loadWithRetry: stops retrying once isActive is false (timeout during backoff)",
		run = function(s)
			local world = newWorld()
			local active = true
			world.schedule(0.5, function()
				active = false
			end)
			local getAsync, calls = scriptedRead(world, { { throws = true } })
			local outcome = s.gate.loadWithRetry({
				getAsync = getAsync,
				sleep = world.sleep,
				now = world.now,
				isActive = function(): boolean
					return active
				end,
			})
			assert(outcome == "cancelled", "inactive ticket ends the load")
			assert(calls() == 1, "no further DataStore call after the ticket is used up")
			-- A result that arrives after isActive turned false is discarded.
			local world2 = newWorld()
			local active2 = true
			world2.schedule(1, function()
				active2 = false
			end)
			local late = scriptedRead(world2, { { took = 2, value = { Race = "Orc" } } })
			local outcome2, data2 = s.gate.loadWithRetry({
				getAsync = late,
				sleep = world2.sleep,
				now = world2.now,
				isActive = function(): boolean
					return active2
				end,
			})
			assert(outcome2 == "cancelled" and data2 == nil, "late data is discarded")
		end,
	},
	{
		name = "loadWithRetry: deadline stops new attempts; attempts are bounded",
		run = function(s)
			local world = newWorld()
			local getAsync, calls = scriptedRead(world, { { took = 4, throws = true } })
			local outcome = s.gate.loadWithRetry({
				getAsync = getAsync,
				sleep = world.sleep,
				now = world.now,
				isActive = function(): boolean
					return true
				end,
				deadline = 6,
			})
			assert(outcome == "timeout" and calls() == 2, "no attempt starts at or after the deadline")
			for _, attempts in ipairs({ 0, 11, 1.5 }) do
				assert(not pcall(s.gate.loadWithRetry, {
					getAsync = getAsync,
					sleep = world.sleep,
					now = world.now,
					isActive = function(): boolean
						return true
					end,
					attempts = attempts,
				}), "attempts " .. attempts .. " must be rejected")
			end
		end,
	},
	{
		name = "load run: success before the deadline wins; apply, CanSave, Ready last; watchdog no-op",
		run = function(s)
			local h = harness(s.gate, false)
			local getAsync = scriptedRead(h.world, { { took = 0.3, value = { Race = "Dwarf" } } })
			local outcome, transitioned = runLoad(s.gate, h, getAsync)
			assert(outcome == "data" and transitioned, "data applied")
			sameList(
				h.log,
				{ "CanSave=false", "LoadState=Loading", "apply", "CanSave=true", "LoadState=Ready" },
				"order"
			)
			h.world.advance(10)
			assert(
				#h.log == 5 and h.attrs.EldoriaLoadState == "Ready",
				"watchdog must be a no-op after Ready"
			)
			assert(h.gate.state(KEY) == "Ready" and h.gate.canSave(KEY), "gate Ready")
		end,
	},
	{
		name = "load run: late success after timeout is discarded and attributes stay Failed",
		run = function(s)
			local h = harness(s.gate, false)
			local getAsync, calls = scriptedRead(h.world, { { took = 7, value = { Race = "Elf" } } })
			local outcome, transitioned = runLoad(s.gate, h, getAsync)
			assert(not transitioned, "late result must not transition")
			assert(outcome == "cancelled", "late result reported as discarded, got " .. outcome)
			assert(#h.applied == 0, "late data must never be applied")
			sameList(h.log, {
				"CanSave=false",
				"LoadState=Loading",
				"noSaved",
				"CanSave=false",
				"LoadState=Failed",
				"failed:timeout",
			}, "timeout order")
			assert(
				h.attrs.HasSavedRace == false and h.attrs.EldoriaCanSave == false,
				"no saved race, no save"
			)
			assert(h.gate.state(KEY) == "Failed" and calls() == 1, "Failed, single call")
		end,
	},
	{
		name = "load run: timeout during backoff spends no further DataStore call",
		run = function(s)
			local h = harness(s.gate, false)
			local getAsync, calls = scriptedRead(h.world, { { took = 2, throws = true } })
			local outcome = runLoad(s.gate, h, getAsync)
			-- t=2 fail, sleep 1 -> t=3, t=5 fail, sleep 2 -> watchdog at t=6 consumes the ticket.
			assert(outcome == "cancelled" and calls() == 2, "stopped after the watchdog, calls " .. calls())
			assert(
				h.attrs.EldoriaLoadState == "Failed" and h.log[#h.log] == "failed:timeout",
				"timeout Failed"
			)
		end,
	},
	{
		name = "load run: player leaving mid-load is cancelled with no transition and nothing applied",
		run = function(s)
			local h = harness(s.gate, false)
			local function getAsync(): any
				h.world.advance(0.5)
				-- Wiring: AncestryChanged -> Parent nil -> release(ticket).
				h.present = false
				h.gate.release(KEY, h.ticket)
				return { Race = "Elf" }
			end
			local outcome, transitioned = runLoad(s.gate, h, getAsync)
			assert(outcome == "cancelled" and not transitioned, "cancelled")
			sameList(h.log, { "CanSave=false", "LoadState=Loading" }, "only Loading published")
			h.world.advance(10)
			assert(#h.log == 2 and #h.applied == 0, "watchdog after leave is a no-op")
			assert(h.gate.state(KEY) == nil, "entry released")
		end,
	},
	{
		name = "load run: invalid data fails, is never applied and kicks (onFailed)",
		run = function(s)
			local h = harness(s.gate, false)
			local getAsync = scriptedRead(h.world, { { value = "not a table" } })
			local outcome, transitioned = runLoad(s.gate, h, getAsync)
			assert(outcome == "invalid" and transitioned, "invalid transitions to Failed")
			assert(#h.applied == 0 and h.attrs.HasSavedRace == false, "nothing applied")
			assert(h.attrs.EldoriaCanSave == false and h.log[#h.log] == "failed:invalid", "Failed, no save")
			assert(h.log[#h.log - 1] == "LoadState=Failed", "LoadState published before onFailed")
		end,
	},
	{
		name = "load run: unavailable is Ready without saves in Studio and Failed live",
		run = function(s)
			local studio = harness(s.gate, true)
			local getAsync = scriptedRead(studio.world, { { throws = true } })
			assert(runLoad(s.gate, studio, getAsync, true) == "unavailable", "studio outcome")
			sameList(
				studio.log,
				{ "CanSave=false", "LoadState=Loading", "noSaved", "CanSave=false", "LoadState=Ready" },
				"studio order"
			)
			assert(#studio.applied == 0 and studio.attrs.HasSavedRace == false, "no saved race in Studio")
			local live = harness(s.gate, false)
			local getAsync2 = scriptedRead(live.world, { { throws = true } })
			assert(runLoad(s.gate, live, getAsync2, true) == "unavailable", "live outcome")
			assert(
				live.attrs.EldoriaLoadState == "Failed" and live.log[#live.log] == "failed:unavailable",
				"live"
			)
		end,
	},
	{
		name = "load run: new player (none) applies nil and is Ready with canSave",
		run = function(s)
			local h = harness(s.gate, false)
			local getAsync = scriptedRead(h.world, { { value = nil } })
			assert(runLoad(s.gate, h, getAsync) == "none", "none")
			assert(#h.applied == 1 and h.applied[1] == "nil", "apply(nil) once")
			assert(h.attrs.EldoriaLoadState == "Ready" and h.attrs.EldoriaCanSave == true, "Ready + CanSave")
		end,
	},
	{
		name = "load gate: fail moves Ready to Failed for the current ticket only, idempotent",
		run = function(s)
			local gate = s.gate.new({ isStudio = false })
			local ticket = gate.begin(KEY)
			assert(
				gate.fail(KEY, ticket, "apply") == false and gate.state(KEY) == "Loading",
				"Loading not failed"
			)
			assert(gate.complete(KEY, ticket, "data"), "Ready")
			assert(gate.fail(KEY, ticket + 99, "apply") == false, "unknown ticket ignored")
			assert(gate.state(KEY) == "Ready" and gate.canSave(KEY), "stays Ready after ignored fail")
			assert(gate.fail(KEY, ticket, "apply") == true, "current ticket fails")
			assert(gate.state(KEY) == "Failed" and not gate.canSave(KEY) and not gate.isReady(KEY), "Failed")
			assert(gate.fail(KEY, ticket, "apply") == false and gate.state(KEY) == "Failed", "idempotent")
			for _, outcome in ipairs(OUTCOMES) do
				assert(gate.complete(KEY, ticket, outcome) == false, "no move after fail: " .. outcome)
			end
			-- Stale ticket after a re-begin: ignored, the new generation is untouched.
			local old = gate.begin(KEY + 1)
			assert(gate.complete(KEY + 1, old, "none"), "old Ready")
			local new = gate.begin(KEY + 1)
			assert(gate.complete(KEY + 1, new, "data"), "new Ready")
			assert(gate.fail(KEY + 1, old, "apply") == false, "stale fail returns false")
			assert(gate.state(KEY + 1) == "Ready" and gate.canSave(KEY + 1), "new generation untouched")
			assert(not pcall(gate.fail, KEY + 1, new, nil), "reason must be a string")
		end,
	},
	{
		name = "load run: apply throws -> Failed, canSave false, attributes Failed, never Ready",
		run = function(s)
			local h = harness(s.gate, true)
			local getAsync = scriptedRead(h.world, { { value = { Race = "Elf" } } })
			local outcome, transitioned, result = runLoad(s.gate, h, getAsync, false, {
				apply = function(_data: any): any
					error("Vector3.new: bad argument")
				end,
			})
			assert(outcome == "data" and transitioned, "data transitioned")
			assert(type(result) == "table" and result.ok == false and result.fired.race == false, "result")
			sameList(h.log, {
				"CanSave=false",
				"LoadState=Loading",
				"apply",
				"noSaved",
				"CanSave=false",
				"LoadState=Failed",
				"failed:apply",
			}, "apply-throw order")
			assert(h.gate.state(KEY) == "Failed" and not h.gate.canSave(KEY), "gate Failed")
			assert(h.attrs.EldoriaLoadState == "Failed" and h.attrs.EldoriaCanSave == false, "attributes")
			assert(h.attrs.HasSavedRace == false, "no race sent -> HasSavedRace false")
			for _, entry in ipairs(h.log) do
				assert(entry ~= "LoadState=Ready", "Ready must never be published after an apply error")
			end
		end,
	},
	{
		name = "load run: part-way apply failure fails closed; a sent race keeps HasSavedRace",
		run = function(s)
			local h = harness(s.gate, false)
			local getAsync =
				scriptedRead(h.world, { { value = { Race = "Elf", EquippedTools = { "a", "b" } } } })
			local _, transitioned, result = runLoad(s.gate, h, getAsync, false, {
				apply = function(_data: any): any
					h.attrs.HasSavedRace = true
					return {
						ok = false,
						fired = { inventory = true, race = true, equipped = 1 },
						stage = "equipped",
						err = "equip bridge failed",
					}
				end,
			})
			assert(transitioned and result.ok == false and result.fired.equipped == 1, "partial result")
			sameList(h.log, {
				"CanSave=false",
				"LoadState=Loading",
				"apply",
				"CanSave=false",
				"LoadState=Failed",
				"failed:apply",
			}, "partial order (no noSaved)")
			assert(h.attrs.HasSavedRace == true, "race was sent: HasSavedRace kept")
			assert(h.gate.state(KEY) == "Failed" and not h.gate.canSave(KEY), "fail closed")
			-- A non-table / missing result is a failure too (fail closed).
			local h2 = harness(s.gate, false)
			local _, _, result2 = runLoad(s.gate, h2, scriptedRead(h2.world, { { value = {} } }), false, {
				apply = function(_data: any): any
					return nil
				end,
			})
			assert(result2.ok == false and h2.attrs.EldoriaLoadState == "Failed", "nil result fails closed")
		end,
	},
	{
		name = "load run: after fail a watchdog and a release publish nothing and apply nothing",
		run = function(s)
			local h = harness(s.gate, false)
			local getAsync = scriptedRead(h.world, { { took = 0.5, value = { Race = "Elf" } } })
			runLoad(s.gate, h, getAsync, false, {
				apply = function(_data: any): any
					error("boom")
				end,
			})
			local logged, applied = #h.log, #h.applied
			h.world.advance(10)
			assert(#h.log == logged and #h.applied == applied, "watchdog after fail: no publish, no apply")
			assert(h.gate.release(KEY, h.ticket) == true, "release clears the entry")
			h.world.advance(10)
			assert(#h.log == logged and #h.applied == applied, "release after fail: no publish, no apply")
		end,
	},
	{
		name = "load run: malformed shape (corrupt/NaN/inf Position, wrong types) is invalid, never applied",
		run = function(s)
			local nan = 0 / 0
			for index, value in
				ipairs({
					{ Position = { "x" :: any, 1, 2 } },
					{ Position = { nan, 1, 2 } },
					{ Position = { 1, math.huge, 2 } },
					{ Position = { 1, 2, -math.huge } },
					{ Position = { 1, 2 } },
					{ Position = "here" },
					{ Race = 5 },
					{ Inventory = "lots" },
					{ Inventory = { Wood = nan } },
					{ EquippedTools = "Sword" },
					{ EquippedTools = { {} } },
				} :: { any })
			do
				local h = harness(s.gate, false)
				local outcome, transitioned =
					runLoad(s.gate, h, scriptedRead(h.world, { { value = value } }), false, {
						validate = s.gate.validateProfileShape,
					})
				assert(outcome == "invalid" and transitioned, "case " .. index .. " invalid")
				assert(#h.applied == 0 and h.attrs.HasSavedRace == false, "case " .. index .. " not applied")
				assert(
					h.gate.state(KEY) == "Failed" and not h.gate.canSave(KEY),
					"case " .. index .. " Failed"
				)
				assert(h.log[#h.log] == "failed:invalid", "case " .. index .. " onFailed")
			end
		end,
	},
	{
		name = "load run: a throwing validator means invalid; valid and missing-field data pass",
		run = function(s)
			local h = harness(s.gate, false)
			local outcome = runLoad(s.gate, h, scriptedRead(h.world, { { value = {} } }), false, {
				validate = function(_data: any): boolean
					error("validator broke")
				end,
			})
			assert(outcome == "invalid" and #h.applied == 0, "throw -> invalid")
			for index, value in
				ipairs({
					{},
					{ Race = "Elf" },
					{ Unknown = true, Extra = { 1, 2 } },
					{
						Inventory = { Wood = 3, Note = "x" },
						Race = "Orc",
						EquippedTools = { "Sword", 7 :: any },
						Position = { 1, -2.5, 3 },
					},
				} :: { any })
			do
				assert(s.gate.validateProfileShape(value) == true, "valid case " .. index)
				local ok = runLoad(s.gate, harness(s.gate, false), function(): any
					return value
				end, false, { validate = s.gate.validateProfileShape })
				assert(ok == "data", "valid case " .. index .. " loads")
			end
			assert(s.gate.validateProfileShape("x") == false, "non-table invalid")
		end,
	},
	{
		name = "applyLoadedProfile: race sent only when applicable; HasSavedRace true iff sent",
		run = function(s)
			local f = applyFake()
			local result = s.gate.applyLoadedProfile({ Inventory = { Wood = 1 }, Race = "Elf" }, f.deps)
			assert(result.ok and result.fired.inventory and result.fired.race, "both sent")
			sameList(f.log, { "inventory", "race:Elf" }, "send order")
			sameList(f.hasSavedRace, { true }, "HasSavedRace true once")
			-- No race field: not sent, HasSavedRace false.
			local f2 = applyFake()
			local r2 = s.gate.applyLoadedProfile({ Inventory = {} }, f2.deps)
			assert(r2.ok and not r2.fired.race and #f2.warns == 0, "no race, no warning")
			sameList(f2.hasSavedRace, { false }, "HasSavedRace false")
			-- New player (nil): nothing sent, HasSavedRace false.
			local f3 = applyFake()
			local r3 = s.gate.applyLoadedProfile(nil, f3.deps)
			assert(r3.ok and #f3.log == 0, "nil sends nothing")
			sameList(f3.hasSavedRace, { false }, "new player HasSavedRace false")
		end,
	},
	{
		name = "applyLoadedProfile: missing race bridge or invalid race id warns and does not send",
		run = function(s)
			local f = applyFake({ missing = "fireRace" })
			local r = s.gate.applyLoadedProfile({ Race = "Elf", Inventory = {} }, f.deps)
			assert(r.ok and not r.fired.race and r.fired.inventory, "inventory only")
			assert(#f.warns == 1 and string.find(f.warns[1], "bridge missing", 1, true), "bridge warning")
			sameList(f.hasSavedRace, { false }, "HasSavedRace false without bridge")
			local f2 = applyFake()
			local r2 = s.gate.applyLoadedProfile({ Race = "Dragon" }, f2.deps)
			assert(r2.ok and not r2.fired.race and #f2.log == 0, "invalid race not sent")
			assert(#f2.warns == 1 and string.find(f2.warns[1], "invalid race Dragon", 1, true), "warns")
			sameList(f2.hasSavedRace, { false }, "HasSavedRace false for invalid race")
		end,
	},
	{
		name = "applyLoadedProfile: a prepare failure sends nothing",
		run = function(s)
			for _, case in
				ipairs({
					{ data = { Race = "Elf", Inventory = {}, Position = { 0 / 0, 1, 2 } } },
					{ data = { Race = "Elf", Inventory = {}, Position = { 1, 2, 3 } }, throw = "vector" },
					{ data = "corrupt" },
					{
						data = { Race = "Elf", Inventory = {} },
						deps = {
							isValidRace = function(): boolean
								error("RaceData broke")
							end,
						},
					},
				} :: { any })
			do
				local f = applyFake({ throw = case.throw, deps = case.deps })
				local r = s.gate.applyLoadedProfile(case.data, f.deps)
				assert(r.ok == false and r.stage == "prepare", "prepare failure reported")
				assert(not r.fired.inventory and not r.fired.race and r.fired.equipped == 0, "nothing fired")
				noSends(f, "prepare")
				sameList(f.hasSavedRace, { false }, "HasSavedRace false")
			end
		end,
	},
	{
		name = "applyLoadedProfile: race send throws after inventory was sent -> partial, race false",
		run = function(s)
			local f = applyFake({ throw = "race" })
			local r =
				s.gate.applyLoadedProfile({ Inventory = {}, Race = "Elf", EquippedTools = { "a" } }, f.deps)
			assert(r.ok == false and r.stage == "race", "race stage failure")
			assert(r.fired.inventory == true and r.fired.race == false and r.fired.equipped == 0, "partial")
			sameList(f.log, { "inventory" }, "nothing after the failed race send")
			sameList(f.hasSavedRace, { false }, "HasSavedRace false after the race send threw")
			-- Inventory send throws first: nothing else is sent.
			local f2 = applyFake({ throw = "inventory" })
			local r2 = s.gate.applyLoadedProfile({ Inventory = {}, Race = "Elf" }, f2.deps)
			assert(
				r2.stage == "inventory" and not r2.fired.inventory and not r2.fired.race,
				"inventory stage"
			)
			assert(#f2.log == 0, "no send after the inventory failure")
		end,
	},
	{
		name = "applyLoadedProfile: equipped count on a part-way failure; race stays sent",
		run = function(s)
			local f = applyFake({ throw = "equipped", throwItem = "c" })
			local r =
				s.gate.applyLoadedProfile({ Race = "Orc", EquippedTools = { "a", "b", "c", "d" } }, f.deps)
			assert(r.ok == false and r.stage == "equipped", "equipped stage")
			assert(r.fired.race == true and r.fired.equipped == 2, "two tools sent before the failure")
			sameList(f.log, { "race:Orc", "equip:a", "equip:b" }, "send order")
			sameList(f.hasSavedRace, { true }, "race was sent: HasSavedRace true (set once)")
		end,
	},
	{
		name = "applyLoadedProfile: teleport hook, 30 s disconnect only for a real connection",
		run = function(s)
			local f = applyFake({ character = "char1" })
			local r = s.gate.applyLoadedProfile({ Position = { 1, 2, 3 } }, f.deps)
			assert(r.ok, "position scheduled")
			sameList(f.log, { "connect", "teleport:char1@1,2,3", "delay:30" }, "hook, current char, delay")
			f.delays[1]()
			assert(f.log[#f.log] == "disconnect:conn", "delay disconnects the hook")
			-- Nil connection: no 30 s disconnect armed.
			local f2 = applyFake({ nilConnection = true })
			assert(s.gate.applyLoadedProfile({ Position = { 1, 2, 3 } }, f2.deps).ok, "nil connection ok")
			assert(#f2.delays == 0, "no disconnect delay without a connection")
			-- Connect throws: position stage fails, no delay, earlier sends reported.
			local f3 = applyFake({ throw = "connect" })
			local r3 = s.gate.applyLoadedProfile({ Race = "Elf", Position = { 1, 2, 3 } }, f3.deps)
			assert(r3.ok == false and r3.stage == "position" and r3.fired.race, "position stage failure")
			assert(#f3.delays == 0, "no disconnect delay after a failed connect")
		end,
	},
	{
		name = "load run + applyLoadedProfile: corrupt Position without validator fails closed, nothing sent",
		run = function(s)
			local h = harness(s.gate, false)
			local f = applyFake()
			local _, transitioned, result = runLoad(
				s.gate,
				h,
				scriptedRead(h.world, { { value = { Race = "Elf", Inventory = {}, Position = { "x" } } } }),
				false,
				{
					apply = function(data: any): any
						return s.gate.applyLoadedProfile(data, f.deps)
					end,
				}
			)
			assert(transitioned and result.ok == false and result.stage == "prepare", "prepare failure")
			noSends(f, "corrupt position")
			assert(h.attrs.EldoriaLoadState == "Failed" and h.gate.state(KEY) == "Failed", "Failed")
		end,
	},
	{
		name = "load gate module is pure: no Instance, service, task or require access, no write calls",
		run = function(s)
			local text = s.io.read(GATE_SOURCE)
			for _, needle in ipairs({
				"game:",
				"game.",
				"require(",
				"Instance.",
				"task.",
				"wait(",
				"GetService",
				"SetAsync",
				"UpdateAsync",
				"RemoveAsync",
			}) do
				assert(not string.find(text, needle, 1, true), "PlayerLoadGate must not contain " .. needle)
			end
		end,
	},
	{
		-- Static scan only: the wiring is not executed in Lune (no Studio run).
		name = "persistence wiring: load gate attributes, watchdog, Kick guard, task.spawn loop, read-only",
		run = function(s)
			local text = s.io.read(PERSISTENCE)
			local function at(needle: string): number
				local found = string.find(text, needle, 1, true)
				assert(found, "persistence lacks " .. needle)
				return found :: number
			end
			at("local PlayerLoadGate = require(script.Parent.PlayerLoadGate)")
			at("local LOAD_DEADLINE_SECONDS = 6\n")
			at("deadlineSeconds = LOAD_DEADLINE_SECONDS,")
			at("schedule = function(seconds, fn)\n\t\t\ttask.delay(seconds, fn)\n\t\tend,")
			-- Store obtained inside each retried attempt.
			at("getAsync = function()\n\t\t\tlocal store = DataStoreService:GetDataStore(STORE_NAME)")
			-- Publish order: CanSave first, LoadState last.
			local canSave = at('player:SetAttribute("EldoriaCanSave", canSave)')
			local loadState = at('player:SetAttribute("EldoriaLoadState", state)')
			assert(canSave < loadState, "EldoriaLoadState must be set after EldoriaCanSave")
			at('player:SetAttribute("HasSavedRace", false)')
			-- AncestryChanged first, then begin, then the pre-yield Parent check, then the load.
			local conn = at("player.AncestryChanged:Connect(")
			local begin = at("ticket = gate.begin(userKey)")
			local check = string.find(text, "if player.Parent == nil then", begin, true)
			local run = at("PlayerLoadGate.run(gate, userKey, ticket,")
			assert(conn < begin and check and check < run, "AncestryChanged -> begin -> Parent check -> run")
			-- Kick only on live servers, exactly once.
			local _, kicks = string.gsub(text, ":Kick%(", "")
			assert(kicks == 1, "exactly one Kick call")
			local kick = at("player:Kick(")
			local guard =
				string.find(text, "if not RunService:IsStudio() then\n\t\t\t\tplayer:Kick(", 1, true)
			assert(guard and guard < kick and kick - guard < 60, "Kick must be guarded by not IsStudio")
			-- Existing players load concurrently.
			at("for _, player in ipairs(Players:GetPlayers()) do\n\ttask.spawn(onPlayerAdded, player)\nend")
			-- Read-only.
			for _, needle in ipairs({
				"SetAsync",
				"UpdateAsync",
				"RemoveAsync",
				"PlayerRemoving",
				"BindToClose",
			}) do
				assert(not string.find(text, needle, 1, true), "persistence must not contain " .. needle)
			end
			-- Data is applied only inside the run callback, through the pure applyLoadedProfile.
			assert(not string.find(text, "applyData", 1, true), "old applyData path must be gone")
			local _, applies = string.gsub(text, "PlayerLoadGate%.applyLoadedProfile%(", "")
			assert(applies == 1, "applyLoadedProfile is called only from the apply callback")
			local applyCb = at("apply = function(data)\n\t\t\treturn PlayerLoadGate.applyLoadedProfile(data,")
			assert(applyCb > run, "apply callback belongs to PlayerLoadGate.run")
			at("validate = PlayerLoadGate.validateProfileShape,")
			-- The 30 s disconnect and teleport hook are scheduled by the pure module via these deps.
			at(
				"connectCharacterAdded = function(handler)\n\t\t\treturn player.CharacterAdded:Connect(handler)"
			)
			at("delay = function(seconds, fn)\n\t\t\ttask.delay(seconds, fn)")
			at("makeVector = Vector3.new,")
			-- Relation to the profile library is documented only in docs, never in src.
			assert(not string.find(text, "Profile" .. "Store", 1, true), "no profile library mention in src")
			assert(
				not string.find(s.io.read(GATE_SOURCE), "Profile" .. "Store", 1, true),
				"no profile library mention in the gate"
			)
		end,
	},
}

return cases
