--!strict
-- Tests for src/client/CharacterJointWriter.luau (fake joints) and a frame-by-frame DIFFERENTIAL test of the
-- refactored src/client/MeleeAnimator.luau procedural swing against a frozen copy of the pre-refactor logic
-- (origin/main d479e2a, MeleeAnimator.luau :45-82, :93-96, :121-132, :212-375, :379-409, :466-474).
-- subject = { CFrame, load(path, env), driver, animations, trail, combo }
type Case = { name: string, run: (any) -> () }

local PART_JOINT = {
	RightUpperArm = "RightShoulder",
	RightLowerArm = "RightElbow",
	RightHand = "RightWrist",
	UpperTorso = "Waist",
	LowerTorso = "Root",
	Head = "Neck",
	LeftUpperArm = "LeftShoulder",
	LeftLowerArm = "LeftElbow",
	LeftHand = "LeftWrist",
	RightUpperLeg = "RightHip",
	RightLowerLeg = "RightKnee",
	RightFoot = "RightAnkle",
	LeftUpperLeg = "LeftHip",
	LeftLowerLeg = "LeftKnee",
	LeftFoot = "LeftAnkle",
}

-- ===== fakes =====

local function newSignal(): any
	local signal: any = { connections = {} }
	function signal.Connect(_self: any, fn: () -> ()): any
		local connection: any = { fn = fn, connected = true }
		function connection.Disconnect(conn: any)
			if conn.connected then
				conn.connected = false
				local index = table.find(signal.connections, conn)
				if index then
					table.remove(signal.connections, index)
				end
			end
		end
		table.insert(signal.connections, connection)
		return connection
	end
	function signal.fire(self: any)
		for _, connection in ipairs(table.clone(self.connections)) do
			if connection.connected then
				connection.fn()
			end
		end
	end
	return signal
end

local function newInstance(className: string, name: string, classes: { string }?): any
	local isA = { [className] = true }
	for _, extra in ipairs(classes or {}) do
		isA[extra] = true
	end
	local inst: any = { ClassName = className, Name = name, children = {}, isA = isA }
	function inst.GetAttribute(_: any, _key: string): any
		return nil
	end
	if className == "Trail" then
		function inst.Clear(self: any)
			self.clearCount = (self.clearCount or 0) + 1
		end
	end
	function inst.IsA(self: any, class: string): boolean
		return self.isA[class] == true
	end
	function inst.FindFirstChild(self: any, childName: string): any
		for _, child in ipairs(self.children) do
			if child.Name == childName then
				return child
			end
		end
		return nil
	end
	function inst.FindFirstChildOfClass(self: any, class: string): any
		for _, child in ipairs(self.children) do
			if child.ClassName == class then
				return child
			end
		end
		return nil
	end
	function inst.GetDescendants(self: any): { any }
		local out = {}
		local function walk(node: any)
			for _, child in ipairs(node.children) do
				table.insert(out, child)
				walk(child)
			end
		end
		walk(self)
		return out
	end
	return inst
end

local function parentTo(child: any, parent: any)
	child.Parent = parent
	table.insert(parent.children, child)
end

-- Joint whose Transform writes by the code under test are counted; the fake Animator writes data directly.
local function newJoint(className: string, name: string, identity: any): any
	local inst = newInstance(className, name)
	local data = { Transform = identity, writes = 0 }
	inst.data = data
	return setmetatable(inst, {
		__index = function(_: any, key: string): any
			if key == "Transform" then
				return data.Transform
			end
			return nil
		end,
		__newindex = function(target: any, key: string, value: any)
			if key == "Transform" then
				data.Transform = value
				data.writes += 1
			else
				rawset(target, key, value)
			end
		end,
	})
end

-- variant: "motor" (direct child), "constraint" (AnimationConstraint outside the part, descendant search),
-- "noNeck" (optional joint missing), "noShoulder" (required joint missing).
local function newWorld(CFrame: any, variant: string): any
	local world: any = { time = 0, frame = 0, signal = newSignal(), joints = {}, fired = 0, defaults = 0 }
	local character = newInstance("Model", "Character")
	character.Parent = {}
	world.character = character
	local rigFolder = newInstance("Folder", "Rig")
	parentTo(rigFolder, character)
	local names = {}
	for part in pairs(PART_JOINT) do
		table.insert(names, part)
	end
	table.sort(names)
	for _, partName in ipairs(names) do
		local part = newInstance("MeshPart", partName, { "BasePart" })
		parentTo(part, character)
		local jointName = PART_JOINT[partName]
		local skip = (variant == "noNeck" and jointName == "Neck")
			or (variant == "noShoulder" and jointName == "RightShoulder")
		if not skip then
			local joint
			if variant == "constraint" then
				joint = newJoint("AnimationConstraint", jointName, CFrame.identity)
				local attachment = newInstance("Attachment", jointName .. "RigAttachment")
				parentTo(attachment, part)
				joint.Attachment1 = attachment
				parentTo(joint, rigFolder)
			else
				joint = newJoint("Motor6D", jointName, CFrame.identity)
				joint.Part1 = part
				parentTo(joint, part)
			end
			table.insert(world.joints, joint)
		end
	end
	local humanoid = newInstance("Humanoid", "Humanoid")
	humanoid.Health = 100
	humanoid.MoveDirection = { Magnitude = 0 }
	parentTo(humanoid, character)
	local animator = newInstance("Animator", "Animator")
	animator.EvaluationThrottled = false
	parentTo(animator, humanoid)
	world.humanoid = humanoid
	world.animator = animator
	local tool = newInstance("Tool", "Sword")
	local blade = newInstance("Part", "Blade", { "BasePart" })
	parentTo(blade, tool)
	local trail = newInstance("Trail", "EldoriaMeleeTrail")
	trail.Enabled = false
	parentTo(trail, blade)
	world.tool = tool
	world.trail = trail
	world.fireSwing = function()
		world.fired += 1
	end
	world.playDefault = function()
		world.defaults += 1
	end
	return world
