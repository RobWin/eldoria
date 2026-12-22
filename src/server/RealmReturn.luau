--!strict
-- Pure owner of a player's secured stash inside a realm, and of the way back to the hub. The stash is
-- what arrived from the hub plus what was extracted here; nobody can use it in a realm. When a run ends
-- (extraction, death, timeout or abort), or when a player without a run asks for it, the player returns
-- to the hub with it, and no new run starts meanwhile.
--
-- ports (only depart may yield):
--   extracted(player) -> { [itemId] = count }   totals of the ExpeditionStash
--   dropExtracted(player) -> ()
--   canTravel(player) -> boolean                false in a Studio realm that was opened directly
--   isLoaded(player) -> boolean                 load state Ready; no departure before that
--   depart(player) -> (accepted, code)          persistent Transit departure to the hub
--   delay(seconds, fn) -> cancel
--   tell(player, text, color) -> ()

export type Stash = { [string]: number }

local RealmReturn = {}

RealmReturn.RESULT_SECONDS = 4 -- time to read the result of the run
RealmReturn.RETRY_SECONDS = 3

function RealmReturn.new(ports: any): any
	local self: any = {}
	local arrived: { [any]: Stash } = {}
	local imported: { [any]: { [string]: boolean } } = {}
	local returning: { [any]: { cancel: (() -> ())?, told: boolean? } } = {}

	local function add(into: Stash, from: Stash)
		for itemId, count in pairs(from) do
			into[itemId] = (into[itemId] or 0) + count
		end
	end

	-- Transit holder. Nothing changes the content between the end of a run and the return, so freeze
	-- only has to copy it.
	-- The extracted counts travel a second time as `loot`: the hub puts them into the backpack.
	function self.freeze(player: any): (Stash, string?, Stash?)
		local loot: Stash = {}
		add(loot, ports.extracted(player))
		local stash: Stash = {}
		add(stash, arrived[player] or {})
		add(stash, loot)
		return stash, nil, if next(loot) then loot else nil
	end

	function self.release(player: any, travelled: boolean)
		if travelled then
			arrived[player] = nil
			ports.dropExtracted(player)
		end
	end

	function self.import(player: any, stash: Stash, id: string): boolean
		local seen = imported[player] or {}
		imported[player] = seen
		if not seen[id] then
			seen[id] = true
			arrived[player] = arrived[player] or {}
			add(arrived[player], stash)
		end
		return true
	end

	function self.isReturning(player: any): boolean
		return returning[player] ~= nil
	end

	function self.runEnded(player: any)
		if returning[player] ~= nil then
			return
		end
		if not ports.canTravel(player) then
			ports.tell(
				player,
				"Studio: this realm was not reached through the hub, so there is no way back; your stash is kept.",
				"yellow"
			)
			return
		end
		local entry: { cancel: (() -> ())?, told: boolean? } = { cancel = nil }
		returning[player] = entry
		ports.tell(player, "Returning to the hub", "green")
		local function go()
			entry.cancel = nil
			if returning[player] ~= entry then
				return
			end
			local accepted, code = false, "not_loaded"
			if ports.isLoaded(player) then
				accepted, code = ports.depart(player)
			end
			if accepted or returning[player] ~= entry then
				return
			end
			if code == "invalid" then
				-- The same stash gives the same answer: say it once. A new request may try again.
				returning[player] = nil
				ports.tell(
					player,
					"Your secured loot cannot be sent to the hub. Nothing was sent; it is kept only as long as you stay here.",
					"red"
				)
				return
			end
			if code == "studio" and not entry.told then
				entry.told = true
				ports.tell(
					player,
					"The way back to the hub is unavailable right now. It is tried again while you stay here.",
					"yellow"
				)
			end
			entry.cancel = ports.delay(RealmReturn.RETRY_SECONDS, go)
		end
		entry.cancel = ports.delay(RealmReturn.RESULT_SECONDS, go)
	end

	function self.leave(player: any)
		local entry = returning[player]
		if entry and entry.cancel then
			entry.cancel()
		end
		returning[player] = nil
		arrived[player] = nil
		imported[player] = nil
	end

	return self
end

return RealmReturn
