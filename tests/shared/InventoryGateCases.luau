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

	-- ── source guards ────────────────────────────────────────────────────────────────────────────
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
		name = "guards: nothing in src installs the gate yet (G2b-2 changes this guard deliberately)",
		run = function(s)
			-- G2b-1 is the SEAM only. G2b-2 wires the Port and must update this guard together with
			-- the design document; until then setCapacityGate( may appear only in the vendor module.
			for _, path in ipairs(s.listAll("src")) do
				local text = s.read(path)
				local _, n = string.gsub(text, "setCapacityGate%(", "")
				if path == "src/shared/SurvivorCore/systems/Inventory.luau" then
					expect(n == 1, "the vendor defines setCapacityGate once, got " .. n)
				else
					expect(n == 0, path .. " installs the capacity gate (G2b-2 not started)")
				end
				expect(
					path == "src/shared/Eldoria/InventoryGate.luau"
						or not string.find(text, "InventoryGate", 1, true),
					path .. " references InventoryGate (not wired yet)"
				)
			end
		end,
	},
}

return cases
