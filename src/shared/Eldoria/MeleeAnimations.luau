--!strict
-- Melee animation configuration per weaponType and combo step (data only, no Roblox services, no require:
-- the tests load it standalone). The table is required and MUTABLE on purpose: a Studio test harness may
-- inject animation ids at runtime (tools/studio/melee-animation-harness.luau). Ids are read PER SWING by
-- getConfig.
--
-- No authored animation exists yet: every animationId is empty, so each step flagged `procedural = true`
-- plays the procedural swing (MeleePoseDriver samples MeleePoseData and the client writes the joint
-- Transforms; see docs/MELEE-ANIMATION.md). An authored animationId wins over the procedural swing. A step
-- with neither keeps the default toolslash, hitDelay 0 and an immediate send. `procedural = true` must be
-- set exactly for the steps that have MeleePoseData (tested).
-- hitDelay is the single authority for WHEN CombatSwing is sent; keep it at or below ~0.15 s; it equals the
-- pose data's Hit marker (MeleePoseData.validate). duration is the intended length and must not exceed the
-- cooldown of any weapon that plays the step (tested over all WeaponDefs rows).

export type Step = {
	animationId: string,
	hitDelay: number,
	duration: number,
	procedural: boolean?,
}
export type Weapon = { resetAfter: number, steps: { Step } }

local MeleeAnimations = {}

MeleeAnimations.weapons = {
	sword = {
		resetAfter = 1.2,
		steps = {
			{ animationId = "", hitDelay = 0.12, duration = 0.5, procedural = true },
			{ animationId = "", hitDelay = 0.1, duration = 0.5, procedural = true },
			{ animationId = "", hitDelay = 0.15, duration = 0.55, procedural = true },
		},
	},
	axe = {
		resetAfter = 1.2,
		steps = {
			{ animationId = "", hitDelay = 0.15, duration = 0.55, procedural = true },
			{ animationId = "", hitDelay = 0.15, duration = 0.55, procedural = true },
		},
	},
	spear = {
		resetAfter = 1.2,
		steps = {
			{ animationId = "", hitDelay = 0.13, duration = 0.5, procedural = true },
			{ animationId = "", hitDelay = 0.1, duration = 0.42, procedural = true },
			{ animationId = "", hitDelay = 0.15, duration = 0.55, procedural = true },
		},
	},
	-- Warhammer/mace. hitDelay stays 0.15 like the axe; the heavier feel comes
	-- from the pose data (deeper wind-up, held impact, slow recovery), not from a later send. The 0.95 s cooldown leaves
	-- about 0.3 s after the next swing is ready before resetAfter restarts the combo.
	hammer = {
		resetAfter = 1.3,
		steps = {
			{ animationId = "", hitDelay = 0.15, duration = 0.58, procedural = true },
			{ animationId = "", hitDelay = 0.15, duration = 0.58, procedural = true },
		},
	},
	-- Short quick steps (stab, short diagonal slash, lunging stab); they fit the 0.45 s dagger cooldown unscaled.
	dagger = {
		resetAfter = 1.2,
		steps = {
			{ animationId = "", hitDelay = 0.1, duration = 0.4, procedural = true },
			{ animationId = "", hitDelay = 0.1, duration = 0.4, procedural = true },
			{ animationId = "", hitDelay = 0.12, duration = 0.45, procedural = true },
		},
	},
	-- Staff cast (docs/CASTING-ANIMATION.md): one step; hitDelay 0.15 is the accepted send delay for the cast release.
	-- Generic per weaponType: later staff models with other geometry reuse this step.
	staff = {
		resetAfter = 1.2,
		steps = {
			{ animationId = "", hitDelay = 0.15, duration = 0.5, procedural = true },
		},
	},
	-- Two-handed variants (left hand on the haft), picked by typeFor for items with twoHanded. Same step count, hitDelay,
	-- duration and resetAfter as the base type (tested): only the pose data differs.
	axe2h = {
		resetAfter = 1.2,
		steps = {
			{ animationId = "", hitDelay = 0.15, duration = 0.55, procedural = true },
			{ animationId = "", hitDelay = 0.15, duration = 0.55, procedural = true },
		},
	},
	spear2h = {
		resetAfter = 1.2,
		steps = {
			{ animationId = "", hitDelay = 0.13, duration = 0.5, procedural = true },
			{ animationId = "", hitDelay = 0.1, duration = 0.42, procedural = true },
			{ animationId = "", hitDelay = 0.15, duration = 0.55, procedural = true },
		},
	},
	hammer2h = {
		resetAfter = 1.3,
		steps = {
			{ animationId = "", hitDelay = 0.15, duration = 0.58, procedural = true },
			{ animationId = "", hitDelay = 0.15, duration = 0.58, procedural = true },
		},
	},
	sword2h = {
		resetAfter = 1.2,
		steps = {
			{ animationId = "", hitDelay = 0.12, duration = 0.5, procedural = true },
			{ animationId = "", hitDelay = 0.1, duration = 0.5, procedural = true },
			{ animationId = "", hitDelay = 0.15, duration = 0.55, procedural = true },
		},
	},
} :: { [string]: Weapon }

