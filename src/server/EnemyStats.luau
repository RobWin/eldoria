--!strict
--[[
	Pure enemy stat rules (issue #224): race x role x rank x seeded spread. Server-only; makeEnemy in
	EldoriaServer applies them to every spawned enemy (applyTo).
	Every number, trait, template mapping and boss entry is a PROPOSAL to be tuned (docs/ENEMY-RANKS-DESIGN.md).
	Defence is only a value in EquipmentCore armor points; damage reduction stays with EquipmentCore.mitigate.
	Functions that can reject return (value, ok, code); nothing is defaulted for an unknown id.
]]

local EnemyStats = {}

EnemyStats.SPREAD = 0.1
-- rolls[1..4] spread health, damage, speed, defence; rolls[5..6] pick traits when none are given.
EnemyStats.ROLL_COUNT = 6
-- PRNG stream for the spawn rank, apart from the stat rolls.
EnemyStats.RANK_STREAM = 100
-- PRNG stream for the figure preset of a spawn (FigureLibrary).
EnemyStats.PRESET_STREAM = 200
-- KIT_STREAM + n: PRNG stream of slot n of a mixed figure (FigureLibrary.mix), one per slot.
EnemyStats.KIT_STREAM = 300

-- health/damage/speed are factors; defence is added to the base armor points.
EnemyStats.Races = {
	Human = { health = 1, damage = 1, speed = 1, defence = 5 },
	Orc = { health = 1.2, damage = 1.15, speed = 0.9, defence = 5 },
	Elf = { health = 0.85, damage = 1, speed = 1.1, defence = 3 },
	Dwarf = { health = 1, damage = 1, speed = 0.9, defence = 20 },
	Neutral = { health = 1, damage = 1, speed = 1, defence = 0 }, -- beasts, undead and other monsters
}

EnemyStats.Roles = {
	brawler = { health = 1.1, damage = 1.1, speed = 1, defence = 0 },
	skirmisher = { health = 0.85, damage = 1, speed = 1.1, defence = 0 },
	guard = { health = 1.15, damage = 0.9, speed = 0.9, defence = 10 },
}

EnemyStats.Ranks = {
	Normal = { health = 1, damage = 1, traits = 0, boss = false },
	Veteran = { health = 1.3, damage = 1, traits = 0, boss = false },
	Elite = { health = 1.8, damage = 1.25, traits = 1, boss = false },
	-- A boss config already holds its final numbers: resolve ignores race, role and trait factors for its health
	-- and damage, and race and role factors for its speed.
	Boss = { health = 1, damage = 1, traits = 2, boss = true },
}

EnemyStats.Traits = {
	tough = { health = 1.2, damage = 1, speed = 1, defence = 0 },
	fierce = { health = 1, damage = 1.15, speed = 1, defence = 0 },
	swift = { health = 1, damage = 1, speed = 1.1, defence = 0 },
	armored = { health = 1, damage = 1, speed = 1, defence = 15 },
}
-- Fixed order for rolled traits (pairs() order is not deterministic).
local TRAIT_ORDER = { "tough", "fierce", "swift", "armored" }

-- Keyed by config.Template (Adapter.ENEMY_TEMPLATES).
EnemyStats.Templates = {
	AxeKnight = { race = "Human", role = "guard" },
	Bandit = { race = "Human", role = "brawler" },
	CaveSpider = { race = "Neutral", role = "skirmisher" },
	CaveTroll = { race = "Neutral", role = "brawler" },
	DwarfOutlaw = { race = "Dwarf", role = "guard" },
	ElfRogue = { race = "Elf", role = "skirmisher" },
	FireImp = { race = "Neutral", role = "skirmisher" },
	ForestGuardian = { race = "Neutral", role = "guard" },
	GiantRat = { race = "Neutral", role = "skirmisher" },
	Goblin = { race = "Neutral", role = "skirmisher" },
	Kobold = { race = "Neutral", role = "skirmisher" },
	Minotaur = { race = "Neutral", role = "brawler" },
	Mushroom = { race = "Neutral", role = "guard" },
	Necromancer = { race = "Human", role = "guard" },
	OrcRaider = { race = "Orc", role = "brawler" },
	OrcShaman = { race = "Orc", role = "guard" },
	ShadowCultist = { race = "Human", role = "skirmisher" },
	Skeleton = { race = "Neutral", role = "guard" },
	SkeletonArcher = { race = "Neutral", role = "skirmisher" },
	Slime = { race = "Neutral", role = "brawler" },
	StoneCreature = { race = "Neutral", role = "guard" },
	WildBoar = { race = "Neutral", role = "brawler" },
	Wolf = { race = "Neutral", role = "skirmisher" },
	YoungWyvern = { race = "Neutral", role = "brawler" },
	Zombie = { race = "Neutral", role = "brawler" },
}

-- The three bosses RealmEnemies names today; whether they stay is an open owner question.
EnemyStats.Bosses = {
	bandit_captain = { template = "Bandit", name = "Bandit Captain", traits = { "tough", "fierce" } },
	goblin_warlord = { template = "Goblin", name = "Goblin Warlord", traits = { "fierce", "swift" } },
	grave_knight = { template = "Skeleton", name = "Grave Knight", traits = { "tough", "armored" } },
}

-- Non-boss caps relative to the base, then absolute limits for every rank.
EnemyStats.CAPS = { healthFactor = 3, speedFactor = 1.15 }
EnemyStats.LIMITS = {
	Health = { min = 1, max = 1500 },
	Damage = { min = 0, max = 60 },
	WalkSpeed = { min = 4, max = 22 },
	Defence = { min = 0, max = 60 },
}

-- Spawn weights in percent. Bosses are placed, never rolled.
EnemyStats.RANK_WEIGHTS = {
	{ rank = "Normal", weight = 80 },
	{ rank = "Veteran", weight = 15 },
	{ rank = "Elite", weight = 5 },
}

local U32 = 4294967296

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function isInt(n: any): boolean
	return isFinite(n) and n % 1 == 0 and math.abs(n) < 9007199254740992
end

local function isUnit(u: any): boolean
	return isFinite(u) and u >= 0 and u < 1
end

-- Same mixing as WeaponInstances (32-bit products split into 16-bit halves).
local function mul32(a: number, b: number): number
	local high = math.floor(a / 65536)
	local low = a % 65536
	return (((high * b) % 65536) * 65536 + low * b) % U32
end

local function finish(h: number): number
	h = bit32.bxor(h, bit32.rshift(h, 16))
	h = mul32(h, 0x85EBCA6B)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = mul32(h, 0xC2B2AE35)
	return bit32.bxor(h, bit32.rshift(h, 16))
end

local function absorb(h: number, word: number): number
	return (mul32(finish(bit32.bxor(h, word % U32)), 5) + 0xE6546B64) % U32
end

-- u in [0, 1) for one stream of an integer seed (up to 53 bits, may be negative).
function EnemyStats.unit(seed: number, stream: number): number
	local h = 0x9747B28C
	h = absorb(h, seed)
	h = absorb(h, math.floor(seed / U32))
	h = absorb(h, stream)
	return finish(h) / U32
end

local function hashPair(a: number, b: number): number
	local h = 0x9747B28C
	for _, n in ipairs({ a, b }) do
		h = absorb(h, n)
		h = absorb(h, math.floor(n / U32))
	end
	return finish(h)
end

function EnemyStats.seedFor(campSeed: any, enemyIndex: any): (number?, boolean, string?)
	if not isInt(campSeed) then
		return nil, false, "bad_camp_seed"
	end
	if not isInt(enemyIndex) or enemyIndex < 1 then
		return nil, false, "bad_enemy_index"
	end
	return hashPair(campSeed, enemyIndex), true, nil
end

-- Seed of a spawn point; the caller floors the coordinates. Any integers, also negative ones and zero.
function EnemyStats.seedForPosition(x: any, z: any): (number?, boolean, string?)
	if not isInt(x) or not isInt(z) then
		return nil, false, "bad_position"
	end
	return hashPair(x, z), true, nil
end

function EnemyStats.rolls(seed: number): { number }
	local out = {}
	for stream = 1, EnemyStats.ROLL_COUNT do
		out[stream] = EnemyStats.unit(seed, stream)
	end
	return out
end

function EnemyStats.rankRoll(u: any): (string?, boolean, string?)
	if not isUnit(u) then
		return nil, false, "bad_roll"
	end
	local total = 0
	for _, entry in ipairs(EnemyStats.RANK_WEIGHTS) do
		total += entry.weight
	end
	local left = u * total
	for _, entry in ipairs(EnemyStats.RANK_WEIGHTS) do
		left -= entry.weight
		if left < 0 then
			return entry.rank, true, nil
		end
	end
	return nil, false, "bad_roll"
end

local function lookup(map: { [string]: any }, id: any): any
	if type(id) ~= "string" then
		return nil
	end
	return map[id]
end

-- The given traits (exactly `count`, known, distinct) or `count` distinct ones picked by rolls[5..].
local function pickTraits(given: any, count: number, rolls: { number }): ({ string }?, string?)
	if given ~= nil then
		if type(given) ~= "table" then
			return nil, "bad_traits"
		end
		local size = 0
		for _ in pairs(given) do
			size += 1
		end
		if size ~= count then
			return nil, "trait_count"
		end
		local out: { string } = {}
		for i = 1, count do
			local id = given[i]
			if not lookup(EnemyStats.Traits, id) then
				return nil, "unknown_trait"
			end
			if table.find(out, id) then
				return nil, "duplicate_trait"
			end
			table.insert(out, id)
		end
		return out, nil
	end
	local pool = table.clone(TRAIT_ORDER)
	local out: { string } = {}
	for i = 1, count do
		local index = math.floor(rolls[4 + i] * #pool) + 1
		table.insert(out, table.remove(pool, index) :: string)
	end
	return out, nil
end

local function round(n: number): number
	return math.floor(n + 0.5)
end

local function limit(n: number, range: { min: number, max: number }): number
	return math.max(range.min, math.min(range.max, n))
end

--[[
	base = { Health, Damage, WalkSpeed, Defence? }; spec = { race, role, rank, traits? };
	rolls = ROLL_COUNT numbers in [0, 1). Inputs are not changed. The result carries `raw` (before caps,
	limits and rounding) and `spread` (the applied factors).
]]
function EnemyStats.resolve(base: any, spec: any, rolls: any): (any, boolean, string?)
	if type(base) ~= "table" then
		return nil, false, "bad_base"
	end
	local health, damage, speed = base.Health, base.Damage, base.WalkSpeed
	local defence = if base.Defence == nil then 0 else base.Defence
	if not (isFinite(health) and isFinite(damage) and isFinite(speed) and isFinite(defence)) then
		return nil, false, "bad_base"
	end
	if health <= 0 or damage < 0 or speed <= 0 or defence < 0 then
		return nil, false, "bad_base"
	end
	if type(spec) ~= "table" then
		return nil, false, "bad_spec"
	end
	local race = lookup(EnemyStats.Races, spec.race)
	if not race then
		return nil, false, "unknown_race"
	end
	local role = lookup(EnemyStats.Roles, spec.role)
	if not role then
		return nil, false, "unknown_role"
	end
	local rank = lookup(EnemyStats.Ranks, spec.rank)
	if not rank then
		return nil, false, "unknown_rank"
	end
	if type(rolls) ~= "table" then
		return nil, false, "bad_roll"
	end
	for i = 1, EnemyStats.ROLL_COUNT do
		if not isUnit(rolls[i]) then
			return nil, false, "bad_roll"
		end
	end
	local traits, problem = pickTraits(spec.traits, rank.traits, rolls)
	if not traits then
		return nil, false, problem
	end

	local factor = {
		health = race.health * role.health * rank.health,
		damage = race.damage * role.damage * rank.damage,
		speed = race.speed * role.speed,
		defence = race.defence + role.defence,
	}
	for _, id in ipairs(traits) do
		local trait = (EnemyStats.Traits :: any)[id]
		factor.health *= trait.health
		factor.damage *= trait.damage
		factor.speed *= trait.speed
		factor.defence += trait.defence
	end
	if rank.boss then
		-- The base is final: tough and fierce do nothing here, swift and armored still count.
		factor.health, factor.damage, factor.speed = 1, 1, 1
		for _, id in ipairs(traits) do
			factor.speed *= (EnemyStats.Traits :: any)[id].speed
		end
	end

	local function spread(u: number): number
		return 1 - EnemyStats.SPREAD + 2 * EnemyStats.SPREAD * u
	end
	local applied = {
		Health = spread(rolls[1]),
		Damage = spread(rolls[2]),
		WalkSpeed = spread(rolls[3]),
		Defence = spread(rolls[4]),
	}
	local raw = {
		Health = health * factor.health * applied.Health,
		Damage = damage * factor.damage * applied.Damage,
		WalkSpeed = speed * factor.speed * applied.WalkSpeed,
		Defence = (defence + factor.defence) * applied.Defence,
	}

	local cappedHealth = round(raw.Health)
	local cappedSpeed = round(raw.WalkSpeed * 100) / 100
	if not rank.boss then
		cappedHealth = math.min(cappedHealth, math.floor(health * EnemyStats.CAPS.healthFactor))
		cappedSpeed = math.min(cappedSpeed, speed * EnemyStats.CAPS.speedFactor)
	end
	local limits = EnemyStats.LIMITS
	return {
		Health = limit(cappedHealth, limits.Health),
		Damage = limit(round(raw.Damage), limits.Damage),
		WalkSpeed = limit(cappedSpeed, limits.WalkSpeed),
		Defence = limit(round(raw.Defence), limits.Defence),
		race = spec.race,
		role = spec.role,
		rank = spec.rank,
		traits = traits,
		raw = raw,
		spread = applied,
	},
		true,
		nil
end

local function bossNamed(name: any, template: any): any
	for _, boss in pairs(EnemyStats.Bosses) do
		if boss.name == name and boss.template == template then
			return boss
		end
	end
	return nil
end

--[[
	The enemy config of one spawn: a copy with the resolved Health, Damage, WalkSpeed and Defence, and the resolve
	result. The given config (a shared archetype) is never changed. config.Boss fixes the Boss rank and the traits
	of its Bosses entry. config.Rank (optional) fixes a non-boss rank (Normal, Veteran or Elite) instead of the roll; any
	other value is refused (bad_rank), also "Boss", which only config.Boss may give. Every other enemy rolls its rank from
	the seed.
]]
function EnemyStats.applyTo(config: any, seed: any): ({ config: any, stats: any }?, boolean, string?)
	if type(config) ~= "table" then
		return nil, false, "bad_base"
	end
	if not isInt(seed) then
		return nil, false, "bad_seed"
	end
	local template = lookup(EnemyStats.Templates, config.Template)
	if not template then
		return nil, false, "unknown_template"
	end
	local spec: any = { race = template.race, role = template.role }
	if config.Boss then
		local boss = bossNamed(config.Name, config.Template)
		if not boss then
			return nil, false, "unknown_boss"
		end
		spec.rank = "Boss"
		spec.traits = boss.traits
	elseif config.Rank ~= nil then
		local fixed = lookup(EnemyStats.Ranks, config.Rank)
		if fixed == nil or fixed.boss then
			return nil, false, "bad_rank"
		end
		spec.rank = config.Rank
	else
		spec.rank = EnemyStats.rankRoll(EnemyStats.unit(seed, EnemyStats.RANK_STREAM))
	end
	local stats, ok, code = EnemyStats.resolve(config, spec, EnemyStats.rolls(seed))
	if not ok then
		return nil, false, code
	end
	local copy = table.clone(config)
	copy.Health = stats.Health
	copy.Damage = stats.Damage
	copy.WalkSpeed = stats.WalkSpeed
	copy.Defence = stats.Defence
	return { config = copy, stats = stats }, true, nil
end

return EnemyStats
