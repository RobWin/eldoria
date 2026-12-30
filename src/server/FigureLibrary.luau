--!strict
--[[
	Eldoria - figure enemies, people and player figures (ModuleScript, server only). Loads the uploaded figure
	assets (assets/catalog/roblox-asset-ids.md) of RACES, builds one rigid R15 rig per preset of RosterManifest,
	RobeliorRaceFigureManifest and BanditFigureManifest and publishes it as
	ServerStorage.EldoriaAssets.Creatures."<Type>_<presetId>", which AssetLibrary.GetCreature hands to the enemy
	spawner. Player races in RACE_KITS have no figure presets: their uploaded modular parts (KitRules) are
	built into a private mesh library that stays out of the DataModel. The rig logic comes from tools/roblox/test-roster/BuildRoster.luau and RosterRules.luau.

	  FigureLibrary.start()                          -- once, from the composition root; returns at once
	  FigureLibrary.settled(template)                -- false while an asset of that enemy type is still loading
	  FigureLibrary.awaitSettled()                   -- yields until all are settled, bounded
	  FigureLibrary.variantFor(template, u)          -- preset id of one enemy spawn; nil: enemyModel or the factory
	  FigureLibrary.spawnModel(race, presetIdOrSeed) -- unparented clone, nil while not loaded
	  FigureLibrary.topple(model, root, humanoid)    -- corpse of a figure enemy
	  FigureLibrary.librarySettled()                 -- false while an asset that is no bandit (ENEMY_KITS) is loading
	  FigureLibrary.awaitLibrarySettled()            -- yields until librarySettled, bounded
	  FigureLibrary.playerPreset(raceId, chosenId?)  -- preset id of a player of that race, nil: none (yet)
	  FigureLibrary.isBuilt(id)
	  FigureLibrary.wearPlan(id)                     -- plan, template for CharacterKitWear.wear; nil while not built
	  FigureLibrary.kitId(raceId, body?)             -- KITS id of that race and body (LookData.kitChoice().body), or nil;
	                                                 -- a male human gets Human_m_robelior (two assets) once it is built;
	                                                 -- nil also for a race with a ready-made figure (Orc) whose kit is not
	                                                 -- uploaded or could not be built: playerPreset is worn then
	  FigureLibrary.kitReady(raceId, body?)          -- that modular kit is built; without a body: any kit of the race;
	                                                 -- false for a male human while Human_m_robelior is loading
	  FigureLibrary.kitPlan(raceId, choice)          -- plan, library for CharacterKitWear.wear; nil while not built.
	                                                 -- choice: LookData.kitChoice,
	                                                 -- its body picks the kit; nil: the first preset of the kit
	  FigureLibrary.previewModel(raceId, choice?)    -- new unparented, anchored copy of what a player of that race wears;
	                                                 -- choice: LookData.kitChoice; nil while not built
	  FigureLibrary.mix(kitManifest, unit)           -- random allowed kit choice; unit(n) in [0, 1) per slot (pure)
	  FigureLibrary.enemyModel(template, unit)       -- new unparented figure of ENEMY_KITS; nil: use the
	                                                 -- CreatureFactory model

	A preset with a `cloth` entry in its manifest also wears a skinned cloak from a second asset, loaded in parallel. It
	keeps its bones and its imported size and carries the tag CLOTH_TAG; src/client/EldoriaCloth.client.luau swings it.
	Without that asset the figure is built without a cloak.
	The same entry on an option of a Robelior outfit (the cape) replaces the rigid meshes of that option for players and
	enemies; without the asset (id 0: not uploaded yet) they keep the rigid ones. previewModel always shows the rigid ones.
	Each outfit keeps its cape under its own key in the mesh library (Skin_Cloak for the knight, Skin_Cloak_<outfit> else).

	The Robelior man wears the knight. A second outfit, "leather", is added to the built kit when its own asset loads, and
	is worn only by a choice that names it; without it that choice wears the knight too.

	A preset that is not loaded leaves the enemy with its CreatureFactory model. Studio behaviour is UNVERIFIED.
]]

local FigureLibrary = {}

FigureLibrary.SOURCE = "FigureLibrary" -- attribute "Source" of a published template
FigureLibrary.LOAD_TIMEOUT = 20 -- seconds per attempt
FigureLibrary.LOAD_ATTEMPTS = 2
-- Upper bound of awaitSettled: longer than all attempts of one asset.
FigureLibrary.SETTLE_TIMEOUT = FigureLibrary.LOAD_ATTEMPTS * FigureLibrary.LOAD_TIMEOUT + 10
FigureLibrary.TOPPLE_SECONDS = 0.4
local TOPPLE_LIFT = 0.5 -- studs, so the body does not lie half in the ground
local POLL = 0.1
FigureLibrary.CLOTH_TAG = "EldoriaCloth" -- CollectionService tag, read by EldoriaCloth.client.luau
local CLOTH_KEY = "Skin_Cloak" -- name of the cloak in a template, and of the knight's in the mesh library of a kit
local CLOTH_SIZE_TOLERANCE = 0.02 -- studs; the bones only fit the size of the file, so another size is a wrong asset

-- The Robelior races take their asset ids from their manifest, which names the figure and its cloak together.
local raceFigures = require((script :: any).Parent.RobeliorRaceFigureManifest) :: any
local function raceAssetId(raceId: string): number
	for _, race in raceFigures.races do
		if race.id == raceId then
			return race.assetId
		end
	end
	error(`{raceId}: not in RobeliorRaceFigureManifest`)
end

-- One entry per loaded race of the manifests: the enemy type it belongs to and its uploaded asset. playerOnly: no
-- enemy wears it (variantFor), although it is settled with that enemy type.
export type Race = { race: string, template: string, assetId: number, playerOnly: boolean? }
FigureLibrary.RACES = {
	{ race = "robelior_orc", template = "OrcRaider", assetId = raceAssetId("robelior_orc") },
	{ race = "robelior_dwarf", template = "DwarfOutlaw", assetId = raceAssetId("robelior_dwarf") },
	{ race = "robelior_elf_m", template = "ElfRogue", assetId = raceAssetId("robelior_elf_m") },
	{ race = "elf_f", template = "ElfRogue", assetId = 100093920669602, playerOnly = true },
	{ race = "bandit_a", template = "Bandit", assetId = 88602491481972 },
	{ race = "bandit_b", template = "Bandit", assetId = 127684222239556 },
	{ race = "bandit_c", template = "Bandit", assetId = 78838652016443 },
	{ race = "bandit_d", template = "Bandit", assetId = 120217995772565 },
	{ race = "bandit_e", template = "Bandit", assetId = 130698752641485 },
	{ race = "bandit_f", template = "Bandit", assetId = 109278802390473 },
} :: { Race }
-- Player races (RaceData ids) and their manifest races, the default first; Human wears a modular kit instead
-- (RACE_KITS), Orc too as soon as that kit is built.
FigureLibrary.PLAYER_RACES = {
	Elf = { "robelior_elf_m", "elf_f" },
	Orc = { "robelior_orc" },
	Dwarf = { "robelior_dwarf" },
} :: { [string]: { string } }
-- Modular kits, one entry per figure id; manifest: name of the sibling module with the KitManifest shape.
-- knightAssetId / knightManifest: a kit of two assets (Robelior); id 0 means not uploaded yet. leather*: its second outfit,
-- optional: the kit is the same without it.
export type Kit = {
	manifest: string,
	assetId: number,
	knightManifest: string?,
	knightAssetId: number?,
	leatherManifest: string?,
	leatherAssetId: number?,
}
-- Uploaded assets of the Robelior male human (base body with faces/hair/beards, and the knight pieces). 0 = not
-- uploaded: the kit is skipped at once, no load, and Human_m (then the legacy body) is worn.
FigureLibrary.ROBELIOR_BASE_ASSET_ID = 125711025222852
FigureLibrary.ROBELIOR_KNIGHT_ASSET_ID = 101360452151432
FigureLibrary.ROBELIOR_LEATHER_ASSET_ID = 0 -- the leather armour, not uploaded yet; its cape: KitManifestRobeliorHumanMLeather
local ROBELIOR = "Human_m_robelior"
local KNIGHT, LEATHER = "knight_lion", "leather" -- outfit options of that kit
-- The modular Robelior races: KITS id -> manifest. Each names its uploaded assets itself (assetId, mouthAssetId); 0 =
-- not uploaded: nothing is loaded and players keep the ready-made figure, which is also the first preset of the kit.
-- The ids are not "Orc" or "Dwarf": the attribute EldoriaFigure "kit_dwarf" stands for the older dwarf kit (EquipmentVisuals).
local RACE_KIT_MANIFESTS = {
	robelior_orc = "KitManifestRobeliorOrc",
}
-- Player races dressed from separately chosen parts.
FigureLibrary.KITS = {
	Human_m = { manifest = "KitManifestHumanM", assetId = 92413348831447 },
	Human_f = { manifest = "KitManifestHumanF", assetId = 71970169358468 },
	-- Not in RACE_KITS: kitId prefers it for a male human once it is built.
	[ROBELIOR] = {
		manifest = "KitManifestRobeliorHumanM",
		assetId = FigureLibrary.ROBELIOR_BASE_ASSET_ID,
		knightManifest = "KitManifestRobeliorHumanMKnight",
		knightAssetId = FigureLibrary.ROBELIOR_KNIGHT_ASSET_ID,
		leatherManifest = "KitManifestRobeliorHumanMLeather",
		leatherAssetId = FigureLibrary.ROBELIOR_LEATHER_ASSET_ID,
	},
} :: { [string]: Kit }
FigureLibrary.KIT_MOUTHS = {} :: { [string]: number } -- [EldoriaFigure id] = mouth asset, read by MouthLibrary
for id, name in RACE_KIT_MANIFESTS do
	local kitData = require((script :: any).Parent[name]) :: any
	FigureLibrary.KITS[id] = { manifest = name, assetId = kitData.assetId }
	FigureLibrary.KIT_MOUTHS["kit_" .. id] = kitData.mouthAssetId
