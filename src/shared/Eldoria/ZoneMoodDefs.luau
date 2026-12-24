--!strict
-- Realm/zone mood definitions (BB-017 target slice, ADR-0006, FR-002). Pure, no requires. A zone mood is a set
-- of offsets layered on top of the current weather state by MoodBlend; the neutral `default` mood changes
-- nothing, so a game with no zone data renders exactly the weather values.
--
--   ZoneMoodDefs.content()            -> envelope (fresh table each call)
--   ZoneMoodDefs.build(DR, envelope?) -> (Set?, { Problem })    Set = { registry, byId, ids }
export type Mood = {
	id: string,
	displayName: string,
	densityOffset: number,
	hazeOffset: number,
	glareOffset: number,
	coverOffset: number,
	cloudDensityOffset: number,
	brightnessMult: number,
}

export type Set = { registry: any, byId: { [string]: Mood }, ids: { string } }

local ZoneMoodDefs = {}

ZoneMoodDefs.REGISTRY_NAME = "zoneMoods"
ZoneMoodDefs.SCHEMA_VERSION = 1
ZoneMoodDefs.DEFAULT_ID = "default"

function ZoneMoodDefs.spec(): any
	local function offset(): any
		return { type = "number", required = true, min = -1, max = 1 }
	end
	return {
		name = ZoneMoodDefs.REGISTRY_NAME,
		schemaVersion = ZoneMoodDefs.SCHEMA_VERSION,
		fields = {
			displayName = { type = "string", required = true },
			densityOffset = offset(),
			hazeOffset = { type = "number", required = true, min = -10, max = 10 },
			glareOffset = offset(),
			coverOffset = offset(),
			cloudDensityOffset = offset(),
			brightnessMult = { type = "number", required = true, min = 0, max = 4 },
		},
	}
end

function ZoneMoodDefs.content(): any
	return {
		schemaVersion = ZoneMoodDefs.SCHEMA_VERSION,
		definitions = {
			{
				id = "default",
				displayName = "Neutral",
				densityOffset = 0,
				hazeOffset = 0,
				glareOffset = 0,
				coverOffset = 0,
				cloudDensityOffset = 0,
				brightnessMult = 1,
			},
			-- Greenvale: clear air, thinner clouds. [assumed] starting values for tuning (LANDSCAPE design 3.3);
			-- no zone region data exists yet, so no client is weighted into this mood at runtime.
			{
				id = "greenvale",
				displayName = "Greenvale",
				densityOffset = -0.08,
				hazeOffset = -0.6,
				glareOffset = 0.05,
				coverOffset = 0,
				cloudDensityOffset = -0.15,
				brightnessMult = 1,
			},
		},
	}
end

function ZoneMoodDefs.build(DR: any, envelope: any?): (Set?, { any })
	local registry, specProblems = DR.new(ZoneMoodDefs.spec())
	if registry == nil then
		return nil, specProblems
	end
	local ok, problems = registry:load(envelope or ZoneMoodDefs.content())
	if not ok then
		return nil, problems
	end
	local byId: { [string]: Mood } = {}
	local ids: { string } = {}
	for _, mood in ipairs(registry:all()) do
		byId[mood.id] = mood
		table.insert(ids, mood.id)
	end
	if byId[ZoneMoodDefs.DEFAULT_ID] == nil then
		return nil,
			{
				{
					registry = ZoneMoodDefs.REGISTRY_NAME,
					code = "missing-default",
					message = "default mood " .. ZoneMoodDefs.DEFAULT_ID .. " is not defined",
				},
			}
	end
	return { registry = registry, byId = byId, ids = ids }, {}
end

return table.freeze(ZoneMoodDefs)
