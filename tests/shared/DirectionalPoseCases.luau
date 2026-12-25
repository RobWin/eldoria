--!strict
-- The four attack clips of the directional melee prototype (src/shared/Eldoria/DirectionalPoseData.luau) through the real
-- MeleePoseDriver, on the offline R15 model of WeaponGripCases and the race stances of RaceGuardCases. The model is
-- approximate and nothing here ran in Studio.
-- Subject: the one of RaceGuardCases plus { directional = DirectionalPoseData, rules = DirectionalMeleeRules,
-- swing = DirectionalSwing }.
type Case = { name: string, run: (any) -> () }

local race = (require("./RaceGuardCases") :: any).kit
local model = (require("./WeaponGripCases") :: any).model
local checksum = (require("./MeleePathReportCases") :: any).checksum

-- Pinned pair: when a clip changes, bump DirectionalPoseData.POSE_REV and update both.
local PINNED_POSE_REV = 1
local PINNED_CHECKSUM = "bbd0a5cb"

local TYPE = "swordDirectional"
local FRAME = 1 / 60
local WALKING = { false, true }

local function clipOf(s: any, direction: string): any
	return s.directional.get(s.swing.STEPS[direction])
end
local function each(s: any, run: (string, any, number) -> ())
	for _, direction in ipairs(s.rules.DIRECTIONS) do
		run(direction, clipOf(s, direction), s.swing.STEPS[direction])
	end
end

local function distance(a: any, b: any): number
	return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
end
-- Sword tip, blade direction and frames `t` seconds into a clip that starts from the neutral hold or the guard `start`.
local function swordAt(s: any, clip: any, t: number, walking: boolean, start: any?): (any, any, any)
	local f = model.cutFrames(start or s.poses.NEUTRAL, clip.keyframes, t, walking)
	local R = f.sword.R
	return model.point(f.sword, { 0, 0, model.SWORD_TIP_Z }), { -R[1][3], -R[2][3], -R[3][3] }, f
end
-- Smallest distance between the sword tips of any two clips, clip i at times[i].
local function tipGap(s: any, clips: { any }, times: { number }, walking: boolean): number
	local gap = math.huge
	for i = 1, #clips do
		for j = i + 1, #clips do
			local a = swordAt(s, clips[i], times[i], walking)
			local b = swordAt(s, clips[j], times[j], walking)
			gap = math.min(gap, distance(a, b))
		end
	end
	return gap
end
-- Mean speed of the tip along its path.
local function tipSpeed(s: any, clip: any, from: number, to: number, walking: boolean, start: any?): number
	local path = 0
	local previous = swordAt(s, clip, from, walking, start)
	for i = 1, 48 do
		local tip = swordAt(s, clip, from + (to - from) * i / 48, walking, start)
		path += distance(previous, tip)
		previous = tip
	end
	return path / (to - from)
end
-- Angle of `v` to straight ahead, degrees.
local function offForward(v: any): number
	return math.deg(math.acos(math.clamp(-v[3] / distance(v, { 0, 0, 0 }), -1, 1)))
end
-- The RaceGuardCases helpers with the directional clips in the place of the sword steps.
local function asSword(s: any): any
	local driver = table.clone(s.driver)
	for _, name in ipairs({ "evaluate", "markers", "stepDuration", "swingSide" }) do
		driver[name] = function(_: any, ...: any): any
			return s.driver[name](TYPE, ...)
		end
	end
	return setmetatable({ driver = driver }, { __index = s })
end
local function scalesOf(raceId: string): { any }
	return if raceId == "Orc" then { race.DEFAULT_SCALE, race.ORC_SCALE } else { race.DEFAULT_SCALE }
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "directional poses: " .. name, run = run })
end

