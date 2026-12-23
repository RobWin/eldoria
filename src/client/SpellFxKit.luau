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
local ScreenFx = require(script.Parent:WaitForChild("ScreenFx"))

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

-- Emitter groups of the own rigs (ember_lance, storm_thread, moon_crescent) ------------------------------------------

export type RateEmitter = { emitter: ParticleEmitter, base: number }
export type LateEmitter = { name: string, emitter: ParticleEmitter, count: number, rate: number }
export type Groups = {
	rate: { [string]: { RateEmitter } }, -- by phase: continuous emitters, off (Rate 0) until setRate
	late: { [string]: { LateEmitter } }, -- by phase: bursts (and a late rate) fired by emitLate
}

local function color3(c: { r: number, g: number, b: number }): Color3
	return Color3.new(c.r, c.g, c.b)
end

-- items = { { name, phase, host, spec } } of an emitter data table (SpellEmberDefs / SpellBoltDefs shape). Phases listed
-- in `ratePhases` become rate emitters, every other phase late emitters; `textures` is the sprite map of the spec keys.
local function buildEmitters(
	b: Build,
	items: { any },
	hosts: { [string]: Instance },
	textures: { [string]: string },
	ratePhases: { string }
): Groups
	local groups: Groups = { rate = {}, late = {} }
	for _, item in ipairs(items) do
		local copy: any = table.clone(item.spec)
		local host = hosts[item.host]
		if table.find(ratePhases, item.phase) ~= nil then
			local emitter = Core.addEmitter(b.entry, item.name, copy, host, b.rate, 0, 1, textures)
			emitter.Rate = 0
			local list = groups.rate[item.phase] or {}
			groups.rate[item.phase] = list
			table.insert(list, { emitter = emitter, base = copy.rate * b.rate })
		else
			local count, rate = copy.burst or 0, copy.rate or 0
			copy.burst = nil
			copy.rate = 0
			local emitter = Core.addEmitter(b.entry, item.name, copy, host, 1, 1, 1, textures)
			local list = groups.late[item.phase] or {}
			groups.late[item.phase] = list
			table.insert(list, { name = item.name, emitter = emitter, count = count, rate = rate * b.rate })
		end
	end
	return groups
end

local function setRate(list: { RateEmitter }?, factor: number)
	for _, item in ipairs(list or {}) do
		item.emitter.Rate = item.base * factor
	end
end

-- Fires the bursts of a late group (scaled by the reduced-motion burst scale) and starts their late rate. `flashes`
-- names the bright flashes that stay off under reduced motion.
local function emitLate(b: Build, list: { LateEmitter }?, scale: number, flashes: { string }?)
	for _, item in ipairs(list or {}) do
		local skip = b.calm and flashes ~= nil and table.find(flashes, item.name) ~= nil
		if not skip then
			if item.count > 0 then
				item.emitter:Emit(math.max(1, math.floor(item.count * b.burst * scale + 0.5)))
			end
			if item.rate > 0 then
				item.emitter.Rate = item.rate
			end
		end
	end
end

-- The impact screen effects of an own rig: ONE shake and ONE colour pulse through ScreenFx under `key`, none under
-- reduced motion. shake = { peak, duration, near, far }, colour = SpellEmberDefs.colour shape.
local function screenImpact(b: Build, key: any, shake: any, colour: any, at: Vector3)
	if b.calm then
		return
	end
	ScreenFx.shake(key, shake.peak, shake.duration, at, shake.near, shake.far)
	local look: ScreenFx.Look = {
		tint = color3(colour.tint),
		brightness = colour.brightness,
		contrast = colour.contrast,
		saturation = colour.saturation,
	}
	ScreenFx.pulse(key, look, colour.peak, colour.attack, colour.duration, at, colour.near, colour.far)
end

-- Spell light intensity: `peak` ramps in over the first `ramp` of the unit time u (0..1).
local function ramp(u: number, from: number, to: number): number
	return math.clamp((u - from) / math.max(1e-6, to - from), 0, 1)
end

local Kit = {
	color3 = color3,
	buildEmitters = buildEmitters,
	setRate = setRate,
	emitLate = emitLate,
	screenImpact = screenImpact,
	ramp = ramp,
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
