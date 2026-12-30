--!strict
--[[
	Eldoria – SurvivorCore Layer 1 adapter (pure; no Roblox services; requires only the pure RangedWeapon rule).

	Maps Eldoria data onto the vendored SurvivorCore Inventory system and back. Lune-testable.
	Nothing here touches a DataStore or a Player; EldoriaSurvivorCorePort applies the results.

	(a) Item definitions: Eldoria ItemData stays the item-definition source. toItemDefs turns it
	    into SurvivorCore Items registry defs (vendor shared/InventoryTypes.luau ItemDef shape).
	(b) Inventory: a v1 blob { Inventory = { [itemId] = count }, EquippedTools = { itemId } } is
	    turned into a SurvivorCore slot snapshot (fromV1) and back into the v1 projection (toV1).
	(c) Layer 2 combat: weaponFields (Tool -> melee def, ranged weaponType -> strict bow def),
	    ammoFields (strict Type "Ammo" modifiers),
	    scaleDamage (race DamageMult), wrapDamage/resolveHit (Mobs.damage wrapper logic) and
	    mobAttributes (enemy archetype -> Mobs attributes).
	(d) Package A: DISABLED_INVENTORY_REMOTES and the starter-kit top-up (starterTopUp).
	(e) Layer 3a/3b: toRecipeDefs, gatherAttributes, harvestYield.
	(f) Layer 3c: ENEMY_TEMPLATES, counterVocabulary and strict toAchievementDefs.
	(g) Layer 4A: projectionEquals and newInventorySync (central inventory sync state machine).
	(h) Layer 4B: strict toQuestDefs, newQuestRewardGuard and payQuestReward (Eldoria-paid rewards).
	(i) Layer 5A: SURVIVAL_STATS (Hunger + Thirst only), strict toSurvivalStatDefs, and the
	    non-lethal regeneration model regenFactor / regenStep / survivalFraction.
	(j) Layer 5B: strict toSurvivalItemDefs, survivalDeltas, survivalMissingPoints and the
	    no-effect refusal predicate wouldHaveEffect (food/water consumables).
	(k) Layer 6: MOVEMENT_STATS (Energy), strict toMovementStatDefs, MOVEMENT_CONFIG with the strict
	    validateMovementConfig, and the speed-factor clamp speedFactor / raceSpeedFactor.

	Why capacity must be configured: v1 counts are unbounded and Eldoria Tools have maxStack 1,
	while SurvivorCore defaults to 5 pocket slots (vendor shared/InventoryConfig.luau:20) and a
	def without `stack` stacks to 1. SurvivorCore's addQty (vendor systems/Inventory.luau:177-225)
	places PARTIALLY on slot exhaustion and the remainder vanishes. So the adapter uses one slot per
	distinct item, a huge per-item stack, zero weight, no category (no auto-hotbar pin), and an
	explicit overflow ledger for anything that still does not fit. Invalid input goes to a
	quarantine ledger (ideas from InventorySchema.luau; GridInventory is not used). Nothing is
	dropped silently and the input is never mutated.

	Unlike InventorySchema v2, Layer 1 does NOT clamp the inflated starter-kit tool counts: the
	projection must reproduce the v1 counts exactly so canResumeV1Writes can compare them.
]]

export type EldoriaDef = { [string]: any }
export type ScDef = {
	id: string,
	name: string,
	description: string?,
	stack: number,
	weight: number,
	eldoriaType: string?,
	-- Layer 2 (Tool defs only): SurvivorCore Combat weapon fields (vendor systems/Combat.luau:7-10).
	weaponKind: string?,
	weaponDamage: number?,
	weaponRange: number?,
	weaponCooldown: number?,
	-- Bow defs only (Combat.luau onBowRelease).
	weaponDrawTime: number?,
	weaponProjectileSpeed: number?,
	weaponMaxRange: number?,
	weaponAmmo: string?,
	-- Ammo defs only (Combat.luau arrowMods).
	ammoDamage: number?,
	ammoDrop: number?,
	ammoSpeed: number?,
	ammoRange: number?,
	ammoDrag: number?,
}
export type WeaponFields = {
	weaponKind: string,
	weaponDamage: number,
	weaponCooldown: number,
	-- Melee only.
	weaponRange: number?,
	-- Bow only.
	weaponDrawTime: number?,
	weaponProjectileSpeed: number?,
	weaponMaxRange: number?,
	weaponAmmo: string?,
}
export type AmmoFields = {
	ammoDamage: number,
	ammoDrop: number,
	ammoSpeed: number?,
	ammoRange: number?,
	ammoDrag: number?,
}
export type Slot = { slot: number, itemId: string, qty: number }
export type Overflow = { itemId: string, qty: number, reason: string }
export type Quarantined = { reason: string, itemId: string?, value: any? }
export type Snapshot = {
	slots: { Slot },
	overflow: { Overflow },
	quarantine: { Quarantined },
	equippedTools: { string },
	capacity: number,
}
export type Projection = { Inventory: { [string]: number }, EquippedTools: { string } }
export type Options = {
	capacity: number,
	-- Per-item stack limit; defaults to STACK_LIMIT (the value toItemDefs registers).
	stackOf: ((itemId: string, def: EldoriaDef) -> number)?,
}

local RangedWeapon = require(script.Parent.RangedWeapon)

local Adapter = {}

-- Largest per-slot quantity the adapter registers (fits a 32-bit signed integer attribute).
Adapter.STACK_LIMIT = 2147483647
-- Carry weight override: every Eldoria def weighs 0, this is only a safety net.
Adapter.CARRY_WEIGHT = 1e12
-- SurvivorCore's pocket-slot default (vendor shared/InventoryConfig.luau:20). Documentation only.
Adapter.SURVIVORCORE_DEFAULT_SLOTS = 5
-- SurvivorCore sanitizeItemId (vendor systems/Inventory.luau:78-87): ids failing this are rejected.
Adapter.ID_MAX_LENGTH = 40
Adapter.ID_PATTERN = "^[%w_%-%s]+$"

