--!strict
-- Tests for the mandatory pre-save guard of the vendored store module (src/server/ProfileStore.luau,
-- ADR 0019 patch 4; issue #12, UNWIRED). The REAL module runs on the fake server of
-- ProfileStoreFixture. Lune evidence only: no Studio, no real DataStore, no real `task` scheduler.
-- Subject: { loadStore(environment) -> module, envelope = the ProfileEnvelope cases' subject }.
type Case = { name: string, run: (any) -> () }

local Fixture = require("./ProfileStoreFixture")
local Helpers = require("./TransactionTestHelpers")

local KEY = "p_1"
local deepCopy = Helpers.deepCopy
local snapshot = Helpers.snapshot

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "PS-guard " .. name, run = run })
end

local function expect(got: any, want: any, label: string)
	if got ~= want then
		error(label .. ": expected " .. tostring(want) .. ", got " .. tostring(got), 2)
	end
end

-- Data with `bad = true` is refused.
local function testGuard(data: any): any
	if data.bad then
		return { ok = false, code = "bad-data", detail = "bad is set" }
	end
	return { ok = true }
end

local function startSession(sched: any, server: any, params: any?): any
	local profile = sched.run(function(): any
		return server.store:StartSessionAsync(KEY, params)
	end)
	assert(profile ~= nil, "session started")
	sched.drain()
	return profile
end

-- Records every OnSaveRefused of the profile.
local function refusals(profile: any): { any }
	local list: { any } = {}
	profile.OnSaveRefused:Connect(function(code: any, detail: any)
		table.insert(list, { code = code, detail = detail })
	end)
	return list
end

-- One server with a held session whose stored data is { coins = 1 }.
local function world(s: any): any
	local sched, backend = Fixture.newScheduler(), {}
	local server = Fixture.newServer(s, sched, backend, "job-a", { coins = 1 })
	server.guard = testGuard
	local profile = startSession(sched, server)
	profile.UserIds = { 7 }
	profile.RobloxMetaData = { tag = "new" }
	return {
		sched = sched,
		backend = backend,
		server = server,
		profile = profile,
		refused = refusals(profile),
	}
end

local function stored(w: any): any
	return w.backend[KEY]
end

local function expectFreeLock(w: any)
	expect(stored(w).MetaData.ActiveSession, nil, "lock freed")
end

-- What a refused save must leave alone.
local function content(w: any): string
	local record = stored(w)
	return snapshot({
		data = record.Data,
		meta = record.RobloxMetaData or {},
		users = record.UserIds or {},
		updates = record.GlobalUpdates,
	})
end

