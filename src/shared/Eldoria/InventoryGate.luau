--!strict
-- Capacity gate of the vendored SurvivorCore Inventory (docs/INVENTORY-DESIGN.md) and, since ADR 0027 slice 3b,
-- the ONLY way carried and worn items change, also when they go into the stash or come out of it (slice 4a).
-- The gate holds NO items: every answer is derived from the player's record in the injected LedgerStore, every change is one batch of that store. Pure: no Roblox types,
-- no services, no requires, no yields. The SurvivorCore Port creates one gate in Port.start and installs it
-- with Inventory.setCapacityGate.
--
-- Roles
--   * LedgerStore holds the items (ItemLedger record: carried, equipped, stash).
--   * This gate turns a wish into the next grid (GridOwner) and that grid into one ledger batch
--     (LedgerGridOps). FULL REFUSES; there is no hidden overflow.
--   * The slot attributes of the vendor Inventory are a projection. The vendor writes it between plan and
--     commit, from `planned.changes`, and rebuilds it from `totals` when anything fails.
--
-- Injected (shared modules do not require each other under the Lune loader):
--   { gridOwner, gridInventory, defs (id -> Def?), newId () -> string, store = LedgerStore, ops = LedgerGridOps,
--     warn = (text) -> ()?, width?, height?, worse?, instances? (see "Unit attributes") }
--
-- The player key is opaque and never read. A player WITHOUT a record reads as an empty grid with nothing worn;
-- every write refuses with "unavailable". The gate never creates a record: only the Port does (join).
--
-- Changes: plan...(player, ...) -> (planned) | (nil, code). A plan changes nothing. commit(player, planned) ->
-- (true) | (false, "bad-op" | "stale"): stale = the record changed or was forgotten since the plan, the plan
-- belongs to another player, or it was committed already. There is nothing to undo after a refusal.
--   planned = { player, base, token?, changes = { { itemId, delta } }, draft? }, frozen. `changes` are the CARRIED units,
--   computed from the two records, never from the wish; an equip therefore is -1 although the player still
--   owns the piece. Without a token the grid already looks as wished: nothing to commit, revision unchanged.
--   * plan(player, op): op = { kind = "add" | "remove", itemId, n, instanceId? }. instanceId (remove only) pins
--     the stack; without it the smallest stack goes first.
--   * planExchange(player, removing, adding): two { [itemId] = n } maps, one batch (a basket, a craft). The adds
--     run in addOrder after all removals.
--   * planClear(player): every carried stack goes; worn pieces stay.
--   * planEquipment(player, change): one batch of { equip = { instanceId, slot }?, unequip = { id }?,
--     remove = { id }?, stash = { id }? }, in this order: the stack leaves the grid, then the worn pieces take the
--     first free cells, then worn pieces go for good, or into the stash. Ids stay the same.
--   * planStash(player, request): one item between grid and stash, one batch. request = { kind = "deposit" |
--     "withdraw", itemId, quantity, chest }, chest = what happens to the stash entries (LedgerGridOps, StashChange).
--     The caller (the settlement rules) decides how the stash looks afterwards; the gate decides the grid, and the
--     ledger refuses the batch unless both differ by exactly `quantity`.
--   * planAttributes(player, request): replaces all attributes of single units, wherever they are, one batch.
--     request = { set = { { instanceId, attributes } }, remove = { itemId, n }? }. `remove` takes carried units (a
--     repair kit) in the same batch. An empty `set` or an id named twice is "bad-op"; an id that is unknown, or
--     that `remove` would use up, is "unknown-instance". What the attributes may hold is judged by the ledger rules.
--     The Port offers it only with its `weapons` option, which is off (ADR 0027 slice 4b-2 step 6).
--   * layout(player, op) -> (ok, code): plans and commits at once, counts never change. op = { kind = "move" |
--     "rotate" | "merge" | "split", id, x, y, rot, n } with PROTOCOL coordinates: x, y are 0-based (the grid is
--     1-based), rot is 0 or 1. An accepted op always moves the revision, also a move to the same cell.
--   Codes: "full", "insufficient", "bad-op", "bad-amount", "unknown-item", "unknown-instance", "item-mismatch",
--   "secured", "secured_unsupported", "unavailable" (no record, or the translator or the ledger refused: a
--   server fault, warned with its code, reason and operation). layout answers PROTOCOL codes (layoutCode).
--
-- Reads:
--   * totals(player) -> { [itemId] = carried units }
--   * worn(player) -> { [slot] = { instanceId, itemId, extras } } (copies)
--   * view(player) -> { width, height, stacks }: a FIELD WHITELIST of every stack (0-based x/y, w and h = the
--     EFFECTIVE footprint), sorted by instanceId. Never extras.
--   * stackOf(player, instanceId) -> { itemId, quantity, secured, extras }? (a copy)
--   * revision(player) -> the revision the client sees: +1 per committed batch, 0 without a record. A batch that
--     only sets attributes does not move it, because the grid and the counts stay as they were and the client's
--     next command must not turn stale. So it is the revision of the record minus the attribute batches skipped so
--     far. It only grows while the player is there, so a client can tell an old answer: a record that did not come
--     from this gate (bulk, restore) starts with nothing skipped, which is a jump forward. Stale plans are found by
--     the record itself, never by this number.
--   * fitCount(player, itemId, wanted) -> 0..wanted; an add of fitCount units always plans (also when `instances`
--     has no attributes to give; only a fault of the hook itself refuses it).
--   * canAcceptBasket(player, basket, alsoRemoving?) -> boolean, whole basket or false.
--   * addOrder(basket) -> ids, larger footprint first, then itemId. loadSplit(counts) -> (fitting, overflow,
--     code): what an empty grid would take. Neither looks at a player.
--   * checkInvariant(player, getQty, extraIds?) -> (ok, differences, gridCode): the carried units against another
--     count, for the parity check and tests.
--
-- Unit attributes (ctx.instances: optional, ADR 0027 slice 4b-2): where the attributes of single units come from
-- and go to. The Port passes it only with its `weapons` option, which is off (step 6).
--   instances.open(player, origin) -> draft; origin = "stash" for planStash, else "grant". Opened once per plan, and
--   only when a unit is claimed or departs. Nothing in it may yield or change the ledger. A plan may be dropped
--   without notice, so a draft must not touch its pools before settle:
--   * claim(itemId, instanceId) -> attributes | nil. For every single unit (quantity 1) that is carried afterwards and
--     was in the stash or nowhere before, and has no attributes yet: a unit that comes back from the chest with its
--     attributes keeps them. Two claims of one draft must not hand out the same source. nil (no weapon, cap reached)
--     leaves the unit without attributes and never refuses.
--   * depart(entry) -> ok. For every entry of the record whose id is in NO location afterwards; all departures come
--     before the claims. The entry is frozen and may be a stack, unrolled or without attributes; that must be accepted.
--     A stack that merged into another one also counts, but the ledger never merges a unit with attributes. Not true
--     refuses the plan ("unavailable").
--   * check() -> ok. At commit, before the ledger: are the pools still as the draft saw them? Not true, or a raise,
--     refuses with "stale".
--   * settle(). Once, after the ledger has committed: writes the pools. It must advance their serials first, with
--     plain writes, so that a raise later on still leaves every other open draft stale. A raise is only warned: the
--     ledger change stands and commit answers true.
--   Units that only stay, are worn, taken off or deposited are never looked at, so old units without attributes
--   block nothing. layout never asks: a merge or a split changes ids, not what the player owns. The bulk half of
--   LedgerStore and its forget and restore go past this gate and therefore past the hook; whoever wires it must
--   move the pools there himself.

