--!strict
-- Tests for src/shared/Eldoria/ItemLedger.luau (issue #12, ADR 0027; pure, UNWIRED, no save write). Subject:
-- { IL, LS, GridInventory, EquipmentCore, ItemRules, getItem, items, core, envelope, encode, read, listAll }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "ItemLedger: " .. name, run = run })
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function deepEqual(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b or (a ~= a and b ~= b) -- NaN equals NaN here
	end
	for k, v in pairs(a) do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function collectTables(value: any, seen: { [any]: boolean }): { [any]: boolean }
	if type(value) == "table" and not seen[value] then
		seen[value] = true
		for _, child in pairs(value) do
			collectTables(child, seen)
		end
	end
	return seen
end

local function sharesTable(a: any, b: any): boolean
	local inA = collectTables(a, {})
	for t in pairs(collectTables(b, {})) do
		if inA[t] then
			return true
		end
	end
	return false
end

-- The real modules: a 10 x 6 carried grid and a stash of 20 entries without positions.
local function realRules(s: any, overrides: any?): any
	local deps: any = {
		gridInventory = s.GridInventory,
		equipmentCore = s.EquipmentCore,
		itemRules = s.ItemRules,
		defs = s.getItem,
		containers = {
			carried = { width = 10, height = 6, requirePlaced = true },
			stash = { maxEntries = 20 },
		},
	}
	for k, v in pairs(overrides or {}) do
		deps[k] = v
	end
	return s.IL.makeRules(deps)
end

local function yes(): boolean
	return true
end

local function openRules(): any
	return {
		entry = yes,
		merge = function(from: any): any
			return from.quantity
		end,
		container = yes,
		slots = yes,
	}
end

local function grant(id: string, itemId: string, quantity: number, fields: any?): any
	local op: any = {
		op = "grant",
		instanceId = id,
		itemId = itemId,
		quantity = quantity,
		secured = false,
		location = "stash",
	}
	for k, v in pairs(fields or {}) do
		op[k] = v
	end
	return op
end

local function at(x: number, y: number, more: any?): any
	local fields: any = { location = "carried", x = x, y = y }
	for k, v in pairs(more or {}) do
		fields[k] = v
	end
	return fields
end

local function worn(slot: string): any
	return { location = "equipped", slot = slot }
end

-- Applies and checks what must hold for every accepted batch.
local function accept(s: any, record: any, batch: any, rules: any): (any, any)
	local recordBefore, batchBefore = deepCopy(record), deepCopy(batch)
	local result = s.IL.apply(record, batch, rules)
	if not result.ok then
		error(
			string.format(
				"refused: %s / %s / op %s",
				result.code,
				tostring(result.reason),
				tostring(result.opIndex)
			),
			2
		)
	end
	expect(deepEqual(record, recordBefore) and deepEqual(batch, batchBefore), "input changed")
	expect(not sharesTable(result.record, record), "result shares a table with the record")
	expect(not sharesTable(result.record, batch), "result shares a table with the batch")
	expect(result.record.revision == record.revision + 1, "revision + 1")
	local before, after = s.IL.counts(record), s.IL.counts(result.record)
	expect(before ~= nil and after ~= nil, "counts of both records")
	for id, delta in pairs(result.deltas) do
		expect(delta ~= 0, "zero delta listed")
		before[id] = (before[id] or 0) + delta
		if before[id] == 0 then
			before[id] = nil
		end
	end
	expect(deepEqual(before, after), "counts + deltas")
	return result.record, result.deltas
end

local function reject(s: any, record: any, batch: any, rules: any, code: string, reason: string?): any
	local recordBefore, batchBefore = deepCopy(record), deepCopy(batch)
	local result = s.IL.apply(record, batch, rules)
	expect(result.ok == false, "expected " .. code .. ", was accepted")
	expect(
		result.code == code,
		"expected " .. code .. ", got " .. result.code .. " / " .. tostring(result.reason)
	)
	if reason ~= nil then
		expect(result.reason == reason, "expected reason " .. reason .. ", got " .. tostring(result.reason))
	end
	expect(result.record == nil and result.deltas == nil, "a refusal carries no state")
	expect(deepEqual(record, recordBefore) and deepEqual(batch, batchBefore), "input changed by a refusal")
	return result
end

local function get(record: any, id: string): any
	for _, entry in ipairs(record.entries) do
		if entry.instanceId == id then
			return entry
		end
	end
	return nil
end

local function condition(durability: number): any
	return { rarity = "Rare", durability = durability, maxDurability = 100, rev = 3 }
end

-- A pack with a sword, a cap on the head, a second cap in the grid and stacks in grid and stash.
local function sample(s: any, rules: any): any
	local record = accept(s, s.IL.new(), {
		grant("wood1", "Wood", 6, at(1, 1)),
		grant("wood2", "Wood", 3, at(2, 1)),
		grant("wood3", "Wood", 4, at(3, 1, { secured = true })),
		grant("herb", "BanditCoin", 50),
		grant("cap1", "LeatherCap", 1, worn("head")),
		grant("cap2", "LeatherCap", 1, at(5, 1, { attributes = condition(40) })),
	}, rules)
	return record
end

add("a new record is empty and valid; counts span all locations", function(s)
	local rules = realRules(s)
	local empty = s.IL.new()
	expect(deepEqual(empty, { SchemaVersion = 1, revision = 0, entries = {} }), "empty record")
	expect(s.IL.check(empty, rules).ok, "empty record is valid")
	expect(next(s.IL.counts(empty)) == nil, "no counts")
	local record = sample(s, rules)
	expect(deepEqual(s.IL.counts(record), { Wood = 13, BanditCoin = 50, LeatherCap = 2 }), "counts")
	expect(s.IL.check(record, rules).ok, "sample is valid")
	expect(record.counts == nil, "counts are never stored")
end)

add("grant and consume change counts, zero deltas are omitted", function(s)
	local rules = realRules(s)
	local record = sample(s, rules)
	local nextRecord, deltas = accept(s, record, {
		grant("bread", "Bread", 2),
		{ op = "consume", instanceId = "wood1", quantity = 2 },
		{ op = "consume", instanceId = "wood2", quantity = 3 },
		{ op = "consume", instanceId = "herb", quantity = 1 },
		grant("coin2", "BanditCoin", 1),
	}, rules)
	expect(deepEqual(deltas, { Bread = 2, Wood = -5 }), "deltas")
	expect(get(nextRecord, "wood2") == nil and get(nextRecord, "wood1").quantity == 4, "stacks")
	local _, gone = accept(s, record, { { op = "consume", instanceId = "herb", quantity = 50 } }, rules)
	expect(deepEqual(gone, { BanditCoin = -50 }), "last units")
end)

add("move, equip, unequip and split keep id, secured flag and attributes", function(s)
	local rules = realRules(s)
	local record = accept(s, s.IL.new(), {
		grant("cap", "LeatherCap", 1, at(1, 1, { secured = true, attributes = condition(40) })),
		grant("wood", "Wood", 9, at(4, 1, { secured = true })),
	}, rules)
	local steps: { any } = {
		{ op = "equip", instanceId = "cap", slot = "head" },
		{ op = "unequip", instanceId = "cap", location = "stash" },
		{ op = "move", instanceId = "cap", location = "carried", x = 7, y = 3 },
	} :: { any }
	for _, step in ipairs(steps) do
		local deltas
		record, deltas = accept(s, record, { step }, rules)
		expect(next(deltas) == nil, step.op .. " has no delta")
		local cap = get(record, "cap")
		expect(cap.secured == true and deepEqual(cap.attributes, condition(40)), step.op .. " keeps the item")
		expect(cap.location == step.location or cap.slot == "head", step.op .. " location")
		expect(cap.location == "equipped" or cap.slot == nil, "no slot left behind")
		expect(cap.location == "carried" or cap.x == nil, "no position left behind")
	end
	record = accept(s, record, {
		{
			op = "split",
			instanceId = "wood",
			newInstanceId = "wood-b",
			quantity = 4,
			location = "carried",
			x = 1,
			y = 4,
			rotated = true,
		},
	}, rules)
	expect(get(record, "wood").quantity == 5 and get(record, "wood-b").quantity == 4, "split quantities")
	expect(get(record, "wood-b").secured == true and get(record, "wood-b").rotated == true, "split part")
end)

add("merge fills the target, leaves the rest and ignores the positions", function(s)
	local rules = realRules(s)
	local record = sample(s, rules)
	-- Wood stacks to 10 in the real catalog.
	record = accept(s, record, { { op = "merge", instanceId = "wood2", intoInstanceId = "wood1" } }, rules)
	expect(get(record, "wood1").quantity == 9 and get(record, "wood2") == nil, "whole stack")
	record = accept(s, record, {
		grant("wood4", "Wood", 5),
		{ op = "merge", instanceId = "wood4", intoInstanceId = "wood1" },
	}, rules)
	expect(get(record, "wood1").quantity == 10 and get(record, "wood4").quantity == 4, "rest stays")
	expect(get(record, "wood4").location == "stash" and get(record, "wood1").x == 1, "places stay")
	local full = { { op = "merge", instanceId = "wood4", intoInstanceId = "wood1" } }
	reject(s, record, full, rules, "merge-refused", "full-stack")
	reject(
		s,
		record,
		{ { op = "merge", instanceId = "wood4", intoInstanceId = "wood3" } },
		rules,
		"secured-mismatch"
	)
end)

add("end state: swaps in the grid, into an occupied slot, a full grid and a full stash", function(s)
	local rules = realRules(s)
	local record = sample(s, rules)
	local swapped = accept(s, record, {
		{ op = "move", instanceId = "wood1", location = "carried", x = 2, y = 1 },
		{ op = "move", instanceId = "wood2", location = "carried", x = 1, y = 1 },
	}, rules)
	expect(get(swapped, "wood1").x == 2 and get(swapped, "wood2").x == 1, "grid swap")
	reject(
		s,
		record,
		{ { op = "move", instanceId = "wood1", location = "carried", x = 2, y = 1 } },
		rules,
		"container-refused",
		"blocked"
	)
	-- Fill every free cell, then swap the worn cap with the one in the pack.
	local used: { [string]: boolean } = {}
	for _, entry in ipairs(record.entries) do
		if entry.location == "carried" then
			local def = s.getItem(entry.itemId)
			for x = entry.x, entry.x + def.width - 1 do
				for y = entry.y, entry.y + def.height - 1 do
					used[x .. ":" .. y] = true
				end
			end
		end
	end
	local full, batch = record, {}
	for x = 1, 10 do
		for y = 1, 6 do
			if not used[x .. ":" .. y] then
				table.insert(batch, grant("c" .. x .. "-" .. y, "BanditCoin", 1, at(x, y)))
				if #batch == 16 then
					full = accept(s, full, batch, rules)
					batch = {}
				end
			end
		end
	end
	if #batch > 0 then
		full = accept(s, full, batch, rules)
	end
	reject(s, full, { grant("one", "BanditCoin", 1, at(10, 6)) }, rules, "container-refused", "blocked")
	local result = accept(
		s,
		full,
		{
			{ op = "equip", instanceId = "cap2", slot = "head" },
			{ op = "unequip", instanceId = "cap1", location = "carried", x = 5, y = 1 },
		} :: { any },
		rules
	)
	expect(get(result, "cap2").slot == "head" and get(result, "cap1").x == 5, "slot swap with a full grid")
	reject(s, full, { { op = "equip", instanceId = "cap2", slot = "head" } }, rules, "slot-taken")

	-- A full stash accepts a swap, not one more entry.
	local stash = accept(s, s.IL.new(), { grant("carry", "Bread", 1, at(1, 1)) }, rules)
	for i = 1, 20 do
		stash = accept(s, stash, { grant("s" .. i, "Bread", 1) }, rules)
	end
	local deposit = { op = "move", instanceId = "carry", location = "stash" }
	reject(s, stash, { deposit }, rules, "container-refused", "full")
	accept(
		s,
		stash,
		{ deposit, { op = "move", instanceId = "s1", location = "carried", x = 1, y = 1 } },
		rules
	)
end)

add("an overfull or no longer valid container can be emptied, not filled", function(s)
	local rules = realRules(s, { containers = { carried = { width = 10, height = 6 }, stash = {} } })
	local record = accept(s, s.IL.new(), {
		grant("a", "Bread", 1),
		grant("b", "Bread", 1),
		grant("c", "Bread", 1),
	}, rules)
	local small = realRules(s, {
		containers = { carried = { width = 10, height = 6 }, stash = { maxEntries = 1 } },
	})
	expect(s.IL.check(record, small).ok, "an overfull stash is legal data")
	accept(s, record, { { op = "move", instanceId = "a", location = "carried", x = 1, y = 1 } }, small)
	reject(s, record, { grant("d", "Bread", 1) }, small, "container-refused", "full")
	local noBread = realRules(s, {
		defs = function(id: string): any
			return if id == "Bread" then nil else s.getItem(id)
		end,
	})
	expect(s.IL.check(record, noBread).code == "entry-refused", "check finds the removed item")
	accept(s, record, { { op = "consume", instanceId = "a", quantity = 1 } }, noBread)
end)

add("every operation refuses bad input and changes nothing", function(s)
	local rules = realRules(s)
	local record = sample(s, rules)
	local list: { { any } } = {
		{ { op = "destroy", instanceId = "wood1" }, "bad-op" },
		{ { instanceId = "wood1" }, "bad-op" },
		{ "consume", "bad-op" },
		{ { op = "consume", instanceId = "wood1", quantity = 1, qty = 2 }, "bad-op" },
		{ { op = "move", instanceId = "wood1", location = "stash", secured = true }, "bad-op" },
		{ { op = "move", instanceId = "wood1", location = "stash", attributes = {} }, "bad-op" },
		{ grant("", "Wood", 1), "bad-id" },
		{ grant(string.rep("i", 65), "Wood", 1), "bad-id" },
		{ grant("caf\195\169", "Wood", 1), "bad-id" },
		{ grant("wood1", "Wood", 1), "duplicate-id" },
		{ grant("n", string.rep("i", 65), 1), "bad-item" },
		{ grant("n", "Wood", 0), "bad-quantity" },
		{ grant("n", "Wood", 1.5), "bad-quantity" },
		{ grant("n", "Wood", 0 / 0), "bad-quantity" },
		{ grant("n", "Wood", math.huge), "bad-quantity" },
		{ grant("n", "Wood", 1, { secured = "yes" }), "bad-secured" },
		{ grant("n", "Wood", 1, { location = "bag" }), "bad-location" },
		{ grant("n", "Wood", 1, { slot = "head" }), "bad-slot" },
		{ grant("n", "LeatherCap", 1, { location = "equipped" }), "bad-slot" },
		{
			grant("n", "LeatherCap", 1, { location = "equipped", slot = "head", x = 1, y = 1 }),
			"bad-position",
		},
		{ grant("n", "Wood", 1, { x = 1 }), "bad-position" },
		{ grant("n", "Wood", 1, { rotated = true }), "bad-position" },
		{ grant("n", "Wood", 1, at(0, 1)), "bad-position" },
		{ grant("n", "Wood", 2, { attributes = { durability = 1 } }), "bad-attributes" },
		{ grant("n", "LeatherCap", 1, { attributes = {} }), "bad-attributes" },
		{ grant("n", "Nothing", 1), "entry-refused", "unknown-item" },
		{ grant("n", "Wood", 11), "entry-refused", "bad-quantity" },
		{ grant("n", "Wood", 1, { attributes = { mark = 1 } }), "entry-refused", "stackable-item" },
		{ grant("n", "Bread", 1, { location = "carried" }), "container-refused", "unplaced" },
		{ grant("n", "Bread", 1, { x = 1, y = 1 }), "container-refused", "no-grid" },
		{ grant("n", "Bread", 1, at(11, 1)), "container-refused", "out-of-bounds" },
		{ grant("n", "LeatherCap", 1, worn("chest")), "slots-refused", "wrong_slot" },
		{ grant("n", "LeatherCap", 1, worn("tail")), "slots-refused", "bad_slot" },
		{ { op = "consume", instanceId = "none", quantity = 1 }, "unknown-instance" },
		{ { op = "consume", instanceId = 5, quantity = 1 }, "bad-id" },
		{ { op = "consume", instanceId = "wood1", quantity = 7 }, "bad-quantity" },
		{ { op = "consume", instanceId = "wood1" }, "bad-quantity" },
		{ { op = "consume", instanceId = "wood1", quantity = -1 }, "bad-quantity" },
		{ { op = "move", instanceId = "cap1", location = "stash" }, "equipped" },
		{ { op = "move", instanceId = "wood1", location = "equipped" }, "bad-slot" },
		{ { op = "move", instanceId = "wood1" }, "bad-location" },
		{ { op = "equip", instanceId = "cap2" }, "bad-slot" },
		{ { op = "equip", instanceId = "cap2", slot = "head" }, "slot-taken" },
		{ { op = "equip", instanceId = "wood1", slot = "chest" }, "slots-refused", "not_armor" },
		{ { op = "unequip", instanceId = "cap2", location = "stash" }, "not-equipped" },
		{ { op = "unequip", instanceId = "cap1", location = "stash", x = 1, y = 1 }, "container-refused" },
		{ { op = "merge", instanceId = "wood1", intoInstanceId = "wood1" }, "same-instance" },
		{ { op = "merge", instanceId = "wood1", intoInstanceId = "wood3" }, "secured-mismatch" },
		{ { op = "merge", instanceId = "wood1", intoInstanceId = "herb" }, "item-mismatch" },
		{ { op = "merge", instanceId = "cap1", intoInstanceId = "cap2" }, "equipped" },
		{ { op = "merge", instanceId = "wood1" }, "bad-id" },
	}
	for i, row in ipairs(list) do
		-- Alone, and as the last operation after one that would succeed.
		local result = reject(s, record, { row[1] }, rules, row[2], row[3])
		expect(result.opIndex == nil or result.opIndex == 1, "op index of row " .. i)
		reject(s, record, { grant("first", "Bread", 1), row[1] }, rules, row[2], row[3])
	end
	local function split(fields: any): any
		local op: any =
			{ op = "split", instanceId = "wood1", newInstanceId = "n", quantity = 2, location = "stash" }
		for k, v in pairs(fields) do
			op[k] = v
		end
		return { op }
	end
	reject(s, record, split({ quantity = 6 }), rules, "bad-quantity")
	reject(s, record, split({ quantity = 0 }), rules, "bad-quantity")
	reject(s, record, split({ newInstanceId = "herb" }), rules, "duplicate-id")
	reject(s, record, split({ newInstanceId = "" }), rules, "bad-id")
	reject(s, record, split({ location = "nowhere" }), rules, "bad-location")
	reject(s, record, split({ instanceId = "cap2", quantity = 1 }), rules, "bad-quantity")
	accept(s, record, split({}), rules)
end)

add("unique items never merge and their attributes follow the real condition rules", function(s)
	local rules = realRules(s)
	local function cap(attributes: any): any
		return { grant("n", "LeatherCap", 1, { attributes = attributes }) }
	end
	local empty = s.IL.new()
	local enchanted = condition(0)
	enchanted.enchant = { element = "Fire", charges = 2, maxCharges = 10 }
	enchanted.damageRoll = 14
	local record = accept(s, empty, cap(enchanted), rules)
	expect(deepEqual(get(record, "n").attributes, enchanted), "stored unchanged")
	local over = condition(101)
	reject(s, empty, cap(over), rules, "entry-refused", "bad-condition")
	reject(s, empty, cap({ durability = 5 }), rules, "entry-refused", "bad-condition")
	local withOps = condition(5)
	withOps.ops = "repair:1"
	reject(s, empty, cap(withOps), rules, "entry-refused", "ops-not-stored")
	withOps.ops = { "repair:1" }
	reject(s, empty, cap(withOps), rules, "bad-attributes")
	local noConditions = s.IL.makeRules({
		gridInventory = s.GridInventory,
		equipmentCore = s.EquipmentCore,
		defs = s.getItem,
		containers = { stash = {} },
	})
	reject(s, empty, cap(condition(5)), noConditions, "entry-refused", "bad-condition")
	local pair = accept(s, record, {
		grant("m", "LeatherCap", 1, { attributes = condition(5) }),
		grant("plain", "LeatherCap", 1),
		grant("plain2", "LeatherCap", 1),
	}, rules)
	reject(s, pair, { { op = "merge", instanceId = "m", intoInstanceId = "n" } }, rules, "unique-instance")
	reject(
		s,
		pair,
		{ { op = "merge", instanceId = "m", intoInstanceId = "plain" } },
		rules,
		"unique-instance"
	)
	reject(
		s,
		pair,
		{ { op = "merge", instanceId = "plain", intoInstanceId = "plain2" } },
		rules,
		"merge-refused",
		"full-stack"
	)
	local tooMany: any = {}
	for i = 1, s.IL.MAX_ATTRIBUTE_VALUES + 1 do
		tooMany["k" .. i] = i
	end
	local cyclic: any = {}
	cyclic.self = cyclic
	for _, bad in
		ipairs({
			tooMany,
			cyclic,
			{ [1] = 5 },
			{ ["a-b"] = 1 },
			{ a = 0 / 0 },
			{ a = math.huge },
			{ a = string.rep("x", 65) },
			{ a = "\n" },
			{ a = { b = { c = 1 } } },
			{ a = {} },
			{ a = print },
			"text",
		} :: { any })
	do
		local result = s.IL.apply(empty, cap(bad), rules)
		expect(result.ok == false and result.code == "bad-attributes", "attribute refused")
	end
end)

add("two-handed and ring rules come from the injected EquipmentCore", function(s)
	local shieldId, ringId
	for id, def in pairs(s.items) do
		if def.equipSlot == "offhand" and (shieldId == nil or id < shieldId) then
			shieldId = id
		elseif def.equipSlot == "ring" then
			ringId = id
		end
	end
	expect(shieldId ~= nil and ringId ~= nil, "catalog has a shield and a ring")
	local shield = { grant("shield", shieldId, 1, worn("offhand")) }
	accept(s, s.IL.new(), shield, realRules(s))
	local twoHanded = nil
	for id, def in pairs(s.items) do
		if def.twoHanded == true and (twoHanded == nil or id < twoHanded) then
			twoHanded = id
		end
	end
	local holding = realRules(s, {
		equipContext = function(): any
			return { heldWeaponId = twoHanded }
		end,
	})
	reject(s, s.IL.new(), shield, holding, "slots-refused", "two_handed")
	local rings = { grant("r1", ringId, 1, worn("ring1")), grant("r2", ringId, 1, worn("ring2")) }
	reject(s, s.IL.new(), rings, realRules(s), "slots-refused", "bad_slot")
	local twoRings = s.EquipmentCore.create({ ringSlots = 2 })
	local record = accept(s, s.IL.new(), rings, realRules(s, { equipmentCore = twoRings }))
	local swapped = accept(s, record, {
		{ op = "equip", instanceId = "r1", slot = "ring2" },
		{ op = "equip", instanceId = "r2", slot = "ring1" },
	}, realRules(s, { equipmentCore = twoRings }))
	expect(get(swapped, "r1").slot == "ring2" and get(swapped, "r2").slot == "ring1", "slots swapped")
end)

add("broken rules refuse the batch and cannot change the record", function(s)
	local record = sample(s, realRules(s))
	local batches = {
		entry = { grant("n", "Wood", 1) },
		merge = { { op = "merge", instanceId = "wood2", intoInstanceId = "wood1" } },
		container = { { op = "move", instanceId = "wood1", location = "stash" } },
		slots = { { op = "equip", instanceId = "cap2", slot = "chest" } },
	}
	for name: any, batch in pairs(batches) do
		accept(s, record, batch, openRules())
		local missing = openRules()
		missing[name] = nil
		reject(s, record, batch, missing, "bad-rules", name)
		for _, answer in ipairs({ "raise", "text", "none", "number" }) do
			local rules = openRules()
			rules[name] = function(): any
				if answer == "raise" then
					error("boom")
				elseif answer == "text" then
					return "yes"
				elseif answer == "number" then
					return 1.5
				end
				return nil
			end
			reject(s, record, batch, rules, "rule-error")
		end
		-- A rule that writes to its arguments reaches only copies.
		local vandal = openRules()
		local honest = vandal[name]
		vandal[name] = function(...: any): any
			local answer = honest(...)
			for _, argument in ipairs({ ... }) do
				if type(argument) == "table" then
					for _, entry in ipairs(if argument[1] ~= nil then argument else { argument }) do
						entry.quantity = 999
						entry.secured = true
						if entry.attributes then
							entry.attributes.durability = 999
						end
					end
				end
			end
			return answer
		end
		local clean = accept(s, record, batch, openRules())
		expect(deepEqual(accept(s, record, batch, vandal), clean), name .. " changed the result")
	end
	for _, moved in ipairs({ 0, -1, 4, math.huge }) do
		local rules = openRules()
		rules.merge = function(): any
			return moved
		end
		reject(s, record, batches.merge, rules, "rule-error", "merge")
	end
	for _, rules in ipairs({ false, "rules", {} } :: { any }) do
		reject(s, record, batches.entry, rules, "bad-rules")
		expect(s.IL.check(record, rules).code == "bad-rules", "check without rules")
	end
end)

add("set-attributes replaces the attributes of one unit and nothing else", function(s)
	local rules = realRules(s)
	local record = sample(s, rules)
	for _, id in ipairs({ "cap1", "cap2" }) do -- worn without attributes, carried with some
		local changed = condition(12)
		changed.enchant = { element = "Fire", charges = 2, maxCharges = 10 }
		local after, deltas = accept(s, record, {
			{ op = "set-attributes", instanceId = id, attributes = changed },
		}, rules)
		expect(next(deltas) == nil, "no count changes")
		local expected = deepCopy(record)
		expected.revision += 1
		get(expected, id).attributes = deepCopy(changed)
		expect(deepEqual(after, expected), "only the attributes of " .. id)
	end
	-- The whole map is replaced, not merged; the last write of a batch counts.
	local twice = accept(s, record, {
		{ op = "set-attributes", instanceId = "cap2", attributes = condition(7) },
		{ op = "set-attributes", instanceId = "cap2", attributes = { mark = 1 } },
	}, rules)
	expect(deepEqual(get(twice, "cap2").attributes, { mark = 1 }), "replaced")
	-- It works with other operations on the same entry, and on one that this batch creates.
	local mixed = accept(s, record, {
		{ op = "unequip", instanceId = "cap1", location = "stash" },
		{ op = "set-attributes", instanceId = "cap1", attributes = condition(3) } :: any,
		grant("cap3", "LeatherCap", 1),
		{ op = "set-attributes", instanceId = "cap3", attributes = condition(4) } :: any,
	}, rules)
	expect(get(mixed, "cap1").attributes.durability == 3, "after unequip")
	expect(get(mixed, "cap3").attributes.durability == 4, "after grant")
	-- Nothing moves, so no container is judged: these rules know no carried grid.
	local none = realRules(s, { containers = { stash = {} } })
	accept(s, record, { { op = "set-attributes", instanceId = "cap2", attributes = condition(1) } }, none)
end)

add("set-attributes refuses unknown entries, stacks and bad attributes without a change", function(s)
	local rules = realRules(s)
	local record = accept(s, sample(s, rules), { grant("one", "Wood", 1) }, rules)
	local function set(id: any, attributes: any, more: any?): any
		local op: any = { op = "set-attributes", instanceId = id, attributes = attributes }
		for k, v in pairs(more or {}) do
			op[k] = v
		end
		return op
	end
	local withOps = condition(5)
	withOps.ops = "repair:1"
	for _, row in
		ipairs({
			{ set("none", condition(1)), "unknown-instance" },
			{ set(5, condition(1)), "bad-id" },
			{ set(nil, condition(1)), "bad-id" },
			{ set("wood1", condition(1)), "bad-quantity" },
			{ set("cap2", nil), "bad-attributes" },
			{ set("cap2", {}), "bad-attributes" },
			{ set("cap2", "text"), "bad-attributes" },
			{ set("cap2", { a = 0 / 0 }), "bad-attributes" },
			{ set("cap2", { a = { b = { c = 1 } } }), "bad-attributes" },
			{ set("cap2", setmetatable({ a = 1 }, {})), "bad-attributes" },
			{ set("cap2", condition(1), { quantity = 1 }), "bad-op" },
			{ set("cap2", condition(1), { revision = 1 }), "bad-op" },
			-- The injected rule runs, so state.changed is set.
			{ set("cap2", condition(101)), "entry-refused", "bad-condition" },
			{ set("cap2", withOps), "entry-refused", "ops-not-stored" },
			{ set("one", { mark = 1 }), "entry-refused", "stackable-item" },
		} :: { any })
	do
		reject(s, record, { row[1] }, rules, row[2], row[3])
		reject(s, record, { grant("first", "Bread", 1), row[1] }, rules, row[2], row[3])
	end
	-- An entry that is gone, and one that is unique now.
	reject(s, record, {
		{ op = "consume", instanceId = "cap2", quantity = 1 },
		set("cap2", condition(1)),
	}, rules, "unknown-instance")
	reject(s, record, {
		grant("plain", "LeatherCap", 1),
		set("cap2", condition(1)),
		{ op = "merge", instanceId = "plain", intoInstanceId = "cap2" },
	}, rules, "unique-instance")
end)

add("set-attributes through the store: a second plan is stale, the bulk half refuses it", function(s)
	local rules = realRules(s)
	local store, bulk = s.LS.new({
		ledger = s.IL,
		rules = rules,
		bulkRules = s.IL.makeStashRules(rules, s.getItem),
		newId = function(): string
			return "unused"
		end,
	})
	local cap = grant("cap3", "LeatherCap", 1, { attributes = condition(9) })
	expect(store.restore("p", accept(s, sample(s, rules), { cap }, rules)), "restored")
	local function set(id: string, durability: number): any
		return { { op = "set-attributes", instanceId = id, attributes = condition(durability) } }
	end
	local first, second = store.plan("p", set("cap2", 30)), store.plan("p", set("cap2", 20))
	expect(first ~= nil and second ~= nil, "both planned")
	expect(get(store.record("p"), "cap2").attributes.durability == 40, "a plan stores nothing")
	expect(store.commit("p", first) == true, "first")
	local after = store.record("p")
	local ok, code = store.commit("p", second)
	expect(ok == false and code == "stale" and store.record("p") == after, "second is stale")
	expect(get(after, "cap2").attributes.durability == 30, "the first write stays")
	expect(table.isfrozen(get(after, "cap2").attributes), "frozen like the rest")
	for _, id in ipairs({ "cap1", "cap2", "cap3" }) do -- worn, carried, stashed
		local done, refusal, _, opIndex = bulk.apply("p", set(id, 5))
		expect(done == false and refusal == "not-stash" and opIndex == 1, "bulk refuses " .. id)
	end
	expect(store.record("p") == after, "bulk changed nothing")
end)

add("an attribute rule applies only to its own item; without one attributes stay structural", function(s)
	local function capRule(attributes: any): (boolean, string?)
		if attributes.damageRoll ~= nil then
			attributes.damageRoll = 999 -- reaches only a copy
			return false, "no-roll"
		end
		return true
	end
	local rules = realRules(s, { attributeRules = { LeatherCap = capRule } })
	local rolled = condition(5)
	rolled.damageRoll = 14
	local function granted(id: string, attributes: any?): any
		return { grant("n", id, 1, { attributes = attributes }) }
	end
	reject(s, s.IL.new(), granted("LeatherCap", rolled), rules, "entry-refused", "no-roll")
	accept(s, s.IL.new(), granted("IronSword", rolled), rules)
	accept(s, s.IL.new(), granted("LeatherCap", rolled), realRules(s))
	-- Attributes stay optional: the rule is not asked without them.
	local plain = accept(s, s.IL.new(), granted("LeatherCap"), rules)
	reject(
		s,
		plain,
		{ { op = "set-attributes", instanceId = "n", attributes = rolled } },
		rules,
		"entry-refused",
		"no-roll"
	)
	-- check asks it too, reading alone does not.
	local stored = accept(s, s.IL.new(), granted("LeatherCap", rolled), realRules(s))
	expect(s.IL.check(stored, rules).reason == "no-roll", "check")
	expect(s.IL.counts(stored) ~= nil, "counts stay structural")
	for _, bad in ipairs({ 5, { LeatherCap = true } } :: { any }) do
		expect(not pcall(realRules, s, { attributeRules = bad }), "wrong deps assert")
	end
end)

add("attributes named like the own fields of a grid entry are refused in every location", function(s)
	local rules = realRules(s)
	local places: { [string]: any } = { carried = at(1, 1), worn = worn("head"), chest = {} }
	for key, value in pairs({ instanceId = "x", itemId = "Wood", quantity = 2, secured = true } :: any) do
		local attributes: any = condition(5)
		attributes[key] = value
		expect(s.IL.attributesValid(attributes), "the shape alone is fine")
		local set = { { op = "set-attributes", instanceId = "n", attributes = attributes } }
		for _, place in pairs(places) do
			local fields = table.clone(place)
			local plain = accept(s, s.IL.new(), { grant("n", "LeatherCap", 1, fields) }, rules)
			reject(s, plain, set, rules, "entry-refused", "reserved-attribute")
			fields.attributes = attributes
			local batch = { grant("n", "LeatherCap", 1, fields) }
			reject(s, s.IL.new(), batch, rules, "entry-refused", "reserved-attribute")
			local stored = accept(s, s.IL.new(), batch, openRules())
			expect(s.IL.check(stored, rules).reason == "reserved-attribute", "check")
		end
		local arrival = { grant("n", "LeatherCap", 1, { attributes = attributes }) }
		local stashRules = s.IL.makeStashRules(rules, s.getItem)
		reject(s, s.IL.new(), arrival, stashRules, "entry-refused", "reserved-attribute")
	end
end)

add("batch limits and ids that are used twice", function(s)
	local rules = openRules()
	local record = s.IL.new()
	local batch: { any } = {}
	for i = 1, 16 do
		batch[i] = grant("g" .. i, "Item" .. i, 1)
	end
	accept(s, record, batch, rules)
	batch[17] = grant("g17", "Item17", 1)
	reject(s, record, batch, rules, "bad-batch")
	local sparse: any = { [1] = grant("a", "Wood", 1), [3] = grant("b", "Wood", 1) }
	for _, bad in ipairs({ {}, sparse, { op = "grant" }, "batch", 5, false } :: { any }) do
		reject(s, record, bad, rules, "bad-batch")
	end
	expect(s.IL.apply(record, nil, rules).code == "bad-batch", "no batch")
	reject(s, record, { grant("a", "Wood", 1), grant("a", "Wood", 1) }, rules, "duplicate-id")
	-- An id consumed earlier in the same batch stays taken.
	reject(s, record, {
		grant("a", "Wood", 1),
		{ op = "consume", instanceId = "a", quantity = 1 },
		grant("a", "Wood", 1),
	}, rules, "duplicate-id")
end)

add(
	"the limits: 16 stays the default, 256 live, 2048 for the system, only when asked for, never more",
	function(s)
		local rules, IL = openRules(), s.IL
		expect(IL.MAX_OPS == 16 and IL.LIVE_MAX_OPS == 256, "the two limits")
		local function batch(n: number): any
			local ops = {}
			for i = 1, n do
				ops[i] = grant("g" .. i, "Item" .. i, 1)
			end
			return ops
		end
		local record = IL.new()
		local before = deepCopy(record)
		local function code(n: number, limit: any): any
			local result = IL.apply(record, batch(n), rules, limit)
			expect(deepEqual(record, before), "input changed")
			expect(result.ok or result.record == nil, "a refusal carries no state")
			return if result.ok then #result.record.entries else result.code
		end
		expect(code(16, nil) == 16 and code(17, nil) == "bad-batch", "default limit")
		expect(code(256, IL.LIVE_MAX_OPS) == 256, "256 with the live limit")
		expect(code(257, IL.LIVE_MAX_OPS) == "bad-batch", "257 with the live limit")
		expect(code(3, 3) == 3 and code(4, 3) == "bad-batch", "a smaller limit")
		-- The system limit: a full record in and out again.
		expect(IL.MAX_BULK_OPS == 2 * IL.MAX_ENTRIES and IL.MAX_BULK_OPS == 2048, "system limit")
		local full = batch(IL.MAX_ENTRIES)
		for i = 1, IL.MAX_ENTRIES do
			table.insert(full, { op = "consume", instanceId = "g" .. i, quantity = 1 })
		end
		local emptied = IL.apply(record, full, rules, IL.MAX_BULK_OPS)
		expect(emptied.ok and #emptied.record.entries == 0, "2048 with the system limit")
		expect(IL.apply(record, full, rules, IL.LIVE_MAX_OPS).code == "bad-batch", "2048 with the live limit")
		table.insert(full, grant("last", "Item1", 1))
		expect(IL.apply(record, full, rules, IL.MAX_BULK_OPS).code == "bad-batch", "2049")
		for _, limit in ipairs({ 2049, 10000, math.huge, 0, -1, 1.5, 0 / 0, "16", {}, false } :: { any }) do
			expect(code(1, limit) == "bad-limit", "limit " .. tostring(limit))
		end
	end
)

add("limits: entries, sum per item, revision and size", function(s)
	local rules = openRules()
	local IL = s.IL
	local longest = string.rep("/", 60)
	local function bigRecord(n: number, attributes: any?): any
		local entries = {}
		for i = 1, n do
			entries[i] = {
				instanceId = longest .. string.format("%04d", i),
				itemId = string.rep('"', 64),
				quantity = 1,
				secured = false,
				location = "equipped",
				slot = "s" .. string.rep("a", 27) .. string.format("%04d", i),
				attributes = deepCopy(attributes),
			}
		end
		return { SchemaVersion = 1, revision = 4, entries = entries }
	end
	-- 1024 of the largest entries without attributes stay in the size budget.
	local full = bigRecord(1024)
	expect(IL.check(full, rules).ok, "1024 longest entries fit")
	expect(#s.encode(full) <= IL.MAX_RECORD_CHARS, "the real JSON is inside the budget")
	reject(s, full, { grant("one-more", "Wood", 1) }, rules, "too-many-entries")
	accept(s, full, {
		{ op = "consume", instanceId = longest .. "0001", quantity = 1 },
		grant("one-more", "Wood", 1),
	}, rules)
	expect(IL.check(bigRecord(1025), rules).code == "malformed-record", "1025 stored entries")
	local heavy = {}
	for i = 1, 24 do
		heavy["k" .. i] = string.rep("x", 64)
	end
	local tooLarge = IL.check(bigRecord(1024, heavy), rules)
	expect(tooLarge.code == "malformed-record" and tooLarge.reason == "record-too-large", "size budget")
	local last = IL.new()
	local refused = nil
	for i = 1, 1024 do
		local result = IL.apply(last, { grant("h" .. i, "Relic", 1, { attributes = heavy }) }, rules)
		if not result.ok then
			refused = result.code
			break
		end
		last = result.record
		if i == 1 then
			-- Jump close to the limit instead of applying hundreds of batches.
			for k = 1, 120 do
				local entry = deepCopy(last.entries[1])
				entry.instanceId = "j" .. k
				table.insert(last.entries, entry)
			end
		end
	end
	expect(refused == "record-too-large", "a grant beyond the budget: " .. tostring(refused))
	-- The budget is derived from the envelope limit and the share of the transaction section.
	expect(
		IL.MAX_RECORD_CHARS == (s.envelope.MAX_BYTES - s.core.SECTION_SHARE_CHARS) / 2,
		"budget derivation"
	)
	expect(IL.MAX_COUNT == s.core.MAX_COUNT and IL.MAX_ID_LENGTH == s.core.MAX_ID_LENGTH, "core limits")
	expect(IL.MAX_OPS == s.core.MAX_DELTA_LINES_CEILING, "one delta line per operation")

	local record = accept(s, IL.new(), { grant("a", "Wood", 999999999), grant("b", "Wood", 1) }, rules)
	expect(IL.counts(record).Wood == 1000000000, "exactly the limit")
	reject(s, record, { grant("c", "Wood", 1) }, rules, "quantity-overflow")
	accept(s, record, { grant("c", "Wood", 1), { op = "consume", instanceId = "b", quantity = 1 } }, rules)
	reject(s, record, { grant("c", "Stone", 1000000001) }, rules, "bad-quantity")
	record.revision = 2 ^ 52
	reject(s, record, { grant("c", "Stone", 1) }, rules, "revision-overflow")
end)

add("garbage records are refused, never repaired and never raise", function(s)
	local rules = realRules(s)
	local good = sample(s, rules)
	local function changed(edit: (any) -> ()): any
		local copy = deepCopy(good)
		edit(copy)
		return copy
	end
	local cyclic: any = {}
	cyclic.entries = cyclic
	local trap = setmetatable({}, {
		__index = function()
			error("trap")
		end,
	})
	local list: { any } = {
		false,
		5,
		"record",
		{},
		cyclic,
		trap,
		changed(function(r)
			r.SchemaVersion = 2
		end),
		changed(function(r)
			r.SchemaVersion = nil
		end),
		changed(function(r)
			r.revision = -1
		end),
		changed(function(r)
			r.revision = 0 / 0
		end),
		changed(function(r)
			r.counts = {}
		end),
		changed(function(r)
			r.entries = nil
		end),
		changed(function(r)
			r.entries.extra = true
		end),
		changed(function(r)
			r.entries[2] = nil
		end),
		changed(function(r)
			r.entries[2] = 7
		end),
		changed(function(r)
			r.entries[2] = trap
		end),
		changed(function(r)
			r.entries[2].instanceId = "wood1"
		end),
		changed(function(r)
			r.entries[2].note = "unknown field"
		end),
		changed(function(r)
			r.entries[2].rotated = nil
		end),
		changed(function(r)
			r.entries[2].quantity = 0
		end),
		changed(function(r)
			r.entries[2].secured = nil
		end),
		changed(function(r)
			r.entries[6].location = "equipped"
			r.entries[6].slot = "head"
			r.entries[6].x, r.entries[6].y, r.entries[6].rotated = nil, nil, nil
		end),
		changed(function(r)
			r.entries[6].attributes.deep = { a = { b = 1 } }
		end),
		changed(function(r)
			r.entries[1].quantity = 1000000000
		end),
	}
	for i, record in ipairs(list) do
		for _, result in ipairs({
			s.IL.apply(record, { grant("n", "Bread", 1) }, rules),
			s.IL.check(record, rules),
		}) do
			expect(result.ok == false and result.record == nil, "garbage " .. i .. " accepted")
			expect(
				result.code == "malformed-record" or result.code == "unsupported-version",
				"garbage " .. i .. ": " .. result.code
			)
		end
		local counts, code = s.IL.counts(record)
		expect(counts == nil and type(code) == "string", "no counts of garbage " .. i)
	end
	expect(s.IL.apply(nil, nil, nil).ok == false and s.IL.check(nil, nil).ok == false, "nothing at all")
	expect(s.IL.counts(nil) == nil, "counts of nothing")
	expect(s.IL.check(good, rules).ok, "the source record is still good")
end)

add("check reports a stored record that breaks a rule", function(s)
	local rules = realRules(s)
	local function code(edit: (any) -> ()): string
		local record = sample(s, rules)
		edit(record)
		local result = s.IL.check(record, rules)
		return tostring(result.code) .. "/" .. tostring(result.reason)
	end
	expect(code(function(r)
		get(r, "wood1").x = 2
	end) == "container-refused/blocked", "overlap")
	expect(code(function(r)
		get(r, "wood1").quantity = 11
	end) == "entry-refused/bad-quantity", "stack size")
	expect(code(function(r)
		get(r, "cap1").slot = "feet"
	end) == "slots-refused/wrong_slot", "slot")
end)

add("random batches conserve items: only grant and consume change a count (seeded)", function(s)
	local rules = realRules(s, {
		containers = { carried = { width = 10, height = 6 }, stash = { maxEntries = 30 } },
	})
	local items = { "Wood", "Bread", "BanditCoin", "LeatherCap", "WolfPelt" }
	local kinds = { "grant", "consume", "move", "equip", "unequip", "split", "merge", "set-attributes" }
	local accepted, refused = 0, 0
	local seenKinds: { [string]: number } = {}
	for seed = 1, 12 do
		local state = seed * 7919
		local function random(n: number): number
			state = (state * 48271) % 2147483647
			return state % n + 1
		end
		local record, serial = s.IL.new(), 0
		for _ = 1, 120 do
			-- Ids and flags of what exists before the batch, to compare afterwards.
			local ids: { string } = {}
			local before: { [string]: any } = {}
			for _, entry in ipairs(record.entries) do
				table.insert(ids, entry.instanceId)
				before[entry.instanceId] = deepCopy(entry)
			end
			local function any(): string
				return if #ids > 0 then ids[random(#ids)] else "none"
			end
			local batch, expected, securedDelta = {}, {} :: { [string]: number }, 0
			local written: { [string]: any } = {}
			for i = 1, random(4) do
				local kind = kinds[random(#kinds)]
				serial += 1
				local op: any = { op = kind, instanceId = any() }
				if kind == "grant" then
					op.instanceId = "e" .. seed .. "-" .. serial
					op.itemId = items[random(#items)]
					op.quantity = if op.itemId == "LeatherCap" then 1 else random(6)
					op.secured = random(3) == 1
					if op.itemId == "LeatherCap" then
						op.attributes = condition(random(100))
					end
					expected[op.itemId] = (expected[op.itemId] or 0) + op.quantity
					securedDelta += if op.secured then op.quantity else 0
				elseif kind == "consume" then
					op.quantity = random(3)
					local entry = before[op.instanceId]
					if entry ~= nil then
						expected[entry.itemId] = (expected[entry.itemId] or 0) - op.quantity
						securedDelta -= if entry.secured then op.quantity else 0
					end
				elseif kind == "equip" then
					op.slot = "head"
				elseif kind == "split" then
					op.newInstanceId = "e" .. seed .. "-" .. serial
					op.quantity = random(3)
				elseif kind == "merge" then
					op.intoInstanceId = any()
				elseif kind == "set-attributes" then
					op.attributes = condition(random(100))
					written[op.instanceId] = op.attributes
				end
				if kind == "grant" or kind == "move" or kind == "unequip" or kind == "split" then
					op.location = if random(2) == 1 then "stash" else "carried"
					if op.location == "carried" then
						op.x, op.y, op.rotated = random(10), random(6), random(2) == 1
					end
				end
				batch[i] = op
			end
			local copy = deepCopy(record)
			local result = s.IL.apply(record, batch, rules)
			expect(deepEqual(record, copy), "input changed")
			if result.ok then
				accepted += 1
				for _, op in ipairs(batch) do
					seenKinds[op.op] = (seenKinds[op.op] or 0) + 1
				end
				for id, n in pairs(expected) do
					expect((result.deltas[id] or 0) == n, "delta of " .. id)
				end
				for id in pairs(result.deltas) do
					expect((expected[id] or 0) ~= 0, "unexpected delta of " .. id)
				end
				expect(result.record.revision == record.revision + 1, "revision")
				expect(s.IL.check(result.record, rules).ok, "accepted record passes check")
				local securedChange = 0
				for _, entry in ipairs(record.entries) do
					securedChange -= if entry.secured then entry.quantity else 0
				end
				for _, entry in ipairs(result.record.entries) do
					securedChange += if entry.secured then entry.quantity else 0
					local old = before[entry.instanceId]
					if old ~= nil then
						expect(old.itemId == entry.itemId and old.secured == entry.secured, "identity")
						expect(
							deepEqual(written[entry.instanceId] or old.attributes, entry.attributes),
							"attributes"
						)
					end
				end
				expect(securedChange == securedDelta, "secured units conserved")
				record = result.record
			else
				refused += 1
			end
		end
	end
	expect(accepted > 200 and refused > 200, string.format("coverage: %d / %d", accepted, refused))
	for _, kind in ipairs(kinds) do
		expect((seenKinds[kind] or 0) > 0, "no accepted " .. kind)
	end
end)

add("the deltas of a batch run through the real transaction core to the same value", function(s)
	local core = s.core
	local rules = realRules(s)
	local now = 1700000000
	local section, record = core.newSection(), sample(s, rules)
	local seed = 11
	local function commit(batch: any)
		local result = s.IL.apply(record, batch, rules)
		expect(result.ok, "ledger refused")
		local mint, sink = {}, {}
		for id, delta in pairs(result.deltas) do
			if delta > 0 then
				mint[id] = delta
			else
				sink[id] = -delta
			end
		end
		local tx = core.generateTxId(now, function(n: number): number
			seed = (seed * 48271) % 2147483647
			return seed % n + 1
		end)
		expect(tx.ok, "tx id")
		local applied = core.applyAtomic(section, core.newValue(s.IL.counts(record), record.revision), {
			txId = tx.txId,
			participantKey = "p1",
			expectedRevision = record.revision,
			epoch = 1,
			heldEpoch = 1,
			now = now,
			terms = {
				SchemaVersion = 1,
				kind = "a",
				createdAt = now,
				participants = { p1 = { role = "both", deltas = result.deltas } },
				mint = if next(mint) then { authority = "craft", amounts = mint } else nil,
				sink = if next(sink) then { authority = "craft", amounts = sink } else nil,
			},
		})
		expect(applied.ok, "core refused: " .. tostring(applied.reason))
		expect(applied.value.revision == result.record.revision, "same revision")
		expect(deepEqual(applied.value.counts, s.IL.counts(result.record)), "same counts")
		section, record = applied.section, result.record
	end
	-- Crafting: material out, product in.
	commit({
		{ op = "consume", instanceId = "wood1", quantity = 6 },
		{ op = "consume", instanceId = "herb", quantity = 50 },
		grant("bread", "Bread", 2),
	})
	-- 16 operations on 16 items are the largest delta map the core accepts.
	local ids: { string } = {}
	for id in pairs(s.items) do
		table.insert(ids, id)
	end
	table.sort(ids)
	local batch = {}
	for i = 1, 16 do
		batch[i] = grant("many" .. i, ids[i], 1)
	end
	commit(batch)
	expect(#section.applied == 2, "two op records")
end)

add("source guard: pure, used only by the store, the translator, the gate and the Port", function(s)
	local path = "src/shared/Eldoria/ItemLedger.luau"
	local text = s.read(path)
	for _, needle in ipairs({
		"require(",
		"game:",
		"GetService",
		"DataStore",
		"Async",
		"task.",
		"Instance.new",
	}) do
		expect(not string.find(text, needle, 1, true), "must not contain " .. needle)
	end
	-- ADR 0027 slice 3b: the Port wires it; the store, the translator and the gate describe or use its operations.
	local allowed: { [string]: boolean } = {
		[path] = true,
		["src/server/EldoriaSurvivorCorePort.luau"] = true,
		["src/shared/Eldoria/InventoryGate.luau"] = true,
		["src/server/LedgerStore.luau"] = true,
		["src/server/LedgerGridOps.luau"] = true,
	}
	local scanned, seen = 0, 0
	for _, other in ipairs(s.listAll("src")) do
		scanned += 1
		if allowed[other] then
			seen += 1
		else
			expect(not string.find(s.read(other), "ItemLedger", 1, true), other .. " names it")
		end
	end
	expect(seen == 5, "all allowed files exist")
	expect(scanned > 50, "scan covered src")
end)

add("an entry that enters the stash goes to the end, like a new one; the others keep their order", function(s)
	local IL = s.IL
	local rules = openRules()
	local ops = {}
	for i, location in ipairs({ "carried", "stash", "carried", "stash" }) do
		ops[i] = grant("g" .. i, "Item" .. i, 1)
		ops[i].location = location
	end
	local record = IL.apply(IL.new(), ops, rules).record
	local function order(moves: { any }): string
		local result = IL.apply(record, moves, rules)
		expect(result.ok, tostring(result.code) .. " " .. tostring(result.reason))
		local ids = {}
		for _, entry in ipairs(result.record.entries) do
			table.insert(ids, entry.instanceId)
		end
		return table.concat(ids, " ")
	end
	local into = { op = "move", instanceId = "g1", location = "stash" }
	expect(order({ into }) == "g2 g3 g4 g1", "to the end")
	expect(order({ into, grant("g5", "Item5", 1) }) == "g2 g3 g4 g1 g5", "in the order of the operations")
	expect(order({ { op = "move", instanceId = "g2", location = "carried" } }) == "g1 g2 g3 g4", "out: kept")
end)

return cases
