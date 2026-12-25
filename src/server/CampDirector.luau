--!strict
-- Pure owner of which camp enemies of a realm exist. A camp is dormant until a player comes near, spawns once,
-- and is removed again when everybody is far away. A killed enemy stays dead for a while and never respawns
-- while a player is near its camp. Distances are horizontal studs.
--
-- camps = { { x, z, guard?, enemies = { { x, y, z, ... } } } }; an enemy entry is handed to ports.spawn as it is.
-- An enemy skipped because a player stood too near is tried again while its camp is active.
-- A camp with a guard id protects the loot of that site: cleared(id) says whether its enemies were beaten. While
-- it is active it also retries failed spawns, so the loot cannot stay locked for good. A plain camp does not.
-- ports (none may yield):
--   playerPositions() -> { { x, z } }           living players only
--   spawn(enemy) -> (handle?, permanent?)       permanent = it can never work, do not try again
--   isAlive(handle) -> boolean
--   despawn(handle)
--   now() -> seconds
--   guardGivenUp(guard)                         an enemy of a guard camp can never appear; once per camp

local CampDirector = {}

CampDirector.ACTIVATE_RADIUS = 350
CampDirector.DESPAWN_RADIUS = 500
CampDirector.RESPAWN_SECONDS = 600
CampDirector.CAMPS_PER_STEP = 2
CampDirector.SAFE_SPAWN_RADIUS = 60 -- no enemy appears this close to a player
CampDirector.MAX_FAILURES = 3
CampDirector.RETRY_SECONDS = 10 -- an active guard camp waits this long after a failed spawn

local function nearest(at: any, players: { any }): number
	local best = math.huge
	for _, player in ipairs(players) do
		best = math.min(best, math.sqrt((at.x - player.x) ^ 2 + (at.z - player.z) ^ 2))
	end
	return best
end

function CampDirector.new(camps: { any }, ports: any): any
	local self: any = {}
	local states: { any } = {}
	for index, camp in ipairs(camps) do
		local slots = {}
		for _, enemy in ipairs(camp.enemies) do
			table.insert(slots, {
				enemy = enemy,
				handle = nil,
				killed = false, -- beaten since it last appeared; survives a despawn of the camp
				deadUntil = 0,
				retryAt = 0,
				failures = 0,
				givenUp = false,
				skipped = false, -- not attempted the last time, a player stood too near
			})
		end
		states[index] = {
			x = camp.x,
			z = camp.z,
			guard = camp.guard,
			index = index,
			active = false,
			warned = false,
			slots = slots,
		}
	end

	local function remove(slot: any)
		local handle = slot.handle
		slot.handle = nil
		ports.despawn(handle)
	end

	local function reap(state: any)
		for _, slot in ipairs(state.slots) do
			if slot.handle ~= nil and not ports.isAlive(slot.handle) then
				slot.killed = true
				slot.deadUntil = ports.now() + CampDirector.RESPAWN_SECONDS
				remove(slot)
			end
		end
	end

	local function deactivate(state: any)
		for _, slot in ipairs(state.slots) do
			if slot.handle ~= nil then
				remove(slot)
			end
		end
		state.active = false
	end

	local function trySpawn(state: any, slot: any, players: { any })
		if nearest(slot.enemy, players) < CampDirector.SAFE_SPAWN_RADIUS then
			slot.skipped = true
			return
		end
		slot.skipped = false
		slot.killed = false -- its time is over, also when this spawn fails
		local ok, handle, permanent = pcall(ports.spawn, slot.enemy)
		if ok and handle ~= nil then
			slot.handle = handle
			return
		end
		slot.failures += 1
		slot.retryAt = ports.now() + CampDirector.RETRY_SECONDS
		slot.givenUp = (ok and permanent == true) or slot.failures >= CampDirector.MAX_FAILURES
		if slot.givenUp and state.guard ~= nil and not state.warned then
			state.warned = true
			ports.guardGivenUp(state.guard)
		end
	end

	local function activate(state: any, players: { any })
		state.active = true
		for _, slot in ipairs(state.slots) do
			if slot.handle == nil and not slot.givenUp and ports.now() >= slot.deadUntil then
				trySpawn(state, slot, players)
			end
		end
	end

	-- Enemies of an active camp that never appeared: in a guard camp all of them, in a plain camp only those
	-- skipped for a near player. The beaten ones are left alone: they come back only when the camp is entered again.
	local function retryMissing(state: any, players: { any })
		for _, slot in ipairs(state.slots) do
			if
				slot.handle == nil
				and not slot.killed
				and not slot.givenUp
				and (state.guard ~= nil or slot.skipped)
				and ports.now() >= slot.retryAt
			then
				trySpawn(state, slot, players)
			end
		end
	end

	function self.step()
		local players = ports.playerPositions()
		local waiting = {}
		for _, state in ipairs(states) do
			local distance = nearest(state, players)
			if state.active then
				reap(state)
				if distance > CampDirector.DESPAWN_RADIUS then
					deactivate(state)
				else
					retryMissing(state, players)
				end
			elseif distance <= CampDirector.ACTIVATE_RADIUS then
				table.insert(waiting, { state = state, distance = distance })
			end
		end
		table.sort(waiting, function(a, b)
			return if a.distance ~= b.distance then a.distance < b.distance else a.state.index < b.state.index
		end)
		for index = 1, math.min(#waiting, CampDirector.CAMPS_PER_STEP) do
			activate(waiting[index].state, players)
		end
	end

	-- True when every enemy of every camp with this guard id was beaten (or can never appear). A dormant camp
	-- and one that was despawned alive are not cleared; an unknown id is not either.
	function self.cleared(guard: string): boolean
		local found = false
		for _, state in ipairs(states) do
			if state.guard ~= nil and state.guard == guard then
				found = true
				for _, slot in ipairs(state.slots) do
					if not (slot.killed or slot.givenUp) then
						return false
					end
				end
			end
		end
		return found
	end

	function self.shutdown()
		for _, state in ipairs(states) do
			deactivate(state)
		end
	end

	return self
end

return CampDirector
