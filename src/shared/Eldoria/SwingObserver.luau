--!strict
-- Pure rules for showing the melee swings of OTHER players (no Roblox services, presentation only).
-- The server counts accepted swings in the character attribute EldoriaSwingSeq (SurvivorCore Combat). Each client
-- re-simulates the swing: EldoriaSwingObserver watches the counter, this module decides whether a change is a new
-- swing, which weapon type it belongs to and which combo step is shown. See docs/MELEE-ANIMATION.md (Replication).

local MeleeAnimations = require(script.Parent.MeleeAnimations)
local MeleeCombo = require(script.Parent.MeleeCombo)
local RangedWeapon = require(script.Parent.RangedWeapon)

export type State = {
	lastSeq: number, -- last seen counter; 0 = no swing yet
	combo: MeleeCombo.State,
}

local SwingObserver = {}

SwingObserver.SEQ_ATTRIBUTE = "EldoriaSwingSeq"
SwingObserver.MAX_DISTANCE = 150 -- studs from the camera; swings beyond advance the combo but play nothing

local function sequenceOf(value: any): number
	return if type(value) == "number" and value == value then value else 0
end

-- State at first sight of a character. A missing counter is 0, so its first swing plays; an existing one is only
-- remembered, so a late joiner does not replay an old swing.
function SwingObserver.newState(value: any): State
	return { lastSeq = sequenceOf(value), combo = MeleeCombo.newState() }
end

-- True when `value` is a new swing. Any change to a nonzero counter counts, so the wrap (large -> 1) plays too;
-- several swings that arrive as one change are one swing.
function SwingObserver.observe(state: State, value: any): boolean
	local seq = sequenceOf(value)
	local changed = seq ~= state.lastSeq
	state.lastSeq = seq
	return changed and seq ~= 0
end

-- The animation type of a held item, resolved as EldoriaCombat does. nil = nothing to show: no item id, a ranged
-- weapon, no animation config or no procedural step.
function SwingObserver.weaponType(itemId: any, item: any): string?
	if itemId == nil or (item and RangedWeapon.isRanged(item.weaponType)) then
		return nil
	end
	local weaponType = MeleeAnimations.typeFor(item and item.weaponType, itemId, item and item.twoHanded)
	local config = MeleeAnimations.getConfig(weaponType)
	if config then
		for _, step in ipairs(config.steps) do
			if step.procedural then
				return weaponType
			end
		end
	end
	return nil
end

-- Advances the combo for a swing seen at time `now` and returns its step. The server already accepted the swing, so
-- the send gate of MeleeCombo must not buffer or reject it when two changes arrive close together.
function SwingObserver.nextStep(state: State, weaponType: string, now: number): number?
	state.combo.readyAt = nil
	state.combo.bufferedAt = nil
	return MeleeCombo.request(state.combo, weaponType, MeleeAnimations.getConfig(weaponType), now).step
end

-- False for a step with an authored animation: its track replicates by itself and must not play twice.
function SwingObserver.isProcedural(weaponType: string, stepIndex: number): boolean
	local config = MeleeAnimations.getConfig(weaponType)
	local step = config and config.steps[stepIndex]
	return config ~= nil and step ~= nil and step.procedural and config.animationIds[stepIndex] == ""
end

function SwingObserver.inRange(distance: number): boolean
	return distance <= SwingObserver.MAX_DISTANCE -- NaN is out of range
end

return SwingObserver
