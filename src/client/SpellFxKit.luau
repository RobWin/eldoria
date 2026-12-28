--!strict
-- Shared helpers of the spell visuals (client presentation only): the Build record every spell fills, the late burst
-- emitters, the driven light, the timeline runner and a few pure maths helpers. It requires neither SpellFxSpells,
-- SpellFxEmber nor SpellFx (no require cycle), owns no connection, no folder and creates no instance itself: parts,
-- emitters, lights, flat discs and tapered beams go through SpellFxCore. Nothing runs on require.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Defs = require(Eldoria:WaitForChild("SpellFxDefs"))
local Layout = require(Eldoria:WaitForChild("SpellLayout"))
local TextureDefs = require(Eldoria:WaitForChild("SpellTextureDefs"))
local Core = require(script.Parent:WaitForChild("SpellFxCore"))
local ScreenFx = require(script.Parent:WaitForChild("ScreenFx"))
local Textures = require(script.Parent:WaitForChild("SpellFxTextures"))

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
-- `legacy` (entries of the legacy group): count and rate were reserved in full by Core at build time and are already scaled
-- to the shared particle account, so emitLate fires them as they are (a burst scaled to 0 stays 0).
export type LateEmitter = {
	name: string,
	emitter: ParticleEmitter,
	count: number,
	rate: number,
	legacy: boolean,
}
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
			local emitter, factor = Core.addEmitter(b.entry, item.name, copy, host, b.rate, 0, 1, textures)
			emitter.Rate = 0
			local list = groups.rate[item.phase] or {}
			groups.rate[item.phase] = list
			-- factor < 1: the legacy particle account scaled this emitter down at build time (setRate keeps that scale).
			table.insert(list, { emitter = emitter, base = copy.rate * b.rate * factor })
		elseif b.entry.group == "legacy" then
			-- Legacy: reserve the full rate and the burst now (Core scales both to the shared account), fire them later.
			local emitter, factor, count =
				Core.addEmitter(b.entry, item.name, copy, host, b.rate, b.burst, 1, textures, true)
			local list = groups.late[item.phase] or {}
			groups.late[item.phase] = list
			table.insert(list, {
				name = item.name,
				emitter = emitter,
				count = count,
				rate = (copy.rate or 0) * b.rate * factor,
				legacy = true,
			})
		else
			local count, rate = copy.burst or 0, copy.rate or 0
			copy.burst = nil
			copy.rate = 0
			local emitter = Core.addEmitter(b.entry, item.name, copy, host, 1, 1, 1, textures)
			local list = groups.late[item.phase] or {}
			groups.late[item.phase] = list
			table.insert(list, {
				name = item.name,
				emitter = emitter,
				count = count,
				rate = rate * b.rate,
				legacy = false,
			})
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
			if item.legacy then
				local n = math.floor(item.count * scale + 0.5)
				if n > 0 then
					item.emitter:Emit(n)
				end
			elseif item.count > 0 then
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

-- Soft impact solids and ring shared by the own rigs: flash orb (not under reduced motion), two faint expanding shells,
-- one flat ring, all driven by update(secondsSinceImpact). Nothing here is an opaque dome: the shells start at 0.8+
-- transparency. tl = { hotFlash, shellInner, shellOuter, ring } seconds; spec = { shells, shellSizes, ring } colours/sizes.
export type Impact = { update: (since: number) -> (), hide: () -> () }

