--!strict
-- Lune-only cases for TelemetryAdapter (issue #19). Fake service and fake Enum table; no
-- AnalyticsService exists here, so the real API is not exercised.
type Call = { method: string, self: any, args: { any }, n: number }
type Case = { name: string, run: (any) -> () }

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function newEnums(): any
	local function item(name: string)
		return { Name = name }
	end
	return {
		AnalyticsEconomyFlowType = { Source = item("Source"), Sink = item("Sink") },
		AnalyticsCustomFieldKeys = {
			CustomField01 = item("CustomField01"),
			CustomField02 = item("CustomField02"),
			CustomField03 = item("CustomField03"),
		},
	}
end

local function newService(): (any, { Call })
	local calls: { Call } = {}
	local service = {}
	for _, method in ipairs({
		"LogEconomyEvent",
		"LogFunnelStepEvent",
		"LogOnboardingFunnelStepEvent",
		"LogCustomEvent",
	}) do
		service[method] = function(self: any, ...)
			table.insert(calls, { method = method, self = self, args = { ... }, n = select("#", ...) })
		end
	end
	return service, calls
end

local player = { UserId = 7 }

local cases: { Case } = {
	{
		name = "TelemetryAdapter economy uses a colon call and maps the flow enum",
		run = function(subject)
			local service, calls = newService()
			local enums = newEnums()
			local adapter = subject.fromService(service, enums)
			adapter.LogEconomyEvent(player, "Sink", "Gold", 5, 95, "Shop", "sku1", { CustomField01 = "a" })
			eq(#calls, 1, "calls")
			local call = calls[1]
			eq(call.method, "LogEconomyEvent", "method")
			eq(call.self, service, "self argument (colon call)")
			eq(call.n, 8, "argument count")
			eq(call.args[1], player, "player")
			eq(call.args[2], enums.AnalyticsEconomyFlowType.Sink, "flow enum item")
			eq(call.args[3], "Gold", "currency")
			eq(call.args[4], 5, "amount")
			eq(call.args[5], 95, "ending balance")
			eq(call.args[6], "Shop", "transaction type")
			eq(call.args[7], "sku1", "sku")
			eq(call.args[8].CustomField01, "a", "field value")
			adapter.LogEconomyEvent(player, "Source", "Gold", 1, 1, "Loot", nil, nil)
			eq(calls[2].args[2], enums.AnalyticsEconomyFlowType.Source, "source enum item")
		end,
	},
	{
		name = "TelemetryAdapter keeps nil optionals in place without shifting arguments",
		run = function(subject)
			local service, calls = newService()
			local adapter = subject.fromService(service, newEnums())
			adapter.LogEconomyEvent(player, "Sink", "Gold", 5, 95, "Shop", nil, { CustomField02 = "x" })
			eq(calls[1].n, 8, "economy argument count")
			eq(calls[1].args[7], nil, "sku stays nil")
			eq(calls[1].args[8].CustomField02, "x", "fields not shifted into the sku slot")
			adapter.LogFunnelStepEvent(player, "Run", nil, 2, nil, { CustomField03 = "y" })
			eq(calls[2].method, "LogFunnelStepEvent", "funnel method")
			eq(calls[2].self, service, "funnel self")
			eq(calls[2].n, 6, "funnel argument count")
			eq(calls[2].args[2], "Run", "funnel name")
			eq(calls[2].args[3], nil, "session id nil")
			eq(calls[2].args[4], 2, "step")
			eq(calls[2].args[5], nil, "step name nil")
			eq(calls[2].args[6].CustomField03, "y", "funnel fields")
			adapter.LogOnboardingFunnelStepEvent(player, 3, nil, nil)
			eq(calls[3].method, "LogOnboardingFunnelStepEvent", "onboarding method")
			eq(calls[3].self, service, "onboarding self")
			eq(calls[3].n, 4, "onboarding argument count")
			eq(calls[3].args[2], 3, "onboarding step")
			eq(calls[3].args[3], nil, "onboarding step name nil")
			eq(calls[3].args[4], nil, "onboarding fields nil")
			adapter.LogCustomEvent(player, "Kill", 2, nil)
			eq(calls[4].method, "LogCustomEvent", "custom method")
			eq(calls[4].self, service, "custom self")
			eq(calls[4].n, 4, "custom argument count")
			eq(calls[4].args[2], "Kill", "event name")
			eq(calls[4].args[3], 2, "value")
			eq(calls[4].args[4], nil, "custom fields nil")
		end,
	},
	{
		name = "TelemetryAdapter maps field keys through the enum names",
		run = function(subject)
			local service, calls = newService()
			local enums = newEnums()
			-- Renamed enum item names prove the key goes through the enum, not through the input string.
			enums.AnalyticsCustomFieldKeys.CustomField01 = { Name = "Mapped01" }
			local adapter = subject.fromService(service, enums)
			adapter.LogCustomEvent(player, "Kill", 1, { CustomField01 = "a", CustomField02 = "b" })
			local fields = calls[1].args[4]
			eq(fields.Mapped01, "a", "mapped key")
			eq(fields.CustomField02, "b", "identity key")
			eq(fields.CustomField01, nil, "original key not forwarded")
		end,
	},
	{
		name = "TelemetryAdapter raises on an unknown flowType or field key and sends nothing",
		run = function(subject)
			local service, calls = newService()
			local adapter = subject.fromService(service, newEnums())
			local ok1 = pcall(adapter.LogEconomyEvent, player, "Bogus", "Gold", 1, 1, "x", nil, nil)
			eq(ok1, false, "unknown flowType raised")
			local ok2 = pcall(adapter.LogCustomEvent, player, "Kill", 1, { CustomField09 = "a" })
			eq(ok2, false, "unknown field key raised")
			eq(#calls, 0, "nothing forwarded")
		end,
	},
}

return cases
