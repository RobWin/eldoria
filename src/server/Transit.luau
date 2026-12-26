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
--   * leave() forgets the player and touches neither the store nor the stash.
--
-- deps = {
--   store = { update(key, transform) -> value? },  -- may yield or throw; transform(current) returns the
--                                                     new value or nil to cancel, and may run repeatedly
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
	issuedAt: number,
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
local POLL_SECONDS = 0.1

function Transit.new(deps: any): any
	local self: any = {}
	local holder: any = nil
	local trips: { [any]: Trip } = {}
	local arrivals: { [any]: ArrivalEntry } = {}
	local lastDepart: { [any]: number } = {}
	local buffered: { [any]: { { stash: TransitRecord.Stash, id: string, extras: any } } } = {}

	local function keyOf(player: any): string
		return tostring(deps.userId(player))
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

	-- "ok", "taken" (this nonce already has a tombstone) or "error" (unknown whether it was written).
	local function write(key: string, record: TransitRecord.Record): string
		local fenced = false
		local ok, value = pcall(deps.store.update, key, function(current: any): any
			fenced = type(current) == "table" and current.nonce == record.nonce and current.claimedBy ~= nil
			return if fenced then nil else record
		end)
		if not ok then
			return "error"
		elseif fenced then
			return "taken"
		end
		return if value ~= nil then "ok" else "error"
	end

	-- Atomic claim. judge(current) returns the value to turn into a tombstone, or (nil, refusal). A claim
	-- that was applied although the call failed is recognised by its claimant and answered again.
	local function claim(
		key: string,
		nonce: string,
		claimant: string,
		judge: (any) -> (any, string?)
	): (string, any)
		local outcome = "error"
		local ok, value = pcall(deps.store.update, key, function(current: any): any
			if type(current) == "table" and current.nonce == nonce and current.claimedBy == claimant then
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
		end)
		if not ok or (outcome == "claimed" and value == nil) then
			return "error", nil
		end
		return outcome, value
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

	-- Hub: take the own record back; unfreeze only when nobody else can claim it any more.
	local function reclaim(player: any, trip: Trip)
		local claimant = deps.serverId .. ":source:" .. trip.nonce
		local failures = 0
		while trips[player] == trip do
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
				-- Never written or already gone: the tombstone also stops a write that lands late.
				return { v = TransitRecord.VERSION, nonce = trip.nonce }, nil
			end)
			if trips[player] ~= trip then
				return
			end
			if status == "claimed" then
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
		return TransitRecord.build({
			look = look,
			userId = deps.userId(player),
			nonce = trip.nonce,
			destinationPlaceId = trip.destination,
			issuedAt = deps.clock(),
			race = deps.getRace(player),
			stash = trip.stash,
			loot = trip.extras and trip.extras.loot,
			loadout = trip.extras and trip.extras.loadout,
			weapons = trip.extras and trip.extras.weapons,
			equipped = trip.extras and trip.extras.equipped,
			stage = trip.extras and trip.extras.stage,
			workbench = trip.extras and trip.extras.workbench,
		}, deps.isKnownItem, deps.fitsSlot, deps.isShield)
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
		local status = write(keyOf(player), record)
		if not isActive(player, trip, number) then
			return -- left, or the watchdog already gave this attempt up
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

	-- Whatever happens in resolve, the arrival ends: a departure is never refused for good.
	local function settleArrival(player: any, entry: ArrivalEntry)
		local ok, err = pcall(resolve, player, entry)
		if not ok and entry.status == "pending" then
			entry.status = "error" -- arrivalOpen may claim again
		end
		entry.done = true
		setPending(player, false)
		if not ok then
			deps.warn("arrival failed: " .. tostring(err))
		end
	end

	-- A departure writes the one record of this player, so it must wait until the inbound record was
	-- claimed or refused; otherwise it would replace a stash nobody has yet. When the store could not
	-- answer at the join, the claim is tried again here for as long as the record can still exist.
	local function arrivalOpen(player: any): boolean
		local entry = arrivals[player]
		if entry == nil or not entry.done then
			return true
		end
		if entry.status ~= "error" or entry.nonce == nil or deps.clock() >= entry.giveUpAt then
			return false
		end
		entry.done = false
		deps.spawn(function()
			settleArrival(player, entry)
		end)
		return true
	end

	-- options: reserve (own server), persistent (see the header). Returns (accepted, code). May yield; the
	-- outcome of an accepted departure is reported to the player, not to the caller.
	function self.depart(player: any, destination: number, options: any): (boolean, string)
		if not deps.isPresent(player) then
			return false, "left"
		elseif trips[player] ~= nil then
			return false, "travelling"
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
			elseif not deps.isPresent(player) then
				return false, "left" -- the probe yielded
			elseif trips[player] ~= nil then
				return false, "travelling"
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
			issuedAt = now,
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

	local function deliver(player: any, stash: TransitRecord.Stash, id: string, extras: any)
		if holder == nil then
			buffered[player] = buffered[player] or {}
			table.insert(buffered[player], { stash = stash, id = id, extras = extras })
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
				deliver(player, entry.stash, entry.id, entry.extras)
			end
		end
	end

	function resolve(player: any, entry: ArrivalEntry)
		local nonce = entry.nonce :: string
		local status: string, record: any = "error", nil
		for try = 1, Transit.ARRIVAL_ATTEMPTS do
			status, record = claim(
				keyOf(player),
				nonce,
				entry.claimant,
				function(current: any): (any, string?)
					local refusal = TransitRecord.refusal(current, {
						userId = deps.userId(player),
						placeId = deps.placeId,
						nonce = nonce,
						now = deps.clock(),
					})
					if refusal then
						return nil, refusal
					end
					return current, nil
				end
			)
			if status ~= "error" or arrivals[player] ~= entry then
				break
			end
			if try < Transit.ARRIVAL_ATTEMPTS then
				deps.sleep(try)
			end
		end
		if arrivals[player] ~= entry then
			if status == "claimed" then
				deps.warn("a player left while the stash arrived; it is lost")
			end
			return
		end
		if status ~= "claimed" then
			entry.status = status
			if not entry.told then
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
		deliver(player, known, nonce, if next(extras) then extras else nil)
		entry.status = status
		-- Arrive has returned without the race: apply it now, but never over a race chosen meanwhile.
		if entry.race ~= nil and entry.waitOver and deps.getRace(player) == nil then
			local ok, err = pcall(deps.applyRace, player, entry.race)
			if not ok then
				deps.warn("the travelled race was not applied: " .. tostring(err))
			end
		end
		if entry.told then
			deps.notify(player, "Your settlement chest arrived after all.", "green")
		end
		for itemId, count in pairs(unknown) do
			deps.warn("arrived item is unknown here and lost: " .. count .. "x " .. itemId)
			deps.notify(player, "Lost on the way (unknown item): " .. count .. "x " .. itemId, "red")
		end
	end

	-- Once per join, with the nonce from the join data (untrusted). Yields for at most waitSeconds; a
	-- claim that answers later is still delivered, and its race applied when the player has none yet.
	function self.arrive(player: any, nonce: any, waitSeconds: number): Arrival
		if arrivals[player] ~= nil then
			return { status = "repeated", race = nil }
		end
		local entry: ArrivalEntry = {
			done = false,
			status = "pending",
			race = nil,
			nonce = nil,
			claimant = "",
			giveUpAt = 0,
			told = false,
			waitOver = false,
		}
		arrivals[player] = entry -- before anything that can raise
		setPending(player, true)
		if not TransitRecord.isNonce(nonce) then
			entry.done = true
			entry.status = "none"
			setPending(player, false)
			return { status = "none", race = nil }
		end
		local ok, err = pcall(function()
			entry.claimant = deps.serverId .. ":arrival:" .. deps.newId()
			entry.giveUpAt = deps.clock() + TransitRecord.TTL_SECONDS + Transit.EXPIRY_MARGIN_SECONDS
			entry.nonce = nonce
			deps.spawn(function()
				settleArrival(player, entry)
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
		while not entry.done and arrivals[player] == entry and deps.clock() < deadline do
			deps.sleep(POLL_SECONDS)
		end
		entry.waitOver = true
		if not entry.done and arrivals[player] == entry then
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

	function self.leave(player: any)
		local trip = trips[player]
		if trip then
			setTimer(trip, nil)
		end
		trips[player] = nil
		arrivals[player] = nil
		lastDepart[player] = nil
		buffered[player] = nil
	end

	return self
end

return Transit
