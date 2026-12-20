--[[
	Eldoria – Weather Effects (Client)
	Shows rain particles that follow the camera during Rain and Storm weather.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local _player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local weatherRemote =
	ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("Remotes"):WaitForChild("WeatherChanged", 10)
if not weatherRemote then
	return
end

-- Invisible rain cloud that hovers above the camera
local rainPart = Instance.new("Part")
rainPart.Name = "EldoriaRainCloud"
rainPart.Size = Vector3.new(140, 1, 140)
rainPart.Transparency = 1
rainPart.Anchored = true
rainPart.CanCollide = false
rainPart.CanQuery = false
rainPart.CanTouch = false

local emitter = Instance.new("ParticleEmitter")
emitter.Name = "Rain"
emitter.EmissionDirection = Enum.NormalId.Bottom
emitter.Rate = 0
emitter.Speed = NumberRange.new(70, 90)
emitter.Lifetime = NumberRange.new(1.0, 1.3)
emitter.Size = NumberSequence.new(0.15)
emitter.Transparency = NumberSequence.new(0.55)
emitter.Color = ColorSequence.new(Color3.fromRGB(190, 210, 235))
emitter.Acceleration = Vector3.new(0, -30, 0)
emitter.LightInfluence = 1
emitter.Parent = rainPart
rainPart.Parent = camera

-- Keep the rain cloud above the camera
RunService.RenderStepped:Connect(function()
	if emitter.Rate > 0 and rainPart.Parent then
		rainPart.CFrame = CFrame.new(camera.CFrame.Position + Vector3.new(0, 60, 0))
	end
end)

local RATES = { Rain = 350, Storm = 700 }

weatherRemote.OnClientEvent:Connect(function(stateId)
	local rate = RATES[stateId] or 0
	if rate > 0 and rainPart.Parent == nil then
		rainPart.Parent = camera
	end
	emitter.Rate = rate
	if rate == 0 then
		-- Detach once the last drops have fallen out
		task.delay(2, function()
			if emitter.Rate == 0 then
				rainPart.Parent = nil
			end
		end)
	end
end)
