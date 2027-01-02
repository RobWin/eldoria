--!strict
-- Visible crouch and dodge roll: pure maths of src/shared/Eldoria/MovementPose.luau (checked with an own forward
-- kinematics on an R15-sized box body), layer composition on the real CharacterJointWriter, and the client script
-- EldoriaMovementPose run against fakes. subject = { pose, visualDefs, dash, driver, directional, rules, items, melee, animations, trail, combo, pathReport,
-- grips, defs, CFrame, load(path, env), read }
type Case = { name: string, run: (any) -> () }

local SCALES = { 0.9, 1, 1.1 }
local DIRECTIONS: { [string]: any } = {
	forward = { x = 0, z = -1 },
	back = { x = 0, z = 1 },
	right = { x = 1, z = 0 },
	left = { x = -1, z = 0 },
	diagonal = { x = math.sqrt(0.5), z = -math.sqrt(0.5) },
}

-- key -> { c0, c1, size } of the classic R15 block body (right limbs mirror the left ones).
local BODY: { [string]: any } = {
	LowerTorso = { { 0, -1, 0 }, { 0, -0.2, 0 }, { 2, 0.4, 1 } },
	UpperTorso = { { 0, 0.2, 0 }, { 0, -0.8, 0 }, { 2, 1.6, 1 } },
	Head = { { 0, 0.8, 0 }, { 0, -0.6, 0 }, { 1.2, 1.2, 1.2 } },
}
for side: string, sign in pairs({ Left = -1, Right = 1 } :: { [string]: number }) do
	BODY[side .. "UpperArm"] = { { sign, 0.563, 0 }, { -0.5 * sign, 0.394, 0 }, { 1, 1.169, 1 } }
	BODY[side .. "LowerArm"] = { { 0, -0.334, 0 }, { 0, 0.259, 0 }, { 1, 1.052, 1 } }
	BODY[side .. "Hand"] = { { 0, -0.501, 0 }, { 0, 0.125, 0 }, { 1, 0.3, 1 } }
	BODY[side .. "UpperLeg"] = { { 0.5 * sign, -0.2, 0 }, { 0, 0.421, 0 }, { 1, 1.217, 1 } }
	BODY[side .. "LowerLeg"] = { { 0, -0.401, 0 }, { 0, 0.379, 0 }, { 1, 1.193, 1 } }
	BODY[side .. "Foot"] = { { 0, -0.547, 0 }, { 0, 0.102, 0 }, { 1, 0.3, 1 } }
end

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number, tolerance: number): boolean
	return math.abs(a - b) <= tolerance
end

-- scale: one number or { width, height, depth }.
local function measured(CFrame: any, scale: any): { [string]: any }
	local out: { [string]: any } = {}
	local axes: { number } = if type(scale) == "table" then scale else { scale, scale, scale }
	local sx, sy, sz = axes[1], axes[2], axes[3]
	for key, data in pairs(BODY) do
		local c0, c1, size = data[1], data[2], data[3]
		out[key] = {
			c0 = CFrame.new(c0[1] * sx, c0[2] * sy, c0[3] * sz),
			c1 = CFrame.new(c1[1] * sx, c1[2] * sy, c1[3] * sz),
			width = size[1] * sx,
			height = size[2] * sy,
			depth = size[3] * sz,
		}
	end
	return out
end

-- Own forward kinematics: part frames relative to the root part for Transforms[key].
local function kinematics(s: any, body: any, transforms: any): { [string]: any }
	local frames: { [string]: any } = {}
	for _, part in ipairs(s.pose.PARTS) do
		local entry = body[part.key]
		local parent = if part.parent then frames[part.parent] else s.CFrame.identity
		frames[part.key] = parent
			* entry.c0
			* (transforms[part.key] or s.CFrame.identity)
			* entry.c1:Inverse()
	end
	return frames
end

local function cornersLow(s: any, frame: any, entry: any): (number, number)
	local low, high = math.huge, -math.huge
	for _, x in ipairs({ -0.5, 0.5 }) do
		for _, y in ipairs({ -0.5, 0.5 }) do
			for _, z in ipairs({ -0.5, 0.5 }) do
				local corner = frame * s.CFrame.new(x * entry.width, y * entry.height, z * entry.depth)
				low, high = math.min(low, corner.Y), math.max(high, corner.Y)
			end
		end
	end
	return low, high
end

local function bodyLow(s: any, body: any, transforms: any): number
	local low = math.huge
	for key, frame in pairs(kinematics(s, body, transforms)) do
		low = math.min(low, (cornersLow(s, frame, body[key])))
	end
	return low
end

local function rollTransforms(s: any, frame: any, below: any): any
	local out = {}
	for key in pairs(BODY) do
		out[key] = s.pose.applyRoll(frame, key, below[key] or s.CFrame.identity)
	end
	return out
end

-- The crouch layers over the transforms below. gait nil = standing.
local function crouchTransforms(s: any, rig: any, weight: number, below: any, gait: any?): any
	local crouch = s.pose.solveCrouch(rig, weight, gait)
	local out = {}
	for key in pairs(BODY) do
		out[key] = s.pose.applyCrouch(crouch, key, below[key] or s.CFrame.identity)
	end
	return out
end

local function legPose(s: any, side: string, out: any, hip: number, knee: number, ankle: number)
	for name, degrees in pairs({ UpperLeg = hip, LowerLeg = knee, Foot = ankle } :: { [string]: number }) do
		out[side .. name] = s.CFrame.fromEulerAnglesYXZ(math.rad(degrees), 0, 0)
	end
end

local function sameFrame(a: any, b: any, tolerance: number): boolean
	local left, right = { a:GetComponents() }, { b:GetComponents() }
	for index, value in ipairs(left) do
		if not near(value, right[index], tolerance) then
			return false
		end
	end
	return true
end

-- The WoodenShield disc as EquipmentVisuals welds it to the limb: C0 = offset x limb size, then the part rotation.
local function shieldWeld(s: any, body: any): any
	local spec = s.visualDefs.get("WoodenShield")
	local p = spec.parts[1]
	expect(p.attachTo == "LeftLowerArm", "shield sits on the left forearm")
	local size = body.LeftLowerArm
	local c0 = s.CFrame.new(p.offset.x * size.width, p.offset.y * size.height, p.offset.z * size.depth)
	local rot = p.rotation
	if rot then
		c0 = c0 * s.CFrame.Angles(math.rad(rot.x), math.rad(rot.y), math.rad(rot.z))
	end
	return c0
end

-- ===== fakes =====

local function newSignal(): any
	local signal: any = { connections = {} }
	function signal.Connect(_: any, fn: any): any
		local connection: any = { fn = fn }
		function connection.Disconnect(self: any)
			local index = table.find(signal.connections, self)
			if index then
				table.remove(signal.connections, index)
			end
		end
		table.insert(signal.connections, connection)
		return connection
	end
	function signal.fire(_: any, ...: any)
		for _, connection in ipairs(table.clone(signal.connections)) do
			if table.find(signal.connections, connection) then
				connection.fn(...)
			end
		end
	end
	return signal
end

local function newInstance(className: string, name: string): any
	local inst: any = { ClassName = className, Name = name, children = {} }
	function inst.IsA(_: any, class: string): boolean
		return class == className or (class == "BasePart" and className == "MeshPart")
	end
	function inst.FindFirstChild(_: any, childName: string): any
		for _, child in ipairs(inst.children) do
			if child.Name == childName then
				return child
			end
		end
		return nil
	end
	function inst.WaitForChild(_: any, childName: string): any
		return inst:FindFirstChild(childName)
	end
	function inst.GetAttribute(_: any, _key: string): any
		return nil
	end
	local changed: any = {}
	function inst.GetAttributeChangedSignal(_: any, attribute: string): any
		changed[attribute] = changed[attribute] or newSignal()
		return changed[attribute]
	end
	function inst.FindFirstChildOfClass(_: any, class: string): any
		for _, child in ipairs(inst.children) do
			if child.ClassName == class then
				return child
			end
		end
		return nil
	end
	function inst.GetDescendants(_: any): { any }
		local out = {}
		for _, child in ipairs(inst.children) do
			table.insert(out, child)
			for _, nested in ipairs(child:GetDescendants()) do
				table.insert(out, nested)
			end
		end
		return out
	end
	function inst.IsDescendantOf(_: any, ancestor: any): boolean
		local node = inst.Parent
		while node do
			if node == ancestor then
				return true
			end
			node = node.Parent
		end
		return false
	end
	return inst
end

local function attach(child: any, parent: any): any
	child.Parent = parent
	table.insert(parent.children, child)
	return child
end

local function newJoint(s: any, part: any, name: string, entry: any): any
	local joint = newInstance("Motor6D", name)
	joint.Part1, joint.C0, joint.C1, joint.Transform = part, entry.c0, entry.c1, s.CFrame.identity
	return attach(joint, part)
end

