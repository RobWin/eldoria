--[[
	Eldoria – sneak stance input (Movement 2a, client intent only).
	Hold LeftControl (or the gamepad right-stick click, ButtonR3) to ask the server to sneak. The only
	thing sent is the ABSOLUTE boolean stance on the vendor StanceIntent remote (SurvivorCoreRemotes
	folder, created by the server's vendor Movement): true on press, false on release, only on change.
	The server decides: it refuses to enter sneak while dead or before the profile is loaded, lowers
	the speed and refuses sprinting while sneaking, and publishes the authoritative stance as the
	character attribute EldoriaSneaking (read here only to re-send a held key after a respawn).
	No speed value ever leaves the client. Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer

local STANCE_KEYS = {
	[Enum.KeyCode.LeftControl] = true,
	[Enum.KeyCode.ButtonR3] = true,
}

local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local stanceRemote = remotes and remotes:WaitForChild("StanceIntent", 30)
if not (stanceRemote and stanceRemote:IsA("RemoteEvent")) then
	warn("[Eldoria] StanceIntent remote not found – sneaking is unavailable.")
	stanceRemote = nil
end

local held = {} -- [KeyCode] = true while pressed
local sneaking = false -- the last stance sent

local function update()
	local wants = next(held) ~= nil
	if wants ~= sneaking and stanceRemote then
		sneaking = wants
		stanceRemote:FireServer(wants)
	end
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not STANCE_KEYS[input.KeyCode] then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end
	held[input.KeyCode] = true
	update()
end)

-- Releases always count (also when a text box took focus meanwhile).
UserInputService.InputEnded:Connect(function(input)
	if STANCE_KEYS[input.KeyCode] then
		held[input.KeyCode] = nil
		update()
	end
end)

-- Losing window focus would swallow the release: stand up.
UserInputService.WindowFocusReleased:Connect(function()
	table.clear(held)
	update()
end)

-- The server resets the stance on every spawn; a key still held is sent again. When the authoritative
-- attribute changes to something else than the last sent stance, adopt it and re-send if needed.
local SNEAK_ATTRIBUTE = "EldoriaSneaking"
local function onCharacter(character: Model)
	sneaking = character:GetAttribute(SNEAK_ATTRIBUTE) == true
	character:GetAttributeChangedSignal(SNEAK_ATTRIBUTE):Connect(function()
		local authoritative = character:GetAttribute(SNEAK_ATTRIBUTE) == true
		if authoritative ~= sneaking then
			sneaking = authoritative
			update()
		end
	end)
	update()
end
player.CharacterAdded:Connect(onCharacter)
if player.Character then
	onCharacter(player.Character)
end
