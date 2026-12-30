--!strict
--[[
	EnemySenses - what one enemy believes about the players. Pure.

	Fairness rule (ADR 0026): this is the ONLY source of player positions for decisions. A belief is written from
	something the enemy saw or heard, from a comrade's call, or from the direction a blow came from. While a player is
	out of sight the belief keeps the last known place, however far the player has gone since.

	belief: { x, y, z   where the player was last noticed
	          sure      0..1; from 1 on the player is known (attacked), from SUSPICIOUS on the place is looked at
	          known, visible, seenAt
	          hitAt     when the player last hit this enemy; the belief then outlives its memory for HIT_MEMORY }
	sighting (one per living player, from the host): { id, x, y, z, speed (without the race factor), visible = nothing
	solid in between, sneaking = crouched }
	Sneaking: a player the enemy does not know yet (also a suspicious one, also when the enemy is alert) is seen within
	SNEAK_SIGHT of its sight range and noticed all round within SNEAK_NEAR of its near range, and it takes
	SNEAK_REACTION times as long to be sure. A known player who crouches is seen as before; only cover hides him then.
]]

local EnemySenses = {}

EnemySenses.SUSPICIOUS = 0.35
EnemySenses.HEARD_MAX = 0.8 -- a noise alone never makes it sure
EnemySenses.FORGET_PER_SECOND = 0.05
-- Studs/s of a player of average race (MovementConfig: sneaking 8, walking 16, sprinting 24).
EnemySenses.SILENT_BELOW = 9
EnemySenses.WALK_SPEED = 17 -- up to here WALK_LOUDNESS; from SPRINT_SPEED on fully loud
EnemySenses.SPRINT_SPEED = 22
EnemySenses.WALK_LOUDNESS = 0.4
EnemySenses.SNEAK_SIGHT = 0.6 -- share of the sight range in which a sneaker is seen
EnemySenses.SNEAK_NEAR = 0.4 -- share of the near range in which a sneaker is noticed in any direction
EnemySenses.SNEAK_REACTION = 1.5 -- factor on the seconds until a sneaker is sure
EnemySenses.HIT_GUESS = 30 -- studs; how far along the direction of a blow the attacker is assumed
EnemySenses.HIT_MEMORY = 12 -- seconds a belief outlives memory after its player hit the enemy

export type Belief = {
	x: number,
	y: number,
	z: number,
	sure: number,
	known: boolean,
	visible: boolean,
	seenAt: number,
	hitAt: number?,
}

local function place(belief: Belief, at: any, now: number)
	belief.x, belief.y, belief.z, belief.seenAt = at.x, at.y, at.z, now
end

local function fresh(at: any, now: number): Belief
	return { x = at.x, y = at.y, z = at.z, sure = 0, known = false, visible = false, seenAt = now }
end

-- Share of the hearing range at which this speed can be heard.
function EnemySenses.loudness(speed: number): number
	if speed < EnemySenses.SILENT_BELOW then
		return 0
	end
	local share = (speed - EnemySenses.WALK_SPEED) / (EnemySenses.SPRINT_SPEED - EnemySenses.WALK_SPEED)
	return EnemySenses.WALK_LOUDNESS + (1 - EnemySenses.WALK_LOUDNESS) * math.clamp(share, 0, 1)
end

-- Sees from eye (x, z, lookX, lookZ), ignoring obstacles. sneaking: crouched and not known yet.
function EnemySenses.inView(senses: any, sight: number, eye: any, at: any, sneaking: boolean?): boolean
	local near = if sneaking then senses.near * EnemySenses.SNEAK_NEAR else senses.near
	if sneaking then
		sight *= EnemySenses.SNEAK_SIGHT
	end
	local dx, dz = at.x - eye.x, at.z - eye.z
	local distance = math.sqrt(dx * dx + dz * dz)
	if distance <= near then
		return true
	elseif distance > sight then
		return false
	end
	local cos = math.clamp((dx * eye.lookX + dz * eye.lookZ) / distance, -1, 1)
	return math.deg(math.acos(cos)) <= senses.fov / 2
