--!strict
--[[
	DirectionalSwing — pure presentation rules of the directional melee PROTOTYPE (docs/DIRECTIONAL-MELEE.md): which
	clip shows a direction, and what a change of the character attribute EldoriaDirSwing means. No services, no clock of its own. Only require: DirectionalMeleeRules.

	WEAPON_TYPE, STEPS    what MeleePoseDriver plays for a direction (DirectionalPoseData). The clips are timed for the
	                      wind-up themselves: clip time = time since the start of the swing.
	stepFor(direction, weaponType) -> step?   the step of a direction (DirectionalMeleeRules.clipFor); nil = no attack
	newState(value) -> state          first sight of the attribute: a swing that is already there is only remembered
	observe(state, value, now) -> ("start", swing) | ("cancel", nil) | (nil, nil)     now = server time
	                      start: a swing with a new sequence. cancel: the attribute went away clearly before the end of
	                      the wind-up. Later than that the swing has landed and its follow-through finishes.
]]

local DirectionalMeleeRules = require(script.Parent.DirectionalMeleeRules)

export type State = { current: DirectionalMeleeRules.Packed?, lastSequence: number? }

local DirectionalSwing = {}

DirectionalSwing.ATTRIBUTE = "EldoriaDirSwing"
DirectionalSwing.WEAPON_TYPE = "swordDirectional"
DirectionalSwing.STEPS = { right = 1, left = 2, overhead = 3, thrust = 4 } :: { [string]: number }
DirectionalSwing.CANCEL_TOLERANCE = 0.05 -- clock difference and timer jitter around the end of the wind-up

function DirectionalSwing.stepFor(direction: any, weaponType: any): number?
	local clip = DirectionalMeleeRules.clipFor(direction, weaponType)
	return if clip then DirectionalSwing.STEPS[clip] else nil
end

function DirectionalSwing.newState(value: any): State
	local swing = DirectionalMeleeRules.unpack(value)
	return { current = swing, lastSequence = if swing then swing.sequence else nil }
end

function DirectionalSwing.observe(
	state: State,
	value: any,
	now: number
): (string?, DirectionalMeleeRules.Packed?)
	local previous = state.current
	local swing = DirectionalMeleeRules.unpack(value)
	state.current = swing
	if swing == nil then
		if
			previous ~= nil
			and now < previous.startTime + previous.windup - DirectionalSwing.CANCEL_TOLERANCE
		then
			return "cancel", nil
		end
		return nil, nil
	end
	if swing.sequence == state.lastSequence then
		return nil, nil
	end
	state.lastSequence = swing.sequence
	return "start", swing
end

return DirectionalSwing
