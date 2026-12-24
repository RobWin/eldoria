--!strict
-- Server weather and time of day (BB-017, FR-002, ADR-0008). Owns exactly two things: Lighting.ClockTime and
-- the replicated weather *state* (which state, previous state, sequence, transition start). It writes no
-- Atmosphere, Clouds or Brightness values: the client applier composes those (single writer per property).
--
-- No requires and no engine globals: everything is injected so Lune tests can use a fake clock, RNG and
-- scheduler. Lifecycle is explicit: start(deps) -> handle, handle:stop() cancels every scheduled task.
--
-- deps = {
--   weather       = WeatherDefs.build(...) set,        defs = WeatherDefs module (pick, nextDelay, ATTR, ...)
--   lighting      = { ClockTime: number },             dayLength = seconds for 24 h (default 720)
--   stateInstance = instance with :SetAttribute(name, value)   -- the one named replicated channel
--   now           = () -> number    server clock (workspace:GetServerTimeNow)
--   rng           = () -> number    uniform [0, 1)
--   schedule      = (seconds, fn) -> cancel     one-shot timer; cancel() is idempotent
--   log           = (string) -> ()  optional;   seed = number? optional, logged at start
--   sky           = { defs = SkyDefs, set, poolKey, rng }  optional rotating sky (own rng, never deps.rng)
-- }
export type Deps = {
	weather: any,
	defs: any,
	lighting: { ClockTime: number },
	stateInstance: any,
	now: () -> number,
	rng: () -> number,
	schedule: (number, () -> ()) -> () -> (),
	log: ((string) -> ())?,
	seed: number?,
	dayLength: number?,
	sky: { defs: any, set: any, poolKey: string, rng: () -> number }?,
}

export type Handle = {
	stop: (self: Handle) -> (),
	current: (self: Handle) -> string,
	isRunning: (self: Handle) -> boolean,
}

local WeatherService = {}

WeatherService.TICK_SECONDS = 1
WeatherService.DEFAULT_DAY_LENGTH = 720

function WeatherService.start(deps: Deps): Handle
	assert(type(deps) == "table", "WeatherService.start requires deps")
	local weather, defs = deps.weather, deps.defs
	local attr = defs.ATTR
	local log = deps.log or function(_: string) end
	local dayLength = deps.dayLength or WeatherService.DEFAULT_DAY_LENGTH
	assert(dayLength > 0, "dayLength must be positive")

	local running = true
	local currentId: string = defs.DEFAULT_ID
	local seq = 0
	local cancels: { [number]: () -> () } = {}
	local nextKey = 0

	local function after(seconds: number, fn: () -> ())
		nextKey += 1
		local key = nextKey
		cancels[key] = deps.schedule(seconds, function()
			cancels[key] = nil
			if running then
				fn()
			end
		end)
	end

	local function publish(newId: string, previousId: string)
		seq += 1
		currentId = newId
		local instance = deps.stateInstance
		instance:SetAttribute(attr.state, newId)
		instance:SetAttribute(attr.prev, previousId)
		instance:SetAttribute(attr.seq, seq)
		instance:SetAttribute(attr.start, deps.now())
		instance:SetAttribute(attr.duration, defs.TRANSITION_SECONDS)
		log("[Eldoria] Weather changing to " .. newId)
	end

	-- Optional rotating sky (SkyDefs). Own RNG, so the weather sequence of a seed does not change. The sky id is
	-- one more attribute on the same state instance. Every sky step runs under pcall: it must never stop weather.
	local skyDep: any = deps.sky
	local baseSky: string? = nil
	local publishedSky: string? = nil
	local lastBaseRoll = 0
	local function isRainy(id: string): boolean
		local state = weather.byId[id]
		return state ~= nil and state.precipitationRate > 0
	end
	local function publishSky(id: string)
		publishedSky = id
		deps.stateInstance:SetAttribute(skyDep.defs.ATTR, id)
	end
	local function rollBase()
		baseSky = skyDep.defs.pickBase(skyDep.set, skyDep.poolKey, skyDep.rng())
		lastBaseRoll = deps.now()
	end
	local function skyStart()
		rollBase()
		publishSky(baseSky :: string)
	end
	local function skyRotation(wasRainy: boolean, nowRainy: boolean)
		if deps.now() - lastBaseRoll >= skyDep.defs.REROLL_SECONDS and (wasRainy or nowRainy) then
			rollBase()
		end
		local desired = (if nowRainy then skyDep.defs.rainSky(skyDep.set, skyDep.poolKey) else nil) or baseSky
		if desired == nil or desired == publishedSky then
			return
		end
		if wasRainy then
			publishSky(desired)
		elseif nowRainy then
			-- Entering rain: swap only after the clouds have closed.
			after(defs.TRANSITION_SECONDS, function()
				local ok, err = pcall(publishSky, desired)
				if not ok then
					log("[Eldoria] Sky change failed: " .. tostring(err))
				end
			end)
		end
	end
	local function guardedSky(step: () -> ())
		if skyDep == nil then
			return
		end
		local ok, err = pcall(step)
		if not ok then
			log("[Eldoria] Sky step failed: " .. tostring(err))
		end
	end

	local function rotate()
		local wasRainy = isRainy(currentId)
		local nextState = defs.pick(weather, currentId, deps.rng())
		publish(nextState.id, currentId)
		-- Schedule the next rotation before the sky step, whatever the sky step does.
		after(defs.nextDelay(deps.rng()), rotate)
		guardedSky(function()
			skyRotation(wasRainy, isRainy(nextState.id))
		end)
	end

	local function tick()
		deps.lighting.ClockTime = (deps.lighting.ClockTime + 24 / dayLength) % 24
		after(WeatherService.TICK_SECONDS, tick)
	end

	if deps.seed ~= nil then
		log("[Eldoria] Weather seed " .. tostring(deps.seed))
	end
	if deps.lighting.ClockTime == 0 then
		deps.lighting.ClockTime = 8
	end
	-- First state: previous == current, so a client snaps to it instead of tweening.
	publish(defs.DEFAULT_ID, defs.DEFAULT_ID)
	after(WeatherService.TICK_SECONDS, tick)
	after(defs.nextDelay(deps.rng()), rotate)
	guardedSky(skyStart)

	local handle = {} :: Handle
	function handle.stop(_: Handle)
		if not running then
			return
		end
		running = false
		for key, cancel in pairs(cancels) do
			cancels[key] = nil
			cancel()
		end
	end
	function handle.current(_: Handle): string
		return currentId
	end
	function handle.isRunning(_: Handle): boolean
		return running
	end
	return handle
end

return table.freeze(WeatherService)
