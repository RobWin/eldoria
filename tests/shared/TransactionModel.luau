--!strict
-- TEST-ONLY MODEL of the ESCROW transaction state machine proposed in docs/adr/0025 (Status: Proposed).
-- Lives under tests/, runs under Lune only, is wired into nothing, and is NOT an implementation and
-- NOT a contract. Pure: no Roblox APIs, no I/O, no require, no `script`; every dependency is injected.
-- Guarantees checked against this model are MODEL-LEVEL guarantees, not the T06 crash-at-each-transition
-- evidence and not exactly-once claims.
--
-- Design in one paragraph: a DEBITING participant's value moves into an escrow entry inside its own
-- journal record in ONE durable write (reserve). A CREDITING participant's reserve only records a HELD
-- credit and holds capacity; no spendable value changes. The coordinator decision is ONE key with a
-- compare-and-set value `commit` or `abort`; that write is the point of no return. After `commit` each
-- entry is settled (consumed / credited) by an idempotent write that is retried and never compensated.
-- After a durable `abort` the coordinator writes a TOMBSTONE to EVERY participant named in the terms (also
-- one that refused, timed out or never answered); the same write returns any escrow/held entry it finds
-- for the txId. A reserve write is refused inside the participant's own write when the txId has a
-- tombstone (same key, so no cross-key read) or when now >= expiresAt - skew. `expiresAt` is mandatory.
-- A participant-side reconciler, driven only by the participant's OWN entries, reads the decision key and
-- settles, returns, or (past expiry, no decision) writes `abort` by compare-and-set and follows the value
-- READ BACK. An undecided, not yet expired entry stays and is REPORTED.
--
-- Store contract (ADR 0018 / src/server/ReceiptLedger.luau): `commit` returns ONLY
-- "committed" | "duplicate" | "unknown". Everything the contract does not decide is an explicit fake
-- hook OUTSIDE commit, labelled MODEL ASSUMPTION below and listed in the ADR open questions:
--   MA-1 definite refusal inside the participant's own write (`hooks.accepts`): funds, item held,
--        tombstone, expired reserve, capacity hold. The store dedupes an applied key BEFORE the refusal
--        check runs, so a replay is never a refusal.
--   MA-2 durable read of one idempotency key and of the decision key (`hooks.durableRead`,
--        `hooks.durableReadDecision`); either may fail (nil / false)
--   MA-3 termsHash comparison (`hooks.hash`; a canonical string here, NOT a real hash)
--   MA-4 participant readiness (`hooks.isReady`, stand-in for the PlayerLoadGate)
--   MA-5 coordinator progress marks and state changes (other than the decision write), including the
--        pending-tombstone note in the participant mailbox, do not fault
--   MA-6 capacity is a slot count, not ADR 0022 grid footprints; within ONE entry the held credit
--        slots share the escrowed debit slots, because settle and return are single writes
--   MA-7 the decision key is first-writer-wins (`commit` on an existing key returns "duplicate" and
--        keeps the recorded value); the recorded value is only known through a durable read
--   MA-8 a reserve/decision/return write that returns "unknown" puts the COORDINATOR in_doubt; a settle
--        write that returns "unknown" puts the ENTRY in_doubt (the coordinator is already terminal)
--   MA-9 a participant can read the decision key and write it by compare-and-set in separate calls (its
--        own update callback is NOT assumed to read another key); the write is followed by a read back
--   MA-10 the participant judges expiry on its own clock (`hooks.clockOffset`) with the model parameter
--        `skew`; the real clock source is open

local M = {}

type Obj = { [string]: any }

-- Legal coordinator transitions (ADR table). Terminal states have no outgoing edge.
M.TERMINAL = { committed = true, compensated = true, cancelled = true } :: { [string]: boolean }
M.LEGAL = {
	proposed = { reserved = true, cancelled = true, compensating = true, in_doubt = true },
	reserved = { committed = true, compensating = true, in_doubt = true },
	compensating = { compensated = true, in_doubt = true },
	in_doubt = { proposed = true, reserved = true, committed = true, compensating = true },
	committed = {},
	compensated = {},
	cancelled = {},
} :: { [string]: { [string]: boolean } }

-- Legal participant entry edges: debit side escrowed, credit side held.
M.ENTRY_LEGAL = {
	escrowed = { consumed = true, returned = true },
	held = { credited = true, released = true },
	consumed = {},
	returned = {},
	credited = {},
	released = {},
} :: { [string]: { [string]: boolean } }

M.MAX_SETTLE_ATTEMPTS = 5

function M.backoff(attempts: number): number
	return math.min(2 ^ attempts, 64)
end

function M.key(txId: string, participantId: string, step: string): string
	return txId .. ":" .. participantId .. ":" .. step
end

local function canon(v: any): string
	if type(v) == "table" then
		local keys: { any } = {}
		for k in pairs(v) do
			table.insert(keys, k)
		end
		table.sort(keys, function(a: any, b: any): boolean
			return tostring(a) < tostring(b)
		end)
		local parts: { string } = {}
		for _, k in ipairs(keys) do
			table.insert(parts, tostring(k) .. "=" .. canon(v[k]))
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return tostring(v)
end
M.canon = canon

-- Seeded LCG so loops are deterministic (no wall clock, no library RNG).
function M.newRng(seed: number): (number) -> number
	local state = seed % 2147483648
	return function(n: number): number
		state = (state * 1103515245 + 12345) % 2147483648
		return (state % n) + 1
	end
end

-- Fake clock: advances only when told.
function M.newClock(): { now: () -> number, advance: (number) -> () }
	local t = 0
	return {
		now = function(): number
			return t
		end,
		advance = function(dt: number)
			t += dt
		end,
	}
end

-- Slots a participant occupies: spendable items plus, per live entry, the larger of its escrowed and
-- held item counts (MA-6).
function M.occupied(part: Obj): number
	local n = 0
	for _ in pairs(part.items) do
		n += 1
	end
	for _, e in pairs(part.entries) do
		local o = if e.outState == "escrowed" then #e.outItems else 0
		local h = if e.inState == "held" then #e.inItems else 0
		n += math.max(o, h)
	end
	return n
end

