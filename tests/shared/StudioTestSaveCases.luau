--!strict
-- Tests for src/server/StudioTestSave.luau and SettlementSession.testSnapshot (ADR 0028, Studio hub only).
-- The store, the clock, the scheduler and the inventory are fakes; the settlement session is the real one.
-- Subject: { testSave, sessionModule, settlement, hideout, getItem, read }.
type Case = { name: string, run: (any) -> () }

local KEY = "s_77_42"
local StashPort = require("./StashPortFixture")
local STARTERS = { "OldSword", "StoneAxe", "StonePickaxe" }

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local function sameMap(got: any, want: any, message: string)
	for key, value in pairs(want) do
		eq(got[key], value, message .. " " .. tostring(key))
	end
	for key, value in pairs(got) do
		eq(value, want[key], message .. " " .. tostring(key))
	end
end

local function record(): any
	return {
		v = 1,
		savedAt = 5,
		carried = { StonePickaxe = 1, Wood = 7, BanditCoin = 12 },
		worn = { weapon1 = "Shortbow" },
		chest = { Wood = 30, Herb = 2 },
		stage = "tent",
		workbench = 2,
	}
end

-- One server. `data` is the store content and outlives it; pass it to the next world to play the next session.
local function world(ctx: any, data: any, options: any?): any
	local opt = options or {}
	local w: any = {
		data = data,
		now = 100,
		load = "Ready",
		inv = nil, -- [itemId] = count, nil = no inventory yet
		slots = {},
		kit = false,
		attribute = {},
		logs = {},
		warnings = {},
		reads = 0,
		writes = 0,
		replaces = 0,
	}
	local waiting: { any } = {} -- { at, thread or fn }

	local function resume(thread: thread, ...: any)
		local ok, err = coroutine.resume(thread, ...)
		assert(ok, err)
	end
	-- Runs everything that is due up to `seconds` later, in time order.
	function w.advance(seconds: number)
		local target = w.now + seconds
		while true do
			local best: number? = nil
			for i, item in ipairs(waiting) do
				if item.at <= target and (best == nil or item.at < waiting[best].at) then
					best = i
				end
			end
			if best == nil then
				break
			end
			local item = table.remove(waiting, best) :: any
			w.now = math.max(w.now, item.at)
			resume(coroutine.create(function()
				if type(item.run) == "thread" then
					resume(item.run)
				else
					item.run()
				end
			end))
		end
		w.now = target
	end
	local function sleep(seconds: number)
		table.insert(waiting, { at = w.now + seconds, run = coroutine.running() })
		coroutine.yield()
	end
	function w.spawn(fn: () -> ())
		resume(coroutine.create(fn))
	end

	w.chest = StashPort.new({
		inventory = function()
			return w.inv
		end,
		take = function(_, id: string, n: number)
			if w.onRemove then
				w.onRemove()
			end
			w.inv[id] = if w.inv[id] > n then w.inv[id] - n else nil
		end,
		give = function(_, id: string, n: number)
			w.inv[id] = (w.inv[id] or 0) + n
			return true
		end,
	})
	w.session = ctx.sessionModule.new(ctx.settlement, ctx.getItem, {
		hideout = ctx.hideout,
		stash = w.chest.port,
		pay = w.chest.pay,
		projection = function()
			return table.clone(w.inv or {})
		end,
		worn = function()
			return table.clone(w.slots)
		end,
		detachWorn = function() end,
		equipArrived = function(_, slot: string, id: string)
			w.slots[slot] = id
			w.inv[id] = if w.inv[id] > 1 then w.inv[id] - 1 else nil
		end,
		isLoaded = function()
			return true
		end,
		alive = function()
			return true
		end,
		inRange = function()
			return true
		end,
		isStudio = function()
			return true
		end,
		depositRule = function()
			return true
		end,
		lootReady = function()
			return w.kit
		end,
		clock = function()
			return w.now
		end,
		warn = function(text: string)
			table.insert(w.warnings, text)
		end,
	})
	w.save = ctx.testSave.new({
		isStudio = opt.isStudio ~= false,
		role = opt.role or "hub",
		placeId = 77,
		store = {
			read = function(key: string): any
				w.reads += 1
				if opt.readSeconds then
					sleep(opt.readSeconds)
				end
				if opt.apiOff then
					error("403 API access")
				end
				return data[key]
			end,
			write = function(key: string, value: any)
				if w.writeSeconds then
					sleep(w.writeSeconds)
				end
				assert(not opt.apiOff, "403 API access")
				w.writes += 1
				data[key] = value
			end,
		},
		clock = function()
			return w.now
		end,
		sleep = sleep,
		spawn = w.spawn,
		delay = function(seconds: number, fn: () -> ())
			table.insert(waiting, { at = w.now + seconds, run = fn })
		end,
		userId = function()
			return 42
		end,
		nameOf = tostring,
		publish = function(player: any, state: string)
			w.attribute[player] = state
		end,
		loadState = function()
			return w.load
		end,
		isKnownItem = function(id: string)
			return ctx.getItem(id) ~= nil
		end,
		replace = function(_, counts: any)
			w.replaces += 1
			w.inv = table.clone(counts)
			if opt.breakReplace then
				w.inv.Wood = 1
			end
			return table.clone(w.inv)
		end,
		import = if opt.breakImport
			then function()
				return true
			end
			else w.session.import,
		view = w.session.view,
		snapshot = function(player: any, importId: string?)
			return if w.inv then w.session.testSnapshot(player, importId) else nil
		end,
		log = function(text: string)
			table.insert(w.logs, text)
		end,
		warn = function(text: string)
			table.insert(w.warnings, text)
		end,
	})
	-- The starter kit as the server does it: a top-up of what is not owned, then the arrivals.
	function w.giveKit(player: any)
		local action = ctx.testSave.starterKitAction(true, w.attribute[player], "grant")
		if action ~= "grant" then
			return action
		end
		w.inv = w.inv or {}
		for _, id in ipairs(STARTERS) do
			local owned = (w.inv[id] or 0) > 0
			for _, worn in pairs(w.slots) do
				owned = owned or worn == id
			end
			if not owned then
				w.inv[id] = 1
			end
		end
		w.kit = true
		w.session.deliverLoot(player)
		return action
	end
	function w.join(player: any, nonce: string?)
		w.session.join(player)
		w.spawn(function()
			w.save.join(player, nonce)
		end)
	end
	function w.leave(player: any)
		-- The other leave handlers may run first: everything is gone before the save hears of it.
		w.session.leave(player)
		w.inv, w.slots = nil, {}
		w.spawn(function()
			w.save.leave(player)
		end)
	end
	return w
