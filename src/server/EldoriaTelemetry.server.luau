--[[
	Eldoria - telemetry composition root (issue #19, ADR 0023 amendments 2 and 3).

	Wires the injected pieces: the real AnalyticsService behind TelemetryAdapter, the pure
	Telemetry core, the TelemetryRoot lifecycle (PlayerRemoving flush, periodic flush,
	BindToClose shutdown) and the TelemetryHub that gameplay code (EldoriaServer) calls into.
	It logs the onboarding "Player Joined" step for every player (PlayerAdded and players already
	present). In Studio every event that reaches the adapter is also printed ("[Telemetry] (Studio, not recorded
	in dashboard) ...") because Studio playtests do not reach the Creator Hub dashboard.
	Nothing else requires this script. Not executed in Lune or Studio so far (UNVERIFIED).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Telemetry = require(script.Parent.Telemetry)
local TelemetryAdapter = require(script.Parent.TelemetryAdapter)
local TelemetryEvents = require(script.Parent.TelemetryEvents)
local TelemetryStudioLog = require(script.Parent.TelemetryStudioLog)
local TelemetryHub = require(script.Parent.TelemetryHub)
local TelemetryRoot = require(script.Parent.TelemetryRoot)

-- Roblox allows 120 + 20 * CCU analytics requests per minute for the whole server. 60 per minute
-- stays far below that even for a nearly empty server; batched counters share this budget.
local MAX_EVENTS_PER_MINUTE = 60
-- Upper bound of distinct (player, event, fields) counter batches held in memory between flushes.
local MAX_BATCH_KEYS = 256
local FLUSH_INTERVAL_SECONDS = 30

local adapter: any = TelemetryAdapter.fromService(game:GetService("AnalyticsService"), Enum)
if RunService:IsStudio() then
	-- Studio playtests do not reach the dashboard: print each event that reaches the adapter.
	adapter = TelemetryStudioLog.wrap(adapter, print)
end

local telemetry = Telemetry.new({
	adapter = adapter,
	events = TelemetryEvents,
	-- One monotonic clock for the rate window and the flush stamps (time() = seconds since start).
	clock = time,
	maxEventsPerMinute = MAX_EVENTS_PER_MINUTE,
	maxBatchKeys = MAX_BATCH_KEYS,
})

TelemetryRoot.start({
	telemetry = telemetry,
	players = Players,
	scheduler = {
		delay = function(seconds, fn)
			return task.delay(seconds, fn)
		end,
		cancel = function(handle)
			task.cancel(handle)
		end,
	},
	bindToClose = function(fn)
		game:BindToClose(function()
			-- Gameplay hooks become no-ops first, then the lifecycle flushes and shuts down.
			TelemetryHub.uninstall()
			fn()
		end)
	end,
	flushIntervalSeconds = FLUSH_INTERVAL_SECONDS,
})

TelemetryHub.install(telemetry)

Players.PlayerAdded:Connect(function(player)
	TelemetryHub.joined(player)
end)
for _, player in ipairs(Players:GetPlayers()) do
	TelemetryHub.joined(player)
end
