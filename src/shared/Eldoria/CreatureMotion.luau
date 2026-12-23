--!strict
--[[
	CreatureMotion — pure locomotion, hit and death body motion for factory creatures (RigStyle "Body").
	No Instances, no clock, no requires: the caller owns a State and passes dt, speed, health and the
	already sampled attack cue (CreatureCue.Sample, unchanged).

	Step(state, kind, dt, speed, health, attackCue, out) fills and returns `out` = { x, y, z, rx, ry, rz },
	the offset of the single Motor6D "Root" in the same frame as CreatureCue (ground pivot, front = -Z,
	+rx pitches the nose up, studs and degrees); the caller writes exactly one Root.Transform.

	Layers (all weights are smoothed, so nothing pops):
	  idle   breathing (y >= 0) and a slow sway roll, fading out while walking
	  walk   bob (|sin|), forward lean and side roll; phase advances with distance travelled
	  hit    additive flinch (pitch back, small push back) after a health drop; repeated hits stay continuous
	  attack the CreatureCue offset, added on top while the base motion is damped (cue is zero at its borders)
	  death  health <= 0 latches: base, hit and attack fade out while the body topples over about 1 s
	         (biped: forward pitch; quad: side roll) and stays down; y never goes below 0
	kind "quad" (Wolf, GiantRat, WildBoar) uses smaller bob and lean and rolls to the side on death.
	Presentation only; never read by the server. Runtime behaviour is UNVERIFIED in Studio.
]]

export type Cue = { x: number, y: number, z: number, rx: number, ry: number, rz: number }

export type State = {
	phase: number,
	moveBlend: number,
	idleTime: number,
	attackBlend: number,
	lastHealth: number?,
	hitEnergy: number,
	hitValue: number,
	dead: boolean,
	deathTime: number,
}

type Profile = {
	bob: number,
	lean: number,
	roll: number,
	breathe: number,
	sway: number,
	hitPitch: number,
	hitPush: number,
	deathRx: number,
	deathRz: number,
}

local CreatureMotion = {}

CreatureMotion.DeathDuration = 1.0
CreatureMotion.HitDuration = 0.25
CreatureMotion.WalkRadPerStud = 2.0
CreatureMotion.SpeedFullBlend = 6
CreatureMotion.SpeedMax = 40
CreatureMotion.MaxDt = 0.1
CreatureMotion.MoveBlendRate = 8
CreatureMotion.AttackBlendRate = 14
CreatureMotion.AttackDamping = 0.7
CreatureMotion.HitFollowRate = 15
CreatureMotion.QuadTypes = { Wolf = true, GiantRat = true, WildBoar = true }

local PROFILES: { [string]: Profile } = {
	biped = {
		bob = 0.12,
		lean = 5,
		roll = 3,
		breathe = 0.04,
		sway = 1.2,
		hitPitch = 9,
		hitPush = 0.25,
		deathRx = -88,
		deathRz = 0,
	},
	quad = {
		bob = 0.05,
		lean = 2,
		roll = 1.5,
		breathe = 0.025,
		sway = 0.8,
		hitPitch = 5,
		hitPush = 0.2,
		deathRx = 0,
		deathRz = 85,
	},
}

local function isFinite(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function smoothstep(t: number): number
	if t <= 0 then
		return 0
	elseif t >= 1 then
		return 1
	end
	return t * t * (3 - 2 * t)
end

-- "quad" for the known animal templates or the quad attack archetype, otherwise "biped".
function CreatureMotion.KindFor(enemyType: any, archetype: any): string
	if type(enemyType) == "string" and CreatureMotion.QuadTypes[enemyType] then
		return "quad"
	end
	if archetype == "quad" then
		return "quad"
	end
	return "biped"
end

function CreatureMotion.NewState(seed: number?): State
	return {
		phase = 0,
		moveBlend = 0,
		idleTime = if isFinite(seed) then seed :: number else 0,
		attackBlend = 0,
		lastHealth = nil,
		hitEnergy = 0,
		hitValue = 0,
		dead = false,
		deathTime = 0,
	}
end

function CreatureMotion.Step(
	state: State,
	kind: any,
	dt: any,
	speed: any,
	health: any,
	attackCue: Cue?,
	out: Cue
): Cue
	local profile = PROFILES[kind] or PROFILES.biped
	local step = if isFinite(dt) and dt > 0 then math.min(dt :: number, CreatureMotion.MaxDt) else 0
	local v = if isFinite(speed) then math.clamp(speed :: number, 0, CreatureMotion.SpeedMax) else 0

	-- Health: a drop is a hit, health <= 0 latches death.
	if isFinite(health) then
		local h = health :: number
		local last = state.lastHealth
		if last ~= nil and h < last and h > 0 then
			state.hitEnergy = 1
		end
		state.lastHealth = h
		if h <= 0 then
			state.dead = true
		end
	end

	if state.dead then
		v = 0
		state.deathTime += step
	end

	-- Smoothed locomotion weights and phases.
	state.idleTime += step
	state.phase += v * step * CreatureMotion.WalkRadPerStud
	local moveTarget = math.clamp(v / CreatureMotion.SpeedFullBlend, 0, 1)
	state.moveBlend += (moveTarget - state.moveBlend) * math.min(1, CreatureMotion.MoveBlendRate * step)

	local attackTarget = if attackCue and not state.dead then 1 else 0
	state.attackBlend += (attackTarget - state.attackBlend) * math.min(
		1,
		CreatureMotion.AttackBlendRate * step
	)

	state.hitEnergy = math.max(0, state.hitEnergy - step / CreatureMotion.HitDuration)
	state.hitValue += (state.hitEnergy - state.hitValue) * math.min(1, CreatureMotion.HitFollowRate * step)

	local m = state.moveBlend
	local idleWeight = 1 - 0.7 * m
	local breathe = (0.5 - 0.5 * math.cos(state.idleTime * 1.8)) * profile.breathe * idleWeight
	local sway = math.sin(state.idleTime * 0.9) * profile.sway * idleWeight
	local stride = math.sin(state.phase)
	local bob = math.abs(stride) * profile.bob * m
	local lean = -profile.lean * m
	local roll = stride * profile.roll * m

	-- Base (idle + walk) damped while an attack cue plays, plus the additive hit flinch.
	local baseWeight = 1 - CreatureMotion.AttackDamping * state.attackBlend
	local hit = state.hitValue
	local y = (breathe + bob) * baseWeight
	local z = hit * profile.hitPush
	local rx = lean * baseWeight + hit * profile.hitPitch
	local rz = (sway + roll) * baseWeight
	if attackCue then
		y += attackCue.y
		z += attackCue.z
		rx += attackCue.rx
		rz += attackCue.rz
		out.x = attackCue.x
		out.ry = attackCue.ry
	else
		out.x = 0
		out.ry = 0
	end

	-- Death overrides everything: fade the alive pose out while the body topples and stays down.
	if state.dead then
		local t = smoothstep(state.deathTime / CreatureMotion.DeathDuration)
		local alive = 1 - t
		out.x *= alive
		out.ry *= alive
		y = y * alive
		z = z * alive
		rx = rx * alive + profile.deathRx * t
		rz = rz * alive + profile.deathRz * t
	end

	if state.dead then
		y = math.max(0, y)
	end
	out.y = y
	out.z = z
	out.rx = rx
	out.rz = rz
	return out
end

return CreatureMotion
