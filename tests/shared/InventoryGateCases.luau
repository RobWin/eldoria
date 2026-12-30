--!strict
-- Tests for src/shared/Eldoria/InventoryGate.luau and the vendor Inventory capacity-gate seam (G2b-1).
-- Subject: { gate, owner, grid, items, newVendor, read, listAll }.
--   * gate / owner / grid are the real Eldoria modules, items the real ItemData.Items.
--   * newVendor(extraDefs?) -> (Inventory, newPlayer) loads a FRESH copy of the REAL vendor
--     systems/Inventory.luau with a fake Roblox environment (fake Player attributes, fake registries),
--     so the property test runs the vendor's own addQty/removeQty/clearAll/addUpTo code.
type Case = { name: string, run: (any) -> () }

local function newRng(seed: number): (number) -> number
	local state = seed % 2147483647
	if state <= 0 then
		state += 2147483646
	end
	return function(n: number): number
		state = (state * 48271) % 2147483647
		return state % n + 1
	end
end

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function makeGate(subject: any, width: number?, height: number?, warn: ((string) -> ())?): any
	local counter = 0
	return subject.gate.new({
		gridOwner = subject.owner,
		gridInventory = subject.grid,
		defs = function(itemId: string)
			return subject.items[itemId]
		end,
		newId = function(): string
			counter += 1
			return "g" .. counter
		end,
		width = width,
		height = height,
		warn = warn,
	})
end

local function condition(durability: number): any
	return { rarity = "Common", durability = durability, maxDurability = 100, rev = 0 }
end

-- A gate whose player carries one sword ("sword") and three herbs, plus the warnings it raised.
local function attributeSetup(subject: any): (any, any, { string })
	local warnings: { string } = {}
	local gate = makeGate(subject, nil, nil, function(text)
		table.insert(warnings, text)
	end)
	local p = {}
	gate.seed(p, {
		{
			instanceId = "sword",
			itemId = "OldSword",
			quantity = 1,
			secured = false,
			x = 1,
			y = 1,
			rotated = false,
			attributes = condition(10),
		},
		{
			instanceId = "herbs",
			itemId = "Herb",
			quantity = 3,
			secured = false,
			x = 5,
			y = 1,
			rotated = false,
		},
	})
	return gate, p, warnings
end

local function setTo(id: string, durability: number): { any }
	return { { instanceId = id, attributes = condition(durability) } }
end

local function wear(gate: any, p: any, durability: number)
	local planned, code = gate.planAttributes(p, { set = setTo("sword", durability) })
	if planned == nil then
		error("wear plan: " .. tostring(code), 2)
	end
	expect(gate.commit(p, planned) == true, "wear commit")
end

local function add(gate: any, player: any, itemId: string, n: number): (boolean, string?)
	local planned, code = gate.plan(player, { kind = "add", itemId = itemId, n = n })
	if planned == nil then
		return false, code
	end
	local ok, why = gate.commit(player, planned)
	return ok, why
end

local function deepEq(a: any, b: any): boolean
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not deepEq(v, b[k]) then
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

-- A fake source and sink of attributes behind ctx.instances: every weapon unit that is claimed takes the next entry of
-- `source`, everything that departs lands in `sink`. Only settle writes; `asked` logs every question.
local function newPool(subject: any, durabilities: { number }): any
	local pool: any = { serial = 0, source = {}, sink = {}, asked = {}, opened = {}, settles = 0, hooks = {} }
	for _, durability in durabilities do
		table.insert(pool.source, condition(durability))
	end
	function pool.open(player: any, origin: string): any
		table.insert(pool.opened, origin)
		local serial, taken, departed = pool.serial, 0, {}
		return {
			claim = function(itemId: string, instanceId: string): any?
				table.insert(pool.asked, "claim " .. itemId)
				if pool.hooks.claim ~= nil then
					return pool.hooks.claim(player, instanceId)
				end
				if subject.items[itemId].weaponType == nil or pool.source[taken + 1] == nil then
					return nil
				end
				taken += 1
				return pool.source[taken]
			end,
			depart = function(entry: any): boolean
				table.insert(pool.asked, "depart " .. entry.instanceId)
				table.insert(departed, entry)
				return pool.hooks.depart == nil or pool.hooks.depart(entry)
			end,
			check = function(): boolean
				if pool.hooks.check ~= nil then
					return pool.hooks.check()
				end
				return pool.serial == serial
			end,
			settle = function()
				pool.settles += 1
				pool.serial += 1
				if pool.hooks.settle ~= nil then
					pool.hooks.settle()
				end
				for _ = 1, taken do
					table.remove(pool.source, 1)
				end
				for _, entry in departed do
					table.insert(pool.sink, entry.instanceId)
				end
			end,
		}
	end
	-- Everything a plan must not touch.
	function pool.mark(): string
		local parts = { tostring(pool.serial), tostring(pool.settles) }
		for _, one in pool.source do
			table.insert(parts, "s" .. one.durability)
		end
		for _, id in pool.sink do
			table.insert(parts, id)
		end
		return table.concat(parts, " ")
	end
	return pool
end

local function pooledGate(subject: any, pool: any?): (any, any, { string })
	local warnings: { string } = {}
	local counter = 0
	local gate = subject.gate.new({
		gridOwner = subject.owner,
		gridInventory = subject.grid,
		defs = function(itemId: string)
			return subject.items[itemId]
		end,
		newId = function(): string
			counter += 1
			return "g" .. counter
		end,
		warn = function(text: string)
			table.insert(warnings, text)
		end,
		instances = pool,
	})
	return gate, {}, warnings
end

local function mustPlan(planned: any, code: string?): any
	if planned == nil then
		error("plan refused: " .. tostring(code), 2)
	end
	return planned
end

-- "location:durability" of every unit of an item, "-" without attributes, in record order.
local function unitsOf(gate: any, p: any, itemId: string): string
	local parts = {}
	for _, entry in gate.store.record(p).entries do
		if entry.itemId == itemId then
			local attributes = entry.attributes
			local text = if attributes == nil then "-" else tostring(attributes.durability)
			table.insert(parts, entry.location .. ":" .. text)
		end
	end
	return table.concat(parts, " ")
end

local function intoChest(gate: any, p: any, id: string, itemId: string, quantity: number, attributes: any?)
	gate.join(p)
	local ok, code, reason = gate.bulk.apply(p, {
		{
			op = "grant",
			instanceId = id,
			itemId = itemId,
			quantity = quantity,
			secured = false,
			location = "stash",
			attributes = attributes,
		},
	})
	expect(ok, "chest: " .. tostring(code) .. " " .. tostring(reason))
end

local function withdraw(gate: any, p: any, id: string, itemId: string, quantity: number): any
	return mustPlan(gate.planStash(p, {
		kind = "withdraw",
		itemId = itemId,
		quantity = quantity,
		chest = { take = { { instanceId = id, quantity = quantity } } },
	}))
end

local PLAYER_IDS = { "OldSword", "StoneAxe", "ElderStaff", "Wood", "WolfPelt", "Herb", "BanditCoin" }

