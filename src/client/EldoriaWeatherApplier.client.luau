--[[
	Eldoria – Weather and zone mood applier (client composition root)
	Starts WeatherApplier, the writer of Atmosphere, Clouds and Brightness values on this client (apart from the
	temporary sample mood of EldoriaFirstSuccess near the hand-built start area, which restores them).
	The server publishes only the weather state (ReplicatedStorage.Eldoria.WeatherState attributes).
	In the combined place "four" the mood follows the local position: zone weights, the sky and a colour grade
	come from the realm regions (RealmRegions, ZoneMoodDefs, SkyDefs). Every other place behaves as before.
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DefinitionRegistry = require(Eldoria:WaitForChild("DefinitionRegistry"))
local WeatherDefs = require(Eldoria:WaitForChild("WeatherDefs"))
local ZoneMoodDefs = require(Eldoria:WaitForChild("ZoneMoodDefs"))
local MoodBlend = require(Eldoria:WaitForChild("MoodBlend"))
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local RealmRegions = require(Eldoria:WaitForChild("RealmRegions"))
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

-- Region-following mood: only in the combined place "four".
local isFour = PlaceConfig.role(game.PlaceId, game.GameId) == "realm"
	and PlaceConfig.realmOf(game.PlaceId) == "four"
local REGION_TICK = 0.1 -- seconds; the region state is computed once per tick and shared by every reader
local regionCache: { at: number, weights: any, dominant: string }? = nil

local function localPosition(): (number, number)
	local player = Players.LocalPlayer
	local character = if player ~= nil then player.Character else nil
	local root = if character ~= nil then character:FindFirstChild("HumanoidRootPart") else nil
	if root ~= nil and root:IsA("BasePart") then
		return root.Position.X, root.Position.Z
	end
	local camera = workspace.CurrentCamera
	if camera ~= nil then
		return camera.CFrame.Position.X, camera.CFrame.Position.Z
	end
	return 0, 0
end

local function regionState(): { at: number, weights: any, dominant: string }
	local now = os.clock()
	local cached = regionCache
	if cached ~= nil and now - cached.at < REGION_TICK then
		return cached
	end
	local x, z = localPosition()
	local fresh = {
		at = now,
		weights = RealmRegions.weights(x, z),
		dominant = RealmRegions.dominant(x, z, if cached ~= nil then cached.dominant else nil),
	}
	regionCache = fresh
	return fresh
end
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
	-- Only the combined place "four" has regions; everywhere else every client is in the neutral mood.
	zoneWeights = function()
		if isFour then
			return ZoneMoodDefs.moodWeights(regionState().weights)
		end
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
				local serverSky = if stateInstance ~= nil
					then stateInstance:GetAttribute(SkyDefs.ATTR)
					else nil
				if Players.LocalPlayer:GetAttribute("EldoriaSampleMood") == true then
					return "Morning" -- the sample mood of EldoriaFirstSuccess (start area)
				end
				if isFour then
					return SkyDefs.skyFor(skies, regionState().dominant, serverSky)
				end
				return serverSky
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

-- Region colour grade (combined place "four" only): its own ColorCorrectionEffect, nothing created elsewhere.
local gradeApplier = nil
if isFour then
	local ok, result = pcall(function()
		local RegionGrade = require(script.Parent:WaitForChild("RegionGrade"))
		return RegionGrade.start({
			MoodBlend = MoodBlend,
			zones = zones,
			defaultId = ZoneMoodDefs.DEFAULT_ID,
			gradeOf = ZoneMoodDefs.gradeOf,
			weights = function()
				return ZoneMoodDefs.moodWeights(regionState().weights)
			end,
			isSubmerged = UnderwaterState.isSubmerged,
			create = function()
				local effect = Instance.new("ColorCorrectionEffect")
				effect.Name = "EldoriaRegionGrade"
				effect.Parent = Lighting
				return {
					apply = function(grade)
						effect.TintColor = Color3.new(grade.tintR, grade.tintG, grade.tintB)
						effect.Saturation = grade.saturation
						effect.Contrast = grade.contrast
					end,
					setEnabled = function(enabled)
						effect.Enabled = enabled
					end,
					destroy = function()
						effect:Destroy()
					end,
				}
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
		gradeApplier = result
	else
		warn("[Eldoria] Region grade not started", result)
	end
end

script.Destroying:Once(function()
	if gradeApplier ~= nil then
		gradeApplier:stop()
	end
end)
