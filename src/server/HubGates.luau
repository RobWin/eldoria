--!strict
-- Hub wiring of the realm gates: enables the prompt of every part tagged RealmGate and sends a player
-- who used it, solo, into an own realm server. The gates are authored in Studio; nothing is created.
-- A gate leads only to a place that PlaceConfig lists for its realm name.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlaceConfig = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("PlaceConfig"))
local TransitWorld = require(script.Parent.TransitWorld)
local TravelRules = require(script.Parent.TravelRules)

local GATE_TAG = "RealmGate"
local HOLD_SECONDS = 1
local RANGE_SLACK = 6 -- a step back while the prompt is held

local HubGates = {}

-- deps: isLoaded(player), notify(player, message, color) (message: string or Loc { key, args }). Items in the backpack beyond the starter kit and
-- the worn equipment are packed into the settlement chest at departure (SettlementSession.freeze).
function HubGates.start(deps: any)
	local transit = TransitWorld.get()
	-- Departure confirmation per player (bound to the gate, one-shot, expires, cleared on leave); no remote.
	local pending: { [Player]: any } = {}
	Players.PlayerRemoving:Connect(function(player)
		TravelRules.clearConfirm(pending, player)
	end)

	local function onTriggered(player: Player, gate: BasePart, prompt: ProximityPrompt)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local distance: number? = nil
		if root and root:IsA("BasePart") then
			local at = gate.CFrame:PointToObjectSpace(root.Position)
			distance = TravelRules.boxDistance(at.X, at.Y, at.Z, gate.Size.X, gate.Size.Y, gate.Size.Z)
		end
		local destination =
			PlaceConfig.gateDestination(gate:GetAttribute("Realm"), gate:GetAttribute("RealmPlaceId"))
		local code = TravelRules.departureRefusal({
			destination = destination,
			loaded = deps.isLoaded(player),
			alive = player.Parent == Players and humanoid ~= nil and humanoid.Health > 0,
			distance = distance,
			range = prompt.MaxActivationDistance + RANGE_SLACK,
			race = TransitWorld.raceOf(player),
		})
		if code ~= nil then
			TravelRules.clearConfirm(pending, player)
		end
		if code == nil then
			if TravelRules.confirmStep(pending, player, gate, os.clock()) == "ask" then
				deps.notify(player, TravelRules.CONFIRM_MESSAGE, "yellow")
				return
			end
			local accepted, reason = transit.depart(player, destination, { reserve = true })
			if accepted then
				return
			end
			code = reason
		end
		deps.notify(player, TravelRules.MESSAGES[code :: string] or TravelRules.FALLBACK_MESSAGE, "yellow")
	end

	local wired: { [Instance]: boolean } = {}
	local function wire(gate: Instance)
		if wired[gate] or not gate:IsA("BasePart") or not gate:IsDescendantOf(workspace) then
			return
		end
		local prompt = gate:FindFirstChildWhichIsA("ProximityPrompt", true)
		local realm = gate:GetAttribute("Realm")
		if prompt == nil or PlaceConfig.gateDestination(realm, gate:GetAttribute("RealmPlaceId")) == nil then
			warn("[Eldoria] realm gate without a prompt or a listed destination: " .. gate:GetFullName())
			return
		end
		wired[gate] = true
		prompt.ActionText = "Enter (solo)"
		prompt.ObjectText = PlaceConfig.gateLabel(realm, gate:GetAttribute("DisplayName"))
		prompt.HoldDuration = HOLD_SECONDS
		prompt.Triggered:Connect(function(player)
			onTriggered(player, gate, prompt)
		end)
		prompt.Enabled = true
	end

	CollectionService:GetInstanceAddedSignal(GATE_TAG):Connect(wire)
	for _, gate in ipairs(CollectionService:GetTagged(GATE_TAG)) do
		wire(gate)
	end
end

return HubGates
