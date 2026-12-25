--!strict
-- Who stands in the loot camps of a realm, and the two decisions of the camp ports of EldoriaServer (no
-- services; players and models are passed in). Names refer to the enemy archetypes of EldoriaServer; a boss
-- is a stronger copy of one of them. The same camps always give the same enemies.
-- ALL NUMBERS ARE PLACEHOLDERS until playtests.

local RealmEnemies = {}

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
function RealmEnemies.roster(camps: { any }): { any }
	local out = {}
	local bosses = 0
	for index, camp in ipairs(camps) do
		local bandits = camp.guardKind == BANDIT_KIND
		local pack = if bandits then BANDIT_PACK else PACKS[(index - 1) % #PACKS + 1]
		local enemies = {}
		-- A patrol is always three: a column that looks like one.
		for n = 1, math.min(#camp.spawns, if camp.route then 3 else 2 + index % 3) do
			local spot = camp.spawns[n]
			local enemy: any = { x = spot.x, y = spot.y, z = spot.z, kind = pack[n] }
			if camp.boss and n == 1 then
				if bandits then
					enemy.boss = BANDIT_BOSS
				else
					bosses += 1
					enemy.boss = BOSSES[(bosses - 1) % #BOSSES + 1]
				end
				enemy.kind = enemy.boss.kind
			end
			enemy.post = {
				group = index,
				index = n, -- its duty follows from it (EnemyHost)
				x = camp.x,
				y = camp.y,
				z = camp.z,
				radius = camp.radius,
				round = camp.round,
				loop = camp.loop,
				route = camp.route,
			}
			table.insert(enemies, enemy)
		end
		table.insert(out, { x = camp.x, z = camp.z, guard = camp.guard, enemies = enemies })
	end
	return out
end

-- The enemy config of one roster entry. A boss is a copy; the shared archetype is never changed.
function RealmEnemies.config(archetypes: { [string]: any }, enemy: any): any
	local base = archetypes[enemy.kind]
	if enemy.boss == nil then
		return base
	end
	local config = table.clone(base)
	config.Name = enemy.boss.Name
	config.Health = enemy.boss.Health
	config.Damage = enemy.boss.Damage
	config.Boss = true
	return config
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
