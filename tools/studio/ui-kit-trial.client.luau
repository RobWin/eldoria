--[[
	Studio-only, view-only trial of the race UI kit (humans). Paste-in script, not shipped, not in the Rojo tree.

	How to run: Hub, playtest client only, never Edit. Start a playtest and execute this in the CLIENT
	datamodel (for example with the Studio MCP execute_luau tool). Run again to rebuild; the close button removes everything.
	It shows the phone mock-ups of tools/gen/ui_race/previews.py (852x393 UI units) with static sample data.
	No remotes, no server writes. F7 or the small button switches between inventory and menu.
	"Ausrüsten", "Truhe", "Einstellungen" and the menu button "Aufträge" do nothing.
	Image ids: assets/catalog/ui-race-asset-ids.md.
]]

local CollectionService = game:GetService("CollectionService")
local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

assert(
	RunService:IsStudio() and RunService:IsRunning() and RunService:IsClient(),
	"Run this in the client datamodel of a Studio playtest."
)
assert(game.PlaceId == 139294693100935, "Wrong place: Hub, playtest client only, never Edit.")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui", 5)
assert(playerGui, "No PlayerGui.")

local KIT_IDS = {
	["gear"] = 74877345136068,
	["slot-selected"] = 129100588884595,
	["window"] = 81559235634555,
	["tab-active"] = 97029519102912,
	["scroll"] = 94507630332539,
	["header"] = 88899346075184,
	["tab"] = 98711286369011,
	["play"] = 133298766265573,
	["quest-card-active"] = 84711342338829,
	["chest"] = 80616689265239,
	["bracket"] = 110202595926442,
	["pennant"] = 101283180503642,
	["button-primary"] = 107520161673333,
	["ring-rare"] = 119549172834429,
	["lock"] = 88321048513668,
	["ring-epic"] = 118884591572084,
	["ring-common"] = 111418355350977,
	["focus"] = 119590024761156,
	["panel"] = 95669694918455,
	["divider"] = 83450615800381,
	["close"] = 119877358774917,
	["ring-uncommon"] = 78750485178259,
	["ring-legendary"] = 100485227673143,
	["slot"] = 103260949759490,
	["backpack"] = 114287824634923,
	["button-menu-highlighted"] = 107224788452109,
	["quest-card"] = 123832170742883,
	["button"] = 80598856470933,
}

-- Copied from src/shared/Eldoria/ItemIconImages.luau (origin/main).
local ITEM_IDS = {
	AxeHumanHatchet = 81335876825512,
	BanditCoin = 92405560219830,
	Bread = 92245492722838,
	CopperRing = 124118941612327,
	Glowcap = 123363461586984,
	HealingSalve = 80629444489525,
	IronHelm = 110579517077140,
	IronOre = 96614939089549,
	IronSword = 124144025130294,
	LeatherGloves = 119840345568824,
	LeatherJerkin = 137780963401338,
	MoonSalve = 76410801201261,
	Moonpetal = 74949676330398,
	PaddedTrousers = 112920462805734,
	Shortbow = 99324336616805,
	SwordHumanArming = 115367180694034,
	SwordHumanBastard = 87329013289794,
	TravelBoots = 126804457331624,
	WardAmulet = 135128396480420,
	WolfPelt = 132500765011397,
	WoodenShield = 96286492431911,
}

-- assets/ui-race/human/kit/slices.json: left, top, right, bottom, width, height (source px).
local function margins(l, t, r, b, w, h)
	return { left = l, top = t, right = r, bottom = b, width = w, height = h }
