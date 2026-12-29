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
-- answer (arm, character ready, plot announced). The window starts at the player's FIRST character-ready (a lasting
-- record, kept while unarmed, erased only by forget) and is enforced on arm, on every poke, after streaming and by
-- one expiry timer. A late arm past the window or after a walk of more than the limit stays disarmed.
--   deps.clock(), deps.window (seconds), deps.alive(player), deps.travelling(player),
--   deps.position(player) -> any? (nil without a root part), deps.walked(player, origin) -> boolean,
--   deps.stage(player) -> string?, deps.hasPlot(player), deps.go(player, guard) -> string (may yield),
--   deps.noHideout(player) (notice), deps.spawn(fn) (starts fn without blocking the caller),
--   deps.delay(seconds, fn) -> cancel function (optional)
--
-- The wait before characterReady: a character is announced (CharacterAdded) before it is parented and placed at its
-- spawn. Callback style so tests drive it without a scheduler. Ends only when parented (then one deferred step for
-- the spawn placement, a recheck, then onReady), when gone, or at the safety cap (warn). Every exit disconnects.
--   deps.parented() -> boolean, deps.onParented(fn) -> disconnect, deps.current() -> boolean (still this player's
--   character and the player is present), deps.onGone(fn) -> disconnect (replaced, removed or player left),
--   deps.defer(fn) (runs fn after one step), deps.ready() -> boolean (alive with a root part; may yield),
--   deps.delay(seconds, fn) -> cancel, deps.cap (seconds), deps.warn(text)
function HideoutRules.awaitPlaced(deps: any, onReady: () -> ())
	local finished = false
	local disconnects: { () -> () } = {}
	local function finish()
		if finished then
			return
		end
		finished = true
		for _, disconnect in ipairs(disconnects) do
			pcall(disconnect)
		end
		table.clear(disconnects)
	end
	local function place()
		deps.defer(function()
			if finished then
				return
			end
			local ok = deps.current() and deps.ready() and deps.current() and not finished
			finish()
			if ok then
				onReady()
			end
		end)
	end
	local placing = false
	local function check()
		if finished or placing or not deps.parented() then
			return
		end
		placing = true
		place()
	end
	table.insert(
		disconnects,
		deps.onGone(function()
			finish()
		end)
	)
	table.insert(disconnects, deps.onParented(check))
	local cancel = deps.delay(deps.cap, function()
		if not finished then
			finish()
			deps.warn("character was not parented in time; hideout arrival skipped")
		end
	end)
	table.insert(disconnects, cancel)
	if not deps.current() then
		finish()
		return
	end
	check() -- the connection came after the first possible change
end

function HideoutRules.newArrival(deps: any)
	-- records: lasting per player, written also while unarmed; only `forget` erases it.
	--   { since = clock of the first character-ready, origin = where the current character spawned, character }
	-- states: the armed token (ready/busy/timer); cancel, expiry, walking away and use only disarm.
	local records: { [any]: any } = {}
	local states: { [any]: any } = {}
	local self = {}

	local function drop(player: any, state: any)
		if states[player] == state then
			states[player] = nil
			if state.cancelTimer ~= nil then
				pcall(state.cancelTimer)
				state.cancelTimer = nil
			end
		end
	end

	local function inWindow(record: any): boolean
		return deps.clock() - record.since <= deps.window
	end

	local function currentCharacter(player: any): any
		if deps.character ~= nil then
			return deps.character(player)
		end
		return nil
	end

	function self.poke(player: any): string
		local state = states[player]
		local record = records[player]
		if state == nil then
			return "idle"
		elseif state.busy then
			return "busy"
		elseif record == nil then
			return "waiting"
		elseif not inWindow(record) then
			drop(player, state)
			return "expired"
		elseif deps.travelling(player) == true then
			drop(player, state)
			return "cancelled"
		elseif record.character ~= currentCharacter(player) then
			return "waiting" -- respawn gap: the record still describes the old character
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
		elseif deps.walked(player, record.origin) == true then
			drop(player, state)
			return "walked"
		end
		state.busy = true
		deps.spawn(function()
			deps.go(player, function()
				local now = records[player]
				return states[player] == state
					and now ~= nil
					and inWindow(now)
					and now.character == currentCharacter(player)
					and not deps.walked(player, now.origin)
					and deps.travelling(player) ~= true
			end)
			drop(player, state) -- once only, whatever the result
		end)
		return "going"
	end

	local function startTimer(player: any, state: any, record: any)
		if state.cancelTimer ~= nil then
			pcall(state.cancelTimer)
			state.cancelTimer = nil
		end
		if deps.delay == nil then
			return
		end
		local remaining = math.max(0, deps.window - (deps.clock() - record.since))
		state.cancelTimer = deps.delay(remaining + 1, function()
			state.cancelTimer = nil
			if states[player] == state and not state.busy then
				self.poke(player)
			end
		end)
	end

	-- An import happened: one go home is wanted. A state already armed is kept (once only). A late arm is judged
	-- against the lasting record: past the window or walked away, it silently stays disarmed.
	function self.arm(player: any)
		if states[player] ~= nil then
			return
		end
		local record = records[player]
		if record ~= nil then
			if not inWindow(record) then
				return
			end
			-- A record of an older character (respawn gap) has nothing to compare the new position with.
			if
				record.character == currentCharacter(player)
				and deps.position(player) ~= nil
				and deps.walked(player, record.origin) == true
			then
				return
			end
		end
		local state = { busy = false }
		states[player] = state
		if record ~= nil then
			startTimer(player, state, record)
		end
	end

	-- The character exists, lives and has a root part. The first one starts the window; a respawn replaces origin
	-- and character but keeps the window. A new character during streaming drops the armed move.
	function self.characterReady(player: any)
		local origin = deps.position(player)
		if origin == nil or not deps.alive(player) then
			return
		end
		local record = records[player]
		if record == nil then
			record = { since = deps.clock() }
			records[player] = record
		end
		record.origin = origin
		record.character = if deps.character ~= nil then deps.character(player) else nil
		local state = states[player]
		if state == nil then
			return
		elseif state.busy then
			state.busy = false
			drop(player, state)
			return
		end
		startTimer(player, state, record)
	end

	function self.cancel(player: any)
		local state = states[player]
		if state ~= nil then
			state.busy = false
			drop(player, state)
		end
	end

	function self.forget(player: any)
		self.cancel(player)
		records[player] = nil
	end

	function self.armed(player: any): boolean
		return states[player] ~= nil
	end

	return self
end

return HideoutRules