end

-- Updates beliefs (id -> Belief) in place. alert = it already fights: quicker and it looks around.
-- keep = an id that is not forgotten for age (the enemy is hiding from that player). Returns the ids that became known.
function EnemySenses.update(
	beliefs: { [any]: Belief },
	senses: any,
	sight: number,
	eye: any,
	sightings: { any },
	now: number,
	dt: number,
	alert: boolean,
	keep: any?
): { any }
	local present: { [any]: boolean } = {}
	local noticed = {}
	for _, seen in ipairs(sightings) do
		present[seen.id] = true
		local belief = beliefs[seen.id]
		local distance = math.sqrt((seen.x - eye.x) ^ 2 + (seen.z - eye.z) ^ 2)
		local known = belief ~= nil and belief.known
		local sneaking = seen.sneaking == true and not known
		local reach = if sneaking then sight * EnemySenses.SNEAK_SIGHT else sight
		local visible = seen.visible
			and if known
				then distance <= sight * 1.5
				else EnemySenses.inView(senses, sight, eye, seen, sneaking)
		if visible then
			belief = belief or fresh(seen, now)
			-- Half the reaction time close by, one and a half of it at the edge of sight.
			local seconds = senses.reaction
				* (0.5 + math.min(distance / reach, 1))
				* (if alert then 0.5 else 1)
				* (if sneaking then EnemySenses.SNEAK_REACTION else 1)
			belief.sure = math.min(1, belief.sure + dt / math.max(seconds, 0.05))
			place(belief, seen, now)
		elseif distance <= senses.hearing * EnemySenses.loudness(seen.speed or 0) then
			belief = belief or fresh(seen, now)
			if not belief.known then
				-- A noise is noticed at once: a sprinter would be next to it before it has thought about it.
				belief.sure = math.max(
					belief.sure,
					EnemySenses.SUSPICIOUS,
					math.min(EnemySenses.HEARD_MAX, belief.sure + dt / senses.reaction * 0.5)
				)
				place(belief, seen, now)
			end
		elseif belief and not belief.known then
			belief.sure -= dt * EnemySenses.FORGET_PER_SECOND
		end
		if belief then
			beliefs[seen.id] = belief
			belief.visible = visible
			if belief.sure >= 1 and not belief.known then
				belief.known = true
				table.insert(noticed, seen.id)
			end
		end
	end
	for id, belief in pairs(beliefs) do
		local forgotten = id ~= keep
			and now - belief.seenAt > senses.memory
			and now - (belief.hitAt or -math.huge) > EnemySenses.HIT_MEMORY
		if not present[id] or belief.sure <= 0 or forgotten then
			beliefs[id] = nil
		end
	end
	return noticed
end

-- A comrade calls out where a player is. Never replaces something newer.
function EnemySenses.told(beliefs: { [any]: Belief }, id: any, at: any, seenAt: number)
	local belief = beliefs[id]
	if belief and belief.known and belief.seenAt >= seenAt then
		return
	end
	local told: Belief = belief or fresh(at, seenAt)
	told.sure, told.known = 1, true
	place(told, at, seenAt)
	beliefs[id] = told
end

-- Was hit by a player: one it did not know of is only a direction, not a place.
function EnemySenses.hit(beliefs: { [any]: Belief }, id: any, eye: any, attacker: any, now: number)
	local belief = beliefs[id]
	if belief and belief.known then
		-- It knows where the player is; the blow only keeps that belief from fading while the player is out of sight.
		belief.hitAt = now
		return
	end
	local dx, dz = attacker.x - eye.x, attacker.z - eye.z
	local distance = math.sqrt(dx * dx + dz * dz)
	local share = if distance > EnemySenses.HIT_GUESS then EnemySenses.HIT_GUESS / distance else 1
	local guess: Belief = belief or fresh(eye, now)
	guess.sure = math.max(guess.sure, EnemySenses.HEARD_MAX)
	place(guess, { x = eye.x + dx * share, y = eye.y, z = eye.z + dz * share }, now)
	beliefs[id] = guess
end

return EnemySenses
