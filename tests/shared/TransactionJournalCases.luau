--!strict
-- Tests for src/server/TransactionJournal.luau (issue #12, first slice of T04; NOT wired). The real
-- TransactionCore, ReceiptLedger and TransactionReconciler run against a FAKE store below that
-- imitates the session semantics of the adopted store module (ownership + load count fence, a save
-- that lands later and stores the LIVE data table of that moment). FAKE-LEVEL evidence only: no
-- DataStore, no Studio, no fresh process. Spec: docs/evaluation/TRANSACTION-SPEC.md, status 7.3.
-- Subject: { journal, core, reconciler, ledger, read, listAll }.
type Case = { name: string, run: (any) -> () }

local JOURNAL_PATH = "src/server/TransactionJournal.luau"
local T0 = 1800000000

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

local function snapshot(value: any): string
	if type(value) ~= "table" then
		return type(value) .. ":" .. tostring(value)
	end
	local parts = {}
	for k, v in pairs(value) do
		table.insert(parts, tostring(k) .. "=" .. snapshot(v))
	end
	table.sort(parts)
	return "{" .. table.concat(parts, ",") .. "}"
end

-- Fake store -----------------------------------------------------------------------------------

local function newStore(counts: any?): any
	return { count = 0, owner = nil, data = { Value = { revision = 0, counts = counts or {} } } }
end

-- Loads the profile: takes ownership and raises the load count (a steal when another one held it).
local function open(store: any): any
	local session: any = {
		state = "Ready",
		saveAllowed = true,
		active = true,
		queued = 0, -- requested saves that have neither landed nor been lost
		requests = 0,
		reads = 0,
		faults = {}, -- consumed one per read: a full readUncached result, or "throw"
		beforeRead = nil, -- hook before the snapshot
		afterRead = nil, -- hook after the snapshot, before the caller sees it ("during the yield")
		onRequest = nil,
		yields = false,
	}
	store.count += 1
	store.owner = session
	session.epoch = store.count
	session.live = deepCopy(store.data)
	session.port = {
		loadState = function(): any
			return session.state
		end,
		canSave = function(): any
			return session.saveAllowed
		end,
		isActive = function(): any
			return session.active
		end,
		heldEpoch = function(): any
			return session.epoch
		end,
		data = function(): any
			return session.live
		end,
		requestSave = function()
			session.requests += 1
			session.queued += 1
			if session.onRequest then
				session.onRequest()
			end
		end,
		readUncached = function(): any
			session.reads += 1
			if session.beforeRead then
				session.beforeRead(session.reads)
			end
			local result: any = {
				ok = true,
				data = deepCopy(store.data),
				sessionLoadCount = store.count,
				ownerMatches = store.owner == session,
			}
			local fault = table.remove(session.faults, 1)
			if fault == "throw" then
				error("read failed")
			elseif fault then
				result = fault
			end
			if session.afterRead then
				session.afterRead(session.reads)
			end
			if session.yields then
				coroutine.yield("read")
			end
			return result
		end,
	}
	return session
end

-- One queued save reaches the store: the fence first, then the LIVE table of this moment.
local function land(store: any, session: any): boolean
	assert(session.queued > 0, "no save queued")
	session.queued -= 1
	if store.owner ~= session or store.count ~= session.epoch then
		return false
	end
	store.data = deepCopy(session.live)
	return true
end

local function lose(session: any)
	assert(session.queued > 0, "no save queued")
	session.queued -= 1
end

local function release(store: any, session: any)
	session.queued += 1
	land(store, session)
	if store.owner == session then
		store.owner = nil
	end
	session.active = false
end

-- `deps` may replace core, config and clock.
local function journalFor(s: any, session: any, deps: any?): any
	local given = deps or {}
	return s.journal.new({
		core = given.core or s.core,
		config = given.config,
		port = session.port,
		clock = given.clock or function(): number
			return T0
		end,
	})
end

local function opened(s: any, store: any, deps: any?): (any, any)
	local session = open(store)
	local journal = journalFor(s, session, deps)
	local bound = journal.bind()
	assert(bound.ok, "bind: " .. tostring(bound.reason))
	return session, journal
end

local function receiptArgs(id: string): any
	return { purchaseKey = id, grant = { potion = 1 } }
end

local function potions(data: any): number
	return data.Value.counts.potion or 0
end

local txCounter = 0
local function op(s: any, amount: number, revision: number): any
	local made = s.core.generateTxId(T0, function(n: number): number
		txCounter += 1
		return 1 + (txCounter * 7919 + math.floor(txCounter / 32)) % n
	end)
	assert(made.ok, "txId")
	return {
		txId = made.txId,
		participantKey = "p1",
		expectedRevision = revision,
		terms = {
			SchemaVersion = 1,
			kind = "a",
			createdAt = T0,
			participants = { p1 = { role = "mint-target", deltas = { wood = amount } } },
			mint = { authority = "quest", amounts = { wood = amount } },
		},
	}
end

local function expectReject(result: any, reason: string, label: string)
	assert(
		result.ok == false and result.reason == reason,
		label .. ": expected " .. reason .. ", got " .. tostring(result.reason or result.state)
	)
end

local function expect(got: any, want: any, label: string)
	assert(got == want, label .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
end

local function status(journal: any, key: any): string
	return (journal.confirm(key))
end

-- The receipt ledger of the repo on top of one journal.
local function ledgerFor(s: any, journal: any): any
	return s.ledger.new({
		products = { [1001] = { potion = 1 } },
		isPlayerAvailable = function(_id: number): boolean
			return true
		end,
		store = {
			commit = function(receipt: any, grant: any): any
				return journal.applyReceipt({ purchaseKey = receipt.PurchaseId, grant = grant })
			end,
		},
	})
end

local function receipt(id: string): any
	return { PurchaseId = id, PlayerId = 7, ProductId = 1001 }
end

-- Live and store hold receipt r1 (revision 1) and one pending (d) entry (revision 2).
local function reserved(s: any, store: any, session: any, journal: any): (string, any)
	journal.applyReceipt(receiptArgs("r1"))
	local txId = op(s, 1, 0).txId
	local terms = {
		SchemaVersion = 1,
		kind = "d",
		createdAt = T0,
		deadline = T0 + 600,
		participants = {
			p1 = { role = "debit", deltas = { potion = -1 } },
			p2 = { role = "credit", deltas = { potion = 1 } },
		},
	}
	local made = s.core.reserve(session.live.Tx, session.live.Value, {
		txId = txId,
		participantKey = "p1",
		terms = terms,
		epoch = session.epoch,
		heldEpoch = session.epoch,
		now = T0,
	})
	assert(made.ok, "reserve: " .. tostring(made.reason))
	session.live.Tx, session.live.Value = made.section, made.value
	assert(land(store, session), "landed")
	return txId, terms
end

local function expectReceiptReject(journal: any, id: string, reason: string, label: string)
	local result, why = journal.applyReceipt(receiptArgs(id))
	assert(
		result == "rejected" and why == reason,
		label .. ": expected " .. reason .. ", got " .. tostring(result) .. " " .. tostring(why)
	)
end

local cases: { Case } = {
	{
		name = "TJ-guard source: TransactionJournal has no engine globals, yields, requires, clock, randomness or store API",
		run = function(s)
			local text = s.read(JOURNAL_PATH)
			for _, needle in ipairs({
				"task.",
				"coroutine",
				"require(",
				"os.time",
				"os.clock",
				"os.date",
				"math.random",
				"Random.",
				"DateTime",
				"GetService",
				"DataStore",
				"UpdateAsync",
				"SetAsync",
				"GetAsync",
				"RemoveAsync",
				"MessagingService",
				"ProfileStore",
				"TransactionCore",
				"TransactionReconciler",
				"TransactionSpecFixtures",
				"overflow",
			}) do
				assert(not string.find(text, needle, 1, true), "journal must not contain " .. needle)
			end
			for _, word in ipairs({
				"game",
				"workspace",
				"script",
				"Instance",
				"Enum",
				"wait",
				"delay",
				"spawn",
				"tick",
				"plugin",
				"_G",
				"shared",
			}) do
				assert(
					not string.find(text, "%f[%w_]" .. word .. "%f[^%w_]"),
					"journal must not name the global " .. word
				)
			end
		end,
	},
	{
		name = "TJ-guard source: nothing else under src/ names TransactionJournal (unwired)",
		run = function(s)
			local scanned = 0
			for _, path in ipairs(s.listAll("src")) do
				scanned += 1
				if path ~= JOURNAL_PATH then
					assert(
						not string.find(s.read(path), "TransactionJournal", 1, true),
						path .. " names the journal"
					)
				end
			end
			assert(scanned > 50, "scan covered src")
		end,
	},
	{
		name = "TJ-bind [spec 5.2] needs Ready, canSave and an active session; creates an absent section once; keeps a valid one",
		run = function(s)
			local store = newStore()
			local session = open(store)
			local journal = journalFor(s, session)
			expectReject(journal.applyAtomic(op(s, 1, 0)), "not-bound", "op before bind")
			expect(journal.applyReceipt(receiptArgs("r")), "rejected", "receipt before bind")
			expect(status(journal, { purchaseKey = "r" }), "unknown", "confirm before bind")
			for _, state in ipairs({ "Loading", "Failed" }) do
				session.state = state
				expectReject(journal.bind(), "not-ready", state)
			end
			session.state = "Ready"
			session.saveAllowed = false
			expectReject(journal.bind(), "cannot-save", "canSave false")
			session.saveAllowed = true
			session.active = false
			expectReject(journal.bind(), "inactive", "inactive")
			session.active = true
			assert(session.live.Tx == nil and session.requests == 0, "refused binds change nothing")
			local bound = journal.bind()
			assert(bound.ok and bound.created, "creates")
			assert(s.core.checkSection(session.live.Tx, T0).ok, "valid new section")
			release(store, session)
			local nextSession = open(store)
			local again = journalFor(s, nextSession).bind()
			assert(again.ok and again.created == false, "existing section kept")
		end,
	},
	{
		name = "TJ-bind one-shot per journal and per captured epoch: a second bind never recreates a section",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			session.live = { Value = { revision = 0, counts = {} } }
			expectReject(journal.bind(), "already-bound", "same journal")
			expectReject(journalFor(s, session).bind(), "already-bound", "second journal, same epoch")
			assert(session.live.Tx == nil, "not recreated")
		end,
	},
	{
		name = "TJ-bind FM-12 malformed section is rejected, left untouched, and stays rejected",
		run = function(s)
			local store = newStore()
			store.data.Tx = { SchemaVersion = 1, applied = { "junk" }, pending = {}, receipts = {} }
			local session = open(store)
			local before = snapshot(session.live)
			local journal = journalFor(s, session)
			expectReject(journal.bind(), "section-invalid", "malformed")
			expect(snapshot(session.live), before, "untouched")
			session.live.Tx = nil
			expectReject(journal.bind(), "already-bound", "no second try on an emptied table")
			expectReject(journal.applyAtomic(op(s, 1, 0)), "not-bound", "op")
			assert(session.live.Tx == nil and session.requests == 0, "nothing created")
		end,
	},
	{
		name = "TJ-receipt [spec 3.6 (b), 6.4] FM-08 first delivery unknown, redelivery after landing duplicate, one grant (real ReceiptLedger)",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			local ledger = ledgerFor(s, journal)
			expect(ledger:process(receipt("r1")), "NotProcessedYet", "first")
			expect(session.requests, 1, "one save for a first delivery")
			expect(potions(store.data), 0, "nothing durable yet")
			assert(land(store, session), "landed")
			expect(journal.applyReceipt(receiptArgs("r1")), "duplicate", "journal answer")
			expect(ledger:process(receipt("r1")), "PurchaseGranted", "redelivery")
			expect(potions(store.data), 1, "durable once")
			expect(potions(session.live), 1, "held once")
			expect(#store.data.Tx.receipts, 1, "one record")
		end,
	},
	{
		name = "TJ-receipt committed only when this call's own write is confirmed within the call",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			session.beforeRead = function(n: number)
				if n == 2 then
					land(store, session)
				end
			end
			expect(journal.applyReceipt(receiptArgs("r1")), "committed", "landed before the confirm read")
			expect(potions(store.data), 1, "durable")
			expect(journal.applyReceipt(receiptArgs("r1")), "duplicate", "replay")
			expect(potions(session.live), 1, "one grant")
		end,
	},
	{
		name = "TJ-receipt [spec 4.2 E7] first save lost: redelivery saves the held state again without a second grant",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "first")
			lose(session)
			expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "second")
			expect(session.requests, 2, "saved again")
			expect(potions(session.live), 1, "not applied again")
			assert(land(store, session), "landed")
			expect(journal.applyReceipt(receiptArgs("r1")), "duplicate", "third")
			expect(session.requests, 2, "no save after confirmation")
			expect(potions(store.data), 1, "one grant")
		end,
	},
	{
		name = "TJ-receipt a refused receipt changes nothing; a throwing save request stays unknown and is asked again",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			local before = snapshot(session.live)
			local result, reason = journal.applyReceipt({ purchaseKey = "r1", grant = { potion = 0.5 } })
			assert(result == "rejected" and reason == "invalid-grant", "bad grant")
			expect(journal.applyReceipt(nil), "rejected", "no args")
			expect(snapshot(session.live), before, "unchanged")
			session.onRequest = function()
				session.queued -= 1
				error("save failed")
			end
			expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "throwing save")
			session.onRequest = nil
			expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "asks again")
			assert(land(store, session), "landed")
			expect(potions(store.data), 1, "one grant")
		end,
	},
	{
		name = "TJ-op [spec 3.6 (a)] accepted is local only; replay goes through confirm; one effect",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			local args = op(s, 5, 0)
			local first = journal.applyAtomic(args)
			assert(first.ok and first.state == "accepted" and first.saveRequested, "accepted")
			assert(store.data.Tx == nil, "nothing durable")
			local replay = journal.applyAtomic(args)
			assert(replay.ok and replay.replayed and replay.state == "not-yet", "replay before landing")
			expect(session.live.Value.counts.wood, 5, "no double apply")
			land(store, session)
			local confirmed = journal.applyAtomic(args)
			assert(confirmed.replayed and confirmed.state == "confirmed", "replay after landing")
			expect(session.live.Value.counts.wood, 5, "still once")
			expect(session.live.Value.revision, 1, "one revision")
			expect(store.data.Value.counts.wood, 5, "durable once")
			expectReject(journal.applyAtomic(op(s, 1, 0)), "stale-revision", "core reasons pass through")
		end,
	},
	{
		name = "TJ-op [spec 4.5] a failed pre-decision read rejects and changes nothing, for every failure shape",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			local before = snapshot(session.live)
			local owned = { ok = true, sessionLoadCount = 1, ownerMatches = true }
			local shapes: { any } = {
				"throw",
				{ ok = false, class = "outage" },
				{ ok = false, class = "made-up" },
				{ ok = false },
				owned, -- no data
				{ ok = true, data = {}, sessionLoadCount = 1 }, -- owner unknown
				{ ok = true, data = {}, ownerMatches = true }, -- load count unknown
			}
			for i, shape in ipairs(shapes) do
				session.faults = { shape }
				local result = journal.applyAtomic(op(s, 1, 0))
				expectReject(result, "read-failed", "shape " .. i)
				expect(result.detail, if i == 2 then "outage" else "retryable", "class " .. i)
				session.faults = { shape }
				expect(journal.applyReceipt(receiptArgs("r")), "rejected", "receipt " .. i)
			end
			expect(snapshot(session.live), before, "unchanged")
			expect(session.requests, 0, "no save")
			assert(journal.applyAtomic(op(s, 1, 0)).ok, "a failure does not fence")
		end,
	},
	{
		name = "TX-22 (fake-level) [spec 4.5] FM-10 FM-11 INV-11 steal: displaced session is fenced by the pre-decision read, writes nothing, stays fenced; the new owner decides",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "accepted before the steal")
			local thief, thiefJournal = opened(s, store)
			-- The displaced server has not noticed anything locally.
			assert(session.active, "still active locally")
			local before = snapshot(session.live)
			expectReject(journal.applyAtomic(op(s, 1, 1)), "fenced", "op")
			expect(snapshot(session.live), before, "nothing applied when fenced")
			expect(session.requests, 1, "no further save")
			assert(land(store, session) == false, "the displaced save edits nothing")
			-- Latch: even if a later read looked fine again, the journal never acts again.
			store.owner, store.count = session, session.epoch
			local reads = session.reads
			expectReject(journal.applyAtomic(op(s, 1, 1)), "fenced", "latched op")
			local result, reason = journal.applyReceipt(receiptArgs("r2"))
			assert(result == "rejected" and reason == "fenced", "latched receipt")
			expect(status(journal, { purchaseKey = "r1" }), "fenced", "latched confirm")
			assert(journal.readForReconcile().fresh == false, "latched reconcile read")
			expect(session.reads, reads, "no more reads")
			expect(session.requests, 1, "no more saves")
			store.owner, store.count = thief, thief.epoch
			expect(thiefJournal.applyReceipt(receiptArgs("r1")), "unknown", "new owner starts from scratch")
			land(store, thief)
			expect(thiefJournal.applyReceipt(receiptArgs("r1")), "duplicate", "confirmed")
			expect(potions(store.data), 1, "one grant")
		end,
	},
	{
		name = "TJ-gate [spec 4.5] every condition is checked again after the read yield; no commit when it changed",
		run = function(s)
			local changes: { [string]: (any) -> () } = {
				["not-ready"] = function(session)
					session.state = "Failed"
				end,
				["cannot-save"] = function(session)
					session.saveAllowed = false
				end,
				["fenced"] = function(session)
					session.active = false
				end,
				["section-absent"] = function(session)
					session.live = { Value = { revision = 0, counts = {} } }
				end,
				["section-invalid"] = function(session)
					session.live.Tx.applied = { 1 }
				end,
				["malformed-data"] = function(session)
					session.live = nil
				end,
			}
			for reason, change in pairs(changes) do
				local session, journal = opened(s, newStore())
				session.afterRead = function()
					change(session)
				end
				expectReject(journal.applyAtomic(op(s, 1, 0)), reason, "op")
				local result = journal.applyReceipt(receiptArgs("r"))
				expect(result, "rejected", "receipt " .. reason)
				expect(session.requests, 0, "no save after " .. reason)
				if session.live then
					assert(session.live.Value.revision == 0, "value unchanged after " .. reason)
				end
			end
			-- The epoch moves during the yield, although the read still showed the old session.
			local session, journal = opened(s, newStore())
			session.afterRead = function()
				session.epoch += 1
			end
			expectReject(journal.applyAtomic(op(s, 1, 0)), "fenced", "epoch")
			session.afterRead = nil
			session.epoch -= 1
			expectReject(journal.applyAtomic(op(s, 1, 0)), "fenced", "epoch latch")
			expect(session.requests, 0, "no save")
		end,
	},
	{
		name = "TJ-gate a fence seen by one operation stops another one that is already past its read",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			session.yields = true
			local slow = coroutine.create(function(): any
				return journal.applyAtomic(op(s, 1, 0))
			end)
			coroutine.resume(slow) -- its read saw the session as held
			session.yields = false
			open(store) -- steal
			expect(status(journal, { purchaseKey = "none" }), "fenced", "second reader notices")
			local _, result = coroutine.resume(slow)
			expectReject(result, "fenced", "slow op")
			assert(session.live.Value.revision == 0 and session.requests == 0, "nothing applied")
		end,
	},
	{
		name = "TJ-gate no yield between gate and swap: the read is the only suspension point; section and value swap before the save request",
		run = function(s)
			local session, journal = opened(s, newStore())
			session.yields = true
			local seen
			session.onRequest = function()
				seen = { #session.live.Tx.applied, session.live.Value.counts.wood }
			end
			local thread = coroutine.create(function(): any
				return journal.applyAtomic(op(s, 3, 0))
			end)
			local _, tag = coroutine.resume(thread)
			assert(tag == "read" and coroutine.status(thread) == "suspended", "suspended in the read")
			assert(session.live.Value.revision == 0 and session.requests == 0, "nothing changed yet")
			local _, result = coroutine.resume(thread)
			expect(coroutine.status(thread), "dead", "finished without another yield")
			assert(result.ok and seen[1] == 1 and seen[2] == 3, "both swapped before the request")
		end,
	},
	{
		name = "TJ-session [spec 6.4] released session: confirm and operations are fenced; the next session finds the landed record",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "accepted")
			release(store, session)
			expect(status(journal, { purchaseKey = "r1" }), "fenced", "owner no longer matches")
			expect(journal.applyReceipt(receiptArgs("r2")), "rejected", "no new work")
			local _, nextJournal = opened(s, store)
			expect(nextJournal.applyReceipt(receiptArgs("r1")), "duplicate", "recorded")
			expect(potions(store.data), 1, "one grant")
		end,
	},
	{
		name = "TJ-session same-server rejoin (epoch + 1): the old journal is fenced, its late save edits nothing",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "accepted")
			local again, nextJournal = opened(s, store)
			expect(again.epoch, session.epoch + 1, "epoch")
			-- Same server and same owner tag: only the load count tells the sessions apart.
			session.faults = {
				{
					ok = true,
					data = deepCopy(store.data),
					sessionLoadCount = again.epoch,
					ownerMatches = true,
				},
			}
			expect(status(journal, { purchaseKey = "r1" }), "fenced", "load count moved")
			assert(land(store, session) == false, "late save refused")
			expect(nextJournal.applyReceipt(receiptArgs("r1")), "unknown", "granted in the new session")
			land(store, again)
			expect(nextJournal.applyReceipt(receiptArgs("r1")), "duplicate", "confirmed")
			expect(potions(store.data), 1, "one grant")
		end,
	},
	{
		name = "TJ-crash [spec 6.4 (a)(b)] before landing: nothing durable, processed from scratch; after landing: duplicate; one grant each",
		run = function(s)
			for _, landed in ipairs({ false, true }) do
				local store = newStore()
				local session, journal = opened(s, store)
				local args = op(s, 2, 0)
				assert(journal.applyAtomic(args).ok, "op")
				expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "receipt")
				if landed then
					land(store, session)
				end
				-- Crash: the session object is dropped, the next server loads the stored value.
				local nextSession, nextJournal = opened(s, store)
				local want = if landed then "duplicate" else "unknown"
				expect(nextJournal.applyReceipt(receiptArgs("r1")), want, "redelivery")
				if not landed then
					land(store, nextSession)
					expect(nextJournal.applyReceipt(receiptArgs("r1")), "duplicate", "after landing")
				end
				expect(potions(store.data), 1, "one grant")
				expect(store.data.Value.counts.wood, if landed then 2 else nil, "op with its record")
				local opStatus = status(nextJournal, { opKey = args.txId .. ":p1:apply" })
				expect(opStatus, if landed then "confirmed" else "not-yet", "op record")
			end
		end,
	},
	{
		name = "TX-23 (fake-level) [spec 4.5] FM-20 INV-02 stale read: never confirms, never grants twice; a later uncached read decides",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			local stale = {
				ok = true,
				data = deepCopy(store.data),
				sessionLoadCount = store.count,
				ownerMatches = true,
			}
			expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "accepted")
			land(store, session)
			session.faults = { stale, stale }
			expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "stale read does not confirm")
			expect(potions(session.live), 1, "and does not grant again")
			expect(journal.applyReceipt(receiptArgs("r1")), "duplicate", "uncached read decides")
			-- A stale pre-decision read hides a steal: accepted locally, nothing lands, never confirmed.
			open(store)
			session.faults = { stale }
			expect(journal.applyReceipt(receiptArgs("r2")), "unknown", "local acceptance only")
			while session.queued > 0 do
				assert(land(store, session) == false, "fenced save")
			end
			expect(status(journal, { purchaseKey = "r2" }), "fenced", "confirm")
			expect(potions(store.data), 1, "store unchanged")
		end,
	},
	{
		name = "TJ-confirm [spec 4.2] IN_DOUBT is resolved only by an uncached read; a failure is unknown, never not-yet, and asks for no save",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			local args = op(s, 1, 0)
			local key = { opKey = journal.applyAtomic(args).opKey }
			local failures: { any } = {
				"throw",
				{ ok = false, class = "shutdown" },
				{ ok = true, data = { Tx = 5 }, sessionLoadCount = 1, ownerMatches = true },
			}
			for i, failure in ipairs(failures) do
				session.faults = { failure }
				local got, detail = journal.confirm(key)
				expect(got, "unknown", "failure " .. i)
				assert(detail.saveRequested == false and detail.reason ~= nil, "no save, a reason")
			end
			expect(session.requests, 1, "only the first save")
			expect(status(journal, key), "not-yet", "live data never confirms")
			land(store, session)
			expect(status(journal, key), "confirmed", "read shows the record")
			for _, bad in ipairs({ {}, { opKey = 1 }, { opKey = "a", purchaseKey = "b" } } :: { any }) do
				expect(status(journal, bad), "unknown", "bad key")
			end
			expect(status(journal, nil), "unknown", "nil key")
		end,
	},
	{
		name = "TJ-confirm [spec 6.2] not-yet saves again only after the gate and only while the live section holds the key",
		run = function(s)
			local changes: { (any) -> () } = {
				function(session)
					session.state = "Failed"
				end,
				function(session)
					session.saveAllowed = false
				end,
				function(session)
					session.active = false
				end,
				function(session)
					session.epoch += 1
				end,
				function(session)
					session.live.Tx.receipts = {}
				end,
				function(session)
					session.live.Tx = nil
				end,
			}
			for i, change in ipairs(changes) do
				local session, journal = opened(s, newStore())
				journal.applyReceipt(receiptArgs("r1"))
				lose(session)
				session.afterRead = function()
					change(session)
				end
				local got, detail = journal.confirm({ purchaseKey = "r1" })
				expect(got, if i == 3 or i == 4 then "fenced" else "not-yet", "status " .. i)
				expect(detail.saveRequested, false, "flag " .. i)
				expect(session.requests, 1, "no second save " .. i)
			end
			local session, journal = opened(s, newStore())
			journal.applyReceipt(receiptArgs("r1"))
			lose(session)
			local before = snapshot(session.live)
			local got, detail = journal.confirm({ purchaseKey = "r1" })
			assert(got == "not-yet" and detail.saveRequested, "saved again")
			expect(snapshot(session.live), before, "held state unchanged")
		end,
	},
	{
		name = "TJ-confirm [spec 4.5] a key recorded under a foreign owner is fenced, not confirmed",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			local args = op(s, 1, 0)
			local key = { opKey = journal.applyAtomic(args).opKey }
			land(store, session)
			open(store)
			assert(s.core.isRecorded(store.data.Tx, key.opKey), "stored")
			expect(status(journal, key), "fenced", "foreign owner")
		end,
	},
	{
		name = "TJ-overwrite [spec 4.5] a view-mode overwrite clears the session and the records: the live journal is fenced, nothing is confirmed",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			journal.applyReceipt(receiptArgs("r1"))
			land(store, session)
			store.data = { Value = { revision = 0, counts = {} } }
			store.owner = nil
			expect(status(journal, { purchaseKey = "r1" }), "fenced", "confirm")
			expectReject(journal.applyAtomic(op(s, 1, 1)), "fenced", "op")
			expect(session.requests, 1, "no save")
		end,
	},
	{
		name = "TJ-reentrant requestSave runs another operation synchronously: both applied once",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			local inner, same
			session.onRequest = function()
				session.onRequest = nil
				inner = journal.applyAtomic(op(s, 2, 1))
				same = journal.applyReceipt(receiptArgs("r1"))
			end
			expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "outer")
			assert(inner.ok and inner.state == "accepted", "inner sees the swapped state")
			expect(same, "unknown", "the same receipt inside is a replay")
			land(store, session)
			assert(potions(store.data) == 1 and store.data.Value.counts.wood == 2, "one effect each")
			expect(#store.data.Tx.applied, 1, "one op record")
			expect(#store.data.Tx.receipts, 1, "one receipt record")
		end,
	},
	{
		name = "TJ-interleave another operation during the confirm yield and two deliveries of one receipt at once: no lost update, one grant",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			session.yields = true
			local results = {}
			local function deliver(slot: number): thread
				return coroutine.create(function()
					results[slot] = journal.applyReceipt(receiptArgs("r1"))
				end)
			end
			local a, b = deliver(1), deliver(2)
			coroutine.resume(a) -- a: pre-decision read
			coroutine.resume(b) -- b: pre-decision read, before a applied
			coroutine.resume(a) -- a: applies, then suspends in its confirm read
			expect(potions(session.live), 1, "a applied")
			session.yields = false
			local other = journal.applyAtomic(op(s, 4, 1))
			assert(other.ok, "op during the confirm yield")
			session.yields = true
			coroutine.resume(b) -- b: replay, suspends in its confirm read
			land(store, session)
			coroutine.resume(a)
			coroutine.resume(b)
			expect(results[1], "unknown", "a's read was taken before the landing")
			expect(results[2], "unknown", "b's read was taken before the landing")
			session.yields = false
			expect(journal.applyReceipt(receiptArgs("r1")), "duplicate", "later")
			assert(potions(store.data) == 1 and store.data.Value.counts.wood == 4, "both effects, once")
		end,
	},
	{
		name = "TJ-live data() replaced between operations: an absent section or a rolled-back one rejects, no double apply, no recreation",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			local older = deepCopy(session.live) -- valid section, without the receipt
			journal.applyReceipt(receiptArgs("r1"))
			land(store, session)
			session.live = { Value = { revision = 0, counts = {} } }
			local result, reason = journal.applyReceipt(receiptArgs("r1"))
			assert(result == "rejected" and reason == "section-absent", "absent section")
			expectReject(journal.applyAtomic(op(s, 1, 0)), "section-absent", "op")
			expectReject(journal.bind(), "already-bound", "second bind")
			assert(session.live.Tx == nil and potions(session.live) == 0, "nothing recreated or applied")
			session.live = older
			local behind, why = journal.applyReceipt(receiptArgs("r1"))
			assert(behind == "rejected" and why == "live-behind-store", "durable but not live")
			expect(potions(session.live), 0, "not granted again")
			expect(session.requests, 1, "no save of a replaced table")
		end,
	},
	{
		name = "TJ-behind rolled-back live data and a DIFFERENT purchase or operation: rejected, the durable receipt survives, no fence",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			local older = deepCopy(session.live)
			journal.applyReceipt(receiptArgs("r1"))
			land(store, session)
			local newer = session.live
			session.live = older
			expectReceiptReject(journal, "r2", "live-behind-store", "other purchase")
			expectReject(journal.applyAtomic(op(s, 1, 0)), "live-behind-store", "op")
			assert(potions(older) == 0 and #older.Tx.receipts == 0, "nothing applied")
			expect(session.requests, 1, "no save of the older table")
			session.live = newer
			expect(journal.applyReceipt(receiptArgs("r2")), "unknown", "not fenced")
			land(store, session)
			assert(#store.data.Tx.receipts == 2 and potions(store.data) == 2, "both durable")
		end,
	},
	{
		name = "TJ-behind each rule alone: revision, applied, pending and receipt key missing in live reject new writes and repeated saves",
		run = function(s)
			local changes: { [string]: (any) -> () } = {
				revision = function(live)
					live.Value.revision = 1
				end,
				applied = function(live)
					live.Tx.applied = {}
				end,
				pending = function(live)
					live.Tx.pending = {}
				end,
				receipts = function(live)
					live.Tx.receipts = {}
				end,
			}
			for name, change in pairs(changes) do
				local store = newStore()
				local session, journal = opened(s, store)
				assert(journal.applyAtomic(op(s, 1, 0)).ok, "op")
				reserved(s, store, session, journal)
				expect(store.data.Value.revision, 3, "stored revision")
				-- An accepted but unsaved receipt: its re-save must be refused as well.
				expect(journal.applyReceipt(receiptArgs("own")), "unknown", "own")
				lose(session)
				local own = session.live.Tx.receipts[2]
				change(session.live)
				if name == "receipts" then
					session.live.Tx.receipts = { own }
				end
				local before, requests = snapshot(session.live), session.requests
				expectReceiptReject(journal, "new", "live-behind-store", name)
				local got, detail = journal.confirm({ purchaseKey = "own" })
				assert(got == "not-yet" and detail.reason == "live-behind-store", "confirm " .. name)
				expect(detail.saveRequested, false, "flag " .. name)
				expect(session.requests, requests, "no save " .. name)
				expect(snapshot(session.live), before, "unchanged " .. name)
			end
		end,
	},
	{
		name = "TJ-behind a stored receipt past its retention, pruned in live by another purchase and redelivered before the save lands: no second grant",
		run = function(s)
			local now = T0
			local store = newStore()
			local session, journal = opened(s, store, {
				clock = function(): number
					return now
				end,
			})
			journal.applyReceipt(receiptArgs("P"))
			land(store, session)
			now += s.core.DEFAULTS.receiptRetentionSeconds + 1
			expect(journal.applyReceipt(receiptArgs("Q")), "unknown", "Q")
			assert(not s.core.hasReceipt(session.live.Tx, "P"), "P pruned in live")
			assert(s.core.hasReceipt(store.data.Tx, "P"), "P still stored")
			expectReceiptReject(journal, "P", "live-behind-store", "redelivery")
			expect(potions(session.live), 2, "one grant each")
		end,
	},
	{
		name = "TJ-behind no false reject: unsaved writes plus pruned applied and receipt records in live; new purchase and repeated save accepted",
		run = function(s)
			local now = T0
			local store = newStore()
			local session, journal = opened(s, store, {
				clock = function(): number
					return now
				end,
			})
			assert(journal.applyAtomic(op(s, 1, 0)).ok, "old op")
			journal.applyReceipt(receiptArgs("P"))
			land(store, session)
			now += s.core.DEFAULTS.receiptRetentionSeconds + 1
			session.live.Tx = s.core.compact(session.live.Tx, now).section
			assert(#session.live.Tx.applied == 0 and #session.live.Tx.receipts == 0, "pruned in live")
			assert(#store.data.Tx.applied == 1 and #store.data.Tx.receipts == 1, "still stored")
			expect(journal.applyReceipt(receiptArgs("Q")), "unknown", "Q accepted")
			expect(journal.applyReceipt(receiptArgs("R")), "unknown", "R accepted over unsaved Q")
			local got, detail = journal.confirm({ purchaseKey = "Q" })
			assert(got == "not-yet" and detail.saveRequested, "saved again")
			land(store, session)
			expect(journal.applyReceipt(receiptArgs("Q")), "duplicate", "durable")
			expect(potions(store.data), 3, "three grants")
		end,
	},
	{
		name = "TJ-behind a stored pending entry settled in live counts as present",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			local txId, terms = reserved(s, store, session, journal)
			local settled = s.core.resolvePending(session.live.Tx, session.live.Value, {
				txId = txId,
				participantKey = "p1",
				decision = "release",
				terms = terms,
				epoch = session.epoch,
				heldEpoch = session.epoch,
				now = T0,
			})
			assert(settled.ok, "settled")
			session.live.Tx, session.live.Value = settled.section, settled.value
			assert(#store.data.Tx.pending == 1 and #session.live.Tx.pending == 0, "stored pending only")
			expect(journal.applyReceipt(receiptArgs("r2")), "unknown", "accepted")
			land(store, session)
			expect(journal.applyReceipt(receiptArgs("r2")), "duplicate", "durable")
		end,
	},
	{
		name = "TJ-behind stored data that cannot be compared rejects: invalid section, malformed value, an error in the comparison; an absent value sets no bound",
		run = function(s)
			local failing = false
			local core = setmetatable({
				compact = function(...): any
					if failing then
						error("compact failed")
					end
					return s.core.compact(...)
				end,
			}, { __index = s.core })
			local store = newStore()
			local session, journal = opened(s, store, { core = core })
			journal.applyReceipt(receiptArgs("r1"))
			land(store, session)
			local good, before = store.data, snapshot(session.live)
			local function stored(change: (any) -> ())
				store.data = deepCopy(good)
				change(store.data)
			end
			stored(function(data)
				data.Tx.receipts[1].extra = true
			end)
			expectReceiptReject(journal, "r2", "stored-section-invalid", "unknown field")
			stored(function(data)
				data.Tx = 5
			end)
			expectReject(journal.applyAtomic(op(s, 1, 1)), "stored-section-invalid", "not a table")
			for _, value in ipairs({ 5, {}, { revision = "1" }, { revision = 0 / 0 } } :: { any }) do
				stored(function(data)
					data.Value = value
				end)
				expectReceiptReject(journal, "r2", "stored-value-malformed", "value")
			end
			store.data = good
			failing = true
			expectReceiptReject(journal, "r2", "store-check-failed", "error")
			failing = false
			expect(snapshot(session.live), before, "unchanged")
			expect(session.requests, 1, "no save")
			stored(function(data)
				data.Value = nil
			end)
			expect(journal.applyReceipt(receiptArgs("r2")), "unknown", "absent value, not fenced")
		end,
	},
	{
		name = "TJ-concurrent a yielding config.hash: a commit or a replaced table, section or value meanwhile is not erased; a lost session fences",
		run = function(s)
			local yielding = false
			local made = s.core.makeConfig({
				hash = function(text: string): string
					if yielding then
						yielding = false
						coroutine.yield("hash")
					end
					return s.core.defaultHash(text)
				end,
			})
			assert(made.ok, "config")
			local changes: { [string]: (any, any) -> () } = {
				commit = function(_session, journal)
					expect(journal.applyReceipt(receiptArgs("r1")), "unknown", "concurrent receipt")
				end,
				table = function(session)
					session.live = table.clone(session.live)
				end,
				section = function(session)
					session.live.Tx = deepCopy(session.live.Tx)
				end,
				value = function(session)
					session.live.Value = deepCopy(session.live.Value)
				end,
				revision = function(session)
					session.live.Value.revision += 1
				end,
				fenced = function(session)
					session.active = false
				end,
			}
			for name, change in pairs(changes) do
				local store = newStore()
				local session, journal = opened(s, store, { config = made.config })
				yielding = true
				local slow = coroutine.create(function(): any
					return journal.applyAtomic(op(s, 1, 0))
				end)
				local _, tag = coroutine.resume(slow)
				expect(tag, "hash", "suspended in the hash")
				change(session, journal)
				local before, requests = snapshot(session.live), session.requests
				local _, result = coroutine.resume(slow)
				expectReject(result, if name == "fenced" then "fenced" else "concurrent-change", name)
				expect(snapshot(session.live), before, "nothing swapped: " .. name)
				expect(session.requests, requests, "no save: " .. name)
				if name == "commit" then
					land(store, session)
					expect(journal.applyReceipt(receiptArgs("r1")), "duplicate", "commit kept")
					expect(potions(store.data), 1, "one grant")
				end
			end
		end,
	},
	{
		name = "TJ-read a read result that raises when it is looked at is a failed read in every operation",
		run = function(s)
			local raising = setmetatable({}, {
				__index = function(): any
					error("raised")
				end,
			})
			local session, journal = opened(s, newStore())
			journal.applyReceipt(receiptArgs("r1"))
			local before = snapshot(session.live)
			local section = s.core.newSection()
			section.receipts = raising
			for i, result in
				ipairs({
					raising,
					{ ok = true, data = raising, sessionLoadCount = 1, ownerMatches = true },
					{ ok = true, data = { Tx = raising }, sessionLoadCount = 1, ownerMatches = true },
					{ ok = true, data = { Tx = section }, sessionLoadCount = 1, ownerMatches = true },
					{ ok = true, data = { Value = raising }, sessionLoadCount = 1, ownerMatches = true },
				} :: { any })
			do
				session.faults = { result, result, result, result }
				expectReject(journal.applyAtomic(op(s, 1, 1)), "read-failed", "op " .. i)
				expectReceiptReject(journal, "r2", "read-failed", "receipt " .. i)
				local got, detail = journal.confirm({ purchaseKey = "r1" })
				assert(got == "unknown" and detail.reason == "read-failed", "confirm " .. i)
				local read = journal.readForReconcile()
				assert(read.fresh == false and read.failure.class == "retryable", "reconcile " .. i)
			end
			expect(snapshot(session.live), before, "unchanged")
			expect(session.requests, 1, "no save")
			expect(status(journal, { purchaseKey = "r1" }), "not-yet", "not fenced")
		end,
	},
	{
		name = "TJ-reconcile [spec 6.2, 7.2] readForReconcile feeds the planner: fresh only from a successful uncached read of the held session",
		run = function(s)
			local store = newStore()
			local session, journal = opened(s, store)
			expect(journal.readForReconcile().section, nil, "absent section is passed on, not invented")
			journal.applyAtomic(op(s, 1, 0))
			land(store, session) -- a stored section exists now
			journal.applyReceipt(receiptArgs("r1"))
			lose(session)
			local function plan(): any
				return s.reconciler.plan(s.core, {
					now = T0,
					rng = function(_n: number): number
						return 1
					end,
					epoch = session.epoch,
					heldEpoch = session.epoch,
					read = journal.readForReconcile(),
					descriptors = {
						{
							kind = "b",
							purchaseKey = "r1",
							state = "IN_DOUBT",
							heldValue = session.live.Tx,
						},
					},
				}, nil)
			end
			local lost = plan()
			assert(lost.ok and lost.statuses[1].status == "not-recorded", "fresh read proves absence")
			session.faults = { { ok = false, class = "outage" } }
			local read = journal.readForReconcile()
			assert(read.fresh == false and read.ok == false and read.section == nil, "failure is not fresh")
			expect(read.failure.class, "outage", "class")
			session.faults = { "throw" }
			expect(plan().statuses[1].status, "unknown", "failed read decides nothing")
			expect(status(journal, { purchaseKey = "r1" }), "not-yet", "re-save")
			land(store, session)
			expect(plan().statuses[1].status, "confirmed", "resolved by the read")
			open(store)
			read = journal.readForReconcile()
			assert(read.fresh == false and read.failure.class == "non-retryable", "fenced")
		end,
	},
}

return cases
