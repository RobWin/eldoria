--!strict
-- Pure wildlife animation clips, ported from tools/gen/creatures/wildlife_motion.py (deer and rabbit, only the clips
-- the game plays), wildlife_common.sample_quad (wolf and farm quadrupeds) and bird_motion.py (hen, rooster, goose).
-- No Instances and no clock. Angles are Motor6D.Transform degrees in Roblox axes, root motion is pitch/yaw/roll
-- degrees plus lift in studs. The preview composes a rotation as Rz * Ry * Rx (Blender "XYZ"), so does the client.
-- Parity with the Python module is tested (tests/shared/WildlifeCases.luau). Presentation only.

export type Pose = { [string]: { number } }
export type Root = { pitch: number, yaw: number, roll: number, lift: number }

local WildlifeClips = {}

local TWO_PI = 2 * math.pi
local JOINTS = {
	"Neck",
	"Tail1",
	"Tail2",
	"Shoulder_FL",
	"Shoulder_FR",
	"Hip_BL",
	"Hip_BR",
	"Knee_FL",
	"Knee_FR",
	"Knee_BL",
	"Knee_BR",
	"Jaw", -- wolf only, stays last
}
WildlifeClips.JOINTS = JOINTS
WildlifeClips.BIRD_JOINTS =
	{ "Neck", "Head", "Tail", "Wing_L", "Wing_R", "Hip_L", "Hip_R", "Ankle_L", "Ankle_R" }
local GROUPS: { [string]: { string } } = {
	Shoulder_F = { "Shoulder_FL", "Shoulder_FR" },
	Hip_B = { "Hip_BL", "Hip_BR" },
	Knee_F = { "Knee_FL", "Knee_FR" },
	Knee_B = { "Knee_BL", "Knee_BR" },
}
local ROOT_KEYS = { "pitch", "yaw", "roll", "lift" }
local WIDTH = #JOINTS * 3 + #ROOT_KEYS

local function osc(u: number, cycles: number, phase: number?): number
	return math.sin(TWO_PI * (cycles * u + (phase or 0)))
end

local function dense(joints: any, root: any): { number }
	local pose: { [string]: any } = {}
	-- groups first, then single joints override them
	for name, value in joints do
		if GROUPS[name] then
			for _, joint in GROUPS[name] do
				pose[joint] = value
			end
		end
	end
	for name, value in joints do
		if not GROUPS[name] then
			pose[name] = value
		end
	end
	local row = {}
	for _, joint in JOINTS do
		local value = pose[joint]
		if type(value) == "number" then
			table.insert(row, value)
			table.insert(row, 0)
			table.insert(row, 0)
		else
			for axis = 1, 3 do
				table.insert(row, if value then value[axis] else 0)
			end
		end
	end
	for _, key in ROOT_KEYS do
		table.insert(row, root[key] or 0)
	end
	return row
end

-- Cyclic monotone cubic Hermite over keys { u, joints, root }.
local function curve(keys: { any }): (number) -> { number }
	local n = #keys
	local us: { number }, rows: { { number } } = {}, {}
	for i, key in keys do
		us[i] = key[1]
		rows[i] = dense(key[2], key[3])
	end
	local tangents: { { number } } = {}
	for i = 1, n do
		local i0, i1 = (i - 2) % n + 1, i % n + 1
		local du0 = us[i] - us[i0] + (if i0 >= i then 1 else 0)
		local du1 = us[i1] - us[i] + (if i1 <= i then 1 else 0)
		tangents[i] = {}
		for c = 1, WIDTH do
			local d0 = if i0 ~= i then (rows[i][c] - rows[i0][c]) / du0 else 0
			local d1 = if i1 ~= i then (rows[i1][c] - rows[i][c]) / du1 else 0
			local m = 0
			if d0 * d1 > 0 then
				local mean = (d0 + d1) / 2
				m = math.sign(mean) * math.min(math.abs(mean), 3 * math.min(math.abs(d0), math.abs(d1)))
			end
			tangents[i][c] = m
		end
	end
	return function(u: number): { number }
		u %= 1
		local i = 1
		for k = 1, n do
			if us[k] <= u then
				i = k
			end
		end
		local j = i % n + 1
		local u0, u1 = us[i], us[j] + (if j <= i then 1 else 0)
		local h = u1 - u0
		local s = (u - u0) / h
		local s2, s3 = s * s, s * s * s
		local out = {}
		for c = 1, WIDTH do
			out[c] = (2 * s3 - 3 * s2 + 1) * rows[i][c]
				+ (s3 - 2 * s2 + s) * h * tangents[i][c]
				+ (-2 * s3 + 3 * s2) * rows[j][c]
				+ (s3 - s2) * h * tangents[j][c]
		end
		return out
	end
end

local function add(pose: Pose, joint: string, dx: number, dy: number?, dz: number?)
	local v = pose[joint]
	v[1] += dx
	v[2] += dy or 0
	v[3] += dz or 0
end

local function breathing(shoulderDeg: number, lift: number, cycles: number)
	return function(u: number, pose: Pose, root: Root)
		local b = osc(u, cycles)
		add(pose, "Shoulder_FL", shoulderDeg * b)
		add(pose, "Shoulder_FR", shoulderDeg * b)
		root.lift += lift * b
	end
end

local function tailFlick(amp1: number, amp2: number, cycles: number)
	return function(u: number, pose: Pose, _root: Root)
		add(pose, "Tail1", 0, amp1 * osc(u, cycles))
		add(pose, "Tail2", 0, amp2 * osc(u, cycles, -0.12))
	end
end

-- Smooth 0..1 envelope: rises over `ramp` from a, falls over `ramp` to b.
local function window(u: number, a: number, b: number, rampWidth: number?): number
	local ramp = rampWidth or 0.04
	local function s(x: number): number
		x = math.clamp(x, 0, 1)
		return x * x * (3 - 2 * x)
	end
	return s((u - a) / ramp) * s((b - u) / ramp)
end

type Sampler = (number) -> (Pose, Root)
export type Clip = { duration: number, travel: number, sample: Sampler }

-- keys: { seconds, joints, root }, the first at 0; the loop closes from the last key back to the first.
local function keyed(duration: number, keys: { any }, layers: { any }?): Sampler
	local scaled = {}
	for i, key in keys do
		scaled[i] = { key[1] / duration, key[2], key[3] }
	end
	local at = curve(scaled)
	return function(t: number): (Pose, Root)
		local u = (t / duration) % 1
		local v = at(u)
		local pose: Pose = {}
		for i, joint in JOINTS do
			pose[joint] = { v[3 * i - 2], v[3 * i - 1], v[3 * i] }
		end
		local n = #JOINTS * 3
		local root: Root = { pitch = v[n + 1], yaw = v[n + 2], roll = v[n + 3], lift = v[n + 4] }
		for _, layer in layers or {} do
			layer(u, pose, root)
		end
		return pose, root
	end
end

local function clip(duration: number, sample: Sampler, travel: number?): Clip
	return { duration = duration, travel = travel or 0, sample = sample }
end

-- Keys written as loop fractions -> seconds.
local function fractions(keys: { any }, duration: number): { any }
	local out = {}
	for i, key in keys do
		out[i] = { key[1] * duration, key[2], key[3] }
	end
	return out
end

local function with(base: any, extra: any): any
	local out = table.clone(base)
	for key, value in extra do
		out[key] = value
	end
	return out
end

-- Lie down and get up (ported from wildlife_motion.lie_clip): the front kneels first, then the hind legs follow; rising
-- goes hind legs first. While one end is still standing the body is tipped nose down by a solved root pitch per stage, so
-- the front legs (or knees) and the hind hooves both stay on the ground (tools/gen/creatures/solve_lie_pitch.py; the
-- export fails if an end hangs in the air in any sample). One lying spell per clip.
local LIE_DOWN = {
	{ "m0", 0.025 },
	{ "k1", 0.05 },
	{ "m1", 0.075 },
	{ "k2", 0.10 },
	{ "m2", 0.135 },
	{ "front", 0.17 },
	{ "m3", 0.20 },
	{ "half", 0.23 },
	{ "m4", 0.26 },
}
local LIE_UP = {
	{ "m5", 0.815 },
	{ "rise", 0.84 },
	{ "m6", 0.86 },
	{ "front", 0.88 },
	{ "m2", 0.90 },
	{ "k2", 0.92 },
	{ "m1", 0.94 },
	{ "k1", 0.96 },
	{ "m0", 0.98 },
}
local LIE_TAILED = { half = true, down = true, rise = true, m4 = true, m5 = true, m6 = true }
local LIE_NECK = { k1 = { -6, 0, 0 }, k2 = { -4, 0, 0 }, front = { -2, 0, 0 }, rise = { 8, 0, 0 } }

local function lieStages(foldF: { number }, foldB: { number }, kneel: { number }?): { [string]: any }
	local k: { number } = kneel or { -60, -130 } -- Knee_F while the front end kneels (stages k1, k2)
	local front = { Shoulder_F = foldF[1], Knee_F = foldF[2] }
	local st: { [string]: any } = {
		stand = {},
		k1 = { Shoulder_F = 0.25 * foldF[1], Knee_F = k[1] },
		k2 = { Shoulder_F = 0.4 * foldF[1], Knee_F = k[2] },
		front = front,
		half = with(front, { Hip_B = 0.5 * foldB[1], Knee_B = 0.5 * foldB[2] }),
		down = with(front, { Hip_B = foldB[1], Knee_B = foldB[2] }),
		rise = with(front, { Hip_B = 0.4 * foldB[1], Knee_B = 0.47 * foldB[2] }),
	}
	local function mean(x: string, y: string): any
		local out: any = {}
		for _, name in { x, y } do
			for joint in st[name] do
				out[joint] = ((st[x] :: any)[joint] or 0) / 2 + ((st[y] :: any)[joint] or 0) / 2
			end
		end
		return out
	end
	st.m0, st.m1, st.m2, st.m3 =
		mean("stand", "k1"), mean("k1", "k2"), mean("k2", "front"), mean("front", "half")
	st.m4, st.m5, st.m6 = mean("half", "down"), mean("down", "rise"), mean("rise", "front")
	return st
