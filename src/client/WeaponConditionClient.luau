--[[
	Receives the owner's weapon condition (rarity, durability and damage per itemId and per stack id, in the grid or
	worn) and keeps the newest one. The hotbar, the character sheet and the stats view read the worn piece with
	getStack(stackId), the inventory grid also reads get(itemId). All redraw on onChanged. It draws nothing itself. Requiring the module does nothing; EldoriaClient calls start().
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local REMOTE_NAME = "WeaponCondition"
local REMOTE_TIMEOUT = 60

local WeaponConditionClient = {}

local started = false
local state = nil
local listeners = {} -- { fn }; lives here because readers subscribe before the remote (and the state) exists

-- One failing listener must not stop the others or the remote handler.
local function notify()
	for _, listener in ipairs(table.clone(listeners)) do
		if table.find(listeners, listener) then
			local ok, err = pcall(listener.fn)
			if not ok then
				warn("[Eldoria] weapon condition listener failed: " .. tostring(err))
			end
		end
	end
end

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
			state.onChanged(notify) -- runs inside state.apply below, for accepted revisions only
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

-- Copies of the best-first entries { rarity, durability, maxDurability, broken, damage } of itemId; empty when unknown.
function WeaponConditionClient.get(itemId)
	return if state then state.get(itemId) else {}
end

-- (entry or nil, perStack): the own { rarity, durability, maxDurability, broken, damage } of a grid stack
-- or worn piece. perStack is
-- false before the first message and with a server that sends no stacks.
function WeaponConditionClient.getStack(stackId)
	if state then
		return state.getStack(stackId)
	end
	return nil, false
end

-- Calls fn after every accepted update; may be called before start(). Returns the disconnect function.
function WeaponConditionClient.onChanged(fn)
	local listener = { fn = fn }
	table.insert(listeners, listener)
	return function()
		local at = table.find(listeners, listener)
		if at then
			table.remove(listeners, at)
		end
	end
end

return WeaponConditionClient
