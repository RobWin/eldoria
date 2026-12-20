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
}

local GridInventory = {}

-- Error codes: bad-entry, bad-quantity, unknown-item, duplicate-id, out-of-bounds, blocked,
-- not-rotatable, unknown-instance, overflow, no-id-source, secured-mismatch, item-mismatch,
-- bad-amount, no-space, full-stack, same-instance, bad-position.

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

local function cloneEntry(entry: Entry, quantity: number?): Entry
	return {
		instanceId = entry.instanceId,
		itemId = entry.itemId,
		quantity = quantity or entry.quantity,
		secured = entry.secured,
	}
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
	nextGrid.items[instanceId] = { entry = p.entry, x = x, y = y, rotated = wantRotated, w = w, h = h }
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
		entry = { instanceId = newId, itemId = p.entry.itemId, quantity = amount, secured = p.entry.secured },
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
		current = withPlacement(
			current,
			{ instanceId = id, itemId = entry.itemId, quantity = chunk, secured = entry.secured },
			x,
			y,
			rotated,
			def
		)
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

return GridInventory
