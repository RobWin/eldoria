--!strict
-- Realm/zone mood definitions (BB-017 target slice, ADR-0006, FR-002). Pure, no requires. A zone mood is a set
-- of offsets layered on top of the current weather state by MoodBlend; the neutral `default` mood changes
-- nothing, so a game with no zone data renders exactly the weather values.
--
--   ZoneMoodDefs.content()            -> envelope (fresh table each call)
--   ZoneMoodDefs.build(DR, envelope?) -> (Set?, { Problem })    Set = { registry, byId, ids }
--   ZoneMoodDefs.gradeOf(mood)        -> Grade (optional grade fields filled with neutral defaults)
--   ZoneMoodDefs.moodWeights(regionWeights) -> { [moodId]: weight }   region weights (RealmRegions) -> mood ids
-- The four region rows (region_humans ... region_orcs) are the moods of the combined place "four". Their offsets
-- are [assumed] tuning values: clearly different, still playable at every weather state (checked by tests).
export type Grade = { tintR: number, tintG: number, tintB: number, saturation: number, contrast: number }
export type Mood = {
	id: string,
	displayName: string,
	densityOffset: number,
	hazeOffset: number,
	glareOffset: number,
	coverOffset: number,
	cloudDensityOffset: number,
	brightnessMult: number,
	tintR: number?,
	tintG: number?,
	tintB: number?,
	saturation: number?,
	contrast: number?,
}

export type Set = { registry: any, byId: { [string]: Mood }, ids: { string } }

local ZoneMoodDefs = {}

ZoneMoodDefs.REGISTRY_NAME = "zoneMoods"
ZoneMoodDefs.SCHEMA_VERSION = 1
ZoneMoodDefs.DEFAULT_ID = "default"
-- Region key (RealmRegions) -> mood id.
ZoneMoodDefs.REGION_MOODS = table.freeze({
	humans = "region_humans",
	elves = "region_elves",
	dwarves = "region_dwarves",
	orcs = "region_orcs",
})
-- Neutral colour grade: what a row without grade fields means.
ZoneMoodDefs.NEUTRAL_GRADE = table.freeze({ tintR = 1, tintG = 1, tintB = 1, saturation = 0, contrast = 0 })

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
			tintR = { type = "number", min = 0, max = 1 },
			tintG = { type = "number", min = 0, max = 1 },
			tintB = { type = "number", min = 0, max = 1 },
			saturation = { type = "number", min = -1, max = 1 },
			contrast = { type = "number", min = -1, max = 1 },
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
			-- Combined place "four": one mood per realm region, blended by position (RealmRegions). Offsets are
			-- added to the weather values. Weather Clear = density 0.35, haze 1.5, cover 0.35, brightness 1.0.
			-- Humans: warm golden light, clear and colourful; thinner atmosphere (density -0.11, haze -0.6).
			{
				id = "region_humans",
				displayName = "Human lands",
				densityOffset = -0.11,
				hazeOffset = -0.6,
				glareOffset = 0.06,
				coverOffset = -0.03,
				cloudDensityOffset = -0.05,
				brightnessMult = 1.08,
				tintR = 1,
				tintG = 0.97,
				tintB = 0.89,
				saturation = 0.14,
				contrast = 0.03,
			},
			-- Elves: lightest, thinner atmosphere (density -0.12, haze -0.3), clear mint-green tint, rich colours.
			{
				id = "region_elves",
				displayName = "Elven woods",
				densityOffset = -0.12,
				hazeOffset = -0.3,
				glareOffset = 0.08,
				coverOffset = -0.08,
				cloudDensityOffset = -0.15,
				brightnessMult = 1.18,
				tintR = 0.92,
				tintG = 1,
				tintB = 0.94,
				saturation = 0.2,
				contrast = -0.02,
			},
			-- Dwarves: bright snow light under more cover, ice-blue tint; thinner atmosphere
			-- (density -0.10, haze -0.3).
			{
				id = "region_dwarves",
				displayName = "Dwarven mountains",
				densityOffset = -0.1,
				hazeOffset = -0.3,
				glareOffset = 0,
				coverOffset = 0.12,
				cloudDensityOffset = 0.05,
				brightnessMult = 1.1,
				tintR = 0.88,
				tintG = 0.95,
				tintB = 1,
				saturation = 0.03,
				contrast = 0.05,
			},
			-- Orcs: ember-red tint, slightly hazier (density -0.10, haze +0.2). Still the least bright region, but no
			-- longer dark: the tint and the haze carry the mood.
			{
				id = "region_orcs",
				displayName = "Orc wastes",
				densityOffset = -0.1,
				hazeOffset = 0.2,
				glareOffset = 0,
				coverOffset = 0.15,
				cloudDensityOffset = 0.1,
				brightnessMult = 1,
				tintR = 1,
				tintG = 0.87,
				tintB = 0.75,
				saturation = -0.03,
				contrast = 0.05,
			},
		},
	}
end

-- Grade of a mood row; missing optional fields are neutral.
function ZoneMoodDefs.gradeOf(mood: any): Grade
	local neutral = ZoneMoodDefs.NEUTRAL_GRADE
	local function field(name: string): number
		local value = if type(mood) == "table" then mood[name] else nil
		return if type(value) == "number" then value else (neutral :: any)[name]
	end
	return {
		tintR = field("tintR"),
		tintG = field("tintG"),
		tintB = field("tintB"),
		saturation = field("saturation"),
		contrast = field("contrast"),
	}
end

-- Region weights ({ humans, elves, dwarves, orcs }) -> mood weights keyed by mood id (unknown keys dropped).
function ZoneMoodDefs.moodWeights(regionWeights: any): { [string]: number }
	local out: { [string]: number } = {}
	if type(regionWeights) ~= "table" then
		return out
	end
	for region, moodId in pairs(ZoneMoodDefs.REGION_MOODS) do
		local weight = regionWeights[region]
		if type(weight) == "number" and weight > 0 then
			out[moodId] = weight
		end
	end
	return out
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
