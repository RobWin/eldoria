--!strict
-- Spell visuals rules (pure, no requires, no engine globals): element fallback, finite-value and range sanitising,
-- flight time and position, area rate scaling, camera culling with hysteresis, light pulse and the per-kind
-- budget with oldest eviction. Positions are plain { x, y, z } tables so Lune can test everything.
-- See docs/FX-KIT.md (section "Spell visuals").

export type Vec = { x: number, y: number, z: number }
export type Entry = { id: number, startedAt: number }

local SpellFxLogic = {}

function SpellFxLogic.isFinite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end
local isFinite = SpellFxLogic.isFinite

-- Finite number inside min..max, otherwise the fallback (fallback is itself clamped).
function SpellFxLogic.sanitize(value: any, min: number, max: number, fallback: number): number
	if not isFinite(value) then
		return math.clamp(fallback, min, max)
	end
	return math.clamp(value :: number, min, max)
end

-- Element name -> a known element (case-insensitive), otherwise the default. `known` is a table keyed by name
-- (SpellFxDefs.elements); a missing or empty table falls back to the default name itself.
function SpellFxLogic.resolveElement(value: any, known: { [string]: any }, default: string): string
	if type(value) == "string" then
		if known[value] ~= nil then
			return value
		end
		local lower = string.lower(value)
		if known[lower] ~= nil then
			return lower
		end
	end
	return default
end

-- A usable vector: a table with three finite numbers. Returns a fresh copy or nil.
function SpellFxLogic.cleanVec(value: any): Vec?
	if type(value) ~= "table" then
		return nil
	end
	local x, y, z = value.x, value.y, value.z
	if isFinite(x) and isFinite(y) and isFinite(z) then
		return { x = x, y = y, z = z }
	end
	return nil
end

function SpellFxLogic.distance(a: Vec, b: Vec): number
	local dx, dy, dz = b.x - a.x, b.y - a.y, b.z - a.z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- Aura radius: finite and inside minRadius..maxRadius, else the default.
function SpellFxLogic.sanitizeRadius(
	value: any,
	area: { minRadius: number, maxRadius: number, defaultRadius: number }
): number
	return SpellFxLogic.sanitize(value, area.minRadius, area.maxRadius, area.defaultRadius)
end

-- Pulls a target back to maxRange along the line from `from`. Returns (target, distance, clamped). A non-finite
-- target or origin returns nil.
function SpellFxLogic.clampTarget(from: any, to: any, maxRange: number): (Vec?, number, boolean)
	local a, b = SpellFxLogic.cleanVec(from), SpellFxLogic.cleanVec(to)
	if a == nil or b == nil or not isFinite(maxRange) or maxRange <= 0 then
		return nil, 0, false
	end
	local distance = SpellFxLogic.distance(a, b)
	if distance <= maxRange then
		return b, distance, false
	end
	local k = maxRange / distance
	return { x = a.x + (b.x - a.x) * k, y = a.y + (b.y - a.y) * k, z = a.z + (b.z - a.z) * k }, maxRange, true
end

-- The ONE rule for the optional ground height of a spell context (rune circles, scorch, debris floor, ground rings): a
-- finite height below 1e5 that is at most `above` (default 2 studs) over the target's own height, and, when the caster's
-- ground is known (`casterY` and `step` given), at most `step` studs away from it. Anything else returns nil: the rig then
-- plays without a ground (muzzle sigils, no scorch). SpellFxSpells (any rig) and SpellCastContexts both use it.
function SpellFxLogic.groundHeight(
	ground: any,
	targetY: any,
	casterY: any?,
	step: number?,
	above: number?
): number?
	if not isFinite(ground) or not isFinite(targetY) or math.abs(ground) >= 1e5 then
		return nil
	end
	if ground > targetY + (above or 2) then
		return nil
	end
	if casterY ~= nil and step ~= nil and isFinite(casterY) and math.abs(ground - casterY) > step then
		return nil
	end
	return ground
end

