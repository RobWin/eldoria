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

local function makeGate(subject: any, width: number?, height: number?): any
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
	})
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
			local before = gate.snapshot(p)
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
			expect(gate.snapshot(p) == before, "state identity unchanged after refusals")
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
		name = "rebuild returns the overflow (largest footprints first), keeps nothing hidden",
		run = function(s)
			local gate = makeGate(s)
			local p = {}
			local overflow, code = gate.rebuild(p, { OldSword = 8, Wood = 10, NoSuchItem = 2 })
			expect(code == nil, "rebuild code")
			expect(overflow.OldSword == 1, "one sword of eight does not fit: " .. tostring(overflow.OldSword))
			expect(overflow.NoSuchItem == 2, "unknown ids are returned, not dropped")
			expect(overflow.Wood == nil, "Wood (smaller footprint, placed after) fits in the gap")
			local totals = gate.totals(p)
			expect(totals.OldSword == 7 and totals.Wood == 10, "placed totals")
			-- Conservation: placed + overflow == input.
			expect(totals.OldSword + overflow.OldSword == 8, "swords conserved")
			-- Malformed ledger: state unchanged, code reported.
			local snap = gate.snapshot(p)
			local o2, c2 = gate.rebuild(p, { Wood = -1 })
			expect(c2 ~= nil and next(o2) == nil, "bad ledger reports a code")
			expect(gate.snapshot(p) == snap, "bad ledger leaves the state unchanged")
		end,
	},
	{
		name = "snapshot, restore, reset and forget; players are independent",
		run = function(s)
			local gate = makeGate(s)
			local a, b = {}, {}
			expect(add(gate, a, "Wood", 5), "a")
			local snap = gate.snapshot(a)
			expect(add(gate, a, "Herb", 3), "a2")
			expect(add(gate, b, "OldSword", 1), "b")
			gate.restore(a, snap)
			expect(gate.totals(a).Herb == nil and gate.totals(a).Wood == 5, "restored")
			expect(gate.totals(b).OldSword == 1 and gate.totals(b).Wood == nil, "other player untouched")
			gate.reset(a)
			expect(next(gate.totals(a)) == nil, "reset empties")
			expect(gate.totals(b).OldSword == 1, "reset is per player")
			gate.forget(b)
			expect(next(gate.totals(b)) == nil, "forgotten player starts empty")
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

			-- 2. commit throws: slots restored, error re-raised.
			local inv2, newPlayer2 = s.newVendor()
			local real = makeGate(s)
			local failing = {
				plan = real.plan,
				fitCount = real.fitCount,
				reset = real.reset,
				commit = function()
					error("boom")
				end,
			}
			inv2.setCapacityGate(failing)
			local p2 = newPlayer2(8)
			local ok, err = pcall(inv2.add, p2, "Wood", 5)
			expect(ok == false and string.find(tostring(err), "boom", 1, true) ~= nil, "error propagates")
			expect(inv2.getQty(p2, "Wood") == 0, "slots restored after the error")

			-- 3. commit says stale (false): treated as a refusal, slots restored.
			local inv3, newPlayer3 = s.newVendor()
			inv3.setCapacityGate({
				plan = real.plan,
				fitCount = real.fitCount,
				reset = real.reset,
				commit = function()
					return false, "stale"
				end,
			})
			local p3 = newPlayer3(8)
			expect(
				inv3.add(p3, "Wood", 5) == false and inv3.getQty(p3, "Wood") == 0,
				"stale commit = refusal"
			)
			expect(inv3.remove(p3, "Wood", 1) == false, "nothing to remove")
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
					return { slots = inv.getSlots(p), grid = gate.snapshot(p) }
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
			local before = gate.snapshot(p)
			expect(gate.canAcceptBasket(p, { OldSword = 1, Wood = 3, Herb = 2 }) == true, "empty grid fits")
			expect(gate.canAcceptBasket(p, { OldSword = 8 }) == false, "eight swords are 64 cells")
			expect(gate.canAcceptBasket(p, { NoSuchItem = 1 }) == false, "unknown item")
			expect(gate.canAcceptBasket(p, { Wood = 0 }) == false, "bad ledger")
			expect(gate.snapshot(p) == before and next(gate.totals(p)) == nil, "nothing mutated")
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
			local before = gate.snapshot(p)
			local counts: { [string]: number } = { OldSword = 9, Wood = 40, Herb = 2, NoSuchItem = 4 }
			local fitting, overflow, code = gate.loadSplit(counts)
			expect(code == nil, "no code")
			for id, n in counts do
				expect((fitting[id] or 0) + (overflow[id] or 0) == n, "conserved " .. id)
			end
			expect((overflow.OldSword or 0) >= 1 and overflow.NoSuchItem == 4, "overflow and unknown")
			expect(gate.snapshot(p) == before and gate.totals(p).Herb == 3, "player state untouched")
			-- same split as the real rebuild
			local rebuildOverflow = gate.rebuild({}, counts)
			expect(deepEq(rebuildOverflow, overflow), "same overflow as rebuild")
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
				local snap = gate.snapshot(p)
				local predicted = gate.canAcceptBasket(p, basket, removing)
				expect(gate.snapshot(p) == snap, "trial " .. trial .. ": the check mutated")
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
				gate.restore(p, snap)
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
			local before = gate.snapshot(p)
			inv.canAccept(p, { Wood = 3 })
			expect(gate.snapshot(p) == before, "pre-flight mutates nothing")
			-- A gate without canAcceptBasket (older table) leaves canAccept as before.
			inv.setCapacityGate({
				plan = gate.plan,
				commit = gate.commit,
				fitCount = gate.fitCount,
				reset = gate.reset,
			})
			expect(inv.canAccept(p, { OldSword = 1 }) == true, "legacy gate table: vendor-only answer")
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
			expect(string.find(text, "capacityGate.reset(player)", 1, true), "clearAll resets the grid")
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
			expect(string.find(port, "gate.forget(player)", 1, true), "Port.forget forgets the grid")
			-- "overflow" may appear in the Port only on the load path (replaceBody, takeLoadOverflow).
			local regions = {}
			for _, anchors in ipairs({
				{ "-- The load path (G2b-2b-1)", "local function replaceBody(" },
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
			local baseline = news
			local p = {}
			expect(add(gate, p, "Wood", 5), "add")
			gate.forget(p)
			local after = news
			for _ = 1, 10 do
				gate.canAcceptBasket(p, { Wood = 1 })
				gate.fitCount(p, "Wood", 3)
				gate.plan(p, { kind = "add", itemId = "Wood", n = 1 })
				gate.totals(p)
				gate.snapshot(p)
				gate.checkInvariant(p, function()
					return 0
				end)
			end
			expect(news == after and after == baseline, "reads never allocate a layout")
			expect(next(gate.totals(p)) == nil, "forgotten player reads as empty")
			expect(gate.fitCount(p, "Wood", 3) == 3, "and can still be planned against")
			local planned = gate.plan(p, { kind = "add", itemId = "Wood", n = 2 })
			expect(planned ~= nil and gate.commit(p, planned), "commit writes the state")
			expect(gate.totals(p).Wood == 2, "committed")
		end,
	},
	{
		name = "vendor canAccept fails closed when the gate's canAcceptBasket throws; a gateless path is unchanged",
		run = function(s)
			local inv, newPlayer = s.newVendor()
			local p = newPlayer(64)
			local gate = makeGate(s)
			inv.setCapacityGate({
				plan = gate.plan,
				commit = gate.commit,
				fitCount = gate.fitCount,
				reset = gate.reset,
				canAcceptBasket = function()
					error("gate boom")
				end,
			})
			expect(inv.canAccept(p, { Wood = 1 }) == false, "throwing gate: refused, no error")
			inv.setCapacityGate(nil)
			expect(inv.canAccept(p, { Wood = 1 }) == true, "no gate: unchanged")
		end,
	},
	{
		name = "marked stacks in the gate: oracle consistency (property, 300 trials)",
		run = function(s)
			local yes, no, marked = 0, 0, 0
			for trial = 1, 300 do
				local rng = newRng(trial * 6151)
				local gate = makeGate(s)
				local p = {}
				for _ = 1, rng(10) - 1 do
					add(gate, p, PLAYER_IDS[rng(#PLAYER_IDS)], rng(30))
				end
				-- mark about half of the stacks with a per-unit extra
				local state: any = gate.snapshot(p)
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
				gate.restore(p, { grid = grid, ctx = state.ctx })
				local basket: { [string]: number } = {}
				for _ = 1, rng(3) do
					local id = PLAYER_IDS[rng(#PLAYER_IDS)]
					basket[id] = (basket[id] or 0) + rng(if id == "Wood" or id == "BanditCoin" then 80 else 4)
				end
				local removing: { [string]: number }? = nil
				if rng(2) == 1 then
					for id, n in gate.totals(p) do
						if rng(2) == 1 then
							removing = removing or {}
							(removing :: any)[id] = rng(n)
						end
					end
				end
				local snap = gate.snapshot(p)
				local predicted = gate.canAcceptBasket(p, basket, removing)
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
				gate.restore(p, snap)
			end
			expect(marked > 100, "marked stacks occur: " .. marked)
			expect(yes > 30 and no > 30, "both outcomes occur: " .. yes .. "/" .. no)
		end,
	},
}

return cases
