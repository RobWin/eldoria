--!strict
-- The shard_rain and thorn_grasp rigs (client presentation only, VISUAL ONLY). Data is in SpellGroundDefs (emitters, caps,
-- timelines, rune and thread numbers), the shared emitter/rate/screen/impact/rune/taper helpers in SpellFxKit, the one
-- registry/folder/Heartbeat in SpellFxCore and the shared shake and colour pulse in ScreenFx. The prepare entry points stay in
-- SpellFxSpells (which passes the rig the Build and the resolved ground point, radius, optional caster tip and groundY). This
-- module owns no connection and no folder; every instance it creates is registered in the entry, so every cleanup path destroys
-- it. Nothing runs on require.
--
-- Four phases, the release at exactly the end of the first catalogue phase (the cast pose hits then):
--   charge   (0 .. phases[1].seconds): a rune circle on the ground at the target area (stays put, glowing lines only) and a small
--                     one under the caster (with a tip), sparks sucked into the staff tip, a swelling core, a tapered thread of
--                     light from the tip (shard: up to the frost cloud, thorn: down to the circle).
--   release           : one flash and a burst of shards / leaves at the tip, the thread fades, the caster circle fades.
--   shard  fall/impact: ice shards fall from the cloud, every landing bursts a frost flipbook, splinters, chips, frost, mist
--                     and a shock sprite and leaves a frost mark; ONE shake and ONE colour pulse at the first landing.
--   thorn  rise/impact: the green pulse at the centre (flash, shock, leaves, shells, ring, ONE shake and colour pulse) and the
--                     vines rise during `hold` (round tapered vines with thorns and leaf ovals, tendrils and soil at every foot).
--   afterglow         : shard: shards and marks melt, mist and glints; thorn: the thicket sways, then crumbles into soil and
--                     leaf bits; the rune circles fade out.
-- Reduced motion: no shake, no pulse, no flash sprites or flash orbs, slower motion.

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

local function position(value: Vector3?, current: (() -> Vector3?)?): Vector3?
	if current ~= nil then
		local now = current()
		if now ~= nil then
			return now
		end
	end
	return value
end

-- A rune circle: a flat textured Beam disc on its own host part (Kit.addDisc / poseFlat / discAlpha: gated until the texture
-- has loaded). The host frame is latched at the FIRST position it is given, so the circle never travels.
type Rune = { host: Part, disc: Kit.Disc, latch: Kit.Latch }

local function newRune(entry: Core.Entry, name: string, sprites: { [string]: string }, rs: any): Rune
	local host = Core.addPart(entry, name, CFrame.new(), V3(1, 1, 1))
	local disc = Kit.addDisc(entry, host, name .. "Disc", sprites[rs.texture] or "", rs)
	return { host = host, disc = disc, latch = Kit.newLatch() }
end

local function placeRune(
	rune: Rune,
	at: Vector3,
	groundY: number,
	half: number,
	spin: number,
	transparency: number
)
	rune.host.CFrame = Kit.groundFrame(Kit.latch(rune.latch, at), groundY, 0)
	Kit.poseFlat(rune.disc, math.max(0.05, half), spin, 0)
	Kit.discAlpha(rune.disc, transparency)
end

-- A tapered thread of light between two points (Kit.addTaper / placeTaper): the point is at `to`, the tail at `from`.
type Thread = { host: Part, taper: Kit.Taper, visible: boolean }

local function newThread(
	entry: Core.Entry,
	name: string,
	sprites: { [string]: string },
	shell: any,
	core: any
): Thread
	local th = GroundDefs.thread
	local host = Core.addPart(entry, name, CFrame.new(), V3(0.5, 0.5, 0.5))
	local taper = Kit.addTaper(entry, host, name, {
		{ name = name .. "Shell", mult = th.shellMult, texture = "", color = shell, alpha = 0.55 },
		{
			name = name .. "Soft",
			mult = th.shellMult * 1.5,
			texture = sprites.spell_glow,
			color = shell,
			alpha = 0.6,
		},
		{ name = name .. "Core", mult = th.coreMult, texture = "", color = core, alpha = 0.05 },
	})
	return { host = host, taper = taper, visible = false }
end

local function placeThread(
	thread: Thread,
	from: Vector3,
	to: Vector3,
	grow: number,
	now: number,
	calm: boolean
)
	local delta = to - from
	local length = delta.Magnitude
	if length < 0.2 or grow <= 0.01 then
		if thread.visible then
			thread.visible = false
			Kit.hideTaper(thread.taper)
		end
		return
	end
	thread.visible = true
	local dir = delta / length
	thread.host.CFrame = CFrame.lookAt(to, to + dir)
	Kit.placeTaper(thread.taper, GroundDefs.thread.shape, GroundDefs.thread.width, grow, length, now, calm)
