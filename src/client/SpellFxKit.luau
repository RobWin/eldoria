--!strict
-- Shared helpers of the spell visuals (client presentation only): the Build record every spell fills, the late burst
-- emitters, the driven light, the timeline runner and a few pure maths helpers. It requires neither SpellFxSpells,
-- SpellFxEmber nor SpellFx (no require cycle), owns no connection, no folder and creates no instance itself: parts,
-- emitters and lights go through SpellFxCore. Nothing runs on require.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Defs = require(Eldoria:WaitForChild("SpellFxDefs"))
local Layout = require(Eldoria:WaitForChild("SpellLayout"))
local Core = require(script.Parent:WaitForChild("SpellFxCore"))

type Rgb = Defs.Rgb
local V3 = Vector3.new

export type Build = {
	spell: any,
	entry: Core.Entry,
	el: any, -- SpellFxDefs.effects[element]
	pal: { [string]: Rgb },
	rate: number,
	burst: number,
	pulse: number,
	trail: number,
	motion: number, -- 1, or less with reduced motion (orbit and swirl speeds)
	calm: boolean,
	spans: { Layout.Span },
	rng: Layout.Rng,
	hitAt: number,
	arrive: () -> (),
}

-- Burst emitter of an element spec that is fired later (rate 0, no initial burst); `softMin` raises the start
-- transparency so flares stay restrained.
export type Late = { emitter: ParticleEmitter, count: number }

local function v3(v: Layout.Vec): Vector3
	return V3(v.x, v.y, v.z)
end

local function mix(a: Rgb, c: Rgb, t: number): Rgb
	return { r = a.r + (c.r - a.r) * t, g = a.g + (c.g - a.g) * t, b = a.b + (c.b - a.b) * t }
end

local function unit(v: Vector3, fallback: Vector3): Vector3
	if v.Magnitude > 1e-3 then
		return v.Unit
	end
	return fallback
end

local function late(
	b: Build,
	name: string,
	spec: any,
	parent: Instance,
	sizeScale: number,
	softMin: number?
): Late
	local copy: any = table.clone(spec)
	local count = copy.burst or 1
	copy.burst = nil
	copy.rate = 0
	if softMin ~= nil then
		copy.transparency0 = math.max(copy.transparency0, softMin)
	end
	return { emitter = Core.addEmitter(b.entry, name, copy, parent, 1, 1, sizeScale), count = count }
end

local function fire(b: Build, puff: Late, scale: number)
	puff.emitter:Emit(math.max(1, math.floor(puff.count * b.burst * scale + 0.5)))
end

-- A light whose brightness the effect drives itself through `state.base` (the core still adds the pulse).
local function controlLight(b: Build, parent: Instance, spec: any, rangeScale: number): Core.LightState
	local light, state = Core.addLight(b.entry, "SpellLight", spec, parent, b.pulse, rangeScale, nil)
	state.base = 0
	light.Brightness = 0
	return state
end

local function wobble(b: Build, now: number, seed: number, amount: number): number
	if b.calm then
		return 0
	end
	return math.sin(now * 3.1 + seed * 1.7) * amount
end

-- Runs `update` every frame with the phase of the timeline; true (finished) when the timeline is over.
local function run(
	b: Build,
	update: (now: number, age: number, phase: string, u: number, index: number) -> ()
)
	local entry = b.entry
	entry.step = function(now: number): boolean
		local age = now - entry.startedAt
		local name, u, index = Layout.phaseAt(b.spans, age)
		update(now, age, name, u, index)
		return age >= Layout.totalTime(b.spans)
	end
end

local function recentFlash(b: Build, now: number, seconds: number): number
	return math.clamp(1 - (now - b.hitAt) / seconds, 0, 1)
end

local Kit = {
	v3 = v3,
	mix = mix,
	unit = unit,
	late = late,
	fire = fire,
	controlLight = controlLight,
	wobble = wobble,
	run = run,
	recentFlash = recentFlash,
}

return Kit
