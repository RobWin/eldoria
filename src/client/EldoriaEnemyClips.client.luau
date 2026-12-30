--!strict
--[[
	Eldoria - client animation of the enemies with RigStyle "Clips" (R15 part names and joints) in Workspace.Enemies.
	Motor6D.Transform does not replicate, so every client writes it from the replicated attributes "EnemyType",
	"AttackStamp", "AttackWindup", "AttackMove", "AttackCancelStamp", the Humanoid health and the root movement. Clip choice: EnemyClipSelector. One
	PreSimulation connection; enemies beyond CULL_DISTANCE rest; dead ones are not written (the server topples them).
	Presentation only. Runtime behaviour is UNVERIFIED in Studio.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Selector = require(eldoria:WaitForChild("EnemyClipSelector")) :: any
local MovementClips = require(eldoria:WaitForChild("MovementClips")) :: any
local MovementPose = require(eldoria:WaitForChild("MovementPose")) :: any
local PoseSample = require(eldoria:WaitForChild("PoseSample")) :: any

local RIG_STYLE = "Clips"
local REFERENCE_HIP_HEIGHT = 2.1924 -- body the clip offsets were made for
local CULL_DISTANCE = 150
local RESOLVE_RETRY = 1
local SPEED_MAX = 40

local states: { [Model]: any } = {}
local pending: { [Instance]: RBXScriptConnection } = {}

local infos: { [string]: any }? = nil
local tracks: { [string]: any } = {}

-- Loads the clips once, for the first enemy. A missing or broken clip only drops its state.
local function loadClips(): { [string]: any }
	if infos then
		return infos
	end
	local loaded: { [string]: any } = {}
	local folder = eldoria:WaitForChild("AnimationClips", 10)
	for _, name in Selector.NAMES do
		local module = folder and folder:FindFirstChild(name)
		if not (module and module:IsA("ModuleScript")) then
			continue
		end
		local ok, clip = pcall(require, module)
		if not (ok and type(clip) == "table" and (clip.duration or 0) > 0) then
			warn("[Eldoria] enemy clip " .. name .. " could not be loaded")
			continue
		end
		local parts: { [string]: any } = {}
		for _, keyframe in clip.keyframes do
			for part, pose in keyframe.poses do
				local track = parts[part]
				if not track then
					track = { times = {}, keys = {}, frames = {} }
					parts[part] = track
				end
				table.insert(track.times, keyframe.time)
				table.insert(track.keys, keyframe)
				table.insert(
					track.frames,
					CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0) * MovementPose.limb(pose)
				)
			end
		end
		loaded[name] = { duration = clip.duration, speed = clip.speed, markers = clip.markers }
		tracks[name] = parts
	end
	infos = loaded
	return loaded
end

local function sample(track: any, time: number): CFrame
	local index, way = MovementClips.locate(track.times, time)
	if way <= 0 then
		return track.frames[index]
	end
	local key = track.keys[index]
	return track.frames[index]:Lerp(track.frames[index + 1], PoseSample.ease(key.easing, key.direction, way))
end

-- Finds the joints; parts may arrive late (streaming), so it repeats until all are there.
local function resolve(state: any)
	local model: Model = state.model
	local root = model:FindFirstChild("HumanoidRootPart")
	state.root = if root and root:IsA("BasePart") then root else nil
	state.humanoid = model:FindFirstChildOfClass("Humanoid")
	local complete = state.root ~= nil and state.humanoid ~= nil
	for _, entry in MovementPose.PARTS do
		local part = model:FindFirstChild(entry.key)
		local motor = part and part:FindFirstChild(entry.joint)
		if motor and motor:IsA("Motor6D") then
			state.motors[entry.key] = motor
		else
			state.motors[entry.key] = nil
			complete = false
		end
	end
	state.complete = complete
end

local function rest(state: any)
	if state.posed then
		for _, motor in state.motors do
			motor.Transform = CFrame.identity
		end
		state.posed = false
	end
end

local function step(state: any, clips: { [string]: any }, cameraPos: Vector3?, now: number, dt: number)
	for _, motor in state.motors do
		if not motor.Parent then
			state.complete = false
		end
	end
	if not state.complete then
		state.retryIn -= dt
		if state.retryIn <= 0 then
			state.retryIn = RESOLVE_RETRY
			resolve(state)
		end
	end
	local root: BasePart? = state.root
	if not root or not root.Parent then
		state.complete = false
		return
	end
	local position = root.Position
	local last: Vector3? = state.last
	state.last = position
	if last then
		local moved = Vector3.new(position.X - last.X, 0, position.Z - last.Z).Magnitude
		-- smoothed: replicated positions arrive in steps
		state.speed += (math.min(moved / dt, SPEED_MAX) - state.speed) * math.min(1, 10 * dt)
	end
	local humanoid: Humanoid? = state.humanoid
	local scale = if humanoid and humanoid.HipHeight > 0 then humanoid.HipHeight / REFERENCE_HIP_HEIGHT else 1
	local model: Model = state.model
	local choice = Selector.step(state.selector, clips, {
		now = now,
		dt = dt,
		speed = state.speed,
		scale = scale,
		health = if humanoid then humanoid.Health else nil,
		enemyType = model:GetAttribute("EnemyType"),
		attackStamp = model:GetAttribute("AttackStamp"),
		attackWindup = model:GetAttribute("AttackWindup"),
		attackMove = model:GetAttribute("AttackMove"),
		attackCancel = model:GetAttribute("AttackCancelStamp"),
	})
	if choice.dead then
		return
	end
	if cameraPos and (position - cameraPos).Magnitude > CULL_DISTANCE then
		rest(state)
		return
	end
	if not choice.clip then
		rest(state)
		return
	end
	if choice.changed then
		for key, motor in state.motors do
			state.from[key] = motor.Transform
		end
	end
	local clip = tracks[choice.clip]
	for key, motor in state.motors do
		local track = clip[key]
		local target = CFrame.identity
		if track then
			local frame = sample(track, choice.time)
			target = CFrame.new(frame.Position * scale) * frame.Rotation
		end
		local from = state.from[key]
		motor.Transform = if from and choice.blend < 1 then from:Lerp(target, choice.blend) else target
	end
	state.posed = true
end

local function unwatch(child: Instance)
	local connection = pending[child]
	if connection then
		connection:Disconnect()
		pending[child] = nil
	end
	local state = states[child :: Model]
	if state then
		states[child :: Model] = nil
		rest(state)
	end
end

local function track(model: Model)
	loadClips()
	states[model] = {
		model = model,
		selector = Selector.newState(math.random() * 10),
		motors = {},
		from = {},
		root = nil,
		humanoid = nil,
		complete = false,
		retryIn = 0,
		last = nil,
		speed = 0,
		posed = false,
	}
end

local function watch(child: Instance)
	if not child:IsA("Model") or states[child] or pending[child] then
		return
	end
	if child:GetAttribute("RigStyle") == RIG_STYLE then
		track(child)
		return
	end
	-- The server may set RigStyle after parenting.
	pending[child] = child:GetAttributeChangedSignal("RigStyle"):Connect(function()
		if child:GetAttribute("RigStyle") == RIG_STYLE then
			pending[child]:Disconnect()
			pending[child] = nil
			track(child)
		end
	end)
end

task.spawn(function()
	local enemies = workspace:WaitForChild("Enemies", math.huge)
	enemies.ChildAdded:Connect(watch)
	enemies.ChildRemoved:Connect(unwatch)
	for _, child in enemies:GetChildren() do
		watch(child)
	end
	RunService.PreSimulation:Connect(function(dt: number)
		if dt <= 0 or next(states) == nil then
			return
		end
		local clips = loadClips()
		local camera = workspace.CurrentCamera
		local cameraPos = if camera then camera.CFrame.Position else nil
		local now = workspace:GetServerTimeNow()
		for _, state in states do
			step(state, clips, cameraPos, now, dt)
		end
	end)
end)
