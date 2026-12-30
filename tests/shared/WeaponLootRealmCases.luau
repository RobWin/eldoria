--!strict
-- Tests for the realm flavour of src/server/WeaponLoot.luau: which people a drop belongs to, and which of the real
-- rows each POOL can give. Whether a realm really has a given enemy depends on its Studio camps and is not tested.
-- subject = { loot, ranged (RangedWeapon), defs (WeaponDefs), items (ItemData), places (PlaceConfig), read }.
type Case = { name: string, run: (any) -> () }
type Set = { [string]: boolean }

local OLD = { "Goblin", "Bandit", "Skeleton", "Kobold" }
local TEMPLATES = {
	"Goblin",
	"Bandit",
	"Skeleton",
	"Kobold",
	"OrcRaider",
	"DwarfOutlaw",
	"ElfRogue",
	"Zombie",
	"SkeletonArcher",
	"OrcShaman",
	"ShadowCultist",
	"Necromancer",
	"AxeKnight",
}
local REALM_PEOPLES = { "human", "elf", "dwarf", "orc" }
local N = 4000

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

local function near(actual: number, expected: number, tolerance: number, message: string)
	if math.abs(actual - expected) > tolerance then
		error(string.format("%s: expected %.5f, got %.5f", message, expected, actual), 2)
	end
end

local function count(set: Set): number
	local n = 0
	for _ in pairs(set) do
		n += 1
	end
	return n
end

-- Shares by class and by people, and the reached ids, of a roll over an even sweep of u.
local function sweep(s: any, roll: (number) -> string?): (any, any, Set)
	local class: { [string]: number }, people: { [string]: number }, seen: Set = {}, {}, {}
	for i = 0, N - 1 do
		local id = roll((i + 0.5) / N)
		check(id ~= nil, "a roll gave nothing")
		local row = s.defs.byId[id]
		class[row.weaponType] = (class[row.weaponType] or 0) + 1 / N
		people[row.people] = (people[row.people] or 0) + 1 / N
		seen[id :: string] = true
	end
	return class, people, seen
end

-- People of the drop for one uPeople; uPick 0.5 is any row of that pool.
local function peopleAt(s: any, template: string, realm: any, uPeople: any): string
	local id = s.loot.rollEnemyDrop(template, s.defs.rows, 0, 0.5, realm, uPeople)
	check(id ~= nil, template .. " dropped nothing")
	return s.defs.byId[id].people
end

-- Every id the enemies can drop with this realm people (nil = no realm).
local function enemyReach(s: any, realm: any, into: Set, templates: { string })
	for _, template in ipairs(templates) do
		for _, uPeople in ipairs({ 0, 0.2, 0.5, 0.9 }) do -- one point in every band, with and without a realm
			for i = 0, 499 do
				local id = s.loot.rollEnemyDrop(template, s.defs.rows, 0, (i + 0.5) / 500, realm, uPeople)
				into[id] = true
			end
		end
	end
end

local function hasProblem(problems: { string }, needle: string): boolean
	return string.find(table.concat(problems, "\n"), needle, 1, true) ~= nil
end