end

local function lieClip(
	dur: number,
	foldF: { number },
	foldB: { number },
	necks: { any },
	pitches: { [string]: number },
	tail: { number },
	tailPose: any,
	kneel: { number }?
): Clip
	local st = lieStages(foldF, foldB, kneel)
	local function d(stage: string, neck: any?): any
		local joints = with(st[stage], if neck then { Neck = neck } else {})
		if LIE_TAILED[stage] then
			joints = with(joints, tailPose)
		end
		return joints
	end
	local rows: { any } = { { 0.0, {}, {} } }
	for _, entry in LIE_DOWN do
		table.insert(rows, { entry[2], d(entry[1], LIE_NECK[entry[1]]), { pitch = pitches[entry[1]] } })
	end
	table.insert(rows, { 0.29, d("down", necks[1]), {} })
	table.insert(rows, { 0.40, d("down", necks[2]), {} })
	table.insert(rows, { 0.56, d("down", necks[3]), { roll = 1 } })
	table.insert(rows, { 0.72, d("down", necks[3]), { roll = 1 } })
	table.insert(rows, { 0.76, d("down", necks[1]), {} })
	for _, entry in LIE_UP do
		table.insert(rows, { entry[2], d(entry[1], LIE_NECK[entry[1]]), { pitch = pitches[entry[1]] } })
	end
	return clip(
		dur,
		keyed(dur, fractions(rows, dur), { breathing(0.8, 0.015, 5), tailFlick(tail[1], tail[2], tail[3]) })
	)
end

local function deerIdle(): Clip
	local k = {
		{ 0.0, {}, {} },
		{ 0.9, { Neck = { 3, 32, 4 } }, { yaw = 3 } },
		{ 2.1, { Neck = { 5, 35, 5 } }, { yaw = 4 } },
		{ 3.0, { Neck = { 0, 0, 0 } }, {} },
		{ 3.6, { Neck = { -24, -8, 0 }, Shoulder_F = 4 }, { pitch = -2 } },
		{ 3.9, { Neck = { -28, -8, 0 }, Shoulder_F = 4 }, { pitch = -2 } },
		{ 4.2, { Neck = { -22, -8, 0 }, Shoulder_F = 4 }, { pitch = -2 } },
		{ 4.5, { Neck = { -28, -8, 0 }, Shoulder_F = 4 }, { pitch = -2 } },
		{ 4.8, { Neck = { -22, -8, 0 }, Shoulder_F = 4 }, { pitch = -2 } },
		{ 5.4, { Neck = { 8, -32, -4 } }, { yaw = -3 } },
		{ 6.6, { Neck = { 4, -35, -5 } }, { yaw = -4 } },
		{ 7.4, { Neck = { 0, -6, 0 } }, {} },
	}
	return clip(8, keyed(8, k, { breathing(1.2, 0.02, 3), tailFlick(14, 10, 4) }))
end

local function deerAlert(): Clip
	local low = { Neck = { -34, 0, 0 }, Shoulder_F = 8 }
	local up = { Neck = { 14, 0, 0 }, Shoulder_F = -2, Tail1 = { -26, 0, 0 } }
	local k = {
		{ 0.0, low, { pitch = -3 } },
		{ 0.5, low, { pitch = -3 } },
		{ 0.66, up, { pitch = 3, lift = 0.05 } },
		{ 1.7, up, { pitch = 3 } },
		{ 2.3, with(up, { Neck = { 12, 30, 3 } }), { pitch = 3, yaw = 3 } },
		{ 3.5, with(up, { Neck = { 12, -30, -3 } }), { pitch = 3, yaw = -3 } },
		{ 4.1, with(up, { Neck = { 12, 0, 0 } }), { pitch = 3 } },
	}
	local function tremble(u: number, pose: Pose, _root: Root)
		local w = window(u, 0.14, 0.34)
		add(pose, "Shoulder_FL", 1.5 * w * osc(u, 40))
		add(pose, "Shoulder_FR", -1.5 * w * osc(u, 40))
	end
	return clip(5, keyed(5, k, { tremble, tailFlick(5, 4, 5) }))
end

local function deerGraze(): Clip
	local dn = { Neck = { -70, 0, 0 }, Shoulder_FL = 14, Shoulder_FR = -3, Knee_FL = -10, Hip_B = 6 }
	local function down(neck: { number }): any
		return with(dn, { Neck = neck })
	end
	local k = {
		{ 0.0, {}, {} },
		{ 1.1, dn, { pitch = -8 } },
		{ 1.6, down({ -60, 4, 0 }), { pitch = -6 } },
		{ 1.85, down({ -72, 0, 0 }), { pitch = -8 } },
		{ 2.7, down({ -67, 8, 0 }), { pitch = -8 } },
		{ 3.5, down({ -70, -8, 0 }), { pitch = -8 } },
		{ 3.85, down({ -57, -2, 0 }), { pitch = -5 } },
		{ 4.15, down({ -73, 0, 0 }), { pitch = -8 } },
		{ 5.0, { Neck = { -20, 14, 0 }, Shoulder_F = 4 }, { pitch = -2 } },
		{ 5.7, { Neck = { 8, 28, 3 } }, { yaw = 2 } },
		{ 6.4, { Neck = { 6, -28, -3 } }, { yaw = -2 } },
		{ 7.1, { Neck = { -22, -6, 0 }, Shoulder_F = 4 }, { pitch = -2 } },
		{ 7.9, down({ -66, 0, 0 }), { pitch = -7 } },
		{ 8.4, down({ -40, 0, 0 }), { pitch = -4 } },
	}
	local function chew(u: number, pose: Pose, _root: Root)
		local w = window(u, 0.12, 0.44) + window(u, 0.86, 0.94)
		add(pose, "Neck", 1.8 * w * osc(u, 36), 0.8 * w * osc(u, 18, 0.25))
	end
	return clip(9, keyed(9, k, { chew, breathing(1.0, 0.015, 3), tailFlick(10, 8, 5) }))
end

-- Lateral-sequence walk LH LF RH RF, 4 studs per cycle.
local function deerWalk(): Clip
	local cycles, duration = 3, 3.3
	local offsets = { BL = 0.0, FL = 0.25, BR = 0.5, FR = 0.75 }
	local amp = { B = 25, F = 27 }
	local fold = { B = 48, F = 58 }
	local function leg(ph: number, a: number, kmax: number): (number, number)
		if ph < 0.75 then
			return a * (1 - 2 * ph / 0.75), -2 * math.sin(math.pi * ph / 0.75)
		end
		local s = (ph - 0.75) / 0.25
		local e = 0.5 - 0.5 * math.cos(math.pi * s)
		return -a + 2 * a * e, -kmax * math.sin(math.pi * (1 - (1 - s) ^ 1.5))
	end
	local function sample(t: number): (Pose, Root)
		local c = ((t / duration) % 1 * cycles) % 1
		local pose: Pose = {}
		for _, joint in JOINTS do
			pose[joint] = { 0, 0, 0 }
		end
		for _, side in { "L", "R" } do
			for _, spec in { { "F", "Shoulder", "Knee" }, { "B", "Hip", "Knee" } } do
				local stem = spec[1] .. side
				local ph = (c - (offsets :: any)[stem]) % 1
				local hip, knee = leg(ph, (amp :: any)[spec[1]], (fold :: any)[spec[1]])
				pose[`{spec[2]}_{stem}`] = { hip, 0, 0 }
				pose[`{spec[3]}_{stem}`] = { math.min(knee, 0), 0, 0 }
			end
		end
		local p = TWO_PI * c
		pose.Neck = { 3 * math.sin(2 * p + 0.5), 4 * math.sin(p + 0.2), 0 }
		pose.Tail1 = { -6, 7 * math.sin(p), 0 }
		pose.Tail2 = { 0, 6 * math.sin(p - 0.9), 0 }
		return pose,
			{
				pitch = 0.8 * math.sin(2 * p + 0.3),
				yaw = 1.2 * math.sin(p),
				roll = 1.3 * math.sin(p + 0.8),
				lift = 0.035 * math.sin(2 * p + 1),
			}
	end
	return clip(duration, sample, 4 * cycles)
end

local function deerFlee(): Clip
	local per = 0.8
	local ext =
		{ Shoulder_F = 52, Knee_F = -8, Hip_B = -58, Knee_B = -6, Neck = { 14, 0, 0 }, Tail1 = { -30, 0, 0 } }
	local gat = {
		Shoulder_F = -22,
		Knee_F = -68,
		Hip_B = 42,
		Knee_B = -58,
		Neck = { 4, 0, 0 },
		Tail1 = { -34, 0, 0 },
	}
	local land = {
		Shoulder_F = 30,
		Knee_F = -14,
		Hip_B = 18,
		Knee_B = -34,
		Neck = { -4, 0, 0 },
		Tail1 = { -26, 0, 0 },
	}
	local push = {
		Shoulder_F = 8,
		Knee_F = -40,
		Hip_B = -48,
		Knee_B = -10,
		Neck = { 10, 0, 0 },
		Tail1 = { -30, 0, 0 },
	}
	local k = fractions({
		{ 0.0, push, { pitch = 8, lift = 0 } },
		{ 0.12, ext, { pitch = 14, lift = 0.75 } },
		{ 0.3, ext, { pitch = 6, lift = 1.6 } },
		{ 0.5, gat, { pitch = -4, lift = 1.7 } },
		{ 0.68, land, { pitch = -12, lift = 0.5 } },
		{ 0.84, with(land, { Hip_B = 30, Knee_B = -30 }), { pitch = -6, lift = 0 } },
	}, per)
	local one = keyed(per, k)
	return clip(per * 3, function(t: number): (Pose, Root)
		return one(t % per)
	end, 36)
end