local function writeReserve(part: Obj, txId: string, delta: Obj, meta: Obj)
	-- The entry carries what the participant needs to reconcile it on its own: binding and expiry.
	local e: Obj = {
		outGold = {},
		outItems = {},
		inGold = {},
		inItems = {},
		termsHash = meta.termsHash,
		termsVersion = meta.termsVersion,
		expiresAt = meta.expiresAt,
	}
	for cur, amt in pairs(delta.gold or {}) do
		if amt < 0 then
			part.gold[cur] = (part.gold[cur] or 0) + amt
			e.outGold[cur] = -amt
		elseif amt > 0 then
			e.inGold[cur] = amt
		end
	end
	for _, id in ipairs(delta.itemsOut or {}) do
		part.items[id] = nil
		table.insert(e.outItems, id)
	end
	for _, id in ipairs(delta.itemsIn or {}) do
		table.insert(e.inItems, id)
	end
	if next(e.outGold) ~= nil or #e.outItems > 0 then
		e.outState = "escrowed"
	end
	if next(e.inGold) ~= nil or #e.inItems > 0 then
		e.inState = "held"
	end
	part.entries[txId] = e
	part.revision += 1
end

local function writeSettle(part: Obj, txId: string)
	local e = part.entries[txId]
	if e == nil then
		return
	end
	if e.outState == "escrowed" then
		e.outState = "consumed"
	end
	if e.inState == "held" then
		for cur, amt in pairs(e.inGold) do
			part.gold[cur] = (part.gold[cur] or 0) + amt
		end
		for _, id in ipairs(e.inItems) do
			part.items[id] = true
		end
		e.inState = "credited"
	end
	part.revision += 1
end

-- Tombstone write: marks the txId AND returns whatever escrow / held credit it finds, in ONE write.
local function writeReturn(part: Obj, txId: string)
	part.tombstones[txId] = true
	local e = part.entries[txId]
	if e ~= nil then
		if e.outState == "escrowed" then
			for cur, amt in pairs(e.outGold) do
				part.gold[cur] = (part.gold[cur] or 0) + amt
			end
			for _, id in ipairs(e.outItems) do
				part.items[id] = true
			end
			e.outState = "returned"
		end
		if e.inState == "held" then
			e.inState = "released"
		end
	end
	part.revision += 1
end

-- In-memory fake store. `plan[n]` injects a fault at the n-th durable write attempt (commit call):
--   "unknown-applied"     write lands, commit returns "unknown"
--   "unknown-not-applied" write does not land, commit returns "unknown"
--   "fail-definite"       consumed by the default refusal hook (MA-1) for a reserve before commit is called
-- `store.afterWrite(key)` runs after every write that landed (per-step invariant hook for tests).
function M.newStore(
	initial: { [string]: { gold: { [string]: number }?, items: { string }?, capacity: number? } }
): any
	local data: Obj = { parts = {}, keys = {}, decisions = {}, coords = {}, mailbox = {}, log = {} }
	for id, spec in pairs(initial) do
		local items: { [string]: boolean } = {}
		for _, item in ipairs(spec.items or {}) do
			items[item] = true
		end
		data.parts[id] = {
			revision = 0,
			gold = table.clone(spec.gold or {}),
			items = items,
			capacity = spec.capacity,
			entries = {},
			tombstones = {},
		}
	end
	local store: Obj = { data = data, writes = 0, plan = {} :: { [number]: string }, afterWrite = nil }
	-- ONLY return values: "committed" | "duplicate" | "unknown". First writer of a key wins (MA-7).
	store.commit = function(key: string, write: () -> ()): string
		store.writes += 1
		local fault = store.plan[store.writes]
		if fault == "unknown-not-applied" then
			return "unknown"
		end
		if data.keys[key] then
			if fault == "unknown-applied" then
				return "unknown"
			end
			return "duplicate"
		end
		write()
		data.keys[key] = true
		table.insert(data.log, key)
		if store.afterWrite ~= nil then
			store.afterWrite(key)
		end
		if fault == "unknown-applied" then
			return "unknown"
		end
		return "committed"
	end
	store.snapshot = function(): string
		return canon(data)
	end
	return store
end

-- Per currency and per item id, counted once: spendable + escrow of undecided/aborted transactions that
-- is not yet returned + held credits of COMMITTED transactions that are not yet credited.
function M.totals(store: any): { gold: { [string]: number }, items: { [string]: number } }
	local gold: { [string]: number } = {}
	local items: { [string]: number } = {}
	local function addGold(cur: string, amt: number)
		gold[cur] = (gold[cur] or 0) + amt
	end
	local function addItem(id: string)
		items[id] = (items[id] or 0) + 1
	end
	for _, part in pairs(store.data.parts) do
		for cur, amt in pairs(part.gold) do
			addGold(cur, amt)
		end
		for id in pairs(part.items) do
			addItem(id)
		end
		for txId, e in pairs(part.entries) do
			if store.data.decisions[txId] == "commit" then
				if e.inState == "held" then
					for cur, amt in pairs(e.inGold) do
						addGold(cur, amt)
					end
					for _, id in ipairs(e.inItems) do
						addItem(id)
					end
				end
			elseif e.outState == "escrowed" then
				for cur, amt in pairs(e.outGold) do
					addGold(cur, amt)
				end
				for _, id in ipairs(e.outItems) do
					addItem(id)
				end
			end
		end
	end
	return { gold = gold, items = items }
end

function M.sameTotals(a: any, b: any): boolean
	return canon(a) == canon(b)
end

-- Local owner operations (not transactions): a spend only ever touches SPENDABLE value.
function M.spend(store: any, pid: string, what: { gold: { [string]: number }?, items: { string }? }): boolean
	local part = store.data.parts[pid]
	for cur, amt in pairs(what.gold or {}) do
		if (part.gold[cur] or 0) < amt then
			return false
		end
	end
	for _, id in ipairs(what.items or {}) do
		if not part.items[id] then
			return false
		end
	end
	for cur, amt in pairs(what.gold or {}) do
		part.gold[cur] -= amt
	end
	for _, id in ipairs(what.items or {}) do
		part.items[id] = nil
	end
	part.revision += 1
	return true
end

-- Local pickup of one item; respects held capacity.
function M.grant(store: any, pid: string, id: string): boolean
	local part = store.data.parts[pid]
	if part.capacity ~= nil and M.occupied(part) + 1 > part.capacity then
		return false
	end
	part.items[id] = true
	part.revision += 1
	return true
end

