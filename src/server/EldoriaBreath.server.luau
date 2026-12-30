--[[
	Eldoria - air and drowning (server). Ten times per second every living player character is looked at: is the head
	under terrain water, does it swim? BreathRules decides, this script spends the Energy (vendor Movement through the
	Port), hurts, and publishes character attributes: air bar and sinking for the client, footing and tiredness for the vendor
	Movement, which gives Energy back in the water only with footing and allows no sprint to the tired. No remotes.

	PlaceConfig drowning has the places: off in the hub, like fall damage. Water comes from the voxels (WaterProbe) and
	ground from a ray, not from the Humanoid state of a client-owned character. Damage goes to Humanoid:TakeDamage, so
	armour does not help and drowning is a normal death. Studio test 2026-12-30; the footing is newer and UNVERIFIED there.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
if not require(Eldoria:WaitForChild("PlaceConfig")).boot(game.PlaceId, game.GameId).drowning then
	return
end
local Rules = require(Eldoria:WaitForChild("BreathRules"))
local Port = require(script.Parent.EldoriaSurvivorCorePort)
local WaterProbe = require(script.Parent.WaterProbe)

local SAMPLE_SECONDS = 0.1

local lives = {} -- [player] = { character, state }; replaced with every character
local castParams = RaycastParams.new()
castParams.FilterType = Enum.RaycastFilterType.Exclude
castParams.RespectCanCollide = true
castParams.IgnoreWater = true

local function publish(character, name, value)
	if character:GetAttribute(name) ~= value then
		character:SetAttribute(name, value)
	end
end

local function check(player, dt)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or root == nil or humanoid.Health <= 0 then
		return
	end
	local life = lives[player]
	if life == nil or life.character ~= character then
		life = { character = character, state = Rules.new() }
		lives[player] = life
	end

	local state, position = life.state, root.Position
	local head = character:FindFirstChild("Head")
	-- The top of the head: a swimmer at the surface has only that above the water.
	local top = if head
		then head.Position + Vector3.new(0, head.Size.Y / 2, 0)
		else position + Vector3.new(0, root.Size.Y / 2 + 1, 0)
	local under = WaterProbe.submerged(top)
	local inWater = under or WaterProbe.submerged(position - Vector3.new(0, root.Size.Y / 2, 0))
	local swimming = false
	if inWater and humanoid.SeatPart == nil then
		castParams.FilterDescendantsInstances = { character }
		local reach = if state.sinking then Rules.TIRED_FOOTING_HEIGHT else Rules.FOOTING_HEIGHT
		local down = Vector3.new(0, -(root.Size.Y / 2 + humanoid.HipHeight + reach), 0)
		swimming = workspace:Raycast(position, down, castParams) == nil
	end

	local out = Rules.step(state, { dt = dt, head = under, swimming = swimming })
	local energy = nil
	if inWater then
		energy = Port.drainEnergy(player, out.cost)
	end
	local sinking = Rules.exhausted(state, inWater, energy)
	publish(character, Rules.AIR_ATTRIBUTE, Rules.shown(state))
	publish(character, Rules.SINK_ATTRIBUTE, if sinking then true else nil)
	publish(character, Rules.TIRED_ATTRIBUTE, if state.tired then true else nil)
	publish(character, Rules.FOOTING_ATTRIBUTE, if inWater and not swimming then true else nil)
	if out.damage > 0 then
		humanoid:TakeDamage(humanoid.MaxHealth * out.damage)
	end
end

Players.PlayerRemoving:Connect(function(player)
	lives[player] = nil
end)

local elapsed = 0
local warned = false
RunService.Heartbeat:Connect(function(dt)
	elapsed += dt
	if elapsed < SAMPLE_SECONDS then
		return
	end
	local step = elapsed
	elapsed = 0
	for _, player in ipairs(Players:GetPlayers()) do
		local ok, err = pcall(check, player, step)
		if not ok and not warned then
			warned = true
			warn("[Eldoria] air and drowning failed: " .. tostring(err))
		end
	end
end)
