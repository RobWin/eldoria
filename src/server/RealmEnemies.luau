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

local UNDEAD_PACK = { "Skeleton", "Skeleton", "GiantRat", "Skeleton" }

local PACKS = {
	{ "Goblin", "Goblin", "Kobold", "Goblin" },
	BANDIT_PACK,
	{ "Wolf", "Wolf", "Wolf", "WildBoar" },
	UNDEAD_PACK,
	{ "Kobold", "GiantRat", "Kobold", "GiantRat" },
}

-- GuardKind values with a fixed pack; the camps of other values take turns through PACKS.
local KIND_PACKS: { [string]: { string } } = {
	[BANDIT_KIND] = BANDIT_PACK,
	goblin = PACKS[1],
	beast = PACKS[3],
	undead = UNDEAD_PACK,
}

-- Camps marked with one of these GuardKind values hold figure peoples, in every realm.
local PEOPLE_PACKS: { [string]: { string } } = {
	orc = { "OrcRaider" },
	troll = { "CaveTroll" }, -- its boss is still the Goblin Warlord
	orc_raiders = { "OrcRaider" },
	dwarf_outlaws = { "DwarfOutlaw" },
	elf_rogues = { "ElfRogue" },
	raiders = { "OrcRaider", "DwarfOutlaw", "ElfRogue" },
}

-- With enemyRigs only. The archer is in slot 3: a REALM_PEOPLE figure takes slot 2 of the default camps.
local RIG_UNDEAD_PACK = { "Skeleton", "Zombie", "SkeletonArcher", "Skeleton" }
local RIG_ORC_PACK = { "OrcRaider", "OrcShaman" }
local RIG_PEOPLE_PACKS: { [string]: { string } } = {
	orc = RIG_ORC_PACK,
	orc_raiders = RIG_ORC_PACK,
}

-- The people that mix into the default camps of a realm (no GuardKind, no GuardSite), by PlaceConfig realm name.
local REALM_PEOPLE: { [string]: { string } } = {
	Humans = { "OrcRaider", "ElfRogue" },
	Elves = { "OrcRaider" },
	Dwarves = { "OrcRaider" },
	Orcs = { "DwarfOutlaw", "ElfRogue" },
	four = { "OrcRaider", "DwarfOutlaw", "ElfRogue" }, -- the combined place
}

-- The people of a bandit camp by its region in the combined place (RealmRegions); humans = bandits.
local REGION_PEOPLE: { [string]: { string } } = {
	elves = { "ElfRogue" },
	dwarves = { "DwarfOutlaw" },
	orcs = { "OrcRaider" },
}

-- Sites of the combined place ("four") with enemies of their own, by GuardSite. slot: only that enemy of the camp;
-- pack: every enemy. A boss slot stays, and the number of enemies stays.
local SITE_OVERRIDES: { [string]: { slot: number?, pack: { string } } } = {
	Kriegsfestung_Vorfeld = { slot = 1, pack = { "Minotaur" } },
	Kriegsfestung_Tor = { slot = 1, pack = { "CaveTroll" } },
	Nachtstollen_Vorplatz = { pack = { "ShadowCultist", "Necromancer", "Skeleton" } },
}

local BANDIT_BOSS = { kind = "Bandit", Name = "Bandit Captain", Health = 270, Damage = 18 }
local GOBLIN_BOSS = { kind = "Goblin", Name = "Goblin Warlord", Health = 240, Damage = 18 }
local UNDEAD_BOSS = { kind = "Skeleton", Name = "Grave Knight", Health = 300, Damage = 18 }
local BOSSES = { BANDIT_BOSS, GOBLIN_BOSS, UNDEAD_BOSS }

-- GuardKind values with a fixed boss; they do not take a turn in the boss rotation.
local KIND_BOSSES: { [string]: any } = {
	[BANDIT_KIND] = BANDIT_BOSS,
	goblin = GOBLIN_BOSS,
	orc = GOBLIN_BOSS,
	troll = GOBLIN_BOSS,
	undead = UNDEAD_BOSS,
}

