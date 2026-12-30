--[[
	Eldoria – Race Selection Screen
	Choose Human, Elf, Dwarf, or Orc, in the hub or the sandbox and before a gate is used
	(LoadReadiness.raceSelector). Sandbox: shown once, while the player has no race. Hub: shown on every
	entry of the zone in front of a RealmGate, with a close button when a race is already known. Never in a realm.

	Layout: title and a 2 x 2 grid of head-and-shoulders cards on the left, one large full-body figure of the
	picked race standing in a castle hall on the right, "Continue" at the bottom right (portrait phones: figure on
	top, cards below). A card only PICKS; "Continue" confirms: RaceSelectLayout.confirm decides between sending
	SelectRace once, just closing (hub, race unchanged) or nothing. The pick is separate from the player's
	race and is only set when the screen opens (current race, else Human); the 0.25 s hub refresh never touches it.
	All rectangles come from the pure RaceSelectLayout and are recomputed whenever the screen size changes.

	Two ScreenGuis: "EldoriaRaceSelect" (safe-area insets, the controls) and a full-bleed backdrop (the hall in a
	ViewportFrame, see RaceSelectHall). Gamepad: the selection is set once when the screen opens (only when the last
	input was a gamepad); B closes the screen when a close button exists and is sunk so that the dodge does not fire.
	Rendering and input on touch and gamepad are UNVERIFIED in Studio.
]]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContentProvider = game:GetService("ContentProvider")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local PlaceConfig = require(ReplicatedStorage.Eldoria.PlaceConfig)
local role = PlaceConfig.role(game.PlaceId, game.GameId)
if role == "realm" then
	return
end

local LoadReadiness = require(ReplicatedStorage.Eldoria.LoadReadiness)
local RaceData = require(ReplicatedStorage.Eldoria.RaceData)
local CreatureFactory = require(ReplicatedStorage.Eldoria.CreatureFactory)
local EquipmentVisualDefs = require(ReplicatedStorage.Eldoria.EquipmentVisualDefs)
local RaceSelectLayout = require(ReplicatedStorage.Eldoria.RaceSelectLayout)
local UiTheme = require(ReplicatedStorage.Eldoria.UiTheme)
local NavigationIcons = require(ReplicatedStorage.Eldoria.NavigationIcons)
local PreviewFigures = require(ReplicatedStorage.Eldoria.PreviewFigures)
local Remotes = ReplicatedStorage.Eldoria.Remotes

-- The hall is decoration: without it the screen still works on a plain dark backdrop.
local hallOk, Hall = pcall(function()
	return require(script.Parent:WaitForChild("RaceSelectHall", 10))
end)
if not hallOk then
	warn("[RaceUI] hall unavailable: " .. tostring(Hall))
	Hall = nil
end

local player = Players.LocalPlayer
local hub = role == "hub"

local Loc = require(ReplicatedStorage.Eldoria.Loc)
local function t(key: string, args: any?): string
	return Loc.format(key, args, player.LocaleId) or key
end
local function raceText(raceId: string, field: string, fallback: string): string
	return Loc.format("race." .. raceId .. "." .. field, nil, player.LocaleId) or fallback
end

local function rgb(values: { number }): Color3
	return Color3.fromRGB(values[1], values[2], values[3])
end

local palette = UiTheme.palette
local GOLD = rgb(palette.accent)
local GOLD_BRIGHT = Color3.fromRGB(255, 208, 96)
local TEXT_DIM = rgb(palette.textDim)
local NAVY = Color3.fromRGB(22, 30, 66)
local NAVY_DEEP = Color3.fromRGB(10, 15, 36)
local NAVY_LIGHT = Color3.fromRGB(36, 48, 100)
local CREAM = Color3.fromRGB(255, 244, 214)
local GOLD_FRAME = Color3.fromRGB(206, 160, 76)
local GOLD_DARK = Color3.fromRGB(120, 76, 20)
local CAMERA_FOV = 40
local FIGURE_TURN = math.rad(18) -- of the large figure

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

---------------------------------------------------------------------------------------------------
-- Screen
---------------------------------------------------------------------------------------------------

local function lightViewport(view: ViewportFrame)
	-- Explicit lighting: the default viewport light leaves the models flat and dark.
	view.Ambient = Color3.fromRGB(150, 145, 138)
	view.LightColor = Color3.fromRGB(255, 244, 224)
	view.LightDirection = Vector3.new(-0.5, -0.6, 1) -- shines from the camera side onto the front
end

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function stroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.Parent = parent
	return s
end

-- Text that never overflows its box: scaled down, capped at the size the layout asks for.
local function fitText(label: TextLabel | TextButton, maxSize: number)
	label.TextScaled = true
	local constraint = label:FindFirstChildOfClass("UITextSizeConstraint")
	if not constraint then
		constraint = Instance.new("UITextSizeConstraint")
		constraint.Parent = label
	end
	constraint.MinTextSize = 10
	constraint.MaxTextSize = maxSize
end

local function place(object: GuiObject, r: RaceSelectLayout.Rect, origin: RaceSelectLayout.Rect?)
	local ox = if origin then origin.x else 0
	local oy = if origin then origin.y else 0
	object.Position = UDim2.fromOffset(r.x - ox, r.y - oy)
	object.Size = UDim2.fromOffset(r.w, r.h)
end

local playerGui = player:WaitForChild("PlayerGui")

-- Backdrop: the hall fills the whole screen, safe-area insets or not.
local backdrop = Instance.new("ScreenGui")
backdrop.Name = "EldoriaRaceSelectBackdrop"
backdrop.ResetOnSpawn = false
backdrop.DisplayOrder = 109
backdrop.ScreenInsets = Enum.ScreenInsets.None
backdrop.Enabled = false
backdrop.Parent = playerGui

local fade = Instance.new("CanvasGroup")
fade.Name = "Fade"
fade.Size = UDim2.fromScale(1, 1)
fade.BackgroundColor3 = NAVY_DEEP
fade.BorderSizePixel = 0
fade.Parent = backdrop

local hallView = Instance.new("ViewportFrame")
hallView.Name = "Hall"
hallView.Size = UDim2.fromScale(1, 1)
hallView.BackgroundColor3 = NAVY_DEEP
hallView.BorderSizePixel = 0
hallView.Ambient = Color3.fromRGB(196, 170, 146)
hallView.LightColor = Color3.fromRGB(255, 228, 184)
hallView.LightDirection = Vector3.new(-0.35, -0.7, 0.85)
hallView.Parent = fade
local hallCamera = Instance.new("Camera")
hallCamera.FieldOfView = CAMERA_FOV
hallCamera.Parent = hallView
hallView.CurrentCamera = hallCamera

