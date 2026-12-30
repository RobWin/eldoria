--!strict
-- Tests for src/server/WeaponLedger.luau (ADR 0027 slice 4b-2, step 5a, unwired): the real module on the real
-- InventoryGate, LedgerStore and ItemLedger (LedgerGateFixture) with the real weapon and shield rows. Lune only.
-- subject = { module, instances, rules, weaponDefs, shieldDefs, catalog (ItemData), gate, owner, grid, equipment,
-- read, list }.
type Case = { name: string, run: (any) -> () }

local MODULE = "src/server/WeaponLedger.luau"
local USER = 4242
local KIT = "RepairKit"
local SHIELD = "WoodenShield"
local DAGGER = "DaggerBanditBoot"
local SWORD = "SwordHumanArming"
local SPEAR = "SpearHuman"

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

local function newRng(seed: number): (number) -> number
	local state = seed
	return function(n: number): number
		state = (state * 48271) % 2147483647
		return state % n + 1
	end
end

--[[
	One player on a fresh gate. w.give puts a unit with a chosen id into the backpack, w.stash into the chest. w.plan and
	w.commit replace the injected functions, w.defs[itemId] the definition; w.warnings and w.shields log the callbacks.
]]
local function newWorld(s: any): any
	local w: any = { player = {}, warnings = {}, faults = {}, shields = {}, defs = {}, plans = 0, nextId = 0 }
	local rows = table.clone(s.weaponDefs.rows)
	for _, row in ipairs(s.shieldDefs.rows) do
		table.insert(rows, row)
	end
	local api = assert(s.instances.new({ itemRules = s.rules, rows = rows }))
	w.api, w.rows = api, rows
	local gate = s.gate.new({
		gridOwner = s.owner,
		gridInventory = s.grid,
		defs = s.catalog.Get,
		attributeRules = api.attributeRules(),
		newId = function(): string
			w.nextId += 1
			return "new" .. w.nextId
		end,
		warn = function(text: string)
			table.insert(w.faults, text)
		end,
	})
	w.gate = gate
	w.store = s.module.new({
		api = api,
		itemRules = s.rules,
		rows = rows,
		getDef = function(itemId: string): any
			return w.defs[itemId] or s.catalog.Get(itemId)
		end,
		lowDurability = s.instances.LOW_DURABILITY,
		slotOrder = s.equipment.SLOT_ORDER,
		salt = 987654321012,
		limits = { records = 64, loose = 64, shields = 32 },
		record = function(player: any): any
			return gate.store.record(player)
		end,
		userId = function(): number
			return USER
		end,
		plan = function(player: any, request: any): (any, any)
			w.plans += 1
			if w.plan then
				return w.plan(player, request)
			end
			return gate.planAttributes(player, request)
		end,
		commit = function(player: any, planned: any): (boolean, any)
			if w.commit then
				return w.commit(player, planned)
			end
			return gate.commit(player, planned)
		end,
		shieldWorn = function(player: any, notice: any, record: any)
			eq(player, w.player, "shield owner")
			table.insert(w.shields, tostring(notice) .. " " .. record.condition.durability)
			if w.shieldWorn then
				w.shieldWorn()
			end
		end,
		warn = function(text: string)
			table.insert(w.warnings, text)
		end,
	})
	function w.record(player: any?): any
		return gate.store.record(player or w.player)
	end
	function w.apply(planned: any, code: any)
		check(planned, "setup plan: " .. tostring(code))
		local ok, why = gate.commit(w.player, planned)
		check(ok, "setup commit: " .. tostring(why))
	end
	function w.stash(id: string, itemId: string, attributes: any, player: any?): string
		gate.join(player or w.player)
		local ok, code, reason = gate.bulk.apply(player or w.player, {
			{
				op = "grant",
				instanceId = id,
				itemId = itemId,
				quantity = 1,
				secured = false,
				location = "stash",
				attributes = attributes,
			},
		})
		check(ok, "setup chest: " .. tostring(code) .. "/" .. tostring(reason))
		return id
	end
	function w.withdraw(id: string, itemId: string)
		w.apply(gate.planStash(w.player, {
			kind = "withdraw",
			itemId = itemId,
			quantity = 1,
			chest = { take = { { instanceId = id, quantity = 1 } } },
		}))
	end
	function w.attributes(itemId: string, rarity: string, durability: number?, roll: number?): any
		local row = s.weaponDefs.byId[itemId] or s.shieldDefs.byId[itemId]
		local max = s.rules.maxDurability(row.baseDurability, rarity)
		return {
			rarity = rarity,
			damageRoll = roll or (if row.damage == nil then 1 else s.catalog.Get(itemId).Damage),
			durability = durability or max,
			maxDurability = max,
			rev = 0,
		}
	end
	function w.put(id: string, itemId: string, attributes: any): string
		w.stash(id, itemId, attributes)
		w.withdraw(id, itemId)
		return id
	end
	function w.give(id: string, itemId: string, rarity: string, durability: number?, roll: number?): string
		return w.put(id, itemId, w.attributes(itemId, rarity, durability, roll))
	end
	function w.kits(n: number)
		gate.join(w.player)
		w.apply(gate.plan(w.player, { kind = "add", itemId = KIT, n = n }))
	end
	function w.kitCount(): number
		return gate.totals(w.player)[KIT] or 0
	end
	function w.equip(id: string, slot: string)
		w.apply(gate.planEquipment(w.player, { equip = { instanceId = id, slot = slot } }))
	end
	function w.unequip(id: string)
		w.apply(gate.planEquipment(w.player, { unequip = { id } }))
	end
	function w.deposit(id: string)
		w.apply(gate.planEquipment(w.player, { stash = { id } }))
	end
	function w.entry(id: string): any
		for _, entry in ipairs(w.record().entries) do
			if entry.instanceId == id then
				return entry
			end
		end
		return nil
	end
	function w.dur(id: string): number
		return w.entry(id).attributes.durability
	end
	function w.hit(itemId: string, change: any?): (any, any)
		local ctx: any = { attacker = w.player, weapon = itemId, source = "melee", damage = 9 }
		for key, value in pairs(change or {}) do
			ctx[key] = value
		end
		return w.store.wearHit(ctx)
	end
	function w.repair(): (any, any)
		return w.store.repair(w.player, KIT)
	end
	return w