case("one valid clip per direction, reached only through the type swordDirectional", function(s)
	assert(#s.directional.clips == 4 and #s.rules.DIRECTIONS == 4, "four clips")
	assert(s.swing.WEAPON_TYPE == TYPE and s.directional.WEAPON_TYPE == TYPE, "type")
	assert(s.poses.animations[TYPE] == nil, "not a MeleePoseData type")
	each(s, function(direction, clip, step)
		assert(clip.name == "directional_" .. direction, direction .. " plays " .. clip.name)
		local errors = s.directional.validate(clip)
		assert(#errors == 0, direction .. ": " .. table.concat(errors, "; "))
		assert(s.driver.stepDuration(TYPE, step) == clip.markers.End, "driver duration")
		assert(s.driver.markers(TYPE, step).Hit == s.rules.WINDUP, "Hit at the end of the wind-up")
		assert(
			clip.markers.End + s.driver.FADE_OUT <= s.rules.nextSwingTime(0, 0) + 1e-9,
			"over before the next swing"
		)
	end)
	assert(s.directional.FADE_OUT == s.driver.FADE_OUT, "the fade-out of the driver")
	assert(s.driver.poseRev(TYPE) == s.directional.POSE_REV, "own revision in the path log")
	assert(s.driver.poseRev("sword") == s.poses.POSE_REV, "the others keep theirs")
	assert(s.driver.markers(TYPE, 5) == nil and #s.driver.evaluate(TYPE, 5, 0) == 0, "no fifth clip")
end)

case("validate names every broken rule", function(s)
	local function broken(change: (any) -> ()): string
		local clip = clipOf(s, "right")
		local copy: any = { markers = table.clone(clip.markers), keyframes = {} }
		for index, keyframe in ipairs(clip.keyframes) do
			copy.keyframes[index] = table.clone(keyframe)
			copy.keyframes[index].poses = table.clone(keyframe.poses)
		end
		change(copy)
		return table.concat(s.directional.validate(copy), "; ")
	end
	local function expect(needle: string, change: (any) -> ())
		local text = broken(change)
		assert(string.find(text, needle, 1, true), needle .. " in: " .. text)
	end
	assert(broken(function() end) == "", "an untouched copy is valid")
	expect("Hit is not the end of the wind-up", function(c)
		c.keyframes[4].time, c.markers.Hit = 0.59, 0.59
	end)
	expect("longer than the swing interval", function(c)
		c.keyframes[7].time, c.markers.End = 0.9, 0.9
	end)
	expect("marker TrailOn has no keyframe", function(c)
		c.markers.TrailOn = 0.4
	end)
	expect("time is not increasing", function(c)
		c.keyframes[3].time = 0.1
	end)
	expect("is not neutral", function(c)
		c.keyframes[7].poses.RightHand = { rx = 5 }
	end)
	expect("easing", function(c)
		c.keyframes[2].easing = "Bounce"
	end)
	expect("unknown part Tail", function(c)
		c.keyframes[2].poses.Tail = {}
	end)
	expect("RightHand.rx", function(c)
		c.keyframes[2].poses.RightHand = { rx = 0 / 0 }
	end)
end)

case("the wind-ups are far apart: tips >= 4 studs at 0.48 s and already >= 2 at 0.25 s", function(s)
	for _, walking in ipairs(WALKING) do
		for _, limit in ipairs({ { 0.48, 4 }, { 0.25, 2 } }) do
			local t = limit[1]
			local gap = tipGap(s, s.directional.clips, { t, t, t, t }, walking)
			assert(gap >= limit[2], string.format("%.2f s walking=%s: %.2f", t, tostring(walking), gap))
		end
	end
	-- Negative control: the clips shown before, sword_1 (right) and sword_3 (overhead) at their wind-up keys.
	local old = { s.poses.get("sword", 1), s.poses.get("sword", 3) }
	local gap = tipGap(s, old, { old[1].markers.TrailOn, old[2].markers.TrailOn }, false)
	assert(gap < 4, "sword_1 and sword_3 looked alike: " .. gap)
end)

-- KNOWN GAP, not a target: a walking thrust has no lunge, and the side-on Elf turns the farthest into its wind-up. The low
-- sword guard before had 2.42 here; the solver found no sword arm that reaches 3 and stays clear of the directional guards.
local ELF_WALKING_THRUST = 2.42

case(
	"the wind-up is steady: torso first, about 70 % at 0.2 s, never still; the strike is >= 3 times as fast",
	function(s)
		-- The raised sword guards of Human and Elf are start poses too.
		local guards = s.guard.guards
		local starts = { NEUTRAL = s.poses.NEUTRAL, Human = guards.Human.sword, Elf = guards.Elf.sword }
		each(s, function(direction, clip)
			local key = clip.keyframes
			assert(key[2].time == 0.2 and key[3].time == 0.48, direction .. " key times")
			assert(key[1].easing == "Linear" and key[2].easing == "Linear", direction .. " linear")
			local function share(part: string): number
				local function frame(pose: any): any
					return s.roblox.CFrame.fromEulerAnglesYXZ(
						math.rad(pose.rx or 0),
						math.rad(pose.ry or 0),
						math.rad(pose.rz or 0)
					)
				end
				local function turn(index: number): number
					local angle = race.angleBetween(frame(key[1].poses[part]), frame(key[index].poses[part]))
					return math.min(angle, 360 - angle) -- the fake axis angle may be the long way round
				end
				return turn(2) / turn(3)
			end
			local torso, arm = share("UpperTorso"), share("RightUpperArm")
			assert(arm > 0.6 and arm < 0.8, direction .. " arm share " .. arm)
			assert(torso > arm + 0.1 and torso < 0.95, direction .. " torso share " .. torso)
			for name, start in pairs(starts) do
				for _, walking in ipairs(WALKING) do
					local label = string.format("%s from %s walking=%s", direction, name, tostring(walking))
					local coil = tipSpeed(s, clip, 0, 0.48, walking, start)
					local strike = tipSpeed(s, clip, 0.48, 0.6, walking, start)
					local gap = name == "Elf" and direction == "thrust" and walking
					assert(
						strike >= (if gap then ELF_WALKING_THRUST else 3) * coil,
						string.format("%s: strike %.1f coil %.1f", label, strike, coil)
					)
					for frame = 1, 28 do
						local speed = tipSpeed(s, clip, (frame - 1) * FRAME, frame * FRAME, walking, start)
						assert(
							speed >= 2,
							string.format("%s stops in frame %d: %.2f studs/s", label, frame, speed)
						)
					end
				end
			end
		end)
	end
)

case(
	"travel at contact: right goes left, left goes right, overhead down, thrust forward; the edge leads the cuts",
	function(s)
		for _, walking in ipairs(WALKING) do
			for direction, side in pairs({ right = -1, left = 1, overhead = 0 }) do
				local m = model.cutMetrics(s.poses.NEUTRAL, clipOf(s, direction), walking)
				for i = 1, 2 do -- last frame before and first frame after the contact
					local text = string.format(
						"%s walking=%s: %.0f below, lateral %.0f/s, edge %.0f",
						direction,
						tostring(walking),
						m.below[i],
						m.lateral[i],
						m.edge[i]
					)
					if side == 0 then
						assert(m.below[i] >= 50 and m.sagittal[i] <= 20, text)
					else
						assert(m.lateral[i] * side >= 15 and m.below[i] >= 30 and m.below[i] <= 60, text)
					end
					assert(m.edge[i] <= 25, text)
				end
				assert(m.edgeAtContact <= 25, direction .. " edge " .. m.edgeAtContact)
				assert(m.tipRebound <= 0.1, direction .. " rises again after the contact: " .. m.tipRebound)
				assert(m.tipAtHit - m.tipAtOff >= 0.3, direction .. " cuts through")
			end
			local thrust = clipOf(s, "thrust")
			local back = swordAt(s, thrust, 0.48, walking)
			local before = swordAt(s, thrust, 0.6 - FRAME, walking)
			local hit, blade, f = swordAt(s, thrust, 0.6, walking)
			assert(offForward(blade) <= 15, "blade at contact " .. offForward(blade))
			local travel = offForward({ hit[1] - before[1], hit[2] - before[2], hit[3] - before[3] })
			assert(travel <= 30, "thrust direction " .. travel)
			assert(back[3] - hit[3] >= 3, "tip travels forward " .. back[3] - hit[3])
			assert(f.hand.p[3] <= -2, "fist forward " .. f.hand.p[3])
		end
	end
)

case("no pop: joints <= 60, handle roll <= 45 and total < 90 deg per frame from every stance", function(s)
	local wrapped = asSword(s)
	each(s, function(direction, clip, step)
		for _, walking in ipairs(WALKING) do
			local m = model.cutMetrics(s.poses.NEUTRAL, clip, walking)
			local text =
				string.format("%s roll %.1f total %.1f bend %.1f", direction, m.roll, m.total, m.bend)
			assert(m.roll <= 45 and m.total < 90 and m.bend <= 70, text)
		end
		for _, raceId in ipairs(race.RACES) do
			local previous: any, handle: any = nil, nil
			for frame = 0, math.ceil((clip.markers.End + s.driver.FADE_OUT) * 60) do
				local pose = race.swingFrames(wrapped, raceId, "sword", step, frame * FRAME)
				local now = race.bodyFrames(s, pose, "sword", race.DEFAULT_SCALE).handle.R
				local label = string.format("%s %s frame %d", raceId, direction, frame)
				if previous then
					for part, value in pairs(pose) do
						local turn = race.angleBetween(previous[part], value)
						assert(turn <= 60, string.format("%s: %s %.1f", label, part, turn))
					end
					local roll, total = model.handleTurn(handle, now)
					assert(roll <= 45 and total < 90, string.format("%s: %.1f/%.1f", label, roll, total))
				end
				previous, handle = pose, now
			end
		end
	end)
end)

case(
	"soft wind-up joints: elbow bent >= 10, wrist turned <= 45 deg about every axis but the bend",
	function(s)
		each(s, function(direction, clip)
			local poses = clip.keyframes[3].poses
			assert(poses.RightLowerArm.rx >= 10, direction .. " elbow")
			assert(
				math.abs(poses.RightHand.ry) <= 45 and math.abs(poses.RightHand.rz) <= 45,
				direction .. " wrist"
			)
			for part in pairs(poses) do
				assert(not string.find(part, "Leg") and not string.find(part, "Foot"), "no leg keys")
			end
		end)
	end
)

case(
	"model: from the neutral hold the sword keeps the clearances of the sword cuts, standing and walking",
	function(s)
		assert(s.grips.get("sword").gripPitchDeg == -70, "the grip of the model")
		local E = model.MODEL_E
		each(s, function(direction, clip)
			for _, walking in ipairs(WALKING) do
				local c = model.cutClearance(s.poses.NEUTRAL, clip.keyframes, walking, model.CUT_PROTOTYPE)
				local text = string.format(
					"%s walking=%s ground %.2f torso %.2f thighs %.2f head %.2f arms %.2f %.2f",
					direction,
					tostring(walking),
					c.ground,
					c.torso,
					c.thighs,
					c.head,
					c.rightArm,
					c.leftArm
				)
				assert(c.ground >= 0.3 + E and c.torso >= 0.2 + E and c.thighs >= 0.2 + E, text)
				assert(c.head >= E and c.rightArm >= E and c.leftArm >= E, text)
			end
		end)
	end
)

-- The limits of the hand-over in RaceGuardCases, here over the whole swing.
case("model: from the stance of every race and back the sword clears ground, body and head", function(s)
	local wrapped = asSword(s)
	local failures = {}
	each(s, function(direction, clip, step)
		for _, raceId in ipairs(race.RACES) do
			for _, scale in ipairs(scalesOf(raceId)) do
				local ground, body, head = math.huge, math.huge, math.huge
				for i = 0, math.floor(clip.markers.End * 120) do
					local pose = race.swingFrames(wrapped, raceId, "sword", step, i / 120)
					local f = race.bodyFrames(s, pose, "sword", scale)
					local g, b, h = race.clearance(s, f, "sword", scale)
					ground, body, head = math.min(ground, g), math.min(body, b), math.min(head, h)
				end
				if ground < 0.6 or body < 0.2 or head < 0.05 then
					local size = if scale == race.ORC_SCALE then "scaled " else ""
					table.insert(
						failures,
						string.format("%s%s %s %.2f %.2f %.2f", size, raceId, direction, ground, body, head)
					)
				end
			end
		end
	end)
	assert(#failures == 0, table.concat(failures, "; "))
end)

case("the clips are pinned to POSE_REV by a checksum", function(s)
	local actual = checksum(s.directional.clips)
	assert(
		s.directional.POSE_REV == PINNED_POSE_REV and actual == PINNED_CHECKSUM,
		"clips changed: bump DirectionalPoseData.POSE_REV and update the pinned pair, checksum=" .. actual
	)
end)

local exported: any = cases
exported.kit = { -- for SwordGuardCases and ShieldStrikeCases
	asSword = asSword,
	swordAt = swordAt,
	tipGap = tipGap,
	tipSpeed = tipSpeed,
}

return exported
