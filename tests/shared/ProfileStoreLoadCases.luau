--!strict
-- Baseline for the verbatim ProfileStore copy (ADR-0019). The module is UNWIRED: nothing requires it.
-- These cases load src/server/ProfileStore.luau under Lune against recording fakes (no real I/O) and pin the
-- CURRENT upstream import-time side effects (upstream lines ~2072-2142, v1.0.3):
--   * in Studio it writes a '____PS' DataStore key (SetAsync) to probe API access,
--   * it connects RunService.Heartbeat (auto-save loop, critical state),
--   * it registers game:BindToClose (shutdown release).
-- Commit 2 of the adoption must replace these with an explicit start/lifecycle; then these cases change
-- from "side effects exist" to "loading has no side effects". Subject: { load: (isStudio: boolean) -> any }.
type Case = { name: string, run: (any) -> () }

local cases: { Case } = {
	{
		name = "ProfileStore import in Studio writes a probe key, connects Heartbeat, binds shutdown (baseline)",
		run = function(subject)
			local rec = subject.load(true)
			assert(type(rec.module.New) == "function", "module must expose ProfileStore.New")
			assert(rec.services.DataStoreService and rec.services.RunService, "services requested at load")
			assert(#rec.getDataStore == 1 and rec.getDataStore[1] == "____PS", "probe DataStore requested")
			assert(#rec.setAsync == 1, "exactly one write at import")
			assert(rec.setAsync[1].store == "____PS" and rec.setAsync[1].key == "____PS", "probe key written")
			assert(rec.heartbeatConnects == 1, "Heartbeat connected at import")
			assert(rec.bindToClose == 1, "BindToClose registered at import")
			assert(rec.module.DataStoreState == "Access", "fake API access reported")
		end,
	},
	{
		name = "ProfileStore import outside Studio writes nothing but still connects Heartbeat and binds shutdown (baseline)",
		run = function(subject)
			local rec = subject.load(false)
			assert(#rec.setAsync == 0 and #rec.getDataStore == 0, "no DataStore traffic at import")
			assert(rec.heartbeatConnects == 1, "Heartbeat connected at import")
			assert(rec.bindToClose == 1, "BindToClose registered at import")
			assert(rec.messagingCalls == 0, "no MessagingService use at import")
		end,
	},
	{
		name = "ProfileStore import asks only for the four services the adoption review recorded",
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
