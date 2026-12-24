--!strict
-- BowIK on five measured bodies (BowRigs): own forward kinematics on Lune CFrames, the real pose data, state machine and
-- ready stances. Lune only, not a Studio run. BowStanceCases plays the same bodies through the real client scripts.
-- subject = { ik = BowIK, ranged = RangedPose, data = RangedPoseData, sample = PoseSample, guard = RaceGuard, CFrame, Vector3 }
type Case = { name: string, run: (any) -> () }

local RIGS = require("./BowRigs")
local TYPES = { "bow", "bow/Orc" }
local RACES = { "Human", "Elf", "Dwarf", "Orc" }
local ARMS = { "UpperArm", "LowerArm", "Hand" }
local POP = 60 -- degrees of rotation per joint and 1/60 s frame
local MISS, ARROW = 0.15, 3 -- studs from the cheek anchor, degrees off straight ahead

-- Deepest box overlap (studs, negative = inside) with torso and head over draw and hold; forearms with 0.7 of their
-- width, as in WeaponGripCases. Measured, not wished for: on the block hands (1 to 1.25 wide) the anchor 0.27 before the
-- face leaves no room, the keys alone kept clear only because they missed the cheek. The hands of real avatars are narrower.
local CLEARANCE: { [string]: { hand: number, forearm: number, bow: number } } = {
	avatar = { hand = -0.05, forearm = -0.03, bow = -0.14 },
	block = { hand = -0.26, forearm = -0.21, bow = -0.23 },
}

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function vector(s: any, v: { number }): any
	return s.Vector3.new(v[1], v[2], v[3])
end

-- Measured input of BowIK.rig for a body of BowRigs.
local function measured(s: any, body: any): any
	local joints = {}
	for _, part in ipairs(s.ik.PARTS) do
		local data = body.parts[part]
		joints[part] = { c0 = s.CFrame.new(vector(s, data[1])), c1 = s.CFrame.new(vector(s, data[2])) }
	end
	local g = body.grip
	local turn = s.CFrame.fromEulerAnglesYXZ(math.rad(-90), 0, 0)
	return {
		joints = joints,
		headSize = vector(s, body.parts.Head[3]),
		leftGrip = s.CFrame.new(g[1], g[2], g[3]) * turn,
		rightGrip = s.CFrame.new(-g[1], g[2], g[3]) * turn,
		toolGrip = s.CFrame.new(0, 0, 0.2),
		stringZ = 0.45,
	}
end

local function frameOf(s: any, pose: any): any
	return s.CFrame.new(pose.x, pose.y, pose.z)
		* s.CFrame.fromEulerAnglesYXZ(math.rad(pose.rx), math.rad(pose.ry), math.rad(pose.rz))
end

local function turn(a: any, b: any): number
	local _, _, _, r00, _, _, _, r11, _, _, _, r22 = (a:Inverse() * b):GetComponents()
	return math.deg(math.acos(math.clamp((r00 + r11 + r22 - 1) / 2, -1, 1)))
end

-- Part frames relative to the HumanoidRootPart, plus handle, fingers and cheek.
local function kinematics(s: any, body: any, poses: any, pelvis: any?): any
	local input = measured(s, body)
	local out: any = {}
	local function add(part: string, parent: any, transform: any)
		local data = body.parts[part]
		out[part] = parent
			* s.CFrame.new(vector(s, data[1]))
			* transform
			* s.CFrame.new(vector(s, data[2])):Inverse()
	end
	add("LowerTorso", s.CFrame.identity, pelvis or s.CFrame.identity)
	add("UpperTorso", out.LowerTorso, frameOf(s, poses.UpperTorso))
	add("Head", out.UpperTorso, frameOf(s, poses.Head))
	for _, side in ipairs({ "Left", "Right" }) do
		local parent = out.UpperTorso
		for _, limb in ipairs(ARMS) do
			add(side .. limb, parent, frameOf(s, poses[side .. limb]))
			parent = out[side .. limb]
		end
	end
	out.handle = out.RightHand * input.rightGrip * input.toolGrip:Inverse()
	out.fingers = (out.LeftHand * input.leftGrip).Position
	local head = body.parts.Head[3]
	out.cheek = out.Head * s.Vector3.new(-head[1] / 3, -head[2] / 3, -head[3] * 0.725)
	return out
