--[[
	Eldoria – client hit feedback (presentation only, BB-041).
	Derives "damage dealt" from observed Humanoid health drops (enemies in Workspace.Enemies and the
	local player) and shows: Highlight flash, floating damage number, particle burst, own-damage
	vignette + camera shake, and a short hitstop on the local player's Action animation tracks when
	SurvivorCore reports a melee hit. No remotes are added and no damage decision is made here;
	the server stays authoritative. Shield feedback (end of file): a spark and a sound at the shield when the
	character attribute EldoriaBlockSeq (a blocked hit) or EldoriaGuardBreakSeq (guard break) rises; the
	server raises exactly one of them per blocked hit. Runtime behaviour is UNVERIFIED in Studio.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local CooldownGate = require(ReplicatedStorage.Eldoria.CooldownGate)
local HitFeedback = require(ReplicatedStorage.Eldoria.HitFeedback)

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
	VIGNETTE_DURATION = 0.5,
	VIGNETTE_MIN_ALPHA = 0.25,
	VIGNETTE_MAX_ALPHA = 0.75,
	VIGNETTE_EDGE = 0.22, -- screen fraction covered by each edge gradient
	VIGNETTE_COLOR = Color3.fromRGB(190, 15, 15),
	SHAKE_DURATION = 0.22,
	SHAKE_MIN_PEAK = 0.12, -- studs at intensity 0
	SHAKE_MAX_PEAK = 0.6, -- studs at intensity 1
	HITSTOP_DURATION = 0.06,
	HITSTOP_MIN_GAP = 0.2,
	SOUND_VOLUME = 0.6,
}
-- Hook for licensed sound asset ids (none yet; skipped when empty): { enemyHit = {...}, selfHit = {...} }
local SOUND_IDS: { [string]: { string } } = {}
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

-- ---------- sound hook ----------
local function playSound(kind: string, parent: Instance)
	local ids = SOUND_IDS[kind]
	if not ids or #ids == 0 then
		return
	end
	local sound = Instance.new("Sound")
	sound.SoundId = ids[math.random(1, #ids)]
	sound.Volume = CONFIG.SOUND_VOLUME
	sound.Parent = parent
	sound:Play()
	Debris:AddItem(sound, 3)
end

-- ---------- damage number + particle burst ----------
local function spawnNumberAndBurst(position: Vector3, damage: number, color: Color3, kind: string)
	local anchor = Instance.new("Part")
	anchor.Name = "HitFXAnchor"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.new(position)
	anchor.Parent = fxFolder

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

	playSound(kind, anchor)
	Debris:AddItem(anchor, CONFIG.NUMBER_LIFETIME + 0.2)
end

-- ---------- own-damage vignette ----------
local vignetteFrames = {}
do
	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaHitVignette"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 50
	gui.Parent = player:WaitForChild("PlayerGui")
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
end

-- ---------- render-step driven vignette + camera shake ----------
local RENDER_NAME = "EldoriaHitFeedback"
local fx = {
	vignetteStart = -math.huge,
	vignetteIntensity = 0,
	shakeStart = -math.huge,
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
	local amplitude = HitFeedback.shakeAmplitude(fx.shakePeak, now - fx.shakeStart, CONFIG.SHAKE_DURATION)
	if amplitude > 0 then
		-- Applied after the camera script each frame; the camera recomputes its CFrame, so no drift.
		local cam = workspace.CurrentCamera
		if cam then
			cam.CFrame = cam.CFrame
				* CFrame.new((math.random() - 0.5) * 2 * amplitude, (math.random() - 0.5) * 2 * amplitude, 0)
		end
	end
	if vignette <= 0 and amplitude <= 0 then
		unbind()
	end
end

local function selfHitScreenFx(intensity: number)
	local now = os.clock()
	fx.vignetteStart = now
	fx.vignetteIntensity = intensity
	fx.shakeStart = now
	fx.shakePeak = CONFIG.SHAKE_MIN_PEAK + (CONFIG.SHAKE_MAX_PEAK - CONFIG.SHAKE_MIN_PEAK) * intensity
	if not fx.bound then
		fx.bound = true
		RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 1, onRender)
	end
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

local function onDamage(entry, damage: number)
	if not CooldownGate.tryAcquire(throttle, entry.humanoid, os.clock()) then
		return
	end
	local model = entry.model
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if not root then
		return
	end
	local isSelf = entry.kind == "self"
	local intensity = HitFeedback.intensity(damage, entry.humanoid.MaxHealth)
	local color = isSelf and CONFIG.SELF_NUMBER_COLOR or CONFIG.ENEMY_NUMBER_COLOR
	flash(model, isSelf and CONFIG.SELF_FLASH_COLOR or CONFIG.ENEMY_FLASH_COLOR)
	spawnNumberAndBurst(
		root.Position + Vector3.new(0, CONFIG.NUMBER_HEIGHT, 0),
		damage,
		color,
		isSelf and "selfHit" or "enemyHit"
	)
	if isSelf then
		selfHitScreenFx(intensity)
	end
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

-- ---------- hitstop trigger: existing SurvivorCore CombatResult remote ----------
task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
	local resultRemote = remotes and remotes:WaitForChild("CombatResult", 30)
	if not resultRemote then
		return
	end
	resultRemote.OnClientEvent:Connect(function(payload)
		if type(payload) == "table" and payload.source == "melee" and payload.hit == true then
			hitstop()
		end
	end)
end)

-- ---------- shield feedback (EldoriaBlockSeq / EldoriaGuardBreakSeq, any player's character) ----------
local SHIELD = {
	BLOCK = {
		attribute = "EldoriaBlockSeq",
		color = Color3.fromRGB(255, 220, 140),
		count = 8,
		speed = NumberRange.new(5, 10),
		size = 0.3,
		playbackSpeed = 1.25,
	},
	BREAK = {
		attribute = "EldoriaGuardBreakSeq",
		color = Color3.fromRGB(255, 70, 40),
		count = 24,
		speed = NumberRange.new(8, 18),
		size = 0.6,
		playbackSpeed = 0.6,
	},
	SOUND_ID = "rbxasset://sounds/action_jump_land.mp3",
	SOUND_VOLUME = 0.7,
	LIFETIME = 0.5,
	FORWARD = 1.2, -- studs in front of the shield part
}

local function shieldEffect(character: Model, style)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local arm = character:FindFirstChild("LeftLowerArm") -- EquipmentVisualDefs.WoodenShield is worn here
	local base = if arm and arm:IsA("BasePart") then arm.Position else root.Position
	local anchor = Instance.new("Part")
	anchor.Name = "ShieldFXAnchor"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.new(base + root.CFrame.LookVector * SHIELD.FORWARD)
	anchor.Parent = fxFolder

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

	local sound = Instance.new("Sound")
	sound.SoundId = SHIELD.SOUND_ID
	sound.Volume = SHIELD.SOUND_VOLUME
	sound.PlaybackSpeed = style.playbackSpeed
	sound.RollOffMaxDistance = 80
	sound.Parent = anchor
	sound:Play()
	Debris:AddItem(anchor, SHIELD.LIFETIME + 1) -- removes the anchor with its emitter and sound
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
					shieldEffect(character, style)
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
