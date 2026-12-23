--!strict
-- Pure rules of the shared screen effects (camera shake and colour pulse): strength by time and distance, the
-- strongest request wins. No requires, no engine globals, loadable under Lune. Used by src/client/ScreenFx.luau.

export type Vec = { x: number, y: number, z: number }
-- A request: peak (studs for a shake, 0..1 for a pulse), start (clock seconds), duration, optional attack (pulse),
-- optional origin (nil = full strength everywhere) and the distances near (full) and far (zero).
export type Request = {
	peak: number,
	start: number,
	duration: number,
	attack: number?,
	origin: Vec?,
	near: number,
	far: number,
}

local ScreenFxLogic = {}

-- A spell request whose strength at the camera starts below this takes no slot (shake in studs, pulse 0..1).
ScreenFxLogic.MIN_SHAKE = 0.05
ScreenFxLogic.MIN_PULSE = 0.04
-- Spell requests: at most one accepted per gap (seconds); there is no replace rule.
ScreenFxLogic.SHAKE_GAP = 0.5
ScreenFxLogic.PULSE_GAP = 1

-- true when a spell request at `now` may be accepted: the last accepted one (`lastAt`) is at least `gap` seconds old.
function ScreenFxLogic.gapOpen(lastAt: number, now: number, gap: number): boolean
	return now - lastAt >= gap
end

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

function ScreenFxLogic.distance(a: Vec, b: Vec): number
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- 1 up to `near`, falling linearly to 0 at `far`. nil distance = no origin = 1.
function ScreenFxLogic.distanceFactor(distance: number?, near: number, far: number): number
	if distance == nil then
		return 1
	end
	if not finite(distance) or not finite(near) or not finite(far) then
		return 0
	end
	if distance <= near then
		return 1
	end
	if far <= near or distance >= far then
		return 0
	end
	return (far - distance) / (far - near)
end

-- Shake amplitude in studs: quadratic decay over `duration` (the HitFeedback curve) times the distance factor.
function ScreenFxLogic.shakeStrength(
	peak: number,
	elapsed: number,
	duration: number,
	distance: number?,
	near: number,
	far: number
): number
	if not finite(peak) or peak <= 0 or not finite(duration) or duration <= 0 or not finite(elapsed) then
		return 0
	end
	if elapsed >= duration then
		return 0
	end
	local remaining = 1 - math.max(elapsed, 0) / duration
	return peak * remaining * remaining * ScreenFxLogic.distanceFactor(distance, near, far)
end

-- Colour pulse 0..1: a linear attack to 1, then a quadratic fall to 0.
function ScreenFxLogic.pulseAlpha(elapsed: number, attack: number, duration: number): number
	if not finite(elapsed) or not finite(duration) or duration <= 0 or elapsed < 0 or elapsed >= duration then
		return 0
	end
	local up = if finite(attack) then math.clamp(attack, 0, duration * 0.9) else 0
	if up > 0 and elapsed < up then
		return elapsed / up
	end
	local rest = 1 - (elapsed - up) / (duration - up)
	return rest * rest
end

-- Strength of one request at `now` for a camera at `camera` (nil = unknown camera = full strength).
function ScreenFxLogic.strengthOf(request: Request, kind: string, now: number, camera: Vec?): number
	local distance: number? = nil
	if request.origin ~= nil and camera ~= nil then
		distance = ScreenFxLogic.distance(request.origin, camera)
	end
	local elapsed = now - request.start
	if kind == "pulse" then
		if not finite(request.peak) or request.peak <= 0 then
			return 0
		end
		return request.peak
			* ScreenFxLogic.pulseAlpha(elapsed, request.attack or 0, request.duration)
			* ScreenFxLogic.distanceFactor(distance, request.near, request.far)
	end
	return ScreenFxLogic.shakeStrength(
		request.peak,
		elapsed,
		request.duration,
		distance,
		request.near,
		request.far
	)
end

-- The strongest request wins (no sum). Returns its strength and index; 0, nil when nothing is active.
function ScreenFxLogic.strongest(
	requests: { Request },
	kind: string,
	now: number,
	camera: Vec?
): (number, number?)
	local best, at = 0, nil
	for index, request in ipairs(requests) do
		local strength = ScreenFxLogic.strengthOf(request, kind, now, camera)
		if strength > best then
			best, at = strength, index
		end
	end
	return best, at
end

-- Highest strength the request can reach at the camera (its peak times the distance factor; nil camera = full).
function ScreenFxLogic.peakAtCamera(request: Request, camera: Vec?): number
	if not finite(request.peak) or request.peak <= 0 then
		return 0
	end
	local distance: number? = nil
	if request.origin ~= nil and camera ~= nil then
		distance = ScreenFxLogic.distance(request.origin, camera)
	end
	return request.peak * ScreenFxLogic.distanceFactor(distance, request.near, request.far)
end

function ScreenFxLogic.expired(request: Request, now: number): boolean
	return not finite(request.duration) or now - request.start >= request.duration
end

return ScreenFxLogic
