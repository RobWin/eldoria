--[[
	Eldoria – Art Direction & Character Design (Persistent Specification)
	This document is the single source of truth for the visual design of all
	characters and creatures in Eldoria. New content must follow these rules.

	GENERAL ART DIRECTION
	Polished, stylized medieval high-fantasy aesthetic combining recognizable
	Roblox proportions with the artistic quality of modern fantasy RPGs.

	USE:
	- Stylized low-to-medium polygon models built from rounded primitives.
	- R15-compatible humanoid rigs for player characters and humanoids.
	- Slightly exaggerated but believable proportions.
	- Recognizable facial features (eyes, ears, tusks, beards).
	- Modular clothing, armor, hair, helmets and weapons.
	- Rounded and beveled geometry (balls, cylinders, tapered shapes).
	- Natural colors, detailed materials, subtle magical effects only.
	- Consistent visual quality across all characters and creatures.

	AVOID:
	- Generic block characters, excessive glowing effects, oversized weapons,
	  overly realistic humans, unnecessarily complex geometry.

	PLAYABLE RACES
	- Elves: tall and slender, pointed ears, elegant faces, long silver/blonde/
	  brown hair, forest-green and brown leather clothing with golden ornaments,
	  elegant cloaks.
	- Dwarves: short, broad, muscular, large hands, thick braided beards, brown/
	  red/gray hair, leather clothing, bronze and iron armor with engraved
	  geometric ornaments.
	- Humans: balanced proportions, varied hairstyles, medieval tunics, leather
	  boots, belts, cloaks, steel armor; blue/brown/red/silver palettes.
	- Orcs: taller and broader than humans, olive-green skin, pronounced
	  eyebrows, small visible tusks, dark braided hair, rugged leather, fur and
	  iron armor. Orcs are a playable civilization, not inherently evil.
	All races support interchangeable equipment and appearance customization.

	ORDINARY ENEMIES AND WILDLIFE
	Most enemies look like ordinary inhabitants of the world, not bosses.
	Create inexpensive variations through color, clothing and equipment swaps.
	Reserve oversized armor, elaborate magical effects and spectacular designs
	for elite enemies and bosses.

	TECHNICAL REQUIREMENTS
	- Reusable templates (see ReplicatedStorage.Eldoria.CreatureFactory) instead
	  of duplicated models.
	- Appearance is separate from combat statistics and gameplay behavior.
	- Models are optimized for multiplayer and mobile (primitive geometry,
	  massless decoration parts, welded assemblies, server-owned physics).
	- Player characters use standard R15 rigs and receive default animations;
	  enemy rigs support idle/walk/run/attack/hit/death behaviors through the
	  Humanoid state machine (Motor6D animation rigs are the next milestone).

	STRUCTURED CHARACTER CATALOG
	See the Catalog table below: every entry lists its visual identity, palette
	variations and gameplay stats source. Stats live in the server scripts,
	not in this document.
]]

local ArtDirection = {}

ArtDirection.Catalog = {
	Races = {
		Elf = {
			Identity = "Tall slender forest warrior, pointed ears, long hair, green/brown leather with golden ornaments and a cloak",
			HairVariants = { "Silver", "Blonde", "Brown" },
			Palette = { Cloth = "Forest green / brown leather", Accent = "Gold ornaments" },
		},
		Dwarf = {
			Identity = "Short broad miner with braided beard, leather and bronze/iron armor with geometric engravings",
			HairVariants = { "Brown", "Red", "Gray" },
			Palette = { Cloth = "Brown leather", Accent = "Bronze and iron armor" },
		},
		Human = {
			Identity = "Balanced medieval adventurer, tunic, leather boots, belt, cloak, steel armor accents",
			HairVariants = { "Brown", "Black", "Blonde" },
			Palette = { Cloth = "Blue/brown tunic", Accent = "Steel and silver" },
		},
		Orc = {
			Identity = "Broad olive-green warrior with tusks, pronounced brows, braided dark hair, fur-trimmed leather and iron armor",
			HairVariants = { "Black", "Dark brown" },
			Palette = { Cloth = "Rugged leather and fur", Accent = "Iron armor" },
		},
	},
	Enemies = {
		Wolf = {
			Identity = "Gray or brown furred quadruped with natural proportions",
			Variants = { "Gray", "Brown" },
		},
		WildBoar = {
			Identity = "Stocky brown quadruped with small tusks",
			Variants = { "Brown", "Dark brown" },
		},
		Goblin = {
			Identity = "Short green humanoid, pointed ears, leather rags, rusty dagger and wooden shield",
			Variants = { "Green", "Olive" },
		},
		Bandit = {
			Identity = "Ordinary human in worn medieval clothing with a hood and cheap sword",
			Variants = { "Brown hood", "Gray hood" },
		},
		Skeleton = {
			Identity = "Stylized bones with damaged equipment and a simple sword",
			Variants = { "Aged", "Bleached" },
		},
		CaveSpider = {
			Identity = "Small to medium spider, dark brown or purple",
			Variants = { "Dark brown", "Purple" },
		},
		GiantRat = {
			Identity = "Slightly enlarged rodent of caves and ruins",
			Variants = { "Gray", "Brown" },
		},
		Slime = {
			Identity = "Small translucent green or blue blob with a visible core",
			Variants = { "Green", "Blue" },
		},
		Mushroom = {
			Identity = "Small walking mushroom with an expressive face and spotted cap",
			Variants = { "Red cap", "Brown cap" },
		},
		StoneCreature = {
			Identity = "Small animated rock with simple limbs and subtly glowing eyes",
			Variants = { "Granite", "Slate" },
		},
		Kobold = {
			Identity = "Small reptilian humanoid with basic mining equipment (pickaxe)",
			Variants = { "Brown scales", "Green scales" },
		},
		FireImp = {
			Identity = "Small volcanic creature with subtle ember particles",
			Variants = { "Basalt", "Ember" },
		},
		YoungWyvern = {
			Identity = "Small winged reptile of mountain regions",
			Variants = { "Green", "Slate blue" },
		},
		ForestGuardian = {
			Identity = "Humanoid of wood, roots, leaves and moss with soft green glowing eyes (elite protector)",
			Variants = { "Bark and moss", "Elder bark" },
		},
	},
}

function ArtDirection.GetCatalog()
	return ArtDirection.Catalog
end

return ArtDirection