end

-- MeleeAnimator without a ShieldWatch next to it: every swing plays its normal clip.
local NO_SHIELD_WATCH = {
	Parent = {
		WaitForChild = function(): any
			return nil
		end,
	},
}

local function fakeGame(s: any, signal: any): any
	local services = {
		RunService = { PreSimulation = signal },
		ReplicatedStorage = {
			Eldoria = {
				MeleeAnimations = s.animations,
				MeleeCombo = s.combo,
				TrailMarkers = s.trail,
				MeleePoseDriver = s.driver,
				MeleePathReport = s.pathReport,
			},
		},
	}
	return {
		GetService = function(_: any, name: string): any
			return (services :: any)[name]
		end,
	}
end

-- The fake ReplicatedStorage.Eldoria entries ARE the modules, so require returns its argument.
local function passThrough(module: any): any
	return module
end

local function loadWriterModule(s: any, signal: any): any
	return s.load("src/client/CharacterJointWriter.luau", { game = fakeGame(s, signal) })
end

-- ===== frozen reference: pre-refactor MeleeAnimator procedural path (do not edit) =====

local function newReference(s: any, world: any): any
	local CFrame = s.CFrame
	local MeleePoseDriver = s.driver
	local TrailMarkers = s.trail
	local RunService = { PreSimulation = world.signal }
	local function clock(): number
		return world.time
	end
	local OPTIONAL_PARTS = {
		Head = true,
		RightUpperLeg = true,
		RightLowerLeg = true,
		RightFoot = true,
		LeftUpperLeg = true,
		LeftLowerLeg = true,
		LeftFoot = true,
	}
	local LOCOMOTION_PARTS = {
		LowerTorso = true,
		RightUpperLeg = true,
		RightLowerLeg = true,
		RightFoot = true,
		LeftUpperLeg = true,
		LeftLowerLeg = true,
		LeftFoot = true,
	}
	local function poseCFrame(pose: any): any
		return CFrame.new(pose.x, pose.y, pose.z)
			* CFrame.fromEulerAnglesYXZ(math.rad(pose.rx), math.rad(pose.ry), math.rad(pose.rz))
	end
	local function drives(candidate: any, part: any): boolean
		if candidate:IsA("Motor6D") then
			return candidate.Part1 == part
		elseif candidate:IsA("AnimationConstraint") then
			local attachment = candidate.Attachment1
			return attachment ~= nil and attachment.Parent == part
		end
		return false
	end
	local function jointFor(character: any, partName: string, jointName: string): any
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
	local function restoreJoints(run: any)
		for _, entry in pairs(run.joints) do
			if entry.lastWritten ~= nil and entry.baseline ~= nil then
				pcall(function()
					entry.joint.Transform = entry.baseline
				end)
			end
			entry.lastWritten = nil
		end
	end

	local self: any = {
		character = world.character,
		fireSwing = world.fireSwing,
		playDefault = world.playDefault,
		generation = 0,
		procedural = nil,
		trail = nil,
		destroyed = false,
	}
	function self._setTrail(this: any, enabled: boolean)
		if this.trail then
			this.trail.Enabled = enabled
		end
	end
	function self._trailEvent(this: any, event: string)
		if this.trail then
			this:_setTrail(TrailMarkers.next(this.trail.Enabled, event))
		end
	end
	-- Only the existing-trail branch: the fake tool always carries one.
	function self._prepareTrail(this: any, tool: any)
		this.trail = nil
		local part = tool:FindFirstChild("Blade") or tool:FindFirstChild("Handle")
		if not part or not part:IsA("BasePart") then
			return
		end
		local existing = part:FindFirstChild("EldoriaMeleeTrail")
		if existing and existing:IsA("Trail") then
			this.trail = existing
		end
	end
	function self._resolveJoints(this: any, weaponType: string, stepIndex: number): any
		local samples = MeleePoseDriver.evaluate(weaponType, stepIndex, 0)
		if #samples == 0 then
			return nil
		end
		local joints = {}
		for _, sample in ipairs(samples) do
			local jointName = (PART_JOINT :: any)[sample.part]
			local joint = jointName and jointFor(this.character, sample.part, jointName)
			if joint then
				joints[sample.part] = {
					joint = joint,
					baseline = nil,
					lastWritten = nil,
					locomotion = (LOCOMOTION_PARTS :: any)[sample.part] == true,
				}
			elseif not (OPTIONAL_PARTS :: any)[sample.part] then
				return nil
			end
		end
		return joints
	end
	function self._stopProcedural(this: any)
		local run = this.procedural
		this.procedural = nil
		if run then
			if run.connection then
				run.connection:Disconnect()
			end
			restoreJoints(run)
		end
		this:_setTrail(false)
	end
	function self._proceduralFrame(this: any, run: any)
		if this.procedural ~= run then
			return
		end
		local character = this.character
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if this.destroyed or not character.Parent or not humanoid or humanoid.Health <= 0 then
			this:_stopProcedural()
			return
		end
		local elapsed = clock() - run.startedAt
		for _, name in ipairs(TrailMarkers.MARKERS) do
			local at = run.markers[name]
			if at and not run.fired[name] and elapsed >= at then
				run.fired[name] = true
				this:_trailEvent(name)
			end
		end
		if elapsed >= run.duration + MeleePoseDriver.FADE_OUT then
			this:_stopProcedural()
			return
		end
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if not animator or animator.EvaluationThrottled then
			return
		end
		local weight =
			MeleePoseDriver.weight(elapsed, run.duration, MeleePoseDriver.FADE_IN, MeleePoseDriver.FADE_OUT)
		local moving = humanoid.MoveDirection.Magnitude > 0
		for _, sample in ipairs(MeleePoseDriver.evaluate(run.weaponType, run.stepIndex, elapsed)) do
			local entry = run.joints[sample.part]
			if entry then
				local joint = entry.joint
				local current = joint.Transform
				if entry.lastWritten == nil or current ~= entry.lastWritten then
					entry.baseline = current
				end
				if moving and entry.locomotion then
					if entry.lastWritten ~= nil then
						joint.Transform = entry.baseline
						entry.lastWritten = nil
					end
				else
					local target = poseCFrame(sample.from):Lerp(poseCFrame(sample.to), sample.alpha)
					local value = entry.baseline:Lerp(target, weight)
					joint.Transform = value
					entry.lastWritten = value
				end
			end
		end
	end
	function self._startProcedural(this: any, weaponType: string, stepIndex: number): boolean
		local joints = this:_resolveJoints(weaponType, stepIndex)
		local markers = MeleePoseDriver.markers(weaponType, stepIndex)
		if not joints or not markers then
			return false
		end
		local run: any = {
			weaponType = weaponType,
			stepIndex = stepIndex,
			startedAt = clock(),
			duration = MeleePoseDriver.stepDuration(weaponType, stepIndex),
			markers = markers,
			fired = {},
			joints = joints,
			connection = nil,
		}
		this.procedural = run
		run.connection = RunService.PreSimulation:Connect(function()
			this:_proceduralFrame(run)
		end)
		return true
	end
	-- _start with an empty animationId (no track) and an immediate send.
	function self._start(this: any, tool: any, weaponType: string, config: any, decision: any)
		local step = config.steps[decision.step]
		this:_stopProcedural()
		this:_prepareTrail(tool)
		local started = step.procedural and this:_startProcedural(weaponType, decision.step)
		if not started then
			this.playDefault(tool)
		end
		this.fireSwing()
	end
	function self.cancel(this: any)
		this.generation += 1
		this:_stopProcedural()
	end
	function self.destroy(this: any)
		this:cancel()
		this.destroyed = true
	end
	return self
