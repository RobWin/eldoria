--!strict
-- Tests for the hideout slice B1: the plot allocator and the purchase/stage logic of SettlementSession.luau.
-- Subject: { sessionModule, settlement, hideout, plots, gridInventory, getItem }.
type Case = { name: string, run: (any) -> () }

local StashPort = require("./StashPortFixture")
local PLAYER = "player-1"

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

-- Catalog: Wood is a 1x1 stack; every other id is unknown (so only Wood is stored).
local function world(ctx: any, candidates: { any }?, settlement: any?): any
	local w: any = {
		inv = { Wood = 100000, Stone = 100000, WolfPelt = 100, BanditCoin = 1000 },
		now = 0,
		warnings = {},
		canBuy = true,
		gridCalls = {},
		ops = 0,
		events = {},
	}
	w.plots = ctx.plots.new(candidates or { { id = "plotA", size = 120 } })
	w.chest = StashPort.new({
		inventory = function()
			return w.inv
		end,
		take = function(_, id: string, n: number)
			w.removes = (w.removes or 0) + 1
			if w.onRemove then
				return w.onRemove(id, n, w.removes)
			end
			w.inv[id] = (w.inv[id] or 0) - n
			return true
		end,
		give = function(_, id: string, n: number)
			w.inv[id] = (w.inv[id] or 0) + n
			return true, nil
		end,
	})
	local port = {
		projection = function()
			if w.projectionFails then
				error("projection down")
			end
			return table.clone(w.inv)
		end,
		stash = w.chest.port,
		pay = w.chest.pay,
		isLoaded = function()
			return true
		end,
		alive = function()
			return w.alive ~= false
		end,
		inRange = function()
			return w.near ~= false
		end,
		isStudio = function()
			return true
		end,
		clock = function()
			return w.now
		end,
		warn = function(text: string)
			table.insert(w.warnings, text)
		end,
		keep = function()
			return 0
		end,
		hideout = ctx.hideout,
		plots = w.plots,
		changed = function(_, stage: string, plot: string?)
			table.insert(w.events, { stage = stage, plot = plot })
		end,
		canPurchase = function()
			return w.canBuy
		end,
		userId = function()
			return 42
		end,
		grid = function(player: any, stage: any)
			table.insert(w.gridCalls, { player = player, stage = stage })
			local gw, gh = ctx.hideout.grid(stage or "campfire")
			return {
				inventory = ctx.gridInventory,
				width = gw,
				height = gh,
				defs = function(id: string): any
					if id ~= "Wood" then
						return nil
					end
					return { width = 1, height = 1, canRotate = false, maxStack = 10 }
				end,
				classify = function(): string?
					return nil
				end,
				caps = { weapon = 99, shield = 99 },
			}
		end,
	}
	w.session = ctx.sessionModule.new(settlement or ctx.settlement, ctx.getItem, port)
	w.session.join(PLAYER)
	function w.raw(request: any): any
		w.now += 1
		return w.session.handle(PLAYER, request)
	end
	function w.buy(stage: string, opId: string?): any
		w.ops += 1
		return w.raw({
			kind = "purchase",
			opId = opId or ("buy-" .. w.ops),
			expectedRevision = w.session.view(PLAYER).hideout.revision,
			toStage = stage,
		})
	end
	function w.deposit(quantity: number): any
		w.ops += 1
		return w.raw({
			kind = "deposit",
			opId = "dep-" .. w.ops,
			expectedRevision = w.session.view(PLAYER).revision,
			itemId = "Wood",
			quantity = quantity,
		})
	end
	return w
end

-- Inventory, stage, capacity and plot in one comparable string.
local function stateOf(w: any): string
	local view = w.session.view(PLAYER)
	return table.concat({
		"wood " .. (w.inv.Wood or 0),
		"stone " .. (w.inv.Stone or 0),
		"pelt " .. (w.inv.WolfPelt or 0),
		"gold " .. (w.inv.BanditCoin or 0),
		view.hideout.stage,
		"rev " .. view.hideout.revision,
		"section " .. view.revision,
		"cap " .. view.capacity,
		"plot " .. tostring(w.plots.plotOf(42)) .. "/" .. tostring(view.hideout.plot),
	}, ", ")
