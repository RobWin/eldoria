--!strict
-- Weather state definitions (BB-017 target slice, ADR-0006, FR-002). Pure: no requires, no Instances, no
-- clocks. The five states moved over unchanged from the former EldoriaDayNight table; content is validated by
-- the injected DefinitionRegistry (reuse decision: no second validator, docs/DEFINITION-REGISTRY.md).
--
--   WeatherDefs.content()                 -> envelope (fresh table each call)
--   WeatherDefs.build(DR, envelope?)      -> (Set?, { Problem })   never throws; nil Set means "do not activate"
--   WeatherDefs.pick(set, excludeId, roll)-> state                 roll in [0, 1]; weighted, excludes current
--   WeatherDefs.nextDelay(roll)           -> integer seconds       150..300, same range as the old math.random
-- Set = { registry, states (ordered by `order`), byId, totalWeight }
export type State = {
	id: string,
	order: number,
	weight: number,
	density: number,
	haze: number,
	glare: number,
	cover: number,
	cloudDensity: number,
	brightness: number,
	precipitationRate: number,
}

export type Set = {
	registry: any,
	states: { State },
	byId: { [string]: State },
	totalWeight: number,
}

local WeatherDefs = {}

WeatherDefs.REGISTRY_NAME = "weatherStates"
WeatherDefs.SCHEMA_VERSION = 1
WeatherDefs.DEFAULT_ID = "Clear"
-- Old TweenInfo.new(10): the visual transition length, in seconds.
WeatherDefs.TRANSITION_SECONDS = 10
WeatherDefs.MIN_DELAY = 150
WeatherDefs.MAX_DELAY = 300

-- Replicated state channel: attributes on one named instance (docs/LANDSCAPE-SOLUTION-DESIGN.md 9a.7).
WeatherDefs.STATE_INSTANCE = "WeatherState"
WeatherDefs.ATTR = table.freeze({
	state = "WeatherState",
	prev = "WeatherPrev",
	seq = "WeatherSeq",
	start = "WeatherStart",
	duration = "WeatherDuration",
})

function WeatherDefs.spec(): any
	local function num(min: number, max: number): any
		return { type = "number", required = true, min = min, max = max }
	end
	return {
		name = WeatherDefs.REGISTRY_NAME,
		schemaVersion = WeatherDefs.SCHEMA_VERSION,
		fields = {
			order = { type = "integer", required = true, min = 1, max = 64, doc = "stable pick order" },
			weight = num(0, 1000),
			density = num(0, 1),
			haze = num(0, 10),
			glare = num(0, 10),
			cover = num(0, 1),
			cloudDensity = num(0, 1),
			brightness = num(0, 10),
			precipitationRate = num(0, 5000),
		},
	}
end

function WeatherDefs.content(): any
	local function state(
		id: string,
		order: number,
		weight: number,
		density: number,
		haze: number,
		glare: number,
		cover: number,
		cloudDensity: number,
		brightness: number,
		precipitationRate: number
	): any
		return {
			id = id,
			order = order,
			weight = weight,
			density = density,
			haze = haze,
			glare = glare,
			cover = cover,
			cloudDensity = cloudDensity,
			brightness = brightness,
			precipitationRate = precipitationRate,
		}
	end
	return {
		schemaVersion = WeatherDefs.SCHEMA_VERSION,
		definitions = {
			state("Clear", 1, 40, 0.35, 1.5, 0.2, 0.35, 0.6, 2.5, 0),
			state("Cloudy", 2, 25, 0.45, 2.5, 0, 0.75, 0.8, 2.0, 0),
			state("Rain", 3, 20, 0.50, 3.5, 0, 0.90, 1.0, 1.6, 350),
			state("Storm", 4, 10, 0.62, 4.5, 0, 1.00, 1.0, 1.2, 700),
			state("Fog", 5, 5, 0.72, 9.0, 0, 0.60, 0.7, 2.2, 0),
		},
	}
end

-- Validates and loads the envelope through the injected registry core, then applies the cross-definition
-- rules the registry cannot express: positive total weight and the default state's presence.
function WeatherDefs.build(DR: any, envelope: any?): (Set?, { any })
	local registry, specProblems = DR.new(WeatherDefs.spec())
	if registry == nil then
		return nil, specProblems
	end
	local ok, problems = registry:load(envelope or WeatherDefs.content())
	if not ok then
		return nil, problems
	end
	local states: { State } = registry:all()
	table.sort(states, function(a: State, b: State)
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.id < b.id
	end)
	local byId: { [string]: State } = {}
	local total = 0
	for _, state in ipairs(states) do
		byId[state.id] = state
		total += state.weight
	end
	local extra: { any } = {}
	local function report(code: string, message: string)
		table.insert(extra, { registry = WeatherDefs.REGISTRY_NAME, code = code, message = message })
	end
	if total <= 0 then
		report("zero-total-weight", "the sum of all state weights must be greater than zero")
	end
	if byId[WeatherDefs.DEFAULT_ID] == nil then
		report("missing-default", "default state " .. WeatherDefs.DEFAULT_ID .. " is not defined")
	end
	if #extra > 0 then
		return nil, extra
	end
	return { registry = registry, states = states, byId = byId, totalWeight = total }, {}
end

-- Weighted pick. `roll` is a uniform number in [0, 1] (1 is tolerated and maps to the last candidate with
-- weight). `excludeId` is skipped; when it leaves nothing to pick the excluded state itself is returned.
function WeatherDefs.pick(set: Set, excludeId: string?, roll: number): State
	local candidates: { State } = {}
	local total = 0
	for _, state in ipairs(set.states) do
		if state.id ~= excludeId and state.weight > 0 then
			table.insert(candidates, state)
			total += state.weight
		end
	end
	if #candidates == 0 then
		return (if excludeId ~= nil then set.byId[excludeId] else nil) or set.states[1]
	end
	local scaled = math.clamp(roll, 0, 1) * total
	for _, state in ipairs(candidates) do
		if scaled < state.weight then
			return state
		end
		scaled -= state.weight
	end
	return candidates[#candidates]
end

function WeatherDefs.nextDelay(roll: number): number
	local span = WeatherDefs.MAX_DELAY - WeatherDefs.MIN_DELAY + 1
	local value = WeatherDefs.MIN_DELAY + math.floor(math.clamp(roll, 0, 1) * span)
	return math.min(value, WeatherDefs.MAX_DELAY)
end

return table.freeze(WeatherDefs)
