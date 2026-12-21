--!strict
-- Tests for src/shared/Eldoria/InventoryGrants.luau (G2b-2b-1): the Port's grid-aware grant logic run
-- against the REAL vendor systems/Inventory.luau (and systems/Crafting.luau) with the REAL gate.
-- Subject: { grants, gate, owner, grid, items, newVendor, read }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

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

local IDS = { "OldSword", "StoneAxe", "ElderStaff", "Wood", "WolfPelt", "Herb", "BanditCoin" }

local RECIPES = {
	Axe = {
		ingredients = { { item = "Wood", count = 2 }, { item = "Herb", count = 1 } },
		output = { item = "StoneAxe", count = 1 },
	},
	Coins = {
		ingredients = { { item = "WolfPelt", count = 1 } },
		output = { item = "BanditCoin", count = 5 },
	},
	Planks = { ingredients = { { item = "Herb", count = 3 } }, output = { item = "Wood", count = 2 } },
	Sword = {
		ingredients = { { item = "BanditCoin", count = 1 }, { item = "WolfPelt", count = 1 } },
		output = { item = "OldSword", count = 1 },
	},
}

-- One environment: real vendor Inventory with the real gate installed, the vendor Crafting, grants.
local function env(s: any, inventoryOverride: ((any) -> any)?): any
	local inv, newPlayer, loadCrafting = s.newVendor()
	local counter = 0
	local gate = s.gate.new({
		gridOwner = s.owner,
		gridInventory = s.grid,
		defs = function(itemId: string)
			return s.items[itemId]
		end,
		newId = function(): string
			counter += 1
			return "g" .. counter
		end,
	})
	inv.setCapacityGate(gate)
	local warnings: { string } = {}
	local grants = s.grants.new({
		inventory = if inventoryOverride then inventoryOverride(inv) else inv,
		gate = gate,
		itemKnown = function(itemId: string): boolean
			return s.items[itemId] ~= nil
		end,
		warn = function(text: string)
			table.insert(warnings, text)
		end,
	})
	local p = newPlayer(64)
	return {
		inv = inv,
		gate = gate,
		grants = grants,
		p = p,
		warnings = warnings,
		crafting = loadCrafting(RECIPES),
		state = function(): any
			return { slots = inv.getSlots(p), grid = gate.snapshot(p) }
		end,
		consistent = function(): boolean
			local ok = gate.checkInvariant(p, function(id: string)
				return inv.getQty(p, id)
			end, IDS)
			return ok
		end,
	}
end

local function same(a: any, b: any): boolean
	return deepEq(a.slots, b.slots) and a.grid == b.grid
end

-- The fragmented layout: WolfPelt at (1,1), four swords on top, 23 Herb stacks, 1 BanditCoin last.
local function fragmented(e: any)
	expect(e.grants.add(e.p, "WolfPelt", 1), "pelt")
	for _ = 1, 4 do
		expect(e.grants.add(e.p, "OldSword", 1), "sword")
	end
	expect(e.grants.add(e.p, "Herb", 460), "herbs")
	expect(e.grants.add(e.p, "BanditCoin", 1), "coin in the last cell")
	expect(e.grants.fitCount(e.p, "BanditCoin") == 98, "only the coin stack has room")
end

