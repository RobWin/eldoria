--!strict
--[[
	Equipment visuals S5a: placeholder visual specs for worn armor on the R15 avatar. Pure data: no
	requires, no engine access, no asset ids. One spec per Armor item id of ItemData. A spec lists up to
	MAX_PARTS coloured primitives; `size` and `offset` are MULTIPLES of the attached limb's CURRENT Size
	(so race width scaling applies), never studs. `template` is reserved for the name of an approved
	Accessory in EldoriaAssets.Armor (nil for now). `mesh` (shields) says where the uploaded mesh of the item sits; id and
	size are in CodeWeaponMeshes, and the primitives stay the fallback while it is not loaded.
	`hides` are race-outfit tokens the item replaces:
	hidden, never destroyed, restored when the item is removed.

	Slot ids here are the item CATEGORIES of ItemData.equipSlot (head, chest, legs, feet, hands, offhand,
	ring, neck); the worn slots ring1/ring2 both map to the category "ring".
]]

export type Vec3 = { x: number, y: number, z: number }
-- `rotation` (optional) is Euler degrees (x, y, z, applied in X, Y, Z order) of the part about its own centre, after
-- the offset; nil = unrotated. Cylinders have their axis on the part's X axis.
export type Part = { attachTo: string, shape: string, size: Vec3, offset: Vec3, rotation: Vec3? }
-- Fit of an uploaded mesh, in STUDS: Weld C0 = Angles(0, 0, shieldRoll(wearer's RaceId)) * CFrame.new(offset) on the limb.
export type Mesh = { attachTo: string, offset: Vec3 }
export type Spec = {
	slot: string,
	colorKey: string,
	parts: { Part },
	template: string?,
	mesh: Mesh?,
	hides: { string },
}
export type Color = { r: number, g: number, b: number }

local EquipmentVisualDefs = {}

EquipmentVisualDefs.MAX_PARTS = 6
EquipmentVisualDefs.MAX_SLOTS = 8

-- Tokens of race-outfit pieces a category hides. Conservative: race features (ears, beard) are not listed.
local HIDE_TOKENS: { [string]: { string } } = {
	head = { "hat", "hair" },
	chest = { "shirt" },
	legs = { "pants" },
	feet = { "shoes" },
	hands = { "gloves" },
	offhand = {},
	ring = {},
	neck = {},
}

local COLORS: { [string]: Color } = {
	iron = { r = 170, g = 175, b = 185 },
	leather = { r = 125, g = 85, b = 55 },
	cloth = { r = 110, g = 100, b = 85 },
	copper = { r = 200, g = 125, b = 80 },
	wood = { r = 150, g = 110, b = 65 },
	leaf = { r = 95, g = 135, b = 80 },
	ward = { r = 120, g = 200, b = 230 },
}

local function v(x: number, y: number, z: number): Vec3
	return { x = x, y = y, z = z }
end

local function part(attachTo: string, shape: string, size: Vec3, offset: Vec3, rotation: Vec3?): Part
	return { attachTo = attachTo, shape = shape, size = size, offset = offset, rotation = rotation }
end

-- Every mesh is a shield, and its roll belongs to the wearer's forearm pose, not to the shield.
local SHIELD_ROLL: { [string]: number } =
	table.freeze({ Human = -148.7, Elf = -121.5, Dwarf = -62.3, Orc = -127.7 })

-- Degrees; no or an unknown race = Human.
function EquipmentVisualDefs.shieldRoll(raceId: any): number
	return SHIELD_ROLL[raceId] or SHIELD_ROLL.Human
end

local function mesh(offset: Vec3): Mesh
	return { attachTo = "LeftLowerArm", offset = offset }
end

local function spec(slot: string, colorKey: string, parts: { Part }, fit: Mesh?): Spec
	return {
		slot = slot,
		colorKey = colorKey,
		parts = parts,
		template = nil,
		mesh = fit,
		hides = HIDE_TOKENS[slot],
	}
end

local SPECS: { [string]: Spec } = {
	LeatherCap = spec("head", "leather", {
		part("Head", "Ball", v(1.1, 0.6, 1.1), v(0, 0.4, 0)),
	}),
	IronHelm = spec("head", "iron", {
		part("Head", "Ball", v(1.15, 0.9, 1.15), v(0, 0.3, 0)),
		part("Head", "Block", v(0.15, 0.5, 0.1), v(0, 0.1, -0.55)),
	}),
	LeatherJerkin = spec("chest", "leather", {
		part("UpperTorso", "Block", v(1.05, 1.0, 1.1), v(0, 0, 0)),
		part("LowerTorso", "Block", v(1.05, 0.6, 1.1), v(0, 0, 0)),
	}),
	PaddedTrousers = spec("legs", "cloth", {
		part("LeftUpperLeg", "Block", v(1.08, 1.0, 1.08), v(0, 0, 0)),
		part("RightUpperLeg", "Block", v(1.08, 1.0, 1.08), v(0, 0, 0)),
		part("LeftLowerLeg", "Block", v(1.08, 0.9, 1.08), v(0, 0, 0)),
		part("RightLowerLeg", "Block", v(1.08, 0.9, 1.08), v(0, 0, 0)),
	}),
	TravelBoots = spec("feet", "leather", {
		part("LeftFoot", "Block", v(1.1, 1.2, 1.1), v(0, 0.1, 0)),
		part("RightFoot", "Block", v(1.1, 1.2, 1.1), v(0, 0.1, 0)),
	}),
	LeatherGloves = spec("hands", "leather", {
		part("LeftHand", "Block", v(1.1, 1.1, 1.1), v(0, 0, 0)),
		part("RightHand", "Block", v(1.1, 1.1, 1.1), v(0, 0, 0)),
	}),
	CopperRing = spec("ring", "copper", {
		part("RightHand", "Cylinder", v(0.15, 1.05, 1.05), v(0, 0.2, 0)),
	}),
	WardAmulet = spec("neck", "ward", {
		part("UpperTorso", "Ball", v(0.2, 0.2, 0.15), v(0, 0.35, -0.55)),
	}),
	WoodenShield = spec("offhand", "wood", {
		-- 90 degrees about Y turns the cylinder axis (X) to the limb's Z: the disc faces forward at rest.
		part("LeftLowerArm", "Cylinder", v(0.15, 1.8, 1.8), v(0, 0, -0.7), v(0, 90, 0)),
	}),
	-- Shields of the peoples: placeholder shapes, turned like the WoodenShield (thickness on the part's X), and the fit of
	-- their mesh (not seen in Studio).
	ShieldHumanHeater = spec("offhand", "iron", {
		part("LeftLowerArm", "Block", v(0.15, 1.2, 1.7), v(0, 0.2, -0.7), v(0, 90, 0)),
		part("LeftLowerArm", "Block", v(0.15, 0.6, 1.0), v(0, -0.7, -0.7), v(0, 90, 0)),
	}, mesh(v(0, -0.1565, -0.1276))),
	ShieldElfLeaf = spec("offhand", "leaf", {
		part("LeftLowerArm", "Ball", v(0.25, 2.2, 1.3), v(0, 0, -0.7), v(0, 90, 0)),
	}, mesh(v(0, 0, -0.1965))),
	ShieldDwarfIronbound = spec("offhand", "iron", {
		part("LeftLowerArm", "Cylinder", v(0.18, 1.7, 1.7), v(0, 0, -0.7), v(0, 90, 0)),
		part("LeftLowerArm", "Ball", v(0.4, 0.5, 0.5), v(0, 0, -0.8), v(0, 90, 0)),
	}, mesh(v(0, 0, -0.2125))),
	ShieldOrcScrapwood = spec("offhand", "wood", {
		part("LeftLowerArm", "Block", v(0.15, 1.7, 0.6), v(-0.45, 0, -0.7), v(0, 90, 0)),
		part("LeftLowerArm", "Block", v(0.15, 1.5, 0.6), v(0.4, 0.1, -0.7), v(0, 90, 0)),
	}, mesh(v(-0.005, -0.0175, -0.225))),
}

local function deepFreeze(t: any)
	if type(t) == "table" and not table.isfrozen(t) then
		table.freeze(t)
		for _, child in t do
			deepFreeze(child)
		end
	end
end
deepFreeze(SPECS)
deepFreeze(HIDE_TOKENS)
deepFreeze(COLORS)

EquipmentVisualDefs.HIDE_TOKENS = HIDE_TOKENS
EquipmentVisualDefs.COLORS = COLORS

function EquipmentVisualDefs.get(itemId: any): Spec?
	if type(itemId) ~= "string" then
		return nil
	end
	return SPECS[itemId]
end

-- itemId -> Spec (frozen; do not mutate).
function EquipmentVisualDefs.all(): { [string]: Spec }
	return SPECS
end

--[[
	S5b: race-outfit piece name -> hide token (HIDE_TOKENS convention) or nil (never hidden).
	Names are the kit accessory names of assets/specs/characters-*-v2.json (an optional race prefix
	Dwarf_/Elf_/Human_/Orc_ is ignored) and the procedural part names of EldoriaRaceSystem
	REMOVABLE_PARTS. The key is the first word before "_" (e.g. "Hair_Swept" -> "Hair").
	  hat    : Helmet, Cap, Circlet, Hat, Hood          (head armor)
	  hair   : Hair, LongHair, Topknot, Braid           (head armor)
	  shirt  : ChestPlate/Chestplate, Tunic, Jerkin, Robe, Tabard, Apron, WarHarness (torso cover only)
	  pants  : WarKilt, Tassets                          (upper-leg cover)
	  shoes  : Boot, BootLeather
	  gloves : Bracer, BracerLeather
	  nil    : race features (Ears, ElfEar, Beard, BeardBraid, Brows, Brow, BrowRidge, Tusks, Tusk) and
	           everything worn over armor (Cape, Cloak, Mantle, Scarf, FurCollar, Pauldron, FurPauldron,
	           IronPauldron, ShoulderPlate, ShoulderGuard, Belt, ToolBelt, BeltPouch, Quiver, Goggles).
]]
local OUTFIT_TOKENS: { [string]: string } = {
	Helmet = "hat",
	Cap = "hat",
	Circlet = "hat",
	Hat = "hat",
	Hood = "hat",
	Hair = "hair",
	LongHair = "hair",
	Topknot = "hair",
	Braid = "hair",
	ChestPlate = "shirt",
	Chestplate = "shirt",
	Tunic = "shirt",
	Jerkin = "shirt",
	Robe = "shirt",
	Tabard = "shirt",
	Apron = "shirt",
	WarHarness = "shirt",
	WarKilt = "pants",
	Tassets = "pants",
	Boot = "shoes",
	BootLeather = "shoes",
	Bracer = "gloves",
	BracerLeather = "gloves",
}
table.freeze(OUTFIT_TOKENS)

local RACE_PREFIXES = { "Dwarf_", "Elf_", "Human_", "Orc_" }

-- Kit pieces that are part of the body, not clothing: they stay visible with nothing equipped.
local RACE_FEATURES: { [string]: boolean } = {
	Hair = true,
	LongHair = true,
	Topknot = true,
	Braid = true,
	Ears = true,
	ElfEar = true,
	Beard = true,
	BeardBraid = true,
	Brow = true,
	Brows = true,
	BrowRidge = true,
	Tusk = true,
	Tusks = true,
}
table.freeze(RACE_FEATURES)

-- Kit pieces that stay on like underwear: clothing, never hidden (an Orc with nothing worn keeps the kilt).
local UNDERCLOTHES: { [string]: boolean } = {
	Orc_WarKilt = true,
}
table.freeze(UNDERCLOTHES)

-- First word of a piece name without its race prefix ("Dwarf_BeardBraid_L" -> "BeardBraid").
local function baseWord(name: any): string?
	if type(name) ~= "string" or name == "" or #name > 64 then
		return nil
	end
	local base = name
	for _, prefix in RACE_PREFIXES do
		if string.sub(base, 1, #prefix) == prefix then
			base = string.sub(base, #prefix + 1)
			break
		end
	end
	return string.match(base, "^([^_]+)")
end

function EquipmentVisualDefs.outfitToken(name: any): string?
	local word = baseWord(name)
	return if word then OUTFIT_TOKENS[word] else nil
end

function EquipmentVisualDefs.isRaceFeature(name: any): boolean
	local word = baseWord(name)
	return word ~= nil and RACE_FEATURES[word] == true
end

function EquipmentVisualDefs.isUnderclothes(name: any): boolean
	return type(name) == "string" and UNDERCLOTHES[name] == true
end

function EquipmentVisualDefs.color(colorKey: any): Color?
	if type(colorKey) ~= "string" then
		return nil
	end
	return COLORS[colorKey]
end

return EquipmentVisualDefs
