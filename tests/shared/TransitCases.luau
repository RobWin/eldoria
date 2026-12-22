--!strict
-- Tests of the stash transit between places (ADR 0024): TransitRecord, Transit, RealmReturn, TravelRules
-- and the travel side of Settlement/SettlementSession. The hub uses the real SettlementSession and the
-- realm the real RealmReturn; the store, teleport, clock and timers are fakes with scripted faults.
-- After every scenario the number of usable copies of the stash is checked.
type Case = { name: string, run: (any) -> () }

local HUB = 88476492267325
local ELVES = 125591122962083
local USER = 7

local function eq(got: any, want: any, message: string)
	assert(got == want, message .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for key, entry in pairs(value) do
		out[key] = deepCopy(entry)
	end
	return out
end

-- Virtual time with threads: sleep yields until advance() reaches the wake-up time.
local function newWorld(): any
	local w: any = { t = 1000, timers = {}, store = {}, faults = {}, updates = 0, hung = {} }
	function w.at(seconds: number, fn: () -> ()): () -> ()
		local timer = { at = w.t + seconds, fn = fn, live = true }
		table.insert(w.timers, timer)
		return function()
			timer.live = false
		end
	end
	function w.spawn(fn: () -> ())
		local ok, err = coroutine.resume(coroutine.create(fn))
		assert(ok, tostring(err))
	end
	function w.sleep(seconds: number)
		local thread = coroutine.running()
		w.at(seconds, function()
			local ok, err = coroutine.resume(thread)
			assert(ok, tostring(err))
		end)
		coroutine.yield()
	end
	function w.advance(seconds: number)
		local target = w.t + seconds
		while true do
			local best: number? = nil
			for index, timer in ipairs(w.timers) do
				if timer.at <= target and (best == nil or timer.at < w.timers[best].at) then
					best = index
				end
			end
			if best == nil then
				break
			end
			local timer = table.remove(w.timers, best) :: any
			w.t = math.max(w.t, timer.at)
			if timer.live then
				timer.fn()
			end
		end
		w.t = target
	end
	-- One fault per call from w.faults (a list, or w.allFail): "error" nothing written, "applied" written
	-- and then raised, "hang" waits for w.unhang(), false = works. The transform runs twice, as allowed.
	function w.update(key: string, transform: (any) -> any): any
		w.updates += 1
		local fault = w.allFail or table.remove(w.faults, 1)
		if fault == "hang" then
			table.insert(w.hung, coroutine.running())
			coroutine.yield()
		elseif fault == "error" then
			error("store down")
		end
		transform(deepCopy(w.store[key]))
		local value = transform(deepCopy(w.store[key]))
		if value ~= nil then
			w.store[key] = deepCopy(value)
		end
		if fault == "applied" then
			error("timeout after the write")
		end
		return deepCopy(value)
	end
	function w.unhang()
		local threads = w.hung
		w.hung = {}
		for _, thread in ipairs(threads) do
			local ok, err = coroutine.resume(thread)
			assert(ok, tostring(err))
		end
	end
	return w
end

-- One server with its own Transit. teleportMode: "ok", "throw" or "hang".
local function newServer(ctx: any, w: any, placeId: number, serverId: string): any
	local s: any = { present = {}, sent = {}, notes = {}, warnings = {}, teleportMode = "ok", studio = false }
	s.races = {} -- [player] = race; the player has "Elf" unless s.noRace
	s.pending = {} -- [player] = published attribute
	s.events = {}
	local ids = 0
	s.transit = ctx.Transit.new({
		store = { update = w.update },
		teleport = {
			send = function(player: any, destination: number, reserve: boolean, nonce: string)
				if s.teleportMode == "throw" then
					error("teleport refused")
				end
				table.insert(
					s.sent,
					{ player = player, placeId = destination, reserve = reserve, nonce = nonce }
				)
				if s.teleportMode == "hang" then
					coroutine.yield()
				end
			end,
		},
		clock = function()
			return w.t
		end,
		delay = w.at,
		spawn = w.spawn,
		sleep = w.sleep,
		newId = function()
			ids += 1
			if s.idFault then
				error("no id")
			end
			return serverId .. "-id" .. ids
		end,
		serverId = serverId,
		placeId = placeId,
		userId = function(player: any)
			return player.userId
		end,
		isPresent = function(player: any)
			return s.present[player] == true
		end,
		canTeleport = function(player: any)
			s.asked = player
			return not s.studio
		end,
		isStudio = function()
			return s.inStudio == true
		end,
		isKnownItem = function(itemId: string)
			return ctx.items.Get(itemId) ~= nil
		end,
		isValidRace = function(race: string)
			return race == "Elf"
		end,
		getRace = function(player: any)
			return s.races[player] or (if s.noRace then nil else "Elf")
		end,
		setArrivalPending = function(player: any, pending: boolean)
			s.pending[player] = pending
			table.insert(s.events, "pending=" .. tostring(pending))
		end,
		applyRace = function(player: any, race: string)
			s.races[player] = race
			table.insert(s.events, "race=" .. race)
		end,
		notify = function(_player: any, text: string)
			table.insert(s.notes, text)
		end,
		warn = function(text: string)
			table.insert(s.warnings, text)
		end,
	})
	function s.lastNonce(): string
		return s.sent[#s.sent].nonce
	end
	return s
end

local function newHub(ctx: any, w: any, serverId: string?): any
	local s = newServer(ctx, w, HUB, serverId or "hub1")
	s.inv = {}
	s.grants = {} -- every grant call, "3xWood"
	s.refuse = {} -- [itemId] = refusal code
	s.session = ctx.Session.new(ctx.Settlement, ctx.items.Get, {
		projection = function()
			return table.clone(s.inv)
		end,
		remove = function(_: any, id: string, n: number)
			local left = (s.inv[id] or 0) - n
			s.inv[id] = if left > 0 then left else nil
			return true
		end,
		grant = function(_: any, id: string, n: number)
			if s.onGrant then
				s.onGrant()
			end
			table.insert(s.grants, n .. "x" .. id)
			if s.refuse[id] then
				return false, s.refuse[id]
			end
			s.inv[id] = (s.inv[id] or 0) + n
			return true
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
			return false
		end,
		-- As the hub wires it (EldoriaSettlement).
		depositRule = function(id: string)
			return ctx.items.Get(id) ~= nil
		end,
		keep = function(id: string)
			return if table.find(ctx.starterTools, id) then 1 else 0
		end,
		lootReady = function()
			return s.lootReady == true
		end,
		notify = function(_: any, text: string)
			table.insert(s.notes, text)
		end,
		clock = function()
			return w.t
		end,
		warn = function(text: string)
			table.insert(s.warnings, text)
		end,
	})
	s.holder = {
		freeze = s.session.freeze,
		release = s.session.release,
		import = function(player: any, stash: any, id: string, loot: any)
			s.session.join(player)
			return s.session.import(player, stash, id, loot)
		end,
	}
	function s.join(player: any)
		s.present[player] = true
		s.session.join(player)
	end
	function s.leave(player: any)
		s.present[player] = nil
		s.transit.leave(player)
		s.session.leave(player)
	end
	local ops = 0
	function s.request(player: any, kind: string, itemId: string, quantity: number): any
		w.advance(1)
		ops += 1
		local view = s.session.view(player)
		return s.session.handle(player, {
			kind = kind,
			opId = "op" .. ops,
			expectedRevision = if view then view.revision else 0,
			itemId = itemId,
			quantity = quantity,
		})
	end
	function s.wood(player: any): number
		local view = s.session.view(player)
		for _, entry in ipairs(if view then view.stash else {}) do
			if entry.itemId == "Wood" then
				return entry.count
			end
		end
		return 0
	end
	-- Wood a player can really take out now (0 while the chest is frozen).
	function s.usable(player: any): number
		local held = s.wood(player)
		if held == 0 then
			return 0
		end
		local before = s.inv.Wood or 0
		if not s.request(player, "withdraw", "Wood", 1).ok then
			return 0
		end
		assert(s.request(player, "deposit", "Wood", 1).ok and (s.inv.Wood or 0) == before, "put back")
		return held
	end
	function s.depart(player: any): (boolean, string)
		local ok, code = false, "no answer"
		w.spawn(function()
			ok, code = s.transit.depart(player, ELVES, { reserve = true })
		end)
		return ok, code
	end
	return s
end

local function newRealm(ctx: any, w: any): any
	local s = newServer(ctx, w, ELVES, "realm1")
	s.extracted = {}
	s.returns = ctx.RealmReturn.new({
		extracted = function(player: any)
			return s.extracted[player] or {}
		end,
		dropExtracted = function(player: any)
			s.extracted[player] = nil
		end,
		canTravel = function(player: any)
			s.asked = player
			return not s.studio
		end,
		isLoaded = function()
			return s.loading ~= true
		end,
		depart = function(player: any)
			return s.transit.depart(player, HUB, { persistent = true })
		end,
		-- Like task.delay: the callback runs in its own thread and may yield.
		delay = function(seconds: number, fn: () -> ())
			return w.at(seconds, function()
				w.spawn(fn)
			end)
		end,
		tell = function(_player: any, text: string)
			table.insert(s.notes, text)
		end,
	})
	s.holder = s.returns
	s.transit.setHolder(s.holder)
	function s.join(player: any)
		s.present[player] = true
	end
	function s.leave(player: any)
		s.present[player] = nil
		s.returns.leave(player)
		s.transit.leave(player)
		s.extracted[player] = nil
	end
	return s
end

local function newPlayer(): any
	return { userId = USER }
end

local function arrive(w: any, server: any, player: any, nonce: any): any
	local result: any = nil
	w.spawn(function()
		result = server.transit.arrive(player, nonce, 4)
	end)
	return function(): any
		return result
	end
end

-- A hub with one player who stored 30 Wood.
local function hubWithWood(ctx: any): (any, any, any)
	local w = newWorld()
	local hub = newHub(ctx, w)
	hub.transit.setHolder(hub.holder)
	local player = newPlayer()
	hub.join(player)
	arrive(w, hub, player, nil) -- every join resolves its arrival first
	assert(hub.session.import(player, { Wood = 30 }, "seed"), "seed")
	eq(hub.usable(player), 30, "seeded chest")
	return w, hub, player
end

-- The player object of the next server after a teleport left `from`.
local function moveTo(from: any, to: any, player: any): any
	local arrived = newPlayer()
	from.leave(player)
	to.join(arrived)
	return arrived
end

local cases: { Case } = {
	{
		name = "transit record: build copies and bounds the stash and refuses unknown items",
		run = function(ctx)
			local R = ctx.Record
			local function known(id: string): boolean
				return ctx.items.Get(id) ~= nil
			end
			local function build(stash: any): (any, any)
				return R.build({
					userId = USER,
					nonce = "n",
					destinationPlaceId = ELVES,
					issuedAt = 1,
					race = "Elf",
					stash = stash,
				}, known)
			end
			local stash = { Wood = 3 }
			local record = build(stash)
			stash.Wood = 9
			eq(record.stash.Wood, 3, "own copy")
			for _, bad in
				ipairs({
					{ Wood = 0 },
					{ Wood = -1 },
					{ Wood = 1.5 },
					{ Wood = 0 / 0 },
					{ Wood = math.huge },
					{ NoSuchItem = 1 },
					{ [1] = 1 },
				} :: { any })
			do
				assert(build(bad) == nil, "a malformed stash is refused")
			end
			local many = {}
			for i = 1, R.MAX_ENTRIES + 1 do
				many["i" .. i] = 1
			end
			assert(R.checkStash(many) ~= nil, "entry bound")
			-- A stash of the whole catalog must fit, otherwise a player could be stuck with it.
			local all = {}
			for id in pairs(ctx.items.Items) do
				all[id] = R.MAX_COUNT
			end
			assert(build(all) ~= nil, "the whole catalog fits into one record")
		end,
	},
	{
		name = "transit record: every mismatch, a tombstone and an expired record are refused",
		run = function(ctx)
			local R = ctx.Record
			local base = R.build({
				userId = USER,
				nonce = "n",
				destinationPlaceId = ELVES,
				issuedAt = 1000,
				stash = {},
			}, function()
				return true
			end)
			local function refusal(change: any?, expected: any?): any
				local record = table.clone(base)
				for key, value in pairs(change or {}) do
					record[key] = value
				end
				local want = { userId = USER, placeId = ELVES, nonce = "n", now = 1010 }
				for key, value in pairs(expected or {}) do
					want[key] = value
				end
				return R.refusal(record, want)
			end
			eq(refusal(), nil, "valid")
			eq(refusal(nil, { nonce = "x" }), "wrong_nonce", "nonce")
			eq(refusal(nil, { userId = 8 }), "wrong_user", "user")
			eq(refusal(nil, { placeId = HUB }), "wrong_place", "place")
			eq(refusal(nil, { now = 1000 + R.TTL_SECONDS }), nil, "last second")
			eq(refusal(nil, { now = 1001 + R.TTL_SECONDS }), "expired", "too old")
			eq(refusal({ claimedBy = "s" }), "already_claimed", "tombstone")
			eq(refusal({ stash = { Wood = -1 } }), "malformed", "stash")
			eq(refusal({ v = 2 }), "malformed", "version")
			eq(R.refusal(nil, {}), "absent", "absent")
			assert(not R.isNonce(nil) and not R.isNonce("") and not R.isNonce(string.rep("x", 51)), "nonce")
		end,
	},
	{
		name = "transit: hub to realm and back carries the stash exactly once, with the extracted loot",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			local ok, code = hub.depart(player)
			assert(ok and code == "departing", "accepted")
			eq(#hub.sent, 1, "one teleport")
			assert(hub.sent[1].reserve and hub.sent[1].placeId == ELVES, "own realm server")
			eq(hub.usable(player), 0, "the chest is locked while travelling")
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			local result = arrive(w, realm, traveller, hub.lastNonce())()
			assert(result.status == "claimed" and result.race == "Elf", "claimed with race")
			eq(realm.returns.freeze(traveller).Wood, 30, "held in the realm")

			realm.extracted[traveller] = { Wood = 5, Stone = 2 }
			realm.returns.runEnded(traveller)
			realm.returns.runEnded(traveller) -- double event
			assert(realm.returns.isReturning(traveller), "no new run meanwhile")
			w.advance(10)
			eq(#realm.sent, 1, "one return")
			assert(realm.sent[1].placeId == HUB and not realm.sent[1].reserve, "public hub")
			local hub2 = newHub(ctx, w, "hub2")
			hub2.transit.setHolder(hub2.holder)
			local back = moveTo(realm, hub2, traveller)
			eq(arrive(w, hub2, back, realm.lastNonce())().status, "claimed", "claimed in the hub")
			eq(hub2.usable(back), 35, "chest plus loot")
			w.advance(1000)
			eq(hub2.usable(back), 35, "nothing arrives later")
		end,
	},
	{
		name = "transit: the race last chosen in the hub is the one the realm gets",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.noRace = true
			hub.races[player] = "Orc"
			hub.races[player] = "Elf" -- changed in front of the gate
			hub.depart(player)
			local realm = newRealm(ctx, w)
			realm.noRace = true
			local traveller = moveTo(hub, realm, player)
			eq(w.store[tostring(USER)].race, "Elf", "recorded at departure")
			eq(arrive(w, realm, traveller, hub.lastNonce())().race, "Elf", "arrives")
		end,
	},
	{
		name = "transit: a death keeps the arrived stash; an empty stash travels too",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			arrive(w, realm, traveller, hub.lastNonce())
			realm.returns.runEnded(traveller) -- died: nothing extracted
			w.advance(10)
			eq(w.store[tostring(USER)].stash.Wood, 30, "the arrived stash goes back")

			local direct = newPlayer()
			local realm2 = newRealm(ctx, w)
			realm2.join(direct)
			eq(arrive(w, realm2, direct, nil)().status, "none", "a normal join")
			realm2.returns.runEnded(direct)
			w.advance(10)
			eq(next(w.store[tostring(USER)].stash), nil, "empty stash")
		end,
	},
	{
		name = "transit: every failed departure of the hub restores the chest exactly once",
		run = function(ctx)
			local faults: { [string]: (any, any, any) -> () } = {
				["store refuses the write"] = function(w, hub, player)
					w.faults = { "error" }
					hub.depart(player)
					eq(#hub.sent, 0, "no teleport without a record")
				end,
				["the write lands but the call fails"] = function(w, hub, player)
					w.faults = { "applied" }
					hub.depart(player)
					eq(#hub.sent, 0, "no teleport without a confirmed record")
				end,
				["TeleportAsync raises and TeleportInitFailed follows"] = function(_, hub, player)
					hub.teleportMode = "throw"
					hub.depart(player)
					hub.transit.teleportFailed(player, nil, "again")
				end,
				["TeleportInitFailed fires twice"] = function(_, hub, player)
					hub.depart(player)
					hub.transit.teleportFailed(player, hub.lastNonce(), "flooded")
					hub.transit.teleportFailed(player, hub.lastNonce(), "flooded")
				end,
				["an accepted teleport never happens"] = function(w, hub, player)
					hub.depart(player)
					w.advance(ctx.Transit.TELEPORT_WATCHDOG_SECONDS - 2)
					eq(hub.usable(player), 0, "still locked")
				end,
				["TeleportAsync never returns"] = function(_, hub, player)
					hub.teleportMode = "hang"
					hub.depart(player)
				end,
				["reclaim answers with an error after it was applied"] = function(w, hub, player)
					w.faults = { false, "applied" } :: { any }
					hub.depart(player)
					hub.transit.teleportFailed(player, hub.lastNonce(), "failed")
				end,
			}
			for name, fault in pairs(faults) do
				local w, hub, player = hubWithWood(ctx)
				local released = 0
				local release = hub.holder.release
				hub.holder.release = function(p: any, travelled: boolean)
					released += 1
					release(p, travelled)
				end
				fault(w, hub, player)
				w.advance(60)
				eq(released, 1, name .. ": one unfreeze")
				eq(hub.usable(player), 30, name .. ": chest restored")
				-- The old nonce is dead: a teleport that still completes brings no second copy.
				if #hub.sent > 0 then
					local realm = newRealm(ctx, w)
					local late = newPlayer()
					realm.join(late)
					eq(arrive(w, realm, late, hub.lastNonce())().status, "already_claimed", name .. ": late")
					eq(next(realm.returns.freeze(late)), nil, name .. ": no second copy")
					assert(#realm.notes == 1, name .. ": the player is told")
				end
				-- And the next departure works.
				hub.teleportMode = "ok"
				assert(hub.depart(player), name .. ": departs again")
			end
		end,
	},
	{
		name = "transit: while the reclaim cannot be confirmed the chest stays locked until the record expired",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local nonce = hub.lastNonce()
			w.allFail = "error"
			hub.transit.teleportFailed(player, nonce, "failed")
			w.advance(ctx.Record.TTL_SECONDS)
			eq(hub.usable(player), 0, "still locked at the end of the record's life")
			w.advance(ctx.Transit.EXPIRY_MARGIN_SECONDS + 31)
			eq(hub.usable(player), 30, "unlocked after expiry")
			w.allFail = nil
			local realm = newRealm(ctx, w)
			local late = newPlayer()
			realm.join(late)
			eq(arrive(w, realm, late, nonce)().status, "expired", "the old record is worthless by then")
		end,
	},
	{
		name = "transit: if the destination claimed first, a failed departure never gives the chest back",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local realm = newRealm(ctx, w)
			local traveller = newPlayer()
			realm.join(traveller)
			eq(arrive(w, realm, traveller, hub.lastNonce())().status, "claimed", "late but valid arrival")
			hub.transit.teleportFailed(player, hub.lastNonce(), "reported too late")
			w.advance(400)
			eq(hub.wood(player), 0, "the source copy is gone")
			eq(realm.returns.freeze(traveller).Wood, 30, "one copy, in the realm")
		end,
	},
	{
		name = "transit: a write that lands after the watchdog reclaimed is fenced off",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			w.faults = { "hang" }
			hub.depart(player)
			w.advance(35)
			eq(hub.usable(player), 30, "restored by the watchdog")
			w.unhang()
			eq(#hub.sent, 0, "the late write starts no teleport")
			assert(w.store[tostring(USER)].claimedBy ~= nil, "the tombstone stays")
			eq(hub.usable(player), 30, "still one copy")
		end,
	},
	{
		name = "transit: replay, wrong place, wrong nonce, wrong user and expiry are rejected; a claim is single",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local nonce = hub.lastNonce()
			hub.leave(player)
			local other = newHub(ctx, w, "hub2")
			other.transit.setHolder(other.holder)
			local realm = newRealm(ctx, w)
			local function try(server: any, joinNonce: any, userId: number?): string
				local p = newPlayer()
				p.userId = userId or USER
				server.join(p)
				local status = arrive(w, server, p, joinNonce)().status
				if status ~= "claimed" then
					eq(next(server.holder.freeze(p)), nil, "nothing was imported")
				end
				return status
			end
			eq(try(other, nonce), "wrong_place", "place")
			eq(try(realm, "guess"), "wrong_nonce", "nonce")
			eq(try(realm, nonce, 8), "absent", "another user has another key")
			eq(try(realm, { nonce }), "none", "garbage in the teleport data")
			eq(try(realm, nonce), "claimed", "refusals did not consume it")
			eq(try(realm, nonce), "already_claimed", "replay")

			local w2, hub2, player2 = hubWithWood(ctx)
			hub2.depart(player2)
			hub2.leave(player2)
			w2.advance(ctx.Record.TTL_SECONDS + 1)
			local realm2 = newRealm(ctx, w2)
			local late = newPlayer()
			realm2.join(late)
			eq(arrive(w2, realm2, late, hub2.lastNonce())().status, "expired", "expired")
		end,
	},
	{
		name = "transit: one join claims once; a double departure and other refusals change nothing",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.studio = true
			local updates = w.updates
			local ok, code = hub.depart(player)
			eq(ok, false, "refused in Studio")
			eq(code, "studio", "Studio code")
			eq(w.updates, updates, "Studio refuses before the store")
			eq(hub.usable(player), 30, "nothing locked")
			hub.studio = false
			assert(hub.depart(player), "first")
			ok, code = hub.depart(player)
			assert(not ok, "second")
			eq(code, "travelling", "second")
			eq(#hub.sent, 1, "one teleport")
			hub.transit.teleportFailed(player, "another nonce", "stale event")
			assert(hub.transit.isTravelling(player), "an event of another departure is ignored")

			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			eq(arrive(w, realm, traveller, hub.lastNonce())().status, "claimed", "first arrival")
			eq(arrive(w, realm, traveller, hub.lastNonce())().status, "repeated", "second arrival")
			eq(realm.returns.freeze(traveller).Wood, 30, "imported once")

			local bare = newHub(ctx, w, "hub3")
			bare.join(player)
			arrive(w, bare, player, nil)
			ok, code = bare.depart(player)
			assert(not ok, "no owner of the stash yet")
			eq(code, "not_ready", "no owner of the stash yet")
		end,
	},
	{
		name = "transit: leaving at any point of a departure restores and rewrites nothing",
		run = function(ctx)
			for _, step in ipairs({ "storing", "teleporting", "recovering" }) do
				local w, hub, player = hubWithWood(ctx)
				if step == "storing" then
					w.faults = { "hang" }
				elseif step == "recovering" then
					w.faults = { false, "error" } :: { any }
				end
				hub.depart(player)
				if step == "recovering" then
					hub.transit.teleportFailed(player, hub.lastNonce(), "failed")
				end
				local updates = w.updates
				hub.leave(player)
				w.unhang()
				w.advance(1000)
				eq(w.updates, updates, step .. ": no store call after the leave")
				eq(#hub.sent, if step == "storing" then 0 else 1, step .. ": no late teleport")
				hub.join(player)
				eq(hub.wood(player), 0, step .. ": the chest is not restored")
			end
		end,
	},
	{
		name = "transit: a return that fails is retried with the same nonce and the stash is kept",
		run = function(ctx)
			local w = newWorld()
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			arrive(w, realm, player, nil)
			realm.extracted[player] = { Wood = 12 }
			w.faults = { "error", "applied", false } :: { any }
			realm.teleportMode = "throw"
			realm.returns.runEnded(player)
			w.advance(40)
			eq(#realm.sent, 0, "no teleport yet")
			eq(realm.returns.freeze(player).Wood, 12, "kept in the realm")
			assert(#realm.notes >= 3, "the player is told about every failure")
			realm.teleportMode = "ok"
			w.advance(31)
			eq(#realm.sent, 1, "retried")
			-- The teleport is slow: the watchdog tries again, then the FIRST teleport completes.
			w.advance(200)
			assert(#realm.sent >= 2, "watchdog retry")
			eq(realm.sent[1].nonce, realm.lastNonce(), "one nonce for the whole trip")
			local hub = newHub(ctx, w)
			hub.transit.setHolder(hub.holder)
			local back = moveTo(realm, hub, player)
			eq(arrive(w, hub, back, realm.sent[1].nonce)().status, "claimed", "late teleport still counts")
			eq(hub.usable(back), 12, "one copy")
			w.advance(1000)
			eq(hub.usable(back), 12, "still one copy")
		end,
	},
	{
		name = "transit: a very long outage does not let the returning stash expire",
		run = function(ctx)
			local w = newWorld()
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			arrive(w, realm, player, nil)
			realm.extracted[player] = { Wood = 12 }
			realm.teleportMode = "throw"
			realm.returns.runEnded(player)
			w.advance(5000)
			realm.teleportMode = "ok"
			w.advance(31)
			local hub = newHub(ctx, w)
			hub.transit.setHolder(hub.holder)
			local back = moveTo(realm, hub, player)
			eq(arrive(w, hub, back, realm.lastNonce())().status, "claimed", "fresh record")
			eq(hub.usable(back), 12, "complete")
		end,
	},
	{
		name = "transit: a retry after the hub already claimed does not send the stash a second time",
		run = function(ctx)
			local w = newWorld()
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			arrive(w, realm, player, nil)
			realm.extracted[player] = { Wood = 12 }
			realm.returns.runEnded(player)
			w.advance(5)
			local hub = newHub(ctx, w)
			hub.transit.setHolder(hub.holder)
			local back = newPlayer()
			hub.join(back)
			eq(arrive(w, hub, back, realm.lastNonce())().status, "claimed", "claimed")
			w.advance(200) -- the realm still sees the player and retries
			eq(next(realm.returns.freeze(player)), nil, "the realm copy is gone")
			assert(realm.lastNonce() ~= realm.sent[1].nonce, "a new, empty trip")
			eq(next(w.store[tostring(USER)].stash), nil, "nothing is sent twice")
			eq(hub.usable(back), 12, "one copy")
		end,
	},
	{
		name = "transit watchdog: 30 s until the teleport call returns, then 150 s; a retry timer is not replaced",
		run = function(ctx)
			eq(ctx.Transit.WATCHDOG_SECONDS, 30, "before the call returned")
			eq(ctx.Transit.TELEPORT_WATCHDOG_SECONDS, 150, "after it returned")
			assert(
				ctx.Transit.TELEPORT_WATCHDOG_SECONDS + 30 < ctx.Record.TTL_SECONDS,
				"within the record's life"
			)

			-- Accepted: a slow load is not taken back after 30 s.
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			w.advance(149)
			assert(hub.transit.isTravelling(player), "still travelling")
			w.advance(2)
			assert(not hub.transit.isTravelling(player), "taken back after 150 s")

			-- The call never returns: the short watchdog stays.
			w, hub, player = hubWithWood(ctx)
			hub.teleportMode = "hang"
			hub.depart(player)
			w.advance(29)
			assert(hub.transit.isTravelling(player), "still travelling")
			w.advance(2)
			assert(not hub.transit.isTravelling(player), "taken back after 30 s")

			-- The attempt fails during the yield (watchdog or TeleportInitFailed) and the call returns late.
			for _, byEvent in ipairs({ true, false }) do
				local world = newWorld()
				local realm = newRealm(ctx, world)
				local traveller = newPlayer()
				realm.join(traveller)
				arrive(world, realm, traveller, nil)
				realm.teleportMode = "hang"
				local departing = coroutine.create(function()
					realm.transit.depart(traveller, HUB, { persistent = true })
				end)
				assert(coroutine.resume(departing))
				eq(#realm.sent, 1, "first attempt")
				if byEvent then
					realm.transit.teleportFailed(traveller, realm.lastNonce(), "flooded")
				else
					world.advance(30)
				end
				realm.teleportMode = "ok"
				world.advance(1)
				assert(coroutine.resume(departing)) -- send returns without an error
				eq(#realm.sent, 1, "no new attempt yet")
				world.advance(5)
				eq(#realm.sent, 2, "the retry still comes after 5 s")
				world.advance(140)
				eq(#realm.sent, 2, "and has its own long watchdog")
			end
		end,
	},
	{
		name = "transit arrival: pending is published at once and cleared on every outcome",
		run = function(ctx)
			local function start(faults: any, nonceOf: ((string) -> any)?): (any, any, any)
				local w, hub, player = hubWithWood(ctx)
				hub.depart(player)
				local realm = newRealm(ctx, w)
				local traveller = moveTo(hub, realm, player)
				w.faults = faults
				local nonce = hub.lastNonce()
				arrive(w, realm, traveller, if nonceOf then nonceOf(nonce) else nonce)
				eq(realm.events[1], "pending=true", "published first")
				return w, realm, traveller
			end
			local _, realm, traveller = start({})
			eq(realm.pending[traveller], false, "claimed")
			_, realm, traveller = start({}, function()
				return nil
			end)
			eq(realm.pending[traveller], false, "no nonce")
			_, realm, traveller = start({}, function()
				return "guess"
			end)
			eq(realm.pending[traveller], false, "refused")
			local w
			w, realm, traveller = start({ "error", "error", "error", "error" })
			w.advance(5)
			eq(realm.pending[traveller], true, "still trying")
			w.advance(5)
			eq(realm.pending[traveller], false, "store down")
		end,
	},
	{
		name = "transit arrival: a late race is applied before pending ends, and never over a chosen race",
		run = function(ctx)
			local function late(chosen: string?): (any, string)
				local w, hub, player = hubWithWood(ctx)
				hub.depart(player)
				local realm = newRealm(ctx, w)
				realm.noRace = true
				local traveller = moveTo(hub, realm, player)
				w.faults = { "hang" }
				local result = arrive(w, realm, traveller, hub.lastNonce())
				w.advance(5)
				assert(result().status == "pending" and result().race == nil, "the join went on")
				eq(realm.pending[traveller], true, "pending")
				realm.races[traveller] = chosen
				w.unhang()
				eq(realm.pending[traveller], false, "resolved")
				eq(realm.returns.freeze(traveller).Wood, 30, "stash delivered")
				return realm.races[traveller], table.concat(realm.events, ",")
			end
			local race, events = late(nil)
			eq(race, "Elf", "applied")
			eq(events, "pending=true,race=Elf,pending=false", "order")
			race, events = late("Orc")
			eq(race, "Orc", "kept")
			eq(events, "pending=true,pending=false", "not applied")

			-- In time: the caller applies the race, not the protocol.
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local realm = newRealm(ctx, w)
			realm.noRace = true
			local traveller = moveTo(hub, realm, player)
			eq(arrive(w, realm, traveller, hub.lastNonce())().race, "Elf", "returned")
			eq(realm.races[traveller], nil, "not applied twice")
		end,
	},
	{
		name = "transit arrival: an error while arriving never blocks a departure for good",
		run = function(ctx)
			-- Before the claim starts.
			local w = newWorld()
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			realm.idFault = true
			local result = arrive(w, realm, player, "some-nonce")
			eq(result().status, "error", "reported")
			eq(realm.pending[player], false, "not pending")
			realm.idFault = false
			local ok, code = realm.transit.depart(player, HUB, { persistent = true })
			assert(ok, "departs: " .. code)

			-- Inside the claim: the stash is still claimable, so the departure claims it first.
			local w2, hub2, player2 = hubWithWood(ctx)
			hub2.depart(player2)
			local realm2 = newRealm(ctx, w2)
			realm2.noRace = true
			local traveller = moveTo(hub2, realm2, player2)
			local userId = traveller.userId
			traveller.userId = nil
			setmetatable(
				traveller,
				{
					__index = function()
						error("no user id")
					end,
				} :: any
			)
			local result2 = arrive(w2, realm2, traveller, hub2.lastNonce())
			w2.advance(1)
			eq(result2().status, "error", "reported")
			eq(realm2.pending[traveller], false, "not pending")
			setmetatable(traveller, nil :: any)
			traveller.userId = userId
			ok, code = realm2.transit.depart(traveller, HUB, { persistent = true })
			assert(not ok and code == "arriving", "claims first")
			eq(realm2.returns.freeze(traveller).Wood, 30, "nothing lost")
			eq(realm2.races[traveller], "Elf", "the race came with it")
			assert(realm2.transit.depart(traveller, HUB, { persistent = true }), "then departs")
		end,
	},
	{
		name = "transit arrival: a claim that was applied but raised is recognised and delivered once",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			w.faults = { "applied" }
			local result = arrive(w, realm, traveller, hub.lastNonce())
			w.advance(2)
			eq(result().status, "claimed", "recognised by its claimant")
			eq(realm.returns.freeze(traveller).Wood, 30, "delivered once")
		end,
	},
	{
		name = "transit arrival: a slow store does not block the join and still delivers later",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local hubNonce = hub.lastNonce()
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			w.faults = { "hang" }
			local result = arrive(w, realm, traveller, hubNonce)
			w.advance(5)
			eq(result().status, "pending", "the join goes on")
			realm.returns.runEnded(traveller)
			w.advance(5)
			eq(#realm.sent, 0, "no departure before the stash is here")
			w.unhang()
			eq(realm.returns.freeze(traveller).Wood, 30, "late delivery")
			w.advance(5)
			eq(#realm.sent, 1, "now the return starts")
			eq(w.store[tostring(USER)].stash.Wood, 30, "with the stash")
		end,
	},
	{
		name = "transit arrival: a dead store means a normal join, a warning and an untouched record",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			w.allFail = "error"
			local result = arrive(w, realm, traveller, hub.lastNonce())
			w.advance(20)
			eq(result().status, "pending", "bounded wait")
			assert(#realm.notes >= 1 and #realm.warnings >= 1, "told and logged")
			eq(next(realm.returns.freeze(traveller)), nil, "nothing invented")
			assert(w.store[tostring(USER)].claimedBy == nil, "the record is left to expire")
		end,
	},
	{
		name = "transit arrival: the stash waits for the settlement chest; leaving first drops it",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			w.store[tostring(USER)].destinationPlaceId = HUB
			local nonce = hub.lastNonce()
			hub.leave(player)
			local late = newHub(ctx, w, "hub2") -- no holder yet
			local arrived = newPlayer()
			late.present[arrived] = true
			eq(arrive(w, late, arrived, nonce)().status, "claimed", "claimed before the chest exists")
			late.transit.setHolder(late.holder)
			eq(late.usable(arrived), 30, "handed over")
			late.transit.setHolder(late.holder)
			eq(late.usable(arrived), 30, "only once")
			late.leave(arrived)
			late.transit.setHolder(late.holder)
			late.session.join(arrived)
			eq(late.wood(arrived), 0, "nothing after a leave")
		end,
	},
	{
		name = "transit arrival: items this server does not know are reported, the rest arrives",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			w.store[tostring(USER)].stash.FutureItem = 2
			w.store[tostring(USER)].race = "Dragon"
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			local result = arrive(w, realm, traveller, hub.lastNonce())()
			assert(result.status == "claimed" and result.race == nil, "an unknown race is ignored")
			local stash = realm.returns.freeze(traveller)
			assert(stash.Wood == 30 and stash.FutureItem == nil, "known items only")
			assert(#realm.notes == 1 and #realm.warnings == 1, "never silently")
		end,
	},
	{
		name = "transit: no departure before the arrival is resolved, so no unclaimed record is overwritten",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			-- The way home is asked for before the join was even looked at, and while it still loads.
			realm.loading = true
			realm.returns.runEnded(traveller)
			w.advance(20)
			realm.loading = false
			w.advance(20)
			eq(#realm.sent, 0, "nothing sent")
			local ok, code = realm.transit.depart(traveller, HUB, { persistent = true })
			assert(not ok and code == "arriving", "refused by the protocol itself")
			local key = tostring(USER)
			assert(w.store[key].destinationPlaceId == ELVES and w.store[key].stash.Wood == 30, "untouched")
			eq(arrive(w, realm, traveller, hub.lastNonce())().status, "claimed", "still claimable")
			w.advance(5)
			eq(#realm.sent, 1, "now it goes home")
			eq(w.store[key].stash.Wood, 30, "with the stash")
		end,
	},
	{
		name = "transit: after a store outage at the join the way home claims the inbound record first",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			-- The last attempt is applied although it raises: only the same claimant may use it.
			w.faults = { "error", "error", "error", "applied" }
			arrive(w, realm, traveller, hub.lastNonce())
			w.advance(20)
			eq(next(realm.returns.freeze(traveller)), nil, "not delivered yet")
			realm.returns.runEnded(traveller)
			w.advance(10)
			eq(realm.returns.freeze(traveller).Wood, 30, "delivered once")
			eq(#realm.sent, 1, "then sent home")
			eq(w.store[tostring(USER)].stash.Wood, 30, "with the stash")

			-- A store that stays down does not hold the player longer than the record can live.
			local w2, hub2, player2 = hubWithWood(ctx)
			hub2.depart(player2)
			local realm2 = newRealm(ctx, w2)
			local traveller2 = moveTo(hub2, realm2, player2)
			w2.allFail = "error"
			arrive(w2, realm2, traveller2, hub2.lastNonce())
			realm2.returns.runEnded(traveller2)
			w2.advance(400)
			w2.allFail = nil
			w2.advance(60)
			assert(#realm2.sent >= 1, "the way home opens again")
			local told = 0
			for _, note in ipairs(realm2.notes) do
				if string.find(note, "could not be brought along", 1, true) then
					told += 1
				end
			end
			eq(told, 1, "the outage is told once")
		end,
	},
	{
		name = "realm return: a stash that cannot be recorded is told once, kept and not retried",
		run = function(ctx)
			local w = newWorld()
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			arrive(w, realm, player, nil)
			realm.extracted[player] = { NoSuchItem = 1, Wood = 3 }
			realm.returns.runEnded(player)
			w.advance(100)
			eq(#realm.warnings, 1, "one attempt")
			eq(#realm.notes, 2, "announced and refused once")
			assert(string.find(realm.notes[2], "cannot be sent", 1, true), "the player is told")
			assert(w.updates == 0 and #realm.sent == 0, "nothing written or sent")
			eq(realm.returns.freeze(player).Wood, 3, "kept")
			assert(not realm.returns.isReturning(player), "the player may ask again")
			realm.extracted[player] = { Wood = 3 }
			realm.returns.runEnded(player)
			w.advance(10)
			eq(#realm.sent, 1, "a valid stash travels")
		end,
	},
	{
		name = "studio travel: the hub always, a realm only for a player who arrived with a transit nonce",
		run = function(ctx)
			local T = ctx.TravelRules
			assert(T.canTeleport(false, true, nil) and T.canTeleport(false, false, nil), "live servers")
			assert(T.canTeleport(true, true, nil), "Studio hub")
			assert(T.canTeleport(true, false, "nonce"), "Studio realm after an arrival")
			assert(not T.canTeleport(true, false, nil), "Studio realm opened directly")
			assert(not has(T.MESSAGES.studio, "does not work in Studio"), "Studio can travel now")
		end,
	},
	{
		name = "studio travel: the store is probed before the chest is frozen; a failure locks nothing",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.inStudio = true
			local frozen = 0
			local freeze = hub.holder.freeze
			hub.holder.freeze = function(p: any)
				frozen += 1
				return freeze(p)
			end
			w.faults = { "error" }
			local ok, code = hub.depart(player)
			eq(hub.asked, player, "canTeleport gets the player")
			eq(ok, false, "refused")
			eq(code, "studio", "code")
			eq(frozen, 0, "never frozen")
			eq(#hub.sent, 0, "no teleport")
			eq(hub.usable(player), 30, "chest not locked")

			local updates = w.updates
			assert(hub.depart(player), "departs once the store answers")
			eq(w.updates - updates, 2, "one probe, one record")
			assert(w.store[ctx.Transit.PROBE_KEY] == nil, "the probe writes nothing")
			eq(#hub.sent, 1, "one teleport")

			-- Outside Studio there is no probe.
			local w2, live, player2 = hubWithWood(ctx)
			local before = w2.updates
			live.depart(player2)
			eq(w2.updates - before, 1, "only the record")
		end,
	},
	{
		name = "studio travel: two departures during the probe send one teleport",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.inStudio = true
			w.faults = { "hang" }
			hub.depart(player)
			hub.depart(player)
			w.unhang()
			eq(#hub.sent, 1, "one teleport")
		end,
	},
	{
		name = "realm return: leaving cancels it, an import counts once, Studio keeps the stash",
		run = function(ctx)
			local w = newWorld()
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			arrive(w, realm, player, nil)
			realm.returns.import(player, { Wood = 4 }, "a")
			realm.returns.import(player, { Wood = 4 }, "a")
			eq(realm.returns.freeze(player).Wood, 4, "one import per id")
			realm.returns.release(player, false)
			eq(realm.returns.freeze(player).Wood, 4, "a failed departure keeps it")
			realm.studio = true
			realm.returns.runEnded(player)
			eq(realm.asked, player, "asked for this player")
			assert(not realm.returns.isReturning(player), "Studio: the next run may start")
			eq(realm.returns.freeze(player).Wood, 4, "kept in Studio")
			realm.studio = false
			realm.returns.runEnded(player)
			realm.leave(player)
			w.advance(100)
			assert(#realm.sent == 0 and w.updates == 0, "nothing after a leave")
		end,
	},
	{
		name = "realm return: a way back that stays unavailable is told once, and still retried",
		run = function(ctx)
			local w = newWorld()
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			arrive(w, realm, player, nil)
			realm.inStudio = true
			w.faults = { "error", "error", "error", "error" }
			local function told(): number
				local count = 0
				for _, note in ipairs(realm.notes) do
					count += if has(note, "way back to the hub is unavailable") then 1 else 0
				end
				return count
			end
			realm.returns.runEnded(player)
			eq(told(), 0, "not before an attempt")
			w.advance(4)
			eq(told(), 1, "told at the first refusal")
			w.advance(9)
			eq(#w.faults, 0, "it keeps trying")
			eq(told(), 1, "once")
			w.advance(3)
			eq(#realm.sent, 1, "leaves once the store answers")
		end,
	},
	{
		name = "settlement import: may exceed the capacity, then refuses deposits until it fits again",
		run = function(ctx)
			local s = ctx.Settlement
			local catalog = function(id: string): any
				return if id == "Rare"
					then { maxStack = 1 }
					elseif id == "Wood" then { maxStack = 10 }
					else nil
			end
			local base = s.normalize(nil)
			local first = s.import(base, { Rare = 22, Wood = 5 }, "a", catalog)
			assert(first.ok and #base.stash.instances == 0, "input untouched")
			local section = first.section
			assert(#section.stash.instances == 23 and section.stash.overflow == true, "over the capacity")
			assert(s.validate(section) and section.revision == 1, "a valid section")
			local again = s.import(section, { Rare = 22, Wood = 5 }, "a", catalog)
			assert(again.ok and again.replayed and #again.section.stash.instances == 23, "one import per id")
			local rules = { securedItems = { Wood = true } }
			local function deposit(op: string): any
				local request =
					{ opId = op, expectedRevision = section.revision, itemId = "Wood", quantity = 1 }
				return s.deposit({ Wood = 1 }, section, request, catalog, rules)
			end
			eq(deposit("d1").reason, "stash-full", "refused although a Wood stack has room")
			local request = { opId = "w", expectedRevision = section.revision, itemId = "Rare", quantity = 3 }
			section = s.withdraw({}, section, request, catalog).section
			assert(#section.stash.instances == 20 and section.stash.overflow == nil, "fits again")
			assert(deposit("d2").ok, "accepted")

			-- Room never runs out for a valid import, and bad input changes nothing.
			local huge = s.import(base, { Rare = 100000, Wood = 7 }, "b", catalog)
			local total = 0
			for _, instance in ipairs(huge.section.stash.instances) do
				total += instance.quantity
			end
			eq(total, 100007, "nothing is cut off")
			for _, bad in ipairs({ { Rare = -1 }, { Rare = 0.5 }, { Nope = 1 }, "x" } :: { any }) do
				assert(not s.import(base, bad, "c", catalog).ok, "refused")
			end
			local malformed = s.normalize(nil)
			malformed.stash.overflow = "yes"
			assert(not s.validate(malformed), "overflow is true or absent")
		end,
	},
	{
		name = "settlement session: a frozen chest refuses every request; imports wait for the end",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.inv.Wood = 5
			local stash = hub.session.freeze(player)
			eq(stash.Wood, 30, "copy")
			stash.Wood = 1
			for _, kind in ipairs({ "deposit", "withdraw", "upgrade", "refresh" }) do
				eq(hub.request(player, kind, "Wood", 1).code, "travelling", kind)
			end
			local second, code = hub.session.freeze(player)
			assert(second == nil and code == "travelling", "no second snapshot")
			hub.session.import(player, { Wood = 7 }, "x")
			eq(hub.wood(player), 30, "waits")
			hub.session.release(player, true)
			hub.session.release(player, false)
			eq(hub.wood(player), 7, "the travelled content is gone, the import is there")

			-- An import during a running withdrawal is not overwritten by its result.
			hub.onGrant = function()
				local none, busy = hub.session.freeze(player)
				assert(none == nil and busy == "busy", "no snapshot of a running operation")
				hub.session.import(player, { Wood = 10 }, "y")
			end
			assert(hub.request(player, "withdraw", "Wood", 2).ok, "withdraw")
			eq(hub.wood(player), 15, "7 - 2 + 10")
			assert(w.updates == 0, "no store access")
			eq(hub.session.freeze(newPlayer()), nil, "unknown player")
		end,
	},
	{
		name = "settlement session: the hub keeps one of each starter tool and stores every surplus",
		run = function(ctx)
			local _, hub, player = hubWithWood(ctx)
			hub.inv = { WolfPelt = 2 }
			for _, itemId in ipairs(ctx.starterTools) do
				hub.inv[itemId] = 1
			end
			local view = hub.session.view(player)
			assert(view.depositEnabled and #view.depositable == 1, "only the pelt is offered")
			for _, itemId in ipairs(ctx.starterTools) do
				eq(hub.request(player, "deposit", itemId, 1).code, "deposit-not-enabled", itemId)
				hub.inv[itemId] = 3
				for _, entry in ipairs(hub.session.view(player).depositable) do
					if entry.itemId == itemId then
						eq(entry.count, 2, "only the surplus is offered")
					end
				end
				eq(hub.request(player, "deposit", itemId, 3).code, "insufficient-inventory", "not all")
				assert(hub.request(player, "deposit", itemId, 2).ok, "surplus " .. itemId)
				eq(hub.inv[itemId], 1, "one stays")
				eq(hub.request(player, "deposit", itemId, 1).code, "deposit-not-enabled", "the last one")
			end
			assert(hub.request(player, "deposit", "WolfPelt", 2).ok, "pelt")
		end,
	},
	{
		name = "extracted loot: hub to realm and back puts it into the backpack once, stack by stack",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			arrive(w, realm, traveller, hub.lastNonce())
			realm.extracted[traveller] = { Wood = 23, WolfPelt = 2 }
			local stash, _, loot = realm.returns.freeze(traveller)
			eq(stash.Wood, 53, "chest plus loot")
			eq(loot.Wood, 23, "loot alone")
			realm.returns.runEnded(traveller)
			w.advance(10)
			local hub2 = newHub(ctx, w, "hub2")
			hub2.transit.setHolder(hub2.holder)
			local back = moveTo(realm, hub2, traveller)
			arrive(w, hub2, back, realm.lastNonce())
			eq(#hub2.grants, 0, "nothing before the kit is there")
			eq(hub2.wood(back), 53, "all in the chest")
			hub2.lootReady = true
			hub2.session.deliverLoot(back)
			hub2.session.deliverLoot(back)
			local stack = ctx.items.Get("Wood").maxStack
			eq(hub2.inv.Wood, 23, "backpack")
			eq(hub2.inv.WolfPelt, 2, "backpack")
			eq(hub2.wood(back), 30, "the old content stays")
			eq(#hub2.grants, math.ceil(23 / stack) + 1, "one call per stack")
			assert(has(hub2.notes[#hub2.notes], "in your backpack"), "told")
		end,
	},
	{
		name = "extracted loot: exactly once when late, repeated or delayed by a freeze",
		run = function(ctx)
			local _, hub, player = hubWithWood(ctx)
			hub.lootReady = true
			hub.session.import(player, { Wood = 5 }, "late", { Wood = 5 })
			eq(hub.inv.Wood, 5, "a late arrival goes straight on")
			hub.session.import(player, { Wood = 5 }, "late", { Wood = 5 })
			hub.session.deliverLoot(player)
			eq(hub.inv.Wood, 5, "once")
			eq(hub.wood(player), 30, "chest")

			-- Frozen for a departure that fails: moved afterwards. One that succeeds takes it along.
			hub.lootReady = false
			hub.session.import(player, { Wood = 4 }, "a", { Wood = 4 })
			hub.lootReady = true
			local _, code, loot = hub.session.freeze(player)
			assert(code == nil and loot == nil, "a hub departure carries no loot")
			hub.session.deliverLoot(player)
			eq(hub.inv.Wood, 5, "not while frozen")
			hub.session.release(player, false)
			eq(hub.inv.Wood, 9, "after the failed departure")
			hub.lootReady = false
			hub.session.import(player, { Wood = 4 }, "b", { Wood = 4 })
			hub.session.freeze(player)
			hub.session.release(player, true)
			hub.lootReady = true
			hub.session.deliverLoot(player)
			eq(hub.inv.Wood, 9, "it travelled with the chest")
		end,
	},
	{
		name = "extracted loot: what is refused stays in the chest, leaving mid-way duplicates nothing",
		run = function(ctx)
			for _, refusal in ipairs({ "full", "unavailable" }) do
				local _, hub, player = hubWithWood(ctx)
				table.clear(hub.grants) -- the seeding withdrew once
				hub.refuse.Wood = refusal
				hub.lootReady = true
				hub.session.import(player, { Wood = 25, WolfPelt = 1 }, "a", { Wood = 25, WolfPelt = 1 })
				hub.session.deliverLoot(player)
				eq(hub.inv.Wood, nil, refusal .. ": nothing arrived")
				eq(hub.inv.WolfPelt, 1, refusal .. ": the other item arrived")
				eq(hub.wood(player), 55, refusal .. ": kept in the chest")
				eq(#hub.grants, 2, refusal .. ": tried once")
				assert(has(hub.notes[#hub.notes], "rest is in the settlement chest"), "told")
			end

			local _, hub, player = hubWithWood(ctx)
			table.clear(hub.grants)
			hub.lootReady = true
			hub.onGrant = function()
				hub.session.leave(player)
			end
			hub.session.import(player, { Wood = 25 }, "a", { Wood = 25 })
			eq(#hub.grants, 1, "no further call after the leave")
			assert(hub.inv.Wood <= ctx.items.Get("Wood").maxStack, "at most that one stack")
			eq(hub.session.view(player), nil, "the section is gone")
		end,
	},
	{
		name = "extracted loot: what the player took by hand is not moved again",
		run = function(ctx)
			local _, hub, player = hubWithWood(ctx)
			hub.session.import(player, { Wood = 6 }, "a", { Wood = 6 })
			assert(hub.request(player, "withdraw", "Wood", 4).ok, "by hand")
			hub.lootReady = true
			hub.session.deliverLoot(player)
			eq(hub.inv.Wood, 6, "only the rest followed")
			eq(hub.wood(player), 30, "chest")
		end,
	},
	{
		name = "extracted loot: a bad loot field is ignored and the stash still arrives",
		run = function(ctx)
			local lootOf = ctx.Record.lootOf
			local stash = { Wood = 5 }
			eq(lootOf({ Wood = 5 }, stash).Wood, 5, "good")
			for name, bad in pairs({
				text = "Wood",
				empty = {},
				negative = { Wood = -1 },
				fraction = { Wood = 0.5 },
				more = { Wood = 6 },
				foreign = { Stone = 1 },
				key = { [1] = 1 },
			}) do
				eq(lootOf(bad, stash), nil, name)
				local w, hub, player = hubWithWood(ctx)
				hub.depart(player)
				w.store[tostring(USER)].loot = bad
				local realm = newRealm(ctx, w)
				local traveller = moveTo(hub, realm, player)
				eq(arrive(w, realm, traveller, hub.lastNonce())().status, "claimed", name)
				eq(realm.returns.freeze(traveller).Wood, 30, name .. ": stash")
			end
			-- And on the way back into the hub.
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			arrive(w, realm, traveller, hub.lastNonce())
			realm.extracted[traveller] = { Wood = 2 }
			realm.returns.runEnded(traveller)
			w.advance(10)
			w.store[tostring(USER)].loot = { Wood = 1000 }
			local hub2 = newHub(ctx, w, "hub2")
			hub2.lootReady = true
			hub2.transit.setHolder(hub2.holder)
			local back = moveTo(realm, hub2, traveller)
			arrive(w, hub2, back, realm.lastNonce())
			eq(hub2.wood(back), 32, "stash")
			eq(#hub2.grants, 0, "no automatic move")
		end,
	},
	{
		name = "extracted loot wiring: kit flag after the kit is in, and the chest listens for it",
		run = function(ctx)
			local server = ctx.read("src/server/EldoriaServer.server.luau")
			assert(
				has(server, "if starterKitGranted[player.UserId] and inventories[player] then"),
				"only with an inventory"
			)
			local _, calls = string.gsub(server, "publishStarterKit%(player%)", "")
			eq(calls, 3, "definition, kit grant and inventory replace")
			local settlement = ctx.read("src/server/EldoriaSettlement.server.luau")
			assert(has(settlement, 'player:GetAttribute("EldoriaStarterKit") == true'), "kit first")
			assert(has(settlement, "session.deliverLoot(player)"), "listens")
			assert(has(settlement, "return session.import(player, stash, id, loot)"), "loot handed on")
		end,
	},
	{
		name = "travel rules: gate distance and every reason to refuse a departure",
		run = function(ctx)
			local T = ctx.TravelRules
			eq(T.boxDistance(1, 1, 1, 10, 10, 10), 0, "inside")
			eq(T.boxDistance(8, 0, 9, 10, 10, 10), 5, "outside")
			local facts: any = {
				destination = ELVES,
				loaded = true,
				alive = true,
				distance = 3,
				range = 10,
				race = "Elf",
				worn = 0,
				extra = 0,
			}
			eq(T.departureRefusal(facts), nil, "allowed")
			for code, change in
				pairs({
					no_destination = { "destination" },
					not_loaded = { "loaded", false } :: { any },
					dead = { "alive", false } :: { any },
					out_of_range = { "distance", 11 } :: { any },
					no_race = { "race" },
					worn_equipment = { "worn", 1 } :: { any },
					not_empty = { "extra", 1 } :: { any },
				} :: any)
			do
				local bad: any = table.clone(facts)
				bad[change[1]] = change[2]
				eq(T.departureRefusal(bad), code, code)
				assert(T.MESSAGES[code], code .. " has a message")
			end
			local broken: any = table.clone(facts)
			broken.distance = 0 / 0
			eq(T.departureRefusal(broken), "out_of_range", "NaN")
			broken.distance = nil
			eq(T.departureRefusal(broken), "out_of_range", "no character")
		end,
	},
	{
		name = "load gate: settle runs before Ready, only for a loaded player, and a leave applies nothing",
		run = function(ctx)
			local G = ctx.LoadGate
			local function run(read: () -> any, settle: (any, number) -> ()): (string, { string })
				local gate = G.new({ isStudio = false })
				local ticket = gate.begin(USER)
				local log = {}
				local outcome = G.run(gate, USER, ticket, {
					schedule = function() end,
					deadlineSeconds = 6,
					getAsync = read,
					sleep = function() end,
					now = function()
						return 0
					end,
					isPresent = function()
						return true
					end,
					settle = function()
						table.insert(log, "settle")
						settle(gate, ticket)
					end,
					publish = function(state: string)
						table.insert(log, state)
					end,
					apply = function()
						table.insert(log, "apply")
						return { ok = true, fired = { inventory = false, race = false, equipped = 0 } }
					end,
					noSavedData = function() end,
					onFailed = function() end,
				})
				return outcome, log
			end
			local function nothing(): any
				return nil
			end
			local _, log = run(nothing, function() end)
			eq(table.concat(log, ","), "Loading,settle,apply,Ready", "order")
			_, log = run(nothing, function()
				error("transit broke")
			end)
			eq(table.concat(log, ","), "Loading,settle,apply,Ready", "a raise does not block the join")
			_, log = run(function()
				error("read failed")
			end, function() end)
			eq(table.concat(log, ","), "Loading,Failed", "a failed load claims nothing")
			local outcome, left = run(nothing, function(gate, ticket)
				gate.release(USER, ticket)
			end)
			assert(outcome == "cancelled" and table.concat(left, ",") == "Loading,settle", "left meanwhile")

			local sentRace: any = nil
			local saved: any = { Race = "Orc" }
			local deps = {
				label = "p",
				warn = function() end,
				fireRace = function(race: any)
					sentRace = race
				end,
				isValidRace = function()
					return true
				end,
				setHasSavedRace = function() end,
			}
			assert(G.applyLoadedProfile(saved, deps, "Elf").ok, "travelled race wins")
			eq(sentRace, "Elf", "travelled race wins")
			eq(saved.Race, "Orc", "the stored record is not changed")
			assert(G.applyLoadedProfile(nil, deps, "Elf").ok, "also without a record")
			eq(sentRace, "Elf", "also without a record")
			assert(G.applyLoadedProfile(saved, deps).ok, "else the stored race")
			eq(sentRace, "Orc", "else the stored race")
		end,
	},
	{
		name = "transit wiring: MemoryStore only, nonce-only teleport data, gated by role, no restore on leave",
		run = function(ctx)
			local world = ctx.read("src/server/TransitWorld.luau")
			assert(has(world, 'local MAP_NAME = "EldoriaTransit_v1"'), "map name")
			assert(has(world, "options:SetTeleportData({ nonce = nonce })"), "only the nonce travels openly")
			assert(has(world, "Players.PlayerRemoving:Connect(instance.leave)"), "leave only forgets")
			assert(
				has(
					world,
					"return TravelRules.canTeleport(RunService:IsStudio(), isHub, TransitWorld.joinNonce(player))"
				),
				"Studio teleports only from the hub or after an arrival through it"
			)
			for _, path in ipairs({
				"src/server/TransitWorld.luau",
				"src/server/Transit.luau",
				"src/server/TransitRecord.luau",
				"src/server/HubGates.luau",
				"src/server/RealmReturn.luau",
			}) do
				local text = ctx.read(path)
				for _, banned in ipairs({ "DataStoreService", "SetAsync", "BindToClose", "RemoteEvent" }) do
					assert(not has(text, banned), path .. " must not use " .. banned)
				end
			end
			assert(
				has(world, "player:SetAttribute(LoadReadiness.ARRIVAL_PENDING_ATTRIBUTE, pending)"),
				"pending is a player attribute"
			)
			local fireAt = string.find(world, "bridge:Fire(player, race)", 1, true)
			local savedAt = string.find(world, 'player:SetAttribute("HasSavedRace", true)', 1, true)
			assert(fireAt and savedAt and fireAt < savedAt, "a late race goes through the race bridge")
			local saves = ctx.read("src/server/EldoriaPersistence.server.luau")
			assert(
				has(saves, "if placeBoot.transit then require(script.Parent.TransitWorld) else nil"),
				"the sandbox never loads the transit"
			)
			local server = ctx.read("src/server/EldoriaServer.server.luau")
			assert(
				has(server, 'if placeBoot.role == "hub" then\n\trequire(script.Parent.HubGates).start('),
				"gates only in the hub"
			)
			assert(has(server, 'transit = if placeBoot.role == "realm" then'), "return only from a realm")
			local settlement = ctx.read("src/server/EldoriaSettlement.server.luau")
			assert(has(settlement, "if placeBoot.transit then"), "the chest travels only in the hub")
			assert(has(settlement, "depositRule = if placeBoot.openDeposits"), "sandbox deposits unchanged")
			local gates = ctx.read("src/server/HubGates.luau")
			local checkAt = string.find(gates, "TravelRules.departureRefusal(", 1, true)
			local departAt = string.find(gates, "transit.depart(", 1, true)
			assert(checkAt and departAt and checkAt < departAt, "server checks before the departure")
			assert(not has(gates, "Instance.new"), "gates are authored in Studio")
			local expedition = ctx.read("src/server/ExpeditionWorld.luau")
			assert(
				has(expedition, "if returns and returns.isReturning(player) then"),
				"no run while returning"
			)
			assert(has(expedition, "return deps.transit.canTeleport(player)"), "one rule for both directions")
		end,
	},
}

return cases