end
local SLICES = {
	["window"] = margins(60, 60, 60, 60, 256, 256),
	["panel"] = margins(32, 32, 32, 32, 192, 192),
	["header"] = margins(48, 40, 48, 40, 384, 112),
	["tab"] = margins(40, 36, 40, 36, 320, 96),
	["tab-active"] = margins(40, 36, 40, 36, 320, 96),
	["button"] = margins(48, 44, 48, 44, 384, 128),
	["button-primary"] = margins(48, 44, 48, 44, 384, 128),
	["button-menu-highlighted"] = margins(48, 44, 48, 44, 384, 128),
	["quest-card"] = margins(40, 34, 208, 34, 512, 128),
	["quest-card-active"] = margins(40, 34, 208, 34, 512, 128),
	["slot"] = margins(30, 30, 30, 30, 128, 128),
	["slot-selected"] = margins(40, 40, 40, 40, 148, 148),
	["focus"] = margins(34, 34, 34, 34, 128, 128),
	["divider"] = margins(24, 0, 24, 0, 256, 16),
	["ring-common"] = margins(38, 38, 38, 38, 128, 128),
	["ring-uncommon"] = margins(38, 38, 38, 38, 128, 128),
	["ring-rare"] = margins(38, 38, 38, 38, 128, 128),
	["ring-epic"] = margins(38, 38, 38, 38, 128, 128),
	["ring-legendary"] = margins(38, 38, 38, 38, 128, 128),
}
SLICES.divider.horizontalOnly = true
local GLOW_PAD = 10

local function asset(id)
	return "rbxassetid://" .. string.format("%.0f", id)
end

-- Same rule as UiFrameImages.centerRect / sliceScale.
local function centerRect(s)
	local function axis(first, last, size)
		local a, b = first, size - last
		if b - a < 2 then
			a, b = size / 2 - 1, size / 2 + 1
		end
		return a, b
	end
	local x0, x1 = axis(s.left, s.right, s.width)
	local y0, y1 = axis(s.top, s.bottom, s.height)
	return Rect.new(x0, y0, x1, y1)
end

local function sliceScale(name, w, h)
	local s = SLICES[name]
	local horizontal, vertical = s.left + s.right, s.top + s.bottom
	local scale
	if s.horizontalOnly then
		scale = math.min(h / s.height, 0.8 * w / horizontal)
	else
		scale = math.min(0.5, 0.4 * w / horizontal, 0.4 * h / vertical)
	end
	return math.max(scale, 0.05)
end

local CREAM = Color3.fromHex("#fbf0d4")
local RARITY = {
	common = { "Gewöhnlich", Color3.fromHex("#e8e8ee") },
	uncommon = { "Ungewöhnlich", Color3.fromHex("#5ee05e") },
	rare = { "Selten", Color3.fromHex("#4da3ff") },
	epic = { "Episch", Color3.fromHex("#c478ff") },
	legendary = { "Legendär", Color3.fromHex("#ffab4d") },
}

-- Replace a previous run.
local oldGui = playerGui:FindFirstChild("UiKitTrial")
if oldGui then
	oldGui:Destroy()
end
local oldBlur = Lighting:FindFirstChild("UiKitTrialBlur")
if oldBlur then
	oldBlur:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "UiKitTrial"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
gui.DisplayOrder = 1000
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local blur = Instance.new("DepthOfFieldEffect")
blur.Name = "UiKitTrialBlur"
blur.FocusDistance = 0
blur.InFocusRadius = 12
blur.NearIntensity = 0
blur.FarIntensity = 0.35
blur.Parent = Lighting

local function place(object, parent, x, y, w, h)
	object.Position = UDim2.fromOffset(x, y)
	object.Size = UDim2.fromOffset(w, h)
	object.BackgroundTransparency = 1
	object.BorderSizePixel = 0
	object.Parent = parent
	return object
end

local function image(parent, id, x, y, w, h, class)
	local object = Instance.new(class or "ImageLabel")
	object.Image = asset(id)
	object.ScaleType = Enum.ScaleType.Fit
	return place(object, parent, x, y, w, h)
end

local function frameArt(object, name, w, h)
	object.Image = asset(KIT_IDS[name])
	object.ScaleType = Enum.ScaleType.Slice
	object.SliceCenter = centerRect(SLICES[name])
	object.SliceScale = sliceScale(name, w, h)
end

local function nine(parent, name, x, y, w, h, class)
	local object = Instance.new(class or "ImageLabel")
	frameArt(object, name, w, h)
	return place(object, parent, x, y, w, h)
end

local function itemIcon(parent, itemId, x, y, w, h)
	return image(parent, ITEM_IDS[itemId], x, y, w, h)
end

