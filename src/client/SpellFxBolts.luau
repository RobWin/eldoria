--!strict
-- The storm_thread and moon_crescent rigs (client presentation only, VISUAL ONLY). Data is in SpellBoltDefs (emitters,
-- timelines, caps), the shared emitter/rate/screen helpers in SpellFxKit, the one registry/folder/Heartbeat in SpellFxCore
-- and the shared shake and colour pulse in ScreenFx. The prepare entry points stay in SpellFxSpells (which passes the
-- rig the Build and the resolved path or flight). This module owns no connection and no folder; every instance it
-- creates is registered in the entry, so every cleanup path destroys it. Nothing runs on require.
--
--   storm  cast (charge): sparks gather at the caster's tip, a core swells, the light ramps.
--          release     : flash and a spark burst at the tip, the bolts shoot out.
--          strike/hold : branching jittered bolts with forks, crackle sparks along the path, a flash and sparks at every
--                        hop, a lingering afterglow at every node.
--          final hit   : flash, soft expanding shells, a ring, stretched sparks, residue, ONE shake, ONE colour pulse.
--   moon   cast (windup): sparks gather at the tip, a core swells and turns into the crescent, light ramps.
--          release     : flash and a small recoil burst.
--          flight      : a large two-layer crescent facing the flight, silver-blue ribbons from both horns, orbiting
--                        motes, moonlit mist, glints, moving light.
--          impact      : flash, soft expanding shells, ring, stretched sparks, motes, residue, ONE shake and colour pulse.
-- Reduced motion: no shake, no pulse, no flash balls or flash sprites, fewer bolts, forks, motes and particles.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Logic = require(Eldoria:WaitForChild("SpellFxLogic"))
local Layout = require(Eldoria:WaitForChild("SpellLayout"))
local EmberDefs = require(Eldoria:WaitForChild("SpellEmberDefs"))
local BoltDefs = require(Eldoria:WaitForChild("SpellBoltDefs"))
local Core = require(script.Parent:WaitForChild("SpellFxCore"))
local ScreenFx = require(script.Parent:WaitForChild("ScreenFx"))
local Kit = require(script.Parent:WaitForChild("SpellFxKit"))

local V3 = Vector3.new
local NEON = Enum.Material.Neon
local BALL = Enum.PartType.Ball
local BLOCK = Enum.PartType.Block
local PI = math.pi

local SpellFxBolts = {}

local v3, unit, mix = Kit.v3, Kit.unit, Kit.mix

-- Soft impact solids and ring shared by both rigs: flash orb (not under reduced motion), two faint expanding shells, one
-- flat ring, all driven by update(secondsSinceImpact). Nothing here is an opaque dome: the shells start at 0.8+ transparency.
type Impact = { update: (since: number) -> (), hide: () -> () }

local function newImpact(b: Kit.Build, kind: string, at: Vector3, spec: any, namePrefix: string): Impact
	local entry = b.entry
	local tl = BoltDefs.timeline[kind]
	local flashOrb: Part? = if b.calm
		then nil
		else Core.addOrb(entry, namePrefix .. "FlashOrb", at, spec.shells.flash)
	local inner = Core.addOrb(entry, namePrefix .. "ShellInner", at, spec.shells.inner)
	local outer = Core.addOrb(entry, namePrefix .. "ShellOuter", at, spec.shells.outer)
	local rs, sizes = spec.ring, spec.shellSizes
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
					Core.placeOrb(entry, flash, at, Core.lerp(5, 9, u), Core.lerp(0.5, 0.88, u))
				else
					flash.Transparency = 1
				end
			end
			local u1 = math.clamp(since / tl.shellInner, 0, 1)
			if u1 < 1 then
				local size = Core.lerp(sizes.inner0, sizes.inner1, Layout.easeOutCubic(u1))
				Core.placeOrb(entry, inner, at, size, Core.lerp(0.8, 1, u1))
			else
				inner.Transparency = 1
			end
			local u2 = math.clamp(since / tl.shellOuter, 0, 1)
			if u2 < 1 then
				local size = Core.lerp(sizes.outer0, sizes.outer1, Layout.easeOutCubic(u2))
				Core.placeOrb(entry, outer, at, size, Core.lerp(0.9, 1, u2))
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

