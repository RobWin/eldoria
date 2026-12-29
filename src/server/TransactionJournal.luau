--!strict
--[[
	Eldoria - TransactionJournal (UNWIRED; issue #12, first slice of task T04).

	Source of truth: docs/evaluation/TRANSACTION-SPEC.md (cited as "spec <section>"; status and gaps
	in spec 7.3). The session-bound part of the durable adapter of spec 6.1 for ONE held profile
	session. The pure transaction core, its config, the clock and the profile port are injected; this
	file requires nothing and uses no engine service. No server code calls it; the one port written for a
	real profile session is unwired too, and saves stay OFF.

	new({ core, port, clock, config? }) -> journal
	  core    the pure core module; config = nil or a config made by core.makeConfig
	  clock   () -> int, server time in seconds
	  port    exactly one table per held session. Only readUncached may yield:
	    loadState() -> string        "Ready" once the load gate accepted the data
	    canSave() -> boolean         the load gate's answer
	    isActive() -> boolean        the session is still held as far as this server knows
	    heldEpoch() -> int           session load count of the held session
	    data() -> table              LIVE profile data; holds the section (`Tx`) and `Value`. A save
	                                 stores this table as it is when the save LANDS.
	    requestSave()                fire-and-forget; returning proves nothing
	    readUncached() -> { ok = true, data, sessionLoadCount = int, ownerMatches = boolean }
	                    | { ok = false, class = failure class (FAILURE_CLASSES) }

	Optional items mode: new({ ..., items = { counts(record) -> counts | nil, apply(record, batch) ->
	{ ok = true, record } | { ok = false, code } } }). The live data then holds the item record (`Items`)
	instead of `Value`, which is derived (counts and revision of the record) and never stored. Both
	operations take `batch`, the item change that must have exactly the effect the core computes: same
	counts, same revision. A replay returns before the batch is looked at, so a retried receipt still
	answers "duplicate". `Items` and `Tx` are swapped together. In this mode every apply, confirm re-save
	and bind rejects an absent `Tx`, any `Value`, a malformed record and pending reservations; applies and
	confirm also reject stored data with only one of `Tx` and `Items`, and a stored record revision above
	the live one is "live-behind-store". readForReconcile fails closed on the same stored defects when the
	stored section is valid. The adapter gets copies, must not yield and must be pure.
	Without `items`, a `batch` is rejected and nothing else differs.

	journal.bind() -> { ok = true, created } | { ok = false, reason }
	  Captures the epoch. The ONLY place that creates an absent section. Once an epoch is captured the
	  call is used up, whatever its result: per journal and per (port, epoch).
	journal.applyAtomic({ txId, participantKey, terms, expectedRevision, batch? })      kind (a)
	  -> { ok = true, state = "accepted", opKey, saveRequested }   local acceptance ONLY, not durable
	   | { ok = true, replayed = true, opKey, state = <confirm status>, detail }   no second effect
	   | { ok = false, reason, detail? }                           nothing changed
	journal.applyReceipt({ purchaseKey, grant, batch? }) -> result, detail?             kind (b)
	  The result is the string the receipt ledger's store contract expects: "committed" (this call's
	  record was confirmed within the call), "duplicate" (recorded before, now confirmed), "unknown"
	  (locally accepted or recorded, not confirmed), "rejected" (this call changed nothing; detail =
	  reason). The ledger answers "not processed yet" to the last two.
	journal.confirm({ opKey } | { purchaseKey }) -> status, { reason?, class?, saveRequested }
	  "confirmed" | "not-yet" (read proves absence, session held; the unchanged held state is saved
	  again while it still holds the key) | "unknown" (no proof either way) | "fenced".
	journal.readForReconcile() -> the reconciler's `read` input.

	Every operation: (1) an uncached read before the decision (spec 4.5), the only intended yield;
	(2) one step: gate, stored data compared with live, copy, core, gate again, swap of section and
	value, save request. The injected clock and config.hash should not yield; if one does, a change of
	the live data meanwhile rejects "concurrent-change". Live data that lacks something the store holds
	(replaced or rolled back) is never written or saved again: "live-behind-store". Fencing (session lost, epoch moved) is a one-way
	latch: a fenced journal never acts again; the next session makes a new port and a new journal.
]]

