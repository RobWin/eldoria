--!strict
-- Tests for src/server/EnemyWeapons.luau (pure) over the real WeaponDefs rows and RealmEnemies rosters, and source
-- pins for the attachment in EldoriaServer. No Studio execution: grip alignment and sizes are not covered.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"

local function check(condition: any, message: string)
	assert(condition, message)
end

local function slice(text: string, from: string, to: string): string
	local first = string.find(text, from, 1, true)
	assert(first, "missing: " .. from)
	local last = string.find(text, to, first, true)
	assert(last, "missing end of: " .. from)
	return string.sub(text, first, last)
end

-- Index of `needle`, which must exist.
local function at(text: string, needle: string): number
	local index = string.find(text, needle, 1, true)
	assert(index, "missing: " .. needle)
	return index
end

-- Every kind and boss that the realm camps can produce (all packs and bosses rotate within 30 camps).
local function rosterEnemies(s: any): { any }
	local camps = {}
	for index = 1, 30 do
		local spawns = {}
		for n = 1, 5 do
			table.insert(spawns, { x = index * 137 + n * 6, y = 10, z = index * -91 + n * 4 })
		end
		table.insert(camps, { x = index * 137, z = index * -91, boss = index % 2 == 0, spawns = spawns })
	end
	local out = {}
	-- Without a realm, and with the two realms that between them mix in every figure people.
	for _, roster in
		{ s.enemies.roster(camps), s.enemies.roster(camps, "Humans"), s.enemies.roster(camps, "Orcs") }
	do
		for _, camp in ipairs(roster) do
			for _, enemy in ipairs(camp.enemies) do
				table.insert(out, enemy)
			end
		end
	end
	return out
end

local HUMANOIDS = { "Goblin", "Kobold", "Bandit", "Skeleton", "OrcRaider", "DwarfOutlaw", "ElfRogue" }

