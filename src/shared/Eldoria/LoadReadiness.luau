--!strict
--[[
	LoadReadiness (#12 slice 1b): pure decisions of the consumers of the player load gate
	(src/server/PlayerLoadGate.luau publishes the Player attribute EldoriaLoadState). No Instance or
	service access, no requires: callers pass the attribute value and inject the signal hook, so every
	rule runs in Lune.

	Only "Ready" counts as loaded. "Loading", "Failed" and nil are NOT loaded: in production
	EldoriaServer's PlayerAdded usually runs before EldoriaPersistence publishes "Loading", so nil
	means "wait", never "loaded". A persistence script that never runs leaves nil, so every mutator
	stays closed (fail closed). "Failed" is final for the session: nothing is granted, and in Studio
	(no Kick there) the session stays locked for inventory mutations.

	Actions: "grant" (do it now), "wait" (not yet; re-check on the next state change), "skip" (never
	in this session: Failed, or already done).
]]

local LoadReadiness = {}

LoadReadiness.READY = "Ready"
LoadReadiness.LOADING = "Loading"
LoadReadiness.FAILED = "Failed"
LoadReadiness.ATTRIBUTE = "EldoriaLoadState"
-- True on the player while the server still waits for what travelled with them (Transit, ADR 0024).
LoadReadiness.ARRIVAL_PENDING_ATTRIBUTE = "EldoriaArrivalPending"
-- The race chosen in this session, published by EldoriaRaceSystem.
LoadReadiness.RACE_ATTRIBUTE = "EldoriaRace"
-- Distance to the box of a RealmGate part that still counts as "in front of the gate".
LoadReadiness.RACE_ZONE_STUDS = 20
-- The reason code a mutator answers while the player is not loaded. Not "invalid": a loot chest
-- drops its roll on "invalid" (WorldGrantRules.chestFinish).
LoadReadiness.refusalCode = "unavailable"

export type Action = "grant" | "wait" | "skip"

function LoadReadiness.isReady(state: any): boolean
	return state == LoadReadiness.READY
end

-- Only a final state stops waiting: Ready or Failed. Anything else (nil, "Loading", unknown) waits.
local function waitOrSkip(state: any): Action?
	if state == LoadReadiness.FAILED then
		return "skip"
	end
	if state ~= LoadReadiness.READY then
		return "wait"
	end
	return nil
end

-- Default session inventory on join. initialized = an inventory was already applied for this player
-- (persistence bridge EldoriaSetInventory or an earlier default); the loaded data then wins.
function LoadReadiness.joinDefaultAction(state: any, initialized: any): Action
	local early = waitOrSkip(state)
	if early then
		return early
	end
	if initialized then
		return "skip"
	end
	return "grant"
end

-- Starter kit on the first race commit. alreadyGranted = the top-up already ran this session.
function LoadReadiness.starterKitAction(state: any, alreadyGranted: any): Action
	local early = waitOrSkip(state)
	if early then
		return early
	end
	if alreadyGranted then
		return "skip"
	end
	return "grant"
end

export type RaceSelectorState = "never" | "wait" | "show" | "hide"

-- Local player attribute set by the settlement chest panel while it is open.
LoadReadiness.CHEST_PANEL_ATTRIBUTE = "EldoriaChestPanelOpen"

-- Race selection screen. The race is chosen in the hub (or the sandbox) before a gate is used, so a
-- realm never offers it ("never"). The sandbox asks once, while no race is known. The hub asks in front
-- of a gate (atGate), also when a race is known, so it can be changed there. "wait" keeps it hidden: not
-- at a gate, the profile is not loaded, or a race may still arrive with the player.
function LoadReadiness.raceSelector(
	role: any,
	state: any,
	hasSavedRace: any,
	arrivalPending: any,
	atGate: any,
	chestOpen: any
): RaceSelectorState
	if role == "realm" or (role ~= "hub" and hasSavedRace == true) then
		return "never"
	end
	if role == "hub" and chestOpen == true then
		return "hide" -- the settlement chest panel is open; the selector returns after it closes
	end
	if not LoadReadiness.isReady(state) or arrivalPending == true or (role == "hub" and atGate ~= true) then
		return "wait"
	end
	return "show"
end

-- x, y, z: the player in the gate's own space; sx, sy, sz: the gate's size.
function LoadReadiness.atGate(x: number, y: number, z: number, sx: number, sy: number, sz: number): boolean
	local dx = math.max(math.abs(x) - sx / 2, 0)
	local dy = math.max(math.abs(y) - sy / 2, 0)
	local dz = math.max(math.abs(z) - sz / 2, 0)
	return math.sqrt(dx * dx + dy * dy + dz * dz) <= LoadReadiness.RACE_ZONE_STUDS
end

-- A choice closes the screen until the player has left the zone.
function LoadReadiness.zoneDismissed(dismissed: boolean, atGate: boolean): boolean
	return dismissed and atGate
end

export type RaceChoice = "apply" | "same" | "travelling" | "busy" | "chosen"

-- The server's answer to a choice (the caller has checked realm and load state). The hub accepts a
-- change any time except while the player travels or a race is still being applied; elsewhere the race
-- is chosen once per session.
function LoadReadiness.raceChoice(
	role: any,
	current: any,
	chosen: any,
	travelling: any,
	applying: any
): RaceChoice
	if role ~= "hub" then
		return if current == nil then "apply" else "chosen"
	elseif travelling == true then
		return "travelling"
	elseif applying == true then
		return "busy"
	elseif current == chosen then
		return "same"
	end
	return "apply"
end

--[[
	Runs one deferred action once the load state allows it. subscribe(handler) must connect handler to
	the state-change signal and return a disconnect function; readState() reads the current state;
	decide(state) -> Action (re-evaluated at every check, so "initialized" is read at execution time);
	apply() performs the grant. The handler is connected FIRST and then run once with the current state
	(it may already be Ready or Failed). On "grant" or "skip" the connection is dropped and apply runs
	at most once. Returns cancel() (idempotent; call it when the player leaves).
]]
function LoadReadiness.drive(
	subscribe: (() -> ()) -> () -> (),
	readState: () -> any,
	decide: (any) -> Action,
	apply: () -> ()
): () -> ()
	local done = false
	local disconnect: (() -> ())? = nil
	local function cancel()
		done = true
		local d = disconnect
		disconnect = nil
		if d then
			d()
		end
	end
	local function check()
		if done then
			return
		end
		local action = decide(readState())
		if action == "wait" then
			return
		end
		cancel()
		if action == "grant" then
			apply()
		end
	end
	disconnect = subscribe(check)
	if done then
		-- check ran synchronously inside subscribe and finished: drop the fresh connection too.
		local d = disconnect
		disconnect = nil
		if d then
			d()
		end
		return cancel
	end
	check()
	return cancel
end

return LoadReadiness
