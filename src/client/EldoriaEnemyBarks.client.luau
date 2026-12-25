--[[
	Eldoria - what enemies say, above their heads (client presentation only, read-only, no remotes). The server sets
	the model attributes Voice, Bark and BarkStamp (EnemyHost, ADR 0026); the words are in Loc. A bark tells the player
	what the enemy is about to do, so it is part of the fairness of a fight. Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Loc = require(Eldoria:WaitForChild("Loc"))

local SHOW_SECONDS = 2.5
local MAX_STUDS = 70
local MAX_VARIANTS = 4

local player = Players.LocalPlayer
local random = Random.new()

local function line(voice, bark)
	local keys = {}
	for variant = 1, MAX_VARIANTS do
		local key = "enemy." .. tostring(voice) .. "." .. tostring(bark) .. variant
		if Loc.CATALOG[key] then
			table.insert(keys, key)
		end
	end
	return if #keys > 0 then Loc.format(keys[random:NextInteger(1, #keys)], nil, player.LocaleId) else nil
end

local function show(model)
	local root = model:FindFirstChild("HumanoidRootPart")
	local text = line(model:GetAttribute("Voice"), model:GetAttribute("Bark"))
	if not root or not text then
		return
	end
	local old = root:FindFirstChild("EnemyBark")
	if old then
		old:Destroy()
	end
	local bubble = Instance.new("BillboardGui")
	bubble.Name = "EnemyBark"
	bubble.Size = UDim2.fromOffset(240, 34)
	bubble.StudsOffset = Vector3.new(0, root.Size.Y + 5, 0) -- above name and health bar
	bubble.MaxDistance = MAX_STUDS
	bubble.AlwaysOnTop = false
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 16
	label.TextWrapped = true
	label.TextColor3 = Color3.fromRGB(255, 244, 214)
	label.TextStrokeTransparency = 0.35
	label.Text = text
	label.Parent = bubble
	bubble.Parent = root
	task.delay(SHOW_SECONDS, bubble.Destroy, bubble)
end

local enemies = workspace:WaitForChild("Enemies", 60)
if not enemies then
	warn("[Eldoria] Workspace.Enemies not found - enemies stay silent.")
	return
end

local function watch(model)
	-- The connection ends with the model.
	model:GetAttributeChangedSignal("BarkStamp"):Connect(function()
		show(model)
	end)
end
enemies.ChildAdded:Connect(watch)
for _, model in enemies:GetChildren() do
	watch(model)
end
