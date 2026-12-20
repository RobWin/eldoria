--!strict
-- Melee animation configuration per weaponType and combo step (data only, no Roblox services).
-- The table is required and MUTABLE on purpose: a Studio test harness may inject animation ids at
-- runtime (tools/studio/melee-animation-harness.luau). Ids are read PER SWING by getConfig.
--
-- No authored animation exists yet: every animationId is empty, so each step plays its procedural `pose`
-- (client-side joint offsets, see MeleeSwingPose and docs/MELEE-ANIMATION.md). An authored animationId wins
-- over the pose. A step with neither keeps the default toolslash, hitDelay 0 and an immediate send.
-- hitDelay is the single authority for WHEN CombatSwing is sent; keep it at or below ~0.15 s and inside the
-- strike phase of the pose. duration is the intended length and must stay below the 0.6 s server cooldown.
-- pose keyframes: t seconds, pitch/roll/yaw (RightShoulder X/Z/Y) and waist (Waist Y) in degrees.

-- Same shape as MeleeSwingPose.Keyframe (declared here so this data module needs no require).
export type Keyframe = { t: number, pitch: number, roll: number, yaw: number, waist: number }
export type Step = {
	animationId: string,
	hitDelay: number,
	duration: number,
	pose: { Keyframe }?,
}
export type Weapon = { resetAfter: number, steps: { Step } }

local MeleeAnimations = {}

local function k(t: number, pitch: number, roll: number, yaw: number, waist: number): Keyframe
	return { t = t, pitch = pitch, roll = roll, yaw = yaw, waist = waist }
end

MeleeAnimations.weapons = {
	sword = {
		resetAfter = 1.2,
		steps = {
			{
				animationId = "",
				hitDelay = 0.12,
				duration = 0.5,
				pose = {
					k(0, 0, 0, 0, 0),
					k(0.1, 70, 0, 0, -20),
					k(0.2, -20, -25, 0, 30),
					k(0.32, -20, -25, 0, 30),
					k(0.5, 0, 0, 0, 0),
				},
			},
			{
				animationId = "",
				hitDelay = 0.1,
				duration = 0.5,
				pose = {
					k(0, 0, 0, 0, 0),
					k(0.1, 55, 30, 0, 20),
					k(0.2, -10, -40, 0, -30),
					k(0.34, -10, -40, 0, -30),
					k(0.5, 0, 0, 0, 0),
				},
			},
			{
				animationId = "",
				hitDelay = 0.15,
				duration = 0.55,
				pose = {
					k(0, 0, 0, 0, 0),
					k(0.12, 80, 0, 0, 0),
					k(0.27, -35, 0, 0, 0),
					k(0.38, -35, 0, 0, 0),
					k(0.55, 0, 0, 0, 0),
				},
			},
		},
	},
	axe = {
		resetAfter = 1.2,
		steps = {
			{
				animationId = "",
				hitDelay = 0.15,
				duration = 0.55,
				pose = {
					k(0, 0, 0, 0, 0),
					k(0.15, 75, 0, 0, -15),
					k(0.28, -30, 0, 0, 15),
					k(0.4, -30, 0, 0, 15),
					k(0.55, 0, 0, 0, 0),
				},
			},
			{
				animationId = "",
				hitDelay = 0.15,
				duration = 0.55,
				pose = {
					k(0, 0, 0, 0, 0),
					k(0.15, 65, 25, 0, 20),
					k(0.28, -25, -30, 0, -25),
					k(0.4, -25, -30, 0, -25),
					k(0.55, 0, 0, 0, 0),
				},
			},
		},
	},
} :: { [string]: Weapon }

-- True when any step has an authored animation id OR a procedural pose.
function MeleeAnimations.hasAnimation(weaponType: string?): boolean
	local weapon = weaponType and MeleeAnimations.weapons[weaponType]
	if not weapon then
		return false
	end
	for _, step in ipairs(weapon.steps) do
		if step.animationId ~= "" or step.pose ~= nil then
			return true
		end
	end
	return false
end

-- Effective config for one swing (fresh table). A step with an animation id or a pose keeps its hitDelay; a step
-- with neither has hitDelay 0 and the default toolslash. Returns nil for unknown weapon types.
function MeleeAnimations.getConfig(weaponType: string?)
	local weapon = weaponType and MeleeAnimations.weapons[weaponType]
	if not weapon then
		return nil
	end
	local steps = {}
	local ids = {}
	for index, step in ipairs(weapon.steps) do
		ids[index] = step.animationId
		steps[index] = {
			hitDelay = if step.animationId ~= "" or step.pose ~= nil then step.hitDelay else 0,
			duration = step.duration,
			pose = step.pose,
		}
	end
	return { steps = steps, animationIds = ids, resetAfter = weapon.resetAfter }
end

return MeleeAnimations