-- Shades keep the title and the cards readable over the bright hall.
local function shade(name: string, size: UDim2, position: UDim2, anchor: Vector2, rotation: number)
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = size
	frame.Position = position
	frame.AnchorPoint = anchor
	frame.BackgroundColor3 = NAVY_DEEP
	frame.BorderSizePixel = 0
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = rotation
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(0.6, 0.65),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Parent = frame
	frame.Parent = fade
	return frame
end
local leftShade = shade("ShadeLeft", UDim2.fromScale(0.58, 1), UDim2.fromScale(0, 0), Vector2.new(0, 0), 0)
local bottomShade =
	shade("ShadeBottom", UDim2.fromScale(1, 0.62), UDim2.fromScale(0, 1), Vector2.new(0, 1), -90)
local topShade = shade("ShadeTop", UDim2.fromScale(1, 0.2), UDim2.fromScale(0, 0), Vector2.new(0, 0), 90)

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaRaceSelect"
gui.ResetOnSpawn = false
gui.DisplayOrder = 110
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
gui.Parent = playerGui

-- The overlay is transparent (the hall is the backdrop) but Active, so no click reaches the world behind it.
local overlay = Instance.new("Frame")
overlay.Name = "Overlay"
overlay.Size = UDim2.fromScale(1, 1)
overlay.BackgroundTransparency = 1
overlay.Active = true
overlay.Visible = false
overlay.Parent = gui
CollectionService:AddTag(overlay, "EldoriaCursorPanel") -- frees the cursor (EldoriaMovement)

-- One highlight for the gamepad selection (cards, Continue, close).
local selectionImage = Instance.new("Frame")
selectionImage.Name = "GamepadSelection"
selectionImage.BackgroundTransparency = 1
selectionImage.BorderSizePixel = 0
corner(selectionImage, 12)
stroke(selectionImage, Color3.fromRGB(255, 250, 225), 4, 0)

-- Soft dark backing behind the title, as wide as the card column.
local titleBacking = Instance.new("Frame")
titleBacking.Name = "TitleBacking"
titleBacking.BackgroundColor3 = NAVY_DEEP
titleBacking.BackgroundTransparency = 0.45
titleBacking.BorderSizePixel = 0
titleBacking.Parent = overlay
corner(titleBacking, 14)

local title = Instance.new("TextLabel")
title.Name = "Title"
title.BackgroundTransparency = 1
title.Text = t("race.title")
title.TextColor3 = CREAM
title.Font = Enum.Font.GothamBold
title.TextXAlignment = Enum.TextXAlignment.Center
title.TextStrokeColor3 = NAVY_DEEP
title.TextStrokeTransparency = 0.35
title.Parent = overlay

-- Ornate divider: two gold lines fading outwards, a diamond in the middle with a small one on either side.
local divider = Instance.new("Frame")
divider.Name = "Divider"
divider.BackgroundTransparency = 1
divider.Parent = overlay
for _, side in { -1, 1 } do
	local line = Instance.new("Frame")
	line.AnchorPoint = Vector2.new(0.5, 0.5)
	line.Position = UDim2.new(0.5 + side * 0.25, side * 14, 0.5, 0)
	line.Size = UDim2.new(0.5, -44, 0, 2)
	line.BackgroundColor3 = GOLD
	line.BorderSizePixel = 0
	line.Parent = divider
	local fadeOut = Instance.new("UIGradient")
	fadeOut.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, if side < 0 then 1 else 0),
		NumberSequenceKeypoint.new(1, if side < 0 then 0 else 1),
	})
	fadeOut.Parent = line
	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.new(0.5, side * 24, 0.5, 0)
	dot.Size = UDim2.fromOffset(5, 5)
	dot.Rotation = 45
	dot.BackgroundColor3 = GOLD
	dot.BorderSizePixel = 0
	dot.Parent = divider
end
local gem = Instance.new("Frame")
gem.AnchorPoint = Vector2.new(0.5, 0.5)
gem.Position = UDim2.fromScale(0.5, 0.5)
gem.Size = UDim2.fromOffset(11, 11)
gem.Rotation = 45
gem.BackgroundColor3 = NAVY_DEEP
gem.BorderSizePixel = 0
gem.Parent = divider
stroke(gem, GOLD_BRIGHT, 2, 0)
local gemCore = Instance.new("Frame")
gemCore.AnchorPoint = Vector2.new(0.5, 0.5)
gemCore.Position = UDim2.fromScale(0.5, 0.5)
gemCore.Size = UDim2.fromOffset(4, 4)
gemCore.Rotation = 45
gemCore.BackgroundColor3 = GOLD_BRIGHT
gemCore.BorderSizePixel = 0
gemCore.Parent = divider

local figurePlaceholder = Instance.new("TextLabel")
figurePlaceholder.Name = "FigurePlaceholder"
figurePlaceholder.BackgroundTransparency = 1
figurePlaceholder.TextColor3 = TEXT_DIM
figurePlaceholder.Font = Enum.Font.Gotham
figurePlaceholder.TextStrokeTransparency = 0.6
figurePlaceholder.Text = ""
figurePlaceholder.Visible = false
figurePlaceholder.Parent = overlay

-- Elements the gamepad can reach, by RaceSelectLayout id.
local buttons: { [string]: GuiButton } = {}

-- Small gold L-shaped ornaments (with a dot) in the four corners of a card.
local function addCornerOrnaments(card: Frame): { Frame }
	local pieces: { Frame } = {}
	local function add(
		anchorX: number,
		anchorY: number,
		cx: number,
		cy: number,
		dx: number,
		dy: number,
		w: number,
		h: number,
		turn: number?
	)
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(anchorX, anchorY)
		f.Position = UDim2.new(cx, dx, cy, dy)
		f.Size = UDim2.fromOffset(w, h)
		f.Rotation = turn or 0
		f.BackgroundColor3 = GOLD
		f.BorderSizePixel = 0
		f.ZIndex = 6
		f.Parent = card
		table.insert(pieces, f)
	end
	for _, cx in { 0, 1 } do
		for _, cy in { 0, 1 } do
			local dx = if cx == 0 then 5 else -5
			local dy = if cy == 0 then 5 else -5
			add(cx, cy, cx, cy, dx, dy, 12, 2)
			add(cx, cy, cx, cy, dx, dy, 2, 12)
			add(0.5, 0.5, cx, cy, dx, dy, 5, 5, 45)
		end
	end
	return pieces
end

