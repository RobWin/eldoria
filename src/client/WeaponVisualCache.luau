--[[
	Copies of the real weapon meshes seen in the hands of characters, by item definition id, so that a weapon that has left
	its Tool can still be shown as itself (SpearFlightView). The server removes a thrown Tool before SpearShot arrives, so
	the copy is taken while the Tool is held. Presentation only.

	Requiring the module does nothing. WeaponVisualCache.watch(players) looks at the Tools of every character, now and
	later; WeaponVisualCache.get(itemId) returns a new unparented part, or nil when that item was never seen with a mesh.

	Only a code mesh counts (attribute EldoriaVisualStatus == "CodeMesh", which the server sets on the Tool): the Handle
	is then the whole weapon. A prototype is never cached. Not run in Studio.
]]

local STATUS = "EldoriaVisualStatus"
-- What a copy keeps below the part. Everything else (scripts, trail, attachments, welds, constraints) is removed.
local KEEP = { SpecialMesh = true, SurfaceAppearance = true, Texture = true, Decal = true }

local WeaponVisualCache = {}

local templates = {} -- [itemId] = unparented part
local seen = setmetatable({}, { __mode = "k" }) -- [Tool] = true: looked at, or waiting for its Handle
local watching = false

local function store(tool, handle)
	local itemId = tool:GetAttribute("_ItemId")
	if type(itemId) ~= "string" or templates[itemId] or not handle:IsA("BasePart") then
		return
	end
	if tool:GetAttribute(STATUS) ~= "CodeMesh" and handle:GetAttribute(STATUS) ~= "CodeMesh" then
		return
	end
	local copy = handle:Clone()
	if not copy then
		return -- not Archivable
	end
	for _, child in ipairs(copy:GetChildren()) do
		if not KEEP[child.ClassName] then
			child:Destroy()
		end
	end
	copy.Anchored = true
	copy.Massless = true
	copy.CanCollide = false
	copy.CanQuery = false -- the aim rays must not hit it
	copy.CanTouch = false
	copy.CastShadow = false
	copy.LocalTransparencyModifier = 0 -- the held spear may be hidden on this client
	templates[itemId] = copy
end

-- The Handle of a Tool may replicate after the Tool itself.
local function observe(tool)
	if seen[tool] then
		return
	end
	seen[tool] = true
	local handle = tool:FindFirstChild("Handle")
	if handle then
		store(tool, handle)
		return
	end
	local connection
	connection = tool.ChildAdded:Connect(function(child)
		if child.Name == "Handle" then
			connection:Disconnect()
			store(tool, child)
		end
	end)
end

-- The connections die with their character and player.
local function watchCharacter(character)
	local function look(child)
		if child:IsA("Tool") then
			observe(child)
		end
	end
	character.ChildAdded:Connect(look)
	for _, child in ipairs(character:GetChildren()) do
		look(child)
	end
end

local function watchPlayer(player)
	player.CharacterAdded:Connect(watchCharacter)
	if player.Character then
		watchCharacter(player.Character)
	end
end

function WeaponVisualCache.watch(players)
	if watching then
		return
	end
	watching = true
	players.PlayerAdded:Connect(watchPlayer)
	for _, player in ipairs(players:GetPlayers()) do
		watchPlayer(player)
	end
end

function WeaponVisualCache.get(itemId)
	local template = templates[itemId]
	return if template then template:Clone() else nil
end

return WeaponVisualCache
