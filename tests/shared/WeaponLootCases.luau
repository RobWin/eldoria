--!strict
-- Tests for src/server/WeaponLoot.luau (server-only weapon drops) and source pins of its two call sites.
-- subject = { loot, ranged (RangedWeapon), defs (WeaponDefs), items (ItemData), visual (CodeWeaponVisual),
-- meshes (CodeWeaponMeshes), core (EquipmentCore), read }. Chances and weights are placeholders.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local CHESTS = "src/server/EldoriaLootChests.server.luau"

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function eq(actual: any, expected: any, message: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", message, tostring(expected), tostring(actual)), 2)
	end
end

local function hasProblem(problems: { string }, needle: string): boolean
	for _, problem in ipairs(problems) do
		if string.find(problem, needle, 1, true) then
			return true
		end
	end
	return false
end

local function ordered(text: string, needles: { string })
	local at = 1
	for _, needle in ipairs(needles) do
		local found = string.find(text, needle, at, true)
		check(found, "missing or out of order: " .. needle)
		at = (found :: number) + #needle
	end
end

local ROWS = {
	{ id = "D1", people = "goblin", weaponType = "dagger" },
	{ id = "D2", people = "goblin", weaponType = "dagger" },
	{ id = "S1", people = "goblin", weaponType = "spear" },
	{ id = "H1", people = "goblin", weaponType = "hammer" },
	{ id = "DB", people = "bandit", weaponType = "dagger" },
	{ id = "HU", people = "undead", weaponType = "hammer" },
	{ id = "SH", people = "human", weaponType = "spear" },
	{ id = "OD", people = "orc", weaponType = "dagger" },
	{ id = "WD", people = "dwarf", weaponType = "dagger" },
	{ id = "ED", people = "elf", weaponType = "dagger" },
	{ id = "Bow", people = "goblin", weaponType = "bow" },
}

local cases: { Case } = {
	{
		name = "weaponloot: every loot weapon fits both player weapon slots regardless of origin",
		run = function(s)
			for _, row in ipairs(s.defs.rows) do
				eq(s.loot.rollChestWeapon({ row }, 0), row.id, "chest eligibility " .. row.id)
				local item = s.items.Get(row.id)
				check(item ~= nil, "missing item " .. row.id)
				eq(item.people, row.people, "retain origin " .. row.id)
				local entry = { instanceId = "loot-" .. row.id, itemId = row.id, quantity = 1 }
				for _, slot in ipairs({ "weapon1", "weapon2" }) do
					local plan, code = s.core.planEquip(s.core.new(), { [row.id] = item }, entry, slot)
					check(type(plan) == "table", row.id .. " equip: " .. tostring(code))
					eq(plan.state.slots[slot].itemId, row.id, slot)
				end
			end
			local axe = s.defs.byId.AxeOrcWar
			eq(s.loot.rollEnemyDrop("OrcRaider", { axe }, 0, 0), axe.id, "Orc Raider drop eligibility")
			eq(s.items.Get(axe.id).twoHanded, true, "battle axe keeps its two-handed definition")
		end,
	},
	{
		name = "weaponloot template map: exactly goblin, bandit, skeleton, kobold, the figures and the toy enemies, every pool non-empty",
		run = function(s)
			local expected: { [string]: string } = {
				Goblin = "goblin",
				Bandit = "bandit",
				Skeleton = "undead",
				Kobold = "goblin",
				OrcRaider = "orc",
				DwarfOutlaw = "dwarf",
				ElfRogue = "elf",
				Zombie = "undead",
				SkeletonArcher = "undead",
				OrcShaman = "orc",
				ShadowCultist = "undead",
				Necromancer = "undead",
				AxeKnight = "bandit",
			}
			local n = 0
			for template, people in pairs(s.loot.TEMPLATE_PEOPLE) do
				n += 1
				eq(people, expected[template], template)
				eq(s.loot.DROP_CHANCE[people], 0.06, "drop chance " .. people)
				check(s.loot.rollEnemyDrop(template, s.defs.rows, 0, 0) ~= nil, "empty pool " .. template)
			end
			eq(n, 13, "mapped templates")
			local server = s.read(SERVER)
			for template in pairs(expected) do
				check(
					string.find(server, 'Template = "' .. template .. '"', 1, true),
					"no such enemy template " .. template
				)
			end
		end,
	},
	{
		name = "weaponloot validate accepts the real rows against ItemData",
		run = function(s)
			local problems = s.loot.validate(s.defs.rows, s.ranged.isRanged, {
				itemExists = function(id: string)
					return s.items.Get(id) ~= nil
				end,
			})
			eq(#problems, 0, table.concat(problems, "; "))
		end,
	},
	{
		name = "weaponloot enemy drop goldens: chance gate, class weights 5/3/2, equal share inside a class",
		run = function(s)
			local function drop(uChance: number, uPick: number): string?
				return s.loot.rollEnemyDrop("Goblin", ROWS, uChance, uPick)
			end
			eq(drop(0, 0), "D1", "u 0")
			eq(drop(0.0599, 0.24), "D1", "0.24")
			eq(drop(0, 0.26), "D2", "0.26")
			eq(drop(0, 0.49), "D2", "0.49")
			eq(drop(0, 0.51), "S1", "0.51")
			eq(drop(0, 0.79), "S1", "0.79")
			eq(drop(0, 0.81), "H1", "0.81")
			eq(drop(0, 0.9999), "H1", "0.9999")
			eq(drop(0, 1), "H1", "u 1 stays in range")
			eq(drop(0.06, 0), nil, "chance is exclusive")
			eq(drop(0.9999, 0), nil, "no drop")
			eq(drop(0 / 0, 0), nil, "nan chance")
			eq(drop(0, 0 / 0), nil, "nan pick")
			eq(s.loot.rollEnemyDrop("Kobold", ROWS, 0, 0), "D1", "kobold carries goblin weapons")
			eq(s.loot.rollEnemyDrop("Skeleton", ROWS, 0, 0.5), "HU", "single-class pool")
		end,
	},
	{
		name = "weaponloot unknown or missing templates and an empty pool drop nothing",
		run = function(s)
			for _, template in ipairs({ "Wolf", "Slime", "goblin", "" }) do
				eq(s.loot.rollEnemyDrop(template, ROWS, 0, 0), nil, template)
			end
			eq(s.loot.rollEnemyDrop(nil, ROWS, 0, 0), nil, "nil template")
			eq(s.loot.rollEnemyDrop("Goblin", {}, 0, 0), nil, "no rows")
			eq(s.loot.rollChestWeapon({}, 0), nil, "no chest rows")
		end,
	},
	{
		name = "weaponloot sweep over the real rows: people filter, every row reachable, class shares, never a bow",
		run = function(s)
			local N = 20000
			for template, people in pairs(s.loot.TEMPLATE_PEOPLE) do
				local seen: { [string]: boolean } = {}
				for i = 0, N - 1 do
					local id = s.loot.rollEnemyDrop(template, s.defs.rows, 0, i / N)
					eq(s.defs.byId[id].people, people, template .. " dropped " .. tostring(id))
					seen[id] = true
				end
				for _, row in ipairs(s.defs.rows) do
					if row.weaponType == "axe" and people ~= "dwarf" and people ~= "orc" then
						-- The other peoples of these templates have no axe.
						check(not seen[row.id], "axe from the own people of " .. template .. ": " .. row.id)
					end
					eq(seen[row.id] == true, row.people == people, template .. " reach " .. row.id)
				end
			end
			local perClass: { [string]: number } = {}
			local seen: { [string]: boolean } = {}
			for i = 0, N - 1 do
				local id = s.loot.rollChestWeapon(s.defs.rows, i / N)
				local class = s.defs.byId[id].weaponType
				perClass[class] = (perClass[class] or 0) + 1
				seen[id] = true
			end
			for _, row in ipairs(s.defs.rows) do
				check(seen[row.id], "chest cannot give " .. row.id)
			end
			local weights = { dagger = 5, spear = 3, hammer = 2, sword = 6, axe = 2 } -- sum 18
			for class, weight in pairs(weights) do
				eq(s.loot.CLASS_WEIGHTS[class], weight, "weight " .. class)
				check(math.abs(perClass[class] / N - weight / 18) < 0.001, class .. " share")
			end
			for class in pairs(perClass) do
				check((weights :: any)[class] ~= nil, "unexpected class " .. class)
			end
			for i = 0, 999 do
				check(s.loot.rollChestWeapon(ROWS, i / 1000) ~= "Bow", "bow dropped")
			end
		end,
	},
	{
		name = "weaponloot real rows: goblin and undead drop swords (6 of 16), chest per-item shares",
		run = function(s)
			local N = 16000
			local function share(fn: (number) -> string?, id: string): number
				local hits = 0
				for i = 0, N - 1 do
					if fn(i / N) == id then
						hits += 1
					end
				end
				return hits / N
			end
			local rows = s.defs.rows
			local goblin = function(u: number)
				return s.loot.rollEnemyDrop("Goblin", rows, 0, u)
			end
			local undead = function(u: number)
				return s.loot.rollEnemyDrop("Skeleton", rows, 0, u)
			end
			local chest = function(u: number)
				return s.loot.rollChestWeapon(rows, u)
			end
			check(math.abs(share(goblin, "SwordGoblinScrap") - 0.1875) < 0.002, "goblin scrap sword 18.75 %")
			check(math.abs(share(goblin, "SwordGoblinRusty") - 0.1875) < 0.002, "goblin rusty sword 18.75 %")
			check(math.abs(share(undead, "SwordUndeadGrave") - 0.375) < 0.002, "undead grave sword 37.5 %")
			check(math.abs(share(chest, "SwordOrcSlab") - 6 / 18 / 10) < 0.002, "chest sword 3.33 %")
			check(math.abs(share(chest, "AxeOrcWar") - 2 / 18 / 4) < 0.002, "chest axe 2.78 %")
			check(math.abs(share(chest, "SpearHuman") - 3 / 18 / 8) < 0.002, "chest spear 2.08 %")
			check(math.abs(share(chest, "HammerOrcMaul") - 2 / 18 / 8) < 0.002, "chest hammer 1.39 %")
			check(math.abs(share(chest, "DaggerHuman") - 5 / 18 / 22) < 0.002, "chest dagger 1.26 %")
		end,
	},
	{
		name = "weaponloot validate reports ids, bows, weights and empty pools",
		run = function(s)
			local function problems(rows: any, options: any?): { string }
				return s.loot.validate(rows, s.ranged.isRanged, options)
			end
			local good = table.clone(ROWS)
			table.remove(good) -- the bow
			eq(#problems(good), 0, "baseline")
			check(hasProblem(problems(ROWS), "ranged weapons must not drop: Bow"), "bow row")
			local function with(row: any): any
				local rows = table.clone(good)
				table.insert(rows, row)
				return rows
			end
			-- With a weight in place, only the ranged rule can reject the row; the weight itself is rejected too.
			for _, ranged in ipairs({ "bow", "crossbow" }) do
				local weights = { dagger = 5, spear = 3, hammer = 2, [ranged] = 1 }
				local found = problems(
					with({ id = "R", people = "goblin", weaponType = ranged }),
					{ classWeights = weights }
				)
				check(hasProblem(found, "ranged weapons must not drop: R"), ranged .. " row")
				check(
					hasProblem(found, "class weight for " .. ranged .. " is not allowed"),
					ranged .. " weight"
				)
				eq(#found, 2, ranged .. " problems")
			end
			check(hasProblem(problems(with({ people = "elf", weaponType = "spear" })), "has no id"), "no id")
			check(hasProblem(problems(with(good[1])), "duplicate id: D1"), "duplicate")
			check(
				hasProblem(
					problems(with({ id = "X", people = "elf", weaponType = "whip" })),
					"no class weight for whip"
				),
				"class"
			)
			check(
				hasProblem(
					problems(good, {
						itemExists = function(id: string)
							return id ~= "S1"
						end,
					}),
					"unknown item id: S1"
				),
				"item id"
			)
			for _, bad in ipairs({ -1, 0 / 0, math.huge }) do
				check(
					hasProblem(
						problems(good, { classWeights = { dagger = bad, spear = 3, hammer = 2 } }),
						"finite and non-negative: dagger"
					),
					"weight " .. tostring(bad)
				)
			end
			check(
				hasProblem(
					problems(good, { classWeights = { dagger = 0, spear = 0, hammer = 0 } }),
					"sum of class weights"
				),
				"sum"
			)
			check(hasProblem(problems({}), "empty weapon pool for Goblin (goblin)"), "empty pool")
		end,
	},
	{
		name = "weaponloot wiring: enemy roll uses the server config, spills before sync, sits between loot and kill hook",
		run = function(s)
			local server = s.read(SERVER)
			ordered(server, {
				"if not okLoot then",
				"local okWeapon, weaponErr = pcall(function()",
				"local uChance = if config.Boss",
				"else EnemyRankLoot.scaleChanceRoll(math.random(), lootRank)",
				"local uPick, uPeople = math.random(), math.random()",
				"WeaponLoot.rollEnemyDrop(",
				"config.Template,",
				"weaponDropRows,",
				"uChance,",
				"uPick,",
				"weaponRealmPeople,",
				"uPeople",
				"SurvivorCorePort.addUpTo(killer, weaponId, 1)",
				"SpillRules.remainder(1, weaponPlaced)",
				"queueOrSpill(killer, { [weaponId] = weaponRest }, root.Position, model)",
				"notifyFull(killer)",
				'TelemetryHub.looted(killer, weaponId, "Enemy", 1)',
				"inventories[killer] = SurvivorCorePort.projection(killer)",
				"syncInventory(killer)",
				'notify(killer, "Looted 1x "',
				"if not okWeapon then",
				"TelemetryHub.enemyKilled(",
			})
			eq(select(2, string.gsub(server, "WeaponLoot%.rollEnemyDrop%(", "")), 1, "one weapon roll")
			eq(select(2, string.gsub(server, "ArmorLoot%.rollEnemyDrop%(", "")), 1, "one armor roll")
		end,
	},
	{
		name = "hand tools wiring: only the reconcile makes and destroys Tools; every sync and respawn runs it",
		run = function(s)
			local server = s.read(SERVER)
			ordered(server, {
				"local function syncInventory(player, force)",
				"ensureWeaponInstances(player)",
				"reconcileHandTools(player)",
				"Remotes.SyncInventory:FireClient(player, inv)",
				"make = makeToolInstance,",
				"pcall(HandTools.reconcile, handToolDeps, player)",
				'elseif data.Type == "Tool" then\n\t\twearFromGrid(player, itemId)',
				"equipToolEvent.Event:Connect(function(player)",
				"reconcileHandTools(player)",
				"SurvivorCorePort.setEquipmentMoved(function(p)",
				"syncInventory(p, true)",
				"player.CharacterAdded:Connect(function(character)",
				"reconcileHandTools(player)",
				"hookDeath(player, character)",
			})
			for _, gone in ipairs({ "SpareUnequipped", "equippedIds", "destroyItemTools" }) do
				check(not string.find(server, gone, 1, true), gone)
			end
			-- Loot stays in the grid: no pickup path wears anything.
			eq(select(2, string.gsub(server, "SurvivorCorePort%.equipArrived%(", "")), 1, "starters only")
			local grid = s.read("src/client/EldoriaInventoryGrid.luau")
			check(not string.find(grid, "onEquipTool", 1, true), "the grid cannot draw")
		end,
	},
	{
		name = "weaponloot wiring: one chest weapon group of weight 14 on 166 (placeholder), resolved before the bridge; no bow in loot",
		run = function(s)
			local chests = s.read(CHESTS)
			local first = string.find(chests, "local LOOT_TABLE = {", 1, true)
			local last = string.find(chests, "\n}\n", first :: number, true)
			local block = string.sub(chests, first :: number, last :: number)
			local total, entries = 0, 0
			for weight in string.gmatch(block, "{ [^\n]-, %d+, %d+, (%d+) }") do
				total += tonumber(weight) :: number
				entries += 1
			end
			eq(entries, 13, "table entries")
			eq(total, 166, "total weight")
			eq(select(2, string.gsub(block, "{ WEAPON_GROUP, 1, 1, 14 }", "")), 1, "one weapon entry")
			ordered(chests, {
				"if entry[1] == WEAPON_GROUP then",
				"WeaponLoot.rollChestWeapon(WeaponDefs.rows, math.random(), realmPeople)",
				"return weaponId, 1",
				"return entry[1], math.random(entry[2], entry[3])",
				"local itemId, count = rollLoot()",
			})
			check(
				string.find(
					s.read(SERVER),
					"WeaponLoot.validate(WeaponDefs.rows, RangedWeapon.isRanged, {",
					1,
					true
				),
				"the server validates with the shared ranged rule"
			)
			for _, needle in ipairs({ "Shortbow", "Crossbow", '"Arrow', "WarArrow", "FireArrow" }) do
				check(not string.find(chests, needle, 1, true), needle .. " in chest loot")
			end
			local module = s.read("src/server/WeaponLoot.luau")
			for _, needle in ipairs({ "require(", "game:", "Instance.new", "math.random", "Shortbow" }) do
				check(not string.find(module, needle, 1, true), "WeaponLoot must not contain " .. needle)
			end
		end,
	},
	{
		name = "weaponloot every row with a meshId is dropped by an enemy and by chests",
		run = function(s)
			local N = 4000
			local enemy: { [string]: boolean }, chest: { [string]: boolean } = {}, {}
			for i = 0, N - 1 do
				local u = (i + 0.5) / N
				for template in pairs(s.loot.TEMPLATE_PEOPLE) do
					enemy[s.loot.rollEnemyDrop(template, s.defs.rows, 0, u)] = true
					-- Human weapons come only from the extra people band (Bandit).
					enemy[s.loot.rollEnemyDrop(template, s.defs.rows, 0, u, nil, 0)] = true
				end
				chest[s.loot.rollChestWeapon(s.defs.rows, u)] = true
			end
			local meshed = 0
			for _, row in ipairs(s.defs.rows) do
				if row.meshId then
					meshed += 1
					check(enemy[row.id], "no enemy drops " .. row.id)
					check(chest[row.id], "no chest gives " .. row.id)
					check(s.items.Get(row.id) ~= nil, "no item " .. row.id)
				end
			end
			eq(meshed, 52, "rows with an uploaded mesh")
		end,
	},
	{
		name = "weaponloot every row with a meshId gets its code mesh after preload",
		run = function(s)
			-- The merge of EldoriaServer: CodeWeaponMeshes plus one entry per meshed row.
			local data = table.clone(s.meshes)
			local sizes: { [string]: any } = {}
			for _, entry in pairs(s.meshes) do
				sizes[entry.meshId] = entry.expectedMeshSize
			end
			for _, row in ipairs(s.defs.rows) do
				local entry = s.defs.codeMeshEntry(row)
				if entry and data[row.id] == nil then
					data[row.id] = entry
					sizes[entry.meshId] = entry.expectedMeshSize
				end
			end
			local visual = s.visual.new({
				data = data,
				createMeshPart = function(meshId: string)
					local size = sizes[meshId]
					local part: any = { MeshSize = { X = size.x, Y = size.y, Z = size.z } }
					function part:Destroy() end
					function part:Clone()
						return { meshId = meshId }
					end
					return part
				end,
				spawn = function(fn: () -> ())
					fn()
				end,
				delay = function() end,
				timeoutSeconds = 15,
			})
			visual.preload()
			for _, row in ipairs(s.defs.rows) do
				local mesh, entry = visual.get(row.id)
				if row.meshId then
					check(mesh ~= nil, "no code mesh for " .. row.id)
					eq(mesh.meshId, row.meshId, row.id)
					eq(entry.weaponType, row.weaponType, row.id)
				else
					eq(mesh, nil, row.id .. " has no uploaded mesh")
				end
			end
			ordered(s.read(SERVER), {
				"for _, row in ipairs(WeaponDefs.rows) do\n\tlocal meshEntry = WeaponDefs.codeMeshEntry(row)",
				"codeWeaponData[row.id] = meshEntry",
				"CodeWeapons.preload()",
				"CodeWeapons.get(itemId)",
			})
		end,
	},
}

return cases
