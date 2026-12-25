--!strict
--[[
	Eldoria - camp operations: deposit and withdraw, applied once or rejected with no change (issue #132, part).

	Pure, unwired, Lune tests only: no module loading, no Roblox services, no remotes, nothing is saved, no
	telemetry. Once wired, this REPLACES the SettlementSession stash path and never runs beside it: two
	owners of one stash would duplicate items.

	open(deps, ownerId, camp) -> (session?, code?)
	  deps = {
	    record = CampRecord, settlement = Settlement, cooldownGate = CooldownGate, getItem = ItemData.Get,
	    hideout = Hideout (optional; only passed on to check a camp that has a hideout state),
	    clock() -> seconds,
	    config = { enabled = false, minInterval = 0.25, maxQuantity = 99 },  -- the defaults
	    ports = {
	      counts(ownerId) -> { [itemId] = count }, remove(ownerId, itemId, n), grant(ownerId, itemId, n),
	      depositRule(itemId) -> boolean (optional), warn(text) (optional) } }
	  Deposits here count stacks and know no grid, so a camp with a hideout stage other than "none" is
	  refused with "hideout-stage-unsupported". A hideout state without deps.hideout is
	  "hideout-unavailable".
	  The camp is checked and deep-copied. enabled is read again on every request (kill switch); only an
	  exact true enables. No port may yield; every port call runs under pcall.
	  A deposit needs an exact true from depositRule, everything else denies. A stash instance holds only an
	  item id and a quantity, so the rule must keep denying items with their own state (weapons) until
	  #28/#30.

	session.camp() -> deep copy
	session.submit(actorId, intent) -> { ok, code, opId, kind, itemId, quantity, revision, replayed }
	  Never throws. actorId comes from the server, never from the intent.
	  intent = { opId, kind = "deposit" | "withdraw", expectedRevision, itemId, quantity }; other fields are
	  ignored. revision is the revision after the operation on success and the current one on a reject; it is
	  absent for a disabled camp and for non-owners. opId to quantity are absent until the intent is parsed.
	  Checks, in order: camp-disabled, not-owner, busy, rate-limited, the intent (invalid-intent, invalid-op-id,
	  unknown-kind, invalid-revision, unknown-item, invalid-quantity), session-locked, inventory-unavailable,
	  the Settlement rules (its reasons are passed on), invalid-plan, then the port call.

	Rules: Settlement.deposit and Settlement.withdraw decide, on a schema-1 view of the camp. Only instances,
	overflow, ledger and revision come back, so level, tier, upgrades and unknown fields stay as they are.
	The ledger entry is exactly what Settlement writes.

	Atomicity: the port call is the only step that can fail. What happened is decided ONLY by the counts before
	and after it, never by its return value or an error.
	  * deposit removes from the inventory first, then swaps the camp; withdraw swaps (debits) first.
	  * change == quantity: committed. No change: rejected ("remove-failed", "grant-failed"), old camp.
	  * Anything else, or counts that cannot be read: "unverified". The deposit is not credited, the withdraw
	    stays debited: a loss is possible, a duplicate is not. The session is then locked: the same request
	    gets the same result, every other one "session-locked".
	    The debited camp of an unverified withdraw holds its ledger entry, so a session reopened from that
	    camp answers the request as an ordinary replay. An unverified deposit leaves no entry: reopened, the same
	    request removes the items again. Both must be fixed (mark the outcome as unverified) before wiring.

	Caller contract: exactly ONE open session per camp (two would duplicate), and counts must see everything
	grant can deliver (a delivery counts cannot see is rolled back and duplicates).

	Replay: a repeated request returns the first result with replayed = true and has no effect. This holds only
	for the last 32 successes (ledger bound); an older unchanged request gets "stale-revision", also with no
	effect. Rejects are not recorded. All of this is in memory: no claim is made across a server crash (#12).
]]

export type Outcome = {
	ok: boolean,
	code: string,
	opId: string?,
	kind: string?,
	itemId: string?,
	quantity: number?,
	revision: number?,
	replayed: boolean,
}
type Request = { opId: string, kind: string, expectedRevision: number, itemId: string, quantity: number }

local CampOps = {}

CampOps.MIN_INTERVAL = 0.25
CampOps.MAX_QUANTITY = 99
CampOps.MAX_OP_ID_LENGTH = 64

local MAX_COUNT = 1000000000
local DONE: { [string]: string } = { deposit = "deposited", withdraw = "withdrawn" }

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function isInteger(n: any, min: number, max: number): boolean
	return isFinite(n) and n % 1 == 0 and n >= min and n <= max
end

local function depsAreValid(deps: any): boolean
	return type(deps) == "table"
		and type(deps.record) == "table"
		and type(deps.settlement) == "table"
		and type(deps.cooldownGate) == "table"
		and (deps.hideout == nil or type(deps.hideout) == "table")
		and type(deps.getItem) == "function"
		and type(deps.clock) == "function"
		and (deps.config == nil or type(deps.config) == "table")
		and type(deps.ports) == "table"
		and type(deps.ports.counts) == "function"
		and type(deps.ports.remove) == "function"
		and type(deps.ports.grant) == "function"
end

function CampOps.open(deps: any, ownerId: any, initial: any): (any?, string?)
	if not depsAreValid(deps) then
		return nil, "invalid-deps"
	elseif ownerId == nil then
		return nil, "invalid-owner"
	end
	local hideout = deps.hideout
	local valid, why = deps.record.checkInvariant(initial, nil, hideout)
	if not valid then
		return nil, why or "malformed-camp"
	elseif initial.hideout ~= nil and initial.hideout.stage ~= "none" then
		return nil, "hideout-stage-unsupported"
	end

	local ports = deps.ports
	local settlement = deps.settlement
	local config: any = deps.config or {}
	local minInterval: number = if isFinite(config.minInterval) and config.minInterval >= 0
		then config.minInterval
		else CampOps.MIN_INTERVAL
	local maxQuantity: number = if isInteger(config.maxQuantity, 1, MAX_COUNT)
		then config.maxQuantity
		else CampOps.MAX_QUANTITY
	local gate = deps.cooldownGate.new(minInterval)

	local camp: any = deepCopy(initial)
	local busy = false
	local locked: { request: Request, outcome: Outcome }? = nil
	local session: any = {}

	local function answer(
		ok: boolean,
		code: string,
		request: Request?,
		revision: number?,
		replayed: boolean?
	): Outcome
		return {
			ok = ok,
			code = code,
			opId = if request then request.opId else nil,
			kind = if request then request.kind else nil,
			itemId = if request then request.itemId else nil,
			quantity = if request then request.quantity else nil,
			revision = revision,
			replayed = replayed == true,
		}
	end

	local function reject(code: string, request: Request?): Outcome
		return answer(false, code, request, camp.revision)
	end

	-- True when the rate limit lets the request through; an unusable clock does not.
	local function acquire(): boolean
		local ok, now = pcall(deps.clock)
		return ok and isFinite(now) and deps.cooldownGate.tryAcquire(gate, ownerId, now)
	end

	-- Clean copy of the known intent fields, or nil and a code.
	local function parse(intent: any): (Request?, string)
		if type(intent) ~= "table" then
			return nil, "invalid-intent"
		end
		local opId, kind, revision = intent.opId, intent.kind, intent.expectedRevision
		local itemId, quantity = intent.itemId, intent.quantity
		if
			type(opId) ~= "string"
			or #opId > CampOps.MAX_OP_ID_LENGTH
			or string.match(opId, "^[%w%-_:%.]+$") == nil
		then
			return nil, "invalid-op-id"
		elseif type(kind) ~= "string" or DONE[kind] == nil then
			return nil, "unknown-kind"
		elseif not isInteger(revision, 0, math.huge) then
			return nil, "invalid-revision"
		elseif type(itemId) ~= "string" then
			return nil, "unknown-item"
		end
		local found, definition = pcall(deps.getItem, itemId)
		if not found or type(definition) ~= "table" then
			return nil, "unknown-item"
		elseif not isInteger(quantity, 1, maxQuantity) then
			return nil, "invalid-quantity"
		end
		return { opId = opId, kind = kind, expectedRevision = revision, itemId = itemId, quantity = quantity },
			""
	end

	-- Copy of the inventory counts, or nil when they cannot be read. One bad entry makes all of them
	-- unreadable: skipping it would look like a removed stack.
	local function readCounts(): { [string]: number }?
		local ok, counts = pcall(function(): any
			local raw = ports.counts(ownerId)
			if type(raw) ~= "table" then
				return nil
			end
			local out: { [string]: number } = {}
			for itemId, count in pairs(raw) do
				if type(itemId) ~= "string" or not isInteger(count, 0, MAX_COUNT) then
					return nil
				end
				out[itemId] = count
			end
			return out
		end)
		return if ok then counts else nil
	end

	local function plan(request: Request, counts: { [string]: number }): any
		local view = {
			SchemaVersion = 1,
			revision = camp.revision,
			workbenchLevel = 1,
			stash = {
				capacity = camp.stash.capacity,
				overflow = camp.stash.overflow,
				instances = camp.stash.instances,
			},
			ledger = camp.ledger,
		}
		if request.kind == "withdraw" then
			return settlement.withdraw(counts, view, request, deps.getItem)
		end
		local ruleOk, allowed = pcall(ports.depositRule, request.itemId)
		local policy = if ruleOk and allowed == true
			then { securedItems = { [request.itemId] = true } }
			else nil
		return settlement.deposit(counts, view, request, deps.getItem, policy)
	end

	local function nextCamp(section: any): any
		local out = deepCopy(camp)
		out.stash.instances = deepCopy(section.stash.instances)
		out.stash.overflow = section.stash.overflow
		out.ledger = deepCopy(section.ledger)
		out.revision = section.revision
		return out
	end

	local function process(intent: any): Outcome
		if not acquire() then
			return reject("rate-limited")
		end
		local parsed, request, code = pcall(parse, intent)
		if not parsed then
			return reject("invalid-intent")
		elseif request == nil then
			return reject(code)
		end
		if locked then
			local first = locked.request
			if
				first.opId == request.opId
				and first.kind == request.kind
				and first.expectedRevision == request.expectedRevision
				and first.itemId == request.itemId
				and first.quantity == request.quantity
			then
				return table.clone(locked.outcome)
			end
			return reject("session-locked", request)
		end
		local counts = readCounts()
		if counts == nil then
			return reject("inventory-unavailable", request)
		end

		local result = plan(request, counts)
		if not result.ok then
			return reject(result.reason, request)
		elseif result.replayed then
			return answer(true, DONE[request.kind], request, request.expectedRevision + 1, true)
		end
		local after = nextCamp(result.section)
		if not deps.record.checkInvariant(after, nil, hideout) then
			return reject("invalid-plan", request)
		end

		-- Read again right before the port call: the item rule ran in between.
		local before = readCounts()
		if before == nil then
			return reject("inventory-unavailable", request)
		end
		local old = camp
		local isDeposit = request.kind == "deposit"
		if isDeposit then
			pcall(ports.remove, ownerId, request.itemId, request.quantity)
		else
			camp = after -- debit first
			pcall(ports.grant, ownerId, request.itemId, request.quantity)
		end
		local now = readCounts()
		local change: number? = nil
		if now then
			change = ((now[request.itemId] or 0) - (before[request.itemId] or 0))
				* (if isDeposit then -1 else 1)
		end
		if change == request.quantity then
			camp = after
			return answer(true, DONE[request.kind], request, camp.revision)
		elseif change == 0 then
			camp = old
			return reject(if isDeposit then "remove-failed" else "grant-failed", request)
		end
		local outcome = reject("unverified", request)
		locked = { request = request, outcome = table.clone(outcome) }
		pcall(
			ports.warn,
			string.format(
				"[Eldoria] camp: %s of %dx %s unverified (observed %s), %s; session locked",
				request.kind,
				request.quantity,
				request.itemId,
				tostring(change),
				if isDeposit then "not credited" else "stays debited"
			)
		)
		return outcome
	end

	function session.submit(actorId: any, intent: any): Outcome
		if config.enabled ~= true then
			return answer(false, "camp-disabled")
		elseif actorId ~= ownerId then
			return answer(false, "not-owner")
		elseif busy then
			return reject("busy")
		end
		busy = true
		local ok, outcome = pcall(process, intent)
		busy = false
		return if ok then outcome else reject("internal-error")
	end

	function session.camp(): any
		return deepCopy(camp)
	end

	return session, nil
end

return CampOps
