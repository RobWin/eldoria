--[[
	Eldoria - per-character joint writer (client presentation only, ModuleScript used by EldoriaCombat,
	MeleeAnimator, EldoriaMovementPose and EldoriaRaceGuard). The ONE place that writes character joint Transforms, so several
	presentation layers (race guard, melee swing, crouch, roll) cannot read each other's writes as foreign changes.
	Users share one writer per character through forCharacter(character) and never destroy it themselves.

	- Joint resolution by name per call (resolve): no per-character joint cache, because
	  Humanoid:ApplyDescriptionResetAsync can replace the joints. AnimationConstraint and Motor6D are accepted.
	  A missing required joint makes resolve return nil (soft fail, the caller skips its layer).
	- Per held joint: baseline and lastWritten. If joint.Transform ~= lastWritten (or nothing was written yet),
	  the Animator rewrote the joint and its output becomes the new baseline; otherwise the cached baseline is
	  reused. Never C0/C1, never multiplied deltas onto the Transform.
	- Layers run in ascending `order` (equal order: insertion order). Each layer's apply(key, below) receives
	  the value below it (the baseline for the first layer) and returns a CFrame. A layer whose skip(key) is
	  true does not contribute this frame; a joint no layer contributes to is handed back once (baseline
	  written, lastWritten cleared) and then left to the Animator. A layer's watch(key, below) sees the value below it
	  in every written frame, also while the layer is skipped, and contributes nothing.
	- composed(joint) gives an apply the finished value of ANOTHER joint in this frame, although the joints are
	  written in no fixed order (the shield block turns against the torso). Each joint is composed once per frame.
	- ONE RunService.PreSimulation connection per writer, connected lazily with the first layer and
	  disconnected with the last one. Every frame each layer's step(writing) runs first, also while the
	  Animator is EvaluationThrottled (writing = false: markers and end checks still tick, nothing is written).
	  A layer may remove itself inside its step.
	- removeLayer restores synchronously: every joint no other layer holds gets its baseline written once (when
	  this writer wrote it) and its state is dropped.
	- Dead character (Humanoid.Health <= 0): nothing is written or restored any more, so the body goes limp from
	  the pose it died in (DeathRagdoll). settle(joint, value) is the one explicit write left for that case.

	Client-written Transforms are not replicated. See docs/MELEE-ANIMATION.md (Character joint writer).
]]

local RunService = game:GetService("RunService")

local CharacterJointWriter = {}
CharacterJointWriter.__index = CharacterJointWriter

-- preSimulation: optional signal for tests; default RunService.PreSimulation.
function CharacterJointWriter.new(character, preSimulation)
	return setmetatable({
		character = character,
		signal = preSimulation or RunService.PreSimulation,
		layers = {}, -- active layers in run order
		states = {}, -- [joint] = { joint, baseline, lastWritten, holders, frame, value }
		jointList = {}, -- held joints in first-added order
		sequence = 0,
		frame = 0, -- counts written frames; a state composed in this one is not composed again
		connection = nil,
		destroyed = false,
	}, CharacterJointWriter)
end

local shared = {} -- [character] = writer; removed when the character leaves the DataModel

-- The one writer of this character. It is destroyed and dropped when the character's parent becomes nil; a
-- character that comes back gets a new writer on the next call.
function CharacterJointWriter.forCharacter(character)
	local existing = shared[character]
	if existing then
		return existing
	end
	local writer = CharacterJointWriter.new(character)
	shared[character] = writer
	local connection
	connection = character.AncestryChanged:Connect(function()
		if character.Parent == nil then
			connection:Disconnect()
			shared[character] = nil
			writer:destroy()
		end
	end)
	return writer
end

local stanceListeners = {}

-- fn(character) runs whenever a layer with a stance is added (a weapon guard starts). For scripts that live as long as
-- the client: there is no disconnect.
function CharacterJointWriter.onStance(fn)
	table.insert(stanceListeners, fn)
end

-- stance() of the character's existing writer, without creating one.
function CharacterJointWriter.stanceOf(character)
	local writer = shared[character]
	if writer then
		return writer:stance()
	end
	return false, nil
end

local function drives(candidate, part)
	if candidate:IsA("Motor6D") then
		return candidate.Part1 == part
	elseif candidate:IsA("AnimationConstraint") then
		local attachment = candidate.Attachment1
		return attachment ~= nil and attachment.Parent == part
	end
	return false
end