end

local cases: { Case } = {
	{
		name = "price: every stage takes exactly its cost once; a replay and every refusal take nothing",
		run = function(ctx)
			local w = world(ctx)
			w.inv = { Wood = 31, Stone = 13, WolfPelt = 1, BanditCoin = 12 }
			local cost = w.session.view(PLAYER).hideout.cost
			eq(cost[1].itemId .. cost[1].have .. "/" .. cost[1].count, "Stone13/3", "shown price")
			eq(cost[2].itemId .. cost[2].have .. "/" .. cost[2].count, "Wood31/6", "shown price")
			eq(ctx.sessionModule.canAfford(cost), true, "affordable")
			assert(w.buy("campfire", "same").ok, "campfire")
			eq(w.inv.Wood .. " " .. w.inv.Stone .. " " .. w.inv.BanditCoin, "25 10 12", "campfire price")
			local after = stateOf(w)
			local again =
				w.raw({ kind = "purchase", opId = "same", expectedRevision = 0, toStage = "campfire" })
			eq(again.code, "replayed", "replay")
			eq(
				w.raw({ kind = "purchase", opId = "x", expectedRevision = 0, toStage = "tent" }).code,
				"stale-revision",
				"stale"
			)
			eq(w.buy("house").code, "stage-skip", "skip")
			eq(stateOf(w), after, "nothing paid")
			assert(w.buy("tent").ok, "tent")
			eq(w.inv.Wood .. " " .. w.inv.WolfPelt .. " " .. w.inv.BanditCoin, "15 0 8", "tent price")
			assert(w.buy("house").ok, "house")
			eq(w.inv.Wood .. " " .. w.inv.Stone .. " " .. w.inv.BanditCoin, "0 0 0", "house price")
			eq(w.session.view(PLAYER).hideout.cost, nil, "no next stage")
			eq(#w.warnings, 0, "no warnings")
		end,
	},
	{
		name = "price: too little of one item or no free plot refuses before anything is taken or reserved",
		run = function(ctx)
			local w = world(ctx)
			w.inv = { Wood = 6, Stone = 2 }
			local before = stateOf(w)
			local result = w.buy("campfire")
			eq(result.code, "insufficient-material", "short")
			eq(ctx.sessionModule.canAfford(result.state.hideout.cost), false, "shown as short")
			w.inv.Stone = 3
			w.plots.reserve(7) -- somebody else holds the only plot
			eq(w.buy("campfire").code, "no-plot", "no plot")
			w.plots.release(7)
			w.inv.Stone = 2
			eq(stateOf(w), before, "nothing changed")
			eq(w.removes, nil, "nothing was taken")
			-- Every stage has a price made of known materials; "none" has none.
			for index, stage in ipairs(ctx.hideout.STAGES) do
				eq(ctx.hideout.cost(stage) ~= nil, index > 1, "price of " .. stage)
			end
			eq(ctx.hideout.cost("castle"), nil, "unknown stage")
		end,
	},
	{
		name = "price: a price that cannot be paid as a whole costs nothing and frees the new plot",
		run = function(ctx)
			local w = world(ctx)
			w.inv = { Wood = 6, Stone = 3 }
			local before = stateOf(w)
			w.onRemove = function(id: string, n: number, call: number)
				w.inv[id] -= if call == 1 then n else 2 -- the second one is partial, then reports success
				return true
			end
			local result = w.buy("campfire")
			eq(result.code, "purchase-failed", "code")
			eq(result.ok, false, "ok")
			eq(stateOf(w), before, "nothing paid, no stage, no plot")
			eq(w.plots.freeCount(), 1, "the plot is free again")
			eq(#w.events, 0, "nothing announced")
			eq(#w.warnings, 0, "nothing lost")
			w.onRemove = nil
			assert(w.buy("campfire").ok, "the next try works")
		end,
	},
	{
		name = "price: a stage that cannot be applied costs nothing; an own plot stays, a new one is freed",
		run = function(ctx)
			local settlement = table.clone(ctx.settlement)
			local w = world(ctx, nil, settlement)
			settlement.gridCapacity = function()
				error("boom")
			end
			local before = stateOf(w)
			eq(w.buy("campfire").code, "purchase-failed", "first stage")
			eq(stateOf(w), before, "nothing paid, no stage, no plot")
			settlement.gridCapacity = ctx.settlement.gridCapacity
			assert(w.buy("campfire").ok, "works again")
			settlement.gridCapacity = function()
				error("boom")
			end
			before = stateOf(w)
			eq(w.buy("tent").code, "purchase-failed", "second stage")
			eq(stateOf(w), before, "nothing paid, campfire and plot stay")
			eq(w.plots.plotOf(42), "plotA", "own plot kept")
			eq(w.chest.pays, 1, "the price is only taken once the stage is complete")
			eq(#w.warnings, 2, "both failures are logged")
		end,
	},
	{
		name = "plots: one plot of at least 96 per key, release frees it, none free returns nil",
		run = function(ctx)
			local plots = ctx.plots.new({
				{ id = "small", size = 50 },
				{ id = "a", size = 96 },
				{ id = "b", size = 200 },
				{ id = "a", size = 300 },
			})
			eq(plots.freeCount(), 2, "the small one and the duplicate are no candidates")
			eq(plots.reserve(1), "a", "first fit")
			eq(plots.reserve(1), "a", "same key, same plot")
			eq(plots.reserve(2), "b", "second key")
			eq(plots.reserve(3), nil, "none free")
			eq(plots.plotOf(3), nil, "nothing recorded")
			plots.release(1)
			eq(plots.reserve(3), "a", "freed plot")
			plots.release(99) -- unknown key: no change
			eq(plots.freeCount(), 0, "all taken")
			eq(plots.reserve(nil), nil, "no key")
		end,
	},
	{
		name = "purchase: plan, reserve the plot, commit stage and capacity in one step",
		run = function(ctx)
			local w = world(ctx)
			eq(w.session.view(PLAYER).capacity, 20, "no stage: 20")
			local r = w.buy("campfire")
			assert(r.ok, tostring(r.code))
			eq(r.code, "purchased", "code")
			local view = w.session.view(PLAYER)
			eq(view.capacity, 150, "campfire 10x15")
			eq(view.hideout.stage, "campfire", "stage")
			eq(view.hideout.plot, "plotA", "plot")
			eq(w.plots.plotOf(42), "plotA", "reserved")
			assert(w.buy("tent").ok, "tent")
			eq(w.session.view(PLAYER).capacity, 240, "tent 10x24")
			assert(w.buy("house").ok, "house")
			eq(w.session.view(PLAYER).capacity, 360, "house 10x36")
			eq(w.plots.freeCount(), 0, "one plot only")
		end,
	},
	{
		name = "purchase: replay reserves nothing; stale, skip, duplicate and reused ids change nothing",
		run = function(ctx)
			local w = world(ctx)
			assert(w.buy("campfire", "same").ok, "first")
			w.plots.release(42) -- a replay must not reserve again
			local again =
				w.raw({ kind = "purchase", opId = "same", expectedRevision = 0, toStage = "campfire" })
			assert(again.ok and again.code == "replayed", "replayed: " .. tostring(again.code))
			eq(w.plots.plotOf(42), nil, "the replay reserved nothing")
			w.plots.reserve(42)
			local revision = w.session.view(PLAYER).revision
			eq(w.buy("house").code, "stage-skip", "skip")
			eq(w.buy("campfire").code, "stage-duplicate", "duplicate")
			eq(
				w.raw({ kind = "purchase", opId = "x", expectedRevision = 5, toStage = "tent" }).code,
				"stale-revision",
				"stale"
			)
			eq(
				w.raw({ kind = "purchase", opId = "same", expectedRevision = 1, toStage = "tent" }).code,
				"op-id-reused",
				"reused"
			)
			eq(
				w.raw({ kind = "purchase", opId = "y", expectedRevision = 1, toStage = "castle" }).code,
				"invalid-stage",
				"unknown"
			)
			eq(
				w.raw({ kind = "purchase", opId = "z", expectedRevision = 1 }).code,
				"invalid-stage",
				"no stage"
			)
			eq(w.session.view(PLAYER).revision, revision, "nothing changed")
			eq(w.session.view(PLAYER).hideout.stage, "campfire", "stage kept")
		end,
	},
	{
		name = "purchase: no grant permission, no free plot, dead and out of range change nothing",
		run = function(ctx)
			local w = world(ctx)
			w.canBuy = false
			local r = w.buy("campfire")
			assert(not r.ok, "refused")
			eq(r.code, "purchases-unavailable", "code")
			eq(r.message, "Purchases are not available.", "message")
			eq(w.session.view(PLAYER).hideout.stage, "none", "no stage")
			eq(w.session.view(PLAYER).capacity, 20, "capacity")
			eq(w.plots.plotOf(42), nil, "no plot")
			w.canBuy = true
			w.alive = false
			eq(w.buy("campfire").code, "dead", "dead")
			w.alive = true
			w.near = false
			eq(w.buy("campfire").code, "out-of-range", "range")
			w.near = true

			local none = world(ctx, {})
			local refused = none.buy("campfire")
			eq(refused.code, "no-plot", "no plot free")
			eq(none.session.view(PLAYER).hideout.stage, "none", "stage unchanged")
			eq(none.session.view(PLAYER).capacity, 20, "capacity unchanged")
			eq(none.session.view(PLAYER).hideout.revision, 0, "hideout state unchanged")
			-- A rate-limited request is refused before anything is read.
			local fast = world(ctx)
			fast.session.handle(PLAYER, { kind = "refresh" })
			eq(fast.session.handle(PLAYER, { kind = "refresh" }).code, "rate-limited", "rate")
		end,
	},
	{
		name = "capacity: 21+ stacks keep every operation and the departure packing working with a stage",
		run = function(ctx)
			local w = world(ctx)
			assert(w.buy("campfire").ok, "stage")
			w.inv = { Wood = 100000 } -- the catalog of this world stores only Wood
			-- 40 stacks of Wood (maxStack 10 in the grid): 400 units.
			local r = w.deposit(99)
			assert(r.ok, "deposit: " .. tostring(r.code))
			for _ = 1, 3 do
				assert(w.deposit(99).ok, "more")
			end
			assert(#w.session.view(PLAYER).stash == 1, "one item row")
			assert(
				w.session.view(PLAYER).stacks > 20,
				"more than 20 stacks: " .. w.session.view(PLAYER).stacks
			)
			local w2 = w.raw({
				kind = "withdraw",
				opId = "wd",
				expectedRevision = w.session.view(PLAYER).revision,
				itemId = "Wood",
				quantity = 5,
			})
			assert(w2.ok, "withdraw: " .. tostring(w2.code))
			-- Departure packing: the carried wood goes into the chest on top of 40 stacks.
			local stash, code, extras = w.session.freeze(PLAYER)
			assert(stash ~= nil, "freeze: " .. tostring(code))
			assert((stash :: any).Wood > 300, "all of it packed")
			eq(extras.stage, "campfire", "the stage travels")
			w.session.release(PLAYER, true)
			eq(w.session.view(PLAYER).capacity, 150, "capacity kept after travelling")
			eq(w.session.view(PLAYER).hideout.stage, "campfire", "stage kept after travelling")
			-- The grid is asked per player and per stage.
			local last = w.gridCalls[#w.gridCalls]
			eq(last.player, PLAYER, "grid player")
			eq(last.stage, "campfire", "grid stage")
		end,
	},
	{
		name = "arrival: the stage applies before the stash import (also when refused), the higher stage wins, bad ones drop",
		run = function(ctx)
			local w = world(ctx)
			-- An unknown item can never be stored: it is reported and left out, the stage is not.
			assert(w.session.import(PLAYER, { Ghost = 3 }, "a1", { stage = "tent" }), "queued")
			eq(w.session.view(PLAYER).hideout.stage, "tent", "applied although nothing could be stored")
			eq(#w.warnings, 1, "the lost items are named")
			assert(string.find(w.warnings[1], "3x Ghost", 1, true), w.warnings[1])
			eq(w.session.view(PLAYER).capacity, 240, "capacity with it")
			eq(w.plots.plotOf(42), "plotA", "plot re-reserved on arrival")
			assert(w.session.import(PLAYER, { Wood = 7 }, "a2", { stage = "campfire" }), "late, lower")
			eq(w.session.view(PLAYER).hideout.stage, "tent", "the higher stage stays")
			assert(w.session.import(PLAYER, { Wood = 1 }, "a3", { stage = "house" }), "higher")
			eq(w.session.view(PLAYER).hideout.stage, "house", "raised")
			eq(w.session.view(PLAYER).capacity, 360, "capacity")
			local bad = world(ctx)
			assert(bad.session.import(PLAYER, { Wood = 5 }, "b1", { stage = "castle" }), "bad stage")
			assert(bad.session.import(PLAYER, { Wood = 5 }, "b2", { stage = 7 }), "bad type")
			assert(bad.session.import(PLAYER, { Wood = 5 }, "b3", nil), "no extras")
			eq(bad.session.view(PLAYER).hideout.stage, "none", "dropped")
			eq(bad.session.view(PLAYER).capacity, 20, "20")
			eq(bad.session.view(PLAYER).stash[1].count, 15, "the items arrived")
		end,
	},
	{
		name = "arrival: no free plot keeps the stage and the grid and the chest still works; leave frees the plot",
		run = function(ctx)
			local w = world(ctx, { { id = "only", size = 100 } })
			w.plots.reserve(7) -- somebody else holds the only plot
			assert(w.session.import(PLAYER, { Wood = 5 }, "c1", { stage = "tent" }), "arrival")
			local view = w.session.view(PLAYER)
			eq(view.hideout.stage, "tent", "stage kept")
			eq(view.hideout.plot, nil, "no plot")
			eq(view.capacity, 240, "grid kept")
			assert(w.deposit(3).ok, "the chest works")
			w.plots.release(7)
			assert(w.session.import(PLAYER, { Wood = 1 }, "c2", { stage = "tent" }), "next arrival")
			eq(w.session.view(PLAYER).hideout.plot, "only", "re-reserved")
			w.session.leave(PLAYER)
			eq(w.plots.plotOf(42), nil, "released on leave")
		end,
	},
	{
		name = "hook: purchase, silent import and leave fire (stage, plot); a removal comes first when the plot changes",
		run = function(ctx)
			local w = world(ctx)
			eq(#w.events, 0, "nothing yet")
			assert(w.buy("campfire").ok, "buy")
			eq(#w.events, 1, "purchase fires once")
			eq(w.events[1].stage, "campfire", "stage")
			eq(w.events[1].plot, "plotA", "plot")
			assert(w.buy("tent").ok, "tent")
			eq(#w.events, 2, "stage change fires")
			eq(w.events[2].stage, "tent", "tent")
			eq(w.events[2].plot, "plotA", "same plot")
			w.session.leave(PLAYER)
			eq(#w.events, 3, "leave fires")
			eq(w.events[3].stage, "none", "removal stage")
			eq(w.events[3].plot, nil, "removal plot")
			-- a silent arrival of a player who never opened the chest
			local silent = world(ctx)
			assert(silent.session.import(PLAYER, { Wood = 1 }, "s1", { stage = "tent" }), "import")
			eq(#silent.events, 1, "import fires")
			eq(silent.events[1].stage, "tent", "imported stage")
			eq(silent.events[1].plot, "plotA", "imported plot")
			assert(silent.session.import(PLAYER, { Wood = 1 }, "s2", { stage = "tent" }), "same again")
			eq(#silent.events, 1, "an unchanged state does not fire")
		end,
	},
	{
		name = "hook: an arrival with a higher stage fires once and keeps the recorded plot",
		run = function(ctx)
			local w = world(ctx, { { id = "p1", size = 100 }, { id = "p2", size = 100 } })
			assert(w.buy("campfire").ok, "buy")
			eq(w.events[1].plot, "p1", "first plot")
			assert(w.session.import(PLAYER, { Wood = 1 }, "r1", { stage = "tent" }), "arrival")
			local view = w.session.view(PLAYER)
			eq(view.hideout.plot, "p1", "the record still names p1 (no duplicate release)")
			eq(#w.events, 2, "only the stage changed")
		end,
	},
	{
		name = "view: stashGrid is nil without a stage, then lists cells, unplaced and is cached per revision",
		run = function(ctx)
			local w = world(ctx)
			eq(w.session.view(PLAYER).stashGrid, nil, "no stage, no grid")
			assert(w.buy("campfire").ok, "buy")
			assert(w.deposit(25).ok, "deposit") -- maxStack 10: 10 + 10 + 5
			local grid = w.session.view(PLAYER).stashGrid
			eq(grid.width, 10, "width")
			eq(grid.height, 15, "height")
			eq(#grid.cells, 3, "three stacks")
			eq(grid.cells[1].x, 1, "first cell x")
			eq(grid.cells[1].y, 1, "first cell y")
			eq(grid.cells[1].w, 1, "w")
			eq(grid.cells[3].quantity, 5, "third quantity")
			eq(#grid.unplaced, 0, "all placed")
			local calls = #w.gridCalls
			local again = w.session.view(PLAYER).stashGrid
			assert(again == grid, "same table from the cache")
			eq(#w.gridCalls, calls, "no recompute without a change")
		end,
	},
	{
		name = "plots: select keeps only plots of 96 or more, sorted by PlotId; slotCandidates are fixed fitting ids",
		run = function(ctx)
			local list: { any } = {
				{ plotId = "b", name = "x", sizeX = 100, sizeZ = 200 },
				{ plotId = "a", name = "y", sizeX = 96, sizeZ = 96 },
				{ plotId = "c", name = "z", sizeX = 300, sizeZ = 95 },
				{ name = "n2", sizeX = 100, sizeZ = 100 },
				{ name = "n1", sizeX = 100, sizeZ = 100 },
			}
			local picked = ctx.plots.select(list)
			eq(#picked, 4, "the narrow one is out")
			eq(picked[1], 2, "a first")
			eq(picked[2], 1, "then b")
			eq(picked[3], 5, "no id: by name n1")
			eq(picked[4], 4, "then n2")
			eq(#ctx.plots.select({}), 0, "empty")
			local plots = ctx.plots.new(ctx.plots.slotCandidates(3))
			eq(plots.freeCount(), 3, "three slots")
			eq(plots.reserve(1), "plot-1", "fixed id")
		end,
	},
	{
		name = "refreshPlots: a stage imported before the plot positions existed gets its plot and is announced",
		run = function(ctx)
			local w = world(ctx)
			local real = w.plots.reserve
			local open = false
			w.plots.reserve = function(key: any): any
				if not open then
					return nil -- the world has no plot positions yet
				end
				return real(key)
			end
			assert(w.session.import(PLAYER, { Wood = 5 }, "r1", { stage = "tent" }), "arrival")
			eq(w.session.view(PLAYER).hideout.plot, nil, "no plot yet")
			eq(w.events[#w.events].stage, "tent", "the stage is announced")
			eq(w.events[#w.events].plot, nil, "without a plot")
			local before = #w.events
			w.session.refreshPlots()
			eq(#w.events, before, "still nothing to place")
			open = true
			w.session.refreshPlots()
			eq(w.session.view(PLAYER).hideout.plot, "plotA", "plot reserved")
			eq(#w.events, before + 1, "one announcement")
			eq(w.events[#w.events].plot, "plotA", "with the plot")
			eq(w.events[#w.events].stage, "tent", "and the stage")
			w.session.refreshPlots()
			eq(#w.events, before + 1, "idempotent")
			local none = world(ctx)
			none.session.refreshPlots()
			eq(#none.events, 0, "a player without a stage is not announced")
			eq(none.plots.plotOf(42), nil, "and gets no plot")
		end,
	},
	{
		name = "upgrade: a stage without a plot reserves one after the purchase and before the announcement",
		run = function(ctx)
			local w = world(ctx, { { id = "only", size = 100 } })
			w.plots.reserve(7) -- somebody else holds the only plot
			assert(w.session.import(PLAYER, { Wood = 5 }, "u1", { stage = "campfire" }), "arrival")
			eq(w.session.view(PLAYER).hideout.plot, nil, "no plot")
			w.plots.release(7)
			local before = #w.events
			local result = w.buy("tent")
			assert(result.ok, "the upgrade works: " .. tostring(result.code))
			local view = w.session.view(PLAYER)
			eq(view.hideout.stage, "tent", "stage")
			eq(view.hideout.plot, "only", "plot reserved by the upgrade")
			eq(#w.events, before + 1, "one announcement")
			eq(w.events[#w.events].stage, "tent", "announced with the new stage")
			eq(w.events[#w.events].plot, "only", "and the plot")
		end,
	},
	{
		name = "upgrade: no free plot does not refuse the upgrade",
		run = function(ctx)
			local w = world(ctx, { { id = "only", size = 100 } })
			w.plots.reserve(7)
			assert(w.session.import(PLAYER, { Wood = 5 }, "u2", { stage = "campfire" }), "arrival")
			local result = w.buy("tent")
			assert(result.ok, "the upgrade is not refused: " .. tostring(result.code))
			local view = w.session.view(PLAYER)
			eq(view.hideout.stage, "tent", "stage raised")
			eq(view.hideout.plot, nil, "still no plot")
			eq(view.capacity, 240, "grid of the new stage")
			eq(w.events[#w.events].stage, "tent", "announced")
			eq(w.events[#w.events].plot, nil, "without a plot")
		end,
	},
	{
		name = "view: hideout.canPurchase follows the port permission",
		run = function(ctx)
			local w = world(ctx)
			w.canBuy = true
			eq(w.session.view(PLAYER).hideout.canPurchase, true, "allowed")
			w.canBuy = false
			eq(w.session.view(PLAYER).hideout.canPurchase, false, "not allowed")
		end,
	},
	{
		name = "unverified purchase: the hideout revision rises, no resend runs again, a fresh revision buys once",
		run = function(ctx)
			local w = world(ctx)
			w.inv = { Wood = 40, Stone = 10, BanditCoin = 20 }
			eq(w.session.view(PLAYER).hideout.revision, 0, "start")
			-- The price leaves the inventory, then the inventory cannot be read any more.
			w.onRemove = function(id: string, n: number)
				w.inv[id] -= n
				w.projectionFails = true
				return true
			end
			local request: any =
				{ kind = "purchase", opId = "lost", expectedRevision = 0, toStage = "campfire" }
			local result = w.raw(request)
			w.projectionFails, w.onRemove = false, nil
			eq(result.code, "unverified", "code")
			eq(result.ok, false, "ok")
			local view = w.session.view(PLAYER)
			eq(view.hideout.revision, 1, "the hideout revision rose")
			eq(view.hideout.stage, "none", "no stage")
			eq(w.plots.plotOf(42), nil, "the plot is free again")
			eq(w.inv.Wood .. " " .. w.inv.Stone, "34 7", "the price is gone")
			local held, removed, warned = stateOf(w), w.removes, #w.warnings
			local function expectNoRun(what: string, sent: any, code: string)
				local answer = w.raw(sent)
				eq(answer.code, code, what .. ": code")
				eq(answer.ok, false, what .. ": ok")
				eq(stateOf(w), held, what .. ": state")
				eq(w.removes, removed, what .. ": nothing taken")
				eq(#w.warnings, warned, what .. ": nothing new to warn about")
			end
			local function changed(edit: (any) -> ()): any
				local copy = table.clone(request)
				edit(copy)
				return copy
			end
			expectNoRun("exact resend", table.clone(request), "unverified")
			expectNoRun(
				"another stage",
				changed(function(r)
					r.toStage = "tent"
				end),
				"op-id-reused"
			)
			expectNoRun(
				"another revision",
				changed(function(r)
					r.expectedRevision = 1
				end),
				"op-id-reused"
			)
			expectNoRun(
				"another kind",
				{ kind = "upgrade", opId = "lost", expectedRevision = 0 },
				"op-id-reused"
			)
			local fresh: any =
				{ kind = "purchase", opId = "again", expectedRevision = 0, toStage = "campfire" }
			expectNoRun("new id, old revision", fresh, "stale-revision")
			fresh.expectedRevision = w.session.view(PLAYER).hideout.revision
			local bought = w.raw(fresh)
			eq(bought.code, "purchased", "fresh revision")
			eq(w.session.view(PLAYER).hideout.stage, "campfire", "stage")
			eq(w.inv.Wood .. " " .. w.inv.Stone, "28 4", "paid by the new intent only")
			local taken = w.removes
			eq(w.raw(table.clone(fresh)).code, "replayed", "ordinary replay")
			eq(w.removes, taken, "nothing taken again")
		end,
	},
	{
		name = "unverified travel packing raises the section revision, so the grid is not served stale",
		run = function(ctx)
			local w = world(ctx)
			assert(w.buy("campfire").ok, "buy")
			w.inv = { Wood = 30 }
			assert(w.deposit(5).ok, "deposit")
			local function placed(grid: any): number
				local sum = 0
				for _, cell in ipairs(grid.cells) do
					sum += cell.quantity
				end
				return sum
			end
			local before = w.session.view(PLAYER)
			eq(placed(before.stashGrid), 5, "cached grid")
			-- The packing call commits, then the chest cannot be read any more.
			w.onRemove = function(id: string, n: number)
				w.inv[id] -= n
				w.chest.missing = true
				return true
			end
			local stash, code = w.session.freeze(PLAYER)
			w.onRemove, w.chest.missing = nil, false
			eq(stash, nil, "no departure")
			eq(code, "not_removed", "refused")
			local after = w.session.view(PLAYER)
			eq(after.revision, before.revision + 1, "the revision rose")
			assert(after.stashGrid ~= before.stashGrid, "not the cached table")
			eq(placed(after.stashGrid), 30, "the grid shows what is in the chest")
			eq(after.stash[1].count, 30, "the list agrees")
			eq((w.inv.Wood or 0) + after.stash[1].count, 30, "no unit lost or made")
			eq(#w.warnings, 1, "warned once")
		end,
	},
	{
		name = "view: the grid is never cached while the chest is unreadable",
		run = function(ctx)
			local w = world(ctx)
			assert(w.buy("campfire").ok, "buy")
			assert(w.deposit(25).ok, "deposit")
			local grid = w.session.view(PLAYER).stashGrid
			eq(#grid.cells, 3, "three stacks")
			local calls = #w.gridCalls
			w.chest.missing = true
			eq(#w.session.view(PLAYER).stashGrid.cells, 0, "nothing to show while unreadable")
			eq(#w.gridCalls, calls + 1, "recomputed, not taken from the cache")
			eq(#w.session.view(PLAYER).stashGrid.cells, 0, "still nothing")
			eq(#w.gridCalls, calls + 2, "and not cached")
			w.chest.missing = false
			local back = w.session.view(PLAYER).stashGrid
			eq(#back.cells, 3, "the real content again")
			eq(#w.gridCalls, calls + 3, "the empty view was not kept")
			assert(w.session.view(PLAYER).stashGrid == back, "cached again once readable")
			eq(#w.gridCalls, calls + 3, "no recompute")
		end,
	},
}

return cases
