--!strict
-- Held-weapon grip for the PROTOTYPE tools built in EldoriaServer.makeToolInstance (no Roblox
-- services, no CFrame, numbers only). Client presentation of the hold; no gameplay rule depends on it.
--
-- The server composes Tool.Grip = CFrame.new(gripPosX, gripPosY, gripPosZ) * CFrame.Angles(0, 0, rad(gripRollDeg or 0))
-- * CFrame.Angles(rad(gripPitchDeg), 0, 0). The roll stands BEFORE the pitch: it turns the weapon about its long axis and
-- keeps the blade direction. Roll exists only in per-item overrides (byItem), never in byType or LEGACY.
-- Measured rule (Studio scratch, R15): Handle = RightHand * Rx(-90) * Grip^-1, so the blade tilts
-- gripPitchDeg + 90 degrees from the hand's vertical: -50 -> ~40 deg forward, -70 -> ~20 deg forward.
-- gripPosZ > 0 moves the handle forward in the hand: the hand grips Handle-local z = gripPosZ (behind the centre),
-- so less handle sticks out behind the fist (prototype axe, see byType.axe).
-- Approved templates (VisualAssets.GetWeapon) keep their authored Grip, with one exception (uprightTemplateTurn below):
-- the OldSword and IronSword templates whose authored Grip rotation is Rx(+90). Their blade is taken to lie along
-- Handle +Y and the width along Handle X. These mesh axes are inferred from the Grip and size, NOT verified in Studio.
-- MeleePoseData's RightHand keys are compensated for these pitches (see docs/MELEE-ANIMATION.md).

local RaceSwordPoses = require(script.Parent.RaceSwordPoses)

export type Grip = { gripPitchDeg: number, gripPosX: number, gripPosY: number, gripPosZ: number }
export type ItemGrip = {
	gripPitchDeg: number,
	gripPosX: number,
	gripPosY: number,
	gripPosZ: number,
	gripRollDeg: number?,
}

local WeaponGrips = {}

-- Unknown weaponType: the grip used before this module existed (-50 deg, no offset), unchanged.
WeaponGrips.LEGACY = { gripPitchDeg = -50, gripPosX = 0, gripPosY = 0, gripPosZ = 0 } :: Grip

-- Keyed by ItemData.weaponType.
WeaponGrips.byType = {
	sword = { gripPitchDeg = -70, gripPosX = 0, gripPosY = 0, gripPosZ = 0 },
	-- gripPosZ: 1.0 (old 1x1x4 axe) -> 0 (0.35x0.35x2.8 handle) -> 0.55 with the 1.7 handle (EldoriaServer
	-- AXE_HANDLE_SIZE). Studio at f6ef170 measured the butt 0.00-0.23 studs from torso/thigh during the swings; the
	-- butt (handle half length 0.85 - gripPosZ) now ends 0.3 behind the right hand, the head tip stays 2.4 in front.
	-- Consequence: the left hand (about 1.1 behind the right hand in Studio at f6ef170/625d086) is off the handle;
	-- owner decision: the axe is one-handed (sword balance keys for the left arm, no IK), see docs/MELEE-ANIMATION.md. Studio at 625d086 (one run, frozen frames): no penetration, head 0.73-0.78 above terrain at axe_1 contact/overshoot/settle, handle 0.44 minimum from the right thigh.
	axe = { gripPitchDeg = -70, gripPosX = 0, gripPosY = 0, gripPosZ = 0.55 },
	-- SPEAR. Prototype geometry (WeaponDefs.prototypeParts): shaft + head 4.8 studs along Handle Z (half length 2.4, tip at -Z). gripPosZ 2.0 (the module bound
	-- is 2) leaves the butt 0.4 behind the fist (2.4 - 2.0) and the fist-to-tip reach 4.4 (= sword). Pitch -20:
	-- shaft 22 deg above horizontal in the neutral hold (elevation = 2 - pitch there, tilt from vertical = 70).
	-- Offline FK only, see docs/MELEE-ANIMATION.md, Spear.
	spear = { gripPitchDeg = -20, gripPosX = 0, gripPosY = 0, gripPosZ = 2 },
	-- Warhammer: same rule and offset as the axe; offline FK with the 1.7 prototype haft keeps the butt
	-- 0.3 behind the hand and clear of the body (tests/shared/WeaponGripCases.luau). Not seen in Studio.
	hammer = { gripPitchDeg = -70, gripPosX = 0, gripPosY = 0, gripPosZ = 0.55 },
	-- Short blade: same pitch as the sword, centred; the code-mesh path ignores gripPosZ (see EldoriaServer).
	dagger = { gripPitchDeg = -70, gripPosX = 0, gripPosY = 0, gripPosZ = 0 },
	-- STAFF. Near-vertical hold: long butts (up to 2.43 studs on the archmage model) need the ground floor and the thigh
	-- clearance at once; in a sweep of -90 .. 0 only -90 .. -83 gives both. gripPosZ 1.5 is used by the prototype (half length 2) only:
	-- butt 0.5 behind the fist. Offline FK only (STAFF BLOCK in tests/shared/WeaponGripCases.luau), not seen in Studio.
	staff = { gripPitchDeg = -84, gripPosX = 0, gripPosY = 0, gripPosZ = 1.5 },

	-- Ranged (geometry: RangedWeaponParts, part rotations instead of a roll). Pitch 0: the Handle axes equal the hand
	-- turned by Rx(-90), so with the arm held forward the weapon points forward and the bow stands upright.
	-- Bow gripPosZ 0.2: the fist wraps the grip from behind and the string (z 0.45) stays 0.25 behind the hand centre,
	-- about at the wrist joint. Crossbow gripPosZ 1: butt (half length 1.4) 0.4 behind the fist, as the spear.
	-- Offline FK only, not seen in Studio.
	bow = { gripPitchDeg = 0, gripPosX = 0, gripPosY = 0, gripPosZ = 0.2 },
	crossbow = { gripPitchDeg = 0, gripPosX = 0, gripPosY = 0, gripPosZ = 1 },
} :: { [string]: Grip }

