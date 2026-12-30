--!strict
-- Bodies and forward kinematics for the two-handed guard checks: tests/shared/HaftHandCases.luau and the offline solver
-- tools/anim/guard_solver.luau use the same code. Lune CFrames (rb = require("@lune/roblox")), no Studio.
-- A rig is data: { name, races, scale, joints = { [joint] = { c0, c1 } }, boxes (half sizes), forearm, hand, rightGrip,
-- fingers, headSize, groundY? }. Two kinds:
--   default(rb, scale)       the approximate default R15 block body of WeaponGripCases (RIG, NECK, LEFT_SHOULDER), scaled like
--                            RaceGuardCases.bodyFrames; the one with a fitted ground plane.
--   fromBody(rb, body, ...)  a body table of RosterManifest / KitManifest* (size and attachments per part): the joint frames
--                            are the RigAttachments of parent and child, as the Humanoid rig of a worn figure has them.
-- Poses are { [part] = CFrame }: the joint Transforms of UpperTorso, Head and the six arm parts (LowerTorso: none).
type Pose = { [string]: any }

local GuardRigs = {}

local IDLE_HIP_FLEX = 22 -- legs are not keyed; the idle stance, as WeaponGripCases
GuardRigs.FACE_HALF = 0.6 -- half size of the face box (the head cube of the model), times the head scale
GuardRigs.FOREARM_CORE = 0.7 -- share of the limb width that counts for the forearm
GuardRigs.HAND_RADIUS = 0.3

local function vec(rb: any, v: { number }): any
	return rb.Vector3.new(v[1], v[2], v[3])
end

local function pair(rb: any, c0: { number }, c1: { number }): any
	return { c0 = rb.CFrame.new(c0[1], c0[2], c0[3]), c1 = rb.CFrame.new(c1[1], c1[2], c1[3]) }
end

-- scale = { width, height, depth, head }
function GuardRigs.default(rb: any, scale: { number }, name: string): any
	local w, h, d, k = scale[1], scale[2], scale[3], scale[4]
	local function s(v: { number }): { number }
		return { v[1] * w, v[2] * h, v[3] * d }
	end
	local joints = {
		Root = pair(rb, s({ 0, -1, 0 }), s({ 0, -0.2, 0 })),
		Waist = pair(rb, s({ 0, 0.2, 0 }), s({ 0, -0.8, 0 })),
		Neck = pair(rb, s({ 0, 0.8, 0 }), { 0, -0.6 * k, 0 }),
		RightShoulder = pair(rb, s({ 1, 0.563, 0 }), s({ -0.5, 0.42, 0 })),
		LeftShoulder = pair(rb, s({ -1, 0.563, 0 }), s({ 0.5, 0.42, 0 })),
		RightElbow = pair(rb, s({ 0, -0.334, 0 }), s({ 0, 0.261, 0 })),
		LeftElbow = pair(rb, s({ 0, -0.334, 0 }), s({ 0, 0.261, 0 })),
		RightWrist = pair(rb, s({ 0, -0.5, 0 }), s({ 0, 0.125, 0 })),
		LeftWrist = pair(rb, s({ 0, -0.5, 0 }), s({ 0, 0.125, 0 })),
		RightHip = pair(rb, s({ 0.5, -0.2, 0 }), s({ 0, 0.42, 0 })),
		LeftHip = pair(rb, s({ -0.5, -0.2, 0 }), s({ 0, 0.42, 0 })),
	}
	return {
		name = name,
		scale = scale,
		joints = joints,
		boxes = {
			lower = vec(rb, { w, 0.2 * h, 0.5 * d }),
			upper = vec(rb, { w, 0.8 * h, 0.5 * d }),
			thigh = vec(rb, { 0.5 * w, 0.61 * h, 0.5 * d }),
		},
		head = rb.Vector3.new(0.6 * k, 0.6 * k, 0.6 * k),
		forearm = vec(rb, { 0.5 * w, 0.526 * h, 0.5 * d }),
		rightGrip = rb.CFrame.new(0, -0.15 * h, 0) * rb.CFrame.Angles(math.rad(-90), 0, 0),
		fingers = rb.Vector3.new(0, -0.15 * h, 0),
		headSize = rb.Vector3.new(1.2 * k, 1.2 * k, 1.2 * k),
		groundY = -2.57 * h,
	}
