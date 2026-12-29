--!strict
--[[
	Issue #12, task T06: TEST-ONLY fault-injection and restart harness for the unwired transaction
	journal (kinds (a), (b)) and for kind (d) on TransactionCore + reconciler planner + the fixture
	commit point. Spec: docs/evaluation/TRANSACTION-SPEC.md 5.3, 6.4, 7.2.

	Every durable write (including recovery writes) goes through `write` and can get one fault:
	  "fail"      nothing is applied, the writer sees an error
	  "ambiguous" the write is applied, the writer sees an error
	  "crash"     the write is applied, then all memory is discarded and the server restarts
	The disk holds JSON text only. A restart reloads the modules and opens new sessions (new fence).
	FAKE-LEVEL only: fake store and fake fence, no new OS process, no DataStore, no Studio.
	Flow (c), TX-38, messaging and TX-19 throttling are NOT covered.

	Subject: { load(path) -> fresh module, makeFixtures, serde = the Lune serde library }.
]]
local Helpers = require("./TransactionTestHelpers")

type Case = { name: string, run: (any) -> () }

local T0 = 1800000000
local DEADLINE = T0 + 600
local FAULTS = { "fail", "ambiguous", "crash" }
local PARTICIPANTS = { "p1", "p2" }

local serde: any -- set from the subject by newWorld, before any use

local function encode(value: any): string
	return serde.encode("json", value)
end

local function decode(text: string): any
	return serde.decode("json", text)
end