end
-- Player race (RaceData id) -> body (LookData kitBody) -> KITS id; "default" for a race with a single body.
FigureLibrary.RACE_KITS = {
	Human = { m = "Human_m", f = "Human_f" },
	Orc = { default = "robelior_orc" },
} :: { [string]: { [string]: string } }
-- Enemy types (config.Template) whose figure is built from a kit of KITS while none of their presets (RACES) is
-- built. outfit: the one they all wear; outfitTint: RGB multiplied into the outfit layers only, so that a
-- bandit is no lion knight.
export type EnemyKit = { kit: string, label: string, outfit: string, outfitTint: { number } }
FigureLibrary.ENEMY_KITS = {
	Bandit = { kit = ROBELIOR, label = "Bandit", outfit = KNIGHT, outfitTint = { 112, 78, 52 } },
} :: { [string]: EnemyKit }
-- spawnModel also takes these.
local RACE_GROUPS: { [string]: { string } } = {
	elf = { "robelior_elf_m", "elf_f" },
	orc = { "robelior_orc" },
	dwarf = { "robelior_dwarf" },
}

FigureLibrary.PARTS = {
	"Head",
	"UpperTorso",
	"LowerTorso",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"LeftFoot",
	"RightUpperLeg",
	"RightLowerLeg",
	"RightFoot",
}
local MAX_ID_LENGTH = 64
local SHAPE_TOLERANCE = 0.03 -- how far the three size ratios (manifest / imported) of a mesh may differ
local SOLID: { [string]: boolean } = { Head = true, UpperTorso = true, LowerTorso = true }

-- Rig attachment name (without "RigAttachment"), parent part, child part, Motor6D name. The motor names are the
-- ones of CreaturePose.Joints where the client animates them.
local JOINTS = {
	{ "Root", "HumanoidRootPart", "LowerTorso", "Root" },
	{ "Waist", "LowerTorso", "UpperTorso", "Waist" },
	{ "Neck", "UpperTorso", "Head", "Neck" },
	{ "LeftShoulder", "UpperTorso", "LeftUpperArm", "Shoulder_L" },
	{ "LeftElbow", "LeftUpperArm", "LeftLowerArm", "Elbow_L" },
	{ "LeftWrist", "LeftLowerArm", "LeftHand", "Wrist_L" },
	{ "RightShoulder", "UpperTorso", "RightUpperArm", "Shoulder_R" },
	{ "RightElbow", "RightUpperArm", "RightLowerArm", "Elbow_R" },
	{ "RightWrist", "RightLowerArm", "RightHand", "Wrist_R" },
	{ "LeftHip", "LowerTorso", "LeftUpperLeg", "Hip_L" },
	{ "LeftKnee", "LeftUpperLeg", "LeftLowerLeg", "Knee_L" },
	{ "LeftAnkle", "LeftLowerLeg", "LeftFoot", "Ankle_L" },
	{ "RightHip", "LowerTorso", "RightUpperLeg", "Hip_R" },
	{ "RightKnee", "RightUpperLeg", "RightLowerLeg", "Knee_R" },
	{ "RightAnkle", "RightLowerLeg", "RightFoot", "Ankle_R" },
}

local manifest: any = nil
local built: { [string]: any } = {} -- [presetId] = published template
local kits: { [string]: any } = {} -- [KITS id] = { manifest, library, turn }, only complete ones
local started = false
local pending: { [string]: number } = {} -- [template] = assets that have neither loaded nor failed
for _, entry in FigureLibrary.RACES do
	pending[entry.template] = (pending[entry.template] or 0) + 1
end
for id in FigureLibrary.KITS do
	pending["kit_" .. id] = 1 -- so that librarySettled and awaitSettled include the kit
end
for template in FigureLibrary.ENEMY_KITS do
	pending[template] = (pending[template] or 0) + 1 -- spawners ask settled(template); settled with its kit
end

local function getManifest(): any
	if manifest == nil then
		local races = table.clone((require((script :: any).Parent.RosterManifest) :: any).races)
		for _, more in
			{
				raceFigures,
				require((script :: any).Parent.BanditFigureManifest) :: any,
			}
		do
			for _, race in more.races do
				table.insert(races, race)
			end
		end
		manifest = { races = races }
	end
	return manifest
end

-- The meshes of one body part of a preset: "Head", then "Head__2", "Head__3", ... as far as the manifest lists them.
local function meshKeys(preset: any, partName: string): { string }
	local keys = { partName }
	while preset.mesh[`{partName}__{#keys + 1}`] do
		table.insert(keys, `{partName}__{#keys + 1}`)
	end
	return keys
end

local function isTriple(value: any, positive: boolean): boolean
	if type(value) ~= "table" or #value ~= 3 then
		return false
	end
	for _, v in value do
		if type(v) ~= "number" or v ~= v or math.abs(v) >= 100 or (positive and v <= 0) then
			return false
		end
	end
	return true
end

-- What is wrong with the cloth entry of a preset, nil when it is usable.
local function clothProblem(cloth: any): string?
	if type(cloth) ~= "table" or cloth.kind ~= "cloak" then
		return "unknown kind"
	end
	local id = cloth.assetId
	if type(id) ~= "number" or id ~= id or id <= 0 or id >= 2 ^ 53 or math.floor(id) ~= id then
		return "bad assetId"
	end
	if type(cloth.mesh) ~= "string" or cloth.mesh == "" then
		return "no mesh name"
	end
	if not table.find(FigureLibrary.PARTS, cloth.part) then
		return "unknown part"
	end
	if not isTriple(cloth.offset, false) or not isTriple(cloth.size, true) then
		return "bad offset or size"
	end
	return nil
