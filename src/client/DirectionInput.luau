--[[
	Eldoria - mouse direction of the directional melee PROTOTYPE (docs/DIRECTIONAL-MELEE.md): the sampler and its small
	four-way marker. Client intent and presentation only, ModuleScript used by EldoriaCombat and EldoriaBlock, which
	start it only when the server created the MeleeIntent remote. Requiring it does nothing.

	  start()             idempotent; one frame listener for the rest of the session
	  direction()         "left" | "right" | "overhead" | "thrust", or nil while the mouse does not aim (free cursor,
	                      gamepad, touch, window without focus, dead)
	  setGuarding(on)     EldoriaBlock: the block button is held

	GetMouseDelta only reports a locked mouse, so the sampler runs only under the cursor-lock rule of EldoriaMovement
	(MouseAim.shouldLockCursor), which stays the only owner of MouseBehavior. The first frame after a relock is skipped:
	its delta still belongs to the free cursor. Every loss of the lock and every new character forgets the direction.
	The marker shows while a one-handed sword is held. A worn shield stops every direction, so it hides while blocking then.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DirectionIntent = require(Eldoria:WaitForChild("DirectionIntent"))
local DirectionalMeleeRules = require(Eldoria:WaitForChild("DirectionalMeleeRules"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local MouseAim = require(Eldoria:WaitForChild("MouseAim"))
local ShieldWatch = require(script.Parent:WaitForChild("ShieldWatch"))

local CURSOR_TAG = "EldoriaCursorPanel"
local MARK_OFFSET = 26 -- pixels from the screen centre
local MARK_SIZE = 8
local MARKS = { left = { -1, 0 }, right = { 1, 0 }, overhead = { 0, -1 }, thrust = { 0, 1 } }
local CHOSEN_COLOR = Color3.fromRGB(255, 205, 90)
local IDLE_COLOR = Color3.fromRGB(255, 255, 255)

local DirectionInput = {}

local player = Players.LocalPlayer
local sampler = DirectionIntent.new()
local started = false
local focused = true
local aiming = false -- the mouse was locked in the last frame
local guarding = false
local lastCharacter = nil
local gui = nil
local marks = {} -- [direction] = Frame

local function cursorLocked()
	local last = UserInputService:GetLastInputType()
	local usesMouse = last ~= Enum.UserInputType.Touch
		and not string.find(last.Name, "Gamepad", 1, true)
		and UserInputService.MouseEnabled
	local flags = {}
	for _, instance in ipairs(CollectionService:GetTagged(CURSOR_TAG)) do
		if instance:IsA("GuiObject") then
			table.insert(flags, instance.Visible)
		end
	end
	return MouseAim.shouldLockCursor(
		usesMouse,
		UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt),
		MouseAim.anyVisible(flags)
	)
end

local function living(character)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

local function markerWanted(character)
	local tool = character:FindFirstChildOfClass("Tool")
	local itemId = tool and tool:GetAttribute("_ItemId")
	return itemId ~= nil
		and DirectionalMeleeRules.isOneHandedSword(ItemData.Get(itemId))
		and not (guarding and ShieldWatch.wears(character))
end

local function release()
	aiming = false
	DirectionIntent.reset(sampler)
end

local function step()
	local character = player.Character
	if character ~= lastCharacter then
		lastCharacter = character
		release()
	end
	if not (focused and living(character) and cursorLocked()) then
		release()
		gui.Enabled = false
		return
	end
	if aiming then
		local delta = UserInputService:GetMouseDelta()
		DirectionIntent.add(sampler, delta.X, delta.Y, os.clock())
	end
	aiming = true
	gui.Enabled = markerWanted(character)
	if gui.Enabled then
		local chosen = DirectionIntent.current(sampler, os.clock())
		for direction, mark in pairs(marks) do
			mark.BackgroundColor3 = if direction == chosen then CHOSEN_COLOR else IDLE_COLOR
			mark.BackgroundTransparency = if direction == chosen then 0 else 0.7
		end
	end
end

local function createMarker()
	gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaMeleeDirection"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 4
	gui.Enabled = false
	for direction, offset in pairs(MARKS) do
		local mark = Instance.new("Frame")
		mark.Name = direction
		mark.AnchorPoint = Vector2.new(0.5, 0.5)
		mark.Position = UDim2.new(0.5, offset[1] * MARK_OFFSET, 0.5, offset[2] * MARK_OFFSET)
		mark.Size = UDim2.fromOffset(MARK_SIZE, MARK_SIZE)
		mark.Rotation = 45
		mark.BorderSizePixel = 0
		mark.Parent = gui
		marks[direction] = mark
	end
	gui.Parent = player:WaitForChild("PlayerGui")
end

function DirectionInput.start()
	if started then
		return
	end
	started = true
	createMarker()
	UserInputService.WindowFocusReleased:Connect(function()
		focused = false
		release()
	end)
	UserInputService.WindowFocused:Connect(function()
		focused = true
	end)
	RunService.RenderStepped:Connect(step)
	step() -- the click or press that starts it already has a direction
end

function DirectionInput.direction()
	return if aiming then DirectionIntent.current(sampler, os.clock()) else nil
end

function DirectionInput.setGuarding(on)
	guarding = on
end

return DirectionInput