local cases: { Case } = {
	{
		name = "weaponloot realm chest: class shares stay 5/3/2/6/2 of 18, every one of the 52 rows is in the pool",
		run = function(s)
			eq(#s.defs.rows, 52, "rows")
			local weights: { [string]: number } = { dagger = 5, spear = 3, hammer = 2, sword = 6, axe = 2 }
			for _, realm in ipairs({ "none", "human", "elf", "dwarf", "orc" }) do
				local class, _, seen = sweep(s, function(u)
					return s.loot.rollChestWeapon(s.defs.rows, u, if realm == "none" then nil else realm)
				end)
				for name, weight in pairs(weights) do
					near(class[name], weight / 18, 0.002, realm .. " " .. name)
				end
				for _, row in ipairs(s.defs.rows) do -- axes included
					check(seen[row.id], realm .. " chest cannot give " .. row.id)
				end
			end
		end,
	},
	{
		name = "weaponloot realm chest: own-people share at boost 4 follows from the rows",
		run = function(s)
			eq(s.loot.REALM_CHEST_BOOST, 4, "boost")
			local expected = { human = 0.5044, dwarf = 0.4733, orc = 0.4000, elf = 0.3752 }
			for _, realm in ipairs(REALM_PEOPLES) do
				local own: { [string]: number }, all: { [string]: number } = {}, {}
				for _, row in ipairs(s.defs.rows) do
					local class = row.weaponType
					all[class] = (all[class] or 0) + 1
					if row.people == realm then
						own[class] = (own[class] or 0) + 1
					end
				end
				local share = 0
				for class, weight in pairs(s.loot.CLASS_WEIGHTS) do
					local n = own[class] or 0
					share += weight / 18 * 4 * n / (all[class] + 3 * n)
				end
				near(share, (expected :: any)[realm], 0.00006, realm .. " computed share")
				local _, people = sweep(s, function(u)
					return s.loot.rollChestWeapon(s.defs.rows, u, realm)
				end)
				near(people[realm], share, 0.002, realm .. " rolled share")
			end
		end,
	},
	{
		name = "weaponloot realm chest: an unknown realm people changes nothing",
		run = function(s)
			for i = 0, 999 do
				local u = i / 1000
				local plain = s.loot.rollChestWeapon(s.defs.rows, u)
				for _, realm in ipairs({ "goblin", "Humans", "" }) do
					eq(s.loot.rollChestWeapon(s.defs.rows, u, realm), plain, realm)
				end
				eq(s.loot.rollChestWeapon(s.defs.rows, u, 4 :: any), plain, "number")
			end
		end,
	},
	{
		name = "weaponloot enemy pools: class shares of the classes a people has (goblin, undead 16; bandit 10)",
		run = function(s)
			local sums = { goblin = 16, undead = 16, bandit = 10, human = 18, elf = 16, dwarf = 18, orc = 18 }
			local function verify(template: string, realm: any, uPeople: any, people: string)
				local class, peoples = sweep(s, function(u)
					return s.loot.rollEnemyDrop(template, s.defs.rows, 0, u, realm, uPeople)
				end)
				near(peoples[people] or 0, 1, 1e-6, template .. " only gives " .. people)
				local sum = 0
				for name, share in pairs(class) do
					sum += s.loot.CLASS_WEIGHTS[name]
					near(share, s.loot.CLASS_WEIGHTS[name] / sums[people], 0.002, people .. " " .. name)
				end
				eq(sum, sums[people], people .. " class sum")
			end
			verify("Goblin", nil, nil, "goblin")
			verify("Skeleton", nil, nil, "undead")
			verify("Bandit", nil, nil, "bandit")
			verify("OrcRaider", nil, nil, "orc")
			verify("DwarfOutlaw", nil, nil, "dwarf")
			verify("ElfRogue", nil, nil, "elf")
			for _, realm in ipairs(REALM_PEOPLES) do
				verify("Goblin", realm, 0, realm)
			end
		end,
	},
	{
		name = "weaponloot enemy bands: realm people, then the bandit extra, then the template, with exact edges",
		run = function(s)
			eq(s.loot.REALM_ENEMY_SHARE, 0.35, "realm share")
			local extras = 0
			for template, extra in pairs(s.loot.TEMPLATE_EXTRA_PEOPLE) do
				extras += 1
				eq(template, "Bandit", "extra template")
				eq(extra.people, "human", "extra people")
				eq(extra.share, 0.4, "extra share")
			end
			eq(extras, 1, "one extra")
			local own = {
				Goblin = "goblin",
				Kobold = "goblin",
				Skeleton = "undead",
				Bandit = "bandit",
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
			for _, template in ipairs(TEMPLATES) do
				local people = (own :: any)[template]
				for _, realm in ipairs(REALM_PEOPLES) do
					local label = template .. " in " .. realm
					local middle = if template == "Bandit" then "human" else people
					eq(peopleAt(s, template, realm, 0), realm, label .. " 0")
					eq(peopleAt(s, template, realm, 0.3499), realm, label .. " 0.3499")
					eq(peopleAt(s, template, realm, 0.35), middle, label .. " 0.35")
					eq(peopleAt(s, template, realm, 0.7499), middle, label .. " 0.7499")
					eq(peopleAt(s, template, realm, 0.75), people, label .. " 0.75")
					eq(peopleAt(s, template, realm, 0.9999), people, label .. " 0.9999")
				end
				local low = if template == "Bandit" then "human" else people
				eq(peopleAt(s, template, nil, 0), low, template .. " 0")
				eq(peopleAt(s, template, nil, 0.3999), low, template .. " 0.3999")
				eq(peopleAt(s, template, nil, 0.4), people, template .. " 0.4")
				eq(peopleAt(s, template, "goblin", 0), low, template .. ": goblin is no realm people")
			end
		end,
	},
	{
		name = "weaponloot bandit mix: 75 % human in the human realm, 35/40/25 elsewhere, 40/60 without a realm",
		run = function(s)
			local function mix(realm: any): any
				local _, people = sweep(s, function(u)
					return s.loot.rollEnemyDrop("Bandit", s.defs.rows, 0, 0.5, realm, u)
				end)
				return people
			end
			near(mix("human").human, 0.75, 0.002, "human realm")
			near(mix("human").bandit, 0.25, 0.002, "human realm bandit")
			for _, realm in ipairs({ "elf", "dwarf", "orc" }) do
				local people = mix(realm)
				near(people[realm], 0.35, 0.002, realm .. " local")
				near(people.human, 0.4, 0.002, realm .. " human")
				near(people.bandit, 0.25, 0.002, realm .. " bandit")
			end
			near(mix(nil).human, 0.4, 0.002, "no realm human")
			near(mix(nil).bandit, 0.6, 0.002, "no realm bandit")
		end,
	},
	{
		name = "weaponloot fallback: unusable uPeople or an empty alternative pool gives the template people",
		run = function(s)
			for _, bad in ipairs({ 0 / 0, math.huge, -math.huge, -1, "0", false } :: { any }) do
				eq(peopleAt(s, "Bandit", "elf", bad), "bandit", "uPeople " .. tostring(bad))
			end
			eq(peopleAt(s, "Bandit", "elf", nil), "bandit", "uPeople nil")
			local rows = {
				{ id = "G", people = "goblin", weaponType = "dagger" },
				{ id = "B", people = "bandit", weaponType = "dagger" },
				{ id = "U", people = "undead", weaponType = "dagger" },
				{ id = "ElfBow", people = "elf", weaponType = "bow" }, -- a ranged row is no pool
			}
			local expected = { Goblin = "G", Kobold = "G", Bandit = "B", Skeleton = "U" }
			for template, id in pairs(expected) do
				for _, realm in ipairs(REALM_PEOPLES) do
					for i = 0, 19 do
						-- uChance 0 is the boss roll: it always drops.
						eq(s.loot.rollEnemyDrop(template, rows, 0, i / 20, realm, i / 20), id, template)
					end
				end
			end
		end,
	},
	{
		name = "weaponloot chance gate: 6 % for every realm and band, a boss roll always drops, other templates never",
		run = function(s)
			local rows = s.defs.rows
			for _, realm in ipairs({ false, "human", "elf", "dwarf", "orc" } :: { any }) do
				local people = realm or nil
				for i = 0, 99 do
					local u = i / 100
					for _, template in ipairs(TEMPLATES) do
						check(s.loot.rollEnemyDrop(template, rows, 0, 1 - u, people, u) ~= nil, "boss")
						check(s.loot.rollEnemyDrop(template, rows, 0.0599, u, people, u) ~= nil, "inside")
						eq(s.loot.rollEnemyDrop(template, rows, 0.06, u, people, u), nil, "exclusive")
					end
					eq(s.loot.rollEnemyDrop("Wolf", rows, 0, u, people, u), nil, "wolf")
				end
				eq(s.loot.rollEnemyDrop("Goblin", rows, 0 / 0, 0, people, 0), nil, "nan chance")
				eq(s.loot.rollEnemyDrop("Goblin", rows, 0, 0 / 0, people, 0), nil, "nan pick")
			end
		end,
	},
	{
		name = "weaponloot enemy-only reach of the old enemies: all 52 rows over no realm and four realms, 24 only in a realm",
		run = function(s)
			local plain: Set, all: Set = {}, {}
			enemyReach(s, nil, plain, OLD)
			for id in pairs(plain) do
				-- Enemies outside the realms never give these; chests without a realm still give every row.
				local people = s.defs.byId[id].people
				check(people ~= "elf" and people ~= "dwarf" and people ~= "orc", "no realm: " .. id)
				all[id] = true
			end
			eq(count(plain), 28, "goblin 7, bandit 6, undead 4, human 11")
			local perRealm = { human = 28, elf = 35, dwarf = 37, orc = 36 }
			for _, realm in ipairs(REALM_PEOPLES) do
				local seen: Set = {}
				enemyReach(s, realm, seen, OLD)
				eq(count(seen), (perRealm :: any)[realm], realm .. " realm enemies")
				for id in pairs(seen) do
					all[id] = true
				end
			end
			for _, row in ipairs(s.defs.rows) do
				check(all[row.id], "no enemy pool gives " .. row.id)
			end
			eq(count(all), 52, "enemy union")

			local realmOnly = {
				elf = "DaggerElf DaggerElfStiletto DaggerElfThorn HammerElfOakmace SpearElf SwordElfLeafBlade "
					.. "SwordElfShort",
				dwarf = "AxeDwarfBearded DaggerDwarf DaggerDwarfChisel DaggerDwarfMining HammerDwarfGreathammer "
					.. "SpearDwarf SpearHalberd SwordDwarfBroad SwordDwarfShort",
				orc = "AxeOrcCleaver AxeOrcWar DaggerOrc DaggerOrcBone DaggerTusk HammerOrcMaul SpearOrc "
					.. "SwordOrcSlab",
			}
			local named = 0
			for people, ids in pairs(realmOnly) do
				for id in string.gmatch(ids, "%S+") do
					named += 1
					eq(s.defs.byId[id].people, people, id)
					check(all[id] and not plain[id], id .. " only from realm enemies")
				end
			end
			eq(named, 52 - count(plain), "every realm-only row is named")
		end,
	},
	{
		name = "weaponloot enemy-only reach with the figures: elf, dwarf and orc rows drop outside their realm",
		run = function(s)
			local plain: Set = {}
			enemyReach(s, nil, plain, TEMPLATES)
			eq(count(plain), 52, "every figure enemy, no realm")
			-- The figures RealmEnemies mixes into the default camps of each realm.
			local mixes = {
				human = { "OrcRaider", "ElfRogue" },
				elf = { "OrcRaider" },
				dwarf = { "OrcRaider" },
				orc = { "DwarfOutlaw", "ElfRogue" },
			}
			local expected = { human = 43, elf = 43, dwarf = 45, orc = 52 }
			for _, realm in ipairs(REALM_PEOPLES) do
				local templates = table.clone(OLD)
				for _, template in ipairs((mixes :: any)[realm]) do
					table.insert(templates, template)
				end
				local seen: Set = {}
				enemyReach(s, realm, seen, templates)
				eq(count(seen), (expected :: any)[realm], realm .. " default camps")
			end
		end,
	},
	{
		name = "weaponloot ranged rows stay out of every realm pool",
		run = function(s)
			local rows = table.clone(s.defs.rows)
			for _, people in ipairs({ "human", "elf", "dwarf", "orc", "goblin", "bandit", "undead" }) do
				table.insert(rows, { id = "Bow", people = people, weaponType = "bow" })
				table.insert(rows, { id = "Bow", people = people, weaponType = "crossbow" })
			end
			for _, realm in ipairs(REALM_PEOPLES) do
				for i = 0, 499 do
					local u = i / 499
					check(s.loot.rollChestWeapon(rows, u, realm) ~= "Bow", "chest bow")
					for _, template in ipairs(TEMPLATES) do
						for _, uPeople in ipairs({ 0, 0.5, 0.9 }) do
							local id = s.loot.rollEnemyDrop(template, rows, 0, u, realm, uPeople)
							check(id ~= "Bow", "enemy bow")
						end
					end
				end
			end
		end,
	},
	{
		name = "weaponloot validate: realm boost, shares and pools",
		run = function(s)
			local loot = s.loot
			local function problems(rows: any, options: any?): { string }
				return loot.validate(rows, s.ranged.isRanged, options)
			end
			eq(#problems(s.defs.rows, { realmPools = true }), 0, "real rows")
			local function without(people: string): any
				local rows = {}
				for _, row in ipairs(s.defs.rows) do
					if row.people ~= people then
						table.insert(rows, row)
					end
				end
				return rows
			end
			local elfless = problems(without("elf"))
			check(
				#elfless == 1 and hasProblem(elfless, "empty weapon pool for ElfRogue (elf)"),
				"realm pools are optional for fixtures, the pool of a figure is not"
			)
			check(
				hasProblem(problems(without("elf"), { realmPools = true }), "for the realm people elf"),
				"elf"
			)
			check(
				hasProblem(problems(without("human")), "empty extra weapon pool for Bandit (human)"),
				"extra"
			)

			-- Runs validate with one table field replaced, and always puts it back.
			local function with(key: string, value: any, needle: string)
				local before = loot[key]
				loot[key] = value
				local ok, found = pcall(problems, s.defs.rows)
				loot[key] = before
				check(ok and hasProblem(found, needle), key .. " " .. tostring(value) .. ": " .. needle)
			end
			for _, bad in ipairs({ 0, -1, 0 / 0, math.huge, "4" } :: { any }) do
				with("REALM_CHEST_BOOST", bad, "realm chest boost")
			end
			for _, bad in ipairs({ -0.1, 1.1, 0 / 0, "x" } :: { any }) do
				with("REALM_ENEMY_SHARE", bad, "realm enemy share")
				with(
					"TEMPLATE_EXTRA_PEOPLE",
					{ Bandit = { people = "human", share = bad } },
					"extra people share"
				)
			end
			with("REALM_ENEMY_SHARE", 0.7, "shares exceed 1: Bandit")
			with(
				"TEMPLATE_EXTRA_PEOPLE",
				{ Wolf = { people = "human", share = 0.1 } },
				"without weapons: Wolf"
			)
			eq(#problems(s.defs.rows, { realmPools = true }), 0, "restored")
		end,
	},
	{
		name = "weaponloot realm wiring: PlaceConfig names the people of the realm rows, both call sites pass it on",
		run = function(s)
			local places = s.places
			local expected = { Humans = "human", Elves = "elf", Dwarves = "dwarf", Orcs = "orc" }
			local n = 0
			for realm, placeId in pairs(places.REALMS) do
				local people = places.weaponPeopleOf(placeId)
				eq(people, (expected :: any)[realm], realm)
				if realm ~= "four" then -- the combined place has no single people
					n += 1
					check(s.loot.REALM_PEOPLE[people], realm .. " is a realm people of WeaponLoot")
				end
				eq(places.weaponPeopleOf(tostring(placeId)), nil, "a string is not a place id")
			end
			eq(n, 4, "realms")
			eq(count(s.loot.REALM_PEOPLE), 4, "realm peoples")
			eq(places.weaponPeopleOf(places.HUB_PLACE_ID), nil, "hub")
			eq(places.weaponPeopleOf(0), nil, "unsaved file")
			eq(places.weaponPeopleOf(nil), nil, "nil")

			local server = s.read("src/server/EldoriaServer.server.luau")
			local chests = s.read("src/server/EldoriaLootChests.server.luau")
			local source = "require(ReplicatedStorage.Eldoria.PlaceConfig).weaponPeopleOf(game.PlaceId)"
			check(string.find(server, "local weaponRealmPeople = " .. source, 1, true), "server people")
			check(string.find(server, "realmPools = true,", 1, true), "server validates the realm pools")
			check(
				string.find(server, "uPick,%s+weaponRealmPeople,%s+uPeople%s+%)"),
				"the enemy roll gets the realm people and its own random number"
			)
			local at = string.find(chests, "local realmPeople = " .. source, 1, true)
			local rollAt = string.find(chests, "local function rollLoot()", 1, true)
			check(at and rollAt and at < rollAt, "rollLoot closes over the realm people")
			check(
				string.find(chests, "rollChestWeapon(WeaponDefs.rows, math.random(), realmPeople)", 1, true),
				"the chest roll gets the realm people"
			)
		end,
	},
}

return cases
