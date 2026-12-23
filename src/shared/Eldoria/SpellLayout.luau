--!strict
-- Pure layout and timeline maths of the spell set (no requires, no engine globals): phase timelines, jagged beam
-- paths, orbit and ring placement, crescent and vine shapes, leaf swirls, shard schedules, droplets and break motion.
-- Positions are plain { x, y, z } tables and `rng` is a function returning a number in [0, 1), so Lune can test
-- everything with fake inputs. See docs/FX-KIT.md (section "Spell set").

export type Vec = { x: number, y: number, z: number }
export type Span = { name: string, start: number, finish: number }
export type Rng = () -> number

local SpellLayout = {}

local TAU = 2 * math.pi

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function clamp01(value: number): number
	return math.clamp(value, 0, 1)
end

function SpellLayout.clamp01(value: any): number
	if not isFinite(value) then
		return 0
	end
	return clamp01(value :: number)
end

-- Ease-out (fast start, soft end) and smoothstep, both on 0..1.
function SpellLayout.easeOut(t: number): number
	local u = SpellLayout.clamp01(t)
	return 1 - (1 - u) * (1 - u)
end

function SpellLayout.easeOutCubic(t: number): number
	local u = 1 - SpellLayout.clamp01(t)
	return 1 - u * u * u
end

-- Overshoots 1 on the way (about 1.1) and settles on 1: a growing core that pops.
function SpellLayout.easeOutBack(t: number): number
	local u = SpellLayout.clamp01(t) - 1
	local c1 = 1.70158
	return 1 + (c1 + 1) * u * u * u + c1 * u * u
end

function SpellLayout.smooth(t: number): number
	local u = SpellLayout.clamp01(t)
	return u * u * (3 - 2 * u)
end

-- Vectors ------------------------------------------------------------------------------------------------------

local function add(a: Vec, b: Vec): Vec
	return { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }
end
local function sub(a: Vec, b: Vec): Vec
	return { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }
end
local function scale(a: Vec, k: number): Vec
	return { x = a.x * k, y = a.y * k, z = a.z * k }
end
local function cross(a: Vec, b: Vec): Vec
	return { x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x }
end
local function length(a: Vec): number
	return math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
end
local function normalize(a: Vec): Vec
	local l = length(a)
	if l < 1e-9 then
		return { x = 0, y = 0, z = -1 }
	end
	return scale(a, 1 / l)
end

SpellLayout.vecLength = length

-- Timeline -----------------------------------------------------------------------------------------------------

-- Phases { name, seconds? } -> consecutive spans. The single phase without `seconds` takes what is left of `total`
-- (never negative). Returns nil for an invalid list, a non-finite total or fixed phases longer than `total`.
function SpellLayout.timeline(phases: { { name: string, seconds: number? } }, total: any): { Span }?
	if not isFinite(total) or #phases == 0 then
		return nil
	end
	local fixed, flexible = 0, 0
	for _, p in ipairs(phases) do
		if p.seconds == nil then
			flexible += 1
		elseif isFinite(p.seconds) and (p.seconds :: number) > 0 then
			fixed += p.seconds :: number
		else
			return nil
		end
	end
	if flexible > 1 or fixed > (total :: number) + 1e-9 then
		return nil
	end
	local rest = math.max(0, (total :: number) - fixed)
	local spans: { Span } = {}
	local at = 0
	for _, p in ipairs(phases) do
		local seconds = if p.seconds ~= nil then p.seconds :: number else rest
		table.insert(spans, { name = p.name, start = at, finish = at + seconds })
		at += seconds
	end
	return spans
end

-- Phase at time t: (name, progress 0..1 inside the phase, index). Before the start it is the first phase at 0,
-- after the end the last phase at 1. A zero-length phase counts as complete.
function SpellLayout.phaseAt(spans: { Span }, t: number): (string, number, number)
	local time = if isFinite(t) then t else 0
	for index, span in ipairs(spans) do
		if time < span.finish or index == #spans then
			local size = span.finish - span.start
			local progress = if size <= 0 then 1 else clamp01((time - span.start) / size)
			return span.name, progress, index
		end
	end
	return "", 0, 0
end