-- The AnimationConstraint/Motor6D named jointName that drives the character's part, or nil.
function CharacterJointWriter:jointFor(partName, jointName)
	local character = self.character
	local part = character:FindFirstChild(partName)
	if not part or not part:IsA("BasePart") then
		return nil
	end
	local direct = part:FindFirstChild(jointName)
	if direct and drives(direct, part) then
		return direct
	end
	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant.Name == jointName and drives(descendant, part) then
			return descendant
		end
	end
	return nil
end

-- requests: { { key = any, part = string, joint = string?, optional = boolean? } }. Returns { [key] = joint },
-- or nil when a required joint is missing (an optional one is only left out). Resolved per call, not cached.
function CharacterJointWriter:resolve(requests)
	if self.destroyed then
		return nil
	end
	local joints = {}
	for _, request in ipairs(requests) do
		local joint = request.joint and self:jointFor(request.part, request.joint)
		if joint then
			joints[request.key] = joint
		elseif not request.optional then
			return nil
		end
	end
	return joints
end

-- Diagnostics only: the part name of the first required request whose joint is missing, nil when none is
-- (or after destroy). Same lookup as resolve; no state.
function CharacterJointWriter:firstMissing(requests)
	if self.destroyed then
		return nil
	end
	for _, request in ipairs(requests) do
		if not request.optional and not (request.joint and self:jointFor(request.part, request.joint)) then
			return request.part
		end
	end
	return nil
end

function CharacterJointWriter:_disconnect()
	if self.connection then
		self.connection:Disconnect()
		self.connection = nil
	end
end

-- spec: { order: number, joints: { [key] = joint }, apply: (key, below: CFrame) -> CFrame,
-- skip: ((key) -> boolean)?, watch: ((key, below: CFrame) -> ())?, step: ((writing: boolean) -> ())?, swing: any? (what swing() returns),
-- guard: (() -> { [key]: true }?)? (what guard() returns), stance: (() -> any?)? (what stance() returns),
-- legs: (() -> number)? (what legs() returns), tag: string? (see tagged) }. Returns the layer handle, or nil after destroy.
function CharacterJointWriter:addLayer(spec)
	if self.destroyed then
		return nil
	end
	self.sequence += 1
	local layer = {
		order = spec.order or 0,
		sequence = self.sequence,
		apply = spec.apply,
		skip = spec.skip,
		watch = spec.watch,
		step = spec.step,
		swing = spec.swing,
		guard = spec.guard,
		stance = spec.stance,
		legs = spec.legs,
		tag = spec.tag,
		keyOf = {}, -- [joint] = key
		jointList = {},
		active = true,
	}
	for key, joint in pairs(spec.joints or {}) do
		if layer.keyOf[joint] == nil then
			layer.keyOf[joint] = key
			table.insert(layer.jointList, joint)
			local state = self.states[joint]
			if not state then
				state =
					{ joint = joint, baseline = nil, lastWritten = nil, holders = 0, frame = 0, value = nil }
				self.states[joint] = state
				table.insert(self.jointList, joint)
			end
			state.holders += 1
		end
	end
	local position = #self.layers + 1
	for index, other in ipairs(self.layers) do
		if other.order > layer.order then
			position = index
			break
		end
	end
	table.insert(self.layers, position, layer)
	if not self.connection then
		self.connection = self.signal:Connect(function()
			self:_frame()
		end)
	end
	if layer.stance then
		for _, listener in ipairs(table.clone(stanceListeners)) do
			listener(self.character)
		end
	end
	return layer
end

-- The `swing` of the topmost layer that has one (the running melee swing), or nil. Lets a layer below adapt to it.
function CharacterJointWriter:swing()
	for index = #self.layers, 1, -1 do
		if self.layers[index].swing then
			return self.layers[index].swing
		end
	end
	return nil
end

-- The parts a visible weapon guard holds ({ [part name] = true }), or nil. A swing starts from and returns to that guard.
function CharacterJointWriter:guard()
	for _, layer in ipairs(self.layers) do
		local parts = layer.guard and layer.guard()
		if parts then
			return parts
		end
	end
	return nil
end

-- Combat legs the weapon guard asks for: whether a guard layer exists at all, and its MovementPose.Stance (nil = none now).
function CharacterJointWriter:stance()
	for _, layer in ipairs(self.layers) do
		if layer.stance then
			return true, layer.stance()
		end
	end
	return false, nil
end

-- Whether a layer with this tag is active (harvest, throw): a layer above it may yield to it.
function CharacterJointWriter:tagged(tag)
	for _, layer in ipairs(self.layers) do
		if layer.tag == tag then
			return true
		end
	end
	return false
