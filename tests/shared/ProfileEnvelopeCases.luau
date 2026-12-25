--!strict
-- Tests for src/server/ProfileEnvelope.luau (issue #12; pure, UNWIRED, nothing is saved). Subject:
-- { PE, CR, Settlement, Hideout, core, journal, validateLegacy, encode, decode, read, listAll }.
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

local function envelopeOf(s: any, encode: any?): any
	return s.PE.new({
		campRecord = s.CR,
		settlement = s.Settlement,
		hideout = s.Hideout,
		core = s.core,
		validateLegacy = s.validateLegacy,
		encode = encode or s.encode,
	})
end

local function settlementSection(s: any): any
	local section = s.Settlement.normalize(nil)
	section.revision = 4
	section.workbenchLevel = 2
	section.futureField = { note = "keep" }
	local wood: any = { instanceId = "stash-a-1", itemId = "Wood", quantity = 40, secured = true, wear = 3 }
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
	expect(#profile.camp.stash.instances == 0 and profile.settlement == nil, "one empty stash")
	expect(deepEqual(profile.Tx, s.core.newSection()), "empty Tx")
	expect(envelope.check(profile).ok and envelope.checkSave(profile).ok, "checks")
	expect(not sharesTable(profile, second.profile), "two profiles share nothing")
end)

add("import keeps every v1 field and moves the settlement into the one camp without loss", function(s)
	local record = v1Record(s)
	local before = deepCopy(record)
	local result = envelopeOf(s).importLegacy(record)
	expect(result.ok, "import: " .. tostring(result.detail))
	expect(deepEqual(record, before), "input unchanged")
	expect(not sharesTable(record, result.profile), "no shared table")

	local rest = deepCopy(result.profile)
	expect(rest.settlement == nil, "the old section is gone")
	local back = s.CR.toSettlement(s.Settlement, rest.camp)
	expect(back.ok and deepEqual(back.section, before.settlement), "the camp holds the whole section")
	rest.camp, rest.Tx, rest.SchemaVersion = nil, nil, nil
	before.settlement = nil
	expect(deepEqual(rest, before), "v1 fields unchanged")
end)

add("import of a record without a settlement gives an empty camp", function(s)
	local record = v1Record(s)
	record.settlement = nil
	local result = envelopeOf(s).importLegacy(record)
	expect(result.ok and #result.profile.camp.stash.instances == 0, "empty camp")
	expect(result.profile.Inventory.Wood == 12, "inventory kept")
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
	for _, key in ipairs({ "camp", "Tx", "Value" }) do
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
	refused("Value", "unmapped-value", function(p)
		p.Value = s.core.newValue({ Wood = 1 })
	end)
	refused("inventory", "malformed-legacy", function(p)
		p.Inventory = "Wood"
	end)
	refused("no camp", "missing-camp", function(p)
		p.camp = nil
	end)
	refused("newer camp", "invalid-camp", function(p)
		p.camp.schema = 2
	end)
	refused("duplicated camp item", "invalid-camp", function(p)
		table.insert(p.camp.stash.instances, deepCopy(p.camp.stash.instances[1]))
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
	for i = 1, 360 do
		table.insert(
			section.stash.instances,
			{ instanceId = "stash-h-" .. i, itemId = "Wood", quantity = i, secured = true }
		)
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
		profile.camp = made.camp
		local saved = envelope.checkSave(profile)
		expect(saved.ok and saved.bytes == #s.encode(profile), name .. ": fits " .. tostring(saved.detail))
		local loaded = s.decode(s.encode(profile))
		expect(envelope.check(loaded).ok, name .. ": valid after the load")
		local back = s.CR.toSettlement(s.Settlement, loaded.camp, s.Hideout)
		expect(back.ok and deepEqual(back.hideout, state), name .. ": same hideout")
		expect(deepEqual(back.section, section), name .. ": same stash")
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
		value.camp.stash.instances = {}
		value.Inventory = nil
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
	local broken = s.PE.new({
		campRecord = s.CR,
		settlement = s.Settlement,
		hideout = s.Hideout,
		core = s.core,
		validateLegacy = function()
			error("no")
		end,
		encode = s.encode,
	})
	expectFail(broken.check(imported(s)), "internal-error", "throwing validator")
	for _, missing in ipairs({ "campRecord", "settlement", "hideout", "core", "validateLegacy", "encode" }) do
		local deps: any = {
			campRecord = s.CR,
			settlement = s.Settlement,
			hideout = s.Hideout,
			core = s.core,
			validateLegacy = s.validateLegacy,
			encode = s.encode,
		}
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
	-- Documented gap: without the Value mapping the journal has nothing to apply to.
	local result = journal.applyReceipt({ purchaseKey = "p1", grant = { Gold = 1 } })
	expect(result == "rejected" and saves == 0, "no item operation yet")
	expect(deepEqual(profile, before), "profile unchanged")
end)

add("source guard: pure, no store calls, and no file under src names it (unwired)", function(s)
	local path = "src/server/ProfileEnvelope.luau"
	local text = s.read(path)
	for _, needle in ipairs({ "require(", "game:", "GetService", "DataStore", "Async", "task." }) do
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