-- One entry per camp of the layout, in the shape CampDirector takes: 2 to 4 enemies, never more than the
-- camp has places; the first enemy of a boss camp is the boss. guardKind fixes the pack (KIND_PACKS, PEOPLE_PACKS)
-- and the boss (KIND_BOSSES). guard is passed through for the loot lock.
-- An authored camp (SpawnPoint parts) has one enemy at every place; the pack repeats when it is too short.
-- A camp of a PEOPLE_PACKS kind holds that people (a boss camp has its boss first). With a realm,
-- the second enemy of every camp without guardKind and guard is one of its REALM_PEOPLE; a boss never. Only that
-- slot, so every species of the packs still appears in the default camps.
-- regionOf (combined place only): a bandit camp holds the people of the region it lies in; its captain stays.
-- enemyRigs (default off; switch EldoriaEnemyRigs): without it `troll` camps hold orc raiders, SITE_OVERRIDES is
-- inactive and the undead and orc camps keep their old packs (no Zombie, SkeletonArcher, OrcShaman, ShadowCultist or
-- Necromancer anywhere).
-- Second result: the sorted GuardSite names of SITE_OVERRIDES that no camp has (switch on and realm "four" only, else
-- empty).
function RealmEnemies.roster(
	camps: { any },
	realm: string?,
	regionOf: ((x: number, z: number) -> string?)?,
	enemyRigs: boolean?
): ({ any }, { string })
	local out = {}
	local matched: { [string]: boolean } = {}
	local bosses = 0
	for index, camp in ipairs(camps) do
		local guardKind = camp.guardKind or ""
		local pack = KIND_PACKS[guardKind] or PACKS[(index - 1) % #PACKS + 1]
		local people: { string }? = PEOPLE_PACKS[guardKind]
		if enemyRigs then
			pack = if pack == UNDEAD_PACK then RIG_UNDEAD_PACK else pack
			people = RIG_PEOPLE_PACKS[guardKind] or people
		elseif guardKind == "troll" then
			people = PEOPLE_PACKS.orc
		end
		if guardKind == BANDIT_KIND and regionOf then
			people = REGION_PEOPLE[regionOf(camp.x, camp.z) or ""]
		end
		local plain = camp.guardKind == nil and camp.guard == nil
		local mix = if plain and realm ~= nil then REALM_PEOPLE[realm] else nil
		local wander = camp.mob and camp.mob.WanderRadius
		local override = if enemyRigs
				and realm == "four"
				and camp.guard ~= nil
			then SITE_OVERRIDES[camp.guard]
			else nil
		if override then
			matched[camp.guard] = true
		end
		local enemies = {}
		-- A patrol is always three: a column that looks like one.
		local count = if camp.authored
			then #camp.spawns
			else math.min(#camp.spawns, if camp.route then 3 else 2 + index % 3)
		for n = 1, count do
			local spot = camp.spawns[n]
			local kind = pack[(n - 1) % #pack + 1]
			if people then
				kind = people[(index + n - 2) % #people + 1]
			elseif mix and n == 2 then
				kind = mix[(index - 1) % #mix + 1]
			end
			local isBoss = camp.boss and n == 1
			if override and not isBoss and (override.slot == nil or override.slot == n) then
				kind = override.pack[(n - 1) % #override.pack + 1]
			end
			local enemy: any = { x = spot.x, y = spot.y, z = spot.z, kind = kind }
			enemy.mob = camp.mob
			if camp.authored then
				enemy.authored = true
				enemy.instance = spot.instance
			end
			if isBoss then
				enemy.boss = KIND_BOSSES[guardKind]
				if enemy.boss == nil then
					bosses += 1
					enemy.boss = BOSSES[(bosses - 1) % #BOSSES + 1]
				end
				enemy.kind = enemy.boss.kind
			end
			enemy.post = {
				group = index,
				index = n, -- its duty follows from it (EnemyHost)
				size = count,
				site = camp.guard, -- GuardSite, for site quests (Port.siteEnemyDefeated); nil without one
				x = camp.x,
				y = camp.y,
				z = camp.z,
				radius = camp.radius,
				round = camp.round,
				loop = camp.loop,
				route = camp.route,
				-- nil = the default of EnemyBrain; EnemyTactics strolls 3 studs or more.
				wander = if wander then math.max(wander, 3) else nil,
			}
			table.insert(enemies, enemy)
		end
		table.insert(out, { x = camp.x, z = camp.z, guard = camp.guard, enemies = enemies })
	end
	local unmatched: { string } = {}
	if enemyRigs and realm == "four" then
		for site in SITE_OVERRIDES do
			if not matched[site] then
				table.insert(unmatched, site)
			end
		end
		table.sort(unmatched)
	end
	return out, unmatched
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

-- Whether the death of one enemy cleared its camp: a camp of two or more, and none of the others lives.
-- post: its camp post, nil outside camps; livingGroups: post.group of every other living camp enemy.
function RealmEnemies.campCleared(post: any, livingGroups: { number }): boolean
	return post ~= nil and post.size > 1 and table.find(livingGroups, post.group) == nil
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
