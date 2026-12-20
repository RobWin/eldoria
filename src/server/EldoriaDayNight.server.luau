--[[
	Eldoria – Day/Night Cycle & Dynamic Weather
	Runs a 12-minute day/night cycle and rotates between weather states
	(clear, cloudy, rain, storm, fog) with smooth transitions.
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Terrain = workspace:WaitForChild("Terrain")

-- Remote so clients can run local weather effects (rain particles)
local remotes = ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("Remotes")
local weatherRemote = remotes:FindFirstChild("WeatherChanged")
if not weatherRemote then
	weatherRemote = Instance.new("RemoteEvent")
	weatherRemote.Name = "WeatherChanged"
	weatherRemote.Parent = remotes
end

-- Volumetric clouds in the sky
local clouds = Terrain:FindFirstChildOfClass("Clouds")
if not clouds then
	clouds = Instance.new("Clouds")
	clouds.Cover = 0.4
	clouds.Density = 0.7
	clouds.Parent = Terrain
end

local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")

local DAY_LENGTH = 720 -- seconds for a full 24-hour cycle

local weatherStates = {
	{
		Id = "Clear",
		Weight = 40,
		Density = 0.35,
		Haze = 1.5,
		Glare = 0.2,
		Cover = 0.35,
		CloudDensity = 0.6,
		Brightness = 2.5,
	},
	{
		Id = "Cloudy",
		Weight = 25,
		Density = 0.45,
		Haze = 2.5,
		Glare = 0,
		Cover = 0.75,
		CloudDensity = 0.8,
		Brightness = 2.0,
	},
	{
		Id = "Rain",
		Weight = 20,
		Density = 0.50,
		Haze = 3.5,
		Glare = 0,
		Cover = 0.90,
		CloudDensity = 1.0,
		Brightness = 1.6,
	},
	{
		Id = "Storm",
		Weight = 10,
		Density = 0.62,
		Haze = 4.5,
		Glare = 0,
		Cover = 1.00,
		CloudDensity = 1.0,
		Brightness = 1.2,
	},
	{
		Id = "Fog",
		Weight = 5,
		Density = 0.72,
		Haze = 9.0,
		Glare = 0,
		Cover = 0.60,
		CloudDensity = 0.7,
		Brightness = 2.2,
	},
}

local currentWeather = weatherStates[1]

local function pickWeather(exclude)
	local total = 0
	for _, state in ipairs(weatherStates) do
		if state ~= exclude then
			total += state.Weight
		end
	end
	local roll = math.random() * total
	for _, state in ipairs(weatherStates) do
		if state ~= exclude then
			roll -= state.Weight
			if roll <= 0 then
				return state
			end
		end
	end
	return weatherStates[1]
end

local function applyWeather(state)
	currentWeather = state
	local duration = 10

	if atmosphere then
		TweenService:Create(atmosphere, TweenInfo.new(duration), {
			Density = state.Density,
			Haze = state.Haze,
			Glare = state.Glare,
		}):Play()
	end
	TweenService:Create(clouds, TweenInfo.new(duration), {
		Cover = state.Cover,
		Density = state.CloudDensity,
	}):Play()

	weatherRemote:FireAllClients(state.Id)
	print("[Eldoria] Weather changing to " .. state.Id)
end

-- Day/night loop: advance time and scale brightness with the sun
Lighting.ClockTime = Lighting.ClockTime == 0 and 8 or Lighting.ClockTime

task.spawn(function()
	while true do
		Lighting.ClockTime = (Lighting.ClockTime + 24 / DAY_LENGTH) % 24

		-- 0 at night, 1 at noon
		local t = Lighting.ClockTime
		local dayFactor = math.clamp(math.sin((t - 6) / 12 * math.pi), 0, 1)
		Lighting.Brightness = currentWeather.Brightness * (0.35 + 0.65 * dayFactor)

		task.wait(1)
	end
end)

-- Weather rotation loop
task.spawn(function()
	applyWeather(weatherStates[1])
	while true do
		task.wait(math.random(150, 300))
		applyWeather(pickWeather(currentWeather))
	end
end)

print("[Eldoria] Day/night cycle and weather system online.")
