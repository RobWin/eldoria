--!strict
-- Sound cue content (FR-032 feedback, ADR-0006 data-driven content, ADR-0012 asset provenance). Pure data, no
-- requires. A cue with an empty `ids` list is silent, so gameplay code may call cues before sounds are licensed.
-- Every id needs a row in assets/catalog/roblox-audio-asset-ids.md (source, author, licence); a test checks it.
--
--   SoundDefs.content()            -> envelope (fresh table each call)
--   SoundDefs.build(DR, envelope?) -> ({ [cueId]: Cue }?, { Problem })
export type Cue = {
	id: string,
	bus: string,
	volume: number,
	pitchSpread: number,
	minGap: number,
	maxVoices: number,
	range: number?,
	loop: boolean,
	ids: { string },
}

local SoundDefs = {}

SoundDefs.REGISTRY_NAME = "soundCues"
SoundDefs.SCHEMA_VERSION = 1
-- Bus gain; the audible volume is cue volume x bus gain.
SoundDefs.BUSES = table.freeze({ music = 0.35, ambience = 0.4, effects = 0.8 })
SoundDefs.CATALOG = "assets/catalog/roblox-audio-asset-ids.md"

function SoundDefs.spec(): any
	return {
		name = SoundDefs.REGISTRY_NAME,
		schemaVersion = SoundDefs.SCHEMA_VERSION,
		fields = {
			bus = { type = "enum", values = { "music", "ambience", "effects" }, required = true },
			volume = { type = "number", min = 0, max = 2, required = true },
			-- Playback speed varies by +/- this share, so repeated hits do not sound identical.
			pitchSpread = { type = "number", min = 0, max = 0.3, required = true },
			minGap = { type = "number", min = 0, max = 10, required = true }, -- seconds between two starts
			maxVoices = { type = "integer", min = 1, max = 8, required = true },
			range = { type = "number", min = 10, max = 400 }, -- studs until silence; absent = not positional
			loop = { type = "boolean", required = true },
			ids = { type = "list", element = { type = "string" }, maxItems = 6, required = true },
		},
	}
end

local function effect(id: string, volume: number, minGap: number, ids: { string }, range: number?): any
	return {
		id = id,
		bus = "effects",
		volume = volume,
		pitchSpread = 0.06,
		minGap = minGap,
		maxVoices = 4,
		range = range,
		loop = false,
		ids = ids,
	}
end

local function loop(id: string, bus: string, volume: number, ids: { string }): any
	return {
		id = id,
		bus = bus,
		volume = volume,
		pitchSpread = 0,
		minGap = 0,
		maxVoices = 1,
		loop = true,
		ids = ids,
	}
end

function SoundDefs.content(): any
	return {
		schemaVersion = SoundDefs.SCHEMA_VERSION,
		definitions = {
			effect(
				"hitEnemy",
				0.8,
				0.04,
				{ "rbxassetid://9113514914", "rbxassetid://9116197520", "rbxassetid://9116197517" },
				90
			),
			effect("hitSelf", 0.9, 0.15, { "rbxassetid://9113503354" }),
			effect(
				"swing",
				0.5,
				0.1,
				{ "rbxassetid://9119749931", "rbxassetid://9119750131", "rbxassetid://9119749263" }
			),
			effect("bowRelease", 0.6, 0.1, { "rbxassetid://9113166993" }),
			effect("enemyAttack", 0.8, 0.1, { "rbxassetid://9119691969" }, 80),
			effect("chestOpen", 0.8, 0.2, { "rbxassetid://9120833127" }, 60),
			effect("extractStart", 0.8, 1, { "rbxassetid://9113804189" }),
			effect("extractSuccess", 1, 1, { "rbxassetid://83315768373322" }),
			effect("extractCancel", 0.8, 1, { "rbxassetid://9114352428" }),
			loop("ambienceDay", "ambience", 1, { "rbxassetid://9112749254" }),
			loop("ambienceNight", "ambience", 1, { "rbxassetid://9112826701" }),
			loop("ambienceRain", "ambience", 1, { "rbxassetid://9112794265" }),
			loop("musicHub", "music", 1, { "rbxassetid://1843396925" }),
			loop("musicRealm", "music", 0.8, { "rbxassetid://1843397025" }),
			loop("musicCombat", "music", 1, { "rbxassetid://1843361046" }),
		},
	}
end

function SoundDefs.build(DR: any, envelope: any?): ({ [string]: Cue }?, { any })
	local registry, specProblems = DR.new(SoundDefs.spec())
	if registry == nil then
		return nil, specProblems
	end
	local ok, problems = registry:load(envelope or SoundDefs.content())
	if not ok then
		return nil, problems
	end
	local cues: { [string]: Cue } = {}
	for _, cue in ipairs(registry:all()) do
		cues[cue.id] = cue
	end
	return cues, {}
end

return table.freeze(SoundDefs)
