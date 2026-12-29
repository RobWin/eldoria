--!strict
--[[
	Fall damage: the pure rule and the tracker that measures a fall from position samples. No Instances, no clock.

	  FallDamageRules.fraction(height, factor?) -> 0..1 of MaxHealth; factor = RaceData FallMult of the race
	  local tracker = FallDamageRules.new()
	  FallDamageRules.step(tracker, sample) -> height of the fall that ended with this sample, or nil
	  FallDamageRules.moved(tracker)   -- the server moved the character: forget the fall, start a grace time

	Height = last ground the character stood on minus the ground it lands on, so a jump adds nothing to it.
	The values and the limits are explained in docs/GAME-DESIGN.md, "Fall damage".
]]

local FallDamageRules = {}

FallDamageRules.SAFE_HEIGHT = 10 -- studs: up to here a fall costs nothing (the highest jump, elf, measured 9.59)
FallDamageRules.DEATH_HEIGHT = 48 -- studs: from here on a fall kills

FallDamageRules.CONTACT = 1 -- studs between feet and ground that still count as standing
FallDamageRules.GRACE_SECONDS = 1 -- after a spawn or a server move: stale client positions may still arrive
-- Slower than this is no free fall. A jump passes its top within 2 * FAST / gravity (196.2) = 0.22 s, which must
-- stay below SLOW_SECONDS; else the top of a jump would count as a new place to fall from.
FallDamageRules.FAST = 22
FallDamageRules.SLOW_SECONDS = 0.35
FallDamageRules.SLIDE_SPEED = 60 -- a steep face passed faster than this does not carry the character
-- Way down on foot that one sample may show, by the time the position stood still before it (a server hitch or a
-- lagging client). Elf sprint is 30 studs/s. The most it allows is 45.2, below DEATH_HEIGHT.
local WALK_SPEED = 36
local WALK_SECONDS = 1.2
local WALK_SLACK = 2
local GAP_SECONDS = 0.25 -- longer than this without a new position is a gap
local CATCH_UP_SECONDS = 0.5 -- the positions of a gap may arrive spread over this time
local BOUNCE = 1 -- studs of rise after a fall that prove a landing between two samples

export type Sample = {
	now: number, -- seconds
	feet: number, -- height of the feet
	still: number, -- seconds the root position had not changed before this sample; 0.05 for a moving character
	velocity: number, -- vertical speed the engine reports; it keeps its value when position updates stall
	ground: number?, -- height of the first surface under the feet, nil when there is none near
	steep: boolean?, -- that surface is steeper than a walkable slope
	water: boolean?, -- in water, or water is the first surface at the feet
	climbable: boolean?, -- a truss is in reach
	held: boolean?, -- anchored or seated
}

export type Tracker = {
	graceUntil: number?, -- nil: the next sample starts the grace time
	at: number,
	feet: number,
	origin: number, -- height the current fall is measured from
	lowest: number,
	stride: number, -- studs fallen in the last fast sample
	slow: number, -- seconds in the air without fast movement
	fell: boolean,
	grounded: boolean, -- the previous sample had contact
	seen: number?, -- ground the previous sample saw from the air
	credit: number, -- way down on foot left over from the last gap
	creditUntil: number,
}

-- The factor scales the height, so it moves both limits; anything but a positive finite number counts as 1.
function FallDamageRules.fraction(height: number, factor: any): number
	if type(factor) == "number" and factor > 0 and factor < math.huge then
		height *= factor
	end
	local span = FallDamageRules.DEATH_HEIGHT - FallDamageRules.SAFE_HEIGHT
	if height ~= height then
		return 0
	end
	return math.clamp((height - FallDamageRules.SAFE_HEIGHT) / span, 0, 1)
end

function FallDamageRules.new(): Tracker
	return {
		graceUntil = nil,
		at = 0,
		feet = 0,
		origin = 0,
		lowest = 0,
		stride = 0,
		slow = 0,
		fell = false,
		grounded = true,
		seen = nil,
		credit = 0,
		creditUntil = 0,
	}
end

function FallDamageRules.moved(tracker: Tracker)
	tracker.graceUntil = nil
end

