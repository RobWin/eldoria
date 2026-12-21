--!strict
-- Lune-only cases for the pure ExpeditionRun state machine (issue #3 slice 1; not mapped into
-- the Studio engine tests). The grantor is a fake; no real grant or persistence is exercised.
type Lot = { lotId: string, qty: number }
type Payload = { runId: string, ownerId: any, lots: { Lot } }
type Result = {
	ok: boolean,
	state: string,
	code: string?,
	grant: string?,
	pending: boolean?,
	lost: { Lot }?,
	granted: { Lot }?,
	replayed: boolean?,
}
type Snapshot = {
	runId: string,
	ownerId: any,
	state: string,
	loot: { Lot },
	grantPending: boolean,
	inFlight: boolean,
	payload: Payload?,
	granted: { Lot }?,
	lost: { Lot }?,
}
type Run = {
	addRunLoot: (Run, any, any, any) -> Result,
	beginExtract: (Run, any) -> Result,
	cancelExtract: (Run, any) -> Result,
	completeExtract: (Run, any, any) -> Result,
	markDead: (Run, any) -> Result,
	suspend: (Run, any) -> Result,
	resume: (Run, any) -> Result,
	getState: (Run) -> string,
	isGrantPending: (Run) -> boolean,
	snapshot: (Run) -> Snapshot,
}
type Module = {
	new: (any, any) -> (Run?, string?),
	isValidRunId: (any) -> boolean,
}
type Case = { name: string, run: (Module) -> () }

local RUN_ID = "{0F8FAD5B-D9CB-469F-A165-70867728950E}"
local OWNER = 4242

local function make(mod: Module): Run
	local run, err = mod.new(RUN_ID, OWNER)
	assert(run ~= nil and err == nil, "valid run expected")
	return run :: Run
end

local function fixed(outcome: string): (string, Payload) -> string
	return function(_key: string, _payload: Payload): string
		return outcome
	end
end

local function lotsEqual(a: { Lot }, b: { Lot }): boolean
	if #a ~= #b then
		return false
	end
	for i = 1, #a do
		if a[i].lotId ~= b[i].lotId or a[i].qty ~= b[i].qty then
			return false
		end
	end
	return true
end

local function total(lots: { Lot }?): number
	local sum = 0
	for _, lot in ipairs(lots or {}) do
		sum += lot.qty
	end
	return sum
end

local function expectRefused(res: Result, code: string, state: string)
	assert(res.ok == false, "expected refusal " .. code)
	assert(res.code == code, "expected code " .. code .. ", got " .. tostring(res.code))
	assert(res.state == state, "expected state " .. state .. ", got " .. res.state)
end

local function pendingRun(mod: Module): Run
	local run = make(mod)
	assert(run:addRunLoot("a1", "ore", 3).ok, 'expected run:addRunLoot("a1", "ore", 3).ok')
	assert(run:beginExtract("b1").ok, 'expected run:beginExtract("b1").ok')
	local res = run:completeExtract("c1", fixed("unknown"))
	expectRefused(res, "grant_unknown", "Extracting")
	assert(
		res.pending == true and run:isGrantPending(),
		"expected res.pending == true and run:isGrantPending()"
	)
	return run
end

