--[[
	Eldoria – audio composition root (client presentation only). Owns all audio instances through SoundPlayer and
	SoundBackend, and turns state the server already publishes into sound: run attributes, enemy attack and
	death, chest lids, weather, time of day, combat results and the movement of the own character. Hits, blocks, the
	cries and grunts of a hit, swings and bow shots arrive through SoundHub from their own scripts.
	Fires no remote. Runtime behaviour is UNVERIFIED in Studio.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local DefinitionRegistry = require(Eldoria:WaitForChild("DefinitionRegistry"))
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local SoundDefs = require(Eldoria:WaitForChild("SoundDefs"))
local SoundDirector = require(Eldoria:WaitForChild("SoundDirector"))
local WeatherDefs = require(Eldoria:WaitForChild("WeatherDefs"))
local MouthMotion = require(Eldoria:WaitForChild("MouthMotion"))
local MouthTracks = require(Eldoria:WaitForChild("MouthTracks"))
local HitFeedback = require(Eldoria:WaitForChild("HitFeedback"))
local MouthView = require(script.Parent:WaitForChild("MouthView"))
local ShotLead = require(script.Parent:WaitForChild("ShotLead"))
local SoundBackend = require(script.Parent:WaitForChild("SoundBackend"))
local SoundHub = require(script.Parent:WaitForChild("SoundHub"))
local SoundPlayer = require(script.Parent:WaitForChild("SoundPlayer"))

local SCENE_SECONDS = 1
local BODY_SECONDS = 0.1 -- sample time of the own character's movement
local THREAT_STUDS = 60
local IDLE_STUDS = 70
local CLASH_STUDS = 14

local cues, problems = SoundDefs.build(DefinitionRegistry)
if cues == nil then
	warn("[Eldoria] Sound content invalid, audio not started", problems[1] and problems[1].message)
	return
end

local player = Players.LocalPlayer
local role = PlaceConfig.role(game.PlaceId, game.GameId)
local random = Random.new()
-- The own character moves its mouth with its voice (docs/MOUTH-MOVEMENT.md).
local mouth = MouthMotion.driver(MouthTracks.of, function(shape)
	MouthView.show(player.Character, shape)
end)
local backend = SoundBackend.start(cues, mouth.listen)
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

connect(RunService.PreRender, mouth.step)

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
local lastTaunt = nil
local tauntFor = nil -- os.clock() of the own kill that still waits for its taunt
local attackedAt = setmetatable({}, { __mode = "k" }) -- [enemy] = os.clock() of its last attack start

local function voice(enemy, kind)
	local name = SoundDefs.ENEMY_VOICES[enemy:GetAttribute("EnemyType")]
	return if name then name .. kind else ""
end

local function distanceTo(enemy)
	local at, own = rootPosition(enemy), rootPosition(player.Character)
	return if at and own then (at - own).Magnitude else math.huge
end

local function livingEnemies(studs)
	local result = {}
	local folder = workspace:FindFirstChild("Enemies")
	for _, enemy in ipairs(folder and folder:GetChildren() or {}) do
		if not enemy:GetAttribute("Dead") and distanceTo(enemy) <= studs then
			table.insert(result, enemy)
		end
	end
	return result
end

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
		local at = rootPosition(enemy)
		if at == nil then
			return
		end
		attackedAt[enemy] = os.clock()
		if distanceTo(enemy) <= THREAT_STUDS then
			lastThreat = os.clock()
		end
		sounds:play("enemyAttack", at)
		sounds:play(voice(enemy, "Attack"), at)
	end)
	enemy:GetAttributeChangedSignal("Dead"):Connect(function()
		local ownKill = enemy:GetAttribute("LastDamagerUserId") == player.UserId
		sounds:play(voice(enemy, "Death"), rootPosition(enemy), if ownKill then SoundDefs.OWN_RANGE else nil)
		local chance =
			SoundDirector.tauntChance(enemy:GetAttribute("Rank"), enemy:GetAttribute("CampCleared"))
		if ownKill and random:NextNumber() < chance then
			tauntFor = os.clock()
		end
	end)
end)

