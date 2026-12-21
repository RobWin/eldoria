--!strict
-- Thin AnalyticsService adapter (issue #19, ADR 0023 amendment 2). No requires, no Roblox globals,
-- no work on require: the service and the Enum table are injected, so Lune tests use fakes.
--
-- fromService returns the four functions Telemetry.new expects. They are called with a DOT
-- (adapter.LogEconomyEvent(player, ...)); each forwards to the service with a COLON call
-- (service:LogEconomyEvent(...)). Optional arguments (itemSku, stepName, customFields) stay in
-- their positions as nil, so nothing shifts.
--
-- Errors are deliberate: an unknown flowType or custom field key raises. Telemetry runs every
-- adapter call inside pcall, so this becomes a counted failure, never a gameplay error.
export type Fields = { [string]: string }

export type Adapter = {
	LogEconomyEvent: (
		player: any,
		flowType: string,
		currency: string,
		amount: number,
		endingBalance: number,
		transactionType: string,
		itemSku: string?,
		customFields: Fields?
	) -> (),
	LogFunnelStepEvent: (
		player: any,
		funnelName: string,
		funnelSessionId: string?,
		step: number,
		stepName: string?,
		customFields: Fields?
	) -> (),
	LogOnboardingFunnelStepEvent: (player: any, step: number, stepName: string?, customFields: Fields?) -> (),
	LogCustomEvent: (player: any, eventName: string, value: number, customFields: Fields?) -> (),
}

local TelemetryAdapter = {}

-- The Roblox API wants the custom field keys as the enum item .Name (a string). TelemetryEvents only
-- allows the keys CustomField01..03, so the mapping is the identity; going through the enum makes a
-- mismatch (unknown key, renamed enum item) fail loudly in tests instead of being sent silently.
local function mapFields(enums: any, fields: Fields?): Fields?
	if fields == nil then
		return nil
	end
	local keys = enums.AnalyticsCustomFieldKeys
	local mapped: Fields = {}
	for key, value in pairs(fields) do
		local item = keys[key]
		if item == nil then
			error("unknown custom field key: " .. tostring(key))
		end
		mapped[item.Name] = value
	end
	return mapped
end

local function mapFlow(enums: any, flowType: string): any
	local flows = enums.AnalyticsEconomyFlowType
	if flowType ~= "Source" and flowType ~= "Sink" then
		error("unknown flowType: " .. tostring(flowType))
	end
	return flows[flowType]
end

function TelemetryAdapter.fromService(service: any, enums: any): Adapter
	local adapter = {} :: Adapter

	function adapter.LogEconomyEvent(
		player,
		flowType,
		currency,
		amount,
		endingBalance,
		transactionType,
		itemSku,
		customFields
	)
		service:LogEconomyEvent(
			player,
			mapFlow(enums, flowType),
			currency,
			amount,
			endingBalance,
			transactionType,
			itemSku,
			mapFields(enums, customFields)
		)
	end

	function adapter.LogFunnelStepEvent(player, funnelName, funnelSessionId, step, stepName, customFields)
		service:LogFunnelStepEvent(
			player,
			funnelName,
			funnelSessionId,
			step,
			stepName,
			mapFields(enums, customFields)
		)
	end

	function adapter.LogOnboardingFunnelStepEvent(player, step, stepName, customFields)
		service:LogOnboardingFunnelStepEvent(player, step, stepName, mapFields(enums, customFields))
	end

	function adapter.LogCustomEvent(player, eventName, value, customFields)
		service:LogCustomEvent(player, eventName, value, mapFields(enums, customFields))
	end

	return adapter
end

return TelemetryAdapter
