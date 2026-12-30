--!strict
-- Tests for the bow pose: RangedPoseData (validation), RangedPose (state machine, sampler) and PoseSample (maths shared
-- with MeleePoseDriver). Offline numbers only: nothing here was seen in Studio. The client: BowClientCases.
-- Hand/string positions and body clearance are checked in WeaponGripCases (bow block).
-- subject = { pose = RangedPose, data = RangedPoseData, sample = PoseSample, driver = MeleePoseDriver,
--             melee = MeleePoseData, CFrame (Lune's Roblox datatype), read = fs.readFile }
type Case = { name: string, run: (any) -> () }

local FIELDS = { "rx", "ry", "rz", "x", "y", "z" }
local GUARD = 60 -- degrees per frame at 60 fps, as MeleeDriverCases
local DT = 1 / 60

local function near(a: number, b: number, tolerance: number?): boolean
	return math.abs(a - b) <= (tolerance or 1e-6)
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

local function byPart(samples: { any }): { [string]: any }
	local map = {}
	for _, sample in ipairs(samples) do
		map[sample.part] = sample
	end
	return map
end

local function hasError(errors: { string }, needle: string): boolean
	for _, message in ipairs(errors) do
		if string.find(message, needle, 1, true) then
			return true
		end
	end
	return false
end

-- Same composition as MeleeAnimator.poseCFrame.
local function toCFrame(s: any, pose: any): any
	return s.CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0)
		* s.CFrame.fromEulerAnglesYXZ(math.rad(pose.rx or 0), math.rad(pose.ry or 0), math.rad(pose.rz or 0))
end

local function turn(a: any, b: any): number
	local d = a:Inverse() * b
	local trace = d.RightVector.X + d.UpVector.Y - d.LookVector.Z
	return math.deg(math.acos(math.clamp((trace - 1) / 2, -1, 1)))
end

-- What the character shows for a result: below:Lerp(target, weight) with the neutral hold as the pose below.
local function shown(s: any, result: any): { [string]: any }
	local samples = byPart(result.samples)
	local poses = {}
	for _, part in ipairs(s.data.partsUsed(s.data.get("bow"))) do
		local below = toCFrame(s, s.melee.NEUTRAL[part] or {})
		local sample = samples[part]
		if sample then
			local target = toCFrame(s, sample.from):Lerp(toCFrame(s, sample.to), sample.alpha)
			poses[part] = below:Lerp(target, result.weight)
		else
			poses[part] = below
		end
	end
	return poses
end

local function largestTurn(a: { [string]: any }, b: { [string]: any }): (number, string)
	local worst, where = 0, ""
	for part, cframe in pairs(a) do
		local angle = turn(cframe, b[part])
		if angle > worst then
			worst, where = angle, part
		end
	end
	return worst, where
end

-- The documented client loop: events at frame numbers, settle, snapshot on a state change. Returns the largest
-- turn of any joint between two frames, the visited states and the last result.
local function simulate(
	s: any,
	drawTime: number,
	events: { [number]: { string } },
	frames: number
): (number, { string }, any)
	local pose = s.pose
	local state, pending, startedAt, from = "idle", false, 0, nil
	local visited = { "idle" }
	local previous = shown(s, pose.evaluate("bow", state, 0, drawTime, from))
	local worst = 0
	local result: any = nil
	for frame = 0, frames do
		local now = frame * DT
		local function enter(nextState: string)
			if nextState ~= state then
				from = pose.snapshot(pose.evaluate("bow", state, now - startedAt, drawTime, from))
				state, startedAt = nextState, now
				table.insert(visited, nextState)
			end
		end
		enter(pose.settle("bow", state, now - startedAt, drawTime))
		for _, event in ipairs(events[frame] or {}) do
			local nextState
			nextState, pending = pose.transition(state, pending, event)
			enter(nextState)
		end
		result = pose.evaluate("bow", state, now - startedAt, drawTime, from)
		local current = shown(s, result)
		worst = math.max(worst, (largestTurn(previous, current)))
		previous = current
	end
	return worst, visited, result
end

-- Expected { state, pending } for a not pending and a pending start, written out by hand (not from the module).
local EXPECTED: { [string]: { [string]: { any } } } = {
	idle = {
		press = { "idle", true, "idle", true },
		ack = { "idle", false, "drawing", false },
		release = { "idle", false, "idle", false },
		cancel = { "idle", false, "idle", false },
		expire = { "idle", false, "idle", false },
	},
	drawing = {
		press = { "drawing", false, "drawing", true },
		ack = { "drawing", false, "drawing", true },
		release = { "releasing", false, "releasing", false },
		cancel = { "idle", false, "idle", false },
		expire = { "idle", false, "idle", false },
	},
	holding = {
		press = { "holding", false, "holding", true },
		ack = { "holding", false, "holding", true },
		release = { "releasing", false, "releasing", false },
		cancel = { "idle", false, "idle", false },
		expire = { "idle", false, "idle", false },
	},
	releasing = {
		press = { "releasing", true, "releasing", true },
		ack = { "releasing", false, "drawing", false },
		release = { "releasing", false, "releasing", false },
		cancel = { "idle", false, "idle", false },
		expire = { "releasing", false, "releasing", false },
	},
}

-- FROZEN component numbers { rx, ry, rz } of the draw at fractions 0.25 and 1 (offline tuned keys). Change them only
-- with a deliberate retune.
local BASELINE: { [number]: { [string]: { number } } } = {
	[0.25] = {
		Head = { 0, 4, 0 },
		LeftHand = { 11, -4, 0 },
		LeftLowerArm = { 2, 0, 0 },
		LeftUpperArm = { 36, -41, -42 },
		RightHand = { 1, -0.25, 22 },
		RightLowerArm = { 8, 0, 0 },
		RightUpperArm = { 82, 29, 3 },
		UpperTorso = { 0, -4, 0 },
	},
	[1] = {
		Head = { 0, -51, 0 },
		LeftHand = { -20, 37, -35 },
		LeftLowerArm = { 37, 0, 0 },
		LeftUpperArm = { 36, -138, -78 },
		RightHand = { -23, -0.3, 60.1 },
		RightLowerArm = { 16, 0, 0 },
		RightUpperArm = { 97, 7, -2 },
		UpperTorso = { 0, 51, 0 },
	},
}

local cases: { Case } = {
	{
		name = "rangedpose data: every sequence validates; bow and crossbow only, every other type has none",
		run = function(s)
			local count = 0
			for weaponType, data in pairs(s.data.sequences) do
				count += 1
				local errors = s.data.validate(weaponType, data)
				assert(#errors == 0, table.concat(errors, "; "))
			end
			assert(
				count == 2
					and s.data.get("bow") ~= nil
					and s.data.get("crossbow") ~= nil
					and s.data.get("dagger") == nil,
				"bow and crossbow only"
			)
			for _, weaponType in ipairs({ "bow", "crossbow" }) do
				for _, keyframe in ipairs(s.data.get(weaponType).draw.keyframes) do
					for part in pairs(keyframe.poses) do
						assert(
							not string.find(part, "Leg")
								and not string.find(part, "Foot")
								and part ~= "LowerTorso",
							"the walk cycle keeps " .. part
						)
					end
				end
			end
		end,
	},
	{
		name = "rangedpose data: only the Orc bow has its own full draw; it validates and shares every other key",
		run = function(s)
			local forRace, bow = s.data.forRace, s.data.get("bow")
			local names = {}
			for name, data in pairs(s.data.variants) do
				table.insert(names, name)
				local errors = s.data.validate(name, data)
				assert(#errors == 0, table.concat(errors, "; "))
			end
			assert(table.concat(names, ",") == "bow/Orc", "one variant")
			assert(forRace("bow", "Orc") == "bow/Orc", "Orc")
			for _, race in ipairs({ "Human", "Elf", "Dwarf", "Troll", "" }) do
				assert(forRace("bow", race) == "bow", race .. " shares the bow")
			end
			assert(forRace("bow", nil) == "bow" and forRace("crossbow", "Orc") == "crossbow", "no variant")
			assert(forRace(nil, "Orc") == nil, "no weapon type")
			local orc = s.data.get("bow/Orc")
			assert(orc.release == bow.release and orc.draw.nock == bow.draw.nock, "same recoil and nock")
			for index = 1, 4 do
				assert(orc.draw.keyframes[index] == bow.draw.keyframes[index], "same key " .. index)
			end
			assert(orc.draw.keyframes[5].poses ~= bow.draw.keyframes[5].poses, "own full draw")
			assert(s.pose.strung("bow/Orc", "holding", 0, 1), "string held")
			assert(s.pose.settle("bow/Orc", "releasing", 0.25, 1) == "idle", "recoil ends")
		end,
	},
	{
		name = "rangedpose data validation rejects every broken rule",
		run = function(s)
			local broken: { { any } } = {
				{
					"not strictly increasing",
					function(d)
						d.draw.keyframes[2].time = 0
					end,
				},
				{
					"time is not a finite number",
					function(d)
						d.draw.keyframes[2].time = 0 / 0
					end,
				},
				{
					"RightHand.rx is not a finite number",
					function(d)
						d.draw.keyframes[2].poses.RightHand.rx = math.huge
					end,
				},
				{
					"unknown R15 part name RightArm",
					function(d)
						d.draw.keyframes[2].poses.RightArm = { rx = 1 }
					end,
				},
				{
					"unknown field yaw",
					function(d)
						d.draw.keyframes[2].poses.Head.yaw = 1
					end,
				},
				{
					"LeftUpperArm.ry exceeds 180",
					function(d)
						d.draw.keyframes[3].poses.LeftUpperArm.ry = -181
					end,
				},
				{
					"UpperTorso.z exceeds 1",
					function(d)
						d.draw.keyframes[3].poses.UpperTorso.z = -1.5
					end,
				},
				{
					"easing Elastic is not supported",
					function(d)
						d.draw.keyframes[1].easing = "Elastic"
					end,
				},
				{
					"direction Up is not supported",
					function(d)
						d.draw.keyframes[1].direction = "Up"
					end,
				},
				{
					"hold must be set on the last key",
					function(d)
						d.draw.keyframes[5].hold = nil
					end,
				},
				{
					"hold must be set on the last key",
					function(d)
						d.draw.keyframes[2].hold = true
					end,
				},
				{
					"hold key must be at time 1",
					function(d)
						d.draw.keyframes[5].time = 0.99
					end,
				},
				{
					"is not the neutral value",
					function(d)
						d.draw.keyframes[1].poses.RightUpperArm = { rx = 80 }
					end,
				},
				{
					"draw key 2 does not key Head",
					function(d)
						d.draw.keyframes[2].poses.Head = nil
					end,
				},
				{
					"marker Release must be at time 0",
					function(d)
						d.release.markers.Release = nil
					end,
				},
				{
					"marker Release must be at time 0",
					function(d)
						d.release.markers.Release = 0.07
					end,
				},
				{
					"marker End must equal the last release key",
					function(d)
						d.release.markers.End = 0.2
					end,
				},
				{
					"unknown marker Hit",
					function(d)
						d.release.markers.Hit = 0.07
					end,
				},
				{
					"must be a zero offset",
					function(d)
						d.release.keyframes[1].poses.Head = { ry = 1 }
					end,
				},
				{
					"release is longer than",
					function(d)
						d.release.keyframes[3].time, d.release.markers.End = 0.5, 0.5
					end,
				},
				{
					"first key must be at time 0",
					function(d)
						d.release.keyframes[1].time = 0.01
					end,
				},
				{
					"needs at least two keyframes",
					function(d)
						d.draw.keyframes = { d.draw.keyframes[5] }
					end,
				},
				{
					"needs draw.keyframes",
					function(d)
						d.release = nil
					end,
				},
			}
			for index, entry in ipairs(broken) do
				local data = deepCopy(s.data.get("bow"))
				entry[2](data)
				local errors = s.data.validate("bow", data)
				assert(
					hasError(errors, entry[1]),
					string.format("#%d expected '%s', got: %s", index, entry[1], table.concat(errors, "; "))
				)
			end
			assert(hasError(s.data.validate("bow", nil), "needs draw.keyframes"), "nil data")
		end,
	},
	{
		name = "rangedpose data pop guard: 60 per frame and field at the shortest draw time, slope of the easing included",
		run = function(s)
			assert(s.data.MAX_STEP == GUARD and s.data.FPS == 60 and s.data.MIN_DRAW_TIME == 0.05, "guard")
			-- a quarter of the shortest draw is 0.75 frames: 45 degrees between the first two keys is the limit
			local function withHead(delta: number, easing: string): { string }
				local data = deepCopy(s.data.get("bow"))
				data.draw.keyframes[1].easing = easing
				for _, pose in pairs(data.draw.keyframes[2].poses) do
					for field in pairs(pose) do
						pose[field] = nil
					end
				end
				data.draw.keyframes[2].poses.RightUpperArm.rx = 79
				data.draw.keyframes[2].poses.RightLowerArm.rx = 13
				data.draw.keyframes[2].poses.Head.ry = delta
				return s.data.validate("bow", data)
			end
			assert(not hasError(withHead(45, "Linear"), "key 2 Head.ry moves"), "45 accepted")
			assert(hasError(withHead(46, "Linear"), "key 2 Head.ry moves 61.3 per frame"), "46 rejected")
			assert(not hasError(withHead(15, "CubicV2"), "key 2 Head.ry moves"), "cubic 15 accepted")
			assert(hasError(withHead(16, "CubicV2"), "key 2 Head.ry moves 64.0 per frame"), "cubic slope 3")
			local kick = deepCopy(s.data.get("bow"))
			kick.release.keyframes[2].poses.LeftHand.rx = -85 -- 3 * 85 / 4.2 frames
			assert(hasError(s.data.validate("bow", kick), "release key 2 LeftHand.rx moves 60.7"), "release")
		end,
	},
	{
		name = "rangedpose transitions: total 4x5 table, every state and event, with and without a pending press",
		run = function(s)
			local pose = s.pose
			assert(#pose.STATES == 4 and #pose.EVENTS == 5, "four states, five events")
			local cells = 0
			for _, state in ipairs(pose.STATES) do
				local row = pose.TRANSITIONS[state]
				assert(row, "row " .. state)
				for _, event in ipairs(pose.EVENTS) do
					local label = state .. " x " .. event
					assert(row[event], "cell " .. label)
					cells += 1
					local expected = EXPECTED[state][event]
					local to, pending = pose.transition(state, false, event)
					assert(to == expected[1] and pending == expected[2], label .. " not pending -> " .. to)
					to, pending = pose.transition(state, true, event)
					assert(to == expected[3] and pending == expected[4], label .. " pending -> " .. to)
				end
				for event in pairs(row) do
					assert(table.find(pose.EVENTS, event), "no extra event " .. event)
				end
			end
			assert(cells == 20, "20 cells")
			for state in pairs(pose.TRANSITIONS) do
				assert(table.find(pose.STATES, state), "no extra state " .. state)
			end
			local function after(state: any, wasPending: boolean, event: any): string
				local to, pending = pose.transition(state, wasPending, event)
				return to .. " " .. tostring(pending)
			end
			assert(after("holding", false, "fired") == "holding false", "unknown event changes nothing")
			assert(after("holding", true, nil) == "holding true", "nil event changes nothing")
			assert((pose.transition("nocking", false, "release")) == "idle", "unknown state counts as idle")
			assert((pose.transition(nil, true, "ack")) == "drawing", "nil state counts as idle")
		end,
	},
	{
		name = "rangedpose sequences: a press alone shows nothing, stale acks never leave a stuck draw",
		run = function(s)
			local function run(events: { string }): (string, boolean)
				local state, pending = "idle", false
				for _, event in ipairs(events) do
					state, pending = s.pose.transition(state, pending, event)
				end
				return state, pending
			end
			local state, pending = run({ "press" })
			assert(state == "idle" and pending, "press: idle and pending")
			assert(run({ "press", "ack" }) == "drawing", "accepted")
			assert(run({ "ack" }) == "idle", "ack without a press")
			for _, ending in ipairs({ "release", "cancel", "expire" }) do
				local late, latePending = run({ "press", ending, "ack" })
				assert(late == "idle" and not latePending, "late ack after " .. ending .. " stays idle")
				local again, againPending = run({ "press", "ack", ending, "ack" })
				assert(again ~= "drawing" and not againPending, "duplicate ack after a draw and " .. ending)
			end
			assert(run({ "press", "ack", "release", "press", "release", "ack" }) == "releasing", "given up")
			assert(run({ "press", "ack", "release", "press", "ack" }) == "drawing", "next draw in the recoil")
			assert(run({ "press", "ack", "release", "cancel" }) == "idle", "refused shot ends the recoil")
			assert(run({ "press", "ack", "press", "ack" }) == "drawing", "no restart")
			local result = s.pose.evaluate("bow", "idle", 0.5, 1)
			assert(result.supported and #result.samples == 0 and result.weight == 0, "idle shows nothing")
		end,
	},
	{
		name = "rangedpose settle: drawing -> holding at the draw time, releasing -> idle at End, others stay",
		run = function(s)
			local settle = s.pose.settle
			assert(settle("bow", "drawing", 0.999, 1) == "drawing", "still drawing")
			assert(settle("bow", "drawing", 1, 1) == "holding", "full draw")
			assert(settle("bow", "drawing", 0.05, 0) == "holding", "floored draw time")
			assert(settle("bow", "drawing", 0.049, 0) == "drawing", "not before the floor")
			assert(settle("bow", "holding", 1e6, 1) == "holding", "open-ended hold")
			assert(settle("bow", "releasing", 0.249, 1) == "releasing", "recoil")
			assert(settle("bow", "releasing", 0.25, 1) == "idle", "recoil over")
			assert(settle("bow", "idle", 9, 1) == "idle", "idle")
			assert(settle("bow", "drawing", 0 / 0, 1) == "drawing", "NaN elapsed is 0")
			assert(settle("dagger", "releasing", 0, 1) == "idle", "no data: never stuck")
		end,
	},
	{
		name = "rangedpose strung: the bow from its nock key on and in the hold, after the blend; never the crossbow",
		run = function(s)
			local strung = s.pose.strung
			local draw = s.data.get("bow").draw
			assert(draw.nock == draw.keyframes[3].time and draw.nock == 0.5, "nock is the third key")
			assert(
				not strung("bow", "drawing", 0.99, 2) and strung("bow", "drawing", 1, 2),
				"half the draw time"
			)
			assert(not strung("bow", "drawing", 0.024, 0) and strung("bow", "drawing", 0.025, 0), "floored")
			assert(strung("bow", "holding", 0, 2) and strung("bow", "holding", 60, 2), "hold")
			assert(not strung("bow", "idle", 9, 1) and not strung("bow", "releasing", 0.1, 1), "let go")
			assert(
				not strung("bow", "holding", 5, 2, 0.09) and strung("bow", "holding", 5, 2, 0.1),
				"seen late"
			)
			assert(strung("bow", "holding", 5, 0.05, 0.05), "a draw shorter than the blend")
			assert(not strung("bow", "drawing", 0 / 0, 1), "NaN elapsed is 0")
			for _, weaponType in ipairs({ "crossbow", "dagger", 5 } :: { any }) do
				assert(not strung(weaponType, "holding", 1, 1), tostring(weaponType))
			end
			assert(not strung(nil, "holding", 1, 1), "nil")
		end,
	},
	{
		name = "rangedpose draw time: scales the draw; non-finite, zero, negative and tiny values floor at 0.05 s",
		run = function(s)
			local function numbers(t: number, drawTime: any): { any }
				return s.pose.evaluate("bow", "drawing", t, drawTime).samples
			end
			local function same(a: { any }, b: { any }): boolean
				for index, sample in ipairs(a) do
					for _, field in ipairs(FIELDS) do
						if not near(sample[field], b[index][field], 1e-9) then
							return false
						end
					end
				end
				return #a == #b and #a > 0
			end
			assert(same(numbers(0.3, 1), numbers(0.6, 2)), "same fraction, same pose")
			assert(not same(numbers(0.3, 1), numbers(0.3, 2)), "slower draw differs")
			for _, bad in ipairs({ 0, -1, 0 / 0, math.huge, -math.huge, 0.01, "1", {} } :: { any }) do
				assert(same(numbers(0.02, bad), numbers(0.02, 0.05)), tostring(bad) .. " floors at 0.05")
			end
			assert(same(numbers(0.02, nil), numbers(0.02, 0.05)), "nil floors at 0.05")
			assert(not same(numbers(0.02, 0), numbers(0.02, 1)), "the floor is not one second")
			for _, bad in ipairs({ -1, 0 / 0, math.huge }) do
				local result = s.pose.evaluate("bow", "drawing", bad, 1)
				assert(
					same(result.samples, numbers(0, 1)) and result.weight == 0,
					"elapsed " .. tostring(bad)
				)
			end
		end,
	},
	{
		name = "rangedpose hold: clamped at the last draw key for any time, as at the end of the draw",
		run = function(s)
			local hold = s.data.get("bow").draw.keyframes[5].poses
			local function check(result: any, label: string)
				assert(result.weight == 1 and #result.samples == 8, label .. " full weight, all parts")
				for _, sample in ipairs(result.samples) do
					for _, field in ipairs(FIELDS) do
						assert(
							near(sample[field], hold[sample.part][field] or 0),
							label .. " " .. sample.part .. "." .. field
						)
					end
				end
			end
			for _, t in ipairs({ 0, 0.5, 1, 60, 1e9 }) do
				check(s.pose.evaluate("bow", "holding", t, 1), "holding " .. t)
			end
			for _, t in ipairs({ 1, 1.01, 60, 1e9 }) do
				check(s.pose.evaluate("bow", "drawing", t, 1), "drawing past the end " .. t)
			end
		end,
	},
	{
		name = "rangedpose draw: neutral start, 0.05 s fade-in, frozen component numbers",
		run = function(s)
			local start = s.pose.evaluate("bow", "drawing", 0, 1)
			assert(start.weight == 0, "nothing shown at the start")
			for _, sample in ipairs(start.samples) do
				local neutral = s.melee.NEUTRAL[sample.part] or {}
				for _, field in ipairs(FIELDS) do
					assert(near(sample[field], neutral[field] or 0), sample.part .. " neutral")
				end
			end
			assert(near(s.pose.evaluate("bow", "drawing", 0.025, 1).weight, 0.5), "half way in")
			assert(s.pose.evaluate("bow", "drawing", 0.05, 1).weight == 1, "faded in")
			for fraction, parts in pairs(BASELINE) do
				local samples = byPart(s.pose.evaluate("bow", "drawing", fraction * 2, 2).samples)
				for part, numbers in pairs(parts) do
					for index, field in ipairs({ "rx", "ry", "rz" }) do
						assert(
							near(samples[part][field], numbers[index], 1e-3),
							string.format(
								"%g %s.%s %.4f vs %.4f",
								fraction,
								part,
								field,
								samples[part][field],
								numbers[index]
							)
						)
					end
				end
			end
		end,
	},
	{
		name = "rangedpose release: marker at 0, starts exactly at the shown pose, recoils on top of it for 0.25 s",
		run = function(s)
			local markers = s.pose.markers("bow")
			assert(markers.Release == 0 and markers.End == 0.25, "markers")
			markers.Release = 9
			assert(s.data.get("bow").release.markers.Release == 0, "markers() returns a copy")
			assert(s.pose.markers("dagger") == nil, "no data")
			local crossbow = s.pose.markers("crossbow")
			assert(crossbow.Release == 0 and crossbow.End == 0.25, "crossbow markers")
			for _, at in ipairs({ 0.01, 0.03, 0.2, 0.5, 0.8, 1 }) do
				local before = s.pose.evaluate("bow", "drawing", at, 1)
				local from = s.pose.snapshot(before)
				local first = s.pose.evaluate("bow", "releasing", 0, 1, from)
				local jump, part = largestTurn(shown(s, before), shown(s, first))
				assert(jump < 0.1, string.format("release at %.2f jumps %.3f (%s)", at, jump, part))
				local kick = s.pose.evaluate("bow", "releasing", 0.07, 1, from)
				local move = largestTurn(shown(s, first), shown(s, kick))
				assert(
					near(move, 18, 0.1),
					string.format("kick turns the string hand 18 deg, got %.2f", move)
				)
			end
			local withoutPose = s.pose.evaluate("bow", "releasing", 0, 1)
			local jump = largestTurn(shown(s, s.pose.evaluate("bow", "holding", 0, 1)), shown(s, withoutPose))
			assert(jump < 0.1, "without a snapshot it starts at the full draw")
			assert(withoutPose.weight == 1, "full weight during the recoil")
		end,
	},
	{
		name = "rangedpose cancel and expire: the shown pose fades to idle in 0.2 s, no snap, then nothing",
		run = function(s)
			for _, state in ipairs({ "drawing", "holding" }) do
				local before = s.pose.evaluate("bow", state, 0.8, 1)
				local from = s.pose.snapshot(before)
				local first = s.pose.evaluate("bow", "idle", 0, 1, from)
				assert(first.weight == 1, "starts at full weight")
				assert(largestTurn(shown(s, before), shown(s, first)) < 0.1, state .. " no snap")
				local previous = 1
				for step = 1, 12 do
					local result = s.pose.evaluate("bow", "idle", step * DT, 1, from)
					assert(result.weight <= previous, "falls")
					previous = result.weight
				end
				local gone = s.pose.evaluate("bow", "idle", 0.2, 1, from)
				assert(#gone.samples == 0 and gone.weight == 0, "nothing shown after the blend")
				assert(s.pose.snapshot(gone) == nil, "no snapshot of nothing")
			end
		end,
	},
	{
		name = "rangedpose is pop-free: no joint turns more than 60 deg per frame through every event order",
		run = function(s)
			local press = { "press", "ack" }
			local runs: { { label: string, events: any, frames: number } } = {}
			local function add(label: string, events: any, frames: number)
				table.insert(runs, { label = label, events = events, frames = frames })
			end
			add("hold and release", { [3] = press, [100] = { "release" } }, 140)
			add("cancel while holding", { [3] = press, [90] = { "cancel" } }, 130)
			add("expire while holding", { [3] = press, [90] = { "expire" } }, 130)
			add("cancel in the recoil", { [3] = press, [90] = { "release" }, [93] = { "cancel" } }, 130)
			add(
				"next draw in the recoil",
				{ [3] = press, [90] = { "release" }, [94] = press, [170] = { "release" } },
				220
			)
			add(
				"next draw while fading out",
				{ [3] = press, [90] = { "cancel" }, [95] = press, [170] = { "cancel" } },
				220
			)
			for early = 1, 30 do -- early release and cancel at every moment of the first half second
				add("early release " .. early, { [3] = press, [3 + early] = { "release" } }, 80)
				add("early cancel " .. early, { [3] = press, [3 + early] = { "cancel" } }, 80)
			end
			for _, drawTime in ipairs({ 0, 0.1, 1, 2 }) do
				for _, entry in ipairs(runs) do
					local worst, visited, last = simulate(s, drawTime, entry.events, entry.frames)
					assert(
						worst <= GUARD,
						string.format("draw %.2f, %s: %.1f deg in one frame", drawTime, entry.label, worst)
					)
					assert(visited[#visited] == "idle" and last.weight == 0, entry.label .. " ends idle")
				end
			end
			-- the real draw times (Shortbow 1 s) stay far below the guard
			local worst = simulate(s, 1, runs[1].events, 140)
			assert(worst < 20, string.format("1 s draw: %.1f deg per frame", worst))
		end,
	},
	{
		name = "rangedpose crossbow: no raise segment is shorter than 0.45 of the draw (pop guard at the 0.05 s floor)",
		run = function(s)
			local keys = s.data.get("crossbow").draw.keyframes
			for index = 2, #keys do
				local span = keys[index].time - keys[index - 1].time
				local biggest = 0
				for part, pose in pairs(keys[index].poses) do
					local before = s.sample.fullPose(keys[index - 1].poses[part])
					local after = s.sample.fullPose(pose)
					for _, field in ipairs(s.sample.FIELDS) do
						biggest = math.max(biggest, math.abs((after :: any)[field] - (before :: any)[field]))
					end
				end
				assert(biggest >= 40, string.format("the segment really turns a joint: %.1f", biggest))
				-- 3 frames at 60 fps in the 0.05 s floor, 60 degrees per frame: 180 degrees per unit of draw
				assert(
					span >= biggest / 180 - 1e-9 and span >= 0.45,
					"segment " .. index .. " is slow enough"
				)
			end
			-- a too fast raise is rejected, so the guard cannot be loosened by accident
			local fast = s.data.expand(table.clone(s.data.get("crossbow")))
			fast = { draw = { keyframes = table.clone(fast.draw.keyframes) }, release = fast.release }
			fast.draw.keyframes[2] = table.clone(fast.draw.keyframes[2])
			fast.draw.keyframes[2].time = 0.3
			local errors = s.data.validate("crossbow", fast)
			assert(
				#errors > 0 and string.find(table.concat(errors, ";"), "per frame", 1, true),
				"fast raise rejected"
			)
		end,
	},
	{
		name = "rangedpose unsupported: dagger, sword and invalid types answer supported = false in every state",
		run = function(s)
			for _, weaponType in ipairs({ "dagger", "sword", "", 5, {} } :: { any }) do
				for _, state in ipairs(s.pose.STATES) do
					local result = s.pose.evaluate(weaponType, state, 0.1, 1)
					assert(
						result.supported == false and #result.samples == 0 and result.weight == 0,
						tostring(weaponType) .. " " .. state
					)
				end
			end
			assert(s.pose.evaluate(nil, "drawing", 0.1, 1).supported == false, "nil type")
			assert(s.pose.evaluate("bow", "drawing", 0.1, 1).supported == true, "bow supported")
			assert(s.pose.evaluate("crossbow", "drawing", 0.1, 2).supported == true, "crossbow supported")
		end,
	},
	{
		name = "posesample: one shared sampler, exact lerp and compose against the Roblox CFrame maths",
		run = function(s)
			assert(s.driver.ease == s.sample.ease, "the melee driver uses the shared easing")
			for _, path in ipairs({
				"src/shared/Eldoria/MeleePoseDriver.luau",
				"src/shared/Eldoria/RangedPose.luau",
			}) do
				local source = s.read(path)
				assert(
					string.find(source, "PoseSample.keyframes(", 1, true),
					path .. " samples through PoseSample"
				)
				assert(not string.find(source, "%^ 3"), path .. " has no own easing maths")
			end
			local poses: { any } = {
				{ rx = 79 },
				{ rx = 97, ry = 34, rz = 31, x = 0.2 },
				{ rx = 52, ry = -128, rz = -58, y = -0.1 },
				{ rx = -7, ry = 170, rz = 51.7, z = 0.3 },
				{ rx = 90, ry = 20, rz = 10 }, -- gimbal
				{ rx = -90, ry = -35 },
				{},
			}
			for i, a in ipairs(poses) do
				for j, b in ipairs(poses) do
					local from, to = s.sample.fullPose(a), s.sample.fullPose(b)
					-- a half turn has two shortest paths: nothing to compare
					local halfTurn = turn(toCFrame(s, from), toCFrame(s, to)) > 179.5
					for _, alpha in ipairs(if halfTurn then { 0, 1 } else { 0, 0.3, 0.5, 1 }) do
						local mine = toCFrame(s, s.sample.lerp(from, to, alpha))
						local theirs = toCFrame(s, from):Lerp(toCFrame(s, to), alpha)
						local label = string.format("lerp %d %d %.1f", i, j, alpha)
						assert(turn(mine, theirs) < 0.1, label .. " rotation " .. turn(mine, theirs))
						assert((mine.Position - theirs.Position).Magnitude < 1e-5, label .. " position")
					end
					local composed = toCFrame(s, s.sample.compose(from, to))
					local expected = toCFrame(s, from).Rotation * toCFrame(s, to).Rotation
					assert(turn(composed, expected) < 0.1, "compose " .. i .. " " .. j)
				end
			end
		end,
	},
	{
		name = "rangedpose source guards: pure modules, exact requires, the melee client does not play it",
		run = function(s)
			local allowed = {
				["src/shared/Eldoria/PoseSample.luau"] = {},
				["src/shared/Eldoria/CombatClips.luau"] = {
					"DirectionalMeleeRules",
					"MeleePoseData",
					"PoseSample",
					"AnimationClips.CombatSliceDiagonal",
					"AnimationClips.CombatSliceHorizontal",
					"AnimationClips.CombatChop",
					"AnimationClips.CombatSwordRight",
					"AnimationClips.CombatSwordLeft",
					"AnimationClips.CombatSwordOverhead",
				},
				["src/shared/Eldoria/MeleePoseDriver.luau"] = {
					"CombatClips",
					"DirectionalPoseData",
					"MeleePoseData",
					"PoseSample",
					"RaceMotion",
					"RaceSwordPoses",
					"SpellPoseData",
				},
				["src/shared/Eldoria/OrcSwordPoses.luau"] = { "PoseSample" },
				["src/shared/Eldoria/HumanSwordPoses.luau"] = { "PoseSample" },
				["src/shared/Eldoria/RaceSwordPoses.luau"] = { "HumanSwordPoses", "OrcSwordPoses" },
				["src/shared/Eldoria/DirectionalPoseData.luau"] = { "DirectionalMeleeRules", "MeleePoseData" },
				["src/shared/Eldoria/SpellPoseData.luau"] = { "MeleePoseData" },
				["src/shared/Eldoria/RangedPoseData.luau"] = { "MeleePoseData", "PoseSample" },
				["src/shared/Eldoria/RangedPose.luau"] = { "MeleePoseData", "PoseSample", "RangedPoseData" },
			}
			for path, names in pairs(allowed) do
				local source = s.read(path)
				local found = {}
				for target in string.gmatch(source, "require%(([^%)]+)%)") do
					table.insert(found, target)
				end
				assert(#found == #names, path .. " require count")
				for index, name in ipairs(names) do
					assert(found[index] == "script.Parent." .. name, path .. " requires " .. name)
				end
				for _, needle in ipairs({ "GetService", "Instance.new", "CFrame.new(", "os.clock" }) do
					local code = string.gsub(source, "%-%-[^\n]*", "")
					assert(not string.find(code, needle, 1, true), path .. " stays pure: " .. needle)
				end
			end
			for _, path in ipairs({
				"src/client/MeleeAnimator.luau",
				"src/client/EldoriaCombat.client.luau",
			}) do
				assert(
					not string.find(s.read(path), "RangedPose", 1, true),
					path .. " leaves the bow pose to EldoriaBow"
				)
			end
		end,
	},
}

return cases
