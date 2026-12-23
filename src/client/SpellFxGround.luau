--!strict
-- The shard_rain and thorn_grasp rigs (client presentation only, VISUAL ONLY). Data is in SpellGroundDefs (emitters, caps,
-- timelines), the shared emitter/rate/screen/impact helpers in SpellFxKit, the one registry/folder/Heartbeat in SpellFxCore
-- and the shared shake and colour pulse in ScreenFx. The prepare entry points stay in SpellFxSpells (which passes the rig
-- the Build and the resolved ground point, radius and optional caster tip). This module owns no connection and no folder;
-- every instance it creates is registered in the entry, so every cleanup path destroys it. Nothing runs on require.
--
--   shard  telegraph: flat readable disc and two rings on the ground; a swirling frost cloud forms overhead (vortex, soft
--                     mass, orbiting puffs, flakes, light); with a caster tip: sparks gather, a core swells, a thread of
--                     light climbs to the cloud and a flash releases it.
--          fall     : ice shards (frosted wedge + glowing core + trail) fall from the cloud; every landing bursts chips,
--                     frost, mist and a small shock sprite, leaves a frost mark on the ground; ONE shake, ONE colour pulse
--                     at the first landing; ground mist and glints.
--          melt     : shards shrink, marks and cloud fade, residue mist.
--   thorn  erupt   : (tip build-up), cracks of light run to the vine feet, a green pulse (flash, shock, shells, ring,
--                     leaf flecks) at the centre, ONE shake and colour pulse; thick tapered vines (grass segments, thorns,
--                     leaves) rise with overshoot, soil, debris spray and clods fly up at every foot; spores and haze.
--          hold     : the thicket sways.
--          retreat  : the vines sag, shrink and crumble into soil and leaf bits; cracks and light fade, residue dust.
-- Reduced motion: no shake, no pulse, no flash sprites or flash orbs, fewer cloud puffs, slower swirl.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Defs = require(Eldoria:WaitForChild("SpellFxDefs"))
local Layout = require(Eldoria:WaitForChild("SpellLayout"))
local EmberDefs = require(Eldoria:WaitForChild("SpellEmberDefs"))
local GroundDefs = require(Eldoria:WaitForChild("SpellGroundDefs"))
local Core = require(script.Parent:WaitForChild("SpellFxCore"))
local ScreenFx = require(script.Parent:WaitForChild("ScreenFx"))
local Kit = require(script.Parent:WaitForChild("SpellFxKit"))

local V3 = Vector3.new
local NEON = Enum.Material.Neon
local BALL = Enum.PartType.Ball
local BLOCK = Enum.PartType.Block
local CYLINDER = Enum.PartType.Cylinder
local WEDGE = Enum.PartType.Wedge
local PI = math.pi

local SpellFxGround = {}

local mix = Kit.mix
local TINY = V3(0.2, 0.2, 0.2)
local GROUND_LIFT = Core.RING_LIFT -- ground layers share the one deliberate lift of the rings
local FLAT = CFrame.Angles(0, 0, PI / 2) -- a cylinder lies with its axis up
local CLOD = { r = 0.42, g = 0.32, b = 0.2 }

local function addDisc(entry: Core.Entry, name: string, color: any): Part
	return Core.addSolid(entry, name, CYLINDER, NEON, color, CFrame.new(), TINY)
end

local function placeDisc(entry: Core.Entry, part: Part, at: Vector3, diameter: number, transparency: number)
	local size = math.max(0.1, diameter)
	Core.placeSolid(entry, part, CFrame.new(at) * FLAT, V3(0.08, size, size), transparency)
end

local function position(value: Vector3?, current: (() -> Vector3?)?): Vector3?
	if current ~= nil then
		local now = current()
		if now ~= nil then
			return now
		end
	end
	return value
end

-- shard_rain ------------------------------------------------------------------------------------------------------------

