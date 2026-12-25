--!strict
-- Selectable character look per race (issue #338 slice 1): hair, face/beard and skin tone. Pure and frozen:
-- no services, no requires. The server applies it (EldoriaRaceSystem refreshLook), the client lists it.
-- Only already uploaded kit pieces (assets/catalog/roblox-asset-ids.md), named by folder AND name: a folder says
-- nothing about the kind (Dwarf_Helmet sits in Hair but is not hair).
-- The first option of every slot is the look a race has without a choice. An unchosen slot is never touched.
-- `owns` = the procedural CreatureFactory parts the slot replaces; choosing any option of the slot removes them.

export type Piece = { folder: string, name: string }
export type Rgb = { number }
export type Option = {
	id: string,
	locKey: string,
	pieces: { Piece },
	procedural: Rgb?, -- hair only: colour of the procedural hair cap (CreatureFactory.AttachHair)
	color: Rgb?, -- skin only
}
export type Slot = { owns: { string }, options: { Option } }

local LookData = {}

LookData.SLOTS = { "hair", "face", "skin" }

-- Player attributes the server publishes: the accepted choice for the selected race, nil while unchosen.
LookData.ATTRIBUTES = { hair = "EldoriaLookHair", face = "EldoriaLookFace", skin = "EldoriaLookSkin" }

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

return table.freeze(LookData)
