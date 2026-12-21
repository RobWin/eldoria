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
-- G3a (server logic only; no remote yet, see docs/INVENTORY-PROTOCOL.md):
--   * plan's remove op takes an OPTIONAL `instanceId`: then exactly that stack loses n units
--     (GridOwner.removeFrom; codes "unknown-instance", "item-mismatch" when the stack holds another
--     item, "insufficient"). Without instanceId the behaviour is unchanged (smallest stack first).
--   * revision(player) -> integer >= 0. A per-player counter that ONLY increases. It is bumped
--     centrally here: on every successful commit (so every vendor add/remove: pickups, crafting,
--     loot, harvest, quest grants), on reset, rebuild, restore and a successful layout. A refused
--     plan, a stale commit or a refused layout never bump it. A restore after a rollback DOES bump
--     it (the layout may differ from what a client saw in between; a spurious bump only costs a
--     fresh snapshot). It is not derived from GridOwner/GridInventory; forget drops it.
--   * layout(player, op) -> (ok, code). op = { kind = "move" | "rotate" | "merge" | "split", id,
--     x, y, rot, n } with PROTOCOL coordinates: x, y are 0-based cells (GridInventory is 1-based,
--     converted here), rot is 0 or 1. Changes the GRID ONLY (counts never change, the vendor is not
--     involved); fails closed with "unavailable" when the per-item totals or the grid validation
--     would differ afterwards. Codes are PROTOCOL reject codes (see the table in layoutCode).
--   * view(player) -> { width, height, stacks }: a FIELD WHITELIST of every stack (instanceId,
--     itemId, quantity, secured, 0-based x/y, rotated, w, h = the placement's EFFECTIVE footprint,
--     never swapped again), sorted by instanceId. Never an entry, never extras.
--   * stackOf(player, instanceId) -> { itemId, quantity, extras }?: one stack, extras deep-copied.
--
-- S2b-1 (equipment seam; a stack leaves the grid and comes back with the SAME instanceId/extras):
--   * plan's add op takes an OPTIONAL `entry` (a whole stack, n must be 1 and entry.quantity 1,
--     entry.itemId must equal itemId, else "item-mismatch"): GridOwner.insertEntry keeps the
--     instanceId and extras ("duplicate-id" when the id is already held, "full" without space).
--     Without `entry` nothing changes.
--   * stackOf also returns `secured`.
--   * canSwap(player, takeId?, insertEntry?) -> (true) | (false, code): pure. Removes the
--     whole stack takeId from the immutable state (GridOwner.removeFrom), then inserts the
--     entry (GridOwner.insertEntry). It works by instance id, never by item id, so two copies of
--     one item free the right cells. A secured stack refuses with "secured".
--   * touch(player) -> boolean: bumps the revision only (equipment-only changes). Refused (false)
--     for a forgotten player so a late call cannot resurrect its counter.
--
-- Not covered by design: secured stacks (G2 rule), item weight (items weigh 0), equipment (it never
-- occupies grid cells).

export type Op = { kind: string, itemId: string, n: number, instanceId: string?, entry: any? }
export type LayoutOp = { kind: string, id: string, x: number?, y: number?, rot: number?, n: number? }
export type StackView = {
	instanceId: string,
	itemId: string,
	quantity: number,
	secured: boolean,
	x: number,
	y: number,
	rotated: boolean,
	w: number,
	h: number,
}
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
	revision: (player: any) -> number,
	layout: (player: any, op: LayoutOp) -> (boolean, string?),
	view: (player: any) -> { width: number, height: number, stacks: { StackView } },
	stackOf: (
		player: any,
		instanceId: string
	) -> { itemId: string, quantity: number, secured: boolean, extras: { [string]: any } }?,
	canSwap: (player: any, takeId: string?, insertEntry: any?) -> (boolean, string?),
	touch: (player: any) -> boolean,
}

local InventoryGate = {}

InventoryGate.DEFAULT_WIDTH = 10
InventoryGate.DEFAULT_HEIGHT = 6

local function isInt(value: any): boolean
	return type(value) == "number" and value == math.floor(value) and value > -math.huge and value < math.huge
end

