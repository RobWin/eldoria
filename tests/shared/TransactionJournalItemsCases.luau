--!strict
-- Tests for the optional items mode of src/server/TransactionJournal.luau (issue #12; NOT wired). The
-- real TransactionCore and the real item ledger with its real rules run against the FAKE session store
-- of TransactionTestHelpers; the real TransactionReconciler plans on the journal's reads. FAKE-LEVEL
-- evidence only.
-- Subject: { journal, core, reconciler, IL, GridInventory, EquipmentCore, ItemRules, getItem }.
type Case = { name: string, run: (any) -> () }

local Helpers = require("./TransactionTestHelpers")

local T0 = 1800000000
local deepCopy = Helpers.deepCopy
local snapshot = Helpers.snapshot
local open = Helpers.open
local land = Helpers.land

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "TJ-items " .. name, run = run })
end

local function expect(got: any, want: any, label: string)
	if got ~= want then
		error(label .. ": expected " .. tostring(want) .. ", got " .. tostring(got), 2)
	end
end

local function grant(id: string, quantity: number, x: number): any
	return {
		op = "grant",
		instanceId = id,
		itemId = "Wood",
		quantity = quantity,
		secured = false,
		location = "carried",
		x = x,
		y = 1,
	}
end

local function realRules(s: any): any
	return s.IL.makeRules({
		gridInventory = s.GridInventory,
		equipmentCore = s.EquipmentCore,
		itemRules = s.ItemRules,
		defs = s.getItem,
		containers = { carried = { width = 10, height = 6, requirePlaced = true }, stash = {} },
	})
end

-- The adapter over the real ledger. `calls` counts applies; `override` replaces one apply.
local function adapter(s: any): any
	local rules = realRules(s)
	local a: any = { calls = 0, override = nil }
	a.items = {
		counts = function(record: any): any
			return (s.IL.counts(record))
		end,
		apply = function(record: any, batch: any): any
			a.calls += 1
			local real = function(): any
				return s.IL.apply(record, batch, rules)
			end
			if a.override then
				return a.override(record, batch, real)
			end
			return real()
		end,
	}
	return a
end

-- 3 Wood in the record, revision 1.
local function startRecord(s: any): any
	local made = s.IL.apply(s.IL.new(), { grant("start", 3, 1) }, realRules(s))
	assert(made.ok, "start record")
	return made.record
end

local function journalFor(s: any, session: any, a: any?, config: any?): any
	return s.journal.new({
		core = s.core,
		config = config,
		port = session.port,
		items = if a then a.items else nil,
		clock = function(): number
			return T0
		end,
	})
end

local function newStore(s: any): any
	return { count = 0, owner = nil, data = { Tx = s.core.newSection(), Items = startRecord(s) } }
end

local function opened(s: any, config: any?): (any, any, any, any)
	local store = newStore(s)
	local session = open(store)
	local a = adapter(s)
	local journal = journalFor(s, session, a, config)
	local bound = journal.bind()
	assert(bound.ok and bound.created == false, "bind: " .. tostring(bound.reason))
	return store, session, journal, a
end

local txCounter = 0
local function op(s: any, amount: number, revision: number, batch: any): any
	local made = s.core.generateTxId(T0, function(n: number): number
		txCounter += 1
		return 1 + (txCounter * 7919 + math.floor(txCounter / 32)) % n
	end)
	assert(made.ok, "txId")
	return {
		txId = made.txId,
		participantKey = "p1",
		expectedRevision = revision,
		batch = batch,
		terms = {
			SchemaVersion = 1,
			kind = "a",
			createdAt = T0,
			participants = { p1 = { role = "mint-target", deltas = { Wood = amount } } },
			mint = { authority = "quest", amounts = { Wood = amount } },
		},
	}
end

local function receiptArgs(id: string, batch: any): any
	return { purchaseKey = id, grant = { Wood = 2 }, batch = batch }
end

local function wood(s: any, record: any): number
	return s.IL.counts(record).Wood or 0
end

