--[[
	Eldoria - spear throw client (input intent, a dot and the flying spears, docs/RANGED-ANIMATION.md sections 13, 14).
	Key X with a one-handed spear in the hand sends SpearThrow(point): the world point under the screen centre. The server
	(vendor systems/Combat.luau) decides everything else, also whether the spear leaves the inventory.

	Spears in flight (SpearShot, throws of all nearby players and the own ones) are drawn by SpearFlightView; this script
	only connects it, plays the hit sound where one lands and clears the view when the own character goes away.

	INERT without the remotes: SpearThrow and SpearShot exist only where the bow is enabled (Studio test runs). Until
	both are there this script only listens for new children and loads nothing.

	Nothing is sent while a text box has the focus, with a free cursor (the rule of EldoriaMovement: Alt, a tagged panel,
	no mouse) and while EldoriaBlocking or EldoriaActionLockUntil refuse attacks. No throw animation yet.
	Runtime behaviour is UNVERIFIED in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local REMOTES_FOLDER = "SurvivorCoreRemotes"
local THROW_KEY = Enum.KeyCode.X
local ACTION_LOCK_ATTRIBUTE = "EldoriaActionLockUntil"
local BLOCKING_ATTRIBUTE = "EldoriaBlocking"
local CURSOR_TAG = "EldoriaCursorPanel"

local function start(throwRemote, shotRemote)
	local CollectionService = game:GetService("CollectionService")
	local Players = game:GetService("Players")
	local UserInputService = game:GetService("UserInputService")
	local Workspace = game:GetService("Workspace")

	local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
	local BowAim = require(Eldoria:WaitForChild("BowAim"))
	local ItemData = require(Eldoria:WaitForChild("ItemData"))
	local MouseAim = require(Eldoria:WaitForChild("MouseAim"))
	local SpearThrow = require(Eldoria:WaitForChild("SpearThrow"))
	local SoundHub = require(script.Parent:WaitForChild("SoundHub"))
	local SpearFlightView = require(script.Parent:WaitForChild("SpearFlightView"))

	local player = Players.LocalPlayer

	-- The living own character with a throwable spear in the hand, else nil.
	local function thrower()
		local character = player.Character
		local humanoid = character and character.Parent and character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			return nil
		end
		local tool = character:FindFirstChildOfClass("Tool")
		local itemId = tool and tool:GetAttribute("_ItemId")
		return if itemId and SpearThrow.canThrow(ItemData.Get(itemId)) then character else nil
	end

	local flights = SpearFlightView.start(function(impact)
		SoundHub.play("arrowHit", impact)
	end)
	shotRemote.OnClientEvent:Connect(flights.show)

	-- ========================= Dot =========================

	local gui = Instance.new("ScreenGui")
	gui.Name = "EldoriaSpearDot"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true -- the aim ray uses the viewport centre
	gui.DisplayOrder = 4
	gui.Enabled = false
	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromOffset(4, 4)
	dot.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	dot.BackgroundTransparency = 0.3
	dot.BorderSizePixel = 0
	dot.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")

	local characterConnections = {}

	local function refreshDot()
		gui.Enabled = thrower() ~= nil
	end

	local function onCharacter(character)
		for _, connection in ipairs(characterConnections) do
			connection:Disconnect()
		end
		table.clear(characterConnections)
		if character then
			local diedConnected = false
			local function changed()
				local humanoid = character:FindFirstChildOfClass("Humanoid")
				if humanoid and not diedConnected then
					diedConnected = true
					table.insert(characterConnections, humanoid.Died:Connect(refreshDot))
				end
				refreshDot()
			end
			table.insert(characterConnections, character.ChildAdded:Connect(changed))
			table.insert(characterConnections, character.ChildRemoved:Connect(changed))
			changed()
		else
			refreshDot()
		end
	end
	player.CharacterAdded:Connect(onCharacter)
	player.CharacterRemoving:Connect(function()
		flights.clear()
		onCharacter(nil)
		gui.Enabled = false -- the leaving character may still be player.Character
	end)
	onCharacter(player.Character)

	-- ========================= Throw =========================

	-- The cursor-unlock rule of EldoriaMovement: with a free cursor there is no aim.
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

	-- Mirror of the server's attack gate.
	local function locked(character)
		local lockUntil = character:GetAttribute(ACTION_LOCK_ATTRIBUTE)
		return character:GetAttribute(BLOCKING_ATTRIBUTE) == true
			or (type(lockUntil) == "number" and Workspace:GetServerTimeNow() < lockUntil)
	end

	-- World point under the screen centre, or nil when it cannot be computed.
	local function aimPoint(character)
		local camera = Workspace.CurrentCamera
		local root = character:FindFirstChild("HumanoidRootPart")
		if not camera or not root then
			return nil
		end
		local size = camera.ViewportSize
		local ray = camera:ViewportPointToRay(size.X / 2, size.Y / 2)
		local from, span = BowAim.cast(ray.Origin, ray.Direction, root.Position, SpearThrow.AIM_RANGE)
		if not from then
			return nil
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { character }
		local hit = Workspace:Raycast(from, span, params)
		return BowAim.point(from, span, hit and hit.Position)
	end

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if input.KeyCode ~= THROW_KEY or gameProcessed or UserInputService:GetFocusedTextBox() then
			return
		end
		local character = thrower()
		if not character or locked(character) or not cursorLocked() then
			return
		end
		local point = aimPoint(character)
		if point then
			throwRemote:FireServer(point)
		end
	end)
end

-- ========================= Waiting for the remotes (never yields) =========================

local function watchFolder(folder)
	local connection = nil
	local started = false
	local function check()
		local throw = folder:FindFirstChild("SpearThrow")
		local shot = folder:FindFirstChild("SpearShot")
		if throw and shot and not started then
			started = true
			if connection then
				connection:Disconnect()
			end
			start(throw, shot)
		end
	end
	connection = folder.ChildAdded:Connect(check)
	check()
end

local folder = ReplicatedStorage:FindFirstChild(REMOTES_FOLDER)
if folder then
	watchFolder(folder)
else
	local connection
	connection = ReplicatedStorage.ChildAdded:Connect(function(child)
		if child.Name == REMOTES_FOLDER then
			connection:Disconnect()
			watchFolder(child)
		end
	end)
end
