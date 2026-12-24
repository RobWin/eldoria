--!strict
-- Who stands in the loot camps of a realm, and the two decisions of the camp ports of EldoriaServer (no
-- services; players and models are passed in). Names refer to the enemy archetypes of EldoriaServer; a boss
-- is a stronger copy of one of them. The same camps always give the same enemies.
-- ALL NUMBERS ARE PLACEHOLDERS until playtests.

local RealmEnemies = {}

-- The floor of an authored enemy place is searched from just above its SpawnPoint, below a normal ceiling.
RealmEnemies.FLOOR_START = 2
RealmEnemies.FLOOR_DEPTH = 14

local BANDIT_KIND = "bandit" -- attribute GuardKind of a camp marker
local BANDIT_PACK = { "Bandit", "Bandit", "Wolf", "Bandit" }

local PACKS = {
	{ "Goblin", "Goblin", "Kobold", "Goblin" },
	BANDIT_PACK,
	{ "Wolf", "Wolf", "Wolf", "WildBoar" },
	{ "Skeleton", "Skeleton", "GiantRat", "Skeleton" },
	{ "Kobold", "GiantRat", "Kobold", "GiantRat" },
}

local BANDIT_BOSS = { kind = "Bandit", Name = "Bandit Captain", Health = 270, Damage = 18 }
local BOSSES = {
	BANDIT_BOSS,
	{ kind = "Goblin", Name = "Goblin Warlord", Health = 240, Damage = 18 },
	{ kind = "Skeleton", Name = "Grave Knight", Health = 300, Damage = 18 },
}

-- One entry per camp of the layout, in the shape CampDirector takes: 2 to 4 enemies, never more than the
-- camp has places; the first enemy of a boss camp is the boss. A bandit camp (guardKind) has bandits and the
-- Bandit Captain only, and does not take a turn in the boss rotation. guard is passed through for the loot lock.
-- An authored camp (SpawnPoint parts) has one enemy at every place; the pack repeats when it is too short.
function RealmEnemies.roster(camps: { any }): { any }
	local out = {}
	local bosses = 0
	for index, camp in ipairs(camps) do
		local bandits = camp.guardKind == BANDIT_KIND
		local pack = if bandits then BANDIT_PACK else PACKS[(index - 1) % #PACKS + 1]
		local enemies = {}
		local count = if camp.authored then #camp.spawns else math.min(#camp.spawns, 2 + index % 3)
		for n = 1, count do
			local spot = camp.spawns[n]
			local enemy: any = { x = spot.x, y = spot.y, z = spot.z, kind = pack[(n - 1) % #pack + 1] }
			enemy.mob = camp.mob
			if camp.authored then
				enemy.authored = true
				enemy.instance = spot.instance
			end
			if camp.boss and n == 1 then
				if bandits then
					enemy.boss = BANDIT_BOSS
				else
					bosses += 1
					enemy.boss = BOSSES[(bosses - 1) % #BOSSES + 1]
				end
				enemy.kind = enemy.boss.kind
			end
			table.insert(enemies, enemy)
		end
		table.insert(out, { x = camp.x, z = camp.z, guard = camp.guard, enemies = enemies })
	end
	return out
end

-- The enemy config of one roster entry. A boss is a copy; the shared archetype is never changed. The optional
-- fields MobOverrides (EldoriaSurvivorCorePort.adoptEnemy) and SeedY (makeEnemy) come from the camp marker.
function RealmEnemies.config(archetypes: { [string]: any }, enemy: any): any
	local base = archetypes[enemy.kind]
	if enemy.boss == nil and enemy.mob == nil and not enemy.authored then
		return base
	end
	local config = table.clone(base)
	config.MobOverrides = enemy.mob
	if enemy.authored then
		config.SeedY = math.floor(enemy.y)
	end
	if enemy.boss == nil then
		return config
	end
	config.Name = enemy.boss.Name
	config.Health = enemy.boss.Health
	config.Damage = enemy.boss.Damage
	config.Boss = true
	return config
end

-- The spawn port of CampDirector. ports:
--   make(config, enemy) -> (model?, adoptFailed?)       EldoriaServer.makeEnemy; without config.FloorY it uses the
--                                                       Terrain surface, with it the given floor
--   floorBelow(x, y, z, depth, ignore) -> number?       first collidable surface below y, terrain included
--   warn(text)
-- An authored place without a floor is skipped, never moved to the Terrain, and reported once.
function RealmEnemies.spawner(archetypes: { [string]: any }, ports: any): (any) -> (any, boolean)
	local warned: { [any]: boolean } = {}
	return function(enemy: any): (any, boolean)
		local config = RealmEnemies.config(archetypes, enemy)
		if enemy.authored then
			local floorY = ports.floorBelow(
				enemy.x,
				enemy.y + RealmEnemies.FLOOR_START,
				enemy.z,
				RealmEnemies.FLOOR_DEPTH,
				enemy.instance
			)
			if floorY == nil then
				if not warned[enemy] then
					warned[enemy] = true
					ports.warn(
						string.format(
							"no floor below SpawnPoint (%.1f, %.1f, %.1f), its enemy is skipped",
							enemy.x,
							enemy.y,
							enemy.z
						)
					)
				end
				return nil, false
			end
			config.FloorY = floorY -- config is a copy for an authored enemy
		end
		local model, adoptFailed = ports.make(config, enemy)
		return model, adoptFailed == true
	end
end

-- Horizontal positions of the players with a living character.
function RealmEnemies.livingPositions(players: { any }): { any }
	local positions = {}
	for _, player in ipairs(players) do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and humanoid and humanoid.Health > 0 then
			table.insert(positions, { x = root.Position.X, z = root.Position.Z })
		end
	end
	return positions
end

-- A dead body is removed by its own Died handler, after the loot. That handler may not have run yet (and
-- marked it Dead) when the Humanoid is already at 0 health.
function RealmEnemies.mayDestroy(model: any): boolean
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	return not model:GetAttribute("Dead") and not (humanoid and humanoid.Health <= 0)
end

return RealmEnemies
