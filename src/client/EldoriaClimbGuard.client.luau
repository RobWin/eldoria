--[[
	Eldoria - steep ground, false ladders and falling water (this player's own character). The rules are ClimbRules.

	  slope   MaxSlopeAngle, no jump while only steep ground is under the feet, and no jump higher and higher from
	          ledges or rough rock: a sliding character could otherwise hop up any mountain side
	  rise    a jump along a wall rises no higher than one in the open
	  climb   the Climbing state only near a TrussPart; Roblox also climbs stacks of thin parts that look like a ladder
	  water   a swimmer in falling terrain water is carried down; one without Energy sinks (the server decides, see
	          BreathRules) until the bed is close, where it rests until it can swim again

	This client simulates its own character, so the rules act here and a cheating client can switch them off.
	Studio test 2026-12-30 (docs/GAME-DESIGN.md): six runs in the elf glade; phones, controllers and several players are UNVERIFIED.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local BreathRules = require(Eldoria:WaitForChild("BreathRules"))
local Rules = require(Eldoria:WaitForChild("ClimbRules"))

local State = Enum.HumanoidStateType
local SETTLE_SECONDS = 0.1 -- after the take-off; the engine writes its own speed once more when Freefall starts
local LOOK_SECONDS = 0.1 -- ladder and water; the ground is probed before every physics step
local LADDER_BOX = Vector3.new(8, 10, 8) -- wide enough to notice a ladder before the character touches it
-- On a steep face the ground under the middle of the body is this much lower than the feet.
local REACH = 2.5
local CELL = 4 -- studs, terrain voxel
local CELLS_BELOW, CELLS_ABOVE = 4, 3
local RING = {}
for index = 0, 7 do
	local angle = index * math.pi / 4
	RING[index + 1] = Vector3.new(0.9 * math.cos(angle), 0, 0.9 * math.sin(angle))
end
-- In these states a jump is no jump off the ground: out of the water, off a ladder, out of a seat.
local FREE = { [State.Swimming] = true, [State.Climbing] = true, [State.Seated] = true }

local STANDING = { [State.Running] = true, [State.RunningNoPhysics] = true, [State.Landed] = true }

local player = Players.LocalPlayer
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.RespectCanCollide = true
groundParams.IgnoreWater = true
local ladderParams = OverlapParams.new()
ladderParams.FilterType = Enum.RaycastFilterType.Exclude

local body = nil -- { humanoid, root, footing, jump, climb, falling, lookAt, rising, takeoff }

local function bodyOf(character)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or root == nil or humanoid.Health <= 0 then
		body = nil
	elseif body == nil or body.humanoid ~= humanoid or body.root ~= root then
		groundParams.FilterDescendantsInstances = { character }
		ladderParams.FilterDescendantsInstances = { character }
		humanoid.MaxSlopeAngle = Rules.MAX_SLOPE
		body = {
			humanoid = humanoid,
			root = root,
			footing = Rules.newFooting(),
			jump = true,
			climb = true,
			falling = false,
			lookAt = 0,
			rising = 0, -- seconds in the Jumping state
			takeoff = 0,
		}
	end
	return body
end

local function allow(state, key, humanoidState, allowed)
	if state[key] ~= allowed then
		state[key] = allowed
		state.humanoid:SetStateEnabled(humanoidState, allowed)
	end
end

-- Returns the height of the feet, the ground under the middle, the ground around it, and the highest ground found.
local function groundUnder(state)
	local position = state.root.Position
	local legs = state.root.Size.Y / 2 + state.humanoid.HipHeight
	local down = Vector3.new(0, -(legs + REACH), 0)
	local highest = -math.huge
	local function probe(origin)
		local hit = workspace:Raycast(origin, down, groundParams)
		if hit == nil then
			return false
		end
		highest = math.max(highest, hit.Position.Y)
		return { up = hit.Normal.Y, height = hit.Position.Y }
	end
	local centre, ring = probe(position), {}
	for index, offset in ipairs(RING) do
		ring[index] = probe(position + offset)
	end
	return position.Y - legs, centre, ring, highest
end

local function ladderNear(root)
	for _, part in ipairs(workspace:GetPartBoundsInBox(root.CFrame, LADDER_BOX, ladderParams)) do
		if part:IsA("TrussPart") then
			return true
		end
	end
	return false
end

local function inFallingWater(position)
	local x, y, z = position.X // CELL - 1, position.Y // CELL - CELLS_BELOW, position.Z // CELL - 1
	local height = CELLS_BELOW + 1 + CELLS_ABOVE
	local low = Vector3.new(x * CELL, y * CELL, z * CELL)
	local region = Region3.new(low, low + Vector3.new(3 * CELL, height * CELL, 3 * CELL))
	local read = workspace.Terrain:ReadVoxelChannels(region, CELL, { "LiquidOccupancy", "SolidOccupancy" })
	local own, around = nil, {}
	for ix = 1, 3 do
		for iz = 1, 3 do
			local column = {}
			for iy = 1, height do
				column[iy] = {
					low = (y + iy - 1) * CELL,
					water = read.LiquidOccupancy[ix][iy][iz],
					solid = read.SolidOccupancy[ix][iy][iz],
				}
			end
			if ix == 2 and iz == 2 then
				own = column
			else
				table.insert(around, column)
			end
		end
	end
	return Rules.fallingWater({ own = own, around = around }, position.Y)
end

local function limitRise(state, doing, dt)
	local settling = doing == State.Freefall
		and state.takeoff > 0
		and state.rising <= Rules.TAKEOFF_SECONDS + SETTLE_SECONDS
	if doing ~= State.Jumping and not settling then
		state.rising, state.takeoff = 0, 0
		return
	end
	local velocity = state.root.AssemblyLinearVelocity
	if state.takeoff > 0 then -- the time starts with the first frame that rises, also at a low frame rate
		state.rising += dt
	end
	local limit = Rules.riseLimit(state.takeoff, state.rising, workspace.Gravity, dt)
	if limit == nil then
		state.takeoff = math.max(state.takeoff, velocity.Y)
		return
	end
	if velocity.Y > limit then
		state.root.AssemblyLinearVelocity = Vector3.new(velocity.X, limit, velocity.Z)
	end
	if doing == State.Jumping then
		state.humanoid:ChangeState(State.Freefall) -- otherwise the engine pushes on
	end
end

local connection = RunService.PreSimulation:Connect(function(dt)
	local state = bodyOf(player.Character)
	if state == nil then
		return
	end
	local now, doing = os.clock(), state.humanoid:GetState()
	if now >= state.lookAt then
		state.lookAt = now + LOOK_SECONDS
		allow(state, "climb", State.Climbing, ladderNear(state.root))
		state.falling = doing == State.Swimming and inFallingWater(state.root.Position)
	end
	local feet, centre, ring, ground = groundUnder(state)
	if FREE[doing] then
		Rules.stand(state.footing, feet)
		allow(state, "jump", State.Jumping, true)
	else
		local sample =
			{ dt = dt, standing = STANDING[doing] == true, feet = feet, centre = centre, ring = ring }
		allow(state, "jump", State.Jumping, Rules.mayJump(state.footing, sample))
	end
	limitRise(state, doing, dt)
	if doing ~= State.Swimming then
		return
	end
	local speed = nil
	if state.falling then
		speed = Rules.CARRY_SPEED
	elseif
		feet - ground > BreathRules.REST_HEIGHT
		and player.Character:GetAttribute(BreathRules.SINK_ATTRIBUTE) == true
	then
		speed = BreathRules.SINK_SPEED
	end
	local velocity = state.root.AssemblyLinearVelocity
	if speed ~= nil and velocity.Y > -speed then
		state.root.AssemblyLinearVelocity = Vector3.new(velocity.X, -speed, velocity.Z)
	end
end)

script.Destroying:Once(function()
	connection:Disconnect()
end)
