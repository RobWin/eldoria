--!strict
-- Pure protocol that carries a player's stash between places (ADR 0024). No Roblox services: store,
-- teleport, clock, timers and the owner of the stash (the "holder") are injected.
--
-- One rule decides everything: a stash is usable at most once. The source FREEZES its copy, writes a
-- record under a fresh nonce and teleports with the nonce only. Whoever first turns the record into a
-- tombstone (store.update is atomic) owns the stash: the destination on arrival, or the source after a
-- failed departure. A tombstone is never claimable, and a write under a tombstoned nonce is refused, so
-- a late write cannot revive a record.
--
--   * Hub (default): a failed departure reclaims the record and only then unfreezes. If the store
--     cannot answer, the copy stays frozen until the record has expired for certain.
--   * Realm (persistent): the stash is not usable there anyway, so nothing is reclaimed. The same nonce
--     is written again and the teleport is retried; an earlier teleport that completes late still
--     arrives with a valid nonce.
--   * leave() forgets the player and never touches the stash of the place. A disconnect in a realm loses no
--     content that only this module knows: a return trip whose record was never confirmed is turned into a
--     tombstone and its content written under the recovery key; an inbound stash that was claimed, but not
--     handed over before the leave, is forwarded there too. The content is never claimable under both keys.
--   * Hub (deps.adopts): every join claims the trip record by the user id, with or without a nonce, and after
--     it the recovery record that recover() left when a player disconnected in a realm. The recovery key is
--     polled a few more times, because that write may land after the join. The destination place is not
--     checked: a record that no realm claimed belongs to this user as well.
--   * A write is refused for good when the key holds another nonce that is newer than the creation of its own
--     nonce: a stale retry never replaces a newer departure.
--
-- deps = {
--   store = { update(key, transform, ttlSeconds) -> value? },  -- may yield or throw; transform(current)
--                                     returns the new value or nil to cancel, and may run repeatedly
--   adopts() -> boolean               claim the trip and recovery records of every join (hub); absent = false
--   teleport = { send(player, placeId, reserve, nonce) },  -- may yield or throw
--   clock() -> epoch seconds, delay(seconds, fn) -> cancel, spawn(fn), sleep(seconds), newId() -> string,
--   serverId, placeId, userId(player) -> number, isPresent(player) -> boolean,
--   canTeleport(player) -> boolean, isStudio() -> boolean (the store is then probed before a departure),
--   fitsSlot(itemId, slot) -> boolean (may the item sit in that equipment slot; without it no hint travels),
--   isShield(id) -> boolean (its records travel in the shield budget; without it all count as weapons),
--   isKnownItem(id), isValidRace(id), getRace(player) -> string?, notify(player, text, color), warn(text),
--   getLook(player) -> { [slot] = id }?  the chosen look for that race, read at every write
--   applyLook(player, race, look)         a travelled look, before the stash and before any race apply
--   setArrivalPending(player, pending)    true from the start of arrive until the claim is resolved
--   applyRace(player, race)               a travelled race that came after arrive had returned
-- }
-- holder (setHolder), none of these may yield:
--   freeze(player) -> (stash?, code?, extras?)
--                                         copy of the content, which cannot change until release; extras =
--                                         { loot?, loadout?, weapons?, equipped? }: the freshly extracted part, the
--                                         part carried at the gate, the weapon records and which units of
--                                         that part were worn
--   release(player, travelled)            unfreeze; travelled = the content now belongs elsewhere
--   import(player, stash, id, extras?) -> boolean  adds an arrived stash, at most once per id

local TransitRecord = require(script.Parent.TransitRecord)

export type Arrival = { status: string, race: string? }

type Trip = {
	nonce: string,
	destination: number,
	reserve: boolean,
	persistent: boolean,
	stash: TransitRecord.Stash,
	extras: any,
	attempt: number,
	state: "storing" | "teleporting" | "recovering",
	stored: boolean, -- a write was confirmed
	wrote: boolean, -- a write of this nonce was tried, so it may be stored although no answer confirmed it
	createdAt: number, -- of this nonce; a retry keeps it
	issuedAt: number,
	race: string?, -- last known, in case the race system forgets a leaving player first
	look: any,
	cancelTimer: (() -> ())?,
}
type Buffered = { stash: TransitRecord.Stash, id: string, extras: any, record: any }
type Recovery = {
	started: boolean, -- the first claim follows the trip claim
	inFlight: boolean, -- a claim call is running (or the first one is still to come)
	status: string,
	claims: number, -- delivered records; part of the claimant, so an own tombstone is not delivered again
	claimant: string,
	giveUpAt: number,
	polls: number,
	cancelTimer: (() -> ())?,
}
type ArrivalEntry = {
	done: boolean,
	status: string,
	race: string?,
	nonce: string?,
	claimant: string, -- one per join, so a claim that was applied but raised is recognised later too
	giveUpAt: number, -- the inbound record has expired for certain
	told: boolean,
	waitOver: boolean, -- arrive has returned, so nobody reads entry.race any more
	adopt: boolean, -- claim by the user id; the nonce only decides whether a refusal is told
	recovery: Recovery?, -- hub only
}