function SpellLayout.totalTime(spans: { Span }): number
	local last = spans[#spans]
	return if last ~= nil then last.finish else 0
end

-- Sum of the fixed phase seconds.
function SpellLayout.fixedSeconds(phases: { { name: string, seconds: number? } }): number
	local sum = 0
	for _, p in ipairs(phases) do
		if p.seconds ~= nil then
			sum += p.seconds :: number
		end
	end
	return sum
end

-- Total time of an effect with a flexible phase: the caller may ask for a shorter run (`requested`), never longer
-- than `maxTotal` and never so short that the flexible phase has less than `minFlexible` seconds.
function SpellLayout.resolveTotal(
	requested: any,
	phases: { { name: string, seconds: number? } },
	maxTotal: number,
	minFlexible: number
): number
	local floor = math.min(maxTotal, SpellLayout.fixedSeconds(phases) + minFlexible)
	if not isFinite(requested) then
		return maxTotal
	end
	return math.clamp(requested :: number, floor, maxTotal)
end

-- Ends the named flexible phase early at time `at` (not before its start) and moves the later phases up. Used when a
-- shield is told to end: the outro starts then instead of at the catalogue end.
function SpellLayout.shorten(spans: { Span }, name: string, at: number): { Span }
	local out: { Span } = {}
	local shift = 0
	for _, span in ipairs(spans) do
		if span.name == name then
			local finish = math.clamp(at, span.start, span.finish)
			shift = span.finish - finish
			table.insert(out, { name = span.name, start = span.start, finish = finish })
		else
			table.insert(out, { name = span.name, start = span.start - shift, finish = span.finish - shift })
		end
	end
	return out
end

-- Seconds a projectile spell flies: distance / speed bounded to minTime..(maxRange / speed).
function SpellLayout.flightSeconds(distance: any, speed: number, minTime: number, maxRange: number): number
	if not isFinite(speed) or speed <= 0 then
		return minTime
	end
	local d = if isFinite(distance) then math.max(0, distance :: number) else 0
	return math.clamp(d / speed, minTime, math.max(minTime, maxRange / speed))
end

-- Sanitising ---------------------------------------------------------------------------------------------------

-- Cleans a list of points: drops anything that is not a finite { x, y, z }, drops points closer than `minGap` to the
-- previous one and keeps at most `maxCount`. Returns fresh tables.
function SpellLayout.cleanPoints(list: any, maxCount: number, minGap: number): { Vec }
	local out: { Vec } = {}
	if type(list) ~= "table" then
		return out
	end
	for _, item in ipairs(list) do
		if #out >= maxCount then
			break
		end
		if
			type(item) == "table"
			and isFinite(item.x)
			and isFinite(item.y)
			and isFinite(item.z)
			and math.abs(item.x) < 1e6
			and math.abs(item.y) < 1e6
			and math.abs(item.z) < 1e6
		then
			local point: Vec = { x = item.x, y = item.y, z = item.z }
			local previous = out[#out]
			if previous == nil or length(sub(point, previous)) >= minGap then
				table.insert(out, point)
			end
		end
	end
	return out
end

-- Jagged path --------------------------------------------------------------------------------------------------

-- Subdivides every leg of `points` into `segments` pieces and moves the inner points sideways by up to `amplitude`
-- studs (two independent perpendicular axes). The given points are kept exactly, so the beam hops across them. The
-- result has (#points - 1) * segments + 1 points; nothing with fewer than two points.
function SpellLayout.jaggedPath(points: { Vec }, segments: number, amplitude: number, rng: Rng): { Vec }
	local out: { Vec } = {}
	if #points < 2 then
		return out
	end
	local count = math.clamp(math.floor(if isFinite(segments) then segments else 1), 1, 12)
	local amp = if isFinite(amplitude) then math.max(0, amplitude) else 0
	table.insert(out, { x = points[1].x, y = points[1].y, z = points[1].z })
	for leg = 1, #points - 1 do
		local a, b = points[leg], points[leg + 1]
		local direction = normalize(sub(b, a))
		local helper: Vec = if math.abs(direction.y) > 0.9
			then { x = 1, y = 0, z = 0 }
			else { x = 0, y = 1, z = 0 }
		local side = normalize(cross(direction, helper))
		local up = cross(direction, side)
		for step = 1, count do
			local u = step / count
			local base = add(a, scale(sub(b, a), u))
			if step < count then
				local fall = math.sin(math.pi * u) -- the swing is largest mid-leg
				base = add(base, scale(side, (rng() * 2 - 1) * amp * fall))
				base = add(base, scale(up, (rng() * 2 - 1) * amp * fall))
			end
			table.insert(out, base)
		end
	end
	return out
end

-- Beam width at path index i of n: thin at both ends, full in the middle (never below 35 %).
function SpellLayout.taper(index: number, count: number): number
	if count <= 1 then
		return 1
	end
	local u = (index - 1) / (count - 1)
	return 0.35 + 0.65 * math.sin(math.pi * u)
end

-- Rings and orbits ---------------------------------------------------------------------------------------------

-- `count` evenly spaced angles starting at `phase`.
function SpellLayout.evenAngles(count: number, phase: number): { number }
	local out: { number } = {}
	local n = math.max(1, math.floor(count))
	for i = 1, n do
		table.insert(out, phase + (i - 1) * TAU / n)
	end
	return out
end

-- Point on a horizontal circle (centre origin) at an angle, with height y.
function SpellLayout.onCircle(radius: number, angle: number, y: number): Vec
	return { x = math.cos(angle) * radius, y = y, z = math.sin(angle) * radius }
end

-- Pane i of n orbiting a target: angle follows time, heights alternate, `u` (0..1) pulls the pane in from 2x radius.
function SpellLayout.orbitPane(
	index: number,
	count: number,
	time: number,
	radius: number,
	speed: number,
	u: number
): (Vec, number)
	local angle = (index - 1) * TAU / math.max(1, count) + time * speed
	local r = radius * (1 + (1 - SpellLayout.easeOut(u)))
	local y = (if index % 2 == 0 then 0.55 else -0.35) + 0.25 * math.sin(time * 1.7 + index)
	return SpellLayout.onCircle(r, angle, y), angle
end

-- Break outro motion of part i of n at progress u (0..1): outward, up and falling, plus spin; fade is 0..1.
function SpellLayout.breakMotion(
	index: number,
	count: number,
	u: number,
	outward: number
): (Vec, number, number)
	local p = SpellLayout.clamp01(u)
	local angle = (index - 1) * TAU / math.max(1, count)
	local push = outward * p
	local y = 1.6 * p - 4.5 * p * p
	return { x = math.cos(angle) * push, y = y, z = math.sin(angle) * push }, p * (2 + index % 3), p * p
end

-- Crescent -----------------------------------------------------------------------------------------------------

export type CrescentBlock = { x: number, y: number, angle: number, length: number, width: number }

-- A crescent in the local XY plane: `count` blocks along an arc of `arcDegrees` (centred on +Y, so the horns point
-- down when it faces up). Width is 0 at the horns and `thickness` in the middle; length covers the arc piece.
function SpellLayout.crescentBlocks(
	radius: number,
	arcDegrees: number,
	count: number,
	thickness: number
): { CrescentBlock }
	local out: { CrescentBlock } = {}
	local n = math.clamp(math.floor(count), 1, 24)
	local arc = math.rad(math.clamp(arcDegrees, 30, 340))
	local piece = radius * arc / n
	for i = 1, n do
		local u = (i - 0.5) / n
		local angle = (u - 0.5) * arc -- from the centre line
		local width = math.max(0.06, thickness * math.sin(math.pi * u) ^ 0.7)
		table.insert(out, {
			x = math.sin(angle) * radius,
			y = math.cos(angle) * radius,
			angle = angle,
			length = piece * 1.12,
			width = width,
		})
	end
	return out
end

-- Vines ----------------------------------------------------------------------------------------------------------

export type VineSegment = { x0: number, y0: number, x1: number, y1: number, length: number, width: number }

-- One vine in a local (outward, up) plane: rises with `height`, then curls back over by `curl` * height. Segments
-- shrink in width towards the tip.
function SpellLayout.vineSegments(count: number, height: number, curl: number): { VineSegment }
	local out: { VineSegment } = {}
	local n = math.clamp(math.floor(count), 1, 12)
	local function point(u: number): (number, number)
		local y = height * math.sin(u * math.pi * 0.5)
		local x = -curl * height * u * u
		return x, y
	end
	for i = 1, n do
		local x0, y0 = point((i - 1) / n)
		local x1, y1 = point(i / n)
		local dx, dy = x1 - x0, y1 - y0
		table.insert(out, {
			x0 = x0,
			y0 = y0,
			x1 = x1,
			y1 = y1,
			length = math.sqrt(dx * dx + dy * dy),
			width = 0.5 - 0.34 * (i - 1) / math.max(1, n - 1),
		})
	end
	return out
end

-- Growth of item `index` of `count` at overall progress u (0..1): items start one after another (stagger 0..1 is the
-- share of the timeline used for starting), each then grows over the rest.
function SpellLayout.staggered(u: number, index: number, count: number, stagger: number): number
	local p = SpellLayout.clamp01(u)
	local s = math.clamp(stagger, 0, 0.95)
	local delay = if count <= 1 then 0 else s * (index - 1) / (count - 1)
	return SpellLayout.smooth((p - delay) / (1 - s))
end

-- Fraction (0..1) of segment `i` of `n` that exists when the vine has grown to `g` (0..1).
function SpellLayout.segmentGrowth(g: number, index: number, count: number): number
	return clamp01(SpellLayout.clamp01(g) * count - (index - 1))
end

-- Leaves and drops --------------------------------------------------------------------------------------------

-- Leaf i of n on a swirling cylinder wall: rises and wraps; `risen` (0..1) is how much of the wall height exists.
-- Returns position (centre of the cylinder base at the origin), yaw angle and a roll angle.
function SpellLayout.leafState(
	index: number,
	count: number,
	time: number,
	radius: number,
	height: number,
	speed: number,
	risen: number
): (Vec, number, number)
	local lane = (index - 1) / math.max(1, count)
	local rise = (lane * 7.31 + time * 0.22) % 1 -- each leaf climbs and wraps round the wall
	local y = rise * height * clamp01(risen)
	local angle = lane * TAU * 3 + time * speed + y * 0.35
	local r = radius * (1 + 0.06 * math.sin(time * 2 + index))
	return SpellLayout.onCircle(r, angle, y), angle, time * 1.5 + index
end

-- Droplet i of n rising round a target: loops every `life` seconds, returns position, scale (0..1: grows in, shrinks
-- out) for a drop that exists at `time`.
function SpellLayout.dropState(
	index: number,
	count: number,
	time: number,
	life: number,
	height: number,
	radius: number
): (Vec, number)
	local offset = (index - 1) / math.max(1, count)
	local phase = (time / life + offset) % 1
	local angle = index * 2.399963 + phase * 2.2 -- golden angle spacing, slow swirl
	local r = radius * (0.45 + 0.55 * ((index * 0.618) % 1))
	local y = height * phase
	return { x = math.cos(angle) * r, y = y, z = math.sin(angle) * r }, math.sin(math.pi * phase)
end

-- Rain of shards -----------------------------------------------------------------------------------------------

export type Shard = { x: number, z: number, landAt: number, tilt: number, spin: number }

-- `count` shards spread over a disc of `radius` (sunflower layout with rng jitter); landing times are spread over
-- 0..`window` seconds in random order.
function SpellLayout.shardSchedule(count: number, radius: number, window: number, rng: Rng): { Shard }
	local out: { Shard } = {}
	local n = math.clamp(math.floor(count), 1, 40)
	local order: { number } = {}
	for i = 1, n do
		order[i] = i
	end
	for i = n, 2, -1 do
		local j = math.floor(rng() * i) + 1
		order[i], order[j] = order[j], order[i]
	end
	for i = 1, n do
		local r = radius * math.sqrt((i - 0.5) / n) * 0.95
		local angle = i * 2.399963 + rng() * 0.5
		table.insert(out, {
			x = math.cos(angle) * r,
			z = math.sin(angle) * r,
			landAt = window * (order[i] - 1) / math.max(1, n - 1),
			tilt = (rng() * 2 - 1) * 0.28,
			spin = rng() * TAU,
		})
	end
	return out
end

-- Height of a shard (0 = ground) at time t for a shard that lands at `landAt` after falling for `fallTime` from
-- `height`; nil before it appears. After landing it stays at 0.
function SpellLayout.shardHeight(t: number, landAt: number, fallTime: number, height: number): number?
	local start = landAt - fallTime
	if t < start then
		return nil
	end
	local u = clamp01((t - start) / math.max(1e-3, fallTime))
	return height * (1 - u * u) -- accelerating fall
end

-- Ripples -----------------------------------------------------------------------------------------------------

-- Progress (0..1) of the ripple that started most recently, and of the one before it, for ripples every `period`.
function SpellLayout.ripples(time: number, period: number): (number, number)
	local p = math.max(0.1, period)
	local u = (time % p) / p
	return u, (u + 0.5) % 1
end

return SpellLayout