export type Op = { kind: string, itemId: string, n: number, instanceId: string? }
export type LayoutOp = { kind: string, id: string, x: number?, y: number?, rot: number?, n: number? }
export type EquipmentChange = {
	equip: { instanceId: string, slot: string }?,
	unequip: { string }?,
	remove: { string }?,
	stash: { string }?,
}
export type StashRequest = { kind: string, itemId: string, quantity: number, chest: any }
export type AttributeRequest = {
	set: { { instanceId: string, attributes: any } },
	remove: { itemId: string, n: number }?,
}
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
	player: any,
	base: any,
	token: any,
	changes: { { itemId: string, delta: number } },
	draft: UnitDraft?,
}
export type UnitDraft = {
	claim: (itemId: string, instanceId: string) -> any?,
	depart: (entry: any) -> boolean,
	check: () -> boolean,
	settle: () -> (),
}
export type UnitSource = { open: (player: any, origin: string) -> UnitDraft }
export type Ctx = {
	gridOwner: any,
	gridInventory: any,
	defs: (itemId: string) -> any?,
	newId: () -> string,
	store: any,
	ops: any,
	warn: ((text: string) -> ())?,
	width: number?,
	height: number?,
	-- Optional removal comparator worse(a, b) on grid entries (Port option `weapons`, off).
	worse: ((a: any, b: any) -> boolean)?,
	-- Optional source and sink of unit attributes (Port option `weapons`, off).
	instances: UnitSource?,
}
type Units = { [string]: number }