local Transit = {}

Transit.WATCHDOG_SECONDS = 30 -- until teleport.send has returned
-- After an accepted teleport the player may still be loading. Stays well below TransitRecord.TTL_SECONDS.
Transit.TELEPORT_WATCHDOG_SECONDS = 150
-- Studio needs 2 to 3 minutes to load the Humans realm; a retry in that time would start the load again.
Transit.STUDIO_TELEPORT_WATCHDOG_SECONDS = 240
Transit.DEPART_COOLDOWN_SECONDS = 2
Transit.ARRIVAL_ATTEMPTS = 4
Transit.EXPIRY_MARGIN_SECONDS = 30 -- clock difference between two servers
Transit.PROBE_KEY = "studio-probe" -- never a user id
Transit.RETRY_SECONDS = table.freeze({ 5, 10, 20, 30 })
-- The polls of the recovery key end after 65 s (RETRY_SECONDS), so they cover the retries of recover(). After a
-- leave this is also the limit for the tombstone or claim that comes before the write.
Transit.RECOVERY_WRITE_SECONDS = 60
Transit.RECOVERY_KEY_PREFIX = "recovery:"
local POLL_SECONDS = 0.1

function Transit.new(deps: any): any
	local self: any = {}
	local holder: any = nil
	local trips: { [any]: Trip } = {}
	local arrivals: { [any]: ArrivalEntry } = {}
	local lastDepart: { [any]: number } = {}
	local buffered: { [any]: { Buffered } } = {}
	-- [player] = why recover() must not write the content of this player; survives leave().
	local elsewhere: { [any]: string } = setmetatable({}, { __mode = "k" }) :: any
	-- [player] = time of leave() or recover(): from then on nothing is claimed for or handed to this player.
	local gone: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any
	local recoveries = 0 -- running recovery writes, with the tombstone before them
	local tripClaims: { [ArrivalEntry]: any } = {} -- [entry] = player while its claim runs, also after leave()
	local recoveryClaims: { [ArrivalEntry]: any } = {} -- the same for the recovery key

	local function keyOf(player: any): string
		return tostring(deps.userId(player))
	end

	local function recoveryKeyOf(player: any): string
		return Transit.RECOVERY_KEY_PREFIX .. keyOf(player)
	end

	local function retrySeconds(failures: number): number
		return Transit.RETRY_SECONDS[math.min(failures, #Transit.RETRY_SECONDS)]
	end

	local function setTimer(trip: Trip, cancel: (() -> ())?)
		if trip.cancelTimer then
			trip.cancelTimer()
		end
		trip.cancelTimer = cancel
	end

	-- "ok", a refusal of TransitRecord.writeRefusal, or "error" (unknown whether it was written).
	local function write(
		key: string,
		record: TransitRecord.Record,
		createdAt: number,
		keepTtl: number?
	): string
		local refusal: string? = nil
		local ok, value = pcall(deps.store.update, key, function(current: any): any
			refusal = TransitRecord.writeRefusal(
				current,
				record.nonce,
				createdAt,
				if keepTtl then { now = deps.clock(), ttl = keepTtl } else nil
			)
			return if refusal then nil else record
		end, keepTtl or TransitRecord.TTL_SECONDS)
		if not ok then
			return "error"
		elseif refusal then
			return refusal
		end
		return if value ~= nil then "ok" else "error"
	end

	-- Atomic claim. judge(current) returns the value to turn into a tombstone, or (nil, refusal). A claim
	-- that was applied although the call failed is recognised by its claimant (and the nonce, when one is
	-- expected) and answered again.
	local function claim(
		key: string,
		nonce: string?,
		claimant: string,
		judge: (any) -> (any, string?)
	): (string, any)
		local outcome = "error"
		local ok, value = pcall(deps.store.update, key, function(current: any): any
			if
				type(current) == "table"
				and (nonce == nil or current.nonce == nonce)
				and current.claimedBy == claimant
			then
				outcome = "claimed"
				return current
			end
			local base, reason = judge(current)
			if base == nil then
				outcome = reason or "malformed"
				return nil
			end
			local tombstone = table.clone(base)
			tombstone.claimedBy = claimant
			outcome = "claimed"
			return tombstone
		end, TransitRecord.TTL_SECONDS)
		if not ok or (outcome == "claimed" and value == nil) then
			return "error", nil
		end
		return outcome, value
	end

	-- Repeats call() after an "error" until the deadline; it runs at least once.
	local function untilAnswered(deadline: number, call: () -> (string, any)): (string, any)
		local failures = 0
		while true do
			local status, value = call()
			local left = deadline - deps.clock()
			if status ~= "error" or left <= 0 then
				return status, value
			end
			failures += 1
			deps.sleep(math.min(retrySeconds(failures), left))
		end
		return "error", nil
	end

	-- Writes the record under the recovery key; yields for at most RECOVERY_WRITE_SECONDS plus one store call.
	local function storeRecovery(
		player: any,
		record: TransitRecord.Record,
		createdAt: number
	): (boolean, string)
		local key = recoveryKeyOf(player)
		local status = ""
		untilAnswered(createdAt + Transit.RECOVERY_WRITE_SECONDS, function(): (string, any)
			status = write(key, record, createdAt, TransitRecord.RECOVERY_TTL_SECONDS)
			return if status == "occupied" then "error" else status, nil
		end)
		if status == "ok" or status == "same" then
			return true, "stored"
		elseif status == "taken" then
			return true, "claimed" -- an earlier write was applied and a hub has the content
		end
		return false, status
	end

	-- Runs work() in its own thread; recoveriesPending() counts it from now on.
	local function inBackground(work: () -> ())
		recoveries += 1
		deps.spawn(function()
			local ok, err = pcall(work)
			recoveries -= 1
			if not ok then
				deps.warn("recovery failed: " .. tostring(err))
			end
		end)
	end

	-- A record this server has claimed, but nobody received: moves it under the recovery key as it is, with race
	-- and look. The record may have been claimed there, so it needs a fresh nonce.
	local function forward(player: any, claimed: any)
		inBackground(function()
			local createdAt = deps.clock()
			local record = table.clone(claimed)
			record.nonce = deps.newId()
			record.issuedAt = createdAt
			record.claimedBy = nil
			local stored, code = storeRecovery(player, record, createdAt)
			if not stored then
				deps.warn("a stash that arrived after the player left is lost: " .. code)
			end
		end)
	end

	local attempt: (player: any, trip: Trip) -> ()

	local function finish(player: any, trip: Trip, travelled: boolean)
		setTimer(trip, nil)
		trips[player] = nil
		holder.release(player, travelled)
		if travelled then
			deps.warn("the stash of a failed departure was already claimed elsewhere")
			deps.notify(player, "Your settlement chest already travelled ahead.", "red")
		else
			deps.notify(player, "The journey failed. Your settlement chest is available again.", "yellow")
		end
	end

	-- The final write refusal: a newer record of another nonce is under the key, so nothing is tried again.
	local function abandon(player: any, trip: Trip, wroteBefore: boolean)
		setTimer(trip, nil)
		trips[player] = nil
		if wroteBefore then
			-- An earlier write may have delivered the stash: this copy must not be sent under a new nonce.
			elsewhere[player] = "travelled"
		end
		holder.release(player, false)
		deps.warn("departure ended: a newer record of this player exists")
		deps.notify(player, "The journey failed: a newer one of yours exists. Please rejoin.", "red")
	end

	-- One try to turn the own record of a trip into a tombstone. "claimed": nobody else can claim it any more.
	local function takeBack(player: any, trip: Trip): string
		local claimant = deps.serverId .. ":source:" .. trip.nonce
		local status = claim(keyOf(player), trip.nonce, claimant, function(current: any): (any, string?)
			if type(current) == "table" and current.nonce == trip.nonce then
				if current.claimedBy ~= nil then
					return nil, "taken"
				end
				return current, nil
			end
			if current ~= nil and trip.stored then
				return nil, "taken" -- replaced by a newer record, so ours was used
			end
			if TransitRecord.writeRefusal(current, trip.nonce, trip.createdAt) == "superseded" then
				return nil, "superseded" -- the newer value also stops our late write
			end
			-- Never written or already gone: the tombstone also stops a write that lands late.
			return { v = TransitRecord.VERSION, nonce = trip.nonce, issuedAt = trip.issuedAt }, nil
		end)
		return status
	end

	-- Hub: take the own record back; unfreeze only when nobody else can claim it any more.
	local function reclaim(player: any, trip: Trip)
		local failures = 0
		while trips[player] == trip do
			local status = takeBack(player, trip)
			if trips[player] ~= trip then
				return
			end
			if status == "claimed" or status == "superseded" then
				finish(player, trip, false)
				return
			elseif status == "taken" then
				finish(player, trip, true)
				return
			end
			local expiry = trip.issuedAt + TransitRecord.TTL_SECONDS + Transit.EXPIRY_MARGIN_SECONDS
			if deps.clock() >= expiry then
				finish(player, trip, false)
				return
			end
			failures += 1
			if failures == 1 then
				deps.notify(
					player,
					"The journey failed. Your settlement chest stays locked for up to six minutes while it is checked.",
					"yellow"
				)
			end
			deps.sleep(retrySeconds(failures))
		end
	end

	local function isActive(player: any, trip: Trip, number: number): boolean
		return trips[player] == trip and trip.attempt == number and trip.state ~= "recovering"
	end

	-- At most once per attempt: a teleport error, TeleportInitFailed and the watchdog may all fire.
	local function fail(player: any, trip: Trip, number: number, reason: string)
		if not isActive(player, trip, number) then
			return
		end
		trip.state = "recovering"
		setTimer(trip, nil)
		deps.warn("departure failed: " .. reason)
		if not trip.persistent then
			deps.spawn(function()
				reclaim(player, trip)
			end)
			return
		end
		deps.notify(
			player,
			"The way back to the hub failed; trying again. Your secured loot is kept as long as you stay.",
			"yellow"
		)
		setTimer(
			trip,
			deps.delay(retrySeconds(number), function()
				trip.cancelTimer = nil
				if trips[player] == trip then
					attempt(player, trip)
				end
			end)
		)
	end

	local function recordOf(player: any, trip: Trip): (TransitRecord.Record?, string?)
		-- The look is optional: a failing read never fails the departure.
		local ok, look = pcall(deps.getLook, player)
		if not ok then
			deps.warn("the chosen look was not recorded: " .. tostring(look))
			look = nil
		end
		trip.look = look or trip.look
		trip.race = deps.getRace(player) or trip.race
		return TransitRecord.build({
			look = trip.look,
			userId = deps.userId(player),
			nonce = trip.nonce,
			destinationPlaceId = trip.destination,
			issuedAt = deps.clock(),
			race = trip.race,
			stash = trip.stash,
			loot = trip.extras and trip.extras.loot,
			loadout = trip.extras and trip.extras.loadout,
			weapons = trip.extras and trip.extras.weapons,
			equipped = trip.extras and trip.extras.equipped,
			stage = trip.extras and trip.extras.stage,
			workbench = trip.extras and trip.extras.workbench,
		}, deps.isKnownItem, deps.fitsSlot, deps.isShield)
	end

	-- A return trip without a confirmed record when the player left: its content moves under the recovery key.
	local function rescue(player: any, trip: Trip)
		local createdAt = deps.clock()
		local source = table.clone(trip)
		source.nonce = deps.newId()
		local record, reason = recordOf(player, source)
		if record == nil then
			deps.warn("no recovery record: " .. tostring(reason))
			return
		end
		inBackground(function()
			local status = untilAnswered(createdAt + Transit.RECOVERY_WRITE_SECONDS, function(): (string, any)
				return takeBack(player, trip), nil
			end)
			if status == "taken" then
				return -- a hub already has the content
			elseif status ~= "claimed" then
				-- After an error the trip record may exist, so the content must not be written again.
				deps.warn("no recovery of an unconfirmed return trip: " .. status)
				return
			end
			-- A new time: the tombstone may have taken a while, and it must not shorten the retries.
			record.issuedAt = deps.clock()
			local stored, code = storeRecovery(player, record, record.issuedAt)
			if not stored then
				deps.warn("the content of a disconnected player is lost: " .. code)
			end
		end)
	end

	local function armWatchdog(player: any, trip: Trip, number: number, seconds: number)
		setTimer(
			trip,
			deps.delay(seconds, function()
				trip.cancelTimer = nil
				fail(player, trip, number, "no departure in time")
			end)
		)
	end

	function attempt(player: any, trip: Trip)
		trip.attempt += 1
		trip.state = "storing"
		local number = trip.attempt
		armWatchdog(player, trip, number, Transit.WATCHDOG_SECONDS)
		local record, reason = recordOf(player, trip)
		if record == nil then
			fail(player, trip, number, tostring(reason))
			return
		end
		trip.issuedAt = record.issuedAt
		local wroteBefore = trip.wrote
		trip.wrote = true
		local status = write(keyOf(player), record, trip.createdAt)
		if not isActive(player, trip, number) then
			return -- left, or the watchdog already gave this attempt up
		end
		if status == "superseded" then
			abandon(player, trip, wroteBefore)
			return
		end
		if status == "taken" and trip.persistent then
			-- The stash arrived elsewhere although the player is still here: never send it twice.
			deps.warn("the stash of a return trip was already claimed; continuing without it")
			holder.release(player, true)
			trip.stash = {}
			-- The stage and the workbench level belong to the player, not to the lost stash: they stay.
			local stage = if trip.extras then TransitRecord.stageOf(trip.extras.stage) else nil
			local workbench = if trip.extras then TransitRecord.workbenchOf(trip.extras.workbench) else nil
			trip.extras = if stage or workbench then { stage = stage, workbench = workbench } else nil
			trip.nonce = deps.newId()
			trip.createdAt = deps.clock()
			trip.wrote = false
			trip.stored = false
		end
		if status ~= "ok" then
			fail(player, trip, number, "transit store: " .. status)
			return
		end
		trip.stored = true
		trip.state = "teleporting"
		local ok, err = pcall(deps.teleport.send, player, trip.destination, trip.reserve, trip.nonce)
		if not ok then
			fail(player, trip, number, tostring(err))
		elseif isActive(player, trip, number) and trip.state == "teleporting" then
			-- Not after a failure during the yield: the timer then belongs to the retry.
			armWatchdog(
				player,
				trip,
				number,
				if deps.isStudio()
					then Transit.STUDIO_TELEPORT_WATCHDOG_SECONDS
					else Transit.TELEPORT_WATCHDOG_SECONDS
			)
		end
	end

	local function setPending(player: any, pending: boolean)
		local ok, err = pcall(deps.setArrivalPending, player, pending)
		if not ok then
			deps.warn("arrival state not published: " .. tostring(err))
		end
	end

	local resolve: (player: any, entry: ArrivalEntry) -> ()
	local claimRecovery: (player: any, entry: ArrivalEntry) -> ()

	-- Whatever happens in resolve, the arrival ends: a departure is never refused for good.
	local function settleArrival(player: any, entry: ArrivalEntry)
		tripClaims[entry] = player
		local ok, err = pcall(resolve, player, entry)
		if not ok and entry.status == "pending" then
			entry.status = "error" -- arrivalOpen may claim again
		end
		entry.done = true
		tripClaims[entry] = nil
		if not ok then
			deps.warn("arrival failed: " .. tostring(err))
		end
		local recovery = entry.recovery
		if recovery and not recovery.started then
			recovery.started = true
			claimRecovery(player, entry)
		end
		setPending(player, false)
	end

	-- A departure writes the one record of this player, so it must wait until the inbound record was
	-- claimed or refused; otherwise it would replace a stash nobody has yet. When the store could not
	-- answer at the join, the claim is tried again here for as long as the record can still exist.
	local function arrivalOpen(player: any): boolean
		local entry = arrivals[player]
		if entry == nil or not entry.done then
			return true
		end
		if
			entry.status == "error"
			and (entry.nonce ~= nil or entry.adopt)
			and deps.clock() < entry.giveUpAt
		then
			entry.done = false
			deps.spawn(function()
				settleArrival(player, entry)
			end)
			return true
		end
		-- The recovery record has its own key: a departure waits only for a running claim or an unknown answer.
		local recovery = entry.recovery
		if recovery == nil then
			return false
		elseif recovery.inFlight then
			return true
		elseif recovery.status ~= "error" or deps.clock() >= recovery.giveUpAt then
			return false
		end
		deps.spawn(function()
			claimRecovery(player, entry)
		end)
		return true
	end

	-- options: reserve (own server), persistent (see the header). Returns (accepted, code). May yield; the
	-- outcome of an accepted departure is reported to the player, not to the caller.
	function self.depart(player: any, destination: number, options: any): (boolean, string)
		if not deps.isPresent(player) or gone[player] ~= nil then
			return false, "left"
		elseif trips[player] ~= nil then
			return false, "travelling"
		elseif elsewhere[player] ~= nil then
			return false, elsewhere[player]
		elseif holder == nil then
			return false, "not_ready"
		elseif not deps.canTeleport(player) then
			return false, "studio"
		elseif arrivalOpen(player) then
			return false, "arriving"
		end
		local now = deps.clock()
		if lastDepart[player] ~= nil and now - lastDepart[player] < Transit.DEPART_COOLDOWN_SECONDS then
			return false, "cooldown"
		end
		-- Studio may have no access to the store: find out before anything is locked. Writes nothing.
		if deps.isStudio() then
			local ok, err = pcall(deps.store.update, Transit.PROBE_KEY, function(): any
				return nil
			end)
			if not ok then
				deps.warn("departure refused, the transit store does not answer: " .. tostring(err))
				return false, "studio"
			elseif not deps.isPresent(player) or gone[player] ~= nil then
				return false, "left" -- the probe yielded
			elseif trips[player] ~= nil then
				return false, "travelling"
			elseif arrivalOpen(player) then
				return false, "arriving" -- a poll of the recovery key began meanwhile
			end
		end
		local stash, code, extras = holder.freeze(player)
		if stash == nil then
			return false, code or "not_ready"
		end
		lastDepart[player] = now
		local trip: Trip = {
			nonce = deps.newId(),
			destination = destination,
			reserve = options.reserve == true,
			persistent = options.persistent == true,
			stash = stash,
			extras = extras,
			attempt = 0,
			state = "storing",
			stored = false,
			wrote = false,
			createdAt = deps.clock(),
			issuedAt = now,
			race = nil,
			look = nil,
			cancelTimer = nil,
		}
		local record, reason = recordOf(player, trip)
		if record == nil then
			holder.release(player, false)
			deps.warn("departure refused: " .. tostring(reason))
			return false, "invalid"
		end
		trips[player] = trip
		attempt(player, trip)
		return true, "departing"
	end

	-- TeleportInitFailed; nonce is nil when the event carries no teleport data.
	function self.teleportFailed(player: any, nonce: string?, reason: string)
		local trip = trips[player]
		if trip and trip.state == "teleporting" and (nonce == nil or nonce == trip.nonce) then
			fail(player, trip, trip.attempt, reason)
		end
	end

	-- record = the claimed record itself, to forward it when the player leaves before a holder exists.
	local function deliver(player: any, stash: TransitRecord.Stash, id: string, extras: any, record: any)
		if holder == nil then
			buffered[player] = buffered[player] or {}
			table.insert(buffered[player], { stash = stash, id = id, extras = extras, record = record })
			return
		end
		local ok, imported = pcall(holder.import, player, stash, id, extras)
		if not ok or imported ~= true then
			deps.warn("an arrived stash could not be stored: " .. tostring(imported))
			deps.notify(player, "Your settlement chest arrived but could not be opened.", "red")
		end
	end

	-- The owner of the stash in this place. Arrivals before this call were kept and are handed over now.
	function self.setHolder(newHolder: any)
		holder = newHolder
		local waiting = buffered
		buffered = {}
		for player, list in pairs(waiting) do
			for _, entry in ipairs(list) do
				deliver(player, entry.stash, entry.id, entry.extras, entry.record)
			end
		end
	end

	-- A claimed record: race and look first, then the stash. The nonce of the record is the import id.
	local function accept(player: any, entry: ArrivalEntry, record: any)
		if record.race ~= nil and deps.isValidRace(record.race) then
			entry.race = record.race
		end
		-- Its own bridge: a late arrival does not apply the race when the player already has one.
		local look = TransitRecord.lookOf(record.look)
		if entry.race ~= nil and look ~= nil then
			local ok, err = pcall(deps.applyLook, player, entry.race, look)
			if not ok then
				deps.warn("the travelled look was not applied: " .. tostring(err))
			end
		end
		local known, unknown = TransitRecord.partition(record.stash, deps.isKnownItem)
		local function part(field: any): TransitRecord.Stash?
			local copy = TransitRecord.lootOf(field, record.stash)
			return if copy then (TransitRecord.partition(copy, deps.isKnownItem)) else nil
		end
		local loot, loadout = part(record.loot), part(record.loadout)
		local extras = {
			loot = loot,
			loadout = loadout,
			weapons = TransitRecord.weaponsOf(record.weapons, known, deps.isShield),
			equipped = TransitRecord.equippedOf(record.equipped, loot or loadout, deps.fitsSlot),
			stage = TransitRecord.stageOf(record.stage),
			workbench = TransitRecord.workbenchOf(record.workbench),
		}
		deliver(player, known, record.nonce, if next(extras) then extras else nil, record)
		-- Arrive has returned without the race: apply it now, but never over a race chosen meanwhile.
		if entry.race ~= nil and entry.waitOver and deps.getRace(player) == nil then
			local ok, err = pcall(deps.applyRace, player, entry.race)
			if not ok then
				deps.warn("the travelled race was not applied: " .. tostring(err))
			end
		end
		for itemId, count in pairs(unknown) do
			deps.warn("arrived item is unknown here and lost: " .. count .. "x " .. itemId)
			deps.notify(player, "Lost on the way (unknown item): " .. count .. "x " .. itemId, "red")
		end
	end

	function resolve(player: any, entry: ArrivalEntry)
		-- The hub takes whatever waits under the user id; elsewhere the nonce selects the record.
		local nonce = if entry.adopt then nil else entry.nonce
		local function try(): (string, any)
			return claim(keyOf(player), nonce, entry.claimant, function(current: any): (any, string?)
				if entry.adopt and gone[player] ~= nil then
					return nil, "left" -- unclaimed, so the next join of a hub finds it
				end
				local refusal = TransitRecord.refusal(current, {
					userId = deps.userId(player),
					placeId = if entry.adopt then nil else deps.placeId,
					nonce = nonce,
					now = deps.clock(),
				})
				if refusal then
					return nil, refusal
				end
				return current, nil
			end)
		end
		local status: string, record: any = "error", nil
		for number = 1, Transit.ARRIVAL_ATTEMPTS do
			status, record = try()
			if status ~= "error" or gone[player] ~= nil then
				break
			end
			if number < Transit.ARRIVAL_ATTEMPTS then
				deps.sleep(number)
			end
		end
		if gone[player] ~= nil then
			if status == "error" then
				-- A try may have been applied although it raised, so the same claimant asks until it knows.
				status, record = untilAnswered(gone[player] + Transit.RECOVERY_WRITE_SECONDS, try)
			end
			entry.status = status
			if status == "claimed" then
				forward(player, record)
			elseif status == "error" then
				deps.warn("a player left and the inbound record could not be checked")
			end
			return
		end
		if status ~= "claimed" then
			entry.status = status
			if entry.nonce == nil then
				-- A fresh join expects nothing, so nothing is told to the player.
				if status == "error" or status == "malformed" then
					deps.warn("no trip record could be claimed: " .. status)
				end
			elseif not entry.told then
				entry.told = true
				deps.warn("arrival without a stash: " .. status)
				deps.notify(
					player,
					"Your settlement chest could not be brought along (" .. status .. ").",
					"red"
				)
			end
			return
		end
		accept(player, entry, record)
		entry.status = status
		if entry.told then
			deps.notify(player, "Your settlement chest arrived after all.", "green")
		end
	end

	-- One claim of the recovery key. Everything but a claimed record is silent; an error is logged once.
	function claimRecovery(player: any, entry: ArrivalEntry)
		local recovery = entry.recovery :: Recovery
		if arrivals[player] ~= entry or gone[player] ~= nil then
			return -- left: the record waits for the next join
		end
		recovery.inFlight = true
		recoveryClaims[entry] = player
		local before = recovery.status
		local ok, err = pcall(function()
			local claimant = recovery.claimant .. ":" .. recovery.claims
			local function try(): (string, any)
				return claim(recoveryKeyOf(player), nil, claimant, function(current: any): (any, string?)
					if gone[player] ~= nil then
						return nil, "left" -- unclaimed, so it stays for the next join
					end
					local refusal = TransitRecord.refusal(current, {
						userId = deps.userId(player),
						now = deps.clock(),
					}, TransitRecord.RECOVERY_TTL_SECONDS)
					if refusal then
						return nil, refusal
					end
					return current, nil
				end)
			end
			local status, record = try()
			if status == "error" and gone[player] ~= nil then
				status, record = untilAnswered(gone[player] + Transit.RECOVERY_WRITE_SECONDS, try)
			end
			recovery.status = status
			if status == "claimed" then
				recovery.claims += 1
				if gone[player] == nil then
					accept(player, entry, record)
				else
					forward(player, record)
				end
			end
		end)
		if not ok then
			recovery.status = "error"
			err = tostring(err)
		end
		recovery.inFlight = false
		recoveryClaims[entry] = nil
		if recovery.status == "error" and before ~= "error" then
			deps.warn("the recovery record could not be claimed: " .. (if ok then "store" else err))
		end
	end

	-- Asks again after 5, 10, 20 and 30 s, and after an error for as long as a record can exist.
	local function pollRecovery(player: any, entry: ArrivalEntry)
		local recovery = entry.recovery :: Recovery
		if arrivals[player] ~= entry then
			return
		end
		if recovery.polls >= #Transit.RETRY_SECONDS then
			if recovery.status ~= "error" or deps.clock() >= recovery.giveUpAt then
				return
			end
		end
		recovery.cancelTimer = deps.delay(retrySeconds(recovery.polls + 1), function()
			recovery.cancelTimer = nil
			-- Not while travelling (the chest is frozen) and not beside a running claim: later, same step.
			if trips[player] == nil and not recovery.inFlight then
				recovery.polls += 1
				claimRecovery(player, entry)
			end
			pollRecovery(player, entry)
		end)
	end

	-- Once per join, with the nonce from the join data (untrusted). Yields for at most waitSeconds; a
	-- claim that answers later is still delivered, and its race applied when the player has none yet. Refused
	-- ("left") for a player who is not present or after leave() or recover(): the record stays unclaimed.
	function self.arrive(player: any, nonce: any, waitSeconds: number): Arrival
		if arrivals[player] ~= nil then
			return { status = "repeated", race = nil }
		elseif gone[player] ~= nil or not deps.isPresent(player) then
			return { status = "left", race = nil }
		end
		local adopt = deps.adopts ~= nil and deps.adopts() == true
		local entry: ArrivalEntry = {
			done = false,
			status = "pending",
			race = nil,
			nonce = nil,
			claimant = "",
			giveUpAt = 0,
			told = false,
			waitOver = false,
			adopt = adopt,
			recovery = nil,
		}
		arrivals[player] = entry -- before anything that can raise
		setPending(player, true)
		if not TransitRecord.isNonce(nonce) and not adopt then
			entry.done = true
			entry.status = "none"
			setPending(player, false)
			return { status = "none", race = nil }
		end
		local ok, err = pcall(function()
			entry.claimant = deps.serverId .. ":arrival:" .. deps.newId()
			entry.giveUpAt = deps.clock() + TransitRecord.TTL_SECONDS + Transit.EXPIRY_MARGIN_SECONDS
			entry.nonce = if TransitRecord.isNonce(nonce) then nonce else nil
			if adopt then
				entry.recovery = {
					started = false,
					inFlight = true,
					status = "pending",
					claims = 0,
					claimant = deps.serverId .. ":recovery:" .. deps.newId(),
					giveUpAt = deps.clock()
						+ TransitRecord.RECOVERY_TTL_SECONDS
						+ Transit.EXPIRY_MARGIN_SECONDS,
					polls = 0,
					cancelTimer = nil,
				}
			end
			deps.spawn(function()
				settleArrival(player, entry)
				if entry.recovery then
					pollRecovery(player, entry)
				end
			end)
		end)
		if not ok then
			entry.done = true
			entry.status = "error"
			entry.waitOver = true
			setPending(player, false)
			deps.warn("arrival failed: " .. tostring(err))
			return { status = "error", race = nil }
		end
		local deadline = deps.clock() + waitSeconds
		local function waiting(): boolean
			return not entry.done or (entry.recovery ~= nil and entry.recovery.inFlight)
		end
		while waiting() and arrivals[player] == entry and deps.clock() < deadline do
			deps.sleep(POLL_SECONDS)
		end
		entry.waitOver = true
		if not entry.done and entry.nonce ~= nil and arrivals[player] == entry then
			deps.notify(player, "Your settlement chest is still on its way.", "yellow")
		end
		return { status = entry.status, race = entry.race }
	end

	function self.canTeleport(player: any): boolean
		return deps.canTeleport(player)
	end

	function self.isTravelling(player: any): boolean
		return trips[player] ~= nil
	end

	-- From now on nothing is claimed for or handed to this player; what waited for a holder is forwarded.
	local function markGone(player: any)
		if gone[player] ~= nil then
			return
		end
		gone[player] = deps.clock()
		local waiting = buffered[player]
		buffered[player] = nil
		for _, entry in ipairs(waiting or {}) do
			forward(player, entry.record)
		end
	end

	-- Whether the claim of the inbound stash still runs, before or after leave(). Reads only: no claim is started.
	-- true: the content of the player is not here yet, and leave() forwards it to the recovery key. A settled
	-- arrival is false, also after an "error" (an unclaimed record then waits for the next join of a hub).
	function self.arrivalUnresolved(player: any): boolean
		for _, claiming in pairs(tripClaims) do
			if claiming == player then
				return true
			end
		end
		return false
	end

	-- Realm, on a disconnect in the middle of a run: stores what the player keeps under the recovery key, for
	-- the next join of a hub (`destination`). Before or after leave(), which must be called in any case, also by a
	-- closing server: only leave() moves an unconfirmed trip. Afterwards nothing is handed to this player any more.
	-- Not while arrivalUnresolved(): leave() then takes care of the inbound stash. The content is copied before the first
	-- yield; the call then yields until the outcome is known (at most RECOVERY_WRITE_SECONDS plus one store call).
	-- extras as from holder.freeze. Returns (true, "stored" | "claimed") or (false, code):
	--   "travelling"   a trip record with the content is stored: nothing to do
	--   "unconfirmed"  the trip has no confirmed record; leave() moves its content to the recovery key
	--   "travelled"    the content was already used elsewhere
	--   "repeated"     recover was called before for this player
	--   "invalid"      no record could be built
	--   "superseded"   a newer recovery record exists (final)
	--   "occupied", "error"  the last answer after RECOVERY_WRITE_SECONDS
	function self.recover(
		player: any,
		stash: TransitRecord.Stash,
		extras: any,
		destination: number
	): (boolean, string)
		markGone(player)
		local trip = trips[player]
		if trip then
			return false, if trip.stored then "travelling" else "unconfirmed"
		elseif elsewhere[player] ~= nil then
			return false, elsewhere[player]
		end
		local createdAt = deps.clock()
		local source = { nonce = deps.newId(), destination = destination, stash = stash, extras = extras }
		local record, reason = recordOf(player, source :: any)
		if record == nil then
			deps.warn("no recovery record: " .. tostring(reason))
			return false, "invalid"
		end
		elsewhere[player] = "repeated"
		recoveries += 1
		local ok, stored, code = pcall(function(): (boolean, string)
			return storeRecovery(player, record, createdAt)
		end)
		recoveries -= 1
		if not ok then
			deps.warn("recovery write failed: " .. tostring(stored))
			return false, "error"
		elseif not stored then
			deps.warn("the content of a disconnected player is lost: " .. code)
		end
		return stored :: any, code
	end

	-- Recovery work that still runs: recover() calls, trips and arrivals of players who left, and claims that may
	-- still have to be forwarded. A closing server waits for 0.
	function self.recoveriesPending(): number
		local pending = recoveries
		for _, claims in ipairs({ tripClaims, recoveryClaims }) do
			for _, player in pairs(claims) do
				if gone[player] ~= nil then
					pending += 1
				end
			end
		end
		return pending
	end

	-- PlayerRemoving, or a closing server while the player is still present. Never yields; may be repeated.
	function self.leave(player: any)
		markGone(player)
		local trip = trips[player]
		trips[player] = nil
		if trip then
			setTimer(trip, nil)
			elsewhere[player] = if trip.stored then "travelling" else "unconfirmed"
			-- A chest that leaves the hub ends with the player anyway: saves are off.
			if trip.persistent and not trip.stored then
				rescue(player, trip)
			end
		end
		local entry = arrivals[player]
		if entry and entry.recovery and entry.recovery.cancelTimer then
			entry.recovery.cancelTimer()
		end
		arrivals[player] = nil
		lastDepart[player] = nil
	end

	return self
end

return Transit
