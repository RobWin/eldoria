--!strict
-- Tests for src/shared/Eldoria/TransactionCore.luau (issue #12 task T03; pure and NOT wired) and
-- for the spec conformance fixture tests/shared/TransactionSpecFixtures.luau (kinds (c), (d)).
-- Every name carries the TX id of docs/evaluation/TRANSACTION-SPEC.md section 7, its FM/INV id and
-- the spec section. Fake clock and seeded RNG only; Lune only, not mapped into the Studio engine
-- tests. Nothing here touches a DataStore, a session lock or Studio: these are model tests.
-- Subject: { core, makeFixtures, ledger = ReceiptLedger, expedition = ExpeditionRun,
--   read = fs.readFile, listAll }.
type Case = { name: string, run: (any) -> () }

local CORE_PATH = "src/shared/Eldoria/TransactionCore.luau"
local FIXTURE_PATH = "tests/shared/TransactionSpecFixtures.luau"
local T0 = 1800000000
local RUN_ID = "0f8fad5b-d9cb-469f-a165-70867728950e"

-- Park-Miller PRNG; `rng(n)` returns an integer in 1..n (the TransactionCore rng contract).
local function newRng(seed: number): (number) -> number
	local state = seed % 2147483647
	if state <= 0 then
		state += 2147483646
	end
	return function(n: number): number
		state = (state * 48271) % 2147483647
		return 1 + state % n
	end
end

local function snapshot(value: any): string
	if type(value) ~= "table" then
		return type(value) .. ":" .. tostring(value)
	end
	local keys = {}
	for k in pairs(value) do
		table.insert(keys, k)
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	local parts = {}
	for _, k in ipairs(keys) do
		table.insert(parts, tostring(k) .. "=" .. snapshot(value[k]))
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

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

-- Reads the tx state through a function so assert-refinement does not pin a literal type.
local function stateOf(run: any): string
	return run.tx.state
end

local function same(a: any, b: any, message: string)
	assert(snapshot(a) == snapshot(b), message .. "\n  got:  " .. snapshot(a) .. "\n  want: " .. snapshot(b))
end

local function expectFail(result: any, reason: string, label: string)
	assert(type(result) == "table", label .. ": no result")
	assert(result.ok == false, label .. ": expected failure " .. reason .. ", got ok")
	assert(
		result.reason == reason,
		label .. ": expected reason " .. reason .. ", got " .. tostring(result.reason)
	)
end

local function cfg(s: any, overrides: any?): any
	local made = s.core.makeConfig(overrides)
	assert(made.ok, "config refused: " .. tostring(made.reason) .. " " .. tostring(made.key))
	return made.config
end

local function txAt(s: any, now: number, rng: (number) -> number): string
	local made = s.core.generateTxId(now, rng)
	assert(made.ok, "txId generation failed: " .. tostring(made.reason))
	return made.txId
end

local function count(map: any): number
	local n = 0
	for _ in pairs(map) do
		n += 1
	end
	return n
end

local function mintTerms(now: number, pk: string, id: string, n: number): any
	return {
		SchemaVersion = 1,
		kind = "a",
		createdAt = now,
		participants = { [pk] = { role = "mint-target", deltas = { [id] = n } } },
		mint = { authority = "quest", amounts = { [id] = n } },
	}
end

local function sinkTerms(now: number, pk: string, id: string, n: number): any
	return {
		SchemaVersion = 1,
		kind = "a",
		createdAt = now,
		participants = { [pk] = { role = "debit", deltas = { [id] = -n } } },
		sink = { authority = "upgrade", amounts = { [id] = n } },
	}
end

local function transferTerms(
	now: number,
	deadline: number,
	from: string,
	to: string,
	id: string,
	n: number
): any
	return {
		SchemaVersion = 1,
		kind = "d",
		createdAt = now,
		deadline = deadline,
		participants = {
			[from] = { role = "debit", deltas = { [id] = -n } },
			[to] = { role = "credit", deltas = { [id] = n } },
		},
	}
end

local function atomic(
	s: any,
	section: any,
	value: any,
	txId: string,
	terms: any,
	now: number,
	config: any,
	pk: string?,
	epoch: number?
): any
	local participantKey = pk or "p1"
	return s.core.applyAtomic(section, value, {
		txId = txId,
		participantKey = participantKey,
		terms = terms,
		expectedRevision = value.revision,
		epoch = epoch or 1,
		heldEpoch = 1,
		now = now,
		config = config,
	})
end

local function reserveArgs(txId: string, pk: string, terms: any, now: number, config: any): any
	return {
		txId = txId,
		participantKey = pk,
		terms = terms,
		epoch = 1,
		heldEpoch = 1,
		now = now,
		config = config,
	}
end

local function resolveArgs(
	txId: string,
	pk: string,
	decision: string,
	terms: any,
	now: number,
	config: any
): any
	return {
		txId = txId,
		participantKey = pk,
		decision = decision,
		terms = terms,
		epoch = 1,
		heldEpoch = 1,
		now = now,
		config = config,
	}
end

-- Spec 4.2 transcribed independently of the module. Probe fields: k = kinds ("a","b","c","d"),
-- f = facts, t = (c) terminal already accepted on the tx, n = expected next state, r = expected
-- reject reason (state unchanged), a = expected replay answer, term = (c) terminal set by the step,
-- cleared = terminal removed, after = state after a following E4 (terminal-write path, spec 4.2
-- preamble: a (c) "-> ABORTED" cell goes through COMMITTING).
local ALL = "abcd"
local INVALID = "invalid-transition"
local function stayAll(state: string): any
	return { { k = ALL, n = state } }
end
local C_ABORT_PATHS = {
	{ k = "c", n = "ABORTED" },
	{ k = "c", f = { deployMayExist = true }, n = "COMMITTING", term = "cancel", after = "ABORTED" },
	{ k = "d", f = { reservationMayExist = true }, n = "COMPENSATING" },
	{ k = "d", n = "ABORTED" },
}
local function withAb(first: any, rest: { any }): { any }
	local list = { first }
	for _, probe in ipairs(rest) do
		table.insert(list, probe)
	end
	return list
end

local CELLS: { [string]: { [string]: { any } } } = {
	PROPOSED = {
		E1 = {
			{ k = "ab", n = "PROPOSED" },
			{ k = "c", n = "PREPARED" },
			{ k = "d", f = { lastReservation = true }, n = "PREPARED" },
			{ k = "d", n = "PROPOSED" },
		},
		E2 = withAb({ k = "ab", n = "ABORTED" }, C_ABORT_PATHS),
		E3 = { { k = "ab", n = "COMMITTING", after = "COMMITTED" }, { k = "cd", r = "not-prepared" } },
		E4 = { { k = ALL, r = INVALID } },
		E5 = stayAll("PROPOSED"),
		E6 = { { k = "cd", f = { lastReservation = true }, n = "PREPARED" }, { k = ALL, n = "PROPOSED" } },
		E7 = { { k = ALL, n = "PROPOSED" }, { k = ALL, f = { abandon = true }, n = "ABORTED" } },
		E8 = withAb({ k = "ab", n = "PROPOSED" }, C_ABORT_PATHS),
		E9 = withAb({ k = "ab", n = "ABORTED" }, C_ABORT_PATHS),
		E10 = { { k = ALL, r = INVALID } },
		E11 = { { k = ALL, a = "pending" } },
		E12 = stayAll("PROPOSED"),
		E13 = { { k = ALL, n = "PROPOSED" }, { k = "c", f = { afterIssue3 = true }, n = "PROPOSED" } },
	},
	PREPARED = {
		E1 = { { k = "cd", n = "PREPARED" } },
		E2 = { { k = "c", n = "PREPARED" }, { k = "d", n = "COMPENSATING" } },
		E3 = {
			{ k = "c", n = "COMMITTING", term = "payout", after = "COMMITTED" },
			{ k = "d", n = "COMMITTING", after = "COMMITTED" },
		},
		E4 = { { k = "cd", n = "COMMITTED" } },
		E5 = { { k = "cd", r = "no-decision-issued" } },
		E6 = { { k = "cd", n = "COMMITTED" } },
		E7 = { { k = "cd", n = "PREPARED" } },
		E8 = {
			{ k = "c", n = "COMMITTING", term = "timeout", after = "ABORTED" },
			{ k = "c", f = { runTerminal = true }, n = "PREPARED" },
			{ k = "d", n = "COMPENSATING" },
		},
		E9 = {
			{ k = "c", n = "COMMITTING", term = "cancel", after = "ABORTED" },
			{ k = "c", f = { runStarted = true }, r = "cancel-after-start-open" },
			{ k = "d", n = "COMPENSATING" },
		},
		E10 = { { k = "cd", r = INVALID } },
		E11 = { { k = "cd", a = "pending" } },
		E12 = { { k = "cd", n = "PREPARED" } },
		E13 = {
			{ k = "c", n = "PREPARED" },
			{ k = "c", f = { afterIssue3 = true }, n = "COMMITTING", term = "death", after = "ABORTED" },
			{ k = "c", f = { afterIssue3 = true, runTerminal = true }, n = "PREPARED" },
			{ k = "d", f = { afterIssue3 = true }, n = "PREPARED" },
		},
	},
	COMMITTING = {
		E1 = stayAll("COMMITTING"),
		E2 = stayAll("COMMITTING"),
		E3 = stayAll("COMMITTING"),
		E4 = {
			{ k = ALL, n = "COMMITTED" },
			{ k = "c", t = "payout", n = "COMMITTED" },
			{ k = "c", t = "death", n = "ABORTED" },
		},
		E5 = stayAll("IN_DOUBT"),
		E6 = { { k = ALL, n = "COMMITTED" }, { k = "c", t = "timeout", n = "ABORTED" } },
		E7 = { { k = ALL, r = "write-in-flight" } },
		E8 = stayAll("COMMITTING"),
		E9 = { { k = ALL, r = "too-late" } },
		E10 = { { k = ALL, r = INVALID } },
		E11 = { { k = ALL, a = "pending" } },
		E12 = stayAll("IN_DOUBT"),
		E13 = {
			{ k = ALL, n = "COMMITTING" },
			{ k = "c", t = "payout", f = { afterIssue3 = true }, n = "COMMITTING" },
		},
	},
	IN_DOUBT = {
		E1 = stayAll("IN_DOUBT"),
		E2 = stayAll("IN_DOUBT"),
		E3 = { { k = ALL, r = "no-new-decision" } },
		E4 = { { k = ALL, n = "COMMITTED" }, { k = "c", t = "cancel", n = "ABORTED" } },
		E5 = stayAll("IN_DOUBT"),
		E6 = { { k = ALL, n = "COMMITTED" }, { k = "c", t = "death", n = "ABORTED" } },
		E7 = {
			{ k = "ab", f = { sessionHeld = true }, n = "IN_DOUBT" },
			{ k = "ab", n = "ABORTED" },
			{ k = "c", t = "payout", f = { sessionHeld = true }, n = "IN_DOUBT" },
			{ k = "c", t = "death", n = "PREPARED", cleared = true },
			{ k = "d", n = "PREPARED" },
		},
		E8 = {
			{ k = "abc", n = "IN_DOUBT" },
			{ k = "d", f = { abortTransformResult = "ABORTED" }, n = "COMPENSATING" },
			{ k = "d", f = { abortTransformResult = "COMMITTED" }, n = "COMMITTED" },
			{ k = "d", r = "needs-read-result" },
		},
		E9 = { { k = ALL, r = "too-late" } },
		E10 = { { k = ALL, r = INVALID } },
		E11 = { { k = ALL, a = "in-doubt" } },
		E12 = stayAll("IN_DOUBT"),
		E13 = {
			{ k = ALL, n = "IN_DOUBT" },
			{ k = "c", t = "payout", f = { afterIssue3 = true }, n = "IN_DOUBT" },
		},
	},
	COMMITTED = {
		E1 = stayAll("COMMITTED"),
		E2 = stayAll("COMMITTED"),
		E3 = stayAll("COMMITTED"),
		E4 = stayAll("COMMITTED"),
		E5 = stayAll("COMMITTED"),
		E6 = stayAll("COMMITTED"),
		E7 = stayAll("COMMITTED"),
		E8 = stayAll("COMMITTED"),
		E9 = { { k = ALL, r = "committed" } },
		E10 = { { k = ALL, r = INVALID } },
		E11 = { { k = ALL, a = "committed" } },
		E12 = stayAll("COMMITTED"),
		E13 = { { k = ALL, n = "COMMITTED" }, { k = "c", f = { afterIssue3 = true }, n = "COMMITTED" } },
	},
	COMPENSATING = {
		E1 = { { k = "d", n = "COMPENSATING" } },
		E2 = { { k = "d", n = "COMPENSATING" } },
		E3 = { { k = "d", r = "aborted" } },
		E4 = { { k = "d", r = INVALID } },
		E5 = { { k = "d", n = "COMPENSATING" } },
		E6 = { { k = "d", r = "invariant-breach" } },
		E7 = { { k = "d", n = "COMPENSATING" } },
		E8 = { { k = "d", n = "COMPENSATING" } },
		E9 = { { k = "d", n = "COMPENSATING" } },
		E10 = { { k = "d", n = "ABORTED" } },
		E11 = { { k = "d", a = "aborted" } },
		E12 = { { k = "d", n = "COMPENSATING" } },
		E13 = { { k = "d", n = "COMPENSATING" } },
	},
	ABORTED = {
		E1 = stayAll("ABORTED"),
		E2 = stayAll("ABORTED"),
		E3 = { { k = ALL, r = "aborted" } },
		E4 = { { k = ALL, r = INVALID } },
		E5 = stayAll("ABORTED"),
		E6 = { { k = ALL, r = "invariant-breach" } },
		E7 = stayAll("ABORTED"),
		E8 = stayAll("ABORTED"),
		E9 = stayAll("ABORTED"),
		E10 = stayAll("ABORTED"),
		E11 = { { k = ALL, a = "aborted" } },
		E12 = stayAll("ABORTED"),
		E13 = { { k = ALL, n = "ABORTED" }, { k = "c", f = { afterIssue3 = true }, n = "ABORTED" } },
	},
}

-- Kinds that use each state (spec 4.1 reachability).
local USED: { [string]: string } = {
	PROPOSED = "abcd",
	PREPARED = "cd",
	COMMITTING = "abcd",
	IN_DOUBT = "abcd",
	COMMITTED = "abcd",
	COMPENSATING = "d",
	ABORTED = "abcd",
}

local FACT_SETS = {
	{},
	{ sessionHeld = true },
	{ afterIssue3 = true },
	{ abortTransformResult = "ABORTED" },
	{ abortTransformResult = "COMMITTED" },
	{
		lastReservation = true,
		deployMayExist = true,
		reservationMayExist = true,
		abandon = true,
		runStarted = true,
		runTerminal = true,
		afterIssue3 = true,
	},
}

local function kindsOf(spec: string): { string }
	local list = {}
	for kind in string.gmatch(spec, "[abcd]") do
		table.insert(list, kind)
	end
	return list
end

-- Two-profile random world over the pure core (TX-01 and the property loops). Transfers use the
-- prepare/decide/apply shape of spec 5.3 with an in-test coordinator; the decision record itself
-- is not modelled here (that is the fixture's job, TX-10).
local NON_READ_EVENTS = { "E1", "E2", "E3", "E5", "E8", "E9", "E10", "E11", "E12", "E13" }
local ITEMS = { "Wood", "Stone" }

local function runWorld(s: any, seed: number, steps: number): any
	local core = s.core
	local config = cfg(s, {
		pendingLimit = 3,
		appliedLimit = 10,
		horizonSeconds = 7200,
		skewSeconds = 60,
		marginSeconds = 600,
	})
	local rng = newRng(seed)
	local now = T0
	local profiles: { [string]: any } = {
		p1 = { section = core.newSection(), value = core.newValue({ Wood = 40, Stone = 40 }, 0) },
		p2 = { section = core.newSection(), value = core.newValue({ Wood = 40, Stone = 40 }, 0) },
	}
	local expected: { [string]: number } = { Wood = 80, Stone = 80 }
	local transfers: { any } = {}
	local atomics: { any } = {}
	local stats =
		{ applied = 0, minted = 0, sunk = 0, transfers = 0, staleRejected = 0, replays = 0, settles = 0 }
	local function other(pk: string): string
		return if pk == "p1" then "p2" else "p1"
	end
	local function pick(list: { any }): any
		if #list == 0 then
			return nil
		end
		return list[rng(#list)]
	end
	local function worldSnapshot(): string
		return snapshot(profiles)
	end
	local function hasPending(pk: string, txId: string): boolean
		return core.findPending(profiles[pk].section, txId) ~= nil
	end
	local function check(label: string, settledThisStep: { [string]: boolean })
		-- Conservation (spec 4.4): counts + reserved + pending credit of committed transfers.
		for _, id in ipairs(ITEMS) do
			local actual = 0
			for _, pk in ipairs({ "p1", "p2" }) do
				local prof = profiles[pk]
				local n = prof.value.counts[id] or 0
				assert(n >= 0, label .. ": negative count")
				actual += n
				for _, entry in ipairs(prof.section.pending) do
					actual += entry.reserved[id] or 0
				end
			end
			for _, t in ipairs(transfers) do
				if t.tx.state == "COMMITTED" and t.id == id then
					if hasPending(t.to, t.txId) then
						actual += t.n
					end
					if hasPending(t.from, t.txId) then
						actual -= t.n
					end
				end
			end
			assert(
				actual == expected[id],
				label .. ": conservation broken for " .. id .. " (" .. actual .. " vs " .. expected[id] .. ")"
			)
		end
		for _, pk in ipairs({ "p1", "p2" }) do
			local section = profiles[pk].section
			assert(#section.pending <= config.pendingLimit, label .. ": pending over limit")
			assert(
				core.youngAppliedCount(section, now, config) + #section.pending <= config.appliedLimit,
				label .. ": applied + pending over limit"
			)
			local keys = {}
			for _, op in ipairs(section.applied) do
				assert(not keys[op.opKey], label .. ": op key applied twice " .. op.opKey)
				keys[op.opKey] = true
			end
			local txIds = {}
			for _, entry in ipairs(section.pending) do
				assert(not txIds[entry.txId], label .. ": duplicate pending entry")
				txIds[entry.txId] = true
			end
		end
		for _, t in ipairs(transfers) do
			-- Never-evict: a pending entry disappears only by its own settle step.
			for _, pk in ipairs({ t.from, t.to }) do
				if t.hadPending[pk] and not hasPending(pk, t.txId) then
					assert(
						settledThisStep[t.txId .. pk] or t.settled[pk],
						label .. ": pending entry vanished without settle"
					)
					t.settled[pk] = true
					t.hadPending[pk] = false
				end
			end
			if t.tx.state == "ABORTED" then
				for _, pk in ipairs({ t.from, t.to }) do
					assert(
						not core.isRecorded(profiles[pk].section, t.txId .. ":" .. pk .. ":apply"),
						label .. ": aborted tx was applied"
					)
				end
			end
		end
	end

	for stepIndex = 1, steps do
		local label = "seed " .. seed .. " step " .. stepIndex
		local settledThisStep: { [string]: boolean } = {}
		local op = rng(14)
		if op == 1 or op == 2 then
			-- kind (a) mint or sink
			local pk = if rng(2) == 1 then "p1" else "p2"
			local id = ITEMS[rng(2)]
			local n = rng(6)
			local txId = txAt(s, now, rng)
			local terms = if op == 1 then mintTerms(now, pk, id, n) else sinkTerms(now, pk, id, n)
			local before = worldSnapshot()
			local res = atomic(s, profiles[pk].section, profiles[pk].value, txId, terms, now, config, pk)
			if res.ok then
				profiles[pk].section = res.section
				profiles[pk].value = res.value
				expected[id] += if op == 1 then n else -n
				stats.applied += 1
				if op == 1 then
					stats.minted += n
				else
					stats.sunk += n
				end
				table.insert(
					atomics,
					{ pk = pk, txId = txId, terms = terms, revision = res.value.revision - 1 }
				)
			else
				assert(
					res.reason == "insufficient" or res.reason == "applied-full",
					label .. ": unexpected refusal " .. tostring(res.reason)
				)
				assert(worldSnapshot() == before, label .. ": refusal changed state")
			end
		elseif op == 3 then
			-- transfer: prepare both participants
			local from = if rng(2) == 1 then "p1" else "p2"
			local to = other(from)
			local id = ITEMS[rng(2)]
			local n = rng(8)
			local txId = txAt(s, now, rng)
			local terms = transferTerms(now, now + 600, from, to, id, n)
			local t = {
				txId = txId,
				terms = terms,
				from = from,
				to = to,
				id = id,
				n = n,
				tx = { kind = "d", state = "PROPOSED" },
				hadPending = {},
				settled = {},
				landed = false,
			}
			local r1 = core.reserve(
				profiles[from].section,
				profiles[from].value,
				reserveArgs(txId, from, terms, now, config)
			)
			if r1.ok then
				profiles[from].section = r1.section
				profiles[from].value = r1.value
				t.hadPending[from] = true
				local r2 = core.reserve(
					profiles[to].section,
					profiles[to].value,
					reserveArgs(txId, to, terms, now, config)
				)
				if r2.ok then
					profiles[to].section = r2.section
					profiles[to].value = r2.value
					t.hadPending[to] = true
					t.tx = core.step(t.tx, "E1", { lastReservation = true }).tx
				else
					t.tx = core.step(t.tx, "E2", { reservationMayExist = true }).tx
				end
				table.insert(transfers, t)
				stats.transfers += 1
			else
				assert(r1.reason ~= "stale-tx", label .. ": fresh id refused")
			end
		elseif op == 4 then
			-- decide commit
			local t = pick(transfers)
			if t and t.tx.state == "PREPARED" then
				t.tx = core.step(t.tx, "E3", {}).tx
				if rng(2) == 1 then
					t.tx = core.step(t.tx, "E4", {}).tx
				else
					t.tx = core.step(t.tx, "E5", {}).tx
					t.landed = rng(2) == 1
				end
			end
		elseif op == 5 then
			-- resolve IN_DOUBT by a read (E6 / E7), the only way out
			local t = pick(transfers)
			if t and t.tx.state == "IN_DOUBT" then
				t.tx = core.step(t.tx, if t.landed then "E6" else "E7", {}).tx
			end
		elseif op == 6 then
			-- abort decision (deadline / cancel)
			local t = pick(transfers)
			if t and t.tx.state == "PREPARED" then
				t.tx = core.step(t.tx, "E9", {}).tx
			end
		elseif op == 7 or op == 8 then
			-- participant apply (COMMITTED) or release (COMPENSATING) at its own profile
			local t = pick(transfers)
			if t and (t.tx.state == "COMMITTED" or t.tx.state == "COMPENSATING") then
				local pk = if rng(2) == 1 then t.from else t.to
				local decision = if t.tx.state == "COMMITTED" then "apply" else "release"
				local before = profiles[pk]
				local res = core.resolvePending(
					before.section,
					before.value,
					resolveArgs(t.txId, pk, decision, t.terms, now, config)
				)
				if res.ok and not res.replayed then
					profiles[pk] = { section = res.section, value = res.value }
					settledThisStep[t.txId .. pk] = true
					stats.settles += 1
				else
					assert(
						res.replayed or res.reason == "no-pending-entry",
						label .. ": settle refused " .. tostring(res.reason)
					)
				end
				if
					t.tx.state == "COMPENSATING"
					and not hasPending(t.from, t.txId)
					and not hasPending(t.to, t.txId)
				then
					t.tx = core.step(t.tx, "E10", {}).tx
				end
			end
		elseif op == 9 then
			-- replay of an accepted kind (a) request: same op key, identical result twice, no effect
			local prior = pick(atomics)
			if prior then
				local prof = profiles[prior.pk]
				local before = worldSnapshot()
				local args = {
					txId = prior.txId,
					participantKey = prior.pk,
					terms = prior.terms,
					expectedRevision = prior.revision,
					epoch = 1,
					heldEpoch = 1,
					now = now,
					config = config,
				}
				local first = core.applyAtomic(prof.section, prof.value, args)
				local second = core.applyAtomic(prof.section, prof.value, args)
				assert(snapshot(first) == snapshot(second), label .. ": replay results differ")
				assert(
					(first.ok and first.replayed and first.answer == "committed")
						or first.reason == "stale-tx",
					label .. ": replay not answered: " .. tostring(first.reason)
				)
				assert(worldSnapshot() == before, label .. ": replay changed state")
				stats.replays += 1
			end
		elseif op == 10 then
			-- replay of a settle that already happened: no effect
			local t = pick(transfers)
			if t then
				for _, pk in ipairs({ t.from, t.to }) do
					if t.settled[pk] then
						local prof = profiles[pk]
						local before = worldSnapshot()
						for _, decision in ipairs({ "apply", "release" }) do
							local res = core.resolvePending(
								prof.section,
								prof.value,
								resolveArgs(t.txId, pk, decision, t.terms, now, config)
							)
							assert(
								res.replayed or res.reason == "no-pending-entry",
								label .. ": settled twice"
							)
						end
						assert(worldSnapshot() == before, label .. ": settle replay changed state")
					end
				end
			end
		elseif op == 11 then
			-- stale NEW txId (older than H or newer than now + S) is rejected before any lookup
			local pk = if rng(2) == 1 then "p1" else "p2"
			local created = if rng(2) == 1
				then now - config.horizonSeconds - rng(5000)
				else now + config.skewSeconds + rng(500)
			local txId = txAt(s, created, rng)
			local before = worldSnapshot()
			local res = atomic(
				s,
				profiles[pk].section,
				profiles[pk].value,
				txId,
				mintTerms(created, pk, "Wood", 1),
				now,
				config,
				pk
			)
			expectFail(res, "stale-tx", label)
			local res2 = core.reserve(
				profiles[pk].section,
				profiles[pk].value,
				reserveArgs(
					txId,
					pk,
					transferTerms(created, created + 600, pk, other(pk), "Wood", 1),
					now,
					config
				)
			)
			expectFail(res2, "stale-tx", label)
			assert(worldSnapshot() == before, label .. ": stale request changed state")
			stats.staleRejected += 1
		elseif op == 12 then
			now += rng(1500)
			local pk = if rng(2) == 1 then "p1" else "p2"
			local beforePending = snapshot(profiles[pk].section.pending)
			local compacted = core.compact(profiles[pk].section, now, config)
			assert(compacted.ok, label .. ": compact")
			assert(
				snapshot(compacted.section.pending) == beforePending,
				label .. ": compaction touched pending"
			)
			profiles[pk].section = compacted.section
		elseif op == 13 then
			-- IN_DOUBT only leaves through a read result; terminal states absorb every event
			local t = pick(transfers)
			if t and t.tx.state == "IN_DOUBT" then
				local event = NON_READ_EVENTS[rng(#NON_READ_EVENTS)]
				local res = core.step(t.tx, event, {})
				assert(res.tx.state == "IN_DOUBT", label .. ": IN_DOUBT left without read via " .. event)
			elseif t and core.TERMINAL[t.tx.state] then
				local event = core.EVENTS[rng(13)]
				local res = core.step(t.tx, event, FACT_SETS[rng(#FACT_SETS)])
				assert(res.tx.state == t.tx.state, label .. ": terminal state left via " .. event)
			end
		else
			-- aborted tx: a late commit or apply has no effect
			local t = pick(transfers)
			if t and t.tx.state == "ABORTED" then
				assert(core.step(t.tx, "E3", {}).tx.state == "ABORTED", label .. ": aborted tx committed")
				local before = worldSnapshot()
				for _, pk in ipairs({ t.from, t.to }) do
					local prof = profiles[pk]
					local res = core.resolvePending(
						prof.section,
						prof.value,
						resolveArgs(t.txId, pk, "apply", t.terms, now, config)
					)
					assert(not res.ok or res.replayed, label .. ": aborted tx applied")
				end
				assert(worldSnapshot() == before, label .. ": aborted tx changed state")
			end
		end
		check(label, settledThisStep)
	end
	return stats
end

-- Thin ReceiptLedger store over TransactionCore's receipt flow (kind (b)): apply in memory, save,
-- uncached read; "committed"/"duplicate" only when the read shows the receipt record, otherwise
-- "unknown" (which ReceiptLedger maps to NotProcessedYet). Test helper, not production code.
local function receiptStore(s: any, F: any, p: any, clock: () -> number): (any, any)
	local core = s.core
	local log = { refused = {} }
	return {
		commit = function(receipt: any, grant: any): string
			local res = core.applyReceipt(p.held.section, p.held.value, {
				purchaseKey = receipt.PurchaseId,
				grant = grant,
				epoch = p.epoch,
				heldEpoch = p.epoch,
				now = clock(),
				config = p.config,
			})
			if not res.ok then
				table.insert(log.refused, res)
				return "unknown"
			end
			if not res.replayed then
				p.held.section = res.section
				p.held.value = res.value
			end
			F.save(p)
			if not core.hasReceipt(F.read(p).section, receipt.PurchaseId) then
				return "unknown"
			end
			return if res.replayed then "duplicate" else "committed"
		end,
	},
		log
end

local function newLedger(s: any, store: any): any
	return s.ledger.new({
		products = { [1001] = { potion = 1 } },
		store = store,
		isPlayerAvailable = function(_id: number): boolean
			return true
		end,
	})
end

local function receipt(id: string): any
	return { PurchaseId = id, PlayerId = 7, ProductId = 1001 }
end

local function runSetup(s: any, F: any, opts: any?): (any, any)
	local o = opts or {}
	local config = cfg(s, o.config)
	local p = F.newProfile(o.counts or { sword = 1, potion = 2, Wood = 5 }, config)
	local deployed = F.deploy(p, {
		now = o.now or T0,
		rng = newRng(o.seed or 11),
		escrow = o.escrow or { sword = 1, potion = 2 },
		lifetimeSeconds = o.lifetime or 1800,
		mode = o.mode,
		carried = o.carried or { potion = true },
		afterIssue3 = if o.afterIssue3 == nil then true else o.afterIssue3,
		runId = RUN_ID,
	})
	assert(deployed.ok, "deploy failed: " .. tostring(deployed.reason))
	return p, deployed.run
end

local cases: { Case } = {
	{
		name = "TX-guard [spec 3.4] txId is 31 chars v1.<7 base-36>.<20 base-32>; generate/parse/validate",
		run = function(s)
			local core = s.core
			local made = core.generateTxId(T0, newRng(7))
			assert(made.ok and #made.txId == 31 and core.TX_ID_LENGTH == 31, "31 characters")
			assert(string.match(made.txId, "^v1%.[0-9a-z]+%.[0-9a-v]+$"), "shape " .. made.txId)
			local parsed = core.parseTxId(made.txId)
			assert(parsed.ok and parsed.createdAt == T0 and #parsed.random == 20, "parse round trip")
			assert(core.generateTxId(T0, newRng(7)).txId == made.txId, "deterministic for the same seed")
			assert(core.generateTxId(T0, newRng(8)).txId ~= made.txId, "different random part")
			assert(core.generateTxId(36 ^ 7 - 1, newRng(1)).ok, "max time fits 7 chars")
			assert(core.parseTxId(core.generateTxId(0, newRng(1)).txId).createdAt == 0, "time 0")
			local badClocks: { any } = { -1, 1.5, 0 / 0, math.huge, 36 ^ 7, "1" }
			for _, bad in ipairs(badClocks) do
				expectFail(core.generateTxId(bad, newRng(1)), "invalid-clock", "clock " .. tostring(bad))
			end
			for _, bad in ipairs({
				function(_n: number): number
					return 0
				end,
				function(_n: number): number
					return 33
				end,
				function(_n: number): number
					return 1.5
				end,
			}) do
				expectFail(core.generateTxId(T0, bad), "invalid-rng", "rng")
			end
			expectFail(core.generateTxId(T0, nil), "invalid-rng", "nil rng")
			local id = made.txId
			for _, bad in
				ipairs({
					string.upper(id),
					id .. "0",
					string.sub(id, 1, 30),
					"v2" .. string.sub(id, 3),
					string.sub(id, 1, 30) .. "w",
					string.sub(id, 1, 3) .. "!" .. string.sub(id, 5),
					string.sub(id, 1, 10) .. "-" .. string.sub(id, 12),
					"v1." .. string.rep("0", 6) .. "." .. string.rep("a", 21),
					"",
					42,
				} :: { any })
			do
				assert(not core.isValidTxId(bad), "malformed accepted: " .. tostring(bad))
				expectFail(core.parseTxId(bad), "malformed-tx-id", "parse " .. tostring(bad))
			end
		end,
	},
	{
		name = "TX-guard [spec 3.4] op key <txId>:<p>:<step> is at most 49 chars; parts 1..8 [a-z0-9], no numeric ids",
		run = function(s)
			local core = s.core
			local id = txAt(s, T0, newRng(3))
			local longest = core.opKey(id, "abcdefgh", "zzzzzzzz")
			assert(longest.ok and #longest.opKey == 49 and core.MAX_OP_KEY_LENGTH == 49, "49 characters max")
			local key = core.opKey(id, "p1", "apply")
			assert(key.ok and key.opKey == id .. ":p1:apply", "shape")
			assert(core.opKey(id, "p1", "apply").opKey == key.opKey, "deterministic for a retry")
			for _, bad in ipairs({ "abcdefghi", "", "123", "P1", "p-1", "p 1" }) do
				expectFail(core.opKey(id, bad, "apply"), "invalid-participant-key", "participant " .. bad)
				expectFail(core.opKey(id, "p1", bad), "invalid-step", "step " .. bad)
			end
			expectFail(core.opKey(id, nil, "apply"), "invalid-participant-key", "nil participant")
			expectFail(core.opKey("v1.x", "p1", "apply"), "malformed-tx-id", "bad txId")
		end,
	},
	{
		name = "TX-guard [spec 8.3] config DEFAULTS are the [open] recommendations; invalid relations refused",
		run = function(s)
			local core = s.core
			local d = core.DEFAULTS
			assert(d.horizonSeconds == 86400 and d.skewSeconds == 120 and d.marginSeconds == 3600, "H S M")
			assert(d.pendingLimit == 8 and d.appliedLimit == 512 and d.receiptLimit == 128, "limits")
			assert(
				d.receiptRetentionSeconds == 30 * 86400 and d.maxParticipants == 2,
				"retention, participants"
			)
			assert(d.maxDeltaLines == 16 and d.maxTermsChars == 2048 and d.maxDepth == 4, "terms bounds")
			assert(table.isfrozen(d), "DEFAULTS frozen")
			local c = cfg(s, nil)
			assert(core.retentionSeconds(c) == 86400 + 240, "retention H + 2S")
			assert(core.deadlineCap(T0, c) == T0 + 86400 - 3600, "deadline cap creation + H - M")
			for _, bad in
				ipairs({
					{ marginSeconds = 239 },
					{ horizonSeconds = 3600 },
					{ bogus = 1 },
					{ pendingLimit = 0 },
					{ appliedLimit = 1.5 },
					{ hash = "x" },
				} :: { any })
			do
				expectFail(core.makeConfig(bad), "invalid-config", snapshot(bad))
			end
			expectFail(core.makeConfig("x"), "invalid-config", "non-table")
			assert(core.makeConfig({ marginSeconds = 240 }).ok, "M = 2S accepted")
		end,
	},
	{
		name = "TX-guard [spec 3.5, 8.3] canonical encoding is order-insensitive; hash deterministic, swappable, no collisions on a sample",
		run = function(s)
			local core = s.core
			local a: { [any]: any } = {}
			a.z = 1
			a.b = { y = 2, x = "s" }
			a[1] = true
			local b: { [any]: any } = {}
			b[1] = true
			b.b = {}
			b.b.x = "s"
			b.b.y = 2
			b.z = 1
			local ca, cb = core.canonicalize(a), core.canonicalize(b)
			assert(ca.ok and cb.ok and ca.text == cb.text, "canonical text independent of insertion order")
			local h1 = core.termsHash(a)
			assert(h1.ok and h1.termsHash == core.termsHash(b).termsHash, "hash independent of order")
			assert(core.termsHash(a).termsHash == h1.termsHash, "hash deterministic")
			assert(#h1.termsHash <= 64, "fits AppliedOp.termsHash bound")
			assert(core.canonicalize({ z = 1 }).text ~= core.canonicalize({ z = "1" }).text, "types tagged")
			assert(
				core.canonicalize({ a = "bc" }).text ~= core.canonicalize({ ab = "c" }).text,
				"self-delimiting"
			)
			-- One swappable function: a custom hash replaces the default everywhere.
			local custom = cfg(s, {
				hash = function(text: string): string
					return "len" .. #text
				end,
			})
			local checked = core.validateTerms(mintTerms(T0, "p1", "Wood", 3), custom)
			assert(checked.ok and checked.termsHash == "len" .. #checked.canonical, "config.hash is used")
			-- Collision sanity on a sample (not a security claim).
			local seen: { [string]: number } = {}
			for i = 1, 3000 do
				local terms = mintTerms(T0 + (i % 5), "p1", "item" .. (i % 97), 1 + (i // 5))
				local res = core.validateTerms(terms, nil)
				assert(res.ok, "sample terms valid")
				local prior = seen[res.termsHash]
				assert(prior == nil, "hash collision between sample " .. tostring(prior) .. " and " .. i)
				seen[res.termsHash] = i
			end
			local texts: { [string]: boolean } = {}
			for i = 1, 5000 do
				local h = core.defaultHash("k" .. i)
				assert(string.match(h, "^[0-9a-f]+$") and #h == 16, "hex digest")
				assert(not texts[h], "collision on short strings at " .. i)
				texts[h] = true
			end
		end,
	},
	{
		name = "TX-guard source: TransactionCore has no engine globals, yields, clock or randomness",
		run = function(s)
			local text = s.read(CORE_PATH)
			for _, needle in ipairs({
				"game:",
				"game.",
				"workspace",
				"script.",
				"Instance.",
				"Enum.",
				"task.",
				"wait(",
				"delay(",
				"spawn(",
				"coroutine",
				"require(",
				"os.time",
				"os.clock",
				"os.date",
				"tick(",
				"math.random",
				"Random.",
				"DateTime",
				"GetService",
				"DataStore",
				"UpdateAsync",
				"SetAsync",
				"GetAsync",
				"MessagingService",
				"Profile" .. "Store",
			}) do
				assert(not string.find(text, needle, 1, true), "TransactionCore must not contain " .. needle)
			end
			for _, word in ipairs({
				"game",
				"workspace",
				"script",
				"Instance",
				"Enum",
				"wait",
				"tick",
				"plugin",
			}) do
				assert(
					not string.find(text, "%f[%w_]" .. word .. "%f[^%w_]"),
					"TransactionCore must not name the global " .. word
				)
			end
		end,
	},
	{
		name = "TX-guard source: nothing under src/ names the spec fixture or wires TransactionCore (unwired, T04 owns wiring)",
		run = function(s)
			local scanned = 0
			for _, path in ipairs(s.listAll("src")) do
				local text = s.read(path)
				scanned += 1
				assert(
					not string.find(text, "TransactionSpecFixtures", 1, true),
					path .. " names the spec fixture"
				)
				if path ~= CORE_PATH then
					assert(
						not string.find(text, "TransactionCore", 1, true),
						path .. " references TransactionCore"
					)
				end
			end
			assert(scanned > 50, "scan covered src")
			local fixture = s.read(FIXTURE_PATH)
			assert(
				string.find(
					fixture,
					"spec conformance fixture, NOT production code, never import from src/",
					1,
					true
				),
				"fixture header"
			)
			assert(not string.find(fixture, "require(", 1, true), "fixture requires nothing")
		end,
	},
	{
		name = "TX-01 [spec 4.4] INV-04 conservation: random transfers, mints and sinks over 2 participants hold after any interleaving",
		run = function(s)
			local totals = { applied = 0, transfers = 0, settles = 0 }
			for seed = 1, 25 do
				local stats = runWorld(s, seed, 160)
				totals.applied += stats.applied
				totals.transfers += stats.transfers
				totals.settles += stats.settles
			end
			assert(
				totals.applied > 100 and totals.transfers > 100 and totals.settles > 100,
				"sequences exercised"
			)
		end,
	},
	{
		name = "TX-property [spec 3.4, 4.2, 4.4, 5.2] seeded sequences: no double apply, never-evict, replay identical, stale new id, IN_DOUBT by read only, terminals absorb",
		run = function(s)
			local replays, stale = 0, 0
			for seed = 101, 140 do
				local stats = runWorld(s, seed, 220)
				replays += stats.replays
				stale += stats.staleRejected
			end
			assert(replays > 50 and stale > 50, "replay and stale branches exercised")
		end,
	},
	{
		name = "TX-02 [spec 4.3] INV-04 FM-08 replay at every state returns the documented answer with no effect",
		run = function(s)
			local core = s.core
			local expectedAnswer = {
				PROPOSED = "pending",
				PREPARED = "pending",
				COMMITTING = "pending",
				IN_DOUBT = "in-doubt",
				COMMITTED = "committed",
				COMPENSATING = "aborted",
				ABORTED = "aborted",
			}
			for state, kindsUsed in pairs(USED) do
				for _, kind in ipairs(kindsOf(kindsUsed)) do
					local tx =
						{ kind = kind, state = state, terminal = if kind == "c" then "payout" else nil }
					local res = core.step(tx, "E11", {})
					assert(
						res.ok and res.answer == expectedAnswer[state],
						state .. "/" .. kind .. " replay answer"
					)
					assert(res.changed == false, "replay changes nothing")
					same(res.tx, tx, "replay leaves the tx record unchanged " .. state .. "/" .. kind)
				end
			end
			-- Section level: kind (a) replay, reservation replay, settle replay.
			local config = cfg(s, nil)
			local section, value = core.newSection(), core.newValue({ Wood = 10 }, 0)
			local txId = txAt(s, T0, newRng(5))
			local terms = mintTerms(T0, "p1", "Wood", 2)
			local first = atomic(s, section, value, txId, terms, T0, config)
			assert(first.ok and not first.replayed and first.value.counts.Wood == 12, "first apply")
			local again = s.core.applyAtomic(first.section, first.value, {
				txId = txId,
				participantKey = "p1",
				terms = terms,
				expectedRevision = 0,
				epoch = 1,
				heldEpoch = 1,
				now = T0 + 5,
				config = config,
			})
			assert(again.ok and again.replayed and again.answer == "committed", "replay answered committed")
			same(again.value, first.value, "replay applies nothing")
			same(again.section, first.section, "replay records nothing")
			local tId = txAt(s, T0, newRng(6))
			local tTerms = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 3)
			local r1 = core.reserve(first.section, first.value, reserveArgs(tId, "p1", tTerms, T0, config))
			assert(r1.ok and r1.value.counts.Wood == 9, "reserved")
			local r2 = core.reserve(r1.section, r1.value, reserveArgs(tId, "p1", tTerms, T0 + 1, config))
			assert(r2.ok and r2.replayed and r2.answer == "pending", "reservation replay answers pending")
			same(r2.section, r1.section, "reservation replay records nothing")
			same(r2.value, r1.value, "reservation replay reserves nothing")
			local a1 = core.resolvePending(
				r1.section,
				r1.value,
				resolveArgs(tId, "p1", "apply", tTerms, T0 + 2, config)
			)
			assert(a1.ok and not a1.replayed, "applied")
			local a2 = core.resolvePending(
				a1.section,
				a1.value,
				resolveArgs(tId, "p1", "apply", tTerms, T0 + 3, config)
			)
			assert(a2.ok and a2.replayed, "apply replay")
			same(a2.value, a1.value, "apply replay changes nothing")
			same(a2.section, a1.section, "apply replay records nothing")
		end,
	},
	{
		name = "TX-03 [spec 3.5, 4.4] INV-04 double spend: a second tx reserving the same amount is refused at plan/reservation",
		run = function(s)
			local core = s.core
			local config = cfg(s, nil)
			local rng = newRng(9)
			local section, value = core.newSection(), core.newValue({ Wood = 10 }, 0)
			local t1, t2 = txAt(s, T0, rng), txAt(s, T0, rng)
			local r1 = core.reserve(
				section,
				value,
				reserveArgs(t1, "p1", transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 10), T0, config)
			)
			assert(r1.ok and r1.value.counts.Wood == nil, "all Wood reserved")
			local r2 = core.reserve(
				r1.section,
				r1.value,
				reserveArgs(t2, "p1", transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 10), T0, config)
			)
			expectFail(r2, "insufficient", "second reservation of the same amount")
			assert(#r1.section.pending == 1, "only one reservation")
			-- kind (a): two debits of the full amount; the second is refused by the plan.
			local s1 = atomic(s, section, value, t1, sinkTerms(T0, "p1", "Wood", 10), T0, config)
			assert(s1.ok and s1.value.counts.Wood == nil, "first debit")
			local s2 = atomic(s, s1.section, s1.value, t2, sinkTerms(T0, "p1", "Wood", 10), T0, config)
			expectFail(s2, "insufficient", "second debit")
		end,
	},
	{
		name = "TX-04 [spec 3.6 (c) step 2] INV-04 conflicting reservations on one escrowed item: only one PREPARED (fixture kind (c))",
		run = function(s)
			local F = s.makeFixtures(s.core)
			local config = cfg(s, nil)
			local p = F.newProfile({ ["sword#1"] = 1 }, config)
			local first = F.deploy(
				p,
				{ now = T0, rng = newRng(1), escrow = { ["sword#1"] = 1 }, lifetimeSeconds = 600 }
			)
			assert(first.ok and first.run.tx.state == "PREPARED", "first escrow PREPARED")
			local second = F.deploy(
				p,
				{ now = T0, rng = newRng(2), escrow = { ["sword#1"] = 1 }, lifetimeSeconds = 600 }
			)
			expectFail(second, "insufficient", "second escrow of the same item")
			assert(#F.read(p).section.pending == 1, "one pending entry")
		end,
	},
	{
		name = "TX-05 [spec 4.2] FM-17 every cell of the 7 x 13 table (91 cells), including every invalid-transition cell",
		run = function(s)
			local core = s.core
			assert(#core.STATES == 7 and #core.EVENTS == 13, "7 states x 13 events")
			local coreCells, specCells = 0, 0
			for _, state in ipairs(core.STATES) do
				for _, event in ipairs(core.EVENTS) do
					assert(core.TRANSITIONS[state][event] ~= nil, "core lacks cell " .. state .. "/" .. event)
					coreCells += 1
				end
				assert(count(core.TRANSITIONS[state]) == 13, "no extra events in " .. state)
			end
			assert(count(core.TRANSITIONS) == 7, "no extra states")
			local invalidCells = 0
			for _, state in ipairs(core.STATES) do
				for _, event in ipairs(core.EVENTS) do
					local probes = CELLS[state][event]
					assert(probes ~= nil and #probes > 0, "test lacks cell " .. state .. "/" .. event)
					specCells += 1
					for _, probe in ipairs(probes) do
						if probe.r == INVALID then
							invalidCells += 1
						end
						for _, kind in ipairs(kindsOf(probe.k)) do
							if string.find(USED[state], kind, 1, true) then
								local label = state .. "/" .. event .. "/" .. kind .. " " .. snapshot(probe.f)
								local tx = { kind = kind, state = state, terminal = probe.t }
								local res = core.step(tx, event, probe.f or {})
								if probe.r then
									expectFail(res, probe.r, label)
									assert(res.tx.state == state, label .. ": reject keeps the state")
								elseif probe.a then
									assert(
										res.ok and res.answer == probe.a,
										label .. ": answer " .. tostring(res.answer)
									)
									assert(res.tx.state == state, label .. ": replay keeps the state")
								else
									assert(res.ok, label .. ": refused " .. tostring(res.reason))
									assert(
										res.tx.state == probe.n,
										label .. ": next " .. tostring(res.tx.state) .. " want " .. probe.n
									)
									if probe.term then
										assert(
											res.tx.terminal == probe.term,
											label .. ": terminal " .. probe.term
										)
									end
									if probe.cleared then
										assert(
											res.tx.terminal == nil,
											label .. ": lost terminal is not replayed"
										)
									end
									if probe.after then
										local follow = core.step(res.tx, "E4", {})
										assert(
											follow.tx.state == probe.after,
											label .. ": after E4 " .. tostring(follow.tx.state)
										)
									end
								end
							end
						end
					end
				end
			end
			assert(coreCells == 91 and specCells == 91, "91 cells")
			-- Spec 4.2 has 8 invalid-transition cells: PROPOSED E4/E10, PREPARED E10, COMMITTING E10,
			-- IN_DOUBT E10, COMMITTED E10, COMPENSATING E4, ABORTED E4.
			assert(invalidCells == 8, "every invalid-transition cell probed (" .. invalidCells .. ")")
			-- Kinds never use some states (spec 4.1): refused, not guessed.
			for state, kindsUsed in pairs(USED) do
				for _, kind in ipairs({ "a", "b", "c", "d" }) do
					if not string.find(kindsUsed, kind, 1, true) then
						for _, event in ipairs(core.EVENTS) do
							expectFail(
								core.step({ kind = kind, state = state }, event, {}),
								"state-not-used-by-kind",
								state .. "/" .. kind
							)
						end
					end
				end
			end
			expectFail(core.step({ kind = "a", state = "PROPOSED" }, "E14", {}), "invalid-event", "E14")
			expectFail(core.step({ kind = "a", state = "DONE" }, "E1", {}), "invalid-state", "state")
			expectFail(core.step({ kind = "e", state = "PROPOSED" }, "E1", {}), "invalid-kind", "kind")
			-- Terminal states have no outgoing transition, whatever the facts.
			for _, state in ipairs({ "COMMITTED", "ABORTED" }) do
				for _, kind in ipairs({ "a", "b", "c", "d" }) do
					for _, event in ipairs(core.EVENTS) do
						for _, facts in ipairs(FACT_SETS) do
							local res =
								core.step({ kind = kind, state = state, terminal = "payout" }, event, facts)
							assert(res.tx.state == state, state .. " absorbs " .. event)
						end
					end
				end
			end
		end,
	},
	{
		name = "TX-06 [spec 3.4] INV-04 stale/skew bounds for NEW ids, resolution exempt, deadline cap, (d) late commit, (c) payout vs deadline race",
		run = function(s)
			local core = s.core
			local config = cfg(s, nil)
			local H, S = config.horizonSeconds, config.skewSeconds
			local now = T0 + 100000
			local rng = newRng(13)
			for _, created in ipairs({ now - H, now + S, now }) do
				local id = txAt(s, created, rng)
				assert(core.checkFresh(id, now, config).ok, "boundary accepted " .. (created - now))
				local res = atomic(
					s,
					core.newSection(),
					core.newValue({}, 0),
					id,
					mintTerms(created, "p1", "Wood", 1),
					now,
					config
				)
				assert(res.ok, "kind (a) accepted at " .. (created - now))
			end
			for _, created in ipairs({ now - H - 1, now + S + 1 }) do
				local id = txAt(s, created, rng)
				expectFail(core.checkFresh(id, now, config), "stale-tx", "boundary " .. (created - now))
				expectFail(
					atomic(
						s,
						core.newSection(),
						core.newValue({}, 0),
						id,
						mintTerms(created, "p1", "Wood", 1),
						now,
						config
					),
					"stale-tx",
					"kind (a) " .. (created - now)
				)
				expectFail(
					core.reserve(
						core.newSection(),
						core.newValue({ Wood = 5 }, 0),
						reserveArgs(
							id,
							"p1",
							transferTerms(created, created + 60, "p1", "p2", "Wood", 1),
							now,
							config
						)
					),
					"stale-tx",
					"reserve " .. (created - now)
				)
			end
			-- Stale is decided before the replay lookup.
			local old = txAt(s, T0, rng)
			local applied = atomic(
				s,
				core.newSection(),
				core.newValue({}, 0),
				old,
				mintTerms(T0, "p1", "Wood", 1),
				T0,
				config
			)
			assert(applied.ok, "applied at T0")
			expectFail(
				atomic(
					s,
					applied.section,
					applied.value,
					old,
					mintTerms(T0, "p1", "Wood", 1),
					T0 + H + 1,
					config
				),
				"stale-tx",
				"old id re-sent after H"
			)
			-- Resolution of a recorded pending entry older than H is exempt and removes the entry.
			local pid = txAt(s, T0, rng)
			local pterms = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 2)
			local reserved = core.reserve(
				core.newSection(),
				core.newValue({ Wood = 5 }, 0),
				reserveArgs(pid, "p1", pterms, T0, config)
			)
			assert(reserved.ok, "reserved")
			local late = core.resolvePending(
				reserved.section,
				reserved.value,
				resolveArgs(pid, "p1", "release", pterms, T0 + H + 5000, config)
			)
			assert(late.ok and #late.section.pending == 0, "late resolution accepted, entry removed")
			assert(core.isRecorded(late.section, pid .. ":p1:release"), "op record added in the same step")
			assert(late.value.counts.Wood == 5, "released")
			-- Deadline cap: creation + H - M.
			local cid = txAt(s, T0, rng)
			local cap = core.deadlineCap(T0, config)
			assert(
				core.reserve(
					core.newSection(),
					core.newValue({ Wood = 5 }, 0),
					reserveArgs(cid, "p1", transferTerms(T0, cap, "p1", "p2", "Wood", 1), T0, config)
				).ok,
				"deadline at the cap accepted"
			)
			expectFail(
				core.reserve(
					core.newSection(),
					core.newValue({ Wood = 5 }, 0),
					reserveArgs(cid, "p1", transferTerms(T0, cap + 1, "p1", "p2", "Wood", 1), T0, config)
				),
				"deadline-beyond-cap",
				"deadline past the cap"
			)
			-- (d) commit after the deadline is refused by the commit-point transform (fixture).
			local F = s.makeFixtures(core)
			local store = F.newCommitPointStore()
			F.updateRecord(
				store,
				cid,
				{ op = "create", txId = cid, termsHash = "h", now = T0, deadline = T0 + 120 }
			)
			local _, wrote = F.updateRecord(
				store,
				cid,
				{ op = "commit", termsHash = "h", preparedAll = true, now = T0 + 121 }
			)
			assert(not wrote and F.readRecord(store, cid).state == "PREPARED", "late commit refused")
			local _, onTime = F.updateRecord(
				store,
				cid,
				{ op = "commit", termsHash = "h", preparedAll = true, now = T0 + 120 }
			)
			assert(
				onTime and F.readRecord(store, cid).state == "COMMITTED",
				"commit at the deadline accepted"
			)
			-- (c) payout and deadline abort race on the session owner: the first wins.
			for _, order in ipairs({ "timeout-first", "payout-first" }) do
				local p, run = runSetup(s, F, { lifetime = 600 })
				local after = T0 + 601
				local a, b
				if order == "timeout-first" then
					a = F.timeout(p, run, after)
					b = F.payout(p, run, { gem = 1 }, after)
				else
					a = F.payout(p, run, { gem = 1 }, after)
					b = F.timeout(p, run, after)
				end
				assert(a.accepted and b.ignored, order .. ": first accepted, second ignored")
				F.confirm(p, run)
				local stored = F.read(p)
				assert(
					#stored.section.applied == 1 and #stored.section.pending == 0,
					order .. ": one op record"
				)
				assert(
					stored.runs[run.txId] == (if order == "timeout-first" then "TimedOut" else "Extracted"),
					order
				)
			end
		end,
	},
	{
		name = "TX-07 [spec 3.4, 5.5, 6.3] INV-04 eviction replay: resolve, compact after H + 2S, old id stale, re-resolution applies nothing",
		run = function(s)
			local core = s.core
			local config = cfg(s, nil)
			local rng = newRng(17)
			local txId = txAt(s, T0, rng)
			local terms = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 3)
			local r = core.reserve(
				core.newSection(),
				core.newValue({ Wood = 10 }, 0),
				reserveArgs(txId, "p1", terms, T0, config)
			)
			assert(r.ok, "reserved")
			local applied = core.resolvePending(
				r.section,
				r.value,
				resolveArgs(txId, "p1", "apply", terms, T0 + 10, config)
			)
			assert(applied.ok and #applied.section.pending == 0, "pending removed")
			assert(core.isRecorded(applied.section, txId .. ":p1:apply"), "op record added in the same write")
			local later = T0 + 10 + core.retentionSeconds(config) + 1
			local compacted = core.compact(applied.section, later, config)
			assert(compacted.ok and #compacted.section.applied == 0, "op record compacted after H + 2S")
			expectFail(
				core.reserve(compacted.section, applied.value, reserveArgs(txId, "p1", terms, later, config)),
				"stale-tx",
				"old txId re-sent as a new request"
			)
			local again = core.resolvePending(
				compacted.section,
				applied.value,
				resolveArgs(txId, "p1", "apply", terms, later, config)
			)
			expectFail(again, "no-pending-entry", "load-time resolution without an entry")
			assert(applied.value.counts.Wood == 7, "delta applied exactly once")
			-- (d) record COMMITTED without a pending entry applies nothing (fixture record).
			local F = s.makeFixtures(core)
			local store = F.newCommitPointStore()
			F.updateRecord(
				store,
				txId,
				{ op = "create", txId = txId, termsHash = r.termsHash, now = T0, deadline = T0 + 600 }
			)
			F.updateRecord(
				store,
				txId,
				{ op = "commit", termsHash = r.termsHash, preparedAll = true, now = T0 + 1 }
			)
			assert(F.readRecord(store, txId).state == "COMMITTED", "record committed")
			local p2 = core.newValue({ Wood = 1 }, 0)
			local credit = core.resolvePending(
				core.newSection(),
				p2,
				resolveArgs(txId, "p2", "apply", terms, T0 + 2, config)
			)
			expectFail(credit, "no-pending-entry", "apply is never driven by the record alone")
			assert(p2.counts.Wood == 1, "nothing credited")
		end,
	},
	{
		name = "TX-08 [spec 5.2] FM-14 contrast: pending list full refuses a new tx, nothing is evicted",
		run = function(s)
			local core = s.core
			local config = cfg(s, nil)
			local rng = newRng(19)
			local section, value = core.newSection(), core.newValue({ Wood = 100 }, 0)
			local ids = {}
			for i = 1, config.pendingLimit do
				local id = txAt(s, T0, rng)
				ids[i] = id
				local r = core.reserve(
					section,
					value,
					reserveArgs(id, "p1", transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 1), T0, config)
				)
				assert(r.ok, "reserve " .. i)
				section, value = r.section, r.value
			end
			local extra = core.reserve(
				section,
				value,
				reserveArgs(
					txAt(s, T0, rng),
					"p1",
					transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 1),
					T0,
					config
				)
			)
			expectFail(extra, "pending-full", "ninth reservation")
			assert(#section.pending == 8, "eight entries remain")
			for i, entry in ipairs(section.pending) do
				assert(entry.txId == ids[i], "entry " .. i .. " kept in place")
			end
			assert(value.counts.Wood == 92, "nothing reserved for the refused tx")
		end,
	},
	{
		name = "TX-09 [spec 3.5] INV-04 terms mismatch at any step: terms-mismatch, no change",
		run = function(s)
			local core = s.core
			local config = cfg(s, nil)
			local rng = newRng(23)
			local section, value = core.newSection(), core.newValue({ Wood = 10 }, 0)
			local aId = txAt(s, T0, rng)
			local applied = atomic(s, section, value, aId, mintTerms(T0, "p1", "Wood", 2), T0, config)
			assert(applied.ok, "applied")
			expectFail(
				atomic(s, applied.section, applied.value, aId, mintTerms(T0, "p1", "Wood", 3), T0, config),
				"terms-mismatch",
				"kind (a) replay with other terms"
			)
			local dId = txAt(s, T0, rng)
			local terms = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 2)
			local other = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 4)
			local r = core.reserve(section, value, reserveArgs(dId, "p1", terms, T0, config))
			assert(r.ok, "reserved")
			expectFail(
				core.reserve(r.section, r.value, reserveArgs(dId, "p1", other, T0, config)),
				"terms-mismatch",
				"reserve"
			)
			for _, decision in ipairs({ "apply", "release" }) do
				expectFail(
					core.resolvePending(
						r.section,
						r.value,
						resolveArgs(dId, "p1", decision, other, T0, config)
					),
					"terms-mismatch",
					decision
				)
			end
			expectFail(
				core.settlePending(r.section, r.value, {
					txId = dId,
					participantKey = "p1",
					step = "apply",
					termsHash = "0000",
					epoch = 1,
					heldEpoch = 1,
					now = T0,
				}),
				"terms-mismatch",
				"settle with a foreign hash"
			)
			assert(#r.section.pending == 1 and r.value.counts.Wood == 8, "nothing changed")
			local F = s.makeFixtures(core)
			local store = F.newCommitPointStore()
			F.updateRecord(
				store,
				dId,
				{ op = "create", txId = dId, termsHash = "h1", now = T0, deadline = T0 + 600 }
			)
			local _, wrote =
				F.updateRecord(store, dId, { op = "commit", termsHash = "h2", preparedAll = true, now = T0 })
			assert(
				not wrote and F.readRecord(store, dId).state == "PREPARED",
				"commit transform refuses another hash"
			)
		end,
	},
	{
		name = "TX-10 [spec 4.3, 5.3] FM-17 deadline vs late commit on the commit-point record, both orders (fixture kind (d))",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local store = F.newCommitPointStore()
			local base = { termsHash = "h", now = T0, deadline = T0 + 120 }
			F.updateRecord(
				store,
				"a",
				{ op = "create", txId = "a", termsHash = "h", now = T0, deadline = T0 + 120 }
			)
			F.updateRecord(store, "a", { op = "abort", now = T0 + 121 })
			local _, lateCommit = F.updateRecord(
				store,
				"a",
				{ op = "commit", termsHash = base.termsHash, preparedAll = true, now = T0 + 5 }
			)
			assert(
				not lateCommit and F.readRecord(store, "a").state == "ABORTED",
				"abort first: commit refused"
			)
			F.updateRecord(
				store,
				"b",
				{ op = "create", txId = "b", termsHash = "h", now = T0, deadline = T0 + 120 }
			)
			F.updateRecord(store, "b", { op = "commit", termsHash = "h", preparedAll = true, now = T0 + 5 })
			local _, lateAbort = F.updateRecord(store, "b", { op = "abort", now = T0 + 121 })
			assert(
				not lateAbort and F.readRecord(store, "b").state == "COMMITTED",
				"commit first: abort refused"
			)
			local refused = core.step({ kind = "d", state = "COMMITTED" }, "E8", {})
			assert(
				refused.tx.state == "COMMITTED" and refused.action == "abort-transform-refuses",
				"state machine agrees"
			)
			-- Missing record: abort creates ABORTED (create-if-absent), a later commit fails.
			local _, created = F.updateRecord(store, "c", { op = "abort", txId = "c", now = T0 + 200 })
			assert(created and F.readRecord(store, "c").state == "ABORTED", "create-if-absent ABORTED")
			local _, after =
				F.updateRecord(store, "c", { op = "commit", termsHash = "h", preparedAll = true, now = T0 })
			assert(not after, "commit after create-if-absent abort fails")
			local _, noRecord =
				F.updateRecord(store, "d", { op = "commit", termsHash = "h", preparedAll = true, now = T0 })
			assert(not noRecord and F.readRecord(store, "d") == nil, "commit never creates a record")
			-- Commit needs every prepare confirmed.
			F.updateRecord(
				store,
				"e",
				{ op = "create", txId = "e", termsHash = "h", now = T0, deadline = T0 + 120 }
			)
			local _, partial =
				F.updateRecord(store, "e", { op = "commit", termsHash = "h", preparedAll = false, now = T0 })
			assert(not partial, "commit refused before every prepare is confirmed")
			-- IN_DOUBT decision write resolved only by reading the record.
			local tx = { kind = "d", state = "IN_DOUBT" }
			assert(
				F.resolveByRead(tx, F.readRecord(store, "b")).tx.state == "COMMITTED",
				"read COMMITTED -> E6"
			)
			assert(
				F.resolveByRead(tx, F.readRecord(store, "e")).tx.state == "PREPARED",
				"read PREPARED -> E7"
			)
			assert(store.impure == 0, "every transform run was pure")
		end,
	},
	{
		name = "TX-11 [spec 5.3] INV-10 FM-19 transform purity: every decision transform twice gives identical output, input untouched",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local records = {
				F.commitPointTransform(
					nil,
					{ op = "create", txId = "x", termsHash = "h", now = T0, deadline = T0 + 60 }
				),
				nil,
			}
			local committed = F.commitPointTransform(
				records[1],
				{ op = "commit", termsHash = "h", preparedAll = true, now = T0 }
			)
			local aborted = F.commitPointTransform(records[1], { op = "abort", now = T0 })
			local inputs: { any } = { records[1], committed, aborted, false }
			local requests: { any } = {
				{ op = "create", txId = "x", termsHash = "h", now = T0, deadline = T0 + 60 },
				{ op = "commit", termsHash = "h", preparedAll = true, now = T0 },
				{ op = "commit", termsHash = "h", preparedAll = true, now = T0 + 61 },
				{ op = "commit", termsHash = "zz", preparedAll = true, now = T0 },
				{ op = "abort", now = T0 },
				{ op = "bogus", now = T0 },
			}
			for i, input in ipairs(inputs) do
				local record = if input == false then nil else input
				for j, req in ipairs(requests) do
					local before = snapshot(record)
					local first = F.commitPointTransform(record, req)
					local second = F.commitPointTransform(record, req)
					assert(snapshot(first) == snapshot(second), "transform output differs " .. i .. "/" .. j)
					assert(snapshot(record) == before, "transform mutated its input " .. i .. "/" .. j)
				end
			end
			-- Pure core functions: same inputs twice give equal outputs; inputs never mutated.
			local config = cfg(s, nil)
			local section, value = core.newSection(), core.newValue({ Wood = 10 }, 0)
			local id = txAt(s, T0, newRng(29))
			local terms = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 2)
			local frozenInputs = snapshot({ section, value, terms })
			local calls = {
				function(): any
					return core.reserve(section, value, reserveArgs(id, "p1", terms, T0, config))
				end,
				function(): any
					return atomic(s, section, value, id, mintTerms(T0, "p1", "Wood", 1), T0, config)
				end,
				function(): any
					return core.applyReceipt(section, value, {
						purchaseKey = "r1",
						grant = { potion = 1 },
						epoch = 1,
						heldEpoch = 1,
						now = T0,
						config = config,
					})
				end,
				function(): any
					return core.validateTerms(terms, config)
				end,
				function(): any
					return core.step({ kind = "d", state = "PREPARED" }, "E3", {})
				end,
			}
			for i, call in ipairs(calls) do
				assert(snapshot(call()) == snapshot(call()), "core call " .. i .. " not deterministic")
			end
			assert(snapshot({ section, value, terms }) == frozenInputs, "core mutated an input")
			local r = core.reserve(section, value, reserveArgs(id, "p1", terms, T0, config))
			local before = snapshot({ r.section, r.value })
			local a1 =
				core.resolvePending(r.section, r.value, resolveArgs(id, "p1", "apply", terms, T0, config))
			local a2 =
				core.resolvePending(r.section, r.value, resolveArgs(id, "p1", "apply", terms, T0, config))
			assert(snapshot(a1) == snapshot(a2) and snapshot({ r.section, r.value }) == before, "settle pure")
		end,
	},
	{
		-- Real src/server/ExpeditionRun.luau with an injected grantor built on the fixture.
		-- GAP (recorded in TRANSACTION-SPEC.md section 7.1): ExpeditionRun has no profile, no run
		-- txId and no persistence; the run record, escrow and op record live in the fixture model.
		name = "TX-12 [spec 3.6 (c) steps 10-11] FM-08 real ExpeditionRun grantor: committed, duplicate, unknown, rejected, throw, retry, session loss",
		run = function(s)
			local F = s.makeFixtures(s.core)
			local function clock(): number
				return T0 + 30
			end
			local function newRun(): any
				local er = s.expedition.new(RUN_ID, 42)
				assert(er ~= nil, "run created")
				local run = er :: any
				assert(run:addRunLoot("o1", "gem", 3).ok and run:beginExtract("o2").ok, "loot and extract")
				return run
			end
			-- committed
			do
				local p, model = runSetup(s, F)
				local grant, calls = F.grantor(p, model, clock)
				local er = newRun()
				local res = er:completeExtract("o3", grant)
				assert(
					res.ok and res.state == "Extracted" and res.grant == "committed",
					"committed -> Extracted"
				)
				local stored = F.read(p)
				assert(
					stored.value.counts.gem == 3 and stored.value.counts.sword == 1,
					"lots credited, escrow returned"
				)
				assert(
					#stored.section.applied == 1 and #stored.section.pending == 0,
					"one op record, escrow released"
				)
				assert(calls[1].grantKey == RUN_ID and stateOf(model) == "COMMITTED", "grantKey = runId")
			end
			-- unknown (twice), then duplicate on the retry; same txId; never rejected after acceptance
			do
				local p, model = runSetup(s, F)
				p.faults = { "lost", "lost" }
				local grant, calls = F.grantor(p, model, clock)
				local er = newRun()
				local r1 = er:completeExtract("o3", grant)
				assert(
					not r1.ok and r1.code == "grant_unknown" and er:isGrantPending(),
					"unknown keeps grantPending"
				)
				assert(stateOf(model) == "IN_DOUBT", "IN_DOUBT")
				assert(
					F.read(p).value.counts.gem == nil and #F.read(p).section.applied == 0,
					"nothing durable"
				)
				local r2 = er:completeExtract("o4", grant)
				assert(not r2.ok and r2.grant == "unknown", "still unknown until a re-save is confirmed")
				local r3 = er:completeExtract("o5", grant)
				assert(
					r3.ok and r3.grant == "duplicate" and r3.state == "Extracted",
					"duplicate after confirmation"
				)
				assert(#calls == 3, "three grantor calls")
				for _, call in ipairs(calls) do
					assert(call.grantKey == RUN_ID and call.txId == model.txId, "same grantKey and run txId")
					assert(rawequal(call.payload, calls[1].payload), "frozen payload resent")
				end
				local stored = F.read(p)
				assert(stored.value.counts.gem == 3 and #stored.section.applied == 1, "credited once")
				for _, r in ipairs({ r1, r2, r3 }) do
					assert(r.grant ~= "rejected", "never rejected after local acceptance")
				end
			end
			-- write landed but reported unknown: the uncached read confirms -> committed
			do
				local p, model = runSetup(s, F)
				p.faults = { "landed-unknown" }
				local grant = F.grantor(p, model, clock)
				local res = newRun():completeExtract("o3", grant)
				assert(res.ok and res.grant == "committed" and stateOf(model) == "COMMITTED", "read decides")
			end
			-- rejected BEFORE local acceptance: PREPARED, payload frozen, a later retry succeeds
			do
				local p, model = runSetup(s, F)
				model.rejectNext = true
				local grant = F.grantor(p, model, clock)
				local er = newRun()
				local r1 = er:completeExtract("o3", grant)
				assert(not r1.ok and r1.code == "grant_rejected" and not er:isGrantPending(), "rejected")
				assert(stateOf(model) == "PREPARED" and #F.read(p).section.pending == 1, "stays PREPARED")
				assert(er:snapshot().payload ~= nil, "payload stays frozen")
				local r2 = er:completeExtract("o4", grant)
				assert(
					r2.ok and r2.grant == "committed" and F.read(p).value.counts.gem == 3,
					"retry commits once"
				)
			end
			-- throw after local acceptance (save lost): ExpeditionRun keeps grantPending; retry duplicate
			do
				local p, model = runSetup(s, F)
				p.faults = { "lost" }
				local grant = F.grantor(p, model, clock)
				local thrown = false
				local function throwing(key: string, payload: any): string
					if not thrown then
						thrown = true
						grant(key, payload)
						error("grantor timeout")
					end
					return grant(key, payload)
				end
				local er = newRun()
				local r1 = er:completeExtract("o3", throwing)
				assert(not r1.ok and r1.code == "grant_unknown" and er:isGrantPending(), "throw -> unknown")
				local r2 = er:completeExtract("o4", throwing)
				assert(r2.ok and r2.grant == "duplicate", "retry duplicate")
				assert(F.read(p).value.counts.gem == 3 and #F.read(p).section.applied == 1, "credited once")
			end
			-- session lost before the save landed: run non-terminal, escrow kept, no op record,
			-- nothing compensated; the retry reuses the run txId and its op key
			do
				local p, model = runSetup(s, F)
				p.faults = { "lost" }
				local grant, calls = F.grantor(p, model, clock)
				local er = newRun()
				local r1 = er:completeExtract("o3", grant)
				assert(not r1.ok and r1.grant == "unknown", "unknown")
				F.loseSessionDuringRun(p, model)
				local stored = F.read(p)
				assert(stateOf(model) == "PREPARED" and model.tx.terminal == nil, "back to PREPARED")
				assert(stored.runs[model.txId] == "Active", "run record non-terminal")
				assert(
					#stored.section.pending == 1 and #stored.section.applied == 0,
					"escrow kept, no op record"
				)
				assert(
					stored.value.counts.sword == nil and stored.value.counts.gem == nil,
					"nothing compensated"
				)
				local r2 = er:completeExtract("o4", grant)
				assert(r2.ok and r2.grant == "committed", "retry commits")
				local final = F.read(p)
				assert(final.value.counts.gem == 3 and final.value.counts.sword == 1, "credited once")
				assert(
					#final.section.applied == 1
						and final.section.applied[1].opKey == model.txId .. ":p1:payout",
					"same run txId op key"
				)
				assert(calls[1].txId == calls[2].txId, "no second txId")
			end
		end,
	},
	{
		-- Real src/server/ReceiptLedger.luau; its store is a THIN wrapper over
		-- TransactionCore.applyReceipt plus a fake save and uncached read (receiptStore above).
		-- GAP: ReceiptLedger has no real store; durable confirmation lives in that test wrapper.
		name = "TX-13 [spec 3.6 (b)] FM-08 INV-02 real ReceiptLedger: PurchaseGranted only after a confirmed read; duplicate redelivery",
		run = function(s)
			local F = s.makeFixtures(s.core)
			local config = cfg(s, nil)
			local function clock(): number
				return T0
			end
			local p = F.newProfile({}, config)
			local store = receiptStore(s, F, p, clock)
			local ledger = newLedger(s, store)
			assert(ledger:process(receipt("r1")) == "PurchaseGranted", "first")
			assert(F.read(p).value.counts.potion == 1, "granted durably")
			assert(ledger:process(receipt("r1")) == "PurchaseGranted", "redelivery answers duplicate")
			assert(F.read(p).value.counts.potion == 1 and #F.read(p).section.receipts == 1, "granted once")
			-- Save lost twice: NotProcessedYet until the read confirms the record.
			p.faults = { "lost", "lost" }
			assert(ledger:process(receipt("r2")) == "NotProcessedYet", "unconfirmed")
			assert(ledger:process(receipt("r2")) == "NotProcessedYet", "still unconfirmed")
			assert(F.read(p).value.counts.potion == 1, "nothing durable yet")
			assert(ledger:process(receipt("r2")) == "PurchaseGranted", "confirmed")
			assert(F.read(p).value.counts.potion == 2, "granted once")
			-- Write landed but reported unknown: the read confirms.
			p.faults = { "landed-unknown" }
			assert(ledger:process(receipt("r3")) == "PurchaseGranted", "landed")
			-- Grant in memory, save lost, session lost: processed again from scratch (spec 6.4).
			p.faults = { "lost" }
			assert(ledger:process(receipt("r4")) == "NotProcessedYet", "lost")
			F.loseSession(p)
			assert(ledger:process(receipt("r4")) == "PurchaseGranted", "processed again")
			assert(F.read(p).value.counts.potion == 4 and #F.read(p).section.receipts == 4, "four grants")
		end,
	},
	{
		name = "TX-14 [spec 4.5] FM-10 FM-11 stale epoch: a step from an older session does not act",
		run = function(s)
			local core = s.core
			local config = cfg(s, nil)
			local rng = newRng(31)
			local section, value = core.newSection(), core.newValue({ Wood = 10 }, 0)
			local id = txAt(s, T0, rng)
			expectFail(
				atomic(s, section, value, id, mintTerms(T0, "p1", "Wood", 1), T0, config, "p1", 0),
				"stale-epoch",
				"kind (a)"
			)
			local terms = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 2)
			local stale = reserveArgs(id, "p1", terms, T0, config)
			stale.heldEpoch = 2
			expectFail(core.reserve(section, value, stale), "stale-epoch", "reserve")
			local r = core.reserve(section, value, reserveArgs(id, "p1", terms, T0, config))
			assert(r.ok and r.section.pending[1].epoch == 1, "entry written under epoch 1")
			local oldWriter = resolveArgs(id, "p1", "apply", terms, T0, config)
			oldWriter.heldEpoch = 2
			expectFail(
				core.resolvePending(r.section, r.value, oldWriter),
				"stale-epoch",
				"resolve by the old owner"
			)
			local receiptArgs = {
				purchaseKey = "r",
				grant = { potion = 1 },
				epoch = 1,
				heldEpoch = 2,
				now = T0,
				config = config,
			}
			local refused = core.applyReceipt(section, value, receiptArgs)
			expectFail(refused, "stale-epoch", "receipt")
			assert(refused.answer == "NotProcessedYet", "receipt fails closed")
			-- The current owner (epoch 2) may resolve an entry written under epoch 1.
			local current = resolveArgs(id, "p1", "apply", terms, T0, config)
			current.epoch, current.heldEpoch = 2, 2
			local ok = core.resolvePending(r.section, r.value, current)
			assert(ok.ok and ok.section.applied[1].epoch == 2, "current owner resolves")
		end,
	},
	{
		name = "TX-15 [spec 3.6 (a) step 4, 6.5] INV-04 client re-send with the old revision after commit is stale-revision",
		run = function(s)
			local core = s.core
			local config = cfg(s, nil)
			local rng = newRng(37)
			local section, value = core.newSection(), core.newValue({ Wood = 10 }, 0)
			local id1 = txAt(s, T0, rng)
			local first = atomic(s, section, value, id1, sinkTerms(T0, "p1", "Wood", 2), T0, config)
			assert(first.ok and first.value.revision == 1, "committed, revision 1")
			local resend = core.applyAtomic(first.section, first.value, {
				txId = txAt(s, T0 + 5, rng),
				participantKey = "p1",
				terms = sinkTerms(T0 + 5, "p1", "Wood", 2),
				expectedRevision = 0,
				epoch = 1,
				heldEpoch = 1,
				now = T0 + 5,
				config = config,
			})
			expectFail(resend, "stale-revision", "re-sent intent under a new txId")
			local replay = core.applyAtomic(first.section, first.value, {
				txId = id1,
				participantKey = "p1",
				terms = sinkTerms(T0, "p1", "Wood", 2),
				expectedRevision = 0,
				epoch = 1,
				heldEpoch = 1,
				now = T0 + 5,
				config = config,
			})
			assert(replay.ok and replay.replayed, "replay is checked before the revision")
			assert(first.value.counts.Wood == 8, "debited once")
		end,
	},
	{
		name = "TX-16 [spec 3.5] FM-18 terms bounds: oversize, fractional, NaN, infinite, too deep, too many lines refused",
		run = function(s)
			local core = s.core
			local config = cfg(s, nil)
			local function withDelta(v: any): any
				return {
					SchemaVersion = 1,
					kind = "a",
					createdAt = T0,
					participants = { p1 = { role = "both", deltas = { Wood = v } } },
					mint = { authority = "q", amounts = { Wood = 1 } },
				}
			end
			for _, bad in ipairs({ 1.5, 0 / 0, math.huge, -math.huge, 0, 2e9 }) do
				expectFail(
					core.validateTerms(withDelta(bad), config),
					"terms-invalid",
					"delta " .. tostring(bad)
				)
			end
			local many = {}
			for i = 1, 17 do
				many["item" .. i] = 1
			end
			expectFail(
				core.validateTerms({
					SchemaVersion = 1,
					kind = "a",
					createdAt = T0,
					participants = { p1 = { role = "both", deltas = many } },
					mint = { authority = "q", amounts = many },
				}, config),
				"too-many-delta-lines",
				"17 lines"
			)
			local longDebit, longCredit = {}, {}
			for i = 1, 16 do
				local id = string.rep("x", 60) .. string.format("%04d", i)
				longDebit[id] = -1
				longCredit[id] = 1
			end
			expectFail(
				core.validateTerms({
					SchemaVersion = 1,
					kind = "d",
					createdAt = T0,
					participants = {
						p1 = { role = "debit", deltas = longDebit },
						p2 = { role = "credit", deltas = longCredit },
					},
				}, config),
				"terms-too-large",
				"over 2048 characters"
			)
			expectFail(
				core.validateTerms({
					SchemaVersion = 1,
					kind = "d",
					createdAt = T0,
					participants = {
						p1 = { role = "debit", deltas = { Wood = -1 } },
						p2 = { role = "credit", deltas = { Wood = 1 } },
						p3 = { role = "credit", deltas = {} },
					},
				}, config),
				"too-many-participants",
				"three participants"
			)
			expectFail(
				core.canonicalize({ a = { b = { c = { d = { e = 1 } } } } }, config),
				"terms-too-deep",
				"depth 5"
			)
			assert(core.canonicalize({ a = { b = { c = 1 } } }, config).ok, "depth 3 accepted")
			expectFail(core.canonicalize({ f = print }, config), "terms-invalid", "function value")
			expectFail(core.canonicalize({ [{}] = 1 }, config), "terms-invalid", "table key")
			expectFail(core.canonicalize({ x = 0.25 }, config), "terms-invalid", "fraction anywhere")
			local base = mintTerms(T0, "p1", "Wood", 1)
			local function variant(edit: (any) -> ()): any
				local t = deepCopy(base)
				edit(t)
				return t
			end
			for label, terms in pairs({
				fractionalTime = variant(function(t)
					t.createdAt = T0 + 0.5
				end),
				unknownKey = variant(function(t)
					t.price = 5
				end),
				numericParticipant = variant(function(t)
					t.participants = { ["123"] = t.participants.p1 }
				end),
				badRole = variant(function(t)
					t.participants.p1.role = "thief"
				end),
				noAuthority = variant(function(t)
					t.mint.authority = nil
				end),
				badSchema = variant(function(t)
					t.SchemaVersion = 2
				end),
				deadlineBeforeCreation = variant(function(t)
					t.deadline = T0 - 1
				end),
				reserveOnDebit = variant(function(t)
					t.participants.p1.reserve = { Wood = 1 }
				end),
			}) do
				assert(not core.validateTerms(terms, config).ok, "refused: " .. label)
			end
			expectFail(
				core.validateTerms(
					variant(function(t)
						t.mint.amounts.Wood = 2
					end),
					config
				),
				"not-conserved",
				"deltas must equal the named mint"
			)
			expectFail(core.validateTerms("terms", config), "terms-invalid", "non-table")
			-- A refused tx changes nothing.
			local section, value = core.newSection(), core.newValue({ Wood = 1 }, 0)
			local res = atomic(s, section, value, txAt(s, T0, newRng(41)), withDelta(1.5), T0, config)
			expectFail(res, "terms-invalid", "kind (a) with bad terms")
			assert(#section.applied == 0 and value.counts.Wood == 1 and value.revision == 0, "no change")
		end,
	},
	{
		name = "TX-29 [spec 5.2] INV-04 applied list full: young applied + pending reach the limit, new tx refused, resolution still succeeds",
		run = function(s)
			local core = s.core
			local config = cfg(s, { appliedLimit = 5, pendingLimit = 3 })
			local rng = newRng(43)
			local section, value = core.newSection(), core.newValue({ Wood = 50 }, 0)
			for i = 1, 3 do
				local r =
					atomic(s, section, value, txAt(s, T0, rng), mintTerms(T0, "p1", "Wood", 1), T0, config)
				assert(r.ok, "apply " .. i)
				section, value = r.section, r.value
			end
			local pid = txAt(s, T0, rng)
			local pterms = transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 1)
			local reserved = core.reserve(section, value, reserveArgs(pid, "p1", pterms, T0, config))
			assert(reserved.ok, "reserve: 3 applied + 0 pending + 1 <= 5")
			section, value = reserved.section, reserved.value
			local fourth =
				atomic(s, section, value, txAt(s, T0, rng), mintTerms(T0, "p1", "Wood", 1), T0, config)
			assert(fourth.ok, "3 applied + 1 pending + 1 <= 5")
			section, value = fourth.section, fourth.value
			local before = snapshot({ section, value })
			expectFail(
				atomic(s, section, value, txAt(s, T0, rng), mintTerms(T0, "p1", "Wood", 1), T0, config),
				"applied-full",
				"kind (a) when 4 applied + 1 pending reach 5"
			)
			expectFail(
				core.reserve(
					section,
					value,
					reserveArgs(
						txAt(s, T0, rng),
						"p1",
						transferTerms(T0, T0 + 600, "p1", "p2", "Wood", 1),
						T0,
						config
					)
				),
				"applied-full",
				"reservation"
			)
			assert(
				snapshot({ section, value }) == before and #section.applied == 4,
				"no change, nothing evicted"
			)
			local resolved =
				core.resolvePending(section, value, resolveArgs(pid, "p1", "apply", pterms, T0 + 1, config))
			assert(resolved.ok and #resolved.section.applied == 5, "resolution uses its reserved slot")
			expectFail(
				atomic(
					s,
					resolved.section,
					resolved.value,
					txAt(s, T0 + 2, rng),
					mintTerms(T0 + 2, "p1", "Wood", 1),
					T0 + 2,
					config
				),
				"applied-full",
				"still full after resolution"
			)
			local later = T0 + 1 + core.retentionSeconds(config) + 1
			local compacted = core.compact(resolved.section, later, config)
			assert(compacted.ok and #compacted.section.applied == 0, "compacted after H + 2S")
			assert(
				atomic(
					s,
					compacted.section,
					resolved.value,
					txAt(s, later, rng),
					mintTerms(later, "p1", "Wood", 1),
					later,
					config
				).ok,
				"room again"
			)
		end,
	},
	{
		-- Real ReceiptLedger; "receipt list full" is TransactionCore behaviour surfaced by the thin
		-- store wrapper as "unknown" (ReceiptLedger's contract has no "full" outcome; GAP).
		name = "TX-30 [spec 3.6 (b) step 3, 5.2] FM-08 INV-04 receipt list full: NotProcessedYet, nothing granted or evicted; known id still duplicate",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local config = cfg(s, { receiptLimit = 3 })
			local now = T0
			local function clock(): number
				return now
			end
			local p = F.newProfile({}, config)
			local store, log = receiptStore(s, F, p, clock)
			local ledger = newLedger(s, store)
			for i = 1, 3 do
				assert(ledger:process(receipt("r" .. i)) == "PurchaseGranted", "receipt " .. i)
			end
			assert(ledger:process(receipt("r4")) == "NotProcessedYet", "fourth refused")
			local stored = F.read(p)
			assert(
				stored.value.counts.potion == 3 and #stored.section.receipts == 3,
				"nothing granted or evicted"
			)
			local refusal = log.refused[1]
			assert(
				refusal.reason == "receipt-list-full" and refusal.answer == "NotProcessedYet",
				"core answer"
			)
			assert(ledger:process(receipt("r2")) == "PurchaseGranted", "known id still duplicate")
			assert(F.read(p).value.counts.potion == 3, "no extra grant")
			now = T0 + config.receiptRetentionSeconds + 1
			assert(ledger:process(receipt("r4")) == "PurchaseGranted", "accepted after the retention window")
			assert(#F.read(p).section.receipts == 1, "expired entries compacted in the same step")
		end,
	},
	{
		name = "TX-31 [spec 3.6 (c) step 9] INV-04 death after the payout was accepted (COMMITTING or COMMITTED) is ignored (fixture)",
		run = function(s)
			local F = s.makeFixtures(s.core)
			local p, run = runSetup(s, F)
			assert(F.payout(p, run, { gem = 2 }, T0 + 10).accepted, "payout accepted in memory")
			assert(stateOf(run) == "COMMITTING", "COMMITTING")
			local d1 = F.death(p, run, T0 + 11)
			assert(d1.ignored and run.lossCalls == 0, "death ignored while COMMITTING")
			assert(F.confirm(p, run) == "confirmed" and stateOf(run) == "COMMITTED", "COMMITTED")
			local d2 = F.death(p, run, T0 + 12)
			assert(d2.ignored and run.lossCalls == 0, "death ignored after COMMITTED")
			local stored = F.read(p)
			assert(
				stored.runs[run.txId] == "Extracted" and #stored.section.applied == 1,
				"Extracted, one op record"
			)
			assert(stored.value.counts.potion == 2 and stored.value.counts.gem == 2, "no loss applied")
		end,
	},
	{
		name = "TX-32 [spec 3.6 (c) steps 9, 14] FM-08 INV-04 death while the payout is IN_DOUBT is ignored; after session loss PREPARED, death not replayed (fixture)",
		run = function(s)
			local F = s.makeFixtures(s.core)
			local p, run = runSetup(s, F)
			p.faults = { "lost" }
			assert(F.payout(p, run, { gem = 2 }, T0 + 10).accepted, "payout accepted")
			assert(F.confirm(p, run) == "unknown" and stateOf(run) == "IN_DOUBT", "IN_DOUBT")
			assert(F.death(p, run, T0 + 11).ignored, "death ignored")
			F.loseSessionDuringRun(p, run)
			local stored = F.read(p)
			assert(stateOf(run) == "PREPARED" and stored.runs[run.txId] == "Active", "PREPARED again")
			assert(
				run.lossCalls == 0 and #stored.section.applied == 0 and #stored.section.pending == 1,
				"death not replayed"
			)
		end,
	},
	{
		name = "TX-33 [spec 3.6 (c) steps 7, 9, 12] FM-17 INV-04 death vs deadline/timeout race in either order: exactly one accepted (fixture)",
		run = function(s)
			local F = s.makeFixtures(s.core)
			for _, order in ipairs({ "death-first", "timeout-first" }) do
				local p, run = runSetup(s, F, { lifetime = 600 })
				local at = T0 + 700
				local first, second
				if order == "death-first" then
					first, second = F.death(p, run, at), F.timeout(p, run, at)
				else
					first, second = F.timeout(p, run, at), F.death(p, run, at)
				end
				assert(first.accepted and second.ignored, order .. ": one accepted")
				assert(F.confirm(p, run) == "confirmed" and stateOf(run) == "ABORTED", order .. ": ABORTED")
				local stored = F.read(p)
				assert(
					#stored.section.pending == 0 and #stored.section.applied == 1,
					order .. ": one entry, one record"
				)
				assert(run.lossCalls == 1, order .. ": loss function applied once")
				assert(
					stored.runs[run.txId] == (if order == "death-first" then "Dead" else "TimedOut"),
					order
				)
			end
		end,
	},
	{
		name = "TX-34 [spec 3.6 (c) steps 1, 7, 12] INV-04 death and timeout terminal writes are identical per mode; loss stub [open]; Q11 default no effect (fixture)",
		run = function(s)
			local F = s.makeFixtures(s.core)
			local results: { [string]: any } = {}
			for _, mode in ipairs({ "normal", "hardcore" }) do
				for _, path in ipairs({ "death", "timeout" }) do
					local p, run = runSetup(s, F, { mode = mode, lifetime = 600 })
					local res = if path == "death"
						then F.death(p, run, T0 + 700)
						else F.timeout(p, run, T0 + 700)
					assert(res.accepted, mode .. "/" .. path)
					F.confirm(p, run)
					local stored = F.read(p)
					assert(#stored.section.pending == 0 and #stored.section.applied == 1, "one write")
					-- Every escrowed item is either returned or debited, none forfeited outright.
					for id, n in pairs(run.escrow) do
						local back = stored.value.counts[id] or 0
						local debited = res.consumed[id] or 0
						assert(back + debited == n, mode .. "/" .. path .. ": " .. id .. " accounted")
					end
					results[mode .. "/" .. path] = { stored.value.counts, res.consumed }
				end
			end
			same(results["normal/death"], results["normal/timeout"], "normal: same shared loss function")
			same(
				results["hardcore/death"],
				results["hardcore/timeout"],
				"hardcore: same shared loss function"
			)
			same(results["normal/death"][2], {}, "normal mode debits nothing from the escrow")
			same(results["hardcore/death"][2], { potion = 2 }, "hardcore debits carried, keeps equipped")
			-- Before #3 (Q11): death has no run effect and writes nothing.
			local p, run = runSetup(s, F, { afterIssue3 = false })
			local saves = p.saves
			local before = snapshot(F.read(p))
			local res = F.death(p, run, T0 + 5)
			assert(res.ignored and res.action == "no-effect-q11", "no effect")
			assert(
				p.saves == saves and snapshot(F.read(p)) == before and stateOf(run) == "PREPARED",
				"nothing written"
			)
		end,
	},
	{
		name = "TX-35 [spec 3.6 (c) step 7] INV-04 secured items outside the escrow are untouched by every terminal write, both modes (fixture)",
		run = function(s)
			local F = s.makeFixtures(s.core)
			for _, mode in ipairs({ "normal", "hardcore" }) do
				for _, path in ipairs({ "payout", "death", "timeout", "cancel" }) do
					local p, run = runSetup(s, F, {
						mode = mode,
						lifetime = 600,
						counts = { sword = 1, potion = 2, Wood = 5, Herb = 3 },
					})
					local res
					if path == "payout" then
						res = F.payout(p, run, { gem = 1 }, T0 + 700)
					elseif path == "death" then
						res = F.death(p, run, T0 + 700)
					elseif path == "timeout" then
						res = F.timeout(p, run, T0 + 700)
					else
						res = F.cancelDeploy(p, run, T0 + 700)
					end
					assert(res.accepted, mode .. "/" .. path)
					F.confirm(p, run)
					local counts = F.read(p).value.counts
					assert(counts.Wood == 5 and counts.Herb == 3, mode .. "/" .. path .. ": stash untouched")
				end
			end
		end,
	},
	{
		name = "TX-36 [spec 3.6 (c) step 13] INV-04 cancelled deploy is a full release without the loss function; cancel after start refused (fixture)",
		run = function(s)
			local F = s.makeFixtures(s.core)
			local p, run = runSetup(s, F, { mode = "hardcore" })
			local res = F.cancelDeploy(p, run, T0 + 5)
			assert(res.accepted and run.lossCalls == 0, "accepted, loss function not called")
			assert(F.confirm(p, run) == "confirmed" and stateOf(run) == "ABORTED", "ABORTED")
			local stored = F.read(p)
			assert(
				stored.value.counts.sword == 1 and stored.value.counts.potion == 2,
				"every escrowed item returned"
			)
			assert(
				#stored.section.pending == 0 and #stored.section.applied == 1,
				"entry removed, one op record"
			)
			assert(stored.runs[run.txId] == "Cancelled", "run terminal")
			local p2, run2 = runSetup(s, F)
			F.start(run2)
			local before = snapshot(F.read(p2))
			expectFail(F.cancelDeploy(p2, run2, T0 + 5), "cancel-after-start-open", "cancel after start")
			assert(snapshot(F.read(p2)) == before and stateOf(run2) == "PREPARED", "no change")
		end,
	},
	{
		name = "TX-37 [spec 3.6 (c) step 3, 5.2] INV-04 slot accounting: one txId per run, 1 pending (+1 reserved applied slot) then 1 applied",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local p, run = runSetup(s, F, { config = { appliedLimit = 2 } })
			local stored = F.read(p)
			assert(#stored.section.pending == 1 and #stored.section.applied == 0, "active run: 1 pending")
			-- The pending entry reserves its applied slot: one more tx fits, a second does not.
			local rng = newRng(47)
			local held = p.held
			local first = atomic(
				s,
				held.section,
				held.value,
				txAt(s, T0, rng),
				mintTerms(T0, "p1", "Wood", 1),
				T0,
				p.config
			)
			assert(first.ok, "0 applied + 1 pending + 1 <= 2")
			expectFail(
				atomic(
					s,
					first.section,
					first.value,
					txAt(s, T0, rng),
					mintTerms(T0, "p1", "Wood", 1),
					T0,
					p.config
				),
				"applied-full",
				"1 applied + 1 pending + 1 > 2"
			)
			p.held.section, p.held.value = first.section, first.value
			p.faults = { "lost" }
			local grant, calls = F.grantor(p, run, function(): number
				return T0 + 20
			end)
			local payload = { runId = RUN_ID, ownerId = 1, lots = { { lotId = "gem", qty = 1 } } }
			assert(grant(RUN_ID, payload) == "unknown", "first attempt unknown")
			assert(grant(RUN_ID, payload) == "duplicate", "retry confirmed by re-save and read")
			assert(F.confirm(p, run) == "confirmed", "extra re-save")
			local final = F.read(p)
			assert(#final.section.pending == 0, "no pending slot after the terminal write")
			local runOps = 0
			for _, op in ipairs(final.section.applied) do
				if string.sub(op.opKey, 1, #run.txId) == run.txId then
					runOps += 1
				end
			end
			assert(runOps == 1 and #final.section.applied == 2, "the run uses exactly 1 applied slot")
			for _, call in ipairs(calls) do
				assert(call.txId == run.txId, "retry and re-save never create a second txId")
			end
		end,
	},
}

return cases