-- Seconds a projectile needs for `distance` studs: distance / speed, bounded to minTime..maxTime.
function SpellFxLogic.flightTime(distance: any, speed: number, minTime: number, maxTime: number): number
	if not isFinite(speed) or speed <= 0 then
		return maxTime
	end
	local d = SpellFxLogic.sanitize(distance, 0, math.huge, 0)
	return math.clamp(d / speed, minTime, maxTime)
end

-- Position of a projectile after `elapsed` seconds of a `duration` second straight flight (clamped to the ends).
function SpellFxLogic.flightPosition(from: Vec, to: Vec, elapsed: number, duration: number): Vec
	local t = 1
	if isFinite(elapsed) and isFinite(duration) and duration > 0 then
		t = math.clamp(elapsed / duration, 0, 1)
	end
	return {
		x = from.x + (to.x - from.x) * t,
		y = from.y + (to.y - from.y) * t,
		z = from.z + (to.z - from.z) * t,
	}
end

-- Emitter rate factor of an aura emitter for a radius: "radius" follows the circumference, "area" the disc area,
-- anything else is 1. Bounded to 0.25..6 so a huge radius cannot flood the particle budget.
function SpellFxLogic.areaRateScale(radius: number, refRadius: number, mode: any): number
	if not isFinite(radius) or not isFinite(refRadius) or refRadius <= 0 or radius <= 0 then
		return 1
	end
	local ratio = radius / refRadius
	if mode == "radius" then
		return math.clamp(ratio, 0.25, 6)
	elseif mode == "area" then
		return math.clamp(ratio * ratio, 0.25, 6)
	end
	return 1
end

-- Camera distance culling with hysteresis: a hidden effect shows inside maxDistance, a visible one stays until
-- maxDistance + hysteresis. A non-finite distance counts as visible (no camera, nothing to cull against).
function SpellFxLogic.cullVisible(
	distance: any,
	maxDistance: number,
	hysteresis: number,
	wasVisible: boolean
): boolean
	if not isFinite(distance) then
		return true
	end
	local limit = maxDistance + (if wasVisible then hysteresis else 0)
	return (distance :: number) <= limit
end

-- Smooth bounded multiplier around 1 for light pulses: 1 + amplitude * sin(...), never below 0.
function SpellFxLogic.pulse(time: number, seed: number, amplitude: number): number
	if not isFinite(time) or not isFinite(seed) or not isFinite(amplitude) then
		return 1
	end
	local a = math.clamp(amplitude, 0, 0.95)
	local wave = 0.6 * math.sin(time * 9 + seed * 6.1) + 0.4 * math.sin(time * 5.3 + seed * 2.7)
	return 1 + a * wave
end

-- Light brightness during fade-out: full at 0, linear to 0 at `fade` seconds.
function SpellFxLogic.fadeFactor(sinceStop: number, fade: number): number
	if not isFinite(sinceStop) or not isFinite(fade) or fade <= 0 then
		return 0
	end
	return math.clamp(1 - sinceStop / fade, 0, 1)
end

-- Local -Z end face of a part of `size`: the staff tip offset, or nil for a bad size.
function SpellFxLogic.tipOffset(size: any): Vec?
	local s = SpellFxLogic.cleanVec(size)
	if s == nil or s.z <= 0 then
		return nil
	end
	return { x = 0, y = 0, z = -s.z / 2 }
end

-- Budget with oldest eviction: `entries` are the active effects of one kind, a new one is about to join. Returns
-- the ids to evict (oldest startedAt first, ties by lower id) so that entries + 1 <= maxActive.
function SpellFxLogic.admit(entries: { Entry }, maxActive: number): { number }
	local evict: { number } = {}
	local limit = if isFinite(maxActive) then math.max(1, math.floor(maxActive)) else 1
	local excess = #entries + 1 - limit
	if excess <= 0 then
		return evict
	end
	local sorted = table.clone(entries)
	table.sort(sorted, function(a, b)
		if a.startedAt ~= b.startedAt then
			return a.startedAt < b.startedAt
		end
		return a.id < b.id
	end)
	for i = 1, math.min(excess, #sorted) do
		table.insert(evict, sorted[i].id)
	end
	return evict
end

return SpellFxLogic