-- A shield from two rectangles and a turned square: the body above, the point below. Parent is a square.
local function shieldShape(parent: Frame, grow: number, color: Color3, zIndex: number)
	local body = Instance.new("Frame")
	body.AnchorPoint = Vector2.new(0.5, 0)
	body.Position = UDim2.new(0.5, 0, 0, -grow)
	body.Size = UDim2.new(1, 2 * grow, 0.46, grow)
	body.BackgroundColor3 = color
	body.BorderSizePixel = 0
	body.ZIndex = zIndex
	body.Parent = parent
	corner(body, 4)
	local point = Instance.new("Frame")
	point.AnchorPoint = Vector2.new(0.5, 0.5)
	point.Position = UDim2.fromScale(0.5, 0.44)
	point.Size = UDim2.new(0.7071, 2 * grow, 0.7071, 2 * grow)
	point.Rotation = 45
	point.BackgroundColor3 = color
	point.BorderSizePixel = 0
	point.ZIndex = zIndex
	point.Parent = parent
end

local cards = {} -- [raceId] = { button, glow, stroke, ornaments, badge, portrait, nameLabel, placeholder, index }
for index, raceId in ipairs(RaceSelectLayout.ORDER) do
	local race = RaceData.Get(raceId)
	local card = Instance.new("TextButton")
	card.Name = "Card_" .. raceId
	card.Text = ""
	card.AutoButtonColor = false
	card.BackgroundColor3 = NAVY
	card.BorderSizePixel = 0
	card.Parent = overlay
	corner(card, 8)
	local cardStroke = stroke(card, GOLD_FRAME, 1.5, 0)
	local ornaments = addCornerOrnaments(card)

	-- Glow of the picked card: two soft gold rings around the card, the outer one wider and fainter.
	local glow = Instance.new("Frame")
	glow.Name = "Glow"
	glow.Size = UDim2.fromScale(1, 1)
	glow.BackgroundTransparency = 1
	glow.Visible = false
	glow.ZIndex = 0
	glow.Parent = card
	for _, ring in
		{
			{ grow = 4, radius = 12, thickness = 5, transparency = 0.45 },
			{ grow = 9, radius = 17, thickness = 9, transparency = 0.8 },
		}
	do
		local frame = Instance.new("Frame")
		frame.Position = UDim2.fromOffset(-ring.grow, -ring.grow)
		frame.Size = UDim2.new(1, 2 * ring.grow, 1, 2 * ring.grow)
		frame.BackgroundTransparency = 1
		frame.ZIndex = 0
		frame.Parent = glow
		corner(frame, ring.radius)
		stroke(frame, GOLD_BRIGHT, ring.thickness, ring.transparency)
	end

	-- Live 3D head-and-shoulders picture of the dressed race rig.
	local portrait = Instance.new("ViewportFrame")
	portrait.Name = "Portrait"
	portrait.BackgroundColor3 = NAVY_LIGHT
	portrait.BackgroundTransparency = 0.5
	portrait.BorderSizePixel = 0
	portrait.ZIndex = 1
	portrait.Parent = card
	corner(portrait, 6)
	lightViewport(portrait)
	local portraitCamera = Instance.new("Camera")
	portraitCamera.FieldOfView = CAMERA_FOV
	portraitCamera.Parent = portrait
	portrait.CurrentCamera = portraitCamera

	local placeholder = Instance.new("TextLabel")
	placeholder.Name = "Placeholder"
	placeholder.Size = UDim2.fromScale(1, 1)
	placeholder.BackgroundTransparency = 1
	placeholder.Text = t("race.preview_loading")
	placeholder.TextColor3 = TEXT_DIM
	placeholder.Font = Enum.Font.Gotham
	placeholder.TextSize = 14
	placeholder.TextWrapped = true
	placeholder.Parent = portrait

	-- Name plate: a dark strip with a gold hairline above the name.
	local plate = Instance.new("Frame")
	plate.Name = "Plate"
	plate.BackgroundColor3 = NAVY_DEEP
	plate.BackgroundTransparency = 0.05
	plate.BorderSizePixel = 0
	plate.ZIndex = 2
	plate.Parent = card
	corner(plate, 6)
	local plateLine = Instance.new("Frame")
	plateLine.Size = UDim2.new(1, -16, 0, 1)
	plateLine.BackgroundColor3 = GOLD_FRAME
	plateLine.BorderSizePixel = 0
	plateLine.ZIndex = 3
	plateLine.Parent = plate
	plateLine.Position = UDim2.fromOffset(8, 0)

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "Name"
	nameLabel.Position = UDim2.fromOffset(4, 2)
	nameLabel.Size = UDim2.new(1, -8, 1, -3)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Text = raceText(raceId, "short", race.Name)
	nameLabel.TextColor3 = CREAM
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.ZIndex = 3
	nameLabel.Parent = plate

	-- Check badge of the picked card: a gold shield with a check drawn from two bars (no font glyph, no image),
	-- overlapping the card's top right corner.
	local badge = Instance.new("Frame")
	badge.Name = "Badge"
	badge.BackgroundTransparency = 1
	badge.Visible = false
	badge.ZIndex = 8
	badge.Parent = card
	shieldShape(badge, 2, GOLD_DARK, 8)
	shieldShape(badge, 0, GOLD_BRIGHT, 9)
	for _, bar in
		{
			{ size = UDim2.fromScale(0.12, 0.26), center = UDim2.fromScale(0.36, 0.43), rotation = -45 },
			{ size = UDim2.fromScale(0.12, 0.5), center = UDim2.fromScale(0.58, 0.36), rotation = 45 },
		}
	do
		local part = Instance.new("Frame")
		part.AnchorPoint = Vector2.new(0.5, 0.5)
		part.Position = bar.center
		part.Size = bar.size
		part.Rotation = bar.rotation
		part.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		part.BorderSizePixel = 0
		part.ZIndex = 10
		part.Parent = badge
	end

	cards[raceId] = {
		button = card,
		glow = glow,
		stroke = cardStroke,
		ornaments = ornaments,
		badge = badge,
		portrait = portrait,
		portraitCamera = portraitCamera,
		plate = plate,
		nameLabel = nameLabel,
		placeholder = placeholder,
		index = index,
	}
	buttons[RaceSelectLayout.cardId(index)] = card
end

