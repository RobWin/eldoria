--!strict
--[[
	Eldoria - Hub hideout stages (pure, PROVISIONAL, session-only; slice A).
	Stages: none -> campfire (the land plot is bought) -> tent -> house. Each stage has a stash grid size.
	No module imports, no Roblox services, no saves, no wiring. The sizes mirror the three stash tiers of the camp
	definitions (a test pins them); this module does not read those definitions.

	  Hideout.new()                      -> state { revision = 0, stage = "none", ledger = {} }
	  Hideout.plan(state, req)           -> { ok = true, state, replayed } | { ok = false, reason }
	  Hideout.grid(stage)                -> gridW, gridH (nil, nil for "none")
	  Hideout.cost(stage)                -> { [itemId] = count } to build that stage, nil for "none" or unknown
	  Hideout.validate(state)            -> ok, detail?   never throws; the one check of a state, also for a stored one
	  req = { opId = string 1..64, expectedRevision = int, toStage = "campfire" | "tent" | "house" }

	The input state is never mutated. The ledger is checked FIRST (same opId and parameters = replay, the
	CURRENT state is returned; different parameters = 'op-id-reused'), then the stage and the revision. A skipped
	stage is 'stage-skip', the current or a lower stage is 'stage-duplicate', a stale revision 'stale-revision'.
	The ledger keeps the last LEDGER_LIMIT outcomes; failed attempts are not recorded.

	validate accepts exactly the fields of State and of its ledger entries. Every entry is older than the state
	(expectedRevision < revision), there are at most as many entries as revisions, and an opId occurs once. The
	ledger need NOT explain the stage: an import raises the stage without an entry and can skip stages.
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
-- Price of building each stage, paid from the inventory with session-only items (owner decision 2026-12-25: materials
-- and gold, no Robux). BanditCoin is the gold item. Cheap TEST values, to be raised later (#20). They are separate from
-- the provisional stash and land costs of the camp definitions.
Hideout.COSTS = table.freeze({
	campfire = table.freeze({ Wood = 6, Stone = 3 }),
	tent = table.freeze({ Wood = 10, WolfPelt = 1, BanditCoin = 4 }),
	house = table.freeze({ Wood = 15, Stone = 10, BanditCoin = 8 }),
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

-- Only call it on a state that passed Hideout.validate (entries are flat then).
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

function Hideout.cost(stage: any): { [string]: number }?
	return if type(stage) == "string" then Hideout.COSTS[stage] else nil
end

local function onlyFields(record: any, known: { [string]: boolean }): boolean
	for key in pairs(record) do
		if type(key) ~= "string" or not known[key] then
			return false
		end
	end
	return true
end

local STATE_FIELDS: { [string]: boolean } = { revision = true, stage = true, ledger = true }
local ENTRY_FIELDS: { [string]: boolean } = { opId = true, toStage = true, expectedRevision = true }

local function inspect(state: any): (boolean, string?)
	if type(state) ~= "table" then
		return false, "state is not a table"
	elseif not onlyFields(state, STATE_FIELDS) then
		return false, "state has an unknown field"
	elseif not isInteger(state.revision) or state.revision < 0 then
		return false, "revision must be an integer >= 0"
	elseif indexOf(state.stage) == nil then
		return false, "stage is unknown"
	elseif type(state.ledger) ~= "table" then
		return false, "ledger must be a list"
	end
	local length = #state.ledger
	if length > Hideout.LEDGER_LIMIT then
		return false, "ledger exceeds " .. Hideout.LEDGER_LIMIT .. " entries"
	elseif length > state.revision then
		return false, "ledger has more entries than revisions"
	end
	local count = 0
	for _ in pairs(state.ledger) do
		count += 1
		if count > length then
			return false, "ledger must be a list"
		end
	end
	local seen: { [string]: boolean } = {}
	for i = 1, length do
		local entry = state.ledger[i]
		local where = "ledger[" .. i .. "]"
		if type(entry) ~= "table" or not onlyFields(entry, ENTRY_FIELDS) then
			return false, where .. " is malformed"
		end
		local opId, target = entry.opId, indexOf(entry.toStage)
		if type(opId) ~= "string" or opId == "" or #opId > Hideout.MAX_OP_ID_LENGTH then
			return false, where .. ".opId is malformed"
		elseif seen[opId] then
			return false, where .. " repeats an opId"
		elseif target == nil or target == 1 then
			return false, where .. ".toStage is not a stage to buy"
		elseif
			not isInteger(entry.expectedRevision)
			or entry.expectedRevision < 0
			or entry.expectedRevision >= state.revision
		then
			return false, where .. ".expectedRevision must be an integer below the revision"
		end
		seen[opId] = true
	end
	return true, nil
end

function Hideout.validate(state: any): (boolean, string?)
	local called, ok, detail = pcall(inspect, state)
	if not called then
		return false, "state cannot be read"
	end
	return ok, detail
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
	if not Hideout.validate(state) then
		return fail("malformed-state")
	end
	for _, entry in ipairs(state.ledger) do
		if entry.opId == req.opId then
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