local function deerDrink(): Clip
	local dn = { Neck = { -74, 0, 0 }, Shoulder_F = 26, Knee_F = -6, Hip_B = 8 }
	local k = {
		{ 0.0, {}, {} },
		{ 1.4, dn, { pitch = -9 } },
		{ 2.4, with(dn, { Neck = { -70, 0, 0 } }), { pitch = -8 } },
		{ 3.2, dn, { pitch = -9 } },
		{ 4.0, with(dn, { Neck = { -68, 0, 0 } }), { pitch = -8 } },
		{ 4.9, with(dn, { Neck = { -28, 16, 0 }, Shoulder_F = 12, Hip_B = 4 }), { pitch = -3 } },
		{ 5.6, with(dn, { Neck = { -74, 0, 0 } }), { pitch = -9 } },
		{ 6.3, { Neck = { -30, 0, 0 }, Shoulder_F = 10 }, { pitch = -3 } },
	}
	local function lap(u: number, pose: Pose, _root: Root)
		local w = window(u, 0.2, 0.7)
		add(pose, "Neck", 2.0 * w * osc(u, 28))
	end
	return clip(7, keyed(7, k, { lap, breathing(1.0, 0.015, 2), tailFlick(8, 6, 3) }))
end

local function deerLookback(): Clip
	local k = {
		{ 0.0, {}, {} },
		{ 0.9, { Neck = { 4, 30, 4 }, Tail1 = { -6, 0, 0 } }, { yaw = 12 } },
		{ 1.8, { Neck = { 6, 52, 7 }, Tail1 = { -10, 0, 0 } }, { yaw = 20, roll = -1.5 } },
		{ 3.6, { Neck = { 3, 56, 8 }, Tail1 = { -12, 0, 0 } }, { yaw = 21, roll = -1.5 } },
		{ 4.5, { Neck = { 2, 26, 3 } }, { yaw = 9 } },
		{ 5.2, { Neck = { 0, -4, 0 } }, { yaw = -1 } },
	}
	return clip(6, keyed(6, k, { breathing(1.0, 0.015, 2), tailFlick(8, 6, 4) }))
end

local function deerShake(): Clip
	local dur = 3
	return clip(dur, function(t: number): (Pose, Root)
		local u = (t / dur) % 1
		local w = window(u, 0.12, 0.9, 0.12)
		local pose: Pose = {}
		for _, joint in JOINTS do
			pose[joint] = { 0, 0, 0 }
		end
		pose.Neck = { -6 * w, 24 * w * osc(u, 14), 4 * w * osc(u, 14, 0.25) }
		pose.Tail1 = { -12 * w, 25 * w * osc(u, 14, 0.5), 0 }
		pose.Tail2 = { 0, 18 * w * osc(u, 14, 0.4), 0 }
		pose.Shoulder_FL = { 3 * w * osc(u, 14, 0.5), 0, 0 }
		pose.Shoulder_FR = { -3 * w * osc(u, 14, 0.5), 0, 0 }
		return pose, { pitch = 0, yaw = 5.5 * w * osc(u, 14, 0.5), roll = 4 * w * osc(u, 14, 0.25), lift = 0 }
	end)
end

local LIE_PITCH = {
	Deer = {
		m0 = 1.1,
		k1 = -1.9,
		m1 = -14.8,
		k2 = -15.2,
		m2 = -18.5,
		front = -22.4,
		m3 = -28.1,
		half = -32.6,
		m4 = -31.4,
		m5 = -32.5,
		rise = -31.3,
		m6 = -26.9,
	},
	RoeDeer = {
		m0 = 0.2,
		k1 = -3.6,
		m1 = -18.6,
		k2 = -19.7,
		m2 = -21.9,
		front = -25.6,
		m3 = -31.5,
		half = -36.2,
		m4 = -36.9,
		m5 = -37.1,
		rise = -34.9,
		m6 = -30.4,
	},
	Wolf = {
		m0 = 0.5,
		k1 = 0.1,
		m1 = -0.3,
		k2 = -1.1,
		m2 = -8.9,
		front = -17.4,
		m3 = -17.0,
		half = -17.1,
		m4 = -12.3,
		m5 = -13.8,
		rise = -17.4,
		m6 = -17.1,
	},
	Pig = {
		m0 = -0.7,
		k1 = -3.5,
		m1 = -10.1,
		k2 = -10.3,
		m2 = -12.0,
		front = -14.3,
		m3 = -15.9,
		half = -15.8,
		m4 = -12.5,
		m5 = -13.5,
		rise = -16.0,
		m6 = -15.7,
	},
	Sheep = {
		m0 = -0.9,
		k1 = -4.2,
		m1 = -11.6,
		k2 = -11.9,
		m2 = -13.6,
		front = -16.3,
		m3 = -18.1,
		half = -17.4,
		m4 = -13.3,
		m5 = -14.6,
		rise = -17.8,
		m6 = -17.8,
	},
	Goat = {
		m0 = 0.4,
		k1 = -3.6,
		m1 = -16.6,
		k2 = -17.8,
		m2 = -21.0,
		front = -25.9,
		m3 = -29.2,
		half = -29.7,
		m4 = -23.0,
		m5 = -25.5,
		rise = -29.6,
		m6 = -28.8,
	},
	Cow = {
		m0 = -0.2,
		k1 = -3.5,
		m1 = -11.6,
		k2 = -11.5,
		m2 = -12.7,
		front = -14.6,
		m3 = -15.3,
		half = -14.3,
		m4 = -10.7,
		m5 = -11.6,
		rise = -14.4,
		m6 = -15.1,
	},
}

local function deerLie(foldF: { number }, foldB: { number }, pitches: { [string]: number }): Clip
	return lieClip(14, foldF, foldB, { { 8, 0, 0 }, { 4, 38, 3 }, { -12, 46, 6 } }, pitches, { 6, 5, 3 }, {})
end

local function rabbitIdle(): Clip
	local k = {
		{ 0.0, {}, {} },
		{ 0.7, { Neck = { 6, 30, 3 } }, { yaw = 3 } },
		{ 1.6, { Neck = { 5, 36, 4 } }, { yaw = 4 } },
		{ 2.4, { Neck = { 12, 4, 0 } }, {} },
		{ 3.1, { Neck = { -10, 0, 0 }, Shoulder_F = 4 }, { pitch = -2 } },
		{ 3.6, { Neck = { 6, -10, 0 } }, {} },
		{ 4.2, { Neck = { 4, -30, -3 } }, { yaw = -3 } },
		{ 5.1, { Neck = { 5, -34, -4 } }, { yaw = -4 } },
		{ 5.7, { Neck = { 0, -8, 0 } }, {} },
	}
	local function twitch(u: number, pose: Pose, _root: Root)
		add(pose, "Neck", 2.2 * osc(u, 30), 0.8 * osc(u, 30, 0.2))
	end
	return clip(6, keyed(6, k, { twitch, breathing(1.4, 0.012, 6), tailFlick(8, 6, 3) }))
end

local function rabbitNibble(): Clip
	local dip = { Neck = { -30, 0, 0 }, Shoulder_F = 8 }
	local k = {
		{ 0.0, { Neck = { 4, 0, 0 } }, {} },
		{ 0.5, dip, { pitch = -5 } },
		{ 2.0, dip, { pitch = -5 } },
		{ 2.5, { Neck = { 10, 20, 0 } }, {} },
		{ 3.1, { Neck = { 8, -20, 0 } }, {} },
		{ 3.7, dip, { pitch = -5 } },
		{ 5.2, dip, { pitch = -5 } },
		{ 5.7, { Neck = { 4, 0, 0 } }, {} },
	}
	local function bites(u: number, pose: Pose, root: Root)
		local w = window(u, 0.1, 0.33) + window(u, 0.62, 0.87)
		local s = math.max(0, osc(u, 24))
		add(pose, "Neck", -9 * w * s)
		add(pose, "Shoulder_FL", 3 * w * s)
		add(pose, "Shoulder_FR", 3 * w * s)
		root.pitch -= 2.5 * w * s
	end
	return clip(6, keyed(6, k, { bites, breathing(1.0, 0.01, 6), tailFlick(6, 5, 3) }))
end

local function rabbitStartle(): Clip
	local low = { Neck = { -24, 0, 0 }, Shoulder_F = 6 }
	local frozen = { Neck = { 12, 0, 0 }, Shoulder_F = 8, Knee_F = -14, Hip_B = 16, Knee_B = -18 }
	local k = {
		{ 0.0, low, { pitch = -4 } },
		{ 0.8, low, { pitch = -4 } },
		{
			0.92,
			{ Neck = { 18, 0, 0 }, Shoulder_F = -10, Hip_B = -14, Knee_B = -4 },
			{ pitch = 8, lift = 0.3 },
		},
		{ 1.1, frozen, { pitch = 2, lift = 0 } },
		{ 3.2, frozen, { pitch = 2 } },
		{ 3.8, { Neck = { 4, 14, 0 }, Shoulder_F = 6 }, { pitch = -1 } },
		{ 4.4, { Neck = { -14, 0, 0 }, Shoulder_F = 6 }, { pitch = -3 } },
	}
	local function tremble(u: number, pose: Pose, _root: Root)
		local w = window(u, 0.24, 0.62)
		add(pose, "Shoulder_FL", 1.2 * w * osc(u, 60))
		add(pose, "Shoulder_FR", -1.2 * w * osc(u, 60))
		add(pose, "Neck", 0.8 * w * osc(u, 55))
	end
	return clip(5, keyed(5, k, { tremble }))
end

