--[[
	Eldoria - arrow over an enemy that begins a blow, in the directional melee PROTOTYPE (docs/DIRECTIONAL-MELEE.md):
	the side of the player the blow arrives at, not the side the enemy strikes from. Client presentation only, read-only, no remotes.
	Mobs sets the model attributes AttackDirection and then AttackDirectionStamp (server time) only while the prototype
	is on; without them this script shows nothing. A feint looks like a strike. AttackCancelStamp (Mobs.interrupt) takes
	the arrow of an interrupted blow away. Blocking has no direction, so the arrows are hidden while the own guard is up
	(EldoriaGuardDir or EldoriaBlocking) and come back for the rest of a wind-up. Not yet seen in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DirectionalMeleeRules = require(Eldoria:WaitForChild("DirectionalMeleeRules"))

local NAME = "EldoriaAttackArrow"
local MAX_STUDS = 70
local SIZE = 34 -- pixels of the arrow
local OUTLINE = 4 -- pixels the dark bar is longer and thicker than the bright one
-- Place in the billboard and rotation of the arrow, by the side of the SCREEN it stands for (DirectionInput's marker).
local PLACES = {
	left = { 0.2, 270 },
	right = { 0.8, 90 },
	middle = { 0.5, 0 },
}
local COLOR = Color3.fromRGB(255, 96, 64)
local OUTLINE_COLOR = Color3.fromRGB(20, 16, 12)

local player = Players.LocalPlayer

local function guarding()
	local character = player.Character
	return character ~= nil
		and (
			character:GetAttribute("EldoriaGuardDir") ~= nil
			or character:GetAttribute("EldoriaBlocking") == true
		)
end

local function newBar(parent, x, rotation, grow, color, zIndex)
	local bar = Instance.new("Frame")
	bar.AnchorPoint = Vector2.new(0.5, 0.5)
	bar.Position = UDim2.fromScale(x, 0.5)
	bar.Size = UDim2.new(0.85, grow, 0.22, grow)
	bar.Rotation = rotation
	bar.BorderSizePixel = 0
	bar.BackgroundColor3 = color
	bar.ZIndex = zIndex
	bar.Parent = parent
end

local function show(model)
	local root = model:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local old = root:FindFirstChild(NAME)
	if old then
		old:Destroy()
	end
	local side = DirectionalMeleeRules.mirror(model:GetAttribute("AttackDirection"))
	local stamp, windup = model:GetAttribute("AttackDirectionStamp"), model:GetAttribute("AttackWindup")
	if not side or type(stamp) ~= "number" or type(windup) ~= "number" then
		return
	end
	local cancelled = model:GetAttribute("AttackCancelStamp")
	if type(cancelled) == "number" and cancelled >= stamp then
		return
	end
	local left = math.min(stamp + windup - workspace:GetServerTimeNow(), windup)
	if left <= 0 then
		return -- the blow is already decided
	end
	local board = Instance.new("BillboardGui")
	board.Name = NAME
	board.Size = UDim2.fromOffset(150, 160) -- only the upper half is used: the speech bubble is in the middle
	board.StudsOffset = Vector3.new(0, root.Size.Y + 5, 0) -- as EldoriaEnemyBarks
	board.MaxDistance = MAX_STUDS
	board.AlwaysOnTop = true
	board.Enabled = not guarding()
	local place = PLACES[side]
	local arrow = Instance.new("Frame")
	arrow.Name = side
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Position = UDim2.fromScale(place[1], 0.22)
	arrow.Size = UDim2.fromOffset(SIZE, SIZE)
	arrow.BackgroundTransparency = 1
	arrow.Rotation = place[2]
	arrow.Parent = board
	-- Both dark bars lie under both bright ones, so the outline does not cross the tip.
	newBar(arrow, 0.25, -45, OUTLINE, OUTLINE_COLOR, 1)
	newBar(arrow, 0.75, 45, OUTLINE, OUTLINE_COLOR, 1)
	newBar(arrow, 0.25, -45, 0, COLOR, 2)
	newBar(arrow, 0.75, 45, 0, COLOR, 2)
	board.Parent = root
	task.delay(left, board.Destroy, board)
end

local enemies = workspace:WaitForChild("Enemies", 60)
if not enemies then
	warn("[Eldoria] Workspace.Enemies not found - no attack directions.")
	return
end

local function watch(model)
	-- The connections end with the model.
	for _, name in ipairs({ "AttackDirectionStamp", "AttackCancelStamp" }) do
		model:GetAttributeChangedSignal(name):Connect(function()
			show(model)
		end)
	end
end
enemies.ChildAdded:Connect(watch)
for _, model in enemies:GetChildren() do
	watch(model)
end

local function refresh()
	local visible = not guarding()
	for _, model in enemies:GetChildren() do
		local root = model:FindFirstChild("HumanoidRootPart")
		local board = root and root:FindFirstChild(NAME)
		if board then
			board.Enabled = visible
		end
	end
end
local function onCharacter(character)
	-- The connections end with the character.
	for _, name in ipairs({ "EldoriaGuardDir", "EldoriaBlocking" }) do
		character:GetAttributeChangedSignal(name):Connect(refresh)
	end
	refresh()
end
player.CharacterAdded:Connect(onCharacter)
if player.Character then
	onCharacter(player.Character)
end
