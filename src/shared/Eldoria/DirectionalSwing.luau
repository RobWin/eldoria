--!strict
--[[
	DirectionalSwing — pure presentation rules of the directional melee PROTOTYPE (docs/DIRECTIONAL-MELEE.md): which
	existing sword clip shows a direction, how its time is stretched to the wind-up, and what a change of the character
	attribute EldoriaDirSwing means. No services, no clock of its own. Only require: DirectionalMeleeRules.

	STEPS                 direction -> step of MeleePoseData.sword. thrust is a PLACEHOLDER (the overhead clip).
	warp(elapsed, windup, markers) -> clip time
	                      The clip starts at once and runs at normal speed to HOLD_MARGIN before TrailOn (its wind-up
	                      key), holds there, then strikes at normal speed so that Hit falls on `windup`. Markers fire at
	                      clip time >= marker, so the hold stays strictly before TrailOn. The pose data is not changed.
	newState(value) -> state          first sight of the attribute: a swing that is already there is only remembered
	observe(state, value, now) -> ("start", swing) | ("cancel", nil) | (nil, nil)     now = server time
	                      start: a swing with a new sequence. cancel: the attribute went away clearly before the end of
	                      the wind-up. Later than that the swing has landed and its follow-through finishes.
]]

local DirectionalMeleeRules = require(script.Parent.DirectionalMeleeRules)

export type State = { current: DirectionalMeleeRules.Packed?, lastSequence: number? }

local DirectionalSwing = {}

DirectionalSwing.ATTRIBUTE = "EldoriaDirSwing"
DirectionalSwing.WEAPON_TYPE = "sword"
DirectionalSwing.STEPS = { right = 1, left = 2, overhead = 3, thrust = 3 } :: { [string]: number }
DirectionalSwing.HOLD_MARGIN = 0.001
DirectionalSwing.CANCEL_TOLERANCE = 0.05 -- clock difference and timer jitter around the end of the wind-up

function DirectionalSwing.warp(
	elapsed: number,
	windup: number,
	markers: { TrailOn: number, Hit: number }
): number
	local hold = markers.TrailOn - DirectionalSwing.HOLD_MARGIN
	local delay = math.max(windup - markers.Hit, 0) -- how much later than in the clip the strike comes
	return math.max(math.min(elapsed, hold), elapsed - delay)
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
