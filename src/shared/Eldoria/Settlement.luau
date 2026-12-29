--!strict
--[[
	Eldoria - Settlement stash and first upgrade (pure, PROVISIONAL; issue #2).

	No Roblox services, no require of other modules. Its only caller is SettlementSession (session-only),
	which keeps the section WITHOUT the content of the chest: that lives in the item ledger (ADR 0027 slice 4a).
	withContent puts the stash entries of the ledger into a section for one calculation, withoutContent takes them
	out again, changeOf names the difference between two contents. Nothing is saved, and no
	persisted format is committed to until #12 (persistence authority) and #24/#30 are decided. Save writes are OFF repo-wide.

	Contract
	  * The player inventory passed in is a count table { [itemId] = count }. Every result holds
	    fresh copies (exception: migrate, below); inputs are never mutated. On failure nothing
	    changes. Both authorities (inventory and settlement section) are planned first and returned
	    together, or neither.
	  * Section (provisional, version 1):
	      { SchemaVersion = 1, revision = int, workbenchLevel = int (1..3, starts at 1),
	        stash = { capacity = 20 (max stacks), instances = { { instanceId, itemId, quantity, secured } } },
	        ledger = { compact outcome entries, bounded to the last 32 } }
	    Unknown fields are kept untouched by normalize and by every operation.
	  * Results: { ok = true, inventory, section, replayed } or { ok = false, reason }.
	    Malformed input (wrong types, NaN, infinite, fractional, negative, counts above 1e9) yields
	    ok = false and never throws. Extra reasons: 'quantity-overflow' (withdraw would push an
	    inventory count above 1e9), 'invalid-catalog' (also for a catalog maxStack above 1e9).
	    The only function that may throw is normalize, and only for a section the bounded walk
	    rejects (see Bounded walk); it raises a clear error and does not mutate its input.
	  * Bounded walk: every section is walked before it is read or copied (validate, therefore every
	    operation and migrate; normalize before copying). Depth cap MAX_WALK_DEPTH = 12 (tables), visit
	    budget MAX_WALK_VISITS = 16384 (every table AND every scalar value counts one visit), no
	    visited set (the depth cap catches cycles, the budget catches shared-reference fan-out), table
	    keys are rejected outright (only string/number/boolean keys). Measured legal maximum (1000
	    instances, 32 ledger entries with 7 fields): table depth 4, 5264 visits, so the caps leave
	    about 3x headroom. Unknown fields count against the budget; the budget is the effective size
	    limit for them. A failed walk is 'malformed-section' for operations and validate reason
	    'section exceeds depth/visit bound'. Tables with metatables or throwing __index are out of scope.
	  * Revision: expectedRevision must equal section.revision ('stale-revision'); each success adds 1.
	  * Idempotency: the ledger lives in the same profile record as the section. It is checked FIRST
	    (before the revision check). The same opId with identical parameters returns ok = true,
	    replayed = true and the caller's CURRENT inventory and section as copies; nothing is applied
	    again and nothing is rolled back. The same opId with different parameters is 'op-id-reused'
	    (upgrade compares only kind and expectedRevision). Failed attempts are not recorded.
	    The ledger keeps only the last 32 outcomes; an evicted opId is no longer recognised and could
	    be applied again if its revision still matched (documented limit). opIds are strings of 1 to
	    64 characters; scoping opIds per player is the CALLER's job (there is no player in here).
	  * Deposit is BLOCKED by default ('deposit-not-enabled'). Only items the caller's policy attests
	    as already secured ({ securedItems = { [itemId] = true } }) are accepted; the extraction
	    contract (#1/#3) sets secured, not this module. Settlement-held instances stay secured = true;
	    a stash containing an instance with secured = false is 'malformed-stash' for deposit and
	    withdraw (withdraw checks it after the replay check, so replays still work).
	  * Stack limit comes from the catalog definition maxStack (tools: 1). New instance ids are
	    deterministic: 'stash-' .. opId .. '-' .. n; a clash is 'instance-id-collision' (possible
	    after ledger eviction).
	  * Withdraw takes the LAST instance first, from the end of its quantity, and drops emptied
	    instances. It does not check the player's carrying capacity (owner of that rule: grid/inventory).
	  * Import adds a stash that arrived from another place (ADR 0024), under an id that is applied at
	    most once while it is in the ledger. It is the only operation that may exceed the capacity: the
	    section then carries stash.overflow = true until it fits again, and deposits are refused
	    ('stash-full') while it is above the capacity. Above IMPORT_STACKS the rest of an item goes into
	    one oversized stack, so a valid import never fails for lack of room (see LIMIT OF THE LEDGER).
	  * Upgrade: workbench level 1->2 costs Wood 10 + Stone 5 + 3 gold, 2->3 costs Stone 15 + Herb 5 +
	    6 gold (gold is the item BanditCoin), paid from the player inventory (not the stash). Only the level changes.

	  * migrate returns a SHALLOW copy of the profile when it adds the default section (nested tables
	    of other systems are shared by reference, not copied), the SAME profile reference when the
	    existing section is valid, and the original profile plus an issue when it is malformed.

	  * GRID MODE (optional, hideout stash; injected, this module requires nothing). deposit takes
	    policy.grid = { inventory = GridInventory, width, height, defs = (itemId) -> Def?,
	    classify = (itemId) -> "weapon" | "shield" | nil, caps = { weapon, shield } }. stash.capacity is then
	    W*H cells (the caller stores it; Settlement.gridCapacity). Positions are NOT stored: Settlement.layout
	    re-derives them by first-fit over the instance list each time. A deposit that needs a NEW stack must
	    pack together with all existing stacks, else 'stash-full'; top-ups of existing stacks need no room (the
	    early count refusal is skipped). Weapon/shield stacks above caps are refused ('stash-weapon-cap' /
	    'stash-shield-cap') before anything leaves the inventory. validate, withdraw and import never drop,
	    reject or repack: an over-full stash keeps everything, blocks new stacks only, and
	    Settlement.unplaced lists what does not fit (the UI shows it as unplaced). policy.credit = true
	    (a departure packs the backpack into the chest) skips every capacity, cap and grid check; the section then
	    carries stash.overflow = true when above the stack capacity. Without grid mode nothing changes.

	  * LIMIT OF THE LEDGER: a stash holds at most MAX_STACKS entries there, whatever the capacity says. A deposit
	    never plans more. An import stays below it: from IMPORT_STACKS on the rest of an item goes on top of a stack
	    the chest already has, so at most one stack per item is added, and if that is still too much the stacks of
	    the items with the most stacks are folded together. So an arrival is never refused for lack of room.
	  * MARKED STACKS (ADR 0027 slice 4b-2): a ledger entry with attributes is one unit that is not like the others. In a
	    section it is an instance with unique = true. Nothing grows it and nothing folds it, so its attributes survive
	    an import and makeRoom. import takes new ones as `units` = { [itemId] = { attributes, ... } }, only for items
	    with maxStack 1 and at most one per arriving unit. They are created before everything else, also above
	    IMPORT_STACKS, and carry their attributes until changeOf hands them on. How many arrive is the caller's part.
	    withdraw takes marked units first (newest first), then plain stacks (newest first), so a recorded unit is what
	    leaves; without marked units the order is unchanged.
	  * An item whose definition has no usable maxStack is stored with the fallback (99, tools 1). The grid takes no
	    such item, so it stays in the chest until the catalog is repaired; it can still travel.

	Not here: session lock / fencing / durable commit (belongs to #12, persistence store decision
	pending), authority over who may call, and any transport.
]]

export type Instance = { instanceId: string, itemId: string, quantity: number, secured: boolean }
export type LedgerEntry = {
	opId: string,
	kind: string,
	itemId: string?,
	quantity: number?,
	expectedRevision: number,
	ok: boolean,
	revisionAfter: number,
}
export type Result = {
	ok: boolean,
	reason: string?,
	inventory: { [string]: number }?,
	section: any?,
	replayed: boolean?,
}

local Settlement = {}

Settlement.SCHEMA_VERSION = 1
Settlement.STASH_CAPACITY = 20
Settlement.LEDGER_LIMIT = 32
Settlement.MAX_LEVEL = 3
Settlement.MAX_OP_ID_LENGTH = 64
Settlement.IMPORT_STACKS = 500
Settlement.MAX_STACKS = 896 -- the stash limit of the item ledger (mirrored; a test pins it)
Settlement.MAX_IMPORT_UNITS = 128 -- WeaponInstances.MAX_IMPORT_PER_PLAYER (mirrored; a test pins it)

-- Grid-mode record caps for the stash (derived from the per-player record budgets of WeaponInstances; the values are
-- mirrored here because this module requires nothing; a test pins them against the server source).
Settlement.PROFILE_WEAPON_RECORDS = 64 -- WeaponInstances.MAX_RECORDS_PER_PLAYER (held plus stashed)
Settlement.PROFILE_SHIELD_RECORDS = 32 -- WeaponInstances.MAX_SHIELD_RECORDS
Settlement.CARRIED_WEAPONS = 30 -- the larger of backpack and raid loot (provisional, verify with the grid size)
Settlement.CARRIED_SHIELDS = 7
Settlement.WORN_PIECES = 1
Settlement.STASH_WEAPON_CAP = Settlement.PROFILE_WEAPON_RECORDS
	- Settlement.CARRIED_WEAPONS
	- Settlement.WORN_PIECES -- 33
Settlement.STASH_SHIELD_CAP = Settlement.PROFILE_SHIELD_RECORDS
	- Settlement.CARRIED_SHIELDS
	- Settlement.WORN_PIECES -- 24

-- Upgrade cost by current level. Cheap TEST values, to be raised later (#20). BanditCoin is the gold item. The
-- workbench rows of the camp definitions must stay equal (a test pins this).
Settlement.UPGRADE_COSTS = {
	[1] = { Wood = 10, Stone = 5, BanditCoin = 3 },
	[2] = { Stone = 15, Herb = 5, BanditCoin = 6 },
}

local MAX_QUANTITY = 1000000000
local MAX_CAPACITY = 1000
Settlement.MAX_WALK_DEPTH = 12
Settlement.MAX_WALK_VISITS = 16384

local WALK_REASON = "section exceeds depth/visit bound"
local WALK_KEY_REASON = "section has a non-scalar table key"

-- Copies values only (never table keys). Callers must have walked the data first.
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

-- Bounded walk over a settlement section: (ok, reason). No visited set on purpose.
local function boundedWalk(root: any): (boolean, string?)
	local visits = 0
	local maxDepth, maxVisits = Settlement.MAX_WALK_DEPTH, Settlement.MAX_WALK_VISITS
	local reason: string? = nil
	local function visit(value: any, depth: number): boolean
		visits += 1
		if visits > maxVisits then
			reason = WALK_REASON
			return false
		end
		if type(value) ~= "table" then
			return true
		end
		if depth > maxDepth then
			reason = WALK_REASON
			return false
		end
		for k, v in pairs(value) do
			local kt = type(k)
			if kt ~= "string" and kt ~= "number" and kt ~= "boolean" then
				reason = WALK_KEY_REASON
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
	return false, reason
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

local function fail(reason: string): any
	return { ok = false, reason = reason }
end

function Settlement.gridCapacity(width: number, height: number): number
	return width * height
end

-- Grid mode: first-fit packs the instances in list order. Returns (placed, unplaced); placed[instanceId] =
-- { x, y, rotated }, unplaced = the instances (copies) that found no spot. Pure; never changes the instances.
-- Same rules as GridInventory.autoPlace (rows top to bottom, columns left to right, unrotated before rotated, rotate
-- only when canRotate; unknown definition or quantity above maxStack = unplaced), but on a flat occupancy board:
-- autoPlace copies the whole grid per stack and stalls on a full stash.
function Settlement.layout(instances: { any }, grid: any): ({ [string]: any }, { any })
	local width, height = grid.width, grid.height
	local cells: { boolean } = {}
	local function free(x: number, y: number, w: number, h: number): boolean
		if x + w - 1 > width or y + h - 1 > height then
			return false
		end
		for yy = y, y + h - 1 do
			local row = (yy - 1) * width
			for xx = x, x + w - 1 do
				if cells[row + xx] then
					return false
				end
			end
		end
		return true
	end
	local function take(x: number, y: number, w: number, h: number)
		for yy = y, y + h - 1 do
			local row = (yy - 1) * width
			for xx = x, x + w - 1 do
				cells[row + xx] = true
			end
		end
	end
	local placed: { [string]: any } = {}
	local unplaced: { any } = {}
	local used = 0
	local capacity = width * height
	for _, inst in ipairs(instances) do
		local def = grid.defs(inst.itemId)
		local good = type(def) == "table"
			and isInteger(def.width)
			and isInteger(def.height)
			and def.width >= 1
			and def.height >= 1
			and isInteger(def.maxStack)
			and def.maxStack >= 1
			and isInteger(inst.quantity)
			and inst.quantity >= 1
			and inst.quantity <= def.maxStack
			and type(inst.instanceId) == "string"
			and inst.instanceId ~= ""
			and placed[inst.instanceId] == nil
		local spot: any = nil
		if good and used + def.width * def.height <= capacity then
			local rotate = def.canRotate == true and def.width ~= def.height
			for y = 1, height do
				for x = 1, width do
					if free(x, y, def.width, def.height) then
						spot = { x = x, y = y, rotated = false }
					elseif rotate and free(x, y, def.height, def.width) then
						spot = { x = x, y = y, rotated = true }
					end
					if spot then
						break
					end
				end
				if spot then
					break
				end
			end
		end
		if spot then
			if spot.rotated then
				take(spot.x, spot.y, def.height, def.width)
				used += def.width * def.height
			else
				take(spot.x, spot.y, def.width, def.height)
				used += def.width * def.height
			end
			placed[inst.instanceId] = spot
		else
			table.insert(unplaced, deepCopy(inst))
		end
	end
	return placed, unplaced
end

-- The instances of a section that do not fit the grid (display only; nothing is dropped).
function Settlement.unplaced(section: any, grid: any): { any }
	local _, unplaced = Settlement.layout(section.stash.instances, grid)
	return unplaced
end

-- `section` plus the stash entries of the item ledger ({ instanceId, itemId, quantity, attributes? }), as a fresh
-- section. What lies in the chest counts as secured here; the ledger keeps its own flag until slice 4 defines it. An
-- entry with attributes is only marked (unique): the attributes themselves would eat the budget of the bounded walk.
function Settlement.withContent(section: any, entries: { any }): any
	local out = deepCopy(section)
	local instances = table.create(#entries)
	for i, entry in ipairs(entries) do
		instances[i] = {
			instanceId = entry.instanceId,
			itemId = entry.itemId,
			quantity = entry.quantity,
			secured = true,
			unique = if entry.attributes ~= nil then true else nil,
		}
	end
	out.stash.instances = instances
	out.stash.overflow = if #instances > out.stash.capacity then true else nil
	return out
end

-- The section as it is kept: everything but the content.
function Settlement.withoutContent(section: any): any
	local out = table.clone(section)
	out.stash = table.clone(section.stash)
	out.stash.instances = nil
	out.stash.overflow = nil
	return out
end

-- What turns the content `before` into `after`: { grow = { { instanceId, quantity } }, new = { { itemId, quantity,
-- attributes? } }, take = { { instanceId, quantity } } }. A new instance has no id here: the ledger names it.
function Settlement.changeOf(before: { any }, after: { any }): any
	local old: { [string]: any } = {}
	local kept: { [string]: boolean } = {}
	for _, inst in ipairs(before) do
		old[inst.instanceId] = inst
	end
	local change = { grow = {}, new = {}, take = {} }
	for _, inst in ipairs(after) do
		local prev = old[inst.instanceId]
		if prev == nil then
			table.insert(
				change.new,
				{ itemId = inst.itemId, quantity = inst.quantity, attributes = inst.attributes }
			)
		else
			kept[inst.instanceId] = true
			local delta = inst.quantity - prev.quantity
			if delta > 0 then
				table.insert(change.grow, { instanceId = inst.instanceId, quantity = delta })
			elseif delta < 0 then
				table.insert(change.take, { instanceId = inst.instanceId, quantity = -delta })
			end
		end
	end
	for _, inst in ipairs(before) do
		if not kept[inst.instanceId] then
			table.insert(change.take, { instanceId = inst.instanceId, quantity = inst.quantity })
		end
	end
	return change
end

local function countClass(instances: { any }, grid: any, class: string): number
	local n = 0
	for _, inst in ipairs(instances) do
		if grid.classify(inst.itemId) == class then
			n += 1
		end
	end
	return n
end

local function defaultSection(): any
	return {
		SchemaVersion = Settlement.SCHEMA_VERSION,
		revision = 0,
		workbenchLevel = 1,
		stash = { capacity = Settlement.STASH_CAPACITY, instances = {} },
		ledger = {},
	}
end

-- Fills missing parts with defaults; unknown fields stay untouched; wrong-typed present values are
-- NOT repaired (validate reports them). Never mutates the input. Raises an error (without touching
-- the input) only when the bounded walk rejects the section.
function Settlement.normalize(section: any): any
	if type(section) ~= "table" then
		return defaultSection()
	end
	local walked, walkReason = boundedWalk(section)
	if not walked then
		error("Settlement.normalize: " .. tostring(walkReason), 2)
	end
	local out = deepCopy(section)
	local defaults = defaultSection()
	for _, key in ipairs({ "SchemaVersion", "revision", "workbenchLevel", "ledger" }) do
		if out[key] == nil then
			out[key] = defaults[key]
		end
	end
	if out.stash == nil then
		out.stash = defaults.stash
	elseif type(out.stash) == "table" then
		if out.stash.capacity == nil then
			out.stash.capacity = defaults.stash.capacity
		end
		if out.stash.instances == nil then
			out.stash.instances = defaults.stash.instances
		end
	end
	return out
end

-- Returns ok, reason (reason is a short diagnostic when not ok).
function Settlement.validate(section: any): (boolean, string?)
	if type(section) ~= "table" then
		return false, "section is not a table"
	end
	local walked, walkReason = boundedWalk(section)
	if not walked then
		return false, walkReason
	end
	if section.SchemaVersion ~= Settlement.SCHEMA_VERSION then
		return false, "SchemaVersion must be 1"
	end
	if not isInteger(section.revision) or section.revision < 0 then
		return false, "revision must be an integer >= 0"
	end
	if
		not isInteger(section.workbenchLevel)
		or section.workbenchLevel < 1
		or section.workbenchLevel > Settlement.MAX_LEVEL
	then
		return false, "workbenchLevel must be an integer 1..3"
	end
	local stash = section.stash
	if type(stash) ~= "table" then
		return false, "stash must be a table"
	end
	if not isInteger(stash.capacity) or stash.capacity < 1 or stash.capacity > MAX_CAPACITY then
		return false, "stash.capacity must be an integer 1.." .. MAX_CAPACITY
	end
	if not isList(stash.instances) then
		return false, "stash.instances must be a list"
	end
	if stash.overflow ~= nil and stash.overflow ~= true then
		return false, "stash.overflow must be true or absent"
	end
	if #stash.instances > (if stash.overflow then MAX_CAPACITY else stash.capacity) then
		return false, "stash.instances exceeds stash.capacity"
	end
	local seen: { [string]: boolean } = {}
	for i, inst in ipairs(stash.instances) do
		if type(inst) ~= "table" then
			return false, "stash.instances[" .. i .. "] is not a record"
		end
		if type(inst.instanceId) ~= "string" or inst.instanceId == "" or seen[inst.instanceId] then
			return false, "stash.instances[" .. i .. "].instanceId must be a unique non-empty string"
		end
		seen[inst.instanceId] = true
		if type(inst.itemId) ~= "string" or inst.itemId == "" then
			return false, "stash.instances[" .. i .. "].itemId must be a non-empty string"
		end
		if not isInteger(inst.quantity) or inst.quantity < 1 or inst.quantity > MAX_QUANTITY then
			return false, "stash.instances[" .. i .. "].quantity must be an integer 1.." .. MAX_QUANTITY
		end
		if type(inst.secured) ~= "boolean" then
			return false, "stash.instances[" .. i .. "].secured must be a boolean"
		end
	end
	if not isList(section.ledger) then
		return false, "ledger must be a list"
	end
	if #section.ledger > Settlement.LEDGER_LIMIT then
		return false, "ledger exceeds " .. Settlement.LEDGER_LIMIT .. " entries"
	end
	for i, entry in ipairs(section.ledger) do
		if
			type(entry) ~= "table"
			or type(entry.opId) ~= "string"
			or type(entry.kind) ~= "string"
			or not isInteger(entry.expectedRevision)
		then
			return false, "ledger[" .. i .. "] is malformed"
		end
	end
	return true, nil
end

-- Adds a default settlement section only when profile.settlement is nil (shallow copy of the profile;
-- nested tables of other systems are shared). Never overwrites or repairs an existing section: a valid
-- one returns the SAME profile reference, a malformed one returns it unchanged plus an issue.
-- Idempotent; pure.
function Settlement.migrate(profile: any): { profile: any, issues: { string } }
	local issues: { string } = {}
	if type(profile) ~= "table" then
		table.insert(issues, "profile-not-a-table")
		return { profile = profile, issues = issues }
	end
	if profile.settlement == nil then
		local out = table.clone(profile)
		out.settlement = defaultSection()
		return { profile = out, issues = issues }
	end
	local ok, reason = Settlement.validate(profile.settlement)
	if not ok then
		table.insert(issues, "malformed-settlement: " .. tostring(reason))
	end
	return { profile = profile, issues = issues }
end

local function validateInventory(inv: any): boolean
	if type(inv) ~= "table" then
		return false
	end
	for k, v in pairs(inv) do
		if type(k) ~= "string" or not isInteger(v) or v < 0 or v > MAX_QUANTITY then
			return false
		end
	end
	return true
end

local function validateRequest(req: any, needsItem: boolean): string?
	if type(req) ~= "table" then
		return "invalid-request"
	end
	if type(req.opId) ~= "string" or req.opId == "" or #req.opId > Settlement.MAX_OP_ID_LENGTH then
		return "invalid-op-id"
	end
	if not isInteger(req.expectedRevision) or req.expectedRevision < 0 then
		return "invalid-revision"
	end
	if needsItem then
		if type(req.itemId) ~= "string" or req.itemId == "" then
			return "invalid-item"
		end
		if not isInteger(req.quantity) or req.quantity < 1 or req.quantity > MAX_QUANTITY then
			return "invalid-quantity"
		end
	end
	return nil
end

local function sameParams(entry: any, kind: string, req: any): boolean
	if entry.kind ~= kind or entry.expectedRevision ~= req.expectedRevision then
		return false
	end
	if kind == "upgrade" then
		return true
	end
	return entry.itemId == req.itemId and entry.quantity == req.quantity
end

-- Shared prologue: request, inventory and section validation, ledger (replay) check, revision check.
-- Returns a final result (failure or replay) or nil when the operation may proceed.
local function begin(kind: string, inv: any, section: any, req: any): any?
	local reqReason = validateRequest(req, kind ~= "upgrade")
	if reqReason then
		return fail(reqReason)
	end
	if not validateInventory(inv) then
		return fail("malformed-inventory")
	end
	if not Settlement.validate(section) then
		return fail("malformed-section")
	end
	for _, entry in ipairs(section.ledger) do
		if entry.opId == req.opId then
			if sameParams(entry, kind, req) then
				return { ok = true, inventory = deepCopy(inv), section = deepCopy(section), replayed = true }
			end
			return fail("op-id-reused")
		end
	end
	if req.expectedRevision ~= section.revision then
		return fail("stale-revision")
	end
	return nil
end

-- Resolves maxStack for an item: (maxStack, nil) or (nil, reason).
local function maxStackOf(catalog: any, itemId: string): (number?, string?)
	if type(catalog) ~= "function" then
		return nil, "invalid-catalog"
	end
	local ok, def = pcall(catalog, itemId)
	if not ok then
		return nil, "invalid-catalog"
	end
	if type(def) ~= "table" then
		return nil, "unknown-item"
	end
	local maxStack = def.maxStack
	if type(maxStack) == "number" and (maxStack :: number) > MAX_QUANTITY then
		return nil, "invalid-catalog"
	end
	if not isInteger(maxStack) or (maxStack :: number) < 1 then
		maxStack = if def.Type == "Tool" then 1 else 99
	end
	return maxStack :: number, nil
end

-- Builds the new section: deep copy, caller mutates through `apply`, then revision and ledger.
local function commit(section: any, req: any, kind: string, apply: (any) -> ()): any
	local out = deepCopy(section)
	apply(out)
	local entry: any = {
		opId = req.opId,
		kind = kind,
		expectedRevision = req.expectedRevision,
		ok = true,
		revisionAfter = section.revision + 1,
	}
	if kind ~= "upgrade" then
		entry.itemId = req.itemId
		entry.quantity = req.quantity
	end
	table.insert(out.ledger, entry)
	while #out.ledger > Settlement.LEDGER_LIMIT do
		table.remove(out.ledger, 1)
	end
	out.revision = section.revision + 1
	return out
end

local function safe(fn: () -> any): any
	local ok, result = pcall(fn)
	if ok then
		return result
	end
	return fail("internal-error")
end

function Settlement.deposit(inv: any, section: any, req: any, catalog: any, policy: any): any
	return safe(function()
		local done = begin("deposit", inv, section, req)
		if done then
			return done
		end
		if policy == nil then
			return fail("deposit-not-enabled")
		end
		if type(policy) ~= "table" or type(policy.securedItems) ~= "table" then
			return fail("invalid-policy")
		end
		if policy.securedItems[req.itemId] ~= true then
			return fail("deposit-not-enabled")
		end
		local maxStack, why = maxStackOf(catalog, req.itemId)
		if maxStack == nil then
			return fail(why :: string)
		end
		for _, inst in ipairs(section.stash.instances) do
			if inst.secured ~= true then
				return fail("malformed-stash")
			end
		end
		if (inv[req.itemId] or 0) < req.quantity then
			return fail("insufficient-inventory")
		end

		local grid = if policy.credit == true then nil else policy.grid
		local credit = policy.credit == true
		if grid == nil and not credit and #section.stash.instances > section.stash.capacity then
			return fail("stash-full") -- after an import: nothing more until it fits again
		end

		-- Plan on a copy of the instance list; nothing is committed until the whole quantity fits.
		local instances: { any } = deepCopy(section.stash.instances)
		local ids: { [string]: boolean } = {}
		for _, inst in ipairs(instances) do
			ids[inst.instanceId] = true
		end
		local remaining: number = req.quantity
		for _, inst in ipairs(instances) do
			if remaining == 0 then
				break
			end
			if inst.itemId == req.itemId and not inst.unique then
				local space = (maxStack :: number) - inst.quantity
				if space > 0 then
					local take = math.min(space, remaining)
					inst.quantity += take
					remaining -= take
				end
			end
		end
		local n = 0
		local newStacks = 0
		while remaining > 0 do
			if grid == nil and not credit and #instances >= section.stash.capacity then
				return fail("stash-full")
			end
			if not credit and #instances >= Settlement.MAX_STACKS then
				return fail("stash-full")
			end
			n += 1
			newStacks += 1
			local instanceId = "stash-" .. req.opId .. "-" .. n
			if ids[instanceId] then
				return fail("instance-id-collision")
			end
			ids[instanceId] = true
			local take = math.min(maxStack :: number, remaining)
			table.insert(
				instances,
				{ instanceId = instanceId, itemId = req.itemId, quantity = take, secured = true }
			)
			remaining -= take
		end
		if grid ~= nil and newStacks > 0 then
			local class = grid.classify(req.itemId)
			if class ~= nil then
				local cap = if class == "weapon" then grid.caps.weapon else grid.caps.shield
				if countClass(instances, grid, class) > cap then
					return fail(if class == "weapon" then "stash-weapon-cap" else "stash-shield-cap")
				end
			end
			local _, unplaced = Settlement.layout(instances, grid)
			if #unplaced > 0 then
				return fail("stash-full")
			end
		end

		local newInv = deepCopy(inv)
		newInv[req.itemId] -= req.quantity
		if newInv[req.itemId] == 0 then
			newInv[req.itemId] = nil
		end
		local newSection = commit(section, req, "deposit", function(out)
			out.stash.instances = instances
			if credit and #instances > out.stash.capacity then
				out.stash.overflow = true
			end
		end)
		return { ok = true, inventory = newInv, section = newSection, replayed = false }
	end)
end

function Settlement.withdraw(inv: any, section: any, req: any, catalog: any): any
	return safe(function()
		local done = begin("withdraw", inv, section, req)
		if done then
			return done
		end
		local maxStack, why = maxStackOf(catalog, req.itemId)
		if maxStack == nil then
			return fail(why :: string)
		end
		for _, inst in ipairs(section.stash.instances) do
			if inst.secured ~= true then
				return fail("malformed-stash")
			end
		end

		local instances: { any } = deepCopy(section.stash.instances)
		local held = 0
		for _, inst in ipairs(instances) do
			if inst.itemId == req.itemId then
				held += inst.quantity
			end
		end
		if held < req.quantity then
			return fail("insufficient-stash")
		end
		if (inv[req.itemId] or 0) + req.quantity > MAX_QUANTITY then
			return fail("quantity-overflow")
		end
		local remaining: number = req.quantity
		-- Marked units leave first (newest first), then plain stacks (newest first). Without marked units this is
		-- the single backward pass it always was.
		for _, markedPass in { true, false } do
			for i = #instances, 1, -1 do
				if remaining == 0 then
					break
				end
				local inst = instances[i]
				if inst.itemId == req.itemId and (inst.unique == true) == markedPass then
					local take = math.min(inst.quantity, remaining)
					inst.quantity -= take
					remaining -= take
					if inst.quantity == 0 then
						table.remove(instances, i)
					end
				end
			end
		end

		local newInv = deepCopy(inv)
		newInv[req.itemId] = (newInv[req.itemId] or 0) + req.quantity
		local newSection = commit(section, req, "withdraw", function(out)
			out.stash.instances = instances
			if #instances <= out.stash.capacity then
				out.stash.overflow = nil
			end
		end)
		return { ok = true, inventory = newInv, section = newSection, replayed = false }
	end)
end

-- Folds stacks of the items with the most stacks into the first one of that item until at most `limit` are left.
-- Marked stacks count towards the limit, but they are neither folded nor folded into.
local function foldStacks(instances: { any }, limit: number)
	while #instances > limit do
		local stacks: { [string]: number } = {}
		local most: string? = nil
		for _, inst in ipairs(instances) do
			if inst.unique then
				continue
			end
			local n = (stacks[inst.itemId] or 0) + 1
			stacks[inst.itemId] = n
			if most == nil or n > stacks[most :: string] then
				most = inst.itemId
			end
		end
		if most == nil or stacks[most :: string] < 2 then
			return -- only marked stacks, or as many different items as other entries: nothing left to fold
		end
		local first: any = nil
		for _, inst in ipairs(instances) do
			if inst.itemId == most and not inst.unique then
				first = inst
				break
			end
		end
		for i = #instances, 1, -1 do
			local inst = instances[i]
			if #instances <= limit then
				break
			elseif inst.itemId == most and inst ~= first and not inst.unique then
				first.quantity += inst.quantity
				table.remove(instances, i)
			end
		end
	end
end

-- A copy of `section` (with content) that leaves room for `room` more stacks: a departure packs the whole backpack.
function Settlement.makeRoom(section: any, room: number): any
	local out = deepCopy(section)
	foldStacks(out.stash.instances, Settlement.MAX_STACKS - room)
	return out
end

-- Adds items = { [itemId] = count } that arrived from another place. Returns { ok, section, replayed } or
-- { ok = false, reason }; may exceed the capacity (see the header). `units` (optional) = { [itemId] = { attributes } }:
-- which of the arriving units become marked stacks. They are part of `items`, not extra.
function Settlement.import(section: any, items: any, opId: any, catalog: any, units: any?): any
	return safe(function()
		if type(opId) ~= "string" or opId == "" or #opId > Settlement.MAX_OP_ID_LENGTH then
			return fail("invalid-op-id")
		end
		if not validateInventory(items) then
			return fail("malformed-inventory")
		end
		if not Settlement.validate(section) then
			return fail("malformed-section")
		end
		for _, entry in ipairs(section.ledger) do
			if entry.kind == "import" and entry.opId == opId then
				return { ok = true, section = deepCopy(section), replayed = true }
			end
		end
		local ids: { string } = {}
		for itemId, count in pairs(items) do
			if count > 0 then
				table.insert(ids, itemId)
			end
		end
		table.sort(ids)

		local instances: { any } = deepCopy(section.stash.instances)
		local n = 0
		local marked: { [string]: number } = {}
		for itemId, list in pairs(units or {}) do
			if not isList(list) or #list > (items[itemId] or 0) then
				return fail("malformed-units")
			end
			marked[itemId] = #list
		end
		for _, itemId in ipairs(ids) do
			if (marked[itemId] or 0) > 0 then
				local limit, why = maxStackOf(catalog, itemId)
				if limit ~= 1 then
					return fail(why or "malformed-units")
				end
				for _, attributes in ipairs((units :: any)[itemId]) do
					n += 1
					table.insert(instances, {
						instanceId = "import-" .. opId .. "-" .. n,
						itemId = itemId,
						quantity = 1,
						secured = true,
						unique = true,
						attributes = deepCopy(attributes),
					})
				end
			end
		end
		for _, itemId in ipairs(ids) do
			local limit, why = maxStackOf(catalog, itemId)
			if limit == nil then
				return fail(why :: string)
			end
			local maxStack = limit :: number
			local remaining: number = items[itemId] - (marked[itemId] or 0)
			for _, inst in ipairs(instances) do
				if inst.itemId == itemId and not inst.unique and inst.quantity < maxStack then
					local take = math.min(maxStack - inst.quantity, remaining)
					inst.quantity += take
					remaining -= take
				end
				if remaining == 0 then
					break
				end
			end
			if remaining > 0 and #instances >= Settlement.IMPORT_STACKS then
				for _, inst in ipairs(instances) do
					if inst.itemId == itemId and not inst.unique then
						inst.quantity += remaining
						remaining = 0
						break
					end
				end
			end
			while remaining > 0 do
				n += 1
				local take = if #instances >= Settlement.IMPORT_STACKS
					then remaining
					else math.min(maxStack, remaining)
				table.insert(instances, {
					instanceId = "import-" .. opId .. "-" .. n,
					itemId = itemId,
					quantity = take,
					secured = true,
				})
				remaining -= take
			end
		end
		foldStacks(instances, Settlement.MAX_STACKS)
		local request = { opId = opId, expectedRevision = section.revision }
		local newSection = commit(section, request, "import", function(out)
			out.stash.instances = instances
			out.stash.overflow = if #instances > out.stash.capacity then true else nil
		end)
		local valid, problem = Settlement.validate(newSection)
		if not valid then
			return fail(tostring(problem))
		end
		return { ok = true, section = newSection, replayed = false }
	end)
end

function Settlement.upgrade(inv: any, section: any, req: any): any
	return safe(function()
		local done = begin("upgrade", inv, section, req)
		if done then
			return done
		end
		local level: number = section.workbenchLevel
		local cost = Settlement.UPGRADE_COSTS[level]
		if cost == nil then
			return fail("max-level")
		end
		for itemId, amount in pairs(cost) do
			if (inv[itemId] or 0) < amount then
				return fail("insufficient-material")
			end
		end
		local newInv = deepCopy(inv)
		for itemId, amount in pairs(cost) do
			newInv[itemId] -= amount
			if newInv[itemId] == 0 then
				newInv[itemId] = nil
			end
		end
		local newSection = commit(section, req, "upgrade", function(out)
			out.workbenchLevel = level + 1
		end)
		return { ok = true, inventory = newInv, section = newSection, replayed = false }
	end)
end

return Settlement
