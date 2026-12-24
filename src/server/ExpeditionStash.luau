--!strict
-- In-memory TEST stash for the gated extraction-run slice (EXPEDITION-DESIGN section 5a). Pure:
-- no Roblox services, no persistence, nothing is required; all inventory access goes through
-- injected ports. It is NOT durable, NOT a save and gives no exactly-once guarantee across
-- servers or restarts: entries live only in this table and are lost when the player leaves or the
-- server stops. There is no withdrawal.
--
-- `grantor` is the ExpeditionRun grantor (grantKey = runId, payload = { runId, ownerId, lots }). RealmReturn also
-- calls it, with a key of its own, for the gear a fallen player still wears:
--   * a runId already stashed -> "duplicate" (nothing is touched again);
--   * every lot is pre-checked against the held counts plus the worn equipment, then the grid units are
--     removed one lot at a time through `ports.remove`, and the worn pieces come off last, all at once
--     (`ports.detachWorn`). The entry remembers their slots. A worn piece that no lot names is "rejected"; any failure rolls the removed lots back (`ports.restore`, `ports.spill` when
--     the add-back does not fit) and answers "rejected";
--   * a throw anywhere is caught: the same rollback runs and the answer is "rejected". The grantor
--     never answers "unknown", so ExpeditionRun never gets stuck in grantPending.
--
-- ports (required except worn, detachWorn and equipArrived, all synchronous and non-yielding):
--   held(ownerId) -> { [itemId] = count }          live inventory projection
--   remove(ownerId, itemId, count) -> boolean      removes exactly `count`, false when it cannot.
--                                                  It must be atomic: a port that mutates and then
--                                                  throws loses that lot (it is not in the rollback
--                                                  list) while the grant is still answered "rejected".
--   restore(ownerId, itemId, count) -> boolean     adds back, false when it does not fit
--   spill(ownerId, itemId, count) -> ()            last resort for what could not be restored
--   warn(message) -> ()
--   worn(ownerId) -> { [slot] = itemId } or nil    worn pieces, which `held` does not contain; nil = unknown
--   detachWorn(ownerId) -> ()                      takes all of them off or changes nothing; judged by `worn`
--   equipArrived(ownerId, slot, itemId) -> ()      puts a restored piece back on (rollback)

export type Lot = { lotId: string, qty: number }
export type Payload = { runId: string, ownerId: any, lots: { Lot } }
export type Ports = {
	held: (ownerId: any) -> any,
	remove: (ownerId: any, itemId: string, count: number) -> boolean,
	restore: (ownerId: any, itemId: string, count: number) -> boolean,
	spill: (ownerId: any, itemId: string, count: number) -> (),
	warn: (message: string) -> (),
	worn: ((ownerId: any) -> any)?,
	detachWorn: ((ownerId: any) -> ())?,
	equipArrived: ((ownerId: any, slot: string, itemId: string) -> any)?,
}
export type Equipped = { [string]: string }
export type Entry = { runId: string, ownerId: any, lots: { Lot }, equipped: Equipped, order: number }
export type Stash = {
	grantor: (grantKey: any, payload: any) -> string,
	get: (self: Stash, runId: string) -> Entry?,
	totals: (self: Stash, ownerId: any) -> { [string]: number },
	equipped: (self: Stash, ownerId: any) -> Equipped,
	dropOwner: (self: Stash, ownerId: any) -> (),
	count: (self: Stash) -> number,
}

local ExpeditionStash = {}

local function validPayload(grantKey: any, payload: any): boolean
	if type(grantKey) ~= "string" or #grantKey == 0 or type(payload) ~= "table" then
		return false
	end
	if payload.runId ~= grantKey or payload.ownerId == nil or type(payload.lots) ~= "table" then
		return false
	end
	for _, lot in ipairs(payload.lots) do
		if type(lot) ~= "table" or type(lot.lotId) ~= "string" or #lot.lotId == 0 then
			return false
		end
		local qty = lot.qty
		if type(qty) ~= "number" or qty ~= qty or qty < 1 or math.floor(qty) ~= qty then
			return false
		end
	end
	return true
end

