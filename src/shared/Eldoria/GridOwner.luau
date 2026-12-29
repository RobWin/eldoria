--!strict
-- Pure per-player layout owner on top of GridInventory (slice G2a of docs/INVENTORY-DESIGN.md).
-- No Roblox types, no services, no remotes. NOT wired: nothing in the runtime requires this module
-- yet; G2b will inject it as the capacity seam of the vendored SurvivorCore Inventory.
--
-- Style: IMMUTABLE SNAPSHOTS. A state is { grid, ctx }. Every operation returns a NEW state on
-- success and the ORIGINAL state table (same reference) on failure, so a rollback is just "keep the
-- old state". Inputs are never mutated.
--
-- GridInventory is injected through ctx.gridInventory because shared modules do not require each
-- other under the Lune test loader; G2b passes the real module.
--
-- Rules:
--   * ALL OR NOTHING: add / remove / craft either apply the whole amount or change nothing.
--     addUpTo is the only partial operation and reports the remainder explicitly.
--   * Secured stacks are NOT supported in G2: a state that contains one rejects every operation
--     with the code "secured_unsupported" (use fromGrid to import such a grid; fromCounts and the
--     operations here only ever create unsecured stacks).
--   * Deterministic: existing stacks are topped up first (instanceId order), then new stacks are
--     placed first-fit (rows top to bottom, columns left to right, unrotated before rotated).
--
-- Transaction pattern (no hidden state, nothing to undo):
--   local snap = state          -- or GridOwner.snapshot(state)
--   ... apply operations, state = newState ...
--   if failed then state = snap end
-- or: state, ok = GridOwner.transaction(state, function(s) ... return ok, newState end)
--
-- Codes: bad-amount, unknown-item, full, insufficient, secured_unsupported, missing_ingredients,
-- bad-ledger, duplicate-id, bad-grid, unknown-instance (removeFrom, G3a) plus GridInventory's own codes.

export type Def = { width: number, height: number, canRotate: boolean, maxStack: number }
export type Ctx = {
	defs: (itemId: string) -> Def?,
	newId: () -> string,
	-- The GridInventory module (injected, see header).
	gridInventory: any,
	-- Optional size for fromCounts; defaults to DEFAULT_WIDTH x DEFAULT_HEIGHT.
	width: number?,
	height: number?,
	-- Optional removal comparator, worse(a, b) on grid entries (see GridInventory.removeQuantity).
	worse: ((a: any, b: any) -> boolean)?,
}
export type State = { grid: any, ctx: Ctx }
export type Ledger = { [string]: number }
export type Diff = { itemId: string, grid: number, ledger: number, difference: number }

local GridOwner = {}

GridOwner.DEFAULT_WIDTH = 10
GridOwner.DEFAULT_HEIGHT = 6

local function isInt(value: any): boolean
	return type(value) == "number" and value == math.floor(value) and value > -math.huge and value < math.huge
end

local function checkCtx(ctx: Ctx)
	assert(type(ctx) == "table", "ctx required")
	assert(type(ctx.defs) == "function", "ctx.defs required")
	assert(type(ctx.newId) == "function", "ctx.newId required")
	assert(type(ctx.gridInventory) == "table", "ctx.gridInventory required")
end

local function gridCtx(ctx: Ctx): any
	return { defs = ctx.defs, newId = ctx.newId, width = ctx.width, height = ctx.height, worse = ctx.worse }
end

local function wrap(grid: any, ctx: Ctx): State
	return { grid = grid, ctx = ctx }
end

function GridOwner.new(width: number, height: number, ctx: Ctx): State
	checkCtx(ctx)
	return wrap(ctx.gridInventory.new(width, height), ctx)
end

-- Imports an existing grid (e.g. deserialized). Returns (state, nil) or (nil, code). The grid is
-- validated; it may contain secured stacks, in which case every operation rejects (see header).
function GridOwner.fromGrid(grid: any, ctx: Ctx): (State?, string?)
	checkCtx(ctx)
	if type(grid) ~= "table" then
		return nil, "bad-grid"
	end
	local ok, code = ctx.gridInventory.validate(grid, gridCtx(ctx))
	if not ok then
		return nil, code or "bad-grid"
	end
	return wrap(grid, ctx), nil
end

-- Builds a state from a {[itemId] = count} ledger (GridInventory.rebuild: larger footprint first,
-- then itemId). Nothing is dropped: whatever does not fit, or is unknown, is returned in the
-- overflow ledger. Returns (state?, overflow, code); on error the state is nil.
function GridOwner.fromCounts(counts: Ledger, ctx: Ctx): (State?, Ledger, string?)
	checkCtx(ctx)
	local gctx = gridCtx(ctx)
	gctx.width = ctx.width or GridOwner.DEFAULT_WIDTH
	gctx.height = ctx.height or GridOwner.DEFAULT_HEIGHT
	local grid, overflow, code = ctx.gridInventory.rebuild(counts, gctx)
	if grid == nil then
		return nil, {}, code
	end
	return wrap(grid, ctx), overflow, nil