local function newCharacter(s: any, custom: any?): any
	local character = newInstance("Model", "Character")
	character.Parent = {}
	character.AncestryChanged = newSignal()
	character.DescendantAdded = newSignal()
	character.ChildAdded, character.ChildRemoved = newSignal(), newSignal()
	character.attributes = {}
	character.signals = {}
	character.joints = {}
	function character.GetAttribute(_: any, name: string): any
		return character.attributes[name]
	end
	function character.GetAttributeChangedSignal(_: any, name: string): any
		character.signals[name] = character.signals[name] or newSignal()
		return character.signals[name]
	end
	function character.set(name: string, value: any)
		character.attributes[name] = value
		character:GetAttributeChangedSignal(name):fire()
	end
	local body = custom or measured(s.CFrame, 1)
	character.body = body
	for _, part in ipairs(s.pose.PARTS) do
		local inst = attach(newInstance("MeshPart", part.key), character)
		local entry = body[part.key]
		inst.Size = { X = entry.width, Y = entry.height, Z = entry.depth }
		character.joints[part.key] = newJoint(s, inst, part.joint, entry)
	end
	local root = attach(newInstance("MeshPart", "HumanoidRootPart"), character)
	root.CFrame = { LookVector = { X = 0, Y = 0, Z = -1 } }
	root.AssemblyLinearVelocity = { X = 0, Y = 0, Z = 0 }
	character.root = root
	local humanoid = attach(newInstance("Humanoid", "Humanoid"), character)
	humanoid.Health = 100
	humanoid.MoveDirection = { X = 0, Y = 0, Z = 0 }
	character.humanoid = humanoid
	local animator = attach(newInstance("Animator", "Animator"), humanoid)
	animator.EvaluationThrottled = false
	character.tracks = {} -- the playing AnimationTracks
	function animator.GetPlayingAnimationTracks(): { any }
		return table.clone(character.tracks)
	end
	return character
end

local function transformsOf(character: any): any
	local out = {}
	for key, joint in pairs(character.joints) do
		out[key] = joint.Transform
	end
	return out
end

local function loadWriter(s: any, signal: any): any
	return s.load("src/client/CharacterJointWriter.luau", {
		game = {
			GetService = function(): any
				return { PreSimulation = signal }
			end,
		},
	})
end

local function newPlayer(character: any): any
	return {
		CharacterAdded = newSignal(),
		CharacterRemoving = newSignal(),
		Character = character,
		GetAttribute = function() end,
	}
end

-- Runs the real client script. The fake modules ARE their own require result. extra: { modules = { [name] = module },
-- scripts = { client script paths loaded after it }, services = { [name] = any }, storage = { children of
-- ReplicatedStorage }, client = { [name] = client module }, globals = { [name] = any } } for LegStanceCases and BowStanceCases.
local function newClient(s: any, players: { any }, extra: any?): any
	local client: any = {
		time = 100,
		signal = newSignal(), -- PreSimulation
		preAnimation = newSignal(),
		destroying = newSignal(), -- of the client scripts
		delayed = {},
	}
	client.writers = loadWriter(s, client.signal)
	local eldoria = newInstance("Folder", "Eldoria")
	eldoria.children = {
		{ Name = "MovementPose", module = s.pose },
		{ Name = "DodgeDash", module = s.dash },
		{ Name = "RaceGuard", module = s.guard },
		{ Name = "ShieldDefs", module = s.shieldDefs },
		{ Name = "DirectionalMeleeRules", module = s.rules },
		{ Name = "DirectionalPoseData", module = s.directional },
		{ Name = "OrcSwordPoses", module = s.orc },
		{ Name = "HumanSwordPoses", module = s.human },
		{ Name = "RaceSwordPoses", module = s.raceSword },
		{ Name = "ItemData", module = s.items },
	}
	local replicated = newInstance("ReplicatedStorage", "ReplicatedStorage")
	attach(eldoria, replicated)
	client.players = {
		LocalPlayer = players[1],
		PlayerAdded = newSignal(),
		PlayerRemoving = newSignal(),
		GetPlayerFromCharacter = function(_: any, character: any): any
			for _, player in ipairs(players) do
				if player.Character == character then
					return player
				end
			end
			return nil
		end,
		GetPlayers = function()
			return players
		end,
	}
	local services: any = { Players = client.players, ReplicatedStorage = replicated }
	for name, module in pairs(if extra then extra.modules else {}) do
		table.insert(eldoria.children, { Name = name, module = module })
	end
	for name, service in pairs(if extra then extra.services else {}) do
		services[name] = service
	end
	services.RunService = services.RunService or {}
	services.RunService.PreAnimation = client.preAnimation
	for _, child in ipairs(if extra and extra.storage then extra.storage else {}) do
		attach(child, replicated)
	end
	local environment: any = {
		CFrame = s.CFrame,
		game = {
			GetService = function(_: any, name: string): any
				return services[name]
			end,
		},
		script = {
			Destroying = client.destroying,
			Parent = {
				WaitForChild = function(_: any, name: string): any
					local module = if extra and extra.client then extra.client[name] else nil
					if module then
						return { module = module }
					end
					if name == "WalkCycle" then
						return { module = client.walkCycle }
					end
					return { module = if name == "ShieldWatch" then client.shieldWatch else client.writers }
				end,
			},
		},
		require = function(target: any): any
			return target.module
		end,
		workspace = {
			GetServerTimeNow = function(): number
				return client.time
			end,
		},
		os = {
			clock = function(): number
				return client.time
			end,
		},
		task = {
			delay = function(_: number, fn: any): any
				client.delayed[fn] = true
				return fn
			end,
			cancel = function(fn: any)
				client.delayed[fn] = nil
			end,
		},
	}
	for name, value in pairs(if extra and extra.globals then extra.globals else {}) do
		environment[name] = value
	end
	client.shieldWatch = s.load("src/client/ShieldWatch.luau", environment)
	client.walkCycle = s.load("src/client/WalkCycle.luau", environment)
	s.load("src/client/EldoriaMovementPose.client.luau", environment)
	for _, path in ipairs(if extra then extra.scripts else {}) do
		s.load(path, environment)
	end
	function client.frames(count: number, dt: number?)
		for _ = 1, count do
			client.time += dt or 1 / 60
			client.preAnimation:fire()
			client.signal:fire()
		end
	end
	function client.runDelayed()
		local pending = client.delayed
		client.delayed = {}
		for fn in pairs(pending) do
			fn()
		end
	end
	return client
end

local function dodge(client: any, character: any, seq: number, untilOffset: number)
	character.attributes.EldoriaDodgeUntil = client.time + untilOffset
	character.attributes.EldoriaDodgeDuration = 0.25
	character.set("EldoriaDodgeSeq", seq)
end

-- The body whose HumanoidRootPart is 2.57 above the floor, as measured in Studio (WeaponGripCases, GROUND_Y): shorter
-- legs, so the arms and the weapon are nearer to the floor than on the block body.
local function calibratedBody(s: any, scale: any?): any
	local body = measured(s.CFrame, scale or 1)
	local factor = (0.822 + 0.926 - 0.43) / (0.822 + 0.926)
	local function shorten(frame: any): any
		return s.CFrame.new(0, frame.Y * factor, 0)
	end
	for _, side in ipairs({ "Left", "Right" }) do
		for _, limb in ipairs({ "UpperLeg", "LowerLeg" }) do
			local entry = body[side .. limb]
			entry.c1 = shorten(entry.c1)
			entry.height *= factor
		end
		body[side .. "LowerLeg"].c0 = shorten(body[side .. "LowerLeg"].c0)
		body[side .. "Foot"].c0 = shorten(body[side .. "Foot"].c0)
	end
	return body
end

-- Longest reach, butt and half width over every weapon row a pose set is played for, plus the 4.4 prototype sword.
local function weaponEnvelope(s: any, playedType: string): any
	local weaponType = if playedType == "swordDirectional" then "sword" else playedType
	local out = { tip = 0.5, butt = -0.3, half = 0.1 }
	if string.find(weaponType, "sword", 1, true) then
		out = { tip = 4.4, butt = -0.8, half = 0.15 }
	end
	for _, row in ipairs(s.defs.rows) do
		if s.animations.typeFor(row.weaponType, row.id, row.hands == 2) == weaponType then
			out.tip = math.max(out.tip, row.lengthStuds / 2 + row.gripOffsetStuds)
			out.butt = math.min(out.butt, row.gripOffsetStuds - row.lengthStuds / 2)
			out.half = math.max(out.half, row.widthStuds / 2)
		end
	end
	return out
end

