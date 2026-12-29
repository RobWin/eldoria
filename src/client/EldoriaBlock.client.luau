--[[
	Eldoria – shield block input (Combat 3, client intent only).
	Hold the right mouse button (or the gamepad button of the action "block", InputMap) to ask the server to raise
	the shield. The only thing sent is the ABSOLUTE boolean on the vendor BlockIntent remote (SurvivorCoreRemotes folder,
	created by the server's vendor Movement): true on press, false on release, only on change. The server
	decides (alive, loaded, shield worn, not rolling, recovering or broken), keeps a held request and
	raises the shield again after a roll or a guard break, and drops the request without a shield.
	The hold ends without a key release when the window loses focus, a text box is focused, a cursor panel
	(tag EldoriaCursorPanel, see EldoriaMovement) opens, or the character dies or respawns; the button has to
	be pressed again then. Runtime behaviour is UNVERIFIED in Studio.

	Directional melee prototype (docs/DIRECTIONAL-MELEE.md): only when the server created the MeleeIntent remote, true also
	carries the guard direction (DirectionInput.guardDirection: WASD held now, "front" without a direction key, with a free cursor or a focused text box) and is
	repeated while held when the direction (keys) changed, at most every 0.1 s. The held frame loop compares with the last sent direction, so the last change always goes out and a release leaves nothing pending.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))

local DIRECTION_INTERVAL = 0.1 -- DirectionalMeleeRules.MIN_GUARD_CHANGE_INTERVAL: the server applies no faster change
local player = Players.LocalPlayer

local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local blockRemote = remotes and remotes:WaitForChild("BlockIntent", 30)
if not (blockRemote and blockRemote:IsA("RemoteEvent")) then
	warn("[Eldoria] BlockIntent remote not found – blocking is unavailable.")
	return
end

local held = {} -- ["mouse" | "gamepad"] = true while pressed
local sent = false -- the last value sent
local sentDirection = nil -- prototype only: the direction of the last BlockIntent(true)
local sentAt = 0
local panelWatch = nil -- connected only while a button is held

-- The running DirectionInput module, or nil: the prototype is off.
local function directionInput()
	local module = remotes:FindFirstChild("MeleeIntent") and script.Parent:FindFirstChild("DirectionInput")
	if not module then
		return nil
	end
	local input = require(module)
	input.start()
	return input
end

local function sendHeld(direction)
	sentDirection, sentAt = direction, os.clock()
	if direction then
		blockRemote:FireServer(true, direction)
	else
		blockRemote:FireServer(true)
	end
end

local function followDirection()
	local input = directionInput()
	local direction = input and input.guardDirection()
	if direction and direction ~= sentDirection and os.clock() - sentAt >= DIRECTION_INTERVAL then
		sendHeld(direction)
	end
end

local releaseAll

local function update()
	local wants = next(held) ~= nil
	if wants and not panelWatch then
		panelWatch = RunService.Heartbeat:Connect(function()
			if EldoriaInput.panelOpen() then
				releaseAll()
			else
				followDirection()
			end
		end)
	elseif not wants and panelWatch then
		panelWatch:Disconnect()
		panelWatch = nil
	end
	if wants ~= sent then
		sent = wants
		local input = directionInput()
		if input then
			input.setGuarding(wants)
		end
		if wants then
			sendHeld(input and input.guardDirection())
		else
			blockRemote:FireServer(false)
		end
	end
end

function releaseAll()
	table.clear(held)
	update()
end

local function press(button)
	held[button] = true
	update()
end

-- Releases always count.
local function lift(button)
	held[button] = nil
	update()
end

-- The mouse button is not an input action: its clicks on the UI must be told apart (gameProcessed).
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if
		input.UserInputType == Enum.UserInputType.MouseButton2
		and not gameProcessed
		and not UserInputService:GetFocusedTextBox()
		and not EldoriaInput.panelOpen()
	then
		press("mouse")
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		lift("mouse")
	end
end)

EldoriaInput.on("block", function()
	press("gamepad")
end, function()
	lift("gamepad")
end)

UserInputService.WindowFocusReleased:Connect(releaseAll)
UserInputService.TextBoxFocused:Connect(releaseAll)

local function onCharacter(character)
	releaseAll()
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid then
		humanoid.Died:Connect(releaseAll)
	end
end
player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end