end

-- Every problem of a manifest (empty when it is usable): duplicate or missing ids, missing parts, hip heights.
function FigureLibrary.manifestProblems(data: any): { string }
	local problems: { string } = {}
	if type(data) ~= "table" or type(data.races) ~= "table" or #data.races == 0 then
		return { "manifest has no races" }
	end
	local seen: { [string]: boolean } = {}
	local seenRaces: { [any]: boolean } = {}
	for _, race in data.races do
		if seenRaces[race.id] then
			table.insert(problems, `{race.id}: duplicate race id`)
		end
		seenRaces[race.id] = true
		for _, part in FigureLibrary.PARTS do
			if type(race.body) ~= "table" or race.body[part] == nil then
				table.insert(problems, `{race.id}: body part {part} is missing`)
			end
		end
		for _, preset in race.presets or {} do
			local id = preset.id
			if type(id) ~= "string" or id == "" or #id > MAX_ID_LENGTH then
				table.insert(problems, `{race.id}: a preset has no valid id`)
				continue
			end
			if seen[id] then
				table.insert(problems, `{id}: duplicate id`)
			end
			seen[id] = true
			if type(preset.hipHeight) ~= "number" or not (preset.hipHeight > 0 and preset.hipHeight < 20) then
				table.insert(problems, `{id}: bad hipHeight`)
			end
			for _, part in FigureLibrary.PARTS do
				if type(preset.mesh) ~= "table" or preset.mesh[part] == nil then
					table.insert(problems, `{id}: mesh {part} is missing`)
				end
			end
			local cloth = if preset.cloth ~= nil then clothProblem(preset.cloth) else nil
			if cloth then
				table.insert(problems, `{id}: cloth: {cloth}`)
			end
		end
	end
	return problems
end

local function manifestRace(data: any, raceId: string): any
	for _, race in data.races do
		if race.id == raceId then
			return race
		end
	end
	return nil
end

-- Preset ids of the given races, in manifest order.
local function presetIds(raceIds: { string }): { string }
	local ids = {}
	local data = getManifest()
	for _, raceId in raceIds do
		local race = manifestRace(data, raceId)
		for _, preset in if race then race.presets else {} do
			table.insert(ids, preset.id)
		end
	end
	return ids
end

local function builtOnly(ids: { string }): { string }
	local out = {}
	for _, id in ids do
		if built[id] then
			table.insert(out, id)
		end
	end
	return out
end

