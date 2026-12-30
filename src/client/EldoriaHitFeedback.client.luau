--[[
	Eldoria – client hit feedback (presentation only, BB-041).
	Derives "damage dealt" from observed Humanoid health drops (enemies in Workspace.Enemies and the
	local player) and shows: Highlight flash, floating damage number, particle burst, own-damage
	vignette + camera shake, and a short hitstop on the local player's Action animation tracks when
	SurvivorCore reports a melee hit. No damage decision is made here and nothing is sent; the server stays
	authoritative. Two server messages add what health drops cannot tell:
	  CombatResult (to the attacker)  the outcome of the own attack: hits on players, blocks, and when an own arrow or
	                                  spear arrives. Only these effects of the attacker wait for the arrival.
	  IncomingHit (to the victim)     where the attacker stands (direction indicator), the cry of the own character, and
	                                  that a hit was blocked or broke the guard.
	Both sides read a block and a guard break as text, each on a label of its own. An own arrow or spear that was blocked,
	dodged or missed is marked at its target instead (HitFeedback.rangedMark).
	Shield feedback: a spark and a sound at the shield when the character attribute EldoriaBlockSeq (a blocked hit) or
	EldoriaGuardBreakSeq (guard break) rises; the server raises exactly one of them per blocked hit. The attacker gets
	that effect from the CombatResult instead, never both. Details: docs/COMBAT-FEEDBACK.md. Runtime behaviour is
	UNVERIFIED in Studio.
]]

local Debris = game:GetService("Debris")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")

local CooldownGate = require(ReplicatedStorage.Eldoria.CooldownGate)
local GameMode = require(ReplicatedStorage.Eldoria.GameMode)
local HitFeedback = require(ReplicatedStorage.Eldoria.HitFeedback)
local Loc = require(ReplicatedStorage.Eldoria.Loc)
local SoundDefs = require(ReplicatedStorage.Eldoria.SoundDefs)
local UiLayout = require(ReplicatedStorage.Eldoria.UiLayout)
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local ManaHud = require(script.Parent:WaitForChild("ManaHud"))
local SoundHub = require(script.Parent:WaitForChild("SoundHub"))
local ScreenFx = require(script.Parent:WaitForChild("ScreenFx"))
local ShotLead = require(script.Parent:WaitForChild("ShotLead"))

-- ========================= TUNING =========================
local CONFIG = {
	ENEMY_FLASH_COLOR = Color3.fromRGB(255, 255, 255),
	SELF_FLASH_COLOR = Color3.fromRGB(255, 50, 40),
	FLASH_DURATION = 0.18,
	FLASH_START_TRANSPARENCY = 0.25,
	HIGHLIGHT_POOL_SIZE = 8, -- Roblox allows 31 active Highlights; stay well below.
	TARGET_THROTTLE = 0.05, -- seconds between effects per target
	ENEMY_NUMBER_COLOR = Color3.fromRGB(255, 235, 170),
	SELF_NUMBER_COLOR = Color3.fromRGB(255, 90, 80),
	NUMBER_LIFETIME = 0.9,
	NUMBER_RISE = 3, -- studs
	NUMBER_SIZE = UDim2.fromOffset(90, 36),
	NUMBER_HEIGHT = 3, -- studs above the target root
	PARTICLE_COUNT = 8,
	PARTICLE_LIFETIME = 0.35,
	VIGNETTE_DURATION = 0.7,
	VIGNETTE_MIN_ALPHA = 0.45,
	VIGNETTE_MAX_ALPHA = 0.9,
	VIGNETTE_EDGE = 0.28, -- screen fraction covered by each edge gradient
	VIGNETTE_COLOR = Color3.fromRGB(200, 10, 10),
	INDICATOR_COUNT = 4, -- attackers shown at once; one more replaces the oldest
	INDICATOR_DURATION = 1,
	INDICATOR_RADIUS = 150, -- pixels from the screen centre
	INDICATOR_SIZE = UDim2.fromOffset(110, 12),
	INDICATOR_COLOR = Color3.fromRGB(255, 45, 30),
	-- Size, outline and rows of the block texts: HitFeedback.CUE.
	BLOCK_TEXT_FONT = Enum.Font.GothamBlack,
	BLOCK_TEXT_OUTLINE_COLOR = Color3.fromRGB(20, 14, 8),
	BLOCKED_COLOR = Color3.fromRGB(255, 225, 150),
	BLOCKED_DURATION = 0.9,
	ATTACK_BLOCKED_COLOR = Color3.fromRGB(190, 220, 255),
	MARK_COLORS = { -- by HitFeedback.rangedMark
		["combat.blocked"] = Color3.fromRGB(190, 220, 255),
		["combat.dodged"] = Color3.fromRGB(190, 220, 255),
		["combat.miss"] = Color3.fromRGB(225, 225, 225),
	},
	MARK_DURATION = 0.9,
	-- Studs from the camera: the longest shot (300, SurvivorCoreAdapter.BOW_MAX_RANGE) plus the farthest zoom (128).
	MARK_MAX_DISTANCE = 450,
	GUARD_BREAK_COLOR = Color3.fromRGB(255, 120, 50),
	GUARD_BREAK_DURATION = 1.3,
	GUARD_BREAK_LOOK = { -- ScreenFx.pulse: pale and bright, unlike the red vignette of damage
		tint = Color3.fromRGB(255, 225, 180),
		brightness = 0.12,
		contrast = 0.15,
		saturation = -0.45,
	},
	GUARD_BREAK_PULSE_PEAK = 0.9,
	GUARD_BREAK_PULSE_ATTACK = 0.04,
	GUARD_BREAK_PULSE_DURATION = 0.45,
	BLOCK_KICK_PEAK = 0.15, -- studs, near the weakest damage shake
	BLOCK_KICK_DURATION = 0.12,
	SHAKE_DURATION = 0.22,
	SHAKE_MIN_PEAK = 0.12, -- studs at intensity 0
	SHAKE_MAX_PEAK = 0.6, -- studs at intensity 1
	HITSTOP_DURATION = 0.06,
	HITSTOP_MIN_GAP = 0.2,
}
-- ==========================================================

