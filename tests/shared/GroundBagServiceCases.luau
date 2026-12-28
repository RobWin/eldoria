--!nonstrict
-- Lune-only cases for src/server/GroundBagService.luau (L7b-2, ADR 0021). The module is loaded with
-- luau.load like PolicyGate and driven with fakes: no Roblox types, no Port, no real timers.

type Case = { name: string, run: (any) -> () }

local function check(cond: any, message: string?)
	if not cond then
		error(message or "check failed", 2)
	end
end

local STARTERS = { OldSword = true, StoneAxe = true, StonePickaxe = true }

-- Builds a world of fake dependencies around a service.
local function world(subject: any, options: any?)
	local opts = options or {}
	local w: any = {
		clock = 0,
		timers = {},
		cancelled = 0,
		visuals = {},
		notes = {},
		warns = {},
		resyncs = 0,
		players = {},
		capacity = opts.capacity or 1000,
		nextUser = 1,
		cooldown = opts.cooldown or 0,
		ready = {},
		failVisual = false,
		failDrain = false,
		known = opts.known,
	}
	function w.addPlayer(inv: any, pos: any)
		local p = { UserId = w.nextUser, inv = inv or {}, alive = true, pos = pos or { x = 0, y = 0, z = 0 } }
		w.nextUser += 1
		table.insert(w.players, p)
		return p
	end
	function w.total(p: any)
		local t = 0
		for _, n in p.inv do
			t += n
		end
		return t
	end
	local deps = {
		core = subject.core,
		addUpTo = function(p: any, id: string, n: number)
			local placed = math.min(n, w.capacity - w.total(p))
			if opts.unfit and opts.unfit[id] then
				placed = 0
			end
			if placed <= 0 then
				return 0
			end
			p.inv[id] = (p.inv[id] or 0) + placed
			return placed
		end,
		drainForDeath = function(p: any, starters: any)
			if w.failDrain then
				error("drain boom")
			end
			check(starters == nil, "nil starters expected")
			local keep = {}
			for id in STARTERS do
				keep[id] = true
			end
			local out = {}
			for id, n in pairs(p.inv) do
				local drop = if keep[id] then n - 1 else n
				if drop > 0 then
					out[id] = drop
					p.inv[id] = n - drop
					if p.inv[id] == 0 then
						p.inv[id] = nil
					end
				end
			end
			return out
		end,
		notify = function(_p: any, text: string)
			table.insert(w.notes, text)
		end,
		resync = function(_p: any)
			w.resyncs += 1
		end,
		now = function()
			return w.clock
		end,
		delay = function(seconds: number, fn: any)
			local timer = { at = w.clock + seconds, fn = fn, live = true }
			table.insert(w.timers, timer)
			return timer
		end,
		cancel = function(timer: any)
			timer.live = false
			w.cancelled += 1
		end,
		makeVisual = function(position: any, kind: string, handlers: any)
			if w.failVisual then
				error("visual boom")
			end
			local v = { position = position, kind = kind, handlers = handlers, destroyed = false }
			function v:Destroy()
				self.destroyed = true
			end
			table.insert(w.visuals, v)
			return v
		end,
		isAlive = function(p: any)
			return p.alive
		end,
		rootPosition = function(p: any)
			return p.pos
		end,
		itemKnown = function(id: string)
			if w.known then
				return w.known[id] == true
			end
			return true
		end,
		isInventoryEmpty = function(p: any)
			for id, n in p.inv do
				if not (STARTERS[id] and n <= 1) then
					return false
				end
			end
			return true
		end,
		tryAcquire = function(p: any, now: number)
			local at = w.ready[p]
			if at ~= nil and at > now then
				return false
			end
			w.ready[p] = now + w.cooldown
			return true
		end,
		forgetCooldown = function(p: any)
			w.ready[p] = nil
		end,
		warn = function(text: string)
			table.insert(w.warns, text)
		end,
	}
	if opts.withFits then
		-- Fake fit oracle with the same rule as the fake addUpTo above.
		deps.fits = function(p: any, id: string)
			if w.failFits then
				error("fits boom")
			end
			if opts.unfit and opts.unfit[id] then
				return 0
			end
			return math.max(0, w.capacity - w.total(p))
		end
	end
	if opts.withLoot then
		-- G3c-1 loot window fakes: all-or-nothing addBasket, footprint, send log, grid revision.
		w.sent = {}
		w.revs = {}
		w.basketCalls = 0
		deps.openViaPrompt = opts.openViaPrompt
		deps.addBasket = function(p: any, basket: any)
			w.basketCalls += 1
			if w.basketRaise then
				error("basket boom")
			end
			if w.basketCode then
				return false, w.basketCode
			end
			local need = 0
			for id, n in basket do
				if opts.unfit and opts.unfit[id] then
					return false, "full"
				end
				need += n
			end
			if w.total(p) + need > w.capacity then
				return false, "full"
			end
			for id, n in basket do
				p.inv[id] = (p.inv[id] or 0) + n
			end
			w.revs[p] = (w.revs[p] or 0) + 1
			if w.basketRaiseAfterGrant then
				error("basket boom after grant")
			end
			return true
		end
		deps.footprint = function(id: string)
			if id == "OldSword" then
				return 1, 4
			end
			return 1, 1
		end
		deps.send = function(p: any, msg: any)
			table.insert(w.sent, { p = p, msg = msg })
		end
		deps.gridRev = function(p: any)
			return w.revs[p] or 0
		end
	end
	if opts.windows then
		-- Live tuning: the windows are read when a death bag is created.
		w.windows = opts.windows
		deps.deathBagWindows = function()
			if w.windows == "boom" then
				error("windows boom")
			end
			return w.windows[1], w.windows[2]
		end
	end
	w.service = subject.service.new(deps)
	-- Messages sent to p (optionally only of type t).
	function w.msgs(p: any, t: string?): { any }
		local out = {}
		for _, e in ipairs(w.sent or {}) do
			if e.p == p and (t == nil or e.msg.t == t) then
				table.insert(out, e.msg)
			end
		end
		return out
	end
	function w.liveTimers(): number
		local n = 0
		for _, timer in ipairs(w.timers) do
			if timer.live then
				n += 1
			end
		end
		return n
	end
	function w.advance(seconds: number)
		w.clock += seconds
		for _, timer in ipairs(w.timers) do
			if timer.live and timer.at <= w.clock then
				timer.live = false
				timer.fn()
			end
		end
	end
	return w
end

local function sumWorld(w: any, ids: { string }): { [string]: number }
	local totals: { [string]: number } = {}
	for _, id in ipairs(ids) do
		totals[id] = 0
	end
	for _, p in ipairs(w.players) do
		for id, n in p.inv do
			totals[id] = (totals[id] or 0) + n
		end
	end
	for bagId = 1, w.service.nextId - 1 do
		local contents = w.service:contents(bagId)
		if contents then
			for id, n in contents do
				totals[id] = (totals[id] or 0) + n
			end
		end
	end
	return totals
end

local function liveVisuals(w: any): number
	local n = 0
	for _, v in ipairs(w.visuals) do
		if not v.destroyed then
			n += 1
		end
	end
	return n
end

