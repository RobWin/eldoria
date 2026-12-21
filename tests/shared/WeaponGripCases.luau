--!strict
-- Tests for src/shared/Eldoria/WeaponGrips.luau (prototype held-weapon grip data) and the pure forward-
-- kinematics check that the -70 deg grip plus the compensated MeleePoseData RightHand keys keep the blade
-- DIRECTION the keys were tuned for with the old -50 deg grip; the sword edge-axis twist (frozen from the
-- pre-twist keys); and an OFFLINE R15 model (approximate default R15 attachment offsets, torso keys, CFrame
-- slerp, driver easing) calibrated against Studio numbers measured BEFORE the twist/axe change. The model
-- results are not Studio evidence; see docs/MELEE-ANIMATION.md, Held-weapon grip.
-- subject = { grips = WeaponGrips, poses = MeleePoseData, read = fs.readFile }
type Case = { name: string, run: (any) -> () }
type Vec = { number }
type Mat = { { number } }

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Double-precision 3x3 rotations (not Roblox CFrame: float32 would add ~0.03 deg of noise).
local function mul(a: Mat, b: Mat): Mat
	local r: Mat = {}
	for i = 1, 3 do
		r[i] = {}
		for j = 1, 3 do
			r[i][j] = a[i][1] * b[1][j] + a[i][2] * b[2][j] + a[i][3] * b[3][j]
		end
	end
	return r
end
local function rotX(deg: number): Mat
	local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
	return { { 1, 0, 0 }, { 0, c, -s }, { 0, s, c } }
end
local function rotY(deg: number): Mat
	local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
	return { { c, 0, s }, { 0, 1, 0 }, { -s, 0, c } }
end
local function rotZ(deg: number): Mat
	local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
	return { { c, -s, 0 }, { s, c, 0 }, { 0, 0, 1 } }
end
-- The data convention: CFrame.fromEulerAnglesYXZ(rx, ry, rz) = Ry * Rx * Rz.
local function key(pose: any): Mat
	pose = pose or {}
	return mul(mul(rotY(pose.ry or 0), rotX(pose.rx or 0)), rotZ(pose.rz or 0))
end
local function apply(m: Mat, v: Vec): Vec
	return {
		m[1][1] * v[1] + m[1][2] * v[2] + m[1][3] * v[3],
		m[2][1] * v[1] + m[2][2] * v[2] + m[2][3] * v[3],
		m[3][1] * v[1] + m[3][2] * v[2] + m[3][3] * v[3],
	}
end
local function angle(a: Vec, b: Vec): number
	local na = math.sqrt(a[1] ^ 2 + a[2] ^ 2 + a[3] ^ 2)
	local nb = math.sqrt(b[1] ^ 2 + b[2] ^ 2 + b[3] ^ 2)
	local dot = (a[1] * b[1] + a[2] * b[2] + a[3] * b[3]) / (na * nb)
	return math.deg(math.acos(math.clamp(dot, -1, 1)))
end

-- Blade (-Z of the Handle) in the UpperTorso frame: shoulder * elbow * wrist keys, then the measured
-- Handle = RightHand * Rx(-90) * Grip^-1 (the Grip offset does not change the direction).
local function bladeDirection(poses: any, gripPitchDeg: number): Vec
	local m = mul(mul(key(poses.RightUpperArm), key(poses.RightLowerArm)), key(poses.RightHand))
	m = mul(mul(m, rotX(-90)), rotX(-gripPitchDeg))
	return apply(m, { 0, 0, -1 })
end