local cases: { Case } = {
	{
		name = "ExpeditionRun: runId must be a non-empty GUID and owner present",
		run = function(mod)
			local badIds: { any } = { "", "run-1", "{0F8FAD5B-D9CB-469F-A165-70867728950E", 42, false }
			for _, bad in ipairs(badIds) do
				local run, err = mod.new(bad, OWNER)
				assert(run == nil and err == "invalid_run_id", "rejects runId " .. tostring(bad))
			end
			local noRun, noId = mod.new(nil, OWNER)
			assert(
				noRun == nil and noId == "invalid_run_id",
				'expected noRun == nil and noId == "invalid_run_id"'
			)
			local noOwner, ownerErr = mod.new(RUN_ID, nil)
			assert(
				noOwner == nil and ownerErr == "invalid_owner_id",
				'expected noOwner == nil and ownerErr == "invalid_owner_id"'
			)
			assert(
				mod.isValidRunId("0f8fad5b-d9cb-469f-a165-70867728950e"),
				'expected mod.isValidRunId("0f8fad5b-d9cb-469f-a165-70867728950e")'
			)
			local run = make(mod)
			local snap = run:snapshot()
			assert(
				snap.runId == RUN_ID and snap.ownerId == OWNER and snap.state == "Deployed",
				'expected snap.runId == RUN_ID and snap.ownerId == OWNER and snap.state == "Deployed"'
			)
		end,
	},
	{
		name = "ExpeditionRun: legal transitions",
		run = function(mod)
			local run = make(mod)
			assert(run:suspend("s1").state == "Suspended", 'expected run:suspend("s1").state == "Suspended"')
			assert(run:resume("r1").state == "Deployed", 'expected run:resume("r1").state == "Deployed"')
			assert(
				run:beginExtract("b1").state == "Extracting",
				'expected run:beginExtract("b1").state == "Extracting"'
			)
			assert(
				run:cancelExtract("x1").state == "Deployed",
				'expected run:cancelExtract("x1").state == "Deployed"'
			)
			assert(
				run:beginExtract("b2").state == "Extracting",
				'expected run:beginExtract("b2").state == "Extracting"'
			)
			local done = run:completeExtract("c1", fixed("committed"))
			assert(
				done.ok and done.state == "Extracted" and done.grant == "committed",
				'expected done.ok and done.state == "Extracted" and done.grant == "committed"'
			)
			assert(run:getState() == "Extracted", 'expected run:getState() == "Extracted"')
		end,
	},
	{
		name = "ExpeditionRun: illegal transitions return errors without state change",
		run = function(mod)
			local run = make(mod)
			expectRefused(run:cancelExtract("x1"), "illegal_transition", "Deployed")
			expectRefused(run:resume("r1"), "illegal_transition", "Deployed")
			expectRefused(run:completeExtract("c1", fixed("committed")), "illegal_transition", "Deployed")
			assert(run:suspend("s1").ok, 'expected run:suspend("s1").ok')
			expectRefused(run:beginExtract("b1"), "illegal_transition", "Suspended")
			expectRefused(run:suspend("s2"), "illegal_transition", "Suspended")
			expectRefused(run:addRunLoot("a1", "ore", 1), "illegal_transition", "Suspended")
			assert(
				run:resume("r2").ok and run:beginExtract("b2").ok,
				'expected run:resume("r2").ok and run:beginExtract("b2").ok'
			)
			expectRefused(run:suspend("s3"), "illegal_transition", "Extracting")
			expectRefused(run:beginExtract("b3"), "illegal_transition", "Extracting")
			expectRefused(run:resume("r3"), "illegal_transition", "Extracting")
			expectRefused(run:completeExtract("c2", "not a function"), "invalid_grantor", "Extracting")
			expectRefused(run:addRunLoot(nil, "ore", 1), "invalid_op_id", "Extracting")
			expectRefused(run:markDead(""), "invalid_op_id", "Extracting")
			assert(run:getState() == "Extracting", 'expected run:getState() == "Extracting"')
		end,
	},
	{
		name = "ExpeditionRun: addRunLoot validates lot ids and positive integer quantities",
		run = function(mod)
			local run = make(mod)
			expectRefused(run:addRunLoot("a1", "", 1), "invalid_lot", "Deployed")
			expectRefused(run:addRunLoot("a2", 7, 1), "invalid_lot", "Deployed")
			local badQtys: { any } = { 0, -1, 1.5, 0 / 0, math.huge, "3" }
			for i, qty in ipairs(badQtys) do
				expectRefused(run:addRunLoot("q" .. i, "ore", qty), "invalid_qty", "Deployed")
			end
			assert(run:addRunLoot("ok1", "ore", 2).ok, 'expected run:addRunLoot("ok1", "ore", 2).ok')
			assert(run:addRunLoot("ok2", "ore", 5).ok, 'expected run:addRunLoot("ok2", "ore", 5).ok')
			assert(run:addRunLoot("ok3", "gem", 1).ok, 'expected run:addRunLoot("ok3", "gem", 1).ok')
			assert(
				lotsEqual(run:snapshot().loot, { { lotId = "gem", qty = 1 }, { lotId = "ore", qty = 7 } }),
				'expected lotsEqual(run:snapshot().loot, { { lotId = "gem", qty = 1 }, { lotId = "ore", qty = 7 } })'
			)
		end,
	},
	{
		name = "ExpeditionRun: repeated opId returns first result with no effect",
		run = function(mod)
			local run = make(mod)
			local first = run:addRunLoot("a1", "ore", 2)
			local again = run:addRunLoot("a1", "ore", 2)
			assert(
				first.ok and again.ok and again.replayed == true and first.replayed == nil,
				"expected first.ok and again.ok and again.replayed == true and first.replayed == nil"
			)
			assert(
				lotsEqual(run:snapshot().loot, { { lotId = "ore", qty = 2 } }),
				'expected lotsEqual(run:snapshot().loot, { { lotId = "ore", qty = 2 } })'
			)
			-- Reusing the opId for a different request still replays the first result.
			local other = run:addRunLoot("a1", "gem", 9)
			assert(other.ok and other.replayed == true, "expected other.ok and other.replayed == true")
			assert(
				lotsEqual(run:snapshot().loot, { { lotId = "ore", qty = 2 } }),
				'expected lotsEqual(run:snapshot().loot, { { lotId = "ore", qty = 2 } })'
			)
			assert(run:suspend("s1").ok, 'expected run:suspend("s1").ok')
			assert(run:resume("r1").ok, 'expected run:resume("r1").ok')
			local replayedSuspend = run:suspend("s1")
			assert(
				replayedSuspend.replayed == true and replayedSuspend.state == "Suspended",
				'expected replayedSuspend.replayed == true and replayedSuspend.state == "Suspended"'
			)
			assert(run:getState() == "Deployed", "replay must not re-apply suspend")
			local refused = run:resume("r2")
			expectRefused(refused, "illegal_transition", "Deployed")
			assert(run:suspend("s2").ok, 'expected run:suspend("s2").ok')
			local replayedRefusal = run:resume("r2")
			assert(
				replayedRefusal.ok == false and replayedRefusal.replayed == true,
				"expected replayedRefusal.ok == false and replayedRefusal.replayed == true"
			)
			assert(run:getState() == "Suspended", "recorded refusal must not apply later")
		end,
	},
	{
		name = "ExpeditionRun: grant committed sends runId key and frozen payload",
		run = function(mod)
			local run = make(mod)
			assert(run:addRunLoot("a1", "ore", 3).ok, 'expected run:addRunLoot("a1", "ore", 3).ok')
			assert(run:addRunLoot("a2", "gem", 1).ok, 'expected run:addRunLoot("a2", "gem", 1).ok')
			assert(run:beginExtract("b1").ok, 'expected run:beginExtract("b1").ok')
			local seenKey, seenPayload = nil :: string?, nil :: Payload?
			local calls = 0
			local res = run:completeExtract("c1", function(key: string, payload: Payload): string
				calls += 1
				seenKey, seenPayload = key, payload
				return "committed"
			end)
			assert(
				res.ok and res.state == "Extracted" and res.grant == "committed",
				'expected res.ok and res.state == "Extracted" and res.grant == "committed"'
			)
			assert(calls == 1 and seenKey == RUN_ID, "expected calls == 1 and seenKey == RUN_ID")
			local p = seenPayload :: Payload
			assert(
				p.runId == RUN_ID and p.ownerId == OWNER,
				"expected p.runId == RUN_ID and p.ownerId == OWNER"
			)
			assert(
				lotsEqual(p.lots, { { lotId = "gem", qty = 1 }, { lotId = "ore", qty = 3 } }),
				'expected lotsEqual(p.lots, { { lotId = "gem", qty = 1 }, { lotId = "ore", qty = 3 } })'
			)
			assert(
				table.isfrozen(p :: any) and table.isfrozen(p.lots :: any),
				"expected table.isfrozen(p :: any) and table.isfrozen(p.lots :: any)"
			)
			assert(
				lotsEqual(res.granted :: { Lot }, p.lots),
				"expected lotsEqual(res.granted :: { Lot }, p.lots)"
			)
			local snap = run:snapshot()
			assert(
				#snap.loot == 0 and snap.grantPending == false,
				"expected #snap.loot == 0 and snap.grantPending == false"
			)
		end,
	},
	{
		name = "ExpeditionRun: duplicate grant on same runId counts as already granted",
		run = function(mod)
			local run = make(mod)
			assert(
				run:addRunLoot("a1", "ore", 1).ok and run:beginExtract("b1").ok,
				'expected run:addRunLoot("a1", "ore", 1).ok and run:beginExtract("b1").ok'
			)
			local res = run:completeExtract("c1", fixed("duplicate"))
			assert(
				res.ok and res.state == "Extracted" and res.grant == "duplicate",
				'expected res.ok and res.state == "Extracted" and res.grant == "duplicate"'
			)
			assert(not run:isGrantPending(), "expected not run:isGrantPending()")
		end,
	},
	{
		name = "ExpeditionRun: unknown grant then retry committed",
		run = function(mod)
			local run = pendingRun(mod)
			-- The same opId may be retried: unknown outcomes are not recorded.
			local retry = run:completeExtract("c1", fixed("committed"))
			assert(
				retry.ok and retry.state == "Extracted" and retry.replayed == nil,
				'expected retry.ok and retry.state == "Extracted" and retry.replayed == nil'
			)
			assert(not run:isGrantPending(), "expected not run:isGrantPending()")
			local run2 = pendingRun(mod)
			local retry2 = run2:completeExtract("c2", fixed("duplicate"))
			assert(
				retry2.ok and retry2.state == "Extracted",
				'expected retry2.ok and retry2.state == "Extracted"'
			)
		end,
	},
	{
		name = "ExpeditionRun: unknown grant then markDead refused",
		run = function(mod)
			local run = pendingRun(mod)
			expectRefused(run:markDead("d1"), "grant_pending", "Extracting")
			assert(
				run:isGrantPending() and lotsEqual(run:snapshot().loot, { { lotId = "ore", qty = 3 } }),
				'expected run:isGrantPending() and lotsEqual(run:snapshot().loot, { { lotId = "ore", qty = 3 } })'
			)
		end,
	},
	{
		name = "ExpeditionRun: unknown grant then suspend and resume refused",
		run = function(mod)
			local run = pendingRun(mod)
			expectRefused(run:suspend("s1"), "grant_pending", "Extracting")
			expectRefused(run:resume("r1"), "grant_pending", "Extracting")
			expectRefused(run:beginExtract("b2"), "grant_pending", "Extracting")
			assert(
				run:getState() == "Extracting" and run:isGrantPending(),
				'expected run:getState() == "Extracting" and run:isGrantPending()'
			)
		end,
	},
	{
		name = "ExpeditionRun: unknown grant then cancel and addRunLoot refused",
		run = function(mod)
			local run = pendingRun(mod)
			expectRefused(run:cancelExtract("x1"), "grant_pending", "Extracting")
			expectRefused(run:addRunLoot("a9", "gem", 1), "grant_pending", "Extracting")
			assert(run:getState() == "Extracting", 'expected run:getState() == "Extracting"')
			-- Pending refusals are transient: once resolved the same opId is evaluated anew.
			assert(
				run:completeExtract("c2", fixed("committed")).ok,
				'expected run:completeExtract("c2", fixed("committed")).ok'
			)
			local after = run:cancelExtract("x1")
			assert(
				after.replayed == true and after.state == "Extracted",
				'expected after.replayed == true and after.state == "Extracted"'
			)
		end,
	},
	{
		name = "ExpeditionRun: definite rejection stays Extracting, not pending, payload frozen",
		run = function(mod)
			local run = make(mod)
			assert(
				run:addRunLoot("a1", "ore", 2).ok and run:beginExtract("b1").ok,
				'expected run:addRunLoot("a1", "ore", 2).ok and run:beginExtract("b1").ok'
			)
			local res = run:completeExtract("c1", fixed("rejected"))
			expectRefused(res, "grant_rejected", "Extracting")
			assert(
				res.grant == "rejected" and not run:isGrantPending(),
				'expected res.grant == "rejected" and not run:isGrantPending()'
			)
			local snap = run:snapshot()
			assert(
				snap.payload ~= nil
					and lotsEqual((snap.payload :: Payload).lots, { { lotId = "ore", qty = 2 } }),
				"rejected grant keeps the frozen payload"
			)
			expectRefused(run:addRunLoot("a2", "ore", 1), "payload_frozen", "Extracting")
			-- The rejection is recorded under its opId.
			local again = run:completeExtract("c1", fixed("committed"))
			assert(
				again.ok == false and again.replayed == true and run:getState() == "Extracting",
				'expected again.ok == false and again.replayed == true and run:getState() == "Extracting"'
			)
			-- Cancel is allowed again; the payload stays frozen.
			assert(run:cancelExtract("x1").ok, 'expected run:cancelExtract("x1").ok')
			expectRefused(run:addRunLoot("a3", "gem", 1), "payload_frozen", "Deployed")
		end,
	},
	{
		name = "ExpeditionRun: throwing grantor counts as unknown",
		run = function(mod)
			local run = make(mod)
			assert(run:beginExtract("b1").ok, 'expected run:beginExtract("b1").ok')
			local res = run:completeExtract("c1", function(_k: string, _p: Payload): string
				error("store timeout")
			end)
			expectRefused(res, "grant_unknown", "Extracting")
			assert(run:isGrantPending(), "expected run:isGrantPending()")
			local odd = run:completeExtract("c2", fixed("maybe"))
			expectRefused(odd, "grant_unknown", "Extracting")
			assert(
				run:completeExtract("c3", fixed("committed")).ok,
				'expected run:completeExtract("c3", fixed("committed")).ok'
			)
		end,
	},
	{
		name = "ExpeditionRun: concurrent completeExtract returns pending while in flight",
		run = function(mod)
			local run = make(mod)
			assert(
				run:addRunLoot("a1", "ore", 1).ok and run:beginExtract("b1").ok,
				'expected run:addRunLoot("a1", "ore", 1).ok and run:beginExtract("b1").ok'
			)
			local inner: Result? = nil
			local innerDead: Result? = nil
			local calls = 0
			local grantor
			grantor = function(_k: string, _p: Payload): string
				calls += 1
				inner = run:completeExtract("c2", grantor)
				innerDead = run:markDead("d1")
				assert(run:snapshot().inFlight == true, "expected run:snapshot().inFlight == true")
				return "committed"
			end
			local outer = run:completeExtract("c1", grantor)
			assert(calls == 1, "grantor must run once")
			local i = inner :: Result
			assert(
				i.ok == false and i.code == "grant_in_flight" and i.pending == true,
				'expected i.ok == false and i.code == "grant_in_flight" and i.pending == true'
			)
			expectRefused(innerDead :: Result, "grant_in_flight", "Extracting")
			assert(
				outer.ok and outer.state == "Extracted",
				'expected outer.ok and outer.state == "Extracted"'
			)
			assert(run:snapshot().inFlight == false, "expected run:snapshot().inFlight == false")
		end,
	},
	{
		name = "ExpeditionRun: frozen payload is identical across retries",
		run = function(mod)
			local run = make(mod)
			assert(
				run:addRunLoot("a1", "ore", 4).ok and run:beginExtract("b1").ok,
				'expected run:addRunLoot("a1", "ore", 4).ok and run:beginExtract("b1").ok'
			)
			local seen: { Payload } = {}
			local outcomes = { "unknown", "unknown", "committed" }
			local grantor = function(_k: string, payload: Payload): string
				table.insert(seen, payload)
				return outcomes[#seen]
			end
			assert(
				not run:completeExtract("c1", grantor).ok,
				'expected not run:completeExtract("c1", grantor).ok'
			)
			expectRefused(run:addRunLoot("a2", "ore", 1), "grant_pending", "Extracting")
			assert(
				not run:completeExtract("c2", grantor).ok,
				'expected not run:completeExtract("c2", grantor).ok'
			)
			assert(run:completeExtract("c3", grantor).ok, 'expected run:completeExtract("c3", grantor).ok')
			assert(
				#seen == 3 and seen[1] == seen[2] and seen[2] == seen[3],
				"expected #seen == 3 and seen[1] == seen[2] and seen[2] == seen[3]"
			)
			assert(
				lotsEqual(seen[3].lots, { { lotId = "ore", qty = 4 } }),
				'expected lotsEqual(seen[3].lots, { { lotId = "ore", qty = 4 } })'
			)
			assert(not pcall(function()
				(seen[1].lots :: any)[1] = { lotId = "ore", qty = 99 }
			end), "payload must be frozen")
		end,
	},
	{
		name = "ExpeditionRun: death returns lost run loot from Deployed, Extracting and Suspended",
		run = function(mod)
			for _, setup in ipairs({ "Deployed", "Extracting", "Suspended" }) do
				local run = make(mod)
				assert(
					run:addRunLoot("a1", "ore", 2).ok and run:addRunLoot("a2", "gem", 1).ok,
					'expected run:addRunLoot("a1", "ore", 2).ok and run:addRunLoot("a2", "gem", 1).ok'
				)
				if setup == "Extracting" then
					assert(run:beginExtract("b1").ok, 'expected run:beginExtract("b1").ok')
				elseif setup == "Suspended" then
					assert(run:suspend("s1").ok, 'expected run:suspend("s1").ok')
				end
				local res = run:markDead("d1")
				assert(res.ok and res.state == "Dead", setup)
				assert(
					lotsEqual(res.lost :: { Lot }, { { lotId = "gem", qty = 1 }, { lotId = "ore", qty = 2 } })
				)
				local snap = run:snapshot()
				assert(
					#snap.loot == 0 and snap.granted == nil,
					"expected #snap.loot == 0 and snap.granted == nil"
				)
			end
		end,
	},
	{
		name = "ExpeditionRun: death during extract after a rejected grant loses the frozen payload",
		run = function(mod)
			local run = make(mod)
			assert(
				run:addRunLoot("a1", "ore", 2).ok and run:beginExtract("b1").ok,
				'expected run:addRunLoot("a1", "ore", 2).ok and run:beginExtract("b1").ok'
			)
			assert(
				run:completeExtract("c1", fixed("rejected")).code == "grant_rejected",
				'expected run:completeExtract("c1", fixed("rejected")).code == "grant_rejected"'
			)
			local res = run:markDead("d1")
			assert(res.ok and res.state == "Dead", 'expected res.ok and res.state == "Dead"')
			assert(
				lotsEqual(res.lost :: { Lot }, { { lotId = "ore", qty = 2 } }),
				'expected lotsEqual(res.lost :: { Lot }, { { lotId = "ore", qty = 2 } })'
			)
		end,
	},
	{
		name = "ExpeditionRun: suspend and resume keep run loot",
		run = function(mod)
			local run = make(mod)
			assert(run:addRunLoot("a1", "ore", 2).ok, 'expected run:addRunLoot("a1", "ore", 2).ok')
			assert(
				run:suspend("s1").ok and run:getState() == "Suspended",
				'expected run:suspend("s1").ok and run:getState() == "Suspended"'
			)
			assert(
				run:resume("r1").ok and run:getState() == "Deployed",
				'expected run:resume("r1").ok and run:getState() == "Deployed"'
			)
			assert(
				lotsEqual(run:snapshot().loot, { { lotId = "ore", qty = 2 } }),
				'expected lotsEqual(run:snapshot().loot, { { lotId = "ore", qty = 2 } })'
			)
			assert(run:addRunLoot("a2", "ore", 1).ok, 'expected run:addRunLoot("a2", "ore", 1).ok')
		end,
	},
	{
		name = "ExpeditionRun: post-terminal requests return the recorded outcome",
		run = function(mod)
			local run = make(mod)
			assert(
				run:addRunLoot("a1", "ore", 1).ok and run:beginExtract("b1").ok,
				'expected run:addRunLoot("a1", "ore", 1).ok and run:beginExtract("b1").ok'
			)
			local done = run:completeExtract("c1", fixed("committed"))
			local calls = 0
			local counting = function(_k: string, _p: Payload): string
				calls += 1
				return "committed"
			end
			local requests: { () -> Result } = {
				function()
					return run:completeExtract("c9", counting)
				end,
				function()
					return run:markDead("d1")
				end,
				function()
					return run:addRunLoot("a2", "gem", 5)
				end,
				function()
					return run:cancelExtract("x1")
				end,
				function()
					return run:suspend("s1")
				end,
				function()
					return run:resume("r1")
				end,
				function()
					return run:beginExtract("b2")
				end,
			}
			for _, req in ipairs(requests) do
				local res = req()
				assert(
					res.ok == done.ok and res.state == "Extracted" and res.grant == "committed",
					'expected res.ok == done.ok and res.state == "Extracted" and res.grant == "committed"'
				)
				assert(res.replayed == true, "expected res.replayed == true")
			end
			assert(
				calls == 0 and run:getState() == "Extracted",
				'expected calls == 0 and run:getState() == "Extracted"'
			)

			local dead = make(mod)
			assert(dead:addRunLoot("a1", "ore", 2).ok, 'expected dead:addRunLoot("a1", "ore", 2).ok')
			local first = dead:markDead("d1")
			local second = dead:markDead("d2")
			assert(
				second.replayed == true and lotsEqual(second.lost :: { Lot }, first.lost :: { Lot }),
				"expected second.replayed == true and lotsEqual(second.lost :: { Lot }, first.lost :: { Lot })"
			)
			dead:beginExtract("b1")
			local late = dead:completeExtract("c1", counting)
			assert(
				late.state == "Dead" and late.replayed == true and calls == 0,
				'expected late.state == "Dead" and late.replayed == true and calls == 0'
			)
		end,
	},
	{
		name = "ExpeditionRun: conservation collected = granted + lost + remaining",
		run = function(mod)
			local function check(run: Run, collected: number)
				local snap = run:snapshot()
				local sum = total(snap.granted) + total(snap.lost) + total(snap.loot)
				assert(sum == collected, string.format("collected %d, accounted %d", collected, sum))
			end
			-- Extract path with an unknown retry and a duplicate replayed pickup opId.
			local a = make(mod)
			local collected = 0
			for i, qty in ipairs({ 3, 1, 4, 1, 5 }) do
				if a:addRunLoot("a" .. i, "lot" .. (i % 2), qty).ok then
					collected += qty
				end
				check(a, collected)
			end
			assert(
				a:addRunLoot("a1", "lot1", 3).replayed == true,
				'expected a:addRunLoot("a1", "lot1", 3).replayed == true'
			)
			check(a, collected)
			assert(a:beginExtract("b1").ok, 'expected a:beginExtract("b1").ok')
			assert(
				not a:completeExtract("c1", fixed("unknown")).ok,
				'expected not a:completeExtract("c1", fixed("unknown")).ok'
			)
			check(a, collected)
			assert(
				a:completeExtract("c2", fixed("committed")).ok,
				'expected a:completeExtract("c2", fixed("committed")).ok'
			)
			check(a, collected)
			assert(
				total(a:snapshot().granted) == collected and total(a:snapshot().lost) == 0,
				"expected total(a:snapshot().granted) == collected and total(a:snapshot().lost) == 0"
			)
			-- Death path.
			local b = make(mod)
			assert(
				b:addRunLoot("a1", "ore", 6).ok and b:addRunLoot("a2", "gem", 2).ok,
				'expected b:addRunLoot("a1", "ore", 6).ok and b:addRunLoot("a2", "gem", 2).ok'
			)
			check(b, 8)
			assert(b:markDead("d1").ok, 'expected b:markDead("d1").ok')
			check(b, 8)
			assert(
				total(b:snapshot().lost) == 8 and total(b:snapshot().granted) == 0,
				"expected total(b:snapshot().lost) == 8 and total(b:snapshot().granted) == 0"
			)
		end,
	},
}

return cases
