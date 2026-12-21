--!strict
-- Pure expedition run state machine (issue #3, slice 1). No Roblox services, no persistence, no
-- timers and no UI: run ids, owners and the grantor are injected, and the module never
-- generates ids. ExpeditionRun is the single run-state owner that #1 extends; do not add a
-- second lifecycle module next to it.
--
-- States: Deployed, Extracting, Extracted (terminal), Dead (terminal), Suspended.
--   Deployed   -> Extracting (beginExtract), Suspended (suspend), Dead (markDead)
--   Extracting -> Deployed (cancelExtract), Extracted (completeExtract), Dead (markDead)
--   Suspended  -> Deployed (resume), Dead (markDead)
-- The run-loot ledger holds opaque lot ids with positive integer quantities. It is NOT an
-- inventory. Requests never throw; they return frozen result tables `{ ok = boolean, ... }`.
--
-- Idempotency: each opId keeps its first result, and a repeat returns that result (marked
-- `replayed = true`) with no effect. Transient refusals (grant in flight, grant pending,
-- grant outcome unknown) are not recorded, so the same opId can be retried once they clear.
-- After a terminal state every request returns the recorded terminal outcome (replayed) with
-- no effect: the run resolves exactly once (FR-034).
--
-- Grantor contract: `grantor(grantKey, payload) -> "committed" | "duplicate" | "unknown" |
--   "rejected"`, with grantKey = runId. The payload is snapshotted and frozen at the first
--   completeExtract attempt and every retry sends the identical payload; addRunLoot is refused
--   afterwards. "committed" or "duplicate" (this runId was already granted) -> Extracted.
--   "unknown", any other value or a throw -> stays Extracting with grantPending = true; while
--   pending, only a completeExtract retry is accepted. "rejected" is a definite refusal: stays
--   Extracting, grantPending = false, payload stays frozen. The grantor MUST dedupe on runId
--   across servers and restarts; this slice cannot prove that (no real grantor exists). The
--   in-flight guard protects one server only.
--
-- Wiring precondition: pickups currently go straight into the inventory (design doc A6). Wiring
-- the grantor to Port.addBasket before pickups are routed into the run-loot ledger instead
-- would duplicate every picked-up item.
--
-- PROVISIONAL (not confirmed, revisit with #1/#3 follow-ups):
--   * resume always returns to Deployed (unconfirmed owner reading of design Q12).
--   * Suspended timeouts are not implemented.
--   * A run whose every grant retry is "unknown" stays in Extracting with grantPending forever.
--   * In-memory only: a server crash loses the run record, so FR-034 recovery is NOT delivered.
--   * markDead only reports the lost run loot; destroy vs claimable drop is the caller's
--     decision, and carried-item loss (an injected hook) is not implemented.

export type State = "Deployed" | "Extracting" | "Extracted" | "Dead" | "Suspended"
export type GrantOutcome = "committed" | "duplicate" | "unknown" | "rejected"
export type Lot = { lotId: string, qty: number }
export type Payload = { runId: string, ownerId: any, lots: { Lot } }
export type Grantor = (grantKey: string, payload: Payload) -> any
export type Result = {
	ok: boolean,
	state: State,
	code: string?,
	grant: GrantOutcome?,
	pending: boolean?,
	lost: { Lot }?,
	granted: { Lot }?,
	replayed: boolean?,
}
export type Snapshot = {
	runId: string,
	ownerId: any,
	state: State,
	loot: { Lot },
	grantPending: boolean,
	inFlight: boolean,
	payload: Payload?,
	granted: { Lot }?,
	lost: { Lot }?,
}

export type Run = {
	addRunLoot: (self: Run, opId: any, lotId: any, qty: any) -> Result,
	beginExtract: (self: Run, opId: any) -> Result,
	cancelExtract: (self: Run, opId: any) -> Result,
	completeExtract: (self: Run, opId: any, grantor: any) -> Result,
	markDead: (self: Run, opId: any) -> Result,
	suspend: (self: Run, opId: any) -> Result,
	resume: (self: Run, opId: any) -> Result,
	getState: (self: Run) -> State,
	isGrantPending: (self: Run) -> boolean,
	snapshot: (self: Run) -> Snapshot,
}

type RunImpl = {
	addRunLoot: (self: RunImpl, opId: any, lotId: any, qty: any) -> Result,
	beginExtract: (self: RunImpl, opId: any) -> Result,
	cancelExtract: (self: RunImpl, opId: any) -> Result,
	completeExtract: (self: RunImpl, opId: any, grantor: any) -> Result,
	markDead: (self: RunImpl, opId: any) -> Result,
	suspend: (self: RunImpl, opId: any) -> Result,
	resume: (self: RunImpl, opId: any) -> Result,
	getState: (self: RunImpl) -> State,
	isGrantPending: (self: RunImpl) -> boolean,
	snapshot: (self: RunImpl) -> Snapshot,
	_runId: string,
	_ownerId: any,
	_state: State,
	_loot: { [string]: number },
	_applied: { [string]: Result },
	_grantPending: boolean,
	_inFlight: boolean,
	_payload: Payload?,
	_terminal: Result?,
	_granted: { Lot }?,
	_lost: { Lot }?,
}

local ExpeditionRun = {}

-- Upper bound for one lot's accumulated quantity; keeps quantities exact integers.
local MAX_LOT_QTY = 2 ^ 31 - 1

local HEX4 = string.rep("%x", 4)
local GUID_PATTERN = "^"
	.. HEX4
	.. HEX4
	.. "%-"
	.. HEX4
	.. "%-"
	.. HEX4
	.. "%-"
	.. HEX4
	.. "%-"
	.. string.rep("%x", 12)
	.. "$"

-- Accepts "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", optionally wrapped in braces.
function ExpeditionRun.isValidRunId(runId: any): boolean
	if type(runId) ~= "string" or #runId == 0 then
		return false
	end
	local body = runId :: string
	if string.sub(body, 1, 1) == "{" then
		if string.sub(body, -1) ~= "}" then
			return false
		end
		body = string.sub(body, 2, -2)
	end
	return string.match(body, GUID_PATTERN) ~= nil
end

local function result(fields: { [string]: any }): Result
	return table.freeze(fields) :: any
end

local function replay(recorded: Result): Result
	local copy: { [string]: any } = table.clone(recorded :: any)
	copy.replayed = true
	return result(copy)
end

local function fail(self: RunImpl, code: string, extra: { [string]: any }?): Result
	local fields: { [string]: any } = { ok = false, state = self._state, code = code }
	if extra then
		for key, value in pairs(extra) do
			fields[key] = value
		end
	end
	return result(fields)
end

local function sortedLots(loot: { [string]: number }): { Lot }
	local list: { Lot } = {}
	for lotId, qty in pairs(loot) do
		table.insert(list, table.freeze({ lotId = lotId, qty = qty }) :: any)
	end
	table.sort(list, function(a: Lot, b: Lot): boolean
		return a.lotId < b.lotId
	end)
	return table.freeze(list) :: any
end

-- Common gate. Returns a result to hand back immediately, or nil when the request may proceed.
-- `isGrantRetry` marks completeExtract, the only request allowed while a grant is pending.
local function gate(self: RunImpl, opId: any, isGrantRetry: boolean): Result?
	if type(opId) ~= "string" or #(opId :: string) == 0 then
		return fail(self, "invalid_op_id")
	end
	local terminal = self._terminal
	if terminal then
		return replay(terminal)
	end
	local recorded = self._applied[opId]
	if recorded then
		return replay(recorded)
	end
	if self._inFlight then
		if isGrantRetry then
			return fail(self, "grant_in_flight", { pending = true })
		end
		return fail(self, "grant_in_flight")
	end
	if self._grantPending and not isGrantRetry then
		return fail(self, "grant_pending", { pending = true })
	end
	return nil
end

local function record(self: RunImpl, opId: string, res: Result): Result
	self._applied[opId] = res
	return res
end

local function transition(self: RunImpl, opId: any, from: { [State]: boolean }, to: State): Result
	local early = gate(self, opId, false)
	if early then
		return early
	end
	if not from[self._state] then
		return record(self, opId, fail(self, "illegal_transition"))
	end
	self._state = to
	return record(self, opId, result({ ok = true, state = to }))
end

local function addRunLoot(self: RunImpl, opId: any, lotId: any, qty: any): Result
	local early = gate(self, opId, false)
	if early then
		return early
	end
	if self._payload ~= nil then
		return record(self, opId, fail(self, "payload_frozen"))
	end
	if self._state ~= "Deployed" and self._state ~= "Extracting" then
		return record(self, opId, fail(self, "illegal_transition"))
	end
	if type(lotId) ~= "string" or #(lotId :: string) == 0 then
		return record(self, opId, fail(self, "invalid_lot"))
	end
	if type(qty) ~= "number" or qty ~= qty or qty < 1 or math.floor(qty) ~= qty or qty > MAX_LOT_QTY then
		return record(self, opId, fail(self, "invalid_qty"))
	end
	local current = self._loot[lotId] or 0
	if current + qty > MAX_LOT_QTY then
		return record(self, opId, fail(self, "invalid_qty"))
	end
	self._loot[lotId] = current + qty
	return record(self, opId, result({ ok = true, state = self._state }))
end

local function beginExtract(self: RunImpl, opId: any): Result
	return transition(self, opId, { Deployed = true }, "Extracting")
end

local function cancelExtract(self: RunImpl, opId: any): Result
	return transition(self, opId, { Extracting = true }, "Deployed")
end

local function suspend(self: RunImpl, opId: any): Result
	return transition(self, opId, { Deployed = true }, "Suspended")
end

-- PROVISIONAL: resume always returns to Deployed (design Q12 unconfirmed).
local function resume(self: RunImpl, opId: any): Result
	return transition(self, opId, { Suspended = true }, "Deployed")
end

local function markDead(self: RunImpl, opId: any): Result
	local early = gate(self, opId, false)
	if early then
		return early
	end
	local s = self._state
	if s ~= "Deployed" and s ~= "Extracting" and s ~= "Suspended" then
		return record(self, opId, fail(self, "illegal_transition"))
	end
	local payload = self._payload
	local lost = if payload then payload.lots else sortedLots(self._loot)
	self._loot = {}
	self._lost = lost
	self._state = "Dead"
	local res = result({ ok = true, state = "Dead", lost = lost })
	self._terminal = res
	return record(self, opId, res)
end

local function completeExtract(self: RunImpl, opId: any, grantor: any): Result
	local early = gate(self, opId, true)
	if early then
		return early
	end
	if self._state ~= "Extracting" then
		return record(self, opId, fail(self, "illegal_transition"))
	end
	if type(grantor) ~= "function" then
		return record(self, opId, fail(self, "invalid_grantor"))
	end
	local payload = self._payload
	if payload == nil then
		local frozen: Payload = table.freeze({
			runId = self._runId,
			ownerId = self._ownerId,
			lots = sortedLots(self._loot),
		}) :: any
		self._payload = frozen
		payload = frozen
	end
	local sent = payload :: Payload
	self._inFlight = true
	local okCall, outcome = pcall(grantor, self._runId, sent)
	self._inFlight = false
	if okCall and (outcome == "committed" or outcome == "duplicate") then
		self._grantPending = false
		self._loot = {}
		self._granted = sent.lots
		self._state = "Extracted"
		local res = result({ ok = true, state = "Extracted", grant = outcome, granted = sent.lots })
		self._terminal = res
		return record(self, opId, res)
	end
	if okCall and outcome == "rejected" then
		self._grantPending = false
		return record(self, opId, fail(self, "grant_rejected", { grant = "rejected" }))
	end
	-- "unknown", an unexpected value or a throw: the grant may or may not have landed.
	self._grantPending = true
	return fail(self, "grant_unknown", { grant = "unknown", pending = true })
end

local function getState(self: RunImpl): State
	return self._state
end

local function isGrantPending(self: RunImpl): boolean
	return self._grantPending
end

local function snapshot(self: RunImpl): Snapshot
	return table.freeze({
		runId = self._runId,
		ownerId = self._ownerId,
		state = self._state,
		loot = sortedLots(self._loot),
		grantPending = self._grantPending,
		inFlight = self._inFlight,
		payload = self._payload,
		granted = self._granted,
		lost = self._lost,
	}) :: any
end

-- Returns the run, or nil and an error code for an invalid runId / missing ownerId.
function ExpeditionRun.new(runId: any, ownerId: any): (Run?, string?)
	if not ExpeditionRun.isValidRunId(runId) then
		return nil, "invalid_run_id"
	end
	if ownerId == nil then
		return nil, "invalid_owner_id"
	end
	local impl: RunImpl = {
		addRunLoot = addRunLoot,
		beginExtract = beginExtract,
		cancelExtract = cancelExtract,
		completeExtract = completeExtract,
		markDead = markDead,
		suspend = suspend,
		resume = resume,
		getState = getState,
		isGrantPending = isGrantPending,
		snapshot = snapshot,
		_runId = runId,
		_ownerId = ownerId,
		_state = "Deployed",
		_loot = {},
		_applied = {},
		_grantPending = false,
		_inFlight = false,
		_payload = nil,
		_terminal = nil,
		_granted = nil,
		_lost = nil,
	}
	return impl :: any, nil
end

return ExpeditionRun
