--!strict
--[[
	Eldoria - Studio-only TEST save of the hub (ADR 0028): rules and flow. NOT the final save (#12); live saves stay OFF.

	Pure: store, clock, timers and the game ports are injected. The only wiring (and the only store writer) is
	src/server/EldoriaStudioTestSave.server.luau. One predicate, isActive, decides everything: outside a Studio hub
	new() answers nil, nothing is read or written and no grant waits.

	Player attribute EldoriaTestRestore: "pending", then exactly one final value:
	  "restored"  the stored state is in the game and was verified
	  "none"      nothing to restore (no record, or the player arrived with a transit nonce)
	  "failed"    store unreachable, bad record, load failed, mismatch or timeout; this session never writes
	Consumers treat an absent attribute like "pending", so the order in which scripts start does not matter.

	Only a cached snapshot is ever written, so leaving and shutdown never read state that was already cleared.
]]

export type Snapshot = {
	carried: { [string]: number },
	worn: { [string]: string },
	chest: { [string]: number },
	stage: string,
	workbench: number,
}
export type Record = Snapshot & { v: number, savedAt: number }
type Entry = {
	key: string,
	name: string,
	state: string,
	canSave: boolean,
	importId: string?, -- transit nonce whose stash must have arrived before anything is saved
	cached: Record?,
	written: Record?,
	writing: boolean,
	nextWriteAt: number,
}
export type Deps = {
	isStudio: boolean,
	role: any,
	placeId: number,
	-- May yield or raise.
	store: { read: (key: string) -> any, write: (key: string, record: Record) -> () },
	clock: () -> number,
	sleep: (seconds: number) -> (),
	spawn: (fn: () -> ()) -> (),
	delay: (seconds: number, fn: () -> ()) -> (),
	userId: (player: any) -> number,
	nameOf: (player: any) -> string,
	publish: (player: any, state: string) -> (),
	-- "Ready", "Failed" or anything else while the game is not ready for a restore yet.
	loadState: (player: any) -> any,
	isKnownItem: (itemId: string) -> boolean,
	-- Neither may yield. replace answers the inventory that is there afterwards.
	replace: (player: any, counts: { [string]: number }) -> any,
	import: (player: any, stash: { [string]: number }, id: string, extras: any) -> any,
	view: (player: any) -> any, -- SettlementSession.view
	snapshot: (player: any, importId: string?) -> Snapshot?,
	log: (text: string) -> (),
	warn: (text: string) -> (),
}

local StudioTestSave = {}

StudioTestSave.STORE_NAME = "EldoriaStudioTest_v1"
StudioTestSave.SCHEMA = 1
StudioTestSave.ATTRIBUTE = "EldoriaTestRestore"
StudioTestSave.PENDING = "pending"
StudioTestSave.RESTORED = "restored"
StudioTestSave.NONE = "none"
StudioTestSave.FAILED = "failed"
StudioTestSave.SAMPLE_SECONDS = 5 -- age limit of the cached snapshot
StudioTestSave.SAVE_SECONDS = 15 -- between two periodic writes of one player
StudioTestSave.RESTORE_TIMEOUT = 30 -- from the join to a final attribute value
StudioTestSave.CLOSE_TIMEOUT = 20
StudioTestSave.MAX_COUNT = 1e6
local POLL_SECONDS = 0.1
local WARN_API =
	"the test store does not answer; nothing is restored or saved (Game Settings > Security > Enable Studio Access to API Services): "

-- THE switch: a Studio session of the hub place.
function StudioTestSave.isActive(isStudio: any, role: any): boolean
	return isStudio == true and role == "hub"
end

local function isFinal(state: any): boolean
	return state == StudioTestSave.RESTORED or state == StudioTestSave.NONE or state == StudioTestSave.FAILED
end

-- `action` is the LoadReadiness answer. The starter kit waits for the restore but is never skipped by it: worn pieces
-- are delivered only after the kit, and its top-up adds only the starter tools that are missing.
function StudioTestSave.starterKitAction(active: boolean, state: any, action: any): any
	return if active and action == "grant" and not isFinal(state) then "wait" else action
end

-- Every other fresh-join grant: waits too, and is skipped when a restored inventory already contains it.
function StudioTestSave.joinGrantAction(active: boolean, state: any, action: any): any
	if active and action == "grant" then
		if not isFinal(state) then
			return "wait"
		elseif state == StudioTestSave.RESTORED then
			return "skip"
		end
	end
	return action
end

function StudioTestSave.keyOf(placeId: number, userId: number): string
	return string.format("s_%.0f_%.0f", placeId, userId)
end

local function validCounts(counts: any): boolean
	if type(counts) ~= "table" then
		return false
	end
	for itemId, count in pairs(counts) do
		if type(itemId) ~= "string" or type(count) ~= "number" or count % 1 ~= 0 then
			return false
		elseif count < 1 or count > StudioTestSave.MAX_COUNT then
			return false
		end
	end
	return true
end

function StudioTestSave.validate(record: any): boolean
	if type(record) ~= "table" or record.v ~= StudioTestSave.SCHEMA then
		return false
	elseif not validCounts(record.carried) or not validCounts(record.chest) then
		return false
	elseif type(record.worn) ~= "table" or type(record.stage) ~= "string" then
		return false
	elseif type(record.workbench) ~= "number" then
		return false
	end
	for slot, itemId in pairs(record.worn) do
		if type(slot) ~= "string" or type(itemId) ~= "string" then
			return false
		end
	end
	return true
end

-- A copy with the known items only, and the ids that were left out (one unknown id would refuse the whole chest).
function StudioTestSave.filter(record: Record, isKnownItem: (string) -> boolean): (Record, { string })
	local out = table.clone(record)
	local seen: { [string]: boolean } = {}
	for _, field in ipairs({ "carried", "chest" }) do
		local kept = {}
		for itemId, count in pairs((record :: any)[field]) do
			if isKnownItem(itemId) then
				kept[itemId] = count
			else
				seen[itemId] = true
			end
		end
		(out :: any)[field] = kept
	end
	out.worn = {}
	for slot, itemId in pairs(record.worn) do
		if isKnownItem(itemId) then
			out.worn[slot] = itemId
		else
			seen[itemId] = true
		end
	end
	local dropped = {}
	for itemId in pairs(seen) do
		table.insert(dropped, itemId)
	end
	table.sort(dropped)
	return out, dropped
end

local function sameMap(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for key, value in pairs(a) do
		if b[key] ~= value then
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

-- Everything but the time.
local function sameRecord(a: Record?, b: Record?): boolean
	return a ~= nil
		and b ~= nil
		and a.stage == b.stage
		and a.workbench == b.workbench
		and sameMap(a.carried, b.carried)
		and sameMap(a.worn, b.worn)
		and sameMap(a.chest, b.chest)
end

local function describe(record: Record): string
	local function total(counts: { [string]: number }): number
		local n = 0
		for _, count in pairs(counts) do
			n += count
		end
		return n
	end
	local worn = 0
	for _ in pairs(record.worn) do
		worn += 1
	end
	return string.format(
		"carried %d, worn %d, chest %d, stage %s, workbench %d",
		total(record.carried),
		worn,
		total(record.chest),
		record.stage,
		record.workbench
	)
end

-- { [itemId] = count } of a view's chest list.
local function chestOf(view: any): { [string]: number }
	local counts = {}
	for _, row in ipairs(view.stash) do
		counts[row.itemId] = row.count
	end
	return counts
end

-- Puts a stored record into the game and proves that it is there. Returns nil, or what is wrong. No yields.
local function apply(deps: Deps, player: any, record: Record, id: string): string?
	-- The inventory first: a replace after the import would throw the worn pieces off again.
	if not sameMap(deps.replace(player, table.clone(record.carried)), record.carried) then
		return "the inventory differs from the stored one"
	end
	local before = deps.view(player)
	if before == nil then
		return "the settlement chest is not ready"
	end
	-- Worn pieces arrive like travelled ones: units of the chest that are handed out and put on after the starter kit.
	local wornCounts: { [string]: number } = {}
	for _, itemId in pairs(record.worn) do
		wornCounts[itemId] = (wornCounts[itemId] or 0) + 1
	end
	local stash = table.clone(record.chest)
	for itemId, count in pairs(wornCounts) do
		stash[itemId] = (stash[itemId] or 0) + count
	end
	local expected = chestOf(before)
	for itemId, count in pairs(stash) do
		expected[itemId] = (expected[itemId] or 0) + count
	end
	deps.import(player, stash, id, {
		loot = if next(wornCounts) then wornCounts else nil,
		equipped = if next(record.worn) then table.clone(record.worn) else nil,
		stage = record.stage,
		workbench = record.workbench,
	})
	-- import answers true even when the chest refused the items, so only the view counts.
	local after = deps.view(player)
	if after == nil or not sameMap(chestOf(after), expected) then
		return "the settlement chest differs from the stored one"
	elseif (if after.hideout then after.hideout.stage else "none") ~= record.stage then
		return "the hideout stage differs from the stored one"
	elseif after.workbenchLevel ~= record.workbench then
		return "the workbench level differs from the stored one"
	end
	return nil
end

-- nil when the test save is not active here. Otherwise { join, sample, leave, close }.
function StudioTestSave.new(deps: Deps): any
	if not StudioTestSave.isActive(deps.isStudio, deps.role) then
		return nil
	end
	local self: any = {}
	local entries: { [any]: Entry } = {}
	local open: { [Entry]: boolean } = {} -- also entries of players who left, until their last write is through
	local apiWarned = false

	local function warnApi(err: any)
		if not apiWarned then
			apiWarned = true
			deps.warn(WARN_API .. tostring(err))
		end
	end

	-- The first final value stays.
	local function finish(player: any, entry: Entry, state: string)
		if entries[player] ~= entry or entry.state ~= StudioTestSave.PENDING then
			return
		end
		entry.state = state
		entry.canSave = state ~= StudioTestSave.FAILED
		deps.publish(player, state)
	end

	local function fail(player: any, entry: Entry, reason: string)
		if entries[player] == entry and entry.state == StudioTestSave.PENDING then
			deps.warn(entry.name .. " not restored: " .. reason .. "; the stored test save is kept")
			finish(player, entry, StudioTestSave.FAILED)
		end
	end

	-- (true, record or nil) or (false). An earlier entry of the same player writes its last state first.
	local function read(entry: Entry): (boolean, any)
		local function earlierOpen(): boolean
			for other in pairs(open) do
				if other ~= entry and other.key == entry.key then
					return true
				end
			end
			return false
		end
		while earlierOpen() do
			deps.sleep(POLL_SECONDS)
		end
		local ok, value = pcall(deps.store.read, entry.key)
		if not ok then
			warnApi(value)
		end
		return ok, if ok then value else nil
	end

	local function restore(player: any, entry: Entry)
		local function waiting(): boolean
			return entries[player] == entry and entry.state == StudioTestSave.PENDING
		end
		local ok, stored = read(entry)
		if not ok then
			finish(player, entry, StudioTestSave.FAILED) -- warned once per server by read
			return
		elseif stored ~= nil and not StudioTestSave.validate(stored) then
			fail(player, entry, "the record is malformed or of another version")
			return
		end
		while waiting() and deps.loadState(player) ~= "Ready" do
			if deps.loadState(player) == "Failed" then
				fail(player, entry, "the profile load failed")
				return
			end
			deps.sleep(POLL_SECONDS)
		end
		if not waiting() then
			return -- left or timed out: a late answer changes nothing
		elseif stored == nil then
			finish(player, entry, StudioTestSave.NONE)
			return
		end
		local record, dropped = StudioTestSave.filter(stored, deps.isKnownItem)
		if #dropped > 0 then
			deps.warn("unknown items left out for " .. entry.name .. ": " .. table.concat(dropped, ", "))
		end
		local problem = apply(deps, player, record, "test-save-" .. entry.key)
		if problem then
			fail(player, entry, problem)
			return
		end
		entry.written = record
		deps.log("restored " .. entry.name .. ": " .. describe(record))
		finish(player, entry, StudioTestSave.RESTORED)
	end

	-- Call once per join, before anything can be granted. nonce = transit nonce of the join data, nil for a fresh join.
	function self.join(player: any, nonce: string?)
		if entries[player] ~= nil then
			return
		end
		local entry: Entry = {
			key = StudioTestSave.keyOf(deps.placeId, deps.userId(player)),
			name = deps.nameOf(player),
			state = StudioTestSave.PENDING,
			canSave = false,
			importId = nonce,
			cached = nil,
			written = nil,
			writing = false,
			nextWriteAt = 0,
		}
		entries[player] = entry
		open[entry] = true
		deps.publish(player, StudioTestSave.PENDING)
		if nonce ~= nil then
			-- The items travel with the player. The store is read only to know that it may be written.
			finish(player, entry, StudioTestSave.NONE)
			entry.canSave = false
			deps.spawn(function()
				local ok, stored = read(entry)
				entry.canSave = ok and (stored == nil or StudioTestSave.validate(stored))
			end)
			return
		end
		deps.delay(StudioTestSave.RESTORE_TIMEOUT, function()
			fail(player, entry, "timeout")
		end)
		deps.spawn(function()
			local ok, err = pcall(restore, player, entry)
			if not ok then
				fail(player, entry, tostring(err))
			end
		end)
	end

	local function needsWrite(entry: Entry): boolean
		return entry.cached ~= nil and not sameRecord(entry.cached, entry.written)
	end

	local function write(entry: Entry)
		local record = entry.cached :: Record
		entry.writing = true
		entry.nextWriteAt = deps.clock() + StudioTestSave.SAVE_SECONDS
		local ok, err = pcall(deps.store.write, entry.key, record)
		entry.writing = false
		if ok then
			entry.written = record
			deps.log("saved " .. entry.name .. ": " .. describe(record))
		else
			warnApi(err)
		end
	end

	-- Refreshes the cache of every player and writes what changed. Call every SAMPLE_SECONDS.
	function self.sample()
		for player, entry in pairs(table.clone(entries)) do
			if not entry.canSave then
				continue
			end
			local ok, snapshot = pcall(deps.snapshot, player, entry.importId)
			if ok and snapshot ~= nil then
				entry.cached = {
					v = StudioTestSave.SCHEMA,
					savedAt = deps.clock(),
					carried = snapshot.carried,
					worn = snapshot.worn,
					chest = snapshot.chest,
					stage = snapshot.stage,
					workbench = snapshot.workbench,
				}
			end
			if needsWrite(entry) and not entry.writing and deps.clock() >= entry.nextWriteAt then
				deps.spawn(function()
					write(entry)
				end)
			end
		end
	end

	-- Last write of the cache, after a write that is still running (which may carry an older state). Yields.
	local function flush(entry: Entry)
		while entry.writing do
			deps.sleep(POLL_SECONDS)
		end
		if needsWrite(entry) then
			write(entry)
		end
		open[entry] = nil
	end

	function self.leave(player: any)
		local entry = entries[player]
		entries[player] = nil
		if entry then
			flush(entry)
		end
	end

	-- Server shutdown: returns once every cache is written, or after CLOSE_TIMEOUT.
	function self.close()
		local deadline = deps.clock() + StudioTestSave.CLOSE_TIMEOUT
		table.clear(entries)
		for entry in pairs(table.clone(open)) do
			deps.spawn(function()
				flush(entry)
			end)
		end
		while next(open) ~= nil and deps.clock() < deadline do
			deps.sleep(POLL_SECONDS)
		end
	end

	return self
end

-- ===== Game ports =====
-- Filled by the scripts that own them, only while isActive: EldoriaServer { replace, hasInventory } and
-- EldoriaSettlement { session }. Read by the wiring script.
local ports: { [string]: any } = {}

function StudioTestSave.provide(given: { [string]: any })
	for name, value in pairs(given) do
		ports[name] = value
	end
end

function StudioTestSave.port(name: string): any
	return ports[name]
end

return table.freeze(StudioTestSave)