-- Continue: the TextButton is only the hit area (transparent, its own Text kept but invisible). The gold look is
-- a child background Frame and the visible label is a separate TextLabel on top, so the gold gradient can never
-- tint the text. Every layer has an explicit ZIndex (the ScreenGui may use Global ordering).
local continueButton = Instance.new("TextButton")
continueButton.Name = "ContinueButton"
continueButton.Text = t("race.continue")
continueButton.TextTransparency = 1
continueButton.Font = Enum.Font.GothamBold
continueButton.BackgroundTransparency = 1
continueButton.AutoButtonColor = false
continueButton.BorderSizePixel = 0
continueButton.ZIndex = 1
continueButton.Parent = overlay
local continueBackground = Instance.new("Frame")
continueBackground.Name = "ButtonBackground"
continueBackground.Size = UDim2.fromScale(1, 1)
continueBackground.BackgroundColor3 = Color3.fromRGB(235, 235, 235)
continueBackground.BorderSizePixel = 0
continueBackground.ZIndex = 1
continueBackground.Parent = continueButton
corner(continueBackground, 8)
stroke(continueBackground, Color3.fromRGB(150, 96, 22), 3, 0)
local continueGradient = Instance.new("UIGradient")
continueGradient.Color = ColorSequence.new(Color3.fromRGB(255, 218, 112), Color3.fromRGB(204, 132, 26))
continueGradient.Rotation = 90
continueGradient.Parent = continueBackground
-- Ornamented ends: a notch diamond sits on the middle of each end, and a fine light line runs inside the rim.
local continueInner = Instance.new("Frame")
continueInner.Name = "InnerLine"
continueInner.Position = UDim2.fromOffset(5, 5)
continueInner.Size = UDim2.new(1, -10, 1, -10)
continueInner.BackgroundTransparency = 1
continueInner.ZIndex = 2
continueInner.Parent = continueButton
corner(continueInner, 5)
stroke(continueInner, Color3.fromRGB(255, 236, 170), 1, 0.35)
for _, side in { 0, 1 } do
	local notch = Instance.new("Frame")
	notch.Name = "EndNotch"
	notch.AnchorPoint = Vector2.new(0.5, 0.5)
	notch.Position = UDim2.fromScale(side, 0.5)
	notch.Size = UDim2.fromOffset(12, 12)
	notch.Rotation = 45
	notch.BackgroundColor3 = GOLD_DARK
	notch.BorderSizePixel = 0
	notch.ZIndex = 3
	notch.Parent = continueButton
	local notchCore = Instance.new("Frame")
	notchCore.AnchorPoint = Vector2.new(0.5, 0.5)
	notchCore.Position = UDim2.fromScale(0.5, 0.5)
	notchCore.Size = UDim2.fromOffset(5, 5)
	notchCore.BackgroundColor3 = GOLD_BRIGHT
	notchCore.BorderSizePixel = 0
	notchCore.ZIndex = 4
	notchCore.Parent = notch
end
local continueLabel = Instance.new("TextLabel")
continueLabel.Name = "ContinueLabel"
continueLabel.AnchorPoint = Vector2.new(0.5, 0.5)
continueLabel.Position = UDim2.fromScale(0.5, 0.5)
continueLabel.Size = UDim2.new(1, -36, 1, -14)
continueLabel.BackgroundTransparency = 1
continueLabel.Text = t("race.continue")
continueLabel.Font = Enum.Font.GothamBold
continueLabel.TextColor3 = Color3.fromRGB(255, 244, 214)
continueLabel.TextStrokeColor3 = Color3.fromRGB(48, 24, 2)
continueLabel.TextStrokeTransparency = 0
continueLabel.ZIndex = 6
continueLabel.Active = false
continueLabel.Parent = continueButton
-- Hover and press feedback on the background (AutoButtonColor would not show on a transparent button).
local function continueShade(value: number)
	continueBackground.BackgroundColor3 = Color3.fromRGB(value, value, value)
end
continueButton.MouseEnter:Connect(function()
	continueShade(255)
end)
continueButton.MouseLeave:Connect(function()
	continueShade(235)
end)
continueButton.InputBegan:Connect(function(input: InputObject)
	if
		input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
	then
		continueShade(170)
	end
end)
continueButton.InputEnded:Connect(function(input: InputObject)
	if
		input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
	then
		continueShade(235)
	end
end)
buttons[RaceSelectLayout.CONTINUE_ID] = continueButton

local closeButton = Instance.new("TextButton")
closeButton.Name = "CloseButton"
closeButton.Text = "X"
closeButton.TextColor3 = GOLD_BRIGHT
closeButton.Font = Enum.Font.GothamBold
closeButton.BackgroundColor3 = NAVY
closeButton.BackgroundTransparency = 0.1
closeButton.AutoButtonColor = true
closeButton.BorderSizePixel = 0
closeButton.Visible = false
closeButton.Parent = overlay
corner(closeButton, 10)
stroke(closeButton, GOLD, 2, 0)
fitText(closeButton, 26)
buttons[RaceSelectLayout.CLOSE_ID] = closeButton

for _, button in buttons do
	button.SelectionImageObject = selectionImage
end

---------------------------------------------------------------------------------------------------
-- State. The pick is NOT the player's race: it is set when the screen opens and by a card, nowhere else.
---------------------------------------------------------------------------------------------------

local chosen = false -- sandbox: the one choice was made
local dismissed = false -- hub: closed until the player leaves the zone
local atGate = false
local shown = false
local confirming = false -- Continue was pressed for this opening
local isClosable = false
local pick = RaceSelectLayout.initialPick(nil)
local layout = RaceSelectLayout.compute(nil, nil, false)
local hallBuilt = false
local hallModel: Model? = nil
local navKey = ""
local actionBound = false
local fadeThread: thread? = nil

local templates: { [string]: Model } = {} -- dressed rigs, never parented: portraits and the figure are clones
local failed: { [string]: boolean } = {}
local figures: { [string]: { model: Model, height: number, width: number } } = {}
local figureShown: Model? = nil
local portraitModels: { [string]: Model } = {} -- the clone shown in each card's portrait
local modelApplied: { [string]: boolean } = {} -- the published figure replaced the rig; a later rig result must not overwrite it

local function currentRace(): any
	return player:GetAttribute(LoadReadiness.RACE_ATTRIBUTE)
end

-- The hall camera follows the figure region (screen coordinates of the full-bleed backdrop).
local function aimHall()
	if not Hall or not hallBuilt then
		return
	end
	local full = backdrop.AbsoluteSize
	local inner = gui.AbsoluteSize
	if full.X < 1 or full.Y < 1 then
		return
	end
	local offsetX = math.max(0, (full.X - inner.X) / 2)
	local offsetY = math.max(0, (full.Y - inner.Y) / 2)
	local region = {
		x = layout.figure.x + offsetX,
		y = layout.figure.y + offsetY,
		w = layout.figure.w,
		h = layout.figure.h,
	}
	local figure = figures[pick]
	Hall.aim(
		hallCamera,
		full,
		region,
		if figure then figure.height else 5.6,
		if figure then figure.width else nil
	)
end

