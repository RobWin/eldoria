--!strict
-- Tests for src/shared/Eldoria/SettlementSession.luau (session-only settlement chest, issue #2).
-- Subject: { sessionModule, settlement, getItem, read }.
type Case = { name: string, run: (any) -> () }

local PLAYER = "player-1"

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

-- Fake world. hooks.remove / hooks.grant replace the default behaviour of one port call.
local function world(ctx: any, inventory: { [string]: number }?, settlement: any?): any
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
		ops = 0,
	}
	function w.add(id: string, n: number)
		local count = (w.inv[id] or 0) + n
		w.inv[id] = if count == 0 then nil else count
	end
	local port = {
		projection = function()
			if w.projectionFails then
				error("projection down")
			end
			return table.clone(w.inv)
		end,
		remove = function(_, id: string, n: number): any
			w.removes += 1
			if w.hooks.remove then
				return w.hooks.remove(id, n, w.removes)
			end
			w.add(id, -n)
			return true
		end,
		grant = function(_, id: string, n: number): (any, any)
			w.grants += 1
			if w.hooks.grant then
				return w.hooks.grant(id, n, w.grants)
			end
			w.add(id, n)
			return true, nil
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
		clock = function()
			return w.now
		end,
		warn = function(text: string)
			table.insert(w.warnings, text)
		end,
	}
	w.session = ctx.sessionModule.new(settlement or ctx.settlement, ctx.getItem, port)
	w.session.join(PLAYER)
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

