--!strict
-- Tests for src/server/JournalProfilePort.luau (issue #12, T04; UNWIRED). The REAL vendored store module
-- (src/server/ProfileStore.luau) runs in items mode under the real journal, core, ledger and reconciler.
-- FAKE: the DataStore (4 s read cache, UpdateAsync, deep copies in and out), the scheduler, `task`,
-- `os.clock`, `os.time` and the messaging service. Lune evidence only: no Studio, no real DataStore.
-- Subject: { loadStore(environment) -> module, port, journal, core, reconciler, IL, GridInventory,
--   EquipmentCore, ItemRules, getItem, read, listAll }.
type Case = { name: string, run: (any) -> () }

local Helpers = require("./TransactionTestHelpers")

local T0 = 1800000000
local KEY = "p_1"
local PORT_PATH = "src/server/JournalProfilePort.luau"
local deepCopy = Helpers.deepCopy
local snapshot = Helpers.snapshot

local cases: { Case } = {}
local function add(name: string, run: (any) -> ())
	table.insert(cases, { name = "JPP " .. name, run = run })
end

local function expect(got: any, want: any, label: string)
	if got ~= want then
		error(label .. ": expected " .. tostring(want) .. ", got " .. tostring(got), 2)
	end
end

-- Coroutine scheduler with a fake clock -------------------------------------------------------

local function newScheduler(): any
	local sched: any = { now = 0, waiting = {}, errors = {} }
	local function resume(thread: thread, ...: any)
		local ok, err = coroutine.resume(thread, ...)
		if not ok then
			table.insert(sched.errors, tostring(err))
		end
	end
	sched.resume = resume
	sched.task = {
		spawn = function(f: any, ...: any): thread
			local thread = if type(f) == "thread" then f else coroutine.create(f)
			resume(thread, ...)
			return thread
		end,
		wait = function(seconds: number?): number
			local due = sched.now + math.max(seconds or 0, 0.1)
			table.insert(sched.waiting, { due = due, thread = coroutine.running() })
			coroutine.yield()
			return 0
		end,
	}
	local function step(): boolean
		local first: number? = nil
		for i, item in ipairs(sched.waiting) do
			if first == nil or item.due < sched.waiting[first].due then
				first = i
			end
		end
		if first == nil then
			return false
		end
		local item = table.remove(sched.waiting, first) :: any
		sched.now = math.max(sched.now, item.due)
		-- A cancelled thread is never resumed again (as with task.cancel).
		if coroutine.status(item.thread) ~= "dead" then
			resume(item.thread)
		end
		return true
	end
	local function check()
		if #sched.errors > 0 then
			error(table.concat(sched.errors, "\n"), 0)
		end
	end
	-- Runs everything that waits for time. A held write does not wait for time.
	sched.drain = function()
		local steps = 0
		while step() do
			steps += 1
			assert(steps < 5000, "scheduler does not settle")
		end
		check()
	end
	-- Calls a yielding function and drives the scheduler until it returned.
	sched.run = function(fn: () -> ...any): ...any
		local results: any = nil
		resume(coroutine.create(function()
			results = table.pack(fn())
		end))
		local steps = 0
		while results == nil do
			check()
			assert(step(), "deadlock: the call waits for something that never happens")
			steps += 1
			assert(steps < 5000, "scheduler does not settle")
		end
		check()
		return table.unpack(results, 1, results.n)
	end
	return sched
end

-- One game server: its own module load, JobId and DataStore object (with its own read cache) ----

local function newServer(
	s: any,
	sched: any,
	backend: any,
	jobId: string,
	template: any,
	studioNoAccess: boolean?
): any
	local server: any = { reads = {}, updates = 0, cache = {}, held = {}, holdWrites = false }
	local function keyInfo(): any
		return { Version = "1" }
	end
	local dataStore = {
		GetAsync = function(_: any, key: string, options: any): (any, any)
			table.insert(server.reads, { key = key, useCache = if options then options.UseCache else nil })
			if server.onRead then
				server.onRead()
			end
			if not server.syncRead then
				sched.task.wait()
			end
			if server.readError then
				error(server.readError, 0)
			end
			local cached = server.cache[key]
			if not (options and options.UseCache == false) and cached and sched.now - cached.at < 4 then
				return deepCopy(cached.value), keyInfo()
			end
			local value = deepCopy(backend[key])
			server.cache[key] = { value = deepCopy(value), at = sched.now }
			return value, if value ~= nil then keyInfo() else nil
		end,
		UpdateAsync = function(_: any, key: string, transform: any): (any, any)
			server.updates += 1
			sched.task.wait()
			if server.holdWrites then
				table.insert(server.held, coroutine.running())
				coroutine.yield()
			end
			local fault = server.writeFault
			server.writeFault = nil
			if fault == "before" then
				error("502: write rejected", 0)
			end
			local out = transform(deepCopy(backend[key]), keyInfo())
			if out == nil then
				return nil, nil
			end
			backend[key] = deepCopy(out)
			if fault == "after" then
				error("502: answer lost", 0)
			end
			return deepCopy(out), keyInfo()
		end,
	}
	local guid = 0
	local services: { [string]: any } = {
		DataStoreService = {
			GetDataStore = function(_: any, name: string): any
				if name == "____PS" then
					return {
						SetAsync = function()
							error("403: API access is off", 0)
						end,
					}
				end
				return dataStore
			end,
		},
		MessagingService = {
			SubscribeAsync = function(): any
				return { Disconnect = function() end }
			end,
			PublishAsync = function() end,
		},
		HttpService = {
			GenerateGUID = function(): string
				guid += 1
				return jobId .. "-" .. guid
			end,
		},
		RunService = {
			IsStudio = function(): boolean
				return studioNoAccess == true
			end,
			Heartbeat = {
				Connect = function(_: any, fn: any)
					server.heartbeat = fn
				end,
			},
		},
	}
	server.module = s.loadStore({
		game = {
			PlaceId = 1,
			JobId = jobId,
			GetService = function(_: any, name: string): any
				return services[name]
			end,
			BindToClose = function() end,
		},
		script = { Name = "Store" },
		task = sched.task,
		os = {
			clock = function(): number
				return 1000 + sched.now
			end,
			time = function(): number
				return T0 + math.floor(sched.now)
			end,
		},
		Instance = {
			new = function(): any
				return { SetExperimentalFeatures = function() end }
			end,
		},
		warn = function() end,
	})
	server.module.Start()
	server.store = server.module.New("Profiles", template)
	server.releaseWrites = function()
		server.holdWrites = false
		local held = server.held
		server.held = {}
		for _, thread in ipairs(held) do
			sched.resume(thread)
		end
		sched.drain()
	end
	return server
end

-- Items, journal and port ----------------------------------------------------------------------

local function grant(id: string, quantity: number, x: number): any
	return {
		op = "grant",
		instanceId = id,
		itemId = "Wood",
		quantity = quantity,
		secured = false,
		location = "carried",
		x = x,
		y = 1,
	}
end

local function realRules(s: any): any
	return s.IL.makeRules({
		gridInventory = s.GridInventory,
		equipmentCore = s.EquipmentCore,
		itemRules = s.ItemRules,
		defs = s.getItem,
		containers = { carried = { width = 10, height = 6, requirePlaced = true }, stash = {} },
	})
end

-- 3 Wood in the record, revision 1, and an empty section.
local function startData(s: any): any
	local made = s.IL.apply(s.IL.new(), { grant("start", 3, 1) }, realRules(s))
	assert(made.ok, "start record")
	return deepCopy({ Tx = s.core.newSection(), Items = made.record })
end

local function portFor(s: any, server: any, profile: any, store: any?): (any, any)
	local state: any = { loadState = "Ready", canSave = true }
	local reader = store or server.store
	local port = s.port.new({
		profile = profile,
		readRecord = function(key: string): (any, any)
			return reader:ReadRecordAsync(key)
		end,
		loadState = function(): string
			return state.loadState
		end,
		canSave = function(): boolean
			return state.canSave
		end,
		isClosing = function(): boolean
			return server.module.IsClosing
		end,
		isCritical = function(): boolean
			return server.module.IsCriticalState
		end,
	})
	return port, state
end

local function journalFor(s: any, port: any): any
	local rules = realRules(s)
	return s.journal.new({
		core = s.core,
		port = port,
		clock = function(): number
			return T0
		end,
		items = {
			counts = function(record: any): any
				return (s.IL.counts(record))
			end,
			apply = function(record: any, batch: any): any
				return s.IL.apply(record, batch, rules)
			end,
		},
	})
end

local function startSession(sched: any, store: any, params: any?): any
	local profile = sched.run(function(): any
		return store:StartSessionAsync(KEY, params)
	end)
	assert(profile ~= nil, "session started")
	sched.drain()
	return profile
end

local function join(s: any, sched: any, server: any, params: any?): any
	local me: any = { server = server, profile = startSession(sched, server.store, params) }
	me.port, me.state = portFor(s, server, me.profile)
	me.journal = journalFor(s, me.port)
	local bound = me.journal.bind()
	assert(bound.ok, "bind: " .. tostring(bound.reason))
	return me
end

local function world(s: any): (any, any, any, any)
	local sched, backend = newScheduler(), {}
	local server = newServer(s, sched, backend, "job-a", startData(s))
	return sched, backend, server, join(s, sched, server)
end

local txCounter = 0
local function op(s: any, amount: number, revision: number, x: number): any
	local made = s.core.generateTxId(T0, function(n: number): number
		txCounter += 1
		return 1 + (txCounter * 7919 + math.floor(txCounter / 32)) % n
	end)
	assert(made.ok, "txId")
	return {
		txId = made.txId,
		participantKey = "p1",
		expectedRevision = revision,
		batch = { grant("g" .. txCounter, amount, x) },
		terms = {
			SchemaVersion = 1,
			kind = "a",
			createdAt = T0,
			participants = { p1 = { role = "mint-target", deltas = { Wood = amount } } },
			mint = { authority = "quest", amounts = { Wood = amount } },
		},
	}
end

local function apply(sched: any, me: any, args: any): any
	return sched.run(function(): any
		return me.journal.applyAtomic(args)
	end)
end

local function confirm(sched: any, me: any, key: any): (string, any)
	return sched.run(function(): (string, any)
		return me.journal.confirm(key)
	end)
end

local function read(sched: any, me: any): any
	return sched.run(function(): any
		return me.port.readUncached()
	end)
end

local function wood(s: any, data: any): number
	return s.IL.counts(data.Items).Wood or 0
end

-- Cases ----------------------------------------------------------------------------------------

add("a read waits behind the save; a lost save is not-yet, re-saved once, then confirmed", function(s)
	local sched, backend, server, a = world(s)
	server.holdWrites = true
	local first = apply(sched, a, op(s, 2, 1, 2))
	assert(first.ok and first.saveRequested, tostring(first.reason))
	local reads, status = #server.reads, nil
	sched.task.spawn(function()
		status = a.journal.confirm({ opKey = first.opKey })
	end)
	sched.drain()
	expect(status, nil, "confirm waits for the queued save")
	expect(#server.reads, reads, "no read before the save finished")
	server.releaseWrites()
	expect(status, "confirmed", "after the save landed")
	expect(server.reads[#server.reads].useCache, false, "uncached")
	expect(wood(s, backend[KEY].Data), 5, "stored")

	server.writeFault = "before"
	local second = apply(sched, a, op(s, 2, 2, 3))
	assert(second.ok, tostring(second.reason))
	sched.drain()
	expect(wood(s, backend[KEY].Data), 5, "lost save")
	local updates = server.updates
	local got, detail = confirm(sched, a, { opKey = second.opKey })
	expect(got, "not-yet", "nothing stored")
	expect(detail.saveRequested, true, "re-save requested")
	sched.drain()
	expect(server.updates, updates + 1, "exactly one re-save")
	expect((confirm(sched, a, { opKey = second.opKey })), "confirmed", "after the re-save")
	expect(wood(s, backend[KEY].Data), 7, "one effect each")
end)

add("first session: the stored record has no Tx and no Items yet", function(s)
	local sched, backend = newScheduler(), {}
	local server = newServer(s, sched, backend, "job-a", nil)
	local profile = startSession(sched, server.store)
	for key, value in pairs(startData(s)) do
		profile.Data[key] = value
	end
	local a: any = { profile = profile }
	a.port = portFor(s, server, profile)
	a.journal = journalFor(s, a.port)
	assert(a.journal.bind().ok, "bind")
	expect(backend[KEY].Data.Tx, nil, "nothing stored yet")
	local input = sched.run(a.journal.readForReconcile)
	expect(input.ok, true, "read")
	expect(input.section, nil, "no stored section")
	local result = apply(sched, a, op(s, 2, 1, 2))
	assert(result.ok, tostring(result.reason))
	sched.drain()
	expect((confirm(sched, a, { opKey = result.opKey })), "confirmed", "confirmed")
	expect(wood(s, backend[KEY].Data), 5, "stored")
end)

add("a stale cached value is bypassed", function(s)
	local sched, backend, server, a = world(s)
	local function view(): any
		return sched.run(function(): any
			return server.store:GetAsync(KEY)
		end)
	end
	view()
	backend[KEY].Data.marker = "new"
	expect(view().Data.marker, nil, "the cache of the fake answers a plain read")
	expect(read(sched, a).data.marker, "new", "uncached read")
	expect(server.reads[#server.reads].useCache, false, "UseCache")
end)

add("another server steals: the old port fences, its data stays, OnAfterSave does not confirm", function(s)
	local sched, backend, server, a = world(s)
	server.writeFault = "before"
	local args = op(s, 2, 1, 2)
	local mine = apply(sched, a, args)
	sched.drain()
	local other = newServer(s, sched, backend, "job-b", startData(s))
	local b = join(s, sched, other, { Steal = true })
	expect(b.profile.SessionLoadCount, 2, "load count")
	local theirs = apply(sched, b, op(s, 4, 1, 3))
	assert(theirs.ok, tostring(theirs.reason))
	sched.drain()
	local stored = snapshot(backend[KEY].Data)

	expect(a.profile:IsActive(), true, "A does not know yet")
	expect((confirm(sched, a, { opKey = mine.opKey })), "fenced", "the read fences")
	local afterSaves = 0
	a.profile.OnAfterSave:Connect(function()
		afterSaves += 1
	end)
	a.profile:Save()
	sched.drain()
	expect(afterSaves, 1, "OnAfterSave fired on the displaced server")
	expect(snapshot(backend[KEY].Data), stored, "B's data intact")
	expect((confirm(sched, a, { opKey = mine.opKey })), "fenced", "still fenced")
	expect(apply(sched, a, args).reason, "fenced", "no further write")
	expect((confirm(sched, b, { opKey = theirs.opKey })), "confirmed", "B is unaffected")
end)

add("the same server rejoins: the higher load count fences the old port", function(s)
	local sched, _, server, a = world(s)
	a.profile:EndSession()
	sched.drain()
	local again = join(s, sched, server)
	local stored = read(sched, a)
	expect(stored.ownerMatches, true, "same server")
	expect(stored.sessionLoadCount, 2, "higher load count")
	expect((confirm(sched, a, { opKey = op(s, 1, 1, 2).txId .. ":p1:apply" })), "fenced", "old journal")
	local result = apply(sched, again, op(s, 1, 1, 2))
	assert(result.ok, tostring(result.reason))
	sched.drain()
end)

add("a write that was applied but answered with an error has exactly one effect", function(s)
	local sched, backend, server, a = world(s)
	server.writeFault = "after"
	local args = op(s, 2, 1, 2)
	local result = apply(sched, a, args)
	sched.drain()
	expect((confirm(sched, a, { opKey = result.opKey })), "confirmed", "confirmed")
	local replay = apply(sched, a, args)
	expect(replay.replayed, true, "replay")
	expect(replay.state, "confirmed", "replay state")
	server.writeFault = "after"
	local receipt = { purchaseKey = "r1", grant = { Wood = 2 }, batch = { grant("r", 2, 3) } }
	local function deliver(): string
		return (sched.run(function(): any
			return a.journal.applyReceipt(receipt)
		end))
	end
	expect(deliver(), "committed", "receipt")
	expect(deliver(), "duplicate", "redelivery")
	sched.drain()
	expect(wood(s, backend[KEY].Data), 7, "stored once each")
	expect(wood(s, a.profile.Data), 7, "live once each")
end)

add(
	"each failure class: one attempt per read, the queue is released, the critical state gives outage",
	function(s)
		local sched, _, server, a = world(s)
		local function failed(message: string, class: string)
			server.readError = message
			local before = #server.reads
			local result = read(sched, a)
			server.readError = nil
			expect(result.ok, false, message)
			expect(result.class, class, message)
			expect(#server.reads, before + 1, message .. " attempts")
			expect(next(server.module.Test().UpdateQueue), nil, message .. " queue")
		end
		for _, row in ipairs({
			{ "101: x", "non-retryable" },
			{ "104: x", "non-retryable" },
			{ "403: x", "non-retryable" },
			{ "301: x", "budget-exhausted" },
			{ "306: x", "budget-exhausted" },
			{ "401: x", "shutdown" },
			{ "402: x", "shutdown" },
			{ "502: x", "retryable" },
			{ "307: x", "retryable" },
			{ "request 403 failed", "retryable" },
		}) do
			failed(row[1], row[2])
		end
		-- A read queued behind a failing one still runs.
		server.readError = "502: x"
		local done = 0
		for _ = 1, 2 do
			sched.task.spawn(function()
				expect(a.port.readUncached().class, "retryable", "queued read")
				done += 1
			end)
		end
		sched.drain()
		expect(done, 2, "both reads returned")

		expect(server.module.IsCriticalState, false, "not yet critical")
		server.heartbeat()
		expect(server.module.IsCriticalState, true, "critical")
		failed("502: x", "outage")
		failed("no code", "outage")
		failed("403: x", "non-retryable")
		failed("301: x", "budget-exhausted")
		server.readError = "502: x"
		local status, detail = confirm(sched, a, { purchaseKey = "none" })
		expect(status, "unknown", "journal")
		expect(detail.class, "outage", "journal class")
		server.readError = nil
		expect(read(sched, a).ok, true, "reads work again")
		expect((confirm(sched, a, { purchaseKey = "none" })), "not-yet", "never fenced")
	end
)

add("closing, an empty key and a corrupt record fail without a fence", function(s)
	local sched, backend, server, a = world(s)
	local result = apply(sched, a, op(s, 2, 1, 2))
	sched.drain()

	local reads = #server.reads
	server.module.IsClosing = true
	expect(read(sched, a).class, "shutdown", "closing")
	local record, message = sched.run(function(): (any, any)
		return server.store:ReadRecordAsync(KEY)
	end)
	expect(record, nil, "closing record")
	assert(type(message) == "string", "closing message")
	server.module.IsClosing = false
	expect(#server.reads, reads, "no call while closing")

	server.holdWrites = true
	a.profile:Save()
	local queued: any = nil
	sched.task.spawn(function()
		queued = a.port.readUncached()
	end)
	sched.drain()
	server.module.IsClosing = true
	server.releaseWrites()
	expect(queued.class, "shutdown", "closing during the queue wait")
	expect(#server.reads, reads, "no call after the wait")
	expect(next(server.module.Test().UpdateQueue), nil, "queue")
	server.module.IsClosing = false

	local good = backend[KEY]
	for i, bad in ipairs({
		false :: any,
		"junk",
		{},
		{ Data = {} },
		{ Data = {}, MetaData = {} },
		{ Data = "x", MetaData = { SessionLoadCount = 1 } },
		{ Data = {}, MetaData = { SessionLoadCount = 1, ActiveSession = "x" } },
	}) do
		backend[KEY] = if bad == false then nil else bad
		expect(read(sched, a).class, "non-retryable", "bad record " .. i)
		local status, detail = confirm(sched, a, { opKey = result.opKey })
		expect(status, "unknown", "journal " .. i)
		expect(detail.class, "non-retryable", "journal class " .. i)
	end
	backend[KEY] = good
	expect((confirm(sched, a, { opKey = result.opKey })), "confirmed", "not fenced")

	backend[KEY].MetaData.ActiveSession = nil
	local released = read(sched, a)
	expect(released.ok, true, "released record")
	expect(released.ownerMatches, false, "a released record is not owned")
end)

add("requestSave raises when the session is inactive, closing or saving is refused", function(s)
	local sched, _, server, a = world(s)
	local updates = server.updates
	local function refuses(label: string)
		expect((pcall(a.port.requestSave)), false, label)
		sched.drain()
		expect(server.updates, updates, label .. " no write")
	end
	a.state.canSave = false
	refuses("canSave false")
	a.state.canSave = true
	server.module.IsClosing = true
	refuses("closing")
	server.module.IsClosing = false
	local data = a.profile.Data
	a.profile.Data = nil
	refuses("no data")
	a.profile.Data = data
	a.port.requestSave()
	sched.drain()
	expect(server.updates, updates + 1, "a held session saves")
	a.profile:EndSession()
	sched.drain()
	updates = server.updates
	refuses("inactive")
end)

add("profile.Data replaced during the read: the new table is used, lost records are refused", function(s)
	local sched, backend, server, a = world(s)
	local old = a.profile.Data
	server.onRead = function()
		a.profile.Data = deepCopy(old)
		server.onRead = nil
	end
	local result = apply(sched, a, op(s, 2, 1, 2))
	assert(result.ok, tostring(result.reason))
	sched.drain()
	expect(wood(s, old), 3, "old table untouched")
	expect(wood(s, a.profile.Data), 5, "new table")
	expect(wood(s, backend[KEY].Data), 5, "stored")

	local updates = server.updates
	server.onRead = function()
		a.profile.Data = startData(s)
		server.onRead = nil
	end
	expect(apply(sched, a, op(s, 2, 1, 3)).reason, "live-behind-store", "rolled back")
	sched.drain()
	expect(server.updates, updates, "no save")
end)

add("readForReconcile: a fresh read plans a re-save, failures plan no write", function(s)
	local sched, backend, server, a = world(s)
	server.writeFault = "before"
	local outcome = sched.run(function(): any
		return a.journal.applyReceipt({
			purchaseKey = "r1",
			grant = { Wood = 2 },
			batch = { grant("r", 2, 2) },
		})
	end)
	expect(outcome, "unknown", "save lost")
	sched.drain()
	local function plan(input: any): { [string]: boolean }
		local planned = s.reconciler.plan(s.core, {
			now = T0,
			rng = function(): number
				return 1
			end,
			epoch = a.profile.SessionLoadCount,
			heldEpoch = a.profile.SessionLoadCount,
			read = input,
			descriptors = {
				{ kind = "b", purchaseKey = "r1", state = "IN_DOUBT", heldValue = a.profile.Data.Tx },
			},
		})
		assert(planned.ok, tostring(planned.reason))
		local types = {}
		for _, action in ipairs(planned.actions) do
			types[action.type] = true
		end
		return types
	end
	local input = sched.run(a.journal.readForReconcile)
	expect(input.ok and input.fresh, true, "fresh read")
	expect(plan(input)["re-save-and-read"], true, "re-save")

	local function failedRead(class: string)
		local failed = sched.run(a.journal.readForReconcile)
		expect(failed.ok, false, class)
		expect(failed.fresh, false, class .. " fresh")
		expect(failed.section, nil, class .. " section")
		expect(failed.failure.class, class, class .. " class")
		local types = plan(failed)
		for _, write in ipairs({ "apply-entry", "release-entry", "abort-entry", "re-save-and-read" }) do
			expect(types[write], nil, class .. " " .. write)
		end
	end
	server.readError = "301: x"
	failedRead("budget-exhausted")
	server.readError = nil
	backend[KEY].Data.Value = { revision = 1, counts = {} }
	failedRead("non-retryable")
end)

add("mock mode with canSave false: the read works, bind is refused, no DataStore call", function(s)
	local sched, backend = newScheduler(), {}
	for _, noAccess in ipairs({ false, true }) do
		local server = newServer(s, sched, backend, "job-a", startData(s), noAccess)
		-- With Studio API access off the plain store is the mock; otherwise `.Mock` is.
		local store = if noAccess then server.store else server.store.Mock
		local profile = startSession(sched, store)
		local port, state = portFor(s, server, profile, store)
		state.canSave = false
		local journal = journalFor(s, port)
		expect(journal.bind().reason, "cannot-save", "bind refused")
		expect((pcall(port.requestSave)), false, "no save")
		local result = sched.run(port.readUncached)
		expect(result.ok, true, "mock read")
		expect(result.ownerMatches, true, "owner")
		expect(wood(s, result.data), 3, "raw stored data")
		result.data.Items = nil
		assert(sched.run(port.readUncached).data.Items ~= nil, "a copy, not the mock entry")
		expect(#server.reads + server.updates, 0, "no DataStore call")
		expect(next(backend), nil, "nothing stored")
	end
end)

-- The next write of the held session lands and nothing is left in the update queue.
local function expectQueueFree(sched: any, backend: any, server: any, me: any)
	expect(next(server.module.Test().UpdateQueue), nil, "queue released")
	me.profile.Data.marker = "after"
	me.profile:Save()
	sched.drain()
	expect(backend[KEY].Data.marker, "after", "the following write is stored")
end

add("a reader cancelled during GetAsync releases the queue", function(s)
	local sched, backend, server, a = world(s)
	local reader = coroutine.create(function()
		a.port.readUncached()
	end)
	local reads = #server.reads
	sched.resume(reader)
	expect(#server.reads, reads + 1, "inside GetAsync")
	coroutine.close(reader)
	sched.drain()
	expectQueueFree(sched, backend, server, a)
end)

add("a reader cancelled during the queue wait releases the queue", function(s)
	local sched, backend, server, a = world(s)
	server.holdWrites = true
	a.profile:Save()
	sched.drain()
	local reader = coroutine.create(function()
		a.port.readUncached()
	end)
	local reads = #server.reads
	sched.resume(reader)
	expect(#server.reads, reads, "waiting in the queue")
	coroutine.close(reader)
	server.releaseWrites()
	expectQueueFree(sched, backend, server, a)
end)

add("a read that completes without yielding returns its result", function(s)
	local sched, _, server = world(s)
	server.syncRead = true
	local function direct(): any
		local results: any = nil
		sched.resume(coroutine.create(function()
			results = table.pack(server.store:ReadRecordAsync(KEY))
		end))
		sched.drain()
		assert(results ~= nil, "the call never returned")
		return results
	end
	local results = direct()
	assert(type(results[1]) == "table", "record")
	expect(results[2], nil, "no error")
	server.readError = "502: x"
	results = direct()
	expect(results[1], nil, "no record")
	expect(results[2], "502: x", "error text")
end)

add("a foreign resume while waiting does not end the read", function(s)
	local sched, _, server = world(s)
	local results: any = nil
	local reader = coroutine.create(function()
		results = table.pack(server.store:ReadRecordAsync(KEY))
	end)
	sched.resume(reader)
	sched.resume(reader)
	expect(results, nil, "still waiting")
	expect(coroutine.status(reader), "suspended", "reader")
	sched.drain()
	assert(results ~= nil and type(results[1]) == "table", "record after the real completion")
end)

add("with API access a .Mock read does not wait for a held live write", function(s)
	local sched, _, server, a = world(s)
	server.holdWrites = true
	a.profile:Save()
	sched.drain()
	expect(#server.held, 1, "live write held")
	local record, message = sched.run(function(): (any, any)
		return server.store.Mock:ReadRecordAsync(KEY)
	end)
	expect(record, nil, "empty mock key")
	expect(message, nil, "no error")
	server.releaseWrites()
end)

add("ownerMatches is false when only PlaceId or only JobId differs", function(s)
	local sched, backend, _, a = world(s)
	local own = read(sched, a)
	expect(own.ownerMatches, true, "own record")
	local meta = backend[KEY].MetaData
	local placeId, jobId = meta.ActiveSession[1], meta.ActiveSession[2]
	for label, session in pairs({ PlaceId = { placeId + 1, jobId }, JobId = { placeId, jobId .. "x" } }) do
		meta.ActiveSession = session
		local other = read(sched, a)
		expect(other.ownerMatches, false, label)
		expect(other.sessionLoadCount, own.sessionLoadCount, label .. " load count")
	end
end)

add("guard: nothing under src names the port (unwired)", function(s)
	local scanned = 0
	for _, path in ipairs(s.listAll("src")) do
		scanned += 1
		if path ~= PORT_PATH then
			assert(not string.find(s.read(path), "JournalProfilePort", 1, true), path .. " names the port")
		end
	end
	assert(scanned > 50, "scan covered src")
end)

add("guard: the port file loads nothing, uses no service and names no store API or module", function(s)
	local text = s.read(PORT_PATH)
	for _, needle in ipairs({
		"require(",
		'require "',
		"GetService",
		"Start(",
		"DataStore",
		"ProfileStore",
		"SetAsync",
		"UpdateAsync",
		"RemoveAsync",
		"TransactionJournal",
		"ProfileEnvelope",
	}) do
		assert(not string.find(text, needle, 1, true), "port must not contain " .. needle)
	end
end)

return cases