export type Gate = {
	plan: (player: any, op: Op) -> (Planned?, string?),
	planExchange: (player: any, removing: Units, adding: Units) -> (Planned?, string?),
	planClear: (player: any) -> (Planned?, string?),
	planEquipment: (player: any, change: EquipmentChange) -> (Planned?, string?),
	planStash: (player: any, request: StashRequest) -> (Planned?, string?),
	planAttributes: (player: any, request: AttributeRequest) -> (Planned?, string?),
	commit: (player: any, planned: Planned) -> (boolean, string?),
	fitCount: (player: any, itemId: string, wanted: number) -> number,
	canAcceptBasket: (player: any, basket: Units, alsoRemoving: Units?) -> boolean,
	addOrder: (basket: Units) -> { string },
	loadSplit: (counts: Units) -> (Units, Units, string?),
	totals: (player: any) -> Units,
	worn: (player: any) -> { [string]: { instanceId: string, itemId: string, extras: any } },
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
	assert(type(ctx.store) == "table" and type(ctx.store.commit) == "function", "ctx.store required")
	assert(type(ctx.ops) == "table" and type(ctx.ops.toGrid) == "function", "ctx.ops required")
	local instances = ctx.instances
	assert(
		instances == nil or (type(instances) == "table" and type(instances.open) == "function"),
		"ctx.instances must have open or be nil"
	)
	local owner, grids, store, translator = ctx.gridOwner, ctx.gridInventory, ctx.store, ctx.ops
	local ownerCtx = {
		defs = ctx.defs,
		newId = ctx.newId,
		gridInventory = ctx.gridInventory,
		width = ctx.width,
		height = ctx.height,
		worse = ctx.worse,
	}
	local width = ctx.width or owner.DEFAULT_WIDTH or InventoryGate.DEFAULT_WIDTH
	local height = ctx.height or owner.DEFAULT_HEIGHT or InventoryGate.DEFAULT_HEIGHT

	-- Attribute batches the client revision left out, per record (none = 0). Written when a batch is planned: its
	-- next record is a new table that nobody reads before the commit.
	local skipped: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any

	-- What a record means, computed once per record. Records are frozen and replaced by every commit, so the
	-- table itself is the key; the weak keys let old ones go.
	type Derived = { state: any, totals: Units, worn: { [string]: any } }
	local derived: { [any]: Derived } = setmetatable({}, { __mode = "k" }) :: any

	local function read(record: any): Derived
		local known = derived[record]
		if known ~= nil then
			return known
		end
		local state = owner.new(width, height, ownerCtx)
		local totals: Units, worn: { [string]: any } = {}, {}
		for _, entry in ipairs(record.entries) do
			if entry.location == "equipped" then
				worn[entry.slot] = entry
			elseif entry.location == "carried" then
				local def = ctx.defs(entry.itemId)
				local gridEntry, code = translator.toGrid(entry)
				assert(
					def ~= nil and gridEntry ~= nil and entry.x ~= nil,
					"carried entry without a place in the grid: " .. entry.instanceId .. " " .. tostring(code)
				)
				local w, h = grids.footprint(def, entry.rotated)
				state.grid.items[entry.instanceId] =
					{ entry = gridEntry, x = entry.x, y = entry.y, rotated = entry.rotated, w = w, h = h }
				totals[entry.itemId] = (totals[entry.itemId] or 0) + entry.quantity
			end
		end
		-- GridInventory never changes its input; frozen, nobody else can either.
		table.freeze(state.grid.items)
		table.freeze(state.grid)
		table.freeze(state)
		local result: Derived = { state = state, totals = table.freeze(totals), worn = table.freeze(worn) }
		derived[record] = result
		return result
	end

	local EMPTY = read({ entries = {} })

	local function current(player: any): Derived
		local record = store.record(player)
		return if record == nil then EMPTY else read(record)
	end

	local function tell(text: string)
		if ctx.warn ~= nil then
			pcall(ctx.warn, text)
		end
	end

	-- A refusal of the translator or the ledger is a server fault: nothing changed, but somebody must know.
	local function fault(where: string, code: any, reason: any, opIndex: any): string
		tell(
			string.format(
				"[ledger] %s refused: code=%s reason=%s op=%s",
				where,
				tostring(code),
				tostring(reason),
				tostring(opIndex)
			)
		)
		return "unavailable"
	end

	-- The carried units that differ between two records, the ids of `order` first, then by id.
	local function carriedChanges(base: any, nextRecord: any, order: { string }): { any }
		local before, after = read(base).totals, read(nextRecord).totals
		local rest: { string } = {}
		for _, map in { before, after } do
			for itemId in map do
				if table.find(order, itemId) == nil and table.find(rest, itemId) == nil then
					table.insert(rest, itemId)
				end
			end
		end
		table.sort(rest)
		local changes: { any } = {}
		local done: { [string]: boolean } = {}
		for _, list in { order, rest } do
			for _, itemId in list do
				local delta = (after[itemId] or 0) - (before[itemId] or 0)
				if delta ~= 0 and not done[itemId] then
					done[itemId] = true
					table.insert(changes, table.freeze({ itemId = itemId, delta = delta }))
				end
			end
		end
		return table.freeze(changes)
	end

	-- Asks the hook about the units that come and go between two records, by id and location (see "Unit attributes").
	-- Raises when the hook does or a departure is refused. Without such units there is no draft.
	local function openDraft(
		hook: UnitSource,
		player: any,
		origin: string,
		base: any,
		nextRecord: any
	): (UnitDraft?, { any })
		local before: { [string]: string }, after: { [string]: boolean } = {}, {}
		for _, entry in ipairs(base.entries) do
			before[entry.instanceId] = entry.location
		end
		local claims: { any }, departures: { any } = {}, {}
		for _, entry in ipairs(nextRecord.entries) do
			after[entry.instanceId] = true
			local from = before[entry.instanceId]
			if
				entry.location == "carried"
				and entry.quantity == 1
				and entry.attributes == nil
				and (from == nil or from == "stash")
			then
				table.insert(claims, entry)
			end
		end
		for _, entry in ipairs(base.entries) do
			if not after[entry.instanceId] then
				table.insert(departures, entry)
			end
		end
		local sets: { any } = {}
		if #claims == 0 and #departures == 0 then
			return nil, sets
		end
		local draft = hook.open(player, origin)
		for _, entry in departures do
			if draft.depart(entry) ~= true then
				error("departure refused: " .. entry.instanceId, 0)
			end
		end
		for _, entry in claims do
			local attributes = draft.claim(entry.itemId, entry.instanceId)
			if attributes ~= nil then
				table.insert(
					sets,
					{ op = "set-attributes", instanceId = entry.instanceId, attributes = attributes }
				)
			end
		end
		return draft, sets
	end

	-- The one way from an answer of the translator to a plan. `extraOps(ops)` may add operations the grid does not show.
	local function planTranslated(
		where: string,
		player: any,
		base: any,
		translated: any,
		order: { string },
		extraOps: ((ops: { any }) -> ())?
	): (Planned?, string?)
		if not translated.ok then
			return nil, fault(where, translated.code, translated.reason, nil)
		end
		if extraOps ~= nil then
			extraOps(translated.ops)
		end
		local token = nil
		local draft: UnitDraft? = nil
		if #translated.ops > 0 then
			local code, reason, opIndex
			token, code, reason, opIndex = store.plan(player, translated.ops)
			if token == nil then
				return nil, fault(where, code, reason, opIndex)
			end
			if instances ~= nil and where ~= "layout" then
				local origin = if where == "deposit" or where == "withdraw" then "stash" else "grant"
				local asked, opened, sets = pcall(openDraft, instances, player, origin, base, token.next)
				if not asked then
					return nil, fault(where, "instances", opened, nil)
				end
				draft = opened
				if #sets > 0 then
					-- The same operations again, so ids and cells stay; only the attributes are new.
					table.move(sets, 1, #sets, #translated.ops + 1, translated.ops)
					token, code, reason, opIndex = store.plan(player, translated.ops)
					if token == nil then
						return nil, fault(where, code, reason, opIndex)
					end
				end
			end
			if token.base ~= base then
				return nil, fault(where, "stale", nil, nil)
			end
			local onlySets = true
			for _, op in translated.ops do
				onlySets = onlySets and op.op == "set-attributes"
			end
			skipped[token.next] = (skipped[base] or 0) + (if onlySets then 1 else 0)
		end
		return table.freeze({
			player = player,
			base = base,
			token = token,
			changes = if token ~= nil then carriedChanges(base, token.next, order) else table.freeze({}),
			draft = draft,
		}),
			nil
	end

	local function planGrid(
		where: string,
		player: any,
		base: any,
		nextState: any,
		declaration: any,
		order: { string },
		extraOps: ((ops: { any }) -> ())?
	): (Planned?, string?)
		local translated = translator.plan(base, nextState, declaration)
		return planTranslated(where, player, base, translated, order, extraOps)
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
		local record = store.record(player)
		if record == nil then
			return nil, "unavailable"
		end
		local base = read(record).state
		local nextState, _, code
		if op.kind == "add" then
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
		local units = { [op.itemId] = op.n }
		return planGrid(op.kind, player, record, nextState, {
			created = if op.kind == "add" then units else {},
			destroyed = if op.kind == "remove" then units else {},
			transfers = {},
		}, { op.itemId }, nil)
	end

	function gate.planExchange(player: any, removing: Units, adding: Units): (Planned?, string?)
		for _, units in { removing, adding } :: { any } do
			if type(units) ~= "table" then
				return nil, "bad-op"
			end
			for itemId, n in units do
				if type(itemId) ~= "string" or not isInt(n) or n < 1 then
					return nil, "bad-amount"
				end
			end
		end
		local record = store.record(player)
		if record == nil then
			return nil, "unavailable"
		end
		local state = read(record).state
		local order: { string } = {}
		for _, step in { { units = removing, run = owner.remove }, { units = adding, run = owner.add } } do
			for _, itemId in owner.addOrder(step.units, ownerCtx) do
				local nextState, _, code = step.run(state, itemId, step.units[itemId])
				if code ~= nil then
					return nil, code
				end
				state = nextState
				table.insert(order, itemId)
			end
		end
		return planGrid("exchange", player, record, state, {
			created = table.clone(adding),
			destroyed = table.clone(removing),
			transfers = {},
		}, order, nil)
	end

	function gate.planClear(player: any): (Planned?, string?)
		local record = store.record(player)
		if record == nil then
			return nil, "unavailable"
		end
		return planGrid("clear", player, record, EMPTY.state, {
			created = {},
			destroyed = table.clone(read(record).totals),
			transfers = {},
		}, {}, nil)
	end

	function gate.planEquipment(player: any, change: EquipmentChange): (Planned?, string?)
		local record = store.record(player)
		if record == nil then
			return nil, "unavailable"
		end
		local now = read(record)
		local state = now.state
		local transfers: { any } = {}
		local destroyed: Units = {}
		local order: { string } = {}
		local wornById: { [string]: any } = {}
		for _, entry in now.worn do
			wornById[entry.instanceId] = entry
		end
		local equip = change.equip
		if equip ~= nil then
			local placement = state.grid.items[equip.instanceId]
			if placement == nil then
				return nil, "unknown-instance"
			end
			if placement.entry.secured == true then
				return nil, "secured"
			end
			local nextState, _, code = owner.removeFrom(state, equip.instanceId, placement.entry.quantity)
			if code ~= nil then
				return nil, code
			end
			state = nextState
			table.insert(order, placement.entry.itemId)
			table.insert(transfers, { kind = "equip", instanceId = equip.instanceId, slot = equip.slot })
		end
		for _, id in change.unequip or {} do
			local entry = wornById[id]
			if entry == nil then
				return nil, "unknown-instance"
			end
			local gridEntry, badEntry = translator.toGrid(entry)
			if gridEntry == nil then
				return nil, fault("unequip", badEntry, id, nil)
			end
			local nextState, code = owner.insertEntry(state, gridEntry)
			if code ~= nil then
				return nil, code
			end
			state = nextState
			local cell = state.grid.items[id]
			table.insert(order, entry.itemId)
			table.insert(
				transfers,
				{ kind = "unequip", instanceId = id, x = cell.x, y = cell.y, rotated = cell.rotated }
			)
		end
		for _, id in change.remove or {} do
			local entry = wornById[id]
			if entry == nil then
				return nil, "unknown-instance"
			end
			destroyed[entry.itemId] = (destroyed[entry.itemId] or 0) + entry.quantity
			table.insert(transfers, { kind = "remove-worn", instanceId = id })
		end
		for _, id in change.stash or {} do
			if wornById[id] == nil then
				return nil, "unknown-instance"
			end
			table.insert(transfers, { kind = "stash-worn", instanceId = id })
		end
		local declaration = { created = {}, destroyed = destroyed, transfers = transfers }
		return planGrid("equipment", player, record, state, declaration, order, nil)
	end

	function gate.planStash(player: any, request: StashRequest): (Planned?, string?)
		if type(request) ~= "table" or (request.kind ~= "deposit" and request.kind ~= "withdraw") then
			return nil, "bad-op"
		end
		if type(request.itemId) ~= "string" or not isInt(request.quantity) or request.quantity < 1 then
			return nil, "bad-amount"
		end
		local record = store.record(player)
		if record == nil then
			return nil, "unavailable"
		end
		local run = if request.kind == "deposit" then owner.remove else owner.add
		local nextState, _, code = run(read(record).state, request.itemId, request.quantity)
		if code ~= nil then
			return nil, code
		end
		local translated = translator.planStash(record, nextState, request)
		return planTranslated(request.kind, player, record, translated, { request.itemId }, nil)
	end

	function gate.planAttributes(player: any, request: AttributeRequest): (Planned?, string?)
		if type(request) ~= "table" or type(request.set) ~= "table" or #request.set == 0 then
			return nil, "bad-op"
		end
		local sets: { any } = {}
		local wanted: { [string]: boolean } = {}
		for _, change in ipairs(request.set) do
			if
				type(change) ~= "table"
				or type(change.instanceId) ~= "string"
				or type(change.attributes) ~= "table"
				or wanted[change.instanceId]
			then
				return nil, "bad-op"
			end
			wanted[change.instanceId] = true
			table.insert(
				sets,
				{ op = "set-attributes", instanceId = change.instanceId, attributes = change.attributes }
			)
		end
		local remove = request.remove
		if remove ~= nil then
			if type(remove) ~= "table" then
				return nil, "bad-op"
			elseif type(remove.itemId) ~= "string" or not isInt(remove.n) or remove.n < 1 then
				return nil, "bad-amount"
			end
		end
		local record = store.record(player)
		if record == nil then
			return nil, "unavailable"
		end
		local state = read(record).state
		local destroyed: Units = {}
		local order: { string } = {}
		if remove ~= nil then
			local nextState, _, code = owner.remove(state, remove.itemId, remove.n)
			if code ~= nil then
				return nil, code
			end
			state = nextState
			destroyed[remove.itemId] = remove.n
			table.insert(order, remove.itemId)
		end
		-- Every target must still be there after the removal, which only touches carried entries.
		for _, entry in ipairs(record.entries) do
			if entry.location ~= "carried" or state.grid.items[entry.instanceId] ~= nil then
				wanted[entry.instanceId] = nil
			end
		end
		if next(wanted) ~= nil then
			return nil, "unknown-instance"
		end
		local declaration = { created = {}, destroyed = destroyed, transfers = {} }
		return planGrid("attributes", player, record, state, declaration, order, function(ops)
			table.move(sets, 1, #sets, #ops + 1, ops)
		end)
	end

	function gate.commit(player: any, planned: Planned): (boolean, string?)
		if type(planned) ~= "table" or planned.base == nil or type(planned.changes) ~= "table" then
			return false, "bad-op"
		end
		if planned.player ~= player or store.record(player) ~= planned.base then
			return false, "stale"
		end
		local draft = planned.draft
		if draft ~= nil then
			local asked, fresh = pcall(draft.check)
			if not asked then
				fault("commit", "instances", fresh, nil)
			end
			if not asked or fresh ~= true then
				return false, "stale"
			end
		end
		if planned.token ~= nil and store.commit(player, planned.token) ~= true then
			return false, "stale"
		end
		if draft ~= nil then
			local settled, problem = pcall(draft.settle)
			if not settled then
				tell("[ledger] committed, but the instance draft did not settle: " .. tostring(problem))
			end
		end
		return true, nil
	end

	function gate.fitCount(player: any, itemId: string, wanted: number): number
		if type(itemId) ~= "string" or not isInt(wanted) or wanted < 1 then
			return 0
		end
		local _, added = owner.addUpTo(current(player).state, itemId, wanted)
		return added
	end

	function gate.canAcceptBasket(player: any, basket: Units, alsoRemoving: Units?): boolean
		return owner.canAcceptBasket(current(player).state, basket, alsoRemoving)
	end

	function gate.addOrder(basket: Units): { string }
		return owner.addOrder(basket, ownerCtx)
	end

	function gate.loadSplit(counts: Units): (Units, Units, string?)
		return owner.loadSplit(counts, ownerCtx)
	end

	function gate.revision(player: any): number
		local record = store.record(player)
		return if record == nil then 0 else record.revision - (skipped[record] or 0)
	end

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
		local record = store.record(player)
		if record == nil then
			return false, "unavailable"
		end
		local grid = read(record).state.grid
		if grid.items[op.id] == nil then
			return false, "not_found"
		end
		local gi = grids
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
		local nextState = { grid = nextGrid, ctx = ownerCtx }
		local declaration = { created = {}, destroyed = {}, transfers = {} }
		-- A move onto its own cell changes nothing, but it was accepted: the client gets a new revision.
		local planned = planGrid("layout", player, record, nextState, declaration, {}, function(ops)
			local placement = nextGrid.items[op.id]
			if #ops == 0 and placement ~= nil then
				table.insert(ops, {
					op = "move",
					instanceId = op.id,
					location = "carried",
					x = placement.x,
					y = placement.y,
					rotated = placement.rotated,
				})
			end
		end)
		if planned == nil then
			return false, "unavailable"
		end
		local done, commitCode = gate.commit(player, planned)
		if not done then
			return false, fault("layout", commitCode, nil, nil)
		end
		return true, nil
	end

	function gate.view(player: any): { width: number, height: number, stacks: { StackView } }
		local grid = current(player).state.grid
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
		local p = current(player).state.grid.items[instanceId]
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

	function gate.worn(player: any): { [string]: { instanceId: string, itemId: string, extras: any } }
		local out: { [string]: any } = {}
		for slot, entry in current(player).worn do
			out[slot] = {
				instanceId = entry.instanceId,
				itemId = entry.itemId,
				extras = copyPlain(entry.attributes or {}, 1),
			}
		end
		return out
	end

	function gate.totals(player: any): Units
		return table.clone(current(player).totals)
	end

	function gate.checkInvariant(
		player: any,
		getQty: (itemId: string) -> number,
		extraIds: { string }?
	): (boolean, { any }, string?)
		local state = current(player).state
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