end

-- body: { [part] = { size = { x, y, z }, attachments = { [name] = { x, y, z } } } }
function GuardRigs.fromBody(rb: any, body: any, name: string, races: { string }): any
	local function at(part: string, attachment: string): { number }
		local data = body[part]
		local found = data and data.attachments[attachment]
		assert(found, string.format("%s: %s has no %s", name, part, attachment))
		return found
	end
	local function joint(parent: string, child: string, attachment: string): any
		return pair(rb, at(parent, attachment), at(child, attachment))
	end
	local joints: { [string]: any } = {
		Root = { c0 = rb.CFrame.new(), c1 = rb.CFrame.new(vec(rb, at("LowerTorso", "RootRigAttachment"))) },
		Waist = joint("LowerTorso", "UpperTorso", "WaistRigAttachment"),
		Neck = joint("UpperTorso", "Head", "NeckRigAttachment"),
	}
	for _, side in ipairs({ "Left", "Right" }) do
		joints[side .. "Shoulder"] = joint("UpperTorso", side .. "UpperArm", side .. "ShoulderRigAttachment")
		joints[side .. "Elbow"] = joint(side .. "UpperArm", side .. "LowerArm", side .. "ElbowRigAttachment")
		joints[side .. "Wrist"] = joint(side .. "LowerArm", side .. "Hand", side .. "WristRigAttachment")
		joints[side .. "Hip"] = joint("LowerTorso", side .. "UpperLeg", side .. "HipRigAttachment")
	end
	local function half(part: string): any
		local size = body[part].size
		return rb.Vector3.new(size[1] / 2, size[2] / 2, size[3] / 2)
	end
	local lower = body.LeftLowerArm.size
	return {
		name = name,
		races = races,
		joints = joints,
		boxes = { lower = half("LowerTorso"), upper = half("UpperTorso"), thigh = half("LeftUpperLeg") },
		head = half("Head"),
		forearm = half("LeftLowerArm"),
		coreWidth = math.min(lower[1], lower[3]) / 2 * GuardRigs.FOREARM_CORE,
		-- the grip attachments of the hand carry the turn of Rx(-90) (tests/shared/BowRigs)
		rightGrip = rb.CFrame.new(vec(rb, at("RightHand", "RightGripAttachment")))
			* rb.CFrame.Angles(math.rad(-90), 0, 0),
		fingers = vec(rb, at("LeftHand", "LeftGripAttachment")),
		headSize = vec(rb, body.Head.size),
		groundY = nil,
	}
end

-- All bodies of the checks: { name, races, rig }. s.load(path, env) reads a manifest module.
function GuardRigs.all(rb: any, load: (string) -> any): { any }
	local list = {}
	local function add(rig: any)
		table.insert(list, rig)
	end
	local default = GuardRigs.default(rb, { 1, 1, 1, 1 }, "default R15")
	default.races = { "Human", "Elf", "Dwarf", "Orc" }
	add(default)
	local orc = GuardRigs.default(rb, { 1.25, 1.1, 1.15, 0.92 }, "default R15, Orc scales")
	orc.races = { "Orc" }
	add(orc)
	local roster = load("src/server/RosterManifest.luau")
	local figure = { orc = "Orc", dwarf = "Dwarf", elf_m = "Elf", elf_f = "Elf" }
	for _, entry in ipairs(roster.races) do
		if figure[entry.id] then
			add(GuardRigs.fromBody(rb, entry.body, "RosterManifest " .. entry.id, { figure[entry.id] }))
		end
	end
	add(GuardRigs.fromBody(rb, load("src/server/KitManifest.luau").body, "KitManifest dwarf", { "Dwarf" }))
	add(
		GuardRigs.fromBody(
			rb,
			load("src/server/KitManifestHumanF.luau").body,
			"KitManifestHumanF",
			{ "Human" }
		)
	)
	add(
		GuardRigs.fromBody(
			rb,
			load("src/server/KitManifestRobeliorHumanM.luau").body,
			"KitManifestRobeliorHumanM",
			{ "Human" }
		)
	)
	return list
end

local function joint(parent: any, j: any, transform: any): any
	return parent * j.c0 * transform * j.c1:Inverse()
end

