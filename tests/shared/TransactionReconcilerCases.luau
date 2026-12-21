--!strict
-- Tests for src/shared/Eldoria/TransactionReconciler.luau (issue #12, T05 preparation; a pure
-- PLAN generator, NOT wired). The planner is executed here against the pure TransactionCore and the
-- spec conformance fixture (fake profile with save/uncached read and fault queue, kind (d)
-- commit-point store). Names carry the TX / FM / INV id and the spec section of
-- docs/evaluation/TRANSACTION-SPEC.md (mapping in section 7.2). Every TX case here is PLAN-LEVEL:
-- no fresh process, no real DataStore, no ProfileStore, no session fencing (DEFERRED to T04/T06).
-- Subject: { core, reconciler, makeFixtures, read, listAll }.
type Case = { name: string, run: (any) -> () }

local RECONCILER_PATH = "src/shared/Eldoria/TransactionReconciler.luau"
local T0 = 1800000000
local WRITE_ACTIONS =
	{ ["apply-entry"] = true, ["release-entry"] = true, ["abort-entry"] = true, ["re-save-and-read"] = true }
local DECIDING_STATUSES = { confirmed = true, ["not-recorded"] = true }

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

local function cfg(s: any, overrides: any?): any
	local made = s.core.makeConfig(overrides)
	assert(made.ok, "core config refused: " .. tostring(made.key))
	return made.config
end

local function rcfg(s: any, overrides: any?): any
	local made = s.reconciler.makeConfig(overrides)
	assert(made.ok, "reconciler config refused: " .. tostring(made.key))
	return made.config
end

local function txAt(s: any, now: number, rng: (number) -> number): string
	local made = s.core.generateTxId(now, rng)
	assert(made.ok, "txId")
	return made.txId
end

local function mintTerms(now: number, id: string, n: number): any
	return {
		SchemaVersion = 1,
		kind = "a",
		createdAt = now,
		participants = { p1 = { role = "mint-target", deltas = { [id] = n } } },
		mint = { authority = "quest", amounts = { [id] = n } },
	}
end

local function transferTerms(now: number, deadline: number, from: string, to: string, n: number): any
	return {
		SchemaVersion = 1,
		kind = "d",
		createdAt = now,
		deadline = deadline,
		participants = {
			[from] = { role = "debit", deltas = { Wood = -n } },
			[to] = { role = "credit", deltas = { Wood = n } },
		},
	}
end

local function plan(s: any, input: any, state: any?): any
	local ok, res = pcall(s.reconciler.plan, s.core, input, state)
	assert(ok, "plan threw: " .. tostring(res))
	assert(type(res) == "table" and type(res.actions) == "table", "plan shape")
	return res
end

local function input(_s: any, section: any, now: number, extra: any?): any
	local base: { [string]: any } = {
		now = now,
		rng = newRng(now % 1000 + 1),
		epoch = 1,
		heldEpoch = 1,
		coreConfig = nil,
		read = { fresh = true, ok = true, section = section },
		descriptors = {},
		commitPoint = {},
	}
	for k, v in pairs(extra or {}) do
		base[k] = v
	end
	return base
end

local function actionsOf(p: any, kind: string): { any }
	local list = {}
	for _, a in ipairs(p.actions) do
		if a.type == kind then
			table.insert(list, a)
		end
	end
	return list
end

local function writes(p: any): number
	local n = 0
	for _, a in ipairs(p.actions) do
		if WRITE_ACTIONS[a.type] then
			n += 1
		end
	end
	return n
end

local function statusOf(p: any, key: string): string?
	local found = nil
	for _, st in ipairs(p.statuses) do
		if st.key == key then
			found = st.status
		end
	end
	return found
end

local function noDecision(p: any, label: string)
	assert(writes(p) == 0, label .. ": a write was planned")
	for _, st in ipairs(p.statuses) do
		assert(
			not DECIDING_STATUSES[st.status],
			label .. ": status " .. st.status .. " from an untrusted read"
		)
	end
end

-- One profile with a kind (d) reservation by p1 (debit 3 Wood) and the terms.
local function reservedProfile(s: any, F: any, deadlineOffset: number): (any, string, any, any)
	local core = s.core
	local config = cfg(s, nil)
	local p = F.newProfile({ Wood = 10 }, config)
	local txId = txAt(s, T0, newRng(17))
	local terms = transferTerms(T0, T0 + deadlineOffset, "p1", "p2", 3)
	local r = core.reserve(p.held.section, p.held.value, {
		txId = txId,
		participantKey = "p1",
		terms = terms,
		epoch = p.epoch,
		heldEpoch = p.epoch,
		now = T0,
		config = config,
	})
	assert(r.ok, "reserve")
	p.held.section, p.held.value = r.section, r.value
	assert(F.save(p) == "ok", "saved")
	return p, txId, terms, r.termsHash
end

