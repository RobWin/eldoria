--!strict
--[[
	Eldoria ledger shadow (issue #12, ADR 0027 slice 3a). STUDIO ONLY EVIDENCE, never an authority.

	For every player it keeps two records beside the live inventory, fed by the same operations:
	  counts   a plain { [itemId] = units } map
	  ledger   an ItemLedger record (src/shared/Eldoria/ItemLedger.luau)
	and compares both with what the game really holds: the vendor count slots and the grid, each with the
	worn pieces, the load list and the quarantine added. A difference means that some path changes
	items without an observed operation. The game decides nothing from here, and nothing is saved.

	Limits: only totals per item are compared. The shadow ledger keeps every entry as "carried", so it says
	nothing about places, slots, `secured`, attributes or the identity of a stack. Its rules are permissive.

	Containment: every function of the returned table runs in its own coroutine. An error or a yield in
	there ends that coroutine, is counted, warned, and switches the shadow of this player off; the caller
	always continues. The two records never learn from the live state except when they are seeded: after
	Port.replace, and after a mismatch (counted as a reseed, so one bypass does not hide the next one).

	LedgerShadow.new(deps) -> Shadow. deps (all required):
	  eldoria             the ReplicatedStorage.Eldoria folder (holds the ItemLedger module)
	  totals(player)      -> { vendor = { [itemId] = units }, grid = { [itemId] = units } }; read only
	  maxStack(itemId)    -> number? (nil = unknown item, no stack limit)
	  playerId(player)    -> the id shown in the log
	  defer(fn), delay(seconds, fn) -> handle, cancel(handle)
	  log(text), warn(text)

	Shadow:
	  mutated(player, kind, deltas)   the vendor Inventory observer (transact and clearAll)
	  worn(player, kind, deltas)      the EquipmentOwner observer of its state writes
	  limbo(player, itemId)           a piece was parked in limbo: outside all totals, only counted
	  moved(player, kind, deltas)     every other change of the totals (the load list handed on)
	  enter(player, origin) -> boolean, leave(player, outermost)   around a Port function: names the
	                                  origin of what happens inside; the outermost leave compares
	  beginReplace(player), endReplace(player)   no feed in between, then one seed from the totals
	  forget(player)                  last compare and summary, stops the timer

	Log lines: `[ledger-shadow] ready`, `[ledger-shadow] player=... ops=...` (every PERIOD seconds with
	activity, and on leave), `[ledger-shadow] reseed`, `[ledger-shadow] refused`, `[ledger-shadow] error`
	and `[ledger-parity]` for every item that differs. At most WARNINGS warnings per player and period are
	printed; all are counted, `silenced` tells how many were not printed.
]]

local LedgerShadow = {}

LedgerShadow.PERIOD = 60
LedgerShadow.WARNINGS = 20
-- More full stacks than this in one change become one oversized entry (the shadow rules allow it).
LedgerShadow.MAX_STACKS = 64

type Counts = { [string]: number }
type Record = {
	counts: Counts,
	ledger: any,
	disabled: string, -- "none" | "ledger" (compare of the ledger off) | "all"
	seeded: boolean,
	suspended: boolean,
	origin: string?,
	since: { [string]: boolean }, -- origins since the last compare
	dirty: boolean,
	scheduled: boolean,
	timer: any,
	warnings: number, -- printed in this period
	silenced: number,
	reported: number, -- ops at the last summary
	ops: number,
	byOrigin: Counts,
	compares: number,
	mismatches: number,
	refusals: number,
	errors: number,
	reseeds: number,
	limbo: number,
}

export type Shadow = {
	mutated: (player: any, kind: string, deltas: Counts) -> (),
	worn: (player: any, kind: string, deltas: Counts) -> (),
	limbo: (player: any, itemId: any) -> (),
	moved: (player: any, kind: string, deltas: Counts) -> (),
	enter: (player: any, origin: string) -> boolean,
	leave: (player: any, outermost: boolean) -> (),
	beginReplace: (player: any) -> (),
	endReplace: (player: any) -> (),
	forget: (player: any) -> (),
}

local function sortedKeys(...: { [string]: any }): { string }
	local seen: { [string]: boolean } = {}
	local keys: { string } = {}
	for _, map in { ... } do
		for key in map do
			if not seen[key] then
				seen[key] = true
				table.insert(keys, key)
			end
		end
	end
	table.sort(keys)
	return keys
end

function LedgerShadow.new(deps: any): Shadow
	assert(type(deps) == "table" and deps.eldoria ~= nil, "deps.eldoria required")
	for _, name in { "totals", "maxStack", "playerId", "defer", "delay", "cancel", "log", "warn" } do
		assert(type(deps[name]) == "function", "deps." .. name .. " required")
	end
	local ItemLedger = require(deps.eldoria:WaitForChild("ItemLedger")) :: any
	local records: { [any]: Record } = {}

	-- One counter for the whole server: an id is never used twice, for any player or after a reseed.
	local lastId = 0
	local function newId(): string
		lastId += 1
		return "s" .. lastId
	end

	local function stackLimit(itemId: string): number
		local max = deps.maxStack(itemId)
		if type(max) == "number" and max >= 1 and max < ItemLedger.MAX_COUNT then
			return math.floor(max)
		end
		return ItemLedger.MAX_COUNT
	end

	local function always(): boolean
		return true
	end
	local rules = {
		entry = always,
		container = always,
		slots = always,
		merge = function(from: any, into: any): (any, string?)
			local room = stackLimit(from.itemId) - into.quantity
			if room < 1 then
				return false, "full"
			end
			return math.min(room, from.quantity)
		end,
	}

	local function newRecord(): Record
		return {
			counts = {},
			ledger = ItemLedger.new(),
			disabled = "none",
			seeded = false,
			suspended = false,
			origin = nil,
			since = {},
			dirty = false,
			scheduled = false,
			timer = nil,
			warnings = 0,
			silenced = 0,
			reported = 0,
			ops = 0,
			byOrigin = {},
			compares = 0,
			mismatches = 0,
			refusals = 0,
			errors = 0,
			reseeds = 0,
			limbo = 0,
		}
	end

	local function warnFor(record: Record, text: string)
		if record.warnings >= LedgerShadow.WARNINGS then
			record.silenced += 1
			return
		end
		record.warnings += 1
		deps.warn(text)
	end

	-- Runs `fn` where neither its error nor a yield reaches the caller. Returns its result or nil.
	local function contained(player: any, fn: () -> any): any
		local thread = coroutine.create(fn)
		local ok, result = coroutine.resume(thread)
		if ok and coroutine.status(thread) == "dead" then
			return result
		end
		pcall(coroutine.close, thread)
		pcall(function()
			local record = records[player]
			if record ~= nil then
				record.errors += 1
				record.disabled = "all"
				warnFor(
					record,
					string.format(
						"[ledger-shadow] error player=%s shadow switched off: %s",
						tostring(deps.playerId(player)),
						if ok then "it yielded" else tostring(result)
					)
				)
			end
		end)
		return nil
	end

	local function refused(player: any, record: Record, code: string, kind: string)
		record.refusals += 1
		record.disabled = "ledger"
		warnFor(
			record,
			string.format(
				"[ledger-shadow] refused player=%s code=%s at=%s (ledger compare off until the next seed)",
				tostring(deps.playerId(player)),
				code,
				kind
			)
		)
	end

	-- The ledger half of one change: consume from the last entries, fill open stacks before new ones.
	local function feedLedger(player: any, record: Record, kind: string, deltas: Counts)
		local ops: { any } = {}
		for _, itemId in sortedKeys(deltas) do
			local delta = deltas[itemId]
			local entries = record.ledger.entries
			if delta > 0 then
				local limit = stackLimit(itemId)
				local function grant(n: number): string
					local id = newId()
					table.insert(ops, {
						op = "grant",
						instanceId = id,
						itemId = itemId,
						quantity = n,
						secured = false,
						location = "carried",
					})
					return id
				end
				local rest = delta
				for _, entry in entries do
					if rest > 0 and entry.itemId == itemId and entry.quantity < limit then
						local n = math.min(rest, limit - entry.quantity)
						table.insert(
							ops,
							{ op = "merge", instanceId = grant(n), intoInstanceId = entry.instanceId }
						)
						rest -= n
					end
				end
				local stack = if rest > limit * LedgerShadow.MAX_STACKS then rest else limit
				while rest > 0 do
					local n = math.min(rest, stack)
					grant(n)
					rest -= n
				end
			elseif delta < 0 then
				local rest = -delta
				for index = #entries, 1, -1 do
					local entry = entries[index]
					if rest > 0 and entry.itemId == itemId then
						local n = math.min(rest, entry.quantity)
						table.insert(ops, { op = "consume", instanceId = entry.instanceId, quantity = n })
						rest -= n
					end
				end
				if rest > 0 then
					refused(player, record, "underflow", kind)
					return
				end
			end
		end
		for first = 1, #ops, ItemLedger.MAX_OPS do
			local batch = {}
			for index = first, math.min(first + ItemLedger.MAX_OPS - 1, #ops) do
				table.insert(batch, ops[index])
			end
			local result = ItemLedger.apply(record.ledger, batch, rules)
			if not result.ok then
				refused(player, record, tostring(result.code), kind)
				return
			end
			record.ledger = result.record
		end
	end

	local function seed(player: any, record: Record, totals: Counts, reason: string)
		if record.seeded then
			record.reseeds += 1
			warnFor(
				record,
				string.format(
					"[ledger-shadow] reseed player=%s reason=%s",
					tostring(deps.playerId(player)),
					reason
				)
			)
		end
		record.seeded = true
		record.counts = table.clone(totals)
		record.ledger = ItemLedger.new()
		record.disabled = "none"
		record.since = {}
		record.dirty = false
		feedLedger(player, record, "seed", totals)
	end

	local function compare(player: any, record: Record)
		if not record.seeded or record.suspended or record.disabled == "all" then
			return
		end
		record.compares += 1
		local origins = table.concat(sortedKeys(record.since), "+")
		record.since = {}
		record.dirty = false
		local actual = deps.totals(player)
		local vendor: Counts, grid: Counts, counts = actual.vendor, actual.grid, record.counts
		local ledger: Counts? = nil
		if record.disabled == "none" then
			local derived, code = ItemLedger.counts(record.ledger)
			if derived == nil then
				refused(player, record, tostring(code), "counts")
			end
			ledger = derived
		end
		local differs = false
		for _, itemId in sortedKeys(counts, vendor, grid, ledger or {}) do
			local expected, held, placed = counts[itemId] or 0, vendor[itemId] or 0, grid[itemId] or 0
			local booked = if ledger ~= nil then ledger[itemId] or 0 else expected
			if held ~= expected or placed ~= expected or booked ~= expected then
				differs = true
				record.mismatches += 1
				warnFor(
					record,
					string.format(
						"[ledger-parity] player=%s item=%s expected=%d actual=%d grid=%d ledger=%s after=%s",
						tostring(deps.playerId(player)),
						itemId,
						expected,
						held,
						placed,
						if ledger ~= nil then tostring(booked) else "off",
						if origins ~= "" then origins else "nothing-observed"
					)
				)
			end
		end
		if differs then
			seed(player, record, vendor, "mismatch")
		end
	end

	-- A compare after the running code, once per player: covers changes outside any Port function.
	local function schedule(player: any, record: Record)
		if record.scheduled then
			return
		end
		record.scheduled = true
		deps.defer(function()
			contained(player, function()
				record.scheduled = false
				record.origin = nil -- a Port function that raised never came to `leave`
				if records[player] == record and record.dirty then
					compare(player, record)
				end
				return nil
			end)
		end)
	end

	local function observe(player: any, kind: string, deltas: Counts)
		contained(player, function()
			local record = records[player]
			if record == nil or not record.seeded or record.suspended or record.disabled == "all" then
				return nil
			end
			local label = (record.origin or "vendor") .. ":" .. kind
			record.ops += 1
			record.byOrigin[label] = (record.byOrigin[label] or 0) + 1
			record.since[label] = true
			record.dirty = true
			for itemId, delta in deltas do
				local n = (record.counts[itemId] or 0) + delta
				record.counts[itemId] = if n ~= 0 then n else nil
			end
			if record.disabled == "none" then
				feedLedger(player, record, label, deltas)
			end
			schedule(player, record)
			return nil
		end)
	end

	local function summary(player: any, record: Record)
		local parts: { string } = {}
		for _, label in sortedKeys(record.byOrigin) do
			table.insert(parts, label .. "=" .. record.byOrigin[label])
		end
		record.reported = record.ops
		deps.log(
			string.format(
				"[ledger-shadow] player=%s ops=%d byOrigin=%s compares=%d mismatches=%d refusals=%d reseeds=%d limbo=%d disabled=%s errors=%d silenced=%d",
				tostring(deps.playerId(player)),
				record.ops,
				if #parts > 0 then table.concat(parts, ",") else "-",
				record.compares,
				record.mismatches,
				record.refusals,
				record.reseeds,
				record.limbo,
				record.disabled,
				record.errors,
				record.silenced
			)
		)
	end

	-- One timer per player. It also finds a change that no operation followed.
	local function arm(player: any, record: Record)
		if record.timer ~= nil then
			return
		end
		record.timer = deps.delay(LedgerShadow.PERIOD, function()
			contained(player, function()
				record.timer = nil
				if records[player] ~= record then
					return nil
				end
				record.warnings = 0
				local before = record.mismatches
				compare(player, record)
				if record.ops ~= record.reported or record.mismatches ~= before then
					summary(player, record)
				end
				if record.disabled ~= "all" then
					arm(player, record)
				end
				return nil
			end)
		end)
	end

	local shadow = {} :: Shadow

	shadow.mutated = observe
	shadow.worn = observe
	shadow.moved = observe

	function shadow.limbo(player: any, itemId: any)
		contained(player, function()
			local record = records[player]
			if record ~= nil then
				record.limbo += 1
				warnFor(
					record,
					string.format(
						"[ledger-shadow] limbo player=%s item=%s (outside all totals)",
						tostring(deps.playerId(player)),
						tostring(itemId)
					)
				)
			end
			return nil
		end)
	end

	function shadow.enter(player: any, origin: string): boolean
		return contained(player, function(): any
			local record = records[player]
			if record == nil or record.origin ~= nil then
				return false
			end
			record.origin = origin
			schedule(player, record)
			return true
		end) == true
	end

	function shadow.leave(player: any, outermost: boolean)
		if not outermost then
			return
		end
		contained(player, function()
			local record = records[player]
			if record ~= nil then
				if next(record.since) == nil and record.origin ~= nil then
					record.since[record.origin] = true -- nothing observed: name the function at least
				end
				record.origin = nil
				compare(player, record)
			end
			return nil
		end)
	end

	function shadow.beginReplace(player: any)
		contained(player, function()
			local record = records[player]
			if record == nil then
				record = newRecord()
				records[player] = record
			end
			(record :: Record).suspended = true
			return nil
		end)
	end

	function shadow.endReplace(player: any)
		contained(player, function()
			local record = records[player]
			if record == nil then
				return nil
			end
			record.suspended = false
			local totals = deps.totals(player).vendor
			seed(player, record, totals, "replace")
			local items, units = 0, 0
			for _, n in totals do
				items += 1
				units += n
			end
			deps.log(
				string.format(
					"[ledger-shadow] ready player=%s items=%d units=%d disabled=%s",
					tostring(deps.playerId(player)),
					items,
					units,
					record.disabled
				)
			)
			arm(player, record)
			return nil
		end)
	end

	function shadow.forget(player: any)
		local record = records[player]
		if record == nil then
			return
		end
		contained(player, function()
			compare(player, record)
			return nil
		end)
		contained(player, function()
			summary(player, record)
			return nil
		end)
		records[player] = nil
		if record.timer ~= nil then
			pcall(deps.cancel, record.timer)
			record.timer = nil
		end
	end

	return shadow
end

return LedgerShadow