-- Base weaponType -> the variant a two-handed item plays. Types without an entry (bow, crossbow, dagger) have none. The
-- held grip stays the one of the base type (WeaponGrips.byType).
MeleeAnimations.twoHandedType = {
	axe = "axe2h",
	hammer = "hammer2h",
	spear = "spear2h",
	sword = "sword2h",
} :: { [string]: string }

-- Per-item animation alias keyed by item id: plays another weaponType's steps (presentation only; server damage,
-- range and cooldown never read it). Empty today.
MeleeAnimations.itemAnimationType = {} :: { [string]: string }

-- The weaponType whose steps an item plays: its alias when that names a known weapon, else the two-handed variant when
-- `twoHanded` is true and the type has one, else weaponType unchanged. `overrides` replaces itemAnimationType (tests).
function MeleeAnimations.typeFor(
	weaponType: string?,
	itemId: any,
	twoHanded: any,
	overrides: { [string]: any }?
): string?
	local source: { [string]: any } = overrides or MeleeAnimations.itemAnimationType
	local alias = if type(itemId) == "string" then source[itemId] else nil
	if type(alias) == "string" and MeleeAnimations.weapons[alias] ~= nil then
		return alias
	end
	if twoHanded == true and weaponType ~= nil then
		return MeleeAnimations.twoHandedType[weaponType] or weaponType
	end
	return weaponType
end

local function animated(step: Step): boolean
	return step.animationId ~= "" or step.procedural == true
end

-- True when any step has an authored animation id OR is procedural.
function MeleeAnimations.hasAnimation(weaponType: string?): boolean
	local weapon = weaponType and MeleeAnimations.weapons[weaponType]
	if not weapon then
		return false
	end
	for _, step in ipairs(weapon.steps) do
		if animated(step) then
			return true
		end
	end
	return false
end

-- Effective config for one swing (fresh table). A step with an animation id or the procedural flag keeps its
-- hitDelay; a step with neither has hitDelay 0 and the default toolslash. animationIds[i] ~= "" wins over
-- steps[i].procedural in MeleeAnimator. `cooldown` is the item's weaponCooldown (nil = the MeleeCombo default).
-- Returns nil for unknown weapon types.
function MeleeAnimations.getConfig(weaponType: string?, cooldown: number?)
	local weapon = weaponType and MeleeAnimations.weapons[weaponType]
	if not weapon then
		return nil
	end
	local steps = {}
	local ids = {}
	for index, step in ipairs(weapon.steps) do
		ids[index] = step.animationId
		steps[index] = {
			hitDelay = if animated(step) then step.hitDelay else 0,
			duration = step.duration,
			procedural = step.procedural == true,
		}
	end
	return { steps = steps, animationIds = ids, resetAfter = weapon.resetAfter, cooldown = cooldown }
end

return MeleeAnimations
