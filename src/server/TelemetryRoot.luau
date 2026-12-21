--!strict
-- Injectable telemetry lifecycle (issue #19, ADR 0023 amendment 2). No requires, no Roblox globals,
-- no work on require. Everything comes in through deps: the telemetry object, the PlayerRemoving
-- signal, a scheduler, bindToClose and the flush interval.
--
-- start: telemetry.start(); PlayerRemoving -> telemetry.flushPlayer(player); a cancellable
-- scheduler.delay chain calls telemetry.flush() every flushIntervalSeconds and reschedules itself
-- only while not stopped. Telemetry functions are plain closures (called with a dot, as in
-- Telemetry.luau), not methods. Every telemetry call from a callback is pcall-isolated.
--
-- stop is idempotent and calls telemetry.shutdown() exactly once. BindToClose cannot be unbound, so
-- the bound function and an already-fired timer callback check the stopped flag.
-- Calling start again with the SAME deps table returns the SAME handle (no second connection, no
-- second BindToClose); that stays true after stop, a stopped handle is never revived.
export type Connection = { Disconnect: (self: Connection) -> () }
export type Signal = { Connect: (self: Signal, fn: (player: any) -> ()) -> Connection }
export type Scheduler = {
	delay: (seconds: number, fn: () -> ()) -> any,
	cancel: (handle: any) -> (),
}
export type TelemetryLike = {
	start: () -> (),
	shutdown: () -> (),
	flush: (now: number?) -> (),
	flushPlayer: (player: any) -> (),
}
export type Deps = {
	telemetry: TelemetryLike,
	players: { PlayerRemoving: Signal },
	scheduler: Scheduler,
	bindToClose: (fn: () -> ()) -> (),
	flushIntervalSeconds: number,
}
export type Handle = { stop: () -> () }

local TelemetryRoot = {}

local started: { [any]: Handle } = setmetatable({}, { __mode = "k" }) :: any

function TelemetryRoot.start(deps: Deps): Handle
	local existing = started[deps]
	if existing ~= nil then
		return existing
	end
	assert(
		type(deps.flushIntervalSeconds) == "number" and deps.flushIntervalSeconds > 0,
		"flushIntervalSeconds must be positive"
	)
	local telemetry = deps.telemetry
	local scheduler = deps.scheduler
	local stopped = false
	local timer: any = nil
	local connection: Connection? = nil

	local function schedule()
		timer = scheduler.delay(deps.flushIntervalSeconds, function()
			timer = nil
			if stopped then
				return
			end
			pcall(telemetry.flush)
			if not stopped then
				schedule()
			end
		end)
	end

	local handle = {} :: Handle
	function handle.stop()
		if stopped then
			return
		end
		stopped = true
		if connection ~= nil then
			pcall(connection.Disconnect, connection)
			connection = nil
		end
		if timer ~= nil then
			pcall(scheduler.cancel, timer)
			timer = nil
		end
		pcall(telemetry.shutdown)
	end

	started[deps] = handle
	telemetry.start()
	connection = deps.players.PlayerRemoving:Connect(function(player)
		if not stopped then
			pcall(telemetry.flushPlayer, player)
		end
	end)
	schedule()
	deps.bindToClose(handle.stop)
	return handle
end

return TelemetryRoot
