--!strict
-- Underwater look (client presentation only). OFF BY DEFAULT: nothing is created or watched per frame until the
-- workspace attribute EldoriaFxUnderwater is true, and switching it off restores everything at once.
--
-- While on, a 10 Hz loop reads Terrain:ReadVoxelChannels around the camera (LiquidOccupancy at the camera voxel).
-- A per-frame connection exists only while the blend alpha changes or the camera is submerged. The blend drives a
-- client-made ColorCorrectionEffect and BlurEffect in Lighting, bubbles and drifting specks around the camera,
-- SoundService.AmbientReverb = UnderWater (previous value restored), the Atmosphere Color/Decay (saved and
-- restored) and, through UnderwaterState, the Density/Haze/Glare overlay that WeatherApplier lerps in.
--   start(ctx) -> { stop = () -> () }
-- ctx = { defs, logic, state (UnderwaterState), realm, reducedMotion = () -> boolean, folderName }

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local FxCommon = require(script.Parent:WaitForChild("FxCommon"))

local Underwater = {}

function Underwater.start(ctx: any): { stop: () -> () }
	local defs, logic, state = ctx.defs, ctx.logic, ctx.state
	local look = defs.underwater[defs.resolveRealm(ctx.realm)]
	local params = defs.underwaterParams
	local terrain = workspace:FindFirstChildOfClass("Terrain")

	local enabled = false
	local stopped = false
	local targetAlpha = 0
	local alpha = 0
	local loopThread: thread? = nil
	local stepConnection: RBXScriptConnection? = nil
	local lastApplied = -1
	local colorCorrection: ColorCorrectionEffect? = nil
	local blur: BlurEffect? = nil
	local bubblePart: Part? = nil
	local bubbleEmitters: { ParticleEmitter } = {}
	-- Saved values, restored when alpha returns to 0 and when the switch goes off.
	local savedReverb: Enum.ReverbType? = nil
	local savedAtmosphere: Atmosphere? = nil
	local savedColor: Color3? = nil
	local savedDecay: Color3? = nil
	local warnedRead = false
	local attributeConnection: RBXScriptConnection? = nil

	local function restoreEnvironment()
		if savedReverb ~= nil then
			SoundService.AmbientReverb = savedReverb
			savedReverb = nil
		end
		local atmosphere = savedAtmosphere
		if atmosphere ~= nil and atmosphere.Parent ~= nil then
			if savedColor ~= nil then
				atmosphere.Color = savedColor
			end
			if savedDecay ~= nil then
				atmosphere.Decay = savedDecay
			end
		end
		savedAtmosphere, savedColor, savedDecay = nil, nil, nil
	end

	local function captureEnvironment()
		if savedReverb == nil then
			savedReverb = SoundService.AmbientReverb
		end
		if savedAtmosphere == nil then
			local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
			if atmosphere ~= nil then
				savedAtmosphere = atmosphere
				savedColor = atmosphere.Color
				savedDecay = atmosphere.Decay
			end
		end
	end

	local function rateScale(): number
		return if ctx.reducedMotion() then defs.reducedMotion.rateScale else 1
	end

	-- The post effects exist only while the blend alpha is above 0, so a dry camera pays nothing.
	local function ensureEffects()
		if colorCorrection ~= nil then
			return
		end
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "EldoriaFxUnderwaterColor"
		cc.Parent = Lighting
		local bl = Instance.new("BlurEffect")
		bl.Name = "EldoriaFxUnderwaterBlur"
		bl.Size = 0
		bl.Parent = Lighting
		colorCorrection, blur = cc, bl
	end

	local function removeEffects()
		if colorCorrection ~= nil then
			colorCorrection:Destroy()
			colorCorrection = nil
		end
		if blur ~= nil then
			blur:Destroy()
			blur = nil
		end
	end

	local function ensureBubbles()
		if bubblePart ~= nil then
			return
		end
		local camera = workspace.CurrentCamera
		local origin = if camera ~= nil then camera.CFrame else CFrame.new()
		local part =
			FxCommon.newPart("EldoriaFxUnderwaterBubbles", origin, Vector3.new(24, 14, 24), workspace)
		bubblePart = part
		local bubbles = FxCommon.newEmitter("Bubbles", params.bubbles, defs.textures, rateScale(), part)
		local drift = FxCommon.newEmitter("Drift", params.drift, defs.textures, rateScale(), part)
		bubbles.Acceleration = Vector3.new(0, 4, 0)
		drift.Acceleration = Vector3.new(0.5, 0.2, 0)
		bubbleEmitters = { bubbles, drift }
	end

	local function removeBubbles()
		if bubblePart ~= nil then
			bubblePart:Destroy()
			bubblePart = nil
		end
		bubbleEmitters = {}
	end

	local function neutral()
		state.set(0, nil)
		removeEffects()
		restoreEnvironment()
		removeBubbles()
	end

	-- Applies the blend at `alpha` (0..1) to every owned effect.
	local function apply()
		if alpha <= 0 then
			neutral()
			return
		end
		captureEnvironment()
		ensureEffects()
		ensureBubbles()
		local white = Color3.new(1, 1, 1)
		if colorCorrection ~= nil then
			colorCorrection.TintColor = white:Lerp(FxCommon.color(look.tint), alpha)
			colorCorrection.Saturation = look.saturation * alpha
			colorCorrection.Brightness = look.brightness * alpha
			colorCorrection.Contrast = look.contrast * alpha
		end
		if blur ~= nil then
			blur.Size = look.blur * alpha
		end
		for _, emitter in ipairs(bubbleEmitters) do
			emitter.Enabled = alpha > 0.5
		end
		SoundService.AmbientReverb = Enum.ReverbType.UnderWater
		local atmosphere = savedAtmosphere
		if atmosphere ~= nil and atmosphere.Parent ~= nil and savedColor ~= nil and savedDecay ~= nil then
			atmosphere.Color = savedColor:Lerp(FxCommon.color(look.atmosphereColor), alpha)
			atmosphere.Decay = savedDecay:Lerp(FxCommon.color(look.atmosphereDecay), alpha)
		end
		state.set(alpha, look.fog)
	end

	local function onStep(dt: number)
		alpha = logic.stepAlpha(alpha, targetAlpha, dt, params.fadeIn, params.fadeOut)
		if alpha ~= lastApplied then
			lastApplied = alpha
			apply()
		end
		local camera = workspace.CurrentCamera
		if bubblePart ~= nil and camera ~= nil then
			bubblePart.CFrame = CFrame.new(camera.CFrame.Position)
		end
		if alpha == targetAlpha and alpha <= 0 and stepConnection ~= nil then
			stepConnection:Disconnect()
			stepConnection = nil
		end
	end

	local function ensureStepping()
		if stepConnection == nil and enabled then
			stepConnection = RunService.Heartbeat:Connect(onStep)
		end
	end

	-- One voxel read at the camera. Returns true when the camera is under the liquid surface.
	local function readSubmerged(): boolean
		local camera = workspace.CurrentCamera
		if camera == nil or terrain == nil then
			return false
		end
		local position = camera.CFrame.Position
		local region = Region3.new(position - Vector3.new(2, 2, 2), position + Vector3.new(2, 2, 2))
		local ok, result = pcall(function()
			local expanded = region:ExpandToGrid(params.resolution)
			local min = expanded.CFrame.Position - expanded.Size / 2
			local channels = terrain:ReadVoxelChannels(expanded, params.resolution, { "LiquidOccupancy" })
			return { channels = channels, min = min }
		end)
		if not ok then
			if not warnedRead then
				warnedRead = true
				warn("[Eldoria] Underwater voxel read failed: " .. tostring(result))
			end
			return false
		end
		local channels = result.channels.LiquidOccupancy
		-- Size is a key of the returned dictionary, not of the channel array.
		local size = result.channels.Size
		local ix, iy, iz = logic.voxelIndex(
			{ x = position.X, y = position.Y, z = position.Z },
			{ x = result.min.X, y = result.min.Y, z = result.min.Z },
			params.resolution,
			{ x = size.X, y = size.Y, z = size.Z }
		)
		if ix == nil or iy == nil or iz == nil then
			return false
		end
		local occupancy = channels[ix][iy][iz]
		return logic.isUnderwater(
			position.Y,
			logic.voxelBottom(result.min.Y, params.resolution, iy),
			occupancy,
			params.resolution
		)
	end

	local function poll()
		local submerged = readSubmerged()
		targetAlpha = if submerged then 1 else 0
		if alpha ~= targetAlpha or alpha > 0 then
			ensureStepping()
		end
	end

	local function enable()
		if enabled or stopped then
			return
		end
		enabled = true
		loopThread = task.spawn(function()
			while enabled do
				poll()
				task.wait(params.checkInterval)
			end
		end)
	end

	local function disable()
		if not enabled then
			return
		end
		enabled = false
		if loopThread ~= nil then
			pcall(task.cancel, loopThread)
			loopThread = nil
		end
		if stepConnection ~= nil then
			stepConnection:Disconnect()
			stepConnection = nil
		end
		targetAlpha, alpha, lastApplied = 0, 0, -1
		neutral()
	end

	local function sync()
		if workspace:GetAttribute(defs.ATTR_UNDERWATER) == true then
			enable()
		else
			disable()
		end
	end
	attributeConnection = workspace:GetAttributeChangedSignal(defs.ATTR_UNDERWATER):Connect(sync)
	sync()

	return {
		stop = function()
			stopped = true
			if attributeConnection ~= nil then
				attributeConnection:Disconnect()
				attributeConnection = nil
			end
			disable()
		end,
	}
end

return Underwater