-- Executes a plan's core actions on the held profile and the commit-point store, then saves.
-- Executor results are NOT fed back into the planner (no ack from no-pending-entry).
local function execute(s: any, F: any, p: any, store: any, planned: any): { any }
	local core = s.core
	local results = {}
	for _, a in ipairs(planned.actions) do
		if a.type == "apply-entry" then
			table.insert(results, core.resolvePending(p.held.section, p.held.value, a.args))
		elseif a.type == "release-entry" then
			table.insert(results, core.settlePending(p.held.section, p.held.value, a.args))
		elseif a.type == "abort-entry" then
			F.updateRecord(store, a.transform.txId, a.transform)
		end
		local last = results[#results]
		if (a.type == "apply-entry" or a.type == "release-entry") and last.ok and not last.replayed then
			p.held.section, p.held.value = last.section, last.value
		end
	end
	return results
end

local function lookupFor(F: any, store: any, txId: string, terms: any, pk: string): any
	local record = F.readRecord(store, txId)
	if record == nil then
		return { status = "not-found" }
	end
	return {
		status = "found",
		state = record.state,
		terms = if record.termsHash ~= nil then terms else nil,
		participantKey = pk,
		epoch = 1,
	}
end

local CLASSES = { "retryable", "non-retryable", "budget-exhausted", "shutdown", "outage" }

-- Corruptions applied to a copy of a valid section (classes of checkSection).
local CORRUPTIONS: { (any, (number) -> number) -> any } = {
	function(sec, _rng)
		sec.SchemaVersion = 2
		return sec
	end,
	function(sec, _rng)
		sec.applied = "x"
		return sec
	end,
	function(sec, _rng)
		sec.pending.extra = {}
		return sec
	end,
	function(sec, _rng)
		sec.receipts[3] = { purchaseKey = "z", at = T0, epoch = 1 }
		return sec
	end,
	function(sec, _rng)
		if sec.pending[1] then
			sec.pending[1].deadline = 0 / 0
		else
			sec.pending[1] = "entry"
		end
		return sec
	end,
	function(sec, _rng)
		if sec.pending[1] then
			sec.pending[1].deadline = "soon"
		else
			sec.applied[1] = 5
		end
		return sec
	end,
	function(sec, _rng)
		if sec.pending[1] then
			sec.pending[1].deadline = nil
		else
			sec.receipts = nil
		end
		return sec
	end,
	function(sec, _rng)
		if sec.pending[1] then
			table.insert(sec.applied, {
				opKey = sec.pending[1].txId .. ":p1:apply",
				kind = "d",
				termsHash = sec.pending[1].termsHash,
				at = T0,
				epoch = 1,
			})
		else
			sec.SchemaVersion = nil
		end
		return sec
	end,
	function(_sec, _rng)
		return nil
	end,
	function(sec, rng)
		if sec.applied[1] then
			sec.applied[1].at = if rng(2) == 1 then math.huge else "1"
		else
			sec.applied = { [2] = 1 }
		end
		return sec
	end,
}

local cases: { Case } = {
	{
		name = "TX-guard source: TransactionReconciler is pure (no engine globals, yields, task, require, clock, random, DataStore)",
		run = function(s)
			local text = s.read(RECONCILER_PATH)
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
				"Transaction" .. "Core",
			}) do
				assert(
					not string.find(text, needle, 1, true),
					"TransactionReconciler must not contain " .. needle
				)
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
					"must not name the global " .. word
				)
			end
		end,
	},
	{
		name = "TX-guard source: nothing under src/ requires or names TransactionReconciler (unwired, T04/T05 own wiring)",
		run = function(s)
			local scanned = 0
			for _, path in ipairs(s.listAll("src")) do
				scanned += 1
				if path ~= RECONCILER_PATH then
					assert(
						not string.find(s.read(path), "TransactionReconciler", 1, true),
						path .. " names the reconciler"
					)
				end
			end
			assert(scanned > 50, "scan covered src")
		end,
	},
	{
		name = "[spec 6.3, 7.2] FM-12 FM-20 INV-02 checkSection FIRST: invalid/missing section, failed, non-fresh or ambiguous read -> descriptors UNKNOWN or stuck, never not-recorded, never a write",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local p, txId = reservedProfile(s, F, 600)
			local opKey = txId .. ":p1:apply"
			local descriptor = { kind = "a", opKey = opKey, state = "IN_DOUBT", heldValue = p.held.section }
			local good = F.read(p).section
			local reads: { [string]: any } = {
				missing = { fresh = true, ok = true, section = nil },
				corrupt = {
					fresh = true,
					ok = true,
					section = (function()
						local c = deepCopy(good)
						c.pending[1].deadline = 0 / 0
						return c
					end)(),
				},
				stale = { fresh = false, ok = true, section = good },
				failed = { fresh = true, ok = false, failure = { class = "retryable" } },
				unclassified = { fresh = true, ok = false },
				ambiguous = "yes",
				noFlags = { section = good },
			}
			for label, read in pairs(reads) do
				local res = plan(
					s,
					input(s, nil, T0 + 900, {
						read = read,
						descriptors = { descriptor },
						commitPoint = {
							[txId] = { status = "found", state = "ABORTED", participantKey = "p1" },
						},
					})
				)
				noDecision(res, label)
				assert(statusOf(res, "op:" .. opKey) == "unknown", label .. ": descriptor unknown")
				assert(
					#actionsOf(res, "release-entry") == 0 and #actionsOf(res, "abort-entry") == 0,
					label .. ": no release/abort"
				)
				if label == "missing" or label == "corrupt" or label == "ambiguous" then
					assert(
						#actionsOf(res, "mark-stuck") >= 2,
						label .. ": descriptor and read reported stuck"
					)
				else
					assert(#actionsOf(res, "schedule-read-retry") == 1, label .. ": read retried")
				end
			end
		end,
	},
	{
		name = "TX-18 (plan-level) [spec 4.2 IN_DOUBT, 6.4] FM-08 INV-02 write applied then error: IN_DOUBT resolved only by a fresh read; lost write re-saved; one effect (kinds a, b)",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local config = cfg(s, nil)
			for _, fault in ipairs({ "landed-unknown", "lost" }) do
				local p = F.newProfile({}, config)
				local txId = txAt(s, T0, newRng(3))
				local res = core.applyAtomic(p.held.section, p.held.value, {
					txId = txId,
					participantKey = "p1",
					terms = mintTerms(T0, "Gold", 5),
					expectedRevision = 0,
					epoch = 1,
					heldEpoch = 1,
					now = T0,
					config = config,
				})
				p.held.section, p.held.value = res.section, res.value
				p.faults = { fault }
				assert(F.save(p) == "unknown", "outcome unknown")
				local d = { kind = "a", opKey = res.opKey, state = "IN_DOUBT", heldValue = p.held.section }
				local first = plan(s, input(s, F.read(p).section, T0 + 1, { descriptors = { d } }))
				if fault == "landed-unknown" then
					assert(
						statusOf(first, "op:" .. res.opKey) == "confirmed" and writes(first) == 0,
						"read confirms (E6)"
					)
				else
					assert(statusOf(first, "op:" .. res.opKey) == "not-recorded", "E7, session held")
					local resave = actionsOf(first, "re-save-and-read")
					assert(#resave == 1 and resave[1].at >= T0 + 1, "re-save the held state and read again")
					assert(F.save(p) == "ok", "re-saved")
					local second = plan(
						s,
						input(s, F.read(p).section, resave[1].at, { descriptors = { d } }),
						first.state
					)
					assert(
						statusOf(second, "op:" .. res.opKey) == "confirmed" and writes(second) == 0,
						"confirmed"
					)
				end
				assert(F.read(p).value.counts.Gold == 5, "one effect")
			end
			-- kind (b): receipt record
			local p = F.newProfile({}, config)
			local rec = core.applyReceipt(p.held.section, p.held.value, {
				purchaseKey = "buy-1",
				grant = { potion = 1 },
				epoch = 1,
				heldEpoch = 1,
				now = T0,
				config = config,
			})
			p.held.section, p.held.value = rec.section, rec.value
			p.faults = { "lost" }
			F.save(p)
			local d = { kind = "b", purchaseKey = "buy-1", state = "COMMITTING", heldValue = p.held.section }
			local first = plan(s, input(s, F.read(p).section, T0 + 1, { descriptors = { d } }))
			assert(
				statusOf(first, "receipt:buy-1") == "not-recorded"
					and #actionsOf(first, "re-save-and-read") == 1,
				"receipt re-save"
			)
			F.save(p)
			local second =
				plan(s, input(s, F.read(p).section, T0 + 600, { descriptors = { d } }), first.state)
			assert(statusOf(second, "receipt:buy-1") == "confirmed", "receipt confirmed")
			-- A held value without the record cannot be re-saved into existence: stuck, stop.
			local empty = {
				kind = "a",
				opKey = txAt(s, T0, newRng(9)) .. ":p1:apply",
				state = "IN_DOUBT",
				heldValue = core.newSection(),
			}
			local lacking = plan(s, input(s, core.newSection(), T0 + 1, { descriptors = { empty } }))
			assert(
				#actionsOf(lacking, "mark-stuck") == 1
					and #actionsOf(lacking, "stop-retrying") == 1
					and writes(lacking) == 0,
				"held lacks the record"
			)
		end,
	},
	{
		name = "TX-19 (plan-level) [spec 4.2 E5, 7.2] FM-01 FM-03 INV-07 throttle/502 on the confirmation and commit-point read: nothing claimed, exponential backoff with jitter, monotonic, capped, budget then stuck",
		run = function(s)
			local core = s.core
			local config = rcfg(s, { baseBackoffSeconds = 2, maxBackoffSeconds = 40, maxAttempts = 7 })
			for _, target in ipairs({ "profile", "commit-point" }) do
				for seed = 1, 20 do
					local F = s.makeFixtures(core)
					local p, txId = reservedProfile(s, F, 600)
					local state = nil
					local now = T0 + 1
					local delays = {}
					local stopped = false
					for _ = 1, 12 do
						local at = now
						local function makeInp(): any
							if target == "profile" then
								return input(s, nil, at, {
									config = config,
									rng = newRng(seed * 31 + at),
									read = { fresh = true, ok = false, failure = { class = "retryable" } },
								})
							else
								return input(s, F.read(p).section, at, {
									config = config,
									rng = newRng(seed * 31 + at),
									commitPoint = { [txId] = { status = "read-failed", class = "retryable" } },
								})
							end
						end
						local inp = makeInp()
						-- Planning again before the retry is due adds no attempt.
						local res = plan(s, inp, state)
						if state ~= nil then
							local early = plan(s, makeInp(), state)
							assert(snapshot(early) == snapshot(res), "deterministic")
						end
						noDecision(res, target)
						for _, a in ipairs(actionsOf(res, "schedule-read-retry")) do
							table.insert(delays, a.at - now)
							now = a.at
						end
						if #actionsOf(res, "stop-retrying") > 0 then
							stopped = true
							assert(#actionsOf(res, "mark-stuck") == 1, "reported stuck")
						end
						local premature = plan(s, inp, res.state)
						if not stopped then
							assert(
								#actionsOf(premature, "schedule-read-retry") == 0,
								"no attempt before the retry is due"
							)
						end
						state = res.state
					end
					assert(stopped and #delays == 7, target .. ": bounded by maxAttempts (" .. #delays .. ")")
					for i, d in ipairs(delays) do
						assert(d >= 1 and d <= 40, "capped " .. d)
						if i > 1 then
							assert(d >= delays[i - 1], "monotonic " .. delays[i - 1] .. " -> " .. d)
						end
					end
					assert(delays[#delays] == 40, "reaches the cap")
				end
			end
			-- Backoff function bounds directly: attempt n in [d, min(cap, 2d - 1)].
			for attempt = 1, 10 do
				for seed = 1, 30 do
					local d = math.min(40, 2 * 2 ^ (attempt - 1))
					local v = s.reconciler.backoff(attempt, config, newRng(seed))
					assert(v >= d and v <= math.min(40, 2 * d - 1) or v == 40, "backoff bounds")
				end
			end
		end,
	},
	{
		name = "TX-20 (plan-level) [spec 7.2] FM-02 INV-08 budget exhausted: reported every pass, never skipped silently, retried with backoff",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local p, txId = reservedProfile(s, F, 600)
			local state = nil
			local now = T0 + 1
			for pass = 1, 4 do
				local res = plan(
					s,
					input(s, F.read(p).section, now, {
						commitPoint = { [txId] = { status = "read-failed", class = "budget-exhausted" } },
					}),
					state
				)
				local reported = false
				for _, r in ipairs(res.reports) do
					if r.class == "budget-exhausted" then
						reported = true
					end
				end
				assert(reported, "pass " .. pass .. ": reported")
				local retries = actionsOf(res, "schedule-read-retry")
				assert(
					#retries == 1 and writes(res) == 0 and statusOf(res, "tx:" .. txId) == "in-doubt",
					"retried, frozen"
				)
				now = retries[1].at
				state = res.state
			end
			local profileRead = plan(
				s,
				input(
					s,
					nil,
					now,
					{ read = { fresh = true, ok = false, failure = { class = "budget-exhausted" } } }
				)
			)
			assert(
				#profileRead.reports >= 1 and #actionsOf(profileRead, "schedule-read-retry") == 1,
				"profile read budget reported and retried"
			)
		end,
	},
	{
		name = "TX-21 (plan-level) [spec 6.4 last row, 7.2] FM-07 INV-06 shutdown cut: stop retrying, nothing claimed; the next session resolves at load from a fresh read",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local p, txId, terms = reservedProfile(s, F, 600)
			local store = F.newCommitPointStore()
			F.updateRecord(store, txId, {
				op = "create",
				txId = txId,
				termsHash = core.validateTerms(terms, nil).termsHash,
				now = T0,
				deadline = T0 + 600,
			})
			F.updateRecord(store, txId, {
				op = "commit",
				termsHash = core.validateTerms(terms, nil).termsHash,
				preparedAll = true,
				now = T0 + 5,
			})
			local cut = plan(
				s,
				input(
					s,
					nil,
					T0 + 10,
					{ read = { fresh = false, ok = false, failure = { class = "shutdown" } } }
				)
			)
			assert(
				#actionsOf(cut, "stop-retrying") == 1 and #actionsOf(cut, "schedule-read-retry") == 0,
				"stop, no retry"
			)
			noDecision(cut, "shutdown")
			local again = plan(
				s,
				input(
					s,
					nil,
					T0 + 20,
					{ read = { fresh = false, ok = false, failure = { class = "shutdown" } } }
				),
				cut.state
			)
			assert(#again.actions == 0, "no retry storm within the session")
			-- Next load: new session (state reset), fresh read, commit-point read -> apply.
			F.loseSession(p)
			local load = plan(
				s,
				input(s, F.read(p).section, T0 + 30, {
					epoch = p.epoch,
					heldEpoch = p.epoch,
					commitPoint = { [txId] = lookupFor(F, store, txId, terms, "p1") },
				})
			)
			local apply = actionsOf(load, "apply-entry")
			assert(#apply == 1, "resolved at load")
			execute(s, F, p, store, load)
			assert(
				F.save(p) == "ok" and core.isRecorded(F.read(p).section, txId .. ":p1:apply"),
				"applied once"
			)
			assert(
				#F.read(p).section.pending == 0 and F.read(p).value.counts.Wood == 7,
				"entry consumed in the same write"
			)
		end,
	},
	{
		name = "TX-23 (plan-level) [spec 4.5, 7.2] FM-20 INV-02 a non-fresh (cached) read never confirms and never yields not-recorded; freshness is self-reported (T04 must prove it)",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local config = cfg(s, nil)
			for seed = 1, 40 do
				local rng = newRng(seed)
				local p = F.newProfile({}, config)
				local before = F.read(p).section
				local txId = txAt(s, T0, rng)
				local res = core.applyAtomic(p.held.section, p.held.value, {
					txId = txId,
					participantKey = "p1",
					terms = mintTerms(T0, "Gold", 1),
					expectedRevision = 0,
					epoch = 1,
					heldEpoch = 1,
					now = T0,
					config = config,
				})
				p.held.section, p.held.value = res.section, res.value
				if rng(2) == 1 then
					F.save(p)
				end
				local d = { kind = "a", opKey = res.opKey, state = "IN_DOUBT", heldValue = p.held.section }
				-- cached view: either the old value (lacks the record) or the new one
				local cached = if rng(2) == 1 then before else F.read(p).section
				local stale = plan(
					s,
					input(
						s,
						nil,
						T0 + 1,
						{ read = { fresh = false, ok = true, section = cached }, descriptors = { d } }
					)
				)
				noDecision(stale, "seed " .. seed)
				assert(statusOf(stale, "op:" .. res.opKey) == "unknown", "unknown on a cached read")
				local fresh = plan(s, input(s, F.read(p).section, T0 + 1, { descriptors = { d } }))
				local st = statusOf(fresh, "op:" .. res.opKey)
				assert(
					st
						== (
							if core.isRecorded(F.read(p).section, res.opKey)
								then "confirmed"
								else "not-recorded"
						),
					"fresh read decides"
				)
			end
		end,
	},
	{
		name = "TX-26 (plan-level) [spec 6.3] FM-04 FM-17 commit-point read fails at load: entry IN_DOUBT and frozen, reserved untouched, nothing applied or released, retry; also after the deadline",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local p, txId = reservedProfile(s, F, 600)
			for _, now in ipairs({ T0 + 10, T0 + 5000 }) do
				for _, cls in ipairs({ "retryable", "outage" }) do
					local res = plan(
						s,
						input(s, F.read(p).section, now, {
							commitPoint = { [txId] = { status = "read-failed", class = cls } },
						})
					)
					assert(statusOf(res, "tx:" .. txId) == "in-doubt", "IN_DOUBT")
					assert(writes(res) == 0, "nothing applied, released or aborted")
					assert(
						#actionsOf(res, "schedule-read-retry") == 1
							and actionsOf(res, "schedule-read-retry")[1].target == "commit-point",
						"retry the commit-point read"
					)
				end
			end
			-- Ambiguous lookups are treated as failed reads.
			for _, junk in
				ipairs(
					{ "x", { status = "found", state = "MAYBE" }, { status = "weird" }, { status = "found" } } :: { any }
				)
			do
				local res =
					plan(s, input(s, F.read(p).section, T0 + 5000, { commitPoint = { [txId] = junk } }))
				assert(
					statusOf(res, "tx:" .. txId) == "in-doubt" and writes(res) == 0,
					"ambiguous lookup frozen"
				)
			end
			assert(
				F.read(p).section.pending[1].reserved.Wood == 3 and F.read(p).value.counts.Wood == 7,
				"reserved frozen"
			)
		end,
	},
	{
		name = "TX-27 (plan-level) [spec 6.3, 5.3] FM-17 commit-point record missing: pending before the deadline; after it abort-entry (create-if-absent ABORTED), late commit fails, next pass releases",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local p, txId, terms, termsHash = reservedProfile(s, F, 600)
			local store = F.newCommitPointStore()
			local before = plan(
				s,
				input(s, F.read(p).section, T0 + 600, { commitPoint = { [txId] = { status = "not-found" } } })
			)
			assert(
				statusOf(before, "tx:" .. txId) == "pending" and writes(before) == 0,
				"no cancel at or before the deadline"
			)
			local after = plan(
				s,
				input(s, F.read(p).section, T0 + 601, { commitPoint = { [txId] = { status = "not-found" } } })
			)
			local aborts = actionsOf(after, "abort-entry")
			assert(
				#aborts == 1 and aborts[1].createIfAbsent and #actionsOf(after, "release-entry") == 0,
				"abort first, release only after the record reads ABORTED"
			)
			execute(s, F, p, store, after)
			assert(F.readRecord(store, txId).state == "ABORTED", "create-if-absent ABORTED")
			local _, late = F.updateRecord(
				store,
				txId,
				{ op = "commit", termsHash = termsHash, preparedAll = true, now = T0 + 5 }
			)
			assert(not late, "late commit fails")
			local next = plan(
				s,
				input(s, F.read(p).section, T0 + 700, {
					commitPoint = { [txId] = lookupFor(F, store, txId, terms, "p1") },
				})
			)
			local releases = actionsOf(next, "release-entry")
			assert(#releases == 1 and releases[1].call == "settlePending", "release")
			execute(s, F, p, store, next)
			F.save(p)
			local stored = F.read(p)
			assert(
				#stored.section.pending == 0 and stored.value.counts.Wood == 10,
				"full release in one write"
			)
			assert(core.isRecorded(stored.section, txId .. ":p1:release"), "op record with the release")
			local quiet = plan(
				s,
				input(
					s,
					stored.section,
					T0 + 800,
					{ commitPoint = { [txId] = lookupFor(F, store, txId, terms, "p1") } }
				)
			)
			assert(writes(quiet) == 0, "nothing left to do")
		end,
	},
	{
		name = "TX-28 (plan-level) [spec 7.2] FM-18 INV-07 non-retryable 103/104/105: no retry storm, alert once, tx stays non-terminal",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local p, txId = reservedProfile(s, F, 600)
			local state = nil
			local stops, stucks = 0, 0
			for pass = 1, 6 do
				local res = plan(
					s,
					input(s, F.read(p).section, T0 + pass * 1000, {
						commitPoint = { [txId] = { status = "read-failed", class = "non-retryable" } },
					}),
					state
				)
				stops += #actionsOf(res, "stop-retrying")
				stucks += #actionsOf(res, "mark-stuck")
				assert(#actionsOf(res, "schedule-read-retry") == 0 and writes(res) == 0, "no retry, no write")
				state = res.state
			end
			assert(stops == 1 and stucks == 1, "alerted once (" .. stops .. "/" .. stucks .. ")")
			assert(#F.read(p).section.pending == 1, "non-terminal")
			local profile = plan(
				s,
				input(
					s,
					nil,
					T0,
					{ read = { fresh = true, ok = false, failure = { class = "non-retryable" } } }
				)
			)
			assert(
				#actionsOf(profile, "stop-retrying") == 1 and #actionsOf(profile, "schedule-read-retry") == 0,
				"profile read too"
			)
		end,
	},
	{
		name = "[spec 6.2, 6.3, 3.4] INV-04 kind (d) decisions: COMMITTED -> apply-entry (resolvePending, terms from the read), ABORTED -> release-entry, PREPARED -> pending/abort; mismatches stuck",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			-- COMMITTED: apply removes the entry in the same write that adds the op record.
			local p, txId, terms = reservedProfile(s, F, 600)
			local found =
				{ status = "found", state = "COMMITTED", terms = terms, participantKey = "p1", epoch = 1 }
			local res = plan(s, input(s, F.read(p).section, T0 + 50, { commitPoint = { [txId] = found } }))
			local apply = actionsOf(res, "apply-entry")
			assert(
				#apply == 1 and apply[1].call == "resolvePending" and apply[1].args.decision == "apply",
				"apply-entry"
			)
			assert(
				apply[1].args.terms == terms and apply[1].args.epoch == 1 and apply[1].args.heldEpoch == 1,
				"terms and epochs"
			)
			local out = core.resolvePending(p.held.section, p.held.value, apply[1].args)
			assert(
				out.ok and #out.section.pending == 0 and core.isRecorded(out.section, txId .. ":p1:apply"),
				"one write"
			)
			-- Executing the same plan twice: the second call is a replay (no effect, no ack used).
			local again = core.resolvePending(out.section, out.value, apply[1].args)
			assert(again.ok and again.replayed, "replay")
			-- PREPARED before / after the deadline
			local prepared = { status = "found", state = "PREPARED", terms = terms, participantKey = "p1" }
			assert(
				writes(plan(s, input(s, F.read(p).section, T0 + 50, { commitPoint = { [txId] = prepared } })))
					== 0,
				"pending"
			)
			local late =
				plan(s, input(s, F.read(p).section, T0 + 601, { commitPoint = { [txId] = prepared } }))
			assert(
				#actionsOf(late, "abort-entry") == 1 and #actionsOf(late, "apply-entry") == 0,
				"abort after the deadline"
			)
			-- ABORTED -> release; COMMITTED after the deadline still applies.
			local aborted = plan(
				s,
				input(s, F.read(p).section, T0 + 50, {
					commitPoint = {
						[txId] = { status = "found", state = "ABORTED", participantKey = "p1" },
					},
				})
			)
			assert(#actionsOf(aborted, "release-entry") == 1, "release")
			assert(
				#actionsOf(
						plan(s, input(s, F.read(p).section, T0 + 9999, { commitPoint = { [txId] = found } })),
						"apply-entry"
					) == 1,
				"commit beats the deadline"
			)
			-- Stuck cases: other terms, unknown participant, participant not in terms.
			local other = transferTerms(T0, T0 + 600, "p1", "p2", 4)
			for label, lookup in
				pairs({
					mismatch = { status = "found", state = "COMMITTED", terms = other, participantKey = "p1" },
					noTerms = { status = "found", state = "COMMITTED", participantKey = "p1" },
					noKey = { status = "found", state = "COMMITTED", terms = terms },
					notInTerms = {
						status = "found",
						state = "COMMITTED",
						terms = terms,
						participantKey = "p9",
					},
					abortedNoKey = { status = "found", state = "ABORTED" },
				} :: { [string]: any })
			do
				local r = plan(s, input(s, F.read(p).section, T0 + 50, { commitPoint = { [txId] = lookup } }))
				assert(writes(r) == 0 and #actionsOf(r, "mark-stuck") == 1, label .. ": stuck, no write")
			end
			-- No lookup at all: never apply without a read.
			local unread = plan(s, input(s, F.read(p).section, T0 + 9999, { commitPoint = {} }))
			assert(
				writes(unread) == 0 and #actionsOf(unread, "schedule-read-retry") == 1,
				"read requested, nothing applied"
			)
		end,
	},
	{
		name = "[spec 3.6 (c), 4.2 E8/E9] INV-04 kind (c): pending before the deadline; after it mark-stuck [open #3], never a release; cancelled deploy = full release after the deadline; accepted terminal never aborted",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local function setup(): (any, any)
				local p = F.newProfile({ sword = 1, potion = 2 }, cfg(s, nil))
				local deployed = F.deploy(p, {
					now = T0,
					rng = newRng(5),
					escrow = { sword = 1, potion = 2 },
					lifetimeSeconds = 600,
					afterIssue3 = true,
				})
				assert(deployed.ok, "deploy")
				return p, deployed.run
			end
			local p, run = setup()
			local key = "tx:" .. run.txId
			local before = plan(s, input(s, F.read(p).section, T0 + 600))
			assert(statusOf(before, key) == "pending" and writes(before) == 0, "pending until the deadline")
			local noDescriptor = plan(s, input(s, F.read(p).section, T0 + 601))
			assert(
				statusOf(noDescriptor, key) == "stuck" and writes(noDescriptor) == 0,
				"after the deadline: stuck [open #3]"
			)
			for _, d in ipairs({
				{ kind = "c", txId = run.txId, participantKey = "p1", state = "PREPARED", runStarted = true },
				{
					kind = "c",
					txId = run.txId,
					participantKey = "p1",
					state = "PREPARED",
					runStarted = false,
				},
				{ kind = "c", txId = run.txId, participantKey = "p1", state = "PROPOSED", runStarted = true },
			}) do
				local r = plan(s, input(s, F.read(p).section, T0 + 601, { descriptors = { d } }))
				assert(
					writes(r) == 0 and statusOf(r, key) == "stuck",
					"no release for " .. d.state .. "/" .. tostring(d.runStarted)
				)
			end
			-- Cancelled deploy before the deadline: the reconciler never starts it (E9 is not its).
			local proposed =
				{ kind = "c", txId = run.txId, participantKey = "p1", state = "PROPOSED", runStarted = false }
			assert(
				writes(plan(s, input(s, F.read(p).section, T0 + 100, { descriptors = { proposed } }))) == 0,
				"no cancel before the deadline"
			)
			local cancel = plan(s, input(s, F.read(p).section, T0 + 601, { descriptors = { proposed } }))
			local releases = actionsOf(cancel, "release-entry")
			assert(
				#releases == 1
					and releases[1].args.step == "cancel"
					and releases[1].reason == "cancelled-deploy",
				"full release"
			)
			local out = core.settlePending(p.held.section, p.held.value, releases[1].args)
			assert(
				out.ok
					and out.value.counts.sword == 1
					and out.value.counts.potion == 2
					and #out.section.pending == 0,
				"every escrowed item returned"
			)
			-- Accepted payout in memory (save lost): never aborted, re-saved and read instead.
			local p2, run2 = setup()
			p2.faults = { "lost" }
			assert(F.payout(p2, run2, { gem = 1 }, T0 + 100).accepted, "payout accepted")
			assert(F.confirm(p2, run2) == "unknown", "in doubt")
			local accepted = {
				kind = "c",
				txId = run2.txId,
				participantKey = "p1",
				state = "IN_DOUBT",
				runStarted = true,
				opKey = run2.opKey,
				heldValue = p2.held.section,
			}
			local r = plan(s, input(s, F.read(p2).section, T0 + 5000, { descriptors = { accepted } }))
			assert(statusOf(r, "tx:" .. run2.txId) == "accepted-in-memory", "entry left to the descriptor")
			assert(
				#actionsOf(r, "release-entry") == 0
					and #actionsOf(r, "abort-entry") == 0
					and #actionsOf(r, "re-save-and-read") == 1,
				"re-save, never abort"
			)
			F.save(p2)
			local done =
				plan(s, input(s, F.read(p2).section, T0 + 5100, { descriptors = { accepted } }), r.state)
			assert(statusOf(done, "run:" .. run2.txId) == "confirmed" and writes(done) == 0, "confirmed")
			-- (c) descriptor whose deploy write is not in the stored section: nothing planned.
			local p3 = F.newProfile({ sword = 1 }, cfg(s, nil))
			local ghost = {
				kind = "c",
				txId = txAt(s, T0, newRng(77)),
				participantKey = "p1",
				state = "PROPOSED",
				runStarted = false,
			}
			local g = plan(s, input(s, F.read(p3).section, T0 + 9999, { descriptors = { ghost } }))
			assert(
				writes(g) == 0 and statusOf(g, "run:" .. ghost.txId) == "deploy-not-recorded",
				"nothing to release"
			)
		end,
	},
	{
		name = "E12 (TX-22 plan-level part) [spec 4.2, 4.5] FM-10 FM-11 stale epoch: a displaced session plans no write and stops; session fencing itself DEFERRED (T04)",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local p, txId, terms = reservedProfile(s, F, 600)
			local res = plan(
				s,
				input(s, F.read(p).section, T0 + 50, {
					epoch = 1,
					heldEpoch = 2,
					commitPoint = {
						[txId] = {
							status = "found",
							state = "COMMITTED",
							terms = terms,
							participantKey = "p1",
						},
					},
					descriptors = {
						{ kind = "b", purchaseKey = "k", state = "IN_DOUBT", heldValue = p.held.section },
					},
				})
			)
			assert(writes(res) == 0 and #actionsOf(res, "stop-retrying") == 1, "no write, stop")
			assert(statusOf(res, "receipt:k") == "unknown", "descriptor unknown")
		end,
	},
	{
		name = "[spec 7.2] guards: nil/NaN/string clock, deadline, epoch, rng, config, core and malformed descriptors give stuck reports, never a throw, never a write (1500 fuzzed inputs)",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			local p, txId, terms = reservedProfile(s, F, 600)
			local good = F.read(p).section
			local held = core.resolvePending(p.held.section, p.held.value, {
				txId = txId,
				participantKey = "p1",
				decision = "apply",
				terms = terms,
				epoch = 1,
				heldEpoch = 1,
				now = T0,
			})
			assert(held.ok, "held apply")
			local d =
				{ kind = "a", opKey = txId .. ":p1:apply", state = "IN_DOUBT", heldValue = held.section }
			for label, extra in
				pairs({
					nanClock = { now = 0 / 0 },
					stringClock = { now = "now" },
					nilClock = { now = false },
					rng = { rng = "rng" },
					epoch = { epoch = "1" },
					nanEpoch = { heldEpoch = 0 / 0 },
					config = { config = { maxAttempts = 3 } },
					coreConfig = { coreConfig = { horizonSeconds = 1 } },
					descriptors = { descriptors = "d" },
					sparse = { descriptors = { [2] = d } },
				} :: { [string]: any })
			do
				local merged = input(s, good, T0 + 700, extra)
				merged.descriptors = if extra.descriptors ~= nil then extra.descriptors else { d }
				if extra.now == false then
					merged.now = nil
				end
				local res = plan(s, merged)
				assert(writes(res) == 0 and #res.reports >= 1, label .. ": stuck report, no write")
			end
			assert(plan(s, input(s, good, T0, { descriptors = { d } })).ok, "control: valid input plans")
			local bad = s.reconciler.plan(nil, input(s, good, T0))
			assert(bad.ok == false and writes(bad) == 0, "invalid core")
			-- A NaN / string / nil deadline in the stored section is a stuck report, not a stall.
			for _, v in ipairs({ 0 / 0, "soon", false } :: { any }) do
				local sec = deepCopy(good)
				sec.pending[1].deadline = if v == false then nil else v
				local res =
					plan(s, input(s, sec, T0 + 700, { commitPoint = { [txId] = { status = "not-found" } } }))
				assert(writes(res) == 0 and #actionsOf(res, "mark-stuck") >= 1, "bad deadline stuck")
			end
			-- Malformed descriptors are stuck one by one; good ones still plan.
			local mixed = plan(
				s,
				input(s, good, T0 + 1, {
					descriptors = { { kind = "z" }, "x", { kind = "a", opKey = 5, state = "IN_DOUBT" }, d } :: { any },
				})
			)
			assert(
				#actionsOf(mixed, "mark-stuck") == 3 and statusOf(mixed, "op:" .. d.opKey) == "not-recorded",
				"per-descriptor guard"
			)
			-- Fuzz: random junk in every field.
			for seed = 1, 1500 do
				local rng = newRng(seed)
				local function junk(): any
					local pick = rng(9)
					if pick == 1 then
						return nil
					elseif pick == 2 then
						return 0 / 0
					elseif pick == 3 then
						return "x"
					elseif pick == 4 then
						return { status = "found", state = "COMMITTED", terms = "t", participantKey = "p1" }
					elseif pick == 5 then
						return math.huge
					elseif pick == 6 then
						return {
							fresh = true,
							ok = true,
							section = { SchemaVersion = 1, applied = { 1 }, pending = {}, receipts = {} },
						}
					elseif pick == 7 then
						return setmetatable({}, {
							__index = function()
								error("boom")
							end,
						})
					elseif pick == 8 then
						return { { kind = "a", opKey = "v1", state = "IN_DOUBT" } }
					end
					return T0
				end
				local inp: any = {
					now = junk(),
					rng = if rng(2) == 1 then newRng(seed) else junk(),
					epoch = junk(),
					heldEpoch = junk(),
					read = junk(),
					descriptors = junk(),
					commitPoint = junk(),
					config = if rng(3) == 1 then junk() else nil,
				}
				local ok, res = pcall(s.reconciler.plan, core, inp, if rng(4) == 1 then junk() else nil)
				assert(ok, "seed " .. seed .. " threw " .. tostring(res))
				assert(writes(res) == 0, "seed " .. seed .. " planned a write from junk")
			end
		end,
	},
	{
		name = "[spec 7.2] idempotent re-planning, inputs never mutated, reports bounded with overflow counted, work budget defers, stuck by entry age, counters reset per session",
		run = function(s)
			local core = s.core
			local config = cfg(s, { pendingLimit = 16, appliedLimit = 64 })
			local section, value = core.newSection(), core.newValue({ Wood = 100 }, 0)
			local rng = newRng(41)
			local ids = {}
			for i = 1, 12 do
				local id = txAt(s, T0, rng)
				local r = core.reserve(section, value, {
					txId = id,
					participantKey = "p1",
					terms = transferTerms(T0, T0 + 600, "p1", "p2", 1),
					epoch = 1,
					heldEpoch = 1,
					now = T0,
					config = config,
				})
				assert(r.ok, "reserve " .. i)
				section, value = r.section, r.value
				ids[i] = id
			end
			local lookups = {}
			for _, id in ipairs(ids) do
				lookups[id] = { status = "read-failed", class = "outage" }
			end
			local small = rcfg(s, { maxReports = 5, workBudget = 8, stuckAfterSeconds = 100 })
			local function make(): any
				return input(
					s,
					section,
					T0 + 500,
					{ coreConfig = config, config = small, commitPoint = lookups, rng = newRng(9) }
				)
			end
			local frozen = snapshot({ section, lookups })
			local a = plan(s, make())
			local b = plan(s, make())
			assert(snapshot(a) == snapshot(b), "same inputs, same plan")
			assert(snapshot({ section, lookups }) == frozen, "inputs untouched")
			assert(
				#a.reports == 5 and a.droppedReports > 0,
				"bounded reports, overflow counted (" .. a.droppedReports .. ")"
			)
			assert(#a.deferred == 4 and #a.statuses == 8, "work budget: 8 planned, 4 deferred")
			local aged = 0
			for _, r in ipairs(b.reports) do
				if r.reason == "stuck-by-age" then
					aged += 1
					assert(r.ageSeconds == 500, "age from the txId creation time")
				end
			end
			local young = plan(
				s,
				input(s, section, T0 + 50, { coreConfig = config, config = small, commitPoint = lookups })
			)
			for _, r in ipairs(young.reports) do
				assert(r.reason ~= "stuck-by-age", "young entries are not stuck")
			end
			assert(aged >= 1, "aged entries reported")
			-- Counters reset each session: a stopped key in one session retries in the next.
			local nr = {}
			for _, id in ipairs(ids) do
				nr[id] = { status = "read-failed", class = "non-retryable" }
			end
			local one = plan(s, input(s, section, T0 + 1, { coreConfig = config, commitPoint = nr }))
			local within =
				plan(s, input(s, section, T0 + 2, { coreConfig = config, commitPoint = lookups }), one.state)
			assert(
				#actionsOf(within, "schedule-read-retry") == 0,
				"stopped keys stay stopped within the session"
			)
			local nextSession =
				plan(s, input(s, section, T0 + 3, { coreConfig = config, commitPoint = lookups }), nil)
			assert(#actionsOf(nextSession, "schedule-read-retry") == 12, "new session, new budget")
			-- Reconciler config ceilings.
			for _, bad in
				ipairs({
					{ maxAttempts = 33 },
					{ workBudget = 0 },
					{ maxReports = 1.5 },
					{ bogus = 1 },
					{ baseBackoffSeconds = 50, maxBackoffSeconds = 10 },
				} :: { any })
			do
				assert(not s.reconciler.makeConfig(bad).ok, "reconciler config refused " .. snapshot(bad))
			end
		end,
	},
	{
		name = "TX-17-model property [spec 4.3, 6.3, 6.4, 7.2] FM-17 INV-04 seeded crash/restart: re-plan from the persisted value converges to exactly one terminal result per tx; never double apply; never apply without a read; conservation",
		run = function(s)
			local core = s.core
			local totals = { commits = 0, aborts = 0, applies = 0, releases = 0, crashes = 0, faults = 0 }
			for seed = 1, 30 do
				local rng = newRng(seed * 104729)
				local F = s.makeFixtures(core)
				local config = cfg(s, nil)
				local rconf = rcfg(
					s,
					{ baseBackoffSeconds = 1, maxBackoffSeconds = 20, maxAttempts = 4, workBudget = 64 }
				)
				local store = F.newCommitPointStore()
				local profiles: { [string]: any } = {
					p1 = F.newProfile({ Wood = 60 }, config),
					p2 = F.newProfile({ Wood = 60 }, config),
				}
				local states: { [string]: any } = {}
				local stale: { [string]: any } = { p1 = F.read(profiles.p1), p2 = F.read(profiles.p2) }
				local txs: { any } = {}
				local byId: { [string]: any } = {}
				local now = T0
				local function other(pk: string): string
					return if pk == "p1" then "p2" else "p1"
				end
				local function save(pk: string, clean: boolean?)
					stale[pk] = F.read(profiles[pk])
					if not clean and rng(5) == 1 then
						table.insert(profiles[pk].faults, if rng(2) == 1 then "lost" else "landed-unknown")
						totals.faults += 1
					end
					F.save(profiles[pk])
				end
				local function checkDurable(label: string)
					for pk, prof in pairs(profiles) do
						local sec = F.read(prof).section
						local checked = core.checkSection(sec, now, config)
						assert(
							checked.ok,
							label .. " " .. pk .. ": durable section invalid " .. tostring(checked.reason)
						)
						for _, t in ipairs(txs) do
							local applied = core.isRecorded(sec, t.txId .. ":" .. pk .. ":apply")
							local released = core.isRecorded(sec, t.txId .. ":" .. pk .. ":release")
							assert(not (applied and released), label .. ": applied AND released")
						end
					end
				end
				local function reconcile(pk: string, clean: boolean)
					local prof = profiles[pk]
					local durable = F.read(prof)
					local read: any
					local fault = if clean then 99 else rng(10)
					if fault == 1 then
						read = { fresh = false, ok = false, failure = { class = CLASSES[rng(#CLASSES)] } }
					elseif fault == 2 then
						read = { fresh = false, ok = true, section = stale[pk].section }
					elseif fault == 3 then
						read = {
							fresh = true,
							ok = true,
							section = CORRUPTIONS[rng(#CORRUPTIONS)](deepCopy(durable.section), rng),
						}
					else
						read = { fresh = true, ok = true, section = durable.section }
					end
					local lookups: { [string]: any } = {}
					for _, entry in ipairs(durable.section.pending) do
						local t = byId[entry.txId]
						local lf = if clean then 99 else rng(8)
						if lf == 1 then
							lookups[entry.txId] = { status = "read-failed", class = CLASSES[rng(#CLASSES)] }
						elseif lf == 2 then
							lookups[entry.txId] = { status = "weird" }
						elseif lf ~= 3 then
							lookups[entry.txId] = lookupFor(F, store, entry.txId, t.terms, pk)
						end
					end
					local inp = {
						now = now,
						rng = newRng(seed + now),
						epoch = prof.epoch,
						heldEpoch = prof.epoch,
						config = rconf,
						coreConfig = config,
						read = read,
						descriptors = {},
						commitPoint = lookups,
					}
					local planned = plan(s, inp, states[pk])
					states[pk] = planned.state
					local trusted = read.ok == true
						and read.fresh == true
						and core.checkSection(read.section, now, config).ok
					if not trusted then
						noDecision(planned, "seed " .. seed .. " untrusted read")
					end
					for _, a in ipairs(planned.actions) do
						if
							a.type == "apply-entry"
							or a.type == "release-entry"
							or a.type == "abort-entry"
						then
							local txId = if a.args then a.args.txId else a.transform.txId
							local lookup = lookups[txId]
							local record = F.readRecord(store, txId)
							if a.type == "apply-entry" then
								assert(
									lookup.status == "found"
										and lookup.state == "COMMITTED"
										and record.state == "COMMITTED",
									"apply only after a read showing COMMITTED"
								)
								totals.applies += 1
							elseif a.type == "release-entry" then
								assert(
									lookup.state == "ABORTED" and record.state == "ABORTED",
									"release only after a read showing ABORTED"
								)
								totals.releases += 1
							else
								assert(now > byId[txId].deadline, "abort only after the deadline")
							end
						end
					end
					execute(s, F, prof, store, planned)
					if writes(planned) > 0 then
						save(pk, clean)
					end
				end
				local function newTransfer()
					local from = if rng(2) == 1 then "p1" else "p2"
					local to = other(from)
					local txId = txAt(s, now, rng)
					local terms = transferTerms(now, now + 300, from, to, rng(5))
					local hash = core.validateTerms(terms, config).termsHash
					local t = {
						txId = txId,
						terms = terms,
						deadline = now + 300,
						hash = hash,
						from = from,
						to = to,
					}
					table.insert(txs, t)
					byId[txId] = t
					F.updateRecord(
						store,
						txId,
						{ op = "create", txId = txId, termsHash = hash, now = now, deadline = now + 300 }
					)
					for _, pk in ipairs({ from, to }) do
						if rng(8) == 1 then
							return -- coordinator crash
						end
						local prof = profiles[pk]
						local r = core.reserve(prof.held.section, prof.held.value, {
							txId = txId,
							participantKey = pk,
							terms = terms,
							epoch = prof.epoch,
							heldEpoch = prof.epoch,
							now = now,
							config = config,
						})
						if not r.ok then
							return
						end
						prof.held.section, prof.held.value = r.section, r.value
						save(pk)
					end
					t.reserved = true
				end
				local function decide(t: any)
					local confirmed = core.findPending(F.read(profiles[t.from]).section, t.txId) ~= nil
						and core.findPending(F.read(profiles[t.to]).section, t.txId) ~= nil
					F.updateRecord(
						store,
						t.txId,
						{ op = "commit", termsHash = t.hash, preparedAll = confirmed, now = now }
					)
				end
				for _ = 1, 160 do
					local op = rng(12)
					if op <= 2 then
						newTransfer()
					elseif op <= 5 then
						reconcile(if rng(2) == 1 then "p1" else "p2", false)
					elseif op == 6 then
						local pk = if rng(2) == 1 then "p1" else "p2"
						F.loseSession(profiles[pk])
						states[pk] = nil
						totals.crashes += 1
					elseif op <= 8 then
						now += rng(150)
					elseif #txs > 0 then
						decide(txs[rng(#txs)])
					end
					checkDurable("seed " .. seed)
				end
				-- Recovery: new sessions, no faults, past every deadline; re-plan until quiet.
				now += 1000
				for pk, prof in pairs(profiles) do
					prof.faults = {}
					F.loseSession(prof)
					states[pk] = nil
				end
				local quiet = false
				for _ = 1, 30 do
					local before = snapshot({ F.read(profiles.p1), F.read(profiles.p2), store.records })
					reconcile("p1", true)
					reconcile("p2", true)
					now += 30
					if snapshot({ F.read(profiles.p1), F.read(profiles.p2), store.records }) == before then
						quiet = true
						break
					end
				end
				assert(quiet, "seed " .. seed .. ": converged")
				checkDurable("seed " .. seed .. " final")
				local wood = 0
				for pk, prof in pairs(profiles) do
					local stored = F.read(prof)
					if #stored.section.pending > 0 then
						local entry = stored.section.pending[1]
						local t = byId[entry.txId]
						local last = plan(s, {
							now = now,
							rng = newRng(1),
							epoch = prof.epoch,
							heldEpoch = prof.epoch,
							coreConfig = config,
							read = { fresh = true, ok = true, section = stored.section },
							commitPoint = { [entry.txId] = lookupFor(F, store, entry.txId, t.terms, pk) },
						})
						error(
							"seed "
								.. seed
								.. " "
								.. pk
								.. ": pending entry left; record "
								.. snapshot(F.readRecord(store, entry.txId))
								.. " entry "
								.. snapshot(entry)
								.. " plan "
								.. snapshot(last.actions)
								.. snapshot(last.statuses)
						)
					end
					wood += stored.value.counts.Wood or 0
				end
				assert(wood == 120, "seed " .. seed .. ": conservation (" .. wood .. ")")
				for _, t in ipairs(txs) do
					local record = F.readRecord(store, t.txId)
					local touched = false
					for _, pk in ipairs({ t.from, t.to }) do
						local sec = F.read(profiles[pk]).section
						local applied = core.isRecorded(sec, t.txId .. ":" .. pk .. ":apply")
						local released = core.isRecorded(sec, t.txId .. ":" .. pk .. ":release")
						touched = touched or applied or released
						if record.state == "COMMITTED" then
							assert(applied and not released, "committed: applied exactly once at " .. pk)
						else
							assert(not applied, "not committed: never applied at " .. pk)
						end
					end
					if touched then
						assert(
							record.state == "COMMITTED" or record.state == "ABORTED",
							"one terminal decision"
						)
					end
					if record.state == "COMMITTED" then
						totals.commits += 1
					elseif record.state == "ABORTED" then
						totals.aborts += 1
					end
				end
			end
			assert(
				totals.commits > 20 and totals.aborts > 20 and totals.crashes > 30 and totals.faults > 30,
				"branches exercised " .. snapshot(totals)
			)
			assert(
				totals.applies > 20 and totals.releases > 20,
				"applies and releases planned " .. snapshot(totals)
			)
		end,
	},
	{
		name = "property [spec 6.3, 7.2] FM-12 INV-04 malformed sections never raise and never produce not-recorded, confirmed, release, abort or apply (seeded corruptions)",
		run = function(s)
			local core = s.core
			local F = s.makeFixtures(core)
			for seed = 1, 400 do
				local rng = newRng(seed)
				local p, txId, terms = reservedProfile(s, F, 600)
				local base = F.read(p).section
				local sec = CORRUPTIONS[1 + seed % #CORRUPTIONS](deepCopy(base), rng)
				local res = plan(
					s,
					input(s, sec, T0 + 700, {
						read = { fresh = true, ok = true, section = sec },
						descriptors = {
							{ kind = "a", opKey = txId .. ":p1:apply", state = "IN_DOUBT", heldValue = base },
						},
						commitPoint = {
							[txId] = if rng(2) == 1
								then {
									status = "found",
									state = "COMMITTED",
									terms = terms,
									participantKey = "p1",
								}
								else { status = "not-found" },
						},
					})
				)
				noDecision(res, "seed " .. seed)
				assert(#actionsOf(res, "mark-stuck") >= 1, "seed " .. seed .. ": reported stuck")
			end
		end,
	},
}

return cases
