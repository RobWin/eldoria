--!strict
-- Tests for src/server/WeaponInstances.luau (session-only weapon instances), the damage hook in the REAL vendor
-- Combat.luau (fake environment) and source pins of the server wiring. Fake ids and salts; Lune only, no Studio.
-- subject = { instances, rules (ItemRules), defs (WeaponDefs), shields (ShieldDefs), ledger (the ItemLedgerCases subject),
-- items (ItemData), newCombat, Vector3, read, listAll }.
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
		return a == b or (a ~= a and b ~= b) -- NaN equals NaN here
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

-- A store with a fake live inventory: inv is the projection.
local function newWorld(s: any, api: any, salt: number): any
	local w: any = { inv = {}, player = {}, newRolls = 0 }
	w.store = api.newStore(salt, s.items.Get, {
		projection = function()
			return table.clone(w.inv)
		end,
		userId = function()
			return USER
		end,
		announce = function()
			w.newRolls += 1
		end,
	})
	function w.set(inv: any)
		w.inv = inv
		w.store.align(w.player)
	end
	function w.find(itemId: string, n: number)
		w.store.found(w.player, function()
			w.inv[itemId] = (w.inv[itemId] or 0) + n
		end)
	end
	function w.stash(itemId: string, n: number)
		w.store.stashRemoval(w.player, itemId, function()
			local left = w.inv[itemId] - n
			w.inv[itemId] = if left > 0 then left else nil
		end)
	end
	function w.unstashTo(itemId: string, n: number)
		w.store.stashGrant(w.player, itemId, n, function()
			w.inv[itemId] = (w.inv[itemId] or 0) + n
		end)
	end
	function w.hit(itemId: string)
		w.store.wearHit({ attacker = w.player, weapon = itemId, source = "melee", damage = 1 })
	end
	return w
end

local function looks(list: { any }): { string }
	local out = {}
	for _, record in ipairs(list) do
		local durability = if record.condition then record.condition.durability else record.durability
		table.insert(out, record.rarity .. "/" .. record.damageRoll .. "/" .. durability)
	end
	table.sort(out)
	return out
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

-- ADR 0027 slice 4b-1: records as ledger attributes ----------------------------------------------------------------

