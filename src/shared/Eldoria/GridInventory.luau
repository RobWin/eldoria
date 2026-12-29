--!strict
-- Pure-Luau rectangular grid inventory (issue #28). No Roblox services, no instances, no
-- ItemData dependency: item footprints come from the caller through `ctx.defs`. Written from the
-- design in docs/INVENTORY-DESIGN.md; GridPack is archived and is not used (docs/REUSE-STRATEGY.md).
-- Coordinates are 1-based (x = column, y = row, origin top-left). Every operation is immutable:
-- success returns a new grid; failure returns the ORIGINAL grid table plus a stable error code.

export type Entry = { instanceId: string, itemId: string, quantity: number, secured: boolean }
export type Def = { width: number, height: number, canRotate: boolean, maxStack: number }
export type Placement = { entry: Entry, x: number, y: number, rotated: boolean, w: number, h: number }
export type Grid = {
	width: number,
	height: number,
	items: { [string]: Placement },
	revision: number,
}
export type Context = {
	defs: (itemId: string) -> Def?,
	newId: (() -> string)?,
	-- Optional, used by rebuild only.
	width: number?,
	height: number?,
	-- Optional removal comparator: worse(a, b) is true when entry a must be removed before entry b
	-- (strict; see removeQuantity). Nothing in production passes it yet.
	worse: ((a: any, b: any) -> boolean)?,
}

local GridInventory = {}

-- Error codes: bad-entry, bad-quantity, unknown-item, duplicate-id, out-of-bounds, blocked,
-- not-rotatable, unknown-instance, overflow, no-id-source, secured-mismatch, item-mismatch,
-- bad-amount, no-space, full-stack, same-instance, bad-position, bad-extra, extra-mismatch.

function GridInventory.new(width: number, height: number): Grid
	assert(
		width >= 1 and width == math.floor(width) and height >= 1 and height == math.floor(height),
		"grid size must be positive integers"
	)
	return { width = width, height = height, items = {}, revision = 0 }
end

local function isInt(value: any): boolean
	return type(value) == "number" and value == math.floor(value) and value > -math.huge and value < math.huge
end

local function copy(grid: Grid): Grid
	return {
		width = grid.width,
		height = grid.height,
		items = table.clone(grid.items),
		revision = grid.revision + 1,
	}
end

local function footprint(def: Def, rotated: boolean): (number, number)
	if rotated then
		return def.height, def.width
	end
	return def.width, def.height
end
GridInventory.footprint = footprint

-- EXTENSIBLE RECORDS: an entry may carry fields beyond the four core ones (for example a future
-- `Condition` or gear record). Every operation that rebuilds an entry copies those fields (plain
-- data, deep copy), serialize stores them under the item's `extra` table and deserialize restores
-- them. Count ledgers (rebuild/simulate/GridOwner.add) create plain stacks without extras.
local CORE_KEYS: { [string]: boolean } = { instanceId = true, itemId = true, quantity = true, secured = true }
local MAX_EXTRA_DEPTH = 4
local MAX_EXTRA_FIELDS = 32
local MAX_EXTRA_NODES = 256
local MAX_EXTRA_STRING = 256

-- Plain data only: strings (length-capped), finite numbers, booleans and tables of those (string or
-- number keys), bounded depth and a total node budget. No functions, userdata, NaN/infinity. The
-- depth bound also rejects cycles before any recursion can run away.
local function isPlain(value: any, depth: number, budget: { n: number }): boolean
	budget.n += 1
	if budget.n > MAX_EXTRA_NODES then
		return false
	end
	local kind = type(value)
	if kind == "string" then
		return #value <= MAX_EXTRA_STRING
	elseif kind == "boolean" then
		return true
	elseif kind == "number" then
		return value == value and value ~= math.huge and value ~= -math.huge
	elseif kind == "table" then
		if depth > MAX_EXTRA_DEPTH then
			return false
		end
		for k, v in value do
			if type(k) == "string" then
				if #k > MAX_EXTRA_STRING then
					return false
				end
			elseif type(k) ~= "number" or k ~= k then
				return false
			end
			if not isPlain(v, depth + 1, budget) then
				return false
			end
		end
		return true
	end
	return false
end

-- Validates the top-level fields of `source`. skipCore = true ignores the four core keys (an
-- entry); false rejects them (a serialized `extra` table). Same rules for every entry point.
local function fieldsValid(source: any, skipCore: boolean): boolean
	local fields = 0
	local budget = { n = 0 }
	for k, v in source do
		if CORE_KEYS[k] then
			if not skipCore then
				return false
			end
		else
			if type(k) ~= "string" or #k > MAX_EXTRA_STRING then
				return false
			end
			fields += 1
			if fields > MAX_EXTRA_FIELDS or not isPlain(v, 1, budget) then
				return false
			end
		end
	end
	return true
end

-- Safe for validated data only (depth-bounded), so it never recurses on cycles.
local function copyPlain(value: any, depth: number): any
	if type(value) ~= "table" then
		return value
	end
	local out: any = {}
	for k, v in value do
		out[k] = if depth < MAX_EXTRA_DEPTH then copyPlain(v, depth + 1) else v
	end
	return out
end

local function deepEqual(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

-- Stack identity: two entries share a stack only when every non-core field is deep-equal in both
-- directions (nil == nil). Both entries must already be validated (depth/node bounded).
local function sameExtras(a: any, b: any): boolean
	for k, v in a do
		if not CORE_KEYS[k] and not deepEqual(v, b[k]) then
			return false
		end
	end
	for k, v in b do
		if not CORE_KEYS[k] and a[k] == nil and v ~= nil then
			return false
		end
	end
	return true
end

local function cloneEntry(entry: Entry, quantity: number?): Entry
	if not fieldsValid(entry, true) then
		error("bad-extra")
	end
	local out: any = {}
	for k, v in entry :: any do
		if not CORE_KEYS[k] then
			out[k] = copyPlain(v, 1)
		end
	end
	out.instanceId = entry.instanceId
	out.itemId = entry.itemId
	out.quantity = quantity or entry.quantity
	out.secured = entry.secured
	return out :: Entry
end

-- Checks an entry and returns its definition, or nil plus an error code.
local function checkEntry(entry: any, ctx: Context): (Def?, string?)
	if
		type(entry) ~= "table"
		or type(entry.instanceId) ~= "string"
		or entry.instanceId == ""
		or type(entry.itemId) ~= "string"
		or type(entry.secured) ~= "boolean"
	then
		return nil, "bad-entry"
	end
	if not fieldsValid(entry, true) then
		return nil, "bad-extra"
	end
	if not isInt(entry.quantity) or entry.quantity < 1 then
		return nil, "bad-quantity"
	end
	local def = ctx.defs(entry.itemId)
	if
		def == nil
		or not isInt(def.width)
		or not isInt(def.height)
		or def.width < 1
		or def.height < 1
		or not isInt(def.maxStack)
		or def.maxStack < 1
	then
		return nil, "unknown-item"
	end
	if entry.quantity > def.maxStack then
		return nil, "bad-quantity"
	end
	return def, nil
end

local function fits(
	grid: Grid,
	x: number,
	y: number,
	w: number,
	h: number,
	ignoreId: string?
): (boolean, string?)
	if not isInt(x) or not isInt(y) then
		return false, "bad-position"
	end
	if x < 1 or y < 1 or x + w - 1 > grid.width or y + h - 1 > grid.height then
		return false, "out-of-bounds"
	end
	for id, p in grid.items do
		if id ~= ignoreId and x < p.x + p.w and p.x < x + w and y < p.y + p.h and p.y < y + h then
			return false, "blocked"
		end
	end
	return true, nil
end

local function sortedIds(grid: Grid): { string }
	local ids = {}
	for id in grid.items do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

-- First free spot scanning rows top to bottom, columns left to right; unrotated before rotated.
local function findSpot(grid: Grid, def: Def): (number?, number?, boolean?)
	for y = 1, grid.height do
		for x = 1, grid.width do
			if fits(grid, x, y, def.width, def.height, nil) then
				return x, y, false
			end
			if def.canRotate and def.width ~= def.height and fits(grid, x, y, def.height, def.width, nil) then
				return x, y, true
			end
		end
	end
	return nil, nil, nil
end

local function withPlacement(grid: Grid, entry: Entry, x: number, y: number, rotated: boolean, def: Def): Grid
	local w, h = footprint(def, rotated)
	local nextGrid = copy(grid)
	nextGrid.items[entry.instanceId] =
		{ entry = cloneEntry(entry), x = x, y = y, rotated = rotated, w = w, h = h }
	return nextGrid
end

function GridInventory.place(
	grid: Grid,
	entry: Entry,
	x: number,
	y: number,
	rotated: boolean,
	ctx: Context
): (Grid, boolean, string?)
	local def, err = checkEntry(entry, ctx)
	if def == nil then
		return grid, false, err
	end
	if grid.items[entry.instanceId] ~= nil then
		return grid, false, "duplicate-id"
	end
	if rotated and not def.canRotate then
		return grid, false, "not-rotatable"
	end
	local w, h = footprint(def, rotated)
	local okFit, fitErr = fits(grid, x, y, w, h, nil)
	if not okFit then
		return grid, false, fitErr
	end
	return withPlacement(grid, entry, x, y, rotated, def), true, nil
end

-- Places one stack at the first free spot. On failure returns code "overflow" and the unplaced entry.
function GridInventory.autoPlace(grid: Grid, entry: Entry, ctx: Context): (Grid, boolean, string?, Entry?)
	local def, err = checkEntry(entry, ctx)
	if def == nil then
		return grid, false, err, nil
	end
	if grid.items[entry.instanceId] ~= nil then
		return grid, false, "duplicate-id", nil
	end
	local x, y, rotated = findSpot(grid, def)
	if x == nil or y == nil or rotated == nil then
		return grid, false, "overflow", entry
	end
	return withPlacement(grid, entry, x, y, rotated, def), true, nil, nil
end

function GridInventory.move(
	grid: Grid,
	instanceId: string,
	x: number,
	y: number,
	rotated: boolean?,
	ctx: Context
): (Grid, boolean, string?)
	local p = grid.items[instanceId]
	if p == nil then
		return grid, false, "unknown-instance"
	end
	local def = ctx.defs(p.entry.itemId)
	if def == nil then
		return grid, false, "unknown-item"
	end
	local wantRotated = if rotated == nil then p.rotated else rotated
	if wantRotated ~= p.rotated and not def.canRotate then
		return grid, false, "not-rotatable"
	end
	local w, h = footprint(def, wantRotated)
	local okFit, fitErr = fits(grid, x, y, w, h, instanceId)
	if not okFit then
		return grid, false, fitErr
	end
	local nextGrid = copy(grid)
	nextGrid.items[instanceId] =
		{ entry = cloneEntry(p.entry), x = x, y = y, rotated = wantRotated, w = w, h = h }
	return nextGrid, true, nil
end

-- Toggles rotation around the same top-left cell; only when the rotated footprint fits.
function GridInventory.rotate(grid: Grid, instanceId: string, ctx: Context): (Grid, boolean, string?)
	local p = grid.items[instanceId]
	if p == nil then
		return grid, false, "unknown-instance"
	end
	return GridInventory.move(grid, instanceId, p.x, p.y, not p.rotated, ctx)
end

function GridInventory.remove(grid: Grid, instanceId: string): (Grid, boolean, string?, Entry?)
	local p = grid.items[instanceId]
	if p == nil then
		return grid, false, "unknown-instance", nil
	end
	local nextGrid = copy(grid)
	nextGrid.items[instanceId] = nil
	return nextGrid, true, nil, p.entry
end

-- Moves as much as fits from `fromId` into `toId` (same item, same secured flag). An emptied source
-- is removed. Total quantity is conserved.
function GridInventory.merge(grid: Grid, fromId: string, toId: string, ctx: Context): (Grid, boolean, string?)
	if fromId == toId then
		return grid, false, "same-instance"
	end
	local from, to = grid.items[fromId], grid.items[toId]
	if from == nil or to == nil then
		return grid, false, "unknown-instance"
	end
	if from.entry.itemId ~= to.entry.itemId then
		return grid, false, "item-mismatch"
	end
	if from.entry.secured ~= to.entry.secured then
		return grid, false, "secured-mismatch"
	end
	-- Validate BOTH entries (depth/node bounded) before the recursive sameExtras/deepEqual: an entry
	-- corrupted behind the API (for example a cyclic extra) returns an error instead of recursing.
	if not fieldsValid(from.entry, true) or not fieldsValid(to.entry, true) then
		return grid, false, "bad-extra"
	end
	if not sameExtras(from.entry, to.entry) then
		return grid, false, "extra-mismatch"
	end
	local def = ctx.defs(to.entry.itemId)
	if def == nil then
		return grid, false, "unknown-item"
	end
	local room = def.maxStack - to.entry.quantity
	if room <= 0 then
		return grid, false, "full-stack"
	end
	local moved = math.min(room, from.entry.quantity)
	local nextGrid = copy(grid)
	nextGrid.items[toId] = {
		entry = cloneEntry(to.entry, to.entry.quantity + moved),
		x = to.x,
		y = to.y,
		rotated = to.rotated,
		w = to.w,
		h = to.h,
	}
	if moved == from.entry.quantity then
		nextGrid.items[fromId] = nil
	else
		nextGrid.items[fromId] = {
			entry = cloneEntry(from.entry, from.entry.quantity - moved),
			x = from.x,
			y = from.y,
			rotated = from.rotated,
			w = from.w,
			h = from.h,
		}
	end
	return nextGrid, true, nil
end

-- Splits `amount` off a stack into a new stack (id from ctx.newId) at the first free spot.
function GridInventory.split(
	grid: Grid,
	instanceId: string,
	amount: number,
	ctx: Context
): (Grid, boolean, string?, string?)
	local p = grid.items[instanceId]
	if p == nil then
		return grid, false, "unknown-instance", nil
	end
	if not isInt(amount) or amount < 1 or amount >= p.entry.quantity then
		return grid, false, "bad-amount", nil
	end
	local def = ctx.defs(p.entry.itemId)
	if def == nil then
		return grid, false, "unknown-item", nil
	end
	if ctx.newId == nil then
		return grid, false, "no-id-source", nil
	end
	local newId = ctx.newId()
	if type(newId) ~= "string" or newId == "" or grid.items[newId] ~= nil then
		return grid, false, "duplicate-id", nil
	end
	local x, y, rotated = findSpot(grid, def)
	if x == nil or y == nil or rotated == nil then
		return grid, false, "no-space", nil
	end
	local nextGrid = copy(grid)
	nextGrid.items[instanceId] = {
		entry = cloneEntry(p.entry, p.entry.quantity - amount),
		x = p.x,
		y = p.y,
		rotated = p.rotated,
		w = p.w,
		h = p.h,
	}
	local w, h = footprint(def, rotated)
	nextGrid.items[newId] = {
		entry = (function(): Entry
			local part: any = cloneEntry(p.entry, amount)
			part.instanceId = newId
			return part
		end)(),
		x = x,
		y = y,
		rotated = rotated,
		w = w,
		h = h,
	}
	return nextGrid, true, nil, newId
end

-- Adds a (possibly over-stack-size) quantity: tops up existing stacks in instanceId order, then
-- places new stacks. Returns (grid, unplaced, code). `unplaced` is nil when everything fit, else an
-- entry holding the remainder (never silently dropped). On an error code the grid is unchanged.
function GridInventory.insert(grid: Grid, entry: Entry, ctx: Context): (Grid, Entry?, string?)
	if type(entry) ~= "table" then
		return grid, nil, "bad-entry"
	end
	-- Validate identity/quantity ignoring the maxStack cap (insert may exceed it).
	local def = ctx.defs(entry.itemId)
	if type(entry.itemId) ~= "string" or def == nil then
		return grid, nil, "unknown-item"
	end
	if type(entry.instanceId) ~= "string" or entry.instanceId == "" or type(entry.secured) ~= "boolean" then
		return grid, nil, "bad-entry"
	end
	if not fieldsValid(entry, true) then
		return grid, nil, "bad-extra"
	end
	if not isInt(entry.quantity) or entry.quantity < 1 then
		return grid, nil, "bad-quantity"
	end
	if grid.items[entry.instanceId] ~= nil then
		return grid, nil, "duplicate-id"
	end
	local current = grid
	local remaining = entry.quantity
	for _, id in sortedIds(grid) do
		if remaining == 0 then
			break
		end
		local p = current.items[id]
		if
			p.entry.itemId == entry.itemId
			and p.entry.secured == entry.secured
			and p.entry.quantity < def.maxStack
			and sameExtras(p.entry, entry)
		then
			local add = math.min(remaining, def.maxStack - p.entry.quantity)
			local nextGrid = copy(current)
			nextGrid.items[id] = {
				entry = cloneEntry(p.entry, p.entry.quantity + add),
				x = p.x,
				y = p.y,
				rotated = p.rotated,
				w = p.w,
				h = p.h,
			}
			current = nextGrid
			remaining -= add
		end
	end
	local usedOwnId = false
	while remaining > 0 do
		local x, y, rotated = findSpot(current, def)
		if x == nil or y == nil or rotated == nil then
			break
		end
		local id = entry.instanceId
		if usedOwnId then
			if ctx.newId == nil then
				return grid, nil, "no-id-source"
			end
			id = ctx.newId()
			if type(id) ~= "string" or id == "" or current.items[id] ~= nil then
				return grid, nil, "duplicate-id"
			end
		end
		usedOwnId = true
		local chunk = math.min(remaining, def.maxStack)
		local chunkEntry: any = cloneEntry(entry, chunk)
		chunkEntry.instanceId = id
		current = withPlacement(current, chunkEntry, x, y, rotated, def)
		remaining -= chunk
	end
	if remaining > 0 then
		return current, cloneEntry(entry, remaining), nil
	end
	return current, nil, nil
end

-- instanceId occupying cell (x, y), if any.
function GridInventory.occupantAt(grid: Grid, x: number, y: number): string?
	for id, p in grid.items do
		if x >= p.x and x < p.x + p.w and y >= p.y and y < p.y + p.h then
			return id
		end
	end
	return nil
end

-- Set of occupied cells keyed "x,y" (for presentation / tests).
function GridInventory.occupiedCells(grid: Grid): { [string]: string }
	local cells: { [string]: string } = {}
	for id, p in grid.items do
		for cy = p.y, p.y + p.h - 1 do
			for cx = p.x, p.x + p.w - 1 do
				cells[cx .. "," .. cy] = id
			end
		end
	end
	return cells
end

function GridInventory.totalQuantity(grid: Grid, itemId: string?): number
	local total = 0
	for _, p in grid.items do
		if itemId == nil or p.entry.itemId == itemId then
			total += p.entry.quantity
		end
	end
	return total
end

-- Full consistency check: in bounds, no overlap, quantity within maxStack, footprint matches the
-- definition, key equals instanceId. Returns (true, nil) or (false, code).
function GridInventory.validate(grid: Grid, ctx: Context): (boolean, string?)
	local cells: { [string]: boolean } = {}
	for id, p in grid.items do
		local def, err = checkEntry(p.entry, ctx)
		if def == nil then
			return false, err
		end
		if p.entry.instanceId ~= id then
			return false, "duplicate-id"
		end
		if p.rotated and not def.canRotate then
			return false, "not-rotatable"
		end
		local w, h = footprint(def, p.rotated)
		if p.w ~= w or p.h ~= h then
			return false, "bad-entry"
		end
		if
			not isInt(p.x)
			or not isInt(p.y)
			or p.x < 1
			or p.y < 1
			or p.x + w - 1 > grid.width
			or p.y + h - 1 > grid.height
		then
			return false, "out-of-bounds"
		end
		for cy = p.y, p.y + h - 1 do
			for cx = p.x, p.x + w - 1 do
				local key = cx .. "," .. cy
				if cells[key] then
					return false, "blocked"
				end
				cells[key] = true
			end
		end
	end
	return true, nil
end

-- Ledger helpers (removeQuantity / simulate / rebuild) -------------------------------------------

-- Removes up to `amount` of `itemId` and returns (grid, removed, code).
-- REMOVAL ORDER (deterministic): smallest stack first; ties go to the highest instanceId (string
-- order, i.e. the last-added stack under a monotonically increasing id source). Emptied stacks
-- disappear (their ids are retired); the last touched stack keeps the rest and keeps its id.
-- `secured` stacks are NEVER removable (protected loot): they are skipped, so `removed` can be lower
-- than `amount`. When `removed < amount` the removable part is still taken and the code is
-- "insufficient"; when nothing was removed the ORIGINAL grid is returned. Bad input returns the
-- original grid, 0 and "bad-amount"/"bad-entry".
-- OPTIONAL `worse(a, b)` (entries; true = a goes before b, strict and deterministic): when given it is
-- compared FIRST, and only entries it ranks equal fall back to the order above. Without it the
-- behaviour is exactly the one above. Unwired: no production caller passes it yet (ADR 0027 slice 4b-2).
function GridInventory.removeQuantity(
	grid: Grid,
	itemId: string,
	amount: number,
	worse: ((a: any, b: any) -> boolean)?
): (Grid, number, string?)
	if type(itemId) ~= "string" then
		return grid, 0, "bad-entry"
	end
	if not isInt(amount) or amount < 1 then
		return grid, 0, "bad-amount"
	end
	local candidates: { string } = {}
	for id, p in grid.items do
		if p.entry.itemId == itemId and not p.entry.secured then
			table.insert(candidates, id)
		end
	end
	table.sort(candidates, function(a: string, b: string): boolean
		local ea, eb = grid.items[a].entry, grid.items[b].entry
		if worse ~= nil then
			if worse(ea, eb) then
				return true
			end
			if worse(eb, ea) then
				return false
			end
		end
		local qa, qb = ea.quantity, eb.quantity
		if qa ~= qb then
			return qa < qb
		end
		return a > b
	end)
	local nextGrid = copy(grid)
	local remaining = amount
	for _, id in candidates do
		if remaining == 0 then
			break
		end
		local p = nextGrid.items[id]
		local take = math.min(remaining, p.entry.quantity)
		if take == p.entry.quantity then
			nextGrid.items[id] = nil
		else
			nextGrid.items[id] = {
				entry = cloneEntry(p.entry, p.entry.quantity - take),
				x = p.x,
				y = p.y,
				rotated = p.rotated,
				w = p.w,
				h = p.h,
			}
		end
		remaining -= take
	end
	local removed = amount - remaining
	if removed == 0 then
		return grid, 0, "insufficient"
	end
	return nextGrid, removed, if remaining > 0 then "insufficient" else nil
end

-- Item ids of a {[itemId] = count} ledger: larger footprint (area) first, then itemId. Unknown items
-- sort last. Shared by simulate and rebuild so both place in the same order.
local function orderedLedger(counts: { [string]: number }, ctx: Context): { string }
	local ids: { string } = {}
	for itemId in counts do
		table.insert(ids, itemId)
	end
	local function area(itemId: string): number
		local def = ctx.defs(itemId)
		if def == nil or not isInt(def.width) or not isInt(def.height) then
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

local function ledgerError(counts: any): string?
	if type(counts) ~= "table" then
		return "bad-entry"
	end
	for itemId, count in counts do
		if type(itemId) ~= "string" then
			return "bad-entry"
		end
		if not isInt(count) or count < 1 then
			return "bad-quantity"
		end
	end
	return nil
end

-- Inserts a ledger (always UNSECURED stacks: a plain ledger carries no secured information) in
-- orderedLedger order. Returns (grid, overflow ledger, code).
local function insertLedger(
	grid: Grid,
	counts: { [string]: number },
	ctx: Context,
	newId: () -> string
): (Grid, { [string]: number }, string?)
	local current = grid
	local overflow: { [string]: number } = {}
	local innerCtx: Context = { defs = ctx.defs, newId = newId }
	for _, itemId in orderedLedger(counts, ctx) do
		local count = counts[itemId]
		if ctx.defs(itemId) == nil then
			overflow[itemId] = count
		else
			local nextGrid, rest, code = GridInventory.insert(
				current,
				{ instanceId = newId(), itemId = itemId, quantity = count, secured = false },
				innerCtx
			)
			if code ~= nil then
				return grid, {}, code
			end
			current = nextGrid
			if rest ~= nil then
				overflow[itemId] = rest.quantity
			end
		end
	end
	return current, overflow, nil
end

export type SimReport = {
	fits: boolean,
	error: string?,
	overflow: { [string]: number },
	notRemoved: { [string]: number },
	grid: Grid,
}

-- Would `basket` ({[itemId] = count}) fit if `alsoRemoving` ({[itemId] = count}, optional) were taken
-- out first? Pure; `grid` is untouched and the resulting grid is in report.grid. Steps, in order:
-- (1) alsoRemoving is applied per item in itemId order with removeQuantity (smallest stack first,
-- then highest instanceId; secured stacks stay), (2) the basket is inserted in rebuild order (larger
-- footprint first, then itemId) with first-fit placement and stack top-up, as unsecured stacks.
-- NOTE: this removal order differs from the vendored Inventory.canAccept, which frees the LAST SLOT
-- first, so the two answers can differ on fragmented grids; a G2 capacity hook must pick one rule.
-- `fits` is false when anything overflows, an item is unknown, or a removal could not be satisfied.
function GridInventory.simulate(
	grid: Grid,
	basket: { [string]: number },
	alsoRemoving: { [string]: number }?,
	ctx: Context
): (boolean, SimReport)
	local report: SimReport = { fits = false, error = nil, overflow = {}, notRemoved = {}, grid = grid }
	local err = ledgerError(basket) or (if alsoRemoving ~= nil then ledgerError(alsoRemoving) else nil)
	if err ~= nil then
		report.error = err
		return false, report
	end
	local current = grid
	if alsoRemoving ~= nil then
		local removeIds: { string } = {}
		for itemId in alsoRemoving do
			table.insert(removeIds, itemId)
		end
		table.sort(removeIds)
		for _, itemId in removeIds do
			local want = alsoRemoving[itemId]
			local nextGrid, removed = GridInventory.removeQuantity(current, itemId, want, ctx.worse)
			current = nextGrid
			if removed < want then
				report.notRemoved[itemId] = want - removed
			end
		end
	end
	local counter = 0
	local function newId(): string
		repeat
			counter += 1
		until current.items["~sim" .. counter] == nil
		return "~sim" .. counter
	end
	local placed, overflow, code = insertLedger(current, basket, ctx, newId)
	if code ~= nil then
		report.error = code
		return false, report
	end
	report.grid = placed
	report.overflow = overflow
	report.fits = next(overflow) == nil and next(report.notRemoved) == nil
	return report.fits, report
end

-- Builds a new grid of ctx.width x ctx.height from a {[itemId] = count} ledger. Requires ctx.newId
-- (ids) and ctx.width/ctx.height. Fixed order: larger footprint (area) first, then itemId; stacks
-- are first-fit. Whatever does not fit (or has an unknown itemId) is returned in the overflow ledger
-- {itemId = count}, never dropped. A plain ledger has no secured or identity information, so every
-- stack is UNSECURED and gets a fresh id from ctx.newId. Returns (grid?, overflow, code); on error
-- grid is nil.
function GridInventory.rebuild(
	counts: { [string]: number },
	ctx: Context
): (Grid?, { [string]: number }, string?)
	if ctx.newId == nil then
		return nil, {}, "no-id-source"
	end
	local w, h = ctx.width, ctx.height
	if not isInt(w) or not isInt(h) or (w :: number) < 1 or (h :: number) < 1 then
		return nil, {}, "bad-size"
	end
	local err = ledgerError(counts)
	if err ~= nil then
		return nil, {}, err
	end
	local base = GridInventory.new(w :: number, h :: number)
	local nextGrid, overflow, code = insertLedger(base, counts, ctx, ctx.newId)
	if code ~= nil then
		return nil, {}, code
	end
	return nextGrid, overflow, nil
end

-- Serialization -----------------------------------------------------------------------------------

GridInventory.SERIAL_VERSION = 1
local MAX_DIM = 64

local function isArray(value: any): boolean
	if type(value) ~= "table" then
		return false
	end
	local n = 0
	for key in value do
		if type(key) ~= "number" then
			return false
		end
		n += 1
	end
	for i = 1, n do
		if value[i] == nil then
			return false
		end
	end
	return true
end

local function hasOnlyKeys(value: any, allowed: { [string]: boolean }): boolean
	for key in value do
		if type(key) ~= "string" or not allowed[key] then
			return false
		end
	end
	return true
end

local TOP_KEYS = { version = true, width = true, height = true, revision = true, items = true }
local ITEM_KEYS = {
	instanceId = true,
	itemId = true,
	quantity = true,
	secured = true,
	x = true,
	y = true,
	rotation = true,
	extra = true,
}

-- Extra fields of an entry (everything except the core keys), or nil when there are none.
local function extraOf(entry: any): any?
	local out: any = nil
	for k, v in entry do
		if not CORE_KEYS[k] then
			out = out or {}
			out[k] = copyPlain(v, 1)
		end
	end
	return out
end

-- Plain data: { version = 1, width, height, revision, items = array sorted by instanceId of
-- { instanceId, itemId, quantity, secured, x, y, rotation = 0|1 } }. instanceIds and `secured` are
-- stored verbatim, so a round trip keeps identity and protection. Footprints are not stored; they
-- come from the definitions on load. The grid is not mutated.
function GridInventory.serialize(grid: Grid): any
	local items = {}
	for _, id in sortedIds(grid) do
		local p = grid.items[id]
		if not fieldsValid(p.entry, true) then
			error("bad-extra")
		end
		table.insert(items, {
			instanceId = id,
			itemId = p.entry.itemId,
			quantity = p.entry.quantity,
			secured = p.entry.secured,
			x = p.x,
			y = p.y,
			rotation = if p.rotated then 1 else 0,
			extra = extraOf(p.entry),
		})
	end
	return {
		version = GridInventory.SERIAL_VERSION,
		width = grid.width,
		height = grid.height,
		revision = grid.revision,
		items = items,
	}
end

-- Rebuilds a grid from serialize() output. The STRUCTURE is checked first (table, version, whitelisted
-- keys, items is an array of tables, string ids, integer in-range sizes/coordinates, rotation 0|1,
-- boolean secured, integer quantity); only then are definitions applied and validate() run, so
-- validate never sees malformed data. Returns (grid, nil) or (nil, code); `data` is never mutated.
-- Codes: bad-data, bad-version, bad-shape, bad-entry, bad-quantity, out-of-bounds, duplicate-id,
-- unknown-item, plus validate's codes (blocked, not-rotatable, ...).
function GridInventory.deserialize(data: any, ctx: Context): (Grid?, string?)
	if type(data) ~= "table" then
		return nil, "bad-data"
	end
	if data.version ~= GridInventory.SERIAL_VERSION then
		return nil, "bad-version"
	end
	if not hasOnlyKeys(data, TOP_KEYS) then
		return nil, "bad-shape"
	end
	local width, height, revision = data.width, data.height, data.revision
	if
		not isInt(width)
		or not isInt(height)
		or width < 1
		or height < 1
		or width > MAX_DIM
		or height > MAX_DIM
		or not isInt(revision)
		or revision < 0
	then
		return nil, "bad-shape"
	end
	local list = data.items
	if not isArray(list) or #list > width * height then
		return nil, "bad-shape"
	end
	local grid: Grid = { width = width, height = height, items = {}, revision = revision }
	for _, raw in list do
		if type(raw) ~= "table" or not hasOnlyKeys(raw, ITEM_KEYS) then
			return nil, "bad-shape"
		end
		if type(raw.instanceId) ~= "string" or raw.instanceId == "" or type(raw.itemId) ~= "string" then
			return nil, "bad-entry"
		end
		if type(raw.secured) ~= "boolean" then
			return nil, "bad-entry"
		end
		if not isInt(raw.quantity) or raw.quantity < 1 then
			return nil, "bad-quantity"
		end
		if raw.rotation ~= 0 and raw.rotation ~= 1 then
			return nil, "bad-shape"
		end
		if
			not isInt(raw.x)
			or not isInt(raw.y)
			or raw.x < 1
			or raw.y < 1
			or raw.x > width
			or raw.y > height
		then
			return nil, "out-of-bounds"
		end
		if grid.items[raw.instanceId] ~= nil then
			return nil, "duplicate-id"
		end
		local extra = raw.extra
		if extra ~= nil then
			if type(extra) ~= "table" or next(extra) == nil or not fieldsValid(extra, false) then
				return nil, "bad-entry"
			end
		end
		local def = ctx.defs(raw.itemId)
		if def == nil or not isInt(def.width) or not isInt(def.height) or def.width < 1 or def.height < 1 then
			return nil, "unknown-item"
		end
		local rotated = raw.rotation == 1
		local w, h = footprint(def, rotated)
		local entry: any = if extra ~= nil then copyPlain(extra, 1) else {}
		entry.instanceId = raw.instanceId
		entry.itemId = raw.itemId
		entry.quantity = raw.quantity
		entry.secured = raw.secured
		grid.items[raw.instanceId] = {
			entry = entry,
			x = raw.x,
			y = raw.y,
			rotated = rotated,
			w = w,
			h = h,
		}
	end
	local valid, code = GridInventory.validate(grid, ctx)
	if not valid then
		return nil, code
	end
	return grid, nil
end

return GridInventory