local cases: { Case } = {
	{
		name = "enemyweapons: every mapped id is a WeaponDefs row and an item",
		run = function(s)
			local seen: { [string]: boolean } = {}
			local ids = {}
			local function add(id: string)
				if not seen[id] then
					seen[id] = true
					table.insert(ids, id)
				end
			end
			for _, choices in pairs(s.weapons.BY_TEMPLATE) do
				check(#choices > 0, "no empty choice list")
				for _, id in ipairs(choices) do
					add(id)
				end
			end
			for _, id in pairs(s.weapons.BY_BOSS) do
				add(id)
			end
			-- 14 distinct monster and bandit ids (DaggerGoblinShiv: Kobold and FireImp) + 3 boss ids, SpearGoblin is in
			-- both, + 13 ids of the figure peoples (HammerDwarfGreathammer of the StoneCreature is not among them).
			check(#ids == 29, "29 distinct weapons, got " .. #ids)
			for _, id in ipairs(ids) do
				local row = s.defs.byId[id]
				check(row and s.items.Get(id), id .. " exists")
				check(
					row.weaponType == "sword" or s.defs.prototypeParts(row) ~= nil,
					id .. " has a prototype build"
				)
			end
		end,
	},
	{
		name = "enemyweapons: the toy casters and the archer hold a dagger that exists, the zombie nothing",
		run = function(s)
			local expected: { [string]: string } = {
				SkeletonArcher = "DaggerUndead",
				OrcShaman = "DaggerOrcBone",
				ShadowCultist = "DaggerUndead",
				Necromancer = "DaggerUndead",
			}
			for kind, itemId in expected do
				local id, twoHanded = s.weapons.pick(s.defs.byId, kind, nil, 12, -34)
				check(id == itemId and not twoHanded, kind .. " holds " .. itemId)
			end
			check(s.weapons.BY_TEMPLATE.Zombie == nil, "no entry")
			check(s.weapons.pick(s.defs.byId, "Zombie", nil, 12, -34) == nil, "the zombie is unarmed")
		end,
	},
	{
		name = "enemyweapons: FireImp, ForestGuardian and StoneCreature hold one fixed weapon with these hands",
		run = function(s)
			local expected: { { any } } = {
				{ "FireImp", "DaggerGoblinShiv", 1 },
				{ "ForestGuardian", "HammerElfOakmace", 1 },
				{ "StoneCreature", "HammerDwarfGreathammer", 2 },
			}
			for _, entry in ipairs(expected) do
				local kind, itemId, hands = entry[1], entry[2], entry[3]
				local choices = s.weapons.BY_TEMPLATE[kind]
				check(#choices == 1 and choices[1] == itemId, kind .. " list")
				check(s.defs.byId[itemId].hands == hands, itemId .. " hands")
				local id, twoHanded = s.weapons.pick(s.defs.byId, kind, nil, -120, -720)
				check(id == itemId and twoHanded == (hands == 2), kind .. " pick")
			end
		end,
	},
	{
		name = "enemyweapons: only the giants have an own hand point; finite and on the right side",
		run = function(s)
			local kinds = {}
			for kind, hand in pairs(s.weapons.HAND_BY_TEMPLATE) do
				table.insert(kinds, kind)
				check(s.weapons.BY_TEMPLATE[kind] ~= nil, kind .. " holds a weapon")
				for _, axis in ipairs({ "x", "y", "z" }) do
					local value = hand[axis]
					check(
						type(value) == "number" and value == value and math.abs(value) < math.huge,
						kind .. "." .. axis .. " finite"
					)
				end
				check(hand.x > 0, kind .. ": right side (+X)")
			end
			table.sort(kinds)
			check(table.concat(kinds, " ") == "ForestGuardian StoneCreature", "exactly the two giants")
		end,
	},
	{
		name = "enemyweapons: the mapping covers every humanoid archetype and every boss of the realm rosters",
		run = function(s)
			for kind, choices in pairs(s.weapons.BY_TEMPLATE) do
				local id = s.weapons.pick(s.defs.byId, kind, nil, 12, 34)
				check(
					id ~= nil and table.find(choices, id) ~= nil,
					kind .. " holds one of its listed weapons"
				)
			end
			local bosses, kinds = {}, {}
			for _, enemy in ipairs(rosterEnemies(s)) do
				local bossName = enemy.boss and enemy.boss.Name
				local id = s.weapons.pick(s.defs.byId, enemy.kind, bossName, enemy.x, enemy.z)
				if bossName then
					bosses[bossName] = id
					check(id == s.weapons.BY_BOSS[bossName] and id ~= nil, bossName .. " is mapped")
				else
					kinds[enemy.kind] = true
					check(
						(id ~= nil) == (table.find(HUMANOIDS, enemy.kind) ~= nil),
						enemy.kind .. ": only humanoids hold a weapon"
					)
				end
			end
			for name in pairs(s.weapons.BY_BOSS) do
				check(bosses[name], name .. " occurs in the rosters")
			end
			for _, kind in ipairs(HUMANOIDS) do
				check(kinds[kind], kind .. " occurs in the rosters")
			end
		end,
	},
	{
		name = "enemyweapons: the authored Greenvale spawns pick these weapons and no kind holds one weapon only",
		run = function(s)
			-- Spawn positions of src/server/EldoriaServer.server.luau, "Spawn definitions" (goblin camp 420 + offset x,
			-- 338 + offset z; kobolds; Old Watchtower bandits; Moon Temple skeletons). The lists are ordered for this.
			local authored: { [string]: { { any } } } = {
				Goblin = {
					{ 420, 338, "DaggerGoblinHook" },
					{ 430, 344, "SpearGoblin" },
					{ 412, 348, "SwordGoblinRusty" },
					{ 425, 329, "DaggerGoblin" },
				},
				Kobold = { { 400, 345, "HammerGoblinClubhammer" }, { 435, 315, "DaggerGoblinShiv" } },
				Bandit = {
					{ 330, -230, "DaggerBanditShort" },
					{ 370, -270, "DaggerBandit" },
					{ 310, -290, "SpearBandit" },
				},
				Skeleton = {
					{ -140, -730, "SwordUndeadGrave" },
					{ -170, -770, "SpearWraith" },
					{ -120, -760, "DaggerUndead" },
				},
			}
			for kind, spawns in pairs(authored) do
				local distinct: { [string]: boolean } = {}
				local count = 0
				for _, spawn in ipairs(spawns) do
					local id = s.weapons.pick(s.defs.byId, kind, nil, spawn[1], spawn[2])
					check(
						id == spawn[3],
						kind .. " at " .. spawn[1] .. "," .. spawn[2] .. " holds " .. spawn[3]
					)
					check(id == s.weapons.pick(s.defs.byId, kind, nil, spawn[1], spawn[2]), "deterministic")
					check(
						id == s.weapons.pick(s.defs.byId, kind, nil, spawn[1] + 0.2, spawn[2] - 0.2),
						"rounded position"
					)
					if not distinct[id] then
						distinct[id] = true
						count += 1
					end
				end
				check(count == #spawns, kind .. ": every authored spawn holds a different weapon")
			end
		end,
	},
	{
		name = "enemyweapons: over a grid of spawns every listed weapon occurs, none outside the list, three classes for goblins and skeletons",
		run = function(s)
			for kind, choices in pairs(s.weapons.BY_TEMPLATE) do
				local seen: { [string]: boolean } = {}
				local classes: { [string]: boolean } = {}
				-- Grids with steps of 35 and 50 (authored spawns are mostly multiples of ten: a parity rule would give one weapon).
				for step = 7, 10, 3 do
					for x = -500, 500, step * 5 do
						for z = -500, 500, step * 5 do
							local id = s.weapons.pick(s.defs.byId, kind, nil, x, z)
							check(id ~= nil and table.find(choices, id) ~= nil, kind .. ": a listed weapon")
							seen[id :: string] = true
							classes[s.defs.byId[id :: string].weaponType] = true
						end
					end
				end
				for _, id in ipairs(choices) do
					check(seen[id], kind .. ": " .. id .. " occurs over the grid")
				end
				if kind == "Goblin" or kind == "Skeleton" then
					local n = 0
					for _ in pairs(classes) do
						n += 1
					end
					check(n >= 3, kind .. ": at least three weapon classes, got " .. n)
				end
			end
		end,
	},
	{
		name = "enemyweapons: two-handed comes from the row; unknown enemies and missing rows give nil",
		run = function(s)
			local function pick(template: string, boss: string?, byId: any?): (string?, boolean)
				return s.weapons.pick(byId or s.defs.byId, template, boss, 1, 2)
			end
			local id, twoHanded = pick("Skeleton", "Grave Knight")
			check(id == "HammerUndeadGravemaul" and twoHanded == true, "gravemaul is two-handed")
			for _, args in ipairs({
				{ "Goblin", "Goblin Warlord" },
				{ "Bandit", "Bandit Captain" },
				{ "Skeleton" },
			}) do
				local _, both = pick(args[1], args[2])
				check(both == false, args[1] .. " weapon is one-handed")
			end
			for _, args in ipairs({ { "Wolf" }, { "Goblin", "Nobody" } }) do
				local none, both = pick(args[1], args[2])
				check(none == nil and both == false, args[1] .. " unknown")
			end
			check(pick("Goblin", nil, {}) == nil, "an id without a row")
			check(
				s.weapons.pick(s.defs.byId, "Bandit", nil, 0 / 0, math.huge) ~= nil,
				"no error on bad numbers"
			)
		end,
	},
	{
		name = "enemyweapons: the replaced part names are the ones CreatureFactory builds",
		run = function(s)
			local factory = s.read("src/shared/Eldoria/CreatureFactory.luau")
			local names = table.clone(s.weapons.BUILT_IN_PARTS)
			table.insert(names, s.weapons.SHIELD_PART)
			for _, name in ipairs(names) do
				at(factory, 'Name = "' .. name .. '",')
			end
			at(factory, 'body.Name = "Body"')
		end,
	},
	{
		name = "enemyweapons wiring: only factory models, before parenting, look only (source pins)",
		run = function(s)
			local server = s.read(SERVER)
			local make = slice(server, "local function makeEnemy(config, position, post)", "\nend\n")
			local attachAt = at(
				make,
				"if not template then\n\t\tlocal swingStyle = attachEnemyWeapon(model, root, config, position)"
			)
			local styleAt = at(make, 'model:SetAttribute("WeaponSwing", swingStyle)')
			check(
				attachAt < styleAt and styleAt < at(make, "model.Parent = enemiesFolder"),
				"attached and marked before parenting"
			)

			local attach = slice(server, "local function attachEnemyWeapon(", "\nend\n")
			at(attach, 'model:FindFirstChild("Body")')
			at(attach, "if config.Boss then config.Name else nil")
			at(attach, "body.CFrame * CFrame.new(root.Size.X / 2 + 0.25, -0.4 * root.Size.Y, 0)")
			at(attach, "EnemyWeapons.HAND_BY_TEMPLATE[config.Template]")
			at(attach, "body.CFrame * CFrame.new(hand.x, hand.y, hand.z)")
			at(attach, "local target = fist * grip:Inverse()")
			local oldAt = at(attach, "local oldHandle = handle.CFrame")
			local moveAt = at(attach, "part.CFrame = target * oldHandle:Inverse() * entry.frame")
			local wristAt = at(attach, "wrist.Part0 = arm\n\t\t\twrist.Part1 = handle")
			local weldAt = at(attach, "weld.Part0 = body\n\t\t\tweld.Part1 = handle")
			check(
				moveAt < wristAt and wristAt < weldAt,
				"wrist joint on the weapon arm, else the weld to Body"
			)
			local cleanupAt = at(attach, "table.find(EnemyWeapons.BUILT_IN_PARTS, part.Name)")
			check(oldAt < moveAt and moveAt < weldAt, "handle read, all parts moved, then welded")
			check(weldAt < cleanupAt, "old weapon removed after the build")
			local failAt = at(attach, "if not ok then\n\t\tholder:Destroy()")
			check(failAt < cleanupAt, "a failed build keeps the old weapon")
			at(attach, "twoHanded and part.Name == EnemyWeapons.SHIELD_PART")
			for _, flag in ipairs({
				"part.Massless = true",
				"part.Anchored = false",
				"part.CanCollide = false",
				"part.CanQuery = false",
				"part.CanTouch = false",
			}) do
				check(at(attach, flag) < wristAt, flag)
			end
		end,
	},
	{
		name = "enemyweapons wiring: player precedence and grips, no Tool or item attribute (source pins)",
		run = function(s)
			local server = s.read(SERVER)
			local build = slice(server, "local function buildEnemyWeapon(", "\nend\n")
			local templateAt = at(build, "VisualAssets.GetWeapon(itemId)")
			local meshAt = at(build, "CodeWeapons.get(itemId)")
			local prototypeAt = at(build, "WeaponDefs.prototypeParts(row)")
			check(templateAt < meshAt and meshAt < prototypeAt, "template, code mesh, prototype")
			at(build, "source:Destroy()")
			at(build, "Vector3.new(codeEntry.size.x, codeEntry.size.y, codeEntry.size.z)")
			at(build, "WeaponGrips.getForItem(codeEntry.weaponType, itemId)")
			at(build, "prototypeGrip(row.weaponType, itemId)")
			at(build, "buildPrototypeSword(holder, data, row.lengthStuds)")
			local tool = slice(server, "local function makeToolInstance(player, piece)", "\nend\n")
			at(tool, "buildPrototypeSword(tool, data)")
			check(
				not string.find(tool, "buildPrototypeSword(tool, data,", 1, true),
				"the player sword passes no length (fixed 5.1 build)"
			)
			local swordFn = slice(server, "local function buildPrototypeSword(", "\nend\n")
			at(swordFn, "WeaponDefs.swordPrototype(lengthStuds)")

			local both = build .. slice(server, "local function attachEnemyWeapon(", "\nend\n")
			for _, needle in ipairs({
				"ItemId",
				"SetAttribute",
				'Instance.new("Tool")',
				"tool.Grip =",
				"makeEnemy(",
				"Part0 = root",
			}) do
				check(not string.find(both, needle, 1, true), "enemy weapon code must not contain " .. needle)
			end
		end,
	},
}

return cases
