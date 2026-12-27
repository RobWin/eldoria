--!strict
--[[
	Eldoria ledger store (issue #12, ADR 0027 slice 3b): holds one ItemLedger record per player in memory. This
	is the ONLY writable place for carried and worn items; the vendor slots are a projection of it. It saves
	nothing. EldoriaSurvivorCorePort builds the one instance, creates and forgets the records; every change goes
	through InventoryGate. Pure: no services, no requires, no Instances, no yields.

	LedgerStore.new(deps) -> Store. deps (all required, asserted):
	  ledger   the ItemLedger module
	  rules    the ledger rules (ItemLedger.makeRules)
	  newId()  -> string, the id source. It must never repeat an id.

	The player key is opaque and never read. Records are frozen: the store hands out the live table, and
	nobody can change it from outside.

	Store:
	  restore(player, record) -> true | false, code
	      Puts a checked deep copy in place (a new player gets ItemLedger.new()). Only the structure is
	      checked, not the item rules, so a changed catalog locks nobody out.
	  forget(player)            drops the record. Every plan made before is stale.
	  record(player) -> the live frozen record, or nil for a player without one
	  snapshot(player) -> a deep copy that may be changed, or nil
	  plan(player, ops) -> token | nil, code, reason?, opIndex?
	      Applies the batch to the current record without storing the result. Codes: no-record and those of
	      ItemLedger.apply. A live change may carry up to ItemLedger.LIVE_MAX_OPS operations.
	      The token is frozen: { player, generation, base, next, deltas }.
	  commit(player, token) -> true | false, code
	      Stores token.next. Refused, without a change: bad-token (not issued by this store, or already
	      used) and stale (another player, a forget or restore since the plan, or another record in place).
	  newId(player) -> an id from the id source that the player's record does not hold, or nil

	Every commit replaces the record table, so of two plans on the same record only the first commits.
	forget and restore raise the generation, so a plan stays stale even if an old table came back.
]]

local LedgerStore = {}

export type Token = { player: any, generation: number, base: any, next: any, deltas: { [string]: number } }
export type Store = {
	restore: (player: any, record: any) -> (boolean, string?),
	forget: (player: any) -> (),
	record: (player: any) -> any,
	snapshot: (player: any) -> any,
	plan: (player: any, ops: any) -> (Token?, string?, string?, number?),
	commit: (player: any, token: any) -> (boolean, string?),
	newId: (player: any) -> string?,
}

local ID_ATTEMPTS = 8

-- Only for records the ledger has accepted: plain and bounded, so the recursion ends.
local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, child in pairs(value) do
		copy[key] = deepCopy(child)
	end
	return copy
end

local function deepFreeze(value: any): any
	if type(value) == "table" and not table.isfrozen(value) then
		for _, child in pairs(value) do
			deepFreeze(child)
		end
		table.freeze(value)
	end
	return value
end

function LedgerStore.new(deps: any): Store
	assert(type(deps) == "table", "deps required")
	local ledger, rules, newId = deps.ledger, deps.rules, deps.newId
	assert(type(ledger) == "table" and type(ledger.apply) == "function", "deps.ledger required")
	assert(type(ledger.counts) == "function", "deps.ledger.counts required")
	assert(type(ledger.LIVE_MAX_OPS) == "number", "deps.ledger.LIVE_MAX_OPS required")
	assert(type(rules) == "table", "deps.rules required")
	assert(type(newId) == "function", "deps.newId required")

	local records: { [any]: any } = {}
	-- One counter for all players, so a generation is never used twice. Weak keys: a player who left is
	-- not kept alive. While a token exists it holds its player, so the entry it needs is still there.
	local counter = 0
	local generations: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any
	local issued: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any

	local function bump(player: any)
		counter += 1
		generations[player] = counter
	end

	local store = {} :: Store

	function store.restore(player: any, record: any): (boolean, string?)
		if player == nil then
			return false, "no-player"
		end
		local counts, code = ledger.counts(record)
		if counts == nil then
			return false, code or "malformed-record"
		end
		records[player] = deepFreeze(deepCopy(record))
		bump(player)
		return true, nil
	end

	function store.forget(player: any)
		if player == nil then
			return
		end
		records[player] = nil
		bump(player)
	end

	function store.record(player: any): any
		return if player == nil then nil else records[player]
	end

	function store.snapshot(player: any): any
		return deepCopy(store.record(player))
	end

	function store.plan(player: any, ops: any): (Token?, string?, string?, number?)
		local base = store.record(player)
		if base == nil then
			return nil, "no-record", nil, nil
		end
		-- Read before the rules run: whatever they do to the store makes this plan stale.
		local generation = generations[player]
		local result = ledger.apply(base, ops, rules, ledger.LIVE_MAX_OPS)
		if not result.ok then
			return nil, result.code, result.reason, result.opIndex
		end
		local token: Token = table.freeze({
			player = player,
			generation = generation,
			base = base,
			next = deepFreeze(result.record),
			deltas = table.freeze(result.deltas),
		})
		issued[token] = true
		return token, nil, nil, nil
	end

	function store.commit(player: any, token: any): (boolean, string?)
		if type(token) ~= "table" or not issued[token] then
			return false, "bad-token"
		end
		if
			token.player ~= player
			or token.generation ~= generations[player]
			or token.base ~= records[player]
		then
			return false, "stale"
		end
		issued[token] = nil
		records[player] = token.next
		return true, nil
	end

	function store.newId(player: any): string?
		local record = store.record(player)
		if record == nil then
			return nil
		end
		local held: { [string]: boolean } = {}
		for _, entry in ipairs(record.entries) do
			held[entry.instanceId] = true
		end
		for _ = 1, ID_ATTEMPTS do
			local id = newId()
			if type(id) == "string" and not held[id] then
				return id
			end
		end
		return nil
	end

	return store
end

return LedgerStore
