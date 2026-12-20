--[[
	Eldoria – sprint input and stamina bar (Layer 6, client presentation and intent only).
	Hold LeftShift (or the gamepad left-stick click, ButtonL3) to ask the server to sprint. The
	only thing sent is a boolean on the vendor SprintIntent remote (SurvivorCoreRemotes folder,
	created by the server's vendor Movement); the server decides speed, Energy drain and regen.
	No speed value ever leaves the client. The vendor client scripts are not used.
	The stamina bar reads the replicated "Energy" player attribute (0..Adapter.ENERGY_MAX) and sits
	directly above the Hunger/Thirst bars (EldoriaSurvival: bottom left, 14 px in, ending 58 px
	above the bottom edge, two 16 px bars with a 4 px gap). Touch has no sprint button yet.
	Runtime behaviour and layout are UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))

local player = Players.LocalPlayer

local SPRINT_KEYS = {
	[Enum.KeyCode.LeftShift] = true,
	[Enum.KeyCode.ButtonL3] = true,
}

-- ========================= Sprint intent =========================

local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local sprintRemote = remotes and remotes:WaitForChild("SprintIntent", 30)
if not (sprintRemote and sprintRemote:IsA("RemoteEvent")) then
	warn("[Eldoria] SprintIntent remote not found – sprinting is unavailable.")
	sprintRemote = nil
end

local held = {} -- [KeyCode] = true while pressed
local sprinting = false

local function update()
	local wants = next(held) ~= nil
	if wants ~= sprinting and sprintRemote then
		sprinting = wants
		sprintRemote:FireServer(wants)
	end
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not SPRINT_KEYS[input.KeyCode] then
		return
	end
	held[input.KeyCode] = true
	update()
end)

-- Releases always count (also when a text box took focus meanwhile).
UserInputService.InputEnded:Connect(function(input)
	if SPRINT_KEYS[input.KeyCode] then
		held[input.KeyCode] = nil
		update()
	end
end)

-- Losing window focus would swallow the release: stop sprinting.
UserInputService.WindowFocusReleased:Connect(function()
	table.clear(held)
	update()
end)

-- ========================= Stamina bar =========================

local BG = Color3.fromRGB(35, 30, 25)
local TEXT = Color3.fromRGB(235, 228, 215)
local MISSING = Color3.fromRGB(110, 104, 96)
local FILL = Color3.fromRGB(120, 200, 110)
local LOW = Color3.fromRGB(220, 90, 80)
local BAR_WIDTH = 180
local BAR_HEIGHT = 12
-- Hunger/Thirst block ends at 58 + 2 * 16 + 4 = 94 px above the bottom; keep a 4 px gap.
local BOTTOM_OFFSET = 98
local LOW_PERCENT = 20

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaSprint"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

local back = Instance.new("Frame")
back.Name = "Energy"
back.AnchorPoint = Vector2.new(0, 1)
back.Position = UDim2.new(0, 14, 1, -BOTTOM_OFFSET)
back.Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT)
back.BackgroundColor3 = BG
back.BackgroundTransparency = 0.2
back.BorderSizePixel = 0
back.Parent = gui
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 4)
corner.Parent = back

local fill = Instance.new("Frame")
fill.Name = "Fill"
fill.Size = UDim2.fromScale(0, 1)
fill.BorderSizePixel = 0
fill.Parent = back
local fillCorner = Instance.new("UICorner")
fillCorner.CornerRadius = UDim.new(0, 4)
fillCorner.Parent = fill

local label = Instance.new("TextLabel")
label.Name = "Label"
label.Size = UDim2.fromScale(1, 1)
label.BackgroundTransparency = 1
label.TextColor3 = TEXT
label.TextStrokeTransparency = 0.5
label.Font = Enum.Font.GothamBold
label.TextSize = 10
label.ZIndex = 2
label.Parent = back

local function render()
	local value = player:GetAttribute("Energy")
	if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		fill.Size = UDim2.fromScale(0, 1)
		back.BackgroundColor3 = MISSING
		label.Text = "Stamina  --"
		return
	end
	local fraction = math.clamp(value / Adapter.ENERGY_MAX, 0, 1)
	local percent = math.floor(fraction * 100 + 0.5)
	back.BackgroundColor3 = BG
	fill.Size = UDim2.fromScale(fraction, 1)
	fill.BackgroundColor3 = if percent <= LOW_PERCENT then LOW else FILL
	label.Text = "Stamina  " .. percent .. "%"
end

player:GetAttributeChangedSignal("Energy"):Connect(render)
render()