local cases: { Case } = {
	{
		name = "grants.add: all or nothing; full/invalid refusals change nothing; vendor error is unavailable",
		run = function(s)
			local e = env(s)
			for _ = 1, 7 do
				expect(e.grants.add(e.p, "OldSword", 1) == true, "seven swords fit")
			end
			local before = e.state()
			local ok, code = e.grants.add(e.p, "OldSword", 1)
			expect(ok == false and code == "full", "eighth sword refused: " .. tostring(code))
			expect(same(e.state(), before), "full refusal mutated")
			-- 4 cells left: 2 Wood stacks of 10 fit, 21 does not (whole amount or nothing).
			local ok2, code2 = e.grants.add(e.p, "Wood", 21)
			expect(
				ok2 == false and code2 == "full" and e.inv.getQty(e.p, "Wood") == 0,
				"partial never placed"
			)
			local bads: { { any } } = {
				{ "NoSuchItem", 1 },
				{ "Wood", 0 },
				{ "Wood", 1.5 },
				{ "Wood", -2 },
				{ 5, 1 },
				{ "Wood", 0 / 0 },
			}
			for _, bad in bads do
				local okBad, why = e.grants.add(e.p, bad[1], bad[2])
				expect(
					okBad == false and why == "invalid",
					"invalid " .. tostring(bad[1]) .. " " .. tostring(bad[2])
				)
			end
			expect(same(e.state(), before) and e.consistent(), "nothing changed")
			local broken = env(s, function(inv: any): any
				local wrapped = table.clone(inv)
				wrapped.add = function()
					error("vendor boom")
				end
				return wrapped
			end)
			local ok3, code3 = broken.grants.add(broken.p, "Wood", 2)
			expect(ok3 == false and code3 == "unavailable" and #broken.warnings > 0, "vendor error")
		end,
	},
	{
		name = "grants.addBasket: whole basket or nothing; a mid-basket failure rolls back slots and grid",
		run = function(s)
			local e = env(s)
			expect(e.grants.addBasket(e.p, { OldSword = 1, Wood = 5, Herb = 3 }) == true, "basket fits")
			expect(e.inv.getQty(e.p, "Wood") == 5 and e.consistent(), "added")
			expect(e.grants.addBasket(e.p, {}) == true, "empty basket")
			local before = e.state()
			local ok, code = e.grants.addBasket(e.p, { OldSword = 7, Herb = 1 })
			expect(ok == false and code == "full" and same(e.state(), before), "full basket refused whole")
			local okBad, bad = e.grants.addBasket(e.p, { NoSuchItem = 1, Wood = 1 })
			expect(okBad == false and bad == "invalid" and same(e.state(), before), "invalid basket")
			expect(select(2, e.grants.addBasket(e.p, "x")) == "invalid", "non-table")
			-- Rollback: the second vendor add fails after the first landed.
			local calls = 0
			local r = env(s, function(inv: any): any
				local wrapped = table.clone(inv)
				wrapped.add = function(player: any, itemId: string, n: number): boolean
					calls += 1
					if calls == 3 then
						return false
					end
					return inv.add(player, itemId, n)
				end
				return wrapped
			end)
			expect(r.grants.add(r.p, "Herb", 2), "existing herb")
			local snap = r.state()
			local okR, codeR = r.grants.addBasket(r.p, { OldSword = 1, Wood = 4, Herb = 1 })
			expect(okR == false and codeR == "full", "mid-basket refusal")
			expect(same(r.state(), snap), "slots and grid snapshot restored")
			expect(r.inv.getQty(r.p, "OldSword") == 0 and r.inv.getQty(r.p, "Herb") == 2, "nothing kept")
			expect(r.consistent(), "invariant after rollback")
		end,
	},
	{
		name = "grants.replace: load split, gated adds once (no double count), load overflow conserves counts",
		run = function(s)
			local e = env(s)
			expect(e.grants.add(e.p, "Herb", 7), "old content")
			local counts: { [string]: number } =
				{ OldSword = 9, Wood = 40, Herb = 5, NoSuchItem = 3, BanditCoin = 3000000000 }
			local list = e.grants.replace(e.p, counts)
			local parked: { [string]: number } = {}
			local reasons: { [string]: string } = {}
			for _, entry in list do
				parked[entry.itemId] = (parked[entry.itemId] or 0) + entry.qty
				reasons[entry.itemId] = entry.reason
			end
			for id, n in counts do
				expect(e.inv.getQty(e.p, id) + (parked[id] or 0) == n, "conserved " .. id)
			end
			expect(e.inv.getQty(e.p, "Herb") <= 5, "old content replaced, not added")
			expect(reasons.NoSuchItem == "unknown-item" and reasons.BanditCoin == "too-large", "reasons")
			expect((parked.OldSword or 0) >= 2 and reasons.OldSword == "no-room", "swords overflow")
			local totals = e.gate.totals(e.p)
			for id in counts do
				expect((totals[id] or 0) == e.inv.getQty(e.p, id), "grid counted once: " .. id)
			end
			expect(e.consistent(), "invariant")
			local again = e.grants.replace(e.p, {})
			expect(
				#again == 0 and #e.inv.getSlots(e.p) == 0 and next(e.gate.totals(e.p)) == nil,
				"empty load"
			)
		end,
	},
	{
		name = "craft: refund may not fit a fragmented grid; pre-flight refuses 'full' before anything is consumed",
		run = function(s)
			-- 1. Why: on the gate alone, remove coin + pelt then re-add them in that order -> the coin
			-- lands in the pelt's 2x2 hole and the pelt no longer fits (a refund would lose it).
			local e = env(s)
			fragmented(e)
			local q = {}
			e.gate.restore(q, e.gate.snapshot(e.p))
			local function apply(kind: string, id: string): boolean
				local planned = e.gate.plan(q, { kind = kind, itemId = id, n = 1 })
				return planned ~= nil and (e.gate.commit(q, planned))
			end
			expect(apply("remove", "BanditCoin") and apply("remove", "WolfPelt"), "ingredients out")
			expect(not apply("add", "OldSword"), "output does not fit")
			expect(apply("add", "BanditCoin"), "coin back")
			expect(not apply("add", "WolfPelt"), "documented risk: the pelt refund is refused")
			-- 2. grants.craft refuses before calling the vendor craft.
			local before = e.state()
			local ran = false
			local ok, code = e.grants.craft(e.p, RECIPES.Sword, function(): boolean
				ran = true
				return true
			end)
			expect(ok == false and code == "full" and not ran and same(e.state(), before), "pre-flight")
			-- 3. The vendor craft itself (patched consumeProduce) also refuses up front.
			expect(e.crafting.canCraft(e.p, "Sword") == true, "ingredients present")
			expect(e.crafting.craft(e.p, "Sword") == false, "vendor refuses")
			expect(same(e.state(), before) and e.inv.getQty(e.p, "WolfPelt") == 1, "nothing consumed")
			-- 4. A craft that fits goes through the vendor and keeps the invariant.
			local f = env(s)
			expect(f.grants.addBasket(f.p, { BanditCoin = 1, WolfPelt = 1 }), "ingredients")
			local okC = f.grants.craft(f.p, RECIPES.Sword, function(): boolean
				return f.crafting.craft(f.p, "Sword")
			end)
			expect(
				okC == true and f.inv.getQty(f.p, "OldSword") == 1 and f.inv.getQty(f.p, "WolfPelt") == 0,
				"crafted"
			)
			expect(f.consistent(), "invariant after craft")
			expect(select(
				2,
				f.grants.craft(f.p, nil, function()
					return true
				end)
			) == "invalid", "bad recipe")
		end,
	},
	{
		name = "harvestCheck and fitCount: refuse 'full' when the yield does not fit; nothing is mutated",
		run = function(s)
			local e = env(s)
			for _ = 1, 7 do
				e.grants.add(e.p, "OldSword", 1)
			end
			local before = e.state()
			expect(e.grants.fitCount(e.p, "Wood") == 20, "two Wood stacks fit")
			expect(e.grants.fitCount(e.p, "Wood", 5) == 5 and e.grants.fitCount(e.p, "Nope") == 0, "fitCount")
			expect(e.grants.harvestCheck(e.p, "Wood", 20) == true, "fits")
			local ok, code = e.grants.harvestCheck(e.p, "Wood", 21)
			expect(ok == false and code == "full", "full")
			expect(select(2, e.grants.harvestCheck(e.p, "Nope", 1)) == "invalid", "unknown")
			expect(
				e.grants.harvestCheck(e.p, "Wood", 0) == true and e.grants.harvestCheck(e.p, "", 3),
				"no grant"
			)
			expect(same(e.state(), before), "reads only")
		end,
	},
	{
		name = "gate minors: frozen shared empty layout, plans bound to their player, forget makes plans stale",
		run = function(s)
			local e = env(s)
			local empty = e.gate.snapshot({})
			expect(
				table.isfrozen(empty) and table.isfrozen(empty.grid) and table.isfrozen(empty.grid.items),
				"frozen"
			)
			expect(not pcall(function()
				empty.grid.items.x = 1
			end), "cannot mutate the shared layout")
			local a, b = {}, {}
			local planned = e.gate.plan(a, { kind = "add", itemId = "Wood", n = 2 })
			local ok, code = e.gate.commit(b, planned)
			expect(
				ok == false and code == "stale" and next(e.gate.totals(b)) == nil,
				"A's plan cannot commit for B"
			)
			local p2 = e.gate.plan(a, { kind = "add", itemId = "Wood", n = 2 })
			e.gate.forget(a)
			local ok2, code2 = e.gate.commit(a, p2)
			expect(ok2 == false and code2 == "stale", "plan, forget, commit is stale")
			local p3 = e.gate.plan(a, { kind = "add", itemId = "Wood", n = 2 })
			expect(e.gate.commit(a, p3) == true, "a fresh plan after forget commits")
			-- GridInventory.merge validates entries before comparing extras (cyclic entry).
			local g = s.grid.new(4, 4)
			local cyc: any = { instanceId = "c", itemId = "Herb", quantity = 1, secured = false }
			local ctx = {
				defs = function(id: string)
					return s.items[id]
				end,
				newId = function(): string
					return "z"
				end,
			}
			local g1 = s.grid.place(
				g,
				{ instanceId = "a", itemId = "Herb", quantity = 1, secured = false },
				1,
				1,
				false,
				ctx
			)
			local g2 = s.grid.place(
				g1,
				{ instanceId = "c", itemId = "Herb", quantity = 1, secured = false },
				2,
				1,
				false,
				ctx
			)
			local loop: any = {}
			loop.self = loop
			local corrupted = table.clone(g2)
			corrupted.items = table.clone(g2.items)
			local placement = table.clone(corrupted.items.c)
			cyc.mark = loop
			placement.entry = cyc
			corrupted.items.c = placement
			local okMerge, res, merged, why = pcall(s.grid.merge, corrupted, "c", "a", ctx)
			expect(
				okMerge and res == corrupted and merged == false and why == "bad-extra",
				"merge refuses a cyclic entry: " .. tostring(why)
			)
		end,
	},
	{
		name = "property: random add/addBasket/remove/craft/replace keep grid == vendor and conserve counts",
		run = function(s)
			local refusals, successes = 0, 0
			for _, seed in ipairs({ 7, 77, 777 }) do
				local rng = newRng(seed)
				local e = env(s)
				local model: { [string]: number } = {}
				local function held(id: string): number
					return model[id] or 0
				end
				for step = 1, 400 do
					local label = "seed " .. seed .. " step " .. step
					local roll = rng(100)
					local id = IDS[rng(#IDS)]
					local before = e.state()
					local changed = true
					if roll <= 30 then
						local n = rng(if id == "Wood" or id == "Herb" or id == "BanditCoin" then 30 else 2)
						if e.grants.add(e.p, id, n) then
							model[id] = held(id) + n
						else
							changed = false
						end
					elseif roll <= 45 then
						local basket: { [string]: number } = {}
						for _ = 1, rng(3) do
							local bid = IDS[rng(#IDS)]
							basket[bid] = (basket[bid] or 0) + rng(6)
						end
						if e.grants.addBasket(e.p, basket) then
							for bid, n in basket do
								model[bid] = held(bid) + n
							end
						else
							changed = false
						end
					elseif roll <= 70 then
						local n = rng(8)
						if e.inv.remove(e.p, id, n) then
							model[id] = held(id) - n
						else
							expect(held(id) < n, label .. ": remove refused although held")
							changed = false
						end
					elseif roll <= 92 then
						local names = { "Axe", "Coins", "Planks", "Sword" }
						local rid = names[rng(#names)]
						if e.crafting.canCraft(e.p, rid) then
							local ok = e.grants.craft(e.p, RECIPES[rid], function(): boolean
								return e.crafting.craft(e.p, rid)
							end)
							if ok then
								for _, ing in RECIPES[rid].ingredients do
									model[ing.item] = held(ing.item) - ing.count
								end
								local out = RECIPES[rid].output
								model[out.item] = held(out.item) + out.count
							else
								changed = false
							end
						else
							changed = false
						end
					else
						local counts: { [string]: number } = {}
						for _ = 1, rng(5) do
							local cid = IDS[rng(#IDS)]
							counts[cid] = (counts[cid] or 0) + rng(if cid == "Wood" then 200 else 5)
						end
						local list = e.grants.replace(e.p, counts)
						local parked: { [string]: number } = {}
						for _, entry in list do
							parked[entry.itemId] = (parked[entry.itemId] or 0) + entry.qty
						end
						table.clear(model)
						for cid, n in counts do
							model[cid] = n - (parked[cid] or 0)
							expect(model[cid] >= 0, label .. ": load overflow larger than the input")
						end
					end
					if changed then
						successes += 1
					else
						refusals += 1
						expect(same(e.state(), before), label .. ": a refusal changed state")
					end
					for _, cid in IDS do
						expect(e.inv.getQty(e.p, cid) == held(cid), label .. ": model vs vendor " .. cid)
					end
					expect(e.consistent(), label .. ": grid total ~= vendor count")
				end
				expect(
					#e.warnings == 0,
					"seed " .. seed .. ": unexpected warnings: " .. tostring(e.warnings[1])
				)
			end
			expect(refusals > 100 and successes > 300, "both outcomes: " .. refusals .. "/" .. successes)
		end,
	},
	{
		name = "InventoryGrants source guards: pure, strict, no persistence, no Roblox",
		run = function(s)
			local text = s.read("src/shared/Eldoria/InventoryGrants.luau")
			expect(string.sub(text, 1, 9) == "--!strict", "--!strict")
			for _, needle in ipairs({
				"require(",
				"game:",
				"GetService",
				"task.",
				"wait(",
				"Instance",
				"Remote",
				"DataStore",
				"rebuild(",
				"setCapacityGate",
			}) do
				expect(not string.find(text, needle, 1, true), "InventoryGrants uses " .. needle)
			end
		end,
	},
}

return cases
