--!strict
-- Tests for src/shared/Eldoria/EquipmentCore.luau (S1, pure, unwired) and the Armor items in ItemData.
-- Subject: { core, catalog, adapter, schema, read }.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string?)
	assert(condition, message or "assertion failed")
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local function deepEqual(a: any, b: any): boolean
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function snapshot(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = snapshot(x)
	end
	return out
end

local ARMOR_IDS = {
	"LeatherCap",
	"IronHelm",
	"LeatherJerkin",
	"PaddedTrousers",
	"TravelBoots",
	"LeatherGloves",
	"CopperRing",
	"WardAmulet",
	"WoodenShield",
}

local function entry(id: string, itemId: string, extras: any?): any
	return { instanceId = id, itemId = itemId, extras = extras }
end

local function equipOk(core: any, state: any, defs: any, e: any, slot: string?): any
	local plan, code = core.planEquip(state, defs, e, slot)
	check(plan ~= false, "planEquip failed: " .. tostring(code))
	return plan
end

local cases: { Case } = {
	{
		name = "Equipment: ItemData Armor items are valid and complete",
		run = function(s)
			local items = s.catalog.Items
			local seenSlots: { [string]: boolean } = {}
			local n = 0
			for id, def in items do
				if def.Type == "Armor" then
					n += 1
					check(type(def.armor) == "number" and def.armor > 0 and def.armor < 100, "armor " .. id)
					check(s.core.CATEGORY_SLOTS[def.equipSlot] ~= nil, "equipSlot " .. id)
					check(def.maxStack == 1, "armor never stacks " .. id)
					check(def.tradeable == true, "tradeable default " .. id)
					check(
						def.rarity == "Common" or def.rarity == "Uncommon" or def.rarity == "Rare",
						"rarity " .. id
					)
					check(def.width >= 1 and def.height >= 1, "footprint " .. id)
					check(
						def.Damage == nil and def.HarvestBonus == nil and def.weaponType == nil,
						"no tool fields " .. id
					)
					check(typeof(def.Color) == "Color3", "colour " .. id)
					seenSlots[def.equipSlot] = true
				end
			end
			check(n == 9, "nine armor items, got " .. n)
			check(count(seenSlots) == 8, "all eight categories covered")
			local fp = s.catalog.FootprintDefaults
			local function dims(id: string): string
				return items[id].width .. "x" .. items[id].height
			end
			check(dims("LeatherCap") == fp.helmet.width .. "x" .. fp.helmet.height)
			check(dims("LeatherJerkin") == "2x3" and dims("PaddedTrousers") == "2x3")
			check(dims("TravelBoots") == "2x2" and dims("LeatherGloves") == "2x2")
			check(dims("CopperRing") == "1x1" and dims("WardAmulet") == "1x1")
			check(dims("WoodenShield") == "2x4")
		end,
	},
	{
		name = "Equipment: hotbar and Tool materialisation ignore Armor, adapter gives no weapon fields",
		run = function(s)
			local defs = s.adapter.toItemDefs(s.catalog.Items)
			local byId: { [string]: any } = {}
			for _, d in defs do
				byId[d.id] = d
			end
			for _, id in ARMOR_IDS do
				check(s.adapter.weaponFields(s.catalog.Items[id]) == nil, "no weapon fields " .. id)
				local d = byId[id]
				check(d ~= nil and d.eldoriaType == "Armor" and d.weaponKind == nil, "adapter def " .. id)
				check(d.toolType == nil, "no toolType " .. id)
			end
			local hotbar = s.read("src/server/EldoriaHotbar.server.luau")
			check(string.find(hotbar, 'data.Type == "Tool" and count > 0', 1, true), "hotbar owned filter")
			check(string.find(hotbar, 'data ~= nil and data.Type == "Tool"', 1, true), "hotbar owns filter")
			local server = s.read("src/server/EldoriaServer.server.luau")
			check(string.find(server, 'not data or data.Type ~= "Tool"', 1, true), "makeToolInstance guard")
			check(string.find(server, 'elseif data.Type == "Tool" then', 1, true), "UseItem Tool branch")
			-- Armor is not a counter/achievement vocabulary source.
			local vocab = s.adapter.counterVocabulary(s.catalog.Items, s.catalog.Recipes, {})
			for _, id in ARMOR_IDS do
				check(vocab["gathers_" .. id] == nil and vocab["uses_" .. id] == nil, "vocab " .. id)
			end
		end,
	},
	{
		name = "Equipment: new state is empty and canEquip accepts a matching item",
		run = function(s)
			local c = s.core
			local state = c.new()
			check(next(state.slots) == nil)
			local ok, code = c.canEquip(state, s.catalog.Items, entry("i1", "IronHelm"), nil)
			check(ok == true and code == nil)
			check((c.canEquip(state, s.catalog.Items, entry("i1", "IronHelm"), "head")))
			check(c.totalArmor(state, s.catalog.Items) == 0)
		end,
	},
	{
		name = "Equipment: slot mismatch, bad slot, not armor, quantity and invalid entries",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			local st = c.new()
			local function code(e: any, slot: any): string?
				local ok, why = c.canEquip(st, defs, e, slot)
				check(ok == false)
				return why
			end
			check(code(entry("i1", "IronHelm"), "chest") == "wrong_slot")
			check(code(entry("i1", "IronHelm"), "ring2") == "bad_slot")
			check(code(entry("i1", "IronHelm"), 5) == "bad_slot")
			check(code(entry("i1", "CopperRing"), "neck") == "wrong_slot")
			check(code(entry("i1", "OldSword"), nil) == "not_armor")
			check(code(entry("i1", "Wood"), "head") == "not_armor")
			check(code(entry("i1", "NoSuchItem"), nil) == "not_armor")
			check(code({ instanceId = "i1", itemId = "IronHelm", quantity = 2 }, nil) == "quantity")
			check(code({ instanceId = "i1", itemId = "IronHelm", quantity = 0 }, nil) == "quantity")
			check(code({ instanceId = "i1", itemId = "IronHelm", quantity = 0 / 0 }, nil) == "quantity")
			check(c.canEquip(st, defs, { instanceId = "i1", itemId = "IronHelm", quantity = 1 }, nil))
			check(code(nil, nil) == "invalid")
			check(code({ itemId = "IronHelm" }, nil) == "invalid")
			check(code({ instanceId = "", itemId = "IronHelm" }, nil) == "invalid")
			check(code({ instanceId = "i1" }, nil) == "invalid")
			local ok, why = c.canEquip(nil :: any, defs, entry("i1", "IronHelm"), nil)
			check(ok == false and why == "invalid")
			-- a def with a non-numeric / negative armor is not armor
			local bad = { Weird = { Type = "Armor", equipSlot = "head", armor = -1 } }
			local ok2, why2 = c.canEquip(st, bad, entry("i1", "Weird"), nil)
			check(ok2 == false and why2 == "not_armor")
			local plan, why3 = c.planEquip(st, defs, entry("i1", "IronHelm"), "chest")
			check(plan == false and why3 == "wrong_slot")
		end,
	},
	{
		name = "Equipment: auto-pick, ring goes to ring1 and a second ring swaps it",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			local p1 = equipOk(c, c.new(), defs, entry("r1", "CopperRing"), nil)
			check(p1.state.slots.ring1.instanceId == "r1" and p1.displaced == nil)
			check(c.SLOT_ORDER[7] == "ring1" and table.find(c.SLOT_ORDER, "ring2") == nil)
			local p2 = equipOk(c, p1.state, defs, entry("r2", "CopperRing"), nil)
			check(p2.displaced ~= nil and p2.displaced.instanceId == "r1")
			check(p2.state.slots.ring1.instanceId == "r2")
			local shield = equipOk(c, c.new(), defs, entry("s1", "WoodenShield"), nil)
			check(shield.state.slots.offhand.itemId == "WoodenShield")
			local boots = equipOk(c, c.new(), defs, entry("b1", "TravelBoots"), "feet")
			check(boots.state.slots.feet.instanceId == "b1")
		end,
	},
	{
		name = "Equipment: swap returns the displaced entry with the same instanceId and extras",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			local extrasA = { wear = 7, nested = { charges = { 1, 2, 3 } }, tag = "a" }
			local first = equipOk(c, c.new(), defs, entry("h1", "LeatherCap", extrasA), "head")
			local second = equipOk(c, first.state, defs, entry("h2", "IronHelm", { wear = 1 }), nil)
			check(second.displaced ~= nil)
			check(second.displaced.instanceId == "h1" and second.displaced.itemId == "LeatherCap")
			check(deepEqual(second.displaced.extras, extrasA), "extras identical in content")
			check(second.displaced.extras ~= extrasA, "extras are a copy")
			check(second.displaced.extras.nested ~= extrasA.nested, "deep copy")
			check(second.state.slots.head.instanceId == "h2" and count(second.state.slots) == 1)
			-- mutating the caller's tables afterwards cannot reach the state
			extrasA.wear = 99
			check(first.state.slots.head.extras.wear == 7)
			-- same instance cannot be equipped twice
			local ok, why = c.canEquip(second.state, defs, entry("h2", "IronHelm"), nil)
			check(ok == false and why == "invalid")
			local ok2, why2 = c.canEquip(second.state, defs, entry("h2", "LeatherJerkin"), nil)
			check(ok2 == false and why2 == "invalid")
		end,
	},
	{
		name = "Equipment: unequip returns the entry, empty and bad slot are refused",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			local st = equipOk(c, c.new(), defs, entry("c1", "LeatherJerkin", { wear = 3 }), nil).state
			local plan, code = c.planUnequip(st, "chest")
			check(plan ~= false and code == nil)
			check(plan.entry.instanceId == "c1" and plan.entry.extras.wear == 3)
			check(next(plan.state.slots) == nil and st.slots.chest ~= nil, "input untouched")
			local p2, c2 = c.planUnequip(c.new(), "chest")
			check(p2 == false and c2 == "empty")
			local p3, c3 = c.planUnequip(st, "ring2")
			check(p3 == false and c3 == "bad_slot")
			local p4, c4 = c.planUnequip(st, nil :: any)
			check(p4 == false and c4 == "bad_slot")
			local p5, c5 = c.planUnequip(nil :: any, "chest")
			check(p5 == false and c5 == "invalid")
		end,
	},
	{
		name = "Equipment: functions never mutate their input state or entry",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			local st = c.new()
			st = equipOk(c, st, defs, entry("h1", "LeatherCap", { wear = 1 }), nil).state
			st = equipOk(c, st, defs, entry("c1", "LeatherJerkin", { list = { 1, 2 } }), nil).state
			local before = snapshot(st)
			local e = entry("h2", "IronHelm", { wear = 2 })
			local entryBefore = snapshot(e)
			local plan = equipOk(c, st, defs, e, nil)
			check(deepEqual(st, before), "planEquip mutated state")
			check(deepEqual(e, entryBefore), "planEquip mutated entry")
			check(plan.state ~= st and plan.state.slots ~= st.slots, "new state object")
			check(plan.state.slots.chest ~= st.slots.chest, "entries are copied")
			c.planUnequip(st, "head")
			c.canEquip(st, defs, e, nil)
			c.totalArmor(st, defs, function()
				return 2
			end)
			c.serialize(st)
			c.get(st, "head")
			check(deepEqual(st, before), "other functions mutated state")
			local got = c.get(st, "chest")
			got.extras.list[1] = 99
			check(st.slots.chest.extras.list[1] == 1, "get returns a copy")
		end,
	},
	{
		name = "Equipment: totalArmor sums, scales by statMultiplier and is safe against bad input",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			local st = c.new()
			st = equipOk(c, st, defs, entry("h", "IronHelm"), nil).state -- 8
			st = equipOk(c, st, defs, entry("c", "LeatherJerkin"), nil).state -- 10
			st = equipOk(c, st, defs, entry("o", "WoodenShield"), nil).state -- 8
			check(c.totalArmor(st, defs) == 26)
			check(c.totalArmor(st, defs, function()
				return 0.5
			end) == 13)
			check(c.totalArmor(st, defs, function(e: any)
				return if e.instanceId == "h" then 2 else 1
			end) == 34)
			for _, bad in { 0 / 0, math.huge, -math.huge, -1 } do
				check(c.totalArmor(st, defs, function()
					return bad
				end) == 0, "bad multiplier counts as 0")
			end
			check(c.totalArmor(st, defs, function(): number
				error("boom")
			end) == 0)
			check(c.totalArmor(st, {}) == 0, "unknown defs contribute nothing")
			check(c.totalArmor(st, nil :: any) == 0)
			check(c.totalArmor(nil :: any, defs) == 0)
			check(c.totalArmor(c.new(), defs) == 0)
			-- a non-armor def smuggled into a state does not count
			local forged = { slots = { head = { instanceId = "x", itemId = "OldSword" } } }
			check(c.totalArmor(forged :: any, defs) == 0)
		end,
	},
	{
		name = "Equipment: mitigate handles NaN, negative and infinite input",
		run = function(s)
			local m = s.core.mitigate
			check(m(0 / 0, 10) == 0 and m(-5, 10) == 0 and m(0, 10) == 0)
			check(m(math.huge, 10) == 0 and m(-math.huge, 10) == 0, "invalid raw never deals damage")
			check(m(50, 0 / 0) == 50 and m(50, -10) == 50 and m(50, 0) == 50)
			check(m(50, math.huge) == 50 and m(50, -math.huge) == 50, "invalid armor means no armor")
			check(m(50, nil :: any) == 50 and m(nil :: any, 5) == 0 and m("x" :: any, 5) == 0)
			local v = m(100, 100)
			check(v == 100 * (1 - s.core.MAX_REDUCTION * 0.5), "half-armor gives half the cap")
		end,
	},
	{
		name = "Equipment: mitigate is bounded, below raw, below 100 percent and monotonic",
		run = function(s)
			local m, c = s.core.mitigate, s.core
			check(c.MAX_REDUCTION > 0 and c.MAX_REDUCTION < 1 and c.ARMOR_HALF > 0)
			local floorFactor = 1 - c.MAX_REDUCTION
			local raws = { 0.5, 1, 7, 50, 100, 1234.5, 1e9 }
			local armors = { 0, 0.001, 1, 5, 10, 26, 50, 100, 250, 1000, 1e6, 1e12 }
			for _, raw in raws do
				local previous = raw
				for _, armor in armors do
					local out = m(raw, armor)
					check(out <= raw, "never increased")
					check(out >= 0, "never negative")
					check(out >= raw * floorFactor - 1e-9 * raw, "cap holds")
					check(out > 0, "armor alone never reduces damage to zero")
					check(out <= previous + 1e-12 * raw, "more armor never increases damage")
					previous = out
				end
			end
			for _, armor in armors do
				local last = 0
				for _, raw in raws do
					local out = m(raw, armor)
					check(out >= last, "more raw damage never gives less damage")
					last = out
				end
			end
			check(m(100, 0) == 100)
			check(m(100, 1e12) > 100 * floorFactor - 1e-6)
		end,
	},
	{
		name = "Equipment: serialize and deserialize round trip InventorySchema equipped ids",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			local owned = {
				w1 = { itemId = "WoodenShield", extras = { wear = 4 } },
				h1 = { itemId = "IronHelm", extras = { ench = { fire = 3 } } },
				r1 = { itemId = "CopperRing" },
				n1 = { itemId = "WardAmulet" },
				b1 = { itemId = "TravelBoots" },
			}
			local st = c.new()
			for _, id in { "w1", "h1", "r1", "n1", "b1" } do
				st = equipOk(
					c,
					st,
					defs,
					{ instanceId = id, itemId = owned[id].itemId, extras = owned[id].extras },
					nil
				).state
			end
			local ids = c.serialize(st)
			check(#ids == 5)
			for _, id in ids do
				check(type(id) == "string" and owned[id] ~= nil)
			end
			local expectOrder = { "h1", "b1", "w1", "r1", "n1" } -- SLOT_ORDER: head, feet, offhand, ring1, neck
			check(deepEqual(ids, expectOrder), "ids follow SLOT_ORDER")
			local rebuilt, rejected = c.deserialize(ids, function(id: string)
				return owned[id]
			end, defs)
			check(#rejected == 0)
			check(deepEqual(rebuilt, st), "round trip")
			check(rebuilt.slots.head.extras ~= owned.h1.extras, "extras copied on the way in")
			check(deepEqual(c.serialize(rebuilt), ids))
			-- empty
			check(#c.serialize(c.new()) == 0)
			local emptyState, none = c.deserialize({}, function()
				return nil
			end, defs)
			check(next(emptyState.slots) == nil and #none == 0)
			-- the serialized list is a valid schema `equipped` reference list
			local blob = {
				SchemaVersion = 2,
				overflow = {},
				equipped = ids,
				quarantine = {},
				notes = {},
			}
			for _, id in ids do
				table.insert(
					blob.overflow,
					{ instanceId = id, itemId = owned[id].itemId, quantity = 1, secured = true }
				)
			end
			local okSchema, errors = s.schema.validate(blob)
			check(okSchema, "schema accepts the reference list: " .. table.concat(errors, "; "))
		end,
	},
	{
		name = "Equipment: deserialize rejects bad, duplicate, unresolved and clashing entries without loss",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			local owned = {
				a = { itemId = "IronHelm" },
				b = { itemId = "LeatherCap" },
				q = { itemId = "IronHelm", quantity = 3 },
				w = { itemId = "OldSword" },
				r1 = { itemId = "CopperRing" },
				r2 = { itemId = "CopperRing" },
			}
			local ids: { any } = { "a", "a", "b", "ghost", 7, "", "q", "w", "r1", "r2" }
			local st, rejected = c.deserialize(ids, function(id: string)
				return owned[id]
			end, defs)
			local reasons: { [string]: string } = {}
			for _, r in rejected do
				reasons[tostring(r.instanceId)] = r.reason
			end
			check(st.slots.head.instanceId == "a", "first head item kept")
			check(reasons.a == "duplicate")
			check(reasons.b == "slot_taken", "second head item is rejected, not dropped")
			check(reasons.ghost == "unresolved")
			check(reasons["7"] == "invalid_id" and reasons[""] == "invalid_id")
			check(reasons.q == "quantity" and reasons.w == "not_armor")
			check(st.slots.ring1.instanceId == "r1" and reasons.r2 == "slot_taken", "one ring slot only")
			check(count(rejected) == 8)
			local bad, none = c.deserialize("nope", function()
				return nil
			end, defs)
			check(next(bad.slots) == nil and #none == 0)
			local throwing, why = c.deserialize({ "x" }, function(): any
				error("lookup failed")
			end, defs)
			check(next(throwing.slots) == nil and why[1].reason == "unresolved")
		end,
	},
	{
		name = "Equipment: module is pure and writes no persistence",
		run = function(s)
			local text = s.read("src/shared/Eldoria/EquipmentCore.luau")
			for _, forbidden in
				{
					"Set" .. "Async",
					"Update" .. "Async",
					"Remove" .. "Async",
					"game:",
					"Instance.new",
					"require(",
				}
			do
				check(string.find(text, forbidden, 1, true) == nil, "forbidden text: " .. forbidden)
			end
			check(string.find(text, "\r", 1, true) == nil, "LF only")
			check(string.find(text, "rbxassetid", 1, true) == nil)
		end,
	},
}

return cases