-- The decoration of the hall (window, banner, shield, armour, rack, barrel, lanterns) follows the layout, so that
-- none of it hides behind a card, the title or Continue.
local function arrangeHall()
	if not Hall or not hallModel then
		return
	end
	local full = backdrop.AbsoluteSize
	local inner = gui.AbsoluteSize
	if full.X < 1 or full.Y < 1 then
		return
	end
	local offset = Vector2.new(math.max(0, (full.X - inner.X) / 2), math.max(0, (full.Y - inner.Y) / 2))
	local region = {
		x = layout.figure.x + offset.X,
		y = layout.figure.y + offset.Y,
		w = layout.figure.w,
		h = layout.figure.h,
	}
	Hall.arrange(hallModel, RaceSelectLayout.hallSlots(layout), full, region, offset)
end

local function relayoutHall()
	arrangeHall()
	aimHall()
end

local function showFigure()
	local previous = figureShown
	local figure = figures[pick]
	if not figure and templates[pick] then
		-- First time this race is picked: one more clone of the dressed rig, standing on the hall floor.
		local model = templates[pick]:Clone()
		model:PivotTo(CFrame.new(0, 0, 0))
		local bounds, size = model:GetBoundingBox()
		local center = bounds.Position
		model:PivotTo(CFrame.new(-center.X, size.Y / 2 - center.Y, -center.Z))
		-- A slight turn towards the right-hand side, so the figure is not flat on.
		model:PivotTo(
			CFrame.new(0, size.Y / 2, 0)
				* CFrame.Angles(0, -FIGURE_TURN, 0)
				* CFrame.new(0, -size.Y / 2, 0)
				* model:GetPivot()
		)
		figure = {
			model = model,
			height = size.Y,
			width = size.X * math.cos(FIGURE_TURN) + size.Z * math.sin(FIGURE_TURN), -- as turned
		}
		figures[pick] = figure
	end
	local model = if figure then figure.model else nil
	if previous and previous ~= model then
		previous.Parent = nil
	end
	if model then
		model.Parent = hallView
	end
	figureShown = model
	figurePlaceholder.Visible = model == nil
	figurePlaceholder.Text = if failed[pick] then t("race.preview_unavailable") else t("race.preview_loading")
	aimHall()
end

local function paintCards()
	for raceId, card in cards do
		local selected = raceId == pick
		card.glow.Visible = selected
		card.badge.Visible = selected
		card.stroke.Color = if selected then GOLD_BRIGHT else GOLD_FRAME
		card.stroke.Thickness = if selected then 3 else 1.5
		for _, ornament in card.ornaments do
			ornament.BackgroundColor3 = if selected then GOLD_BRIGHT else GOLD
		end
		card.button:SetAttribute("Selected", selected)
	end
end

local function setPick(raceId: string)
	if not RaceSelectLayout.isRace(raceId) then
		return
	end
	pick = raceId
	paintCards()
	showFigure()
end

local function applyLayout()
	local size = gui.AbsoluteSize
	layout = RaceSelectLayout.compute(size.X, size.Y, isClosable)
	local sizes = layout.textSizes

	place(titleBacking, layout.title)
	place(title, layout.title)
	fitText(title, sizes.title)
	place(divider, layout.divider)
	for _, card in cards do
		local c = layout.cards[card.index]
		place(card.button, c.rect)
		place(card.portrait, c.portrait, c.rect)
		place(card.plate, c.plate, c.rect)
		-- The frame (stroke and ornaments) stays visible around the picture and the plate.
		card.portrait.Position = UDim2.fromOffset(3, 3)
		card.portrait.Size = UDim2.fromOffset(c.portrait.w - 6, c.portrait.h - 3)
		card.plate.Position = UDim2.fromOffset(3, c.plate.y - c.rect.y)
		card.plate.Size = UDim2.fromOffset(c.plate.w - 6, c.plate.h - 3)
		place(card.badge, c.badge, c.rect)
		fitText(card.nameLabel, sizes.name)
		card.placeholder.TextSize = math.max(RaceSelectLayout.MIN_TEXT, math.floor(sizes.name * 0.7))
	end
	place(continueButton, layout.continueButton)
	fitText(continueLabel, sizes.button)
	if layout.closeButton then
		place(closeButton, layout.closeButton)
	end
	figurePlaceholder.Position = UDim2.fromOffset(layout.figure.x, layout.figure.y)
	figurePlaceholder.Size = UDim2.fromOffset(layout.figure.w, layout.figure.h)
	figurePlaceholder.TextSize = sizes.name
	local landscape = layout.mode == "landscape"
	leftShade.Visible = landscape
	bottomShade.Visible = not landscape
	topShade.Visible = true
	relayoutHall()
end

-- Explicit gamepad neighbours (rebuilt only when the arrangement or the close button changes).
local function applyNavigation()
	local key = layout.mode .. (if isClosable then "+close" else "")
	if key == navKey then
		return
	end
	navKey = key
	local nav = RaceSelectLayout.navigation(layout.mode, isClosable)
	for id, button in buttons do
		local n = nav[id]
		button.NextSelectionUp = if n and n.up then buttons[n.up] else nil
		button.NextSelectionDown = if n and n.down then buttons[n.down] else nil
		button.NextSelectionLeft = if n and n.left then buttons[n.left] else nil
		button.NextSelectionRight = if n and n.right then buttons[n.right] else nil
	end
end

---------------------------------------------------------------------------------------------------
-- Gamepad focus and the B button
---------------------------------------------------------------------------------------------------

local CLOSE_ACTION = "EldoriaRaceSelectClose"

local function focusForGamepad()
	-- Only a player who is using a gamepad gets a selection (a mouse or touch player never sees the cursor ring).
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
		GuiService.SelectedObject = cards[pick].button
	end
end

local function clearFocus()
	local selected = GuiService.SelectedObject
	if selected and selected:IsDescendantOf(gui) then
		GuiService.SelectedObject = nil
	end
end

local refresh -- forward declaration

local function closeScreen()
	if not isClosable then
		return
	end
	dismissed = true
	refresh()
end

