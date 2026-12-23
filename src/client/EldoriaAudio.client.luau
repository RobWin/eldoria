--[[
	Eldoria – audio composition root (client presentation only). Owns all audio instances through SoundPlayer and
	SoundBackend, and turns state the server already publishes into sound: run attributes, enemy AttackStamp, chest
	lids, weather, time of day. Hits, swings and bow shots arrive through SoundHub from their own scripts.
	Fires no remote. Runtime behaviour is UNVERIFIED in Studio.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DefinitionRegistry = require(Eldoria:WaitForChild("DefinitionRegistry"))
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local SoundDefs = require(Eldoria:WaitForChild("SoundDefs"))
local SoundDirector = require(Eldoria:WaitForChild("SoundDirector"))
local WeatherDefs = require(Eldoria:WaitForChild("WeatherDefs"))
local SoundBackend = require(script.Parent:WaitForChild("SoundBackend"))
local SoundHub = require(script.Parent:WaitForChild("SoundHub"))
local SoundPlayer = require(script.Parent:WaitForChild("SoundPlayer"))

local SCENE_SECONDS = 1
local THREAT_STUDS = 60

local cues, problems = SoundDefs.build(DefinitionRegistry)
if cues == nil then
	warn("[Eldoria] Sound content invalid, audio not started", problems[1] and problems[1].message)
	return
end

local player = Players.LocalPlayer
local role = PlaceConfig.role(game.PlaceId, game.GameId)
local random = Random.new()
local backend = SoundBackend.start()
local sounds = SoundPlayer.new({
	cues = cues,
	buses = SoundDefs.BUSES,
	pick = SoundDirector.pick,
	now = os.clock,
	random = function()
		return random:NextNumber()
	end,
	spawn = backend.spawn,
})
SoundHub.install(sounds)

local connections = {}
local function connect(signal, handler)
	table.insert(connections, signal:Connect(handler))
end

local function rootPosition(model)
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return root and root.Position
end

-- ---------- extraction run ----------
local function runView()
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local state = player:GetAttribute("ExpeditionState")
	return {
		running = state == "Deployed" or state == "Extracting",
		channelling = player:GetAttribute("ExpeditionChannelEndsAt") ~= nil,
		alive = humanoid ~= nil and humanoid.Health > 0,
	}
end
local view = runView()
local runDirty = false
-- The server writes several attributes per change: compare once, after all of them arrived.
local function onRunChanged()
	if runDirty then
		return
	end
	runDirty = true
	task.delay(0.1, function()
		runDirty = false
		local nextView = runView()
		local cue = SoundDirector.runCue(view, nextView)
		view = nextView
		if cue then
			sounds:play(cue)
		end
	end)
end
connect(player:GetAttributeChangedSignal("ExpeditionState"), onRunChanged)
connect(player:GetAttributeChangedSignal("ExpeditionChannelEndsAt"), onRunChanged)

-- ---------- enemies and chests ----------
local lastThreat = nil

-- Runs handler(child, connect) for present and future children; connections end with the child.
local function eachChild(folderName, handler)
	task.spawn(function()
		local folder = workspace:WaitForChild(folderName, 60)
		if folder == nil then
			return -- the hub has neither enemies nor loot chests
		end
		connect(folder.ChildAdded, handler)
		for _, child in ipairs(folder:GetChildren()) do
			handler(child)
		end
	end)
end

eachChild("Enemies", function(enemy)
	enemy:GetAttributeChangedSignal("AttackStamp"):Connect(function()
		local at, own = rootPosition(enemy), rootPosition(player.Character)
		if at == nil then
			return
		end
		if own ~= nil and (at - own).Magnitude <= THREAT_STUDS then
			lastThreat = os.clock()
		end
		sounds:play("enemyAttack", at)
	end)
end)

-- The server only moves the lid (chests publish no attributes): a tilted lid is an open chest.
eachChild("LootChests", function(chest)
	task.spawn(function()
		local body, lid = chest:WaitForChild("Body", 10), chest:WaitForChild("Lid", 10)
		if body == nil or lid == nil then
			return
		end
		local function isOpen()
			return lid.CFrame.UpVector:Dot(body.CFrame.UpVector) < 0.9
		end
		local open = isOpen()
		lid:GetPropertyChangedSignal("CFrame"):Connect(function()
			local was = open
			open = isOpen()
			if open and not was then
				sounds:play("chestOpen", body.Position)
			end
		end)
	end)
end)

-- ---------- music and ambience ----------
local running = true
task.spawn(function()
	while running do
		local weatherState = Eldoria:FindFirstChild(WeatherDefs.STATE_INSTANCE)
		local scene = {
			role = role,
			now = os.clock(),
			lastThreat = lastThreat,
			weather = weatherState and weatherState:GetAttribute(WeatherDefs.ATTR.state),
			clock = Lighting.ClockTime,
		}
		sounds:loop("music", SoundDirector.music(scene))
		sounds:loop("ambience", SoundDirector.ambience(scene))
		task.wait(SCENE_SECONDS)
	end
end)

script.Destroying:Once(function()
	running = false
	SoundHub.install(nil)
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	sounds:stop()
	backend.stop()
end)
