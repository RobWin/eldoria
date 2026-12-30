--!strict
--[[
	EnemyPersonalities - why two enemies in the same situation act differently (ADR 0026). Pure data: one mind for all,
	a personality per enemy type and per boss. ALL NUMBERS ARE PLACEHOLDERS until playtests.

	senses  fov      degrees in front in which it sees (its range is the AggroRange of the enemy type)
	        near     studs in which it notices somebody in any direction (a crouched one it does not know: 0.4 of it)
	        hearing  studs at which it hears a sprinting player (walking: 0.4 of it)
	        memory   seconds it remembers where it last saw somebody
	        reaction seconds of looking until it is sure, at half of its sight range
	drives  0..1: aggression, patience (waits for an opening), caution (backs off), courage, teamwork
	flees   health fraction below which it may run; 0 = never
	keep    studs it keeps from its target while it waits for its turn
	pace    factors on the walk speed: patrol, chase
	moves   move id (EnemyMoves) -> how often it is chosen
	combo   chance of another blow right after one
	combos  what then follows: lists of moves (EnemyMoves) with a weight; without it one quick blow
	knock   factor on how far a hit pushes it (KnockbackRules), 1 = as usual, 0 = never; a boss is never pushed
	formation  how a group led by this enemy stands around its target (EnemySquad)
	calls   warns its camp; voice: whose words it uses (Loc "enemy.<voice>.<bark>"), nil = it does not speak
	duties  what the members of a camp do while nothing happens, by number
	shot    ranged enemies only (EnemyPersonalities.ranged): what it shoots (EnemyMoves.shots) while nobody is close
	phases  bosses only: from this health fraction on, these fields change
]]

local EnemyMoves = require(script.Parent.EnemyMoves)

local EnemyPersonalities = {}

export type Phase = {
	below: number,
	moves: { [string]: number }?,
	pace: number?,
	combo: number?,
	combos: { EnemyMoves.Combo }?,
	aggression: number?,
	rally: boolean?,
}
export type Personality = {
	senses: { fov: number, near: number, hearing: number, memory: number, reaction: number },
	drives: {
		aggression: number,
		patience: number,
		caution: number,
		courage: number,
		teamwork: number,
	},
	flees: number,
	keep: number,
	pace: { patrol: number, chase: number },
	moves: { [string]: number },
	combo: number,
	combos: { EnemyMoves.Combo }?,
	shot: string?,
	knock: number,
	formation: string,
	calls: boolean,
	voice: string?,
	boss: boolean,
	bravado: number,
	duties: { string },
	phases: { Phase },
}

local function personality(fields: any): Personality
	local out: any = {
		senses = { fov = 150, near = 9, hearing = 22, memory = 8, reaction = 0.6 },
		drives = { aggression = 0.5, patience = 0.5, caution = 0.4, courage = 0.5, teamwork = 0.4 },
		flees = 0,
		keep = 11,
		pace = { patrol = 0.5, chase = 1.25 },
		moves = { strike = 1 },
		combo = 0,
		knock = 1,
		formation = "swarm",
		calls = false,
		boss = false,
		bravado = 0, -- aggression gained per living comrade
		duties = { "wander" },
		phases = {},
	}
	for key, value in pairs(fields) do
		if type(value) == "table" and (key == "senses" or key == "drives" or key == "pace") then
			for name, number in pairs(value) do
				out[key][name] = number
			end
		else
			out[key] = value
		end
	end
	-- A mistake in the data stops here, not in the middle of a fight.
	local problem = EnemyMoves.problem(out.moves, out.combos)
	for _, phase in ipairs(out.phases) do
		problem = problem or EnemyMoves.problem(phase.moves, phase.combos)
	end
	assert(not problem, problem)
	return out
end

