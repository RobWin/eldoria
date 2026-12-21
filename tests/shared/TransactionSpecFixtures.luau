--!strict
-- spec conformance fixture, NOT production code, never import from src/.
--
-- Executable model of docs/evaluation/TRANSACTION-SPEC.md for the two kinds that must NOT exist
-- in src/ yet: kind (c) run payout / death / timeout / cancelled deploy (spec 3.6 (c); no kind (c)
-- code before #3, EXPEDITION-DESIGN Q14) and kind (d) commit-point record transform (spec 5.3;
-- trade and marketplace are not enabled). Built only on the pure TransactionCore passed in by
-- the test runner; this file requires nothing. Lune only, not mapped into any Rojo project.
--
-- Fake profile: `durable` is what an uncached read returns, `held` is the session's in-memory
-- value. `save` copies held -> durable unless a queued fault says otherwise:
--   "lost"           the write did not land, the call reports "unknown"
--   "landed-unknown" the write landed, the call reports "unknown"
-- One profile value holds the core Tx section, the count ledger and the run records, so effect,
-- op record and run-terminal change land together or not at all (spec 5.1).
--
-- [open] items modelled as stubs: the shared loss function (#3, EXPEDITION-DESIGN Q16(a)), the
-- timeout end state (`TimedOut` here; `Dead` or `Expired` is open, Q15(a)), the cancelled-deploy
-- state name (`Cancelled` here), and death before #3 (default: NO run effect, Q11).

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

return function(core: any): any
	local F = {}
	F.snapshot = snapshot
	F.deepCopy = deepCopy

	-- Fake profile record and session -----------------------------------------------------

	function F.newProfile(counts: { [string]: number }, config: any): any
		local durable = { section = core.newSection(), value = core.newValue(counts, 0), runs = {} }
		return {
			config = config,
			epoch = 1,
			durable = durable,
			held = deepCopy(durable),
			faults = {},
			saves = 0,
		}
	end

	-- Returns "ok" or "unknown" (fault injected) or "no-session".
	function F.save(p: any): string
		if p.held == nil then
			return "no-session"
		end
		p.saves += 1
		local fault = table.remove(p.faults, 1)
		if fault == "lost" then
			return "unknown"
		end
		p.durable = deepCopy(p.held)
		if fault == "landed-unknown" then
			return "unknown"
		end
		return "ok"
	end

	-- Uncached read of the stored value.
	function F.read(p: any): any
		return deepCopy(p.durable)
	end

	-- The session is lost; the next owner loads the stored value under a new epoch.
	function F.loseSession(p: any)
		p.epoch += 1
		p.held = deepCopy(p.durable)
	end

	-- [open] stub for the shared mode-based loss function (#3, Q4/Q16(a)): normal mode debits
	-- nothing (run loot is world-side); hardcore debits escrowed items marked carried and keeps
	-- equipped ones. Never touches anything outside the escrow (secured items, QR-018).
	function F.lossStub(mode: string, escrow: { [string]: number }, carried: { [string]: boolean }): any
		local debit = {}
		if mode == "hardcore" then
			for id, n in pairs(escrow) do
				if carried[id] then
					debit[id] = n
				end
			end
		end
		return debit
	end

	-- Kind (c) run model ------------------------------------------------------------------

	-- opts: { now, rng, escrow, lifetimeSeconds, mode?, carried?, afterIssue3?, runId? }
	function F.deploy(p: any, opts: any): any
		local generated = core.generateTxId(opts.now, opts.rng)
		if not generated.ok then
			return generated
		end
		local deadline = opts.now + opts.lifetimeSeconds
		if deadline > core.deadlineCap(opts.now, p.config) then
			return { ok = false, reason = "run-lifetime-exceeds-cap" }
		end
		local terms = {
			SchemaVersion = 1,
			kind = "c",
			createdAt = opts.now,
			deadline = deadline,
			participants = { p1 = { role = "escrow", deltas = {}, reserve = deepCopy(opts.escrow) } },
		}
		local reserved = core.reserve(p.held.section, p.held.value, {
			txId = generated.txId,
			participantKey = "p1",
			terms = terms,
			epoch = p.epoch,
			heldEpoch = p.epoch,
			now = opts.now,
			config = p.config,
		})
		if not reserved.ok then
			return reserved
		end
		p.held.section = reserved.section
		p.held.value = reserved.value
		p.held.runs[generated.txId] = "Active"
		local run = {
			txId = generated.txId,
			runId = opts.runId,
			terms = terms,
			termsHash = reserved.termsHash,
			escrow = deepCopy(opts.escrow),
			mode = opts.mode or "normal",
			carried = opts.carried or {},
			afterIssue3 = opts.afterIssue3 == true,
			deadline = deadline,
			started = false,
			tx = { kind = "c", state = "PROPOSED" },
			opKey = nil :: string?,
			lossCalls = 0,
			rejectNext = false,
		}
		-- Deploy write confirmed by an uncached read before the run starts (E1).
		F.save(p)
		if core.findPending(F.read(p).section, run.txId) == nil then
			return { ok = false, reason = "deploy-not-confirmed", run = run }
		end
		run.tx = core.step(run.tx, "E1", {}).tx
		return { ok = true, run = run }
	end

	function F.start(run: any)
		run.started = true
	end

	local function runRecord(p: any, run: any): string?
		return p.held and p.held.runs[run.txId]
	end

	local function minus(a: { [string]: number }, b: { [string]: number }): { [string]: number }
		local out = {}
		for id, n in pairs(a) do
			local rest = n - (b[id] or 0)
			if rest > 0 then
				out[id] = rest
			end
		end
		return out
	end

	-- One non-yielding in-memory step (spec 3.6 (c) steps 5, 7, 12, 13): run record terminal,
	-- escrow pending entry removed and op record added by core.settlePending, effect applied.
	-- First terminal wins: a non-Active run record ignores every later terminal.
	local function acceptTerminal(
		p: any,
		run: any,
		event: string,
		facts: any,
		stepName: string,
		returned: any,
		credit: any,
		runState: string,
		now: number
	): any
		if runRecord(p, run) ~= "Active" then
			return { ok = true, ignored = true }
		end
		local stepped = core.step(run.tx, event, facts)
		if not stepped.ok then
			return stepped
		end
		if stepped.tx.state ~= "COMMITTING" then
			run.tx = stepped.tx
			return { ok = true, ignored = true, action = stepped.action }
		end
		local settled = core.settlePending(p.held.section, p.held.value, {
			txId = run.txId,
			participantKey = "p1",
			step = stepName,
			termsHash = run.termsHash,
			returned = returned,
			credit = credit,
			epoch = p.epoch,
			heldEpoch = p.epoch,
			now = now,
		})
		if not settled.ok then
			return settled
		end
		p.held.section = settled.section
		p.held.value = settled.value
		p.held.runs[run.txId] = runState
		run.tx = stepped.tx
		run.opKey = settled.opKey
		return { ok = true, accepted = true, consumed = settled.consumed }
	end

	-- Payout under the run txId (step 5); returns the escrow plus the frozen lots.
	-- A refusal BEFORE local acceptance (grantor `rejected`, E2) keeps PREPARED.
	function F.payout(p: any, run: any, lots: { [string]: number }, now: number): any
		if run.rejectNext then
			run.rejectNext = false
			local refused = core.step(run.tx, "E2", {})
			run.tx = refused.tx
			return { ok = false, reason = "rejected" }
		end
		return acceptTerminal(p, run, "E3", {}, "payout", deepCopy(run.escrow), lots, "Extracted", now)
	end

	local function lossWrite(
		p: any,
		run: any,
		event: string,
		facts: any,
		stepName: string,
		state: string,
		now: number
	): any
		if runRecord(p, run) ~= "Active" then
			return { ok = true, ignored = true }
		end
		local debit = F.lossStub(run.mode, run.escrow, run.carried)
		local result =
			acceptTerminal(p, run, event, facts, stepName, minus(run.escrow, debit), {}, state, now)
		if result.accepted then
			run.lossCalls += 1
		end
		return result
	end

	-- Death (step 7). Before #3 (default) it has no run effect and writes nothing (Q11).
	function F.death(p: any, run: any, now: number): any
		local facts = { afterIssue3 = run.afterIssue3, runTerminal = runRecord(p, run) ~= "Active" }
		if not run.afterIssue3 then
			local stepped = core.step(run.tx, "E13", facts)
			run.tx = stepped.tx
			return { ok = true, ignored = true, action = stepped.action }
		end
		return lossWrite(p, run, "E13", facts, "death", "Dead", now)
	end

	-- Deadline / Suspended timeout (step 12): same shared loss function, not a full release.
	function F.timeout(p: any, run: any, now: number): any
		if now <= run.deadline then
			return { ok = false, reason = "before-deadline" }
		end
		return lossWrite(
			p,
			run,
			"E8",
			{ runTerminal = runRecord(p, run) ~= "Active" },
			"timeout",
			"TimedOut",
			now
		)
	end

	-- Cancelled deploy (step 13): full release, no loss function; refused after the run started.
	function F.cancelDeploy(p: any, run: any, now: number): any
		return acceptTerminal(
			p,
			run,
			"E9",
			{ runStarted = run.started },
			"cancel",
			deepCopy(run.escrow),
			{},
			"Cancelled",
			now
		)
	end

	-- Save + uncached read (local acceptance -> durable confirmation). Returns "confirmed" or
	-- "unknown"; an IN_DOUBT tx is moved only by the read result (E6 / E7).
	function F.confirm(p: any, run: any): string
		local saved = F.save(p)
		local stored = F.read(p)
		local recorded = run.opKey ~= nil and core.isRecorded(stored.section, run.opKey)
		if run.tx.state == "COMMITTING" and saved == "ok" and recorded then
			run.tx = core.step(run.tx, "E4", {}).tx
			return "confirmed"
		end
		if run.tx.state == "COMMITTING" then
			run.tx = core.step(run.tx, "E5", {}).tx
		end
		if run.tx.state == "IN_DOUBT" then
			if recorded then
				run.tx = core.step(run.tx, "E6", {}).tx
				return "confirmed"
			end
			run.tx = core.step(run.tx, "E7", { sessionHeld = p.held ~= nil }).tx
			return "unknown"
		end
		return if recorded then "confirmed" else "unknown"
	end

	-- Session lost while a terminal may be in flight: E12, then the next owner reads (E6/E7).
	function F.loseSessionDuringRun(p: any, run: any)
		if run.tx.state == "COMMITTING" then
			run.tx = core.step(run.tx, "E12", {}).tx
		end
		F.loseSession(p)
		if run.tx.state == "IN_DOUBT" then
			local recorded = run.opKey ~= nil and core.isRecorded(F.read(p).section, run.opKey)
			run.tx = core.step(run.tx, if recorded then "E6" else "E7", { sessionHeld = false }).tx
		end
	end

	-- ExpeditionRun grantor (spec 3.6 (c) steps 10-11): grantKey = runId, the run txId is reused
	-- on every retry, `rejected` only before local acceptance, `committed`/`duplicate` only after
	-- an uncached read shows the op record, otherwise `unknown`.
	function F.grantor(p: any, run: any, clock: () -> number): any
		local calls = {}
		local function grant(grantKey: string, payload: any): string
			table.insert(calls, { grantKey = grantKey, payload = payload, txId = run.txId })
			if grantKey ~= run.runId then
				return "rejected"
			end
			local record = runRecord(p, run)
			if record == "Active" then
				local lots = {}
				for _, lot in ipairs(payload.lots) do
					lots[lot.lotId] = (lots[lot.lotId] or 0) + lot.qty
				end
				local accepted = F.payout(p, run, lots, clock())
				if not accepted.ok then
					return "rejected"
				end
				if F.confirm(p, run) == "confirmed" then
					return "committed"
				end
				return "unknown"
			elseif record == "Extracted" then
				-- Retry after local acceptance: re-save the held state, read again.
				if F.confirm(p, run) == "confirmed" then
					return "duplicate"
				end
				return "unknown"
			end
			return "rejected"
		end
		return grant, calls
	end

	-- Kind (d) commit-point record (spec 5.3) ---------------------------------------------

	-- Pure transform. req: { op = "create" | "commit" | "abort", txId, termsHash, now,
	-- deadline?, preparedAll?, decidedBy? }. Returns the new record or nil (no write).
	-- create only if absent; PREPARED -> COMMITTED only with matching hash, all prepares and
	-- now <= deadline; PREPARED -> ABORTED always; absent -> ABORTED (create-if-absent); a
	-- repeat of the same decision returns the record unchanged; anything else nil.
	function F.commitPointTransform(record: any, req: any): any
		if record == nil then
			if req.op == "create" then
				return {
					SchemaVersion = 1,
					txId = req.txId,
					state = "PREPARED",
					termsHash = req.termsHash,
					createdAt = req.now,
					deadline = req.deadline,
				}
			elseif req.op == "abort" then
				return {
					SchemaVersion = 1,
					txId = req.txId,
					state = "ABORTED",
					createdAt = req.now,
					decidedAt = req.now,
					decidedBy = req.decidedBy or "deadline",
				}
			end
			return nil
		end
		local nextRecord = deepCopy(record)
		if record.state == "PREPARED" then
			if req.op == "create" then
				return if req.termsHash == record.termsHash then nextRecord else nil
			elseif req.op == "commit" then
				if
					req.termsHash ~= record.termsHash
					or req.preparedAll ~= true
					or req.now > record.deadline
				then
					return nil
				end
				nextRecord.state = "COMMITTED"
				nextRecord.decidedAt = req.now
				nextRecord.decidedBy = req.decidedBy or "coordinator"
				return nextRecord
			elseif req.op == "abort" then
				nextRecord.state = "ABORTED"
				nextRecord.decidedAt = req.now
				nextRecord.decidedBy = req.decidedBy or "deadline"
				return nextRecord
			end
			return nil
		end
		if record.state == "COMMITTED" and req.op == "commit" and req.termsHash == record.termsHash then
			return nextRecord
		end
		if record.state == "ABORTED" and req.op == "abort" then
			return nextRecord
		end
		return nil
	end

	-- Separate fake store keyed by txId. `update` runs the transform twice on the same input
	-- (UpdateAsync may re-run it, INV-10/FM-19) and records whether both runs agreed and the
	-- input stayed untouched; it writes only a non-nil result.
	function F.newCommitPointStore(): any
		return { records = {}, writes = 0, impure = 0 }
	end

	function F.updateRecord(store: any, txId: string, req: any): (any, boolean)
		local current = store.records[txId]
		local before = snapshot(current)
		local first = F.commitPointTransform(current, req)
		local second = F.commitPointTransform(current, req)
		if snapshot(first) ~= snapshot(second) or snapshot(current) ~= before then
			store.impure += 1
		end
		if first == nil then
			return deepCopy(current), false
		end
		store.records[txId] = deepCopy(first)
		store.writes += 1
		return deepCopy(first), true
	end

	function F.readRecord(store: any, txId: string): any
		return deepCopy(store.records[txId])
	end

	-- IN_DOUBT is resolved ONLY by a read of the record: COMMITTED -> E6, else E7.
	function F.resolveByRead(tx: any, record: any): any
		local event = if record ~= nil and record.state == "COMMITTED" then "E6" else "E7"
		return core.step(tx, event, {})
	end

	return F
end
