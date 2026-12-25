--[[
	Eldoria – mouse-aim movement (client presentation and intent only).
	WASD with the mouse as aim: the mouse always turns the camera (cursor locked to the screen
	centre) and the character always faces the camera direction, so A strafes left, D strafes right,
	W/S walk forward/back relative to the aim. Roblox's default third-person controls would instead
	turn the character towards the walking direction on A/D.

	The cursor is released (so panels can be clicked) while
	  * any visible GuiObject tagged "EldoriaCursorPanel" exists (inventory, crafting, quests,
	    achievements, race selection), or
	  * LeftAlt is held.
	Movement itself stays the default Roblox controller; speed and sprint remain server-owned
	(EldoriaSprint / vendor Movement). Only the facing is set locally, exactly like Roblox's own
	shift lock. Gamepad and touch keep the default controls.
	The lock decision and flat facing are the pure rules in ReplicatedStorage.Eldoria.MouseAim
	(tested in tests/shared/MouseAimCases.luau). A/D strafe comes from AutoRotate = false plus
	facing the camera direction, not from a key mapping.
	While the cursor is locked the mouse delta is scaled by MouseAim.lookSensitivity (0.5, issue #200); Roblox's own
	sensitivity setting is never written. Runtime UNVERIFIED in Studio.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local MouseAim = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("MouseAim"))

local CURSOR_TAG = "EldoriaCursorPanel"
local BIND_NAME = "EldoriaMouseAim"
-- Runs right after the default camera has updated, so the facing uses this frame's camera.
local BIND_PRIORITY = Enum.RenderPriority.Camera.Value + 1

local player = Players.LocalPlayer

local altHeld = false

UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.LeftAlt then
		altHeld = true
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.LeftAlt then
		altHeld = false
	end
end)
UserInputService.WindowFocusReleased:Connect(function()
	altHeld = false
end)

local function panelOpen(): boolean
	local flags = {}
	for _, instance in CollectionService:GetTagged(CURSOR_TAG) do
		if instance:IsA("GuiObject") then
			table.insert(flags, instance.Visible)
		end
	end
	return MouseAim.anyVisible(flags)
end

local function usesMouseAim(): boolean
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch or string.find(last.Name, "Gamepad", 1, true) then
		return false
	end
	return UserInputService.MouseEnabled
end

local lockedByUs = false

local function releaseCursor()
	if lockedByUs then
		lockedByUs = false
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseDeltaSensitivity = MouseAim.lookSensitivity(false)
	end
end

local function step()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local camera = Workspace.CurrentCamera
	if not (humanoid and root and root:IsA("BasePart") and camera) or humanoid.Health <= 0 then
		releaseCursor()
		return
	end

	if not MouseAim.shouldLockCursor(usesMouseAim(), altHeld, panelOpen()) then
		releaseCursor()
		humanoid.AutoRotate = true
		return
	end

	-- First-person cameras already face the aim direction; the lock is harmless there.
	lockedByUs = true
	UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
	UserInputService.MouseDeltaSensitivity = MouseAim.lookSensitivity(true)
	humanoid.AutoRotate = false

	-- Sitting / ragdolled characters must not be spun around.
	if humanoid.Sit or humanoid.PlatformStand then
		return
	end
	local look = camera.CFrame.LookVector
	local flatX, flatZ = MouseAim.flatFacing(look.X, look.Z)
	if not (flatX and flatZ) then
		return
	end
	root.CFrame = CFrame.lookAt(root.Position, root.Position + Vector3.new(flatX, 0, flatZ))
end

RunService:BindToRenderStep(BIND_NAME, BIND_PRIORITY, step)

-- Hand the cursor back if the script is ever torn down.
script.Destroying:Connect(function()
	RunService:UnbindFromRenderStep(BIND_NAME)
	releaseCursor()
end)