-- A valid section with one pending reservation.
local function pendingSection(s: any): any
	local txId = op(s, 1, 0, nil).txId
	local made = s.core.reserve(s.core.newSection(), s.core.newValue({ Wood = 3 }, 1), {
		txId = txId,
		participantKey = "p1",
		terms = {
			SchemaVersion = 1,
			kind = "d",
			createdAt = T0,
			deadline = T0 + 600,
			participants = {
				p1 = { role = "debit", deltas = { Wood = -1 } },
				p2 = { role = "credit", deltas = { Wood = 1 } },
			},
		},
		epoch = 1,
		heldEpoch = 1,
		now = T0,
	})
	assert(made.ok, "reserve: " .. tostring(made.reason))
	return made.section
end

-- Both operations refuse with `reason`; live data and the save count stay as they were.
local function bothReject(s: any, session: any, journal: any, reason: string, label: string)
	local before, requests = snapshot(session.live), session.requests
	local result = journal.applyAtomic(op(s, 2, 1, { grant("n1", 2, 2) }))
	expect(result.ok, false, label .. " apply")
	expect(result.reason, reason, label .. " apply reason")
	local got, why = journal.applyReceipt(receiptArgs("r-" .. label, { grant("n2", 2, 3) }))
	expect(got, "rejected", label .. " receipt")
	expect(why, reason, label .. " receipt reason")
	expect(snapshot(session.live), before, label .. " unchanged")
	expect(session.requests, requests, label .. " no save")
end