local function expect(got: any, want: any, label: string)
	assert(got == want, label .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
end

local function same(got: any, want: any, label: string)
	expect(Helpers.snapshot(got), Helpers.snapshot(want), label)
end

local function newRng(): (number) -> number
	local n = 0
	return function(m: number): number
		n += 1
		return 1 + (n * 7919) % m
	end
end

-- The disk and the running server ---------------------------------------------------------------

local function modules(s: any): any
	local core = s.load("src/shared/Eldoria/TransactionCore.luau")
	return {
		core = core,
		reconciler = s.load("src/shared/Eldoria/TransactionReconciler.luau"),
		journal = s.load("src/server/TransactionJournal.luau"),
		F = s.makeFixtures(core),
	}
end

-- `faults` = { [write ordinal] = fault kind }.
local function newWorld(s: any, ids: { string }, initial: { [string]: any }, faults: any): any
	serde = s.serde
	local w: any = { s = s, ids = ids, faults = faults, writes = 0, old = {}, disk = {}, stores = {} }
	for _, id in ipairs(ids) do
		w.disk[id] = encode(initial[id])
		w.stores[id] = { count = 0, owner = nil }
	end
	return w
end

-- Discards all memory: fresh modules, stored data decoded from disk, new sessions (new fence).
local function boot(w: any)
	for _, session in pairs(w.sessions or {}) do
		table.insert(w.old, session)
	end
	w.m = modules(w.s)
	w.sessions = {}
	for _, id in ipairs(w.ids) do
		w.stores[id].data = decode(w.disk[id])
		w.sessions[id] = Helpers.open(w.stores[id])
	end
	w.commit = w.m.F.newCommitPointStore()
	if w.disk.records then
		w.commit.records = decode(w.disk.records)
	end
end

local function write(w: any, apply: () -> ())
	w.writes += 1
	local fault = w.faults[w.writes]
	if fault ~= "fail" then
		apply()
	end
	if fault then
		error({ fault = fault }, 0)
	end
end

-- "ok", or the injected fault kind. Any other error is a test failure.
local function attempt(run: () -> ()): string
	local ok, problem = pcall(run :: any)
	if ok then
		return "ok"
	end
	if type(problem) == "table" and problem.fault then
		return problem.fault
	end
	error(problem, 0)
end

-- One save of the held session reaches the disk.
local function save(w: any, id: string)
	local store, session = w.stores[id], w.sessions[id]
	write(w, function()
		session.queued = 1
		assert(Helpers.land(store, session), "the held session was refused")
		w.disk[id] = encode(store.data)
	end)
end

-- A late save of every fenced session must be refused and change nothing.
local function lateSavesRefused(w: any, label: string)
	assert(#w.old > 0, label .. ": no fenced session to try")
	for _, session in ipairs(w.old) do
		for _, id in ipairs(w.ids) do
			local before = Helpers.snapshot(w.stores[id].data)
			session.queued += 1
			expect(Helpers.land(w.stores[id], session), false, label .. ": late save refused")
			expect(Helpers.snapshot(w.stores[id].data), before, label .. ": late save changed data")
		end
	end
end

-- Kinds (a) and (b) -----------------------------------------------------------------------------

local function atomicArgs(core: any): any
	local made = core.generateTxId(T0, newRng())
	assert(made.ok, "txId")
	return {
		txId = made.txId,
		participantKey = "p1",
		expectedRevision = 0,
		terms = {
			SchemaVersion = 1,
			kind = "a",
			createdAt = T0,
			participants = { p1 = { role = "mint-target", deltas = { wood = 4 } } },
			mint = { authority = "quest", amounts = { wood = 4 } },
		},
	}
end

local FLOWS: { [string]: any } = {
	a = {
		-- True once the journal reports the effect as confirmed.
		deliver = function(journal: any, args: any): boolean
			local result = journal.applyAtomic(args)
			assert(result.ok, "applyAtomic: " .. tostring(result.reason))
			return result.replayed == true and result.state == "confirmed"
		end,
		args = atomicArgs,
		counts = { wood = 4 },
		records = function(section: any): number
			return #section.applied
		end,
	},
	b = {
		deliver = function(journal: any, args: any): boolean
			local result, detail = journal.applyReceipt(args)
			assert(result ~= "rejected", "applyReceipt: " .. tostring(detail))
			return result == "duplicate" or result == "committed"
		end,
		args = function(_core: any): any
			return { purchaseKey = "r1", grant = { potion = 1 } }
		end,
		counts = { potion = 1 },
		records = function(section: any): number
			return #section.receipts
		end,
	},
}

local function journalOn(w: any): any
	local journal = w.m.journal.new({
		core = w.m.core,
		port = w.sessions.p1.port,
		clock = function(): number
			return T0
		end,
	})
	local bound = journal.bind()
	assert(bound.ok, "bind: " .. tostring(bound.reason))
	return journal
end

local function storedOf(w: any, id: string): any
	return decode(w.disk[id])
end

local function assertNothingStored(w: any, label: string)
	local data = storedOf(w, "p1")
	assert(data.Tx == nil, label .. ": a section was stored")
	expect(data.Value.revision, 0, label .. ": revision")
	expect(next(data.Value.counts), nil, label .. ": counts")
end

-- `restartAfterFail`: after a "fail" the server restarts instead of keeping its session.
local function runAtomic(s: any, kind: string, faults: any, restartAfterFail: boolean, label: string): number
	local flow = FLOWS[kind]
	local w = newWorld(s, { "p1" }, { p1 = { Value = { revision = 0, counts = {} } } }, faults)
	boot(w)
	local args = flow.args(w.m.core)
	local journal = journalOn(w)

	local done = false
	for step = 1, 8 do
		local saved = attempt(function()
			local session = w.sessions.p1
			if flow.deliver(journal, args) then
				done = true
			elseif session.queued > 0 then
				save(w, "p1")
			end
		end)
		if done then
			break
		end
		assert(step < 8, label .. ": not confirmed after 8 deliveries")
		if saved == "fail" then
			assertNothingStored(w, label .. ": unlanded")
			w.sessions.p1.queued = 0 -- the failed save is gone
			if restartAfterFail then
				boot(w)
				journal = journalOn(w)
			end
		elseif saved == "ambiguous" then
			-- Landed, but the confirming read fails: `unknown`, then redelivery.
			w.sessions.p1.queued = 0
			table.insert(w.sessions.p1.faults, { ok = false, class = "retryable" })
			local key = if kind == "a"
				then { opKey = w.m.core.opKey(args.txId, "p1", "apply").opKey }
				else { purchaseKey = args.purchaseKey }
			expect((journal.confirm(key)), "unknown", label .. ": ambiguous")
		elseif saved == "crash" then
			boot(w)
			journal = journalOn(w)
		end
	end

	-- Invariants after recovery, then once more from a fresh server: a replay adds nothing.
	local before = w.disk.p1
	local oldJournal = journal
	boot(w)
	journal = journalOn(w)
	expect(flow.deliver(journal, args), true, label .. ": replay confirmed")
	expect(w.sessions.p1.queued, 0, label .. ": replay requested a save")
	lateSavesRefused(w, label)
	expect(oldJournal.readForReconcile().ok, false, label .. ": fenced journal still reads")
	expect(w.disk.p1, before, label .. ": disk changed by replay or late save")

	local data = storedOf(w, "p1")
	same(data.Value.counts, flow.counts, label .. ": conservation")
	expect(data.Value.revision, 1, label .. ": applied once")
	expect(flow.records(data.Tx), 1, label .. ": one terminal record")
	expect(#data.Tx.pending, 0, label .. ": pending")
	return w.writes
end

-- Kind (d) --------------------------------------------------------------------------------------

local INITIAL = { p1 = { wood = 10 }, p2 = { gold = 20 } }
local SWAPPED = { p1 = { wood = 7, gold = 5 }, p2 = { wood = 3, gold = 15 } }

local function tradeTerms(): any
	return {
		SchemaVersion = 1,
		kind = "d",
		createdAt = T0,
		deadline = DEADLINE,
		participants = {
			p1 = { role = "debit", deltas = { wood = -3, gold = 5 } },
			p2 = { role = "credit", deltas = { wood = 3, gold = -5 } },
		},
	}
end

local function apply(w: any, id: string, result: any)
	assert(result.ok, id .. ": " .. tostring(result.reason))
	w.sessions[id].live.Tx, w.sessions[id].live.Value = result.section, result.value
end

local function updateRecord(w: any, txId: string, req: any, terms: any?)
	write(w, function()
		w.m.F.updateRecord(w.commit, txId, req)
		w.disk.records = encode(w.commit.records)
		if terms then
			w.disk.terms = encode({ txId = txId, terms = terms })
		end
	end)
end

-- The coordinator: record create, two prepares, decision, two settles (spec 5.3).
local function coordinate(w: any, txId: string, decision: string)
	local core = w.m.core
	local terms = tradeTerms()
	local hash = core.termsHash(terms).termsHash
	updateRecord(
		w,
		txId,
		{ op = "create", txId = txId, termsHash = hash, now = T0, deadline = DEADLINE },
		terms
	)
	for _, id in ipairs(PARTICIPANTS) do
		local session = w.sessions[id]
		apply(
			w,
			id,
			core.reserve(session.live.Tx, session.live.Value, {
				txId = txId,
				participantKey = id,
				terms = terms,
				epoch = session.epoch,
				heldEpoch = session.epoch,
				now = T0,
			})
		)
		save(w, id)
	end
	local prepared = true
	for _, id in ipairs(PARTICIPANTS) do
		prepared = prepared and core.findPending(storedOf(w, id).Tx, txId) ~= nil
	end
	updateRecord(w, txId, { op = decision, txId = txId, termsHash = hash, preparedAll = prepared, now = T0 })
	for _, id in ipairs(PARTICIPANTS) do
		local session = w.sessions[id]
		apply(
			w,
			id,
			core.resolvePending(session.live.Tx, session.live.Value, {
				txId = txId,
				participantKey = id,
				decision = if decision == "commit" then "apply" else "release",
				terms = terms,
				epoch = session.epoch,
				heldEpoch = session.epoch,
				now = T0,
			})
		)
		save(w, id)
	end
end

local function dirty(w: any, id: string): boolean
	local live, stored = w.sessions[id].live, w.stores[id].data
	return Helpers.snapshot({ live.Tx, live.Value }) ~= Helpers.snapshot({ stored.Tx, stored.Value })
end

-- One recovery pass past the deadline: autosave of held changes, then read, plan, execute, save.
-- The txId and terms come from the disk, never from the coordinator's memory.
local function recoverPass(w: any)
	if w.disk.terms == nil then
		return -- the create never landed: there is no transaction
	end
	local onDisk = decode(w.disk.terms)
	local txId, terms = onDisk.txId, onDisk.terms
	-- The recovery writes of the fixture commit point go through the faulted disk too.
	local faulted = {
		updateRecord = function(_store: any, id: string, req: any)
			updateRecord(w, id, req)
		end,
	}
	for _, id in ipairs(PARTICIPANTS) do
		if dirty(w, id) then
			save(w, id)
		end
		local session = w.sessions[id]
		local planned = w.m.reconciler.plan(w.m.core, {
			now = DEADLINE + 1,
			rng = newRng(),
			epoch = session.epoch,
			heldEpoch = session.epoch,
			read = { fresh = true, ok = true, section = storedOf(w, id).Tx },
			commitPoint = { [txId] = Helpers.lookupFor(w.m.F, w.commit, txId, terms, id) },
		}, nil)
		assert(planned.ok, "plan: " .. tostring(planned.reason))
		local p = { held = { section = session.live.Tx, value = session.live.Value } }
		Helpers.execute({ core = w.m.core }, faulted, p, w.commit, planned)
		session.live.Tx, session.live.Value = p.held.section, p.held.value
		if dirty(w, id) then
			save(w, id)
		end
	end
end

local function recover(w: any, label: string)
	for pass = 1, 12 do
		local before = w.writes
		local result = attempt(function()
			recoverPass(w)
		end)
		if result == "crash" then
			boot(w)
		elseif result == "ok" and w.writes == before then
			return
		end
		assert(pass < 12, label .. ": recovery did not settle")
	end
end

local function recordState(w: any, txId: string): string
	local record = if w.disk.records then decode(w.disk.records)[txId] else nil
	return if record then record.state else "absent"
end

-- The expected single outcome after a fault at coordinator write `at` (nil = no fault).
local function expectedOutcome(decision: string, at: number?, fault: string?): string
	local decided = if decision == "commit" then "COMMITTED" else "ABORTED"
	if at == nil then
		return decided
	elseif at == 1 then
		-- Spec 7.2 [open]: a record without any landed prepare stays PREPARED.
		return if fault == "fail" then "absent" else "PREPARED"
	elseif decision == "commit" and (at < 4 or (at == 4 and fault == "fail")) then
		return "ABORTED"
	end
	return decided
end

local function runTrade(s: any, decision: string, faults: any, at: number?, label: string): number
	local initial = {}
	local probe = modules(s)
	for _, id in ipairs(PARTICIPANTS) do
		initial[id] = { Tx = probe.core.newSection(), Value = { revision = 0, counts = INITIAL[id] } }
	end
	local w = newWorld(s, PARTICIPANTS, initial, faults)
	boot(w)
	local made = w.m.core.generateTxId(T0, newRng())
	assert(made.ok, "txId")
	local txId = made.txId

	local result = attempt(function()
		coordinate(w, txId, decision)
	end)
	expect(result, if at then faults[at] else "ok", label .. ": coordinator")
	if result == "crash" then
		boot(w)
	end
	recover(w, label)
	local writes = w.writes

	-- Invariants from a fresh server.
	boot(w)
	recover(w, label .. ": second recovery")
	expect(w.writes, writes, label .. ": a second recovery wrote")
	local state = recordState(w, txId)
	expect(state, expectedOutcome(decision, at, if at then faults[at] else nil), label .. ": outcome")
	for _, id in ipairs(PARTICIPANTS) do
		local data = storedOf(w, id)
		expect(#data.Tx.pending, 0, label .. " " .. id .. ": escrow left")
		same(data.Value.counts, (if state == "COMMITTED" then SWAPPED else INITIAL)[id], label .. " " .. id)
		assert(#data.Tx.applied <= 1, label .. " " .. id .. ": two terminal records")
		if state == "COMMITTED" then
			expect(#data.Tx.applied, 1, label .. " " .. id .. ": terminal record")
		end
		-- Replay of the same txId on a participant that resolved it adds nothing.
		if #data.Tx.applied == 1 then
			local session = w.sessions[id]
			local again = w.m.core.reserve(session.live.Tx, session.live.Value, {
				txId = txId,
				participantKey = id,
				terms = tradeTerms(),
				epoch = session.epoch,
				heldEpoch = session.epoch,
				now = T0,
			})
			expect(again.reason, "tx-resolved", label .. " " .. id .. ": replayed prepare")
		end
	end
	if w.disk.records then
		local before = w.disk.records
		local hash = w.m.core.termsHash(tradeTerms()).termsHash
		for _, op in ipairs({ "create", "commit", "abort" }) do
			w.m.F.updateRecord(
				w.commit,
				txId,
				{ op = op, txId = txId, termsHash = hash, preparedAll = true, now = T0, deadline = DEADLINE }
			)
			if state ~= "PREPARED" then
				expect(
					encode(w.commit.records),
					before,
					label .. ": replayed " .. op .. " changed the record"
				)
			end
		end
		expect(w.commit.impure, 0, label .. ": impure transform")
	end
	lateSavesRefused(w, label)
	expect(recordState(w, txId), state, label .. ": record changed")
	return writes
end

-- Matrix ----------------------------------------------------------------------------------------

-- Every fault at every write of the flow, then every fault at every recovery write that follows.
-- `run(faults, at, label)` returns the number of writes it performed. `count` = writes of a dry run.
local function matrix(name: string, count: number, run: (any, number?, string) -> number)
	expect(run({}, nil, name .. " dry run"), count, name .. ": durable writes of the flow")
	local nested = 0
	for at = 1, count do
		for _, fault in ipairs(FAULTS) do
			local label = name .. " write " .. at .. " " .. fault
			local total = run({ [at] = fault }, at, label)
			-- Recovery writes are the ordinals after the faulted one; a deeper fault can add more.
			local function deeper(faults: any, from: number, upTo: number, depth: number)
				for again = from + 1, upTo do
					for _, second in ipairs(FAULTS) do
						local next_ = table.clone(faults)
						next_[again] = second
						local text = label .. " then " .. again .. " " .. second
						local more = run(next_, at, text)
						assert(more >= again, text .. ": the second fault never fired")
						nested += 1
						if depth > 1 then
							deeper(next_, again, more, depth - 1)
						end
					end
				end
			end
			deeper({ [at] = fault }, at, total, 1)
		end
	end
	assert(nested > 0, name .. ": no fault during recovery was exercised")
end

local cases: { Case } = {}

for _, kind in ipairs({ "a", "b" }) do
	for _, restart in ipairs({ false, true }) do
		table.insert(cases, {
			name = "T06 ("
				.. kind
				.. ") every fault at every save and recovery save, failed save "
				.. (if restart then "then restart" else "session kept"),
			run = function(s)
				-- With a failing first save there is exactly one recovery save to fault; the other
				-- first faults need none (the write landed).
				matrix("(" .. kind .. ")", 1, function(faults, _at, label): number
					return runAtomic(s, kind, faults, restart, label)
				end)
			end,
		})
	end
end

for _, decision in ipairs({ "commit", "abort" }) do
	table.insert(cases, {
		name = "T06 (d) " .. decision .. ": every fault at each of 6 writes and at every recovery write",
		run = function(s)
			matrix("(d) " .. decision, 6, function(faults, at, label): number
				return runTrade(s, decision, faults, at, label)
			end)
		end,
	})
end

return cases