-- y is the vertical middle of the text.
local function text(parent, value, x, y, size, centered, color)
	local label = Instance.new("TextLabel")
	label.Text = value
	label.FontFace = Font.fromEnum(Enum.Font.BuilderSansExtraBold)
	label.TextSize = size
	label.TextColor3 = color or CREAM
	label.TextStrokeTransparency = 0.6
	label.TextXAlignment = centered and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left
	return place(label, parent, centered and x - 100 or x, y - size, 200, size * 2)
end

local function group(parent, name)
	local f = Instance.new("Frame")
	f.Name = name
	return place(f, parent, 0, 0, 852, 393)
end

-- A still or idling copy of the player's character; scripts are removed so nothing in the copy runs.
local function character(parent, x, y, w, h)
	local source = player.Character
	if not source then
		return
	end
	local archivable = source.Archivable
	source.Archivable = true
	local clone = source:Clone()
	source.Archivable = archivable
	if not clone then
		return
	end

	local animate = source:FindFirstChild("Animate")
	local idle = animate and animate:FindFirstChild("idle")
	local idleAnimation = idle and idle:FindFirstChildWhichIsA("Animation")

	for _, d in clone:GetDescendants() do
		if
			d:IsA("LuaSourceContainer")
			or d:IsA("Sound")
			or d:IsA("LayerCollector")
			or d:IsA("ParticleEmitter")
		then
			d:Destroy()
		else
			for _, tag in CollectionService:GetTags(d) do
				CollectionService:RemoveTag(d, tag)
			end
			if d:IsA("BasePart") then
				d.Anchored = d.Name == "HumanoidRootPart"
			end
		end
	end
	for _, tag in CollectionService:GetTags(clone) do
		CollectionService:RemoveTag(clone, tag)
	end

	local view = Instance.new("ViewportFrame")
	view.Name = "Character"
	view.Ambient = Color3.fromRGB(160, 160, 170)
	view.LightColor = Color3.fromRGB(255, 244, 225)
	view.LightDirection = Vector3.new(-0.4, -0.8, 0.6)
	place(view, parent, x, y, w, h)
	local world = Instance.new("WorldModel")
	world.Parent = view
	clone:PivotTo(CFrame.identity) -- looks along -Z
	clone.Parent = world

	local camera = Instance.new("Camera")
	camera.FieldOfView = 25
	local center, size = clone:GetBoundingBox()
	local tangent = math.tan(math.rad(camera.FieldOfView / 2))
	local distance = math.max(size.Y / 2 / tangent, size.X / 2 / (tangent * w / h)) * 1.05 + size.Z / 2
	camera.CFrame = CFrame.lookAt(center.Position - Vector3.zAxis * distance, center.Position)
	camera.Parent = view
	view.CurrentCamera = camera

	local humanoid = clone:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator and idleAnimation then
			task.defer(function()
				if view:IsDescendantOf(playerGui) then
					local ok, problem = pcall(function()
						local track = animator:LoadAnimation(idleAnimation)
						track.Looped = true
						track:Play()
					end)
					if not ok then
						warn("UiKitTrial: idle animation not played: " .. tostring(problem))
					end
				end
			end)
		end
	end
end

local root = Instance.new("Frame")
root.Name = "Design"
root.AnchorPoint = Vector2.new(0.5, 0.5)
root.Size = UDim2.fromOffset(852, 393)
root.Position = UDim2.fromScale(0.5, 0.5)
root.BackgroundTransparency = 1
root.Parent = gui
local uiScale = Instance.new("UIScale")
uiScale.Parent = root

local inventory = group(root, "Inventory")
local menu = group(root, "Menu")
menu.Visible = false

-- Inventory: window at (52, 76), 726x278, 36-unit cells.
nine(inventory, "window", 52, 76, 726, 278)
for i, tab in { { "Rucksack", "backpack" }, { "Truhe", "lock" } } do
	local x = 242 + (i - 1) * 176
	nine(inventory, i == 1 and "tab-active" or "tab", x, 56, 170, 44)
	image(inventory, KIT_IDS[tab[2]], x + 30, 62, 32, 32)
	text(inventory, tab[1], x + 68, 78, 20, false)
end
local close = image(inventory, KIT_IDS.close, 748, 60, 44, 44, "ImageButton")
close.Activated:Connect(function()
	gui:Destroy()
end)

character(inventory, 66, 168, 92, 124)

