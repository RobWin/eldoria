--!strict
--[[
	Loot by enemy rank (issue #224 slice 4): pure, server-only rules (no Roblox globals, no requires), so the odds
	never replicate (ADR-0006). The random numbers `u` in [0, 1) are injected.
	Rank changes only how many of the enemy's own loot item drop and how likely the existing weapon and armor
	rolls succeed. ALL NUMBERS ARE PROPOSALS until playtests (docs/ENEMY-RANKS-DESIGN.md).
	An unknown or nil rank counts as bonus 0 and scale 1.
]]

local EnemyRankLoot = {}

-- countBonus is added to the base roll; chanceScale multiplies the weapon and armor drop chances.
EnemyRankLoot.RANKS = {
	Normal = { countBonus = 0, chanceScale = 1 },
	Veteran = { countBonus = 1, chanceScale = 1.5 },
	Elite = { countBonus = 2, chanceScale = 3 },
	Boss = { countBonus = 4, chanceScale = 3 },
} :: { [string]: { countBonus: number, chanceScale: number } }

-- Absolute limit of one count roll, whatever the archetype or the table says.
EnemyRankLoot.MAX_COUNT = 50

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function isUnit(u: any): boolean
	return isFinite(u) and u >= 0 and u < 1
end

local function isCount(n: any): boolean
	return isFinite(n) and n % 1 == 0 and n >= 1
end

local function rowOf(rank: any): { countBonus: number, chanceScale: number }?
	return if type(rank) == "string" then EnemyRankLoot.RANKS[rank] else nil
end

-- Base roll in [min, max] plus the rank bonus, at most MAX_COUNT. An invalid u gives min without a bonus; an invalid
-- range gives 0 (the caller reports it).
function EnemyRankLoot.rollCount(min: any, max: any, u: any, rank: any): number
	if not isCount(min) or not isCount(max) or min > max then
		return 0
	end
	if not isUnit(u) then
		return math.min(min, EnemyRankLoot.MAX_COUNT)
	end
	local row = rowOf(rank)
	local base = math.min(max, min + math.floor(u * (max - min + 1)))
	return math.min(base + (if row then row.countBonus else 0), EnemyRankLoot.MAX_COUNT)
end

-- The uChance to pass to WeaponLoot/ArmorLoot.rollEnemyDrop. They drop when uChance < chance, so u / scale is the
-- same as chance * scale and stays in [0, 1). An invalid u gives 1, which never drops.
function EnemyRankLoot.scaleChanceRoll(u: any, rank: any): number
	if not isUnit(u) then
		return 1
	end
	local row = rowOf(rank)
	return if row then u / row.chanceScale else u
end

-- Problems as text; an empty list means the table is usable and has exactly the ranks of `ranks` (EnemyStats.Ranks).
function EnemyRankLoot.validate(ranks: any): { string }
	local problems: { string } = {}
	if not isCount(EnemyRankLoot.MAX_COUNT) then
		table.insert(problems, "count limit must be a positive integer")
	end
	if type(ranks) ~= "table" then
		table.insert(problems, "no rank list")
		return problems
	end
	for rank in pairs(ranks) do
		if EnemyRankLoot.RANKS[rank] == nil then
			table.insert(problems, "no loot row for rank " .. tostring(rank))
		end
	end
	for rank, row in pairs(EnemyRankLoot.RANKS) do
		if ranks[rank] == nil then
			table.insert(problems, "unknown rank: " .. rank)
		end
		local bonus = row.countBonus
		if not isFinite(bonus) or bonus % 1 ~= 0 or bonus < 0 then
			table.insert(problems, "count bonus must be a non-negative integer: " .. rank)
		end
		if not isFinite(row.chanceScale) or row.chanceScale < 1 then
			table.insert(problems, "chance scale must be finite and at least 1: " .. rank)
		end
	end
	return problems
end

return EnemyRankLoot
