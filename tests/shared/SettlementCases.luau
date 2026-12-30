--!strict
-- Tests for src/shared/Eldoria/Settlement.luau (pure, unwired stash + first upgrade, issue #2).
-- Subject: { settlement = Settlement, schema = InventorySchema, getItem = ItemData.Get }.
type Case = { name: string, run: (any) -> () }

local function snapshot(value: any): string
	-- Order-independent structural dump for deep equality checks.
	if type(value) ~= "table" then
		return tostring(value)
	end
	local keys = {}
	for k in pairs(value) do
		table.insert(keys, k)
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	local parts = {}
	for _, k in ipairs(keys) do
		table.insert(parts, tostring(k) .. "=" .. snapshot(value[k]))
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function same(a: any, b: any, message: string)
	assert(snapshot(a) == snapshot(b), message .. "\n  got:  " .. snapshot(a) .. "\n  want: " .. snapshot(b))
end

local function fresh(ctx: any): any
	return ctx.settlement.normalize(nil)
end

local ALL = { securedItems = { Wood = true, Stone = true, Herb = true, IronSword = true } }

local function req(opId: string, revision: number, itemId: string?, quantity: number?): any
	return { opId = opId, expectedRevision = revision, itemId = itemId, quantity = quantity }
end

local function deposit(ctx: any, inv: any, section: any, r: any, policy: any?): any
	return ctx.settlement.deposit(inv, section, r, ctx.getItem, if policy == nil then ALL else policy)
end

local function withInstances(ctx: any, instances: { any }): any
	local section = fresh(ctx)
	section.stash.instances = instances
	return section
end

local function expectFail(result: any, reason: string)
	assert(result.ok == false, "expected failure " .. reason .. ", got ok")
	assert(result.reason == reason, "expected reason " .. reason .. ", got " .. tostring(result.reason))
end

-- `marked` IronSword units with attributes, then `count` plain entries of `quantity` itemId.
local function content(ctx: any, marked: number, itemId: string, quantity: number, count: number): any
	local entries: { any } = {}
	for i = 1, marked do
		entries[i] = {
			instanceId = "m" .. i,
			itemId = "IronSword",
			quantity = 1,
			attributes = { roll = i, x = { a = 1 } },
		}
	end
	for _ = 1, count do
		table.insert(entries, { instanceId = "p" .. #entries, itemId = itemId, quantity = quantity })
	end
	return ctx.settlement.withContent(fresh(ctx), entries)
end

-- marked entries, all entries, units per item
local function tally(section: any): (number, number, { [string]: number })
	local marked, units = 0, {}
	for _, inst in ipairs(section.stash.instances) do
		units[inst.itemId] = (units[inst.itemId] or 0) + inst.quantity
		if inst.unique then
			marked += 1
			assert(inst.quantity == 1, "a marked stack stays one unit")
		end
	end
	return marked, #section.stash.instances, units
end

local cases: { Case } = {
	{
		name = "Settlement marked stacks: content keeps the mark, change.new carries the attributes",
		run = function(ctx)
			local s = ctx.settlement
			local base = content(ctx, 1, "Wood", 5, 1)
			assert(
				base.stash.instances[1].unique == true and base.stash.instances[1].attributes == nil,
				"mark"
			)
			assert(base.stash.instances[2].unique == nil, "no mark")
			local units = { IronSword = { { roll = 7 } } }
			local before = snapshot(units)
			local r = s.import(base, { IronSword = 2, Wood = 1 }, "a", ctx.getItem, units)
			assert(r.ok, tostring(r.reason))
			same(s.changeOf(base.stash.instances, r.section.stash.instances), {
				grow = { { instanceId = base.stash.instances[2].instanceId, quantity = 1 } },
				new = {
					{ itemId = "IronSword", quantity = 1, attributes = { roll = 7 } },
					{ itemId = "IronSword", quantity = 1 },
				} :: { any },
				take = {},
			}, "change")
			assert(snapshot(units) == before, "input untouched")
			expectFail(
				s.import(base, { IronSword = 1 }, "b", ctx.getItem, { Wood = { {} } }),
				"malformed-units"
			)
			expectFail(
				s.import(base, { Wood = 1 }, "b", ctx.getItem, { Wood = { { roll = 1 } } }),
				"malformed-units"
			)
			expectFail(
				s.import(
					base,
					{ IronSword = 1 },
					"b",
					ctx.getItem,
					{ IronSword = { { roll = 1 }, { roll = 2 } } }
				),
				"malformed-units"
			)
		end,
	},
	{
		name = "Settlement.import: marked units stay single above 500 stacks, the rest goes on unmarked stacks",
		run = function(ctx)
			local s = ctx.settlement
			local base = content(ctx, 10, "Wood", 99, 495)
			local list = {}
			for i = 1, 5 do
				list[i] = { roll = i }
			end
			local r = s.import(base, { IronSword = 9, Wood = 7 }, "a", ctx.getItem, { IronSword = list })
			assert(r.ok, tostring(r.reason))
			local marked, all, units = tally(r.section)
			assert(marked == 15, "marked " .. marked)
			assert(all == 511, "one oversized plain stack for the other swords: " .. all)
			assert(units.IronSword == 19 and units.Wood == 495 * 99 + 7, "every unit")
		end,
	},
	{
		name = "Settlement.import and makeRoom: marked stacks are never folded, not even when nothing else is left",
		run = function(ctx)
			local s = ctx.settlement
			for _, plain in ipairs({ 795, 796 }) do
				local base = content(ctx, 100, "IronSword", 1, plain)
				local r = s.import(
					base,
					{ IronSword = 1 },
					"a",
					ctx.getItem,
					{ IronSword = { { roll = 1 } } }
				)
				assert(r.ok, tostring(r.reason))
				local marked, all, units = tally(r.section)
				assert(marked == 101 and all == 896, marked .. " of " .. all)
				assert(units.IronSword == 101 + plain, "every unit")
			end
			local made = s.makeRoom(content(ctx, 200, "IronSword", 1, 690), 128)
			local marked, all, units = tally(made)
			assert(marked == 200 and all == 768 and units.IronSword == 890, marked .. " of " .. all)
			marked, all = tally(s.makeRoom(content(ctx, 800, "Wood", 1, 0), 128))
			assert(marked == 800 and all == 800, "only marked stacks: it returns")
			marked, all, units = tally(s.makeRoom(content(ctx, 800, "Wood", 2, 3), 128))
			assert(marked == 800 and all == 801 and units.Wood == 6, "one plain stack is left")
		end,
	},
	{
		name = "Settlement.withdraw: marked units leave first, newest first; plain stacks only after them",
		run = function(ctx)
			local s = ctx.settlement
			local function ids(section: any): string
				local out = {}
				for _, inst in ipairs(section.stash.instances) do
					table.insert(
						out,
						inst.instanceId .. (if inst.unique then "!" else "") .. "*" .. inst.quantity
					)
				end
				return table.concat(out, " ")
			end
			local function take(section: any, quantity: number): any
				local r =
					s.withdraw({}, section, req("w", section.revision, "IronSword", quantity), ctx.getItem)
				assert(r.ok, tostring(r.reason))
				assert(r.inventory.IronSword == quantity, "inventory")
				return r.section
			end
			-- m1 m2 (marked), then two plain swords behind them: the plain ones used to leave first.
			local base = content(ctx, 2, "IronSword", 1, 2)
			same(ids(base), "m1!*1 m2!*1 p2*1 p3*1", "layout")
			same(ids(take(base, 1)), "m1!*1 p2*1 p3*1", "the newest marked unit leaves")
			same(ids(take(base, 2)), "p2*1 p3*1", "both marked units, newest first")
			same(ids(take(base, 3)), "p2*1", "then the newest plain one")
			same(ids(take(base, 4)), "", "all of it")
			-- A plain stack of 3 behind a marked unit: marked first, then 2 from the stack.
			local mixed = content(ctx, 1, "IronSword", 3, 1)
			same(ids(take(mixed, 3)), "p1*1", "marked, then two of the stack")
			-- Without marked units: unchanged, newest stack first.
			local plain = content(ctx, 0, "IronSword", 2, 2)
			same(ids(take(plain, 3)), "p0*1", "single backward pass")
			-- Marked units of another item do not count.
			local other = content(ctx, 1, "Wood", 4, 1)
			local r = s.withdraw({}, other, req("w", other.revision, "Wood", 3), ctx.getItem)
			assert(r.ok and ids(r.section) == "m1!*1 p1*1", "other item")
		end,
	},
	{
		name = "Settlement.normalize fills defaults and keeps unknown fields without mutating",
		run = function(ctx)
			local s = ctx.settlement
			local d = s.normalize(nil)
			same(d, {
				SchemaVersion = 1,
				revision = 0,
				workbenchLevel = 1,
				stash = { capacity = 20, instances = {} },
				ledger = {},
			}, "default section")
			assert(s.validate(d), "default section must validate")
			local input = { revision = 3, extra = { keep = true }, stash = { note = "n" } }
			local before = snapshot(input)
			local out = s.normalize(input)
			assert(snapshot(input) == before, "input mutated")
			assert(
				out.revision == 3 and out.extra.keep == true and out.stash.note == "n",
				"unknown/known kept"
			)
			assert(out.workbenchLevel == 1 and out.stash.capacity == 20, "missing parts filled")
			assert(out.extra ~= input.extra, "must be a deep copy")
		end,
	},
	{
		name = "Settlement.migrate adds a default section only when missing and preserves the profile",
		run = function(ctx)
			local s = ctx.settlement
			local profile = {
				Inventory = { Wood = 5, IronSword = 1 },
				Race = "Elf",
				EquippedTools = { "IronSword" },
				Position = { 1, 2, 3 },
				SavedAt = 12,
			}
			local before = snapshot(profile)
			local result = s.migrate(profile)
			assert(snapshot(profile) == before, "input mutated")
			assert(#result.issues == 0, "no issues expected")
			assert(result.profile ~= profile, "result must be a copy")
			same(result.profile.settlement, s.normalize(nil), "default section added")
			for _, key in ipairs({ "Inventory", "Race", "EquippedTools", "Position", "SavedAt" }) do
				same(result.profile[key], profile[key], key .. " preserved")
			end
			local again = s.migrate(result.profile)
			same(again.profile, result.profile, "idempotent")
			assert(#again.issues == 0, "idempotent without issues")
		end,
	},
	{
		name = "Settlement.migrate leaves an existing malformed section untouched and reports it",
		run = function(ctx)
			local s = ctx.settlement
			local profile = { Race = "Orc", settlement = { SchemaVersion = 1, revision = -4, junk = true } }
			local before = snapshot(profile)
			local result = s.migrate(profile)
			assert(snapshot(profile) == before, "input mutated")
			same(result.profile, profile, "profile unchanged")
			assert(#result.issues == 1, "one issue expected")
			local bad = s.migrate("nope")
			assert(#bad.issues == 1 and bad.issues[1] == "profile-not-a-table", "non-table profile reported")
			-- a valid existing section is kept as is, without issues
			local good = { settlement = s.normalize(nil) }
			good.settlement.revision = 7
			local kept = s.migrate(good)
			same(kept.profile, good, "valid section unchanged")
			assert(#kept.issues == 0, "valid section has no issues")
		end,
	},
	{
		name = "deposit is blocked by default and for items the policy does not attest",
		run = function(ctx)
			local s = ctx.settlement
			local section = fresh(ctx)
			local inv = { Wood = 10 }
			expectFail(s.deposit(inv, section, req("op1", 0, "Wood", 5), ctx.getItem), "deposit-not-enabled")
			expectFail(
				s.deposit(inv, section, req("op1", 0, "Wood", 5), ctx.getItem, nil),
				"deposit-not-enabled"
			)
			expectFail(
				s.deposit(inv, section, req("op1", 0, "Wood", 5), ctx.getItem, { securedItems = {} }),
				"deposit-not-enabled"
			)
			expectFail(
				s.deposit(
					inv,
					section,
					req("op1", 0, "Wood", 5),
					ctx.getItem,
					{ securedItems = { Stone = true } }
				),
				"deposit-not-enabled"
			)
			expectFail(
				s.deposit(inv, section, req("op1", 0, "Wood", 5), ctx.getItem, "yes"),
				"invalid-policy"
			)
		end,
	},
	{
		name = "deposit with a policy moves items into secured stash instances",
		run = function(ctx)
			local section = fresh(ctx)
			local r = deposit(ctx, { Wood = 10, Stone = 2 }, section, req("op1", 0, "Wood", 4))
			assert(r.ok and r.replayed == false, "deposit must succeed")
			same(r.inventory, { Wood = 6, Stone = 2 }, "inventory")
			same(
				r.section.stash.instances,
				{ { instanceId = "stash-op1-1", itemId = "Wood", quantity = 4, secured = true } },
				"stash"
			)
			assert(r.section.revision == 1, "revision incremented")
			local full = deposit(ctx, { Wood = 4 }, section, req("op2", 0, "Wood", 4))
			assert(full.ok and full.inventory.Wood == nil, "empty counts are removed")
		end,
	},
	{
		name = "stack limits come from the catalog, tools hold one per instance",
		run = function(ctx)
			local section = fresh(ctx)
			-- Stone has no Placement maxStack, so the catalog default (20) applies; Wood's Placement is 10.
			local stone = deposit(ctx, { Stone = 50 }, section, req("opw", 0, "Stone", 50))
			assert(stone.ok, "stone deposit")
			local q = {}
			for _, inst in ipairs(stone.section.stash.instances) do
				table.insert(q, inst.quantity)
			end
			same(q, { 20, 20, 10 }, "stone stacks of 20")
			local wood = deposit(ctx, { Wood = 25 }, section, req("opw2", 0, "Wood", 25))
			local wq = {}
			for _, inst in ipairs(wood.section.stash.instances) do
				table.insert(wq, inst.quantity)
			end
			same(wq, { 10, 10, 5 }, "wood stacks of 10 from the Placement maxStack")
			local swords = deposit(ctx, { IronSword = 3 }, section, req("ops", 0, "IronSword", 3))
			assert(swords.ok and #swords.section.stash.instances == 3, "three tool instances")
			for _, inst in ipairs(swords.section.stash.instances) do
				assert(inst.quantity == 1, "tool instance quantity must be 1")
			end
			local custom = ctx.settlement.deposit({ Gem = 7 }, section, req("opg", 0, "Gem", 7), function()
				return { maxStack = 3 }
			end, { securedItems = { Gem = true } })
			assert(custom.ok and #custom.section.stash.instances == 3, "custom maxStack 3 gives 3, 3, 1")
			expectFail(
				ctx.settlement.deposit({ Foo = 1 }, section, req("opx", 0, "Foo", 1), ctx.getItem, {
					securedItems = { Foo = true },
				}),
				"unknown-item"
			)
		end,
	},
	{
		name = "deposit merges into existing secured instances of the same item first",
		run = function(ctx)
			local section = withInstances(ctx, {
				{ instanceId = "a", itemId = "Stone", quantity = 15, secured = true },
				{ instanceId = "b", itemId = "Wood", quantity = 5, secured = true },
			})
			local r = deposit(ctx, { Stone = 10 }, section, req("op1", 0, "Stone", 10))
			assert(r.ok, "merge deposit")
			local inst = r.section.stash.instances
			assert(#inst == 3, "one new instance for the remainder")
			assert(inst[1].quantity == 20 and inst[1].instanceId == "a", "topped up")
			assert(inst[3].quantity == 5 and inst[3].instanceId == "stash-op1-1", "remainder")
		end,
	},
	{
		name = "deposit into a full stash fails without partial change",
		run = function(ctx)
			local list = {}
			for i = 1, 19 do
				table.insert(
					list,
					{ instanceId = "s" .. i, itemId = "IronSword", quantity = 1, secured = true }
				)
			end
			local section = withInstances(ctx, list)
			local inv = { Wood = 250, IronSword = 2 }
			local sectionBefore, invBefore = snapshot(section), snapshot(inv)
			expectFail(deposit(ctx, inv, section, req("op1", 0, "Wood", 250)), "stash-full")
			assert(snapshot(section) == sectionBefore and snapshot(inv) == invBefore, "inputs changed")
			local ok = deposit(ctx, inv, section, req("op2", 0, "IronSword", 1))
			assert(ok.ok and #ok.section.stash.instances == 20, "last free slot usable")
			expectFail(deposit(ctx, ok.inventory, ok.section, req("op3", 1, "IronSword", 1)), "stash-full")
		end,
	},
	{
		name = "deposit needs the player to hold the quantity",
		run = function(ctx)
			local section = fresh(ctx)
			expectFail(
				deposit(ctx, { Wood = 3 }, section, req("op1", 0, "Wood", 4)),
				"insufficient-inventory"
			)
			expectFail(deposit(ctx, {}, section, req("op1", 0, "Wood", 1)), "insufficient-inventory")
		end,
	},
	{
		name = "deposit refuses a stash holding an unsecured instance",
		run = function(ctx)
			local section =
				withInstances(ctx, { { instanceId = "a", itemId = "Wood", quantity = 1, secured = false } })
			expectFail(deposit(ctx, { Wood = 5 }, section, req("op1", 0, "Wood", 1)), "malformed-stash")
		end,
	},
	{
		name = "deposit reports an instance id collision",
		run = function(ctx)
			local section = withInstances(ctx, {
				{ instanceId = "stash-opX-1", itemId = "Stone", quantity = 1, secured = true },
			})
			local inv = { Wood = 5 }
			local before = snapshot(section)
			expectFail(deposit(ctx, inv, section, req("opX", 0, "Wood", 5)), "instance-id-collision")
			assert(snapshot(section) == before, "section changed")
		end,
	},
	{
		name = "withdraw returns items to the inventory and removes emptied instances",
		run = function(ctx)
			local section =
				withInstances(ctx, { { instanceId = "a", itemId = "Wood", quantity = 10, secured = true } })
			local r = ctx.settlement.withdraw({ Wood = 1 }, section, req("op1", 0, "Wood", 10), ctx.getItem)
			assert(r.ok and r.replayed == false, "withdraw must succeed")
			same(r.inventory, { Wood = 11 }, "inventory")
			same(r.section.stash.instances, {}, "emptied instance removed")
			assert(r.section.revision == 1, "revision incremented")
		end,
	},
	{
		name = "withdraw takes the last instance first, from the end of its quantity",
		run = function(ctx)
			local section = withInstances(ctx, {
				{ instanceId = "a", itemId = "Wood", quantity = 50, secured = true },
				{ instanceId = "b", itemId = "Stone", quantity = 9, secured = true },
				{ instanceId = "c", itemId = "Wood", quantity = 5, secured = true },
			})
			local r = ctx.settlement.withdraw({}, section, req("op1", 0, "Wood", 8), ctx.getItem)
			assert(r.ok, "withdraw")
			local inst = r.section.stash.instances
			assert(#inst == 2, "c emptied and removed")
			assert(inst[1].instanceId == "a" and inst[1].quantity == 47, "a reduced by the remainder 3")
			assert(inst[2].instanceId == "b" and inst[2].quantity == 9, "other item untouched")
			assert(r.inventory.Wood == 8, "inventory credited")
		end,
	},
	{
		name = "withdraw fails with insufficient-stash or unknown-item without change",
		run = function(ctx)
			local section =
				withInstances(ctx, { { instanceId = "a", itemId = "Wood", quantity = 3, secured = true } })
			local before = snapshot(section)
			expectFail(
				ctx.settlement.withdraw({}, section, req("op1", 0, "Wood", 4), ctx.getItem),
				"insufficient-stash"
			)
			expectFail(
				ctx.settlement.withdraw({}, section, req("op1", 0, "Stone", 1), ctx.getItem),
				"insufficient-stash"
			)
			expectFail(
				ctx.settlement.withdraw({}, section, req("op1", 0, "Nope", 1), ctx.getItem),
				"unknown-item"
			)
			assert(snapshot(section) == before, "section changed")
		end,
	},
	{
		name = "upgrade pays from the player inventory and raises only the workbench level",
		run = function(ctx)
			local s = ctx.settlement
			local section =
				withInstances(ctx, { { instanceId = "a", itemId = "Wood", quantity = 99, secured = true } })
			section.extra = { keep = 1 }
			local inv = { Wood = 15, Stone = 5, Herb = 1, BanditCoin = 3 }
			local r = s.upgrade(inv, section, req("up1", 0))
			assert(r.ok and r.replayed == false, "first upgrade")
			same(
				r.inventory,
				{ Wood = 5, Herb = 1 },
				"cost removed from the inventory (empty counts dropped)"
			)
			assert(r.section.workbenchLevel == 2 and r.section.revision == 1, "level and revision")
			same(r.section.stash, section.stash, "stash untouched")
			assert(r.section.extra.keep == 1, "unknown field kept")
			local inv2 = { Stone = 16, Herb = 5, BanditCoin = 6 }
			local r2 = s.upgrade(inv2, r.section, req("up2", 1))
			assert(r2.ok and r2.section.workbenchLevel == 3, "second upgrade")
			same(r2.inventory, { Stone = 1 }, "second cost")
		end,
	},
	{
		name = "upgrade reports insufficient-material and max-level without change",
		run = function(ctx)
			local s = ctx.settlement
			local section = fresh(ctx)
			local inv = { Wood = 10, Stone = 5, BanditCoin = 2 }
			local before = snapshot(inv)
			expectFail(s.upgrade(inv, section, req("up1", 0)), "insufficient-material")
			assert(snapshot(inv) == before, "inventory changed")
			section.workbenchLevel = 2
			expectFail(
				s.upgrade({ Stone = 15, Herb = 4, BanditCoin = 6 }, section, req("up1", 0)),
				"insufficient-material"
			)
			section.workbenchLevel = 3
			expectFail(s.upgrade({ Wood = 99, Stone = 99, Herb = 99 }, section, req("up1", 0)), "max-level")
		end,
	},
	{
		name = "replay returns the caller's current state unchanged and applies nothing",
		run = function(ctx)
			local s = ctx.settlement
			local section = fresh(ctx)
			local first = deposit(ctx, { Wood = 10 }, section, req("op1", 0, "Wood", 4))
			assert(first.ok, "first")
			-- the caller's state moved on (e.g. more wood picked up); the replay must not touch it
			local current = { Wood = 99, Stone = 1 }
			local currentBefore = snapshot(current)
			local sectionBefore = snapshot(first.section)
			local replay = deposit(ctx, current, first.section, req("op1", 0, "Wood", 4))
			assert(replay.ok and replay.replayed == true, "replayed")
			same(replay.inventory, current, "current inventory returned")
			same(replay.section, first.section, "current section returned")
			assert(replay.inventory ~= current and replay.section ~= first.section, "copies expected")
			assert(snapshot(current) == currentBefore and snapshot(first.section) == sectionBefore, "mutated")
			-- replay after an intervening operation must not roll anything back
			local second = s.withdraw(first.inventory, first.section, req("op2", 1, "Wood", 4), ctx.getItem)
			assert(second.ok, "second")
			local late = deposit(ctx, second.inventory, second.section, req("op1", 0, "Wood", 4))
			assert(late.ok and late.replayed == true, "late replay")
			same(late.section, second.section, "no rollback of the section")
			same(late.inventory, second.inventory, "no rollback of the inventory")
			assert(late.section.revision == 2, "revision untouched")
		end,
	},
	{
		name = "the same opId with different parameters is op-id-reused",
		run = function(ctx)
			local s = ctx.settlement
			local first = deposit(ctx, { Wood = 10 }, fresh(ctx), req("op1", 0, "Wood", 4))
			assert(first.ok, "first")
			local inv, section = first.inventory, first.section
			expectFail(deposit(ctx, inv, section, req("op1", 0, "Wood", 5)), "op-id-reused")
			expectFail(deposit(ctx, inv, section, req("op1", 0, "Stone", 4)), "op-id-reused")
			expectFail(deposit(ctx, inv, section, req("op1", 5, "Wood", 4)), "op-id-reused")
			expectFail(s.withdraw(inv, section, req("op1", 0, "Wood", 4), ctx.getItem), "op-id-reused")
			expectFail(s.upgrade(inv, section, req("op1", 0)), "op-id-reused")
		end,
	},
	{
		name = "upgrade replay compares only kind and expectedRevision",
		run = function(ctx)
			local s = ctx.settlement
			local first = s.upgrade({ Wood = 10, Stone = 5, BanditCoin = 3 }, fresh(ctx), req("up1", 0))
			assert(first.ok, "first")
			local replay = s.upgrade({ Wood = 1 }, first.section, req("up1", 0, "Whatever", 77))
			assert(replay.ok and replay.replayed, "itemId and quantity are ignored for upgrade")
			assert(replay.section.workbenchLevel == 2 and replay.section.revision == 1, "applied once")
			expectFail(s.upgrade({ Wood = 1 }, first.section, req("up1", 3)), "op-id-reused")
		end,
	},
	{
		name = "a stale or future expected revision is rejected without change",
		run = function(ctx)
			local s = ctx.settlement
			local first = deposit(ctx, { Wood = 10 }, fresh(ctx), req("op1", 0, "Wood", 4))
			local inv, section = first.inventory, first.section
			expectFail(deposit(ctx, inv, section, req("op2", 0, "Wood", 1)), "stale-revision")
			expectFail(deposit(ctx, inv, section, req("op2", 2, "Wood", 1)), "stale-revision")
			expectFail(s.withdraw(inv, section, req("op2", 0, "Wood", 1), ctx.getItem), "stale-revision")
			expectFail(s.upgrade(inv, section, req("op2", 0)), "stale-revision")
			assert(section.revision == 1, "section unchanged")
		end,
	},
	{
		name = "failed calls leave inputs deep-equal and are not recorded in the ledger",
		run = function(ctx)
			local s = ctx.settlement
			local section =
				withInstances(ctx, { { instanceId = "a", itemId = "Wood", quantity = 3, secured = true } })
			local inv = { Wood = 2 }
			local sb, ib = snapshot(section), snapshot(inv)
			local results = {
				deposit(ctx, inv, section, req("f1", 0, "Wood", 5)),
				s.withdraw(inv, section, req("f2", 0, "Wood", 9), ctx.getItem),
				s.upgrade(inv, section, req("f3", 0)),
				deposit(ctx, inv, section, req("f4", 9, "Wood", 1)),
				deposit(ctx, inv, section, req("f5", 0, "Wood", 1), { securedItems = {} }),
			}
			for _, r in ipairs(results) do
				assert(r.ok == false and r.section == nil and r.inventory == nil, "failure carries no state")
			end
			assert(snapshot(section) == sb and snapshot(inv) == ib, "inputs changed")
			assert(#section.ledger == 0, "failures are not recorded")
		end,
	},
	{
		name = "successful calls never mutate their inputs",
		run = function(ctx)
			local s = ctx.settlement
			local section =
				withInstances(ctx, { { instanceId = "a", itemId = "Wood", quantity = 90, secured = true } })
			local inv = { Wood = 300, Stone = 40, Herb = 12, BanditCoin = 3 }
			local sb, ib = snapshot(section), snapshot(inv)
			local d = deposit(ctx, inv, section, req("o1", 0, "Wood", 100))
			local w = s.withdraw(inv, section, req("o2", 0, "Wood", 10), ctx.getItem)
			local u = s.upgrade(inv, section, req("o3", 0))
			assert(d.ok and w.ok and u.ok, "all succeed")
			assert(snapshot(section) == sb and snapshot(inv) == ib, "inputs mutated")
			assert(d.inventory ~= inv and d.section ~= section, "results are fresh tables")
			assert(d.section.stash.instances ~= section.stash.instances, "deep copy")
		end,
	},
	{
		name = "ledger keeps the last 32 outcomes and evicts the oldest",
		run = function(ctx)
			local s = ctx.settlement
			local section = fresh(ctx)
			local inv = { Wood = 5 }
			for i = 1, 40 do
				local opId = "op" .. i
				local r
				if i % 2 == 1 then
					r = deposit(ctx, inv, section, req(opId, i - 1, "Wood", 1))
				else
					r = s.withdraw(inv, section, req(opId, i - 1, "Wood", 1), ctx.getItem)
				end
				assert(r.ok, "step " .. i .. " failed: " .. tostring(r.reason))
				inv, section = r.inventory, r.section
			end
			assert(#section.ledger == 32, "ledger bounded to 32, got " .. #section.ledger)
			assert(section.ledger[1].opId == "op9" and section.ledger[32].opId == "op40", "oldest evicted")
			assert(section.revision == 40, "revision counts every success")
			local entry = section.ledger[32]
			same(entry, {
				opId = "op40",
				kind = "withdraw",
				itemId = "Wood",
				quantity = 1,
				expectedRevision = 39,
				ok = true,
				revisionAfter = 40,
			}, "compact entry")
			-- an evicted opId is no longer recognised (documented limit): it fails on revision instead
			expectFail(deposit(ctx, inv, section, req("op1", 0, "Wood", 1)), "stale-revision")
			local replay = deposit(ctx, inv, section, req("op39", 38, "Wood", 1))
			assert(replay.ok and replay.replayed, "a retained opId still replays")
		end,
	},
	{
		name = "malformed requests are rejected with a reason and never throw",
		run = function(ctx)
			local s = ctx.settlement
			local section, inv = fresh(ctx), { Wood = 5 }
			local nan, inf = 0 / 0, math.huge
			local bad: { { any } } = {
				{ nil, "invalid-request" },
				{ "x", "invalid-request" },
				{ { expectedRevision = 0, itemId = "Wood", quantity = 1 }, "invalid-op-id" },
				{ req("", 0, "Wood", 1), "invalid-op-id" },
				{ req(string.rep("a", 65), 0, "Wood", 1), "invalid-op-id" },
				{ { opId = 5, expectedRevision = 0, itemId = "Wood", quantity = 1 }, "invalid-op-id" },
				{ req("o", -1, "Wood", 1), "invalid-revision" },
				{ req("o", 0.5, "Wood", 1), "invalid-revision" },
				{ req("o", nan, "Wood", 1), "invalid-revision" },
				{ { opId = "o", itemId = "Wood", quantity = 1 }, "invalid-revision" },
				{ req("o", 0, nil, 1), "invalid-item" },
				{ req("o", 0, "", 1), "invalid-item" },
				{ { opId = "o", expectedRevision = 0, itemId = 7, quantity = 1 }, "invalid-item" },
				{ req("o", 0, "Wood", nil), "invalid-quantity" },
				{ req("o", 0, "Wood", 0), "invalid-quantity" },
				{ req("o", 0, "Wood", -2), "invalid-quantity" },
				{ req("o", 0, "Wood", 1.5), "invalid-quantity" },
				{ req("o", 0, "Wood", nan), "invalid-quantity" },
				{ req("o", 0, "Wood", inf), "invalid-quantity" },
				{ { opId = "o", expectedRevision = 0, itemId = "Wood", quantity = "3" }, "invalid-quantity" },
			}
			for i, case in ipairs(bad) do
				expectFail(deposit(ctx, inv, section, case[1]), case[2] :: string)
				expectFail(s.withdraw(inv, section, case[1], ctx.getItem), case[2] :: string)
				if i <= 2 or case[2] == "invalid-op-id" or case[2] == "invalid-revision" then
					expectFail(s.upgrade(inv, section, case[1]), case[2] :: string)
				end
			end
		end,
	},
	{
		name = "malformed inventory, section, catalog and policy are rejected without throwing",
		run = function(ctx)
			local s = ctx.settlement
			local section, r = fresh(ctx), req("o", 0, "Wood", 1)
			local badInvs: { any } = {
				"x",
				5,
				{ Wood = -1 },
				{ Wood = 0 / 0 },
				{ Wood = 1.5 },
				{ Wood = "3" },
				{ [1] = 2 },
			}
			for _, badInv in ipairs(badInvs) do
				expectFail(deposit(ctx, badInv, section, r), "malformed-inventory")
				expectFail(s.withdraw(badInv, section, r, ctx.getItem), "malformed-inventory")
				expectFail(s.upgrade(badInv, section, req("o", 0)), "malformed-inventory")
			end
			local broken: { any } = {
				"x",
				{},
				{
					SchemaVersion = 2,
					revision = 0,
					workbenchLevel = 1,
					stash = { capacity = 20, instances = {} },
					ledger = {},
				},
				{
					SchemaVersion = 1,
					revision = 0.5,
					workbenchLevel = 1,
					stash = { capacity = 20, instances = {} },
					ledger = {},
				},
				{
					SchemaVersion = 1,
					revision = 0,
					workbenchLevel = 4,
					stash = { capacity = 20, instances = {} },
					ledger = {},
				},
				{
					SchemaVersion = 1,
					revision = 0,
					workbenchLevel = 1,
					stash = { capacity = 0, instances = {} },
					ledger = {},
				},
				{
					SchemaVersion = 1,
					revision = 0,
					workbenchLevel = 1,
					stash = { capacity = 20, instances = { 5 } },
					ledger = {},
				},
				{
					SchemaVersion = 1,
					revision = 0,
					workbenchLevel = 1,
					stash = {
						capacity = 20,
						instances = {
							{ instanceId = "a", itemId = "Wood", quantity = 1, secured = true },
							{ instanceId = "a", itemId = "Wood", quantity = 1, secured = true },
						},
					},
					ledger = {},
				},
				{
					SchemaVersion = 1,
					revision = 0,
					workbenchLevel = 1,
					stash = { capacity = 20, instances = {} },
					ledger = { 1 },
				},
			}
			for _, badSection in ipairs(broken) do
				expectFail(deposit(ctx, { Wood = 5 }, badSection, r), "malformed-section")
				expectFail(s.withdraw({ Wood = 5 }, badSection, r, ctx.getItem), "malformed-section")
				expectFail(s.upgrade({ Wood = 5 }, badSection, req("o", 0)), "malformed-section")
			end
			expectFail(s.deposit({ Wood = 5 }, section, r, "notAFunction", ALL), "invalid-catalog")
			expectFail(s.deposit({ Wood = 5 }, section, r, nil, ALL), "invalid-catalog")
			expectFail(
				s.deposit({ Wood = 5 }, section, r, function()
					error("boom")
				end, ALL),
				"invalid-catalog"
			)
			-- cyclic unknown field must be rejected, not walked forever
			local cyclic = fresh(ctx)
			cyclic.loop = cyclic
			expectFail(deposit(ctx, { Wood = 5 }, cyclic, r), "malformed-section")
			expectFail(s.withdraw({ Wood = 5 }, cyclic, r, ctx.getItem), "malformed-section")
			expectFail(s.upgrade({ Wood = 5 }, cyclic, req("o", 0)), "malformed-section")
		end,
	},
	{
		name = "the bounded walk rejects hostile sections for normalize, migrate and deposit",
		run = function(ctx)
			local s = ctx.settlement
			local function chain(depth: number, fanOut: number): any
				-- shared-reference tree: fanOut keys per level all point at the same lower table
				local node: any = { leaf = 1 }
				for _ = 1, depth do
					local up: any = {}
					for i = 1, fanOut do
						up["k" .. i] = node
					end
					node = up
				end
				return node
			end
			local function tableKeyed(fanOut: number): any
				local shared: any = {}
				local holder: any = {}
				for i = 1, fanOut do
					holder[{ i }] = shared
				end
				return holder
			end
			local hostile: { { any } } = {
				{
					"cyclic value",
					function(section: any)
						section.extra = section
					end,
				},
				{
					"shared tree fan-out 4 depth 14",
					function(section: any)
						section.extra = chain(14, 4)
					end,
				},
				{
					"shared tree fan-out 8 depth 6 (visit budget)",
					function(section: any)
						section.extra = chain(6, 8)
					end,
				},
				{
					"cyclic table key",
					function(section: any)
						local t: any = {}
						t[t] = 1
						section.extra = t
					end,
				},
				{
					"table key fan-out 4",
					function(section: any)
						section.extra = tableKeyed(4)
					end,
				},
			}
			for _, case in ipairs(hostile) do
				local name = case[1] :: string
				local section = fresh(ctx);
				(case[2] :: any)(section)
				local extraBefore = section.extra
				local ok, err = pcall(s.normalize, section)
				assert(not ok, name .. ": normalize must raise")
				assert(
					string.find(tostring(err), "Settlement.normalize:", 1, true) ~= nil,
					name .. ": clear error text, got " .. tostring(err)
				)
				assert(section.extra == extraBefore, name .. ": input changed")
				assert(section.revision == 0 and section.stash.capacity == 20, name .. ": input changed")
				local valid, reason = s.validate(section)
				assert(valid == false and reason ~= nil, name .. ": validate must fail")
				local profile = { Race = "Elf", settlement = section }
				local result = s.migrate(profile)
				assert(
					result.profile == profile and profile.settlement == section,
					name .. ": migrate original"
				)
				assert(
					#result.issues == 1
						and string.find(result.issues[1], "malformed-settlement: ", 1, true) == 1,
					name .. ": migrate issue"
				)
				expectFail(deposit(ctx, { Wood = 5 }, section, req("o", 0, "Wood", 1)), "malformed-section")
			end
		end,
	},
	{
		name = "a legal maximum section passes validate, normalize and migrate within the walk caps",
		run = function(ctx)
			local s = ctx.settlement
			local section = fresh(ctx)
			section.stash.capacity = 1000
			for i = 1, 1000 do
				table.insert(
					section.stash.instances,
					{ instanceId = "i" .. i, itemId = "Wood", quantity = 99, secured = true }
				)
			end
			for i = 1, 32 do
				table.insert(section.ledger, {
					opId = "op" .. i,
					kind = "deposit",
					itemId = "Wood",
					quantity = 1,
					expectedRevision = i - 1,
					ok = true,
					revisionAfter = i,
				})
			end
			local visits, maxDepth = 0, 0
			local function measure(v: any, depth: number)
				visits += 1
				if type(v) == "table" then
					maxDepth = math.max(maxDepth, depth)
					for _, child in pairs(v) do
						measure(child, depth + 1)
					end
				end
			end
			measure(section, 1)
			assert(visits == 5264 and maxDepth == 4, "measured " .. visits .. " visits, depth " .. maxDepth)
			assert(s.MAX_WALK_VISITS >= 2 * visits and s.MAX_WALK_DEPTH >= 2 * maxDepth, "headroom >= 2x")
			assert(s.validate(section), "validate")
			local out = s.normalize(section)
			same(out, section, "normalize keeps a legal section")
			local profile = { settlement = section }
			local result = s.migrate(profile)
			assert(result.profile == profile and #result.issues == 0, "migrate keeps it")
		end,
	},
	{
		name = "quantities are rejected, never clamped",
		run = function(ctx)
			local s = ctx.settlement
			local section, r = fresh(ctx), req("o", 0, "Wood", 1)
			expectFail(deposit(ctx, { Wood = 2 ^ 53 }, section, r), "malformed-inventory")
			expectFail(s.withdraw({ Wood = 2 ^ 53 }, section, r, ctx.getItem), "malformed-inventory")
			expectFail(s.upgrade({ Wood = 2 ^ 53 }, section, req("o", 0)), "malformed-inventory")
			local big = withInstances(
				ctx,
				{ { instanceId = "a", itemId = "Wood", quantity = 2 ^ 53, secured = true } }
			)
			assert(not s.validate(big), "oversized instance quantity is invalid")
			expectFail(s.withdraw({}, big, r, ctx.getItem), "malformed-section")
			expectFail(
				s.deposit({ Gem = 1 }, section, req("o", 0, "Gem", 1), function()
					return { maxStack = 2 ^ 53 }
				end, { securedItems = { Gem = true } }),
				"invalid-catalog"
			)
			local held =
				withInstances(ctx, { { instanceId = "a", itemId = "Wood", quantity = 5, secured = true } })
			expectFail(
				s.withdraw({ Wood = 1000000000 }, held, req("o", 0, "Wood", 1), ctx.getItem),
				"quantity-overflow"
			)
			local edge = s.withdraw({ Wood = 999999999 }, held, req("o", 0, "Wood", 1), ctx.getItem)
			assert(edge.ok and edge.inventory.Wood == 1000000000, "exactly the cap is allowed")
		end,
	},
	{
		name = "withdraw rejects an unsecured stash instance but still replays",
		run = function(ctx)
			local s = ctx.settlement
			local section =
				withInstances(ctx, { { instanceId = "a", itemId = "Wood", quantity = 5, secured = false } })
			expectFail(s.withdraw({}, section, req("o", 0, "Wood", 1), ctx.getItem), "malformed-stash")
			local good =
				withInstances(ctx, { { instanceId = "a", itemId = "Wood", quantity = 5, secured = true } })
			local first = s.withdraw({}, good, req("o", 0, "Wood", 1), ctx.getItem)
			assert(first.ok, "first")
			first.section.stash.instances[1].secured = false
			local replay = s.withdraw({}, first.section, req("o", 0, "Wood", 1), ctx.getItem)
			assert(replay.ok and replay.replayed, "replay precedes the stash scan")
		end,
	},
	{
		name = "validate bounds the instance count by capacity and the ledger by its limit",
		run = function(ctx)
			local s = ctx.settlement
			local section = withInstances(ctx, {
				{ instanceId = "a", itemId = "Wood", quantity = 1, secured = true },
				{ instanceId = "b", itemId = "Wood", quantity = 1, secured = true },
			})
			section.stash.capacity = 1
			assert(not s.validate(section), "more instances than capacity")
			local long = fresh(ctx)
			for i = 1, 33 do
				table.insert(long.ledger, { opId = "o" .. i, kind = "upgrade", expectedRevision = i - 1 })
			end
			assert(not s.validate(long), "ledger above the limit")
		end,
	},
	{
		name = "migrate shares foreign nested tables, adds a default section and keeps a valid section",
		run = function(ctx)
			local s = ctx.settlement
			local nested = { 1, 2, 3 }
			local profile: any = { Position = nested }
			local result = s.migrate(profile)
			assert(result.profile ~= profile and profile.settlement == nil, "shallow copy, input untouched")
			assert(result.profile.Position == nested, "nested table shared by reference")
			same(result.profile.settlement, s.normalize(nil), "default section")
			local withSection = { settlement = s.normalize(nil) }
			assert(s.migrate(withSection).profile == withSection, "valid section returns the same profile")
		end,
	},
	{
		name = "stash instances stay shape-compatible with the InventorySchema Instance",
		run = function(ctx)
			local section = fresh(ctx)
			local r = deposit(ctx, { Wood = 120, IronSword = 2 }, section, req("op1", 0, "Wood", 120))
			assert(r.ok, "first deposit")
			local r2 = deposit(ctx, r.inventory, r.section, req("op2", 1, "IronSword", 2))
			assert(r2.ok, "second deposit")
			local blob = {
				SchemaVersion = 2,
				overflow = r2.section.stash.instances,
				equipped = {},
				quarantine = {},
				notes = {},
			}
			local ok, errors = ctx.schema.validate(blob)
			assert(ok, "InventorySchema must accept stash instances: " .. table.concat(errors, "; "))
			assert(ctx.schema.quantityOf(blob, "Wood") == 120, "wood conserved")
			assert(ctx.schema.quantityOf(blob, "IronSword") == 2, "swords conserved")
		end,
	},
}

return cases
