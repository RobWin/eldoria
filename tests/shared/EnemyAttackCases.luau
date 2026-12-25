--!strict
-- Enemy attack wind-up: per-type profiles (EnemyAttackProfiles), the pure land/whiff rule
-- (SurvivorCore systems/AttackWindup) and source-text guards for Mobs.luau and the port hook.
-- Runtime behaviour is not verified in a Studio playtest.
-- Subject: { profiles, windup, adapter, io = { read } }.
type Case = { name: string, run: (any) -> () }

local MOBS = "src/shared/SurvivorCore/systems/Mobs.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"
local COOLDOWN = 1.2

local function find(text: string, needle: string, from: number?): number?
	return (string.find(text, needle, from or 1, true))
end

local VALID_ARCHETYPES = { biped = true, quad = true, crawler = true, blob = true, giant = true }

local cases: { Case } = {
	{
		name = "every spawnable enemy type has an attack profile (17 in total)",
		run = function(s)
			local templates = s.adapter.ENEMY_TEMPLATES
			assert(#templates == 17, "17 enemy templates")
			for _, name in ipairs(templates) do
				assert(s.profiles.Profiles[name] ~= nil, "no attack profile for " .. name)
			end
			local count = 0
			for _ in pairs(s.profiles.Profiles) do
				count += 1
			end
			assert(count == 17, "profile count must be 17, got " .. count)
		end,
	},
	{
		name = "attack profiles: archetype, windup in [0.25, 0.60], windup + recover within the cooldown, reach > 0",
		run = function(s)
			for name, p in pairs(s.profiles.Profiles) do
				assert(VALID_ARCHETYPES[p.archetype], name .. ": bad archetype " .. tostring(p.archetype))
				assert(p.windup >= 0.25 and p.windup <= 0.60, name .. ": windup out of range")
				assert(p.recover >= 0, name .. ": negative recover")
				assert(
					p.windup + p.recover <= COOLDOWN + 1e-9,
					name .. ": windup + recover exceeds the cooldown"
				)
				assert(p.reach > 0, name .. ": reach must be positive")
			end
			local P = s.profiles.Profiles
			assert(P.Goblin.archetype == "biped" and P.Wolf.archetype == "quad", "biped/quad mapping")
			assert(
				P.CaveSpider.archetype == "crawler" and P.Slime.archetype == "blob",
				"crawler/blob mapping"
			)
			assert(P.ForestGuardian.archetype == "giant" and P.StoneCreature.windup == 0.60, "giant mapping")
		end,
	},
	{
		name = "EnemyAttackProfiles.Get falls back to a default biped profile",
		run = function(s)
			local g = s.profiles.Get("Goblin")
			assert(g == s.profiles.Profiles.Goblin, "known type returns its profile")
			for _, unknown in ipairs({ "NoSuchEnemy", "", 42 :: any, nil :: any }) do
				local p = s.profiles.Get(unknown)
				assert(p ~= nil and p.archetype == "biped", "default biped for " .. tostring(unknown))
				assert(p.windup > 0 and p.reach > 0, "default has a windup and reach")
			end
			assert(s.profiles.Decide == nil, "the decision rule lives only in AttackWindup")
		end,
	},
	{
		name = "AttackWindup.Decide lands only for live mob and target within attackRange + reach",
		run = function(s)
			local D = s.windup.Decide
			local function inputs(mob: boolean, target: boolean, distance: number): any
				return {
					mobAlive = mob,
					targetAlive = target,
					distance = distance,
					attackRange = 5,
					reach = 2,
				}
			end
			assert(D(inputs(true, true, 3)) == "land", "in range lands")
			assert(D(inputs(true, true, 7)) == "land", "edge of reach lands")
			assert(D(inputs(true, true, 7.01)) == "whiff", "beyond reach whiffs")
			assert(D(inputs(true, false, 1)) == "whiff", "dead target whiffs")
			assert(D(inputs(false, true, 1)) == "whiff", "dead mob whiffs")
			assert(D(inputs(true, true, 0 / 0)) == "whiff", "NaN distance whiffs")
			assert(D(inputs(true, true, math.huge)) == "whiff", "infinite distance whiffs")
			assert(
				D({ mobAlive = true, targetAlive = true, distance = 5, attackRange = 5 }) == "land",
				"missing reach = 0"
			)
			assert(
				D({ mobAlive = true, targetAlive = true, distance = 5.5, attackRange = 5, reach = -3 })
					== "whiff",
				"negative reach clamps to 0"
			)
			local behind = inputs(true, true, 3)
			behind.inArc = false
			assert(D(behind) == "whiff", "behind its back whiffs")
			local covered = inputs(true, true, 3)
			assert(D(covered) == "land", "not asked whether something is in between")
			covered.clear = true
			assert(D(covered) == "land", "nothing in between")
			covered.clear = false
			assert(D(covered) == "whiff", "a wall in between whiffs")
			local mobs = s.io.read(MOBS)
			assert(find(mobs, "inArc = AttackWindup.inArc("), "every blow is checked for its direction")
			assert(find(mobs, "inputs.clear = nothingBetween("), "and for something solid in between")
		end,
	},
	{
		name = "Adapter.mobAttributes emits wind-up attributes only with a profile",
		run = function(s)
			local config = { Template = "Wolf", Name = "Wolf", Health = 30, Damage = 6, WalkSpeed = 14 }
			local plain = s.adapter.mobAttributes(config)
			for key in pairs(plain) do
				assert(
					string.sub(key, 1, 6) ~= "Attack"
						or key == "AttackDamage"
						or key == "AttackCooldown"
						or key == "AttackRange",
					"unexpected " .. key
				)
			end
			assert(
				plain.AttackWindup == nil and plain.AttackReach == nil and plain.AttackArchetype == nil,
				"no profile, no wind-up"
			)
			local attrs = s.adapter.mobAttributes(config, s.profiles.Get("Wolf"))
			assert(attrs.AttackWindup == 0.40 and attrs.AttackReach == 2.5, "wolf windup/reach")
			assert(attrs.AttackArchetype == "quad", "wolf archetype")
			assert(attrs.AttackCooldown == COOLDOWN, "cooldown unchanged")
		end,
	},
	{
		name = "Mobs.luau resolves the wind-up via task.delay with a token, starts no second one and fires windup/whiff",
		run = function(s)
			local mobs = s.io.read(MOBS)
			assert(find(mobs, "require(script.Parent.AttackWindup)"), "AttackWindup require missing")
			assert(find(mobs, '"mob:windup"'), "mob:windup hook missing")
			assert(find(mobs, '"mob:whiff"'), "mob:whiff hook missing")
			assert(find(mobs, '"mob:attack"'), "mob:attack hook missing")
			assert(find(mobs, "or s.winding or"), "no second blow during a wind-up")
			assert(find(mobs, "s.windToken ~= token"), "token check missing")
			assert(find(mobs, "task.delay(windup"), "task.delay resolution missing")
			assert(find(mobs, "AttackWindup.Decide("), "Decide call missing")
			assert(
				find(mobs, '"AttackWindup"') and find(mobs, '"AttackReach"'),
				"attribute resolution missing"
			)
			assert(find(mobs, "flat.Magnitude >= 0.1"), "facing NaN guard missing")
			local died = find(mobs, "local function onDied")
			local diedEnd = died and find(mobs, "activeMobs[s.model] = nil", died)
			assert(died and diedEnd, "onDied missing")
			assert(
				find(string.sub(mobs, died :: number, diedEnd :: number), "cancelWindup(s)"),
				"onDied cancel missing"
			)
		end,
	},
	{
		name = "AttackWindup and EnemyAttackProfiles are require-free and use neither game nor script",
		run = function(s)
			for _, path in ipairs({
				"src/shared/SurvivorCore/systems/AttackWindup.luau",
				"src/shared/Eldoria/EnemyAttackProfiles.luau",
			}) do
				local text = s.io.read(path)
				assert(not find(text, "require("), path .. " must be require-free")
				assert(not find(text, "game:"), path .. " must not use game")
				assert(not find(text, "script."), path .. " must not use script")
			end
		end,
	},
	{
		name = "port stamps AttackStamp on mob:windup and passes the attack profile to mobAttributes",
		run = function(s)
			local port = s.io.read(PORT)
			assert(find(port, 'hooks.on("mob:windup"'), "mob:windup stamp hook missing")
			-- No stamp at impact: the only mob:attack listener is the Movement 2a hit-slow in startMovement.
			local combatAt = string.find(port, "function Port.startCombat()", 1, true)
			local combatEnd = combatAt and string.find(port, "\nend\n", combatAt, true)
			assert(combatAt and combatEnd, "Port.startCombat missing")
			local combat = string.sub(port, combatAt :: number, combatEnd :: number)
			assert(not find(combat, 'hooks.on("mob:attack"'), "no stamp at impact")
			local _, stamps = string.gsub(port, 'SetAttribute%("AttackStamp"', "")
			assert(stamps == 1, "AttackStamp written in one place only, got " .. stamps)
			assert(find(port, "Adapter.mobAttributes(config, profile)"), "profile not passed")
			assert(find(port, "EnemyAttackProfiles.Get("), "profile lookup missing")
		end,
	},
}

return cases