local player = Players.LocalPlayer

local fxFolder = Instance.new("Folder")
fxFolder.Name = "EldoriaHitFX"
fxFolder.Parent = workspace

local throttle = CooldownGate.new(CONFIG.TARGET_THROTTLE)

-- ---------- pooled Highlights (parented outside enemy models) ----------
local pool = {}
for i = 1, CONFIG.HIGHLIGHT_POOL_SIZE do
	local highlight = Instance.new("Highlight")
	highlight.Name = "HitFlash" .. i
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.OutlineTransparency = 1
	highlight.FillTransparency = 1
	highlight.Enabled = false
	highlight.Parent = fxFolder
	table.insert(pool, { highlight = highlight, token = 0, busy = false })
end

local function flash(adornee: Instance, color: Color3)
	for _, slot in ipairs(pool) do
		if not slot.busy then
			slot.busy = true
			slot.token += 1
			local token = slot.token
			local highlight = slot.highlight
			highlight.Adornee = adornee
			highlight.FillColor = color
			highlight.FillTransparency = CONFIG.FLASH_START_TRANSPARENCY
			highlight.Enabled = true
			local tween = TweenService:Create(
				highlight,
				TweenInfo.new(CONFIG.FLASH_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ FillTransparency = 1 }
			)
			tween.Completed:Once(function()
				if slot.token == token then
					highlight.Enabled = false
					highlight.Adornee = nil
					slot.busy = false
				end
			end)
			tween:Play()
			return
		end
	end
	-- All slots busy: skip (cap on concurrency).
end

-- Invisible part that carries an effect at a point of the world.
local function newAnchor(name: string, position: Vector3): Part
	local anchor = Instance.new("Part")
	anchor.Name = name
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.new(position)
	anchor.Parent = fxFolder
	return anchor
end