-- FROZEN BASELINE: blade direction per non-neutral keyframe of the keys tuned in Studio with the -50 deg
-- grip (MeleePoseData at a555240, before the -70 compensation), computed with bladeDirection(poses, -50).
-- Do not regenerate from the current data: that would make the test compare the data with itself.
local OLD_GRIP_PITCH = -50
local BASELINE: { [string]: { [number]: Vec } } = {
	sword_1 = {
		[2] = { 0.217140, 0.973857, 0.066737 },
		[3] = { 0.151969, 0.232172, -0.960730 },
		[4] = { -0.133356, 0.425090, -0.895273 },
		[5] = { -0.311338, 0.323147, -0.893669 },
	},
	sword_2 = {
		[2] = { -0.198328, 0.963627, -0.179137 },
		[3] = { -0.318454, 0.207912, -0.924857 },
		[4] = { 0.056023, 0.140810, -0.988450 },
		[5] = { 0.266245, 0.258819, -0.928507 },
	},
	sword_3 = {
		[2] = { 0.009884, 0.809719, 0.586734 },
		[3] = { 0.056023, -0.085152, -0.994792 },
		[4] = { 0.056023, 0.175220, -0.982934 },
		[5] = { 0.021658, 0.126798, -0.991692 },
	},
	axe_1 = {
		[2] = { 0.266693, 0.947741, 0.175106 },
		-- [3] and [4] are EXPLICITLY REPLACED entries (axe_1 retune for the smaller prototype axe: the old ones,
		-- { 0.003900, 0.088885, -0.996034 } and { 0.005743, 0.277005, -0.960851 }, put the head below the
		-- ground in the offline model). Frozen from the retuned keys (contact hand rx -42.9; overshoot elbow 30,
		-- hand rx -36.92) with bladeDirection(poses, -70): the blade is 7 deg (contact) and 13 deg (overshoot,
		-- partly offset by the 20 deg elbow lift) higher than the tuned one.
		[3] = { 0.010015, 0.209353, -0.977789 },
		[4] = { 0.002219, 0.391817, -0.920041 },
		[5] = { 0.004503, 0.175220, -0.984519 },
	},
	axe_2 = {
		[2] = { 0.491668, 0.818301, -0.297735 },
		[3] = { 0.137126, 0.180381, -0.973991 },
		[4] = { -0.117511, 0.231778, -0.965645 },
		[5] = { -0.230159, 0.316578, -0.920220 },
	},
}
-- Rounding the stored keys to 2 decimals costs < 0.005 deg; a wrong sign costs 40 deg, an rx-only shift
-- 1.5-7.5 deg on every key with rz ~= 0.
local TOLERANCE_DEG = 0.05

local STEPS: { { any } } = { { "sword", 1 }, { "sword", 2 }, { "sword", 3 }, { "axe", 1 }, { "axe", 2 } }

-- Handle frame in the UpperTorso frame (rotation only), same chain as bladeDirection.
local function handleAxis(poses: any, gripPitchDeg: number, axis: Vec): Vec
	local m = mul(mul(key(poses.RightUpperArm), key(poses.RightLowerArm)), key(poses.RightHand))
	return apply(mul(mul(m, rotX(-90)), rotX(-gripPitchDeg)), axis)
end

-- FROZEN EDGE BASELINE: the forward edge (Handle -Y after the prototype sword geometry swap) of the twisted
-- sword_1/sword_2 keys must lie where s * (old Handle X) lay with the PRE-TWIST keys (MeleePoseData at 4c555f7)
-- and the -70 grip: handleAxis(oldPoses, -70, { s, 0, 0 }), s = -1 for sword_1 and +1 for sword_2 (sign rule:
-- that edge led the tip velocity at contact, see the model case below). Not computed from the current keys.
-- OPEN: sword_2 is NOT twisted yet. Its twisted wind-up (ry ~89 from the neutral 0 in 0.06 s, CubicV2 Out)
-- trips the existing 60 deg per-frame pop guard in MeleeDriverCases (74.3 deg); its entries stay frozen here
-- for the follow-up and are not checked (TWISTED_STEPS).
local TWISTED_STEPS = { "sword_1" }
local EDGE_SIGN = { sword_1 = -1, sword_2 = 1 }
local EDGE_BASELINE: { [string]: { [number]: Vec } } = {
	sword_1 = {
		[2] = { -0.288851, 0.129356, -0.948595 },
		[3] = { -0.918380, -0.326133, -0.224086 },
		[4] = { -0.989456, -0.005798, 0.144718 },
		[5] = { -0.947584, -0.176648, 0.266232 },
	},
	sword_2 = {
		[2] = { 0.494564, -0.059381, -0.867111 },
		[3] = { 0.945519, 0.000000, -0.325568 },
		[4] = { 0.996192, 0.058346, 0.064780 },
		[5] = { 0.961262, 0.000000, 0.275637 },
	},
}

