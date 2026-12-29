--!strict
-- Tests for src/server/ProfileEnvelope.luau (issue #12; pure, UNWIRED, nothing is saved). Subject:
-- { PE, CR, Settlement, Hideout, IL, items, core, journal, LS, validateLegacy, encode, decode, read, listAll }.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "ProfileEnvelope: " .. name, run = run })
end

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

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

local function deepEqual(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in pairs(a) do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function collectTables(value: any, into: { [any]: boolean })
	if type(value) == "table" then
		into[value] = true
		for _, v in pairs(value) do
			collectTables(v, into)
		end
	end
end

local function sharesTable(a: any, b: any): boolean
	local seen = {}
	collectTables(a, seen)
	local other = {}
	collectTables(b, other)
	for t in pairs(other) do
		if seen[t] then
			return true
		end
	end
	return false
end

-- An id source that never repeats an id.
local function idSource(prefix: string): () -> string
	local n = 0
	return function(): string
		n += 1
		return prefix .. n
	end
end

local function depsOf(s: any): any
	return {
		campRecord = s.CR,
		settlement = s.Settlement,
		hideout = s.Hideout,
		core = s.core,
		items = s.IL,
		maxStack = function(itemId: string): number?
			local def = s.items[itemId]
			return if def then def.maxStack else nil
		end,
		newId = idSource("item-"),
		validateLegacy = s.validateLegacy,
		encode = s.encode,
	}
end

local function envelopeOf(s: any, encode: any?): any
	local deps = depsOf(s)
	deps.encode = encode or s.encode
	return s.PE.new(deps)
end

local function envelopeWith(s: any, key: string, value: any): any
	local deps = depsOf(s)
	deps[key] = value
	return s.PE.new(deps)
end

local function entriesAt(record: any, location: string): { any }
	local list = {}
	for _, entry in ipairs(record.entries) do
		if entry.location == location then
			table.insert(list, entry)
		end
	end
	return list
end

-- The v1 stash instances again, made from the stash entries.
local function stashInstances(record: any): { any }
	local list = {}
	for _, entry in ipairs(entriesAt(record, "stash")) do
		table.insert(list, {
			instanceId = entry.instanceId,
			itemId = entry.itemId,
			quantity = entry.quantity,
			secured = entry.secured,
		})
	end
	return list
end

-- What a v1 record owns, counted without the envelope.
local function legacyTotals(record: any): { [string]: number }
	local totals: { [string]: number } = {}
	for itemId, quantity in pairs(record.Inventory or {}) do
		if quantity > 0 then
			totals[itemId] = quantity
		end
	end
	if record.settlement then
		for _, instance in ipairs(record.settlement.stash.instances) do
			totals[instance.itemId] = (totals[instance.itemId] or 0) + instance.quantity
		end
	end
	return totals
end

local function settlementSection(s: any): any
	local section = s.Settlement.normalize(nil)
	section.revision = 4
	section.workbenchLevel = 2
	section.futureField = { note = "keep" }
	local wood: any = { instanceId = "stash-a-1", itemId = "Wood", quantity = 40, secured = true }
	local stone: any = { instanceId = "stash-b-1", itemId = "Stone", quantity = 7, secured = false }
	section.stash.instances = { wood, stone }
	section.ledger = { { opId = "a", kind = "deposit", expectedRevision = 3, ok = true, revisionAfter = 4 } }
	return section
end

local function v1Record(s: any): any
	return {
		Inventory = { Wood = 12, IronSword = 1 },
		Race = "Dwarf",
		EquippedTools = { "IronSword" },
		Position = { 1.5, 20, -3 },
		SavedAt = 1700000000,
		someUnknownField = { a = { 1, 2 } },
		settlement = settlementSection(s),
	}
end

local function expectFail(result: any, code: string, message: string, quarantine: boolean?)
	expect(result.ok == false, message .. ": must fail")
	expect(result.code == code, message .. ": expected " .. code .. ", got " .. tostring(result.code))
	expect(result.quarantine == (quarantine ~= false), message .. ": quarantine flag")
	expect(type(result.detail) == "string" and result.profile == nil, message .. ": detail, no profile")
end

local function imported(s: any): any
	local result = envelopeOf(s).importLegacy(v1Record(s))
	expect(result.ok, "import: " .. tostring(result.code) .. " " .. tostring(result.detail))
	return result.profile
end

add("a new profile is valid, empty and private to its caller", function(s)
	local envelope = envelopeOf(s)
	local first, second = envelope.create(), envelope.create()
	expect(first.ok and second.ok, "create")
	local profile = first.profile
	expect(profile.SchemaVersion == 1 and profile.Inventory == nil and profile.Value == nil, "fields")
	expect(deepEqual(profile.Items, s.IL.new()), "empty item record")
	expect(#profile.camp.stash.instances == 0 and profile.settlement == nil, "one empty stash")
	expect(deepEqual(profile.Tx, s.core.newSection()), "empty Tx")
	expect(envelope.check(profile).ok and envelope.checkSave(profile).ok, "checks")
	expect(not sharesTable(profile, second.profile), "two profiles share nothing")
end)

add("import keeps the v1 fields, moves all items into Items and the settlement into the camp", function(s)
	local record = v1Record(s)
	local before = deepCopy(record)
	local result = envelopeOf(s).importLegacy(record)
	expect(result.ok, "import: " .. tostring(result.detail))
	expect(deepEqual(record, before), "input unchanged")
	expect(not sharesTable(record, result.profile), "no shared table")

	local rest = deepCopy(result.profile)
	expect(rest.settlement == nil, "the old section is gone")
	expect(#rest.camp.stash.instances == 0, "the camp holds no item")
	expect(deepEqual(s.IL.counts(rest.Items), legacyTotals(before)), "the same items")
	expect(
		deepEqual(stashInstances(rest.Items), before.settlement.stash.instances),
		"the same stash instances"
	)
	local back = s.CR.toSettlement(s.Settlement, rest.camp)
	expect(back.ok, "camp converts back")
	back.section.stash.instances = stashInstances(rest.Items)
	expect(deepEqual(back.section, before.settlement), "camp and stash entries hold the whole section")
	rest.camp, rest.Tx, rest.SchemaVersion, rest.Items = nil, nil, nil, nil
	before.settlement, before.Inventory, before.EquippedTools = nil, nil, nil
	expect(deepEqual(rest, before), "other v1 fields unchanged")
end)

add("import of a record without a settlement gives an empty camp", function(s)
	local record = v1Record(s)
	record.settlement = nil
	local result = envelopeOf(s).importLegacy(record)
	expect(result.ok and #result.profile.camp.stash.instances == 0, "empty camp")
	expect(s.IL.counts(result.profile.Items).Wood == 12, "inventory kept")
	expect(#entriesAt(result.profile.Items, "stash") == 0, "no stash entry")
end)

add("import refuses what is not a v1 record and never turns it into an empty profile", function(s)
	local envelope = envelopeOf(s)
	for _, value in ipairs({ false, 5, "x", function() end } :: { any }) do
		expectFail(envelope.importLegacy(value), "malformed-profile", type(value))
	end
	expectFail(envelope.importLegacy(nil), "malformed-profile", "nil is not a new player")
	for _, version in ipairs({ 1, 2, "1", false } :: { any }) do
		local record = v1Record(s)
		record.SchemaVersion = version
		expectFail(envelope.importLegacy(record), "unsupported-version", "version " .. tostring(version))
	end
	for _, key in ipairs({ "camp", "Tx", "Value", "Items" }) do
		local record = v1Record(s)
		record.settlement = nil
		record[key] = {}
		expectFail(envelope.importLegacy(record), "reserved-key", key)
	end
	local bad = v1Record(s)
	bad.Race = 7
	expectFail(envelope.importLegacy(bad), "malformed-legacy", "race")
end)

add("a settlement that is broken, incomplete or newer is refused, not repaired", function(s)
	local breakers: { [string]: (any) -> () } = {
		["newer version"] = function(section)
			section.SchemaVersion = 2
		end,
		["missing version"] = function(section)
			section.SchemaVersion = nil
		end,
		["missing ledger"] = function(section)
			section.ledger = nil
		end,
		["duplicate instance"] = function(section)
			section.stash.instances[2].instanceId = "stash-a-1"
		end,
		["negative quantity"] = function(section)
			section.stash.instances[1].quantity = -1
		end,
	}
	for name, breakIt in pairs(breakers) do
		local record = v1Record(s)
		breakIt(record.settlement)
		local before = deepCopy(record)
		expectFail(envelopeOf(s).importLegacy(record), "invalid-settlement", name)
		expect(deepEqual(record, before), name .. ": input unchanged")
	end
	local record = v1Record(s)
	record.settlement = false
	expectFail(envelopeOf(s).importLegacy(record), "invalid-settlement", "false is not absent")
end)

add("settlement and camp together are quarantined, never merged", function(s)
	local envelope = envelopeOf(s)
	local profile = imported(s)
	profile.settlement = settlementSection(s)
	local before = deepCopy(profile)
	expectFail(envelope.check(profile), "two-stashes", "check")
	expectFail(envelope.checkSave(profile), "two-stashes", "checkSave")
	expect(deepEqual(profile, before), "profile unchanged")

	local record = v1Record(s)
	record.camp = deepCopy(profile.camp)
	expectFail(envelope.importLegacy(record), "two-stashes", "import")

	profile.camp = nil
	expectFail(envelope.check(profile), "unmigrated-settlement", "settlement only")
end)

add("check refuses each unknown version and each broken or missing part, input unchanged", function(s)
	local envelope = envelopeOf(s)
	local function refused(name: string, code: string, breakIt: (any) -> ())
		local profile = imported(s)
		breakIt(profile)
		local before = deepCopy(profile)
		expectFail(envelope.check(profile), code, name)
		expectFail(envelope.checkSave(profile), code, name .. " (save)")
		expect(deepEqual(profile, before), name .. ": input unchanged")
	end
	for _, version in ipairs({ 0, 2, 1.5, "1", false } :: { any }) do
		refused("version " .. tostring(version), "unsupported-version", function(p)
			p.SchemaVersion = version
			p.camp = "a shape this version does not know"
		end)
	end
	refused("no version", "missing-version", function(p)
		p.SchemaVersion = nil
	end)
	refused("race", "malformed-legacy", function(p)
		p.Race = 7
	end)
	refused("no camp", "missing-camp", function(p)
		p.camp = nil
	end)
	refused("newer camp", "invalid-camp", function(p)
		p.camp.schema = 2
	end)
	refused("duplicated camp item", "invalid-camp", function(p)
		local instance = { instanceId = "x", itemId = "Wood", quantity = 1, secured = true }
		p.camp.stash.instances = { instance, deepCopy(instance) }
	end)
	refused("no Tx", "missing-tx", function(p)
		p.Tx = nil
	end)
	refused("newer Tx", "invalid-tx", function(p)
		p.Tx.SchemaVersion = 2
	end)
	refused("Tx without receipts", "invalid-tx", function(p)
		p.Tx.receipts = nil
	end)
	for _, value in ipairs({ false, 3, "x" } :: { any }) do
		expectFail(envelope.check(value), "malformed-profile", type(value))
	end
	expectFail(envelope.check(nil), "malformed-profile", "nil")
end)

add("data that the store cannot hold unchanged is refused at any place", function(s)
	local envelope = envelopeOf(s)
	local cycle: any = {}
	cycle.self = cycle
	local fan: any = { 1 }
	for _ = 1, 20 do
		fan = { fan, fan, fan }
	end
	local bad: { [string]: any } = {
		["nan"] = 0 / 0,
		["infinite"] = -math.huge,
		["function"] = function() end,
		["thread"] = coroutine.create(function() end),
		["invalid text"] = "\255\254",
		["invalid key"] = { ["\255"] = 1 },
		["boolean key"] = { [true] = 1 },
		["fraction key"] = { [1.5] = 1 },
		["zero key"] = { [0] = 1 },
		["gap"] = { [1] = "a", [5] = "b" },
		["mixed"] = { "a", b = 1 },
		["metatable"] = setmetatable({}, {
			__index = function()
				error("must not run")
			end,
		}),
		["cycle"] = cycle,
		["fan-out"] = fan,
	}
	for name, value in pairs(bad) do
		local profile = imported(s)
		profile.someUnknownField.deep = value
		expectFail(envelope.check(profile), "not-storable", name)
		profile = imported(s)
		profile.camp.legacy.section.deep = value
		expectFail(envelope.checkSave(profile), "not-storable", name .. " in camp")
		local record = v1Record(s)
		record.deep = value
		expectFail(envelope.importLegacy(record), "not-storable", name .. " in import")
	end
	expect(envelope.check(imported(s)).ok, "control")
end)

add("a profile survives the serializer unchanged", function(s)
	local profile = imported(s)
	local loaded = s.decode(s.encode(profile))
	expect(deepEqual(loaded, profile), "same content")
	expect(envelopeOf(s).check(loaded).ok, "still valid")
end)

add("a bought hideout survives a save and a load inside the camp", function(s)
	local envelope = envelopeOf(s)
	local section = settlementSection(s)
	section.stash.capacity = 360
	section.stash.instances = {}
	local stored = s.IL.new()
	for i = 1, 360 do
		table.insert(stored.entries, {
			instanceId = "stash-h-" .. i,
			itemId = "Wood",
			quantity = i,
			secured = true,
			location = "stash",
		})
	end
	local bought: any = { stage = "house", revision = 40, ledger = {} }
	for i = 1, s.Hideout.LEDGER_LIMIT do
		table.insert(bought.ledger, { opId = "buy" .. i, toStage = "house", expectedRevision = i })
	end
	local states: { [string]: any } =
		{ bought = bought, raised = { stage = "house", revision = 1, ledger = {} } }
	for name, state in pairs(states) do
		local profile = imported(s)
		local made = s.CR.fromSettlement(s.Settlement, section, s.Hideout, state)
		expect(made.ok, name .. ": " .. tostring(made.detail))
		profile.camp, profile.Items = made.camp, deepCopy(stored)
		local saved = envelope.checkSave(profile)
		expect(saved.ok and saved.bytes == #s.encode(profile), name .. ": fits " .. tostring(saved.detail))
		local loaded = s.decode(s.encode(profile))
		expect(envelope.check(loaded).ok, name .. ": valid after the load")
		local back = s.CR.toSettlement(s.Settlement, loaded.camp, s.Hideout)
		expect(back.ok and deepEqual(back.hideout, state), name .. ": same hideout")
		expect(deepEqual(back.section, section), name .. ": same section")
		expect(deepEqual(loaded.Items, stored), name .. ": same stash")
		loaded.camp.stash.capacity = 150
		expectFail(envelope.check(loaded), "invalid-camp", name .. ": capacity of another stage")
	end
	expect(imported(s).camp.hideout == nil, "a v1 record has no hideout")
end)

add("the size limit is inclusive, counts bytes and leaves room for the store wrapper", function(s)
	local text = ""
	local envelope = envelopeOf(s, function()
		return text
	end)
	local profile = imported(s)
	expect(s.PE.MAX_BYTES < s.PE.VALUE_LIMIT and s.PE.VALUE_LIMIT == 4194304, "limits")
	text = string.rep("x", s.PE.MAX_BYTES)
	local fits = envelope.checkSave(profile)
	expect(fits.ok and fits.bytes == s.PE.MAX_BYTES, "exactly the limit")
	text ..= "x"
	expectFail(envelope.checkSave(profile), "too-large", "one more", false)

	local real = envelopeOf(s)
	expect(real.checkSave(profile).bytes == #s.encode(profile), "real size")
	profile.note = string.rep("x", s.PE.MAX_BYTES)
	expectFail(real.checkSave(profile), "too-large", "real encoder", false)
end)

add("an encoder that fails, lies about the type or edits its input cannot let a save through", function(s)
	local profile = imported(s)
	local before = deepCopy(profile)
	local encoders: { [string]: any } = {
		throws = function()
			error("no")
		end,
		["nothing"] = function()
			return nil
		end,
		number = function()
			return 10
		end,
		empty = function()
			return ""
		end,
	}
	for name, encode in pairs(encoders) do
		expectFail(envelopeOf(s, encode).checkSave(profile), "encode-failed", name, false)
	end
	local editing = envelopeOf(s, function(value)
		value.camp.stash.capacity = 1
		value.Items = nil
		return "{}"
	end)
	expect(editing.checkSave(profile).ok, "editing encoder")
	expect(deepEqual(profile, before), "live profile unchanged")
end)

add("invalid data is refused before the encoder runs", function(s)
	local calls = 0
	local envelope = envelopeOf(s, function()
		calls += 1
		return "{}"
	end)
	local profile = imported(s)
	profile.Tx = nil
	expectFail(envelope.checkSave(profile), "missing-tx", "invalid")
	expect(calls == 0, "encoder not called")
end)

add("a dependency that throws is a refusal; a missing one fails at construction", function(s)
	local broken = envelopeWith(s, "validateLegacy", function()
		error("no")
	end)
	expectFail(broken.check(imported(s)), "internal-error", "throwing validator")
	for missing in pairs(depsOf(s)) do
		local deps = depsOf(s)
		deps[missing] = nil
		expect(not pcall(s.PE.new, deps), missing .. " is required")
	end
end)

add("the journal uses the same keys and binds on a profile; item operations stay refused", function(s)
	expect(s.PE.SECTION_KEY == s.journal.SECTION_KEY, "section key")
	expect(s.PE.VALUE_KEY == s.journal.VALUE_KEY, "value key")
	local profile = imported(s)
	local before = deepCopy(profile)
	local saves = 0
	local journal = s.journal.new({
		core = s.core,
		clock = function()
			return 1700000000
		end,
		port = {
			loadState = function()
				return "Ready"
			end,
			canSave = function()
				return true
			end,
			isActive = function()
				return true
			end,
			heldEpoch = function()
				return 1
			end,
			data = function()
				return profile
			end,
			requestSave = function()
				saves += 1
			end,
			readUncached = function()
				return { ok = true, data = deepCopy(before), sessionLoadCount = 1, ownerMatches = true }
			end,
		},
	})
	local bound = journal.bind()
	expect(bound.ok and bound.created == false, "binds on the stored section")
	-- No items adapter is injected here, so this journal reads `Value`, which the envelope never stores.
	local result = journal.applyReceipt({ purchaseKey = "p1", grant = { Gold = 1 } })
	expect(result == "rejected" and saves == 0, "no item operation yet")
	expect(deepEqual(profile, before), "profile unchanged")
end)

add("a worn item keeps slot, id and attributes through save, load and restore, counted once", function(s)
	local envelope = envelopeOf(s)
	local profile = imported(s)
	local worn = {
		instanceId = "worn-1",
		itemId = "IronSword",
		quantity = 1,
		secured = true,
		location = "equipped",
		slot = "weapon",
		attributes = { durability = 7, maxDurability = 10, enchant = { id = "keen", level = 2 } },
	}
	profile.Items.entries = { deepCopy(worn) }
	expect(envelope.checkSave(profile).ok, "save check")
	local loaded = s.decode(s.encode(profile))
	expect(envelope.check(loaded).ok, "valid after the load")
	local store = s.LS.new({
		ledger = s.IL,
		rules = {},
		newId = function()
			return "unused"
		end,
	})
	local restored, code = store.restore("p", loaded.Items)
	expect(restored, "restore: " .. tostring(code))
	local record = store.record("p")
	expect(#record.entries == 1 and deepEqual(record.entries[1], worn), "the same entry")
	local counts = s.IL.counts(record)
	expect(deepEqual(counts, { IronSword = 1 }), "counted once")
end)

-- Items (ADR 0027 slice 2) -----------------------------------------------------------------------

add("each second item authority and each broken item record is refused, input unchanged", function(s)
	local envelope = envelopeOf(s)
	local function refused(name: string, code: string, breakIt: (any) -> ())
		local profile = imported(s)
		breakIt(profile)
		local before = deepCopy(profile)
		expectFail(envelope.check(profile), code, name)
		expectFail(envelope.checkSave(profile), code, name .. " (save)")
		expect(deepEqual(profile, before), name .. ": input unchanged")
	end
	for _, inventory in ipairs({ { Wood = 1 }, {}, "Wood", false } :: { any }) do
		refused("Inventory", "second-item-authority", function(p)
			p.Inventory = inventory
		end)
	end
	for _, equipped in ipairs({ { "IronSword" }, {} } :: { any }) do
		refused("EquippedTools", "second-item-authority", function(p)
			p.EquippedTools = equipped
		end)
	end
	refused("Value", "second-item-authority", function(p)
		p.Value = s.core.newValue(s.IL.counts(p.Items), p.Items.revision)
	end)
	refused("camp stash", "second-item-authority", function(p)
		p.camp.stash.instances = { { instanceId = "x", itemId = "Wood", quantity = 1, secured = true } }
	end)
	refused("no Items", "missing-items", function(p)
		p.Items = nil
	end)
	local breakers: { [string]: (any) -> () } = {
		["newer version"] = function(items)
			items.SchemaVersion = 2
		end,
		["no entries"] = function(items)
			items.entries = nil
		end,
		["stored counts"] = function(items)
			items.counts = { Wood = 1 }
		end,
		["duplicate id"] = function(items)
			table.insert(items.entries, deepCopy(items.entries[1]))
		end,
		["zero quantity"] = function(items)
			items.entries[1].quantity = 0
		end,
		["unknown field"] = function(items)
			items.entries[1].wear = 3
		end,
		["unknown location"] = function(items)
			items.entries[1].location = "ground"
		end,
	}
	for name, breakIt in pairs(breakers) do
		refused(name, "invalid-items", function(p)
			breakIt(p.Items)
		end)
	end
end)

add("a changed catalog, a full container or a missing position never refuse a load", function(s)
	local profile = imported(s)
	profile.Items.entries = {
		{ instanceId = "a", itemId = "RemovedItem", quantity = 7, secured = true, location = "carried" },
		{ instanceId = "b", itemId = "IronSword", quantity = 5, secured = true, location = "stash" },
		{
			instanceId = "c",
			itemId = "Wood",
			quantity = 5000,
			secured = false,
			location = "carried",
			x = 900,
			y = 900,
			rotated = false,
		},
		{
			instanceId = "d",
			itemId = "Wood",
			quantity = 1,
			secured = false,
			location = "carried",
			x = 900,
			y = 900,
			rotated = true,
		},
		{
			instanceId = "e",
			itemId = "Wood",
			quantity = 1,
			secured = true,
			location = "equipped",
			slot = "head",
		},
	}
	expect(envelopeOf(s).check(profile).ok, "structure decides alone")
end)

add("legacy counts become secured carried stacks, single units stay single, zero is skipped", function(s)
	local wood = s.items.Wood.maxStack
	expect(s.items.IronSword.maxStack == 1 and wood > 1, "catalog")
	local record = v1Record(s)
	record.Inventory = { Wood = wood * 2 + 3, IronSword = 3, Stone = 0, RemovedItem = 700, OldSword = 4 }
	local items = envelopeOf(s).importLegacy(record).profile.Items
	local sizes: { [string]: { number } } = {}
	for _, entry in ipairs(entriesAt(items, "carried")) do
		sizes[entry.itemId] = sizes[entry.itemId] or {}
		table.insert(sizes[entry.itemId], entry.quantity)
		expect(entry.secured == true, "secured")
		expect(
			entry.x == nil and entry.slot == nil and entry.attributes == nil,
			"no place, slot or attribute"
		)
	end
	expect(
		deepEqual(sizes, {
			Wood = { wood, wood, 3 },
			IronSword = { 1, 1, 1 },
			RemovedItem = { 700 },
			OldSword = { 1, 1, 1, 1 },
		}),
		"stacks; an unknown item keeps its count; starter tools are not clamped"
	)
	expect(items.revision == 0, "a fresh revision")
end)

add("equipped tools add no unit and no slot, with or without a count", function(s)
	local record = v1Record(s)
	record.EquippedTools = { "IronSword", "IronSword", "OldSword" }
	local result = envelopeOf(s).importLegacy(record)
	expect(result.ok and result.profile.EquippedTools == nil, "import")
	local counts = s.IL.counts(result.profile.Items)
	expect(counts.IronSword == 1 and counts.OldSword == nil, "no unit from the list")
	expect(#entriesAt(result.profile.Items, "equipped") == 0, "no guessed slot")
	record.Inventory = nil
	result = envelopeOf(s).importLegacy(record)
	expect(result.ok and #entriesAt(result.profile.Items, "carried") == 0, "no inventory, no carried item")
	for _, equipped in
		ipairs({ { 5 }, { IronSword = true }, { { itemId = "IronSword", wear = 2 } } } :: { any })
	do
		record.EquippedTools = equipped
		expectFail(envelopeOf(s).importLegacy(record), "malformed-legacy", "more than a list of ids")
	end
end)

add("a v1 inventory with anything but counts is refused as a whole", function(s)
	local limit = s.IL.MAX_COUNT
	local bad: { { any } } = {
		{ "text count", { Wood = "12" }, "malformed-inventory" },
		{ "boolean count", { Wood = true }, "malformed-inventory" },
		{ "table count", { Wood = { 1 } }, "malformed-inventory" },
		{ "negative", { Wood = -1 }, "malformed-inventory" },
		{ "fraction", { Wood = 1.5 }, "malformed-inventory" },
		{ "list", { 5, 6 }, "malformed-inventory" },
		{ "empty id", { [""] = 1 }, "malformed-inventory" },
		{ "long id", { [string.rep("x", 65)] = 1 }, "malformed-inventory" },
		{ "non-ASCII id", { ["\195\182l"] = 1 }, "malformed-inventory" },
		{ "bad id without units", { ["a\nb"] = 0 }, "malformed-inventory" },
		{ "too many", { Wood = limit + 1 }, "too-many-units" },
		{ "too many with the stash", { Stone = limit - 6 }, "too-many-units" },
	}
	for _, case in ipairs(bad) do
		local record = v1Record(s)
		record.Inventory = case[2]
		record.Inventory.IronSword = if #record.Inventory > 0 then nil else 1
		local before = deepCopy(record)
		expectFail(envelopeOf(s).importLegacy(record), case[3], case[1])
		expect(deepEqual(record, before), case[1] .. ": input unchanged")
	end
	local record = v1Record(s)
	record.Inventory = { Stone = limit - 7, [string.rep("x", 64)] = 1 }
	local result = envelopeOf(s).importLegacy(record)
	expect(result.ok and s.IL.counts(result.profile.Items).Stone == limit, "exactly the limits")
end)

add("a stash instance the item record cannot hold unchanged quarantines the import", function(s)
	local breakers: { [string]: (any) -> () } = {
		["wear"] = function(instance)
			instance.wear = 3
		end,
		["attributes"] = function(instance)
			instance.attributes = { rarity = "rare" }
		end,
		["position"] = function(instance)
			instance.x = 1
		end,
		["long id"] = function(instance)
			instance.instanceId = string.rep("x", 65)
		end,
		["non-ASCII id"] = function(instance)
			instance.instanceId = "st\195\164b"
		end,
		["non-ASCII item"] = function(instance)
			instance.itemId = "\195\182l"
		end,
	}
	for name, breakIt in pairs(breakers) do
		local record = v1Record(s)
		breakIt(record.settlement.stash.instances[2])
		local before = deepCopy(record)
		expectFail(envelopeOf(s).importLegacy(record), "unconvertible-stash", name)
		expect(deepEqual(record, before), name .. ": input unchanged")
	end
	local record = v1Record(s)
	record.settlement.stash.instances[1].instanceId = string.rep("x", 64)
	expect(envelopeOf(s).importLegacy(record).ok, "64 characters fit")
end)

add(
	"new ids never collide with stash ids or each other; a failing source is not the data's fault",
	function(s)
		local record = v1Record(s)
		record.Inventory = { IronSword = 5 }
		for i, instance in ipairs(record.settlement.stash.instances) do
			instance.instanceId = "item-" .. i + 1
		end
		local result = envelopeOf(s).importLegacy(record)
		expect(result.ok, "a source that hits each stash id once: " .. tostring(result.detail))
		expect(deepEqual(s.IL.counts(result.profile.Items), legacyTotals(record)), "nothing lost")

		local sources: { [string]: any } = {
			["throws"] = function()
				error("no")
			end,
			["nothing"] = function()
				return nil
			end,
			["number"] = function()
				return 5
			end,
			["empty"] = function()
				return ""
			end,
			["too long"] = function()
				return string.rep("x", 65)
			end,
			["repeats itself"] = function()
				return "same"
			end,
			["repeats a stash id"] = function()
				return "item-2"
			end,
		}
		local before = deepCopy(record)
		for name, source in pairs(sources) do
			expectFail(envelopeWith(s, "newId", source).importLegacy(record), "id-source-failed", name, false)
			expect(deepEqual(record, before), name .. ": input unchanged")
		end
		record.settlement.stash.instances[1].wear = 1
		expectFail(
			envelopeWith(s, "newId", sources.throws).importLegacy(record),
			"unconvertible-stash",
			"a defect of the data comes first"
		)
	end
)

add("a broken catalog or a ledger that miscounts refuses without blaming the data", function(s)
	for name, size in pairs({ zero = 0, fraction = 1.5, text = "9", nan = 0 / 0 } :: { [string]: any }) do
		local envelope = envelopeWith(s, "maxStack", function()
			return size
		end)
		expectFail(envelope.importLegacy(v1Record(s)), "catalog-failed", name, false)
	end
	local throwing = envelopeWith(s, "maxStack", function()
		error("no")
	end)
	expectFail(throwing.importLegacy(v1Record(s)), "catalog-failed", "throws", false)

	local edits: { [string]: (any) -> () } = {
		["one less"] = function(counts)
			counts.Wood -= 1
		end,
		["one kind more"] = function(counts)
			counts.Ghost = 1
		end,
	}
	for name, edit in pairs(edits) do
		local lying = table.clone(s.IL)
		lying.counts = function(record)
			local counts = s.IL.counts(record)
			edit(counts)
			return counts
		end
		expectFail(
			envelopeWith(s, "items", lying).importLegacy(v1Record(s)),
			"conservation-failed",
			name,
			false
		)
	end
end)

add("a huge legacy inventory gets one oversized stack instead of a refusal, and can be used up", function(s)
	local wood = s.items.Wood.maxStack
	local record = v1Record(s)
	record.Inventory = { Wood = 1000000, Stone = s.items.Stone.maxStack * 3, IronSword = 4 }
	local result = envelopeOf(s).importLegacy(record)
	expect(result.ok, "import: " .. tostring(result.detail))
	local items = result.profile.Items
	expect(#items.entries == s.IL.MAX_ENTRIES, "the entry limit is used, not exceeded")
	expect(deepEqual(s.IL.counts(items), legacyTotals(record)), "nothing lost")
	local oversized = {}
	for _, entry in ipairs(entriesAt(items, "carried")) do
		if entry.quantity > s.items[entry.itemId].maxStack then
			table.insert(oversized, entry)
		end
	end
	expect(#oversized == 1 and oversized[1].itemId == "Wood", "only the largest item is oversized")

	local function refuseAll()
		return false, "no"
	end
	local drained = s.IL.apply(items, {
		{ op = "consume", instanceId = oversized[1].instanceId, quantity = oversized[1].quantity - wood },
	}, { entry = refuseAll, merge = refuseAll, container = refuseAll, slots = refuseAll })
	expect(drained.ok and drained.deltas.Wood == wood - oversized[1].quantity, "drainable")

	-- Exactly at the limit nothing is oversized; one unit more is.
	local free = s.IL.MAX_ENTRIES - 2
	record.Inventory = { Wood = free * wood }
	items = envelopeOf(s).importLegacy(record).profile.Items
	expect(#items.entries == s.IL.MAX_ENTRIES and items.entries[#items.entries].quantity == wood, "exact fit")
	record.Inventory.Wood += 1
	items = envelopeOf(s).importLegacy(record).profile.Items
	expect(items.entries[#items.entries].quantity == wood + 1, "one unit more")

	-- More kinds than entries cannot be held: refused, not cut off.
	record.Inventory = {}
	for i = 1, free do
		record.Inventory["Kind" .. i] = 5
	end
	expect(envelopeOf(s).importLegacy(record).ok, "one entry for each kind")
	record.Inventory.OneMore = 1
	expectFail(envelopeOf(s).importLegacy(record), "too-many-entries", "one kind too many")
end)

add("an overfull stash keeps every instance and the camp keeps its overflow mark", function(s)
	local record = v1Record(s)
	local instances = {}
	for i = 1, 500 do
		instances[i] = { instanceId = "stash-o-" .. i, itemId = "Stone", quantity = i, secured = true }
	end
	record.settlement.stash.instances = instances
	record.settlement.stash.overflow = true
	local result = envelopeOf(s).importLegacy(record)
	expect(result.ok, "import: " .. tostring(result.detail))
	expect(deepEqual(stashInstances(result.profile.Items), instances), "all instances in order")
	expect(result.profile.camp.stash.overflow == true, "mark kept")
end)

add("seeded: random legacy records are imported without loss, then survive a save and a load", function(s)
	local seed = 20261225
	local function random(low: number, high: number): number
		seed = (seed * 48271) % 2147483647
		return low + seed % (high - low + 1)
	end
	local ids: { string } = {}
	for itemId in pairs(s.items) do
		table.insert(ids, itemId)
	end
	table.sort(ids)
	table.insert(ids, "RemovedItem")
	table.insert(ids, "Another Removed-Item!")
	local oversizedRuns = 0
	for run = 1, 150 do
		local name = "run " .. run
		local record = v1Record(s)
		record.Inventory, record.EquippedTools = {}, {}
		for _ = 1, random(0, 40) do
			local kind = random(1, 10)
			local top = if kind == 1 then 0 elseif kind == 2 then 1000000 elseif kind < 6 then 300 else 12
			record.Inventory[ids[random(1, #ids)]] = random(0, top)
			table.insert(record.EquippedTools, ids[random(1, #ids)])
		end
		local instances: { any } = {}
		for i = 1, random(0, 60) do
			instances[i] = {
				instanceId = (if random(1, 2) == 1 then "item-" else "stash-r-") .. i,
				itemId = ids[random(1, #ids)],
				quantity = random(1, 500),
				secured = random(1, 2) == 1,
			}
		end
		record.settlement.stash.capacity = 60
		record.settlement.stash.instances = instances
		if run % 7 == 0 then
			record.settlement = nil
			instances = {}
		end
		local before = deepCopy(record)
		local envelope = envelopeOf(s)
		local result = envelope.importLegacy(record)
		expect(result.ok, name .. ": " .. tostring(result.code) .. " " .. tostring(result.detail))
		expect(deepEqual(record, before), name .. ": input unchanged")
		local items = result.profile.Items
		expect(deepEqual(s.IL.counts(items), legacyTotals(record)), name .. ": conserved")
		expect(deepEqual(stashInstances(items), instances), name .. ": stash instances")
		local seen, oversized = {}, false
		for _, entry in ipairs(items.entries) do
			expect(not seen[entry.instanceId], name .. ": unique ids")
			seen[entry.instanceId] = true
			local def = s.items[entry.itemId]
			if entry.location == "carried" and def and entry.quantity > def.maxStack then
				oversized = true
			end
		end
		if oversized then
			oversizedRuns += 1
			expect(#items.entries == s.IL.MAX_ENTRIES, name .. ": oversized only at the entry limit")
		end
		expect(envelope.checkSave(result.profile).ok, name .. ": can be saved")
		local loaded = s.decode(s.encode(result.profile))
		expect(deepEqual(loaded, result.profile) and envelope.check(loaded).ok, name .. ": round trip")
	end
	expect(oversizedRuns > 0 and oversizedRuns < 150, "both kinds were covered")
end)

add("the largest item record, hideout and Tx section fit into one save", function(s)
	local IL, core = s.IL, s.core
	local text = string.rep('"', 64) -- printable, and longer in JSON
	local items = IL.new()
	for i = 1, IL.MAX_ENTRIES do
		items.entries[i] = {
			instanceId = string.rep('"', 60) .. string.format("%04d", i),
			itemId = text,
			quantity = 1,
			secured = false,
			location = "carried",
			x = 1024,
			y = 1024,
			rotated = false,
		}
	end
	-- Attributes on as many entries as the record's own size budget allows (binary search).
	local function fits(n: number): boolean
		for i, entry in ipairs(items.entries) do
			entry.attributes = if i <= n then { a = text, b = text } else nil
		end
		return s.IL.counts(items) ~= nil
	end
	local filled, over = 0, IL.MAX_ENTRIES
	while over - filled > 1 do
		local middle = (filled + over) // 2
		if fits(middle) then
			filled = middle
		else
			over = middle
		end
	end
	expect(fits(filled), "filled")
	expect(filled > 0 and filled < IL.MAX_ENTRIES, "the item budget is full")

	local tx = core.newSection()
	local base = core.generateTxId(1700000000, function()
		return 1
	end).txId
	for i = 1, core.STRUCT_MAX_APPLIED - core.STRUCT_MAX_PENDING do
		tx.applied[i] = {
			opKey = base .. ":p1234567:" .. string.format("s%07d", i),
			kind = "a",
			termsHash = text,
			at = 1700000000,
			epoch = 2 ^ 52,
		}
	end
	for i = 1, core.STRUCT_MAX_PENDING do
		local reserved = {}
		for k = 1, core.MAX_DELTA_LINES_CEILING do
			reserved[string.rep('"', 62) .. string.format("%02d", k)] = 1000000000
		end
		tx.pending[i] = {
			txId = core.generateTxId(1700000000 + i, function()
				return 2
			end).txId,
			kind = "c",
			termsHash = text,
			role = "mint-target",
			reserved = reserved,
			deadline = 1700000000,
			epoch = 2 ^ 52,
			state = "PREPARED",
		}
	end
	for i = 1, core.STRUCT_MAX_RECEIPTS do
		tx.receipts[i] = {
			purchaseKey = string.rep('"', 124) .. string.format("%04d", i),
			at = 1700000000,
			epoch = 2 ^ 52,
		}
	end
	local checked = core.checkSection(tx)
	expect(checked.ok, "Tx: " .. tostring(checked.reason))

	local section = settlementSection(s)
	section.stash.capacity = 360
	section.stash.instances = {}
	section.ledger = {}
	local hideout: any = { stage = "house", revision = 40, ledger = {} }
	for i = 1, s.Hideout.LEDGER_LIMIT do
		local opId = string.rep("o", 62) .. string.format("%02d", i)
		table.insert(hideout.ledger, { opId = opId, toStage = "house", expectedRevision = i })
		table.insert(section.ledger, {
			opId = opId,
			kind = "deposit",
			itemId = text,
			quantity = 1000000000,
			expectedRevision = i,
			ok = true,
			revisionAfter = i + 1,
		})
	end
	local made = s.CR.fromSettlement(s.Settlement, section, s.Hideout, hideout)
	expect(made.ok, "camp: " .. tostring(made.detail))

	local profile = imported(s)
	profile.Items, profile.Tx, profile.camp = items, tx, made.camp
	local saved = envelopeOf(s).checkSave(profile)
	expect(saved.ok, "fits: " .. tostring(saved.code) .. " " .. tostring(saved.detail))
	-- The bounds of both parts, not only this sample, leave room for camp and v1 fields.
	local rest = s.PE.MAX_BYTES - IL.MAX_RECORD_CHARS - core.SECTION_SHARE_CHARS
	local small = deepCopy(profile)
	small.Items, small.Tx = nil, nil
	expect(#s.encode(small) < rest, "camp and v1 fields fit beside the two maxima")
end)

add("source guard: pure, no store calls, and no file under src names it (unwired)", function(s)
	local path = "src/server/ProfileEnvelope.luau"
	local text = s.read(path)
	for _, needle in ipairs({ "require(", "ItemLedger", "game:", "GetService", "DataStore", "Async", "task." }) do
		expect(not string.find(text, needle, 1, true), "must not contain " .. needle)
	end
	local scanned = 0
	for _, other in ipairs(s.listAll("src")) do
		scanned += 1
		if other ~= path then
			expect(not string.find(s.read(other), "ProfileEnvelope", 1, true), other .. " names it")
		end
	end
	expect(scanned > 50, "scan covered src")
end)

return cases