-- One swing of a crouched player through the REAL client script, MeleeAnimator and writer; measures the lowest weapon
-- point above the floor in every frame (and in the ready hold before it) and the course of the pelvis height.
local function crouchedSwing(
	s: any,
	model: any,
	weaponType: string,
	step: number,
	moving: boolean,
	fps: number
): any
	local body = if model == "calibrated" then calibratedBody(s) else measured(s.CFrame, model)
	local character = newCharacter(s, body)
	for key, pose in pairs(s.melee.NEUTRAL) do
		character.joints[key].Transform = s.CFrame.fromEulerAnglesYXZ(math.rad(pose.rx), 0, 0)
	end
	if moving then
		character.root.AssemblyLinearVelocity = { X = 0, Y = 0, Z = -8 }
	end
	local client = newClient(s, { newPlayer(character) })
	character.set("EldoriaSneaking", true)
	client.frames(90)

	local envelope = weaponEnvelope(s, weaponType)
	local base = if weaponType == "swordDirectional" then "sword" else string.gsub(weaponType, "2h", "")
	local grip = s.CFrame.new(0, -0.15, 0)
		* s.CFrame.fromEulerAnglesYXZ(math.rad(-90), 0, 0)
		* s.CFrame.fromEulerAnglesYXZ(-math.rad(s.grips.get(base).gripPitchDeg), 0, 0)
	local soleY = s.pose.rig(body).soleY
	local function clearance(): number
		local fist = kinematics(s, body, transformsOf(character)).RightHand * grip
		local low = math.huge
		for _, along in ipairs({ envelope.butt, envelope.tip }) do -- a straight weapon is lowest at an end
			for _, y in ipairs({ -envelope.half, envelope.half }) do
				low = math.min(low, (fist * s.CFrame.new(0, y, -along)).Y)
			end
		end
		return low - soleY
	end
	local function height(): number
		return character.joints.LowerTorso.Transform.Y
	end

	local out =
		{ hold = clearance(), low = math.huge, at = 0, turns = 0, before = height(), highest = height() }
	local modules = {
		MeleeAnimations = s.animations,
		MeleeCombo = s.combo,
		TrailMarkers = s.trail,
		MeleePoseDriver = s.driver,
		MeleePathReport = s.pathReport,
	}
	local animators = s.load("src/client/MeleeAnimator.luau", {
		game = {
			GetService = function(): any
				return { Eldoria = modules }
			end,
		},
		CFrame = s.CFrame,
		script = { Parent = {
			WaitForChild = function(): any
				return client.shieldWatch
			end,
		} },
		require = function(target: any): any
			return target
		end,
	})
	animators.setClock(function(): number
		return client.time
	end)
	local function noop() end
	local animator = animators.new(character, noop, noop, nil, {
		report = noop,
		isMoving = function(): boolean
			return moving
		end,
	})
	local started = client.time
	local tool = newInstance("Tool", "Weapon")
	expect(
		animator:playRemote(tool, weaponType, step, client.writers.forCharacter(character)),
		"swing started"
	)
	-- At weight 1 the root height is the crouch alone (the melee height is replaced), so it shows the course of the raise.
	local rising, previous = true, height()
	for _ = 1, math.floor((1.1 + s.driver.stepDuration(weaponType, step)) * fps) do
		client.frames(1, 1 / fps)
		local value = clearance()
		if value < out.low then
			out.low, out.at = value, client.time - started
		end
		local now = height()
		if math.abs(now - previous) > 1e-4 then
			if (now > previous) ~= rising then
				rising = not rising
				out.turns += 1
			end
			previous = now
		end
		out.highest = math.max(out.highest, now)
	end
	out.after = height()
	return out
end

