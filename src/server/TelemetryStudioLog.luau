--!strict
-- Studio visibility at the adapter boundary (issue #19). wrap() takes the four-function adapter
-- (TelemetryAdapter.fromService result) and returns four functions that print one line BEFORE the
-- service call, so a line means: the event passed validation, budget and flush and reached the
-- adapter. It does NOT mean Roblox accepted it. Rejected or dropped events never get here.
--
-- The log runs in its own pcall (a failing log never blocks the event). If the service call
-- throws, the error is printed and rethrown so Telemetry still counts the event as failed.
-- Arguments pass through with `...`, so nil positions (itemSku, stepName, fields) stay in place.
-- No requires, no Roblox globals, no work on require.
local TelemetryStudioLog = {}

local PREFIX = "[Telemetry] (Studio, not recorded in dashboard)"
local FIELD_ORDER = { "CustomField01", "CustomField02", "CustomField03" }

local function fieldParts(parts: { string }, fields: any)
	if type(fields) ~= "table" then
		return
	end
	for _, key in ipairs(FIELD_ORDER) do
		if (fields :: any)[key] ~= nil then
			table.insert(parts, key .. "=" .. tostring((fields :: any)[key]))
		end
	end
end

-- args are the adapter arguments after the player.
function TelemetryStudioLog.describe(method: string, args: { any }): string
	local parts = { PREFIX }
	if method == "LogCustomEvent" then
		table.insert(parts, "custom " .. tostring(args[1]))
		table.insert(parts, "value=" .. tostring(args[2]))
		fieldParts(parts, args[3])
	elseif method == "LogOnboardingFunnelStepEvent" then
		table.insert(parts, "onboarding step=" .. tostring(args[1]))
		if args[2] ~= nil then
			table.insert(parts, "stepName=" .. tostring(args[2]))
		end
		fieldParts(parts, args[3])
	elseif method == "LogFunnelStepEvent" then
		table.insert(parts, "funnel " .. tostring(args[1]))
		table.insert(parts, "step=" .. tostring(args[3]))
		if args[4] ~= nil then
			table.insert(parts, "stepName=" .. tostring(args[4]))
		end
		fieldParts(parts, args[5])
	elseif method == "LogEconomyEvent" then
		table.insert(parts, "economy " .. tostring(args[1]) .. " " .. tostring(args[2]))
		table.insert(parts, "amount=" .. tostring(args[3]))
		table.insert(parts, "type=" .. tostring(args[5]))
		if args[6] ~= nil then
			table.insert(parts, "sku=" .. tostring(args[6]))
		end
		fieldParts(parts, args[7])
	else
		table.insert(parts, method)
	end
	return table.concat(parts, " ")
end

local METHODS = { "LogEconomyEvent", "LogFunnelStepEvent", "LogOnboardingFunnelStepEvent", "LogCustomEvent" }

function TelemetryStudioLog.wrap(adapter: any, log: (line: string) -> ()): any
	local wrapped: { [string]: any } = {}
	for _, method in ipairs(METHODS) do
		local forward = (adapter :: { [string]: any })[method]
		wrapped[method] = function(player: any, ...)
			local args = table.pack(...)
			pcall(function()
				log(TelemetryStudioLog.describe(method, args))
			end)
			local results = table.pack(pcall(forward, player, ...))
			if not results[1] then
				pcall(function()
					log(PREFIX .. " " .. method .. " FAILED: " .. tostring(results[2]))
				end)
				error(results[2], 0)
			end
			return table.unpack(results, 2, results.n)
		end
	end
	return wrapped
end

return TelemetryStudioLog
