--!strict
--[[
	EnemyUtility - what an enemy wants right now. Pure. Every goal gets a score from the situation and the personality;
	the best one wins, with a little chance and a preference for what it is already doing, so two fights never run
	the same way and nobody dithers.

	goals  duty         its post, round or way
	       investigate  look at a suspicious place
	       search       a known player is out of sight
	       hold         the player left the guarded area: stand and watch
	       cover        shot at from a place it cannot reach: out of the line of fire
	       strike, circle, flank, withdraw, flee   the fight
	Fairness: facts hold only what the enemy can know: its belief, its own body, its comrades, and what a visible
	player openly shows (a raised shield). Never the player's health, inventory or input.
]]

export type Facts = {
	suspicious: boolean,
	known: boolean,
	visible: boolean,
	outside: boolean, -- the target or the enemy itself left the area it may fight in
	watched: number, -- seconds since it is outside
	distance: number,
	health: number, -- 0..1, own
	comrades: number, -- living members of its group, without itself
	morale: number, -- 0..1, share of the group that still stands
	token: boolean, -- it is its turn to attack
	noWay: boolean, -- it found no way to the target a moment ago, and the target still stands where there is none
	underFire: boolean, -- the target hits it or its group from a place it cannot fight at, and it is not in reach itself
	flankRole: boolean,
	behind: boolean, -- stands at the target's side or back
	blocking: boolean, -- the target visibly blocks
	sinceStrike: number,
	sinceHurt: number,
}

local EnemyUtility = {}

local WATCH_SECONDS = 5 -- it watches somebody beyond its border for this long, then goes back to its post

EnemyUtility.GOALS = {
	"strike",
	"circle",
	"flank",
	"withdraw",
	"flee",
	"cover",
	"hold",
	"search",
	"investigate",
	"duty",
}
EnemyUtility.MOMENTUM = 0.12
EnemyUtility.WHIM = 0.18

function EnemyUtility.score(f: Facts, personality: any): { [string]: number }
	local d = personality.drives
	local scores: { [string]: number } = { duty = 0.1 }
	if not f.known then
		if f.suspicious then
			scores.investigate = 0.6
		end
		return scores
	end
	local hurt = f.sinceHurt < 1.5
	-- Fear ignores the area: it may run at any time, but only when it has something to fear.
	if personality.flees > 0 and f.health < personality.flees + (1 - f.morale) * 0.2 then
		scores.flee = 0.45 + (1 - d.courage) * 0.6 + (1 - f.morale) * 0.2 - f.comrades * 0.08
	end
	if f.underFire then
		-- Nothing else: it neither attacks nor stands in the open. Fear still wins when it is strong.
		scores.duty = nil
		scores.cover = 1.1 + 0.2 * d.caution
		return scores
	end
	if f.outside then
		-- Shot at from outside it does not stand there as a target.
		scores.hold = if f.visible and not hurt and f.watched < WATCH_SECONDS then 0.6 else 0
		scores.duty = 0.4
		return scores
	end
	if not f.visible then
		scores.search = 0.7
		return scores
	end
	local aggression = math.clamp(d.aggression + personality.bravado * f.comrades, 0, 1)
	if f.token and not f.noWay then
		-- Patience: up to 1.5 s between two attacks.
		local waiting = math.max(0, d.patience * 1.5 - f.sinceStrike)
		scores.strike = 0.5
			+ 0.4 * aggression
			+ (if f.behind then 0.2 else 0)
			+ (if f.distance < 7 then 0.1 else 0)
			- (if f.blocking and not f.behind then 0.35 * math.max(d.caution, d.teamwork) else 0)
			- 0.35 * waiting
	end
	scores.circle = 0.35 + 0.2 * d.patience + (if f.token then 0 else 0.15)
	if f.flankRole and not f.behind then
		scores.flank = 0.35 + 0.35 * d.teamwork + (if f.blocking then 0.25 else 0)
	end
	scores.withdraw = d.caution
		* (
			(if hurt then 0.9 else 0)
			+ (if f.sinceStrike < 1 then 1 else 0)
			+ (if f.distance < 6 then 0.15 else 0)
			+ (1 - f.health) * 0.3
		)
	return scores
end

-- random() -> 0..1. A goal that is not scored is never chosen.
function EnemyUtility.choose(scores: { [string]: number }, current: string?, random: () -> number): string
	local best, bestScore = "duty", -math.huge
	for _, goal in ipairs(EnemyUtility.GOALS) do
		local score = scores[goal]
		if score then
			score += random() * EnemyUtility.WHIM + (if goal == current then EnemyUtility.MOMENTUM else 0)
			if score > bestScore then
				best, bestScore = goal, score
			end
		end
	end
	return best
end

return EnemyUtility
