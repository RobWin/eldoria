--!strict
-- The ember_lance rig (client presentation only, VISUAL ONLY): cast, release, flight and impact of the fire lance.
-- Data is in SpellEmberDefs, the one registry/folder/Heartbeat in SpellFxCore, the shared shake and colour pulse in
-- ScreenFx. moon_crescent and storm_thread use SpellFxBolts; the shared emitter, rate, screen helpers live in SpellFxKit. This module owns no connection and no folder; every
-- instance it creates is registered in the entry, so every cleanup path destroys it. Nothing runs on require.
--
--   cast     (windup)  : a core ball grows with overshoot, motes are sucked in, two counter-rotating rune rings turn
--                        (on the ground when the caller passes context.groundY, else as sigils at the muzzle), light ramps.
--   release            : short flash and recoil burst (no camera shake).
--   flight             : tapered pointed lance (beams, small head and halo), dense flame, two spiralling ribbons, embers with drag,
--                        thin smoke wake, moving light.
--   impact   (burst)   : 2-3 frame flash, expanding shells, shockwave ring, stretched sparks, ballistic debris, fire that
--                        lingers about a second, smoke column, camera shake, warm colour pulse, scorch (groundY only).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Logic = require(Eldoria:WaitForChild("SpellFxLogic"))
local Layout = require(Eldoria:WaitForChild("SpellLayout"))
local EmberDefs = require(Eldoria:WaitForChild("SpellEmberDefs"))
local Core = require(script.Parent:WaitForChild("SpellFxCore"))
local ScreenFx = require(script.Parent:WaitForChild("ScreenFx"))
local Kit = require(script.Parent:WaitForChild("SpellFxKit"))
local Textures = require(script.Parent:WaitForChild("SpellFxTextures"))

local V3 = Vector3.new
local NEON = Enum.Material.Neon
local BALL = Enum.PartType.Ball
local BLOCK = Enum.PartType.Block
local CYLINDER = Enum.PartType.Cylinder
local PI = math.pi

type Ribbon = { a: Attachment, c: Attachment }
-- A flat textured Beam (two attachments, FaceCamera off): the rune and ring discs. No Decal, no scene light.
type Disc = { beam: Beam, a: Attachment, c: Attachment, texture: string }
type Piece =
	{ part: Part, pos: Vector3, vel: Vector3, axis: Vector3, spin: number, life: number, size: number }

local SpellFxEmber = {}

local function unit(v: Vector3, fallback: Vector3): Vector3
	if v.Magnitude > 1e-3 then
		return v.Unit
	end
	return fallback
end

local color3 = Kit.color3

local function addDisc(entry: Core.Entry, parent: BasePart, name: string, textureId: string, spec: any): Disc
	local a = Instance.new("Attachment")
	a.Name = name .. "A"
	a.Parent = parent
	local c = Instance.new("Attachment")
	c.Name = name .. "B"
	c.Parent = parent
	local beam = Instance.new("Beam")
	beam.Name = name
	beam.Attachment0 = a
	beam.Attachment1 = c
	beam.FaceCamera = false
	beam.Segments = 1
	beam.Texture = textureId
	beam.TextureMode = Enum.TextureMode.Stretch
	beam.TextureSpeed = 0 -- default 1 scrolls the texture and cuts the circle
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Width0 = 0.1
	beam.Width1 = 0.1
	beam.Color = ColorSequence.new(color3(spec.color0), color3(spec.color1))
	beam.Transparency = NumberSequence.new(1)
	beam.Parent = parent
	table.insert(entry.toggles, beam)
	return { beam = beam, a = a, c = c, texture = textureId }
end

-- Beam geometry (measured in Studio): with FaceCamera off the ribbon LENGTH runs from attachment to attachment and its
-- WIDTH runs along the attachments' Y axis (UpVector). So a flat disc needs both the line between the attachments and
-- their Y axis inside the plane. Here: the parent's XZ plane (normal = local Y), diameter along the direction `angle`.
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
	-- A texture still loading would show as a solid square: stay invisible until it is ready.
	if not Textures.isReady(disc.texture) then
		transparency = 1
	end
	disc.beam.Transparency = NumberSequence.new(math.clamp(transparency, 0, 1))
