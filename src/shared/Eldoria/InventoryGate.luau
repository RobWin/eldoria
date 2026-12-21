--!strict
-- Pure capacity gate for the vendored SurvivorCore Inventory (slice G2b-1 of docs/INVENTORY-DESIGN.md).
-- No Roblox types, no services, no remotes, no yields (no task/wait): it only holds one GridOwner
-- state per player key. WIRED since G2b-2b-1: the SurvivorCore Port creates one gate in Port.start and
-- installs it with Inventory.setCapacityGate; InventoryGrants (pure) runs the Port's grant logic on it.
--
-- Roles
--   * The vendor Inventory stays the single COUNT ledger (Inventory.getQty).
--   * This gate is the single CAPACITY authority: a grid with footprints. FULL REFUSES; there is no
--     hidden overflow. The gate never writes counts; it only answers "does it fit" and remembers the
--     layout that results from a committed vendor mutation.
--   * Invariant (checkInvariant): per item id, the grid total equals the vendor count.
--
-- Dependency injection (same pattern as GridOwner's ctx.gridInventory): shared modules do not
-- require each other under the Lune loader, so the caller passes the real modules in ctx:
--   { gridOwner = GridOwner, gridInventory = GridInventory, defs = ItemData.Get-like (id -> Def?),
--     newId = () -> string, width = number?, height = number? }
-- ctx.defs / ctx.newId / ctx.width / ctx.height are forwarded to GridOwner unchanged.
--
-- The player key is opaque: any value usable as a table key (a Player, a user id). It is never read
-- (no attributes, no members) and the gate keeps a strong reference until forget(player).
--
-- Semantics
--   * plan(player, op) NEVER mutates. op is { kind = "add" | "remove", itemId = string, n = integer >= 1 }.
--     Returns (planned, nil) on success or (nil, code) on refusal. Codes: "full" (an add does not
--     fit as a WHOLE), "insufficient" (a remove asks for more than the grid holds), "bad-op",
--     "bad-amount", "unknown-item", "secured_unsupported".
--   * commit(player, planned) applies a planned op. Returns (true, nil) or (false, "stale") when the
--     player's state changed since the plan (revision check by state identity), when the plan was
--     made for ANOTHER player key, or when the player was forgotten after the plan: the caller must
--     treat that as a refusal and undo whatever it already wrote. A refused plan has no commit.
--   * fitCount(player, itemId, wanted) -> how many of `wanted` units fit right now (0..wanted),
--     without mutation. fitCount == wanted exactly when an all-or-nothing add of `wanted` would be
--     planned OK; planning an add of fitCount units always succeeds.
--   * canAcceptBasket(player, basket, alsoRemoving?) -> boolean: pure whole-basket check
--     (GridOwner.canAcceptBasket semantics: footprints, merging into existing stacks, alsoRemoving
--     is taken out first). addOrder(basket) -> ids in the deterministic add order (larger footprint
--     first, then itemId; the same order as GridOwner.simulate). loadSplit(counts) ->
--     (fitting, overflow, code): what a rebuild would place and what would overflow, without
--     touching any player state.
--   * reset(player) empties the grid (vendor clearAll). forget(player) drops the entry (cleanup).
--   * rebuild(player, counts) replaces the grid with GridOwner.fromCounts (larger footprint first,
--     then item id). Returns (overflow, code): overflow lists the counts that did NOT fit (or are
--     unknown); the CALLER decides what to do with them (this gate keeps no overflow ledger). On a
--     malformed ledger the state is left unchanged and code is set.
--   * snapshot(player) / restore(player, snapshot): the immutable GridOwner state, so a rollback is
--     "put the old state back".
--   * checkInvariant(player, getQty, extraIds?) -> (ok, differences, gridCode): compares the grid
--     total with getQty(itemId) for every id in the grid plus the optional extraIds (ids the vendor
--     may hold that the grid does not).
--   * totals(player) -> { [itemId] = count } over the grid.
--
-- Not covered by design: secured stacks (G2 rule), item weight (items weigh 0), equipment (it never
-- occupies grid cells).

export type Op = { kind: string, itemId: string, n: number }
export type Planned = {
	kind: string,
	itemId: string,
	n: number,
	base: any,
	next: any,
	player: any,
	generation: number,
}
export type Ctx = {
	gridOwner: any,
	gridInventory: any,
	defs: (itemId: string) -> any?,
	newId: () -> string,
	width: number?,
	height: number?,
}

export type Gate = {
	plan: (player: any, op: Op) -> (Planned?, string?),
	commit: (player: any, planned: Planned) -> (boolean, string?),
	fitCount: (player: any, itemId: string, wanted: number) -> number,
	canAcceptBasket: (
		player: any,
		basket: { [string]: number },
		alsoRemoving: { [string]: number }?
	) -> boolean,
	addOrder: (basket: { [string]: number }) -> { string },
	loadSplit: (counts: { [string]: number }) -> ({ [string]: number }, { [string]: number }, string?),
	reset: (player: any) -> (),
	forget: (player: any) -> (),
	rebuild: (player: any, counts: { [string]: number }) -> ({ [string]: number }, string?),
	snapshot: (player: any) -> any,
	restore: (player: any, snapshot: any) -> (),
	totals: (player: any) -> { [string]: number },
	checkInvariant: (
		player: any,
		getQty: (itemId: string) -> number,
		extraIds: { string }?
	) -> (boolean, { any }, string?),
}

local InventoryGate = {}

InventoryGate.DEFAULT_WIDTH = 10
InventoryGate.DEFAULT_HEIGHT = 6

local function isInt(value: any): boolean
	return type(value) == "number" and value == math.floor(value) and value > -math.huge and value < math.huge
end

function InventoryGate.new(ctx: Ctx): Gate
	assert(type(ctx) == "table", "ctx required")
	assert(type(ctx.gridOwner) == "table", "ctx.gridOwner required")
	assert(type(ctx.gridInventory) == "table", "ctx.gridInventory required")
	assert(type(ctx.defs) == "function", "ctx.defs required")
	assert(type(ctx.newId) == "function", "ctx.newId required")
	local owner = ctx.gridOwner
	local ownerCtx = {
		defs = ctx.defs,
		newId = ctx.newId,
		gridInventory = ctx.gridInventory,
		width = ctx.width,
		height = ctx.height,
	}
	local width = ctx.width or owner.DEFAULT_WIDTH or InventoryGate.DEFAULT_WIDTH
	local height = ctx.height or owner.DEFAULT_HEIGHT or InventoryGate.DEFAULT_HEIGHT

	local states: { [any]: any } = {}

	-- READ functions never create per-player state: a player without a layout (never seen, or
	-- forgotten) is read through ONE shared, immutable empty layout. Only commit, reset, rebuild and
	-- restore write `states`, so a forgotten player cannot be resurrected (leaked) by a late read.
	-- The shared layout is FROZEN (state, grid, items): a caller holding it through snapshot() cannot
	-- mutate what every unknown player reads (GridInventory/GridOwner never mutate an input state).
	local emptyState = owner.new(width, height, ownerCtx)
	table.freeze(emptyState.grid.items)
	table.freeze(emptyState.grid)
	table.freeze(emptyState)

	-- Forget detection without keeping players alive: `generation` grows on every forget and
	-- `forgottenAt` (weak keys) remembers the generation of a player's last forget. A plan records the
	-- generation it was made in; a commit after a later forget of the same player is "stale" even
	-- when the base was the shared empty layout (identity alone cannot tell).
	local generation = 0
	local forgottenAt: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any

	local function stateOf(player: any): any
		return states[player] or emptyState
	end

	local gate = {} :: Gate

	function gate.plan(player: any, op: Op): (Planned?, string?)
		if type(op) ~= "table" or (op.kind ~= "add" and op.kind ~= "remove") then
			return nil, "bad-op"
		end
		if type(op.itemId) ~= "string" or not isInt(op.n) or op.n < 1 then
			return nil, "bad-amount"
		end
		local base = stateOf(player)
		local nextState, _, code
		if op.kind == "add" then
			nextState, _, code = owner.add(base, op.itemId, op.n)
		else
			nextState, _, code = owner.remove(base, op.itemId, op.n)
		end
		if code ~= nil then
			return nil, code
		end
		return {
			kind = op.kind,
			itemId = op.itemId,
			n = op.n,
			base = base,
			next = nextState,
			player = player,
			generation = generation,
		},
			nil
	end

	function gate.commit(player: any, planned: Planned): (boolean, string?)
		if type(planned) ~= "table" or planned.base == nil or planned.next == nil then
			return false, "bad-op"
		end
		-- A plan is bound to the player it was made for: two fresh players share the empty layout, so
		-- state identity alone would let a plan for A commit for B.
		if planned.player ~= player then
			return false, "stale"
		end
		local forgotten = forgottenAt[player]
		if forgotten ~= nil and forgotten > planned.generation then
			return false, "stale"
		end
		if stateOf(player) ~= planned.base then
			return false, "stale"
		end
		states[player] = planned.next
		return true, nil
	end

	function gate.fitCount(player: any, itemId: string, wanted: number): number
		if type(itemId) ~= "string" or not isInt(wanted) or wanted < 1 then
			return 0
		end
		local _, added = owner.addUpTo(stateOf(player), itemId, wanted)
		return added
	end

	-- Pure, non-mutating (a player without a layout is read as an empty grid; no state is created). Whole
	-- basket or false; `alsoRemoving` is taken out first (craft/trade pre-flight).
	function gate.canAcceptBasket(
		player: any,
		basket: { [string]: number },
		alsoRemoving: { [string]: number }?
	): boolean
		return owner.canAcceptBasket(stateOf(player), basket, alsoRemoving)
	end

	function gate.addOrder(basket: { [string]: number }): { string }
		return owner.addOrder(basket, ownerCtx)
	end

	function gate.loadSplit(
		counts: { [string]: number }
	): ({ [string]: number }, { [string]: number }, string?)
		return owner.loadSplit(counts, ownerCtx)
	end

	function gate.reset(player: any)
		states[player] = owner.new(width, height, ownerCtx)
	end

	function gate.forget(player: any)
		states[player] = nil
		generation += 1
		forgottenAt[player] = generation
	end

	function gate.rebuild(player: any, counts: { [string]: number }): ({ [string]: number }, string?)
		local nextState, overflow, code = owner.fromCounts(counts, ownerCtx)
		if nextState == nil then
			return {}, code or "bad-ledger"
		end
		states[player] = nextState
		return overflow, nil
	end

	function gate.snapshot(player: any): any
		return owner.snapshot(stateOf(player))
	end

	function gate.restore(player: any, snapshot: any)
		assert(type(snapshot) == "table", "snapshot required")
		states[player] = owner.restore(snapshot)
	end

	function gate.totals(player: any): { [string]: number }
		return owner.totals(stateOf(player))
	end

	function gate.checkInvariant(
		player: any,
		getQty: (itemId: string) -> number,
		extraIds: { string }?
	): (boolean, { any }, string?)
		local state = stateOf(player)
		local ledger: { [string]: number } = {}
		for itemId in owner.totals(state) do
			ledger[itemId] = getQty(itemId)
		end
		if extraIds ~= nil then
			for _, itemId in extraIds do
				ledger[itemId] = getQty(itemId)
			end
		end
		-- Zero counts are "absent" for GridOwner.checkInvariant (it treats a missing id as 0).
		for itemId, count in ledger do
			if count == 0 then
				ledger[itemId] = nil
			end
		end
		return owner.checkInvariant(state, ledger)
	end

	return gate
end

return InventoryGate
