--!strict
--[[
	Eldoria - Hub hideout stages (pure, PROVISIONAL, session-only; slice A).
	Stages: none -> campfire (the land plot is bought) -> tent -> house. Each stage has a stash grid size.
	No module imports, no Roblox services, no saves, no wiring. The sizes mirror the three stash tiers of the camp
	definitions (a test pins them); this module does not read those definitions.

	  Hideout.new()                      -> state { revision = 0, stage = "none", ledger = {} }
	  Hideout.plan(state, req)           -> { ok = true, state, replayed } | { ok = false, reason }
	  Hideout.grid(stage)                -> gridW, gridH (nil, nil for "none")
	  req = { opId = string 1..64, expectedRevision = int, toStage = "campfire" | "tent" | "house" }

	The input state is never mutated. The ledger is checked FIRST (same opId and parameters = replay, the
	CURRENT state is returned; different parameters = 'op-id-reused'), then the stage and the revision. A skipped
	stage is 'stage-skip', the current or a lower stage is 'stage-duplicate', a stale revision 'stale-revision'.
	The ledger keeps the last LEDGER_LIMIT outcomes; failed attempts are not recorded.
]]

export type State = {
	revision: number,
	stage: string,
	ledger: { { opId: string, toStage: string, expectedRevision: number } },
}

local Hideout = {}

Hideout.STAGES = table.freeze({ "none", "campfire", "tent", "house" })
Hideout.LEDGER_LIMIT = 32
Hideout.MAX_OP_ID_LENGTH = 64
Hideout.GRIDS = table.freeze({
	campfire = table.freeze({ 10, 15 }),
	tent = table.freeze({ 10, 24 }),
	house = table.freeze({ 10, 36 }),
})

local function indexOf(stage: any): number?
	return table.find(Hideout.STAGES :: { any }, stage)
end

local function isInteger(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge and n % 1 == 0
end

local function fail(reason: string): any
	return { ok = false, reason = reason }
end

local function copyState(state: State): State
	local ledger = {}
	for _, entry in ipairs(state.ledger) do
		table.insert(ledger, table.clone(entry))
	end
	return { revision = state.revision, stage = state.stage, ledger = ledger }
end

function Hideout.new(): State
	return { revision = 0, stage = "none", ledger = {} }
end

function Hideout.grid(stage: any): (number?, number?)
	local size = if type(stage) == "string" then Hideout.GRIDS[stage] else nil
	if size == nil then
		return nil, nil
	end
	return size[1], size[2]
end

local function validState(state: any): boolean
	if type(state) ~= "table" or not isInteger(state.revision) or state.revision < 0 then
		return false
	end
	if indexOf(state.stage) == nil or type(state.ledger) ~= "table" then
		return false
	end
	return #state.ledger <= Hideout.LEDGER_LIMIT
end

function Hideout.plan(state: any, req: any): any
	if type(req) ~= "table" then
		return fail("invalid-request")
	end
	if type(req.opId) ~= "string" or req.opId == "" or #req.opId > Hideout.MAX_OP_ID_LENGTH then
		return fail("invalid-op-id")
	end
	if not isInteger(req.expectedRevision) or req.expectedRevision < 0 then
		return fail("invalid-revision")
	end
	local target = indexOf(req.toStage)
	if target == nil or target == 1 then
		return fail("invalid-stage")
	end
	if not validState(state) then
		return fail("malformed-state")
	end
	for _, entry in ipairs(state.ledger) do
		if type(entry) == "table" and entry.opId == req.opId then
			if entry.toStage == req.toStage and entry.expectedRevision == req.expectedRevision then
				return { ok = true, state = copyState(state), replayed = true }
			end
			return fail("op-id-reused")
		end
	end
	if req.expectedRevision ~= state.revision then
		return fail("stale-revision")
	end
	local current = indexOf(state.stage) :: number
	if target <= current then
		return fail("stage-duplicate")
	elseif target ~= current + 1 then
		return fail("stage-skip")
	end
	local out = copyState(state)
	out.stage = req.toStage
	out.revision = state.revision + 1
	table.insert(
		out.ledger,
		{ opId = req.opId, toStage = req.toStage, expectedRevision = req.expectedRevision }
	)
	while #out.ledger > Hideout.LEDGER_LIMIT do
		table.remove(out.ledger, 1)
	end
	return { ok = true, state = out, replayed = false }
end

return table.freeze(Hideout)