local TransactionJournal = {}

TransactionJournal.SECTION_KEY = "Tx"
TransactionJournal.VALUE_KEY = "Value"
TransactionJournal.ITEMS_KEY = "Items"
TransactionJournal.READY = "Ready"
TransactionJournal.FAILURE_CLASSES = table.freeze({
	retryable = true,
	outage = true,
	["budget-exhausted"] = true,
	["non-retryable"] = true,
	shutdown = true,
})

local SECTION = TransactionJournal.SECTION_KEY
local VALUE = TransactionJournal.VALUE_KEY
local ITEMS = TransactionJournal.ITEMS_KEY
local MAX_COPY_DEPTH = 16
local PORT_FUNCTIONS =
	{ "loadState", "canSave", "isActive", "heldEpoch", "data", "requestSave", "readUncached" }

-- port -> { [epoch] = true }: a second journal on the same session cannot bind again either.
local BOUND: { [any]: { [number]: boolean } } = setmetatable({}, { __mode = "k" }) :: any

local function isInt(value: any): boolean
	return type(value) == "number" and math.floor(value) == value and math.abs(value) <= 2 ^ 52
end

-- Raises beyond MAX_COPY_DEPTH (a cycle or a malformed value) and, with `plainOnly`, on any
-- metatable; callers pcall it.
local function deepCopy(value: any, depth: number, plainOnly: boolean?): any
	if type(value) ~= "table" then
		return value
	end
	if plainOnly and getmetatable(value) ~= nil then
		error("not plain")
	end
	if depth > MAX_COPY_DEPTH then
		error("too deep")
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = deepCopy(v, depth + 1, plainOnly)
	end
	return copy
end

local function revisionOf(value: any): any
	return if type(value) == "table" then rawget(value, "revision") else nil
end

local function reject(reason: string, detail: any?): any
	return { ok = false, reason = reason, detail = detail }
end

local function sameCounts(a: any, b: any): boolean
	for id, n in pairs(a) do
		if b[id] ~= n then
			return false
		end
	end
	for id in pairs(b) do
		if a[id] == nil then
			return false
		end
	end
	return true
end

