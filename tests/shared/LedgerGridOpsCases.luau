--!strict
-- Tests for src/server/LedgerGridOps.luau (issue #12, ADR 0027 slice 3b; pure), on the real GridOwner,
-- GridInventory and ItemLedger. The whole game on top of it is in LedgerAuthorityCases and PortBehaviourCases.
-- Subject: see ledgerStoreSubject in tests/run.luau.
type Case = { name: string, run: (any) -> () }
type Units = { [string]: number }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "LedgerGridOps: " .. name, run = run })
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function deepEqual(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in pairs(a) do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in pairs(b) do
		if a[k] == nil then
			return false
		end
	end
	return true
end

local function newRng(seed: number): (number) -> number
	local state = seed * 7919
	return function(n: number): number
		state = (state * 48271) % 2147483647
		return state % n + 1
	end
end

local CORE = { instanceId = true, itemId = true, quantity = true, secured = true }

local function condition(durability: number): any
	return {
		rarity = "Rare",
		durability = durability,
		maxDurability = 100,
		rev = 2,
		enchant = { element = "Fire", charges = 2, maxCharges = 10 },
	}
end

-- What the record must say about the grid and the slots, compared field by field and in both directions.
local function compare(record: any, grid: any, worn: { [string]: any }, stash: any, label: string)
	local carried, equipped = 0, 0
	local stashed = {}
	for _, entry in ipairs(record.entries) do
		local id = entry.instanceId
		if entry.location == "carried" then
			carried += 1
			local placement = grid.items[id]
			expect(placement ~= nil, label .. ": not in the grid: " .. id)
			local extras: any = {}
			for k, v in pairs(placement.entry) do
				if not CORE[k] then
					extras[k] = v
				end
			end
			expect(
				entry.x == placement.x and entry.y == placement.y and entry.rotated == placement.rotated,
				label .. ": cell of " .. id
			)
			expect(
				entry.itemId == placement.entry.itemId
					and entry.quantity == placement.entry.quantity
					and entry.secured == placement.entry.secured,
				label .. ": content of " .. id
			)
			expect(deepEqual(entry.attributes or {}, extras), label .. ": extras of " .. id)
		elseif entry.location == "equipped" then
			equipped += 1
			local piece = worn[entry.slot]
			expect(piece ~= nil and piece.instanceId == id, label .. ": slot of " .. id)
			expect(piece.itemId == entry.itemId and entry.quantity == 1, label .. ": worn " .. id)
			expect(deepEqual(entry.attributes or {}, piece.extras), label .. ": worn extras of " .. id)
		else
			table.insert(stashed, entry)
		end
	end
	local inGrid, inSlots = 0, 0
	for _ in pairs(grid.items) do
		inGrid += 1
	end
	for _ in pairs(worn) do
		inSlots += 1
	end
	expect(carried == inGrid, label .. ": number of stacks")
	expect(equipped == inSlots, label .. ": number of worn pieces")
	expect(deepEqual(stashed, stash), label .. ": the stash is untouched")
end

local function declare(created: Units?, destroyed: Units?, transfers: { any }?): any
	return { created = created or {}, destroyed = destroyed or {}, transfers = transfers or {} }
end

local function realRules(s: any): any
	return s.IL.makeRules({
		gridInventory = s.GridInventory,
		equipmentCore = s.EquipmentCore,
		itemRules = s.ItemRules,
		defs = s.getItem,
		containers = { carried = { width = 10, height = 6, requirePlaced = true }, stash = {} },
	})
end

-- The bookkeeping under test next to a live state it follows: record, translator and one id source.
local function newBooks(s: any): any
	local counter = 0
	local function newId(): string
		counter += 1
		return "g" .. counter
	end
	local b: any = { newId = newId, kinds = {} :: Units }
	b.store = s.LS.new({ ledger = s.IL, rules = realRules(s), newId = newId })
	b.ops = s.GO.new({ ledger = s.IL, newId = newId })
	b.store.restore("p", s.IL.new())
	b.stash = {}

	function b.seedStash()
		local token = b.store.plan("p", {
			{
				op = "grant",
				instanceId = "stash-wood",
				itemId = "Wood",
				quantity = 7,
				secured = false,
				location = "stash",
			},
			{
				op = "grant",
				instanceId = "stash-cap",
				itemId = "LeatherCap",
				quantity = 1,
				secured = true,
				location = "stash",
				attributes = condition(9),
			},
		})
		expect(token ~= nil and b.store.commit("p", token), "stash seeded")
		b.stash = b.store.snapshot("p").entries
	end

	-- A refusal with exactly this code; record, grid and declaration stay as they are.
	function b.refuse(state: any, declaration: any, code: string, reason: string?, maxOps: any?)
		local record = b.store.record("p")
		local recordCopy, gridCopy, declared =
			deepCopy(record), deepCopy((state or {}).grid), deepCopy(declaration)
		local result = b.ops.plan(record, state, declaration, maxOps)
		expect(result.ok == false, "expected " .. code .. ", was accepted")
		expect(
			result.code == code and (reason == nil or result.reason == reason),
			"expected " .. code .. ", got " .. result.code .. " / " .. tostring(result.reason)
		)
		expect(result.ops == nil, "a refusal carries no operations")
		expect(b.store.record("p") == record and deepEqual(record, recordCopy), "record changed")
		expect(deepEqual((state or {}).grid, gridCopy), "grid changed")
		expect(deepEqual(declaration, declared), "declaration changed")
	end

	-- Translates, applies and compares. Returns the operations.
	function b.follow(state: any, worn: any, declaration: any, label: string): any
		local record = b.store.record("p")
		local gridCopy, declared = deepCopy(state.grid), deepCopy(declaration)
		local before = s.IL.counts(record)
		local result = b.ops.plan(record, state, declaration)
		if not result.ok then
			error(label .. " refused: " .. result.code .. " / " .. tostring(result.reason), 2)
		end
		expect(deepEqual(state.grid, gridCopy), label .. ": grid changed")
		expect(deepEqual(declaration, declared), label .. ": declaration changed")
		if #result.ops > 0 then
			local token, code, reason, index = b.store.plan("p", result.ops)
			if token == nil then
				error(
					string.format(
						"%s: ledger %s / %s / op %s",
						label,
						code,
						tostring(reason),
						tostring(index)
					),
					2
				)
			end
			expect(b.store.commit("p", token), label .. ": commit")
		end
		for _, op in ipairs(result.ops) do
			b.kinds[op.op] = (b.kinds[op.op] or 0) + 1
		end
		local nextRecord = b.store.record("p")
		compare(nextRecord, state.grid, worn, b.stash, label)
		for sign, units in pairs({ [1] = declaration.created, [-1] = declaration.destroyed } :: any) do
			for itemId, n in pairs(units) do
				before[itemId] = (before[itemId] or 0) + sign * n
			end
		end
		for itemId, n in pairs(before) do
			if n == 0 then
				before[itemId] = nil
			end
		end
		expect(deepEqual(before, s.IL.counts(nextRecord)), label .. ": units not conserved")
		return result.ops
	end

	-- The same change with a part of the declaration left out must refuse.
	function b.refuseGaps(state: any, declaration: any, label: string)
		local record = b.store.record("p")
		for _, part in ipairs({ "created", "destroyed", "transfers" }) do
			local entries = declaration[part]
			if next(entries) ~= nil then
				local gap = deepCopy(declaration)
				if part == "transfers" then
					table.remove(gap.transfers)
				else
					gap[part][next(entries)] = nil
				end
				local result = b.ops.plan(record, state, gap)
				expect(result.ok == false, label .. ": accepted without all " .. part)
				expect(b.store.record("p") == record, label .. ": record replaced by a refusal")
			end
		end
	end
	return b
end

local function gridCtx(s: any, b: any): any
	return { defs = s.getItem, newId = b.newId, gridInventory = s.GridInventory, width = 10, height = 6 }
end

local function pick(list: { any }, rng: (number) -> number): any
	return if #list == 0 then nil else list[rng(#list)]
end

-- A random layout request that has a fair chance to be accepted.
local function layoutOp(grid: any, rng: (number) -> number): any
	local stacks = {}
	for id, placement in pairs(grid.items) do
		table.insert(stacks, {
			instanceId = id,
			itemId = placement.entry.itemId,
			quantity = placement.entry.quantity,
			x = placement.x - 1,
			y = placement.y - 1,
		})
	end
	table.sort(stacks, function(one, two)
		return one.instanceId < two.instanceId
	end)
	local stack = pick(stacks, rng)
	if stack == nil then
		return { kind = "rotate", id = "none" }
	end
	local kind = ({ "move", "rotate", "split", "merge", "merge" })[rng(5)]
	local op: any = { kind = kind, id = stack.instanceId, x = rng(10) - 1, y = rng(6) - 1, rot = rng(2) - 1 }
	if kind == "split" then
		op.n = rng(math.max(1, stack.quantity - 1))
	elseif kind == "merge" then
		local partners = {}
		for _, other in stacks do
			if other.itemId == stack.itemId and other.instanceId ~= stack.instanceId then
				table.insert(partners, other)
			end
		end
		local partner = pick(partners, rng)
		if partner ~= nil then
			op.x, op.y = partner.x, partner.y
		end
	end
	return op
end

add("GridOwner alone, half of the runs with secured stacks (seeded)", function(s)
	local itemIds = { "Wood", "Herb", "BanditCoin", "LeatherCap" }
	local done: Units = {}
	for seed = 1, 12 do
		local rng = newRng(seed + 100)
		local b = newBooks(s)
		local ctx = gridCtx(s, b)
		local state = s.owner.new(10, 6, ctx)
		local secured = seed % 2 == 0
		if secured then
			-- GridOwner makes no secured stacks; they come from an imported grid.
			local grid = state.grid
			local units: Units = {}
			for i, itemId in ipairs({ "Wood", "Wood", "Wood", "Herb", "Herb", "Herb", "LeatherCap" }) do
				local entry: any = {
					instanceId = b.newId(),
					itemId = itemId,
					quantity = if itemId == "LeatherCap" then 1 else rng(8) + 1,
					secured = i % 3 ~= 0,
				}
				if itemId == "LeatherCap" then
					entry.durability, entry.maxDurability, entry.rarity, entry.rev = 5, 10, "Common", 0
				end
				local ok
				grid, ok = s.GridInventory.autoPlace(grid, entry, ctx)
				expect(ok, "placed")
				units[itemId] = (units[itemId] or 0) + entry.quantity
			end
			state = s.owner.fromGrid(grid, ctx)
			b.follow(state, {}, declare(units), "import")
		end
		for step = 1, 120 do
			local roll = rng(9)
			local label = string.format("seed %d step %d action %d", seed, step, roll)
			local itemId, n = pick(itemIds, rng), rng(12)
			local declaration, name = nil, ""
			local nextState, amount, rest = state, 0, nil
			if roll == 1 then
				name = "add"
				nextState, amount = s.owner.add(state, itemId, n)
				declaration = if amount > 0 then declare({ [itemId] = amount }) else nil
			elseif roll == 2 then
				name = "addUpTo"
				nextState, amount, rest = s.owner.addUpTo(state, itemId, n * 5)
				expect(amount + rest == n * 5, "remainder")
				declaration = if amount > 0 then declare({ [itemId] = amount }) else nil
			elseif roll == 3 then
				name = "remove"
				nextState, amount = s.owner.remove(state, itemId, n)
				declaration = if amount > 0 then declare(nil, { [itemId] = amount }) else nil
			elseif roll == 4 then
				name = "removeFrom"
				local ids: { string } = {}
				for id in pairs(state.grid.items) do
					table.insert(ids, id)
				end
				table.sort(ids)
				local id = pick(ids, rng) or "none"
				nextState, amount = s.owner.removeFrom(state, id, rng(3))
				declaration = if amount > 0
					then declare(nil, { [state.grid.items[id].entry.itemId] = amount })
					else nil
			elseif roll == 5 then
				name = "craft"
				local out: Units, into: Units = { [itemId] = rng(5) }, { [pick(itemIds, rng)] = rng(5) }
				local ok
				nextState, ok = s.owner.craft(state, out, into)
				declaration = if ok then declare(into, out) else nil
			elseif roll == 6 and rng(8) == 1 then
				name = "rebuild"
				local totals = s.owner.totals(state)
				local rebuilt, overflow = s.owner.fromCounts(totals, ctx)
				local into = deepCopy(totals)
				for id, lost in pairs(overflow) do
					into[id] = if into[id] > lost then into[id] - lost else nil
				end
				nextState, declaration = rebuilt, declare(into, totals)
			else
				local op = layoutOp(state.grid, rng)
				local grid, ok = state.grid, false
				local source = grid.items[op.id]
				local x, y = (op.x or 0) + 1, (op.y or 0) + 1
				local G = s.GridInventory
				if source == nil then
					ok = false
				elseif op.kind == "move" then
					grid, ok = G.move(grid, op.id, x, y, op.rot == 1, ctx)
				elseif op.kind == "rotate" then
					grid, ok = G.rotate(grid, op.id, ctx)
				elseif op.kind == "merge" then
					for id, target in pairs(grid.items) do
						if target.x == x and target.y == y and id ~= op.id then
							grid, ok = G.merge(grid, op.id, id, ctx)
							break
						end
					end
				else
					local cut, okCut, _, newId = G.split(grid, op.id, op.n, ctx)
					if okCut then
						grid, ok = G.move(cut, newId, x, y, op.rot == 1, ctx)
					end
				end
				nextState = if ok then { grid = grid, ctx = state.ctx } else state
				name = op.kind
				declaration = if ok then declare() else nil
			end
			if declaration ~= nil then
				local key = if secured then "secured-" .. name else name
				done[key] = (done[key] or 0) + 1
				b.refuseGaps(nextState, declaration, label)
			end
			b.follow(nextState, {}, declaration or declare(), label)
			state = nextState
		end
	end
	for _, name in ipairs({ "add", "addUpTo", "remove", "removeFrom", "craft", "rebuild" }) do
		expect((done[name] or 0) > 0, "never happened: " .. name)
	end
	for _, name in ipairs({ "move", "rotate", "split", "merge" }) do
		expect((done[name] or 0) > 0 and (done["secured-" .. name] or 0) > 0, "never happened: " .. name)
	end
end)

local function st(
	id: string,
	itemId: string,
	quantity: number,
	x: number,
	y: number,
	extras: any?,
	secured: boolean?
): any
	return { id, itemId, quantity, x, y, extras, secured } :: { any }
end

local function gridOf(s: any, b: any, stacks: { any }): any
	local ctx = gridCtx(s, b)
	local grid = s.GridInventory.new(10, 6)
	for _, stack in ipairs(stacks) do
		local entry: any = deepCopy(stack[6] or {})
		entry.instanceId, entry.itemId, entry.quantity, entry.secured =
			stack[1], stack[2], stack[3], stack[7] == true
		local ok, code
		grid, ok, code = s.GridInventory.place(grid, entry, stack[4], stack[5], false, ctx)
		expect(ok, "bad test grid: " .. tostring(code))
	end
	return { grid = grid, ctx = ctx }
end

local START = {
	st("w1", "Wood", 5, 1, 1),
	st("w2", "Wood", 4, 2, 1),
	st("cap", "LeatherCap", 1, 4, 1),
}
local START_UNITS = { Wood = 9, LeatherCap = 1 }

local function started(s: any): any
	local b = newBooks(s)
	b.follow(gridOf(s, b, START), {}, declare(START_UNITS), "start")
	return b
end

local function kindsOf(ops: { any }): string
	local out = {}
	for _, op in ipairs(ops) do
		table.insert(out, op.op)
	end
	return table.concat(out, " ")
end

add("an unnamed take, grant or replacement refuses; the same change passes when it is named", function(s)
	local b = started(s)
	local taken = gridOf(s, b, { START[1], START[2] })
	b.refuse(taken, declare(), "unaccounted-units", "LeatherCap")
	b.refuse(taken, declare(nil, { LeatherCap = 2 }), "unaccounted-units", "LeatherCap")
	b.refuse(taken, declare(nil, { LeatherCap = 1, Wood = 1 }), "unaccounted-units", "Wood")
	b.refuse(taken, declare({ LeatherCap = 1 }, { LeatherCap = 1 }), "unaccounted-units", "LeatherCap")
	-- One cap replaced by another: the net is zero, the gross is not.
	local replaced = gridOf(s, b, { START[1], START[2], st("cap9", "LeatherCap", 1, 4, 1) })
	b.refuse(replaced, declare(), "unaccounted-units", "LeatherCap")
	b.refuse(replaced, declare({ LeatherCap = 1 }), "unaccounted-units", "LeatherCap")
	-- A stack with a new id and the same units is no split or merge either.
	local renamed = gridOf(s, b, { st("w9", "Wood", 5, 1, 1), START[2], START[3] })
	b.refuse(renamed, declare(), "unaccounted-units", "Wood")
	-- Smaller amounts.
	local less = gridOf(s, b, { st("w1", "Wood", 3, 1, 1), START[2], START[3] })
	b.refuse(less, declare(), "unaccounted-units", "Wood")
	b.refuse(less, declare(nil, { Wood = 1 }), "unaccounted-units", "Wood")
	b.refuse(less, declare({ Wood = 1 }, { Wood = 2 }), "unaccounted-units", "Wood")
	-- Nothing happened, but something was declared.
	b.refuse(gridOf(s, b, START), declare({ Herb = 1 }), "unaccounted-units", "Herb")
	b.refuse(gridOf(s, b, START), declare({ Herb = 1 }, { Herb = 1 }), "unaccounted-units", "Herb")

	local ops = b.follow(replaced, {}, declare({ LeatherCap = 1 }, { LeatherCap = 1 }), "named replacement")
	expect(kindsOf(ops) == "consume grant", "replacement: " .. kindsOf(ops))
end)

add("which operations come out", function(s)
	local function run(stacks: { any }, declaration: any): string
		local b = started(s)
		return kindsOf(b.follow(gridOf(s, b, stacks), {}, declaration, "change"))
	end
	expect(run(START, declare()) == "", "nothing")
	expect(run({ st("w1", "Wood", 5, 8, 3), START[2], START[3] }, declare()) == "move", "move")
	expect(
		run({ st("w1", "Wood", 5, 2, 1), st("w2", "Wood", 4, 1, 1), START[3] }, declare()) == "move move",
		"swap of two stacks"
	)
	expect(
		run({ st("w1", "Wood", 7, 1, 1), START[2], START[3] }, declare({ Wood = 2 })) == "grant merge",
		"top-up"
	)
	expect(run({ st("w1", "Wood", 9, 1, 1), START[3] }, declare()) == "merge", "whole merge")
	expect(
		run({ st("w1", "Wood", 7, 1, 1), st("w2", "Wood", 2, 2, 1), START[3] }, declare()) == "split merge",
		"part of a stack into another"
	)
	expect(
		run({ st("w1", "Wood", 2, 1, 1), START[2], START[3], st("w3", "Wood", 3, 7, 1) }, declare())
			== "split",
		"split"
	)
	expect(
		run({ st("w1", "Wood", 2, 1, 1), START[2], START[3] }, declare(nil, { Wood = 3 })) == "consume",
		"use up"
	)
	-- Wood 3 -> 2 on one stack: the grid shows one unit less.
	expect(
		run({ st("w1", "Wood", 4, 1, 1), START[2], START[3] }, declare({ Wood = 2 }, { Wood = 3 }))
			== "consume",
		"craft with the same item on both sides"
	)
end)

add("temporary ids disappear and a bad id source refuses", function(s)
	local b = started(s)
	local grown = gridOf(s, b, { st("w1", "Wood", 7, 1, 1), START[2], START[3] })
	b.follow(grown, {}, declare({ Wood = 2 }), "top-up")
	expect(#b.store.record("p").entries == 3, "no temporary entry is left")
	local bigger = gridOf(s, b, { st("w1", "Wood", 9, 1, 1), START[2], START[3] })
	for _, answer in ipairs({ "w2", 5, false } :: { any }) do
		local ops = s.GO.new({
			ledger = s.IL,
			newId = function(): any
				return answer
			end,
		})
		local result = ops.plan(b.store.record("p"), bigger, declare({ Wood = 2 }))
		expect(result.ok == false and result.code == "bad-id-source", "id " .. tostring(answer))
	end
end)

add("equip and unequip keep the entry; wrong or missing transfers refuse", function(s)
	local b = newBooks(s)
	local extras = condition(40)
	local first = st("capA", "LeatherCap", 1, 1, 1, extras)
	local second = st("capB", "LeatherCap", 1, 4, 1)
	b.follow(gridOf(s, b, { first, second }), {}, declare({ LeatherCap = 2 }), "start")
	local function wornCap(id: string, itsExtras: any): any
		return { head = { instanceId = id, itemId = "LeatherCap", extras = itsExtras } }
	end
	local equip = { kind = "equip", instanceId = "capA", slot = "head" }
	local without = gridOf(s, b, { second })
	b.refuse(without, declare(), "unaccounted-units", "LeatherCap")
	b.refuse(without, declare(nil, { LeatherCap = 1 }, { equip }), "unaccounted-units", "LeatherCap")
	b.refuse(gridOf(s, b, { first, second }), declare(nil, nil, { equip }), "bad-transfer", "capA")
	b.refuse(without, declare(nil, nil, { equip, equip }), "bad-transfer", "capA")
	b.refuse(
		without,
		declare(nil, nil, { { kind = "remove-worn", instanceId = "capA" } }),
		"bad-transfer",
		"capA"
	)
	expect(
		kindsOf(b.follow(without, wornCap("capA", extras), declare(nil, nil, { equip }), "equip")) == "equip",
		"equip is one operation"
	)

	-- The swap: B goes on, A comes back to another cell.
	local swapped = gridOf(s, b, { st("capA", "LeatherCap", 1, 7, 2, extras) })
	local equipB = { kind = "equip", instanceId = "capB", slot = "head" }
	local function back(x: number, y: number): any
		return { kind = "unequip", instanceId = "capA", x = x, y = y }
	end
	b.refuse(swapped, declare(nil, nil, { equipB }), "id-in-use", "capA")
	b.refuse(swapped, declare(nil, nil, { equipB, back(6, 2) }), "bad-transfer", "capA")
	b.refuse(swapped, declare(nil, nil, { back(7, 2) }), "unaccounted-units", "LeatherCap")
	local changed = gridOf(s, b, { st("capA", "LeatherCap", 1, 7, 2, condition(41)) })
	b.refuse(changed, declare(nil, nil, { equipB, back(7, 2) }), "changed-attributes", "capA")
	local ops =
		b.follow(swapped, wornCap("capB", {}), declare(nil, nil, { equipB, back(7, 2) }), "displaced swap")
	expect(#ops == 2, "two operations")

	-- A slot the ledger does not allow is refused there; the record stays.
	local record = b.store.record("p")
	local plan = b.ops.plan(
		record,
		gridOf(s, b, {}),
		declare(nil, nil, { { kind = "equip", instanceId = "capA", slot = "chest" } })
	)
	local token, code, reason = b.store.plan("p", plan.ops)
	expect(token == nil and code == "slots-refused" and reason == "wrong_slot", "slot rules")
	expect(b.store.record("p") == record, "record unchanged")
end)

add("a worn piece can go without a change of the grid, but only when it is named", function(s)
	local b = newBooks(s)
	local cap, jerkin = st("cap", "LeatherCap", 1, 1, 1), st("jerkin", "LeatherJerkin", 1, 4, 1)
	b.follow(gridOf(s, b, { cap, jerkin }), {}, declare({ LeatherCap = 1, LeatherJerkin = 1 }), "start")
	local empty = gridOf(s, b, {})
	b.follow(
		empty,
		{
			head = { instanceId = "cap", itemId = "LeatherCap", extras = {} },
			chest = { instanceId = "jerkin", itemId = "LeatherJerkin", extras = {} },
		},
		declare(nil, nil, {
			{ kind = "equip", instanceId = "cap", slot = "head" },
			{ kind = "equip", instanceId = "jerkin", slot = "chest" },
		}),
		"equip both"
	)
	local gone = { kind = "remove-worn", instanceId = "cap" }
	b.refuse(empty, declare(nil, { LeatherCap = 1 }), "unaccounted-units", "LeatherCap")
	b.refuse(empty, declare(nil, nil, { gone }), "unaccounted-units", "LeatherCap")
	-- Take-worn, death, detach: the piece leaves the slot for the world.
	local ops = b.follow(
		empty,
		{ chest = { instanceId = "jerkin", itemId = "LeatherJerkin", extras = {} } },
		declare(nil, { LeatherCap = 1 }, { gone }),
		"take-worn"
	)
	expect(kindsOf(ops) == "consume", "one consume")
	b.refuse(empty, declare(nil, { LeatherCap = 1 }, { gone }), "bad-transfer", "cap")
	-- Unequip-forward: the piece is in the grid after all, then it is an unequip into that cell.
	b.follow(
		gridOf(s, b, { jerkin }),
		{},
		declare(nil, nil, { { kind = "unequip", instanceId = "jerkin", x = 4, y = 1, rotated = false } }),
		"unequip-forward"
	)
end)

add("a surviving id keeps item, secured flag and extras", function(s)
	local b = newBooks(s)
	local cap = st("cap", "LeatherCap", 1, 4, 1, condition(40))
	b.follow(gridOf(s, b, { START[1], cap }), {}, declare({ Wood = 5, LeatherCap = 1 }), "start")
	b.refuse(gridOf(s, b, { st("w1", "Wood", 5, 1, 1, nil, true), cap }), declare(), "changed-secured", "w1")
	b.refuse(
		gridOf(s, b, { st("w1", "Herb", 5, 1, 1), cap }),
		declare({ Herb = 5 }, { Wood = 5 }),
		"changed-item",
		"w1"
	)
	local enchanted = condition(40)
	enchanted.enchant.charges = 1
	for _, extras in ipairs({ condition(39), enchanted, {} } :: { any }) do
		b.refuse(
			gridOf(s, b, { START[1], st("cap", "LeatherCap", 1, 4, 1, extras) }),
			declare(),
			"changed-attributes",
			"cap"
		)
	end
end)

add("extras and attributes convert both ways or refuse", function(s)
	local ops = newBooks(s).ops
	local function stack(extras: any, quantity: number?): any
		local entry: any = deepCopy(extras)
		entry.instanceId, entry.itemId, entry.quantity, entry.secured = "i", "LeatherCap", quantity or 1, true
		return entry
	end
	for _, extras in
		ipairs({ {}, condition(3), { damageRoll = 14, note = "", x = 2, slot = "s" } } :: { any })
	do
		local source = stack(extras)
		local entry = ops.fromGrid(source)
		expect(entry.secured == true and entry.quantity == 1, "core fields")
		if next(extras) == nil then
			expect(entry.attributes == nil, "no extras, no attributes")
		else
			expect(deepEqual(entry.attributes, extras), "attributes")
			expect(entry.attributes.enchant == nil or entry.attributes.enchant ~= source.enchant, "a copy")
		end
		expect(deepEqual(ops.toGrid(entry), source), "round trip")
	end
	local tooMany: any = {}
	for i = 1, s.IL.MAX_ATTRIBUTE_VALUES + 1 do
		tooMany["k" .. i] = i
	end
	for _, bad in
		ipairs({
			tooMany,
			{ a = {} },
			{ a = { b = { c = 1 } } },
			{ a = { 1, 2 } },
			{ a = string.rep("x", 65) },
			{ a = 0 / 0 },
			{ ["a-b"] = 1 },
			{ [1] = 1 },
			{ a = print },
		} :: { any })
	do
		local entry, code = ops.fromGrid(stack(bad))
		expect(entry == nil and code == "bad-attributes", "unrepresentable: " .. tostring(code))
	end
	local entry, code = ops.fromGrid(stack({ durability = 1 }, 2))
	expect(entry == nil and code == "bad-attributes", "extras on two units")
	entry, code = ops.fromGrid(stack({ ops = "repair:1" }))
	expect(entry == nil and code == "reserved-attribute", "ops from the grid")
	for _, key in ipairs({ "ops", "secured", "itemId", "instanceId", "quantity" }) do
		entry, code = ops.toGrid({
			instanceId = "i",
			itemId = "LeatherCap",
			quantity = 1,
			secured = false,
			attributes = { [key] = 1 },
		})
		expect(entry == nil and code == "reserved-attribute", key .. " to the grid")
	end
	expect(ops.fromGrid(nil) == nil and ops.toGrid(nil) == nil, "nothing")

	-- The same refusals through a whole plan.
	local b = newBooks(s)
	b.refuse(
		gridOf(s, b, { st("c", "LeatherCap", 1, 1, 1, { ops = "x" }) }),
		declare({ LeatherCap = 1 }),
		"reserved-attribute",
		"c"
	)
	b.refuse(
		gridOf(s, b, { st("w", "Wood", 2, 1, 1, { mark = 1 }) }),
		declare({ Wood = 2 }),
		"bad-attributes",
		"w"
	)
end)

add("secured and unsecured units of one item are never mixed up", function(s)
	local b = newBooks(s)
	local before = {
		st("a", "Wood", 5, 1, 1),
		st("b", "Wood", 5, 2, 1),
		st("c", "Wood", 5, 3, 1, nil, true),
		st("d", "Wood", 5, 4, 1, nil, true),
	}
	b.follow(gridOf(s, b, before), {}, declare({ Wood = 20 }), "start")
	-- Three secured units cannot turn into unsecured ones.
	b.refuse(
		gridOf(s, b, { st("a", "Wood", 8, 1, 1), before[2], st("c", "Wood", 2, 3, 1, nil, true), before[4] }),
		declare(),
		"unaccounted-units",
		"Wood"
	)
	-- Two units moved in each class, two of the four are declared as replaced: which ones?
	local both = gridOf(s, b, {
		st("a", "Wood", 7, 1, 1),
		st("b", "Wood", 3, 2, 1),
		st("c", "Wood", 7, 3, 1, nil, true),
		st("d", "Wood", 3, 4, 1, nil, true),
	})
	b.refuse(both, declare({ Wood = 2 }, { Wood = 2 }), "ambiguous-units", "Wood")
	b.follow(both, {}, declare(), "two moves in one step")
end)

add("the stash is never touched, and its ids cannot appear in the grid", function(s)
	local b = newBooks(s)
	b.seedStash()
	b.refuse(
		gridOf(s, b, { st("stash-wood", "Wood", 7, 1, 1) }),
		declare({ Wood = 7 }),
		"id-in-use",
		"stash-wood"
	)
	b.refuse(
		gridOf(s, b, {}),
		declare(nil, nil, { { kind = "equip", instanceId = "stash-cap", slot = "head" } }),
		"bad-transfer",
		"stash-cap"
	)
	b.follow(gridOf(s, b, START), {}, declare(START_UNITS), "grid beside the stash")
end)

add("too many operations refuse, they are never cut into parts", function(s)
	local b = newBooks(s)
	local stacks, units = {}, 0
	for y = 1, 6 do
		for x = 1, 10 do
			units += 1
			table.insert(stacks, st("s" .. units, "BanditCoin", 1, x, y))
		end
	end
	local full = gridOf(s, b, stacks)
	b.refuse(full, declare({ BanditCoin = 60 }), "too-many-ops", nil, s.IL.MAX_OPS)
	b.refuse(full, declare({ BanditCoin = 60 }), "too-many-ops", nil, 59)
	for _, limit in ipairs({ 0, 257, 1.5, "16", false } :: { any }) do
		b.refuse(full, declare({ BanditCoin = 60 }), "bad-limit", nil, limit)
	end
	expect(#b.follow(full, {}, declare({ BanditCoin = 60 }), "full grid") == 60, "60 grants")
	for i, stack in ipairs(stacks) do
		stack[1] = "t" .. i
	end
	local ops = b.follow(
		gridOf(s, b, stacks),
		{},
		declare({ BanditCoin = 60 }, { BanditCoin = 60 }),
		"every id replaced"
	)
	expect(#ops == 120, "the largest rebuild of a 10 x 6 grid fits the live limit")
	-- 300 new stacks in a larger grid are more than one batch may carry.
	local large = { grid = { items = {} } } :: any
	for i = 1, 300 do
		large.grid.items["z" .. i] = {
			entry = { instanceId = "z" .. i, itemId = "Herb", quantity = 1, secured = false },
			x = i,
			y = 1,
			rotated = false,
		}
	end
	b.refuse(large, declare({ Herb = 300 }, { BanditCoin = 60 }), "too-many-ops")
end)

add("bad input refuses with a code and never raises", function(s)
	local b = started(s)
	local good = gridOf(s, b, START)
	for _, bad in
		ipairs({
			false,
			"none",
			{},
			{ created = {}, destroyed = {} },
			{ created = {}, transfers = {} },
			{ destroyed = {}, transfers = {} },
			{ created = {}, destroyed = {}, transfers = {}, net = {} },
			{ created = { Wood = 0 }, destroyed = {}, transfers = {} },
			{ created = { Wood = 1.5 }, destroyed = {}, transfers = {} },
			{ created = { Wood = math.huge }, destroyed = {}, transfers = {} },
			{ created = { [1] = 1 }, destroyed = {}, transfers = {} },
			{ created = {}, destroyed = {}, transfers = { "cap" } },
			{ created = {}, destroyed = {}, transfers = { cap = { kind = "equip", instanceId = "cap" } } },
			{ created = {}, destroyed = {}, transfers = { { kind = "stash", instanceId = "cap" } } },
			{ created = {}, destroyed = {}, transfers = { { kind = "equip", slot = "head" } } },
			{ created = {}, destroyed = {}, transfers = { { kind = "equip", instanceId = "cap", x = 1 } } },
		} :: { any })
	do
		b.refuse(good, bad, "bad-declaration")
	end
	expect(b.ops.plan(b.store.record("p"), good, nil).code == "bad-declaration", "it is mandatory")
	b.refuse(
		good,
		declare(nil, nil, { { kind = "equip", instanceId = "none", slot = "head" } }),
		"bad-transfer",
		"none"
	)
	for _, bad in ipairs({ {}, { grid = {} }, { grid = { items = 5 } } } :: { any }) do
		b.refuse(bad, declare(), "bad-grid")
	end
	expect(b.ops.plan(b.store.record("p"), nil, declare()).code == "bad-grid", "no grid")
	for _, edit in
		ipairs({
			function(p: any)
				p.x = 0
			end,
			function(p: any)
				p.rotated = nil
			end,
			function(p: any)
				p.entry = nil
			end,
			function(p: any)
				p.entry.instanceId = "other"
			end,
			function(p: any)
				p.entry.quantity = 0
			end,
			function(p: any)
				p.entry.secured = nil
			end,
		} :: { any })
	do
		local broken = { grid = deepCopy(good.grid) }
		edit(broken.grid.items.w1)
		b.refuse(broken, declare(), "bad-grid", "w1")
	end
	for _, bad in ipairs({ false, {}, { entries = 5 } } :: { any }) do
		expect(b.ops.plan(bad, good, declare()).code == "bad-record", "bad record")
	end
	for _, name in ipairs({ "ledger", "newId" }) do
		local deps: any = { ledger = s.IL, newId = b.newId }
		deps[name] = nil
		expect(not pcall(s.GO.new, deps), name .. " is required")
	end
end)

add("operations planned before a forget, a restore or another change do not land", function(s)
	for _, action in ipairs({ "forget", "restore", "change" }) do
		local b = started(s)
		local target = gridOf(s, b, { START[1], START[2] })
		local plan = b.ops.plan(b.store.record("p"), target, declare(nil, { LeatherCap = 1 }))
		local token = b.store.plan("p", plan.ops)
		expect(token ~= nil, "planned")
		if action == "forget" then
			b.store.forget("p")
		elseif action == "restore" then
			b.store.restore("p", b.store.snapshot("p"))
		else
			b.follow(gridOf(s, b, { START[1], START[3] }), {}, declare(nil, { Wood = 4 }), "other change")
		end
		local record = b.store.record("p")
		local copy = deepCopy(record)
		local ok, code = b.store.commit("p", token)
		expect(ok == false and code == "stale", action .. " makes it stale")
		expect(b.store.record("p") == record and deepEqual(record, copy), action .. ": nothing changed")
	end
end)

add("benchmark (Lune, no limit asserted): 30, 60, 300 and 1024 entries", function(s)
	for _, n in ipairs({ 30, 60, 300, 1024 }) do
		local b = newBooks(s)
		local ctx = gridCtx(s, b)
		local carried = math.min(n, 60) -- the grid has 60 cells, the rest lies in the stash
		local state = s.owner.fromCounts({ BanditCoin = carried * 99 }, ctx)
		local entries = {}
		for i = carried + 1, n do
			table.insert(entries, {
				instanceId = "stash" .. i,
				itemId = "Wood",
				quantity = 5,
				secured = false,
				location = "stash",
			})
		end
		b.store.restore("p", { SchemaVersion = 1, revision = 0, entries = entries })
		local units = { BanditCoin = carried * 99 }
		local spent = { translate = 0, store = 0 }
		local function run(nextState: any, declaration: any)
			local t0 = s.clock()
			local result = b.ops.plan(b.store.record("p"), nextState, declaration)
			local t1 = s.clock()
			expect(result.ok, "translated: " .. tostring(result.code))
			local token, code = b.store.plan("p", result.ops)
			expect(token ~= nil and b.store.commit("p", token), "stored: " .. tostring(code))
			spent.translate += t1 - t0
			spent.store += s.clock() - t1
			state = nextState
		end
		local function line(what: string, rounds: number)
			print(
				string.format(
					"[bench] ledger %4d entries, %-7s translate %7.3f ms, plan + commit %7.3f ms",
					n,
					what,
					spent.translate / rounds * 1000,
					spent.store / rounds * 1000
				)
			)
			spent.translate, spent.store = 0, 0
		end
		run(state, declare(units))
		expect(#b.store.record("p").entries == n, "entries")
		spent.translate, spent.store = 0, 0
		for _ = 1, 10 do
			run((s.owner.remove(state, "BanditCoin", 1)), declare(nil, { BanditCoin = 1 }))
			run((s.owner.add(state, "BanditCoin", 1)), declare({ BanditCoin = 1 }))
		end
		line("one", 20)
		for _ = 1, 5 do
			run((s.owner.fromCounts(units, ctx)), declare(units, deepCopy(units)))
		end
		line("rebuild", 5)
	end
end)

-- The stash (slice 4a) ------------------------------------------------------------------------------------------
-- A record of `list` (rows) and the translator on it.
local function row(
	id: string,
	itemId: string,
	quantity: number,
	location: string,
	x: number?,
	extras: any?,
	secured: boolean?
): any
	return {
		id = id,
		itemId = itemId,
		quantity = quantity,
		location = location,
		x = x,
		extras = extras,
		secured = secured == true,
	}
end

local function stashWorld(s: any, list: any): (any, any, any)
	local rules = s.IL.makeRules({
		gridInventory = s.GridInventory,
		equipmentCore = s.EquipmentCore,
		itemRules = s.ItemRules,
		defs = s.getItem,
		containers = { carried = { width = 10, height = 6, requirePlaced = true }, stash = {} },
	})
	local ids = 0
	local translator = s.GO.new({
		ledger = s.IL,
		newId = function(): string
			ids += 1
			return "t" .. ids
		end,
	})
	local ops = {}
	for i, line in ipairs(list) do
		ops[i] = {
			op = "grant",
			instanceId = line.id,
			itemId = line.itemId,
			quantity = line.quantity,
			secured = line.secured == true,
			location = line.location,
			x = line.x,
			y = if line.x then 1 else nil,
			attributes = line.extras,
		}
	end
	local made = s.IL.apply(s.IL.new(), ops, rules, 256)
	expect(made.ok, "setup: " .. tostring(made.code) .. " " .. tostring(made.reason))
	return made.record, translator, rules
end

local function stashGrid(translator: any, record: any): any
	local items = {}
	for _, entry in ipairs(record.entries) do
		if entry.location == "carried" then
			items[entry.instanceId] =
				{ entry = translator.toGrid(entry), x = entry.x, y = entry.y, rotated = entry.rotated }
		end
	end
	return { grid = { width = 10, height = 6, items = items } }
end

local function stashText(record: any, location: string): string
	local out = {}
	for _, entry in ipairs(record.entries) do
		if entry.location == location then
			table.insert(out, entry.instanceId .. "=" .. entry.quantity)
		end
	end
	return table.concat(out, " ")
end

add("stash: a whole stack keeps its id and attributes both ways; parts are split and merged", function(s)
	local blade = condition(40)
	local record, translator, rules = stashWorld(
		s,
		{
			row("sword", "IronSword", 1, "carried", 1, blade),
			row("w1", "Wood", 8, "carried", 4),
			row("c1", "Wood", 5, "stash"),
		} :: { any }
	)
	local function step(request: any, change: (any) -> ()): any
		local state = stashGrid(translator, record)
		change(state.grid.items)
		local answer = translator.planStash(record, state, request)
		expect(answer.ok, tostring(answer.code) .. " " .. tostring(answer.reason))
		local result = s.IL.apply(record, answer.ops, rules, 256)
		expect(result.ok, tostring(result.code) .. " " .. tostring(result.reason))
		record = result.record
		return answer.ops
	end
	local ops = step({
		kind = "deposit",
		itemId = "IronSword",
		quantity = 1,
		chest = { new = { { itemId = "IronSword", quantity = 1 } } },
	}, function(items)
		items.sword = nil
	end)
	expect(#ops == 1 and ops[1].op == "move", "one move")
	expect(stashText(record, "stash") == "c1=5 sword=1", stashText(record, "stash"))
	expect(deepEqual(record.entries[#record.entries].attributes, blade), "attributes stay")
	step({
		kind = "deposit",
		itemId = "Wood",
		quantity = 3,
		chest = { grow = { { instanceId = "c1", quantity = 3 } } },
	}, function(items)
		items.w1 = deepCopy(items.w1)
		items.w1.entry.quantity = 5
	end)
	expect(stashText(record, "stash") == "c1=8 sword=1" and stashText(record, "carried") == "w1=5", "a part")
	step({
		kind = "withdraw",
		itemId = "Wood",
		quantity = 5,
		chest = { take = { { instanceId = "c1", quantity = 5 } } },
	}, function(items)
		items.w1 = deepCopy(items.w1)
		items.w1.entry.quantity = 10
	end)
	expect(
		stashText(record, "stash") == "c1=3 sword=1" and stashText(record, "carried") == "w1=10",
		"a part back"
	)
	step({
		kind = "withdraw",
		itemId = "IronSword",
		quantity = 1,
		chest = { take = { { instanceId = "sword", quantity = 1 } } },
	}, function(items)
		-- As the grid makes it: a new stack without attributes. The entry that moves in keeps its own.
		items.g9 = {
			entry = { instanceId = "g9", itemId = "IronSword", quantity = 1, secured = false },
			x = 1,
			y = 1,
			rotated = false,
		}
	end)
	expect(
		stashText(record, "stash") == "c1=3" and stashText(record, "carried") == "w1=10 sword=1",
		"sword back"
	)
	for _, entry in ipairs(record.entries) do
		if entry.instanceId == "sword" then
			expect(deepEqual(entry.attributes, blade), "attributes come back too")
		end
	end
end)

add("stash: grid and chest must differ by exactly the quantity, and by nothing else", function(s)
	local record, translator = stashWorld(
		s,
		{
			row("w1", "Wood", 8, "carried", 1),
			row("h1", "Herb", 3, "carried", 4),
			row("c1", "Wood", 5, "stash"),
			row("c2", "Herb", 5, "stash"),
		} :: { any }
	)
	local function refused(label: string, request: any, change: (any) -> ())
		local state = stashGrid(translator, record)
		for id, placement in pairs(state.grid.items) do
			state.grid.items[id] = deepCopy(placement)
		end
		change(state.grid.items)
		local answer = translator.planStash(record, state, request)
		expect(answer.ok == false and answer.ops == nil, label .. " must be refused")
	end
	local function lose(n: number): (any) -> ()
		return function(items)
			items.w1.entry.quantity -= n
		end
	end
	local function put(quantity: number, chest: any): any
		return { kind = "deposit", itemId = "Wood", quantity = quantity, chest = chest }
	end
	local grown = { grow = { { instanceId = "c1", quantity = 2 } } }
	expect(
		(function()
			local state = stashGrid(translator, record)
			state.grid.items.w1 = deepCopy(state.grid.items.w1)
			state.grid.items.w1.entry.quantity -= 2
			return translator.planStash(record, state, put(2, grown)).ok
		end)(),
		"control"
	)
	refused("less left the grid", put(2, grown), lose(1))
	refused("nothing left the grid", put(2, grown), function() end)
	refused("the chest gains more", put(2, { grow = { { instanceId = "c1", quantity = 3 } } }), lose(2))
	refused("another count", put(3, grown), lose(2))
	refused("another item grows", put(2, { grow = { { instanceId = "c2", quantity = 2 } } }), lose(2))
	refused(
		"a carried entry as chest entry",
		put(2, { grow = { { instanceId = "w1", quantity = 2 } } }),
		lose(2)
	)
	refused(
		"an entry twice",
		put(2, {
			grow = { { instanceId = "c1", quantity = 1 }, { instanceId = "c1", quantity = 1 } },
		}),
		lose(2)
	)
	refused("a deposit that takes", put(2, { take = { { instanceId = "c1", quantity = 2 } } }), lose(2))
	refused("another stack changes too", put(2, grown), function(items)
		lose(2)(items)
		items.h1.entry.quantity -= 1
	end)
	refused("another stack moves too", put(2, grown), function(items)
		lose(2)(items)
		items.h1.x += 1
	end)
	refused("no chest", { kind = "deposit", itemId = "Wood", quantity = 2 }, lose(2))
	refused("another kind", { kind = "swap", itemId = "Wood", quantity = 2, chest = grown }, lose(2))
	refused("more than the entry holds", {
		kind = "withdraw",
		itemId = "Wood",
		quantity = 6,
		chest = { take = { { instanceId = "c1", quantity = 6 } } },
	}, lose(-6))
end)

add("stash import and clear: growth, folding, new stacks; only stash entries are named", function(s)
	local record, translator, rules = stashWorld(
		s,
		{
			row("w1", "Wood", 8, "carried", 1),
			row("c1", "Wood", 5, "stash"),
			row("c2", "Wood", 6, "stash"),
			row("c3", "Herb", 1, "stash"),
		} :: { any }
	)
	local bulk = s.IL.makeStashRules(rules, s.getItem)
	local answer = translator.stashImport(record, {
		grow = { { instanceId = "c1", quantity = 1006 } },
		take = { { instanceId = "c2", quantity = 6 } },
		new = { { itemId = "Stone", quantity = 7 } },
	})
	expect(answer.ok, tostring(answer.code))
	local result = s.IL.apply(record, answer.ops, bulk, 2048)
	expect(result.ok, tostring(result.code) .. " " .. tostring(result.reason))
	expect(
		string.match(stashText(result.record, "stash"), "^c1=1011 c3=1 t%d+=7$") ~= nil,
		stashText(result.record, "stash")
	)
	expect(stashText(result.record, "carried") == "w1=8", "the grid is untouched")
	for label, change in
		pairs({
			["a fold without a target"] = { take = { { instanceId = "c2", quantity = 6 } } },
			["a part of an entry"] = {
				grow = { { instanceId = "c1", quantity = 3 } },
				take = { { instanceId = "c2", quantity = 3 } },
			},
			["a carried entry"] = { grow = { { instanceId = "w1", quantity = 3 } } },
			["a bad count"] = { new = { { itemId = "Wood", quantity = 0.5 } } },
		} :: { [string]: any })
	do
		expect(translator.stashImport(record, change).ok == false, label .. " must be refused")
	end
	local clear = s.IL.apply(result.record, translator.stashClear(result.record).ops, bulk, 2048)
	expect(clear.ok and #clear.record.entries == 1 and clear.record.entries[1].instanceId == "w1", "cleared")
end)

add("stash import: a new unit is granted with its attributes; a deposit may not name any", function(s)
	local record, translator, rules = stashWorld(s, { row("w1", "Wood", 8, "carried", 1) } :: { any })
	local attributes = { roll = 3 }
	local answer = translator.stashImport(record, {
		new = {
			{ itemId = "IronSword", quantity = 1, attributes = attributes },
			{ itemId = "IronSword", quantity = 1 },
		} :: { any },
	})
	expect(answer.ok, tostring(answer.code))
	local result = s.IL.apply(record, answer.ops, s.IL.makeStashRules(rules, s.getItem), 2048)
	expect(result.ok, tostring(result.code) .. " " .. tostring(result.reason))
	local first, second = result.record.entries[2], result.record.entries[3]
	expect(first.location == "stash" and first.attributes.roll == 3, "with attributes")
	expect(first.attributes ~= attributes, "a copy")
	expect(second.location == "stash" and second.attributes == nil, "without")
	for _, line in
		ipairs({
			{ itemId = "IronSword", quantity = 2, attributes = { roll = 3 } },
			{ itemId = "IronSword", quantity = 1, attributes = {} },
			{ itemId = "IronSword", quantity = 1, attributes = 5 },
		} :: { any })
	do
		expect(translator.stashImport(record, { new = { line } }).code == "bad-attributes", "refused")
	end
	local state = stashGrid(translator, record)
	state.grid.items.w1 = deepCopy(state.grid.items.w1)
	state.grid.items.w1.entry.quantity -= 1
	local line: any = { itemId = "Wood", quantity = 1 }
	local request = { kind = "deposit", itemId = "Wood", quantity = 1, chest = { new = { line } } }
	expect(translator.planStash(record, state, request).ok, "control")
	line.attributes = { roll = 3 }
	expect(translator.planStash(record, state, request).code == "bad-declaration", "deposit")
end)

add("stash: the gate takes 256 operations and refuses 257, and cannot reach the bulk half", function(s)
	for _, count in ipairs({ 256, 257 }) do
		local ids = 0
		local gate = s.gate.new({
			gridOwner = s.owner,
			gridInventory = s.GridInventory,
			defs = function(id: string): any
				return if id == "Pebble"
					then { Name = "Pebble", width = 1, height = 1, canRotate = false, maxStack = 999 }
					else nil
			end,
			newId = function(): string
				ids += 1
				return "g" .. ids
			end,
		})
		local p = {}
		gate.join(p)
		local take = {}
		for from = 1, count, 200 do
			local ops = {}
			for i = from, math.min(count, from + 199) do
				table.insert(take, { instanceId = "c" .. i, quantity = 1 })
				table.insert(ops, {
					op = "grant",
					instanceId = "c" .. i,
					itemId = "Pebble",
					quantity = 1,
					secured = false,
					location = "stash",
				})
			end
			local token, code, reason = gate.store.plan(p, ops)
			expect(token ~= nil, "setup: " .. tostring(code) .. " " .. tostring(reason))
			gate.store.commit(p, token)
		end
		local before = gate.store.record(p)
		local planned, code = gate.planStash(
			p,
			{ kind = "withdraw", itemId = "Pebble", quantity = count, chest = { take = take } }
		)
		expect((planned ~= nil) == (count == 256), count .. ": " .. tostring(code))
		expect(gate.store.record(p) == before, "a plan changes nothing")
		expect(gate.store.apply == nil and gate.store.bulk == nil, "no bulk half in the store of the gate")
	end
	local source = s.read("src/shared/Eldoria/InventoryGate.luau")
	expect(string.find(source, "MAX_BULK_OPS", 1, true) == nil, "the gate never asks for more")
	expect(
		string.find(s.read("src/server/EldoriaSurvivorCorePort.luau"), "store = newStore,", 1, true) ~= nil,
		"wiring"
	)
	expect(
		string.find(s.read("src/server/EldoriaSurvivorCorePort.luau"), "bulk = newBulk", 1, true) ~= nil,
		"Port only"
	)
end)

-- A stash import folds whole entries into the grown lines of their item, as Settlement.foldStacks does.
local function foldChange(grow: { any }, take: { any }): any
	return { grow = grow, take = take }
end

local function foldTargets(ops: { any }): string
	local out = {}
	for _, op in ipairs(ops) do
		if op.op == "merge" and op.intoInstanceId ~= nil and string.match(op.instanceId, "^t%d") == nil then
			table.insert(out, op.instanceId .. ">" .. op.intoInstanceId)
		end
	end
	return table.concat(out, " ")
end

add("stash import: a take folds into the first grown line of its item that is large enough", function(s)
	local record, translator, rules = stashWorld(
		s,
		{
			row("c1", "BanditCoin", 10, "stash"),
			row("c2", "BanditCoin", 10, "stash"),
			row("c3", "BanditCoin", 99, "stash"),
			row("c4", "BanditCoin", 99, "stash"),
			row("c5", "BanditCoin", 99, "stash"),
		} :: { any }
	)
	local bulk = s.IL.makeStashRules(rules, s.getItem)
	local function grow(a: number, b: number): { any }
		return { { instanceId = "c1", quantity = a }, { instanceId = "c2", quantity = b } }
	end
	local function take(...: string): { any }
		local list = {}
		for _, id in ipairs({ ... }) do
			table.insert(list, { instanceId = id, quantity = 99 })
		end
		return list
	end
	-- the last grown line is too small, the first one is not (and the other way round)
	for label, change in
		pairs({
			first = foldChange(grow(150, 20), take("c3")),
			last = foldChange(grow(20, 150), take("c3")),
		} :: { [string]: any })
	do
		local answer = translator.stashImport(record, change)
		expect(answer.ok, label .. " " .. tostring(answer.code))
		local into = if label == "first" then "c1" else "c2"
		expect(foldTargets(answer.ops) == "c3>" .. into, label .. " " .. foldTargets(answer.ops))
		local result = s.IL.apply(record, answer.ops, bulk, 2048)
		expect(result.ok, label .. " " .. tostring(result.code) .. " " .. tostring(result.reason))
	end
	-- two takes go into two different lines
	local answer = translator.stashImport(record, foldChange(grow(150, 150), take("c3", "c4")))
	expect(answer.ok, tostring(answer.code))
	expect(foldTargets(answer.ops) == "c3>c1 c4>c2", foldTargets(answer.ops))
	local result = s.IL.apply(record, answer.ops, bulk, 2048)
	expect(result.ok, tostring(result.code) .. " " .. tostring(result.reason))
	expect(
		string.match(stashText(result.record, "stash"), "^c1=160 c2=160 c5=99") ~= nil,
		stashText(result.record, "stash")
	)
	-- the second take no longer fits the rest of the first line, but the third does not fit anywhere
	local three = translator.stashImport(record, foldChange(grow(150, 150), take("c3", "c4", "c5")))
	expect(
		three.ok == false and three.code == "unaccounted-units",
		"three takes, room for two: " .. tostring(three.code)
	)
	-- a take larger than every single need
	local big = translator.stashImport(record, foldChange(grow(50, 60), take("c3")))
	expect(
		big.ok == false and big.code == "unaccounted-units",
		"larger than every need: " .. tostring(big.code)
	)
end)

add("stash import: a take folds only into a grown line with the same secured flag", function(s)
	local record, translator, rules = stashWorld(
		s,
		{
			row("c1", "BanditCoin", 10, "stash", nil, nil, true),
			row("c2", "BanditCoin", 10, "stash"),
			row("c3", "BanditCoin", 99, "stash"),
			row("c4", "BanditCoin", 99, "stash", nil, nil, true),
		} :: { any }
	)
	local bulk = s.IL.makeStashRules(rules, s.getItem)
	local function change(a: number, b: number, id: string): any
		return foldChange(
			{ { instanceId = "c1", quantity = a }, { instanceId = "c2", quantity = b } },
			{ { instanceId = id, quantity = 99 } }
		)
	end
	local plain = translator.stashImport(record, change(150, 150, "c3"))
	expect(
		plain.ok and foldTargets(plain.ops) == "c3>c2",
		"plain take into the plain line: " .. foldTargets(plain.ops or {})
	)
	local secured = translator.stashImport(record, change(150, 150, "c4"))
	expect(secured.ok and foldTargets(secured.ops) == "c4>c1", "secured take into the secured line")
	for _, run in ipairs({ plain, secured }) do
		local result = s.IL.apply(record, run.ops, bulk, 2048)
		expect(result.ok, tostring(result.code) .. " " .. tostring(result.reason))
	end
	local none = translator.stashImport(record, change(150, 20, "c3"))
	expect(
		none.ok == false and none.code == "unaccounted-units",
		"no plain line is large enough: " .. tostring(none.code)
	)
	local other = translator.stashImport(record, change(20, 150, "c4"))
	expect(other.ok == false and other.code == "unaccounted-units", "no secured line is large enough")
end)

add("stash import: Settlement.import on a nearly full chest is accepted by the ledger", function(s)
	local MAX = s.Settlement.MAX_STACKS
	for label, firstQuantity in pairs({ topUpFirst = 50, topUpBoth = 98 } :: { [string]: number }) do
		local instances, grants = {}, {}
		for i = 1, MAX do
			local quantity = if i == 1 then firstQuantity elseif i == 2 then 98 - (firstQuantity - 50) else 99
			table.insert(
				instances,
				{ instanceId = "c" .. i, itemId = "BanditCoin", quantity = quantity, secured = true }
			)
			if i > 1 then
				table.insert(grants, {
					op = "grant",
					instanceId = "c" .. i,
					itemId = "BanditCoin",
					quantity = quantity,
					secured = true,
					location = "stash",
				})
			end
		end
		local record, translator, rules =
			stashWorld(s, { row("c1", "BanditCoin", firstQuantity, "stash", nil, nil, true) } :: { any })
		local bulk = s.IL.makeStashRules(rules, s.getItem)
		local made = s.IL.apply(record, grants, bulk, 2048)
		expect(made.ok, label .. " setup: " .. tostring(made.code) .. " " .. tostring(made.reason))
		local section = {
			SchemaVersion = 1,
			revision = 0,
			workbenchLevel = 1,
			stash = { capacity = 20, overflow = true, instances = instances },
			ledger = {},
		}
		-- one arriving weapon pushes the chest over its limit; the coins that come with it top up the partial
		-- stacks, and the surplus stack is folded into the first one
		local arrived = s.Settlement.import(
			section,
			{ BanditCoin = 50, IronSword = 1 },
			"op-" .. label,
			s.getItem,
			{ IronSword = { { roll = 3 } } }
		)
		expect(arrived.ok, label .. " import: " .. tostring(arrived.reason))
		local after = arrived.section.stash.instances
		expect(#after == MAX, label .. " stacks: " .. #after)
		local change = s.Settlement.changeOf(section.stash.instances, after)
		expect(#change.take == 1 and #change.grow == 2, label .. " shape")
		local answer = translator.stashImport(made.record, change)
		expect(answer.ok, label .. " translator: " .. tostring(answer.code))
		local result = s.IL.apply(made.record, answer.ops, bulk, 2048)
		expect(result.ok, label .. " apply: " .. tostring(result.code) .. " " .. tostring(result.reason))
		local units = 0
		for _, entry in ipairs(result.record.entries) do
			if entry.itemId == "BanditCoin" then
				units += entry.quantity
			end
		end
		local expected = 0
		for _, inst in ipairs(after) do
			if inst.itemId == "BanditCoin" then
				expected += inst.quantity
			end
		end
		expect(units == expected and #result.record.entries == MAX, label .. " the chest matches the section")
	end
end)

return cases
