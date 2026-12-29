--!strict
-- Tests for src/shared/Eldoria/SettlementSession.luau (session-only settlement chest, issue #2).
-- Subject: { sessionModule, settlement, getItem, read }. The chest is StashPortFixture: one commit per change.
local StashPort = require("./StashPortFixture")
type Case = { name: string, run: (any) -> () }

local PLAYER = "player-1"

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

-- Fake world. hooks.remove / hooks.grant replace the default behaviour of one port call.
local capacityAnswer: any = nil -- what the fake port.stashCapacity returns; nil = no such port

-- extra: further port members, for example unitAttributes.
local function world(ctx: any, inventory: { [string]: number }?, settlement: any?, extra: any?): any
	local w: any = {
		inv = inventory or {},
		loaded = true,
		alive = true,
		near = true,
		studio = true,
		now = 0,
		warnings = {},
		removes = 0,
		grants = 0,
		hooks = {},
		slots = {}, -- worn equipment { [slot] = itemId }, nil = unreadable
		levels = {}, -- every announced workbench level
		ops = 0,
	}
	function w.add(id: string, n: number)
		local count = (w.inv[id] or 0) + n
		w.inv[id] = if count == 0 then nil else count
	end
	local function take(_: any, id: string, n: number): any
		w.removes += 1
		if w.hooks.remove then
			return w.hooks.remove(id, n, w.removes)
		end
		w.add(id, -n)
		return true
	end
	local function give(_: any, id: string, n: number): (any, any)
		w.grants += 1
		if w.hooks.grant then
			return w.hooks.grant(id, n, w.grants)
		end
		w.add(id, n)
		return true, nil
	end
	w.chest = StashPort.new({
		inventory = function()
			return w.inv
		end,
		take = take,
		give = give,
	})
	local port = {
		stash = w.chest.port,
		pay = w.chest.pay,
		projection = function()
			if w.projectionFails then
				error("projection down")
			end
			return table.clone(w.inv)
		end,
		worn = function()
			return if w.slots then table.clone(w.slots) else nil
		end,
		detachWorn = function()
			w.removesAtDetach = w.removes
			w.chest.worn(PLAYER, function()
				return if w.slots then table.clone(w.slots) else nil
			end, function()
				if w.hooks.detach then
					w.hooks.detach()
				else
					w.slots = {}
				end
			end)
		end,
		-- The caller must check the slot itself: this fake would lose the old piece.
		equipArrived = function(_, slot: string, id: string)
			if w.hooks.equip then
				w.hooks.equip(slot, id)
				return
			end
			w.add(id, -1)
			w.slots[slot] = id
		end,
		isLoaded = function()
			return w.loaded
		end,
		alive = function()
			return w.alive
		end,
		inRange = function()
			return w.near
		end,
		isStudio = function()
			return w.studio
		end,
		stackIds = function()
			if w.stackIds == "raise" then
				error("no stack ids")
			end
			return w.stackIds
		end,
		lootReady = function()
			return w.lootReady == true
		end,
		clock = function()
			return w.now
		end,
		workbenchChanged = function(_, level: number)
			table.insert(w.levels, level)
		end,
		warn = function(text: string)
			table.insert(w.warnings, text)
		end,
	}
	for name, member in pairs(extra or {}) do
		(port :: any)[name] = member
	end
	if capacityAnswer ~= nil then
		local answer = capacityAnswer
		port.stashCapacity = function()
			if answer == "raise" then
				error("config down")
			end
			return answer
		end
	end
	w.session = ctx.sessionModule.new(settlement or ctx.settlement, ctx.getItem, port)
	w.session.join(PLAYER)
	-- The player leaves: the section and, in the game by Port.forget, the item record end.
	function w.leave()
		w.session.leave(PLAYER)
		w.chest.forget(PLAYER)
	end
	function w.raw(request: any): any
		w.now += 1
		return w.session.handle(PLAYER, request)
	end
	function w.send(kind: string, itemId: string?, quantity: any): any
		w.ops += 1
		return w.raw({
			kind = kind,
			opId = "op-" .. w.ops,
			expectedRevision = w.session.view(PLAYER).revision,
			itemId = itemId,
			quantity = quantity,
		})
	end
	function w.stash(id: string): number
		for _, entry in ipairs(w.session.view(PLAYER).stash) do
			if entry.itemId == id then
				return entry.count
			end
		end
		return 0
	end
	return w
end

local function expect(w: any, result: any, ok: boolean, code: string, wood: number, stash: number)
	eq(result.code, code, "code")
	eq(result.ok, ok, "ok")
	eq(w.inv.Wood or 0, wood, "wood in inventory")
	eq(w.stash("Wood"), stash, "wood in stash")
end

-- A world whose port converts weapon records. A record is { roll }; "bad" is refused, "raise" raises. w.imported
-- counts the importWeapons calls.
local function unitWorld(ctx: any, options: any?): any
	local calls = { imported = 0, converted = 0 }
	local extra: any = {
		importWeapons = function()
			calls.imported += 1
		end,
	}
	if not (options and options.absent) then
		extra.unitAttributes = function(_: string, raw: any): any
			calls.converted += 1
			if raw == "raise" then
				error("converter down")
			end
			return if type(raw) == "table" then { roll = raw[1] } else nil
		end
	end
	local w = world(ctx, {}, nil, extra)
	w.calls = calls
	return w
end

-- "IronSword:1 IronSword:2 Wood*5": entries with attributes by roll, the others by count, in chest order.
local function unitText(w: any): string
	local out = {}
	for _, entry in ipairs(w.chest.port.entries(PLAYER)) do
		table.insert(
			out,
			if entry.attributes
				then entry.itemId .. ":" .. entry.attributes.roll
				else entry.itemId .. "*" .. entry.quantity
		)
	end
	return table.concat(out, " ")
end

local function rolls(from: number, to: number): { any }
	local list = {}
	for i = from, to do
		table.insert(list, { i })
	end
	return list
end

local function markedCount(w: any): number
	local n = 0
	for _, entry in ipairs(w.chest.port.entries(PLAYER)) do
		n += if entry.attributes then 1 else 0
	end
	return n
end

local cases: { Case } = {
	{
		name = "settlement session: without unitAttributes weapon records go to importWeapons and no entry gets any",
		run = function(ctx)
			local w = unitWorld(ctx, { absent = true })
			w.session.import(
				PLAYER,
				{ IronSword = 2, Wood = 5 },
				"a",
				{ weapons = { IronSword = rolls(1, 2) } }
			)
			eq(unitText(w), "IronSword*1 IronSword*1 Wood*5", "plain entries")
			eq(w.calls.imported, 1, "importWeapons")
			eq(#w.warnings, 0, "warnings")
		end,
	},
	{
		name = "settlement session: weapon records arrive as attributes in one import, once per id",
		run = function(ctx)
			local w = unitWorld(ctx)
			local extras = { weapons = { IronSword = rolls(1, 2), Wood = rolls(8, 9), Stone = rolls(7, 7) } }
			for _ = 1, 2 do
				w.session.import(PLAYER, { IronSword = 3, Wood = 5 }, "a", extras)
			end
			eq(unitText(w), "IronSword:1 IronSword:2 IronSword*1 Wood*5", "only single units are marked")
			eq(w.chest.imports, 1, "one commit")
			eq(w.calls.imported, 0, "importWeapons is not called")
			eq(#w.warnings, 0, "warnings")
			eq(w.session.view(PLAYER).stacks, 4, "view")
		end,
	},
	{
		name = "settlement session: with more records than units the newest stay in order; bad ones do not count",
		run = function(ctx)
			local w = unitWorld(ctx)
			local list: { any } = rolls(1, 4)
			table.insert(list, "bad")
			table.insert(list, 2, "raise")
			w.session.import(PLAYER, { IronSword = 2 }, "a", { weapons = { IronSword = list } })
			eq(unitText(w), "IronSword:3 IronSword:4", "newest")
			eq(#w.warnings, 1, "one warning")
			assert(string.find(w.warnings[1], "2x IronSword", 1, true) ~= nil, w.warnings[1])
			-- A list of only bad records: the units arrive all the same.
			w = unitWorld(ctx)
			w.session.import(PLAYER, { IronSword = 1 }, "a", { weapons = { IronSword = { "bad" } } })
			w.session.import(PLAYER, { IronSword = 1 }, "b", { weapons = { IronSword = "bad" } })
			w.session.import(PLAYER, { IronSword = 1 }, "c", { weapons = "bad" })
			eq(unitText(w), "IronSword*1 IronSword*1 IronSword*1", "plain units")
			eq(#w.warnings, 1, "one warning")
		end,
	},
	{
		name = "settlement session: a refused import keeps items and raw records waiting, warns once and can travel on",
		run = function(ctx)
			local w = unitWorld(ctx)
			local weapons = { IronSword = { { 1 }, "bad", { 2 } } :: { any } }
			w.chest.refuse.import = true
			w.session.import(PLAYER, { IronSword = 2, Wood = 5 }, "a", { weapons = weapons })
			w.session.deliverLoot(PLAYER)
			w.session.deliverLoot(PLAYER)
			eq(unitText(w), "", "nothing stored")
			assert(w.chest.imports >= 3, "tried again")
			eq(#w.warnings, 2, "one for the record, one for the wait")
			local items, _, extras = w.session.freeze(PLAYER)
			eq(items.IronSword, 2, "the items travel")
			eq(items.Wood, 5, "all of them")
			eq(#extras.weapons.IronSword, 3, "the records travel as they came")
			eq(extras.weapons.IronSword[2], "bad", "raw")
			w.session.release(PLAYER, false)
			w.chest.refuse.import = nil
			w.session.deliverLoot(PLAYER)
			eq(unitText(w), "IronSword:1 IronSword:2 Wood*5", "stored in the end")
			eq(#w.warnings, 2, "no further warning")
			eq(w.calls.imported, 0, "importWeapons is not called")
		end,
	},
	{
		name = "settlement session: repeated arrivals mark at most MAX_IMPORT_UNITS entries",
		run = function(ctx)
			local cap = ctx.settlement.MAX_IMPORT_UNITS
			local source = ctx.read("src/server/WeaponInstances.luau")
			assert(
				string.find(source, "MAX_IMPORT_PER_PLAYER = " .. cap .. " ", 1, true) ~= nil,
				"mirrors WeaponInstances"
			)
			local w = unitWorld(ctx)
			local function arrive(id: string, count: number)
				w.session.import(
					PLAYER,
					{ IronSword = count },
					id,
					{ weapons = { IronSword = rolls(1, count) } }
				)
			end
			arrive("a", cap - 1)
			eq(markedCount(w), cap - 1, "below")
			arrive("b", 3)
			eq(markedCount(w), cap, "exactly the cap")
			local entries = w.chest.port.entries(PLAYER)
			eq(entries[cap].attributes.roll, 3, "the newest of the arrival")
			arrive("c", 2)
			eq(markedCount(w), cap, "still the cap")
			eq(w.stash("IronSword"), cap + 4, "every unit arrived")
		end,
	},
	{
		name = "settlement session: delivery hands out the recorded unit first, also a worn one",
		run = function(ctx)
			-- 3 swords, only the newest record is valid: one marked unit, two plain ones.
			local function arrive(worn: boolean): any
				local w = unitWorld(ctx)
				w.lootReady = true
				w.alive = false
				local extras: any = {
					weapons = { IronSword = { "bad", "bad", { 3 } :: any } },
					loot = { IronSword = 1 },
				}
				if worn then
					extras.equipped = { mainhand = "IronSword" }
				end
				w.session.import(PLAYER, { IronSword = 3 }, "a", extras)
				return w
			end
			local w = arrive(false)
			eq(w.inv.IronSword, 1, "one sword handed out")
			eq(
				unitText(w),
				"IronSword*1 IronSword*1",
				"the recorded unit left the chest, the plain ones stay"
			)
			eq(markedCount(w), 0, "no marked unit is left")
			w = arrive(true)
			eq(w.slots.mainhand, "IronSword", "worn")
			eq(w.inv.IronSword, nil, "not in the backpack")
			eq(unitText(w), "IronSword*1 IronSword*1", "the worn one was the recorded unit")
			-- Several records: the newest leaves first, then the next one.
			w = unitWorld(ctx)
			w.session.import(PLAYER, { IronSword = 3 }, "a", { weapons = { IronSword = rolls(1, 3) } })
			eq(unitText(w), "IronSword:1 IronSword:2 IronSword:3", "newest last")
			w.send("withdraw", "IronSword", 1)
			eq(unitText(w), "IronSword:1 IronSword:2", "newest first")
			w.send("withdraw", "IronSword", 1)
			eq(unitText(w), "IronSword:1", "then the next")
		end,
	},
	{
		name = "settlement session: above the cap the plain units stay and the marked ones leave first",
		run = function(ctx)
			local cap = ctx.settlement.MAX_IMPORT_UNITS
			local w = unitWorld(ctx)
			w.session.import(
				PLAYER,
				{ IronSword = cap + 2 },
				"a",
				{ weapons = { IronSword = rolls(1, cap + 2) } }
			)
			eq(markedCount(w), cap, "capped")
			eq(w.stash("IronSword"), cap + 2, "every unit arrived")
			w.send("withdraw", "IronSword", 3)
			eq(markedCount(w), cap - 3, "marked units left first")
			eq(w.stash("IronSword"), cap - 1, "the plain ones stayed")
		end,
	},
	{
		name = "settlement session: deposit and withdraw move items and return the new state",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			local result = w.send("deposit", "Wood", 20)
			expect(w, result, true, "deposited", 10, 20)
			eq(result.state.revision, 1, "state revision")
			eq(result.state.depositable[1].count, 10, "depositable count")
			expect(w, w.send("withdraw", "Wood", 5), true, "withdrawn", 15, 15)
			eq(#w.warnings, 0, "no warnings")
		end,
	},
	{
		name = "settlement session: a replayed request is not applied again",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			local request =
				{ kind = "deposit", opId = "same", expectedRevision = 0, itemId = "Wood", quantity = 10 }
			expect(w, w.raw(request), true, "deposited", 20, 10)
			expect(w, w.raw(request), true, "replayed", 20, 10)
			eq(w.removes, 1, "one removal")
		end,
	},
	{
		name = "settlement session: a stale revision is refused with the fresh state",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 10)
			local result = w.raw({
				kind = "deposit",
				opId = "late",
				expectedRevision = 0,
				itemId = "Wood",
				quantity = 1,
			})
			expect(w, result, false, "stale-revision", 20, 10)
			eq(result.state.revision, 1, "fresh revision")
		end,
	},
	{
		name = "settlement session: rate limit refuses a second request in the interval",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 10)
			local second =
				{ kind = "deposit", opId = "fast", expectedRevision = 1, itemId = "Wood", quantity = 1 }
			expect(w, w.session.handle(PLAYER, second), false, "rate-limited", 20, 10)
			expect(w, w.raw(second), true, "deposited", 19, 11)
		end,
	},
	{
		name = "settlement session: malformed requests are refused without a port call",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			for _, raw in
				ipairs({ 5, "x", {}, { kind = 1 }, { kind = "steal" }, { kind = "view" } } :: { any })
			do
				eq(w.raw(raw).code, "invalid-request", "malformed")
			end
			for _, quantity in ipairs({ 0, -1, 1.5, 100, 0 / 0, math.huge, "5" } :: { any }) do
				eq(w.send("deposit", "Wood", quantity).code, "invalid-quantity", "quantity")
				eq(w.send("withdraw", "Wood", quantity).code, "invalid-quantity", "quantity")
			end
			eq(w.send("deposit", "NoSuchItem", 1).code, "unknown-item", "unknown item")
			eq(w.send("deposit", nil, 1).code, "unknown-item", "missing item")
			eq(w.raw({ kind = "upgrade", opId = "", expectedRevision = 0 }).code, "invalid-op-id", "op id")
			eq(
				w.raw({ kind = "upgrade", opId = "a", expectedRevision = 0 / 0 }).code,
				"invalid-revision",
				"rev"
			)
			eq(w.removes + w.grants, 0, "no port mutation")
		end,
	},
	{
		name = "settlement session: not loaded, dead and out of range refuse every operation",
		run = function(ctx)
			local w = world(ctx, { Wood = 50, Stone = 50 })
			w.send("deposit", "Wood", 10)
			local before = w.removes
			for field, code in pairs({ loaded = "not-loaded", alive = "dead", near = "out-of-range" }) do
				w[field] = false
				expect(w, w.send("deposit", "Wood", 1), false, code, 40, 10)
				expect(w, w.send("withdraw", "Wood", 1), false, code, 40, 10)
				expect(w, w.send("upgrade"), false, code, 40, 10)
				w[field] = true
			end
			eq(w.removes, before, "no removal")
			eq(w.grants, 0, "no grant")
		end,
	},
	{
		name = "settlement session: deposits are refused outside Studio and for items off the test list",
		run = function(ctx)
			local w = world(ctx, { Wood = 30, WolfPelt = 5 })
			eq(w.send("deposit", "WolfPelt", 1).code, "deposit-not-enabled", "off the list")
			w.studio = false
			expect(w, w.send("deposit", "Wood", 10), false, "deposit-not-enabled", 30, 0)
			eq(w.removes, 0, "nothing removed")
			eq(#w.session.view(PLAYER).depositable, 0, "nothing offered")
			for itemId in pairs(ctx.sessionModule.STUDIO_TEST_SECURED_ITEMS) do
				assert(ctx.getItem(itemId) ~= nil, itemId .. " is a real item")
			end
		end,
	},
	{
		name = "settlement session: a removal that does nothing stores nothing, whatever it returns",
		run = function(ctx)
			for _, reported in ipairs({ true, false }) do
				local w = world(ctx, { Wood = 30 })
				w.hooks.remove = function()
					return reported
				end
				expect(w, w.send("deposit", "Wood", 10), false, "remove-failed", 30, 0)
			end
		end,
	},
	{
		name = "settlement session: a removal that falls short moves nothing: the commit is all or nothing",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.hooks.remove = function(id)
				w.add(id, -4)
				return false
			end
			expect(w, w.send("deposit", "Wood", 10), false, "remove-failed", 30, 0)
		end,
	},
	{
		name = "settlement session: a departure packs the backpack without any capacity or cap check",
		run = function(ctx)
			-- A wrapper that refuses every deposit that is not a credit (a full chest).
			local wrapped = table.clone(ctx.settlement)
			wrapped.deposit = function(inv: any, section: any, req: any, catalog: any, rules: any): any
				if not (rules and rules.credit == true) then
					return { ok = false, reason = "stash-full" }
				end
				return ctx.settlement.deposit(inv, section, req, catalog, rules)
			end
			local w = world(ctx, { Wood = 30 }, wrapped)
			expect(w, w.send("deposit", "Wood", 10), false, "stash-full", 30, 0)
			assert(w.session.freeze(PLAYER).Wood == 30, "packed")
			eq(#w.warnings, 0, "nothing lost, no warning")
		end,
	},
	{
		name = "settlement session: a removal that applies and then raises is still stored",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.hooks.remove = function(id, n)
				w.add(id, -n)
				error("late failure")
			end
			expect(w, w.send("deposit", "Wood", 10), true, "deposited", 20, 10)
		end,
	},
	{
		name = "settlement session: a grant that applies and then fails or raises does not duplicate",
		run = function(ctx)
			for _, raises in ipairs({ true, false }) do
				local w = world(ctx, { Wood = 30 })
				w.send("deposit", "Wood", 20)
				w.hooks.grant = function(id, n)
					w.add(id, n)
					if raises then
						error("late failure")
					end
					return false, "unavailable"
				end
				expect(w, w.send("withdraw", "Wood", 20), true, "withdrawn", 30, 0)
			end
		end,
	},
	{
		name = "settlement session: a refused grant leaves the stash unchanged",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 20)
			w.hooks.grant = function()
				return false, "full"
			end
			local result = w.send("withdraw", "Wood", 20)
			expect(w, result, false, "inventory-full", 10, 20)
			eq(result.state.revision, 1, "revision unchanged")
			w.hooks.grant = function()
				return true -- claims success, nothing arrived
			end
			expect(w, w.send("withdraw", "Wood", 20), false, "grant-failed", 10, 20)
			w.hooks.grant = nil
			expect(w, w.send("withdraw", "Wood", 20), true, "withdrawn", 30, 0)
		end,
	},
	{
		name = "settlement session: a grant that falls short moves nothing: the commit is all or nothing",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 20)
			w.hooks.grant = function(id)
				w.add(id, 7)
				return false, "full"
			end
			expect(w, w.send("withdraw", "Wood", 20), false, "inventory-full", 10, 20)
		end,
	},
	{
		name = "settlement session: an unreadable outcome never credits and is warned about",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 20)
			w.hooks.grant = function(id, n)
				w.add(id, n)
				w.chest.missing = true -- the chest cannot be read any more
				return true
			end
			eq(w.send("withdraw", "Wood", 20).code, "unverified", "withdraw code")
			w.chest.missing = false
			eq(w.stash("Wood"), 0, "the chest is what the ledger says")
			w.hooks.remove = function()
				w.chest.missing = true
				return true
			end
			eq(w.send("deposit", "Wood", 5).code, "unverified", "deposit code")
			w.chest.missing = false
			eq(w.stash("Wood"), 0, "nothing credited")
			eq(#w.warnings, 2, "two warnings")
		end,
	},
	{
		name = "settlement session: upgrade pays materials and gold once and raises the level",
		run = function(ctx)
			local w = world(ctx, { Wood = 15, Stone = 5, BanditCoin = 4 })
			local result = w.send("upgrade")
			expect(w, result, true, "upgraded", 5, 0)
			eq(w.inv.Stone, nil, "stone paid")
			eq(w.inv.BanditCoin, 1, "gold paid")
			eq(result.state.workbenchLevel, 2, "level")
			eq(w.send("upgrade").code, "insufficient-material", "next level needs materials")
			eq(w.chest.pays, 1, "one payment for the whole price")
		end,
	},
	{
		name = "settlement session: the workbench level is announced at join and on every change, unknown without a section",
		run = function(ctx)
			local w = world(ctx, { Wood = 10, Stone = 5, BanditCoin = 3 })
			eq(table.concat(w.levels, ","), "1", "join")
			eq(w.session.workbenchLevel(PLAYER), 1, "level 1")
			eq(w.session.workbenchLevel("stranger"), nil, "no section")
			assert(w.send("upgrade").ok, "upgrade")
			eq(w.send("upgrade").code, "insufficient-material", "refused")
			eq(table.concat(w.levels, ","), "1,2", "one announcement")
			-- An arrival raises, never lowers, and drops what is no level above 1.
			for i, level in ipairs({ 1, 2, 4, 2.5, 0 / 0, "3" } :: { any }) do
				w.session.import(PLAYER, {}, "low" .. i, { workbench = level })
			end
			eq(w.session.workbenchLevel(PLAYER), 2, "kept")
			w.session.import(PLAYER, {}, "high", { workbench = 3 })
			eq(w.session.workbenchLevel(PLAYER), 3, "raised")
			eq(table.concat(w.levels, ","), "1,2,3", "announced once more")
			eq(w.session.view(PLAYER).cost, nil, "highest level")
			w.session.leave(PLAYER)
			eq(w.session.workbenchLevel(PLAYER), nil, "gone with the section")
		end,
	},
	{
		name = "settlement session: a price that cannot be paid as a whole costs nothing",
		run = function(ctx)
			local w = world(ctx, { Wood = 25, Stone = 12, BanditCoin = 3 })
			w.hooks.remove = function(id, n, call)
				if call == 1 then
					w.add(id, -n)
				else
					w.add(id, -3) -- partial, then reports success
				end
				return true
			end
			local result = w.send("upgrade")
			expect(w, result, false, "upgrade-failed", 25, 0)
			eq(w.inv.Stone, 12, "stone kept")
			eq(w.inv.BanditCoin, 3, "gold kept")
			eq(result.state.workbenchLevel, 1, "level unchanged")
			eq(result.state.revision, 0, "revision unchanged")
			eq(#w.warnings, 0, "nothing lost")
		end,
	},
	{
		name = "settlement session: an unreadable payment is warned about and never raises the level",
		run = function(ctx)
			local w = world(ctx, { Wood = 25, Stone = 12, BanditCoin = 3 })
			w.hooks.remove = function(id, n)
				w.add(id, -n)
				w.projectionFails = true
				return true
			end
			local result = w.send("upgrade")
			w.projectionFails = false
			eq(result.code, "unverified", "code")
			eq(result.ok, false, "ok")
			eq(w.session.workbenchLevel(PLAYER), 1, "level unchanged")
			eq(#w.warnings, 1, "warned")
		end,
	},
	{
		name = "settlement session: a request during a running one is refused as busy",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			local inner: any = nil
			w.hooks.remove = function(id, n)
				inner = w.raw({
					kind = "deposit",
					opId = "inner",
					expectedRevision = 0,
					itemId = "Wood",
					quantity = 5,
				})
				w.add(id, -n)
				return true
			end
			expect(w, w.send("deposit", "Wood", 10), true, "deposited", 20, 10)
			eq(inner.code, "busy", "inner request")
			w.hooks.remove = nil
			expect(w, w.send("deposit", "Wood", 10), true, "deposited", 10, 20)
		end,
	},
	{
		name = "settlement session: the busy lock is released after a raise",
		run = function(ctx)
			local broken = table.clone(ctx.settlement)
			broken.deposit = function()
				error("boom")
			end
			local w = world(ctx, { Wood = 30, Stone = 10, BanditCoin = 3 }, broken)
			expect(w, w.send("deposit", "Wood", 10), false, "internal-error", 30, 0)
			eq(w.send("upgrade").code, "upgraded", "next request runs")
		end,
	},
	{
		name = "settlement session: leaving drops the section, also during a running operation",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 10)
			w.leave()
			eq(w.session.view(PLAYER), nil, "no view after leave")
			eq(w.raw({ kind = "refresh" }).code, "unavailable", "no late request")
			w.session.join(PLAYER)
			eq(w.stash("Wood"), 0, "empty after rejoin")

			w.hooks.remove = function(id, n)
				w.leave()
				w.add(id, -n)
				return true
			end
			w.send("deposit", "Wood", 5)
			eq(w.session.view(PLAYER), nil, "a running operation does not bring the section back")
			w.session.join(PLAYER)
			eq(w.stash("Wood"), 0, "empty after the second rejoin")
		end,
	},
	{
		name = "settlement session: views compare by content, so only a change is sent",
		run = function(ctx)
			local same = ctx.sessionModule.sameView
			local w = world(ctx, { Wood = 30, Stone = 10 })
			local before = w.session.view(PLAYER)
			eq(same(before, w.session.view(PLAYER)), true, "two reads of one state")
			eq(same(nil, before), false, "nothing sent yet")
			w.add("Wood", 1)
			local after = w.session.view(PLAYER)
			eq(same(before, after), false, "a nested count changed")
			eq(same(after, before), false, "either direction")
			eq(same({ a = 1 }, { a = 1, b = 2 }), false, "extra key on the right")
			eq(same({ a = 1, b = 2 }, { a = 1 }), false, "extra key on the left")
		end,
	},
	{
		name = "settlement session: stack ids are a sorted, bounded and optional part of the inventory list",
		run = function(ctx)
			local same = ctx.sessionModule.sameView
			local w = world(ctx, { Wood = 30, Stone = 10 })
			local plain = w.session.view(PLAYER)
			for _, bad in
				ipairs(
					{ false, "raise", "junk", { Wood = {} }, { Wood = "s1" }, { Wood = { "" } } } :: { any }
				)
			do
				w.stackIds = bad
				eq(same(plain, w.session.view(PLAYER)), true, "left out: " .. tostring(bad))
			end
			w.stackIds = { Wood = { 7 }, Stone = { string.rep("x", 65) } }
			eq(same(plain, w.session.view(PLAYER)), true, "bad ids")
			w.stackIds = { Wood = table.create(65, "s") }
			eq(same(plain, w.session.view(PLAYER)), true, "too many ids")

			local ids = { "s3", "s1", "s2" }
			w.stackIds = { Wood = ids, Herb = { "s9" } }
			local view = w.session.view(PLAYER)
			eq(view.depositable[2].itemId, "Wood", "second row")
			eq(table.concat(view.depositable[2].stackIds, " "), "s1 s2 s3", "sorted")
			eq(table.concat(ids, " "), "s3 s1 s2", "the list of the port is not changed")
			eq(view.depositable[1].stackIds, nil, "Stone has none")
			w.stackIds = { Wood = { "s2", "s3", "s1" } }
			eq(same(view, w.session.view(PLAYER)), true, "another order is no change")
			w.stackIds = { Wood = { "s1", "s2", "s4" } }
			eq(same(view, w.session.view(PLAYER)), false, "another stack is one")
			w.send("deposit", "Wood", 1)
			eq(w.session.view(PLAYER).stash[1].stackIds, nil, "never on the chest side")

			local server = ctx.read("src/server/EldoriaSettlement.server.luau")
			assert(string.find(server, "Port.stackIds(player)", 1, true), "from the live grid")
			assert(string.find(server, "not ShieldDefs.isConditioned(itemId)", 1, true), "rolled items only")
		end,
	},
	{
		name = "settlement session: delivered loot, a departure and its failure change the view",
		run = function(ctx)
			local same = ctx.sessionModule.sameView
			local w = world(ctx, { Stone = 1 })
			assert(w.session.import(PLAYER, { Wood = 5 }, "run-1", { loot = { Wood = 5 } }), "imported")
			eq(w.stash("Wood"), 5, "waits in the chest")
			local shown = w.session.view(PLAYER)

			w.lootReady = true
			w.session.deliverLoot(PLAYER)
			eq(w.inv.Wood, 5, "in the backpack")
			eq(w.stash("Wood"), 0, "out of the chest")
			local delivered = w.session.view(PLAYER)
			eq(same(shown, delivered), false, "an open panel gets the new state")

			assert(w.session.freeze(PLAYER), "frozen")
			eq(w.stash("Wood"), 5, "a departure packs the backpack into the chest")
			eq(same(delivered, w.session.view(PLAYER)), false, "an open panel shows the packed chest")
			w.session.release(PLAYER, false)
			eq(w.inv.Wood, 5, "a failed departure gives it back")
			eq(w.stash("Wood"), 0, "and takes it out of the chest")
		end,
	},
	{
		name = "settlement session guards: join hooks, mark-only refresh and holder order in the wiring",
		run = function(ctx)
			local server = ctx.read("src/server/EldoriaSettlement.server.luau")
			local function at(needle: string, from: number?): number
				local found = string.find(server, needle, from or 1, true)
				assert(found, "server wiring lacks " .. needle)
				return found
			end
			local function lacks(text: string, needle: string)
				assert(not string.find(text, needle, 1, true), "unexpected in the wiring: " .. needle)
			end

			-- Every player goes through watch: joining alone would lose the loot hooks.
			local watchAt = at("local function watch(player)\n\tsession.join(player)\n")
			local watchBody = string.sub(server, watchAt, at("\nend\n", watchAt))
			for _, needle in ipairs({
				'"EldoriaStarterKit", "EldoriaLoadState"',
				"player:GetAttributeChangedSignal(attribute):Connect(",
				"session.deliverLoot(player)",
			}) do
				assert(string.find(watchBody, needle, 1, true), "watch lacks " .. needle)
			end
			at("Players.PlayerAdded:Connect(watch)")
			lacks(server, "PlayerAdded:Connect(session.join)")
			at("in ipairs(Players:GetPlayers()) do\n\twatch(player)\nend")
			assert(at("local watched = {}") < watchAt, "declared before its users")
			at("Players.PlayerRemoving:Connect(session.leave)")
			at("Players.PlayerRemoving:Connect(function(player)\n\twatched[player] = nil\nend)")

			-- The event fires inside the grants of a delivery: mark now, read the view later.
			local queueAt = at("local function queueView(player)\n")
			local queueBody = string.sub(server, queueAt, at("\nend\n", queueAt))
			local delayAt = string.find(queueBody, "task.delay(REFRESH_DELAY, function()", 1, true)
			local viewAt = string.find(queueBody, "session.view(player)", 1, true)
			assert(delayAt and viewAt and delayAt < viewAt, "the view is read after the delay")
			local _, calls = string.gsub(queueBody, "session%.", "")
			eq(calls, 1, "session.view is the only session call in queueView")
			for _, needle in ipairs({
				"entry.queued",
				"watched[player] ~= entry",
				"sameView(entry.view, view)",
			}) do
				assert(string.find(queueBody, needle, 1, true), "queueView lacks " .. needle)
			end
			assert(
				string.find(queueBody, '{ kind = "state", state = view }', 1, true),
				"sends a state update"
			)
			assert(
				at("local watched = {}") < queueAt and queueAt < watchAt,
				"declared between watched and watch"
			)
			at("inventoryChanged.Event:Connect(queueView)")
			assert(
				string.find(watchBody, "session.deliverLoot(player)\n\t\t\tqueueView(player)", 1, true),
				"loot queues"
			)
			at("session.release(player, travelled)\n\t\t\tqueueView(player)")
			local importAt =
				at("session.join(player)\n\t\t\tqueueView(player)\n\t\t\tlocal stored = session.import(")
			assert(importAt > at(".setHolder({"), "import queues inside the holder")

			-- A departure before the holder is set answers not_ready, so it must not wait 30 s.
			assert(
				at(".setHolder({") < at('WaitForChild("EldoriaInventoryChanged", 30)'),
				"the holder is set before the wait"
			)
		end,
	},
	{
		name = "settlement session: the upgrade is affordable only with every material",
		run = function(ctx)
			local afford = ctx.sessionModule.canAfford
			local function cost(wood: number, stone: number, gold: number): any
				local inv = { Wood = wood, Stone = stone, BanditCoin = gold }
				return world(ctx, inv).session.view(PLAYER).cost
			end
			eq(afford(cost(10, 5, 3)), true, "exact amounts")
			eq(afford(cost(11, 6, 4)), true, "more than needed")
			eq(afford(cost(9, 5, 3)), false, "one wood short")
			eq(afford(cost(10, 4, 3)), false, "one stone short")
			eq(afford(cost(10, 5, 2)), false, "one gold short")
			eq(afford(nil), false, "no further level")
		end,
	},
	{
		name = "settlement wiring: a part tagged SettlementChestAnchor decides the place before any fallback",
		run = function(ctx)
			local server = ctx.read("src/server/EldoriaSettlement.server.luau")
			local tag = string.find(server, 'GetTagged("SettlementChestAnchor")', 1, true)
			local fallback = string.find(server, 'WaitForChild("GreenvalePOIs"', 1, true)
			assert(tag ~= nil and fallback ~= nil and tag < fallback, "the tag comes first, without the wait")
		end,
	},
	{
		name = "settlement session guards: wiring checks health, distance and Studio; no save calls",
		run = function(ctx)
			local server = ctx.read("src/server/EldoriaSettlement.server.luau")
			for _, needle in ipairs({
				"humanoid.Health > 0",
				".Magnitude <= USE_DISTANCE",
				"return RunService:IsStudio()",
				"Players.PlayerRemoving:Connect(session.leave)",
				"isLoaded = Port.isLoaded",
				'ServerStorage:WaitForChild("EldoriaInventoryChanged", 30)',
			}) do
				assert(string.find(server, needle, 1, true), "server wiring lacks " .. needle)
			end
			for _, path in ipairs({
				"src/server/EldoriaSettlement.server.luau",
				"src/shared/Eldoria/SettlementSession.luau",
			}) do
				local source = ctx.read(path)
				for _, needle in ipairs({ "DataStore", "SetAsync", "UpdateAsync", "ProfileStore" }) do
					assert(not string.find(source, needle, 1, true), path .. " names " .. needle)
				end
			end
			assert(not string.find(server, "Port.onInventoryChanged", 1, true), "single Port callback taken")
			local client = ctx.read("src/client/EldoriaSettlement.client.luau")
			assert(string.find(client, "Testmodus: wird nicht gespeichert", 1, true), "test notice")
			assert(string.find(client, '"EldoriaCursorPanel"', 1, true), "cursor panel tag")
		end,
	},
	{
		name = "settlement session worn: a departure takes worn pieces off last; a failed one puts them on again",
		run = function(ctx)
			local w = world(ctx, { Wood = 4, LeatherCap = 1 })
			w.lootReady = true
			w.slots = { head = "LeatherCap", feet = "TravelBoots" }
			local stash, code, extras = w.session.freeze(PLAYER)
			eq(code, nil, "accepted")
			assert(stash.LeatherCap == 2 and stash.TravelBoots == 1 and stash.Wood == 4, "all packed")
			assert(extras.loadout.LeatherCap == 2 and extras.loadout.TravelBoots == 1, "part of the loadout")
			assert(extras.equipped.head == "LeatherCap" and extras.equipped.feet == "TravelBoots", "hint")
			eq(w.removesAtDetach, 2, "after both grid items")
			assert(next(w.slots) == nil and next(w.inv) == nil, "nothing stays behind")
			w.session.release(PLAYER, false)
			assert(w.slots.head == "LeatherCap" and w.slots.feet == "TravelBoots", "worn again")
			assert(w.inv.LeatherCap == 1 and w.inv.Wood == 4, "the rest in the backpack")
			eq(#w.session.view(PLAYER).stash, 0, "nothing twice")
		end,
	},
	{
		name = "settlement session worn: only worn pieces are enough to pack; travelled ones never come back",
		run = function(ctx)
			local w = world(ctx, {})
			w.lootReady = true
			w.slots = { offhand = "WoodenShield" }
			local stash, _, extras = w.session.freeze(PLAYER)
			assert(stash.WoodenShield == 1 and extras.equipped.offhand == "WoodenShield", "packed")
			w.session.release(PLAYER, true)
			w.session.deliverLoot(PLAYER)
			assert(next(w.slots) == nil and next(w.inv) == nil, "gone")
			eq(#w.session.view(PLAYER).stash, 0, "gone from the chest too")
			-- And the hint does not cling to a later shield.
			w.session.import(PLAYER, { WoodenShield = 1 }, "x", { loot = { WoodenShield = 1 } })
			assert(w.slots.offhand == nil and w.inv.WoodenShield == 1, "a missing hint means backpack")
		end,
	},
	{
		name = "settlement session worn: a refused departure keeps or restores every worn piece",
		run = function(ctx)
			local function refused(name: string, prepare: (any) -> (), want: string): any
				local w = world(ctx, { Stone = 1, Wood = 4 })
				w.lootReady = true
				w.slots = { head = "LeatherCap", feet = "TravelBoots" }
				prepare(w)
				local stash, code = w.session.freeze(PLAYER)
				assert(stash == nil and code == want, name .. ": " .. tostring(code))
				assert(w.inv.Stone == 1 and w.inv.Wood == 4, name .. ": backpack")
				return w
			end
			local function whole(w: any): boolean
				return w.slots.head == "LeatherCap"
					and w.slots.feet == "TravelBoots"
					and w.inv.LeatherCap == nil
			end
			local w = refused("stuck grid item", function(it)
				it.hooks.remove = function(id: string, n: number)
					if id == "Wood" then
						return false
					end
					it.add(id, -n)
					return true
				end
			end, "not_removed")
			assert(whole(w) and w.removesAtDetach == nil, "never taken off")
			assert(whole(refused("stuck worn piece", function(it)
				it.hooks.detach = function() end
			end, "not_removed")))
			assert(whole(refused("raising detach", function(it)
				it.hooks.detach = function()
					error("detach down")
				end
			end, "not_removed")))
			assert(whole(refused("half a detach", function(it)
				it.hooks.detach = function()
					it.slots.head = nil
				end
			end, "not_removed")))
			local blind = refused("unreadable", function(it)
				it.slots = nil
			end, "not_ready")
			eq(blind.removes, 0, "nothing was touched")
			local lost = refused("unreadable afterwards", function(it)
				it.hooks.detach = function()
					it.slots = nil
				end
			end, "not_removed")
			assert(lost.inv.LeatherCap == nil and #lost.warnings == 1, "unknown is never credited")
		end,
	},
	{
		name = "settlement session worn: an arrival equips into empty slots only and without a living player",
		run = function(ctx)
			local function arrive(prepare: (any) -> (), equipped: any): any
				local w = world(ctx, {})
				w.lootReady = true
				w.alive = false
				prepare(w)
				local items = { LeatherCap = 1, CopperRing = 2, Wood = 2 }
				w.session.import(PLAYER, items, "a", { loot = items, equipped = equipped })
				return w
			end
			local hint = { head = "LeatherCap", ring1 = "CopperRing", ring2 = "CopperRing" }
			local w = arrive(function() end, hint)
			assert(w.slots.head == "LeatherCap" and w.inv.LeatherCap == nil, "worn")
			assert(w.slots.ring1 == "CopperRing" and w.slots.ring2 == "CopperRing", "both equal rings")
			assert(w.inv.CopperRing == nil and w.inv.Wood == 2, "nothing twice")
			w.session.import(PLAYER, { LeatherCap = 1 }, "a", { loot = { LeatherCap = 1 }, equipped = hint })
			eq(w.inv.LeatherCap, nil, "once per id")

			w = arrive(function(it)
				it.slots.head = "IronHelm"
			end, hint)
			eq(w.slots.head, "IronHelm", "an occupied slot is left alone")
			eq(w.inv.LeatherCap, 1, "the cap is in the backpack")

			w = arrive(function(it)
				it.hooks.equip = function()
					error("equip down")
				end
			end, hint)
			assert(w.inv.LeatherCap == 1 and w.inv.CopperRing == 2, "a failed equip stays in the backpack")
			eq(#w.session.view(PLAYER).stash, 0, "all handed out")

			-- More slots than units, an item that did not arrive: the count of the loot is the limit.
			w = arrive(function() end, { a = "LeatherCap", b = "LeatherCap", c = "IronHelm" })
			assert(w.slots.a == "LeatherCap" and w.slots.b == nil and w.slots.c == nil, "no unit is created")
			eq(w.inv.LeatherCap, nil, "one cap")

			w = arrive(function(it)
				it.hooks.grant = function()
					return false, "full"
				end
			end, hint)
			assert(next(w.slots) == nil and next(w.inv) == nil, "refused")
			eq(#w.session.view(PLAYER).stash, 3, "kept in the chest")
			eq(w.grants, 3, "each item is tried once")
		end,
	},
	{
		name = "live tuning: a new section takes the tuned capacity; an invalid answer keeps 20",
		run = function(ctx)
			local answers: { { any } } = {
				{ 24, 24 },
				{ 1, 1 },
				{ 0, 20 },
				{ 1001, 20 },
				{ 5.5, 20 },
				{ "x", 20 },
				{ "raise", 20 },
			}
			for _, case in ipairs(answers) do
				capacityAnswer = case[1]
				local w = world(ctx, { Wood = 30 })
				capacityAnswer = nil
				eq(w.session.view(PLAYER).capacity, case[2], "capacity for " .. tostring(case[1]))
			end
			capacityAnswer = nil
			eq(world(ctx, {}).session.view(PLAYER).capacity, 20, "no port keeps the default")
		end,
	},
	{
		name = "settlement session: two players see and change only their own chest section; stage is per player",
		run = function(ctx)
			local invs: { [any]: { [string]: number } } = { a = { Wood = 10 }, b = {} }
			local chest = StashPort.new({
				inventory = function(p: any)
					return invs[p]
				end,
				take = function(p: any, id: string, n: number): any
					invs[p][id] = (invs[p][id] or 0) - n
					return true
				end,
				give = function(p: any, id: string, n: number): any
					invs[p][id] = (invs[p][id] or 0) + n
					return true
				end,
			})
			local port = {
				projection = function(p: any)
					return table.clone(invs[p])
				end,
				stash = chest.port,
				pay = chest.pay,
				worn = function()
					return {}
				end,
				detachWorn = function() end,
				equipArrived = function() end,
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
				clock = function()
					return 0
				end,
				warn = function() end,
			}
			local session = ctx.sessionModule.new(ctx.settlement, ctx.getItem, port)
			session.join("a")
			session.join("b")
			local result = session.handle("a", {
				kind = "deposit",
				opId = "o1",
				expectedRevision = session.view("a").revision,
				itemId = "Wood",
				quantity = 4,
			})
			eq(result.ok, true, "a deposits")
			eq(#session.view("a").stash, 1, "a sees the wood")
			eq(#session.view("b").stash, 0, "b sees an empty chest")
			eq(session.view("b").revision, 0, "b revision untouched")
			eq(session.stage("a"), "none", "no stage yet")
			eq(session.stage("nobody"), nil, "no record")
		end,
	},
	{
		name = "settlement session: an unverified deposit, withdrawal or upgrade is never executed again, under any resend",
		run = function(ctx)
			for _, kind in ipairs({ "deposit", "withdraw", "upgrade" }) do
				local upgrade = kind == "upgrade"
				local w =
					world(ctx, if upgrade then { Wood = 25, Stone = 12, BanditCoin = 3 } else { Wood = 30 })
				if kind == "withdraw" then
					assert(w.send("deposit", "Wood", 20).ok, "setup")
				end
				local function holdings(): string
					return table.concat({
						"wood " .. (w.inv.Wood or 0),
						"stone " .. (w.inv.Stone or 0),
						"gold " .. (w.inv.BanditCoin or 0),
						"chest " .. w.stash("Wood"),
						"level " .. w.session.workbenchLevel(PLAYER),
					}, ", ")
				end
				local function calls(): number
					return w.removes + w.grants + (w.chest.pays or 0)
				end
				-- The call goes through and changes the state; then the state cannot be read any more.
				w.hooks.remove = function(id, n)
					w.add(id, -n)
					w.chest.missing = kind == "deposit"
					w.projectionFails = upgrade
					return true
				end
				w.hooks.grant = function(id, n)
					w.add(id, n)
					w.chest.missing = true
					return true
				end
				local base = w.session.view(PLAYER).revision
				local request: any = { kind = kind, opId = "lost", expectedRevision = base }
				if not upgrade then
					request.itemId, request.quantity = "Wood", 5
				end
				local result = w.raw(request)
				w.chest.missing, w.projectionFails = false, false
				w.hooks.remove, w.hooks.grant = nil, nil
				eq(result.code, "unverified", kind .. ": code")
				eq(result.ok, false, kind .. ": ok")
				eq(w.session.view(PLAYER).revision, base + 1, kind .. ": the revision rose")
				local held, used, warned = holdings(), calls(), #w.warnings
				if not upgrade then
					eq(w.inv.Wood + w.stash("Wood"), 30, kind .. ": no unit lost or made")
				end
				local function expectNoRun(what: string, sent: any, code: string)
					local answer = w.raw(sent)
					eq(answer.code, code, kind .. ", " .. what .. ": code")
					eq(answer.ok, false, kind .. ", " .. what .. ": ok")
					eq(holdings(), held, kind .. ", " .. what .. ": holdings")
					eq(calls(), used, kind .. ", " .. what .. ": no port call")
					eq(#w.warnings, warned, kind .. ", " .. what .. ": nothing new to warn about")
				end
				local function changed(edit: (any) -> ()): any
					local copy = table.clone(request)
					edit(copy)
					return copy
				end
				expectNoRun("exact resend", table.clone(request), "unverified")
				expectNoRun("exact resend again", table.clone(request), "unverified")
				expectNoRun(
					"another revision",
					changed(function(r)
						r.expectedRevision = base + 1
					end),
					"op-id-reused"
				)
				expectNoRun(
					"another kind",
					changed(function(r)
						r.kind = if kind == "deposit" then "withdraw" else "deposit"
						r.itemId, r.quantity = "Wood", 1
					end),
					"op-id-reused"
				)
				if not upgrade then
					expectNoRun(
						"another quantity",
						changed(function(r)
							r.quantity = 4
						end),
						"op-id-reused"
					)
					expectNoRun(
						"another item",
						changed(function(r)
							r.itemId = "Stone"
						end),
						"op-id-reused"
					)
				end
				local fresh: any = table.clone(request)
				fresh.opId = "again"
				expectNoRun("new id, old revision", fresh, "stale-revision")
				-- A request that knows the new revision works as usual, once.
				if upgrade then
					w.add("BanditCoin", 3) -- the first payment really happened
				else
					fresh.quantity = 1
				end
				fresh.expectedRevision = w.session.view(PLAYER).revision
				eq(
					w.raw(fresh).code,
					if upgrade then "upgraded" elseif kind == "deposit" then "deposited" else "withdrawn",
					kind .. ": fresh"
				)
				if upgrade then
					eq(w.session.workbenchLevel(PLAYER), 2, "level")
					eq(w.inv.Wood .. " " .. w.inv.Stone, "5 2", "paid again, by a new intent")
				else
					eq(w.inv.Wood + w.stash("Wood"), 30, kind .. ": still no unit lost or made")
				end
				eq(w.raw(table.clone(fresh)).code, "replayed", kind .. ": the new one is an ordinary replay")
				eq(calls(), used + (if upgrade then 4 else 1), kind .. ": one more operation, not two")
			end
		end,
	},
	{
		name = "settlement session: only the last 32 unverified requests are remembered; the revision still stops the others",
		run = function(ctx)
			local w = world(ctx, { Wood = 60 })
			w.hooks.remove = function(id, n)
				w.add(id, -n)
				w.chest.missing = true
				return true
			end
			local sent: { any } = {}
			for i = 1, 33 do
				local request = {
					kind = "deposit",
					opId = "lost" .. i,
					expectedRevision = w.session.view(PLAYER).revision,
					itemId = "Wood",
					quantity = 1,
				}
				sent[i] = request
				eq(w.raw(request).code, "unverified", "unverified " .. i)
				w.chest.missing = false
			end
			w.hooks.remove = nil
			local removes = w.removes
			eq(w.raw(table.clone(sent[33])).code, "unverified", "the last one is remembered")
			eq(w.raw(table.clone(sent[2])).code, "unverified", "the oldest kept one is remembered")
			-- The first one dropped out of the list, but its revision is long gone.
			eq(w.raw(table.clone(sent[1])).code, "stale-revision", "forgotten, still not executed")
			eq(w.removes, removes, "no port call")
			eq(w.inv.Wood + w.stash("Wood"), 60, "no unit lost or made")
			assert(w.send("deposit", "Wood", 1).ok, "a fresh request works")
		end,
	},
	{
		name = "settlement session: the same request id with another payload is op-id-reused, also after a success",
		run = function(ctx)
			local w = world(ctx, { Wood = 30, Stone = 5 })
			local request: any =
				{ kind = "deposit", opId = "same", expectedRevision = 0, itemId = "Wood", quantity = 10 }
			expect(w, w.raw(request), true, "deposited", 20, 10)
			for _, edit in
				ipairs({
					function(r: any)
						r.quantity = 11
					end,
					function(r: any)
						r.itemId = "Stone"
					end,
					function(r: any)
						r.kind = "withdraw"
					end,
					function(r: any)
						r.expectedRevision = 1
					end,
				} :: { (any) -> () })
			do
				local copy = table.clone(request)
				edit(copy)
				expect(w, w.raw(copy), false, "op-id-reused", 20, 10)
			end
			eq(w.removes, 1, "one removal")
			eq(w.grants, 0, "no grant")
		end,
	},
}

return cases
