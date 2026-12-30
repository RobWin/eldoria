--!strict
-- Lifecycle cases for the modified ProfileStore (ADR-0019). The module is UNWIRED: nothing requires it.
-- These cases load src/server/ProfileStore.luau under Lune against recording fakes (no real I/O).
-- Eldoria moved the upstream v1.0.3 import-time bootstrap (lines ~2072-2241 upstream) into ProfileStore.Start():
--   * in Studio Start() writes a '____PS' DataStore key (SetAsync) to probe API access,
--   * Start() connects RunService.Heartbeat (auto-save loop, critical state),
--   * Start() registers game:BindToClose (shutdown release),
--   * requiring the module has no side effects, and ProfileStore.New errors until Start() ran.
-- Subject: { load: (isStudio: boolean) -> any } returning the recording table with `module`.
type Case = { name: string, run: (any) -> () }

local START_REQUIRED = "ProfileStore.Start() must be called before ProfileStore.New"

local function acceptAll(_: any): any
	return { ok = true }
end

local function errorText(fn: () -> ()): string?
	local ok, err = pcall(fn :: any)
	if ok then
		return nil
	end
	return tostring(err)
end

local cases: { Case } = {
	{
		name = "ProfileStore require has no side effects (no write, no Heartbeat, no BindToClose) in Studio",
		run = function(subject)
			local rec = subject.load(true)
			assert(type(rec.module.New) == "function", "module must expose ProfileStore.New")
			assert(type(rec.module.Start) == "function", "module must expose ProfileStore.Start")
			assert(rec.services.DataStoreService and rec.services.RunService, "services requested at load")
			assert(#rec.getDataStore == 0, "no DataStore requested at require")
			assert(#rec.setAsync == 0, "no write at require")
			assert(rec.heartbeatConnects == 0, "no Heartbeat connection at require")
			assert(rec.bindToClose == 0, "no BindToClose at require")
			assert(rec.messagingCalls == 0, "no MessagingService use at require")
			assert(rec.module.DataStoreState == "NotReady", "state stays NotReady before Start")
		end,
	},
	{
		name = "ProfileStore require has no side effects outside Studio either",
		run = function(subject)
			local rec = subject.load(false)
			assert(#rec.setAsync == 0 and #rec.getDataStore == 0, "no DataStore traffic at require")
			assert(rec.heartbeatConnects == 0, "no Heartbeat connection at require")
			assert(rec.bindToClose == 0, "no BindToClose at require")
			assert(rec.messagingCalls == 0, "no MessagingService use at require")
			assert(rec.module.DataStoreState == "NotReady", "state stays NotReady before Start")
		end,
	},
	{
		name = "ProfileStore.Start in Studio writes one probe key, connects Heartbeat once, binds shutdown once",
		run = function(subject)
			local rec = subject.load(true)
			rec.module.Start()
			assert(#rec.getDataStore == 1 and rec.getDataStore[1] == "____PS", "probe DataStore requested")
			assert(#rec.setAsync == 1, "exactly one write at Start")
			assert(rec.setAsync[1].store == "____PS" and rec.setAsync[1].key == "____PS", "probe key written")
			assert(rec.heartbeatConnects == 1, "Heartbeat connected once")
			assert(rec.bindToClose == 1, "BindToClose registered once")
			assert(rec.module.DataStoreState == "Access", "fake API access reported")
		end,
	},
	{
		name = "ProfileStore.Start outside Studio writes nothing but connects Heartbeat once and binds shutdown once",
		run = function(subject)
			local rec = subject.load(false)
			rec.module.Start()
			assert(#rec.setAsync == 0 and #rec.getDataStore == 0, "no DataStore traffic at Start")
			assert(rec.heartbeatConnects == 1, "Heartbeat connected once")
			assert(rec.bindToClose == 1, "BindToClose registered once")
			assert(rec.messagingCalls == 0, "no MessagingService use at Start")
			assert(rec.module.DataStoreState == "Access", "state reaches Access")
		end,
	},
	{
		name = "ProfileStore.Start is idempotent: a second call adds no write, connection or hook",
		run = function(subject)
			for _, isStudio in ipairs({ true, false }) do
				local rec = subject.load(isStudio)
				rec.module.Start()
				rec.module.Start()
				rec.module.Start()
				assert(rec.heartbeatConnects == 1, "Heartbeat connected exactly once")
				assert(rec.bindToClose == 1, "BindToClose registered exactly once")
				assert(#rec.setAsync == (if isStudio then 1 else 0), "probe write at most once")
				assert(#rec.getDataStore == (if isStudio then 1 else 0), "probe store requested at most once")
			end
		end,
	},
	{
		name = "ProfileStore.New before Start fails with the exact Start-required message and has no side effects",
		run = function(subject)
			local rec = subject.load(true)
			local err = errorText(function()
				rec.module.New("Profiles")
			end)
			assert(err ~= nil, "New before Start must error")
			assert(string.find(err :: string, START_REQUIRED, 1, true), "unexpected error: " .. tostring(err))
			assert(
				#rec.getDataStore == 0 and rec.heartbeatConnects == 0 and rec.bindToClose == 0,
				"failed New must not touch services"
			)
			assert(rec.module.DataStoreState == "NotReady", "state stays NotReady")
		end,
	},
	{
		name = "ProfileStore.New after Start does not fail with the Start message and validates arguments",
		run = function(subject)
			for _, isStudio in ipairs({ true, false }) do
				local rec = subject.load(isStudio)
				rec.module.Start()
				local store = rec.module.New("Profiles", nil, acceptAll)
				assert(type(store) == "table" and store.Name == "Profiles", "New must return the store")
				-- Argument validation still runs after Start and is not the Start error.
				local err = errorText(function()
					rec.module.New("", nil, acceptAll)
				end)
				assert(
					err ~= nil and string.find(err, "store_name cannot be an empty string", 1, true),
					"empty name"
				)
				assert(
					not string.find(err :: string, START_REQUIRED, 1, true),
					"no Start message after Start"
				)
			end
		end,
	},
	{
		name = "ProfileStore.SetConstant stays ungated before Start",
		run = function(subject)
			local rec = subject.load(true)
			local err = errorText(function()
				rec.module.SetConstant("AUTO_SAVE_PERIOD", 60)
			end)
			assert(err == nil, "SetConstant must not need Start and must not fail")
		end,
	},
	{
		name = "ProfileStore load asks only for the four services the adoption review recorded",
		run = function(subject)
			local rec = subject.load(true)
			local names = {}
			for name in pairs(rec.services) do
				table.insert(names, name)
			end
			table.sort(names)
			assert(
				table.concat(names, ",") == "DataStoreService,HttpService,MessagingService,RunService",
				"unexpected services: " .. table.concat(names, ",")
			)
		end,
	},
}

return cases
