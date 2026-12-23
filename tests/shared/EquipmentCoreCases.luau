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
		name = "Equipment hands: every Tool declares weapon or tool, and only its own slots take it",
		run = function(s)
			local c, items = s.core, s.catalog.Items
			local tools = { StoneAxe = true, StonePickaxe = true }
			local n = 0
			for id, def in items do
				if def.Type == "Tool" then
					n += 1
					check(def.equipSlot == (if tools[id] then "tool" else "weapon"), "kind of " .. id)
				elseif def.Type ~= "Armor" then
					check(def.equipSlot == nil, "no slot for " .. id)
				end
			end
			check(n > 52, "weapons and tools, got " .. n)
			check(table.concat(c.HAND_SLOTS, " ") == "weapon1 weapon2 tool")
			local function refused(itemId: string, slot: string)
				local ok, why = c.canEquip(c.new(), items, entry("x", itemId), slot)
				check(ok == false and why == "wrong_slot", itemId .. " in " .. slot)
			end
			check(
				items.StoneAxe.weaponType == items.AxeOrcWar.weaponType,
				"weaponType does not tell them apart"
			)
			refused("StoneAxe", "weapon1")
			refused("StonePickaxe", "weapon2")
			refused("AxeOrcWar", "tool")
			refused("OldSword", "offhand")
			refused("LeatherCap", "weapon1")
			refused("WoodenShield", "weapon2")
			for _, bad in
				{
					{ Type = "Tool" },
					{ Type = "Tool", equipSlot = "head" },
					{ Type = "Armor", equipSlot = "weapon", armor = 1 },
					{ Type = "Consumable", equipSlot = "tool" },
				} :: { any }
			do
				local ok, why = c.canEquip(c.new(), { Bad = bad }, entry("x", "Bad"), nil)
				check(ok == false and why == "not_armor")
			end
		end,
	},
	{
		name = "Equipment hands: weapon1, then weapon2, then a swap; no armor; two-handed only blocks at the draw",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			local st = equipOk(c, c.new(), defs, entry("a", "OldSword"), nil).state
			st = equipOk(c, st, defs, entry("b", "ElderStaff"), nil).state
			check(st.slots.weapon1.instanceId == "a" and st.slots.weapon2.instanceId == "b")
			local third = equipOk(c, st, defs, entry("c", "Shortbow"), nil)
			check(third.displaced.instanceId == "a" and third.state.slots.weapon1.instanceId == "c")
			check(equipOk(c, st, defs, entry("t", "StoneAxe"), nil).state.slots.tool.instanceId == "t")
			check(c.totalArmor(st, defs) == 0)
			-- The staff is worn, not held: the shield goes on, and then the staff may not be drawn.
			local shield =
				c.planEquip(st, defs, entry("s", "WoodenShield"), nil, { heldWeaponId = "OldSword" })
			check(shield ~= false)
			check(c.weaponConflict(shield.state, defs, "ElderStaff") == false)
			check(c.weaponConflict(shield.state, defs, "OldSword") == true)
			check(equipOk(c, shield.state, defs, entry("h", "HammerDwarfGreathammer"), "weapon1") ~= nil)
			local held, why =
				c.canEquip(st, defs, entry("s", "WoodenShield"), nil, { heldWeaponId = "ElderStaff" })
			check(held == false and why == "two_handed")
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
			check(code(entry("i1", "OldSword"), "head") == "wrong_slot")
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
				w = { itemId = "Wood" },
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
		name = "Equipment config: defaults, frozen config and the default instance match create(nil)",
		run = function(s)
			local c = s.core
			local api, issues = c.create(nil)
			check(#issues == 0)
			local cfg = api.config
			check(cfg.armorFormula.maxReduction == 0.8 and cfg.armorFormula.halfPoint == 100)
			check(cfg.twoHandedBlocksOffhand == true and cfg.ringSlots == 1)
			check(cfg.deathRules.normal == "keep" and cfg.deathRules.hardcore == "drop")
			check(deepEqual(api.SLOT_ORDER, c.SLOT_ORDER) and table.find(api.SLOT_ORDER, "ring2") == nil)
			for _, t in { cfg, cfg.armorFormula, cfg.deathRules, api.SLOT_ORDER, api.CATEGORY_SLOTS } do
				check(table.isfrozen(t), "config tables are frozen")
			end
			check(not pcall(function()
				cfg.ringSlots = 2
			end), "frozen config rejects writes")
			check(api.mitigate(100, 100) == c.mitigate(100, 100))
			local _, none = c.create({})
			check(#none == 0)
			-- changing the legacy constants cannot change mitigation (bound config only)
			local before = c.mitigate(100, 50)
			local saved = c.MAX_REDUCTION
			c.MAX_REDUCTION = 0.1
			check(c.mitigate(100, 50) == before, "mitigate reads the bound config")
			c.MAX_REDUCTION = saved
		end,
	},
	{
		name = "Equipment config: armor formula overrides change mitigate, invalid fields fall back with issues",
		run = function(s)
			local c = s.core
			local api, issues = c.create({ armorFormula = { maxReduction = 0.5, halfPoint = 50 } })
			check(#issues == 0)
			check(api.mitigate(100, 50) == 100 * (1 - 0.5 * 0.5))
			check(c.mitigate(100, 50) ~= api.mitigate(100, 50), "default instance unaffected")
			local bads: { any } = {
				{ armorFormula = { maxReduction = 1 } },
				{ armorFormula = { maxReduction = 0 } },
				{ armorFormula = { maxReduction = -0.2 } },
				{ armorFormula = { maxReduction = 0 / 0 } },
				{ armorFormula = { maxReduction = "0.5" } },
				{ armorFormula = { halfPoint = 0 } },
				{ armorFormula = { halfPoint = -5 } },
				{ armorFormula = { halfPoint = math.huge } },
				{ armorFormula = { halfPoint = 0 / 0 } },
				{ armorFormula = "x" },
				{ twoHandedBlocksOffhand = "yes" },
				{ ringSlots = 3 },
				{ ringSlots = 0 },
				{ ringSlots = "2" },
				{ deathRules = { normal = "lose" } },
				{ deathRules = { hardcore = 5 } },
				{ deathRules = "x" },
				{ bogus = true },
				{ deathRules = { arena = "drop" } },
			}
			for i, opts in bads do
				local a, iss = c.create(opts)
				check(#iss == 1, "one issue for bad option " .. i .. ", got " .. #iss)
				check(a.config.armorFormula.maxReduction == 0.8 and a.config.armorFormula.halfPoint == 100)
				check(a.config.twoHandedBlocksOffhand == true and a.config.ringSlots == 1)
				check(a.config.deathRules.normal == "keep" and a.config.deathRules.hardcore == "drop")
			end
			-- one bad field does not discard the good ones
			local mixed, mixedIssues = c.create({
				armorFormula = { maxReduction = 2, halfPoint = 40 },
				ringSlots = 2,
			})
			check(#mixedIssues == 1 and mixed.config.armorFormula.halfPoint == 40)
			check(mixed.config.armorFormula.maxReduction == 0.8 and mixed.config.ringSlots == 2)
			local _, nonTable = c.create(42 :: any)
			check(#nonTable == 1)
			-- a very high maxReduction still never gives zero damage
			local high = c.create({ armorFormula = { maxReduction = 0.999 } })
			check(high.mitigate(100, 1e12) > 0)
		end,
	},
	{
		name = "Equipment two-handed: ElderStaff blocks the offhand, rule off and one-handed do not",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			check(defs.ElderStaff.twoHanded == true and defs.OldSword.twoHanded == nil)
			local shield = entry("s1", "WoodenShield")
			local st = c.new()
			local ok, code = c.canEquip(st, defs, shield, nil, { heldWeaponId = "ElderStaff" })
			check(ok == false and code == "two_handed")
			local plan, pcode = c.planEquip(st, defs, shield, "offhand", { heldWeaponId = "ElderStaff" })
			check(plan == false and pcode == "two_handed")
			check(c.canEquip(st, defs, shield, nil, { heldWeaponId = "OldSword" }), "one-handed allows")
			check(c.canEquip(st, defs, shield, nil, {}), "no weapon allows")
			check(c.canEquip(st, defs, shield, nil, nil))
			check(c.canEquip(st, defs, shield, nil, { heldWeaponId = "Nope" }), "unknown weapon allows")
			-- other slots are not blocked
			check(c.canEquip(st, defs, entry("h", "IronHelm"), nil, { heldWeaponId = "ElderStaff" }))
			-- rule off
			local off = c.create({ twoHandedBlocksOffhand = false })
			check(off.canEquip(st, defs, shield, nil, { heldWeaponId = "ElderStaff" }))
			-- weaponConflict
			local withShield = equipOk(c, st, defs, shield, nil).state
			local fine, why = c.weaponConflict(withShield, defs, "ElderStaff")
			check(fine == false and why == "offhand_blocked")
			check(c.weaponConflict(withShield, defs, "OldSword") == true)
			check(c.weaponConflict(st, defs, "ElderStaff") == true, "no offhand worn")
			check(c.weaponConflict(withShield, defs, "Nope") == true)
			check(off.weaponConflict(withShield, defs, "ElderStaff") == true, "rule off")
			local before = snapshot(withShield)
			c.weaponConflict(withShield, defs, "ElderStaff")
			check(
				deepEqual(withShield, before) and withShield.slots.offhand ~= nil,
				"refuse only, no unequip"
			)
		end,
	},
	{
		name = "Equipment rings: ring2 exists only with ringSlots 2 and lowering it keeps the ring rejected, not lost",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			check(table.find(c.SLOT_ORDER, "ring2") == nil)
			check(c.canEquip(c.new(), defs, entry("r", "CopperRing"), "ring2") == false)
			local two, issues = c.create({ ringSlots = 2 })
			check(#issues == 0)
			check(
				two.SLOT_ORDER[7] == "ring1" and two.SLOT_ORDER[8] == "ring2" and two.SLOT_ORDER[9] == "neck"
			)
			check(#two.CATEGORY_SLOTS.ring == 2)
			local p1 = two.planEquip(two.new(), defs, entry("r1", "CopperRing"), nil)
			local p2 = two.planEquip(p1.state, defs, entry("r2", "CopperRing"), nil)
			check(p2.displaced == nil and p2.state.slots.ring1.instanceId == "r1")
			check(p2.state.slots.ring2.instanceId == "r2", "auto-pick takes the free second slot")
			local p3 = two.planEquip(p2.state, defs, entry("r3", "CopperRing"), nil)
			check(p3.displaced.instanceId == "r1", "both full: first ring displaced")
			check(two.planEquip(two.new(), defs, entry("r", "CopperRing"), "ring2") ~= false)
			check(two.planUnequip(p2.state, "ring2") ~= false)
			check(two.totalArmor(p2.state, defs) == 2 * defs.CopperRing.armor)
			local ids = two.serialize(p2.state)
			check(deepEqual(ids, { "r1", "r2" }))
			local owned = { r1 = { itemId = "CopperRing" }, r2 = { itemId = "CopperRing" } }
			local resolve = function(id: string)
				return owned[id]
			end
			local back, none = two.deserialize(ids, resolve, defs)
			check(#none == 0 and back.slots.ring2.instanceId == "r2")
			-- ringSlots 2 -> 1: the second ring is reported, never dropped silently
			local one, rejected = c.deserialize(ids, resolve, defs)
			check(one.slots.ring1.instanceId == "r1" and one.slots.ring2 == nil)
			check(#rejected == 1 and rejected[1].instanceId == "r2" and rejected[1].reason == "slot_taken")
		end,
	},
	{
		name = "Equipment death: normal keeps all, hardcore drops all non-starter armor, both modes configurable",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			local st = c.new()
			st = equipOk(c, st, defs, entry("h", "IronHelm", { wear = 2 }), nil).state
			st = equipOk(c, st, defs, entry("c", "LeatherJerkin"), nil).state
			st = equipOk(c, st, defs, entry("o", "WoodenShield"), nil).state
			local before = snapshot(st)
			local normal = c.deathOutcome("normal", st)
			check(deepEqual(normal.keep, st) and next(normal.drop) == nil and deepEqual(normal.state, st))
			check(normal.keep ~= st and normal.keep.slots ~= st.slots and normal.state ~= normal.keep)
			local hard = c.deathOutcome("hardcore", st)
			check(next(hard.keep.slots) == nil and next(hard.state.slots) == nil)
			check(
				count(hard.drop) == 3 and hard.drop.head.instanceId == "h" and hard.drop.head.extras.wear == 2
			)
			check(hard.drop.chest.instanceId == "c" and hard.drop.offhand.instanceId == "o")
			check(hard.drop.head ~= st.slots.head and hard.drop.head.extras ~= st.slots.head.extras)
			check(deepEqual(st, before), "input never mutated")
			-- unknown or invalid modes fall back to normal
			for _, mode in { "arena", "", "HARDCORE", 5, false } :: { any } do
				local out = c.deathOutcome(mode, st)
				check(
					deepEqual(out.keep, st) and next(out.drop) == nil,
					"unknown mode keeps: " .. tostring(mode)
				)
			end
			check(deepEqual(c.deathOutcome(nil, st).keep, st))
			local empty = c.deathOutcome("hardcore", { slots = {} })
			check(next(empty.keep.slots) == nil and next(empty.drop) == nil)
			local bad = c.deathOutcome("hardcore", nil :: any)
			check(next(bad.keep.slots) == nil and next(bad.drop) == nil and next(bad.state.slots) == nil)
			-- configured: normal drops, hardcore keeps
			local flipped = c.create({ deathRules = { normal = "drop", hardcore = "keep" } })
			check(count(flipped.deathOutcome("normal", st).drop) == 3)
			check(count(flipped.deathOutcome("hardcore", st).keep.slots) == 3)
			check(count(flipped.deathOutcome("arena", st).drop) == 3, "unknown mode uses the normal rule")
		end,
	},
	{
		name = "Equipment death: starter exclusion, raising isStarter is fail-safe not starter, one unit per starter id",
		run = function(s)
			local c, defs = s.core, s.catalog.Items
			local st = c.new()
			st = equipOk(c, st, defs, entry("h", "LeatherCap", { starter = true }), nil).state
			st = equipOk(c, st, defs, entry("c", "LeatherJerkin"), nil).state
			local before = snapshot(st)
			local isStarter = function(e: any): any
				return e.extras ~= nil and e.extras.starter == true
			end
			local hard = c.deathOutcome("hardcore", st, isStarter)
			check(hard.keep.slots.head.instanceId == "h" and hard.keep.slots.chest == nil)
			check(count(hard.drop) == 1 and hard.drop.chest.instanceId == "c")
			check(deepEqual(hard.state, hard.keep) and hard.state ~= hard.keep)
			-- the callback gets a copy and cannot mutate the state
			local meddling = c.deathOutcome("hardcore", st, function(e: any): any
				e.extras = { starter = true }
				e.itemId = "Nope"
				return false
			end)
			check(count(meddling.drop) == 2 and deepEqual(st, before))
			-- raising or non-boolean results: NOT starter, so dropped
			local raising = c.deathOutcome("hardcore", st, function(): any
				error("boom")
			end)
			check(count(raising.drop) == 2 and next(raising.keep.slots) == nil)
			local truthy = c.deathOutcome("hardcore", st, function(): any
				return "yes"
			end)
			check(count(truthy.drop) == 2, "only literal true exempts")
			-- normal mode never calls isStarter
			local called = false
			local keepAll = c.deathOutcome("normal", st, function(): any
				called = true
				return false
			end)
			check(count(keepAll.keep.slots) == 2 and not called)
			-- a starter exempts one unit, the first in slot order
			local two = equipOk(c, c.new(), defs, entry("s1", "OldSword"), "weapon2").state
			two = equipOk(c, two, defs, entry("s2", "OldSword"), "weapon1").state
			local once = c.deathOutcome("hardcore", two, function(e: any): any
				return e.itemId == "OldSword"
			end)
			check(once.keep.slots.weapon1.instanceId == "s2" and once.keep.slots.weapon2 == nil)
			check(count(once.drop) == 1 and once.drop.weapon2.instanceId == "s1")
			check(count(c.deathOutcome("normal", two).keep.slots) == 2, "normal keeps both")
			check(deepEqual(st, before))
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
