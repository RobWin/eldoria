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
}
export type Slot = { owns: { string }, options: { Option } }

local LookData = {}

LookData.SLOTS = {
	"figure",
	"hair",
	"face",
	"skin",
	"kitSkin",
	"kitFace",
	"kitHeadgear",
	"kitHairColor",
	"kitBeard",
	"kitOutfit",
}

-- The slots that change the worn figure or kit; the others dress the body without one.
LookData.ON_FIGURE = {
	figure = true,
	kitSkin = true,
	kitFace = true,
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
	kitSkin = "EldoriaLookKitSkin",
	kitFace = "EldoriaLookKitFace",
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
-- The first option of every slot together is the forgemaster preset of KitManifest; a test keeps the ids equal.
local function kitSlot(entries: { { string } }): Slot
	local options = {}
	for _, entry in entries do
		local result = option(entry[1], entry[2])
		result.kit = "Dwarf"
		table.insert(options, result)
	end
	return { owns = {}, options = options }
end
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

-- What the kit of a race wears for these chosen slots (unchosen: the first option), as KitRules.plan takes it.
-- nil for a race without kit slots.
function LookData.kitChoice(raceId: string, chosen: { [string]: string }?): { [string]: any }?
	local race = races[raceId]
	if not (race and race.kitOutfit) then
		return nil
	end
	local function pick(slot: string): Option
		local id = chosen and chosen[slot]
		return (id and LookData.option(raceId, slot, id)) or race[slot].options[1]
	end
	local colour = pick("kitHairColor")
	return {
		skinTone = pick("kitSkin").id,
		face = pick("kitFace").id,
		headgear = pick("kitHeadgear").id,
		beard = pick("kitBeard").id,
		outfit = pick("kitOutfit").id,
		hair = colour.hair,
		hairSide = colour.hairSide,
	}
end

return table.freeze(LookData)
