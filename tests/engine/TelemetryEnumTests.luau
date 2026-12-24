-- ModuleScript mapped ONLY by tests.project.json; RunCatalogTests registers it and is the single
-- caller of TestService:RunTestsAsync. Verifies the engine enums that TelemetryAdapter indexes
-- (issue #19). Does not call AnalyticsService.
local cases = {
	{ enum = Enum.AnalyticsCustomFieldKeys, item = "CustomField01" },
	{ enum = Enum.AnalyticsCustomFieldKeys, item = "CustomField02" },
	{ enum = Enum.AnalyticsCustomFieldKeys, item = "CustomField03" },
	{ enum = Enum.AnalyticsEconomyFlowType, item = "Source" },
	{ enum = Enum.AnalyticsEconomyFlowType, item = "Sink" },
}

local TelemetryEnumTests = {}

function TelemetryEnumTests.register(testService)
	local suite = testService:RegisterSuite("Eldoria telemetry enums")
	for _, entry in ipairs(cases) do
		suite:RegisterTest(tostring(entry.enum) .. "." .. entry.item, function()
			local value = (entry.enum :: any)[entry.item]
			assert(value ~= nil, "missing enum item " .. entry.item)
			assert(value.Name == entry.item, "enum item name differs: " .. tostring(value.Name))
		end)
	end
	return #cases
end

return TelemetryEnumTests
