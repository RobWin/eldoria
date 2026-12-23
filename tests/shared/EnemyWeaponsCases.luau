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
	for _, camp in ipairs(s.enemies.roster(camps)) do
		for _, enemy in ipairs(camp.enemies) do
			table.insert(out, enemy)
		end
	end
	return out
end

local HUMANOIDS = { "Goblin", "Kobold", "Bandit", "Skeleton" }

local cases: { Case } = {
	{
		name = "enemyweapons: every mapped id is a WeaponDefs row and an item",
		run = function(s)
			local ids = {}
			for _, choices in pairs(s.weapons.BY_TEMPLATE) do
				check(#choices > 0, "no empty choice list")
				for _, id in ipairs(choices) do
					table.insert(ids, id)
				end
			end
			for _, id in pairs(s.weapons.BY_BOSS) do
				table.insert(ids, id)
			end
			check(#ids == 8, "five archetype and three boss weapons")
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
		name = "enemyweapons: the mapping covers every humanoid archetype and every boss of the realm rosters",
		run = function(s)
			local expected = {
				Goblin = "DaggerGoblin",
				Kobold = "HammerGoblinClubhammer",
				Skeleton = "SwordUndeadGrave",
			}
			for kind, id in pairs(expected) do
				check(s.weapons.pick(s.defs.byId, kind, nil, 12, 34) == id, kind .. " holds " .. id)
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
		name = "enemyweapons: the bandit weapon is fixed per spawn and both weapons occur",
		run = function(s)
			local function pick(x: number, z: number): string
				local id = s.weapons.pick(s.defs.byId, "Bandit", nil, x, z)
				check(id == "DaggerBandit" or id == "SpearBandit", "a bandit weapon")
				check(id == s.weapons.pick(s.defs.byId, "Bandit", nil, x, z), "deterministic")
				check(id == s.weapons.pick(s.defs.byId, "Bandit", nil, x + 0.2, z - 0.2), "rounded position")
				return id
			end
			local seen: { [string]: boolean } = {}
			for _, p in ipairs({ { 330, -230 }, { 370, -270 }, { 310, -290 } }) do -- the Greenvale bandits
				seen[pick(p[1], p[2])] = true
			end
			check(seen.DaggerBandit and seen.SpearBandit, "both weapons among the three Greenvale bandits")
			-- Even coordinates only, as authored spawns often are: a parity rule would give one weapon.
			local spears, total = 0, 0
			for x = -1000, 1000, 50 do
				for z = -1000, 1000, 50 do
					total += 1
					if pick(x, z) == "SpearBandit" then
						spears += 1
					end
				end
			end
			check(spears > total * 0.4 and spears < total * 0.6, "roughly half: " .. spears .. "/" .. total)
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
			local make = slice(server, "local function makeEnemy(config, position)", "\nend\n")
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
			at(build, "buildPrototypeSword(holder, data)")
			local tool = slice(server, "local function makeToolInstance(player, itemId)", "\nend\n")
			at(tool, "buildPrototypeSword(tool, data)")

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
