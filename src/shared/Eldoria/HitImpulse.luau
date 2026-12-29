--!strict
--[[
	HitImpulse — pure visible flinch of an enemy that was hit: small rotation offsets for torso and head, added on top of
	whatever the rig shows (docs/DIRECTIONAL-MELEE.md, Hit reactions). Presentation only.

	Input is the unpacked EldoriaReaction (HitReaction.unpack). No Instances, no clock, no requires: the caller passes
	`now` in server time. An impulse runs from the FIRST SIGHT of a new sequence; the server stamp only drops stale ones.
	A new sequence starts from the offset shown right now, never from 0.

	Offsets are degrees of Motor6D.Transform XYZ in the frame of CreaturePose (front = -Z, right = +X):
	+x leans back, -y turns towards the right, -z leans to the right.
	ALL STRENGTHS AND SECONDS ARE PLACEHOLDERS until playtests.
]]

export type Angles = { x: number, y: number, z: number }
export type State = {
	sequence: number?,
	start: number,
	seconds: number, -- 0 = nothing runs
	torsoTarget: Angles,
	headTarget: Angles,
	torsoFrom: Angles,
	headFrom: Angles,
	torso: Angles, -- the offsets of the last Sample
	head: Angles,
}

local HitImpulse = {}

HitImpulse.EASE_IN = 0.08
HitImpulse.STALE_SECONDS = 1 -- a reaction that is older when first seen is not shown
HitImpulse.QUAD_SCALE = 0.6 -- a quadruped leans on its Root joint, the whole body
-- Degrees of the torso for a blow straight from the front, and the length of the whole impulse.
HitImpulse.STRENGTH = { flinch = 9, heavy = 15, knockback = 22, guardbreak = 18 } :: { [string]: number }
HitImpulse.SECONDS = { flinch = 0.3, heavy = 0.5, knockback = 0.7, guardbreak = 0.6 } :: { [string]: number }
HitImpulse.ROLL = 0.7 -- side lean of a side hit, share of the strength
HitImpulse.TWIST = 0.8 -- torso twist of a side hit
HitImpulse.HEAD = 0.8 -- head share of the torso offsets

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function smooth(t: number): number
	local s = math.clamp(t, 0, 1)
	return s * s * (3 - 2 * s)
end

local function zero(): Angles
	return { x = 0, y = 0, z = 0 }
end

function HitImpulse.newState(): State
	return {
		sequence = nil,
		start = 0,
		seconds = 0,
		torsoTarget = zero(),
		headTarget = zero(),
		torsoFrom = zero(),
		headFrom = zero(),
		torso = zero(),
		head = zero(),
	}
end

local function mix(out: Angles, from: Angles, target: Angles, carry: number, envelope: number)
	out.x = from.x * carry + target.x * envelope
	out.y = from.y * carry + target.y * envelope
	out.z = from.z * carry + target.z * envelope
end

-- The offsets at `now`, and whether an impulse runs. The returned tables are reused.
function HitImpulse.sample(state: State, now: number): (Angles, Angles, boolean)
	local t = math.max(0, now - state.start)
	if state.seconds <= 0 or t >= state.seconds then
		state.seconds = 0
		local torso, head = state.torso, state.head
		torso.x, torso.y, torso.z = 0, 0, 0
		head.x, head.y, head.z = 0, 0, 0
		return torso, head, false
	end
	local ease = HitImpulse.EASE_IN
	local rise = smooth(t / ease)
	local envelope = if t < ease then rise else smooth((state.seconds - t) / (state.seconds - ease))
	mix(state.torso, state.torsoFrom, state.torsoTarget, 1 - rise, envelope)
	mix(state.head, state.headFrom, state.headTarget, 1 - rise, envelope)
	return state.torso, state.head, true
end

-- Looks at a reaction. True only when it starts an impulse now. lookX, lookZ = the facing of the enemy in world space;
-- `scale` shrinks the strength (nil = 1).
function HitImpulse.observe(
	state: State,
	reaction: any,
	lookX: any,
	lookZ: any,
	now: number,
	scale: number?
): boolean
	if type(reaction) ~= "table" or reaction.sequence == state.sequence then
		return false
	end
	state.sequence = reaction.sequence
	local strength = HitImpulse.STRENGTH[reaction.kind]
	if strength == nil or not isFinite(reaction.stamp) or now - reaction.stamp > HitImpulse.STALE_SECONDS then
		return false
	end
	strength *= scale or 1

	-- The hit direction (attacker to victim) seen by the enemy. Without one it came from the front.
	local forward, right = -1, 0
	local x, z = reaction.dirX, reaction.dirZ
	if isFinite(x) and isFinite(z) and isFinite(lookX) and isFinite(lookZ) then
		local length = math.sqrt(x * x + z * z)
		local look = math.sqrt(lookX * lookX + lookZ * lookZ)
		if length > 1e-3 and look > 1e-3 then
			local fx, fz = lookX / look, lookZ / look
			forward = (x * fx + z * fz) / length
			right = (z * fx - x * fz) / length
		end
	end

	local torso, head = HitImpulse.sample(state, now)
	local torsoFrom, headFrom = state.torsoFrom, state.headFrom
	torsoFrom.x, torsoFrom.y, torsoFrom.z = torso.x, torso.y, torso.z
	headFrom.x, headFrom.y, headFrom.z = head.x, head.y, head.z

	local target = state.torsoTarget
	target.x = -forward * strength
	target.y = -right * strength * HitImpulse.TWIST
	target.z = -right * strength * HitImpulse.ROLL
	local headTarget = state.headTarget
	headTarget.x = target.x * HitImpulse.HEAD
	headTarget.y = target.y * HitImpulse.HEAD
	headTarget.z = target.z * HitImpulse.HEAD

	state.start = now
	state.seconds = HitImpulse.SECONDS[reaction.kind]
	return true
end

return HitImpulse