local function isInteger(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge and n % 1 == 0
end

function Adapter.isValidId(itemId: any): boolean
	return type(itemId) == "string"
		and itemId ~= ""
		and #itemId <= Adapter.ID_MAX_LENGTH
		and string.match(itemId, Adapter.ID_PATTERN) ~= nil
end

-- Layer 2 melee constants, carried over from the former Eldoria melee handler (removed):
-- 9 studs reach, Damage attribute default 5, 0.6 s swing cooldown. Defaults of tools without their own values.
Adapter.MELEE_RANGE = 9
Adapter.MELEE_COOLDOWN = 0.6
Adapter.DEFAULT_TOOL_DAMAGE = 5
-- Enemy AI constants carried over from the former Eldoria enemy loop (removed): attack every
-- 1.2 s within 5 studs, wander up to 20 studs around spawn.
Adapter.ENEMY_ATTACK_COOLDOWN = 1.2
Adapter.ENEMY_ATTACK_RANGE = 5
Adapter.ENEMY_WANDER_RADIUS = 20
Adapter.ENEMY_LEASH_FACTOR = 2

-- Bow bounds (docs/RANGED-ANIMATION.md slice 2). The range cap bounds the vendor arrow simulation (one
-- raycast per StepSize studs); the cooldown floor is the vendor default (CombatConfig Bow.Cooldown).
Adapter.BOW_MAX_RANGE = 300
Adapter.BOW_MIN_COOLDOWN = 0.35
-- Absurd-value limits (placeholders, owner tunes later): finite values above these are REJECTED, not clamped.
Adapter.BOW_MAX_DAMAGE = 1000
Adapter.BOW_MAX_DRAW_TIME = 10
Adapter.BOW_MAX_PROJECTILE_SPEED = 1000
Adapter.AMMO_MAX_MODIFIER = 1000
-- Quadratic drag in 1/stud. The step cap of the vendor Ballistics module is derived from this bound and from
-- BOW_MAX_RANGE: change them together.
Adapter.AMMO_MAX_DRAG = 0.01

local function isPositive(n: any): boolean
	return type(n) == "number" and n == n and n > 0 and n ~= math.huge
end

local function isBounded(n: any, max: number): boolean
	return isPositive(n) and n <= max
end

-- Optional ammo modifier: absent or 0 means "use the bow's own value" in the vendor.
local function isOptionalModifier(n: any): boolean
	return n == nil or n == 0 or isBounded(n, Adapter.AMMO_MAX_MODIFIER)
end

-- Optional ammo drag: absent or a number from 0 (none) to AMMO_MAX_DRAG. NaN fails both comparisons.
local function isOptionalDrag(n: any): boolean
	return n == nil or (type(n) == "number" and n >= 0 and n <= Adapter.AMMO_MAX_DRAG)
end

-- ItemData Type "Ammo" def -> the ammo modifiers Combat.arrowMods reads, or nil plus a reason. STRICT:
-- ammoDamage and ammoDrop must be finite, > 0 and <= AMMO_MAX_MODIFIER; ammoSpeed and ammoRange may be absent or 0. ammoRange is
-- clamped because the vendor uses it INSTEAD of the bow's own (clamped) range. ammoDrag may be absent. Pure.
function Adapter.ammoFields(def: EldoriaDef?): (AmmoFields?, string?)
	if type(def) ~= "table" or def.Type ~= "Ammo" then
		return nil, "not-ammo"
	end
	if not isBounded(def.ammoDamage, Adapter.AMMO_MAX_MODIFIER) then
		return nil, "invalid-ammo-damage"
	end
	if not isBounded(def.ammoDrop, Adapter.AMMO_MAX_MODIFIER) then
		return nil, "invalid-ammo-drop"
	end
	if not isOptionalModifier(def.ammoSpeed) then
		return nil, "invalid-ammo-speed"
	end
	if not isOptionalModifier(def.ammoRange) then
		return nil, "invalid-ammo-range"
	end
	if not isOptionalDrag(def.ammoDrag) then
		return nil, "invalid-ammo-drag"
	end
	return {
		ammoDamage = def.ammoDamage,
		ammoDrop = def.ammoDrop,
		ammoSpeed = def.ammoSpeed,
		ammoRange = if def.ammoRange ~= nil then math.min(def.ammoRange, Adapter.BOW_MAX_RANGE) else nil,
		ammoDrag = def.ammoDrag,
	},
		nil
end

-- STRICT bow mapping, or nil plus a reason. Nothing is defaulted: a missing or invalid value rejects the
-- bow. `items` resolves weaponAmmo, which must name ONE registrable Type "Ammo" item with valid fields.
local function bowFields(def: EldoriaDef, items: { [any]: EldoriaDef }?): (WeaponFields?, string?)
	if not isBounded(def.Damage, Adapter.BOW_MAX_DAMAGE) then
		return nil, "invalid-bow-damage"
	end
	if not isBounded(def.weaponDrawTime, Adapter.BOW_MAX_DRAW_TIME) then
		return nil, "invalid-bow-draw-time"
	end
	if not isBounded(def.weaponProjectileSpeed, Adapter.BOW_MAX_PROJECTILE_SPEED) then
		return nil, "invalid-bow-projectile-speed"
	end
	if not isPositive(def.weaponMaxRange) then
		return nil, "invalid-bow-max-range"
	end
	if not isPositive(def.weaponCooldown) then
		return nil, "invalid-bow-cooldown"
	end
	local ammoId = def.weaponAmmo
	if not Adapter.isValidId(ammoId) then
		return nil, "invalid-bow-ammo"
	end
	if Adapter.ammoFields(if items then items[ammoId] else nil) == nil then
		return nil, "unusable-bow-ammo"
	end
	return {
		weaponKind = "bow",
		weaponDamage = def.Damage,
		weaponDrawTime = def.weaponDrawTime,
		weaponProjectileSpeed = def.weaponProjectileSpeed,
		weaponMaxRange = math.min(def.weaponMaxRange, Adapter.BOW_MAX_RANGE),
		weaponCooldown = math.max(def.weaponCooldown, Adapter.BOW_MIN_COOLDOWN),
		weaponAmmo = ammoId,
	},
		nil
end

-- ItemData def -> SurvivorCore weapon fields, or nil for non-Tool items. Every Eldoria Tool (swords,
-- axes, pickaxes, staff) damaged enemies in the former Eldoria handler, so all are melee, except
-- the ranged weaponTypes ("bow", "crossbow"; RangedWeapon.isRanged): those are a strict bow def (weaponKind
-- "bow", the only ranged kind Combat knows) or nil plus a reason, NEVER a melee fallback. `items`
-- (ItemData.Items) is only needed for ranged weapons.
-- Reach and cooldown come from the item (WeaponDefs rows, already clamped by WeaponStats); hand-made tools have none
-- and keep MELEE_RANGE / MELEE_COOLDOWN.
-- No toolType: ToolEquip is not booted; Eldoria's makeToolInstance keeps creating the Tool.
function Adapter.weaponFields(def: EldoriaDef?, items: { [any]: EldoriaDef }?): (WeaponFields?, string?)
	if type(def) ~= "table" or def.Type ~= "Tool" then
		return nil, nil
	end
	if RangedWeapon.isRanged(def.weaponType) then
		return bowFields(def, items)
	end
	local damage = def.Damage
	if type(damage) ~= "number" or damage ~= damage or damage < 0 or damage == math.huge then
		damage = Adapter.DEFAULT_TOOL_DAMAGE
	end
	return {
		weaponKind = "melee",
		weaponDamage = damage,
		weaponRange = if isPositive(def.weaponRange) then def.weaponRange else Adapter.MELEE_RANGE,
		weaponCooldown = if isPositive(def.weaponCooldown)
			then def.weaponCooldown
			else Adapter.MELEE_COOLDOWN,
	},
		nil
end

-- Race damage multiplier, same rounding as the former Eldoria melee handler:
-- math.floor(damage * DamageMult + 0.5) when the character carries a DamageMult attribute.
-- A missing, non-numeric, negative or non-finite multiplier leaves the damage unchanged.
function Adapter.scaleDamage(damage: number, mult: any): number
	if type(mult) ~= "number" or mult ~= mult or mult < 0 or mult == math.huge then
		return damage
	end
	return math.floor(damage * mult + 0.5)
end

--[[
	Mobs.damage wrapper (Layer 2). SurvivorCore has no damage hook, so the port replaces Mobs.damage
	on the shared module table with wrapDamage(raw, probe). The wrapper:
	  1. scales the amount by the attacker's race DamageMult (scaleDamage) for Player sources only, then
	     reduces it by the target's defence (every source; probe.mitigate is EquipmentCore.mitigate) and, for Player
	     sources, multiplies the result by probe.factor (the tutorial against a quest guard; optional);
	  2. stamps LastDamagerUserId BEFORE the raw damage call, only for a living target hit by a
	     Player source (Eldoria's Died handler credits loot from that attribute);
	  3. forwards model, scaled amount and source unchanged otherwise.
	The probe abstracts the Roblox reads/writes so the logic is Lune-testable with fakes.
	wrapDamage is idempotent: wrapping an already wrapped function returns it unchanged, so a
	retried Port.startCombat cannot apply the multiplier or the defence twice.
]]
export type DamageProbe = {
	-- UserId when `source` is a Player, otherwise nil.
	playerUserId: (source: any) -> number?,
	-- The Player source's character DamageMult attribute (any value; scaleDamage validates it).
	damageMult: (source: any) -> any,
	-- True when the target model has a Humanoid with Health > 0.
	isAlive: (model: any) -> boolean,
	-- Writes LastDamagerUserId on the target model.
	stamp: (model: any, userId: number) -> (),
	-- The target's Defence attribute in armor points (any value; mitigate validates it).
	defence: (model: any) -> any,
	-- Damage left after that many armor points.
	mitigate: (damage: number, defence: any) -> number,
	-- Last multiplier of a Player source's hit on this very target (1 = none).
	factor: ((model: any, source: any) -> number)?,
}

local wrappedDamage: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any

function Adapter.isWrappedDamage(fn: any): boolean
	return wrappedDamage[fn] == true
end

-- Pure decision for one hit: returns the amount to forward and the UserId to stamp (or nil).
function Adapter.resolveHit(model: any, amount: number, source: any, probe: DamageProbe): (number, number?)
	local userId = probe.playerUserId(source)
	local stampId = nil
	if userId ~= nil then
		stampId = if probe.isAlive(model) then userId else nil
		amount = Adapter.scaleDamage(amount, probe.damageMult(source))
	end
	amount = probe.mitigate(amount, probe.defence(model))
	if userId ~= nil and probe.factor ~= nil then
		amount *= probe.factor(model, source)
	end
	return amount, stampId
end

function Adapter.wrapDamage(rawDamage: any, probe: DamageProbe): any
	if wrappedDamage[rawDamage] then
		return rawDamage
	end
	local function wrapper(model: any, amount: number, source: any): any
		local scaled, stampId = Adapter.resolveHit(model, amount, source, probe)
		if stampId ~= nil then
			probe.stamp(model, stampId)
		end
		return rawDamage(model, scaled, source)
	end
	wrappedDamage[wrapper] = true
	return wrapper
end

--[[
	SurvivorCore's own client -> server inventory remotes (vendor systems/Inventory.luau:905-937,
	wireRemotes). Eldoria drives the SurvivorCore inventory only through the server API, so the
	port destroys these RemoteEvents right after Inventory.start(); clients cannot fire them.
	Destroying a RemoteEvent disconnects its OnServerEvent handlers. This is done in the port, not
	in the vendor file: the adopted SurvivorCore is Eldoria's own code and freely modifiable; since
	adoption commit 405e866 only systems/Inventory.luau and systems/Crafting.luau were changed.
]]
Adapter.DISABLED_INVENTORY_REMOTES = {
	"InventorySwapSlots",
	"InventorySplitStack",
	"InventoryUseItem",
	"InventoryEquip",
	"InventoryUnequip",
	"InventorySetHotbar",
	"InventorySwapHotbar",
	"InventoryUseHotbar",
}

-- Starter kit tools granted when a player commits to a race (EldoriaServer).
Adapter.STARTER_TOOLS = { "OldSword", "StoneAxe", "StonePickaxe" }
-- Hand slots the kit is put on in; the pickaxe stays in the grid (one tool slot).
Adapter.STARTER_SLOTS = { weapon1 = "OldSword", tool = "StoneAxe" }

-- Starter-kit top-up: for each tool, the amount missing to reach quantity 1 in `held`
-- (an itemId -> count projection). Invalid or missing counts count as 0. Tools already held
-- (any count >= 1) get nothing, so repeated calls never duplicate. Returns entries in tool order.
function Adapter.starterTopUp(held: any, tools: { string }): { { itemId: string, qty: number } }
	local out: { { itemId: string, qty: number } } = {}
	local map = if type(held) == "table" then held else {}
	for _, itemId in ipairs(tools) do
		local count = map[itemId]
		if not isInteger(count) or count < 0 then
			count = 0
		end
		if count < 1 then
			table.insert(out, { itemId = itemId, qty = 1 - count })
		end
	end
	return out
end

local function finiteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Layer 7a. Starter tool ids from a list ({ "OldSword", ... }, as Adapter.STARTER_TOOLS) or a
-- set ({ OldSword = true }); anything else yields an empty set.
local function starterSet(starterTools: any): { [string]: boolean }
	local set: { [string]: boolean } = {}
	if type(starterTools) ~= "table" then
		return set
	end
	for k, v in pairs(starterTools) do
		if type(k) == "number" and type(v) == "string" then
			set[v] = true
		elseif type(k) == "string" and v == true then
			set[k] = true
		end
	end
	return set
end

-- Layer 7a death drop from the LIVE projection (itemId -> count). Every held item drops fully,
-- except a starter tool keeps min(held, 1). Counts are sanitized (non-finite, <= 0 and non-number
-- ignored; fractions floored). drop + keep == sanitized held per item; drop never holds 0 or
-- negative entries. Nothing is mutated; an empty drop (totalDropped 0) means: create NO bag.
function Adapter.deathDrop(
	projection: any,
	starterTools: any
): { drop: { [string]: number }, keep: { [string]: number }, totalDropped: number }
	local drop: { [string]: number } = {}
	local keep: { [string]: number } = {}
	local total = 0
	if type(projection) == "table" then
		local starters = starterSet(starterTools)
		for itemId, raw in pairs(projection) do
			if type(itemId) == "string" and finiteNumber(raw) then
				local held = math.floor(raw)
				if held >= 1 then
					local kept = if starters[itemId] then 1 else 0
					if kept > 0 then
						keep[itemId] = kept
					end
					local dropped = held - kept
					if dropped > 0 then
						drop[itemId] = dropped
						total += dropped
					end
				end
			end
		end
	end
	return { drop = drop, keep = keep, totalDropped = total }
end

-- Layer 7a bag position (plain numbers in the result, no Roblox services). Inputs may be { x, y, z }
-- tables or Roblox Vector3 values (Luau type "vector", read through lowercase x/y/z). The ground hit is used (+0.5 up) when finite and not below
-- `fallenPartsDestroyHeight`; otherwise the spawn is used (+0.5 up, usedFallback = true).
-- A death position that is non-finite or below the destroy height (void death) forces the
-- fallback. An invalid spawn returns nil. An invalid destroy height is treated as no floor.
function Adapter.bagPosition(
	deathPosition: any,
	groundHitPosition: any,
	spawnPosition: any,
	fallenPartsDestroyHeight: any
): { x: number, y: number, z: number, usedFallback: boolean }?
	local floorY = if finiteNumber(fallenPartsDestroyHeight) then fallenPartsDestroyHeight else -math.huge
	local function valid(p: any): boolean
		local kind = type(p)
		return (kind == "table" or kind == "vector")
			and finiteNumber(p.x)
			and finiteNumber(p.y)
			and finiteNumber(p.z)
			and p.y >= floorY
	end
	if valid(deathPosition) and valid(groundHitPosition) then
		return {
			x = groundHitPosition.x,
			y = groundHitPosition.y + 0.5,
			z = groundHitPosition.z,
			usedFallback = false,
		}
	end
	if valid(spawnPosition) then
		return { x = spawnPosition.x, y = spawnPosition.y + 0.5, z = spawnPosition.z, usedFallback = true }
	end
	return nil
end

--[[
	Layer 3b harvesting. The Config.override("Harvesting", ...) delta (vendor
	shared/HarvestingConfig.luau:16-21): no HP billboard (Eldoria hides the node instead) and no
	swing cooldown (the ProximityPrompt already throttles; the tool-swing remote is destroyed).
]]
Adapter.HARVESTING_CONFIG = { ShowHealthBar = false, SwingCooldown = 0 }

-- Resource node attributes -> the attribute table vendor Harvesting.readNode reads
-- (systems/Harvesting.luau:37-47), or nil plus a reason. `attrs` needs ItemType and optionally
-- YieldAmount. `getItem` is ItemData.Get. Pure: nothing is mutated.
-- _DestroyOnDeplete MUST be stamped false (the vendor default destroys the node).
function Adapter.gatherAttributes(attrs: any, getItem: (string) -> EldoriaDef?): ({ [string]: any }?, string?)
	if type(attrs) ~= "table" then
		return nil, "no attributes"
	end
	local itemType = attrs.ItemType
	if itemType == nil then
		return nil, "missing ItemType"
	end
	if not Adapter.isValidId(itemType) then
		return nil, "invalid ItemType"
	end
	if getItem(itemType) == nil then
		return nil, "unknown ItemType " .. tostring(itemType)
	end
	local yield = attrs.YieldAmount
	if yield == nil then
		yield = 1
	end
	if not isInteger(yield) or yield < 1 then
		return nil, "invalid YieldAmount"
	end
	return {
		_ItemId = itemType,
		_Resource = itemType,
		_RequireTool = "",
		_YieldMin = yield,
		_YieldMax = yield,
		_HP = 1,
		_MaxHP = 1,
		_DestroyOnDeplete = false,
	},
		nil
end

local function bonusOf(value: any): number
	if type(value) ~= "number" or value ~= value or value <= 0 or value == math.huge then
		return 0
	end
	return math.floor(value)
end

-- Harvest yield per interaction: base (default 1) + equipped tool HarvestBonus + race
-- HarvestBonus. Nil, NaN, infinite, zero and negative bonuses are ignored; the result is an
-- integer of at least 1.
function Adapter.harvestYield(base: any, toolBonus: any, raceBonus: any): number
	local amount = 1
	if type(base) == "number" and base == base and base ~= math.huge and base >= 1 then
		amount = math.floor(base)
	end
	return math.max(1, amount + bonusOf(toolBonus) + bonusOf(raceBonus))
end

-- Eldoria enemy archetype config -> SurvivorCore Mobs attributes (vendor systems/Mobs.luau:59-95).
-- Must be set on the model BEFORE Mobs.adopt, otherwise it resolves to neutral / 50 HP / speed 6.
-- Values are positive: Mobs treats 0 and "" as unset.
-- `profile` (optional, EnemyAttackProfiles.Get(config.Template)) adds the attack wind-up attributes
-- AttackWindup, AttackReach and AttackArchetype; without a profile no Attack wind-up keys are emitted.
function Adapter.mobAttributes(config: EldoriaDef, profile: { [string]: any }?): { [string]: any }
	local aggro = tonumber(config.AggroRange) or 40
	local attrs: { [string]: any } = {
		MobType = tostring(config.Template or config.Name),
		Faction = "hostile",
		Health = config.Health,
		WalkSpeed = config.WalkSpeed,
		-- Eldoria chased and wandered at the same speed.
		RunSpeed = config.WalkSpeed,
		AttackDamage = config.Damage,
		AttackCooldown = Adapter.ENEMY_ATTACK_COOLDOWN,
		AttackRange = Adapter.ENEMY_ATTACK_RANGE,
		AggroRange = aggro,
		-- Eldoria had no leash; give a chase room beyond the aggro radius.
		LeashRange = aggro * Adapter.ENEMY_LEASH_FACTOR,
		WanderRadius = Adapter.ENEMY_WANDER_RADIUS,
	}
	if type(profile) == "table" then
		local windup = tonumber(profile.windup)
		local reach = tonumber(profile.reach)
		if windup and windup == windup and windup > 0 then
			attrs.AttackWindup = windup
		end
		if reach and reach == reach and reach > 0 then
			attrs.AttackReach = reach
		end
		if type(profile.archetype) == "string" and profile.archetype ~= "" then
			attrs.AttackArchetype = profile.archetype
		end
	end
	return attrs
end

-- (a) Eldoria ItemData.Items -> SurvivorCore Items registry defs, sorted by id.
-- Returns defs and a list of ids that cannot be registered (invalid for SurvivorCore), with a reason.
-- Tool defs always carry the Layer 2 weapon fields (weaponFields), Ammo defs the ammoFields. A bow or
-- ammo def that fails validation is rejected as a whole, never registered in a weaker form.
function Adapter.toItemDefs(items: { [any]: EldoriaDef }): ({ ScDef }, { Quarantined })
	local ids: { string } = {}
	local rejected: { Quarantined } = {}
	for itemId in pairs(items) do
		if Adapter.isValidId(itemId) then
			table.insert(ids, itemId)
		else
			table.insert(rejected, { reason = "invalid-item-id", itemId = tostring(itemId) })
		end
	end
	table.sort(ids)
	local defs: { ScDef } = {}
	for _, itemId in ipairs(ids) do
		local def = items[itemId]
		local scDef: ScDef = {
			id = itemId,
			name = if type(def.Name) == "string" then def.Name else itemId,
			description = if type(def.Description) == "string" then def.Description else nil,
			stack = Adapter.STACK_LIMIT,
			weight = 0,
			eldoriaType = if type(def.Type) == "string" then def.Type else nil,
		}
		local weapon, reason = Adapter.weaponFields(def, items)
		if weapon then
			scDef.weaponKind = weapon.weaponKind
			scDef.weaponDamage = weapon.weaponDamage
			scDef.weaponRange = weapon.weaponRange
			scDef.weaponCooldown = weapon.weaponCooldown
			scDef.weaponDrawTime = weapon.weaponDrawTime
			scDef.weaponProjectileSpeed = weapon.weaponProjectileSpeed
			scDef.weaponMaxRange = weapon.weaponMaxRange
			scDef.weaponAmmo = weapon.weaponAmmo
		end
		if def.Type == "Ammo" then
			local ammo, ammoReason = Adapter.ammoFields(def)
			reason = ammoReason
			if ammo then
				scDef.ammoDamage = ammo.ammoDamage
				scDef.ammoDrop = ammo.ammoDrop
				scDef.ammoSpeed = ammo.ammoSpeed
				scDef.ammoRange = ammo.ammoRange
				scDef.ammoDrag = ammo.ammoDrag
			end
		end
		if reason ~= nil then
			table.insert(rejected, { reason = reason, itemId = itemId })
		else
			table.insert(defs, scDef)
		end
	end
	return defs, rejected
end

Adapter.MAX_WORKBENCH_LEVEL = 3 -- pinned to Settlement.MAX_LEVEL by a test

export type RecipeIngredient = { item: string, count: number }
export type RecipeDef = {
	id: string,
	station: string,
	ingredients: { RecipeIngredient },
	output: { item: string, count: number },
}

-- (e) Layer 3a crafting: ItemData.Recipes (productId -> { Ingredients = { itemId = count } })
-- -> SurvivorCore Recipes registry defs, sorted by product id, ingredients sorted by item.
-- STRICT: the vendor Crafting.ingredientsOf is lenient (it skips malformed ingredients and
-- coerces counts to >= 1), which would make a bad recipe cheaper or free. A recipe with ANY
-- problem is rejected as a whole (reason + product id) and never partially registered.
-- Pure: the input is not mutated. `items` is ItemData.Items (product and ingredients must be
-- registrable items, i.e. valid ids present in it). The optional workbenchLevel is checked here (a bad one would leave
-- the recipe open) but is not part of the vendor def; the Port gates it with workbenchAllows.
function Adapter.toRecipeDefs(
	recipes: { [any]: any },
	items: { [any]: EldoriaDef }
): ({ RecipeDef }, { Quarantined })
	local rejected: { Quarantined } = {}
	local ids: { string } = {}
	local badKeys: { any } = {}
	for productId in pairs(recipes) do
		if Adapter.isValidId(productId) then
			table.insert(ids, productId)
		else
			table.insert(badKeys, productId)
		end
	end
	table.sort(ids)
	table.sort(badKeys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	for _, key in ipairs(badKeys) do
		table.insert(rejected, { reason = "invalid-product-id", itemId = tostring(key) })
	end

	local defs: { RecipeDef } = {}
	for _, productId in ipairs(ids) do
		local recipe = recipes[productId]
		local reason: string? = nil
		local ingredients: { RecipeIngredient } = {}
		if items[productId] == nil then
			reason = "unknown-product"
		elseif type(recipe) ~= "table" then
			reason = "recipe-not-a-table"
		elseif type(recipe.Ingredients) ~= "table" then
			reason = "ingredients-not-a-table"
		elseif
			recipe.workbenchLevel ~= nil
			and not (
				isInteger(recipe.workbenchLevel)
				and recipe.workbenchLevel >= 2
				and recipe.workbenchLevel <= Adapter.MAX_WORKBENCH_LEVEL
			)
		then
			reason = "invalid-workbench-level"
		else
			local names: { string } = {}
			for ingId, count in pairs(recipe.Ingredients) do
				if not Adapter.isValidId(ingId) or items[ingId] == nil then
					reason = "unknown-ingredient"
					break
				elseif not isInteger(count) or count <= 0 then
					reason = "invalid-ingredient-count"
					break
				end
				table.insert(names, ingId)
			end
			if reason == nil and #names == 0 then
				reason = "empty-ingredients"
			end
			if reason == nil then
				table.sort(names)
				for _, ingId in ipairs(names) do
					table.insert(ingredients, { item = ingId, count = recipe.Ingredients[ingId] })
				end
			end
		end
		if reason ~= nil then
			table.insert(rejected, { reason = reason, itemId = productId })
		else
			table.insert(defs, {
				id = productId,
				station = "hand",
				ingredients = ingredients,
				output = { item = productId, count = 1 },
			})
		end
	end
	return defs, rejected
end

-- May a recipe be crafted with this workbench level? Without workbenchLevel always; with one only when the level is a
-- number that reaches it, so an unknown level (nil, any other type, NaN) refuses.
function Adapter.workbenchAllows(recipe: any, level: any): boolean
	local needed = if type(recipe) == "table" then recipe.workbenchLevel else nil
	if needed == nil then
		return true
	end
	return type(needed) == "number" and type(level) == "number" and level >= needed
end

-- One slot per registrable item id: any valid v1 inventory then fits without overflow.
function Adapter.slotCapacity(items: { [any]: EldoriaDef }): number
	local defs = Adapter.toItemDefs(items)
	return math.max(1, #defs)
end

-- The Config.override("Inventory", ...) delta (vendor shared/InventoryConfig.luau:18-36).
-- AutoHotbarCategories is not overridden: Config deep-merges tables, and the defs carry no
-- category and no onConsume, so no auto-pin happens anyway.
function Adapter.inventoryConfig(capacity: number): { [string]: any }
	return {
		BasePocketSlots = math.max(1, math.floor(capacity)),
		BasePocketWeight = Adapter.CARRY_WEIGHT,
	}
end

-- Mirrors SurvivorCore addQty fill order (partial stacks first, then empty slots) on plain
-- arrays and returns the amount placed. Weight is ignored (every Eldoria def weighs 0).
local function place(
	slotItem: { string },
	slotQty: { number },
	capacity: number,
	cap: number,
	itemId: string,
	amount: number
): number
	local remaining = amount
	for n = 1, capacity do
		if remaining <= 0 then
			break
		end
		if slotItem[n] == itemId then
			local canAdd = math.min(remaining, cap - slotQty[n])
			if canAdd > 0 then
				slotQty[n] += canAdd
				remaining -= canAdd
			end
		end
	end
	for n = 1, capacity do
		if remaining <= 0 then
			break
		end
		if slotItem[n] == "" then
			local take = math.min(remaining, cap)
			slotItem[n] = itemId
			slotQty[n] = take
			remaining -= take
		end
	end
	return amount - remaining
end

-- (b) v1 blob -> SurvivorCore slot snapshot. `getItem` resolves an id (ItemData.Get).
function Adapter.fromV1(blob: any, getItem: (string) -> EldoriaDef?, options: Options): Snapshot
	local capacity = math.max(1, math.floor(options.capacity))
	local stackOf = options.stackOf
	local out: Snapshot =
		{ slots = {}, overflow = {}, quarantine = {}, equippedTools = {}, capacity = capacity }
	if type(blob) ~= "table" then
		table.insert(out.quarantine, { reason = "blob-not-a-table", value = tostring(blob) })
		return out
	end

	local inventory = blob.Inventory
	if inventory ~= nil and type(inventory) ~= "table" then
		table.insert(out.quarantine, { reason = "inventory-not-a-table", value = tostring(inventory) })
		inventory = nil
	end

	local ids: { string } = {}
	local badKeys: { any } = {}
	for itemId in pairs(inventory or {}) do
		if Adapter.isValidId(itemId) then
			table.insert(ids, itemId)
		else
			table.insert(badKeys, itemId)
		end
	end
	table.sort(ids)
	table.sort(badKeys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	for _, key in ipairs(badKeys) do
		table.insert(
			out.quarantine,
			{ reason = "invalid-item-id", itemId = tostring(key), value = inventory[key] }
		)
	end

	local slotItem: { string } = {}
	local slotQty: { number } = {}
	for n = 1, capacity do
		slotItem[n] = ""
		slotQty[n] = 0
	end

	for _, itemId in ipairs(ids) do
		local count = (inventory :: any)[itemId]
		local def = getItem(itemId)
		if def == nil then
			table.insert(out.quarantine, { reason = "unknown-item", itemId = itemId, value = count })
		elseif type(count) ~= "number" or count ~= count then
			table.insert(
				out.quarantine,
				{ reason = "invalid-count", itemId = itemId, value = tostring(count) }
			)
		elseif not isInteger(count) then
			table.insert(out.quarantine, { reason = "non-integer-count", itemId = itemId, value = count })
		elseif count <= 0 then
			table.insert(out.quarantine, { reason = "non-positive-count", itemId = itemId, value = count })
		else
			local cap = if stackOf then stackOf(itemId, def) else Adapter.STACK_LIMIT
			cap = if isInteger(cap) and cap >= 1 then cap else 1
			local placed = place(slotItem, slotQty, capacity, cap, itemId, count)
			if placed < count then
				table.insert(out.overflow, { itemId = itemId, qty = count - placed, reason = "no-capacity" })
			end
		end
	end

	for n = 1, capacity do
		if slotItem[n] ~= "" then
			table.insert(out.slots, { slot = n, itemId = slotItem[n], qty = slotQty[n] })
		end
	end

	local equipped = blob.EquippedTools
	if equipped ~= nil and type(equipped) ~= "table" then
		table.insert(out.quarantine, { reason = "equipped-not-a-table", value = tostring(equipped) })
		equipped = nil
	end
	-- EquippedTools are physical Tool instances, not inventory quantity: passed through verbatim.
	for _, itemId in ipairs((equipped or {}) :: { any }) do
		if type(itemId) == "string" then
			table.insert(out.equippedTools, itemId)
		else
			table.insert(out.quarantine, { reason = "invalid-equipped-entry", value = tostring(itemId) })
		end
	end

	return out
end

-- SurvivorCore slots (Inventory.getSlots shape) -> Eldoria itemId -> count map.
function Adapter.projectSlots(slots: { Slot }): { [string]: number }
	local map: { [string]: number } = {}
	for _, s in ipairs(slots) do
		if type(s.itemId) == "string" and s.itemId ~= "" and isInteger(s.qty) and s.qty > 0 then
			map[s.itemId] = (map[s.itemId] or 0) + s.qty
		end
	end
	return map
end

-- Layer 4A: true when two itemId -> count projections hold the same items with the same counts.
-- nil equals only nil (a missing "last pushed" never matches a real projection).
function Adapter.projectionEquals(a: { [string]: number }?, b: { [string]: number }?): boolean
	if a == nil or b == nil then
		return a == b
	end
	for itemId, count in pairs(a) do
		if b[itemId] ~= count then
			return false
		end
	end
	for itemId in pairs(b) do
		if a[itemId] == nil then
			return false
		end
	end
	return true
end

export type InventorySyncDeps<P> = {
	-- Schedules fn once later in the same frame (the port passes task.defer).
	defer: (() -> ()) -> (),
	-- Current projection, or nil when the player has no inventory (not loaded / left the game).
	project: (P) -> { [string]: number }?,
	-- Pushes a changed projection to Eldoria (EldoriaServer's own syncInventory).
	push: (P, { [string]: number }) -> (),
}
export type InventorySync<P> = {
	changed: (P) -> (),
	flush: (P) -> (),
	beginReplace: (P) -> (),
	endReplace: (P) -> (),
	pushed: (P, { [string]: number }) -> (),
	forget: (P) -> (),
	isDirty: (P) -> boolean,
}

--[[
	Layer 4A: the central inventory sync state machine (pure; time and Roblox are injected).
	changed(player) only marks the player dirty and schedules ONE deferred flush per player, so a
	burst of vendor "inventory:changed" hooks coalesces into one push. A flush skips players without
	an inventory (project returns nil) and projections equal to the last pushed one (pushed() is
	also called by every explicit Eldoria sync, so craft/harvest/use syncs are not repeated).
	Changes between beginReplace and endReplace are ignored: the replace caller syncs explicitly.
]]
function Adapter.newInventorySync<P>(deps: InventorySyncDeps<P>): InventorySync<P>
	local dirty: { [any]: boolean } = {}
	local replacing: { [any]: boolean } = {}
	local last: { [any]: { [string]: number } } = {}

	local sync = {} :: InventorySync<P>

	function sync.flush(player: P)
		if not dirty[player] then
			return
		end
		dirty[player] = nil
		if replacing[player] then
			return
		end
		local projection = deps.project(player)
		if projection == nil or Adapter.projectionEquals(projection, last[player]) then
			return
		end
		last[player] = table.clone(projection)
		deps.push(player, projection)
	end

	function sync.changed(player: P)
		if replacing[player] or dirty[player] then
			return
		end
		dirty[player] = true
		deps.defer(function()
			sync.flush(player)
		end)
	end

	function sync.beginReplace(player: P)
		replacing[player] = true
	end

	function sync.endReplace(player: P)
		replacing[player] = nil
	end

	function sync.pushed(player: P, projection: { [string]: number })
		last[player] = table.clone(projection)
	end

	function sync.forget(player: P)
		dirty[player] = nil
		replacing[player] = nil
		last[player] = nil
	end

	function sync.isDirty(player: P): boolean
		return dirty[player] == true
	end

	return sync
end

-- Snapshot -> v1 projection. Only what SurvivorCore holds; ledgers stay separate.
function Adapter.toV1(snapshot: Snapshot): Projection
	local tools: { string } = {}
	for _, itemId in ipairs(snapshot.equippedTools) do
		table.insert(tools, itemId)
	end
	return { Inventory = Adapter.projectSlots(snapshot.slots), EquippedTools = tools }
end

-- Quantity of an item held in the overflow and quarantine ledgers (numeric values only).
function Adapter.ledgerQuantity(snapshot: Snapshot, itemId: string): number
	local total = 0
	for _, entry in ipairs(snapshot.overflow) do
		if entry.itemId == itemId then
			total += entry.qty
		end
	end
	for _, entry in ipairs(snapshot.quarantine) do
		if entry.itemId == itemId and type(entry.value) == "number" and entry.value == entry.value then
			total += entry.value
		end
	end
	return total
end

-- Fail-closed decision whether v1 writes could resume: true only if writing `projection` back
-- as the v1 blob would lose nothing that `blobBefore` holds. Any malformed, unknown, quarantined
-- or mismatching entry returns false with reasons. Pure; not called from the autosave path.
function Adapter.canResumeV1Writes(blobBefore: any, projection: any): (boolean, { string })
	local reasons: { string } = {}
	if type(blobBefore) ~= "table" then
		return false, { "blobBefore is not a table" }
	end
	if type(projection) ~= "table" or type(projection.Inventory) ~= "table" then
		return false, { "projection.Inventory is not a table" }
	end
	local before = blobBefore.Inventory
	if before == nil then
		before = {}
	elseif type(before) ~= "table" then
		return false, { "blobBefore.Inventory is not a table" }
	end

	for itemId, count in pairs(before) do
		if not Adapter.isValidId(itemId) then
			table.insert(reasons, "invalid item id " .. tostring(itemId))
		elseif not isInteger(count) or count <= 0 then
			table.insert(reasons, "invalid count for " .. itemId)
		elseif projection.Inventory[itemId] ~= count then
			table.insert(
				reasons,
				string.format(
					"%s: before %d, projection %s",
					itemId,
					count,
					tostring(projection.Inventory[itemId])
				)
			)
		end
	end
	for itemId in pairs(projection.Inventory) do
		if type(itemId) ~= "string" or before[itemId] == nil then
			table.insert(reasons, "projection has item absent before: " .. tostring(itemId))
		end
	end

	local toolsBefore = blobBefore.EquippedTools
	if toolsBefore == nil then
		toolsBefore = {}
	end
	local toolsAfter = projection.EquippedTools
	if toolsAfter == nil then
		toolsAfter = {}
	end
	if type(toolsBefore) ~= "table" or type(toolsAfter) ~= "table" then
		table.insert(reasons, "EquippedTools is not a list")
	elseif #toolsBefore ~= #toolsAfter then
		table.insert(reasons, "EquippedTools length differs")
	else
		for i, itemId in ipairs(toolsBefore) do
			if type(itemId) ~= "string" or toolsAfter[i] ~= itemId then
				table.insert(reasons, "EquippedTools differ at " .. i)
			end
		end
	end

	table.sort(reasons)
	return #reasons == 0, reasons
end

--[[
	(f) Layer 3c progression and achievements. Vendor systems/Progression.luau turns EventBridge
	events into (kind, target, amount) and vendor systems/Achievements.luau bumps the counters
	Progression.counterIds names: "<kind>s_total" and "<kind>s_<target>". The vendor def check
	(shared/AchievementData.luau toDisplay) only requires a non-empty counter string, so a typo
	never unlocks and never fails. toAchievementDefs therefore validates STRICTLY against the
	counters Eldoria can actually produce (counterVocabulary); any rejected def fails the boot.

	Counter sources in Eldoria:
	  kills_*   mob:died fired by vendor Mobs (mobType = enemy Template via Adapter.mobAttributes)
	  crafts_*  craft:end fired by vendor Crafting (target = recipe output item = product id)
	  gathers_* gather:hit fired by vendor Harvesting (target = node ItemType, amount = granted)
	  uses_*    item:use emitted by the port after Eldoria removed a consumed Consumable
	  builds_*  build:stage emitted by Port.buildStage while the hideout stage is campfire or higher (state
	            based; the only target is "Campfire", see Adapter.buildTarget)
	  clears_*  site:enemy emitted by Port.siteEnemyDefeated for each enemy of a listed guarded site that a
	            player defeats (target = GuardSite, see Adapter.CLEAR_SITES); the kill also counts in kills_*
	Since Layer 4B, vendor Quests fires quest:completed and vendor Progression (Progression.luau
	quest:completed resolver) turns it into quests_total / quests_<questId>. Those counters are
	real at runtime but deliberately NOT in counterVocabulary: no achievement is authored against
	them, and the vocabulary is also the quest-objective vocabulary (vendor quest objectives only
	know gather/craft/kill/use/build/clear). An achievement on quests_* stays rejected until it is added here
	together with a test.
]]

-- The 25 enemy archetype templates in EldoriaServer (config.Template; a static test keeps the
-- two lists equal).
Adapter.ENEMY_TEMPLATES = {
	"AxeKnight",
	"Bandit",
	"CaveSpider",
	"CaveTroll",
	"DwarfOutlaw",
	"ElfRogue",
	"FireImp",
	"ForestGuardian",
	"GiantRat",
	"Goblin",
	"Kobold",
	"Minotaur",
	"Mushroom",
	"Necromancer",
	"OrcRaider",
	"OrcShaman",
	"ShadowCultist",
	"Skeleton",
	"SkeletonArcher",
	"Slime",
	"StoneCreature",
	"WildBoar",
	"Wolf",
	"YoungWyvern",
	"Zombie",
}

-- Config.override("Achievements", ...) delta (vendor shared/AchievementsConfig.luau): no vendor
-- Notify toast; the port bridges the achievement:unlocked hook into Eldoria's own notify.
Adapter.ACHIEVEMENTS_CONFIG = { Toasts = false }

Adapter.ACHIEVEMENT_KEY_PATTERN = "^[%w_]+$"
Adapter.ACHIEVEMENT_KEY_MAX_LENGTH = 40

local ACHIEVEMENT_FIELDS = {
	key = true,
	name = true,
	description = true,
	icon = true,
	counter = true,
	threshold = true,
}

-- Hideout stages that count as "a campfire is built" (Hideout.STAGES without "none"). The only build target.
Adapter.BUILD_TARGET = "Campfire"
local BUILD_STAGES = { campfire = true, tent = true, house = true }

-- "Campfire" for a hideout stage of campfire or higher, else nil. Pure; any value.
function Adapter.buildTarget(stage: any): string?
	if type(stage) == "string" and BUILD_STAGES[stage] == true then
		return Adapter.BUILD_TARGET
	end
	return nil
end

-- Guarded sites (attribute GuardSite of the EnemyCamp marker, exact spelling) that a "clear" objective can name,
-- with the enemy template that counts there. A bandit camp also holds a wolf, which does not count.
Adapter.CLEAR_SITES = { torfestung = "Bandit" } :: { [string]: string }

-- The site when it is listed and the defeated enemy is of its template, else nil. Pure; any values.
function Adapter.clearTarget(site: any, template: any): string?
	if type(site) == "string" and template ~= nil and Adapter.CLEAR_SITES[site] == template then
		return site
	end
	return nil
end

-- Every counter id Eldoria produces, as a set. `items` is ItemData.Items, `recipes` is
-- ItemData.Recipes, `templates` is Adapter.ENEMY_TEMPLATES. Pure.
function Adapter.counterVocabulary(
	items: { [any]: EldoriaDef },
	recipes: { [any]: any },
	templates: { string }
): { [string]: boolean }
	local vocab: { [string]: boolean } = {
		kills_total = true,
		crafts_total = true,
		gathers_total = true,
		uses_total = true,
		builds_total = true,
		["builds_" .. Adapter.BUILD_TARGET] = true,
		clears_total = true,
	}
	for site in pairs(Adapter.CLEAR_SITES) do
		vocab["clears_" .. site] = true
	end
	for _, template in ipairs(templates) do
		if Adapter.isValidId(template) then
			vocab["kills_" .. template] = true
		end
	end
	for productId in pairs(recipes) do
		if Adapter.isValidId(productId) and items[productId] ~= nil then
			vocab["crafts_" .. productId] = true
		end
	end
	for itemId, def in pairs(items) do
		if Adapter.isValidId(itemId) and type(def) == "table" then
			if def.Type == "Material" then
				vocab["gathers_" .. itemId] = true
			elseif def.Type == "Consumable" then
				vocab["uses_" .. itemId] = true
			end
		end
	end
	return vocab
end

export type AchievementDef = {
	key: string,
	name: string,
	description: string?,
	icon: string?,
	counter: string,
	threshold: number,
}

local function achievementProblem(
	def: any,
	vocab: { [string]: boolean },
	seen: { [string]: boolean }
): string?
	if type(def) ~= "table" then
		return "def-not-a-table"
	end
	for field in pairs(def) do
		if type(field) ~= "string" or not ACHIEVEMENT_FIELDS[field] then
			return "unknown-field " .. tostring(field)
		end
	end
	local key = def.key
	if
		type(key) ~= "string"
		or #key > Adapter.ACHIEVEMENT_KEY_MAX_LENGTH
		or string.match(key, Adapter.ACHIEVEMENT_KEY_PATTERN) == nil
	then
		return "invalid-key"
	end
	if seen[key] then
		return "duplicate-key"
	end
	if type(def.name) ~= "string" or def.name == "" then
		return "invalid-name"
	end
	if def.description ~= nil and (type(def.description) ~= "string" or def.description == "") then
		return "invalid-description"
	end
	if def.icon ~= nil and (type(def.icon) ~= "string" or def.icon == "") then
		return "invalid-icon"
	end
	if type(def.counter) ~= "string" or not vocab[def.counter] then
		return "unknown-counter " .. tostring(def.counter)
	end
	if not isInteger(def.threshold) or def.threshold < 1 then
		return "invalid-threshold"
	end
	return nil
end

-- Eldoria achievement defs (list) -> vendor Registries.Achievements defs (fresh copies, input
-- order) plus rejected entries { reason, itemId = key }. STRICT: unknown fields, invalid or
-- duplicate keys, empty names, counters outside `vocab` and thresholds that are not integers
-- >= 1 reject the def. A duplicate rejects the later def. Pure: nothing is mutated.
function Adapter.toAchievementDefs(
	defs: any,
	vocab: { [string]: boolean }
): ({ AchievementDef }, { Quarantined })
	local out: { AchievementDef } = {}
	local rejected: { Quarantined } = {}
	if type(defs) ~= "table" then
		return out, { { reason = "defs-not-a-list" } }
	end
	local seen: { [string]: boolean } = {}
	local count = 0
	for _ in pairs(defs) do
		count += 1
	end
	if count ~= #defs then
		table.insert(rejected, { reason = "defs-not-a-list" })
	end
	for _, def in ipairs(defs) do
		local reason = achievementProblem(def, vocab, seen)
		local key = if type(def) == "table" and type(def.key) == "string" then def.key else nil
		if reason ~= nil then
			table.insert(rejected, { reason = reason, itemId = key })
		else
			seen[def.key] = true
			table.insert(out, {
				key = def.key,
				name = def.name,
				description = def.description,
				icon = def.icon,
				counter = def.counter,
				threshold = def.threshold,
			})
		end
	end
	return out, rejected
end

--[[
	(h) Layer 4B quests. Vendor systems/Quests.luau runs accept -> progress -> complete; progress
	comes from the same Progression stream as achievements. Eldoria's safety rules:
	  * REWARDS ARE PAID BY ELDORIA, NOT BY THE VENDOR. Vendor grantRewards (Quests.luau:103-111)
	    re-parks a reward whole when Inventory.add returned false (historically after a partial
	    placement; since G2b-1 addQty is all or nothing, and since G2b-2b-1 the grid gate refuses a
	    reward that does not fit), so a parked reward could be paid twice.
	    toQuestDefs therefore registers every vendor def with EMPTY rewards and returns the
	    validated Eldoria rewards separately; the port pays them on the vendor quest:completed
	    hook through Port.add, at most once per (player UserId, quest id) (payQuestReward).
	  * autoStart = true and turnIn = false always: there are no quest-giver NPCs, the vendor
	    QuestGiver component is never loaded and the QuestAccept / QuestTurnIn remotes are
	    destroyed (DISABLED_QUEST_REMOTES). A def asking for turnIn = true is rejected.
	  * No requires at all: completing a prerequisite auto-accepts dependents from inside
	    tryFinish (Quests.luau:157-162) while onProgress is iterating the active table
	    (Quests.luau:250), i.e. an insert during iteration. The simplest safe rule is to reject
	    every def that carries `requires`.
	  * Objective targets must be non-empty (a vendor blank target matches ANY target,
	    Quests.luau:255) and name a counter Eldoria really produces (counterVocabulary).
]]

-- Config.override("Quests", ...) delta (vendor shared/QuestsConfig.luau): no vendor Notify toast;
-- Eldoria reports completions and rewards through its own notify.
Adapter.QUESTS_CONFIG = { Toasts = false }

-- Client-fireable (or client-facing) remotes vendor Quests.start creates (Quests.luau:318-332).
-- The port destroys every one right after start and asserts it is absent.
Adapter.DISABLED_QUEST_REMOTES = { "QuestAccept", "QuestTurnIn", "Notify" }

Adapter.QUEST_ID_PATTERN = "^[%w_]+$"
Adapter.QUEST_ID_MAX_LENGTH = 40
Adapter.QUEST_OBJECTIVE_TYPES =
	{ gather = true, craft = true, kill = true, use = true, build = true, clear = true }
Adapter.QUEST_MAX_OBJECTIVES = 5
Adapter.QUEST_OBJECTIVE_MAX_COUNT = 1000
Adapter.QUEST_MAX_REWARDS = 3
-- Upper bound for one reward line; keeps a content typo from paying out a fortune.
Adapter.QUEST_REWARD_MAX_COUNT = 10

local QUEST_FIELDS = {
	id = true,
	name = true,
	description = true,
	objectives = true,
	rewards = true,
	requires = true,
	turnIn = true,
	autoStart = true,
}
local OBJECTIVE_FIELDS = { type = true, target = true, count = true }
local REWARD_FIELDS = { item = true, count = true }

export type QuestObjective = { type: string, target: string, count: number }
export type QuestReward = { item: string, count: number }
export type QuestDef = {
	id: string,
	name: string,
	description: string?,
	objectives: { QuestObjective },
	rewards: { QuestReward },
	autoStart: boolean,
	turnIn: boolean,
}

local function isList(value: any): boolean
	if type(value) ~= "table" then
		return false
	end
	local n = 0
	for _ in pairs(value) do
		n += 1
	end
	return n == #value
end

local function unknownField(def: { [any]: any }, allowed: { [string]: boolean }): string?
	for field in pairs(def) do
		if type(field) ~= "string" or not allowed[field] then
			return tostring(field)
		end
	end
	return nil
end

local function objectivesProblem(objectives: any, vocab: { [string]: boolean }): string?
	if not isList(objectives) or #objectives == 0 then
		return "invalid-objectives"
	end
	if #objectives > Adapter.QUEST_MAX_OBJECTIVES then
		return "too-many-objectives"
	end
	local seen: { [string]: boolean } = {}
	for _, obj in ipairs(objectives) do
		if type(obj) ~= "table" then
			return "objective-not-a-table"
		end
		local field = unknownField(obj, OBJECTIVE_FIELDS)
		if field then
			return "unknown-objective-field " .. field
		end
		if type(obj.type) ~= "string" or not Adapter.QUEST_OBJECTIVE_TYPES[obj.type] then
			return "invalid-objective-type"
		end
		if type(obj.target) ~= "string" or obj.target == "" then
			return "empty-objective-target"
		end
		local counter = obj.type .. "s_" .. obj.target
		if not vocab[counter] then
			return "unknown-objective-target " .. counter
		end
		if seen[counter] then
			return "duplicate-objective"
		end
		seen[counter] = true
		if not isInteger(obj.count) or obj.count < 1 or obj.count > Adapter.QUEST_OBJECTIVE_MAX_COUNT then
			return "invalid-objective-count"
		end
	end
	return nil
end

local function rewardsProblem(rewards: any, items: { [any]: EldoriaDef }): string?
	if rewards == nil then
		return nil
	end
	if not isList(rewards) then
		return "invalid-rewards"
	end
	if #rewards > Adapter.QUEST_MAX_REWARDS then
		return "too-many-rewards"
	end
	local seen: { [string]: boolean } = {}
	for _, reward in ipairs(rewards) do
		if type(reward) ~= "table" then
			return "reward-not-a-table"
		end
		local field = unknownField(reward, REWARD_FIELDS)
		if field then
			return "unknown-reward-field " .. field
		end
		if not Adapter.isValidId(reward.item) or items[reward.item] == nil then
			return "unknown-reward-item " .. tostring(reward.item)
		end
		if seen[reward.item] then
			return "duplicate-reward-item"
		end
		seen[reward.item] = true
		if
			not isInteger(reward.count)
			or reward.count < 1
			or reward.count > Adapter.QUEST_REWARD_MAX_COUNT
		then
			return "invalid-reward-count"
		end
	end
	return nil
end

local function questProblem(
	def: any,
	vocab: { [string]: boolean },
	items: { [any]: EldoriaDef },
	seen: { [string]: boolean }
): string?
	if type(def) ~= "table" then
		return "def-not-a-table"
	end
	local field = unknownField(def, QUEST_FIELDS)
	if field then
		return "unknown-field " .. field
	end
	local id = def.id
	if
		type(id) ~= "string"
		or #id > Adapter.QUEST_ID_MAX_LENGTH
		or string.match(id, Adapter.QUEST_ID_PATTERN) == nil
	then
		return "invalid-id"
	end
	if seen[id] then
		return "duplicate-id"
	end
	if type(def.name) ~= "string" or def.name == "" then
		return "invalid-name"
	end
	if def.description ~= nil and (type(def.description) ~= "string" or def.description == "") then
		return "invalid-description"
	end
	if def.requires ~= nil then
		return "requires-not-supported"
	end
	if def.turnIn ~= nil and def.turnIn ~= false then
		return "turn-in-not-supported"
	end
	if def.autoStart ~= nil and def.autoStart ~= true then
		return "auto-start-required"
	end
	return objectivesProblem(def.objectives, vocab) or rewardsProblem(def.rewards, items)
end

-- Eldoria quest defs (list) -> vendor Registries.Quests defs (input order, fresh copies, EMPTY
-- rewards, autoStart = true, turnIn = false, never `requires`), rejected entries
-- { reason, itemId = quest id } and the validated Eldoria rewards by quest id (fresh copies).
-- `items` is ItemData.Items, `recipes` ItemData.Recipes, `templates` Adapter.ENEMY_TEMPLATES (the
-- objective vocabulary is counterVocabulary of the three). STRICT: unknown fields (also inside
-- objectives and rewards), invalid or duplicate ids, empty names, requires, turnIn = true,
-- autoStart = false, empty / unknown / duplicate objective targets, objective counts outside
-- 1..QUEST_OBJECTIVE_MAX_COUNT, unregistered or duplicate reward items and reward counts outside
-- 1..QUEST_REWARD_MAX_COUNT reject the def. A duplicate rejects the later def. Pure.
function Adapter.toQuestDefs(
	defs: any,
	items: { [any]: EldoriaDef },
	recipes: { [any]: any },
	templates: { string }
): ({ QuestDef }, { Quarantined }, { [string]: { QuestReward } })
	local out: { QuestDef } = {}
	local rejected: { Quarantined } = {}
	local rewardsById: { [string]: { QuestReward } } = {}
	if type(defs) ~= "table" then
		return out, { { reason = "defs-not-a-list" } }, rewardsById
	end
	if not isList(defs) then
		table.insert(rejected, { reason = "defs-not-a-list" })
	end
	local vocab = Adapter.counterVocabulary(items, recipes, templates)
	local seen: { [string]: boolean } = {}
	for _, def in ipairs(defs) do
		local reason = questProblem(def, vocab, items, seen)
		local id = if type(def) == "table" and type(def.id) == "string" then def.id else nil
		if reason ~= nil then
			table.insert(rejected, { reason = reason, itemId = id })
		else
			seen[def.id] = true
			local objectives: { QuestObjective } = {}
			for _, obj in ipairs(def.objectives) do
				table.insert(objectives, { type = obj.type, target = obj.target, count = obj.count })
			end
			local rewards: { QuestReward } = {}
			for _, reward in ipairs(def.rewards or {}) do
				table.insert(rewards, { item = reward.item, count = reward.count })
			end
			rewardsById[def.id] = rewards
			table.insert(out, {
				id = def.id,
				name = def.name,
				description = def.description,
				objectives = objectives,
				rewards = {},
				autoStart = true,
				turnIn = false,
			})
		end
	end
	return out, rejected, rewardsById
end

export type QuestRewardGuard = {
	claim: (key: any, questId: string) -> boolean,
	isClaimed: (key: any, questId: string) -> boolean,
}

-- Once-guard for quest rewards: claim(key, questId) returns true exactly once per pair. The port
-- keys it by Player.UserId and never clears it, so a double quest:completed hook or a rejoin on
-- the SAME server cannot pay twice. A rejoin on another server re-pays (quest state is
-- session-only and saves are off until #12).
function Adapter.newQuestRewardGuard(): QuestRewardGuard
	local claimed: { [any]: { [string]: boolean } } = {}
	local guard = {} :: QuestRewardGuard
	function guard.claim(key: any, questId: string): boolean
		local set = claimed[key]
		if set == nil then
			set = {}
			claimed[key] = set
		end
		if set[questId] then
			return false
		end
		set[questId] = true
		return true
	end
	function guard.isClaimed(key: any, questId: string): boolean
		local set = claimed[key]
		return set ~= nil and set[questId] == true
	end
	return guard
end

export type QuestPayout = {
	-- "paid" (everything granted), "partial" (something did not land), "duplicate" (already
	-- claimed, nothing granted) or "unknown-quest" (no validated rewards, nothing claimed).
	status: string,
	granted: { QuestReward },
	missing: { QuestReward },
}

-- Pays one quest completion. The guard is claimed BEFORE anything is granted, so whatever happens
-- while granting (partial placement, an error in `add`) the reward is never paid a second time.
-- `add(itemId, count)` returns the amount actually granted (the Port maps its all-or-nothing Port.add
-- to count or 0; a refused entry lands in `missing`, it is kept nowhere); a non-number, NaN or
-- out-of-range result is clamped to 0..count and an error counts as 0. Nothing is re-granted:
-- what did not land is reported in `missing`. `rewardsById` is not mutated. Pure.
function Adapter.payQuestReward(
	guard: QuestRewardGuard,
	key: any,
	questId: any,
	rewardsById: { [string]: { QuestReward } },
	add: (itemId: string, count: number) -> any
): QuestPayout
	local payout: QuestPayout = { status = "unknown-quest", granted = {}, missing = {} }
	local rewards = if type(questId) == "string" then rewardsById[questId] else nil
	if rewards == nil then
		return payout
	end
	if not guard.claim(key, questId) then
		payout.status = "duplicate"
		return payout
	end
	for _, reward in ipairs(rewards) do
		local ok, result = pcall(add, reward.item, reward.count)
		local granted = if ok and type(result) == "number" and result == result then result else 0
		granted = math.clamp(math.floor(granted), 0, reward.count)
		if granted > 0 then
			table.insert(payout.granted, { item = reward.item, count = granted })
		end
		if granted < reward.count then
			table.insert(payout.missing, { item = reward.item, count = reward.count - granted })
		end
	end
	payout.status = if #payout.missing == 0 then "paid" else "partial"
	return payout
end

-- ========================= Layer 5A: survival stats =========================
-- Owner decision (2026-12-20, "start gently"): hunger and thirst drop slowly and NEVER kill; they
-- only slow health regeneration. Only these two stats exist: the vendor roster with seven stats
-- (vendor stats roster module) is never loaded. Eldoria semantics are resource-style: 100 = fed /
-- hydrated, the value falls toward 0 (vendor default Hunger/Thirst rise toward 100 instead).
-- The vendor stat system clamps every value to 0..max, so a stat floors at 0.

Adapter.SURVIVAL_MAX = 100
-- Minutes from full (100) to empty (0) at the base drain; at least SURVIVAL_MIN_MINUTES.
Adapter.SURVIVAL_STATS = {
	{ name = "Hunger", minutesToEmpty = 60, warnAt = 25 },
	{ name = "Thirst", minutesToEmpty = 45, warnAt = 25 },
}
Adapter.SURVIVAL_STAT_NAMES = { Hunger = true, Thirst = true }
Adapter.SURVIVAL_MIN_MINUTES = 15
Adapter.SURVIVAL_MAX_MINUTES = 24 * 60
local SURVIVAL_FIELDS = { name = true, minutesToEmpty = true, warnAt = true }

export type SurvivalStatDef = {
	name: string,
	attribute: string,
	start: number,
	max: number,
	ratePerSecond: number,
	dangerHigh: boolean,
	invert: boolean,
	warnAt: number,
	display: boolean,
	icon: string,
	valueFormat: string,
}

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function survivalProblem(def: any, seen: { [string]: boolean }): string?
	if type(def) ~= "table" then
		return "not-a-table"
	end
	local field = unknownField(def, SURVIVAL_FIELDS)
	if field ~= nil then
		return "unknown-field:" .. field
	end
	if type(def.name) ~= "string" or not Adapter.SURVIVAL_STAT_NAMES[def.name] then
		return "unknown-stat"
	end
	if seen[def.name] then
		return "duplicate-stat"
	end
	local minutes = def.minutesToEmpty
	if
		not isFiniteNumber(minutes)
		or minutes < Adapter.SURVIVAL_MIN_MINUTES
		or minutes > Adapter.SURVIVAL_MAX_MINUTES
	then
		return "invalid-minutes"
	end
	if not isFiniteNumber(def.warnAt) or def.warnAt < 0 or def.warnAt > 100 then
		return "invalid-warnAt"
	end
	return nil
end

-- Strict Eldoria stat defs -> vendor Stats registry defs plus the matching "SurvivalStats" Config
-- override. Every def starts full (start = max = SURVIVAL_MAX) and drains with a NEGATIVE
-- ratePerSecond = -max / (minutesToEmpty * 60). Rejects: a non-list, unknown fields, any stat
-- other than Hunger/Thirst, duplicates, drains faster than SURVIVAL_MIN_MINUTES or slower than
-- SURVIVAL_MAX_MINUTES, warnAt outside 0..100, and a set that is not exactly Hunger + Thirst.
-- Any rejection must fail the boot. Pure; the input is not mutated.
function Adapter.toSurvivalStatDefs(defs: any): ({ SurvivalStatDef }, { [string]: any }, { Quarantined })
	local out: { SurvivalStatDef } = {}
	local section: { [string]: any } = {}
	local rejected: { Quarantined } = {}
	if type(defs) ~= "table" or not isList(defs) then
		return out, section, { { reason = "defs-not-a-list" } }
	end
	local seen: { [string]: boolean } = {}
	for _, def in ipairs(defs) do
		local reason = survivalProblem(def, seen)
		local name = if type(def) == "table" and type(def.name) == "string" then def.name else nil
		if reason ~= nil then
			table.insert(rejected, { reason = reason, itemId = name })
		else
			seen[def.name] = true
			local rate = -Adapter.SURVIVAL_MAX / (def.minutesToEmpty * 60)
			table.insert(out, {
				name = def.name,
				attribute = def.name,
				start = Adapter.SURVIVAL_MAX,
				max = Adapter.SURVIVAL_MAX,
				ratePerSecond = rate,
				dangerHigh = false,
				invert = false,
				warnAt = def.warnAt,
				display = false,
				icon = "",
				valueFormat = "percent",
			})
			section[def.name] =
				{ start = Adapter.SURVIVAL_MAX, max = Adapter.SURVIVAL_MAX, ratePerSecond = rate }
		end
	end
	for name in pairs(Adapter.SURVIVAL_STAT_NAMES) do
		if #rejected == 0 and not seen[name] then
			table.insert(rejected, { reason = "missing-stat", itemId = name })
		end
	end
	return out, section, rejected
end

-- Regeneration (Eldoria-owned; the vendor has no health regen). The Roblox default character
-- Health script heals 1% of MaxHealth per second; Eldoria replaces it with
-- REGEN_BASE_PER_SECOND * MaxHealth * regenFactor(hunger, thirst), so regen is never faster
-- than the default and never stops.
Adapter.REGEN_BASE_PER_SECOND = 0.01
-- Factor when both needs are empty. regenFactor is always within [REGEN_MIN_FACTOR, 1].
Adapter.REGEN_MIN_FACTOR = 0.25
-- At or above this value a need counts as fully satisfied (gentle start).
Adapter.REGEN_COMFORT = 50
-- Longest step regenStep accepts (a server hitch must not heal in one jump).
Adapter.REGEN_MAX_STEP = 5

local function needShare(value: any): number
	-- A missing or invalid attribute counts as satisfied: never punish before the stats exist.
	if not isFiniteNumber(value) then
		return 1
	end
	return math.clamp(value / Adapter.REGEN_COMFORT, 0, 1)
end

-- Regeneration factor in [REGEN_MIN_FACTOR, 1]: 1.0 while both needs are >= REGEN_COMFORT,
-- falling linearly with the mean shortfall to REGEN_MIN_FACTOR when both are 0. Never 0, never
-- negative, so hunger and thirst can never stop healing or cause damage. Pure.
function Adapter.regenFactor(hunger: any, thirst: any): number
	local share = (needShare(hunger) + needShare(thirst)) / 2
	return Adapter.REGEN_MIN_FACTOR + (1 - Adapter.REGEN_MIN_FACTOR) * share
end

-- New health after `dt` seconds of regeneration. Returns `health` unchanged when the humanoid is
-- dead (health <= 0), already at or above maxHealth, or any input is invalid. Never exceeds
-- maxHealth and never lowers health. Pure (the caller writes Humanoid.Health, never MaxHealth).
function Adapter.regenStep(health: any, maxHealth: any, dt: any, factor: any): any
	if not (isFiniteNumber(health) and isFiniteNumber(maxHealth) and isFiniteNumber(dt)) then
		return health
	end
	if health <= 0 or maxHealth <= 0 or health >= maxHealth or dt <= 0 then
		return health
	end
	local f = if isFiniteNumber(factor)
		then math.clamp(factor, Adapter.REGEN_MIN_FACTOR, 1)
		else Adapter.REGEN_MIN_FACTOR
	local step = math.min(dt, Adapter.REGEN_MAX_STEP)
	return math.min(maxHealth, health + maxHealth * Adapter.REGEN_BASE_PER_SECOND * f * step)
end

-- HUD fill fraction in 0..1 for an attribute value, or nil when the value is missing/invalid.
function Adapter.survivalFraction(value: any): number?
	if not isFiniteNumber(value) then
		return nil
	end
	return math.clamp(value / Adapter.SURVIVAL_MAX, 0, 1)
end

-- ========================= Layer 5B: food and water =========================
-- Placeholder Consumables restore Hunger/Thirst (src/shared/Eldoria/SurvivalDefs.luau). Still
-- non-lethal: restoring only brings regeneration back to full speed.

-- SurvivalDefs field -> survival stat name (every value is in SURVIVAL_STAT_NAMES).
Adapter.SURVIVAL_ITEM_FIELDS = { hunger = "Hunger", thirst = "Thirst" }
Adapter.SURVIVAL_ITEM_MAX_AMOUNT = 100

export type SurvivalItemDef = { hunger: number, thirst: number }

local function survivalItemProblem(itemId: any, def: any, items: { [any]: EldoriaDef }): string?
	if not Adapter.isValidId(itemId) then
		return "invalid-id"
	end
	local item = items[itemId]
	if type(item) ~= "table" then
		return "unknown-item"
	end
	if item.Type ~= "Consumable" then
		return "not-a-consumable"
	end
	if type(def) ~= "table" then
		return "not-a-table"
	end
	local allowed: { [string]: boolean } = {}
	for field in pairs(Adapter.SURVIVAL_ITEM_FIELDS) do
		allowed[field] = true
	end
	local field = unknownField(def, allowed)
	if field ~= nil then
		return "unknown-field:" .. field
	end
	local positive = false
	for name in pairs(Adapter.SURVIVAL_ITEM_FIELDS) do
		local amount = def[name]
		if amount ~= nil then
			if not isFiniteNumber(amount) or amount < 0 or amount > Adapter.SURVIVAL_ITEM_MAX_AMOUNT then
				return "invalid-amount:" .. name
			end
			if amount > 0 then
				positive = true
			end
		end
	end
	if not positive then
		return "no-effect"
	end
	return nil
end

-- Strict SurvivalDefs (itemId -> { hunger = n?, thirst = n? }) -> fresh validated copies with both
-- fields filled (omitted = 0). Rejects: a non-table, a list or an empty table, ids that are invalid,
-- unknown or not ItemData Consumables, ids that collide case-insensitively (duplicates), unknown
-- fields, amounts that are not finite numbers within 0..SURVIVAL_ITEM_MAX_AMOUNT, and defs without
-- any amount > 0. Any rejection must fail the boot. Pure; the input is not mutated.
function Adapter.toSurvivalItemDefs(
	defs: any,
	items: { [any]: EldoriaDef }
): ({ [string]: SurvivalItemDef }, { Quarantined })
	local out: { [string]: SurvivalItemDef } = {}
	local rejected: { Quarantined } = {}
	if type(defs) ~= "table" or next(defs) == nil or #defs > 0 then
		return out, { { reason = "defs-not-a-map" } }
	end
	local seen: { [string]: string } = {}
	for itemId, def in pairs(defs) do
		local reason = survivalItemProblem(itemId, def, items)
		if reason == nil then
			local folded = string.lower(itemId)
			if seen[folded] ~= nil then
				reason = "duplicate-item"
			else
				seen[folded] = itemId
			end
		end
		if reason ~= nil then
			table.insert(rejected, { reason = reason, itemId = tostring(itemId) })
		else
			out[itemId] = { hunger = def.hunger or 0, thirst = def.thirst or 0 }
		end
	end
	table.sort(rejected, function(a, b)
		return tostring(a.itemId) < tostring(b.itemId)
	end)
	return out, rejected
end

-- Positive, finite stat deltas for Port.restoreSurvival, as a list of { name, delta } sorted by
-- stat name. Zero, negative, NaN, infinite and non-number deltas are skipped. Pure.
function Adapter.survivalDeltas(hunger: any, thirst: any): { { name: string, delta: number } }
	local out: { { name: string, delta: number } } = {}
	for _, entry in ipairs({ { name = "Hunger", delta = hunger }, { name = "Thirst", delta = thirst } }) do
		local delta = entry.delta
		if Adapter.SURVIVAL_STAT_NAMES[entry.name] and isFiniteNumber(delta) and delta > 0 then
			table.insert(out, { name = entry.name, delta = delta })
		end
	end
	return out
end

-- Whole missing points of a survival stat as the HUD shows them (EldoriaSurvival.client.luau
-- rounds the percentage with math.floor(fraction * 100 + 0.5)). A missing, NaN or non-number
-- value counts as full (0 missing). Pure.
function Adapter.survivalMissingPoints(value: any): number
	local fraction = Adapter.survivalFraction(value)
	if fraction == nil then
		return 0
	end
	return 100 - math.floor(fraction * 100 + 0.5)
end

-- Would using this item do anything? The client fires UseItemRequest on every inventory slot
-- click (also to inspect) and the stats drain at 10 Hz, so "value < max" alone would consume food
-- a moment after spawning. Rules:
--   * not a Consumable: false;
--   * a pure healing Consumable (survivalDef == nil): true (existing behaviour, unchanged);
--   * a survival item: true only if a stat it restores (amount > 0) misses at least ONE WHOLE
--     point after the HUD rounding (survivalMissingPoints >= 1), or if its HealAmount is above 1
--     and at least one whole health point is missing. HealAmount = 1 never counts.
-- stats is { [statName] = attribute value }. Pure.
function Adapter.wouldHaveEffect(
	item: any,
	survivalDef: any,
	stats: any,
	health: any,
	maxHealth: any
): boolean
	if type(item) ~= "table" or item.Type ~= "Consumable" then
		return false
	end
	if survivalDef == nil then
		return true
	end
	if type(survivalDef) ~= "table" then
		return false
	end
	local values = if type(stats) == "table" then stats else {}
	for field, statName in pairs(Adapter.SURVIVAL_ITEM_FIELDS) do
		local amount = survivalDef[field]
		if isFiniteNumber(amount) and amount > 0 and Adapter.survivalMissingPoints(values[statName]) >= 1 then
			return true
		end
	end
	local heal = item.HealAmount
	if
		isFiniteNumber(heal)
		and heal > 1
		and isFiniteNumber(health)
		and isFiniteNumber(maxHealth)
		and health > 0
		and maxHealth - health >= 1
	then
		return true
	end
	return false
end

-- ========================= Layer 6: movement (sprint + Energy) =========================
-- Owner decision (2026-12-20): vendor Movement is booted with one recorded vendor change
-- (docs/evaluation/SURVIVORCORE-MIGRATION-PLAN.md, Layer 6): its desiredWalkSpeed multiplies the vendor base speed by the
-- Humanoid attribute SPEED_FACTOR_ATTRIBUTE, which only the port writes (speedFactor of the race
-- WalkSpeedMult); spawn write, tracking and tick guard all use that scaled value. Vendor Movement reads the stat "Energy" every tick (0 when unregistered forces
-- ExhaustedSpeed and JumpPower 0), so Energy is registered at Port.startSurvival under its own
-- allowlist MOVEMENT_STAT_NAMES (never restored by food, never lethal: it only gates sprinting).

-- Humanoid attribute read by the patched vendor line (systems/Movement.luau setWalkSpeed).
Adapter.SPEED_FACTOR_ATTRIBUTE = "EldoriaSpeedMult"
-- Race system base walk speed (EldoriaRaceSystem applyRace: 16 * WalkSpeedMult).
Adapter.BASE_WALK_SPEED = 16
-- Sane range for the per-player speed factor (every RaceData WalkSpeedMult lies inside).
Adapter.SPEED_FACTOR_MIN = 0.5
Adapter.SPEED_FACTOR_MAX = 1.5
-- Humanoid attribute read by the vendor Movement desiredJumpPower helper (race locomotion PR1).
Adapter.JUMP_FACTOR_ATTRIBUTE = "EldoriaJumpMult"
-- Sane range for the per-player jump factor (base JumpPower 50 * 1.2 = 60 = the JumpPower bound).
Adapter.JUMP_FACTOR_MIN = 0.5
Adapter.JUMP_FACTOR_MAX = 1.2
-- The only vendor Movement remotes that stay: boolean sprint intent and the boolean ABSOLUTE sneak
-- stance (Movement 2a, StanceIntent: true = sneaking), plus the payload-free dodge intent (Movement
-- 2b, DodgeIntent). All three are created by vendor Movement.start.
Adapter.MOVEMENT_REMOTES = { "SprintIntent", "StanceIntent", "DodgeIntent", "BlockIntent" }
Adapter.ENERGY_MAX = 100
-- Energy: full at spawn (vendor resetPlayer), no passive drift (ratePerSecond 0). Sprinting drains
-- it and the vendor Movement regen refills it; it has no other effect.
Adapter.MOVEMENT_STATS = {
	{ name = "Energy", max = 100, start = 100, ratePerSecond = 0 },
}
Adapter.MOVEMENT_STAT_NAMES = { Energy = true }

-- Config.override("Movement", MOVEMENT_CONFIG). Conservative choices that keep Eldoria's current
-- feel (the owner may tune them; validateMovementConfig bounds every value):
--   WalkSpeed 16        = the race system base (16 * WalkSpeedMult); the factor is applied by the patch.
--   SprintSpeed 24      = 1.5x walk (vendor default).
--   ExhaustedSpeed 16   = walk speed: running out of Energy only stops sprinting, never slows
--                         walking (vendor default 6 would crawl until the player stands still).
--   JumpPower 50        = the Roblox default (vendor default 80 would jump much higher). The vendor
--                         forces UseJumpPower = true; 50 is close to the default JumpHeight 7.2.
--   JumpCost 0, MinToJump 0 = jumping is free and never disabled (vendor 10/10 would gate jumps).
--   SprintDrainPerSecond 16, RegenPerSecond 14, RegenDelaySeconds 0.75 = vendor values
--                         (about 6 s of sprint from full).
--   WalkRegenPerSecond 6 = Eldoria addition: Energy regenerates at 6/s while walking (not sprinting,
--                         not blocking, not swimming) and at 14/s while standing still, both after the
--                         regen delay. Runtime behaviour is UNVERIFIED in Studio.
--   Max 100             = ENERGY_MAX (the registered Energy max).
Adapter.MOVEMENT_CONFIG = {
	Energy = {
		Max = 100,
		SprintDrainPerSecond = 16,
		JumpCost = 0,
		RegenPerSecond = 14,
		WalkRegenPerSecond = 6,
		RegenDelaySeconds = 0.75,
		MinToJump = 0,
	},
	Movement = {
		WalkSpeed = 16,
		SprintSpeed = 24,
		ExhaustedSpeed = 16,
		JumpPower = 50,
	},
}

-- Per-player speed factor: a finite number clamped to SPEED_FACTOR_MIN..SPEED_FACTOR_MAX, 1 for
-- anything else (nil, NaN, +-inf, non-numbers). Pure.
function Adapter.speedFactor(mult: any): number
	if not isFiniteNumber(mult) then
		return 1
	end
	return math.clamp(mult, Adapter.SPEED_FACTOR_MIN, Adapter.SPEED_FACTOR_MAX)
end

-- WalkSpeed the vendor Movement should hold: base * speedFactor(mult). Pure; mirrors the vendor
-- desiredWalkSpeed (which reads the attribute unclamped, the port only ever writes clamped values).
function Adapter.desiredWalkSpeed(base: number, mult: any): number
	return base * Adapter.speedFactor(mult)
end

-- Speed factor of a RaceData entry (its WalkSpeedMult), 1 when there is no race. Pure.
function Adapter.raceSpeedFactor(race: any): number
	if type(race) ~= "table" then
		return 1
	end
	return Adapter.speedFactor(race.WalkSpeedMult)
end

-- Per-player jump factor: finite number > 0 clamped to JUMP_FACTOR_MIN..JUMP_FACTOR_MAX, 1 for anything
-- else (nil, NaN, +-inf, non-numbers, <= 0). Pure; mirrors the vendor desiredJumpPower helper.
function Adapter.jumpFactor(mult: any): number
	if not isFiniteNumber(mult) or mult <= 0 then
		return 1
	end
	return math.clamp(mult, Adapter.JUMP_FACTOR_MIN, Adapter.JUMP_FACTOR_MAX)
end

-- JumpPower the vendor Movement should hold while jumping is enabled: base * jumpFactor(mult). Pure.
function Adapter.desiredJumpPower(base: number, mult: any): number
	return base * Adapter.jumpFactor(mult)
end

-- Jump factor of a RaceData entry (its JumpMult), 1 when there is no race. Pure.
function Adapter.raceJumpFactor(race: any): number
	if type(race) ~= "table" then
		return 1
	end
	return Adapter.jumpFactor(race.JumpMult)
end

local MOVEMENT_STAT_FIELDS = { name = true, max = true, start = true, ratePerSecond = true }

local function movementStatProblem(def: any, seen: { [string]: boolean }): string?
	if type(def) ~= "table" then
		return "not-a-table"
	end
	local field = unknownField(def, MOVEMENT_STAT_FIELDS)
	if field ~= nil then
		return "unknown-field:" .. field
	end
	if type(def.name) ~= "string" or not Adapter.MOVEMENT_STAT_NAMES[def.name] then
		return "unknown-stat"
	end
	if Adapter.SURVIVAL_STAT_NAMES[def.name] then
		return "survival-stat"
	end
	if seen[def.name] then
		return "duplicate-stat"
	end
	if def.max ~= Adapter.ENERGY_MAX then
		return "invalid-max"
	end
	if not isFiniteNumber(def.start) or def.start <= 0 or def.start > def.max then
		return "invalid-start"
	end
	-- Never a passive drain: Energy falls only while sprinting.
	if not isFiniteNumber(def.ratePerSecond) or def.ratePerSecond < 0 or def.ratePerSecond > def.max then
		return "invalid-rate"
	end
	return nil
end

-- Strict MOVEMENT_STATS -> vendor Stats registry defs (same shape as toSurvivalStatDefs). Rejects:
-- a non-list, unknown fields, any stat outside MOVEMENT_STAT_NAMES or inside SURVIVAL_STAT_NAMES,
-- duplicates, max ~= ENERGY_MAX, start outside (0, max], a negative or non-finite rate, and a set
-- that is not exactly MOVEMENT_STAT_NAMES. Any rejection must fail the boot. Pure.
function Adapter.toMovementStatDefs(defs: any): ({ SurvivalStatDef }, { Quarantined })
	local out: { SurvivalStatDef } = {}
	local rejected: { Quarantined } = {}
	if type(defs) ~= "table" or not isList(defs) then
		return out, { { reason = "defs-not-a-list" } }
	end
	local seen: { [string]: boolean } = {}
	for _, def in ipairs(defs) do
		local reason = movementStatProblem(def, seen)
		local name = if type(def) == "table" and type(def.name) == "string" then def.name else nil
		if reason ~= nil then
			table.insert(rejected, { reason = reason, itemId = name })
		else
			seen[def.name] = true
			table.insert(out, {
				name = def.name,
				attribute = def.name,
				start = def.start,
				max = def.max,
				ratePerSecond = def.ratePerSecond,
				dangerHigh = false,
				invert = false,
				warnAt = 0,
				display = false,
				icon = "",
				valueFormat = "percent",
			})
		end
	end
	for name in pairs(Adapter.MOVEMENT_STAT_NAMES) do
		if #rejected == 0 and not seen[name] then
			table.insert(rejected, { reason = "missing-stat", itemId = name })
		end
	end
	return out, rejected
end

local MOVEMENT_CONFIG_BOUNDS: { [string]: { [string]: { number } } } = {
	Energy = {
		Max = { Adapter.ENERGY_MAX, Adapter.ENERGY_MAX },
		SprintDrainPerSecond = { 1, 100 },
		JumpCost = { 0, 10 },
		RegenPerSecond = { 1, 100 },
		WalkRegenPerSecond = { 0, 100 },
		RegenDelaySeconds = { 0, 10 },
		MinToJump = { 0, 10 },
	},
	Movement = {
		WalkSpeed = { Adapter.BASE_WALK_SPEED, Adapter.BASE_WALK_SPEED },
		SprintSpeed = { Adapter.BASE_WALK_SPEED, 2 * Adapter.BASE_WALK_SPEED },
		ExhaustedSpeed = { 8, Adapter.BASE_WALK_SPEED },
		JumpPower = { 0, 60 },
	},
}

-- Strict validation of an Eldoria "Movement" Config override. Returns a sorted list of problems
-- (empty = valid): unknown or missing sections/fields, non-finite numbers, values outside
-- MOVEMENT_CONFIG_BOUNDS (WalkSpeed must equal BASE_WALK_SPEED, Max must equal ENERGY_MAX), and
-- MinToJump < JumpCost (a jump could then empty Energy below the gate). Pure.
function Adapter.validateMovementConfig(config: any): { string }
	local problems: { string } = {}
	if type(config) ~= "table" then
		return { "not-a-table" }
	end
	for section in pairs(config) do
		if type(section) ~= "string" or MOVEMENT_CONFIG_BOUNDS[section] == nil then
			table.insert(problems, "unknown-section:" .. tostring(section))
		end
	end
	for section, bounds in pairs(MOVEMENT_CONFIG_BOUNDS) do
		local values = config[section]
		if type(values) ~= "table" then
			table.insert(problems, "missing-section:" .. section)
		else
			for field in pairs(values) do
				if type(field) ~= "string" or bounds[field] == nil then
					table.insert(problems, "unknown-field:" .. section .. "." .. tostring(field))
				end
			end
			for field, range in pairs(bounds) do
				local value = values[field]
				if not isFiniteNumber(value) then
					table.insert(problems, "invalid:" .. section .. "." .. field)
				elseif value < range[1] or value > range[2] then
					table.insert(problems, "out-of-range:" .. section .. "." .. field)
				end
			end
		end
	end
	if #problems == 0 and config.Energy.MinToJump < config.Energy.JumpCost then
		table.insert(problems, "jump-gate-below-cost")
	end
	table.sort(problems)
	return problems
end

return Adapter