end

function GridOwner.hasSecured(state: State): boolean
	for _, p in state.grid.items do
		if p.entry.secured then
			return true
		end
	end
	return false
end

-- Per-item totals over all grid stacks.
function GridOwner.totals(state: State): Ledger
	local out: Ledger = {}
	for _, p in state.grid.items do
		out[p.entry.itemId] = (out[p.entry.itemId] or 0) + p.entry.quantity
	end
	return out
end

local function ledgerOk(ledger: any): boolean
	if type(ledger) ~= "table" then
		return false
	end
	for itemId, count in ledger do
		if type(itemId) ~= "string" or not isInt(count) or count < 1 then
			return false
		end
	end
	return true
end

local function sortedKeys(ledger: Ledger): { string }
	local ids: { string } = {}
	for itemId in ledger do
		table.insert(ids, itemId)
	end
	table.sort(ids)
	return ids
end

-- Same order as GridInventory.simulate/rebuild: larger footprint (area) first, then itemId.
local function placementOrder(ledger: Ledger, ctx: Ctx): { string }
	local ids = sortedKeys(ledger)
	local function area(itemId: string): number
		local def = ctx.defs(itemId)
		if def == nil then
			return 0
		end
		return def.width * def.height
	end
	table.sort(ids, function(a: string, b: string): boolean
		local aa, ab = area(a), area(b)
		if aa ~= ab then
			return aa > ab
		end
		return a < b
	end)
	return ids
end

-- Pure: the deterministic ADD ORDER for a basket (larger footprint first, then itemId), the same
-- order GridInventory.simulate/rebuild and craft use. Adding the entries in this order, one `add`
-- per item id with its whole count, is exactly what canAcceptBasket predicts.
function GridOwner.addOrder(basket: Ledger, ctx: Ctx): { string }
	checkCtx(ctx)
	return placementOrder(basket, ctx)
end

-- Pure and non-mutating "load split" (same placement as fromCounts/rebuild): returns
-- (fitting, overflow, code). `fitting` + `overflow` equals `counts` per item id; nothing is dropped
-- and no state is created or changed. On a malformed ledger: ({}, {}, code).
function GridOwner.loadSplit(counts: Ledger, ctx: Ctx): (Ledger, Ledger, string?)
	local nextState, overflow, code = GridOwner.fromCounts(counts, ctx)
	if nextState == nil then
		return {}, {}, code or "bad-ledger"
	end
	local fitting: Ledger = {}
	for itemId, count in counts do
		local rest = overflow[itemId] or 0
		if count - rest > 0 then
			fitting[itemId] = count - rest
		end
	end
	return fitting, overflow, nil
end

-- Exact check: would the whole `basket` fit if `alsoRemoving` were taken out first? Pure, boolean.
-- ALL OR NOTHING for the full amounts, never partial. False for secured states, unknown items and
-- malformed ledgers.
function GridOwner.canAcceptBasket(state: State, basket: Ledger, alsoRemoving: Ledger?): boolean
	if GridOwner.hasSecured(state) or not ledgerOk(basket) then
		return false
	end
	if alsoRemoving ~= nil and not ledgerOk(alsoRemoving) then
		return false
	end
	for itemId in basket do
		if state.ctx.defs(itemId) == nil then
			return false
		end
	end
	local fits = state.ctx.gridInventory.simulate(state.grid, basket, alsoRemoving, gridCtx(state.ctx))
	return fits
end

function GridOwner.canAccept(state: State, itemId: string, amount: number, alsoRemoving: Ledger?): boolean
	if type(itemId) ~= "string" or not isInt(amount) or amount < 1 then
		return false
	end
	return GridOwner.canAcceptBasket(state, { [itemId] = amount }, alsoRemoving)
end

local function opCheck(state: State, itemId: any, amount: any): string?
	if type(itemId) ~= "string" or not isInt(amount) or amount < 1 then
		return "bad-amount"
	end
	if state.ctx.defs(itemId) == nil then
		return "unknown-item"
	end
	if GridOwner.hasSecured(state) then
		return "secured_unsupported"
	end
	return nil
end

local function insertOnly(state: State, itemId: string, amount: number): (State, number, string?)
	local ctx = state.ctx
	local newGrid, rest, code = ctx.gridInventory.insert(
		state.grid,
		{ instanceId = ctx.newId(), itemId = itemId, quantity = amount, secured = false },
		gridCtx(ctx)
	)
	if code ~= nil then
		return state, 0, code
	end
	local remainder = if rest ~= nil then rest.quantity else 0
	if remainder == amount then
		return state, 0, nil
	end
	return wrap(newGrid, ctx), amount - remainder, nil
