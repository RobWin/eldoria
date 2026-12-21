--!strict
-- Tests for src/shared/Eldoria/WeaponGrips.luau (prototype held-weapon grip data) and the pure forward-
-- kinematics check that the -70 deg grip plus the compensated MeleePoseData RightHand keys keep the blade
-- DIRECTION the keys were tuned for with the old -50 deg grip.
-- subject = { grips = WeaponGrips, poses = MeleePoseData }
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
		[3] = { 0.003900, 0.088885, -0.996034 },
		[4] = { 0.005743, 0.277005, -0.960851 },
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

local cases: { Case } = {
	{
		name = "weapongrips known types: sword and axe -70 deg, axe handle 1.0 forward",
		run = function(s)
			local sword = s.grips.get("sword")
			assert(sword.gripPitchDeg == -70, "sword pitch")
			assert(sword.gripPosX == 0 and sword.gripPosY == 0 and sword.gripPosZ == 0, "sword grip centred")
			local axe = s.grips.get("axe")
			assert(axe.gripPitchDeg == -70, "axe pitch")
			assert(axe.gripPosX == 0 and axe.gripPosY == 0 and axe.gripPosZ == 1.0, "axe handle offset")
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
}

return cases