-- ---------------------------------------------------------------- offline R15 model (not Studio evidence)
-- Rigid transforms { R, p }; joint: Part1 = Part0 * C0 * Transform * C1^-1 (attachment rotations identity).
-- Attachment positions are APPROXIMATE default R15 block-rig values (not read from the game's avatar).
type CF = { R: Mat, p: Vec }
local IDENTITY: Mat = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }
local function cf(r: Mat?, p: Vec?): CF
	return { R = r or IDENTITY, p = p or { 0, 0, 0 } }
end
local function T(x: number, y: number, z: number): CF
	return cf(nil, { x, y, z })
end
local function cmul(a: CF, b: CF): CF
	local q = apply(a.R, b.p)
	return cf(mul(a.R, b.R), { a.p[1] + q[1], a.p[2] + q[2], a.p[3] + q[3] })
end
local function inv(a: CF): CF
	local t: Mat = {
		{ a.R[1][1], a.R[2][1], a.R[3][1] },
		{ a.R[1][2], a.R[2][2], a.R[3][2] },
		{ a.R[1][3], a.R[2][3], a.R[3][3] },
	}
	local q = apply(t, a.p)
	return cf(t, { -q[1], -q[2], -q[3] })
end
local function point(c: CF, v: Vec): Vec
	local q = apply(c.R, v)
	return { c.p[1] + q[1], c.p[2] + q[2], c.p[3] + q[3] }
end
local function quat(m: Mat): { number }
	local tr = m[1][1] + m[2][2] + m[3][3]
	if tr > 0 then
		local s = math.sqrt(tr + 1) * 2
		return { 0.25 * s, (m[3][2] - m[2][3]) / s, (m[1][3] - m[3][1]) / s, (m[2][1] - m[1][2]) / s }
	elseif m[1][1] > m[2][2] and m[1][1] > m[3][3] then
		local s = math.sqrt(1 + m[1][1] - m[2][2] - m[3][3]) * 2
		return { (m[3][2] - m[2][3]) / s, 0.25 * s, (m[1][2] + m[2][1]) / s, (m[1][3] + m[3][1]) / s }
	elseif m[2][2] > m[3][3] then
		local s = math.sqrt(1 + m[2][2] - m[1][1] - m[3][3]) * 2
		return { (m[1][3] - m[3][1]) / s, (m[1][2] + m[2][1]) / s, 0.25 * s, (m[2][3] + m[3][2]) / s }
	end
	local s = math.sqrt(1 + m[3][3] - m[1][1] - m[2][2]) * 2
	return { (m[2][1] - m[1][2]) / s, (m[1][3] + m[3][1]) / s, (m[2][3] + m[3][2]) / s, 0.25 * s }
end
local function slerp(ma: Mat, mb: Mat, t: number): Mat
	local a, b = quat(ma), quat(mb)
	local d = a[1] * b[1] + a[2] * b[2] + a[3] * b[3] + a[4] * b[4]
	if d < 0 then
		b = { -b[1], -b[2], -b[3], -b[4] }
		d = -d
	end
	local wa, wb = 1 - t, t
	if d < 0.9995 then
		local th = math.acos(d)
		wa, wb = math.sin((1 - t) * th) / math.sin(th), math.sin(t * th) / math.sin(th)
	end
	local q = { a[1] * wa + b[1] * wb, a[2] * wa + b[2] * wb, a[3] * wa + b[3] * wb, a[4] * wa + b[4] * wb }
	local n = math.sqrt(q[1] ^ 2 + q[2] ^ 2 + q[3] ^ 2 + q[4] ^ 2)
	local w, x, y, z = q[1] / n, q[2] / n, q[3] / n, q[4] / n
	return {
		{ 1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w) },
		{ 2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w) },
		{ 2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y) },
	}
