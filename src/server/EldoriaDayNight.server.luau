--[[
	Eldoria – Day/Night Cycle & Dynamic Weather (server composition root)
	Runs WeatherService: advances Lighting.ClockTime (12-minute day) and rotates the weather state, publishing
	it as attributes on ReplicatedStorage.Eldoria.WeatherState. Atmosphere, Clouds and Brightness values are
	applied by each client (EldoriaWeatherApplier); this script only creates the Clouds instance.
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Terrain = workspace:WaitForChild("Terrain")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DefinitionRegistry = require(Eldoria:WaitForChild("DefinitionRegistry"))
local WeatherDefs = require(Eldoria:WaitForChild("WeatherDefs"))
local WeatherService = require(script.Parent:WaitForChild("WeatherService"))

local weather, problems = WeatherDefs.build(DefinitionRegistry)
if weather == nil then
	warn("[Eldoria] Weather content invalid, weather system not started", problems[1])
	return
end

-- Volumetric clouds in the sky (created here, values are applied on the client)
if not Terrain:FindFirstChildOfClass("Clouds") then
	local clouds = Instance.new("Clouds")
	clouds.Parent = Terrain
end

-- The one replicated state channel (attributes only)
local stateInstance = Eldoria:FindFirstChild(WeatherDefs.STATE_INSTANCE)
if not stateInstance then
	stateInstance = Instance.new("Folder")
	stateInstance.Name = WeatherDefs.STATE_INSTANCE
	stateInstance.Parent = Eldoria
end

-- Per-server seed, logged so a weather sequence can be reproduced
local seed = (os.time() * 31 + math.floor(os.clock() * 1000)) % 2147483646 + 1
local random = Random.new(seed)

-- Rotating sky: invalid or failing sky content only skips the sky, never the weather.
local skyDeps = nil
do
	local ok, result = pcall(function()
		local SkyDefs = require(Eldoria:WaitForChild("SkyDefs"))
		local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
		local set, skyProblems = SkyDefs.build(DefinitionRegistry)
		if set == nil then
			warn("[Eldoria] Sky content invalid, rotating sky disabled", skyProblems[1])
			return nil
		end
		-- A separate Random: the weather sequence for a seed must not change.
		local skyRandom = Random.new(seed + 1)
		local role = PlaceConfig.role(game.PlaceId, game.GameId)
		return {
			defs = SkyDefs,
			set = set,
			poolKey = SkyDefs.poolKey(role, PlaceConfig.realmOf(game.PlaceId)),
			rng = function()
				return skyRandom:NextNumber()
			end,
		}
	end)
	if ok then
		skyDeps = result
	else
		warn("[Eldoria] Rotating sky disabled", result)
	end
end

local handle = WeatherService.start({
	sky = skyDeps,
	weather = weather,
	defs = WeatherDefs,
	lighting = Lighting,
	stateInstance = stateInstance,
	now = function()
		return workspace:GetServerTimeNow()
	end,
	rng = function()
		return random:NextNumber()
	end,
	schedule = function(seconds, fn)
		local thread = task.delay(seconds, fn)
		return function()
			pcall(task.cancel, thread)
		end
	end,
	log = print,
	seed = seed,
})

game:BindToClose(function()
	handle:stop()
end)

print("[Eldoria] Day/night cycle and weather system online.")