end

-- ===== refactored implementation under test =====

local function newRefactored(s: any, world: any): any
	local writerModule = loadWriterModule(s, world.signal)
	local animatorModule = s.load("src/client/MeleeAnimator.luau", {
		game = fakeGame(s, world.signal),
		script = NO_SHIELD_WATCH,
		require = passThrough,
		CFrame = s.CFrame,
		print = function() end,
	})
	animatorModule.setClock(function()
		return world.time
	end)
	local writer = writerModule.new(world.character)
	return animatorModule.new(world.character, world.fireSwing, world.playDefault, writer)
end

-- ===== differential driver =====

local function animatorPose(CFrame: any, frame: number, index: number): any
	return CFrame.new(0, 0.01 * (index % 3), 0)
		* CFrame.fromEulerAnglesYXZ(0.02 * ((frame + index) % 7), 0.03 * (index % 4), 0.01 * (frame % 5))
end

local function snapshot(world: any): any
	local joints = {}
	for _, joint in ipairs(world.joints) do
		joints[joint.Name] = { cf = joint.data.Transform, writes = joint.data.writes }
	end
	return {
		joints = joints,
		trail = world.trail.Enabled,
		connections = #world.signal.connections,
		fired = world.fired,
		defaults = world.defaults,
	}
end

local SCRIPTS: { [string]: { { any } } } = {
	ending = {
		{ 0, "swing", 0 },
		{ 6, "move", 1 },
		{ 8, "throttle", true },
		{ 10, "throttle", false },
		{ 10, "move", 0 },
		{ 14, "move", 1 },
		{ 15, "move", 0 },
		{ 28, "throttle", true },
		{ 31, "throttle", false },
		{ 52, "swing", 0 },
		{ 52, "move", 1 },
		{ 60, "move", 0 },
	},
	reswing = {
		{ 0, "swing", 0 },
		{ 5, "move", 1 },
		{ 12, "swing", 1 },
		{ 20, "cancel" },
		{ 24, "swing", 0 },
		{ 26, "throttle", true },
		{ 30, "cancel" },
		{ 31, "throttle", false },
		{ 35, "swing", 2 },
		{ 40, "move", 0 },
	},
	lifecycle = {
		{ 0, "swing", 0 },
		{ 3, "move", 1 },
		{ 10, "cancel" }, -- death is no longer equal on purpose: a dead body keeps its pose (own case below)
		{ 15, "swing", 0 },
		{ 22, "parent", false },
		{ 26, "parent", true },
		{ 27, "swing", 1 },
		{ 33, "destroy" },
		{ 35, "swing", 0 },
	},
}
local FRAMES = 110
local REWRITES = {
	always = function(_: number): boolean
		return true
	end,
	never = function(_: number): boolean
		return false
	end,
	alternating = function(frame: number): boolean
		return frame % 2 == 0
	end,
}