end
-- Same easing as MeleePoseDriver.ease (Linear / CubicV2).
local function ease(style: string?, direction: string?, u: number): number
	local x = math.clamp(u, 0, 1)
	if style ~= "CubicV2" then
		return x
	elseif direction == "Out" then
		return 1 - (1 - x) ^ 3
	elseif direction == "InOut" then
		return if x < 0.5 then 4 * x ^ 3 else 1 - ((-2 * x + 2) ^ 3) / 2
	end
	return x ^ 3
end
local function keyCF(pose: any): CF
	pose = pose or {}
	return cf(key(pose), { pose.x or 0, pose.y or 0, pose.z or 0 })
end
-- Per part as the driver: keyed neighbours, eased alpha of the leaving keyframe, CFrame Lerp (slerp).
local function sampleCF(keyframes: any, part: string, t: number): CF
	local before, after = nil, nil
	for _, kf in ipairs(keyframes) do
		if kf.poses and kf.poses[part] then
			if kf.time <= t then
				before = kf
			elseif after == nil then
				after = kf
			end
		end
	end
	if before == nil or after == nil then
		local only = before or after
		return keyCF(only and only.poses[part])
	end
	local alpha = ease(before.easing, before.direction, (t - before.time) / (after.time - before.time))
	local a, b = keyCF(before.poses[part]), keyCF(after.poses[part])
	local p = {}
	for i = 1, 3 do
		p[i] = a.p[i] + (b.p[i] - a.p[i]) * alpha
	end
	return cf(slerp(a.R, b.R, alpha), p)
end
local RIG = {
	root = { T(0, -1, 0), T(0, -0.2, 0) },
	waist = { T(0, 0.2, 0), T(0, -0.8, 0) },
	rightShoulder = { T(1, 0.563, 0), T(-0.5, 0.42, 0) },
	rightElbow = { T(0, -0.334, 0), T(0, 0.261, 0) },
	rightWrist = { T(0, -0.5, 0), T(0, 0.125, 0) },
	rightHip = { T(0.5, -0.2, 0), T(0, 0.42, 0) },
	leftHip = { T(-0.5, -0.2, 0), T(0, 0.42, 0) },
}
local RIGHT_GRIP = cmul(T(0, -0.15, 0), cf(rotX(-90)))
-- Ground plane in the HumanoidRootPart frame, calibrated from two Studio measurements made BEFORE this change
-- (sword_3 tip 0.5 and the old axe_1 head 1.35 below the ground at contact); both give -2.76 in this model.
local GROUND_Y = -2.76
local IDLE_HIP_FLEX = 22 -- legs are not keyed; the idle stance (hips 18-26 deg) is assumed for the thigh boxes
local function joint(parent: CF, j: { CF }, transform: CF): CF
	return cmul(cmul(cmul(parent, j[1]), transform), inv(j[2]))
