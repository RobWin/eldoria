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
	chance: number?,
	loop: boolean,
	ids: { string },
}

local SoundDefs = {}

SoundDefs.REGISTRY_NAME = "soundCues"
SoundDefs.SCHEMA_VERSION = 1
-- Bus gain; the audible volume is cue volume x bus gain.
SoundDefs.BUSES = table.freeze({ music = 0.35, ambience = 0.4, effects = 0.8 })
-- Studs until silence for the result of an own attack (hit, block, grunt, death), instead of the range of the cue: the
-- longest shot (300) plus the farthest zoom (128) and some rest, as the marks at the target. For play(), not for a cue.
SoundDefs.OWN_RANGE = 450
-- EnemyType attribute -> voice: the cues <voice>Idle, <voice>Attack, <voice>Hurt and <voice>Death; Idle and Death are
-- optional. Silent on purpose, no fitting sound is catalogued: Slime, Mushroom, StoneCreature, FireImp, YoungWyvern,
-- ForestGuardian, CaveTroll and Minotaur.
SoundDefs.ENEMY_VOICES = table.freeze({
	Goblin = "goblin",
	Kobold = "goblin",
	Wolf = "wolf",
	WildBoar = "boar",
	GiantRat = "rat",
	Bandit = "bandit",
	Skeleton = "skeleton",
	CaveSpider = "spider",
	OrcRaider = "goblin",
	DwarfOutlaw = "bandit",
	ElfRogue = "bandit",
	Zombie = "skeleton",
	SkeletonArcher = "skeleton",
	OrcShaman = "goblin",
	ShadowCultist = "bandit",
	Necromancer = "bandit",
})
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
			minGap = { type = "number", min = 0, max = 60, required = true }, -- seconds between two starts
			maxVoices = { type = "integer", min = 1, max = 8, required = true },
			range = { type = "number", min = 10, max = 400 }, -- studs until silence; absent = not positional
			chance = { type = "number", min = 0.05, max = 1 }, -- share of the requests that sound; absent = all
			loop = { type = "boolean", required = true },
			ids = { type = "list", element = { type = "string" }, maxItems = 8, required = true },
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

-- Single nature sound at a spot around the player (SoundDirector.SPOTS decides when and where).
local function nature(id: string, volume: number, ids: { string }, range: number?): any
	local cue = effect(id, volume, 2, ids, range)
	cue.bus = "ambience"
	cue.maxVoices = 2
	return cue
end

-- Grunt of a damaged enemy or player, on every hit: the limits leave room for the fastest weapon (0.35 s between hits)
-- with clips of up to 2 s.
local function hurt(id: string, ids: { string }, range: number, volume: number?): any
	local cue = effect(id, volume or 0.9, 0.05, ids, range)
	cue.maxVoices = 8
	return cue
end

