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
	           Armed humanoids also swing the weapon arm: Motor6Ds "WeaponArm" (shoulder) and "WeaponWrist"
	           (item weapon in the fist), angles from CreatureCue.SampleArm, one write each per frame.
	Both show the move of the enemy (AttackMove: CreatureMoves); wind-up and move are read once, when the stamp changes.
	A new EldoriaReaction (Studio-only prototype) adds a HitImpulse flinch on torso and head ("Parts": Waist, Quad: Root,
	and Neck; "Body": into the Root write); it never changes the pose kept for the blows.
	AttackCancelStamp (Mobs.interrupt) at or after the stamp ends the blow; its pose fades out.
	Motor6D.Transform does not replicate, so every client drives it locally from the replicated state.
	One RunService.PreSimulation connection writes the Transforms (the Animator also writes them).
	Presentation only; the server stays authoritative. Runtime behaviour is UNVERIFIED in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CreaturePose = require(ReplicatedStorage.Eldoria.CreaturePose)
local CreatureCue = require(ReplicatedStorage.Eldoria.CreatureCue)
local CreatureMotion = require(ReplicatedStorage.Eldoria.CreatureMotion)
local CreatureMoves = require(ReplicatedStorage.Eldoria.CreatureMoves)
local HitReaction = require(ReplicatedStorage.Eldoria.HitReaction)
local HitImpulse = require(ReplicatedStorage.Eldoria.HitImpulse)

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
local ARM_JOINT = "WeaponArm"
local WRIST_JOINT = "WeaponWrist"
local SWING_ATTRIBUTE = "WeaponSwing" -- set by the server only for an item weapon on WeaponWrist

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
	armMotor: Motor6D?,
	wristMotor: Motor6D?,
	restElevation: number,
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
	reaction: any, -- the EldoriaReaction text looked at last
	impulse: HitImpulse.State,
	-- The blow it shows, as it was when AttackStamp changed, and what was shown just before (CreatureMoves.Mix).
	stamp: number?,
	cancelled: boolean, -- this blow was broken off (AttackCancelStamp)
	stampSeen: number,
	windup: any,
	move: any,
	arm: { [string]: number },
	fromCue: { [string]: number },
	fromArm: { [string]: number },
	fromPose: CreaturePose.Pose,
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

local function liveMotor(motor: Motor6D?): Motor6D?
	return if motor and motor.Parent then motor else nil
end

local function findMotor(model: Model, name: string): Motor6D?
	local found = model:FindFirstChild(name, true)
	return if found and found:IsA("Motor6D") then found else nil
end

-- Optional joints of armed humanoids. They may replicate later than Root, so a missing one is looked up again with
-- the same backoff as the Parts joints; it never blocks the body cue. Returns whether nothing is left to look up.
local function resolveArmMotors(state: State): boolean
	local model = state.model
	state.armMotor = liveMotor(state.armMotor)
	state.wristMotor = liveMotor(state.wristMotor)
	local function complete(): boolean
		return state.armMotor ~= nil
			and (state.wristMotor ~= nil or model:GetAttribute(SWING_ATTRIBUTE) == nil)
	end
	if complete() then
		return true
	end
	if state.jointSkip > 0 then
		state.jointSkip -= 1
		return false
	end
	state.armMotor = state.armMotor or findMotor(model, ARM_JOINT)
	if not state.wristMotor then
		local wrist = findMotor(model, WRIST_JOINT)
		if wrist then
			state.wristMotor = wrist
			-- The weapon points along -Z of its Handle; C1 is the grip, so this is its direction at rest.
			local blade = wrist.C1:VectorToObjectSpace(Vector3.new(0, 0, -1))
			state.restElevation = CreatureCue.Elevation(blade.Y, blade.Z)
		end
	end
	if complete() then
		state.jointBackoff = RESOLVE_RETRY
		return true
	end
	if state.jointBackoff >= JOINT_BACKOFF_MAX then
		return true -- unarmed creature: the search is bounded, give up after the longest wait
	end
	state.jointSkip = math.floor(state.jointBackoff / RESOLVE_RETRY) - 1
	state.jointBackoff = math.min(JOINT_BACKOFF_MAX, state.jointBackoff * 2)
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
		local bodyFound = resolveBodyMotor(state)
		local armsFound = resolveArmMotors(state)
		stillMissing = not (bodyFound and armsFound)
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
		local armMotor, wristMotor = liveMotor(state.armMotor), liveMotor(state.wristMotor)
		if armMotor then
			armMotor.Transform = CFrame.identity
		end
		if wristMotor then
			wristMotor.Transform = CFrame.identity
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
		armMotor = nil,
		wristMotor = nil,
		restElevation = 0,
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
		reaction = nil,
		impulse = HitImpulse.newState(),
		stamp = nil,
		cancelled = false,
		stampSeen = -math.huge,
		windup = nil,
		move = nil,
		arm = { shoulder = 0, wrist = 0, yaw = 0 },
		fromCue = {},
		fromArm = {},
		fromPose = {},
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

