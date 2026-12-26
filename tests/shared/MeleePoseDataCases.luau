--!strict
-- Tests for src/shared/Eldoria/MeleePoseData.luau (pure pose data, validate, sample) against the real
-- MeleeAnimations config, and for src/shared/Eldoria/TrailMarkers.luau (trail marker state machine).
-- subject = { poses = MeleePoseData, animations = MeleeAnimations, trail = TrailMarkers }
type Case = { name: string, run: (any) -> () }

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = deepCopy(v)
	end
	return copy
end

-- Valid animation for sword step 1 (copy, safe to break).
local function sword1(s: any): any
	return deepCopy(s.poses.get("sword", 1))
end

local function validateSword1(s: any, data: any, hitDelay: number?, duration: number?): { string }
	local step = s.animations.weapons.sword.steps[1]
	return s.poses.validate("sword", 1, data, hitDelay or step.hitDelay, duration or step.duration)
end

local function hasError(errors: { string }, needle: string): boolean
	for _, message in ipairs(errors) do
		if string.find(message, needle, 1, true) then
			return true
		end
	end
	return false
end

local cases: { Case } = {
	{
		name = "meleeposes every animation validates against the real MeleeAnimations config",
		run = function(s)
			-- Expected steps per weapon type (one line per weapon: parallel weapon branches merge line by line).
			local expected: { [string]: number } = {
				sword = 3,
				axe = 2,
				hammer = 2,
				dagger = 3,
				staff = 1,
				spear = 3,
				axe2h = 2,
				hammer2h = 2,
				spear2h = 3,
				sword2h = 3,
			}
			local counts: { [string]: number } = {}
			for weaponType, weapon in pairs(s.animations.weapons) do
				counts[weaponType] = 0
				for index, step in ipairs(weapon.steps) do
					local data = s.poses.get(weaponType, index)
					assert(data, "pose data exists for " .. weaponType .. " " .. index)
					local errors = s.poses.validate(weaponType, index, data, step.hitDelay, step.duration)
					assert(#errors == 0, table.concat(errors, "; "))
					assert(step.animationId == "", "MeleeAnimations ids stay empty until the user publishes")
					counts[weaponType] += 1
				end
				assert(
					#s.poses.animations[weaponType] == counts[weaponType],
					weaponType .. ": pose data has no extra steps"
				)
			end
			for weaponType, n in pairs(expected) do
				assert(
					counts[weaponType] == n,
					string.format("%s %d steps, got %s", weaponType, n, tostring(counts[weaponType]))
				)
			end
			for weaponType in pairs(counts) do
				assert(expected[weaponType] ~= nil, "unexpected weapon type " .. weaponType)
			end
			for weaponType in pairs(s.poses.animations) do
				assert(
					s.animations.weapons[weaponType] ~= nil,
					weaponType .. " pose data has a MeleeAnimations entry"
				)
			end
			assert(s.poses.get("sword", 4) == nil and s.poses.get("pickaxe", 1) == nil, "no extra data")
		end,
	},
	{
		name = "meleeposes timing: Hit equals hitDelay, anticipation and strike windows, neutral ends",
		run = function(s)
			for weaponType, weapon in pairs(s.animations.weapons) do
				for index, step in ipairs(weapon.steps) do
					local data = s.poses.get(weaponType, index)
					local m = data.markers
					local label = weaponType .. " " .. index
					assert(near(m.Hit, step.hitDelay), label .. " Hit == hitDelay")
					assert(
						m.TrailOn >= 0.06 - 1e-9 and m.TrailOn <= 0.09 + 1e-9,
						label .. " anticipation 0.06-0.09"
					)
					local strike = m.Hit - m.TrailOn
					assert(strike >= 0.04 - 1e-9 and strike <= 0.06 + 1e-9, label .. " strike 0.04-0.06")
					local last = data.keyframes[#data.keyframes]
					assert(near(m.End, last.time) and last.time < 0.6, label .. " End on last keyframe < 0.6")
					assert(data.keyframes[1].time == 0, label .. " starts at 0")
					assert(m.Hit < m.TrailOff, label .. " Hit strictly before TrailOff")
				end
			end
		end,
	},
	{
		name = "meleeposes rejects an unknown part name",
		run = function(s)
			local data = sword1(s)
			data.keyframes[2].poses.RightArm = { rx = 10 } -- R6 name, not R15
			assert(hasError(validateSword1(s, data), "unknown R15 part name RightArm"), "bad part flagged")
		end,
	},
	{
		name = "meleeposes rejects non-monotonic keyframe times",
		run = function(s)
			local data = sword1(s)
			data.keyframes[3].time = data.keyframes[2].time
			assert(hasError(validateSword1(s, data), "not strictly increasing"), "equal time flagged")
			local swapped = sword1(s)
			swapped.keyframes[2].time, swapped.keyframes[3].time =
				swapped.keyframes[3].time, swapped.keyframes[2].time
			assert(hasError(validateSword1(s, swapped), "not strictly increasing"), "reversed flagged")
		end,
	},
	{
		name = "meleeposes rejects a marker without a keyframe at its time",
		run = function(s)
			local data = sword1(s)
			data.markers.TrailOff = data.markers.TrailOff + 0.01
			assert(hasError(validateSword1(s, data), "marker TrailOff"), "missing marker keyframe flagged")
			local noMarker = sword1(s)
			noMarker.markers.TrailOn = nil
			assert(hasError(validateSword1(s, noMarker), "marker TrailOn missing"), "absent marker flagged")
		end,
	},
	{
		name = "meleeposes rejects Hit different from hitDelay",
		run = function(s)
			local data = sword1(s)
			assert(
				hasError(validateSword1(s, data, 0.13), "must equal hitDelay"),
				"hitDelay mismatch flagged"
			)
			assert(#validateSword1(s, data, 0.12 + 1e-7) == 0, "within 1e-6 accepted")
		end,
	},
	{
		name = "meleeposes rejects animations longer than the duration or the cooldown",
		run = function(s)
			local data = sword1(s)
			assert(hasError(validateSword1(s, data, nil, 0.4), "longer than duration"), "duration too short")
			local long = sword1(s)
			local last = long.keyframes[#long.keyframes]
			last.time = 0.62
			long.markers.End = 0.62
			local errors = validateSword1(s, long, nil, 0.7)
			assert(hasError(errors, "must be < 0.60"), "last keyframe >= 0.6 flagged")
			assert(hasError(errors, "duration 0.7"), "duration >= 0.6 flagged")
		end,
	},
	{
		name = "meleeposes rejects marker order, non-finite numbers, bad easing and non-neutral ends",
		run = function(s)
			local order = sword1(s)
			order.markers.TrailOn = order.markers.TrailOff -- keyframe exists there, but after Hit
			assert(hasError(validateSword1(s, order), "TrailOn <= Hit"), "order flagged")
			local nan = sword1(s)
			nan.keyframes[2].poses.UpperTorso.ry = 0 / 0
			assert(hasError(validateSword1(s, nan), "UpperTorso.ry is not a finite number"), "NaN flagged")
			for _, style in ipairs({ "Quad", "Elastic", "Bounce", "Constant", "Cubic" }) do
				local easing = sword1(s)
				easing.keyframes[2].easing = style
				assert(
					hasError(validateSword1(s, easing), "easing " .. style .. " is not supported"),
					style .. " rejected"
				)
			end
			for _, style in ipairs({ "Linear", "CubicV2" }) do
				local easing = sword1(s)
				easing.keyframes[2].easing = style
				assert(#validateSword1(s, easing) == 0, style .. " accepted")
			end
			local ends = sword1(s)
			ends.keyframes[#ends.keyframes].poses.UpperTorso = { ry = 5 }
			assert(
				hasError(validateSword1(s, ends), "UpperTorso.ry is not the neutral value"),
				"end pose flagged"
			)
			local missing = sword1(s)
			missing.keyframes[1].poses.Head = nil
			assert(
				hasError(validateSword1(s, missing), "keyframe 1 must key Head"),
				"first keyframe incomplete"
			)
		end,
	},
	{
		name = "meleeposes rejects End before the last keyframe, a non-zero first keyframe and Hit == TrailOff",
		run = function(s)
			local early = sword1(s)
			early.markers.End = early.markers.TrailOff -- a keyframe exists there, but it is not the last one
			assert(
				hasError(validateSword1(s, early), "must equal the last keyframe time"),
				"End before the last keyframe flagged"
			)
			local late = sword1(s)
			late.keyframes[1].time = 0.01
			assert(
				hasError(validateSword1(s, late), "first keyframe time 0.010 must be 0"),
				"first time flagged"
			)
			local same = sword1(s)
			same.markers.TrailOff = same.markers.Hit
			assert(
				hasError(validateSword1(s, same), "Hit must be strictly before TrailOff"),
				"Hit == TrailOff flagged"
			)
		end,
	},
	{
		name = "meleeposes sample interpolates linearly and clamps outside the range",
		run = function(s)
			local keyframes: { any } = {
				{ time = 0, poses = { UpperTorso = { ry = 0 }, RightUpperArm = { rx = 90 } } },
				{ time = 0.1, poses = { UpperTorso = { ry = 40, z = -0.2 } } },
				{ time = 0.3, poses = { UpperTorso = { ry = 0 }, RightUpperArm = { rx = 30 } } },
			}
			local half = s.poses.sample(keyframes, 0.05)
			assert(near(half.UpperTorso.ry, 20) and near(half.UpperTorso.z, -0.1), "torso halfway")
			-- RightUpperArm is not keyed at 0.1, so it interpolates 0 -> 0.3 directly.
			assert(near(half.RightUpperArm.rx, 80), "arm uses only keyframes that key it")
			assert(near(s.poses.sample(keyframes, 0.1).UpperTorso.ry, 40), "exact at a keyframe")
			assert(near(s.poses.sample(keyframes, -1).RightUpperArm.rx, 90), "clamped before start")
			assert(near(s.poses.sample(keyframes, 5).RightUpperArm.rx, 30), "clamped after end")
			local real = s.poses.get("sword", 1)
			local atHit = s.poses.sample(real.keyframes, real.markers.Hit)
			assert(near(atHit.RightUpperArm.rx, 73.3), "real data sampled at Hit equals the contact keyframe")
		end,
	},
	{
		name = "meleeposes conventions: YXZ order, R15 hierarchy and neutral expansion",
		run = function(s)
			assert(s.poses.EULER_ORDER == "YXZ", "documented Euler order")
			local parent = s.poses.PARENT
			assert(parent.HumanoidRootPart == "" and parent.LowerTorso == "HumanoidRootPart", "root chain")
			assert(parent.RightHand == "RightLowerArm" and parent.RightUpperArm == "UpperTorso", "arm chain")
			assert(parent.LeftFoot == "LeftLowerLeg" and parent.LeftUpperLeg == "LowerTorso", "leg chain")
			local data = s.poses.get("axe", 2)
			local first = data.keyframes[1]
			assert(
				first.poses.RightUpperArm.rx == 79,
				"neutral expanded from NEUTRAL (measured toolnone hold)"
			)
			assert(first.poses.RightLowerArm.rx == 13, "neutral elbow from NEUTRAL")
			assert(
				first.poses.UpperTorso ~= nil and first.poses.UpperTorso.ry == nil,
				"rest parts keyed at zero"
			)
		end,
	},
	{
		name = "sword export markers keep authored hit and recovery timings",
		run = function(s)
			local timing = {}
			local markers = s.poses.get("sword", 1).markers
			for _, alias in ipairs(s.trail.EXPORT_ALIASES) do
				assert(timing[alias.name] == nil and markers[alias.at] ~= nil)
				timing[alias.name] = markers[alias.at]
			end
			assert(timing.TrailStart == markers.TrailOn)
			assert(timing.HitStart == markers.Hit and timing.HitEnd == markers.TrailOff)
			assert(timing.TrailEnd == markers.TrailOff and timing.RecoveryEnd == markers.End)
			assert(timing.ComboWindowOpen < timing.ComboWindowClose)
			assert(s.trail.next(false, "TrailStart") and not s.trail.next(true, "TrailEnd"))
			assert(not s.trail.next(true, "RecoveryEnd"))
			assert(not s.trail.next(false, "HitStart") and s.trail.next(true, "HitEnd"))
		end,
	},
	{
		name = "trailmarkers TrailOn and Hit switch on, Hit idempotent",
		run = function(s)
			local t = s.trail
			assert(t.next(false, "TrailOn") == true, "TrailOn on")
			assert(t.next(true, "Hit") == true, "Hit keeps it on")
			assert(t.next(false, "Hit") == true, "Hit alone (old sequence) switches on")
		end,
	},
	{
		name = "trailmarkers TrailOff, End and Stopped switch off; unknown events keep state",
		run = function(s)
			local t = s.trail
			for _, event in ipairs({ "TrailOff", "End", "Stopped" }) do
				assert(t.next(true, event) == false, event .. " off")
				assert(t.next(false, event) == false, event .. " stays off")
			end
			assert(
				t.next(true, "Footstep") == true and t.next(false, "Footstep") == false,
				"unknown unchanged"
			)
		end,
	},
	{
		name = "trailmarkers sequences: new data, old Hit/End data and a mid-swing stop",
		run = function(s)
			local t = s.trail
			local function run(events: { string }): { boolean }
				local state = false
				local seen = {}
				for _, event in ipairs(events) do
					state = t.next(state, event)
					table.insert(seen, state)
				end
				return seen
			end
			local new = run({ "TrailOn", "Hit", "TrailOff", "End" })
			assert(new[1] and new[2] and not new[3] and not new[4], "on from TrailOn to TrailOff")
			local old = run({ "Hit", "End" })
			assert(old[1] and not old[2], "old sequence: on at Hit, off at End")
			local stopped = run({ "TrailOn", "Stopped", "Hit" })
			assert(
				stopped[1] and not stopped[2] and stopped[3],
				"stop clears; a later Hit (next play) re-enables"
			)
			assert(
				#t.MARKERS == 7 and table.find(t.MARKERS, "TrailOn") and table.find(t.MARKERS, "End"),
				"markers"
			)
		end,
	},
}

return cases
