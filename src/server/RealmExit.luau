--!strict
-- Pure handling of the one realm exit intent a client can send ("start" or "cancel", nothing else). With
-- an active run "start" begins the abort channel of RunController; without one, whatever the reason, it
-- sends the player home, so nobody is stuck in a realm. The client never names a player, run or place.
--
-- ports (none may yield):
--   now() -> seconds
--   isLoaded(player) -> boolean
--   isReturning(player) -> boolean
--   hasRun(player) -> boolean
--   requestAbort(player) -> { ok, code }
--   cancelAbort(player) -> ()
--   goHome(player) -> ()
--   refused(player, code) -> ()

local RealmExit = {}

export type RealmExit = {
	handle: (player: any, intent: any) -> (),
	leave: (player: any) -> (),
}

function RealmExit.new(ports: any, cooldownSeconds: number): RealmExit
	local last: { [any]: { [string]: number } } = {}

	-- Malformed intents and those above the rate limit are dropped without an answer.
	local function handle(player: any, intent: any)
		if intent ~= "start" and intent ~= "cancel" then
			return
		end
		local seen = last[player] or {}
		last[player] = seen
		local now = ports.now()
		-- One clock per kind: a start never swallows the cancel that follows it.
		if seen[intent] ~= nil and now - seen[intent] < cooldownSeconds then
			return
		end
		seen[intent] = now
		if intent == "cancel" then
			ports.cancelAbort(player)
		elseif not ports.isLoaded(player) then
			ports.refused(player, "not_loaded")
		elseif ports.isReturning(player) then
			ports.refused(player, "returning")
		elseif ports.hasRun(player) then
			local result = ports.requestAbort(player)
			if not result.ok then
				ports.refused(player, result.code or "illegal_state")
			end
		else
			ports.goHome(player)
		end
	end

	local function leave(player: any)
		last[player] = nil
	end

	return { handle = handle, leave = leave }
end

return RealmExit
