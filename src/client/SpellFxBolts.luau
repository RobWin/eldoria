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
--          final hit   : flash, soft expanding shells, a ring, stretched sparks, residue, ONE shake, ONE colour pulse, and a
--                        sky strike (a jagged bolt from above, visual only, re-struck twice during "hold", BoltDefs.sky).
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

-- storm_thread --------------------------------------------------------------------------------------------------------

-- One tapered beam body on its own part: `length` and `shape.tipExtend` are rewritten at every re-jitter, `hidden` avoids
-- rewriting a hidden taper every frame.
type Seg = { part: Part, taper: Kit.Taper, shape: any, length: number, hidden: boolean }
type Fork = { part: Part, taper: Kit.Taper, shape: any, length: number, hidden: boolean, leg: number }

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
	local skyHost = Core.addPart(entry, "StormSky", CFrame.new(goal), V3(0.5, 0.5, 0.5))
	local mainItems, hopItems = {}, {}
	for _, item in ipairs(spec.emitters) do
		table.insert(if item.host == "hop" then hopItems else mainItems, item)
	end
	-- The engine sprite map plus the shared own textures (a copy); the own textures are preloaded (non-blocking).
	local sprites = Kit.spriteMap(EmberDefs.textures)
	Kit.preloadShared()
	local groups = Kit.buildEmitters(
		b,
		mainItems,
		{ gather = host, crackle = crackleHost, impact = impactHost, sky = skyHost },
		sprites,
		BoltDefs.RATE_PHASES
	)
	local cast = groups.rate.cast or {}
	local hops: { { Kit.LateEmitter } } = {}
	local hopParts: { Part } = {}
	for index = 2, nodesCount do
		local part = Core.addPart(entry, "StormHop" .. index, CFrame.new(v3(path[index])), V3(0.5, 0.5, 0.5))
		hopParts[index] = part
		local own = Kit.buildEmitters(b, hopItems, { hop = part }, sprites, BoltDefs.RATE_PHASES)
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
	-- Every segment is a tapered, flickering spindle (SpellFxKit.addTaper) on its own invisible part: a soft textured glow
	-- (hidden until its texture has loaded), a shell and a bright core. Forks are single tapers, thick at the bolt.
	local bs = spec.bolt
	local segments: { Seg } = {}
	for i = 1, count do
		local part = Core.addPart(entry, "StormSeg" .. i, CFrame.new(v3(path[1])), V3(0.3, 0.3, 0.3))
		local taper = Kit.addTaper(entry, part, "Seg" .. i, {
			{
				name = "BoltGlow",
				mult = bs.glowWidth,
				texture = sprites.spell_glow,
				color = b.pal.glow,
				alpha = bs.glowAlpha,
			},
			{
				name = "BoltShell",
				mult = bs.shellWidth,
				texture = "",
				color = b.pal.accent,
				alpha = bs.shellAlpha,
			},
			{
				name = "BoltCore",
				mult = bs.coreWidth,
				texture = "",
				color = b.pal.core,
				alpha = bs.coreAlpha,
			},
		})
		segments[i] = { part = part, taper = taper, shape = bs.shape, length = 1, hidden = true }
	end
	local fs = spec.fork
	local forks: { Fork } = {}
	local forkCount = math.min(legs * (if calm then 1 else fs.perLeg), BoltDefs.limits.storm.maxForks)
	for f = 1, forkCount do
		local part = Core.addPart(entry, "Fork" .. f, CFrame.new(v3(path[1])), V3(0.3, 0.3, 0.3))
		local taper = Kit.addTaper(entry, part, "Fork" .. f, {
			{ name = "ForkShell", mult = bs.shellWidth, texture = "", color = b.pal.glow, alpha = 0.3 },
			{ name = "ForkCore", mult = bs.coreWidth, texture = "", color = b.pal.core, alpha = 0.05 },
		})
		table.insert(forks, {
			part = part,
			taper = taper,
			shape = bs.forkShape,
			length = 1,
			hidden = true,
			leg = (f - 1) % legs + 1,
		})
	end

	-- Sky strike (VISUAL ONLY): a jagged bolt from above the final hit down to it, all instances created once per cast and
	-- hidden (transparency 1, no per-frame work) while inactive. It is shown at the final hit and re-struck (BoltDefs.sky).
	local sky = BoltDefs.sky
	local skySegs: { Seg } = {}
	for i = 1, sky.segments do
		local part = Core.addPart(entry, "SkySeg" .. i, CFrame.new(goal), V3(0.3, 0.3, 0.3))
		local taper = Kit.addTaper(entry, part, "Sky" .. i, {
			{
				name = "SkyGlow",
				mult = bs.glowWidth,
				texture = sprites.spell_glow,
				color = b.pal.glow,
				alpha = bs.glowAlpha,
			},
			{
				name = "SkyShell",
				mult = bs.shellWidth,
				texture = "",
				color = b.pal.accent,
				alpha = bs.shellAlpha,
			},
			{ name = "SkyCore", mult = bs.coreWidth, texture = "", color = b.pal.core, alpha = bs.coreAlpha },
		})
		skySegs[i] = { part = part, taper = taper, shape = bs.shape, length = 1, hidden = true }
	end
	local skyForks: { Seg } = {}
	for i = 1, sky.branches do
		local part = Core.addPart(entry, "SkyFork" .. i, CFrame.new(goal), V3(0.3, 0.3, 0.3))
		local taper = Kit.addTaper(entry, part, "SkyFork" .. i, {
			{ name = "SkyForkShell", mult = bs.shellWidth, texture = "", color = b.pal.glow, alpha = 0.3 },
			{ name = "SkyForkCore", mult = bs.coreWidth, texture = "", color = b.pal.core, alpha = 0.05 },
		})
		skyForks[i] = { part = part, taper = taper, shape = bs.forkShape, length = 1, hidden = true }
	end

	-- Rune circle: a small sigil at the staff tip facing the shot and, with a usable groundY (see BoltDefs.runeGround), a
	-- circle on the ground that is latched where the cast began and never follows the tip. Flat textured Beam discs.
	local rd = spec.runeDiscs
	local groundY: number? = BoltDefs.runeGround(d.groundY, path[1].y)
	local tipPart = Core.addPart(entry, "StormRuneTip", CFrame.new(v3(path[1])), V3(0.3, 0.3, 0.3))
	local tipDisc = Kit.addDisc(entry, tipPart, "StormRuneTipDisc", sprites[rd.tip.texture], rd.tip)
	local feetPart: Part? = nil
	local feetDisc: Kit.Disc? = nil
	if groundY ~= nil then
		local part = Core.addPart(entry, "StormRuneFeet", CFrame.new(v3(path[1])), V3(0.3, 0.3, 0.3))
		feetPart = part
		feetDisc = Kit.addDisc(entry, part, "StormRuneFeetDisc", sprites[rd.feet.texture], rd.feet)
	end
	local groundLatch = Kit.newLatch()
	local tipRuneOff, feetRuneOff = false, false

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
	local impact = Kit.newImpact(b, tl, goal, spec, "Storm")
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
	local liftAmount = 0 -- brightness lift of the last re-jitter (decays over one interval; 0 under reduced motion)
	local skyShownAt: number? = nil
	local skyDone = 0 -- strikes fired
	local lastStrikeAt: number? = nil
	local strikes = if calm then sky.calmStrikes else sky.strikes

	-- Draws a fresh sky bolt and fires the small sky emitters (one strike).
	local function skyStrike(now: number)
		local top = { x = goal.X, y = goal.Y + sky.height, z = goal.Z }
		local pts = Layout.jaggedPath({ top, path[nodesCount] }, sky.segments, sky.amplitude, rng)
		for i = 1, sky.segments do
			local a, c = v3(pts[i]), v3(pts[i + 1])
			local seg = skySegs[i]
			local length = (c - a).Magnitude
			local extra = length * bs.overlap
			seg.part.CFrame = CFrame.lookAt(c, c + unit(c - a, V3(0, -1, 0)))
			seg.shape = BoltDefs.withTipExtend(bs.shape, extra)
			seg.length = length + extra
		end
		for i, fork in ipairs(skyForks) do
			local from = v3(pts[math.min(2 + 2 * i, #pts)])
			local direction = unit(V3(rng() - 0.5, -0.5 - 0.5 * rng(), rng() - 0.5), V3(0, -1, 0))
			local length = sky.branchLength.min + rng() * (sky.branchLength.max - sky.branchLength.min)
			local at = from + direction * length
			fork.part.CFrame = CFrame.lookAt(at, at + direction)
			fork.length = length
		end
		skyShownAt = now
		lastStrikeAt = now
		Kit.emitLate(b, groups.late.sky, 1, BoltDefs.FLASHES)
	end
	local function skyHide()
		skyShownAt = nil
		for _, seg in ipairs(skySegs) do
			seg.hidden = true
			Kit.hideTaper(seg.taper)
		end
		for _, fork in ipairs(skyForks) do
			fork.hidden = true
			Kit.hideTaper(fork.taper)
		end
	end
	local function skyPlace(now: number, elapsed: number)
		local grow = 1 - 0.25 * math.clamp(elapsed / sky.show, 0, 1)
		local width = p.width * sky.widthScale
		for _, seg in ipairs(skySegs) do
			seg.hidden = false
			Kit.placeTaper(seg.taper, seg.shape, width, grow, seg.length, now, calm)
		end
		for _, fork in ipairs(skyForks) do
			fork.hidden = false
			Kit.placeTaper(fork.taper, fork.shape, width * 0.6, grow, fork.length, now, calm)
		end
	end

	local function jitter()
		jag = Layout.jaggedPath(path, segs, p.amplitude, rng)
		liftAmount = if calm then 0 else bs.lift.min + rng() * (bs.lift.max - bs.lift.min)
		for i = 1, count do
			-- the spindle ends at the node `c`, its tail runs back to `a`; both ends overlap the neighbours
			local a, c = v3(jag[i]), v3(jag[i + 1])
			local seg = segments[i]
			local length = (c - a).Magnitude
			local extra = length * bs.overlap
			seg.part.CFrame = CFrame.lookAt(c, c + unit(c - a, V3(0, 0, -1)))
			seg.shape = BoltDefs.withTipExtend(bs.shape, extra)
			seg.length = length + extra
		end
		for _, fork in ipairs(forks) do
			local base = (fork.leg - 1) * segs
			local index = base + 1 + math.clamp(1 + math.floor(rng() * (segs - 1)), 1, math.max(1, segs - 1))
			local from = v3(jag[math.min(index, #jag)])
			local direction = unit(V3(rng() - 0.5, rng() - 0.5, rng() - 0.5), V3(0, 1, 0))
			local length = fs.minLength + rng() * (fs.maxLength - fs.minLength)
			local at = from + direction * length
			-- pointed end at `at`, thick end on the bolt
			fork.part.CFrame = CFrame.lookAt(at, at + direction)
			fork.length = length
		end
	end

	Kit.run(b, function(now: number, age: number, phase: string, u: number)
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
		local lift = liftAmount * math.clamp(1 - (now - lastJitter) / interval, 0, 1)
		for i = 1, count do
			local seg = segments[i]
			if i <= reach and fade > 0.02 then
				seg.hidden = false
				Kit.placeTaper(
					seg.taper,
					seg.shape,
					p.width,
					BoltDefs.pathTaper(i, count, bs.taperFloor) * fade,
					seg.length,
					now,
					calm,
					lift
				)
			elseif not seg.hidden then
				seg.hidden = true
				Kit.hideTaper(seg.taper)
			end
		end
		for _, fork in ipairs(forks) do
			if ((fork.leg - 1) * segs + 1) <= reach and fade > 0.02 then
				fork.hidden = false
				Kit.placeTaper(fork.taper, fork.shape, fs.width, fade, fork.length, now, calm)
			elseif not fork.hidden then
				fork.hidden = true
				Kit.hideTaper(fork.taper)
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

		-- Runes: the sigil at the tip and the ground circle build up during the charge; at the release the tip rune is
		-- spent quickly, the ground circle (never moved after the first step) glows on and fades out.
		local grow = if charging then Layout.easeOutBack(math.min(1, u * 1.6)) else 1
		local tipFade = BoltDefs.fadeSince(sinceRelease, rd.fade)
		local feetFade = BoltDefs.fadeSince(sinceRelease, rd.afterglow)
		local built = if charging then Core.lerp(0.9, rd.tip.transparency, u) else rd.tip.transparency
		if groundY ~= nil and feetPart ~= nil and feetDisc ~= nil then
			Kit.latch(groundLatch, tipAt)
			if feetFade < 1 then
				local spin = age * rd.feet.spin * b.motion
				feetPart.CFrame = Kit.groundFrame(Kit.latch(groundLatch, tipAt), groundY, spin)
				Kit.poseFlat(
					feetDisc,
					rd.feet.diameter * 0.5 * math.max(0.05, grow) * (1 + 0.15 * feetFade),
					spin,
					0.02
				)
				Kit.discAlpha(feetDisc, Core.lerp(math.min(1, built + 0.05), 1, feetFade ^ 0.7))
			elseif not feetRuneOff then
				feetRuneOff = true
				Kit.discAlpha(feetDisc, 1)
			end
		end
		if tipFade < 1 then
			tipPart.CFrame = CFrame.lookAt(tipAt, tipAt + unit(v3(path[2]) - tipAt, V3(0, 0, -1)))
			Kit.poseFacing(
				tipDisc,
				rd.tip.diameter * 0.5 * math.max(0.05, grow) * (1 + 0.8 * tipFade),
				age * rd.tip.spin * b.motion,
				rd.tip.offset
			)
			Kit.discAlpha(tipDisc, Core.lerp(built, 1, tipFade))
		elseif not tipRuneOff then
			tipRuneOff = true
			Kit.discAlpha(tipDisc, 1)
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
			-- The sky strikes re-pulse the impact light (short falloff each); the particles of the impact are not re-fired.
			local pulse = if lastStrikeAt ~= nil
				then Logic.fadeFactor(now - lastStrikeAt, sky.lightFade)
				else 0
			impactState.base = spec.lights.impact.brightness
				* math.max(Logic.fadeFactor(since, tl.light), pulse)
			if skyDone < #strikes and phase == "hold" and since >= strikes[skyDone + 1] then
				skyDone += 1
				skyStrike(now)
			end
			if skyShownAt ~= nil then
				local elapsed = now - skyShownAt
				if elapsed < sky.show and phase == "hold" then
					skyPlace(now, elapsed)
				else
					skyHide()
				end
			end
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
	local sprites = Kit.spriteMap(EmberDefs.textures)
	Kit.preloadShared()
	local body = Core.addPart(entry, "SpellBody", CFrame.new(d.start), V3(0.8, 0.8, 0.8))
	local gatherPart = Core.addPart(entry, "Gather", CFrame.new(d.start), V3(3.6, 3.6, 3.6))
	local anchor = Core.addPart(entry, "MoonImpact", CFrame.new(goal), V3(2.5, 2.5, 2.5))
	local groups = Kit.buildEmitters(
		b,
		spec.emitters,
		{ gather = gatherPart, body = body, impact = anchor },
		sprites,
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
	-- The blade itself: two flat textured discs (soft wide glow, sharp crescent) in the plane of the flight on the body part;
	-- they stay invisible until their texture has loaded, the thin block edge below is the fallback.
	local softDisc = Kit.addDisc(entry, body, "CrescentGlowDisc", sprites[cs.soft.texture], cs.soft)
	local sharpDisc = Kit.addDisc(entry, body, "CrescentDisc", sprites[cs.sharp.texture], cs.sharp)
	for i = 1, #blocks do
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
	-- `built` = 0..1 fade-in of the discs (0 = invisible)
	local function placeCrescent(cf: CFrame, grow: number, age: number, built: number)
		local g = math.max(0.1, grow)
		-- the discs lie in the XZ plane of the body (the plane of the flight), turned by cs.angle
		Kit.poseFlat(softDisc, radius * cs.soft.size * g, cs.angle, 0)
		Kit.poseFlat(sharpDisc, radius * cs.sharp.size * g, cs.angle, 0.02)
		Kit.discAlpha(softDisc, Core.lerp(1, cs.soft.transparency, built))
		Kit.discAlpha(sharpDisc, Core.lerp(1, cs.sharp.transparency, built))
		-- local +Y of the layout (the convex centre of the arc) points along the flight (-Z of cf)
		local turned = cf * CFrame.Angles(-PI / 2, 0, 0)
		for i, block in ipairs(blocks) do
			local at = turned
				* CFrame.new(block.x * g, block.y * g - radius * 0.4 * g, 0)
				* CFrame.Angles(0, 0, -block.angle)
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
		Kit.discAlpha(softDisc, 1)
		Kit.discAlpha(sharpDisc, 1)
		for _, mote in ipairs(motes) do
			mote.Transparency = 1
		end
	end

	-- A luminous tapered trail behind the blade (tail along +Z of the body): textured soft glow, shell and core.
	local ts = spec.trail
	local blade = Kit.addTaper(entry, body, "MoonBlade", {
		{
			name = "BladeGlow",
			mult = ts.glowWidth,
			texture = sprites.spell_glow,
			color = colours.halo,
			alpha = 0.6,
		},
		{ name = "BladeShell", mult = ts.shellWidth, texture = "", color = colours.edge, alpha = 0.45 },
		{ name = "BladeCore", mult = ts.coreWidth, texture = "", color = colours.core, alpha = 0.08 },
	})

	-- Rune circle, like storm_thread: the tip sigil dies at the release, the ground circle (latched, never follows the
	-- staff) fades out as the blade leaves. The ground circle needs a usable groundY (BoltDefs.runeGround).
	local rd = spec.runeDiscs
	local groundY: number? = BoltDefs.runeGround(d.groundY, (d.start :: Vector3).Y)
	local tipDisc = Kit.addDisc(entry, body, "MoonRuneTipDisc", sprites[rd.tip.texture], rd.tip)
	local feetPart: Part? = nil
	local feetDisc: Kit.Disc? = nil
	if groundY ~= nil then
		local part = Core.addPart(entry, "MoonRuneFeet", CFrame.new(d.start), V3(0.3, 0.3, 0.3))
		feetPart = part
		feetDisc = Kit.addDisc(entry, part, "MoonRuneFeetDisc", sprites[rd.feet.texture], rd.feet)
	end
	local groundLatch = Kit.newLatch()
	local tipRuneOff, feetRuneOff = false, false
	-- grow = size factor, built = 0..1 build-up before the release, since = seconds after the release (nil before it)
	local function placeRunes(from: Vector3, age: number, grow: number, built: number, since: number?)
		local feetFade = if since ~= nil then BoltDefs.fadeSince(since, rd.afterglow) else 0
		local tipFade = if since ~= nil then BoltDefs.fadeSince(since, rd.fade) else 0
		local shown = Core.lerp(0.9, rd.tip.transparency, built)
		if groundY ~= nil and feetPart ~= nil and feetDisc ~= nil then
			if feetFade < 1 then
				local spin = age * rd.feet.spin * b.motion
				feetPart.CFrame = Kit.groundFrame(Kit.latch(groundLatch, from), groundY, spin)
				Kit.poseFlat(
					feetDisc,
					rd.feet.diameter * 0.5 * math.max(0.05, grow) * (1 + 0.15 * feetFade),
					spin,
					0.02
				)
				Kit.discAlpha(feetDisc, Core.lerp(math.min(1, shown + 0.05), 1, feetFade ^ 0.7))
			elseif not feetRuneOff then
				feetRuneOff = true
				Kit.discAlpha(feetDisc, 1)
			end
		end
		if tipFade < 1 then
			Kit.poseFacing(
				tipDisc,
				rd.tip.diameter * 0.5 * math.max(0.05, grow) * (1 + 0.8 * tipFade),
				age * rd.tip.spin * b.motion,
				rd.tip.offset
			)
			Kit.discAlpha(tipDisc, Core.lerp(shown, 1, tipFade))
		elseif since ~= nil and not tipRuneOff then
			tipRuneOff = true
			Kit.discAlpha(tipDisc, 1)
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

	local impact = Kit.newImpact(b, tl, goal, spec, "Moon")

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
			placeCrescent(cf, assemble, age, assemble)
			placeHorns(assemble)
			Kit.placeTaper(blade, ts.shape, ts.width, assemble, ts.chargeLength * assemble, now, calm)
			if groundY ~= nil then
				Kit.latch(groundLatch, from) -- the ground circle stays where the cast began
			end
			placeRunes(from, age, Layout.easeOutBack(math.min(1, u * 1.6)), u, nil)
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
			placeCrescent(cf, 1, age, 1)
			placeHorns(1)
			local travelled = (at - from).Magnitude
			Kit.placeTaper(
				blade,
				ts.shape,
				ts.width,
				1,
				math.min(ts.length, ts.chargeLength + travelled),
				now,
				calm
			)
			placeRunes(from, age, 1, 1, now - (flightAt :: number))
			bodyState.base = spec.lights.body.brightness
		else
			local first = arrivedAt == nil
			if first then
				arrivedAt = now
				hideCrescent()
				Kit.hideTaper(blade)
				Kit.discAlpha(tipDisc, 1)
				if feetDisc ~= nil then
					Kit.discAlpha(feetDisc :: Kit.Disc, 1)
				end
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
