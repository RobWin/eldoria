--!strict
--[[
	EnemyClipSelector - pure clip choice and clip time for the enemies with RigStyle "Clips" (presentation only; no
	requires, no Instances, no clock of its own). EldoriaEnemyClips samples the chosen clip.

	Priority: attack, hit, walk, idle. A dead enemy gets no clip (the server topples the corpse). A missing clip skips
	its state. The attack is time-scaled so the clip's "Impact" marker is reached at AttackStamp + AttackWindup;
	`now` must be on the clock of AttackStamp (workspace:GetServerTimeNow()). A blow stamped at or before attackCancel
	(AttackCancelStamp of an interrupted enemy) is not shown any more.

	Which attack: the enemy type and the move (AttackMove, src/server/EnemyMoves.luau) name a list of equivalent clips and
	the stamp picks one of them, the same on every client. The move is latched when a stamp is first seen. An unknown or
	missing move, or a clip that is not loaded, gives the plain attack of the set.
]]

local EnemyClipSelector = {}

export type Info = { duration: number, speed: number?, markers: { [string]: number }? }
export type State = {
	walkTime: number,
	idleTime: number,
	walking: boolean,
	health: number?,
	hitAt: number?,
	clip: string?,
	key: any,
	blend: number,
	blendSeconds: number,
	stamp: number?, -- the blow whose move is latched
	move: string?,
}
export type Input = {
	now: number,
	dt: number,
	speed: number, -- studs per second on the ground
	scale: number, -- body scale against the clip reference body
	health: number?,
	enemyType: string?,
	attackStamp: number?,
	attackWindup: number?,
	attackMove: string?,
	attackCancel: number?,
}
export type Choice = {
	clip: string?, -- nil: rest pose
	time: number,
	blend: number, -- 0..1 crossfade from the pose shown when the clip last changed
	changed: boolean, -- the crossfade restarts this frame
	dead: boolean, -- write nothing
}

-- `attack` is the plain attack, the fallback of every move
local HUMAN = { idle = "MovementIdle", walk = "MovementWalk", attack = "EnemyAttack", hit = "EnemyHit" }
local ZOMBIE =
	{ idle = "EnemyZombieIdle", walk = "EnemyZombieWalk", attack = "EnemyZombieAttack", hit = "EnemyHit" }
-- holds a weapon, but stands and walks like the undead
local SKELETON =
	{ idle = "EnemyZombieIdle", walk = "EnemyZombieWalk", attack = "EnemyAttack", hit = "EnemyHit" }
EnemyClipSelector.NAMES = {
	"MovementIdle",
	"MovementWalk",
	"EnemyAttack",
	"EnemyHit",
	"EnemyZombieIdle",
	"EnemyZombieWalk",
	"EnemyZombieAttack",
	"EnemyJabAttack",
	"EnemyCrossAttack",
	"EnemySlashAttack",
	"EnemyHookAttack",
	"EnemyBackhandAttack",
	"EnemyOverheadAttack",
	"EnemySmashAttack",
	"EnemySweepAttack",
	"EnemyBowAttack",
	"EnemySpellAttack",
}

-- Move -> equivalent clips. A move that is not listed plays the plain attack of the set.
type Attacks = { [string]: { string } }
local ARMED: Attacks = {
	strike = { "EnemyAttack", "EnemySlashAttack" },
	quick = { "EnemyBackhandAttack" },
	heavy = { "EnemyOverheadAttack", "EnemySmashAttack" },
	sweep = { "EnemySweepAttack" },
	charge = { "EnemySlashAttack" },
}
local SMALL: Attacks = { -- short cuts; heavy, sweep and charge come from the Goblin Warlord
	strike = { "EnemyAttack", "EnemyBackhandAttack" },
	quick = { "EnemyAttack", "EnemyBackhandAttack" },
	heavy = { "EnemyOverheadAttack" },
	sweep = { "EnemySweepAttack" },
	charge = { "EnemySlashAttack" },
}
local GIANT: Attacks = { -- empty-handed
	strike = { "EnemyHookAttack", "EnemySlashAttack" },
	quick = { "EnemyHookAttack" },
	heavy = { "EnemySmashAttack", "EnemyOverheadAttack" },
	sweep = { "EnemySweepAttack" },
	charge = { "EnemyHookAttack" },
}
local UNARMED: Attacks = {
	strike = { "EnemyZombieAttack", "EnemyHookAttack" },
	quick = { "EnemyJabAttack", "EnemyCrossAttack" },
	heavy = { "EnemyHookAttack" },
	sweep = { "EnemyZombieAttack" },
	charge = { "EnemyZombieAttack" },
}
local ARCHER: Attacks = table.clone(ARMED)
ARCHER.arrow = { "EnemyBowAttack" }
local CASTER: Attacks = { bolt = { "EnemySpellAttack" } } -- every blow is the plain swing
local ATTACKS: { [string]: Attacks } = {
	Goblin = SMALL,
	Kobold = SMALL,
	Minotaur = GIANT,
	CaveTroll = GIANT,
	Zombie = UNARMED,
	SkeletonArcher = ARCHER,
	OrcShaman = CASTER,
	ShadowCultist = CASTER,
	Necromancer = CASTER,
}

