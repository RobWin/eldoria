--!strict
-- The 13 catalogue spell visuals (client presentation only, VISUAL ONLY: no damage, targeting rule, cost, cooldown,
-- remote or input binding). Data is in SpellCatalog (ids, phases, parameters, budget), the pure maths in
-- SpellLayout, the budget rule in SpellBudget. This module owns no connection, no folder and creates no instance
-- itself: everything goes through SpellFxCore (one registry, one folder, one Heartbeat). It never calls the public
-- SpellFx.play* functions, so stop() ends everything of a spell and nested effects cannot fill the impact cap.
-- Nothing runs on require.
--
--   SpellFxSpells.playSpell(id, context) -> { stop, isActive, hit?, finish? }
--   SpellFxSpells.stopAll()              immediate cleanup of all spell effects
--
-- context (table, every field optional unless the spell needs it):
--   owner     any   budget owner, e.g. a userId; default the local player
--   duration  number  shorter run for spells with a flexible hold phase (never above the catalogue duration)
--   seed      number  seed for the random layout (storm_thread, shard_rain); default time based
-- per spell id (see docs/FX-KIT.md for the table):
--   ember_lance, moon_crescent : from (Tool | CFrame | Vector3), to (Vector3 | CFrame), onArrive? () -> ()
--                                ember_lance only: groundY? number (finite, at or below the target: ground rune rings, scorch, debris floor; without it muzzle sigils, no scorch)
--   storm_thread               : from (Tool | CFrame | Vector3 | BasePart | Model), points { Vector3 | CFrame }
--   shard_rain, thorn_grasp, rime_ring, leaf_wall, silver_pool : center (Vector3 | CFrame | BasePart | Model), radius?
--   prism_ward, bark_mantle    : target (BasePart | Model | Vector3 | CFrame), radius?   -> hit()
--   light_thread               : from, target (Tool | BasePart | Model | Vector3 | CFrame each)
--   dew_blessing               : target (BasePart | Model | Vector3 | CFrame)
--   grove_bloom                : targets { BasePart | Model | Vector3 | CFrame }, radius?
-- Anything unusable (unknown id, NaN, a start beyond the camera distance clamp, a rejected budget request) returns an
-- inert handle and creates nothing. A projectile spell beyond the distance clamp keeps only its timing (onArrive).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Defs = require(Eldoria:WaitForChild("SpellFxDefs"))
local Logic = require(Eldoria:WaitForChild("SpellFxLogic"))
local Catalog = require(Eldoria:WaitForChild("SpellCatalog"))
local Layout = require(Eldoria:WaitForChild("SpellLayout"))
local Core = require(script.Parent:WaitForChild("SpellFxCore"))
local Ember = require(script.Parent:WaitForChild("SpellFxEmber"))

export type Handle = {
	stop: () -> (),
	isActive: () -> boolean,
	hit: (() -> ())?,
	finish: (() -> ())?,
}

type Rgb = Defs.Rgb

