--!strict
--[[
	Item icon specs: pure data (no Roblox types). Each item id maps to a code-drawn archetype plus two
	colours; the client UiKit.drawIcon builds the picture from Frames. Every ItemData id needs an entry
	(tests enforce it); unknown ids fall back to a generic gem.
]]

export type Rgb = { number }
export type Spec = { archetype: string, tint: Rgb, accent: Rgb }

local ItemIcons = {}

ItemIcons.archetypes = {
	"blade",
	"axe",
	"pickaxe",
	"staff",
	"flask",
	"bread",
	"berries",
	"salve",
	"bandage",
	"hide",
	"ore",
	"wood",
	"herb",
	"shard",
	"coin",
	"dust",
	"gel",
	"scale",
	"generic",
}

local function spec(archetype: string, tint: Rgb, accent: Rgb): Spec
	return { archetype = archetype, tint = tint, accent = accent }
end

ItemIcons.specs = {
	-- Materials
	Wood = spec("wood", { 150, 100, 58 }, { 105, 70, 40 }),
	Stone = spec("ore", { 135, 135, 132 }, { 95, 95, 94 }),
	IronOre = spec("ore", { 120, 100, 90 }, { 225, 150, 70 }),
	Herb = spec("herb", { 90, 200, 110 }, { 170, 255, 180 }),
	WolfPelt = spec("hide", { 150, 142, 125 }, { 100, 94, 84 }),
	GoblinTrinket = spec("shard", { 190, 70, 70 }, { 240, 190, 90 }),
	Elderwood = spec("wood", { 110, 90, 160 }, { 175, 150, 230 }),
	Moonpetal = spec("herb", { 190, 160, 255 }, { 245, 240, 255 }),
	Glowcap = spec("herb", { 80, 190, 245 }, { 190, 235, 255 }),
	BoarHide = spec("hide", { 145, 105, 68 }, { 95, 66, 42 }),
	BanditCoin = spec("coin", { 218, 182, 88 }, { 150, 115, 45 }),
	BoneShard = spec("shard", { 228, 222, 205 }, { 170, 162, 145 }),
	SpiderSilk = spec("dust", { 225, 220, 235 }, { 170, 165, 190 }),
	RatTail = spec("hide", { 185, 160, 145 }, { 215, 150, 150 }),
	SlimeGel = spec("gel", { 110, 205, 125 }, { 190, 250, 200 }),
	StoneShard = spec("shard", { 128, 125, 120 }, { 90, 88, 85 }),
	ImpAsh = spec("dust", { 90, 80, 78 }, { 230, 110, 60 }),
	WyvernScale = spec("scale", { 105, 150, 125 }, { 190, 230, 205 }),

	-- Tools
	OldSword = spec("blade", { 160, 165, 175 }, { 120, 85, 55 }),
	WoodenSword = spec("blade", { 178, 135, 82 }, { 110, 75, 45 }),
	StoneAxe = spec("axe", { 140, 140, 138 }, { 120, 82, 50 }),
	StonePickaxe = spec("pickaxe", { 130, 124, 116 }, { 120, 82, 50 }),
	IronSword = spec("blade", { 205, 212, 225 }, { 205, 170, 85 }),
	ElderStaff = spec("staff", { 115, 90, 165 }, { 190, 150, 255 }),
	Shortbow = spec("generic", { 150, 105, 60 }, { 215, 200, 165 }), -- generic until a bow icon exists
	HuntingCrossbow = spec("generic", { 120, 85, 55 }, { 200, 205, 215 }), -- generic, like the bow
	BowElfYew = spec("generic", { 120, 130, 75 }, { 200, 225, 160 }),
	BowOrcHorn = spec("generic", { 95, 80, 65 }, { 220, 210, 185 }),
	CrossbowDwarfHeavy = spec("generic", { 125, 110, 95 }, { 215, 175, 120 }),
	StaffElfMoonwood = spec("staff", { 170, 185, 200 }, { 225, 240, 255 }),
	StaffHumanArchmage = spec("staff", { 95, 95, 105 }, { 190, 210, 240 }),

	-- Ammunition (generic until an arrow icon exists)
	Arrow = spec("generic", { 190, 160, 110 }, { 200, 205, 215 }),
	WarArrow = spec("generic", { 150, 150, 160 }, { 220, 225, 235 }),
	FireArrow = spec("generic", { 230, 120, 50 }, { 255, 205, 110 }),
	CrossbowBolt = spec("generic", { 170, 140, 95 }, { 200, 205, 215 }),

	-- Consumables
	Bandage = spec("bandage", { 236, 226, 206 }, { 200, 70, 70 }),
	HealingSalve = spec("salve", { 225, 100, 100 }, { 120, 90, 60 }),
	MoonSalve = spec("salve", { 185, 155, 255 }, { 120, 100, 170 }),
	RepairKit = spec("generic", { 150, 130, 105 }, { 205, 212, 225 }), -- generic until a tool icon exists
	WaterFlask = spec("flask", { 100, 170, 235 }, { 150, 110, 70 }),
	Bread = spec("bread", { 210, 160, 92 }, { 245, 205, 130 }),
	Wildberries = spec("berries", { 150, 55, 115 }, { 90, 170, 80 }),

	-- Armor (S1: generic gem until dedicated armor icons exist)
	LeatherCap = spec("generic", { 139, 94, 60 }, { 200, 160, 110 }),
	IronHelm = spec("generic", { 170, 175, 185 }, { 225, 230, 240 }),
	LeatherJerkin = spec("generic", { 125, 85, 55 }, { 190, 150, 105 }),
	PaddedTrousers = spec("generic", { 110, 100, 85 }, { 170, 160, 140 }),
	TravelBoots = spec("generic", { 100, 75, 50 }, { 160, 125, 90 }),
	LeatherGloves = spec("generic", { 135, 100, 70 }, { 195, 160, 120 }),
	CopperRing = spec("generic", { 200, 125, 80 }, { 240, 190, 140 }),
	WardAmulet = spec("generic", { 120, 200, 230 }, { 200, 240, 255 }),
	WoodenShield = spec("generic", { 150, 110, 65 }, { 210, 170, 110 }),
	ShieldHumanHeater = spec("generic", { 150, 155, 165 }, { 215, 220, 230 }),
	ShieldElfLeaf = spec("generic", { 95, 135, 80 }, { 185, 220, 160 }),
	ShieldDwarfIronbound = spec("generic", { 140, 125, 110 }, { 215, 190, 150 }),
	ShieldOrcScrapwood = spec("generic", { 110, 85, 60 }, { 175, 170, 160 }),

	-- WeaponDefs rows (axes, daggers, hammers, spears, swords): archetype by class, tint by people
	AxeDwarfBearded = spec("axe", { 170, 130, 90 }, { 230, 190, 150 }),
	AxeHumanHatchet = spec("axe", { 175, 160, 140 }, { 235, 220, 200 }),
	AxeOrcCleaver = spec("axe", { 110, 140, 90 }, { 170, 200, 150 }),
	AxeOrcWar = spec("axe", { 110, 140, 90 }, { 170, 200, 150 }),
	DaggerBandit = spec("blade", { 140, 100, 90 }, { 200, 160, 150 }),
	DaggerBanditBoot = spec("blade", { 140, 100, 90 }, { 200, 160, 150 }),
	DaggerBanditShort = spec("blade", { 140, 100, 90 }, { 200, 160, 150 }),
	DaggerBanditStiletto = spec("blade", { 140, 100, 90 }, { 200, 160, 150 }),
	DaggerDwarf = spec("blade", { 170, 130, 90 }, { 230, 190, 150 }),
	DaggerDwarfChisel = spec("blade", { 170, 130, 90 }, { 230, 190, 150 }),
	DaggerDwarfMining = spec("blade", { 170, 130, 90 }, { 230, 190, 150 }),
	DaggerElf = spec("blade", { 150, 190, 130 }, { 210, 250, 190 }),
	DaggerElfStiletto = spec("blade", { 150, 190, 130 }, { 210, 250, 190 }),
	DaggerElfThorn = spec("blade", { 150, 190, 130 }, { 210, 250, 190 }),
	DaggerGoblin = spec("blade", { 120, 170, 70 }, { 180, 230, 130 }),
	DaggerGoblinHook = spec("blade", { 120, 170, 70 }, { 180, 230, 130 }),
	DaggerGoblinShiv = spec("blade", { 120, 170, 70 }, { 180, 230, 130 }),
	DaggerHuman = spec("blade", { 175, 160, 140 }, { 235, 220, 200 }),
	DaggerHumanHunting = spec("blade", { 175, 160, 140 }, { 235, 220, 200 }),
	DaggerHumanRondel = spec("blade", { 175, 160, 140 }, { 235, 220, 200 }),
	DaggerHumanShort = spec("blade", { 175, 160, 140 }, { 235, 220, 200 }),
	DaggerHumanThrowing = spec("blade", { 175, 160, 140 }, { 235, 220, 200 }),
	DaggerOrc = spec("blade", { 110, 140, 90 }, { 170, 200, 150 }),
	DaggerOrcBone = spec("blade", { 110, 140, 90 }, { 170, 200, 150 }),
	DaggerTusk = spec("blade", { 110, 140, 90 }, { 170, 200, 150 }),
	DaggerUndead = spec("blade", { 160, 175, 180 }, { 220, 235, 240 }),
	HammerBanditMace = spec("axe", { 140, 100, 90 }, { 200, 160, 150 }),
	HammerDwarfGreathammer = spec("axe", { 170, 130, 90 }, { 230, 190, 150 }),
	HammerElfOakmace = spec("axe", { 150, 190, 130 }, { 210, 250, 190 }),
	HammerGoblinClubhammer = spec("axe", { 120, 170, 70 }, { 180, 230, 130 }),
	HammerHumanFlangedmace = spec("axe", { 175, 160, 140 }, { 235, 220, 200 }),
	HammerHumanWarhammer = spec("axe", { 175, 160, 140 }, { 235, 220, 200 }),
	HammerOrcMaul = spec("axe", { 110, 140, 90 }, { 170, 200, 150 }),
	HammerUndeadGravemaul = spec("axe", { 160, 175, 180 }, { 220, 235, 240 }),
	SpearBandit = spec("staff", { 140, 100, 90 }, { 200, 160, 150 }),
	SpearDwarf = spec("staff", { 170, 130, 90 }, { 230, 190, 150 }),
	SpearElf = spec("staff", { 150, 190, 130 }, { 210, 250, 190 }),
	SpearGoblin = spec("staff", { 120, 170, 70 }, { 180, 230, 130 }),
	SpearHalberd = spec("staff", { 170, 130, 90 }, { 230, 190, 150 }),
	SpearHuman = spec("staff", { 175, 160, 140 }, { 235, 220, 200 }),
	SpearOrc = spec("staff", { 110, 140, 90 }, { 170, 200, 150 }),
	SpearWraith = spec("staff", { 160, 175, 180 }, { 220, 235, 240 }),
	SwordDwarfBroad = spec("blade", { 170, 130, 90 }, { 230, 190, 150 }),
	SwordDwarfShort = spec("blade", { 170, 130, 90 }, { 230, 190, 150 }),
	SwordElfLeafBlade = spec("blade", { 150, 190, 130 }, { 210, 250, 190 }),
	SwordElfShort = spec("blade", { 150, 190, 130 }, { 210, 250, 190 }),
	SwordGoblinRusty = spec("blade", { 120, 170, 70 }, { 180, 230, 130 }),
	SwordGoblinScrap = spec("blade", { 120, 170, 70 }, { 180, 230, 130 }),
	SwordHumanArming = spec("blade", { 175, 160, 140 }, { 235, 220, 200 }),
	SwordHumanBastard = spec("blade", { 175, 160, 140 }, { 235, 220, 200 }),
	SwordOrcSlab = spec("blade", { 110, 140, 90 }, { 170, 200, 150 }),
	SwordUndeadGrave = spec("blade", { 160, 175, 180 }, { 220, 235, 240 }),
} :: { [string]: Spec }