end
-- World (HumanoidRootPart) frames at time t; grip = { pitch, z }.
local function frames(keyframes: any, t: number, pitch: number, gripZ: number): { [string]: CF }
	local lower = joint(cf(), RIG.root, sampleCF(keyframes, "LowerTorso", t))
	local upper = joint(lower, RIG.waist, sampleCF(keyframes, "UpperTorso", t))
	local arm = joint(upper, RIG.rightShoulder, sampleCF(keyframes, "RightUpperArm", t))
	local fore = joint(arm, RIG.rightElbow, sampleCF(keyframes, "RightLowerArm", t))
	local hand = joint(fore, RIG.rightWrist, sampleCF(keyframes, "RightHand", t))
	local grip = cmul(T(0, 0, gripZ), cf(rotX(pitch)))
	local flex = cf(rotX(IDLE_HIP_FLEX))
	return {
		lower = lower,
		upper = upper,
		handle = cmul(cmul(hand, RIGHT_GRIP), inv(grip)),
		rightThigh = cmul(cmul(cmul(lower, RIG.rightHip[1]), flex), inv(RIG.rightHip[2])),
		leftThigh = cmul(cmul(cmul(lower, RIG.leftHip[1]), flex), inv(RIG.leftHip[2])),
	}
end
local function sub(a: Vec, b: Vec): Vec
	return { a[1] - b[1], a[2] - b[2], a[3] - b[3] }
end
local function lineAngle(a: Vec, b: Vec): number
	local g = angle(a, b)
	return math.min(g, 180 - g)
end
-- Tip velocity direction at time t (central difference, +-1/240 s) and the handle frame at t.
local DT = 1 / 240
local function tipMotion(keyframes: any, t: number, tipZ: number, pitch: number, gripZ: number): (Vec, CF)
	local a = point(frames(keyframes, t - DT, pitch, gripZ).handle, { 0, 0, tipZ })
	local b = point(frames(keyframes, t + DT, pitch, gripZ).handle, { 0, 0, tipZ })
	return sub(b, a), frames(keyframes, t, pitch, gripZ).handle
end
-- Signed distance from p to a box (frame c, half sizes h); negative inside.
local function boxDistance(c: CF, h: Vec, p: Vec): number
	local l = apply(inv(c).R, sub(p, c.p))
	local q = { math.abs(l[1]) - h[1], math.abs(l[2]) - h[2], math.abs(l[3]) - h[3] }
	local outside = math.sqrt(math.max(q[1], 0) ^ 2 + math.max(q[2], 0) ^ 2 + math.max(q[3], 0) ^ 2)
	return outside + math.min(math.max(q[1], q[2], q[3]), 0)
end
-- Prototype tool geometry, pinned against the server source in the model case.
local SWORD_TIP_Z = -4.4 -- blade centre -2.7, length 3.4
local AXE = { handleLength = 2.8, handleWidth = 0.35, headLength = 1.0 }
local OLD_AXE_TIP_Z, OLD_AXE_GRIP_Z = -4.0, 1.0 -- 1x1x4 handle + 2 stud box, measured with gripPosZ 1.0
local OLD_AXE_1_CONTACT_HAND = { rx = -49.9, ry = -2.65, rz = 6.73 } -- axe_1[3] before the retune (4c555f7)