type Build = {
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

type Setup = {
	position: Vector3,
	lost: (() -> boolean)?,
	flight: number?, -- projectile spells: seconds of the flexible flight phase
	build: (b: Build) -> (),
}

local V3 = Vector3.new
local NEON = Enum.Material.Neon
local BALL = Enum.PartType.Ball
local BLOCK = Enum.PartType.Block
local CYLINDER = Enum.PartType.Cylinder
local WEDGE = Enum.PartType.Wedge
local PI = math.pi

-- Colours of the non-glowing materials (everything glowing comes from the element palette).
local BARK: Rgb = { r = 0.66, g = 0.46, b = 0.26 }
local BARK_DARK: Rgb = { r = 0.52, g = 0.36, b = 0.2 }
local MOSS: Rgb = { r = 0.36, g = 0.52, b = 0.2 }
local ICE: Rgb = { r = 0.6, g = 0.8, b = 0.95 }
local ICE_PALE: Rgb = { r = 0.78, g = 0.9, b = 0.98 }
local WATER: Rgb = { r = 0.46, g = 0.62, b = 0.78 }
local WATER_CORE: Rgb = { r = 0.68, g = 0.8, b = 0.92 }
local SILVER: Rgb = { r = 0.7, g = 0.76, b = 0.88 }
-- Ground layers sit ONE deliberate lift above the floor: Core.RING_LIFT (0.15). Rings, spikes, vine feet and the pool
-- discs share it; nothing adds a second lift on top.
local GROUND_LIFT = Core.RING_LIFT
local VINE: Rgb = { r = 0.16, g = 0.42, b = 0.16 }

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

-- Burst emitter of an element spec that is fired later (rate 0, no initial burst); `softMin` raises the start
-- transparency so flares stay restrained.
type Late = { emitter: ParticleEmitter, count: number }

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

-- Big burst at the end of a projectile spell: stretched sparks, burst, smoke, shock disc, restrained flash sphere,
-- flat ring and a dimming light. Built hidden up front, fired by fire(), driven by update(secondsSinceFire).
type Burst = { fire: () -> (), update: (since: number) -> () }

local function newBurst(b: Build, at: Vector3, sizeScale: number, countScale: number): Burst
	local entry = b.entry
	local spec = b.el.impact
	local part = Core.addPart(entry, "SpellBurst", CFrame.new(at), V3(2.4, 2.4, 2.4))
	local puffs: { Late } = {}
	for _, key in ipairs({ "flash", "burst", "puff", "sparks", "shock" }) do
		table.insert(puffs, late(b, key, spec[key], part, sizeScale, if key == "flash" then 0.45 else nil))
	end
	local lightState = controlLight(b, part, spec.light, sizeScale)
	local ringSpec = spec.ring
	local ring = Core.addRing(
		entry,
		"BurstRing",
		at + Core.RING_LIFT,
		ringSpec.radius0 * sizeScale,
		ringSpec.width * 0.8,
		ringSpec
	)
	Core.setRingTransparency(ring, 1)
	local flashSpec = spec.flashSphere
	local flash: Part? = if b.calm then nil else Core.addOrb(entry, "BurstFlash", at, flashSpec.color)
	return {
		fire = function()
			for _, puff in ipairs(puffs) do
				fire(b, puff, countScale)
			end
		end,
		update = function(since: number)
			local ball = flash
			if ball ~= nil then
				local u = math.clamp(since / flashSpec.life, 0, 1)
				Core.placeOrb(
					entry,
					ball,
					at,
					Core.lerp(flashSpec.size0, flashSpec.size1, u) * sizeScale * 0.8,
					if u >= 1 then 1 else Core.lerp(0.7, 1, u * u)
				)
			end
			local u = math.clamp(since / ringSpec.life, 0, 1)
			Core.setRingRadius(
				ring,
				Core.lerp(ringSpec.radius0, ringSpec.radius1, 1 - (1 - u) * (1 - u)) * sizeScale
			)
			Core.setRingTransparency(ring, Core.lerp(0.15, 1, u * u))
			lightState.base = spec.light.brightness * 0.8 * Logic.fadeFactor(since, spec.lightFade)
		end,
	}
end

-- Projectile spells (ember_lance, moon_crescent) ---------------------------------------------------------------------

type Flight = {
	start: Vector3,
	current: (() -> Vector3?)?,
	goal: Vector3,
	windup: number,
	flight: number,
	groundY: number?, -- ember_lance only: the ground height of the caller's context (scorch, rune rings, debris floor)
}
type Shape = {
	place: (cf: CFrame, grow: number, now: number, age: number) -> (),
	hide: () -> (),
}

-- Shared body of the two projectile spells: wind-up at the (followed) start, flight, then the burst at the goal.
local function projectileRig(
	b: Build,
	d: Flight,
	makeShape: (b: Build, body: Part) -> Shape,
	burstSize: number,
	burstCount: number,
	trailWidth: number
)
	local entry, el = b.entry, b.el
	local projectile = el.projectile
	local body = Core.addPart(entry, "SpellBody", CFrame.new(d.start), V3(0.8, 0.8, 0.8))
	local shape = makeShape(b, body)
	Core.addEmitter(entry, "Glow", projectile.glow, body, b.rate * 0.6, b.burst, 0.8)
	Core.addEmitter(entry, "Sparks", projectile.sparks, body, b.rate * 0.7, b.burst, 1)
	local trails: { Trail } = {}
	for _, key in ipairs({ "trailOuter", "trailInner" }) do
		local trailSpec: any = table.clone(projectile[key])
		trailSpec.width *= trailWidth
		table.insert(trails, Core.newTrail(body, key, trailSpec, 0, b.trail, entry))
	end
	local bodyLight = controlLight(b, body, projectile.light, 1)
	local gatherPart = Core.addPart(entry, "Gather", CFrame.new(d.start), V3(3.2, 3.2, 3.2))
	local gathers = {
		Core.addEmitter(entry, "GatherMotes", el.charge.motes, gatherPart, b.rate, 0, 1),
		Core.addEmitter(entry, "GatherWisps", el.charge.wisps, gatherPart, b.rate * 0.6, 0, 1),
	}
	local burst = newBurst(b, d.goal, burstSize, burstCount)
	local from = d.start
	local facing = unit(d.goal - d.start, V3(0, 0, -1))
	local arrivedAt: number? = nil
	local gathering = true
	run(b, function(now, age, phase, u)
		if phase == "windup" then
			local tip = if d.current ~= nil then d.current() else nil
			if tip ~= nil then
				from = tip
			end
			facing = unit(d.goal - from, facing)
			entry.position = from
			gatherPart.CFrame = CFrame.new(from)
			local cf = CFrame.lookAt(from, from + facing)
			body.CFrame = cf
			shape.place(cf, Layout.easeOut(u), now, age)
			bodyLight.base = projectile.light.brightness * 0.7 * Layout.easeOut(u)
		elseif phase == "flight" then
			if gathering then
				gathering = false
				for _, emitter in ipairs(gathers) do
					emitter.Rate = 0
				end
			end
			local elapsed = age - d.windup
			local at = v3(Logic.flightPosition(Core.toVec(from), Core.toVec(d.goal), elapsed, d.flight))
			entry.position = at
			local cf = CFrame.lookAt(at, at + facing)
			body.CFrame = cf
			shape.place(cf, 1, now, age)
			bodyLight.base = projectile.light.brightness
		else
			local first = arrivedAt == nil
			if first then
				arrivedAt = now
				shape.hide()
				for _, trail in ipairs(trails) do
					trail.Enabled = false
				end
				bodyLight.base = 0
				entry.position = d.goal
				burst.fire()
			end
			burst.update(now - (arrivedAt :: number))
			if first then
				b.arrive() -- last: the callback may stop() or recast, which destroys this entry's instances
			end
		end
	end)
end

local function prepareProjectile(
	ctx: any,
	spell: any,
	makeShape: (b: Build, body: Part) -> Shape,
	burstSize: number,
	burstCount: number,
	trailWidth: number,
	rig: ((b: Build, d: Flight) -> ())? -- own rig instead of projectileRig (ember_lance)
): Setup?
	local start, current = Core.trackSource(ctx.from)
	local aim = Core.cleanPosition(ctx.to)
	if start == nil or aim == nil then
		return nil
	end
	local p = spell.params
	local target, distance = Logic.clampTarget(Core.toVec(start), Core.toVec(aim), p.maxRange)
	if target == nil then
		return nil
	end
	local flight = Layout.flightSeconds(distance, p.speed, p.minFlight, p.maxRange)
	local d: Flight = {
		start = start,
		current = current,
		goal = Core.fromVec(target),
		windup = spell.phases[1].seconds,
		flight = flight,
		groundY = nil,
	}
	-- Optional ground context: a finite height at or below the goal (no raycast here; the caller knows its ground).
	local ground = ctx.groundY
	if rig ~= nil and type(ground) == "number" and ground == ground and math.abs(ground) < 1e5 then
		if ground <= d.goal.Y + 2 then
			d.groundY = ground
		end
	end
	return {
		position = start,
		lost = nil, -- a bolt in flight does not depend on the tool (the wind-up just stops following it)
		flight = flight,
		build = function(b: Build)
			if rig ~= nil then
				rig(b, d)
			else
				projectileRig(b, d, makeShape, burstSize, burstCount, trailWidth)
			end
		end,
	}
end

-- ember_lance: a long stepped lance of fire with fins, forming slowly, heavy trail, big burst.
local function emberShape(b: Build, _body: Part): Shape
	local entry, pal = b.entry, b.pal
	local p = b.spell.params
	local w, len = p.width, p.length
	local function block(name: string, color: Rgb): Part
		return Core.addSolid(entry, name, BLOCK, NEON, color, CFrame.new(), V3(0.2, 0.2, 0.2))
	end
	local core, shell = block("LanceCore", pal.core), block("LanceShell", pal.glow)
	local tips =
		{ block("LanceTip1", pal.core), block("LanceTip2", pal.core), block("LanceTip3", pal.accent) }
	local finA, finB = block("LanceFinA", pal.accent), block("LanceFinB", pal.accent)
	return {
		place = function(cf: CFrame, grow: number, _now: number, _age: number)
			local l = len * math.max(0.05, grow)
			local g = math.max(0.1, grow)
			Core.placeSolid(entry, core, cf, V3(w * 0.42 * g, w * 0.42 * g, l), 0.15)
			Core.placeSolid(entry, shell, cf * CFrame.new(0, 0, l * 0.05), V3(w * g, w * g, l * 0.85), 0.62)
			local steps = { { 0.62, 0.16, 0.08 }, { 0.36, 0.14, 0.23 }, { 0.16, 0.12, 0.36 } }
			for i, step in ipairs(steps) do
				Core.placeSolid(
					entry,
					tips[i],
					cf * CFrame.new(0, 0, -(l / 2 + l * step[3])),
					V3(w * step[1] * g, w * step[1] * g, l * step[2]),
					0.2
				)
			end
			local back = cf * CFrame.new(0, 0, l / 2 - l * 0.1)
			Core.placeSolid(entry, finA, back, V3(w * 2.2 * g, 0.06, l * 0.18), 0.35)
			Core.placeSolid(entry, finB, back, V3(0.06, w * 2.2 * g, l * 0.18), 0.35)
		end,
		hide = function()
			for _, part in ipairs({ core, shell, tips[1], tips[2], tips[3], finA, finB }) do
				part.Transparency = 1
			end
		end,
	}
end

-- moon_crescent: a silver crescent of blocks lying in the plane that contains the flight axis, convex edge leading, no
-- spin (the catalogue `spin` is unused).
local function crescentShape(b: Build, _body: Part): Shape
	local entry, pal = b.entry, b.pal
	local p = b.spell.params
	local blocks = Layout.crescentBlocks(p.radius, p.arcDegrees, p.blocks, 0.5)
	local parts: { Part } = {}
	for i = 1, #blocks do
		table.insert(
			parts,
			Core.addSolid(
				entry,
				"Crescent" .. i,
				BLOCK,
				NEON,
				if i % 2 == 0 then mix(pal.core, SILVER, 0.5) else mix(pal.glow, SILVER, 0.5),
				CFrame.new(),
				V3(0.2, 0.2, 0.2)
			)
		)
	end
	local halo = Core.addSolid(entry, "CrescentHalo", BALL, NEON, pal.glow, CFrame.new(), V3(0.2, 0.2, 0.2))
	return {
		place = function(cf: CFrame, grow: number, _now: number, _age: number)
			local g = math.max(0.1, grow)
			-- local +Y of the layout (the convex centre of the arc) points along the flight (-Z of cf)
			local turned = cf * CFrame.Angles(-PI / 2, 0, 0)
			for i, block in ipairs(blocks) do
				Core.placeSolid(
					entry,
					parts[i],
					turned
						* CFrame.new(block.x * g, block.y * g - p.radius * 0.4 * g, 0)
						* CFrame.Angles(0, 0, -block.angle),
					V3(block.length * g, block.width * g, 0.28),
					0.45
				)
			end
			Core.placeOrb(entry, halo, cf.Position, 1.4 * g, 0.95)
		end,
		hide = function()
			halo.Transparency = 1
			for _, part in ipairs(parts) do
				part.Transparency = 1
			end
		end,
	}
end

local function prepareEmber(ctx: any, spell: any): Setup?
	-- Its own rig (SpellFxEmber); emberShape and the shared burst stay for moon_crescent's family only.
	return prepareProjectile(ctx, spell, emberShape, 1.8, 1.8, 1.8, Ember.rig)
end

local function prepareCrescent(ctx: any, spell: any): Setup?
	return prepareProjectile(ctx, spell, crescentShape, 0.7, 0.6, 1.8, nil)
end

-- storm_thread --------------------------------------------------------------------------------------------------------

local function prepareStorm(ctx: any, spell: any): Setup?
	local anchor = Core.resolveAnchor(ctx.from, false)
	if anchor == nil or type(ctx.points) ~= "table" then
		return nil
	end
	local p, limits = spell.params, Catalog.limits
	local raw: { Layout.Vec } = {}
	for _, item in ipairs(ctx.points) do
		local at = Core.cleanPosition(item)
		if at ~= nil and (at - anchor.position).Magnitude <= p.reach then
			table.insert(raw, Core.toVec(at))
		end
	end
	local points = Layout.cleanPoints(raw, limits.maxPoints, 0.5)
	if #points == 0 or (v3(points[1]) - anchor.position).Magnitude < limits.minLength * 0.25 then
		return nil
	end
	local path: { Layout.Vec } = { Core.toVec(anchor.position) }
	for _, point in ipairs(points) do
		table.insert(path, point)
	end
	return {
		position = anchor.position,
		lost = anchor.lost,
		build = function(b: Build)
			local entry, pal = b.entry, b.pal
			local legs, segs = #path - 1, p.segmentsPerLeg
			local count = legs * segs
			local host = Core.addPart(entry, "StormAnchor", CFrame.new(anchor.position), V3(0.5, 0.5, 0.5))
			local outer, inner = {}, {}
			for i = 1, count do
				outer[i] = Core.addBeamLine(entry, "Outer" .. i, host, p.width, pal.glow, pal.accent, 0.3)
				inner[i] =
					Core.addBeamLine(entry, "Inner" .. i, host, p.width * 0.36, pal.core, pal.core, 0.05)
			end
			local nodes: { Part } = {}
			local sparks: { Late } = {}
			for i = 1, #path do
				local node = Core.addSolid(
					entry,
					"Node" .. i,
					BALL,
					NEON,
					pal.core,
					CFrame.new(v3(path[i])),
					V3(0.2, 0.2, 0.2)
				)
				table.insert(nodes, node)
				table.insert(sparks, late(b, "Sparks", b.el.impact.sparks, node, 0.5, nil))
			end
			local light = controlLight(b, host, b.el.projectile.light, 1.1)
			local interval = p.interval * (if b.calm then 2.5 else 1)
			local jag: { Layout.Vec } = {}
			local lastJitter = -1e9
			local struck = false
			run(b, function(now, _age, phase, u)
				if anchor.current ~= nil then
					local tip = anchor.current()
					if tip ~= nil then
						path[1] = Core.toVec(tip)
						entry.position = tip
					end
				end
				local jittered = now - lastJitter >= interval
				if jittered then
					lastJitter = now
					jag = Layout.jaggedPath(path, segs, p.amplitude, b.rng)
					for i = 1, count do
						local a, c = v3(jag[i]), v3(jag[i + 1])
						outer[i].from.WorldPosition = a
						outer[i].to.WorldPosition = c
						inner[i].from.WorldPosition = a
						inner[i].to.WorldPosition = c
					end
				end
				local shown = if phase == "strike" then Layout.easeOut(u) else 1
				local fade = if phase == "fade" then 1 - Layout.smooth(u) else 1
				local reach = math.ceil(count * shown)
				for i = 1, count do
					local width = if i <= reach then p.width * Layout.taper(i, count) * fade else 0
					outer[i].beam.Width0, outer[i].beam.Width1 = width, width
					inner[i].beam.Width0, inner[i].beam.Width1 = width * 0.36, width * 0.36
				end
				for i, node in ipairs(nodes) do
					local reached = (i - 1) / math.max(1, #nodes - 1) <= shown
					Core.placeOrb(
						entry,
						node,
						v3(jag[(i - 1) * segs + 1] or path[i]),
						if reached then p.nodeSize * fade else 0.05,
						if reached then 0.35 else 1
					)
				end
				if phase ~= "strike" and not struck then
					struck = true
					for _, puff in ipairs(sparks) do
						fire(b, puff, 0.35)
					end
				end
				light.base = 1.5 * shown * fade
			end)
		end,
	}
end

-- shard_rain ----------------------------------------------------------------------------------------------------------

local function prepareShardRain(ctx: any, spell: any): Setup?
	local anchor = Core.resolveAnchor(ctx.center, true)
	if anchor == nil then
		return nil
	end
	local p = spell.params
	local radius = Logic.sanitize(ctx.radius, p.minRadius, p.maxRadius, p.radius)
	return {
		position = anchor.position,
		lost = anchor.lost,
		build = function(b: Build)
			local entry, el = b.entry, b.el
			local ground = anchor.position
			local host =
				Core.addPart(entry, "ShardField", CFrame.new(ground), V3(radius * 2, 0.4, radius * 2))
			local fall = b.spans[2]
			local shards = Layout.shardSchedule(
				p.shards,
				radius,
				math.max(0.1, fall.finish - fall.start - p.fallTime),
				b.rng
			)
			local parts: { Part } = {}
			local impacts: { Late } = {}
			for i = 1, #shards do
				local shard = Core.addSolid(
					entry,
					"Shard" .. i,
					WEDGE,
					Enum.Material.Ice,
					if i % 3 == 0 then ICE_PALE else ICE,
					CFrame.new(),
					V3(0.2, 0.2, 0.2)
				)
				table.insert(parts, shard)
				table.insert(impacts, late(b, "Impact", el.impact.sparks, shard, 0.45, nil))
			end
			local ringSpec = el.aura.rings.outer
			local ring =
				Core.addRing(entry, "Telegraph", ground + Core.RING_LIFT, radius * 0.3, 0.4, ringSpec)
			local inner = Core.addRing(
				entry,
				"TelegraphInner",
				ground + Core.RING_LIFT,
				radius * 0.2,
				0.25,
				el.aura.rings.inner
			)
			Core.addEmitter(
				entry,
				"Mist",
				el.aura.ground,
				host,
				b.rate * Logic.areaRateScale(radius, Defs.area.refRadius, "area"),
				0,
				radius / Defs.area.refRadius
			)
			local light = controlLight(b, host, el.aura.light, radius / Defs.area.refRadius)
			local landed: { [number]: boolean } = {}
			run(b, function(_now, age, phase, u)
				local telegraph = if phase == "telegraph" then Layout.easeOut(u) else 1
				local gone = if phase == "melt" then Layout.smooth(u) else 0
				local r = Core.lerp(0.3, 1, telegraph) * radius
				Core.setRingRadius(ring, r)
				Core.setRingRadius(inner, r * 0.66)
				Core.setRingTransparency(ring, Core.lerp(0.45 - 0.35 * telegraph, 1, gone))
				Core.setRingTransparency(inner, Core.lerp(0.6, 1, math.max(gone, 1 - telegraph)))
				ring.part.CFrame = CFrame.new(ground + Core.RING_LIFT) * CFrame.Angles(0, age * 0.5, 0)
				light.base = el.aura.light.brightness * 0.8 * (1 - gone) * (0.4 + 0.6 * telegraph)
				local tf = if phase == "telegraph" then -1 else age - fall.start
				for i, shard in ipairs(shards) do
					local part = parts[i]
					local height = Layout.shardHeight(tf, shard.landAt, p.fallTime, p.height)
					if height == nil then
						part.Transparency = 1
					else
						if height <= 0 and not landed[i] then
							landed[i] = true
							fire(b, impacts[i], 1)
						end
						local sunk = if height <= 0 then 0.35 else 0
						local len = p.length * (1 - 0.7 * gone)
						-- a wedge turned upside down: the point faces the ground
						local cf = CFrame.new(
							ground + GROUND_LIFT + V3(shard.x, height + len * (0.5 - sunk), shard.z)
						) * CFrame.Angles(0, shard.spin, 0) * CFrame.Angles(
							shard.tilt,
							0,
							shard.tilt * 0.6
						) * CFrame.Angles(0, 0, PI)
						Core.placeSolid(
							entry,
							part,
							cf,
							V3(0.18 * (1 - 0.6 * gone), len, 0.42 * (1 - 0.6 * gone)),
							0.3 + 0.7 * gone
						)
					end
				end
			end)
		end,
	}
end

-- thorn_grasp ---------------------------------------------------------------------------------------------------------

local function prepareThornGrasp(ctx: any, spell: any): Setup?
	local anchor = Core.resolveAnchor(ctx.center, true)
	if anchor == nil then
		return nil
	end
	local p = spell.params
	local radius = Logic.sanitize(ctx.radius, p.minRadius, p.maxRadius, p.radius)
	return {
		position = anchor.position,
		lost = anchor.lost,
		build = function(b: Build)
			local entry, pal, el = b.entry, b.pal, b.el
			local ground = anchor.position
			local segCount = 4
			local vines = {}
			local dust: { Late } = {}
			for v = 1, p.vines do
				local angle = (v - 1) * 2 * PI / p.vines
				local segments =
					Layout.vineSegments(segCount, p.height * (0.8 + 0.4 * ((v * 0.37) % 1)), 0.45)
				local parts: { Part } = {}
				local thorns: { Part } = {}
				for s = 1, segCount do
					table.insert(
						parts,
						Core.addSolid(
							entry,
							"Vine" .. v .. "_" .. s,
							BLOCK,
							Enum.Material.Grass,
							mix(VINE, pal.deep, (s - 1) / 6),
							CFrame.new(),
							V3(0.2, 0.2, 0.2)
						)
					)
					if s % 2 == 1 then
						table.insert(
							thorns,
							Core.addSolid(
								entry,
								"Thorn" .. v .. "_" .. s,
								BLOCK,
								NEON,
								pal.accent,
								CFrame.new(),
								V3(0.1, 0.1, 0.1)
							)
						)
					end
				end
				table.insert(dust, late(b, "Soil", el.impact.puff, parts[1], 0.45, 0.2))
				table.insert(vines, { angle = angle, segments = segments, parts = parts, thorns = thorns })
			end
			local host =
				Core.addPart(entry, "ThornField", CFrame.new(ground), V3(radius * 2, 0.4, radius * 2))
			Core.addEmitter(
				entry,
				"Motes",
				el.aura.motes,
				host,
				b.rate * 0.5 * Logic.areaRateScale(radius, Defs.area.refRadius, "area"),
				0,
				1
			)
			local light = controlLight(b, host, el.aura.light, radius / Defs.area.refRadius)
			local erupted: { [number]: boolean } = {}
			run(b, function(now, _age, phase, u)
				local gm = if phase == "erupt" then u elseif phase == "hold" then 1 else 1 - Layout.smooth(u)
				light.base = el.aura.light.brightness * 0.6 * gm
				for v, vine in ipairs(vines) do
					local g = if phase == "erupt"
						then Layout.staggered(u, v, #vines, 0.5)
						elseif phase == "hold" then 1
						else 1 - Layout.staggered(u, v, #vines, 0.4)
					if g > 0.05 and not erupted[v] then
						erupted[v] = true
						fire(b, dust[v], 0.6)
					end
					local outward = V3(math.cos(vine.angle), 0, math.sin(vine.angle))
					local side = V3(-outward.Z, 0, outward.X)
					local base = ground + GROUND_LIFT + outward * radius * 0.65
					local sway = wobble(b, now, v, 0.25) * g
					local function at(x: number, y: number): Vector3
						return base + outward * (x + sway * y * 0.15) + V3(0, y, 0)
					end
					local thornIndex = 0
					for s, segment in ipairs(vine.segments) do
						local part = vine.parts[s]
						local f = Layout.segmentGrowth(g, s, #vine.segments)
						if f <= 0.02 then
							part.Transparency = 1
						else
							local p0 = at(segment.x0, segment.y0)
							local p1 = p0 + (at(segment.x1, segment.y1) - p0) * f
							Core.placeSolid(
								entry,
								part,
								CFrame.lookAt((p0 + p1) / 2, p1),
								V3(segment.width, segment.width, math.max(0.05, segment.length * f)),
								0
							)
						end
						if s % 2 == 1 then
							thornIndex += 1
							local thorn = vine.thorns[thornIndex]
							if f < 1 then
								thorn.Transparency = 1
							else
								local mid = (at(segment.x0, segment.y0) + at(segment.x1, segment.y1)) / 2
								local dir = side * (if thornIndex % 2 == 0 then 1 else -1)
								Core.placeSolid(
									entry,
									thorn,
									CFrame.lookAt(mid + dir * 0.18, mid + dir * 0.9 + V3(0, 0.2, 0)),
									V3(0.12, 0.12, 0.7),
									0.1
								)
							end
						end
					end
				end
			end)
		end,
	}
end

-- prism_ward and bark_mantle: plates orbiting a target ------------------------------------------------------------------

-- target + radius shared by the two shields.
local function prepareShield(
	ctx: any,
	spell: any,
	build: (b: Build, anchor: Core.Anchor, radius: number) -> ()
): Setup?
	local anchor = Core.resolveAnchor(ctx.target, false)
	if anchor == nil then
		return nil
	end
	local p = spell.params
	local radius = Logic.sanitize(ctx.radius, p.minRadius, p.maxRadius, p.radius)
	return {
		position = anchor.position,
		lost = anchor.lost,
		build = function(b: Build)
			build(b, anchor, radius)
		end,
	}
end

local function followPosition(anchor: Core.Anchor, entry: Core.Entry?): () -> Vector3
	local last = anchor.position
	return function(): Vector3
		if anchor.current ~= nil then
			local at = anchor.current()
			if at ~= nil then
				last = at
			end
		end
		if entry ~= nil then
			entry.position = last
		end
		return last
	end
end

local function buildPrismWard(b: Build, anchor: Core.Anchor, radius: number)
	local entry, pal, el = b.entry, b.pal, b.el
	local p = b.spell.params
	local where = followPosition(anchor, entry)
	local host = Core.addPart(entry, "WardCenter", CFrame.new(anchor.position), V3(0.5, 0.5, 0.5))
	local panes: { Part } = {}
	for i = 1, p.panes do
		table.insert(
			panes,
			Core.addSolid(
				entry,
				"Pane" .. i,
				BLOCK,
				NEON,
				if i % 2 == 0 then pal.glow else pal.accent,
				CFrame.new(),
				V3(0.2, 0.2, 0.2)
			)
		)
	end
	local sparks = late(b, "Break", el.impact.sparks, host, 0.7, 0.2)
	local flare = late(b, "HitSparkle", el.impact.burst, host, 0.5, 0.2)
	local light = controlLight(b, host, el.aura.light, 0.5)
	local broke = false
	local hitSeen = -1e9
	run(b, function(now, _age, phase, u)
		local center = where()
		host.CFrame = CFrame.new(center)
		local flash = recentFlash(b, now, 0.4)
		if b.hitAt ~= hitSeen then
			hitSeen = b.hitAt
			fire(b, flare, 1)
		end
		light.base = el.aura.light.brightness
			* (if phase == "break" then 0.6 * (1 - u) else 0.45 + 0.9 * flash)
		if phase == "break" and not broke then
			broke = true
			fire(b, sparks, 1)
		end
		local formU = if phase == "form" then u else 1
		local time = now - entry.startedAt
		for i, pane in ipairs(panes) do
			local offset, angle = Layout.orbitPane(i, #panes, time, radius, p.speed * b.motion, formU)
			local motion, spin, fade = Vector3.zero, 0, 0
			if phase == "break" then
				local m, s, f = Layout.breakMotion(i, #panes, u, radius * 1.6)
				motion, spin, fade = v3(m), s, f
			end
			local pos = center + v3(offset) + motion
			local facing = CFrame.lookAt(pos, pos + V3(math.cos(angle), 0, math.sin(angle)))
			local tilt = (if i % 2 == 0 then 0.28 else -0.22) + spin
			local grow = (0.35 + 0.65 * Layout.easeOut(formU)) * (1 + 0.1 * flash)
			local transparency = Core.lerp(0.55 - 0.28 * flash, 1, fade)
			if phase == "form" then
				transparency = Core.lerp(1, transparency, Layout.smooth(u))
			end
			Core.placeSolid(
				entry,
				pane,
				facing * CFrame.Angles(tilt, 0, tilt * 0.5),
				V3(1.5 * grow, 2.1 * grow, 0.08),
				transparency
			)
		end
	end)
end

local function buildBarkMantle(b: Build, anchor: Core.Anchor, radius: number)
	local entry, pal, el = b.entry, b.pal, b.el
	local p = b.spell.params
	local where = followPosition(anchor, entry)
	local host = Core.addPart(entry, "MantleCenter", CFrame.new(anchor.position), V3(0.5, 0.5, 0.5))
	local plates: { Part } = {}
	local sap: { Part } = {}
	for i = 1, p.plates do
		table.insert(
			plates,
			Core.addSolid(
				entry,
				"Plate" .. i,
				BLOCK,
				Enum.Material.Wood,
				if i % 3 == 0 then MOSS elseif i % 2 == 0 then BARK else BARK_DARK,
				CFrame.new(),
				V3(0.2, 0.2, 0.2)
			)
		)
		table.insert(
			sap,
			Core.addSolid(entry, "Sap" .. i, BALL, NEON, pal.accent, CFrame.new(), V3(0.2, 0.2, 0.2))
		)
	end
	local leaves = late(b, "Leaves", el.aura.motes, host, 0.9, 0.1)
	local dustBreak = late(b, "BreakDust", el.impact.puff, host, 0.5, 0.35)
	local light = controlLight(b, host, el.aura.light, 0.4)
	local broke = false
	local hitSeen = -1e9
	run(b, function(now, _age, phase, u)
		local center = where()
		host.CFrame = CFrame.new(center)
		local flash = recentFlash(b, now, 0.35)
		if b.hitAt ~= hitSeen then
			hitSeen = b.hitAt
			leaves.emitter:Emit(8)
		end
		if phase == "break" and not broke then
			broke = true
			fire(b, dustBreak, 1)
		end
		light.base = el.aura.light.brightness * 0.35 * (if phase == "break" then 1 - u else 1)
		local growU = if phase == "grow" then Layout.easeOut(u) else 1
		local time = now - entry.startedAt
		for i = 1, #plates do
			local offset, angle = Layout.orbitPane(
				i,
				#plates,
				time,
				radius * (0.3 + 0.7 * growU) + 0.35 * flash,
				p.speed * b.motion,
				1
			)
			local motion, fade = Vector3.zero, 0
			local drop = (1 - growU) * -1.5
			if phase == "break" then
				local m, _spin, f = Layout.breakMotion(i, #plates, u, radius * 0.9)
				motion, fade = v3(m) + V3(0, -u * u * 1.4, 0), f
			end
			-- the plates ride from the waist up to the shoulders (the anchor sits at hip height)
			local pos = center + V3(offset.x, offset.y * 0.8 + 0.9 + drop, offset.z) + motion
			local face = CFrame.lookAt(pos, pos + V3(math.cos(angle), 0, math.sin(angle)))
			local roll = (if i % 2 == 0 then 0.2 else -0.15) + fade * 1.4
			local transparency = if phase == "grow" then Core.lerp(1, 0, Layout.smooth(u)) else fade
			Core.placeSolid(
				entry,
				plates[i],
				face * CFrame.Angles(0.12, 0, roll),
				V3(1.15, 1.6, 0.36),
				transparency
			)
			Core.placeOrb(
				entry,
				sap[i],
				(face * CFrame.new(0, 0.15, -0.22)).Position,
				0.2 * (1 + flash),
				Core.lerp(0.25, 1, fade)
			)
		end
	end)
end

-- rime_ring -----------------------------------------------------------------------------------------------------------

local function prepareRimeRing(ctx: any, spell: any): Setup?
	local anchor = Core.resolveAnchor(ctx.center, true)
	if anchor == nil then
		return nil
	end
	local p = spell.params
	local radius = Logic.sanitize(ctx.radius, p.minRadius, p.maxRadius, p.radius)
	return {
		position = anchor.position,
		lost = anchor.lost,
		build = function(b: Build)
			local entry, el = b.entry, b.el
			local ground = anchor.position
			local host = Core.addPart(entry, "RimeField", CFrame.new(ground), V3(radius * 2, 0.4, radius * 2))
			local ring = Core.addRing(
				entry,
				"RimeRing",
				ground + Core.RING_LIFT,
				radius * 0.1,
				0.55,
				el.aura.rings.outer
			)
			local inner = Core.addRing(
				entry,
				"RimeInner",
				ground + Core.RING_LIFT,
				radius * 0.1,
				0.3,
				el.aura.rings.inner
			)
			local spikes: { Part } = {}
			for i = 1, p.spikes do
				table.insert(
					spikes,
					Core.addSolid(
						entry,
						"Spike" .. i,
						WEDGE,
						Enum.Material.Ice,
						if i % 2 == 0 then ICE_PALE else ICE,
						CFrame.new(),
						V3(0.2, 0.2, 0.2)
					)
				)
			end
			local frost = late(b, "Frost", el.impact.shock, host, radius / 8, nil)
			local mist = Core.addEmitter(
				entry,
				"Mist",
				el.aura.ground,
				host,
				b.rate * Logic.areaRateScale(radius, Defs.area.refRadius, "area"),
				0,
				radius / Defs.area.refRadius
			)
			local light = controlLight(b, host, el.aura.light, radius / Defs.area.refRadius)
			local fired = false
			run(b, function(_now, age, phase, u)
				local grow = if phase == "expand" then Layout.easeOut(u) else 1
				local gone = if phase == "fade" then Layout.smooth(u) else 0
				if not fired then
					fired = true
					fire(b, frost, 1.2)
				end
				mist.Rate = if phase == "fade" then 0 else mist.Rate
				local r = radius * grow
				Core.setRingRadius(ring, math.max(0.2, r))
				Core.setRingRadius(inner, math.max(0.2, r * 0.7))
				Core.setRingTransparency(ring, Core.lerp(0.05, 1, gone))
				Core.setRingTransparency(inner, Core.lerp(0.3, 1, gone))
				ring.part.CFrame = CFrame.new(ground + Core.RING_LIFT)
					* CFrame.Angles(0, age * 0.2 * b.motion, 0)
				inner.part.CFrame = CFrame.new(ground + Core.RING_LIFT)
					* CFrame.Angles(0, -age * 0.35 * b.motion, 0)
				light.base = el.aura.light.brightness * 0.8 * (1 - gone) * (0.3 + 0.7 * grow)
				for i, spike in ipairs(spikes) do
					local angle = (i - 1) * 2 * PI / #spikes + age * 0.2 * b.motion
					local height = (1.3 + 1.1 * ((i * 0.47) % 1)) * grow * (1 - 0.85 * gone)
					local pos = ground
						+ GROUND_LIFT
						+ V3(math.cos(angle) * r, height / 2, math.sin(angle) * r)
					-- an upright wedge (local +Y stays up, the point is at the top), leaning a little outward
					local cf = CFrame.new(pos) * CFrame.Angles(0, -angle, 0) * CFrame.Angles(0, 0, -0.18)
					Core.placeSolid(
						entry,
						spike,
						cf,
						V3(0.4, math.max(0.1, height), 0.3),
						Core.lerp(0.25, 1, gone)
					)
				end
			end)
		end,
	}
end

-- leaf_wall -----------------------------------------------------------------------------------------------------------

local function prepareLeafWall(ctx: any, spell: any): Setup?
	local anchor = Core.resolveAnchor(ctx.center, true)
	if anchor == nil then
		return nil
	end
	local p = spell.params
	local radius = Logic.sanitize(ctx.radius, p.minRadius, p.maxRadius, p.radius)
	return {
		position = anchor.position,
		lost = anchor.lost,
		build = function(b: Build)
			local entry, pal, el = b.entry, b.pal, b.el
			local where = followPosition(anchor, entry)
			local host =
				Core.addPart(entry, "LeafField", CFrame.new(anchor.position), V3(radius * 2, 0.4, radius * 2))
			local leaves: { Part } = {}
			for i = 1, p.leaves do
				local color = mix(pal.glow, pal.accent, ((i * 0.31) % 1))
				table.insert(
					leaves,
					Core.addSolid(
						entry,
						"Leaf" .. i,
						BLOCK,
						NEON,
						mix(color, pal.deep, 0.25),
						CFrame.new(),
						V3(0.2, 0.2, 0.2)
					)
				)
			end
			local base = Core.addRing(
				entry,
				"WallBase",
				anchor.position + Core.RING_LIFT,
				radius,
				0.3,
				el.aura.rings.outer
			)
			Core.addEmitter(
				entry,
				"Motes",
				el.aura.motes,
				host,
				b.rate * 0.6 * Logic.areaRateScale(radius, Defs.area.refRadius, "area"),
				0,
				1
			)
			local light = controlLight(b, host, el.aura.light, radius / Defs.area.refRadius)
			run(b, function(_now, age, phase, u)
				local center = where()
				host.CFrame = CFrame.new(center)
				base.part.CFrame = CFrame.new(center + Core.RING_LIFT)
				local risen = if phase == "rise" then Layout.easeOut(u) else 1
				local gone = if phase == "fade" then Layout.smooth(u) else 0
				Core.setRingTransparency(base, Core.lerp(0.3, 1, math.max(gone, 1 - risen)))
				light.base = el.aura.light.brightness * 0.5 * (1 - gone) * risen
				for i, leaf in ipairs(leaves) do
					local pos, angle, roll =
						Layout.leafState(i, #leaves, age, radius, p.height, p.speed * b.motion, risen)
					local cf = CFrame.new(center + v3(pos))
						* CFrame.Angles(0, -angle + PI / 2, 0)
						* CFrame.Angles(roll * 0.4 * b.motion, 0, 0.5 * math.sin(roll * b.motion))
					Core.placeSolid(entry, leaf, cf, V3(0.75, 0.05, 0.4), Core.lerp(0.3, 1, gone))
				end
			end)
		end,
	}
end

-- light_thread --------------------------------------------------------------------------------------------------------

local function prepareLightThread(ctx: any, spell: any): Setup?
	local from = Core.resolveAnchor(ctx.from, false)
	local to = Core.resolveAnchor(ctx.target, false)
	if from == nil or to == nil then
		return nil
	end
	local p, limits = spell.params, Catalog.limits
	local distance = (to.position - from.position).Magnitude
	if distance < limits.minLength or distance > p.maxRange then
		return nil
	end
	return {
		position = from.position,
		lost = function()
			return (from.lost ~= nil and from.lost()) or (to.lost ~= nil and to.lost())
		end,
		build = function(b: Build)
			local entry, pal, el = b.entry, b.pal, b.el
			local a, c = followPosition(from, entry), followPosition(to, nil)
			local host = Core.addPart(entry, "ThreadAnchor", CFrame.new(from.position), V3(0.5, 0.5, 0.5))
			local soft = Core.addBeamLine(entry, "Soft", host, p.width * 2.2, pal.glow, pal.core, 0.72)
			local core = Core.addBeamLine(entry, "Core", host, p.width * 0.55, pal.core, pal.accent, 0.12)
			for _, line in ipairs({ soft, core }) do
				line.beam.Segments = 14
			end
			local motes: { Part } = {}
			for i = 1, p.motes do
				table.insert(
					motes,
					Core.addSolid(entry, "Mote" .. i, BALL, NEON, pal.core, CFrame.new(), V3(0.2, 0.2, 0.2))
				)
			end
			local glow = Core.addPart(entry, "AllyGlow", CFrame.new(to.position), V3(2, 0.4, 2))
			Core.addEmitter(entry, "AllyMotes", el.aura.motes, glow, b.rate * 0.35, 0, 0.5)
			local light = controlLight(b, glow, el.aura.light, 0.4)
			local ended = false
			run(b, function(now, age, phase, u)
				local p0, p1 = a(), c()
				if (p1 - p0).Magnitude > p.maxRange * 1.4 and not ended then
					ended = true
					entry.expiresAt = math.min(entry.expiresAt, now + 0.2)
				end
				local reach = if phase == "connect" then Layout.easeOut(u) else 1
				local retreat = if phase == "release" then Layout.smooth(u) else 0
				local s, e = p0:Lerp(p1, retreat), p0:Lerp(p1, reach)
				soft.from.WorldPosition, soft.to.WorldPosition = s, e
				core.from.WorldPosition, core.to.WorldPosition = s, e
				local sway = (if b.calm then 0.4 else 1.2 + 0.5 * math.sin(age * 2.3)) * (1 - retreat)
				for _, line in ipairs({ soft, core }) do
					line.beam.CurveSize0, line.beam.CurveSize1 = sway, -sway
				end
				local width = (1 + 0.12 * math.sin(age * 5 * b.motion)) * (1 - retreat)
				soft.beam.Width0, soft.beam.Width1 = p.width * 2.2 * width, p.width * 2.2 * width
				core.beam.Width0, core.beam.Width1 = p.width * 0.55 * width, p.width * 0.55 * width
				glow.CFrame = CFrame.new(p1 - V3(0, 1.4, 0))
				for i, mote in ipairs(motes) do
					local t = (age * 0.55 * b.motion + (i - 1) / #motes) % 1
					local pos = s:Lerp(e, t)
						+ V3(0, math.sin(t * PI) * sway * 0.6 + 0.1 * math.sin(age * 4 + i), 0)
					Core.placeOrb(entry, mote, pos, 0.24, if phase == "release" and u > 0.6 then 1 else 0.2)
				end
				light.base = el.aura.light.brightness * 0.5 * reach * (1 - retreat)
			end)
		end,
	}
end

-- dew_blessing --------------------------------------------------------------------------------------------------------

local function prepareDewBlessing(ctx: any, spell: any): Setup?
	local anchor = Core.resolveAnchor(ctx.target, true)
	if anchor == nil then
		return nil
	end
	local p = spell.params
	return {
		position = anchor.position,
		lost = anchor.lost,
		build = function(b: Build)
			local entry, pal, el = b.entry, b.pal, b.el
			local where = followPosition(anchor, entry)
			local host = Core.addPart(
				entry,
				"DewCenter",
				CFrame.new(anchor.position),
				V3(p.radius * 2, 0.4, p.radius * 2)
			)
			local drops: { Part } = {}
			for i = 1, p.drops do
				table.insert(
					drops,
					Core.addSolid(
						entry,
						"Drop" .. i,
						BALL,
						NEON,
						if i % 3 == 0 then pal.core else pal.accent,
						CFrame.new(),
						V3(0.2, 0.2, 0.2)
					)
				)
			end
			local ring = Core.addRing(
				entry,
				"DewRing",
				anchor.position + Core.RING_LIFT,
				p.radius,
				0.22,
				el.aura.rings.inner
			)
			local mote = Core.addEmitter(entry, "Motes", el.aura.motes, host, b.rate * 0.3, 0, 0.45)
			local light = controlLight(b, host, el.aura.light, 0.35)
			local baseRate = mote.Rate
			run(b, function(_now, age, phase, u)
				local center = where()
				host.CFrame = CFrame.new(center)
				ring.part.CFrame = CFrame.new(center + Core.RING_LIFT)
					* CFrame.Angles(0, age * 0.6 * b.motion, 0)
				local active = if phase == "begin" then u elseif phase == "hold" then 1 else 1 - u
				Core.setRingRadius(
					ring,
					p.radius * (0.4 + 0.6 * Layout.easeOut(if phase == "begin" then u else 1))
				)
				Core.setRingTransparency(ring, Core.lerp(0.55, 1, if phase == "end" then u else 0))
				mote.Rate = baseRate * active
				light.base = el.aura.light.brightness * 0.35 * active
				for i, drop in ipairs(drops) do
					if (i - 1) / #drops > active then
						drop.Transparency = 1
					else
						local pos, scale =
							Layout.dropState(i, #drops, age * b.motion, p.life, p.height, p.radius)
						Core.placeSolid(
							entry,
							drop,
							CFrame.new(center + v3(pos)),
							V3(0.42 * scale, 0.42 * scale, 0.42 * scale), -- a Ball renders at its smallest axis
							0.1
						)
					end
				end
			end)
		end,
	}
end

-- silver_pool ---------------------------------------------------------------------------------------------------------

local function buildSilverPool(b: Build, anchor: Core.Anchor, radius: number)
	local entry, pal, el = b.entry, b.pal, b.el
	local p = b.spell.params
	local where = followPosition(anchor, entry)
	local ground = anchor.position
	local host = Core.addPart(entry, "PoolField", CFrame.new(ground), V3(radius * 2, 0.4, radius * 2))
	local flat = CFrame.Angles(0, 0, PI / 2) -- a Cylinder part stands on its X axis; lay it down
	local water = Enum.Material.Glass -- lit, not glowing: calm water instead of a bright slab
	local disc = Core.addSolid(
		entry,
		"PoolDisc",
		CYLINDER,
		water,
		mix(pal.glow, WATER, 0.6),
		CFrame.new(ground) * flat,
		V3(0.1, 1, 1)
	)
	local core = Core.addSolid(
		entry,
		"PoolCore",
		CYLINDER,
		water,
		mix(pal.core, WATER_CORE, 0.6),
		CFrame.new(ground) * flat,
		V3(0.1, 1, 1)
	)
	local rim = Core.addRing(entry, "PoolRim", ground + Core.RING_LIFT, radius, 0.35, el.aura.rings.outer)
	local rippleA =
		Core.addRing(entry, "RippleA", ground + Core.RING_LIFT, radius * 0.2, 0.22, el.aura.rings.inner)
	local rippleB =
		Core.addRing(entry, "RippleB", ground + Core.RING_LIFT, radius * 0.2, 0.22, el.aura.rings.inner)
	local hitRing =
		Core.addRing(entry, "HitRipple", ground + Core.RING_LIFT, radius * 0.2, 0.4, el.aura.rings.outer)
	Core.setRingTransparency(hitRing, 1)
	local motes = Core.addEmitter(
		entry,
		"Motes",
		el.aura.motes,
		host,
		b.rate * 0.7 * Logic.areaRateScale(radius, Defs.area.refRadius, "area"),
		0,
		1
	)
	local baseRate = motes.Rate
	local light = controlLight(b, host, el.aura.light, radius / Defs.area.refRadius)
	local hitSeen = -1e9
	local hitStart = -1e9
	run(b, function(now, age, phase, u)
		local center = where()
		local lift = center + Core.RING_LIFT
		host.CFrame = CFrame.new(center)
		local fill = if phase == "fill" then Layout.easeOut(u) else 1
		local drain = if phase == "drain" then Layout.smooth(u) else 0
		local size = radius * 2 * math.max(0.02, fill * (1 - 0.6 * drain))
		local flash = recentFlash(b, now, 0.5)
		if b.hitAt ~= hitSeen then
			hitSeen = b.hitAt
			hitStart = now
		end
		Core.placeSolid(
			entry,
			disc,
			CFrame.new(center + V3(0, GROUND_LIFT.Y - 0.05, 0)) * flat,
			V3(0.1, size, size),
			Core.lerp(0.55 - 0.15 * flash, 1, drain)
		)
		Core.placeSolid(
			entry,
			core,
			CFrame.new(center + V3(0, GROUND_LIFT.Y - 0.01, 0)) * flat,
			V3(0.1, size * 0.6, size * 0.6),
			Core.lerp(0.7 - 0.12 * flash, 1, drain)
		)
		rim.part.CFrame = CFrame.new(lift)
		Core.setRingRadius(rim, math.max(0.2, radius * fill * (1 - 0.6 * drain)))
		Core.setRingTransparency(rim, Core.lerp(0.5, 1, drain)) -- a soft rim
		local first, second = Layout.ripples(age * b.motion, p.ripplePeriod)
		for i, ripple in ipairs({ rippleA, rippleB }) do
			local t = if i == 1 then first else second
			ripple.part.CFrame = CFrame.new(lift)
			Core.setRingRadius(ripple, math.max(0.2, radius * (0.15 + 0.8 * t) * fill))
			Core.setRingTransparency(ripple, Core.lerp(0.55, 1, math.max(t, drain)))
		end
		local since = now - hitStart
		hitRing.part.CFrame = CFrame.new(lift)
		if since >= 0 and since < 0.7 then
			Core.setRingRadius(hitRing, radius * (0.1 + 0.9 * (since / 0.7)))
			Core.setRingTransparency(hitRing, Core.lerp(0.1, 1, since / 0.7))
		else
			Core.setRingTransparency(hitRing, 1)
		end
		motes.Rate = baseRate * (1 - drain) * fill
		light.base = el.aura.light.brightness * 0.25 * fill * (1 - drain) * (1 + 0.4 * flash)
	end)
end

local function prepareSilverPool(ctx: any, spell: any): Setup?
	local anchor = Core.resolveAnchor(ctx.center, true)
	if anchor == nil then
		return nil
	end
	local p = spell.params
	local radius = Logic.sanitize(ctx.radius, p.minRadius, p.maxRadius, p.radius)
	return {
		position = anchor.position,
		lost = anchor.lost,
		build = function(b: Build)
			buildSilverPool(b, anchor, radius)
		end,
	}
end

-- grove_bloom ---------------------------------------------------------------------------------------------------------

local function prepareGroveBloom(ctx: any, spell: any): Setup?
	if type(ctx.targets) ~= "table" then
		return nil
	end
	local p, limits = spell.params, Catalog.limits
	local anchors: { Core.Anchor } = {}
	for _, item in ipairs(ctx.targets) do
		if #anchors >= limits.maxTargets then
			break
		end
		local anchor = Core.resolveAnchor(item, true)
		if anchor ~= nil then
			table.insert(anchors, anchor)
		end
	end
	if #anchors == 0 then
		return nil
	end
	local radius = Logic.sanitize(ctx.radius, 1.2, 5, p.radius)
	local first = anchors[1]
	return {
		position = first.position,
		lost = function()
			for _, anchor in ipairs(anchors) do
				if anchor.lost == nil or not anchor.lost() then
					return false
				end
			end
			return true
		end,
		build = function(b: Build)
			local entry, pal, el = b.entry, b.pal, b.el
			local allies = {}
			for index, anchor in ipairs(anchors) do
				local where = followPosition(anchor, nil)
				local ring = Core.addRing(
					entry,
					"BloomRing" .. index,
					anchor.position + Core.RING_LIFT,
					radius * 0.3,
					0.28,
					el.aura.rings.outer
				)
				local petals: { Part } = {}
				for i = 1, p.petals do
					table.insert(
						petals,
						Core.addSolid(
							entry,
							"Petal" .. index .. "_" .. i,
							BLOCK,
							NEON,
							if i % 2 == 0 then pal.accent else pal.core,
							CFrame.new(),
							V3(0.2, 0.2, 0.2)
						)
					)
				end
				local rise: { Part } = {}
				for i = 1, p.motes do
					table.insert(
						rise,
						Core.addSolid(
							entry,
							"BloomMote" .. index .. "_" .. i,
							BALL,
							NEON,
							pal.core,
							CFrame.new(),
							V3(0.2, 0.2, 0.2)
						)
					)
				end
				table.insert(allies, { where = where, ring = ring, petals = petals, motes = rise })
			end
			local lightHost = Core.addPart(entry, "BloomLight", CFrame.new(first.position), V3(0.5, 0.5, 0.5))
			local light = controlLight(b, lightHost, el.aura.light, 0.4)
			run(b, function(_now, age, phase, u)
				local open = if phase == "open" then Layout.easeOut(u) else 1
				local close = if phase == "close" then Layout.smooth(u) else 0
				for index, ally in ipairs(allies) do
					local center = ally.where()
					if index == 1 then
						entry.position = center
						lightHost.CFrame = CFrame.new(center + V3(0, 1, 0))
					end
					ally.ring.part.CFrame = CFrame.new(center + Core.RING_LIFT)
						* CFrame.Angles(0, age * 0.5 * b.motion, 0)
					Core.setRingRadius(
						ally.ring,
						math.max(0.2, radius * (0.3 + 0.7 * open) * (1 - 0.5 * close))
					)
					Core.setRingTransparency(ally.ring, Core.lerp(0.2, 1, close))
					local tilt = Core.lerp(1.35, 0.3, open) + close * 0.9
					for i, petal in ipairs(ally.petals) do
						local angle = (i - 1) * 2 * PI / #ally.petals + age * 0.3 * b.motion
						local pos = center
							+ V3(
								math.cos(angle) * radius * 0.42,
								0.25 + 0.3 * open,
								math.sin(angle) * radius * 0.42
							)
						local cf = CFrame.lookAt(pos, pos + V3(math.cos(angle), 0, math.sin(angle)))
							* CFrame.Angles(-tilt, 0, 0)
						Core.placeSolid(
							entry,
							petal,
							cf,
							V3(0.55, 0.05, 1.05 * (1 - 0.6 * close)),
							Core.lerp(0.3, 1, close)
						)
					end
					for i, mote in ipairs(ally.motes) do
						local pos, scale = Layout.dropState(
							i,
							#ally.motes,
							age * b.motion + index * 0.3,
							1.9,
							3.2,
							radius * 0.5
						)
						Core.placeOrb(entry, mote, center + v3(pos), 0.2 * scale * open * (1 - close), 0.2)
					end
				end
				light.base = el.aura.light.brightness * 0.4 * open * (1 - close)
			end)
		end,
	}
end

-- Dispatch -------------------------------------------------------------------------------------------------------------

local PREPARE: { [string]: (any, any) -> Setup? } = {
	ember_lance = prepareEmber,
	storm_thread = prepareStorm,
	shard_rain = prepareShardRain,
	moon_crescent = prepareCrescent,
	thorn_grasp = prepareThornGrasp,
	prism_ward = function(ctx: any, spell: any): Setup?
		return prepareShield(ctx, spell, buildPrismWard)
	end,
	rime_ring = prepareRimeRing,
	bark_mantle = function(ctx: any, spell: any): Setup?
		return prepareShield(ctx, spell, buildBarkMantle)
	end,
	leaf_wall = prepareLeafWall,
	light_thread = prepareLightThread,
	dew_blessing = prepareDewBlessing,
	silver_pool = prepareSilverPool,
	grove_bloom = prepareGroveBloom,
}

local SpellFxSpells = {}

-- Spells that offer hit() (the shield and pool visuals react to it).
local HITTABLE: { [string]: boolean } = { prism_ward = true, bark_mantle = true, silver_pool = true }

function SpellFxSpells.playSpell(id: any, context: any?): Handle
	if type(id) ~= "string" then
		return Core.INERT
	end
	local spell = Catalog.spells[id]
	local prepare = PREPARE[id]
	if spell == nil or prepare == nil then
		return Core.INERT
	end
	local ctx: any = if type(context) == "table" then context else {}
	local setup = prepare(ctx, spell)
	if setup == nil then
		return Core.INERT
	end
	local limits = Catalog.limits
	local total: number
	local arrivesOnTime = setup.flight ~= nil
	if setup.flight ~= nil then
		total = Layout.fixedSeconds(spell.phases) + setup.flight
	else
		total = Layout.resolveTotal(ctx.duration, spell.phases, spell.duration, 0.3)
	end
	local spans = Layout.timeline(spell.phases, total)
	if spans == nil then
		return Core.INERT
	end
	local owner = if ctx.owner ~= nil then ctx.owner else Core.localOwner()
	local far = Core.culledBeyond(setup.position, limits.maxDistance)
	if far and not arrivesOnTime then
		return Core.INERT
	end
	local onArrive: (() -> ())? = if type(ctx.onArrive) == "function" then ctx.onArrive else nil
	local options: Core.EntryOptions = {
		group = "spell",
		owner = owner,
		cost = if far then 0 else spell.budget.cost,
		duration = total + 0.3,
		fade = limits.fade,
		maxDistance = limits.maxDistance,
		hysteresis = limits.hysteresis,
	}
	if not far and not Core.admitSpell(owner, spell.budget.cost) then
		return Core.INERT
	end
	local entry = Core.newEntry("spell", setup.position, options)
	entry.lost = setup.lost
	entry.onArrive = onArrive
	-- Runs the arrival once; every reference is cleared before the callback so it cannot run twice.
	local function arrive()
		local callback = entry.onArrive
		entry.onArrive = nil
		entry.arrive = nil
		entry.virtualStep = nil
		if callback ~= nil then
			local ok, err = pcall(callback)
			if not ok then
				warn("[Eldoria] SpellFxSpells onArrive failed: " .. tostring(err))
			end
		end
	end
	if arrivesOnTime then
		local flightEnd = spans[2].finish -- the flight phase ends where the burst starts
		entry.arrive = arrive
		entry.virtualStep = function(now: number): boolean
			if now - entry.startedAt >= flightEnd then
				arrive()
				return true
			end
			return false
		end
	end
	if far then
		entry.virtual = true
		entry.visible = false
		entry.step = entry.virtualStep
		Core.makeVirtualRoom()
		return Core.register(entry, true)
	end
	local seed = if type(ctx.seed) == "number"
			and ctx.seed == ctx.seed
			and math.abs(ctx.seed) < 2 ^ 31
		then math.floor(ctx.seed)
		else math.floor(os.clock() * 1000) % 1000003
	local random = Random.new(seed)
	local rateScale, burstScale, pulseScale, trailScale = Core.scales()
	local build: Build = {
		spell = spell,
		entry = entry,
		el = Defs.effects[spell.element],
		pal = Defs.elements[spell.element],
		rate = rateScale,
		burst = burstScale,
		pulse = pulseScale,
		trail = trailScale,
		motion = if pulseScale <= 0 then 0.25 else 1,
		calm = pulseScale <= 0,
		spans = spans,
		rng = function(): number
			return random:NextNumber()
		end,
		hitAt = -1e9,
		arrive = arrive,
	}
	local ok, err = pcall(setup.build, build)
	if not ok then
		Core.onFailure(entry, err)
		return Core.INERT
	end
	local handle = Core.register(entry, true)
	local result: Handle = { stop = handle.stop, isActive = handle.isActive }
	if HITTABLE[id] then
		result.hit = function()
			if not entry.removed and entry.state == "active" then
				build.hitAt = os.clock()
			end
		end
	end
	-- Ends the flexible hold early so the outro (break, fade, retreat) plays now. Not for projectiles.
	if not arrivesOnTime and spell.phases[2].seconds == nil then
		result.finish = function()
			if entry.removed or entry.state ~= "active" then
				return
			end
			local hold = spans[2].name
			local elapsed = math.max(os.clock() - entry.startedAt, spans[2].start)
			build.spans = Layout.shorten(build.spans, hold, elapsed)
			entry.expiresAt = math.min(entry.expiresAt, entry.startedAt + Layout.totalTime(build.spans) + 0.3)
		end
	end
	return result
end

-- Immediate cleanup of all spell effects (the legacy SpellFx effects are not touched).
function SpellFxSpells.stopAll()
	Core.stopAll("spell")
end

return SpellFxSpells
