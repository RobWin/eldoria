--[[
	Eldoria – Weather and zone mood applier (client composition root)
	Starts WeatherApplier, the only writer of Atmosphere, Clouds and Brightness values on this client.
	The server publishes only the weather state (ReplicatedStorage.Eldoria.WeatherState attributes).
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DefinitionRegistry = require(Eldoria:WaitForChild("DefinitionRegistry"))
local WeatherDefs = require(Eldoria:WaitForChild("WeatherDefs"))
local ZoneMoodDefs = require(Eldoria:WaitForChild("ZoneMoodDefs"))
local MoodBlend = require(Eldoria:WaitForChild("MoodBlend"))
local WeatherApplier = require(script.Parent:WaitForChild("WeatherApplier"))
local UnderwaterState = require(script.Parent:WaitForChild("UnderwaterState"))

local weather, weatherProblems = WeatherDefs.build(DefinitionRegistry)
local zones, zoneProblems = ZoneMoodDefs.build(DefinitionRegistry)
if weather == nil or zones == nil then
	warn("[Eldoria] Weather content invalid, applier not started", weatherProblems[1], zoneProblems[1])
	return
end

local stateInstance = Eldoria:WaitForChild(WeatherDefs.STATE_INSTANCE, 30)
if stateInstance == nil then
	warn("[Eldoria] No server weather state; rendering the default weather")
end

local ATTR = WeatherDefs.ATTR
local terrain = workspace:WaitForChild("Terrain")

local applier = WeatherApplier.start({
	MoodBlend = MoodBlend,
	defs = WeatherDefs,
	weather = weather,
	zones = zones,
	readState = function()
		if stateInstance == nil then
			return {}
		end
		return {
			state = stateInstance:GetAttribute(ATTR.state),
			prev = stateInstance:GetAttribute(ATTR.prev),
			seq = stateInstance:GetAttribute(ATTR.seq),
			start = stateInstance:GetAttribute(ATTR.start),
			duration = stateInstance:GetAttribute(ATTR.duration),
		}
	end,
	now = function()
		return workspace:GetServerTimeNow()
	end,
	clockTime = function()
		return Lighting.ClockTime
	end,
	-- Zone regions are not defined yet (later landscape phase): every client is in the neutral mood.
	zoneWeights = function()
		return { default = 1 }
	end,
	find = function(class)
		if class == "Atmosphere" then
			return Lighting:FindFirstChildOfClass("Atmosphere")
		elseif class == "Clouds" then
			return terrain:FindFirstChildOfClass("Clouds")
		end
		return Lighting
	end,
	-- Fog overlay of the optional underwater FX (nil while dry or while the FX switch is off).
	overlay = UnderwaterState.overlay,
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

-- While the underwater blend changes, apply every step instead of waiting for the next 10 Hz tick.
local disconnectOverlay = UnderwaterState.onChanged(function()
	applier:update()
end)

script.Destroying:Once(function()
	disconnectOverlay()
	applier:stop()
end)

-- Rotating sky: the only writer of the Skybox properties. Invalid sky content only skips the sky.
local skyApplier = nil
do
	local ok, result = pcall(function()
		local SkyDefs = require(Eldoria:WaitForChild("SkyDefs"))
		local SkyApplier = require(script.Parent:WaitForChild("SkyApplier"))
		local ContentProvider = game:GetService("ContentProvider")
		local skies, skyProblems = SkyDefs.build(DefinitionRegistry)
		if skies == nil then
			warn("[Eldoria] Sky content invalid, sky applier not started", skyProblems[1])
			return nil
		end
		return SkyApplier.start({
			defs = SkyDefs,
			skies = skies,
			readSkyId = function()
				if stateInstance == nil then
					return nil
				end
				return stateInstance:GetAttribute(SkyDefs.ATTR)
			end,
			find = function()
				return Lighting:FindFirstChildOfClass("Sky")
			end,
			create = function()
				local sky = Instance.new("Sky")
				sky.Parent = Lighting
				return sky
			end,
			destroy = function(sky)
				sky:Destroy()
			end,
			preload = function(ids, done)
				task.spawn(function()
					local loaded, err = pcall(function()
						ContentProvider:PreloadAsync(ids)
					end)
					done(if loaded then nil else err)
				end)
			end,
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
	end)
	if ok then
		skyApplier = result
	else
		warn("[Eldoria] Sky applier not started", result)
	end
end

script.Destroying:Once(function()
	if skyApplier ~= nil then
		skyApplier:stop()
	end
end)
