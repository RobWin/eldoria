--!strict
-- Melee animation configuration per weaponType and combo step (data only, no Roblox services).
-- The table is required and MUTABLE on purpose: a Studio test harness may inject animation ids at
-- runtime (tools/studio/melee-animation-harness.luau). Ids are read PER SWING by getConfig.
--
-- No real animation exists yet: every animationId is empty, so the client behaves exactly as before
-- (hitDelay 0, default toolslash). hitDelay is the single authority for WHEN CombatSwing is sent; keep it
-- at or below ~0.15 s so the hit still feels immediate. duration is the intended animation length and
-- must stay below the 0.6 s server cooldown. See docs/MELEE-ANIMATION.md.

export type Step = { animationId: string, hitDelay: number, duration: number }
export type Weapon = { resetAfter: number, steps: { Step } }

local MeleeAnimations = {}

MeleeAnimations.weapons = {
	sword = {
		resetAfter = 1.2,
		steps = {
			{ animationId = "", hitDelay = 0.12, duration = 0.5 },
			{ animationId = "", hitDelay = 0.1, duration = 0.5 },
			{ animationId = "", hitDelay = 0.15, duration = 0.55 },
		},
	},
	axe = {
		resetAfter = 1.2,
		steps = {
			{ animationId = "", hitDelay = 0.15, duration = 0.55 },
			{ animationId = "", hitDelay = 0.15, duration = 0.55 },
		},
	},
} :: { [string]: Weapon }

function MeleeAnimations.hasAnimation(weaponType: string?): boolean
	local weapon = weaponType and MeleeAnimations.weapons[weaponType]
	if not weapon then
		return false
	end
	for _, step in ipairs(weapon.steps) do
		if step.animationId ~= "" then
			return true
		end
	end
	return false
end

-- Effective config for one swing (fresh table). A step without animation id has hitDelay 0 and keeps the
-- default toolslash, i.e. it behaves exactly as before. Returns nil for unknown weapon types.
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
			hitDelay = if step.animationId ~= "" then step.hitDelay else 0,
			duration = step.duration,
		}
	end
	return { steps = steps, animationIds = ids, resetAfter = weapon.resetAfter }
end

return MeleeAnimations
