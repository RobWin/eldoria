--!strict
-- Visible crouch and dodge roll: pure maths of src/shared/Eldoria/MovementPose.luau (checked with an own forward
-- kinematics on an R15-sized box body), layer composition on the real CharacterJointWriter, and the client script
-- EldoriaMovementPose run against fakes. subject = { pose, visualDefs, dash, CFrame, load(path, env), read }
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

local function measured(CFrame: any, scale: number): { [string]: any }
	local out: { [string]: any } = {}
	for key, data in pairs(BODY) do
		local c0, c1, size = data[1], data[2], data[3]
		out[key] = {
			c0 = CFrame.new(c0[1] * scale, c0[2] * scale, c0[3] * scale),
			c1 = CFrame.new(c1[1] * scale, c1[2] * scale, c1[3] * scale),
			width = size[1] * scale,
			height = size[2] * scale,
			depth = size[3] * scale,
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

-- The crouch layers over the transforms below.
local function crouchTransforms(s: any, rig: any, weight: number, below: any): any
	local out = {}
	for key in pairs(BODY) do
		out[key] = s.pose.applyCrouch(rig, weight, key, below[key] or s.CFrame.identity)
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

local function newCharacter(s: any): any
	local character = newInstance("Model", "Character")
	character.Parent = {}
	character.AncestryChanged = newSignal()
	character.DescendantAdded = newSignal()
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
	local body = measured(s.CFrame, 1)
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
	attach(newInstance("Animator", "Animator"), humanoid).EvaluationThrottled = false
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
	return { CharacterAdded = newSignal(), CharacterRemoving = newSignal(), Character = character }
end

-- Runs the real client script. The fake modules ARE their own require result.
local function newClient(s: any, players: { any }): any
	local client: any = { time = 100, signal = newSignal(), delayed = {} }
	client.writers = loadWriter(s, client.signal)
	local eldoria = newInstance("Folder", "Eldoria")
	eldoria.children = { { Name = "MovementPose", module = s.pose }, { Name = "DodgeDash", module = s.dash } }
	local replicated = newInstance("ReplicatedStorage", "ReplicatedStorage")
	attach(eldoria, replicated)
	client.players = {
		LocalPlayer = players[1],
		PlayerAdded = newSignal(),
		PlayerRemoving = newSignal(),
		GetPlayers = function()
			return players
		end,
	}
	local services: any = { Players = client.players, ReplicatedStorage = replicated }
	s.load("src/client/EldoriaMovementPose.client.luau", {
		game = {
			GetService = function(_: any, name: string): any
				return services[name]
			end,
		},
		script = {
			Parent = {
				WaitForChild = function(): any
					return { module = client.writers }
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
	})
	function client.frames(count: number)
		for _ = 1, count do
			client.time += 1 / 60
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

local cases: { Case } = {
	{
		name = "MovementPose: crouch keeps flat feet on the ground at every weight and scale",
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
					local hip, knee, ankle, drop = s.pose.crouchAngles(rig, weight)
					expect(near(hip + knee + ankle, 0, 1e-9), "pitch sum 0")
					expect(drop > previousDrop and drop < 0.7, "drop grows and stays below 0.7: " .. drop)
					previousDrop = drop
					local frames = kinematics(s, body, s.pose.crouch(rig, weight))
					for _, side in ipairs({ "LeftFoot", "RightFoot" }) do
						local low, high = cornersLow(s, frames[side], body[side])
						expect(near(low, rig.soleY, 1e-3), "sole on the ground, w=" .. weight .. " " .. low)
						expect(near(high - low, body[side].height, 1e-3), "sole flat, w=" .. weight)
						-- The angles are linear in the weight; only the full crouch is exactly balanced.
						local shift = if weight == 1 then 1e-3 else 0.03
						expect(near(frames[side].Z, 0, shift), "foot stays below the hip, w=" .. weight)
					end
				end
				expect(previousDrop > 0.4, "the full crouch is visible: " .. previousDrop)
			end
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
				local frames = kinematics(s, body, crouchTransforms(s, rig, 0.55, below))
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
				local _, _, _, drop = s.pose.crouchAngles(rig, weight)
				local out = crouchTransforms(s, rig, weight, {
					LowerTorso = s.CFrame.new(0.1, -0.2, -0.3) * twist,
				}).LowerTorso
				local expected = s.CFrame.new(0.1, (1 - weight) * -0.2 - drop, -0.3) * twist
				expect(sameFrame(out, expected, 1e-5), "yaw, X and Z survive, w=" .. weight)
			end
		end,
	},
	{
		name = "MovementPose: the crouch layer over a neutral body equals crouch(), which the roll rebuilds",
		run = function(s)
			local rig = s.pose.rig(measured(s.CFrame, 1))
			for step = 0, 10 do
				local weight = step / 10
				local pose = s.pose.crouch(rig, weight)
				for key, frame in pairs(crouchTransforms(s, rig, weight, {})) do
					expect(
						sameFrame(frame, pose[key] or s.CFrame.identity, 1e-4),
						"layer and crouch() agree: " .. key .. " w=" .. weight
					)
				end
			end
		end,
	},
	{
		name = "MovementPose: roll is identity at both ends, finite, and turns monotonically through 360 degrees",
		run = function(s)
			local rig = s.pose.rig(measured(s.CFrame, 1))
			for _, dir in pairs(DIRECTIONS) do
				for _, t in ipairs({ 0, 1, 1.5, -1, 0 / 0 }) do
					local frame = s.pose.roll(rig, t, dir, 0)
					expect(frame.root == s.CFrame.identity and frame.weight == 0, "identity at t=" .. t)
				end
				for _, t in ipairs({ 1e-4, 1 - 1e-4 }) do
					for _, crouch in ipairs({ 0, 1 }) do
						local frame = s.pose.roll(rig, t, dir, crouch)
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
					s.pose.roll(rig, step / 200, DIRECTIONS.left, 1).root:GetComponents(),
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
				local transforms = rollTransforms(s, s.pose.roll(rig, t, dir, 0), {})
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
						local below = s.pose.crouch(rig, crouch)
						-- The shin corner of a wide block leg may already dip below the sole while crouching.
						local floor = bodyLow(s, body, below)
						expect(floor > rig.soleY - 0.2, "crouch itself stays near the ground")
						for step = 0, 60 do
							local frame = s.pose.roll(rig, step / 60, dir, crouch)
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
			expect(rig and s.pose.roll(rig, 0.4, DIRECTIONS.forward, 0).weight > 0, "optional parts missing")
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
			expect(pose.crouchTarget(false, 0) == 0 and pose.crouchTarget(true, 0) == 1, "stand / crouch")
			expect(near(pose.crouchTarget(true, 8), 0.55, 1e-9), "reduced while sneaking along")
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
			local crouchPose = pose.crouch(rig, 1)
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
						return pose.applyCrouch(rig, 1, key, below)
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

			local frame = pose.roll(rig, 0.4, DIRECTIONS.forward, 1)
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
			own.root.AssemblyLinearVelocity = { X = 8, Y = 0, Z = 0 }
			client.frames(60)
			expect(own.joints.LowerTorso.Transform.Y > standing + 0.1, "shallower while moving")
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
				'"EldoriaDodgeSeq"',
				"DodgeDash.DEFAULTS.staleWindow",
				"Players.PlayerRemoving:Connect",
			}) do
				expect(string.find(client, needle, 1, true), "client needs " .. needle)
			end
		end,
	},
}

return cases
