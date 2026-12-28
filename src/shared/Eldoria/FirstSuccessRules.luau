--!strict
-- Pure per-player state of the starter mission "Erster Erfolg" (issue #443). No Roblox services, no clock: the
-- caller passes the time. One tracker per server; a player is any table key.
--
--   idle  --start-->  guard  --guardGone-->  chest  --looted-->  done
--
-- Every event carries the encounter id that start() returned, so an event of an earlier encounter (a guard that
-- died after the run had already ended) is rejected as stale. A repeated event is rejected as duplicate. Death or
-- the end of a run before the loot re-arms the player (back to idle, a later run start begins a new encounter);
-- done is final for the server session. The guard being gone for ANY cause unlocks the chest: no soft lock.

export type State = "idle" | "guard" | "chest" | "done"
export type Snapshot = {
	state: State,
	id: number?,
	startedAt: number?,
	killedAt: number?,
	lootedAt: number?,
}
export type Tracker = {
	start: (player: any, now: number) -> (boolean, string, number?),
	guardGone: (player: any, id: any, now: number) -> (boolean, string),
	looted: (player: any, id: any, now: number) -> (boolean, string),
	abandon: (player: any, id: any?) -> (boolean, string),
	state: (player: any) -> State,
	snapshot: (player: any) -> Snapshot,
	forget: (player: any) -> (),
	finishUser: (player: any) -> boolean,
	isFinished: (player: any) -> boolean,
}

local FirstSuccessRules = {}

-- Steps the client sees (attribute EldoriaMissionStep): guard and chest are the states above; after the loot the step
-- is "exit" (the Lantern Bridge stands) or "exit_far" (no free spot for it: the normal extraction points).
-- Localisation keys (Loc) of the objective line, its sub-line and the hint per input device.
FirstSuccessRules.OBJECTIVE_KEYS = table.freeze({
	guard = "mission.first.guard",
	chest = "mission.first.chest",
	exit = "mission.first.exit",
	exit_far = "mission.first.exit_far",
})
FirstSuccessRules.SUB_KEYS = table.freeze({
	guard = "mission.first.guard_sub",
	chest = "mission.first.chest_sub",
	exit = "mission.first.exit_sub",
	exit_far = "mission.first.exit_far_sub",
})
local HINTS = table.freeze({ guard = "attack", chest = "open", exit = "extract", exit_far = "extract" })
local DEVICES = table.freeze({ mouse = true, touch = true, gamepad = true })

local function isTime(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function FirstSuccessRules.objectiveKey(state: any): string?
	return (FirstSuccessRules.OBJECTIVE_KEYS :: any)[state]
end

function FirstSuccessRules.subKey(step: any): string?
	return (FirstSuccessRules.SUB_KEYS :: any)[step]
end

-- device: "mouse" | "touch" | "gamepad"; anything else counts as mouse.
function FirstSuccessRules.hintKey(step: any, device: any): string?
	local action = (HINTS :: any)[step]
	if action == nil then
		return nil
	end
	local known = if (DEVICES :: any)[device] then device else "mouse"
	return "mission.first.hint_" .. action .. "_" .. known
end

-- The step after the loot.
function FirstSuccessRules.stepAfterLoot(hasExit: boolean): string
	return if hasExit then "exit" else "exit_far"
end

-- What the result panel may claim: the reward, only when this run's mission was looted, the run ended "extracted" and
-- the granted lots ({ { lotId, qty } }) contain it. Worn gear is part of the lots (RunController), so a cap on the
-- head counts and a cap that was dropped on the way does not.
function FirstSuccessRules.extractedItem(looted: any, outcome: any, lots: any, itemId: string): string?
	if looted ~= true or outcome ~= "extracted" or type(lots) ~= "table" then
		return nil
	end
	for _, lot in ipairs(lots) do
		if type(lot) == "table" and lot.lotId == itemId and type(lot.qty) == "number" and lot.qty >= 1 then
			return itemId
		end
	end
	return nil
end

function FirstSuccessRules.new(): Tracker
	local entries: { [any]: any } = {}
	local nextId = 0
	-- Finished missions by UserId: a rejoin (a new player object) stays done. Unfinished state is per object.
	local finishedUsers: { [any]: boolean } = {}

	local function userIdOf(player: any): any
		local kind = type(player)
		if kind ~= "table" and kind ~= "userdata" then
			return nil
		end
		local ok, value = pcall(function()
			return player.UserId
		end)
		if ok and type(value) == "number" then
			return value
		end
		return nil
	end

	local function entryOf(player: any): any
		local entry = entries[player]
		if entry == nil then
			entry = {
				state = "idle",
				id = nil,
				startedAt = nil,
				killedAt = nil,
				lootedAt = nil,
				finished = false,
			}
			entries[player] = entry
		end
		return entry
	end

	-- nil = the event belongs to the current encounter, else the rejection code.
	local function mismatch(entry: any, id: any): string?
		if entry.id == nil or id ~= entry.id then
			return "stale"
		end
		return nil
	end

	local self = {} :: Tracker

	function self.start(player: any, now: number): (boolean, string, number?)
		if not isTime(now) then
			return false, "bad_time", nil
		end
		local entry = entryOf(player)
		local userId = userIdOf(player)
		if entry.finished or (userId ~= nil and finishedUsers[userId] == true) then
			return false, "done", nil
		end
		if entry.state ~= "idle" then
			return false, "active", nil
		end
		nextId += 1
		entry.state = "guard"
		entry.id = nextId
		entry.startedAt = now
		entry.killedAt = nil
		entry.lootedAt = nil
		return true, "ok", nextId
	end

	function self.guardGone(player: any, id: any, now: number): (boolean, string)
		if not isTime(now) then
			return false, "bad_time"
		end
		local entry = entryOf(player)
		local stale = mismatch(entry, id)
		if stale then
			return false, stale
		end
		if entry.state == "guard" then
			entry.state = "chest"
			entry.killedAt = now
			return true, "ok"
		end
		return false, "duplicate"
	end

	function self.looted(player: any, id: any, now: number): (boolean, string)
		if not isTime(now) then
			return false, "bad_time"
		end
		local entry = entryOf(player)
		local stale = mismatch(entry, id)
		if stale then
			return false, stale
		end
		if entry.state == "guard" then
			return false, "locked"
		end
		if entry.state == "chest" then
			entry.state = "done"
			entry.finished = true
			entry.lootedAt = now
			local userId = userIdOf(player)
			if userId ~= nil then
				finishedUsers[userId] = true
			end
			return true, "ok"
		end
		return false, "duplicate"
	end

	-- Death or the end of the run: before the loot the player is armed again; the encounter id stays valid for
	-- nothing afterwards. With an id, only that encounter is abandoned.
	function self.abandon(player: any, id: any?): (boolean, string)
		local entry = entryOf(player)
		if id ~= nil and mismatch(entry, id) then
			return false, "stale"
		end
		if entry.state ~= "guard" and entry.state ~= "chest" then
			return false, "nothing"
		end
		entry.state = "idle"
		entry.id = nil
		entry.startedAt = nil
		entry.killedAt = nil
		return true, "ok"
	end

	function self.state(player: any): State
		local entry = entries[player]
		if entry == nil then
			return "idle"
		end
		return entry.state
	end

	function self.snapshot(player: any): Snapshot
		local entry = entryOf(player)
		return {
			state = entry.state,
			id = entry.id,
			startedAt = entry.startedAt,
			killedAt = entry.killedAt,
			lootedAt = entry.lootedAt,
		}
	end

	-- A grant went through: the UserId is finished whatever encounter (or object) it came from, so an abandoned
	-- encounter whose chest was still open cannot pay out a second time. Writes only the finishedUsers set: no entry
	-- is made for a departed player. False without a numeric UserId.
	function self.finishUser(player: any): boolean
		local userId = userIdOf(player)
		if userId == nil then
			return false
		end
		finishedUsers[userId] = true
		return true
	end

	function self.isFinished(player: any): boolean
		local entry = entries[player]
		if entry ~= nil and entry.finished then
			return true
		end
		local userId = userIdOf(player)
		return userId ~= nil and finishedUsers[userId] == true
	end

	-- The player object left: its entry goes (an unfinished mission is forgotten); a finished one stays by UserId.
	-- Only this object's entry: a rejoined player object has its own entry and is not touched.
	function self.forget(player: any)
		entries[player] = nil
	end

	return self
end

return FirstSuccessRules
