--[[
	Studio smoke test, server half (docs/TEST-STRATEGY.md, "Studio smoke test"). Not part of the game: only
	scripts/build-smoke-project.luau maps it. It does what the client cannot do itself (grant items, set the
	health, read the server state and the server log) through one RemoteFunction; SmokeClient runs the steps.
]]
local RunService = game:GetService("RunService")
if not RunService:IsStudio() or game.PlaceId ~= 0 or game.GameId ~= 0 then
	warn("[SMOKE] refused: only in Studio and in a place that was never published")
	return
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage:WaitForChild("EldoriaSmokeConfig"))
local errors = Config.collectErrors()
local finished = false

local function bridge(name)
	return assert(ServerStorage:FindFirstChild(name), "ServerStorage." .. name .. " is missing")
end

local function livingHumanoid(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	assert(humanoid and humanoid.Health > 0, "the player has no living character")
	return humanoid
end

local operations = {}

function operations.state(player)
	local Port = require(ServerScriptService.EldoriaSurvivorCorePort)
	local humanoid = livingHumanoid(player)
	local tool = player.Character:FindFirstChildOfClass("Tool")
	return {
		race = player.Character:GetAttribute("RaceId"),
		health = humanoid.Health,
		maxHealth = humanoid.MaxHealth,
		held = tool and tool:GetAttribute("ItemId"),
		items = bridge("EldoriaGetInventory"):Invoke(player) or {},
		grid = Port.gridSnapshot(player), -- nil until the inventory exists
	}
end

function operations.grant(player, itemId, count)
	local ok, code = bridge("EldoriaGrantItem"):Invoke(player, itemId, count)
	assert(ok == true, "grant of " .. tostring(itemId) .. " refused: " .. tostring(code))
	return true
end

function operations.setHealth(player, health)
	livingHumanoid(player).Health = health
	return true
end

function operations.damage(player, amount)
	local humanoid = livingHumanoid(player)
	humanoid.Health -= amount
	return humanoid.Health
end

function operations.errors()
	return errors
end

function operations.finish()
	finished = true
	return true
end

-- Answers (true, result) or (false, reason). The handler is set before the remote can be found.
local remote = Instance.new("RemoteFunction")
remote.Name = Config.REMOTE_NAME
remote.OnServerInvoke = function(player, name, ...)
	local operation = operations[name]
	if not operation then
		return false, "unknown operation " .. tostring(name)
	end
	return pcall(operation, player, ...)
end
remote.Parent = ReplicatedStorage

task.delay(Config.RUN_DEADLINE, function()
	if not finished then
		warn("[SMOKE] FAIL client run: not finished after " .. Config.RUN_DEADLINE .. " s")
		warn("[SMOKE] SUMMARY pass=0 fail=1 expected=" .. Config.EXPECTED_CHECKS)
	end
end)