local function onCloseAction(_name: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		closeScreen()
	end
	return Enum.ContextActionResult.Sink -- the dodge listens to ButtonB too; it must not see this press
end

-- Bound only while the screen is visible AND closable; changed only when that changes.
local function updateBinding()
	local wantBinding = shown and isClosable
	if wantBinding == actionBound then
		return
	end
	actionBound = wantBinding
	if wantBinding then
		ContextActionService:BindActionAtPriority(
			CLOSE_ACTION,
			onCloseAction,
			false,
			Enum.ContextActionPriority.High.Value,
			Enum.KeyCode.ButtonB
		)
	else
		ContextActionService:UnbindAction(CLOSE_ACTION)
	end
end

---------------------------------------------------------------------------------------------------
-- Visibility
---------------------------------------------------------------------------------------------------

-- Mitigation (cause unproven): on a cold first run an uploaded model could stay invisible in the ViewportFrames.
-- One client-local warm clone per published figure sits in workspace for a few seconds, and the viewport children are
-- re-parented at fixed times. Every refresh resolves its state at fire time; nothing is captured earlier.
local REFRESH_AT = { 2, 6, 15 } -- seconds after the start
local WARM_HEIGHT = 500
local refreshThreads: { [string]: thread } = {}
local warmClones: { [string]: Model } = {}

local function stopRefresh(raceId: string)
	local thread = refreshThreads[raceId]
	refreshThreads[raceId] = nil
	if thread then
		task.cancel(thread)
	end
	local warm = warmClones[raceId]
	warmClones[raceId] = nil
	if warm then
		warm:Destroy() -- a cancelled thread runs no cleanup
	end
end

local function stopAllRefreshes()
	for raceId in cards do
		stopRefresh(raceId)
	end
end

local function reparentInPlace(item: Instance)
	local parent = item.Parent
	if parent then
		item.Parent = nil
		item.Parent = parent
	end
end

local function startRefresh(raceId: string)
	stopRefresh(raceId)
	local template = templates[raceId]
	if not template or not gui.Parent then
		return
	end
	local warm = template:Clone()
	for _, part in warm:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.CastShadow = false
		end
	end
	warm:PivotTo(CFrame.new(cards[raceId].index * 12, WARM_HEIGHT, 0)) -- side by side
	warm.Parent = workspace
	warmClones[raceId] = warm
	refreshThreads[raceId] = task.spawn(function()
		local last = 0
		for _, at in REFRESH_AT do
			task.wait(at - last)
			last = at
			if shown and gui.Parent then
				local figure = figures[raceId]
				if figure and figureShown == figure.model then
					reparentInPlace(figure.model)
				end
				local portrait = portraitModels[raceId]
				local card = cards[raceId]
				if portrait and card and portrait.Parent == card.portrait then
					reparentInPlace(portrait)
				end
			end
		end
		refreshThreads[raceId] = nil
		local done = warmClones[raceId]
		warmClones[raceId] = nil
		if done then
			done:Destroy()
		end
	end)
end

local function setShown(visible: boolean, keepBackdrop: boolean?)
	if visible == shown then
		return
	end
	shown = visible
	if not visible then
		stopAllRefreshes()
	end
	if visible then
		confirming = false
		if Hall and not hallBuilt then
			hallBuilt = true
			local built, result = pcall(Hall.build, hallView)
			if built then
				hallModel = result
			else
				warn("[RaceUI] hall failed: " .. tostring(result))
			end
		end
		fade.GroupTransparency = 0
		overlay.Visible = true
		backdrop.Enabled = true
		-- The pick starts at the player's race (else Human) every time the screen opens.
		pick = RaceSelectLayout.initialPick(currentRace())
		applyLayout()
		applyNavigation()
		setPick(pick)
		focusForGamepad()
		for raceId in modelApplied do
			startRefresh(raceId)
		end
	else
		overlay.Visible = false
		backdrop.Enabled = keepBackdrop == true
		clearFocus()
	end
	updateBinding()
end

local function updateChrome()
	local closable = RaceSelectLayout.closable(role, currentRace())
	if closable == isClosable then
		return
	end
	isClosable = closable
	closeButton.Visible = closable
	applyLayout()
	applyNavigation()
	updateBinding()
end

-- The server may report the load state, the race and a pending arrival in any order and at any time.
local connections: { RBXScriptConnection } = {}

function refresh()
	if chosen then
		return -- the fade-out of the confirmation closes the screen
	end
	local action = LoadReadiness.raceSelector(
		role,
		player:GetAttribute(LoadReadiness.ATTRIBUTE),
		player:GetAttribute("HasSavedRace"),
		player:GetAttribute(LoadReadiness.ARRIVAL_PENDING_ATTRIBUTE),
		atGate,
		player:GetAttribute(LoadReadiness.CHEST_PANEL_ATTRIBUTE)
	)
	updateChrome()
	setShown(action == "show" and not dismissed)
	if action == "never" then
		gui:Destroy()
	end
end

local function onContinue()
	if confirming or not shown then
		return
	end
	local decision = RaceSelectLayout.confirm(role, currentRace(), pick)
	if decision == "nothing" then
		return
	end
	confirming = true
	if not hub then
		chosen = true
	end
	if decision == "send" then
		Remotes.SelectRace:FireServer(pick) -- the only send of this screen
	end
	if hub then
		dismissed = true -- a kept race sends nothing: the server already has it
		refresh()
		return
	end
	-- Sandbox: the one choice was sent above; fade the hall out and remove the screen.
	setShown(false, true)
	TweenService:Create(fade, TweenInfo.new(0.25), { GroupTransparency = 1 }):Play()
	fadeThread = task.delay(0.3, function()
		fadeThread = nil
		if gui.Parent then
			gui:Destroy()
		end
	end)
end

for raceId, card in cards do
	card.button.Activated:Connect(function()
		setPick(raceId)
	end)
end
continueButton.Activated:Connect(onContinue)
closeButton.Activated:Connect(closeScreen)

---------------------------------------------------------------------------------------------------
-- Previews: one dressed rig per race, built once; the portrait and the large figure are clones of it.
---------------------------------------------------------------------------------------------------

-- The 8 world corners of a part's (rotated) box.
local function corners(part: BasePart): { RaceSelectLayout.Point }
	local points = {}
	local half = part.Size / 2
	for _, x in { -1, 1 } do
		for _, y in { -1, 1 } do
			for _, z in { -1, 1 } do
				local p = part.CFrame:PointToWorldSpace(Vector3.new(x * half.X, y * half.Y, z * half.Z))
				table.insert(points, { x = p.X, y = p.Y, z = p.Z })
			end
		end
	end
	return points
end

-- Head and shoulders of a rig standing at the origin, framed from the head's own size so that every race fills its
-- card the same way, however tall the rig is (a short dwarf, a big orc), and with the whole head in the picture
-- (RaceSelectLayout.portraitFit). A published figure has an invisible Head of the size of its skull and its head
-- meshes; the generated rig has loose parts and accessories instead.
local function framePortrait(card, rig: Model)
	rig:PivotTo(CFrame.new(0, 0, 0))
	local head = rig:FindFirstChild("Head")
	local bounds, size = rig:GetBoundingBox()
	local skull: RaceSelectLayout.PortraitHead
	if head and head:IsA("BasePart") then
		local p = head.Position
		skull = { x = p.X, y = p.Y, z = p.Z, h = math.max(head.Size.Y, 0.2) }
	else
		local p = bounds.Position
		skull = { x = p.X, y = p.Y + size.Y * 0.4, z = p.Z, h = size.Y * 0.18 }
	end
	local boxes = {}
	for _, child in rig:GetChildren() do
		if child:IsA("BasePart") and RaceSelectLayout.isHeadMesh(child.Name) then
			table.insert(boxes, corners(child))
		end
	end
	if #boxes == 0 then
		for _, part in rig:GetDescendants() do
			if part:IsA("BasePart") and part.Transparency < 1 then
				local p, s = part.Position, part.Size
				if
					part == head
					or RaceSelectLayout.isHeadPiece(
						skull,
						{ x = p.X, y = p.Y, z = p.Z },
						math.max(s.X, s.Y, s.Z)
					)
				then
					table.insert(boxes, corners(part))
				end
			end
		end
	end
	local fit = RaceSelectLayout.portraitFit(
		skull,
		boxes,
		bounds.Position.Y + size.Y / 2,
		card.portraitCamera.FieldOfView,
		RaceSelectLayout.MIN_PORTRAIT_ASPECT
	)
	card.portraitCamera.CFrame = CFrame.lookAt(
		Vector3.new(fit.position.x, fit.position.y, fit.position.z),
		Vector3.new(fit.target.x, fit.target.y, fit.target.z)
	)
end

-- Toy face from small flat parts in front of the head (front is -Z). A MeshPart head maps a Decal
-- wrongly, so no Decal is used. Skipped when the head already has an authored face.
local function addToyFace(rig: Model)
	local head = rig:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) or head:FindFirstChildOfClass("Decal") then
		return
	end
	local hasBrows, hasMouthBlocker = false, false
	for _, child in rig:GetChildren() do
		local name = child.Name
		if name == "Brow" or name == "Brows" or name == "BrowRidge" then
			hasBrows = true
		elseif name == "Tusk" or name == "Tusks" or string.sub(name, 1, 5) == "Beard" then
			hasMouthBlocker = true
		end
	end
	local model = Instance.new("Model")
	model.Name = "PreviewFace"
	local size = head.Size
	local function piece(
		name: string,
		x: number,
		y: number,
		w: number,
		h: number,
		roll: number,
		round: boolean
	)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Material = Enum.Material.SmoothPlastic
		p.Color = Color3.new(0.04, 0.04, 0.04)
		p.CastShadow = false
		if round then
			p.Shape = Enum.PartType.Cylinder
			-- Cylinder axis is X: spin so the flat disc faces -Z.
			p.Size = Vector3.new(0.03, h * size.Y, w * size.X)
			p.CFrame = head.CFrame
				* CFrame.new(x * size.X, y * size.Y, -size.Z * 0.5 - 0.015)
				* CFrame.Angles(0, math.rad(90), 0)
		else
			p.Size = Vector3.new(w * size.X, h * size.Y, 0.03)
			p.CFrame = head.CFrame
				* CFrame.new(x * size.X, y * size.Y, -size.Z * 0.5 - 0.015)
				* CFrame.Angles(0, 0, math.rad(roll))
		end
		p.Parent = model
	end
	piece("PreviewEyeL", -0.2, 0.05, 0.1, 0.2, 0, true)
	piece("PreviewEyeR", 0.2, 0.05, 0.1, 0.2, 0, true)
	if not hasBrows then
		piece("PreviewBrowL", -0.2, 0.24, 0.2, 0.04, -12, false)
		piece("PreviewBrowR", 0.2, 0.24, 0.2, 0.04, 12, false)
	end
	if not hasMouthBlocker then
		piece("PreviewMouth", 0, -0.24, 0.22, 0.04, 0, false)
		piece("PreviewMouthL", -0.12, -0.21, 0.07, 0.04, -35, false)
		piece("PreviewMouthR", 0.12, -0.21, 0.07, 0.04, 35, false)
	end
	model.Parent = rig