EnemyPersonalities.byTemplate = {
	-- Tactical: posts guards, walks rounds, attacks from two sides and makes the player guess.
	Bandit = personality({
		senses = { fov = 160, hearing = 26, memory = 12, reaction = 0.5 },
		drives = { aggression = 0.55, patience = 0.65, caution = 0.5, courage = 0.6, teamwork = 0.9 },
		flees = 0.2,
		moves = { strike = 4, quick = 2, heavy = 1, feint = 2 },
		combo = 0.25,
		combos = {
			{ weight = 3, moves = { "quick", "quick" } },
			{ weight = 2, moves = { "strike", "quick" } },
			{ weight = 1, moves = { "heavy" } },
		},
		formation = "pincer",
		calls = true,
		voice = "human",
		duties = { "sentry", "patrol", "patrol", "wander", "sentry" },
	}),
	-- Brawler: walks loud rounds, roars the camp awake and comes straight on with heavy blows. Never runs.
	OrcRaider = personality({
		senses = { fov = 140, hearing = 24, memory = 10, reaction = 0.65 },
		drives = { aggression = 0.85, patience = 0.2, caution = 0.15, courage = 0.85, teamwork = 0.5 },
		bravado = 0.05,
		keep = 9,
		pace = { chase = 1.3 },
		moves = { strike = 3, heavy = 3, charge = 2 },
		combo = 0.2,
		combos = {
			{ weight = 3, moves = { "strike" } },
			{ weight = 2, moves = { "heavy" } },
		},
		formation = "swarm",
		calls = true,
		voice = "orc",
		duties = { "patrol", "wander", "patrol", "sentry" },
	}),
	-- Stubborn: holds the post, waits for an opening and answers with a heavy or sweeping blow.
	DwarfOutlaw = personality({
		senses = { fov = 130, hearing = 30, memory = 18, reaction = 0.75 },
		drives = { aggression = 0.4, patience = 0.8, caution = 0.35, courage = 0.8, teamwork = 0.75 },
		flees = 0.1,
		keep = 9,
		pace = { patrol = 0.45, chase = 1.1 },
		moves = { strike = 3, heavy = 2, sweep = 2 },
		combo = 0.1,
		combos = {
			{ weight = 2, moves = { "sweep" } },
			{ weight = 1, moves = { "strike" } },
		},
		formation = "line",
		calls = true,
		voice = "dwarf",
		duties = { "sentry", "sentry", "patrol", "wander" },
	}),
	-- Quiet skirmisher: sharp eyes, does not shout on sight; calls for help only after fleeing. Circles, feints.
	-- Slips away when hurt.
	ElfRogue = personality({
		senses = { fov = 190, near = 12, hearing = 34, memory = 14, reaction = 0.4 },
		drives = { aggression = 0.5, patience = 0.7, caution = 0.75, courage = 0.4, teamwork = 0.6 },
		flees = 0.3,
		keep = 14,
		pace = { patrol = 0.55, chase = 1.35 },
		moves = { quick = 4, feint = 3, strike = 1 },
		combo = 0.35,
		combos = {
			{ weight = 3, moves = { "quick", "quick" } },
			{ weight = 2, moves = { "quick", "strike" } },
			{ weight = 1, moves = { "sweep" } },
		},
		formation = "encircle",
		voice = "elf",
		duties = { "patrol", "sentry", "patrol", "wander" },
	}),
	-- Cowardly: brave in a crowd, runs when alone or hurt.
	Goblin = personality({
		senses = { fov = 170, memory = 6, reaction = 0.7 },
		drives = { aggression = 0.4, patience = 0.25, caution = 0.6, courage = 0.2, teamwork = 0.5 },
		bravado = 0.12,
		flees = 0.4,
		keep = 13,
		pace = { chase = 1.35 },
		moves = { strike = 3, quick = 3 },
		combo = 0.15,
		combos = {
			{ weight = 3, moves = { "quick" } },
			{ weight = 1, moves = { "quick", "strike" } },
		},
		formation = "swarm",
		calls = true,
		voice = "goblin",
		duties = { "wander", "wander", "sentry" },
	}),
	-- Sly: waits behind the player and stabs once.
	Kobold = personality({
		senses = { fov = 190, near = 12, hearing = 32, memory = 9, reaction = 0.45 },
		drives = { aggression = 0.35, patience = 0.8, caution = 0.8, courage = 0.25, teamwork = 0.8 },
		flees = 0.35,
		keep = 14,
		pace = { chase = 1.35 },
		moves = { quick = 4, strike = 1 },
		formation = "encircle",
		calls = true,
		voice = "goblin",
		duties = { "sentry", "wander" },
	}),
	-- Pack hunter: surrounds, darts in and out.
	Wolf = personality({
		senses = { fov = 200, near = 14, hearing = 45, memory = 14, reaction = 0.4 },
		drives = { aggression = 0.6, patience = 0.6, caution = 0.7, courage = 0.6, teamwork = 1 },
		flees = 0.15,
		keep = 15,
		pace = { chase = 1.3 },
		moves = { strike = 3, charge = 2 },
		formation = "encircle",
		calls = true,
		duties = { "wander", "patrol", "patrol", "wander" },
	}),
	-- Short temper, no tactics: charges in a straight line.
	WildBoar = personality({
		senses = { fov = 130, near = 12, hearing = 30, memory = 4, reaction = 0.9 },
		drives = { aggression = 0.95, patience = 0.1, caution = 0.05, courage = 0.9, teamwork = 0 },
		keep = 17,
		moves = { charge = 5, strike = 2 },
		formation = "solo",
	}),
	-- Relentless and dull: a slow wall that never runs and never warns.
	Skeleton = personality({
		senses = { fov = 110, near = 7, hearing = 14, memory = 20, reaction = 1.1 },
		drives = { aggression = 0.7, patience = 0.3, caution = 0, courage = 1, teamwork = 0.6 },
		keep = 8,
		pace = { patrol = 0.4, chase = 1.05 },
		moves = { strike = 3, heavy = 2 },
		combo = 0.15,
		combos = {
			{ weight = 2, moves = { "strike" } },
			{ weight = 1, moves = { "heavy" } },
		},
		formation = "line",
		duties = { "sentry", "patrol", "patrol", "sentry" },
	}),
	-- Dull and tireless: walks at whoever it notices and swings heavily. Never runs, never warns.
	Zombie = personality({
		senses = { fov = 120, near = 8, hearing = 20, memory = 16, reaction = 1.2 },
		drives = { aggression = 0.8, patience = 0.1, caution = 0, courage = 1, teamwork = 0.2 },
		keep = 7,
		pace = { patrol = 0.35, chase = 1.05 },
		moves = { heavy = 3, strike = 2 },
		combo = 0.1,
		combos = {
			{ weight = 2, moves = { "strike" } },
			{ weight = 1, moves = { "heavy" } },
		},
		formation = "swarm",
		duties = { "wander", "wander", "sentry" },
	}),
	-- Melee until bows exist for enemies: watchful, keeps to the edge of the fight and stabs quickly.
	SkeletonArcher = personality({
		senses = { fov = 170, near = 10, hearing = 24, memory = 18, reaction = 0.7 },
		drives = { aggression = 0.5, patience = 0.65, caution = 0.45, courage = 1, teamwork = 0.7 },
		keep = 13,
		pace = { patrol = 0.45, chase = 1.15 },
		moves = { quick = 3, strike = 2 },
		combo = 0.15,
		combos = {
			{ weight = 2, moves = { "quick" } },
			{ weight = 1, moves = { "strike" } },
		},
		formation = "encircle",
		duties = { "sentry", "patrol", "sentry", "wander" },
	}),
	-- Melee until spells exist for enemies: calls the raiders and stays behind them.
	OrcShaman = personality({
		senses = { fov = 160, hearing = 30, memory = 14, reaction = 0.6 },
		drives = { aggression = 0.45, patience = 0.7, caution = 0.55, courage = 0.6, teamwork = 0.9 },
		flees = 0.15,
		keep = 13,
		moves = { strike = 3, quick = 2, heavy = 1 },
		combo = 0.15,
		combos = {
			{ weight = 2, moves = { "quick" } },
			{ weight = 1, moves = { "strike" } },
		},
		formation = "encircle",
		calls = true,
		voice = "orc",
		duties = { "sentry", "wander", "sentry" },
	}),
	-- Fanatic with a knife: feints, stabs fast and does not run.
	ShadowCultist = personality({
		senses = { fov = 170, near = 11, hearing = 30, memory = 14, reaction = 0.5 },
		drives = { aggression = 0.7, patience = 0.5, caution = 0.3, courage = 0.95, teamwork = 0.75 },
		keep = 11,
		moves = { quick = 4, feint = 2, strike = 1 },
		combo = 0.25,
		combos = {
			{ weight = 2, moves = { "quick", "quick" } },
			{ weight = 1, moves = { "strike" } },
		},
		formation = "pincer",
		calls = true,
		voice = "human",
		duties = { "patrol", "sentry", "patrol", "wander" },
	}),
	-- Melee until spells exist for enemies: patient, waits behind the dead and strikes hard when somebody is close.
	Necromancer = personality({
		senses = { fov = 170, near = 10, hearing = 28, memory = 24, reaction = 0.7 },
		drives = { aggression = 0.4, patience = 0.85, caution = 0.6, courage = 0.9, teamwork = 0.8 },
		keep = 14,
		pace = { patrol = 0.4, chase = 1.1 },
		moves = { strike = 3, heavy = 2, quick = 1 },
		combo = 0.1,
		combos = {
			{ weight = 2, moves = { "strike" } },
			{ weight = 1, moves = { "quick" } },
		},
		formation = "line",
		calls = true,
		voice = "undead",
		duties = { "sentry", "sentry", "wander" },
	}),
	-- Armoured veteran: holds the post, calls its camp and closes in with slow, heavy axe blows. Never runs.
	AxeKnight = personality({
		senses = { fov = 130, near = 9, hearing = 24, memory = 18, reaction = 0.8 },
		drives = { aggression = 0.6, patience = 0.65, caution = 0.2, courage = 0.95, teamwork = 0.7 },
		keep = 9,
		pace = { patrol = 0.4, chase = 1.15 },
		moves = { heavy = 3, strike = 3, sweep = 1 },
		combo = 0.15,
		combos = {
			{ weight = 2, moves = { "strike" } },
			{ weight = 1, moves = { "heavy" } },
		},
		formation = "line",
		calls = true,
		voice = "human",
		duties = { "sentry", "patrol", "sentry" },
	}),
	GiantRat = personality({
		senses = { fov = 220, near = 12, hearing = 35, memory = 4, reaction = 0.4 },
		drives = { aggression = 0.45, patience = 0.1, caution = 0.5, courage = 0.1, teamwork = 0.3 },
		bravado = 0.15,
		flees = 0.5,
		keep = 10,
		pace = { chase = 1.35 },
		moves = { quick = 1 },
		combo = 0.35,
		formation = "swarm",
	}),
	CaveSpider = personality({
		senses = { fov = 320, near = 16, hearing = 20, memory = 6, reaction = 0.3 },
		drives = { aggression = 0.5, patience = 0.9, caution = 0.6, courage = 0.5, teamwork = 0.2 },
		keep = 14,
		moves = { quick = 2, charge = 3 },
		formation = "encircle",
	}),
	FireImp = personality({
		drives = { aggression = 0.7, patience = 0.1, caution = 0.7, courage = 0.4, teamwork = 0.2 },
		flees = 0.25,
		moves = { quick = 4, strike = 1 },
		combo = 0.4,
	}),
	YoungWyvern = personality({
		senses = { fov = 220, near = 18, hearing = 40, memory = 12, reaction = 0.4 },
		drives = { aggression = 0.75, patience = 0.4, caution = 0.4, courage = 0.8, teamwork = 0 },
		keep = 17,
		moves = { charge = 3, strike = 2, sweep = 1 },
		knock = 0.5,
		formation = "solo",
	}),
	Slime = personality({
		senses = { fov = 360, near = 20, hearing = 10, memory = 3, reaction = 1.2 },
		drives = { aggression = 1, patience = 0, caution = 0, courage = 1, teamwork = 0 },
		pace = { chase = 1 },
		formation = "solo",
	}),
	Mushroom = personality({
		senses = { fov = 360, near = 12, hearing = 0, memory = 2, reaction = 1 },
		drives = { aggression = 0.8, patience = 0.2, caution = 0, courage = 1, teamwork = 0 },
		pace = { chase = 1 },
		moves = { heavy = 1, strike = 1 },
		formation = "solo",
	}),
	StoneCreature = personality({
		senses = { fov = 120, near = 10, hearing = 25, memory = 10, reaction = 1.3 },
		drives = { aggression = 0.8, patience = 0.3, caution = 0, courage = 1, teamwork = 0 },
		pace = { chase = 1.1 },
		moves = { strike = 2, heavy = 2, sweep = 2 },
		knock = 0.4,
		formation = "solo",
	}),
	-- Slow and heavy: walks up and flattens whatever stands there. Never runs.
	CaveTroll = personality({
		senses = { fov = 130, hearing = 30, memory = 10, reaction = 0.9 },
		drives = { aggression = 0.8, patience = 0.3, caution = 0.05, courage = 1, teamwork = 0.2 },
		keep = 10,
		pace = { patrol = 0.45, chase = 1.15 },
		moves = { heavy = 3, sweep = 2, strike = 2 },
		knock = 0.4,
		formation = "solo",
		duties = { "sentry", "wander" },
	}),
	-- Champion: lowers the horns and charges, then keeps swinging. Never runs.
	Minotaur = personality({
		senses = { fov = 150, hearing = 32, memory = 14, reaction = 0.6 },
		drives = { aggression = 0.9, patience = 0.2, caution = 0.1, courage = 1, teamwork = 0.3 },
		keep = 14,
		pace = { chase = 1.25 },
		moves = { charge = 4, heavy = 2, strike = 2 },
		knock = 0.4,
		formation = "solo",
		duties = { "sentry", "patrol" },
	}),
	ForestGuardian = personality({
		senses = { fov = 180, near = 16, hearing = 40, memory = 10, reaction = 0.8 },
		drives = { aggression = 0.6, patience = 0.5, caution = 0, courage = 1, teamwork = 0 },
		pace = { chase = 1.15 },
		moves = { strike = 2, sweep = 3, heavy = 1 },
		knock = 0,
		formation = "solo",
	}),
} :: { [string]: Personality }