-- What is shown now, for the change to something else without a jump.
local function keepShown(state: State, now: number)
	state.stampSeen = now
	for key, value in pairs(state.cue :: any) do
		state.fromCue[key] = value
	end
	for key, value in pairs(state.arm) do
		state.fromArm[key] = value
	end
	CreatureMoves.CopyPose(state.pose, state.fromPose)
end

-- Notices a new blow and keeps what is shown now, so the new one takes over without a jump. Returns the seconds since
-- the blow began (nil = never, or it was broken off) and the share of the new blow or of the pose without one.
local function latchBlow(state: State, now: number): (number?, number)
	local model = state.model
	local stamp = model:GetAttribute("AttackStamp")
	if type(stamp) ~= "number" then
		return nil, 1
	end
	if stamp ~= state.stamp then
		state.stamp = stamp
		state.cancelled = false
		state.windup = model:GetAttribute("AttackWindup")
		state.move = model:GetAttribute("AttackMove")
		keepShown(state, now)
	end
	local cancel = model:GetAttribute("AttackCancelStamp")
	if type(cancel) == "number" and cancel >= stamp then
		if not state.cancelled then
			state.cancelled = true
			state.windup, state.move = nil, nil
			keepShown(state, now)
		end
		return nil, CreatureMoves.RestartWeight(now - state.stampSeen)
	end
	return now - stamp, CreatureMoves.RestartWeight(now - state.stampSeen)
end