-- ---------- damage number + particle burst ----------
local function spawnNumberAndBurst(position: Vector3, damage: number, color: Color3)
	local anchor = newAnchor("HitFXAnchor", position)

	local gui = Instance.new("BillboardGui")
	gui.Size = CONFIG.NUMBER_SIZE
	gui.AlwaysOnTop = true
	gui.MaxDistance = 150
	gui.StudsOffsetWorldSpace = Vector3.zero
	gui.Adornee = anchor
	gui.Parent = anchor

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.3
	label.Text = HitFeedback.formatDamage(damage)
	label.Parent = gui

	local info = TweenInfo.new(CONFIG.NUMBER_LIFETIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(gui, info, { StudsOffsetWorldSpace = Vector3.new(0, CONFIG.NUMBER_RISE, 0) }):Play()
	TweenService:Create(label, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()

	local emitter = Instance.new("ParticleEmitter")
	emitter.Enabled = false
	emitter.Color = ColorSequence.new(color)
	emitter.LightEmission = 0.5
	emitter.Lifetime = NumberRange.new(CONFIG.PARTICLE_LIFETIME * 0.6, CONFIG.PARTICLE_LIFETIME)
	emitter.Speed = NumberRange.new(6, 12)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Parent = anchor
	emitter:Emit(CONFIG.PARTICLE_COUNT)

	Debris:AddItem(anchor, CONFIG.NUMBER_LIFETIME + 0.2)
end

-- ---------- own-damage vignette ----------
local vignetteFrames = {}
local hitGui -- the ScreenGui of everything below; covers the whole screen
local safeGui -- empty; has the insets of the HUD, so its place tells where UiLayout.bottomStack counts from
local indicators = {} -- { frame = turned square around the screen centre, bar, from = attacker position, startedAt }
local blockedLabel -- the own guard; { text, outline } like attackBlockedLabel
local attackBlockedLabel -- the guard of the target of an own attack
do
	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaHitVignette"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 50
	gui.Parent = player:WaitForChild("PlayerGui")
	hitGui = gui
	safeGui = Instance.new("ScreenGui")
	safeGui.Name = "EldoriaSafeArea"
	safeGui.ResetOnSpawn = false
	safeGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	safeGui.Parent = gui.Parent
	local edge = CONFIG.VIGNETTE_EDGE
	-- Each edge is a frame with a gradient that is opaque at the screen edge and clear inward.
	local layout = {
		{ UDim2.fromScale(0, 0), UDim2.fromScale(edge, 1), 0 }, -- left
		{ UDim2.fromScale(1 - edge, 0), UDim2.fromScale(edge, 1), 180 }, -- right
		{ UDim2.fromScale(0, 0), UDim2.fromScale(1, edge * 1.6), 90 }, -- top
		{ UDim2.fromScale(0, 1 - edge * 1.6), UDim2.fromScale(1, edge * 1.6), 270 }, -- bottom
	}
	for _, entry in ipairs(layout) do
		local frame = Instance.new("Frame")
		frame.Position = entry[1]
		frame.Size = entry[2]
		frame.BorderSizePixel = 0
		frame.BackgroundColor3 = CONFIG.VIGNETTE_COLOR
		frame.BackgroundTransparency = 1
		frame.Visible = false
		frame.Parent = gui
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = entry[3]
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(1, 1),
		})
		gradient.Parent = frame
		table.insert(vignetteFrames, frame)
	end
	for _ = 1, CONFIG.INDICATOR_COUNT do
		local frame = Instance.new("Frame")
		frame.Name = "HitDirection"
		frame.AnchorPoint = Vector2.new(0.5, 0.5)
		frame.Position = UDim2.fromScale(0.5, 0.5)
		frame.Size = UDim2.fromOffset(2 * CONFIG.INDICATOR_RADIUS, 2 * CONFIG.INDICATOR_RADIUS)
		frame.BackgroundTransparency = 1
		frame.Visible = false
		frame.Parent = gui
		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(0.5, 0)
		bar.Position = UDim2.fromScale(0.5, 0)
		bar.Size = CONFIG.INDICATOR_SIZE
		bar.BorderSizePixel = 0
		bar.BackgroundColor3 = CONFIG.INDICATOR_COLOR
		bar.Parent = frame
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = bar
		table.insert(indicators, { frame = frame, bar = bar, from = nil, startedAt = -math.huge })
	end
	local function newBlockLabel(name: string) -- placed and sized by layoutBlockTexts
		local text = Instance.new("TextLabel")
		text.Name = name
		text.AnchorPoint = Vector2.new(0.5, 0.5)
		text.BackgroundTransparency = 1
		text.Font = CONFIG.BLOCK_TEXT_FONT
		text.TextTransparency = 1
		local outline = Instance.new("UIStroke") -- on a TextLabel it outlines the letters
		outline.Thickness = HitFeedback.CUE.OUTLINE
		outline.Color = CONFIG.BLOCK_TEXT_OUTLINE_COLOR
		outline.Transparency = 1
		outline.Parent = text
		text.Parent = gui
		return { text = text, outline = outline }
	end
	blockedLabel = newBlockLabel("Blocked")
	attackBlockedLabel = newBlockLabel("AttackBlocked")