end

for raceId, card in cards do
	task.spawn(function()
		local ok, rig = pcall(function()
			local desc = Instance.new("HumanoidDescription")
			local r = Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
			-- A BodyColors instance overrides the race colours inside a ViewportFrame (renders black).
			for _, child in r:GetChildren() do
				if child:IsA("BodyColors") then
					child:Destroy()
				end
			end
			CreatureFactory.ApplyRaceAppearance(r, raceId)
			pcall(dressPreview, r, raceId)
			pcall(addToyFace, r)
			-- Also covers early returns/errors in dressPreview: a bare rig shows no procedural clothing.
			for _, child in r:GetChildren() do
				if child:IsA("BasePart") and PREVIEW_CLOTHING[child.Name] then
					child.Transparency = 1
				end
			end
			return r
		end)
		if not gui.Parent then
			return
		end
		if modelApplied[raceId] then
			-- The published figure arrived first: it stays, whatever the rig build did.
			if ok and rig then
				rig:Destroy()
			end
			return
		end
		if ok and rig then
			templates[raceId] = rig
			local clone = rig:Clone()
			framePortrait(card, clone)
			clone.Parent = card.portrait
			portraitModels[raceId] = clone
			card.placeholder:Destroy()
			if raceId == pick then
				showFigure()
			end
		else
			-- One task per card, so this warns once per race. The card stays selectable.
			failed[raceId] = true
			card.placeholder.Text = t("race.preview_unavailable")
			local icon = NavigationIcons.assetFor(raceId)
			if icon then
				local image = Instance.new("ImageLabel")
				image.Name = "RaceIcon"
				image.AnchorPoint = Vector2.new(0.5, 0.5)
				image.Position = UDim2.fromScale(0.5, 0.36)
				image.Size = UDim2.fromScale(0.4, 0.4)
				image.SizeConstraint = Enum.SizeConstraint.RelativeYY
				image.BackgroundTransparency = 1
				image.Image = icon
				image.Parent = card.portrait
			end
			card.placeholder.Position = UDim2.fromScale(0, 0.35)
			warn("[RaceUI] preview unavailable for " .. raceId .. (if ok then "" else ": " .. tostring(rig)))
			if raceId == pick then
				showFigure()
			end
		end
	end)
end

---------------------------------------------------------------------------------------------------
-- Published figures: the figure each race wears in the game replaces the generated rig once it has replicated and
-- preloaded. The rig above is the immediate fallback; no appearance, dressing, toy face or clothing hiding is applied
-- to these models.
---------------------------------------------------------------------------------------------------

local function previewEntries(model: Instance): { any }
	local entries = {}
	for _, child in model:GetChildren() do
		table.insert(entries, { name = child.Name, isMeshPart = child:IsA("MeshPart") })
	end
	return entries
end

