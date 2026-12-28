--[[
	Eldoria – crouch (sneak) stance input (Movement 2a, client intent only).
	The action "stance" (LeftControl, gamepad right-stick click, see InputMap) TOGGLES crouching. The only thing
	sent is the ABSOLUTE boolean stance on the vendor StanceIntent remote (SurvivorCoreRemotes folder,
	created by the server's vendor Movement). Each toggle is computed from the current character's
	authoritative attribute EldoriaSneaking (not from the last value sent, because the server refuses
	silently, e.g. while dead or before the profile is loaded); the client keeps no stance of its own and
	never re-sends after a server reset, so a respawn starts standing.
	Ignored while a text box is focused or an EldoriaCursorPanel is visible (EldoriaInput), so
	Ctrl+click on an open map is not a crouch. The action "sprint" (see EldoriaSprint) while crouched stands up. Losing window focus keeps the stance.
	The server decides: it refuses to enter sneak while dead or before the profile is loaded, lowers the
	speed and refuses sprinting while sneaking, and publishes the stance as the character attribute
	EldoriaSneaking. No speed value ever leaves the client. Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))

local SNEAK_ATTRIBUTE = "EldoriaSneaking"
local player = Players.LocalPlayer

local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
local stanceRemote = remotes and remotes:WaitForChild("StanceIntent", 30)
if not (stanceRemote and stanceRemote:IsA("RemoteEvent")) then
	warn("[Eldoria] StanceIntent remote not found – sneaking is unavailable.")
	stanceRemote = nil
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

EldoriaInput.on("stance", function()
	local stance = currentStance()
	if stance ~= nil then
		request(not stance)
	end
end)

EldoriaInput.on("sprint", function()
	if currentStance() then
		request(false) -- sprinting stands up
	end
end)
