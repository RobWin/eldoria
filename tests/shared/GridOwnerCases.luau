--!strict
-- Tests for src/shared/Eldoria/GridOwner.luau (G2a). Subject: { owner, grid, items } where `items`
-- is the real ItemData.Items table (footprints from ItemData.Placement).
type Case = { name: string, run: (any) -> () }

-- Small deterministic PRNG (LCG), no math.random.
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

local synthetic: { [string]: any } = {
	pebble = { width = 1, height = 1, canRotate = true, maxStack = 1 },
	sword = { width = 2, height = 4, canRotate = true, maxStack = 1 },
	bar = { width = 1, height = 4, canRotate = true, maxStack = 1 },
	gem = { width = 1, height = 2, canRotate = true, maxStack = 10 },
}

local function makeCtx(subject: any, defs: any, newId: (() -> string)?): any
	local counter = 0
	return {
		defs = function(itemId: string)
			return defs[itemId]
		end,
		newId = newId or function(): string
			counter += 1
			return "o" .. counter
		end,
		gridInventory = subject.grid,
	}
end

local function realCtx(subject: any): any
	return makeCtx(subject, subject.items, nil)
end

local function cellsUsed(state: any): number
	local total = 0
	for _, p in state.grid.items do
		total += p.w * p.h
	end
	return total
end

local function sum(ledger: { [string]: number }): number
	local total = 0
	for _, v in ledger do
		total += v
	end
	return total
end

local function put(
	subject: any,
	state: any,
	id: string,
	itemId: string,
	qty: number,
	x: number,
	y: number
): any
	local grid, ok, code = subject.grid.place(
		state.grid,
		{ instanceId = id, itemId = itemId, quantity = qty, secured = false },
		x,
		y,
		false,
		state.ctx
	)
	assert(ok, "setup place failed: " .. tostring(code))
	return { grid = grid, ctx = state.ctx }
end

-- 10x6 grid with a pebble on every cell where (x + y) is even: 30 free single cells, nothing larger.
local function checkerboard(subject: any, ctx: any): any
	local state = subject.owner.new(10, 6, ctx)
	local n = 0
	for y = 1, 6 do
		for x = 1, 10 do
			if (x + y) % 2 == 0 then
				n += 1
				state = put(subject, state, "p" .. n, "pebble", 1, x, y)
			end
		end
	end
	return state
end

local function assertUnchanged(subject: any, before: any, beforeData: any, after: any)
	assert(after == before, "failed operation must return the same state reference")
	assert(deepEq(subject.owner.serialize(after), beforeData), "serialized state must be identical")
end

local function expect(ok: boolean, message: string)
	assert(ok, message)
end

