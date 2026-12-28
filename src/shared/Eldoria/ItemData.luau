--[[
	Eldoria – Item & Recipe Database
	Shared between server (authority) and client (UI display).
]]

local ItemData = {}

-- Item type: "Material" | "Tool" | "Consumable" | "Armor" | "Ammo" (Armor: equipSlot category + armor number)
-- Optional Tool field weaponType: "sword" | "axe" | "hammer" | "spear" | "dagger" (all five also come from
--   WeaponDefs rows at the end of the Items definition) | "staff" (three staffs, set in this table, generic staff cast pose)
--   (client melee animation selection only, see MeleeAnimations)
--   | "bow" | "crossbow" (ranged, RangedWeapon.isRanged: SurvivorCoreAdapter.weaponFields registers weaponKind "bow"
--   for both, never melee). Bow fields, all
--   required and validated there: Damage, weaponDrawTime (s), weaponProjectileSpeed (studs/s), weaponMaxRange
--   (studs, <= 300), weaponCooldown (s), weaponAmmo (ONE id of a Type "Ammo" item).
--   Melee Tools from WeaponDefs carry weaponRange (studs) and weaponCooldown (s); a hand-made melee Tool has neither
--   and keeps the SurvivorCoreAdapter defaults (9 studs, 0.6 s).
-- Ammo fields: ammoFor (the weaponType that can shoot it, required),
--   ammoDamage and ammoDrop (multipliers, > 0, required), ammoSpeed (multiplier) and ammoRange (studs,
--   <= 300); the last two are optional, absent or 0 = use the bow's own value. ammoDrag (quadratic drag in 1/stud,
--   0 to 0.01) is optional, absent or 0 = no drag.
-- Healing Consumables carry healFraction (share of MaxHealth) and healSeconds (channel) instead of HealAmount
--   (HealingUse, HealingService); HealAmount is the instant heal of food and water.
-- Required Tool field equipSlot: "weapon" (slots weapon1, weapon2) or "tool" (slot tool), see EquipmentCore. It is
--   declared, never derived: StoneAxe shares the weaponType "axe" with the battle axes and is a tool.
-- Optional Tool field twoHanded: true (boolean, Tools only; blocks the offhand slot, see EquipmentCore)
ItemData.Items = {
	-- Materials
	Wood = {
		Name = "Wood",
		Type = "Material",
		Color = Color3.fromRGB(140, 95, 55),
		Description = "Sturdy timber from Greenvale trees.",
	},
	Stone = {
		Name = "Stone",
		Type = "Material",
		Color = Color3.fromRGB(130, 130, 128),
		Description = "Rough stone, good for tools and walls.",
	},
	IronOre = {
		Name = "Iron Ore",
		Type = "Material",
		Color = Color3.fromRGB(210, 160, 90),
		Description = "Glowing ore veins from the crystal cave.",
	},
	Herb = {
		Name = "Glowfern",
		Type = "Material",
		Color = Color3.fromRGB(120, 255, 140),
		Description = "A faintly glowing herb with healing properties.",
	},
	WolfPelt = {
		Name = "Wolf Pelt",
		Type = "Material",
		Color = Color3.fromRGB(160, 150, 130),
		Description = "Thick pelt from a Greenvale wolf.",
	},
	GoblinTrinket = {
		Name = "Goblin Trinket",
		Type = "Material",
		Color = Color3.fromRGB(180, 60, 60),
		Description = "Crude but curious goblin crafting.",
	},
	Elderwood = {
		rarity = "Uncommon",
		Name = "Elderwood",
		Type = "Material",
		Color = Color3.fromRGB(110, 90, 160),
		Description = "Magically hardened wood from Silverwood elder trees.",
	},
	Moonpetal = {
		rarity = "Uncommon",
		Name = "Moonpetal",
		Type = "Material",
		Color = Color3.fromRGB(190, 160, 255),
		Description = "A silver blossom that blooms under starlight.",
	},
	Glowcap = {
		rarity = "Uncommon",
		Name = "Glowcap",
		Type = "Material",
		Color = Color3.fromRGB(90, 200, 255),
		Description = "A softly glowing mushroom from the deep forest.",
	},
	BoarHide = {
		Name = "Boar Hide",
		Type = "Material",
		Color = Color3.fromRGB(140, 105, 70),
		Description = "Tough hide stripped from a wild boar.",
	},
	BanditCoin = {
		Name = "Gold", -- the one gold item (#2); the id stays BanditCoin
		Type = "Material",
		Color = Color3.fromRGB(215, 180, 90),
		Description = "Gold coins, taken from bandits and raiders. Pays for upgrades.",
	},
	BoneShard = {
		Name = "Bone Shard",
		Type = "Material",
		Color = Color3.fromRGB(225, 220, 205),
		Description = "Crumbling bone from an ancient skeleton.",
	},
	SpiderSilk = {
		Name = "Spider Silk",
		Type = "Material",
		Color = Color3.fromRGB(220, 215, 230),
		Description = "Strong silk spun by a cave spider.",
	},
	RatTail = {
		Name = "Rat Tail",
		Type = "Material",
		Color = Color3.fromRGB(180, 160, 145),
		Description = "The trophy of a slain giant rat.",
	},
	SlimeGel = {
		Name = "Slime Gel",
		Type = "Material",
		Color = Color3.fromRGB(120, 200, 130),
		Description = "Wobbly gel from a forest slime.",
	},
	StoneShard = {
		Name = "Stone Shard",
		Type = "Material",
		Color = Color3.fromRGB(125, 122, 118),
		Description = "Animated fragment of a stone creature.",
	},
	ImpAsh = {
		rarity = "Uncommon",
		Name = "Imp Ash",
		Type = "Material",
		Color = Color3.fromRGB(200, 110, 70),
		Description = "Warm ash left behind by a fire imp.",
	},
	WyvernScale = {
		rarity = "Rare",
		Name = "Wyvern Scale",
		Type = "Material",
		Color = Color3.fromRGB(110, 140, 120),
		Description = "A gleaming scale from a young wyvern.",
	},

	-- Tools (Damage used by the combat system; HarvestBonus adds extra resource yield)
	OldSword = {
		Name = "Old Sword",
		Type = "Tool",
		equipSlot = "weapon",
		weaponType = "sword",
		Color = Color3.fromRGB(160, 165, 175),
		Damage = 10,
		Description = "A worn blade carried by every adventurer.",
	},
	WoodenSword = {
		Name = "Wooden Sword",
		Type = "Tool",
		equipSlot = "weapon",
		weaponType = "sword",
		Color = Color3.fromRGB(170, 130, 80),
		Damage = 12,
		Description = "A simple carved practice sword.",
	},
	StoneAxe = {
		Name = "Stone Axe",
		Type = "Tool",
		equipSlot = "tool",
		weaponType = "axe",
		Color = Color3.fromRGB(140, 140, 138),
		Damage = 8,
		HarvestBonus = 1,
		Description = "Grants +1 resource per harvest.",
	},
	StonePickaxe = {
		Name = "Stone Pickaxe",
		Type = "Tool",
		equipSlot = "tool",
		Color = Color3.fromRGB(125, 118, 110),
		Damage = 7,
		HarvestBonus = 1,
		Description = "Grants +1 resource per harvest. Ideal for mining stone and ore.",
	},
	IronSword = {
		rarity = "Uncommon",
		Name = "Iron Sword",
		Type = "Tool",
		equipSlot = "weapon",
		weaponType = "sword",
		Color = Color3.fromRGB(200, 205, 215),
		Damage = 22,
		Description = "A keen blade forged from cave iron.",
	},
	ElderStaff = {
		rarity = "Rare",
		Name = "Elder Staff",
		Type = "Tool",
		weaponType = "staff", -- presentation only: the generic staff cast pose (MeleeAnimations, MeleePoseData, WeaponGrips)
		equipSlot = "weapon",
		Color = Color3.fromRGB(110, 90, 160),
		Damage = 26,
		HarvestBonus = 1,
		twoHanded = true,
		Description = "A staff of living Elderwood. +1 yield per harvest.",
	},
	-- Bow (docs/RANGED-ANIMATION.md slice 2, data only): ALL values are placeholders pending owner decisions.
	-- No recipe, loot, starter or shop entry; only the Studio-only bow test kit grants them, and the bow
	-- remotes exist only in Studio.
	Shortbow = {
		Name = "Shortbow",
		Type = "Tool",
		equipSlot = "weapon",
		weaponType = "bow",
		Color = Color3.fromRGB(150, 105, 60),
		Damage = 10,
		weaponDrawTime = 1,
		weaponProjectileSpeed = 180,
		weaponMaxRange = 300,
		weaponCooldown = 0.35,
		weaponAmmo = "Arrow",
		twoHanded = true, -- a bow occupies both hands (#31); placeholder until the real model exists
		Description = "A light bow of bent yew. Needs arrows.",
	},

	-- Crossbow (slice 3b, data only): same strict bow path, slower and stronger than the Shortbow. ALL values are
	-- placeholders pending owner decisions.
	HuntingCrossbow = {
		Name = "Hunting Crossbow",
		Type = "Tool",
		equipSlot = "weapon",
		weaponType = "crossbow",
		Color = Color3.fromRGB(120, 85, 55),
		Damage = 18,
		weaponDrawTime = 2,
		weaponProjectileSpeed = 240,
		weaponMaxRange = 300,
		weaponCooldown = 1,
		weaponAmmo = "CrossbowBolt",
		twoHanded = true,
		Description = "A sturdy hunting crossbow. Slow to span. Needs bolts.",
	},

	-- Weapons of the peoples: placeholder values copied from the Shortbow, HuntingCrossbow and ElderStaff, pending
	-- owner decisions. No recipe, loot, starter or shop entry; only the Studio-only weapon picker grants them.
	BowElfYew = {
		Name = "Elven Yew Bow",
		Type = "Tool",
		equipSlot = "weapon",
		weaponType = "bow",
		Color = Color3.fromRGB(120, 130, 75),
		Damage = 10,
		weaponDrawTime = 1,
		weaponProjectileSpeed = 180,
		weaponMaxRange = 300,
		weaponCooldown = 0.35,
		weaponAmmo = "Arrow",
		twoHanded = true,
		Description = "A slender elven bow of yew. Needs arrows.",
	},
	BowOrcHorn = {
		Name = "Orcish Horn Bow",
		Type = "Tool",
		equipSlot = "weapon",
		weaponType = "bow",
		Color = Color3.fromRGB(95, 80, 65),
		Damage = 10,
		weaponDrawTime = 1,
		weaponProjectileSpeed = 180,
		weaponMaxRange = 300,
		weaponCooldown = 0.35,
		weaponAmmo = "Arrow",
		twoHanded = true,
		Description = "A short bow of horn and sinew. Needs arrows.",
	},
	CrossbowDwarfHeavy = {
		Name = "Dwarven Heavy Crossbow",
		Type = "Tool",
		equipSlot = "weapon",
		weaponType = "crossbow",
		Color = Color3.fromRGB(125, 110, 95),
		Damage = 18,
		weaponDrawTime = 2,
		weaponProjectileSpeed = 240,
		weaponMaxRange = 300,
		weaponCooldown = 1,
		weaponAmmo = "CrossbowBolt",
		twoHanded = true,
		Description = "A heavy dwarven crossbow. Slow to span. Needs bolts.",
	},
	StaffElfMoonwood = {
		Name = "Moonwood Staff",
		Type = "Tool",
		weaponType = "staff",
		equipSlot = "weapon",
		Color = Color3.fromRGB(170, 185, 200),
		Damage = 26,
		twoHanded = true,
		Description = "An elven staff of pale moonwood.",
	},
	StaffHumanArchmage = {
		Name = "Archmage Staff",
		Type = "Tool",
		weaponType = "staff",
		equipSlot = "weapon",
		Color = Color3.fromRGB(95, 95, 105),
		Damage = 26,
		twoHanded = true,
		Description = "The tall staff of a human archmage.",
	},

	-- Ammunition: ALL values are placeholders pending owner decisions, granted only like the bow. A bow names ONE
	-- ammo id; WarArrow and FireArrow are shot only after a choice in the Studio-only weapon picker
	-- (RangedWeapon.ammoOf). FireArrow has no burn effect.
	Arrow = {
		Name = "Arrow",
		Type = "Ammo",
		Color = Color3.fromRGB(190, 160, 110),
		ammoFor = "bow",
		ammoDamage = 1,
		ammoDrop = 1,
		ammoDrag = 0, -- placeholder
		Description = "A plain wooden arrow for a bow.",
	},
	WarArrow = {
		Name = "War Arrow",
		Type = "Ammo",
		Color = Color3.fromRGB(150, 150, 160),
		ammoFor = "bow",
		ammoDamage = 1.5, -- placeholder
		ammoDrop = 1, -- placeholder
		ammoDrag = 0, -- placeholder
		Description = "A heavy arrow with a steel head.",
	},
	FireArrow = {
		Name = "Fire Arrow",
		Type = "Ammo",
		Color = Color3.fromRGB(230, 120, 50),
		ammoFor = "bow",
		ammoDamage = 1.25, -- placeholder
		ammoDrop = 1, -- placeholder
		ammoDrag = 0, -- placeholder
		Description = "An arrow wrapped in pitch-soaked cloth.",
	},
	CrossbowBolt = {
		Name = "Crossbow Bolt",
		Type = "Ammo",
		Color = Color3.fromRGB(170, 140, 95),
		ammoFor = "crossbow",
		ammoDamage = 1, -- placeholder
		ammoDrop = 1, -- placeholder
		ammoDrag = 0, -- placeholder
		Description = "A short, stout bolt for a crossbow.",
	},

	-- Consumables
	Bandage = {
		Name = "Bandage",
		Type = "Consumable",
		Color = Color3.fromRGB(235, 225, 205),
		healFraction = 0.25,
		healSeconds = 2,
		Description = "Restores a quarter of your health. Linen soaked in Glowfern.",
	},
	HealingSalve = {
		rarity = "Uncommon",
		Name = "Healing Salve",
		Type = "Consumable",
		Color = Color3.fromRGB(230, 120, 120),
		healFraction = 0.5,
		healSeconds = 3,
		Description = "Restores half of your health. Made from Glowfern.",
	},
	MoonSalve = {
		rarity = "Uncommon",
		Name = "Moon Salve",
		Type = "Consumable",
		Color = Color3.fromRGB(190, 160, 255),
		healFraction = 1,
		healSeconds = 5,
		Description = "Restores all of your health. Brewed from Moonpetals.",
	},
	-- Restores half of the maximum durability of one weapon or of the worn shield (RepairService, docs/WEAPON-ITEMS.md
	-- "Repair"). No healing field: it never restores health. PLACEHOLDER stack limit and recipe until playtests.
	RepairKit = {
		Name = "Repair Kit",
		Type = "Consumable",
		Color = Color3.fromRGB(150, 130, 105),
		Description = "Repairs your most worn weapon or your worn shield by up to half its durability.",
	},
	-- Layer 5B placeholder food/water (Hunger/Thirst amounts live in SurvivalDefs; no recipes).
	WaterFlask = {
		Name = "Water Flask",
		Type = "Consumable",
		Color = Color3.fromRGB(110, 170, 230),
		HealAmount = 1,
		Description = "Restores 35 thirst. Placeholder ration.",
	},
	Bread = {
		Name = "Bread",
		Type = "Consumable",
		Color = Color3.fromRGB(205, 160, 95),
		HealAmount = 1,
		Description = "Restores 30 hunger. Placeholder ration.",
	},
	Wildberries = {
		Name = "Wildberries",
		Type = "Consumable",
		Color = Color3.fromRGB(150, 60, 110),
		HealAmount = 1,
		Description = "Restores 10 hunger and 5 thirst. Placeholder ration.",
	},

	-- Armor (S1 data only: equipSlot is a category, see EquipmentCore.CATEGORY_SLOTS; armor feeds
	-- EquipmentCore.mitigate). Not Tools: the hotbar and Tool materialisation ignore them. Footprints
	-- come from FootprintDefaults via EquipFootprint below; they never stack.
	LeatherCap = {
		Name = "Leather Cap",
		Type = "Armor",
		equipSlot = "head",
		armor = 3,
		Color = Color3.fromRGB(139, 94, 60),
		Description = "A boiled-leather cap.",
	},
	IronHelm = {
		rarity = "Uncommon",
		Name = "Iron Helm",
		Type = "Armor",
		equipSlot = "head",
		armor = 8,
		Color = Color3.fromRGB(170, 175, 185),
		Description = "A plain iron helm.",
	},
	LeatherJerkin = {
		Name = "Leather Jerkin",
		Type = "Armor",
		equipSlot = "chest",
		armor = 10,
		Color = Color3.fromRGB(125, 85, 55),
		Description = "A sturdy leather jerkin.",
	},
	PaddedTrousers = {
		Name = "Padded Trousers",
		Type = "Armor",
		equipSlot = "legs",
		armor = 6,
		Color = Color3.fromRGB(110, 100, 85),
		Description = "Quilted trousers with leather knees.",
	},
	TravelBoots = {
		Name = "Travel Boots",
		Type = "Armor",
		equipSlot = "feet",
		armor = 4,
		Color = Color3.fromRGB(100, 75, 50),
		Description = "Worn but dependable boots.",
	},
	LeatherGloves = {
		Name = "Leather Gloves",
		Type = "Armor",
		equipSlot = "hands",
		armor = 3,
		Color = Color3.fromRGB(135, 100, 70),
		Description = "Supple leather gloves.",
	},
	CopperRing = {
		rarity = "Uncommon",
		Name = "Copper Ring",
		Type = "Armor",
		equipSlot = "ring",
		armor = 1,
		Color = Color3.fromRGB(200, 125, 80),
		Description = "A ring with a faint protective ward.",
	},
	WardAmulet = {
		rarity = "Rare",
		Name = "Ward Amulet",
		Type = "Armor",
		equipSlot = "neck",
		armor = 2,
		Color = Color3.fromRGB(120, 200, 230),
		Description = "A silver amulet humming with old magic.",
	},
	WoodenShield = {
		Name = "Wooden Shield",
		Type = "Armor",
		equipSlot = "offhand",
		armor = 8,
		canBlock = true, -- worn in the offhand it allows the shield block (BlockRules)
		Color = Color3.fromRGB(150, 110, 65),
		Description = "A round shield of braced planks.",
	},
	-- Shields of the peoples: placeholder values copied from the WoodenShield. No recipe, loot or shop entry.
	ShieldHumanHeater = {
		Name = "Heater Shield",
		Type = "Armor",
		equipSlot = "offhand",
		armor = 8,
		canBlock = true,
		Color = Color3.fromRGB(150, 155, 165),
		Description = "A pointed human shield faced with steel.",
	},
	ShieldElfLeaf = {
		Name = "Leaf Shield",
		Type = "Armor",
		equipSlot = "offhand",
		armor = 8,
		canBlock = true,
		Color = Color3.fromRGB(95, 135, 80),
		Description = "A slim elven shield shaped like a leaf.",
	},
	ShieldDwarfIronbound = {
		Name = "Ironbound Shield",
		Type = "Armor",
		equipSlot = "offhand",
		armor = 8,
		canBlock = true,
		Color = Color3.fromRGB(140, 125, 110),
		Description = "A round dwarven shield bound with iron.",
	},
	ShieldOrcScrapwood = {
		Name = "Scrapwood Shield",
		Type = "Armor",
		equipSlot = "offhand",
		armor = 8,
		canBlock = true,
		Color = Color3.fromRGB(110, 85, 60),
		Description = "Rough planks held together by orcish spikes.",
	},
}

-- Recipes: product id -> { Ingredients = { itemId = count }, workbenchLevel = 2 | 3 or absent }. With workbenchLevel the
-- crafter's settlement workbench must have at least that level (checked by the server Port); without it the recipe can
-- be crafted anywhere. The gated recipes have cheap TEST costs (#2, #20).
ItemData.Recipes = {
	WoodenSword = { Ingredients = { Wood = 4 } },
	StoneAxe = { Ingredients = { Stone = 3, Wood = 2 } },
	WoodenShield = { Ingredients = { Wood = 6 } },
	IronSword = { Ingredients = { IronOre = 3, Wood = 1 } },
	Bandage = { Ingredients = { Herb = 1 } },
	HealingSalve = { Ingredients = { Herb = 3 } },
	ElderStaff = { Ingredients = { Elderwood = 3, Moonpetal = 1 } },
	MoonSalve = { Ingredients = { Moonpetal = 2, Glowcap = 1 } },
	RepairKit = { Ingredients = { Wood = 2, IronOre = 1 } }, -- PLACEHOLDER cost, cheaper than a new shield
	LeatherCap = { workbenchLevel = 2, Ingredients = { WolfPelt = 1, BanditCoin = 1 } },
	LeatherJerkin = { workbenchLevel = 2, Ingredients = { WolfPelt = 2, BanditCoin = 2 } },
	IronHelm = { workbenchLevel = 2, Ingredients = { IronOre = 3, BanditCoin = 2 } },
	CopperRing = { workbenchLevel = 3, Ingredients = { IronOre = 2, BanditCoin = 3 } },
	WardAmulet = { workbenchLevel = 3, Ingredients = { IronOre = 1, Herb = 3, BanditCoin = 4 } },
}

-- Inventory metadata defaults (issue #8 / #27). Applied in one place so every item,
-- including future ones, carries the same fields. Explicit values on a definition win.
-- Tools do not stack (maxStack 1); other items default to 20 unless overridden in Placement.
ItemData.Defaults = {
	rarity = "Common",
	tradeable = true,
	width = 1,
	height = 1,
	canRotate = true,
	maxStack = 20,
	toolMaxStack = 1,
}

-- Spatial inventory placement data (G1, docs/INVENTORY-DESIGN.md). Data only: nothing consumes it
-- at runtime yet. Explicit per-item footprint (w x h cells) and stack limit; unlisted fields fall
-- back to Defaults. Owner numbers: swords 2x4, axe/pickaxe 2x3, staff 1x4.
ItemData.Placement = {
	OldSword = { width = 2, height = 4 },
	WoodenSword = { width = 2, height = 4 },
	IronSword = { width = 2, height = 4 },
	StoneAxe = { width = 2, height = 3 },
	StonePickaxe = { width = 2, height = 3 },
	ElderStaff = { width = 1, height = 4 },
	Shortbow = { width = 2, height = 4 }, -- placeholder size pending the bow model's real dimensions
	HuntingCrossbow = { width = 3, height = 2 }, -- placeholder size, like the Shortbow
	BowElfYew = { width = 2, height = 4 }, -- placeholder sizes, copied like the values
	BowOrcHorn = { width = 2, height = 4 },
	CrossbowDwarfHeavy = { width = 3, height = 2 },
	StaffElfMoonwood = { width = 1, height = 4 },
	StaffHumanArchmage = { width = 1, height = 4 },
	Bandage = { maxStack = 5 },
	HealingSalve = { maxStack = 5 },
	MoonSalve = { maxStack = 5 },
	RepairKit = { maxStack = 5 },
	WaterFlask = { width = 1, height = 2, maxStack = 1 },
	Bread = { maxStack = 10 },
	Wildberries = { maxStack = 10 },
	Wood = { width = 1, height = 2, maxStack = 10 },
	Elderwood = { width = 1, height = 2, maxStack = 10 },
	WolfPelt = { width = 2, height = 2, maxStack = 5 },
	BoarHide = { width = 2, height = 2, maxStack = 5 },
	WyvernScale = { width = 2, height = 2, maxStack = 5 },
	BanditCoin = { maxStack = 99 },
	Arrow = { maxStack = 99 }, -- placeholder pending owner decision (all ammunition)
	WarArrow = { maxStack = 99 },
	FireArrow = { maxStack = 99 },
	CrossbowBolt = { maxStack = 99 },
}

-- Footprints (width, height) per equipment category. Applied to Armor items through EquipFootprint;
-- no key here is an item id.
ItemData.FootprintDefaults = {
	shield = { width = 2, height = 4 },
	helmet = { width = 2, height = 2 },
	chest = { width = 2, height = 3 },
	legs = { width = 2, height = 3 },
	boots = { width = 2, height = 2 },
	gloves = { width = 2, height = 2 },
	ring = { width = 1, height = 1 },
	amulet = { width = 1, height = 1 },
}

-- Armor equipSlot category -> FootprintDefaults key. Armor items never stack.
ItemData.EquipFootprint = {
	head = "helmet",
	chest = "chest",
	legs = "legs",
	feet = "boots",
	hands = "gloves",
	ring = "ring",
	neck = "amulet",
	offhand = "shield",
}

-- Hammer, spear, dagger, sword and axe rows (src/shared/Eldoria/WeaponDefs.luau, placeholder stats). Merged here so every
-- consumer keeps reading ItemData.Items; Color comes from the people, the footprint from placementFor.
local WeaponDefs = require(script.Parent.WeaponDefs)
local WeaponStats = require(script.Parent.WeaponStats)
for _, row in ipairs(WeaponDefs.rows) do
	local def = WeaponDefs.toItem(row, WeaponStats)
	local rgb = WeaponDefs.PEOPLE_COLORS[row.people]
	def.Color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	ItemData.Items[row.id] = def
	ItemData.Placement[row.id] = WeaponDefs.placementFor(row)
end

for id, def in pairs(ItemData.Items) do
	local placement = ItemData.Placement[id]
	if placement ~= nil then
		def.width = def.width or placement.width
		def.height = def.height or placement.height
		def.maxStack = def.maxStack or placement.maxStack
	end
	if def.Type == "Armor" then
		local footprint = ItemData.FootprintDefaults[ItemData.EquipFootprint[def.equipSlot]]
		if footprint ~= nil then
			def.width = def.width or footprint.width
			def.height = def.height or footprint.height
		end
		def.maxStack = def.maxStack or 1
	end
	if def.rarity == nil then
		def.rarity = ItemData.Defaults.rarity
	end
	if def.tradeable == nil then
		def.tradeable = ItemData.Defaults.tradeable
	end
	if def.width == nil then
		def.width = ItemData.Defaults.width
	end
	if def.height == nil then
		def.height = ItemData.Defaults.height
	end
	if def.canRotate == nil then
		def.canRotate = ItemData.Defaults.canRotate
	end
	if def.maxStack == nil then
		def.maxStack = if def.Type == "Tool"
			then ItemData.Defaults.toolMaxStack
			else ItemData.Defaults.maxStack
	end
end

function ItemData.Get(id)
	return ItemData.Items[id]
end

return ItemData
