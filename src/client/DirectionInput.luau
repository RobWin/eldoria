--[[
	Eldoria - mouse direction of the directional melee PROTOTYPE (docs/DIRECTIONAL-MELEE.md): the sampler and its small
	three-way marker. Client intent and presentation only, ModuleScript used by EldoriaCombat and EldoriaBlock, which
	start it only when the server created the MeleeIntent remote. Requiring it does nothing.

	  start()             idempotent; one frame listener for the rest of the session
	  direction()         "left" | "right" | "middle", or nil while the mouse does not aim (free cursor,
	                      gamepad, touch, window without focus, dead)
	  attackDirection()   the same, but with gamepad and touch DirectionIntent.INITIAL while no panel is open and no button is
	                      selected (EldoriaInput.gameplayAllowed)
	  setGuarding(on)     EldoriaBlock: the block button is held
	  guardDirection()    while it is held and the mouse aims: the last direction moved since shortly before the press,
	                      "front" without any movement; else nil

	GetMouseDelta only reports a locked mouse, so the sampler runs only under the cursor-lock rule of EldoriaMovement
	(MouseAim.shouldLockCursor), which stays the only owner of MouseBehavior. The first frame after a relock is skipped:
	its delta still belongs to the free cursor. Every loss of the lock and every new character forgets the direction.
	The marker is a ring of three chevrons (left, right, top) around the screen centre, wide enough to stay clear of
	the own character; its radius follows the height of the window. It shows while a one-handed sword is held. A worn shield stops every direction, so it hides while
	blocking then, except for a standing Orc: his shield block shows the direction (EldoriaMovementPose).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DirectionIntent = require(Eldoria:WaitForChild("DirectionIntent"))
local DirectionalMeleeRules = require(Eldoria:WaitForChild("DirectionalMeleeRules"))
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local ShieldWatch = require(script.Parent:WaitForChild("ShieldWatch"))

local RING_SHARE, RING_MIN, RING_MAX = 0.11, 70, 130 -- ring radius: share of the window height, limits in pixels
local IDLE_SIZE, CHOSEN_SIZE = 18, 26 -- pixels
local IDLE_TRANSPARENCY = 0.65
local OUTLINE = 3 -- pixels the dark bar is longer and thicker than the bright one
-- Side of the screen and rotation of a chevron that points outward.
local MARKS = {
	left = { -1, 0, 270 },
	right = { 1, 0, 90 },
	middle = { 0, -1, 0 },
}
local CHOSEN_COLOR = Color3.fromRGB(255, 205, 90)
local IDLE_COLOR = Color3.fromRGB(255, 255, 255)
local OUTLINE_COLOR = Color3.fromRGB(20, 16, 12)

local DirectionInput = {}

local player = Players.LocalPlayer
local sampler = DirectionIntent.new()
local started = false
local focused = true
local aiming = false -- the mouse was locked in the last frame
local guarding = false
local guarded = DirectionalMeleeRules.FRONT -- the guard while the button is held
local lastCharacter = nil
local gui = nil
local marks = {} -- [direction] = { frame, bars = { bright }, outlines = { dark } }
local shownHeight, shownDirection = nil, nil -- what the ring was last laid out for

local function living(character)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

-- The shield block of an Orc has a pose per direction, but not while he sneaks.
local function showsBlockDirection(character)
	return character:GetAttribute("RaceId") == "Orc" and character:GetAttribute("EldoriaSneaking") ~= true
end

local function markerWanted(character)
	local tool = character:FindFirstChildOfClass("Tool")
	local itemId = tool and tool:GetAttribute("_ItemId")
	return itemId ~= nil
		and DirectionalMeleeRules.isOneHandedSword(ItemData.Get(itemId))
		and not (guarding and ShieldWatch.wears(character) and not showsBlockDirection(character))
end

local function release()
	aiming = false
	DirectionIntent.reset(sampler)
end

-- Lays the ring out for the window height and the chosen direction; nothing to do while both stay the same.
local function showRing(chosen)
	local camera = Workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else 0
	if height == shownHeight and chosen == shownDirection then
		return
	end
	shownHeight, shownDirection = height, chosen
	local radius = math.clamp(RING_SHARE * height, RING_MIN, RING_MAX)
	for direction, mark in pairs(marks) do
		local side = MARKS[direction]
		local isChosen = direction == chosen
		local size = if isChosen then CHOSEN_SIZE else IDLE_SIZE
		mark.frame.Position = UDim2.new(0.5, side[1] * radius, 0.5, side[2] * radius)
		mark.frame.Size = UDim2.fromOffset(size, size)
		mark.frame.ZIndex = if isChosen then 2 else 1
		for _, bar in ipairs(mark.bars) do
			bar.BackgroundColor3 = if isChosen then CHOSEN_COLOR else IDLE_COLOR
			bar.BackgroundTransparency = if isChosen then 0 else IDLE_TRANSPARENCY
		end
		for _, bar in ipairs(mark.outlines) do
			bar.BackgroundTransparency = if isChosen then 0 else IDLE_TRANSPARENCY
		end
	end
end

local function step()
	local character = player.Character
	if character ~= lastCharacter then
		lastCharacter = character
		release()
	end
	if not (focused and living(character) and EldoriaInput.cursorLocked()) then
		release()
		gui.Enabled = false
		return
	end
	if aiming then
		local delta = UserInputService:GetMouseDelta()
		DirectionIntent.add(sampler, delta.X, delta.Y, os.clock())
		if guarding then
			guarded = DirectionIntent.recent(sampler, os.clock()) or guarded
		end
	end
	aiming = true
	gui.Enabled = markerWanted(character)
	if gui.Enabled then
		-- The guard "front" has no mark: none is highlighted.
		showRing(if guarding then guarded else DirectionIntent.current(sampler, os.clock()))
	end
end

-- One arm of a chevron that points up: x = its centre, rotation = its slope. `grow` pixels longer and thicker.
local function newBar(parent, name, x, rotation, grow, zIndex)
	local bar = Instance.new("Frame")
	bar.Name = name
	bar.AnchorPoint = Vector2.new(0.5, 0.5)
	bar.Position = UDim2.fromScale(x, 0.5)
	bar.Size = UDim2.new(0.85, grow, 0.22, grow)
	bar.Rotation = rotation
	bar.BorderSizePixel = 0
	bar.BackgroundColor3 = OUTLINE_COLOR
	bar.ZIndex = zIndex
	bar.Parent = parent
	return bar
end

local function createMarker()
	gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaMeleeDirection"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 4
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Enabled = false
	for direction, side in pairs(MARKS) do
		local mark = Instance.new("Frame")
		mark.Name = direction
		mark.AnchorPoint = Vector2.new(0.5, 0.5)
		mark.BackgroundTransparency = 1
		mark.Rotation = side[3]
		mark.Parent = gui
		-- Both dark bars lie under both bright ones, so the outline does not cross the tip.
		marks[direction] = {
			frame = mark,
			outlines = {
				newBar(mark, "OutlineLeft", 0.25, -45, OUTLINE, 1),
				newBar(mark, "OutlineRight", 0.75, 45, OUTLINE, 1),
			},
			bars = { newBar(mark, "Left", 0.25, -45, 0, 2), newBar(mark, "Right", 0.75, 45, 0, 2) },
		}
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

-- Gamepad and touch have no mouse movement to read a direction from, so their attacks all have the same one.
function DirectionInput.attackDirection()
	if EldoriaInput.mode() ~= "mouse" then
		-- Not while a button is selected with the gamepad: the engine still activates the Tool then.
		return if EldoriaInput.aimReady() and EldoriaInput.gameplayAllowed()
			then DirectionIntent.INITIAL
			else nil
	end
	return DirectionInput.direction()
end

function DirectionInput.setGuarding(on)
	if on and not guarding then
		guarded = DirectionIntent.recent(sampler, os.clock()) or DirectionalMeleeRules.FRONT
	end
	guarding = on
end

function DirectionInput.guardDirection()
	return if aiming and guarding then guarded else nil
end

return DirectionInput