end

-- All or nothing. Returns (newState, added, code). On success added == amount and code is nil; on
-- failure the ORIGINAL state is returned, added is 0 and code is "full" (or bad-amount,
-- unknown-item, secured_unsupported, duplicate-id).
function GridOwner.add(state: State, itemId: string, amount: number): (State, number, string?)
	local bad = opCheck(state, itemId, amount)
	if bad ~= nil then
		return state, 0, bad
	end
	if not GridOwner.canAccept(state, itemId, amount, nil) then
		return state, 0, "full"
	end
	local nextState, added, code = insertOnly(state, itemId, amount)
	if code ~= nil then
		return state, 0, code
	end
	if added ~= amount then
		return state, 0, "full"
	end
	return nextState, added, nil
end

-- Partial fill (top up existing stacks first, then first-fit new stacks). Returns
-- (newState, added, remainder, code); added + remainder == amount, nothing is dropped silently:
-- the caller owns the remainder (owner decision: pickups are refused via `add`, so this is used only by features that keep a remainder, such as loot bags).
function GridOwner.addUpTo(state: State, itemId: string, amount: number): (State, number, number, string?)
	local bad = opCheck(state, itemId, amount)
	if bad ~= nil then
		return state, 0, if isInt(amount) and amount > 0 then amount else 0, bad
	end
	local nextState, added, code = insertOnly(state, itemId, amount)
	if code ~= nil then
		return state, 0, amount, code
	end
	return nextState, added, amount - added, nil
end

-- All or nothing removal through GridInventory.removeQuantity (smallest stack first, ties the
-- highest instanceId; an optional ctx.worse comparator ranks first). Returns (newState, removed, code); fewer than `amount` held means the
-- ORIGINAL state, removed 0 and code "insufficient".
function GridOwner.remove(state: State, itemId: string, amount: number): (State, number, string?)
	if type(itemId) ~= "string" or not isInt(amount) or amount < 1 then
		return state, 0, "bad-amount"
	end
	if GridOwner.hasSecured(state) then
		return state, 0, "secured_unsupported"
	end
	if (GridOwner.totals(state)[itemId] or 0) < amount then
		return state, 0, "insufficient"
	end
	local newGrid, removed, code =
		state.ctx.gridInventory.removeQuantity(state.grid, itemId, amount, state.ctx.worse)
	if removed ~= amount then
		return state, 0, code or "insufficient"
	end
	return wrap(newGrid, state.ctx), removed, nil
end

