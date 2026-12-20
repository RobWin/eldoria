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
}

return cases