add("applyAtomic and applyReceipt swap Items and Tx together; no Value is ever stored", function(s)
	local store, session, journal = opened(s)
	local old = session.live.Items
	local result = journal.applyAtomic(op(s, 2, 1, { grant("a", 2, 2) }))
	assert(result.ok and result.state == "accepted", tostring(result.reason))
	expect(wood(s, session.live.Items), 5, "wood")
	expect(session.live.Items.revision, 2, "revision")
	expect(#old.entries, 1, "old record not edited")
	expect(#session.live.Tx.applied, 1, "op record")
	expect(session.live.Value, nil, "no value")
	assert(land(store, session), "landed")
	expect((journal.confirm({ opKey = result.opKey })), "confirmed", "confirm")

	expect(journal.applyReceipt(receiptArgs("r1", { grant("b", 2, 3) })), "unknown", "first delivery")
	expect(wood(s, session.live.Items), 7, "wood after receipt")
	expect(session.live.Items.revision, 3, "revision after receipt")
	expect(#session.live.Tx.receipts, 1, "receipt record")
	expect(session.live.Value, nil, "no value")
	assert(land(store, session), "landed")
	expect(journal.applyReceipt(receiptArgs("r1", nil)), "duplicate", "redelivery")
end)

add("a batch whose counts or revision differ from the core result is rejected unchanged", function(s)
	local _, session, journal, a = opened(s)
	local before = snapshot(session.live)
	local batches: { [string]: any } = {
		less = { grant("a", 1, 2) },
		more = { grant("a", 4, 2) },
		extra = { grant("a", 2, 2), { op = "consume", instanceId = "start", quantity = 1 } },
	}
	for label, batch in batches do
		expect(journal.applyAtomic(op(s, 2, 1, batch)).reason, "items-mismatch", label)
		local got, why = journal.applyReceipt(receiptArgs(label, batch))
		expect(got, "rejected", label)
		expect(why, "items-mismatch", label)
	end
	a.override = function(_record: any, _batch: any, real: () -> any): any
		local result = real()
		result.record.revision += 1
		return result
	end
	expect(journal.applyAtomic(op(s, 2, 1, { grant("a", 2, 2) })).reason, "items-mismatch", "revision")
	a.override = nil
	local refused = journal.applyAtomic(op(s, 2, 1, { grant("start", 2, 2) }))
	expect(refused.reason, "items-refused", "ledger refusal")
	expect(refused.detail, "duplicate-id", "ledger code")
	expect(snapshot(session.live), before, "unchanged")
	expect(session.requests, 0, "no save")
end)

add("a replay never reaches the adapter and does not need a batch", function(s)
	local store, session, journal, a = opened(s)
	local args = op(s, 2, 1, { grant("a", 2, 2) })
	assert(journal.applyAtomic(args).ok, "first")
	expect(journal.applyReceipt(receiptArgs("r1", { grant("b", 2, 3) })), "unknown", "receipt")
	local before = snapshot(session.live)
	expect(a.calls, 2, "two applies")
	for _, batch in { args.batch, { "junk" }, false } :: { any } do
		args.batch = batch or nil
		local again = journal.applyAtomic(args)
		assert(again.ok and again.replayed, tostring(again.reason))
		expect(journal.applyReceipt(receiptArgs("r1", batch or nil)), "unknown", "not landed")
	end
	while session.queued > 0 do
		assert(land(store, session), "landed")
	end
	expect(journal.applyReceipt(receiptArgs("r1", nil)), "duplicate", "retried receipt")
	expect(a.calls, 2, "never applied again")
	expect(snapshot(session.live), before, "unchanged")
end)

add("a missing batch is rejected for a new operation; a batch without items is rejected", function(s)
	local _, session, journal, a = opened(s)
	local before = snapshot(session.live)
	expect(journal.applyAtomic(op(s, 2, 1, nil)).reason, "missing-batch", "apply")
	local got, why = journal.applyReceipt(receiptArgs("r1", nil))
	expect(got, "rejected", "receipt")
	expect(why, "missing-batch", "receipt reason")
	expect(a.calls, 0, "adapter not asked")
	expect(snapshot(session.live), before, "unchanged")

	local plain = Helpers.newStore({ Wood = 3 })
	local other = open(plain)
	local without = journalFor(s, other, nil)
	assert(without.bind().ok, "bind without items")
	local untouched = snapshot(other.live)
	expect(without.applyAtomic(op(s, 2, 0, {})).reason, "unexpected-batch", "apply without items")
	local r, reason = without.applyReceipt(receiptArgs("r1", {}))
	expect(r, "rejected", "receipt without items")
	expect(reason, "unexpected-batch", "reason")
	expect(snapshot(other.live), untouched, "unchanged")
end)

add("bind rejects an absent Tx, a live Value, malformed Items and reservations", function(s)
	local changes: { [string]: (any) -> () } = {
		["section-absent"] = function(live)
			live.Tx = nil
		end,
		["value-present"] = function(live)
			live.Value = { revision = 1, counts = { Wood = 3 } }
		end,
		["items-malformed"] = function(live)
			live.Items = nil
		end,
		["pending-reservations"] = function(live)
			live.Tx = pendingSection(s)
		end,
	}
	for reason, change in changes do
		local session = open(newStore(s))
		change(session.live)
		local before = snapshot(session.live)
		local journal = journalFor(s, session, adapter(s))
		expect(journal.bind().reason, reason, reason)
		expect(snapshot(session.live), before, reason .. " unchanged")
		expect(journal.applyAtomic(op(s, 2, 1, {})).reason, "not-bound", reason .. " op")
	end
end)

add("every apply and receipt rejects defective live data", function(s)
	local changes: { { any } } = {
		{
			"section-absent",
			function(live: any)
				live.Tx = nil
			end,
		},
		{
			"value-present",
			function(live: any)
				live.Value = { revision = 1, counts = { Wood = 3 } }
			end,
		},
		{
			"items-malformed",
			function(live: any)
				live.Items = nil
			end,
		},
		{
			"items-malformed",
			function(live: any)
				live.Items.entries[1].quantity = 0
			end,
		},
		{
			"pending-reservations",
			function(live: any)
				live.Tx = pendingSection(s)
			end,
		},
	}
	for i, change in changes do
		local _, session, journal = opened(s)
		change[2](session.live)
		bothReject(s, session, journal, change[1], change[1] .. i)
	end
end)

add("every apply and receipt rejects defective stored data", function(s)
	local changes: { { any } } = {
		{
			"stored-incomplete",
			function(data: any)
				data.Items = nil
			end,
		},
		{
			"stored-incomplete",
			function(data: any)
				data.Tx = nil
			end,
		},
		{
			"value-present",
			function(data: any)
				data.Value = { revision = 1, counts = {} }
			end,
		},
		{
			"stored-items-malformed",
			function(data: any)
				data.Items = "junk"
			end,
		},
		{
			"pending-reservations",
			function(data: any)
				data.Tx = pendingSection(s)
			end,
		},
	}
	for i, change in changes do
		local store, session, journal = opened(s)
		change[2](store.data)
		bothReject(s, session, journal, change[1], change[1] .. i)
	end
	local store, _, journal = opened(s)
	store.data = {}
	assert(journal.applyAtomic(op(s, 2, 1, { grant("a", 2, 2) })).ok, "nothing landed yet is fine")
end)

add("a higher stored Items revision is live-behind-store for apply, receipt and re-save", function(s)
	local store, session, journal = opened(s)
	store.data.Items.revision = 2
	bothReject(s, session, journal, "live-behind-store", "behind")

	local store2, session2, journal2 = opened(s)
	expect(journal2.applyReceipt(receiptArgs("r1", { grant("a", 2, 2) })), "unknown", "accepted")
	store2.data.Items.revision = 9
	local before, requests = snapshot(session2.live), session2.requests
	local status, detail = journal2.confirm({ purchaseKey = "r1" })
	expect(status, "not-yet", "status")
	expect(detail.reason, "live-behind-store", "reason")
	expect(detail.saveRequested, false, "flag")
	expect(session2.requests, requests, "no save")
	expect(snapshot(session2.live), before, "unchanged")
end)

add("confirm re-save refuses defective live data", function(s)
	local _, session, journal = opened(s)
	journal.applyReceipt(receiptArgs("r1", { grant("a", 2, 2) }))
	session.live.Value = { revision = 2, counts = {} }
	local requests = session.requests
	local status, detail = journal.confirm({ purchaseKey = "r1" })
	expect(status, "not-yet", "status")
	expect(detail.reason, "value-present", "reason")
	expect(session.requests, requests, "no save")
end)

add(
	"confirm answers unknown when stored Items are missing or malformed, though the key is stored",
	function(s)
		local changes: { { any } } = {
			{
				"stored-incomplete",
				function(data: any)
					data.Items = nil
				end,
			},
			{
				"stored-items-malformed",
				function(data: any)
					data.Items.entries = 7
				end,
			},
			{
				"value-present",
				function(data: any)
					data.Value = { revision = 2, counts = {} }
				end,
			},
		}
		for _, change in changes do
			local store, session, journal = opened(s)
			journal.applyReceipt(receiptArgs("r1", { grant("a", 2, 2) }))
			assert(land(store, session), "landed")
			change[2](store.data)
			local requests = session.requests
			local status, detail = journal.confirm({ purchaseKey = "r1" })
			expect(status, "unknown", change[1])
			expect(detail.reason, change[1], "reason")
			expect(journal.applyReceipt(receiptArgs("r1", nil)), "rejected", "redelivery not granted")
			expect(session.requests, requests, "no save")
		end
	end
)

add("an adapter that raises, answers nonsense or edits its input cannot change live data", function(s)
	local _, session, journal, a = opened(s)
	local before = snapshot(session.live)
	local function wreck(record: any)
		record.revision = 99
		record.entries[1].quantity = 1000
		table.clear(record.entries)
	end
	local overrides: { { any } } = {
		{
			"items-error",
			function(record: any)
				wreck(record)
				error("boom")
			end,
		},
		{
			"items-error",
			function()
				return nil
			end,
		},
		{
			"items-refused",
			function(record: any)
				wreck(record)
				return { ok = false, code = "no" }
			end,
		},
		{
			"items-mismatch",
			function(record: any)
				wreck(record)
				return { ok = true, record = record }
			end,
		},
	}
	for i, override in overrides do
		a.override = override[2]
		expect(journal.applyAtomic(op(s, 2, 1, {})).reason, override[1], "override " .. i)
		expect(snapshot(session.live), before, "unchanged " .. i)
	end
	expect(session.requests, 0, "no save")

	-- A good answer the adapter keeps a hold on is copied.
	local kept: any = nil
	a.override = function(_record: any, _batch: any, real: () -> any): any
		kept = real()
		return kept
	end
	assert(journal.applyAtomic(op(s, 2, 1, { grant("a", 2, 2) })).ok, "applied")
	table.clear(kept.record.entries)
	expect(wood(s, session.live.Items), 5, "held record is its own")
end)

add("late gate: a change of Items while the hash yields rejects and swaps nothing", function(s)
	local changes: { [string]: (any) -> () } = {
		replaced = function(live)
			live.Items = deepCopy(live.Items)
		end,
		value = function(live)
			live.Value = { revision = 1, counts = {} }
		end,
	}
	for label, change in changes do
		local armed = false
		local config = s.core.makeConfig({
			hash = function(text: string): string
				if armed then
					armed = false
					coroutine.yield("hash")
				end
				return s.core.defaultHash(text)
			end,
		})
		local _, session, journal = opened(s, config.config)
		local args = op(s, 2, 1, { grant("a", 2, 2) })
		armed = true
		local result: any = nil
		local thread = coroutine.create(function()
			result = journal.applyAtomic(args)
		end)
		local ok, marker = coroutine.resume(thread)
		assert(ok and marker == "hash", "yielded in the hash")
		change(session.live)
		local before = snapshot(session.live)
		assert(coroutine.resume(thread))
		expect(result.reason, "concurrent-change", label)
		expect(snapshot(session.live), before, label .. " unchanged")
		expect(session.requests, 0, label .. " no save")
	end
end)

add("late gate: a live Items revision that moves during the apply rejects", function(s)
	local _, session, journal, a = opened(s)
	a.override = function(_record: any, _batch: any, real: () -> any): any
		local result = real()
		session.live.Items.revision += 1
		return result
	end
	expect(journal.applyAtomic(op(s, 2, 1, { grant("a", 2, 2) })).reason, "concurrent-change", "reason")
	expect(wood(s, session.live.Items), 3, "not swapped")
	expect(#session.live.Tx.applied, 0, "no op record")
	expect(session.requests, 0, "no save")
end)

add("an accepted debit swaps the consumed Items and a sink op record together", function(s)
	local store, session, journal = opened(s)
	local args = op(s, 1, 1, { { op = "consume", instanceId = "start", quantity = 1 } })
	args.terms.participants = { p1 = { role = "debit", deltas = { Wood = -1 } } }
	args.terms.mint = nil
	args.terms.sink = { authority = "upgrade", amounts = { Wood = 1 } }
	local result = journal.applyAtomic(args)
	assert(result.ok and result.state == "accepted", tostring(result.reason))
	expect(wood(s, session.live.Items), 2, "wood")
	expect(session.live.Items.revision, 2, "revision")
	expect(#session.live.Tx.applied, 1, "op record")
	expect(session.live.Value, nil, "no value")
	assert(land(store, session), "landed")
	expect((journal.confirm({ opKey = result.opKey })), "confirmed", "confirm")
end)

-- A store whose live data holds receipt r1; `stored` decides whether the save of it landed.
local function withReceipt(s: any, stored: boolean): (any, any, any)
	local store, session, journal = opened(s)
	expect(journal.applyReceipt(receiptArgs("r1", { grant("a", 2, 2) })), "unknown", "accepted")
	if stored then
		assert(land(store, session), "landed")
	end
	return store, session, journal
end

-- The real reconciler on one read, for the in-doubt receipt r1.
local function planFor(s: any, session: any, read: any): any
	return s.reconciler.plan(s.core, {
		now = T0,
		rng = function(_n: number): number
			return 1
		end,
		epoch = session.epoch,
		heldEpoch = session.epoch,
		read = read,
		descriptors = {
			{ kind = "b", purchaseKey = "r1", state = "IN_DOUBT", heldValue = session.live.Tx },
		},
	}, nil)
end

local WRITES =
	{ ["apply-entry"] = true, ["release-entry"] = true, ["abort-entry"] = true, ["re-save-and-read"] = true }

-- Status "unknown", stuck for `reason`, no write action.
local function expectUndecided(planned: any, reason: string, label: string)
	expect(planned.ok, true, label .. " plan")
	expect(planned.statuses[1].status, "unknown", label .. " status")
	local stuck = false
	for _, action in planned.actions do
		assert(not WRITES[action.type], label .. " plans " .. action.type)
		if action.type == "mark-stuck" and action.report.reason == reason then
			stuck = true
		end
	end
	assert(stuck, label .. ": not stuck for " .. reason)
end

local function expectFailedClosed(s: any, label: string, change: (any) -> ())
	for _, stored in { true, false } do
		local name = label .. (if stored then " stored" else " not stored")
		local store, session, journal = withReceipt(s, stored)
		change(store.data)
		local before, requests = snapshot(session.live), session.requests
		local read = journal.readForReconcile()
		expect(read.fresh, false, name .. " fresh")
		expect(read.ok, false, name .. " ok")
		expect(read.failure.class, "non-retryable", name .. " class")
		expect(read.section, nil, name .. " section")
		expectUndecided(planFor(s, session, read), "read-failed", name)
		expect(snapshot(session.live), before, name .. " unchanged")
		expect(session.requests, requests, name .. " no save")
	end
end

add("readForReconcile fails closed on incoherent stored items data next to a valid section", function(s)
	local changes: { [string]: (any) -> () } = {
		["items missing"] = function(data)
			data.Items = nil
		end,
		["items not a table"] = function(data)
			data.Items = "junk"
		end,
		["items malformed"] = function(data)
			data.Items.entries = 7
		end,
		["value present"] = function(data)
			data.Value = { revision = 2, counts = {} }
		end,
		["pending reservations"] = function(data)
			local section = pendingSection(s)
			section.receipts = deepCopy(data.Tx.receipts)
			data.Tx = section
		end,
	}
	for label, change in changes do
		expectFailedClosed(s, label, change)
	end
end)

add("readForReconcile leaves the clock check to the planner: broken Items still fail closed", function(s)
	expectFailedClosed(s, "record from the future", function(data)
		table.insert(data.Tx.receipts, { purchaseKey = "late", at = T0 + 10000000, epoch = 1 })
		expect(s.core.checkSection(data.Tx, T0).reason, "record-from-future", "clock rejects")
		expect(s.core.checkSection(data.Tx, nil).ok, true, "structure is fine")
		data.Items = nil
	end)
end)

add("readForReconcile passes an invalid or absent section on for the planner to refuse", function(s)
	local changes: { [string]: (any) -> () } = {
		["section without lists"] = function(data)
			data.Tx = { SchemaVersion = 1 }
		end,
		["section and items broken"] = function(data)
			data.Tx = "junk"
			data.Items = nil
		end,
		["section missing, items present"] = function(data)
			data.Tx = nil
		end,
	}
	for label, change in changes do
		local store, session, journal = withReceipt(s, true)
		change(store.data)
		local read = journal.readForReconcile()
		expect(read.fresh, true, label .. " fresh")
		expect(read.ok, true, label .. " ok")
		expect(snapshot(read.section), snapshot(store.data.Tx), label .. " section")
		expectUndecided(planFor(s, session, read), "invalid-section", label)
	end
end)

add("readForReconcile of healthy stored data is trusted by the planner", function(s)
	local _, session, journal = withReceipt(s, true)
	local read = journal.readForReconcile()
	expect(read.fresh and read.ok, true, "stored read")
	expect(planFor(s, session, read).statuses[1].status, "confirmed", "stored")

	local _, session2, journal2 = withReceipt(s, false)
	local read2 = journal2.readForReconcile()
	expect(read2.fresh and read2.ok, true, "unlanded read")
	expect(planFor(s, session2, read2).statuses[1].status, "not-recorded", "not stored")
end)

add("readForReconcile with neither section nor Items stored is a good read that decides nothing", function(s)
	local store, session, journal = withReceipt(s, false)
	store.data = {}
	local read = journal.readForReconcile()
	expect(read.fresh and read.ok, true, "read")
	expect(read.section, nil, "section")
	expectUndecided(planFor(s, session, read), "invalid-section", "both absent")
end)

return cases