local cases: { Case } = {
	{
		name = "weapongrips known types: sword and axe -70 deg, both centred",
		run = function(s)
			local sword = s.grips.get("sword")
			assert(sword.gripPitchDeg == -70, "sword pitch")
			assert(sword.gripPosX == 0 and sword.gripPosY == 0 and sword.gripPosZ == 0, "sword grip centred")
			local axe = s.grips.get("axe")
			assert(axe.gripPitchDeg == -70, "axe pitch")
			-- gripPosZ was 1.0 for the old 1x1x4 axe; re-derived as 0 for the 0.35x0.35x2.8 handle (the butt must
			-- cover the left hand about 1.06-1.10 studs behind the right hand; see WeaponGrips.byType.axe).
			assert(axe.gripPosX == 0 and axe.gripPosY == 0 and axe.gripPosZ == 0, "axe handle centred")
		end,
	},
	{
		name = "weapongrips unknown, nil and non-string types keep the legacy -50 deg grip without error",
		run = function(s)
			for _, weaponType in ipairs({ "pickaxe", "staff", "", "Sword" }) do
				local grip = s.grips.get(weaponType)
				assert(grip.gripPitchDeg == -50, tostring(weaponType) .. " legacy pitch")
				assert(grip.gripPosX == 0 and grip.gripPosY == 0 and grip.gripPosZ == 0, "legacy offset")
			end
			for _, weaponType in ipairs({ 1, true, {} } :: { any }) do
				assert(s.grips.get(weaponType).gripPitchDeg == -50, "non-string legacy")
			end
			assert(s.grips.get(nil).gripPitchDeg == -50, "nil legacy")
			assert(s.grips.LEGACY.gripPitchDeg == -50, "legacy constant is the pre-module grip")
		end,
	},
	{
		name = "weapongrips returns copies, numbers only, finite and in range",
		run = function(s)
			local copy = s.grips.get("sword")
			copy.gripPitchDeg = 999
			assert(s.grips.get("sword").gripPitchDeg == -70, "get returns a copy")
			local legacy = s.grips.get(nil)
			legacy.gripPosZ = 5
			assert(s.grips.LEGACY.gripPosZ == 0, "legacy not mutated through get")
			local all = { LEGACY = s.grips.LEGACY }
			for weaponType, grip in pairs(s.grips.byType) do
				all[weaponType] = grip
			end
			for name, grip in pairs(all) do
				local fields = 0
				for field, value in pairs(grip) do
					fields += 1
					assert(
						type(field) == "string" and isFinite(value),
						name .. "." .. tostring(field) .. " finite"
					)
				end
				assert(fields == 4, name .. " has exactly the four grip fields")
				-- tilt from vertical = pitch + 90: keep the blade between vertical and horizontal
				assert(grip.gripPitchDeg >= -90 and grip.gripPitchDeg <= 0, name .. " pitch in [-90, 0]")
				for _, field in ipairs({ "gripPosX", "gripPosY", "gripPosZ" }) do
					assert(math.abs(grip[field]) <= 2, name .. "." .. field .. " within 2 studs")
				end
			end
		end,
	},
	{
		name = "weapongrips the melee pose data has a grip for every weaponType it animates",
		run = function(s)
			for weaponType in pairs(s.poses.animations) do
				assert(s.grips.byType[weaponType] ~= nil, weaponType .. " has a grip")
			end
		end,
	},
	{
		name = "weapongrips FK: new keys with the new grip keep the tuned -50 deg blade direction per key",
		run = function(s)
			local checked = 0
			local failures = {}
			for _, step in ipairs(STEPS) do
				local data = s.poses.get(step[1], step[2])
				local pitch = s.grips.get(step[1]).gripPitchDeg
				local baseline = BASELINE[data.name]
				assert(baseline, data.name .. " has a baseline")
				for index, keyframe in ipairs(data.keyframes) do
					if keyframe.neutral then
						continue
					end
					local expected = baseline[index]
					assert(expected, string.format("%s keyframe %d has a baseline", data.name, index))
					local err = angle(bladeDirection(keyframe.poses, pitch), expected)
					if err > TOLERANCE_DEG then
						table.insert(
							failures,
							string.format("%s kf%d off by %.3f deg", data.name, index, err)
						)
					end
					checked += 1
				end
			end
			assert(#failures == 0, table.concat(failures, "; "))
			assert(checked == 20, "20 non-neutral keys checked, got " .. checked)
		end,
	},
	{
		name = "weapongrips FK: neutral hand keys stay zero, so the ready hold raises the blade 20 deg",
		run = function(s)
			for _, step in ipairs(STEPS) do
				local data = s.poses.get(step[1], step[2])
				local pitch = s.grips.get(step[1]).gripPitchDeg
				for _, which in ipairs({ 1, #data.keyframes }) do
					local poses = data.keyframes[which].poses
					local hand = poses.RightHand
					assert(hand and next(hand) == nil, data.name .. " neutral RightHand is rest")
					local old = bladeDirection(poses, OLD_GRIP_PITCH)
					local new = bladeDirection(poses, pitch)
					assert(math.abs(angle(old, new) - 20) < 1e-6, data.name .. " hold turned by 20 deg")
					local up = { 0, 1, 0 }
					assert(angle(new, up) < angle(old, up), data.name .. " hold is more upright")
				end
			end
		end,
	},
	{
		name = "weapongrips edge twist: sword_1 forward edge (-Y) matches the frozen pre-twist s * Handle X",
		run = function(s)
			local checked = 0
			local failures = {}
			for _, name in ipairs(TWISTED_STEPS) do
				local data = s.poses.get("sword", tonumber(string.sub(name, -1)) :: number)
				local pitch = s.grips.get("sword").gripPitchDeg
				local baseline = EDGE_BASELINE[data.name]
				assert(EDGE_SIGN[data.name] ~= nil, data.name .. " has a sign")
				for k, keyframe in ipairs(data.keyframes) do
					if keyframe.neutral then
						continue
					end
					local expected = baseline[k]
					assert(expected, string.format("%s keyframe %d has an edge baseline", data.name, k))
					local edge = handleAxis(keyframe.poses, pitch, { 0, -1, 0 })
					local err = angle(edge, expected)
					if err > TOLERANCE_DEG then
						table.insert(
							failures,
							string.format("%s kf%d edge off by %.3f deg", data.name, k, err)
						)
					end
					local blade = handleAxis(keyframe.poses, pitch, { 0, 0, -1 })
					assert(
						math.abs(angle(expected, blade) - 90) < 0.05,
						"frozen edge is perpendicular to the blade"
					)
					checked += 1
				end
			end
			assert(#failures == 0, table.concat(failures, "; "))
			assert(checked == 4 * #TWISTED_STEPS, "4 twisted keys per step checked, got " .. checked)
		end,
	},
	{
		name = "weapongrips model: offline R15 FK reproduces the pre-change Studio edge angles within 5 deg",
		run = function(s)
			-- Measured BEFORE the change: edge (old Handle X) vs tip velocity at contact sword_1 8.2, sword_2 19.0,
			-- sword_3 76.8 deg; idle Handle +Y about (0.06, 0.33, 0.94). The twist maps old X to -s * new Y and keeps
			-- the tip path (slerp(A Q, B Q) = slerp(A, B) Q), so the current sword_1 keys measure the old
			-- edge on Handle Y; sword_2 (open) and sword_3 are untwisted (Handle X).
			local pitch = s.grips.get("sword").gripPitchDeg
			local measured = { 8.2, 19.0, 76.8 }
			for index = 1, 3 do
				local data = s.poses.get("sword", index)
				local velocity, handle = tipMotion(data.keyframes, data.markers.Hit, SWORD_TIP_Z, pitch, 0)
				local oldEdge = apply(handle.R, if index == 1 then { 0, 1, 0 } else { 1, 0, 0 })
				local got = lineAngle(oldEdge, velocity)
				assert(
					math.abs(got - measured[index]) <= 5,
					string.format("%s model %.1f vs measured %.1f", data.name, got, measured[index])
				)
			end
			local idle = frames(s.poses.get("sword", 1).keyframes, 0, pitch, 0).handle
			assert(angle(apply(idle.R, { 0, 1, 0 }), { 0.06, 0.33, 0.94 }) <= 5, "idle Handle +Y as measured")
			-- ground calibration: both measured penetrations give the same plane
			local sword3 = s.poses.get("sword", 3)
			local tip3 =
				point(frames(sword3.keyframes, sword3.markers.Hit, pitch, 0).handle, { 0, 0, SWORD_TIP_Z })
			assert(math.abs(tip3[2] - GROUND_Y + 0.5) <= 0.1, "sword_3 tip about 0.5 below the ground")
			local axe1 = s.poses.get("axe", 1)
			local old = table.clone(axe1.keyframes)
			local contact = table.clone(old[3])
			contact.poses = table.clone(contact.poses)
			contact.poses.RightHand = OLD_AXE_1_CONTACT_HAND
			old[3] = contact
			local oldTip =
				point(frames(old, axe1.markers.Hit, -70, OLD_AXE_GRIP_Z).handle, { 0, 0, OLD_AXE_TIP_Z })
			assert(math.abs(oldTip[2] - GROUND_Y + 1.35) <= 0.1, "old axe_1 head about 1.35 below the ground")
		end,
	},
	{
		name = "weapongrips model: the forward edge (-Y) leads the tip velocity at contact for sword_1 and sword_3",
		run = function(s)
			local pitch = s.grips.get("sword").gripPitchDeg
			for _, index in ipairs({ 1, 3 }) do -- sword_2 open (untwisted, edge about 72 deg off in the model)
				local data = s.poses.get("sword", index)
				local velocity, handle = tipMotion(data.keyframes, data.markers.Hit, SWORD_TIP_Z, pitch, 0)
				local edge = apply(handle.R, { 0, -1, 0 })
				local got = angle(edge, velocity)
				assert(
					got <= 25,
					string.format("%s forward edge %.1f deg from the tip velocity", data.name, got)
				)
			end
		end,
	},
	{
		name = "weapongrips model: prototype axe head stays >= 0.3 above ground at axe_1 contact/overshoot, handle clear",
		run = function(s)
			local server = s.read("src/server/EldoriaServer.server.luau")
			assert(
				string.find(server, "local AXE_HANDLE_SIZE = Vector3.new(0.35, 0.35, 2.8)", 1, true)
					and string.find(server, "local AXE_HEAD_SIZE = Vector3.new(0.45, 0.45, 1.0)", 1, true)
					and string.find(server, "local AXE_HEAD_Z = -1.9", 1, true),
				"model geometry matches the server prototype axe"
			)
			assert(
				string.find(server, "Vector3.new(0.12, 0.3, 3.4)", 1, true) ~= nil
					and string.find(server, 'part("Guard", Vector3.new(0.25, 1.6, 0.3)', 1, true) ~= nil,
				"prototype sword edge on Handle Y (blade 0.12 X x 0.3 Y, guard 1.6 on Y)"
			)
			local grip = s.grips.get("axe")
			local data = s.poses.get("axe", 1)
			local tipZ = -(AXE.handleLength / 2 + AXE.headLength)
			local function tipHeight(t: number): number
				local f = frames(data.keyframes, t, grip.gripPitchDeg, grip.gripPosZ)
				return point(f.handle, { 0, 0, tipZ })[2] - GROUND_Y
			end
			for _, k in ipairs({ 3, 4 }) do
				local h = tipHeight(data.keyframes[k].time)
				assert(h >= 0.3, string.format("axe_1 kf%d head %.2f above ground", k, h))
			end
			local from, to = data.keyframes[2].time, data.keyframes[4].time
			for i = 0, 40 do
				local t = from + (to - from) * i / 40
				assert(tipHeight(t) >= 0.3, string.format("axe_1 head %.2f at t=%.3f", tipHeight(t), t))
				local f = frames(data.keyframes, t, grip.gripPitchDeg, grip.gripPosZ)
				for j = 0, 10 do
					-- handle from 0.3 behind the grip point to the butt
					local z = grip.gripPosZ + 0.3 + (AXE.handleLength / 2 - grip.gripPosZ - 0.3) * j / 10
					local p = point(f.handle, { 0, 0, z })
					local clear = math.min(
						boxDistance(f.rightThigh, { 0.5, 0.61, 0.5 }, p),
						boxDistance(f.leftThigh, { 0.5, 0.61, 0.5 }, p),
						boxDistance(f.lower, { 1, 0.2, 0.5 }, p),
						boxDistance(f.upper, { 1, 0.8, 0.5 }, p)
					) - AXE.handleWidth / 2
					assert(clear > 0.1, string.format("axe handle %.2f from the body at t=%.3f", clear, t))
				end
			end
		end,
	},
}

return cases
