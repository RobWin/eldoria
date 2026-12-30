--!strict
--[[
	Which weapon item an enemy visibly holds (docs/WEAPON-ITEMS.md, "Enemy weapons (T8)"). Pure: no Roblox globals,
	no requires; the WeaponDefs rows by id are injected. Look only: enemy damage, reach and drops do not depend on it.
]]

local EnemyWeapons = {}

-- Enemy config.Template -> the weapon ids it may hold; one is chosen by the spawn position, so enemies of one kind
-- hold different weapons. An id that appears twice is twice as likely. The ORDER is pinned: with these lists the
-- authored Greenvale spawns pick distinct weapons (tests/shared/EnemyWeaponsCases.luau); change it only together
-- with that test. No bows and staffs: those of the ranged enemies are in EnemyRangedWeapon.
EnemyWeapons.BY_TEMPLATE = {
	Goblin = { "DaggerGoblin", "SpearGoblin", "SwordGoblinRusty", "DaggerGoblin", "DaggerGoblinHook" },
	Kobold = { "HammerGoblinClubhammer", "DaggerGoblinShiv" },
	Bandit = { "DaggerBandit", "SpearBandit", "DaggerBanditShort", "DaggerBandit" },
	Skeleton = { "DaggerUndead", "SwordUndeadGrave", "SpearWraith", "SwordUndeadGrave" },
	FireImp = { "DaggerGoblinShiv" },
	ForestGuardian = { "HammerElfOakmace" },
	StoneCreature = { "HammerDwarfGreathammer" },
	OrcRaider = { "DaggerOrcBone", "DaggerOrc", "SwordOrcSlab", "SpearOrc", "HammerOrcMaul" },
	DwarfOutlaw = { "SwordDwarfShort", "SwordDwarfBroad", "SpearDwarf", "DaggerDwarfMining" },
	ElfRogue = { "SwordElfShort", "DaggerElfThorn", "SpearElf", "SwordElfLeafBlade" },
	-- What they hold without EldoriaEnemyRanged, or while the mesh of their bow or staff is missing. The Zombie is absent, it fights with empty hands.
	-- The AxeKnight is absent too: its axe is part of its model.
	SkeletonArcher = { "DaggerUndead" },
	OrcShaman = { "DaggerOrcBone" },
	ShadowCultist = { "DaggerUndead" },
	Necromancer = { "DaggerUndead" },
} :: { [string]: { string } }

-- Hand point relative to the root centre (= Body at rest) for the giants, whose hand is not at the end of a hanging
-- arm. Every other kind uses the humanoid fist (root.Size.X / 2 + 0.25, -0.4 * root.Size.Y, 0) of attachEnemyWeapon.
-- Taken from CreatureFactory, right side = +X (side = 1), root.CFrame * CFrame.new(...):
--   ForestGuardian: "Claw" ball (diameter 1.0) at (1 * 2.4, 0.2, -2.3). The humanoid fist would be
--     (3.6 / 2 + 0.25, -0.4 * 7.2, 0) = (2.05, -2.88, 0), 3.86 studs away from the claw.
--   StoneCreature: "Arm" ball (diameter 0.7) at (1 * 1.25, 0.2, 0). The humanoid fist would be
--     (1.8 / 2 + 0.25, -0.4 * 1.9, 0) = (1.15, -0.76, 0), 0.97 studs away from the arm centre.
-- Weapons are not scaled for the giants, see docs/WEAPON-ITEMS.md. Tests compare the table with the built models.
EnemyWeapons.HAND_BY_TEMPLATE = {
	ForestGuardian = { x = 2.4, y = 0.2, z = -2.3 },
	StoneCreature = { x = 1.25, y = 0.2, z = 0 },
} :: { [string]: { x: number, y: number, z: number } }

-- Boss name (RealmEnemies) -> weapon id.
EnemyWeapons.BY_BOSS = {
	["Bandit Captain"] = "HammerBanditMace",
	["Goblin Warlord"] = "SpearGoblin",
	["Grave Knight"] = "HammerUndeadGravemaul",
} :: { [string]: string }

-- CreatureFactory part weapons that the held item replaces; the shield goes only for a two-handed weapon.
EnemyWeapons.BUILT_IN_PARTS = { "Dagger", "SwordBlade", "SwordHilt", "PickHandle", "PickHead" }
EnemyWeapons.SHIELD_PART = "Shield"

-- Any number to an unsigned 32-bit integer of its rounded value.
local function toUint(n: number): number
	if n ~= n or math.abs(n) >= 2 ^ 53 then
		return 0
	end
	return math.round(n) % 2 ^ 32
end

-- a * b modulo 2^32 without losing low bits in the double.
local function multiply(a: number, b: number): number
	local low = bit32.band(a, 0xFFFF) * b
	local high = bit32.rshift(a, 16) * b % 0x10000 * 0x10000
	return (low + high) % 2 ^ 32
end

-- Mixing hash of a spawn. Parity of x + z would not do: hand-authored spawns are mostly multiples of ten.
-- The multipliers are chosen so that the three Greenvale bandits do not all hold the same weapon (tested).
local function spawnHash(x: number, z: number): number
	local h = bit32.bxor(multiply(toUint(x), 0x27D4EB2F), multiply(toUint(z), 0xC2B2AE3D))
	h = multiply(bit32.bxor(h, bit32.rshift(h, 16)), 0x85EBCA6B)
	h = multiply(bit32.bxor(h, bit32.rshift(h, 13)), 0xC2B2AE35)
	return bit32.bxor(h, bit32.rshift(h, 16))
end

-- Weapon id and whether it is two-handed. bossName is nil for an ordinary enemy. nil: unknown enemy or boss, or an id
-- without a row; the enemy then keeps its built-in part weapon. The same spawn always gives the same weapon.
function EnemyWeapons.pick(
	byId: { [string]: any },
	template: string,
	bossName: string?,
	x: number,
	z: number
): (string?, boolean)
	local id: string?
	if bossName ~= nil then
		id = EnemyWeapons.BY_BOSS[bossName]
	else
		local choices = EnemyWeapons.BY_TEMPLATE[template]
		id = choices and choices[spawnHash(x, z) % #choices + 1]
	end
	local row = if id ~= nil then byId[id] else nil
	if row == nil then
		return nil, false
	end
	return id, row.hands == 2
end

-- How the enemy moves the weapon in an attack (CreatureCue.SampleArm): spears thrust, everything else swings.
function EnemyWeapons.swingStyle(weaponType: any): string
	return if weaponType == "spear" then "thrust" else "swing"
end

return EnemyWeapons