-- By the boss names of RealmEnemies.
EnemyPersonalities.byBoss = {
	-- A duellist who leads: feints, punishes, and at half health calls everybody onto one player.
	["Bandit Captain"] = personality({
		senses = { fov = 180, hearing = 32, memory = 20, reaction = 0.35 },
		drives = { aggression = 0.65, patience = 0.6, caution = 0.35, courage = 1, teamwork = 1 },
		boss = true,
		keep = 10,
		moves = { feint = 3, strike = 2, quick = 2, charge = 1 },
		combo = 0.3,
		formation = "pincer",
		calls = true,
		voice = "human",
		duties = { "patrol" },
		phases = {
			{
				below = 0.55,
				rally = true,
				moves = { feint = 3, heavy = 2, quick = 3, charge = 2 },
				combo = 0.45,
			},
			{ below = 0.25, pace = 1.15, aggression = 0.95, combo = 0.6 },
		} :: { Phase },
	}),
	-- Loud behind his goblins, desperate without them.
	["Goblin Warlord"] = personality({
		senses = { fov = 180, hearing = 30, memory = 15, reaction = 0.5 },
		drives = { aggression = 0.3, patience = 0.7, caution = 0.6, courage = 1, teamwork = 0.7 },
		bravado = -0.05, -- the more goblins still stand, the more he leaves it to them
		boss = true,
		keep = 16,
		pace = { chase = 1.3 },
		moves = { strike = 2, charge = 3, sweep = 1 },
		formation = "swarm",
		calls = true,
		voice = "goblin",
		duties = { "wander" },
		phases = {
			{ below = 0.7, rally = true },
			{
				below = 0.4,
				rally = true,
				pace = 1.15,
				aggression = 1,
				combo = 0.5,
				moves = { quick = 3, charge = 3, sweep = 2 },
			},
		} :: { Phase },
	}),
	-- Slow, never steps back. Every blow is announced and terrible; wounded he stops pausing between them.
	["Grave Knight"] = personality({
		senses = { fov = 130, near = 10, hearing = 18, memory = 40, reaction = 0.9 },
		drives = { aggression = 0.85, patience = 0.2, caution = 0, courage = 1, teamwork = 0.4 },
		boss = true,
		keep = 8,
		pace = { patrol = 0.4, chase = 1.1 },
		moves = { heavy = 3, sweep = 3, strike = 1 },
		formation = "line",
		voice = "undead",
		duties = { "sentry" },
		phases = {
			{ below = 0.5, pace = 1.2, combo = 0.4, moves = { heavy = 2, sweep = 3, charge = 2 } },
			{ below = 0.2, pace = 1.3, combo = 0.7 },
		} :: { Phase },
	}),
} :: { [string]: Personality }

