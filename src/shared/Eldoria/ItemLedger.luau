--!strict
--[[
	Eldoria item ledger, pure core (issue #12, ADR 0027). The one record of what a player owns: carried,
	worn and stashed. It is the authority for all three while a player is on the server: LedgerStore holds the live
	records, InventoryGate writes them through LedgerGridOps. Whole chests that arrive or leave go through the bulk
	half of LedgerStore (slice 4a). Saves stay OFF.

	No Roblox services, no requires, no clock, no random source, no id source. Geometry, slot and stack
	rules are injected; `makeRules` builds them from the existing modules, nothing is repeated here.

	Record  { SchemaVersion = 1, revision = int, entries = { Entry } }   (dense list; order is kept, but an entry that
	        enters the stash goes to the end, like a new one)
	Entry   { instanceId, itemId, quantity, secured, location, slot?, x?, y?, rotated?, attributes? }
	  location    "carried" | "equipped" (always with slot) | "stash"
	  x, y, rotated   all three or none, never on an equipped entry
	  secured     independent of the location. Set by grant, copied by split, changed by no operation.
	  attributes  only on a single unit (quantity 1): bounded plain data, for example
	              { rarity, durability, maxDurability, rev, enchant = { ... } }. Never empty. Set by grant,
	              replaced as a whole by set-attributes, changed by no other operation.
	Unknown fields are refused, not dropped.

	Counts are always derived from the entries of ALL locations and are never stored. `revision` and
	`counts(record)` are the `Value.revision` and `Value.counts` of the transaction core.

	apply(record, batch, rules, maxOps?) -> { ok = true, record, deltas } | { ok = false, code, reason?, opIndex? }
	  All or nothing, revision + 1 per accepted batch. deltas = { [itemId] = change }, without zeros.
	  The caller compares the revision a client saw before it calls. There is no operation key here and
	  no replay protection: the journal owns that.
	  maxOps is the most operations this call accepts, 1 to MAX_BULK_OPS (else bad-limit). Without it the
	  limit is MAX_OPS, the limit of a journaled transaction; live changes ask for LIVE_MAX_OPS, only the bulk half
	  of LedgerStore asks for MAX_BULK_OPS. A longer batch is refused, never cut.
	  Operations (flat, applied in order; unknown fields are refused):
	    { op = "grant", instanceId, itemId, quantity, secured, location, slot?, x?, y?, rotated?, attributes? }
	    { op = "consume", instanceId, quantity }              the full quantity removes the entry
	    { op = "move", instanceId, location, x?, y?, rotated? }       a whole entry that is not worn
	    { op = "equip", instanceId, slot }                    also from one slot to another
	    { op = "unequip", instanceId, location, x?, y?, rotated? }
	    { op = "split", instanceId, newInstanceId, quantity, location, x?, y?, rotated? }
	    { op = "merge", instanceId, intoInstanceId }          as much as fits, the rest stays
	    { op = "set-attributes", instanceId, attributes }     all attributes of one unit, wherever it is. It cannot
	                                                          remove them, and it knows no expected revision:
	                                                          LedgerStore refuses a stale plan
	  Positions, slots and stack sizes are judged on the END state of the batch, so two entries can swap.
	  A new id must differ from every id in the record and from every id used earlier in the batch. An id
	  that was consumed in an older batch is unknown here: callers must never generate one twice.
	  Only containers that receive something are judged, so a container that is already invalid (a changed
	  catalog, an overfull stash) can still be emptied.
	check(record, rules) -> { ok = true } | { ok = false, code, reason? }   the whole record, all rules
	counts(record) -> { [itemId] = quantity } | nil, code
	attributesValid(attributes) -> boolean      the shape and bounds of attributes, not the item rules

	No function changes its input or throws on bad data; results share no table with the input.
	Codes: malformed-record, unsupported-version, bad-rules, bad-limit, bad-batch, bad-op, bad-id, duplicate-id,
	unknown-instance, bad-item, bad-quantity, bad-secured, bad-location, bad-position, bad-slot,
	bad-attributes, equipped, not-equipped, same-instance, item-mismatch, secured-mismatch, unique-instance,
	slot-taken, too-many-entries, quantity-overflow, record-too-large, revision-overflow, internal-error,
	entry-refused, merge-refused, container-refused, slots-refused (reason = code of the injected rule),
	rule-error (a rule raised or answered nonsense).

	rules (must be pure and must not yield; they get copies)
	  entry(entry) -> true | false, code                known item, stack size, attributes
	  merge(from, into) -> moved | false, code          units that move, 1..from.quantity
	  container(location, entries, before) -> true | false, code    before = number of entries there
	                                                    before the batch, nil in `check`
	  slots(entries) -> true | false, code              all worn entries together
]]

local ItemLedger = {}

ItemLedger.SCHEMA_VERSION = 1
ItemLedger.MAX_ENTRIES = 1024
-- One transaction may carry 16 delta lines per participant; 16 operations never touch more items.
ItemLedger.MAX_OPS = 16
-- The most a caller may ask for with `maxOps`: live changes that are not journaled, for example a rebuild
-- of a full 10 x 6 grid (60 entries out, 60 in).
ItemLedger.LIVE_MAX_OPS = 256
-- The most the system itself may ask for: a whole stash that arrives or leaves in one step (every entry out and
-- every entry in). Only the bulk half of LedgerStore uses it; no player request and no carried item goes that way.
ItemLedger.MAX_BULK_OPS = 2 * ItemLedger.MAX_ENTRIES
-- The most entries of a stash. The rest is always free for the carried grid (60 cells) and the worn slots.
ItemLedger.STASH_MAX_ENTRIES = ItemLedger.MAX_ENTRIES - 128
ItemLedger.MAX_ID_LENGTH = 64
ItemLedger.MAX_COUNT = 1000000000
ItemLedger.MAX_REVISION = 2 ^ 52
ItemLedger.MAX_COORDINATE = 1024
ItemLedger.MAX_SLOT_LENGTH = 32
ItemLedger.MAX_ATTRIBUTE_VALUES = 24
ItemLedger.MAX_ATTRIBUTE_KEY = 32
ItemLedger.MAX_ATTRIBUTE_STRING = 64
--[[ Size budget in JSON characters, an upper bound computed from the actual strings (6 characters per
	character, 24 per number). A save may hold 3,670,016 (the profile limit) and the transaction section
	at most 1,048,576 of them. The ledger gets half of the other 2,621,440. 1024 entries without
	attributes always fit (at most 1,115 each, 1,141,760 together); attributes share the rest. ]]
ItemLedger.MAX_RECORD_CHARS = 1310720

local MAX_COUNT = ItemLedger.MAX_COUNT
local LOCATIONS: { [string]: boolean } = { carried = true, equipped = true, stash = true }

local ENTRY_KEYS: { [string]: boolean } = {
	instanceId = true,
	itemId = true,
	quantity = true,
	secured = true,
	location = true,
	slot = true,
	x = true,
	y = true,
	rotated = true,
	attributes = true,
}

local function keys(...: string): { [string]: boolean }
	local set: { [string]: boolean } = { op = true }
	for _, key in { ... } do
		set[key] = true
	end
	return set
end

local GRANT_KEYS = table.clone(ENTRY_KEYS)
GRANT_KEYS.op = true
local OP_KEYS: { [string]: { [string]: boolean } } = {
	grant = GRANT_KEYS,
	consume = keys("instanceId", "quantity"),
	move = keys("instanceId", "location", "x", "y", "rotated"),
	equip = keys("instanceId", "slot"),
	unequip = keys("instanceId", "location", "x", "y", "rotated"),
	split = keys("instanceId", "newInstanceId", "quantity", "location", "x", "y", "rotated"),
	merge = keys("instanceId", "intoInstanceId"),
	["set-attributes"] = keys("instanceId", "attributes"),
}

-- Internal refusal: carried by error() inside `guarded`, never seen by a caller.
type Refusal = { refusal: boolean, code: string, reason: string? }

local function refuse(code: string, reason: any?): never
	error({ refusal = true, code = code, reason = if type(reason) == "string" then reason else nil }, 0)
end

local function guarded(run: () -> any): any
	local called, result = pcall(run)
	if called then
		return result
	end
	if type(result) == "table" and (result :: any).refusal == true then
		local refusal = result :: Refusal
		return { ok = false, code = refusal.code, reason = refusal.reason }
	end
	return { ok = false, code = "internal-error", reason = if type(result) == "string" then result else nil }
end

-- Shape checks ------------------------------------------------------------------------------------

local function isInt(value: any, low: number, high: number): boolean
	return type(value) == "number" and value >= low and value <= high and value % 1 == 0
end

-- Printable ASCII only, so an id survives JSON unchanged.
local function isText(value: any, limit: number): boolean
	return type(value) == "string" and #value >= 1 and #value <= limit and string.find(value, "[^ -~]") == nil
end

local function isId(value: any): boolean
	return isText(value, ItemLedger.MAX_ID_LENGTH)
end

local function isPlainTable(value: any): boolean
	return type(value) == "table" and getmetatable(value) == nil
end

local function hasOnly(value: any, allowed: { [string]: boolean }): boolean
	for key in pairs(value) do
		if type(key) ~= "string" or not allowed[key] then
			return false
		end
	end
	return true
end

-- Length of a dense list with at most `limit` elements, or nil.
local function listLength(value: any, limit: number): number?
	if not isPlainTable(value) then
		return nil
	end
	local n = 0
	for _ in pairs(value) do
		n += 1
		if n > limit then
			return nil
		end
	end
	for i = 1, n do
		if value[i] == nil then
			return nil
		end
	end
	return n
end

local function copyAttributes(source: any): any
	local copy = {}
	for key, value in pairs(source) do
		copy[key] = if type(value) == "table" then table.clone(value) else value
	end
	return copy
end

-- A non-empty map of named scalars; a value may be one more such map (an enchantment).
local function attributesValid(attributes: any): boolean
	local budget = ItemLedger.MAX_ATTRIBUTE_VALUES
	local function visit(map: any, nested: boolean): boolean
		if not isPlainTable(map) or next(map) == nil then
			return false
		end
		for key, value in pairs(map) do
			budget -= 1
			if budget < 0 or type(key) ~= "string" or #key > ItemLedger.MAX_ATTRIBUTE_KEY then
				return false
			end
			if string.find(key, "^%a[%w_]*$") == nil then
				return false
			end
			local kind = type(value)
			local fine = false
			if kind == "boolean" then
				fine = true
			elseif kind == "number" then
				fine = value == value and math.abs(value) ~= math.huge
			elseif kind == "string" then
				fine = value == "" or isText(value, ItemLedger.MAX_ATTRIBUTE_STRING)
			elseif kind == "table" then
				fine = not nested and visit(value, true)
			end
			if not fine then
				return false
			end
		end
		return true
	end
	return visit(attributes, false)
end

ItemLedger.attributesValid = attributesValid

-- Reads where something goes from an operation or a stored entry. `rotated` defaults to false.
local function readPlace(source: any): any
	local location = source.location
	if type(location) ~= "string" or not LOCATIONS[location] then
		refuse("bad-location")
	end
	if location == "equipped" then
		if source.x ~= nil or source.y ~= nil or source.rotated ~= nil then
			refuse("bad-position")
		end
		local slot = source.slot
		if
			not isText(slot, ItemLedger.MAX_SLOT_LENGTH)
			or string.find(slot :: string, "^%a[%w_]*$") == nil
		then
			refuse("bad-slot")
		end
		return { location = location, slot = slot }
	end
	if source.slot ~= nil then
		refuse("bad-slot")
	end
	if source.x == nil and source.y == nil and source.rotated == nil then
		return { location = location }
	end
	if
		not isInt(source.x, 1, ItemLedger.MAX_COORDINATE)
		or not isInt(source.y, 1, ItemLedger.MAX_COORDINATE)
		or (source.rotated ~= nil and type(source.rotated) ~= "boolean")
	then
		refuse("bad-position")
	end
	return { location = location, x = source.x, y = source.y, rotated = source.rotated == true }
end

local function setPlace(entry: any, place: any)
	entry.location = place.location
	entry.slot = place.slot
	entry.x = place.x
	entry.y = place.y
	entry.rotated = place.rotated
end

-- A checked copy of an entry-shaped table (a stored entry or a grant).
local function readEntry(source: any): any
	if not isId(source.instanceId) then
		refuse("bad-id")
	end
	if not isId(source.itemId) then
		refuse("bad-item")
	end
	if not isInt(source.quantity, 1, MAX_COUNT) then
		refuse("bad-quantity")
	end
	if type(source.secured) ~= "boolean" then
		refuse("bad-secured")
	end
	local entry: any = {
		instanceId = source.instanceId,
		itemId = source.itemId,
		quantity = source.quantity,
		secured = source.secured,
	}
	setPlace(entry, readPlace(source))
	if source.attributes ~= nil then
		if source.quantity ~= 1 or not attributesValid(source.attributes) then
			refuse("bad-attributes")
		end
		entry.attributes = copyAttributes(source.attributes)
	end
	return entry
end

local function copyEntry(entry: any): any
	local copy = table.clone(entry)
	if entry.attributes ~= nil then
		copy.attributes = copyAttributes(entry.attributes)
	end
	return copy
end

-- Upper bound of the JSON length: `,"key":` around every value, 6n + 2 per string, 24 per number.
local function jsonBound(value: any): number
	local kind = type(value)
	if kind == "string" then
		return 6 * #value + 2
	elseif kind == "number" then
		return 24
	elseif kind == "boolean" then
		return 5
	end
	local total = 2
	for key, child in pairs(value) do
		total += #key + 4 + jsonBound(child)
	end
	return total
end

local function countEntries(entries: { any }): { [string]: number }
	local counts: { [string]: number } = {}
	for _, entry in ipairs(entries) do
		counts[entry.itemId] = (counts[entry.itemId] or 0) + entry.quantity
	end
	return counts
end

-- Invariants over all entries. Every entry was read by readEntry before.
local function checkWhole(entries: { any }): { [string]: number }
	if #entries > ItemLedger.MAX_ENTRIES then
		refuse("too-many-entries")
	end
	local ids: { [string]: boolean } = {}
	local slots: { [string]: boolean } = {}
	local size = 128 -- the record around the entries
	for _, entry in ipairs(entries) do
		if ids[entry.instanceId] then
			refuse("duplicate-id")
		end
		ids[entry.instanceId] = true
		if entry.slot ~= nil then
			if slots[entry.slot] then
				refuse("slot-taken")
			end
			slots[entry.slot] = true
		end
		size += 1 + jsonBound(entry)
	end
	if size > ItemLedger.MAX_RECORD_CHARS then
		refuse("record-too-large")
	end
	local counts = countEntries(entries)
	for _, n in pairs(counts) do
		if n > MAX_COUNT then
			refuse("quantity-overflow")
		end
	end
	return counts
end

local RECORD_KEYS = { SchemaVersion = true, revision = true, entries = true }

-- A checked deep copy of a stored record, and its counts.
local function readRecord(record: any): (any, { [string]: number })
	if not isPlainTable(record) then
		refuse("malformed-record", "record")
	end
	if record.SchemaVersion ~= ItemLedger.SCHEMA_VERSION then
		refuse("unsupported-version")
	end
	if not hasOnly(record, RECORD_KEYS) or not isInt(record.revision, 0, ItemLedger.MAX_REVISION) then
		refuse("malformed-record", "fields")
	end
	local n = listLength(record.entries, ItemLedger.MAX_ENTRIES)
	if n == nil then
		refuse("malformed-record", "entries")
	end
	local entries = table.create(n :: number)
	local counts: { [string]: number } = {}
	-- Whatever is wrong with stored data is one code; the reason names the first problem.
	local called, problem = pcall(function()
		for i = 1, n :: number do
			local source = record.entries[i]
			if not isPlainTable(source) or not hasOnly(source, ENTRY_KEYS) then
				refuse("entry")
			end
			if source.x ~= nil and source.rotated == nil then
				refuse("bad-position") -- a stored position is always complete
			end
			entries[i] = readEntry(source)
		end
		counts = checkWhole(entries)
	end)
	if not called then
		if type(problem) == "table" and (problem :: any).refusal == true then
			refuse("malformed-record", (problem :: any).code)
		end
		error(problem, 0)
	end
	return { SchemaVersion = ItemLedger.SCHEMA_VERSION, revision = record.revision, entries = entries },
		counts
end

-- Injected rules ----------------------------------------------------------------------------------

local RULE_NAMES = { "entry", "merge", "container", "slots" }

local function checkRules(rules: any)
	if type(rules) ~= "table" then
		refuse("bad-rules")
	end
	for _, name in ipairs(RULE_NAMES) do
		if type(rules[name]) ~= "function" then
			refuse("bad-rules", name)
		end
	end
end

-- Runs a yes/no rule: true passes, false refuses with `code`, everything else is a broken rule.
local function ask(rule: any, code: string, ...: any)
	local called, answer, reason = pcall(rule, ...)
	if not called or type(answer) ~= "boolean" then
		refuse("rule-error", if called then code else tostring(answer))
	end
	if answer == false then
		refuse(code, reason)
	end
end

local function entriesAt(entries: { any }, location: string): { any }
	local list = {}
	for _, entry in ipairs(entries) do
		if entry.location == location then
			table.insert(list, copyEntry(entry))
		end
	end
	return list
end

local function askPlaces(rules: any, entries: { any }, touched: { [string]: boolean }, before: { any }?)
	for _, location in ipairs({ "carried", "stash" }) do
		if touched[location] then
			local count = if before ~= nil then #entriesAt(before, location) else nil
			ask(rules.container, "container-refused", location, entriesAt(entries, location), count)
		end
	end
	if touched.equipped then
		ask(rules.slots, "slots-refused", entriesAt(entries, "equipped"))
	end
end

-- Operations --------------------------------------------------------------------------------------

-- `state`: byId (working entries), used (every id seen), order (ids, new ones last; an id that went to the end is
-- in it twice), last (id -> the index in order that counts), changed (ids whose
-- entry rule must hold at the end), touched (locations that received something).
local function find(state: any, id: any): any
	if not isId(id) then
		refuse("bad-id")
	end
	local entry = state.byId[id]
	if entry == nil then
		refuse("unknown-instance")
	end
	return entry
end

local function goLast(state: any, id: string)
	table.insert(state.order, id)
	state.last[id] = #state.order
end

local function addNew(state: any, entry: any)
	if state.used[entry.instanceId] then
		refuse("duplicate-id")
	end
	state.used[entry.instanceId] = true
	state.byId[entry.instanceId] = entry
	goLast(state, entry.instanceId)
	state.changed[entry.instanceId] = true
	state.touched[entry.location] = true
end

local function place(state: any, entry: any, target: any)
	if target.location == "stash" and entry.location ~= "stash" then
		goLast(state, entry.instanceId)
	end
	setPlace(entry, target)
	state.touched[target.location] = true
end

local function containerPlace(op: any): any
	local target = readPlace(op)
	if target.location == "equipped" then
		refuse("bad-location")
	end
	return target
end

local HANDLERS: { [string]: (any, any, any) -> () } = {
	grant = function(state, op)
		addNew(state, readEntry(op))
	end,
	consume = function(state, op)
		local entry = find(state, op.instanceId)
		if not isInt(op.quantity, 1, entry.quantity) then
			refuse("bad-quantity")
		end
		entry.quantity -= op.quantity
		if entry.quantity == 0 then
			state.byId[entry.instanceId] = nil
		end
	end,
	move = function(state, op)
		local entry = find(state, op.instanceId)
		if entry.location == "equipped" then
			refuse("equipped")
		end
		place(state, entry, containerPlace(op))
	end,
	equip = function(state, op)
		local entry = find(state, op.instanceId)
		place(state, entry, readPlace({ location = "equipped", slot = op.slot }))
	end,
	unequip = function(state, op)
		local entry = find(state, op.instanceId)
		if entry.location ~= "equipped" then
			refuse("not-equipped")
		end
		place(state, entry, containerPlace(op))
	end,
	split = function(state, op)
		local entry = find(state, op.instanceId)
		if not isId(op.newInstanceId) then
			refuse("bad-id")
		end
		if not isInt(op.quantity, 1, entry.quantity - 1) then
			refuse("bad-quantity")
		end
		local part: any = {
			instanceId = op.newInstanceId,
			itemId = entry.itemId,
			quantity = op.quantity,
			secured = entry.secured,
		}
		setPlace(part, containerPlace(op))
		addNew(state, part)
		entry.quantity -= op.quantity
	end,
	merge = function(state, op, rules)
		local from, into = find(state, op.instanceId), find(state, op.intoInstanceId)
		if from == into then
			refuse("same-instance")
		end
		if from.location == "equipped" or into.location == "equipped" then
			refuse("equipped")
		end
		if from.itemId ~= into.itemId then
			refuse("item-mismatch")
		end
		if from.secured ~= into.secured then
			refuse("secured-mismatch")
		end
		if from.attributes ~= nil or into.attributes ~= nil then
			refuse("unique-instance")
		end
		local called, moved, reason = pcall(rules.merge, copyEntry(from), copyEntry(into))
		if called and moved == false then
			refuse("merge-refused", reason)
		end
		if not called or not isInt(moved, 1, from.quantity) then
			refuse("rule-error", if called then "merge" else tostring(moved))
		end
		from.quantity -= moved
		into.quantity += moved
		state.changed[into.instanceId] = true
		if from.quantity == 0 then
			state.byId[from.instanceId] = nil
		end
	end,
	["set-attributes"] = function(state, op)
		local entry = find(state, op.instanceId)
		if entry.quantity ~= 1 then
			refuse("bad-quantity")
		end
		if not attributesValid(op.attributes) then
			refuse("bad-attributes")
		end
		entry.attributes = copyAttributes(op.attributes)
		state.changed[entry.instanceId] = true
	end,
}

-- API ---------------------------------------------------------------------------------------------

function ItemLedger.new(): any
	return { SchemaVersion = ItemLedger.SCHEMA_VERSION, revision = 0, entries = {} }
end

function ItemLedger.counts(record: any): ({ [string]: number }?, string?)
	local result = guarded(function(): any
		local _, counts = readRecord(record)
		return { ok = true, counts = counts }
	end)
	if result.ok then
		return result.counts, nil
	end
	return nil, result.code
end

function ItemLedger.check(record: any, rules: any): any
	return guarded(function(): any
		checkRules(rules)
		local copy = readRecord(record)
		for _, entry in ipairs(copy.entries) do
			ask(rules.entry, "entry-refused", copyEntry(entry))
		end
		askPlaces(rules, copy.entries, LOCATIONS, nil)
		return { ok = true }
	end)
end

function ItemLedger.apply(record: any, batch: any, rules: any, maxOps: number?): any
	local opIndex: number? = nil
	local result = guarded(function(): any
		checkRules(rules)
		if maxOps ~= nil and not isInt(maxOps, 1, ItemLedger.MAX_BULK_OPS) then
			refuse("bad-limit")
		end
		local before, countsBefore = readRecord(record)
		if before.revision >= ItemLedger.MAX_REVISION then
			refuse("revision-overflow")
		end
		local n = listLength(batch, maxOps or ItemLedger.MAX_OPS)
		if n == nil or n == 0 then
			refuse("bad-batch")
		end

		local state: any = { byId = {}, used = {}, order = {}, last = {}, changed = {}, touched = {} }
		for i, entry in ipairs(before.entries) do
			state.byId[entry.instanceId] = copyEntry(entry)
			state.used[entry.instanceId] = true
			state.order[i] = entry.instanceId
			state.last[entry.instanceId] = i
		end
		for i = 1, n :: number do
			opIndex = i
			local op = batch[i]
			local allowed = if isPlainTable(op) and type(op.op) == "string" then OP_KEYS[op.op] else nil
			if allowed == nil or not hasOnly(op, allowed) then
				refuse("bad-op")
			end
			HANDLERS[op.op](state, op, rules)
		end
		opIndex = nil

		local entries: { any } = {}
		for i, id in ipairs(state.order) do
			local entry = state.byId[id]
			if entry ~= nil and state.last[id] == i then
				table.insert(entries, entry)
			end
		end
		local countsAfter = checkWhole(entries)
		for _, entry in ipairs(entries) do
			if state.changed[entry.instanceId] then
				ask(rules.entry, "entry-refused", copyEntry(entry))
			end
		end
		askPlaces(rules, entries, state.touched, before.entries)

		local deltas: { [string]: number } = {}
		for itemId, count in pairs(countsAfter) do
			local delta = count - (countsBefore[itemId] or 0)
			if delta ~= 0 then
				deltas[itemId] = delta
			end
		end
		for itemId, count in pairs(countsBefore) do
			if countsAfter[itemId] == nil then
				deltas[itemId] = -count
			end
		end
		return {
			ok = true,
			record = {
				SchemaVersion = ItemLedger.SCHEMA_VERSION,
				revision = before.revision + 1,
				entries = entries,
			},
			deltas = deltas,
		}
	end)
	if not result.ok then
		result.opIndex = opIndex
	end
	return result
end

-- The own fields of a grid entry. LedgerGridOps lays the attributes beside them, so no attribute may have such a name.
local GRID_KEYS = { "instanceId", "itemId", "quantity", "secured" }

--[[ The rules on the existing modules. deps:
	  gridInventory   GridInventory
	  equipmentCore   an EquipmentCore api (EquipmentCore.create(...) or the module)
	  defs(itemId)    the catalog definition or nil (ItemData.Get)
	  containers      { carried = Container, stash = Container }, Container =
	                  { width?, height?, requirePlaced?, maxEntries? }
	                  Without a size, positions are refused. requirePlaced refuses an entry without a
	                  position. maxEntries only stops growth: a stash that is already overfull stays legal.
	                  Without requirePlaced or maxEntries, entries without a position have no limit.
	  itemRules?      ItemRules; without it, attributes with a rarity, durability or enchantment are refused
	  attributeRules? { [itemId] = rule }, rule(attributes) -> true | false, code. An extra rule for the attributes
	                  of single items (the weapon and shield rows, WeaponInstances api.attributeRules). It is asked only
	                  when an entry has attributes; an item without a rule keeps the general checks
	  equipContext?() the ctx of planEquip, for example { heldWeaponId }
	Asserts on wrong deps: they are fixed when the game starts. ]]
function ItemLedger.makeRules(deps: any): any
	assert(type(deps) == "table", "deps required")
	local grids, equipment, defs = deps.gridInventory, deps.equipmentCore, deps.defs
	local containers, itemRules, equipContext = deps.containers, deps.itemRules, deps.equipContext
	local attributeRules = deps.attributeRules
	assert(type(grids) == "table" and type(grids.place) == "function", "deps.gridInventory required")
	assert(
		type(equipment) == "table" and type(equipment.planEquip) == "function",
		"deps.equipmentCore required"
	)
	assert(type(defs) == "function", "deps.defs required")
	assert(type(containers) == "table", "deps.containers required")
	assert(itemRules == nil or type(itemRules.validate) == "function", "deps.itemRules must have validate")
	assert(equipContext == nil or type(equipContext) == "function", "deps.equipContext must be a function")
	assert(attributeRules == nil or type(attributeRules) == "table", "deps.attributeRules must be a table")
	for _, rule in pairs(attributeRules or {}) do
		assert(type(rule) == "function", "deps.attributeRules must hold functions")
	end
	local ctx = { defs = defs }

	-- GridInventory compares every field it does not know when it merges, so it must never see the
	-- location, slot or position of an entry.
	local function gridEntry(entry: any): any
		return {
			instanceId = entry.instanceId,
			itemId = entry.itemId,
			quantity = entry.quantity,
			secured = entry.secured,
			attributes = entry.attributes,
		}
	end

	local rules = {}

	function rules.entry(entry: any): (boolean, string?)
		local def = defs(entry.itemId)
		if def == nil then
			return false, "unknown-item"
		end
		local _, placed, code =
			grids.place(grids.new(def.width, def.height), gridEntry(entry), 1, 1, false, ctx)
		if not placed then
			return false, code
		end
		local attributes = entry.attributes
		if attributes == nil then
			return true
		end
		for _, key in GRID_KEYS do
			if attributes[key] ~= nil then
				return false, "reserved-attribute"
			end
		end
		if def.maxStack ~= 1 then
			return false, "stackable-item"
		end
		if attributes.ops ~= nil then
			return false, "ops-not-stored" -- the journal is the only operation record
		end
		if
			attributes.rarity ~= nil
			or attributes.durability ~= nil
			or attributes.maxDurability ~= nil
			or attributes.enchant ~= nil
		then
			local condition = {
				rarity = attributes.rarity,
				durability = attributes.durability,
				maxDurability = attributes.maxDurability,
				enchant = attributes.enchant,
				rev = attributes.rev,
				ops = {},
			}
			if itemRules == nil or not itemRules.validate(condition) then
				return false, "bad-condition"
			end
		end
		local rule = if attributeRules ~= nil then attributeRules[entry.itemId] else nil
		if rule ~= nil then
			return rule(attributes)
		end
		return true
	end

	function rules.merge(from: any, into: any): (any, string?)
		local def = defs(from.itemId)
		if def == nil then
			return false, "unknown-item"
		end
		local grid = grids.new(def.width * 2, def.height)
		for index, entry in ipairs({ from, into }) do
			local nextGrid, placed, code =
				grids.place(grid, gridEntry(entry), 1 + (index - 1) * def.width, 1, false, ctx)
			if not placed then
				return false, code
			end
			grid = nextGrid
		end
		local merged, done, code = grids.merge(grid, from.instanceId, into.instanceId, ctx)
		if not done then
			return false, code
		end
		return merged.items[into.instanceId].entry.quantity - into.quantity
	end

	function rules.container(location: string, entries: { any }, before: number?): (boolean, string?)
		local spec = containers[location]
		if spec == nil then
			return false, "no-container"
		end
		if spec.maxEntries ~= nil and before ~= nil and #entries > math.max(spec.maxEntries, before) then
			return false, "full"
		end
		local grid = if spec.width ~= nil then grids.new(spec.width, spec.height) else nil
		for _, entry in ipairs(entries) do
			if entry.x == nil then
				if spec.requirePlaced then
					return false, "unplaced"
				end
			elseif grid == nil then
				return false, "no-grid"
			else
				local nextGrid, placed, code =
					grids.place(grid, gridEntry(entry), entry.x, entry.y, entry.rotated, ctx)
				if not placed then
					return false, code
				end
				grid = nextGrid
			end
		end
		return true
	end

	function rules.slots(entries: { any }): (boolean, string?)
		local held = if equipContext ~= nil then equipContext() else nil
		-- EquipmentCore indexes a definition table; it also looks up the held weapon.
		local catalog = setmetatable({}, {
			__index = function(_, itemId: any): any
				return defs(itemId)
			end,
		})
		local state = equipment.new()
		for _, entry in ipairs(entries) do
			local worn = {
				instanceId = entry.instanceId,
				itemId = entry.itemId,
				quantity = entry.quantity,
				extras = entry.attributes,
			}
			local plan, code = equipment.planEquip(state, catalog, worn, entry.slot, held)
			if type(plan) ~= "table" then
				return false, code
			end
			state = plan.state
		end
		return true
	end

	return rules
end

--[[ The rules of the bulk half of LedgerStore, for a whole stash that arrives or leaves. `rules` = makeRules(...),
	`defs` = its defs. Only the stash may receive something. An arrival must always find a place, so a stack may be
	larger than its item allows (what a stash cannot hold in stacks of the right size stays in one oversized stack)
	and an item without a size or stack limit is accepted: it lies in the stash until a grid can take it. The gate
	never grows such a stack; it only takes units out of it. ]]
function ItemLedger.makeStashRules(rules: any, defs: (itemId: string) -> any): any
	checkRules(rules)
	assert(type(defs) == "function", "defs required")
	return {
		entry = function(entry: any): (boolean, string?)
			if defs(entry.itemId) == nil then
				return false, "unknown-item"
			elseif entry.attributes ~= nil then
				return rules.entry(entry)
			end
			return true
		end,
		merge = function(from: any): any
			return from.quantity
		end,
		container = function(location: string, entries: { any }, before: number?): (boolean, string?)
			if location ~= "stash" then
				return false, "not-stash"
			end
			return rules.container(location, entries, before)
		end,
		slots = function(): (boolean, string?)
			return false, "not-stash"
		end,
	}
end

return ItemLedger
