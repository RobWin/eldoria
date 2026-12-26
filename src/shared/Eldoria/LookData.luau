--!strict
-- Selectable character look per race (issue #338 slice 1): figure, hair, face/beard and skin tone. Pure and frozen:
-- no services, no requires. The server applies it (EldoriaRaceSystem refreshLook), the client lists it.
-- Only already uploaded kit pieces (assets/catalog/roblox-asset-ids.md), named by folder AND name: a folder says
-- nothing about the kind (Dwarf_Helmet sits in Hair but is not hair).
-- The first option of every slot is the look a race has without a choice. An unchosen slot is never touched.
-- A figure option (Elf, Dwarf, Orc) has no pieces: its id is the preset id of the server's roster manifest and
-- FigureLibrary draws it. While a figure is worn, hair, face and skin are stored but not drawn.
-- A kit option (Dwarf, slots kit*) has no pieces either: its id is a manifest id of the modular kit and `kit` names
-- the race whose kit draws it (kitChoice). The legacy Dwarf hair, face and skin stay while the kit is not loaded.
-- The Human kit exists once per body (kitBody m or f). An option that only one body has names it in `body`; optionsFor
-- lists what a body offers, and a stored option of the other body counts as unchosen (current, kitChoice).
-- The cosmetic kitHeadgear options are only none and the topknot: helmets and caps appear only through worn items
-- (KitHeadgear, EquipmentVisuals). A stored old value that is no option any more (dwarf_helm, miner_cap) is ignored:
-- kitChoice then takes the first option.
-- `owns` = the procedural CreatureFactory parts the slot replaces; choosing any option of the slot removes them.

export type Piece = { folder: string, name: string }
export type Rgb = { number }
export type Option = {
	id: string,
	locKey: string,
	pieces: { Piece },
	procedural: Rgb?, -- hair only: colour of the procedural hair cap (CreatureFactory.AttachHair)
	color: Rgb?, -- skin only
	figure: boolean?, -- figure only
	kit: string?, -- kit slots only
	hair: Rgb?, -- kit hair colour only, with hairSide
	hairSide: Rgb?,
	selectsBody: string?, -- kitBody only: the body this option stands for
	body: string?, -- kit slots only: the one body that has this option; nil: every body
}
export type Slot = { owns: { string }, options: { Option } }

local LookData = {}

LookData.SLOTS = {
	"figure",
	"hair",
	"face",
	"skin",
	"kitBody",
	"kitSkin",
	"kitFace",
	"kitHair",
	"kitHeadgear",
	"kitHairColor",
	"kitBeard",
	"kitOutfit",
}

-- The slots that change the worn figure or kit; the others dress the body without one.
LookData.ON_FIGURE = {
	figure = true,
	kitBody = true,
	kitSkin = true,
	kitFace = true,
	kitHair = true,
	kitHeadgear = true,
	kitHairColor = true,
	kitBeard = true,
	kitOutfit = true,
}

-- Player attributes the server publishes: the accepted choice for the selected race, nil while unchosen.
LookData.ATTRIBUTES = {
	figure = "EldoriaLookFigure",
	hair = "EldoriaLookHair",
	face = "EldoriaLookFace",
	skin = "EldoriaLookSkin",
	kitBody = "EldoriaLookKitBody",
	kitSkin = "EldoriaLookKitSkin",
	kitFace = "EldoriaLookKitFace",
	kitHair = "EldoriaLookKitHair",
	kitHeadgear = "EldoriaLookKitHeadgear",
	kitHairColor = "EldoriaLookKitHairColor",
	kitBeard = "EldoriaLookKitBeard",
	kitOutfit = "EldoriaLookKitOutfit",
}

local function piece(folder: string, name: string): Piece
	return { folder = folder, name = name }
end

local function option(id: string, locKey: string, pieces: { Piece }?): Option
	return { id = id, locKey = "look.option." .. locKey, pieces = pieces or {} }
end

local function dyed(id: string, r: number, g: number, b: number): Option
	local result = option(id, id)
	result.procedural = { r, g, b }
	return result
end

local function tone(id: string, r: number, g: number, b: number): Option
	local result = option(id, "skin_" .. id)
	result.color = { r, g, b }
	return result
end

-- The first tone of each race equals the Skin of CreatureFactory RACE_LOOKS; no other channel is brighter.
local races: { [string]: { [string]: Slot } } = {
	Human = {
		hair = {
			owns = { "Hair" },
			options = {
				option("swept", "swept", { piece("Hair", "Hair_Swept") }),
				option("short", "short", { piece("Hair", "Hair_Short") }),
				option("braid", "braid", { piece("Hair", "Hair_Braid") }),
				option("none", "none"),
			},
		},
		face = {
			owns = {},
			options = {
				option("stern", "stern", { piece("Faces", "Brows_Stern") }),
				option("none", "none"),
			},
		},
		skin = {
			owns = {},
			options = {
				tone("natural", 232, 197, 166),
				tone("tanned", 201, 159, 122),
				tone("brown", 156, 112, 80),
				tone("deep", 104, 72, 52),
			},
		},
	},
	Elf = {
		hair = {
			owns = { "Hair", "LongHair" },
			options = { option("long", "long", { piece("Hair", "Elf_Hair_Long") }) },
		},
		skin = {
			owns = {},
			options = {
				tone("natural", 238, 219, 198),
				tone("tanned", 222, 196, 166),
				tone("brown", 186, 150, 118),
				tone("deep", 140, 108, 86),
			},
		},
	},
	Dwarf = {
		hair = {
			owns = { "Hair" },
			options = {
				dyed("brown", 90, 62, 38),
				dyed("red", 140, 62, 32),
				dyed("grey", 130, 128, 125),
				option("none", "none"),
			},
		},
		face = {
			owns = { "Beard", "BeardBraid" },
			options = {
				option("braids", "beard_braids", {
					piece("Faces", "Dwarf_Beard"),
					piece("Faces", "Dwarf_BeardBraid_L"),
					piece("Faces", "Dwarf_BeardBraid_R"),
				}),
				option("beard", "beard", { piece("Faces", "Dwarf_Beard") }),
				option("none", "none"),
			},
		},
		skin = {
			owns = {},
			options = {
				tone("natural", 228, 183, 145),
				tone("tanned", 202, 152, 114),
				tone("brown", 164, 116, 84),
				tone("deep", 118, 82, 60),
			},
		},
	},
	Orc = {
		hair = {
			owns = { "Hair", "Braid" },
			options = {
				option(
					"topknot_braid",
					"topknot_braid",
					{ piece("Hair", "Orc_Topknot"), piece("Hair", "Orc_Braid") }
				),
				option("topknot", "topknot", { piece("Hair", "Orc_Topknot") }),
				option("braid", "braid", { piece("Hair", "Orc_Braid") }),
				option("none", "none"),
			},
		},
		face = {
			owns = { "Tusk" },
			options = {
				option("tusks", "tusks", { piece("Faces", "Orc_Tusks") }),
				option("none", "none"),
			},
		},
		skin = {
			owns = {},
			options = {
				tone("natural", 112, 132, 78),
				tone("moss", 92, 112, 66),
				tone("ashen", 96, 104, 76),
				tone("swamp", 70, 86, 50),
			},
		},
	},
}

-- The preset ids of the roster manifest (server only), in its order; a test keeps both equal.
local function figures(prefix: string, names: { string }): { Option }
	local options = {}
	for _, name in names do
		local id = prefix .. "_" .. name .. "_v1"
		local entry = option(id, "figure_" .. prefix .. "_" .. name)
		entry.figure = true
		table.insert(options, entry)
	end
	return options
end

local elves = figures("elf_m", {
	"dawnblade",
	"frostwarden",
	"pathfinder",
	"foxrunner",
	"starseer",
	"sunscribe",
	"swanguard",
	"duskguard",
})
for _, entry in
	figures("elf_f", {
		"moonblade",
		"rosethorn",
		"wildwalker",
		"sparrowhawk",
		"tidecaller",
		"embersage",
		"doveguard",
		"ivyguard",
	})
do
	table.insert(elves, entry)
end
races.Elf.figure = { owns = {}, options = elves }
-- entries: { id, text key, body? }.
local function kitSlot(entries: { { string } }, kit: string?): Slot
	local options = {}
	for _, entry in entries do
		local result = option(entry[1], entry[2])
		result.kit = kit or "Dwarf"
		result.body = entry[3]
		table.insert(options, result)
	end
	return { owns = {}, options = options }
end
-- The first option of every slot together is the forgemaster preset of KitManifest; a test keeps the ids equal.
races.Dwarf.kitSkin = kitSlot({
	{ "dwarf_ruddy", "skin_dwarf_ruddy" },
	{ "dwarf_fair", "skin_dwarf_fair" },
	{ "dwarf_tan", "skin_dwarf_tan" },
	{ "dwarf_dark", "skin_dwarf_dark" },
})
races.Dwarf.kitFace = kitSlot({
	{ "dwarf_broadnose", "face_dwarf_broadnose" },
	{ "dwarf_face_young", "face_dwarf_young" },
	{ "dwarf_face_browscar", "face_dwarf_browscar" },
	{ "dwarf_face_clawed", "face_dwarf_clawed" },
})
races.Dwarf.kitHeadgear = kitSlot({
	{ "none", "head_none" },
	{ "dwarf_topknot", "head_dwarf_topknot" },
})
races.Dwarf.kitHairColor = kitSlot({
	{ "black", "haircolor_black" },
	{ "brown", "haircolor_brown" },
	{ "red", "haircolor_red" },
	{ "blond", "haircolor_blond" },
	{ "grey", "haircolor_grey" },
})
for index, colours in
	{
		{ { 40, 34, 34 }, { 138, 128, 120 } },
		{ { 92, 58, 36 }, { 40, 34, 34 } },
		{ { 146, 70, 34 }, { 92, 58, 36 } },
		{ { 164, 122, 64 }, { 164, 122, 64 } },
		{ { 170, 166, 158 }, { 170, 166, 158 } },
	}
do
	local entry = races.Dwarf.kitHairColor.options[index]
	entry.hair, entry.hairSide = colours[1], colours[2]
end
races.Dwarf.kitBeard = kitSlot({
	{ "moustache_braids", "beard_moustache_braids" },
	{ "dwarf_beard", "beard_dwarf_beard" },
	{ "beard_full", "beard_beard_full" },
})
local dwarfOutfits = {}
for _, name in
	{
		"forgemaster",
		"journeyman",
		"prospector",
		"snowranger",
		"hearthguard",
		"deepwarden",
		"elder",
		"ironwatch",
	}
do
	table.insert(dwarfOutfits, { name, "figure_dwarf_" .. name })
end
races.Dwarf.kitOutfit = kitSlot(dwarfOutfits)
-- Ids of KitManifestHumanM and KitManifestHumanF; the first option of a body is the default of its manifest slot.
races.Human.kitBody = kitSlot({ { "m", "body_m" }, { "f", "body_f" } }, "Human")
for _, entry in races.Human.kitBody.options do
	entry.selectsBody = entry.id
end
races.Human.kitSkin = kitSlot({
	{ "human_fair", "skin_human_fair" },
	{ "human_medium", "skin_human_medium" },
	{ "human_tan", "skin_human_tan" },
	{ "human_brown", "skin_human_brown" },
	{ "human_dark", "skin_human_dark" },
}, "Human")
races.Human.kitFace = kitSlot({
	{ "human_m_plain", "face_human_plain", "m" },
	{ "human_m_weathered", "face_human_weathered", "m" },
	{ "human_m_scarred", "face_human_scarred", "m" },
	{ "human_m_veteran", "face_human_veteran", "m" },
	{ "human_f_plain", "face_human_plain", "f" },
	{ "human_f_weathered", "face_human_weathered", "f" },
	{ "human_f_scarred", "face_human_scarred", "f" },
	{ "human_f_browcut", "face_human_browcut", "f" },
}, "Human")
races.Human.kitHair = kitSlot({
	{ "human_m_crop", "hair_human_crop", "m" },
	{ "human_m_side-part", "hair_human_side_part", "m" },
	{ "human_m_swept", "hair_human_swept", "m" },
	{ "human_m_shoulder", "hair_human_shoulder", "m" },
	{ "human_f_braids", "hair_human_braids", "f" },
	{ "human_f_bun", "hair_human_bun", "f" },
	{ "human_f_ponytail", "hair_human_ponytail", "f" },
	{ "human_f_wavy", "hair_human_wavy", "f" },
}, "Human")
races.Human.kitHairColor = kitSlot({
	{ "brown", "haircolor_brown" },
	{ "black", "haircolor_black" },
	{ "auburn", "haircolor_auburn" },
	{ "red", "haircolor_red" },
	{ "blond", "haircolor_blond" },
	{ "ash", "haircolor_ash" },
	{ "grey", "haircolor_grey" },
}, "Human")
for index, colour in
	{
		{ 78, 50, 30 },
		{ 32, 26, 23 },
		{ 108, 58, 34 },
		{ 138, 66, 32 },
		{ 172, 136, 80 },
		{ 126, 104, 78 },
		{ 132, 128, 122 },
	}
do
	local entry = races.Human.kitHairColor.options[index]
	entry.hair, entry.hairSide = colour, colour
end
races.Human.kitBeard = kitSlot({
	{ "human_m_beard_boxed", "beard_human_boxed", "m" },
	{ "human_m_beard_full", "beard_human_full", "m" },
	{ "human_m_beard_long", "beard_human_long", "m" },
	{ "human_m_beard_goatee", "beard_human_goatee", "m" },
	{ "none", "none", "m" },
}, "Human")
races.Orc.figure = {
	owns = {},
	options = figures("orc", {
		"ironjaw",
		"redcrest",
		"topknot",
		"pitfighter",
		"scout",
		"frostfang",
		"bronzeguard",
		"brawler",
	}),
}

local function deepFreeze(value: any)
	if type(value) == "table" and not table.isfrozen(value) then
		table.freeze(value)
		for _, child in value do
			deepFreeze(child)
		end
	end
end
deepFreeze(races)
table.freeze(LookData.SLOTS)
table.freeze(LookData.ATTRIBUTES)
table.freeze(LookData.ON_FIGURE)
LookData.RACES = races

-- The option of this race and slot with this id, or nil. Safe for any strings.
function LookData.option(raceId: string, slot: string, id: string): Option?
	local race = races[raceId]
	local entry = race and race[slot]
	if entry then
		for _, candidate in entry.options do
			if candidate.id == id then
				return candidate
			end
		end
	end
	return nil
end

-- The body of the kit for these chosen slots (unchosen: the first), nil for a race with a single body.
function LookData.body(raceId: string, chosen: { [string]: any }?): string?
	local slot = races[raceId] and races[raceId].kitBody
	if not slot then
		return nil
	end
	local id = chosen and chosen.kitBody
	local found = if type(id) == "string" then LookData.option(raceId, "kitBody", id) else nil
	return (found or slot.options[1]).id
end

-- The options of a slot that this body has, in order; empty for an unknown slot.
function LookData.optionsFor(raceId: string, slot: string, body: string?): { Option }
	local entry = races[raceId] and races[raceId][slot]
	local out = {}
	for _, candidate in if entry then entry.options else {} do
		if candidate.body == nil or candidate.body == body then
			table.insert(out, candidate)
		end
	end
	return out
end

-- The option in force: the chosen one if the body has it, else the first one of the body, else nil (no such slot).
function LookData.current(raceId: string, slot: string, chosen: { [string]: any }?): Option?
	local options = LookData.optionsFor(raceId, slot, LookData.body(raceId, chosen))
	local id = chosen and chosen[slot]
	for _, candidate in options do
		if candidate.id == id then
			return candidate
		end
	end
	return options[1]
end

-- What the kit of a race wears for these chosen slots (unchosen: the first option), as KitRules.plan takes it, with
-- `body` for FigureLibrary.kitId. nil for a race without kit slots. Every id belongs to the manifest of that body.
-- A human gets only the underwear of the base body: EldoriaRaceSystem adds the clothes of worn items (HumanKitClothes).
function LookData.kitChoice(raceId: string, chosen: { [string]: string }?): { [string]: any }?
	local race = races[raceId]
	if not (race and race.kitSkin) then
		return nil
	end
	local function pick(slot: string): string?
		local current = LookData.current(raceId, slot, chosen)
		return current and current.id
	end
	local colour = LookData.current(raceId, "kitHairColor", chosen) :: Option
	return {
		body = LookData.body(raceId, chosen),
		skinTone = pick("kitSkin"),
		face = pick("kitFace"),
		hairstyle = pick("kitHair"),
		headgear = pick("kitHeadgear") or "none",
		beard = pick("kitBeard"),
		outfit = pick("kitOutfit") or "none",
		legs = "none",
		shins = "none",
		footwear = "none",
		hair = colour.hair,
		hairSide = colour.hairSide,
	}
end

return table.freeze(LookData)