-- grip: WeaponGrips entry of the base type. pose: [part] = CFrame (missing = no turn).
function GuardRigs.frames(rb: any, rig: any, pose: Pose, grip: any): any
	local identity = rb.CFrame.new()
	local function at(part: string): any
		return pose[part] or identity
	end
	local j = rig.joints
	local f: any = {}
	f.lower = joint(identity, j.Root, identity)
	f.upper = joint(f.lower, j.Waist, at("UpperTorso"))
	f.head = joint(f.upper, j.Neck, at("Head"))
	local flex = rb.CFrame.Angles(math.rad(IDLE_HIP_FLEX), 0, 0)
	f.rightThigh = joint(f.lower, j.RightHip, flex)
	f.leftThigh = joint(f.lower, j.LeftHip, flex)
	for _, side in ipairs({ "Right", "Left" }) do
		local arm = joint(f.upper, j[side .. "Shoulder"], at(side .. "UpperArm"))
		f[side .. "LowerArm"] = joint(arm, j[side .. "Elbow"], at(side .. "LowerArm"))
		f[side .. "Hand"] = joint(f[side .. "LowerArm"], j[side .. "Wrist"], at(side .. "Hand"))
	end
	local toolGrip = rb.CFrame.new(grip.gripPosX, grip.gripPosY, grip.gripPosZ)
		* rb.CFrame.Angles(math.rad(grip.gripPitchDeg), 0, 0)
	f.handle = f.RightHand * rig.rightGrip * toolGrip:Inverse()
	f.gripZ = grip.gripPosZ
	return f
end

-- BowIK.Measured of the rig for HaftHand.rig, with the Tool.Grip of the base type.
function GuardRigs.measured(rb: any, rig: any, grip: any): any
	local joints: { [string]: any } = {}
	local names = {
		Head = "Neck",
		RightUpperArm = "RightShoulder",
		RightLowerArm = "RightElbow",
		RightHand = "RightWrist",
		LeftUpperArm = "LeftShoulder",
		LeftLowerArm = "LeftElbow",
		LeftHand = "LeftWrist",
	}
	for part, name in pairs(names) do
		joints[part] = rig.joints[name]
	end
	return {
		joints = joints,
		headSize = rig.headSize,
		leftGrip = rb.CFrame.new(rig.fingers) * rb.CFrame.Angles(math.rad(-90), 0, 0),
		rightGrip = rig.rightGrip,
		toolGrip = rb.CFrame.new(grip.gripPosX, grip.gripPosY, grip.gripPosZ)
			* rb.CFrame.Angles(math.rad(grip.gripPitchDeg), 0, 0),
		stringZ = 0,
		leftHand = rb.Vector3.new(0.6, 0.6, 0.6),
		rightHand = rb.Vector3.new(0.6, 0.6, 0.6),
	}
end

-- The head of the axe meshes eldoria-weapon-toy-*-axe-v3 (assets/specs, decoded specs): meshSizeStudsAtWiring is
-- { x thickness, y width, z length }; the hand grip is at the mesh origin and the butt 0.112 m = 0.4 studs behind it, so the tip
-- is z - 0.4 from the fist. The head covers headFit.headLengthMm / 280 (studs = m / 0.28) of the haft up to the tip but never
-- starts nearer than 1.0 (the second hand holds the haft band at 0.81). Wide samples (the envelope convention of
-- WeaponGripCases: width on Y) over the largest head of all specs, plus `margin` studs. Used for the GUARD only: a swing
-- keeps the older envelope (the swing keys were tuned on it, WeaponGripCases).
GuardRigs.V3_BUTT = -0.4
function GuardRigs.axeV3Envelope(base: any, specs: { any }, margin: number): any
	local half, tip, length = 0, 0, 0
	for _, spec in ipairs(specs) do
		local size = spec.meshSizeStudsAtWiring
		half = math.max(half, size.y / 2)
		tip = math.max(tip, size.z + GuardRigs.V3_BUTT)
		length = math.max(length, (spec.headFit and spec.headFit.headLengthMm or 0) / 280)
	end
	local envelope = table.clone(base)
	envelope.butt = GuardRigs.V3_BUTT
	envelope.tip = tip
	envelope.from = math.max(1.0, tip - length)
	envelope.yMin = -half - margin
	envelope.yMax = half + margin
	return envelope
end

