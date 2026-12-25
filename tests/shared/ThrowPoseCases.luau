--!strict
-- The spear throw pose (ThrowPoseData) on the offline R15 model of WeaponGripCases, started from the neutral hold and from
-- all four race spear guards (Orc: both body scales). Lune only, no Studio run. The client side is in BowClientCases.
-- Subject: the one of RaceGuardCases plus { throw = ThrowPoseData, ranged = RangedPose, sample = PoseSample, kit =
-- RaceGuardCases.kit }.
type Case = { name: string, run: (any) -> () }

local STARTS = { "Neutral", "Human", "Elf", "Dwarf", "Orc" }
local STRIKE_CLEARANCE = 0.62 -- 0.2 + model error 0.42, the rule of the melee strikes
local LIMIT = { ground = 0.72, head = 0.42, epsilon = 0.01, arm = 0.3 }
local TURN = { roll = 45, total = 90, joint = 60 } -- degrees per 1/60 s

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function toCFrame(s: any, pose: any): any
	local CFrame = s.roblox.CFrame
	return CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0)
		* CFrame.fromEulerAnglesYXZ(math.rad(pose.rx or 0), math.rad(pose.ry or 0), math.rad(pose.rz or 0))
end

local function startPose(s: any, start: string): { [string]: any }
	local source = if start == "Neutral" then s.poses.NEUTRAL else s.guard.get(start, "spear")
	local out = {}
	for _, part in ipairs(s.throw.PARTS) do
		out[part] = s.sample.fullPose(source[part])
	end
	return out
end

local function scalesOf(s: any, start: string): { { number } }
	return if start == "Orc" then { s.kit.DEFAULT_SCALE, s.kit.ORC_SCALE } else { s.kit.DEFAULT_SCALE }
end

local function eachBody(s: any, run: (string, { [string]: any }, { number }, string) -> ())
	for _, start in ipairs(STARTS) do
		for _, scale in ipairs(scalesOf(s, start)) do
			local name = start .. (if scale == s.kit.ORC_SCALE then " scaled" else "")
			run(start, startPose(s, start), scale, name)
		end
	end
end

-- What the layer shows `t` seconds into the throw over `below`, as poses.
local function shownAt(s: any, below: { [string]: any }, t: number, keyframes: any?): { [string]: any }
	local out = {}
	local samples = s.sample.keyframes(keyframes or s.throw.throw.keyframes, s.throw.PARTS, t)
	for _, sample in ipairs(samples) do
		out[sample.part] = s.ranged.resolve(sample, 1, below[sample.part])
	end
	return out
end

-- The pose `from` fading back to `below`, `alpha` of the way.
local function fading(
	s: any,
	from: { [string]: any },
	below: { [string]: any },
	alpha: number
): { [string]: any }
	local out = {}
	for part, pose in pairs(from) do
		out[part] = s.sample.lerp(pose, below[part], alpha)
	end
	return out
end

local function bodyOf(s: any, pose: { [string]: any }, scale: { number }): any
	local frames = {}
	for part, value in pairs(pose) do
		frames[part] = toCFrame(s, value)
	end
	return s.kit.bodyFrames(s, frames, "spear", scale)
end

local function clearance(s: any, pose: { [string]: any }, scale: { number }): (number, number, number)
	return s.kit.clearance(s, bodyOf(s, pose, scale), "spear", scale)
end

-- Smallest distance of the centre line of a forearm and hand to the torso and the head.
local function armDistance(s: any, pose: { [string]: any }, scale: { number }, side: string): number
	local f, m = bodyOf(s, pose, scale), s.model
	local w, h, d, k = scale[1], scale[2], scale[3], scale[4]
	local boxes = {
		{ f.lower, { w, 0.2 * h, 0.5 * d } },
		{ f.upper, { w, 0.8 * h, 0.5 * d } },
		{ f.head, { 0.6 * k, 0.6 * k, 0.6 * k } },
	}
	local elbow = m.point(f[side .. "LowerArm"], { 0, 0.261 * h, 0 })
	local wrist = m.point(f[side .. "Hand"], { 0, 0.125 * h, 0 })
	local fingers = m.point(f[side .. "Hand"], { 0, -0.15 * h, 0 })
	local best = math.huge
	for i = 0, 8 do
		local p = {}
		for axis = 1, 3 do
			p[axis] = if i < 6
				then elbow[axis] + (wrist[axis] - elbow[axis]) * i / 6
				else wrist[axis] + (fingers[axis] - wrist[axis]) * (i - 6) / 2
		end
		for _, box in ipairs(boxes) do
			best = math.min(best, m.boxDistance(box[1], box[2], p))
		end
	end
	return best
