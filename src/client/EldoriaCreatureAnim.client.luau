--!strict
--[[
	Eldoria – client creature animation for part-rigged enemies (RigStyle == "Parts").
	Motor6D.Transform does not replicate, so every client drives it locally from the replicated state:
	walk speed (root position delta), the server-set AttackStamp attribute and the Humanoid health.
	One RunService.PreSimulation connection writes the Transforms (the Animator also writes them).
	Joint names are the contract with the creature model (see CreaturePose.Joints). Presentation only;
	the server stays authoritative. Runtime behaviour is UNVERIFIED in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CreaturePose = require(ReplicatedStorage.Eldoria.CreaturePose)

local RIG_STYLE = "Parts"
local ATTACK_DURATION = 0.45
local WALK_RAD_PER_STUD = 2.0
local SPEED_DEADBAND = 0.5
local SPEED_MAX = 40
local SPEED_FULL_BLEND = 6
local BLEND_RATE = 8
local CULL_DISTANCE = 150
local RESOLVE_RETRY = 1

local JOINTS = CreaturePose.Joints
local JOINT_COUNT = #JOINTS

type State = {
	model: Model,
	root: BasePart?,
	humanoid: Humanoid?,
	motors: { Motor6D? },
	missing: boolean,
	retryIn: number,
	lastPos: Vector3?,
	walkPhase: number,
	moveBlend: number,
	idleTime: number,
	pose: CreaturePose.Pose,
}

local states: { State } = {}
local byModel: { [Model]: State } = {}

local function resolve(state: State)
	local model = state.model
	if not state.root then
		state.root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	end
	if not state.humanoid then
		state.humanoid = model:FindFirstChildOfClass("Humanoid")
	end
	local stillMissing = false
	for i = 1, JOINT_COUNT do
		local motor = state.motors[i]
		if motor == nil or motor.Parent == nil then
			local found = model:FindFirstChild(JOINTS[i], true)
			if found and found:IsA("Motor6D") then
				state.motors[i] = found
			else
				state.motors[i] = nil
				stillMissing = true
			end
		end
	end
	state.missing = stillMissing or state.root == nil or state.humanoid == nil
end

-- Motors may be destroyed or parentless after death (BreakJointsOnDeath); only touch live ones.
local function resetTransforms(state: State)
	for i = 1, JOINT_COUNT do
		local motor = state.motors[i]
		if motor and motor.Parent then
			motor.Transform = CFrame.identity
		end
	end
end

local function untrack(model: Model)
	local state = byModel[model]
	if not state then
		return
	end
	byModel[model] = nil
	local index = table.find(states, state)
	if index then
		table.remove(states, index)
	end
	resetTransforms(state)
end

local function track(child: Instance)
	if not child:IsA("Model") or byModel[child] then
		return
	end
	if child:GetAttribute("RigStyle") ~= RIG_STYLE then
		return
	end
	local state: State = {
		model = child,
		root = nil,
		humanoid = nil,
		motors = {},
		missing = true,
		retryIn = 0,
		lastPos = nil,
		walkPhase = 0,
		moveBlend = 0,
		idleTime = math.random() * 10,
		pose = {},
	}
	byModel[child] = state
	table.insert(states, state)
end

local function watch(child: Instance)
	if not child:IsA("Model") then
		return
	end
	if child:GetAttribute("RigStyle") == RIG_STYLE then
		track(child)
	else
		-- The server may set RigStyle after parenting; pick it up once it appears.
		local connection: RBXScriptConnection? = nil
		connection = child:GetAttributeChangedSignal("RigStyle"):Connect(function()
			if child:GetAttribute("RigStyle") == RIG_STYLE then
				if connection then
					connection:Disconnect()
				end
				track(child)
			end
		end)
	end
end

local function step(dt: number)
	if dt <= 0 then
		return
	end
	local camera = workspace.CurrentCamera
	local cameraPos = if camera then camera.CFrame.Position else nil
	local now = workspace:GetServerTimeNow()

	for index = #states, 1, -1 do
		local state = states[index]
		local model = state.model
		local humanoid = state.humanoid
		if model.Parent == nil or (humanoid and humanoid.Health <= 0) then
			byModel[model] = nil
			table.remove(states, index)
			resetTransforms(state)
			continue
		end

		if state.missing then
			state.retryIn -= dt
			if state.retryIn <= 0 then
				state.retryIn = RESOLVE_RETRY
				resolve(state)
			end
		end

		local root = state.root
		if not root or root.Parent == nil then
			continue
		end

		-- Speed from the root position delta (XZ only, deadband, clamp).
		local position = root.Position
		local last = state.lastPos
		state.lastPos = position
		local speed = 0
		if last then
			local dx, dz = position.X - last.X, position.Z - last.Z
			speed = math.sqrt(dx * dx + dz * dz) / dt
			if speed < SPEED_DEADBAND then
				speed = 0
			elseif speed > SPEED_MAX then
				speed = SPEED_MAX
			end
		end

		if cameraPos and (position - cameraPos).Magnitude > CULL_DISTANCE then
			continue
		end

		state.walkPhase += speed * dt * WALK_RAD_PER_STUD
		state.idleTime += dt
		local target = math.clamp(speed / SPEED_FULL_BLEND, 0, 1)
		state.moveBlend += (target - state.moveBlend) * math.min(1, BLEND_RATE * dt)

		local attackPhase = 0
		local stamp = model:GetAttribute("AttackStamp")
		if type(stamp) == "number" then
			local phase = (now - stamp) / ATTACK_DURATION
			if phase >= 0 and phase < 1 then
				attackPhase = phase
			end
		end

		local offsetY =
			CreaturePose.Sample(state.walkPhase, state.moveBlend, attackPhase, state.idleTime, state.pose)
		for i = 1, JOINT_COUNT do
			local motor = state.motors[i]
			if motor and motor.Parent then
				local angles = state.pose[JOINTS[i]]
				local rotation = CFrame.Angles(math.rad(angles.x), math.rad(angles.y), math.rad(angles.z))
				if i == 1 then
					motor.Transform = CFrame.new(0, offsetY, 0) * rotation
				else
					motor.Transform = rotation
				end
			end
		end
	end
end

task.spawn(function()
	local enemies = workspace:WaitForChild("Enemies", 60)
	if not enemies then
		warn("[Eldoria] Workspace.Enemies not found – creature animation disabled.")
		return
	end
	enemies.ChildAdded:Connect(watch)
	enemies.ChildRemoved:Connect(function(child)
		if child:IsA("Model") then
			untrack(child)
		end
	end)
	for _, child in ipairs(enemies:GetChildren()) do
		watch(child)
	end
	RunService.PreSimulation:Connect(step)
end)
