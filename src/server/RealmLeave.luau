--!strict
-- Pure rule for a player who leaves a realm without travelling home (disconnect, closing server): it counts like a
-- death (owner decision 2026-12-30, ADR 0024). The travelling chest and what was extracted survive, in the normal
-- mode also the gear still worn; what is carried is lost. The content goes under the recovery key of the transit.
-- PlayerRemoving and a closing server may both report a player: only the first report counts.
--
-- ports (only recover and sleep may yield):
--   arrivalUnresolved(player), isTravelling(player), leave(player), recoveriesPending()   of the Transit
--   recover(player, stash, extras) -> ()        Transit.recover; copies before its first yield
--   canTravel(player), isReturning(player) -> boolean
--   packWorn(player) -> ()                      takes the worn gear into the stash; the mode decides (RealmReturn)
--   freeze(player) -> (stash, code, extras)     copy of what the player keeps
--   spawn(fn), now() -> seconds, sleep(seconds), warn(text)

local RealmLeave = {}

RealmLeave.CLOSE_SECONDS = 25 -- Roblox ends a closing server after 30 s
local POLL_SECONDS = 0.1

function RealmLeave.new(ports: any): any
	local self: any = {}
	local captured: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any

	local function rescue(player: any)
		-- An inbound chest that is not here yet, and an unconfirmed trip, are moved by transit.leave alone.
		if ports.arrivalUnresolved(player) or ports.isTravelling(player) or not ports.canTravel(player) then
			return
		end
		-- On the way home it is packed already, or an extraction has taken it.
		if not ports.isReturning(player) then
			local ok, err = pcall(ports.packWorn, player)
			if not ok then
				ports.warn("worn gear of a leaving player not packed: " .. tostring(err))
			end
		end
		local stash, _, extras = ports.freeze(player)
		local stage = extras and extras.stage
		local workbench = extras and extras.workbench
		if next(stash) == nil and stage == nil and workbench == nil then
			return
		end
		ports.spawn(function()
			ports.recover(player, stash, extras)
		end)
	end

	-- Never yields and never raises. Before anything forgets the inventory of the player.
	function self.capture(player: any)
		if captured[player] then
			return
		end
		captured[player] = true
		local ok, err = pcall(rescue, player)
		if not ok then
			ports.warn("a leaving player could not be captured: " .. tostring(err))
		end
		ports.leave(player)
	end

	-- A closing server: every player still here, then a bounded wait for the writes. recoveriesPending also counts
	-- the trips without a confirmed record. `players` stays referenced, so the weak guard holds meanwhile.
	function self.close(players: { any })
		for _, player in ipairs(players) do
			self.capture(player)
		end
		local deadline = ports.now() + RealmLeave.CLOSE_SECONDS
		while ports.recoveriesPending() > 0 and ports.now() < deadline do
			ports.sleep(POLL_SECONDS)
		end
		if ports.recoveriesPending() > 0 then
			ports.warn(#players .. " players at the close; not every recovery write was confirmed")
		end
	end

	return self
end

return RealmLeave