-- Ground speed (studs/s, reference body) a walk clip was made for, when the clip carries none.
-- Same values as AnimationRegistry "movement.walk" and "enemy.zombieWalk".
local WALK_SPEED: { [string]: number } = { MovementWalk = 2.055, EnemyZombieWalk = 2.213 }
local WALK_START, WALK_STOP = 0.8, 0.4
local MIN_RATE, MAX_RATE = 0.5, 2.5
local FOLLOW_MIN_RATE = 1 -- the way back never runs slower than the source, or a long wind-up freezes the enemy
local BLEND_SECONDS = 0.15
local ATTACK_EXIT_SECONDS = 0.3 -- some attack clips end in the follow-through, far from idle and walk
local STAMP_EARLY = 0.25 -- seconds a stamp may lie ahead of the client's server-time estimate

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function EnemyClipSelector.set(enemyType: string?): typeof(HUMAN)
	return if enemyType == "Zombie" then ZOMBIE elseif enemyType == "Skeleton" then SKELETON else HUMAN
end

-- Clip of one blow; always the same for the same arguments. May name a clip that is not loaded.
function EnemyClipSelector.attackClip(enemyType: string?, move: any, stamp: number): string
	local attacks = enemyType and ATTACKS[enemyType] or ARMED
	local list = if type(move) == "string" then attacks[move] else nil
	if not list then
		return EnemyClipSelector.set(enemyType).attack
	end
	return list[math.floor(stamp * 100) % #list + 1]
end

function EnemyClipSelector.newState(idleOffset: number?): State
	return {
		walkTime = 0,
		idleTime = idleOffset or 0,
		walking = false,
		health = nil,
		hitAt = nil,
		clip = nil,
		key = nil,
		blend = 1,
		blendSeconds = BLEND_SECONDS,
		stamp = nil,
		move = nil,
	}
end

-- Clip time of the attack, or nil when this stamp has no running swing.
function EnemyClipSelector.attackTime(info: Info, now: number, stamp: any, windup: any): number?
	if not finite(stamp) then
		return nil
	end
	local elapsed = now - stamp
	if elapsed < -STAMP_EARLY then
		return nil
	end
	elapsed = math.max(elapsed, 0)
	local markers: { [string]: number } = info.markers or {}
	local ending = markers.End or info.duration
	local impact = markers.Impact
	local time = elapsed
	if impact and impact > 0 and finite(windup) and windup > 0 then
		if elapsed <= windup then
			time = elapsed * impact / windup
		else
			-- the follow-through keeps the pace of the wind-up, within limits
			time = impact + (elapsed - windup) * math.clamp(impact / windup, FOLLOW_MIN_RATE, MAX_RATE)
		end
	end
	return if time < ending then time else nil
end

function EnemyClipSelector.step(state: State, clips: { [string]: Info }, input: Input): Choice
	local health = input.health
	if health and health <= 0 then
		return { clip = nil, time = 0, blend = 1, changed = false, dead = true }
	end
	local now, dt = input.now, math.max(input.dt, 0)
	if health and state.health and health < state.health then
		state.hitAt = now
	end
	state.health = health

	local set = EnemyClipSelector.set(input.enemyType)
	local speed = if finite(input.speed) then input.speed else 0
	local scale = if finite(input.scale) and input.scale > 0 then input.scale else 1
	state.walking = speed > (if state.walking then WALK_STOP else WALK_START)
	state.idleTime += dt
	local walk = clips[set.walk]
	if walk and state.walking then
		local authored = walk.speed or WALK_SPEED[set.walk] or 2
		state.walkTime += dt * math.clamp(speed / (authored * scale), MIN_RATE, MAX_RATE)
		state.walkTime %= walk.duration
	end

	local name: string? = nil
	local time = 0
	local key: any = nil -- a new key restarts the crossfade

	local cancel, stamp = input.attackCancel :: any, input.attackStamp :: any
	if finite(stamp) and stamp ~= state.stamp then
		state.stamp, state.move = stamp, input.attackMove
	end
	if finite(stamp) and not (finite(cancel) and cancel >= stamp) then
		local attackName = EnemyClipSelector.attackClip(input.enemyType, state.move, stamp)
		if not clips[attackName] then
			attackName = set.attack
		end
		local attack = clips[attackName]
		local at = attack and EnemyClipSelector.attackTime(attack, now, stamp, input.attackWindup)
		if at then
			name, time, key = attackName, at, stamp
			state.hitAt = nil -- the attack has priority; the hit is not replayed afterwards
		end
	end
	local hit = clips[set.hit]
	if not name and state.hitAt then
		local elapsed = now - state.hitAt
		if hit and elapsed < hit.duration then
			name, time, key = set.hit, math.max(elapsed, 0), state.hitAt
		else
			state.hitAt = nil
		end
	end
	if not name and walk and state.walking then
		name, time, key = set.walk, state.walkTime, set.walk
	end
	local idle = clips[set.idle]
	if not name and idle then
		name, time, key = set.idle, state.idleTime % idle.duration, set.idle
	end

	local changed = key ~= state.key or name ~= state.clip
	if changed then
		state.blend = 0
		local fromAttack = state.stamp ~= nil and state.key == state.stamp
		state.blendSeconds = if fromAttack and key ~= stamp then ATTACK_EXIT_SECONDS else BLEND_SECONDS
		state.clip, state.key = name, key
	end
	state.blend = math.min(1, state.blend + dt / state.blendSeconds)
	return { clip = name, time = time, blend = state.blend, changed = changed, dead = false }
end

return EnemyClipSelector
