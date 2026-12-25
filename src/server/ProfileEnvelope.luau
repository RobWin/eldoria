--!strict
--[[
	Eldoria - versioned player profile envelope (UNWIRED; issue #12). Status and gaps:
	docs/evaluation/TRANSACTION-SPEC.md section 7.4.

	Pure: no requires, no Roblox services, no import side effects. Nothing is loaded or saved here and
	saves stay OFF. Every other module is injected.

	Profile (schema 1), one flat table:
	  { SchemaVersion = 1,
	    <legacy v1 fields: Race, Position, SavedAt and unknown ones, unchanged>,
	    Items = <item ledger record (BB-080, ADR 0027), the ONLY item authority: carried, worn, stash>,
	    camp = <camp record without items: its stash.instances is always empty>,
	    Tx = <transaction section of the core> }
	Refused, because they would be a second item authority: a top-level `Inventory` or `EquippedTools`,
	an instance in the camp stash, and `Value`. `Value` (the journal's count ledger) is derived:
	counts(Items) and Items.revision. It is never stored. `settlement` (the old stash section) must not
	exist in a profile either.
	`Items` is checked for its structure only. Whether an item is known, fits a stack or has a place is
	not a reason to refuse a load: a changed catalog must not lock a player out.

	new({ campRecord, settlement, hideout, core, items, maxStack, newId, validateLegacy, encode }) -> envelope
	  hideout                             checks the hideout state inside `camp` (absent = nothing bought)
	  items                               the item ledger module: new, counts and its limits
	  maxStack(itemId) -> number | nil    stack size of the catalog, nil = the item is not known
	  newId() -> string                   a new instance id, at most 64 printable ASCII characters. It must
	                                      never repeat one, across sessions too. Must not yield.
	  validateLegacy(record) -> boolean   shape check of the v1 fields (the load gate's)
	  encode(value) -> string             the store's serializer (JSON)

	Import of the items, once and without loss of quantity:
	  * Inventory counts become carried stacks of at most maxStack, secured = true (as InventorySchema
	    treats legacy items), without a grid position. Zero counts are skipped.
	  * An unknown item keeps its full count in one stack.
	  * When the stacks do not fit the entry limit, the items with the most stacks keep their remainder in
	    one oversized stack. It can be used up, but not grow.
	  * Stash instances become stash entries with the same id, quantity and `secured`. An instance the
	    ledger cannot hold unchanged (unknown field, id too long or not ASCII) refuses the import. The
	    camp keeps its capacity and its mark of an overfull stash.
	  * EquippedTools repeats items that Inventory counts, so it adds no unit, not even for a tool that
	    Inventory does not count. No slot is guessed: a tool that was worn arrives as carried.
	  * The starter-kit clamp of InventorySchema is NOT applied: inflated tool counts arrive in full.

	envelope.create() -> { ok = true, profile }          a NEW player only, never after a failed load
	envelope.importLegacy(record) -> { ok = true, profile }   a stored v1 record (no version field)
	envelope.check(profile) -> { ok = true }             after a load
	envelope.checkSave(profile) -> { ok = true, bytes }  directly before a save
	Failure: { ok = false, quarantine, code, detail }. quarantine = true means the data itself is not
	acceptable: keep the stored record as it is, do not save over it, do not start with an empty one.
	quarantine = false means a dependency failed (id source, catalog, encoder) or the profile is too
	large to save; the data itself is not at fault.
	No function throws, repairs, or changes its input; results share no table with the input.

	The transaction section is checked without a clock; records from the future are refused by the
	journal when it binds. A save stores the live table as it is when it lands, so checkSave only holds
	for the state it saw.
]]

local ProfileEnvelope = {}

ProfileEnvelope.SCHEMA_VERSION = 1
ProfileEnvelope.CAMP_KEY = "camp"
ProfileEnvelope.SETTLEMENT_KEY = "settlement"
ProfileEnvelope.ITEMS_KEY = "Items"
-- Same names as the journal's SECTION_KEY and VALUE_KEY (pinned by a test).
ProfileEnvelope.SECTION_KEY = "Tx"
ProfileEnvelope.VALUE_KEY = "Value"
-- The store allows 4,194,304 characters for the whole value. One eighth stays free for what the store
-- module wraps around the profile. Bytes are counted, never fewer than characters.
ProfileEnvelope.VALUE_LIMIT = 4194304
ProfileEnvelope.MAX_BYTES = 4194304 - 524288
ProfileEnvelope.MAX_WALK_DEPTH = 32
ProfileEnvelope.MAX_WALK_VISITS = 131072

local VERSION = "SchemaVersion"
local CAMP = ProfileEnvelope.CAMP_KEY
local SETTLEMENT = ProfileEnvelope.SETTLEMENT_KEY
local ITEMS = ProfileEnvelope.ITEMS_KEY
local SECTION = ProfileEnvelope.SECTION_KEY
local VALUE = ProfileEnvelope.VALUE_KEY
local INVENTORY = "Inventory"
local EQUIPPED = "EquippedTools"
local STASH_FIELDS: { [string]: boolean } =
	{ instanceId = true, itemId = true, quantity = true, secured = true }

local function fail(code: string, detail: string, quarantine: boolean?): any
	return { ok = false, quarantine = quarantine ~= false, code = code, detail = detail }
end

local function guarded(run: () -> any): any
	local called, result = pcall(run)
	if not called then
		return fail("internal-error", tostring(result))
	end
	return result
end

-- Only call it on data that passed storableProblem.
local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = deepCopy(v)
	end
	return copy
end

-- nil when the value survives JSON unchanged, else the reason. The depth bound catches cycles, the
-- visit budget catches shared references that fan out.
local function storableProblem(root: any): string?
	local visits = 0
	local function visit(value: any, depth: number): string?
		visits += 1
		if visits > ProfileEnvelope.MAX_WALK_VISITS then
			return "too many values"
		end
		local kind = type(value)
		if kind == "boolean" then
			return nil
		elseif kind == "number" then
			local finite = value == value and value ~= math.huge and value ~= -math.huge
			return if finite then nil else "a number is not finite"
		elseif kind == "string" then
			return if utf8.len(value) then nil else "a string is not valid UTF-8"
		elseif kind ~= "table" then
			return "a value has the type " .. kind
		end
		if getmetatable(value) ~= nil then
			return "a table has a metatable"
		end
		if depth > ProfileEnvelope.MAX_WALK_DEPTH then
			return "nested too deeply"
		end
		local length = #value
		local strings, numbers = 0, 0
		for k, v in pairs(value) do
			if type(k) == "string" then
				strings += 1
				if not utf8.len(k) then
					return "a key is not valid UTF-8"
				end
			elseif type(k) == "number" and k % 1 == 0 and k >= 1 and k <= length then
				numbers += 1
			else
				return "a table key is neither a string nor a list index"
			end
			local problem = visit(v, depth + 1)
			if problem then
				return problem
			end
		end
		if numbers ~= length or (numbers > 0 and strings > 0) then
			return "a table is neither a list nor a record"
		end
		return nil
	end
	return visit(root, 1)
end

-- The ledger's rule for ids: printable ASCII, so an id survives JSON unchanged.
local function isId(value: any, limit: number): boolean
	return type(value) == "string" and #value >= 1 and #value <= limit and string.find(value, "[^ -~]") == nil
end

function ProfileEnvelope.new(deps: any): any
	local campRecord, settlement, core = deps.campRecord, deps.settlement, deps.core
	local hideout = deps.hideout
	local items, maxStack, newId = deps.items, deps.maxStack, deps.newId
	local validateLegacy, encode = deps.validateLegacy, deps.encode
	assert(type(campRecord) == "table" and type(settlement) == "table", "camp modules are required")
	assert(type(hideout) == "table", "hideout is required")
	assert(type(core) == "table", "core is required")
	assert(type(items) == "table" and type(items.counts) == "function", "items is required")
	assert(type(maxStack) == "function", "maxStack is required")
	assert(type(newId) == "function", "newId is required")
	assert(type(validateLegacy) == "function", "validateLegacy is required")
	assert(type(encode) == "function", "encode is required")

	local maxEntries: number, maxCount: number = items.MAX_ENTRIES, items.MAX_COUNT
	local maxIdLength: number = items.MAX_ID_LENGTH
	assert(maxEntries and maxCount and maxIdLength, "items must have its limits")

	local envelope = {}

	local function check(profile: any): any
		if type(profile) ~= "table" then
			return fail("malformed-profile", "profile is not a table")
		end
		-- The version comes first: nothing else is known about another version.
		local version = rawget(profile, VERSION)
		if version == nil then
			return fail("missing-version", "profile has no SchemaVersion")
		elseif version ~= ProfileEnvelope.SCHEMA_VERSION then
			return fail("unsupported-version", "SchemaVersion must be 1")
		end
		local problem = storableProblem(profile)
		if problem then
			return fail("not-storable", problem)
		end
		if profile[SETTLEMENT] ~= nil then
			if profile[CAMP] ~= nil then
				return fail("two-stashes", "profile has a settlement section and a camp")
			end
			return fail("unmigrated-settlement", "profile has a settlement section")
		end
		for _, key in ipairs({ INVENTORY, EQUIPPED, VALUE }) do
			if profile[key] ~= nil then
				return fail("second-item-authority", key .. " next to " .. ITEMS)
			end
		end
		if validateLegacy(profile) ~= true then
			return fail("malformed-legacy", "a v1 field has the wrong shape")
		end
		if profile[CAMP] == nil then
			return fail("missing-camp", "profile has no camp")
		end
		local campOk, campCode, campDetail = campRecord.checkInvariant(profile[CAMP], nil, hideout)
		if campOk ~= true then
			return fail("invalid-camp", tostring(campCode) .. ": " .. tostring(campDetail))
		end
		if #profile[CAMP].stash.instances > 0 then
			return fail("second-item-authority", "the camp stash holds items next to " .. ITEMS)
		end
		if profile[ITEMS] == nil then
			return fail("missing-items", "profile has no Items record")
		end
		local counts, itemsCode = items.counts(profile[ITEMS])
		if counts == nil then
			return fail("invalid-items", tostring(itemsCode))
		end
		if profile[SECTION] == nil then
			-- An empty one would forget which operations were already applied.
			return fail("missing-tx", "profile has no Tx section")
		end
		local section = core.checkSection(profile[SECTION])
		if section.ok ~= true then
			return fail("invalid-tx", tostring(section.reason))
		end
		return { ok = true }
	end

	-- The v1 Inventory as a list of { itemId, quantity } sorted by id, or a refusal. The load gate lets
	-- values pass that are no counts; here they are refused, not dropped.
	local function readInventory(inventory: any): (any, any)
		local list: { any } = {}
		for itemId, quantity in pairs(inventory or {}) do
			if not isId(itemId, maxIdLength) then
				return nil, fail("malformed-inventory", "an item id is not valid")
			end
			if type(quantity) ~= "number" or quantity < 0 or quantity % 1 ~= 0 then
				return nil, fail("malformed-inventory", itemId .. ": the count is not an integer >= 0")
			end
			if quantity > maxCount then
				return nil, fail("too-many-units", itemId .. ": more than " .. maxCount)
			end
			if quantity > 0 then
				table.insert(list, { itemId = itemId, quantity = quantity })
			end
		end
		table.sort(list, function(a, b)
			return a.itemId < b.itemId
		end)
		return list, nil
	end

	-- EquippedTools is left out of the profile, so it must be nothing more than a list of ids.
	local function isToolList(equipped: any): boolean
		for index, itemId in pairs(equipped or {}) do
			if type(index) ~= "number" or type(itemId) ~= "string" then
				return false
			end
		end
		return true
	end

	-- An item record with everything from the v1 inventory and the stash, or a refusal. The id source is
	-- asked last, so a defect of the data is always reported as one.
	local function convertItems(carried: { any }, instances: { any }): (any, any)
		local record = items.new()
		local entries = record.entries
		local totals: { [string]: number } = {}
		local used: { [string]: boolean } = {}
		for index, instance in ipairs(instances) do
			for field in pairs(instance) do
				if not STASH_FIELDS[field] then
					return nil,
						fail(
							"unconvertible-stash",
							"instances[" .. index .. "] has the field " .. tostring(field)
						)
				end
			end
			if not isId(instance.instanceId, maxIdLength) or not isId(instance.itemId, maxIdLength) then
				return nil,
					fail("unconvertible-stash", "instances[" .. index .. "] has an id that is not valid")
			end
			used[instance.instanceId] = true
			totals[instance.itemId] = (totals[instance.itemId] or 0) + instance.quantity
			table.insert(entries, {
				instanceId = instance.instanceId,
				itemId = instance.itemId,
				quantity = instance.quantity,
				secured = instance.secured,
				location = "stash",
			})
		end

		for _, item in ipairs(carried) do
			totals[item.itemId] = (totals[item.itemId] or 0) + item.quantity
			local called, size = pcall(maxStack, item.itemId)
			if not called or (size ~= nil and (type(size) ~= "number" or size < 1 or size % 1 ~= 0)) then
				return nil, fail("catalog-failed", item.itemId .. ": no usable stack size", false)
			end
			item.size = if size == nil then item.quantity else size
			item.stacks = math.ceil(item.quantity / item.size)
		end
		for itemId, total in pairs(totals) do
			if total > maxCount then
				return nil, fail("too-many-units", itemId .. ": more than " .. maxCount)
			end
		end

		-- Every item needs one entry; the rest is shared out, items with few stacks first.
		local spare = maxEntries - #entries - #carried
		if spare < 0 then
			return nil,
				fail("too-many-entries", "stash and inventory need more than " .. maxEntries .. " entries")
		end
		table.sort(carried, function(a, b)
			if a.stacks ~= b.stacks then
				return a.stacks < b.stacks
			end
			return a.itemId < b.itemId
		end)
		local collisions = #instances
		for _, item in ipairs(carried) do
			local stacks = math.min(item.stacks, 1 + spare)
			spare -= stacks - 1
			local left = item.quantity
			for index = 1, stacks do
				local called, id = pcall(newId)
				-- A source that never repeats an id can hit each stash id once.
				while called and type(id) == "string" and used[id] and collisions > 0 do
					collisions -= 1
					called, id = pcall(newId)
				end
				if not called or not isId(id, maxIdLength) or used[id] then
					return nil, fail("id-source-failed", "no usable new instance id", false)
				end
				used[id] = true
				local quantity = if index == stacks then left else item.size
				left -= quantity
				table.insert(entries, {
					instanceId = id,
					itemId = item.itemId,
					quantity = quantity,
					secured = true,
					location = "carried",
				})
			end
		end

		-- Nothing leaves this function unless the ledger itself counts what the old record held.
		local counts, code = items.counts(record)
		if counts == nil then
			return nil, fail("invalid-items", tostring(code))
		end
		for itemId, total in pairs(totals) do
			if counts[itemId] ~= total then
				return nil, fail("conservation-failed", itemId .. ": the count changed", false)
			end
		end
		for itemId in pairs(counts) do
			if totals[itemId] == nil then
				return nil, fail("conservation-failed", itemId .. ": was not there", false)
			end
		end
		return record, nil
	end

	-- `legacy` is a checked private copy without reserved keys; it becomes the profile.
	local function build(legacy: any, carried: { any }, stash: any): any
		local migrated = campRecord.fromSettlement(settlement, stash, hideout)
		if migrated.ok ~= true then
			return fail("invalid-settlement", tostring(migrated.code) .. ": " .. tostring(migrated.detail))
		end
		local camp = migrated.camp
		local record, refusal = convertItems(carried, camp.stash.instances)
		if refusal ~= nil then
			return refusal
		end
		camp.stash.instances = {}
		legacy[INVENTORY] = nil
		legacy[EQUIPPED] = nil
		legacy[VERSION] = ProfileEnvelope.SCHEMA_VERSION
		legacy[ITEMS] = record
		legacy[CAMP] = camp
		legacy[SECTION] = core.newSection()
		local result = check(legacy)
		return if result.ok then { ok = true, profile = legacy } else result
	end

	function envelope.create(): any
		return guarded(function(): any
			return build({}, {}, settlement.normalize(nil))
		end)
	end

	function envelope.importLegacy(record: any): any
		return guarded(function(): any
			if type(record) ~= "table" then
				return fail("malformed-profile", "record is not a table")
			end
			if rawget(record, VERSION) ~= nil then
				return fail("unsupported-version", "a v1 record has no SchemaVersion")
			end
			local problem = storableProblem(record)
			if problem then
				return fail("not-storable", problem)
			end
			if record[SETTLEMENT] ~= nil and record[CAMP] ~= nil then
				return fail("two-stashes", "record has a settlement section and a camp")
			end
			for _, key in ipairs({ ITEMS, CAMP, SECTION, VALUE }) do
				if record[key] ~= nil then
					return fail("reserved-key", "a v1 record must not have " .. key)
				end
			end
			local legacy = deepCopy(record)
			if validateLegacy(legacy) ~= true then
				return fail("malformed-legacy", "a v1 field has the wrong shape")
			end
			local carried, refusal = readInventory(legacy[INVENTORY])
			if refusal ~= nil then
				return refusal
			end
			if not isToolList(legacy[EQUIPPED]) then
				return fail("malformed-legacy", "EquippedTools is not a list of item ids")
			end
			local stash = legacy[SETTLEMENT]
			legacy[SETTLEMENT] = nil
			-- Only an ABSENT section gets the default; an incomplete one is refused, not filled up.
			return build(legacy, carried, if stash == nil then settlement.normalize(nil) else stash)
		end)
	end

	function envelope.check(profile: any): any
		return guarded(function(): any
			return check(profile)
		end)
	end

	function envelope.checkSave(profile: any): any
		return guarded(function(): any
			local result = check(profile)
			if not result.ok then
				return result
			end
			-- The encoder gets a copy, so it cannot change the live profile.
			local called, encoded = pcall(encode, deepCopy(profile))
			if not called or type(encoded) ~= "string" or encoded == "" then
				return fail("encode-failed", "the size is unknown", false)
			end
			if #encoded > ProfileEnvelope.MAX_BYTES then
				return fail(
					"too-large",
					#encoded .. " bytes, at most " .. ProfileEnvelope.MAX_BYTES .. " allowed",
					false
				)
			end
			return { ok = true, bytes = #encoded }
		end)
	end

	return table.freeze(envelope)
end

return ProfileEnvelope
