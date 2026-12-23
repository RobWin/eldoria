--[[
	Eldoria - Studio-only solo expedition prototype, wiring only (docs/EXPEDITION-DESIGN.md 5a).
	The rules are in ExpeditionPrototypeController and ExpeditionRun. Nothing is persisted, granted or
	taken; the guard below must stay the first statement so live servers get no side effects.
]]
local RunService = game:GetService("RunService")
if not RunService:IsStudio() then
	return
end

-- The gated run slice (ExpeditionWorld) writes the same player attributes: only one of the two may run.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
if require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("ExpeditionConfig")).ENABLED == true then
	return
end
-- Neither the hub nor a realm gets the prototype pillars (a realm runs the slice itself).
if
	not require(ReplicatedStorage.Eldoria:WaitForChild("PlaceConfig")).boot(game.PlaceId, game.GameId).prototype
then
	return
end

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")

local Controller = require(script.Parent.ExpeditionPrototypeController)
local ExpeditionRun = require(script.Parent.ExpeditionRun)
local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local ExpeditionLoot = require(Eldoria:WaitForChild("ExpeditionLoot"))
local notifyRemote = Eldoria:WaitForChild("Remotes"):WaitForChild("Notify")
local getInventory = ServerStorage:WaitForChild("EldoriaGetInventory")
local inventoryChanged = ServerStorage:WaitForChild("EldoriaInventoryChanged")

local START_XZ = Vector2.new(115, 115)
local EXTRACT_XZ = Vector2.new(-30, 45)
local PROMPT_DISTANCE = 12
local MAX_SERVER_DISTANCE = PROMPT_DISTANCE + 6 -- tolerance for movement and latency
local HOLD_SECONDS = 5
local BEAM_HEIGHT = 200

-- ========================= WORLD =========================

local function groundAt(xz)
	local hit = workspace:Raycast(Vector3.new(xz.X, 200, xz.Y), Vector3.new(0, -400, 0))
	if not hit then
		warn(string.format("[Eldoria] Expedition prototype: no ground at (%d, %d), using Y 6", xz.X, xz.Y))
	end
	return Vector3.new(xz.X, if hit then hit.Position.Y else 6, xz.Y)
end

local startGround = groundAt(START_XZ)
local extractGround = groundAt(EXTRACT_XZ)

local folder = Instance.new("Folder")
folder.Name = "ExpeditionPrototype"

local function makePart(name, size, position, color)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Position = position
	part.Color = color
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = folder
	return part
end

local function makePrompt(parent, actionText, objectText, holdSeconds)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.HoldDuration = holdSeconds
	prompt.MaxActivationDistance = PROMPT_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Parent = parent
	return prompt
end

local pillar = makePart(
	"StartPillar",
	Vector3.new(3, 8, 3),
	startGround + Vector3.new(0, 4, 0),
	Color3.fromRGB(200, 170, 90)
)
local pad = makePart(
	"ExtractionPad",
	Vector3.new(14, 1, 14),
	extractGround + Vector3.new(0, 0.5, 0),
	Color3.fromRGB(60, 70, 80)
)
local beam = makePart(
	"ExtractionBeam",
	Vector3.new(3, BEAM_HEIGHT, 3),
	extractGround + Vector3.new(0, 1 + BEAM_HEIGHT / 2, 0),
	Color3.fromRGB(80, 220, 255)
)
beam.Material = Enum.Material.Neon
beam.Transparency = 0.35
beam.CanCollide = false
beam.CanTouch = false
beam.CanQuery = false
beam.CastShadow = false

local startPrompt = makePrompt(pillar, "Start expedition", "Expedition", 0)
local extractPrompt = makePrompt(pad, "Extract", "Extraction point", HOLD_SECONDS)
folder.Parent = workspace

-- ========================= CONTROLLER =========================

local controller = Controller.new({
	now = function()
		return workspace:GetServerTimeNow()
	end,
	newId = function()
		return HttpService:GenerateGUID(false)
	end,
	getInventory = function(userId)
		local player = Players:GetPlayerByUserId(userId)
		return player and getInventory:Invoke(player)
	end,
	runModule = ExpeditionRun,
	lootModule = ExpeditionLoot,
	notify = function(userId, text, color)
		local player = Players:GetPlayerByUserId(userId)
		if player then
			notifyRemote:FireClient(player, text, color)
		end
	end,
	publish = function(userId, view)
		local player = Players:GetPlayerByUserId(userId)
		if not player then
			return
		end
		player:SetAttribute("ExpeditionEndsAt", view and view.endsAt)
		player:SetAttribute("ExpeditionLoot", view and view.loot)
		player:SetAttribute("ExpeditionExtractPos", view and pad.Position)
		player:SetAttribute("ExpeditionState", view and view.state)
	end,
})

-- One 1 s loop, running only while a run is shown.
local timerThread = nil
local function ensureTimer()
	if timerThread then
		return
	end
	timerThread = task.spawn(function()
		repeat
			task.wait(1)
		until not controller:tick()
		timerThread = nil
	end)
end

-- Alive and close to the part, judged from the server's own character position.
local function canUse(player, part)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return humanoid ~= nil
		and humanoid.Health > 0
		and root ~= nil
		and (root.Position - part.Position).Magnitude <= MAX_SERVER_DISTANCE
end

-- ========================= WIRING =========================

startPrompt.Triggered:Connect(function(player)
	if canUse(player, pillar) and controller:start(player.UserId) then
		ensureTimer()
	end
end)
extractPrompt.PromptButtonHoldBegan:Connect(function(player)
	controller:holdBegan(player.UserId)
end)
extractPrompt.PromptButtonHoldEnded:Connect(function(player)
	controller:holdEnded(player.UserId)
end)
extractPrompt.Triggered:Connect(function(player)
	controller:triggered(player.UserId, canUse(player, pad))
end)

inventoryChanged.Event:Connect(function(player)
	controller:inventoryChanged(player.UserId)
end)

local function onCharacter(player, character)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid then
		humanoid.Died:Connect(function()
			controller:died(player.UserId)
		end)
	end
end

local function onPlayer(player)
	player.CharacterAdded:Connect(function(character)
		onCharacter(player, character)
	end)
	if player.Character then
		onCharacter(player, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayer, player)
end
Players.PlayerRemoving:Connect(function(player)
	controller:leave(player.UserId)
end)

script.Destroying:Once(function()
	if timerThread then
		task.cancel(timerThread)
		timerThread = nil
	end
	folder:Destroy()
end)