-- The preview also warps the travelled distance inside a bound; the game moves at a constant speed.
local function rabbitHop(): Clip
	local per = 1.0
	local air = {
		Neck = { 4, 0, 0 },
		Shoulder_F = 48,
		Knee_F = -8,
		Hip_B = -72,
		Knee_B = -4,
		Tail1 = { -10, 0, 0 },
	}
	local k = fractions({
		{ 0.00, air, { pitch = 4, lift = 1.05 } },
		{ 0.20, with(air, { Shoulder_F = 52, Hip_B = -66 }), { pitch = -8, lift = 0.55 } },
		{
			0.30,
			with(air, { Shoulder_FL = 36, Shoulder_FR = 50, Hip_B = -44, Knee_B = -5 }),
			{ pitch = -14, lift = 0 },
		},
		{
			0.40,
			{
				Neck = { -10, 0, 0 },
				Shoulder_F = 10,
				Knee_F = -30,
				Hip_B = 6,
				Knee_B = -52,
				Tail1 = { -25, 0, 0 },
			},
			{ pitch = -6, lift = 0 },
		},
		{
			0.50,
			{
				Neck = { -6, 0, 0 },
				Shoulder_F = -10,
				Knee_F = -45,
				Hip_B = 18,
				Knee_B = -52,
				Tail1 = { -25, 0, 0 },
			},
			{ pitch = 4, lift = 0 },
		},
		{
			0.62,
			{
				Neck = { 6, 0, 0 },
				Shoulder_F = 15,
				Knee_F = -25,
				Hip_B = -40,
				Knee_B = -8,
				Tail1 = { -15, 0, 0 },
			},
			{ pitch = 20, lift = 0.12 },
		},
		{
			0.73,
			{
				Neck = { 6, 0, 0 },
				Shoulder_F = 30,
				Knee_F = -12,
				Hip_B = -68,
				Knee_B = -2,
				Tail1 = { -12, 0, 0 },
			},
			{ pitch = 16, lift = 0.55 },
		},
		{ 0.87, with(air, { Shoulder_F = 42 }), { pitch = 8, lift = 0.95 } },
	}, per)
	local one = keyed(per, k)
	return clip(2 * per, function(t: number): (Pose, Root)
		return one(t % per)
	end, 8)
end

-- Zigzag dash: six quick hops with alternating heading.
local function rabbitDash(): Clip
	local per, hops = 0.5, 6
	local k = fractions({
		{ 0.0, { Hip_B = 10, Knee_B = -12, Shoulder_F = -4, Neck = { -4, 0, 0 } }, { pitch = -3 } },
		{
			0.2,
			{ Neck = { 10, 0, 0 }, Shoulder_F = 30, Hip_B = -62, Knee_B = -2 },
			{ pitch = 12, lift = 0.5 },
		},
		{
			0.42,
			{ Neck = { 6, 0, 0 }, Shoulder_F = 50, Knee_F = -10, Hip_B = -72, Knee_B = -6 },
			{ pitch = 6, lift = 0.85 },
		},
		{ 0.66, { Shoulder_F = 34, Knee_F = -14, Hip_B = -30, Knee_B = -20 }, { pitch = -8, lift = 0.2 } },
		{ 0.86, { Shoulder_F = 6, Knee_F = -20, Hip_B = 22, Knee_B = -28 }, { pitch = -6, lift = 0 } },
	}, per)
	local one = keyed(per, k)
	return clip(per * hops, function(t: number): (Pose, Root)
		t %= per * hops
		local tt = t % per
		if per - tt < 1e-9 then
			tt = 0
		end
		local n = math.floor((t - tt) / per + 0.5) % hops
		local pose, root = one(tt)
		local u = tt / per
		local a = if (n - 1) % 2 ~= 0 then -18 else 18
		local b = if n % 2 ~= 0 then -18 else 18
		local s = 0.5 - 0.5 * math.cos(math.pi * math.min(u * 1.6, 1))
		root.yaw = a + (b - a) * s
		root.roll = -0.25 * root.yaw
		add(pose, "Neck", 0, root.yaw * 0.4)
		return pose, root
	end, 12)
end

local SIT_A = { Shoulder_F = -12, Knee_F = -40, Hip_B = -18, Knee_B = -6 }
local SIT_B = { Shoulder_F = -20, Knee_F = -70, Hip_B = -34, Knee_B = -12 }

local function rabbitSit(): Clip
	local base = with(SIT_B, { Neck = { -30, 0, 0 } })
	local k = {
		{ 0.0, {}, {} },
		{ 1.2, with(SIT_A, { Neck = { -14, 0, 0 } }), { pitch = 22 } },
		{ 2.0, base, { pitch = 46 } },
		{ 3.0, with(base, { Neck = { -30, 42, 3 } }), { pitch = 46, yaw = 4 } },
		{ 4.2, with(base, { Neck = { -30, -42, -3 } }), { pitch = 46, yaw = -4 } },
		{ 5.0, with(base, { Neck = { -24, 0, 0 } }), { pitch = 46 } },
		{ 5.8, with(SIT_A, { Neck = { -14, 0, 0 } }), { pitch = 22 } },
	}
	local function twitch(u: number, pose: Pose, _root: Root)
		local w = window(u, 0.28, 0.72)
		add(pose, "Neck", 1.8 * w * osc(u, 35))
	end
	return clip(7, keyed(7, k, { twitch, breathing(1.2, 0.01, 6) }))
end

local function rabbitGroom(): Clip
	local base = { Shoulder_F = 8, Knee_F = -110, Hip_B = -34, Knee_B = -12, Neck = { -44, 0, 0 } }
	local mid = { Shoulder_F = 0, Knee_F = -50, Hip_B = -18, Knee_B = -6, Neck = { -24, 0, 0 } }
	local k = {
		{ 0.0, {}, {} },
		{ 1.2, mid, { pitch = 20 } },
		{ 2.0, base, { pitch = 34 } },
		{ 5.2, base, { pitch = 34 } },
		{ 6.0, mid, { pitch = 20 } },
	}
	local function stroke(u: number, pose: Pose, _root: Root)
		local w = window(u, 0.26, 0.72)
		local s2 = osc(u, 12, 0.5)
		add(pose, "Shoulder_FL", 14 * w * osc(u, 12))
		add(pose, "Shoulder_FR", 14 * w * s2)
		add(pose, "Neck", 0, 5 * w * osc(u, 12, 0.25), 3 * w * osc(u, 12, 0.25))
	end
	return clip(7, keyed(7, k, { stroke, breathing(1.0, 0.01, 6) }))
end

local function rabbitLoaf(): Clip
	local loaf = { Shoulder_F = 40, Knee_F = -75, Hip_B = 20, Knee_B = -10, Neck = { -8, 0, 0 } }
	local half = { Shoulder_F = 14, Knee_F = -30, Hip_B = 12, Knee_B = -4, Neck = { -4, 0, 0 } }
	local k = {
		{ 0.0, {}, {} },
		{ 1.2, half, { pitch = -2 } },
		{ 2.4, loaf, { pitch = -3 } },
		{ 4.6, with(loaf, { Neck = { -12, 14, 0 } }), { pitch = -3 } },
		{ 6.2, loaf, { pitch = -3 } },
		{ 7.0, half, { pitch = -2 } },
	}
	return clip(9, keyed(9, k, { breathing(1.2, 0.012, 8), tailFlick(4, 3, 2) }))
end

-- CreaturePose.SampleQuad without the attack, as in wildlife_common.sample_quad.
local function sampleQuad(p: number, moving: boolean, t: number): (Pose, Root)
	local mb = if moving then 1 else 0
	local idle = 1 - mb
	local breathe = math.sin(t * 2)
	local shoulder, hip = 28 * math.sin(p) * mb, 30 * math.sin(p) * mb
	local kneeA, kneeB = -38 * math.max(0, math.cos(p)) * mb, -38 * math.max(0, -math.cos(p)) * mb
	local pose: Pose = {
		Neck = { 5 * math.sin(2 * p + 0.6) * mb + math.sin(t * 1.3 + 1) * idle, 0, 0 },
		Tail1 = { 0, 14 * (math.sin(p) * mb + math.sin(t * 1.6) * idle), 0 },
		Tail2 = { 0, 10 * (math.sin(p - 0.9) * mb + math.sin(t * 1.6 - 0.9) * idle), 0 },
		Shoulder_FL = { shoulder + 1.2 * breathe * idle, 0, 0 },
		Shoulder_FR = { -shoulder + 1.2 * breathe * idle, 0, 0 },
		Hip_BL = { -hip, 0, 0 },
		Hip_BR = { hip, 0, 0 },
		Knee_FL = { kneeA, 0, 0 },
		Knee_FR = { kneeB, 0, 0 },
		Knee_BL = { kneeB, 0, 0 },
		Knee_BR = { kneeA, 0, 0 },
		Jaw = { 0, 0, 0 },
	}
	return pose, { pitch = 0, yaw = 0, roll = 0, lift = 0.05 * math.sin(2 * p) * mb + 0.02 * breathe * idle }
end

-- The six farm and hub quadrupeds (wolf, pig, sheep, goat, cow, horse): ported from tools/gen/creatures/quad_motion.py,
-- which also documents the real behaviour each motion is modelled on (general knowledge, no footage analysed). Their
-- "idle" and "walk" stay the SampleQuad ones below; "stroll" is the new walk (feet planted, no sliding).
local STROLL = {
	Wolf = {
		leg = 2.62,
		amp = 24,
		fold = { 52, 56 },
		per = 1.0,
		cycles = 3,
		head = -8,
		tail = 8,
		roll = 1.6,
		yaw = 3,
		nod = 2,
	},
	Pig = {
		leg = 1.75,
		amp = 21,
		fold = { 48, 52 },
		per = 0.8,
		cycles = 4,
		head = -14,
		tail = -6,
		roll = 2.2,
		yaw = 4,
		nod = 5,
	},
	Sheep = {
		leg = 1.6,
		amp = 22,
		fold = { 50, 54 },
		per = 0.9,
		cycles = 3,
		head = -6,
		tail = 0,
		roll = 1.2,
		yaw = 3,
		nod = 3,
	},
	Goat = {
		leg = 1.8,
		amp = 25,
		fold = { 52, 56 },
		per = 0.8,
		cycles = 4,
		head = 4,
		tail = -12,
		roll = 1.6,
		yaw = 4,
		nod = 3,
	},
	Cow = {
		leg = 2.6,
		amp = 20,
		fold = { 46, 50 },
		per = 1.4,
		cycles = 2,
		head = -10,
		tail = -4,
		roll = 1.0,
		yaw = 7,
		nod = 3,
	},
	Horse = {
		leg = 3.9,
		amp = 26,
		fold = { 56, 60 },
		per = 1.3,
		cycles = 2,
		head = -4,
		tail = -6,
		roll = 1.0,
		yaw = 3,
		nod = 7,
	},
}

