--!strict
-- In-memory TEST stash for the gated extraction-run slice (EXPEDITION-DESIGN section 5a). Pure:
-- no Roblox services, no persistence, nothing is required; all inventory access goes through
-- injected ports. It is NOT durable, NOT a save and gives no exactly-once guarantee across
-- servers or restarts: entries live only in this table and are lost when the player leaves or the
-- server stops. There is no withdrawal.
--
-- `grantor` is the ExpeditionRun grantor (grantKey = runId, payload = { runId, ownerId, lots }):
--   * a runId already stashed -> "duplicate" (nothing is touched again);
--   * every lot is pre-checked against the held counts, then removed one lot at a time through
--     `ports.remove`; any failure rolls the removed lots back (`ports.restore`, `ports.spill` when
--     the add-back does not fit) and answers "rejected";
--   * a throw anywhere is caught: the same rollback runs and the answer is "rejected". The grantor
--     never answers "unknown", so ExpeditionRun never gets stuck in grantPending.
--
-- ports (all required, all synchronous and non-yielding):
--   held(ownerId) -> { [itemId] = count }          live inventory projection
--   remove(ownerId, itemId, count) -> boolean      removes exactly `count`, false when it cannot.
--                                                  It must be atomic: a port that mutates and then
--                                                  throws loses that lot (it is not in the rollback
--                                                  list) while the grant is still answered "rejected".
--   restore(ownerId, itemId, count) -> boolean     adds back, false when it does not fit
--   spill(ownerId, itemId, count) -> ()            last resort for what could not be restored
--   warn(message) -> ()

export type Lot = { lotId: string, qty: number }
export type Payload = { runId: string, ownerId: any, lots: { Lot } }
export type Ports = {
	held: (ownerId: any) -> any,
	remove: (ownerId: any, itemId: string, count: number) -> boolean,
	restore: (ownerId: any, itemId: string, count: number) -> boolean,
	spill: (ownerId: any, itemId: string, count: number) -> (),
	warn: (message: string) -> (),
}
export type Entry = { runId: string, ownerId: any, lots: { Lot } }
export type Stash = {
	grantor: (grantKey: any, payload: any) -> string,
	get: (self: Stash, runId: string) -> Entry?,
	totals: (self: Stash, ownerId: any) -> { [string]: number },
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
		local ok, answer = pcall(function(): string
			local held = ports.held(ownerId)
			if type(held) ~= "table" then
				return "rejected"
			end
			for _, lot in ipairs(lots) do
				local have = held[lot.lotId]
				if type(have) ~= "number" or have < lot.qty then
					return "rejected"
				end
			end
			for _, lot in ipairs(lots) do
				if ports.remove(ownerId, lot.lotId, lot.qty) ~= true then
					return "rejected"
				end
				table.insert(removed, lot)
			end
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
		entries[key] = table.freeze({ runId = key, ownerId = ownerId, lots = table.freeze(stored) }) :: any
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