local function copyOf(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, child in pairs(value) do
		copy[key] = copyOf(child)
	end
	return copy
end

-- The api over weapon and shield rows, as EldoriaServer builds it, and those rows.
local function fullApi(s: any): (any, { any })
	local rows = table.clone(s.defs.rows)
	for _, row in ipairs(s.shields.rows) do
		table.insert(rows, row)
	end
	local api, problems = s.instances.new({ itemRules = s.rules, rows = rows })
	check(api, "api: " .. table.concat(problems, "; "))
	return api, rows
end

local function newUid(itemId: string): string
	return "wi-77-" .. itemId .. "-9"
end

local function recordOf(s: any, row: any, rarity: string, damageRoll: number): any
	return {
		uid = "wi-" .. USER .. "-" .. row.id .. "-1",
		itemId = row.id,
		rarity = rarity,
		damageRoll = damageRoll,
		condition = (s.rules.newCondition(rarity, row.baseDurability)),
		rev = 1,
		schemaVersion = 1,
	}
end

-- Record -> attributes -> ledger entry -> record; inputs unchanged, only the uid and the operation list differ.
local function roundTrip(s: any, api: any, rules: any, record: any): any
	local IL, def = s.ledger.IL, s.items.Get(record.itemId)
	local before = copyOf(record)
	local attributes, code = api.toAttributes(record, def)
	check(attributes, record.itemId .. " to: " .. tostring(code))
	check(deepEqual(record, before), "record changed")
	check(attributes.enchant == nil or attributes.enchant ~= record.condition.enchant, "shared enchant")
	eq(attributes.rev, record.condition.rev, "rev is that of the condition")
	eq(attributes.ops, nil, "no operation list")
	local result = IL.apply(IL.new(), {
		{
			op = "grant",
			instanceId = "e1",
			itemId = record.itemId,
			quantity = 1,
			secured = false,
			location = "stash",
			attributes = attributes,
		},
	}, rules)
	check(result.ok, record.itemId .. " ledger: " .. tostring(result.code) .. "/" .. tostring(result.reason))
	local stored = result.record.entries[1].attributes
	local storedBefore = copyOf(stored)
	local back, backCode = api.fromAttributes(record.itemId, stored, def, newUid(record.itemId))
	check(back, record.itemId .. " from: " .. tostring(backCode))
	check(deepEqual(stored, storedBefore), "attributes changed")
	check(back.condition.enchant == nil or back.condition.enchant ~= stored.enchant, "shared enchant back")
	local expected = copyOf(record)
	expected.uid = newUid(record.itemId)
	expected.condition.ops = {}
	check(deepEqual(back, expected), record.itemId .. " differs")
	return attributes
end

-- An api whose catalog has another base durability for one row.
local function rebasedApi(s: any, itemId: string, baseDurability: number): any
	local rows = {}
	for _, list in ipairs({ s.defs.rows, s.shields.rows }) do
		for _, row in ipairs(list) do
			local copy = table.clone(row)
			if row.id == itemId then
				copy.baseDurability = baseDurability
			end
			table.insert(rows, copy)
		end
	end
	local api, problems = s.instances.new({ itemRules = s.rules, rows = rows })
	check(api, "api: " .. table.concat(problems, "; "))
	return api
end

-- normalize with its promises: the input is unchanged and not shared, the output is a record and stays as it is.
local function normalized(api: any, itemId: string, attributes: any, def: any): any
	local before = copyOf(attributes)
	local out, code = api.normalize(itemId, attributes, def)
	check(out, itemId .. " normalize: " .. tostring(code))
	eq(code, nil, "no code")
	check(deepEqual(attributes, before), "input changed")
	check(out ~= attributes, "a fresh table")
	check(out.enchant == nil or out.enchant ~= attributes.enchant, "a fresh enchantment")
	local record, recordCode, detail = api.fromAttributes(itemId, out, def, newUid(itemId))
	check(record, itemId .. " output: " .. tostring(recordCode) .. "/" .. tostring(detail))
	check(deepEqual(api.normalize(itemId, out, def), out), "idempotent")
	return out
end

local function ledgerRules(s: any, api: any): any
	return s.ledger.IL.makeRules({
		gridInventory = s.ledger.GridInventory,
		equipmentCore = s.ledger.EquipmentCore,
		itemRules = s.rules,
		defs = s.items.Get,
		containers = { stash = {} },
		attributeRules = if api then api.attributeRules() else nil,
	})
end

-- One swing of a living player at an adjacent mob with the real Combat.luau; returns the damage the mob took.
local function swing(s: any, resolver: any, seen: { any }?): any
	local V3 = s.Vector3
	local def =
		{ id = DAGGER, weaponKind = "melee", weaponDamage = 13, weaponRange = 9, weaponCooldown = 0.6 }
	local rec = s.newCombat({ [DAGGER] = def })
	rec.start({ bow = false })
	if resolver ~= nil then
		rec.module.setWeaponResolver(resolver)
	end
	local function model(position: any, tool: any): any
		local hum = { Health = 100 }
		local root = rec.newRoot(position)
		return {
			PrimaryPart = root,
			GetAttribute = function(): any
				return nil
			end,
			SetAttribute = function() end,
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
		name = "weapon attributes: every weapon and shield row in every rarity survives the ledger",
		run = function(s)
			local api, rows = fullApi(s)
			local rules = ledgerRules(s, api)
			eq(#rows, 57, "52 weapons and 5 shields")
			for _, row in ipairs(rows) do
				local low, high = 1, 1
				if row.damage ~= nil then
					low, high = s.instances.rollRange(s.items.Get(row.id).Damage)
				end
				for _, rarity in ipairs(s.rules.Rarities) do
					for _, roll in ipairs({ low, high }) do
						local attributes = roundTrip(s, api, rules, recordOf(s, row, rarity.name, roll))
						eq(attributes.damageRoll, roll, "roll")
						eq(attributes.rarity, rarity.name, "rarity")
					end
				end
			end
		end,
	},
	{
		name = "weapon attributes: wear, broken, repairs and an enchantment survive; the operation list does not",
		run = function(s)
			local api = fullApi(s)
			local rules = ledgerRules(s, api)
			for _, row in ipairs({ s.defs.byId[DAGGER], s.shields.byId.WoodenShield }) do
				local roll = if row.damage then s.items.Get(row.id).Damage else 1
				local record = recordOf(s, row, "Rare", roll)
				record.condition = (s.rules.applyWear(record.condition, 7))
				eq(roundTrip(s, api, rules, record).rev, 1, "worn")
				-- More repairs than the operation list keeps.
				for i = 1, 20 do
					record.condition = (s.rules.applyWear(record.condition, 1))
					local c = record.condition
					local quote = s.rules.repairQuote(c, "kit", row.baseValue)
					local op = { id = "repair-" .. i, rev = c.rev }
					local repaired, ok = s.rules.applyRepair(c, quote, row.baseValue, op)
					check(ok, "repaired")
					record.condition = repaired
				end
				eq(#record.condition.ops, s.rules.OPS_CAP, "the list is full")
				eq(roundTrip(s, api, rules, record).rev, 41, "repaired")
				local enchanted, ok =
					s.rules.enchant(record.condition, "Frost", 4, { id = "e", rev = record.condition.rev })
				check(ok, "enchanted")
				record.condition = enchanted
				local attributes = roundTrip(s, api, rules, record)
				check(
					deepEqual(attributes.enchant, { element = "Frost", charges = 4, maxCharges = 10 }),
					"enchantment"
				)
				while record.condition.durability > 0 do
					record.condition = (s.rules.applyWear(record.condition, 100))
				end
				eq(roundTrip(s, api, rules, record).durability, 0, "broken")
			end
		end,
	},
	{
		name = "weapon attributes: a record that cannot be represented is refused with its reason",
		run = function(s)
			local api = fullApi(s)
			local row, def = s.defs.byId[DAGGER], s.items.Get(DAGGER)
			local low, high = s.instances.rollRange(def.Damage)
			local function refused(code: string, mutate: (any) -> ())
				local record = recordOf(s, row, "Rare", low)
				record.condition.enchant = { element = "Fire", charges = 1, maxCharges = 5 }
				check(api.toAttributes(record, def), "baseline")
				mutate(record)
				local before = copyOf(record)
				local attributes, got = api.toAttributes(record, def)
				eq(attributes, nil, code)
				eq(got, code, "code")
				check(deepEqual(record, before), "input changed")
			end
			refused("unsupported-rev", function(r)
				r.rev = 2
			end)
			refused("unrepresentable", function(r)
				r.owner = "someone"
			end)
			refused("unrepresentable", function(r)
				r.condition.sockets = 1
			end)
			refused("unrepresentable", function(r)
				r.condition.enchant.level = 2
			end)
			refused("unrepresentable", function(r)
				setmetatable(r, {})
			end)
			for _, mutate in
				ipairs({
					function(r)
						r.rarity = "Epic" -- the condition says Rare
					end,
					function(r)
						r.damageRoll = high + 1
					end,
					function(r)
						r.schemaVersion = 2
					end,
					function(r)
						r.condition.maxDurability -= 1
						r.condition.durability -= 1
					end,
					function(r)
						r.condition.enchant.charges = 6
					end,
					function(r)
						r.condition = nil
					end,
					function(r)
						r.uid = "other"
					end,
				} :: { (any) -> () })
			do
				refused("invalid-record", mutate)
			end
			refused("unknown-definition", function(r)
				r.itemId = "IronSword"
			end)
			eq(select(2, api.toAttributes(nil, def)), "invalid-record", "no record")
			eq(
				select(2, api.toAttributes(recordOf(s, row, "Rare", low), nil)),
				"unknown-definition",
				"no definition"
			)
		end,
	},
	{
		name = "weapon attributes: missing, legacy and bad attributes never become a record",
		run = function(s)
			local api = fullApi(s)
			local def = s.items.Get(DAGGER)
			local low, high = s.instances.rollRange(def.Damage)
			local good = api.toAttributes(recordOf(s, s.defs.byId[DAGGER], "Rare", low), def)
			local uid = newUid(DAGGER)
			check(api.fromAttributes(DAGGER, good, def, uid), "baseline")
			eq(select(2, api.fromAttributes(DAGGER, nil, def, uid)), "no-attributes", "missing")
			eq(select(2, api.fromAttributes(DAGGER, good, nil, uid)), "unknown-definition", "no definition")
			eq(
				select(
					2,
					api.fromAttributes("IronSword", good, s.items.Get("IronSword"), newUid("IronSword"))
				),
				"unknown-definition",
				"legacy"
			)
			eq(select(2, api.fromAttributes(nil, good, def, uid)), "unknown-definition", "no item")
			for _, badUid in ipairs({ "e1", newUid("SpearHuman"), 5 } :: { any }) do
				eq(select(2, api.fromAttributes(DAGGER, good, def, badUid)), "invalid-record", "uid")
			end
			eq(select(2, api.fromAttributes(DAGGER, good, def, nil)), "invalid-record", "no uid")
			-- Exact catalog ranges: legal for the rule of the ledger, refused here.
			local rule = api.attributeRules()[DAGGER]
			for key: string, value in
				pairs(
					{ damageRoll = high + 1, maxDurability = good.maxDurability + 1 } :: { [string]: number }
				)
			do
				local off = copyOf(good)
				off[key] = value
				eq(rule(off), true, key .. " passes the rule")
				eq(select(2, api.fromAttributes(DAGGER, off, def, uid)), "invalid-record", key)
			end
			for key, value in
				pairs(
					{ rarity = "Mythic", durability = -1, ops = {}, extra = 1, damageRoll = low + 0.5 } :: any
				)
			do
				local off = copyOf(good)
				off[key] = value
				eq(select(2, api.fromAttributes(DAGGER, off, def, uid)), "invalid-attributes", key)
			end
			local shield = s.shields.byId.WoodenShield
			local shieldDef = s.items.Get(shield.id)
			local worn = api.toAttributes(recordOf(s, shield, "Rare", 1), shieldDef)
			worn.damageRoll = 2
			eq(
				select(2, api.fromAttributes(shield.id, worn, shieldDef, newUid(shield.id))),
				"invalid-attributes",
				"a shield has the fixed roll 1"
			)
		end,
	},
	{
		name = "weapon normalize: an unchanged catalog gives equal values for every row and rarity",
		run = function(s)
			local api, rows = fullApi(s)
			for _, row in ipairs(rows) do
				local def = s.items.Get(row.id)
				local low, high = 1, 1
				if row.damage ~= nil then
					low, high = s.instances.rollRange(def.Damage)
				end
				for _, rarity in ipairs(s.rules.Rarities) do
					for _, roll in ipairs({ low, high }) do
						local attributes = api.toAttributes(recordOf(s, row, rarity.name, roll), def)
						for _, left in ipairs({ attributes.maxDurability, attributes.maxDurability - 1, 1, 0 }) do
							attributes.durability = left
							check(deepEqual(normalized(api, row.id, attributes, def), attributes), row.id)
						end
					end
				end
			end
		end,
	},
	{
		name = "weapon normalize: a changed catalog scales the wear, clamps the roll and keeps the rest",
		run = function(s)
			local def = s.items.Get(DAGGER)
			local base = s.defs.byId[DAGGER].baseDurability
			local low, high = s.instances.rollRange(def.Damage)
			local plain = fullApi(s)
			local good = plain.toAttributes(recordOf(s, s.defs.byId[DAGGER], "Rare", low), def)
			good.rev = 7
			good.enchant = { element = "Frost", charges = 4, maxCharges = 10 }
			local oldMax = good.maxDurability
			for _, newBase in ipairs({ base * 2, base + 1, math.floor(base / 2), 1 }) do
				local api = rebasedApi(s, DAGGER, newBase)
				local newMax = s.rules.maxDurability(newBase, "Rare")
				check(newMax ~= oldMax, "the maximum changes")
				for left = 0, oldMax do
					local worn = copyOf(good)
					worn.durability = left
					local out = normalized(api, DAGGER, worn, def)
					local want = if left == 0 then 0 else math.max(1, math.floor(left * newMax / oldMax))
					eq(out.durability, want, "durability " .. left)
					eq(out.maxDurability, newMax, "new maximum")
					check(left ~= oldMax or out.durability == newMax, "full stays full")
					check((left == 0) == (out.durability == 0), "only broken is broken")
					eq(out.rarity, "Rare", "rarity")
					eq(out.rev, 7, "rev")
					check(deepEqual(out.enchant, good.enchant), "enchantment")
				end
			end
			-- Damage: up puts the old roll at the new lowest one, down at the new highest one, inside it stays.
			local top = copyOf(good)
			top.damageRoll = high
			local buffed, nerfed = { Damage = def.Damage * 3 }, { Damage = 2 }
			local buffedLow = s.instances.rollRange(buffed.Damage)
			local _, nerfedHigh = s.instances.rollRange(nerfed.Damage)
			check(buffedLow > high and nerfedHigh < low, "the ranges do not touch")
			eq(normalized(plain, DAGGER, good, buffed).damageRoll, buffedLow, "large buff, low roll")
			eq(normalized(plain, DAGGER, top, buffed).damageRoll, buffedLow, "large buff, top roll")
			eq(normalized(plain, DAGGER, good, nerfed).damageRoll, nerfedHigh, "nerf")
			eq(normalized(plain, DAGGER, top, def).damageRoll, high, "inside the range")
		end,
	},
	{
		name = "weapon normalize: a shield scales its wear and keeps the fixed roll 1",
		run = function(s)
			local row = s.shields.byId.WoodenShield
			local def = s.items.Get(row.id)
			local worn = fullApi(s).toAttributes(recordOf(s, row, "Epic", 1), def)
			local api = rebasedApi(s, row.id, row.baseDurability * 2)
			local newMax = s.rules.maxDurability(row.baseDurability * 2, "Epic")
			eq(normalized(api, row.id, worn, def).durability, newMax, "full")
			worn.durability = 10
			worn.damageRoll = 5
			local out = normalized(api, row.id, worn, def)
			eq(out.durability, math.floor(10 * newMax / worn.maxDurability), "scaled")
			eq(out.damageRoll, 1, "fixed roll")
		end,
	},
	{
		name = "weapon normalize: every refusal has its code and changes nothing",
		run = function(s)
			local api = fullApi(s)
			local def = s.items.Get(DAGGER)
			local low = s.instances.rollRange(def.Damage)
			local good = api.toAttributes(recordOf(s, s.defs.byId[DAGGER], "Rare", low), def)
			good.enchant = { element = "Fire", charges = 1, maxCharges = 5 }
			normalized(api, DAGGER, good, def)
			local function refused(want: string, itemId: any, attributes: any, definition: any, label: string)
				local before = copyOf(attributes)
				local ok, out, code = pcall(api.normalize, itemId, attributes, definition)
				check(ok, label .. " raised: " .. tostring(out))
				eq(out, nil, label)
				eq(code, want, label)
				check(deepEqual(attributes, before), label .. ": input changed")
			end
			refused("unknown-definition", "IronSword", good, s.items.Get("IronSword"), "no row")
			refused("unknown-definition", nil, good, def, "no item")
			refused("unknown-definition", 5, good, def, "item is a number")
			refused("unknown-definition", DAGGER, good, nil, "no definition")
			refused("no-attributes", DAGGER, nil, def, "no attributes")
			for _, value in ipairs({ "text", 5, true, false } :: { any }) do
				refused("invalid-attributes", DAGGER, value, def, "attributes " .. tostring(value))
				local off = copyOf(good)
				off.enchant = value
				refused("invalid-attributes", DAGGER, off, def, "enchant " .. tostring(value))
			end
			refused("invalid-attributes", DAGGER, {}, def, "empty")
			refused("invalid-attributes", DAGGER, setmetatable(copyOf(good), {}), def, "metatable")
			local bad: { [string]: { any } } = {
				durability = { -1, "3", 1.5, good.maxDurability + 1, 0 / 0, math.huge, {} },
				maxDurability = { 0, -5, "9", 0 / 0, math.huge },
				damageRoll = { -3, 0, 1.5, "4", 0 / 0, math.huge },
				rarity = { "Mythic", 3 },
				rev = { -1, "1", 0.5 },
				ops = { {} },
				extra = { 1 },
			}
			for key, values in pairs(bad) do
				for _, value in ipairs(values) do
					local off = copyOf(good)
					off[key] = value
					refused("invalid-attributes", DAGGER, off, def, key .. " " .. tostring(value))
				end
			end
			for _, key in ipairs({ "durability", "maxDurability", "damageRoll", "rarity", "rev" }) do
				local off = copyOf(good)
				off[key] = nil
				refused("invalid-attributes", DAGGER, off, def, "missing " .. key)
			end
			for key, value in pairs({ level = 2, charges = 6, element = "Mud", maxCharges = 0 } :: any) do
				local off = copyOf(good)
				off.enchant[key] = value
				refused("invalid-attributes", DAGGER, off, def, "enchant " .. key)
			end
			-- The last one is a legal range above the highest roll the row rule stores.
			for _, damage in ipairs({ 0, -4, 2.5, "13", 0 / 0, 5000000 } :: { any }) do
				refused("invalid-damage", DAGGER, good, { Damage = damage }, "damage " .. tostring(damage))
			end
			refused("invalid-damage", DAGGER, good, {}, "definition without damage")
			-- The global bounds hold for input too.
			local maxRoll = copyOf(good)
			maxRoll.damageRoll = s.instances.MAX_DAMAGE_ROLL
			check(api.normalize(DAGGER, maxRoll, def) ~= nil, "the highest roll is accepted")
			maxRoll.damageRoll += 1
			refused("invalid-attributes", DAGGER, maxRoll, def, "roll above the bound")
			local huge = copyOf(good)
			huge.maxDurability = s.instances.MAX_DURABILITY + 1
			huge.durability = huge.maxDurability
			refused("invalid-attributes", DAGGER, huge, def, "durability above the bound")
		end,
	},
	{
		name = "weapon attributes: the ledger rule wants the fixed keys and bounds, only for its rows",
		run = function(s)
			local api, rows = fullApi(s)
			local IL, rules = s.ledger.IL, ledgerRules(s, api)
			local attributeRules = api.attributeRules()
			local n = 0
			for _ in pairs(attributeRules) do
				n += 1
			end
			eq(n, #rows, "one rule per row")
			eq(attributeRules.IronSword, nil, "none for legacy tools")
			local function grant(itemId: string, attributes: any, with: any?): any
				return IL.apply(IL.new(), {
					{
						op = "grant",
						instanceId = "e1",
						itemId = itemId,
						quantity = 1,
						secured = false,
						location = "stash",
						attributes = attributes,
					},
				}, with or rules)
			end
			local good = { rarity = "Rare", damageRoll = 14, durability = 5, maxDurability = 100, rev = 3 }
			check(grant(DAGGER, good).ok, "baseline")
			check(grant(DAGGER, nil).ok, "attributes stay optional")
			check(grant("IronSword", { mark = 1 }).ok, "legacy tools have no rule")
			check(grant(DAGGER, { mark = 1 }, ledgerRules(s, nil)).ok, "structural without the rule")
			local function refused(itemId: string, reason: string, key: string, value: any)
				local off: any = copyOf(good)
				off[key] = value
				local before = copyOf(off)
				local result = grant(itemId, off)
				check(not result.ok, key .. " accepted")
				eq(result.reason, reason, key)
				check(deepEqual(off, before), "input changed")
				-- The same through set-attributes.
				local base = grant(itemId, nil).record
				local set = { { op = "set-attributes", instanceId = "e1", attributes = off } }
				eq(IL.apply(base, set, rules).reason, reason, key .. " set")
			end
			refused(DAGGER, "unknown-attribute", "mark", 1)
			refused(DAGGER, "unknown-attribute", "schemaVersion", 1)
			for _, roll in ipairs({ 0, -3, 1.5, "14", s.instances.MAX_DAMAGE_ROLL + 1 } :: { any }) do
				refused(DAGGER, "bad-damage-roll", "damageRoll", roll)
			end
			refused(DAGGER, "bad-damage-roll", "damageRoll", nil)
			for _, key in ipairs({ "rarity", "durability", "maxDurability", "rev" }) do
				refused(DAGGER, "bad-condition", key, nil)
			end
			refused(DAGGER, "bad-condition", "durability", 101)
			refused(DAGGER, "bad-condition", "maxDurability", s.instances.MAX_DURABILITY + 1)
			refused(DAGGER, "bad-condition", "enchant", { element = "Fire", charges = 1, maxCharges = 11 })
			refused(
				DAGGER,
				"unknown-attribute",
				"enchant",
				{ element = "Fire", charges = 1, maxCharges = 10, level = 1 }
			)
			refused("WoodenShield", "bad-damage-roll", "damageRoll", 14)
			local shield = copyOf(good)
			shield.damageRoll = 1
			check(grant("WoodenShield", shield).ok, "shield roll 1")
			local set = { { op = "set-attributes", instanceId = "e1", attributes = shield } }
			check(IL.apply(grant("WoodenShield", nil).record, set, rules).ok, "shield set")
			-- A whole chest that arrives is judged by the same rule.
			local stash = IL.makeStashRules(rules, s.items.Get)
			check(not grant(DAGGER, { mark = 1 }, stash).ok, "arrival")
		end,
	},
	{
		name = "weapon records travel: another server with another salt gets the same rarity, roll and durability",
		run = function(s)
			local api = newApi(s)
			local realm = newWorld(s, api, SALT)
			realm.set({ [DAGGER] = 3 })
			realm.store.swing(realm.player, DAGGER)
			realm.hit(DAGGER)
			realm.stash(DAGGER, 3)
			local sent = realm.store.exportStash(realm.player)
			eq(#sent[DAGGER], 3, "three entries")
			local hub = newWorld(s, api, SALT + 1)
			hub.store.importStash(hub.player, sent)
			check(deepEqual(hub.store.exportStash(hub.player), sent), "same values, in the same order")
			hub.unstashTo(DAGGER, 3)
			check(
				deepEqual(
					looks(hub.store.recordsFor(hub.player, DAGGER)),
					looks({
						sent[DAGGER][1],
						sent[DAGGER][2],
						sent[DAGGER][3],
					})
				),
				"they are the held weapons now"
			)

			-- Bad entries are dropped, never fatal: that unit rolls fresh.
			local def = s.items.Get(DAGGER)
			local good = { rarity = "Rare", damageRoll = def.Damage, durability = 0 }
			local bad = newWorld(s, api, SALT)
			local function changed(key: string, value: any): any
				local entry = table.clone(good) :: any
				entry[key] = value
				return entry
			end
			bad.store.importStash(
				bad.player,
				{
					[DAGGER] = {
						changed("rarity", "Mythic"),
						changed("damageRoll", def.Damage * 3),
						changed("damageRoll", "13"),
						changed("durability", -1),
						changed("durability", 100000),
						changed("durability", 0.5),
						"junk",
						good,
					},
					IronSword = { good },
					SpearHuman = "junk",
				} :: any
			)
			eq(#bad.store.stashFor(bad.player, DAGGER), 1, "only the valid entry")
			eq(#bad.store.stashFor(bad.player, "IronSword"), 0, "legacy tools have none")
			bad.store.importStash(bad.player, "junk")
			local many = {}
			for i = 1, 200 do
				many[i] = good
			end
			bad.store.importStash(bad.player, { [DAGGER] = many })
			eq(#bad.store.stashFor(bad.player, DAGGER), s.instances.MAX_IMPORT_PER_PLAYER, "bounded")
		end,
	},
	{
		name = "weapon records: a broken sword stays lost in loose, a new find is new",
		run = function(s)
			local api = newApi(s)
			local w = newWorld(s, api, SALT)
			w.set({ [DAGGER] = 1 })
			local first = w.store.recordsFor(w.player, DAGGER)[1]
			first.condition.durability = 0
			w.set({})
			w.find(DAGGER, 1)
			local second = w.store.recordsFor(w.player, DAGGER)[1]
			check(second ~= first and second.uid ~= first.uid, "a new record")
			eq(second.condition.durability, second.condition.maxDurability, "unworn")
			w.inv[DAGGER] = 2 -- the dropped one is picked up again: no hint
			w.store.align(w.player)
			eq(w.store.recordsFor(w.player, DAGGER)[1], first, "the broken one is still broken")
			eq(w.store.bestFor(w.player, DAGGER), second, "unbroken before broken, whatever the rarity")
		end,
	},
	{
		name = "weapon records: remove and add in the same frame still gives a new find a new record",
		run = function(s)
			local api = newApi(s)
			local w = newWorld(s, api, SALT)
			w.set({ [DAGGER] = 1 })
			local first = w.store.recordsFor(w.player, DAGGER)[1]
			w.inv[DAGGER] = nil -- removed, the deferred sync never ran
			w.find(DAGGER, 1)
			local now = w.store.recordsFor(w.player, DAGGER)
			eq(#now, 1, "one unit, one record")
			check(now[1] ~= first, "not the removed one")
			w.set({ [DAGGER] = 2 })
			eq(w.store.recordsFor(w.player, DAGGER)[1], first, "which is still retaken without the hint")

			-- A grant that raises clears the hint and the error reaches the caller.
			w.set({ [DAGGER] = 1 })
			check(not pcall(w.store.found, w.player, function()
				error("boom")
			end), "raised")
			local dropped = #w.store.recordsFor(w.player, DAGGER)
			w.set({ [DAGGER] = dropped + 1 })
			eq(w.newRolls, 2, "back from loose, not rolled")
		end,
	},
	{
		name = "weapon records: two swords keep both rolls through the stash, the worst leaves first",
		run = function(s)
			local api = newApi(s)
			local w = newWorld(s, api, SALT)
			w.set({ [DAGGER] = 2 })
			local records = w.store.recordsFor(w.player, DAGGER)
			local best = api.best(records)
			w.stash(DAGGER, 1)
			eq(w.store.bestFor(w.player, DAGGER), best, "the best stays in the hand")
			w.stash(DAGGER, 1)
			eq(#w.store.stashFor(w.player, DAGGER), 2, "both stashed")
			eq(w.store.stashFor(w.player, DAGGER)[2], best, "newest last")

			-- A refused grant leaves the stash as it was; a partial one takes exactly the newest.
			local before = w.store.stashFor(w.player, DAGGER)
			w.store.stashGrant(w.player, DAGGER, 2, function() end)
			check(deepEqual(w.store.stashFor(w.player, DAGGER), before), "undone")
			eq(#w.store.recordsFor(w.player, DAGGER), 0, "nothing held")
			w.store.stashGrant(w.player, DAGGER, 2, function()
				w.inv[DAGGER] = 1
			end)
			eq(w.store.recordsFor(w.player, DAGGER)[1], best, "the newest arrived")
			eq(#w.store.stashFor(w.player, DAGGER), 1, "the other one waits")
			w.store.unstash(w.player, DAGGER, 1)
			eq(#w.store.stashFor(w.player, DAGGER), 0, "gone as a bag")
			w.set({ [DAGGER] = 2 })
			eq(#w.store.recordsFor(w.player, DAGGER), 2, "and retaken from it")
		end,
	},
	{
		name = "weapon wear: each landed melee hit wears the swung record, notices at 25 % and at zero",
		run = function(s)
			local api = newApi(s)
			local w = newWorld(s, api, SALT)
			w.set({ [DAGGER] = 1 })
			local record = w.store.swing(w.player, DAGGER)
			local max = record.condition.maxDurability
			local def = s.items.Get(DAGGER)
			local full = api.resolve(record, def).damage
			local ctx = { attacker = w.player, weapon = DAGGER, source = "melee", damage = 9 }
			for _, change in
				ipairs({
					{ source = "bow" },
					{ weapon = "SpearHuman" },
					{ damage = 0 },
					{ attacker = {} },
				} :: { any })
			do
				local other = table.clone(ctx) :: any
				for key, value in pairs(change) do
					other[key] = value
				end
				w.store.wearHit(other)
			end
			eq(record.condition.durability, max, "none of these wears")
			local notices = {}
			for _ = 1, max + 3 do
				local notice = w.store.wearHit(ctx)
				if notice then
					table.insert(notices, notice .. "@" .. record.condition.durability)
				end
			end
			eq(#notices, 2, "once each")
			eq(notices[1], "low@" .. math.floor(max * 0.25), "at a quarter")
			eq(notices[2], "broken@0", "broken")
			check(api.validate(record, def), "still a valid record")
			eq(
				api.resolve(record, def).damage,
				math.max(1, math.floor(s.rules.scaledStat(record.damageRoll, record.rarity) * 0.5 + 0.5)),
				"half"
			)
			check(api.resolve(record, def).damage < full, "weaker, never destroyed")
			-- A swing without a record forgets the old one.
			eq(w.store.swing(w.player, "IronSword"), nil, "no record")
			eq(
				(w.store.wearHit({ attacker = w.player, weapon = "IronSword", source = "melee", damage = 1 })),
				nil,
				"nothing"
			)
			check(
				api.describe(record, def)
					:find("damage " .. api.resolve(record, def).damage .. ", 0/" .. max, 1, true),
				"text"
			)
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
		name = "weapon instances store: drop, retake and death cannot reroll; the worst leaves first",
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
			local best = api.best(five)
			local one = own(1)
			eq(#one, 1, "dropped to one")
			eq(one[1], best, "the best stays")
			check(deepEqual(own(5), five), "retake gives the same records")
			eq(#own(0), 0, "death")
			check(deepEqual(own(5), five), "after death")
			store.releasePlayer(player)
			eq(#store.recordsFor(player, DAGGER), 0, "released")
			check(not deepEqual(own(5), five), "a rejoin rolls new numbers, never the same uid twice")
			eq(
				store.recordsFor(player, DAGGER)[1].uid,
				"wi-" .. USER .. "-" .. DAGGER .. "-6",
				"running number"
			)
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

			-- Loose is bounded, the oldest goes first.
			local other = {}
			store.ensureForOwned(other, USER, DAGGER, 1)
			local oldest = store.recordsFor(other, DAGGER)[1]
			store.ensureForOwned(other, USER, DAGGER, 0)
			store.ensureForOwned(other, USER, "SpearHuman", s.instances.MAX_LOOSE_PER_PLAYER)
			store.ensureForOwned(other, USER, "SpearHuman", 0)
			store.ensureForOwned(other, USER, DAGGER, 1)
			check(store.recordsFor(other, DAGGER)[1] ~= oldest, "pushed out")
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
		name = "weapon instances cap: 64 records per player; it refuses new ones and never evicts",
		run = function(s)
			local api = newApi(s)
			local store, player = newStore(s, api), {}
			store.ensureForOwned(player, USER, "SpearHuman", 40)
			local spears = store.recordsFor(player, "SpearHuman")
			store.ensureForOwned(player, USER, DAGGER, 40)
			eq(#store.recordsFor(player, DAGGER), 24, "only up to the cap")
			check(deepEqual(store.recordsFor(player, "SpearHuman"), spears), "nothing evicted")
			store.ensureForOwned(player, USER, "AxeOrcCleaver", 1)
			eq(store.bestFor(player, "AxeOrcCleaver"), nil, "beyond the cap: definition damage")
			store.ensureForOwned(player, USER, "SpearHuman", 0)
			store.ensureForOwned(player, USER, "AxeOrcCleaver", 500)
			eq(#store.recordsFor(player, "AxeOrcCleaver"), 40, "freed room is used again")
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
				"WeaponInstances.new({ itemRules = ItemRules, rows = rows })",
				"local function ensureWeaponInstances(player)",
				"SurvivorCorePort.setWeaponResolver(function(player, tool, _def, itemId)",
				'weaponStore.swing(player, itemId, tool:GetAttribute("InstanceId"))',
				"local function syncInventory(player, force)",
				"ensureWeaponInstances(player)",
				"Remotes.SyncInventory:FireClient(player, inv)",
				"local function makeToolInstance(player, piece)",
				"if weaponRow and weaponStore then",
				"weaponStore.activeFor(player, itemId, piece.instanceId)",
				'tool:SetAttribute("Rarity", active and active.rarity)',
				'tool.Parent = player:FindFirstChildOfClass("Backpack")',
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
	{
		name = "api.worse: strict removal order over grid entries, consistent with the worst-record rule",
		run = function(s)
			local api = fullApi(s)
			local def = s.items.Get(DAGGER)
			local lowest, highest = nil, nil
			for k = 1, 200 do
				local roll = derive(s, api, DAGGER, k).damageRoll
				lowest = if lowest == nil or roll < lowest then roll else lowest
				highest = if highest == nil or roll > highest then roll else highest
			end
			check(lowest ~= highest, "the sample needs two rolls")
			local function entryOf(record: any?, id: string): any
				local entry: any = { instanceId = id, itemId = DAGGER, quantity = 1, secured = false }
				if record ~= nil then
					for key, value in pairs(api.toAttributes(record, def)) do
						entry[key] = value
					end
				end
				return entry
			end
			local broken = custom(s, DAGGER, "Epic", highest, 1)
			broken.condition.durability = 0
			local garbage = entryOf(custom(s, DAGGER, "Common", lowest, 2), "x")
			garbage.rarity = "Mythic"
			-- Worst first: no or bad attributes (one class), broken, lower rarity, lower roll, better last.
			local order = {
				entryOf(nil, "none"),
				entryOf(broken, "broken"),
				entryOf(custom(s, DAGGER, "Common", lowest, 3), "c-low"),
				entryOf(custom(s, DAGGER, "Common", highest, 4), "c-high"),
				entryOf(custom(s, DAGGER, "Rare", lowest, 5), "rare"),
				entryOf(custom(s, DAGGER, "Epic", lowest, 6), "epic"),
			}
			for i, a in ipairs(order) do
				eq(api.worse(a, a), false, a.instanceId .. " is not worse than itself")
				for j, b in ipairs(order) do
					eq(api.worse(a, b), i < j, a.instanceId .. " vs " .. b.instanceId)
				end
			end
			eq(api.worse(garbage, order[1]), false, "bad attributes equal none")
			eq(api.worse(order[1], garbage), false, "none equals bad attributes")
			eq(api.worse(garbage, order[3]), true, "bad attributes before any valid unit")
			eq(api.worse(order[3], garbage), false, "and never after")
			-- A rule-less item compares equal to everything; so does bad input.
			local wood = { instanceId = "w", itemId = "Wood", quantity = 1, secured = false }
			for _, other in ipairs({ order[1], order[6], wood } :: { any }) do
				eq(api.worse(wood, other), false, "no row left")
				eq(api.worse(other, wood), false, "no row right")
			end
			eq(api.worse(nil, order[1]), false, "nil")
			eq(api.worse(order[1], 5), false, "not a table")
			-- Pure: the entries are untouched.
			check(
				deepEqual(order[3], entryOf(custom(s, DAGGER, "Common", lowest, 3), "c-low")),
				"entry changed"
			)
		end,
	},
	{
		name = "api.worse through the real gate: remove, exchange and deposit take the worst unit; no comparator = old order",
		run = function(s)
			local api = fullApi(s)
			local def = s.items.Get(DAGGER)
			local roll = derive(s, api, DAGGER, 1).damageRoll
			local function attrs(rarity: string, k: number): any
				return (api.toAttributes(custom(s, DAGGER, rarity, roll, k), def))
			end
			local function build(specs: { any }, withWorse: boolean): (any, any)
				local n = 0
				local gate = s.gate.new({
					gridOwner = s.owner,
					gridInventory = s.grid,
					defs = function(itemId: string): any
						return s.items.Items[itemId]
					end,
					newId = function(): string
						n += 1
						return "g" .. n
					end,
					worse = if withWorse then api.worse else nil,
				})
				local player = {}
				local size = s.items.Items[DAGGER]
				local per = math.floor(10 / size.width)
				local entries = {}
				for i, spec in ipairs(specs) do
					table.insert(entries, {
						instanceId = spec.id,
						itemId = DAGGER,
						quantity = 1,
						secured = false,
						x = ((i - 1) % per) * size.width + 1,
						y = math.floor((i - 1) / per) * size.height + 1,
						rotated = false,
						attributes = spec.attributes,
					})
				end
				gate.seed(player, entries)
				return gate, player
			end
			local function commit(gate: any, player: any, planned: any, label: string)
				check(planned, label .. ": planned")
				check(gate.commit(player, planned), label .. ": committed")
			end
			local function carried(gate: any, player: any): { [string]: any }
				local out = {}
				for _, entry in ipairs(gate.store.record(player).entries) do
					if entry.location == "carried" then
						out[entry.instanceId] = entry.attributes or false
					end
				end
				return out
			end
			local function stashed(gate: any, player: any): { [string]: any }
				local out = {}
				for _, entry in ipairs(gate.store.record(player).entries) do
					if entry.location == "stash" then
						out[entry.instanceId] = entry.attributes or false
					end
				end
				return out
			end
			local function ids(map: { [string]: any }): string
				local list = {}
				for id in pairs(map) do
					table.insert(list, id)
				end
				table.sort(list)
				return table.concat(list, ",")
			end
			local mixed = {
				{ id = "u1", attributes = attrs("Rare", 1) },
				{ id = "u2" },
				{ id = "u3", attributes = attrs("Common", 2) },
				{ id = "u4", attributes = attrs("Epic", 3) },
			}
			local all = {
				{ id = "u1", attributes = attrs("Rare", 1) },
				{ id = "u2", attributes = attrs("Common", 2) },
				{ id = "u3", attributes = attrs("Epic", 3) },
			}
			local remove = { kind = "remove", itemId = DAGGER, n = 1 }
			-- Without the comparator: the highest id goes, as before.
			local gate, player = build(mixed, false)
			commit(gate, player, gate.plan(player, remove), "plain remove")
			eq(ids(carried(gate, player)), "u1,u2,u3", "plain: highest id")
			-- With it: no attributes first, then the lower rarity; survivors keep id and attributes.
			gate, player = build(mixed, true)
			commit(gate, player, gate.plan(player, { kind = "remove", itemId = DAGGER, n = 2 }), "remove two")
			local left = carried(gate, player)
			eq(ids(left), "u1,u4", "worst two gone")
			check(deepEqual(left.u1, mixed[1].attributes), "u1 keeps its attributes")
			check(deepEqual(left.u4, mixed[4].attributes), "u4 keeps its attributes")
			-- Exchange (a craft or basket) takes the same unit.
			gate, player = build(all, true)
			commit(gate, player, gate.planExchange(player, { [DAGGER] = 1 }, {}), "exchange")
			eq(ids(carried(gate, player)), "u1,u3", "exchange takes the Common unit")
			gate, player = build(all, false)
			commit(gate, player, gate.planExchange(player, { [DAGGER] = 1 }, {}), "plain exchange")
			eq(ids(carried(gate, player)), "u1,u2", "plain exchange takes the highest id")
			-- Deposit: one `new` line per unit; the worst unit moves with its attributes.
			local request = {
				kind = "deposit",
				itemId = DAGGER,
				quantity = 1,
				chest = { new = { { itemId = DAGGER, quantity = 1 } } },
			}
			gate, player = build(all, true)
			commit(gate, player, gate.planStash(player, request), "deposit")
			local inStash = stashed(gate, player)
			eq(ids(inStash), "u2", "the Common unit is deposited")
			check(deepEqual(inStash.u2, all[2].attributes), "deposited attributes")
			eq(ids(carried(gate, player)), "u1,u3", "the others stay")
			gate, player = build(all, false)
			commit(gate, player, gate.planStash(player, request), "plain deposit")
			eq(ids(stashed(gate, player)), "u3", "plain deposit takes the highest id")
			-- A worn unit is not in the grid and stays.
			gate, player = build(all, true)
			commit(
				gate,
				player,
				gate.planEquipment(player, { equip = { instanceId = "u2", slot = "weapon1" } }),
				"equip"
			)
			commit(gate, player, gate.plan(player, remove), "remove with one worn")
			eq(ids(carried(gate, player)), "u3", "the Rare unit went, the Epic stays")
			eq(gate.worn(player).weapon1.instanceId, "u2", "the worn unit is untouched")
		end,
	},
}

return cases
