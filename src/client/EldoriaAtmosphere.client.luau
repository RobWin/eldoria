--[[
	Eldoria - region atmosphere (client composition root, presentation only, combined place "four"). Builds the
	instances for RegionAtmosphere: one invisible box part and emitter per layer of AtmosphereDefs, a pool of leaf
	parts, and its own BloomEffect and SunRaysEffect (each only when Lighting has none once the game has loaded).
	It is the only writer of workspace.GlobalWind and, apart from the temporary SampleMood, of the client Lighting ExposureCompensation, OutdoorAmbient
	and Ambient (night lift) and restores them when it stops. The Atmosphere, Clouds, Brightness,
	Sky and ClockTime belong to other owners and are not written here.
	Look and frame rate are UNVERIFIED in Studio.
]]

local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local AtmosphereDefs = require(Eldoria:WaitForChild("AtmosphereDefs"))
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))

if
	PlaceConfig.role(game.PlaceId, game.GameId) ~= "realm"
	or PlaceConfig.realmOf(game.PlaceId) ~= AtmosphereDefs.PLACE
then
	return
end

local RealmRegions = require(Eldoria:WaitForChild("RealmRegions"))
local UnderwaterState = require(script.Parent:WaitForChild("UnderwaterState"))
local RegionAtmosphere = require(script.Parent:WaitForChild("RegionAtmosphere"))
local FxCommon = require(script.Parent:WaitForChild("Fx"):WaitForChild("FxCommon"))

local problems = AtmosphereDefs.validate()
if #problems > 0 then
	warn("[Eldoria] Atmosphere definitions invalid, not started: " .. problems[1])
	return
end

-- The place's own post effects have replicated by then.
if not game:IsLoaded() then
	game.Loaded:Wait()
end

local HIP_HEIGHT = 3 -- studs from the root part down to the feet
local HIDDEN = CFrame.new(0, -400, 0)

local player = Players.LocalPlayer
local folder = Instance.new("Folder")
folder.Name = "EldoriaAtmosphereLocal"
folder.Parent = workspace

local function focus(): (number?, number?, number?, number?, number?, number?)
	local camera = workspace.CurrentCamera
	if camera == nil then
		return nil
	end
	local eye = camera.CFrame.Position
	local character = player.Character
	local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
	if root ~= nil and root:IsA("BasePart") then
		local at = root.Position
		return eye.X, eye.Y, eye.Z, at.X, at.Y - HIP_HEIGHT, at.Z
	end
	return eye.X, eye.Y, eye.Z, eye.X, eye.Y - 2 * HIP_HEIGHT, eye.Z
end

local function createLayer(layer: any): any
	local size = Vector3.new(layer.box.x, layer.box.y, layer.box.z)
	local part = FxCommon.newPart(layer.key, CFrame.new(), size, folder)
	local emitter = FxCommon.newEmitter(layer.key, layer.emitter, AtmosphereDefs.textures :: any, 0, part)
	emitter.WindAffectsDrag = true
	emitter.Enabled = false
	return {
		setRate = function(rate: number)
			emitter.Rate = rate
			emitter.Enabled = rate > 0
		end,
		place = function(x: number, y: number, z: number)
			part.CFrame = CFrame.new(x, y, z)
		end,
		clear = function()
			emitter:Clear()
		end,
		destroy = function()
			part:Destroy()
		end,
	}
end

-- Leaves are thin tinted ovals (a sphere mesh stretched by the part size), no sprite. Fixed pool and fixed arrays.
local function createLeaves(count: number): any
	local parts: { BasePart } = table.create(count)
	local frames: { CFrame } = table.create(count, HIDDEN)
	for i = 1, count do
		local scale = 0.8 + 0.5 * (i % 5) / 4
		local size = Vector3.new(0.55 * scale, 0.05, 0.3 * scale)
		local part = FxCommon.newPart("Leaf", HIDDEN, size, folder)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = part
		parts[i] = part
	end
	return {
		show = function(i: number, colour: any)
			parts[i].Color = FxCommon.color(colour)
			parts[i].Transparency = 0
		end,
		hide = function(i: number)
			parts[i].Transparency = 1
			frames[i] = HIDDEN
			parts[i].CFrame = HIDDEN
		end,
		move = function(i: number, x: number, y: number, z: number, turn: number)
			frames[i] = CFrame.new(x, y, z)
				* CFrame.Angles(math.sin(turn) * 0.9, turn * 0.6, math.cos(turn) * 0.7)
		end,
		flush = function()
			workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
		end,
		destroy = function()
			for _, part in ipairs(parts) do
				part:Destroy()
			end
		end,
	}
