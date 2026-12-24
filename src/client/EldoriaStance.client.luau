--[[
	Eldoria – crouch (sneak) stance input (Movement 2a, client intent only).
	Press LeftControl (or the gamepad right-stick click, ButtonR3) to TOGGLE crouching. The only thing
	sent is the ABSOLUTE boolean stance on the vendor StanceIntent remote (SurvivorCoreRemotes folder,
	created by the server's vendor Movement). Each toggle is computed from the current character's
	authoritative attribute EldoriaSneaking (not from the last value sent, because the server refuses
	silently, e.g. while dead or before the profile is loaded); the client keeps no stance of its own and
	never re-sends after a server reset, so a respawn starts standing.
	Ignored while a text box is focused or an EldoriaCursorPanel (see EldoriaMovement) is visible, so
	Ctrl+click on an open map is not a crouch. Pressing a sprint key (LeftShift / ButtonL3, see
	EldoriaSprint) while crouched stands up. Losing window focus keeps the stance.
	The server decides: it refuses to enter sneak while dead or before the profile is loaded, lowers the
	speed and refuses sprinting while sneaking, and publishes the stance as the character attribute
	EldoriaSneaking. No speed value ever leaves the client. Runtime behaviour is UNVERIFIED in Studio.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local MouseAim = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("MouseAim"))

local CURSOR_TAG = "EldoriaCursorPanel"
local SNEAK_ATTRIBUTE = "EldoriaSneaking"
local player = Players.LocalPlayer

local TOGGLE_KEYS = {
	[Enum.KeyCode.LeftControl] = true,
	[Enum.KeyCode.ButtonR3] = true,
}

-- The sprint keys of EldoriaSprint: pressing one while crouched stands up.
local SPRINT_KEYS = {
	[Enum.KeyCode.LeftShift] = true,
	[Enum.KeyCode.ButtonL3] = true,
}

local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local stanceRemote = remotes and remotes:WaitForChild("StanceIntent", 30)
if not (stanceRemote and stanceRemote:IsA("RemoteEvent")) then
	warn("[Eldoria] StanceIntent remote not found – sneaking is unavailable.")
	stanceRemote = nil
end

local function panelOpen()
	local flags = {}
	for _, instance in ipairs(CollectionService:GetTagged(CURSOR_TAG)) do
		if instance:IsA("GuiObject") then
			table.insert(flags, instance.Visible)
		end
	end
	return MouseAim.anyVisible(flags)
end

-- The authoritative stance of the current character; nil without a character.
local function currentStance(): boolean?
	local character = player.Character
	if not character then
		return nil
	end
	return character:GetAttribute(SNEAK_ATTRIBUTE) == true
end

local function request(wants: boolean)
	if stanceRemote then
		stanceRemote:FireServer(wants)
	end
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	local isToggle = TOGGLE_KEYS[input.KeyCode]
	if gameProcessed or not (isToggle or SPRINT_KEYS[input.KeyCode]) then
		return
	end
	if UserInputService:GetFocusedTextBox() or panelOpen() then
		return
	end
	local stance = currentStance()
	if stance == nil then
		return
	end
	if isToggle then
		request(not stance)
	elseif stance then
		request(false) -- sprinting stands up
	end
end)