-- d = { ground, radius, tip? (Vector3), tipCurrent? () -> Vector3? }.
function SpellFxGround.shard(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = GroundDefs.build("shard", b.pal, EmberDefs)
	local tl = GroundDefs.timeline.shard
	local p = b.spell.params
	local calm: boolean = b.calm
	local ground: Vector3 = d.ground
	local radius: number = d.radius
	local cs = spec.colours
	local key = entry
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key) -- shake and colour pulse end on stop, stopAll, expiry, failure and eviction alike
	end)

	-- Hosts, emitters, lights ------------------------------------------------------------------------------------------
	local cloudAt = ground + V3(0, p.height + 2, 0)
	local cloud = Core.addPart(entry, "FrostCloud", CFrame.new(cloudAt), V3(radius * 2, 1.5, radius * 2))
	local field =
		Core.addPart(entry, "ShardField", CFrame.new(ground + V3(0, 0.3, 0)), V3(radius * 2, 0.4, radius * 2))
	local tip: Vector3? = d.tip
	local gather = Core.addPart(entry, "ShardGather", CFrame.new(tip or ground), V3(3, 3, 3))
	local impactHost = Core.addPart(entry, "ShardImpact", CFrame.new(ground), V3(1, 1, 1))
	local groups = Kit.buildEmitters(
		b,
		spec.emitters,
		{ gather = gather, cloud = cloud, field = field, impact = impactHost },
		EmberDefs.textures,
		GroundDefs.RATE_PHASES
	)
	local cast, cloudRate, fieldRate =
		groups.rate.cast or {}, groups.rate.cloud or {}, groups.rate.field or {}
	local scale = radius / Defs.area.refRadius
	local cloudLight = Kit.controlLight(b, cloud, spec.lights.cloud, 1)
	local groundLight = Kit.controlLight(b, field, spec.lights.ground, scale)

	-- Telegraph: a flat disc and two rings, readable from far ----------------------------------------------------------
	local rings = b.el.aura.rings
	local ring = Core.addRing(entry, "Telegraph", ground + Core.RING_LIFT, radius * 0.3, 0.4, rings.outer)
	local inner =
		Core.addRing(entry, "TelegraphInner", ground + Core.RING_LIFT, radius * 0.2, 0.25, rings.inner)
	local disc = addDisc(entry, "TelegraphDisc", cs.mark)

	-- The cloud: a soft flattened body and orbiting puffs --------------------------------------------------------------
	local body = Core.addSolid(entry, "CloudBody", BALL, NEON, cs.cloud, CFrame.new(), TINY)
	local puffs: { Part } = {}
	for i = 1, (if calm then 3 else spec.cloud.puffs) do
		puffs[i] = Core.addSolid(entry, "CloudPuff" .. i, BALL, NEON, cs.puff, CFrame.new(), TINY)
	end

	-- Cast at the caster's tip (only with a source Tool/position): a swelling core and a thread up to the cloud -----------
	local swell: Part? = if tip ~= nil then Core.addOrb(entry, "CastCore", tip, cs.iceCore) else nil
	local thread: Core.BeamLine? = if tip ~= nil
		then Core.addBeamLine(entry, "CastThread", gather, 0.01, cs.iceCore, cs.ice, 0.35)
		else nil

	-- Shards: a frosted wedge, a glowing core inside it, a trail; one frost mark each ---------------------------------------
	local fall = b.spans[2]
	local window = math.max(0.1, fall.finish - fall.start - p.fallTime)
	local shards = Layout.shardSchedule(p.shards, radius, window, b.rng)
	local trailSpec: any = table.clone(b.el.projectile.trailInner)
	trailSpec.width = spec.shard.trailWidth
	local ice: { Part } = {}
	local cores: { Part } = {}
	local trails: { Trail } = {}
	local marks: { Part } = {}
	for i = 1, #shards do
		ice[i] = Core.addSolid(
			entry,
			"Shard" .. i,
			WEDGE,
			Enum.Material.Ice,
			if i % 3 == 0 then cs.iceCore else cs.ice,
			CFrame.new(),
			TINY
		)
		cores[i] = Core.addSolid(entry, "ShardCore" .. i, WEDGE, NEON, cs.iceCore, CFrame.new(), TINY)
		trails[i] = Core.newTrail(ice[i], "ShardTrail" .. i, trailSpec, 0, b.trail, entry)
		trails[i].Enabled = false
		marks[i] = addDisc(entry, "FrostMark" .. i, cs.mark)
	end

	-- Timeline ----------------------------------------------------------------------------------------------------------------
	local landedAt: { [number]: number } = {}
	local appeared: { [number]: boolean } = {}
	local firstHit: number? = nil
	local lastHit = -1e9
	local releasedAt: number? = nil
	local melting = false
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local telegraph = if phase == "telegraph" then Layout.easeOut(u) else 1
		local gone = if phase == "melt" then Layout.smooth(u) else 0
		local r = Core.lerp(0.3, 1, telegraph) * radius
		Core.setRingRadius(ring, r)
		Core.setRingRadius(inner, r * 0.66)
		Core.setRingTransparency(ring, Core.lerp(0.45 - 0.35 * telegraph, 1, gone))
		Core.setRingTransparency(inner, Core.lerp(0.6, 1, math.max(gone, 1 - telegraph)))
		ring.part.CFrame = CFrame.new(ground + Core.RING_LIFT) * CFrame.Angles(0, age * 0.5 * b.motion, 0)
		placeDisc(
			entry,
			disc,
			ground + V3(0, 0.05, 0),
			r * 2,
			Core.lerp(Core.lerp(0.95, 0.86, telegraph), 1, gone)
		)

		-- The cloud forms during the telegraph, rains during the fall and thins out in the melt.
		local cloudK = (if phase == "telegraph" then Layout.smooth(u) else 1) * (1 - gone)
		Kit.setRate(cloudRate, cloudK)
		Kit.setRate(fieldRate, (0.3 + 0.7 * telegraph) * (1 - gone))
		local spin = age * spec.cloud.swirl * b.motion
		local width = radius * 1.7 * (0.4 + 0.6 * cloudK)
		Core.placeSolid(
			entry,
			body,
			CFrame.new(cloudAt) * CFrame.Angles(0, spin, 0),
			V3(width, spec.cloud.thickness * cloudK + 0.2, width),
			1 - 0.05 * cloudK -- very faint: the soft particle cloud carries the look
		)
		for i, puff in ipairs(puffs) do
			local angle = spin * 2 + (i - 1) * 2 * PI / #puffs
			local reach = radius * (0.35 + 0.15 * (i % 2)) * cloudK
			local size = (3 + (i % 3)) * cloudK + 0.2
			Core.placeOrb(
				entry,
				puff,
				cloudAt
					+ V3(math.cos(angle) * reach, 0.6 * math.sin(angle * 1.7 + i), math.sin(angle) * reach),
				size,
				0.93 + 0.04 * math.sin(age * 2 + i)
			)
		end
		cloudLight.base = spec.lights.cloud.brightness * cloudK

		-- Cast build-up at the tip, then the release when the shards start to fall.
		if tip ~= nil then
			local at = position(tip, d.tipCurrent) or tip
			gather.CFrame = CFrame.new(at)
			local flash = swell
			local line = thread
			if phase == "telegraph" then
				Kit.setRate(cast, 0.35 + 0.65 * u)
				if flash ~= nil then
					Core.placeOrb(
						entry,
						flash,
						at,
						Core.lerp(0.2, spec.core.swell, Layout.easeOutBack(math.min(1, u * 1.2))),
						0.3
					)
				end
				if line ~= nil then
					local top = at:Lerp(cloudAt, Layout.easeOut(u))
					line.from.WorldPosition = at
					line.to.WorldPosition = top
					line.beam.Width0, line.beam.Width1 = 0.4 * u, 0.1
				end
			elseif releasedAt == nil then
				releasedAt = now
				Kit.setRate(cast, 0)
				Kit.emitLate(b, groups.late.release, 1, GroundDefs.FLASHES)
				if flash ~= nil then
					flash.Transparency = 1
				end
			end
			if line ~= nil and releasedAt ~= nil then
				local k = 1 - math.min(1, (now - releasedAt) / 0.3)
				line.from.WorldPosition = at
				line.beam.Width0, line.beam.Width1 = 0.4 * k, 0.1 * k
			end
		end

		-- Shards fall from the cloud and land; every landing bursts at its own point.
		local tf = if phase == "telegraph" then -1 else age - fall.start
		for i, shard in ipairs(shards) do
			local part, glow = ice[i], cores[i]
			local height = Layout.shardHeight(tf, shard.landAt, p.fallTime, p.height)
			if height == nil then
				part.Transparency = 1
				glow.Transparency = 1
			else
				local down = ground + V3(shard.x, 0, shard.z)
				if height <= 0 and landedAt[i] == nil then
					landedAt[i] = now
					lastHit = now
					trails[i].Enabled = false
					impactHost.CFrame = CFrame.new(down + V3(0, 0.3, 0))
					Kit.emitLate(b, groups.late.impact, 1, GroundDefs.FLASHES)
					if firstHit == nil then
						firstHit = now
						Kit.screenImpact(b, key, GroundDefs.shake.shard, GroundDefs.colour.shard, ground)
					end
				end
				local sunk = if height <= 0 then 0.35 else 0
				local len = p.length * (1 - 0.7 * gone)
				local k = 1 - 0.6 * gone
				-- a wedge turned upside down: the point faces the ground
				local cf = CFrame.new(down + GROUND_LIFT + V3(0, height + len * (0.5 - sunk), 0))
					* CFrame.Angles(0, shard.spin, 0)
					* CFrame.Angles(shard.tilt, 0, shard.tilt * 0.6)
					* CFrame.Angles(0, 0, PI)
				Core.placeSolid(entry, part, cf, V3(0.18 * k, len, 0.42 * k), 0.3 + 0.7 * gone)
				Core.placeSolid(
					entry,
					glow,
					cf,
					V3(spec.shard.glowWidth * k, len * 0.96, spec.shard.glowDepth * k),
					0.35 + 0.65 * gone
				)
				if not appeared[i] then
					appeared[i] = true
					trails[i].Enabled = true -- after the first placement: the trail never starts at the origin
				end
				local at = landedAt[i]
				if at ~= nil then
					local m = math.clamp((now - at) / spec.mark.grow, 0, 1)
					local size = spec.mark.size
						* (1 + 0.25 * (i % 3))
						* Layout.easeOutCubic(m)
						* (1 - 0.5 * gone)
					placeDisc(
						entry,
						marks[i],
						down + V3(0, 0.1, 0),
						size * 2,
						Core.lerp(Core.lerp(spec.mark.transparency, spec.mark.settled, m), 1, gone)
					)
				end
			end
		end

		-- Ground light: steady, brighter for a moment at every landing; the melt starts the residue mist.
		local boost = if calm then 0 else math.clamp(1 - (now - lastHit) / tl.lightFlash, 0, 1)
		groundLight.base = spec.lights.ground.brightness
			* (0.4 + 0.6 * telegraph)
			* (1 - gone)
			* (1 + 0.6 * boost)
		if phase == "melt" and not melting then
			melting = true
			Kit.emitLate(b, groups.late.residue, 1, nil)
		end
	end)
