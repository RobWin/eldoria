--!strict
-- Tests for src/server/CampRecord.luau (issue #131; pure, UNWIRED, no save write). Subject:
-- { CR, Settlement, Hideout, CD, DR, getItem, read, listAll }.
type Case = { name: string, run: (any) -> () }

local function expect(condition: boolean, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "CampRecord: " .. name, run = run })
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

-- NaN equals NaN here (unknown v1 fields may hold NaN).
local function deepEqual(a: any, b: any): boolean
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b or (a ~= a and b ~= b)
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

local function sharesTable(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	if rawequal(a, b) then
		return true
	end
	for k, v in pairs(a) do
		if sharesTable(v, b[k]) then
			return true
		end
	end
	return false
end

local ITEMS = { "Wood", "Stone", "Herb" }
local POLICY = { securedItems = { Wood = true, Stone = true, Herb = true } }

local function fresh(s: any): any
	return s.Settlement.normalize(nil)
end

local function inst(i: number, itemId: string, quantity: number, secured: boolean): any
	return { instanceId = "stash-op" .. i .. "-1", itemId = itemId, quantity = quantity, secured = secured }
end

local function twentyStacks(s: any): any
	local section = fresh(s)
	section.revision = 7
	for i = 1, 20 do
		table.insert(section.stash.instances, inst(i, ITEMS[(i % 3) + 1], i * 3, i % 4 ~= 0))
	end
	table.insert(section.ledger, {
		opId = "op1",
		kind = "deposit",
		itemId = "Wood",
		quantity = 5,
		expectedRevision = 6,
		ok = true,
		revisionAfter = 7,
	})
	return section
end

local function migrate(s: any, section: any): any
	local r = s.CR.fromSettlement(s.Settlement, section)
	expect(
		r.ok == true and type(r.camp) == "table",
		"migration failed: " .. tostring(r.code) .. " " .. tostring(r.detail)
	)
	return r.camp
end

local function roundTrip(s: any, section: any): any
	local before = deepCopy(section)
	local camp = migrate(s, section)
	expect(deepEqual(section, before), "input was mutated")
	expect(not sharesTable(section, camp), "camp shares a table with the input")
	expect(s.CR.checkInvariant(camp, section), "invariant must hold")
	local back = s.CR.toSettlement(s.Settlement, camp)
	expect(back.ok == true, "toSettlement failed: " .. tostring(back.code) .. " " .. tostring(back.detail))
	expect(deepEqual(back.section, section), "round trip differs")
	expect(not sharesTable(back.section, camp), "section shares a table with the camp")
	return camp
end

local function rejected(r: any, code: string?)
	expect(r.ok == false and r.camp == nil and r.quarantine == true, "must quarantine without a camp")
	if code ~= nil then
		expect(r.code == code, "expected code " .. code .. ", got " .. tostring(r.code))
	end
end

-- Table nesting `n` levels deep (n tables, the innermost holds a scalar).
local function chain(n: number): any
	local node: any = { x = 1 }
	for _ = 2, n do
		node = { n = node }
	end
	return node
end

-- Visits as Settlement's bounded walk counts them (every table and every scalar value).
local function countVisits(value: any): number
	local n = 1
	if type(value) == "table" then
		for _, v in pairs(value) do
			n += countVisits(v)
		end
	end
	return n
end

add("20-stack fixture with mixed secured flags round trips and keeps every item", function(s)
	local section = twentyStacks(s)
	local camp = roundTrip(s, section)
	expect(camp.schema == 1 and camp.level == 1 and camp.revision == 7, "header")
	expect(
		camp.stash.tierId == "stash.t1" and camp.stash.capacity == 20 and camp.stash.overflow == nil,
		"stash"
	)
	expect(#camp.stash.instances == 20, "20 stacks")
	local secured, loose = 0, 0
	for _, i in ipairs(camp.stash.instances) do
		if i.secured then
			secured += 1
		else
			loose += 1
		end
	end
	expect(secured == 15 and loose == 5, "secured=false is preserved")
	expect(camp.upgrades["camp.workbench.1"].source == "settlement-v1", "workbench 1 owned")
	expect(camp.placed == nil and camp.land == nil and camp.stash.tabs == nil, "no placed, land or tabs")
end)

add("unknown fields, including colliding names, survive at all four levels", function(s)
	local section = twentyStacks(s)
	section.level, section.upgrades, section.schema, section.legacy, section.tierId = "s", "s", "s", "s", "s"
	section.stash.tierId, section.stash.level, section.stash.upgrades, section.stash.tabs = "t", "t", "t", "t"
	section.stash.schema, section.stash.legacy = "t", "t"
	section.stash.instances[1].schema, section.stash.instances[1].level = "i", "i"
	section.ledger[1].upgrades, section.ledger[1].legacy = "l", "l"
	section.ledger[1].extra = { first = 1, nested = { second = 3 } }
	local camp = roundTrip(s, section)
	expect(camp.level == 1 and camp.schema == 1, "camp level and schema are the camp's own")
	expect(
		camp.legacy.section.level == "s" and camp.legacy.section.schema == "s",
		"section unknowns in legacy"
	)
	expect(camp.legacy.stash.tierId == "t" and camp.legacy.stash.upgrades == "t", "stash unknowns in legacy")
	expect(camp.stash.tierId == "stash.t1", "tier id not overwritten")
	expect(
		camp.stash.instances[1].schema == "i" and camp.ledger[1].upgrades == "l",
		"instance and ledger unknowns stay"
	)
end)

add("NaN in an unknown field does not quarantine", function(s)
	local section = twentyStacks(s)
	section.nan = 0 / 0
	section.stash.instances[2].nan = 0 / 0
	roundTrip(s, section)
end)

add("overflow above capacity (import) and at or below capacity round trip", function(s)
	local imported = s.Settlement.import(fresh(s), { Wood = 99 * 25 }, "imp1", s.getItem)
	expect(imported.ok == true, "import")
	expect(
		#imported.section.stash.instances > 20 and imported.section.stash.overflow == true,
		"over 20 stacks"
	)
	local camp = roundTrip(s, imported.section)
	expect(
		camp.stash.overflow == true and #camp.stash.instances == #imported.section.stash.instances,
		"overflow kept"
	)

	local atCapacity = fresh(s)
	atCapacity.stash.overflow = true
	for i = 1, 3 do
		table.insert(atCapacity.stash.instances, inst(i, "Wood", 5, true))
	end
	expect(s.Settlement.validate(atCapacity), "v1 allows overflow below capacity")
	expect(roundTrip(s, atCapacity).stash.overflow == true, "overflow flag preserved below capacity")

	local exactly = fresh(s)
	exactly.stash.overflow = true
	for i = 1, 20 do
		table.insert(exactly.stash.instances, inst(i, "Stone", 1, true))
	end
	roundTrip(s, exactly)

	local capped = fresh(s)
	capped.stash.overflow = true
	for i = 1, 1000 do
		table.insert(capped.stash.instances, inst(i, "Herb", 1, true))
	end
	expect(s.Settlement.validate(capped), "1000 stacks are legal with overflow")
	roundTrip(s, capped)
end)

add("stacks above maxStack are legal and kept", function(s)
	local section = fresh(s)
	table.insert(section.stash.instances, inst(1, "Wood", 5000, true))
	expect(roundTrip(s, section).stash.instances[1].quantity == 5000, "quantity kept")
end)

add("workbench levels 1, 2 and 3 map to contiguous upgrades", function(s)
	local inv: any = { Wood = 100, Stone = 100, Herb = 100, BanditCoin = 100 }
	local section = fresh(s)
	for level = 1, 3 do
		if level > 1 then
			local r = s.Settlement.upgrade(
				inv,
				section,
				{ opId = "up" .. level, expectedRevision = section.revision }
			)
			expect(r.ok == true, "upgrade " .. level)
			inv, section = r.inventory, r.section
		end
		local camp = roundTrip(s, section)
		local count = 0
		for id, entry in pairs(camp.upgrades) do
			count += 1
			expect(
				entry.source == "settlement-v1" and string.match(id, "^camp%.workbench%.%d$") ~= nil,
				"entry " .. id
			)
		end
		expect(count == level and camp.upgrades["camp.workbench." .. level] ~= nil, "workbench 1.." .. level)
		expect(camp.level == 1, "camp level stays 1")
	end
end)

add("ledger with an import entry and a reused opId across kinds round trips", function(s)
	local dep = s.Settlement.deposit(
		{ Wood = 10 },
		fresh(s),
		{ opId = "same", expectedRevision = 0, itemId = "Wood", quantity = 4 },
		s.getItem,
		POLICY
	)
	expect(dep.ok == true, "deposit")
	local imp = s.Settlement.import(dep.section, { Stone = 7 }, "same", s.getItem)
	expect(imp.ok == true and imp.replayed == false, "import may reuse the opId of another kind")
	expect(#imp.section.ledger == 2 and imp.section.ledger[2].kind == "import", "ledger holds both")
	roundTrip(s, imp.section)
end)

add("maximum legal v1 section (16384 visits, table depth 12) migrates and returns", function(s)
	local section = fresh(s)
	section.workbenchLevel = 3
	section.deepA = chain(11)
	section.stash.deepB = chain(10)
	for i = 1, 3 do
		table.insert(section.stash.instances, inst(i, "Wood", 1, true))
	end
	section.stash.instances[1].deepC = chain(8)
	local pad: { number } = {}
	section.pad = pad
	local base = countVisits(section)
	for _ = 1, 16384 - base do
		table.insert(pad, 1)
	end
	expect(countVisits(section) == 16384, "exactly 16384 visits, got " .. countVisits(section))
	local valid, why = s.Settlement.validate(section)
	expect(valid, "v1 accepts the maximum: " .. tostring(why))
	roundTrip(s, section)
	table.insert(pad, 1)
	expect(not s.Settlement.validate(section), "one visit more is v1-illegal")
	rejected(s.CR.fromSettlement(s.Settlement, section), "malformed-section")
end)

add("maximum depth alone (v1 depth 12) and 1000 instances with 32 ledger entries migrate", function(s)
	local section = fresh(s)
	section.deep = chain(11)
	roundTrip(s, section)
	local big = fresh(s)
	big.stash.overflow = true
	for i = 1, 1000 do
		table.insert(big.stash.instances, inst(i, "Wood", i, i % 2 == 0))
	end
	for i = 1, 32 do
		table.insert(big.ledger, {
			opId = "op" .. i,
			kind = "deposit",
			itemId = "Wood",
			quantity = 1,
			expectedRevision = i - 1,
			ok = true,
			revisionAfter = i,
		})
	end
	roundTrip(s, big)
end)

add("instance ids are not capped at 64 characters", function(s)
	local section = fresh(s)
	table.insert(
		section.stash.instances,
		{ instanceId = string.rep("x", 200), itemId = "Wood", quantity = 1, secured = true }
	)
	roundTrip(s, section)
end)

add("negatives quarantine and return no camp", function(s)
	local function mutated(change: (any) -> ()): any
		local section = twentyStacks(s)
		change(section)
		return s.CR.fromSettlement(s.Settlement, section)
	end
	rejected(
		mutated(function(x)
			x.stash.instances[2].instanceId = x.stash.instances[1].instanceId
		end),
		"malformed-section"
	)
	rejected(
		mutated(function(x)
			x.stash.instances[1].quantity = -1
		end),
		"malformed-section"
	)
	rejected(
		mutated(function(x)
			x.stash.instances[1].quantity = 0 / 0
		end),
		"malformed-section"
	)
	rejected(
		mutated(function(x)
			x.stash.instances[1].quantity = 1.5
		end),
		"malformed-section"
	)
	rejected(
		mutated(function(x)
			x.stash.instances[1].secured = "yes"
		end),
		"malformed-section"
	)
	rejected(
		mutated(function(x)
			table.insert(x.stash.instances, inst(99, "Wood", 1, true))
		end),
		"malformed-section"
	)
	rejected(
		mutated(function(x)
			for i = 2, 33 do
				table.insert(x.ledger, { opId = "o" .. i, kind = "deposit", expectedRevision = 0 })
			end
		end),
		"malformed-section"
	)
	rejected(
		mutated(function(x)
			x.SchemaVersion = 2
		end),
		"unsupported-version"
	)
	rejected(
		mutated(function(x)
			x.SchemaVersion = nil
		end),
		"unsupported-version"
	)
	rejected(
		mutated(function(x)
			x.cycle = x
		end),
		"malformed-section"
	)
	rejected(
		mutated(function(x)
			x.stash.instances[1].back = x.stash
		end),
		"malformed-section"
	)
	rejected(s.CR.fromSettlement(s.Settlement, nil), "malformed-section")
	rejected(s.CR.fromSettlement(s.Settlement, "x"), "malformed-section")
end)

add("checkInvariant rejects a damaged camp with a stable code", function(s)
	local function check(change: (any) -> (), code: string)
		local camp = deepCopy(migrate(s, twentyStacks(s)))
		change(camp)
		local ok, got = s.CR.checkInvariant(camp)
		expect(ok == false and got == code, "expected " .. code .. ", got " .. tostring(got))
		local back = s.CR.toSettlement(s.Settlement, camp)
		expect(back.ok == false and back.section == nil, "toSettlement must refuse too")
	end
	check(function(c)
		c.stash.instances[2].instanceId = c.stash.instances[1].instanceId
	end, "duplicate-instance")
	check(function(c)
		c.stash.instances[1].quantity = -4
	end, "bad-quantity")
	check(function(c)
		c.stash.instances[1].quantity = 0 / 0
	end, "bad-quantity")
	check(function(c)
		c.stash.instances[1].quantity = 2.5
	end, "bad-quantity")
	check(function(c)
		c.stash.instances[1].quantity = 1000000001
	end, "bad-quantity")
	check(function(c)
		c.stash.instances[1].secured = nil
	end, "malformed-instance")
	check(function(c)
		table.insert(c.stash.instances, inst(99, "Wood", 1, true))
	end, "over-capacity")
	check(function(c)
		for i = 1, 33 do
			c.ledger[i] = { opId = "o" .. i, kind = "deposit", expectedRevision = 0 }
		end
	end, "ledger-too-long")
	check(function(c)
		c.schema = 2
	end, "unsupported-version")
	check(function(c)
		c.upgrades["camp.workbench.3"] = { source = "settlement-v1" }
	end, "workbench-gap")
	check(function(c)
		c.upgrades["camp.workbench.1"] = nil
		c.upgrades["camp.workbench.2"] = {}
	end, "workbench-gap")
	check(function(c)
		c.cycle = c
	end, "walk-bound")
	check(function(c)
		c.stash.overflow = false
	end, "malformed-camp")
end)

add("checkInvariant against a source detects item changes", function(s)
	local section = twentyStacks(s)
	local function check(change: (any) -> ())
		local camp = deepCopy(migrate(s, section))
		change(camp)
		local ok, code = s.CR.checkInvariant(camp, section)
		expect(ok == false and code == "source-mismatch", "expected source-mismatch, got " .. tostring(code))
	end
	check(function(c)
		c.stash.instances[1].quantity += 1
	end)
	check(function(c)
		c.stash.instances[1].itemId = "Herb"
		c.stash.instances[1].quantity = section.stash.instances[1].quantity
	end)
	check(function(c)
		c.stash.instances[3].secured = not c.stash.instances[3].secured
	end)
	check(function(c)
		c.stash.instances[1].instanceId = "other"
	end)
	check(function(c)
		table.remove(c.stash.instances)
	end)
	check(function(c)
		c.revision += 1
	end)
	check(function(c)
		c.upgrades["camp.workbench.2"] = { source = "settlement-v1" }
	end)
	check(function(c)
		c.ledger[1].opId = "different"
	end)
end)

add("toSettlement refuses what v1 cannot hold instead of dropping it", function(s)
	local function refused(change: (any) -> ())
		local camp = deepCopy(migrate(s, twentyStacks(s)))
		change(camp)
		local back = s.CR.toSettlement(s.Settlement, camp)
		expect(
			back.ok == false and back.section == nil and back.code == "not-representable-v1",
			"expected not-representable-v1, got " .. tostring(back.code)
		)
	end
	refused(function(c)
		c.level = 2
	end)
	refused(function(c)
		c.upgrades["camp.level.2"] = { source = "settlement-v1" }
	end)
	refused(function(c)
		c.upgrades["camp.workbench.1"].extra = true
	end)
	refused(function(c)
		c.upgrades["camp.workbench.1"].source = "bought"
	end)
	refused(function(c)
		c.upgrades = {}
	end)
	refused(function(c)
		for i = 1, 4 do
			c.upgrades["camp.workbench." .. i] = { source = "settlement-v1" }
		end
	end)
	refused(function(c)
		c.placed = {}
	end)
	refused(function(c)
		c.stash.tabs = {}
	end)
	refused(function(c)
		c.stash.tierId = "stash.t2"
	end)
	refused(function(c)
		c.legacy.section.revision = 99
	end)
	refused(function(c)
		c.legacy.stash.capacity = 99
	end)
	refused(function(c)
		c.legacy.other = {}
	end)
	refused(function(c)
		c.legacy.section = "x"
	end)
end)

add("a camp without legacy tables still converts back", function(s)
	local camp = deepCopy(migrate(s, twentyStacks(s)))
	camp.legacy = nil
	expect(s.CR.toSettlement(s.Settlement, camp).ok == true, "no legacy is fine")
end)

-- Seeded fuzz: real Settlement operations with an injected RNG, then round trip and conservation.
local function lcg(seed: number): (number) -> number
	local state = seed
	return function(n: number): number
		state = (state * 1103515245 + 12345) % 2147483648
		return (state // 65536) % n + 1
	end
end

local function totals(inv: any, section: any): { [string]: number }
	local out: { [string]: number } = table.clone(inv)
	for _, i in ipairs(section.stash.instances) do
		out[i.itemId] = (out[i.itemId] or 0) + i.quantity
	end
	return out
end

add("seeded fuzz: real operations, round trip and item conservation", function(s)
	local costs: any = s.Settlement.UPGRADE_COSTS
	for seed = 1, 12 do
		local roll = lcg(seed * 7919)
		local inv: any = { Wood = 300, Stone = 300, Herb = 300, BanditCoin = 300 }
		local section = fresh(s)
		local expected = totals(inv, section)
		local nextOp = 0
		for _ = 1, 80 do
			nextOp += 1
			local opId = "f" .. seed .. "-" .. nextOp
			local item = ITEMS[roll(3)]
			local kind = roll(10)
			local result: any
			local imported: any = nil
			if kind <= 4 then
				result = s.Settlement.deposit(
					inv,
					section,
					{ opId = opId, expectedRevision = section.revision, itemId = item, quantity = roll(150) },
					s.getItem,
					POLICY
				)
			elseif kind <= 7 then
				result = s.Settlement.withdraw(
					inv,
					section,
					{ opId = opId, expectedRevision = section.revision, itemId = item, quantity = roll(150) },
					s.getItem
				)
			elseif kind <= 8 then
				imported = { [item] = roll(2500) }
				result = s.Settlement.import(section, imported, opId, s.getItem)
			else
				local cost = costs[section.workbenchLevel]
				result =
					s.Settlement.upgrade(inv, section, { opId = opId, expectedRevision = section.revision })
				if result.ok and cost then
					for id, n in pairs(cost) do
						expected[id] = (expected[id] or 0) - n
					end
				end
			end
			if result.ok then
				section = result.section
				inv = result.inventory or inv
				if imported then
					for id, n in pairs(imported) do
						expected[id] = (expected[id] or 0) + n
					end
				end
			end
			local camp = migrate(s, section)
			local back = s.CR.toSettlement(s.Settlement, camp)
			expect(back.ok == true and deepEqual(back.section, section), "seed " .. seed .. ": round trip")
			expect(s.CR.checkInvariant(camp, section), "seed " .. seed .. ": invariant")
			local campTotals: { [string]: number } = {}
			for _, i in ipairs(camp.stash.instances) do
				campTotals[i.itemId] = (campTotals[i.itemId] or 0) + i.quantity
			end
			local fromSection = totals({}, section)
			for _, id in ipairs(ITEMS) do
				expect(
					(campTotals[id] or 0) == (fromSection[id] or 0),
					"seed " .. seed .. ": stash total of " .. id
				)
				local have = totals(inv, section)[id] or 0
				expect(have == (expected[id] or 0), "seed " .. seed .. ": conservation of " .. id)
			end
		end
	end
end)

-- A hideout state bought step by step up to `stage`.
local function boughtHideout(s: any, stage: string): any
	local state = s.Hideout.new()
	for i = 2, table.find(s.Hideout.STAGES, stage) :: number do
		local result = s.Hideout.plan(
			state,
			{ opId = "buy" .. i, expectedRevision = state.revision, toStage = s.Hideout.STAGES[i] }
		)
		expect(result.ok, "buy " .. s.Hideout.STAGES[i])
		state = result.state
	end
	return state
end

-- A section whose capacity fits the stage, with `count` stacks.
local function stageSection(s: any, stage: string, count: number): any
	local section = fresh(s)
	local w, h = s.Hideout.grid(stage)
	if w ~= nil then
		section.stash.capacity = s.Settlement.gridCapacity(w, h)
	end
	for i = 1, count do
		table.insert(section.stash.instances, inst(i, ITEMS[(i % 3) + 1], i, i % 4 ~= 0))
	end
	return section
end

local function hideoutTrip(s: any, section: any, state: any): any
	local sectionBefore, stateBefore = deepCopy(section), deepCopy(state)
	local made = s.CR.fromSettlement(s.Settlement, section, s.Hideout, state)
	expect(made.ok == true, "from: " .. tostring(made.code) .. " " .. tostring(made.detail))
	expect(not sharesTable(made.camp.hideout, state), "camp shares a table with the state")
	expect(s.CR.checkInvariant(made.camp, section, s.Hideout), "invariant")
	local back = s.CR.toSettlement(s.Settlement, made.camp, s.Hideout)
	expect(back.ok == true, "to: " .. tostring(back.code) .. " " .. tostring(back.detail))
	expect(deepEqual(back.section, section) and deepEqual(back.hideout, state), "round trip differs")
	expect(not sharesTable(back.hideout, made.camp.hideout), "result shares a table with the camp")
	expect(deepEqual(section, sectionBefore) and deepEqual(state, stateBefore), "input was mutated")
	return made.camp
end

add("each hideout stage round trips with its capacity; the house holds 360 stacks", function(s)
	for stage, capacity in pairs({ campfire = 150, tent = 240, house = 360 }) do
		local state = boughtHideout(s, stage)
		local camp = hideoutTrip(s, stageSection(s, stage, capacity), state)
		expect(camp.schema == 1 and camp.stash.tierId == "stash.t1", stage .. ": no new version or tier")
		expect(camp.stash.capacity == capacity and #camp.stash.instances == capacity, stage .. ": capacity")
		expect(deepEqual(camp.hideout, state), stage .. ": state stored")
	end
	local over = stageSection(s, "house", 361)
	rejected(
		s.CR.fromSettlement(s.Settlement, over, s.Hideout, boughtHideout(s, "house")),
		"malformed-section"
	)
	over.stash.overflow = true
	hideoutTrip(s, over, boughtHideout(s, "house"))
end)

add("a house raised by an import (revision 1, empty ledger) round trips", function(s)
	hideoutTrip(s, stageSection(s, "house", 30), { stage = "house", revision = 1, ledger = {} })
end)

add("a new hideout is stored as an absent field; an explicit one reads the same", function(s)
	expect(hideoutTrip(s, twentyStacks(s), s.Hideout.new()).hideout == nil, "absent is canonical")
	local camp = migrate(s, twentyStacks(s))
	expect(camp.hideout == nil and s.CR.checkInvariant(camp, nil, s.Hideout), "old record is valid")
	local back = s.CR.toSettlement(s.Settlement, camp, s.Hideout)
	expect(back.ok and deepEqual(back.hideout, s.Hideout.new()), "absent reads as new")
	expect(s.CR.toSettlement(s.Settlement, camp).hideout == nil, "without the module nothing is invented")
	camp.hideout = s.Hideout.new()
	local explicit = s.CR.toSettlement(s.Settlement, camp, s.Hideout)
	expect(deepEqual(explicit, back), "explicit reads as absent")
	local again = s.CR.fromSettlement(s.Settlement, explicit.section, s.Hideout, explicit.hideout)
	expect(again.ok and again.camp.hideout == nil, "written back in the canonical form")
end)

add("stage none keeps the free capacity rule, also with a revision", function(s)
	local section = fresh(s)
	section.stash.capacity = 77
	hideoutTrip(s, section, s.Hideout.new())
	hideoutTrip(s, section, { stage = "none", revision = 3, ledger = {} })
end)

add("a broken hideout or a capacity that does not fit the stage is refused everywhere", function(s)
	local function refused(code: string, change: (any, any) -> ())
		local section, state = stageSection(s, "tent", 5), boughtHideout(s, "tent")
		local camp = hideoutTrip(s, section, state)
		change(camp.hideout, camp.stash)
		change(state, section.stash)
		local ok, got = s.CR.checkInvariant(camp, nil, s.Hideout)
		expect(ok == false and got == code, "expected " .. code .. ", got " .. tostring(got))
		local back = s.CR.toSettlement(s.Settlement, camp, s.Hideout)
		expect(back.section == nil and back.hideout == nil, "toSettlement returns nothing")
		expect(back.ok == false and back.code == code and back.quarantine == true, "toSettlement refuses")
		rejected(s.CR.fromSettlement(s.Settlement, section, s.Hideout, state), code)
	end
	refused("malformed-hideout", function(state)
		state.stage = "castle"
	end)
	refused("malformed-hideout", function(state)
		state.revision = -1
	end)
	refused("malformed-hideout", function(state)
		state.plot = "plot-1"
	end)
	refused("malformed-hideout", function(state)
		state.ledger[1].extra = true
	end)
	refused("malformed-hideout", function(state)
		state.ledger[2].opId = state.ledger[1].opId
	end)
	refused("malformed-hideout", function(state)
		state.ledger = nil
	end)
	refused("hideout-capacity", function(_, stash)
		stash.capacity = 360
	end)
	refused("hideout-capacity", function(state)
		state.stage = "house"
	end)
	local cyclic: any = boughtHideout(s, "tent")
	cyclic.self = cyclic
	rejected(
		s.CR.fromSettlement(s.Settlement, stageSection(s, "tent", 1), s.Hideout, cyclic),
		"malformed-hideout"
	)
	rejected(s.CR.fromSettlement(s.Settlement, fresh(s), s.Hideout, false), "malformed-hideout")
end)

add("a hideout without the module fails closed and is not called a data defect", function(s)
	local section, state = stageSection(s, "tent", 5), boughtHideout(s, "tent")
	local camp = hideoutTrip(s, section, state)
	local ok, code = s.CR.checkInvariant(camp)
	expect(ok == false and code == "hideout-unavailable", "checkInvariant: " .. tostring(code))
	local results: { [string]: any } = {
		from = s.CR.fromSettlement(s.Settlement, section, nil, state),
		to = s.CR.toSettlement(s.Settlement, camp),
	}
	for name, result in pairs(results) do
		expect(result.ok == false and result.code == "hideout-unavailable", name .. ": code")
		expect(result.quarantine == false, name .. ": the data is not to blame")
		expect(result.camp == nil and result.section == nil, name .. ": no result")
	end
end)

add("the largest v1 section with a full hideout ledger fits and leaves the spare unchanged", function(s)
	local section = stageSection(s, "house", 360)
	section.workbenchLevel = 3
	local pad: { number } = {}
	section.pad = pad
	for _ = 1, 16384 - countVisits(section) do
		table.insert(pad, 1)
	end
	expect(countVisits(section) == 16384 and s.Settlement.validate(section), "largest legal section")
	local limit = s.Hideout.LEDGER_LIMIT
	local state: any = { stage = "house", revision = limit, ledger = {} }
	for i = 1, limit do
		local opId = string.format("%0" .. s.Hideout.MAX_OP_ID_LENGTH .. "d", i)
		table.insert(state.ledger, { opId = opId, toStage = "house", expectedRevision = i - 1 })
	end
	local camp = hideoutTrip(s, section, state)
	expect(countVisits(state) == s.CR.HIDEOUT_VISITS, "the budget share is a full hideout")
	local spare = s.CR.MAX_WALK_VISITS - countVisits(camp)
	camp.hideout = nil
	expect(spare == 16384 + 64 - countVisits(camp), "same spare as without a hideout")
end)

add("produced workbench and tier ids exist in the camp definitions", function(s)
	local set = s.CD.build(s.DR, s.getItem)
	expect(set ~= nil, "camp definitions build")
	expect(set.byId[s.CR.TIER_ID] ~= nil, "tier id exists")
	local camp = migrate(
		s,
		(function()
			local section = fresh(s)
			section.workbenchLevel = 3
			return section
		end)()
	)
	for id in pairs(camp.upgrades) do
		expect(set.byId[id] ~= nil and set.byId[id].kind == "workbench", id .. " exists as a workbench")
	end
	expect(
		set.byId[camp.stash.tierId] ~= nil and camp.stash.tierId == set.stashTiers[1].id,
		"tier is the first one"
	)
end)

add("source guard: CampRecord is pure and referenced only by CampOps in src", function(s)
	local text = s.read("src/server/CampRecord.luau")
	expect(string.find(text, "require(", 1, true) == nil, "no require")
	expect(
		string.find(text, "game:", 1, true) == nil and string.find(text, "GetService", 1, true) == nil,
		"no services"
	)
	expect(string.find(text, "DataStore", 1, true) == nil, "no persistence")
	expect(string.find(text, "CampDefs", 1, true) == nil, "does not mention CampDefs")
	for _, path in ipairs(s.listAll("src")) do
		-- CampOps (#132) names it in its header; it gets the module injected.
		if path ~= "src/server/CampRecord.luau" and path ~= "src/server/CampOps.luau" then
			expect(string.find(s.read(path), "CampRecord", 1, true) == nil, path .. " mentions CampRecord")
		end
	end
end)

return cases
