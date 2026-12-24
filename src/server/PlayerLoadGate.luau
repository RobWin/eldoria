--!strict
-- Pure per-player profile load gate (issue #12, slice 1a; groundwork for SC-01 / SC-07).
-- No Instance or service access and no requires: clock, sleep, scheduling and the DataStore read
-- are injected, so Lune tests run without real time. EldoriaPersistence.server.luau is the only
-- wiring. Saves stay OFF: this module only decides whether a READ succeeded; it never writes.
--
-- States per key (UserId): Loading -> Ready | Failed, forward-only. begin() starts a new
-- generation and returns its ticket; a later begin() supersedes the old ticket. complete() and
-- release() act only for the current ticket, so a late or stale result changes nothing.
-- Entries stay after Ready/Failed so state/isReady/canSave remain queryable for the session;
-- release() (on leave) clears them.
--
-- Outcomes:
--   data        stored table read           -> Ready, canSave true
--   none        no stored value (new player) -> Ready, canSave true
--   unavailable DataStore API known unavailable (Studio only) -> Ready, canSave false in Studio,
--               Failed elsewhere
--   error       every read attempt failed    -> Failed
--   invalid     stored value is not a table or fails validate() -> Failed (never overwritten:
--               canSave false)
--   timeout     watchdog deadline reached    -> Failed
--   cancelled   player left mid-load         -> no transition, nothing applied
-- canSave is true only for data and none. Ready does NOT mean saves are enabled: there is no
-- write path until persistence v2.
--
-- Shape: a stored table is checked by the injected validate() before complete(); a false result
-- or a throw makes it invalid (Failed, never overwritten). Apply: if applying the data errors or
-- reports failure after complete() accepted Ready, fail() moves the current ticket Ready ->
-- Failed (fail closed, also after a part-way apply), so Ready is never published after an apply
-- error. Bridge fires are fire-and-forget: a fired bridge means "sent", never "handled".

export type State = "Loading" | "Ready" | "Failed"
export type Outcome = "data" | "none" | "unavailable" | "error" | "invalid" | "cancelled" | "timeout"

export type ApplyFired = { inventory: boolean, race: boolean, equipped: number }
export type ApplyResult = { ok: boolean, fired: ApplyFired, stage: string?, err: string? }

export type ApplyDeps = {
	-- Name used in warnings (wiring: player.Name).
	label: string,
	warn: (message: string) -> (),
	-- Bridge senders; nil when the bridge is missing.
	fireInventory: ((inventory: any) -> ())?,
	fireRace: ((race: any) -> ())?,
	fireEquipped: ((itemId: any) -> ())?,
	isValidRace: (race: any) -> boolean,
	-- Reports whether the saved race was sent (wiring: HasSavedRace attribute).
	setHasSavedRace: (sent: boolean) -> (),
	-- Builds the saved position from three finite numbers (wiring: Vector3.new).
	makeVector: (x: number, y: number, z: number) -> any,
	-- Teleport scheduling (wiring: CharacterAdded, spawn, delay, root wait, PivotTo).
	connectCharacterAdded: (handler: (character: any) -> ()) -> any,
	currentCharacter: () -> any,
	spawn: (fn: (character: any) -> (), character: any) -> (),
	delay: (seconds: number, fn: () -> ()) -> (),
	disconnect: (connection: any) -> (),
	awaitRoot: (character: any) -> boolean,
	teleport: (character: any, target: any) -> (),
}

export type Gate = {
	begin: (key: number) -> number,
	complete: (key: number, ticket: number, outcome: Outcome) -> boolean,
	fail: (key: number, ticket: number, reason: string) -> boolean,
	release: (key: number, ticket: number) -> boolean,
	isPending: (key: number, ticket: number) -> boolean,
	isCurrent: (key: number, ticket: number) -> boolean,
	state: (key: number) -> State?,
	isReady: (key: number) -> boolean,
	canSave: (key: number) -> boolean,
}

export type LoadOptions = {
	-- Performs ONE read attempt (obtain the store inside it, so a transient store failure is
	-- retried); may throw. Returns the stored value or nil.
	getAsync: () -> any,
	sleep: (seconds: number) -> (),
	now: () -> number,
	-- False once the ticket is used up (timeout) or the player left: stop, spend no more budget.
	isActive: () -> boolean,
	attempts: number?,
	backoff: { number }?,
	-- Absolute deadline on the now() clock; no new attempt starts at or after it.
	deadline: number?,
	-- True only when the DataStore API is known unavailable in Studio.
	isUnavailable: (() -> boolean)?,
}

export type RunDeps = {
	schedule: (seconds: number, fn: () -> ()) -> (),
	deadlineSeconds: number,
	getAsync: () -> any,
	sleep: (seconds: number) -> (),
	now: () -> number,
	isPresent: () -> boolean,
	isUnavailable: (() -> boolean)?,
	attempts: number?,
	backoff: { number }?,
	-- Shape check for a stored table; false or a throw makes the outcome invalid.
	validate: ((data: any) -> boolean)?,
	-- Publishes the gate (wiring: EldoriaCanSave first, EldoriaLoadState last).
	publish: (state: State, canSave: boolean) -> (),
	-- Optional, may yield but must be bounded: runs once after an accepted Ready outcome and before apply
	-- and publish, so the attribute still says Loading and the watchdog can no longer fail the load.
	settle: (() -> ())?,
	-- Applies loaded data (nil for a new player); called under pcall right after complete() returned
	-- true (or after settle) with no other yield in between. Anything but a result with ok == true fails closed.
	apply: (data: any) -> ApplyResult,
	-- Reports that no saved data/race is applied (HasSavedRace = false).
	noSavedData: () -> (),
	-- reason is an Outcome or "apply"; result is set for "apply" (fired counts, error).
	onFailed: (reason: string, result: ApplyResult?) -> (),
}

type Entry = { ticket: number, state: State, canSave: boolean }

local PlayerLoadGate = {}

PlayerLoadGate.DEFAULT_ATTEMPTS = 3
PlayerLoadGate.DEFAULT_BACKOFF = table.freeze({ 1, 2 })
local MAX_ATTEMPTS = 10

local KNOWN: { [string]: boolean } = {
	data = true,
	none = true,
	unavailable = true,
	error = true,
	invalid = true,
	cancelled = true,
	timeout = true,
}

-- Maps an outcome to (target state or nil for no transition, canSave). Errors on an unknown outcome.
function PlayerLoadGate.resolve(outcome: Outcome, isStudio: boolean): (State?, boolean)
	if type(outcome) ~= "string" or not KNOWN[outcome] then
		error("PlayerLoadGate: unknown outcome " .. tostring(outcome))
	end
	if outcome == "cancelled" then
		return nil, false
	end
	if outcome == "data" or outcome == "none" then
		return "Ready", true
	end
	if outcome == "unavailable" and isStudio then
		return "Ready", false
	end
	return "Failed", false
end

function PlayerLoadGate.new(options: { isStudio: boolean }): Gate
	local isStudio = options.isStudio == true
	local entries: { [number]: Entry } = {}
	local generation = 0

	local function current(key: number, ticket: number): Entry?
		local entry = entries[key]
		if entry and entry.ticket == ticket then
			return entry
		end
		return nil
	end

	local gate = {}

	function gate.begin(key: number): number
		assert(type(key) == "number", "PlayerLoadGate.begin: key must be a UserId number")
		generation += 1
		entries[key] = { ticket = generation, state = "Loading", canSave = false }
		return generation
	end

	function gate.complete(key: number, ticket: number, outcome: Outcome): boolean
		local target, canSave = PlayerLoadGate.resolve(outcome, isStudio)
		local entry = current(key, ticket)
		if entry == nil or entry.state ~= "Loading" or target == nil then
			return false
		end
		entry.state = target
		entry.canSave = canSave
		return true
	end

	-- Ready -> Failed for the current ticket only (apply failed after complete() accepted Ready).
	-- A stale ticket, a Loading entry or an already Failed entry changes nothing (returns false).
	function gate.fail(key: number, ticket: number, reason: string): boolean
		assert(type(reason) == "string", "PlayerLoadGate.fail: reason must be a string")
		local entry = current(key, ticket)
		if entry == nil or entry.state ~= "Ready" then
			return false
		end
		entry.state = "Failed"
		entry.canSave = false
		return true
	end

	function gate.release(key: number, ticket: number): boolean
		if current(key, ticket) == nil then
			return false
		end
		entries[key] = nil
		return true
	end

	function gate.isPending(key: number, ticket: number): boolean
		local entry = current(key, ticket)
		return entry ~= nil and entry.state == "Loading"
	end

	function gate.isCurrent(key: number, ticket: number): boolean
		return current(key, ticket) ~= nil
	end

	function gate.state(key: number): State?
		local entry = entries[key]
		return if entry then entry.state else nil
	end

	function gate.isReady(key: number): boolean
		local entry = entries[key]
		return entry ~= nil and entry.state == "Ready"
	end

	function gate.canSave(key: number): boolean
		local entry = entries[key]
		return entry ~= nil and entry.state == "Ready" and entry.canSave
	end

	return gate :: Gate
end

-- Bounded read with retry. Returns (outcome, data); data only for "data".
function PlayerLoadGate.loadWithRetry(options: LoadOptions): (Outcome, any)
	local attempts = options.attempts or PlayerLoadGate.DEFAULT_ATTEMPTS
	assert(
		type(attempts) == "number" and attempts >= 1 and attempts <= MAX_ATTEMPTS and attempts % 1 == 0,
		"PlayerLoadGate.loadWithRetry: attempts must be an integer in 1.." .. MAX_ATTEMPTS
	)
	local backoff = options.backoff or PlayerLoadGate.DEFAULT_BACKOFF
	for attempt = 1, attempts do
		if not options.isActive() then
			return "cancelled", nil
		end
		if options.deadline ~= nil and options.now() >= options.deadline then
			return "timeout", nil
		end
		local ok, result = pcall(options.getAsync)
		if not options.isActive() then
			-- The result arrived after the ticket was used up or the player left: discard it.
			return "cancelled", nil
		end
		if ok then
			if result == nil then
				return "none", nil
			end
			if type(result) ~= "table" then
				return "invalid", nil
			end
			return "data", result
		end
		if attempt < attempts then
			local wait = backoff[attempt] or backoff[#backoff] or 0
			options.sleep(wait)
		end
	end
	if options.isUnavailable and options.isUnavailable() then
		return "unavailable", nil
	end
	return "error", nil
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- Position {x, y, z} with three finite numbers.
local function isPosition(value: any): boolean
	return type(value) == "table" and isFinite(value[1]) and isFinite(value[2]) and isFinite(value[3])
end

-- Shape check of a stored v1 record. Missing fields and unknown fields are allowed; a known field
-- of the wrong type, a numeric value that is NaN or infinite, or a Position without three finite
-- numbers makes the record invalid.
function PlayerLoadGate.validateProfileShape(data: any): boolean
	if type(data) ~= "table" then
		return false
	end
	local inventory = data.Inventory
	if inventory ~= nil then
		if type(inventory) ~= "table" then
			return false
		end
		for _, value in pairs(inventory) do
			if type(value) == "number" and not isFinite(value) then
				return false
			end
		end
	end
	if data.Race ~= nil and type(data.Race) ~= "string" then
		return false
	end
	local equipped = data.EquippedTools
	if equipped ~= nil then
		if type(equipped) ~= "table" then
			return false
		end
		for _, itemId in ipairs(equipped) do
			if type(itemId) ~= "string" and not isFinite(itemId) then
				return false
			end
		end
	end
	if data.Position ~= nil and not isPosition(data.Position) then
		return false
	end
	return true
end

-- Applies a loaded record (nil for a new player) through injected senders. First PREPARES and
-- checks everything that can throw (race applicability with warnings, equipped list, position),
-- then sends: inventory, race, equipped tools, then the teleport scheduling. Every send is under
-- pcall; the first failure stops and is reported. HasSavedRace is set exactly once: false when
-- the race step is not reached, else only after the race send returned (true iff it was sent).
-- Never throws; returns { ok, fired = { inventory, race, equipped }, stage?, err? }.
-- raceOverride (a race that travelled with the player) replaces the stored race; data is not mutated.
function PlayerLoadGate.applyLoadedProfile(data: any, deps: ApplyDeps, raceOverride: string?): ApplyResult
	if raceOverride ~= nil and (data == nil or type(data) == "table") then
		data = if data then table.clone(data) else {}
		data.Race = raceOverride
	end
	local fired: ApplyFired = { inventory = false, race = false, equipped = 0 }
	local hasSavedRaceSet = false
	local function setHasSavedRace(sent: boolean)
		if not hasSavedRaceSet then
			hasSavedRaceSet = true
			pcall(deps.setHasSavedRace, sent)
		end
	end
	local function failed(stage: string, err: any): ApplyResult
		setHasSavedRace(false)
		return { ok = false, fired = fired, stage = stage, err = tostring(err) }
	end

	if data == nil then
		setHasSavedRace(false)
		return { ok = true, fired = fired }
	end

	-- Prepare: nothing is sent until every part that can throw has been computed.
	local prepOk, plan = pcall(function()
		assert(type(data) == "table", "saved data is not a table")
		local inventory = if type(data.Inventory) == "table" and deps.fireInventory
			then data.Inventory
			else nil
		local race = nil
		if data.Race ~= nil then
			if deps.fireRace == nil then
				deps.warn(
					"[Eldoria] Saved race for "
						.. deps.label
						.. " not applied: EldoriaSetRace bridge missing."
				)
			elseif not deps.isValidRace(data.Race) then
				deps.warn(
					"[Eldoria] Saved race for "
						.. deps.label
						.. " not applied: invalid race "
						.. tostring(data.Race)
				)
			else
				race = data.Race
			end
		end
		local equipped = {}
		if type(data.EquippedTools) == "table" and deps.fireEquipped then
			for _, itemId in ipairs(data.EquippedTools) do
				table.insert(equipped, itemId)
			end
		end
		local target = nil
		if type(data.Position) == "table" then
			assert(isPosition(data.Position), "saved Position is not three finite numbers")
			target = deps.makeVector(data.Position[1], data.Position[2], data.Position[3])
		end
		return { inventory = inventory, race = race, equipped = equipped, target = target }
	end)
	if not prepOk then
		return failed("prepare", plan)
	end

	if plan.inventory ~= nil then
		local ok, err = pcall(deps.fireInventory :: (any) -> (), plan.inventory)
		if not ok then
			return failed("inventory", err)
		end
		fired.inventory = true
	end

	if plan.race ~= nil then
		local ok, err = pcall(deps.fireRace :: (any) -> (), plan.race)
		fired.race = ok
		setHasSavedRace(ok)
		if not ok then
			return failed("race", err)
		end
	else
		setHasSavedRace(false)
	end

	for _, itemId in ipairs(plan.equipped) do
		local ok, err = pcall(deps.fireEquipped :: (any) -> (), itemId)
		if not ok then
			return failed("equipped", err)
		end
		fired.equipped += 1
	end

	if plan.target ~= nil then
		local target = plan.target
		local ok, err = pcall(function()
			local applied = false
			local function tryTeleport(character: any)
				if character ~= nil and deps.awaitRoot(character) and not applied then
					applied = true
					deps.teleport(character, target)
				end
			end
			local connection = deps.connectCharacterAdded(function(character: any)
				if not applied then
					deps.spawn(tryTeleport, character)
				end
			end)
			local character = deps.currentCharacter()
			if character ~= nil then
				deps.spawn(tryTeleport, character)
			end
			-- The 30 s disconnect is armed only for a real connection.
			if connection then
				deps.delay(30, function()
					if connection then
						deps.disconnect(connection)
					end
				end)
			end
		end)
		if not ok then
			return failed("position", err)
		end
	end

	return { ok = true, fired = fired }
end

-- Runs one load for a ticket from gate.begin(): publishes Loading, arms the watchdog, reads with
-- retry, checks the shape and applies the result only if complete() accepted it. Returns
-- (outcome, transitioned, applyResult?); applyResult is set when apply ran.
function PlayerLoadGate.run(
	gate: Gate,
	key: number,
	ticket: number,
	deps: RunDeps
): (Outcome, boolean, ApplyResult?)
	local function finish(outcome: Outcome, data: any): ApplyResult?
		if gate.isReady(key) then
			if outcome == "data" or outcome == "none" then
				local called, result = pcall(deps.apply, data)
				if not called or type(result) ~= "table" or result.ok ~= true then
					-- Fail closed: any apply error, also part-way, ends Failed; never publish Ready.
					local report: ApplyResult = if called and type(result) == "table"
						then result
						else {
							ok = false,
							fired = { inventory = false, race = false, equipped = 0 },
							stage = "apply",
							err = tostring(result),
						}
					report.ok = false
					if type(report.fired) ~= "table" then
						-- Unknown progress counts as nothing sent.
						report.fired = { inventory = false, race = false, equipped = 0 }
					end
					gate.fail(key, ticket, "apply")
					-- A race that was sent keeps HasSavedRace as is; otherwise it is false.
					if report.fired.race ~= true then
						deps.noSavedData()
					end
					deps.publish("Failed", false)
					deps.onFailed("apply", report)
					return report
				end
				deps.publish("Ready", gate.canSave(key))
				return result
			end
			deps.noSavedData()
			deps.publish("Ready", gate.canSave(key))
			return nil
		end
		deps.noSavedData()
		deps.publish("Failed", false)
		deps.onFailed(outcome, nil)
		return nil
	end

	if not gate.isPending(key, ticket) then
		return "cancelled", false
	end
	deps.publish("Loading", false)
	deps.schedule(deps.deadlineSeconds, function()
		if gate.complete(key, ticket, "timeout") then
			finish("timeout", nil)
		end
	end)

	local outcome, data = PlayerLoadGate.loadWithRetry({
		getAsync = deps.getAsync,
		sleep = deps.sleep,
		now = deps.now,
		isActive = function(): boolean
			return gate.isPending(key, ticket) and deps.isPresent()
		end,
		attempts = deps.attempts,
		backoff = deps.backoff,
		deadline = deps.now() + deps.deadlineSeconds,
		isUnavailable = deps.isUnavailable,
	})
	if outcome == "cancelled" then
		return outcome, false, nil
	end
	-- Shape check before complete(): a malformed record is invalid and never applied.
	if outcome == "data" and deps.validate then
		local checked, valid = pcall(deps.validate, data)
		if not checked or valid ~= true then
			outcome, data = "invalid", nil
		end
	end
	-- Without settle there is no yield between an accepted complete() and applying the data.
	if not gate.complete(key, ticket, outcome) then
		return outcome, false, nil
	end
	if deps.settle and gate.isReady(key) then
		pcall(deps.settle)
		if not gate.isCurrent(key, ticket) or not deps.isPresent() then
			return "cancelled", true, nil -- left meanwhile: nothing is applied or published
		end
	end
	return outcome, true, finish(outcome, data)
end

return table.freeze(PlayerLoadGate)