-- Copy of the grip for weaponType; any other value (nil, unknown, non-string) returns a copy of LEGACY.
function WeaponGrips.get(weaponType: any): Grip
	local source = if type(weaponType) == "string" then WeaponGrips.byType[weaponType] else nil
	local grip = source or WeaponGrips.LEGACY
	return {
		gripPitchDeg = grip.gripPitchDeg,
		gripPosX = grip.gripPosX,
		gripPosY = grip.gripPosY,
		gripPosZ = grip.gripPosZ,
	}
end

-- Per-item overrides keyed by item id: any subset of the grip fields plus gripRollDeg. The cleaver model
-- has its edge on Handle +Y (the existing axe and hatchet models are -Y, the edge that faces forward; the sword and dagger specs name no edge axis), so it is rolled half a turn. PREDICTED from
-- the model spec, not seen in Studio.
WeaponGrips.byItem = {
	AxeOrcCleaver = { gripRollDeg = 180 },
	-- Same half turn for these two. Not seen in Studio.
	HammerHumanWarhammer = { gripRollDeg = 180 },
	SpearHalberd = { gripRollDeg = 180 },
} :: { [string]: { [string]: number } }

-- NPC holds only (look): they replace the pitch, and gripPosZ when given, of the grip of an enemy's weapon. Player grips
-- never use them. Not seen in Studio.
export type NpcLook = { gripPitchDeg: number, gripPosZ: number? }
local FIGURE_SPEAR: NpcLook = { gripPitchDeg = -100, gripPosZ = 1 }
local ENEMY_SHORT: NpcLook = { gripPitchDeg = -25 }
-- Short weapons besides the daggers that point into the arm of a factory enemy.
local ENEMY_SHORT_ITEMS: { [string]: boolean } = {
	SwordGoblinRusty = true,
	SwordUndeadGrave = true,
	HammerGoblinClubhammer = true,
	HammerBanditMace = true,
	HammerUndeadGravemaul = true,
}

-- Figure enemies (attachFigureWeapon): a level spear. nil = keep the grip.
function WeaponGrips.figureLook(weaponType: any): NpcLook?
	return if weaponType == "spear" then table.clone(FIGURE_SPEAR) else nil
end