end

local function offAhead(frames: any): number
	local along = (frames.handle.Position - frames.fingers).Unit
	return math.deg(math.acos(math.clamp(-along.Z, -1, 1)))
end

local function ready(s: any, race: string?): any
	local out = {}
	for part, pose in pairs(s.guard.bow(race or "Human", "bow")) do
		out[part] = s.sample.fullPose(pose)
	end
	return out
end

-- What the client shows: evaluate, fit (rig nil: keys only), resolve over the pose below.
local function shown(
	s: any,
	rig: any,
	id: string,
	state: string,
	t: number,
	time: number,
	options: any?
): (any, any)
	local o = options or {}
	local below = o.below or ready(s)
	local result = s.ranged.evaluate(id, state, t, time, o.from, o.shownFor)
	local fraction = s.ranged.drawFraction(state, t, time)
	if rig and fraction then
		s.ik.fit(rig, result, s.data.get(id).draw, fraction, o.pelvis)
	end
	local out = table.clone(below)
	for _, sample in ipairs(result.samples) do
		out[sample.part] = s.ranged.resolve(sample, result.weight, below[sample.part])
	end
	return out, result
end

local function eachBody(s: any, run: (string, string, any, any) -> ())
	for _, body in ipairs(RIGS) do
		local rig = s.ik.rig(measured(s, body))
		expect(rig, body.name .. " can be measured")
		for _, id in ipairs(TYPES) do
			run(body.name .. " " .. id, id, body, rig)
		end
	end
end

-- Smallest distance of a sampled part box to torso, pelvis and head.
local function clearance(s: any, body: any, frames: any, part: string, core: number): number
	local size = body.parts[part][3]
	local least = math.huge
	for _, other in ipairs({ "UpperTorso", "LowerTorso", "Head" }) do
		local half = vector(s, body.parts[other][3]) / 2
		local inverse = frames[other]:Inverse() * frames[part]
		for i = -2, 2 do
			for k = -2, 2 do
				for j = -4, 4 do
					local p = inverse
						* s.Vector3.new(i / 4 * size[1] * core, j / 8 * size[2], k / 4 * size[3] * core)
					local x, y, z = math.abs(p.X) - half.X, math.abs(p.Y) - half.Y, math.abs(p.Z) - half.Z
					local outside = math.sqrt(math.max(x, 0) ^ 2 + math.max(y, 0) ^ 2 + math.max(z, 0) ^ 2)
					least = math.min(least, outside + math.min(math.max(x, y, z), 0))
				end
			end
		end
	end
	return least
end

-- One archer as the client keeps it: every state goes on from the pose shown last. step() checks the turn per frame.
local function newArcher(s: any, rig: any, id: string, time: number, race: string, label: string): any
	local below = ready(s, race)
	local archer: any = { shown = below, state = nil, t = 0, seen = 0, from = nil }
	function archer.enter(state: string, elapsed: number?)
		if state ~= "holding" then
			archer.from = if archer.state then table.clone(archer.shown) else nil
			archer.seen = 0
		end
		archer.state, archer.t = state, elapsed or 0
	end
	function archer.step(count: number)
		for frame = 1, count do
			local settled = s.ranged.settle(id, archer.state, archer.t, time)
			if settled ~= archer.state then
				archer.enter(settled)
			end
			local now = shown(s, rig, id, archer.state, archer.t, time, {
				below = below,
				from = archer.from,
				shownFor = archer.seen,
			})
			for part, pose in pairs(now) do
				local turned = turn(frameOf(s, archer.shown[part]), frameOf(s, pose))
				if turned > POP then
					error(
						string.format(
							"%s: %s %s %.1f deg in frame %d",
							label,
							archer.state,
							part,
							turned,
							frame
						),
						2
					)
				end
			end
			archer.shown = now
			archer.t += 1 / 60
			archer.seen += 1 / 60
		end
	end
	return archer
