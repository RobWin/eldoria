--!strict
--[[
	The switch of the mini tutorial (issue #443), server side. The player attribute EldoriaTutorial is true on join and
	changes only here; the client asks through one RemoteEvent with one boolean. Not saved: every join starts with it on.
	A request with any other payload, one that changes nothing or one within TUTORIAL_INTERVAL of the last accepted one is
	ignored. What the attribute does: FirstSuccessConfig.tutorialFactors (damage, in the port) and the client's hints.

	start(deps) -> stop
	deps: players (the Players service), parent (Instance of the remote), now() -> seconds
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local CooldownGate = require(Eldoria:WaitForChild("CooldownGate"))
local FirstSuccessConfig = require(Eldoria:WaitForChild("FirstSuccessConfig"))

local TutorialSetting = {}

function TutorialSetting.start(deps: any): () -> ()
	local attribute = FirstSuccessConfig.TUTORIAL_ATTRIBUTE
	local gate = CooldownGate.new(FirstSuccessConfig.TUTORIAL_INTERVAL)
	local connections: { RBXScriptConnection } = {}

	local function onPlayerAdded(player: any)
		if player:GetAttribute(attribute) == nil then
			player:SetAttribute(attribute, true)
		end
	end

	local remote = Instance.new("RemoteEvent")
	remote.Name = FirstSuccessConfig.TUTORIAL_REMOTE
	table.insert(
		connections,
		remote.OnServerEvent:Connect(function(player: any, wanted: any)
			if type(wanted) ~= "boolean" or player.Parent ~= deps.players then
				return
			end
			if player:GetAttribute(attribute) == wanted then
				return
			end
			if CooldownGate.tryAcquire(gate, player, deps.now()) then
				player:SetAttribute(attribute, wanted)
			end
		end)
	)
	table.insert(connections, deps.players.PlayerAdded:Connect(onPlayerAdded))
	table.insert(
		connections,
		deps.players.PlayerRemoving:Connect(function(player: any)
			CooldownGate.forget(gate, player)
		end)
	)
	for _, player in ipairs(deps.players:GetPlayers()) do
		onPlayerAdded(player)
	end
	remote.Parent = deps.parent -- last: no request can arrive unhandled

	return function()
		for _, connection in ipairs(connections) do
			connection:Disconnect()
		end
		table.clear(connections)
		remote:Destroy()
	end
end

return TutorialSetting