-- Factory enemies (attachEnemyWeapon): daggers and the listed short weapons. nil = keep the grip (spears do).
function WeaponGrips.enemyLook(weaponType: any, itemId: any): NpcLook?
	local short = weaponType == "dagger" or (type(itemId) == "string" and ENEMY_SHORT_ITEMS[itemId] == true)
	return if short then table.clone(ENEMY_SHORT) else nil
end

-- Hold of a race for its one-handed swords (players only, RaceToolGrip): turnDeg on top of the item's own pitch, and
-- gripPosZ when given, also over the one of a code mesh. The Orc's sword poses (OrcSwordPoses) are made for it.
export type RaceLook = { gripPitchDeg: number, turnDeg: number, gripPosZ: number? }

-- nil = keep the grip. Ask only for one-handed swords. The data is the grip of the race's RaceSwordPoses entry.
function WeaponGrips.raceOverride(raceId: any, itemId: any): RaceLook?
	local entry = RaceSwordPoses.get(raceId)
	local grip = if entry then entry.grip else nil
	if not grip then -- no entry, or a race that keeps the shared grip (the Human)
		return nil
	end
	local pitch = grip.gripPitchDeg
	return {
		gripPitchDeg = pitch,
		turnDeg = pitch - WeaponGrips.getForItem("sword", itemId).gripPitchDeg,
		gripPosZ = if type(itemId) == "string" then grip.gripPosZByItem[itemId] else nil,
	}
end

-- Item ids whose Studio-authored template may get its Grip rotation replaced.
WeaponGrips.uprightTemplateItems = { OldSword = true, IronSword = true } :: { [string]: boolean }

-- Rx(+90), row major (R00 R01 R02 R10 ...), as CFrame:GetComponents() returns it after the position.
local UPRIGHT_ROTATION = { 1, 0, 0, 0, 0, -1, 0, 1, 0 }
local UPRIGHT_TOLERANCE = 0.02 -- per matrix component, about 1 deg

local OVERRIDE_FIELDS = { "gripPitchDeg", "gripPosX", "gripPosY", "gripPosZ", "gripRollDeg" }

-- get(weaponType) with the item's override merged over it. `overrides` replaces byItem (tests). Non-finite or
-- non-number values are ignored. gripRollDeg is nil unless an override sets it.
function WeaponGrips.getForItem(weaponType: any, itemId: any, overrides: { [string]: any }?): ItemGrip
	local grip: any = WeaponGrips.get(weaponType)
	local source: { [string]: any } = overrides or WeaponGrips.byItem
	local override = if type(itemId) == "string" then source[itemId] else nil
	if type(override) == "table" then
		for _, field in ipairs(OVERRIDE_FIELDS) do
			local value = override[field]
			if type(value) == "number" and value == value and math.abs(value) ~= math.huge then
				grip[field] = value
			end
		end
	end
	return grip
end

-- Replacement rotation for an approved template: Grip = CFrame.new(authoredPosition) * Ry(yawDeg) * Rx(pitchDeg).
-- The blade (Handle +Y) then points where the prototype's (Handle -Z) does, flats face the hand's +-X and Handle +X
-- faces forward. The yaw (roll about the blade) stands BEFORE the pitch; the other order swings the blade sideways.
-- Returns nil, meaning keep the authored Grip, for any other item or any other authored rotation (rotation = the
-- nine matrix components), so templates made with the blade along -Z (docs/MELEE-ANIMATION.md) stay untouched.
function WeaponGrips.uprightTemplateTurn(
	weaponType: any,
	itemId: any,
	rotation: { number }
): { yawDeg: number, pitchDeg: number }?
	if type(itemId) ~= "string" or not WeaponGrips.uprightTemplateItems[itemId] then
		return nil
	end
	for index, expected in ipairs(UPRIGHT_ROTATION) do
		local value = rotation[index]
		-- `not (<=)` also rejects NaN.
		if type(value) ~= "number" or not (math.abs(value - expected) <= UPRIGHT_TOLERANCE) then
			return nil
		end
	end
	return { yawDeg = -90, pitchDeg = WeaponGrips.getForItem(weaponType, itemId).gripPitchDeg + 90 }
end

return WeaponGrips