-- True when every entry of the tx on every participant is in a terminal entry state.
function M.entriesTerminal(store: any, txId: string): boolean
	for _, part in pairs(store.data.parts) do
		local e = part.entries[txId]
		if e ~= nil and (e.outState == "escrowed" or e.inState == "held") then
			return false
		end
	end
	return true
end

-- Default fake hooks. `ready` is the gate stand-in (MA-4), `deny["pid:step"]` a persistent refusal (MA-1).
function M.newHooks(store: any, ready: { [string]: boolean }): any
	local hooks: Obj = {
		ready = ready,
		deny = {} :: { [string]: boolean },
		readFailures = 0,
		-- MA-10: the participant's clock minus the coordinator's clock, per participant.
		clockOffset = {} :: { [string]: number },
		-- Test seam: runs right before a reconciler compare-and-set of the decision key (a rival write).
		beforeCas = nil :: ((string) -> ())?,
	}
	hooks.isReady = function(pid: string): boolean
		return hooks.ready[pid] == true
	end
	-- MA-3: canonical string, not a cryptographic hash.
	hooks.hash = function(terms: Obj): string
		local out: { string } = { "v" .. tostring(terms.version) .. "@" .. tostring(terms.expiresAt) }
		for _, p in ipairs(terms.participants) do
			local d = p.delta
			local outs = table.clone(d.itemsOut or {})
			local ins = table.clone(d.itemsIn or {})
			table.sort(outs)
			table.sort(ins)
			table.insert(
				out,
				p.id
					.. "|"
					.. canon(d.gold or {})
					.. "|"
					.. table.concat(outs, ",")
					.. "|"
					.. table.concat(ins, ",")
			)
		end
		return table.concat(out, ";")
	end
	-- MA-2: durable read of one key; nil simulates a failed read. Never decides on its own.
	hooks.durableRead = function(key: string): boolean?
		if hooks.readFailures > 0 then
			hooks.readFailures -= 1
			return nil
		end
		return store.data.keys[key] == true
	end
	-- MA-2: durable read of the decision key: (readOk, recordedValue or nil when nothing is recorded).
	hooks.durableReadDecision = function(txId: string): (boolean, string?)
		if hooks.readFailures > 0 then
			hooks.readFailures -= 1
			return false, nil
		end
		return true, store.data.decisions[txId]
	end
	-- MA-1: definite refusal of a step by its participant, evaluated inside the participant's own write.
	-- The store has already deduped an applied key, so this never sees a replay. `ctx` carries the
	-- participant's clock reading (`now`), the terms' `expiresAt` and the model `skew`.
	hooks.accepts = function(
		txId: string,
		pid: string,
		step: string,
		delta: Obj?,
		_key: string,
		ctx: Obj
	): (boolean, string)
		if step ~= "decision" and hooks.deny[pid .. ":" .. step] then
			return false, "denied"
		end
		if step == "reserve" then
			local n = store.writes + 1
			if store.plan[n] == "fail-definite" then
				store.plan[n] = nil
				return false, "injected-refusal"
			end
		end
		if step == "decision" then
			return true, "ok"
		end
		local part = store.data.parts[pid]
		if part == nil then
			return false, "unknown-participant"
		end
		if step ~= "reserve" then
			return true, "ok" -- the machine orders settle/return after the durable decision
		end
		if delta == nil then
			return false, "unknown-participant"
		end
		if part.tombstones[txId] then
			return false, "tombstoned"
		end
		-- Mandatory expiry: no reserve lands at or after expiresAt - skew (participant's own clock).
		if type(ctx.expiresAt) ~= "number" or ctx.now >= ctx.expiresAt - ctx.skew then
			return false, "expired"
		end
		for cur, amt in pairs(delta.gold or {}) do
			if (part.gold[cur] or 0) + math.min(amt, 0) < 0 then
				return false, "insufficient-" .. cur
			end
		end
		for _, id in ipairs(delta.itemsOut or {}) do
			if not part.items[id] then
				return false, "item-not-held"
			end
		end
		for _, id in ipairs(delta.itemsIn or {}) do
			if part.items[id] then
				return false, "item-already-held"
			end
			for _, e in pairs(part.entries) do
				for _, other in ipairs(e.outItems) do
					if other == id and e.outState == "escrowed" then
						return false, "item-already-held"
					end
				end
				for _, other in ipairs(e.inItems) do
					if other == id and e.inState == "held" then
						return false, "item-already-held"
					end
				end
			end
		end
		if part.capacity ~= nil then
			local nOut, nIn = #(delta.itemsOut or {}), #(delta.itemsIn or {})
			if M.occupied(part) - nOut + math.max(nOut, nIn) > part.capacity then
				return false, "capacity-hold-refused"
			end
		end
		return true, "ok"
	end
	return hooks
end

local function isFiniteNumber(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- Validates shape and balance of terms; returns nil when fine, else a reason. Participant order is free.
local function termsProblem(terms: any): string?
	if type(terms) ~= "table" or not isFiniteNumber(terms.version) or type(terms.participants) ~= "table" then
		return "invalid-terms"
	end
	if not isFiniteNumber(terms.expiresAt) then -- mandatory: nil is rejected
		return "invalid-terms"
	end
	if #terms.participants == 0 then
		return "invalid-terms"
	end
	local seen: { [string]: boolean } = {}
	local goldSum: { [string]: number } = {}
	local itemNet: { [string]: number } = {}
	for _, p in ipairs(terms.participants) do
		if
			type(p) ~= "table"
			or type(p.id) ~= "string"
			or p.id == ""
			or seen[p.id]
			or type(p.delta) ~= "table"
		then
			return "invalid-terms"
		end
		seen[p.id] = true
		for cur, amt in pairs(p.delta.gold or {}) do
			if type(cur) ~= "string" or not isFiniteNumber(amt) then
				return "invalid-terms"
			end
			goldSum[cur] = (goldSum[cur] or 0) + amt
		end
		for _, id in ipairs(p.delta.itemsOut or {}) do
			itemNet[id] = (itemNet[id] or 0) - 1
		end
		for _, id in ipairs(p.delta.itemsIn or {}) do
			itemNet[id] = (itemNet[id] or 0) + 1
		end
	end
	for _, v in pairs(goldSum) do
		if v ~= 0 then
			return "unbalanced-terms"
		end
	end
	for _, v in pairs(itemNet) do
		if v ~= 0 then
			return "unbalanced-terms"
		end
	end
	return nil
end

-- deps = { store, hooks, clock: () -> number }
function M.new(deps: { store: any, hooks: any, clock: () -> number, skew: number? }): any
	local store, hooks, clock = deps.store, deps.hooks, deps.clock
	local skew: number = deps.skew or 0 -- MA-10, default 0
	local coords: Obj = store.data.coords
	local machine: Obj = {
		rejections = {} :: { { txId: string, reason: string } },
		terminalCount = {} :: { [string]: number },
		history = {} :: { [string]: { string } },
		entryHistory = {} :: { [string]: { string } },
		loadLog = {} :: { string },
		stuck = {} :: { [string]: string },
		-- Entries the participant-side reconciler found unresolved ("pid:txId" -> reason). Never silent.
		reported = {} :: { [string]: string },
	}

	local function reject(txId: string, reason: string): (boolean, string)
		table.insert(machine.rejections, { txId = txId, reason = reason })
		return false, reason
	end

	local function bind(rec: Obj): Obj
		return { termsHash = rec.termsHash, termsVersion = rec.termsVersion }
	end

	-- Every step must carry the terms it was built for (not opt-in). Returns a reason or nil.
	local function bindingProblem(rec: Obj, binding: Obj?): string?
		if binding == nil or binding.termsHash == nil or binding.termsVersion == nil then
			return "terms-binding-missing"
		end
		if binding.termsHash ~= rec.termsHash or binding.termsVersion ~= rec.termsVersion then
			return "terms-mismatch"
		end
		return nil
	end

	local function participantOf(rec: Obj, pid: string): Obj?
		for _, p in ipairs(rec.terms.participants) do
			if p.id == pid then
				return p
			end
		end
		return nil
	end

	local function allReserved(rec: Obj, extraKey: string?): boolean
		for _, p in ipairs(rec.terms.participants) do
			local k = M.key(rec.txId, p.id, "reserve")
			if not rec.done[k] and k ~= extraKey then
				return false
			end
		end
		return true
	end

	-- EVERY named participant needs a tombstone write, or a recorded pending tombstone (mailbox).
	local function allReturned(rec: Obj): boolean
		for _, p in ipairs(rec.terms.participants) do
			if not rec.done[M.key(rec.txId, p.id, "return")] and not rec.pending[p.id] then
				return false
			end
		end
		return true
	end

	-- What a durable read of the doubtful key permits as the next state.
	function machine.expectedTarget(rec: Obj, applied: boolean, value: string?): string
		local step = rec.doubt.step
		if step == "reserve" then
			if applied and allReserved(rec, rec.doubt.key) then
				return "reserved"
			end
			return "proposed"
		elseif step == "decision" then
			if applied and value == "commit" then
				return "committed"
			elseif applied and value == "abort" then
				return if rec.attempted then "compensating" else "proposed"
			end
			return rec.doubt.from
		end
		-- return step: from a never attempted proposed (cancel path) it stays proposed
		return if rec.doubt.from == "proposed" then "proposed" else "compensating"
	end

	function machine.state(txId: string): string?
		local rec = coords[txId]
		return if rec then rec.state else nil
	end

	-- Core guarded transition. A rejection mutates no durable state (it only appends to machine.rejections).
	-- ctx.termsHash and ctx.termsVersion are REQUIRED.
	function machine.transition(txId: string, to: string, ctx: Obj?): (boolean, string)
		local c: Obj = ctx or {}
		local rec = coords[txId]
		if rec == nil then
			return reject(txId, "unknown-tx")
		end
		local bad = bindingProblem(rec, c)
		if bad ~= nil then
			return reject(txId, bad)
		end
		if c.participantId ~= nil and not hooks.isReady(c.participantId) then
			return reject(txId, "participant-not-ready")
		end
		if to == rec.state then
			return true, "replay" -- same txId and termsHash: recorded outcome, nothing changes
		end
		if M.TERMINAL[rec.state] then
			if rec.state == "committed" and to == "compensating" then
				return reject(txId, "committed-not-reversible")
			end
			return reject(txId, "terminal-immutable")
		end
		local row = M.LEGAL[rec.state]
		if row == nil or not row[to] then
			return reject(txId, "illegal-transition")
		end
		local from: string = rec.state
		local resolved: Obj? = nil
		if to == "in_doubt" then
			local d = c.doubt
			if
				type(d) ~= "table"
				or d.from ~= from
				or type(d.key) ~= "string"
				or type(d.target) ~= "string"
			then
				return reject(txId, "in-doubt-needs-doubt-record")
			end
		elseif from == "in_doubt" then
			local ev = c.evidence
			if type(ev) ~= "table" or ev.kind ~= "durable-read" or type(ev.applied) ~= "boolean" then
				return reject(txId, "in-doubt-needs-durable-read")
			end
			if ev.key ~= rec.doubt.key then
				return reject(txId, "in-doubt-wrong-key")
			end
			if ev.target ~= rec.doubt.target then
				return reject(txId, "in-doubt-wrong-target")
			end
			if
				rec.doubt.step == "decision"
				and ev.applied
				and ev.value ~= "commit"
				and ev.value ~= "abort"
			then
				return reject(txId, "in-doubt-bad-decision-value")
			end
			if to ~= machine.expectedTarget(rec, ev.applied, ev.value) then
				return reject(txId, "in-doubt-target-mismatch")
			end
			resolved = ev
		elseif from == "proposed" and to == "reserved" then
			if not allReserved(rec, nil) then
				return reject(txId, "reserve-incomplete")
			end
		elseif from == "proposed" and to == "cancelled" then
			if rec.attempted then
				return reject(txId, "cancel-after-reserve-attempt")
			end
			if rec.decided ~= "abort" then
				return reject(txId, "abort-not-durable")
			end
			if not allReturned(rec) then
				return reject(txId, "return-incomplete")
			end
		elseif from == "proposed" and to == "compensating" then
			if not rec.attempted then
				return reject(txId, "nothing-to-compensate")
			end
			if rec.decided ~= "abort" then
				return reject(txId, "abort-not-durable")
			end
		elseif from == "reserved" and to == "compensating" then
			if rec.decided ~= "abort" then
				return reject(txId, "abort-not-durable")
			end
		elseif from == "reserved" and to == "committed" then
			if rec.decided ~= "commit" then
				return reject(txId, "decision-not-durable")
			end
		elseif from == "compensating" and to == "compensated" then
			if not allReturned(rec) then
				return reject(txId, "return-incomplete")
			end
		end
		-- accepted: mutate
		rec.state = to
		rec.updatedAt = clock()
		if to == "in_doubt" then
			rec.doubt = c.doubt
		elseif from == "in_doubt" then
			local ev = resolved :: Obj
			if rec.doubt.step == "decision" then
				if ev.applied then
					rec.decided = ev.value
					rec.done[rec.doubt.key] = true
				end
			elseif ev.applied then
				rec.done[rec.doubt.key] = true
			end
			rec.doubt = nil
		end
		local h = machine.history[txId]
		if h == nil then
			h = {}
			machine.history[txId] = h
		end
		table.insert(h, from .. ">" .. to)
		if M.TERMINAL[to] then
			machine.terminalCount[txId] = (machine.terminalCount[txId] or 0) + 1
		end
		return true, "ok"
	end

	local function go(rec: Obj, to: string, extra: Obj?): (boolean, string)
		local c: Obj = extra or {}
		c.termsHash = rec.termsHash
		c.termsVersion = rec.termsVersion
		return machine.transition(rec.txId, to, c)
	end

	function machine.propose(
		txId: string,
		terms: any,
		expectedRevisions: { [string]: number }?
	): (boolean, string)
		local problem = termsProblem(terms)
		if problem ~= nil then
			return reject(txId, problem)
		end
		local hash: string = hooks.hash(terms)
		local existing = coords[txId]
		if existing ~= nil then
			if existing.termsHash ~= hash or existing.termsVersion ~= terms.version then
				return reject(txId, "terms-mismatch")
			end
			return true, "replay"
		end
		for _, p in ipairs(terms.participants) do
			if not hooks.isReady(p.id) then
				return reject(txId, "participant-not-ready")
			end
			local part = store.data.parts[p.id]
			if part == nil then
				return reject(txId, "unknown-participant")
			end
			if expectedRevisions ~= nil and expectedRevisions[p.id] ~= part.revision then
				return reject(txId, "stale-revision")
			end
		end
		coords[txId] = {
			txId = txId,
			termsHash = hash,
			termsVersion = terms.version,
			terms = terms,
			state = "proposed",
			attempted = false,
			wantAbort = false,
			decided = nil,
			tried = {},
			pending = {},
			done = {},
			entry = {},
			entryDoubt = {},
			updatedAt = clock(),
		}
		machine.history[txId] = { "(none)>proposed" }
		return true, "ok"
	end

	-- One durable write through store.commit. Returns "committed" | "duplicate" | "unknown", or
	-- "refused" (MA-1) with a reason. Touches no coordinator memory.
	-- `meta` (reserve only) = { termsHash, termsVersion, expiresAt } as carried by the reserve request.
	-- The store dedupes an applied key before the participant's refusal check runs (MA-1).
	local function performRaw(
		txId: string,
		pid: string,
		step: string,
		value: string?,
		delta: Obj?,
		meta: Obj?
	): (string, string)
		local key = M.key(txId, pid, step)
		if not store.data.keys[key] then
			local ctx: Obj = {
				now = clock() + (hooks.clockOffset[pid] or 0),
				expiresAt = if meta then meta.expiresAt else nil,
				skew = skew,
			}
			local ok, why = hooks.accepts(txId, pid, step, delta, key, ctx)
			if not ok then
				return "refused", why
			end
		end
		local write: () -> ()
		if step == "decision" then
			write = function()
				store.data.decisions[txId] = value
			end
		elseif step == "reserve" then
			write = function()
				writeReserve(store.data.parts[pid], txId, delta :: Obj, meta :: Obj)
			end
		elseif step == "settle" then
			write = function()
				writeSettle(store.data.parts[pid], txId)
			end
		else
			write = function()
				writeReturn(store.data.parts[pid], txId)
			end
		end
		return store.commit(key, write), "ok"
	end

	local function perform(rec: Obj, pid: string, step: string, value: string?): (string, string)
		local p = participantOf(rec, pid)
		local delta: Obj? = if p then p.delta else nil
		local meta: Obj = {
			termsHash = rec.termsHash,
			termsVersion = rec.termsVersion,
			expiresAt = rec.terms.expiresAt,
		}
		return performRaw(rec.txId, pid, step, value, delta, meta)
	end

	-- Participant side of a (possibly stale or re-driven) reserve request. It does not consult the
	-- coordinator's current state; the participant's own tombstone and checks decide.
	function machine.deliverReserve(txId: string, pid: string, binding: Obj?): (string, string)
		local rec = coords[txId]
		if rec == nil then
			local _, why = reject(txId, "unknown-tx")
			return "rejected", why
		end
		local bad = bindingProblem(rec, binding)
		if bad ~= nil then
			local _, why = reject(txId, bad)
			return "rejected", why
		end
		if participantOf(rec, pid) == nil then
			local _, why = reject(txId, "unknown-participant")
			return "rejected", why
		end
		if not hooks.isReady(pid) then
			local _, why = reject(txId, "participant-not-ready")
			return "rejected", why
		end
		return perform(rec, pid, "reserve", nil)
	end

	local function entryNote(txId: string, pid: string, edge: string)
		local k = txId .. ":" .. pid
		local h = machine.entryHistory[k]
		if h == nil then
			h = {}
			machine.entryHistory[k] = h
		end
		table.insert(h, edge)
	end

	-- One durable step. Steps: reserve (proposed), decision (value commit|abort), settle (committed),
	-- return (compensating). `binding` is REQUIRED. `loading` lets a participant that is not yet Ready
	-- apply its pending entry on profile load.
	-- Returns the store result, or "refused" / "rejected" / "deferred" / "read-failed" with a reason.
	function machine.applyStep(
		txId: string,
		pid: string,
		step: string,
		binding: Obj?,
		value: string?,
		loading: boolean?
	): (string, string)
		local rec = coords[txId]
		if rec == nil then
			local _, why = reject(txId, "unknown-tx")
			return "rejected", why
		end
		local bad = bindingProblem(rec, binding)
		if bad ~= nil then
			local _, why = reject(txId, bad)
			return "rejected", why
		end
		local key = M.key(txId, pid, step)
		if step == "decision" and value ~= "commit" and value ~= "abort" then
			local _, why = reject(txId, "bad-decision-value")
			return "rejected", why
		end
		if not rec.done[key] then
			local okState = false
			if step == "reserve" then
				okState = rec.state == "proposed" and not rec.wantAbort
			elseif step == "decision" then
				okState = rec.state == "reserved" or (rec.state == "proposed" and value == "abort")
			elseif step == "settle" then
				okState = rec.state == "committed"
			elseif step == "return" then
				-- tombstone write: after a durable abort, in compensating or on the cancel path
				okState = rec.decided == "abort"
					and (rec.state == "compensating" or (rec.state == "proposed" and not rec.attempted))
			end
			if not okState then
				local _, why = reject(txId, "wrong-state")
				return "rejected", why
			end
		end
		if
			step == "decision"
			and value == "commit"
			and not rec.done[key]
			and clock() >= rec.terms.expiresAt
		then
			local _, why = reject(txId, "expired-commit") -- expiry is an abort trigger
			return "rejected", why
		end
		if step ~= "decision" then
			if participantOf(rec, pid) == nil then
				local _, why = reject(txId, "unknown-participant")
				return "rejected", why
			end
			if not hooks.isReady(pid) and not loading then
				if step == "reserve" then
					local _, why = reject(txId, "participant-not-ready")
					return "rejected", why
				end
				return "deferred", "participant-not-ready"
			end
			if step == "settle" and rec.entryDoubt[pid] ~= nil then
				local _, why = reject(txId, "entry-in-doubt")
				return "rejected", why
			end
		end
		local result, why = perform(rec, pid, step, value)
		if result == "refused" then
			return result, why
		end
		if step == "reserve" then
			rec.attempted = true
			rec.tried[pid] = true
		end
		if result == "unknown" then
			if step == "settle" then
				rec.entryDoubt[pid] = { key = key, step = step }
				entryNote(txId, pid, "pending>in_doubt")
			else
				go(rec, "in_doubt", {
					doubt = {
						key = key,
						step = step,
						pid = pid,
						target = pid,
						from = rec.state,
						value = value,
					},
				})
			end
			return result, "ok"
		end
		if step == "decision" then
			if result == "committed" then
				rec.decided = value
			else
				-- duplicate: another writer (or an earlier attempt of ours) recorded a value. READ it.
				local readOk, recorded = hooks.durableReadDecision(txId)
				if not readOk or recorded == nil then
					return "read-failed", "decision-read-failed"
				end
				rec.decided = recorded
			end
		end
		rec.done[key] = true
		if step == "settle" then
			entryNote(txId, pid, "pending>settled")
		end
		return result, "ok"
	end

	-- After a durable decision: follow what is RECORDED, never what we wrote.
	local function follow(rec: Obj, result: string): string
		if rec.decided == "commit" then
			if rec.state == "reserved" then
				go(rec, "committed")
			else
				machine.stuck[rec.txId] = "commit-recorded-before-all-reserved"
				return "stuck"
			end
		elseif rec.decided == "abort" then
			if rec.attempted then
				go(rec, "compensating")
			end -- nothing attempted: stays proposed, the cancel path tombstones every participant
		end
		return result
	end

	local function decide(rec: Obj, value: string): string
		local r = machine.applyStep(rec.txId, "coord", "decision", bind(rec), value)
		if r ~= "committed" and r ~= "duplicate" then
			return r
		end
		return follow(rec, r)
	end

	-- After a durable abort: the TOMBSTONE write goes to EVERY participant named in the terms, also one
	-- that refused, timed out or never answered; the same write returns any escrow or held credit found
	-- for the txId. One durable write per call. A participant that never took part (not tried) and is not
	-- Ready gets a recorded PENDING tombstone in its mailbox instead (MA-5); it applies it on its next
	-- load before Ready and it is reported until then. A participant that may hold an entry must be
	-- reached: the coordinator waits (deferred).
	local function tombstoneAll(rec: Obj): string
		local txId = rec.txId
		local deferred = false
		for _, p in ipairs(rec.terms.participants) do
			local pid: string = p.id
			if not rec.done[M.key(txId, pid, "return")] and not rec.pending[pid] then
				if not rec.tried[pid] and not hooks.isReady(pid) then
					rec.pending[pid] = true
					local box: Obj? = store.data.mailbox[pid]
					if box == nil then
						box = {}
						store.data.mailbox[pid] = box
					end
					(box :: Obj)[txId] = true
				else
					local r, why = machine.applyStep(txId, pid, "return", bind(rec))
					if r == "refused" then
						machine.stuck[txId] = why -- never guess: stays where it is, reported
						return "stuck"
					elseif r == "deferred" then
						deferred = true
					else
						machine.stuck[txId] = nil
						return r
					end
				end
			end
		end
		if deferred then
			return "deferred"
		end
		local target = if rec.state == "proposed" then "cancelled" else "compensated"
		go(rec, target)
		return target
	end

	-- Performs the next single durable action of a transaction (coordinator side).
	function machine.advance(txId: string): string
		local rec = coords[txId]
		if rec == nil then
			return "unknown-tx"
		end
		if M.TERMINAL[rec.state] then
			return "terminal"
		end
		if rec.state == "in_doubt" then
			return "in_doubt"
		end
		-- Expiry is an ABORT trigger only; it is never a state change by itself.
		if (rec.state == "proposed" or rec.state == "reserved") and clock() >= rec.terms.expiresAt then
			rec.wantAbort = true
		end
		if rec.state == "proposed" then
			if rec.wantAbort then
				-- cancel path (nothing attempted) also needs a durable abort and a tombstone everywhere
				if rec.attempted or rec.decided ~= "abort" then
					return decide(rec, "abort")
				end
				return tombstoneAll(rec)
			end
			for _, p in ipairs(rec.terms.participants) do
				if not rec.done[M.key(txId, p.id, "reserve")] then
					local r = machine.applyStep(txId, p.id, "reserve", bind(rec))
					if r == "refused" then
						rec.wantAbort = true
					end
					return r
				end
			end
			go(rec, "reserved")
			return "reserved"
		end
		if rec.state == "reserved" then
			return decide(rec, if rec.wantAbort then "abort" else "commit")
		end
		-- compensating: the abort is durable; tombstone and return every participant
		return tombstoneAll(rec)
	end

	-- Leaves in_doubt ONLY through a durable read of the doubtful key / decision (MA-2).
	function machine.recover(txId: string): string
		local rec = coords[txId]
		if rec == nil or rec.state ~= "in_doubt" then
			return "not-in-doubt"
		end
		local applied: boolean
		local value: string? = nil
		if rec.doubt.step == "decision" then
			local readOk, recorded = hooks.durableReadDecision(txId)
			if not readOk then
				return "read-failed"
			end
			applied = recorded ~= nil
			value = recorded
		else
			local read: boolean? = hooks.durableRead(rec.doubt.key)
			if read == nil then
				return "read-failed"
			end
			applied = read
		end
		local target = machine.expectedTarget(rec, applied, value)
		local ok = go(rec, target, {
			evidence = {
				kind = "durable-read",
				key = rec.doubt.key,
				target = rec.doubt.target,
				applied = applied,
				value = value,
			},
		})
		return if ok then target else "rejected"
	end

	-- A timeout alone never resolves in_doubt: it is offered to the machine as evidence and refused.
	function machine.onTimeout(txId: string): (boolean, string)
		local rec = coords[txId]
		if rec == nil or rec.state ~= "in_doubt" then
			return false, "not-in-doubt"
		end
		local target = machine.expectedTarget(rec, false, nil)
		return go(rec, target, {
			evidence = {
				kind = "timeout",
				key = rec.doubt.key,
				target = rec.doubt.target,
				applied = false,
			},
		})
	end

	-- Entry-level in_doubt (a settle write returned unknown). Left only by a durable read of its key.
	function machine.resolveEntry(txId: string, pid: string, ev: any, binding: Obj?): (boolean, string)
		local rec = coords[txId]
		if rec == nil then
			return reject(txId, "unknown-tx")
		end
		local bad = bindingProblem(rec, binding)
		if bad ~= nil then
			return reject(txId, bad)
		end
		local d = rec.entryDoubt[pid]
		if d == nil then
			return reject(txId, "entry-not-in-doubt")
		end
		if type(ev) ~= "table" or ev.kind ~= "durable-read" or type(ev.applied) ~= "boolean" then
			return reject(txId, "in-doubt-needs-durable-read")
		end
		if ev.key ~= d.key then
			return reject(txId, "in-doubt-wrong-key")
		end
		if ev.target ~= pid then
			return reject(txId, "in-doubt-wrong-target")
		end
		rec.entryDoubt[pid] = nil
		if ev.applied then
			rec.done[d.key] = true
			entryNote(txId, pid, "in_doubt>settled")
		else
			entryNote(txId, pid, "in_doubt>pending")
		end
		return true, "ok"
	end

	function machine.recoverEntry(txId: string, pid: string): string
		local rec = coords[txId]
		if rec == nil or rec.entryDoubt[pid] == nil then
			return "not-in-doubt"
		end
		local read: boolean? = hooks.durableRead(rec.entryDoubt[pid].key)
		if read == nil then
			return "read-failed"
		end
		local ok = machine.resolveEntry(txId, pid, {
			kind = "durable-read",
			key = rec.entryDoubt[pid].key,
			target = pid,
			applied = read,
		}, bind(rec))
		return if ok then (if read then "settled" else "pending") else "rejected"
	end

	function machine.onEntryTimeout(txId: string, pid: string): (boolean, string)
		local rec = coords[txId]
		if rec == nil or rec.entryDoubt[pid] == nil then
			return false, "not-in-doubt"
		end
		return machine.resolveEntry(txId, pid, {
			kind = "timeout",
			key = rec.entryDoubt[pid].key,
			target = pid,
			applied = false,
		}, bind(rec))
	end

	-- Settle writes after `commit`: idempotent per entry, retried with bounded attempts and backoff on the
	-- injected clock, reported as stuck when exhausted, NEVER compensated. Coordinator stays committed.
	function machine.settleAll(txId: string, bound: number?): string
		local rec = coords[txId]
		if rec == nil or rec.state ~= "committed" then
			return "not-committed"
		end
		for _ = 1, bound or 20 do
			local pending, progressed = false, false
			for _, p in ipairs(rec.terms.participants) do
				local pid: string = p.id
				local key = M.key(txId, pid, "settle")
				if not rec.done[key] then
					pending = true
					local st: Obj = rec.entry[pid] or { attempts = 0, nextAt = 0 }
					rec.entry[pid] = st
					if rec.entryDoubt[pid] ~= nil then
						local r = machine.recoverEntry(txId, pid)
						progressed = progressed or r == "settled" or r == "pending"
					elseif st.attempts < M.MAX_SETTLE_ATTEMPTS and clock() >= st.nextAt then
						local r, why = machine.applyStep(txId, pid, "settle", bind(rec))
						if r == "committed" or r == "duplicate" then
							progressed = true
							machine.stuck[txId .. ":" .. pid] = nil
						elseif r == "unknown" or r == "refused" then
							st.attempts += 1
							st.nextAt = clock() + M.backoff(st.attempts)
							progressed = true
							if r == "refused" then
								machine.stuck[txId .. ":" .. pid] = why
							end
							if st.attempts >= M.MAX_SETTLE_ATTEMPTS then
								machine.stuck[txId .. ":" .. pid] = "settle-attempts-exhausted"
							end
						end
					end
				end
			end
			if not pending then
				return "settled"
			end
			if not progressed then
				break
			end
		end
		return if machine.settled(txId) then "settled" else "pending"
	end

	-- Derived from the durable entries; there is no coordinator state for it.
	function machine.settled(txId: string): boolean
		local rec = coords[txId]
		if rec == nil or rec.state ~= "committed" then
			return false
		end
		for _, p in ipairs(rec.terms.participants) do
			local e = store.data.parts[p.id].entries[txId]
			if e == nil or e.outState == "escrowed" or e.inState == "held" then
				return false
			end
		end
		return true
	end

	local function sortedKeys(t: Obj): { string }
		local ids: { string } = {}
		for k in pairs(t) do
			table.insert(ids, k)
		end
		table.sort(ids)
		return ids
	end

	local function isLive(e: Obj): boolean
		return e.outState == "escrowed" or e.inState == "held"
	end

	-- Participant-side reconciler (also run on profile load). Driven ONLY by the participant's OWN record
	-- (its entries and its mailbox of pending tombstones) plus the decision key; it never enumerates the
	-- coordinator's records, so it works when the coordinator is gone. Per live entry it reads the decision
	-- key (MA-2): abort -> return + tombstone; commit -> settle; no decision and now past the entry's
	-- expiry -> write `abort` by compare-and-set (MA-9) and follow the value READ BACK, never its own;
	-- no decision and not yet expired -> the entry stays and is REPORTED. Returns "clean", "pending"
	-- (entries kept and reported) or "blocked" (a read or write did not conclude; retry).
	function machine.reconcile(pid: string, loading: boolean?): string
		local part: Obj? = store.data.parts[pid]
		if part == nil then
			return "unknown-participant"
		end
		if not loading and not hooks.isReady(pid) then
			return "not-ready"
		end
		for k in pairs(machine.reported) do
			if string.sub(k, 1, #pid + 1) == pid .. ":" then
				machine.reported[k] = nil
			end
		end
		local result = "clean"
		local function report(txId: string, reason: string, blocked: boolean)
			machine.reported[pid .. ":" .. txId] = reason
			if blocked then
				result = "blocked"
			elseif result == "clean" then
				result = "pending"
			end
		end
		local function apply(txId: string, step: string): boolean
			local r = performRaw(txId, pid, step, nil, nil, nil)
			table.insert(machine.loadLog, "apply:" .. M.key(txId, pid, step) .. ":" .. r)
			if r == "committed" or r == "duplicate" then
				return true
			end
			report(txId, step .. "-" .. r, true)
			return false
		end
		-- 1. tombstones the coordinator could not deliver while this participant was not reachable
		for _, txId in ipairs(sortedKeys(store.data.mailbox[pid] or {})) do
			if not (part :: Obj).tombstones[txId] then
				local readOk, decision = hooks.durableReadDecision(txId)
				if not readOk then
					report(txId, "decision-read-failed", true)
				elseif decision ~= "abort" then
					report(txId, "mailbox-without-abort", true)
				else
					apply(txId, "return")
				end
			end
		end
		-- 2. own live entries
		for _, txId in ipairs(sortedKeys((part :: Obj).entries)) do
			local e: Obj = (part :: Obj).entries[txId]
			if isLive(e) then
				local readOk, decision = hooks.durableReadDecision(txId)
				if not readOk then
					report(txId, "decision-read-failed", true)
				else
					local blocked = false
					if decision == nil then
						local now = clock() + (hooks.clockOffset[pid] or 0)
						if type(e.expiresAt) == "number" and now >= e.expiresAt then
							if hooks.beforeCas ~= nil then
								hooks.beforeCas(txId)
							end
							local cas = performRaw(txId, "coord", "decision", "abort", nil, nil)
							table.insert(machine.loadLog, "cas:" .. txId .. ":" .. cas)
							local readOk2, recorded = hooks.durableReadDecision(txId)
							if cas == "unknown" or not readOk2 or recorded == nil then
								report(txId, "abort-cas-not-confirmed", true)
								blocked = true
							else
								decision = recorded -- the value READ BACK, not the one we wrote
							end
						else
							report(txId, "undecided-not-expired", false)
							blocked = true
						end
					end
					if not blocked then
						if decision == "commit" then
							apply(txId, "settle")
						elseif decision == "abort" then
							apply(txId, "return")
						end
					end
				end
			end
		end
		return result
	end

	-- Profile load of a participant: its pending entries are reconciled BEFORE it becomes Ready (stand-in
	-- for the PlayerLoadGate order). Undecided entries that are not yet expired stay and are reported;
	-- they do not block Ready (their value is not spendable). A failed read or write blocks Ready.
	function machine.onProfileLoad(pid: string): string
		local r = machine.reconcile(pid, true)
		if r == "blocked" or r == "unknown-participant" then
			return "blocked"
		end
		hooks.ready[pid] = true
		table.insert(machine.loadLog, "ready:" .. pid)
		return "ready"
	end

	-- Tombstones recorded as pending and not yet applied by their participant (reported, derived).
	function machine.pendingTombstones(): { { pid: string, txId: string } }
		local out: { { pid: string, txId: string } } = {}
		for _, pid in ipairs(sortedKeys(store.data.mailbox)) do
			for _, txId in ipairs(sortedKeys(store.data.mailbox[pid])) do
				if not store.data.parts[pid].tombstones[txId] then
					table.insert(out, { pid = pid, txId = txId })
				end
			end
		end
		return out
	end

	-- Runs until terminal, in_doubt, stuck, deferred or a rejection; bounded.
	function machine.run(txId: string, bound: number?): string
		for _ = 1, bound or 50 do
			local r = machine.advance(txId)
			if
				r == "terminal"
				or r == "in_doubt"
				or r == "stuck"
				or r == "rejected"
				or r == "unknown-tx"
				or r == "deferred"
				or r == "read-failed"
			then
				break
			end
		end
		return machine.state(txId) or "none"
	end

	-- Recovery loop: durable read for in_doubt, idempotent re-drive otherwise; bounded retries.
	function machine.recoverAll(txId: string, bound: number?): string
		for _ = 1, bound or 50 do
			local state = machine.state(txId)
			if state == nil or M.TERMINAL[state] then
				break
			end
			if state == "in_doubt" then
				if machine.recover(txId) == "read-failed" then
					break
				end
			else
				local r = machine.advance(txId)
				if r == "stuck" or r == "deferred" or r == "rejected" or r == "read-failed" then
					break
				end
			end
		end
		return machine.state(txId) or "none"
	end

	-- Stuck coordinator ("txId") OR a stuck entry ("txId:participantId", e.g. settle attempts exhausted).
	function machine.isStuck(txId: string): boolean
		if machine.stuck[txId] ~= nil then
			return true
		end
		local prefix = txId .. ":"
		for k in pairs(machine.stuck) do
			if string.sub(k, 1, #prefix) == prefix then
				return true
			end
		end
		return false
	end

	-- Operator action after settle retries were exhausted: forget attempts and stuck reports.
	function machine.resetRetries(txId: string)
		local rec = coords[txId]
		if rec == nil then
			return
		end
		for _, p in ipairs(rec.terms.participants) do
			rec.entry[p.id] = nil
			machine.stuck[txId .. ":" .. p.id] = nil
		end
	end

	function machine.binding(txId: string): Obj
		return bind(coords[txId])
	end

	return machine
end

return M