EnemyPersonalities.default = personality({})

local function shooter(template: string, shot: string, keep: number): Personality
	local out = table.clone(EnemyPersonalities.byTemplate[template])
	out.shot, out.keep = shot, keep
	return out
end

-- With the switch EldoriaEnemyRanged only: the same characters, but they shoot from a distance. Bosses are not here.
EnemyPersonalities.ranged = {
	SkeletonArcher = shooter("SkeletonArcher", "arrow", 28),
	OrcShaman = shooter("OrcShaman", "bolt", 24),
	ShadowCultist = shooter("ShadowCultist", "bolt", 24),
	Necromancer = shooter("Necromancer", "bolt", 26),
} :: { [string]: Personality }

-- bossName is nil for an ordinary enemy. ranged = the switch of the ranged enemies is on. Never nil: an unknown type
-- gets the default.
function EnemyPersonalities.get(template: string, bossName: string?, ranged: boolean?): Personality
	return (bossName and EnemyPersonalities.byBoss[bossName])
		or (ranged and not bossName and EnemyPersonalities.ranged[template])
		or EnemyPersonalities.byTemplate[template]
		or EnemyPersonalities.default
end

-- The personality in a boss phase: `phase` = how many of its phases have begun. Returns the same table for 0.
function EnemyPersonalities.inPhase(base: Personality, phase: number): Personality
	if phase <= 0 then
		return base
	end
	local out: any = table.clone(base)
	out.drives = table.clone(base.drives)
	out.pace = table.clone(base.pace)
	for index = 1, math.min(phase, #base.phases) do
		local change = base.phases[index]
		out.moves = change.moves or out.moves
		out.combo = change.combo or out.combo
		out.combos = change.combos or out.combos
		out.drives.aggression = change.aggression or out.drives.aggression
		out.pace.chase = base.pace.chase * (change.pace or out.pace.chase / base.pace.chase)
	end
	return out
end

return EnemyPersonalities