local equipment = Instance.new("ScrollingFrame")
equipment.Name = "Equipment"
equipment.CanvasSize = UDim2.fromOffset(0, 11 * 48 - 4)
equipment.ScrollingDirection = Enum.ScrollingDirection.Y
equipment.ScrollBarThickness = 4
equipment.ScrollBarImageColor3 = Color3.fromRGB(184, 143, 82)
place(equipment, inventory, 166, 122, 52, 216)
local EQUIPPED = {
	"IronHelm",
	"LeatherJerkin",
	"LeatherGloves",
	"PaddedTrousers",
	"TravelBoots",
	"SwordHumanArming",
	"WoodenShield",
	"Shortbow",
	"WardAmulet",
	"CopperRing",
}
for i = 1, 11 do
	local y = (i - 1) * 48
	nine(equipment, "slot", 0, y, 44, 44)
	if EQUIPPED[i] then
		itemIcon(equipment, EQUIPPED[i], 5, y + 5, 34, 34)
	end
end

for c = 0, 9 do
	for r = 0, 5 do
		nine(inventory, "slot", 230 + c * 36, 122 + r * 36, 36, 36)
	end
end

nine(inventory, "panel", 604, 122, 160, 216)
local detailIcon = itemIcon(inventory, "SwordHumanBastard", 637, 132, 94, 94)
local detailName = text(inventory, "", 684, 240, 18, true)
local detailRarity = text(inventory, "", 684, 262, 14, true)
nine(inventory, "divider", 618, 272, 132, 8)
nine(inventory, "button-primary", 616, 282, 136, 46, "ImageButton")
text(inventory, "Ausrüsten", 684, 305, 19, true)

-- column, row, width, height, icon, rarity, name
local ITEMS = {
	{ 0, 0, 2, 2, "SwordHumanBastard", "legendary", "Bastardschwert" },
	{ 2, 0, 2, 2, "AxeHumanHatchet", "legendary", "Handbeil" },
	{ 4, 0, 2, 3, "Shortbow", "rare", "Kurzbogen" },
	{ 6, 0, 2, 2, "WoodenShield", "common", "Holzschild" },
	{ 8, 0, 1, 1, "HealingSalve", "common", "Heilsalbe" },
	{ 9, 0, 1, 1, "MoonSalve", "uncommon", "Mondsalbe" },
	{ 8, 1, 2, 1, "Bread", "common", "Brot" },
	{ 6, 2, 2, 2, "WolfPelt", "epic", "Wolfspelz" },
	{ 8, 2, 2, 2, "LeatherJerkin", "rare", "Lederwams" },
	{ 0, 2, 1, 1, "Moonpetal", "epic", "Mondblüte" },
	{ 1, 2, 1, 1, "Glowcap", "common", "Leuchtpilz" },
	{ 2, 2, 2, 1, "IronOre", "common", "Eisenerz" },
	{ 0, 3, 2, 2, "IronHelm", "uncommon", "Eisenhelm" },
	{ 2, 3, 1, 1, "BanditCoin", "common", "Banditenmünze" },
	{ 3, 3, 1, 3, "IronSword", "rare", "Eisenschwert" },
}

local selected
local function pick(entry)
	local function paint(e, on)
		local name = on and "slot-selected" or "slot"
		local scale = sliceScale("slot", e.w, e.h)
		local pad = on and GLOW_PAD * scale or 0
		frameArt(e.button, name, e.w, e.h)
		if on then
			e.button.SliceScale = scale
		end
		e.button.Position = UDim2.fromOffset(e.x - pad, e.y - pad)
		e.button.Size = UDim2.fromOffset(e.w + 2 * pad, e.h + 2 * pad)
		-- The icon is a child, so it is offset back by the glow padding.
		e.icon.Position = UDim2.fromOffset(3 + pad, 3 + pad)
		e.ring.Visible = not on
		e.ring.Position = UDim2.fromOffset(pad, pad)
	end
	if selected then
		paint(selected, false)
	end
	selected = entry
	paint(entry, true)
	detailIcon.Image = asset(ITEM_IDS[entry.item])
	detailName.Text = entry.title
	detailRarity.Text = RARITY[entry.rarity][1]
	detailRarity.TextColor3 = RARITY[entry.rarity][2]