end

local function createPost(): any
	local bloomEffect: BloomEffect? = nil
	local raysEffect: SunRaysEffect? = nil
	if Lighting:FindFirstChildWhichIsA("BloomEffect") == nil then
		local effect = Instance.new("BloomEffect")
		effect.Name = "EldoriaRegionBloom"
		effect.Intensity = 0
		effect.Parent = Lighting
		bloomEffect = effect
	end
	if Lighting:FindFirstChildWhichIsA("SunRaysEffect") == nil then
		local effect = Instance.new("SunRaysEffect")
		effect.Name = "EldoriaRegionSunRays"
		effect.Intensity = 0
		effect.Parent = Lighting
		raysEffect = effect
	end
	return {
		apply = function(bloom: any, rays: any)
			if bloomEffect ~= nil then
				bloomEffect.Intensity = bloom.intensity
				bloomEffect.Size = bloom.size
				bloomEffect.Threshold = bloom.threshold
			end
			if raysEffect ~= nil then
				raysEffect.Intensity = rays.intensity
				raysEffect.Spread = rays.spread
			end
		end,
		setEnabled = function(enabled: boolean)
			if bloomEffect ~= nil then
				bloomEffect.Enabled = enabled
			end
			if raysEffect ~= nil then
				raysEffect.Enabled = enabled
			end
		end,
		destroy = function()
			if bloomEffect ~= nil then
				bloomEffect:Destroy()
			end
			if raysEffect ~= nil then
				raysEffect:Destroy()
			end
		end,
	}
end

local ok, result = pcall(RegionAtmosphere.start, {
	defs = AtmosphereDefs,
	weights = RealmRegions.weights,
	focus = focus,
	clockTime = function()
		return Lighting.ClockTime
	end,
	isSubmerged = UnderwaterState.isSubmerged,
	scale = function()
		return if GuiService.ReducedMotionEnabled then AtmosphereDefs.REDUCED_MOTION_SCALE else 1
	end,
	random = math.random,
	createLayer = createLayer,
	createLeaves = createLeaves,
	createPost = createPost,
	wind = {
		get = function()
			return workspace.GlobalWind
		end,
		set = function(x: number, y: number, z: number)
			workspace.GlobalWind = Vector3.new(x, y, z)
		end,
		restore = function(saved: Vector3)
			workspace.GlobalWind = saved
		end,
	},
	lighting = {
		get = function()
			local outdoor, ambient = Lighting.OutdoorAmbient, Lighting.Ambient
			return {
				exposure = Lighting.ExposureCompensation,
				outdoor = { r = outdoor.R * 255, g = outdoor.G * 255, b = outdoor.B * 255 },
				ambient = { r = ambient.R * 255, g = ambient.G * 255, b = ambient.B * 255 },
			}
		end,
		set = function(
			exposure: number,
			outR: number,
			outG: number,
			outB: number,
			ambR: number,
			ambG: number,
			ambB: number
		)
			Lighting.ExposureCompensation = exposure
			Lighting.OutdoorAmbient = Color3.new(outR / 255, outG / 255, outB / 255)
			Lighting.Ambient = Color3.new(ambR / 255, ambG / 255, ambB / 255)
		end,
		restore = function(saved: any)
			Lighting.ExposureCompensation = saved.exposure
			Lighting.OutdoorAmbient =
				Color3.new(saved.outdoor.r / 255, saved.outdoor.g / 255, saved.outdoor.b / 255)
			Lighting.Ambient = Color3.new(saved.ambient.r / 255, saved.ambient.g / 255, saved.ambient.b / 255)
		end,
	},
	connectStep = function(step)
		local connection = RunService.Heartbeat:Connect(step)
		return function()
			connection:Disconnect()
		end
	end,
	warn = function(message)
		warn(message)
	end,
})
if not ok then
	folder:Destroy()
	warn("[Eldoria] Region atmosphere not started", result)
	return
end
-- The light base is captured by now: the sample mood may start (its run gate needs this attribute).
player:SetAttribute("EldoriaAtmosphereReady", true)

-- The script outlives the character; a respawn starts with an empty air volume at the new position.
local respawn = player.CharacterAdded:Connect(function()
	result:reset()
end)

script.Destroying:Once(function()
	respawn:Disconnect()
	player:SetAttribute("EldoriaAtmosphereReady", nil)
	result:stop()
	folder:Destroy()
end)