end

-- ---------- render-step driven vignette + camera shake ----------
local RENDER_NAME = "EldoriaHitFeedback"
local SHAKE_KEY = "EldoriaHitFeedback"
local fx = {
	vignetteStart = -math.huge,
	vignetteIntensity = 0,
	shakePeak = 0,
	bound = false,
}

local function setVignette(alpha: number)
	for _, frame in ipairs(vignetteFrames) do
		frame.Visible = alpha > 0.001
		frame.BackgroundTransparency = 1 - alpha
	end
end

local function unbind()
	if fx.bound then
		fx.bound = false
		RunService:UnbindFromRenderStep(RENDER_NAME)
	end
	setVignette(0)
end

-- Turns every active indicator to its attacker (the camera may turn meanwhile). Returns whether one is still active.
local function updateIndicators(now: number): boolean
	local active = false
	local camera = workspace.CurrentCamera
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	for _, entry in ipairs(indicators) do
		local progress = (now - entry.startedAt) / CONFIG.INDICATOR_DURATION
		local angle = nil
		if progress < 1 and camera and root then
			local look, way = camera.CFrame.LookVector, entry.from - root.Position
			angle = HitFeedback.hitAngle(look.X, look.Z, way.X, way.Z)
		end
		entry.frame.Visible = angle ~= nil
		if angle then
			entry.frame.Rotation = angle
			entry.bar.BackgroundTransparency = math.clamp(progress, 0, 1) ^ 2 -- stays clear at first
		end
		active = active or progress < 1
	end
	return active
end

local function onRender()
	local now = os.clock()
	local vignette = HitFeedback.vignetteAlpha(
		fx.vignetteIntensity,
		now - fx.vignetteStart,
		CONFIG.VIGNETTE_DURATION,
		CONFIG.VIGNETTE_MIN_ALPHA,
		CONFIG.VIGNETTE_MAX_ALPHA
	)
	setVignette(vignette)
	local indicating = updateIndicators(now)
	if vignette <= 0 and not indicating then
		unbind()
	end
end

local function bind()
	if not fx.bound then
		fx.bound = true
		RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 1, onRender)
	end
end

local function showHitDirection(from: Vector3)
	local oldest = indicators[1]
	for _, entry in ipairs(indicators) do
		if entry.startedAt < oldest.startedAt then
			oldest = entry
		end
	end
	oldest.from, oldest.startedAt = from, os.clock()
	bind()
end

local MEASURE_SIZE = 100 -- text size of the measurement
local MEASURE_FRAME = Vector2.new(10000, 10000) -- wide enough for one line

-- Top edge of the boss bar (whether one shows or not) in the pixels of hitGui.
local function bossTop(): number
	local safe = safeGui.AbsoluteSize
	local stack = UiLayout.bottomStack(
		safe.X,
		safe.Y,
		EldoriaInput.mode() == "touch",
		GameMode.rules(GameMode.CURRENT).survival,
		nil,
		ManaHud.visible()
	)
	local from, to = hitGui.AbsolutePosition, safeGui.AbsolutePosition
	local inset = if from and to then to.Y - from.Y else 0
	return inset + safe.Y - stack.transients.boss.top
end

-- Layout for the longest cue of the current language and the screen. Runs per event: window and language can change.
-- GetTextSize answers at once; GetTextBoundsAsync would yield and delay the text.
local function currentCueLayout()
	local longest = 0
	for _, key in ipairs(HitFeedback.CUE.KEYS) do
		local text = Loc.format(key, nil, player.LocaleId) or ""
		local size = TextService:GetTextSize(text, MEASURE_SIZE, CONFIG.BLOCK_TEXT_FONT, MEASURE_FRAME)
		longest = math.max(longest, size.X)
	end
	local screen = hitGui.AbsoluteSize
	return HitFeedback.cueLayout(longest / MEASURE_SIZE, screen.X, screen.Y, bossTop())
end

local function layoutBlockTexts()
	local layout = currentCueLayout()
	for label, y in pairs({ [blockedLabel] = layout.ownY, [attackBlockedLabel] = layout.attackY }) do
		label.text.TextSize = layout.textSize
		label.text.Size = UDim2.fromOffset(layout.width, layout.textSize)
		label.text.Position = UDim2.new(0.5, 0, 0, y)
	end
end