-- Runs with the scene loop: speaks once the fight is over.
local function stepTaunt()
	if tauntFor == nil then
		return
	end
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		tauntFor = nil
		return
	end
	local now = os.clock()
	local step = SoundDirector.tauntStep(now, tauntFor, lastThreat, #livingEnemies(THREAT_STUDS), lastTaunt)
	if step == "wait" then
		return
	end
	tauntFor = nil
	if step == "speak" then
		local cue = SoundDirector.tauntCue(
			player.Character:GetAttribute("RaceId"),
			player.LocaleId,
			function(id)
				return #cues[id].ids > 0
			end
		)
		if sounds:play(cue) then
			lastTaunt = now
		end
	end
end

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

-- ---------- combat results ----------
task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("SurvivorCoreRemotes", 30)
	local result = remotes and remotes:WaitForChild("CombatResult", 30)
	if result == nil then
		return
	end
	connect(result.OnClientEvent, function(payload)
		if type(payload) ~= "table" or payload.ok ~= true then
			return
		end
		-- Blocked or dodged: no hit sound (EldoriaHitFeedback plays the sound of a block).
		local landed = HitFeedback.attackerView(payload) == "hit"
		if payload.source == "bow" and type(payload.path) == "table" then
			if landed or payload.hit ~= true then
				-- The server decided at the release; the sound waits for the visible arrow.
				task.delay(ShotLead.wait(payload), function()
					sounds:play("arrowHit", payload.path[#payload.path], SoundDefs.OWN_RANGE)
				end)
			end
		elseif payload.source == "melee" and landed then
			for _, enemy in ipairs(livingEnemies(CLASH_STUDS)) do
				local armed = enemy:GetAttribute("WeaponSwing") ~= nil
				if SoundDirector.clashes(armed, os.clock(), attackedAt[enemy]) then
					sounds:play("weaponClash", rootPosition(enemy))
					break
				end
			end
		end
	end)
end)

-- ---------- own character ----------
local running = true

local function onCharacter(character)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if humanoid == nil or root == nil then
		return
	end
	-- These connections end with the character.
	humanoid.StateChanged:Connect(function(_, state)
		if state == Enum.HumanoidStateType.Jumping then
			sounds:play("heroJump")
		end
	end)
	local rolls = character:GetAttribute("EldoriaDodgeSeq") or 0
	character:GetAttributeChangedSignal("EldoriaDodgeSeq"):Connect(function()
		local count = character:GetAttribute("EldoriaDodgeSeq") or 0
		if count > rolls then
			sounds:play("heroRoll")
		end
		rolls = count
	end)

	local lastSpeed, lastFall = 0, 0
	while running and character.Parent ~= nil and humanoid.Health > 0 do
		local velocity = root.AssemblyLinearVelocity
		local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
		local grounded = humanoid.FloorMaterial ~= Enum.Material.Air
		local pushing = humanoid.MoveDirection.Magnitude > 0.5
		if
			SoundDirector.bumped(lastSpeed, speed, pushing, grounded)
			or (grounded and lastFall >= SoundDirector.HARD_FALL)
		then
			sounds:play("heroBump")
		end
		lastSpeed = speed
		lastFall = if grounded then 0 else -velocity.Y
		task.wait(BODY_SECONDS)
	end
end
connect(player.CharacterAdded, onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end

-- ---------- music, ambience and nature ----------
local function playSpot(spot)
	if spot.id == "enemyIdle" then
		local enemies = livingEnemies(IDLE_STUDS)
		if #enemies > 0 then
			local enemy = enemies[random:NextInteger(1, #enemies)]
			sounds:play(voice(enemy, "Idle"), rootPosition(enemy))
		end
		return
	end
	local own = rootPosition(player.Character)
	if own == nil then
		return
	end
	local angle = random:NextNumber(0, 2 * math.pi)
	local distance = random:NextNumber(spot.distance[1], spot.distance[2])
	local offset = Vector3.new(math.cos(angle) * distance, spot.height, math.sin(angle) * distance)
	sounds:play(spot.id, own + offset)
end

local dueSpots = SoundDirector.newSpots(function()
	return random:NextNumber()
end)
task.spawn(function()
	while running do
		local weatherState = Eldoria:FindFirstChild(WeatherDefs.STATE_INSTANCE)
		local scene = {
			role = role,
			-- The sunny sample mood (player attribute) is dry: no rain or storm loop, no thunder.
			weather = SoundDirector.perceivedWeather(
				weatherState and weatherState:GetAttribute(WeatherDefs.ATTR.state),
				player:GetAttribute("EldoriaSampleMood") == true
			),
			clock = Lighting.ClockTime,
		}
		sounds:loop("music", SoundDirector.music(scene))
		sounds:loop("ambience", SoundDirector.ambience(scene))
		sounds:loop("wind", SoundDirector.wind(scene))
		for _, spot in ipairs(dueSpots(os.clock(), scene)) do
			playSpot(spot)
		end
		stepTaunt()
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