-- G3a: GridInventory/GridOwner codes of a layout op -> protocol reject codes
-- (docs/INVENTORY-PROTOCOL.md, "Mapping from existing codes"). Anything not listed -> bad_request.
local LAYOUT_CODES: { [string]: string } = {
	["unknown-instance"] = "not_found",
	["unknown-item"] = "not_found",
	["bad-extra"] = "unavailable",
	["blocked"] = "no_room",
	["out-of-bounds"] = "no_room",
	["bad-position"] = "no_room",
	["no-space"] = "no_room",
	["not-rotatable"] = "not_allowed",
	["full-stack"] = "not_allowed",
	["same-instance"] = "not_allowed",
	["item-mismatch"] = "not_allowed",
	["secured-mismatch"] = "not_allowed",
	["extra-mismatch"] = "not_allowed",
	["bad-grid"] = "unavailable",
	["duplicate-id"] = "unavailable",
	["no-id-source"] = "unavailable",
	["unavailable"] = "unavailable",
}

function InventoryGate.layoutCode(code: string?): string
	return if code ~= nil and LAYOUT_CODES[code] ~= nil then LAYOUT_CODES[code] else "bad_request"
end

local function isCell(value: any): boolean
	return isInt(value) and value >= 0 and value <= 63
end

local function copyPlain(value: any, depth: number): any
	if type(value) ~= "table" then
		return value
	end
	assert(depth <= 8, "extras too deep")
	local out = {}
	for k, v in value do
		out[k] = copyPlain(v, depth + 1)
	end
	return out
end

