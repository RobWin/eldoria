--!strict
--[[
	Air and swimming strength of one character. Pure, no Instances, no clock; EldoriaBreath.server owns the state.

	  local state = BreathRules.new()                     full of air, one per life
	  local out = BreathRules.step(state, sample)         out.cost Energy to spend, out.damage 0..1 of MaxHealth
	  BreathRules.exhausted(state, inWater, energy)       call it with the Energy left after the cost; sets state.sinking

	Air empties only while the head is under water. Swimming costs Energy; without Energy the character sinks, and a
	sinking character loses air even when its head seems to be above: the client owns its physics and could refuse to sink.
	All values are start values, not tuned in play. See docs/GAME-DESIGN.md, "Air and swimming".
]]

local BreathRules = {}

BreathRules.AIR_ATTRIBUTE = "EldoriaAir" -- character: share of the air left, nil = full
BreathRules.SINK_ATTRIBUTE = "EldoriaSinking" -- character: true while it has no strength to swim

-- character, set by the server: true while it is in the water with the bed under its feet; there Energy comes back
BreathRules.FOOTING_ATTRIBUTE = "EldoriaWaterFooting"

-- character, set by the server: true from the moment it sinks until it is out of the water or has rested; no sprint then
BreathRules.TIRED_ATTRIBUTE = "EldoriaTired"

BreathRules.AIR_SECONDS = 15
BreathRules.REFILL_SECONDS = 4
BreathRules.DAMAGE_SECONDS = 1 -- one hit per second without air ...
BreathRules.DAMAGE = 0.1 -- ... of this share of MaxHealth
BreathRules.SWIM_COST = 2 -- Energy per second: 50 seconds from full
BreathRules.RECOVERED = 15 -- Energy from which a sinking character swims again
BreathRules.RESTED = 40 -- Energy from which it may sprint in the water again; a held key would use up 15 in a second
BreathRules.SINK_SPEED = 4 -- studs per second
-- Studs between feet and ground. A swimmer floats a little above the bed, so the server counts more as footing than the
-- distance at which the client stops sinking.
BreathRules.FOOTING_HEIGHT = 3
BreathRules.TIRED_FOOTING_HEIGHT = 5 -- the same while sinking: a tired swimmer bobs up and down over the bed
BreathRules.REST_HEIGHT = 2

local MAX_STEP = 0.5 -- a server hitch must not cost more than this
local STEPS = 20 -- the published share moves in these steps, to keep replication low

export type State = { air: number, choking: number, sinking: boolean, tired: boolean }
export type Sample = {
	dt: number,
	head: boolean, -- the head is under water
	swimming: boolean, -- in water without ground under the feet
}

function BreathRules.new(): State
	return { air = 1, choking = 0, sinking = false, tired = false }
end

function BreathRules.step(state: State, sample: Sample): { cost: number, damage: number }
	local dt = math.clamp(sample.dt, 0, MAX_STEP)
	local damage = 0
	if sample.head or (state.sinking and sample.swimming) then
		state.air = math.max(0, state.air - dt / BreathRules.AIR_SECONDS)
		if state.air <= 0 then
			state.choking += dt
			if state.choking >= BreathRules.DAMAGE_SECONDS then
				state.choking -= BreathRules.DAMAGE_SECONDS
				damage = BreathRules.DAMAGE
			end
		end
	else
		state.air = math.min(1, state.air + dt / BreathRules.REFILL_SECONDS)
		state.choking = 0
	end
	-- No cost without strength: a charge would only hold back the recovery each time the ground is lost for a moment.
	return {
		cost = if sample.swimming and not state.sinking then BreathRules.SWIM_COST * dt else 0,
		damage = damage,
	}
end

-- inWater: also with ground under the feet, where the Energy comes back. energy nil = no Energy system, never sinks.
function BreathRules.exhausted(state: State, inWater: boolean, energy: number?): boolean
	if not inWater or energy == nil or energy >= BreathRules.RECOVERED then
		state.sinking = false
	elseif energy <= 0 then
		state.sinking = true
	end
	state.tired = state.sinking or (state.tired and inWater and energy ~= nil and energy < BreathRules.RESTED)
	return state.sinking
end

-- Value for the attribute; rounded up, so that 0 means no air. nil when full.
function BreathRules.shown(state: State): number?
	return if state.air >= 1 then nil else math.ceil(state.air * STEPS - 1e-9) / STEPS
end

return BreathRules
