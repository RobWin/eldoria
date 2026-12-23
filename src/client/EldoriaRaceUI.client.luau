--[[
	Eldoria – Race Selection Screen
	Choose Elf, Human, Dwarf, or Orc, in the hub or the sandbox and before a gate is used
	(LoadReadiness.raceSelector). Sandbox: shown once, while the player has no race. Hub: shown on every
	entry of the zone in front of a RealmGate, with a button to keep a known race. Never in a realm.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlaceConfig = require(ReplicatedStorage.Eldoria.PlaceConfig)
local role = PlaceConfig.role(game.PlaceId, game.GameId)
if role == "realm" then
	return
end

local LoadReadiness = require(ReplicatedStorage.Eldoria.LoadReadiness)
local RaceData = require(ReplicatedStorage.Eldoria.RaceData)
local CreatureFactory = require(ReplicatedStorage.Eldoria.CreatureFactory)
local EquipmentVisualDefs = require(ReplicatedStorage.Eldoria.EquipmentVisualDefs)
local Remotes = ReplicatedStorage.Eldoria.Remotes

local player = Players.LocalPlayer
local hub = role == "hub"

local Loc = require(ReplicatedStorage.Eldoria.Loc)
local function t(key: string, args: any?): string
	return Loc.format(key, args, player.LocaleId) or key
end
local function raceText(raceId: string, field: string, fallback: string): string
	return Loc.format("race." .. raceId .. "." .. field, nil, player.LocaleId) or fallback
end

local BG = Color3.fromRGB(25, 22, 18)
local PANEL = Color3.fromRGB(40, 35, 28)
local ACCENT = Color3.fromRGB(200, 170, 90)
local TEXT = Color3.fromRGB(235, 228, 215)
local TEXT_DIM = Color3.fromRGB(160, 150, 135)

-- Procedural clothing parts of CreatureFactory: hidden in the game until armor is equipped.
local PREVIEW_CLOTHING = {
	Cloak = true,
	Circlet = true,
	Pauldron = true,
	Belt = true,
	ShoulderGuard = true,
	FurPauldron = true,
	IronPauldron = true,
}

-- ViewportFrames run no physics, so accessories are positioned manually.
-- The server publishes one folder per race set (attribute Race) and stamps each
-- piece with RemoveParts, the procedural part names it replaces.
local function dressPreview(rig, raceId)
	local previewRoot = ReplicatedStorage:WaitForChild("EldoriaPreview", 5)
	if not previewRoot then
		return
	end
	local outfit
	local deadline = os.clock() + 5
	repeat
		for _, folder in previewRoot:GetChildren() do
			if folder:GetAttribute("Race") == raceId then
				outfit = folder
				break
			end
		end
		if not outfit then
			task.wait(0.1)
		end
	until outfit or os.clock() >= deadline
	if not outfit then
		return
	end
	local remove = {}
	local placedAny = false
	for _, template in outfit:GetChildren() do
		local placed = pcall(function()
			local handle = template:FindFirstChild("Handle")
			local handleAttachment = handle and handle:FindFirstChildOfClass("Attachment")
			if not handle or not handle:IsA("BasePart") or not handleAttachment then
				error("no handle")
			end
			-- Body attachment on body parts only (accessory handles share names).
			local bodyPart, bodyAttachment
			for _, part in rig:GetChildren() do
				local candidate = part:IsA("BasePart") and part:FindFirstChild(handleAttachment.Name)
				if candidate and candidate:IsA("Attachment") then
					bodyPart, bodyAttachment = part, candidate
					break
				end
			end
			if not bodyPart then
				error("no body attachment")
			end
			local clone = template:Clone()
			local cloneHandle = clone.Handle
			local target = bodyPart.CFrame
				* bodyAttachment.CFrame
				* cloneHandle:FindFirstChildOfClass("Attachment").CFrame:Inverse()
			local delta = target * cloneHandle.CFrame:Inverse()
			for _, descendant in clone:GetDescendants() do
				if descendant:IsA("BasePart") then
					descendant.CFrame = delta * descendant.CFrame
					descendant.Anchored = true
				end
			end
			cloneHandle.CFrame = target
			-- As in the game (EquipmentVisuals): only race features and underclothes show with nothing equipped.
			if
				not EquipmentVisualDefs.isRaceFeature(template.Name)
				and not EquipmentVisualDefs.isUnderclothes(template.Name)
			then
				for _, descendant in clone:GetDescendants() do
					if descendant:IsA("BasePart") then
						descendant.Transparency = 1
					end
				end
			end
			clone.Parent = rig
		end)
		placedAny = placedAny or placed
		local names = template:GetAttribute("RemoveParts")
		if placed and type(names) == "string" then
			for name in string.gmatch(names, "[^,]+") do
				if
					EquipmentVisualDefs.isRaceFeature(template.Name)
					or not EquipmentVisualDefs.isRaceFeature(name)
				then
					remove[name] = true
				end
			end
		end
	end
	-- Strip only what placed pieces replace (BaseParts only; accessories may share names).
	for _, child in rig:GetChildren() do
		if child:IsA("BasePart") and remove[child.Name] then
			child:Destroy()
		elseif child:IsA("BasePart") and PREVIEW_CLOTHING[child.Name] then
			child.Transparency = 1
		end
	end
	return placedAny
end

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaRaceSelect"
gui.ResetOnSpawn = false
gui.DisplayOrder = 10
gui.Parent = player:WaitForChild("PlayerGui")

local overlay = Instance.new("Frame")
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundColor3 = BG
overlay.BackgroundTransparency = if hub then 0.6 else 0.25 -- the hub player sees the way out
overlay.Visible = false
overlay.Parent = gui
CollectionService:AddTag(overlay, "EldoriaCursorPanel") -- frees the cursor (EldoriaMovement)

-- All content lives in one fixed-size container that a UIScale (never above 1) shrinks to small screens;
-- the tagged overlay itself stays unscaled and full-screen.
local CONTENT_W, CONTENT_H = 1290, 610
local content = Instance.new("Frame")
content.Name = "Content"
content.AnchorPoint = Vector2.new(0.5, 0.5)
content.Position = UDim2.fromScale(0.5, 0.5)
content.Size = UDim2.fromOffset(CONTENT_W, CONTENT_H)
content.BackgroundTransparency = 1
content.Parent = overlay
local contentScale = Instance.new("UIScale")
contentScale.Parent = content

local title = Instance.new("TextLabel")
title.AnchorPoint = Vector2.new(0.5, 0)
title.Position = UDim2.fromScale(0.5, 0)
title.Size = UDim2.fromOffset(600, 50)
title.BackgroundTransparency = 1
title.Text = t("race.title")
title.TextColor3 = ACCENT
title.Font = Enum.Font.GothamBold
title.TextSize = 36
title.Parent = content

local subtitle = Instance.new("TextLabel")
subtitle.AnchorPoint = Vector2.new(0.5, 0)
subtitle.Position = UDim2.new(0.5, 0, 0, 52)
subtitle.Size = UDim2.fromOffset(600, 24)
subtitle.BackgroundTransparency = 1
subtitle.Text = t("race.subtitle")
subtitle.TextColor3 = TEXT_DIM
subtitle.Font = Enum.Font.Gotham
subtitle.TextSize = 16
subtitle.Parent = content

local chosen = false -- sandbox: the one choice was made
local dismissed = false -- hub: closed until the player leaves the zone
local atGate = false
local cards = {} -- [raceId] = { stroke, label }

local raceColors = {
	Elf = Color3.fromRGB(120, 200, 140),
	Human = Color3.fromRGB(110, 140, 190),
	Dwarf = Color3.fromRGB(140, 105, 70),
	Orc = Color3.fromRGB(110, 140, 85),
}

local order = { "Elf", "Human", "Dwarf", "Orc" }
local buttonWidth = 290
local cardHeight = 460
local cardTop = 84
local spacing = 30

for i, raceId in ipairs(order) do
	local race = RaceData.Get(raceId)
	local card = Instance.new("TextButton")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	-- center the cards around the middle of the screen using pixel offsets
	local offset = (i - (#order + 1) / 2) * (buttonWidth + spacing)
	card.Position = UDim2.new(0.5, offset, 0, cardTop + cardHeight / 2)
	card.Size = UDim2.fromOffset(buttonWidth, cardHeight)
	card.BackgroundColor3 = PANEL
	card.Text = ""
	card.AutoButtonColor = true
	card.Parent = content
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = card
	local stroke = Instance.new("UIStroke")
	stroke.Color = raceColors[raceId]
	stroke.Thickness = 2
	stroke.Transparency = 0.4
	stroke.Parent = card

	-- Live 3D preview of the dressed race rig
	local preview = Instance.new("ViewportFrame")
	preview.Name = "Preview"
	preview.AnchorPoint = Vector2.new(0.5, 0)
	preview.Position = UDim2.new(0.5, 0, 0, 10)
	preview.Size = UDim2.fromOffset(266, 340)
	preview.BackgroundColor3 = Color3.fromRGB(30, 27, 22)
	preview.BackgroundTransparency = 0.2
	preview.Parent = card
	local previewCorner = Instance.new("UICorner")
	previewCorner.CornerRadius = UDim.new(0, 10)
	previewCorner.Parent = preview
	local previewStroke = Instance.new("UIStroke")
	previewStroke.Color = raceColors[raceId]
	previewStroke.Thickness = 2
	previewStroke.Transparency = 0.5
	previewStroke.Parent = preview

	local cam = Instance.new("Camera")
	cam.FieldOfView = 40
	cam.Parent = preview
	-- Explicit lighting: the default viewport light leaves the models flat and dark.
	preview.Ambient = Color3.fromRGB(150, 145, 138)
	preview.LightColor = Color3.fromRGB(255, 244, 224)
	preview.LightDirection = Vector3.new(-0.5, -0.6, 1) -- shines from the camera side onto the front
	preview.CurrentCamera = cam

	local placeholder = Instance.new("TextLabel")
	placeholder.Name = "Placeholder"
	placeholder.Size = UDim2.fromScale(1, 1)
	placeholder.BackgroundTransparency = 1
	placeholder.Text = t("race.preview_loading")
	placeholder.TextColor3 = TEXT_DIM
	placeholder.Font = Enum.Font.Gotham
	placeholder.TextSize = 14
	placeholder.Parent = preview

	task.spawn(function()
		local dressed = false
		local ok, rig = pcall(function()
			local desc = Instance.new("HumanoidDescription")
			local r = Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
			CreatureFactory.ApplyRaceAppearance(r, raceId)
			local dressOk, placed = pcall(dressPreview, r, raceId)
			dressed = dressOk and placed == true
			return r
		end)
		if not preview.Parent then
			return
		end
		if ok and rig and dressed then
			rig:PivotTo(CFrame.new(0, 0, 0))
			local bounds, size = rig:GetBoundingBox()
			local center = bounds.Position
			-- Fill the frame: the model height (feet to head, 8% margin) or its width, whichever is tighter.
			local aspect = preview.Size.X.Offset / preview.Size.Y.Offset
			local distance = math.max(size.Y * 1.08, size.X * 1.12 / aspect)
					/ (2 * math.tan(math.rad(cam.FieldOfView / 2)))
				+ size.Z / 2
			cam.CFrame =
				CFrame.lookAt(center + Vector3.new(distance * 0.18, distance * 0.05, -distance), center)
			rig.Parent = preview
			placeholder:Destroy()
		else
			-- One task per card, so this warns once per race. The card stays selectable.
			placeholder.Text = t("race.preview_unavailable")
			warn("[RaceUI] preview unavailable for " .. raceId .. (if ok then "" else ": " .. tostring(rig)))
		end
	end)

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Position = UDim2.fromOffset(10, 356)
	nameLabel.Size = UDim2.new(1, -20, 0, 26)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Text = raceText(raceId, "name", race.Name)
	nameLabel.TextColor3 = TEXT
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextSize = 20
	nameLabel.Parent = card

	local descLabel = Instance.new("TextLabel")
	descLabel.Position = UDim2.fromOffset(12, 384)
	descLabel.Size = UDim2.new(1, -24, 0, 40)
	descLabel.BackgroundTransparency = 1
	descLabel.Text = raceText(raceId, "description", race.Description)
	descLabel.TextColor3 = TEXT_DIM
	descLabel.Font = Enum.Font.Gotham
	descLabel.TextSize = 13
	descLabel.TextWrapped = true
	descLabel.Parent = card

	local pickLabel = Instance.new("TextLabel")
	pickLabel.AnchorPoint = Vector2.new(0.5, 1)
	pickLabel.Position = UDim2.new(0.5, 0, 1, -10)
	pickLabel.Size = UDim2.new(1, -20, 0, 20)
	pickLabel.BackgroundTransparency = 1
	pickLabel.Text = t("race.choose")
	pickLabel.TextColor3 = ACCENT
	pickLabel.Font = Enum.Font.GothamBold
	pickLabel.TextSize = 13
	pickLabel.Parent = card

	cards[raceId] = { stroke = stroke, label = pickLabel }

	card.MouseButton1Click:Connect(function()
		if hub then
			if not dismissed then
				dismissed = true
				overlay.Visible = false
				Remotes.SelectRace:FireServer(raceId)
			end
			return
		end
		if chosen then
			return
		end
		chosen = true
		Remotes.SelectRace:FireServer(raceId)
		for _i2 = 1, 8 do
			overlay.BackgroundTransparency += 0.1
			task.wait(0.03)
		end
		gui:Destroy()
	end)
end

local keep = Instance.new("TextButton")
keep.AnchorPoint = Vector2.new(0.5, 0)
keep.Position = UDim2.new(0.5, 0, 0, cardTop + cardHeight + 16)
keep.Size = UDim2.fromOffset(260, 40)
keep.BackgroundColor3 = PANEL
keep.TextColor3 = ACCENT
keep.Font = Enum.Font.GothamBold
keep.TextSize = 16
keep.Visible = false
keep.Parent = content
local keepCorner = Instance.new("UICorner")
keepCorner.CornerRadius = UDim.new(0, 10)
keepCorner.Parent = keep
keep.MouseButton1Click:Connect(function()
	dismissed = true -- nothing to send: the server already has this race
	overlay.Visible = false
end)

local function markCurrent()
	local current = player:GetAttribute(LoadReadiness.RACE_ATTRIBUTE)
	for raceId, card in cards do
		local isCurrent = raceId == current
		card.label.Text = if isCurrent then t("race.current") else t("race.choose")
		card.stroke.Thickness = if isCurrent then 5 else 2
		card.stroke.Transparency = if isCurrent then 0 else 0.4
	end
	keep.Visible = hub and current ~= nil
	if current ~= nil then
		keep.Text = t("race.keep", { name = raceText(current, "name", RaceData.Get(current).Name) })
	end
end

-- The server may report the load state, the race and a pending arrival in any order and at any time.
local connections = {}

local function refresh()
	if chosen then
		return -- the fade-out of the click closes the screen
	end
	local action = LoadReadiness.raceSelector(
		role,
		player:GetAttribute(LoadReadiness.ATTRIBUTE),
		player:GetAttribute("HasSavedRace"),
		player:GetAttribute(LoadReadiness.ARRIVAL_PENDING_ATTRIBUTE),
		atGate,
		player:GetAttribute(LoadReadiness.CHEST_PANEL_ATTRIBUTE)
	)
	markCurrent()
	overlay.Visible = action == "show" and not dismissed
	if action == "never" then
		gui:Destroy()
	end
end

local function fitContent()
	local camera = workspace.CurrentCamera
	local view = if camera then camera.ViewportSize else Vector2.new(1920, 1080)
	contentScale.Scale = math.clamp(math.min(view.X * 0.98 / CONTENT_W, view.Y * 0.96 / CONTENT_H), 0.3, 1)
end
local viewportConnection: RBXScriptConnection? = nil
local function watchViewport()
	if viewportConnection then
		viewportConnection:Disconnect()
		viewportConnection = nil
	end
	local camera = workspace.CurrentCamera
	if camera then
		viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(fitContent)
	end
	fitContent()
end
watchViewport()
local cameraConnection = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchViewport)

gui.Destroying:Connect(function()
	cameraConnection:Disconnect()
	if viewportConnection then
		viewportConnection:Disconnect()
	end
	for _, connection in connections do
		connection:Disconnect()
	end
end)
for _, name in { LoadReadiness.ATTRIBUTE, "HasSavedRace", LoadReadiness.ARRIVAL_PENDING_ATTRIBUTE } do
	table.insert(connections, player:GetAttributeChangedSignal(name):Connect(refresh))
end
table.insert(connections, player:GetAttributeChangedSignal(LoadReadiness.RACE_ATTRIBUTE):Connect(refresh))
table.insert(
	connections,
	player:GetAttributeChangedSignal(LoadReadiness.CHEST_PANEL_ATTRIBUTE):Connect(refresh)
)
refresh()

if not hub then
	return
end

-- The ring shows the zone of the nearest gate (client only).
local ring = Instance.new("CylinderHandleAdornment")
ring.Name = "EldoriaRaceZone"
ring.Adornee = workspace.Terrain
ring.Height = 0.3
ring.Color3 = ACCENT
ring.Transparency = 0.6
ring.Visible = false
ring.Parent = workspace.Terrain

-- The gate whose box the player is closest to, and whether that is inside the zone.
local function nearestGate()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then
		return nil, false
	end
	local nearest, inside, best = nil, false, math.huge
	for _, gate in CollectionService:GetTagged("RealmGate") do
		if gate:IsA("BasePart") and gate:IsDescendantOf(workspace) then
			local at = gate.CFrame:PointToObjectSpace(root.Position)
			local size = gate.Size
			if LoadReadiness.atGate(at.X, at.Y, at.Z, size.X, size.Y, size.Z) then
				inside = true
			end
			local distance = (gate.Position - root.Position).Magnitude
			if distance < best then
				nearest, best = gate, distance
			end
		end
	end
	return nearest, inside
end

while gui.Parent ~= nil do
	local gate, inside = nearestGate()
	ring.Visible = gate ~= nil
	if gate then
		local radius = LoadReadiness.RACE_ZONE_STUDS + math.max(gate.Size.X, gate.Size.Z) / 2
		ring.Radius = radius
		ring.InnerRadius = radius - 1.5
		-- The adornment cylinder lies along Z; turn it flat at the foot of the gate.
		ring.CFrame = CFrame.new(gate.Position - Vector3.new(0, gate.Size.Y / 2 - 0.3, 0))
			* CFrame.Angles(math.rad(90), 0, 0)
	end
	atGate = inside
	dismissed = LoadReadiness.zoneDismissed(dismissed, atGate)
	refresh()
	task.wait(0.25)
end
