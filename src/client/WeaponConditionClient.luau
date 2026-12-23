--[[
	Receives the owner's weapon condition (rarity and durability per itemId) and keeps the newest one. No UI: issue #93
	reads it with get(itemId). Requiring the module does nothing; EldoriaClient calls start().
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local REMOTE_NAME = "WeaponCondition"
local REMOTE_TIMEOUT = 60

local WeaponConditionClient = {}

local started = false
local state = nil

-- Connects once; further calls do nothing. Never yields. After a missing remote it may be called again.
function WeaponConditionClient.start()
	if started then
		return
	end
	started = true
	task.spawn(function()
		local ok, err = pcall(function()
			local shared = ReplicatedStorage:WaitForChild("Eldoria", REMOTE_TIMEOUT)
			local Protocol = require(shared:WaitForChild("WeaponConditionProtocol", REMOTE_TIMEOUT))
			local State = require(shared:WaitForChild("WeaponConditionState", REMOTE_TIMEOUT))
			local remote = ReplicatedStorage:WaitForChild(REMOTE_NAME, REMOTE_TIMEOUT)
			assert(remote and remote:IsA("RemoteEvent"), "no " .. REMOTE_NAME .. " remote")
			state = State.new()
			remote.OnClientEvent:Connect(function(raw)
				local message, reason = Protocol.validate(raw)
				if message then
					state.apply(message)
				else
					warn("[Eldoria] weapon condition ignored: " .. tostring(reason))
				end
			end)
		end)
		if not ok then
			started = false
			warn("[Eldoria] weapon condition unavailable: " .. tostring(err))
		end
	end)
end

-- Copies of the best-first entries { rarity, durability, maxDurability, broken } of itemId; empty when unknown.
function WeaponConditionClient.get(itemId)
	return if state then state.get(itemId) else {}
end

return WeaponConditionClient
