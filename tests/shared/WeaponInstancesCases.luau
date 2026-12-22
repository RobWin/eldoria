--!strict
-- Tests for src/server/WeaponInstances.luau (session-only weapon instances), the damage hook in the REAL vendor
-- Combat.luau (fake environment) and source pins of the server wiring. Fake ids and salts; Lune only, no Studio.
-- subject = { instances, rules (ItemRules), defs (WeaponDefs), items (ItemData), newCombat, Vector3, read, listAll }.
type Case = { name: string, run: (any) -> () }

local SERVER = "src/server/EldoriaServer.server.luau"
local PORT = "src/server/EldoriaSurvivorCorePort.luau"
local MODULE = "src/server/WeaponInstances.luau"
local SALT = 987654321012
local USER = 4242
local DAGGER = "DaggerBanditBoot"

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

local function ordered(text: string, needles: { string })
	local at = 1
	for _, needle in ipairs(needles) do
		local found = string.find(text, needle, at, true)
		check(found, "missing or out of order: " .. needle)
		at = (found :: number) + #needle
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

local function deepEqual(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for key, value in pairs(a) do
		if not deepEqual(value, b[key]) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end
	return true
end

local function newApi(s: any): any
	local api, problems = s.instances.new({ itemRules = s.rules, rows = s.defs.rows })
	check(api, "api: " .. table.concat(problems, "; "))
	return api
end

local function newStore(s: any, api: any): any
	return api.newStore(SALT, s.items.Get)
end

local function derive(s: any, api: any, itemId: string, k: number): any
	local record, code = api.deriveRecord(s.defs.byId[itemId], s.items.Get(itemId), SALT, USER, k)
	check(record, itemId .. ": " .. tostring(code))
	return record
end

-- A valid record with a chosen rarity and roll.
local function custom(s: any, itemId: string, rarity: string, damageRoll: number, k: number): any
	return {
		uid = "wi-" .. USER .. "-" .. itemId .. "-" .. k,
		itemId = itemId,
		rarity = rarity,
		damageRoll = damageRoll,
		condition = (s.rules.newCondition(rarity, s.defs.byId[itemId].baseDurability)),
		rev = 1,
		schemaVersion = 1,
	}
end

-- One swing of a living player at an adjacent mob with the real Combat.luau; returns the damage the mob took.
local function swing(s: any, resolver: any, seen: { any }?): any
	local V3 = s.Vector3
	local def =
		{ id = DAGGER, weaponKind = "melee", weaponDamage = 13, weaponRange = 9, weaponCooldown = 0.6 }
	local rec = s.newCombat({ [DAGGER] = def })
	rec.module.start({ bow = false })
	if resolver ~= nil then
		rec.module.setWeaponResolver(resolver)
	end
	local function model(position: any, tool: any): any
		local hum = { Health = 100 }
		local root = { Position = position }
		return {
			PrimaryPart = root,
			FindFirstChildOfClass = function(_: any, class: string): any
				return if class == "Humanoid" then hum elseif class == "Tool" then tool else nil
			end,
			FindFirstChild = function(_: any, name: string): any
				return if name == "HumanoidRootPart" then root else nil
			end,
		}
	end
	local tool = {
		Name = "Some tool",
		GetAttribute = function(_: any, key: string): any
			return if key == "_ItemId" then DAGGER else nil
		end,
	}
	local player = { Name = "Tester", Character = model(V3.new(0, 3, 0), tool) }
	rec.mobs = { model(V3.new(0, 3, -4), nil) }
	rec.handlers.CombatSwing[1](player)
	eq(#rec.damaged, 1, "one hit")
	-- The cooldown is untouched by the resolver: a second swing at the same instant is dropped.
	rec.handlers.CombatSwing[1](player)
	eq(#rec.damaged, 1, "cooldown")
	if seen then
		table.insert(seen, { player = player, tool = tool, def = def })
	end
	return rec.damaged[1].damage
end

local cases: { Case } = {
	{
		name = "weapon instances: with the fixed salt another server gives the same held weapons the same rolls",
		run = function(s)
			local api = newApi(s)
			local here = api.newStore(s.instances.SALT, s.items.Get)
			local there = api.newStore(s.instances.SALT, s.items.Get)
			here.ensureForOwned("realm", USER, DAGGER, 1)
			here.ensureForOwned("realm", USER, DAGGER, 3) -- looted one by one
			there.ensureForOwned("hub", USER, DAGGER, 3) -- arrived together
			check(#here.recordsFor("realm", DAGGER) == 3, "three records")
			check(deepEqual(here.recordsFor("realm", DAGGER), there.recordsFor("hub", DAGGER)), "same rolls")
		end,
	},
	{
		name = "weapon instances weights: the ordinary table is valid, mutations are rejected and never reach the roller",
		run = function(s)
			local W = s.instances
			check(deepEqual(W.ORDINARY_RARITY_WEIGHTS, { 60, 25, 11, 3.5, 0 }), "table")
			eq(#W.validateWeights(W.ORDINARY_RARITY_WEIGHTS), 0, "ordinary table")
			local bad: { { weights: any, needle: string } } = {
				{ weights = { 60, 25, 11, 3.5, 0.5 }, needle = "Legendary weight must be 0" },
				{ weights = { 60, 25, 11, 3.5 }, needle = "exactly five" },
				{ weights = { 60, 25, 11, 3.5, 0, 0 }, needle = "exactly five" },
				{ weights = { 60, 25, 11, 3.5, 0, extra = 1 }, needle = "exactly five" },
				{ weights = { 60, -1, 11, 3.5, 0 }, needle = "weight 2" },
				{ weights = { 0 / 0, 25, 11, 3.5, 0 }, needle = "weight 1" },
				{ weights = { math.huge, 25, 11, 3.5, 0 }, needle = "weight 1" },
				{ weights = { "60" :: any, 25, 11, 3.5, 0 }, needle = "weight 1" },
				{ weights = { 0, 0, 0, 0, 0 }, needle = "sum" },
				{ weights = "60", needle = "must be a table" },
			}
			local spy = table.clone(s.rules)
			local calls = 0
			spy.rollRarity = function()
				calls += 1
				return "Common"
			end
			for _, entry in ipairs(bad) do
				check(hasProblem(W.validateWeights(entry.weights), entry.needle), entry.needle)
				local api, problems = W.new({ itemRules = spy, rows = s.defs.rows, weights = entry.weights })
				eq(api, nil, "fails closed: " .. entry.needle)
				check(#problems > 0, "problems reported")
			end
			eq(calls, 0, "roller calls")
			-- A table changed after the check cannot smuggle Legendary in.
			local mutable = { 0, 0, 0, 1, 0 }
			local api = W.new({ itemRules = s.rules, rows = s.defs.rows, weights = mutable })
			mutable[5] = 1000
			eq(api.rollRarity(0.9999), "Epic", "weights are copied")
		end,
	},
	{
		name = "weapon instances rarity: no Legendary over a u sweep; a misbehaving roller is rerolled once, then Epic",
		run = function(s)
			local api = newApi(s)
			local seen: { [string]: boolean } = {}
			for i = 0, 9999 do
				seen[api.rollRarity(i / 10000)] = true
			end
			check(seen.Common and seen.Uncommon and seen.Rare and seen.Epic, "all ordinary tiers")
			check(not seen.Legendary, "no Legendary")
			eq(api.rollRarity(0), "Common", "u 0")
			eq(api.rollRarity(0.9999), "Epic", "u 0.9999")
			eq(api.rollRarity(0 / 0), "Common", "u nan")

			local function stubbed(results: { string }): (any, { number })
				local rules = table.clone(s.rules)
				local us: { number } = {}
				rules.rollRarity = function(u: number)
					table.insert(us, u)
					return results[#us]
				end
				return s.instances.new({ itemRules = rules, rows = s.defs.rows }), us
			end
			local once, usOnce = stubbed({ "Legendary", "Rare" })
			eq(once.rollRarity(0.3), "Rare", "reroll result")
			eq(#usOnce, 2, "one reroll")
			check(usOnce[2] ~= usOnce[1] and usOnce[2] >= 0 and usOnce[2] < 1, "derived u")
			local twice, usTwice = stubbed({ "Legendary", "Legendary" })
			eq(twice.rollRarity(0.3), "Epic", "then Epic")
			eq(#usTwice, 2, "never a third roll")
		end,
	},
	{
		name = "weapon instances generator: golden, in [0, 1), sensitive to every input, roughly the weight shares",
		run = function(s)
			local unit = s.instances.unit
			eq(unit(SALT, USER, DAGGER, 1, 1), unit(SALT, USER, DAGGER, 1, 1), "deterministic")
			eq(string.format("%.10f", unit(SALT, USER, DAGGER, 1, 1)), "0.4839529549", "golden a")
			eq(string.format("%.10f", unit(2 ^ 53 - 1, -1, "SpearHuman", 64, 2)), "0.0135261768", "golden b")
			local base = unit(SALT, USER, DAGGER, 1, 1)
			check(base ~= unit(SALT + 1, USER, DAGGER, 1, 1), "salt low bits")
			check(base ~= unit(SALT + 2 ^ 40, USER, DAGGER, 1, 1), "salt high bits")
			check(base ~= unit(SALT, USER + 1, DAGGER, 1, 1), "user")
			check(base ~= unit(SALT, USER, "SpearHuman", 1, 1), "item")
			check(base ~= unit(SALT, USER, DAGGER, 2, 1), "k")
			check(base ~= unit(SALT, USER, DAGGER, 1, 2), "stream")

			local api = newApi(s)
			local N = 20000
			local counts: { [string]: number } = {}
			local buckets = table.create(10, 0)
			for user = 1, N do
				local u = unit(SALT, user, DAGGER, 1, 1)
				check(u >= 0 and u < 1, "u range")
				buckets[math.floor(u * 10) + 1] += 1
				local rarity = api.rollRarity(u)
				counts[rarity] = (counts[rarity] or 0) + 1
			end
			for i, n in ipairs(buckets) do
				check(math.abs(n / N - 0.1) < 0.015, "bucket " .. i .. ": " .. n)
			end
			for name, weight in
				pairs({ Common = 60, Uncommon = 25, Rare = 11, Epic = 3.5 } :: { [string]: number })
			do
				check(math.abs((counts[name] or 0) / N - weight / 99.5) < 0.015, name .. " share")
			end
		end,
	},
	{
		name = "weapon instances: all 52 rows derive valid records; rolls stay in range and reach both ends",
		run = function(s)
			local api = newApi(s)
			eq(#s.defs.rows, 52, "rows")
			for _, row in ipairs(s.defs.rows) do
				local def = s.items.Get(row.id)
				local low, high = math.floor(0.85 * def.Damage + 0.5), math.floor(1.15 * def.Damage + 0.5)
				local gotLow, gotHigh = s.instances.rollRange(def.Damage)
				eq(gotLow, low, row.id .. " low")
				eq(gotHigh, high, row.id .. " high")
				local min, max = math.huge, -math.huge
				for k = 1, 200 do
					local record = derive(s, api, row.id, k)
					local ok, errors = api.validate(record, def)
					check(ok, row.id .. ": " .. table.concat(errors, "; "))
					check(record.damageRoll % 1 == 0, "integer roll")
					min, max = math.min(min, record.damageRoll), math.max(max, record.damageRoll)
					check(record.rarity ~= "Legendary", "no Legendary")
					eq(record.condition.durability, record.condition.maxDurability, "new condition")
				end
				eq(min, low, row.id .. " reaches the low end")
				eq(max, high, row.id .. " reaches the high end")
			end
			local row, def = s.defs.byId[DAGGER], s.items.Get(DAGGER)
			for _, k in ipairs({ 0, -1, 1.5, 0 / 0, math.huge }) do
				eq(api.deriveRecord(row, def, SALT, USER, k), nil, "bad k " .. tostring(k))
			end
			eq(api.deriveRecord(row, { Damage = 0 }, SALT, USER, 1), nil, "bad damage")
			eq(api.deriveRecord({ id = "IronSword" }, def, SALT, USER, 1), nil, "legacy tool")
			check(api.deriveRecord(row, def, SALT, -1, 1), "negative Studio test user")
		end,
	},
	{
		name = "weapon instances determinism: same inputs give the same record, the uid never shows the salt",
		run = function(s)
			local a, b = derive(s, newApi(s), DAGGER, 3), derive(s, newApi(s), DAGGER, 3)
			check(a ~= b and deepEqual(a, b), "equal but separate records")
			eq(a.uid, "wi-4242-" .. DAGGER .. "-3", "uid")
			local api = newApi(s)
			local other = api.deriveRecord(s.defs.byId[DAGGER], s.items.Get(DAGGER), SALT + 1, USER, 3)
			eq(other.uid, a.uid, "the salt is not part of the uid")
			local changed = false
			for k = 1, 10 do
				local x = derive(s, api, DAGGER, k)
				local y = api.deriveRecord(s.defs.byId[DAGGER], s.items.Get(DAGGER), SALT + 1, USER, k)
				changed = changed or x.rarity ~= y.rarity or x.damageRoll ~= y.damageRoll
			end
			check(changed, "another session salt gives other rolls")
		end,
	},
	{
		name = "weapon instances resolve: rarity scaling, wear through applyWear, broken x0.5, invalid gives nil",
		run = function(s)
			local api = newApi(s)
			local def = s.items.Get(DAGGER)
			local roll = def.Damage
			for rarity, mult in pairs({ Common = 1, Uncommon = 1.15, Rare = 1.35, Epic = 1.6 }) do
				local resolved = api.resolve(custom(s, DAGGER, rarity, roll, 1), def)
				eq(resolved.damage, math.floor(roll * mult + 0.5), rarity)
				eq(resolved.rarity, rarity, "rarity")
				eq(resolved.broken, false, "not broken")
			end
			local record = custom(s, DAGGER, "Rare", roll, 1)
			local full = api.resolve(record, def).damage
			record.condition = (s.rules.applyWear(record.condition, 1))
			local worn = api.resolve(record, def)
			eq(worn.damage, full, "worn but not broken")
			eq(worn.durability, worn.maxDurability - 1, "durability")
			while record.condition.durability > 0 do
				record.condition = (s.rules.applyWear(record.condition, 100))
			end
			local broken = api.resolve(record, def)
			eq(broken.broken, true, "broken")
			eq(broken.damage, math.floor(full * 0.5 + 0.5), "half damage")
			record.damageRoll = 9999
			eq(api.resolve(record, def), nil, "invalid record")
			eq(api.resolve(custom(s, DAGGER, "Rare", roll, 1), nil), nil, "no definition")
		end,
	},
	{
		name = "weapon instances validate: one rarity, ranges, uid, revision and condition",
		run = function(s)
			local api = newApi(s)
			local def = s.items.Get(DAGGER)
			local low, high = s.instances.rollRange(def.Damage)
			check((api.validate(custom(s, DAGGER, "Rare", low, 1), def)), "baseline")
			check((api.validate(custom(s, DAGGER, "Rare", high, 1))), "row damage without def")
			local mutations: { [string]: (any) -> () } = {
				["condition rarity differs"] = function(r)
					r.rarity = "Epic"
				end,
				["unknown rarity"] = function(r)
					r.rarity = "Mythic"
				end,
				["damageRoll out of range"] = function(r)
					r.damageRoll = high + 1
				end,
				["unknown itemId"] = function(r)
					r.itemId = "IronSword"
				end,
				["malformed uid"] = function(r)
					r.uid = "wi-4242-SpearHuman-1"
				end,
				["rev must be"] = function(r)
					r.rev = 0
				end,
				["unknown schemaVersion"] = function(r)
					r.schemaVersion = 2
				end,
				["condition: durability exceeds"] = function(r)
					r.condition.durability += 1
				end,
				["maxDurability does not match"] = function(r)
					r.condition.maxDurability += 1
				end,
			}
			for needle, mutate in pairs(mutations) do
				local record = custom(s, DAGGER, "Rare", low, 1)
				mutate(record)
				local ok, errors = api.validate(record, def)
				check(not ok and hasProblem(errors, needle), needle .. " / " .. table.concat(errors, "; "))
			end
			for _, roll in ipairs({ low - 1, low + 0.5, 0 / 0, "13" } :: { any }) do
				check(not api.validate(custom(s, DAGGER, "Rare", roll, 1), def), "roll " .. tostring(roll))
			end
			check(not api.validate(nil, def), "nil record")
		end,
	},
	{
		name = "weapon instances store: drop, retake, death and respawn cannot reroll; the highest k leaves first",
		run = function(s)
			local api = newApi(s)
			local store = newStore(s, api)
			local player = {}
			local function own(n: any): { any }
				store.ensureForOwned(player, USER, DAGGER, n)
				return store.recordsFor(player, DAGGER)
			end
			eq(store.bestFor(player, DAGGER), nil, "nothing owned")
			local five = own(5)
			eq(#five, 5, "five")
			for k, record in ipairs(five) do
				check(deepEqual(record, derive(s, api, DAGGER, k)), "record " .. k .. " is derived")
			end
			local one = own(1)
			eq(#one, 1, "dropped to one")
			eq(one[1], five[1], "k = 1 is untouched")
			check(deepEqual(own(5), five), "retake gives the same records")
			eq(#own(0), 0, "death")
			check(deepEqual(own(5), five), "after death")
			store.releasePlayer(player)
			eq(#store.recordsFor(player, DAGGER), 0, "released")
			check(deepEqual(own(5), five), "rejoin on the same server")
			for _, junk in ipairs({ -3, 0 / 0, "5" } :: { any }) do
				eq(#own(junk), 0, "junk count " .. tostring(junk))
			end
			store.ensureForOwned(player, USER, "IronSword", 1)
			eq(store.bestFor(player, "IronSword"), nil, "legacy tools have no instance")
			-- Whole projection: rows absent from it are released.
			store.ensureOwned(player, USER, { [DAGGER] = 2, SpearHuman = 1, Wood = 50 })
			eq(#store.recordsFor(player, DAGGER), 2, "projection count")
			store.ensureOwned(player, USER, { SpearHuman = 1 })
			eq(#store.recordsFor(player, DAGGER), 0, "gone from the projection")
			eq(#store.recordsFor(player, "SpearHuman"), 1, "kept")
			eq(#store.recordsFor({}, "SpearHuman"), 0, "other players see nothing")
		end,
	},
	{
		name = "weapon instances best: rarity, then damage roll, then the lower k",
		run = function(s)
			local api = newApi(s)
			local low, high = s.instances.rollRange(s.items.Get(DAGGER).Damage)
			local a = custom(s, DAGGER, "Common", high, 1)
			local b = custom(s, DAGGER, "Rare", low, 2)
			local c = custom(s, DAGGER, "Rare", low + 1, 3)
			local d = custom(s, DAGGER, "Rare", low + 1, 4)
			eq(api.best({}), nil, "empty")
			eq(api.best({ a, b }), b, "rarity first")
			eq(api.best({ a, b, c, d }), c, "roll, then lower k")
			local store = newStore(s, api)
			local player = {}
			store.ensureForOwned(player, USER, DAGGER, 20)
			eq(store.bestFor(player, DAGGER), api.best(store.recordsFor(player, DAGGER)), "store")
		end,
	},
	{
		name = "weapon instances cap: 64 records per player, independent of the order; units beyond have none",
		run = function(s)
			local api = newApi(s)
			local ids = { "SpearHuman", DAGGER, "AxeOrcCleaver" }
			local counts = { SpearHuman = 30, [DAGGER] = 30, AxeOrcCleaver = 30 } :: { [string]: number }
			local function run(order: { number }, detour: boolean): (any, any, any)
				local store, player = newStore(s, api), {}
				if detour then
					store.ensureForOwned(player, USER, "SpearHuman", 64)
				end
				for _, i in ipairs(order) do
					store.ensureForOwned(player, USER, ids[i], counts[ids[i]])
				end
				return {
					store.recordsFor(player, ids[1]),
					store.recordsFor(player, ids[2]),
					store.recordsFor(player, ids[3]),
				},
					store,
					player
			end
			local first, store, player = run({ 1, 2, 3 }, false)
			eq(#first[3], 30, "AxeOrcCleaver sorts first")
			eq(#first[2], 30, "dagger second")
			eq(#first[1], 4, "the spear gets the rest")
			check(deepEqual(first, (run({ 3, 1, 2 }, false))), "order 2")
			check(deepEqual(first, (run({ 2, 3, 1 }, true))), "order 3 with a detour")
			store.ensureForOwned(player, USER, DAGGER, 0)
			eq(#store.recordsFor(player, "SpearHuman"), 30, "freed room is used again")
			store.ensureForOwned(player, USER, "AxeOrcCleaver", 500)
			eq(#store.recordsFor(player, "AxeOrcCleaver"), 64, "one item is capped")
			eq(store.bestFor(player, "SpearHuman"), nil, "beyond the cap: definition damage")
		end,
	},
	{
		name = "weapon instances tooltip: exactly the documented plain fields, nothing private",
		run = function(s)
			local api = newApi(s)
			local row, def = s.defs.byId[DAGGER], s.items.Get(DAGGER)
			local record = custom(s, DAGGER, "Rare", def.Damage, 1)
			local payload = api.tooltip(record, def, row)
			local low, high = s.instances.rollRange(def.Damage)
			local expected = {
				uid = "wi-4242-" .. DAGGER .. "-1",
				itemId = DAGGER,
				name = def.Name,
				rarity = "Rare",
				weaponType = "dagger",
				hands = row.hands,
				damage = math.floor(def.Damage * 1.35 + 0.5),
				damageRoll = def.Damage,
				damageMin = low,
				damageMax = high,
				durability = record.condition.durability,
				maxDurability = record.condition.maxDurability,
				broken = false,
				value = row.baseValue * 5,
				lengthStuds = row.lengthStuds,
				people = row.people,
				statsStatus = row.statsStatus,
			}
			check(deepEqual(payload, expected), "payload")
			local docs = s.read("docs/WEAPON-ITEMS.md")
			for key, value in pairs(payload) do
				check(type(value) ~= "table", key .. " is plain")
				check(string.find(docs, "`" .. key .. "`", 1, true), "undocumented field " .. key)
			end
			eq(api.tooltip(record, def, s.defs.byId.SpearHuman), nil, "row of another item")
			record.damageRoll = 0
			eq(api.tooltip(record, def, row), nil, "invalid record")
		end,
	},
	{
		name = "weapon resolver hook in the real Combat: result used, junk, NaN, huge or throwing keeps the definition",
		run = function(s)
			eq(swing(s, nil), 13, "no resolver")
			local args: { any } = {}
			local seen: { any } = {}
			eq(
				swing(s, function(...)
					args = { ... }
					return 27
				end, seen),
				27,
				"resolver damage"
			)
			eq(args[1], seen[1].player, "player")
			eq(args[2], seen[1].tool, "tool")
			eq(args[3], seen[1].def, "def")
			eq(args[4], DAGGER, "itemId")
			for value, expected in pairs({ [1] = 1, [10000] = 10000, [20.4] = 20, [20.5] = 21 }) do
				eq(
					swing(s, function()
						return value
					end),
					expected,
					"accepted " .. value
				)
			end
			for _, junk in
				ipairs({ 0 / 0, math.huge, -math.huge, 10001, 0.9, 0, -5, "27", true, {} } :: { any })
			do
				eq(
					swing(s, function()
						return junk
					end),
					13,
					"rejected " .. tostring(junk)
				)
			end
			eq(
				swing(s, function()
					return nil
				end),
				13,
				"nil"
			)
			eq(
				swing(s, function()
					error("boom")
				end),
				13,
				"throwing"
			)
			local rec = s.newCombat({})
			check(not pcall(rec.module.setWeaponResolver, 5), "only a function or nil")
			rec.module.setWeaponResolver(nil)
		end,
	},
	{
		name = "weapon instances wiring: sync, materialise, release, resolver through the port, tooltip bridge, no remote",
		run = function(s)
			local server, port = s.read(SERVER), s.read(PORT)
			ordered(server, {
				"if not SurvivorCorePort.startCombat() then",
				"WeaponInstances.new({ itemRules = ItemRules, rows = WeaponDefs.rows })",
				"local function ensureWeaponInstances(player, counts)",
				"SurvivorCorePort.setWeaponResolver(function(player, _tool, _def, itemId)",
				"weaponStore.bestFor(player, itemId)",
				"local function syncInventory(player, force)",
				"ensureWeaponInstances(player, inv)",
				"Remotes.SyncInventory:FireClient(player, inv)",
				"local function makeToolInstance(player, itemId)",
				"if weaponRow and weaponStore and inventories[player] then",
				"ensureWeaponInstances(player, SurvivorCorePort.projection(player))",
				'tool:SetAttribute("Rarity", best and best.rarity)',
				"tool.Parent = player.Backpack",
				'getTooltipFunc.Name = "EldoriaGetWeaponTooltip"',
				"getTooltipFunc.OnInvoke = function(player, itemId)",
				'player:IsA("Player")',
				"getTooltipFunc.Parent = ServerStorage",
				"inventories[player] = nil",
				"SurvivorCorePort.forget(player)",
				"weaponStore.releasePlayer(player)",
			})
			check(
				not string.find(server, 'GetAttribute("Rarity")', 1, true),
				"the display attribute is never read"
			)
			for line in string.gmatch(server, "[^\n]+") do
				if string.find(line, "%f[%w]salt%f[%W]") then
					check(
						not string.find(line, "print(", 1, true)
							and not string.find(line, "warn(", 1, true)
							and not string.find(line, "Attribute", 1, true)
							and not string.find(line, "Fire", 1, true),
						"salt leaves the script: " .. line
					)
				end
			end
			ordered(
				port,
				{ "Combat = combat", "function Port.setWeaponResolver(fn)", "Combat.setWeaponResolver(fn)" }
			)

			local module = s.read(MODULE)
			for _, needle in ipairs({ "require(", "game:", "Instance.new", "math.random", "Random.new" }) do
				check(not string.find(module, needle, 1, true), "WeaponInstances must not contain " .. needle)
			end
			for _, path in ipairs(s.listAll("src")) do
				local normal = string.gsub(path, "\\", "/")
				local text = s.read(path)
				if normal ~= PORT and not string.find(normal, "src/shared/SurvivorCore/", 1, true) then
					check(
						not string.find(text, "systems.Combat", 1, true),
						normal .. " reaches vendor Combat"
					)
				end
				if
					string.find(normal, "src/client/", 1, true)
					or string.find(normal, "src/shared/Eldoria/", 1, true)
				then
					check(
						not string.find(text, "EldoriaGetWeaponTooltip", 1, true),
						normal .. " names the bridge"
					)
				end
			end
		end,
	},
}

return cases