-- Guard samples of a two-handed variant: its envelope of the swing tests and, for the axe, the larger v3 head.
function GuardRigs.guardSamples(model: any, variant: string, gripZ: number, v3: any?): { any }
	local list = model.envelopeSamples(model.TWO_HANDED[variant], gripZ)
	if v3 then
		for _, sample in ipairs(model.envelopeSamples(v3, gripZ)) do
			table.insert(list, sample)
		end
	end
	return list
end

-- Signed distance of p to a box (frame, half sizes); negative inside.
function GuardRigs.boxDistance(rb: any, frame: any, half: any, p: any): number
	local l = frame:PointToObjectSpace(p)
	local q = rb.Vector3.new(math.abs(l.X) - half.X, math.abs(l.Y) - half.Y, math.abs(l.Z) - half.Z)
	local outside = rb.Vector3.new(math.max(q.X, 0), math.max(q.Y, 0), math.max(q.Z, 0)).Magnitude
	return outside + math.min(math.max(q.X, q.Y, q.Z), 0)
end

-- samples: { { p = { x, y, z } in Handle space, r } } (WeaponGripCases.model.envelopeSamples).
-- Returns the weapon's distance to the ground (nil: no ground plane), to the torso, waist and thigh boxes, and to the head box.
function GuardRigs.clearance(rb: any, rig: any, f: any, samples: { any }): (number?, number, number)
	local boxes = {
		{ f.lower, rig.boxes.lower },
		{ f.upper, rig.boxes.upper },
		{ f.rightThigh, rig.boxes.thigh },
		{ f.leftThigh, rig.boxes.thigh },
	}
	local ground, body, head = math.huge, math.huge, math.huge
	for _, sample in ipairs(samples) do
		local p = f.handle * rb.Vector3.new(sample.p[1], sample.p[2], sample.p[3])
		if rig.groundY then
			ground = math.min(ground, p.Y - sample.r - rig.groundY)
		end
		for _, box in ipairs(boxes) do
			body = math.min(body, GuardRigs.boxDistance(rb, box[1], box[2], p) - sample.r)
		end
		head = math.min(head, GuardRigs.boxDistance(rb, f.head, rig.head, p) - sample.r)
	end
	return if rig.groundY then ground else nil, body, head
end

-- Clearance in the FRONT VIEW of the face: every point of the weapon, both forearms and both hands that lies in front of the
-- middle of the head (its -Z side, where the face is) is projected on the plane of the face box; the result is how far the
-- nearest one is outside the face rectangle (half FACE_HALF * head scale), minus the radius of the point. Negative =
-- covers the face from the front. Returns the number and the name of the offender.
function GuardRigs.face(rb: any, rig: any, f: any, samples: { any }): (number, string)
	local worst, who = math.huge, "none"
	local function consider(p: any, r: number, label: string)
		local l = f.head:PointToObjectSpace(p)
		if l.Z >= 0 then
			return -- behind the middle of the head: not in front of the face
		end
		local dx, dy = math.abs(l.X) - rig.head.X, math.abs(l.Y) - rig.head.Y
		local outside = if dx > 0 or dy > 0
			then math.sqrt(math.max(dx, 0) ^ 2 + math.max(dy, 0) ^ 2)
			else math.max(dx, dy)
		if outside - r < worst then
			worst, who = outside - r, label
		end
	end
	for _, sample in ipairs(samples) do
		consider(f.handle * rb.Vector3.new(sample.p[1], sample.p[2], sample.p[3]), sample.r, "weapon")
	end
	local core = rig.coreWidth or (rig.forearm.X * GuardRigs.FOREARM_CORE)
	for _, side in ipairs({ "Right", "Left" }) do
		local arm = f[side .. "LowerArm"]
		for i = 0, 8 do
			consider(arm * rb.Vector3.new(0, rig.forearm.Y * (-1 + i / 4), 0), core, side .. " forearm")
		end
		consider(f[side .. "Hand"].Position, GuardRigs.HAND_RADIUS, side .. " hand")
	end
	return worst, who
end

-- Distance of the left fingers from the grip point `at` studs from the right fist along the haft (Handle Z).
function GuardRigs.gap(rb: any, rig: any, f: any, at: number): number
	local fingers = f.handle:PointToObjectSpace(f.LeftHand * rig.fingers)
	return (fingers - rb.Vector3.new(0, 0, f.gripZ - at)).Magnitude
end

return GuardRigs