function TransactionJournal.new(deps: any): any
	local core, port, config, clock = deps.core, deps.port, deps.config, deps.clock
	local items = deps.items
	assert(type(core) == "table" and type(clock) == "function", "core and clock are required")
	assert(config == nil or core.isConfig(config), "config must come from core.makeConfig")
	for _, name in ipairs(PORT_FUNCTIONS) do
		assert(type(port[name]) == "function", "port." .. name .. " is required")
	end
	assert(
		items == nil or (type(items.counts) == "function" and type(items.apply) == "function"),
		"items needs counts and apply"
	)

	local bindUsed, bound, fenced = false, false, false
	local epoch: number = 0
	local journal = {}

	local function readClock(): number?
		local ok, now = pcall(clock)
		return if ok and isInt(now) then now else nil
	end

	-- Shared by bind and the gate. Returns a reason, or nil plus the held epoch and the live data.
	local function readPort(): (string?, any, any)
		local ok, reason, held, live = pcall(function(): (string?, any, any)
			if port.isActive() ~= true then
				return "inactive", nil, nil
			end
			if port.loadState() ~= TransactionJournal.READY then
				return "not-ready", nil, nil
			end
			if port.canSave() ~= true then
				return "cannot-save", nil, nil
			end
			return nil, port.heldEpoch(), port.data()
		end)
		if not ok then
			return "port-error", nil, nil
		end
		return reason, held, live
	end

	local function usableData(live: any): boolean
		return type(live) == "table" and getmetatable(live) == nil and not table.isfrozen(live)
	end

	-- The synchronous re-check before any swap or re-save.
	local function gate(): (string?, any, any)
		if fenced then
			return "fenced", nil, nil
		end
		local reason, held, live = readPort()
		if reason == "inactive" or (reason == nil and held ~= epoch) then
			fenced = true
			return "fenced", nil, nil
		end
		if reason then
			return reason, nil, nil
		end
		if not usableData(live) then
			return "malformed-data", nil, nil
		end
		return nil, held, live
	end

	local function readResult(): (string, any)
		local result = port.readUncached()
		if type(result) ~= "table" then
			return "failed", "retryable"
		end
		if result.ok ~= true then
			local class = result.class
			local known = type(class) == "string" and TransactionJournal.FAILURE_CLASSES[class] == true
			return "failed", if known then class else "retryable"
		end
		if type(result.ownerMatches) ~= "boolean" or not isInt(result.sessionLoadCount) then
			return "failed", "retryable"
		end
		if not result.ownerMatches or result.sessionLoadCount ~= epoch then
			fenced = true
			return "fenced", nil
		end
		local data = result.data
		if type(data) ~= "table" then
			return "failed", "retryable"
		end
		return "held",
			{
				[SECTION] = deepCopy(data[SECTION], 0, true),
				[VALUE] = deepCopy(data[VALUE], 0, true),
				[ITEMS] = if items then deepCopy(data[ITEMS], 0, true) else nil,
			}
	end

	-- "held" + a plain copy of the stored section and value | "fenced" (latched) | "failed" + failure
	-- class. A failure proves nothing; a result that raises when it is looked at is a failure.
	local function readStore(): (string, any)
		local ok, status, detail = pcall(readResult)
		if not ok then
			return "failed", "retryable"
		end
		return status, detail
	end

	local function requestSave(): boolean
		return (pcall(port.requestSave))
	end

	-- nil when the section is valid, else the reason. The clock is mandatory here.
	local function sectionProblem(section: any, now: number?): string?
		if now == nil then
			return "invalid-clock"
		end
		if section == nil then
			return "section-absent"
		end
		return if core.checkSection(section, now, config).ok then nil else "section-invalid"
	end

	-- Items mode: the derived value { revision, counts } of an item record, or nil when it is absent or
	-- malformed. The adapter only ever sees a copy.
	local function derive(record: any): any
		local ok, value = pcall(function(): any
			if type(record) ~= "table" or not isInt(record.revision) then
				return nil
			end
			local counts = items.counts(deepCopy(record, 0, true))
			if type(counts) ~= "table" then
				return nil
			end
			return { revision = record.revision, counts = table.clone(counts) }
		end)
		return if ok then value else nil
	end

	-- Items mode, for a live table whose section is checked. nil = no objection.
	local function liveItemsProblem(live: any): string?
		if items == nil then
			return nil
		end
		if live[VALUE] ~= nil then
			return "value-present"
		end
		if derive(live[ITEMS]) == nil then
			return "items-malformed"
		end
		return if next(live[SECTION].pending) == nil then nil else "pending-reservations"
	end

	-- Items mode, for the stored copy; its section is absent or checked. Neither section nor record
	-- stored is fine: no save has landed yet.
	local function storedItemsProblem(stored: any): string?
		if items == nil then
			return nil
		end
		local section, record = stored[SECTION], stored[ITEMS]
		if stored[VALUE] ~= nil then
			return "value-present"
		end
		if (section == nil) ~= (record == nil) then
			return "stored-incomplete"
		end
		if section == nil then
			return nil
		end
		if derive(record) == nil then
			return "stored-items-malformed"
		end
		return if next(section.pending) == nil then nil else "pending-reservations"
	end

	-- Live data must contain everything the store holds, otherwise it is not the state this session
	-- saved (replaced or rolled back): applying again would pay twice, saving it would erase durable
	-- records. Runs before every new write and every repeated save. nil = no objection; any error
	-- here is an objection. Does not latch the fence. `live` has a checked section.
	local function storeProblem(stored: any, live: any, recorded: (any) -> boolean, now: number): string?
		local ok, problem = pcall(function(): string?
			local section, held = stored[SECTION], live[SECTION]
			if section ~= nil and not core.checkSection(section, now, config).ok then
				return "stored-section-invalid"
			end
			local incoherent = storedItemsProblem(stored)
			if incoherent then
				return incoherent
			end
			if section == nil then
				return nil -- no save with a section has landed yet
			end
			if items ~= nil and revisionOf(stored[ITEMS]) > revisionOf(live[ITEMS]) then
				return "live-behind-store"
			end
			-- Whatever its age: the core would drop an old record and then grant the key again.
			if recorded(section) and not recorded(held) then
				return "live-behind-store"
			end
			if stored[VALUE] ~= nil then
				local storedRevision, liveRevision = revisionOf(stored[VALUE]), revisionOf(live[VALUE])
				if not isInt(storedRevision) then
					return "stored-value-malformed"
				end
				if not isInt(liveRevision) then
					return "malformed-value"
				end
				if storedRevision > liveRevision then
					return "live-behind-store"
				end
			end
			-- Records past their retention may be gone from live (the core prunes them).
			local compacted = core.compact(section, now, config)
			if not compacted.ok then
				return "stored-section-invalid"
			end
			local opKeys, txIds, pendingIds, purchaseKeys = {}, {}, {}, {}
			for _, op in ipairs(held.applied) do
				opKeys[op.opKey] = true
				txIds[string.match(op.opKey, "^[^:]+")] = true
			end
			for _, entry in ipairs(held.pending) do
				pendingIds[entry.txId] = true
			end
			for _, record in ipairs(held.receipts) do
				purchaseKeys[record.purchaseKey] = true
			end
			for _, op in ipairs(compacted.section.applied) do
				if not opKeys[op.opKey] then
					return "live-behind-store"
				end
			end
			for _, entry in ipairs(compacted.section.pending) do
				-- A settled entry is replaced by an op record "<txId>:...".
				if not pendingIds[entry.txId] and not txIds[entry.txId] then
					return "live-behind-store"
				end
			end
			for _, record in ipairs(compacted.section.receipts) do
				if not purchaseKeys[record.purchaseKey] then
					return "live-behind-store"
				end
			end
			return nil
		end)
		return if ok then problem else "store-check-failed"
	end

	-- Steps (1) and (2) of the header. `recorded(section)` looks the key up; `invoke` runs the core.
	local function operate(
		batch: any,
		recorded: (section: any) -> boolean,
		invoke: (section: any, value: any, now: number, held: number) -> any
	): any
		if not bound then
			return reject("not-bound")
		end
		if fenced then
			return reject("fenced")
		end
		local status, stored = readStore()
		if status == "fenced" then
			return reject("fenced")
		elseif status ~= "held" then
			return reject("read-failed", stored)
		end

		local now = readClock()
		local reason, held, live = gate()
		if reason then
			return reject(reason)
		end
		local liveSection, liveValue, liveItems = live[SECTION], live[VALUE], live[ITEMS]
		local liveRevision, itemsRevision = revisionOf(liveValue), revisionOf(liveItems)
		local problem = sectionProblem(liveSection, now)
			or liveItemsProblem(live)
			or storeProblem(stored, live, recorded, now :: number)
		if problem then
			return reject(problem)
		end
		local copied, section, value = pcall(function(): (any, any)
			return deepCopy(liveSection, 0), if items then derive(liveItems) else deepCopy(liveValue, 0)
		end)
		if not copied then
			return reject("malformed-value")
		end
		local ran, result = pcall(invoke, section, value, now :: number, held)
		if not ran or type(result) ~= "table" then
			return reject("core-error")
		end
		if result.ok ~= true then
			return reject(result.reason)
		end
		if result.replayed then
			return { ok = true, replayed = true, opKey = result.opKey }
		end
		local nextItems: any = nil
		if items ~= nil then
			if batch == nil then
				return reject("missing-batch")
			end
			local applied, changed = pcall(function(): any
				local out = items.apply(deepCopy(liveItems, 0), batch)
				if out.ok ~= true then
					return { code = out.code }
				end
				return { record = deepCopy(out.record, 0, true) }
			end)
			if not applied then
				return reject("items-error")
			end
			if changed.record == nil then
				return reject("items-refused", changed.code)
			end
			local derived = derive(changed.record)
			if
				derived == nil
				or derived.revision ~= result.value.revision
				or not sameCounts(derived.counts, result.value.counts)
			then
				return reject("items-mismatch")
			end
			nextItems = changed.record
		end
		-- The core calls the injected config.hash. If that yielded, the copies may be outdated. No yield
		-- from here to the return.
		local lateReason, _, current = gate()
		if lateReason then
			return reject(lateReason)
		end
		if
			current ~= live
			or live[SECTION] ~= liveSection
			or live[VALUE] ~= liveValue
			or revisionOf(liveValue) ~= liveRevision
			or (items ~= nil and (live[ITEMS] ~= liveItems or revisionOf(liveItems) ~= itemsRevision))
		then
			return reject("concurrent-change")
		end
		live[SECTION] = result.section
		if items ~= nil then
			live[ITEMS] = nextItems
		else
			live[VALUE] = result.value
		end
		return { ok = true, state = "accepted", opKey = result.opKey, saveRequested = requestSave() }
	end

	local function confirmBy(recorded: (section: any) -> boolean, resave: boolean): (string, any)
		local function answer(status: string, reason: string?, class: string?, saved: boolean?): (string, any)
			return status, { reason = reason, class = class, saveRequested = saved == true }
		end
		if not bound then
			return answer("unknown", "not-bound")
		end
		if fenced then
			return answer("fenced")
		end
		local status, stored = readStore()
		if status == "fenced" or fenced then -- the latch may also have closed during the read
			return answer("fenced")
		elseif status ~= "held" then
			return answer("unknown", "read-failed", stored)
		end
		local now = readClock()
		local problem = sectionProblem(stored[SECTION], now)
		-- A held session without a stored section: no save of it has landed yet. That is absence.
		if problem ~= nil and problem ~= "section-absent" then
			return answer("unknown", problem)
		end
		local incoherent = storedItemsProblem(stored)
		if incoherent then
			return answer("unknown", incoherent)
		end
		if problem == nil and recorded(stored[SECTION]) then
			return answer("confirmed")
		end
		if not resave then
			return answer("not-yet")
		end
		-- E7 with the session held (spec 4.2, 6.2): save the unchanged held state again. Synchronous
		-- from the end of the read to the request; nothing is applied.
		local reason, _, live = gate()
		if reason == "fenced" then
			return answer("fenced")
		elseif reason then
			return answer("not-yet", reason)
		end
		local liveProblem = sectionProblem(live[SECTION], now) or liveItemsProblem(live)
		if liveProblem then
			return answer("not-yet", liveProblem)
		end
		if not recorded(live[SECTION]) then
			return answer("not-yet", "not-held")
		end
		local behind = storeProblem(stored, live, recorded, now :: number)
		if behind then
			return answer("not-yet", behind)
		end
		return answer("not-yet", nil, nil, requestSave())
	end

	local function byOp(opKey: any): (any) -> boolean
		return function(section: any): boolean
			return core.isRecorded(section, opKey)
		end
	end

	local function byReceipt(purchaseKey: any): (any) -> boolean
		return function(section: any): boolean
			return core.hasReceipt(section, purchaseKey)
		end
	end

	function journal.bind(): any
		if bindUsed then
			return reject("already-bound")
		end
		local reason, held, live = readPort()
		if reason then
			return reject(reason)
		end
		if not isInt(held) then
			return reject("invalid-epoch")
		end
		if not usableData(live) then
			return reject("malformed-data")
		end
		local now = readClock()
		if now == nil then
			return reject("invalid-clock")
		end
		local epochs = BOUND[port] or {}
		if epochs[held] then
			return reject("already-bound")
		end
		epochs[held] = true
		BOUND[port] = epochs
		bindUsed = true
		epoch = held
		-- Items mode never creates a section: an empty one next to items would forget applied operations.
		local created = items == nil and live[SECTION] == nil
		if created then
			live[SECTION] = core.newSection()
		else
			local problem = sectionProblem(live[SECTION], now) or liveItemsProblem(live)
			if problem then
				return reject(problem)
			end
		end
		bound = true
		return { ok = true, created = created }
	end

	function journal.applyAtomic(args: any): any
		if type(args) ~= "table" then
			return reject("invalid-args")
		end
		local txId, participantKey = args.txId, args.participantKey
		local key = core.opKey(txId, participantKey, "apply")
		if not key.ok then
			return reject(key.reason)
		end
		if items == nil and args.batch ~= nil then
			return reject("unexpected-batch")
		end
		local recorded = byOp(key.opKey)
		local result = operate(args.batch, recorded, function(section, value, now, held): any
			return core.applyAtomic(section, value, {
				txId = txId,
				participantKey = participantKey,
				terms = args.terms,
				expectedRevision = args.expectedRevision,
				epoch = epoch,
				heldEpoch = held,
				now = now,
				config = config,
			})
		end)
		if result.replayed then
			result.state, result.detail = confirmBy(recorded, true)
		end
		return result
	end

	function journal.applyReceipt(args: any): (string, any)
		if type(args) ~= "table" or type(args.purchaseKey) ~= "string" then
			return "rejected", "invalid-args"
		end
		if items == nil and args.batch ~= nil then
			return "rejected", "unexpected-batch"
		end
		local purchaseKey = args.purchaseKey
		local recorded = byReceipt(purchaseKey)
		local result = operate(args.batch, recorded, function(section, value, now, held): any
			return core.applyReceipt(section, value, {
				purchaseKey = purchaseKey,
				grant = args.grant,
				epoch = epoch,
				heldEpoch = held,
				now = now,
				config = config,
			})
		end)
		if not result.ok then
			return "rejected", result.reason
		end
		-- A fresh acceptance just asked for a save, so only a replay asks again.
		local status, detail = confirmBy(recorded, result.replayed == true)
		if status ~= "confirmed" then
			return "unknown", detail.reason or status
		end
		return if result.replayed then "duplicate" else "committed", nil
	end

	function journal.confirm(taggedKey: any): (string, any)
		local opKey = type(taggedKey) == "table" and taggedKey.opKey or nil
		local purchaseKey = type(taggedKey) == "table" and taggedKey.purchaseKey or nil
		if type(opKey) == "string" and purchaseKey == nil then
			return confirmBy(byOp(opKey), true)
		elseif type(purchaseKey) == "string" and opKey == nil then
			return confirmBy(byReceipt(purchaseKey), true)
		end
		return "unknown", { reason = "invalid-key", saveRequested = false }
	end

	-- `fresh` is true only for a successful uncached read of the held session. A stored profile
	-- without a section is passed on as section = nil (the reconciler treats it as undecided). Items
	-- mode: a valid section next to incoherent items data is a "non-retryable" failure without a
	-- section. An invalid section is passed on unchanged for the reconciler to refuse; the clock
	-- check is left to the reconciler too.
	function journal.readForReconcile(): any
		local status, detail = "fenced", nil :: any
		if bound and not fenced then
			status, detail = readStore()
		end
		if status == "held" and not fenced then
			local section = detail[SECTION]
			-- storedItemsProblem indexes the section, so only a structurally valid one reaches it.
			if
				items == nil
				or not core.checkSection(section, nil, config).ok
				or not storedItemsProblem(detail)
			then
				return { fresh = true, ok = true, section = section }
			end
		end
		local class = if status == "failed" then detail else "non-retryable"
		return { fresh = false, ok = false, failure = { class = class } }
	end

	return table.freeze(journal)
end

return TransactionJournal
