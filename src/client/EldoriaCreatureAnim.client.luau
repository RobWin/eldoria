--!strict
--[[
	Eldoria – client creature animation for enemies with a RigStyle attribute.
	  "Parts": part-rigged creatures; Motor6Ds named as in the CreaturePose joint list of the model's
	           RigKind attribute ("Biped" = Goblin 13 joints, default; "Quad" = 12 joints; unknown -> Biped),
	           driven from walk speed (root position delta), the server-set AttackStamp attribute and
	           Humanoid health. Missing joints are skipped.
	  "Body":  CreatureFactory enemies; one Motor6D "Root" (HumanoidRootPart -> Body) driven by the
	           universal attack cue CreatureCue (AttackStamp, AttackWindup, AttackArchetype) composed with
	           CreatureMotion idle, walk, hit flinch and death topple into one Transform write per frame;
	           a dead "Body" creature stays tracked and down until the model is removed.
	Motor6D.Transform does not replicate, so every client drives it locally from the replicated state.
	One RunService.PreSimulation connection writes the Transforms (the Animator also writes them).
	Presentation only; the server stays authoritative. Runtime behaviour is UNVERIFIED in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CreaturePose = require(ReplicatedStorage.Eldoria.CreaturePose)
local CreatureCue = require(ReplicatedStorage.Eldoria.CreatureCue)
local CreatureMotion = require(ReplicatedStorage.Eldoria.CreatureMotion)

local RIG_PARTS = "Parts"
local RIG_BODY = "Body"
-- Swing length per RigKind comes from CreaturePose.AttackDuration(kind, AttackWindup), so the swing
-- does not end before the hit lands; without an AttackWindup attribute the kind minimum is used.
local WALK_RAD_PER_STUD = 2.0
local SPEED_DEADBAND = 0.5
local SPEED_MAX = 40
local SPEED_FULL_BLEND = 6
local BLEND_RATE = 8
local CULL_DISTANCE = 150
local RESOLVE_RETRY = 1
local JOINT_BACKOFF_MAX = 8 -- seconds; joint-name lookups back off 1, 2, 4, 8 s and then hold at 8 s
local BODY_JOINT = "Root"

type State = {
	model: Model,
	style: string,
	kind: string,
	joints: { string },
	jointBackoff: number,
	jointSkip: number,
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
	motion: CreatureMotion.State,
	motionKind: string,
	motionOut: CreatureMotion.Cue,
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
		local joints = state.joints
		-- Back off only the joint-name lookups, and only once root and humanoid exist (late
		-- streaming); never a permanent stop.
		local ready = state.root ~= nil and state.humanoid ~= nil
		if ready and state.jointSkip > 0 then
			state.jointSkip -= 1
			stillMissing = true
		else
			local failed = false
			for i = 1, #joints do
				local motor = state.motors[i]
				if motor == nil or motor.Parent == nil then
					local found = model:FindFirstChild(joints[i], true)
					if found and found:IsA("Motor6D") then
						state.motors[i] = found
					else
						state.motors[i] = nil
						failed = true
					end
				end
			end
			if failed then
				stillMissing = true
				if ready then
					state.jointSkip = math.floor(state.jointBackoff / RESOLVE_RETRY) - 1
					state.jointBackoff = math.min(JOINT_BACKOFF_MAX, state.jointBackoff * 2)
				end
			else
				state.jointBackoff = RESOLVE_RETRY
				state.jointSkip = 0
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
	for i = 1, #state.joints do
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
	-- RigKind is read once per model; missing or unknown means Biped.
	local rigKind = child:GetAttribute("RigKind")
	local kind = if rigKind == "Quad" then "Quad" else "Biped"
	local state: State = {
		model = child,
		style = style :: string,
		kind = kind,
		joints = CreaturePose.JointsFor(kind),
		jointBackoff = RESOLVE_RETRY,
		jointSkip = 0,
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
		motion = CreatureMotion.NewState(math.random() * 10),
		motionKind = CreatureMotion.KindFor(
			child:GetAttribute("EnemyType"),
			child:GetAttribute("AttackArchetype")
		),
		motionOut = { x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0 },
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

-- "Body" rig: idle, walk, hit and death (CreatureMotion) composed with the attack cue (CreatureCue)
-- into exactly one Root.Transform write per frame. A dead creature stays tracked until it is removed.
local function stepBody(state: State, root: BasePart, cameraPos: Vector3?, now: number, dt: number)
	local motor = state.bodyMotor
	if not motor or motor.Parent == nil then
		state.posed = false
		state.missing = true -- re-resolve lazily on the next retry
		return
	end
	-- Speed from the root position delta (XZ only); tracked even while culled so there is no spike.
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
	-- Culled creatures go back to the rest pose instead of freezing mid-motion.
	if cameraPos and (position - cameraPos).Magnitude > CULL_DISTANCE then
		if state.posed then
			resetTransforms(state)
		end
		return
	end
	local model = state.model
	local humanoid = state.humanoid
	local health = if humanoid then humanoid.Health else nil
	local attackCue: CreatureCue.Cue? = nil
	local stamp = model:GetAttribute("AttackStamp")
	local windup = model:GetAttribute("AttackWindup")
	if type(stamp) == "number" then
		local elapsed = now - stamp
		if elapsed >= 0 and elapsed < CreatureCue.Duration(windup) then
			attackCue = CreatureCue.Sample(model:GetAttribute("AttackArchetype"), elapsed, windup, state.cue)
		end
	end
	local c =
		CreatureMotion.Step(state.motion, state.motionKind, dt, speed, health, attackCue, state.motionOut)
	motor.Transform = CFrame.new(c.x, c.y, c.z)
		* CFrame.Angles(math.rad(c.rx), math.rad(c.ry), math.rad(c.rz))
	state.posed = true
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
		local duration = CreaturePose.AttackDuration(state.kind, model:GetAttribute("AttackWindup"))
		local phase = (now - stamp) / duration
		if phase >= 0 and phase < 1 then
			attackPhase = phase
		end
	end

	local offsetY = CreaturePose.SampleKind(
		state.kind,
		state.walkPhase,
		state.moveBlend,
		attackPhase,
		state.idleTime,
		state.pose
	)
	local joints = state.joints
	for i = 1, #joints do
		local motor = state.motors[i]
		local angles = state.pose[joints[i]]
		if motor and motor.Parent and angles then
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
		local dead = humanoid ~= nil and humanoid.Health <= 0
		-- "Body" rigs keep the dead state tracked (death topple) until the model is removed.
		if model.Parent == nil or (dead and state.style ~= RIG_BODY) then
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
			stepBody(state, root, cameraPos, now, dt)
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
