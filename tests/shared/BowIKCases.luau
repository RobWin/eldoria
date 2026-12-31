--!strict
-- BowIK on five measured bodies (BowRigs): own forward kinematics on Lune CFrames, the real pose data, state machine and
-- ready stances. Lune only, not a Studio run. BowStanceCases plays the same bodies through the real client scripts.
-- subject = { ik = BowIK, ranged = RangedPose, data = RangedPoseData, sample = PoseSample, guard = RaceGuard, CFrame, Vector3 }
type Case = { name: string, run: (any) -> () }

local RIGS = require("./BowRigs")
local Robelior = require("./BowRobeliorRigs")
local TYPES = { "bow", "bow/Orc" }
local RACES = { "Human", "Elf", "Dwarf", "Orc" }
local ARMS = { "UpperArm", "LowerArm", "Hand" }
local POP = 60 -- degrees of rotation per joint and 1/60 s frame
local MISS, ARROW = 0.15, 3 -- studs from the cheek anchor, degrees off the aim
local DRAW = 1.2 -- shortest full draw: studs from the fingers to the bow along the aim
local PITCHES = { -30, 0, 30 }

-- Deepest box overlap (studs, negative = inside) with torso and head over draw and hold; forearms with 0.7 of their
-- width, as in WeaponGripCases. Measured, not wished for: on the block hands (1 to 1.25 wide) the anchor 0.27 before the
-- face leaves no room, the keys alone kept clear only because they missed the cheek. The hands of real avatars are narrower.
local CLEARANCE: { [string]: { hand: number, forearm: number, bow: number } } = {
	avatar = { hand = -0.05, forearm = -0.03, bow = -0.14 },
	block = { hand = -0.26, forearm = -0.21, bow = -0.23 },
}
-- The same with the aim 30 degrees up or down: the arms leave the height the torso is keyed for.
local CLEARANCE_PITCHED: { [string]: { hand: number, forearm: number, bow: number } } = {
	avatar = { hand = -0.05, forearm = -0.06, bow = -0.17 },
	block = { hand = -0.28, forearm = -0.21, bow = -0.3 },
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
	local right = body.rightGrip or { -g[1], g[2], g[3] }
	local grip = body.toolGrip
	local toolGrip = if grip
		then s.CFrame.new(grip.gripPosX, grip.gripPosY, grip.gripPosZ) * s.CFrame.Angles(
			0,
			0,
			math.rad(grip.gripRollDeg or 0)
		) * s.CFrame.Angles(math.rad(grip.gripPitchDeg), 0, 0)
		else s.CFrame.new(0, 0, 0.2)
	return {
		joints = joints,
		headSize = vector(s, body.parts.Head[3]),
		leftGrip = s.CFrame.new(g[1], g[2], g[3]) * turn,
		rightGrip = s.CFrame.new(vector(s, right)) * turn,
		toolGrip = toolGrip,
		stringZ = body.stringZ or 0.45,
		leftHand = vector(s, body.parts.LeftHand[3]),
		rightHand = vector(s, body.parts.RightHand[3]),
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
	out.nock = out.handle * s.Vector3.new(0, s.ik.arrowHeight(input.rightHand), 0) -- where the arrow passes the grip
	return out
end

local function aimOf(s: any, pitch: number?): any
	return s.CFrame.fromEulerAnglesYXZ(math.rad(pitch or 0), 0, 0) * s.Vector3.new(0, 0, -1)
end

-- Angle between the arrow (fingers to `through`) and the aim, and the way of the string along the aim.
local function arrowOf(s: any, frames: any, pitch: number?, through: any?): (number, number)
	local along, aim = (through or frames.nock) - frames.fingers, aimOf(s, pitch)
	return math.deg(math.acos(math.clamp(along.Unit:Dot(aim), -1, 1))), along:Dot(aim)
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
		s.ik.fit(rig, result, s.data.get(id).draw, fraction, o.pelvis, o.pitch)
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

-- Distance of a point to the box of a part, negative inside. core: share of the width and depth of the box that counts.
local function outside(body: any, frames: any, part: string, core: number, point: any): number
	local size = body.parts[part][3]
	local p = frames[part]:Inverse() * point
	local x, y, z =
		math.abs(p.X) - size[1] / 2 * core, math.abs(p.Y) - size[2] / 2, math.abs(p.Z) - size[3] / 2 * core
	local out = math.sqrt(math.max(x, 0) ^ 2 + math.max(y, 0) ^ 2 + math.max(z, 0) ^ 2)
	return out + math.min(math.max(x, y, z), 0)
end

-- Smallest distance of a sampled part box to torso, pelvis and head.
local function clearance(s: any, body: any, frames: any, part: string, core: number): number
	local size = body.parts[part][3]
	local least = math.huge
	for i = -2, 2 do
		for k = -2, 2 do
			for j = -4, 4 do
				local point = frames[part]
					* s.Vector3.new(i / 4 * size[1] * core, j / 8 * size[2], k / 4 * size[3] * core)
				for _, other in ipairs({ "UpperTorso", "LowerTorso", "Head" }) do
					least = math.min(least, outside(body, frames, other, 1, point))
				end
			end
		end
	end
	return least
end

-- One archer as the client keeps it: every state goes on from the pose shown last, the pitch follows the camera (`look`,
-- degrees). step() checks the turn per frame.
local function newArcher(s: any, rig: any, id: string, time: number, race: string, label: string): any
	local below = ready(s, race)
	local archer: any = { shown = below, state = nil, t = 0, seen = 0, from = nil, look = 0, pitch = 0 }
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
			archer.pitch = s.ik.followPitch(archer.pitch, aimOf(s, archer.look), 1 / 60)
			local now = shown(s, rig, id, archer.state, archer.t, time, {
				pitch = archer.pitch,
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
				expect(arrowOf(s, frames, 0, frames.handle.Position) > 20, body.name .. " points off")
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
			local miss, off = (frames.fingers - frames.cheek).Magnitude, arrowOf(s, frames)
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
			local _, length = arrowOf(s, frames)
			expect(
				length >= DRAW - 1e-3 and length < 2.6,
				string.format("%s: arrow on the bow, %.2f", label, length)
			)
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
						(at - s.Vector3.new(0, rig.arrow, 0.45)).Magnitude < 0.02,
						label .. " fingers at the resting string"
					)
				end
				expect(
					arrowOf(s, frames) <= ARROW,
					string.format("%s: %.1f off at %d", label, (arrowOf(s, frames)), step)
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
			local miss, off = (frames.fingers - frames.cheek).Magnitude, arrowOf(s, frames)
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

-- The bodies with the keys their race really plays: the Orc keys belong to the Orc scales.
local function eachRealBody(s: any, run: (string, string, any, any) -> ())
	eachBody(s, function(label, id, body, rig)
		if body.orc == (id == "bow/Orc") then
			run(label, id, body, rig)
		end
	end)
end

case("pitch: at -30, 0 and +30 the arrow lies on the aim from the nock on, the bow square to it", function(s)
	eachBody(s, function(label, id, body, rig)
		for _, pitch in ipairs(PITCHES) do
			for step = 0, 12 do
				local frames =
					kinematics(s, body, (shown(s, rig, id, "drawing", 0.5 + step / 24, 1, { pitch = pitch })))
				local off = arrowOf(s, frames, pitch)
				local name = string.format("%s pitch %d at %d", label, pitch, step)
				expect(off <= ARROW, string.format("%s: arrow %.1f off", name, off))
				local square = s.CFrame.fromEulerAnglesYXZ(math.rad(pitch), 0, 0)
				expect(turn(frames.handle, square) < 0.5, name .. ": bow")
				if step == 12 then
					local miss = (frames.fingers - frames.cheek).Magnitude
					expect(miss <= MISS, string.format("%s: miss %.3f", name, miss))
				end
			end
		end
	end)
end)

case(
	"full draw is at least 1.2 long along the aim at every pitch; only wide hands go outward, and less there",
	function(s)
		eachRealBody(s, function(label, id, body, rig)
			local wide = string.find(body.name, "avatar", 1, true) == nil
			expect((rig.outward > 0) == wide, label .. " outward only for wide hands")
			for pitch = -30, 30, 5 do
				local frames = kinematics(s, body, (shown(s, rig, id, "holding", 0, 1, { pitch = pitch })))
				local _, length = arrowOf(s, frames, pitch)
				expect(length >= DRAW - 1e-3, string.format("%s pitch %d: %.3f long", label, pitch, length))
				local miss = (frames.fingers - frames.cheek).Magnitude
				if not wide then
					expect(miss < 1e-2, label .. " at the anchor itself")
				elseif body.name == "block" and pitch == 30 then -- here the length decides
					expect(miss > 0.05 and miss < 0.13, string.format("%s: capped, %.3f", label, miss))
					expect(length < DRAW + 0.01, string.format("%s: up to the limit, %.3f", label, length))
				else
					expect(math.abs(miss - rig.outward) < 1e-2 or length < DRAW + 0.01, label .. " beside it")
				end
			end
		end)
	end
)

-- Middle of the arrow (0.12 thick) to the boxes. Clear of the hand; on real avatars the forearm is deeper than the hand, so there
-- the arrow touches its rounded box (0.7 of the width). At the height of the Handle it ran 0.2 to 0.6 deep through both.
case("the arrow passes over the bow hand and along the top of the forearm", function(s)
	local failures = {}
	eachBody(s, function(label, id, body, rig)
		for _, pitch in ipairs(PITCHES) do
			local hand, forearm = math.huge, math.huge
			for step = 12, 24 do
				local frames =
					kinematics(s, body, (shown(s, rig, id, "drawing", step / 24, 1, { pitch = pitch })))
				local along = (frames.nock - frames.fingers).Unit
				for i = 0, 52 do -- 2.6 studs
					local point = frames.fingers + along * (i / 20)
					hand = math.min(hand, outside(body, frames, "RightHand", 1, point))
					forearm = math.min(forearm, outside(body, frames, "RightLowerArm", 0.7, point))
				end
			end
			if hand < 0.05 or forearm < -0.01 then
				table.insert(failures, string.format("%s %d: %.3f %.3f", label, pitch, hand, forearm))
			end
		end
	end)
	expect(#failures == 0, table.concat(failures, "; "))
end)

case("Robelior: three bows preserve nock, cheek, aim and arrow clearance on every race", function(s)
	-- The full box is an upper bound on the visible forearm. Keep the known overlap from growing and
	-- require the line to clear the rounded core. These are measurements, not visual acceptance.
	local forearmLimit =
		{ Human = -0.054, Elf = -0.035, Dwarf = -0.090, Orc = -0.078 } :: { [string]: number }
	for _, race in ipairs(RACES) do
		local id = s.data.forRace("bow", race)
		local below = ready(s, race)
		for _, bow in Robelior.bows do
			local body = Robelior.build(race, bow, s.grips)
			local rig = assert(s.ik.rig(measured(s, body)), race .. " " .. bow)
			local miss, off, draw, hand, forearm, core = 0, 0, math.huge, math.huge, math.huge, math.huge
			for pitch = -30, 30, 5 do
				for step = 30, 60 do
					local poses = shown(s, rig, id, "drawing", step / 60, 1, { pitch = pitch, below = below })
					local frames = kinematics(s, body, poses)
					local angle, pull = arrowOf(s, frames, pitch)
					off = math.max(off, angle)
					if step == 30 then
						local fingers = frames.handle:PointToObjectSpace(frames.fingers)
						expect(
							(fingers - s.Vector3.new(0, rig.arrow, body.stringZ)).Magnitude < 0.02,
							race .. " " .. bow .. " nock at registered string"
						)
					elseif step == 60 then
						miss = math.max(miss, (frames.fingers - frames.cheek).Magnitude)
						draw = math.min(draw, pull)
					end
					local along = (frames.nock - frames.fingers).Unit
					for i = 0, 52 do
						local point = frames.fingers + along * (i / 20) -- same 2.6-stud trace as the existing case
						hand = math.min(hand, outside(body, frames, "RightHand", 1, point))
						forearm = math.min(forearm, outside(body, frames, "RightLowerArm", 1, point))
						core = math.min(core, outside(body, frames, "RightLowerArm", 0.7, point))
					end
				end
			end
			local label = race .. " " .. bow
			expect(
				miss <= MISS and off <= 0.1 and draw >= DRAW,
				string.format("%s: cheek %.4f, aim %.3f, draw %.4f", label, miss, off, draw)
			)
			expect(
				hand >= 0.055 and core >= 0.015 and forearm >= forearmLimit[race],
				string.format(
					"%s: arrow centre to hand %.4f, forearm %.4f, forearm core %.4f",
					label,
					hand,
					forearm,
					core
				)
			)
		end
	end
end)

case("pitched: string hand and forearms keep off head and torso within the measured numbers", function(s)
	local failures = {}
	eachRealBody(s, function(label, id, body, rig)
		for _, pitch in ipairs({ -30, 30 }) do
			local least = { hand = math.huge, forearm = math.huge, bow = math.huge }
			for step = 6, 24 do
				local frames =
					kinematics(s, body, (shown(s, rig, id, "drawing", step / 24, 1, { pitch = pitch })))
				least.hand = math.min(least.hand, clearance(s, body, frames, "LeftHand", 1))
				least.forearm = math.min(least.forearm, clearance(s, body, frames, "LeftLowerArm", 0.7))
				least.bow = math.min(least.bow, clearance(s, body, frames, "RightLowerArm", 0.7))
			end
			local limit = if string.find(body.name, "avatar", 1, true)
				then CLEARANCE_PITCHED.avatar
				else CLEARANCE_PITCHED.block
			for part, value in pairs(least) do
				if value < (limit :: any)[part] then
					table.insert(failures, string.format("%s %d %s %.3f", label, pitch, part, value))
				end
			end
		end
	end)
	expect(#failures == 0, table.concat(failures, "; "))
end)

case("pitched: the limbs of the bow keep off head and torso from the nock on", function(s)
	local failures = {}
	eachRealBody(s, function(label, id, body, rig)
		local least = math.huge
		for _, pitch in ipairs(PITCHES) do
			for step = 12, 24 do
				local frames =
					kinematics(s, body, (shown(s, rig, id, "drawing", step / 24, 1, { pitch = pitch })))
				for up = -20, 20 do
					local point = frames.handle * s.Vector3.new(0, up / 10, math.abs(up) / 20 * 0.45)
					for _, other in ipairs({ "UpperTorso", "LowerTorso", "Head" }) do
						least = math.min(least, outside(body, frames, other, 1, point))
					end
				end
			end
		end
		-- The corner of a block body: touched on the way at +-30, clear when level.
		if least < (if string.find(body.name, "avatar", 1, true) then 0.2 else -0.15) then
			table.insert(failures, string.format("%s %.3f", label, least))
		end
	end)
	expect(#failures == 0, table.concat(failures, "; "))
end)

case("followPitch: clamped to 30 degrees, smoothed, stands still without time or with a bad look", function(s)
	local follow = s.ik.followPitch
	for _, look in ipairs({ 80, 30, 12, -12, -80 }) do
		local pitch = 0
		for _ = 1, 60 do
			local before = pitch
			pitch = follow(pitch, aimOf(s, look), 1 / 60)
			expect(math.abs(pitch - before) < 12, "no jump")
		end
		expect(math.abs(pitch - math.clamp(look, -30, 30)) < 0.1, "arrives at " .. look)
	end
	expect(follow(7, aimOf(s, 30), 0) == 7 and follow(7, aimOf(s, 30), -1) == 7, "no time")
	expect(follow(7, s.Vector3.new(0 / 0, 0, 0), 1) == 7, "not a number")
	expect(follow(7, s.Vector3.new(0, 1, 0), 1e3) == 30, "straight up")
	-- the same way in the same time, whatever the frame rate
	local once, twice = follow(0, aimOf(s, 30), 1 / 30), follow(0, aimOf(s, 30), 1 / 60)
	expect(math.abs(once - follow(twice, aimOf(s, 30), 1 / 60)) < 1e-3, "frame rate")
end)

case(
	"no pop when the camera jumps between -90 and 90 in draw and hold, nor at the release and after it",
	function(s)
		eachArcher(s, function(label, id, race, rig)
			for _, time in ipairs({ 0.05, 0.25, 1 }) do
				for _, first in ipairs({ 90, -90 }) do
					local name = string.format("%s %.2f s camera %d", label, time, first)
					local archer = newArcher(s, rig, id, time, race, name)
					archer.look = first
					archer.enter("drawing")
					archer.step(math.ceil(time * 60 * 0.6))
					archer.look = -first
					archer.step(math.ceil(time * 60 * 0.4) + 2)
					for _, count in ipairs({ 3, 9, 40 }) do
						archer.look = -archer.look
						archer.step(count)
					end
					local held = archer.shown
					archer.enter("releasing")
					archer.step(1)
					for part, pose in pairs(held) do -- the recoil starts on the pitched pose, not on the keys
						local turned = turn(frameOf(s, pose), frameOf(s, archer.shown[part]))
						expect(
							turned < 0.5,
							string.format("%s: %s %.1f deg at the release", name, part, turned)
						)
					end
					archer.look = -archer.look -- no longer followed
					archer.step(8)
					archer.enter("drawing")
					archer.step(math.ceil(time * 60) + 4)
					archer.enter("idle")
					archer.step(20)
				end
			end
		end)
	end
)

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
exported.kit = { RIGS = RIGS }
return exported