local function applyEvent(s: any, world: any, impl: any, event: any, weaponType: string, step: number)
	local action = event[2]
	if action == "swing" then
		local config = s.animations.getConfig(weaponType)
		local index = (step - 1 + event[3]) % #config.steps + 1
		impl:_start(world.tool, weaponType, config, { step = index, sendAt = -1 })
	elseif action == "cancel" then
		impl:cancel()
	elseif action == "destroy" then
		impl:destroy()
	elseif action == "move" then
		world.humanoid.MoveDirection = { Magnitude = event[3] }
	elseif action == "throttle" then
		world.animator.EvaluationThrottled = event[3]
	elseif action == "parent" then
		world.character.Parent = if event[3] then {} else nil
	end
end

local function compare(label: string, frame: number, a: any, b: any)
	local where = string.format("%s frame %d", label, frame)
	assert(a.trail == b.trail, where .. " trail " .. tostring(a.trail) .. " vs " .. tostring(b.trail))
	assert(
		a.connections == b.connections,
		where .. " connections " .. a.connections .. " vs " .. b.connections
	)
	assert(a.fired == b.fired and a.defaults == b.defaults, where .. " sends/default slashes")
	for name, joint in pairs(a.joints) do
		local other = b.joints[name]
		assert(other ~= nil, where .. " joint " .. name .. " missing")
		assert(
			joint.writes == other.writes,
			string.format("%s %s writes %d vs %d", where, name, joint.writes, other.writes)
		)
		assert(joint.cf == other.cf, string.format("%s %s Transform differs", where, name))
	end
end

