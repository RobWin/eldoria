--[[
	Eldoria - leaving a realm (client presentation and intent only). One button that is there in every
	state of a realm: "Abort run" while a run is active, otherwise "Return to hub". It opens a dialog that
	names what is lost and what is kept; confirming sends the intent "start". While the server runs the
	abort channel, a panel shows the time left and can send "cancel". The server decides everything; the
	player attributes ExpeditionState and ExpeditionAbortEndsAt (server time) are only displayed.
	H opens and closes the dialog and cancels a running channel; confirming always needs a click.
	Layout and runtime behaviour are UNVERIFIED in Studio.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
-- Only a realm server creates the remote; waiting for it elsewhere would never end.
if PlaceConfig.role(game.PlaceId, game.GameId) ~= "realm" then
	return
end
local Config = require(Eldoria:WaitForChild("ExpeditionConfig"))
local UiTheme = require(Eldoria:WaitForChild("UiTheme"))
local UiKit = require(script.Parent:WaitForChild("UiKit"))
local exitRemote = Eldoria:WaitForChild("RealmExitRequest")

local TOGGLE_KEY = Enum.KeyCode.H
local REFRESH_SECONDS = 0.25
local LOST = "Lost: all you carry or wear beyond the starter kit, also gear you brought, and this run's loot."
local KEPT =
	"Kept: your settlement chest, with the loot you extracted. It is not saved: leaving the game loses it."

local player = Players.LocalPlayer
local UiLayout = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("UiLayout"))
local palette = UiTheme.palette
local color = UiKit.color

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaRealmExit"
gui.ResetOnSpawn = false
gui.DisplayOrder = 20
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets

local function label(parent, name, y, height, rgb)
	local l = Instance.new("TextLabel")
	l.Name = name
	l.Position = UDim2.fromOffset(16, y)
	l.Size = UDim2.new(1, -32, 0, height)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamMedium
	l.TextSize = 15
	l.TextColor3 = color(rgb)
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.Text = ""
	l.ZIndex = 3
	l.Parent = parent
	return l
end

local function button(parent, name, anchor, position, size, rgb, onClick)
	local b = Instance.new("TextButton")
	b.Name = name
	b.AnchorPoint = anchor
	b.Position = position
	b.Size = size
	b.BackgroundColor3 = color(palette.panelLight)
	b.BorderSizePixel = 0
	b.Font = Enum.Font.GothamBold
	b.TextSize = 15
	b.TextColor3 = color(rgb)
	b.Text = ""
	b.ZIndex = 5
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, UiTheme.sizes.cornerPanel)
	corner.Parent = b
	b.Parent = parent
	b.Activated:Connect(onClick)
	return b
end

local dialog, content = UiKit.panel({
	parent = gui,
	name = "RealmExitDialog",
	title = "Leave the realm",
	size = UDim2.fromOffset(420, 250),
	position = UDim2.fromScale(0.5, 0.5),
	anchorPoint = Vector2.new(0.5, 0.5),
	visible = false,
})
dialog.Active = true -- clicks on the dialog do not reach the world
CollectionService:AddTag(dialog, "EldoriaCursorPanel") -- frees the mouse cursor while open (EldoriaMovement)
local lostLabel = label(content, "Lost", 12, 40, palette.danger)
local keptLabel = label(content, "Kept", 56, 58, palette.success)
local ruleLabel = label(content, "Rule", 118, 42, palette.text)
lostLabel.Text = LOST
keptLabel.Text = KEPT

-- Not a cursor panel: the player must still be able to aim during the channel.
-- Its own gui with the default insets, so that it shares the coordinates of the top-centre stack.
local progressGui = Instance.new("ScreenGui")
progressGui.Name = "EldoriaRealmExitProgress"
progressGui.ResetOnSpawn = false
progressGui.DisplayOrder = 20
progressGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local progress, progressContent = UiKit.panel({
	parent = progressGui,
	name = "RealmExitProgress",
	size = UDim2.fromOffset(300, UiLayout.EXIT_PROGRESS_HEIGHT),
	position = UDim2.new(0.5, 0, 0, UiLayout.EXIT_PROGRESS_TOP), -- below the run panel
	anchorPoint = Vector2.new(0.5, 0),
	visible = false,
})
local progressLabel = label(progressContent, "Text", 8, 24, palette.text)

local function abortSecondsLeft()
	local deadline = player:GetAttribute("ExpeditionAbortEndsAt")
	if type(deadline) ~= "number" then
		return nil
	end
	return math.max(0, math.ceil(deadline - workspace:GetServerTimeNow()))
end

local function cancelChannel()
	exitRemote:FireServer("cancel")
end

local openButton = nil
local confirmButton = nil

local function toggle()
	if abortSecondsLeft() == nil then
		dialog.Visible = not dialog.Visible
	end
end

openButton = button(
	gui,
	"Open",
	Vector2.new(1, 1),
	UDim2.new(1, -14, 1, -14),
	UDim2.fromOffset(170, 36),
	palette.accent,
	toggle
)
confirmButton = button(
	content,
	"Confirm",
	Vector2.new(0, 1),
	UDim2.new(0, 16, 1, -12),
	UDim2.fromOffset(186, 40),
	palette.danger,
	function()
		dialog.Visible = false
		exitRemote:FireServer("start")
	end
)
button(
	content,
	"Stay",
	Vector2.new(1, 1),
	UDim2.new(1, -16, 1, -12),
	UDim2.fromOffset(186, 40),
	palette.text,
	function()
		dialog.Visible = false
	end
).Text =
	"Stay"
button(
	progressContent,
	"Cancel",
	Vector2.new(0.5, 1),
	UDim2.new(0.5, 0, 1, -8),
	UDim2.fromOffset(150, 34),
	palette.text,
	cancelChannel
).Text =
	"Cancel [H]"

local function render()
	local running = player:GetAttribute("ExpeditionState") ~= nil
	local name = if running then "Abort run" else "Return to hub"
	openButton.Text = name .. " [H]"
	confirmButton.Text = name
	ruleLabel.Text = if running
		then string.format(
			"Takes %d seconds. Damage cancels it, and it cannot start within %d seconds after damage.",
			Config.ABORT_CHANNEL_SECONDS,
			Config.ABORT_DAMAGE_LOCK_SECONDS
		)
		else "No run is active: you travel back right away."
	local left = abortSecondsLeft()
	progress.Visible = left ~= nil
	openButton.Visible = left == nil
	if left ~= nil then
		dialog.Visible = false
		progressLabel.Text = "Leaving the run: " .. left .. "s. Stay unharmed."
	end
end

-- The countdown ticks only while a channel runs.
local ticking = false
local function onChanged()
	render()
	if ticking or not progress.Visible then
		return
	end
	ticking = true
	task.spawn(function()
		while progress.Visible do
			task.wait(REFRESH_SECONDS)
			render()
		end
		ticking = false
	end)
end

for _, name in ipairs({ "ExpeditionState", "ExpeditionAbortEndsAt" }) do
	player:GetAttributeChangedSignal(name):Connect(onChanged)
end
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or input.KeyCode ~= TOGGLE_KEY then
		return
	end
	if abortSecondsLeft() ~= nil then
		cancelChannel()
	else
		toggle()
	end
end)

onChanged()
gui.Parent = player:WaitForChild("PlayerGui")
progressGui.Parent = gui.Parent
