--!strict
--[[
	EnemyWolfClip — pure clip choice and clip time of the hostile "Parts" wolf (EldoriaCreatureAnim):
	priority death > pounce > run > the existing CreaturePose gait (nil). No Instances and no clock.
	Speeds in studs per second, times in seconds.
]]

local EnemyWolfClip = {}

-- Hysteresis around 13 studs/s: patrol (8) stays in the gait, chase (20.8) and charge dash (26) run.
EnemyWolfClip.RUN_ON = 14
EnemyWolfClip.RUN_OFF = 12
EnemyWolfClip.MAX_RATE = 2
EnemyWolfClip.TOPPLE_SECONDS = 0.4 -- the server's corpse roll (FigureLibrary.TOPPLE_SECONDS)

-- Clip time of the pounce, or nil outside it. elapsed == windup is the contact pose. Without a usable
-- windup (missing, negative, not finite) the clip plays at its own speed; windup 0 starts at the contact.
function EnemyWolfClip.PounceTime(elapsed: number?, windup: any, contact: number, duration: number): number?
	if elapsed == nil or not (elapsed >= 0) then
		return nil
	end
	local w: number = contact
	if type(windup) == "number" and windup >= 0 and windup < math.huge then
		w = windup
	end
	local t = if elapsed < w then elapsed / w * contact else contact + (elapsed - w)
	return if t < duration then t else nil
end

-- Returns the clip ("death", "pounce", "run" or nil for the gait), the pounce time and the run latch.
function EnemyWolfClip.Choose(
	dead: boolean,
	elapsed: number?,
	windup: any,
	speed: number,
	wasRunning: boolean,
	contact: number,
	duration: number
): (string?, number?, boolean)
	local running = if wasRunning then speed > EnemyWolfClip.RUN_OFF else speed >= EnemyWolfClip.RUN_ON
	if dead then
		return "death", nil, false
	end
	local pounce = EnemyWolfClip.PounceTime(elapsed, windup, contact, duration)
	if pounce then
		return "pounce", pounce, running
	end
	return if running then "run" else nil, nil, running
end

-- Distance driven run loop: `travel` studs per loop, never faster than MAX_RATE.
function EnemyWolfClip.RunTime(
	time: number,
	speed: number,
	dt: number,
	duration: number,
	travel: number
): number
	local rate = math.min(speed * duration / travel, EnemyWolfClip.MAX_RATE)
	return (time + rate * dt) % duration
end

-- Weight of the death clip's lift: gone when the server has rolled the corpse onto its side (Quad ease in).
function EnemyWolfClip.LiftWeight(sinceDeath: number): number
	local u = math.clamp(sinceDeath / EnemyWolfClip.TOPPLE_SECONDS, 0, 1)
	return 1 - u * u
end

return EnemyWolfClip