-- Runs one scenario on both implementations in identical fake worlds; returns frames and module writes seen.
local function differential(
	s: any,
	label: string,
	variant: string,
	weaponType: string,
	step: number,
	script: any,
	rewrites: (number) -> boolean
): (number, number)
	local worlds = { newWorld(s.CFrame, variant), newWorld(s.CFrame, variant) }
	local impls = { newReference(s, worlds[1]), newRefactored(s, worlds[2]) }
	local dt = 1 / 60
	local totalWrites = 0
	for frame = 0, FRAMES do
		for side = 1, 2 do
			local world = worlds[side]
			for _, event in ipairs(script) do
				if event[1] == frame then
					applyEvent(s, world, impls[side], event, weaponType, step)
				end
			end
			world.time += dt
			if rewrites(frame) and not world.animator.EvaluationThrottled then
				for index, joint in ipairs(world.joints) do
					joint.data.Transform = animatorPose(s.CFrame, frame, index)
				end
			end
			world.signal:fire()
		end
		compare(label, frame, snapshot(worlds[1]), snapshot(worlds[2]))
	end
	for _, joint in ipairs(worlds[2].joints) do
		totalWrites += joint.data.writes
	end
	assert(#worlds[2].signal.connections == 0, label .. " connection left after the scenario")
	return FRAMES + 1, totalWrites
end

local function eachStep(s: any, fn: (string, number) -> ())
	for _, weaponType in ipairs({ "sword", "axe", "spear", "dagger" }) do
		for index in ipairs(s.animations.weapons[weaponType].steps) do
			fn(weaponType, index)
		end
	end
end

-- ===== writer unit helpers =====

local function writerWorld(s: any): (any, any, any)
	local world = newWorld(s.CFrame, "motor")
	local module = loadWriterModule(s, world.signal)
	local writer = module.new(world.character)
	return world, writer, module
end

local function jointNamed(world: any, name: string): any
	for _, joint in ipairs(world.joints) do
		if joint.Name == name then
			return joint
		end
	end
	error("no joint " .. name)
end

local cases: { Case } = {
	{
		name = "jointwriter differential: melee swing equals the pre-refactor driver frame by frame (all steps, rewrite patterns, scripts)",
		run = function(s)
			local runs, frames, writes = 0, 0, 0
			eachStep(s, function(weaponType, step)
				for patternName, rewrites in pairs(REWRITES) do
					for scriptName, script in pairs(SCRIPTS) do
						local label = string.format("%s %d %s %s", weaponType, step, patternName, scriptName)
						local f, w = differential(s, label, "motor", weaponType, step, script, rewrites)
						runs += 1
						frames += f
						writes += w
					end
				end
			end)
			assert(runs == 99, "11 steps x 3 rewrite patterns x 3 scripts, got " .. runs)
			assert(writes > 1000, "the scenarios actually wrote joints (" .. writes .. ")")
		end,
	},
	{
		name = "jointwriter differential: AnimationConstraint rig, missing optional and missing required joint",
		run = function(s)
			for _, variant in ipairs({ "constraint", "noNeck", "noShoulder" }) do
				eachStep(s, function(weaponType, step)
					local label = string.format("%s %s %d", variant, weaponType, step)
					local _, writes = differential(
						s,
						label,
						variant,
						weaponType,
						step,
						SCRIPTS.ending,
						REWRITES.alternating
					)
					if variant == "noShoulder" then
						assert(writes == 0, label .. " required joint missing: nothing written")
					else
						assert(writes > 0, label .. " swing ran")
					end
				end)
			end
			-- noShoulder: both fall back to the default slash (compared per frame above); assert it once directly.
			local world = newWorld(s.CFrame, "noShoulder")
			local impl = newRefactored(s, world)
			impl:_start(world.tool, "sword", s.animations.getConfig("sword"), { step = 1, sendAt = -1 })
			assert(world.defaults == 1 and #world.signal.connections == 0, "default slash, no connection")
		end,
	},
	{
		name = "jointwriter melee swing gates on the cooldown of the weapon that swung, also for a buffered click after it",
		run = function(s)
			local world = newWorld(s.CFrame, "motor")
			local now = 10
			local delayed: { { at: number, run: () -> () } } = {}
			local module = s.load("src/client/MeleeAnimator.luau", {
				game = fakeGame(s, world.signal),
				script = NO_SHIELD_WATCH,
				require = passThrough,
				CFrame = s.CFrame,
				print = function() end,
				os = {
					clock = function()
						return now
					end,
				},
				task = {
					delay = function(seconds: number, run: () -> ())
						table.insert(delayed, { at = now + seconds, run = run })
					end,
				},
			})
			local function advance(to: number)
				now = to
				for i = #delayed, 1, -1 do
					if delayed[i].at <= now + 1e-9 then
						(table.remove(delayed, i) :: any).run()
					end
				end
			end
			local writer = loadWriterModule(s, world.signal).new(world.character)
			local animator = module.new(world.character, world.fireSwing, world.playDefault, writer)
			assert(animator:swing(world.tool, "hammer", 0.95), "hammer swing handled") -- sent at 10.15
			advance(10.15)
			assert(world.fired == 1, "hammer sent")
			animator:cancel() -- unequip
			assert(animator:swing(world.tool, "dagger", 0.45), "dagger click handled")
			advance(10.8)
			assert(world.fired == 1, "the dagger waits for the hammer cooldown")
			animator:swing(world.tool, "dagger", 0.45) -- buffered: the send is due at 10.15 + 0.95 + 0.05
			advance(11.05)
			advance(11.14)
			assert(world.fired == 1, "not before 11.15")
			advance(11.16)
			assert(world.fired == 2, "dagger sent once ready")
			assert(
				math.abs(s.combo.nextReadyAt(animator.state) - 11.65) < 1e-6,
				"now the dagger cooldown counts"
			)
			animator:recordSend(0.95) -- another tool swung at 11.16
			assert(math.abs(s.combo.nextReadyAt(animator.state) - 12.16) < 1e-6, "recorded with its cooldown")
			animator:destroy()
		end,
	},
	{
		name = "jointwriter melee with a nil writer soft-fails: no procedural swing, no error",
		run = function(s)
			local world = newWorld(s.CFrame, "motor")
			local module = s.load("src/client/MeleeAnimator.luau", {
				game = fakeGame(s, world.signal),
				script = NO_SHIELD_WATCH,
				require = passThrough,
				CFrame = s.CFrame,
				print = function() end,
			})
			local animator = module.new(world.character, world.fireSwing, world.playDefault)
			assert(
				animator:swing(world.tool, "sword") == false,
				"procedural-only weapon: caller keeps default path"
			)
			assert(animator:_startProcedural("sword", 1) == false, "no writer: nothing started")
			animator:cancel()
			animator:destroy()
			assert(#world.signal.connections == 0, "no connection")
			for _, joint in ipairs(world.joints) do
				assert(joint.data.writes == 0, "no joint written")
			end
		end,
	},
	{
		name = "jointwriter baseline capture and external-write detection (Animator rewrite is the new baseline)",
		run = function(s)
			local CFrame = s.CFrame
			local world, writer = writerWorld(s)
			local joint = jointNamed(world, "RightShoulder")
			local offset = CFrame.new(0, 1, 0)
			writer:addLayer({
				order = 1,
				joints = { arm = joint },
				apply = function(_: any, below: any)
					return below * offset
				end,
			})
			world.signal:fire()
			assert(
				joint.data.Transform == offset and joint.data.writes == 1,
				"baseline identity, offset written"
			)
			world.signal:fire()
			assert(
				joint.data.Transform == offset,
				"no Animator rewrite: cached baseline reused, no accumulation"
			)
			local animated = CFrame.new(5, 0, 0)
			joint.data.Transform = animated -- the Animator rewrote the joint
			world.signal:fire()
			assert(joint.data.Transform == animated * offset, "the Animator output became the baseline")
			assert(writer.states[joint].baseline == animated, "baseline cached")
			assert(joint.data.writes == 3, "one write per frame")
		end,
	},
	{
		name = "jointwriter layers run in ascending order, equal order keeps insertion order",
		run = function(s)
			local CFrame = s.CFrame
			local world, writer = writerWorld(s)
			local joint = jointNamed(world, "Waist")
			local log = {}
			local function layer(name: string, order: number, delta: any)
				writer:addLayer({
					order = order,
					joints = { torso = joint },
					apply = function(key: any, below: any)
						assert(key == "torso", "key passed")
						table.insert(log, name)
						return below * delta
					end,
				})
			end
			local a, b, c =
				CFrame.new(1, 0, 0), CFrame.fromEulerAnglesYXZ(0, math.rad(90), 0), CFrame.new(0, 0, 2)
			layer("melee", 100, c)
			layer("race", 50, b)
			layer("first", 10, a)
			layer("melee2", 100, a)
			world.signal:fire()
			assert(table.concat(log, ",") == "first,race,melee,melee2", table.concat(log, ","))
			assert(
				joint.data.Transform == CFrame.identity * a * b * c * a,
				"each layer receives the value below it"
			)
			assert(#world.signal.connections == 1, "one connection for four layers")
		end,
	},
	{
		name = "jointwriter removeLayer restores synchronously; a still-held joint keeps its state",
		run = function(s)
			local CFrame = s.CFrame
			local world, writer = writerWorld(s)
			local shared = jointNamed(world, "RightElbow")
			local own = jointNamed(world, "RightWrist")
			local untouched = jointNamed(world, "LeftWrist")
			local base = CFrame.new(0, 0, 3)
			shared.data.Transform = base
			own.data.Transform = base
			local lower = writer:addLayer({
				order = 1,
				joints = { elbow = shared },
				apply = function(_: any, below: any)
					return below * CFrame.new(1, 0, 0)
				end,
			})
			local upper = writer:addLayer({
				order = 2,
				joints = { elbow = shared, wrist = own, never = untouched },
				skip = function(key)
					return key == "never"
				end,
				apply = function(_: any, below: any)
					return below * CFrame.new(0, 1, 0)
				end,
			})
			world.signal:fire()
			assert(own.data.Transform == base * CFrame.new(0, 1, 0), "wrist written")
			writer:removeLayer(upper)
			assert(own.data.Transform == base, "restored synchronously, before any frame")
			assert(untouched.data.writes == 0, "never-written joint is not restored")
			assert(writer.states[own] == nil and writer.states[shared] ~= nil, "shared joint still held")
			world.signal:fire()
			assert(
				shared.data.Transform == base * CFrame.new(1, 0, 0),
				"remaining layer composes on the baseline"
			)
			writer:removeLayer(lower)
			assert(shared.data.Transform == base, "last holder restores")
			writer:removeLayer(lower) -- idempotent
			assert(#world.signal.connections == 0, "connection dropped with the last layer")
		end,
	},
	{
		name = "jointwriter skip hands the joint back once; throttled or no Animator ticks without writing",
		run = function(s)
			local CFrame = s.CFrame
			local world, writer = writerWorld(s)
			local joint = jointNamed(world, "Root")
			local skipping, steps, applies, lastWriting = false, 0, 0, nil
			writer:addLayer({
				order = 1,
				joints = { root = joint },
				step = function(writing)
					steps += 1
					lastWriting = writing
				end,
				skip = function()
					return skipping
				end,
				apply = function(_: any, below: any)
					applies += 1
					return below * CFrame.new(0, 2, 0)
				end,
			})
			world.signal:fire()
			assert(joint.data.writes == 1, "written")
			world.animator.EvaluationThrottled = true
			world.signal:fire()
			assert(
				steps == 2 and lastWriting == false and applies == 1 and joint.data.writes == 1,
				"throttled: tick only"
			)
			world.animator.EvaluationThrottled = false
			local animator = world.animator
			table.remove(world.humanoid.children, table.find(world.humanoid.children, animator))
			world.signal:fire()
			assert(steps == 3 and lastWriting == false and joint.data.writes == 1, "no Animator: tick only")
			parentTo(animator, world.humanoid)
			skipping = true
			world.signal:fire()
			assert(
				joint.data.writes == 2 and joint.data.Transform == CFrame.identity,
				"handed back once (baseline)"
			)
			world.signal:fire()
			assert(joint.data.writes == 2, "then left alone")
			assert(writer.states[joint].lastWritten == nil, "lastWritten cleared")
		end,
	},
	{
		name = "jointwriter watch sees the value below the layer in every written frame, also while skipped",
		run = function(s)
			local CFrame = s.CFrame
			local world, writer = writerWorld(s)
			local joint = jointNamed(world, "Waist")
			local seen, watched = nil, 0
			local shift = 1
			writer:addLayer({
				order = 1,
				joints = { waist = joint },
				skip = function()
					return shift == 0
				end,
				apply = function(_: any, below: any)
					return below * CFrame.new(shift, 0, 0)
				end,
			})
			writer:addLayer({
				order = 2,
				joints = { waist = joint },
				skip = function()
					return true
				end,
				watch = function(key, below)
					assert(key == "waist", "key")
					seen = below
					watched += 1
				end,
				apply = function()
					error("skipped layer applied")
				end,
			})
			world.signal:fire()
			assert(seen == CFrame.new(1, 0, 0) and joint.data.Transform == seen, "value of the layer below")
			shift = 0
			world.signal:fire()
			assert(seen == CFrame.identity, "baseline when no layer contributes")
			local writes = joint.data.writes
			world.signal:fire()
			assert(watched == 3 and joint.data.writes == writes, "watching writes nothing")
			world.animator.EvaluationThrottled = true
			world.signal:fire()
			assert(watched == 3, "not in a throttled frame")
		end,
	},
	{
		name = "jointwriter in-frame self-removal: restored, not applied, other layers still run",
		run = function(s)
			local CFrame = s.CFrame
			local world, writer = writerWorld(s)
			local a = jointNamed(world, "LeftShoulder")
			local b = jointNamed(world, "LeftElbow")
			local frames, removed = 0, nil
			local selfRemoving
			selfRemoving = writer:addLayer({
				order = 1,
				joints = { a = a },
				step = function()
					frames += 1
					if frames == 2 then
						writer:removeLayer(selfRemoving)
						removed = a.data.Transform
					end
				end,
				apply = function(_: any, below: any)
					assert(frames < 2, "never applied after removal")
					return below * CFrame.new(1, 0, 0)
				end,
			})
			local other = writer:addLayer({
				order = 2,
				joints = { b = b },
				apply = function(_: any, below: any)
					return below * CFrame.new(0, 1, 0)
				end,
			})
			world.signal:fire()
			world.signal:fire()
			assert(removed == CFrame.identity, "restored inside the frame")
			assert(
				a.data.writes == 2 and b.data.writes == 2,
				"a written once and restored once; b every frame"
			)
			writer:removeLayer(other)
			assert(#world.signal.connections == 0, "no connection left")
			local last
			last = writer:addLayer({
				order = 1,
				joints = {},
				step = function()
					writer:removeLayer(last)
				end,
				apply = function(_: any, below: any)
					return below
				end,
			})
			assert(#world.signal.connections == 1, "lazy reconnect")
			world.signal:fire()
			assert(#world.signal.connections == 0, "self-removal of the last layer disconnects")
		end,
	},
	{
		name = "jointwriter resolve: Motor6D and AnimationConstraint, drives() check, missing required is nil",
		run = function(s)
			local world, writer = writerWorld(s)
			local map = writer:resolve({
				{ key = "arm", part = "RightUpperArm", joint = "RightShoulder" },
				{ key = "head", part = "Head", joint = "NoSuchJoint", optional = true },
			})
			assert(
				map and map.arm == jointNamed(world, "RightShoulder") and map.head == nil,
				"optional left out"
			)
			assert(
				writer:resolve({ { key = "x", part = "RightUpperArm", joint = "NoSuchJoint" } }) == nil,
				"required missing"
			)
			assert(
				writer:resolve({ { key = "x", part = "NoSuchPart", joint = "RightShoulder" } }) == nil,
				"no part"
			)
			assert(writer:resolve({ { key = "x", part = "RightUpperArm" } }) == nil, "no joint name")
			-- A joint with the right name that drives another part is not taken.
			assert(writer:jointFor("LeftUpperArm", "RightShoulder") == nil, "drives() check")
			local constraintWorld = newWorld(s.CFrame, "constraint")
			local module = loadWriterModule(s, constraintWorld.signal)
			local cw = module.new(constraintWorld.character)
			local joint = cw:jointFor("Head", "Neck")
			assert(
				joint and joint.ClassName == "AnimationConstraint",
				"AnimationConstraint found by descendant search"
			)
			-- Not cached: a replaced joint is found on the next call.
			local head = constraintWorld.character:FindFirstChild("Head")
			local replacement = newJoint("AnimationConstraint", "Neck", s.CFrame.identity)
			local attachment = newInstance("Attachment", "NeckRigAttachment2")
			parentTo(attachment, head)
			replacement.Attachment1 = attachment
			joint.Attachment1 = nil
			parentTo(replacement, head)
			assert(cw:jointFor("Head", "Neck") == replacement, "re-resolved per call, no joint cache")
		end,
	},
	{
		name = "jointwriter dead character: no write and no restore, settle still writes; alive restores",
		run = function(s)
			for _, how in ipairs({ "remove", "destroy", "frame" }) do
				for _, health in ipairs({ 100, 0 }) do
					local world, writer = writerWorld(s)
					local joint = jointNamed(world, "Root")
					local posed = s.CFrame.new(0, -0.5, 0)
					local skipping = false
					local layer = writer:addLayer({
						order = 1,
						joints = { root = joint },
						skip = function(): boolean
							return skipping
						end,
						apply = function(): any
							return posed
						end,
					})
					world.signal:fire()
					assert(joint.data.Transform == posed, "posed while alive")
					world.humanoid.Health = health
					if how == "remove" then
						writer:removeLayer(layer)
					elseif how == "destroy" then
						writer:destroy()
					else
						skipping = true -- the hand-back path
						world.signal:fire()
					end
					local expected = if health > 0 then s.CFrame.identity else posed
					local label = how .. " at health " .. health
					assert(joint.data.Transform == expected, label)
					assert(joint.data.writes == (if health > 0 then 2 else 1), label .. " writes")
					if health <= 0 then
						writer:settle(joint, s.CFrame.identity)
						world.signal:fire()
						assert(joint.data.Transform == s.CFrame.identity, label .. " settled and left alone")
					end
				end
			end
		end,
	},
	{
		name = "jointwriter destroy restores, disconnects and soft-fails afterwards",
		run = function(s)
			local CFrame = s.CFrame
			local world, writer = writerWorld(s)
			assert(#world.signal.connections == 0, "lazy: no connection without layers")
			local joint = jointNamed(world, "Neck")
			writer:addLayer({
				order = 1,
				joints = { neck = joint },
				apply = function(_: any, below: any)
					return below * CFrame.new(0, 0, 1)
				end,
			})
			world.signal:fire()
			writer:destroy()
			assert(joint.data.Transform == CFrame.identity, "restored")
			assert(#world.signal.connections == 0, "disconnected")
			assert(writer:addLayer({
				order = 1,
				joints = {},
				apply = function(_: any, below: any)
					return below
				end,
			}) == nil, "addLayer after destroy is nil")
			assert(writer:resolve({}) == nil, "resolve after destroy is nil")
		end,
	},
	{
		name = "jointwriter forCharacter: one shared writer per character, ended with it, new one afterwards",
		run = function(s)
			local world = newWorld(s.CFrame, "motor")
			local character = world.character
			character.AncestryChanged = newSignal()
			local module = loadWriterModule(s, world.signal)
			local writer = module.forCharacter(character)
			assert(module.forCharacter(character) == writer, "same instance twice")
			assert(#character.AncestryChanged.connections == 1, "one removal connection")
			local other = newWorld(s.CFrame, "motor").character
			other.AncestryChanged = newSignal()
			assert(module.forCharacter(other) ~= writer, "one writer per character")
			local joint = jointNamed(world, "Neck")
			for order = 1, 2 do
				module.forCharacter(character):addLayer({
					order = order,
					joints = { neck = joint },
					apply = function(_: any, below: any)
						return below * s.CFrame.new(0, 1, 0)
					end,
				})
			end
			world.signal:fire()
			assert(#world.signal.connections == 1, "one frame connection for both users")
			character.AncestryChanged:fire()
			assert(module.forCharacter(character) == writer, "reparenting inside the world keeps it")
			character.Parent = nil
			character.AncestryChanged:fire()
			assert(writer.destroyed and joint.data.Transform == s.CFrame.identity, "destroyed and restored")
			assert(
				#world.signal.connections == 0 and #character.AncestryChanged.connections == 0,
				"nothing connected"
			)
			character.Parent = {}
			assert(module.forCharacter(character) ~= writer, "a returning character gets a new writer")
		end,
	},
}

return cases