end

-- The same list without uids and in an order that ties cannot change.
local function looks(list: { any }): string
	local out = {}
	for _, record in ipairs(list) do
		local c = record.condition
		table.insert(
			out,
			string.format(
				"%s %s %d %d/%d rev %d %s",
				record.itemId,
				record.rarity,
				record.damageRoll,
				c.durability,
				c.maxDurability,
				c.rev,
				c.rarity
			)
		)
	end
	table.sort(out)
	return table.concat(out, "\n")
end

local function payloads(list: { any }): string
	local out = {}
	for _, entry in ipairs(list) do
		local keys = {}
		for key, value in pairs(entry) do
			table.insert(keys, key .. "=" .. tostring(value))
		end
		table.sort(keys)
		table.insert(out, table.concat(keys, " "))
	end
	table.sort(out)
	return table.concat(out, "\n")
end

local cases: { Case } = {
	{
		name = "weapon ledger reads: equal to the live store for the same units, chest and other players excluded",
		run = function(s)
			local w = newWorld(s)
			local grid: { [string]: string } =
				{ a1 = DAGGER, a2 = DAGGER, a3 = DAGGER, b1 = SWORD, b2 = SWORD, c1 = SHIELD, c2 = SHIELD }
			local everything = true
			local worn = { { itemId = DAGGER, instanceId = "a2" }, { itemId = SHIELD, instanceId = "c1" } }
			local old = w.api.newStore(987654321012, s.catalog.Get, {
				projection = function(): (any, any)
					local counts: any, ids: any = {}, {}
					for id, itemId in pairs(grid) do
						counts[itemId] = (counts[itemId] or 0) + 1
						ids[itemId] = ids[itemId] or {}
						table.insert(ids[itemId], id)
					end
					return counts, ids
				end,
				userId = function(): number
					return USER
				end,
				worn = function(): any
					if not everything then
						return worn
					end
					local all = {}
					for id, itemId in pairs(grid) do
						table.insert(all, { itemId = itemId, instanceId = id })
					end
					return all
				end,
			})
			old.align(w.player)
			local ids = {}
			for id in pairs(grid) do
				table.insert(ids, id)
			end
			table.sort(ids)
			for index, id in ipairs(ids) do
				-- Different conditions, one of them broken.
				local record = old.activeFor(w.player, grid[id], id)
				check(record, "bound " .. id)
				local amount = if index == 1 then 100 else index * 3
				record.condition = (s.rules.applyWear(record.condition, amount))
				if index == 1 then
					record.condition.durability = 0
				end
				w.put(id, grid[id], (w.api.toAttributes(record, s.catalog.Get(grid[id]))))
			end
			everything = false
			w.equip("a2", "weapon1")
			w.equip("c1", "offhand")
			w.stash("z1", DAGGER, w.attributes(DAGGER, "Epic"))
			w.stash("z2", SPEAR, w.attributes(SPEAR, "Epic"))
			local other = {}
			w.stash("o1", DAGGER, w.attributes(DAGGER, "Epic"), other)

			for _, itemId in ipairs({ DAGGER, SWORD, SHIELD, SPEAR, "Wood" }) do
				local new = w.store.recordsFor(w.player, itemId)
				eq(looks(new), looks(old.recordsFor(w.player, itemId)), itemId .. " records")
				eq(
					looks({ w.store.bestFor(w.player, itemId) }),
					looks({ old.bestFor(w.player, itemId) }),
					itemId .. " best"
				)
				eq(
					looks({ w.store.activeFor(w.player, itemId) }),
					looks({ old.activeFor(w.player, itemId) }),
					itemId .. " active"
				)
				for _, record in ipairs(new) do
					check(w.api.validate(record, s.catalog.Get(itemId)), "a valid record")
					eq(record.uid, "wi-" .. USER .. "-" .. itemId .. "-1", "the uid is no identity")
				end
			end
			local conditions, before = w.store.conditionsFor(w.player), old.conditionsFor(w.player)
			for itemId, list in pairs(before) do
				eq(payloads(conditions[itemId]), payloads(list), itemId .. " conditions")
				local best = w.store.bestFor(w.player, itemId)
				eq(conditions[itemId][1].rarity, best.rarity, "best first")
				eq(conditions[itemId][1].durability, best.condition.durability, "best first")
			end
			for itemId in pairs(conditions) do
				check(before[itemId], "nothing more than before: " .. itemId)
			end
			check(deepEqual(w.store.stacksFor(w.player), old.stacksFor(w.player)), "stacks")
			for _, id in ipairs(ids) do
				eq(
					looks({ w.store.activeFor(w.player, grid[id], id) }),
					looks({ old.activeFor(w.player, grid[id], id) }),
					"active " .. id
				)
				eq(
					w.store.isStackBroken(w.player, grid[id], id),
					old.isStackBroken(w.player, grid[id], id),
					"broken " .. id
				)
			end
			check(w.store.isStackBroken(w.player, DAGGER, "a1"), "control: one is broken")
			eq(#w.store.recordsFor(other, DAGGER), 0, "the chest of another player")
			local nobody = {}
			eq(next(w.store.stacksFor(nobody)), nil, "no record table")
			eq(w.store.bestFor(nobody, DAGGER), nil, "no best")
			eq(w.store.swing(nobody, DAGGER), nil, "no swing")
			eq(select(2, w.store.repair(nobody, KIT)), "nothing", "no repair")
		end,
	},
	{
		name = "weapon ledger reads: ascending ids, equals by the lower id, best first by rarity, roll and broken",
		run = function(s)
			local w = newWorld(s)
			w.give("d", DAGGER, "Common", 5)
			w.give("b", DAGGER, "Common", 7)
			w.give("c", DAGGER, "Rare", 9)
			w.give("a", DAGGER, "Epic", 0)
			local function order(list: { any }): string
				local out = {}
				for _, entry in ipairs(list) do
					table.insert(
						out,
						if entry.condition then entry.condition.durability else entry.durability
					)
				end
				return table.concat(out, " ")
			end
			eq(order(w.store.recordsFor(w.player, DAGGER)), "0 7 9 5", "a b c d")
			eq(order(w.store.conditionsFor(w.player)[DAGGER]), "9 7 5 0", "c, then b before d, broken last")
			eq(w.store.bestFor(w.player, DAGGER).condition.durability, 9, "best")
		end,
	},
	{
		name = "weapon ledger active: the worn piece, the slot order without an id, never a borrowed record",
		run = function(s)
			local w = newWorld(s)
			w.give("one", DAGGER, "Common", 5)
			w.give("two", DAGGER, "Common", 6)
			w.give("bag", DAGGER, "Epic", 7)
			local function active(id: string?): any
				local record = w.store.activeFor(w.player, DAGGER, id)
				return record and record.condition.durability
			end
			eq(active(), 7, "nothing worn: the best")
			w.equip("one", "weapon2")
			eq(active(), 5, "the worn one")
			w.equip("two", "weapon1")
			eq(active(), 6, "the first slot")
			eq(active("one"), 5, "by id")
			eq(active("bag"), nil, "carried, not worn")
			eq(active("nobody"), nil, "unknown")
			eq(w.store.activeFor(w.player, SWORD, "one"), nil, "another item")
			w.unequip("two")
			w.put("bare", DAGGER, nil)
			w.equip("bare", "weapon1")
			eq(active(), nil, "a worn one without a record does not borrow")
			eq(active("bare"), nil, "nor by id")
		end,
	},
	{
		name = "weapon ledger views: changing one changes nothing",
		run = function(s)
			local w = newWorld(s)
			local attributes = w.attributes(DAGGER, "Rare", 11)
			attributes.enchant = { element = "Fire", charges = 3, maxCharges = 10 }
			w.put("a", DAGGER, attributes)
			w.equip("a", "weapon1")
			local before, stored = w.record(), copyOf(w.record())
			for _, view in ipairs({
				w.store.recordsFor(w.player, DAGGER)[1],
				w.store.bestFor(w.player, DAGGER),
				w.store.activeFor(w.player, DAGGER, "a"),
				w.store.swing(w.player, DAGGER, "a"),
			}) do
				view.rarity, view.damageRoll = "Epic", 999
				view.condition.durability = 0
				view.condition.enchant.charges = 0
				table.insert(view.condition.ops, "repair:x")
			end
			w.store.stacksFor(w.player).a.durability = 0
			w.store.conditionsFor(w.player)[DAGGER][1].durability = 0
			check(w.record() == before and deepEqual(before, stored), "the record is as it was")
			local fresh = w.store.bestFor(w.player, DAGGER).condition
			eq(fresh.durability .. " " .. fresh.enchant.charges .. " " .. #fresh.ops, "11 3 0", "fresh")
		end,
	},
	{
		name = "weapon ledger wear: two worn swords wear on their own; the id survives taking off and the chest",
		run = function(s)
			local w = newWorld(s)
			w.give("left", DAGGER, "Common", 20)
			w.give("right", DAGGER, "Common", 20)
			w.equip("left", "weapon1")
			w.equip("right", "weapon2")
			for _ = 1, 3 do
				w.store.swing(w.player, DAGGER, "left")
				w.hit(DAGGER)
			end
			w.store.swing(w.player, DAGGER, "right")
			w.hit(DAGGER)
			eq(w.dur("left") .. " " .. w.dur("right"), "17 19", "each its own")
			w.unequip("right")
			w.hit(DAGGER)
			eq(w.dur("right"), 18, "taken off after the swing")
			w.equip("right", "weapon2")
			w.hit(DAGGER)
			w.deposit("right")
			w.hit(DAGGER)
			eq(w.dur("left") .. " " .. w.dur("right"), "17 16", "in the chest")
			eq(w.entry("right").location, "stash", "it stays there")
			w.withdraw("right", DAGGER)
			w.equip("right", "weapon2")
			eq(w.store.activeFor(w.player, DAGGER, "right").condition.durability, 16, "back in the hand")
			-- Dropped and found again: a new entry, so the late hit wears nobody.
			w.store.swing(w.player, DAGGER, "right")
			w.apply(w.gate.planEquipment(w.player, { remove = { "right" } }))
			w.give("again", DAGGER, "Common", 16)
			local before = w.record()
			eq(w.hit(DAGGER), nil, "gone")
			check(w.record() == before, "the new id does not wear")
			eq(#w.warnings, 0, "no fault")
		end,
	},
	{
		name = "weapon ledger wear: notices at a quarter and at zero, once each, with a fresh view",
		run = function(s)
			local w = newWorld(s)
			w.give("a", DAGGER, "Common")
			local max = w.dur("a")
			w.store.swing(w.player, DAGGER)
			local notices = {}
			for _ = 1, max + 3 do
				local notice, record = w.hit(DAGGER)
				eq(record ~= nil, notice ~= nil, "a record only with a notice")
				if notice then
					eq(record.condition.durability, w.dur("a"), "the view shows what is stored")
					table.insert(notices, notice .. "@" .. record.condition.durability)
				end
			end
			eq(table.concat(notices, " "), "low@" .. math.floor(max * 0.25) .. " broken@0", "once each")
			eq(w.plans, max, "a broken weapon is not written again")
			check(w.store.isStackBroken(w.player, DAGGER, "a"), "broken")
			eq(w.entry("a").attributes.rev, max, "one step of the condition per wear")
		end,
	},
	{
		name = "weapon ledger wear: a foreign source, weapon, attacker or damage never wears; one throw wears once",
		run = function(s)
			local w = newWorld(s)
			w.give("a", SPEAR, "Common")
			local max = w.dur("a")
			eq(w.hit(SPEAR), nil, "no swing yet")
			w.store.swing(w.player, SPEAR)
			for index, change in
				ipairs({
					{ source = "bow" },
					{ weapon = DAGGER },
					{ damage = 0 },
					{ damage = -1 },
					{ damage = 0 / 0 },
					{ damage = math.huge },
					{ damage = "9" },
					{ attacker = {} },
				} :: { any })
			do
				eq(w.hit(SPEAR, change), nil, "change " .. index)
			end
			w.store.wearHit({ attacker = w.player, weapon = SPEAR, source = "melee" })
			w.store.wearHit({ weapon = SPEAR, source = "melee", damage = 1 })
			w.store.wearHit(nil)
			eq(w.dur("a"), max, "none of these")
			w.hit(SPEAR, { source = "throw" })
			w.hit(SPEAR, { source = "throw" })
			w.hit(SPEAR)
			eq(w.dur("a"), max - 1, "one throw, one wear")
			w.store.swing(w.player, SPEAR)
			eq(w.store.swing(w.player, SWORD), nil, "a swing without a record")
			w.hit(SPEAR)
			eq(w.dur("a"), max - 1, "forgets the old one")
			w.store.swing(w.player, SPEAR)
			w.store.releasePlayer(w.player)
			w.hit(SPEAR)
			eq(w.dur("a"), max - 1, "and so does a release")
		end,
	},
	{
		name = "weapon ledger wear: KNOWN GAP, a thrown spear removed before the hit wears nothing (not desired behaviour)",
		run = function(s)
			local w = newWorld(s)
			w.give("a", SPEAR, "Common")
			w.equip("a", "weapon1")
			w.store.swing(w.player, SPEAR, "a")
			w.apply(w.gate.planEquipment(w.player, { remove = { "a" } }))
			local plans = w.plans
			eq(w.hit(SPEAR, { source = "throw" }), nil, "no entry left, no notice")
			eq(w.plans, plans, "nothing written")
			eq(#w.warnings, 0, "no warning")
		end,
	},
	{
		name = "weapon ledger shield: 2 per block, told after the commit, a raising listener is harmless",
		run = function(s)
			local w = newWorld(s)
			w.give("worn", SHIELD, "Common", 29)
			w.give("bag", SHIELD, "Common", 29)
			w.equip("worn", "offhand")
			eq(w.store.wearBlock(w.player, SHIELD, "worn"), nil, "27")
			w.shieldWorn = function()
				error("listener")
			end
			eq(w.store.wearBlock(w.player, SHIELD, "worn"), "low", "25")
			eq(table.concat(w.shields, ", "), "nil 27, low 25", "told with the notice")
			local before = w.record()
			eq(w.store.wearBlock(w.player, SHIELD, "bag"), nil, "carried")
			eq(w.store.wearBlock(w.player, DAGGER, "worn"), nil, "another item")
			eq(w.store.wearBlock(w.player, SHIELD, "nobody"), nil, "unknown")
			check(w.record() == before and #w.shields == 2, "nothing worn, nothing told")
			local notices = {}
			for _ = 1, 20 do
				table.insert(notices, w.store.wearBlock(w.player, SHIELD, "worn"))
			end
			eq(table.concat(notices, " "), "broken", "once")
			eq(w.dur("worn") .. " " .. w.dur("bag"), "0 29", "never below zero")
			check(w.store.isStackBroken(w.player, SHIELD, "worn"), "broken")
			check(not w.store.isStackBroken(w.player, SHIELD, "bag"), "exactly this stack")
			w.commit = function(): (boolean, string?)
				return false, "stale"
			end
			w.kits(1)
			w.shields = {}
			w.repair()
			w.commit = nil
			w.repair()
			w.commit = function(): (boolean, string?)
				return false, "stale"
			end
			eq(w.store.wearBlock(w.player, SHIELD, "worn"), nil, "refused")
			eq(#w.shields .. " " .. w.dur("worn"), "0 50", "not told, not worn")
		end,
	},
	{
		name = "weapon ledger repair sequence: half the maximum per kit, then the missing part, then nothing",
		run = function(s)
			local w = newWorld(s)
			w.give("a", SHIELD, "Rare", 0)
			w.equip("a", "offhand")
			w.kits(5)
			local record, restored = w.repair()
			eq(record.condition.durability .. " " .. restored, "85 85", "ceil(170 / 2)")
			eq(w.dur("a"), 85, "stored")
			w.store.wearBlock(w.player, SHIELD, "a")
			eq(select(2, w.repair()), 85, "83 + 85")
			eq(select(2, w.repair()), 2, "only the missing part")
			eq(w.dur("a") .. " " .. w.kitCount(), "170 2", "full, one kit each")
			local before = w.record()
			record, restored = w.repair()
			eq(tostring(record) .. " " .. restored, "nil nothing", "full")
			check(w.record() == before and #w.warnings == 0, "refused without a trace")
			for round = 1, 20 do
				w.store.wearBlock(w.player, SHIELD, "a")
				w.kits(1)
				check(w.repair(), "round " .. round)
				eq(w.dur("a") .. " " .. w.kitCount(), "170 2", "round " .. round)
			end
		end,
	},
	{
		name = "weapon ledger repair double click: one kit repairs once, the second click is not-consumed",
		run = function(s)
			for kits = 1, 2 do
				local w = newWorld(s)
				w.give("a", SHIELD, "Common", 0)
				w.equip("a", "offhand")
				w.kits(kits)
				w.repair()
				local _, code = w.repair()
				eq(w.dur("a") .. " " .. w.kitCount(), 50 * kits .. " 0", "with " .. kits)
				eq(code, if kits == 1 then "not-consumed" else 50, "second answer")
				eq(#w.warnings, 0, "a missing kit is no fault")
			end
		end,
	},
	{
		name = "weapon ledger repair target: lowest share, ties by weapon, item id and instance id; only worn shields",
		run = function(s)
			local w = newWorld(s)
			w.kits(9)
			eq(select(2, w.repair()), "nothing", "no item")
			w.give("full", SWORD, "Common")
			w.stash("chest", DAGGER, w.attributes(DAGGER, "Common", 0))
			w.give("carried", SHIELD, "Common", 0)
			eq(select(2, w.repair()), "nothing", "undamaged, chest, carried shield")
			eq(w.kitCount(), 9, "no kit used")
			local spearMax = w.attributes(SPEAR, "Common").maxDurability
			w.give("spear", SPEAR, "Common", math.floor(spearMax * 0.6))
			w.give("epic", SHIELD, "Epic", 110)
			w.equip("epic", "offhand")
			check(110 > w.dur("spear"), "the shield has more points")
			eq(w.repair().itemId .. w.dur("epic"), SHIELD .. "220", "but the lower share")
			eq(w.repair().itemId .. w.dur("spear"), SPEAR .. spearMax, "then the spear")

			w = newWorld(s)
			w.kits(9)
			w.give("a", SHIELD, "Common", 0)
			w.equip("a", "offhand")
			w.give("b", SWORD, "Common", 0)
			w.give("d", DAGGER, "Common", 0)
			w.give("c", DAGGER, "Common", 0)
			w.equip("d", "weapon1")
			local order = {}
			for _ = 1, 4 do
				local before: any = {}
				for _, id in ipairs({ "a", "b", "c", "d" }) do
					before[id] = w.dur(id)
				end
				w.repair()
				for id, durability in pairs(before) do
					if w.dur(id) ~= durability then
						table.insert(order, id)
					end
				end
			end
			eq(table.concat(order, " "), "c d b a", "daggers by id, sword, shield")
		end,
	},
	{
		name = "weapon ledger repair broken: a hidden broken duplicate and a broken shield work again",
		run = function(s)
			local w = newWorld(s)
			w.kits(2)
			w.give("broken", DAGGER, "Epic", 0)
			w.give("good", DAGGER, "Common", 20)
			eq(w.store.bestFor(w.player, DAGGER).condition.durability, 20, "a hit uses the other one")
			w.repair()
			check(w.dur("broken") > 0 and w.dur("good") == 20, "the broken one")
			eq(w.store.bestFor(w.player, DAGGER).rarity, "Epic", "usable again")
			w = newWorld(s)
			w.kits(1)
			w.give("a", SHIELD, "Common", 1)
			w.equip("a", "offhand")
			eq(w.store.wearBlock(w.player, SHIELD, "a"), "broken", "breaks")
			w.repair()
			check(not w.store.isStackBroken(w.player, SHIELD, "a"), "blocks again")
			local notices = {}
			for _ = 1, 30 do
				table.insert(notices, w.store.wearBlock(w.player, SHIELD, "a"))
			end
			eq(table.concat(notices, " "), "low broken", "both notices once more")
		end,
	},
	{
		name = "weapon ledger repair is atomic: every refusal leaves the record table as it is, success is one step",
		run = function(s)
			local w = newWorld(s)
			w.give("a", DAGGER, "Common", 3)
			local before = w.record()
			local record, code = w.repair()
			eq(tostring(record) .. " " .. code, "nil not-consumed", "no kit")
			check(w.record() == before and #w.warnings == 0, "unchanged, no fault")
			w.kits(2)
			before = w.record()
			local function refused(label: string, warnings: number)
				record, code = w.repair()
				eq(tostring(record) .. " " .. code, "nil failed", label)
				check(w.record() == before, label .. ": the same record table")
				eq(w.kitCount() .. " " .. w.dur("a"), "2 3", label)
				eq(#w.warnings, warnings, label .. ": warnings")
			end
			w.plan = function(): (any, string?)
				return nil, "unavailable"
			end
			refused("refused plan", 1)
			w.plan = function(): any
				error("plan")
			end
			refused("raising plan", 2)
			w.plan = nil
			w.commit = function(): (boolean, string?)
				return false, "stale"
			end
			refused("refused commit", 3)
			w.commit = function(): any
				error("commit")
			end
			refused("raising commit", 4)
			refused("the same fault is told once", 4)
			w.commit = nil
			local revision, shown = before.revision, w.gate.revision(w.player)
			check(w.repair(), "works afterwards")
			eq(w.record().revision, revision + 1, "one batch")
			eq(w.gate.revision(w.player), shown + 1, "the client sees one step")
			eq(w.kitCount(), 1, "one kit")
			-- A rule code goes through unchanged.
			local quote = s.rules.repairQuote
			before = w.record()
			local broken = table.clone(s)
			broken.rules = table.clone(s.rules)
			broken.rules.repairQuote = function(): (any, string?)
				return nil, "invalid-value"
			end
			local other = newWorld(broken)
			other.give("a", DAGGER, "Common", 3)
			other.kits(1)
			eq(select(2, other.repair()), "invalid-value", "rule code")
			eq(other.kitCount(), 1, "kit kept")
			check(s.rules.repairQuote == quote and w.record() == before, "control")
		end,
	},
	{
		name = "weapon ledger wear refusals: no wear, no notice, no raise, one warning per code; the next hit works",
		run = function(s)
			local w = newWorld(s)
			local low = math.floor(w.attributes(DAGGER, "Common").maxDurability * 0.25)
			w.give("a", DAGGER, "Common", low + 1)
			w.store.swing(w.player, DAGGER)
			local before, shown = w.record(), w.gate.revision(w.player)
			local function refused(label: string, warnings: number)
				for _ = 1, 3 do
					local notice, record = w.hit(DAGGER)
					check(notice == nil and record == nil, label .. ": silent")
				end
				check(w.record() == before, label .. ": the same record table")
				eq(#w.warnings, warnings, label .. ": warnings")
			end
			w.plan = function(): (any, string?)
				return nil, "unavailable"
			end
			refused("refused plan", 1)
			w.plan = function(): any
				error("plan")
			end
			refused("raising plan", 2)
			w.plan = nil
			w.commit = function(): (boolean, string?)
				return false, "stale"
			end
			refused("refused commit", 3)
			w.commit = function(): any
				error("commit")
			end
			refused("raising commit", 4)
			w.store.releasePlayer(w.player)
			w.store.swing(w.player, DAGGER)
			refused("told again after a release", 5)
			w.commit = nil
			eq(w.hit(DAGGER), "low", "the next hit wears and tells")
			eq(w.dur("a"), low, "one point")
			eq(w.record().revision, before.revision + 1, "the record moved")
			eq(w.gate.revision(w.player), shown, "the number the client sends back did not")
		end,
	},
	{
		name = "weapon ledger odd entries: no attributes, damaged ones, an old catalog and rowless items never raise",
		run = function(s)
			local w = newWorld(s)
			w.put("bare", DAGGER, nil)
			w.put("wood", "Wood", nil)
			w.kits(3)
			w.equip("bare", "weapon1")
			eq(#w.store.recordsFor(w.player, DAGGER), 0, "no record")
			eq(next(w.store.stacksFor(w.player)), nil, "no stack")
			eq(next(w.store.conditionsFor(w.player)), nil, "no condition")
			eq(w.store.swing(w.player, DAGGER, "bare"), nil, "no swing")
			eq(w.hit(DAGGER), nil, "no wear")
			eq(w.store.wearBlock(w.player, DAGGER, "bare"), nil, "no block")
			check(not w.store.isStackBroken(w.player, DAGGER, "bare"), "not broken")
			check(not w.store.isStackBroken(w.player, "Wood", "wood"), "wood is not broken")
			eq(w.store.swing(w.player, "Wood"), nil, "no weapon")
			eq(select(2, w.repair()), "nothing", "no repair")

			-- Half of an older maximum and a roll far above the current range.
			local old = w.attributes(SWORD, "Rare")
			local max = old.maxDurability
			old.maxDurability, old.durability, old.damageRoll = max * 2, max, 100000
			w.put("old", SWORD, old)
			local record = w.store.bestFor(w.player, SWORD)
			eq(record.condition.durability, math.floor(max / 2), "the share")
			eq(record.condition.maxDurability, max, "the current maximum")
			eq(w.dur("old"), max, "a read stores nothing")
			w.store.swing(w.player, SWORD)
			w.hit(SWORD)
			eq(w.dur("old"), math.floor(max / 2) - 1, "wear stores the current scale")
			eq(w.entry("old").attributes.maxDurability, max, "with its maximum")
			check(w.repair(), "repairable")

			-- A definition without a usable damage: no record while it lasts, nothing is lost.
			w.defs[SWORD] = { Damage = 0 / 0 }
			local before = w.record()
			eq(w.store.bestFor(w.player, SWORD), nil, "no record")
			eq(w.hit(SWORD), nil, "no wear")
			check(w.record() == before, "unchanged")
			w.defs[SWORD] = nil
			check(w.store.bestFor(w.player, SWORD), "back again")

			-- Attributes that no rule would let in, straight from a foreign record.
			for index, attributes in
				ipairs({
					"text",
					{},
					{ durability = "0" },
					{
						rarity = "Common",
						damageRoll = 1,
						durability = 1,
						maxDurability = 1,
						rev = 0,
						enchant = 1,
					},
					{ rarity = "Mythic", damageRoll = 1, durability = 0 / 0, maxDurability = 1, rev = 0 },
				} :: { any })
			do
				local entry = {
					instanceId = "x",
					itemId = DAGGER,
					quantity = 1,
					location = "equipped",
					slot = "weapon1",
					attributes = attributes,
				}
				local store = s.module.new({
					api = w.api,
					itemRules = s.rules,
					rows = w.rows,
					getDef = s.catalog.Get,
					lowDurability = 0.25,
					slotOrder = { "weapon1" },
					salt = 1,
					limits = { records = 64, loose = 64, shields = 32 },
					record = function(): any
						return { entries = { entry } }
					end,
					userId = function(): number
						return USER
					end,
					plan = function(): any
						error("must not plan")
					end,
					commit = function(): any
						error("must not commit")
					end,
				})
				local label = "garbage " .. index
				eq(store.swing(1, DAGGER, "x"), nil, label)
				eq(#store.recordsFor(1, DAGGER), 0, label)
				eq(next(store.stacksFor(1)), nil, label)
				eq(store.isStackBroken(1, DAGGER, "x"), false, label)
				eq(select(2, store.repair(1, KIT)), "nothing", label)
			end
			eq(#w.warnings + #w.faults, 0, "no fault")
		end,
	},
	{
		name = "weapon ledger keeps enchantment, roll and rarity; the operation list never reaches the entries",
		run = function(s)
			local w = newWorld(s)
			local attributes = w.attributes(DAGGER, "Rare", 10)
			attributes.enchant = { element = "Frost", charges = 4, maxCharges = 10 }
			w.put("a", DAGGER, attributes)
			w.kits(4)
			w.store.swing(w.player, DAGGER)
			for round = 1, 4 do
				w.hit(DAGGER)
				local view = w.repair()
				eq(#view.condition.ops, 0, "the view shows what is stored")
				local stored = w.entry("a").attributes
				eq(stored.ops, nil, "no operation list")
				eq(
					stored.rarity .. " " .. stored.damageRoll,
					"Rare " .. attributes.damageRoll,
					"round " .. round
				)
				check(deepEqual(stored.enchant, attributes.enchant), "enchantment")
				eq(stored.rev, round * 2, "one step per change")
				eq(view.condition.durability, stored.durability, "view and entry agree")
			end
		end,
	},
	{
		name = "weapon ledger seeded play: units and ids stay, every durability matches a model",
		run = function(s)
			for seed = 1, 6 do
				local w = newWorld(s)
				local rng = newRng(seed * 7919)
				local itemOf: { [string]: string } =
					{ a = DAGGER, b = DAGGER, c = DAGGER, d = SWORD, e = SHIELD, f = SHIELD }
				local ids = { "a", "b", "c", "d", "e", "f" }
				local model: { [string]: number } = {}
				local max: { [string]: number } = {}
				for _, id in ipairs(ids) do
					local rarity = ({ "Common", "Rare", "Epic" })[rng(3)]
					max[id] = w.attributes(itemOf[id], rarity).maxDurability
					model[id] = rng(max[id])
					w.give(id, itemOf[id], rarity, model[id])
				end
				local kits = 25
				w.kits(kits)
				local slots = { weapon1 = "", weapon2 = "", offhand = "" }
				local done = { hit = 0, block = 0, repair = 0, move = 0 }
				local function slotOf(id: string): string?
					for slot, worn in pairs(slots) do
						if worn == id then
							return slot
						end
					end
					return nil
				end
				for step = 1, 250 do
					local label = "seed " .. seed .. " step " .. step
					local id = ids[rng(#ids)]
					local slot, location = slotOf(id), w.entry(id).location
					local action = rng(6)
					if action <= 2 then
						-- Any worn weapon, or a shield block; often several times.
						if slot == "offhand" then
							w.store.wearBlock(w.player, itemOf[id], id)
							model[id] = math.max(0, model[id] - 2)
							done.block += 1
						elseif slot then
							check(w.store.swing(w.player, itemOf[id], id), label .. ": swing")
							for _ = 1, rng(8) do
								w.hit(itemOf[id])
								model[id] = math.max(0, model[id] - 1)
							end
							done.hit += 1
						end
					elseif action == 3 then
						local target: string? = nil
						for _, other in ipairs({ "a", "b", "c", "d", "e", "f" }) do
							local where = w.entry(other).location
							local usable = where == "equipped"
								or (where == "carried" and itemOf[other] ~= SHIELD)
							-- This order is the tie order: daggers, sword, shields.
							if
								usable
								and model[other] < max[other]
								and (target == nil or model[other] * max[target] < model[target] * max[other])
							then
								target = other
							end
						end
						local record, code = w.repair()
						if target ~= nil and kits > 0 then
							check(record, label .. ": repair " .. tostring(code))
							model[target] = math.min(max[target], model[target] + math.ceil(max[target] / 2))
							kits -= 1
							done.repair += 1
						else
							eq(code, if target == nil then "nothing" else "not-consumed", label)
						end
					elseif action == 4 and location == "carried" then
						local free = nil
						for _, name in
							ipairs(if itemOf[id] == SHIELD then { "offhand" } else { "weapon1", "weapon2" })
						do
							if (slots :: any)[name] == "" then
								free = name
								break
							end
						end
						if free ~= nil then
							w.equip(id, free);
							(slots :: any)[free] = id
							done.move += 1
						end
					elseif action == 5 and slot then
						if rng(2) == 1 then
							w.unequip(id)
						else
							w.deposit(id)
						end
						(slots :: any)[slot] = ""
						done.move += 1
					elseif action == 6 then
						if location == "stash" then
							w.withdraw(id, itemOf[id])
							done.move += 1
						elseif location == "carried" then
							w.gate.layout(
								w.player,
								{ kind = "move", id = id, x = rng(10) - 1, y = rng(6) - 1, rot = 0 }
							)
						end
					end
					local weapons = 0
					for _, entry in ipairs(w.record().entries) do
						if entry.itemId ~= KIT then
							weapons += 1
							eq(itemOf[entry.instanceId], entry.itemId, label .. ": id and item")
							eq(entry.quantity, 1, label .. ": one unit")
							eq(
								entry.attributes.durability,
								model[entry.instanceId],
								label .. ": " .. entry.instanceId
							)
						end
					end
					eq(weapons, #ids, label .. ": units")
					eq(w.kitCount(), kits, label .. ": kits")
				end
				for name, n in pairs(done) do
					check(n > 0, "seed " .. seed .. " never did " .. name)
				end
				eq(#w.warnings + #w.faults, 0, "no fault")
			end
		end,
	},
	{
		name = "weapon ledger source: unwired, standalone, no access to the store below the gate",
		run = function(s)
			local text = s.read(MODULE)
			for _, word in ipairs({ "LedgerStore", "ItemLedger", "require(", "game:", "task.", "coroutine" }) do
				check(not string.find(text, word, 1, true), "the module names " .. word)
			end
			local seen = false
			for _, path in ipairs(s.list("src")) do
				if path == MODULE then
					seen = true
				else
					check(not string.find(s.read(path), "WeaponLedger", 1, true), path .. " names it")
				end
			end
			check(seen, "the module was listed")
		end,
	},
}

return cases
