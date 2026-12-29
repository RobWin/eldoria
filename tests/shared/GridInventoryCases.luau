--!strict
-- Tests for src/shared/Eldoria/GridInventory.luau (grid inventory core for issue #28).
type Case = { name: string, run: (any) -> () }

local defs: { [string]: { width: number, height: number, canRotate: boolean, maxStack: number } } = {
	sword = { width = 1, height = 3, canRotate = true, maxStack = 1 },
	potion = { width = 1, height = 1, canRotate = false, maxStack = 5 },
	tower = { width = 2, height = 3, canRotate = false, maxStack = 1 },
	gem = { width = 1, height = 2, canRotate = true, maxStack = 10 },
}

local counter = 0
local function makeCtx(): any
	counter = 0
	return {
		defs = function(itemId: string)
			return defs[itemId]
		end,
		newId = function(): string
			counter += 1
			return "split" .. counter
		end,
	}
end

local function entry(id: string, itemId: string, quantity: number, secured: boolean?): any
	return { instanceId = id, itemId = itemId, quantity = quantity, secured = secured == true }
end

local function okPlace(gi: any, grid: any, e: any, x: number, y: number, rotated: boolean, ctx: any): any
	local nextGrid, success, code = gi.place(grid, e, x, y, rotated, ctx)
	assert(success, "expected place success, got " .. tostring(code))
	return nextGrid
end

local function rejectedPlace(
	gi: any,
	grid: any,
	e: any,
	x: number,
	y: number,
	rotated: boolean,
	ctx: any,
	expected: string
)
	local nextGrid, success, code = gi.place(grid, e, x, y, rotated, ctx)
	assert(not success, "expected rejection")
	assert(code == expected, "code " .. tostring(code) .. " ~= " .. expected)
	assert(nextGrid == grid, "rejected action must return the same grid")
end

local function assertValid(gi: any, grid: any, ctx: any)
	local valid, code = gi.validate(grid, ctx)
	assert(valid, "grid invalid: " .. tostring(code))
end

-- Small deterministic PRNG (LCG) so the property tests are reproducible without math.random.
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

local itemIds = { "sword", "potion", "tower", "gem" }

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in value do
		out[k] = deepCopy(v)
	end
	return out
end

local function deepEq(a: any, b: any): boolean
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b or (a ~= a and b ~= b)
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

local function countsOf(gi: any, grid: any): { [string]: number }
	local out = {}
	for _, itemId in itemIds do
		out[itemId] = gi.totalQuantity(grid, itemId)
	end
	return out
end

local cases: { Case } = {
	{
		name = "grid place checks bounds, overlap and duplicates",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(4, 4)
			local g2 = okPlace(gi, g, entry("a", "sword", 1), 1, 1, false, ctx)
			assert(g.items.a == nil and g2.items.a ~= nil and g2.revision == 1, "immutable place")
			rejectedPlace(gi, g2, entry("b", "potion", 1), 1, 3, false, ctx, "blocked")
			rejectedPlace(gi, g2, entry("b", "potion", 1), 5, 1, false, ctx, "out-of-bounds")
			rejectedPlace(gi, g2, entry("b", "potion", 1), 0, 1, false, ctx, "out-of-bounds")
			rejectedPlace(gi, g2, entry("b", "sword", 1), 2, 3, false, ctx, "out-of-bounds")
			rejectedPlace(gi, g2, entry("b", "potion", 1), 1.5, 1, false, ctx, "bad-position")
			rejectedPlace(gi, g2, entry("a", "potion", 1), 3, 3, false, ctx, "duplicate-id")
			local g3 = okPlace(gi, g2, entry("b", "potion", 1), 2, 1, false, ctx)
			assert(gi.occupantAt(g3, 1, 3) == "a" and gi.occupantAt(g3, 2, 1) == "b", "occupant query")
			assert(gi.occupantAt(g3, 2, 2) == nil and gi.occupantAt(g3, 4, 4) == nil, "free cells")
			local cells = gi.occupiedCells(g3)
			assert(
				cells["1,1"] == "a" and cells["1,3"] == "a" and cells["2,1"] == "b" and cells["2,2"] == nil,
				"cells"
			)
			assertValid(gi, g3, ctx)
		end,
	},
	{
		name = "grid rejects bad quantity, unknown items and malformed entries",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(3, 3)
			rejectedPlace(gi, g, entry("a", "potion", 0), 1, 1, false, ctx, "bad-quantity")
			rejectedPlace(gi, g, entry("a", "potion", -2), 1, 1, false, ctx, "bad-quantity")
			rejectedPlace(gi, g, entry("a", "potion", 1.5), 1, 1, false, ctx, "bad-quantity")
			rejectedPlace(gi, g, entry("a", "potion", 6), 1, 1, false, ctx, "bad-quantity")
			rejectedPlace(gi, g, entry("a", "mystery", 1), 1, 1, false, ctx, "unknown-item")
			rejectedPlace(gi, g, entry("", "potion", 1), 1, 1, false, ctx, "bad-entry")
			rejectedPlace(
				gi,
				g,
				{ instanceId = "a", itemId = "potion", quantity = 1 },
				1,
				1,
				false,
				ctx,
				"bad-entry"
			)
			local _, ins, code = gi.insert(g, entry("a", "potion", 0), ctx)
			assert(ins == nil and code == "bad-quantity", "insert quantity")
			local _, ins2, code2 = gi.insert(g, entry("a", "mystery", 1), ctx)
			assert(ins2 == nil and code2 == "unknown-item", "insert unknown")
		end,
	},
	{
		name = "grid rotation swaps footprint and respects canRotate",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(3, 3)
			rejectedPlace(gi, g, entry("t", "tower", 1), 1, 1, true, ctx, "not-rotatable")
			rejectedPlace(gi, g, entry("s", "sword", 1), 2, 1, true, ctx, "out-of-bounds") -- 3 wide from x=2
			local g2 = okPlace(gi, g, entry("s", "sword", 1), 1, 1, true, ctx)
			assert(g2.items.s.w == 3 and g2.items.s.h == 1, "rotated sword is 3x1")
			assert(gi.occupantAt(g2, 3, 1) == "s" and gi.occupantAt(g2, 1, 2) == nil, "rotated cells")
			local g3, success = gi.rotate(g2, "s", ctx)
			assert(success and g3.items.s.rotated == false and g3.items.s.h == 3, "rotate back fits")
			local g4, ok2, code2 = gi.rotate(g, "none", ctx)
			assert(not ok2 and code2 == "unknown-instance" and g4 == g, "unknown instance")
		end,
	},
	{
		name = "grid rotate in place fails when blocked and for fixed items",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(4, 4)
			g = okPlace(gi, g, entry("s", "sword", 1), 1, 1, false, ctx)
			g = okPlace(gi, g, entry("p", "potion", 1), 2, 1, false, ctx)
			local g2, success, code = gi.rotate(g, "s", ctx)
			assert(not success and code == "blocked" and g2 == g, "blocked rotation")
			g = okPlace(gi, g, entry("t", "tower", 1), 3, 2, false, ctx)
			local g3, ok3, code3 = gi.rotate(g, "t", ctx)
			assert(not ok3 and code3 == "not-rotatable" and g3 == g, "fixed item")
			local g4, ok4, code4 = gi.move(g, "s", 1, 1, true, ctx)
			assert(not ok4 and code4 == "blocked" and g4 == g, "move+rotate blocked")
		end,
	},
	{
		name = "grid move validates target and ignores own cells",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(4, 4)
			g = okPlace(gi, g, entry("s", "sword", 1), 1, 1, false, ctx)
			g = okPlace(gi, g, entry("p", "potion", 1), 3, 1, false, ctx)
			local g2, success = gi.move(g, "s", 1, 2, nil, ctx) -- overlaps its old cells
			assert(success and g2.items.s.y == 2, "move into own cells")
			local g3, ok3, code3 = gi.move(g, "s", 3, 1, nil, ctx)
			assert(not ok3 and code3 == "blocked" and g3 == g, "blocked move")
			local _, ok4, code4 = gi.move(g, "s", 1, 3, nil, ctx)
			assert(not ok4 and code4 == "out-of-bounds", "bounds move")
			local _, ok5, code5 = gi.move(g, "zz", 1, 1, nil, ctx)
			assert(not ok5 and code5 == "unknown-instance", "unknown move")
			assertValid(gi, g2, ctx)
		end,
	},
	{
		name = "grid autoPlace is first-fit top-left, tries rotation and is deterministic",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(3, 3)
			g = okPlace(gi, g, entry("t", "tower", 1), 1, 1, false, ctx) -- columns 1-2, rows 1-3
			local a, success = gi.autoPlace(g, entry("s", "sword", 1), ctx)
			assert(
				success and a.items.s.x == 3 and a.items.s.y == 1 and not a.items.s.rotated,
				"sword in column 3"
			)
			local b = gi.new(3, 2)
			local b2, ok2 = gi.autoPlace(b, entry("s", "sword", 1), ctx)
			assert(ok2 and b2.items.s.rotated and b2.items.s.x == 1 and b2.items.s.y == 1, "needs rotation")
			local c, okc = gi.autoPlace(gi.new(2, 3), entry("t", "tower", 1), ctx)
			assert(okc and c.items.t.rotated == false, "tower stays unrotated when it fits")
			local nf, okNf, codeNf, unplaced = gi.autoPlace(gi.new(2, 2), entry("t", "tower", 1), ctx)
			assert(
				not okNf and codeNf == "overflow" and unplaced ~= nil and unplaced.quantity == 1,
				"overflow entry"
			)
			assert(next(nf.items) == nil, "overflow leaves grid empty")
			-- determinism: identical inputs give identical placements
			local r1, r2 = gi.new(5, 5), gi.new(5, 5)
			for i, itemId in itemIds do
				r1 = gi.autoPlace(r1, entry("i" .. i, itemId, 1), ctx)
				r2 = gi.autoPlace(r2, entry("i" .. i, itemId, 1), ctx)
			end
			for id, p in r1.items do
				local q = r2.items[id]
				assert(q ~= nil and q.x == p.x and q.y == p.y and q.rotated == p.rotated, "deterministic")
			end
		end,
	},
	{
		name = "grid merge fills up to maxStack and conserves quantity",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(4, 4)
			g = okPlace(gi, g, entry("a", "potion", 4), 1, 1, false, ctx)
			g = okPlace(gi, g, entry("b", "potion", 3), 2, 1, false, ctx)
			g = okPlace(gi, g, entry("c", "gem", 2), 3, 1, false, ctx)
			g = okPlace(gi, g, entry("d", "potion", 2, true), 4, 1, false, ctx)
			local g2, success = gi.merge(g, "b", "a", ctx)
			assert(
				success and g2.items.a.entry.quantity == 5 and g2.items.b.entry.quantity == 2,
				"partial merge"
			)
			assert(gi.totalQuantity(g2, "potion") == gi.totalQuantity(g, "potion"), "conserved")
			local g3, ok3, code3 = gi.merge(g2, "b", "a", ctx)
			assert(not ok3 and code3 == "full-stack" and g3 == g2, "full target")
			local g4, ok4 = gi.merge(g, "a", "b", ctx)
			assert(ok4 and g4.items.a.entry.quantity == 2 and g4.items.b.entry.quantity == 5, "a into b")
		end,
	},
	{
		name = "grid merge rejects mismatched stacks",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(4, 4)
			g = okPlace(gi, g, entry("a", "potion", 2), 1, 1, false, ctx)
			g = okPlace(gi, g, entry("c", "gem", 2), 2, 1, false, ctx)
			g = okPlace(gi, g, entry("d", "potion", 1, true), 3, 1, false, ctx)
			local _, ok1, code1 = gi.merge(g, "a", "c", ctx)
			assert(not ok1 and code1 == "item-mismatch", "item mismatch")
			local _, ok2, code2 = gi.merge(g, "a", "d", ctx)
			assert(not ok2 and code2 == "secured-mismatch", "secured mismatch")
			local _, ok3, code3 = gi.merge(g, "a", "a", ctx)
			assert(not ok3 and code3 == "same-instance", "same instance")
			local _, ok4, code4 = gi.merge(g, "a", "x", ctx)
			assert(not ok4 and code4 == "unknown-instance", "unknown")
		end,
	},
	{
		name = "grid merge removes an emptied source",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(4, 4)
			g = okPlace(gi, g, entry("a", "potion", 2), 1, 1, false, ctx)
			g = okPlace(gi, g, entry("b", "potion", 2), 2, 1, false, ctx)
			local g2, success = gi.merge(g, "b", "a", ctx)
			assert(success and g2.items.b == nil and g2.items.a.entry.quantity == 4, "full absorb")
			assertValid(gi, g2, ctx)
		end,
	},
	{
		name = "grid split creates a new stack with injected id and conserves quantity",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(3, 3)
			g = okPlace(gi, g, entry("a", "potion", 5), 1, 1, false, ctx)
			local g2, success, code, newId = gi.split(g, "a", 2, ctx)
			assert(
				success and newId == "split1" and g2.items.a.entry.quantity == 3,
				"split ok " .. tostring(code)
			)
			assert(
				g2.items.split1.entry.quantity == 2 and g2.items.split1.entry.itemId == "potion",
				"new stack"
			)
			assert(gi.totalQuantity(g2) == 5, "conserved")
			assert(g.items.a.entry.quantity == 5, "original untouched")
			for _, amount in { 0, 3, -1, 1.5 } do
				local g3, ok3, code3 = gi.split(g2, "a", amount, ctx)
				assert(not ok3 and code3 == "bad-amount" and g3 == g2, "bad amount " .. tostring(amount))
			end
			local full = gi.new(1, 1)
			full = okPlace(gi, full, entry("a", "potion", 5), 1, 1, false, ctx)
			local g4, ok4, code4 = gi.split(full, "a", 2, ctx)
			assert(not ok4 and code4 == "no-space" and g4 == full, "no space")
			local noId = { defs = ctx.defs }
			local _, ok5, code5 = gi.split(g, "a", 2, noId)
			assert(not ok5 and code5 == "no-id-source", "needs id source")
			local dup = {
				defs = ctx.defs,
				newId = function()
					return "a"
				end,
			}
			local _, ok6, code6 = gi.split(g, "a", 2, dup)
			assert(not ok6 and code6 == "duplicate-id", "duplicate split id")
		end,
	},
	{
		name = "grid insert tops up stacks, splits over maxStack and returns overflow",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(2, 2)
			g = okPlace(gi, g, entry("a", "potion", 3), 1, 1, false, ctx)
			local g2, unplaced, code = gi.insert(g, entry("n", "potion", 14), ctx)
			assert(code == nil, "no error")
			-- a:3 -> 5 (+2), then 12 left: three free cells hold 5, 5, 2
			assert(unplaced == nil, "all placed")
			assert(gi.totalQuantity(g2, "potion") == 17, "quantity conserved")
			assertValid(gi, g2, ctx)
			local g3, rest = gi.insert(g2, entry("m", "potion", 4), ctx)
			assert(rest ~= nil and rest.quantity == 1 and rest.instanceId == "m", "one potion left over")
			assert(gi.totalQuantity(g3, "potion") + rest.quantity == 21, "placed + overflow")
			local tiny = gi.new(1, 1)
			local t2, over = gi.insert(tiny, entry("s", "sword", 1), ctx)
			assert(
				over ~= nil and over.quantity == 1 and over.instanceId == "s" and t2 == tiny,
				"returns, not drops"
			)
			local _, _, dupCode = gi.insert(g, entry("a", "potion", 1), ctx)
			assert(dupCode == "duplicate-id", "duplicate id on insert")
		end,
	},
	{
		name = "grid insert does not merge secured with unsecured stacks",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(3, 1)
			g = okPlace(gi, g, entry("a", "potion", 2, true), 1, 1, false, ctx)
			local g2, over = gi.insert(g, entry("n", "potion", 2, false), ctx)
			assert(
				over == nil and g2.items.a.entry.quantity == 2 and g2.items.n.entry.quantity == 2,
				"kept apart"
			)
		end,
	},
	{
		name = "grid validate detects corruption",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(3, 3)
			g = okPlace(gi, g, entry("a", "sword", 1), 1, 1, false, ctx)
			g = okPlace(gi, g, entry("b", "potion", 3), 2, 1, false, ctx)
			assertValid(gi, g, ctx)
			local function corrupt(mutate: (any) -> ()): string?
				local bad = { width = g.width, height = g.height, items = {}, revision = 0 }
				for id, p in g.items do
					bad.items[id] = {
						entry = table.clone(p.entry),
						x = p.x,
						y = p.y,
						rotated = p.rotated,
						w = p.w,
						h = p.h,
					}
				end
				mutate(bad)
				local valid, code = gi.validate(bad, ctx)
				assert(not valid, "corruption must be detected")
				return code
			end
			assert(corrupt(function(b)
				b.items.b.x = 1
			end) == "blocked", "overlap")
			assert(corrupt(function(b)
				b.items.b.x = 4
			end) == "out-of-bounds", "bounds")
			assert(corrupt(function(b)
				b.items.b.entry.quantity = 9
			end) == "bad-quantity", "over stack")
			assert(corrupt(function(b)
				b.items.b.entry.instanceId = "zzz"
			end) == "duplicate-id", "id mismatch")
			assert(corrupt(function(b)
				b.items.a.w = 3
			end) == "bad-entry", "footprint")
			assert(corrupt(function(b)
				b.items.a.entry.itemId = "mystery"
			end) == "unknown-item", "unknown def")
		end,
	},
	{
		name = "grid remove returns the entry",
		run = function(gi)
			local ctx = makeCtx()
			local g = okPlace(gi, gi.new(2, 2), entry("a", "potion", 2), 1, 1, false, ctx)
			local g2, success, _, removed = gi.remove(g, "a")
			assert(success and removed ~= nil and removed.quantity == 2 and g2.items.a == nil, "removed")
			local g3, ok3, code3 = gi.remove(g2, "a")
			assert(not ok3 and code3 == "unknown-instance" and g3 == g2, "unknown remove")
		end,
	},
	{
		name = "grid random operation sequences keep invariants and conserve quantity",
		run = function(gi)
			local seeds =
				{ 1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144, 233, 377, 610, 987, 1597, 2584, 4181, 6765, 10946 }
			local sequences = 0
			for _, seed in seeds do
				for run = 1, 10 do
					sequences += 1
					local rng = newRng(seed * 1000 + run)
					local ctx = makeCtx()
					local g = gi.new(rng(4) + 2, rng(4) + 2)
					local inserted, overflow, removed = 0, 0, 0
					local nextId = 0
					for _ = 1, 25 do
						local ids = {}
						for id in g.items do
							table.insert(ids, id)
						end
						table.sort(ids)
						local pick = if #ids > 0 then ids[rng(#ids)] else "none"
						local op = rng(7)
						if op <= 2 then
							nextId += 1
							local itemId = itemIds[rng(#itemIds)]
							local quantity = rng(12)
							local e = entry("e" .. nextId, itemId, quantity, rng(4) == 1)
							local g2, rest, code = gi.insert(g, e, ctx)
							if code == nil then
								g = g2
								inserted += quantity
								overflow += if rest then rest.quantity else 0
							end
						elseif op == 3 then
							g = gi.move(g, pick, rng(g.width), rng(g.height), nil, ctx)
						elseif op == 4 then
							g = gi.rotate(g, pick, ctx)
						elseif op == 5 then
							local other = if #ids > 0 then ids[rng(#ids)] else "none"
							g = gi.merge(g, pick, other, ctx)
						elseif op == 6 then
							local p = g.items[pick]
							if p ~= nil then
								g = gi.split(g, pick, rng(p.entry.quantity), ctx)
							end
						else
							local g2, success, _, gone = gi.remove(g, pick)
							if success and gone ~= nil then
								g = g2
								removed += gone.quantity
							end
						end
						assertValid(gi, g, ctx)
						assert(
							gi.totalQuantity(g) + overflow + removed == inserted,
							"quantity not conserved: seed " .. seed .. " run " .. run
						)
					end
				end
			end
			assert(sequences == 200, "ran 200 sequences")
		end,
	},
	{
		name = "grid removeQuantity order: smallest stack first, ties highest id, secured kept",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(5, 5)
			g = okPlace(gi, g, entry("p1", "potion", 3), 1, 1, false, ctx)
			g = okPlace(gi, g, entry("p2", "potion", 1), 2, 1, false, ctx)
			g = okPlace(gi, g, entry("p3", "potion", 1), 3, 1, false, ctx)
			g = okPlace(gi, g, entry("p4", "potion", 5), 4, 1, false, ctx)
			g = okPlace(gi, g, entry("p5", "potion", 2, true), 5, 1, false, ctx)
			local before = deepCopy(g)
			local a, removedA, codeA = gi.removeQuantity(g, "potion", 1)
			assert(removedA == 1 and codeA == nil, "removed 1")
			assert(a.items.p3 == nil and a.items.p2 ~= nil, "tie: highest id p3 goes first")
			local b, removedB = gi.removeQuantity(g, "potion", 2)
			assert(removedB == 2 and b.items.p3 == nil and b.items.p2 == nil, "both singles gone")
			assert(b.items.p1.entry.quantity == 3, "p1 untouched")
			local c, removedC = gi.removeQuantity(g, "potion", 3)
			assert(removedC == 3 and c.items.p1.entry.quantity == 2, "then the next smallest p1 is reduced")
			assert(c.items.p1.entry.instanceId == "p1", "partially reduced stack keeps its id")
			local d, removedD, codeD = gi.removeQuantity(g, "potion", 100)
			assert(removedD == 10 and codeD == "insufficient", "all unsecured removed, shortfall reported")
			assert(d.items.p5 ~= nil and d.items.p5.entry.quantity == 2, "secured stack is never removed")
			assert(gi.totalQuantity(d, "potion") == 2, "only secured left")
			local e, removedE, codeE = gi.removeQuantity(d, "potion", 1)
			assert(
				removedE == 0 and codeE == "insufficient" and e == d,
				"nothing removable returns same grid"
			)
			local _, zero, codeZ = gi.removeQuantity(g, "potion", 0)
			assert(zero == 0 and codeZ == "bad-amount", "bad amount")
			local _, frac, codeF = gi.removeQuantity(g, "potion", 1.5)
			assert(frac == 0 and codeF == "bad-amount", "fractional amount")
			assert(deepEq(g, before), "source grid never mutated")
			local again = gi.removeQuantity(g, "potion", 3)
			assert(deepEq(gi.serialize(again), gi.serialize(c)), "deterministic")
			assertValid(gi, d, ctx)
		end,
	},
	{
		name = "grid random ops conserve per-item counts, stay immutable and round-trip serialize",
		run = function(gi)
			local steps = 0
			for seed = 1, 30 do
				local rng = newRng(seed * 7919)
				local ctx = makeCtx()
				local g = gi.new(rng(5) + 2, rng(5) + 2)
				local nextId = 0
				for _ = 1, 30 do
					local ids = {}
					for id in g.items do
						table.insert(ids, id)
					end
					table.sort(ids)
					local pick = if #ids > 0 then ids[rng(#ids)] else "none"
					local other = if #ids > 0 then ids[rng(#ids)] else "none"
					local op = rng(7)
					local snapshot = deepCopy(g)
					local counts = countsOf(gi, g)
					local g2 = g
					local allowedDelta: { [string]: number } = {}
					if op == 1 then
						nextId += 1
						local itemId = itemIds[rng(#itemIds)]
						local q = rng(9)
						local rest
						g2, rest = gi.insert(g, entry("n" .. nextId, itemId, q, rng(3) == 1), ctx)
						allowedDelta[itemId] = q - (if rest then rest.quantity else 0)
					elseif op == 2 then
						g2 = gi.move(g, pick, rng(g.width), rng(g.height), nil, ctx)
					elseif op == 3 then
						g2 = gi.rotate(g, pick, ctx)
					elseif op == 4 then
						g2 = gi.merge(g, pick, other, ctx)
					elseif op == 5 then
						local p = g.items[pick]
						if p ~= nil then
							g2 = gi.split(g, pick, rng(p.entry.quantity), ctx)
						end
					elseif op == 6 then
						local itemId = itemIds[rng(#itemIds)]
						local want = rng(6)
						local removed
						g2, removed = gi.removeQuantity(g, itemId, want)
						allowedDelta[itemId] = -removed
					else
						g2 = gi.remove(g, pick)
						local p = g.items[pick]
						if p ~= nil and g2 ~= g then
							allowedDelta[p.entry.itemId] = -p.entry.quantity
						end
					end
					assert(deepEq(g, snapshot), "operation mutated its input grid (op " .. op .. ")")
					local after = countsOf(gi, g2)
					for _, itemId in itemIds do
						local expected = (counts[itemId] or 0) + (allowedDelta[itemId] or 0)
						assert(
							(after[itemId] or 0) == expected,
							"count of " .. itemId .. " off after op " .. op .. " seed " .. seed
						)
					end
					assertValid(gi, g2, ctx)
					local data = gi.serialize(g2)
					local dataCopy = deepCopy(data)
					local back, code = gi.deserialize(data, ctx)
					assert(back ~= nil, "round trip failed: " .. tostring(code))
					assert(deepEq(data, dataCopy), "deserialize mutated its input")
					assert(deepEq(gi.serialize(back), data), "round trip differs")
					for id, p in g2.items do
						local q = back.items[id]
						assert(q ~= nil and q.entry.instanceId == id, "instance id preserved")
						assert(q.entry.secured == p.entry.secured, "secured preserved")
						assert(q.x == p.x and q.y == p.y and q.rotated == p.rotated, "placement preserved")
					end
					g = g2
					steps += 1
				end
			end
			assert(steps == 900, "ran 900 steps")
		end,
	},
	{
		name = "grid simulate agrees with actually applying removal then insertion",
		run = function(gi)
			local fitsCount, noFitCount = 0, 0
			for seed = 1, 60 do
				local rng = newRng(seed * 104729)
				local ctx = makeCtx()
				local g = gi.new(rng(4) + 5, rng(4) + 5)
				for i = 1, 8 do
					local itemId = itemIds[rng(#itemIds)]
					g = gi.insert(g, entry("e" .. i, itemId, rng(7), rng(4) == 1), ctx)
				end
				local basket, removing = {}, {}
				for _, itemId in itemIds do
					if rng(2) == 1 then
						basket[itemId] = rng(3)
					end
					if rng(3) == 1 then
						removing[itemId] = rng(8)
					end
				end
				if next(basket) == nil then
					basket.potion = 1
				end
				local frozen = deepCopy(g)
				local fits, report = gi.simulate(g, basket, removing, ctx)
				assert(deepEq(g, frozen), "simulate must not mutate the grid")
				local manual = g
				local short = false
				local removeIds = {}
				for itemId in removing do
					table.insert(removeIds, itemId)
				end
				table.sort(removeIds)
				for _, itemId in removeIds do
					local m, removed = gi.removeQuantity(manual, itemId, removing[itemId])
					manual = m
					short = short or removed < removing[itemId]
				end
				local order = {}
				for itemId in basket do
					table.insert(order, itemId)
				end
				table.sort(order, function(a, b)
					local da, db = defs[a], defs[b]
					local aa, ab = da.width * da.height, db.width * db.height
					if aa ~= ab then
						return aa > ab
					end
					return a < b
				end)
				local leftover = 0
				for _, itemId in order do
					local rest
					manual, rest =
						gi.insert(manual, entry("m_" .. itemId, itemId, basket[itemId], false), ctx)
					leftover += if rest then rest.quantity else 0
				end
				assert(fits == (leftover == 0 and not short), "simulate verdict differs from application")
				assert(report.fits == fits, "report agrees with verdict")
				for _, itemId in itemIds do
					assert(
						gi.totalQuantity(manual, itemId) == gi.totalQuantity(report.grid, itemId),
						"simulated totals differ for " .. itemId
					)
				end
				local function placements(grid: any): { string }
					local list = {}
					for _, p in grid.items do
						table.insert(
							list,
							p.entry.itemId
								.. "@"
								.. p.x
								.. ","
								.. p.y
								.. (if p.rotated then "r" else "")
								.. "x"
								.. p.entry.quantity
						)
					end
					table.sort(list)
					return list
				end
				assert(deepEq(placements(manual), placements(report.grid)), "placements differ")
				if fits then
					fitsCount += 1
				else
					noFitCount += 1
				end
			end
			assert(
				fitsCount > 5 and noFitCount > 5,
				"seeds cover both fit and no-fit: " .. fitsCount .. "/" .. noFitCount
			)
		end,
	},
	{
		name = "grid removeQuantity with an optional worse comparator: ranked first, then the old order; simulate agrees",
		run = function(gi)
			local ctx = makeCtx()
			local function ranked(id: string, quantity: number, score: number?, secured: boolean?): any
				local e = entry(id, "potion", quantity, secured)
				e.score = score
				return e
			end
			local g = gi.new(8, 1)
			local layout = {
				ranked("a1", 1, 5),
				ranked("a2", 1, 1),
				ranked("a3", 1, 9),
				ranked("a4", 2, 1),
				ranked("a5", 1, 1),
				ranked("a6", 1, nil),
				ranked("a7", 1, nil),
				ranked("a8", 1, 0, true),
			}
			for i, e in layout do
				g = okPlace(gi, g, e, i, 1, false, ctx)
			end
			local function worse(a: any, b: any): boolean
				return (a.score or 0) < (b.score or 0)
			end
			local function taken(grid: any, count: number, cmp: any): { string }
				local after = gi.removeQuantity(grid, "potion", count, cmp)
				local gone = {}
				for _, e in layout do
					if after.items[e.instanceId] == nil then
						table.insert(gone, e.instanceId)
					end
				end
				return gone
			end
			-- No comparator: identical to the plain order (smallest stack, highest id; secured kept).
			assert(
				deepEq(gi.removeQuantity(g, "potion", 3), gi.removeQuantity(g, "potion", 3, nil)),
				"nil is plain"
			)
			assert(table.concat(taken(g, 3, nil), ",") == "a5,a6,a7", "plain order a7, a6, a5")
			-- Units without a score (a6, a7) rank like score 0: first, the higher id first among equals.
			assert(table.concat(taken(g, 2, worse), ",") == "a6,a7", "worst first, ties highest id")
			assert(table.concat(taken(g, 4, worse), ",") == "a2,a5,a6,a7", "then the score 1 units by id")
			assert(
				table.concat(taken(g, 6, worse), ",") == "a2,a4,a5,a6,a7",
				"equal score: smaller stack first"
			)
			local after = gi.removeQuantity(g, "potion", 2, worse)
			assert(after.items.a8 ~= nil, "secured never removed")
			assert(
				after.items.a3.entry.score == 9 and after.items.a1.entry.score == 5,
				"survivors keep id and fields"
			)
			assert(g.items.a6 ~= nil, "input untouched")
			-- A partial take reduces the ranked stack and keeps its id.
			local part = gi.removeQuantity(g, "potion", 5, worse)
			assert(part.items.a4 ~= nil and part.items.a4.entry.quantity == 1, "a4 is reduced by one")
			-- simulate (empty basket) removes exactly the same units as removeQuantity.
			for _, cmp in { false, true } do
				local simCtx = makeCtx()
				if cmp then
					simCtx.worse = worse
				end
				local _, report = gi.simulate(g, {}, { potion = 4 }, simCtx)
				local manual = gi.removeQuantity(g, "potion", 4, if cmp then worse else nil)
				assert(
					deepEq(report.grid.items, manual.items),
					"simulate matches removal, ranked=" .. tostring(cmp)
				)
			end
			local _, withReport = gi.simulate(g, {}, { potion = 1 }, { defs = ctx.defs, worse = worse })
			assert(withReport.grid.items.a7 == nil and withReport.grid.items.a6 ~= nil, "simulate frees a7")
		end,
	},
	{
		name = "grid simulate removal can make room and reports overflow",
		run = function(gi)
			local ctx = makeCtx()
			local small = gi.new(2, 3)
			small = okPlace(gi, small, entry("t", "tower", 1), 1, 1, false, ctx)
			local fitsNow, rNow = gi.simulate(small, { tower = 1 }, nil, ctx)
			assert(not fitsNow and rNow.overflow.tower == 1, "full grid reports overflow")
			local fitsAfter = gi.simulate(small, { tower = 1 }, { tower = 1 }, ctx)
			assert(fitsAfter, "removing the tower makes room")
			local fitsShort, rShort = gi.simulate(small, { potion = 1 }, { gem = 1 }, ctx)
			assert(not fitsShort and rShort.notRemoved.gem == 1, "unsatisfied removal is reported")
			local okBad, rBad = gi.simulate(small, { potion = -1 }, nil, ctx)
			assert(not okBad and rBad.error == "bad-quantity", "bad ledger")
			assert(gi.totalQuantity(small) == 1 and small.items.t ~= nil, "inputs untouched")
		end,
	},
	{
		name = "grid serialize round trip keeps ids, secured, rotation and revision",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(5, 5)
			g = okPlace(gi, g, entry("zeta", "sword", 1), 1, 1, true, ctx)
			g = okPlace(gi, g, entry("alpha", "potion", 4, true), 4, 1, false, ctx)
			g = okPlace(gi, g, entry("mid", "gem", 7, false), 5, 3, false, ctx)
			local data = gi.serialize(g)
			assert(data.version == 1 and #data.items == 3, "versioned array")
			assert(data.items[1].instanceId == "alpha" and data.items[3].instanceId == "zeta", "sorted ids")
			local back, code = gi.deserialize(data, ctx)
			assert(back ~= nil, tostring(code))
			assert(back.revision == g.revision and back.width == 5 and back.height == 5, "header")
			assert(back.items.alpha.entry.secured == true, "secured stays true")
			assert(back.items.mid.entry.secured == false, "unsecured stays false")
			assert(back.items.zeta.rotated and back.items.zeta.w == 3 and back.items.zeta.h == 1, "rotation")
			assert(back.items.alpha ~= g.items.alpha, "deserialize builds new tables")
			assert(deepEq(gi.serialize(back), data), "second serialize identical")
		end,
	},
	{
		name = "grid deserialize rejects bad input without crashing or mutating",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(4, 4)
			g = okPlace(gi, g, entry("a", "sword", 1), 1, 1, false, ctx)
			g = okPlace(gi, g, entry("b", "potion", 3), 3, 1, false, ctx)
			local good = gi.serialize(g)
			local function reject(label: string, mutate: (any) -> any)
				local data = mutate(deepCopy(good))
				local frozen = deepCopy(data)
				local result, code = gi.deserialize(data, ctx)
				assert(result == nil and type(code) == "string", "must reject: " .. label)
				assert(deepEq(data, frozen), "mutated input: " .. label)
			end
			local junk: { any } = { false, 5, "grid", true }
			for _, value in junk do
				local result, code = gi.deserialize(value, ctx)
				assert(result == nil and code == "bad-data", "non-table " .. tostring(value))
			end
			local nilResult, nilCode = gi.deserialize(nil, ctx)
			assert(nilResult == nil and nilCode == "bad-data", "nil input")
			reject("wrong version", function(d)
				d.version = 2
				return d
			end)
			reject("missing version", function(d)
				d.version = nil
				return d
			end)
			reject("items not array", function(d)
				d.items = { first = d.items[1] }
				return d
			end)
			reject("items is a string", function(d)
				d.items = "x"
				return d
			end)
			reject("item not a table", function(d)
				d.items[1] = 5
				return d
			end)
			reject("string key mixed into items", function(d)
				d.items.extra = d.items[1]
				return d
			end)
			reject("hole in items", function(d)
				d.items[4] = d.items[1]
				return d
			end)
			reject("negative x", function(d)
				d.items[1].x = -1
				return d
			end)
			reject("zero y", function(d)
				d.items[1].y = 0
				return d
			end)
			reject("float x", function(d)
				d.items[1].x = 1.5
				return d
			end)
			reject("huge x", function(d)
				d.items[1].x = 1e9
				return d
			end)
			reject("infinite y", function(d)
				d.items[1].y = math.huge
				return d
			end)
			reject("nan x", function(d)
				d.items[1].x = 0 / 0
				return d
			end)
			reject("unknown top-level key", function(d)
				d.extra = true
				return d
			end)
			reject("unknown item key", function(d)
				d.items[1].w = 1
				return d
			end)
			reject("overlap", function(d)
				d.items[2].x = 1
				return d
			end)
			reject("out of bounds", function(d)
				d.items[1].y = 3
				return d
			end)
			reject("unknown item", function(d)
				d.items[1].itemId = "mystery"
				return d
			end)
			reject("non-string itemId", function(d)
				d.items[1].itemId = 7
				return d
			end)
			reject("duplicate id", function(d)
				d.items[2].instanceId = d.items[1].instanceId
				return d
			end)
			reject("quantity over stack", function(d)
				d.items[2].quantity = 99
				return d
			end)
			reject("fractional quantity", function(d)
				d.items[2].quantity = 1.5
				return d
			end)
			reject("secured not boolean", function(d)
				d.items[2].secured = "yes"
				return d
			end)
			reject("bad rotation value", function(d)
				d.items[1].rotation = 2
				return d
			end)
			reject("rotating a fixed item", function(d)
				d.items[2].rotation = 1
				return d
			end)
			reject("zero width", function(d)
				d.width = 0
				return d
			end)
			reject("huge width", function(d)
				d.width = 1e9
				return d
			end)
			reject("float height", function(d)
				d.height = 2.5
				return d
			end)
			reject("negative revision", function(d)
				d.revision = -1
				return d
			end)
			local back = gi.deserialize(good, ctx)
			assert(back ~= nil, "unmodified data still loads")
		end,
	},
	{
		name = "grid rebuild is deterministic, places large footprints first and reports overflow",
		run = function(gi)
			local ctx = makeCtx()
			ctx.width, ctx.height = 4, 4
			local ledger: { [string]: number } = { potion = 7, tower = 2, sword = 1, gem = 3 }
			local frozen = deepCopy(ledger)
			local g, overflow, code = gi.rebuild(ledger, ctx)
			assert(g ~= nil and code == nil, "rebuilt " .. tostring(code))
			assert(deepEq(ledger, frozen), "ledger untouched")
			assertValid(gi, g, ctx)
			local t1, t2 = g.items.split1, g.items.split2
			assert(t1.entry.itemId == "tower" and t1.x == 1 and t1.y == 1, "tower 1 first")
			assert(t2.entry.itemId == "tower" and t2.x == 3 and t2.y == 1, "tower 2 second")
			local sword = g.items.split3
			assert(sword.entry.itemId == "sword" and sword.rotated and sword.x == 1 and sword.y == 4, "sword")
			for itemId, count in ledger do
				assert(
					gi.totalQuantity(g, itemId) + (overflow[itemId] or 0) == count,
					"placed + overflow = ledger for " .. itemId
				)
			end
			assert(overflow.gem == 3 and overflow.tower == nil and overflow.sword == nil, "gems do not fit")
			for _, p in g.items do
				assert(p.entry.secured == false, "ledger rebuild creates unsecured stacks only")
			end
			local ctx2 = makeCtx()
			ctx2.width, ctx2.height = 4, 4
			local g2 = gi.rebuild(ledger, ctx2)
			assert(g2 ~= nil and deepEq(gi.serialize(g2), gi.serialize(g)), "same input, same grid")
			local ctx3 = makeCtx()
			ctx3.width, ctx3.height = 1, 1
			local g3, over3 = gi.rebuild({ tower = 1, mystery = 4 }, ctx3)
			assert(g3 ~= nil and next(g3.items) == nil, "nothing fits a 1x1 grid")
			assert(over3.tower == 1 and over3.mystery == 4, "unknown and unplaceable go to overflow")
			local noId = gi.rebuild({ potion = 1 }, { defs = ctx.defs, width = 2, height = 2 })
			assert(noId == nil, "newId is required")
			local _, _, badCode = gi.rebuild({ potion = -1 }, ctx3)
			assert(badCode == "bad-quantity", "bad count")
			local _, _, sizeCode = gi.rebuild({ potion = 1 }, makeCtx())
			assert(sizeCode == "bad-size", "size required")
		end,
	},
	{
		name = "grid identity: which operations keep, create or retire instance ids",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(4, 4)
			g = okPlace(gi, g, entry("a", "potion", 4), 1, 1, false, ctx)
			g = okPlace(gi, g, entry("b", "potion", 3), 2, 1, false, ctx)
			local moved = gi.move(g, "a", 1, 3, nil, ctx)
			assert(moved.items.a ~= nil and moved.items.b ~= nil, "move keeps ids")
			local merged = gi.merge(g, "b", "a", ctx)
			assert(
				merged.items.a ~= nil and merged.items.b ~= nil,
				"merge keeps both ids while a remainder exists"
			)
			local split, _, _, newId = gi.split(g, "a", 1, ctx)
			assert(
				newId == "split1" and split.items.a ~= nil and split.items.split1 ~= nil,
				"split creates one id"
			)
			local removedGrid = gi.removeQuantity(g, "potion", 3)
			assert(
				removedGrid.items.b == nil and removedGrid.items.a ~= nil,
				"emptied stack retires its id only"
			)
		end,
	},
	{
		name = "extras are part of stack identity: merge refused, top-up skips marked stacks, move/split keep extras",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(8, 4)
			local a: any = entry("a", "potion", 2)
			a.mark = { tier = 1 }
			local b: any = entry("b", "potion", 2)
			b.mark = { tier = 2 }
			local plain = entry("c", "potion", 2)
			g = okPlace(gi, g, a, 1, 1, false, ctx)
			g = okPlace(gi, g, b, 2, 1, false, ctx)
			g = okPlace(gi, g, plain, 3, 1, false, ctx)
			local g2, ok, code = gi.merge(g, "a", "b", ctx)
			assert(not ok and code == "extra-mismatch" and g2 == g, "different extras: " .. tostring(code))
			local _, ok2, code2 = gi.merge(g, "c", "a", ctx)
			assert(not ok2 and code2 == "extra-mismatch", "plain into marked refused")
			local _, ok3, code3 = gi.merge(g, "a", "c", ctx)
			assert(not ok3 and code3 == "extra-mismatch", "marked into plain refused (both directions)")
			-- equal extras (deep-equal, distinct tables) merge
			local twin: any = entry("t", "potion", 1)
			twin.mark = { tier = 1 }
			local g3 = okPlace(gi, g, twin, 4, 1, false, ctx)
			local g4, ok4 = gi.merge(g3, "t", "a", ctx)
			assert(ok4 and g4.items.a.entry.quantity == 3 and g4.items.t == nil, "equal extras merge")
			-- top-up skips the marked stacks: only the plain stack grows (2 -> 5), the rest is new
			local g5, rest = gi.insert(g, entry("n", "potion", 4), ctx)
			assert(rest == nil, "inserted")
			assert(g5.items.a.entry.quantity == 2 and g5.items.b.entry.quantity == 2, "marked untouched")
			assert(g5.items.c.entry.quantity == 5, "plain topped up")
			assert(gi.totalQuantity(g5, "potion") == 10, "conserved")
			-- a marked insert tops up only an equal-marked stack
			local m: any = entry("m", "potion", 2)
			m.mark = { tier = 2 }
			local g6 = gi.insert(g, m, ctx)
			assert(g6.items.b.entry.quantity == 4 and g6.items.a.entry.quantity == 2, "equal-marked top-up")
			-- move keeps and deep-copies extras; split copies into both halves
			local g7, okMove = gi.move(g, "a", 1, 3, nil, ctx)
			assert(okMove and g7.items.a.entry.mark.tier == 1, "move keeps extras")
			assert(g7.items.a.entry.mark ~= g.items.a.entry.mark, "move deep-copies extras")
			local g8, okSplit, _, newId = gi.split(g, "a", 1, ctx)
			assert(
				okSplit and g8.items.a.entry.mark.tier == 1 and g8.items[newId].entry.mark.tier == 1,
				"split"
			)
			assert(g8.items[newId].entry.mark ~= g8.items.a.entry.mark, "split halves do not share tables")
		end,
	},
	{
		name = "extras are validated at insert, place, cloneEntry paths and serialize with a clear code",
		run = function(gi)
			local ctx = makeCtx()
			local g = gi.new(8, 4)
			local function badInsert(mutate: (any) -> ()): string?
				local e: any = entry("x", "potion", 1)
				mutate(e)
				local g2, rest, code = gi.insert(g, e, ctx)
				assert(g2 == g and rest == nil, "unchanged on error")
				return code
			end
			assert(badInsert(function(e)
				e.f = function() end
			end) == "bad-extra", "function")
			assert(badInsert(function(e)
				e.n = 0 / 0
			end) == "bad-extra", "NaN")
			assert(badInsert(function(e)
				e.n = math.huge
			end) == "bad-extra", "infinity")
			assert(badInsert(function(e)
				e.s = string.rep("x", 300)
			end) == "bad-extra", "long string")
			assert(badInsert(function(e)
				local cyc: any = {}
				cyc.self = cyc
				e.c = cyc
			end) == "bad-extra", "cycle")
			assert(badInsert(function(e)
				e.deep = { { { { { 1 } } } } }
			end) == "bad-extra", "too deep")
			assert(badInsert(function(e)
				local wide: any = {}
				for i = 1, 300 do
					wide[i] = i
				end
				e.w = wide
			end) == "bad-extra", "too many nodes")
			assert(badInsert(function(e)
				for i = 1, 33 do
					e["f" .. i] = i
				end
			end) == "bad-extra", "too many top-level fields")
			assert(badInsert(function(e)
				e[1] = 5
			end) == "bad-extra", "non-string top-level key")
			local bad: any = entry("p", "potion", 1)
			bad.f = function() end
			local _, okPlace1, codePlace = gi.place(g, bad, 1, 1, false, ctx)
			assert(not okPlace1 and codePlace == "bad-extra", "place validates too")
			local _, okAuto, codeAuto = gi.autoPlace(g, bad, ctx)
			assert(not okAuto and codeAuto == "bad-extra", "autoPlace validates too")
			-- serialize refuses a grid that was corrupted behind the API
			local good = okPlace(gi, g, entry("q", "potion", 1), 1, 1, false, ctx)
			good.items.q.entry.f = function() end
			local okCall = pcall(gi.serialize, good)
			assert(not okCall, "serialize refuses invalid extras")
			-- valid extras pass
			local fine: any = entry("ok", "potion", 1)
			fine.Condition = { durability = 3, tags = { "a", "b" } }
			local _, rest, code = gi.insert(g, fine, ctx)
			assert(rest == nil and code == nil, "valid extras accepted")
		end,
	},
}

return cases
