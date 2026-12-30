--[[
	Eldoria – Weather Effects (Client)
	Shows rain particles that follow the camera while the replicated weather state has precipitation.
	Rates come from WeatherDefs; the per-frame hook is connected only while it is raining.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local camera = workspace.CurrentCamera
local player = Players.LocalPlayer

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DefinitionRegistry = require(Eldoria:WaitForChild("DefinitionRegistry"))
local WeatherDefs = require(Eldoria:WaitForChild("WeatherDefs"))
local MoodBlend = require(Eldoria:WaitForChild("MoodBlend"))
local SoundDirector = require(Eldoria:WaitForChild("SoundDirector"))
local UnderwaterState = require(script.Parent:WaitForChild("UnderwaterState"))

local weather = WeatherDefs.build(DefinitionRegistry)
local stateInstance = Eldoria:WaitForChild(WeatherDefs.STATE_INSTANCE, 30)
if weather == nil or stateInstance == nil then
	return
end
local ATTR = WeatherDefs.ATTR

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

local stepConnection: RBXScriptConnection? = nil
local detachToken = 0

local function followCamera()
	rainPart.CFrame = CFrame.new(camera.CFrame.Position + Vector3.new(0, 60, 0))
end

local function setRate(rate: number)
	detachToken += 1
	if rate > 0 then
		if rainPart.Parent == nil then
			rainPart.Parent = camera
		end
		followCamera()
		if stepConnection == nil then
			stepConnection = RunService.RenderStepped:Connect(followCamera)
		end
		emitter.Rate = rate
		return
	end
	emitter.Rate = 0
	if stepConnection then
		stepConnection:Disconnect()
		stepConnection = nil
	end
	-- Detach once the last drops have fallen out
	local token = detachToken
	task.delay(2, function()
		if token == detachToken then
			rainPart.Parent = nil
		end
	end)
end

local function refresh()
	local resolved = MoodBlend.resolveState({
		-- The sunny sample mood (EldoriaSampleMood on the local player) counts as dry: no rain particles.
		state = SoundDirector.perceivedWeather(
			stateInstance:GetAttribute(ATTR.state),
			player:GetAttribute("EldoriaSampleMood") == true
		),
	}, weather.byId, WeatherDefs.DEFAULT_ID, WeatherDefs.TRANSITION_SECONDS, 0)
	-- No rain under water (UnderwaterState is only above 0 while the optional underwater FX is on).
	local rate = if UnderwaterState.isSubmerged() then 0 else weather.byId[resolved.state].precipitationRate
	setRate(rate)
end

local stateConnection = stateInstance:GetAttributeChangedSignal(ATTR.state):Connect(refresh)
-- Event driven: the sample mood switches on and off by itself, so the rain must follow that attribute too.
local moodConnection = player:GetAttributeChangedSignal("EldoriaSampleMood"):Connect(refresh)
local disconnectSubmerged = UnderwaterState.onSubmergedChanged(refresh)
refresh()

script.Destroying:Once(function()
	stateConnection:Disconnect()
	moodConnection:Disconnect()
	disconnectSubmerged()
	if stepConnection then
		stepConnection:Disconnect()
		stepConnection = nil
	end
end)
