--[[
	Eldoria – SurvivorCore Layer 3b harvest feedback listener (client presentation only).
	SurvivorCore Harvesting fires HarvestResult to the harvesting player after every accepted or
	blocked hit. Eldoria already shows "+N item" through its own Notify remote, so this listener
	only connects (no unhandled remote event) and draws nothing. Runtime behaviour is UNVERIFIED.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Created by the server (vendor systems/Harvesting.luau start); absent if the server port failed.
local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local resultRemote = remotes and remotes:WaitForChild("HarvestResult", 30)
if not resultRemote then
	warn("[Eldoria] SurvivorCore HarvestResult remote not found.")
	return
end

resultRemote.OnClientEvent:Connect(function(_payload) end)