-- The preset of one spawn of an enemy type, u in [0, 1): among the loaded ones, else among all of them (the
-- CreatureFactory model is used then). nil for a type without figures, and for a type of ENEMY_KITS without a loaded
-- one: enemyModel or the CreatureFactory gives its look then.
function FigureLibrary.variantFor(template: any, u: number): string?
	local raceIds = {}
	for _, entry in FigureLibrary.RACES do
		if entry.template == template and not entry.playerOnly then
			table.insert(raceIds, entry.race)
		end
	end
	if #raceIds == 0 then
		return nil
	end
	local ids = presetIds(raceIds)
	local pool = builtOnly(ids)
	if #pool == 0 then
		if FigureLibrary.ENEMY_KITS[template] then
			return nil
		end
		pool = ids
	end
	return pool[math.min(#pool, math.floor(u * #pool) + 1)]
end

-- An unparented copy of one person: race "orc", "dwarf", "elf" or a race of RACES ("elf_f"); a preset id of that race,
-- or an integer seed. nil while that preset is not loaded. These people do not animate.
function FigureLibrary.spawnModel(race: string, presetIdOrSeed: any): any
	local raceIds = RACE_GROUPS[race]
	if not raceIds then
		for _, entry in FigureLibrary.RACES do
			if entry.race == race then
				raceIds = { race }
			end
		end
	end
	if not raceIds then
		return nil
	end
	local ids = presetIds(raceIds)
	local id: string? = nil
	if type(presetIdOrSeed) == "string" then
		id = if table.find(ids, presetIdOrSeed) then presetIdOrSeed else nil
	elseif type(presetIdOrSeed) == "number" and math.abs(presetIdOrSeed) < 2 ^ 53 then
		local pool = builtOnly(ids)
		if #pool > 0 then
			id = pool[math.floor(presetIdOrSeed) % #pool + 1]
		end
	end
	local template = if id then built[id] else nil
	return if template then template:Clone() else nil
end

-- True when nothing more will be loaded for this enemy type, whether it worked or not. Also for other types.
function FigureLibrary.settled(template: any): boolean
	return (pending[template] or 0) == 0
end

local function allSettled(): boolean
	return next(pending) == nil
end

-- Everything but the types of ENEMY_KITS: players do not wear those, so their look must not wait for them.
function FigureLibrary.librarySettled(): boolean
	for template in pending do
		if not FigureLibrary.ENEMY_KITS[template] then
			return false
		end
	end
	return true
end

local function awaitDone(done: () -> boolean, wait: ((number) -> ())?): boolean
	local pause: (number) -> () = wait or task.wait
	local waited = 0
	while not done() and waited < FigureLibrary.SETTLE_TIMEOUT do
		pause(POLL)
		waited += POLL
	end
	return done()
end

-- Waits until every figure type is settled, at most SETTLE_TIMEOUT. false after the timeout. Yields.
function FigureLibrary.awaitSettled(wait: ((number) -> ())?): boolean
	return awaitDone(allSettled, wait)
end

-- The same for librarySettled.
function FigureLibrary.awaitLibrarySettled(wait: ((number) -> ())?): boolean
	return awaitDone(FigureLibrary.librarySettled, wait)
end

function FigureLibrary.isBuilt(id: any): boolean
	return built[id] ~= nil
end

-- The chosen preset when it is built and of that race. Else nil while the race's default template is loading (for
-- elves both assets), then the first built one in manifest order (the default when it is built), else nil.
function FigureLibrary.playerPreset(raceId: any, chosenId: any?): string?
	local raceIds = FigureLibrary.PLAYER_RACES[raceId]
	if not raceIds then
		return nil
	end
	local ids = presetIds(raceIds)
	local pool = builtOnly(ids)
	if table.find(pool, chosenId) then
		return chosenId :: any
	end
	for _, entry in FigureLibrary.RACES do
		if entry.race == raceIds[1] and not FigureLibrary.settled(entry.template) then
			return nil
		end
	end
	return pool[1]
end

-- A CharacterKitWear plan of one built preset and the template it takes its meshes from. The character keeps its own
-- R15 parts (hidden, in the figure's sizes and joints) and wears the figure's Skin_* meshes as welded layers.
function FigureLibrary.wearPlan(id: any): (any, any)
	local template = built[id]
	if not template then
		return nil, nil
	end
	for _, race in getManifest().races do
		for _, preset in race.presets do
			if preset.id ~= id then
				continue
			end
			local plan = { hipHeight = preset.hipHeight, hideBody = true, parts = {}, layers = {} }
			for _, partName in FigureLibrary.PARTS do
				local body = race.body[partName]
				plan.parts[partName] = { size = body.size, attachments = body.attachments }
				for _, meshKey in meshKeys(preset, partName) do
					local key = "Skin_" .. meshKey
					table.insert(plan.layers, {
						part = partName,
						key = key,
						size = preset.mesh[meshKey][2],
						frame = template:FindFirstChild(key):FindFirstChild("SkinWeld").C0,
					})
				end
			end
			local cloth = template:FindFirstChild(CLOTH_KEY)
			if cloth then
				local size = cloth.Size
				table.insert(plan.layers, {
					part = preset.cloth.part,
					key = CLOTH_KEY,
					size = { size.X, size.Y, size.Z }, -- the imported one, see prepareCloth
					frame = cloth:FindFirstChild("SkinWeld").C0,
				})
			end
			return plan, template
		end
	end
	return nil, nil
end

local function settle(template: string)
	local left = (pending[template] or 0) - 1
	pending[template] = if left > 0 then left else nil
end

-- Templates of another library (WildlifeLibrary: "Wolf") that settled() and awaitSettled() also wait for.
function FigureLibrary.reserve(template: string)
	pending[template] = (pending[template] or 0) + 1
end

function FigureLibrary.release(template: string)
	settle(template)
end

local function vec(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

local function newPart(name: string, size: Vector3, solid: boolean): any
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Transparency = 1
	part.CanCollide = solid
	part.Anchored = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

local function addAttachment(part: any, name: string, position: Vector3)
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	-- Grips point down the hand, as on the default R15 body (assets/specs/r15-reference-rig.json).
	local turn = if name:match("GripAttachment$") then CFrame.Angles(-math.pi / 2, 0, 0) else CFrame.new()
	attachment.CFrame = CFrame.new(position) * turn
	attachment.Parent = part
end

-- Turn from the imported mesh axes to Roblox character axes (left = -X, front = -Z), measured on the preset itself.
local function meshTurn(id: string, found: { [string]: any }): CFrame
	local left, right, head = found.LeftUpperArm, found.RightUpperArm, found.Head
	local across = left.CFrame:VectorToObjectSpace(left.CFrame.Position - right.CFrame.Position)
	local up = left.CFrame:VectorToObjectSpace(head.CFrame.Position - found.LeftFoot.CFrame.Position)
	assert(
		across.Magnitude > 0.1 and math.abs(across.X) > 0.9 * across.Magnitude and up.Y > 0.9 * up.Magnitude,
		`{id}: the imported parts do not keep their layout`
	)
	return if across.X > 0 then CFrame.Angles(0, math.pi, 0) else CFrame.new()
end

local function setDisplayOnly(mesh: any)
	mesh.Color = Color3.new(1, 1, 1) -- vertex colours are multiplied by it
	mesh.Material = Enum.Material.SmoothPlastic
	mesh.Transparency = 0
	mesh.Anchored = false
	mesh.Massless = true
	mesh.CanCollide = false
	mesh.CanTouch = false
	mesh.CanQuery = false
end

-- A clean copy of an imported mesh at its manifest size; the caller places and welds it.
local function prepareMesh(source: any, size: Vector3): any
	local from = source.Size
	local x, y, z = size.X / from.X, size.Y / from.Y, size.Z / from.Z
	assert(
		math.max(x, y, z) / math.min(x, y, z) < 1 + SHAPE_TOLERANCE,
		`{source.Name}: proportions differ from the manifest (stale asset?)`
	)
	local mesh = source:Clone()
	mesh:ClearAllChildren()
	mesh.Size = size
	setDisplayOnly(mesh)
	return mesh
end

-- A clean copy of an imported skinned mesh: only its bones stay. Its size stays too: a resize would not move the bones.
local function prepareCloth(source: any, size: Vector3): any
	assert(
		(source.Size - size).Magnitude < CLOTH_SIZE_TOLERANCE,
		`{source.Name}: size differs from the manifest (stale asset or wrong scale?)`
	)
	local mesh = source:Clone()
	for _, item in mesh:GetDescendants() do
		if not item:IsA("Bone") then
			item:Destroy()
		end
	end
	assert(mesh:FindFirstChildWhichIsA("Bone", true), `{source.Name}: the mesh has no bones`)
	setDisplayOnly(mesh)
	return mesh
end

local function weldMesh(mesh: any, body: any, frame: CFrame)
	mesh.CFrame = body.CFrame * frame
	mesh.Parent = body.Parent
	local weld = Instance.new("Weld")
	weld.Name = "SkinWeld"
	weld.Part0 = body
	weld.Part1 = mesh
	weld.C0 = frame
	weld.Parent = mesh
end

local function addMesh(source: any, body: any, offset: Vector3, size: Vector3, turn: CFrame): any
	local mesh = prepareMesh(source, size)
	mesh.Name = "Skin_" .. body.Name -- must not be a limb name, the Animator finds limbs by name
	weldMesh(mesh, body, CFrame.new(offset) * turn)
	return mesh
end

-- The rigid R15 rig of an enemy figure without its meshes: the model and its parts by name.
local function buildRig(id: string, label: string, bodies: any, hipHeight: number): (any, { [string]: any })
	local model = Instance.new("Model")
	model.Name = id
	local parts: { [string]: any } = {}
	local rootSize = Vector3.new(2, 2, 1)
	local root = newPart("HumanoidRootPart", rootSize, false)
	root.CFrame = CFrame.new(0, hipHeight + rootSize.Y / 2, 0)
	addAttachment(root, "RootAttachment", Vector3.new(0, 0, 0))
	addAttachment(root, "RootRigAttachment", Vector3.new(0, -rootSize.Y / 2, 0))
	root.Parent = model
	parts.HumanoidRootPart = root
	for _, partName in FigureLibrary.PARTS do
		local body = bodies[partName]
		local part = newPart(partName, vec(body.size), SOLID[partName] == true)
		for name, position in body.attachments do
			addAttachment(part, name, vec(position))
		end
		part.Parent = model
		parts[partName] = part
	end
	for _, joint in JOINTS do
		local name, parent, child = joint[1], parts[joint[2]], parts[joint[3]]
		local a = parent:FindFirstChild(name .. "RigAttachment")
		local b = child:FindFirstChild(name .. "RigAttachment")
		assert(a and b, `{id}: joint {name} has no attachment pair`)
		child.CFrame = parent.CFrame * a.CFrame * b.CFrame:Inverse()
		local motor = Instance.new("Motor6D")
		motor.Name = joint[4]
		motor.Part0 = parent
		motor.Part1 = child
		motor.C0 = a.CFrame
		motor.C1 = b.CFrame
		motor.Parent = child
	end
	model.PrimaryPart = root

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.AutomaticScalingEnabled = false -- otherwise the engine rescales the parts and overwrites HipHeight
	humanoid.HipHeight = hipHeight
	humanoid.DisplayName = label
	humanoid.BreakJointsOnDeath = false -- the corpse topples as one piece
	local animator = Instance.new("Animator")
	animator.Parent = humanoid
	humanoid.Parent = model

	model:SetAttribute("RigStyle", "Parts")
	model:SetAttribute("RigKind", "Biped")
	model:SetAttribute("ReviewStatus", "Approved")
	model:SetAttribute("Source", FigureLibrary.SOURCE)
	return model, parts
end

-- The asset names its meshes <presetId>__<key>; an asset of a single preset may name them just <key> (meshKeys).
local function buildPreset(race: any, preset: any, meshes: { [string]: any }): any
	local found: { [string]: any } = {}
	for _, partName in FigureLibrary.PARTS do
		for _, key in meshKeys(preset, partName) do
			local mesh = meshes[`{preset.id}__{key}`] or (#race.presets == 1 and meshes[key])
			assert(mesh, `{preset.id}__{key}: mesh not found (or twice) in the asset`)
			found[key] = mesh
		end
	end
	local turn = meshTurn(preset.id, found)
	local model, parts = buildRig(preset.id, preset.name, race.body, preset.hipHeight)
	for _, partName in FigureLibrary.PARTS do
		for _, key in meshKeys(preset, partName) do
			local spec = preset.mesh[key]
			local mesh = addMesh(found[key], parts[partName], vec(spec[1]), vec(spec[2]), turn)
			mesh.Name = "Skin_" .. key -- unique also for the second mesh of a part
		end
	end
	return model
end

-- The MeshParts of a loaded asset by name, without its scripts; a name used twice gives none.
local function meshesOf(asset: any): { [string]: any }
	for _, item in asset:GetDescendants() do
		if item:IsA("LuaSourceContainer") then
			item:Destroy()
		end
	end
	local meshes: { [string]: any } = {}
	local twice: { [string]: boolean } = {}
	for _, item in asset:GetDescendants() do
		if item:IsA("MeshPart") then
			if meshes[item.Name] then
				twice[item.Name] = true
			end
			meshes[item.Name] = item
		end
	end
	for name in twice do
		meshes[name] = nil
	end
	return meshes
end

-- The skinned mesh of a cloth entry, named (cloth.key, else CLOTH_KEY) and tagged, without a parent.
local function clothFrom(cloth: any, asset: any): any
	local source = meshesOf(asset)[cloth.mesh]
	assert(source, `{cloth.mesh}: mesh not found (or twice) in the asset`)
	local mesh = prepareCloth(source, vec(cloth.size))
	mesh.Name = cloth.key or CLOTH_KEY
	mesh:AddTag(FigureLibrary.CLOTH_TAG)
	return mesh
end

-- The skinned cloak of a preset on its rig. The imported axes of a skinned mesh are the Roblox ones (tested with the
-- asset spike_flexcloak_elf_v3), so it is not turned like the other meshes. Raises before the rig is changed.
local function addCloth(model: any, cloth: any, asset: any)
	local mesh = clothFrom(cloth, asset)
	weldMesh(mesh, model:FindFirstChild(cloth.part), CFrame.new(vec(cloth.offset)))
end

-- Builds and publishes every preset of one loaded asset; a broken preset is reported and skipped, a broken or missing
-- cloak (cloths: [presetId] = loaded asset) only left out.
local function publish(entry: any, asset: any, cloths: any, creatures: any, report: (string) -> ())
	local meshes = meshesOf(asset)
	local data = getManifest()
	local race = manifestRace(data, entry.race)
	if not race then
		report(`{entry.race}: not in the manifest`)
		return
	end
	for _, preset in race.presets do
		local ok, result = pcall(function()
			local name = `{entry.template}_{preset.id}`
			local existing = creatures:FindFirstChild(name)
			if existing and existing:GetAttribute("Source") ~= FigureLibrary.SOURCE then
				return nil -- a hand-authored template stays
			end
			local model = buildPreset(race, preset, meshes)
			model.Name = name
			if cloths[preset.id] then
				local worn, problem = pcall(addCloth, model, preset.cloth, cloths[preset.id])
				if not worn then
					report(`{preset.id} has no cloak: {problem}`)
				end
			end
			if existing then
				existing:Destroy()
			end
			model.Parent = creatures -- complete before it is visible
			return model
		end)
		if not ok then
			report(tostring(result))
		elseif result then
			built[preset.id] = result
		end
	end
end

-- The mesh library of one modular kit: hidden R15 parts with their attachments and every mesh under its own name.
-- All or nothing: any missing, double or misshapen mesh raises.
local function buildKitFrom(id: string, kitData: any, meshes: { [string]: any }): any
	for name in kitData.meshes do
		assert(meshes[name], `{name}: mesh not found (or twice) in the asset`)
	end
	-- A kit with bodyVariants names its bare body "base", the others name it after their race.
	local body = `body__{if kitData.bodyVariants then "base" else kitData.race}__`
	local turn = meshTurn(`kit {kitData.race}`, {
		LeftUpperArm = meshes[body .. "LeftUpperArm__skin"],
		RightUpperArm = meshes[body .. "RightUpperArm__skin"],
		LeftFoot = meshes[body .. "LeftFoot__skin"],
		Head = meshes[`face__{kitData.slots.face.default}__Head__skin`],
	})
	local library = Instance.new("Folder")
	library.Name = "Kit" .. id
	library:SetAttribute("ReviewStatus", "Approved")
	local root = newPart("HumanoidRootPart", Vector3.new(2, 2, 1), false)
	addAttachment(root, "RootAttachment", Vector3.new(0, 0, 0))
	addAttachment(root, "RootRigAttachment", Vector3.new(0, -root.Size.Y / 2, 0))
	root.Parent = library
	for _, partName in FigureLibrary.PARTS do
		local spec = kitData.body[partName]
		assert(spec, `{partName}: not in the kit body`)
		local part = newPart(partName, vec(spec.size), SOLID[partName] == true)
		for name, position in spec.attachments do
			addAttachment(part, name, vec(position))
		end
		part.Parent = library
	end
	for name, spec in kitData.meshes do
		local mesh = prepareMesh(meshes[name], vec(spec.size))
		mesh.Name = name
		mesh.Parent = library
	end
	return { manifest = kitData, library = library, turn = turn }
end

local function buildKit(id: string, kitData: any, asset: any): any
	return buildKitFrom(id, kitData, meshesOf(asset))
end

local function sortedKeys(map: any): { string }
	local keys = {}
	for key in map do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

-- The skinned cape of an outfit fragment and the piece it belongs to, nil when it has none.
local function fragmentCloth(fragment: any): (any, any)
	for _, slot in sortedKeys(fragment.slots) do
		for _, piece in fragment.slots[slot].options do
			if slot ~= "outfit" and piece.cloth then
				return piece.cloth, piece
			end
		end
	end
	return nil, nil
end

-- The Robelior kit as one manifest: the base with all pieces of an outfit fragment folded into one outfit option, named like
-- the fragment's own (knight_lion, leather), because KitRules.plan draws only the chosen face, hairstyle, beard, headgear,
-- outfit, legs, shins and footwear and ignores the colourway of an outfit. A cloth entry goes along as option.cloth; its
-- `replaces` lists the rigid meshes of the same piece, which stay in `meshes` as the fallback, its `key` is the name of the
-- skinned mesh in the library. base may already hold another outfit. Copies only: the required fragments stay as they are.
local function mergeRobelior(base: any, fragment: any): any
	local meshes: { [string]: any } = table.clone(base.meshes)
	for key, mesh in fragment.meshes do
		assert(meshes[key] == nil, `{key}: in both Robelior fragments`)
		meshes[key] = mesh
	end
	local outfitId = fragment.slots.outfit.default
	local option = fragment.slots.outfit.options[outfitId]
	assert(base.slots.outfit.options[outfitId] == nil, `{outfitId}: outfit in both Robelior fragments`)
	local list: { string } = {}
	local seen: { [string]: boolean } = {}
	local function add(keys: { string }?)
		for _, key in keys or {} do
			if not seen[key] then
				seen[key] = true
				table.insert(list, key)
			end
		end
	end
	add(option.meshes)
	for _, slot in sortedKeys(fragment.slots) do
		for _, id in sortedKeys(fragment.slots[slot].options) do
			local piece = fragment.slots[slot].options[id]
			if slot ~= "outfit" then
				add(piece.meshes)
				add(piece.colourway)
			end
		end
	end
	local entry, cape = fragmentCloth(fragment)
	local cloth: any = nil
	if entry then
		cloth = table.clone(entry)
		cloth.replaces = cape.colourway
		cloth.key = if outfitId == KNIGHT then CLOTH_KEY else `{CLOTH_KEY}_{outfitId}`
	end
	local options: { [string]: any } = table.clone(base.slots.outfit.options)
	options[outfitId] = {
		description = option.description,
		meshes = list,
		hipHeight = option.hipHeight,
		replacesBody = option.replacesBody,
		cloth = cloth,
	}
	local slots: { [string]: any } = table.clone(base.slots)
	local outfit: { [string]: any } = table.clone(base.slots.outfit)
	outfit.options = options
	slots.outfit = outfit
	local merged: { [string]: any } = table.clone(base)
	merged.meshes = meshes
	merged.slots = slots
	return merged
end
FigureLibrary.mergeRobelior = mergeRobelior

-- Adds the outfit of a fragment and its loaded asset to a built kit. Raises before the kit is changed. The asset lies like
-- the kit's own (kit.turn).
local function addOutfit(kit: any, fragment: any, asset: any)
	local merged = mergeRobelior(kit.manifest, fragment)
	local problems = (require((script :: any).Parent.KitRules) :: any).problems(merged)
	assert(#problems == 0, table.concat(problems, "; "))
	local meshes = meshesOf(asset)
	local added = {}
	for name, spec in fragment.meshes do
		assert(meshes[name], `{name}: mesh not found (or twice) in the asset`)
		local mesh = prepareMesh(meshes[name], vec(spec.size))
		mesh.Name = name
		table.insert(added, mesh)
	end
	for _, mesh in added do
		mesh.Parent = kit.library
	end
	kit.manifest = merged
end

-- LookData human-male kit ids -> Robelior ids; an id that is not listed (or not in the manifest) becomes the default.
local ROBELIOR_IDS: { [string]: { [string]: string } } = {
	skinTone = {
		human_fair = "human_fair",
		human_medium = "human_light",
		human_tan = "human_tan",
		human_brown = "human_brown",
		human_dark = "human_dark",
	},
	face = {
		human_m_plain = "human_m_neutral",
		human_m_weathered = "human_m_smirk",
		human_m_scarred = "human_m_scar",
		human_m_veteran = "human_m_smile",
	},
	hairstyle = {
		["human_m_crop"] = "human_m_tousled",
		["human_m_side-part"] = "human_m_blond_messy",
		human_m_swept = "human_m_red_swept",
		human_m_shoulder = "human_m_black_tied",
	},
	beard = {
		human_m_beard_boxed = "human_m_short_boxed",
		human_m_beard_full = "human_m_full",
		human_m_beard_long = "human_m_full",
		human_m_beard_goatee = "human_m_stubble",
	},
}

-- The whole choice of a male human as the Robelior kit wears it. Pure; the outfit is the knight unless the choice names the
-- leather armour and the kit has it, and headgear, legs, shins and footwear are "none", so clothes of worn items cannot
-- index a missing option or hide the hair.
local function robeliorChoice(kitData: any, choice: any): any
	local function translate(slot: string): string
		local listed = if slot == "skinTone" then kitData.skinTones else kitData.slots[slot].options
		local id = choice[slot]
		local mapped = if type(id) == "string" then (ROBELIOR_IDS[slot][id] or id) else nil
		if mapped ~= nil and listed[mapped] ~= nil then
			return mapped
		end
		return if slot == "skinTone" then "human_fair" else kitData.slots[slot].default
	end
	local fallback = kitData.presets[1].hair
	local hair = if type(choice.hair) == "table" then choice.hair else fallback
	return {
		body = choice.body,
		skinTone = translate("skinTone"),
		face = translate("face"),
		hairstyle = translate("hairstyle"),
		beard = translate("beard"),
		headgear = "none",
		outfit = if choice.outfit == LEATHER and kitData.slots.outfit.options[LEATHER]
			then LEATHER
			else KNIGHT,
		legs = "none",
		shins = "none",
		footwear = "none",
		hair = hair,
		hairSide = if type(choice.hairSide) == "table" then choice.hairSide else hair,
	}
end

local function kitRules(): any
	return require((script :: any).Parent.KitRules) :: any
end

-- The one place that chooses the kit: the Robelior kit for a male human once it is built, else the KITS id of the
-- race and body (Human_m stays the fallback), nil for none. A race that also has a ready-made figure gets its kit only
-- while that is loading or built.
function FigureLibrary.kitId(raceId: any, body: any?): string?
	local bodies = FigureLibrary.RACE_KITS[raceId]
	local id = bodies and bodies[if body == nil then "default" else body]
	if id == "Human_m" and kits[ROBELIOR] then
		return ROBELIOR
	end
	if
		id
		and not kits[id]
		and FigureLibrary.PLAYER_RACES[raceId]
		and (FigureLibrary.KITS[id].assetId == 0 or FigureLibrary.settled("kit_" .. id))
	then
		return nil
	end
	return id
end

-- The built kit of that race and body and its id. nil also while the preferred Robelior kit is still loading, although
-- Human_m is built: wearing the fallback then would keep an early joiner in it until the next respawn.
local function wearableKit(raceId: any, body: any?): (any, string?)
	local id = FigureLibrary.kitId(raceId, body)
	if not id or (id == "Human_m" and not FigureLibrary.settled("kit_" .. ROBELIOR)) then
		return nil, nil
	end
	return kits[id], id
end

function FigureLibrary.kitReady(raceId: any, body: any?): boolean
	if body ~= nil then
		return wearableKit(raceId, body) ~= nil
	end
	for bodyName in FigureLibrary.RACE_KITS[raceId] or {} do
		if wearableKit(raceId, bodyName) then
			return true
		end
	end
	return false
end

-- The KitRules plan of a choice, each layer with its `frame` on the body part. When the skinned cloth of the outfit is in
-- the library, it takes the place of the rigid meshes it replaces: not turned, and at its imported size (prepareCloth).
-- rigid: never the cloth.
local function kitLayers(kit: any, choice: any, rigid: boolean?): any
	local plan = kitRules().plan(kit.manifest, choice)
	for _, layer in plan.layers do
		layer.frame = CFrame.new(vec(layer.offset)) * kit.turn
	end
	local cloth = kit.manifest.slots.outfit.options[choice.outfit or "none"].cloth
	local mesh = if rigid or not cloth then nil else kit.library:FindFirstChild(cloth.key)
	if not mesh then
		return plan
	end
	local layers = {}
	for _, layer in plan.layers do
		if not table.find(cloth.replaces, layer.key) then
			table.insert(layers, layer)
		end
	end
	table.insert(layers, {
		part = cloth.part,
		key = cloth.key,
		offset = cloth.offset,
		size = { mesh.Size.X, mesh.Size.Y, mesh.Size.Z },
		frame = CFrame.new(vec(cloth.offset)),
		rgb = { 255, 255, 255 },
		slot = "outfit",
	})
	plan.layers = layers
	return plan
end

local function kitPlan(raceId: any, choice: any?, rigid: boolean?): (any, any)
	local kit, id = wearableKit(raceId, choice and choice.body)
	if not kit then
		return nil, nil
	end
	local worn = choice or kit.manifest.presets[1]
	local plan = kitLayers(kit, if id == ROBELIOR then robeliorChoice(kit.manifest, worn) else worn, rigid)
	for _, layer in plan.layers do
		layer.color = Color3.fromRGB(layer.rgb[1], layer.rgb[2], layer.rgb[3])
	end
	return plan, kit.library
end

function FigureLibrary.kitPlan(raceId: any, choice: any?): (any, any)
	return kitPlan(raceId, choice)
end

-- What a player of that race wears by default (the plan of wearFigure in EldoriaRaceSystem), as a flat, inert model for
-- the race selection screen: every worn mesh, placed on the standing rig (feet at y = 0, front -Z) and in its colour,
-- plus the invisible body part Head, which the portrait is framed from. No joints, Humanoid or scripts. A kit shows its
-- rigid cape: nothing swings here.
function FigureLibrary.previewModel(raceId: any, choice: any?): any
	local plan, source
	if FigureLibrary.kitId(raceId, choice and choice.body) then
		plan, source = kitPlan(raceId, choice, true)
	else
		plan, source = FigureLibrary.wearPlan(FigureLibrary.playerPreset(raceId))
	end
	if not plan then
		return nil
	end
	local rig, parts = buildRig(tostring(raceId), "", plan.parts, plan.hipHeight)
	local model = Instance.new("Model")
	local function add(part: any, frame: CFrame)
		part:ClearAllChildren()
		part:RemoveTag(FigureLibrary.CLOTH_TAG) -- its bones are gone: a cloak hangs still here
		part.CFrame = frame
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Parent = model
	end
	for _, layer in plan.layers do
		local mesh = source:FindFirstChild(layer.key):Clone()
		mesh.Name = "Skin_" .. string.gsub(layer.key, "^Skin_", "")
		if layer.color then
			mesh.Color = layer.color
		end
		add(mesh, parts[layer.part].CFrame * layer.frame)
	end
	add(parts.Head, parts.Head.CFrame)
	rig:Destroy()
	model.WorldPivot = CFrame.new()
	return model
end

-- Slots of a mix; the position is the number given to unit(). Append only: another order changes every enemy.
local MIX_SLOTS = { "face", "beard", "hairstyle", "headgear", "outfit", "legs", "shins", "footwear" }

local function pick(list: { any }, u: number): any
	return list[math.min(#list, math.floor(u * #list) + 1)]
end

-- True when `choice` wears every option of one entry of the manifest's `conflicts`.
local function conflicts(kitData: any, choice: any): boolean
	for _, pair in kitData.conflicts or {} do
		local all = true
		for slot, id in pair do
			all = all and choice[slot] == id
		end
		if all then
			return true
		end
	end
	return false
end

-- One option per slot from its `order`, without those that conflict with an earlier slot, a skin tone and one of
-- hairColours. unit(n) gives the roll of slot n of MIX_SLOTS, then of the skin tone and the hair colour.
function FigureLibrary.mix(kitData: any, unit: (number) -> number): any
	local choice: any = {}
	for index, name in MIX_SLOTS do
		local slot = kitData.slots[name]
		if not slot then
			continue
		end
		local allowed = {}
		for _, id in slot.order do
			choice[name] = id
			if not conflicts(kitData, choice) then
				table.insert(allowed, id)
			end
		end
		assert(#allowed > 0, `{name}: every option conflicts`)
		choice[name] = pick(allowed, unit(index))
	end
	choice.skinTone = pick(sortedKeys(kitData.skinTones), unit(#MIX_SLOTS + 1))
	choice.hair = kitData.hairColours[pick(sortedKeys(kitData.hairColours), unit(#MIX_SLOTS + 2))]
	choice.hairSide = choice.hair
	return choice
end

-- The person of one enemy: face, beard, hairstyle and skin tone from the options of the manifest, the hair colour from
-- its presets, each with the roll numbers of mix(). The clothes are fixed: this outfit and nothing else.
local function enemyChoice(kitData: any, outfit: string, unit: (number) -> number): any
	local choice: any =
		{ headgear = "none", outfit = outfit, legs = "none", shins = "none", footwear = "none" }
	for _, name in { "face", "beard", "hairstyle" } do
		choice[name] = pick(kitData.slots[name].order, unit(table.find(MIX_SLOTS, name) :: number))
	end
	choice.skinTone = pick(sortedKeys(kitData.skinTones), unit(#MIX_SLOTS + 1))
	choice.hair = pick(kitData.presets, unit(#MIX_SLOTS + 2)).hair
	choice.hairSide = choice.hair
	return choice
end

-- Built per spawn and never kept: the caller owns the model, only the mesh library of the kit stays in memory.
function FigureLibrary.enemyModel(template: any, unit: (number) -> number): any
	local entry = FigureLibrary.ENEMY_KITS[template]
	local kit = entry and kits[entry.kit]
	if not kit then
		return nil
	end
	local ok, result = pcall(function()
		local plan = kitLayers(kit, enemyChoice(kit.manifest, entry.outfit, unit))
		local model, parts = buildRig(template, entry.label, kit.manifest.body, plan.hipHeight)
		for _, layer in plan.layers do
			local source = kit.library:FindFirstChild(layer.key)
			local mesh
			if source:HasTag(FigureLibrary.CLOTH_TAG) then
				mesh = source:Clone() -- keeps its bones, size and tag
				weldMesh(mesh, parts[layer.part], layer.frame)
			else
				mesh = addMesh(source, parts[layer.part], vec(layer.offset), vec(layer.size), kit.turn)
				mesh.Name = "Skin_" .. layer.key
			end
			local rgb = layer.rgb
			if layer.slot == "outfit" then
				local tint = entry.outfitTint
				rgb = { rgb[1] * tint[1] / 255, rgb[2] * tint[2] / 255, rgb[3] * tint[3] / 255 }
			end
			mesh.Color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
		end
		return model
	end)
	if not ok then
		warn(`[Eldoria] figure of {template} not built: {result}`)
		return nil
	end
	return result
end

-- One asset with a bounded wait and one retry. Yields; only called from the preload threads.
local function loadAsset(assetId: number, deps: any): any
	local problem = "timeout"
	for _ = 1, FigureLibrary.LOAD_ATTEMPTS do
		local done, abandoned = false, false
		local result: any = nil
		deps.spawn(function()
			local ok, value = pcall(deps.loadAsset, assetId)
			if abandoned then
				if ok and value then
					value:Destroy()
				end
				return
			end
			done = true
			if ok then
				result = value
			else
				problem = tostring(value)
			end
		end)
		local waited = 0
		while not done and waited < FigureLibrary.LOAD_TIMEOUT do
			deps.wait(POLL)
			waited += POLL
		end
		abandoned = true
		if result then
			return result
		end
	end
	deps.warn(`[Eldoria] figure asset {assetId} not loaded: {problem}`)
	return nil
end

-- Starts loading assets, ids by name. Returns wait(giveUp): [name] = loaded asset as soon as all are there or have
-- failed, bounded; it yields. giveUp: what is there now. The caller calls it once and destroys the assets; an asset that
-- arrives later is destroyed here.
local function startAssets(ids: { [string]: number }, deps: any): (giveUp: boolean?) -> { [string]: any }
	local loaded: { [string]: any } = {}
	local open, abandoned = 0, false
	for name, id in ids do
		open += 1
		deps.spawn(function()
			local asset = loadAsset(id, deps)
			if abandoned then
				if asset then
					asset:Destroy()
				end
				return
			end
			loaded[name] = asset
			open -= 1
		end)
	end
	return function(giveUp: boolean?)
		local waited = 0
		while not giveUp and open > 0 and waited < FigureLibrary.LOAD_ATTEMPTS * FigureLibrary.LOAD_TIMEOUT do
			deps.wait(POLL)
			waited += POLL
		end
		abandoned = true
		return loaded
	end
end

-- The same for the cloaks of a race, by preset id.
local function startCloths(race: any, deps: any): (giveUp: boolean?) -> { [string]: any }
	local ids: { [string]: number } = {}
	for _, preset in if race then race.presets else {} do
		if preset.cloth ~= nil and not clothProblem(preset.cloth) then -- a bad entry is reported with the manifest
			ids[preset.id] = preset.cloth.assetId
		end
	end
	return startAssets(ids, deps)
end

-- Shared with HideoutModelLibrary: deps = { loadAsset, spawn, wait, warn }. Returns the loaded model or nil. Yields.
FigureLibrary.loadAsset = loadAsset
-- Shared with MouthLibrary, whose meshes come from the same importer.
FigureLibrary.meshesOf = meshesOf
FigureLibrary.prepareMesh = prepareMesh

local function defaultDeps(): any
	return {
		loadAsset = function(assetId: number): any
			return game:GetService("InsertService"):LoadAsset(assetId)
		end,
		assets = game:GetService("ServerStorage"):FindFirstChild("EldoriaAssets"),
		spawn = task.spawn,
		wait = task.wait,
		warn = warn,
	}
end

-- Creates the Creatures folder at once, then loads the figure and kit assets in the background. `overrides` replaces the
-- engine calls in tests. Every place loads them, also the hub: players wear the figures there.
function FigureLibrary.start(overrides: any?)
	if started then
		return
	end
	started = true
	local deps: any = overrides or defaultDeps()
	if not deps.assets then
		deps.warn("[Eldoria] ServerStorage.EldoriaAssets is missing; no figures")
		table.clear(pending)
		return
	end
	local creatures = deps.assets:FindFirstChild("Creatures")
	if not creatures then
		creatures = Instance.new("Folder")
		creatures.Name = "Creatures"
		creatures.Parent = deps.assets
	end
	for _, entry in FigureLibrary.RACES do
		deps.spawn(function()
			local ok, err = pcall(function()
				for _, problem in FigureLibrary.manifestProblems(getManifest()) do
					deps.warn("[Eldoria] figure manifest: " .. problem)
				end
				local awaitCloths = startCloths(manifestRace(getManifest(), entry.race), deps) -- beside the figure
				local asset = loadAsset(entry.assetId, deps)
				local cloths = awaitCloths()
				if asset then
					publish(entry, asset, cloths, creatures, function(problem: string)
						deps.warn("[Eldoria] figure not built: " .. problem)
					end)
					asset:Destroy()
				end
				for _, cloth in cloths do
					cloth:Destroy()
				end
			end)
			if not ok then
				deps.warn(`[Eldoria] figures of {entry.race} failed: {err}`)
			end
			settle(entry.template)
		end)
	end
	local function startKit(id: string, entry: Kit)
		deps.spawn(function()
			local ok, err = pcall(function()
				if entry.assetId == 0 then
					return -- not uploaded
				end
				local kitData = require((script :: any).Parent[entry.manifest]) :: any
				local problems = kitRules().problems(kitData)
				for _, problem in problems do
					deps.warn("[Eldoria] kit manifest: " .. problem)
				end
				if #problems > 0 then
					return
				end
				local asset = loadAsset(entry.assetId, deps)
				if not asset then
					return
				end
				local complete, kit = pcall(buildKit, id, kitData, asset)
				asset:Destroy()
				assert(complete, kit)
				kits[id] = kit
			end)
			if not ok then
				deps.warn(`[Eldoria] kit of {id} not built: {err}`)
			end
			settle("kit_" .. id)
		end)
	end
	-- Two assets, loaded in parallel; built only when both loaded. Id 0: not uploaded, settled at once. However it ends,
	-- the enemy types that wear this kit are settled with it. The leather armour and the skinned capes load beside them but are
	-- no condition: without them the kit has only the knight, or an outfit keeps its rigid cape.
	local function startRobelior(id: string, entry: Kit)
		deps.spawn(function()
			local ok, err = pcall(function()
				local baseId, knightId = entry.assetId, entry.knightAssetId :: number
				if baseId == 0 or knightId == 0 then
					return
				end
				local baseData = require((script :: any).Parent[entry.manifest]) :: any
				local knightData = require((script :: any).Parent[entry.knightManifest :: string]) :: any
				local merged = mergeRobelior(baseData, knightData)
				local problems = kitRules().problems(merged)
				for _, problem in problems do
					deps.warn("[Eldoria] kit manifest: " .. problem)
				end
				if #problems > 0 then
					return
				end
				-- What loads beside the two assets, by name: the leather armour, and each cape under "cape_" and its outfit.
				local extras: { [string]: number } = {}
				local function wantCape(outfit: string, cloth: any)
					if cloth == nil or cloth.assetId == 0 then
						return -- id 0 (not uploaded) is no problem to report
					end
					local problem = clothProblem(cloth)
					if problem then
						deps.warn(`[Eldoria] kit manifest: {outfit}: cloth: {problem}`)
					else
						extras["cape_" .. outfit] = cloth.assetId
					end
				end
				wantCape(KNIGHT, fragmentCloth(knightData))
				local leatherData: any = nil
				if entry.leatherAssetId ~= nil and entry.leatherAssetId ~= 0 then
					local found, problem = pcall(function()
						local data = require((script :: any).Parent[entry.leatherManifest :: string]) :: any
						wantCape(LEATHER, fragmentCloth(data))
						leatherData = data
					end)
					if found then
						extras[LEATHER] = entry.leatherAssetId :: number
					else
						deps.warn(`[Eldoria] kit of {id} has no leather armour: {problem}`)
					end
				end
				local awaitExtras = startAssets(extras, deps)
				local assets: { any } = { false, false }
				local finished, abandoned = 0, false
				for index, assetId in { baseId, knightId } do
					deps.spawn(function()
						local asset = loadAsset(assetId, deps)
						if abandoned then
							if asset then
								asset:Destroy()
							end
							return
						end
						assets[index] = asset or false
						finished += 1
					end)
				end
				local waited = 0
				while finished < 2 and waited < FigureLibrary.SETTLE_TIMEOUT do
					deps.wait(POLL)
					waited += POLL
				end
				abandoned = true
				local loaded = finished == 2 and assets[1] and assets[2]
				local beside = awaitExtras(not loaded)
				if not loaded then
					for _, list in { assets, beside } :: { any } do
						for _, asset in list do
							if asset then
								asset:Destroy()
							end
						end
					end
					return
				end
				local complete, kit = pcall(function()
					local meshes = meshesOf(assets[1])
					for name, mesh in meshesOf(assets[2]) do
						assert(meshes[name] == nil, `{name}: in both Robelior assets`)
						meshes[name] = mesh
					end
					return buildKitFrom(id, merged, meshes)
				end)
				assets[1]:Destroy()
				assets[2]:Destroy()
				if complete and beside[LEATHER] then
					local added, problem = pcall(addOutfit, kit, leatherData, beside[LEATHER])
					if not added then
						deps.warn(`[Eldoria] kit of {id} has no leather armour: {problem}`)
					end
				end
				for _, outfit in { KNIGHT, LEATHER } do
					local cape = beside["cape_" .. outfit]
					local option = complete and kit.manifest.slots.outfit.options[outfit]
					if cape and option then
						local worn, problem = pcall(function()
							clothFrom(option.cloth, cape).Parent = kit.library
						end)
						if not worn then
							deps.warn(`[Eldoria] kit of {id} keeps the rigid cape of {outfit}: {problem}`)
						end
					end
				end
				for _, asset in beside do
					asset:Destroy()
				end
				assert(complete, kit)
				kits[id] = kit
			end)
			if not ok then
				deps.warn(`[Eldoria] kit of {id} not built: {err}`)
			end
			settle("kit_" .. id)
			for template, enemy in FigureLibrary.ENEMY_KITS do
				if enemy.kit == id then
					settle(template)
				end
			end
		end)
	end
	for id, entry in FigureLibrary.KITS do
		if entry.knightAssetId ~= nil then
			startRobelior(id, entry)
		else
			startKit(id, entry)
		end
	end
end

-- Where the root of a corpse lies: turned about the feet, backwards (biped) or onto its side (rigKind "Quad").
function FigureLibrary.toppleFrame(rootFrame: any, rootHeight: number, hipHeight: number, rigKind: any?): any
	local turn = if rigKind == "Quad"
		then CFrame.Angles(0, 0, math.pi / 2)
		else CFrame.Angles(math.pi / 2, 0, 0)
	local feet = rootFrame * CFrame.new(0, -(rootHeight / 2 + hipHeight), 0)
	return CFrame.new(0, TOPPLE_LIFT, 0) * feet * turn * feet:Inverse() * rootFrame
end

-- "Parts" rigs are reset to the rest pose at death on every client, so the server lays the anchored root down.
function FigureLibrary.topple(root: any, humanoid: any, rigKind: any?)
	local tween = game:GetService("TweenService"):Create(
		root,
		TweenInfo.new(FigureLibrary.TOPPLE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ CFrame = FigureLibrary.toppleFrame(root.CFrame, root.Size.Y, humanoid.HipHeight, rigKind) }
	)
	tween:Play()
end

return FigureLibrary