local cases: { Case } = {
	{
		name = "plan never mutates; commit applies exactly the planned op",
		run = function(s)
			local gate = makeGate(s)
			local p = {}
			local planned, code = gate.plan(p, { kind = "add", itemId = "Wood", n = 25 })
			expect(planned ~= nil and code == nil, "plan add Wood 25")
			expect(next(gate.totals(p)) == nil, "plan must not mutate")
			expect(select(1, gate.commit(p, planned)) == true, "commit")
			expect(gate.totals(p).Wood == 25, "committed total")
			local rem, rcode = gate.plan(p, { kind = "remove", itemId = "Wood", n = 5 })
			expect(rem ~= nil and rcode == nil, "plan remove")
			expect(gate.totals(p).Wood == 25, "remove plan must not mutate")
			gate.commit(p, rem)
			expect(gate.totals(p).Wood == 20, "after remove")
		end,
	},
	{
		name = "a refused plan changes nothing: full, insufficient, bad op, bad amount, unknown item",
		run = function(s)
			local gate = makeGate(s)
			local p = {}
			for _ = 1, 7 do
				expect(add(gate, p, "OldSword", 1), "seven swords fit (56 of 60 cells)")
			end
			local before = gate.mark(p)
			local planned, code = gate.plan(p, { kind = "add", itemId = "OldSword", n = 1 })
			expect(planned == nil and code == "full", "eighth sword: full, got " .. tostring(code))
			local _, c2 = gate.plan(p, { kind = "remove", itemId = "OldSword", n = 8 })
			expect(c2 == "insufficient", "insufficient, got " .. tostring(c2))
			local _, c3 = gate.plan(p, { kind = "remove", itemId = "Wood", n = 1 })
			expect(c3 == "insufficient", "absent item is insufficient")
			local _, c4 = gate.plan(p, { kind = "sell", itemId = "Wood", n = 1 })
			expect(c4 == "bad-op", "bad op")
			for _, n in { 0, -1, 1.5, math.huge } do
				local _, c = gate.plan(p, { kind = "add", itemId = "Wood", n = n })
				expect(c == "bad-amount", "bad amount " .. tostring(n))
			end
			local _, c5 = gate.plan(p, { kind = "add", itemId = "NoSuchItem", n = 1 })
			expect(c5 == "unknown-item", "unknown item, got " .. tostring(c5))
			expect(gate.mark(p) == before, "state identity unchanged after refusals")
			expect(gate.totals(p).OldSword == 7, "totals unchanged")
		end,
	},
	{
		name = "commit of a stale plan is refused and mutates nothing",
		run = function(s)
			local gate = makeGate(s)
			local p = {}
			local first = gate.plan(p, { kind = "add", itemId = "Wood", n = 3 })
			expect(add(gate, p, "Herb", 2), "other mutation")
			local ok, code = gate.commit(p, first)
			expect(ok == false and code == "stale", "stale commit refused")
			expect(
				gate.totals(p).Wood == nil and gate.totals(p).Herb == 2,
				"stale commit left the state alone"
			)
			local ok2, code2 = gate.commit(p, nil :: any)
			expect(ok2 == false and code2 == "bad-op", "nil planned")
		end,
	},
	{
		name = "fitCount: units that fit, monotone with plan, zero for bad input",
		run = function(s)
			local gate = makeGate(s)
			local p = {}
			-- 10x6 = 60 cells, Wood is 1x2 with stack 10: 30 stacks = 300 units.
			expect(gate.fitCount(p, "Wood", 1000) == 300, "300 Wood fit an empty bag")
			expect(gate.fitCount(p, "Wood", 7) == 7, "wanted fits")
			expect(next(gate.totals(p)) == nil, "fitCount must not mutate")
			expect(add(gate, p, "OldSword", 1) and add(gate, p, "StoneAxe", 1), "tools")
			-- 8 + 6 = 14 cells used, 46 left = 23 stacks of Wood = 230 units.
			local fit = gate.fitCount(p, "Wood", 1000)
			expect(fit == 230, "fit after tools: " .. fit)
			expect(add(gate, p, "Wood", fit), "planning exactly fitCount succeeds")
			local _, code = gate.plan(p, { kind = "add", itemId = "Wood", n = 1 })
			expect(code == "full", "one more refused")
			expect(gate.fitCount(p, "Wood", 5) == 0, "nothing fits when full")
			expect(gate.fitCount(p, "Wood", 0) == 0 and gate.fitCount(p, "Wood", -3) == 0, "bad wanted")
			expect(gate.fitCount(p, "NoSuchItem", 3) == 0, "unknown item")
			expect(gate.fitCount(p, "Wood", 1.5) == 0, "non-integer wanted")
		end,
	},
	{
		name = "clear and leave; players are independent; nobody but the Port brings a player back",
		run = function(s)
			local gate = makeGate(s)
			local a, b = {}, {}
			expect(add(gate, a, "Wood", 5) and add(gate, a, "Herb", 3), "a")
			expect(add(gate, b, "OldSword", 1), "b")
			local rev = gate.revision(a)
			local planned = gate.planClear(a)
			expect(planned ~= nil and #planned.changes == 2, "both items go")
			expect(planned.changes[1].delta < 0 and gate.totals(a).Wood == 5, "a plan changes nothing")
			expect(gate.commit(a, planned) and next(gate.totals(a)) == nil, "cleared")
			expect(gate.revision(a) == rev + 1, "one batch")
			expect(gate.totals(b).OldSword == 1, "clear is per player")
			local empty = gate.planClear(a)
			expect(empty ~= nil and empty.token == nil and gate.commit(a, empty), "empty: nothing to commit")
			expect(gate.revision(a) == rev + 1, "and no new revision")
			local late = gate.plan(b, { kind = "add", itemId = "Wood", n = 1 })
			gate.leave(b)
			local ok, code = gate.commit(b, late)
			expect(ok == false and code == "stale", "a late commit is refused")
			expect(next(gate.totals(b)) == nil and gate.revision(b) == 0, "reads empty")
			for _, plan in
				{
					gate.plan(b, { kind = "add", itemId = "Wood", n = 1 }) or "none",
					gate.planExchange(b, {}, { Wood = 1 }) or "none",
					gate.planClear(b) or "none",
					gate.planEquipment(b, {}) or "none",
				}
			do
				expect(plan == "none", "no plan without a record")
			end
			expect(select(2, gate.plan(b, { kind = "add", itemId = "Wood", n = 1 })) == "unavailable", "code")
			expect(select(2, gate.layout(b, { kind = "rotate", id = "g1" })) == "unavailable", "layout")
			expect(gate.store.record(b) == nil, "no record came back")
		end,
	},
	{
		name = "checkInvariant compares per item id with getQty and reports differences",
		run = function(s)
			local gate = makeGate(s)
			local p = {}
			expect(add(gate, p, "Wood", 12) and add(gate, p, "Herb", 4), "setup")
			local ledger: { [string]: number } = { Wood = 12, Herb = 4 }
			local function getQty(id: string): number
				return ledger[id] or 0
			end
			local ok, diffs = gate.checkInvariant(p, getQty)
			expect(ok == true and #diffs == 0, "consistent")
			ledger.Wood = 11
			local ok2, diffs2 = gate.checkInvariant(p, getQty)
			expect(ok2 == false and #diffs2 == 1 and diffs2[1].itemId == "Wood", "mismatch found")
			expect(diffs2[1].grid == 12 and diffs2[1].ledger == 11, "difference values")
			ledger.Wood = 12
			ledger.Bread = 2
			local ok3, diffs3 = gate.checkInvariant(p, getQty, { "Bread" })
			expect(
				ok3 == false and diffs3[1].itemId == "Bread" and diffs3[1].grid == 0,
				"extra id not in the grid"
			)
			local ok4 = gate.checkInvariant(p, getQty)
			expect(ok4 == true, "without extraIds the vendor-only id is invisible (documented)")
		end,
	},

	-- ── vendor Inventory seam (real vendor module, fake environment) ───────────────────────────────
	{
		name = "vendor without a gate behaves as before, and addQty no longer writes slots before refusing",
		run = function(s)
			local inv, newPlayer = s.newVendor({ Pebble = { id = "Pebble", stack = 3 } })
			local p = newPlayer(2)
			expect(inv.add(p, "Wood", 5) and inv.getQty(p, "Wood") == 5, "plain add")
			expect(inv.remove(p, "Wood", 2) and inv.getQty(p, "Wood") == 3, "plain remove")
			expect(inv.addUpTo(p, "Wood", 4) == 4 and inv.getQty(p, "Wood") == 7, "plain addUpTo")
			expect(inv.remove(p, "Wood", 99) == false and inv.getQty(p, "Wood") == 7, "remove refused")
			-- Partial-write regression: 2 slots of stack 3 hold 6; Wood already uses slot 1, so only
			-- slot 2 is free (3 Pebble). 10 Pebble must be refused WITHOUT leaving the first 3 behind.
			expect(inv.add(p, "Pebble", 10) == false, "refused")
			expect(
				inv.getQty(p, "Pebble") == 0,
				"no partial write after a refusal: " .. inv.getQty(p, "Pebble")
			)
			expect(inv.getQty(p, "Wood") == 7, "other stacks unchanged")
			expect(
				inv.add(p, "Pebble", 3) == true and inv.getQty(p, "Pebble") == 3,
				"an exact fit still works"
			)
			expect(inv.hasCapacityGate() == false, "no gate by default")
		end,
	},
	{
		name = "vendor with a gate: refusal changes nothing, success keeps vendor and grid equal",
		run = function(s)
			local inv, newPlayer = s.newVendor()
			local gate = makeGate(s)
			inv.setCapacityGate(gate)
			local p = newPlayer(64)
			for _ = 1, 7 do
				expect(inv.add(p, "OldSword", 1), "sword")
			end
			local slotsBefore = inv.getSlots(p)
			expect(inv.add(p, "OldSword", 1) == false, "full: refused")
			expect(deepEq(inv.getSlots(p), slotsBefore), "refusal wrote no slot")
			expect(gate.totals(p).OldSword == 7 and inv.getQty(p, "OldSword") == 7, "ledgers equal")
			expect(inv.remove(p, "OldSword", 8) == false, "insufficient refused")
			expect(inv.remove(p, "OldSword", 2) and gate.totals(p).OldSword == 5, "remove commits the grid")
			-- addUpTo asks the grid once and grants what fits.
			local granted = inv.addUpTo(p, "Wood", 1000)
			expect(granted > 0 and granted < 1000, "addUpTo grants what fits: " .. granted)
			expect(
				gate.totals(p).Wood == granted and inv.getQty(p, "Wood") == granted,
				"addUpTo counted once"
			)
			local okInv = gate.checkInvariant(p, function(id: string)
				return inv.getQty(p, id)
			end)
			expect(okInv, "invariant after mixed operations")
			expect(inv.hasCapacityGate() == true, "gate installed")
			inv.setCapacityGate(nil)
			expect(inv.hasCapacityGate() == false, "gate removable")
			expect(inv.add(p, "OldSword", 1), "without a gate the vendor accepts again")
		end,
	},
	{
		name = "vendor with a gate: slot exhaustion, a throwing commit and a stale commit all restore the slots",
		run = function(s)
			-- 1. grid fits but the vendor has no free slot: restored, grid not committed.
			local inv, newPlayer = s.newVendor()
			local gate = makeGate(s)
			inv.setCapacityGate(gate)
			local p = newPlayer(1)
			expect(inv.add(p, "Wood", 5), "first id takes the only slot")
			expect(inv.add(p, "Herb", 2) == false, "no vendor slot: refused")
			expect(
				inv.getQty(p, "Herb") == 0 and gate.totals(p).Herb == nil,
				"nothing written, nothing committed"
			)

			-- 2. commit raises: refused, slots rebuilt from the ledger.
			for _, commit in
				{
					function(): any
						error("boom")
					end,
					function(): any
						return false, "stale"
					end,
				} :: { any }
			do
				local inv2, newPlayer2 = s.newVendor()
				local real = makeGate(s)
				local failing = table.clone(real)
				inv2.setCapacityGate(failing)
				local p2 = newPlayer2(8)
				expect(inv2.add(p2, "Wood", 12) and inv2.add(p2, "Herb", 1), "before")
				failing.commit = commit
				local record = real.store.record(p2)
				local ok, code = inv2.add(p2, "Wood", 5)
				expect(ok == false and code == "unavailable", "refused: " .. tostring(code))
				expect(inv2.remove(p2, "Wood", 3) == false, "remove too")
				expect(
					select(2, inv2.exchange(p2, { Wood = 2 }, { Bread = 1 })) == "unavailable",
					"exchange too"
				)
				expect(not pcall(inv2.clearAll, p2), "a clear that is refused raises")
				expect(inv2.getQty(p2, "Wood") == 12 and inv2.getQty(p2, "Herb") == 1, "slots as before")
				expect(inv2.getQty(p2, "Bread") == 0 and real.store.record(p2) == record, "ledger as before")
			end
		end,
	},
	{
		name = "vendor with a gate: clearAll resets the grid; equip, unequip, restoreEquip fail closed",
		run = function(s)
			local inv, newPlayer = s.newVendor({
				Satchel = {
					id = "Satchel",
					stack = 1,
					backpack = { slots = 3, maxWeight = 1 },
					equipment = { slot = "back" },
				},
			})
			local gate = makeGate(s)
			local p = newPlayer(64)
			-- Without a gate the equip path works (sanity).
			expect(inv.add(p, "Satchel", 1), "satchel")
			expect(inv.equip(p, 1) == true, "equip without a gate")
			expect(p:GetAttribute("EquipSlot_Back") == "Satchel", "equipped")
			expect(inv.unequip(p, "back") == true, "unequip without a gate")
			inv.setCapacityGate(gate)
			expect(inv.getQty(p, "Satchel") == 1, "satchel back in the inventory")
			local slots = inv.getSlots(p)
			expect(inv.equip(p, 1) == false, "equip fails closed")
			expect(p:GetAttribute("EquipSlot_Back") == nil, "equip attribute untouched")
			expect(deepEq(inv.getSlots(p), slots), "equip wrote no slot")
			p:SetAttribute("EquipSlot_Back", "Satchel")
			local ok, why = inv.unequip(p, "back")
			expect(ok == false and why ~= nil, "unequip fails closed")
			expect(p:GetAttribute("EquipSlot_Back") == "Satchel", "unequip must not clear the attribute")
			p:SetAttribute("EquipSlot_Back", nil)
			expect(inv.restoreEquip(p, "back", "Satchel") == false, "restoreEquip fails closed")
			expect(p:GetAttribute("EquipSlot_Back") == nil, "restoreEquip touched nothing")
			-- clearAll resets the grid.
			expect(add(gate, p, "Wood", 5), "grid-only add")
			inv.clearAll(p)
			expect(next(gate.totals(p)) == nil and #inv.getSlots(p) == 0, "clearAll empties vendor and grid")
		end,
	},
	{
		name = "seeded property test: 1000 operations x 4 seeds keep grid == vendor ledger, refusals change nothing",
		run = function(s)
			local totalRefusals, totalSuccesses = 0, 0
			for _, seed in ipairs({ 11, 202, 3003, 40004 }) do
				local rng = newRng(seed)
				local inv, newPlayer = s.newVendor()
				local gate = makeGate(s)
				inv.setCapacityGate(gate)
				local p = newPlayer(64)
				local model: { [string]: number } = {}
				local function getQty(id: string): number
					return inv.getQty(p, id)
				end
				local function snapshotState(): any
					return { slots = inv.getSlots(p), grid = gate.mark(p) }
				end
				local function check(label: string)
					for _, id in PLAYER_IDS do
						expect(getQty(id) == (model[id] or 0), label .. ": model vs vendor for " .. id)
					end
					local ok, diffs = gate.checkInvariant(p, getQty, PLAYER_IDS)
					expect(ok, label .. ": grid total ~= vendor count (" .. #diffs .. " differences)")
				end
				for step = 1, 1000 do
					local label = "seed " .. seed .. " step " .. step
					local roll = rng(100)
					local id = PLAYER_IDS[rng(#PLAYER_IDS)]
					local before = snapshotState()
					if roll <= 40 then
						local n = rng(12)
						if inv.add(p, id, n) then
							model[id] = (model[id] or 0) + n
							totalSuccesses += 1
						else
							totalRefusals += 1
							local after = snapshotState()
							expect(
								deepEq(after.slots, before.slots) and after.grid == before.grid,
								label .. ": add refusal mutated"
							)
						end
					elseif roll <= 65 then
						local n = rng(10)
						if inv.remove(p, id, n) then
							model[id] = (model[id] or 0) - n
							totalSuccesses += 1
						else
							totalRefusals += 1
							expect((model[id] or 0) < n, label .. ": remove refused although held")
							local after = snapshotState()
							expect(
								deepEq(after.slots, before.slots) and after.grid == before.grid,
								label .. ": remove refusal mutated"
							)
						end
					elseif roll <= 85 then
						local n = rng(40)
						local granted = inv.addUpTo(p, id, n)
						expect(granted >= 0 and granted <= n, label .. ": addUpTo range")
						model[id] = (model[id] or 0) + granted
						-- addUpTo is maximal: one more unit would be refused by the grid.
						if granted < n then
							local _, code = gate.plan(p, { kind = "add", itemId = id, n = 1 })
							expect(code == "full", label .. ": addUpTo stopped early")
						end
					elseif roll <= 88 then
						inv.clearAll(p)
						for k in model do
							model[k] = 0
						end
					else
						-- Craft-like basket: remove two ingredients, add one output, undo on failure.
						local ing1, ing2 = PLAYER_IDS[rng(#PLAYER_IDS)], PLAYER_IDS[rng(#PLAYER_IDS)]
						local out = PLAYER_IDS[rng(#PLAYER_IDS)]
						local need1 = rng(3)
						local need2 = if ing2 == ing1 then 0 else rng(3)
						local removed: { { id: string, n: number } } = {}
						local ok = true
						for _, part in ipairs({ { id = ing1, n = need1 }, { id = ing2, n = need2 } }) do
							if part.n > 0 then
								if inv.remove(p, part.id, part.n) then
									table.insert(removed, part)
								else
									ok = false
									break
								end
							end
						end
						local outN = rng(4)
						if ok and not inv.add(p, out, outN) then
							ok = false
						end
						if ok then
							for _, pair in removed do
								model[pair.id] = (model[pair.id] or 0) - pair.n
							end
							model[out] = (model[out] or 0) + outN
							totalSuccesses += 1
						else
							totalRefusals += 1
							-- Roll back: every removed stack fits again (it was just freed).
							for _, pair in removed do
								expect(inv.add(p, pair.id, pair.n), label .. ": craft rollback must fit")
							end
						end
					end
					check(label)
				end
			end
			expect(
				totalRefusals > 50,
				"the property test must hit full/insufficient often: " .. totalRefusals
			)
			expect(totalSuccesses > 200, "and succeed often: " .. totalSuccesses)
		end,
	},

	-- ── G2b-2a: pure basket check, add order, load split, vendor canAccept ────────────────────────
	{
		name = "gate.canAcceptBasket is pure; addOrder is larger footprint first then itemId",
		run = function(s)
			local gate = makeGate(s)
			local p = {}
			local before = gate.mark(p)
			expect(gate.canAcceptBasket(p, { OldSword = 1, Wood = 3, Herb = 2 }) == true, "empty grid fits")
			expect(gate.canAcceptBasket(p, { OldSword = 8 }) == false, "eight swords are 64 cells")
			expect(gate.canAcceptBasket(p, { NoSuchItem = 1 }) == false, "unknown item")
			expect(gate.canAcceptBasket(p, { Wood = 0 }) == false, "bad ledger")
			expect(gate.mark(p) == before and next(gate.totals(p)) == nil, "nothing mutated")
			local order = gate.addOrder({ Herb = 1, Wood = 1, OldSword = 1, Bread = 1, StoneAxe = 1 })
			expect(
				table.concat(order, ",") == "OldSword,StoneAxe,Wood,Bread,Herb",
				"order: " .. table.concat(order, ",")
			)
			-- alsoRemoving is taken out first; stacks merge.
			for _ = 1, 7 do
				expect(add(gate, p, "OldSword", 1), "seven swords")
			end
			expect(gate.canAcceptBasket(p, { OldSword = 1 }) == false, "full")
			expect(gate.canAcceptBasket(p, { OldSword = 1 }, { OldSword = 1 }) == true, "swap fits")
			expect(add(gate, p, "Wood", 5), "wood stack")
			expect(gate.canAcceptBasket(p, { Wood = 5 }) == true, "tops up the existing stack")
		end,
	},
	{
		name = "gate.loadSplit is non-mutating, conserves counts and overflows what does not fit",
		run = function(s)
			local gate = makeGate(s)
			local p = {}
			expect(add(gate, p, "Herb", 3), "existing state")
			local before = gate.mark(p)
			local counts: { [string]: number } = { OldSword = 9, Wood = 40, Herb = 2, NoSuchItem = 4 }
			local fitting, overflow, code = gate.loadSplit(counts)
			expect(code == nil, "no code")
			for id, n in counts do
				expect((fitting[id] or 0) + (overflow[id] or 0) == n, "conserved " .. id)
			end
			expect((overflow.OldSword or 0) >= 1 and overflow.NoSuchItem == 4, "overflow and unknown")
			expect(gate.mark(p) == before and gate.totals(p).Herb == 3, "player state untouched")
			local _, _, bad = gate.loadSplit({ Wood = -1 })
			expect(bad ~= nil, "malformed ledger reports a code")
		end,
	},
	{
		name = "property: canAcceptBasket == adding in addOrder succeeds item by item (300 trials)",
		run = function(s)
			local yes, no = 0, 0
			for trial = 1, 300 do
				local rng = newRng(trial * 7919)
				local gate = makeGate(s)
				local p = {}
				for _ = 1, rng(10) - 1 do
					add(gate, p, PLAYER_IDS[rng(#PLAYER_IDS)], rng(30))
				end
				local basket: { [string]: number } = {}
				for _ = 1, rng(3) do
					local id = PLAYER_IDS[rng(#PLAYER_IDS)]
					basket[id] = (basket[id] or 0) + rng(if id == "Wood" or id == "BanditCoin" then 80 else 4)
				end
				local removing: { [string]: number }? = nil
				if rng(2) == 1 then
					local held = gate.totals(p)
					for id, n in held do
						if rng(2) == 1 then
							removing = removing or {}
							(removing :: any)[id] = rng(n)
						end
					end
				end
				local snap = gate.mark(p)
				local predicted = gate.canAcceptBasket(p, basket, removing)
				expect(gate.mark(p) == snap, "trial " .. trial .. ": the check mutated")
				if removing ~= nil then
					for id, n in removing do
						local planned = gate.plan(p, { kind = "remove", itemId = id, n = n })
						expect(planned ~= nil and gate.commit(p, planned), "trial " .. trial .. ": removal")
					end
				end
				local refused = 0
				for _, id in gate.addOrder(basket) do
					if not add(gate, p, id, basket[id]) then
						refused += 1
					end
				end
				if predicted then
					yes += 1
					expect(refused == 0, "trial " .. trial .. ": predicted fit but an add was refused")
				else
					no += 1
					expect(refused >= 1, "trial " .. trial .. ": predicted no fit but every add succeeded")
				end
			end
			expect(yes > 30 and no > 30, "both outcomes occur: " .. yes .. "/" .. no)
		end,
	},
	{
		name = "vendor canAccept consults the gate (alsoRemoving included); without a gate it is unchanged",
		run = function(s)
			local inv, newPlayer = s.newVendor()
			local p = newPlayer(64)
			local gate = makeGate(s)
			inv.setCapacityGate(gate)
			for _ = 1, 7 do
				expect(inv.add(p, "OldSword", 1), "sword")
			end
			expect(inv.canAccept(p, { OldSword = 1 }) == false, "grid full: refused")
			expect(inv.canAccept(p, { { itemId = "OldSword", qty = 1 } }) == false, "list form too")
			expect(
				inv.canAccept(p, { OldSword = 1 }, { alsoRemoving = { OldSword = 1 } }) == true,
				"swap fits once the old sword is shed"
			)
			expect(
				inv.canAccept(p, { OldSword = 2 }, { alsoRemoving = { OldSword = 1 } }) == false,
				"two do not"
			)
			expect(inv.canAccept(p, { Wood = 3 }) == true, "small item fits")
			expect(inv.canAccept(p, { NoSuchItem = 1 }) == false, "unknown item")
			local before = gate.mark(p)
			inv.canAccept(p, { Wood = 3 })
			expect(gate.mark(p) == before, "pre-flight mutates nothing")
			local partial = table.clone(gate)
			partial.planExchange = nil
			expect(not pcall(inv.setCapacityGate, partial), "an incomplete gate is not accepted")
			inv.setCapacityGate(nil)
			expect(inv.canAccept(p, { OldSword = 1 }) == true, "no gate: unchanged vendor answer")
		end,
	},
	{
		name = "unknown record fields round-trip through GridInventory and GridOwner",
		run = function(s)
			local counter = 0
			local ctx = {
				defs = function(id: string)
					return s.items[id]
				end,
				newId = function(): string
					counter += 1
					return "x" .. counter
				end,
				gridInventory = s.grid,
			}
			local g = s.grid.new(10, 6)
			local sword = {
				instanceId = "sw",
				itemId = "OldSword",
				quantity = 1,
				secured = false,
				Condition = { durability = 37, history = { 1, 2 } },
			}
			local wood = { instanceId = "wd", itemId = "Wood", quantity = 5, secured = false, tag = "marked" }
			local g1, rest1, c1 = s.grid.insert(g, sword, ctx)
			local g2, rest2, c2 = s.grid.insert(g1, wood, ctx)
			expect(c1 == nil and c2 == nil and rest1 == nil and rest2 == nil, "inserted")
			expect(g2.items.sw.entry.Condition.durability == 37, "insert keeps extras")
			-- serialize / deserialize
			local data = s.grid.serialize(g2)
			expect(data.items[2].extra ~= nil or data.items[1].extra ~= nil, "extras are serialized")
			local back, code = s.grid.deserialize(data, ctx)
			expect(back ~= nil, "deserialize: " .. tostring(code))
			local b = (back :: any).items.sw.entry
			expect(b.Condition.durability == 37 and b.Condition.history[2] == 2, "Condition restored")
			expect(
				b.Condition ~= sword.Condition and b.Condition ~= g2.items.sw.entry.Condition,
				"deep copies"
			)
			expect(deepEq(s.grid.serialize(back), data), "second round trip is identical")
			-- operations that rebuild entries keep the fields
			local g3, ok3, _, newId = s.grid.split(back, "wd", 2, ctx)
			expect(
				ok3 and g3.items.wd.entry.tag == "marked" and g3.items[newId].entry.tag == "marked",
				"split"
			)
			local g4, removed = s.grid.removeQuantity(g3, "Wood", 1)
			expect(removed == 1, "removeQuantity")
			for _, p in g4.items do
				if p.entry.itemId == "Wood" then
					expect(p.entry.tag == "marked", "partial removal keeps the field")
				end
			end
			local g5 = s.grid.merge(g3, newId, "wd", ctx)
			expect(
				g5.items.wd.entry.tag == "marked" and g5.items.wd.entry.quantity == 5,
				"merge keeps the target"
			)
			local g6 = s.grid.rotate(g5, "sw", ctx)
			expect(g6.items.sw.entry.Condition.durability == 37, "rotate keeps the entry")
			-- GridOwner: import, mutate, export
			local state = s.owner.fromGrid(back, ctx)
			expect(state ~= nil, "fromGrid")
			local added, _, addCode = s.owner.add(state :: any, "Wood", 3)
			expect(addCode == nil, "owner add")
			local trimmed, _, rmCode = s.owner.remove(added, "Wood", 2)
			expect(rmCode == nil, "owner remove")
			local out = s.owner.serialize(trimmed)
			local seenTag, seenCondition = false, false
			for _, item in out.items do
				if item.extra ~= nil and item.extra.tag == "marked" then
					seenTag = true
				end
				if item.extra ~= nil and item.extra.Condition ~= nil then
					seenCondition = true
				end
			end
			expect(seenTag and seenCondition, "owner operations keep unknown fields")
			expect(s.grid.deserialize(out, ctx) ~= nil, "owner export loads again")
			-- bad extras are refused
			local function bad(mutate: (any) -> ()): string?
				local copy = s.grid.serialize(g2)
				mutate(copy)
				local _, why = s.grid.deserialize(copy, ctx)
				return why
			end
			expect(bad(function(d)
				d.items[1].extra = { f = function() end }
			end) == "bad-entry", "function value")
			expect(bad(function(d)
				d.items[1].extra = { n = 0 / 0 }
			end) == "bad-entry", "NaN")
			expect(bad(function(d)
				d.items[1].extra = { quantity = 5 }
			end) == "bad-entry", "core key in extra")
			expect(bad(function(d)
				d.items[1].extra = {}
			end) == "bad-entry", "empty extra")
			expect(bad(function(d)
				d.items[1].stray = 1
			end) == "bad-shape", "stray key at item level is still rejected")
		end,
	},

	-- ── source guards ────────────────────────────────────────────────────────────────────────────
	{
		name = "guards: vendor slot capacity covers every item definition; Eldoria never calls split/move",
		run = function(s)
			local defs, rejected = s.adapter.toItemDefs(s.items)
			local count = 0
			for _ in s.items do
				count += 1
			end
			expect(
				#rejected == 0 and #defs == count,
				"every catalog item registers: " .. #defs .. "/" .. count
			)
			expect(
				s.adapter.slotCapacity(s.items) >= count,
				"one vendor slot per definition: " .. s.adapter.slotCapacity(s.items) .. " < " .. count
			)
			for _, path in ipairs(s.listAll("src/server")) do
				local text = s.read(path)
				for _, needle in ipairs({ "Inventory.split", "Inventory.move", ".split(", ".move(" }) do
					expect(not string.find(text, needle, 1, true), path .. " uses " .. needle)
				end
			end
		end,
	},
	{
		name = "guards: setSlot lives only in the vendor Inventory; the gate is pure",
		run = function(s)
			for _, path in ipairs(s.listAll("src")) do
				if path ~= "src/shared/SurvivorCore/systems/Inventory.luau" then
					local text = s.read(path)
					expect(not string.find(text, "setSlot(", 1, true), path .. " calls setSlot(")
				end
			end
			local gateText = s.read("src/shared/Eldoria/InventoryGate.luau")
			for _, needle in ipairs({
				"task.",
				"wait(",
				"Remotes",
				"RemoteEvent",
				"Instance",
				"GetService",
				"game:",
				"require(",
				"SetAsync",
				"UpdateAsync",
				"RemoveAsync",
				"GetAttribute",
				"SetAttribute",
			}) do
				expect(not string.find(gateText, needle, 1, true), "InventoryGate must not use " .. needle)
			end
			expect(string.sub(gateText, 1, 9) == "--!strict", "InventoryGate is --!strict")
		end,
	},
	{
		name = "guards: vendor Inventory adds no remote and requires no Eldoria module; equip paths fail closed",
		run = function(s)
			local text = s.read("src/shared/SurvivorCore/systems/Inventory.luau")
			local _, events = string.gsub(text, "Remotes%.event%(", "")
			expect(events == 8, "vendor Inventory must still create exactly 8 remotes, got " .. events)
			local _, mentions = string.gsub(text, "Remotes", "")
			expect(mentions == 12, "no new Remotes reference in the vendor Inventory, got " .. mentions)
			for line in string.gmatch(text, "[^\n]+") do
				if string.find(line, "require(", 1, true) then
					expect(
						not string.find(line, "Eldoria", 1, true),
						"vendor requires an Eldoria module: " .. line
					)
				end
			end
			expect(string.sub(text, 1, 12) == "--!nonstrict", "vendor header unchanged")
			for _, signature in ipairs({
				"function Inventory.equip(player: Player, invSlot: number, equipSlotName: string?): boolean\n\tif capacityGate ~= nil then\n\t\treturn false",
				"function Inventory.unequip(player: Player, equipSlotName: string): (boolean, string?)\n\tif capacityGate ~= nil then",
				"function Inventory.restoreEquip(player: Player, slotName: string, itemId: string): boolean\n\tif capacityGate ~= nil then\n\t\treturn false",
			}) do
				expect(
					string.find(text, signature, 1, true),
					"fail-closed gate check missing for: " .. signature
				)
			end
			local unequipAt = string.find(text, "function Inventory.unequip(", 1, true) :: number
			local gateAt = string.find(text, "if capacityGate ~= nil then", unequipAt, true) :: number
			local clearsAt = string.find(text, "player:SetAttribute(attr, nil)", unequipAt, true) :: number
			expect(gateAt < clearsAt, "unequip checks the gate before it can clear the equip attribute")
			expect(string.find(text, 'askGate("planClear", player)', 1, true), "clearAll asks the ledger")
			expect(
				string.find(text, "gate.fitCount(player, id, want)", 1, true),
				"addUpTo asks the gate once"
			)
		end,
	},
	{
		name = "guards: only the Port installs the gate; InventoryGate only in Port/InventoryGrants; overflow only on the load path",
		run = function(s)
			-- G2b-2b-1 changed this guard deliberately (it was "nothing in src installs the gate yet").
			local PORT = "src/server/EldoriaSurvivorCorePort.luau"
			local VENDOR = "src/shared/SurvivorCore/systems/Inventory.luau"
			local GATE = "src/shared/Eldoria/InventoryGate.luau"
			local GRANTS = "src/shared/Eldoria/InventoryGrants.luau"
			for _, path in ipairs(s.listAll("src")) do
				local text = s.read(path)
				local _, n = string.gsub(text, "setCapacityGate%(", "")
				if path == VENDOR or path == PORT then
					expect(n == 1, path .. ": setCapacityGate( exactly once, got " .. n)
				else
					expect(n == 0, path .. " installs the capacity gate")
				end
				expect(
					path == GATE
						or path == PORT
						or path == GRANTS
						-- These name it in their header only (the source guard of LedgerStoreCases bans requires).
						or path == "src/server/EquipmentOwner.luau"
						or path == "src/server/LedgerStore.luau"
						or path == "src/server/LedgerGridOps.luau"
						or path == "src/shared/Eldoria/ItemLedger.luau"
						or not string.find(text, "InventoryGate", 1, true),
					path .. " references InventoryGate"
				)
				if string.find(path, "^src/server/") and path ~= PORT then
					expect(
						not string.find(text, "InventoryGrants", 1, true),
						path .. " requires InventoryGrants"
					)
				end
			end
			local port = s.read(PORT)
			expect(
				string.find(port, "inventory.setCapacityGate(newGate)\n\t\tinventory.start()", 1, true),
				"gate before start"
			)
			expect(string.find(port, "store.forget(player)", 1, true), "Port.forget drops the record")
			-- "overflow" may appear in the Port only on the load path (replaceBody, takeLoadOverflow).
			local regions = {}
			for _, anchors in ipairs({
				{ "-- What the last load could not place", "local loadRests" },
				{ "-- The load path (G2b-2b-1)", "local function replaceBody(" },
				{ "-- { overflow, quarantine } of the last load", "function Port.loadRest(" },
				{
					"-- Returns the load overflow of the last Port.replace",
					"function Port.takeLoadOverflow(",
				},
			}) do
				local from = string.find(port, anchors[1], 1, true)
				local fnAt = string.find(port, anchors[2], 1, true)
				local to = fnAt and string.find(port, "\nend\n", fnAt, true)
				expect(from and fnAt and to and from < fnAt, "load path anchor missing: " .. anchors[2])
				table.insert(regions, { from :: number, to :: number })
			end
			local at = 1
			while true do
				local hit = string.find(string.lower(port), "overflow", at, true)
				if hit == nil then
					break
				end
				local inside = false
				for _, r in regions do
					if hit >= r[1] and hit <= r[2] then
						inside = true
					end
				end
				expect(inside, "Port mentions overflow outside the load path at byte " .. hit)
				at = hit + 1
			end
			for _, banned in ipairs({
				"local function grant(",
				"ledgerOf",
				"root.systems.Trade",
				"root.systems.LootBags",
			}) do
				expect(not string.find(port, banned, 1, true), "Port contains " .. banned)
			end
			local _, adds = string.gsub(port, "Port%.add%(", "")
			expect(adds == 2, "Port.add( definition plus the quest call, got " .. adds)
		end,
	},
	{
		name = "gate reads create no state for a forgotten or unknown player (shared empty view)",
		run = function(s)
			local news = 0
			local ownerProxy: any = setmetatable({}, { __index = s.owner })
			ownerProxy.new = function(w: number, h: number, c: any)
				news += 1
				return s.owner.new(w, h, c)
			end
			local counter = 0
			local gate = s.gate.new({
				gridOwner = ownerProxy,
				gridInventory = s.grid,
				defs = function(id: string)
					return s.items[id]
				end,
				newId = function(): string
					counter += 1
					return "g" .. counter
				end,
			})
			local p = {}
			expect(add(gate, p, "Wood", 5), "add")
			gate.leave(p)
			local after = news
			for _ = 1, 10 do
				gate.canAcceptBasket(p, { Wood = 1 })
				gate.fitCount(p, "Wood", 3)
				gate.plan(p, { kind = "add", itemId = "Wood", n = 1 })
				gate.totals(p)
				gate.mark(p)
				gate.checkInvariant(p, function()
					return 0
				end)
			end
			expect(news == after, "reads never allocate a layout")
			expect(next(gate.totals(p)) == nil, "forgotten player reads as empty")
			expect(gate.fitCount(p, "Wood", 3) == 3, "an empty grid has room")
			expect(gate.store.record(p) == nil, "but nothing was created")
		end,
	},
	{
		name = "vendor canAccept fails closed when the gate's canAcceptBasket throws; a gateless path is unchanged",
		run = function(s)
			local inv, newPlayer = s.newVendor()
			local p = newPlayer(64)
			local gate = makeGate(s)
			gate.canAcceptBasket = function()
				error("gate boom")
			end
			inv.setCapacityGate(gate)
			expect(inv.canAccept(p, { Wood = 1 }) == false, "throwing gate: refused, no error")
			inv.setCapacityGate(nil)
			expect(inv.canAccept(p, { Wood = 1 }) == true, "no gate: unchanged")
		end,
	},
	{
		name = "marked stacks in GridOwner: oracle consistency (property, 300 trials)",
		run = function(s)
			local yes, no, marked = 0, 0, 0
			for trial = 1, 300 do
				local rng = newRng(trial * 6151)
				local counter = 0
				local state: any = s.owner.new(10, 6, {
					gridInventory = s.grid,
					defs = function(itemId: string): any
						return s.items[itemId]
					end,
					newId = function(): string
						counter += 1
						return "g" .. counter
					end,
				})
				for _ = 1, rng(10) - 1 do
					state = s.owner.add(state, PLAYER_IDS[rng(#PLAYER_IDS)], rng(30))
				end
				-- mark about half of the stacks with a per-unit extra
				local items = table.clone(state.grid.items)
				for id, placement in state.grid.items do
					if rng(2) == 1 then
						local entry = table.clone(placement.entry)
						entry.mark = "m" .. rng(2)
						local np = table.clone(placement)
						np.entry = entry
						items[id] = np
						marked += 1
					end
				end
				local grid = table.clone(state.grid)
				grid.items = items
				state = { grid = grid, ctx = state.ctx }
				local basket: { [string]: number } = {}
				for _ = 1, rng(3) do
					local id = PLAYER_IDS[rng(#PLAYER_IDS)]
					basket[id] = (basket[id] or 0) + rng(if id == "Wood" or id == "BanditCoin" then 80 else 4)
				end
				local removing: { [string]: number }? = nil
				if rng(2) == 1 then
					for id, n in s.owner.totals(state) do
						if rng(2) == 1 then
							removing = removing or {}
							(removing :: any)[id] = rng(n)
						end
					end
				end
				local predicted = s.owner.canAcceptBasket(state, basket, removing)
				if removing ~= nil then
					for id, n in removing do
						local nextState, removed = s.owner.remove(state, id, n)
						expect(removed == n, "trial " .. trial .. ": removal")
						state = nextState
					end
				end
				local refused = 0
				for _, id in s.owner.addOrder(basket, state.ctx) do
					local nextState, added = s.owner.add(state, id, basket[id])
					state = nextState
					if added == 0 then
						refused += 1
					end
				end
				if predicted then
					yes += 1
					expect(refused == 0, "trial " .. trial .. ": predicted fit but an add was refused")
				else
					no += 1
					expect(refused >= 1, "trial " .. trial .. ": predicted no fit but every add succeeded")
				end
			end
			expect(marked > 100, "marked stacks occur: " .. marked)
			expect(yes > 30 and no > 30, "both outcomes occur: " .. yes .. "/" .. no)
		end,
	},
	{
		name = "planAttributes: attributes change, the client revision does not",
		run = function(s)
			local gate, p, warnings = attributeSetup(s)
			local rev, before = gate.revision(p), gate.store.record(p)
			local planned, code = gate.planAttributes(p, { set = setTo("sword", 9) })
			expect(planned ~= nil and code == nil, "plan: " .. tostring(code))
			expect(#planned.changes == 0, "no carried units change")
			expect(gate.store.record(p) == before, "a plan changes nothing")
			expect(gate.commit(p, planned) == true, "commit")
			expect(gate.stackOf(p, "sword").extras.durability == 9, "new attributes")
			expect(gate.store.record(p).revision == before.revision + 1, "the record itself moved")
			expect(gate.revision(p) == rev, "client revision unchanged")
			for durability = 8, 1, -1 do
				wear(gate, p, durability)
				expect(gate.revision(p) == rev, "still unchanged at " .. durability)
			end
			expect(gate.revision({}) == 0 and #warnings == 0, "other player untouched, no fault")
		end,
	},
	{
		name = "planAttributes: worn and stashed units are found too",
		run = function(s)
			local gate, p = attributeSetup(s)
			local equip = gate.planEquipment(p, { equip = { instanceId = "sword", slot = "weapon1" } })
			expect(equip ~= nil and gate.commit(p, equip), "equip")
			local rev = gate.revision(p)
			wear(gate, p, 4)
			local _, worn = next(gate.worn(p))
			expect(worn.instanceId == "sword" and worn.extras.durability == 4, "worn unit changed")
			expect(gate.revision(p) == rev, "client revision unchanged")
			local stash = gate.planEquipment(p, { stash = { "sword" } })
			expect(stash ~= nil and gate.commit(p, stash), "stash")
			wear(gate, p, 3)
			local found = nil
			for _, entry in gate.store.record(p).entries do
				if entry.instanceId == "sword" then
					found = entry
				end
			end
			expect(found.location == "stash" and found.attributes.durability == 3, "stashed unit changed")
		end,
	},
	{
		name = "planAttributes with remove: one batch, all or nothing, and the revision moves",
		run = function(s)
			local gate, p, warnings = attributeSetup(s)
			local rev, before = gate.revision(p), gate.store.record(p)
			local request = { set = setTo("sword", 20), remove = { itemId = "Herb", n = 1 } }
			local planned = gate.planAttributes(p, request)
			expect(planned ~= nil, "plan")
			expect(
				deepEq(planned.changes, { { itemId = "Herb", delta = -1 } }),
				"only the kit is a carried change"
			)
			expect(gate.commit(p, planned), "commit")
			expect(gate.store.record(p).revision == before.revision + 1, "one batch")
			expect(gate.totals(p).Herb == 2 and gate.stackOf(p, "sword").extras.durability == 20, "both")
			expect(gate.revision(p) == rev + 1, "a mixed commit advances the client revision")

			before, rev = gate.store.record(p), gate.revision(p)
			local none, code =
				gate.planAttributes(p, { set = setTo("sword", 30), remove = { itemId = "Herb", n = 3 } })
			expect(none == nil and code == "insufficient", "too few kits: " .. tostring(code))
			expect(#warnings == 0, "no fault so far")
			-- The ledger refuses the attribute half: the kit stays as well.
			local bad = { { instanceId = "sword", attributes = condition(0 / 0) } }
			none, code = gate.planAttributes(p, { set = bad, remove = { itemId = "Herb", n = 1 } })
			expect(none == nil and code == "unavailable" and #warnings == 1, "bad value is a fault")
			expect(gate.store.record(p) == before and gate.revision(p) == rev, "nothing changed")
		end,
	},
	{
		name = "planAttributes: unknown, consumed, empty and malformed requests are refused without a fault",
		run = function(s)
			local gate, p, warnings = attributeSetup(s)
			local before = gate.store.record(p)
			local kit = { itemId = "Herb", n = 1 }
			local sword = { itemId = "OldSword", n = 1 }
			local twice = { setTo("sword", 1)[1], setTo("sword", 2)[1] }
			local refusals: { { any } } = {
				{ { set = setTo("nobody", 1) }, "unknown-instance" },
				{ { set = setTo("nobody", 1), remove = kit }, "unknown-instance" },
				{ { set = setTo("sword", 1), remove = sword }, "unknown-instance" },
				{ { set = {} }, "bad-op" },
				{ { set = {}, remove = kit }, "bad-op" },
				{ { remove = kit }, "bad-op" },
				{ {}, "bad-op" },
				{ { set = { "sword" } }, "bad-op" },
				{ { set = { { instanceId = "sword" } } }, "bad-op" },
				{ { set = twice }, "bad-op" },
				{ { set = setTo("sword", 1), remove = "Herb" }, "bad-op" },
				{ { set = setTo("sword", 1), remove = { itemId = "Herb", n = 0 } }, "bad-amount" },
			}
			for _, case in refusals do
				local planned, code = gate.planAttributes(p, case[1])
				expect(planned == nil and code == case[2], "want " .. case[2] .. ", got " .. tostring(code))
			end
			local planned, code = gate.planAttributes(p, nil)
			expect(planned == nil and code == "bad-op", "nil request")
			expect(gate.store.record(p) == before and #warnings == 0, "nothing changed, no fault")
			gate.leave(p)
			planned, code = gate.planAttributes(p, { set = setTo("sword", 1) })
			expect(planned == nil and code == "unavailable" and #warnings == 0, "no record")
		end,
	},
	{
		name = "planAttributes: a stack of more than one unit is refused, warned, and nothing changes",
		run = function(s)
			local gate, p, warnings = attributeSetup(s)
			local before, rev = gate.store.record(p), gate.revision(p)
			local planned, code = gate.planAttributes(p, { set = setTo("herbs", 5) })
			expect(planned == nil and code == "unavailable", "refused: " .. tostring(code))
			expect(#warnings == 1 and string.find(warnings[1], "attributes refused", 1, true), "one warning")
			expect(gate.store.record(p) == before and gate.revision(p) == rev, "nothing changed")
		end,
	},
	{
		name = "planAttributes: a stale plan is refused although the client revision is the same",
		run = function(s)
			local gate, p = attributeSetup(s)
			local rev = gate.revision(p)
			local old = gate.planAttributes(p, { set = setTo("sword", 7) })
			local add1 = gate.plan(p, { kind = "add", itemId = "Wood", n = 1 })
			wear(gate, p, 9)
			expect(gate.revision(p) == rev, "same client revision")
			for _, plan in { old, add1 } do
				local ok, code = gate.commit(p, plan)
				expect(ok == false and code == "stale", "stale: " .. tostring(code))
			end
			expect(gate.stackOf(p, "sword").extras.durability == 9, "the first commit stands")
			expect(gate.totals(p).Wood == nil and gate.revision(p) == rev, "nothing else happened")
			local again = gate.planAttributes(p, { set = setTo("sword", 8) })
			expect(gate.commit(p, again) == true, "fresh plan")
			local ok, code = gate.commit(p, again)
			expect(ok == false and code == "stale" and gate.revision(p) == rev, "a plan commits once")
		end,
	},
	{
		name = "client revision: every other commit advances by one, bulk and forget+restore never lower it",
		run = function(s)
			local gate, p = attributeSetup(s)
			local rev = gate.revision(p)
			for round = 1, 3 do
				wear(gate, p, 10 - round)
				expect(add(gate, p, "Wood", 1), "add")
				expect(gate.revision(p) == rev + 1, "add: +1")
				wear(gate, p, 20 - round)
				expect(gate.layout(p, { kind = "move", id = "herbs", x = 4, y = 0, rot = 0 }), "layout")
				expect(gate.revision(p) == rev + 2, "layout: +1")
				rev += 2
			end
			local arrival = {
				{
					op = "grant",
					instanceId = "chest",
					itemId = "Wood",
					quantity = 5,
					secured = false,
					location = "stash",
				},
			}
			local ok, code = gate.bulk.apply(p, arrival)
			expect(ok, "bulk: " .. tostring(code))
			expect(gate.revision(p) > rev, "bulk only jumps forward")
			rev = gate.revision(p)
			wear(gate, p, 5)
			expect(gate.revision(p) == rev, "attributes after the bulk")
			expect(add(gate, p, "Wood", 1) and gate.revision(p) == rev + 1, "add after the bulk")
			wear(gate, p, 4)
			rev = gate.revision(p)
			local saved = gate.store.snapshot(p)
			gate.store.forget(p)
			expect(gate.store.restore(p, saved), "restore")
			expect(gate.revision(p) >= rev, "restore never lowers it")
			rev = gate.revision(p)
			wear(gate, p, 3)
			expect(gate.revision(p) == rev, "attributes after the restore")
			expect(add(gate, p, "Wood", 1) and gate.revision(p) == rev + 1, "add after the restore")
		end,
	},
	{
		name = "without planAttributes the client revision is the revision of the record",
		run = function(s)
			local gate, p = attributeSetup(s)
			local rng = newRng(11)
			local accepted = 0
			for _ = 1, 200 do
				local id = PLAYER_IDS[rng(#PLAYER_IDS)]
				local kind = if rng(2) == 1 then "add" else "remove"
				local planned = gate.plan(p, { kind = kind, itemId = id, n = rng(4) })
				if planned ~= nil then
					expect(gate.commit(p, planned), "commit")
					accepted += 1
				end
				expect(gate.revision(p) == gate.store.record(p).revision, "same number")
			end
			expect(accepted > 50, "enough accepted changes: " .. accepted)
		end,
	},
	{
		name = "instances: an add claims, a removal departs, and only the commit writes the pools",
		run = function(s)
			local pool = newPool(s, { 50, 60 })
			local gate, p, warnings = pooledGate(s, pool)
			local before = pool.mark()
			local planned = mustPlan(gate.plan(p, { kind = "add", itemId = "OldSword", n = 1 }))
			mustPlan(gate.plan(p, { kind = "add", itemId = "OldSword", n = 2 })) -- thrown away
			expect(pool.mark() == before, "a plan leaves the pools alone")
			expect(deepEq(planned.changes, { { itemId = "OldSword", delta = 1 } }), "changes")
			expect(gate.commit(p, planned), "commit")
			expect(unitsOf(gate, p, "OldSword") == "carried:50", unitsOf(gate, p, "OldSword"))
			expect(
				gate.revision(p) == 1 and gate.store.record(p).revision == 1,
				"one batch, seen by the client"
			)
			expect(pool.mark() == "1 1 s60", pool.mark())
			local ok, code = gate.commit(p, planned)
			expect(ok == false and code == "stale" and pool.settles == 1, "settles once")
			local id = gate.view(p).stacks[1].instanceId
			local gone = mustPlan(gate.plan(p, { kind = "remove", itemId = "OldSword", n = 1 }))
			expect(pool.mark() == "1 1 s60", "still only a plan")
			expect(gate.commit(p, gone), "commit the removal")
			expect(pool.mark() == "2 2 s60 " .. id, pool.mark())
			expect(deepEq(pool.opened, { "grant", "grant", "grant" }) and #warnings == 0, "origin, no fault")
		end,
	},
	{
		name = "instances: a refused plan and a failed or raising check leave record and pools alone",
		run = function(s)
			local pool = newPool(s, { 50 })
			local gate, p, warnings = pooledGate(s, pool)
			local before = pool.mark()
			local none, code = gate.plan(p, { kind = "add", itemId = "OldSword", n = 9 })
			expect(none == nil and code == "full" and #pool.opened == 0, "full: the hook is not asked")
			pool.hooks.claim = function()
				return condition(0 / 0)
			end
			none, code = gate.plan(p, { kind = "add", itemId = "OldSword", n = 1 })
			expect(
				none == nil and code == "unavailable" and #warnings == 1,
				"the ledger refuses the attributes"
			)
			pool.hooks.claim = function()
				error("claim broke")
			end
			none, code = gate.plan(p, { kind = "add", itemId = "OldSword", n = 1 })
			expect(none == nil and code == "unavailable" and #warnings == 2, "a raising claim is a fault")
			pool.hooks.claim = nil
			local planned = mustPlan(gate.plan(p, { kind = "add", itemId = "OldSword", n = 1 }))
			local record = gate.store.record(p)
			local ok
			for index, check in
				{
					function(): any
						return false
					end,
					function(): any
						error("check broke")
					end,
				} :: { any }
			do
				pool.hooks.check = check
				ok, code = gate.commit(p, planned)
				expect(ok == false and code == "stale", "check " .. index .. ": " .. tostring(code))
				expect(#warnings == 1 + index, "only the raise is warned")
			end
			expect(gate.store.record(p) == record and pool.mark() == before, "nothing changed")
			pool.hooks.check = nil
			expect(gate.commit(p, planned) and pool.settles == 1, "the plan itself was good")
		end,
	},
	{
		name = "instances: a stale plan is refused before check; the first of two competing plans wins",
		run = function(s)
			local pool = newPool(s, { 50, 60 })
			local gate, p = pooledGate(s, pool)
			local q = {}
			local op = { kind = "add", itemId = "OldSword", n = 1 }
			local first, second = mustPlan(gate.plan(p, op)), mustPlan(gate.plan(p, op))
			local other = mustPlan(gate.plan(q, op)) -- another player, the same source
			expect(gate.commit(p, first), "first")
			local mark, checks = pool.mark(), 0
			pool.hooks.check = function()
				checks += 1
				return true
			end
			local ok, code = gate.commit(p, second)
			expect(ok == false and code == "stale" and checks == 0, "same player: stale by the record")
			ok, code = gate.commit(q, first)
			expect(ok == false and code == "stale" and checks == 0, "a plan of another player")
			pool.hooks.check = nil
			ok, code = gate.commit(q, other)
			expect(ok == false and code == "stale", "other player: stale by the pool")
			expect(pool.mark() == mark and unitsOf(gate, q, "OldSword") == "", "nothing else happened")
			expect(gate.commit(q, mustPlan(gate.plan(q, op))), "a fresh plan")
			expect(unitsOf(gate, q, "OldSword") == "carried:60", "the next one of the source")
		end,
	},
	{
		name = "instances: a raising settle is warned, the commit stands and counts once",
		run = function(s)
			local pool = newPool(s, { 50 })
			local gate, p, warnings = pooledGate(s, pool)
			pool.hooks.settle = function()
				error("settle broke")
			end
			local op = { kind = "add", itemId = "OldSword", n = 1 }
			local planned, rival = mustPlan(gate.plan(p, op)), mustPlan(gate.plan({}, op))
			local ok, code = gate.commit(p, planned)
			expect(ok == true and code == nil, "committed")
			expect(#warnings == 1 and string.find(warnings[1], "settle broke", 1, true) ~= nil, "warned")
			ok, code = gate.commit(p, planned)
			expect(ok == false and code == "stale" and pool.settles == 1, "exactly once")
			expect(gate.totals(p).OldSword == 1 and gate.revision(p) == 1, "one unit")
			expect(gate.commit(rival.player, rival) == false, "the serial went first: a rival is stale")
		end,
	},
	{
		name = "instances: a basket gets distinct attributes, stacks are not asked, nil never refuses",
		run = function(s)
			local pool = newPool(s, { 10, 20, 30 })
			local gate, p, warnings = pooledGate(s, pool)
			local planned = mustPlan(gate.planExchange(p, {}, { OldSword = 2, StoneAxe = 1, Wood = 5 }))
			expect(gate.commit(p, planned), "commit")
			local seen: { [any]: boolean } = {}
			for _, entry in gate.store.record(p).entries do
				if entry.itemId ~= "Wood" then
					expect(not seen[entry.attributes.durability], "distinct")
					seen[entry.attributes.durability] = true
				end
			end
			expect(seen[10] and seen[20] and seen[30] and #pool.source == 0, "all three")
			expect(#pool.asked == 3, "a stack of wood is no single unit: " .. #pool.asked)
			-- The source is empty now: everything that fits still goes in.
			local fits = gate.fitCount(p, "OldSword", 99)
			expect(fits > 0 and fits < 99, "some fit: " .. fits)
			expect(add(gate, p, "OldSword", fits), "fitCount units always plan")
			expect(gate.fitCount(p, "OldSword", 1) == 0 and #warnings == 0, "full, no fault")
			-- Old units without attributes do not block anything else, and are not asked again.
			local asked = #pool.asked
			expect(add(gate, p, "Wood", 2) and #pool.asked == asked, "more wood on the old stack")
		end,
	},
	{
		name = "instances: withdrawing claims for a whole and for a split unit; kept attributes are kept",
		run = function(s)
			local pool = newPool(s, { 10, 20, 30 })
			local gate, p = pooledGate(s, pool)
			intoChest(gate, p, "whole", "OldSword", 1)
			intoChest(gate, p, "pile", "OldSword", 3)
			intoChest(gate, p, "own", "OldSword", 1, condition(77))
			expect(gate.commit(p, withdraw(gate, p, "whole", "OldSword", 1)), "whole")
			expect(gate.stackOf(p, "whole").extras.durability == 10, "same id, claimed attributes")
			expect(gate.commit(p, withdraw(gate, p, "pile", "OldSword", 2)), "split")
			expect(#pool.source == 0 and pool.settles == 2 and #pool.sink == 0, pool.mark())
			local seen: { [any]: number } = {}
			for _, stack in gate.view(p).stacks do
				local durability = gate.stackOf(p, stack.instanceId).extras.durability
				seen[durability] = (seen[durability] or 0) + 1
			end
			expect(deepEq(seen, { [10] = 1, [20] = 1, [30] = 1 }), "one each")
			expect(deepEq(pool.opened, { "stash", "stash" }), "origin")
			expect(gate.commit(p, withdraw(gate, p, "own", "OldSword", 1)), "own")
			expect(gate.stackOf(p, "own").extras.durability == 77 and pool.settles == 2, "not asked, kept")
		end,
	},
	{
		name = "instances: equip, unequip, deposit and stash-worn neither claim nor depart",
		run = function(s)
			local pool = newPool(s, { 50 })
			local gate, p = pooledGate(s, pool)
			expect(add(gate, p, "OldSword", 1), "add")
			local id = gate.view(p).stacks[1].instanceId
			local asked, mark = #pool.asked, pool.mark()
			local function equipment(change: any)
				expect(gate.commit(p, mustPlan(gate.planEquipment(p, change))), "equipment")
			end
			equipment({ equip = { instanceId = id, slot = "weapon1" } })
			equipment({ unequip = { id } })
			expect(
				gate.commit(
					p,
					mustPlan(gate.planStash(p, {
						kind = "deposit",
						itemId = "OldSword",
						quantity = 1,
						chest = { new = { { itemId = "OldSword", quantity = 1 } } },
					}))
				),
				"deposit"
			)
			expect(unitsOf(gate, p, "OldSword") == "stash:50", "deposited with its attributes")
			expect(gate.commit(p, withdraw(gate, p, id, "OldSword", 1)), "back")
			equipment({ equip = { instanceId = id, slot = "weapon1" } })
			equipment({ stash = { id } })
			expect(unitsOf(gate, p, "OldSword") == "stash:50", "and so is a worn piece")
			expect(#pool.asked == asked and pool.mark() == mark, "nobody was asked")
		end,
	},
	{
		name = "instances: clear and remove-worn depart, also without attributes; a refused departure refuses",
		run = function(s)
			local pool = newPool(s, { 50 })
			local gate, p, warnings = pooledGate(s, pool)
			gate.seed(p, {
				{
					instanceId = "old",
					itemId = "OldSword",
					quantity = 1,
					secured = false,
					x = 1,
					y = 1,
					rotated = false,
				},
				{
					instanceId = "worn",
					itemId = "OldSword",
					quantity = 1,
					secured = false,
					x = 3,
					y = 1,
					rotated = false,
				},
				{
					instanceId = "wood",
					itemId = "Wood",
					quantity = 4,
					secured = false,
					x = 5,
					y = 1,
					rotated = false,
				},
			})
			local equip =
				mustPlan(gate.planEquipment(p, { equip = { instanceId = "worn", slot = "weapon1" } }))
			expect(gate.commit(p, equip) and #pool.opened == 0, "equip")
			local record, mark = gate.store.record(p), pool.mark()
			pool.hooks.depart = function(entry: any): boolean
				return entry.instanceId ~= "old"
			end
			local none, code = gate.planClear(p)
			expect(none == nil and code == "unavailable" and #warnings == 1, "refused: " .. tostring(code))
			expect(gate.store.record(p) == record and pool.mark() == mark, "nothing changed")
			pool.hooks.depart = nil
			expect(gate.commit(p, mustPlan(gate.planClear(p))), "clear")
			table.sort(pool.sink)
			expect(deepEq(pool.sink, { "old", "wood" }), "both carried entries: " .. pool.mark())
			expect(gate.commit(p, mustPlan(gate.planEquipment(p, { remove = { "worn" } }))), "remove")
			expect(pool.sink[3] == "worn" and #gate.store.record(p).entries == 0, "the worn one too")
		end,
	},
	{
		name = "instances: move, rotate, split, merge and attribute changes do not ask",
		run = function(s)
			local pool = newPool(s, { 50 })
			local gate, p = pooledGate(s, pool)
			expect(add(gate, p, "OldSword", 1) and add(gate, p, "Herb", 3), "add")
			local herbs, sword
			for _, stack in gate.view(p).stacks do
				if stack.itemId == "Herb" then
					herbs = stack
				else
					sword = stack
				end
			end
			local asked, opened, mark = #pool.asked, #pool.opened, pool.mark()
			local ops: { any } = {
				{ kind = "split", id = herbs.instanceId, n = 1, x = 9, y = 5, rot = 0 },
				{ kind = "merge", id = herbs.instanceId, x = 9, y = 5 },
				{ kind = "move", id = sword.instanceId, x = 5, y = 1, rot = 0 },
				{ kind = "rotate", id = sword.instanceId },
			}
			for _, op in ops do
				local ok, code = gate.layout(p, op)
				expect(ok, op.kind .. ": " .. tostring(code))
			end
			local set = gate.planAttributes(p, { set = setTo(sword.instanceId, 5) })
			expect(gate.commit(p, mustPlan(set)), "attributes")
			expect(
				#pool.asked == asked and #pool.opened == opened and pool.mark() == mark,
				"nobody was asked"
			)
			expect(gate.stackOf(p, sword.instanceId).extras.durability == 5, "the change itself")
		end,
	},
	{
		name = "instances: a hook without an answer gives the same records as no hook, step by step",
		run = function(s)
			local pool = newPool(s, {})
			local with, p = pooledGate(s, pool)
			local without, q = pooledGate(s, nil)
			local rng = newRng(23)
			local accepted = 0
			for step = 1, 200 do
				local id = PLAYER_IDS[rng(#PLAYER_IDS)]
				local op = { kind = if rng(3) == 1 then "remove" else "add", itemId = id, n = rng(4) }
				local a, codeA = with.plan(p, op)
				local b, codeB = without.plan(q, op)
				expect(codeA == codeB and (a == nil) == (b == nil), "same answer at " .. step)
				if a ~= nil and b ~= nil then
					expect(b.draft == nil and deepEq(a.changes, b.changes), "same changes at " .. step)
					expect(with.commit(p, a) and without.commit(q, b), "commit")
					accepted += 1
				end
				expect(deepEq(with.store.record(p), without.store.record(q)), "same record at " .. step)
				expect(with.revision(p) == without.revision(q), "same revision at " .. step)
			end
			expect(accepted > 50 and pool.settles > 0, "enough accepted changes: " .. accepted)
		end,
	},
}

return cases