local cases: { Case } = {
	{
		name = "default size constants are 10 x 6",
		run = function(s)
			expect(s.owner.DEFAULT_WIDTH == 10 and s.owner.DEFAULT_HEIGHT == 6, "defaults")
			local state = s.owner.new(s.owner.DEFAULT_WIDTH, s.owner.DEFAULT_HEIGHT, realCtx(s))
			expect(state.grid.width == 10 and state.grid.height == 6, "grid size")
			expect(next(s.owner.totals(state)) == nil, "empty")
		end,
	},
	{
		name = "add is all or nothing: a large item into a fragmented grid fails and leaves the state identical",
		run = function(s)
			local state = checkerboard(s, makeCtx(s, synthetic, nil))
			local data = s.owner.serialize(state)
			expect(s.owner.totals(state).pebble == 30, "30 pebbles placed")
			local nextState, added, code = s.owner.add(state, "sword", 1)
			expect(code == "full" and added == 0, "full expected, got " .. tostring(code))
			assertUnchanged(s, state, data, nextState)
			expect(not s.owner.canAccept(state, "sword", 1, nil), "canAccept agrees")
			-- gems 1x2 do not fit either (no two adjacent free cells in a checkerboard)
			local _, gemAdded, gemCode = s.owner.add(state, "gem", 1)
			expect(gemCode == "full" and gemAdded == 0, "gem does not fit")
			-- a whole amount that only partly fits is still refused: 31 pebbles vs 30 free cells
			local _, pebAdded, pebCode = s.owner.add(state, "pebble", 31)
			expect(pebCode == "full" and pebAdded == 0, "31 pebbles refused entirely")
			local filled, fAdded, fCode = s.owner.add(state, "pebble", 30)
			expect(fCode == nil and fAdded == 30 and cellsUsed(filled) == 60, "exactly 30 fit")
			expect(cellsUsed(state) == 30, "original untouched")
		end,
	},
	{
		name = "addUpTo fills deterministically and reports the remainder",
		run = function(s)
			local state = checkerboard(s, makeCtx(s, synthetic, nil))
			local data = s.owner.serialize(state)
			local nextState, added, remainder, code = s.owner.addUpTo(state, "pebble", 35)
			expect(code == nil and added == 30 and remainder == 5, "30 added, 5 left")
			expect(cellsUsed(nextState) == 60 and s.owner.totals(nextState).pebble == 60, "grid full")
			expect(deepEq(s.owner.serialize(state), data), "input not mutated")
			local same, a0, r0 = s.owner.addUpTo(nextState, "pebble", 4)
			expect(same == nextState and a0 == 0 and r0 == 4, "nothing fits: same state, remainder 4")
			-- existing stacks first: gems top up the 3-gem stack before a new stack is opened
			local ctx = makeCtx(s, synthetic, nil)
			local g = s.owner.new(4, 2, ctx)
			g = s.owner.add(g, "gem", 3)
			local g2, ga, gr = s.owner.addUpTo(g, "gem", 12)
			expect(ga == 12 and gr == 0, "all 12 gems placed")
			local stacks = 0
			for _ in g2.grid.items do
				stacks += 1
			end
			expect(stacks == 2 and s.owner.totals(g2).gem == 15, "3 + 12 = 15 gems in 2 stacks (10 + 5)")
			local _, ua, ur, ucode = s.owner.addUpTo(state, "unknown", 3)
			expect(ua == 0 and ur == 3 and ucode == "unknown-item", "unknown item rejected")
		end,
	},
	{
		name = "add and remove reject bad input and keep the state",
		run = function(s)
			local state = s.owner.new(10, 6, realCtx(s))
			for _, bad in { 0, -1, 1.5, math.huge } do
				local n1, a1, c1 = s.owner.add(state, "Wood", bad)
				expect(n1 == state and a1 == 0 and c1 == "bad-amount", "add bad amount " .. tostring(bad))
				local n2, r2, c2 = s.owner.remove(state, "Wood", bad)
				expect(n2 == state and r2 == 0 and c2 == "bad-amount", "remove bad amount")
			end
			local _, _, cu = s.owner.add(state, "NoSuchItem", 1)
			expect(cu == "unknown-item", "unknown item")
			local _, rr, cr = s.owner.remove(state, "Wood", 1)
			expect(rr == 0 and cr == "insufficient", "remove from empty")
		end,
	},
	{
		name = "remove is all or nothing and uses smallest stack first",
		run = function(s)
			local state = s.owner.new(10, 6, realCtx(s))
			state = s.owner.add(state, "Wood", 25)
			expect(s.owner.totals(state).Wood == 25, "25 wood in 3 stacks")
			local data = s.owner.serialize(state)
			local n1, r1, c1 = s.owner.remove(state, "Wood", 26)
			expect(r1 == 0 and c1 == "insufficient", "26 refused")
			assertUnchanged(s, state, data, n1)
			local n2, r2, c2 = s.owner.remove(state, "Wood", 7)
			expect(r2 == 7 and c2 == nil and s.owner.totals(n2).Wood == 18, "7 removed")
			-- smallest stack (5) disappears first, then 2 come off a full one
			local stacks = {}
			for _, p in n2.grid.items do
				table.insert(stacks, p.entry.quantity)
			end
			table.sort(stacks)
			expect(#stacks == 2 and stacks[1] == 8 and stacks[2] == 10, "stacks 8 and 10 remain")
			expect(s.owner.totals(state).Wood == 25, "input untouched")
		end,
	},
	{
		name = "optional ctx.worse ranks removal and canAcceptBasket frees the same cells; without it nothing changes",
		run = function(s)
			local defs = table.clone(synthetic)
			defs.plank = { width = 2, height = 1, canRotate = false, maxStack = 1 }
			local function worse(a: any, b: any): boolean
				return (a.score or 0) < (b.score or 0)
			end
			local function world(withWorse: boolean): any
				local ctx = makeCtx(s, defs, nil)
				if withWorse then
					ctx.worse = worse
				end
				local grid = s.grid.new(3, 2)
				local specs: { { any } } = {
					{ "g1", 1, 1, false, 1 },
					{ "g2", 2, 1, true, 5 },
					{ "g3", 2, 2, true, 9 },
				}
				for _, p in specs do
					local placed, ok, code = s.grid.place(
						grid,
						{ instanceId = p[1], itemId = "gem", quantity = 1, secured = false, score = p[5] },
						p[2],
						p[3],
						p[4],
						ctx
					)
					expect(ok, "setup " .. tostring(code))
					grid = placed
				end
				local state, code = s.owner.fromGrid(grid, ctx)
				expect(state ~= nil, "fromGrid " .. tostring(code))
				return state
			end
			local plain, ranked = world(false), world(true)
			-- Without the comparator: highest id first, exactly as before.
			local a = s.owner.remove(plain, "gem", 1)
			expect(a.grid.items.g3 == nil and a.grid.items.g1 ~= nil, "plain order")
			expect(s.owner.canAccept(plain, "plank", 1, { gem = 1 }), "plain: g3 frees a plank slot")
			-- With it: the worst unit first; survivors keep id and fields.
			local b = s.owner.remove(ranked, "gem", 1)
			expect(b.grid.items.g1 == nil and b.grid.items.g2.entry.score == 5, "worst first")
			expect(not s.owner.canAccept(ranked, "plank", 1, { gem = 1 }), "ranked: g1 frees no plank slot")
			expect(s.owner.canAccept(ranked, "plank", 1, { gem = 2 }), "ranked: g1 and g2 free one")
			local c = s.owner.remove(ranked, "gem", 2)
			expect(c.grid.items.g3 ~= nil and c.grid.items.g3.entry.score == 9, "two worst gone")
			expect(c.grid.items.g1 == nil and c.grid.items.g2 == nil, "g1 and g2 removed")
		end,
	},
	{
		name = "canAccept matches really applying add (60+ seeds, fragmented grids)",
		run = function(s)
			local ids = { "pebble", "sword", "bar", "gem" }
			local agree = 0
			local fitCount, failCount = 0, 0
			for seed = 1, 72 do
				local rng = newRng(seed * 7919)
				local state = s.owner.new(6, 5, makeCtx(s, synthetic, nil))
				for _ = 1, rng(14) + 4 do
					local nextState = s.owner.addUpTo(state, ids[rng(#ids)], rng(3))
					state = nextState
					if rng(3) == 1 then
						state = s.owner.remove(state, ids[rng(#ids)], 1)
					end
				end
				for _ = 1, 4 do
					local itemId = ids[rng(#ids)]
					local amount = rng(6)
					local predicted = s.owner.canAccept(state, itemId, amount, nil)
					local data = s.owner.serialize(state)
					local nextState, added, code = s.owner.add(state, itemId, amount)
					expect(predicted == (code == nil), "canAccept parity, seed " .. seed)
					if predicted then
						fitCount += 1
						expect(added == amount and nextState ~= state, "applied")
					else
						failCount += 1
						assertUnchanged(s, state, data, nextState)
					end
					agree += 1
				end
			end
			expect(agree == 72 * 4, "all checks ran")
			expect(
				fitCount > 20 and failCount > 20,
				"both outcomes exercised: " .. fitCount .. "/" .. failCount
			)
		end,
	},
	{
		name = "canAccept with alsoRemoving matches craft (60+ seeds)",
		run = function(s)
			local ids = { "pebble", "sword", "bar", "gem" }
			local fitCount, failCount = 0, 0
			for seed = 1, 72 do
				local rng = newRng(seed * 104729)
				local state = s.owner.new(6, 5, makeCtx(s, synthetic, nil))
				for _ = 1, rng(12) + 4 do
					state = s.owner.addUpTo(state, ids[rng(#ids)], rng(3))
				end
				local held = s.owner.totals(state)
				local ingredients: { [string]: number } = {}
				for _, id in ids do
					if (held[id] or 0) > 0 and rng(2) == 1 then
						ingredients[id] = rng(held[id])
					end
				end
				local outputs = { [ids[rng(#ids)]] = rng(3) }
				local predicted = s.owner.canAcceptBasket(state, outputs, ingredients)
				local data = s.owner.serialize(state)
				local nextState, ok, code = s.owner.craft(state, ingredients, outputs)
				expect(predicted == ok, "craft parity, seed " .. seed .. " code " .. tostring(code))
				if ok then
					fitCount += 1
					local valid = s.grid.validate(nextState.grid, nextState.ctx)
					expect(valid, "valid after craft")
				else
					failCount += 1
					assertUnchanged(s, state, data, nextState)
				end
			end
			expect(
				fitCount > 15 and failCount > 5,
				"both outcomes exercised: " .. fitCount .. "/" .. failCount
			)
		end,
	},
	{
		name = "craft is atomic on a fragmented grid: a 2x4 sword fits only after the ingredients are removed",
		run = function(s)
			local ctx = makeCtx(s, synthetic, nil)
			local state = s.owner.new(2, 4, ctx)
			state = put(s, state, "b1", "bar", 1, 1, 1)
			state = put(s, state, "b2", "bar", 1, 2, 1)
			local data = s.owner.serialize(state)
			expect(not s.owner.canAccept(state, "sword", 1, nil), "sword does not fit before")
			expect(s.owner.canAccept(state, "sword", 1, { bar = 2 }), "sword fits once both bars are gone")
			local crafted, ok, code = s.owner.craft(state, { bar = 2 }, { sword = 1 })
			expect(ok and code == nil, "craft ok " .. tostring(code))
			local t = s.owner.totals(crafted)
			expect(t.sword == 1 and t.bar == nil, "bars consumed, sword created")
			expect(s.grid.validate(crafted.grid, ctx), "valid")
			expect(deepEq(s.owner.serialize(state), data), "input state not mutated")
			-- one bar is not enough room: nothing changes
			local same, ok2, code2 = s.owner.craft(state, { bar = 1 }, { sword = 1 })
			expect(not ok2 and code2 == "full", "full expected, got " .. tostring(code2))
			assertUnchanged(s, state, data, same)
			-- missing ingredient
			local same3, ok3, code3 = s.owner.craft(state, { bar = 3 }, { gem = 1 })
			expect(not ok3 and code3 == "missing_ingredients", "missing")
			assertUnchanged(s, state, data, same3)
			local same4, ok4, code4 = s.owner.craft(state, { bar = 0 }, { gem = 1 })
			expect(not ok4 and code4 == "bad-ledger", "bad ledger")
			assertUnchanged(s, state, data, same4)
		end,
	},
	{
		name = "craft restores the snapshot when a later step fails",
		run = function(s)
			local colliding = false
			local counter = 0
			local ctx = makeCtx(s, synthetic, function(): string
				if colliding then
					return "keep"
				end
				counter += 1
				return "o" .. counter
			end)
			local state = s.owner.new(3, 4, ctx)
			state = put(s, state, "b1", "bar", 1, 1, 1)
			state = put(s, state, "b2", "bar", 1, 2, 1)
			state = put(s, state, "keep", "pebble", 1, 3, 1)
			local data = s.owner.serialize(state)
			expect(s.owner.canAccept(state, "sword", 1, { bar = 2 }), "plan says it fits")
			colliding = true
			local same, ok, code = s.owner.craft(state, { bar = 2 }, { sword = 1 })
			expect(not ok and code == "duplicate-id", "duplicate id surfaces, got " .. tostring(code))
			assertUnchanged(s, state, data, same)
			expect(s.owner.totals(same).bar == 2, "ingredients still present")
			colliding = false
			local _, ok2 = s.owner.craft(state, { bar = 2 }, { sword = 1 })
			expect(ok2, "works again with a sane id source")
		end,
	},
	{
		name = "transaction and snapshot roll back to the old immutable state",
		run = function(s)
			local state = s.owner.new(10, 6, realCtx(s))
			state = s.owner.add(state, "Wood", 5)
			local data = s.owner.serialize(state)
			local snap = s.owner.snapshot(state)
			local rolled, ok = s.owner.transaction(state, function(cur: any): (boolean, any?)
				local a = s.owner.add(cur, "Stone", 4)
				local b, removed = s.owner.remove(a, "Wood", 5)
				expect(removed == 5 and s.owner.totals(b).Stone == 4, "work happened inside")
				return false, b
			end)
			expect(not ok and rolled == state, "failed transaction returns the old state")
			assertUnchanged(s, state, data, rolled)
			local committed, ok2 = s.owner.transaction(state, function(cur: any): (boolean, any?)
				return true, (s.owner.add(cur, "Stone", 4))
			end)
			expect(ok2 and committed ~= state and s.owner.totals(committed).Stone == 4, "commit")
			expect(s.owner.restore(snap) == state, "restore returns the snapshot")
			local nilCommit, ok3 = s.owner.transaction(state, function(): (boolean, any?)
				return true, nil
			end)
			expect(not ok3 and nilCommit == state, "ok without a state is a rollback")
		end,
	},
	{
		name = "secured stacks are rejected in G2",
		run = function(s)
			local ctx = realCtx(s)
			local grid, ok = s.grid.place(
				s.grid.new(10, 6),
				{ instanceId = "sec1", itemId = "OldSword", quantity = 1, secured = true },
				1,
				1,
				false,
				ctx
			)
			expect(ok, "setup")
			local state, code = s.owner.fromGrid(grid, ctx)
			expect(state ~= nil and code == nil, "importable")
			expect(s.owner.hasSecured(state), "flag detected")
			local data = s.owner.serialize(state)
			local n1, a1, c1 = s.owner.add(state, "Wood", 1)
			expect(a1 == 0 and c1 == "secured_unsupported", "add rejected")
			assertUnchanged(s, state, data, n1)
			local n2, r2, c2 = s.owner.remove(state, "OldSword", 1)
			expect(r2 == 0 and c2 == "secured_unsupported", "remove rejected")
			assertUnchanged(s, state, data, n2)
			local _, _, c3, c3b = s.owner.addUpTo(state, "Wood", 1)
			expect(c3 == 1 and c3b == "secured_unsupported", "addUpTo rejected")
			local n4, ok4, c4 = s.owner.craft(state, {}, { Wood = 1 })
			expect(not ok4 and c4 == "secured_unsupported", "craft rejected")
			assertUnchanged(s, state, data, n4)
			expect(not s.owner.canAccept(state, "Wood", 1, nil), "canAccept false")
			-- an invalid grid cannot be imported
			local broken = s.grid.new(10, 6)
			broken.items.a = {
				entry = { instanceId = "a", itemId = "Wood", quantity = 1, secured = false },
				x = 1,
				y = 1,
				rotated = false,
				w = 1,
				h = 2,
			}
			broken.items.b = {
				entry = { instanceId = "b", itemId = "Wood", quantity = 1, secured = false },
				x = 1,
				y = 1,
				rotated = false,
				w = 1,
				h = 2,
			}
			local bad, badCode = s.owner.fromGrid(broken, ctx)
			expect(bad == nil and badCode == "blocked", "overlapping grid refused")
		end,
	},
	{
		name = "checkInvariant passes on a consistent ledger and reports deliberate corruption",
		run = function(s)
			local state = s.owner.new(10, 6, realCtx(s))
			state = s.owner.add(state, "Wood", 25)
			state = s.owner.add(state, "OldSword", 1)
			local ledger = { Wood = 25, OldSword = 1 }
			local ok, report, gridCode = s.owner.checkInvariant(state, ledger)
			expect(ok and #report == 0 and gridCode == nil, "consistent")
			local bad1, r1 = s.owner.checkInvariant(state, { Wood = 24, OldSword = 1 })
			expect(
				not bad1
					and #r1 == 1
					and r1[1].itemId == "Wood"
					and r1[1].grid == 25
					and r1[1].ledger == 24
					and r1[1].difference == 1,
				"ledger one too low"
			)
			local bad2, r2 = s.owner.checkInvariant(state, { Wood = 25, OldSword = 1, Stone = 3 })
			expect(
				not bad2 and #r2 == 1 and r2[1].itemId == "Stone" and r2[1].difference == -3,
				"ledger has extra item"
			)
			local bad3, r3 = s.owner.checkInvariant(state, { Wood = 25 })
			expect(
				not bad3 and #r3 == 1 and r3[1].itemId == "OldSword" and r3[1].difference == 1,
				"ledger lacks item"
			)
			-- structurally broken grid is reported through the third value
			local broken = { grid = s.grid.new(10, 6), ctx = state.ctx }
			broken.grid.items.zz = {
				entry = { instanceId = "zz", itemId = "Wood", quantity = 1, secured = false },
				x = 20,
				y = 1,
				rotated = false,
				w = 1,
				h = 2,
			}
			local bad4, r4, code4 = s.owner.checkInvariant(broken, { Wood = 1 })
			expect(not bad4 and #r4 == 0 and code4 == "out-of-bounds", "grid corruption detected")
		end,
	},
	{
		name = "fromCounts conserves everything: grid plus overflow equals the input",
		run = function(s)
			local counts: { [string]: number } =
				{ Wood = 250, Stone = 500, OldSword = 3, WolfPelt = 40, Herb = 7, Ghost = 4 }
			local ctx = realCtx(s)
			local state, overflow, code = s.owner.fromCounts(counts, ctx)
			expect(state ~= nil and code == nil, "built")
			local held = s.owner.totals(state)
			local total = 0
			for itemId, count in counts do
				local sumOf = (held[itemId] or 0) + (overflow[itemId] or 0)
				expect(sumOf == count, itemId .. " conserved")
				total += count
			end
			expect(sum(held) + sum(overflow) == total, "grand total conserved")
			expect(overflow.Ghost == 4, "unknown item lands in overflow, not lost")
			expect(sum(overflow) > 4, "something real overflowed too")
			expect(s.grid.validate(state.grid, ctx), "valid grid")
			local ok = s.owner.checkInvariant(state, held)
			expect(ok, "invariant against own totals")
			local bad, badOverflow, badCode = s.owner.fromCounts({ Wood = 0 }, ctx)
			expect(
				bad == nil and next(badOverflow) == nil and badCode == "bad-quantity",
				"bad ledger refused"
			)
			-- custom size via ctx
			local small = realCtx(s)
			small.width, small.height = 4, 4
			local st, ov = s.owner.fromCounts({ Wood = 100 }, small)
			expect(st.grid.width == 4 and sum(s.owner.totals(st)) + sum(ov) == 100, "custom size honours ctx")
		end,
	},
	{
		name = "realistic baskets on the 10x6 default bag (real ItemData footprints)",
		run = function(s)
			local ctx = realCtx(s)
			local starter =
				{ OldSword = 1, StoneAxe = 1, StonePickaxe = 1, Wood = 3, Herb = 1, HealingSalve = 1 }
			local loot = {
				Wood = 5,
				Stone = 4,
				Herb = 3,
				IronOre = 2,
				HealingSalve = 2,
				GoblinTrinket = 1,
				Elderwood = 2,
				Moonpetal = 2,
				Glowcap = 2,
				MoonSalve = 1,
			}
			local st, ov = s.owner.fromCounts(starter, ctx)
			expect(next(ov) == nil and cellsUsed(st) == 24, "starter kit is 24 cells and fits")
			local lt, lov = s.owner.fromCounts(loot, ctx)
			expect(
				next(lov) == nil and cellsUsed(lt) == 12,
				"one full chest roll of every loot type is 12 cells"
			)
			-- starter kit first, chest loot added on top (stacks merge: wood, herb, salve)
			local state = st
			for _, itemId in
				{
					"Wood",
					"Stone",
					"Herb",
					"IronOre",
					"HealingSalve",
					"GoblinTrinket",
					"Elderwood",
					"Moonpetal",
					"Glowcap",
					"MoonSalve",
				}
			do
				local nextState, added, code = s.owner.add(state, itemId, loot[itemId])
				expect(code == nil and added == loot[itemId], "loot " .. itemId .. " fits")
				state = nextState
			end
			expect(cellsUsed(state) == 32, "starter plus chest loot occupies 32 of 60 cells")
			expect(s.grid.validate(state.grid, ctx), "valid")
			-- 250 Wood alone: 25 stacks x 2 cells = 50 of 60 cells
			local wood, wov = s.owner.fromCounts({ Wood = 250 }, ctx)
			expect(next(wov) == nil and cellsUsed(wood) == 50, "250 Wood alone fits in 50 cells")
			-- but not beside the starter kit: 24 - 2 + 50 = 72 cells
			expect(not s.owner.canAccept(st, "Wood", 247, nil), "starter kit plus 250 Wood does not fit")
			local _, wa, wcode = s.owner.add(st, "Wood", 247)
			expect(wa == 0 and wcode == "full", "add refused whole")
			local _, partAdded, partRest = s.owner.addUpTo(st, "Wood", 247)
			expect(partAdded + partRest == 247 and partAdded > 0 and partRest > 0, "addUpTo splits it")
			-- 250 Wood next to sword + axe + staff: 50 + 18 = 68 > 60, does not fit
			local beside, bov =
				s.owner.fromCounts({ Wood = 250, OldSword = 1, StoneAxe = 1, ElderStaff = 1 }, ctx)
			expect(
				beside ~= nil and bov.Wood == 40 and sum(bov) == 40,
				"250 Wood plus sword, axe, staff overflows 40 Wood"
			)
			expect(cellsUsed(beside) == 60, "bag completely full")
			-- 200 Wood (40 cells) plus sword + axe + staff (18 cells) = 58 cells fits
			local fits, fov =
				s.owner.fromCounts({ Wood = 200, OldSword = 1, StoneAxe = 1, ElderStaff = 1 }, ctx)
			expect(
				fits ~= nil and next(fov) == nil and cellsUsed(fits) == 58,
				"200 Wood plus three tools fits in 58 cells"
			)
			-- a small craft works; a sword (8 cells) craft from too little ore reports missing ingredients
			local crafted, ok = s.owner.craft(state, { IronOre = 2 }, { Stone = 1 })
			expect(ok and s.owner.totals(crafted).IronOre == nil, "small craft works")
			local _, ok2, code2 = s.owner.craft(state, { IronOre = 3 }, { IronSword = 1 })
			expect(not ok2 and code2 == "missing_ingredients", "only 2 IronOre held")
		end,
	},
	{
		name = "random operations keep the grid valid, totals equal to a shadow ledger and conserve overflow",
		run = function(s)
			local ids = {
				"Wood",
				"Stone",
				"OldSword",
				"StoneAxe",
				"ElderStaff",
				"WolfPelt",
				"HealingSalve",
				"Herb",
				"WaterFlask",
			}
			local refused, crafted = 0, 0
			for seed = 1, 40 do
				local rng = newRng(seed * 15485863)
				local ctx = realCtx(s)
				local start: { [string]: number } = {}
				for _ = 1, rng(5) do
					local id = ids[rng(#ids)]
					start[id] = (start[id] or 0) + rng(30)
				end
				local state, overflow = s.owner.fromCounts(start, ctx)
				expect(state ~= nil, "built")
				local shadow: { [string]: number } = {}
				local spill: { [string]: number } = {}
				local world: { [string]: number } = {}
				for id, n in start do
					shadow[id] = n - (overflow[id] or 0)
					spill[id] = overflow[id] or 0
					world[id] = n
				end
				local held0 = s.owner.totals(state)
				for id, n in start do
					expect((held0[id] or 0) + (overflow[id] or 0) == n, "fromCounts conserves " .. id)
				end
				for step = 1, 60 do
					local op = rng(6)
					local id = ids[rng(#ids)]
					local amount = rng(12)
					if op == 1 then
						local nextState, added = s.owner.add(state, id, amount)
						state = nextState
						shadow[id] = (shadow[id] or 0) + added
						world[id] = (world[id] or 0) + added
						if added == 0 then
							refused += 1
						end
					elseif op == 2 then
						local nextState, added, rest = s.owner.addUpTo(state, id, amount)
						expect(added + rest == amount, "addUpTo accounts for the whole amount")
						state = nextState
						shadow[id] = (shadow[id] or 0) + added
						spill[id] = (spill[id] or 0) + rest
						world[id] = (world[id] or 0) + amount
					elseif op == 3 then
						local nextState, removed = s.owner.remove(state, id, amount)
						state = nextState
						shadow[id] = (shadow[id] or 0) - removed
						world[id] = (world[id] or 0) - removed
					elseif op == 4 then
						local out = ids[rng(#ids)]
						local need, make = rng(4), rng(3)
						local nextState, ok = s.owner.craft(state, { [id] = need }, { [out] = make })
						if ok then
							crafted += 1
							shadow[id] = (shadow[id] or 0) - need
							shadow[out] = (shadow[out] or 0) + make
							world[id] = (world[id] or 0) - need
							world[out] = (world[out] or 0) + make
						end
						state = nextState
					elseif op == 5 then
						local before = state
						local rolled, ok = s.owner.transaction(state, function(cur: any): (boolean, any?)
							local a = s.owner.addUpTo(cur, id, amount)
							return false, a
						end)
						expect(not ok and rolled == before, "rolled back")
					else
						local snap = s.owner.snapshot(state)
						local nextState, added, rest = s.owner.addUpTo(state, id, 1)
						expect(snap == state and added + rest == 1, "snapshot is the old state")
						shadow[id] = (shadow[id] or 0) + added
						spill[id] = (spill[id] or 0) + rest
						world[id] = (world[id] or 0) + 1
						state = nextState
					end
					local valid, code = s.grid.validate(state.grid, ctx)
					expect(valid, "valid after step " .. step .. " seed " .. seed .. ": " .. tostring(code))
					local held = s.owner.totals(state)
					for _, k in ids do
						expect(
							(held[k] or 0) == (shadow[k] or 0),
							"totals equal shadow for " .. k .. " seed " .. seed
						)
						expect(
							(held[k] or 0) + (spill[k] or 0) == (world[k] or 0),
							"grid + overflow conserved for " .. k
						)
						expect((shadow[k] or 0) >= 0, "no negative ledger")
					end
					local inv, report = s.owner.checkInvariant(state, shadow)
					expect(inv, "invariant holds, differences " .. #report)
				end
			end
			expect(
				refused > 10 and crafted > 10,
				"refusals and crafts were exercised: " .. refused .. "/" .. crafted
			)
		end,
	},
	{
		name = "inputs are never mutated by any operation",
		run = function(s)
			local state = s.owner.new(10, 6, realCtx(s))
			state = s.owner.add(state, "Wood", 12)
			state = s.owner.add(state, "OldSword", 1)
			local data = s.owner.serialize(state)
			local ing = { Wood = 3 }
			local out = { StoneAxe = 1 }
			local ingCopy = { Wood = 3 }
			local outCopy = { StoneAxe = 1 }
			s.owner.add(state, "Stone", 4)
			s.owner.addUpTo(state, "Stone", 4)
			s.owner.remove(state, "Wood", 4)
			s.owner.craft(state, ing, out)
			s.owner.canAcceptBasket(state, out, ing)
			s.owner.checkInvariant(state, { Wood = 12 })
			expect(deepEq(s.owner.serialize(state), data), "state unchanged")
			expect(deepEq(ing, ingCopy) and deepEq(out, outCopy), "ledger arguments unchanged")
		end,
	},
}

return cases
