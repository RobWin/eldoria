--[[
	Eldoria navigation - server part (mode owner, nothing else).
	Publishes the navigation mode of the raid as the player attribute "EldoriaNavMode" ("normal" |
	"hardcore"). The single mode owner is GameMode.CURRENT (ADR 0020). In Studio only, the Workspace
	attribute "EldoriaNavModeOverride" may override it for navigation testing; it does not change
	survival or loss. The client only reads the attribute and never chooses the mode. No remote exists
	yet: waypoints are client presentation state (a future party ping must be validated with
	NavigationMath.validateWaypoint plus a rate limit).
	Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local GameMode = require(Eldoria:WaitForChild("GameMode"))
local NavigationRules = require(Eldoria:WaitForChild("NavigationRules"))

local function publish(player: Player)
	local override = workspace:GetAttribute("EldoriaNavModeOverride")
	local mode = NavigationRules.resolveServerMode(GameMode.CURRENT, override, RunService:IsStudio())
	player:SetAttribute("EldoriaNavMode", mode)
end

Players.PlayerAdded:Connect(publish)
for _, player in ipairs(Players:GetPlayers()) do
	publish(player)
end
