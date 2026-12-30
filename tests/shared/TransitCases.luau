--!strict
-- Tests of the stash transit between places (ADR 0024): TransitRecord, Transit, RealmReturn, TravelRules
-- and the travel side of Settlement/SettlementSession. The hub uses the real SettlementSession and the
-- realm the real RealmReturn; the store, teleport, clock and timers are fakes with scripted faults.
-- After every scenario the number of usable copies of the stash is checked.
type Case = { name: string, run: (any) -> () }

local HUB = 139294693100935 -- PlaceConfig.HUB_PLACE_ID; the old hub 88476492267325 also resolves to "hub"
local ELVES = 125591122962083
local USER = 7
local StashPort = require("./StashPortFixture")

local SALT = 1234567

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
	local w: any = { t = 1000, timers = {}, store = {}, faults = {}, updates = 0, hung = {}, ttls = {} }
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
	function w.update(key: string, transform: (any) -> any, ttlSeconds: number): any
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
			w.ttls[key] = ttlSeconds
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
	s.looks = {} -- [player] = chosen look
	s.applied = {} -- every applyLook call
	local ids = 0
	s.transit = ctx.Transit.new({
		store = { update = w.update },
		adopts = function()
			return s.adopts == true
		end,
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
		-- Like task.delay: the callback runs in its own thread and may yield.
		delay = function(seconds: number, fn: () -> ())
			return w.at(seconds, function()
				w.spawn(fn)
			end)
		end,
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
		fitsSlot = function(itemId: string, slot: string)
			local core = ctx.equipmentCore.create({ ringSlots = 2 })
			return (core.canEquip(core.new(), ctx.items.Items, { instanceId = "x", itemId = itemId }, slot))
		end,
		isValidRace = function(race: string)
			return race == "Elf"
		end,
		getRace = function(player: any)
			return s.races[player] or (if s.noRace then nil else "Elf")
		end,
		getLook = function(player: any)
			if s.lookFault then
				error("no look")
			end
			return s.looks[player]
		end,
		applyLook = function(player: any, race: string, look: any)
			s.looks[player] = look
			table.insert(s.applied, { race = race, look = look })
			table.insert(s.events, "look=" .. race)
			if s.applyLookFault then
				error("no bridge")
			end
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

-- The delivery order port: alphabetical unless a test reverses it.
local function harnessOrder(s: any, basket: any): { string }
	local ids = {}
	for id in pairs(basket) do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		if s.reverse then
			return a > b
		end
		return a < b
	end)
	return ids
end

-- Port.equipArrived: one unit of the backpack goes into the slot, or stays where it is.
local function equipFake(s: any, slot: string, id: string)
	assert(s.slots[slot] == nil and (s.inv[id] or 0) >= 1, "only a carried unit into an empty slot")
	if s.refuseEquip then
		return
	end
	s.inv[id] = if s.inv[id] > 1 then s.inv[id] - 1 else nil
	s.slots[slot] = id
end

local function newHub(ctx: any, w: any, serverId: string?): any
	local s = newServer(ctx, w, HUB, serverId or "hub1")
	s.inv = {}
	s.slots = {} -- worn equipment
	s.grants = {} -- every grant call, "3xWood"
	s.refuse = {} -- [itemId] = refusal code
	s.store = ctx.weapons.newStore(SALT, ctx.items.Get, {
		projection = function()
			return table.clone(s.inv)
		end,
		userId = function()
			return USER
		end,
	})
	s.chest = StashPort.new({
		inventory = function()
			return s.inv
		end,
		take = function(player: any, id: string, n: number)
			return s.store.stashRemoval(player, id, function()
				if s.stuck == id then
					return false
				end
				local left = (s.inv[id] or 0) - n
				s.inv[id] = if left > 0 then left else nil
				return true
			end)
		end,
		give = function(player: any, id: string, n: number)
			return s.store.stashGrant(player, id, n, function()
				-- EldoriaServer's grant gate: closed while the player travels.
				if s.transit.isTravelling(player) then
					return false, "unavailable"
				end
				if s.onGrant then
					s.onGrant()
				end
				table.insert(s.grants, n .. "x" .. id)
				if s.refuse[id] then
					return false, s.refuse[id]
				end
				local fits = math.min(n, s.room or n)
				if fits <= 0 then
					return false, "full"
				end
				if s.room then
					s.room -= fits
				end
				s.inv[id] = (s.inv[id] or 0) + fits
				return true, "ok"
			end)
		end,
	})
	s.session = ctx.Session.new(ctx.Settlement, ctx.items.Get, {
		projection = function()
			return table.clone(s.inv)
		end,
		stash = s.chest.port,
		pay = s.chest.pay,
		worn = function()
			return if s.slots then table.clone(s.slots) else nil
		end,
		equipArrived = function(_: any, slot: string, id: string)
			equipFake(s, slot, id)
		end,
		detachWorn = function(player: any)
			s.chest.worn(player, function()
				return if s.slots then table.clone(s.slots) else nil
			end, function()
				s.slots = {}
			end)
		end,
		order = function(basket: any)
			return harnessOrder(s, basket)
		end,
		exportWeapons = function(player: any)
			return s.store.exportStash(player)
		end,
		importWeapons = function(player: any, weapons: any)
			s.store.importStash(player, weapons)
		end,
		clearWeapons = function(player: any)
			s.store.clearStash(player)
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
		hideout = ctx.Hideout,
		plots = ctx.Plots.new({ { id = "plotA", size = 120 } }),
		canPurchase = function()
			return true
		end,
		userId = function()
			return USER
		end,
	})
	s.holder = {
		freeze = s.session.freeze,
		release = s.session.release,
		import = function(player: any, stash: any, id: string, extras: any)
			s.session.join(player)
			return s.session.import(player, stash, id, extras)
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
		s.chest.forget(player)
		s.store.releasePlayer(player) -- as EldoriaServer does on PlayerRemoving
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

local function newRealm(ctx: any, w: any, serverId: string?): any
	local s = newServer(ctx, w, ELVES, serverId or "realm1")
	s.extracted = {}
	s.packs = {} -- the key of every call that packs worn gear
	s.inv = {}
	s.slots = {}
	s.lootReady = true
	s.store = ctx.weapons.newStore(SALT + 1, ctx.items.Get, {
		projection = function()
			return table.clone(s.inv)
		end,
		userId = function()
			return USER
		end,
	})
	s.returns = ctx.RealmReturn.new({
		extracted = function(player: any)
			return if s.expedition then s.expedition:totals(player) else s.extracted[player] or {}
		end,
		worn = function()
			return if s.slots then table.clone(s.slots) else nil
		end,
		equipArrived = function(_: any, slot: string, id: string)
			equipFake(s, slot, id)
		end,
		equipped = function(player: any)
			return if s.expedition then s.expedition:equipped(player) else {}
		end,
		mode = function()
			return s.mode or "normal"
		end,
		packWorn = function(key: string, payload: any)
			table.insert(s.packs, key)
			if s.packFault then
				error("pack exploded")
			end
			return if s.expedition then s.expedition.grantor(key, payload) else "rejected"
		end,
		dropExtracted = function(player: any)
			s.extracted[player] = nil
			if s.expedition then
				s.expedition:dropOwner(player)
			end
		end,
		projection = function()
			return table.clone(s.inv)
		end,
		grant = function(player: any, id: string, n: number)
			s.store.stashGrant(player, id, n, function()
				local fits = math.min(n, s.room or n)
				if s.room then
					s.room -= fits
				end
				s.inv[id] = if (s.inv[id] or 0) + fits > 0 then (s.inv[id] or 0) + fits else nil
			end)
		end,
		order = function(basket: any)
			return harnessOrder(s, basket)
		end,
		-- needsRun: as ExpeditionWorld wires it (the kit and a run).
		lootReady = function(player: any)
			if s.needsRun then
				return s.lootReady and s.run ~= nil and s.run.controller:info(player) ~= nil
			end
			return s.lootReady
		end,
		importWeapons = function(player: any, weapons: any)
			s.store.importStash(player, weapons)
		end,
		exportWeapons = function(player: any)
			return s.store.exportStash(player)
		end,
		clearWeapons = function(player: any)
			s.store.clearStash(player)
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
		tell = function(_player: any, text: any)
			table.insert(s.notes, if type(text) == "table" then ctx.Loc.resolve(text, "en-us") else text)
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
		s.store.releasePlayer(player)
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

local BLADE = "DaggerBanditBoot"

-- The hub of hubWithWood with two daggers in the backpack.
local function gearHub(ctx: any): (any, any, any)
	local w, hub, player = hubWithWood(ctx)
	hub.lootReady = true
	hub.inv[BLADE] = 2
	hub.store.align(player)
	return w, hub, player
end

local function looksOf(records: { any }): string
	local out = {}
	for _, record in ipairs(records) do
		table.insert(out, record.rarity .. "/" .. record.damageRoll .. "/" .. record.condition.durability)
	end
	table.sort(out)
	return table.concat(out, " ")
end

-- Usable daggers of one server: backpack plus chest or travelling stash.
local function units(server: any, player: any): number
	local stashed = 0
	if server.session then
		for _, entry in ipairs(server.session.view(player).stash) do
			if entry.itemId == BLADE then
				stashed = entry.count
			end
		end
	else
		stashed = server.returns.freeze(player)[BLADE] or 0
	end
	return (server.inv[BLADE] or 0) + stashed
end

local function go(ctx: any, w: any, hub: any, player: any, prepare: ((any) -> ())?): (any, any)
	hub.depart(player)
	local realm = newRealm(ctx, w)
	if prepare then
		prepare(realm)
	end
	local traveller = moveTo(hub, realm, player)
	arrive(w, realm, traveller, hub.lastNonce())
	return realm, traveller
end

local function home(ctx: any, w: any, realm: any, traveller: any): (any, any)
	local hub = newHub(ctx, w, "hub2")
	hub.lootReady = true
	hub.transit.setHolder(hub.holder)
	local back = moveTo(realm, hub, traveller)
	arrive(w, hub, back, realm.lastNonce())
	hub.session.deliverLoot(back)
	return hub, back
end

-- The real RunController and ExpeditionStash of a realm, wired as ExpeditionWorld does it.
local function expeditionRun(ctx: any, w: any, realm: any, player: any): any
	local run: any = { alive = true }
	realm.expedition = ctx.ExpeditionStash.new({
		held = function()
			return table.clone(realm.inv)
		end,
		remove = function(owner: any, id: string, n: number)
			return realm.store.stashRemoval(owner, id, function()
				local left = (realm.inv[id] or 0) - n
				realm.inv[id] = if left > 0 then left else nil
				return true
			end)
		end,
		-- As Port.addBasket behind the grant gate: closed while the player returns.
		restore = function(owner: any, id: string, n: number)
			if realm.returns.isReturning(owner) then
				return false
			end
			realm.inv[id] = (realm.inv[id] or 0) + n
			return true
		end,
		spill = function() end,
		warn = function() end,
		worn = function()
			return table.clone(realm.slots)
		end,
		detachWorn = function()
			if realm.detach then
				realm.detach()
			else
				realm.slots = {}
			end
		end,
		equipArrived = function(_: any, slot: string, id: string)
			equipFake(realm, slot, id)
		end,
	})
	local ids = 0
	local config = table.clone(ctx.ExpeditionConfig)
	config.ENABLED = true
	config.CARRY_GEAR = true
	-- The carried units are lost: the death drain or the discard of an abort.
	local function lose()
		realm.inv = {}
		realm.store.align(player)
	end
	function run.die()
		run.alive = false
		run.bag = table.clone(realm.inv)
		lose()
		run.controller:markDead(player)
	end
	-- The next character: no way home has begun, so RealmEntry starts a run.
	function run.respawn()
		assert(not realm.returns.isReturning(player), "a death alone returns nobody")
		run.alive = true
		w.advance(2) -- the request cooldown of the controller
		assert(run.controller:start(player).ok, "the next run")
	end
	-- Takes the whole bag; the grant gate is closed on the way home.
	function run.collect()
		assert(not realm.returns.isReturning(player), "grants are open")
		for id, n in pairs(run.bag) do
			realm.inv[id] = (realm.inv[id] or 0) + n
		end
		run.bag = {}
	end
	-- "Return to hub" without a run, as ExpeditionWorld.goHome.
	local trips = 0
	function run.goHome()
		assert(run.controller:info(player) == nil, "no run")
		trips += 1
		realm.returns.runEnded(player, "idle-" .. trips)
	end
	run.controller = ctx.RunController.new({
		ExpeditionRun = ctx.ExpeditionRun,
		stash = realm.expedition,
		config = config,
		deathDrop = ctx.deathDrop,
		now = function()
			return w.t
		end,
		delay = w.at,
		newId = function()
			ids += 1
			return string.format("00000000-0000-4000-8000-%012d", ids)
		end,
		ports = {
			projection = function()
				return table.clone(realm.inv)
			end,
			isLoaded = function()
				return true
			end,
			isAlive = function()
				return run.alive
			end,
			wornCount = function()
				return 0
			end,
			wornItems = function()
				return table.clone(realm.slots)
			end,
			inRange = function()
				return true
			end,
			kill = function()
				run.die()
			end,
			notify = function(who: any, kind: string, data: any)
				local timedOut = kind == "dead" and data.timedOut
				if kind == "extracted" or kind == "aborted" or timedOut then
					realm.returns.runEnded(who, if kind == "extracted" then nil else data.runId)
				end
				if kind == "aborted" then
					lose()
				end
			end,
		},
	})
	return run
end

-- A hub that claims by the user id, with one player who joined without a nonce.
local function adoptingHub(ctx: any, w: any, serverId: string?, adopts: boolean?): (any, any)
	local hub = newHub(ctx, w, serverId or "hub9")
	hub.adopts = adopts ~= false
	hub.transit.setHolder(hub.holder)
	local player = newPlayer()
	hub.join(player)
	arrive(w, hub, player, nil)
	return hub, player
end

-- transit.recover in its own thread; ok and code are nil while it runs.
local function recover(w: any, realm: any, stash: any, player: any?): any
	local answer: any = {}
	w.spawn(function()
		answer.ok, answer.code = realm.transit.recover(player or newPlayer(), stash, nil, HUB)
	end)
	return answer
end

-- Fails when a content of 12 Wood is claimable under two keys after any store call. Before the first server.
local function watchCopies(w: any)
	local update = w.update
	local function check()
		local copies = 0
		for _, record in pairs(w.store) do
			if record.claimedBy == nil and record.stash and record.stash.Wood == 12 then
				copies += 1
			end
		end
		assert(copies <= 1, "the content is claimable under two keys")
	end
	w.update = function(key: string, transform: any, ttl: number): any
		local ok, value = pcall(update, key, transform, ttl)
		check()
		if not ok then
			error(value, 0)
		end
		return value
	end
end

local TRIP_KEY, RECOVERY_KEY = tostring(USER), "recovery:" .. USER

local function claimable(w: any, key: string): boolean
	return w.store[key] ~= nil and w.store[key].claimedBy == nil
end

-- A realm whose player ended a run with 12 Wood; `faults` meet the write of the way back and what follows.
local function returning(ctx: any, faults: { any }): (any, any, any)
	local w = newWorld()
	watchCopies(w)
	local realm = newRealm(ctx, w)
	local player = newPlayer()
	realm.join(player)
	arrive(w, realm, player, nil)
	realm.looks[player] = { Hair = "braid" }
	realm.extracted[player] = { Wood = 12 }
	w.faults = faults
	realm.returns.runEnded(player)
	for _ = 1, 20 do -- until the first write was tried
		if realm.transit.isTravelling(player) then
			break
		end
		w.advance(0.5)
	end
	assert(realm.transit.isTravelling(player), "on the way back")
	return w, realm, player
end

-- An unclaimed record for the realm, as a hub left it.
local function inbound(w: any): string
	w.store[TRIP_KEY] = {
		v = 1,
		userId = USER,
		nonce = "inbound",
		destinationPlaceId = ELVES,
		issuedAt = w.t,
		race = "Elf",
		look = { Hair = "braid" },
		stash = { Wood = 12 },
	}
	return "inbound"
end

-- RealmLeave of a realm as ExpeditionWorld wires it. realm.recovers counts the recover calls.
local function leaving(ctx: any, w: any, realm: any, run: any?): any
	realm.recovers = 0
	local transit = realm.transit
	local packs = 0
	return ctx.RealmLeave.new({
		arrivalUnresolved = transit.arrivalUnresolved,
		isTravelling = transit.isTravelling,
		leave = transit.leave,
		recoveriesPending = transit.recoveriesPending,
		recover = function(player: any, stash: any, extras: any)
			realm.recovers += 1
			transit.recover(player, stash, extras, HUB)
		end,
		canTravel = transit.canTeleport,
		isReturning = realm.returns.isReturning,
		packWorn = function(player: any)
			if realm.packRaise then
				error("no pack")
			end
			local info = run and run.controller:info(player)
			packs += 1
			realm.returns.packWorn(player, if info then info.runId else "leave-" .. packs)
		end,
		freeze = function(player: any): (any, any, any)
			if realm.freezeRaise then
				error("no freeze")
			end
			return realm.returns.freeze(player)
		end,
		spawn = w.spawn,
		now = function()
			return w.t
		end,
		sleep = w.sleep,
		warn = function(text: string)
			table.insert(realm.warnings, text)
		end,
	})
end

-- A realm in a run: 30 Wood in the chest, a dagger worn, one more dagger and 5 Stone carried.
local function inRun(ctx: any): (any, any, any, any, any)
	local w, hub, player = gearHub(ctx)
	hub.slots = { weapon1 = BLADE }
	hub.inv[BLADE] = 1
	local realm, traveller = go(ctx, w, hub, player)
	local run = expeditionRun(ctx, w, realm, traveller)
	assert(run.controller:start(traveller).ok, "start")
	eq(realm.slots.weapon1, BLADE, "worn in the realm")
	realm.inv.Stone = 5
	-- As Port.detachWorn: the record of the worn dagger goes to the stash with it.
	realm.detach = function()
		realm.slots = {}
		realm.inv[BLADE] = (realm.inv[BLADE] or 0) + 1
		realm.store.stashRemoval(traveller, BLADE, function()
			realm.inv[BLADE] = if realm.inv[BLADE] > 1 then realm.inv[BLADE] - 1 else nil
		end)
	end
	return w, realm, traveller, run, leaving(ctx, w, realm, run)
end

-- The next join of a hub: the chest and the gear that came through the recovery key.
local function rejoin(ctx: any, w: any): (any, any)
	local hub, back = adoptingHub(ctx, w)
	hub.lootReady = true
	w.advance(100)
	hub.session.deliverLoot(back)
	return hub, back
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

			-- Studio loads a realm for 2 to 3 minutes: it gets longer, still within the record's life.
			eq(ctx.Transit.STUDIO_TELEPORT_WATCHDOG_SECONDS, 240, "in Studio")
			assert(
				ctx.Transit.STUDIO_TELEPORT_WATCHDOG_SECONDS + 30 < ctx.Record.TTL_SECONDS,
				"Studio: within the record's life"
			)
			w, hub, player = hubWithWood(ctx)
			hub.inStudio = true
			hub.depart(player)
			w.advance(239)
			assert(hub.transit.isTravelling(player), "still loading in Studio")
			w.advance(2)
			assert(not hub.transit.isTravelling(player), "taken back after 240 s")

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
			local studio = ctx.Loc.CATALOG[T.MESSAGES.studio.key]
			assert(studio ~= nil, "the Studio message is in the catalog")
			assert(not has(studio.en, "does not work in Studio"), "Studio can travel now")
			assert(not has(studio.de, "funktioniert nicht im Studio"), "Studio can travel now (de)")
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
			eq(stash.Wood, 35, "copy, with the backpack packed into the chest")
			stash.Wood = 1
			for _, kind in ipairs({ "deposit", "withdraw", "upgrade", "refresh" }) do
				eq(hub.request(player, kind, "Wood", 1).code, "travelling", kind)
			end
			local second, code = hub.session.freeze(player)
			assert(second == nil and code == "travelling", "no second snapshot")
			hub.session.import(player, { Wood = 7 }, "x")
			eq(hub.wood(player), 35, "waits")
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
			local stash, _, extras = realm.returns.freeze(traveller)
			eq(stash.Wood, 53, "chest plus loot")
			eq(extras.loot.Wood, 23, "loot alone")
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
			hub.session.import(player, { Wood = 5 }, "late", { loot = { Wood = 5 } })
			eq(hub.inv.Wood, 5, "a late arrival goes straight on")
			hub.session.import(player, { Wood = 5 }, "late", { loot = { Wood = 5 } })
			hub.session.deliverLoot(player)
			eq(hub.inv.Wood, 5, "once")
			eq(hub.wood(player), 30, "chest")

			-- Frozen for a departure that fails: moved afterwards. One that succeeds takes it along.
			hub.lootReady = false
			hub.session.import(player, { Wood = 4 }, "a", { loot = { Wood = 4 } })
			hub.lootReady = true
			local _, code, extras = hub.session.freeze(player)
			assert(code == nil and extras.loot == nil, "a hub departure carries no loot")
			eq(extras.loadout.Wood, 5, "the backpack goes along as loadout")
			hub.session.deliverLoot(player)
			eq(hub.inv.Wood, nil, "packed: not back while frozen")
			hub.session.release(player, false)
			eq(hub.inv.Wood, 9, "after the failed departure")
			hub.lootReady = false
			hub.session.import(player, { Wood = 4 }, "b", { loot = { Wood = 4 } })
			hub.session.freeze(player)
			hub.session.release(player, true)
			hub.lootReady = true
			hub.session.deliverLoot(player)
			eq(hub.inv.Wood, nil, "it travelled with the chest, the packed backpack too")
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
				hub.session.import(
					player,
					{ Wood = 25, WolfPelt = 1 },
					"a",
					{ loot = { Wood = 25, WolfPelt = 1 } }
				)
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
			hub.session.import(player, { Wood = 25 }, "a", { loot = { Wood = 25 } })
			eq(#hub.grants, 1, "no further call after the leave")
			assert(hub.inv.Wood <= ctx.items.Get("Wood").maxStack, "at most that one stack")
			eq(hub.session.view(player), nil, "the section is gone")
		end,
	},
	{
		name = "extracted loot: what the player took by hand is not moved again",
		run = function(ctx)
			local _, hub, player = hubWithWood(ctx)
			hub.session.import(player, { Wood = 6 }, "a", { loot = { Wood = 6 } })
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
			assert(
				has(settlement, "local stored = session.import(player, stash, id, extras)"),
				"loot handed on"
			)
			assert(has(settlement, "return stored"), "the import answer is passed on")
		end,
	},
	{
		name = "gear: hub to realm and back keeps rarity, roll and wear exactly once, for every run outcome",
		run = function(ctx)
			for _, outcome in ipairs({ "extract", "death", "abort", "timeout" }) do
				local w, hub, player = gearHub(ctx)
				local sent = looksOf(hub.store.recordsFor(player, BLADE))
				local realm, traveller = go(ctx, w, hub, player)
				eq(realm.inv[BLADE], 2, outcome .. ": loadout in the backpack")
				eq(units(realm, traveller), 2, outcome .. ": nothing exists twice")
				eq(#realm.store.stashFor(traveller, BLADE), 0, outcome .. ": records left the stash")
				eq(looksOf(realm.store.recordsFor(traveller, BLADE)), sent, outcome .. ": same weapons")
				local run = expeditionRun(ctx, w, realm, traveller)
				assert(run.controller:start(traveller).ok, outcome .. ": a run starts with gear")
				realm.store.swing(traveller, BLADE)
				realm.store.wearHit({ attacker = traveller, weapon = BLADE, source = "melee", damage = 5 })
				local worn = looksOf(realm.store.recordsFor(traveller, BLADE))
				assert(worn ~= sent, "worn")
				if outcome == "extract" then
					w.advance(2)
					assert(run.controller:requestExtract(traveller).ok, "extract")
					w.advance(10)
				elseif outcome == "death" then
					run.die()
					run.goHome()
				elseif outcome == "abort" then
					w.advance(2)
					assert(run.controller:requestAbort(traveller).ok, "abort")
					w.advance(10)
				else
					w.advance(ctx.ExpeditionConfig.RUN_TIMEOUT_SECONDS + 1)
				end
				w.advance(10)
				local hub2, back = home(ctx, w, realm, traveller)
				local kept = if outcome == "extract" then 2 else 0
				eq(hub2.inv[BLADE] or 0, kept, outcome .. ": backpack")
				eq(units(hub2, back), kept, outcome .. ": no second copy")
				eq(#hub2.store.recordsFor(back, BLADE), kept, outcome .. ": records")
				eq(#hub2.store.stashFor(back, BLADE), 0, outcome .. ": none left in the chest")
				if outcome == "extract" then
					eq(looksOf(hub2.store.recordsFor(back, BLADE)), worn, "wear and both rolls survive")
				end
				eq(hub2.wood(back), 30, outcome .. ": the chest is unchanged")
			end
		end,
	},
	{
		name = "gear: a failed departure returns the backpack with the same records; a stuck item refuses it",
		run = function(ctx)
			local w, hub, player = gearHub(ctx)
			local before = hub.store.recordsFor(player, BLADE)
			hub.teleportMode = "throw"
			hub.depart(player)
			w.advance(1)
			eq(hub.inv[BLADE], 2, "back in the backpack")
			eq(units(hub, player), 2, "once")
			local after = hub.store.recordsFor(player, BLADE)
			assert(after[1] == before[1] and after[2] == before[2], "the very same records")
			eq(#hub.store.stashFor(player, BLADE), 0, "stash records")
			eq(hub.wood(player), 30, "chest")

			local _, stuck, other = gearHub(ctx)
			stuck.inv.WolfPelt = 1
			stuck.stuck = "WolfPelt"
			local ok, code = stuck.depart(other)
			assert(not ok and code == "not_removed", "refused: " .. tostring(code))
			eq(#stuck.sent, 0, "nothing sent")
			eq(stuck.inv[BLADE], 2, "what was packed came back")
			eq(stuck.inv.WolfPelt, 1, "the stuck one never left")
			eq(units(stuck, other), 2, "once")
		end,
	},
	{
		name = "gear: a full backpack, a late arrival, a repeated claim and a leave duplicate nothing",
		run = function(ctx)
			-- Full backpack: the rest stays in the travelling stash and comes home into the chest.
			local w, hub, player = gearHub(ctx)
			local realm, traveller = go(ctx, w, hub, player, function(server)
				server.room = 1
			end)
			eq(realm.inv[BLADE], 1, "one fits")
			eq(#realm.store.stashFor(traveller, BLADE), 1, "one waits")
			realm.room = nil
			realm.returns.deliver(traveller)
			eq(realm.inv[BLADE], 1, "tried once")
			local stash = realm.returns.freeze(traveller)
			eq(stash[BLADE], 1, "travelling")
			realm.inv = {} -- the carried one is lost
			realm.store.align(traveller)
			realm.returns.runEnded(traveller)
			w.advance(10)
			local hub2, back = home(ctx, w, realm, traveller)
			eq(hub2.inv[BLADE], nil, "not extracted: not in the backpack")
			eq(units(hub2, back), 1, "in the chest")
			eq(#hub2.store.stashFor(back, BLADE), 1, "with its record")

			-- Late: the store answers after the join wait; delivery follows, a second claim or import does nothing.
			w, hub, player = gearHub(ctx)
			hub.depart(player)
			local nonce = hub.lastNonce()
			realm = newRealm(ctx, w)
			traveller = moveTo(hub, realm, player)
			w.faults = { "hang" }
			arrive(w, realm, traveller, nonce)
			w.advance(10)
			eq(realm.inv[BLADE], nil, "not there yet")
			w.unhang()
			eq(realm.inv[BLADE], 2, "delivered late")
			arrive(w, realm, traveller, nonce)
			realm.returns.import(traveller, { [BLADE] = 2 }, nonce, { loadout = { [BLADE] = 2 } })
			eq(realm.inv[BLADE], 2, "once")
			eq(units(realm, traveller), 2, "once")

			-- Not before the kit; a player who leaves before it takes nothing along anywhere.
			w, hub, player = gearHub(ctx)
			realm, traveller = go(ctx, w, hub, player, function(server)
				server.lootReady = false
			end)
			eq(realm.inv[BLADE], nil, "never before the join default")
			realm.leave(traveller)
			realm.lootReady = true
			realm.returns.deliver(traveller)
			eq(realm.inv[BLADE], nil, "gone with the player")

			-- A run that already ended keeps the loadout in the travelling stash.
			w, hub, player = gearHub(ctx)
			realm, traveller = go(ctx, w, hub, player, function(server)
				server.lootReady = false
			end)
			realm.returns.runEnded(traveller)
			realm.lootReady = true
			realm.returns.deliver(traveller)
			eq(realm.inv[BLADE], nil, "not handed out on the way home")
			w.advance(10)
			hub2, back = home(ctx, w, realm, traveller)
			eq(units(hub2, back), 2, "both in the chest")

			-- Leaving the hub during a departure restores nothing.
			w, hub, player = gearHub(ctx)
			hub.teleportMode = "hang"
			hub.depart(player)
			hub.leave(player)
			w.advance(1000)
			eq(#hub.grants, 1, "only the seeding grant")
		end,
	},
	{
		name = "gear: an import id counts once even after the ledger forgot it (33 loot stacks)",
		run = function(ctx)
			local _, hub, player = hubWithWood(ctx)
			hub.lootReady = true
			hub.session.import(player, { [BLADE] = 33 }, "same", { loot = { [BLADE] = 33 } })
			eq(hub.inv[BLADE], 33, "delivered one by one")
			hub.session.import(player, { [BLADE] = 33 }, "same", { loot = { [BLADE] = 33 } })
			eq(hub.inv[BLADE], 33, "not again")
			local view = hub.session.view(player)
			eq(#view.stash, 1, "only the wood is in the chest")
		end,
	},
	{
		name = "gear: the transit record carries a bounded copy of the three weapon fields only",
		run = function(ctx)
			local good: any = { rarity = "Rare", damageRoll = 20, durability = 3, uid = "x" }
			local junk: any = { good, "junk", { rarity = 1 }, good, good }
			local copy = ctx.Record.weaponsOf({ [BLADE] = junk, Stone = { good } }, { [BLADE] = 2, Wood = 1 })
			eq(#copy[BLADE], 2, "at most one per unit")
			eq(copy[BLADE][1].uid, nil, "three fields")
			eq(copy.Stone, nil, "only items of the stash")
			eq(ctx.Record.weaponsOf("x", {}), nil, "never fatal")
			local many = {}
			for i = 1, 300 do
				many[i] = good
			end
			eq(#ctx.Record.weaponsOf({ [BLADE] = many }, { [BLADE] = 300 })[BLADE], 128, "total cap")
		end,
	},
	{
		name = "gear: loadout and arrived loot are handed out in the order of the inventory",
		run = function(ctx)
			local w, hub, player = gearHub(ctx)
			hub.inv.Herb = 1
			local realm = go(ctx, w, hub, player, function(server)
				server.reverse = true
				server.room = 1
			end)
			eq(realm.inv.Herb, 1, "the first of the order gets the only room")
			eq(realm.inv[BLADE], nil, "the rest waits")

			w, hub, player = hubWithWood(ctx)
			hub.lootReady = true
			hub.reverse = true
			table.clear(hub.grants)
			hub.session.import(player, { Herb = 1, Stone = 1 }, "loot", { loot = { Herb = 1, Stone = 1 } })
			eq(table.concat(hub.grants, " "), "1xStone 1xHerb", "the port's order")
		end,
	},
	{
		name = "gear: without a run nothing is handed out; gear and records come home unchanged",
		run = function(ctx)
			local w, hub, player = gearHub(ctx)
			local sent = looksOf(hub.store.recordsFor(player, BLADE))
			local realm, traveller = go(ctx, w, hub, player, function(server)
				server.needsRun = true -- no spawn or a refused start: never a run
			end)
			realm.returns.deliver(traveller)
			eq(realm.inv[BLADE], nil, "not in the backpack")
			realm.returns.runEnded(traveller) -- "Return to hub"
			w.advance(10)
			local hub2, back = home(ctx, w, realm, traveller)
			eq(units(hub2, back), 2, "nothing lost")
			eq(looksOf(hub2.store.stashFor(back, BLADE)), sent, "same weapons")

			-- With a run the same arrival is handed out right after the start.
			w, hub, player = gearHub(ctx)
			realm, traveller = go(ctx, w, hub, player, function(server)
				server.needsRun = true
			end)
			realm.run = expeditionRun(ctx, w, realm, traveller)
			assert(realm.run.controller:start(traveller).ok, "start")
			realm.returns.deliver(traveller)
			eq(realm.inv[BLADE], 2, "after the start")
		end,
	},
	{
		name = "gear: a failed departure returns the gear although grants are closed while travelling",
		run = function(ctx)
			local w, hub, player = gearHub(ctx)
			hub.teleportMode = "hang"
			hub.depart(player)
			assert(hub.transit.isTravelling(player), "travelling")
			eq(hub.inv[BLADE], nil, "packed")
			w.advance(ctx.Transit.TELEPORT_WATCHDOG_SECONDS + 60)
			assert(not hub.transit.isTravelling(player), "the trip is cleared before release")
			eq(hub.inv[BLADE], 2, "back in the backpack")
		end,
	},
	{
		name = "gear fuzz: 60 players x 4 seeded trips conserve every weapon and its record",
		run = function(ctx)
			local state = 20261222
			-- Park-Miller: deterministic and local, the global math.random is not touched.
			local function roll(n: number): number
				state = (state * 48271) % 2147483647
				return state % n + 1
			end
			local IDS = { BLADE, "SwordElfShort", "HammerOrcMaul" }
			local model: any -- "item rarity/roll/durability" -> units that must exist
			local step = ""

			local function look(record: any): string
				return record.itemId .. " " .. looksOf({ record })
			end
			local function count(key: string, n: number)
				local left = (model[key] or 0) + n
				model[key] = if left ~= 0 then left else nil
			end
			-- Records == units for the backpack and for the chest, and the looks are exactly the model.
			local function check(server: any, player: any, what: string)
				local at = step .. " " .. what
				local chest: { [string]: number } = {}
				if server.session then
					for _, entry in ipairs(server.session.view(player).stash) do
						chest[entry.itemId] = entry.count
					end
				else
					chest = server.returns.freeze(player)
				end
				local seen: { [string]: number } = {}
				for _, id in ipairs(IDS) do
					local held = server.store.recordsFor(player, id)
					local stashed = server.store.stashFor(player, id)
					eq(#held, server.inv[id] or 0, at .. ": backpack records of " .. id)
					eq(#stashed, chest[id] or 0, at .. ": chest records of " .. id)
					for _, list in ipairs({ held, stashed }) do
						for _, record in ipairs(list) do
							seen[look(record)] = (seen[look(record)] or 0) + 1
						end
					end
				end
				for key, n in pairs(seen) do
					eq(n, model[key], at .. ": units of " .. key)
				end
				for key, n in pairs(model) do
					eq(seen[key], n, at .. ": lost or changed " .. key)
				end
			end

			-- A world source adds one weapon: the only way the number of units may grow.
			local function find(server: any, player: any)
				local id = IDS[roll(#IDS)]
				local before = {}
				for _, record in ipairs(server.store.recordsFor(player, id)) do
					before[record] = true
				end
				server.store.found(player, function()
					server.inv[id] = (server.inv[id] or 0) + 1
				end)
				for _, record in ipairs(server.store.recordsFor(player, id)) do
					if not before[record] then
						count(look(record), 1)
					end
				end
				check(server, player, "find " .. id)
			end

			local function wear(server: any, player: any)
				local id = IDS[roll(#IDS)]
				local record = server.store.swing(player, id)
				if record == nil then
					return
				end
				count(look(record), -1)
				for _ = 1, roll(40) do
					server.store.wearHit({ attacker = player, weapon = id, source = "melee", damage = 5 })
				end
				count(look(record), 1)
				check(server, player, "wear " .. id)
			end

			-- Hub only: deposit or withdraw by hand (a refusal must not change anything either).
			local function hand(hub: any, player: any)
				local id = IDS[roll(#IDS)]
				local kind = if roll(2) == 1 then "deposit" else "withdraw"
				local have = hub.inv[id] or 0
				if kind == "withdraw" then
					have = 0
					for _, entry in ipairs(hub.session.view(player).stash) do
						if entry.itemId == id then
							have = entry.count
						end
					end
				end
				if have > 0 then
					hub.request(player, kind, id, roll(math.min(have, 3)))
					check(hub, player, kind .. " " .. id)
				end
			end

			-- The arrived record once more, as a repeated claim would bring it.
			local function watchImports(server: any): () -> ()
				local inner, last = server.holder, nil
				server.transit.setHolder({
					freeze = inner.freeze,
					release = inner.release,
					import = function(...)
						last = table.pack(...)
						return inner.import(...)
					end,
				})
				return function()
					if last then
						inner.import(table.unpack(last, 1, last.n))
					end
				end
			end

			local function arriveMaybeLate(w: any, server: any, player: any, nonce: string)
				local late = roll(5) == 1
				if late then
					w.faults = { "hang" }
				end
				arrive(w, server, player, nonce)
				if late then
					w.advance(10)
					w.unhang()
				end
			end

			for number = 1, 60 do
				model = {}
				local w, hub, player = hubWithWood(ctx)
				hub.lootReady = true
				for _ = 1, 1 + roll(3) do
					step = "player " .. number .. " start"
					find(hub, player)
				end
				for trip = 1, 4 do
					step = "player " .. number .. " trip " .. trip
					local tag = number .. "-" .. trip
					-- In the hub.
					for _ = 1, roll(4) do
						local action = roll(6)
						if action == 1 then
							find(hub, player)
						elseif action == 2 then
							wear(hub, player)
						else
							hand(hub, player)
						end
					end
					w.advance(60)
					if roll(4) == 1 then
						hub.teleportMode = "throw"
						hub.room = if roll(2) == 1 then roll(3) - 1 else nil
						hub.depart(player)
						w.advance(60)
						hub.room = nil
						hub.teleportMode = "ok"
						hub.session.deliverLoot(player)
						check(hub, player, "failed departure")
						w.advance(60)
					end
					local carried = 0
					for _, id in ipairs(IDS) do
						carried += hub.inv[id] or 0
					end
					assert(hub.depart(player), step .. ": departs")
					assert(#hub.sent > 0, step .. ": teleported")

					-- In the realm.
					local realm = newRealm(ctx, w, "realm-" .. tag)
					realm.needsRun = true
					realm.reverse = roll(2) == 1
					realm.room = if roll(3) == 1 then roll(4) - 1 else nil
					local replay = watchImports(realm)
					local traveller
					if roll(6) == 1 then
						-- Claimed by the realm while the hub still holds the player: the hub must let go of all.
						traveller = newPlayer()
						realm.join(traveller)
						arrive(w, realm, traveller, hub.lastNonce())
						hub.transit.teleportFailed(player, nil, "late")
						w.advance(10)
						for _, id in ipairs(IDS) do
							eq(#hub.store.recordsFor(player, id), 0, step .. ": left in the hub backpack")
							eq(#hub.store.stashFor(player, id), 0, step .. ": left in the hub chest")
						end
						eq(#hub.session.view(player).stash, 0, step .. ": the hub chest is empty")
						hub.leave(player)
					else
						traveller = moveTo(hub, realm, player)
						arriveMaybeLate(w, realm, traveller, hub.lastNonce())
					end
					check(realm, traveller, "arrival")
					local run: any = nil
					if roll(8) ~= 1 then
						run = expeditionRun(ctx, w, realm, traveller)
						realm.run = run
						assert(run.controller:start(traveller).ok, step .. ": start")
						realm.returns.deliver(traveller) -- as the wiring does after the start
						check(realm, traveller, "start")
						if realm.room == nil then
							local arrivedHere = 0
							for _, id in ipairs(IDS) do
								arrivedHere += realm.inv[id] or 0
							end
							eq(arrivedHere, carried, step .. ": the whole loadout")
						end
					end
					replay()
					realm.returns.deliver(traveller)
					check(realm, traveller, "replayed import")
					if run then
						for _ = 1, roll(4) do
							if roll(2) == 1 then
								find(realm, traveller)
							else
								wear(realm, traveller)
							end
						end
						w.advance(2)
						local ending = roll(3)
						local extracting = 0
						for _, id in ipairs(IDS) do
							extracting += realm.inv[id] or 0
						end
						if ending == 1 and extracting > 0 then
							assert(run.controller:requestExtract(traveller).ok, step .. ": extract")
							w.advance(8)
							check(realm, traveller, "extraction")
						else
							-- Death or abort: exactly what is carried is lost.
							for _, id in ipairs(IDS) do
								for _, record in ipairs(realm.store.recordsFor(traveller, id)) do
									count(look(record), -1)
								end
							end
							if ending == 2 then
								run.die()
								run.goHome()
							else
								assert(run.controller:requestAbort(traveller).ok, step .. ": abort")
								w.advance(12)
							end
							check(realm, traveller, "death or abort")
						end
					else
						realm.returns.runEnded(traveller) -- "Return to hub" without a run
					end

					-- Back home.
					w.advance(10)
					eq(#realm.sent, 1, step .. ": on the way home")
					local nextHub = newHub(ctx, w, "hub-" .. tag)
					nextHub.lootReady = roll(5) ~= 1
					nextHub.reverse = roll(2) == 1
					nextHub.room = if roll(3) == 1 then roll(4) - 1 else nil
					local again = watchImports(nextHub)
					local back = moveTo(realm, nextHub, traveller)
					arriveMaybeLate(w, nextHub, back, realm.lastNonce())
					check(nextHub, back, "home")
					again()
					nextHub.lootReady = true
					nextHub.session.deliverLoot(back)
					nextHub.room = nil
					check(nextHub, back, "home again")
					hub, player = nextHub, back
				end
			end
		end,
	},
	{
		name = "gear: a realm stash that already travelled leaves no weapon record behind",
		run = function(ctx)
			local w, hub, player = gearHub(ctx)
			local realm, traveller = go(ctx, w, hub, player, function(server)
				server.room = 0 -- everything stays in the travelling stash
			end)
			eq(#realm.store.stashFor(traveller, BLADE), 2, "records in the stash")
			realm.returns.release(traveller, true) -- claimed elsewhere, the player stays
			eq(#realm.store.stashFor(traveller, BLADE), 0, "no record left")
			eq(units(realm, traveller), 0, "no unit left")
		end,
	},
	{
		name = "worn: equipment travels hub to realm to hub and is worn on each arrival, whatever ended the run",
		run = function(ctx)
			local outfit =
				{ head = "LeatherCap", offhand = "WoodenShield", ring1 = "CopperRing", ring2 = "CopperRing" }
			for _, outcome in ipairs({ "extract", "death", "timeout", "abort" }) do
				for _, extra in ipairs({ 0, 3 }) do -- 0 = nothing but the worn pieces
					local name = outcome .. " with " .. extra .. " more items"
					local w, hub, player = hubWithWood(ctx)
					hub.slots = table.clone(outfit)
					hub.inv.CopperRing = if extra > 0 then extra else nil
					assert(hub.depart(player), name .. ": the gate accepts worn equipment")
					assert(next(hub.slots) == nil and next(hub.inv) == nil, name .. ": nothing stays behind")
					local record = w.store[tostring(USER)]
					eq(record.loadout.CopperRing, 2 + extra, name .. ": ordinary units")
					local realm = newRealm(ctx, w)
					local traveller = moveTo(hub, realm, player)
					arrive(w, realm, traveller, hub.lastNonce())
					for slot, id in pairs(outfit) do
						eq(realm.slots[slot], id, name .. ": worn in the realm: " .. slot)
					end
					eq(realm.inv.CopperRing or 0, extra, name .. ": the rest is carried")
					eq(realm.inv.LeatherCap, nil, name .. ": not twice")
					eq(realm.returns.freeze(traveller).CopperRing, nil, name .. ": out of the stash")

					local run = expeditionRun(ctx, w, realm, traveller)
					assert(run.controller:start(traveller).ok, name .. ": start")
					w.advance(2)
					if outcome == "extract" then
						assert(run.controller:requestExtract(traveller).ok, name)
					elseif outcome == "death" then
						run.die()
						run.goHome()
					elseif outcome == "timeout" then
						w.advance(ctx.ExpeditionConfig.RUN_TIMEOUT_SECONDS)
						assert(run.alive == false, name .. ": killed by the run clock")
					else
						assert(run.controller:requestAbort(traveller).ok, name)
					end
					w.advance(20)
					local hub2, back = home(ctx, w, realm, traveller)
					local kept = outcome == "extract" -- the backpack
					for slot, id in pairs(outfit) do
						eq(hub2.slots[slot], id, name .. ": back home: " .. slot)
					end
					eq(#realm.packs, if outcome == "extract" then 0 else 1, name)
					eq(hub2.inv.CopperRing or 0, if kept then extra else 0, name .. ": backpack")
					eq(hub2.inv.LeatherCap, nil, name .. ": no second cap")
					eq(#hub2.session.view(back).stash, 1, name .. ": only the wood is in the chest")
					eq(hub2.wood(back), 30, name .. ": the chest is unchanged")
				end
			end
		end,
	},
	{
		name = "worn death: the gear is in the stash once, never in the bag, and a failed return keeps it",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.slots = { head = "LeatherCap", weapon1 = BLADE }
			hub.inv.LeatherCap = 1
			local realm, traveller = go(ctx, w, hub, player)
			local run = expeditionRun(ctx, w, realm, traveller)
			assert(run.controller:start(traveller).ok, "start")
			w.advance(2)
			realm.teleportMode = "throw"
			run.die()
			eq(run.bag.LeatherCap, 1, "the carried cap is in the bag")
			eq(run.bag[BLADE], nil, "the weapon in hand is not")
			eq(#realm.packs, 0, "a death packs nothing")
			assert(realm.slots.head == "LeatherCap" and realm.slots.weapon1 == BLADE, "still worn")
			run.goHome()
			assert(next(realm.slots) == nil and next(realm.inv) == nil, "packed at once")
			assert(not ctx.ExpeditionRun.isValidRunId(realm.packs[1]), "the key is no run id")
			run.controller:markDead(traveller) -- a second death report
			realm.returns.runEnded(traveller, "again")
			w.advance(30)
			eq(#realm.sent, 0, "no teleport yet")
			local stash, _, extras = realm.returns.freeze(traveller)
			assert(stash.LeatherCap == 1 and stash[BLADE] == 1, "kept for the retry")
			assert(extras.loot.LeatherCap == 1 and extras.equipped.weapon1 == BLADE, "named once")
			realm.teleportMode = "ok"
			w.advance(40)
			eq(#realm.packs, 1, "packed once")
			local hub2, back = home(ctx, w, realm, traveller)
			assert(hub2.slots.head == "LeatherCap" and hub2.slots.weapon1 == BLADE, "worn at home")
			assert(hub2.inv.LeatherCap == nil and hub2.inv[BLADE] == nil, "no second unit")
			eq(#hub2.session.view(back).stash, 1, "only the wood is in the chest")
		end,
	},
	{
		name = "worn death: a slot that is taken in the hub puts the piece into the backpack",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.slots = { head = "LeatherCap", weapon1 = BLADE }
			local realm, traveller = go(ctx, w, hub, player)
			local run = expeditionRun(ctx, w, realm, traveller)
			assert(run.controller:start(traveller).ok, "start")
			run.die()
			run.goHome()
			w.advance(20)
			local hub2 = newHub(ctx, w, "hub2")
			hub2.lootReady = true
			hub2.slots = { weapon1 = "OldSword" }
			hub2.transit.setHolder(hub2.holder)
			local back = moveTo(realm, hub2, traveller)
			arrive(w, hub2, back, realm.lastNonce())
			hub2.session.deliverLoot(back)
			eq(hub2.slots.weapon1, "OldSword", "the starter stays")
			eq(hub2.inv[BLADE], 1, "in the backpack")
			eq(hub2.slots.head, "LeatherCap", "the free slot is used")
		end,
	},
	{
		name = "worn: hardcore, a realm without markers or without a way back and a naked player pack nothing",
		run = function(ctx)
			for _, case in ipairs({ "hardcore", "hardcore abort", "no markers", "studio", "naked" }) do
				local w, hub, player = hubWithWood(ctx)
				local realm, traveller = go(ctx, w, hub, player)
				local run = expeditionRun(ctx, w, realm, traveller)
				-- In hardcore the drain leaves only starter tools on.
				realm.slots = if case == "naked" then {} else { weapon1 = "OldSword" }
				assert(run.controller:start(traveller).ok, case .. ": start")
				w.advance(2)
				if case == "hardcore" or case == "hardcore abort" then
					realm.mode = "hardcore"
				elseif case == "studio" then
					realm.studio = true
				end
				if case == "hardcore abort" then
					assert(run.controller:requestAbort(traveller).ok, case)
					w.advance(12)
				elseif case == "no markers" then
					realm.returns.runEnded(traveller) -- no stash there, so ExpeditionWorld passes no id
				else
					run.die()
					run.goHome()
				end
				eq(#realm.packs, 0, case .. ": not packed")
				eq(realm.slots.weapon1, if case == "naked" then nil else "OldSword", case .. ": still on")
				eq(realm.returns.freeze(traveller).OldSword, nil, case .. ": not in the stash")
				eq(realm.returns.isReturning(traveller), case ~= "studio", case .. ": the return")
				for _, note in ipairs(realm.notes) do
					assert(not has(note, "could not be packed"), case .. ": no false alarm")
				end
			end
		end,
	},
	{
		name = "worn: a rejected or raising pack tells the player, moves nothing and still returns (no run, timeout, abort)",
		run = function(ctx)
			for _, name in ipairs({ "raise", "stuck", "partial", "unknown", "mode" }) do
				for _, ending in ipairs({ "home", "timeout", "abort" }) do
					local fault = name
					local label = fault .. " " .. ending
					local w, hub, player = hubWithWood(ctx)
					hub.slots = { head = "LeatherCap", feet = "TravelBoots" }
					local realm, traveller = go(ctx, w, hub, player)
					local run = expeditionRun(ctx, w, realm, traveller)
					assert(run.controller:start(traveller).ok, label .. ": start")
					local slots = realm.slots
					if fault == "raise" then
						realm.packFault = true
					elseif fault == "stuck" then
						realm.detach = function() end
					elseif fault == "partial" then
						realm.detach = function()
							realm.slots.head = nil
						end
					elseif fault == "mode" then
						realm.mode = "typo"
					end
					if fault == "unknown" then
						realm.slots = nil
					end
					if ending == "home" then
						run.die()
						run.goHome()
					elseif ending == "timeout" then
						w.advance(ctx.ExpeditionConfig.RUN_TIMEOUT_SECONDS)
					else
						w.advance(2)
						assert(run.controller:requestAbort(traveller).ok, label)
						w.advance(ctx.ExpeditionConfig.ABORT_CHANNEL_SECONDS)
					end
					if fault == "unknown" then
						realm.slots = slots
					end
					assert(
						realm.slots.head == "LeatherCap" and realm.slots.feet == "TravelBoots",
						label .. ": on"
					)
					eq(realm.inv.LeatherCap, nil, label .. ": no second unit")
					eq(realm.expedition:count(), 0, label .. ": nothing in the stash")
					local told = 0
					for _, note in ipairs(realm.notes) do
						told += if has(note, "could not be packed") then 1 else 0
					end
					eq(told, if fault == "mode" then 0 else 1, label .. ": told")
					w.advance(10)
					eq(#realm.sent, 1, label .. ": on the way home")
				end
			end
		end,
	},
	{
		name = "death: the player stays, fetches the bag in the next run, and worn gear comes home exactly once",
		run = function(ctx)
			local outfit = { head = "LeatherCap", weapon1 = BLADE }
			for _, outcome in ipairs({ "extract", "abort", "home", "second death", "timeout" }) do
				for _, fetched in ipairs({ true, false }) do
					local name = outcome .. (if fetched then " with the bag" else " without the bag")
					local w, hub, player = hubWithWood(ctx)
					hub.slots = table.clone(outfit)
					hub.inv.Herb = 2
					local realm, traveller = go(ctx, w, hub, player)
					local run = expeditionRun(ctx, w, realm, traveller)
					assert(run.controller:start(traveller).ok, name .. ": start")
					local first = run.controller:info(traveller).runId
					w.advance(2)
					run.die()
					w.advance(30)
					eq(#realm.sent, 0, name .. ": nobody travels")
					eq(#realm.packs, 0, name .. ": nothing is packed")
					eq(run.bag.Herb, 2, name .. ": the carried items are in the bag")
					for slot, id in pairs(outfit) do
						eq(realm.slots[slot], id, name .. ": still worn: " .. slot)
					end

					if outcome ~= "home" then
						run.respawn()
						assert(run.controller:info(traveller).runId ~= first, name .. ": another run")
					end
					realm.returns.deliver(traveller) -- as the wiring does after the start
					eq(realm.inv.Herb, nil, name .. ": the loadout is not handed out twice")
					if fetched then
						run.collect()
						eq(realm.inv.Herb, 2, name .. ": fetched")
					end
					w.advance(2)
					if outcome == "extract" then
						assert(run.controller:requestExtract(traveller).ok, name)
					elseif outcome == "abort" then
						assert(run.controller:requestAbort(traveller).ok, name)
					elseif outcome == "timeout" then
						w.advance(ctx.ExpeditionConfig.RUN_TIMEOUT_SECONDS)
					else
						if outcome == "second death" then
							run.die()
							eq(run.bag.Herb, if fetched then 2 else nil, name .. ": in the second bag")
						end
						run.goHome()
					end
					w.advance(20)
					eq(#realm.sent, 1, name .. ": one way home")
					eq(#realm.packs, if outcome == "extract" then 0 else 1, name .. ": packed")
					local hub2, back = home(ctx, w, realm, traveller)
					for slot, id in pairs(outfit) do
						eq(hub2.slots[slot], id, name .. ": worn at home: " .. slot)
						eq(hub2.inv[id], nil, name .. ": no second unit: " .. id)
					end
					local herbs = if outcome == "extract" and fetched then 2 else nil
					eq(hub2.inv.Herb, herbs, name .. ": only an extraction brings the bag home")
					eq(#hub2.session.view(back).stash, 1, name .. ": only the wood is in the chest")
					eq(hub2.wood(back), 30, name .. ": the chest is unchanged")
				end
			end
		end,
	},
	{
		name = "worn: ring and amulet worn plus a spare of each round trip; no unit gained or lost",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.slots = { ring1 = "CopperRing", neck = "WardAmulet" }
			hub.inv.CopperRing = 1
			hub.inv.WardAmulet = 1
			local function owned(server: any, id: string): number
				local n = server.inv[id] or 0
				for _, worn in pairs(server.slots) do
					if worn == id then
						n += 1
					end
				end
				return n
			end
			local realm, traveller = go(ctx, w, hub, player)
			for _, id in { "CopperRing", "WardAmulet" } do
				eq(owned(realm, id), 2, "realm: " .. id)
			end
			assert(
				realm.slots.ring1 == "CopperRing" and realm.slots.neck == "WardAmulet",
				"worn in the realm"
			)
			local run = expeditionRun(ctx, w, realm, traveller)
			assert(run.controller:start(traveller).ok, "start")
			w.advance(2)
			assert(run.controller:requestExtract(traveller).ok, "extract")
			w.advance(20)
			local hub2, back = home(ctx, w, realm, traveller)
			assert(hub2.slots.ring1 == "CopperRing" and hub2.slots.neck == "WardAmulet", "worn at home")
			for _, id in { "CopperRing", "WardAmulet" } do
				eq(owned(hub2, id), 2, "home: " .. id)
				eq(hub2.inv[id], 1, "spare in the grid: " .. id)
			end
			eq(#hub2.session.view(back).stash, 1, "only the wood is in the chest")
		end,
	},
	{
		name = "worn: an equal item in the chest stays there on every arrival",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			assert(hub.session.import(player, { LeatherCap = 1 }, "chest cap"), "seed")
			hub.lootReady = true
			hub.slots = { head = "LeatherCap" }
			local function inChest(server: any, who: any): number
				for _, entry in ipairs(server.session.view(who).stash) do
					if entry.itemId == "LeatherCap" then
						return entry.count
					end
				end
				return 0
			end
			hub.teleportMode = "throw"
			hub.depart(player)
			w.advance(10)
			assert(hub.slots.head == "LeatherCap" and hub.inv.LeatherCap == nil, "failed departure")
			eq(inChest(hub, player), 1, "failed departure: chest")
			hub.teleportMode = "ok"
			local realm, traveller = go(ctx, w, hub, player)
			assert(realm.slots.head == "LeatherCap" and realm.inv.LeatherCap == nil, "realm")
			eq(realm.returns.freeze(traveller).LeatherCap, 1, "realm: stash")
			local run = expeditionRun(ctx, w, realm, traveller)
			assert(run.controller:start(traveller).ok, "start")
			w.advance(2)
			assert(run.controller:requestExtract(traveller).ok, "extract")
			w.advance(20)
			local hub2, back = home(ctx, w, realm, traveller)
			assert(hub2.slots.head == "LeatherCap" and hub2.inv.LeatherCap == nil, "home")
			eq(inChest(hub2, back), 1, "home: chest")
		end,
	},
	{
		name = "worn: every failed departure puts the equipment on again, a retried one takes it along once",
		run = function(ctx)
			for _, fault in ipairs({ "store", "teleport", "late" }) do
				local w, hub, player = hubWithWood(ctx)
				hub.lootReady = true
				hub.slots = { head = "LeatherCap" }
				if fault == "store" then
					w.faults = { "error" }
				elseif fault == "teleport" then
					hub.teleportMode = "throw"
				end
				hub.depart(player)
				if fault == "late" then
					eq(hub.slots.head, nil, "off while the teleport is open")
				end
				w.advance(ctx.Transit.TELEPORT_WATCHDOG_SECONDS + 10)
				eq(hub.slots.head, "LeatherCap", fault .. ": worn again")
				eq(hub.inv.LeatherCap, nil, fault .. ": once")
				eq(#hub.session.view(player).stash, 1, fault .. ": not in the chest")
				hub.teleportMode = "ok"
				local realm, traveller = go(ctx, w, hub, player)
				eq(realm.slots.head, "LeatherCap", fault .. ": second try")
				eq(realm.returns.freeze(traveller).LeatherCap, nil, fault .. ": once")
			end
		end,
	},
	{
		name = "worn: a failed return is retried with the hint; a stash claimed elsewhere drops it",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.slots = { head = "LeatherCap" }
			local realm, traveller = go(ctx, w, hub, player)
			local run = expeditionRun(ctx, w, realm, traveller)
			assert(run.controller:start(traveller).ok, "start")
			w.advance(2)
			assert(run.controller:requestExtract(traveller).ok, "extract")
			realm.teleportMode = "throw"
			w.advance(12)
			eq(#realm.sent, 0, "the teleport failed")
			realm.teleportMode = "ok"
			w.advance(40)
			local hub2 = home(ctx, w, realm, traveller)
			eq(hub2.slots.head, "LeatherCap", "worn in the hub")

			-- Claimed elsewhere while the player stays: the realm keeps neither the units nor the hint.
			realm.returns.release(traveller, true)
			local stash, _, extras = realm.returns.freeze(traveller)
			assert(next(stash) == nil and extras.loot == nil and extras.equipped == nil, "nothing left")
		end,
	},
	{
		name = "worn: a missing or bad hint only means backpack and never creates an item",
		run = function(ctx)
			local R = ctx.Record
			local function fits(id: string, slot: string): boolean
				local core = ctx.equipmentCore
				return (core.canEquip(core.new(), ctx.items.Items, { instanceId = "x", itemId = id }, slot))
			end
			local carried = { LeatherCap = 1, CopperRing = 1, Wood = 5 }
			eq(R.equippedOf({ head = "LeatherCap" }, carried, fits).head, "LeatherCap", "good")
			eq(R.equippedOf({ head = "LeatherCap" }, carried, nil), nil, "no rule, no hint")
			eq(R.equippedOf({ head = "LeatherCap" }, nil, fits), nil, "nothing carried")
			local both = R.equippedOf({ ring1 = "CopperRing", ring2 = "CopperRing" }, carried, function()
				return true
			end)
			assert(both.ring1 == "CopperRing" and both.ring2 == nil, "counted over all slots")
			local crowd = {}
			for i = 1, R.MAX_EQUIPPED + 1 do
				crowd["s" .. i] = "LeatherCap"
			end
			for name, bad in
				pairs({
					text = "head",
					number = { head = 1 },
					key = { [1] = "LeatherCap" },
					slot = { tail = "LeatherCap" },
					misfit = { chest = "LeatherCap" },
					notArmor = { head = "Wood" },
					absent = { head = "IronHelm" },
					unknown = { head = "NoSuchItem" },
					crowd = crowd,
					none = false,
				} :: { [string]: any })
			do
				eq(R.equippedOf(bad, carried, fits), nil, name)
				local w, hub, player = hubWithWood(ctx)
				hub.slots = { head = "LeatherCap" }
				hub.depart(player)
				w.store[tostring(USER)].equipped = if bad == false then nil else bad
				local realm = newRealm(ctx, w)
				local traveller = moveTo(hub, realm, player)
				eq(
					arrive(w, realm, traveller, hub.lastNonce())().status,
					"claimed",
					name .. ": the stash arrives"
				)
				eq(next(realm.slots), nil, name .. ": nothing is worn")
				assert(realm.inv.LeatherCap == 1 and realm.inv.IronHelm == nil, name .. ": backpack")
			end
		end,
	},
	{
		name = "worn: without room the piece stays in the travelling stash, a refused equip in the backpack",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.slots = { head = "LeatherCap", feet = "TravelBoots" }
			local realm, traveller = go(ctx, w, hub, player, function(server)
				server.room = 0
			end)
			assert(next(realm.slots) == nil and next(realm.inv) == nil, "no room")
			eq(realm.returns.freeze(traveller).LeatherCap, 1, "kept")
			assert(has(realm.notes[#realm.notes], "Not all of your gear fits"), "told")

			w, hub, player = hubWithWood(ctx)
			hub.slots = { head = "LeatherCap", feet = "TravelBoots" }
			realm, traveller = go(ctx, w, hub, player, function(server)
				server.refuseEquip = true
			end)
			assert(realm.inv.LeatherCap == 1 and realm.inv.TravelBoots == 1, "backpack")
			eq(realm.returns.freeze(traveller).LeatherCap, nil, "once")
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
			}
			eq(T.departureRefusal(facts), nil, "allowed")
			for code, change in
				pairs({
					no_destination = { "destination" },
					not_loaded = { "loaded", false } :: { any },
					dead = { "alive", false } :: { any },
					out_of_range = { "distance", 11 } :: { any },
					no_race = { "race" },
				} :: any)
			do
				local bad: any = table.clone(facts)
				bad[change[1]] = change[2]
				eq(T.departureRefusal(bad), code, code)
				local message = T.MESSAGES[code]
				assert(
					message ~= nil and ctx.Loc.CATALOG[message.key] ~= nil,
					code .. " has a catalog message"
				)
				local en = ctx.Loc.format(message.key, message.args, "en-us")
				local de = ctx.Loc.format(message.key, message.args, "de-de")
				assert(
					en ~= nil and en ~= "" and de ~= nil and de ~= "" and de ~= en,
					code .. " in two languages"
				)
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
	{
		name = "transit stage: hub -> realm -> hub keeps the hideout stage in both records, also after death",
		run = function(ctx)
			for _, dead in ipairs({ false, true }) do
				local w, hub, player = hubWithWood(ctx)
				w.advance(1)
				hub.inv = { Wood = 6, Stone = 3 }
				local buy = hub.session.handle(player, {
					kind = "purchase",
					opId = "buy-1",
					expectedRevision = 0,
					toStage = "campfire",
				})
				assert(buy.ok, "purchase: " .. tostring(buy.code))
				hub.depart(player)
				eq(w.store[tostring(USER)].stage, "campfire", "first record")
				local realm = newRealm(ctx, w)
				local traveller = moveTo(hub, realm, player)
				eq(arrive(w, realm, traveller, hub.lastNonce())().status, "claimed", "realm arrival")
				local _, _, extras = realm.returns.freeze(traveller)
				eq(extras.stage, "campfire", "the realm holds the stage")
				realm.extracted[traveller] = { Wood = 5 }
				realm.returns.runEnded(traveller, if dead then "run-dead" else nil)
				w.advance(5)
				eq(w.store[tostring(USER)].stage, "campfire", "second record")
				local back = moveTo(realm, hub, traveller)
				eq(arrive(w, hub, back, realm.lastNonce())().status, "claimed", "hub arrival")
				local view = hub.session.view(back)
				eq(view.hideout.stage, "campfire", "stage after the round trip")
				eq(view.capacity, 150, "grid capacity after the round trip")
				eq(hub.usable(back), 35, "items kept")
			end
		end,
	},
	{
		name = "transit workbench: hub -> realm -> hub keeps level, stage, chest and gold, also into a new hub server",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.inv = { Wood = 16, Stone = 8, BanditCoin = 25 }
			assert(hub.request(player, "upgrade", "Wood", 1).ok, "level 2")
			assert(hub.request(player, "deposit", "BanditCoin", 15).ok, "gold in the chest")
			w.advance(1)
			local buy = hub.session.handle(
				player,
				{ kind = "purchase", opId = "buy-1", expectedRevision = 0, toStage = "campfire" }
			)
			assert(buy.ok, "purchase: " .. tostring(buy.code))
			eq(hub.inv.BanditCoin, 7, "gold in the backpack")
			hub.depart(player)
			local record = w.store[tostring(USER)]
			eq(record.workbench, 2, "first record")
			eq(record.stash.BanditCoin, 22, "all gold is in the record")
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			eq(arrive(w, realm, traveller, hub.lastNonce())().status, "claimed", "realm arrival")
			eq(realm.inv.BanditCoin, 7, "carried gold is in the realm backpack")
			local _, _, extras = realm.returns.freeze(traveller)
			eq(extras.workbench, 2, "the realm holds the level")
			realm.extracted[traveller] = { BanditCoin = 9 }
			realm.returns.runEnded(traveller)
			w.advance(5)
			eq(w.store[tostring(USER)].workbench, 2, "second record")
			local hub2 = newHub(ctx, w, "hub2") -- another server: nothing is remembered there
			hub2.transit.setHolder(hub2.holder)
			local back = moveTo(realm, hub2, traveller)
			eq(hub2.session.workbenchLevel(back), 1, "before the arrival")
			eq(arrive(w, hub2, back, realm.lastNonce())().status, "claimed", "hub arrival")
			local view = hub2.session.view(back)
			eq(view.workbenchLevel, 2, "level after the round trip")
			eq(view.hideout.stage, "campfire", "stage after the round trip")
			local chest: { [string]: number } = {}
			for _, entry in ipairs(view.stash) do
				chest[entry.itemId] = entry.count
			end
			eq(chest.Wood, 30, "chest content")
			eq(chest.BanditCoin, 24, "15 from the chest plus 9 extracted")
		end,
	},
	{
		name = "transit workbench: out of bounds is dropped, never the stash; taken records and releases keep the level",
		run = function(ctx)
			local fields: any =
				{ userId = USER, nonce = "n1", destinationPlaceId = 5, issuedAt = 1, stash = { Wood = 4 } }
			local function known(): boolean
				return true
			end
			for _, level in ipairs({ 1, 0, -1, 4, 2.5, 0 / 0, math.huge, "2", {} } :: { any }) do
				eq(ctx.Record.workbenchOf(level), nil, "bad level")
				fields.workbench = level
				local record = ctx.Record.build(fields, known)
				assert(record ~= nil and record.workbench == nil and record.stash.Wood == 4, "items kept")
			end
			fields.workbench = nil
			local old = ctx.Record.build(fields, known)
			assert(old ~= nil and old.workbench == nil, "no field")
			eq(
				ctx.Record.refusal(old, { userId = USER, placeId = 5, nonce = "n1", now = 2 }),
				nil,
				"a record without the field loads"
			)
			fields.workbench = 3
			eq((ctx.Record.build(fields, known) :: any).workbench, 3, "highest level")

			local w = newWorld()
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			arrive(w, realm, player, nil)
			for i, level in ipairs({ 2, 3, 2, 4, "3" } :: { any }) do
				realm.returns.import(player, {}, "seed" .. i, { workbench = level })
			end
			realm.extracted[player] = { Wood = 12 }
			realm.returns.runEnded(player)
			w.advance(5)
			eq(w.store[tostring(USER)].workbench, 3, "the highest valid one")
			local hub = newHub(ctx, w)
			hub.transit.setHolder(hub.holder)
			local back = newPlayer()
			hub.join(back)
			eq(arrive(w, hub, back, realm.lastNonce())().status, "claimed", "claimed")
			w.advance(200) -- the realm still sees the player and retries without the stash
			eq(next(w.store[tostring(USER)].stash), nil, "nothing is sent twice")
			eq(w.store[tostring(USER)].workbench, 3, "but the level is")
			realm.returns.leave(player)
			local _, _, after = realm.returns.freeze(player)
			eq(after.workbench, nil, "leave cleared it")
			local world = ctx.read("src/server/ExpeditionWorld.luau")
			assert(has(world, "workbench = extras.workbench"), "a realm without anchors keeps it too")
		end,
	},
	{
		name = "transit stage: invalid values are dropped without losing items; old records still load",
		run = function(ctx)
			eq(ctx.Record.stageOf("tent"), "tent", "known")
			eq(ctx.Record.stageOf("none"), nil, "none is no stage")
			eq(ctx.Record.stageOf("castle"), nil, "unknown")
			eq(ctx.Record.stageOf(3), nil, "type")
			local fields = {
				userId = USER,
				nonce = "n1",
				destinationPlaceId = 5,
				issuedAt = 1,
				stash = { Wood = 4 },
			}
			local old = ctx.Record.build(fields, function()
				return true
			end)
			assert(old ~= nil and old.stage == nil and old.stash.Wood == 4, "no field")
			assert(
				ctx.Record.refusal(old, { userId = USER, placeId = 5, nonce = "n1", now = 2 }) == nil,
				"loads"
			)
			fields.stage = "castle"
			local bad = ctx.Record.build(fields, function()
				return true
			end)
			assert(bad ~= nil and bad.stage == nil and bad.stash.Wood == 4, "dropped, items kept")
			-- A record from a newer server with an unknown stage still claims; the items arrive.
			local w, hub, player = hubWithWood(ctx)
			hub.depart(player)
			w.store[tostring(USER)].stage = "castle"
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			eq(arrive(w, realm, traveller, hub.lastNonce())().status, "claimed", "claimed")
			local stash, _, extras = realm.returns.freeze(traveller)
			eq(stash.Wood, 30, "items kept")
			eq(extras.stage, nil, "stage dropped")
		end,
	},
	{
		name = "transit stage: a record already taken keeps the stage; the realm clears it only on leave",
		run = function(ctx)
			local w = newWorld()
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			arrive(w, realm, player, nil)
			realm.returns.import(player, {}, "seed", { stage = "tent" })
			realm.extracted[player] = { Wood = 12 }
			realm.returns.runEnded(player)
			w.advance(5)
			eq(w.store[tostring(USER)].stage, "tent", "in the record")
			local hub = newHub(ctx, w)
			hub.transit.setHolder(hub.holder)
			local back = newPlayer()
			hub.join(back)
			eq(arrive(w, hub, back, realm.lastNonce())().status, "claimed", "claimed")
			w.advance(200) -- the realm still sees the player and retries
			eq(next(w.store[tostring(USER)].stash), nil, "nothing is sent twice")
			eq(w.store[tostring(USER)].stage, "tent", "but the stage is")
			local _, _, extras = realm.returns.freeze(player)
			eq(extras.stage, "tent", "release(true) kept it")
			realm.returns.leave(player)
			local _, _, after = realm.returns.freeze(player)
			eq(after.stage, nil, "leave cleared it")
		end,
	},
	{
		name = "transit look: the record carries a bounded copy; forged or oversized ones are dropped, not the stash",
		run = function(ctx)
			local look = { hair = "short", skin = "deep" }
			local copy = ctx.Record.lookOf(look)
			assert(copy ~= look and copy.hair == "short" and copy.skin == "deep", "a copy")
			local many = {}
			for index = 1, 11 do
				many["slot" .. index] = "x"
			end
			local bad: { any } = {
				"short",
				3,
				{},
				many,
				{ hair = string.rep("a", 33) },
				{ [string.rep("a", 33)] = "x" },
				{ hair = "short", skin = 1 },
				{ [1] = "short" },
				{ hair = { "short" } },
			}
			local function known()
				return true
			end
			for index, value in ipairs(bad) do
				local record = ctx.Record.build({
					userId = USER,
					nonce = "n1",
					destinationPlaceId = 5,
					issuedAt = 1,
					stash = { Wood = 4 },
					look = value,
				}, known)
				assert(record and record.look == nil and record.stash.Wood == 4, "dropped " .. index)
			end
			-- A record without the field (older server) or with a forged one still claims; no look is applied.
			for _, forged in ipairs({ false, "junk", many } :: { any }) do
				local w, hub, player = hubWithWood(ctx)
				hub.looks[player] = { hair = "short" }
				hub.depart(player)
				w.store[tostring(USER)].look = forged or nil
				local realm = newRealm(ctx, w)
				local traveller = moveTo(hub, realm, player)
				eq(arrive(w, realm, traveller, hub.lastNonce())().status, "claimed", "claimed")
				eq(#realm.applied, 0, "nothing applied")
				eq(realm.returns.freeze(traveller).Wood, 30, "stash")
			end
		end,
	},
	{
		name = "transit look: hub to realm and back carries it, before the stash and also when a return is retried",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.looks[player] = { hair = "short" }
			hub.depart(player)
			eq(w.store[tostring(USER)].look.hair, "short", "first record")
			eq(w.store[tostring(USER)].v, 1, "version unchanged")
			local realm = newRealm(ctx, w)
			local traveller = moveTo(hub, realm, player)
			arrive(w, realm, traveller, hub.lastNonce())
			eq(realm.applied[1].race, "Elf", "for the travelled race")
			eq(realm.applied[1].look.hair, "short", "arrives")
			eq(table.concat(realm.events, ","), "pending=true,look=Elf,pending=false", "order")

			-- Changed in the realm; the return fails first. Every write reads the look again.
			realm.looks[traveller] = { hair = "braid" }
			realm.teleportMode = "throw"
			realm.returns.runEnded(traveller)
			w.advance(10)
			eq(w.store[tostring(USER)].look.hair, "braid", "written")
			realm.looks[traveller] = { hair = "none" }
			realm.teleportMode = "ok"
			w.advance(60)
			eq(w.store[tostring(USER)].look.hair, "none", "retried with the current look")
			local hub2 = newHub(ctx, w, "hub2")
			hub2.transit.setHolder(hub2.holder)
			local back = moveTo(realm, hub2, traveller)
			eq(arrive(w, hub2, back, realm.lastNonce())().status, "claimed", "hub")
			eq(hub2.looks[back].hair, "none", "home")
			eq(hub2.usable(back), 30, "stash")
		end,
	},
	{
		name = "transit look: a failing read or apply never costs the stash",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			hub.lookFault = true
			local ok = hub.depart(player)
			assert(ok and #hub.sent == 1, "departs without the look")
			eq(w.store[tostring(USER)].look, nil, "no look")
			assert(#hub.warnings > 0, "warned")

			local w2, hub2, player2 = hubWithWood(ctx)
			hub2.looks[player2] = { hair = "short" }
			hub2.depart(player2)
			local realm = newRealm(ctx, w2)
			realm.applyLookFault = true
			local traveller = moveTo(hub2, realm, player2)
			local result = arrive(w2, realm, traveller, hub2.lastNonce())()
			assert(result.status == "claimed" and result.race == "Elf", "claimed")
			eq(realm.returns.freeze(traveller).Wood, 30, "stash")
		end,
	},
	{
		name = "transit look: a late arrival applies it with and without a chosen race, before the race",
		run = function(ctx)
			for _, chosen in ipairs({ false, "Orc", "Elf" } :: { any }) do
				local w, hub, player = hubWithWood(ctx)
				hub.looks[player] = { hair = "short" }
				hub.depart(player)
				local realm = newRealm(ctx, w)
				realm.noRace = true
				local traveller = moveTo(hub, realm, player)
				w.faults = { "hang" }
				arrive(w, realm, traveller, hub.lastNonce())
				w.advance(5)
				realm.races[traveller] = chosen or nil
				w.unhang()
				eq(
					table.concat(realm.events, ","),
					if chosen
						then "pending=true,look=Elf,pending=false"
						else "pending=true,look=Elf,race=Elf,pending=false",
					"order"
				)
			end
		end,
	},
	{
		name = "recovery rules: a write is refused by a newer nonce, a tombstone and, with keep, a valid record",
		run = function(ctx)
			local R = ctx.Record
			local function rec(nonce: string, issuedAt: number, claimedBy: string?): any
				return {
					v = R.VERSION,
					userId = USER,
					nonce = nonce,
					destinationPlaceId = HUB,
					issuedAt = issuedAt,
					stash = {},
					claimedBy = claimedBy,
				}
			end
			local keep = { now = 200, ttl = 50 }
			eq(R.writeRefusal(nil, "a", 100), nil, "empty key")
			eq(R.writeRefusal(rec("a", 150), "a", 100), nil, "a trip re-stamps its own record")
			eq(R.writeRefusal(rec("a", 150), "a", 100, keep), "same", "a recovery record is written once")
			eq(R.writeRefusal(rec("a", 150, "hub"), "a", 100, keep), "taken", "own tombstone")
			eq(R.writeRefusal(rec("b", 101), "a", 100), "superseded", "newer record")
			eq(R.writeRefusal(rec("b", 101, "hub"), "a", 100), "superseded", "newer tombstone")
			eq(R.writeRefusal(rec("b", 100), "a", 100), nil, "a trip replaces what is not newer")
			eq(R.writeRefusal(rec("b", 150), "a", 160, keep), "occupied", "valid and unclaimed")
			eq(R.writeRefusal(rec("b", 149), "a", 160, keep), nil, "expired")
			eq(R.writeRefusal(rec("b", 150, "hub"), "a", 160, keep), nil, "claimed")
			local want = { userId = USER, placeId = HUB, now = 1000 }
			eq(R.refusal(rec("b", 100), want), "expired", "trip life")
			eq(R.refusal(rec("b", 100), want, R.RECOVERY_TTL_SECONDS), nil, "recovery life, any nonce")
		end,
	},
	{
		name = "recovery: a stale retry of a return never revives or replaces a newer departure",
		run = function(ctx)
			local w = newWorld()
			local realm = newRealm(ctx, w)
			local ghost = newPlayer()
			realm.join(ghost)
			arrive(w, realm, ghost, nil)
			realm.extracted[ghost] = { Wood = 12 }
			realm.returns.runEnded(ghost)
			w.advance(5) -- stored and sent; the realm still sees the player
			local hub, player = adoptingHub(ctx, w)
			eq(hub.usable(player), 12, "adopted without a nonce")
			assert(hub.depart(player), "departs again")
			local newer = deepCopy(w.store[tostring(USER)])
			local releases = {}
			local release = realm.holder.release
			realm.holder.release = function(p: any, travelled: boolean)
				table.insert(releases, tostring(travelled))
				release(p, travelled)
			end
			hub.leave(player)
			w.advance(160) -- the watchdog of the realm retries with a fresh issuedAt
			local kept = w.store[tostring(USER)]
			assert(kept.nonce == newer.nonce and kept.claimedBy == nil, "the newer departure stays")
			eq(table.concat(releases, ","), "false", "one release, not travelled")
			eq(realm.transit.isTravelling(ghost), false, "the trip is over")
			local updates, sent = w.updates, #realm.sent
			w.advance(100)
			eq(w.updates, updates, "no retry")
			eq(#realm.sent, sent, "no teleport")
			-- Its content already travelled, so neither a new nonce nor a recovery record may carry it.
			local ok, code = realm.transit.depart(ghost, HUB, { persistent = true })
			assert(not ok and code == "travelled", "no new nonce")
			local stored
			stored, code = realm.transit.recover(ghost, { Wood = 12 }, nil, HUB)
			assert(not stored and code == "travelled", "no recovery record")
		end,
	},
	{
		name = "recovery: a late trip write and its reclaim leave a newer departure alone",
		run = function(ctx)
			local w, hub, player = hubWithWood(ctx)
			local key = tostring(USER)
			w.faults = { "hang" }
			hub.depart(player)
			w.advance(1)
			local newer = {
				v = 1,
				userId = USER,
				nonce = "newer",
				destinationPlaceId = ELVES,
				issuedAt = w.t,
				stash = { Stone = 1 },
			}
			w.store[key] = deepCopy(newer)
			w.advance(40) -- the watchdog reclaims
			eq(hub.usable(player), 30, "the own copy is free")
			w.unhang()
			assert(w.store[key].nonce == "newer" and w.store[key].claimedBy == nil, "untouched")

			-- The first write of a trip is refused: nothing was sent, the chest opens, no retry.
			local w2, hub2, player2 = hubWithWood(ctx)
			newer.issuedAt = w2.t + 5
			w2.store[key] = deepCopy(newer)
			hub2.depart(player2)
			eq(hub2.transit.isTravelling(player2), false, "over at once")
			eq(#hub2.sent, 0, "no teleport")
			local updates = w2.updates
			w2.advance(300)
			eq(w2.updates, updates, "final")
			eq(w2.store[key].nonce, "newer", "kept")
			eq(hub2.usable(player2), 30, "one copy")

			-- Every tombstone tells its age.
			local w3, hub3, player3 = hubWithWood(ctx)
			w3.faults = { "error" }
			hub3.depart(player3)
			w3.advance(1)
			local tombstone = w3.store[key]
			assert(tombstone.claimedBy ~= nil and type(tombstone.issuedAt) == "number", "reclaim tombstone")
		end,
	},
	{
		name = "recovery: applied but raised writes and claims deliver once, also without a nonce",
		run = function(ctx)
			local key = "recovery:" .. USER
			local w = newWorld()
			local realm = newRealm(ctx, w)
			w.faults = { "applied" }
			local answer = recover(w, realm, { Wood = 7 })
			eq(answer.code, nil, "not confirmed yet")
			eq(realm.transit.recoveriesPending(), 1, "pending")
			eq(w.ttls[key], ctx.Record.RECOVERY_TTL_SECONDS, "life of the record")
			local hub, player = adoptingHub(ctx, w)
			eq(hub.usable(player), 7, "claimed before the retry")
			eq(w.ttls[key], ctx.Record.TTL_SECONDS, "life of the tombstone")
			w.advance(100)
			assert(answer.ok and answer.code == "claimed", "the retry sees its tombstone")
			eq(realm.transit.recoveriesPending(), 0, "done")
			eq(hub.usable(player), 7, "once")

			-- The retry finds its own unclaimed record.
			local w2 = newWorld()
			local realm2 = newRealm(ctx, w2)
			w2.faults = { "applied" }
			local answer2 = recover(w2, realm2, { Wood = 7 })
			w2.advance(6)
			assert(answer2.ok and answer2.code == "stored", "same nonce is a success")

			-- The claims raise after they were applied: first the trip key, then the recovery key.
			w2.store[tostring(USER)] = {
				v = 1,
				userId = USER,
				nonce = "trip",
				destinationPlaceId = HUB,
				issuedAt = w2.t,
				stash = { Wood = 5 },
			}
			w2.faults = { "applied", false, "applied" } :: { any }
			local hub2, player2 = adoptingHub(ctx, w2)
			w2.advance(2)
			eq(hub2.wood(player2), 5, "the trip is recognised by its claimant alone")
			w2.advance(100)
			eq(hub2.usable(player2), 12, "both, once each")
		end,
	},
	{
		name = "recovery: two hubs claim one record; it is added to a chest that is not empty",
		run = function(ctx)
			local w = newWorld()
			local realm = newRealm(ctx, w)
			assert(recover(w, realm, { Wood = 7 }).ok, "stored")
			local one, first = adoptingHub(ctx, w, "hubA")
			local two, second = adoptingHub(ctx, w, "hubB")
			w.advance(100)
			eq(one.wood(first) + two.wood(second), 7, "one copy")
			eq(#one.notes + #two.notes, 0, "silent")

			local w2 = newWorld()
			local hub, player = adoptingHub(ctx, w2)
			assert(hub.session.import(player, { Wood = 30 }, "seed"), "seed")
			local realm2 = newRealm(ctx, w2)
			assert(recover(w2, realm2, { Wood = 7, Stone = 2 }).ok, "stored after the join")
			w2.advance(6)
			eq(hub.usable(player), 37, "merged")
		end,
	},
	{
		name = "recovery: absent, tombstone, expired and error are silent and polled; travelling pauses it",
		run = function(ctx)
			local key = "recovery:" .. USER
			local function old(issuedAt: number, claimedBy: string?): any
				return {
					v = 1,
					userId = USER,
					nonce = "old",
					destinationPlaceId = HUB,
					issuedAt = issuedAt,
					stash = { Stone = 9 },
					claimedBy = claimedBy,
				}
			end
			local starts: { [string]: (any) -> () } = {
				absent = function() end,
				tombstone = function(w)
					w.store[key] = old(w.t, "another hub")
					w.store[tostring(USER)] = old(w.t, "another hub")
				end,
				expired = function(w)
					w.store[key] = old(w.t - 1801)
					w.store[tostring(USER)] = old(w.t - 301)
				end,
				error = function(w)
					w.faults = { false, "error", "error" } :: { any }
				end,
			}
			for name, start in pairs(starts) do
				local w = newWorld()
				start(w)
				local hub, player = adoptingHub(ctx, w)
				w.advance(40)
				eq(hub.wood(player), 0, name .. ": nothing yet")
				local realm = newRealm(ctx, w)
				assert(recover(w, realm, { Wood = 7 }).ok, name .. ": written late")
				w.advance(26) -- the last poll is 65 s after the join
				eq(hub.usable(player), 7, name .. ": found by a poll")
				eq(#hub.notes, 0, name .. ": silent")
				local updates = w.updates
				w.advance(500)
				eq(w.updates, updates, name .. ": the polls end")
			end

			local w, hub = newWorld(), nil
			local player
			hub, player = adoptingHub(ctx, w)
			assert(hub.depart(player), "departs between two polls")
			local updates = w.updates
			w.advance(100)
			eq(w.updates, updates, "no claim while travelling")
			hub.transit.teleportFailed(player, hub.lastNonce(), "failed")
			local realm = newRealm(ctx, w)
			assert(recover(w, realm, { Wood = 7 }).ok, "stored")
			w.advance(6)
			eq(hub.usable(player), 7, "the polls go on after a failed departure")

			hub.leave(player)
			updates = w.updates
			w.advance(100)
			eq(w.updates, updates, "none after a leave")
		end,
	},
	{
		name = "recovery: a departure waits only for a running claim or after an error",
		run = function(ctx)
			local w = newWorld()
			local hub, player = adoptingHub(ctx, w)
			w.faults = { "hang" }
			w.advance(5) -- the first poll hangs
			local ok, code = hub.depart(player)
			assert(not ok and code == "arriving", "held")
			w.unhang()
			assert(hub.depart(player), "free again, although nothing was found")

			local w2 = newWorld()
			w2.faults = { false, "error" } :: { any }
			local hub2, player2 = adoptingHub(ctx, w2)
			ok, code = hub2.depart(player2)
			assert(not ok and code == "arriving", "an unknown answer is asked again first")
			assert(hub2.depart(player2), "then departs")

			-- A trip record behind a store error must not be replaced by a departure.
			local w3 = newWorld()
			local realm = newRealm(ctx, w3)
			local traveller = newPlayer()
			realm.join(traveller)
			arrive(w3, realm, traveller, nil)
			realm.extracted[traveller] = { Wood = 12 }
			realm.returns.runEnded(traveller)
			w3.advance(5)
			realm.leave(traveller)
			w3.allFail = "error"
			local hub3, player3 = adoptingHub(ctx, w3)
			w3.advance(10)
			w3.allFail = nil
			ok, code = hub3.depart(player3)
			assert(not ok and code == "arriving", "claims the trip first")
			eq(hub3.wood(player3), 12, "delivered")

			-- A poll that begins during the Studio probe.
			local w4 = newWorld()
			local hub4, player4 = adoptingHub(ctx, w4)
			hub4.inStudio = true
			w4.advance(4)
			w4.faults = { "hang", "hang" }
			local late
			w4.spawn(function()
				local _
				_, late = hub4.transit.depart(player4, ELVES, { reserve = true })
			end)
			w4.advance(2)
			local probe = table.remove(w4.hung, 1) :: any
			assert(coroutine.resume(probe))
			eq(late, "arriving", "checked again after the probe")
			w4.unhang()
		end,
	},
	{
		name = "recovery: write retries end after 60 s, a valid record is kept, and a content is written once",
		run = function(ctx)
			local key = "recovery:" .. USER
			local w = newWorld()
			local realm = newRealm(ctx, w)
			w.allFail = "error"
			local answer = recover(w, realm, { Wood = 7 })
			w.advance(59)
			eq(answer.code, nil, "still trying")
			w.advance(1)
			assert(answer.ok == false and answer.code == "error", "given up")
			w.allFail = nil
			w.advance(500)
			eq(w.store[key], nil, "no late write")

			assert(recover(w, realm, { Wood = 1 }).ok, "an earlier disconnect")
			w.advance(1)
			local second = recover(w, realm, { Wood = 2 })
			w.advance(20)
			eq(w.store[key].stash.Wood, 1, "not replaced")
			local hub, player = adoptingHub(ctx, w)
			w.advance(100)
			assert(second.ok, "stored once the first was claimed")
			eq(hub.usable(player), 3, "both arrive")

			local leaver = newPlayer()
			realm.join(leaver)
			arrive(w, realm, leaver, nil)
			realm.returns.runEnded(leaver)
			w.advance(5)
			realm.leave(leaver)
			local _, code = realm.transit.recover(leaver, { Wood = 1 }, nil, HUB)
			eq(code, "travelling", "the trip record has the content, also after leave")
			local twice = newPlayer()
			eq(recover(w, realm, {}, twice).ok, true, "first")
			eq(recover(w, realm, {}, twice).code, "repeated", "second")
			eq(recover(w, realm, { NoSuchItem = 1 }).code, "invalid", "bad content")
		end,
	},
	{
		name = "recovery: without adoption (realm, Studio test save) no join claims by the user id",
		run = function(ctx)
			local w = newWorld()
			local realm = newRealm(ctx, w)
			assert(recover(w, realm, { Wood = 7 }).ok, "stored")
			local updates = w.updates
			local hub, player = adoptingHub(ctx, w, "hub1", false)
			w.advance(100)
			eq(w.updates, updates, "the store is not asked")
			eq(hub.wood(player), 0, "nothing imported")
			local world = ctx.read("src/server/TransitWorld.luau")
			assert(
				has(
					world,
					'return role == "hub" and not StudioTestSave.isActive(RunService:IsStudio(), role)'
				),
				"adoption only in the hub, never beside the Studio test save"
			)
			assert(has(world, "map:UpdateAsync(key, transform, ttlSeconds)"), "the caller sets the life")
		end,
	},
	{
		name = "disconnect: an unconfirmed return trip moves to the recovery key, never beside the trip record",
		run = function(ctx)
			for name, faults in
				pairs({
					["not written"] = { "error" },
					["written but raised"] = { "applied" },
					["tombstone raised"] = { "error", "applied" },
					["written, tombstone raised"] = { "applied", "applied" },
					["recovery write raised"] = { "error", false, "applied" },
					["store down for a while"] = { "applied", "error", "error" },
					["write still running"] = { "hang" },
				} :: { [string]: { any } })
			do
				local w, realm, player = returning(ctx, faults)
				realm.noRace = true -- the race system may forget the player first
				realm.leave(player)
				realm.leave(player)
				w.unhang()
				w.advance(40)
				eq(realm.transit.recoveriesPending(), 0, name .. ": done")
				assert(not claimable(w, TRIP_KEY), name .. ": the trip is a tombstone")
				assert(claimable(w, RECOVERY_KEY), name .. ": recovery record")
				local record = w.store[RECOVERY_KEY]
				eq(record.race, "Elf", name .. ": race")
				eq(record.look.Hair, "braid", name .. ": look")
				eq(#realm.sent, 0, name .. ": no late teleport")
				local hub, back = adoptingHub(ctx, w)
				w.advance(100)
				eq(hub.usable(back), 12, name .. ": once in the hub")
			end
		end,
	},
	{
		name = "disconnect: a trip that was claimed, superseded or never answered writes no recovery record",
		run = function(ctx)
			local w, realm, player = returning(ctx, { "applied" })
			local hub, back = adoptingHub(ctx, w)
			eq(hub.usable(back), 12, "the hub was faster")
			realm.leave(player)
			w.advance(100)
			eq(w.store[RECOVERY_KEY], nil, "taken")
			eq(hub.usable(back), 12, "one copy")

			local w2, realm2, player2 = returning(ctx, { "error" })
			w2.store[TRIP_KEY] = {
				v = 1,
				userId = USER,
				nonce = "newer",
				destinationPlaceId = HUB,
				issuedAt = w2.t + 5,
				stash = { Stone = 1 },
			}
			local warned = #realm2.warnings
			realm2.leave(player2)
			w2.advance(100)
			eq(w2.store[RECOVERY_KEY], nil, "superseded")
			eq(w2.store[TRIP_KEY].nonce, "newer", "untouched")
			eq(#realm2.warnings, warned + 1, "warned")

			local w3, realm3, player3 = returning(ctx, { "error" })
			w3.allFail = "error"
			realm3.leave(player3)
			eq(realm3.transit.recoveriesPending(), 1, "counted at once")
			w3.advance(59)
			eq(realm3.transit.recoveriesPending(), 1, "still trying")
			w3.advance(1)
			eq(realm3.transit.recoveriesPending(), 0, "given up")
			w3.allFail = nil
			local updates = w3.updates
			w3.advance(500)
			eq(w3.updates, updates, "nothing later")
			eq(next(w3.store), nil, "nothing written")
		end,
	},
	{
		name = "disconnect: a normal teleport writes no recovery record",
		run = function(ctx)
			local w, realm, player = returning(ctx, {})
			eq(#realm.sent, 1, "sent")
			local updates = w.updates
			realm.leave(player)
			eq(realm.transit.recoveriesPending(), 0, "nothing pending")
			w.advance(500)
			eq(w.updates, updates, "no store call")
			assert(claimable(w, TRIP_KEY) and w.store[RECOVERY_KEY] == nil, "only the trip record")
		end,
	},
	{
		name = "disconnect: a realm claims nothing for a player who is gone; the hub adopts the record",
		run = function(ctx)
			local w = newWorld()
			watchCopies(w)
			local nonce = inbound(w)
			local realm = newRealm(ctx, w)
			local absent, left, captured = newPlayer(), newPlayer(), newPlayer()
			eq(arrive(w, realm, absent, nonce)().status, "left", "not present")
			realm.present[left] = true
			realm.transit.leave(left) -- a closing server: the player is still present
			eq(arrive(w, realm, left, nonce)().status, "left", "after the leave")
			local ok, code = realm.transit.depart(left, HUB, { persistent = true })
			assert(not ok and code == "left", "no departure either")
			realm.present[captured] = true
			assert(recover(w, realm, { Stone = 1 }, captured).ok, "captured")
			eq(arrive(w, realm, captured, nonce)().status, "left", "after recover")
			for _, player in ipairs({ absent, left, captured }) do
				eq(realm.pending[player], nil, "no pending arrival")
				eq(realm.transit.arrivalUnresolved(player), false, "no claim")
			end
			assert(claimable(w, TRIP_KEY), "untouched")
			local hub, back = adoptingHub(ctx, w)
			eq(hub.usable(back), 12, "adopted although it was addressed to the realm")
			assert(not claimable(w, RECOVERY_KEY), "and the recovery record")
		end,
	},
	{
		name = "disconnect: an inbound claim that answers after the leave is forwarded with race and look",
		run = function(ctx)
			for name, fault in
				pairs({ slow = "hang", raised = "applied", down = "error" } :: { [string]: string })
			do
				local w = newWorld()
				watchCopies(w)
				local nonce = inbound(w)
				w.store[TRIP_KEY].stash.OldRelic = 1 -- unknown in this version
				local realm = newRealm(ctx, w)
				local player = newPlayer()
				realm.join(player)
				w.faults = { fault }
				arrive(w, realm, player, nonce)
				eq(realm.transit.arrivalUnresolved(player), true, name .. ": running")
				eq(realm.transit.recoveriesPending(), 0, name .. ": the player is still here")
				realm.leave(player)
				eq(realm.transit.arrivalUnresolved(player), true, name .. ": also after the leave")
				eq(realm.transit.recoveriesPending(), 1, name .. ": pending")
				if fault == "applied" then
					w.allFail = "error" -- longer than the attempts of an arrival
					w.advance(30)
					eq(realm.transit.recoveriesPending(), 1, name .. ": keeps asking")
					w.allFail = nil
				end
				w.unhang()
				w.advance(31)
				eq(realm.transit.arrivalUnresolved(player), false, name .. ": over")
				eq(realm.transit.recoveriesPending(), 0, name .. ": done")
				assert(not claimable(w, TRIP_KEY) and claimable(w, RECOVERY_KEY), name .. ": moved")
				local record = w.store[RECOVERY_KEY]
				eq(record.race, "Elf", name .. ": race")
				eq(record.look.Hair, "braid", name .. ": look")
				eq(record.stash.OldRelic, 1, name .. ": nothing is filtered")
				eq(#realm.applied, 0, name .. ": nothing applied in the realm")
				local hub, back = adoptingHub(ctx, w)
				eq(hub.usable(back), 12, name .. ": once in the hub")
			end

			-- The store never answers: the retries end, and an unclaimed record stays for the hub.
			local w = newWorld()
			local nonce = inbound(w)
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			w.allFail = "error"
			arrive(w, realm, player, nonce)
			realm.leave(player)
			w.advance(61)
			eq(realm.transit.recoveriesPending(), 0, "ended")
			w.allFail = nil
			w.advance(100)
			assert(claimable(w, TRIP_KEY) and w.store[RECOVERY_KEY] == nil, "left alone")
		end,
	},
	{
		name = "disconnect: a stash that still waits for its owner is forwarded, not dropped",
		run = function(ctx)
			local w = newWorld()
			watchCopies(w)
			local nonce = inbound(w)
			local realm = newRealm(ctx, w)
			realm.transit.setHolder(nil)
			local player = newPlayer()
			realm.join(player)
			eq(arrive(w, realm, player, nonce)().status, "claimed", "claimed")
			eq(realm.transit.arrivalUnresolved(player), false, "settled")
			realm.leave(player)
			assert(claimable(w, RECOVERY_KEY), "forwarded")
			eq(w.store[RECOVERY_KEY].race, "Elf", "race")
			eq(w.store[RECOVERY_KEY].look.Hair, "braid", "look")
			realm.transit.setHolder(realm.holder)
			eq(next(realm.returns.freeze(player)), nil, "not handed over as well")
			local hub, back = adoptingHub(ctx, w)
			eq(hub.usable(back), 12, "once in the hub")
		end,
	},
	{
		name = "disconnect: arrivalUnresolved only reads, and a settled error is not unresolved",
		run = function(ctx)
			local w = newWorld()
			local nonce = inbound(w)
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			eq(realm.transit.arrivalUnresolved(player), false, "before the arrival")
			w.allFail = "error"
			arrive(w, realm, player, nonce)
			w.advance(10)
			w.allFail = nil
			local updates = w.updates
			eq(realm.transit.arrivalUnresolved(player), false, "settled with an error")
			w.advance(10)
			eq(w.updates, updates, "no claim was started")
			w.faults = { "hang" }
			local ok, code = realm.transit.depart(player, HUB, { persistent = true })
			assert(not ok and code == "arriving", "a departure starts the claim again")
			eq(realm.transit.arrivalUnresolved(player), true, "running again")
			w.unhang()
			eq(realm.transit.arrivalUnresolved(player), false, "delivered")
			eq(realm.returns.freeze(player).Wood, 12, "in the realm")
		end,
	},
	{
		name = "disconnect: a hub player who leaves during a claim keeps the record for the next join",
		run = function(ctx)
			for name, setup in
				pairs({
					["trip, unclaimed"] = { key = TRIP_KEY, faults = { "hang" } :: { any } },
					["trip, claimed"] = { key = TRIP_KEY, faults = { "applied" } :: { any } },
					["recovery, unclaimed"] = { key = RECOVERY_KEY, faults = { false, "hang" } :: { any } },
					["recovery, claimed"] = {
						key = RECOVERY_KEY,
						faults = { false, "hang", "applied" } :: { any },
					},
				} :: { [string]: any })
			do
				local w = newWorld()
				watchCopies(w)
				inbound(w)
				if setup.key == RECOVERY_KEY then
					w.store[RECOVERY_KEY] = w.store[TRIP_KEY]
					w.store[TRIP_KEY] = nil
				end
				w.faults = setup.faults
				local hub, player = adoptingHub(ctx, w)
				if name == "recovery, claimed" then
					-- The running claim was applied, its answer is an error.
					w.store[RECOVERY_KEY].claimedBy = "hub9:recovery:hub9-id2:0"
				end
				hub.leave(player)
				eq(hub.transit.recoveriesPending(), 1, name .. ": pending")
				w.unhang()
				w.advance(30)
				eq(hub.transit.recoveriesPending(), 0, name .. ": done")
				local other, back = adoptingHub(ctx, w, "hub10")
				w.advance(100)
				eq(other.usable(back), 12, name .. ": once")
			end
		end,
	},
	{
		name = "leave like death: chest, worn gear and its record survive, carried is lost; any order, hardcore",
		run = function(ctx)
			for _, mode in ipairs({ "normal", "hardcore" }) do
				for _, order in ipairs({ "capture first", "transit first" }) do
					local name = mode .. ", " .. order
					local w, realm, player, _, leave = inRun(ctx)
					realm.mode = mode
					if order == "transit first" then
						realm.transit.leave(player)
					end
					leave.capture(player)
					realm.leave(player)
					w.advance(5)
					eq(realm.recovers, 1, name .. ": one call")
					local record = w.store[RECOVERY_KEY]
					eq(record.stash.Wood, 30, name .. ": the chest")
					eq(record.stash.Stone, nil, name .. ": run loot is lost")
					local kept = mode == "normal"
					eq(record.stash[BLADE], if kept then 1 else nil, name .. ": only the worn dagger")
					local hub, back = adoptingHub(ctx, w)
					hub.lootReady = true
					if order == "transit first" then
						hub.slots.weapon1 = "OldSword" -- taken: the dagger lands in the backpack, with its record
					end
					w.advance(100)
					hub.session.deliverLoot(back)
					eq(hub.wood(back), 30, name .. ": chest at home")
					if order == "capture first" then
						eq(hub.slots.weapon1, if kept then BLADE else nil, name .. ": worn at home")
						eq(hub.inv[BLADE], nil, name .. ": no second dagger")
					else
						eq(hub.inv[BLADE], if kept then 1 else nil, name .. ": in the backpack")
					end
					if kept then
						local sent = record.weapons[BLADE]
						eq(#sent, 1, name .. ": one record")
						if order == "transit first" then
							local look = sent[1].rarity
								.. "/"
								.. sent[1].damageRoll
								.. "/"
								.. sent[1].durability
							eq(looksOf(hub.store.recordsFor(back, BLADE)), look, name .. ": same weapon")
						end
					end
				end
			end
		end,
	},
	{
		name = "leave like death: during the 4 s delay and after a death before the respawn",
		run = function(ctx)
			for _, moment in ipairs({ "extracted", "dead" }) do
				local w, realm, player, run, leave = inRun(ctx)
				if moment == "extracted" then
					w.advance(2)
					assert(run.controller:requestExtract(player).ok, "extract")
					for _ = 1, 100 do
						if realm.returns.isReturning(player) then
							break
						end
						w.advance(0.5)
					end
					assert(realm.returns.isReturning(player), "returning")
					assert(not realm.transit.isTravelling(player), "no trip yet")
				else
					run.die()
				end
				leave.capture(player)
				realm.leave(player)
				w.advance(30)
				eq(#realm.packs, if moment == "dead" then 1 else 0, moment .. ": packed only when needed")
				eq(#realm.sent, 0, moment .. ": no departure")
				local record = w.store[RECOVERY_KEY]
				eq(record.stash.Stone, if moment == "extracted" then 5 else nil, moment .. ": loot")
				local hub, back = rejoin(ctx, w)
				eq(hub.wood(back), 30, moment .. ": chest")
				eq(hub.slots.weapon1, BLADE, moment .. ": worn")
			end
		end,
	},
	{
		name = "leave like death: an open inbound claim and a trip are left to the transit, once",
		run = function(ctx)
			local w = newWorld()
			watchCopies(w)
			local nonce = inbound(w)
			local realm = newRealm(ctx, w)
			local player = newPlayer()
			realm.join(player)
			w.faults = { "hang" }
			arrive(w, realm, player, nonce)
			local leave = leaving(ctx, w, realm)
			leave.capture(player)
			w.unhang()
			w.advance(5)
			eq(realm.transit.arrivalUnresolved(player), false, "settled meanwhile")
			leave.capture(player) -- the second report must not store it again
			realm.leave(player)
			eq(realm.recovers, 0, "never captured")
			eq(rejoin(ctx, w).inv.Wood, nil, "not carried")
			assert(not claimable(w, TRIP_KEY) and not claimable(w, RECOVERY_KEY), "delivered once")

			for name, faults in
				pairs(
					{ stored = {}, unstored = { "error" }, applied = { "applied" } } :: { [string]: { any } }
				)
			do
				for _, first in ipairs({ "capture", "transit" }) do
					local w2, realm2, player2 = returning(ctx, table.clone(faults))
					local leave2 = leaving(ctx, w2, realm2)
					if first == "transit" then
						realm2.transit.leave(player2)
					end
					leave2.capture(player2)
					realm2.leave(player2)
					w2.advance(60)
					eq(#realm2.packs, 0, name .. ": nothing packed")
					eq(claimable(w2, TRIP_KEY), name == "stored", name .. ", " .. first .. ": trip")
					eq(claimable(w2, RECOVERY_KEY), name ~= "stored", name .. ", " .. first .. ": recovery")
					local hub, back = adoptingHub(ctx, w2)
					w2.advance(100)
					eq(hub.usable(back), 12, name .. ", " .. first .. ": once at home")
				end
			end
		end,
	},
	{
		name = "leave like death: a raising pack keeps the chest, a raising freeze still leaves the transit",
		run = function(ctx)
			local w, realm, player, _, leave = inRun(ctx)
			realm.packRaise = true
			leave.capture(player)
			w.advance(5)
			eq(w.store[RECOVERY_KEY].stash.Wood, 30, "the chest is stored")
			eq(w.store[RECOVERY_KEY].stash[BLADE], nil, "the gear was not packed")

			local w2, realm2, player2, _, leave2 = inRun(ctx)
			realm2.freezeRaise = true
			local warned = #realm2.warnings
			leave2.capture(player2)
			w2.advance(5)
			eq(w2.store[RECOVERY_KEY], nil, "nothing to store")
			eq(#realm2.warnings, warned + 1, "warned")
			local _, code = realm2.transit.depart(player2, HUB, { persistent = true })
			eq(code, "left", "the transit was told")
		end,
	},
	{
		name = "leave like death: a closing server captures once and waits at most 25 s for the writes",
		run = function(ctx)
			for _, removedFirst in ipairs({ true, false }) do
				local w, realm, player, _, leave = inRun(ctx)
				local closed = nil
				w.allFail = "error"
				if removedFirst then
					leave.capture(player)
				end
				local began = w.t
				w.spawn(function()
					leave.close({ player })
					closed = w.t - began
				end)
				leave.capture(player)
				eq(realm.recovers, 1, "one capture for both reports")
				eq(#realm.packs, 1, "packed once")
				w.advance(6)
				eq(closed, nil, "waits")
				w.allFail = nil
				w.advance(20)
				assert(closed ~= nil and closed < 25, "ends with the write")
				eq(w.store[RECOVERY_KEY].stash.Wood, 30, "stored")
			end

			local w, _, player, _, leave = inRun(ctx)
			w.allFail = "error"
			local closed = false
			w.spawn(function()
				leave.close({ player })
				closed = true
			end)
			w.advance(24)
			eq(closed, false, "still waiting")
			w.advance(2)
			eq(closed, true, "cut off before Roblox does it")

			local w2, realm2, player2 = returning(ctx, { "error" })
			local leave2 = leaving(ctx, w2, realm2)
			w2.spawn(function()
				leave2.close({ player2 })
			end)
			w2.advance(26)
			assert(claimable(w2, RECOVERY_KEY), "an unconfirmed trip is moved while it waits")
		end,
	},
	{
		name = "leave like death: nothing to keep or no way to travel writes nothing; a stage alone is kept",
		run = function(ctx)
			for _, case in ipairs({ "empty", "studio", "stage" }) do
				local w = newWorld()
				local realm = newRealm(ctx, w)
				local player = newPlayer()
				realm.join(player)
				arrive(w, realm, player, nil)
				if case ~= "empty" then
					local extras = if case == "stage" then { stage = "tent" } else nil
					realm.returns.import(player, if extras then {} else { Wood = 3 }, "x", extras)
				end
				realm.studio = case == "studio"
				leaving(ctx, w, realm).capture(player)
				w.advance(5)
				eq(#realm.packs, 0, case .. ": nothing worn")
				local record = w.store[RECOVERY_KEY]
				eq(if record then record.stage else nil, if case == "stage" then "tent" else nil, case)
				eq(realm.recovers, if case == "stage" then 1 else 0, case .. ": calls")
			end
		end,
	},
	{
		name = "leave wiring: captured before the ledger forgets the player, on every handle and at the close",
		run = function(ctx)
			local server = ctx.read("src/server/EldoriaServer.server.luau")
			assert(
				has(
					server,
					"inventories[player] = nil\n\tif expeditionWorld ~= nil then\n\t\texpeditionWorld.captureLeave(player)"
				),
				"first step of PlayerRemoving"
			)
			local captureAt = string.find(server, "expeditionWorld.captureLeave(player)", 1, true) :: number
			local forgetAt = string.find(server, "SurvivorCorePort.forget(player)", 1, true) :: number
			local leaveAt = string.find(server, "expeditionWorld.onLeave(player)", 1, true) :: number
			assert(captureAt < forgetAt and captureAt < leaveAt, "before the forget and the leave")
			local world = ctx.read("src/server/ExpeditionWorld.luau")
			assert(has(world, "inert.captureLeave = leaving.capture"), "also without markers")
			assert(
				has(world, "game:BindToClose(function()\n\t\t\tleaving.close(Players:GetPlayers())"),
				"close"
			)
			assert(
				has(world, "freeze = returns.freeze,\n\t\t\tspawn = task.spawn"),
				"the content of the holder"
			)
			local transit = ctx.read("src/server/TransitWorld.luau")
			assert(has(transit, "player:GetAttribute(LoadReadiness.RACE_ATTRIBUTE)"), "last known race")
			assert(has(transit, "in pairs(LookData.ATTRIBUTES) do"), "last known look")
			local client = ctx.read("src/client/EldoriaRealmExit.client.luau")
			assert(has(client, 't("exit.disconnect")'), "the dialog names the rule")
		end,
	},
}

return cases