local cases: { Case } = {
	{
		name = "ground bag service: death drains items, spawns one body container, resyncs once",
		run = function(s)
			local w = world(s)
			local p = w.addPlayer({ OldSword = 1, Wood = 5, Herb = 2, StoneAxe = 3 })
			w.service:onDeath(p, { x = 1, y = 2, z = 3 })
			check(w.service:count() == 1)
			local c = w.service:contents(1)
			check(c.Wood == 5 and c.Herb == 2 and c.StoneAxe == 2 and c.OldSword == nil, "drop counts")
			check(p.inv.OldSword == 1 and p.inv.StoneAxe == 1 and p.inv.Wood == nil, "starter kit kept")
			check(w.resyncs == 1, "exactly one resync")
			check(w.visuals[1].kind == "death" and w.visuals[1].position.y == 2)
		end,
	},
	{
		name = "ground bag service: a death with nothing to drop spawns no bag but still resyncs",
		run = function(s)
			local w = world(s)
			local p = w.addPlayer({ OldSword = 1 })
			w.service:onDeath(p, { x = 0, y = 0, z = 0 })
			check(w.service:count() == 0 and w.resyncs == 1)
		end,
	},
	{
		name = "ground bag service: spawn failure rolls everything back into the inventory",
		run = function(s)
			local w = world(s)
			local p = w.addPlayer({ Wood = 5, Herb = 2 })
			w.failVisual = true
			w.service:onDeath(p, { x = 0, y = 0, z = 0 })
			check(w.service:count() == 0 and p.inv.Wood == 5 and p.inv.Herb == 2, "rolled back")
			check(w.resyncs == 1 and #w.warns == 0)
			-- invalid position also rolls back
			w.failVisual = false
			w.service:onDeath(p, { x = 0 / 0, y = 0, z = 0 })
			check(w.service:count() == 0 and p.inv.Wood == 5, "invalid position rolled back")
			w.service:onDeath(p, nil)
			check(w.service:count() == 0 and p.inv.Wood == 5, "nil position rolled back")
		end,
	},
	{
		name = "ground bag service: a throwing core after the visual destroys it and rolls back",
		run = function(s)
			for _, which in { "planEviction", "ttlFor" } do
				local w = world(s)
				local core = table.clone(w.service.deps.core)
				core[which] = function()
					error("core boom")
				end
				w.service.deps.core = core
				local p = w.addPlayer({ Wood = 5 })
				w.service:onDeath(p, { x = 0, y = 0, z = 0 })
				check(w.service:count() == 0 and p.inv.Wood == 5, which .. ": rolled back, no record")
				check(#w.visuals == 1 and w.visuals[1].destroyed, which .. ": visual destroyed")
			end
		end,
	},
	{
		name = "ground bag service: rollback that does not fit warns instead of claiming no loss",
		run = function(s)
			local w = world(s, { capacity = 4 })
			local p = w.addPlayer({ Wood = 4 })
			w.failVisual = true
			w.capacity = 1
			-- drain removed 4, only 1 fits back
			w.service:onDeath(p, { x = 0, y = 0, z = 0 })
			check(p.inv.Wood == 1 and #w.warns == 1, "remainder reported")
		end,
	},
	{
		name = "ground bag service: a failing drain spawns nothing and resyncs",
		run = function(s)
			local w = world(s)
			local p = w.addPlayer({ Wood = 1 })
			w.failDrain = true
			w.service:onDeath(p, { x = 0, y = 0, z = 0 })
			check(w.service:count() == 0 and p.inv.Wood == 1 and w.resyncs == 1)
		end,
	},
	{
		name = "ground bag service: cut entries beyond the entry cap return to the inventory",
		run = function(s)
			local w = world(s)
			local p = w.addPlayer()
			local basket = {}
			for i = 1, 66 do
				basket[string.format("Item%03d", i)] = 1
			end
			local ok, cut = w.service:spawnBag({ x = 0, y = 0, z = 0 }, basket, "drop", 1)
			check(ok and next(cut) ~= nil, "cut entries reported")
			local count = 0
			for _ in cut do
				count += 1
			end
			check(count == 2 and w.service:contents(1).Item001 == 1)
			-- unknown items are dropped by normalize, empty baskets spawn nothing
			local w2 = world(s, { known = { Wood = true } })
			local ok2, _, id2 = w2.service:spawnBag(
				{ x = 0, y = 0, z = 0 },
				{ Wood = 2, Ghost = 3 },
				"spill",
				1
			)
			check(ok2 and id2 == 1 and w2.service:contents(1).Ghost == nil)
			local ok3, _, id3 = w2.service:spawnBag({ x = 0, y = 0, z = 0 }, { Ghost = 3 }, "spill", 1)
			check(ok3 and id3 == nil and w2.service:count() == 1)
			p.inv = {}
		end,
	},
	{
		name = "ground bag service: spawnBag validates position and kind",
		run = function(s)
			local w = world(s)
			check(not w.service:spawnBag({ x = math.huge, y = 0, z = 0 }, { Wood = 1 }, "drop", 1))
			check(not w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "chest", 1))
			check(not w.service:spawnBag(nil, { Wood = 1 }, "drop", 1))
			check(not w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, nil, 1))
			check(w.service:count() == 0 and #w.visuals == 0)
			for _, kind in ipairs({ "death", "drop", "spill" }) do
				check((w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, kind, 1)))
			end
			check(w.service:count() == 3)
		end,
	},
	{
		name = "ground bag service: items are taken one by one in id order, remainder stays",
		run = function(s)
			local w = world(s, { capacity = 7 })
			local looter = w.addPlayer({ Bread = 1 })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 5, Herb = 2, Stone = 4 }, "death", 9)
			-- next entry in id order is Herb (2): fits entirely
			w.visuals[1].handlers.onTrigger(looter)
			check(looter.inv.Herb == 2 and w.service:contents(1).Herb == nil, "Herb first")
			check(w.resyncs == 1)
			-- next is Stone (4), capacity 7, holds 3 -> 4 fit? total 3 + 4 = 7 fits
			w.visuals[1].handlers.onTrigger(looter)
			check(looter.inv.Stone == 4 and w.service:contents(1).Stone == nil, "Stone second")
			-- Wood (5): inventory full -> refused, remainder stays, notify
			w.visuals[1].handlers.onTrigger(looter)
			check(looter.inv.Wood == nil and w.service:contents(1).Wood == 5, "full refuses")
			check(w.notes[#w.notes] == "Inventory full")
			check(w.resyncs == 2, "no resync without a grant")
		end,
	},
	{
		name = "ground bag service: partial pickup keeps the remainder of that entry and notifies",
		run = function(s)
			local w = world(s, { capacity = 6 })
			local looter = w.addPlayer({ Bread = 4 })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 5 }, "drop", 1)
			w.service:pickupOne(looter, 1, "Wood")
			check(looter.inv.Wood == 2 and w.service:contents(1).Wood == 3, "partial")
			check(w.notes[1] == "Inventory full" and w.service:count() == 1)
		end,
	},
	{
		name = "ground bag service: taking the last entry destroys the bag and cancels its timer",
		run = function(s)
			local w = world(s)
			local looter = w.addPlayer({ Bread = 1 })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 2 }, "drop", 1)
			w.service:pickupOne(looter, 1, "Wood")
			check(w.service:count() == 0 and w.visuals[1].destroyed and w.timers[1].live == false)
			check(looter.inv.Wood == 2 and #w.notes == 0)
			-- unknown entry / unknown bag are ignored
			w.service:pickupOne(looter, 1, "Wood")
			w.service:pickupOne(looter, 99, "Wood")
			w.service:pickupOne(looter, 1, 5)
			check(looter.inv.Wood == 2)
		end,
	},
	{
		name = "ground bag service: take all is refused unless the own inventory is empty",
		run = function(s)
			local w = world(s)
			local full = w.addPlayer({ Bread = 1, OldSword = 1 })
			local empty = w.addPlayer({ OldSword = 1, StoneAxe = 1 }) -- starter kit only counts as empty
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 2, Herb = 1 }, "death", 1)
			w.service:pickupAll(full, 1)
			check(w.notes[1] == "Inventory must be empty to take all", "refused with notice")
			check(w.service:contents(1).Wood == 2 and full.inv.Wood == nil, "nothing moved")
			w.service:pickupAll(empty, 1)
			check(empty.inv.Wood == 2 and empty.inv.Herb == 1 and w.service:count() == 0, "take all")
		end,
	},
	{
		name = "ground bag service: the prompt takes all for an empty inventory, one entry otherwise",
		run = function(s)
			local w = world(s)
			local empty = w.addPlayer({})
			local full = w.addPlayer({ Bread = 1 })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 2, Herb = 1 }, "death", 1)
			w.visuals[1].handlers.onTrigger(full)
			check(full.inv.Herb == 1 and full.inv.Wood == nil, "single entry for a non-empty inventory")
			w.visuals[1].handlers.onTrigger(empty)
			check(empty.inv.Wood == 2 and w.service:count() == 0, "take all for an empty inventory")
		end,
	},
	{
		name = "ground bag service: an entry that does not fit (sword) blocks nothing when fits is injected",
		run = function(s)
			local w = world(s, { withFits = true, unfit = { OldSword = true } })
			local looter = w.addPlayer({ Bread = 1 })
			-- sorted ids: OldSword (does not fit, first), Wood
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { OldSword = 1, Wood = 2 }, "death", 9)
			w.visuals[1].handlers.onTrigger(looter)
			check(looter.inv.Wood == 2 and looter.inv.OldSword == nil, "Wood taken past the unfit sword")
			check(w.service:contents(1).OldSword == 1 and w.service:contents(1).Wood == nil)
			check(#w.notes == 0, "no notice while something was taken")
			-- Only the sword is left: nothing fits -> notice, bag unchanged, no resync.
			local resyncs = w.resyncs
			w.visuals[1].handlers.onTrigger(looter)
			check(w.notes[#w.notes] == "Inventory full" and w.service:contents(1).OldSword == 1)
			check(w.resyncs == resyncs and looter.inv.OldSword == nil)
		end,
	},
	{
		name = "ground bag service: all entries unfit => one notice, bag and inventory unchanged",
		run = function(s)
			local w = world(s, { withFits = true, unfit = { OldSword = true, Wood = true, Herb = true } })
			local looter = w.addPlayer({ Bread = 1 })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { OldSword = 1, Wood = 2, Herb = 1 }, "death", 9)
			w.visuals[1].handlers.onTrigger(looter)
			check(#w.notes == 1 and w.notes[1] == "Inventory full")
			local c = w.service:contents(1)
			check(c.OldSword == 1 and c.Wood == 2 and c.Herb == 1, "bag unchanged")
			check(looter.inv.Bread == 1 and w.total(looter) == 1, "inventory unchanged")
			-- a refused collector (dead) gets no notice
			looter.alive = false
			w.visuals[1].handlers.onTrigger(looter)
			check(#w.notes == 1, "access checks come before the notice")
		end,
	},
	{
		name = "ground bag service: without fits the prompt keeps the old behaviour (first id only); a throwing fits falls back to it",
		run = function(s)
			local w = world(s, { unfit = { Herb = true } })
			local looter = w.addPlayer({ Bread = 1 })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Herb = 1, Wood = 2 }, "death", 9)
			w.visuals[1].handlers.onTrigger(looter)
			check(
				looter.inv.Wood == nil and w.notes[1] == "Inventory full",
				"first id Herb blocks (documented)"
			)
			check(w.service.deps.fits == nil, "fits is optional")
			local w2 = world(s, { withFits = true })
			w2.failFits = true
			local looter2 = w2.addPlayer({ Bread = 1 })
			w2.service:spawnBag({ x = 0, y = 0, z = 0 }, { Herb = 1, Wood = 2 }, "death", 9)
			w2.visuals[1].handlers.onTrigger(looter2)
			check(looter2.inv.Herb == 1 and #w2.warns == 1, "fallback to the first entry and a warning")
		end,
	},
	{
		name = "ground bag service: with fits injected, random pickups conserve every item",
		run = function(s)
			local ids = { "Wood", "Herb", "Stone", "Bread", "OldSword" }
			for seed = 1, 20 do
				local state = seed * 104729
				local function rnd(lo: number, hi: number): number
					state = (state * 1103515245 + 12345) % 2147483648
					return lo + (state // 65536) % (hi - lo + 1)
				end
				local w = world(s, { capacity = 30, withFits = true, unfit = { OldSword = true } })
				local players = {}
				for i = 1, 3 do
					players[i] = w.addPlayer({ OldSword = 1, Wood = 5, Herb = 3, Stone = 4 })
				end
				local before = sumWorld(w, ids)
				for step = 1, 80 do
					local p = players[rnd(1, 3)]
					local action = rnd(1, 3)
					local bagId = rnd(1, math.max(1, w.service.nextId - 1))
					if action == 1 then
						w.service:onDeath(p, { x = 0, y = 0, z = 0 })
					elseif action == 2 then
						w.service:trigger(p, bagId)
					else
						w.service:pickupOne(p, bagId, ids[rnd(1, 5)])
					end
					local now = sumWorld(w, ids)
					for _, id in ipairs(ids) do
						check(now[id] == before[id], string.format("seed %d step %d %s", seed, step, id))
					end
				end
			end
		end,
	},
	{
		name = "ground bag service: dead, distant, cooled-down and busy collectors are refused",
		run = function(s)
			local w = world(s, { cooldown = 1 })
			local p = w.addPlayer({ Bread = 1 })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1, Herb = 1, Stone = 1 }, "drop", 1)
			p.alive = false
			w.service:pickupOne(p, 1, "Wood")
			check(p.inv.Wood == nil, "dead refused")
			p.alive = true
			p.pos = { x = 50, y = 0, z = 0 }
			w.service:pickupOne(p, 1, "Wood")
			check(p.inv.Wood == nil, "too far refused")
			p.pos = { x = 10, y = 0, z = 0 }
			w.service:pickupOne(p, 1, "Wood")
			check(p.inv.Wood == 1, "range edge allowed")
			w.service:pickupOne(p, 1, "Herb")
			check(p.inv.Herb == nil, "cooldown refused")
			w.advance(1.5)
			w.service:pickupOne(p, 1, "Herb")
			check(p.inv.Herb == 1, "after cooldown")
			-- busy flag: a grant callback that re-enters is refused
			local reentered = false
			local w2 = world(s)
			local q = w2.addPlayer({})
			w2.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			local original = w2.service.deps.addUpTo
			w2.service.deps.addUpTo = function(pl, id, n)
				w2.service:pickupOne(pl, 1, "Wood")
				reentered = w2.service:contents(1).Wood == 1
				return original(pl, id, n)
			end
			w2.service:pickupOne(q, 1, "Wood")
			check(reentered and q.inv.Wood == 1, "busy bag refused re-entry, single grant")
			-- forgetPlayer clears the cooldown
			w.service:forgetPlayer(p)
			check(w.ready[p] == nil)
		end,
	},
	{
		name = "ground bag service: the 41st bag evicts the oldest and cancels its timer",
		run = function(s)
			local w = world(s)
			for i = 1, 40 do
				w.clock = i
				check((w.service:spawnBag({ x = i, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)))
			end
			check(w.service:count() == 40)
			w.clock = 100
			check((w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)))
			check(w.service:count() == 40 and w.service:contents(1) == nil, "oldest evicted")
			check(
				w.visuals[1].destroyed and w.timers[1].live == false and w.cancelled == 1,
				"timer cancelled"
			)
			check(#w.warns == 1 and w.service:contents(41) ~= nil)
		end,
	},
	{
		name = "ground bag service: at the cap with only death bodies a spill/drop spawn is refused (G2b-2b-3b)",
		run = function(s)
			local w = world(s)
			for i = 1, 40 do
				w.clock = i
				check((w.service:spawnBag({ x = i, y = 0, z = 0 }, { Wood = 1 }, "death", 1)))
			end
			w.clock = 100
			for _, kind in { "spill", "drop" } do
				local ok, cut, id = w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 2 }, kind, 1)
				check(ok == false and next(cut) == nil and id == nil, kind .. ": refused")
				check(
					w.service:count() == 40 and w.service:contents(1) ~= nil,
					kind .. ": no death body evicted"
				)
				check(w.visuals[#w.visuals].destroyed, kind .. ": no visual left behind")
			end
			check(liveVisuals(w) == 40 and w.cancelled == 0, "only the 40 bodies remain")
			check(#w.warns == 1, "refusal warned once (rate limited)")
			-- a new death body still evicts the oldest death body
			check((w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "death", 2)))
			check(w.service:count() == 40 and w.service:contents(1) == nil, "death evicts death")
		end,
	},
	{
		name = "ground bag service: expiry removes the bag; kinds use their own TTL",
		run = function(s)
			local w = world(s)
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "death", 1)
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			w.advance(121)
			check(w.service:count() == 1 and w.service:contents(1) ~= nil, "drop expired, death alive")
			w.advance(480)
			check(w.service:count() == 0 and liveVisuals(w) == 0)
		end,
	},
	{
		name = "ground bag service: external destruction forgets the bag; shutdown cleans up",
		run = function(s)
			local w = world(s)
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			w.visuals[1].handlers.onGone()
			check(w.service:count() == 1 and w.timers[1].live == false)
			w.service:shutdown()
			check(w.service:count() == 0 and liveVisuals(w) == 1 and w.timers[2].live == false)
			check(
				not w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1),
				"no spawn after shutdown"
			)
		end,
	},
	{
		name = "ground bag service: double pickup conserves items",
		run = function(s)
			local w = world(s)
			local a = w.addPlayer({})
			local b = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 3 }, "drop", 1)
			w.service:pickupOne(a, 1, "Wood")
			w.service:pickupOne(b, 1, "Wood")
			w.service:pickupAll(b, 1)
			check(a.inv.Wood == 3 and b.inv.Wood == nil and w.service:count() == 0)
		end,
	},
	{
		name = "ground bag service: seeded random deaths and pickups conserve every item",
		run = function(s)
			local ids = { "Wood", "Herb", "Stone", "Bread", "OldSword" }
			for seed = 1, 20 do
				local state = seed * 7919
				local rng = {
					NextInteger = function(_self: any, lo: number, hi: number)
						state = (state * 1103515245 + 12345) % 2147483648
						return lo + (state // 65536) % (hi - lo + 1)
					end,
				}
				local w = world(s, { capacity = 30 })
				local players = {}
				for i = 1, 3 do
					players[i] = w.addPlayer({ OldSword = 1, Wood = 5, Herb = 3, Stone = 4 })
				end
				local before = sumWorld(w, ids)
				for step = 1, 80 do
					local p = players[rng:NextInteger(1, 3)]
					local action = rng:NextInteger(1, 4)
					if action == 1 then
						w.service:onDeath(p, { x = 0, y = 0, z = 0 })
					elseif action == 2 then
						local bagId = rng:NextInteger(1, math.max(1, w.service.nextId - 1))
						w.service:pickupOne(p, bagId, ids[rng:NextInteger(1, 5)])
					elseif action == 3 then
						local bagId = rng:NextInteger(1, math.max(1, w.service.nextId - 1))
						w.service:pickupAll(p, bagId)
					else
						w.service:forgetPlayer(p)
					end
					local now = sumWorld(w, ids)
					for _, id in ipairs(ids) do
						check(now[id] == before[id], string.format("seed %d step %d %s", seed, step, id))
					end
				end
			end
		end,
	},
	{
		name = "ground bag service: source guards (no Port, no remote, one prompt, no persistence, no BindToClose)",
		run = function(s)
			local text = s.read("src/server/GroundBagService.luau")
			for _, needle in ipairs({
				"Port.",
				"Port.add(",
				"RemoteEvent",
				"RemoteFunction",
				"Instance.new",
				"ProximityPrompt",
				"BindToClose",
				"SetAsync",
				"UpdateAsync",
				"RemoveAsync",
				"DataStore",
				"game:GetService",
				"require(",
			}) do
				check(not string.find(text, needle, 1, true), "GroundBagService mentions " .. needle)
			end
			-- StashChest prompt, pickups and loot chests exist today; the bag adds exactly one.
			local server = s.read("src/server/EldoriaServer.server.luau")
			local _, inServer = string.gsub(server, 'Instance%.new%("ProximityPrompt"%)', "")
			check(inServer == 2, "EldoriaServer holds the chest prompt and the single bag prompt")
			check(string.find(server, "GroundBagService.new", 1, true), "wired in EldoriaServer")
			check(string.find(server, "Humanoid", 1, true) and string.find(server, "Died:Once", 1, true))
			check(not string.find(server, "BindToClose", 1, true), "no BindToClose")
		end,
	},
	{
		name = "ground bag service: trigger checks range/alive/cooldown before fits and warnings; probes are capped; warns are rate limited",
		run = function(s)
			local w = world(s, { withFits = true })
			local calls = 0
			local inner = w.service.deps.fits
			w.service.deps.fits = function(p: any, id: string)
				calls += 1
				return inner(p, id)
			end
			w.failFits = true
			local far = w.addPlayer({ Bread = 1 }, { x = 500, y = 0, z = 0 })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Herb = 1, Wood = 2, Stone = 1 }, "death", 9)
			for _ = 1, 5 do
				w.visuals[1].handlers.onTrigger(far)
			end
			check(calls == 0 and #w.warns == 0, "out of range: no fits scan and no warning")
			far.pos = { x = 0, y = 0, z = 0 }
			far.alive = false
			w.visuals[1].handlers.onTrigger(far)
			check(calls == 0 and #w.warns == 0, "dead collector: no fits scan and no warning")
			far.alive = true
			-- failing fits: warning once per interval only
			w.visuals[1].handlers.onTrigger(far)
			w.visuals[1].handlers.onTrigger(far)
			check(#w.warns == 1, "second failure inside the interval is silent: " .. #w.warns)
			w.advance(11)
			w.visuals[1].handlers.onTrigger(far)
			check(#w.warns == 2, "a new warning after the interval: " .. #w.warns)
			check(
				far.inv.Herb == 1 and far.inv.Stone == 1 and far.inv.Wood == 2,
				"every trigger still took one entry (conservation)"
			)
			-- cap: many unfit ids, at most MAX_FITS_PER_TRIGGER probes
			local w2 = world(s, { withFits = true, unfit = {} })
			local count2 = 0
			local basket: any = {}
			for i = 1, 40 do
				local id = string.format("Item%02d", i)
				basket[id] = 1
				w2.known = w2.known or {}
				w2.known[id] = true
				w2.service.deps.itemKnown = function()
					return true
				end
				w2.service.deps.fits = function()
					count2 += 1
					return 0
				end
			end
			local looter = w2.addPlayer({ Bread = 1 })
			local okSpawn = w2.service:spawnBag({ x = 0, y = 0, z = 0 }, basket, "death", 9)
			check(okSpawn, "spawned")
			w2.visuals[1].handlers.onTrigger(looter)
			check(count2 <= s.service.MAX_FITS_PER_TRIGGER and count2 > 0, "bounded probes: " .. count2)
			check(w2.notes[1] == "Inventory full", "notice")
		end,
	},
	{
		name = "loot window: openViewer sends a sorted loot message with footprints, clamped counts and the grid rev",
		run = function(s)
			local w = world(s, { withLoot = true })
			local p = w.addPlayer({})
			w.revs[p] = 7
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 20000, OldSword = 1, Herb = 2 }, "death", 9)
			check(w.service:openViewer(p, 1) == "ok", "opened")
			local loot = w.msgs(p, "loot")
			check(#loot == 1, "one loot message")
			local m = loot[1]
			check(m.bagId == 1 and m.rev == 7 and #m.items == 3, "header")
			check(
				m.items[1].itemId == "Herb"
					and m.items[2].itemId == "OldSword"
					and m.items[3].itemId == "Wood"
			)
			check(m.items[2].w == 1 and m.items[2].h == 4, "footprint")
			check(m.items[3].count == s.service.MAX_LOOT_COUNT, "count clamped to the protocol max")
			check(w.service:contents(1).Wood == 20000, "the bag keeps the real count")
			for _, it in ipairs(m.items) do
				local keys = 0
				for _ in it do
					keys += 1
				end
				check(keys == 4, "whitelisted item fields only")
			end
			-- refusals of open: gone, dead, far, down, no send dep
			check(w.service:openViewer(p, 99) == "not_found")
			check(w.service:openViewer(p, "1") == "not_found")
			local dead = w.addPlayer({})
			dead.alive = false
			check(w.service:openViewer(dead, 1) == "not_allowed")
			local far = w.addPlayer({}, { x = 50, y = 0, z = 0 })
			check(w.service:openViewer(far, 1) == "out_of_range")
			check(w.service.viewerOf[dead] == nil and w.service.viewerOf[far] == nil)
			local w2 = world(s)
			local q = w2.addPlayer({})
			w2.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			check(w2.service:openViewer(q, 1) == "unavailable", "no send dep")
			w.service:shutdown()
			check(w.service:openViewer(p, 1) == "unavailable", "down")
		end,
	},
	{
		name = "loot window: openViaPrompt is OFF by default; ON the prompt opens instead of taking",
		run = function(s)
			local off = world(s, { withLoot = true })
			local a = off.addPlayer({ Bread = 1 })
			off.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 2, Herb = 1 }, "death", 9)
			check(off.service.openViaPrompt == false)
			off.visuals[1].handlers.onTrigger(a)
			check(a.inv.Herb == 1 and #off.sent == 0, "default: the prompt takes, no loot window")
			local on = world(s, { withLoot = true, openViaPrompt = true })
			local b = on.addPlayer({})
			on.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 2, Herb = 1 }, "death", 9)
			on.visuals[1].handlers.onTrigger(b)
			check(next(b.inv) == nil and on.service:contents(1).Wood == 2, "nothing taken")
			check(#on.msgs(b, "loot") == 1 and on.service.viewerOf[b] == 1, "window opened")
		end,
	},
	{
		name = "loot window: two viewers take the same entry -> one grant, the other not_found; both see the push",
		run = function(s)
			local w = world(s, { withLoot = true })
			local a = w.addPlayer({})
			local b = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 3, Herb = 1 }, "drop", 1)
			check(w.service:openViewer(a, 1) == "ok" and w.service:openViewer(b, 1) == "ok")
			check(w.service:takeEntry(a, 1, "Wood") == "ok", "first take")
			check(w.service:takeEntry(b, 1, "Wood") == "not_found", "second take")
			check(a.inv.Wood == 3 and b.inv.Wood == nil and w.basketCalls == 1, "one grant")
			check(w.resyncs == 1, "taker resynced once")
			local la, lb = w.msgs(a, "loot"), w.msgs(b, "loot")
			check(#la == 2 and #lb == 2, "every viewer got the push")
			check(
				#la[2].items == 1 and la[2].items[1].itemId == "Herb" and la[2].rev == 1,
				"taker rev after grant"
			)
			check(lb[2].rev == 0, "each viewer gets its own rev")
			-- the last entry empties the bag: removed, lootClosed to all, viewers cleared
			check(w.service:takeEntry(b, 1, "Herb") == "ok")
			check(w.service:count() == 0 and w.visuals[1].destroyed)
			check(#w.msgs(a, "lootClosed") == 1 and #w.msgs(b, "lootClosed") == 1)
			check(w.service.viewerOf[a] == nil and w.service.viewerOf[b] == nil)
			check(w.service:takeEntry(a, 1, "Herb") == "not_found", "bag gone")
			check(w.service:takeEntry(a, 1, "Ghost") == "not_found")
		end,
	},
	{
		name = "loot window: take after expiry -> not_found, the viewer got lootClosed",
		run = function(s)
			local w = world(s, { withLoot = true })
			local p = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			w.service:openViewer(p, 1)
			w.advance(121)
			check(w.service:count() == 0 and #w.msgs(p, "lootClosed") == 1, "expired and closed")
			check(w.service.viewerOf[p] == nil)
			check(w.service:takeEntry(p, 1, "Wood") == "not_found" and w.service:takeAll(p, 1) == "not_found")
			check(p.inv.Wood == nil and w.basketCalls == 0)
		end,
	},
	{
		name = "loot window: full leaves the entry, grants nothing (no partial entry); other codes map to unavailable",
		run = function(s)
			local w = world(s, { withLoot = true, capacity = 4 })
			local p = w.addPlayer({ Bread = 1 })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 5, Herb = 1 }, "drop", 1)
			w.service:openViewer(p, 1)
			check(w.service:takeEntry(p, 1, "Wood") == "full", "full")
			check(w.service:contents(1).Wood == 5 and p.inv.Wood == nil and w.total(p) == 1, "entry stays")
			check(w.resyncs == 0 and #w.msgs(p, "loot") == 1, "no resync and no push on a refusal")
			w.basketCode = "invalid"
			check(w.service:takeEntry(p, 1, "Herb") == "unavailable", "invalid -> unavailable")
			w.basketCode = nil
			check(w.service.bags[1].busy == false, "busy cleared")
			check(w.service:takeEntry(p, 1, "Herb") == "ok" and p.inv.Herb == 1)
			-- no addBasket dependency: unavailable (never falls back to addUpTo)
			local w2 = world(s, { withLoot = true })
			w2.service.deps.addBasket = nil
			local q = w2.addPlayer({})
			w2.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			w2.service:openViewer(q, 1)
			check(w2.service:takeEntry(q, 1, "Wood") == "unavailable" and q.inv.Wood == nil)
		end,
	},
	{
		name = "loot window: addBasket that grants then raises never duplicates (entry removed, UNKNOWN grant, pushes)",
		run = function(s)
			local w = world(s, { withLoot = true })
			local a = w.addPlayer({})
			local b = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 3, Herb = 1 }, "drop", 1)
			w.service:openViewer(a, 1)
			w.service:openViewer(b, 1)
			w.basketRaiseAfterGrant = true
			check(w.service:takeEntry(a, 1, "Wood") == "unavailable", "raise -> unavailable")
			check(a.inv.Wood == 3 and w.service:contents(1).Wood == nil, "granted once, entry left the bag")
			check(w.service.bags[1].busy == false, "busy cleared")
			check(#w.warns == 1 and string.find(w.warns[1], "UNKNOWN grant", 1, true) ~= nil, "warned")
			check(string.find(w.warns[1], "3x Wood", 1, true) ~= nil, "warn names the entry")
			check(w.resyncs == 1, "taker resynced")
			local la, lb = w.msgs(a, "loot"), w.msgs(b, "loot")
			check(#la == 2 and #lb == 2, "both viewers got the push")
			check(#lb[2].items == 1 and lb[2].items[1].itemId == "Herb", "pushed contents without Wood")
			-- retries cannot grant the same entry again
			w.basketRaiseAfterGrant = false
			check(w.service:takeEntry(a, 1, "Wood") == "not_found", "retry not_found")
			check(w.service:takeEntry(b, 1, "Wood") == "not_found", "other viewer not_found")
			check(a.inv.Wood == 3 and b.inv.Wood == nil and w.basketCalls == 1, "no second grant")
			-- a raise on the last entry empties and removes the bag, closing every window
			w.basketRaiseAfterGrant = true
			check(w.service:takeEntry(b, 1, "Herb") == "unavailable")
			check(b.inv.Herb == 1 and w.service:count() == 0 and w.visuals[1].destroyed, "bag removed")
			check(#w.msgs(a, "lootClosed") == 1 and #w.msgs(b, "lootClosed") == 1, "lootClosed to all")
			check(w.service.viewerOf[a] == nil and w.service.viewerOf[b] == nil)
			-- a raise BEFORE any grant also removes the entry (possible loss, never a duplicate)
			local w2 = world(s, { withLoot = true })
			local q = w2.addPlayer({})
			w2.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1, Herb = 2 }, "drop", 1)
			w2.service:openViewer(q, 1)
			w2.basketRaise = true
			check(w2.service:takeAll(q, 1) == "unavailable")
			check(next(q.inv) == nil and w2.service:count() == 0, "removed, nothing granted")
			check(#w2.warns == 1 and string.find(w2.warns[1], "UNKNOWN grant", 1, true) ~= nil)
			check(#w2.msgs(q, "lootClosed") == 1)
		end,
	},
	{
		name = "loot single take: n units decrement the entry; n = count removes it; n > count not_found; whole entry unchanged",
		run = function(s)
			local w = world(s, { withLoot = true })
			local p = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 5, Herb = 2 }, "drop", 1)
			w.service:openViewer(p, 1)
			check(w.service:takeEntry(p, 1, "Wood", 1) == "ok", "take one")
			check(p.inv.Wood == 1 and w.service:contents(1).Wood == 4, "1 of 5 leaves 4")
			check(w.resyncs == 1 and #w.msgs(p, "loot") == 2, "resync and push after a single take")
			local pushed = w.msgs(p, "loot")[2]
			check(pushed.items[2].itemId == "Wood" and pushed.items[2].count == 4, "push shows 4")
			-- more than the entry holds: not_found, nothing moves, no grant call
			local calls = w.basketCalls
			check(w.service:takeEntry(p, 1, "Wood", 5) == "not_found", "n > count")
			check(p.inv.Wood == 1 and w.service:contents(1).Wood == 4 and w.basketCalls == calls, "unchanged")
			-- invalid counts are refused by the service too (defence in depth behind the protocol)
			for _, bad in { 0, -1, 0 / 0, 1.5, math.huge, -math.huge, "1", true, {} } do
				check(w.service:takeEntry(p, 1, "Wood", bad) == "not_found", "bad n " .. tostring(bad))
			end
			check(w.service:contents(1).Wood == 4 and w.basketCalls == calls, "nothing moved on bad n")
			-- n = count removes the entry, the bag stays for the other entries
			check(w.service:takeEntry(p, 1, "Wood", 4) == "ok", "take the rest")
			check(p.inv.Wood == 5 and w.service:contents(1).Wood == nil and w.service:count() == 1)
			check(w.service:takeEntry(p, 1, "Wood", 1) == "not_found", "entry gone")
			-- whole entry (no n) is unchanged: all units, the empty bag closes every window
			check(w.service:takeEntry(p, 1, "Herb") == "ok" and p.inv.Herb == 2)
			check(w.service:count() == 0 and #w.msgs(p, "lootClosed") == 1, "bag removed and closed")
		end,
	},
	{
		name = "loot single take: full refuses with nothing moved; out_of_range unchanged",
		run = function(s)
			local w = world(s, { withLoot = true, capacity = 1 })
			local p = w.addPlayer({ Bread = 1 })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 5 }, "drop", 1)
			w.service:openViewer(p, 1)
			check(w.service:takeEntry(p, 1, "Wood", 1) == "full", "full")
			check(p.inv.Wood == nil and w.service:contents(1).Wood == 5 and w.resyncs == 0, "nothing moved")
			check(w.service.bags[1].busy == false, "busy cleared")
			w.capacity = 10
			p.pos = { x = 50, y = 0, z = 0 }
			check(w.service:takeEntry(p, 1, "Wood", 1) == "out_of_range", "out of range")
			check(p.inv.Wood == nil and w.service:contents(1).Wood == 5, "unchanged out of range")
			check(w.service.viewerOf[p] == nil and #w.msgs(p, "lootClosed") == 1, "window closed")
		end,
	},
	{
		name = "loot single take: last-unit race between two viewers grants exactly once",
		run = function(s)
			local w = world(s, { withLoot = true })
			local a = w.addPlayer({})
			local b = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 2 }, "drop", 1)
			w.service:openViewer(a, 1)
			w.service:openViewer(b, 1)
			check(w.service:takeEntry(a, 1, "Wood", 1) == "ok" and w.service:contents(1).Wood == 1)
			local ra = w.service:takeEntry(b, 1, "Wood", 1)
			local rb = w.service:takeEntry(a, 1, "Wood", 1)
			check(ra == "ok" and rb == "not_found", "exactly one gets the last unit: " .. ra .. "/" .. rb)
			check((a.inv.Wood or 0) + (b.inv.Wood or 0) == 2, "no duplicate: 2 units in total")
			check(a.inv.Wood == 1 and b.inv.Wood == 1 and w.basketCalls == 2, "one grant per accepted take")
			check(w.service:count() == 0, "the last unit empties and removes the bag")
		end,
	},
	{
		name = "loot single take: a raising grant (UNKNOWN) decrements by exactly n, never a duplicate",
		run = function(s)
			local w = world(s, { withLoot = true })
			local a = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 5 }, "drop", 1)
			w.service:openViewer(a, 1)
			w.basketRaiseAfterGrant = true
			check(w.service:takeEntry(a, 1, "Wood", 1) == "unavailable", "raise -> unavailable")
			check(a.inv.Wood == 1 and w.service:contents(1).Wood == 4, "decremented by exactly 1")
			check(#w.warns == 1 and string.find(w.warns[1], "1x Wood", 1, true) ~= nil, "warn names 1x Wood")
			-- a raise BEFORE the grant also decrements (possible loss of n, never a duplicate)
			w.basketRaiseAfterGrant = false
			w.basketRaise = true
			check(w.service:takeEntry(a, 1, "Wood", 2) == "unavailable")
			check(a.inv.Wood == 1 and w.service:contents(1).Wood == 2, "decremented by exactly 2")
			w.basketRaise = false
			check(w.service:takeEntry(a, 1, "Wood") == "ok" and a.inv.Wood == 3, "rest still takeable")
			check(w.service:count() == 0)
		end,
	},
	{
		name = "loot window: takeAll ignores the starter kit and is all-or-nothing",
		run = function(s)
			local w = world(s, { withLoot = true, capacity = 6 })
			local starter = w.addPlayer({ OldSword = 1, StoneAxe = 1 })
			local busy = w.addPlayer({ Bread = 1 })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 3, Herb = 2 }, "death", 9)
			w.service:openViewer(starter, 1)
			w.service:openViewer(busy, 1)
			check(w.service:takeAll(busy, 1) == "not_allowed", "non-empty inventory refused")
			check(busy.inv.Wood == nil and w.basketCalls == 0)
			-- starter kit (2) + 5 > capacity 6: full, nothing granted
			check(w.service:takeAll(starter, 1) == "full", "all-or-nothing full")
			check(starter.inv.Wood == nil and starter.inv.Herb == nil and w.service:contents(1).Wood == 3)
			w.capacity = 10
			check(w.service:takeAll(starter, 1) == "ok", "starter kit counts as empty")
			check(starter.inv.Wood == 3 and starter.inv.Herb == 2 and w.service:count() == 0)
			check(#w.msgs(busy, "lootClosed") == 1 and #w.msgs(starter, "lootClosed") == 1)
		end,
	},
	{
		name = "loot window: not a viewer, dead and down are refused with distinct codes",
		run = function(s)
			local w = world(s, { withLoot = true })
			local p = w.addPlayer({})
			local other = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1, Herb = 1 }, "drop", 1)
			check(w.service:takeEntry(other, 1, "Wood") == "not_allowed", "not a viewer")
			check(w.service:takeAll(other, 1) == "not_allowed", "not a viewer (all)")
			w.service:openViewer(p, 1)
			p.alive = false
			check(w.service:takeEntry(p, 1, "Wood") == "not_allowed", "dead")
			p.alive = true
			check(w.service:closeViewer(p, 2) == "not_allowed" and w.service:closeViewer(p, 1) == "ok")
			check(w.service:takeEntry(p, 1, "Wood") == "not_allowed", "closed window")
			check(#w.msgs(p, "lootClosed") == 0, "client close sends nothing")
			w.service:openViewer(p, 1)
			w.service:shutdown()
			check(w.service:takeEntry(p, 1, "Wood") == "unavailable", "down")
			check(w.basketCalls == 0 and w.total(p) == 0)
		end,
	},
	{
		name = "loot window: opening a second bag closes the first",
		run = function(s)
			local w = world(s, { withLoot = true })
			local p = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			w.service:spawnBag({ x = 1, y = 0, z = 0 }, { Herb = 1 }, "drop", 1)
			w.service:openViewer(p, 1)
			check(w.service:openViewer(p, 1) == "ok" and #w.msgs(p, "lootClosed") == 0, "reopen same bag")
			check(w.service:openViewer(p, 2) == "ok")
			local closed = w.msgs(p, "lootClosed")
			check(#closed == 1 and closed[1].bagId == 1, "first closed")
			check(w.service.viewerOf[p] == 2 and w.service.bags[1].viewers[p] == nil)
			check(w.service:takeEntry(p, 1, "Wood") == "not_allowed", "old bag no longer open")
			check(w.service:takeEntry(p, 2, "Herb") == "ok")
		end,
	},
	{
		name = "loot window: out_of_range on take removes the viewer and sends lootClosed",
		run = function(s)
			local w = world(s, { withLoot = true })
			local p = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			w.service:openViewer(p, 1)
			p.pos = { x = 30, y = 0, z = 0 }
			check(w.service:takeEntry(p, 1, "Wood") == "out_of_range")
			check(w.service.viewerOf[p] == nil and #w.msgs(p, "lootClosed") == 1)
			p.pos = { x = 0, y = 0, z = 0 }
			check(w.service:takeEntry(p, 1, "Wood") == "not_allowed", "must reopen")
			check(p.inv.Wood == nil and w.service:contents(1).Wood == 1)
		end,
	},
	{
		name = "loot window: the range sweep runs only while viewers exist, closes far/dead viewers and stops on shutdown",
		run = function(s)
			local w = world(s, { withLoot = true })
			local a = w.addPlayer({})
			local b = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "death", 1)
			local base = w.liveTimers()
			check(base == 1, "only the TTL timer before any viewer")
			w.service:openViewer(a, 1)
			w.service:openViewer(b, 1)
			check(w.liveTimers() == 2, "one sweep timer for all viewers")
			w.advance(0.5)
			check(w.liveTimers() == 2 and w.service.viewerOf[a] == 1, "rescheduled, nobody closed")
			a.pos = { x = 40, y = 0, z = 0 }
			w.advance(0.5)
			check(w.service.viewerOf[a] == nil and #w.msgs(a, "lootClosed") == 1, "far viewer closed")
			check(w.service.viewerOf[b] == 1)
			b.alive = false
			w.advance(0.5)
			check(w.service.viewerOf[b] == nil and #w.msgs(b, "lootClosed") == 1, "dead viewer closed")
			w.advance(0.5)
			check(w.liveTimers() == 1, "no viewers: the sweep stops")
			-- shutdown cancels a running sweep and closes the windows
			b.alive = true
			w.service:openViewer(b, 1)
			check(w.liveTimers() == 2)
			w.service:shutdown()
			check(w.liveTimers() == 0 and w.service.sweepHandle == nil, "sweep cancelled")
			check(#w.msgs(b, "lootClosed") == 2 and next(w.service.viewerOf) == nil)
			w.advance(5)
			check(w.liveTimers() == 0, "nothing rescheduled after shutdown")
		end,
	},
	{
		name = "loot window: eviction and external destruction close viewers; forgetPlayer drops the viewer",
		run = function(s)
			local w = world(s, { withLoot = true })
			local p = w.addPlayer({})
			local q = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Herb = 1 }, "drop", 1)
			w.service:openViewer(p, 1)
			w.visuals[1].handlers.onGone()
			check(#w.msgs(p, "lootClosed") == 1 and w.service.viewerOf[p] == nil, "onGone closes")
			w.service:openViewer(q, 2)
			w.service:forgetPlayer(q)
			check(w.service.viewerOf[q] == nil and w.service.bags[2].viewers[q] == nil)
			check(#w.msgs(q, "lootClosed") == 0, "leaving player gets no message")
			-- eviction of an open bag
			local w2 = world(s, { withLoot = true })
			local r = w2.addPlayer({})
			for i = 1, 40 do
				w2.clock = i
				w2.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			end
			w2.service:openViewer(r, 1)
			w2.clock = 100
			w2.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			check(w2.service:contents(1) == nil and #w2.msgs(r, "lootClosed") == 1, "evicted bag closed")
		end,
	},
	{
		name = "loot window: seeded random opens and takes conserve every item",
		run = function(s)
			local ids = { "Wood", "Herb", "Stone", "OldSword" }
			for seed = 1, 20 do
				local state = seed * 31337
				local function rnd(lo: number, hi: number): number
					state = (state * 1103515245 + 12345) % 2147483648
					return lo + (state // 65536) % (hi - lo + 1)
				end
				local w = world(s, { withLoot = true, capacity = 20 })
				local players = {}
				for i = 1, 3 do
					players[i] = w.addPlayer({ OldSword = 1, Wood = 5, Herb = 3, Stone = 4 })
				end
				local before = sumWorld(w, ids)
				for step = 1, 80 do
					local p = players[rnd(1, 3)]
					local bagId = rnd(1, math.max(1, w.service.nextId - 1))
					local action = rnd(1, 5)
					if action == 1 then
						w.service:onDeath(p, { x = 0, y = 0, z = 0 })
					elseif action == 2 then
						w.service:openViewer(p, bagId)
					elseif action == 3 then
						w.service:takeEntry(p, bagId, ids[rnd(1, 4)])
					elseif action == 4 then
						w.service:takeAll(p, bagId)
					else
						w.advance(0.5)
					end
					local now = sumWorld(w, ids)
					for _, id in ipairs(ids) do
						check(now[id] == before[id], string.format("seed %d step %d %s", seed, step, id))
					end
				end
			end
		end,
	},
	{
		name = "owner window: onDeath bag is owner-only for 300 s on every path, refusals change nothing",
		run = function(s)
			local w = world(s, { withLoot = true })
			local owner = w.addPlayer({ Wood = 3, Herb = 2 })
			local other = w.addPlayer({})
			w.clock = 50
			w.service:onDeath(owner, { x = 0, y = 0, z = 0 })
			check(w.service:count() == 1)
			-- other player: every route refused as not_allowed
			check(w.service:openViewer(other, 1) == "not_allowed", "open refused")
			check(w.service.viewerOf[other] == nil and #w.msgs(other, "loot") == 0)
			check(w.service:takeEntry(other, 1, "Wood") == "not_allowed", "take refused")
			check(w.service:takeAll(other, 1) == "not_allowed", "take-all refused")
			w.service:pickupOne(other, 1, "Wood")
			w.service:pickupAll(other, 1)
			check(w.service:contents(1).Wood == 3 and w.service:contents(1).Herb == 2, "bag untouched")
			check(other.inv.Wood == nil and w.basketCalls == 0 and w.total(other) == 0)
			-- the owner is allowed inside the window
			check(w.service:openViewer(owner, 1) == "ok")
			check(w.service:takeEntry(owner, 1, "Wood", 1) == "ok" and owner.inv.Wood == 1)
			-- 299 s after creation: still locked; exactly 300 s: open to anyone
			w.clock = 50 + 299
			check(w.service:openViewer(other, 1) == "not_allowed")
			w.clock = 50 + 300
			check(w.service:openViewer(other, 1) == "ok", "open at 300 s")
			check(w.service:takeEntry(other, 1, "Herb") == "ok" and other.inv.Herb == 2)
		end,
	},
	{
		name = "owner window: manual drops and plain spawned bags are never locked",
		run = function(s)
			local w = world(s, { withLoot = true })
			local owner = w.addPlayer({})
			local other = w.addPlayer({})
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", owner.UserId)
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "spill", owner.UserId)
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "death", owner.UserId)
			for id = 1, 3 do
				check(w.service:openViewer(other, id) == "ok", "bag " .. id .. " open to others")
			end
		end,
	},
	{
		name = "owner window: prompt path tells the refused player the remaining seconds",
		run = function(s)
			for _, viaPrompt in { false, true } do
				local w = world(s, { withLoot = true, openViaPrompt = viaPrompt })
				local owner = w.addPlayer({ Wood = 3 })
				local other = w.addPlayer({ Bread = 1 })
				w.service:onDeath(owner, { x = 0, y = 0, z = 0 })
				w.clock += 30
				w.service:trigger(other, 1)
				check(
					#w.notes == 1 and string.find(w.notes[1], "270", 1, true) ~= nil,
					"notice with 270 s left"
				)
				check(w.service:contents(1).Wood == 3 and w.total(other) == 1, "nothing taken")
				-- the owner gets no notice
				if viaPrompt then
					w.service:trigger(owner, 1)
					check(#w.notes == 1, "owner not notified")
				end
				-- after the window the prompt works for the other player
				w.clock += 270
				w.service:trigger(other, 1)
				check(#w.notes == 1, "no notice after the window")
				if viaPrompt then
					check(w.service.viewerOf[other] == 1)
				else
					check(other.inv.Wood == 3)
				end
			end
		end,
	},
	{
		name = "loot window: GroundBagService source never yields",
		run = function(s)
			local text = s.read("src/server/GroundBagService.luau")
			for _, needle in { "task.", "wait(", ":Wait(", "WaitForChild", "coroutine", "Async", "game:" } do
				check(not string.find(text, needle, 1, true), "GroundBagService mentions " .. needle)
			end
		end,
	},
	{
		name = "live tuning: death bag TTL and owner window come from the windows at creation and stay per bag",
		run = function(s)
			local w = world(s, { withLoot = true, windows = { 600, 200 } })
			local owner = w.addPlayer({ Wood = 3 })
			local owner2 = w.addPlayer({ Herb = 1 })
			local other = w.addPlayer({})
			w.service:onDeath(owner, { x = 0, y = 0, z = 0 })
			-- the dashboard changes afterwards: the existing bag keeps 600 / 200, the next one gets 90 / 30
			w.windows = { 90, 30 }
			w.service:onDeath(owner2, { x = 0, y = 0, z = 0 })
			check(w.service:count() == 2)
			w.advance(31)
			check(
				w.service:openViewer(other, 1) == "not_allowed",
				"bag 1 still locked at 31 s (200 s window)"
			)
			check(w.service:openViewer(other, 2) == "ok", "bag 2 open after its 30 s window")
			w.advance(60) -- 91 s: bag 2 is gone, bag 1 lives on
			check(w.service:contents(2) == nil, "bag 2 expired after 90 s")
			check(w.service:contents(1) ~= nil, "bag 1 lives 600 s")
			w.advance(110) -- 201 s
			check(w.service:openViewer(other, 1) == "ok", "bag 1 open after 200 s")
			w.advance(400) -- 601 s
			check(w.service:contents(1) == nil, "bag 1 expired after 600 s")
		end,
	},
	{
		name = "live tuning: unusable windows keep the defaults (lock >= ttl, raise, non-numbers) and only death bags use them",
		run = function(s)
			for _, bad in { { 100, 100 }, { 100, 150 }, { "x", 10 }, { 100, -1 }, { 100, 0 / 0 }, "boom" } do
				local w = world(s, { withLoot = true, windows = bad })
				local owner = w.addPlayer({ Wood = 1 })
				local other = w.addPlayer({})
				w.service:onDeath(owner, { x = 0, y = 0, z = 0 })
				w.advance(299)
				check(w.service:openViewer(other, 1) == "not_allowed", "default 300 s lock")
				w.advance(1)
				check(w.service:openViewer(other, 1) == "ok", "open at 300 s")
				w.advance(299)
				check(w.service:contents(1) ~= nil, "alive at 599 s")
				w.advance(1)
				check(w.service:contents(1) == nil, "default 600 s TTL")
			end
			local w = world(s, { withLoot = true, windows = { 30, 10 } })
			w.service:spawnBag({ x = 0, y = 0, z = 0 }, { Wood = 1 }, "drop", 1)
			w.advance(100)
			check(w.service:contents(1) ~= nil, "a drop bag keeps its 120 s TTL")
			w.advance(20)
			check(w.service:contents(1) == nil)
		end,
	},
}

return cases
