--!strict
-- Client weather/zone mood applier (BB-017, FR-002, ADR-0008, ADR-0011). The ONLY writer of Atmosphere
-- Density/Haze/Glare, Clouds Cover/Density and Lighting.Brightness. Reads the replicated weather state, composes
-- weather x zone with MoodBlend, and writes only properties whose planned value changed, at a fixed 10 Hz.
-- Local writes stay on this client (spike S6); the server never writes these properties.
--
-- No requires and no engine globals; everything is injected so Lune can test it with fakes:
-- deps = {
--   MoodBlend, defs (WeatherDefs), weather (WeatherDefs set), zones (ZoneMoodDefs set),
--   readState   = () -> { state, prev, seq, start, duration }   raw attribute values
--   now         = () -> number          server clock (workspace:GetServerTimeNow)
--   clockTime   = () -> number          Lighting.ClockTime
--   zoneWeights = () -> { [moodId]: number }   default: { default = 1 }
--   find        = (class: string) -> any?      "Atmosphere" | "Clouds" | "Lighting" instance, nil while missing
--   connectStep = ((dt: number) -> ()) -> () -> ()   per-frame hook, returns a disconnect function
--   warn        = (string) -> ()  optional
-- }
export type Applier = { stop: (self: Applier) -> (), update: (self: Applier) -> number }

local WeatherApplier = {}

WeatherApplier.INTERVAL = 0.1 -- seconds between planned updates (10 Hz)
WeatherApplier.FIND_TIMEOUT = 30 -- seconds to wait for Atmosphere/Clouds before giving up on that class
WeatherApplier.EASING = "quadOut" -- TweenInfo.new(10) default easing

function WeatherApplier.start(deps: any): Applier
	local MB, defs = deps.MoodBlend, deps.defs
	local warnFn = deps.warn or function(_: string) end
	local running = true
	local elapsed = 0
	local sinceUpdate = WeatherApplier.INTERVAL -- first frame updates immediately
	local objects: { [string]: any } = {}
	local written: { [string]: { [string]: number } } = {}
	local gaveUp: { [string]: boolean } = {}

	local function resolve(class: string): any?
		local found = deps.find(class)
		if found ~= objects[class] then
			objects[class] = found
			written[class] = {} -- new instance: nothing is known about its values
		end
		if found == nil and not gaveUp[class] and elapsed >= WeatherApplier.FIND_TIMEOUT then
			gaveUp[class] = true
			warnFn("[Eldoria] WeatherApplier gave up waiting for " .. class)
		end
		return found
	end

	local function update(): number
		local raw = deps.readState()
		local now = deps.now()
		local state = MB.resolveState(raw, deps.weather.byId, defs.DEFAULT_ID, defs.TRANSITION_SECONDS, now)
		local weights = if deps.zoneWeights then deps.zoneWeights() else { default = 1 }
		local offsets = MB.blendOffsets(deps.zones.byId, weights, "default")
		local to = MB.compose(deps.weather.byId[state.state], offsets)
		local from = MB.compose(deps.weather.byId[state.prev], offsets)
		local alpha = MB.ease(WeatherApplier.EASING, MB.progress(state.start, now, state.duration))
		local desired = MB.desired(MB.transition(from, to, alpha), deps.clockTime())

		local available: { [string]: any } = {}
		for _, class in ipairs({ "Atmosphere", "Clouds", "Lighting" }) do
			if not gaveUp[class] then
				available[class] = resolve(class)
			end
		end
		local count = 0
		for _, write in ipairs(MB.plan(written, desired)) do
			local object = available[write.class]
			if object ~= nil then
				object[write.property] = write.value
				written[write.class][write.property] = write.value
				count += 1
			end
		end
		return count
	end

	local disconnect = deps.connectStep(function(dt: number)
		if not running then
			return
		end
		elapsed += dt
		sinceUpdate += dt
		if sinceUpdate >= WeatherApplier.INTERVAL then
			sinceUpdate = 0
			update()
		end
	end)

	local applier = {} :: Applier
	function applier.stop(_: Applier)
		if running then
			running = false
			disconnect()
		end
	end
	function applier.update(_: Applier): number
		return update()
	end
	return applier
end

return table.freeze(WeatherApplier)