local function quadStroll(species: string): Clip
	local d = STROLL[species]
	local cyc, per, amp = d.cycles, d.per, d.amp
	local dur = per * cyc
	local offsets = { BL = 0.0, FL = 0.25, BR = 0.5, FR = 0.75 }
	local kmax = { F = d.fold[1], B = d.fold[2] }
	local function leg(ph: number, fold: number): (number, number)
		if ph < 0.75 then
			return amp * (1 - 2 * ph / 0.75), -2 * math.sin(math.pi * ph / 0.75)
		end
		local s = (ph - 0.75) / 0.25
		local e = 0.5 - 0.5 * math.cos(math.pi * s)
		return -amp + 2 * amp * e, -fold * math.sin(math.pi * (1 - (1 - s) ^ 1.5))
	end
	local function sample(t: number): (Pose, Root)
		local c = ((t / dur) % 1 * cyc) % 1
		local pose: Pose = {}
		for _, joint in JOINTS do
			pose[joint] = { 0, 0, 0 }
		end
		for _, side in { "L", "R" } do
			for _, end_ in { "F", "B" } do
				local ph = (c - (offsets :: any)[end_ .. side]) % 1
				local hip, knee = leg(ph, (kmax :: any)[end_])
				pose[`{if end_ == "F" then "Shoulder" else "Hip"}_{end_}{side}`] = { hip, 0, 0 }
				pose[`Knee_{end_}{side}`] = { math.min(knee, 0), 0, 0 }
			end
		end
		local p = TWO_PI * c
		pose.Neck = { d.head + d.nod * math.sin(2 * p + 0.5), d.yaw * math.sin(p + 0.2), 0 }
		pose.Tail1 = { d.tail, 8 * math.sin(p), 0 }
		pose.Tail2 = { 0, 7 * math.sin(p - 0.9), 0 }
		return pose,
			{
				pitch = 0.8 * math.sin(2 * p + 0.3),
				yaw = 1.2 * math.sin(p),
				roll = d.roll * math.sin(p + 0.8),
				lift = 0.03 * math.sin(2 * p + 1),
			}
	end
	return clip(dur, sample, dur / per * 2 * d.leg * math.sin(math.rad(amp)))
end

-- Head down with sweeps = { { seconds, neck } }, then lifts to look around and goes down again.
local function quadGraze(
	dur: number,
	sweeps: { any },
	base: any,
	pitch: number,
	ends: { any },
	breath: { number },
	tail: { number }
): Clip
	local k: { any } = { { 0.0, with(base, { Neck = { 0, 0, 0 } }), { pitch = pitch } } }
	for _, sweep in sweeps do
		table.insert(k, { sweep[1], with(base, { Neck = sweep[2] }), { pitch = pitch } })
	end
	for _, key in ends do
		table.insert(k, key)
	end
	return clip(
		dur,
		keyed(dur, k, { breathing(breath[1], breath[2], breath[3]), tailFlick(tail[1], tail[2], tail[3]) })
	)
end

local function quadLook(dur: number, a: number, b: number): Clip
	local k = {
		{ 0.0, {}, {} },
		{ dur * 0.30, { Neck = { 3, a, 3 } }, { yaw = 3 } },
		{ dur * 0.62, { Neck = { 2, -b, -3 } }, { yaw = -3 } },
		{ dur * 0.88, { Neck = { 0, 0, 0 } }, {} },
	}
	return clip(dur, keyed(dur, k, { breathing(1.0, 0.012, 2), tailFlick(8, 6, 1) }))
end

local function blank(): Pose
	local pose: Pose = {}
	for _, joint in JOINTS do
		pose[joint] = { 0, 0, 0 }
	end
	return pose
end

local function quadSwish(dur: number, a1: number, a2: number, cycles: number, lift: number): Clip
	return clip(dur, function(t: number): (Pose, Root)
		local u = (t / dur) % 1
		local w = window(u, 0.1, 0.9, 0.15)
		local pose = blank()
		pose.Tail1 = { lift * w, a1 * w * osc(u, cycles), 0 }
		pose.Tail2 = { 0, a2 * w * osc(u, cycles, -0.15), 0 }
		pose.Neck = { 0, 4 * w * osc(u, 1), 0 }
		return pose, { pitch = 0, yaw = 1.5 * w * osc(u, cycles, 0.25), roll = 0, lift = 0 }
	end)
end

local function quadHeadShake(dur: number, x: number, y: number, z: number, cycles: number, body: number): Clip
	return clip(dur, function(t: number): (Pose, Root)
		local u = (t / dur) % 1
		local w = window(u, 0.12, 0.88, 0.14)
		local pose = blank()
		pose.Neck = { x * w * osc(u, cycles, 0.25), y * w * osc(u, cycles), z * w * osc(u, cycles, 0.25) }
		pose.Tail1 = { 0, 6 * w * osc(u, cycles, 0.3), 0 }
		return pose, { pitch = 0, yaw = body * w * osc(u, cycles, 0.5), roll = 0, lift = 0 }
	end)
end

local function quadBodyShake(dur: number, cycles: number): Clip
	return clip(dur, function(t: number): (Pose, Root)
		local u = (t / dur) % 1
		local w = window(u, 0.12, 0.88, 0.14)
		local pose = blank()
		pose.Neck = { -4 * w, 20 * w * osc(u, cycles), 4 * w * osc(u, cycles, 0.25) }
		pose.Tail1 = { -8 * w, 22 * w * osc(u, cycles, 0.5), 0 }
		pose.Tail2 = { 0, 16 * w * osc(u, cycles, 0.4), 0 }
		pose.Shoulder_FL = { 3 * w * osc(u, cycles, 0.5), 0, 0 }
		pose.Shoulder_FR = { -3 * w * osc(u, cycles, 0.5), 0, 0 }
		return pose,
			{ pitch = 0, yaw = 5 * w * osc(u, cycles, 0.5), roll = 3.5 * w * osc(u, cycles, 0.25), lift = 0 }
	end)
end

-- Standing doze (horse): the head droops and nods slowly, one hind leg rests on its toe.
local function quadDoze(dur: number): Clip
	local function rest(neck: { number }, hip: number, knee: number, pitch: number, roll: number?): any
		return { { Neck = neck, Hip_BR = hip, Knee_BR = knee }, { pitch = pitch, roll = roll or 0 } }
	end
	local keys = {
		{ 0.0, {}, {} },
		{ dur * 0.18, rest({ -26, 6, 0 }, 7, -26, -2, 1.2)[1], rest({ -26, 6, 0 }, 7, -26, -2, 1.2)[2] },
		{ dur * 0.40, rest({ -34, 8, 0 }, 8, -30, -3, 1.5)[1], rest({ -34, 8, 0 }, 8, -30, -3, 1.5)[2] },
		{ dur * 0.58, rest({ -28, 4, 0 }, 8, -30, -2, 1.5)[1], rest({ -28, 4, 0 }, 8, -30, -2, 1.5)[2] },
		{ dur * 0.74, rest({ -36, 8, 0 }, 8, -30, -3, 1.5)[1], rest({ -36, 8, 0 }, 8, -30, -3, 1.5)[2] },
		{ dur * 0.88, rest({ -14, 0, 0 }, 3, -10, -1)[1], rest({ -14, 0, 0 }, 3, -10, -1)[2] },
	}
	return clip(dur, keyed(dur, keys, { breathing(0.8, 0.012, 3), tailFlick(10, 8, 2) }))
end