-- Runs `save` once with valid and once with invalid data. A release must free the lock.
local function bothWays(s: any, release: boolean, save: (w: any) -> ())
	for _, bad in ipairs({ false, true }) do
		local w = world(s)
		w.profile.Data.coins = 2
		w.profile.Data.bad = if bad then true else nil
		local before, updates = content(w), w.server.updates
		w.sched.now += 3
		save(w)
		w.sched.drain()
		expect(w.server.updates, updates + 1, "exactly one write")
		if bad then
			expect(content(w), before, "stored content unchanged")
			expect(#w.refused, 1, "one refusal")
			expect(w.refused[1].code, "bad-data", "code")
			expect(w.refused[1].detail, "bad is set", "detail")
			expect(#w.server.warnings, 1, "one warning")
			expect(w.profile.LastSavedData.coins, 1, "LastSavedData is what is stored")
		else
			expect(stored(w).Data.coins, 2, "stored")
			expect(stored(w).RobloxMetaData.tag, "new", "meta data")
			expect(stored(w).UserIds[1], 7, "user ids")
			expect(#w.refused, 0, "no refusal")
		end
		expect(w.server.module.IsCriticalState, false, "no error state")
		if release then
			expectFreeLock(w)
			expect(w.profile:IsActive(), false, "released")
			local other = Fixture.newServer(s, w.sched, w.backend, "job-b", { coins = 0 })
			local joined = startSession(w.sched, other)
			expect(joined.Data.coins, if bad then 1 else 2, "another server joins")
		else
			assert(stored(w).MetaData.ActiveSession ~= nil, "lock kept")
			assert(stored(w).MetaData.LastUpdate >= Fixture.T0 + 3, "LastUpdate still advances")
			expect(w.profile:IsActive(), true, "still held")
		end
	end
end

add("New refuses a missing or non-function guard", function(s)
	local w = world(s)
	for _, guard in ipairs({ false :: any, 5, "x", { ok = true } }) do
		for _, value in ipairs({ guard, nil }) do
			local ok, message = pcall(w.server.module.New, "Other", {}, value)
			expect(ok, false, "refused")
			assert(string.find(tostring(message), "check_save", 1, true), tostring(message))
		end
	end
	expect((pcall(w.server.module.New, "Other", {}, testGuard)), true, "a function is accepted")
end)

add("autosave from Heartbeat", function(s)
	bothWays(s, false, function(w)
		w.server.module.SetConstant("AUTO_SAVE_PERIOD", 10)
		w.sched.now += 8 -- past the half period of a fresh profile, one autosave slot
		w.server.heartbeat()
	end)
end)

add("Save()", function(s)
	bothWays(s, false, function(w)
		w.profile:Save()
	end)
end)

add("EndSession: one write, the lock is freed and another server joins", function(s)
	bothWays(s, true, function(w)
		w.profile:EndSession()
	end)
end)

add("BindToClose releases and returns", function(s)
	bothWays(s, true, function(w)
		assert(w.server.onClose, "hook captured")
		w.sched.run(w.server.onClose)
	end)
end)

add("force-load: the save and the hand-over release are both checked", function(s)
	for _, bad in ipairs({ false, true }) do
		local w = world(s)
		w.profile.Data.coins = 2
		w.profile.Data.bad = if bad then true else nil
		local before = content(w)
		local other = Fixture.newServer(s, w.sched, w.backend, "job-b", { coins = 0 })
		local joined: any = nil
		w.sched.task.spawn(function()
			joined = other.store:StartSessionAsync(KEY)
		end)
		w.profile:Save()
		w.sched.drain()
		assert(joined ~= nil, "handed over")
		expect(w.profile:IsActive(), false, "released")
		expect(joined.SessionLoadCount, 2, "second session")
		expect(joined.Data.coins, if bad then 1 else 2, "data")
		if bad then
			expect(content(w), before, "stored content unchanged")
			expect(#w.refused, 2, "one refusal per save")
		else
			expect(#w.refused, 0, "no refusal")
		end
	end
end)

add("data that turns invalid while the save is queued is refused", function(s)
	local w = world(s)
	w.server.holdWrites = true
	w.profile.Data.coins = 2
	w.profile:Save()
	w.sched.drain()
	w.profile.Data.bad = true
	local before = content(w)
	w.server.releaseWrites()
	expect(content(w), before, "stored content unchanged")
	expect(#w.refused, 1, "refused")
end)

add("repaired data lands on the next save", function(s)
	local w = world(s)
	w.profile.Data.coins = 2
	w.profile.Data.bad = true
	w.profile:Save()
	w.sched.drain()
	expect(stored(w).Data.coins, 1, "refused")
	w.profile.Data.bad = nil
	w.profile:Save()
	w.sched.drain()
	expect(stored(w).Data.coins, 2, "stored")
	expect(#w.refused, 1, "one refusal")
end)

add("a guard that raises, yields or answers junk refuses, also on release", function(s)
	local function yields(): any
		coroutine.yield()
		return { ok = true }
	end
	local rows: { { any } } = {
		{
			"guard-error",
			function()
				error("boom")
			end,
		},
		{
			"guard-error",
			function()
				error({})
			end,
		},
		{ "guard-yielded", yields },
		{ "guard-bad-answer", function() end },
		{
			"guard-bad-answer",
			function()
				return true
			end,
		},
		{
			"guard-bad-answer",
			function()
				return "ok"
			end,
		},
		{
			"guard-refused",
			function()
				return {}
			end,
		},
		{
			"guard-refused",
			function()
				return { ok = "true" }
			end,
		},
		{
			"guard-refused",
			function()
				return { ok = 1 }
			end,
		},
		{
			"guard-error",
			function()
				return setmetatable({}, {
					__index = function()
						error("index")
					end,
				})
			end,
		},
	}
	for i, row in ipairs(rows) do
		local w = world(s)
		w.server.guard = row[2]
		w.profile.Data.coins = 2
		local before = content(w)
		w.profile:Save()
		w.sched.drain()
		w.profile:EndSession()
		w.sched.drain()
		expect(content(w), before, "row " .. i .. " stored content")
		expect(#w.refused, 2, "row " .. i .. " refusals")
		expect(w.refused[1].code, row[1], "row " .. i .. " code")
		expectFreeLock(w)
		expect(next(w.server.module.Test().UpdateQueue), nil, "row " .. i .. " queue")
	end
end)

add("a transform that runs twice reports only what its last run did", function(s)
	-- Refused first, valid in the second run.
	local w = world(s)
	w.profile.Data.coins = 2
	w.profile.Data.bad = true
	w.server.rerun = function()
		w.profile.Data.bad = nil
	end
	w.profile:Save()
	w.sched.drain()
	expect(stored(w).Data.coins, 2, "second run stored")
	expect(#w.refused, 0, "no refusal")

	-- Valid first, refused in the second run.
	w = world(s)
	w.profile.Data.coins = 2
	w.server.rerun = function()
		w.profile.Data.bad = true
	end
	w.profile:Save()
	w.sched.drain()
	expect(stored(w).Data.coins, 1, "the result of the first run is not stored")
	expect(#w.refused, 1, "refusal")

	-- Refused first; in the second run the session is no longer ours.
	w = world(s)
	w.profile.Data.bad = true
	w.server.rerun = function()
		stored(w).MetaData.SessionLoadCount += 1
	end
	w.profile:Save()
	w.sched.drain()
	expect(#w.refused, 0, "a run that does not own the session refuses nothing")
	expect(w.profile:IsActive(), false, "displaced")
end)

add("a failed write is retried; the refusal is reported once", function(s)
	local w = world(s)
	w.profile.Data.bad = true
	local before = content(w)
	w.server.writeFault = "before"
	w.profile:Save()
	w.sched.drain()
	expect(#w.refused, 0, "nothing reached the store")
	local updates = w.server.updates
	w.server.writeFault = "before"
	w.profile:EndSession()
	w.sched.drain()
	expect(w.server.updates, updates + 2, "one retry")
	expect(content(w), before, "stored content unchanged")
	expect(#w.refused, 1, "one refusal")
	expectFreeLock(w)
end)

add("a processed message survives a refused save and clears with the next good one", function(s)
	local w = world(s)
	local handled = 0
	w.profile:MessageHandler(function(_: any, processed: () -> ())
		handled += 1
		processed()
	end)
	expect(
		w.sched.run(function(): any
			return w.server.store:MessageAsync(KEY, { gift = 1 })
		end),
		true,
		"sent"
	)
	w.sched.drain()
	expect(handled, 1, "delivered")
	expect(#stored(w).GlobalUpdates[2], 1, "still queued")
	w.profile.Data.bad = true
	w.profile:Save()
	w.sched.drain()
	expect(#w.refused, 1, "refused")
	expect(#stored(w).GlobalUpdates[2], 1, "queue kept")
	w.profile.Data.bad = nil
	w.profile:Save()
	w.sched.drain()
	expect(#stored(w).GlobalUpdates[2], 0, "cleared")
	expect(handled, 1, "not delivered again")
end)

add("Data that is not a table is refused and the release still frees the lock", function(s)
	local w = world(s)
	local before = content(w)
	for _, value in ipairs({ false :: any, "x", 5 }) do
		w.profile.Data = value
		w.profile:Save()
		w.sched.drain()
	end
	w.profile.Data = nil
	w.profile:EndSession()
	w.sched.drain()
	expect(content(w), before, "stored content unchanged")
	expect(#w.refused, 4, "refusals")
	expect(w.refused[1].code, "not-a-table", "code")
	expectFreeLock(w)
end)

local function viewProfile(w: any): any
	return w.sched.run(function(): any
		return w.server.store:GetAsync(KEY)
	end)
end

add("SetAsync writes a copy of the checked data", function(s)
	local w = world(s)
	local view = viewProfile(w)
	view.Data.coins = 5
	w.server.holdWrites = true
	w.sched.task.spawn(function()
		view:SetAsync()
	end)
	w.sched.drain()
	view.Data.coins = 9
	w.server.releaseWrites()
	expect(stored(w).Data.coins, 5, "the checked state")
end)

add("a refused SetAsync raises, writes nothing and does not hold up the shutdown", function(s)
	local w = world(s)
	w.sched.run(function()
		w.profile:EndSession()
	end)
	w.sched.drain()
	local view = viewProfile(w)
	local before, updates = snapshot(stored(w)), w.server.updates
	for _, value in ipairs({ { bad = true } :: any, "x" }) do
		view.Data = value
		local ok, message: any = true, nil
		w.sched.run(function()
			ok, message = pcall(view.SetAsync, view)
		end)
		w.sched.drain()
		expect(ok, false, "raises")
		assert(string.find(tostring(message), "Save refused", 1, true), tostring(message))
	end
	expect(w.server.updates, updates, "no write")
	expect(snapshot(stored(w)), before, "record unchanged")
	expect(w.server.module.Test().ActiveProfileSaveJobs, 0, "no job")
	w.sched.run(w.server.onClose) -- deadlocks here when a save job was left counted
end)

-- The real envelope check as the guard -------------------------------------------------------

local function envelopeFor(s: any): any
	local e = s.envelope
	local ids = 0
	return e.PE.new({
		campRecord = e.CR,
		settlement = e.Settlement,
		hideout = e.Hideout,
		core = e.core,
		items = e.IL,
		maxStack = function(itemId: string): number?
			local def = e.items[itemId]
			return if def then def.maxStack else nil
		end,
		newId = function(): string
			ids += 1
			return "item-" .. ids
		end,
		validateLegacy = e.validateLegacy,
		encode = e.encode,
	})
end

add("the real checkSave refuses NaN, a second item authority and a too large profile", function(s)
	local envelope = envelopeFor(s)
	local made = envelope.create()
	assert(made.ok, "create")
	local sched, backend = Fixture.newScheduler(), {}
	local server = Fixture.newServer(s, sched, backend, "job-a", made.profile)
	server.guard = envelope.checkSave
	local profile = startSession(sched, server)
	local refused = refusals(profile)
	local good = deepCopy(profile.Data)
	local before = snapshot(backend[KEY].Data)
	local rows: { { key: string, value: any, code: string } } = {
		{ key = "extra", value = 0 / 0, code = "not-storable" },
		{ key = "Inventory", value = {}, code = "second-item-authority" },
		{ key = "extra", value = string.rep("x", s.envelope.PE.MAX_BYTES), code = "too-large" },
	}
	for i, row in ipairs(rows) do
		profile.Data[row.key] = row.value
		profile:Save()
		sched.drain()
		expect(#refused, i, row.code .. " refused")
		expect(refused[i].code, row.code, "code")
		expect(snapshot(backend[KEY].Data), before, row.code .. " stored data")
		profile.Data = deepCopy(good)
	end
	profile.Data.extra = "fine"
	profile:EndSession()
	sched.drain()
	expect(backend[KEY].Data.extra, "fine", "the valid profile is stored")
	expect(#refused, 3, "no further refusal")
end)

return cases
