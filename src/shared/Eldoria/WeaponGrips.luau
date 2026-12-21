--!strict
-- Held-weapon grip for the PROTOTYPE melee tools built in EldoriaServer.makeToolInstance (no Roblox
-- services, no CFrame, numbers only). Client presentation of the hold; no gameplay rule depends on it.
--
-- The server composes Tool.Grip = CFrame.new(gripPosX, gripPosY, gripPosZ) * CFrame.Angles(rad(gripPitchDeg), 0, 0).
-- Measured rule (Studio scratch, R15): Handle = RightHand * Rx(-90) * Grip^-1, so the blade tilts
-- gripPitchDeg + 90 degrees from the hand's vertical: -50 -> ~40 deg forward, -70 -> ~20 deg forward.
-- gripPosZ > 0 moves the handle forward in the hand (used for the old 1x1x4 StoneAxe, whose butt clipped
-- belly/thigh at grip centre; the thinner prototype axe no longer needs it, see byType.axe).
-- Approved templates (VisualAssets.GetWeapon) keep their authored Grip and never read this module.
-- MeleePoseData's RightHand keys are compensated for these pitches (see docs/MELEE-ANIMATION.md).

export type Grip = { gripPitchDeg: number, gripPosX: number, gripPosY: number, gripPosZ: number }

local WeaponGrips = {}

-- Unknown weaponType: the grip used before this module existed (-50 deg, no offset), unchanged.
WeaponGrips.LEGACY = { gripPitchDeg = -50, gripPosX = 0, gripPosY = 0, gripPosZ = 0 } :: Grip

-- Keyed by ItemData.weaponType.
WeaponGrips.byType = {
	sword = { gripPitchDeg = -70, gripPosX = 0, gripPosY = 0, gripPosZ = 0 },
	-- gripPosZ was 1.0 for the old 1x1x4 axe (butt clipped the thigh). Re-derived for the 0.35x0.35x2.8 handle
	-- (offline FK, Studio verification pending): the butt (1.4 - gripPosZ behind the right hand) must cover the
	-- left hand (1.06-1.10 behind it at axe_1 contact/overshoot) plus ~0.3 for the fist, so gripPosZ <= ~0. With 0 the
	-- thin handle clears torso and thigh and the hand-to-tip reach is 2.4 studs instead of 5.
	axe = { gripPitchDeg = -70, gripPosX = 0, gripPosY = 0, gripPosZ = 0 },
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

return WeaponGrips