-- Wolf one-shots, seconds. Pounce: the moment of the hit (the client pins it to the server's wind-up). Death: the dead
-- pose is reached here and kept for a while (the client clamps the clip here; the rest of the clip only closes the loop).
local POUNCE_DURATION, POUNCE_CONTACT = 0.9, 0.4
local DEATH_DURATION, DEATH_HOLD, DEATH_RELEASE = 2.4, 0.6, 1.8
WildlifeClips.POUNCE_CONTACT = { Wolf = POUNCE_CONTACT } :: { [string]: number }
WildlifeClips.DEATH_HOLD = { Wolf = DEATH_HOLD } :: { [string]: number }

-- Wolf gallop, one stride per loop: u = 0 gathered, u = 0.45 extended; the neck counters the body pitch.
local function wolfRun(): Clip
	local period, travel = 0.5, 8
	local legs = {
		{ "Shoulder_F", "Knee_F", 0.45, 6, 40, 85 },
		{ "Hip_B", "Knee_B", 0.0, -8, 44, 62 },
	}
	return clip(period, function(t: number): (Pose, Root)
		local u = (t / period) % 1
		local pose = blank()
		for side, lead in { L = 0.04, R = -0.04 } do
			for _, leg: any in legs do
				local a = TWO_PI * (u - leg[3] - lead)
				pose[leg[1] .. side] = { leg[4] + leg[5] * math.cos(a), 0, 0 }
				pose[leg[2] .. side] = { math.min(-6 - leg[6] * math.max(0, -math.sin(a)) ^ 1.3, 0), 0, 0 }
			end
		end
		local pitch = 7 * math.sin(TWO_PI * u)
		pose.Neck = { -4 - 0.85 * pitch, 0, 0 }
		pose.Tail1 = { -24 + 7 * math.sin(TWO_PI * (u - 0.2)), 0, 0 }
		pose.Tail2 = { -6 + 9 * math.sin(TWO_PI * (u - 0.38)), 0, 0 }
		pose.Jaw = { -4 - 2.5 * math.sin(TWO_PI * u), 0, 0 } -- panting
		local lift = 0.45 * math.max(0, math.cos(TWO_PI * (u - 0.93))) ^ 2
			+ 0.2 * math.max(0, math.cos(TWO_PI * (u - 0.43))) ^ 2
		return pose, { pitch = pitch, yaw = 0, roll = 0, lift = lift }
	end, travel)
end

-- Crouch, spring with the forelegs reaching, hit, land, recover. No forward travel.
local function wolfPounce(): Clip
	local crouch = {
		Shoulder_F = 26,
		Knee_F = -62,
		Hip_B = 30,
		Knee_B = -66,
		Neck = { -16, 0, 0 },
		Tail1 = { 6, 0, 0 },
		Jaw = -8,
	}
	local spring = {
		Shoulder_F = 46,
		Knee_F = -58,
		Hip_B = -46,
		Knee_B = -6,
		Neck = { -14, 0, 0 },
		Tail1 = { -28, 0, 0 },
		Tail2 = { -8, 0, 0 },
		Jaw = -30, -- mouth open, shut again in "hit" (the contact)
	}
	local hit = {
		Shoulder_F = 68,
		Knee_F = -8,
		Hip_B = -34,
		Knee_B = -30,
		Neck = { -10, 0, 0 },
		Tail1 = { -34, 0, 0 },
		Tail2 = { -12, 0, 0 },
	}
	local land = {
		Shoulder_F = 22,
		Knee_F = -46,
		Hip_B = 14,
		Knee_B = -34,
		Neck = { -18, 0, 0 },
		Tail1 = { -14, 0, 0 },
	}
	local back =
		{ Shoulder_F = 6, Knee_F = -16, Hip_B = 6, Knee_B = -14, Neck = { -4, 0, 0 }, Tail1 = { -4, 0, 0 } }
	return clip(
		POUNCE_DURATION,
		keyed(POUNCE_DURATION, {
			{ 0.0, {}, {} },
			{ 0.14, crouch, { pitch = -4 } },
			{ 0.27, spring, { pitch = 15, lift = 0.55 } },
			{ POUNCE_CONTACT, hit, { pitch = 3, lift = 0.6 } },
			{ 0.54, land, { pitch = -10 } },
			{ 0.72, back, { pitch = -2 } },
		})
	)
end

-- Collapse, hold the dead pose, return. No roll: the server rolls the corpse onto its side (FigureLibrary.topple).
local function wolfDeath(): Clip
	local buckle = {
		Shoulder_F = 20,
		Knee_F = -84,
		Hip_B = 8,
		Knee_B = -18,
		Neck = { 8, 0, 0 },
		Tail1 = { -4, 0, 0 },
	}
	local sag = {
		Shoulder_F = 50,
		Knee_F = -60,
		Hip_B = 34,
		Knee_B = -80,
		Neck = { -14, 4, 0 },
		Tail1 = { -22, 0, 0 },
		Tail2 = { -16, 0, 0 },
		Jaw = -7,
	}
	local dead: any = {
		Shoulder_FL = 68,
		Shoulder_FR = 50,
		Knee_FL = -6,
		Knee_FR = -30,
		Hip_BL = -62,
		Hip_BR = -44,
		Knee_BL = -8,
		Knee_BR = -22,
		Neck = { -40, 10, 0 },
		Tail1 = { -26, 6, 0 },
		Tail2 = { -22, 6, 0 },
		Jaw = -10,
	}
	local half: any = {}
	for joint, value in dead do
		half[joint] = if type(value) == "number"
			then 0.45 * value
			else { 0.45 * value[1], 0.45 * value[2], 0.45 * value[3] }
	end
	return clip(
		DEATH_DURATION,
		keyed(DEATH_DURATION, {
			{ 0.0, {}, {} },
			{ 0.18, buckle, { pitch = -9 } },
			{ 0.38, sag, { pitch = 2 } },
			{ DEATH_HOLD, dead, { pitch = 2 } },
			{ DEATH_RELEASE, dead, { pitch = 2 } },
			{ 2.1, half, {} },
		})
	)
end

-- Runs of the startled farm species, one stride per loop (values and footfall orders: RUNS in quad_motion.py). `down` =
-- touch-down phases LH RH LF RF, `gap` = longest share of the stride without any foot on the ground.
local QUAD_RUNS: { [string]: any } = {
	Pig = {
		per = 0.36,
		travel = 2.8,
		duty = 0.38,
		down = { 0.0, 0.12, 0.38, 0.50 },
		gap = 0.12,
		hop = 0.22,
		reach = 20,
		fold = { 58, 50 },
		pitch = 5,
		head = -10,
		nod = 0.7,
		tail = -14,
		wag = 8,
	},
	Sheep = {
		per = 0.38,
		travel = 2.8,
		duty = 0.34,
		down = { 0.0, 0.04, 0.38, 0.46 },
		gap = 0.20,
		hop = 0.38,
		reach = 22,
		fold = { 60, 54 },
		pitch = 7,
		head = -4,
		nod = 0.8,
		tail = -6,
		wag = 10,
	},
	Goat = {
		per = 0.38,
		travel = 3.0,
		duty = 0.30,
		down = { 0.0, 0.03, 0.42, 0.50 },
		gap = 0.20,
		hop = 0.55,
		reach = 25,
		fold = { 66, 58 },
		pitch = 9,
		head = 6,
		nod = 0.7,
		tail = -34,
		wag = 8,
	},
	Cow = {
		per = 0.50,
		travel = 3.2,
		duty = 0.42,
		down = { 0.0, 0.12, 0.36, 0.50 },
		gap = 0.08,
		hop = 0.15,
		reach = 18,
		fold = { 54, 48 },
		pitch = 5,
		head = -12,
		nod = 0.4,
		tail = -40,
		wag = 12,
	},
	Horse = {
		per = 0.46,
		travel = 3.4,
		duty = 0.34,
		down = { 0.0, 0.10, 0.32, 0.44 },
		gap = 0.22,
		hop = 0.50,
		reach = 24,
		fold = { 70, 58 },
		pitch = 5,
		head = 2,
		nod = 1.5,
		tail = -34,
		wag = 10,
	},
}
local RUN_FEET = {
	{ "Hip_BL", "Knee_BL", 2 },
	{ "Hip_BR", "Knee_BR", 2 },
	{ "Shoulder_FL", "Knee_FL", 1 },
	{ "Shoulder_FR", "Knee_FR", 1 },
}

-- Leg of a run at its own phase: the stance sweep is as fast as the ground, the swing follows through, folds and reaches.
local function runLeg(
	ph: number,
	duty: number,
	amp: number,
	reach: number,
	fold: number,
	give: number
): (number, number)
	if ph < duty then
		return amp * (1 - 2 * ph / duty), -give * math.sin(math.pi * ph / duty)
	end
	local s = (ph - duty) / (1 - duty)
	return -amp * math.cos(math.pi * s) - reach * math.sin(TWO_PI * s),
		math.min(-fold * math.sin(math.pi * (1 - (1 - s) ^ 1.5)), 0)
end

local function quadRun(species: string): Clip
	local d = QUAD_RUNS[species]
	local amp = math.deg(math.asin(d.travel * d.duty / (2 * STROLL[species].leg)))
	return clip(d.per, function(t: number): (Pose, Root)
		local u = (t / d.per) % 1
		local pitch = d.pitch * math.cos(TWO_PI * (u - 0.18))
		local pose = blank()
		local since, untilDown = 1, 1 -- strides since the last lift-off (negative: a foot is down) and to the next contact
		for i, foot: any in RUN_FEET do
			local ph = (u - d.down[i]) % 1
			since, untilDown = math.min(since, ph - d.duty), math.min(untilDown, 1 - ph)
			local hip, knee = runLeg(ph, d.duty, amp, d.reach, d.fold[foot[3]], 4)
			pose[foot[1]] = { hip - pitch, 0, 0 }
			pose[foot[2]] = { knee, 0, 0 }
		end
		pose.Neck = { d.head - d.nod * pitch, 0, 0 }
		pose.Tail1 = { d.tail + d.wag * math.sin(TWO_PI * (u - 0.3)), 0, 0 }
		pose.Tail2 = { 0.8 * d.wag * math.sin(TWO_PI * (u - 0.48)), 0, 0 }
		local lift = 4 * d.hop * math.max(since, 0) * untilDown / d.gap ^ 2
		return pose, { pitch = pitch, yaw = 0, roll = 0, lift = lift }
	end, d.travel)
end

local function quadClips(species: string): { [string]: Clip }
	local out: { [string]: Clip } = {}
	if species == "Wolf" then
		out.graze = quadGraze(
			6,
			{
				{ 1.5, { -52, 14, 0 } },
				{ 2.3, { -48, -16, 0 } },
				{ 3.2, { -54, 10, 0 } },
				{ 3.8, { -46, -8, 0 } },
				{ 4.4, { -52, 0, 0 } },
			},
			{ Tail1 = { 10, 0, 0 } },
			-3,
			{
				{ 5.1, { Neck = { 6, 20, 2 }, Tail1 = { 6, 0, 0 } }, { yaw = 2 } },
				{ 5.6, { Neck = { -24, 0, 0 } }, { pitch = -1 } },
			},
			{ 1.0, 0.012, 3 },
			{ 8, 6, 3 }
		)
		out.rest = lieClip(
			12,
			{ 88, -88 },
			{ 75, 0 },
			{ { -10, 0, 0 }, { -4, 40, 4 }, { -8, 62, 6 } },
			LIE_PITCH.Wolf,
			{ 6, 5, 3 },
			{ Tail1 = { -30, 40, 0 } },
			{ -30, -50 }
		)
		out.lookaround = quadLook(2.5, 40, 38)
		out.shake = quadBodyShake(2, 10)
		out.run = wolfRun()
		out.pounce = wolfPounce()
		out.death = wolfDeath()
	elseif species == "Pig" then
		out.graze = quadGraze(
			6,
			{
				{ 1.2, { -44, 18, 0 } },
				{ 1.8, { -38, -14, 0 } },
				{ 2.4, { -46, 12, 0 } },
				{ 3.0, { -40, -16, 0 } },
				{ 3.6, { -46, 6, 0 } },
				{ 4.2, { -38, -6, 0 } },
			},
			{},
			-3,
			{
				{ 5.0, { Neck = { 8, 24, 2 } }, { yaw = 2 } },
				{ 5.6, { Neck = { -20, 0, 0 } }, { pitch = -1 } },
			},
			{ 1.0, 0.012, 3 },
			{ 14, 10, 4 }
		)
		out.rest = lieClip(
			12,
			{ 50, -150 },
			{ 70, -10 },
			{ { -10, 0, 0 }, { -14, 20, 2 }, { -8, 36, 3 } },
			LIE_PITCH.Pig,
			{ 14, 10, 3 },
			{}
		)
		out.tailswish = quadSwish(2, 30, 22, 6, -10)
		out.headshake = quadHeadShake(1.5, 4, 22, 5, 8, 3)
	elseif species == "Sheep" then
		out.graze = quadGraze(
			6,
			{
				{ 1.3, { -58, 8, 0 } },
				{ 1.9, { -52, -6, 0 } },
				{ 2.6, { -60, 6, 0 } },
				{ 3.2, { -50, 0, 0 } },
				{ 3.9, { -60, -4, 0 } },
			},
			{ Shoulder_FL = 6 },
			-5,
			{
				{ 4.7, { Neck = { 6, 26, 2 } }, { yaw = 2 } },
				{ 5.4, { Neck = { -26, 0, 0 } }, { pitch = -2 } },
			},
			{ 1.0, 0.012, 3 },
			{ 6, 4, 3 }
		)
		out.rest = lieClip(
			12,
			{ 50, -135 },
			{ 78, -20 },
			{ { 6, 0, 0 }, { 4, 22, 2 }, { 2, -26, -2 } },
			LIE_PITCH.Sheep,
			{ 4, 3, 2 },
			{}
		)
		out.headshake = quadHeadShake(1.5, 3, 20, 6, 7, 2)
		out.lookaround = quadLook(2.5, 38, 34)
	elseif species == "Goat" then
		out.graze = quadGraze(
			6,
			{
				{ 1.0, { -56, 10, 0 } },
				{ 1.5, { -24, 6, 0 } },
				{ 2.0, { -56, -10, 0 } },
				{ 2.6, { -50, 0, 0 } },
				{ 3.2, { -30, 14, 0 } },
				{ 3.8, { -56, 0, 0 } },
			},
			{},
			-4,
			{
				{ 4.7, { Neck = { 10, 28, 2 } }, { yaw = 2 } },
				{ 5.4, { Neck = { -26, 0, 0 } }, { pitch = -2 } },
			},
			{ 1.0, 0.012, 3 },
			{ 14, 10, 5 }
		)
		out.rest = lieClip(
			12,
			{ 74, -176 },
			{ 84, 0 },
			{ { 6, 0, 0 }, { 4, 30, 3 }, { 4, -34, -3 } },
			LIE_PITCH.Goat,
			{ 6, 5, 3 },
			{}
		)
		out.headshake = quadHeadShake(1.5, 4, 24, 6, 9, 2)
		out.tailswish = quadSwish(1.5, 26, 18, 5, -14)
	elseif species == "Cow" then
		out.graze = quadGraze(
			8,
			{
				{ 1.8, { -60, 10, 0 } },
				{ 3.0, { -56, -12, 0 } },
				{ 4.2, { -62, 8, 0 } },
				{ 5.2, { -56, -6, 0 } },
				{ 6.2, { -60, 4, 0 } },
			},
			{},
			-5,
			{
				{ 6.6, { Neck = { 8, 22, 2 } }, { yaw = 2 } },
				{ 7.3, { Neck = { -26, 0, 0 } }, { pitch = -2 } },
			},
			{ 0.8, 0.012, 3 },
			{ 8, 6, 4 }
		)
		out.rest = lieClip(
			14,
			{ 40, -130 },
			{ 80, -40 },
			{ { 8, 0, 0 }, { 6, 24, 2 }, { 4, -28, -2 } },
			LIE_PITCH.Cow,
			{ 5, 4, 2 },
			{ Tail1 = { -30, 0, 0 } }
		)
		out.tailswish = quadSwish(2.5, 34, 26, 4, -6)
		out.headshake = quadHeadShake(1.8, 3, 18, 5, 6, 1.5)
	else -- Horse
		out.graze = quadGraze(
			7,
			{
				{ 1.6, { -60, 8, 0 } },
				{ 2.8, { -56, -8, 0 } },
				{ 4.0, { -62, 6, 0 } },
				{ 5.0, { -56, 0, 0 } },
			},
			{ Shoulder_FL = 10, Shoulder_FR = -4 },
			-5,
			{
				{ 5.6, { Neck = { 8, 24, 2 } }, { yaw = 2 } },
				{ 6.3, { Neck = { -26, 0, 0 } }, { pitch = -2 } },
			},
			{ 0.8, 0.012, 3 },
			{ 12, 9, 4 }
		)
		out.rest = quadDoze(10)
		out.tailswish = quadSwish(2.5, 36, 28, 4, -6)
		out.headshake = quadHeadShake(1.8, 10, 12, 4, 5, 1)
	end
	out.stroll = quadStroll(species)
	if QUAD_RUNS[species] then
		out.run = quadRun(species)
	end
	return out
end

-- `leg`: shoulder height in studs; the feet cover the swing of the leg twice per cycle.
local function quadSet(leg: number, species: string): { [string]: Clip }
	return with(quadClips(species), {
		-- the common period of the idle sines 2t, 1.3t and 1.6t; the manifest's ground entry only spans one breath
		idle = clip(20 * math.pi, function(t: number): (Pose, Root)
			return sampleQuad(0, false, t)
		end),
		walk = clip(1.2, function(t: number): (Pose, Root)
			return sampleQuad(TWO_PI * t / 1.2, true, 0)
		end, 4 * leg * math.sin(math.rad(28))),
	})
end

local function birdPose(): (Pose, Root)
	local pose: Pose = {}
	for _, joint in WildlifeClips.BIRD_JOINTS do
		pose[joint] = { 0, 0, 0 }
	end
	return pose, { pitch = 0, yaw = 0, roll = 0, lift = 0 }
end

-- Pitches the body and keeps the legs upright.
local function birdPitch(pose: Pose, root: Root, pitch: number)
	root.pitch = pitch
	pose.Hip_L[1], pose.Hip_R[1] = -pitch, -pitch
end

-- Scurry of a startled bird, one stride of two steps (values: RUNS in bird_motion.py).
local BIRD_RUNS: { [string]: any } = {
	Hen = {
		per = 0.32,
		travel = 1.6,
		duty = 0.42,
		reach = 8,
		ankle = 62,
		hop = 0.05,
		lean = -10,
		neck = -16,
		head = 22,
		bob = 5,
		waddle = 3,
		wing = { 8, 14 },
		beat = 5,
	},
	Rooster = {
		per = 0.34,
		travel = 1.9,
		duty = 0.42,
		reach = 8,
		ankle = 62,
		hop = 0.06,
		lean = -8,
		neck = -14,
		head = 18,
		bob = 5,
		waddle = 3,
		wing = { 8, 12 },
		beat = 4,
	},
	Goose = {
		per = 0.36,
		travel = 2.2,
		duty = 0.44,
		reach = 6,
		ankle = 65,
		hop = 0.06,
		lean = -4,
		neck = -34,
		head = 30,
		bob = 3,
		waddle = 7,
		wing = { 28, 48 },
		beat = 26,
	},
}

local function birdRun(leg: number, species: string): Clip
	local d = BIRD_RUNS[species]
	local amp = math.deg(math.asin(d.travel * d.duty / (2 * leg)))
	return clip(d.per, function(t: number): (Pose, Root)
		local u = (t / d.per) % 1
		local pose, root = birdPose()
		local hipL, ankleL = runLeg(u, d.duty, amp, d.reach, d.ankle, 0)
		local hipR, ankleR = runLeg((u + 0.5) % 1, d.duty, amp, d.reach, d.ankle, 0)
		local beat, sway = osc(u, 2), osc(u, 1)
		local raise = d.wing[2] + d.beat * beat
		pose.Neck[1], pose.Head[1] = d.neck + d.bob * beat, d.head - d.bob * beat
		pose.Tail = { 4 * beat, 5 * sway, 0 }
		pose.Wing_L, pose.Wing_R = { 0, -d.wing[1], -raise }, { 0, d.wing[1], raise }
		birdPitch(pose, root, d.lean)
		add(pose, "Hip_L", hipL)
		add(pose, "Hip_R", hipR)
		pose.Ankle_L[1], pose.Ankle_R[1] = ankleL, ankleR
		root.roll = d.waddle * sway
		local step = u % 0.5
		root.lift = 4 * d.hop * math.max(step - d.duty, 0) * (0.5 - step) / (0.5 - d.duty) ^ 2
		return pose, root
	end, d.travel)
end

-- `leg`: hip height in studs.
local function birdSet(leg: number, species: string): { [string]: Clip }
	local function idle(t: number): (Pose, Root)
		local u = t / 4 % 1
		local pose, root = birdPose()
		local look = window(u, 0.08, 0.42) - window(u, 0.55, 0.9)
		local breath = osc(u, 2)
		add(pose, "Neck", 2 * breath, 10 * look)
		add(pose, "Head", -2 * breath, 28 * look)
		add(pose, "Tail", 2 * breath)
		return pose, root
	end
	local function walk(t: number): (Pose, Root)
		local p = TWO_PI * t / 0.8
		local pose, root = birdPose()
		local bob, swing = 6 * math.sin(2 * p + 0.5), 24 * math.sin(p)
		add(pose, "Neck", bob)
		add(pose, "Head", -bob)
		add(pose, "Tail", 0, 4 * math.sin(p))
		add(pose, "Hip_L", swing)
		add(pose, "Hip_R", -swing)
		add(pose, "Ankle_L", -40 * math.max(0, math.cos(p)))
		add(pose, "Ankle_R", -40 * math.max(0, -math.cos(p)))
		root.roll = 2 * math.sin(p)
		return pose, root
	end
	local function peck(t: number): (Pose, Root)
		local u = t / 3 % 1
		local pose, root = birdPose()
		local bow = window(u, 0.08, 0.8, 0.12)
		local tap = window(u, 0.2, 0.7) * osc(u, 6)
		add(pose, "Neck", -72 * bow - 7 * tap)
		add(pose, "Head", -24 * bow - 5 * tap)
		add(pose, "Tail", 6 * bow)
		birdPitch(pose, root, -27 * bow)
		return pose, root
	end
	local function flap(t: number): (Pose, Root)
		local u = t / 2 % 1
		local pose, root = birdPose()
		local opened = window(u, 0.05, 0.9, 0.12)
		local raise = opened * (50 + 28 * osc(u, 7))
		add(pose, "Neck", 10 * opened)
		add(pose, "Tail", -6 * opened)
		add(pose, "Wing_L", 0, -30 * opened, -raise)
		add(pose, "Wing_R", 0, 30 * opened, raise)
		birdPitch(pose, root, 10 * opened)
		return pose, root
	end
	return {
		idle = clip(4, idle),
		walk = clip(0.8, walk, 4 * leg * math.sin(math.rad(24))),
		peck = clip(3, peck),
		flap = clip(2, flap),
		run = birdRun(leg, species),
	}
end

local DEER: { [string]: Clip } = {
	idle = deerIdle(),
	alert = deerAlert(),
	graze = deerGraze(),
	walk4 = deerWalk(),
	flee = deerFlee(),
	drink = deerDrink(),
	lookback = deerLookback(),
	shake = deerShake(),
	lie = deerLie({ 68, -175 }, { 82, 0 }, LIE_PITCH.Deer),
}
-- The roe deer plays the deer set with its own lie, solved against its mesh.
local ROE_DEER: { [string]: Clip } = table.clone(DEER)
ROE_DEER.lie = deerLie({ 68, -175 }, { 82, 0 }, LIE_PITCH.RoeDeer)
local RABBIT: { [string]: Clip } = {
	idle = rabbitIdle(),
	nibble = rabbitNibble(),
	startle = rabbitStartle(),
	hop = rabbitHop(),
	dash = rabbitDash(),
	sit = rabbitSit(),
	groom = rabbitGroom(),
	loaf = rabbitLoaf(),
}
-- Leg lengths: Shoulder_FL and Hip_L heights of assets/specs/creatures-<id>-v1.json.
WildlifeClips.CLIPS = {
	Deer = DEER,
	RoeDeer = ROE_DEER,
	Rabbit = RABBIT,
	Wolf = quadSet(2.62, "Wolf"),
	Pig = quadSet(1.75, "Pig"),
	Sheep = quadSet(1.6, "Sheep"),
	Goat = quadSet(1.8, "Goat"),
	Cow = quadSet(2.6, "Cow"),
	Horse = quadSet(3.9, "Horse"),
	Hen = birdSet(0.55, "Hen"),
	Rooster = birdSet(0.6875, "Rooster"),
	Goose = birdSet(0.92, "Goose"),
}
-- Stride and lift relative to the clip set where it is not 1 (wildlife_video.py SPECIES_SCALE).
WildlifeClips.SCALE = { RoeDeer = 0.62 } :: { [string]: number }

local DEER_STATES =
	{ idle = "idle", graze = "graze", rest = "lie", walk = "walk4", alert = "alert", flee = "flee" }
local RABBIT_STATES =
	{ idle = "idle", graze = "nibble", rest = "loaf", walk = "hop", alert = "startle", flee = "dash" }
local QUAD_STATES =
	{ idle = "idle", graze = "graze", rest = "rest", walk = "stroll", alert = "idle", flee = "stroll" }
local BIRD_STATES = {
	idle = "idle",
	graze = "peck",
	rest = "idle",
	flap = "flap",
	walk = "walk",
	alert = "idle",
	flee = "walk",
}
local STATES: { [string]: any } = {
	Deer = DEER_STATES,
	RoeDeer = DEER_STATES,
	Rabbit = RABBIT_STATES,
	Hen = BIRD_STATES,
	Rooster = BIRD_STATES,
	Goose = BIRD_STATES,
}

-- Species whose tame animals run when startled (WildlifeBrain state "startle"). Not the wolf: it shares QUAD_STATES and its
-- own "run" belongs to the hostile enemy.
local STARTLED: { [string]: boolean } = {
	Pig = true,
	Sheep = true,
	Goat = true,
	Cow = true,
	Horse = true,
	Hen = true,
	Rooster = true,
	Goose = true,
}

-- Clip name for a replicated state. A standing animal never runs on the spot, a moving one never stands.
function WildlifeClips.ClipFor(species: string, state: any, moving: boolean): string
	local names: any = STATES[species] or QUAD_STATES
	if state == "startle" and STARTLED[species] then
		return if moving then "run" else names.idle
	end
	if moving then
		return if state == "flee" then names.flee else names.walk
	end
	if state == "walk" or state == "flee" or names[state] == nil then
		return names.idle
	end
	return names[state]
end

-- Variety: which clip an animal plays in a calm state. Every list names clips of the species. Idle plays the base clip
-- or, now and then, a short variation; graze and rest pick among their clips; a rest plays ONE lying clip first (a
-- second one would be cut mid-pose by the end of the rest) and standing clips after it.
type Plan =
	{ idle: { string }, idleExtra: { string }, graze: { string }, lying: { string }, rest: { string } }
local IDLE_EXTRA_CHANCE = 0.4
local PLANS: { [string]: Plan } = {
	Deer = {
		idle = { "idle" },
		idleExtra = { "shake" },
		graze = { "graze" },
		lying = { "lie" },
		rest = { "lookback", "drink", "idle" },
	},
	Rabbit = {
		idle = { "idle" },
		idleExtra = {},
		graze = { "nibble" },
		lying = { "loaf" },
		rest = { "sit", "groom" },
	},
}
PLANS.RoeDeer = PLANS.Deer
-- Quadrupeds with their own clips: the SampleQuad idle plus short variations; a lying rest (the horse dozes standing).
local function quadPlan(variations: { string }, lying: boolean): Plan
	local standing = { "idle" }
	table.move(variations, 1, #variations, 2, standing)
	return {
		idle = { "idle" },
		idleExtra = variations,
		graze = { "graze" },
		lying = if lying then { "rest" } else {},
		rest = if lying then standing else { "rest", "idle" },
	}
end
PLANS.Wolf = quadPlan({ "lookaround", "shake" }, true)
PLANS.Pig = quadPlan({ "tailswish", "headshake" }, true)
PLANS.Sheep = quadPlan({ "headshake", "lookaround" }, true)
PLANS.Goat = quadPlan({ "headshake", "tailswish" }, true)
PLANS.Cow = quadPlan({ "tailswish", "headshake" }, true)
PLANS.Horse = quadPlan({ "tailswish", "headshake" }, false)
for _, species in { "Hen", "Rooster", "Goose" } do
	PLANS[species] = { idle = { "idle" }, idleExtra = {}, graze = { "peck" }, lying = {}, rest = {} }
end
WildlifeClips.PLANS = PLANS

local function longest(species: string, names: { string }): number
	local out = 0
	for _, name in names do
		out = math.max(out, WildlifeClips.CLIPS[species][name].duration)
	end
	return out
end
-- Seconds of the longest graze clip and of the longest rest clip (lying or standing) per species; the brain's graze
-- and rest states are at least that long (tested).
WildlifeClips.GRAZE_SECONDS = {} :: { [string]: number }
WildlifeClips.REST_SECONDS = {} :: { [string]: number }
for species, plan in PLANS do
	WildlifeClips.GRAZE_SECONDS[species] = longest(species, plan.graze)
	local rest = table.clone(plan.lying)
	for _, name in plan.rest do
		if not table.find(plan.idle, name) then -- the base idle clip is not a rest clip, it only fills the time
			table.insert(rest, name)
		end
	end
	WildlifeClips.REST_SECONDS[species] = longest(species, rest)
end

local function choose(list: { string }, last: string?, random: () -> number): string
	local options = {}
	for _, name in list do
		if name ~= last or #list == 1 then
			table.insert(options, name)
		end
	end
	return options[math.min(#options, 1 + math.floor(random() * #options))]
end

-- Clip for an animal that is not walking: `session` ({ state, lied, last }) belongs to the animal and is updated here.
-- Call it when the replicated state changes and again whenever the clip has played to its end; `random` is the
-- animal's own generator, so neighbours differ. A moving animal (or a state without a plan) uses ClipFor.
function WildlifeClips.Pick(
	species: string,
	state: any,
	moving: boolean,
	session: any,
	random: () -> number
): string
	local plan = PLANS[species]
	if moving or not plan or (state ~= "idle" and state ~= "graze" and state ~= "rest") then
		session.state, session.lied, session.last = nil, false, nil
		return WildlifeClips.ClipFor(species, state, moving)
	end
	if session.state ~= state then
		session.state, session.lied, session.last = state, false, nil
	end
	local name: string
	if state == "idle" then
		local wasExtra = session.last ~= nil and table.find(plan.idleExtra, session.last) ~= nil
		name = if #plan.idleExtra > 0
				and not wasExtra
				and random() < IDLE_EXTRA_CHANCE
			then choose(plan.idleExtra, nil, random)
			else choose(plan.idle, nil, random)
	elseif state == "graze" then
		name = choose(plan.graze, session.last, random)
	elseif #plan.rest == 0 and #plan.lying == 0 then
		name = WildlifeClips.ClipFor(species, "idle", false)
	elseif not session.lied and #plan.lying > 0 then
		session.lied = true
		name = choose(plan.lying, nil, random)
	else
		name = choose(if #plan.rest > 0 then plan.rest else plan.lying, session.last, random)
	end
	session.last = name
	return name
end

-- Vertical root offset at phase u from a manifest ground entry: evenly spaced samples of one loop.
function WildlifeClips.Offset(offsets: { number }, u: number): number
	local n = #offsets
	if n == 0 then
		return 0
	end
	local at = (u % 1) * n
	local i = math.floor(at)
	local a, b = offsets[i % n + 1], offsets[(i + 1) % n + 1]
	return a + (b - a) * (at - i)
end

return WildlifeClips
