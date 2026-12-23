--!strict
-- Pure owner of which camp enemies of a realm exist. A camp is dormant until a player comes near, spawns once,
-- and is removed again when everybody is far away. A killed enemy stays dead for a while and never respawns
-- while a player is near its camp. Distances are horizontal studs.
--
-- camps = { { x, z, enemies = { { x, y, z, ... } } } }; an enemy entry is handed to ports.spawn as it is.
-- ports (none may yield):
--   playerPositions() -> { { x, z } }           living players only
--   spawn(enemy) -> (handle?, permanent?)       permanent = it can never work, do not try again
--   isAlive(handle) -> boolean
--   despawn(handle)
--   now() -> seconds

local CampDirector = {}

CampDirector.ACTIVATE_RADIUS = 350
CampDirector.DESPAWN_RADIUS = 500
CampDirector.RESPAWN_SECONDS = 600
CampDirector.CAMPS_PER_STEP = 2
CampDirector.SAFE_SPAWN_RADIUS = 60 -- no enemy appears this close to a player
CampDirector.MAX_FAILURES = 3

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
			table.insert(slots, { enemy = enemy, handle = nil, deadUntil = 0, failures = 0, givenUp = false })
		end
		states[index] = { x = camp.x, z = camp.z, index = index, active = false, slots = slots }
	end

	local function remove(slot: any)
		local handle = slot.handle
		slot.handle = nil
		ports.despawn(handle)
	end

	local function reap(state: any)
		for _, slot in ipairs(state.slots) do
			if slot.handle ~= nil and not ports.isAlive(slot.handle) then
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

	local function activate(state: any, players: { any })
		state.active = true
		for _, slot in ipairs(state.slots) do
			if
				slot.handle == nil
				and not slot.givenUp
				and ports.now() >= slot.deadUntil
				and nearest(slot.enemy, players) >= CampDirector.SAFE_SPAWN_RADIUS
			then
				local ok, handle, permanent = pcall(ports.spawn, slot.enemy)
				if ok and handle ~= nil then
					slot.handle = handle
				else
					slot.failures += 1
					slot.givenUp = (ok and permanent == true) or slot.failures >= CampDirector.MAX_FAILURES
				end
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

	function self.shutdown()
		for _, state in ipairs(states) do
			deactivate(state)
		end
	end

	return self
end

return CampDirector