local cases: { Case } = {
	{
		-- Depth change on request of the owner (the old crouch did not look like one): 0.78 instead of 0.65 studs at scale 1,
		-- hip pitch about 62 instead of 55 degrees, so the former bound "drop < 0.7" became the 0.9 cap. The feet are staggered
		-- now: "both flat, exactly below the hip" became "front foot flat, rear foot on its toes".
		name = "MovementPose: the crouch is deep, on the ground at every weight and scale, front foot flat, rear heel up",
		run = function(s)
			for _, scale in ipairs(SCALES) do
				local body = measured(s.CFrame, scale)
				local rig = s.pose.rig(body)
				expect(rig, "rig measured")
				expect(near(rig.thigh, 0.822 * scale, 1e-4), "measured thigh " .. rig.thigh)
				expect(near(rig.shin, 0.926 * scale, 1e-4), "measured shin " .. rig.shin)
				local previousDrop = -1
				for step = 0, 20 do
					local weight = step / 20
					local crouch = s.pose.solveCrouch(rig, weight)
					-- The first 5 % may tip the block sole by 0.002 studs before the bend lowers the pelvis.
					expect(
						crouch.drop > previousDrop or (weight < 0.1 and crouch.drop > -0.003),
						"the drop grows, w=" .. weight .. " " .. crouch.drop
					)
					expect(
						crouch.drop <= s.pose.MAX_DROP and s.pose.MAX_DROP <= 0.9,
						"hard cap: " .. crouch.drop
					)
					previousDrop = crouch.drop
					local frames = kinematics(s, body, s.pose.crouchPose(crouch))
					local left = cornersLow(s, frames.LeftFoot, body.LeftFoot) - rig.soleY
					local right = cornersLow(s, frames.RightFoot, body.RightFoot) - rig.soleY
					expect(near(math.min(left, right), 0, 1e-3), "a foot on the ground, w=" .. weight)
					expect(
						math.max(left, right) < 0.09,
						"the other one at most a little above it, w=" .. weight
					)
				end
				expect(near(previousDrop, 0.78 * scale, 0.01), "full depth: " .. previousDrop)
				local pose = s.pose.crouchPose(s.pose.solveCrouch(rig, 1))
				local frames = kinematics(s, body, pose)
				local pitches = 0
				for _, side in ipairs({ "Left", "Right" }) do
					local low, high = cornersLow(s, frames[side .. "Foot"], body[side .. "Foot"])
					expect(near(low, rig.soleY, 1e-3), "both feet on the ground at full weight")
					local tilt = high - low - body[side .. "Foot"].height
					expect(
						if side == "Left" then tilt < 0.13 * scale else tilt > 0.2 * scale,
						"heel " .. tilt
					)
					local thigh = frames[side .. "UpperLeg"] * s.CFrame.new(0, -1, 0)
					local hip = frames[side .. "UpperLeg"]
					pitches += math.deg(math.atan2(hip.Z - thigh.Z, hip.Y - thigh.Y)) / 2
				end
				expect(pitches > 55 and pitches < 70, "mean hip pitch " .. pitches)
				expect(frames.RightFoot.Z - frames.LeftFoot.Z > 0.3 * scale, "staggered")
				expect(frames.RightFoot.X - frames.LeftFoot.X > 1.2 * scale, "wider than standing")
				local up = frames.UpperTorso * s.CFrame.new(0, 1, 0)
				local lean = math.deg(math.atan2(frames.UpperTorso.Z - up.Z, up.Y - frames.UpperTorso.Y))
				expect(lean >= 25 and lean <= 30, "torso lean " .. lean)
				expect(frames.LeftHand.Z < frames.LeftUpperArm.Z, "arms in front")
				local floor = bodyLow(s, body, pose) - rig.soleY
				expect(floor > -0.2, "shin corner " .. floor)
			end
		end,
	},
	{
		name = "MovementPose: long legs are capped, unreachable targets give finite joints, a degenerate rig is nil",
		run = function(s)
			local long = s.pose.rig(measured(s.CFrame, 2))
			expect(near(s.pose.solveCrouch(long, 1).drop, s.pose.MAX_DROP, 1e-3), "hard cap")
			local body = measured(s.CFrame, 1)
			body.LeftLowerLeg.c0 = body.LeftUpperLeg.c1
			expect(s.pose.rig(body) == nil, "a thigh without length")
			body = measured(s.CFrame, 1)
			body.RightFoot.c1 = s.CFrame.new(0, 0 / 0, 0)
			expect(s.pose.rig(body) == nil, "a foot frame that is not finite")
			-- Very unequal bones: the targets are partly out of reach.
			body = measured(s.CFrame, 1)
			for _, side in ipairs({ "Left", "Right" }) do
				body[side .. "Foot"].c0 = s.CFrame.new(0, 0.2, 0)
			end
			local rig = s.pose.rig(body)
			for _, raise in ipairs({ 0, 0.6 }) do
				for step = 0, 40 do
					local gait = s.pose.newGait()
					gait.phase, gait.x, gait.z, gait.raise = step / 40, 5, -6, raise
					for key, frame in pairs(s.pose.crouchPose(s.pose.solveCrouch(rig, 1, gait))) do
						for _, value in ipairs({ frame:GetComponents() }) do
							expect(value == value and math.abs(value) < 10, "finite: " .. key)
						end
					end
				end
			end
			local gait = s.pose.newGait()
			s.pose.stepGait(rig, gait, 0 / 0, 0, 0, 1 / 60)
			expect(gait.x == 0 and gait.phase == 0, "a NaN velocity is ignored")
		end,
	},
	{
		name = "MovementPose: crouch over the bent idle legs keeps the feet on the ground (Studio: 0.33 studs float)",
		run = function(s)
			local body = measured(s.CFrame, 1)
			local rig = s.pose.rig(body)
			local below: { [string]: any } = { LowerTorso = s.CFrame.new(0, -0.09, 0) }
			for _, side in ipairs({ "Left", "Right" }) do
				legPose(s, side, below, 18, -33, 15) -- default idle, measured in Studio
			end
			for _, sample in ipairs({
				{ 1, 0.05 },
				{ 0.75, 0.09 },
				{ 0.5, 0.09 },
				{ 0.25, 0.09 },
				{ 0, 0.05 },
			}) do
				local weight, tolerance = sample[1], sample[2]
				local frames = kinematics(s, body, crouchTransforms(s, rig, weight, below))
				for _, side in ipairs({ "LeftFoot", "RightFoot" }) do
					local float = cornersLow(s, frames[side], body[side]) - rig.soleY
					expect(
						near(float, 0, tolerance),
						string.format("w=%.2f: feet off by %.3f", weight, float)
					)
				end
			end
		end,
	},
	{
		name = "MovementPose: crouch over a bent asymmetric walking pose keeps the stance foot on the ground",
		run = function(s)
			-- Weight 1 instead of 0.55: the crouch no longer fades while walking, it has its own walk cycle.
			local body = measured(s.CFrame, 1)
			local rig = s.pose.rig(body)
			for _, stance in ipairs({ "Left", "Right" }) do
				local below: { [string]: any } = {}
				legPose(s, stance, below, 12, -20, 8)
				legPose(s, if stance == "Left" then "Right" else "Left", below, 5, -55, 10)
				-- The walk cycle itself has its stance foot on the ground.
				local foot = stance .. "Foot"
				local lift = cornersLow(s, kinematics(s, body, below)[foot], body[foot]) - rig.soleY
				below.LowerTorso = s.CFrame.new(0, -lift, 0)
				local frames = kinematics(s, body, crouchTransforms(s, rig, 1, below))
				local float = cornersLow(s, frames[foot], body[foot]) - rig.soleY
				expect(near(float, 0, 0.06), string.format("%s stance foot off by %.3f", stance, float))
			end
		end,
	},
	{
		name = "MovementPose: crouch keeps the melee root twist and lunge and replaces only the height",
		run = function(s)
			local rig = s.pose.rig(measured(s.CFrame, 1))
			local twist = s.CFrame.fromEulerAnglesYXZ(0, 0.4, 0)
			for _, weight in ipairs({ 0, 0.55, 1 }) do
				local drop = s.pose.solveCrouch(rig, weight).drop
				local out = crouchTransforms(s, rig, weight, {
					LowerTorso = s.CFrame.new(0.1, -0.2, -0.3) * twist,
				}).LowerTorso
				expect(
					sameFrame(out, s.CFrame.new(0.1, out.Y, -0.3) * twist, 1e-5),
					"yaw, X and Z survive, w=" .. weight
				)
				-- At partial weight the drop comes from legs blended out of the bend that belongs to the height below, so
				-- the root is lower than the plain sum (the feet would float), but never lower than the full crouch.
				local sum = (1 - weight) * -0.2 - drop
				if weight == 0 or weight == 1 then
					expect(near(out.Y, sum, 1e-5), "height replaced, w=" .. weight)
				else
					expect(out.Y < sum and out.Y > -rig.drop, "height between, w=" .. weight .. " " .. out.Y)
				end
			end
		end,
	},
	{
		name = "MovementPose: the roll rebuilds exactly the crouch layer below it, also mid-stride and during a swing",
		run = function(s)
			local body = measured(s.CFrame, 1)
			local rig = s.pose.rig(body)
			for step = 0, 20 do
				local gait = s.pose.newGait()
				gait.phase, gait.x, gait.z = step / 20, 3, -7
				gait.raise = if step % 2 == 0 then 0 else 0.3
				for _, weight in ipairs({ 0.3, 1 }) do
					local crouch = s.pose.solveCrouch(rig, weight, gait)
					local layer = crouchTransforms(s, rig, weight, {}, gait)
					local pose = s.pose.crouchPose(crouch)
					for key, frame in pairs(layer) do
						expect(sameFrame(frame, pose[key], 1e-6), "layer and roll agree: " .. key)
					end
					for _, t in ipairs({ 1e-4, 1 - 1e-4 }) do
						local frame = s.pose.roll(rig, t, DIRECTIONS.forward, crouch)
						expect(
							sameFrame(frame.root, s.CFrame.identity, 0.02),
							"no jump at the ends mid-stride"
						)
					end
					for t = 1, 9 do
						local frame = s.pose.roll(rig, t / 10, DIRECTIONS.left, crouch)
						local low = bodyLow(s, body, rollTransforms(s, frame, layer)) - rig.soleY
						expect(low > -0.21 and low < 0.01, "rolls on the ground mid-stride: " .. low)
					end
				end
			end
		end,
	},
	{
		name = "MovementPose sneak walk: the stance foot does not slip, the other one is lifted, all directions and scales",
		run = function(s)
			local worst, dip, separation, highest = 0, 0, math.huge, 0
			for _, scale in ipairs(SCALES) do
				local body = measured(s.CFrame, scale)
				local rig = s.pose.rig(body)
				for name, dir in pairs(DIRECTIONS) do
					for _, speed in ipairs({ 1, 3, 8 }) do
						local gait = s.pose.newGait()
						gait.x, gait.z = dir.x * speed, dir.z * speed
						local dt = 1 / 120
						local travelled = 0
						local planted: { [string]: any } = {}
						local both, steps = 0, 0
						for _ = 1, 240 do
							s.pose.stepGait(rig, gait, dir.x * speed, 0, dir.z * speed, dt)
							travelled += speed * dt
							local transforms = crouchTransforms(s, rig, 1, {}, gait)
							local frames = kinematics(s, body, transforms)
							dip = math.min(dip, bodyLow(s, body, transforms) - rig.soleY)
							separation =
								math.min(separation, (frames.RightFoot.X - frames.LeftFoot.X) / scale)
							local down = 0
							for _, side in ipairs({ "LeftFoot", "RightFoot" }) do
								local low = cornersLow(s, frames[side], body[side]) - rig.soleY
								highest = math.max(highest, low / scale)
								expect(low > -1e-3, "never below the floor")
								local toe = frames[side] * s.CFrame.new(0, -0.15 * scale, -0.5 * scale)
								local x, z = toe.X + dir.x * travelled, toe.Z + dir.z * travelled
								local at = planted[side]
								if low < 5e-5 then -- the lift starts smoothly: a larger bound would count it as planted
									down += 1
									planted[side] = at or { x = x, z = z }
									if at then
										worst = math.max(worst, math.sqrt((x - at.x) ^ 2 + (z - at.z) ^ 2))
									end
								elseif at then
									planted[side] = nil
									steps += 1
								end
							end
							expect(down > 0, name .. ": one foot always carries")
							both += down - 1
						end
						expect(steps >= 2 and both > 0, name .. ": the feet alternate with double support")
					end
				end
			end
			expect(worst < 0.02, "stance foot slip in studs: " .. worst)
			expect(dip > -0.2, "shin corner: " .. dip)
			expect(separation > 0.5, "the legs never cross, ankle distance " .. separation)
			expect(highest > 0.1 and highest < 0.35, "swing foot lift " .. highest)
		end,
	},
	{
		name = "MovementPose sneak walk: continuous in phase, speed and direction, left and right mirrored",
		run = function(s)
			local body = measured(s.CFrame, 1)
			local rig = s.pose.rig(body)
			local function solve(phase: number, x: number, z: number): any
				local gait = s.pose.newGait()
				gait.phase, gait.x, gait.z = phase % 1, x, z
				return kinematics(s, body, s.pose.crouchPose(s.pose.solveCrouch(rig, 1, gait)))
			end
			local function step(a: any, b: any): number
				local most = 0
				for key, frame in pairs(a) do
					local p, q = { frame:GetComponents() }, { b[key]:GetComponents() }
					for index, value in ipairs(p) do
						most = math.max(most, math.abs(value - q[index]))
					end
				end
				return most
			end
			for _, dir in pairs(DIRECTIONS) do
				for index = 0, 199 do -- includes the wrap 1 -> 0
					local moved = step(
						solve(index / 200, dir.x * 6, dir.z * 6),
						solve((index + 1) / 200, dir.x * 6, dir.z * 6)
					)
					expect(moved < 0.05, "phase step " .. moved)
				end
				for _, phase in ipairs({ 0, 0.3, 0.55, 0.8 }) do
					for index = 0, 199 do
						local a, b = index / 25, (index + 1) / 25
						local moved =
							step(solve(phase, dir.x * a, dir.z * a), solve(phase, dir.x * b, dir.z * b))
						expect(moved < 0.12, "speed step at " .. a .. ": " .. moved)
					end
				end
				for index = 0, 39 do
					local phase = index / 40
					local one = solve(phase, dir.x * 5, dir.z * 5)
					local two = solve(phase + 0.5, -dir.x * 5, dir.z * 5)
					for _, limb in ipairs({ "UpperLeg", "LowerLeg", "Foot" }) do
						local a, b = one["Left" .. limb], two["Right" .. limb]
						expect(
							near(a.X, -b.X, 1e-4) and near(a.Y, b.Y, 1e-4) and near(a.Z, b.Z, 1e-4),
							"mirrored: " .. limb
						)
					end
				end
			end
			for index = 0, 71 do
				local a, b = math.rad(index * 5), math.rad(index * 5 + 5)
				local moved = step(
					solve(0.2, 5 * math.sin(a), 5 * math.cos(a)),
					solve(0.2, 5 * math.sin(b), 5 * math.cos(b))
				)
				expect(moved < 0.25, "direction step " .. moved)
			end
		end,
	},
	{
		name = "MovementPose sneak walk: standstill, airborne, roll and bad frames keep or restart the phase",
		run = function(s)
			local pose = s.pose
			local rig = pose.rig(measured(s.CFrame, 1))
			local gait = pose.newGait()
			local function run(count: number, x: number, y: number, z: number, hold: boolean?)
				for _ = 1, count do
					pose.stepGait(rig, gait, x, y, z, 1 / 60, hold)
				end
			end
			run(60, 0.3, 0, 0)
			expect(gait.phase == 0, "replicated jitter below 0.4 studs/s is standing")
			for key, frame in pairs(crouchTransforms(s, rig, 1, {}, gait)) do
				expect(sameFrame(frame, crouchTransforms(s, rig, 1, {})[key], 1e-6), "standing pose: " .. key)
			end
			run(40, 0, 0, -8)
			local phase = gait.phase
			run(1, 0, 7, -8)
			expect(gait.phase ~= phase, "walking up a slope is not airborne")
			phase = gait.phase
			run(5, 0, 40, -8)
			run(6, 0, 0, -8) -- top of the jump
			run(5, 0, -40, -8)
			expect(gait.phase == phase, "airborne: frozen")
			run(12, 0, 0, -8)
			expect(gait.phase ~= phase, "walks on after landing")
			phase = gait.phase
			run(10, 0, 0, -50, true)
			expect(gait.phase == phase, "frozen during a roll")
			run(60, 0, 0, 0)
			expect(gait.phase == 0 and gait.x == 0 and gait.z == 0, "standstill restarts the cycle")
		end,
	},
	{
		name = "MovementPose: roll is identity at both ends, finite, and turns monotonically through 360 degrees",
		run = function(s)
			local rig = s.pose.rig(measured(s.CFrame, 1))
			for _, dir in pairs(DIRECTIONS) do
				for _, t in ipairs({ 0, 1, 1.5, -1, 0 / 0 }) do
					local frame = s.pose.roll(rig, t, dir, nil)
					expect(frame.root == s.CFrame.identity and frame.weight == 0, "identity at t=" .. t)
				end
				for _, t in ipairs({ 1e-4, 1 - 1e-4 }) do
					for _, crouch in ipairs({ 0, 1 }) do
						local frame = s.pose.roll(rig, t, dir, s.pose.solveCrouch(rig, crouch))
						expect(
							sameFrame(frame.root, s.CFrame.identity, 0.02),
							"continuous at the ends, t=" .. t
						)
					end
				end
			end
			local previous = -1
			for step = 0, 200 do
				local angle = s.pose.rollAngle(step / 200)
				expect(angle == angle and angle > previous, "strictly monotonic")
				previous = angle
				for _, value in ipairs({
					s.pose
						.roll(rig, step / 200, DIRECTIONS.left, s.pose.solveCrouch(rig, 1)).root
						:GetComponents(),
				}) do
					expect(value == value and math.abs(value) < 10, "finite")
				end
			end
			expect(s.pose.rollAngle(0) == 0 and near(previous, 2 * math.pi, 1e-9), "0 to 360 degrees")
			local atDashEnd = s.pose.rollAngle(0.25 / s.pose.rollDuration(0.25)) / (2 * math.pi)
			expect(near(atDashEnd, 0.7, 0.02), "about 70 % when the dash ends: " .. atDashEnd)
			expect(near(s.pose.rollDuration(0.25), 0.45, 1e-9), "1.8 x published")
			expect(s.pose.rollDuration(0.1) == 0.4 and s.pose.rollDuration(0.5) == 0.6, "clamped")
		end,
	},
	{
		name = "MovementPose: at a quarter turn the head has moved toward the roll direction",
		run = function(s)
			local body = measured(s.CFrame, 1)
			local rig = s.pose.rig(body)
			local t = 0
			while s.pose.rollAngle(t) < math.pi / 2 do
				t += 0.001
			end
			for name: string, dir in pairs(DIRECTIONS) do
				local transforms = rollTransforms(s, s.pose.roll(rig, t, dir, nil), {})
				local head = kinematics(s, body, transforms).Head
				local along = head.X * dir.x + head.Z * dir.z
				expect(along > 0.5, name .. ": head toward the direction, got " .. along)
			end
		end,
	},
	{
		name = "MovementPose: the lowest body point stays at the ground during the roll (scales, directions, crouch)",
		run = function(s)
			for _, scale in ipairs(SCALES) do
				local body = measured(s.CFrame, scale)
				local rig = s.pose.rig(body)
				for name, dir in pairs(DIRECTIONS) do
					for _, crouch in ipairs({ 0, 0.55, 1 }) do
						local solved = s.pose.solveCrouch(rig, crouch)
						local below = s.pose.crouchPose(solved)
						-- The shin corner of a wide block leg may already dip below the sole while crouching.
						local floor = bodyLow(s, body, below)
						expect(floor > rig.soleY - 0.2, "crouch itself stays near the ground")
						for step = 0, 60 do
							local frame = s.pose.roll(rig, step / 60, dir, solved)
							local low = bodyLow(s, body, rollTransforms(s, frame, below))
							expect(
								low > (if frame.weight == 1 then rig.soleY else floor) - 0.01
									and low < rig.soleY + 0.01,
								string.format(
									"%s scale %.1f step %d: %.3f",
									name,
									scale,
									step,
									low - rig.soleY
								)
							)
						end
					end
				end
			end
		end,
	},
	{
		name = "MovementPose: rig rejects missing legs and bad sizes, accepts a missing neck or arm",
		run = function(s)
			local body = measured(s.CFrame, 1)
			body.LeftFoot = nil
			expect(s.pose.rig(body) == nil, "no foot")
			body = measured(s.CFrame, 1)
			body.Head.height = 0 / 0
			expect(s.pose.rig(body) == nil, "NaN size")
			body = measured(s.CFrame, 1)
			body.Head, body.UpperTorso = nil, nil
			local rig = s.pose.rig(body)
			expect(
				rig and s.pose.roll(rig, 0.4, DIRECTIONS.forward, nil).weight > 0,
				"optional parts missing"
			)
		end,
	},
	{
		name = "MovementPose: the visible roll lasts exactly as long as the server's rollSeconds",
		run = function(s)
			local rules = s.load("src/shared/Eldoria/DodgeRules.luau", {}).DEFAULTS
			expect(near(s.pose.rollDuration(rules.dashDuration), rules.rollSeconds, 1e-9), "same length")
		end,
	},
	{
		name = "MovementPose: weight and direction helpers",
		run = function(s)
			local pose = s.pose
			local value = 0
			for _ = 1, 120 do
				value = pose.approach(value, 1, 1 / 60, 0.07)
			end
			expect(value == 1 and pose.approach(0.004, 0, 1 / 60, 0.07) == 0, "snaps to the target")
			local slow, fast = pose.remoteMove(1.9, 0), pose.remoteMove(0, 8)
			expect(slow.x == 0 and slow.z == 0 and fast.z == 8, "2 studs/s threshold")
			-- Looking along +X: +X is forward (-z in root space), +Z is right (+x).
			local look = { x = 1, z = 0 }
			local forward, right =
				pose.toRootSpace({ x = 1, z = 0 }, look), pose.toRootSpace({ x = 0, z = 1 }, look)
			expect(near(forward.x, 0, 1e-9) and near(forward.z, -1, 1e-9), "forward")
			expect(near(right.x, 1, 1e-9) and near(right.z, 0, 1e-9), "right")
			local standing = pose.toRootSpace(s.dash.dashDirection({ x = 0, z = 0 }, look), look)
			expect(near(standing.z, 1, 1e-9), "standing rolls backward")
		end,
	},
	{
		name = "MovementPose layers: crouch + melee keeps the pelvis low, roll wins then hands back, no drift",
		run = function(s)
			local CFrame, pose = s.CFrame, s.pose
			local signal = newSignal()
			local character = newCharacter(s)
			local writer = loadWriter(s, signal).forCharacter(character)
			local rig = pose.rig(character.body)
			local base = CFrame.new(0, 0.05, 0)
			local joints = character.joints
			for _, joint in pairs(joints) do
				joint.Transform = base
			end
			local crouched = pose.solveCrouch(rig, 1)
			local crouchPose = pose.crouchPose(crouched)
			local function crouchLayer(order: number): any
				return writer:addLayer({
					order = order,
					joints = joints,
					skip = function(key: string): boolean
						local lower = key == "LowerTorso"
							or string.find(key, "Leg") ~= nil
							or string.find(key, "Foot") ~= nil
						return lower ~= (order == pose.LOWER_ORDER)
					end,
					apply = function(key: string, below: any): any
						return pose.applyCrouch(crouched, key, below)
					end,
				})
			end
			local swing = CFrame.new(0, -0.1, 0) * CFrame.fromEulerAnglesYXZ(0, 0.3, 0)
			local function meleeLayer(): any
				return writer:addLayer({
					order = 100,
					joints = joints,
					apply = function(_: string, below: any): any
						return below:Lerp(swing, 1)
					end,
				})
			end
			local drop = -crouchPose.LowerTorso.Y
			local melee = meleeLayer() -- insertion order must not matter
			local upper, lower = crouchLayer(pose.UPPER_ORDER), crouchLayer(pose.LOWER_ORDER)
			signal:fire()
			expect(
				near(joints.LowerTorso.Transform.Y, -drop, 1e-4),
				"the full crouch replaces the melee pelvis height"
			)
			expect(
				sameFrame(joints.RightUpperArm.Transform, swing, 1e-5),
				"melee arms win over the crouch arms"
			)
			local before = transformsOf(character)
			for _ = 1, 100 do
				signal:fire() -- the Animator never rewrites
			end
			for key, value in pairs(transformsOf(character)) do
				expect(value == before[key], "no drift: " .. key)
			end

			local frame = pose.roll(rig, 0.4, DIRECTIONS.forward, crouched)
			local roll = writer:addLayer({
				order = pose.ROLL_ORDER,
				joints = joints,
				apply = function(key: string, below: any): any
					return pose.applyRoll(frame, key, below)
				end,
			})
			signal:fire()
			expect(frame.weight == 1, "fully tucked at 0.4")
			expect(
				sameFrame(joints.LowerTorso.Transform, frame.root * before.LowerTorso, 1e-5),
				"root turned over the crouch"
			)
			local tucked = rollTransforms(s, frame, {})
			expect(
				sameFrame(joints.RightUpperArm.Transform, tucked.RightUpperArm, 1e-5),
				"roll wins over melee"
			)
			writer:removeLayer(roll)
			signal:fire()
			for key, value in pairs(transformsOf(character)) do
				expect(value == before[key], "handed back: " .. key)
			end

			writer:removeLayer(melee)
			signal:fire()
			expect(near(joints.LowerTorso.Transform.Y, -drop, 1e-4), "crouch alone after the swing")
			melee = meleeLayer()
			signal:fire()
			writer:removeLayer(upper)
			writer:removeLayer(lower)
			signal:fire()
			expect(sameFrame(joints.LowerTorso.Transform, swing, 1e-5), "melee alone after the crouch")
			writer:removeLayer(melee)
			for key, value in pairs(transformsOf(character)) do
				expect(value == base, "baseline restored: " .. key)
			end
			expect(#signal.connections == 0, "no connection left")
		end,
	},
	{
		name = "EldoriaMovementPose client: sneaking lowers the pelvis for local and remote, standing up restores",
		run = function(s)
			local own, other, late = newCharacter(s), newCharacter(s), newCharacter(s)
			own.attributes.EldoriaSneaking = true -- already sneaking on first sight
			local remote, joining = newPlayer(other), newPlayer(nil)
			local client = newClient(s, { newPlayer(own), remote })
			client.players.PlayerAdded:fire(joining)
			joining.CharacterAdded:fire(late)
			other.set("EldoriaSneaking", true)
			late.set("EldoriaSneaking", true)
			client.frames(60)
			for _, character in ipairs({ own, other, late }) do
				expect(character.joints.LowerTorso.Transform.Y < -0.4, "pelvis lowered")
				local foot = kinematics(s, character.body, transformsOf(character)).LeftFoot
				local low = cornersLow(s, foot, character.body.LeftFoot)
				expect(near(low, s.pose.rig(character.body).soleY, 1e-3), "feet on the ground")
			end
			expect(#client.signal.connections == 3, "one frame connection per character")
			local standing = own.joints.LowerTorso.Transform.Y
			-- Was "shallower while moving" (weight 0.55): the crouch keeps its depth and walks itself now.
			local still = other.joints.LeftUpperLeg.Transform
			for _, character in ipairs({ own, other }) do -- the remote one only by its replicated velocity
				character.root.AssemblyLinearVelocity = { X = 8, Y = 0, Z = 0 }
				local legs = character.joints.LeftUpperLeg.Transform
				client.frames(60)
				expect(near(character.joints.LowerTorso.Transform.Y, standing, 1e-3), "as deep while moving")
				expect(not sameFrame(character.joints.LeftUpperLeg.Transform, legs, 0.05), "and walking")
				character.root.AssemblyLinearVelocity = { X = 0, Y = 0, Z = 0 }
			end
			client.frames(90)
			expect(sameFrame(other.joints.LeftUpperLeg.Transform, still, 1e-3), "back to the standing pose")
			own.set("EldoriaSneaking", false)
			other.humanoid.Health = 0 -- the attribute stays true after death
			local fallen = other.joints.LowerTorso.Transform
			client.frames(60)
			expect(own.joints.LowerTorso.Transform == s.CFrame.identity, "baseline restored")
			expect(fallen.Y < -0.4, "crouched at death")
			expect(other.joints.LowerTorso.Transform == fallen, "a dead body is not pulled upright")
			expect(#client.signal.connections == 1, "only the living sneaker still runs")
			client.players.PlayerRemoving:fire(joining)
			expect(#client.signal.connections == 0, "leaving stops the layers")
			expect(#joining.CharacterAdded.connections == 0, "player connections closed")
			expect(#late.AncestryChanged.connections == 1, "only the writer's own removal hook is left")
			late.Parent = nil
			late.AncestryChanged:fire()
			expect(#late.AncestryChanged.connections == 0, "and it goes with the character")
		end,
	},
	{
		name = "MovementPose: the block holds the shield disc in front of the chest, upright and crouched, left arm only",
		run = function(s)
			local pose, CFrame = s.pose, s.CFrame
			expect(pose.BLOCK_ORDER > pose.LOWER_ORDER and pose.BLOCK_ORDER < pose.ROLL_ORDER, "layer order")
			for _, scale in ipairs(SCALES) do
				local body = measured(CFrame, scale)
				local rig = pose.rig(body)
				for _, crouch in ipairs({ 0, 1 }) do
					local below = crouchTransforms(s, rig, crouch, {})
					local transforms = {}
					for key in pairs(BODY) do
						transforms[key] = pose.applyBlock(1, key, below[key])
						if not (key == "LeftUpperArm" or key == "LeftLowerArm" or key == "LeftHand") then
							expect(transforms[key] == below[key], "untouched: " .. key)
						end
					end
					local frames = kinematics(s, body, transforms)
					-- Shield centre and normal as welded by EquipmentVisualDefs.WoodenShield (offset x limb size, then
					-- its rotation; the cylinder axis is the part's X), seen from the torso.
					local shield = frames.UpperTorso:Inverse() * frames.LeftLowerArm * shieldWeld(s, body)
					expect(math.abs(shield.X) < 0.6 * scale, "in front of the body, x " .. shield.X)
					expect(shield.Y > 0 and shield.Y < 0.8 * scale, "chest height, y " .. shield.Y)
					expect(shield.Z < -0.6 * scale, "ahead of the chest, z " .. shield.Z)
					local ahead = shield * CFrame.new(1, 0, 0)
					expect(math.abs(ahead.Z - shield.Z) > 0.99, "the disc faces the front")
				end
			end
			local below = CFrame.new(0, 0.1, 0)
			expect(sameFrame(pose.applyBlock(0, "LeftUpperArm", below), below, 1e-6), "weight 0 = below")
			expect(sameFrame(pose.applyBlock(0 / 0, "LeftUpperArm", below), below, 1e-6), "NaN weight")
		end,
	},
	{
		name = "MovementPose: the shield disc normal faces forward at rest and while blocking (not sideways like a thin stick)",
		run = function(s)
			local CFrame = s.CFrame
			for _, scale in ipairs(SCALES) do
				local body = measured(CFrame, scale)
				local rest = kinematics(s, body, {})
				local restShield = rest.UpperTorso:Inverse() * rest.LeftLowerArm * shieldWeld(s, body)
				local restNormal = restShield:VectorToWorldSpace(CFrame.new(1, 0, 0).Position)
				expect(
					math.abs(restNormal.Z) > 0.99,
					"at rest the disc normal is the look axis, z " .. restNormal.Z
				)
				expect(math.abs(restNormal.X) < 0.01, "not sideways at rest, x " .. restNormal.X)
				local restForearm = rest.UpperTorso:Inverse() * rest.LeftLowerArm
				expect(restShield.Z < restForearm.Z - 0.3 * scale, "disc sits in front of the forearm")
				local transforms = {}
				for key in pairs(BODY) do
					transforms[key] = s.pose.applyBlock(1, key, CFrame.identity)
				end
				local frames = kinematics(s, body, transforms)
				local blocking = frames.UpperTorso:Inverse() * frames.LeftLowerArm * shieldWeld(s, body)
				local normal = blocking:VectorToWorldSpace(CFrame.new(1, 0, 0).Position)
				expect(
					math.abs(normal.Z) > 0.99,
					"blocking: the disc normal is the look axis, z " .. normal.Z
				)
			end
		end,
	},
	{
		name = "EldoriaMovementPose client: EldoriaBlocking raises the left arm for every player, also crouched, until lowered or dead",
		run = function(s)
			local own, other = newCharacter(s), newCharacter(s)
			own.attributes.EldoriaBlocking = true -- already blocking on first sight
			local client = newClient(s, { newPlayer(own), newPlayer(other) })
			local target = s.pose.applyBlock(1, "LeftLowerArm", s.CFrame.identity)
			other.set("EldoriaSneaking", true)
			other.set("EldoriaBlocking", true)
			client.frames(60)
			for _, character in ipairs({ own, other }) do
				expect(sameFrame(character.joints.LeftLowerArm.Transform, target, 1e-4), "arm raised")
			end
			expect(other.joints.LowerTorso.Transform.Y < -0.4, "still crouched")
			expect(own.joints.RightUpperArm.Transform == s.CFrame.identity, "sword arm free")
			dodge(client, own, 1, 0.25)
			client.frames(10)
			expect(not sameFrame(own.joints.LeftLowerArm.Transform, target, 0.1), "the roll wins")
			client.frames(30)
			expect(sameFrame(own.joints.LeftLowerArm.Transform, target, 1e-4), "and hands back")
			own.set("EldoriaBlocking", false)
			client.frames(2)
			expect(own.joints.LeftLowerArm.Transform ~= s.CFrame.identity, "lowers smoothly")
			other.humanoid.Health = 0
			local fallen = other.joints.LeftLowerArm.Transform
			client.frames(60)
			expect(own.joints.LeftLowerArm.Transform == s.CFrame.identity, "restored")
			expect(other.joints.LeftLowerArm.Transform == fallen, "a dead body keeps the pose")
			expect(#client.signal.connections == 0, "nothing left running")
		end,
	},
	{
		name = "EldoriaMovementPose client: the sword guard moves the sword arm of own and remote players, one pose per direction, until it goes down",
		run = function(s)
			local own, other = newCharacter(s), newCharacter(s)
			local client = newClient(s, { newPlayer(own), newPlayer(other) })
			own.set("EldoriaGuardDir", "left")
			client.frames(60)
			expect(#client.signal.connections == 0, "no sword in the hand: no guard")
			for _, character in ipairs({ own, other }) do
				local tool = attach(newInstance("Tool", "Sword"), character)
				function tool.GetAttribute(_: any, name: string): any
					return if name == "_ItemId" then "IronSword" else nil
				end
				character.ChildAdded:fire(tool)
			end
			client.frames(1)
			expect(
				own.joints.RightHand.Transform ~= s.CFrame.identity,
				"the sword arrived after the direction"
			)
			for _, direction in ipairs(s.rules.POSES) do
				for _, character in ipairs({ own, other }) do
					character.set("EldoriaGuardDir", direction)
				end
				client.frames(60)
				for _, character in ipairs({ own, other }) do
					for key, pose in pairs(s.directional.guards[direction]) do
						local shown = character.joints[key].Transform
						expect(sameFrame(shown, s.pose.limb(pose), 1e-4), direction .. " " .. key)
					end
					for _, key in ipairs({ "LeftUpperArm", "LeftLowerArm", "LeftHand", "UpperTorso" }) do
						expect(character.joints[key].Transform == s.CFrame.identity, "left free: " .. key)
					end
				end
			end
			own.set("EldoriaGuardDir", "sideways")
			other.set("EldoriaGuardDir", nil)
			client.frames(60)
			for _, character in ipairs({ own, other }) do
				expect(character.joints.RightLowerArm.Transform == s.CFrame.identity, "lowered")
			end
			expect(#client.signal.connections == 0, "nothing left running")
		end,
	},
	{
		name = "EldoriaMovementPose client: the Human's sword block without a shield shows HumanSwordPoses.blocks on the whole body, own and remote, and ends cleanly",
		run = function(s)
			local function armed(raceId: string?, shielded: boolean): any
				local character = newCharacter(s)
				character.attributes.RaceId = raceId
				character.humanoid.Sit = false
				character.humanoid.FloorMaterial = { Name = "Grass" }
				function character.humanoid.GetState(): any
					return { Name = "Running" }
				end
				local tool = attach(newInstance("Tool", "Sword"), character)
				function tool.GetAttribute(_: any, name: string): any
					return if name == "_ItemId" then "IronSword" else nil
				end
				if shielded then
					local folder = attach(newInstance("Folder", "EldoriaArmor"), character)
					folder.ChildAdded, folder.ChildRemoved = newSignal(), newSignal()
					local shown = attach(newInstance("Model", "Armor_offhand"), folder)
					function shown.GetAttribute(_: any, name: string): any
						return if name == "ItemId" then "WoodenShield" else nil
					end
				end
				return character
			end
			local chestKeys = { "UpperTorso", "LeftUpperArm", "LeftLowerArm", "LeftHand" }
			local own, other = armed("Human", false), armed("Human", false)
			local client = newClient(s, { newPlayer(own), newPlayer(other) })
			for _, direction in ipairs(s.rules.POSES) do
				for _, character in ipairs({ own, other }) do
					character.set("EldoriaGuardDir", direction)
					expect(character.attributes.EldoriaBlocking == nil, "no shield block attribute")
				end
				client.frames(60)
				for _, character in ipairs({ own, other }) do
					for _, key in ipairs(chestKeys) do
						local wanted = s.pose.limb(s.human.blocks[direction][key])
						local shown = character.joints[key].Transform
						expect(sameFrame(shown, wanted, 1e-3), direction .. " " .. key)
						if key ~= "LeftHand" then
							expect(shown ~= s.CFrame.identity, direction .. " " .. key .. " moved")
						end
					end
				end
			end
			for _, character in ipairs({ own, other }) do
				character.set("EldoriaGuardDir", nil)
			end
			client.frames(90)
			for _, character in ipairs({ own, other }) do
				for _, key in ipairs(chestKeys) do
					expect(character.joints[key].Transform == s.CFrame.identity, "restored " .. key)
				end
			end
			expect(#client.signal.connections == 0, "nothing left running")
			-- Today's behaviour: a worn shield, no race, or sneaking keeps the plain guard and its own pose.
			local shielded, raceless = armed("Human", true), armed(nil, false)
			local sneaker, control = armed("Human", false), armed(nil, false)
			local second = newClient(
				s,
				{ newPlayer(shielded), newPlayer(raceless), newPlayer(sneaker), newPlayer(control) }
			)
			for _, character in ipairs({ shielded, raceless, sneaker, control }) do
				character.set("EldoriaGuardDir", "left")
			end
			sneaker.set("EldoriaSneaking", true)
			control.set("EldoriaSneaking", true)
			second.frames(60)
			for _, character in ipairs({ shielded, raceless }) do
				for _, key in ipairs(chestKeys) do
					expect(
						character.joints[key].Transform == s.CFrame.identity,
						"no whole-body block: " .. key
					)
				end
			end
			for key, joint in pairs(sneaker.joints) do
				expect(sameFrame(joint.Transform, control.joints[key].Transform, 1e-4), "sneaking: " .. key)
			end
		end,
	},
	{
		name = "EldoriaMovementPose client: a block waits for the arm, survives replaced joints and shares the wait with the crouch",
		run = function(s)
			local character = newCharacter(s)
			local client = newClient(s, { newPlayer(character) })
			local arm = character:FindFirstChild("LeftLowerArm")
			local old = character.joints.LeftLowerArm
			table.clear(arm.children)
			old.Parent = nil
			character.set("EldoriaSneaking", true) -- runs without the arm
			character.set("EldoriaBlocking", true)
			character.set("EldoriaSneaking", false)
			expect(
				#character.DescendantAdded.connections == 1,
				"the crouch does not end the wait of the block"
			)
			client.frames(60)
			character.joints.LeftLowerArm = newJoint(s, arm, "LeftElbow", character.body.LeftLowerArm)
			character.DescendantAdded:fire()
			client.runDelayed()
			client.frames(60)
			expect(character.joints.LeftLowerArm.Transform ~= s.CFrame.identity, "raised once complete")
			expect(#character.DescendantAdded.connections == 0, "wait ended")
			table.clear(arm.children)
			character.joints.LeftLowerArm.Parent = nil
			character.joints.LeftLowerArm = newJoint(s, arm, "LeftElbow", character.body.LeftLowerArm)
			client.frames(2)
			local target = s.pose.applyBlock(1, "LeftLowerArm", s.CFrame.identity)
			expect(sameFrame(character.joints.LeftLowerArm.Transform, target, 1e-3), "weight kept")
			table.clear(arm.children)
			character.joints.LeftLowerArm.Parent = nil
			client.frames(2)
			expect(#character.DescendantAdded.connections == 1, "waiting again")
			character.set("EldoriaBlocking", false)
			expect(#character.DescendantAdded.connections == 0, "lowering ends the wait")
		end,
	},
	{
		name = "EldoriaMovementPose client: rolls once per new fresh sequence, in the latched direction",
		run = function(s)
			local own, other = newCharacter(s), newCharacter(s)
			other.attributes.EldoriaDodgeSeq = 4 -- streamed in with an old sequence
			local client = newClient(s, { newPlayer(own), newPlayer(other) })
			client.frames(2)
			expect(#client.signal.connections == 0, "first sight never plays")
			dodge(client, other, 5, -2)
			expect(#client.signal.connections == 0, "stale confirmation never plays")

			own.humanoid.MoveDirection = { X = 1, Y = 0, Z = 0 }
			dodge(client, own, 1, 0.25)
			dodge(client, other, 6, 0.25) -- standing: backward
			own.humanoid.MoveDirection = { X = -1, Y = 0, Z = 0 } -- latched, must not matter
			client.frames(5) -- about a quarter turn
			local ownHead = kinematics(s, own.body, transformsOf(own)).Head
			local otherHead = kinematics(s, other.body, transformsOf(other)).Head
			expect(ownHead.X > 0.5, "own roll to the right, head x " .. ownHead.X)
			expect(otherHead.Z > 0.5, "standing remote rolls backward, head z " .. otherHead.Z)
			client.frames(30)
			expect(#client.signal.connections == 0, "both rolls ended")
			for _, joint in pairs(own.joints) do
				expect(joint.Transform == s.CFrame.identity, "restored")
			end
			other.root.AssemblyLinearVelocity = { X = -10, Y = 0, Z = 0 }
			dodge(client, other, 7, 0.25)
			client.frames(5)
			expect(
				kinematics(s, other.body, transformsOf(other)).Head.X < -0.5,
				"remote rolls along its velocity"
			)
			other.humanoid.Health = 0
			local tucked = other.joints.LowerTorso.Transform
			client.frames(1)
			expect(#client.signal.connections == 0, "death stops the roll")
			expect(
				tucked ~= s.CFrame.identity and other.joints.LowerTorso.Transform == tucked,
				"and keeps the tucked pose"
			)
			other.set("EldoriaDodgeSeq", nil) -- server reset
			expect(#client.signal.connections == 0, "a reset does not play")
		end,
	},
	{
		name = "EldoriaMovementPose client: replaced joints are re-resolved, an incomplete body waits for descendants",
		run = function(s)
			local character = newCharacter(s)
			local client = newClient(s, { newPlayer(character) })
			character.set("EldoriaSneaking", true)
			client.frames(60)
			local part = character:FindFirstChild("LeftUpperLeg")
			local old = character.joints.LeftUpperLeg
			table.clear(part.children)
			old.Parent = nil
			local replacement = newJoint(s, part, "LeftHip", character.body.LeftUpperLeg)
			character.joints.LeftUpperLeg = replacement
			client.frames(2)
			expect(replacement.Transform ~= s.CFrame.identity, "new joint is posed")
			expect(character.joints.LowerTorso.Transform.Y < -0.4, "crouch depth kept")

			table.clear(part.children)
			replacement.Parent = nil
			client.frames(2)
			expect(#client.signal.connections == 0, "incomplete body: no layer")
			expect(character.joints.LowerTorso.Transform == s.CFrame.identity, "restored meanwhile")
			expect(#character.DescendantAdded.connections == 1, "waiting for descendants")
			character.joints.LeftUpperLeg = newJoint(s, part, "LeftHip", character.body.LeftUpperLeg)
			character.DescendantAdded:fire()
			character.DescendantAdded:fire()
			client.runDelayed()
			client.frames(60)
			expect(character.joints.LeftUpperLeg.Transform ~= s.CFrame.identity, "crouching again")
			expect(#character.DescendantAdded.connections == 0, "wait ended")

			local parent = character.Parent
			character.Parent = nil
			character.AncestryChanged:fire()
			expect(#client.signal.connections == 0, "removal stops everything")
			character.Parent = parent
			character.AncestryChanged:fire()
			client.frames(60)
			expect(character.joints.LowerTorso.Transform.Y < -0.4, "the same model streamed back in")
		end,
	},
	{
		name = "EldoriaMovementPose client: held weapon and every swing stay above the floor while crouched, local rate and 30 fps",
		run = function(s)
			local swings = 0
			local animations = table.clone(s.melee.animations)
			animations.swordDirectional = s.directional.clips
			for _, model in ipairs({ "calibrated", 0.9, 1, 1.1 } :: { any }) do
				for _, fps in ipairs(if model == "calibrated" then { 60, 30 } else { 60 }) do
					for weaponType, steps in pairs(animations) do
						for step in ipairs(steps) do
							for _, moving in ipairs({ false, true }) do
								local run = crouchedSwing(s, model, weaponType, step, moving, fps)
								local label = string.format(
									"%s_%d %s body %s %d fps",
									weaponType,
									step,
									if moving then "walking" else "standing",
									tostring(model),
									fps
								)
								expect(run.hold > 0.5, label .. ": ready hold " .. run.hold)
								expect(
									run.low > 0,
									string.format("%s: %.3f at %.2f s", label, run.low, run.at)
								)
								-- One rise, one plateau, one descent; other weapons stay at full depth.
								expect(run.turns <= 1, label .. ": oscillates, turns " .. run.turns)
								expect(near(run.after, run.before, 1e-3), label .. ": full depth again")
								local deep = weaponType == "sword"
									or weaponType == "axe"
									or weaponType == "swordDirectional"
								expect(deep or near(run.highest, run.before, 1e-3), label .. ": not raised")
								swings += 1
							end
						end
					end
				end
			end
			expect(swings > 100, "all steps covered")
		end,
	},
	{
		name = "MovementPose: the raise for a deep swing is up before the earliest contact and held through a combo",
		run = function(s)
			local pose = s.pose
			local gait = pose.newGait()
			local function run(seconds: number, swing: any): (number, number)
				local low, high = math.huge, -math.huge
				for _ = 1, math.floor(seconds * 60 + 0.5) do
					pose.stepRaise(gait, swing, 1 / 60)
					low, high = math.min(low, gait.raise), math.max(high, gait.raise)
				end
				return low, high
			end
			local swing = { weaponType = "sword", moving = false }
			run(0.1, swing) -- the earliest hitDelay
			expect(gait.raise == 0.3, "up at 0.10 s: " .. gait.raise)
			for _ = 1, 3 do
				local low, high = run(0.4, swing)
				expect(low == 0.3 and high == 0.3, "constant during the swing")
				low, high = run(0.3, nil)
				expect(low == 0.3 and high == 0.3, "and between the swings of a combo")
			end
			run(0.1, { weaponType = "dagger", moving = false })
			run(0.3, { weaponType = "dagger", moving = false })
			expect(gait.raise == 0, "a dagger needs none")
			run(1, nil)
			run(0.1, swing)
			local previous = gait.raise
			for _ = 1, 60 do
				pose.stepRaise(gait, nil, 1 / 60)
				expect(gait.raise <= previous, "falls once")
				previous = gait.raise
			end
			expect(gait.raise == 0, "down again")
			pose.stepRaise(gait, swing, 0 / 0)
			expect(gait.raise == gait.raise, "NaN step ignored")
		end,
	},
	{
		name = "MovementPose source guards: pure module, one writer, no gameplay writes or polling in the client",
		run = function(s)
			local pure = s.read("src/shared/Eldoria/MovementPose.luau")
			for _, needle in ipairs({ "require(", "game:", "Instance.new", "workspace", "task." }) do
				expect(not string.find(pure, needle, 1, true), "MovementPose must not use " .. needle)
			end
			local client = s.read("src/client/EldoriaMovementPose.client.luau")
			for _, needle in ipairs({
				"FireServer",
				"SetAttribute",
				"WalkSpeed",
				".Transform",
				".C0 =",
				"RunService",
				"while true",
				"task.wait",
				"CharacterJointWriter.new(",
				":destroy()",
				"rbxassetid",
			}) do
				expect(not string.find(client, needle, 1, true), "client must not use " .. needle)
			end
			for _, needle in ipairs({
				'script.Parent:WaitForChild("CharacterJointWriter", 10)',
				"CharacterJointWriter.forCharacter(character)",
				'"EldoriaSneaking"',
				'"EldoriaBlocking"',
				'"EldoriaGuardDir"',
				'"EldoriaBlockDir"',
				'"EldoriaDodgeSeq"',
				"DodgeDash.DEFAULTS.staleWindow",
				"Players.PlayerRemoving:Connect",
			}) do
				expect(string.find(client, needle, 1, true), "client needs " .. needle)
			end
		end,
	},
}

-- The block body and the fakes for other case files (LegStanceCases); the runner only iterates the list part.
local exported: any = cases
exported.kit = {
	measured = measured,
	calibratedBody = calibratedBody,
	kinematics = kinematics,
	cornersLow = cornersLow,
	newInstance = newInstance,
	newSignal = newSignal,
	attach = attach,
	newCharacter = newCharacter,
	newPlayer = newPlayer,
	newClient = newClient,
	transformsOf = transformsOf,
	weaponEnvelope = weaponEnvelope,
	dodge = dodge,
}

return exported
