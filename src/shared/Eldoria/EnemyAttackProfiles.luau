--!strict
--[[
	EnemyAttackProfiles — per enemy type attack timing (pure data, require-free, no Instances).

	Every enemy attack has a short wind-up before damage lands (damage numbers unchanged).
	  archetype  "biped" | "quad" | "crawler" | "blob" | "giant" (presentation family)
	  windup     seconds from wind-up start to damage resolution
	  recover    seconds after the hit; windup + recover stays within the shared 1.2 s cooldown
	  reach      extra studs beyond the 5-stud attack range the target may have moved away
	             during the wind-up and still be hit (decision rule: SurvivorCore systems/AttackWindup)

	Port.adoptEnemy passes Get(config.Template) to Adapter.mobAttributes, which emits the model
	attributes AttackWindup, AttackReach and AttackArchetype read by vendor Mobs.
]]

local EnemyAttackProfiles = {}

export type Profile = {
	archetype: string,
	windup: number,
	recover: number,
	reach: number,
}

local RECOVER = 0.5

local ARCHETYPES: { [string]: Profile } = {
	biped = { archetype = "biped", windup = 0.35, recover = RECOVER, reach = 2.0 },
	quad = { archetype = "quad", windup = 0.40, recover = RECOVER, reach = 2.5 },
	crawler = { archetype = "crawler", windup = 0.30, recover = RECOVER, reach = 2.0 },
	blob = { archetype = "blob", windup = 0.45, recover = RECOVER, reach = 1.5 },
	giant = { archetype = "giant", windup = 0.60, recover = RECOVER, reach = 3.0 },
}

local function copy(p: Profile): Profile
	return { archetype = p.archetype, windup = p.windup, recover = p.recover, reach = p.reach }
end

local Profiles: { [string]: Profile } = {
	Goblin = copy(ARCHETYPES.biped),
	Kobold = copy(ARCHETYPES.biped),
	Bandit = copy(ARCHETYPES.biped),
	Skeleton = copy(ARCHETYPES.biped),
	FireImp = copy(ARCHETYPES.biped),
	OrcRaider = copy(ARCHETYPES.biped),
	DwarfOutlaw = copy(ARCHETYPES.biped),
	ElfRogue = copy(ARCHETYPES.biped),
	Zombie = copy(ARCHETYPES.biped),
	SkeletonArcher = copy(ARCHETYPES.biped),
	OrcShaman = copy(ARCHETYPES.biped),
	ShadowCultist = copy(ARCHETYPES.biped),
	Necromancer = copy(ARCHETYPES.biped),
	AxeKnight = copy(ARCHETYPES.biped),
	Wolf = copy(ARCHETYPES.quad),
	WildBoar = copy(ARCHETYPES.quad),
	GiantRat = copy(ARCHETYPES.quad),
	YoungWyvern = copy(ARCHETYPES.quad),
	CaveSpider = copy(ARCHETYPES.crawler),
	Slime = copy(ARCHETYPES.blob),
	Mushroom = copy(ARCHETYPES.blob),
	StoneCreature = copy(ARCHETYPES.giant),
	ForestGuardian = copy(ARCHETYPES.giant),
	CaveTroll = copy(ARCHETYPES.giant),
	Minotaur = copy(ARCHETYPES.giant),
}

EnemyAttackProfiles.Profiles = Profiles
EnemyAttackProfiles.Archetypes = ARCHETYPES

-- The profile for an enemy type, or a default biped profile (never nil).
function EnemyAttackProfiles.Get(enemyType: any): Profile
	local profile = type(enemyType) == "string" and Profiles[enemyType] or nil
	if profile then
		return profile
	end
	return copy(ARCHETYPES.biped)
end

return EnemyAttackProfiles
