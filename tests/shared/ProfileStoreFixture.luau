--!strict
-- Shared test fixture for the vendored store module (src/server/ProfileStore.luau) under Lune: a
-- coroutine scheduler with a fake clock and one fake game server (DataStore with a 4 s read cache,
-- UpdateAsync with deep copies, messaging, Heartbeat, BindToClose). No real service is used.
local Helpers = require("./TransactionTestHelpers")

local T0 = 1800000000
local deepCopy = Helpers.deepCopy

local Fixture = {}
Fixture.T0 = T0

function Fixture.newScheduler(): any
	local sched: any = { now = 0, waiting = {}, errors = {}, cancelled = {} }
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
		-- A cancelled thread is never resumed again (as with task.cancel). Any other dead thread in the
		-- wait list is a defect and resume reports it.
		if not sched.cancelled[item.thread] then
			resume(item.thread)
		end
		return true
	end
	sched.cancel = function(thread: thread)
		sched.cancelled[thread] = true
		coroutine.close(thread)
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

function Fixture.newServer(
	s: any,
	sched: any,
	backend: any,
	jobId: string,
	template: any,
	studioNoAccess: boolean?
): any
	local server: any = { reads = {}, updates = 0, cache = {}, held = {}, holdWrites = false, warnings = {} }
	-- The pre-save guard of the store. A case replaces server.guard; the default accepts everything.
	server.guard = function(_: any): any
		return { ok = true }
	end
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
			-- One re-run of the transform, as Roblox does after a concurrent write.
			local rerun = server.rerun
			if rerun then
				server.rerun = nil
				rerun()
				out = transform(deepCopy(backend[key]), keyInfo())
			end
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
			BindToClose = function(_: any, fn: any)
				server.onClose = fn
			end,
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
		warn = function(message: any)
			table.insert(server.warnings, tostring(message))
		end,
	})
	server.module.Start()
	server.store = server.module.New("Profiles", template, function(data: any): any
		return server.guard(data)
	end)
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

return Fixture