-- Shows a text on one of the two block labels and fades it out.
local function showBlockText(label, key: string, color: Color3, duration: number)
	layoutBlockTexts()
	label.text.Text = Loc.format(key, nil, player.LocaleId) or ""
	label.text.TextColor3 = color
	label.text.TextTransparency = 0
	label.outline.Transparency = 0
	-- A newer tween of the same property replaces a running one.
	local info = TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	TweenService:Create(label.text, info, { TextTransparency = 1 }):Play()
	TweenService:Create(label.outline, info, { Transparency = 1 }):Play()
end

-- The mark of an own arrow or spear, above its victim or, without one, at the end of its path. Near the camera as large as
-- the block texts, smaller from afar, so it does not hide the target.
local function showMark(payload, key: string)
	local victim, path = payload.victim, payload.path
	local root = victim and (victim:FindFirstChild("HumanoidRootPart") or victim.PrimaryPart)
	local position = if root
		then root.Position + Vector3.new(0, CONFIG.NUMBER_HEIGHT, 0)
		elseif type(path) == "table" then path[#path]
		else nil
	if position == nil then
		return
	end
	local camera = workspace.CurrentCamera
	local distance = if camera then (camera.CFrame.Position - position).Magnitude else 0
	local textSize, width = HitFeedback.markSize(currentCueLayout(), distance)
	local anchor = newAnchor("ShotMarkAnchor", position)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(width, textSize + 2 * HitFeedback.CUE.OUTLINE)
	gui.AlwaysOnTop = true
	gui.MaxDistance = CONFIG.MARK_MAX_DISTANCE
	gui.Adornee = anchor
	gui.Parent = anchor

	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = CONFIG.BLOCK_TEXT_FONT
	text.TextSize = textSize
	text.TextColor3 = CONFIG.MARK_COLORS[key]
	text.Text = Loc.format(key, nil, player.LocaleId) or ""
	text.Parent = gui
	local outline = Instance.new("UIStroke")
	outline.Thickness = HitFeedback.CUE.OUTLINE
	outline.Color = CONFIG.BLOCK_TEXT_OUTLINE_COLOR
	outline.Parent = text

	local info = TweenInfo.new(CONFIG.MARK_DURATION, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	TweenService:Create(text, info, { TextTransparency = 1 }):Play()
	TweenService:Create(outline, info, { Transparency = 1 }):Play()
	Debris:AddItem(anchor, CONFIG.MARK_DURATION + 0.2)
end

-- The own guard stopped a hit, or a part of it. The spark and the sound come from the shield feedback below.
local function showBlocked(partly: boolean)
	ScreenFx.shake("EldoriaBlockKick", CONFIG.BLOCK_KICK_PEAK, CONFIG.BLOCK_KICK_DURATION, nil, 0, 0, true)
	showBlockText(
		blockedLabel,
		if partly then "combat.partly_blocked" else "combat.blocked",
		CONFIG.BLOCKED_COLOR,
		CONFIG.BLOCKED_DURATION
	)
end

-- The own guard broke. Spark and sound (shieldBreak) come from the shield feedback here too.
local function showGuardBreak()
	-- Read per event: the setting can change while playing. The text stays under reduced motion.
	local readOk, reduced = pcall(function()
		return GuiService.ReducedMotionEnabled
	end)
	if not (readOk and reduced == true) then
		ScreenFx.pulse(
			"EldoriaGuardBreak",
			CONFIG.GUARD_BREAK_LOOK,
			CONFIG.GUARD_BREAK_PULSE_PEAK,
			CONFIG.GUARD_BREAK_PULSE_ATTACK,
			CONFIG.GUARD_BREAK_PULSE_DURATION,
			nil,
			0,
			0,
			true
		)
	end
	showBlockText(
		blockedLabel,
		"combat.guard_broken_own",
		CONFIG.GUARD_BREAK_COLOR,
		CONFIG.GUARD_BREAK_DURATION
	)
end

-- The target stopped the own attack or a part of it, or its guard broke.
local function showAttackBlocked(broke: boolean, partly: boolean)
	local key = if partly then "combat.attack_partly_blocked" else "combat.attack_blocked"
	showBlockText(
		attackBlockedLabel,
		if broke then "combat.guard_broken_target" else key,
		if broke then CONFIG.GUARD_BREAK_COLOR else CONFIG.ATTACK_BLOCKED_COLOR,
		if broke then CONFIG.GUARD_BREAK_DURATION else CONFIG.BLOCKED_DURATION
	)
end

local function selfHitScreenFx(intensity: number)
	local now = os.clock()
	fx.vignetteStart = now
	fx.vignetteIntensity = intensity
	-- The camera shake belongs to the shared ScreenFx owner (one render step after the camera scripts, strongest wins).
	fx.shakePeak = CONFIG.SHAKE_MIN_PEAK + (CONFIG.SHAKE_MAX_PEAK - CONFIG.SHAKE_MIN_PEAK) * intensity
	ScreenFx.shake(SHAKE_KEY, fx.shakePeak, CONFIG.SHAKE_DURATION, nil, 0, 0, true)
	bind()
end

-- ---------- hitstop (local player's Action tracks only) ----------
local lastHitstop = -math.huge
local function hitstop()
	local now = os.clock()
	if now - lastHitstop < CONFIG.HITSTOP_MIN_GAP then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	local frozen = {}
	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		if track.Priority == Enum.AnimationPriority.Action then
			table.insert(frozen, { track = track, speed = track.Speed })
			track:AdjustSpeed(0)
		end
	end
	if #frozen == 0 then
		return
	end
	lastHitstop = now
	task.delay(CONFIG.HITSTOP_DURATION, function()
		for _, entry in ipairs(frozen) do
			if entry.track.IsPlaying then
				entry.track:AdjustSpeed(entry.speed)
			end
		end
	end)
end

-- ---------- target observation ----------
local targets = {} -- [humanoid] = entry
local arrivals = setmetatable({}, { __mode = "k" }) -- HitFeedback.Arrivals of the own shots, by victim model

local function after(seconds: number, run: () -> ())
	if seconds > 0 then
		task.delay(seconds, run)
	else
		run()
	end
end

-- Flash, number, particles, hit sound and grunt on a damaged character. The own cry comes with IncomingHit.
-- range = how far the sounds reach, nil for the range of the cue (OWN_RANGE for an own attack).
local function showHit(model: Model, damage: number, isSelf: boolean, range: number?)
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if not root then
		return
	end
	local color = isSelf and CONFIG.SELF_NUMBER_COLOR or CONFIG.ENEMY_NUMBER_COLOR
	flash(model, isSelf and CONFIG.SELF_FLASH_COLOR or CONFIG.ENEMY_FLASH_COLOR)
	spawnNumberAndBurst(root.Position + Vector3.new(0, CONFIG.NUMBER_HEIGHT, 0), damage, color)
	SoundHub.play(if isSelf then "hitSelf" else "hitEnemy", root.Position, range)
	if not isSelf then
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		local dead = humanoid ~= nil and humanoid.Health <= 0
		local grunt = SoundDefs.hurtCue(model:GetAttribute("EnemyType"), dead)
		if grunt then
			SoundHub.play(grunt, root.Position, range)
		end
	end
end

local function onDamage(entry, damage: number)
	local isSelf = entry.kind == "self"
	-- The own damage is never delayed; a mob hit by an own shot shows it when the shot arrives.
	local wait = if isSelf then 0 else HitFeedback.Arrivals.take(arrivals, entry.model, os.clock())
	-- Whose hit it was: read now, during the wait somebody else may hit the mob.
	local own = not isSelf and entry.model:GetAttribute("LastDamagerUserId") == player.UserId
	after(wait, function()
		if entry.removed or not CooldownGate.tryAcquire(throttle, entry.humanoid, os.clock()) then
			return
		end
		showHit(entry.model, damage, isSelf, if own then SoundDefs.OWN_RANGE else nil)
		if isSelf then
			selfHitScreenFx(HitFeedback.intensity(damage, entry.humanoid.MaxHealth))
		end
	end)
end

local function untrack(humanoid: Humanoid)
	local entry = targets[humanoid]
	if not entry then
		return
	end
	targets[humanoid] = nil
	entry.removed = true
	for _, connection in ipairs(entry.connections) do
		connection:Disconnect()
	end
	CooldownGate.forget(throttle, humanoid)
end

local function track(model: Model, humanoid: Humanoid, kind: string)
	if targets[humanoid] then
		return
	end
	local entry =
		{ model = model, humanoid = humanoid, kind = kind, state = nil, dirty = false, connections = {} }
	targets[humanoid] = entry

	-- Health and MaxHealth can arrive in either order: mark dirty and sample both next frame.
	local function sample()
		entry.dirty = false
		if entry.removed then
			return
		end
		local damage, nextState =
			HitFeedback.HealthTracker.sample(entry.state, humanoid.Health, humanoid.MaxHealth)
		entry.state = nextState
		if damage > 0 then
			onDamage(entry, damage)
		end
	end
	local function markDirty()
		if entry.dirty or entry.removed then
			return
		end
		entry.dirty = true
		RunService.Heartbeat:Once(sample)
	end

	sample() -- first sample = baseline (no effect)
	table.insert(entry.connections, humanoid.HealthChanged:Connect(markDirty))
	table.insert(entry.connections, humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(markDirty))
	table.insert(
		entry.connections,
		model.AncestryChanged:Connect(function(_, parent)
			if parent == nil then
				untrack(humanoid)
			end
		end)
	)
	table.insert(
		entry.connections,
		humanoid.AncestryChanged:Connect(function(_, parent)
			if parent == nil then
				untrack(humanoid)
			end
		end)
	)
end

local function trackEnemy(model: Instance)
	if not model:IsA("Model") then
		return
	end
	task.spawn(function()
		local humanoid = model:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") and model:IsDescendantOf(workspace) then
			track(model, humanoid, "enemy")
		end
	end)
end

local function trackCharacter(character: Model)
	task.spawn(function()
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			-- Fresh baseline for each character (respawn).
			track(character, humanoid, "self")
		end
	end)
end

player.CharacterAdded:Connect(trackCharacter)
if player.Character then
	trackCharacter(player.Character)
end

task.spawn(function()
	local enemies = workspace:WaitForChild("Enemies", 60)
	if not enemies then
		warn("[Eldoria] Workspace.Enemies not found – enemy hit feedback disabled.")
		return
	end
	enemies.ChildAdded:Connect(trackEnemy)
	for _, child in ipairs(enemies:GetChildren()) do
		trackEnemy(child)
	end
end)

-- ---------- shield feedback (EldoriaBlockSeq / EldoriaGuardBreakSeq, any player's character) ----------
local GUARD_DIRECTION_ATTRIBUTE = "EldoriaGuardDir" -- direction of a raised sword guard, else nil
local SHIELD = {
	BLOCK = { -- its cue depends on the guard: blockCueOf
		attribute = "EldoriaBlockSeq",
		color = Color3.fromRGB(255, 220, 140),
		count = 8,
		speed = NumberRange.new(5, 10),
		size = 0.3,
	},
	BREAK = {
		attribute = "EldoriaGuardBreakSeq",
		color = Color3.fromRGB(255, 70, 40),
		count = 24,
		speed = NumberRange.new(8, 18),
		size = 0.6,
		cue = "shieldBreak",
	},
	LIFETIME = 0.5,
	FORWARD = 1.2, -- studs in front of the shield part
}

-- The sound of a block or guard break. Ask as soon as the message or counter arrives, not after a wait: lowering the guard
-- clears its direction.
local function blockCueOf(character: Model, style): string
	return style.cue or HitFeedback.blockCue(character:GetAttribute(GUARD_DIRECTION_ATTRIBUTE))
end

local function shieldEffect(character: Model, style, cue: string, range: number?)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local arm = character:FindFirstChild("LeftLowerArm") -- EquipmentVisualDefs.WoodenShield is worn here
	local base = if arm and arm:IsA("BasePart") then arm.Position else root.Position
	local anchor = newAnchor("ShieldFXAnchor", base + root.CFrame.LookVector * SHIELD.FORWARD)

	local emitter = Instance.new("ParticleEmitter")
	emitter.Enabled = false
	emitter.Color = ColorSequence.new(style.color)
	emitter.LightEmission = 0.8
	emitter.Lifetime = NumberRange.new(0.15, 0.3)
	emitter.Speed = style.speed
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, style.size),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Parent = anchor
	emitter:Emit(style.count)

	SoundHub.play(cue, anchor.Position, range)
	Debris:AddItem(anchor, SHIELD.LIFETIME + 1) -- removes the anchor with its emitter
end

local blockClaims = setmetatable({}, { __mode = "k" }) -- HitFeedback.BlockClaims, by victim character

-- A raised counter. The own block shows at once; a block of somebody else may be the own attack, whose CombatResult shows it.
local function onShieldCounter(character: Model, style)
	local cue = blockCueOf(character, style)
	if character == player.Character then
		shieldEffect(character, style, cue)
	elseif HitFeedback.BlockClaims.raised(blockClaims, character, os.clock()) then
		task.delay(HitFeedback.GRACE_SECONDS, function()
			if HitFeedback.BlockClaims.release(blockClaims, character) then
				shieldEffect(character, style, cue)
			end
		end)
	end
end

local shieldWatched: { [Model]: { RBXScriptConnection } } = {}

local function unwatchShield(character: Model)
	local connections = shieldWatched[character]
	if not connections then
		return
	end
	shieldWatched[character] = nil
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
end

local function watchShield(character: Model)
	if shieldWatched[character] then
		return
	end
	local connections = {}
	shieldWatched[character] = connections
	for _, style in ipairs({ SHIELD.BLOCK, SHIELD.BREAK }) do
		-- Per-character baseline: a missing attribute is 0, the first read never plays, a lower value resets.
		local _, baseline = HitFeedback.sequenceStep(nil, character:GetAttribute(style.attribute))
		table.insert(
			connections,
			character:GetAttributeChangedSignal(style.attribute):Connect(function()
				local play, nextBaseline =
					HitFeedback.sequenceStep(baseline, character:GetAttribute(style.attribute))
				baseline = nextBaseline
				if play then
					onShieldCounter(character, style)
				end
			end)
		)
	end
	table.insert(
		connections,
		character.AncestryChanged:Connect(function(_, parent)
			if parent == nil then
				unwatchShield(character)
			end
		end)
	)
end

local function watchShieldPlayer(other: Player)
	other.CharacterAdded:Connect(watchShield)
	other.CharacterRemoving:Connect(unwatchShield)
	if other.Character then
		watchShield(other.Character)
	end
end

Players.PlayerAdded:Connect(watchShieldPlayer)
for _, other in ipairs(Players:GetPlayers()) do
	watchShieldPlayer(other)
end

-- ---------- messages of the server ----------

-- The own attack. Mob damage is shown from the health drop, damage to a player from the message.
local function onCombatResult(payload)
	local view, mark = HitFeedback.attackerView(payload), HitFeedback.rangedMark(payload)
	if view == nil and mark == nil then
		return
	end
	local melee = payload.source == "melee"
	local victim = payload.victim -- nil when it is not streamed in
	local now = os.clock()
	local wait = if melee then 0 else ShotLead.wait(payload) -- the visible arrow may be ahead
	if mark then
		after(wait, function()
			showMark(payload, mark)
		end)
	end
	if view == "hit" then
		if melee then
			hitstop()
		end
		if victim and payload.damage then
			after(wait, function()
				showHit(victim, payload.damage, false, SoundDefs.OWN_RANGE)
			end)
		elseif victim and wait > 0 then
			HitFeedback.Arrivals.announce(arrivals, victim, now, now + wait)
		end
	elseif view then
		local broke = view == "guardBreak"
		local style = if broke then SHIELD.BREAK else SHIELD.BLOCK
		local cue = nil
		if victim then
			HitFeedback.BlockClaims.claim(blockClaims, victim, now)
			cue = blockCueOf(victim, style)
		end
		after(wait, function()
			-- A blocked shot has its mark at the target; only the broken guard is said on the screen too.
			if melee or broke then
				showAttackBlocked(broke, view == "partialBlock") -- needs no character
			end
			if victim then
				shieldEffect(victim, style, cue, SoundDefs.OWN_RANGE)
				if type(payload.damage) == "number" and payload.damage > 0 then -- the guard stopped only a part
					showHit(victim, payload.damage, false, SoundDefs.OWN_RANGE)
				end
			end
		end)
	end
end

local function onIncomingHit(payload)
	local view = HitFeedback.victimView(payload)
	if view == "blocked" or view == "partialBlock" then
		showBlocked(view == "partialBlock")
		if view == "partialBlock" and payload.from then
			showHitDirection(payload.from)
		end
	elseif view == "guardBreak" then
		showGuardBreak()
	elseif view == "hit" then
		SoundHub.play("heroHurt")
		if payload.from then
			showHitDirection(payload.from)
		end
	end
end

for name, handler in pairs({ CombatResult = onCombatResult, IncomingHit = onIncomingHit }) do
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
		local remote = remotes and remotes:WaitForChild(name, 30)
		if remote then
			remote.OnClientEvent:Connect(handler)
		end
	end)
end