-- Voice of the own character. Rare on purpose, except heroHurt: a repeated line gets annoying faster than a missing one.
local function hero(
	id: string,
	volume: number,
	minGap: number,
	chance: number,
	ids: { string },
	maxVoices: number?
): any
	local cue = effect(id, volume, minGap, ids)
	cue.maxVoices = maxVoices or 1
	cue.chance = chance
	return cue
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
			effect(
				"arrowHit",
				0.7,
				0.1,
				{ "rbxassetid://9113161143", "rbxassetid://9113161146", "rbxassetid://9113161406" },
				120
			),
			effect("weaponClash", 0.8, 0.15, {
				"rbxassetid://9119747138",
				"rbxassetid://9119747120",
				"rbxassetid://9119747163",
				"rbxassetid://9119072660",
			}, 90),
			effect("shieldBlock", 1.4, 0.1, { "rbxassetid://9119072660" }, 90),
			effect("swordBlock", 1.4, 0.1, {
				"rbxassetid://9119746592",
				"rbxassetid://9119746751",
				"rbxassetid://9119746598",
				"rbxassetid://9119746759",
			}, 90),
			effect("shieldBreak", 1, 0.3, { "rbxassetid://9120801590", "rbxassetid://9120965080" }, 90),
			effect("chestOpen", 0.8, 0.2, { "rbxassetid://9120833127" }, 60),
			effect("extractStart", 0.8, 1, { "rbxassetid://9113804189" }),
			effect("extractSuccess", 1, 1, { "rbxassetid://83315768373322" }),
			effect("extractCancel", 0.8, 1, { "rbxassetid://9114352428" }),
			effect("goblinIdle", 0.5, 2, {
				"rbxassetid://9114625189",
				"rbxassetid://9114625192",
				"rbxassetid://9114623727",
				"rbxassetid://9114624129",
			}, 70),
			effect("goblinAttack", 0.8, 0.3, {
				"rbxassetid://9114624345",
				"rbxassetid://9114624510",
				"rbxassetid://9114624507",
				"rbxassetid://9114625030",
			}, 90),
			effect("goblinDeath", 0.8, 0.3, { "rbxassetid://9114624768" }, 90),
			hurt("goblinHurt", { "rbxassetid://9114625192", "rbxassetid://9114623727" }, 90),
			effect(
				"wolfIdle",
				0.5,
				2,
				{ "rbxassetid://9120791804", "rbxassetid://9120788992", "rbxassetid://9120789029" },
				70
			),
			effect(
				"wolfAttack",
				0.8,
				0.3,
				{ "rbxassetid://9120790555", "rbxassetid://9120790847", "rbxassetid://9120788137" },
				90
			),
			hurt("wolfHurt", { "rbxassetid://9120791804" }, 90),
			effect(
				"boarIdle",
				0.5,
				2,
				{ "rbxassetid://9117358017", "rbxassetid://9117358258", "rbxassetid://9117357588" },
				70
			),
			effect(
				"boarAttack",
				0.8,
				0.3,
				{ "rbxassetid://9117360782", "rbxassetid://9117361061", "rbxassetid://9117360780" },
				90
			),
			effect("boarDeath", 0.8, 0.3, { "rbxassetid://9117361076" }, 90),
			hurt("boarHurt", { "rbxassetid://9117358258", "rbxassetid://9117357588" }, 90),
			effect(
				"ratIdle",
				0.5,
				2,
				{ "rbxassetid://9118058248", "rbxassetid://9118056709", "rbxassetid://9118059660" },
				50
			),
			effect("ratAttack", 0.7, 0.3, { "rbxassetid://9118055004" }, 70),
			hurt(
				"ratHurt",
				{ "rbxassetid://9118058248", "rbxassetid://9118056709", "rbxassetid://9118059660" },
				70,
				1.8 -- quiet clips
			),
			effect(
				"banditAttack",
				0.7,
				0.3,
				{ "rbxassetid://9120415730", "rbxassetid://9120415788", "rbxassetid://9120416077" },
				90
			),
			effect(
				"banditDeath",
				0.8,
				0.3,
				{ "rbxassetid://9125652949", "rbxassetid://9125652443", "rbxassetid://9125652427" },
				90
			),
			-- Also every damaged player (SoundDefs.hurtCue).
			hurt(
				"banditHurt",
				{ "rbxassetid://9125652949", "rbxassetid://9125652443", "rbxassetid://9125652427" },
				90
			),
			effect(
				"skeletonIdle",
				0.5,
				2,
				{ "rbxassetid://9113542363", "rbxassetid://9113542386", "rbxassetid://9113542208" },
				60
			),
			effect("skeletonAttack", 0.7, 0.3, { "rbxassetid://9113538757", "rbxassetid://9113540587" }, 80),
			effect("skeletonDeath", 0.8, 0.3, { "rbxassetid://9113546532" }, 80),
			hurt(
				"skeletonHurt",
				{ "rbxassetid://9113542363", "rbxassetid://9113542386", "rbxassetid://9113542208" },
				80
			),
			effect("spiderIdle", 0.5, 2, { "rbxassetid://9113991080" }, 60),
			effect("spiderAttack", 0.7, 0.3, { "rbxassetid://9113983657", "rbxassetid://9125475724" }, 80),
			effect("spiderDeath", 0.7, 0.3, { "rbxassetid://9125475729" }, 80),
			hurt("spiderHurt", { "rbxassetid://9125475729", "rbxassetid://9113991080" }, 80),
			hero(
				"heroJump",
				0.3,
				2,
				0.5,
				{ "rbxassetid://9120415873", "rbxassetid://9120415958", "rbxassetid://9120417141" }
			),
			hero("heroRoll", 0.5, 0.3, 1, { "rbxassetid://9113820124", "rbxassetid://9113819689" }),
			hero(
				"heroBump",
				0.4,
				6,
				0.8,
				{ "rbxassetid://9125651836", "rbxassetid://9125651372", "rbxassetid://9125651373" }
			),
			hero(
				"heroHurt",
				1,
				0.05,
				1,
				{ "rbxassetid://9125652466", "rbxassetid://9125652956", "rbxassetid://9125652133" },
				3
			),
			hero("heroTaunt", 0.6, 60, 1, {
				"rbxassetid://9116452494",
				"rbxassetid://9116452672",
				"rbxassetid://9116452512",
				"rbxassetid://9116452733",
				"rbxassetid://9116452741",
				"rbxassetid://9116452853",
			}),
			-- Spoken taunts, one voice per race. Own recordings (docs/AUDIO.md), in the order of the
			-- lines there.
			hero("heroTauntHumanEnglish", 0.7, 60, 1, {
				"rbxassetid://110745696198886",
				"rbxassetid://104781035439608",
				"rbxassetid://121316900578812",
				"rbxassetid://102744614473869",
			}),
			hero("heroTauntHumanGerman", 0.7, 60, 1, {
				"rbxassetid://109256837702365",
				"rbxassetid://137752033217529",
				"rbxassetid://137589617594185",
				"rbxassetid://137207521515590",
			}),
			hero("heroTauntElfEnglish", 0.7, 60, 1, {
				"rbxassetid://131044502578074",
				"rbxassetid://125762595231253",
				"rbxassetid://81805874006074",
				"rbxassetid://71334337875311",
			}),
			hero("heroTauntElfGerman", 0.7, 60, 1, {
				"rbxassetid://93573842290567",
				"rbxassetid://100459127611859",
				"rbxassetid://136835161362715",
				"rbxassetid://126626904567257",
			}),
			hero("heroTauntDwarfEnglish", 0.7, 60, 1, {
				"rbxassetid://108126947249372",
				"rbxassetid://84273140834352",
				"rbxassetid://76318663656007",
				"rbxassetid://84229462927224",
			}),
			hero("heroTauntDwarfGerman", 0.7, 60, 1, {
				"rbxassetid://128487179176964",
				"rbxassetid://95249625919011",
				"rbxassetid://93295958441611",
				"rbxassetid://95662338866892",
			}),
			hero("heroTauntOrcEnglish", 0.7, 60, 1, {
				"rbxassetid://139903847529552",
				"rbxassetid://96025658781804",
				"rbxassetid://85486292238208",
				"rbxassetid://124634052784230",
			}),
			hero("heroTauntOrcGerman", 0.7, 60, 1, {
				"rbxassetid://74908060752328",
				"rbxassetid://96156893729407",
				"rbxassetid://93587080911848",
				"rbxassetid://91043480178589",
			}),
			nature("raven", 1.2, {
				"rbxassetid://9118065645",
				"rbxassetid://9118067222",
				"rbxassetid://9118066001",
				"rbxassetid://9118066302",
			}, 200),
			nature("hawk", 0.9, { "rbxassetid://9125598512", "rbxassetid://9125598590" }, 300),
			nature(
				"wings",
				1,
				{ "rbxassetid://9113444792", "rbxassetid://9113444907", "rbxassetid://9120769674" },
				80
			),
			nature("owl", 1.2, {
				"rbxassetid://9117181540",
				"rbxassetid://9117181886",
				"rbxassetid://9117181875",
				"rbxassetid://9117181539",
			}, 200),
			nature("wolfHowl", 1.4, {
				"rbxassetid://9120789596",
				"rbxassetid://9120789309",
				"rbxassetid://9120790308",
				"rbxassetid://9120789619",
			}, 400),
			nature("rustle", 1, {
				"rbxassetid://9114518560",
				"rbxassetid://9114519078",
				"rbxassetid://9113581598",
				"rbxassetid://9114518245",
			}, 70),
			nature(
				"thunderFar",
				1.2,
				{ "rbxassetid://9120018172", "rbxassetid://9120018216", "rbxassetid://9120016488" }
			),
			nature(
				"thunderNear",
				1.8,
				{ "rbxassetid://9116282791", "rbxassetid://9116282544", "rbxassetid://9120016256" }
			),
			loop("ambienceDay", "ambience", 1, { "rbxassetid://9112749254" }),
			loop("ambienceForest", "ambience", 1, { "rbxassetid://9112781689" }),
			loop("ambienceNight", "ambience", 1, { "rbxassetid://9112826701" }),
			loop("ambienceRain", "ambience", 1, { "rbxassetid://9112794265" }),
			loop("ambienceStorm", "ambience", 1.2, { "rbxassetid://9112853422" }),
			loop("windLight", "ambience", 0.6, { "rbxassetid://9116258282" }),
			loop("windStrong", "ambience", 1, { "rbxassetid://9114057128" }),
			loop("musicHub", "music", 1, { "rbxassetid://1843396925" }),
		},
	}
end

local hasDeathVoice: { [string]: boolean } = {}
for _, cue in ipairs(SoundDefs.content().definitions) do
	local voice = string.match(cue.id, "^(%a+)Death$")
	if voice ~= nil and #cue.ids > 0 then
		hasDeathVoice[voice] = true
	end
end

-- Grunt of a damaged character, or nil for none. enemyType = its EnemyType attribute; nil = a player, who sounds human.
-- dead: the hit killed it; then only its death voice sounds, if it has one (EldoriaAudio plays it).
function SoundDefs.hurtCue(enemyType: string?, dead: boolean): string?
	if enemyType == nil then
		return "banditHurt"
	end
	local voice = SoundDefs.ENEMY_VOICES[enemyType]
	if voice == nil or (dead and hasDeathVoice[voice]) then
		return nil
	end
	return voice .. "Hurt"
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