end

-- d = { start, current?, goal, windup, flight, groundY? }; b = the Build of SpellFxSpells (entry, spell, pal, el, rate,
-- burst, pulse, trail, motion, calm, spans, rng, arrive).
function SpellFxEmber.rig(b: any, d: any)
	local entry: Core.Entry = b.entry
	local spec = EmberDefs.build(b.pal)
	local tl = EmberDefs.timeline
	local p = b.spell.params
	local width, length = p.width, p.length
	local calm: boolean = b.calm
	local goal: Vector3 = d.goal
	local groundY: number? = d.groundY
	local rng: () -> number = b.rng
	local key = entry
	Core.addCleanup(entry, function()
		ScreenFx.cancel(key) -- shake and colour pulse end on stop, stopAll, expiry, failure and eviction alike
	end)

	-- Hosts and emitters ---------------------------------------------------------------------------------------------
	local body = Core.addPart(entry, "SpellBody", CFrame.new(d.start), V3(0.8, 0.8, 0.8))
	local gatherPart = Core.addPart(entry, "Gather", CFrame.new(d.start), V3(5.5, 5.5, 5.5))
	local anchor = Core.addPart(entry, "EmberImpact", CFrame.new(goal), V3(2.5, 2.5, 2.5))
	local hosts: { [string]: Part } = { body = body, gather = gatherPart, impact = anchor }
	-- The built-in sprite map plus the own textures (a copy: the shared map the other spells use stays untouched).
	local sprites: { [string]: string } = table.clone(EmberDefs.textures)
	for textureKey, id in pairs(EmberDefs.ownTextures) do
		sprites[textureKey] = id
	end
	-- Lazy fallback: the cast script preloads at start; a no-op when every id was already started.
	local ownIds: { string } = {}
	for _, id in pairs(EmberDefs.ownTextures) do
		table.insert(ownIds, id)
	end
	Textures.preload(ownIds)
	local groups = Kit.buildEmitters(b, spec.emitters, hosts, sprites, { "cast", "flight" })
	local cast: { Kit.RateEmitter } = groups.rate.cast or {}
	local flameOn: { Kit.RateEmitter } = groups.rate.flight or {}
	local released: { Kit.LateEmitter } = groups.late.release or {}
	local impacts: { Kit.LateEmitter } = groups.late.impact or {}
	local FLASHES = { "HotFlash", "FlashSprites", "RecoilFlash", "ImpactGlow" }
	local function emitAll(list: { Kit.LateEmitter })
		Kit.emitLate(b, list, 1, FLASHES)
	end
	local setRate = Kit.setRate

	-- Lights (cap 2): one moves with the lance, one sits at the impact ---------------------------------------------------
	local _, bodyState = Core.addLight(entry, "SpellLight", spec.lights.body, body, b.pulse, 1, nil)
	bodyState.base = 0
	bodyState.light.Brightness = 0
	local _, impactState = Core.addLight(entry, "ImpactLight", spec.lights.impact, anchor, b.pulse, 1, nil)
	impactState.base = 0
	impactState.light.Brightness = 0

	-- Lance solids ---------------------------------------------------------------------------------------------------------
	local tiny = V3(0.2, 0.2, 0.2)
	local head = Core.addSolid(entry, "LanceHead", BALL, NEON, b.pal.core, CFrame.new(), tiny)
	local halo = Core.addSolid(entry, "LanceHalo", BALL, NEON, b.pal.glow, CFrame.new(), tiny)
	-- The body of the lance: tapered, camera-facing Beams on three attachments of the body part (tail, widest point,
	-- point). Beam width is linear Width0 -> Width1, so every layer is two beams meeting at the widest point. The
	-- untextured layers carry the look alone; the glow-textured layer only adds softness (a texture that fails to
	-- load is invisible, nothing breaks).
	local lz = EmberDefs.lance
	local function lanceAttachment(name: string): Attachment
		local at = Instance.new("Attachment")
		at.Name = name
		at.Parent = body
		return at
	end
	local tailAt = lanceAttachment("LanceTail")
	local midAt = lanceAttachment("LanceMid")
	local tipAt = lanceAttachment("LanceTip")
	type LanceBeam = { beam: Beam, mult: number, fromTail: boolean, alpha: number, texture: string }
	local lanceBeams: { LanceBeam } = {}
	local layers = {
		{ name = "LanceShell", mult = lz.shellWidth, texture = "", color = b.pal.glow, alpha = 0.55 },
		{ name = "LanceCore", mult = lz.coreWidth, texture = "", color = b.pal.core, alpha = 0.05 },
		{
			name = "LanceGlow",
			mult = lz.shellWidth * 1.4,
			texture = EmberDefs.ownTextures.glowTex,
			color = b.pal.glow,
			alpha = 0.5,
		},
	}
	for _, layer in ipairs(layers) do
		for half = 1, 2 do
			local beam = Instance.new("Beam")
			beam.Name = layer.name .. (if half == 1 then "Back" else "Front")
			beam.Attachment0 = if half == 1 then tailAt else midAt
			beam.Attachment1 = if half == 1 then midAt else tipAt
			beam.FaceCamera = true
			beam.Segments = 1
			beam.Texture = layer.texture
			beam.TextureMode = Enum.TextureMode.Stretch
			beam.TextureSpeed = 0
			beam.LightEmission = 1
			beam.LightInfluence = 0
			beam.Color = ColorSequence.new(color3(layer.color), color3(layer.color))
			beam.Width0, beam.Width1 = 0, 0
			beam.Transparency = NumberSequence.new(1)
			beam.Parent = body
			table.insert(entry.toggles, beam)
			table.insert(lanceBeams, {
				beam = beam,
				mult = layer.mult,
				fromTail = half == 1,
				alpha = layer.alpha,
				texture = layer.texture,
			})
		end
	end
	-- cf = the body frame (tip at its origin, the lance runs back along +Z); grow = overall size (may overshoot);
	-- l = tail length behind the tip in studs.
	local function placeLance(cf: CFrame, grow: number, l: number, now: number)
		local g = math.max(0.05, grow)
		local flick = if calm then 1 else 1 + 0.06 * math.sin(now * 37)
		local ball = width * 0.55 * g * flick -- small: the point reaches beyond it
		Core.placeSolid(entry, head, cf, V3(ball, ball, ball), 0.05)
		local big = width * 1.7 * g
		Core.placeSolid(entry, halo, cf, V3(big, big, big), 0.8)
		tailAt.Position = V3(0, 0, l)
		midAt.Position = V3(0, 0, l * lz.midFrac)
		tipAt.Position = V3(0, 0, -lz.tipExtend * g)
		for index, item in ipairs(lanceBeams) do
			local w = width * item.mult * g
			local alpha = item.alpha
			if not calm then
				w *= 1 + lz.flickerWidth * math.sin(now * 41 + index * 1.7)
				alpha = math.clamp(alpha + lz.flickerAlpha * math.sin(now * 29 + index * 2.3), 0, 1)
			end
			item.beam.Width0 = if item.fromTail then 0 else w
			item.beam.Width1 = if item.fromTail then w else 0
			if item.texture ~= "" and not Textures.isReady(item.texture) then
				alpha = 1 -- the untextured shell and core are never gated
			end
			item.beam.Transparency = NumberSequence.new(alpha)
		end
	end
	-- Transparency, not Enabled: Core.setToggles would switch Enabled back on.
	local function hideLance()
		for _, part in ipairs({ head, halo }) do
			part.Transparency = 1
		end
		for _, item in ipairs(lanceBeams) do
			item.beam.Transparency = NumberSequence.new(1)
		end
	end

	-- Trails: the straight pair of the fire element plus two ribbons that spiral around the axis -----------------------
	local trails: { Trail } = {}
	for index, name in ipairs({ "trailOuter", "trailInner" }) do
		local trailSpec: any = table.clone(b.el.projectile[name])
		trailSpec.width *= if index == 1 then 3.4 else 1.8
		table.insert(trails, Core.newTrail(body, name, trailSpec, 0, b.trail, entry))
	end
	local rs = spec.ribbon
	local ribbons: { Ribbon } = {}
	for index = 1, rs.count do
		local a = Instance.new("Attachment")
		a.Name = "RibbonA" .. index
		a.Parent = body
		local c = Instance.new("Attachment")
		c.Name = "RibbonB" .. index
		c.Parent = body
		local trail = Instance.new("Trail")
		trail.Name = "Ribbon" .. index
		trail.Attachment0 = a
		trail.Attachment1 = c
		trail.Lifetime = rs.lifetime * b.trail
		trail.MinLength = 0.05
		trail.FaceCamera = true
		trail.LightEmission = 1
		trail.LightInfluence = 0
		trail.Color = ColorSequence.new(color3(rs.color0), color3(rs.color1))
		trail.Transparency = NumberSequence.new(0.1, 1)
		trail.Parent = body
		table.insert(entry.toggles, trail)
		table.insert(trails, trail)
		table.insert(ribbons, { a = a, c = c })
	end
	-- The trails must not record the staff tip's cast-pose sweep during the charge (an angular ribbon from the staff to the
	-- flame). They are owned here, not by entry.toggles (Core.setToggles on a visibility change would switch them on),
	-- and are enabled only in flight, while the lance is visible.
	for _, trail in ipairs(trails) do
		local at = table.find(entry.toggles, trail :: any)
		if at ~= nil then
			table.remove(entry.toggles, at)
		end
		trail.Enabled = false
	end
	local function setTrails(on: boolean)
		for _, trail in ipairs(trails) do
			if trail.Enabled ~= on then
				trail.Enabled = on
			end
		end
	end
	local function placeRibbons(age: number, grow: number)
		local radius = rs.radius * math.min(1, grow)
		for index, ribbon in ipairs(ribbons) do
			local angle = age * rs.spin * b.motion + (index - 1) * PI
			local cs, sn = math.cos(angle), math.sin(angle)
			ribbon.a.Position = V3(cs * radius, sn * radius, 0.3)
			ribbon.c.Position = V3(cs * radius * 0.45, sn * radius * 0.45, 0.3)
		end
	end

	-- Rune rings: ground (groundY) or sigils at the muzzle -------------------------------------------------------------
	local rr = spec.runeRings
	local runeOuter = Core.addRing(entry, "RuneOuter", d.start, rr.outer.radius, rr.outer.width, rr.outer)
	local runeInner = Core.addRing(entry, "RuneInner", d.start, rr.inner.radius, rr.inner.width, rr.inner)
	Core.setRingTransparency(runeOuter, 1)
	Core.setRingTransparency(runeInner, 1)
	local rd = spec.runeDiscs
	local feetDisc =
		addDisc(entry, runeOuter.part, "RuneFeetDisc", EmberDefs.ownTextures[rd.feet.texture], rd.feet)
	local tipDisc: Disc? = nil
	if groundY ~= nil then
		tipDisc = addDisc(entry, body, "RuneTipDisc", EmberDefs.ownTextures[rd.tip.texture], rd.tip)
	end
	-- With a ground the rune circle stays where the cast began (latched in the first windup step); only the muzzle sigil
	-- follows the staff tip.
	local groundAt: Vector3? = nil
	local tipHidden = false
	local function runeFrame(from: Vector3, facing: Vector3, spin: number): CFrame
		if groundY ~= nil then
			local latched = groundAt or from
			return CFrame.new(latched.X, groundY + Core.RING_LIFT.Y, latched.Z) * CFrame.Angles(0, spin, 0)
		end
		local at = from + facing * 1.4
		return CFrame.lookAt(at, at + facing) * CFrame.Angles(-PI / 2, 0, 0) * CFrame.Angles(0, spin, 0)
	end
	local function placeRunes(from: Vector3, facing: Vector3, age: number, grow: number, transparency: number)
		runeOuter.part.CFrame = runeFrame(from, facing, age * rr.outer.speed * b.motion)
		runeInner.part.CFrame = runeFrame(from, facing, age * rr.inner.speed * b.motion)
		Core.setRingRadius(runeOuter, math.max(0.2, rr.outer.radius * grow))
		Core.setRingRadius(runeInner, math.max(0.2, rr.inner.radius * grow))
		Core.setRingTransparency(runeOuter, transparency)
		Core.setRingTransparency(runeInner, transparency)
		-- feet (or muzzle sigil): the rune turns slowly against the ring; tip: small rune at the staff tip
		local scale = if groundY ~= nil then 1 else 0.7
		poseFlat(
			feetDisc,
			rd.feet.diameter * 0.5 * scale * math.max(0.05, grow),
			age * rd.feet.spin * b.motion,
			0.02
		)
		discAlpha(feetDisc, math.clamp(transparency * 0.6 + 0.04, 0, 1))
		local tip = tipDisc
		if tip ~= nil and not tipHidden then
			poseFacing(
				tip,
				rd.tip.diameter * 0.5 * math.max(0.05, grow),
				age * rd.tip.spin * b.motion,
				rd.tip.offset
			)
			discAlpha(tip, transparency)
		end
	end
	local function hideDiscs()
		Core.setRingTransparency(runeOuter, 1)
		Core.setRingTransparency(runeInner, 1)
		discAlpha(feetDisc, 1)
		if tipDisc ~= nil then
			discAlpha(tipDisc :: Disc, 1)
		end
	end

	-- Impact solids ------------------------------------------------------------------------------------------------------------
	local flashOrb: Part? = if calm
		then nil
		else Core.addOrb(entry, "EmberFlash", goal, spec.shellColours.flash)
	local shellInner = Core.addOrb(entry, "EmberShellInner", goal, spec.shellColours.inner)
	local shellOuter = Core.addOrb(entry, "EmberShellOuter", goal, spec.shellColours.outer)
	local sr = spec.shockRing
	local shockAt = if groundY ~= nil
		then V3(goal.X, groundY, goal.Z) + Core.RING_LIFT
		else goal + Core.RING_LIFT
	local shock = Core.addRing(entry, "EmberShock", shockAt, sr.radius0, sr.width, sr)
	Core.setRingTransparency(shock, 1)
	-- flat fiery ring disc on the shock ring part, and the rune scorch on the impact host (only with a ground)
	local shockDisc =
		addDisc(entry, shock.part, "ShockDisc", EmberDefs.ownTextures[rd.shock.texture], rd.shock)
	local scorchDisc: Disc? = nil
	if groundY ~= nil then
		scorchDisc = addDisc(entry, anchor, "ScorchRune", EmberDefs.ownTextures[rd.scorch.texture], rd.scorch)
	end
	local debris = spec.debris
	local pieces: { Piece } = {}
	for index = 1, (if calm then 4 else debris.count) do
		local lit = index % 2 == 0
		local part = Core.addSolid(
			entry,
			"EmberDebris" .. index,
			BLOCK,
			if lit then NEON else Enum.Material.Slate,
			if lit then debris.ember else debris.color,
			CFrame.new(goal),
			tiny
		)
		table.insert(pieces, {
			part = part,
			pos = goal,
			vel = V3(0, 0, 0),
			axis = V3(1, 0, 0),
			spin = 0,
			life = 0,
			size = 0.3,
		})
	end
	local scorch: Part? = nil
	if groundY ~= nil then
		scorch = Core.addSolid(
			entry,
			"EmberScorch",
			CYLINDER,
			Enum.Material.Slate,
			spec.scorch.color,
			CFrame.new(),
			tiny
		)
	end

	local function launchDebris()
		for _, piece in ipairs(pieces) do
			local angle = rng() * 2 * PI
			local sideways = 6 + rng() * 10
			piece.pos = goal
			piece.vel = V3(math.cos(angle) * sideways, 12 + rng() * 14, math.sin(angle) * sideways)
			piece.axis = unit(V3(rng() + 0.1, rng() - 0.5, rng() - 0.5), V3(1, 0, 0))
			piece.spin = 4 + rng() * 8
			piece.life = debris.minLife + rng() * (debris.maxLife - debris.minLife)
			piece.size = 0.3 + rng() * 0.4
		end
	end

	local function updateDebris(since: number, dt: number)
		for _, piece in ipairs(pieces) do
			if since >= piece.life then
				piece.part.Transparency = 1
			else
				piece.vel -= V3(0, debris.gravity * dt, 0)
				piece.pos += piece.vel * dt
				local floor = groundY
				if floor ~= nil and piece.pos.Y < floor + 0.15 then
					piece.pos = V3(piece.pos.X, floor + 0.15, piece.pos.Z)
					piece.vel = V3(piece.vel.X * 0.5, math.max(0, -piece.vel.Y * 0.3), piece.vel.Z * 0.5)
				end
				local fadeFrom = piece.life * 0.7
				local transparency = if since < fadeFrom
					then 0.1
					else Core.lerp(0.1, 1, (since - fadeFrom) / (piece.life - fadeFrom))
				Core.placeSolid(
					entry,
					piece.part,
					CFrame.new(piece.pos) * CFrame.fromAxisAngle(piece.axis, piece.spin * since),
					V3(piece.size, piece.size * 0.6, piece.size * 1.4),
					transparency
				)
			end
		end
	end

	local linger: Kit.LateEmitter? = nil
	local column: Kit.LateEmitter? = nil
	for _, late in ipairs(impacts) do
		if late.name == "FireLinger" then
			linger = late
		elseif late.name == "SmokeColumn" then
			column = late
		end
	end

	local function updateImpact(since: number, dt: number)
		local flash = flashOrb
		if flash ~= nil then
			local u = since / tl.hotFlash
			if u < 1 then
				Core.placeOrb(entry, flash, goal, Core.lerp(6, 10, u), Core.lerp(0.45, 0.85, u))
			else
				flash.Transparency = 1
			end
		end
		local u1 = math.clamp(since / tl.shellInner, 0, 1)
		if u1 < 1 then
			Core.placeOrb(
				entry,
				shellInner,
				goal,
				Core.lerp(2, 7, Layout.easeOutCubic(u1)),
				Core.lerp(0.78, 1, u1)
			)
		else
			shellInner.Transparency = 1
		end
		local u2 = math.clamp(since / tl.shellOuter, 0, 1)
		if u2 < 1 then
			Core.placeOrb(
				entry,
				shellOuter,
				goal,
				Core.lerp(2.5, 10, Layout.easeOutCubic(u2)),
				Core.lerp(0.88, 1, u2)
			)
		else
			shellOuter.Transparency = 1
		end
		local u3 = math.clamp(since / tl.shockwave, 0, 1)
		if u3 < 1 then
			Core.setRingRadius(shock, Core.lerp(sr.radius0, sr.radius1, Layout.easeOutCubic(u3)))
			Core.setRingTransparency(shock, Core.lerp(0.1, 1, u3 ^ 0.6))
			for _, beam in ipairs(shock.beams) do
				local w = sr.width * (1 - 0.6 * u3)
				beam.Width0, beam.Width1 = w, w
			end
			local reach = Core.lerp(sr.radius0, sr.radius1, Layout.easeOutCubic(u3)) * rd.shock.reach
			poseFlat(shockDisc, reach, since * 3 * b.motion, 0)
			discAlpha(shockDisc, Core.lerp(rd.shock.transparency, 1, u3 ^ 0.6))
		else
			Core.setRingTransparency(shock, 1)
			discAlpha(shockDisc, 1)
		end
		local rune = scorchDisc
		if rune ~= nil then
			if since < tl.scorchEnd then
				local fadeIn = math.clamp(since / 0.1, 0, 1)
				local transparency = if since < tl.scorchHold
					then Core.lerp(1, rd.scorch.transparency, fadeIn)
					else Core.lerp(
						rd.scorch.transparency,
						1,
						math.clamp((since - tl.scorchHold) / (tl.scorchEnd - tl.scorchHold), 0, 1)
					)
				local half = rd.scorch.diameter
					* 0.5
					* (0.7 + 0.3 * Layout.easeOutCubic(math.min(1, since / 0.35)))
				poseFlat(rune, half, since * 0.4 * b.motion, (groundY :: number) - goal.Y + rd.scorch.lift)
				discAlpha(rune, transparency)
			else
				discAlpha(rune, 1)
			end
		end
		updateDebris(since, dt)
		local disc = scorch
		if disc ~= nil then
			if since < tl.scorchEnd then
				local base = spec.scorch.transparency
				local transparency = if since < tl.scorchHold
					then Core.lerp(1, base, math.clamp(since / 0.1, 0, 1))
					else Core.lerp(base, 1, (since - tl.scorchHold) / (tl.scorchEnd - tl.scorchHold))
				local size = spec.scorch.diameter
					* (0.6 + 0.4 * Layout.easeOutCubic(math.min(1, since / 0.3)))
				Core.placeSolid(
					entry,
					disc,
					CFrame.new(goal.X, (groundY :: number) + 0.08, goal.Z) * CFrame.Angles(0, 0, PI / 2),
					V3(0.05, size, size),
					transparency
				)
			else
				disc.Transparency = 1
			end
		end
		if linger ~= nil and since >= tl.lingerFire then
			(linger :: Kit.LateEmitter).emitter.Rate = 0
		end
		if column ~= nil and since >= tl.smokeColumn then
			(column :: Kit.LateEmitter).emitter.Rate = 0
		end
		impactState.base = spec.lights.impact.brightness * Logic.fadeFactor(since, tl.light)
	end

	-- Timeline ---------------------------------------------------------------------------------------------------------------------
	local from: Vector3 = d.start
	local facing = unit(goal - from, V3(0, 0, -1))
	local discsHidden = false
	local flightAt: number? = nil
	local arrivedAt: number? = nil
	entry.step = function(now: number, dt: number): boolean
		local age = now - entry.startedAt
		local name, u = Layout.phaseAt(b.spans, age)
		local frame = math.min(dt, 0.05)
		if name == "windup" then
			local tip = if d.current ~= nil then d.current() else nil
			if tip ~= nil then
				from = tip
			end
			facing = unit(goal - from, facing)
			if groundY ~= nil and groundAt == nil then
				groundAt = from
			end
			entry.position = from
			gatherPart.CFrame = CFrame.new(from)
			local cf = CFrame.lookAt(from, from + facing)
			body.CFrame = cf
			local pop = Layout.easeOutBack(u)
			local grown = Layout.smooth(math.clamp((u - 0.35) / 0.65, 0, 1))
			placeLance(cf, pop, EmberDefs.lanceLength(grown, nil, length), now)
			placeRibbons(age, Layout.smooth(u))
			placeRunes(from, facing, age, Layout.easeOutBack(math.min(1, u * 1.6)), Core.lerp(0.9, 0.05, u))
			setRate(cast, 0.35 + 0.65 * u)
			setRate(flameOn, 0.4 * u)
			bodyState.base = spec.lights.body.brightness * 0.9 * u * u
		elseif name == "flight" then
			if flightAt == nil then
				flightAt = now
				tipHidden = true -- the tip rune is parented to the flying body: gone for good at the release
				if tipDisc ~= nil then
					discAlpha(tipDisc :: Disc, 1)
				end
				setRate(cast, 0)
				setRate(flameOn, 1)
				emitAll(released)
			end
			local elapsed = age - d.windup
			local at =
				Core.fromVec(Logic.flightPosition(Core.toVec(from), Core.toVec(goal), elapsed, d.flight))
			entry.position = at
			local cf = CFrame.lookAt(at, at + facing)
			body.CFrame = cf
			placeLance(cf, 1, EmberDefs.lanceLength(1, (at - from).Magnitude, length), now)
			placeRibbons(age, 1)
			setTrails(entry.visible)
			local fade = math.clamp((now - (flightAt :: number)) / 0.2, 0, 1)
			if fade < 1 then
				placeRunes(from, facing, age, 1 + 0.4 * fade, Core.lerp(0.05, 1, fade))
			elseif not discsHidden then
				discsHidden = true
				hideDiscs()
			end
			bodyState.base = spec.lights.body.brightness
		else
			local first = arrivedAt == nil
			if first then
				arrivedAt = now
				hideLance()
				for _, trail in ipairs(trails) do
					trail.Enabled = false
				end
				setRate(flameOn, 0)
				setRate(cast, 0)
				Core.setRingTransparency(runeOuter, 1)
				Core.setRingTransparency(runeInner, 1)
				hideDiscs()
				bodyState.base = 0
				entry.position = goal
				launchDebris()
				emitAll(impacts)
				Kit.screenImpact(b, key, EmberDefs.shake.impact, EmberDefs.colour, goal)
			end
			updateImpact(now - (arrivedAt :: number), frame)
			if first then
				b.arrive() -- last: the callback may stop() or recast, which destroys this entry's instances
			end
		end
		return age >= Layout.totalTime(b.spans)
	end
end

return SpellFxEmber
