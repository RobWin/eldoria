--!strict
--[[
	Eldoria – client creature animation for enemies with a RigStyle attribute.
	  "Parts": part-rigged creatures (Goblin); 13 Motor6Ds named as in CreaturePose.Joints, driven from
	           walk speed (root position delta), the server-set AttackStamp attribute and Humanoid health.
	  "Body":  CreatureFactory enemies; one Motor6D "Root" (HumanoidRootPart -> Body) driven by the
	           universal attack cue CreatureCue from AttackStamp, AttackWindup and AttackArchetype.
	Motor6D.Transform does not replicate, so every client drives it locally from the replicated state.
	One RunService.PreSimulation connection writes the Transforms (the Animator also writes them).
	Presentation only; the server stays authoritative. Runtime behaviour is UNVERIFIED in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CreaturePose = require(ReplicatedStorage.Eldoria.CreaturePose)
local CreatureCue = require(ReplicatedStorage.Eldoria.CreatureCue)

local RIG_PARTS = "Parts"
local RIG_BODY = "Body"
-- Goblin swing length: max(ATTACK_MIN_DURATION, AttackWindup + ATTACK_AFTER_WINDUP), so the swing
-- does not end before the hit lands; without an AttackWindup attribute the minimum is used.
local ATTACK_MIN_DURATION = 0.45
local ATTACK_AFTER_WINDUP = 0.42
local WALK_RAD_PER_STUD = 2.0
local SPEED_DEADBAND = 0.5
local SPEED_MAX = 40
local SPEED_FULL_BLEND = 6
local BLEND_RATE = 8
local CULL_DISTANCE = 150
local RESOLVE_RETRY = 1
local BODY_JOINT = "Root"

local JOINTS = CreaturePose.Joints
local JOINT_COUNT = #JOINTS

type State = {
	model: Model,
	style: string,
	root: BasePart?,
	humanoid: Humanoid?,
	motors: { Motor6D? },
	bodyMotor: Motor6D?,
	posed: boolean,
	cue: CreatureCue.Cue,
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

local function isTrackedStyle(style: any): boolean
	return style == RIG_PARTS or style == RIG_BODY
end

local function resolveBodyMotor(state: State): boolean
	local motor = state.bodyMotor
	if motor and motor.Parent then
		return true
	end
	state.bodyMotor = nil
	local body = state.model:FindFirstChild("Body")
	local found = body and body:FindFirstChild(BODY_JOINT)
	if found and found:IsA("Motor6D") then
		state.bodyMotor = found
		return true
	end
	return false
end

local function resolve(state: State)
	local model = state.model
	if not state.root then
		state.root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	end
	if not state.humanoid then
		state.humanoid = model:FindFirstChildOfClass("Humanoid")
	end
	local stillMissing = false
	if state.style == RIG_BODY then
		stillMissing = not resolveBodyMotor(state)
	else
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
	end
	state.missing = stillMissing or state.root == nil or state.humanoid == nil
end

-- Motors may be destroyed or parentless after death (BreakJointsOnDeath); only touch live ones.
local function resetTransforms(state: State)
	if state.style == RIG_BODY then
		local motor = state.bodyMotor
		if motor and motor.Parent then
			motor.Transform = CFrame.identity
		end
		state.posed = false
		return
	end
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
	local style = child:GetAttribute("RigStyle")
	if not isTrackedStyle(style) then
		return
	end
	local state: State = {
		model = child,
		style = style :: string,
		root = nil,
		humanoid = nil,
		motors = {},
		bodyMotor = nil,
		posed = false,
		cue = { x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0 },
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
	if isTrackedStyle(child:GetAttribute("RigStyle")) then
		track(child)
	else
		-- The server may set RigStyle after parenting; pick it up once it appears.
		local connection: RBXScriptConnection? = nil
		connection = child:GetAttributeChangedSignal("RigStyle"):Connect(function()
			if isTrackedStyle(child:GetAttribute("RigStyle")) then
				if connection then
					connection:Disconnect()
				end
				track(child)
			end
		end)
	end
end

-- "Body" rig: the universal attack cue on the single Root joint; identity outside the cue.
local function stepBody(state: State, root: BasePart, cameraPos: Vector3?, now: number)
	local motor = state.bodyMotor
	if not motor or motor.Parent == nil then
		state.posed = false
		state.missing = true -- re-resolve lazily on the next retry
		return
	end
	-- Culled creatures go back to the rest pose instead of freezing mid-cue.
	if cameraPos and (root.Position - cameraPos).Magnitude > CULL_DISTANCE then
		if state.posed then
			resetTransforms(state)
		end
		return
	end
	local model = state.model
	local stamp = model:GetAttribute("AttackStamp")
	local windup = model:GetAttribute("AttackWindup")
	if type(stamp) == "number" then
		local elapsed = now - stamp
		if elapsed >= 0 and elapsed < CreatureCue.Duration(windup) then
			local c = CreatureCue.Sample(model:GetAttribute("AttackArchetype"), elapsed, windup, state.cue)
			motor.Transform = CFrame.new(c.x, c.y, c.z)
				* CFrame.Angles(math.rad(c.rx), math.rad(c.ry), math.rad(c.rz))
			state.posed = true
			return
		end
	end
	if state.posed then
		resetTransforms(state)
	end
end

-- "Parts" rig (Goblin): walk, idle and the attack swing on the CreaturePose joints.
local function stepParts(state: State, root: BasePart, cameraPos: Vector3?, now: number, dt: number)
	local model = state.model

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
		return
	end

	state.walkPhase += speed * dt * WALK_RAD_PER_STUD
	state.idleTime += dt
	local target = math.clamp(speed / SPEED_FULL_BLEND, 0, 1)
	state.moveBlend += (target - state.moveBlend) * math.min(1, BLEND_RATE * dt)

	local attackPhase = 0
	local stamp = model:GetAttribute("AttackStamp")
	if type(stamp) == "number" then
		local windup = model:GetAttribute("AttackWindup")
		local duration = ATTACK_MIN_DURATION
		if type(windup) == "number" and windup == windup then
			duration = math.max(ATTACK_MIN_DURATION, windup + ATTACK_AFTER_WINDUP)
		end
		local phase = (now - stamp) / duration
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

		if state.style == RIG_BODY then
			stepBody(state, root, cameraPos, now)
		else
			stepParts(state, root, cameraPos, now, dt)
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
