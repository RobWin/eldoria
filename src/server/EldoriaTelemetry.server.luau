--[[
	Eldoria - telemetry composition root (issue #19, ADR 0023 amendment 2).

	Only wires the injected pieces: the real AnalyticsService behind TelemetryAdapter, the pure
	Telemetry core and the TelemetryRoot lifecycle (PlayerRemoving flush, periodic flush,
	BindToClose shutdown). It emits NO events and has no gameplay hooks; nothing else requires it.
	Not executed in Lune or Studio so far (UNVERIFIED).
]]

local Players = game:GetService("Players")

local Telemetry = require(script.Parent.Telemetry)
local TelemetryAdapter = require(script.Parent.TelemetryAdapter)
local TelemetryEvents = require(script.Parent.TelemetryEvents)
local TelemetryRoot = require(script.Parent.TelemetryRoot)

-- Roblox allows 120 + 20 * CCU analytics requests per minute for the whole server. 60 per minute
-- stays far below that even for a nearly empty server and leaves room for a later hub.
local MAX_EVENTS_PER_MINUTE = 60
-- Upper bound of distinct (player, event, fields) counter batches held in memory between flushes.
local MAX_BATCH_KEYS = 256
local FLUSH_INTERVAL_SECONDS = 30

local telemetry = Telemetry.new({
	adapter = TelemetryAdapter.fromService(game:GetService("AnalyticsService"), Enum),
	events = TelemetryEvents,
	-- One monotonic clock for the rate window and the flush stamps.
	clock = os.clock,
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
		game:BindToClose(fn)
	end,
	flushIntervalSeconds = FLUSH_INTERVAL_SECONDS,
})