local function settle(tracker: Tracker, height: number)
	tracker.origin = height
	tracker.lowest = tracker.feet
	tracker.stride = 0
	tracker.slow = 0
	tracker.fell = false
	tracker.grounded = true
	tracker.seen = nil
end

-- Way down on foot this sample may show, and whether it belongs to a gap. A gap leaves what it did not use for
-- the samples of the next CATCH_UP_SECONDS.
local function allowance(tracker: Tracker, now: number, still: number, down: number): (number, boolean)
	local walk = WALK_SPEED * math.min(still, WALK_SECONDS)
	local gap = still > GAP_SECONDS
	if gap then
		tracker.credit = walk + WALK_SLACK
		tracker.creditUntil = now + CATCH_UP_SECONDS
	elseif now < tracker.creditUntil then
		gap = true
		tracker.credit = math.min(tracker.credit + walk, WALK_SPEED * WALK_SECONDS + WALK_SLACK)
	else
		return walk + WALK_SLACK, false
	end
	local allow = tracker.credit
	tracker.credit = math.max(allow - math.max(down, 0), 0)
	return allow, gap
end

local function land(tracker: Tracker, height: number): number?
	local fallen = tracker.origin - height
	settle(tracker, height)
	return if fallen > 0 then fallen else nil
end

function FallDamageRules.step(tracker: Tracker, sample: Sample): number?
	local now, feet, ground = sample.now, sample.feet, sample.ground
	local dt, before = now - tracker.at, tracker.feet
	tracker.at, tracker.feet = now, feet

	local graceUntil = tracker.graceUntil
	if graceUntil == nil or sample.held then
		graceUntil = now + FallDamageRules.GRACE_SECONDS
		tracker.graceUntil = graceUntil
	end
	if now < graceUntil :: number or sample.water then
		settle(tracker, feet)
		return nil
	end

	-- Both speeds must be slow to count as slow: frozen positions of a lagging client are still a fall.
	local velocity = sample.velocity
	if dt > 0 then
		velocity = math.min(velocity, (feet - before) / dt)
	end

	if
		ground ~= nil
		and feet - ground <= FallDamageRules.CONTACT
		and not (sample.steep and velocity < -FallDamageRules.SLIDE_SPEED)
	then
		local allow, gap = allowance(tracker, now, sample.still, before - feet)
		local walked = before - ground <= allow
		local seen = tracker.seen
		if tracker.grounded and walked then
			settle(tracker, ground) -- down a slope or stairs, however long the gap was
			return nil
		elseif not tracker.grounded and gap and walked and seen ~= nil then
			local fallen = tracker.origin - math.max(ground, seen) -- the rest of the way was on foot
			settle(tracker, ground)
			return if fallen > 0 then fallen else nil
		end
		return land(tracker, ground)
	end

	local allow, gap = allowance(tracker, now, sample.still, before - feet)
	if gap and ground ~= nil and not sample.steep and before - ground <= allow then
		if tracker.grounded then
			tracker.origin = ground -- walked down during the gap, now in a hop
		elseif tracker.seen ~= nil then
			tracker.origin -= math.max(tracker.seen - ground, 0) -- the same, but the gap began in a hop
		end
	end
	tracker.grounded = false
	tracker.seen = ground

	if velocity < -FallDamageRules.FAST then
		tracker.fell = true
		tracker.slow = 0
		tracker.stride = math.max(before - feet, 0)
	elseif velocity > FallDamageRules.FAST then
		tracker.slow = 0
	else
		tracker.slow += math.max(dt, 0)
	end
	tracker.lowest = math.min(tracker.lowest, feet)

	local slow = tracker.slow >= FallDamageRules.SLOW_SECONDS
	if sample.climbable then
		if slow then
			settle(tracker, feet)
		end
		return nil
	end
	if tracker.fell and velocity > 0 and feet >= tracker.lowest + BOUNCE then
		-- Landed and jumped again between two samples: the ground was at most one stride below the lowest sample.
		local floor = tracker.lowest
		if ground ~= nil and ground < floor and floor - ground <= tracker.stride then
			floor = ground
		end
		return land(tracker, floor)
	end
	if slow then
		-- Something the ground probe does not see carries the character. After a fall that is a landing.
		if tracker.fell then
			return land(tracker, feet)
		end
		settle(tracker, feet)
	end
	return nil
end

return FallDamageRules