end

-- Every violation of the clearance rule with the spear in the hand. The guards themselves hold the spear closer than a
-- strike may (Dwarf 0.51), so raise and fade only have to stay as clear as min(0.62, that guard); the whole span from the
-- wind-up to the release keeps the full 0.62.
local function clearanceProblems(s: any, keyframes: any?): { string }
	local markers = s.throw.markers()
	local list: { string } = {}
	eachBody(s, function(_, below, scale, name)
		local _, own = clearance(s, below, scale)
		local handover = math.min(STRIKE_CLEARANCE, own)
		local function check(pose: any, floor: number, where: string)
			local ground, body, head = clearance(s, pose, scale)
			local limit = floor - LIMIT.epsilon
			-- `not (>=)` also rejects NaN.
			if not (body >= limit and ground >= LIMIT.ground and head >= LIMIT.head) then
				table.insert(
					list,
					string.format(
						"%s %s body %.3f/%.3f ground %.2f head %.2f",
						name,
						where,
						body,
						floor,
						ground,
						head
					)
				)
			end
		end
		for i = 0, 16 do
			check(shownAt(s, below, markers.Windup * i / 16, keyframes), handover, "raise " .. i)
			local t = markers.Windup + (markers.Release - markers.Windup) * i / 16
			check(shownAt(s, below, t, keyframes), STRIKE_CLEARANCE, "strike " .. i)
		end
		for _, t in ipairs({ markers.Windup, (markers.Windup + markers.Release) / 2, markers.Release }) do
			local from = shownAt(s, below, t, keyframes)
			for i = 0, 12 do
				check(fading(s, from, below, i / 12), handover, string.format("fade from %.3f %d", t, i))
			end
		end
	end)
	return list
end

-- Turns above the limits between two frames of a list of poses.
local function turnProblems(s: any, poses: { { [string]: any } }, name: string): { string }
	local list: { string } = {}
	for index = 2, #poses do
		local before, after = poses[index - 1], poses[index]
		local roll, total = s.model.handleTurn(
			bodyOf(s, before, s.kit.DEFAULT_SCALE).handle.R,
			bodyOf(s, after, s.kit.DEFAULT_SCALE).handle.R
		)
		if not (roll <= TURN.roll and total < TURN.total) then
			table.insert(list, string.format("%s frame %d handle %.1f/%.1f", name, index - 1, roll, total))
		end
		for part, pose in pairs(after) do
			local turn = s.kit.angleBetween(toCFrame(s, before[part]), toCFrame(s, pose))
			if not (turn <= TURN.joint) then
				table.insert(list, string.format("%s frame %d %s %.1f", name, index - 1, part, turn))
			end
		end
	end
	return list
end

local function copyOf(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, entry in pairs(value) do
		copy[key] = copyOf(entry)
	end
	return copy
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "throw pose: " .. name, run = run })
end