local GENERIC: Spec = spec("generic", { 150, 150, 160 }, { 220, 220, 235 })

function ItemIcons.get(itemId: any): Spec
	if type(itemId) == "string" then
		local found = ItemIcons.specs[itemId]
		if found then
			return found
		end
	end
	return GENERIC
end

local function checkColor(problems: { string }, label: string, color: any)
	if type(color) ~= "table" or #color ~= 3 then
		table.insert(problems, label .. ": colour must be {r,g,b}")
		return
	end
	for _, channel in ipairs(color) do
		if type(channel) ~= "number" or channel ~= channel or channel < 0 or channel > 255 then
			table.insert(problems, label .. ": channel out of range 0-255")
			return
		end
	end
end

-- Returns a list of problems (empty when every spec is well-formed).
function ItemIcons.validate(): { string }
	local problems: { string } = {}
	local known: { [string]: boolean } = {}
	for _, name in ipairs(ItemIcons.archetypes) do
		known[name] = true
	end
	for id, s in pairs(ItemIcons.specs) do
		if type(s) ~= "table" then
			table.insert(problems, id .. ": spec is not a table")
			continue
		end
		if type(s.archetype) ~= "string" or not known[s.archetype] then
			table.insert(problems, id .. ": unknown archetype")
		end
		checkColor(problems, id .. ".tint", s.tint)
		checkColor(problems, id .. ".accent", s.accent)
	end
	return problems
end

return ItemIcons
