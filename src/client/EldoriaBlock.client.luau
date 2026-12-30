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

	Blocking has no direction, with and without the directional melee prototype (docs/DIRECTIONAL-MELEE.md).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))

local player = Players.LocalPlayer

local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local blockRemote = remotes and remotes:WaitForChild("BlockIntent", 30)
if not (blockRemote and blockRemote:IsA("RemoteEvent")) then
	warn("[Eldoria] BlockIntent remote not found – blocking is unavailable.")
	return
end

local held = {} -- ["mouse" | "gamepad"] = true while pressed
local sent = false -- the last value sent
local panelWatch = nil -- connected only while a button is held

local releaseAll

local function update()
	local wants = next(held) ~= nil
	if wants and not panelWatch then
		panelWatch = RunService.Heartbeat:Connect(function()
			if EldoriaInput.panelOpen() then
				releaseAll()
			end
		end)
	elseif not wants and panelWatch then
		panelWatch:Disconnect()
		panelWatch = nil
	end
	if wants ~= sent then
		sent = wants
		blockRemote:FireServer(wants)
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