case("the data is valid; Release is 0.2 s, no key names a leg or the LowerTorso", function(s)
	eq(table.concat(s.throw.validate(s.throw.throw), " "), "", "problems")
	local markers = s.throw.markers()
	eq(markers.Release, 0.2, "Release")
	assert(markers.Windup < markers.Release and markers.End <= 0.6, "order")
	markers.Release = 9
	eq(s.throw.markers().Release, 0.2, "markers() is a copy")
	eq(#s.throw.PARTS, 8, "parts")
	for _, part in ipairs(s.throw.PARTS) do
		assert(not string.find(part, "Leg") and not string.find(part, "Foot") and part ~= "LowerTorso", part)
	end
	assert(s.throw.BLEND <= 0.1, "a remote pose blends in at most 0.1 s")
end)

case(
	"validation rejects a wrong order, NaN, angles above 180, foreign parts, bad markers and other ends",
	function(s)
		local function rejected(needle: string, change: (any) -> ())
			local data = copyOf(s.throw.throw)
			change(data)
			local text = table.concat(s.throw.validate(data), " ")
			assert(string.find(text, needle, 1, true), string.format("%s not in '%s'", needle, text))
		end
		rejected("time:3", function(d)
			d.keyframes[3].time = 0.1
		end)
		rejected("time:2", function(d)
			d.keyframes[2].time = 0 / 0
		end)
		rejected("time:1", function(d)
			d.keyframes[1].time = 0.01
		end)
		rejected("finite:2.RightHand.rx", function(d)
			d.keyframes[2].poses.RightHand.rx = 0 / 0
		end)
		rejected("finite:3.Head.z", function(d)
			d.keyframes[3].poses.Head.z = math.huge
		end)
		rejected("angle:2.RightUpperArm.rz", function(d)
			d.keyframes[2].poses.RightUpperArm.rz = 181
		end)
		rejected("field:2.Head.w", function(d)
			d.keyframes[2].poses.Head.w = 1
		end)
		rejected("part:2.Tail", function(d)
			d.keyframes[2].poses.Tail = {}
		end)
		rejected("part:3.RightUpperLeg", function(d)
			d.keyframes[3].poses.RightUpperLeg = { rx = 5 }
		end)
		rejected("part:3.LowerTorso", function(d)
			d.keyframes[3].poses.LowerTorso = { z = -0.2 }
		end)
		rejected("missing:4.LeftHand", function(d)
			d.keyframes[4].poses.LeftHand = nil
		end)
		rejected("marker:Release", function(d)
			d.markers.Release = nil
		end)
		rejected("marker:Release", function(d)
			d.markers.Release = 0.21 -- no key there
		end)
		rejected("marker:Release", function(d)
			d.markers.Windup, d.markers.Release = 0.2, 0.13
		end)
		rejected("marker:End", function(d)
			d.markers.End = 0.31
		end)
		rejected("marker:Hit", function(d)
			d.markers.Hit = 0.2
		end)
		rejected("neutral:1.RightUpperArm.rx", function(d)
			d.keyframes[1].poses.RightUpperArm.rx = 10
		end)
		rejected("neutral:5", function(d)
			d.keyframes[5].neutral = nil
		end)
		rejected("neutral:3", function(d)
			d.keyframes[3].neutral = true
		end)
		rejected("easing:2", function(d)
			d.keyframes[2].easing = "Bounce"
		end)
		for _, bad in ipairs({ false, 5, {}, { keyframes = {}, markers = {} } } :: { any }) do
			assert(#s.throw.validate(bad) > 0, "malformed")
		end
	end
)

case(
	"sampling hits the keys, holds the ends, is deterministic and starts and ends in the pose below",
	function(s)
		local markers, keyframes = s.throw.markers(), s.throw.throw.keyframes
		for _, start in ipairs(STARTS) do
			local below = startPose(s, start)
			local function same(t: number, expected: { [string]: any }, label: string)
				local shown = shownAt(s, below, t)
				for _, part in ipairs(s.throw.PARTS) do
					local off = s.kit.angleBetween(
						toCFrame(s, shown[part]),
						toCFrame(s, s.sample.fullPose(expected[part]))
					)
					assert(off < 0.1, string.format("%s %s %s off %.2f", start, label, part, off))
				end
			end
			same(0, below, "start")
			same(-1, below, "before")
			same(0 / 0, below, "NaN")
			same(markers.Windup, keyframes[2].poses, "wind-up")
			same(markers.Release, keyframes[3].poses, "release")
			same(markers.End, below, "end")
			same(9, below, "after")
		end
		for _, t in ipairs({ 0.05, 0.17, 0.4 }) do
			local a, b = s.throw.sample(t), s.throw.sample(t)
			eq(#a, 8, "every part")
			for index, sample in ipairs(a) do
				for _, field in ipairs(s.sample.FIELDS) do
					eq(sample[field], b[index][field], "same input, same pose")
				end
			end
		end
	end
)

case("blended starts at the shown pose, is on the throw after BLEND and keeps the clock running", function(s)
	local below, from = startPose(s, "Human"), startPose(s, "Orc")
	local function shown(t: number, shownFor: number): { [string]: any }
		local out = {}
		for _, sample in ipairs(s.throw.blended(t, from, shownFor)) do
			out[sample.part] = s.ranged.resolve(sample, 1, below[sample.part])
		end
		return out
	end
	local function near(a: any, b: any, label: string)
		for part in pairs(a) do
			assert(s.kit.angleBetween(toCFrame(s, a[part]), toCFrame(s, b[part])) < 0.1, label .. " " .. part)
		end
	end
	local windup = s.throw.markers().Windup
	near(shown(windup, 0), from, "first frame")
	near(shown(windup, 0 / 0), from, "NaN")
	near(
		shown(windup + s.throw.BLEND, s.throw.BLEND),
		shownAt(s, below, windup + s.throw.BLEND),
		"blended in"
	)
	near(shown(9, 0.05), fading(s, from, below, 0.05 / s.throw.BLEND), "a neutral end is the pose below")
end)

case(
	"handle and joints stay inside the turn limits per 1/60 s from every start, also in a fade and a late start",
	function(s)
		local markers = s.throw.markers()
		local failures: { string } = {}
		local function check(poses: { any }, name: string)
			for _, text in ipairs(turnProblems(s, poses, name)) do
				table.insert(failures, text)
			end
		end
		for _, start in ipairs(STARTS) do
			local below = startPose(s, start)
			local whole = {}
			for k = 0, math.ceil(markers.End * 60) + 1 do
				whole[k + 1] = shownAt(s, below, k / 60)
			end
			check(whole, start)
			for _, t in ipairs({ markers.Windup, markers.Release }) do
				local back = {}
				for k = 0, math.ceil(s.throw.FADE_OUT * 60) do
					back[k + 1] =
						fading(s, shownAt(s, below, t), below, math.min(1, k / 60 / s.throw.FADE_OUT))
				end
				check(back, start .. " fade")
			end
			-- Other players: from the pose below into the wind-up, while the clock of the throw runs.
			local late = {}
			for k = 0, math.ceil(s.throw.BLEND * 60) do
				local pose = shownAt(s, below, markers.Windup + k / 60)
				late[k + 1] = fading(s, below, pose, math.min(1, k / 60 / s.throw.BLEND))
			end
			check(late, start .. " late")
		end
		eq(table.concat(failures, "; "), "", "failures")
		-- Control: the same keys in a quarter of the time are too fast.
		local below, fast = startPose(s, "Human"), {}
		for k = 0, 5 do
			fast[k + 1] = shownAt(s, below, k * 4 / 60)
		end
		assert(#turnProblems(s, fast, "fast") > 0, "control")
	end
)

case("model: the spear clears ground, head and body on the raise, the strike and every fade", function(s)
	local problems = clearanceProblems(s)
	eq(table.concat(problems, "; "), "", "failures")
	-- Control: the same wind-up with a folded elbow brings the spear to the head and too close to the body.
	local bad = copyOf(s.throw.throw.keyframes)
	bad[2].poses.RightLowerArm.rx = 130
	local text = table.concat(clearanceProblems(s, bad), "; ")
	assert(string.find(text, "Human strike 0 body", 1, true), "control: a folded elbow is rejected")
end)

case(
	"model: hands and forearms stay off torso and head until End, also over an idle pose without a guard",
	function(s)
		local markers = s.throw.markers()
		local failures: { string } = {}
		local function sweep(name: string, below: { [string]: any }, scale: { number }, first: number)
			for _, side in ipairs({ "Right", "Left" }) do
				local floor = math.min(LIMIT.arm, armDistance(s, below, scale, side)) - LIMIT.epsilon
				for k = first, math.ceil(markers.End * 120) do
					local distance = armDistance(s, shownAt(s, below, k / 120), scale, side)
					if not (distance >= floor) then
						table.insert(
							failures,
							string.format("%s %s %d %.3f/%.3f", name, side, k, distance, floor)
						)
					end
				end
			end
		end
		eachBody(s, function(_, below, scale, name)
			sweep(name, below, scale, 0)
		end)
		-- The guard goes with the Tool, so the follow-through ends over the arms of the Animator (here: hanging).
		local rest = {}
		for _, part in ipairs(s.throw.PARTS) do
			rest[part] = s.sample.fullPose({})
		end
		sweep("rest", rest, s.kit.DEFAULT_SCALE, math.ceil(markers.Release * 120))
		eq(table.concat(failures, "; "), "", "failures")
	end
)

case(
	"model: overhand throw: fist above the shoulder, 1.2 studs forward to the release, shaft level and ahead",
	function(s)
		local markers = s.throw.markers()
		for _, scale in ipairs({ s.kit.DEFAULT_SCALE, s.kit.ORC_SCALE }) do
			local below = startPose(s, "Neutral")
			local function at(t: number): (any, number)
				local f = bodyOf(s, shownAt(s, below, t), scale)
				return f, s.model.point(f.upper, { scale[1], 0.563 * scale[2], 0 })[2]
			end
			local windup, shoulder = at(markers.Windup)
			local release, releaseShoulder = at(markers.Release)
			assert(windup.RightHand.p[2] > shoulder + 0.5, "fist above the shoulder at the wind-up")
			assert(release.RightHand.p[2] > releaseShoulder, "and still at the release")
			assert(windup.RightHand.p[3] - release.RightHand.p[3] >= 1.2, "the fist moves forward")
			for i = 0, 8 do
				local f = at(markers.Windup + (markers.Release - markers.Windup) * i / 8)
				local x, y, z = -f.handle.R[1][3], -f.handle.R[2][3], -f.handle.R[3][3]
				local elevation, azimuth = math.deg(math.asin(y)), math.deg(math.atan2(x, -z))
				assert(
					math.abs(elevation) <= 25 and math.abs(azimuth) <= 20,
					string.format("shaft %.1f up, %.1f aside at step %d", elevation, azimuth, i)
				)
			end
		end
	end
)

return cases