end

-- shard_rain ------------------------------------------------------------------------------------------------------------

-- d = { ground, radius, groundY?, tip? (Vector3), tipCurrent? () -> Vector3? }.
function SpellFxGround.shard(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = GroundDefs.build("shard", b.pal, EmberDefs)
	local tl = GroundDefs.timeline.shard
	local rs = GroundDefs.rune.shard
	local p = b.spell.params
	local calm: boolean = b.calm
	-- the circles lie at the ground height the caller gave (groundY), else at the point's own height
	local gy = GroundDefs.groundHeightFor((d.ground :: Vector3).Y, d.groundY)
	local ground = V3((d.ground :: Vector3).X, gy, (d.ground :: Vector3).Z)
	local radius: number = d.radius
	local cs = spec.colours
	local key = entry
	local releaseAt = b.spans[1].finish -- the cast pose hits here: the shards start to fall
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key) -- shake and colour pulse end on stop, stopAll, expiry, failure and eviction alike
	end)
	local sprites = Kit.spriteMap(EmberDefs.textures)
	Kit.preloadShared()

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
		sprites,
		GroundDefs.RATE_PHASES
	)
	local cast, cloudRate, fieldRate =
		groups.rate.cast or {}, groups.rate.cloud or {}, groups.rate.field or {}
	local scale = radius / Defs.area.refRadius
	local cloudLight = Kit.controlLight(b, cloud, spec.lights.cloud, 1)
	local groundLight = Kit.controlLight(b, field, spec.lights.ground, scale)

	-- Charge: the frost rune circle at the area and two glowing rings (lines only, readable from far) --------------------------
	local rings = b.el.aura.rings
	local ring = Core.addRing(entry, "Telegraph", ground + Core.RING_LIFT, radius * 0.3, 0.4, rings.outer)
	local inner =
		Core.addRing(entry, "TelegraphInner", ground + Core.RING_LIFT, radius * 0.2, 0.25, rings.inner)
	local rune =
		newRune(entry, "ShardRune", sprites, { texture = rs.texture, color0 = rs.color0, color1 = rs.color1 })
	local casterRune: Rune? = if tip ~= nil
		then newRune(
			entry,
			"CasterRune",
			sprites,
			{ texture = rs.texture, color0 = rs.color0, color1 = rs.color1 }
		)
		else nil

	-- Cast at the caster's tip (only with a source Tool/position): a swelling core and a tapered thread up to the cloud --------
	local swell: Part? = if tip ~= nil then Core.addOrb(entry, "CastCore", tip, cs.iceCore) else nil
	local thread: Thread? = if tip ~= nil
		then newThread(entry, "CastThread", sprites, cs.ice, cs.iceCore)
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
		marks[i] = Core.addSolid(entry, "FrostMark" .. i, CYLINDER, NEON, cs.mark, CFrame.new(), TINY)
	end
	local function placeMark(part: Part, at: Vector3, diameter: number, transparency: number)
		local size = math.max(0.1, diameter)
		Core.placeSolid(entry, part, CFrame.new(at) * FLAT, V3(0.08, size, size), transparency)
	end

	-- Timeline ----------------------------------------------------------------------------------------------------------------
	local landedAt: { [number]: number } = {}
	local appeared: { [number]: boolean } = {}
	local firstHit: number? = nil
	local lastHit = -1e9
	local releasedAt: number? = nil
	local melting = false
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local charge = GroundDefs.chargeProgress(age, releaseAt)
		local telegraph = if phase == "telegraph" then Layout.easeOut(u) else 1
		local gone = if phase == "melt" then Layout.smooth(u) else 0
		local r = Core.lerp(0.3, 1, telegraph) * radius
		Core.setRingRadius(ring, r)
		Core.setRingRadius(inner, r * 0.66)
		Core.setRingTransparency(ring, Core.lerp(0.45 - 0.35 * telegraph, 1, gone))
		Core.setRingTransparency(inner, Core.lerp(0.6, 1, math.max(gone, 1 - telegraph)))
		ring.part.CFrame = CFrame.new(ground + Core.RING_LIFT) * CFrame.Angles(0, age * 0.5 * b.motion, 0)
		placeRune(
			rune,
			ground,
			gy,
			GroundDefs.runeHalf("shard", radius) * Core.lerp(0.4, 1, telegraph),
			age * rs.spin * b.motion,
			GroundDefs.runeTransparency(rs.transparency, charge, gone)
		)

		-- The cloud forms during the charge, rains during the fall and thins out in the melt.
		local cloudK = (if phase == "telegraph" then Layout.smooth(u) else 1) * (1 - gone)
		Kit.setRate(cloudRate, cloudK)
		Kit.setRate(fieldRate, (0.3 + 0.7 * telegraph) * (1 - gone))
		cloudLight.base = spec.lights.cloud.brightness * cloudK

		-- Cast build-up at the tip, then the release when the shards start to fall (exactly at the end of the first phase).
		if tip ~= nil then
			local at = position(tip, d.tipCurrent) or tip
			gather.CFrame = CFrame.new(at)
			local flash = swell
			local line = thread
			local feet = casterRune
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
					placeThread(line, at, at:Lerp(cloudAt, Layout.easeOut(u)), 0.3 + 0.7 * u, now, calm)
				end
			elseif releasedAt == nil then
				releasedAt = now
				Kit.setRate(cast, 0)
				Kit.emitLate(b, groups.late.release, 1, GroundDefs.FLASHES)
				if flash ~= nil then
					flash.Transparency = 1
				end
			end
			local since: number? = if releasedAt ~= nil then now - releasedAt else nil
			if line ~= nil and since ~= nil then
				local k = 1 - math.min(1, since / GroundDefs.thread.fade)
				placeThread(line, at, cloudAt, k, now, calm)
			end
			if feet ~= nil then
				placeRune(
					feet,
					V3(at.X, gy, at.Z),
					gy,
					rs.casterDiameter * 0.5 * Core.lerp(0.4, 1, Layout.easeOut(charge)),
					age * rs.casterSpin * b.motion,
					GroundDefs.casterTransparency(rs.transparency, charge, since, rs.casterFade)
				)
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
					placeMark(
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

-- d = { ground, radius, groundY?, tip? (Vector3), tipCurrent? () -> Vector3? }.
function SpellFxGround.thorn(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = GroundDefs.build("thorn", b.pal, EmberDefs)
	local tl = GroundDefs.timeline.thorn
	local rs = GroundDefs.rune.thorn
	local p = b.spell.params
	local gy = GroundDefs.groundHeightFor((d.ground :: Vector3).Y, d.groundY)
	local ground = V3((d.ground :: Vector3).X, gy, (d.ground :: Vector3).Z)
	local radius: number = d.radius
	local cs = spec.colours
	local rng = b.rng
	local key = entry
	-- The cast pose hits at the end of the first phase: the charge (rune circle, cracks, tip build-up) ends there and the
	-- vines rise during the following phase.
	local releaseAt = b.spans[1].finish
	local riseWindow = releaseAt * GroundDefs.RISE_FRACTION
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key)
	end)
	local sprites = Kit.spriteMap(EmberDefs.textures)
	Kit.preloadShared()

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
		sprites,
		GroundDefs.RATE_PHASES
	)
	local cast, fieldRate = groups.rate.cast or {}, groups.rate.field or {}
	local light = Kit.controlLight(b, field, spec.lights.ground, radius / Defs.area.refRadius)
	local ring =
		Core.addRing(entry, "RootRing", ground + Core.RING_LIFT, radius * 0.3, 0.35, b.el.aura.rings.outer)
	local rune =
		newRune(entry, "ThornRune", sprites, { texture = rs.texture, color0 = rs.color0, color1 = rs.color1 })
	local casterRune: Rune? = if tip ~= nil
		then newRune(
			entry,
			"CasterRune",
			sprites,
			{ texture = rs.texture, color0 = rs.color0, color1 = rs.color1 }
		)
		else nil
	local ringSpec: any = table.clone(spec.ring)
	ringSpec.radius1 = radius * 0.95
	local pulseSpec = { shells = spec.shells, shellSizes = spec.shellSizes, ring = ringSpec }
	local pulse = Kit.newImpact(b, tl, ground + V3(0, 0.5, 0), pulseSpec, "Thorn")
	local swell: Part? = if tip ~= nil then Core.addOrb(entry, "CastCore", tip, spec.shells.flash) else nil
	local thread: Thread? = if tip ~= nil
		then newThread(entry, "CastThread", sprites, cs.leaf, spec.shells.flash)
		else nil

	-- Vines: cracks to the foot, round tapered segments, thorns, leaf ovals, a clod ----------------------------------------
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
					CYLINDER,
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
					CYLINDER,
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
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		local charge = GroundDefs.chargeProgress(age, releaseAt)
		local released = age >= releaseAt
		local retreating = phase == "retreat"
		local gone = if retreating then Layout.smooth(u) else 0
		local gm = if retreating then 1 - gone elseif released then 1 else 0.3 + 0.4 * charge
		Kit.setRate(fieldRate, gm)
		light.base = spec.lights.ground.brightness * gm
		local reach = if released then 1 else Layout.easeOut(charge)
		Core.setRingRadius(ring, Core.lerp(0.3, 1, reach) * radius)
		Core.setRingTransparency(ring, Core.lerp(0.4 - 0.2 * reach, 1, gone))
		placeRune(
			rune,
			ground,
			gy,
			GroundDefs.runeHalf("thorn", radius) * Core.lerp(0.4, 1, reach),
			age * rs.spin * b.motion,
			GroundDefs.runeTransparency(rs.transparency, charge, gone)
		)

		-- Charge at the tip (sparks, core, a tapered thread down to the circle), released once at the end of the first phase.
		if tip ~= nil then
			local at = position(tip, d.tipCurrent) or tip
			gather.CFrame = CFrame.new(at)
			local flash = swell
			local line = thread
			local feet = casterRune
			if not released then
				Kit.setRate(cast, 0.35 + 0.65 * charge)
				if flash ~= nil then
					Core.placeOrb(
						entry,
						flash,
						at,
						Core.lerp(0.2, spec.core.swell, Layout.easeOutBack(math.min(1, charge * 1.2))),
						0.3
					)
				end
				if line ~= nil then
					placeThread(line, at, ground + V3(0, 0.5, 0), 0.3 + 0.7 * charge, now, b.calm)
				end
			elseif releasedAt == nil then
				releasedAt = now
				Kit.setRate(cast, 0)
				Kit.emitLate(b, groups.late.release, 1, GroundDefs.FLASHES)
				if flash ~= nil then
					flash.Transparency = 1
				end
			end
			local since: number? = if releasedAt ~= nil then now - releasedAt else nil
			if line ~= nil and since ~= nil then
				local k = 1 - math.min(1, since / GroundDefs.thread.fade)
				placeThread(line, at, ground + V3(0, 0.5, 0), k, now, b.calm)
			end
			if feet ~= nil then
				placeRune(
					feet,
					V3(at.X, gy, at.Z),
					gy,
					rs.casterDiameter * 0.5 * Core.lerp(0.4, 1, Layout.easeOut(charge)),
					age * rs.casterSpin * b.motion,
					GroundDefs.casterTransparency(rs.transparency, charge, since, rs.casterFade)
				)
			end
		end

		-- The green pulse at the centre at the release: flash, shock, leaves, soft shells and ring, ONE shake, ONE colour pulse.
		if released and pulseAt == nil then
			pulseAt = now
			Kit.emitLate(b, groups.late.erupt, 1, GroundDefs.FLASHES)
			Kit.screenImpact(b, key, GroundDefs.shake.thorn, GroundDefs.colour.thorn, ground)
		end
		if pulseAt ~= nil then
			pulse.update(now - pulseAt)
		end

		local rise = GroundDefs.riseProgress(age, releaseAt, riseWindow)
		local crackK = if not released then math.clamp(charge / 0.6, 0, 1) else 1 - gone
		for v, vine in ipairs(vines) do
			local g = if retreating
				then 1 - Layout.staggered(u, v, count, 0.4)
				else Layout.staggered(rise, v, count, 0.5)
			local hf = if retreating then g elseif rise < 1 then Layout.easeOutBack(g) else 1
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
					-- a round vine: the cylinder's long axis (X) runs along the segment
					Core.placeSolid(
						entry,
						part,
						CFrame.lookAt((p0 + p1) / 2, p1) * CFrame.Angles(0, PI / 2, 0),
						V3(math.max(0.05, (p1 - p0).Magnitude + width * 0.4), width, width),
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
						-- a flat oval leaf (cylinder lying with its axis up), not a plank
						Core.placeSolid(
							entry,
							leaf,
							CFrame.new(mid + dir * (width * 0.5 + 0.45 * k) + V3(0, 0.15, 0))
								* CFrame.Angles(
									0,
									vine.angle + 0.6 * dir.Z,
									0.5 * (if leafIndex % 2 == 0 then 1 else -1)
								)
								* FLAT,
							V3(0.09, 1.65 * k, 0.9 * k),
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
