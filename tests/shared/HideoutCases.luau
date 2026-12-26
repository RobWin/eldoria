--!strict
-- Tests for src/shared/Eldoria/Hideout.luau (pure stages) and the optional grid mode of Settlement.luau.
-- Subject: { hideout, CD (CampDefs), settlement, gridInventory, record, realmReturn, read }.
type Case = { name: string, run: (any) -> () }

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local function step(h: any, state: any, opId: string, to: string): any
	return h.plan(state, { opId = opId, expectedRevision = state.revision, toStage = to })
end

-- Fake catalog and footprints: Dagger 1x2 (weapon), Buckler 2x3 (shield), Wood 1x1 stack 10.
local CATALOG: { [string]: any } = {
	Dagger = { maxStack = 1, Type = "Tool", w = 1, h = 2, class = "weapon" },
	Buckler = { maxStack = 1, Type = "Tool", w = 2, h = 3, class = "shield" },
	Wood = { maxStack = 10, Type = "Material", w = 1, h = 1 },
}
local function getItem(id: string): any
	return CATALOG[id]
end

local function gridOf(ctx: any, width: number, height: number): any
	return {
		inventory = ctx.gridInventory,
		width = width,
		height = height,
		defs = function(id: string): any
			local row = CATALOG[id]
			if row == nil then
				return nil
			end
			return { width = row.w, height = row.h, canRotate = false, maxStack = row.maxStack }
		end,
		classify = function(id: string): string?
			local row = CATALOG[id]
			return if row then row.class else nil
		end,
		caps = { weapon = ctx.settlement.STASH_WEAPON_CAP, shield = ctx.settlement.STASH_SHIELD_CAP },
	}
end

local function policyOf(grid: any): any
	return { securedItems = { Dagger = true, Buckler = true, Wood = true }, grid = grid }
end

local function sectionFor(ctx: any, grid: any): any
	local section = ctx.settlement.normalize(nil)
	section.stash.capacity = ctx.settlement.gridCapacity(grid.width, grid.height)
	return section
end

local function dep(ctx: any, inv: any, section: any, opId: string, id: string, n: number, policy: any): any
	local req = { opId = opId, expectedRevision = section.revision, itemId = id, quantity = n }
	return ctx.settlement.deposit(inv, section, req, getItem, policy)
end

