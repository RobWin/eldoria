--[[
	Eldoria – Race Selection System
	Applies race stats and appearance when a player selects a race.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local RaceData = require(ReplicatedStorage.Eldoria.RaceData)
local CreatureFactory = require(ReplicatedStorage.Eldoria.CreatureFactory)
local Remotes = ReplicatedStorage.Eldoria.Remotes
local VisualAssets = require(ServerStorage.EldoriaAssets.AssetLibrary)

local selectedRaces = {} -- [player] = raceId

local function applyRace(character, raceId)
	local race = RaceData.Get(raceId)
	if not race then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.MaxHealth = race.MaxHealth
		humanoid.Health = race.MaxHealth
		humanoid.WalkSpeed = 16 * race.WalkSpeedMult
	end

	-- Store bonuses for combat/harvest systems to read
	character:SetAttribute("RaceId", raceId)
	character:SetAttribute("DamageMult", race.DamageMult)
	character:SetAttribute("HarvestBonus", race.HarvestBonus)

	-- Appearance: stylized modular race outfit from the CreatureFactory
	-- (matches the Art Direction doc; visuals stay separate from stats)
	local description = VisualAssets.GetBody(raceId)
	local approved = false
	if description and humanoid and humanoid.RigType == Enum.HumanoidRigType.R15 then
		local ok, err = pcall(humanoid.ApplyDescriptionResetAsync, humanoid, description)
		approved = ok
		if not ok then
			warn("[Eldoria] Could not apply " .. raceId .. " body: " .. tostring(err))
		end
	end
	if not approved then
		CreatureFactory.ApplyRaceAppearance(character, raceId)
	end
	character:SetAttribute("EldoriaVisualStatus", approved and "Approved" or "Prototype")

	-- Floating race title above the head
	local head = character:FindFirstChild("Head")
	if head then
		local old = head:FindFirstChild("RaceTitle")
		if old then
			old:Destroy()
		end
		local billboard = Instance.new("BillboardGui")
		billboard.Name = "RaceTitle"
		billboard.Size = UDim2.fromOffset(140, 24)
		billboard.StudsOffset = Vector3.new(0, 2.6, 0)
		billboard.AlwaysOnTop = true
		billboard.Parent = head
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Text = race.Name
		label.TextColor3 = Color3.fromRGB(230, 220, 190)
		label.Font = Enum.Font.GothamBold
		label.TextSize = 14
		label.TextStrokeTransparency = 0.4
		label.Parent = billboard
	end
end

local function onCharacterAdded(player, character)
	local raceId = selectedRaces[player]
	if raceId then
		applyRace(character, raceId)
	end
end

Remotes.SelectRace.OnServerEvent:Connect(function(player, raceId)
	if not RaceData.Get(raceId) then
		return
	end
	if selectedRaces[player] then
		Remotes.Notify:FireClient(player, "You have already chosen your path this session.", "yellow")
		return
	end
	selectedRaces[player] = raceId
	local raceChanged = ServerStorage:FindFirstChild("EldoriaRaceChanged")
	if raceChanged then
		raceChanged:Fire(player, raceId)
	end
	if player.Character then
		applyRace(player.Character, raceId)
	end
	local race = RaceData.Get(raceId)
	Remotes.Notify:FireClient(player, "You are now a " .. race.Name .. "!", "green")
end)

Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function(char)
		onCharacterAdded(player, char)
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	selectedRaces[player] = nil
end)

-- ========================= PERSISTENCE BRIDGES =========================
-- Used by EldoriaPersistence to load and save the chosen race.

local getRaceFunc = Instance.new("BindableFunction")
getRaceFunc.Name = "EldoriaGetRace"
getRaceFunc.Parent = ServerStorage

local setRaceEvent = Instance.new("BindableEvent")
setRaceEvent.Name = "EldoriaSetRace"
setRaceEvent.Parent = ServerStorage

local raceChangedEvent = Instance.new("BindableEvent")
raceChangedEvent.Name = "EldoriaRaceChanged"
raceChangedEvent.Parent = ServerStorage

getRaceFunc.OnInvoke = function(player)
	return selectedRaces[player]
end

setRaceEvent.Event:Connect(function(player, raceId)
	if typeof(player) == "Instance" and player:IsA("Player") and RaceData.Get(raceId) then
		selectedRaces[player] = raceId
		raceChangedEvent:Fire(player, raceId)
		if player.Character then
			applyRace(player.Character, raceId)
		end
	end
end)