local function newImpact(b: Build, tl: any, at: Vector3, spec: any, namePrefix: string): Impact
	local entry = b.entry
	local flashOrb: Part? = if b.calm
		then nil
		else Core.addOrb(entry, namePrefix .. "FlashOrb", at, spec.shells.flash)
	local inner = Core.addOrb(entry, namePrefix .. "ShellInner", at, spec.shells.inner)
	local outer = Core.addOrb(entry, namePrefix .. "ShellOuter", at, spec.shells.outer)
	local rs, sizes = spec.ring, spec.shellSizes
	local dim: number = spec.shells.dim or 0 -- extra transparency of the flash and shells (0 = unchanged)
	local ring = Core.addRing(entry, namePrefix .. "Ring", at + Core.RING_LIFT, rs.radius0, rs.width, rs)
	Core.setRingTransparency(ring, 1)
	local function hide()
		inner.Transparency = 1
		outer.Transparency = 1
		Core.setRingTransparency(ring, 1)
		if flashOrb ~= nil then
			flashOrb.Transparency = 1
		end
	end
	return {
		hide = hide,
		update = function(since: number)
			local flash = flashOrb
			if flash ~= nil then
				local u = since / tl.hotFlash
				if u < 1 then
					Core.placeOrb(
						entry,
						flash,
						at,
						Core.lerp(5, 9, u),
						math.min(1, Core.lerp(0.5, 0.88, u) + dim * (1 - u))
					)
				else
					flash.Transparency = 1
				end
			end
			local u1 = math.clamp(since / tl.shellInner, 0, 1)
			if u1 < 1 then
				local size = Core.lerp(sizes.inner0, sizes.inner1, Layout.easeOutCubic(u1))
				Core.placeOrb(entry, inner, at, size, math.min(1, Core.lerp(0.8, 1, u1) + dim * (1 - u1)))
			else
				inner.Transparency = 1
			end
			local u2 = math.clamp(since / tl.shellOuter, 0, 1)
			if u2 < 1 then
				local size = Core.lerp(sizes.outer0, sizes.outer1, Layout.easeOutCubic(u2))
				Core.placeOrb(entry, outer, at, size, math.min(1, Core.lerp(0.9, 1, u2) + dim * (1 - u2)))
			else
				outer.Transparency = 1
			end
			local u3 = math.clamp(since / tl.ring, 0, 1)
			if u3 < 1 then
				Core.setRingRadius(ring, Core.lerp(rs.radius0, rs.radius1, Layout.easeOutCubic(u3)))
				Core.setRingTransparency(ring, Core.lerp(0.1, 1, u3 ^ 0.6))
				for _, beam in ipairs(ring.beams) do
					local w = rs.width * (1 - 0.6 * u3)
					beam.Width0, beam.Width1 = w, w
				end
			else
				Core.setRingTransparency(ring, 1)
			end
		end,
	}
end

-- Spell light intensity: `peak` ramps in over the first `ramp` of the unit time u (0..1).
local function ramp(u: number, from: number, to: number): number
	return math.clamp((u - from) / math.max(1e-6, to - from), 0, 1)
end

-- Shared textures, flat ground discs and tapered beams (any rig) ---------------------------------------------------------
-- The own textures of the non-ember spells are SpellTextureDefs.textures. spriteMap merges them into a rig's sprite map for
-- buildEmitters (a COPY: the maps of SpellEmberDefs stay untouched); preloadShared starts the preload of every shared id
-- (non-blocking, once per id; a no-op when EldoriaSpellCast already did).
local function spriteMap(base: { [string]: string }?): { [string]: string }
	local map: { [string]: string } = if base ~= nil then table.clone(base) else {}
	for key, id in pairs(TextureDefs.textures) do
		map[key] = id
	end
	return map
end

local function preloadShared()
	Textures.preload(TextureDefs.ids())
end

-- Transparency of something textured: a texture still loading would show as a solid square, so it stays invisible (1)
-- until SpellFxTextures.isReady(id). An empty id is untextured and never gated.
local function gate(textureId: string, transparency: number): number
	if textureId ~= "" and not Textures.isReady(textureId) then
		return 1
	end
	return math.clamp(transparency, 0, 1)
end

-- A flat textured Beam disc (TextureSpeed 0, FaceCamera off) on a part: created by Core.addDisc, laid out by poseFlat /
-- poseFacing, shown through discAlpha (preload gated). spec = { color0, color1 } (Rgb).
export type Disc = Core.Disc

-- Beam geometry (measured in Studio): with FaceCamera off the ribbon LENGTH runs from attachment to attachment and its
-- WIDTH runs along the attachments' Y axis (UpVector). So a flat disc needs both the line between the attachments and
-- their Y axis inside the plane. poseFlat: the parent's XZ plane (normal = local Y), diameter along the direction `angle`,
-- `lift` studs along local Y.
local function poseFlat(disc: Disc, half: number, angle: number, lift: number)
	local d = V3(math.cos(angle), 0, math.sin(angle))
	local widthAxis = V3(-math.sin(angle), 0, math.cos(angle))
	disc.a.CFrame = CFrame.fromMatrix(d * -half + V3(0, lift, 0), d, widthAxis)
	disc.c.CFrame = CFrame.fromMatrix(d * half + V3(0, lift, 0), d, widthAxis)
	disc.beam.Width0, disc.beam.Width1 = half * 2, half * 2
