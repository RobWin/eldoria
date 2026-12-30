--!nonstrict
-- Lune-only cases for the pure RunController of the gated extraction-run test slice
-- (EXPEDITION-DESIGN section 5a). Fake clock, fake timers and fake inventory ports; the real
-- ExpeditionRun, ExpeditionStash and SurvivorCoreAdapter.deathDrop are used. Nothing is durable and
-- nothing is wired into the server.
type Case = { name: string, run: (any) -> () }

local function expect(condition: any, message: string?)
	assert(condition, message or "expectation failed")
end

local P1 = 1
local P2 = 2

local function copy(map)
	return table.clone(map)
end

local function newWorld(subject, opts)
	opts = opts or {}
	local w = {
		now = 0,
		timers = {},
		timerSeq = 0,
		notes = {},
		ids = 0,
		inv = { [P1] = { OldSword = 1, StoneAxe = 1, StonePickaxe = 1 }, [P2] = { OldSword = 1 } },
		alive = { [P1] = true, [P2] = true },
		inRange = { [P1] = true, [P2] = true },
		loaded = { [P1] = true, [P2] = true },
		slots = { [P1] = {}, [P2] = {} } :: any, -- worn equipment: { [slot] = itemId }, or false = unreadable
		stuckSlots = false,
		killed = {},
		spilled = {},
		warnings = {},
		failRemoveOn = nil,
		throwRemoveOn = nil,
		grantMode = "real",
		killThrows = false,
		aliveThrows = false,
		autoDie = opts.autoDie ~= false,
		controller = nil :: any,
		realStash = nil :: any,
		stash = nil :: any,
	}
	local config = {
		ENABLED = opts.enabled ~= false,
		RUN_TIMEOUT_SECONDS = 3600,
		EXTRACT_CHANNEL_SECONDS = 5,
		RANGE_CHECK_INTERVAL_SECONDS = 0.5,
		REQUEST_COOLDOWN_SECONDS = 1,
		ABORT_CHANNEL_SECONDS = 10,
		ABORT_DAMAGE_LOCK_SECONDS = 10,
	}
	w.config = config

	local stashPorts = {
		held = function(owner)
			return copy(w.inv[owner])
		end,
		remove = function(owner, itemId, count)
			if w.throwRemoveOn == itemId then
				error("remove exploded")
			end
			if w.failRemoveOn == itemId then
				return false
			end
			local have = w.inv[owner][itemId] or 0
			if have < count then
				return false
			end
			w.inv[owner][itemId] = if have == count then nil else have - count
			return true
		end,
		restore = function(owner, itemId, count)
			w.inv[owner][itemId] = (w.inv[owner][itemId] or 0) + count
			return true
		end,
		spill = function(owner, itemId, count)
			table.insert(w.spilled, { owner = owner, itemId = itemId, count = count })
		end,
		warn = function(message)
			table.insert(w.warnings, message)
		end,
		worn = function(owner)
			return w.slots[owner] and copy(w.slots[owner]) or nil
		end,
		detachWorn = function(owner)
			if not w.stuckSlots then
				w.slots[owner] = {}
			end
		end,
		equipArrived = function(owner, slot, itemId)
			w.inv[owner][itemId] = nil
			w.slots[owner][slot] = itemId
		end,
	}
	local realStash = subject.ExpeditionStash.new(stashPorts)
	w.realStash = realStash
	-- The grantor can be swapped to simulate "unknown" answers; stash methods stay the real ones.
	w.stash = {
		grantor = function(key, payload)
			if w.grantMode == "unknown" then
				return "unknown"
			end
			return realStash.grantor(key, payload)
		end,
		dropOwner = function(_, owner)
			realStash:dropOwner(owner)
		end,
	}

	local function delay(seconds, fn)
		w.timerSeq += 1
		local timer = { at = w.now + seconds, fn = fn, id = w.timerSeq, cancelled = false }
		table.insert(w.timers, timer)
		return function()
			timer.cancelled = true
		end
	end
	function w.advance(dt)
		local target = w.now + dt
		while true do
			local best = nil
			for _, t in ipairs(w.timers) do
				if
					not t.cancelled
					and t.at <= target
					and (best == nil or t.at < best.at or (t.at == best.at and t.id < best.id))
				then
					best = t
				end
			end
			if best == nil then
				break
			end
			best.cancelled = true
			if best.at > w.now then
				w.now = best.at
			end
			best.fn()
		end
		w.now = target
	end
	function w.pendingTimers()
		local n = 0
		for _, t in ipairs(w.timers) do
			if not t.cancelled then
				n += 1
			end
		end
		return n
	end

	local ports = {
		projection = function(player)
			return copy(w.inv[player])
		end,
		isLoaded = function(player)
			return w.loaded[player] == true
		end,
		isAlive = function(player)
			if w.aliveThrows then
				error("isAlive exploded")
			end
			return w.alive[player] == true
		end,
		wornCount = function(player)
			local n = 0
			for _ in pairs(w.slots[player] or { "unknown" }) do
				n += 1
			end
			return n
		end,
		wornItems = function(player)
			return w.slots[player] and copy(w.slots[player]) or nil
		end,
		runLimits = if opts.runLimits
			then function(player)
				return opts.runLimits(player)
			end
			else nil,
		inRange = function(player)
			return w.inRange[player] == true
		end,
		kill = function(player)
			if w.killThrows then
				error("kill exploded")
			end
			table.insert(w.killed, player)
			w.alive[player] = false
			if w.autoDie then
				-- Stands in for the existing death hook, which calls markDead.
				w.controller:markDead(player)
			end
		end,
		notify = function(player, kind, data)
			table.insert(w.notes, { player = player, kind = kind, data = data })
		end,
	}
	w.controller = subject.RunController.new({
		ExpeditionRun = subject.ExpeditionRun,
		stash = w.stash,
		config = config,
		deathDrop = subject.deathDrop,
		now = function()
			return w.now
		end,
		delay = delay,
		newId = function()
			w.ids += 1
			return string.format("%08x-0000-4000-8000-%012x", w.ids, w.ids)
		end,
		ports = ports,
	})
	function w.kinds(player)
		local out = {}
		for _, n in ipairs(w.notes) do
			if n.player == player then
				table.insert(out, n.kind)
			end
		end
		return out
	end
	function w.count(kind)
		local n = 0
		for _, note in ipairs(w.notes) do
			if note.kind == kind then
				n += 1
			end
		end
		return n
	end
	function w.give(player, itemId, qty)
		w.inv[player][itemId] = (w.inv[player][itemId] or 0) + qty
	end
	function w.sum(player)
		local sums = copy(w.inv[player])
		for itemId, qty in pairs(realStash:totals(player)) do
			sums[itemId] = (sums[itemId] or 0) + qty
		end
		return sums
	end
	function w.extractFully(player)
		local res = w.controller:requestExtract(player)
		expect(res.ok, tostring(res.code))
		w.advance(6)
	end
	return w
