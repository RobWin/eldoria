--!strict
--[[
	Eldoria - versioned player profile envelope (UNWIRED; issue #12). Status and gaps:
	docs/evaluation/TRANSACTION-SPEC.md section 7.4.

	Pure: no requires, no Roblox services, no import side effects. Nothing is loaded or saved here and
	saves stay OFF. Every other module is injected.

	Profile (schema 1), one flat table:
	  { SchemaVersion = 1,
	    <legacy v1 fields: Inventory, Race, EquippedTools, Position, SavedAt and unknown ones, unchanged>,
	    camp = <camp record, the ONE durable stash>,
	    Tx = <transaction section of the core> }
	`settlement` (the old stash section) is moved into `camp` on import and must not exist in a profile.
	`Value` is the key of the journal's count ledger. How it maps onto the v1 Inventory is open, so a
	profile that has it is refused: it would be a second item authority.

	new({ campRecord, settlement, hideout, core, validateLegacy, encode }) -> envelope
	  hideout                             checks the hideout state inside `camp` (absent = nothing bought)
	  validateLegacy(record) -> boolean   shape check of the v1 fields (the load gate's)
	  encode(value) -> string             the store's serializer (JSON)

	envelope.create() -> { ok = true, profile }          a NEW player only, never after a failed load
	envelope.importLegacy(record) -> { ok = true, profile }   a stored v1 record (no version field)
	envelope.check(profile) -> { ok = true }             after a load
	envelope.checkSave(profile) -> { ok = true, bytes }  directly before a save
	Failure: { ok = false, quarantine, code, detail }. quarantine = true means the data itself is not
	acceptable: keep the stored record as it is, do not save over it, do not start with an empty one.
	No function throws, repairs, or changes its input; results share no table with the input.

	The transaction section is checked without a clock; records from the future are refused by the
	journal when it binds. A save stores the live table as it is when it lands, so checkSave only holds
	for the state it saw.
]]

local ProfileEnvelope = {}

ProfileEnvelope.SCHEMA_VERSION = 1
ProfileEnvelope.CAMP_KEY = "camp"
ProfileEnvelope.SETTLEMENT_KEY = "settlement"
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
local SECTION = ProfileEnvelope.SECTION_KEY
local VALUE = ProfileEnvelope.VALUE_KEY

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

function ProfileEnvelope.new(deps: any): any
	local campRecord, settlement, core = deps.campRecord, deps.settlement, deps.core
	local hideout = deps.hideout
	local validateLegacy, encode = deps.validateLegacy, deps.encode
	assert(type(campRecord) == "table" and type(settlement) == "table", "camp modules are required")
	assert(type(hideout) == "table", "hideout is required")
	assert(type(core) == "table", "core is required")
	assert(type(validateLegacy) == "function", "validateLegacy is required")
	assert(type(encode) == "function", "encode is required")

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
		if profile[VALUE] ~= nil then
			return fail("unmapped-value", "Value has no mapping onto the inventory yet")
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

	-- `legacy` is a checked private copy without reserved keys; it becomes the profile.
	local function build(legacy: any, stash: any): any
		local migrated = campRecord.fromSettlement(settlement, stash, hideout)
		if migrated.ok ~= true then
			return fail("invalid-settlement", tostring(migrated.code) .. ": " .. tostring(migrated.detail))
		end
		legacy[VERSION] = ProfileEnvelope.SCHEMA_VERSION
		legacy[CAMP] = migrated.camp
		legacy[SECTION] = core.newSection()
		local result = check(legacy)
		return if result.ok then { ok = true, profile = legacy } else result
	end

	function envelope.create(): any
		return guarded(function(): any
			return build({}, settlement.normalize(nil))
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
			for _, key in ipairs({ CAMP, SECTION, VALUE }) do
				if record[key] ~= nil then
					return fail("reserved-key", "a v1 record must not have " .. key)
				end
			end
			local legacy = deepCopy(record)
			local stash = legacy[SETTLEMENT]
			legacy[SETTLEMENT] = nil
			-- Only an ABSENT section gets the default; an incomplete one is refused, not filled up.
			return build(legacy, if stash == nil then settlement.normalize(nil) else stash)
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
