--!strict
-- Lune-only invariant tests for the TEST-ONLY ESCROW transaction model (tests/shared/TransactionModel.luau),
-- which mirrors the PROPOSED ADR 0025. Not wired to any runtime code, not a contract, not the T06 crash test.
-- Every guarantee here is MODEL-LEVEL. Every world installs a per-step hook that checks, after EVERY durable
-- write that landed: conservation (spendable + escrow + unapplied credits), capacity hold, abort durable
-- before any return, settle only after a durable commit, entry edges inside the entry table, and the
-- tombstone invariants: no live entry next to a tombstone of the same txId, no live entry of a
-- terminal-aborted transaction, and every live entry is covered (live non-expired non-terminal
-- transaction, decided, or reported).
type Subject = { model: any, read: (string) -> string }
type Case = { name: string, run: (Subject) -> () }

local BASE_GOLD_A, BASE_GOLD_B = 100, 50
local SWORD = "sword-1"
local SHIELD = "shield-1"
local FAR = 1000000000 -- expiresAt that no test clock reaches

type World = {
	M: any,
	store: any,
	hooks: any,
	machine: any,
	ready: { [string]: boolean },
	clock: any,
	base: any,
	commitResults: { [string]: number },
	entryEdges: { [string]: boolean },
	stepsChecked: { n: number },
}

local function newWorld(M: any, capacity: { [string]: number }?, skew: number?): World
	local caps: { [string]: number } = capacity or {}
	local store = M.newStore({
		A = { gold = { Gold = BASE_GOLD_A }, items = { SWORD }, capacity = caps.A },
		B = { gold = { Gold = BASE_GOLD_B }, items = { SHIELD }, capacity = caps.B },
		C = { gold = { Gold = 0 }, capacity = caps.C },
	})
	local seen: { [string]: number } = {}
	local raw = store.commit
	-- Contract guard: commit may only ever return one of the three ADR 0018 values.
	store.commit = function(key: string, write: () -> ()): string
		local r: string = raw(key, write)
		assert(r == "committed" or r == "duplicate" or r == "unknown", "commit returned " .. tostring(r))
		seen[r] = (seen[r] or 0) + 1
		return r
	end
	local base = M.totals(store)
	local edges: { [string]: boolean } = {}
	local counter = { n = 0 }
	local lastEntry: { [string]: string } = {}
	local ref: { machine: any, clock: any } = { machine = nil, clock = nil }
	local function isLive(e: any): boolean
		return e.outState == "escrowed" or e.inState == "held"
	end
	-- Per-step hook: runs after every durable write that landed.
	store.afterWrite = function(key: string)
		counter.n += 1
		assert(
			M.sameTotals(base, M.totals(store)),
			"conservation per step (spendable + escrow + unapplied credits) after " .. key
		)
		local txId, _, step = string.match(key, "^(.-):(.-):(.+)$")
		if step == "return" then
			assert(store.data.decisions[txId] == "abort", "abort durable before any return: " .. key)
		elseif step == "settle" then
			assert(store.data.decisions[txId] == "commit", "settle only after durable commit: " .. key)
		end
		for pid, part in pairs(store.data.parts) do
			for cur, amt in pairs(part.gold) do
				assert(amt >= 0, "no negative spendable gold: " .. pid .. " " .. cur)
			end
			if part.capacity ~= nil then
				assert(M.occupied(part) <= part.capacity, "capacity hold never exceeded: " .. pid)
			end
			for tx, e in pairs(part.entries) do
				for _, side in ipairs({ "outState", "inState" }) do
					local k = pid .. ":" .. tx .. ":" .. side
					local now = e[side]
					local before = lastEntry[k]
					if now ~= nil and now ~= before then
						if before ~= nil then
							assert(
								M.ENTRY_LEGAL[before][now],
								"entry transition table: " .. before .. ">" .. now
							)
							edges[before .. ">" .. now] = true
						else
							assert(
								now == "escrowed" or now == "held",
								"entry starts escrowed or held: " .. now
							)
						end
						lastEntry[k] = now
					end
				end
				if isLive(e) then
					-- (d2) never a live entry next to a tombstone for the same txId
					assert(not part.tombstones[tx], "live entry next to a tombstone: " .. pid .. ":" .. tx)
					local decision = store.data.decisions[tx]
					local rec = store.data.coords[tx]
					local machine = ref.machine
					local reported = machine ~= nil and machine.reported[pid .. ":" .. tx] ~= nil
					local pendingBox = store.data.mailbox[pid] ~= nil and store.data.mailbox[pid][tx] == true
					if rec ~= nil then
						-- (d1) no live entry of a terminal-aborted transaction, unless its tombstone is
						-- recorded as pending for an unreachable participant
						assert(
							not (rec.state == "cancelled" or rec.state == "compensated")
								or pendingBox
								or reported,
							"live entry of a terminal-aborted transaction: " .. pid .. ":" .. tx
						)
						-- (d3) covered: decided (commit unsettled, or abort being returned) or live and not
						-- expired and not terminal, or reported
						local covered = decision == "commit"
							or (decision == "abort" and not M.TERMINAL[rec.state])
							or (decision == nil and not M.TERMINAL[rec.state] and ref.clock.now() < rec.terms.expiresAt)
							or reported
							or pendingBox
						assert(covered, "live entry neither covered nor reported: " .. pid .. ":" .. tx)
					end
				end
			end
		end
	end
	local ready = { A = true, B = true, C = true }
	local hooks = M.newHooks(store, ready)
	local clock = M.newClock()
	local machine = M.new({ store = store, hooks = hooks, clock = clock.now, skew = skew })
	ref.machine = machine
	ref.clock = clock
	return {
		M = M,
		store = store,
		hooks = hooks,
		machine = machine,
		ready = ready,
		clock = clock,
		base = base,
		commitResults = seen,
		entryEdges = edges,
		stepsChecked = counter,
	}
end

-- A gives `gold` (and the sword) to `to`.
local function terms(gold: number, sword: boolean, to: string?, version: number?): any
	local receiver = to or "B"
	local participants: { any } = {
		{ id = "A", delta = { gold = { Gold = -gold }, itemsOut = if sword then { SWORD } else {} } },
		{ id = receiver, delta = { gold = { Gold = gold }, itemsIn = if sword then { SWORD } else {} } },
	}
	return { version = version or 1, expiresAt = FAR, participants = participants }
end

-- A gives the sword and gets the shield; B the other way round. `reversed` lists B first.
local function swap(reversed: boolean?): any
	local a = { id = "A", delta = { itemsOut = { SWORD }, itemsIn = { SHIELD } } }
	local b = { id = "B", delta = { itemsOut = { SHIELD }, itemsIn = { SWORD } } }
	return { version = 1, expiresAt = FAR, participants = if reversed then { b, a } else { a, b } }
end

local function withExpiry(t: any, at: number): any
	t.expiresAt = at
	return t
end

local function tryPropose(w: World, txId: string, t: any, revs: any?): { ok: boolean, why: string }
	local ok: boolean, why: string = w.machine.propose(txId, t, revs)
	return { ok = ok, why = why }
end

local function propose(w: World, txId: string, t: any?): string
	local ok, why = w.machine.propose(txId, t or terms(30, true))
	assert(ok, "propose " .. txId .. ": " .. tostring(why))
	return txId
end

local function conserved(w: World): boolean
	return w.M.sameTotals(w.base, w.M.totals(w.store))
end

local function bnd(w: World, tx: string): any
	return w.machine.binding(tx)
end

local function has(w: World, pid: string, id: string): boolean
	return w.store.data.parts[pid].items[id] == true
end

-- Drives a transaction to its end: recovery reads, coordinator steps, settle retries on the fake clock.
local function finish(w: World, tx: string): string
	for _ = 1, 30 do
		local state: string = w.machine.recoverAll(tx)
		if state == "committed" then
			w.machine.settleAll(tx)
			if w.machine.settled(tx) then
				break
			end
			w.clock.advance(100)
		else
			break
		end
	end
	return w.machine.state(tx) or "none"
end

-- Brings a fresh world and tx "t1" (30 gold and the sword from A to B) into the named state.
local function reach(M: any, state: string, t: any?): (World, string)
	local w = newWorld(M)
	local tx = propose(w, "t1", t)
	local m = w.machine
	if state == "proposed" then
		return w, tx
	elseif state == "reserved" then
		for _ = 1, 3 do
			m.advance(tx)
		end
	elseif state == "committed" then
		m.run(tx)
	elseif state == "cancelled" then
		w.hooks.deny["A:reserve"] = true
		m.run(tx)
	elseif state == "compensating" then
		w.hooks.deny["B:reserve"] = true
		for _ = 1, 3 do
			m.advance(tx) -- reserve A, B refused, durable abort
		end
	elseif state == "compensated" then
		w.hooks.deny["B:reserve"] = true
		m.run(tx)
	elseif state == "in_doubt" then
		w.store.plan[1] = "unknown-applied"
		m.advance(tx)
	end
	assert(m.state(tx) == state, "reach " .. state .. " got " .. tostring(m.state(tx)))
	return w, tx
end

local ALL_STATES =
	{ "proposed", "reserved", "committed", "compensating", "compensated", "cancelled", "in_doubt" }