-- G3a: PINNED removal of `amount` units from exactly the stack `instanceId` (drop by instance id).
-- Other stacks, also of the same item, are never touched; the stack disappears at 0 and otherwise
-- keeps its id, cell, rotation and extras. All or nothing. Returns (newState, removed, code); on
-- failure the ORIGINAL state, 0 and a code: "bad-amount" (amount not an integer >= 1 or a non-string
-- id), "unknown-instance" (no such stack), "insufficient" (amount > the stack's quantity),
-- "secured_unsupported", or GridInventory's own code.
function GridOwner.removeFrom(state: State, instanceId: string, amount: number): (State, number, string?)
	if type(instanceId) ~= "string" or not isInt(amount) or amount < 1 then
		return state, 0, "bad-amount"
	end
	if GridOwner.hasSecured(state) then
		return state, 0, "secured_unsupported"
	end
	local p = state.grid.items[instanceId]
	if p == nil then
		return state, 0, "unknown-instance"
	end
	local quantity = p.entry.quantity
	if amount > quantity then
		return state, 0, "insufficient"
	end
	local gi = state.ctx.gridInventory
	local without, ok, code = gi.remove(state.grid, instanceId)
	if not ok then
		return state, 0, code or "unknown-instance"
	end
	if amount == quantity then
		return wrap(without, state.ctx), amount, nil
	end
	-- Put the rest back on the same cell with the same rotation (place deep-copies the extras).
	local rest: any = table.clone(p.entry)
	rest.quantity = quantity - amount
	local placed, okPlace, placeCode = gi.place(without, rest, p.x, p.y, p.rotated, gridCtx(state.ctx))
	if not okPlace then
		return state, 0, placeCode or "bad-grid"
	end
	return wrap(placed, state.ctx), amount, nil
end

-- S2b-1: places ONE existing entry (an item coming back from equipment) at the first free spot,
-- keeping its instanceId and extras (autoPlace deep-copies them; it never merges into another
-- stack). All or nothing. Returns (newState, code): on failure the ORIGINAL state and a code:
-- "bad-entry" (not a table / bad id), "duplicate-id" (the id is already in the grid), "full" (no
-- free spot), "unknown-item", "secured_unsupported" (secured state or secured entry) or
-- GridInventory's own codes (bad-extra, bad-quantity).
function GridOwner.insertEntry(state: State, entry: any): (State, string?)
	if type(entry) ~= "table" or type(entry.itemId) ~= "string" then
		return state, "bad-entry"
	end
	if state.ctx.defs(entry.itemId) == nil then
		return state, "unknown-item"
	end
	if GridOwner.hasSecured(state) or entry.secured == true then
		return state, "secured_unsupported"
	end
	local ctx = state.ctx
	local newGrid, ok, code = ctx.gridInventory.autoPlace(state.grid, entry, gridCtx(ctx))
	if not ok then
		return state, if code == "overflow" then "full" else (code or "bad-entry")
	end
	return wrap(newGrid, ctx), nil
end

-- Snapshots are the immutable states themselves; restore returns one unchanged.
function GridOwner.snapshot(state: State): State
	return state
end

function GridOwner.restore(snapshot: State): State
	return snapshot
end

-- Runs fn(state) -> (ok, newState). Returns (newState, true) when ok, else (state, false): the old
-- immutable state, so a failed step leaves no trace.
function GridOwner.transaction(state: State, fn: (State) -> (boolean, State?)): (State, boolean)
	local ok, nextState = fn(state)
	if ok and nextState ~= nil then
		return nextState, true
	end
	return state, false
end

-- Atomic craft: ingredients are removed and outputs added, or nothing changes. Returns
-- (newState, ok, code). Codes: bad-ledger, secured_unsupported, missing_ingredients (not enough
-- ingredients), full (the outputs do not fit even after the ingredients are gone), or the code of a
-- failing step (the snapshot is restored).
function GridOwner.craft(state: State, ingredients: Ledger, outputs: Ledger): (State, boolean, string?)
	if not ledgerOk(ingredients) or not ledgerOk(outputs) then
		return state, false, "bad-ledger"
	end
	if GridOwner.hasSecured(state) then
		return state, false, "secured_unsupported"
	end
	for itemId in outputs do
		if state.ctx.defs(itemId) == nil then
			return state, false, "unknown-item"
		end
	end
	local held = GridOwner.totals(state)
	for itemId, count in ingredients do
		if (held[itemId] or 0) < count then
			return state, false, "missing_ingredients"
		end
	end
	if not GridOwner.canAcceptBasket(state, outputs, ingredients) then
		return state, false, "full"
	end
	local snap = GridOwner.snapshot(state)
	local current = state
	for _, itemId in sortedKeys(ingredients) do
		local nextState, _, code = GridOwner.remove(current, itemId, ingredients[itemId])
		if code ~= nil then
			return GridOwner.restore(snap), false, code
		end
		current = nextState
	end
	for _, itemId in placementOrder(outputs, state.ctx) do
		local nextState, _, code = GridOwner.add(current, itemId, outputs[itemId])
		if code ~= nil then
			return GridOwner.restore(snap), false, code
		end
		current = nextState
	end
	return current, true, nil
end

-- Plain data of the grid (GridInventory.serialize) for persistence/compare.
function GridOwner.serialize(state: State): any
	return state.ctx.gridInventory.serialize(state.grid)
end

-- Compares the grid with a ledger such as Inventory.getQty per item: for every item id the sum over
-- the grid stacks must equal the ledger count. Returns (ok, differences, gridCode): `differences`
-- lists every mismatching item (sorted by itemId) and gridCode is the validate code of the grid
-- itself when it is structurally broken (then ok is false too).
function GridOwner.checkInvariant(state: State, ledgerCounts: Ledger): (boolean, { Diff }, string?)
	local held = GridOwner.totals(state)
	local seen: { [string]: boolean } = {}
	local ids: { string } = {}
	for itemId in held do
		seen[itemId] = true
		table.insert(ids, itemId)
	end
	for itemId in ledgerCounts do
		if not seen[itemId] then
			table.insert(ids, itemId)
		end
	end
	table.sort(ids)
	local report: { Diff } = {}
	for _, itemId in ids do
		local inGrid = held[itemId] or 0
		local inLedger = ledgerCounts[itemId] or 0
		if inGrid ~= inLedger then
			table.insert(
				report,
				{ itemId = itemId, grid = inGrid, ledger = inLedger, difference = inGrid - inLedger }
			)
		end
	end
	local valid, gridCode = state.ctx.gridInventory.validate(state.grid, gridCtx(state.ctx))
	return #report == 0 and valid, report, if valid then nil else gridCode
end

return GridOwner
