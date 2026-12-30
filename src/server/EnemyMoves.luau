--!strict
--[[
	EnemyMoves - every way an enemy can hit, as data. ALL NUMBERS ARE PLACEHOLDERS until playtests.

	windup    seconds the player can see the blow coming; nil = the enemy type's own (EnemyAttackProfiles)
	reach     extra studs a target may have moved away and still be hit; nil = the enemy type's own
	damage    factor on the enemy's damage
	recover   seconds after the blow in which the enemy stands open
	from, to  distance to the target at which the move can be chosen
	sweep     hits every player in the half circle in front
	dash      runs this far at a spot fixed when the dash begins, so stepping aside avoids it
	tell      seconds of standing still before a dash
	feint     starts a blow, breaks it off, then makes a real one with its own full wind-up
	tier      "heavy" = this blow staggers a player it hits unblocked. Used only by the directional melee prototype
	          (HitReaction)
	directions  where the blow may come from, as the ENEMY sees it (attack directions of DirectionalMeleeRules). Used only
	          in the Studio-only directional prototype (docs/DIRECTIONAL-MELEE.md). The rows are shared by all enemies:
	          the chosen direction is passed on with the blow and never written here.

	A combo is a list of moves that may follow a blow, each with its own wind-up and at least MIN_RECOVER seconds after
	the one before. One turn has at most MAX_BLOWS blows, the first one included, and at most MAX_TURN_DAMAGE as the sum
	of their factors.

	EnemyMoves.shots are not blows: at the end of the wind-up an arrow or a bolt is released (EnemyShotRules). Only a
	personality with `shot` uses one, instead of its blows while the target is not close; never in a combo.
	shot      kind of EnemyShotRules
	to        farthest distance to the target at which it is chosen
	cooldown  seconds from the beginning of one shot to the next

	Fairness (tested): every blow is visible for at least MIN_WARNING seconds and leaves the enemy open afterwards.
]]

export type Move = {
	id: string,
	windup: number?,
	reach: number?,
	damage: number,
	recover: number,
	from: number,
	to: number,
	sweep: boolean?,
	dash: number?,
	tell: number?,
	feint: number?,
	tier: string?,
	directions: { string },
}

export type Shot = {
	id: string,
	shot: string,
	windup: number,
	damage: number,
	recover: number,
	to: number,
	cooldown: number,
}

export type Combo = { weight: number, moves: { string } }

local EnemyMoves = {}

EnemyMoves.MIN_WARNING = 0.3
EnemyMoves.MIN_RECOVER = 0.35
EnemyMoves.MAX_BLOWS = 3
EnemyMoves.MAX_TURN_DAMAGE = 2.5

local ANY = { "left", "right", "middle" }

EnemyMoves.byId = {
	strike = { id = "strike", damage = 1, recover = 0.7, from = 0, to = 7, directions = ANY },
	quick = {
		id = "quick",
		windup = 0.3,
		reach = 1.5,
		damage = 0.7,
		recover = 0.45,
		from = 0,
		to = 6,
		directions = ANY,
	},
	heavy = {
		id = "heavy",
		windup = 0.8,
		reach = 2.5,
		damage = 1.5,
		recover = 1,
		from = 0,
		to = 7,
		tier = "heavy",
		directions = ANY,
	},
	sweep = {
		id = "sweep",
		windup = 0.95,
		reach = 3,
		damage = 1.2,
		recover = 1.1,
		from = 0,
		to = 8,
		sweep = true,
		directions = { "left", "right" },
	},
	charge = {
		id = "charge",
		windup = 0.3,
		reach = 1.5,
		damage = 1.3,
		recover = 1.2,
		from = 9,
		to = 24,
		tell = 0.5,
		dash = 26,
		tier = "heavy",
		directions = { "middle" },
	},
	feint = {
		id = "feint",
		windup = 0.35,
		reach = 1.5,
		damage = 1,
		recover = 0.9,
		from = 0,
		to = 7,
		feint = 0.3,
		directions = ANY,
	},
} :: { [string]: Move }

EnemyMoves.shots = {
	arrow = { id = "arrow", shot = "arrow", windup = 0.9, damage = 0.9, recover = 0.8, to = 45, cooldown = 3 },
	bolt = { id = "bolt", shot = "bolt", windup = 1, damage = 1, recover = 0.8, to = 45, cooldown = 3.5 },
} :: { [string]: Shot }

-- One of the moves in `weights` (move id -> weight) that fits the distance; nil when none does. `roll` is 0..1.
function EnemyMoves.pick(weights: { [string]: number }, distance: number, roll: number): Move?
	local ids: { string } = {}
	local total = 0
	for id, weight in pairs(weights) do
		local move = EnemyMoves.byId[id]
		if move and weight > 0 and distance >= move.from and distance <= move.to then
			table.insert(ids, id)
			total += weight
		end
	end
	table.sort(ids) -- the order of pairs is not defined; the same roll must give the same move
	local mark = math.clamp(roll, 0, 1) * total
	for _, id in ipairs(ids) do
		mark -= weights[id]
		if mark <= 0 then
			return EnemyMoves.byId[id]
		end
	end
	return nil
end

-- One of the directions of a move. `roll` is 0..1.
function EnemyMoves.directionOf(move: Move, roll: number): string
	local list = move.directions
	return list[math.min(math.floor(math.clamp(roll, 0, 1) * #list) + 1, #list)]
end

-- One of the combos by weight. `roll` is 0..1.
function EnemyMoves.pickCombo(combos: { Combo }, roll: number): Combo?
	local total = 0
	for _, combo in ipairs(combos) do
		total += combo.weight
	end
	local mark = math.clamp(roll, 0, 1) * total
	for _, combo in ipairs(combos) do
		mark -= combo.weight
		if mark <= 0 then
			return combo
		end
	end
	return combos[#combos]
end

-- Whether one more blow fits into a turn that has had `blows` with `damage` together.
function EnemyMoves.fitsTurn(blows: number, damage: number, move: Move): boolean
	return blows < EnemyMoves.MAX_BLOWS and damage + move.damage <= EnemyMoves.MAX_TURN_DAMAGE + 1e-6
end

local function isWeight(value: any): boolean
	return type(value) == "number" and value > 0 and value < math.huge
end

-- What is wrong with the moves and combos of a personality; nil = nothing.
function EnemyMoves.problem(weights: any, combos: any): string?
	for id, weight in pairs(weights or {}) do
		if not EnemyMoves.byId[id] then
			return "unknown move " .. tostring(id)
		elseif not isWeight(weight) then
			return "bad weight of move " .. id
		end
	end
	if combos == nil then
		return nil
	elseif type(combos) ~= "table" or #combos == 0 then
		return "combos without an entry"
	end
	for index, combo in ipairs(combos) do
		local name = "combo " .. index
		if type(combo) ~= "table" or not isWeight(combo.weight) then
			return name .. ": bad weight"
		elseif type(combo.moves) ~= "table" or #combo.moves == 0 then
			return name .. ": no moves"
		elseif #combo.moves > EnemyMoves.MAX_BLOWS - 1 then
			return name .. ": too many blows"
		end
		local damage = 0
		for _, id in ipairs(combo.moves) do
			local move = EnemyMoves.byId[id]
			if not move then
				return name .. ": unknown move " .. tostring(id)
			elseif move.dash or move.feint or move.from > 0 then
				return name .. ": " .. id .. " cannot follow a blow"
			end
			damage += move.damage
		end
		if damage >= EnemyMoves.MAX_TURN_DAMAGE then
			return name .. ": too much damage"
		end
	end
	return nil
end

return EnemyMoves