end

-- How far layers take the legs from the walk cycle now (crouch, combat stance, roll): 0 = not at all, 1 = fully.
function CharacterJointWriter:legs()
	local most = 0
	for _, layer in ipairs(self.layers) do
		if layer.legs then
			most = math.max(most, layer.legs())
		end
	end
	return most
end

local function isDead(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health <= 0
end

-- Writes the cached baseline once into a joint this writer wrote, then forgets it.
local function restore(state)
	if state.lastWritten ~= nil and state.baseline ~= nil then
		pcall(function()
			state.joint.Transform = state.baseline
		end)
	end
	state.lastWritten = nil
end

-- Synchronous: restores every joint no other layer holds (a dead character keeps its last pose); the connection
-- goes with the last layer.
function CharacterJointWriter:removeLayer(layer)
	if not layer or not layer.active then
		return
	end
	layer.active = false
	local dead = isDead(self.character)
	local index = table.find(self.layers, layer)
	if index then
		table.remove(self.layers, index)
	end
	for _, joint in ipairs(layer.jointList) do
		local state = self.states[joint]
		if state then
			state.holders -= 1
			if state.holders <= 0 then
				if not dead then
					restore(state)
				end
				self.states[joint] = nil
				local at = table.find(self.jointList, joint)
				if at then
					table.remove(self.jointList, at)
				end
			end
		end
	end
	if #self.layers == 0 then
		self:_disconnect()
	end
end

-- One write outside the layers, for the death hand-over of the Root joint; forgets what was cached for it.
function CharacterJointWriter:settle(joint, value)
	local state = self.states[joint]
	if state then
		state.baseline, state.lastWritten = nil, nil
	end
	joint.Transform = value
end

function CharacterJointWriter:_canWrite()
	local humanoid = self.character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	return animator ~= nil and not animator.EvaluationThrottled
end

-- Runs the layers of one joint, once per frame. value = nil: no layer contributes.
function CharacterJointWriter:_compose(state)
	if state.frame == self.frame then
		return
	end
	state.frame = self.frame
	local joint = state.joint
	local current = joint.Transform
	if state.lastWritten == nil or current ~= state.lastWritten then
		state.baseline = current -- the Animator rewrote the joint this frame
	end
	local value = state.baseline
	local contributed = false
	for _, layer in ipairs(self.layers) do
		local key = layer.keyOf[joint]
		if key ~= nil and layer.active then
			if layer.watch then
				layer.watch(key, value)
			end
			if not (layer.skip and layer.skip(key)) then
				value = layer.apply(key, value)
				contributed = true
			end
		end
	end
	state.value = if contributed then value else nil
end

-- Only inside a layer's apply: the value `joint` gets in this frame (the Animator's own one when no layer writes it). The
-- layers of that joint must not ask back for a joint of the caller.
function CharacterJointWriter:composed(joint)
	local state = self.states[joint]
	if not state then
		return joint.Transform
	end
	self:_compose(state)
	return state.value or state.baseline
end

-- For a layer's step: the value the Animator gives `joint` in this frame, without what any layer adds to it.
function CharacterJointWriter:animated(joint)
	local state = self.states[joint]
	local current = joint.Transform
	if state and state.lastWritten ~= nil and current == state.lastWritten then
		return state.baseline
	end
	return current
end

function CharacterJointWriter:_frame()
	-- The Animator did not evaluate (throttled or missing): layers still tick, nothing is written this frame.
	local writing = self:_canWrite()
	for _, layer in ipairs(table.clone(self.layers)) do
		if layer.active and layer.step then
			layer.step(writing)
		end
	end
	if #self.layers == 0 then
		self:_disconnect()
		return
	end
	if not writing or isDead(self.character) then
		return
	end
	self.frame += 1
	for _, joint in ipairs(table.clone(self.jointList)) do
		local state = self.states[joint]
		if state then
			self:_compose(state)
			if state.value then
				joint.Transform = state.value
				state.lastWritten = state.value
			elseif state.lastWritten ~= nil then
				joint.Transform = state.baseline -- hand the joint back to the Animator once
				state.lastWritten = nil
			end
		end
	end
end

-- Character removal: removes every layer (restoring their joints unless dead) and disconnects. Later calls soft-fail.
function CharacterJointWriter:destroy()
	for _, layer in ipairs(table.clone(self.layers)) do
		self:removeLayer(layer)
	end
	self:_disconnect()
	self.destroyed = true
end

return CharacterJointWriter