end

local function startRun(w, player)
	local res = w.controller:start(player)
	expect(res.ok, tostring(res.code))
	w.advance(2) -- clears the request cooldown
end

local function sameCounts(a, b)
	for k, v in pairs(a) do
		if b[k] ~= v then
			return false
		end
	end
	for k, v in pairs(b) do
		if a[k] ~= v then
			return false
		end
	end
	return true
end

local cases: { Case } = {
	{
		name = "run controller: worn equipment is extracted with the loot, also when it is put on in the channel",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 3)
			w.give(P1, "LeatherCap", 1) -- a second one in the backpack
			w.slots[P1] = { head = "LeatherCap" }
			expect(w.controller:requestExtract(P1).ok, "accepted while worn")
			w.advance(2)
			w.slots[P1].feet = "TravelBoots"
			w.advance(4)
			expect(w.count("extracted") == 1, "extracted")
			local totals = w.realStash:totals(P1)
			expect(totals.Wood == 3 and totals.LeatherCap == 2 and totals.TravelBoots == 1, "all of it, once")
			expect(next(w.slots[P1]) == nil and w.inv[P1].LeatherCap == nil, "nothing stays behind")
			local hint = w.realStash:equipped(P1)
			expect(hint.head == "LeatherCap" and hint.feet == "TravelBoots", "slots are remembered")
		end,
	},
	{
		name = "run controller: a player with nothing but worn equipment can extract",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.slots[P1] = { offhand = "WoodenShield" }
			w.extractFully(P1)
			expect(w.count("extracted") == 1, "extracted")
			expect(sameCounts(w.realStash:totals(P1), { WoodenShield = 1 }), "the shield alone")
			expect(w.inv[P1].OldSword == 1, "the starter kit stays")
		end,
	},
	{
		name = "run controller: unreadable equipment extracts nothing; a piece that does not come off rejects",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 3)
			w.slots[P1] = false
			w.extractFully(P1)
			expect(w.count("extracted") == 0 and w.count("extract_cancelled") == 1, "cancelled")
			expect(w.controller:info(P1).state == "Deployed" and w.inv[P1].Wood == 3, "the run goes on")
			w.slots[P1] = { head = "LeatherCap" }
			w.stuckSlots = true
			w.extractFully(P1)
			expect(w.count("extract_rejected") == 1 and w.realStash:count() == 0, "rejected")
			expect(w.inv[P1].Wood == 3 and w.slots[P1].head == "LeatherCap", "everything is where it was")
		end,
	},
	{
		name = "run controller: death and abort put no worn piece into the stash",
		run = function(subject)
			for _, ending in ipairs({ "death", "abort" }) do
				local w = newWorld(subject)
				startRun(w, P1)
				w.slots[P1] = { head = "LeatherCap" }
				if ending == "death" then
					expect(w.controller:markDead(P1).ok)
				else
					expect(w.controller:requestAbort(P1).ok)
					w.advance(11)
					expect(w.count("aborted") == 1)
				end
				expect(w.realStash:count() == 0 and next(w.realStash:totals(P1)) == nil, ending)
			end
		end,
	},
	{
		name = "the shipped flag defaults to off and the config is frozen",
		run = function(subject)
			expect(subject.ExpeditionConfig.ENABLED == false)
			expect(table.isfrozen(subject.ExpeditionConfig))
		end,
	},
	{
		name = "flag off: start and extract do nothing and create no timer",
		run = function(subject)
			local w = newWorld(subject, { enabled = false })
			expect(w.controller:start(P1).code == "disabled")
			expect(w.controller:requestExtract(P1).code == "disabled")
			expect(w.pendingTimers() == 0 and w.controller:runCount() == 0 and #w.notes == 0)
		end,
	},
	{
		name = "start with the starter kit only: run Deployed, timeout armed, started announced",
		run = function(subject)
			local w = newWorld(subject)
			expect(w.controller:start(P1).ok)
			local info = w.controller:info(P1)
			expect(info.state == "Deployed" and info.endsAt == 3600 and info.channelEndsAt == nil)
			expect(w.pendingTimers() == 1 and w.controller:runCount() == 1)
			expect(w.kinds(P1)[1] == "started")
		end,
	},
	{
		name = "start is refused for every unmet precondition",
		run = function(subject)
			local w = newWorld(subject)
			w.give(P1, "Wood", 1)
			expect(w.controller:start(P1).code == "not_empty")
			w.inv[P1].Wood = nil
			w.advance(2)
			w.slots[P1] = { head = "LeatherCap" }
			expect(w.controller:start(P1).code == "worn_equipment")
			w.slots[P1] = {}
			w.advance(2)
			w.loaded[P1] = false
			expect(w.controller:start(P1).code == "not_loaded")
			w.loaded[P1] = true
			w.advance(2)
			w.alive[P1] = false
			expect(w.controller:start(P1).code == "dead")
			w.alive[P1] = true
			w.advance(2)
			expect(w.controller:start(P1).ok)
			w.advance(2)
			expect(w.controller:start(P1).code == "already_running")
			expect(w.controller:runCount() == 1)
		end,
	},
	{
		name = "with CARRY_GEAR (a realm) gear and worn pieces do not block a start or the extraction",
		run = function(subject)
			local w = newWorld(subject)
			w.config.CARRY_GEAR = true
			w.give(P1, "Wood", 1)
			w.slots[P1] = { head = "LeatherCap" }
			expect(w.controller:start(P1).ok)
			w.advance(2)
			expect(w.controller:requestExtract(P1).ok)
		end,
	},
	{
		name = "a missing starter tool does not block a start, only extra items do",
		run = function(subject)
			local w = newWorld(subject)
			w.inv[P1] = {}
			expect(w.controller:start(P1).ok)
		end,
	},
	{
		name = "requests inside the cooldown are refused",
		run = function(subject)
			local w = newWorld(subject)
			expect(w.controller:start(P1).ok)
			expect(w.controller:requestExtract(P1).code == "cooldown")
			w.advance(1)
			expect(w.controller:requestExtract(P1).ok)
		end,
	},
	{
		name = "extraction: channel, then all run loot moves into the test stash and the run ends",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 3)
			w.give(P1, "Herb", 2)
			local before = w.sum(P1)
			expect(w.controller:requestExtract(P1).ok)
			expect(w.controller:info(P1).channelEndsAt == w.now + 5)
			w.advance(4.9)
			expect(w.inv[P1].Wood == 3, "nothing moves before the channel ends")
			w.advance(0.2)
			expect(w.inv[P1].Wood == nil and w.inv[P1].Herb == nil, "run loot left the inventory")
			expect(w.inv[P1].OldSword == 1 and w.inv[P1].StoneAxe == 1, "starter kit stays")
			expect(w.realStash:totals(P1).Wood == 3 and w.realStash:totals(P1).Herb == 2)
			expect(sameCounts(w.sum(P1), before), "conservation across inventory and stash")
			expect(w.controller:runCount() == 0 and w.pendingTimers() == 0)
			local note = w.notes[#w.notes]
			expect(note.kind == "extracted" and note.data.testStash == true)
		end,
	},
	{
		name = "loot picked up during the channel is included, the read happens at the end",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 1)
			expect(w.controller:requestExtract(P1).ok)
			w.advance(2)
			w.give(P1, "Wood", 4)
			w.advance(4)
			expect(w.realStash:totals(P1).Wood == 5)
		end,
	},
	{
		name = "a second extract request while channelling is refused and nothing doubles",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 2)
			expect(w.controller:requestExtract(P1).ok)
			w.advance(1.5)
			expect(w.controller:requestExtract(P1).code == "channelling")
			w.advance(10)
			expect(w.realStash:count() == 1 and w.realStash:totals(P1).Wood == 2)
			w.advance(2)
			expect(w.controller:requestExtract(P1).code == "no_run")
			expect(w.realStash:count() == 1)
		end,
	},
	{
		name = "extract is refused outside the zone and cancelled when the player walks out",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 2)
			w.inRange[P1] = false
			expect(w.controller:requestExtract(P1).code == "out_of_range")
			w.inRange[P1] = true
			w.advance(2)
			expect(w.controller:requestExtract(P1).ok)
			w.advance(1)
			w.inRange[P1] = false
			w.advance(1)
			expect(w.count("extract_cancelled") == 1)
			expect(w.controller:info(P1).channelEndsAt == nil and w.inv[P1].Wood == 2)
			w.advance(10)
			expect(w.realStash:count() == 0, "a cancelled channel never completes")
			w.inRange[P1] = true
			expect(w.controller:requestExtract(P1).ok, "can try again")
		end,
	},
	{
		name = "extraction with nothing but the starter kit is cancelled and the run stays",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			expect(w.controller:requestExtract(P1).ok)
			w.advance(6)
			expect(w.count("extract_cancelled") == 1)
			expect(w.controller:info(P1).state == "Deployed" and w.realStash:count() == 0)
			w.give(P1, "Wood", 1)
			w.advance(2)
			w.extractFully(P1)
			expect(w.realStash:totals(P1).Wood == 1)
		end,
	},
	{
		name = "death before extraction: markDead ends the run, the controller drains nothing",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 3)
			w.alive[P1] = false
			expect(w.controller:markDead(P1).ok)
			expect(w.count("dead") == 1 and w.controller:runCount() == 0 and w.pendingTimers() == 0)
			expect(w.notes[#w.notes].data.runId ~= nil, "names the run")
			expect(w.notes[#w.notes].data.timedOut == false, "not the run clock")
			expect(w.inv[P1].Wood == 3, "the death hook, not the run, drains the inventory")
			expect(w.realStash:count() == 0)
			expect(w.controller:requestExtract(P1).code == "no_run")
		end,
	},
	{
		name = "death during the channel stops it without moving anything",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 3)
			expect(w.controller:requestExtract(P1).ok)
			w.advance(2)
			w.alive[P1] = false
			w.advance(1)
			expect(w.controller:info(P1).channelEndsAt == nil)
			expect(w.controller:markDead(P1).ok)
			w.advance(10)
			expect(w.realStash:count() == 0 and w.inv[P1].Wood == 3 and w.count("extracted") == 0)
		end,
	},
	{
		name = "death after a finished extraction is a no-op: no dead notice, stash unchanged",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 3)
			w.extractFully(P1)
			expect(w.controller:markDead(P1).code == "no_run")
			expect(w.count("dead") == 0 and w.realStash:totals(P1).Wood == 3)
		end,
	},
	{
		name = "partial removal in the stash is rolled back, the run is discarded and items stay",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 3)
			w.give(P1, "Herb", 2)
			local before = w.sum(P1)
			w.failRemoveOn = "Wood"
			w.extractFully(P1)
			expect(w.count("extract_rejected") == 1)
			expect(w.controller:runCount() == 0 and w.pendingTimers() == 0)
			expect(w.inv[P1].Wood == 3 and w.inv[P1].Herb == 2 and w.realStash:count() == 0)
			expect(sameCounts(w.sum(P1), before))
			w.failRemoveOn = nil
			w.advance(2)
			expect(w.controller:start(P1).code == "not_empty", "must clear the inventory before a new run")
		end,
	},
	{
		name = "a throwing inventory port still ends in a definite rejection",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 3)
			w.throwRemoveOn = "Wood"
			w.extractFully(P1)
			expect(w.count("extract_rejected") == 1 and w.inv[P1].Wood == 3)
			expect(w.controller:runCount() == 0)
		end,
	},
	{
		name = "an unknown grant keeps the run pending, blocks the timeout kill and a retry completes",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 3)
			w.grantMode = "unknown"
			w.extractFully(P1)
			expect(w.count("extract_pending") == 1 and w.controller:runCount() == 1)
			w.advance(3600)
			expect(#w.killed == 0, "no kill while a grant is pending")
			w.grantMode = "real"
			local res = w.controller:requestExtract(P1)
			expect(res.ok, tostring(res.code))
			expect(w.realStash:totals(P1).Wood == 3 and w.controller:runCount() == 0)
		end,
	},
	{
		name = "timeout is executed through the kill port, then the death path ends the run",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 2)
			w.advance(3597)
			expect(#w.killed == 0)
			w.advance(3)
			expect(#w.killed == 1 and w.killed[1] == P1)
			expect(w.count("dead") == 1 and w.controller:runCount() == 0)
			expect(w.inv[P1].Wood == 2, "the controller itself drained nothing")
		end,
	},
	{
		name = "leaving cancels timers, drops the run and forgets the stash entry",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 2)
			w.extractFully(P1)
			startRun(w, P1)
			w.give(P1, "Herb", 1)
			expect(w.controller:requestExtract(P1).ok)
			w.advance(1)
			w.controller:onLeave(P1)
			expect(w.controller:runCount() == 0 and w.pendingTimers() == 0)
			expect(w.realStash:count() == 0)
			w.advance(4000)
			expect(#w.killed == 0 and w.count("dead") == 0)
			expect(w.controller:info(P1) == nil)
		end,
	},
	{
		name = "a second run after an extraction gets a new run id and its own stash entry",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 2)
			w.extractFully(P1)
			local first = w.notes[#w.notes].data.runId
			startRun(w, P1)
			w.give(P1, "Herb", 4)
			w.extractFully(P1)
			local second = w.notes[#w.notes].data.runId
			expect(first ~= second and w.realStash:count() == 2)
			expect(w.realStash:totals(P1).Wood == 2 and w.realStash:totals(P1).Herb == 4)
		end,
	},
	{
		name = "two players run independently and a leave only affects its own player",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			startRun(w, P2)
			w.give(P1, "Wood", 2)
			w.give(P2, "Herb", 3)
			w.extractFully(P1)
			expect(w.controller:info(P2).state == "Deployed")
			w.controller:onLeave(P2)
			expect(w.realStash:totals(P1).Wood == 2 and w.controller:runCount() == 0)
			expect(w.inv[P2].Herb == 3)
		end,
	},
	{
		name = "a failing kill is announced and retried, and extraction is refused after the timeout",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 2)
			w.killThrows = true
			w.advance(3598)
			expect(w.count("timeout_kill_failed") == 1, "the failure must be announced")
			expect(w.controller:requestExtract(P1).code == "expired", "no extraction after the clock ran out")
			w.advance(1)
			expect(w.count("timeout_kill_failed") >= 3, "the kill is retried")
			w.killThrows = false
			w.advance(1)
			expect(
				#w.killed >= 1 and w.count("dead") == 1 and w.controller:runCount() == 0,
				"retry ends the run"
			)
			expect(w.inv[P1].Wood == 2 and w.realStash:count() == 0)
		end,
	},
	{
		name = "a channel running into the timeout never extracts",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 2)
			w.killThrows = true
			w.advance(3595)
			expect(w.controller:requestExtract(P1).ok)
			w.advance(20)
			expect(w.realStash:count() == 0 and w.inv[P1].Wood == 2, "expired run never extracts")
			expect(#w.killed == 0)
		end,
	},
	{
		name = "a throwing player probe cancels the channel instead of sticking",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.give(P1, "Wood", 2)
			expect(w.controller:requestExtract(P1).ok)
			w.aliveThrows = true
			w.advance(1)
			expect(w.count("extract_cancelled") == 1 and w.controller:info(P1).channelEndsAt == nil)
			w.aliveThrows = false
			w.advance(2)
			expect(w.controller:requestExtract(P1).ok, "a new channel can start")
		end,
	},
	{
		name = "leaving clears the request cooldown of that player",
		run = function(subject)
			local w = newWorld(subject)
			expect(w.controller:start(P1).ok)
			w.controller:onLeave(P1)
			expect(w.controller:start(P1).ok, "no stale cooldown after a rejoin")
		end,
	},
	{
		name = "conservation holds for several loot sets",
		run = function(subject)
			local sets = {
				{ Wood = 1 },
				{ Wood = 7, Herb = 3, Stone = 9 },
				{ OldSword = 2 },
				{ HealingSalve = 1, Herb = 1 },
			}
			for _, set in ipairs(sets) do
				local w = newWorld(subject)
				startRun(w, P1)
				for itemId, qty in pairs(set) do
					w.give(P1, itemId, qty)
				end
				local before = w.sum(P1)
				w.extractFully(P1)
				expect(sameCounts(w.sum(P1), before))
				expect(w.inv[P1].OldSword == 1 and w.inv[P1].StoneAxe == 1 and w.inv[P1].StonePickaxe == 1)
			end
		end,
	},
	{
		name = "abort: ten unharmed seconds end the run once, nothing reaches the stash and no timer stays",
		run = function(subject)
			expect(subject.ExpeditionConfig.ABORT_CHANNEL_SECONDS == 10)
			expect(subject.ExpeditionConfig.ABORT_DAMAGE_LOCK_SECONDS == 10)
			local w = newWorld(subject)
			startRun(w, P1)
			local runId = w.controller:info(P1).runId
			w.give(P1, "Wood", 5)
			expect(w.controller:requestAbort(P1).ok)
			expect(w.controller:info(P1).abortEndsAt == w.now + 10)
			w.advance(6)
			expect(w.controller:requestAbort(P1).ok, "repeating is accepted")
			expect(w.count("abort_started") == 1, "but restarts nothing")
			w.advance(3.9)
			expect(w.count("aborted") == 0 and w.controller:info(P1) ~= nil, "not early")
			w.advance(0.1)
			expect(w.count("aborted") == 1 and w.controller:info(P1) == nil, "on time")
			expect(w.notes[#w.notes].data.runId == runId, "the notice names the run: its worn gear is packed")
			expect(w.realStash:count() == 0, "the ledger never reaches the stash")
			expect(w.pendingTimers() == 0, "no timer left")
			expect(w.controller:requestExtract(P1).code == "no_run", "no extraction after the commit")
			expect(w.controller:requestAbort(P1).code == "no_run")
			expect(w.controller:markDead(P1).code == "no_run", "a later death reports nothing")
			w.advance(4000)
			expect(w.count("aborted") == 1 and w.count("dead") == 0 and #w.killed == 0)
		end,
	},
	{
		name = "abort: damage cancels it and locks it for ten seconds",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			expect(w.controller:requestAbort(P1).ok)
			w.advance(9)
			w.controller:noteDamage(P1)
			expect(w.count("abort_cancelled") == 1 and w.notes[#w.notes].data.reason == "damage")
			expect(w.controller:info(P1).abortEndsAt == nil)
			w.advance(9.9)
			expect(w.controller:requestAbort(P1).code == "in_combat", "still locked")
			expect(w.count("aborted") == 0, "the old channel never commits")
			w.advance(0.1)
			expect(w.controller:requestAbort(P1).ok, "unlocked after ten seconds")
			w.controller:noteDamage(P2)
			w.advance(10)
			expect(w.count("aborted") == 1, "damage of another player does not matter")
		end,
	},
	{
		name = "abort: a cancel keeps the run and a new channel takes the full time",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			w.controller:cancelAbort(P1)
			expect(w.count("abort_cancelled") == 0, "nothing to cancel")
			expect(w.controller:requestAbort(P1).ok)
			w.advance(9)
			w.controller:cancelAbort(P1)
			w.controller:cancelAbort(P1)
			expect(w.count("abort_cancelled") == 1)
			expect(w.controller:requestAbort(P1).ok, "allowed again at once")
			w.advance(9.9)
			expect(w.count("aborted") == 0 and w.controller:info(P1) ~= nil)
			w.advance(0.1)
			expect(w.count("aborted") == 1)
		end,
	},
	{
		name = "abort: death, leave and the run timeout end the channel without an abort",
		run = function(subject)
			for _, ending in ipairs({ "death", "leave", "timeout", "unseen death", "probe error" }) do
				local w = newWorld(subject)
				startRun(w, P1)
				if ending == "timeout" then
					w.advance(3590)
				end
				expect(w.controller:requestAbort(P1).ok, ending)
				w.advance(5)
				if ending == "death" then
					w.controller:markDead(P1)
				elseif ending == "leave" then
					w.controller:onLeave(P1)
				elseif ending == "unseen death" then
					w.alive[P1] = false
				elseif ending == "probe error" then
					w.aliveThrows = true
				end
				w.advance(20)
				expect(w.count("aborted") == 0, ending .. ": no abort")
				if ending == "unseen death" or ending == "probe error" then
					expect(w.count("abort_cancelled") == 1 and w.controller:info(P1) ~= nil, ending)
				else
					expect(w.controller:info(P1) == nil and w.pendingTimers() == 0, ending)
				end
			end
		end,
	},
	{
		name = "abort: a channel never commits a later run of the same player",
		run = function(subject)
			local w = newWorld(subject)
			startRun(w, P1)
			expect(w.controller:requestAbort(P1).ok)
			w.advance(5)
			w.controller:markDead(P1)
			startRun(w, P1)
			w.advance(20)
			expect(w.count("aborted") == 0 and w.controller:info(P1) ~= nil)
			expect(w.controller:requestAbort(P1).ok, "damage of the old run does not lock the new one")
		end,
	},
	{
		name = "abort and extraction exclude each other; no run, death and a pending grant refuse",
		run = function(subject)
			local w = newWorld(subject)
			expect(w.controller:requestAbort(P1).code == "no_run")
			startRun(w, P1)
			w.give(P1, "Wood", 2)
			w.alive[P1] = false
			expect(w.controller:requestAbort(P1).code == "dead")
			w.alive[P1] = true
			expect(w.controller:requestAbort(P1).ok)
			expect(w.controller:requestExtract(P1).code == "aborting")
			w.controller:cancelAbort(P1)
			w.advance(2)
			w.grantMode = "unknown"
			expect(w.controller:requestExtract(P1).ok)
			expect(w.controller:requestAbort(P1).code == "channelling")
			w.advance(6)
			expect(w.count("extract_pending") == 1)
			expect(w.controller:requestAbort(P1).code == "grant_pending", "the loot may have landed already")
			w.grantMode = "real"
			w.advance(2)
			expect(w.controller:requestExtract(P1).ok)
			expect(w.count("extracted") == 1 and w.realStash:totals(P1).Wood == 2)
		end,
	},
	{
		name = "live tuning: run timeout and extract channel are read once at start and frozen for the run",
		run = function(w0)
			local reads = {}
			local limits = { timeoutSeconds = 600, extractChannelSeconds = 2 }
			local w = newWorld(w0, {
				runLimits = function(player)
					table.insert(reads, player)
					return limits
				end,
			})
			expect(#reads == 0, "nothing is read before a run starts")
			startRun(w, P1)
			expect(#reads == 1 and reads[1] == P1, "read once, for the starting player")
			local startedAt = nil
			for _, n in ipairs(w.notes) do
				if n.kind == "started" then
					startedAt = n.data.endsAt
				end
			end
			expect(startedAt == w.now - 2 + 600, "endsAt uses the tuned 600 s, got " .. tostring(startedAt))
			-- a later change does not touch the running run
			limits = { timeoutSeconds = 100, extractChannelSeconds = 40 }
			w.give(P1, "Wood", 2)
			w.controller:requestExtract(P1)
			w.advance(1.9)
			expect(w.count("extracted") == 0, "channel not over at 1.9 s")
			w.advance(0.2)
			expect(w.count("extracted") == 1, "channel of 2 s completed the extraction")
			expect(#reads == 1, "no second read during the run")
			-- the second player and run get the new values
			startRun(w, P2)
			expect(#reads == 2 and reads[2] == P2)
			w.advance(97)
			expect(#w.killed == 0, "the 100 s run is still alive at 99 s")
			w.advance(2)
			expect(#w.killed == 1 and w.killed[1] == P2, "killed by the new 100 s timeout")
		end,
	},
	{
		name = "live tuning: a failing or nonsensical runLimits port keeps the config values",
		run = function(w0)
			for _, answer in ipairs({ "boom", "table-bad", "nil" }) do
				local w = newWorld(w0, {
					runLimits = function()
						if answer == "boom" then
							error("config down")
						elseif answer == "table-bad" then
							return { timeoutSeconds = -5, extractChannelSeconds = "x" }
						end
						return nil
					end,
				})
				startRun(w, P1)
				w.give(P1, "Wood", 2)
				w.controller:requestExtract(P1)
				w.advance(4.9)
				expect(w.count("extracted") == 0, answer .. ": default 5 s channel")
				w.advance(0.2)
				expect(w.count("extracted") == 1, answer .. ": extracted after 5 s")
			end
		end,
	},
}

return cases