-- Notices a new hit reaction. True when a flinch starts now.
local function latchReaction(state: State, root: BasePart, now: number): boolean
	local text = state.model:GetAttribute(HitReaction.ATTRIBUTE)
	if text == state.reaction then
		return false
	end
	state.reaction = text
	local look = root.CFrame.LookVector
	local scale = if state.style == RIG_PARTS and state.kind == "Quad" then HitImpulse.QUAD_SCALE else 1
	return HitImpulse.observe(state.impulse, HitReaction.unpack(text), look.X, look.Z, now, scale)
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
		CreatureMoves.Mix(state.cue :: any, {}, 0)
		CreatureMoves.Mix(state.arm, {}, 0)
		return
	end
	local model = state.model
	local humanoid = state.humanoid
	local health = if humanoid then humanoid.Health else nil
	local armMotor, wristMotor = liveMotor(state.armMotor), liveMotor(state.wristMotor)
	if (state.armMotor and not armMotor) or (state.wristMotor and not wristMotor) then
		state.missing = true -- a joint was replaced: look it up again
	end
	local shoulder, wrist, yaw = 0, 0, 0
	local attackCue: CreatureCue.Cue? = nil
	local elapsed, share = latchBlow(state, now)
	local windup, move = state.windup, state.move
	if elapsed then
		-- A clock that is a little behind the server shows the beginning, not a gap.
		if elapsed < CreatureCue.Duration(windup) then
			attackCue = CreatureCue.Sample(model:GetAttribute("AttackArchetype"), elapsed, windup, state.cue)
			CreatureMoves.AdjustCue(move, elapsed, windup, state.cue)
			CreatureMoves.Mix(state.cue :: any, state.fromCue, share)
			-- A dead creature lets the arm hang. An item weapon waits for its wrist joint.
			local alive = health == nil or health > 0
			local style = model:GetAttribute(SWING_ATTRIBUTE)
			if alive and armMotor and (style == nil or wristMotor) then
				shoulder, wrist =
					CreatureCue.SampleArm(style or "builtin", elapsed, windup, state.restElevation)
				shoulder, wrist, yaw = CreatureMoves.AdjustArm(move, elapsed, windup, shoulder, wrist)
			end
		end
	end
	local arm = state.arm
	arm.shoulder, arm.wrist, arm.yaw = shoulder, wrist, yaw
	if attackCue then
		CreatureMoves.Mix(arm, state.fromArm, share)
	elseif state.cancelled and share < 1 then
		-- Broken off: what was shown fades out. `arm` holds zeros here, the cue is set to them first.
		CreatureMoves.Mix(state.cue :: any, {}, 0)
		CreatureMoves.Mix(state.cue :: any, state.fromCue, share)
		CreatureMoves.Mix(arm, state.fromArm, share)
		attackCue = state.cue
	else
		CreatureMoves.Mix(state.cue :: any, {}, 0)
	end
	if latchReaction(state, root, now) then
		CreatureMotion.Reacted(state.motion)
	end
	local torso, _, flinching = HitImpulse.sample(state.impulse, now)
	local c = CreatureMotion.Step(
		state.motion,
		state.motionKind,
		dt,
		speed,
		health,
		attackCue,
		state.motionOut,
		if flinching then torso else nil
	)
	motor.Transform = CFrame.new(c.x, c.y, c.z)
		* CFrame.Angles(math.rad(c.rx), math.rad(c.ry), math.rad(c.rz))
	if armMotor then
		armMotor.Transform = CFrame.Angles(0, math.rad(arm.yaw), 0)
			* CFrame.Angles(math.rad(arm.shoulder), 0, 0)
	end
	if wristMotor then
		wristMotor.Transform = CFrame.Angles(math.rad(arm.wrist), 0, 0)
	end
	state.posed = true
end

-- "Parts" rig (Goblin): walk, idle and the attack swing on the CreaturePose joints.
local function stepParts(state: State, root: BasePart, cameraPos: Vector3?, now: number, dt: number)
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
	local elapsed, share = latchBlow(state, now)
	-- Bipeds have a pose of their own for each move; all others and unknown moves keep the one swing.
	local posedMove = state.kind == "Biped" and CreatureMoves.Has(state.move)
	if elapsed and not posedMove then
		local duration = CreaturePose.AttackDuration(state.kind, state.windup)
		local phase = elapsed / duration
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
	if posedMove then
		CreatureMoves.ApplyPose(state.move, elapsed, state.windup, state.pose)
	end
	if share < 1 then
		CreatureMoves.MixPose(state.pose, state.fromPose, share)
	end
	-- Added at the write only: keepShown copies state.pose, the offset in it would count twice.
	latchReaction(state, root, now)
	local torso, head, flinching = HitImpulse.sample(state.impulse, now)
	local torsoJoint = if state.kind == "Quad" then "Root" else "Waist"
	local joints = state.joints
	for i = 1, #joints do
		local motor = state.motors[i]
		local angles = state.pose[joints[i]]
		if motor and motor.Parent and angles then
			local rotation = CFrame.Angles(math.rad(angles.x), math.rad(angles.y), math.rad(angles.z))
			if flinching and (joints[i] == torsoJoint or joints[i] == "Neck") then
				local add = if joints[i] == "Neck" then head else torso
				rotation *= CFrame.Angles(math.rad(add.x), math.rad(add.y), math.rad(add.z))
			end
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