end

local cases: { Case } = {
	{
		name = "test save: only a Studio hub is active; a live server, a realm and the sandbox get nothing and wait for nothing",
		run = function(ctx)
			local t = ctx.testSave
			for _, row in
				ipairs({
					{ true, "hub", true } :: { any },
					{ false, "hub", false } :: { any },
					{ nil, "hub", false } :: { any },
					{ true, "realm", false } :: { any },
					{ true, "sandbox", false } :: { any },
					{ false, "realm", false } :: { any },
					{ true, nil, false } :: { any },
				} :: { any })
			do
				local label = tostring(row[1]) .. " " .. tostring(row[2])
				eq(t.isActive(row[1], row[2]), row[3], label)
				for _, state in ipairs({ "pending", "restored", "none", "failed", "" }) do
					if not row[3] then
						eq(t.starterKitAction(false, state, "grant"), "grant", label .. " starter kit")
						eq(t.joinGrantAction(false, state, "grant"), "grant", label .. " join grant")
					end
				end
				eq(t.starterKitAction(false, nil, "grant"), "grant", label .. " no attribute")
			end
			for _, options in ipairs({ { isStudio = false } :: any, { role = "realm" }, { role = "sandbox" } }) do
				local w = world(ctx, { [KEY] = record() }, options)
				eq(w.save, nil, "no test save object")
				eq(w.reads + w.writes, 0, "the store is not touched")
			end
		end,
	},
	{
		name = "test save: grants wait for a final state; restored skips the test kit but never the starter kit",
		run = function(ctx)
			local t = ctx.testSave
			for _, row in
				ipairs({
					{ false, "wait", "wait" } :: { any },
					{ "pending", "wait", "wait" },
					{ "restored", "grant", "skip" },
					{ "none", "grant", "grant" },
					{ "failed", "grant", "grant" },
				} :: { any })
			do
				local state = row[1] or nil
				eq(t.starterKitAction(true, state, "grant"), row[2], "starter kit " .. tostring(state))
				eq(t.joinGrantAction(true, state, "grant"), row[3], "test kit " .. tostring(state))
				for _, action in ipairs({ "wait", "skip" }) do
					eq(t.starterKitAction(true, state, action), action, "the load state decides first")
					eq(t.joinGrantAction(true, state, action), action, "the load state decides first")
				end
			end
		end,
	},
	{
		name = "test save: a whole session comes back in the next one and nothing is doubled",
		run = function(ctx)
			local data = {}
			local first = world(ctx, data)
			first.join("p")
			eq(first.attribute.p, "none", "no record yet")
			first.giveKit("p")
			first.inv.Wood, first.inv.BanditCoin = 9, 4
			first.slots.weapon1 = "Shortbow"
			first.session.import("p", { Herb = 3 }, "seed", { stage = "campfire", workbench = 2 })
			first.save.sample()
			eq(first.writes, 1, "written once")
			first.save.sample()
			first.advance(60)
			first.save.sample()
			eq(first.writes, 1, "an unchanged state is not written again")
			first.leave("p")

			for round = 1, 3 do
				local w = world(ctx, data)
				w.join("p")
				eq(w.attribute.p, "restored", "round " .. round)
				w.save.sample()
				eq(w.writes, 0, "before the starter kit the snapshot equals the record")
				eq(w.giveKit("p"), "grant", "the starter kit still comes")
				sameMap(w.inv, {
					OldSword = 1,
					StoneAxe = 1,
					StonePickaxe = 1,
					Wood = 9,
					BanditCoin = 4,
				}, "backpack")
				sameMap(w.slots, { weapon1 = "Shortbow" }, "worn")
				local shot = w.session.testSnapshot("p")
				sameMap(shot.chest, { Herb = 3 }, "chest")
				eq(shot.stage, "campfire", "stage")
				eq(shot.workbench, 2, "workbench")
				w.save.sample()
				eq(w.writes, 0, "and still equals it afterwards")
				eq(#w.logs, 1, "one line for the restore")
				w.leave("p")
			end
		end,
	},
	{
		name = "test save: a second restore in one session changes nothing",
		run = function(ctx)
			local w = world(ctx, { [KEY] = record() })
			w.join("p")
			w.save.join("p", nil)
			eq(w.replaces, 1, "one replace")
			-- The import id is fixed, so even a repeated import adds nothing.
			local before = w.session.testSnapshot("p")
			w.session.import("p", { Wood = 30 }, "test-save-" .. KEY, nil)
			sameMap(w.session.testSnapshot("p").chest, before.chest, "chest")
		end,
	},
	{
		name = "test save: a store that does not answer fails once, clearly, and never writes",
		run = function(ctx)
			local w = world(ctx, { [KEY] = record() }, { apiOff = true })
			w.join("p")
			eq(w.attribute.p, "failed", "final value")
			eq(w.giveKit("p"), "grant", "the player still gets the kit")
			w.save.sample()
			w.leave("p")
			w.advance(60)
			eq(w.writes, 0, "nothing written")
			eq(#w.warnings, 1, "one warning")
			assert(string.find(w.warnings[1], "Studio Access to API", 1, true), "it says what to do")
		end,
	},
	{
		name = "test save: bad, newer or mismatching records and a failed load are kept as they are",
		run = function(ctx)
			local function attempt(stored: any, options: any?, load: string?, label: string)
				local data = { [KEY] = stored }
				local w = world(ctx, data, options)
				w.load = load or "Ready"
				w.join("p")
				eq(w.attribute.p, "failed", label)
				w.giveKit("p")
				w.save.sample()
				w.leave("p")
				w.advance(60)
				eq(data[KEY], stored, label .. " is not overwritten")
				eq(w.writes, 0, label .. " writes")
			end
			attempt("text", nil, nil, "no table")
			for field, value in
				pairs({
					v = 2,
					carried = { Wood = 0 },
					chest = { Wood = 1.5 },
					worn = { weapon1 = 3 },
					stage = false,
					workbench = "2",
				} :: { [string]: any })
			do
				local bad = record()
				bad[field] = value
				attempt(bad, nil, nil, "bad " .. field)
			end
			attempt(record(), nil, "Failed", "failed profile load")
			attempt(record(), { breakReplace = true }, nil, "inventory mismatch")
			attempt(record(), { breakImport = true }, nil, "chest mismatch")
			local stage = record()
			stage.stage = "castle"
			attempt(stage, nil, nil, "unknown stage")
			local level = record()
			level.workbench = 99
			attempt(level, nil, nil, "unknown workbench level")
		end,
	},
	{
		name = "test save: unknown items are left out before the restore, the rest arrives",
		run = function(ctx)
			local stored = record()
			stored.carried.Gone1, stored.chest.Gone2, stored.worn.head = 1, 2, "Gone3"
			local w = world(ctx, { [KEY] = stored })
			w.join("p")
			eq(w.attribute.p, "restored", "state")
			local shot = w.session.testSnapshot("p")
			local want = record()
			sameMap(shot.carried, want.carried, "carried")
			sameMap(shot.chest, want.chest, "chest")
			sameMap(shot.worn, want.worn, "worn")
			assert(string.find(w.warnings[1], "Gone1, Gone2, Gone3", 1, true), "the ids are named")
		end,
	},
	{
		name = "test save: a load that never ends times out, and a late answer changes nothing",
		run = function(ctx)
			for _, case in ipairs({ "read", "load" }) do
				local w = world(
					ctx,
					{ [KEY] = record() },
					{ readSeconds = if case == "read" then 45 else nil }
				)
				w.load = if case == "load" then "Loading" else "Ready"
				w.join("p")
				eq(w.attribute.p, "pending", case .. " pending")
				eq(w.giveKit("p"), "wait", case .. " kit waits")
				w.advance(ctx.testSave.RESTORE_TIMEOUT)
				eq(w.attribute.p, "failed", case .. " timeout")
				w.load = "Ready"
				w.advance(60)
				eq(w.attribute.p, "failed", case .. " stays final")
				eq(w.replaces, 0, case .. " nothing applied")
				w.giveKit("p")
				w.save.sample()
				eq(w.writes, 0, case .. " nothing written")
			end
		end,
	},
	{
		name = "test save: with a transit nonce nothing is restored and saving starts when that stash is there",
		run = function(ctx)
			local data = { [KEY] = record() }
			local w = world(ctx, data)
			w.join("p", "nonce-1")
			eq(w.attribute.p, "none", "final at once")
			eq(w.replaces, 0, "no restore")
			w.giveKit("p")
			w.save.sample()
			eq(w.writes, 0, "the stash has not arrived")
			w.session.import("p", { Wood = 5 }, "nonce-1", nil)
			w.save.sample()
			eq(w.writes, 1, "saving resumed")
			eq(data[KEY].chest.Wood, 5, "the arrived stash")

			local off = world(ctx, {}, { apiOff = true })
			off.join("p", "nonce-1")
			eq(off.attribute.p, "none", "store off")
			local bad = world(ctx, { [KEY] = { v = 9 } })
			bad.join("p", "nonce-1")
			for _, other in ipairs({ off, bad }) do
				other.giveKit("p")
				other.session.import("p", { Wood = 5 }, "nonce-1", nil)
				other.save.sample()
				eq(other.writes, 0, "no write without a successful read")
			end
		end,
	},
	{
		name = "test save: leaving and closing write the cache, never the cleared state, and wait for a running write",
		run = function(ctx)
			local data: any = {}
			local w = world(ctx, data)
			w.join("p")
			w.leave("p")
			eq(w.writes, 0, "no snapshot yet, nothing to write")

			w = world(ctx, data)
			w.join("p")
			w.giveKit("p")
			w.writeSeconds = 2
			w.save.sample() -- starts the first write
			w.inv.Wood = 50
			w.advance(1)
			w.save.sample() -- cached only: a write is running
			w.leave("p")
			local closed = false
			w.spawn(function()
				w.save.close()
				closed = true
			end)
			eq(closed, false, "close waits")
			w.advance(10)
			eq(closed, true, "close returns")
			eq(w.writes, 2, "the running write, then the newer state")
			eq(data[KEY].carried.Wood, 50, "the last state wins")
			w.save.sample()
			eq(w.writes, 2, "nothing after the close")

			w = world(ctx, data)
			w.join("p")
			w.giveKit("p")
			w.inv.Wood = 60
			w.save.sample()
			w.inv.Wood = 61
			w.advance(1)
			w.save.sample()
			eq(data[KEY].carried.Wood, 60, "the interval holds the second write back")
			w.spawn(w.save.close)
			w.advance(1)
			eq(data[KEY].carried.Wood, 61, "shutdown without a leave writes the cache")
		end,
	},
	{
		name = "SettlementSession.testSnapshot: nil while busy, frozen or waiting; it changes nothing",
		run = function(ctx)
			local w = world(ctx, {})
			local s = w.session
			eq(s.testSnapshot("p"), nil, "unknown player")
			s.join("p")
			w.inv = { Wood = 5 }
			w.kit = true
			eq(s.testSnapshot("p", "id"), nil, "that import is not here")
			s.import("p", { Herb = 1 }, "id", nil)
			local revision = s.view("p").revision
			local shot = s.testSnapshot("p", "id")
			shot.carried.Wood, shot.chest.Herb, shot.worn.weapon1 = 99, 99, "Shortbow"
			sameMap(s.testSnapshot("p").carried, { Wood = 5 }, "a copy")
			sameMap(s.testSnapshot("p").chest, { Herb = 1 }, "a copy of the chest")
			eq(s.view("p").revision, revision, "revision")
			eq(next(w.slots), nil, "slots")

			-- Busy: read from inside a running deposit.
			local asked, during = false, nil :: any
			w.onRemove = function()
				asked, during = true, s.testSnapshot("p")
			end
			local handled = s.handle("p", {
				kind = "deposit",
				opId = "a",
				expectedRevision = revision,
				itemId = "Wood",
				quantity = 2,
			})
			eq(handled.ok, true, "deposit")
			eq(asked, true, "asked during the deposit")
			eq(during, nil, "busy")
			sameMap(s.testSnapshot("p").chest, { Herb = 1, Wood = 2 }, "after the operation")

			assert(s.freeze("p"), "freeze")
			eq(s.testSnapshot("p"), nil, "frozen")
			s.import("p", { Herb = 1 }, "later", nil)
			eq(s.testSnapshot("p"), nil, "waiting import")
			s.release("p", false)
			assert(s.testSnapshot("p", "later"), "available again")
		end,
	},
	{
		name = "test save wiring: Studio and hub guards first, consumers wait, the final value is the only switch",
		run = function(ctx)
			local function has(path: string, needles: { string })
				local source = string.gsub(ctx.read(path), "\r\n", "\n")
				local at = 1
				for _, needle in ipairs(needles) do
					local found = string.find(source, needle, at, true)
					assert(found, path .. " misses or misorders: " .. needle)
					at = found + #needle
				end
			end
			has("src/server/EldoriaStudioTestSave.server.luau", {
				"if not RunService:IsStudio() then\n\treturn\nend\n",
				"if not StudioTestSave.isActive(RunService:IsStudio(), role) then\n\treturn\nend\n",
				'game:GetService("DataStoreService")',
				"Players.PlayerAdded:Connect(onPlayerAdded)",
				"Players.PlayerRemoving:Connect(testSave.leave)",
				"game:BindToClose(testSave.close)",
			})
			has("src/server/EldoriaServer.server.luau", {
				"local testSaveActive = StudioTestSave.isActive(",
				"player:GetAttributeChangedSignal(StudioTestSave.ATTRIBUTE):Connect(handler)",
				"return StudioTestSave.starterKitAction(",
				"if testSaveActive then\n\tStudioTestSave.provide({\n\t\treplace = function(player, counts)",
			})
			has("src/server/EldoriaBowTestKit.server.luau", {
				"local testSaveActive = StudioTestSave.isActive(RunService:IsStudio(), role)",
				"player:GetAttributeChangedSignal(StudioTestSave.ATTRIBUTE):Connect(handler)",
				"return StudioTestSave.joinGrantAction(",
			})
			has("src/server/EldoriaSettlement.server.luau", {
				"if StudioTestSave.isActive(RunService:IsStudio(), placeBoot.role) then\n"
					.. "\tStudioTestSave.provide({ session = session })\nend\n",
			})
		end,
	},
}

return cases
