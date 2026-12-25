--!strict
--[[
	Eldoria - versioned camp record and the Settlement schema-1 migration (issue #131).

	Pure, unwired, Lune tests only: no requires, no Roblox services, no import side effects, nothing is
	saved and there is no flag. Settlement and Hideout are injected as arguments and stay unchanged. All
	numbers are provisional until #12 and #20.

	Record (schema 1):
	  { schema = 1, revision, level = 1,
	    stash = { tierId = "stash.t1", capacity, overflow = true?, instances },
	    upgrades = { ["camp.workbench.N"] = { source = "settlement-v1" } },
	    ledger,
	    hideout = { stage, revision, ledger }?,
	    legacy = { section = <unknown v1 section fields>, stash = <unknown v1 stash fields> } }
	Instance and ledger entries keep their v1 shape (unknown fields stay in place). There is no placed,
	land or tabs field in this slice.

	hideout is the purchased hideout state in the shape of Hideout.validate, which decides what is valid
	(unknown fields are refused). Absent means Hideout.new(). Absent is the canonical form: fromSettlement
	never writes a state equal to Hideout.new(), an explicit one is accepted on read, and toSettlement
	returns Hideout.new() for both. From the campfire on, stash.capacity must be the grid size of the stage;
	for "none" any legal capacity stays allowed.

	Contract
	  * fromSettlement(Settlement, section, Hideout?, hideoutState?): { ok = true, camp } or { ok = false,
	    quarantine, code, detail }. The version is checked first, then Settlement.validate, then the hideout
	    state, then a deep copy and the invariant against the source. No normalize, no repair, never throws;
	    the inputs are never mutated and never returned by reference.
	  * toSettlement(Settlement, camp, Hideout?): the inverse, { ok = true, section, hideout }. v1 has no
	    place for the hideout, so it is returned next to the section (nil only when the camp has none and
	    Hideout was not passed). Whatever else v1 cannot hold (level above 1, upgrades other than a
	    contiguous workbench, another tier, unknown camp fields) is "not-representable-v1" and is never
	    dropped silently.
	  * checkInvariant(camp, sourceSection?, Hideout?): (ok, code?, detail?) over a bounded walk. Without a
	    hideout it is not stricter than Settlement.validate. With a source, every instanceId keeps
	    (itemId, quantity, secured).
	  * Hideout codes: "malformed-hideout" and "hideout-capacity" are defects of the data.
	    "hideout-unavailable" is not: there is a hideout state but Hideout was not passed, so nothing can be
	    said about it. It is refused with quarantine = false.
]]

export type Failure = { ok: false, quarantine: boolean, code: string, detail: string }

local CampRecord = {}

CampRecord.SCHEMA = 1
CampRecord.TIER_ID = "stash.t1"
CampRecord.UPGRADE_SOURCE = "settlement-v1"
CampRecord.WORKBENCH_PREFIX = "camp.workbench."
-- v1 walk is 12 tables deep and 16384 visits; the record adds one table level (legacy) and at most 11
-- nodes (level, upgrades with three entries, tierId, legacy tables), so the bounds are a little larger.
-- A full hideout adds its table, stage, revision, ledger and 32 entries of 4 nodes (a test pins the sum).
CampRecord.HIDEOUT_VISITS = 4 + 32 * 4
CampRecord.MAX_WALK_DEPTH = 14
CampRecord.MAX_WALK_VISITS = 16384 + 64 + CampRecord.HIDEOUT_VISITS
CampRecord.HIDEOUT_UNAVAILABLE = "hideout-unavailable"

local MAX_QUANTITY = 1000000000
local MAX_CAPACITY = 1000
local MAX_LEDGER = 32
local MAX_WORKBENCH = 3

local SECTION_KNOWN: { [string]: boolean } =
	{ SchemaVersion = true, revision = true, workbenchLevel = true, stash = true, ledger = true }
local STASH_KNOWN: { [string]: boolean } = { capacity = true, instances = true, overflow = true }
local CAMP_KNOWN: { [string]: boolean } = {
	schema = true,
	revision = true,
	level = true,
	stash = true,
	upgrades = true,
	ledger = true,
	hideout = true,
	legacy = true,
}
local CAMP_STASH_KNOWN: { [string]: boolean } =
	{ tierId = true, capacity = true, overflow = true, instances = true }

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

local function isInteger(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge and n % 1 == 0
end

local function isList(t: any): boolean
	if type(t) ~= "table" then
		return false
	end
	local count = 0
	for _ in pairs(t) do
		count += 1
	end
	return count == #t
end

local function fail(code: string, detail: string, quarantine: boolean?): any
	return { ok = false, quarantine = quarantine ~= false, code = code, detail = detail }
end

-- A failed invariant as a result; a missing dependency says nothing about the data.
local function invariantFailure(code: any, detail: any): any
	return fail(tostring(code), tostring(detail), code ~= CampRecord.HIDEOUT_UNAVAILABLE)
end

-- (ok, code, detail) for a present hideout state; the capacity is not checked here.
local function checkHideout(Hideout: any, state: any): (boolean, string?, string?)
	if type(Hideout) ~= "table" then
		return false, CampRecord.HIDEOUT_UNAVAILABLE, "a hideout state needs the Hideout module"
	end
	local valid, why = Hideout.validate(state)
	if not valid then
		return false, "malformed-hideout", tostring(why)
	end
	return true, nil, nil
end

local function isNewHideout(Hideout: any, state: any): boolean
	local new = Hideout.new()
	return state.stage == new.stage and state.revision == new.revision and #state.ledger == #new.ledger
end

-- Bounded walk, no visited set (depth catches cycles, the budget catches fan-out): (ok, detail).
local function boundedWalk(root: any): (boolean, string?)
	local visits = 0
	local detail: string? = nil
	local function visit(value: any, depth: number): boolean
		visits += 1
		if visits > CampRecord.MAX_WALK_VISITS then
			detail = "visit budget exceeded"
			return false
		end
		if type(value) ~= "table" then
			return true
		end
		if depth > CampRecord.MAX_WALK_DEPTH then
			detail = "depth bound exceeded"
			return false
		end
		for k, v in pairs(value) do
			local kt = type(k)
			if kt ~= "string" and kt ~= "number" and kt ~= "boolean" then
				detail = "non-scalar table key"
				return false
			end
			if not visit(v, depth + 1) then
				return false
			end
		end
		return true
	end
	if visit(root, 1) then
		return true, nil
	end
	return false, detail
end

-- Contiguous workbench level of an upgrades table: (level, nil) or (nil, detail). 0 when none.
local function workbenchLevel(upgrades: any): (number?, string?)
	local seen: { [number]: boolean } = {}
	local count = 0
	for id in pairs(upgrades) do
		if type(id) ~= "string" then
			return nil, "upgrade id is not a string"
		end
		local digits = string.match(id, "^camp%.workbench%.(%d+)$")
		if digits ~= nil then
			local n = tonumber(digits)
			if n ~= nil and CampRecord.WORKBENCH_PREFIX .. string.format("%d", n) == id then
				seen[n] = true
				count += 1
			end
		end
	end
	for i = 1, count do
		if not seen[i] then
			return nil, "workbench upgrades are not contiguous from 1"
		end
	end
	return count, nil
end

local function checkInner(camp: any, source: any, Hideout: any): (boolean, string?, string?)
	if type(camp) ~= "table" then
		return false, "malformed-camp", "camp is not a table"
	end
	if camp.schema ~= CampRecord.SCHEMA then
		return false, "unsupported-version", "camp.schema must be 1"
	end
	local walked, why = boundedWalk(camp)
	if not walked then
		return false, "walk-bound", tostring(why)
	end
	if not isInteger(camp.revision) or camp.revision < 0 then
		return false, "malformed-camp", "revision must be an integer >= 0"
	end
	if not isInteger(camp.level) or camp.level < 1 then
		return false, "malformed-camp", "level must be an integer >= 1"
	end
	local stash = camp.stash
	if type(stash) ~= "table" then
		return false, "malformed-camp", "stash must be a table"
	end
	if type(stash.tierId) ~= "string" or stash.tierId == "" then
		return false, "malformed-camp", "stash.tierId must be a non-empty string"
	end
	if not isInteger(stash.capacity) or stash.capacity < 1 or stash.capacity > MAX_CAPACITY then
		return false, "malformed-camp", "stash.capacity must be an integer 1.." .. MAX_CAPACITY
	end
	if stash.overflow ~= nil and stash.overflow ~= true then
		return false, "malformed-camp", "stash.overflow must be true or absent"
	end
	if not isList(stash.instances) then
		return false, "malformed-camp", "stash.instances must be a list"
	end
	local limit = if stash.overflow == true then MAX_CAPACITY else stash.capacity
	if #stash.instances > limit then
		return false, "over-capacity", "stash.instances exceeds the capacity"
	end
	local seen: { [string]: boolean } = {}
	local byId: { [string]: any } = {}
	for i, inst in ipairs(stash.instances) do
		if type(inst) ~= "table" then
			return false, "malformed-instance", "instances[" .. i .. "] is not a record"
		end
		if type(inst.instanceId) ~= "string" or inst.instanceId == "" then
			return false, "malformed-instance", "instances[" .. i .. "].instanceId must be a non-empty string"
		end
		if seen[inst.instanceId] then
			return false, "duplicate-instance", "instances[" .. i .. "] repeats an instanceId"
		end
		seen[inst.instanceId] = true
		byId[inst.instanceId] = inst
		if type(inst.itemId) ~= "string" or inst.itemId == "" then
			return false, "malformed-instance", "instances[" .. i .. "].itemId must be a non-empty string"
		end
		if not isInteger(inst.quantity) or inst.quantity < 1 or inst.quantity > MAX_QUANTITY then
			return false,
				"bad-quantity",
				"instances[" .. i .. "].quantity must be an integer 1.." .. MAX_QUANTITY
		end
		if type(inst.secured) ~= "boolean" then
			return false, "malformed-instance", "instances[" .. i .. "].secured must be a boolean"
		end
	end
	if not isList(camp.ledger) then
		return false, "malformed-camp", "ledger must be a list"
	end
	if #camp.ledger > MAX_LEDGER then
		return false, "ledger-too-long", "ledger exceeds " .. MAX_LEDGER .. " entries"
	end
	for i, entry in ipairs(camp.ledger) do
		if
			type(entry) ~= "table"
			or type(entry.opId) ~= "string"
			or type(entry.kind) ~= "string"
			or not isInteger(entry.expectedRevision)
		then
			return false, "malformed-ledger", "ledger[" .. i .. "] is malformed"
		end
	end
	if type(camp.upgrades) ~= "table" then
		return false, "malformed-camp", "upgrades must be a table"
	end
	for id, entry in pairs(camp.upgrades) do
		if type(id) ~= "string" or type(entry) ~= "table" then
			return false, "malformed-camp", "upgrades entries must be records keyed by string"
		end
	end
	local level, levelWhy = workbenchLevel(camp.upgrades)
	if level == nil then
		return false, "workbench-gap", tostring(levelWhy)
	end
	if camp.legacy ~= nil and type(camp.legacy) ~= "table" then
		return false, "malformed-camp", "legacy must be a table"
	end
	if camp.hideout ~= nil then
		local valid, code, detail = checkHideout(Hideout, camp.hideout)
		if not valid then
			return false, code, detail
		end
		local width, height = Hideout.grid(camp.hideout.stage)
		if width ~= nil and stash.capacity ~= width * height then
			return false, "hideout-capacity", "stash.capacity is not the grid size of the hideout stage"
		end
	end

	if source ~= nil then
		if type(source) ~= "table" or type(source.stash) ~= "table" or not isList(source.stash.instances) then
			return false, "source-mismatch", "source is not a settlement section"
		end
		if camp.revision ~= source.revision or level ~= source.workbenchLevel then
			return false, "source-mismatch", "revision or workbench level differs from the source"
		end
		if
			stash.capacity ~= source.stash.capacity
			or (stash.overflow == true) ~= (source.stash.overflow == true)
		then
			return false, "source-mismatch", "capacity or overflow differs from the source"
		end
		if #source.stash.instances ~= #stash.instances then
			return false, "source-mismatch", "instance count differs from the source"
		end
		for _, src in ipairs(source.stash.instances) do
			local mine = if type(src) == "table" then byId[src.instanceId] else nil
			if
				mine == nil
				or mine.itemId ~= src.itemId
				or mine.quantity ~= src.quantity
				or mine.secured ~= src.secured
			then
				return false, "source-mismatch", "an instance differs from or is missing in the source"
			end
		end
		if not isList(source.ledger) or #source.ledger ~= #camp.ledger then
			return false, "source-mismatch", "ledger length differs from the source"
		end
		for i, src in ipairs(source.ledger) do
			local mine = camp.ledger[i]
			if
				mine.opId ~= src.opId
				or mine.kind ~= src.kind
				or mine.expectedRevision ~= src.expectedRevision
			then
				return false, "source-mismatch", "ledger[" .. i .. "] differs from the source"
			end
		end
	end
	return true, nil, nil
end

function CampRecord.checkInvariant(camp: any, sourceSection: any?, Hideout: any?): (boolean, string?, string?)
	local called, ok, code, detail = pcall(checkInner, camp, sourceSection, Hideout)
	if not called then
		return false, "internal-error", tostring(ok)
	end
	return ok, code, detail
end

function CampRecord.fromSettlement(Settlement: any, section: any, Hideout: any?, hideoutState: any?): any
	local called, result = pcall(function(): any
		if type(section) ~= "table" then
			return fail("malformed-section", "section is not a table")
		end
		if section.SchemaVersion ~= 1 then
			return fail("unsupported-version", "SchemaVersion must be 1")
		end
		local valid, reason = Settlement.validate(section)
		if not valid then
			return fail("malformed-section", tostring(reason))
		end
		local hideout: any = nil
		if hideoutState ~= nil then
			local hideoutOk, code, detail = checkHideout(Hideout, hideoutState)
			if not hideoutOk then
				return invariantFailure(code, detail)
			end
			hideout = if isNewHideout(Hideout, hideoutState) then nil else deepCopy(hideoutState)
		end
		local src = deepCopy(section)
		local legacySection: { [any]: any } = {}
		for k, v in pairs(src) do
			if not (type(k) == "string" and SECTION_KNOWN[k]) then
				legacySection[k] = v
			end
		end
		local legacyStash: { [any]: any } = {}
		for k, v in pairs(src.stash) do
			if not (type(k) == "string" and STASH_KNOWN[k]) then
				legacyStash[k] = v
			end
		end
		local upgrades: { [string]: any } = {}
		for n = 1, src.workbenchLevel do
			upgrades[CampRecord.WORKBENCH_PREFIX .. n] = { source = CampRecord.UPGRADE_SOURCE }
		end
		local camp: any = {
			schema = CampRecord.SCHEMA,
			revision = src.revision,
			level = 1,
			stash = {
				tierId = CampRecord.TIER_ID,
				capacity = src.stash.capacity,
				overflow = if src.stash.overflow == true then true else nil,
				instances = src.stash.instances,
			},
			upgrades = upgrades,
			ledger = src.ledger,
			hideout = hideout,
			legacy = { section = legacySection, stash = legacyStash },
		}
		local ok, code, detail = CampRecord.checkInvariant(camp, section, Hideout)
		if not ok then
			return invariantFailure(code, detail)
		end
		return { ok = true, camp = camp }
	end)
	if not called then
		return fail("internal-error", tostring(result))
	end
	return result
end

function CampRecord.toSettlement(Settlement: any, camp: any, Hideout: any?): any
	local called, result = pcall(function(): any
		local ok, code, detail = CampRecord.checkInvariant(camp, nil, Hideout)
		if not ok then
			return invariantFailure(code, detail)
		end
		local function notRepresentable(why: string): any
			return fail("not-representable-v1", why, false)
		end
		if camp.level ~= 1 then
			return notRepresentable("level above 1")
		end
		for k in pairs(camp) do
			if not (type(k) == "string" and CAMP_KNOWN[k]) then
				return notRepresentable("unknown camp field")
			end
		end
		for k in pairs(camp.stash) do
			if not (type(k) == "string" and CAMP_STASH_KNOWN[k]) then
				return notRepresentable("unknown camp stash field")
			end
		end
		if camp.stash.tierId ~= CampRecord.TIER_ID then
			return notRepresentable("stash tier other than " .. CampRecord.TIER_ID)
		end
		local level = workbenchLevel(camp.upgrades) :: number
		local upgradeCount = 0
		for _, entry in pairs(camp.upgrades) do
			upgradeCount += 1
			local fields = 0
			for _ in pairs(entry) do
				fields += 1
			end
			if fields ~= 1 or entry.source ~= CampRecord.UPGRADE_SOURCE then
				return notRepresentable("upgrade entry v1 cannot hold")
			end
		end
		if level < 1 or level > MAX_WORKBENCH or upgradeCount ~= level then
			return notRepresentable("upgrades other than a workbench 1.." .. MAX_WORKBENCH)
		end
		local legacy = camp.legacy
		local legacySection: any = {}
		local legacyStash: any = {}
		if legacy ~= nil then
			for k in pairs(legacy) do
				if k ~= "section" and k ~= "stash" then
					return notRepresentable("unknown legacy field")
				end
			end
			if legacy.section ~= nil and type(legacy.section) ~= "table" then
				return notRepresentable("legacy.section is not a table")
			end
			if legacy.stash ~= nil and type(legacy.stash) ~= "table" then
				return notRepresentable("legacy.stash is not a table")
			end
			legacySection = legacy.section or {}
			legacyStash = legacy.stash or {}
		end
		local out: any = deepCopy(legacySection)
		for k in pairs(legacySection) do
			if type(k) == "string" and SECTION_KNOWN[k] then
				return notRepresentable("legacy.section collides with " .. k)
			end
		end
		local outStash: any = deepCopy(legacyStash)
		for k in pairs(legacyStash) do
			if type(k) == "string" and STASH_KNOWN[k] then
				return notRepresentable("legacy.stash collides with " .. k)
			end
		end
		outStash.capacity = camp.stash.capacity
		outStash.instances = deepCopy(camp.stash.instances)
		outStash.overflow = if camp.stash.overflow == true then true else nil
		out.SchemaVersion = 1
		out.revision = camp.revision
		out.workbenchLevel = level
		out.stash = outStash
		out.ledger = deepCopy(camp.ledger)
		local valid, reason = Settlement.validate(out)
		if not valid then
			return notRepresentable("v1 rejects the section: " .. tostring(reason))
		end
		local hideout: any = deepCopy(camp.hideout)
		if hideout == nil and type(Hideout) == "table" then
			hideout = Hideout.new()
		end
		return { ok = true, section = out, hideout = hideout }
	end)
	if not called then
		return fail("internal-error", tostring(result))
	end
	return result
end

return CampRecord
