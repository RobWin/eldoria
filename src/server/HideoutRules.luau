--!strict
--[[
	Eldoria - Hideout server decisions (pure; no Roblox Instances, no services). The server scripts supply the world
	reads and the effects; the decisions live here so that lune tests can pin them.

	  HideoutRules.canPurchase(boot) -> boolean
	    Hub or sandbox role and a settlement chest in this place, in Studio and in a live server. Owner decision
	    2026-12-25: a stage is paid with session-only materials and gold (Hideout.COSTS). No Robux, no real purchase.
	  HideoutRules.useFallbackPlots(boot, isStudio, tagged, fitting) -> boolean
	    May the server make its own plots? tagged = parts with the tag HomePlot, fitting = those large enough.
	    Studio: when none fits. Live: only in the hub and only when no part is tagged at all.
	  HideoutRules.canUseStash(info) -> boolean
	    info = { user, owner, standing, distance (number? from the user's root part to the chest), maxDistance }
	    Only the owner, only while the building stands, only in range.
	  HideoutRules.newGoto(deps) -> { request(player) -> string, forget(player) }
	    deps.clock() -> seconds, deps.interval, deps.alive(player), deps.hasPlot(player), deps.travelling(player),
	    deps.landing(player) -> any?, deps.stream(player, landing) (may yield), deps.teleport(player, landing),
	    deps.refuse(player)
	    request returns "rate-limited" | "refused" | "no-landing" | "stale" | "moved". Everything is read again after
	    streaming; the landing point is re-read too.
]]

local HideoutRules = {}

function HideoutRules.canPurchase(boot: any): boolean
	if type(boot) ~= "table" then
		return false
	end
	return (boot.role == "hub" or boot.role == "sandbox") and boot.settlementChest == true
end

function HideoutRules.useFallbackPlots(boot: any, isStudio: boolean, tagged: number, fitting: number): boolean
	if isStudio == true then
		return fitting == 0
	end
	return type(boot) == "table" and boot.role == "hub" and tagged == 0
end

function HideoutRules.canUseStash(info: any): boolean
	if type(info) ~= "table" then
		return false
	end
	local distance, maxDistance = info.distance, info.maxDistance
	return info.user ~= nil
		and info.user == info.owner
		and info.standing == true
		and type(distance) == "number"
		and distance == distance
		and type(maxDistance) == "number"
		and distance <= maxDistance
end

function HideoutRules.newGoto(deps: any)
	local ready: { [any]: number } = {} -- [player] = clock from which the next use is accepted
	local busy: { [any]: boolean } = {} -- [player] = true while a teleport waits for streaming
	local self = {}

	local function canGo(player: any): boolean
		return deps.alive(player) == true and deps.hasPlot(player) == true and deps.travelling(player) ~= true
	end

	function self.request(player: any): string
		local now = deps.clock()
		if busy[player] or now < (ready[player] or 0) then
			return "rate-limited"
		end
		ready[player] = now + deps.interval
		if not canGo(player) then
			deps.refuse(player)
			return "refused"
		end
		local target = deps.landing(player)
		if target == nil then
			return "no-landing"
		end
		busy[player] = true
		-- Streaming can take a while; nothing is trusted afterwards: alive, plot and travelling are read again.
		pcall(deps.stream, player, target)
		busy[player] = nil
		if not canGo(player) then
			return "stale"
		end
		local again = deps.landing(player)
		if again == nil then
			return "stale"
		end
		deps.teleport(player, again)
		return "moved"
	end

	function self.forget(player: any)
		ready[player] = nil
		busy[player] = nil
	end

	return self
end

return HideoutRules