end

for i, spec in ITEMS do
	local entry = {
		x = 230 + spec[1] * 36,
		y = 122 + spec[2] * 36,
		w = spec[3] * 36,
		h = spec[4] * 36,
		item = spec[5],
		rarity = spec[6],
		title = spec[7],
	}
	entry.button = nine(inventory, "slot", entry.x, entry.y, entry.w, entry.h, "ImageButton")
	entry.button.Name = entry.item
	entry.icon = itemIcon(entry.button, entry.item, 3, 3, entry.w - 6, entry.h - 6)
	entry.ring = nine(entry.button, "ring-" .. entry.rarity, 0, 0, entry.w, entry.h)
	entry.button.Activated:Connect(function()
		pick(entry)
	end)
	if i == 1 then
		pick(entry)
	end
end

-- Menu.
local function show(screen)
	inventory.Visible = screen == inventory
	menu.Visible = screen == menu
end

character(menu, 56, 92, 185, 250)
for i, spec in { { "Rucksack", "backpack" }, { "Aufträge", "scroll" }, { "Einstellungen", "gear" } } do
	local y = 108 + (i - 1) * 68
	local button =
		nine(menu, i == 2 and "button-menu-highlighted" or "button", 248, y, 196, 56, "ImageButton")
	image(menu, KIT_IDS[spec[2]], 257, y + 6, 44, 44)
	text(menu, spec[1], 306, y + 28, #spec[1] < 10 and 20 or 18, false)
	if i == 1 then
		button.Activated:Connect(function()
			show(inventory)
		end)
	end
end
nine(menu, "window", 458, 62, 340, 300)
nine(menu, "header", 454, 42, 348, 48)
image(menu, KIT_IDS.pennant, 486, 36, 48, 72)
text(menu, "Aufträge", 548, 66, 25, false)
nine(menu, "quest-card-active", 472, 116, 312, 64)
text(menu, "Der Überfall", 494, 140, 17, false)
text(menu, "Hol die Beute am Wagen", 494, 161, 12, false)
itemIcon(menu, "IronOre", 724, 124, 52, 48)
nine(menu, "quest-card", 472, 188, 312, 64)
text(menu, "Der Laternenhüter", 494, 220, 17, false)
itemIcon(menu, "WoodenShield", 724, 196, 52, 48)
nine(menu, "focus", 475, 276, 306, 64)
local resume = nine(menu, "button-primary", 480, 281, 296, 54, "ImageButton")
image(menu, KIT_IDS.play, 514, 293, 30, 30)
text(menu, "Weiterspielen", 564, 308, 24, false)
resume.Activated:Connect(function()
	gui:Destroy()
end)

-- Small switch between the two mock-ups (not part of the design).
local switch = Instance.new("TextButton")
switch.Text = "Menü / Rucksack (F7)"
switch.Font = Enum.Font.BuilderSansBold
switch.TextSize = 12
switch.TextColor3 = CREAM
place(switch, root, 366, 368, 120, 20)
switch.BackgroundColor3 = Color3.fromRGB(25, 28, 44)
switch.BackgroundTransparency = 0.2
local function toggle()
	show(inventory.Visible and menu or inventory)
end
switch.Activated:Connect(toggle)
local keyConnection = UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.F7 then
		toggle()
	end
end)

local function fit()
	local size = gui.AbsoluteSize
	if size.X > 0 and size.Y > 0 then
		uiScale.Scale = math.min(size.X / 852, size.Y / 393)
	end
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
gui.Destroying:Connect(function()
	keyConnection:Disconnect()
	blur:Destroy()
end)
gui.Parent = playerGui
fit()

task.spawn(function()
	local ids = {}
	for _, map in { KIT_IDS, ITEM_IDS } do
		for _, id in map do
			table.insert(ids, asset(id))
		end
	end
	local ok, problem = pcall(function()
		ContentProvider:PreloadAsync(ids, function(id, status)
			if status ~= Enum.AssetFetchStatus.Success then
				print("UiKitTrial image failed: " .. id .. " " .. status.Name)
			end
		end)
	end)
	if not ok then
		warn("UiKitTrial: preload error: " .. tostring(problem))
	end
	print("UiKitTrial ready")
end)