local function applyPreviewModel(raceId: string, model: Model)
	local card = cards[raceId]
	if not card or not gui.Parent then
		return
	end
	modelApplied[raceId] = true
	failed[raceId] = nil
	local oldPortrait = portraitModels[raceId]
	if oldPortrait then
		portraitModels[raceId] = nil
		oldPortrait:Destroy()
	end
	local icon = card.portrait:FindFirstChild("RaceIcon")
	if icon then
		icon:Destroy()
	end
	card.placeholder:Destroy()
	local oldTemplate = templates[raceId]
	templates[raceId] = model
	local clone = model:Clone()
	framePortrait(card, clone)
	clone.Parent = card.portrait
	portraitModels[raceId] = clone
	local oldFigure = figures[raceId]
	figures[raceId] = nil
	if raceId == pick then
		showFigure() -- builds the new large figure and takes the old one off the stage
	end
	if oldFigure then
		if figureShown == oldFigure.model then
			figureShown = nil
		end
		oldFigure.model:Destroy()
	end
	if oldTemplate then
		oldTemplate:Destroy()
	end
	if shown then
		startRefresh(raceId)
	end
end

-- Complete = the model holds exactly the number of children of the server's PartCount attribute, and they validate.
local function previewComplete(model: Instance): (boolean, string?)
	return PreviewFigures.check(previewEntries(model), model:GetAttribute(PreviewFigures.COUNT_ATTRIBUTE))
end

-- Waits event-driven (and bounded) until the model holds exactly its PartCount parts, then calls onReady(model).
local function whenPreviewComplete(model: Model, onReady: (Model) -> ())
	local finished = false
	local connection: RBXScriptConnection? = nil
	local countConnection: RBXScriptConnection? = nil
	local timer: thread? = nil
	local function finish(good: boolean, problem: string?)
		if finished then
			return
		end
		finished = true
		if connection then
			connection:Disconnect()
		end
		if countConnection then
			countConnection:Disconnect()
		end
		if timer then
			task.cancel(timer)
			timer = nil
		end
		if good then
			onReady(model)
		else
			warn(`[RaceUI] figure of {model.Name} kept out: {problem}`)
		end
	end
	timer = task.delay(PreviewFigures.CLIENT_WAIT_SECONDS, function()
		timer = nil
		local complete, problem = previewComplete(model)
		finish(complete, problem)
	end)
	local function check()
		if previewComplete(model) then
			finish(true, nil)
		end
	end
	connection = model.ChildAdded:Connect(check)
	countConnection = model:GetAttributeChangedSignal(PreviewFigures.COUNT_ATTRIBUTE):Connect(check)
	table.insert(connections, connection)
	table.insert(connections, countConnection)
	check()
end

-- Re-validates, preloads the meshes (bounded; any failure keeps the rig) and swaps the model in.
local function adoptPreviewModel(raceId: string, source: Model)
	local complete, problem = previewComplete(source)
	if not complete then
		warn(`[RaceUI] figure of {raceId} invalid: {problem}`)
		return
	end
	local template = source:Clone()
	local decided = false
	local timeout: thread? = nil
	local function decide(good: boolean)
		if decided then
			return
		end
		decided = true
		if timeout then
			task.cancel(timeout)
			timeout = nil
		end
		if good and gui.Parent then
			applyPreviewModel(raceId, template)
		else
			template:Destroy()
			if gui.Parent then
				warn(`[RaceUI] figure of {raceId} did not preload, the generated rig stays`)
			end
		end
	end
	timeout = task.delay(PreviewFigures.PRELOAD_SECONDS, function()
		timeout = nil
		decide(false)
	end)
	task.spawn(function()
		local allGood = true
		local ok = pcall(function()
			ContentProvider:PreloadAsync(template:GetChildren(), function(_, status)
				if status ~= Enum.AssetFetchStatus.Success then
					allGood = false
				end
			end)
		end)
		decide(ok and allGood)
	end)
end

do
	local handled: { [string]: boolean } = {}
	local function watchFolder(folder: Instance)
		local function consider(child: Instance)
			local raceId = child.Name
			if not PreviewFigures.isRace(raceId) or handled[raceId] or not child:IsA("Model") then
				return
			end
			handled[raceId] = true
			whenPreviewComplete(child, function(model)
				if gui.Parent then
					adoptPreviewModel(raceId, model)
				end
			end)
		end
		table.insert(connections, folder.ChildAdded:Connect(consider))
		for _, child in folder:GetChildren() do
			consider(child)
		end
	end
	local existing = ReplicatedStorage:FindFirstChild(PreviewFigures.FOLDER_NAME)
	if existing then
		watchFolder(existing)
	else
		local rootConnection: RBXScriptConnection? = nil
		rootConnection = ReplicatedStorage.ChildAdded:Connect(function(child)
			if child.Name == PreviewFigures.FOLDER_NAME then
				if rootConnection then
					rootConnection:Disconnect()
				end
				watchFolder(child)
			end
		end)
		table.insert(connections, rootConnection)
	end
end

---------------------------------------------------------------------------------------------------
-- Connections and clean-up
---------------------------------------------------------------------------------------------------

table.insert(connections, gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyLayout))
table.insert(connections, backdrop:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayoutHall))

gui.Destroying:Connect(function()
	for _, connection in connections do
		connection:Disconnect()
	end
	if fadeThread then
		task.cancel(fadeThread)
		fadeThread = nil
	end
	stopAllRefreshes()
	if actionBound then
		actionBound = false
		ContextActionService:UnbindAction(CLOSE_ACTION)
	end
	clearFocus()
	selectionImage:Destroy()
	backdrop:Destroy()
end)
for _, name in { LoadReadiness.ATTRIBUTE, "HasSavedRace", LoadReadiness.ARRIVAL_PENDING_ATTRIBUTE } do
	table.insert(connections, player:GetAttributeChangedSignal(name):Connect(refresh))
end
table.insert(connections, player:GetAttributeChangedSignal(LoadReadiness.RACE_ATTRIBUTE):Connect(refresh))
table.insert(
	connections,
	player:GetAttributeChangedSignal(LoadReadiness.CHEST_PANEL_ATTRIBUTE):Connect(refresh)
)
applyLayout()
applyNavigation()
refresh()

if not hub then
	return
end

-- The ring shows the zone of the nearest gate (client only).
local ring = Instance.new("CylinderHandleAdornment")
ring.Name = "EldoriaRaceZone"
ring.Adornee = workspace.Terrain
ring.Height = 0.3
ring.Color3 = GOLD
ring.Transparency = 0.6
ring.Visible = false
ring.Parent = workspace.Terrain
gui.Destroying:Connect(function()
	ring:Destroy()
end)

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