local CORE_KEYS = { instanceId = true, itemId = true, quantity = true, secured = true }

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

	-- G3a: per-player revision, only increases; written only by bump (forget drops it).
	local revisions: { [any]: number } = {}
	local function bump(player: any)
		revisions[player] = (revisions[player] or 0) + 1
	end

	local gate = {} :: Gate

	function gate.plan(player: any, op: Op): (Planned?, string?)
		if type(op) ~= "table" or (op.kind ~= "add" and op.kind ~= "remove") then
			return nil, "bad-op"
		end
		if type(op.itemId) ~= "string" or not isInt(op.n) or op.n < 1 then
			return nil, "bad-amount"
		end
		if op.instanceId ~= nil and (op.kind ~= "remove" or type(op.instanceId) ~= "string") then
			return nil, "bad-op"
		end
		if op.entry ~= nil and (op.kind ~= "add" or type(op.entry) ~= "table") then
			return nil, "bad-op"
		end
		if op.entry ~= nil then
			if op.n ~= 1 or op.entry.quantity ~= 1 then
				return nil, "bad-amount"
			end
			if op.entry.itemId ~= op.itemId then
				return nil, "item-mismatch"
			end
		end
		local base = stateOf(player)
		local nextState, _, code
		if op.entry ~= nil then
			nextState, code = owner.insertEntry(base, op.entry)
		elseif op.kind == "add" then
			nextState, _, code = owner.add(base, op.itemId, op.n)
		elseif op.instanceId ~= nil then
			local pinned = base.grid.items[op.instanceId]
			if pinned ~= nil and pinned.entry.itemId ~= op.itemId then
				return nil, "item-mismatch"
			end
			nextState, _, code = owner.removeFrom(base, op.instanceId, op.n)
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
		bump(player)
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
		bump(player)
	end

	function gate.forget(player: any)
		states[player] = nil
		revisions[player] = nil
		generation += 1
		forgottenAt[player] = generation
	end

	function gate.rebuild(player: any, counts: { [string]: number }): ({ [string]: number }, string?)
		local nextState, overflow, code = owner.fromCounts(counts, ownerCtx)
		if nextState == nil then
			return {}, code or "bad-ledger"
		end
		states[player] = nextState
		bump(player)
		return overflow, nil
	end

	function gate.snapshot(player: any): any
		return owner.snapshot(stateOf(player))
	end

	function gate.restore(player: any, snapshot: any)
		assert(type(snapshot) == "table", "snapshot required")
		states[player] = owner.restore(snapshot)
		bump(player)
	end

	function gate.revision(player: any): number
		return revisions[player] or 0
	end

	-- G3a: grid-only layout change (see header). Synchronous; nothing is written on any refusal.
	function gate.layout(player: any, op: LayoutOp): (boolean, string?)
		if type(op) ~= "table" or type(op.id) ~= "string" or op.id == "" then
			return false, "bad_request"
		end
		local kind = op.kind
		local needsCell = kind == "move" or kind == "merge" or kind == "split"
		local needsRot = kind == "move" or kind == "split"
		if kind ~= "rotate" and not needsCell then
			return false, "bad_request"
		end
		if needsCell and (not isCell(op.x) or not isCell(op.y)) then
			return false, "bad_request"
		end
		if needsRot and op.rot ~= 0 and op.rot ~= 1 then
			return false, "bad_request"
		end
		if kind == "split" and (not isInt(op.n) or (op.n :: number) < 1) then
			return false, "bad_request"
		end
		local base = stateOf(player)
		local grid = base.grid
		if grid.items[op.id] == nil then
			return false, "not_found"
		end
		local gi = ctx.gridInventory
		local gctx = { defs = ctx.defs, newId = ctx.newId }
		local x = if needsCell then (op.x :: number) + 1 else 0
		local y = if needsCell then (op.y :: number) + 1 else 0
		local nextGrid, ok, code
		if kind == "move" then
			nextGrid, ok, code = gi.move(grid, op.id, x, y, op.rot == 1, gctx)
		elseif kind == "rotate" then
			nextGrid, ok, code = gi.rotate(grid, op.id, gctx)
		elseif kind == "merge" then
			local target = gi.occupantAt(grid, x, y)
			if target == nil then
				return false, "not_found"
			end
			nextGrid, ok, code = gi.merge(grid, op.id, target, gctx)
		else
			-- split = GridInventory.split (first free spot) then move the new stack to (x, y, rot);
			-- either step failing keeps the original grid (immutable: nothing to undo).
			local splitGrid, okSplit, splitCode, newId = gi.split(grid, op.id, op.n, gctx)
			if not okSplit or newId == nil then
				return false, InventoryGate.layoutCode(splitCode)
			end
			nextGrid, ok, code = gi.move(splitGrid, newId, x, y, op.rot == 1, gctx)
		end
		if not ok then
			return false, InventoryGate.layoutCode(code)
		end
		-- Fail closed: a layout op never changes counts and never leaves an invalid grid.
		local candidate = { grid = nextGrid, ctx = base.ctx }
		local before, after = owner.totals(base), owner.totals(candidate)
		for itemId, n in before do
			if after[itemId] ~= n then
				return false, "unavailable"
			end
		end
		for itemId, n in after do
			if before[itemId] ~= n then
				return false, "unavailable"
			end
		end
		local valid = gi.validate(nextGrid, gctx)
		if not valid then
			return false, "unavailable"
		end
		states[player] = candidate
		bump(player)
		return true, nil
	end

	function gate.view(player: any): { width: number, height: number, stacks: { StackView } }
		local grid = stateOf(player).grid
		local ids: { string } = {}
		for id in grid.items do
			table.insert(ids, id)
		end
		table.sort(ids)
		local stacks: { StackView } = {}
		for _, id in ids do
			local p = grid.items[id]
			table.insert(stacks, {
				instanceId = p.entry.instanceId,
				itemId = p.entry.itemId,
				quantity = p.entry.quantity,
				secured = p.entry.secured == true,
				x = p.x - 1,
				y = p.y - 1,
				rotated = p.rotated == true,
				w = p.w,
				h = p.h,
			})
		end
		return { width = grid.width, height = grid.height, stacks = stacks }
	end

	function gate.stackOf(
		player: any,
		instanceId: string
	): { itemId: string, quantity: number, secured: boolean, extras: { [string]: any } }?
		if type(instanceId) ~= "string" then
			return nil
		end
		local p = stateOf(player).grid.items[instanceId]
		if p == nil then
			return nil
		end
		local extras: { [string]: any } = {}
		for k, v in p.entry :: any do
			if not CORE_KEYS[k] then
				extras[k] = copyPlain(v, 1)
			end
		end
		return {
			itemId = p.entry.itemId,
			quantity = p.entry.quantity,
			secured = p.entry.secured == true,
			extras = extras,
		}
	end

	-- S2b-1: pure feasibility of "take one whole stack out, put an entry in" (see header).
	function gate.canSwap(player: any, takeId: string?, insertEntry: any?): (boolean, string?)
		local state = stateOf(player)
		if takeId ~= nil then
			if type(takeId) ~= "string" then
				return false, "bad-amount"
			end
			local p = state.grid.items[takeId]
			if p == nil then
				return false, "unknown-instance"
			end
			if p.entry.secured == true then
				return false, "secured"
			end
			local without, _, code = owner.removeFrom(state, takeId, p.entry.quantity)
			if code ~= nil then
				return false, code
			end
			state = without
		end
		if insertEntry ~= nil then
			local _, code = owner.insertEntry(state, insertEntry)
			if code ~= nil then
				return false, code
			end
		end
		return true, nil
	end

	function gate.touch(player: any): boolean
		if states[player] == nil and forgottenAt[player] ~= nil then
			return false
		end
		bump(player)
		return true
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
