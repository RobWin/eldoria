--!strict
--[[
	Eldoria ledger translator (issue #12, ADR 0027 slice 3b part A): turns "the grid looks like this now" plus
	what the caller says it did into one ItemLedger batch. UNWIRED: nothing in the game requires it.
	Pure: no services, no requires, no Instances, no yields. It changes none of its inputs.

	LedgerGridOps.new(deps) -> Translator. deps (required, asserted):
	  ledger   the ItemLedger module (limits and the attribute check)
	  newId()  -> string, the id source of the grid. It must never repeat an id.

	plan(record, state, declaration, maxOps?) -> { ok = true, ops } | { ok = false, code, reason? }
	  record       the current ledger record with ALL entries, also worn and stashed ones
	  state        the next carried grid, a GridOwner state { grid = { items = { [id] = placement } } }
	  declaration  { created = { [itemId] = units }, destroyed = { [itemId] = units }, transfers = { ... } }
	               all three are mandatory; an empty table says "none"
	  maxOps       default ItemLedger.LIVE_MAX_OPS. More operations are refused, never cut into two batches.
	  `ops` may be empty (nothing changed); ItemLedger refuses an empty batch, so do not apply it then.
	  reason is the item id or instance id in question.

	Transfers (each id at most once):
	  { kind = "equip", instanceId, slot }               carried before, worn now
	  { kind = "unequip", instanceId, x, y, rotated? }   worn before, carried now in exactly this cell (1-based)
	  { kind = "remove-worn", instanceId }               worn before, now gone without passing the grid: thrown,
	                                                     dropped by a death, detached. Its unit also counts in
	                                                     `destroyed`.
	  Other kinds are refused. The stash gets its own kinds in slice 4.

	Units are GROSS: everything that came in and everything that went out, also when both cancel out. A
	rebuild that gives every stack a new id destroys all and creates all. For every item
	  units that left stacks - destroyed = units that arrived in stacks - created = units moved between stacks
	must hold, and those units must have a possible way: from a stack that is left into one that grew (merge),
	or from a stack that shrank into a new or grown one (split, merge). A stack that is gone and a new one that
	appeared are never matched to each other. Units that were destroyed and created inside one surviving stack
	are not visible in the grid; they are accepted up to what those stacks can hide and need no operation.
	Nothing is guessed: whatever does not add up is refused with unaccounted-units.

	The translator judges identity and quantities only. Whether the end state is allowed (cells, slots, stack
	sizes, item rules) is decided by ItemLedger.apply.

	fromGrid(gridEntry) -> { instanceId, itemId, quantity, secured, attributes? } | nil, code
	toGrid(ledgerEntry) -> { instanceId, itemId, quantity, secured, ...attributes } | nil, code
	  Both ways between the flat extra fields of a grid stack and `attributes`. No extras = no attributes.

	Codes: bad-record, bad-grid, bad-declaration, bad-limit, bad-transfer, reserved-attribute, bad-attributes,
	id-in-use (a grid stack has the id of a worn or stashed entry), changed-item, changed-secured,
	changed-attributes, unaccounted-units, ambiguous-units (secured and unsecured stacks of one item changed
	and the declaration fits several readings), bad-id-source, too-many-ops, internal-error.
]]

local LedgerGridOps = {}

export type Translator = {
	plan: (record: any, state: any, declaration: any, maxOps: number?) -> any,
	fromGrid: (gridEntry: any) -> (any, string?),
	toGrid: (ledgerEntry: any) -> (any, string?),
}

local CORE_KEYS: { [string]: boolean } = { instanceId = true, itemId = true, quantity = true, secured = true }
local DECLARATION_KEYS: { [string]: boolean } = { created = true, destroyed = true, transfers = true }
local TRANSFER_KEYS: { [string]: { [string]: boolean } } = {
	equip = { kind = true, instanceId = true, slot = true },
	unequip = { kind = true, instanceId = true, x = true, y = true, rotated = true },
	["remove-worn"] = { kind = true, instanceId = true },
}

type Refusal = { refusal: boolean, code: string, reason: string? }

local function refuse(code: string, reason: any?): never
	error({ refusal = true, code = code, reason = if type(reason) == "string" then reason else nil }, 0)
end

local function isCount(value: any): boolean
	return type(value) == "number" and value >= 1 and value < math.huge and value % 1 == 0
end

local function hasOnly(value: any, allowed: { [string]: boolean }): boolean
	for key in pairs(value) do
		if type(key) ~= "string" or not allowed[key] then
			return false
		end
	end
	return true
end

local function sortedKeys(map: { [string]: any }): { string }
	local list: { string } = {}
	for key in pairs(map) do
		table.insert(list, key)
	end
	table.sort(list)
	return list
end

-- Attributes are bounded: a map of scalars, a value may be one more such map.
local function copyValue(value: any): any
	return if type(value) == "table" then table.clone(value) else value
end

local function sameAttributes(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for key, value in pairs(a) do
		if not sameAttributes(value, b[key]) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end
	return true
end

local function withPlace(op: any, placement: any): any
	op.location, op.x, op.y, op.rotated = "carried", placement.x, placement.y, placement.rotated
	return op
end

local function readUnits(map: any): { [string]: number }
	if type(map) ~= "table" then
		refuse("bad-declaration")
	end
	for itemId, units in pairs(map) do
		if type(itemId) ~= "string" or not isCount(units) then
			refuse("bad-declaration", itemId)
		end
	end
	return map
end

local function readDeclaration(
	declaration: any
): ({ [string]: number }, { [string]: number }, { [string]: any })
	if type(declaration) ~= "table" or not hasOnly(declaration, DECLARATION_KEYS) then
		refuse("bad-declaration")
	end
	local created, destroyed = readUnits(declaration.created), readUnits(declaration.destroyed)
	local list = declaration.transfers
	if type(list) ~= "table" then
		refuse("bad-declaration")
	end
	local transfers: { [string]: any } = {}
	local n = 0
	for _ in pairs(list) do
		n += 1
	end
	for index = 1, n do
		local transfer = list[index]
		local allowed = if type(transfer) == "table" and type(transfer.kind) == "string"
			then TRANSFER_KEYS[transfer.kind]
			else nil
		if allowed == nil or not hasOnly(transfer, allowed) or type(transfer.instanceId) ~= "string" then
			refuse("bad-declaration")
		end
		if transfers[transfer.instanceId] ~= nil then
			refuse("bad-transfer", transfer.instanceId)
		end
		transfers[transfer.instanceId] = transfer
	end
	return created, destroyed, transfers
end

-- Everything that happened to the units of one item.
type Source = { id: string, left: number, leaving: boolean }
type Sink = { id: string, need: number, unborn: boolean, entry: any, placement: any }
type Class = {
	secured: boolean,
	leaves: { Source },
	shrinks: { Source },
	enters: { Sink },
	grows: { Sink },
}
type Item = {
	out: number, -- units that left stacks or slots
	into: number, -- units that arrived in stacks
	hidden: number, -- units that surviving stacks can have lost and regained unseen
	classes: { Class }, -- unsecured, secured: units inside one class are interchangeable
	uniqueOut: { Source }, -- entries with attributes and worn removals: never part of a merge or split
	uniqueIn: { Sink },
}

local function newClass(secured: boolean): Class
	return { secured = secured, leaves = {}, shrinks = {}, enters = {}, grows = {} }
end

local function sumLeft(list: { Source }): number
	local total = 0
	for _, source in ipairs(list) do
		total += source.left
	end
	return total
end

local function sumNeed(list: { Sink }): number
	local total = 0
	for _, sink in ipairs(list) do
		total += sink.need
	end
	return total
end

-- The most units that can have moved between the stacks of a class.
local function capacity(class: Class): number
	local left, grown = sumLeft(class.leaves), sumNeed(class.grows)
	local merged = math.min(left, grown)
	return merged + math.min(sumLeft(class.shrinks), sumNeed(class.enters) + grown - merged)
end

function LedgerGridOps.new(deps: any): Translator
	assert(type(deps) == "table", "deps required")
	local ledger, newId = deps.ledger, deps.newId
	assert(type(ledger) == "table" and type(ledger.attributesValid) == "function", "deps.ledger required")
	assert(type(ledger.LIVE_MAX_OPS) == "number", "deps.ledger.LIVE_MAX_OPS required")
	assert(type(newId) == "function", "deps.newId required")

	local function fromGrid(gridEntry: any): (any, string?)
		if
			type(gridEntry) ~= "table"
			or type(gridEntry.instanceId) ~= "string"
			or type(gridEntry.itemId) ~= "string"
			or not isCount(gridEntry.quantity)
			or type(gridEntry.secured) ~= "boolean"
		then
			return nil, "bad-grid"
		end
		local attributes: any = nil
		for key, value in pairs(gridEntry) do
			if not CORE_KEYS[key] then
				attributes = attributes or {}
				attributes[key] = value
			end
		end
		if attributes ~= nil then
			if attributes.ops ~= nil then
				return nil, "reserved-attribute" -- the journal is the only operation record
			end
			if gridEntry.quantity ~= 1 or not ledger.attributesValid(attributes) then
				return nil, "bad-attributes"
			end
			for key, value in pairs(attributes) do
				attributes[key] = copyValue(value)
			end
		end
		return {
			instanceId = gridEntry.instanceId,
			itemId = gridEntry.itemId,
			quantity = gridEntry.quantity,
			secured = gridEntry.secured,
			attributes = attributes,
		},
			nil
	end

	local function toGrid(entry: any): (any, string?)
		if type(entry) ~= "table" then
			return nil, "bad-record"
		end
		local out: any = {}
		if entry.attributes ~= nil then
			if entry.quantity ~= 1 or not ledger.attributesValid(entry.attributes) then
				return nil, "bad-attributes"
			end
			for key, value in pairs(entry.attributes) do
				if CORE_KEYS[key] or key == "ops" then
					return nil, "reserved-attribute"
				end
				out[key] = copyValue(value)
			end
		end
		out.instanceId = entry.instanceId
		out.itemId = entry.itemId
		out.quantity = entry.quantity
		out.secured = entry.secured
		return out, nil
	end

	local function build(record: any, state: any, declaration: any, limit: number): { any }
		if type(record) ~= "table" or type(record.entries) ~= "table" then
			refuse("bad-record")
		end
		if type(state) ~= "table" or type(state.grid) ~= "table" or type(state.grid.items) ~= "table" then
			refuse("bad-grid")
		end
		local created, destroyed, transfers = readDeclaration(declaration)

		local before: { [string]: any } = {}
		local order: { string } = {}
		for _, entry in ipairs(record.entries) do
			before[entry.instanceId] = entry
			table.insert(order, entry.instanceId)
		end
		local placements: { [string]: any } = state.grid.items
		local after: { [string]: any } = {}
		for id, placement in pairs(placements) do
			if
				type(placement) ~= "table"
				or not isCount(placement.x)
				or not isCount(placement.y)
				or type(placement.rotated) ~= "boolean"
			then
				refuse("bad-grid", id)
			end
			local entry, code = fromGrid(placement.entry)
			if entry == nil then
				refuse(code or "bad-grid", id)
			end
			if entry.instanceId ~= id then
				refuse("bad-grid", id)
			end
			after[id] = entry
		end

		local usedIds: { [string]: boolean } = {}
		local function tempId(): string
			local id = newId()
			if type(id) ~= "string" or before[id] ~= nil or after[id] ~= nil or usedIds[id] then
				refuse("bad-id-source")
			end
			usedIds[id] = true
			return id
		end

		local items: { [string]: Item } = {}
		local function itemOf(itemId: string): Item
			local item = items[itemId]
			if item == nil then
				item = {
					out = 0,
					into = 0,
					hidden = 0,
					classes = { newClass(false), newClass(true) },
					uniqueOut = {},
					uniqueIn = {},
				}
				items[itemId] = item
			end
			return item
		end
		local function classOf(item: Item, secured: boolean): Class
			return item.classes[if secured then 2 else 1]
		end
		-- An entry that is in the record and in the next grid is still the same item.
		local function checkSame(old: any, new: any)
			if old.itemId ~= new.itemId then
				refuse("changed-item", old.instanceId)
			end
			if old.secured ~= new.secured then
				refuse("changed-secured", old.instanceId)
			end
			if not sameAttributes(old.attributes, new.attributes) then
				refuse("changed-attributes", old.instanceId)
			end
		end

		local ops: { any } = {}
		local slotOps: { any } = {}
		local moves: { any } = {}

		for id, transfer in pairs(transfers) do
			local old = before[id]
			local wanted = if transfer.kind == "equip" then "carried" else "equipped"
			if old == nil or old.location ~= wanted then
				refuse("bad-transfer", id)
			end
			if (transfer.kind == "unequip") ~= (after[id] ~= nil) then
				refuse("bad-transfer", id)
			end
		end

		for _, id in ipairs(order) do
			local old, new, transfer = before[id], after[id], transfers[id]
			if transfer ~= nil and transfer.kind == "equip" then
				table.insert(slotOps, { op = "equip", instanceId = id, slot = transfer.slot })
			elseif transfer ~= nil and transfer.kind == "unequip" then
				local placement = placements[id]
				checkSame(old, new)
				if
					old.quantity ~= new.quantity
					or transfer.x ~= placement.x
					or transfer.y ~= placement.y
					or (transfer.rotated == true) ~= placement.rotated
				then
					refuse("bad-transfer", id)
				end
				table.insert(slotOps, withPlace({ op = "unequip", instanceId = id }, placement))
			elseif transfer ~= nil then
				local item = itemOf(old.itemId)
				item.out += old.quantity
				table.insert(item.uniqueOut, { id = id, left = old.quantity, leaving = true })
			elseif old.location ~= "carried" then
				if new ~= nil then
					refuse("id-in-use", id)
				end
			elseif new == nil then
				local item = itemOf(old.itemId)
				item.out += old.quantity
				table.insert(
					if old.attributes ~= nil then item.uniqueOut else classOf(item, old.secured).leaves,
					{ id = id, left = old.quantity, leaving = true }
				)
			else
				checkSame(old, new)
				local item = itemOf(old.itemId)
				local class = classOf(item, old.secured)
				local change = new.quantity - old.quantity
				if change < 0 then
					item.out -= change
					table.insert(class.shrinks, { id = id, left = -change, leaving = false })
				elseif change > 0 then
					item.into += change
					table.insert(
						class.grows,
						{ id = id, need = change, unborn = false, entry = new, placement = placements[id] }
					)
				end
				if not old.secured then
					item.hidden += math.min(old.quantity, new.quantity) - 1
				end
				local placement = placements[id]
				if old.x ~= placement.x or old.y ~= placement.y or old.rotated ~= placement.rotated then
					table.insert(moves, withPlace({ op = "move", instanceId = id }, placement))
				end
			end
		end
		for _, id in ipairs(sortedKeys(after)) do
			if before[id] == nil then
				local new = after[id]
				local item = itemOf(new.itemId)
				item.into += new.quantity
				table.insert(
					if new.attributes ~= nil then item.uniqueIn else classOf(item, new.secured).enters,
					{ id = id, need = new.quantity, unborn = true, entry = new, placement = placements[id] }
				)
			end
		end

		local function transferUnits(sources: { Source }, sinks: { Sink }, budget: number): number
			local index = 1
			for _, source in ipairs(sources) do
				while budget > 0 and source.left > 0 and index <= #sinks do
					local sink = sinks[index]
					local amount = math.min(budget, source.left, sink.need)
					if amount == 0 then
						index += 1
						continue
					end
					if sink.unborn then
						-- Only a stack that stays is split into a new one, so a rest always remains.
						table.insert(
							ops,
							withPlace({
								op = "split",
								instanceId = source.id,
								newInstanceId = sink.id,
								quantity = amount,
							}, sink.placement)
						)
						sink.unborn = false
					else
						local from = source.id
						if not (source.leaving and source.left == amount) then
							-- A merge moves as much as fits; the split makes the amount exact.
							from = tempId()
							table.insert(ops, {
								op = "split",
								instanceId = source.id,
								newInstanceId = from,
								quantity = amount,
								location = "carried",
							})
						end
						table.insert(ops, { op = "merge", instanceId = from, intoInstanceId = sink.id })
					end
					source.left -= amount
					sink.need -= amount
					budget -= amount
				end
			end
			return budget
		end
		local function destroyRest(sources: { Source })
			for _, source in ipairs(sources) do
				if source.left > 0 then
					table.insert(ops, { op = "consume", instanceId = source.id, quantity = source.left })
				end
			end
		end
		local function createRest(sinks: { Sink })
			for _, sink in ipairs(sinks) do
				if sink.need > 0 then
					local op: any = {
						op = "grant",
						itemId = sink.entry.itemId,
						quantity = sink.need,
						secured = sink.entry.secured,
						location = "carried",
					}
					if sink.unborn then
						op.instanceId = sink.id
						op.attributes = sink.entry.attributes
						table.insert(ops, withPlace(op, sink.placement))
					else
						op.instanceId = tempId()
						table.insert(ops, op)
						table.insert(
							ops,
							{ op = "merge", instanceId = op.instanceId, intoInstanceId = sink.id }
						)
					end
				end
			end
		end

		for _, units in ipairs({ created, destroyed }) do
			for itemId in pairs(units) do
				itemOf(itemId)
			end
		end
		for _, itemId in ipairs(sortedKeys(items)) do
			local item = items[itemId]
			local moved = item.out - (destroyed[itemId] or 0)
			if moved ~= item.into - (created[itemId] or 0) or -moved > item.hidden then
				refuse("unaccounted-units", itemId)
			end
			moved = math.max(moved, 0)
			local capacities = { capacity(item.classes[1]), capacity(item.classes[2]) }
			local possible = capacities[1] + capacities[2]
			if moved > possible then
				refuse("unaccounted-units", itemId)
			end
			if moved > 0 and moved < possible and capacities[1] > 0 and capacities[2] > 0 then
				refuse("ambiguous-units", itemId)
			end
			for index, class in ipairs(item.classes) do
				local budget = math.min(moved, capacities[index])
				budget = transferUnits(class.leaves, class.grows, budget)
				budget = transferUnits(class.shrinks, class.enters, budget)
				transferUnits(class.shrinks, class.grows, budget)
			end
			for _, class in ipairs(item.classes) do
				destroyRest(class.leaves)
				destroyRest(class.shrinks)
				createRest(class.enters)
				createRest(class.grows)
			end
			destroyRest(item.uniqueOut)
			createRest(item.uniqueIn)
		end
		for _, list in ipairs({ slotOps, moves }) do
			for _, op in ipairs(list) do
				table.insert(ops, op)
			end
		end
		if #ops > limit then
			refuse("too-many-ops")
		end
		return ops
	end

	local function plan(record: any, state: any, declaration: any, maxOps: number?): any
		local limit: any = if maxOps == nil then ledger.LIVE_MAX_OPS else maxOps
		if not isCount(limit) or limit > ledger.LIVE_MAX_OPS then
			return { ok = false, code = "bad-limit" }
		end
		local called, result = pcall(build, record, state, declaration, limit)
		if called then
			return { ok = true, ops = result }
		end
		if type(result) == "table" and (result :: any).refusal == true then
			local refusal = (result :: any) :: Refusal
			return { ok = false, code = refusal.code, reason = refusal.reason }
		end
		return {
			ok = false,
			code = "internal-error",
			reason = if type(result) == "string" then result else nil,
		}
	end

	return { plan = plan, fromGrid = fromGrid, toGrid = toGrid }
end

return LedgerGridOps
