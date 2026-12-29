--!strict
-- Shared TEST-ONLY helpers for the transaction suites (issue #12). Moved unchanged out of
-- TransactionJournalCases (fake session store) and TransactionReconcilerCases (execute, lookupFor).
-- The fake store imitates the session semantics of the adopted store module (ownership + load count
-- fence, a save that lands later and stores the LIVE data table of that moment). FAKE-LEVEL only.

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function snapshot(value: any): string
	if type(value) ~= "table" then
		return type(value) .. ":" .. tostring(value)
	end
	local parts = {}
	for k, v in pairs(value) do
		table.insert(parts, tostring(k) .. "=" .. snapshot(v))
	end
	table.sort(parts)
	return "{" .. table.concat(parts, ",") .. "}"
end

-- Fake store -----------------------------------------------------------------------------------

local function newStore(counts: any?): any
	return { count = 0, owner = nil, data = { Value = { revision = 0, counts = counts or {} } } }
end

-- Loads the profile: takes ownership and raises the load count (a steal when another one held it).
local function open(store: any): any
	local session: any = {
		state = "Ready",
		saveAllowed = true,
		active = true,
		queued = 0, -- requested saves that have neither landed nor been lost
		requests = 0,
		reads = 0,
		faults = {}, -- consumed one per read: a full readUncached result, or "throw"
		beforeRead = nil, -- hook before the snapshot
		afterRead = nil, -- hook after the snapshot, before the caller sees it ("during the yield")
		onRequest = nil,
		yields = false,
	}
	store.count += 1
	store.owner = session
	session.epoch = store.count
	session.live = deepCopy(store.data)
	session.port = {
		loadState = function(): any
			return session.state
		end,
		canSave = function(): any
			return session.saveAllowed
		end,
		isActive = function(): any
			return session.active
		end,
		heldEpoch = function(): any
			return session.epoch
		end,
		data = function(): any
			return session.live
		end,
		requestSave = function()
			session.requests += 1
			session.queued += 1
			if session.onRequest then
				session.onRequest()
			end
		end,
		readUncached = function(): any
			session.reads += 1
			if session.beforeRead then
				session.beforeRead(session.reads)
			end
			local result: any = {
				ok = true,
				data = deepCopy(store.data),
				sessionLoadCount = store.count,
				ownerMatches = store.owner == session,
			}
			local fault = table.remove(session.faults, 1)
			if fault == "throw" then
				error("read failed")
			elseif fault then
				result = fault
			end
			if session.afterRead then
				session.afterRead(session.reads)
			end
			if session.yields then
				coroutine.yield("read")
			end
			return result
		end,
	}
	return session
end

-- One queued save reaches the store: the fence first, then the LIVE table of this moment.
local function land(store: any, session: any): boolean
	assert(session.queued > 0, "no save queued")
	session.queued -= 1
	if store.owner ~= session or store.count ~= session.epoch then
		return false
	end
	store.data = deepCopy(session.live)
	return true
end

local function lose(session: any)
	assert(session.queued > 0, "no save queued")
	session.queued -= 1
end

local function release(store: any, session: any)
	session.queued += 1
	land(store, session)
	if store.owner == session then
		store.owner = nil
	end
	session.active = false
end

-- Executes a plan's core actions on the held profile and the commit-point store, then saves.
-- Executor results are NOT fed back into the planner (no ack from no-pending-entry).
local function execute(s: any, F: any, p: any, store: any, planned: any): { any }
	local core = s.core
	local results = {}
	for _, a in ipairs(planned.actions) do
		if a.type == "apply-entry" then
			table.insert(results, core.resolvePending(p.held.section, p.held.value, a.args))
		elseif a.type == "release-entry" then
			table.insert(results, core.settlePending(p.held.section, p.held.value, a.args))
		elseif a.type == "abort-entry" then
			F.updateRecord(store, a.transform.txId, a.transform)
		end
		local last = results[#results]
		if (a.type == "apply-entry" or a.type == "release-entry") and last.ok and not last.replayed then
			p.held.section, p.held.value = last.section, last.value
		end
	end
	return results
end

local function lookupFor(F: any, store: any, txId: string, terms: any, pk: string): any
	local record = F.readRecord(store, txId)
	if record == nil then
		return { status = "not-found" }
	end
	return {
		status = "found",
		state = record.state,
		terms = if record.termsHash ~= nil then terms else nil,
		participantKey = pk,
		epoch = 1,
	}
end

return {
	deepCopy = deepCopy,
	snapshot = snapshot,
	newStore = newStore,
	open = open,
	land = land,
	lose = lose,
	release = release,
	execute = execute,
	lookupFor = lookupFor,
}
