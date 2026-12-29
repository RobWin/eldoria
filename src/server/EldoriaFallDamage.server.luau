--[[
	Eldoria - fall damage (server). Samples every living player character 20 times per second and hurts it when a fall
	ends (FallDamageRules has the numbers, PlaceConfig fallDamage the places: off in the hub).

	Ground and water come from server raycasts, not from the Humanoid state, which the server does not see reliably for
	a client-owned character. Damage goes straight to Humanoid:TakeDamage: a dodge, a shield or armour does not
	help, and a deadly fall runs the normal Died handling. The client owns the physics of its character, so a
	cheating client can avoid the damage. Runtime behaviour is UNVERIFIED in Studio.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
if not require(Eldoria:WaitForChild("PlaceConfig")).boot(game.PlaceId, game.GameId).fallDamage then
	return
end
local RaceData = require(Eldoria:WaitForChild("RaceData"))
local Rules = require(Eldoria:WaitForChild("FallDamageRules"))
local FallDamage = require(script.Parent.FallDamage)

local SAMPLE_SECONDS = 0.05
local PROBE_DEPTH = 10 -- studs below the feet
local FOOT_BOX = Vector3.new(1.4, 0.2, 1.4) -- narrower than the body, so that a wall beside it is no ground
local REACH_BOX = Vector3.new(4, 6, 4)
local STEEP_NORMAL_Y = 0.5
local CELL = 4 -- studs, terrain voxel

local watched = {} -- [player] = { character?, connections, position?, changedAt }
local castParams = RaycastParams.new()
castParams.FilterType = Enum.RaycastFilterType.Exclude
castParams.RespectCanCollide = true
castParams.IgnoreWater = false
local reachParams = OverlapParams.new()
reachParams.FilterType = Enum.RaycastFilterType.Exclude

-- Player characters are never ground: two players falling together must not land on each other.
local function refreshFilter()
	local characters = {}
	for _, entry in pairs(watched) do
		if entry.character then
			table.insert(characters, entry.character)
		end
	end
	castParams.FilterDescendantsInstances = characters
	reachParams.FilterDescendantsInstances = characters
end

local function submerged(position)
	local low = Vector3.new(position.X // CELL * CELL, position.Y // CELL * CELL, position.Z // CELL * CELL)
	local region = Region3.new(low, low + Vector3.new(CELL, CELL, CELL))
	local liquid = workspace.Terrain:ReadVoxelChannels(region, CELL, { "LiquidOccupancy" }).LiquidOccupancy
	local filled = liquid[1][1][1]
	return filled > 0 and position.Y <= low.Y + filled * CELL
end

local function climbable(root)
	for _, part in ipairs(workspace:GetPartBoundsInBox(root.CFrame, REACH_BOX, reachParams)) do
		if part:IsA("TrussPart") then
			return true
		end
	end
	return false
end

-- Seconds the position had not changed before this sample.
local function stillFor(entry, position, now)
	local still = if entry.position then now - entry.changedAt else 0
	if position ~= entry.position then
		entry.position = position
		entry.changedAt = now
	end
	return still
end

local function sampleOf(entry, humanoid, root, now)
	local position = root.Position
	local feet = position.Y - root.Size.Y / 2 - humanoid.HipHeight
	local velocity = root.AssemblyLinearVelocity.Y
	local sample = { now = now, feet = feet, velocity = velocity, still = stillFor(entry, position, now) }
	if root.Anchored or humanoid.SeatPart ~= nil then
		sample.held = true
		return sample
	end
	local lowest = feet - Rules.CONTACT
	local down = Vector3.new(0, feet - PROBE_DEPTH - position.Y, 0)
	local hit = workspace:Raycast(position, down, castParams)
	if hit and hit.Material == Enum.Material.Water then
		sample.water = hit.Position.Y >= lowest
		hit = nil
	end
	sample.water = sample.water or submerged(position)
	if sample.water then
		return sample
	end
	if hit == nil or hit.Position.Y < lowest then
		-- The body can stand on an edge that the ray from its centre misses. In a fast fall it only passes that edge
		-- (a trim, a sill); if the edge does stop it, the next sample shows it standing there.
		local edge = workspace:Blockcast(CFrame.new(position), FOOT_BOX, down, castParams)
		if
			velocity >= -Rules.FAST
			and edge
			and edge.Material ~= Enum.Material.Water
			and edge.Position.Y >= lowest
		then
			hit = edge
		end
	end
	if hit then
		sample.ground = hit.Position.Y
		sample.steep = hit.Normal.Y < STEEP_NORMAL_Y
	end
	if hit == nil or hit.Position.Y < lowest then
		sample.climbable = climbable(root)
	end
	return sample
end

local function check(entry, now)
	local character = entry.character
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or root == nil or humanoid.Health <= 0 then
		return
	end
	local race = RaceData.Get(character:GetAttribute("RaceId")) -- written by EldoriaRaceSystem on the server
	local part = FallDamage.step(character, sampleOf(entry, humanoid, root, now), race)
	if part > 0 then
		humanoid:TakeDamage(humanoid.MaxHealth * part)
	end
end

local function setCharacter(entry, character)
	if entry.character then
		FallDamage.unwatch(entry.character)
	end
	entry.character = character
	entry.position = nil
	if character then
		FallDamage.watch(character)
	end
	refreshFilter()
end

local function onPlayer(player)
	if watched[player] or player.Parent ~= Players then
		return
	end
	local entry = {}
	watched[player] = entry
	entry.connections = {
		player.CharacterAdded:Connect(function(character)
			setCharacter(entry, character)
		end),
		player.CharacterRemoving:Connect(function(character)
			if entry.character == character then
				setCharacter(entry, nil)
			end
		end),
	}
	if player.Character then
		setCharacter(entry, player.Character)
	end
end

Players.PlayerRemoving:Connect(function(player)
	local entry = watched[player]
	watched[player] = nil
	if entry then
		for _, connection in ipairs(entry.connections) do
			connection:Disconnect()
		end
		setCharacter(entry, nil)
	end
end)
Players.PlayerAdded:Connect(onPlayer)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayer(player)
end

local elapsed = 0
local warned = false
RunService.Heartbeat:Connect(function(dt)
	elapsed += dt
	if elapsed < SAMPLE_SECONDS then
		return
	end
	elapsed = 0
	local now = os.clock()
	for _, entry in pairs(watched) do
		if entry.character then
			local ok, err = pcall(check, entry, now)
			if not ok and not warned then
				warned = true
				warn("[Eldoria] fall damage failed: " .. tostring(err))
			end
		end
	end
end)