end

-- Every race with its own keys (RangedPoseData.forRace) on every body.
local function eachArcher(s: any, run: (string, string, string, any) -> ())
	for _, body in ipairs(RIGS) do
		local rig = s.ik.rig(measured(s, body))
		for _, race in ipairs(RACES) do
			run(body.name .. " " .. race, s.data.forRace("bow", race), race, rig)
		end
	end
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "bow ik: " .. name, run = run })
end

case(
	"why: on real avatars the keys alone miss the cheek by 0.5 and point the arrow up to 49 degrees off",
	function(s)
		for _, body in ipairs(RIGS) do
			if string.find(body.name, "avatar", 1, true) then
				local id = if body.orc then "bow/Orc" else "bow"
				local frames = kinematics(s, body, (shown(s, nil, id, "holding", 0, 1)))
				expect((frames.fingers - frames.cheek).Magnitude > 0.4, body.name .. " misses")
				expect(offAhead(frames) > 20, body.name .. " points off")
			end
		end
	end
)

case(
	"full draw: fingers at the cheek, arrow straight ahead, bow upright, torso and head as keyed",
	function(s)
		eachBody(s, function(label, id, body, rig)
			local poses = shown(s, rig, id, "holding", 0, 1)
			local frames = kinematics(s, body, poses)
			local miss, off = (frames.fingers - frames.cheek).Magnitude, offAhead(frames)
			expect(
				miss <= MISS and off <= ARROW,
				string.format("%s: miss %.3f, arrow %.1f", label, miss, off)
			)
			expect(turn(frames.handle, s.CFrame.identity) < 0.5, label .. " bow upright and ahead")
			local keys = s.data.get(id).draw.keyframes
			for _, part in ipairs({ "UpperTorso", "Head" }) do
				local key = frameOf(s, s.sample.fullPose(keys[#keys].poses[part]))
				expect(turn(frameOf(s, poses[part]), key) < 0.1, label .. " keeps " .. part)
			end
			local length = (frames.handle.Position - frames.fingers).Magnitude
			expect(length > 1.2 and length < 2.6, string.format("%s: arrow on the bow, %.2f", label, length))
			local elbow = (frames.LeftLowerArm * vector(s, body.parts.LeftLowerArm[2])).Y
			local shoulder = (frames.UpperTorso * vector(s, body.parts.LeftUpperArm[1])).Y
			expect(
				elbow - shoulder > 0 and elbow - shoulder < 0.5,
				label .. " string elbow at shoulder height"
			)
		end)
	end
)

case(
	"from the nock on: string at rest first, then straight back on the arrow line, always straight ahead",
	function(s)
		eachBody(s, function(label, id, body, rig)
			local before = 0.4
			for step = 0, 20 do
				local frames = kinematics(s, body, (shown(s, rig, id, "drawing", 0.5 + step / 40, 1)))
				local at = frames.handle:Inverse() * frames.fingers
				if step == 0 then
					expect(
						(at - s.Vector3.new(0, 0, 0.45)).Magnitude < 0.02,
						label .. " fingers at the resting string"
					)
				end
				expect(
					offAhead(frames) <= ARROW,
					string.format("%s: %.1f off at %d", label, offAhead(frames), step)
				)
				expect(at.Z > before, label .. " string moves back only")
				before = at.Z
			end
		end)
	end
)

case("a turned pelvis (walk cycle) is undone by the arms; beyond the limit only that much", function(s)
	for _, angles in ipairs({ { 0, 20, 0 }, { 0, -20, 0 }, { 15, 0, 0 }, { -15, 10, 0 }, { 0, 0, 12 } }) do
		local pelvis =
			s.CFrame.fromEulerAnglesYXZ(math.rad(angles[1]), math.rad(angles[2]), math.rad(angles[3]))
		eachBody(s, function(label, id, body, rig)
			local frames =
				kinematics(s, body, (shown(s, rig, id, "holding", 0, 1, { pelvis = pelvis })), pelvis)
			local miss, off = (frames.fingers - frames.cheek).Magnitude, offAhead(frames)
			expect(
				miss <= MISS and off <= ARROW,
				string.format(
					"%s pelvis %d %d: miss %.3f, arrow %.1f",
					label,
					angles[1],
					angles[2],
					miss,
					off
				)
			)
		end)
	end
	local rig = s.ik.rig(measured(s, RIGS[1]))
	local function at(degrees: number): any
		local pelvis = s.CFrame.fromEulerAnglesYXZ(0, math.rad(degrees), 0)
		return shown(s, rig, "bow", "holding", 0, 1, { pelvis = pelvis }).RightUpperArm
	end
	expect(turn(frameOf(s, at(-90)), frameOf(s, at(-30))) < 0.5, "limit")
end)

case(
	"no joint turns more than 60 degrees in a frame: every race stance, draws from 0.05 s, release and cancel",
	function(s)
		eachArcher(s, function(label, id, race, rig)
			for _, time in ipairs({ 0.05, 0.1, 0.25, 1 }) do
				for _, phase in ipairs({ 0, 0.4 }) do -- the answer comes between two frames
					local name = string.format("%s %.2f s", label, time)
					local archer = newArcher(s, rig, id, time, race, name)
					archer.enter("drawing", phase / 60)
					archer.step(math.ceil(time * 60) + 4)
					archer.enter(if phase == 0 then "idle" else "releasing")
					archer.step(30)
				end
			end
		end)
	end
)

case("no pop when drawing again in recoil and fade, or when a draw is seen late", function(s)
	eachArcher(s, function(label, id, race, rig)
		for _, time in ipairs({ 0.05, 1 }) do
			for _, ending in ipairs({ "releasing", "idle" }) do
				for _, pause in ipairs({ 1, 8, 16 }) do
					local name = string.format("%s %.2f s again %d after %s", label, time, pause, ending)
					local archer = newArcher(s, rig, id, time, race, name)
					archer.enter("drawing", if time < 1 then 0 else 0.7)
					archer.step(20)
					archer.enter(ending)
					archer.step(pause)
					archer.enter("drawing")
					archer.step(if time < 1 then 10 else 62)
				end
			end
		end
		for _, late in ipairs({ 0.2, 0.35, 0.6, 3 }) do
			local archer = newArcher(s, rig, id, 1, race, string.format("%s seen %.2f s late", label, late))
			archer.enter("drawing", late)
			archer.step(12)
			-- The same out of a pose still shown.
			archer.enter("releasing")
			archer.step(5)
			archer.enter("drawing", late)
			archer.step(12)
		end
	end)
end)

case("string hand, forearms and bow hand keep off head and torso within the measured numbers", function(s)
	local failures = {}
	eachBody(s, function(label, id, body, rig)
		local least = { hand = math.huge, forearm = math.huge, bow = math.huge }
		for step = 6, 24 do
			local frames = kinematics(s, body, (shown(s, rig, id, "drawing", step / 24, 1)))
			least.hand = math.min(least.hand, clearance(s, body, frames, "LeftHand", 1))
			least.forearm = math.min(least.forearm, clearance(s, body, frames, "LeftLowerArm", 0.7))
			least.bow = math.min(least.bow, clearance(s, body, frames, "RightLowerArm", 0.7))
			expect(clearance(s, body, frames, "RightHand", 1) > 0.3, label .. " bow hand clear")
		end
		local limit = if string.find(body.name, "avatar", 1, true) then CLEARANCE.avatar else CLEARANCE.block
		for part, value in pairs(least) do
			if value < (limit :: any)[part] then
				table.insert(failures, string.format("%s %s %.3f", label, part, value))
			end
		end
	end)
	expect(#failures == 0, table.concat(failures, "; "))
end)

case(
	"solveArm: reaches, bends the elbow to the asked side, stretches toward what is too far, never NaN",
	function(s)
		local V = s.Vector3
		for _, body in ipairs(RIGS) do
			local limb = s.ik.rig(measured(s, body)).left
			local function ends(target: any, side: any): (any, any)
				local torso = s.CFrame.fromEulerAnglesYXZ(0.1, 0.7, 0)
				local shoulder, elbow, forearm = s.ik.solveArm(limb, torso, target, side)
				local upper = torso * s.CFrame.new(limb.shoulder) * shoulder
				local wrist = (upper * s.CFrame.new(limb.upper) * elbow) * limb.lower
				for _, frame in ipairs({ shoulder, elbow, forearm }) do
					for _, value in ipairs({ frame:GetComponents() }) do
						expect(value == value, body.name .. " not a number")
					end
				end
				return wrist, forearm.XVector -- the hinge axis
			end
			local start = s.CFrame.fromEulerAnglesYXZ(0.1, 0.7, 0) * limb.shoulder
			for _, side in ipairs({ V.new(-1, 0, 0), V.new(0, -1, 0), V.new(0, 1, 0.3) }) do
				local target = start + V.new(0.2, 0.1, -1.1)
				local wrist, hinge = ends(target, side)
				expect((wrist - target).Magnitude < 1e-3, body.name .. " reached")
				local direction = (target - start).Unit
				local across = (hinge - direction * hinge:Dot(direction)).Unit
				expect(across:Dot(side:Cross(direction).Unit) > 0.999, body.name .. " elbow side")
			end
			local far = V.new(0, 0, -9)
			local wrist = ends(start + far, V.new(0, -1, 0))
			expect((wrist - start).Unit:Dot(far.Unit) > 0.9999, body.name .. " points at it")
			expect(math.abs((wrist - start).Magnitude - limb.reach) < 1e-3, body.name .. " stretched")
			ends(start, V.new(0, -1, 0)) -- in the shoulder
			ends(start + V.new(0, -1, 0), V.new(0, -1, 0)) -- elbow direction along the arm
		end
	end
)

case("rig: a body that cannot be used gives nil, so the keys stay; the lift is never touched", function(s)
	local function broken(change: (any) -> ()): any
		local input = measured(s, RIGS[1])
		change(input)
		return s.ik.rig(input)
	end
	expect(broken(function() end), "whole")
	for _, part in ipairs(s.ik.PARTS) do
		expect(broken(function(input)
			input.joints[part] = nil
		end) == nil, "without " .. part)
		expect(broken(function(input)
			input.joints[part].c1 = nil
		end) == nil, part .. " without c1")
	end
	expect(broken(function(input)
		input.joints.Head.c0 = s.CFrame.new(0, 0 / 0, 0)
	end) == nil, "NaN")
	expect(broken(function(input)
		input.joints.LeftHand.c0 *= s.CFrame.fromEulerAnglesYXZ(0, 1, 0)
	end) == nil, "turned joint frame")
	expect(broken(function(input)
		input.joints.LeftLowerArm.c0 = input.joints.LeftUpperArm.c1
	end) == nil, "no upper arm")
	local rig = s.ik.rig(measured(s, RIGS[1]))
	for _, t in ipairs({ 0, 0.1, 0.25 }) do
		local with, without = shown(s, rig, "bow", "drawing", t, 1), shown(s, nil, "bow", "drawing", t, 1)
		for part, pose in pairs(without) do
			expect(turn(frameOf(s, pose), frameOf(s, with[part])) < 0.1, "lift " .. part)
		end
	end
	expect(
		s.ranged.drawFraction("releasing", 1, 1) == nil and s.ranged.drawFraction("idle", 1, 1) == nil,
		"no draw"
	)
	expect(
		s.ranged.drawFraction("holding", 0, 1) == 1 and s.ranged.drawFraction("drawing", 0.5, 1) == 0.5,
		"fraction"
	)
	expect(s.ranged.drawFraction("drawing", 1, 0) == 1, "floor of the draw time")
end)

local exported: any = cases
exported.kit = { RIGS = RIGS, offAhead = offAhead }
return exported