local cases: { Case } = {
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
		name = "settlement session: a partial removal stores exactly what disappeared",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.hooks.remove = function(id)
				w.add(id, -4)
				return false
			end
			expect(w, w.send("deposit", "Wood", 10), true, "partial", 26, 4)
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
		name = "settlement session: a partial grant debits only what arrived",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 20)
			w.hooks.grant = function(id)
				w.add(id, 7)
				return false, "full"
			end
			expect(w, w.send("withdraw", "Wood", 20), true, "partial", 17, 13)
		end,
	},
	{
		name = "settlement session: an unreadable outcome never credits and is warned about",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 20)
			w.hooks.grant = function(id, n)
				w.add(id, n)
				w.projectionFails = true
				return true
			end
			eq(w.send("withdraw", "Wood", 20).code, "unverified", "withdraw code")
			w.projectionFails = false
			eq(w.stash("Wood"), 0, "stash stays debited")
			w.hooks.remove = function()
				w.projectionFails = true
				return true
			end
			eq(w.send("deposit", "Wood", 5).code, "unverified", "deposit code")
			w.projectionFails = false
			eq(w.stash("Wood"), 0, "nothing credited")
			eq(#w.warnings, 2, "two warnings")
		end,
	},
	{
		name = "settlement session: upgrade pays both materials once and raises the level",
		run = function(ctx)
			local w = world(ctx, { Wood = 25, Stone = 10 })
			local result = w.send("upgrade")
			expect(w, result, true, "upgraded", 5, 0)
			eq(w.inv.Stone, nil, "stone paid")
			eq(result.state.workbenchLevel, 2, "level")
			eq(w.send("upgrade").code, "insufficient-material", "next level needs materials")
			eq(w.removes, 2, "two removals")
		end,
	},
	{
		name = "settlement session: a failed second removal returns the first material",
		run = function(ctx)
			local w = world(ctx, { Wood = 25, Stone = 12 })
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
			eq(w.inv.Stone, 12, "stone returned")
			eq(result.state.workbenchLevel, 1, "level unchanged")
			eq(result.state.revision, 0, "revision unchanged")
			eq(#w.warnings, 0, "nothing lost")
		end,
	},
	{
		name = "settlement session: a failed refund is warned, reported and never raises the level",
		run = function(ctx)
			local w = world(ctx, { Wood = 25, Stone = 12 })
			local first: any = nil
			w.hooks.remove = function(id, n, call)
				if call == 1 then
					first = { id = id, n = n }
					w.add(id, -n)
					return true
				end
				return false
			end
			w.hooks.grant = function()
				return true -- claims success, nothing arrived
			end
			local result = w.send("upgrade")
			eq(result.code, "materials-lost", "code")
			eq(result.ok, false, "ok")
			eq(result.state.workbenchLevel, 1, "level unchanged")
			eq(#result.lost, 1, "one lost entry")
			eq(result.lost[1].itemId, first.id, "lost item")
			eq(result.lost[1].count, first.n, "lost count")
			local what = first.n .. "x " .. first.id
			assert(string.find(w.warnings[1], what, 1, true), "warning names item and count")
			assert(string.find(result.message, what, 1, true), "message names item and count")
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
			local w = world(ctx, { Wood = 30, Stone = 10 }, broken)
			expect(w, w.send("deposit", "Wood", 10), false, "internal-error", 30, 0)
			eq(w.send("upgrade").code, "upgraded", "next request runs")
		end,
	},
	{
		name = "settlement session: leaving drops the section, also during a running operation",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 10)
			w.session.leave(PLAYER)
			eq(w.session.view(PLAYER), nil, "no view after leave")
			eq(w.raw({ kind = "refresh" }).code, "unavailable", "no late request")
			w.session.join(PLAYER)
			eq(w.stash("Wood"), 0, "empty after rejoin")

			w.hooks.remove = function(id, n)
				w.session.leave(PLAYER)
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
		name = "settlement session: the upgrade is affordable only with every material",
		run = function(ctx)
			local afford = ctx.sessionModule.canAfford
			local function cost(wood: number, stone: number): any
				return world(ctx, { Wood = wood, Stone = stone }).session.view(PLAYER).cost
			end
			eq(afford(cost(20, 10)), true, "exact amounts")
			eq(afford(cost(21, 11)), true, "more than needed")
			eq(afford(cost(19, 10)), false, "one wood short")
			eq(afford(cost(20, 9)), false, "one stone short")
			eq(afford(nil), false, "no further level")
		end,
	},
	{
		name = "settlement session: the view stays the same while frozen and changes when the chest has left",
		run = function(ctx)
			local same = ctx.sessionModule.sameView
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 20)
			local before = w.session.view(PLAYER)
			eq(w.session.freeze(PLAYER).Wood, 20, "content handed out")
			eq(same(before, w.session.view(PLAYER)), true, "a freeze sends nothing")
			local refused = w.send("withdraw", "Wood", 5)
			expect(w, refused, false, "travelling", 10, 20)
			eq(same(before, refused.state), true, "the refusal shows the same state")
			w.session.release(PLAYER, true)
			local after = w.session.view(PLAYER)
			eq(same(before, after), false, "the empty chest is sent")
			eq(#after.stash, 0, "chest empty")
			eq(w.inv.Wood, 10, "inventory untouched")
		end,
	},
	{
		name = "settlement session: a queued import changes the view only after the release",
		run = function(ctx)
			local same = ctx.sessionModule.sameView
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 20)
			w.session.freeze(PLAYER)
			local before = w.session.view(PLAYER)
			eq(w.session.import(PLAYER, { Wood = 7 }, "arrival-1"), true, "queued")
			eq(same(before, w.session.view(PLAYER)), true, "not visible while frozen")
			w.session.release(PLAYER, false)
			eq(same(before, w.session.view(PLAYER)), false, "visible after the release")
			eq(w.stash("Wood"), 27, "old and arrived content")
		end,
	},
	{
		name = "settlement session: a failed travel gives the chest back exactly once",
		run = function(ctx)
			local same = ctx.sessionModule.sameView
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 20)
			local before = w.session.view(PLAYER)
			w.session.freeze(PLAYER)
			w.session.release(PLAYER, false)
			eq(same(before, w.session.view(PLAYER)), true, "restored unchanged")
			w.session.release(PLAYER, false)
			w.session.release(PLAYER, true) -- late: nothing is frozen any more
			eq(same(before, w.session.view(PLAYER)), true, "a second release does nothing")
			expect(w, w.send("withdraw", "Wood", 20), true, "withdrawn", 30, 0)
			eq(w.grants, 1, "handed out once")
		end,
	},
	{
		name = "settlement session: a request with the old revision moves nothing after the chest has left",
		run = function(ctx)
			local w = world(ctx, { Wood = 30 })
			w.send("deposit", "Wood", 20)
			local old = w.session.view(PLAYER).revision
			w.session.freeze(PLAYER)
			w.session.release(PLAYER, true)
			local removes = w.removes
			for _, kind in ipairs({ "withdraw", "deposit" }) do
				local result = w.raw({
					kind = kind,
					opId = "old-" .. kind,
					expectedRevision = old,
					itemId = "Wood",
					quantity = 5,
				})
				expect(w, result, false, "stale-revision", 10, 0)
			end
			eq(w.removes, removes, "nothing removed")
			eq(w.grants, 0, "nothing granted")
		end,
	},
	{
		name = "settlement session: a release or import after leaving a frozen chest creates no section",
		run = function(ctx)
			for _, travelled in ipairs({ true, false }) do
				local w = world(ctx, { Wood = 30 })
				w.send("deposit", "Wood", 20)
				w.session.freeze(PLAYER)
				w.session.leave(PLAYER)
				w.session.release(PLAYER, travelled)
				eq(w.session.view(PLAYER), nil, "no section after a late release")
				eq(w.session.import(PLAYER, { Wood = 7 }, "late"), false, "late import refused")
				eq(w.session.view(PLAYER), nil, "no section after a late import")
				w.session.join(PLAYER)
				eq(w.stash("Wood"), 0, "empty after rejoin")
				eq(w.grants, 0, "nothing granted")
			end
		end,
	},
	{
		name = "settlement session guards: chest changes outside a request queue one deferred view",
		run = function(ctx)
			local server = string.gsub(ctx.read("src/server/EldoriaSettlement.server.luau"), "\r\n", "\n")
			-- Each needle must follow the one before it.
			local position = 1
			for _, needle in ipairs({
				"local watched = {}",
				"local function queueView(player)",
				"if entry == nil or entry.queued then",
				"entry.queued = true",
				"task.delay(REFRESH_DELAY, function()",
				"if watched[player] ~= entry then",
				"entry.queued = false",
				"local view = session.view(player)",
				"SettlementSession.sameView(entry.view, view)",
				"entry.view = view",
				'updateRemote:FireClient(player, { kind = "state", state = view })',
				"local function watch(player)",
				"session.join(player)",
				"session.deliverLoot(player)\n\t\t\tqueueView(player)",
				"Players.PlayerRemoving:Connect(session.leave)",
				"Players.PlayerRemoving:Connect(function(player)\n\twatched[player] = nil",
				"Players.PlayerAdded:Connect(watch)",
				".setHolder({",
				"freeze = session.freeze,",
				"release = function(player, travelled)\n\t\t\tsession.release(player, travelled)\n\t\t\tqueueView(player)",
				"import = function(player, stash, id, loot)\n\t\t\tif player.Parent ~= Players then\n\t\t\t\treturn false",
				"session.join(player)\n\t\t\tqueueView(player)",
				"return session.import(player, stash, id, loot)",
				'ServerStorage:WaitForChild("EldoriaInventoryChanged", 30)',
				"inventoryChanged.Event:Connect(queueView)",
			}) do
				local _, last = string.find(server, needle, position, true)
				assert(last, "server wiring lacks, or has in the wrong order: " .. needle)
				position = last + 1
			end
			assert(not string.find(server, "PlayerAdded:Connect(session.join)", 1, true), "one join path")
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
}

return cases