end

-- thorn_grasp ------------------------------------------------------------------------------------------------------------

type Vine = {
	angle: number,
	height: number,
	segments: { Layout.VineSegment },
	parts: { Part },
	thorns: { Part },
	leaves: { Part },
	clod: Part,
	cracks: { Core.BeamLine },
	erupted: boolean,
	crumbled: boolean,
	clodAt: number,
	clodVelocity: Vector3,
}

-- d = { ground, radius, tip? (Vector3), tipCurrent? () -> Vector3? }.
function SpellFxGround.thorn(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = GroundDefs.build("thorn", b.pal, EmberDefs)
	local tl = GroundDefs.timeline.thorn
	local p = b.spell.params
	local ground: Vector3 = d.ground
	local radius: number = d.radius
	local cs = spec.colours
	local rng = b.rng
	local key = entry
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key)
	end)

	-- Hosts, emitters, light ------------------------------------------------------------------------------------------------
	local field = Core.addPart(entry, "ThornField", CFrame.new(ground), V3(radius * 2, 0.4, radius * 2))
	local center = Core.addPart(entry, "ThornCenter", CFrame.new(ground + V3(0, 0.5, 0)), V3(1, 1, 1))
	local tip: Vector3? = d.tip
	local gather = Core.addPart(entry, "ThornGather", CFrame.new(tip or ground), V3(3, 3, 3))
	local vineHost = Core.addPart(entry, "ThornVineHost", CFrame.new(ground), V3(1, 1, 1))
	local groups = Kit.buildEmitters(
		b,
		spec.emitters,
		{ gather = gather, field = field, center = center, vine = vineHost },
		EmberDefs.textures,
		GroundDefs.RATE_PHASES
	)
	local cast, fieldRate = groups.rate.cast or {}, groups.rate.field or {}
	local light = Kit.controlLight(b, field, spec.lights.ground, radius / Defs.area.refRadius)
	local ring =
		Core.addRing(entry, "RootRing", ground + Core.RING_LIFT, radius * 0.3, 0.35, b.el.aura.rings.outer)
	local disc = addDisc(entry, "RootMark", cs.mark)
	local ringSpec: any = table.clone(spec.ring)
	ringSpec.radius1 = radius * 0.95
	local pulseSpec = { shells = spec.shells, shellSizes = spec.shellSizes, ring = ringSpec }
	local pulse = Kit.newImpact(b, tl, ground + V3(0, 0.5, 0), pulseSpec, "Thorn")
	local swell: Part? = if tip ~= nil then Core.addOrb(entry, "CastCore", tip, spec.shells.flash) else nil

	-- Vines: cracks to the foot, thick tapered segments, thorns, leaves, a clod --------------------------------------------
	local vs = spec.vine
	local vines: { Vine } = {}
	for v = 1, p.vines do
		local angle = (v - 1) * 2 * PI / p.vines
		local height = p.height * (0.8 + 0.4 * ((v * 0.37) % 1))
		local outward = V3(math.cos(angle), 0, math.sin(angle))
		local side = V3(-outward.Z, 0, outward.X)
		local foot = ground + GROUND_LIFT + outward * radius * 0.65
		local start = ground + GROUND_LIFT + outward * radius * 0.08
		local bend = start:Lerp(foot, 0.5) + side * (rng() - 0.5) * radius * 0.2
		local cracks: { Core.BeamLine } = {}
		for k, pair in ipairs({ { start, bend }, { bend, foot } }) do
			local line =
				Core.addBeamLine(entry, "Crack" .. v .. "_" .. k, field, 0.01, cs.crack, cs.leaf, 0.15)
			line.from.WorldPosition = pair[1]
			line.to.WorldPosition = pair[2]
			table.insert(cracks, line)
		end
		local parts: { Part } = {}
		local thorns: { Part } = {}
		local leaves: { Part } = {}
		for s = 1, vs.segments do
			table.insert(
				parts,
				Core.addSolid(
					entry,
					"Vine" .. v .. "_" .. s,
					BLOCK,
					Enum.Material.Grass,
					mix(cs.vine, b.pal.deep, (s - 1) / 6),
					CFrame.new(),
					TINY
				)
			)
			if s >= 2 and #thorns < vs.thornsPerVine then
				table.insert(
					thorns,
					Core.addSolid(
						entry,
						"Thorn" .. v .. "_" .. s,
						BLOCK,
						Enum.Material.Wood,
						cs.thorn,
						CFrame.new(),
						TINY
					)
				)
			end
		end
		for l = 1, vs.leavesPerVine do
			table.insert(
				leaves,
				Core.addSolid(
					entry,
					"Leaf" .. v .. "_" .. l,
					BLOCK,
					Enum.Material.Grass,
					mix(cs.leaf, b.pal.deep, 0.1 * l),
					CFrame.new(),
					TINY
				)
			)
		end
		table.insert(vines, {
			angle = angle,
			height = height,
			segments = Layout.vineSegments(vs.segments, height, 0.45),
			parts = parts,
			thorns = thorns,
			leaves = leaves,
			clod = Core.addSolid(entry, "Clod" .. v, BLOCK, Enum.Material.Ground, CLOD, CFrame.new(), TINY),
			cracks = cracks,
			erupted = false,
			crumbled = false,
			clodAt = 0,
			clodVelocity = V3(0, 0, 0),
		})
	end

	-- Timeline ----------------------------------------------------------------------------------------------------------------
	local pulseAt: number? = nil
	local releasedAt: number? = nil
	local residue = false
	local count = #vines
	Kit.run(b, function(now: number, _age: number, phase: string, u: number)
		local erupting = phase == "erupt"
		local retreating = phase == "retreat"
		local gm = if erupting then u elseif retreating then 1 - Layout.smooth(u) else 1
		local gone = if retreating then Layout.smooth(u) else 0
		Kit.setRate(fieldRate, gm)
		light.base = spec.lights.ground.brightness * gm
		local reach = if erupting then Layout.easeOut(u) else 1
		Core.setRingRadius(ring, Core.lerp(0.3, 1, reach) * radius)
		Core.setRingTransparency(ring, Core.lerp(0.4 - 0.2 * reach, 1, gone))
		placeDisc(
			entry,
			disc,
			ground + V3(0, 0.05, 0),
			Core.lerp(0.3, 1, reach) * radius * 2,
			Core.lerp(Core.lerp(0.95, 0.87, reach), 1, gone)
		)

		-- Cast build-up at the tip during the first half of the eruption, released once.
		if tip ~= nil then
			local at = position(tip, d.tipCurrent) or tip
			gather.CFrame = CFrame.new(at)
			local flash = swell
			if erupting and u < 0.5 then
				Kit.setRate(cast, 0.35 + 0.65 * u * 2)
				if flash ~= nil then
					Core.placeOrb(
						entry,
						flash,
						at,
						Core.lerp(0.2, spec.core.swell, Layout.easeOutBack(math.min(1, u * 2))),
						0.3
					)
				end
			elseif releasedAt == nil then
				releasedAt = now
				Kit.setRate(cast, 0)
				Kit.emitLate(b, groups.late.release, 1, GroundDefs.FLASHES)
				if flash ~= nil then
					flash.Transparency = 1
				end
			end
		end

		-- The green pulse at the centre: flash, shock, flecks, soft shells and ring, ONE shake and ONE colour pulse.
		if pulseAt == nil then
			pulseAt = now
			Kit.emitLate(b, groups.late.erupt, 1, GroundDefs.FLASHES)
			Kit.screenImpact(b, key, GroundDefs.shake.thorn, GroundDefs.colour.thorn, ground)
		end
		pulse.update(now - (pulseAt :: number))

		local ue = if erupting then math.clamp((u - 0.1) / 0.9, 0, 1) else 1
		local crackK = if erupting then math.clamp(u / 0.4, 0, 1) else 1 - gone
		for v, vine in ipairs(vines) do
			local g = if erupting
				then Layout.staggered(ue, v, count, 0.5)
				elseif retreating then 1 - Layout.staggered(u, v, count, 0.4)
				else 1
			local hf = if erupting then Layout.easeOutBack(g) elseif retreating then g else 1
			local grow = math.min(1, hf)
			local over = 1 + vs.overshoot * math.max(0, hf - 1) * 5 -- easeOutBack peaks near 1.1: ~+10% length
			local crumble = if retreating then 1 - g else 0
			local outward = V3(math.cos(vine.angle), 0, math.sin(vine.angle))
			local side = V3(-outward.Z, 0, outward.X)
			local base = ground + GROUND_LIFT + outward * radius * 0.65
			local sway = Kit.wobble(b, now, v, 0.25) * g
			local function at(x: number, y: number): Vector3
				return base
					+ outward * (x * over + sway * y * 0.15 + crumble * crumble * y * 0.35)
					+ V3(0, y * over, 0)
			end

			for k, line in ipairs(vine.cracks) do
				local w = spec.crack.width * crackK * (1 - 0.3 * (k - 1))
				line.beam.Width0, line.beam.Width1 = w, w * 0.6
			end

			if g > 0.05 and not vine.erupted then
				vine.erupted = true
				vineHost.CFrame = CFrame.new(base + V3(0, 0.4, 0))
				Kit.emitLate(b, groups.late.vine, 1, nil)
				vine.clodAt = now
				vine.clodVelocity = outward * (2 + rng() * 3)
					+ side * ((rng() - 0.5) * 3)
					+ V3(0, 8 + rng() * 4, 0)
			end
			if crumble > 0.12 and not vine.crumbled then
				vine.crumbled = true
				vineHost.CFrame = CFrame.new(base + V3(0, vine.height * 0.35, 0))
				Kit.emitLate(b, groups.late.crumble, 1, nil)
			end

			local thornIndex, leafIndex = 0, 0
			for s, segment in ipairs(vine.segments) do
				local part = vine.parts[s]
				local f = Layout.segmentGrowth(grow, s, #vine.segments)
				local width = segment.width * vs.thickness * (1 - 0.6 * crumble)
				local p0 = at(segment.x0, segment.y0)
				local p1 = p0 + (at(segment.x1, segment.y1) - p0) * f
				if f <= 0.02 then
					part.Transparency = 1
				else
					Core.placeSolid(
						entry,
						part,
						CFrame.lookAt((p0 + p1) / 2, p1),
						V3(width, width, math.max(0.05, (p1 - p0).Magnitude + width * 0.4)),
						0.35 * crumble
					)
				end
				local mid = (p0 + p1) / 2
				if s >= 2 and thornIndex < #vine.thorns then
					thornIndex += 1
					local thorn = vine.thorns[thornIndex]
					if f < 1 then
						thorn.Transparency = 1
					else
						local dir = side * (if thornIndex % 2 == 0 then 1 else -1)
						local lift = V3(0, 0.25, 0)
						Core.placeSolid(
							entry,
							thorn,
							CFrame.lookAt(mid + dir * width * 0.4, mid + dir * (width * 0.4 + 1) + lift),
							V3(0.16, 0.16, 0.9) * (1 - crumble),
							0
						)
					end
				end
				if s % 2 == 0 and leafIndex < #vine.leaves then
					leafIndex += 1
					local leaf = vine.leaves[leafIndex]
					if f < 1 then
						leaf.Transparency = 1
					else
						local dir = side * (if leafIndex % 2 == 0 then 1 else -1)
						local k = 1 - crumble
						Core.placeSolid(
							entry,
							leaf,
							CFrame.new(mid + dir * (width * 0.5 + 0.45 * k) + V3(0, 0.15, 0))
								* CFrame.Angles(
									0,
									vine.angle + 0.6 * dir.Z,
									0.5 * (if leafIndex % 2 == 0 then 1 else -1)
								),
							V3(1.65 * k, 0.09, 0.9 * k),
							0.05 + 0.5 * crumble
						)
					end
				end
			end

			-- A clod of earth thrown up at the foot.
			local life = spec.clods.life
			local t = now - vine.clodAt
			if vine.erupted and t < life then
				local pos = base + vine.clodVelocity * t + V3(0, -0.5 * spec.clods.gravity * t * t, 0)
				Core.placeSolid(
					entry,
					vine.clod,
					CFrame.new(pos) * CFrame.Angles(t * 5, t * 3, 0),
					V3(0.4, 0.3, 0.35),
					math.clamp((t / life - 0.6) / 0.4, 0, 1)
				)
			else
				vine.clod.Transparency = 1
			end
		end

		if retreating and not residue then
			residue = true
			Kit.emitLate(b, groups.late.residue, 1, nil)
		end
	end)
end

return SpellFxGround
