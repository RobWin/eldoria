--!strict
--[[
	Eldoria - client animation of the animals (quadrupeds and birds) in workspace.Wildlife. Motor6D.Transform does not replicate, so
	every client drives the joints from the replicated attributes "Species" and "WildlifeState" and the root movement
	(clips: WildlifeClips, vertical root offsets: WildlifeManifest). One PreSimulation connection; animals beyond
	CULL_DISTANCE rest. Presentation only. Runtime behaviour is UNVERIFIED in Studio.

	Variety: a standing animal picks its clip with WildlifeClips.Pick when the replicated state changes (at once, the old
	clip is blended out) and again whenever a clip has played to its end, from its own client-local random generator,
	so neighbours differ and a rest plays one lying clip, then standing ones.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local WildlifeClips = require(eldoria:WaitForChild("WildlifeClips")) :: any
local manifestModule = eldoria:WaitForChild("WildlifeManifest", 10)
if not manifestModule then
	return
end
local manifest = require(manifestModule) :: any

local CULL_DISTANCE = 150
local BLEND_SECONDS = 0.25
local MOVING_SPEED = 0.8 -- studs per second
local MAX_RATE = 2 -- a gait clip is never played faster than this
local RESOLVE_RETRY = 1

local states: { [Model]: any } = {}

local function resolve(state: any): boolean
	local model: Model = state.model
	local root = model:FindFirstChild("HumanoidRootPart")
	local entry = manifest[state.species]
	if not root or not entry then
		return false
	end
	for _, part in entry.parts do
		local motor = model:FindFirstChild(part.motor, true)
		if not motor or not motor:IsA("Motor6D") then
			return false
		end
		state.motors[part.motor] = motor
	end
	state.root = root
	return true
end

local function rest(state: any)
	if state.posed then
		for _, motor in state.motors do
			motor.Transform = CFrame.identity
		end
		state.posed = false
	end
end

local function watch(child: Instance)
	if not child:IsA("Model") or states[child] then
		return
	end
	local species = child:GetAttribute("Species")
	if type(species) ~= "string" or not WildlifeClips.CLIPS[species] then
		return
	end
	states[child] = {
		model = child,
		species = species,
		motors = {},
		root = nil,
		retryIn = 0,
		last = nil,
		speed = 0,
		clip = nil,
		name = nil :: string?,
		time = math.random() * 10,
		key = nil :: string?,
		session = {},
		random = (function()
			local generator = Random.new()
			return function(): number
				return generator:NextNumber()
			end
		end)(),
		ended = false,
		blend = 1,
		from = {},
		posed = false,
	}
end

local function step(state: any, cameraPos: Vector3?, dt: number)
	if not state.root then
		state.retryIn -= dt
		if state.retryIn > 0 then
			return
		end
		state.retryIn = RESOLVE_RETRY
		if not resolve(state) then
			return
		end
	end
	local position: Vector3 = state.root.Position
	local last: Vector3? = state.last
	state.last = position
	if last then
		local moved = Vector3.new(position.X - last.X, 0, position.Z - last.Z).Magnitude
		-- smoothed: replicated positions arrive in steps
		state.speed += (math.min(moved / dt, 40) - state.speed) * math.min(1, 10 * dt)
	end
	if cameraPos and (position - cameraPos).Magnitude > CULL_DISTANCE then
		rest(state)
		return
	end
	local species = state.species
	local wildlifeState = state.model:GetAttribute("WildlifeState")
	local moving = state.speed > MOVING_SPEED
	local key = `{wildlifeState}/{moving}`
	if state.key ~= key or state.ended or not state.clip then
		state.key, state.ended = key, false
		state.name = WildlifeClips.Pick(species, wildlifeState, moving, state.session, state.random)
	end
	local name: string = state.name
	local clip = WildlifeClips.CLIPS[species][name]
	local scale = WildlifeClips.SCALE[species] or 1
	if state.clip ~= name then
		if state.clip then
			state.time = 0
			state.blend = 0
			for motorName, motor in state.motors do
				state.from[motorName] = motor.Transform
			end
		end
		state.clip = name
	end
	if clip.travel > 0 then
		-- distance drives the gait, so the feet do not slide
		local rate = state.speed * clip.duration / (clip.travel * scale)
		state.time += math.min(rate, MAX_RATE) * dt
	else
		state.time += dt
		state.ended = state.time >= clip.duration -- the next frame picks the next clip
	end
	state.time %= clip.duration
	state.blend = math.min(1, state.blend + dt / BLEND_SECONDS)

	local pose, root = clip.sample(state.time)
	local ground = manifest[species].ground[name]
	local lift = if ground
		then WildlifeClips.Offset(ground.offsets, state.time / ground.duration) -- a clip is whole ground loops long
		else root.lift * scale
	for motorName, motor in state.motors do
		local target: CFrame
		if motorName == "Root" then
			target = CFrame.new(0, lift, 0)
				* CFrame.Angles(0, 0, math.rad(root.roll))
				* CFrame.Angles(0, math.rad(root.yaw), 0)
				* CFrame.Angles(math.rad(root.pitch), 0, 0)
		else
			local a = pose[motorName]
			if not a then
				continue
			end
			target = CFrame.Angles(0, 0, math.rad(a[3]))
				* CFrame.Angles(0, math.rad(a[2]), 0)
				* CFrame.Angles(math.rad(a[1]), 0, 0)
		end
		local from = state.from[motorName]
		motor.Transform = if from and state.blend < 1 then from:Lerp(target, state.blend) else target
	end
	state.posed = true
end

local folder = workspace:WaitForChild("Wildlife", math.huge)
folder.ChildAdded:Connect(watch)
folder.ChildRemoved:Connect(function(child)
	states[child :: Model] = nil
end)
for _, child in folder:GetChildren() do
	watch(child)
end
RunService.PreSimulation:Connect(function(dt: number)
	if dt <= 0 then
		return
	end
	local camera = workspace.CurrentCamera
	local cameraPos = if camera then camera.CFrame.Position else nil
	for _, state in states do
		step(state, cameraPos, dt)
	end
end)