-- storm_thread --------------------------------------------------------------------------------------------------------

type Fork = { lines: { Core.BeamLine }, leg: number }

-- d = { path (path[1] is the caster's tip and is rewritten every frame), current? () -> Vector3?, segs, position }.
function SpellFxBolts.storm(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = BoltDefs.build("storm", b.pal, EmberDefs)
	local tl = BoltDefs.timeline.storm
	local p = b.spell.params
	local path: { Layout.Vec } = d.path
	local segs: number = d.segs
	local nodesCount = #path
	local legs = nodesCount - 1
	local count = legs * segs
	local calm: boolean = b.calm
	local goal = v3(path[nodesCount])
	local key = entry
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key) -- shake and colour pulse end on stop, stopAll, expiry, failure and eviction alike
	end)

	-- Hosts and emitters ---------------------------------------------------------------------------------------------
	local host = Core.addPart(entry, "StormAnchor", CFrame.new(d.position), V3(0.5, 0.5, 0.5))
	local crackleHost = Core.addPart(entry, "StormCrackle", CFrame.new(d.position), V3(0.5, 0.5, 0.5))
	local impactHost = Core.addPart(entry, "StormImpact", CFrame.new(goal), V3(2, 2, 2))
	local mainItems, hopItems = {}, {}
	for _, item in ipairs(spec.emitters) do
		table.insert(if item.host == "hop" then hopItems else mainItems, item)
	end
	local groups = Kit.buildEmitters(
		b,
		mainItems,
		{ gather = host, crackle = crackleHost, impact = impactHost },
		EmberDefs.textures,
		BoltDefs.RATE_PHASES
	)
	local cast = groups.rate.cast or {}
	local hops: { { Kit.LateEmitter } } = {}
	local hopParts: { Part } = {}
	for index = 2, nodesCount do
		local part = Core.addPart(entry, "StormHop" .. index, CFrame.new(v3(path[index])), V3(0.5, 0.5, 0.5))
		hopParts[index] = part
		local own = Kit.buildEmitters(b, hopItems, { hop = part }, EmberDefs.textures, BoltDefs.RATE_PHASES)
		hops[index] = own.late.hop or {}
	end
	local _, bodyState = Core.addLight(entry, "SpellLight", spec.lights.body, host, b.pulse, 1, nil)
	bodyState.base = 0
	bodyState.light.Brightness = 0
	local _, impactState =
		Core.addLight(entry, "ImpactLight", spec.lights.impact, impactHost, b.pulse, 1, nil)
	impactState.base = 0
	impactState.light.Brightness = 0

	-- Bolts: outer glow and bright inner line per segment, plus branching forks ----------------------------------------
	local outer, inner = {}, {}
	for i = 1, count do
		outer[i] = Core.addBeamLine(entry, "Outer" .. i, host, p.width, b.pal.glow, b.pal.accent, 0.3)
		inner[i] = Core.addBeamLine(entry, "Inner" .. i, host, p.width * 0.36, b.pal.core, b.pal.core, 0.05)
	end
	local fs = spec.fork
	local forks: { Fork } = {}
	local forkCount = math.min(legs * (if calm then 1 else fs.perLeg), BoltDefs.limits.storm.maxForks)
	for f = 1, forkCount do
		local lines: { Core.BeamLine } = {}
		for s = 1, fs.segments do
			table.insert(
				lines,
				Core.addBeamLine(entry, "Fork" .. f .. "_" .. s, host, fs.width, b.pal.glow, b.pal.core, 0.2)
			)
		end
		table.insert(forks, { lines = lines, leg = (f - 1) % legs + 1 })
	end

	-- Nodes, tip core and halo ------------------------------------------------------------------------------------------
	local nodes: { Part } = {}
	for i = 1, nodesCount do
		nodes[i] = Core.addSolid(
			entry,
			"Node" .. i,
			BALL,
			NEON,
			b.pal.core,
			CFrame.new(v3(path[i])),
			V3(0.2, 0.2, 0.2)
		)
	end
	local halo = Core.addSolid(entry, "StormHalo", BALL, NEON, b.pal.glow, CFrame.new(), V3(0.2, 0.2, 0.2))
	local impact = newImpact(b, "storm", goal, spec, "Storm")
	local releaseFlash: Part? = if calm
		then nil
		else Core.addOrb(entry, "StormReleaseFlash", d.position, spec.shells.flash)

	-- State -----------------------------------------------------------------------------------------------------------------------
	local interval = p.interval * (if calm then 2.5 else 1)
	local jag: { Layout.Vec } = {}
	local lastJitter = -1e9
	local hopAt: { number } = {}
	local releasedAt: number? = nil
	local struckAt: number? = nil
	local glowOff = false
	local residueOff = false
	local rng = b.rng
	local nodeSize: number = p.nodeSize

	local function jitter()
		jag = Layout.jaggedPath(path, segs, p.amplitude, rng)
		for i = 1, count do
			local a, c = v3(jag[i]), v3(jag[i + 1])
			outer[i].from.WorldPosition = a
			outer[i].to.WorldPosition = c
			inner[i].from.WorldPosition = a
			inner[i].to.WorldPosition = c
		end
		for _, fork in ipairs(forks) do
			local base = (fork.leg - 1) * segs
			local index = base + 1 + math.clamp(1 + math.floor(rng() * (segs - 1)), 1, math.max(1, segs - 1))
			local from = v3(jag[math.min(index, #jag)])
			local direction = unit(V3(rng() - 0.5, rng() - 0.5, rng() - 0.5), V3(0, 1, 0))
			local length = fs.minLength + rng() * (fs.maxLength - fs.minLength)
			local at = from
			for _, line in ipairs(fork.lines) do
				local nextAt = at
					+ direction * (length / #fork.lines)
					+ V3(rng() - 0.5, rng() - 0.5, rng() - 0.5) * 0.7
				line.from.WorldPosition = at
				line.to.WorldPosition = nextAt
				at = nextAt
			end
		end
	end

	Kit.run(b, function(now: number, _age: number, phase: string, u: number)
		if d.current ~= nil then
			local tip = d.current()
			if tip ~= nil then
				path[1] = Core.toVec(tip)
				entry.position = tip
			end
		end
		local tipAt = v3(path[1])
		host.CFrame = CFrame.new(tipAt)
		local charging = phase == "charge"
		local shown = if charging then 0 elseif phase == "strike" then Layout.easeOut(u) else 1
		local fade = if phase == "fade" then 1 - Layout.smooth(u) else 1
		if now - lastJitter >= interval then
			lastJitter = now
			jitter()
			if not charging and fade > 0.2 then
				local pick = jag[1 + math.floor(rng() * math.max(1, #jag - 1))]
				if pick ~= nil then
					crackleHost.CFrame = CFrame.new(v3(pick))
					Kit.emitLate(b, groups.late.crackle, 1, nil)
				end
			end
		end

		-- Beams and forks reach out with the strike and taper out in the fade.
		local reach = math.ceil(count * shown)
		for i = 1, count do
			local width = if i <= reach then p.width * Layout.taper(i, count) * fade else 0
			outer[i].beam.Width0, outer[i].beam.Width1 = width, width
			inner[i].beam.Width0, inner[i].beam.Width1 = width * 0.36, width * 0.36
		end
		for _, fork in ipairs(forks) do
			local open = ((fork.leg - 1) * segs + 1) <= reach
			for s, line in ipairs(fork.lines) do
				local w = if open then fs.width * fade * (1 - 0.6 * (s - 1) / #fork.lines) else 0
				line.beam.Width0, line.beam.Width1 = w, w * 0.4
			end
		end

		-- Cast: gathering particles and a core that swells at the tip, light ramping up.
		if charging then
			Kit.setRate(cast, 0.35 + 0.65 * u)
			local pop = Layout.easeOutBack(u)
			Core.placeOrb(entry, nodes[1], tipAt, Core.lerp(0.2, nodeSize * spec.core.growSize, pop), 0.3)
			Core.placeOrb(entry, halo, tipAt, math.max(0.2, nodeSize * spec.core.haloSize * pop * u), 0.85)
			bodyState.base = spec.lights.body.brightness * 0.8 * u * u
		elseif releasedAt == nil then
			releasedAt = now
			Kit.setRate(cast, 0)
			Kit.emitLate(b, groups.late.release, 1, BoltDefs.FLASHES)
		end
		local sinceRelease = if releasedAt ~= nil then now - releasedAt else 0
		if releasedAt ~= nil then
			if releaseFlash ~= nil then
				if sinceRelease < 0.1 then
					Core.placeOrb(entry, releaseFlash, tipAt, Core.lerp(3, 6, sinceRelease / 0.1), 0.6)
				else
					releaseFlash.Transparency = 1
				end
			end
			Core.placeOrb(
				entry,
				halo,
				tipAt,
				nodeSize * 3 * fade * (1 - math.min(1, sinceRelease / 0.4)),
				0.9
			)
			bodyState.base = spec.lights.body.brightness * shown * fade
		end

		-- Nodes: every hop flashes once when the bolt reaches it, the flare decays quickly, the afterglow lingers.
		for i = 1, nodesCount do
			if i > 1 and hopAt[i] == nil and (i - 1) / math.max(1, nodesCount - 1) <= shown then
				hopAt[i] = now
				Kit.emitLate(b, hops[i], 1, BoltDefs.FLASHES)
			end
			if i > 1 then
				local flare = if hopAt[i] ~= nil then math.clamp(1 - (now - hopAt[i]) / 0.25, 0, 1) else 0
				local at = v3(jag[(i - 1) * segs + 1] or path[i])
				hopParts[i].CFrame = CFrame.new(at)
				local reached = hopAt[i] ~= nil
				Core.placeOrb(
					entry,
					nodes[i],
					at,
					if reached then nodeSize * fade * (1 + (if calm then 0 else 1.4 * flare)) else 0.05,
					if reached then 0.35 else 1
				)
			elseif releasedAt ~= nil then
				Core.placeOrb(entry, nodes[1], tipAt, nodeSize * fade, 0.35)
			end
		end

		-- The final hit: impact particles, soft shells, ring, light, ONE shake and ONE colour pulse.
		if phase ~= "strike" and not charging and struckAt == nil then
			struckAt = now
			Kit.emitLate(b, groups.late.impact, 1, BoltDefs.FLASHES)
			Kit.screenImpact(b, key, BoltDefs.shake.storm, BoltDefs.colour.storm, goal)
		end
		if struckAt ~= nil then
			local since = now - struckAt
			impact.update(since)
			impactState.base = spec.lights.impact.brightness * Logic.fadeFactor(since, tl.light)
			if not residueOff and since >= tl.residue then
				residueOff = true
				for _, late in ipairs(groups.late.impact or {}) do
					if late.rate > 0 then
						late.emitter.Rate = 0
					end
				end
			end
		end
		if not glowOff and phase == "fade" and u > 0.4 then
			glowOff = true
			for _, list in pairs(hops) do
				for _, late in ipairs(list) do
					if late.rate > 0 then
						late.emitter.Rate = 0
					end
				end
			end
		end
	end)
end

-- moon_crescent -------------------------------------------------------------------------------------------------------

type Horn = { a: Attachment, c: Attachment, block: Layout.CrescentBlock }

-- d = { start, current?, goal, windup, flight } like the ember rig.
function SpellFxBolts.moon(b: Kit.Build, d: any)
	local entry: Core.Entry = b.entry
	local spec = BoltDefs.build("moon", b.pal, EmberDefs)
	local tl = BoltDefs.timeline.moon
	local p = b.spell.params
	local calm: boolean = b.calm
	local goal: Vector3 = d.goal
	local key = entry
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key)
	end)

	-- Hosts, emitters, lights ------------------------------------------------------------------------------------------
	local body = Core.addPart(entry, "SpellBody", CFrame.new(d.start), V3(0.8, 0.8, 0.8))
	local gatherPart = Core.addPart(entry, "Gather", CFrame.new(d.start), V3(3.6, 3.6, 3.6))
	local anchor = Core.addPart(entry, "MoonImpact", CFrame.new(goal), V3(2.5, 2.5, 2.5))
	local groups = Kit.buildEmitters(
		b,
		spec.emitters,
		{ gather = gatherPart, body = body, impact = anchor },
		EmberDefs.textures,
		BoltDefs.RATE_PHASES
	)
	local cast, flight = groups.rate.cast or {}, groups.rate.flight or {}
	local _, bodyState = Core.addLight(entry, "SpellLight", spec.lights.body, body, b.pulse, 1, nil)
	bodyState.base = 0
	bodyState.light.Brightness = 0
	local _, impactState = Core.addLight(entry, "ImpactLight", spec.lights.impact, anchor, b.pulse, 1, nil)
	impactState.base = 0
	impactState.light.Brightness = 0

	-- The crescent: a soft outer layer and a bright inner edge of the catalogue arc, scaled up ------------------------
	local cs, colours = spec.crescent, spec.colours
	local radius = p.radius * cs.scale
	local blocks = Layout.crescentBlocks(radius, p.arcDegrees, p.blocks, 0.5 * 1.3)
	local tiny = V3(0.2, 0.2, 0.2)
	local coreParts: { Part } = {}
	local outerParts: { Part } = {}
	for i = 1, #blocks do
		outerParts[i] = Core.addSolid(
			entry,
			"CrescentGlow" .. i,
			BLOCK,
			NEON,
			if i % 2 == 0 then colours.edge else colours.mist,
			CFrame.new(),
			tiny
		)
		coreParts[i] = Core.addSolid(
			entry,
			"Crescent" .. i,
			BLOCK,
			NEON,
			mix(colours.core, colours.edge, 0.3 * (i % 2)),
			CFrame.new(),
			tiny
		)
	end
	local halo = Core.addSolid(entry, "CrescentHalo", BALL, NEON, colours.halo, CFrame.new(), tiny)
	local swell = Core.addSolid(entry, "MoonCore", BALL, NEON, colours.core, CFrame.new(), tiny)
	local motes: { Part } = {}
	for i = 1, (if calm then 2 else spec.orbit.count) do
		motes[i] = Core.addSolid(entry, "MoonMote" .. i, BALL, NEON, colours.core, CFrame.new(), tiny)
	end
	local function placeCrescent(cf: CFrame, grow: number, age: number)
		local g = math.max(0.1, grow)
		-- local +Y of the layout (the convex centre of the arc) points along the flight (-Z of cf)
		local turned = cf * CFrame.Angles(-PI / 2, 0, 0)
		for i, block in ipairs(blocks) do
			local at = turned
				* CFrame.new(block.x * g, block.y * g - radius * 0.4 * g, 0)
				* CFrame.Angles(0, 0, -block.angle)
			Core.placeSolid(
				entry,
				outerParts[i],
				at,
				V3(block.length * g, block.width * g * cs.outerWidth, cs.thickness * 1.6 * g),
				cs.outerTransparency
			)
			Core.placeSolid(
				entry,
				coreParts[i],
				at,
				V3(block.length * g, block.width * g, cs.thickness * g),
				cs.coreTransparency
			)
		end
		Core.placeOrb(entry, halo, cf.Position, 1.4 * cs.scale * g, 0.93)
		for i, mote in ipairs(motes) do
			local angle = age * spec.orbit.speed * b.motion + (i - 1) * 2 * PI / #motes
			local reach = spec.orbit.radius * cs.scale * g
			Core.placeOrb(
				entry,
				mote,
				(cf * CFrame.new(math.cos(angle) * reach, math.sin(angle) * reach, 0)).Position,
				spec.orbit.size * g,
				0.15
			)
		end
	end
	local function hideCrescent()
		halo.Transparency = 1
		swell.Transparency = 1
		for _, part in ipairs(coreParts) do
			part.Transparency = 1
		end
		for _, part in ipairs(outerParts) do
			part.Transparency = 1
		end
		for _, mote in ipairs(motes) do
			mote.Transparency = 1
		end
	end

	-- Trails: the straight pair of the element plus one ribbon from each horn -----------------------------------------
	local trails: { Trail } = {}
	for index, name in ipairs({ "trailOuter", "trailInner" }) do
		local trailSpec: any = table.clone(b.el.projectile[name])
		trailSpec.width *= if index == 1 then 2.4 else 1.5
		table.insert(trails, Core.newTrail(body, name, trailSpec, 0, b.trail, entry))
	end
	local hs = spec.horns
	local horns: { Horn } = {}
	for index, block in ipairs({ blocks[1], blocks[#blocks] }) do
		local a = Instance.new("Attachment")
		a.Name = "HornA" .. index
		a.Parent = body
		local c = Instance.new("Attachment")
		c.Name = "HornB" .. index
		c.Parent = body
		local trail = Instance.new("Trail")
		trail.Name = "Horn" .. index
		trail.Attachment0 = a
		trail.Attachment1 = c
		trail.Lifetime = hs.lifetime * b.trail
		trail.MinLength = 0.05
		trail.FaceCamera = true
		trail.LightEmission = 1
		trail.LightInfluence = 0
		trail.Color = ColorSequence.new(Kit.color3(hs.color0), Kit.color3(hs.color1))
		trail.Transparency = NumberSequence.new(0.15, 1)
		trail.Parent = body
		table.insert(entry.toggles, trail)
		table.insert(trails, trail)
		table.insert(horns, { a = a, c = c, block = block })
	end
	local function placeHorns(grow: number)
		local g = math.max(0.1, grow)
		for _, horn in ipairs(horns) do
			-- body-local: layout (x, y) of the turned frame is (x, 0, -y)
			local x, z = horn.block.x * g, -(horn.block.y * g - radius * 0.4 * g)
			horn.a.Position = V3(x, 0.3 * g, z)
			horn.c.Position = V3(x, -0.3 * g, z)
		end
	end

	local impact = newImpact(b, "moon", goal, spec, "Moon")

	-- Timeline ----------------------------------------------------------------------------------------------------------------
	local from: Vector3 = d.start
	local facing = unit(goal - from, V3(0, 0, -1))
	local flightAt: number? = nil
	local arrivedAt: number? = nil
	local residueOff = false
	Kit.run(b, function(now: number, age: number, phase: string, u: number)
		if phase == "windup" then
			local tip = if d.current ~= nil then d.current() else nil
			if tip ~= nil then
				from = tip
			end
			-- direction comes from the target, never from the tool's orientation
			facing = unit(goal - from, facing)
			entry.position = from
			gatherPart.CFrame = CFrame.new(from)
			local cf = CFrame.lookAt(from, from + facing)
			body.CFrame = cf
			local assemble = Layout.smooth(math.clamp((u - 0.3) / 0.7, 0, 1))
			placeCrescent(cf, assemble, age)
			placeHorns(assemble)
			-- the core swells with overshoot, then gives way to the crescent
			local pop = Layout.easeOutBack(math.min(1, u * 1.4))
			Core.placeOrb(
				entry,
				swell,
				from,
				math.max(0.2, 1.6 * cs.scale * pop * (1 - assemble * 0.8)),
				0.25
			)
			Kit.setRate(cast, 0.35 + 0.65 * u)
			bodyState.base = spec.lights.body.brightness * 0.8 * u * u
		elseif phase == "flight" then
			if flightAt == nil then
				flightAt = now
				Kit.setRate(cast, 0)
				Kit.setRate(flight, 1)
				Kit.emitLate(b, groups.late.release, 1, BoltDefs.FLASHES)
				swell.Transparency = 1
			end
			local elapsed = age - d.windup
			local at =
				Core.fromVec(Logic.flightPosition(Core.toVec(from), Core.toVec(goal), elapsed, d.flight))
			entry.position = at
			local cf = CFrame.lookAt(at, at + facing)
			body.CFrame = cf
			placeCrescent(cf, 1, age)
			placeHorns(1)
			bodyState.base = spec.lights.body.brightness
		else
			local first = arrivedAt == nil
			if first then
				arrivedAt = now
				hideCrescent()
				for _, trail in ipairs(trails) do
					trail.Enabled = false
				end
				Kit.setRate(flight, 0)
				Kit.setRate(cast, 0)
				bodyState.base = 0
				entry.position = goal
				Kit.emitLate(b, groups.late.impact, 1, BoltDefs.FLASHES)
				Kit.screenImpact(b, key, BoltDefs.shake.moon, BoltDefs.colour.moon, goal)
			end
			local since = now - (arrivedAt :: number)
			impact.update(since)
			impactState.base = spec.lights.impact.brightness * Logic.fadeFactor(since, tl.light)
			if not residueOff and since >= tl.residue then
				residueOff = true
				for _, late in ipairs(groups.late.impact or {}) do
					if late.rate > 0 then
						late.emitter.Rate = 0
					end
				end
			end
			if first then
				b.arrive() -- last: the callback may stop() or recast, which destroys this entry's instances
			end
		end
	end)
end

return SpellFxBolts
