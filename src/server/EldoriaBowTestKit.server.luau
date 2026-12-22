--[[
	Eldoria - Studio-only bow test kit, wiring only (docs/RANGED-ANIMATION.md section 9, slice 3b).
	The rules are in BowTestKit. The guard below must stay ahead of every side effect: a live server
	stops here. Grants go through the one canonical grant bridge; nothing is equipped here (the hotbar
	pins new tools itself). REMOVE this script before issue #12 enables save writes.
]]
local RunService = game:GetService("RunService")
local Eldoria = game:GetService("ReplicatedStorage"):WaitForChild("Eldoria")
local BowTestKit = require(Eldoria:WaitForChild("BowTestKit"))
if not BowTestKit.shouldGrant(RunService:IsStudio()) then
	return
end
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
if not BowTestKit.grantsInRole(PlaceConfig.role(game.PlaceId, game.GameId)) then
	return
end

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))

local grantBridge = ServerStorage:WaitForChild("EldoriaGrantItem", 30)
if not grantBridge then
	warn("[Eldoria] EldoriaGrantItem missing: no bow test kit")
	return
end

local granter = BowTestKit.newGranter({
	drive = function(player, apply)
		return LoadReadiness.drive(function(handler)
			local connection = player:GetAttributeChangedSignal(LoadReadiness.ATTRIBUTE):Connect(handler)
			return function()
				connection:Disconnect()
			end
		end, function()
			return player:GetAttribute(LoadReadiness.ATTRIBUTE)
		end, function(state)
			-- The once-per-player flag is the granter's own session entry.
			return LoadReadiness.starterKitAction(state, false)
		end, apply)
	end,
	grant = function(player, itemId, count)
		local callOk, ok, code = pcall(grantBridge.Invoke, grantBridge, player, itemId, count)
		if not callOk then
			-- Not "unavailable": the item may already be in the ledger, so a retry could duplicate it.
			return false, "error: " .. tostring(ok)
		end
		return ok == true, code
	end,
	delay = task.delay,
	cancel = task.cancel,
	warn = function(message)
		warn("[Eldoria] " .. message)
	end,
})

Players.PlayerRemoving:Connect(granter.release)
Players.PlayerAdded:Connect(granter.watch)
for _, player in ipairs(Players:GetPlayers()) do
	granter.watch(player)
end
