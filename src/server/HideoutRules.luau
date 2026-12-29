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
	  goto.silent(player, guard?) -> "busy" | "refused" | "no-landing" | "stale" | "walked" | "moved"
	    The arrival move: no notice, no rate limit; deps.streamQuiet (optional, with a timeout) replaces deps.stream.
	  HideoutRules.newArrival(deps) -> { arm, characterReady, poke, cancel, forget, armed }
	    The one-time go home after a transit arrival (see the function).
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

	-- The arrival move: the same checks, landing and streaming as request, but no refusal notice and no use of the rate
	-- limit. `guard()` is read again after streaming (window and distance of the arrival). Streams through
	-- deps.streamQuiet (with a timeout) when given.
	function self.silent(player: any, guard: (() -> boolean)?): string
		if busy[player] then
			return "busy"
		elseif not canGo(player) then
			return "refused"
		end
		local target = deps.landing(player)
		if target == nil then
			return "no-landing"
		end
		busy[player] = true
		pcall(deps.streamQuiet or deps.stream, player, target)
		busy[player] = nil
		if not canGo(player) then
			return "stale"
		elseif guard ~= nil and not guard() then
			return "walked"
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

-- The one-time "go home" after a transit arrival. Armed by an import (never by a fresh join); fires once, when the
-- character is ready AND the hideout has a plot; no polling: the callers poke it on every event that can change the
-- answer (arm, character ready, plot announced). The time window starts at character-ready and is enforced on every
-- poke, after streaming and by one expiry timer.
--   deps.clock(), deps.window (seconds), deps.alive(player), deps.travelling(player),
--   deps.position(player) -> any? (nil without a root part), deps.walked(player, origin) -> boolean,
--   deps.stage(player) -> string?, deps.hasPlot(player), deps.go(player, guard) -> string (may yield),
--   deps.noHideout(player) (notice), deps.spawn(fn) (starts fn without blocking the caller),
--   deps.delay(seconds, fn) -> cancel function (optional)
function HideoutRules.newArrival(deps: any)
	local states: { [any]: any } = {}
	local self = {}

	local function drop(player: any, state: any)
		if states[player] == state then
			states[player] = nil
			if state.cancelTimer ~= nil then
				pcall(state.cancelTimer)
			end
		end
	end

	local function inWindow(state: any): boolean
		return deps.clock() - state.since <= deps.window
	end

	function self.poke(player: any): string
		local state = states[player]
		if state == nil then
			return "idle"
		elseif state.busy then
			return "busy"
		elseif not state.ready then
			return "waiting"
		elseif not inWindow(state) then
			drop(player, state)
			return "expired"
		elseif deps.travelling(player) == true then
			drop(player, state)
			return "cancelled"
		elseif not deps.alive(player) then
			return "waiting"
		end
		local stage = deps.stage(player)
		if stage == nil then
			drop(player, state)
			return "cancelled"
		elseif stage == "none" then
			drop(player, state) -- disarmed: a campfire bought later does not teleport
			deps.noHideout(player)
			return "no-hideout"
		elseif not deps.hasPlot(player) then
			return "waiting"
		elseif deps.walked(player, state.origin) == true then
			drop(player, state)
			return "walked"
		end
		state.busy = true
		deps.spawn(function()
			deps.go(player, function()
				return states[player] == state
					and inWindow(state)
					and not deps.walked(player, state.origin)
					and deps.travelling(player) ~= true
			end)
			drop(player, state) -- once only, whatever the result
		end)
		return "going"
	end

	-- An import happened: one go home is wanted. A state already armed is kept (once only).
	function self.arm(player: any)
		if states[player] == nil then
			states[player] = { ready = false, busy = false, since = 0, origin = nil }
		end
	end

	-- The character exists, lives and has a root part: the window starts now.
	function self.characterReady(player: any)
		local state = states[player]
		if state == nil or state.busy then
			return
		end
		local origin = deps.position(player)
		if origin == nil or not deps.alive(player) then
			return
		end
		state.ready = true
		state.origin = origin
		state.since = deps.clock()
		if state.cancelTimer ~= nil then
			pcall(state.cancelTimer)
		end
		if deps.delay ~= nil then
			state.cancelTimer = deps.delay(deps.window + 1, function()
				state.cancelTimer = nil
				if states[player] == state and not state.busy then
					self.poke(player)
				end
			end)
		end
	end

	function self.cancel(player: any)
		local state = states[player]
		if state ~= nil and not state.busy then
			drop(player, state)
		end
	end

	function self.forget(player: any)
		local state = states[player]
		if state ~= nil then
			state.busy = false
			drop(player, state)
		end
	end

	function self.armed(player: any): boolean
		return states[player] ~= nil
	end

	return self
end

return HideoutRules