local function noMutation(w: World, tx: string, fn: () -> (boolean, string)): string
	local before = w.store.snapshot()
	local rejectedBefore = #w.machine.rejections
	local histBefore = #w.machine.history[tx]
	local ok, why = fn()
	assert(not ok, "expected rejection, got ok: " .. tostring(why))
	assert(w.store.snapshot() == before, "rejected call mutated durable state: " .. tostring(why))
	assert(#w.machine.history[tx] == histBefore, "history changed on rejection")
	assert(#w.machine.rejections == rejectedBefore + 1, "rejection not logged: " .. tostring(why))
	return why
end

-- For applyStep / deliverReserve: result must be "rejected" with the reason, no write, no mutation.
local function expectRejected(w: World, fn: () -> (string, string), reason: string)
	local before = w.store.snapshot()
	local writes = w.store.writes
	local rejectedBefore = #w.machine.rejections
	local r, why = fn()
	assert(r == "rejected" and why == reason, "expected rejected/" .. reason .. " got " .. r .. "/" .. why)
	assert(w.store.snapshot() == before and w.store.writes == writes, "rejected step wrote: " .. reason)
	assert(#w.machine.rejections == rejectedBefore + 1, "rejection not logged: " .. reason)
end

local function live(w: World, pid: string, tx: string): boolean
	local e = w.store.data.parts[pid].entries[tx]
	return e ~= nil and (e.outState == "escrowed" or e.inState == "held")
end

-- Re-sent or late reserves to EVERY named participant (refused, untried and tombstoned alike) after the
-- terminal state: an aborted transaction refuses all of them and leaves no escrow, nothing is written.
local function lateReserves(w: World, tx: string, label: string)
	local before = w.store.snapshot()
	local aborted = w.machine.state(tx) ~= "committed"
	for _, pid in ipairs({ "A", "B" }) do
		local r, why = w.machine.deliverReserve(tx, pid, bnd(w, tx))
		if aborted then
			if w.store.data.keys[tx .. ":" .. pid .. ":reserve"] then
				-- the reserve was really applied once: a re-send is the store's duplicate and writes nothing
				assert(r == "duplicate", label .. ": re-sent applied reserve at " .. pid .. " got " .. r)
			else
				assert(r == "refused", label .. ": late reserve to " .. pid .. " got " .. r .. "/" .. why)
				assert(why == "tombstoned" or why == "expired", label .. ": refusal reason " .. why)
			end
		else
			assert(r == "duplicate", label .. ": re-sent reserve after commit is a duplicate: " .. r)
		end
		assert(w.store.snapshot() == before, label .. ": late reserve wrote to " .. pid)
		if aborted then
			assert(not live(w, pid, tx), label .. ": escrow after terminal abort at " .. pid)
		end
	end
	assert(conserved(w), label .. ": conservation after late reserves")
end

local function sawEdge(w: World, tx: string, edge: string): boolean
	for _, e in ipairs(w.machine.history[tx]) do
		if e == edge then
			return true
		end
	end
	return false
end

local cases: { Case } = {
	{
		name = "transaction model: commit contract returns only committed, duplicate or unknown",
		run = function(s)
			local w = newWorld(s.model)
			w.store.plan[2] = "unknown-applied"
			w.store.plan[3] = "unknown-not-applied"
			propose(w, "t1")
			w.machine.run("t1")
			finish(w, "t1")
			w.machine.applyStep("t1", "A", "reserve", bnd(w, "t1"))
			local total = 0
			for result, n in pairs(w.commitResults) do
				assert(result == "committed" or result == "duplicate" or result == "unknown", result)
				total += n
			end
			assert(total > 0 and (w.commitResults.unknown or 0) >= 2, "unknown results exercised")
			assert(w.stepsChecked.n >= 5, "per-step hook ran after every landed write")
		end,
	},
	{
		name = "transaction model: every legal transition of the ADR table is reachable and nothing else",
		run = function(s)
			local M = s.model
			local seen: { [string]: boolean } = {}
			local entryEdges: { [string]: boolean } = {}
			local function scenario(setup: (World) -> (), drive: (World, string) -> (), t: any?)
				local w = newWorld(M)
				setup(w)
				local tx = propose(w, "t1", t)
				drive(w, tx)
				for _, edge in ipairs(w.machine.history[tx]) do
					seen[edge] = true
				end
				for edge in pairs(w.entryEdges) do
					entryEdges[edge] = true
				end
				assert(
					M.TERMINAL[w.machine.state(tx)],
					"scenario ends terminal: " .. tostring(w.machine.state(tx))
				)
				assert(M.entriesTerminal(w.store, tx), "every entry terminal at the end")
				assert(conserved(w), "conservation at terminal")
			end
			local expiring = function()
				return withExpiry(terms(30, true), 1000)
			end
			scenario(function() end, function(w, tx)
				finish(w, tx) -- proposed>reserved>committed, entries settle
			end)
			scenario(function(w)
				w.hooks.deny["A:reserve"] = true
			end, function(w, tx)
				w.machine.run(tx) -- proposed>cancelled
			end)
			scenario(function(w)
				w.hooks.deny["B:reserve"] = true
			end, function(w, tx)
				finish(w, tx) -- proposed>compensating>compensated
			end)
			scenario(function(w)
				w.store.plan[1] = "unknown-not-applied"
			end, function(w, tx)
				finish(w, tx) -- proposed>in_doubt>proposed
			end)
			scenario(function(w)
				w.store.plan[2] = "unknown-applied"
			end, function(w, tx)
				finish(w, tx) -- proposed>in_doubt>reserved
			end)
			scenario(function() end, function(w, tx)
				for _ = 1, 3 do
					w.machine.advance(tx)
				end
				w.clock.advance(2000)
				finish(w, tx) -- reserved>compensating>compensated
			end, expiring())
			scenario(function(w)
				w.store.plan[3] = "unknown-applied"
			end, function(w, tx)
				finish(w, tx) -- reserved>in_doubt>committed
			end)
			scenario(function(w)
				w.store.plan[3] = "unknown-applied"
			end, function(w, tx)
				for _ = 1, 3 do
					w.machine.advance(tx)
				end
				w.clock.advance(2000)
				finish(w, tx) -- reserved>in_doubt (abort write) >compensating
			end, expiring())
			scenario(function(w)
				w.store.plan[4] = "unknown-applied"
			end, function(w, tx)
				for _ = 1, 3 do
					w.machine.advance(tx)
				end
				w.clock.advance(2000)
				finish(w, tx) -- compensating>in_doubt (return write)>compensating>compensated
			end, expiring())
			assert(seen["(none)>proposed"], "(none)>proposed")
			for from, row in pairs(M.LEGAL) do
				for to in pairs(row) do
					assert(seen[from .. ">" .. to], "legal edge never exercised: " .. from .. ">" .. to)
				end
			end
			for edge in pairs(seen) do
				local from, to = string.match(edge, "^(.-)>(.+)$")
				assert(
					edge == "(none)>proposed" or (M.LEGAL[from] ~= nil and M.LEGAL[from][to]),
					"edge outside the table: " .. edge
				)
			end
			for from, row in pairs(M.ENTRY_LEGAL) do
				for to in pairs(row) do
					assert(entryEdges[from .. ">" .. to], "entry edge never exercised: " .. from .. ">" .. to)
				end
			end
			for edge in pairs(entryEdges) do
				local from, to = string.match(edge, "^(.-)>(.+)$")
				assert(M.ENTRY_LEGAL[from][to], "entry edge outside the table: " .. edge)
			end
		end,
	},
	{
		name = "transaction model: every illegal transition is rejected, logged, and mutates nothing",
		run = function(s)
			for _, from in ipairs(ALL_STATES) do
				for _, to in ipairs(ALL_STATES) do
					if to ~= from and not s.model.LEGAL[from][to] then
						local w, tx = reach(s.model, from)
						noMutation(w, tx, function()
							return w.machine.transition(tx, to, bnd(w, tx))
						end)
					end
				end
				local w, tx = reach(s.model, from)
				noMutation(w, tx, function()
					return w.machine.transition(tx, "no_such_state", bnd(w, tx))
				end)
			end
			-- Named rows of the Illegal list with their reason codes.
			local w, tx = reach(s.model, "committed")
			assert(noMutation(w, tx, function()
				return w.machine.transition(tx, "compensating", bnd(w, tx))
			end) == "committed-not-reversible", "committed to compensating is illegal")
			w, tx = reach(s.model, "proposed")
			noMutation(w, tx, function()
				return w.machine.transition(tx, "committed", bnd(w, tx))
			end)
			noMutation(w, tx, function()
				return w.machine.transition(tx, "compensated", bnd(w, tx))
			end)
			-- entry rows: after commit nothing is returned, after abort nothing is settled
			w, tx = reach(s.model, "committed")
			expectRejected(w, function()
				return w.machine.applyStep(tx, "A", "return", bnd(w, tx))
			end, "wrong-state")
			w, tx = reach(s.model, "compensated")
			expectRejected(w, function()
				return w.machine.applyStep(tx, "A", "settle", bnd(w, tx))
			end, "wrong-state")
		end,
	},
	{
		name = "transaction model: legal edges whose guard is unmet are rejected without mutation",
		run = function(s)
			local w, tx = reach(s.model, "proposed")
			local function reason(fn: () -> (boolean, string)): string
				return noMutation(w, tx, fn)
			end
			assert(reason(function()
				return w.machine.transition(tx, "reserved", bnd(w, tx))
			end) == "reserve-incomplete", "nothing reserved yet")
			assert(reason(function()
				return w.machine.transition(tx, "compensating", bnd(w, tx))
			end) == "nothing-to-compensate", "nothing attempted")
			assert(reason(function()
				return w.machine.transition(tx, "in_doubt", bnd(w, tx))
			end) == "in-doubt-needs-doubt-record", "no doubt record")
			assert(reason(function()
				return w.machine.transition(tx, "cancelled", bnd(w, tx))
			end) == "abort-not-durable", "cancel needs the durable abort first")
			-- partial reserve: cancelled is no longer allowed, compensating needs a durable abort
			w.machine.advance(tx)
			assert(w.machine.state(tx) == "proposed", "partial reserve keeps proposed")
			assert(reason(function()
				return w.machine.transition(tx, "cancelled", bnd(w, tx))
			end) == "cancel-after-reserve-attempt", "cancel after partial reserve")
			assert(reason(function()
				return w.machine.transition(tx, "compensating", bnd(w, tx))
			end) == "abort-not-durable", "compensating before the durable abort")
			assert(reason(function()
				return w.machine.transition(tx, "reserved", bnd(w, tx))
			end) == "reserve-incomplete", "B not reserved yet")
			local w2, tx2 = reach(s.model, "reserved")
			assert(noMutation(w2, tx2, function()
				return w2.machine.transition(tx2, "committed", bnd(w2, tx2))
			end) == "decision-not-durable", "commit needs the durable decision")
			assert(noMutation(w2, tx2, function()
				return w2.machine.transition(tx2, "compensating", bnd(w2, tx2))
			end) == "abort-not-durable", "compensating from reserved needs the durable abort")
			local w3, tx3 = reach(s.model, "compensating")
			assert(noMutation(w3, tx3, function()
				return w3.machine.transition(tx3, "compensated", bnd(w3, tx3))
			end) == "return-incomplete", "compensated needs every return")
		end,
	},
	{
		name = "transaction model: terminal states are immutable under every operation",
		run = function(s)
			for _, state in ipairs({ "committed", "compensated", "cancelled" }) do
				local w, tx = reach(s.model, state)
				local before = w.store.snapshot()
				assert(w.machine.terminalCount[tx] == 1, state .. " reached exactly once")
				for _, to in ipairs(ALL_STATES) do
					if to ~= state then
						noMutation(w, tx, function()
							return w.machine.transition(tx, to, bnd(w, tx))
						end)
					end
				end
				assert(w.machine.advance(tx) == "terminal", "advance on terminal")
				assert(w.machine.recoverAll(tx) == state, "recovery leaves terminal alone")
				for _, step in ipairs({ "reserve", "settle", "return" }) do
					if not (state == "committed" and step == "settle") then -- settle is legal after commit
						w.machine.applyStep(tx, "A", step, bnd(w, tx))
					end
				end
				w.machine.applyStep(tx, "coord", "decision", bnd(w, tx), "abort")
				assert(w.machine.state(tx) == state, state .. " state changed")
				assert(w.store.snapshot() == before, state .. " durable state changed")
				assert(w.machine.terminalCount[tx] == 1, state .. " terminal count")
				assert(conserved(w), state .. " conservation")
			end
		end,
	},
	{
		name = "transaction model: in_doubt leaves only through a durable read with applied, key and target",
		run = function(s)
			local w, tx = reach(s.model, "in_doubt")
			local m = w.machine
			local function ctx(ev: any): any
				local c = table.clone(bnd(w, tx))
				c.evidence = ev
				return c
			end
			w.clock.advance(1000000)
			assert(noMutation(w, tx, function()
				return m.onTimeout(tx)
			end) == "in-doubt-needs-durable-read", "a timeout alone never leaves in_doubt")
			for _, to in ipairs({
				"proposed",
				"reserved",
				"committed",
				"compensating",
				"cancelled",
				"compensated",
			}) do
				noMutation(w, tx, function()
					return m.transition(tx, to, bnd(w, tx))
				end)
				if to ~= "proposed" then -- a matching durable read to "proposed" is the legal exit
					noMutation(w, tx, function()
						return m.transition(
							tx,
							to,
							ctx({ kind = "durable-read", key = "t1:A:reserve", target = "A", applied = true })
						)
					end)
				end
			end
			-- timeout evidence that is otherwise perfect (boolean applied, right key, right target)
			for _, applied in ipairs({ false, true }) do
				assert(
					noMutation(w, tx, function()
						return m.transition(
							tx,
							"proposed",
							ctx({ kind = "timeout", key = "t1:A:reserve", target = "A", applied = applied })
						)
					end) == "in-doubt-needs-durable-read",
					"timeout evidence with applied=" .. tostring(applied) .. " is not a durable read"
				)
			end
			-- malformed durable-read evidence
			for _, ev in ipairs({
				{ kind = "durable-read", key = "t1:A:reserve", target = "A" },
				{ kind = "durable-read", key = "t1:A:reserve", target = "A", applied = "yes" },
			}) do
				assert(noMutation(w, tx, function()
					return m.transition(tx, "proposed", ctx(ev))
				end) == "in-doubt-needs-durable-read", "applied must be a boolean")
			end
			assert(noMutation(w, tx, function()
				return m.transition(
					tx,
					"proposed",
					ctx({ kind = "durable-read", key = "other", target = "A", applied = false })
				)
			end) == "in-doubt-wrong-key", "evidence for another key")
			assert(noMutation(w, tx, function()
				return m.transition(
					tx,
					"proposed",
					ctx({ kind = "durable-read", key = "t1:A:reserve", target = "B", applied = false })
				)
			end) == "in-doubt-wrong-target", "evidence for another target")
			-- a read whose target state the evidence does not permit: B is still unreserved
			assert(noMutation(w, tx, function()
				return m.transition(
					tx,
					"reserved",
					ctx({ kind = "durable-read", key = "t1:A:reserve", target = "A", applied = true })
				)
			end) == "in-doubt-target-mismatch", "read target mismatch")
			-- a failed read leaves the state alone and never guesses
			w.hooks.readFailures = 3
			for _ = 1, 3 do
				assert(m.recover(tx) == "read-failed", "failed read")
				assert(m.state(tx) == "in_doubt", "failed read keeps in_doubt")
			end
			assert(finish(w, tx) == "committed", "durable reads resolve it")
			assert(m.terminalCount[tx] == 1 and conserved(w), "one terminal result, conservation")
		end,
	},
	{
		name = "transaction model: unknown maps to in_doubt for reserve, decision, return and settle writes",
		run = function(s)
			for _, fault in ipairs({ "unknown-applied", "unknown-not-applied" }) do
				local applied = fault == "unknown-applied"
				-- reserve write 1
				local w, tx = reach(s.model, "proposed")
				w.store.plan[1] = fault
				assert(w.machine.advance(tx) == "unknown", "reserve unknown")
				assert(
					w.machine.state(tx) == "in_doubt" and w.store.data.coords[tx].doubt.step == "reserve",
					"reserve unknown is in_doubt"
				)
				assert(
					has(w, "A", SWORD) == not applied and (w.store.data.parts.A.entries[tx] ~= nil) == applied,
					"reserve effect " .. fault
				)
				assert(w.machine.recover(tx) == "proposed", "reserve read target")
				assert(
					w.store.data.coords[tx].done["t1:A:reserve"] == (if applied then true else nil),
					"progress mark only from the durable read"
				)
				assert(finish(w, tx) == "committed" and conserved(w), "reserve recovery ends committed")
				-- decision write 3
				w, tx = reach(s.model, "reserved")
				w.store.plan[3] = fault
				assert(w.machine.advance(tx) == "unknown", "decision unknown")
				assert(
					w.machine.state(tx) == "in_doubt" and w.store.data.coords[tx].doubt.step == "decision",
					"decision unknown is in_doubt"
				)
				assert(w.store.data.decisions[tx] == (if applied then "commit" else nil), "decision effect")
				assert(not w.M.TERMINAL[w.machine.state(tx)], "no terminal on unknown")
				assert(
					w.machine.recover(tx) == (if applied then "committed" else "reserved"),
					"decision read target"
				)
				assert(finish(w, tx) == "committed" and conserved(w), "decision recovery ends committed")
				-- return write 3 (reserve A, durable abort, then return A)
				w, tx = reach(s.model, "compensating")
				w.store.plan[3] = fault
				assert(w.machine.advance(tx) == "unknown", "return unknown")
				assert(
					w.machine.state(tx) == "in_doubt" and w.store.data.coords[tx].doubt.step == "return",
					"return unknown is in_doubt"
				)
				assert(w.machine.recover(tx) == "compensating", "return read target")
				assert(finish(w, tx) == "compensated" and conserved(w), "return recovery ends compensated")
				-- settle write 4: the ENTRY is in_doubt, the coordinator stays committed
				w, tx = reach(s.model, "committed")
				w.store.plan[4] = fault
				assert(w.machine.applyStep(tx, "A", "settle", bnd(w, tx)) == "unknown", "settle unknown")
				local rec = w.store.data.coords[tx]
				assert(w.machine.state(tx) == "committed", "coordinator committed stays terminal")
				assert(rec.entryDoubt.A ~= nil, "settle unknown puts the entry in_doubt")
				assert(not w.machine.settled(tx), "not fully settled yet")
				expectRejected(w, function()
					return w.machine.applyStep(tx, "A", "settle", bnd(w, tx))
				end, "entry-in-doubt")
				assert(noMutation(w, tx, function()
					return w.machine.onEntryTimeout(tx, "A")
				end) == "in-doubt-needs-durable-read", "entry timeout does not resolve")
				local c = bnd(w, tx)
				assert(noMutation(w, tx, function()
					return w.machine.resolveEntry(
						tx,
						"A",
						{ kind = "durable-read", key = "x", target = "A", applied = true },
						c
					)
				end) == "in-doubt-wrong-key", "entry wrong key")
				assert(noMutation(w, tx, function()
					return w.machine.resolveEntry(
						tx,
						"A",
						{ kind = "durable-read", key = "t1:A:settle", target = "B", applied = true },
						c
					)
				end) == "in-doubt-wrong-target", "entry wrong target")
				assert(
					w.machine.recoverEntry(tx, "A") == (if applied then "settled" else "pending"),
					"entry read"
				)
				assert(finish(w, tx) == "committed" and w.machine.settled(tx), "settle completes")
				assert(not sawEdge(w, tx, "committed>compensating"), "settle is never compensated")
				assert(conserved(w), "settle recovery conservation")
			end
		end,
	},
	{
		name = "transaction model: unknown reserve is resolved by durable read both ways, a later refusal aborts durably",
		run = function(s)
			-- applied: the escrow must be returned after the durable abort
			local w, tx = reach(s.model, "proposed")
			w.store.plan[1] = "unknown-applied"
			w.machine.run(tx)
			assert(w.machine.recover(tx) == "proposed", "read says applied, B missing")
			w.hooks.deny["B:reserve"] = true
			assert(finish(w, tx) == "compensated", "refusal after resolved reserve")
			assert(conserved(w) and has(w, "A", SWORD), "applied reserve returned")
			assert(w.store.data.decisions[tx] == "abort", "abort recorded")
			-- not applied: the return of a never applied reserve writes only the tombstone, and the
			-- attempt still forbids `cancelled`
			w, tx = reach(s.model, "proposed")
			w.store.plan[1] = "unknown-not-applied"
			w.machine.run(tx)
			assert(w.machine.recover(tx) == "proposed", "read says not applied")
			assert(w.store.data.keys["t1:A:reserve"] == nil, "reserve really absent")
			w.hooks.deny["A:reserve"] = true
			assert(finish(w, tx) == "compensated", "attempted reserve never ends cancelled")
			assert(
				w.store.data.keys["t1:A:return"] == true
					and w.store.data.parts.A.entries[tx] == nil
					and w.store.data.parts.A.tombstones[tx] == true,
				"return of a never applied reserve is a tombstone only"
			)
			assert(conserved(w), "conservation")
		end,
	},
	{
		name = "transaction model: replay returns the recorded outcome, changed terms are rejected",
		run = function(s)
			local w, tx = reach(s.model, "committed")
			local before = w.store.snapshot()
			local r1 = tryPropose(w, tx, terms(30, true))
			assert(
				r1.ok and r1.why == "replay" and w.machine.state(tx) == "committed",
				"replay of a terminal tx"
			)
			assert(w.machine.transition(tx, "committed", bnd(w, tx)), "same-state replay")
			assert(w.store.snapshot() == before, "replay mutates nothing")
			local pre = #w.machine.rejections
			local r2 = tryPropose(w, tx, terms(31, true))
			assert(not r2.ok and r2.why == "terms-mismatch", "different amount")
			local r3 = tryPropose(w, tx, terms(30, true, nil, 2))
			assert(not r3.ok and r3.why == "terms-mismatch", "different termsVersion")
			local r4 = tryPropose(w, tx, terms(30, true, "C"))
			assert(not r4.ok and r4.why == "terms-mismatch", "different participant")
			local r5 = tryPropose(w, tx, withExpiry(terms(30, true), 5))
			assert(not r5.ok and r5.why == "terms-mismatch", "different expiry")
			assert(#w.machine.rejections == pre + 4 and w.store.snapshot() == before, "rejections logged")
		end,
	},
	{
		name = "transaction model: termsHash and termsVersion are checked in every step, not opt-in",
		run = function(s)
			local M = s.model
			local function forgeries(w: World, tx: string): { { b: any, reason: string } }
				local good = bnd(w, tx)
				return {
					{
						b = { termsHash = "forged", termsVersion = good.termsVersion },
						reason = "terms-mismatch",
					},
					{ b = { termsHash = good.termsHash, termsVersion = 99 }, reason = "terms-mismatch" },
					{ b = { termsHash = good.termsHash }, reason = "terms-binding-missing" },
					{ b = { termsVersion = good.termsVersion }, reason = "terms-binding-missing" },
				}
			end
			local function stepCases(state: string, fn: (World, string, any) -> (string, string))
				local w, tx = reach(M, state)
				for _, f in ipairs(forgeries(w, tx)) do
					expectRejected(w, function()
						return fn(w, tx, f.b)
					end, f.reason)
				end
				expectRejected(w, function()
					return fn(w, tx, nil)
				end, "terms-binding-missing")
			end
			stepCases("proposed", function(w, tx, b)
				return w.machine.applyStep(tx, "A", "reserve", b)
			end)
			stepCases("proposed", function(w, tx, b)
				return w.machine.deliverReserve(tx, "A", b)
			end)
			stepCases("reserved", function(w, tx, b)
				return w.machine.applyStep(tx, "coord", "decision", b, "commit")
			end)
			stepCases("committed", function(w, tx, b)
				return w.machine.applyStep(tx, "A", "settle", b)
			end)
			stepCases("compensating", function(w, tx, b)
				return w.machine.applyStep(tx, "A", "return", b)
			end)
			-- transition and entry resolution
			for _, state in ipairs({ "proposed", "reserved", "compensating", "in_doubt", "committed" }) do
				local w, tx = reach(M, state)
				for _, f in ipairs(forgeries(w, tx)) do
					assert(noMutation(w, tx, function()
						return w.machine.transition(tx, "cancelled", f.b)
					end) == f.reason, "transition binding in " .. state)
				end
				assert(noMutation(w, tx, function()
					return w.machine.transition(tx, "cancelled", nil)
				end) == "terms-binding-missing", "transition without binding")
			end
			local w, tx = reach(M, "committed")
			w.store.plan[4] = "unknown-not-applied"
			w.machine.applyStep(tx, "A", "settle", bnd(w, tx))
			local ev = { kind = "durable-read", key = "t1:A:settle", target = "A", applied = false }
			for _, f in ipairs(forgeries(w, tx)) do
				assert(noMutation(w, tx, function()
					return w.machine.resolveEntry(tx, "A", ev, f.b)
				end) == f.reason, "resolveEntry binding")
			end
			-- different version carried by a replayed propose of the same txId
			local r = tryPropose(w, tx, terms(30, true, nil, 2))
			assert(not r.ok and r.why == "terms-mismatch", "propose with another version")
		end,
	},
	{
		name = "transaction model: stale expectedRevision and participants that are not Ready are rejected",
		run = function(s)
			local w = newWorld(s.model)
			local r0 = tryPropose(w, "t0", terms(30, true), { A = 0, B = 0 })
			assert(r0.ok, r0.why)
			assert(finish(w, "t0") == "committed", "t0 committed")
			local before = w.store.snapshot()
			local r5 = tryPropose(w, "t9", terms(10, false), { A = 0, B = 0 })
			assert(not r5.ok and r5.why == "stale-revision", r5.why)
			assert(w.store.snapshot() == before and w.store.data.coords.t9 == nil, "no tx created")
			local r6 = tryPropose(w, "t9", terms(10, false), {
				A = w.store.data.parts.A.revision,
				B = w.store.data.parts.B.revision,
			})
			assert(r6.ok, r6.why)
			w.ready.B = false
			before = w.store.snapshot()
			local r7 = tryPropose(w, "t10", terms(10, false))
			assert(
				not r7.ok and r7.why == "participant-not-ready" and w.store.snapshot() == before,
				"not ready at propose"
			)
			-- not Ready mid-flight: the reserve is rejected, nothing is written for it
			w.ready.B = true
			w.machine.advance("t9") -- reserve A
			w.ready.B = false
			local afterA = w.store.snapshot()
			expectRejected(w, function()
				return w.machine.applyStep("t9", "B", "reserve", bnd(w, "t9"))
			end, "participant-not-ready")
			assert(w.machine.advance("t9") == "rejected" and w.store.snapshot() == afterA, "advance rejected")
			assert(w.machine.state("t9") == "proposed", "still proposed")
			noMutation(w, "t9", function()
				return w.machine.transition("t9", "compensating", {
					termsHash = bnd(w, "t9").termsHash,
					termsVersion = bnd(w, "t9").termsVersion,
					participantId = "B",
				})
			end)
			w.ready.B = true
			assert(finish(w, "t9") == "committed", "resumes when Ready")
		end,
	},
	{
		name = "transaction model: invalid or unbalanced terms are rejected, participant order is free",
		run = function(s)
			local w = newWorld(s.model)
			local bad: { any } = {
				{ version = 1, participants = {} },
				{ version = 1, participants = { { id = "A", delta = { gold = { Gold = -5 } } } } },
				{ version = 0 / 0, participants = terms(5, false).participants },
				{ version = 1, participants = { { id = "A", delta = {} }, { id = "A", delta = {} } } },
				{
					version = 1,
					participants = {
						{ id = "A", delta = { gold = { Gold = -5 } } },
						{ id = "B", delta = { gold = { Gold = math.huge } } },
					},
				},
				withExpiry(terms(5, false), 0 / 0),
				withExpiry(terms(5, false), math.huge),
				{ version = 1, participants = terms(5, false).participants }, -- expiresAt is mandatory
				{ version = 1, expiresAt = "soon", participants = terms(5, false).participants },
			}
			for i, t in ipairs(bad) do
				local ok = w.machine.propose("bad" .. i, t)
				assert(not ok, "bad terms " .. i)
				assert(w.store.data.coords["bad" .. i] == nil, "rejected terms create nothing")
			end
			-- no ordering rule: a pure receiver listed first is fine
			local reversed = terms(5, false)
			reversed.participants = { reversed.participants[2], reversed.participants[1] }
			local rr = tryPropose(w, "rev", reversed)
			assert(rr.ok, "receiver-first terms are accepted: " .. rr.why)
			assert(finish(w, "rev") == "committed" and conserved(w), "receiver-first terms commit")
		end,
	},
	{
		name = "transaction model: idempotency key is txId:participantId:step and a repeated apply applies nothing twice",
		run = function(s)
			local M = s.model
			assert(M.key("t1", "A", "reserve") == "t1:A:reserve", "key shape")
			local w, tx = reach(M, "committed")
			assert(
				w.store.data.keys["t1:A:reserve"]
					and w.store.data.keys["t1:B:reserve"]
					and w.store.data.keys["t1:coord:decision"],
				"keys recorded"
			)
			local data = w.store.snapshot()
			local writesBefore = w.store.writes
			for _ = 1, 3 do
				for _, pid in ipairs({ "A", "B" }) do
					assert(
						w.machine.applyStep(tx, pid, "reserve", bnd(w, tx)) == "duplicate",
						"repeat reserve " .. pid
					)
				end
				assert(
					w.machine.applyStep(tx, "coord", "decision", bnd(w, tx), "commit") == "duplicate",
					"repeat decision"
				)
			end
			assert(w.store.snapshot() == data, "nothing applied twice")
			assert(w.store.writes == writesBefore + 9, "attempts counted, effects not")
			assert(w.machine.settleAll(tx) == "settled", "settled")
			local settled = w.store.snapshot()
			for _ = 1, 3 do
				for _, pid in ipairs({ "A", "B" }) do
					assert(
						w.machine.applyStep(tx, pid, "settle", bnd(w, tx)) == "duplicate",
						"repeat settle " .. pid
					)
				end
			end
			assert(w.store.snapshot() == settled, "settle applied once")
			local ran = 0
			assert(w.store.commit("t1:A:reserve", function()
				ran += 1
			end) == "duplicate", "store dedupes")
			assert(ran == 0, "duplicate does not apply")
			assert(
				w.store.data.parts.A.gold.Gold == BASE_GOLD_A - 30
					and w.store.data.parts.B.gold.Gold == BASE_GOLD_B + 30,
				"gold moved exactly once"
			)
			assert(w.store.data.keys["t2:A:reserve"] == nil, "another tx has other keys")
		end,
	},
	{
		name = "transaction model: no double spend under seeded repeated and interleaved applies",
		run = function(s)
			local M = s.model
			for seed = 1, 25 do
				local w = newWorld(M)
				propose(w, "t1", terms(70, false))
				propose(w, "t2", terms(70, false))
				local rng = M.newRng(seed)
				for _ = 1, 60 do
					local tx = if rng(2) == 1 then "t1" else "t2"
					local pick = rng(6)
					if pick <= 2 then
						w.machine.advance(tx)
					elseif pick == 3 then
						w.machine.applyStep(tx, "A", "reserve", bnd(w, tx))
					elseif pick == 4 then
						w.machine.applyStep(tx, "B", "reserve", bnd(w, tx))
					elseif pick == 5 then
						w.machine.applyStep(tx, "coord", "decision", bnd(w, tx), "commit")
					else
						w.machine.applyStep(tx, "A", "settle", bnd(w, tx))
					end
					assert(w.store.data.parts.A.gold.Gold >= 0, "A never spends twice, seed " .. seed)
				end
				finish(w, "t1")
				finish(w, "t2")
				local committed = 0
				for _, tx in ipairs({ "t1", "t2" }) do
					local st = w.machine.state(tx)
					assert(M.TERMINAL[st], "terminal " .. tx .. " seed " .. seed)
					assert(w.machine.terminalCount[tx] == 1, "one terminal result")
					assert(M.entriesTerminal(w.store, tx), "entries terminal, seed " .. seed)
					if st == "committed" then
						committed += 1
					end
				end
				assert(committed == 1, "exactly one of two conflicting spends commits, seed " .. seed)
				assert(conserved(w), "conservation, seed " .. seed)
				assert(
					w.store.data.parts.A.gold.Gold == 30 and w.store.data.parts.B.gold.Gold == 120,
					"final balances, seed " .. seed
				)
			end
		end,
	},
	{
		name = "transaction model: two transactions reserving the same item, exactly one succeeds",
		run = function(s)
			local M = s.model
			for seed = 1, 10 do
				local w = newWorld(M)
				propose(w, "t1", terms(10, true, "B"))
				propose(w, "t2", terms(10, true, "C"))
				local rng = M.newRng(seed * 7)
				for _ = 1, 40 do
					w.machine.advance(if rng(2) == 1 then "t1" else "t2")
				end
				finish(w, "t1")
				finish(w, "t2")
				local a, b = w.machine.state("t1"), w.machine.state("t2")
				assert((a == "committed") ~= (b == "committed"), "exactly one committed: " .. a .. "/" .. b)
				assert(a == "committed" or a == "cancelled" or a == "compensated", a)
				assert(b == "committed" or b == "cancelled" or b == "compensated", b)
				assert(conserved(w), "item held exactly once, gold conserved")
				local totals = M.totals(w.store)
				assert(totals.items[SWORD] == 1, "one sword identity")
			end
		end,
	},
	{
		name = "transaction model: A/B swap commits in both participant orders and ends settled",
		run = function(s)
			for _, reversed in ipairs({ false, true }) do
				local w = newWorld(s.model)
				propose(w, "t1", swap(reversed))
				assert(finish(w, "t1") == "committed", "swap commits")
				assert(w.machine.settled("t1"), "derived from entries: settled")
				assert(has(w, "A", SHIELD) and not has(w, "A", SWORD), "A holds the shield only")
				assert(has(w, "B", SWORD) and not has(w, "B", SHIELD), "B holds the sword only")
				assert(conserved(w), "swap conservation")
				assert(s.model.totals(w.store).items[SWORD] == 1, "no duplicated sword")
				assert(s.model.totals(w.store).items[SHIELD] == 1, "no duplicated shield")
			end
		end,
	},
	{
		name = "transaction model: a receiver cannot spend a held credit before commit or settle, in both directions",
		run = function(s)
			local M = s.model
			for _, reversed in ipairs({ false, true }) do
				local w = newWorld(M)
				propose(w, "t1", swap(reversed))
				local function noSpend(stage: string)
					local before = w.store.snapshot()
					assert(not M.spend(w.store, "B", { items = { SWORD } }), "B spends held SWORD " .. stage)
					assert(
						not M.spend(w.store, "A", { items = { SHIELD } }),
						"A spends held SHIELD " .. stage
					)
					assert(w.store.snapshot() == before, "failed spend mutates nothing " .. stage)
					if w.store.data.coords.t1.tried.A then
						assert(
							not M.spend(w.store, "A", { items = { SWORD } }),
							"A spends escrowed SWORD " .. stage
						)
					end
					if w.store.data.coords.t1.tried.B then
						assert(
							not M.spend(w.store, "B", { items = { SHIELD } }),
							"B spends escrowed SHIELD " .. stage
						)
					end
				end
				noSpend("when proposed")
				for i = 1, 4 do
					w.machine.advance("t1") -- reserve, reserve, reserved, decision commit
					noSpend("after step " .. i)
				end
				assert(w.machine.state("t1") == "committed", "committed but not settled")
				noSpend("after commit before settle")
				assert(finish(w, "t1") == "committed" and w.machine.settled("t1"), "settles")
			end
			-- pure receiver: gold held for C is not spendable while reserved
			local w = newWorld(M)
			propose(w, "t1", withExpiry(terms(30, false, "C"), 1000))
			for i = 1, 3 do
				w.machine.advance("t1")
				assert(
					not M.spend(w.store, "C", { gold = { Gold = 20 } }),
					"C spends held gold at step " .. i
				)
			end
			assert(w.machine.state("t1") == "reserved", "reserved")
			assert(w.store.data.parts.C.gold.Gold == 0, "C spendable gold unchanged while reserved")
			w.clock.advance(2000)
			assert(finish(w, "t1") == "compensated", "expiry aborts")
			assert(
				w.store.data.parts.C.gold.Gold == 0 and w.store.data.parts.A.gold.Gold == BASE_GOLD_A,
				"back to start"
			)
			assert(conserved(w), "conservation")
		end,
	},
	{
		name = "transaction model: swap with refusal after a partial reserve ends compensated in both orders",
		run = function(s)
			for _, reversed in ipairs({ false, true }) do
				local w = newWorld(s.model)
				propose(w, "t1", swap(reversed))
				w.hooks.deny[(if reversed then "A" else "B") .. ":reserve"] = true
				assert(finish(w, "t1") == "compensated", "swap compensates")
				assert(sawEdge(w, "t1", "proposed>compensating"), "partial reserve goes to compensating")
				assert(not sawEdge(w, "t1", "proposed>cancelled"), "never cancelled after an attempt")
				assert(has(w, "A", SWORD) and not has(w, "A", SHIELD), "A back to the sword")
				assert(has(w, "B", SHIELD) and not has(w, "B", SWORD), "B back to the shield")
				assert(conserved(w), "conservation")
				assert(w.machine.terminalCount["t1"] == 1, "one terminal result")
				assert(s.model.entriesTerminal(w.store, "t1"), "entries terminal")
			end
		end,
	},
	{
		name = "transaction model: partial reserve then refusal compensates after a durable abort, only reserved sides are returned",
		run = function(s)
			local w, tx = reach(s.model, "proposed")
			w.hooks.deny["B:reserve"] = true
			assert(w.machine.advance(tx) == "committed", "reserve A durable")
			assert(not has(w, "A", SWORD), "A's sword is in escrow")
			assert(w.machine.advance(tx) == "refused", "B refuses")
			assert(w.machine.state(tx) == "proposed", "still proposed until the abort is durable")
			assert(w.store.data.decisions[tx] == nil, "no abort yet")
			assert(finish(w, tx) == "compensated", "compensated")
			assert(w.store.data.decisions[tx] == "abort", "abort durable")
			assert(
				w.store.data.keys["t1:A:return"] == true and w.store.data.keys["t1:B:return"] == true,
				"EVERY named participant gets a tombstone write, also the one that refused"
			)
			assert(
				w.store.data.parts.A.entries[tx].outState == "returned"
					and w.store.data.parts.B.entries[tx] == nil
					and w.store.data.parts.A.tombstones[tx] == true
					and w.store.data.parts.B.tombstones[tx] == true,
				"A's escrow returned by its tombstone write, B tombstoned without an entry"
			)
			assert(conserved(w) and has(w, "A", SWORD), "sword back")
		end,
	},
	{
		name = "transaction model: abort is durable before any return and returns outside compensating are rejected",
		run = function(s)
			local w, tx = reach(s.model, "proposed")
			w.hooks.deny["B:reserve"] = true
			w.machine.advance(tx) -- reserve A
			w.machine.advance(tx) -- B refuses
			expectRejected(w, function()
				return w.machine.applyStep(tx, "A", "return", bnd(w, tx))
			end, "wrong-state")
			local w2, tx2 = reach(s.model, "reserved")
			expectRejected(w2, function()
				return w2.machine.applyStep(tx2, "A", "return", bnd(w2, tx2))
			end, "wrong-state")
			assert(
				w.store.data.parts.A.entries[tx].outState == "escrowed",
				"escrow untouched before the abort"
			)
			assert(finish(w, tx) == "compensated", "compensated")
			local log: { string } = w.store.data.log
			local decisionAt, firstReturn = 0, 0
			for i, k in ipairs(log) do
				if k == "t1:coord:decision" then
					decisionAt = i
				elseif string.find(k, ":return", 1, true) and firstReturn == 0 then
					firstReturn = i
				end
			end
			assert(decisionAt > 0 and firstReturn > decisionAt, "decision write precedes every return write")
		end,
	},
	{
		name = "transaction model: expiry is an abort trigger and never a state change by itself",
		run = function(s)
			local M = s.model
			local expiring = function()
				return withExpiry(terms(30, true), 1000)
			end
			-- reserved + expiry
			local w, tx = reach(M, "reserved", expiring())
			w.clock.advance(2000)
			assert(w.machine.state(tx) == "reserved", "expiry alone changes no state")
			assert(w.store.data.decisions[tx] == nil, "expiry alone writes nothing")
			w.machine.advance(tx)
			assert(
				w.store.data.decisions[tx] == "abort" and w.machine.state(tx) == "compensating",
				"abort then compensating"
			)
			assert(finish(w, tx) == "compensated" and conserved(w), "compensated")
			assert(has(w, "A", SWORD), "A keeps the sword")
			-- partial reserve + expiry
			w, tx = reach(M, "proposed", expiring())
			w.machine.advance(tx)
			w.clock.advance(2000)
			w.machine.advance(tx)
			assert(
				w.store.data.decisions[tx] == "abort" and w.machine.state(tx) == "compensating",
				"abort from proposed"
			)
			assert(finish(w, tx) == "compensated" and conserved(w), "compensated from proposed")
			-- nothing reserved + expiry: cancelled, but only after a durable abort and a tombstone for
			-- EVERY named participant (no reserve key is ever written)
			w, tx = reach(M, "proposed", expiring())
			w.clock.advance(2000)
			assert(w.machine.run(tx) == "cancelled", "cancelled")
			assert(w.store.data.decisions[tx] == "abort", "abort durable first")
			assert(
				w.store.data.parts.A.tombstones[tx] == true and w.store.data.parts.B.tombstones[tx] == true,
				"both tombstoned"
			)
			assert(
				w.store.data.keys["t1:A:reserve"] == nil and w.store.data.keys["t1:B:reserve"] == nil,
				"no reserve write"
			)
			assert(w.store.writes == 3 and conserved(w), "decision plus two tombstones")
			-- after the durable commit expiry changes nothing
			w, tx = reach(M, "committed", expiring())
			w.clock.advance(2000)
			assert(w.machine.advance(tx) == "terminal" and w.machine.state(tx) == "committed", "commit stays")
			-- a commit write on an expired transaction is refused
			w, tx = reach(M, "reserved", expiring())
			w.clock.advance(2000)
			assert(
				w.machine.applyStep(tx, "coord", "decision", bnd(w, tx), "commit") == "rejected",
				"expired commit refused"
			)
			-- in_doubt is not left by expiry
			w, tx = reach(M, "in_doubt", expiring())
			w.clock.advance(2000)
			assert(w.machine.advance(tx) == "in_doubt", "expiry does not leave in_doubt")
			assert(finish(w, tx) == "compensated", "resolved by reads, then aborted")
			assert(conserved(w), "conservation")
		end,
	},
	{
		name = "transaction model: decision duplicate reads the recorded decision, commit and abort, never assumes its own",
		run = function(s)
			local M = s.model
			local function seed(w: World, tx: string, value: string)
				w.store.data.decisions[tx] = value
				w.store.data.keys[tx .. ":coord:decision"] = true
			end
			-- someone else recorded ABORT, we try to commit
			local w, tx = reach(M, "reserved")
			seed(w, tx, "abort")
			assert(w.machine.advance(tx) == "duplicate", "our commit write is a duplicate")
			assert(w.machine.state(tx) == "compensating", "we follow the recorded abort")
			assert(w.store.data.coords[tx].decided == "abort", "decided = recorded value")
			assert(finish(w, tx) == "compensated" and conserved(w), "compensated")
			assert(has(w, "A", SWORD) and not has(w, "B", SWORD), "nothing moved")
			-- someone else recorded COMMIT, we try to abort (expiry)
			w, tx = reach(M, "reserved", withExpiry(terms(30, true), 1000))
			w.clock.advance(2000)
			seed(w, tx, "commit")
			assert(w.machine.advance(tx) == "duplicate", "our abort write is a duplicate")
			assert(w.machine.state(tx) == "committed", "we follow the recorded commit")
			assert(finish(w, tx) == "committed" and w.machine.settled(tx) and conserved(w), "settles")
			assert(has(w, "B", SWORD), "the sword moved")
			-- failed read of the recorded value: no guess
			w, tx = reach(M, "reserved")
			seed(w, tx, "abort")
			w.hooks.readFailures = 1
			assert(w.machine.advance(tx) == "read-failed", "read failed")
			assert(w.machine.state(tx) == "reserved" and w.store.data.coords[tx].decided == nil, "no guess")
			assert(finish(w, tx) == "compensated", "second attempt follows the recorded abort")
			-- our own repeated decision stays consistent
			w, tx = reach(M, "committed")
			assert(w.machine.applyStep(tx, "coord", "decision", bnd(w, tx), "abort") == "duplicate", "repeat")
			assert(
				w.store.data.decisions[tx] == "commit" and w.store.data.coords[tx].decided == "commit",
				"first writer wins"
			)
		end,
	},
	{
		name = "transaction model: a tombstone blocks a re-driven reserve after abort",
		run = function(s)
			local w, tx = reach(s.model, "proposed", withExpiry(terms(30, true), 1000))
			w.store.plan[2] = "unknown-not-applied" -- B reserve: unknown, did not land
			w.machine.advance(tx) -- A reserved
			w.machine.advance(tx) -- B unknown
			assert(w.machine.state(tx) == "in_doubt", "in_doubt")
			assert(w.machine.recover(tx) == "proposed", "durable read: B not applied")
			w.clock.advance(2000)
			assert(finish(w, tx) == "compensated", "expiry aborts, both returned")
			assert(w.store.data.parts.B.tombstones[tx] == true, "return wrote B's tombstone")
			local before = w.store.snapshot()
			local r, why = w.machine.deliverReserve(tx, "B", bnd(w, tx))
			assert(r == "refused" and why == "tombstoned", "re-driven reserve refused: " .. r .. "/" .. why)
			assert(w.store.snapshot() == before, "refused reserve mutates nothing")
			assert(w.store.data.parts.B.entries[tx] == nil, "no escrow or held credit after abort")
			assert(conserved(w), "conservation")
		end,
	},
	{
		name = "transaction model: capacity is held at reserve and a refusal up front moves nothing for that side",
		run = function(s)
			local M = s.model
			-- pure receiver C is full (capacity 0): reserve refused, in either order
			local w = newWorld(M, { C = 0 })
			propose(w, "t1", terms(10, true, "C"))
			assert(finish(w, "t1") == "compensated", "A reserved, C refused up front, abort")
			assert(has(w, "A", SWORD) and conserved(w), "sword back")
			w = newWorld(M, { C = 0 })
			local reversed = terms(10, true, "C")
			reversed.participants = { reversed.participants[2], reversed.participants[1] }
			propose(w, "t1", reversed)
			assert(finish(w, "t1") == "cancelled", "C refused first: nothing attempted, cancelled")
			assert(
				w.store.data.keys["t1:A:reserve"] == nil
					and w.store.data.parts.A.tombstones["t1"] == true
					and w.store.data.parts.C.tombstones["t1"] == true,
				"no reserve write, a tombstone for each named participant"
			)
			assert(has(w, "A", SWORD) and w.store.data.parts.A.entries["t1"] == nil, "nothing escrowed")
			-- the hold is not spendable space
			w = newWorld(M, { C = 1 })
			propose(w, "t1", terms(10, true, "C"))
			for _ = 1, 3 do
				w.machine.advance("t1")
			end
			assert(w.machine.state("t1") == "reserved", "reserved with a held slot")
			assert(not M.grant(w.store, "C", "gem-1"), "the held slot cannot be filled meanwhile")
			assert(finish(w, "t1") == "committed", "commits")
			assert(has(w, "C", SWORD) and not M.grant(w.store, "C", "gem-1"), "slot now used")
			-- abort releases the hold
			w = newWorld(M, { C = 1 })
			propose(w, "t1", withExpiry(terms(10, true, "C"), 1000))
			for _ = 1, 3 do
				w.machine.advance("t1")
			end
			w.clock.advance(2000)
			assert(finish(w, "t1") == "compensated", "aborted")
			assert(M.grant(w.store, "C", "gem-1"), "hold released")
			-- a swap between two full inventories shares the slots of one entry
			w = newWorld(M, { A = 1, B = 1 })
			propose(w, "t1", swap(false))
			assert(finish(w, "t1") == "committed" and w.machine.settled("t1"), "full inventories can swap")
			assert(has(w, "A", SHIELD) and has(w, "B", SWORD), "swapped")
			-- a second tx for the last slot is refused while the first holds it
			w = newWorld(M, { C = 1 })
			propose(w, "t1", terms(10, true, "C"))
			local t2: any = {
				version = 1,
				expiresAt = FAR,
				participants = {
					{ id = "B", delta = { itemsOut = { SHIELD } } },
					{ id = "C", delta = { itemsIn = { SHIELD } } },
				} :: { any },
			}
			propose(w, "t2", t2)
			for _ = 1, 3 do
				w.machine.advance("t1")
			end
			assert(w.machine.state("t1") == "reserved", "t1 holds the slot")
			assert(finish(w, "t2") == "compensated", "t2 cannot take the held slot")
			assert(has(w, "B", SHIELD), "t2 returned the shield")
			assert(finish(w, "t1") == "committed", "t1 unaffected")
		end,
	},
	{
		name = "transaction model: settle is retried after unknown (applied or not), backs off, is bounded and never compensated",
		run = function(s)
			local M = s.model
			-- not applied: retried after the entry is resolved and the backoff elapsed
			local w, tx = reach(M, "committed")
			w.store.plan[4] = "unknown-not-applied"
			assert(w.machine.settleAll(tx) == "pending", "A pending behind its backoff")
			assert(w.store.data.parts.B.entries[tx].inState == "credited", "B settled independently")
			assert(w.store.data.parts.A.entries[tx].outState == "escrowed", "A not settled")
			w.clock.advance(100)
			assert(w.machine.settleAll(tx) == "settled", "retry succeeds")
			assert(M.entriesTerminal(w.store, tx) and conserved(w), "entries terminal, conserved")
			assert(
				w.machine.state(tx) == "committed" and w.machine.terminalCount[tx] == 1,
				"coordinator unchanged"
			)
			assert(not sawEdge(w, tx, "committed>compensating"), "never compensated")
			-- applied: the durable read finds it and no second write is needed
			w, tx = reach(M, "committed")
			w.store.plan[4] = "unknown-applied"
			w.machine.settleAll(tx)
			local writes = w.store.writes
			assert(w.machine.settleAll(tx) == "settled", "settled after reading the applied write")
			assert(w.store.writes == writes, "no re-write for the applied entry")
			assert(M.entriesTerminal(w.store, tx) and conserved(w), "entries terminal, conserved")
			-- exhausted: reported stuck, still committed, escrow intact, never compensated
			w, tx = reach(M, "committed")
			for n = 4, 60 do
				w.store.plan[n] = "unknown-not-applied"
			end
			for _ = 1, 12 do
				w.machine.settleAll(tx)
				w.clock.advance(1000)
			end
			assert(w.machine.stuck["t1:A"] == "settle-attempts-exhausted", "stuck reported")
			assert(w.machine.isStuck(tx), "isStuck includes a stuck entry")
			assert(w.machine.state(tx) == "committed" and not w.machine.settled(tx), "committed, not settled")
			assert(w.store.data.parts.A.entries[tx].outState == "escrowed", "value stays in the entry")
			assert(not sawEdge(w, tx, "committed>compensating"), "stuck settle is not compensated")
			assert(conserved(w), "conservation while stuck")
			w.store.plan = {}
			w.machine.resetRetries(tx)
			assert(finish(w, tx) == "committed" and w.machine.settled(tx), "operator reset settles it")
			assert(not w.machine.isStuck(tx), "no longer stuck")
			assert(
				M.backoff(1) < M.backoff(2) and M.backoff(30) == M.backoff(40),
				"backoff grows and is bounded"
			)
		end,
	},
	{
		name = "transaction model: an offline participant settles or returns on load, before it becomes Ready",
		run = function(s)
			local M = s.model
			-- commit path
			local w, tx = reach(M, "committed")
			w.ready.B = false
			assert(w.machine.settleAll(tx) == "pending", "B offline: pending")
			assert(w.store.data.parts.A.entries[tx].outState == "consumed", "A settled")
			assert(not w.machine.settled(tx), "not settled while B is offline")
			assert(not M.spend(w.store, "B", { gold = { Gold = 60 } }), "B cannot spend the unapplied credit")
			local pb = w.store.data.parts.B
			assert(pb.gold.Gold == BASE_GOLD_B and not pb.items[SWORD], "B spendable state before load")
			assert(pb.entries[tx].inState == "held", "B's credit still held before load")
			-- ordering from REAL state: what the Ready flag was at the moment each B write landed
			local readyAtWrite: { [string]: boolean } = {}
			local prev = w.store.afterWrite
			w.store.afterWrite = function(key: string)
				prev(key)
				readyAtWrite[key] = w.ready.B
			end
			assert(w.machine.onProfileLoad("B") == "ready", "load applies, then Ready")
			assert(readyAtWrite["t1:B:settle"] == false, "settle landed while B was NOT yet Ready")
			assert(w.ready.B, "Ready after the apply")
			assert(
				pb.entries[tx].inState == "credited"
					and pb.gold.Gold == BASE_GOLD_B + 30
					and pb.items[SWORD] == true,
				"credit now spendable state"
			)
			assert(w.machine.settled(tx), "credited on load")
			assert(conserved(w), "conservation")
			-- abort path
			w = newWorld(M)
			tx = propose(w, "t1", withExpiry(terms(30, true), 1000))
			for _ = 1, 3 do
				w.machine.advance(tx)
			end
			w.clock.advance(2000)
			w.ready.B = false
			assert(w.machine.run(tx) == "compensating", "B offline: compensating waits")
			assert(not w.machine.isStuck(tx), "waiting for a load is not stuck")
			local pb2 = w.store.data.parts.B
			assert(pb2.entries[tx].inState == "held" and not pb2.tombstones[tx], "B entry still pending")
			local readyAtReturn: boolean? = nil
			local prev2 = w.store.afterWrite
			w.store.afterWrite = function(key: string)
				prev2(key)
				if key == "t1:B:return" then
					readyAtReturn = w.ready.B
				end
			end
			assert(w.machine.onProfileLoad("B") == "ready", "load returns, then Ready")
			assert(readyAtReturn == false, "return and tombstone landed before B was Ready")
			assert(
				pb2.entries[tx].inState == "released" and pb2.tombstones[tx] == true,
				"released and tombstoned"
			)
			assert(pb2.gold.Gold == BASE_GOLD_B and pb2.items[SHIELD] == true, "B spendable state unchanged")
			assert(finish(w, tx) == "compensated" and conserved(w), "compensated")
			-- undecided and live: the load reconciles nothing, the entry stays REPORTED, B still gets Ready
			w, tx = reach(M, "reserved")
			w.ready.B = false
			local writesBefore = w.store.writes
			assert(w.machine.onProfileLoad("B") == "ready" and w.ready.B, "Ready")
			assert(w.store.writes == writesBefore, "nothing to apply, nothing written")
			assert(w.store.data.parts.B.entries[tx].inState == "held", "entry stays")
			assert(w.machine.reported["B:" .. tx] == "undecided-not-expired", "and is reported")
		end,
	},
	{
		name = "transaction model: a refused return (profile gone) stays compensating and is reported stuck, never guessed",
		run = function(s)
			local w, tx = reach(s.model, "proposed")
			w.hooks.deny["B:reserve"] = true
			w.hooks.deny["A:return"] = true
			assert(w.machine.run(tx) == "compensating", "waits in compensating")
			assert(w.machine.isStuck(tx) and w.machine.stuck[tx] == "denied", "stuck reported")
			local before = w.store.snapshot()
			for _ = 1, 5 do
				assert(w.machine.advance(tx) == "stuck", "stays stuck")
			end
			assert(w.machine.recoverAll(tx) == "compensating", "bounded retries leave it stuck")
			assert(w.store.snapshot() == before, "stuck retries mutate nothing")
			assert(w.machine.terminalCount[tx] == nil, "no terminal result")
			assert(w.store.data.parts.A.entries[tx].outState == "escrowed", "value is safe in escrow")
			w.hooks.deny["A:return"] = nil
			assert(finish(w, tx) == "compensated", "the same idempotent step completes")
			assert(not w.machine.isStuck(tx) and conserved(w), "recovered and conserved")
		end,
	},
	{
		name = "transaction model: model-level fault injection at every durable write of a 2-participant swap (NOT the T06 crash test)",
		run = function(s)
			local M = s.model
			local rng = M.newRng(20261221)
			local runs = 0
			local function run(label: string, faultAt: number, fault: string, mode: string, reversed: boolean)
				local w = newWorld(M)
				local t = swap(reversed)
				if mode == "expiry" then
					withExpiry(t, 1000)
				end
				local tx = propose(w, "t1", t)
				if mode == "refusal" then
					w.hooks.deny[(if reversed then "A" else "B") .. ":reserve"] = true -- the second listed refuses
				end
				w.store.plan[faultAt] = fault
				for _ = 1, 80 do
					local rec = w.store.data.coords[tx]
					local st: string = rec.state
					if st == "reserved" and mode == "expiry" then
						w.clock.advance(2000)
					end
					-- seeded stray re-deliveries of messages the coordinator really sent
					if rng(3) == 1 then
						local pid = if rng(2) == 1 then "A" else "B"
						local pick = rng(4)
						if pick == 1 and rec.tried[pid] then
							w.machine.deliverReserve(tx, pid, bnd(w, tx))
						elseif pick == 2 then
							w.machine.applyStep(tx, pid, "settle", bnd(w, tx))
						elseif pick == 3 then
							w.machine.applyStep(tx, pid, "return", bnd(w, tx))
						else
							w.machine.applyStep(tx, "coord", "decision", bnd(w, tx), "commit")
						end
						st = rec.state
					end
					if st == "in_doubt" then
						w.machine.recover(tx)
					elseif st == "committed" then
						w.machine.settleAll(tx)
						if w.machine.settled(tx) then
							break
						end
						w.clock.advance(100)
					elseif M.TERMINAL[st] then
						break
					else
						w.machine.advance(tx)
					end
				end
				local final = w.machine.state(tx)
				local expected = if mode == "happy" then "committed" else "compensated"
				if fault == "fail-definite" then
					expected = if faultAt == 1 then "cancelled" else "compensated"
				end
				assert(final == expected, label .. " ended " .. tostring(final) .. ", expected " .. expected)
				assert(w.machine.terminalCount[tx] == 1, "exactly one coordinator terminal result: " .. label)
				assert(M.entriesTerminal(w.store, tx), "every entry terminal: " .. label)
				if final == "committed" then
					assert(w.machine.settled(tx), "committed ends settled: " .. label)
					assert(has(w, "A", SHIELD) and has(w, "B", SWORD), "swapped: " .. label)
				else
					assert(has(w, "A", SWORD) and has(w, "B", SHIELD), "nothing moved: " .. label)
				end
				assert(conserved(w), "final conservation: " .. label)
				-- re-sent / late reserves to refused, untried and tombstoned participants, refusal cause gone
				w.hooks.deny = {}
				lateReserves(w, tx, label)
				assert(w.stepsChecked.n >= 1 or final == "cancelled", "per-step hook ran: " .. label)
				local snap = w.store.snapshot()
				w.machine.advance(tx)
				w.machine.recoverAll(tx)
				assert(w.store.snapshot() == snap, "terminal is stable: " .. label)
				runs += 1
			end
			for _, reversed in ipairs({ false, true }) do
				local order = if reversed then "B-first " else "A-first "
				-- happy path: writes 1 reserve first, 2 reserve second, 3 decision, 4 settle, 5 settle
				for n = 1, 5 do
					for _, fault in ipairs({ "unknown-applied", "unknown-not-applied" }) do
						run(order .. "happy " .. fault .. " at write " .. n, n, fault, "happy", reversed)
					end
				end
				run(order .. "happy refused at reserve 1", 1, "fail-definite", "happy", reversed)
				run(order .. "happy refused at reserve 2", 2, "fail-definite", "happy", reversed)
				-- refusal path: 1 reserve first, (second refused, no write), 2 decision abort,
				-- 3 tombstone+return first, 4 tombstone second (refuser, never reserved)
				for n = 1, 4 do
					for _, fault in ipairs({ "unknown-applied", "unknown-not-applied" }) do
						run(order .. "refusal " .. fault .. " at write " .. n, n, fault, "refusal", reversed)
					end
				end
				-- expiry path: 1,2 reserves, 3 decision abort, 4 return first, 5 return second
				for n = 1, 5 do
					for _, fault in ipairs({ "unknown-applied", "unknown-not-applied" }) do
						run(order .. "expiry " .. fault .. " at write " .. n, n, fault, "expiry", reversed)
					end
				end
			end
			assert(runs == 60, "every fault position exercised in both orders: " .. runs)
		end,
	},
	{
		name = "transaction model: a late or re-sent reserve to a refused, untried or tombstoned participant never lands after the terminal state",
		run = function(s)
			local M = s.model
			for _, reversed in ipairs({ false, true }) do
				-- first listed participant refuses: nothing attempted, cancelled (the second is UNTRIED)
				-- second listed participant refuses: the first was reserved and is tombstoned+returned
				for _, refuser in ipairs({ "A", "B" }) do
					local label = (if reversed then "B-first " else "A-first ") .. refuser .. " refuses"
					local w = newWorld(M)
					local tx = propose(w, "t1", swap(reversed))
					w.hooks.deny[refuser .. ":reserve"] = true
					local final = finish(w, tx)
					local firstListed = if reversed then "B" else "A"
					assert(
						final == (if refuser == firstListed then "cancelled" else "compensated"),
						label .. " ended " .. final
					)
					for _, pid in ipairs({ "A", "B" }) do
						assert(
							w.store.data.parts[pid].tombstones[tx] == true,
							label .. ": tombstone at " .. pid
						)
					end
					assert(has(w, "A", SWORD) and has(w, "B", SHIELD), label .. ": nothing moved")
					-- the condition that made the refuser refuse goes away; only the tombstone can still refuse
					w.hooks.deny = {}
					lateReserves(w, tx, label)
					assert(has(w, "A", SWORD) and has(w, "B", SHIELD), label .. ": still nothing moved")
					assert(M.entriesTerminal(w.store, tx), label .. ": entries terminal")
				end
			end
			-- the reported case: gold plus sword, A refused at first, later able to pay
			local w = newWorld(M)
			propose(w, "t1", terms(30, true))
			w.hooks.deny["A:reserve"] = true
			assert(finish(w, "t1") == "cancelled", "cancelled")
			w.hooks.deny = {}
			lateReserves(w, "t1", "gold+sword")
			assert(
				w.store.data.parts.A.gold.Gold == BASE_GOLD_A and has(w, "A", SWORD),
				"A keeps 100 gold and the sword"
			)
			assert(w.machine.onProfileLoad("A") == "ready", "load has nothing to apply")
			assert(
				not live(w, "A", "t1") and #w.machine.pendingTombstones() == 0,
				"nothing escrowed, nothing pending"
			)
			-- cancel needs the durable abort AND every tombstone before the terminal state
			w = newWorld(M)
			propose(w, "t1", terms(30, true))
			w.hooks.deny["A:reserve"] = true
			w.machine.advance("t1") -- A refuses
			w.machine.advance("t1") -- durable abort
			assert(noMutation(w, "t1", function()
				return w.machine.transition("t1", "cancelled", bnd(w, "t1"))
			end) == "return-incomplete", "no cancelled before every tombstone")
		end,
	},
	{
		name = "transaction model: expiresAt is mandatory and a reserve is refused inside the participant's own write past expiresAt minus skew",
		run = function(s)
			local M = s.model
			local w = newWorld(M)
			local before = w.store.snapshot()
			local noExpiry = terms(30, true)
			noExpiry.expiresAt = nil
			local ok, why = w.machine.propose("t1", noExpiry)
			assert(
				not ok and why == "invalid-terms" and w.store.snapshot() == before,
				"nil expiresAt rejected"
			)
			-- no coordinator action at all: the participant alone refuses an expired reserve
			propose(w, "t1", withExpiry(terms(30, true), 1000))
			w.clock.advance(1000)
			local snap = w.store.snapshot()
			local r, reason = w.machine.deliverReserve("t1", "A", bnd(w, "t1"))
			assert(r == "refused" and reason == "expired", "expired reserve refused: " .. r .. "/" .. reason)
			assert(w.store.snapshot() == snap and not live(w, "A", "t1"), "no escrow, no write")
			-- skew: the participant refuses skew early
			w = newWorld(M, nil, 100)
			propose(w, "t1", withExpiry(terms(30, true), 1000))
			w.clock.advance(899)
			assert(w.machine.deliverReserve("t1", "A", bnd(w, "t1")) == "committed", "899 < 1000 - 100")
			w = newWorld(M, nil, 100)
			propose(w, "t1", withExpiry(terms(30, true), 1000))
			w.clock.advance(900)
			r, reason = w.machine.deliverReserve("t1", "A", bnd(w, "t1"))
			assert(r == "refused" and reason == "expired", "now >= expiresAt - skew refused")
			-- the participant's own clock decides (MA-10)
			w = newWorld(M, nil, 100)
			propose(w, "t1", withExpiry(terms(30, true), 1000))
			w.hooks.clockOffset.A = 150
			w.clock.advance(800)
			r, reason = w.machine.deliverReserve("t1", "A", bnd(w, "t1"))
			assert(r == "refused" and reason == "expired", "participant clock ahead by 150")
			-- the coordinator follows the refusal: abort, tombstones, cancelled
			w = newWorld(M, nil, 100)
			propose(w, "t1", withExpiry(terms(30, true), 1000))
			w.clock.advance(950) -- the coordinator thinks it is still alive
			assert(finish(w, "t1") == "cancelled", "participant refusal ends cancelled")
			assert(
				w.store.data.parts.A.tombstones.t1 == true and w.store.data.parts.B.tombstones.t1 == true,
				"both"
			)
			assert(has(w, "A", SWORD) and conserved(w), "nothing moved")
		end,
	},
	{
		name = "transaction model: the participant reconciler works from its own entries and the decision key, with the coordinator gone",
		run = function(s)
			local M = s.model
			local function seedDecision(w: World, tx: string, value: string)
				w.store.data.decisions[tx] = value
				w.store.data.keys[tx .. ":coord:decision"] = true
			end
			-- abort recorded: return the entry and tombstone
			local w = newWorld(M)
			propose(w, "t1", terms(30, true))
			w.machine.advance("t1") -- reserve A
			assert(not has(w, "A", SWORD), "sword escrowed")
			seedDecision(w, "t1", "abort")
			assert(w.machine.reconcile("A") == "clean", "reconciled")
			assert(has(w, "A", SWORD) and w.store.data.parts.A.gold.Gold == BASE_GOLD_A, "value returned")
			assert(w.store.data.parts.A.tombstones.t1 == true, "tombstone written by the same write")
			assert(w.store.data.parts.A.entries.t1.outState == "returned", "entry returned")
			assert(w.machine.reconcile("A") == "clean", "idempotent")
			assert(
				finish(w, "t1") == "compensated" and conserved(w),
				"coordinator follows the recorded abort"
			)
			-- commit recorded: settle
			w = newWorld(M)
			propose(w, "t1", terms(30, true))
			for _ = 1, 4 do
				w.machine.advance("t1") -- reserve A, B, reserved, commit
			end
			assert(w.machine.reconcile("A") == "clean" and w.machine.reconcile("B") == "clean", "reconciled")
			assert((w.store.data.parts.A.entries.t1.outState :: any) == "consumed", "A consumed")
			assert(has(w, "B", SWORD) and w.store.data.parts.B.gold.Gold == BASE_GOLD_B + 30, "B credited")
			assert(finish(w, "t1") == "committed" and w.machine.settled("t1") and conserved(w), "settled")
			-- undecided and not expired: the entry stays and is REPORTED, nothing is written
			w = newWorld(M)
			propose(w, "t1", withExpiry(terms(30, true), 1000))
			w.machine.advance("t1")
			local writes = w.store.writes
			assert(w.machine.reconcile("A") == "pending", "pending")
			assert(w.machine.reported["A:t1"] == "undecided-not-expired", "reported, not silent")
			assert(w.store.writes == writes and w.store.data.decisions.t1 == nil, "no write, no decision")
			assert(live(w, "A", "t1") and not has(w, "A", SWORD), "entry stays")
			assert(finish(w, "t1") == "committed", "the coordinator completes")
			assert(
				w.machine.reconcile("A") == "clean" and w.machine.reported["A:t1"] == nil,
				"report cleared"
			)
			-- undecided and expired, coordinator records wiped: abort by compare-and-set, then return
			w = newWorld(M)
			propose(w, "t1", withExpiry(terms(30, true), 1000))
			w.machine.advance("t1")
			w.machine.advance("t1")
			w.clock.advance(2000)
			for k in pairs(w.store.data.coords) do
				w.store.data.coords[k] = nil
			end
			assert(w.machine.reconcile("A") == "clean", "A reconciled alone")
			assert(w.store.data.decisions.t1 == "abort", "expired and undecided: abort written")
			assert(
				has(w, "A", SWORD) and w.store.data.parts.A.tombstones.t1 == true,
				"returned and tombstoned"
			)
			assert(live(w, "B", "t1"), "B not reconciled yet")
			assert(
				w.machine.reconcile("B") == "clean" and not live(w, "B", "t1"),
				"B follows the recorded abort"
			)
			assert(conserved(w), "conservation")
			-- a rival commit lands between the read and the compare-and-set: follow the VALUE READ BACK
			w = newWorld(M)
			propose(w, "t1", withExpiry(terms(30, true), 1000))
			for _ = 1, 3 do
				w.machine.advance("t1") -- reserve A, B, reserved
			end
			w.clock.advance(2000)
			w.hooks.beforeCas = function(tx: string)
				seedDecision(w, tx, "commit")
			end
			assert(w.machine.reconcile("A") == "clean", "reconciled")
			assert((w.store.data.decisions.t1 :: any) == "commit", "first writer wins")
			assert(
				(w.store.data.parts.A.entries.t1.outState :: any) == "consumed"
					and not w.store.data.parts.A.tombstones.t1,
				"settled, not returned: the recorded value was followed"
			)
			w.hooks.beforeCas = nil
			assert(
				finish(w, "t1") == "committed" and w.machine.settled("t1"),
				"coordinator follows the commit"
			)
			assert(has(w, "B", SWORD) and conserved(w), "sword moved")
			-- a failed decision read decides nothing
			w = newWorld(M)
			propose(w, "t1", terms(30, true))
			w.machine.advance("t1")
			seedDecision(w, "t1", "abort")
			w.hooks.readFailures = 1
			assert(w.machine.reconcile("A") == "blocked", "read failed")
			assert(
				(w.machine.reported["A:t1"] :: any) == "decision-read-failed" and live(w, "A", "t1"),
				"reported, kept"
			)
			assert(w.machine.reconcile("A") == "clean", "second run concludes")
			w.ready.A = false
			assert(w.machine.reconcile("A") == "not-ready", "a session reconcile needs a Ready participant")
		end,
	},
	{
		name = "transaction model: a participant that was unreachable at tombstone time gets a recorded pending tombstone applied on load before Ready",
		run = function(s)
			local M = s.model
			local w = newWorld(M)
			propose(w, "t1", terms(30, true))
			w.hooks.deny["A:reserve"] = true
			w.ready.B = false -- B never answered and is offline
			assert(finish(w, "t1") == "cancelled", "terminal with B pending")
			assert(w.store.data.parts.B.tombstones.t1 == nil, "B not tombstoned yet")
			assert(w.store.data.parts.A.tombstones.t1 == true, "A tombstoned")
			local pending = w.machine.pendingTombstones()
			assert(#pending == 1 and pending[1].pid == "B" and pending[1].txId == "t1", "reported as pending")
			assert(w.store.data.mailbox.B.t1 == true, "recorded in B's mailbox")
			local rec, why = w.machine.deliverReserve("t1", "B", bnd(w, "t1"))
			assert(
				rec == "rejected" and why == "participant-not-ready",
				"B cannot take a reserve while offline"
			)
			-- real participant state and ordering: the tombstone write lands while B is NOT Ready
			local readyAtWrite: boolean? = nil
			local prev = w.store.afterWrite
			w.store.afterWrite = function(key: string)
				prev(key)
				if key == "t1:B:return" then
					readyAtWrite = w.ready.B
				end
			end
			assert(w.machine.onProfileLoad("B") == "ready", "load")
			assert(readyAtWrite == false, "tombstone applied before Ready")
			assert(w.store.data.parts.B.tombstones.t1 == true and w.ready.B, "tombstoned, then Ready")
			assert(#w.machine.pendingTombstones() == 0, "no longer pending")
			w.hooks.deny = {}
			lateReserves(w, "t1", "after load")
			-- a participant that may hold an entry is not skipped: the coordinator waits
			w = newWorld(M, nil)
			propose(w, "t2", withExpiry(terms(30, true), 1000))
			w.machine.advance("t2")
			w.machine.advance("t2")
			w.clock.advance(2000)
			w.ready.B = false
			assert(w.machine.run("t2") == "compensating", "B tried and offline: compensating waits")
			assert(#w.machine.pendingTombstones() == 0, "no pending tombstone for a tried participant")
		end,
	},
	{
		name = "transaction model: source is pure and test-only (no Roblox APIs, store calls, require or clocks)",
		run = function(s)
			local forbidden = {
				"Set" .. "Async",
				"Update" .. "Async",
				"Remove" .. "Async",
				"Data" .. "Store",
				"re" .. "quire(",
				"scr" .. "ipt.",
				"os." .. "clock",
				"math." .. "random",
				"task" .. ".",
				"game" .. ":",
				"Instance" .. ".new",
			}
			for _, path in ipairs({
				"tests/shared/TransactionModel.luau",
				"tests/shared/TransactionModelCases.luau",
			}) do
				local text = s.read(path)
				for _, word in ipairs(forbidden) do
					assert(string.find(text, word, 1, true) == nil, path .. " contains " .. word)
				end
			end
		end,
	},
}

return cases