local cases: { Case } = {
	{
		name = "hideout: stages go none -> campfire -> tent -> house with the grid sizes",
		run = function(ctx)
			local h = ctx.hideout
			local state = h.new()
			eq(state.stage, "none", "start")
			eq(select(1, h.grid("none")), nil, "no grid before the campfire")
			local want: { { any } } = { { "campfire", 10, 15 }, { "tent", 10, 24 }, { "house", 10, 36 } }
			for i, row in ipairs(want) do
				local r = step(h, state, "op" .. i, row[1])
				assert(r.ok and not r.replayed, row[1] .. " accepted")
				state = r.state
				eq(state.stage, row[1], "stage")
				local w, hh = h.grid(state.stage)
				assert(w == row[2] and hh == row[3], row[1] .. " grid size")
			end
			eq(state.revision, 3, "revision")
		end,
	},
	{
		name = "hideout: skip, duplicate, stale revision and bad requests are rejected without change",
		run = function(ctx)
			local h = ctx.hideout
			local state = h.new()
			eq(step(h, state, "a", "tent").reason, "stage-skip", "skip")
			eq(step(h, state, "a", "none").reason, "invalid-stage", "none is no target")
			eq(step(h, state, "a", "castle").reason, "invalid-stage", "unknown stage")
			eq(
				h.plan(state, { opId = "a", expectedRevision = 5, toStage = "campfire" }).reason,
				"stale-revision",
				"stale"
			)
			eq(
				h.plan(state, { opId = "", expectedRevision = 0, toStage = "campfire" }).reason,
				"invalid-op-id",
				"op id"
			)
			eq(h.plan(state, 5).reason, "invalid-request", "request")
			local s1 = step(h, state, "b", "campfire").state
			eq(step(h, s1, "c", "campfire").reason, "stage-duplicate", "duplicate")
			eq(state.stage, "none", "input untouched")
			eq(#state.ledger, 0, "input ledger untouched")
		end,
	},
	{
		name = "hideout: the planner is idempotent by opId and the ledger is bounded",
		run = function(ctx)
			local h = ctx.hideout
			local s1 = step(h, h.new(), "same", "campfire").state
			local again = h.plan(s1, { opId = "same", expectedRevision = 0, toStage = "campfire" })
			assert(again.ok and again.replayed, "replay")
			eq(again.state.revision, 1, "replay changes nothing")
			eq(
				h.plan(s1, { opId = "same", expectedRevision = 0, toStage = "tent" }).reason,
				"op-id-reused",
				"reuse"
			)
			local state = { revision = 40, stage = "none", ledger = {} }
			for i = 1, 40 do
				table.insert(
					state.ledger,
					{ opId = "old" .. i, toStage = "campfire", expectedRevision = i - 1 }
				)
				if #state.ledger > h.LEDGER_LIMIT then
					table.remove(state.ledger, 1)
				end
			end
			local out = step(h, state, "fresh", "campfire").state
			assert(#out.ledger <= h.LEDGER_LIMIT, "bounded ledger")
			eq(out.ledger[#out.ledger].opId, "fresh", "newest kept")
		end,
	},
	{
		name = "hideout: validate accepts every planned and import-raised state",
		run = function(ctx)
			local h = ctx.hideout
			local state = h.new()
			assert(h.validate(state), "new")
			for i, stage in ipairs({ "campfire", "tent", "house" }) do
				state = step(h, state, "op" .. i, stage).state
				assert(h.validate(state), stage)
				assert(
					h.validate({ revision = 1, stage = stage, ledger = {} }),
					stage .. " raised by an import"
				)
			end
			local skipped = step(h, h.new(), "a", "campfire").state
			skipped.stage, skipped.revision = "house", 2
			assert(h.validate(skipped), "campfire bought, house imported")
		end,
	},
	{
		name = "hideout: validate refuses each malformed state with a detail, never throws, and plan agrees",
		run = function(ctx)
			local h = ctx.hideout
			local function refused(name: string, state: any)
				local called, ok, detail = pcall(h.validate, state)
				assert(called and ok == false and type(detail) == "string", name)
				eq(
					h.plan(state, { opId = "new", expectedRevision = 0, toStage = "campfire" }).reason,
					"malformed-state",
					name
				)
			end
			for _, value in ipairs({ false, 5, "x", {} } :: { any }) do
				refused("not a state: " .. type(value), value)
			end
			refused("nil", nil)
			refused(
				"throwing metatable",
				setmetatable({}, {
					__index = function()
						error("no")
					end,
				})
			)
			local function broken(name: string, change: (any) -> ())
				local state: any = {
					revision = 2,
					stage = "tent",
					ledger = {
						{ opId = "a", toStage = "campfire", expectedRevision = 0 },
						{ opId = "b", toStage = "tent", expectedRevision = 1 },
					},
				}
				assert(h.validate(state), "control")
				change(state)
				refused(name, state)
			end
			for _, revision in ipairs({ -1, 1.5, 0 / 0, math.huge, "2", 1 } :: { any }) do
				broken("revision " .. tostring(revision), function(s)
					s.revision = revision
				end)
			end
			for _, stage in ipairs({ "castle", "", 3, false } :: { any }) do
				broken("stage " .. tostring(stage), function(s)
					s.stage = stage
				end)
			end
			broken("unknown field", function(s)
				s.plot = "plot-1"
			end)
			broken("ledger type", function(s)
				s.ledger = "x"
			end)
			broken("ledger with a key", function(s)
				s.ledger.note = 1
			end)
			broken("entry type", function(s)
				s.ledger[1] = 5
			end)
			broken("unknown entry field", function(s)
				s.ledger[1].ok = true
			end)
			for _, opId in ipairs({ "", 5, "b", string.rep("x", 65) } :: { any }) do
				broken("opId " .. tostring(opId), function(s)
					s.ledger[1].opId = opId
				end)
			end
			for _, toStage in ipairs({ "none", "castle", 1 } :: { any }) do
				broken("toStage " .. tostring(toStage), function(s)
					s.ledger[1].toStage = toStage
				end)
			end
			for _, expected in ipairs({ -1, 0.5, 2, "0", 0 / 0 } :: { any }) do
				broken("expectedRevision " .. tostring(expected), function(s)
					s.ledger[1].expectedRevision = expected
				end)
			end
			broken("more entries than revisions", function(s)
				s.revision = 1
				s.ledger[2].expectedRevision = 0
			end)
			broken("too many entries", function(s)
				s.revision = 100
				for i = 3, h.LEDGER_LIMIT + 1 do
					s.ledger[i] = { opId = "o" .. i, toStage = "tent", expectedRevision = i }
				end
			end)
		end,
	},
	{
		name = "hideout: stage grids match the three stash tiers and the plot is tier 96",
		run = function(ctx)
			local set = ctx.CD.content()
			local stages = { "campfire", "tent", "house" }
			eq(#set.stashTiers, 3, "three tiers")
			for i, stage in ipairs(stages) do
				local w, h = ctx.hideout.grid(stage)
				local tier = set.stashTiers[i]
				assert(tier.gridW == w and tier.gridH == h, stage .. " matches stash.t" .. i)
			end
			eq(set.landPlots[1].tier, 96, "plot tier")
		end,
	},
	{
		name = "hideout: source guard, pure and not tied to the camp definitions",
		run = function(ctx)
			local source = ctx.read("src/shared/Eldoria/Hideout.luau")
			assert(
				string.find(source, "CampDefs", 1, true) == nil,
				"must not mention the camp definitions module"
			)
			assert(string.find(source, "require(", 1, true) == nil, "requires nothing")
			assert(
				string.find(source, "game:", 1, true) == nil
					and string.find(source, "GetService", 1, true) == nil,
				"no services"
			)
		end,
	},
	{
		name = "settlement grid: record caps derive from the profile budgets and match the server source",
		run = function(ctx)
			eq(ctx.settlement.STASH_WEAPON_CAP, 33, "weapons 64 - 30 - 1")
			eq(ctx.settlement.STASH_SHIELD_CAP, 24, "shields 32 - 7 - 1")
			local source = ctx.read("src/server/WeaponInstances.luau")
			assert(
				string.find(
					source,
					"MAX_RECORDS_PER_PLAYER = " .. ctx.settlement.PROFILE_WEAPON_RECORDS,
					1,
					true
				),
				"weapon budget"
			)
			assert(
				string.find(source, "MAX_SHIELD_RECORDS = " .. ctx.settlement.PROFILE_SHIELD_RECORDS, 1, true),
				"shield budget"
			)
		end,
	},
	{
		name = "settlement grid: new stacks pack first-fit together with all existing stacks",
		run = function(ctx)
			local grid = gridOf(ctx, 10, 6) -- 60 cells, 30 daggers of 1x2
			local section = sectionFor(ctx, grid)
			local inv = { Dagger = 40 }
			local first = dep(ctx, inv, section, "d1", "Dagger", 30, policyOf(grid))
			assert(first.ok, "30 daggers fit: " .. tostring(first.reason))
			eq(first.inventory.Dagger, 10, "inventory debited")
			eq(#ctx.settlement.unplaced(first.section, grid), 0, "all placed")
			local more = dep(ctx, first.inventory, first.section, "d2", "Dagger", 1, policyOf(grid))
			eq(more.reason, "stash-full", "31st does not fit")
			eq(first.inventory.Dagger, 10, "inventory untouched on reject")
			local placed = ctx.settlement.layout(first.section.stash.instances, grid)
			assert(placed[first.section.stash.instances[1].instanceId].x == 1, "first-fit starts top-left")
		end,
	},
	{
		name = "settlement grid: an over-full stash keeps everything, tops up and withdraws, blocks only new stacks",
		run = function(ctx)
			local grid = gridOf(ctx, 2, 2) -- 4 cells
			local small = sectionFor(ctx, grid)
			-- import ignores the grid: 6 Wood stacks (60 units) arrive in a 4-cell stash.
			local imported = ctx.settlement.import(small, { Wood = 55 }, "imp", getItem)
			assert(imported.ok, "import never rejects")
			local section = imported.section
			eq(#section.stash.instances, 6, "six stacks kept")
			eq(#ctx.settlement.unplaced(section, grid), 2, "two stacks listed as unplaced")
			local pol = policyOf(grid)
			local top = dep(ctx, { Wood = 5 }, section, "t1", "Wood", 5, pol)
			assert(top.ok, "top-up of the existing partial stack works: " .. tostring(top.reason))
			eq(#top.section.stash.instances, 6, "no new stack")
			local blocked = dep(ctx, { Wood = 5 }, top.section, "t2", "Wood", 5, pol)
			eq(blocked.reason, "stash-full", "a new stack is blocked")
			local out = ctx.settlement.withdraw(
				{},
				top.section,
				{ opId = "w1", expectedRevision = top.section.revision, itemId = "Wood", quantity = 60 },
				getItem
			)
			assert(out.ok and out.inventory.Wood == 60, "withdraw takes everything")
			assert(ctx.settlement.validate(section), "an over-full section stays valid")
		end,
	},
	{
		name = "settlement grid: weapon and shield caps reject before anything leaves the inventory",
		run = function(ctx)
			local grid = gridOf(ctx, 10, 36)
			local pol = policyOf(grid)
			local section = sectionFor(ctx, grid)
			local backpack = { Dagger = 40, Buckler = 30, Wood = 50 }
			local snap = table.clone(backpack)
			eq(dep(ctx, backpack, section, "c1", "Dagger", 40, pol).reason, "stash-weapon-cap", "40 > 33")
			eq(dep(ctx, backpack, section, "c2", "Buckler", 30, pol).reason, "stash-shield-cap", "30 > 24")
			for k, v in pairs(snap) do
				eq(backpack[k], v, "inventory unchanged: " .. k)
			end
			local ok = dep(ctx, backpack, section, "c3", "Dagger", 33, pol)
			assert(ok.ok, "exactly the cap is accepted: " .. tostring(ok.reason))
			eq(dep(ctx, ok.inventory, ok.section, "c4", "Dagger", 1, pol).reason, "stash-weapon-cap", "34th")
			-- import and credit-back bypass the caps.
			local imp = ctx.settlement.import(ok.section, { Dagger = 10 }, "imp1", getItem)
			assert(imp.ok, "import bypasses the cap")
			local credit = table.clone(pol)
			credit.credit = true
			local back = dep(ctx, { Dagger = 5 }, imp.section, "cr", "Dagger", 5, credit)
			assert(back.ok, "credit-back bypasses the cap: " .. tostring(back.reason))
			-- Without grid mode nothing changes: the stack count capacity still applies.
			local plain = ctx.settlement.normalize(nil)
			local r = dep(ctx, { Wood = 1000 }, plain, "p1", "Wood", 1000, { securedItems = { Wood = true } })
			eq(r.reason, "stash-full", "plain mode keeps the 20 stack limit")
		end,
	},
	{
		name = "layout: the flat board packs exactly like GridInventory.autoPlace (rotation, unknown, over-stack)",
		run = function(ctx)
			local defs: { [string]: any } = {
				Bar = { width = 1, height = 3, canRotate = true, maxStack = 1 },
				Slab = { width = 2, height = 2, canRotate = true, maxStack = 5 },
				Bit = { width = 1, height = 1, canRotate = false, maxStack = 10 },
				Rod = { width = 1, height = 4, canRotate = false, maxStack = 1 },
			}
			local grid = {
				inventory = ctx.gridInventory,
				width = 5,
				height = 6,
				defs = function(id: string): any
					return defs[id]
				end,
				classify = function(): string?
					return nil
				end,
				caps = { weapon = 99, shield = 99 },
			}
			local order =
				{ "Bar", "Rod", "Slab", "Bit", "Ghost", "Bar", "Slab", "Bit", "Bar", "Rod", "Bit", "Bar" }
			local instances = {}
			for i, itemId in ipairs(order) do
				local quantity = if itemId == "Slab" and i == 7 then 9 else 1 -- one stack above maxStack
				table.insert(
					instances,
					{ instanceId = "i" .. i, itemId = itemId, quantity = quantity, secured = true }
				)
			end
			local placed, unplaced = ctx.settlement.layout(instances, grid)
			-- Reference: the same list through autoPlace.
			local board = ctx.gridInventory.new(5, 6)
			local refUnplaced = {}
			for _, inst in ipairs(instances) do
				local nextBoard, ok = ctx.gridInventory.autoPlace(board, inst, { defs = grid.defs })
				if ok then
					board = nextBoard
				else
					table.insert(refUnplaced, inst.instanceId)
				end
			end
			local got = {}
			for _, inst in ipairs(unplaced) do
				table.insert(got, inst.instanceId)
			end
			eq(table.concat(got, ","), table.concat(refUnplaced, ","), "same stacks stay unplaced")
			assert(#got >= 2, "the unknown and the over-stack are unplaced")
			local count = 0
			for id, p in pairs(board.items) do
				count += 1
				local mine = placed[id]
				assert(mine ~= nil, id .. " placed")
				eq(mine.x, p.x, id .. " x")
				eq(mine.y, p.y, id .. " y")
				eq(mine.rotated, p.rotated, id .. " rotated")
			end
			for _ in pairs(placed) do
				count -= 1
			end
			eq(count, 0, "no extra placements")
		end,
	},
	{
		name = "layout: a full 10x36 house with 360 1x1 stacks packs fast and the 361st stays unplaced",
		run = function(ctx)
			local grid = {
				inventory = ctx.gridInventory,
				width = 10,
				height = 36,
				defs = function(): any
					return { width = 1, height = 1, canRotate = false, maxStack = 10 }
				end,
				classify = function(): string?
					return nil
				end,
				caps = { weapon = 99, shield = 99 },
			}
			local instances = {}
			for i = 1, 361 do
				table.insert(
					instances,
					{ instanceId = "w" .. i, itemId = "Wood", quantity = 1, secured = true }
				)
			end
			local started = os.clock()
			local placed, unplaced = ctx.settlement.layout(instances, grid)
			local elapsed = os.clock() - started
			local n = 0
			for _ in pairs(placed) do
				n += 1
			end
			eq(n, 360, "all 360 placed")
			eq(#unplaced, 1, "one overflow")
			assert(elapsed < 0.25, "packing took " .. elapsed .. " s")
		end,
	},
	{
		name = "stage lists: Hideout, TransitRecord and RealmReturn name the same stages in the same order",
		run = function(ctx)
			local list = {}
			for _, stage in ipairs(ctx.hideout.STAGES) do
				if stage ~= "none" then
					table.insert(list, stage)
				end
			end
			eq(table.concat(ctx.record.STAGES, ","), table.concat(list, ","), "TransitRecord")
			eq(table.concat(ctx.realmReturn.STAGES, ","), table.concat(list, ","), "RealmReturn")
			eq(ctx.record.MAX_WORKBENCH, ctx.settlement.MAX_LEVEL, "TransitRecord workbench")
			eq(ctx.realmReturn.MAX_WORKBENCH, ctx.settlement.MAX_LEVEL, "RealmReturn workbench")
			local adapter = ctx.read("src/shared/Eldoria/SurvivorCoreAdapter.luau")
			local recipes = string.match(adapter, "MAX_WORKBENCH_LEVEL = (%d+)")
			eq(tonumber(recipes), ctx.settlement.MAX_LEVEL, "recipe level limit")
		end,
	},
}

return cases
