--[[
	Eldoria – Item Pickups
	Collectible supplies scattered across the map: walk into one to
	collect it. Each pickup respawns after a delay so the world stays
	stocked for every adventurer.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

-- Hard-coded Greenvale coordinates: none in the hub and the realms.
if not require(ReplicatedStorage.Eldoria.PlaceConfig).boot(game.PlaceId, game.GameId).pickups then
	return
end
local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local WorldGrantRules = require(ReplicatedStorage.Eldoria.WorldGrantRules)
local Remotes = ReplicatedStorage.Eldoria.Remotes

local folder = Instance.new("Folder")
folder.Name = "Pickups"
folder.Parent = workspace

-- ========================= PICKUP DEFINITIONS =========================
-- {Item = itemId, X = ..., Z = ...}: Y is found by raycasting down to the ground.
local PICKUP_DEFS = {
	-- Around HomeBase meadows
	{ Item = "Wood", X = -35, Z = 60 },
	{ Item = "Wood", X = 10, Z = 90 },
	{ Item = "Stone", X = 40, Z = -30 },
	{ Item = "Stone", X = -60, Z = 0 },
	{ Item = "Herb", X = -5, Z = 80 },
	-- Greenvale fields toward the wolf meadows
	{ Item = "Wood", X = 60, Z = 130 },
	{ Item = "Wood", X = 150, Z = 200 },
	{ Item = "Herb", X = 120, Z = 150 },
	{ Item = "Stone", X = 90, Z = 60 },
	{ Item = "Stone", X = 250, Z = -100 },
	-- Route to the Old Watchtower
	{ Item = "Herb", X = 200, Z = 250 },
	{ Item = "IronOre", X = 260, Z = -200 },
	{ Item = "IronOre", X = 300, Z = -230 },
	-- Moon Temple glades
	{ Item = "Moonpetal", X = -130, Z = -730 },
	{ Item = "Moonpetal", X = -170, Z = -760 },
	{ Item = "Glowcap", X = -100, Z = -700 },
	{ Item = "Glowcap", X = 150, Z = -680 },
}

local RESPAWN_SECONDS = 60

-- ========================= HELPERS =========================

local function findGroundY(x, z)
	local origin = Vector3.new(x, 200, z)
	local result = workspace:Raycast(origin, Vector3.new(0, -400, 0))
	if result then
		return result.Position.Y
	end
	return 6 -- HomeBase plateau fallback
end

local function makePickupPart(def)
	local data = ItemData.Get(def.Item)
	if not data then
		return nil
	end

	local part = Instance.new("Part")
	part.Name = "Pickup_" .. def.Item
	part.Size = Vector3.new(1.4, 1.4, 1.4)
	part.Color = data.Color
	part.Material = Enum.Material.SmoothPlastic
	part.Shape = Enum.PartType.Ball
	part.Anchored = true
	part.CanCollide = false
	part.CastShadow = false

	local y = findGroundY(def.X, def.Z)
	def.GroundY = y
	part.Position = Vector3.new(def.X, y + 1.2, def.Z)

	local label = Instance.new("BillboardGui")
	label.Name = "Label"
	label.Size = UDim2.fromOffset(120, 30)
	label.StudsOffset = Vector3.new(0, 1.4, 0)
	label.AlwaysOnTop = true
	label.MaxDistance = 60
	label.Parent = part
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = data.Name
	text.TextColor3 = Color3.fromRGB(240, 235, 220)
	text.Font = Enum.Font.GothamBold
	text.TextSize = 14
	text.TextStrokeTransparency = 0.4
	text.Parent = label

	return part
end

-- ========================= COLLECTION =========================

-- G2b-2b-2: the world grant bridge (BindableFunction created by EldoriaServer). Until it is found a
-- touch does nothing (fail closed: the part stays in the world).
local grantBridge = nil
task.spawn(function()
	grantBridge = ServerStorage:WaitForChild("EldoriaGrantItem", 30)
	if not grantBridge then
		warn("[Eldoria] EldoriaGrantItem missing: world pickups stay disabled")
	end
end)

local retryAt = {} -- [player] = { [part] = os.clock() time of the next allowed try after a refusal }
Players.PlayerRemoving:Connect(function(player)
	retryAt[player] = nil
end)

local function wirePickup(part, def)
	local label = part:FindFirstChild("Label")
	part.Touched:Connect(function(other)
		if part:GetAttribute("Taken") or not grantBridge then
			return
		end

		local character = other.Parent
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			return
		end
		local player = Players:GetPlayerFromCharacter(character)
		if not player then
			return
		end
		if not WorldGrantRules.canTry(retryAt, player, part, os.clock()) then
			return
		end

		-- All or nothing: the item leaves the world only when the inventory accepted it.
		part:SetAttribute("Taken", true)
		local ok, code =
			WorldGrantRules.normalize(pcall(grantBridge.Invoke, grantBridge, player, def.Item, 1))
		if not ok then
			-- Refused ("full", ...): the part stays; this player may retry after the window.
			part:SetAttribute("Taken", nil)
			WorldGrantRules.markRefused(retryAt, player, part, os.clock(), WorldGrantRules.RETRY_SECONDS)
			if code ~= "full" then
				warn("[Eldoria] pickup " .. def.Item .. " refused: " .. tostring(code))
			end
			return
		end
		WorldGrantRules.clearRetry(retryAt, player, part)
		part.Transparency = 1
		if label then
			label.Enabled = false
		end
		Remotes.Notify:FireClient(player, "+1 " .. ItemData.Get(def.Item).Name, "green")

		task.delay(RESPAWN_SECONDS, function()
			if part.Parent then
				part:SetAttribute("Taken", nil)
				part.Transparency = 0
				if label then
					label.Enabled = true
				end
			end
		end)
	end)
end

-- ========================= SPAWNING & ANIMATION =========================

for _, def in ipairs(PICKUP_DEFS) do
	local part = makePickupPart(def)
	if part then
		part:SetAttribute("ItemId", def.Item)
		part.Parent = folder
		wirePickup(part, def)
	end
end

-- Gentle bob-and-spin so pickups catch the eye
local RunService = game:GetService("RunService")
RunService.Heartbeat:Connect(function()
	local t = os.clock()
	for _, part in ipairs(folder:GetChildren()) do
		if not part:GetAttribute("Taken") then
			local y = part:GetAttribute("BaseY") or part.Position.Y
			part:SetAttribute("BaseY", y)
			part.CFrame = CFrame.new(
				part.Position.X,
				y + math.sin(t * 2 + part.Position.X) * 0.25,
				part.Position.Z
			) * CFrame.Angles(0, t * 1.5, 0)
		end
	end
end)
