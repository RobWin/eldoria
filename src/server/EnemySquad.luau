--!strict
--[[
	EnemySquad - the shared part of a camp's mind: who may attack now, who stands where, and how the group walks. Pure.

	Turns: at most TURNS enemies attack one player at the same time, over all camps; the others move and threaten. A
	boss always has a turn. Whoever has waited longest is next. A turn that is not used expires.
	Formations: angles around the target, measured from the side the group comes from.
]]

local EnemySquad = {}

EnemySquad.TURNS = 2
EnemySquad.RALLY_TURNS = 3
EnemySquad.TURN_SECONDS = 5
EnemySquad.REQUEST_SECONDS = 1

-- Angle of member `index` of `count` around the target; 0 = in front, 180 = behind it.
function EnemySquad.slotAngle(formation: string, index: number, count: number): number
	if formation == "solo" or count <= 1 then
		return 0
	elseif formation == "encircle" then
		return (index - 1) * 360 / count
	end
	local side = if index % 2 == 0 then 1 else -1
	local rank = index // 2 -- 0, 1, 1, 2, 2
	if formation == "line" then
		return side * rank * 28
	elseif formation == "pincer" then
		return if rank == 0 then 0 else side * math.min(105 + (rank - 1) * 35, 170)
	end
	return side * rank * 50 -- swarm: a loose half circle
end

function EnemySquad.isFlank(angle: number): boolean
	local turned = angle % 360
	return turned >= 60 and turned <= 300
end

-- Place in a walking column behind a leader: pairs, `index` 1, 2, ... Returns studs behind and to the right.
function EnemySquad.marchOffset(index: number): (number, number)
	local row = (index + 1) // 2
	return row * 6, if index % 2 == 1 then -3 else 3
end

-- The turns of all camps. holders[target][enemy] = expiry; requests[target][enemy] = { at, waited since }.
function EnemySquad.newTurns(): any
	local self: any = {}
	local holders: { [any]: { [any]: number } } = {}
	local requests: { [any]: { [any]: any } } = {}

	-- limit: how many may attack this target now. Returns true while the enemy has a turn.
	function self.request(target: any, enemy: any, now: number, lastStrike: number, limit: number): boolean
		local held = holders[target] or {}
		holders[target] = held
		local asked = requests[target] or {}
		requests[target] = asked
		local count = 0
		for other, expires in pairs(held) do
			if expires <= now then
				held[other] = nil
			else
				count += 1
			end
		end
		if held[enemy] then
			return true
		end
		asked[enemy] = { at = now, since = lastStrike }
		local before = 0
		for other, entry in pairs(asked) do
			if now - entry.at > EnemySquad.REQUEST_SECONDS then
				asked[other] = nil
			elseif other ~= enemy and not held[other] and entry.since < lastStrike then
				before += 1
			end
		end
		if count + before >= limit then
			return false
		end
		held[enemy] = now + EnemySquad.TURN_SECONDS
		asked[enemy] = nil
		return true
	end

	local function remove(book: any, enemy: any)
		for target, entries in pairs(book) do
			entries[enemy] = nil
			if next(entries) == nil then
				book[target] = nil
			end
		end
	end

	-- An attack that is under way keeps its turn.
	function self.keep(enemy: any, now: number)
		for _, held in pairs(holders) do
			if held[enemy] then
				held[enemy] = now + EnemySquad.TURN_SECONDS
			end
		end
	end

	function self.release(enemy: any)
		remove(holders, enemy)
	end

	-- The enemy is gone.
	function self.forget(enemy: any)
		remove(holders, enemy)
		remove(requests, enemy)
	end

	return self
end

return EnemySquad