end

-- Lays the disc in the parent's XY plane (normal = local Z, the facing axis), `offset` studs ahead along -Z.
local function poseFacing(disc: Disc, half: number, angle: number, offset: number)
	local d = V3(math.cos(angle), math.sin(angle), 0)
	local widthAxis = V3(-math.sin(angle), math.cos(angle), 0)
	local at = V3(0, 0, -offset)
	disc.a.CFrame = CFrame.fromMatrix(at - d * half, d, widthAxis)
	disc.c.CFrame = CFrame.fromMatrix(at + d * half, d, widthAxis)
	disc.beam.Width0, disc.beam.Width1 = half * 2, half * 2
end

local function discAlpha(disc: Disc, transparency: number)
	disc.beam.Transparency = NumberSequence.new(gate(disc.texture, transparency))
end

-- A ground circle stays where the cast began: latch(l, from) remembers the FIRST position it is given (the first windup
-- step) and returns it from then on. groundFrame is the part frame of a flat disc on that spot at `groundY` (lifted by
-- Core.RING_LIFT against z-fighting), turned by `spin` radians.
export type Latch = { at: Vector3? }

local function newLatch(): Latch
	return { at = nil }
end

local function latch(l: Latch, from: Vector3): Vector3
	local at = l.at or from
	l.at = at
	return at
end

local function groundFrame(at: Vector3, groundY: number, spin: number): CFrame
	return CFrame.new(at.X, groundY + Core.RING_LIFT.Y, at.Z) * CFrame.Angles(0, spin, 0)
end

-- Tapered, flickering beam body (the ember lance, any bolt or thread): Core.addTaper builds the layers, placeTaper widens
-- and flickers them every frame. shape = { midFrac, tipExtend, flickerWidth, flickerAlpha } (the tip is at the part's
-- origin, the tail runs back along +Z for `length` studs); width = base width, grow = overall size (may overshoot).
-- A textured layer stays invisible until its texture is ready; untextured layers are never gated.
export type Taper = Core.Taper

local function placeTaper(
	taper: Taper,
	shape: any,
	width: number,
	grow: number,
	length: number,
	now: number,
	calm: boolean,
	lift: number?
)
	local g = math.max(0.05, grow)
	-- shape.endWidth (optional, default 0 = a point): fraction of the width kept at the tail and at the tip.
	local endFrac: number = math.clamp(shape.endWidth or 0, 0, 1)
	local brighter = if calm then 0 else lift or 0 -- optional: less transparency for a moment (storm re-jitter)
	taper.tail.Position = V3(0, 0, length)
	taper.mid.Position = V3(0, 0, length * shape.midFrac)
	taper.tip.Position = V3(0, 0, -shape.tipExtend * g)
	for index, item in ipairs(taper.beams) do
		local w = width * item.mult * g
		local alpha = item.alpha
		if not calm then
			w *= 1 + shape.flickerWidth * math.sin(now * 41 + index * 1.7)
			alpha = math.clamp(alpha + shape.flickerAlpha * math.sin(now * 29 + index * 2.3), 0, 1)
		end
		item.beam.Width0 = if item.fromTail then w * endFrac else w
		item.beam.Width1 = if item.fromTail then w else w * endFrac
		item.beam.Transparency = NumberSequence.new(gate(item.texture, math.max(0, alpha - brighter)))
	end
end

-- Transparency, not Enabled: Core.setToggles would switch Enabled back on.
local function hideTaper(taper: Taper)
	for _, item in ipairs(taper.beams) do
		item.beam.Transparency = NumberSequence.new(1)
	end
end

local Kit = {
	spriteMap = spriteMap,
	preloadShared = preloadShared,
	gate = gate,
	addDisc = Core.addDisc,
	poseFlat = poseFlat,
	poseFacing = poseFacing,
	discAlpha = discAlpha,
	newLatch = newLatch,
	latch = latch,
	groundFrame = groundFrame,
	addTaper = Core.addTaper,
	placeTaper = placeTaper,
	hideTaper = hideTaper,
	color3 = color3,
	buildEmitters = buildEmitters,
	setRate = setRate,
	emitLate = emitLate,
	screenImpact = screenImpact,
	newImpact = newImpact,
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