function ExpeditionStash.new(ports: Ports): Stash
	local entries: { [string]: Entry } = {}
	local commits = 0

	local function rollback(ownerId: any, removed: { Lot })
		for _, lot in ipairs(removed) do
			local okRestore, restored = pcall(ports.restore, ownerId, lot.lotId, lot.qty)
			if not (okRestore and restored == true) then
				local okSpill = pcall(ports.spill, ownerId, lot.lotId, lot.qty)
				pcall(
					ports.warn,
					"[ExpeditionStash] add-back failed for "
						.. lot.lotId
						.. " x"
						.. tostring(lot.qty)
						.. if okSpill then ", spilled" else ", spill failed too"
				)
			end
		end
	end

	local function wornOf(ownerId: any): Equipped?
		if ports.worn == nil then
			return {}
		end
		local ok, worn = pcall(ports.worn, ownerId)
		return if ok and type(worn) == "table" then worn else nil
	end

	-- Takes every worn piece off. When only some of them came off, those go back and the answer is false.
	local function takeWorn(ownerId: any, worn: Equipped): boolean
		if next(worn) == nil then
			return true
		end
		pcall(ports.detachWorn :: any, ownerId)
		local left = wornOf(ownerId)
		if left == nil then
			-- Unknown: giving anything back could duplicate it.
			pcall(ports.warn, "[ExpeditionStash] worn equipment unreadable after the removal, not credited")
			return false
		end
		local complete = next(left) == nil
		if not complete then
			for slot, itemId in pairs(worn) do
				if left[slot] == nil then
					rollback(ownerId, { { lotId = itemId, qty = 1 } })
					pcall(ports.equipArrived :: any, ownerId, slot, itemId)
				end
			end
		end
		return complete
	end

	local self: Stash = {} :: any

	function self.grantor(grantKey: any, payload: any): string
		if not validPayload(grantKey, payload) then
			return "rejected"
		end
		local key = grantKey :: string
		if entries[key] ~= nil then
			return "duplicate"
		end
		local ownerId = payload.ownerId
		local lots = payload.lots :: { Lot }
		local removed: { Lot } = {}
		local equipped: Equipped = {}
		local ok, answer = pcall(function(): string
			local held = ports.held(ownerId)
			local worn = wornOf(ownerId)
			if type(held) ~= "table" or worn == nil then
				return "rejected"
			end
			local pieces: { [string]: number } = {} -- worn units that no lot has claimed yet
			for _, itemId in pairs(worn) do
				pieces[itemId] = (pieces[itemId] or 0) + 1
			end
			local grid: { Lot } = {}
			for _, lot in ipairs(lots) do
				local fromSlots = math.min(pieces[lot.lotId] or 0, lot.qty)
				if fromSlots > 0 then
					pieces[lot.lotId] -= fromSlots
				end
				local qty = lot.qty - fromSlots
				if qty > 0 then
					local have = held[lot.lotId]
					if type(have) ~= "number" or have < qty then
						return "rejected"
					end
					table.insert(grid, { lotId = lot.lotId, qty = qty })
				end
			end
			for _, count in pairs(pieces) do
				if count > 0 then
					return "rejected"
				end
			end
			for _, lot in ipairs(grid) do
				if ports.remove(ownerId, lot.lotId, lot.qty) ~= true then
					return "rejected"
				end
				table.insert(removed, lot)
			end
			if not takeWorn(ownerId, worn) then
				return "rejected"
			end
			equipped = table.clone(worn)
			return "committed"
		end)
		if not ok or answer ~= "committed" then
			rollback(ownerId, removed)
			return "rejected"
		end
		local stored: { Lot } = {}
		for _, lot in ipairs(lots) do
			table.insert(stored, table.freeze({ lotId = lot.lotId, qty = lot.qty }) :: any)
		end
		commits += 1
		entries[key] = table.freeze({
			runId = key,
			ownerId = ownerId,
			lots = table.freeze(stored),
			equipped = table.freeze(equipped),
			order = commits,
		}) :: any
		return "committed"
	end

	function self.get(_: Stash, runId: string): Entry?
		return entries[runId]
	end

	function self.totals(_: Stash, ownerId: any): { [string]: number }
		local sums: { [string]: number } = {}
		for _, entry in pairs(entries) do
			if entry.ownerId == ownerId then
				for _, lot in ipairs(entry.lots) do
					sums[lot.lotId] = (sums[lot.lotId] or 0) + lot.qty
				end
			end
		end
		return sums
	end

	-- What the owner wore, per slot at the latest entry that names it: a hint for units that `totals` already
	-- contains. A later entry never drops the slots of an earlier one.
	function self.equipped(_: Stash, ownerId: any): { [string]: string }
		local hint: { [string]: string } = {}
		local orders: { [string]: number } = {}
		for _, entry in pairs(entries) do
			if entry.ownerId == ownerId then
				for slot, itemId in pairs(entry.equipped) do
					if orders[slot] == nil or entry.order > orders[slot] then
						orders[slot] = entry.order
						hint[slot] = itemId
					end
				end
			end
		end
		return hint
	end

	function self.dropOwner(_: Stash, ownerId: any)
		for runId, entry in pairs(entries) do
			if entry.ownerId == ownerId then
				entries[runId] = nil
			end
		end
	end

	function self.count(_: Stash): number
		local n = 0
		for _ in pairs(entries) do
			n += 1
		end
		return n
	end

	return self
end

return ExpeditionStash
