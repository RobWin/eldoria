--[[
	Eldoria - Studio-only bow test kit, wiring only (docs/RANGED-ANIMATION.md section 9, slice 3b).
	The rules are in BowTestKit. The guard below must stay ahead of every side effect: a live server
	stops here. Grants go through the one canonical grant bridge; nothing is equipped here (the bow
	lies in the grid until the player wears it). REMOVE this script before issue #12 enables save writes.
]]
local RunService = game:GetService("RunService")
local Eldoria = game:GetService("ReplicatedStorage"):WaitForChild("Eldoria")
local BowTestKit = require(Eldoria:WaitForChild("BowTestKit"))
if not BowTestKit.shouldGrant(RunService:IsStudio()) then
	return
end
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local role = PlaceConfig.role(game.PlaceId, game.GameId)
if not BowTestKit.grantsInRole(role) then
	return
end
-- The sandbox never loads the transit. Only joinNonce is used: the Transit instance has other owners.
local TransitWorld = if PlaceConfig.boot(game.PlaceId, game.GameId).transit
	then require(script.Parent.TransitWorld)
	else nil

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))
-- Hub: the kit waits for the test restore and is skipped when a restored inventory holds it already (ADR 0028).
local StudioTestSave = require(script.Parent.StudioTestSave)
local testSaveActive = StudioTestSave.isActive(RunService:IsStudio(), role)

local grantBridge = ServerStorage:WaitForChild("EldoriaGrantItem", 30)
if not grantBridge then
	warn("[Eldoria] EldoriaGrantItem missing: no bow test kit")
	return
end

local granter = BowTestKit.newGranter({
	drive = function(player, apply)
		return LoadReadiness.drive(function(handler)
			local connection = player:GetAttributeChangedSignal(LoadReadiness.ATTRIBUTE):Connect(handler)
			local restoreConnection = if testSaveActive
				then player:GetAttributeChangedSignal(StudioTestSave.ATTRIBUTE):Connect(handler)
				else nil
			return function()
				connection:Disconnect()
				if restoreConnection then
					restoreConnection:Disconnect()
				end
			end
		end, function()
			return player:GetAttribute(LoadReadiness.ATTRIBUTE)
		end, function(state)
			-- The once-per-player flag is the granter's own session entry.
			return StudioTestSave.joinGrantAction(
				testSaveActive,
				player:GetAttribute(StudioTestSave.ATTRIBUTE),
				LoadReadiness.starterKitAction(state, false)
			)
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

-- The join data belongs to the join itself, so it is read once here and not awaited. If GetJoinData
-- raises, joinNonce is nil and the player counts as a fresh join.
local function onPlayerAdded(player)
	local joinNonce = if TransitWorld then TransitWorld.joinNonce(player) else nil
	if BowTestKit.grantsFor(role, joinNonce) then
		granter.watch(player)
	end
end

Players.PlayerRemoving:Connect(granter.release)
Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end
