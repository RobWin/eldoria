--!strict
-- Race guard stances and the race character of swings: the pure RaceGuard and RaceMotion.swingOffset, the poses on the
-- offline R15 model of WeaponGripCases (default body and the Orc body scales) and the REAL EldoriaRaceGuard.client.luau,
-- MeleeAnimator and CharacterJointWriter in a small fake world. Lune only, no Studio run.
-- Subject: { guard = RaceGuard, motion = RaceMotion, driver, animations, poses, grips, defs, model, fakes, load, read,
-- roblox, modules }.
type Case = { name: string, run: (any) -> () }

local GuardRigs = require("./GuardRigs") :: any

local RACES = { "Human", "Elf", "Dwarf", "Orc" }
local TYPES = { "sword", "axe", "spear", "hammer", "dagger", "sword2h", "axe2h", "spear2h", "hammer2h" }
local TWO_BASE: { [string]: string } =
	{ sword2h = "sword", axe2h = "axe", spear2h = "spear", hammer2h = "hammer" }
local PARTS = {
	"UpperTorso",
	"Head",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
}
-- { width, height, depth, head }; the Orc numbers are pinned against EldoriaRaceSystem below.
local DEFAULT_SCALE = { 1, 1, 1, 1 }
local ORC_SCALE = { 1.25, 1.1, 1.15, 0.92 }

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function each(run: (string, string) -> ())
	for _, race in ipairs(RACES) do
		for _, weaponType in ipairs(TYPES) do
			run(race, weaponType)
		end
	end
end

local function scalesOf(race: string): { { number } }
	return if race == "Orc" then { DEFAULT_SCALE, ORC_SCALE } else { DEFAULT_SCALE }
end

-- ===== poses as CFrames =====

local function toCFrame(s: any, pose: any): any
	return s.roblox.CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0)
		* s.roblox.CFrame.fromEulerAnglesYXZ(
			math.rad(pose.rx or 0),
			math.rad(pose.ry or 0),
			math.rad(pose.rz or 0)
		)
end

local function guardFrames(s: any, race: string, weaponType: string): { [string]: any }
	local out = {}
	for part, pose in pairs(s.guard.get(race, weaponType)) do
		out[part] = toCFrame(s, pose)
	end
	return out
end

-- The joint Transforms `t` seconds into a swing over the full guard, as MeleeAnimator and EldoriaRaceGuard.client write
-- them for a standing body (the client case below compares them with the real scripts).
local function swingFrames(
	s: any,
	race: string,
	weaponType: string,
	step: number,
	t: number
): { [string]: any }
	local out = guardFrames(s, race, weaponType)
	local duration = s.driver.stepDuration(weaponType, step)
	local weight = s.driver.weight(t, duration)
	local sweep = s.driver.sweep(race, weaponType, nil)
	for _, sample in ipairs(s.driver.evaluate(weaponType, step, t, nil, sweep)) do
		local guarded = out[sample.part] ~= nil
		local below = out[sample.part] or s.roblox.CFrame.identity
		local from = if guarded and sample.fromNeutral then below else toCFrame(s, sample.from)
		local to = if guarded and sample.toNeutral then below else toCFrame(s, sample.to)
		out[sample.part] = below:Lerp(from:Lerp(to, sample.alpha), weight)
	end
	local lean, twist = s.motion.swingOffset(
		race,
		s.driver.markers(weaponType, step),
		t,
		s.driver.swingSide(weaponType, step)
	)
	out.UpperTorso *= s.roblox.CFrame.fromEulerAnglesYXZ(-math.rad(lean), math.rad(twist), 0)
	return out
end

local function angleBetween(a: any, b: any): number
	local _, angle = (a:Inverse() * b):ToAxisAngle()
	return math.deg(math.abs(angle))
end

-- ===== offline model =====

-- Largest reach of the one-handed meshes and prototypes (u from the fist toward the tip); the meshes are pinned below.
local ONE_HANDED: { [string]: any } = {
	sword = {
		base = "sword",
		butt = -0.77,
		tip = 4.4,
		radius = 0.2,
		from = 0.7,
		yMin = -0.8,
		yMax = 0.8,
		xHalf = 0.125,
	},
	dagger = {
		base = "sword",
		butt = -0.7,
		tip = 2,
		radius = 0.2,
		from = 0.5,
		yMin = -0.4,
		yMax = 0.4,
		xHalf = 0.125,
	},
	axe = {
		base = "axe",
		butt = -0.77,
		tip = 3.72,
		radius = 0.175,
		from = 1.4,
		yMin = -0.45,
		yMax = 0.79,
		xHalf = 0.225,
	},
	hammer = {
		base = "hammer",
		butt = -0.55,
		tip = 2.75,
		radius = 0.175,
		from = 1.4,
		yMin = -0.48,
		yMax = 0.48,
		xHalf = 0.45,
	},
	spear = {
		base = "spear",
		butt = -0.4,
		tip = 4.4,
		radius = 0.1,
		from = 3.4,
		yMin = -0.43,
		yMax = 0.43,
		xHalf = 0.12,
	},
}

-- World frames of the scaled body; the weapon does not scale with it. Thighs without a Transform use the idle flexion.
-- shins: world frames of the lower legs { frame, half size }, only for LegStanceCases.
local function bodyFrames(
	s: any,
	pose: { [string]: any },
	weaponType: string,
	scale: { number },
	shins: { any }?
): any
	local m = s.model
	local function rigid(frame: any): any
		if not frame then
			return m.cf()
		end
		local x, y, z, a, b, c, d, e, f, g, h, i = frame:GetComponents()
		return m.cf({ { a, b, c }, { d, e, f }, { g, h, i } }, { x, y, z })
	end
	local function scaled(offset: any): any
		return m.T(offset.p[1] * scale[1], offset.p[2] * scale[2], offset.p[3] * scale[3])
	end
	local function joint(parent: any, pair: any, transform: any): any
		return m.cmul(m.cmul(m.cmul(parent, scaled(pair[1])), transform), m.inv(scaled(pair[2])))
	end
	local f: any = {}
	f.lower = joint(m.cf(), m.RIG.root, rigid(pose.LowerTorso))
	f.upper = joint(f.lower, m.RIG.waist, rigid(pose.UpperTorso))
	f.head = m.cmul(
		m.cmul(m.cmul(f.upper, scaled(m.NECK[1])), rigid(pose.Head)),
		m.T(0, -m.NECK[2].p[2] * scale[4], 0)
	)
	local flex = m.cf(m.rotX(m.IDLE_HIP_FLEX))
	f.rightThigh =
		joint(f.lower, m.RIG.rightHip, if pose.RightUpperLeg then rigid(pose.RightUpperLeg) else flex)
	f.leftThigh = joint(f.lower, m.RIG.leftHip, if pose.LeftUpperLeg then rigid(pose.LeftUpperLeg) else flex)
	for _, side in ipairs({ "Right", "Left" }) do
		local shoulder = if side == "Right" then m.RIG.rightShoulder else m.LEFT_SHOULDER
		local arm = joint(f.upper, shoulder, rigid(pose[side .. "UpperArm"]))
		local fore = joint(arm, m.RIG.rightElbow, rigid(pose[side .. "LowerArm"]))
		f[side .. "LowerArm"] = fore
		f[side .. "Hand"] = joint(fore, m.RIG.rightWrist, rigid(pose[side .. "Hand"]))
	end
	local grip = s.grips.get(TWO_BASE[weaponType] or weaponType)
	local held = m.cmul(m.T(0, -0.15 * scale[2], 0), m.cf(m.RIGHT_GRIP.R))
	f.handle = m.cmul(
		m.cmul(f.RightHand, held),
		m.inv(m.cmul(m.T(0, 0, grip.gripPosZ), m.cf(m.rotX(grip.gripPitchDeg))))
	)
	f.gripZ = grip.gripPosZ
	f.shins = {}
	for _, shin in ipairs(shins or {}) do
		table.insert(f.shins, { rigid(shin[1]), shin[2] })
	end
	return f
end

local sampleCache: { [string]: any } = {}
-- Weapon to ground, to torso and thighs, to the head.
local function clearance(s: any, f: any, weaponType: string, scale: { number }): (number, number, number)
	local m = s.model
	local samples = sampleCache[weaponType]
	if not samples then
		samples = m.envelopeSamples(m.TWO_HANDED[weaponType] or ONE_HANDED[weaponType], f.gripZ)
		sampleCache[weaponType] = samples
	end
	local w, h, d, k = scale[1], scale[2], scale[3], scale[4]
	local boxes = {
		{ f.lower, { w, 0.2 * h, 0.5 * d } },
		{ f.upper, { w, 0.8 * h, 0.5 * d } },
		{ f.rightThigh, { 0.5 * w, 0.61 * h, 0.5 * d } },
		{ f.leftThigh, { 0.5 * w, 0.61 * h, 0.5 * d } },
	}
	for _, shin in ipairs(f.shins) do
		table.insert(boxes, shin)
	end
	local ground, body, head = math.huge, math.huge, math.huge
	for _, sample in ipairs(samples) do
		local p = m.point(f.handle, sample.p)
		ground = math.min(ground, p[2] - sample.r - m.GROUND_Y * h)
		for _, box in ipairs(boxes) do
			body = math.min(body, m.boxDistance(box[1], box[2], p) - sample.r)
		end
		head = math.min(head, m.boxDistance(f.head, { 0.6 * k, 0.6 * k, 0.6 * k }, p) - sample.r)
	end
	return ground, body, head
end

local function leftGap(s: any, f: any, weaponType: string, scale: { number }): number
	local m = s.model
	local fingers = m.point(m.cmul(m.inv(f.handle), f.LeftHand), { 0, -0.15 * scale[2], 0 })
	local along = f.gripZ - m.TWO_HANDED[weaponType].leftAt
	return math.sqrt(fingers[1] ^ 2 + fingers[2] ^ 2 + (fingers[3] - along) ^ 2)
end

local function blade(f: any): { number }
	return { -f.handle.R[1][3], -f.handle.R[2][3], -f.handle.R[3][3] }
end

local function eachStep(s: any, run: (string, string, number, any, number) -> ())
	each(function(race, weaponType)
		for step in ipairs(s.animations.weapons[weaponType].steps) do
			run(
				race,
				weaponType,
				step,
				s.driver.markers(weaponType, step),
				s.driver.stepDuration(weaponType, step)
			)
		end
	end)
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "race guard: " .. name, run = run })
end

case(
	"every race has a bounded, finite pose of the same eight upper-body parts for all nine types",
	function(s)
		local problems = s.guard.validate(RACES, TYPES)
		eq(table.concat(problems, ", "), "", "problems")
		eq(table.concat(s.motion.RACE_IDS, " "), table.concat(RACES, " "), "races")
		eq(#s.guard.PARTS, #PARTS, "parts")
		for index, part in ipairs(s.guard.PARTS) do
			eq(part.key, PARTS[index], "part")
			assert(not string.find(part.key, "Leg") and part.key ~= "LowerTorso", "no legs, no root")
		end
		each(function(race, weaponType)
			for part, frame in pairs(guardFrames(s, race, weaponType)) do
				for _, value in ipairs({ frame:GetComponents() }) do
					assert(value == value and math.abs(value) < 10, race .. weaponType .. part)
				end
			end
		end)
		local bad: any = { Human = { sword = { UpperTorso = { rx = 0 / 0 }, LowerTorso = {} } } }
		local list = table.concat(s.guard.validate({ "Human" }, TYPES, bad), " ")
		for _, needle in ipairs({
			"out-of-range:Human.sword.UpperTorso.rx",
			"unknown-part:Human.sword.LowerTorso",
			"missing-part:Human.sword.Head",
			"missing-type:Human",
		}) do
			assert(string.find(list, needle, 1, true), needle)
		end
	end
)

case("unknown races stand like a Human; staff, bow, tools and no weapon have no guard", function(s)
	local get = s.guard.get
	for _, race in ipairs({ "Goblin", "", 5, false } :: { any }) do
		eq(get(race, "sword"), s.guard.guards.Human.sword, "fallback")
	end
	eq(get(nil, "axe2h"), s.guard.guards.Human.axe2h, "no race")
	for _, weaponType in ipairs({ "staff", "bow", "crossbow", "torch", "pickaxe", 1 } :: { any }) do
		eq(get("Orc", weaponType), nil, tostring(weaponType))
	end
	eq(get("Orc", nil), nil, "nil type")
	-- Every melee type an item can play has a guard, except the staff.
	for weaponType in pairs(s.animations.weapons) do
		eq(get("Elf", weaponType) ~= nil, weaponType ~= "staff", weaponType)
	end
end)

case(
	"while running a free left arm and part of the torso follow the run; a hand on the haft does not",
	function(s)
		local w = s.guard.partWeight
		for _, part in ipairs(PARTS) do
			eq(w(part, 1, 0, 1), 1, part .. " standing")
			eq(w(part, 0, 1, 1), 0, part .. " faded out")
		end
		assert(math.abs(w("LeftUpperArm", 1, 1, 1) - 0.3) < 1e-9, "free left arm")
		eq(w("LeftUpperArm", 1, 1, 0), 1, "left hand on the haft")
		eq(w("RightHand", 1, 1, 1), 1, "weapon arm")
		eq(w("UpperTorso", 1, 1, 0), w("Head", 1, 1, 0), "the head keeps compensating the torso")
		eq(w("LowerTorso", 1, 0, 1), 0, "undriven part")
	end
)

case(
	"model: the held weapon clears ground, body and head; two hands stay on the haft (Orc: both bodies)",
	function(s)
		local source = s.read("src/server/EldoriaRaceSystem.server.luau")
		local orc = string.match(source, "\tOrc = (%b{})") or ""
		for index, name in ipairs({ "BodyWidthScale", "BodyHeightScale", "BodyDepthScale", "HeadScale" }) do
			local value = string.match(orc, name .. " = ([%d%.]+)")
			eq(tonumber(value), ORC_SCALE[index], name)
		end
		local failures = {}
		each(function(race, weaponType)
			for _, scale in ipairs(scalesOf(race)) do
				local f = bodyFrames(s, guardFrames(s, race, weaponType), weaponType, scale)
				local ground, body, head = clearance(s, f, weaponType, scale)
				local gap = if TWO_BASE[weaponType] then leftGap(s, f, weaponType, scale) else 0
				local e = s.model.MODEL_E
				if ground < 0.3 + e or body < e or head < e or gap > s.model.LEFT_GAP_MAX then
					table.insert(
						failures,
						string.format(
							"%s %s %.2f %.2f %.2f gap %.3f",
							race,
							weaponType,
							ground,
							body,
							head,
							gap
						)
					)
				end
			end
		end)
		eq(table.concat(failures, "; "), "", "failures")
	end
)

case("model: the envelopes cover every one-handed mesh", function(s)
	local rows = 0
	for _, row in ipairs(s.defs.rows) do
		local e = ONE_HANDED[row.weaponType]
		if not e or row.hands == 2 then
			continue
		end
		rows += 1
		local gripY = row.gripPosY or 0
		assert(-(row.lengthStuds / 2 - row.gripOffsetStuds) >= e.butt - 1e-9, row.id .. " butt")
		assert(row.lengthStuds / 2 + row.gripOffsetStuds <= e.tip + 1e-9, row.id .. " tip")
		assert(
			-row.widthStuds / 2 - gripY >= e.yMin and row.widthStuds / 2 - gripY <= e.yMax,
			row.id .. " width"
		)
	end
	assert(rows > 30, "rows " .. rows)
end)

case("the four stances differ clearly for every weapon type", function(s)
	for _, weaponType in ipairs(TYPES) do
		local seen = {}
		for _, race in ipairs(RACES) do
			local pose = guardFrames(s, race, weaponType)
			local f = bodyFrames(s, pose, weaponType, DEFAULT_SCALE)
			table.insert(
				seen,
				{ race = race, torso = pose.UpperTorso, blade = blade(f), fist = f.RightHand.p }
			)
		end
		for i = 1, 4 do
			for j = i + 1, 4 do
				local a, b = seen[i], seen[j]
				local dot, far = 0, 0
				for axis = 1, 3 do
					dot += a.blade[axis] * b.blade[axis]
					far += (a.fist[axis] - b.fist[axis]) ^ 2
				end
				-- Three cues, each scaled by a clearly visible amount: torso 20 deg, blade 25 deg, fist 0.6 studs.
				local arm = math.deg(math.acos(math.clamp(dot, -1, 1))) / 25 + math.sqrt(far) / 0.6
				local score = angleBetween(a.torso, b.torso) / 20 + arm
				assert(
					score > 2,
					string.format("%s: %s and %s score %.2f", weaponType, a.race, b.race, score)
				)
				-- Swords differ by blade and fist alone too: Human and Elf both hold theirs raised.
				assert(
					weaponType ~= "sword" or arm > 2,
					string.format("%s and %s sword arm score %.2f", a.race, b.race, arm)
				)
			end
		end
		if weaponType == "sword" then
			-- Raised swords: the Human's beside the head and the Elf's above that point forward, the Orc's lies back over
			-- the shoulder; the Dwarf keeps his low.
			local human, elf, dwarf, orc = seen[1], seen[2], seen[3], seen[4]
			assert(human.fist[2] > dwarf.fist[2] + 0.8 and elf.fist[2] > human.fist[2] + 0.4, "fist heights")
			assert(human.blade[2] > 0.6 and elf.blade[2] > 0.6, "raised blades")
			assert(human.blade[3] < -0.4 and elf.blade[3] < -0.4 and orc.blade[3] > 0.4, "forward and back")
		end
	end
	-- Character: the Dwarf and the Orc lean, the Elf stands straightest and turned.
	local g = s.guard.guards
	for _, weaponType in ipairs(TYPES) do
		assert(g.Dwarf[weaponType].UpperTorso.rx <= -30, "Dwarf bent low")
		assert(g.Orc[weaponType].UpperTorso.rx <= -14, "Orc hunched")
		assert(math.abs(g.Human[weaponType].UpperTorso.rx) <= 5, "Human upright")
		assert(g.Elf[weaponType].UpperTorso.rx >= 0, "Elf upright")
		assert(math.abs(g.Elf[weaponType].UpperTorso.ry) >= 30, "Elf side-on")
	end
end)

case(
	"race lean of a swing: zero for Human, at the start, from TrailOn to TrailOff and at End; bounded",
	function(s)
		local moved: { [string]: number } = {}
		eachStep(s, function(race, weaponType, step, markers, duration)
			local side = s.driver.swingSide(weaponType, step)
			assert(side == 1 or side == -1, "side")
			local combat = s.motion.getProfile(race).combat
			for i = -10, 260 do
				local t = i / 400
				local lean, twist = s.motion.swingOffset(race, markers, t, side)
				assert(math.abs(lean) <= math.abs(combat.followLeanDeg) + 1e-9, "lean bound")
				assert(math.abs(twist) <= math.abs(combat.followTwistDeg) + 1e-9, "twist bound")
				if
					race == "Human"
					or t <= 0
					or t >= duration
					or (t >= markers.TrailOn and t <= markers.TrailOff)
				then
					assert(
						lean == 0 and twist == 0,
						string.format("%s %s_%d at %.4f", race, weaponType, step, t)
					)
				end
				moved[race] = math.max(moved[race] or 0, math.abs(lean) + math.abs(twist))
			end
			for _, t in ipairs({ 0, markers.TrailOn, markers.Hit, markers.TrailOff, markers.End }) do
				local lean, twist = s.motion.swingOffset(race, markers, t, side)
				assert(lean == 0 and twist == 0, "marker")
			end
		end)
		eq(moved.Human, 0, "Human")
		for _, race in ipairs({ "Elf", "Dwarf", "Orc" }) do
			assert(moved[race] > 5, race .. " follow-through shows")
		end
		eq(s.driver.swingSide("sword", 1), 1, "sword_1 cuts to the left")
		eq(s.driver.swingSide("sword", 2), -1, "sword_2 cuts to the right")
	end
)

case(
	"a swing leaves the guard and returns to it without a pop; the strike itself is the tuned one",
	function(s)
		eachStep(s, function(race, weaponType, step, markers, duration)
			local name = string.format("%s %s_%d", race, weaponType, step)
			local guard = guardFrames(s, race, weaponType)
			for _, t in ipairs({ 0, duration, duration + s.driver.FADE_OUT / 2, duration + s.driver.FADE_OUT }) do
				local now = swingFrames(s, race, weaponType, step, t)
				for part, frame in pairs(guard) do
					assert(angleBetween(frame, now[part]) < 0.1, name .. " not in the guard: " .. part)
				end
			end
			-- No jump at any seam.
			for _, t in ipairs({ s.driver.FADE_IN, markers.TrailOn, markers.Hit, markers.TrailOff, duration }) do
				local before = swingFrames(s, race, weaponType, step, t - 1e-5)
				for part, frame in pairs(swingFrames(s, race, weaponType, step, t + 1e-5)) do
					assert(angleBetween(before[part], frame) < 0.5, name .. " jumps at " .. t .. ": " .. part)
				end
			end
			local previous = swingFrames(s, race, weaponType, step, 0)
			for k = 1, math.ceil((duration + s.driver.FADE_OUT) * 60) do
				local now = swingFrames(s, race, weaponType, step, k / 60)
				for part, frame in pairs(now) do
					local turn = angleBetween(previous[part] or s.roblox.CFrame.identity, frame)
					assert(turn <= 60, string.format("%s %s turns %.1f deg in frame %d", name, part, turn, k))
				end
				previous = now
			end
			local sweep = s.driver.sweep(race, weaponType, nil)
			for _, sample in ipairs(s.driver.evaluate(weaponType, step, markers.Hit, nil, sweep)) do
				local tuned = toCFrame(s, sample.from):Lerp(toCFrame(s, sample.to), sample.alpha)
				local shown = swingFrames(s, race, weaponType, step, markers.Hit)[sample.part]
				assert(angleBetween(tuned, shown) < 0.1, name .. " contact pose changed: " .. sample.part)
			end
		end)
	end
)

-- Pop gate of the weapon itself (the limits of the sword, axe, hammer, spear and dagger steps in WeaponGripCases): the
-- joint limit above does not bound the handle, whose turn is the sum of the whole arm chain. Frames k/60 from the guard
-- (k = 0) until the fade-out is over, race lean included. The body scales do not change rotations.
local POP = { roll = 45, total = 90 }
local function handlePops(s: any, race: string, weaponType: string, step: number): ({ string }, number)
	local list: { string } = {}
	local worst = 0
	local previous: any = nil
	for k = 0, math.ceil((s.driver.stepDuration(weaponType, step) + s.driver.FADE_OUT) * 60) do
		local pose = swingFrames(s, race, weaponType, step, k / 60)
		local handle = bodyFrames(s, pose, weaponType, DEFAULT_SCALE).handle.R
		if previous then
			local roll, total = s.model.handleTurn(previous, handle)
			worst = math.max(worst, roll)
			-- `not (<=)` also rejects NaN.
			if not (roll <= POP.roll and total < POP.total) then
				table.insert(
					list,
					string.format("%s %s_%d frame %d %.1f/%.1f", race, weaponType, step, k, roll, total)
				)
			end
		end
		previous = handle
	end
	return list, worst
end
local function withGuard(s: any, guard: any): any
	return setmetatable({
		guard = {
			get = function()
				return guard
			end,
		},
	}, { __index = s })
end

case("the weapon rolls <= 45 and turns < 90 deg per frame in every guarded swing incl. fade-out", function(s)
	local failures, swings = {}, 0
	eachStep(s, function(race, weaponType, step)
		swings += 1
		for _, text in ipairs((handlePops(s, race, weaponType, step))) do
			table.insert(failures, text)
		end
	end)
	eq(table.concat(failures, "; "), "", "failures")
	eq(swings, 92, "4 races x 23 steps")
end)

case(
	"negative control: the first Dwarf axe guard pops; the unguarded axe_2 is at the limit itself",
	function(s)
		local old = table.clone(s.guard.guards.Dwarf.axe)
		old.RightUpperArm = { rx = 19.3, ry = 27.9, rz = 30.5 }
		old.RightLowerArm = { rx = 90.9 }
		old.RightHand = { rx = -13.2, ry = -13.9, rz = -42.3 }
		local list = handlePops(withGuard(s, old), "Dwarf", "axe", 2)
		eq(#list, 2, table.concat(list, "; "))
		assert(
			string.find(list[1], "frame 2 ", 1, true) and string.find(list[2], "frame 3 ", 1, true),
			"frames"
		)
		-- The tuned strike without any guard: 45.6 in frame 3. Not played with a guard, so no limit here.
		local _, roll = handlePops(withGuard(s, s.poses.NEUTRAL), "Human", "axe", 2)
		assert(math.abs(roll - 45.6) < 0.2, "NEUTRAL axe_2 roll " .. roll)
		-- A turn across the blade axis counts as total only.
		local across, total = s.model.handleTurn(s.model.rotX(0), s.model.rotX(100))
		assert(across < 0.1 and math.abs(total - 100) < 0.1, "total")
	end
)

-- FROZEN limits of the hand-over (guard -> wind-up and follow-through -> guard) on the same model. Smaller than in the
-- guard itself: the weapon passes the head in the 0.06 - 0.09 s wind-up. They prove "nothing goes through", not a margin
-- for the model error. The left hand leaves the haft by up to `gap`: the Orc guards are a compromise between two bodies, so
-- they have own limits per scale (measured 0.48 and 0.51).
local HANDOVER = { body = 0.2, head = 0.05, gap = 0.3, orcGap = 0.5, orcScaledGap = 0.53 }
-- The strike itself (TrailOn .. TrailOff, untouched keys), default body and Orc body scales: lowest weapon point above the
-- ground (axe_1 with the longest axe: 0.057 and 0.186) and left hand off the haft (0.058 and 0.491). Body and head
-- clearance of the strike are NOT checked here.
local STRIKE = { ground = 0.05, gap = 0.1, scaledGround = 0.15, scaledGap = 0.5 }
-- In the game the left arm of axe2h, hammer2h and sword2h is corrected by HaftHand (the layer above the swing, weight 1 while
-- the weapon is held), so the hand-over is measured on the corrected arm, at the grip point the solve chose. When the body
-- cannot be measured the raw row is shown (haftPose returns nil); the raw gaps are guarded too. A number here is a
-- documented exception of the RAW hand-over gap (largest of both spans) above the limit, never a loosened threshold: the
-- case fails when the raw gap differs from it by more than 0.02 or does not exceed the limit.
local RAW_GAP_EXCEPTIONS: { [string]: number } = {
	["Dwarf axe2h_1"] = 0.38,
	["Dwarf axe2h_2"] = 0.302,
}
case(
	"model: guard to wind-up and back clears body, head and ground; the strike clears the ground and keeps the haft",
	function(s)
		local failures = {}
		local rawWorst: { [string]: { gap: number, limit: number } } = {}
		eachStep(s, function(race, weaponType, step, markers, duration)
			for _, scale in ipairs(scalesOf(race)) do
				local scaled = scale == ORC_SCALE
				local haftOn = s.modules.HaftHand.applies(weaponType)
				local rig = GuardRigs.default(s.roblox, scale, "default")
				local base = s.grips.get(TWO_BASE[weaponType] or weaponType)
				local hand = haftOn and s.modules.HaftHand.rig(GuardRigs.measured(s.roblox, rig, base)) or nil
				-- haft: the left arm through HaftHand (the fingers measured at solved.at); else the raw blended pose.
				local function measure(
					from: number,
					to: number,
					haft: boolean
				): (number, number, number, number)
					local ground, body, head, gap = math.huge, math.huge, math.huge, 0
					for i = 0, 16 do
						local pose = swingFrames(s, race, weaponType, step, from + (to - from) * i / 16)
						local solved = nil
						if haft and hand then
							solved = s.modules.HaftHand.solve(hand, weaponType, pose)
							if solved then
								pose = table.clone(pose)
								pose.LeftUpperArm, pose.LeftLowerArm, pose.LeftHand =
									solved.LeftUpperArm, solved.LeftLowerArm, solved.LeftHand
							end
						end
						local f = bodyFrames(s, pose, weaponType, scale)
						local g, b, h = clearance(s, f, weaponType, scale)
						ground, body, head = math.min(ground, g), math.min(body, b), math.min(head, h)
						if solved then
							local frames = GuardRigs.frames(s.roblox, rig, pose, base)
							gap = math.max(gap, GuardRigs.gap(s.roblox, rig, frames, solved.at))
						elseif TWO_BASE[weaponType] then
							gap = math.max(gap, leftGap(s, f, weaponType, scale))
						end
					end
					return ground, body, head, gap
				end
				local strikeGround, _, _, strikeGap = measure(markers.TrailOn, markers.TrailOff, false)
				if
					strikeGround < (if scaled then STRIKE.scaledGround else STRIKE.ground)
					or strikeGap > (if scaled then STRIKE.scaledGap else STRIKE.gap)
				then
					table.insert(
						failures,
						string.format(
							"%s %s_%d strike %.3f gap %.3f",
							race,
							weaponType,
							step,
							strikeGround,
							strikeGap
						)
					)
				end
				local limit = if scaled
					then HANDOVER.orcScaledGap
					elseif race == "Orc" then HANDOVER.orcGap
					else HANDOVER.gap
				for _, span in ipairs({ { 0, markers.TrailOn }, { markers.TrailOff, duration } }) do
					local ground, body, head, gap = measure(span[1], span[2], true)
					if haftOn then
						local _, _, _, raw = measure(span[1], span[2], false)
						local key =
							string.format("%s %s_%d%s", race, weaponType, step, if scaled then " orc" else "")
						local seen: { gap: number, limit: number } = rawWorst[key]
							or { gap = 0, limit = limit }
						seen.gap = math.max(seen.gap, raw)
						rawWorst[key] = seen
					end
					-- The longest axe skims the ground in the tuned strike already; the race lean may not lower it.
					local floor = math.min(0.6, strikeGround - 0.05)
					if ground < floor or body < HANDOVER.body or head < HANDOVER.head or gap > limit then
						table.insert(
							failures,
							string.format(
								"%s %s_%d %.2f %.2f %.2f gap %.2f",
								race,
								weaponType,
								step,
								ground,
								body,
								head,
								gap
							)
						)
					end
				end
			end
		end)
		local seenKeys: { [string]: boolean } = {}
		for key, seen in pairs(rawWorst) do
			local known = RAW_GAP_EXCEPTIONS[key]
			if known then
				seenKeys[key] = true
				if math.abs(seen.gap - known) > 0.02 or known <= seen.limit then
					table.insert(
						failures,
						string.format("%s raw gap documented %.3f, measured %.3f", key, known, seen.gap)
					)
				end
			elseif seen.gap > seen.limit then
				table.insert(failures, string.format("%s raw gap %.3f over %.2f", key, seen.gap, seen.limit))
			end
		end
		for key in pairs(RAW_GAP_EXCEPTIONS) do
			if not seenKeys[key] then
				table.insert(failures, key .. " documented raw gap not measured")
			end
		end
		eq(table.concat(failures, "; "), "", "failures")
	end
)

-- ===== the real client scripts in a fake world =====

local function newInstance(s: any, className: string, name: string): any
	local inst: any = { ClassName = className, Name = name, children = {}, attributes = {}, signals = {} }
	for _, event in ipairs({ "ChildAdded", "ChildRemoved", "DescendantAdded", "AncestryChanged" }) do
		inst[event] = s.fakes.newSignal()
	end
	function inst.IsA(_: any, class: string): boolean
		return class == className or (class == "BasePart" and className == "Part")
	end
	function inst.FindFirstChild(_: any, childName: string): any
		for _, child in ipairs(inst.children) do
			if child.Name == childName then
				return child
			end
		end
		return nil
	end
	inst.WaitForChild = inst.FindFirstChild
	function inst.FindFirstChildOfClass(_: any, class: string): any
		for _, child in ipairs(inst.children) do
			if child.ClassName == class then
				return child
			end
		end
		return nil
	end
	function inst.GetDescendants(_: any): { any }
		local out = {}
		for _, child in ipairs(inst.children) do
			table.insert(out, child)
			for _, below in ipairs(child:GetDescendants()) do
				table.insert(out, below)
			end
		end
		return out
	end
	function inst.IsDescendantOf(_: any, other: any): boolean
		local at = inst.Parent
		while type(at) == "table" do
			if at == other then
				return true
			end
			at = at.Parent
		end
		return false
	end
	function inst.GetAttribute(_: any, key: string): any
		return inst.attributes[key]
	end
	function inst.GetAttributeChangedSignal(_: any, key: string): any
		inst.signals[key] = inst.signals[key] or s.fakes.newSignal()
		return inst.signals[key]
	end
	function inst.set(key: string, value: any)
		inst.attributes[key] = value
		inst:GetAttributeChangedSignal(key):Fire()
	end
	return inst
end

local function attach(child: any, parent: any): any
	child.Parent = parent
	table.insert(parent.children, child)
	parent.ChildAdded:Fire(child)
	return child
end
local function detach(child: any)
	local parent = child.Parent
	table.remove(parent.children, table.find(parent.children, child))
	child.Parent = nil
	parent.ChildRemoved:Fire(child)
end

local function addJoint(s: any, part: any, name: string): any
	local joint = newInstance(s, "Motor6D", name)
	joint.Part1 = part
	joint.Transform = s.roblox.CFrame.identity
	return attach(joint, part)
end

local function newCharacter(s: any): any
	local character = newInstance(s, "Model", "Character")
	character.Parent = {}
	local root = attach(newInstance(s, "Part", "HumanoidRootPart"), character)
	root.Position = s.roblox.Vector3.new(0, 3, 0)
	root.AssemblyLinearVelocity = { X = 0, Y = 0, Z = 0 }
	character.root = root
	character.joints = {}
	for _, entry in ipairs(s.modules.MovementPose.PARTS) do
		local part = attach(newInstance(s, "Part", entry.key), character)
		character.joints[entry.key] = addJoint(s, part, entry.joint)
	end
	local humanoid = attach(newInstance(s, "Humanoid", "Humanoid"), character)
	humanoid.Health = 100
	humanoid.MoveDirection = { Magnitude = 0 }
	character.humanoid = humanoid
	attach(newInstance(s, "Animator", "Animator"), humanoid).EvaluationThrottled = false
	function character.hold(itemId: string?): any
		local old = character:FindFirstChildOfClass("Tool")
		if old then
			detach(old)
		end
		if not itemId then
			return nil
		end
		local tool = newInstance(s, "Tool", itemId)
		tool.attributes._ItemId = itemId
		local held = attach(newInstance(s, "Part", "Blade"), tool)
		attach(newInstance(s, "Trail", "EldoriaMeleeTrail"), held).Enabled = false
		return attach(tool, character)
	end
	return character
end

local function newWorld(s: any): any
	local clock = s.fakes.newClock(100)
	local signal = s.fakes.newSignal()
	local world: any = { clock = clock, signal = signal, delayed = {}, players = nil }
	local storage = newInstance(s, "ReplicatedStorage", "ReplicatedStorage")
	local eldoria: any = attach(newInstance(s, "Folder", "Eldoria"), storage)
	storage.Eldoria = eldoria
	for name, module in pairs(s.modules) do
		local node = attach(newInstance(s, "ModuleScript", name), eldoria)
		node.module = module
		eldoria[name] = node
	end
	local players: any =
		{ PlayerAdded = s.fakes.newSignal(), PlayerRemoving = s.fakes.newSignal(), list = {} }
	function players.GetPlayers(): { any }
		return players.list
	end
	world.players = players
	local services: any = {
		Players = players,
		ReplicatedStorage = storage,
		RunService = { PreSimulation = signal },
		Workspace = { CurrentCamera = { CFrame = { Position = s.roblox.Vector3.new(0, 5, 10) } } },
	}
	local scripts = newInstance(s, "Folder", "PlayerScripts")
	local environment = {
		game = {
			GetService = function(_: any, name: string): any
				return assert(services[name], "no fake service " .. name)
			end,
		},
		script = { Parent = scripts },
		require = function(node: any): any
			return node.module
		end,
		os = { clock = clock.read },
		task = {
			delay = function(_: number, fn: () -> ()): any
				local entry = { fn = fn }
				table.insert(world.delayed, entry)
				return entry
			end,
			cancel = function(entry: any)
				local at = table.find(world.delayed, entry)
				if at then
					table.remove(world.delayed, at)
				end
			end,
		},
		CFrame = s.roblox.CFrame,
		Vector3 = s.roblox.Vector3,
		print = print,
		warn = function(text: string)
			error(text)
		end,
	}
	for _, name in ipairs({ "CharacterJointWriter", "ShieldWatch", "MeleeAnimator" }) do
		local node = attach(newInstance(s, "ModuleScript", name), scripts)
		node.module = s.load("src/client/" .. name .. ".luau", environment)
		world[name] = node.module
	end
	world.MeleeAnimator.setClock(clock.read)
	function world.join(character: any, isLocal: boolean?): any
		local player = {
			Character = character,
			CharacterAdded = s.fakes.newSignal(),
			CharacterRemoving = s.fakes.newSignal(),
		}
		if isLocal then
			players.LocalPlayer = player
		end
		table.insert(players.list, player)
		return player
	end
	function world.start()
		s.load("src/client/EldoriaRaceGuard.client.luau", environment)
	end
	function world.flush()
		local list = world.delayed
		world.delayed = {}
		for _, entry in ipairs(list) do
			entry.fn()
		end
	end
	function world.frames(count: number)
		for _ = 1, count do
			clock:advance(1 / 60)
			signal:Fire()
		end
	end
	return world
end

local function posed(s: any, character: any): boolean
	return angleBetween(character.joints.RightUpperArm.Transform, s.roblox.CFrame.identity) > 0.5
end
local function expectGuard(s: any, character: any, race: string, weaponType: string, label: string)
	for part, frame in pairs(guardFrames(s, race, weaponType)) do
		local off = angleBetween(frame, character.joints[part].Transform)
		assert(off < 0.2, string.format("%s: %s is %.2f deg off", label, part, off))
	end
	for part, joint in pairs(character.joints) do
		if not table.find(PARTS, part) then
			eq(joint.Transform, s.roblox.CFrame.identity, label .. ": untouched " .. part)
		end
	end
end
local function expectRest(s: any, character: any, label: string)
	for part, joint in pairs(character.joints) do
		eq(joint.Transform, s.roblox.CFrame.identity, label .. ": " .. part)
	end
end

-- World with a running client, the own character and a remote one; `race` is the remote RaceId.
local function watching(s: any, itemId: string?, race: string?): (any, any, any, any)
	local world = newWorld(s)
	local me, other = newCharacter(s), newCharacter(s)
	other.attributes.RaceId = race
	world.join(me, true)
	local player = world.join(other)
	world.start()
	if itemId then
		other.hold(itemId)
	end
	return world, other, player, me
end

case(
	"client: own and remote characters take the stance of their race and weapon and drop it on unequip",
	function(s)
		local world, other, _, me = watching(s, "IronSword", "Orc")
		me.attributes.RaceId = "Elf"
		me.hold("AxeDwarfBearded")
		eq(world.signal:connectionCount(), 2, "one connection per character")
		world.frames(1)
		assert(posed(s, other), "fades in")
		world.frames(60)
		expectGuard(s, other, "Orc", "sword", "remote")
		expectGuard(s, me, "Elf", "axe2h", "own")
		other.hold(nil)
		world.frames(1)
		assert(posed(s, other), "fades out")
		world.frames(60)
		expectRest(s, other, "unequipped")
		eq(world.signal:connectionCount(), 1, "no layer, no connection")
		for _, itemId in ipairs({ "ElderStaff", "NoSuchItem" }) do
			other.hold(itemId)
			world.frames(30)
			expectRest(s, other, itemId)
		end
	end
)

case("client: no RaceId means Human; a changed race or weapon blends without a jump", function(s)
	local world, other = watching(s, "IronSword", nil)
	world.frames(60)
	expectGuard(s, other, "Human", "sword", "no race")
	local function smooth(label: string)
		local before = other.joints.RightUpperArm.Transform
		for _ = 1, 60 do
			world.frames(1)
			local now = other.joints.RightUpperArm.Transform
			assert(angleBetween(before, now) < 45, label .. " jumps")
			before = now
		end
	end
	other.set("RaceId", "Orc")
	smooth("race")
	expectGuard(s, other, "Orc", "sword", "race change")
	other.hold("SpearHalberd")
	smooth("weapon")
	expectGuard(s, other, "Orc", "spear2h", "weapon change")
	other.set("RaceId", "Dwarf")
	world.frames(2)
	other.set("RaceId", "Elf")
	smooth("two changes")
	expectGuard(s, other, "Elf", "spear2h", "last race wins")
end)

case("client: sneaking fades the guard out and back in", function(s)
	local world, other = watching(s, "IronSword", "Dwarf")
	world.frames(60)
	other.set("EldoriaSneaking", true)
	world.frames(60)
	expectRest(s, other, "sneaking")
	eq(world.signal:connectionCount(), 0, "layer removed")
	other.set("EldoriaSneaking", nil)
	world.frames(60)
	expectGuard(s, other, "Dwarf", "sword", "standing again")
end)

case("client: running gives the free left arm back to the run cycle, two hands stay on the haft", function(s)
	local world, other = watching(s, "IronSword", "Orc")
	other.root.AssemblyLinearVelocity = { X = 0, Y = 0, Z = -16 }
	world.frames(90)
	local full = angleBetween(guardFrames(s, "Orc", "sword").LeftUpperArm, s.roblox.CFrame.identity)
	local left = angleBetween(other.joints.LeftUpperArm.Transform, s.roblox.CFrame.identity)
	assert(math.abs(left / full - 0.3) < 0.02, "left arm " .. left / full)
	-- The Animator moves the arm: the run cycle shows through.
	other.joints.LeftUpperArm.Transform = s.roblox.CFrame.fromEulerAnglesYXZ(0.8, 0, 0)
	local before = other.joints.LeftUpperArm.Transform
	world.frames(1)
	assert(other.joints.LeftUpperArm.Transform ~= before, "blended over the new pose")
	other.hold("AxeDwarfBearded")
	world.frames(90)
	local held = guardFrames(s, "Orc", "axe2h").LeftUpperArm
	assert(angleBetween(held, other.joints.LeftUpperArm.Transform) < 0.2, "left hand on the haft")
end)

case("client: a real swing starts and ends in the guard and matches the model of these tests", function(s)
	for _, entry in ipairs({
		{ "Orc", "IronSword", "sword" },
		{ "Elf", "AxeDwarfBearded", "axe2h" },
		{ "Human", "IronSword", "sword" },
	}) do
		local race, itemId, weaponType = entry[1], entry[2], entry[3]
		local world, other = watching(s, itemId, race)
		world.frames(90)
		for step in ipairs(s.animations.weapons[weaponType].steps) do
			local label = race .. " " .. weaponType .. step
			local animator = world.MeleeAnimator.new(other, function() end, function() end, nil, {
				report = function() end,
				isMoving = function()
					return false
				end,
			})
			local tool = other:FindFirstChildOfClass("Tool")
			local writer = world.CharacterJointWriter.forCharacter(other)
			assert(animator:playRemote(tool, weaponType, step, writer), label .. " plays")
			for k = 1, 45 do
				world.frames(1)
				if k / 60 > s.driver.stepDuration(weaponType, step) + s.driver.FADE_OUT then
					break
				end
				for part, frame in pairs(swingFrames(s, race, weaponType, step, k / 60)) do
					local off = angleBetween(frame, other.joints[part].Transform)
					assert(off < 0.3, string.format("%s frame %d %s %.2f deg off", label, k, part, off))
				end
			end
			world.frames(10)
			expectGuard(s, other, race, weaponType, label .. " afterwards")
			animator:destroy()
		end
	end
end)

case("client: without a guard a swing keeps the fixed neutral ends", function(s)
	local world, other = watching(s, "IronSword", "Orc")
	other.set("EldoriaSneaking", true)
	world.frames(60)
	local animator = world.MeleeAnimator.new(
		other,
		function() end,
		function() end,
		nil,
		{ report = function() end }
	)
	animator:playRemote(
		other:FindFirstChildOfClass("Tool"),
		"sword",
		1,
		world.CharacterJointWriter.forCharacter(other)
	)
	for k = 1, 26 do
		world.frames(1)
		local sample: any = nil
		local sweep = s.driver.sweep("Orc", "sword", nil)
		for _, entry in ipairs(s.driver.evaluate("sword", 1, k / 60, nil, sweep)) do
			sample = if entry.part == "RightUpperArm" then entry else sample
		end
		local weight = s.driver.weight(k / 60, s.driver.stepDuration("sword", 1))
		local tuned = toCFrame(s, sample.from):Lerp(toCFrame(s, sample.to), sample.alpha)
		local expected = s.roblox.CFrame.identity:Lerp(tuned, weight)
		assert(angleBetween(expected, other.joints.RightUpperArm.Transform) < 0.2, "frame " .. k)
	end
end)

case("client: death keeps the last pose and drops the layers", function(s)
	local world, other = watching(s, "IronSword", "Orc")
	world.frames(60)
	other.humanoid.Health = 0
	world.frames(3)
	eq(world.signal:connectionCount(), 0, "no layer")
	assert(posed(s, other), "the last pose stays for the ragdoll")
	other.set("RaceId", "Elf")
	world.frames(3)
	eq(world.signal:connectionCount(), 0, "no restart on a dead body")
end)

case("client: beyond 150 studs a remote guard writes nothing, the own one always does", function(s)
	local world, other, _, me = watching(s, "IronSword", "Orc")
	me.hold("IronSword")
	other.root.Position = s.roblox.Vector3.new(400, 3, 0)
	me.root.Position = s.roblox.Vector3.new(400, 3, 0)
	world.frames(60)
	expectRest(s, other, "far away")
	assert(posed(s, me), "own character")
	other.root.Position = s.roblox.Vector3.new(20, 3, 0)
	world.frames(1)
	expectGuard(s, other, "Orc", "sword", "near again")
end)

case(
	"client: replaced joints, streaming and late parts are resolved again; non-R15 bodies stay untouched",
	function(s)
		local world, other = watching(s, "IronSword", "Orc")
		world.frames(60)
		local part = other:FindFirstChild("RightUpperArm")
		detach(other.joints.RightUpperArm)
		other.joints.RightUpperArm = addJoint(s, part, "RightShoulder")
		world.frames(1)
		expectGuard(s, other, "Orc", "sword", "replaced joint keeps the weight")

		local parent = other.Parent
		other.Parent = nil
		other.AncestryChanged:Fire()
		eq(world.signal:connectionCount(), 0, "streamed out")
		other.Parent = parent
		other.AncestryChanged:Fire()
		world.frames(60)
		expectGuard(s, other, "Orc", "sword", "streamed in")

		other.hold(nil)
		world.frames(60)
		detach(other.joints.RightUpperArm)
		other.hold("IronSword")
		world.frames(5)
		eq(world.signal:connectionCount(), 0, "incomplete body")
		eq(other.DescendantAdded:connectionCount(), 1, "waits for parts, no polling")
		other.joints.RightUpperArm = addJoint(s, part, "RightShoulder")
		other.DescendantAdded:Fire(part)
		other.DescendantAdded:Fire(part)
		eq(#world.delayed, 1, "debounced")
		world.flush()
		world.frames(60)
		expectGuard(s, other, "Orc", "sword", "late part")
		eq(other.DescendantAdded:connectionCount(), 0, "wait ended")
	end
)

case("client: leaving disconnects everything", function(s)
	local world, other, player = watching(s, "IronSword", "Orc")
	world.frames(10)
	player.CharacterRemoving:Fire(other)
	expectRest(s, other, "restored")
	world.players.PlayerRemoving:Fire(player)
	eq(world.signal:connectionCount(), 0, "writer")
	for _, event in ipairs({ "ChildAdded", "ChildRemoved", "DescendantAdded" }) do
		eq(other[event]:connectionCount(), 0, event)
	end
	for name, signal in pairs(other.signals) do
		eq(signal:connectionCount(), 0, name)
	end
	eq(player.CharacterAdded:connectionCount() + player.CharacterRemoving:connectionCount(), 0, "player")
end)

-- The weapon model for other case files (LegStanceCases, ShieldPoseCases); the runner only iterates the list part.
local exported: any = cases
exported.kit = {
	RACES = RACES,
	TYPES = TYPES,
	DEFAULT_SCALE = DEFAULT_SCALE,
	ORC_SCALE = ORC_SCALE,
	guardFrames = guardFrames,
	swingFrames = swingFrames,
	-- Sample points { p, r } of the longest weapon of a type in its handle frame.
	envelope = function(s: any, weaponType: string, gripZ: number): { any }
		return s.model.envelopeSamples(s.model.TWO_HANDED[weaponType] or ONE_HANDED[weaponType], gripZ)
	end,
	bodyFrames = bodyFrames,
	clearance = clearance,
	angleBetween = angleBetween,
}

-- ===== haft hand (HaftHand.solve on the CharacterJointWriter above the swing) =====

-- A character with the joint frames and hands of a measured body (KitManifest dwarf), holding the axe of the Dwarf.
local function fittedCharacter(s: any, character: any, rig: any): any
	for _, joint in pairs(character.joints) do
		local frames = rig.joints[joint.Name]
		if frames then
			joint.C0, joint.C1 = frames.c0, frames.c1
		end
	end
	local turn = s.roblox.CFrame.Angles(math.rad(-90), 0, 0)
	local right =
		attach(newInstance(s, "Attachment", "RightGripAttachment"), character:FindFirstChild("RightHand"))
	right.CFrame = rig.rightGrip
	local left =
		attach(newInstance(s, "Attachment", "LeftGripAttachment"), character:FindFirstChild("LeftHand"))
	left.CFrame = s.roblox.CFrame.new(rig.fingers) * turn
	character:FindFirstChild("Head").Size = s.roblox.Vector3.new(1.2, 1.2, 1.2)
	character:FindFirstChild("RightHand").Size = s.roblox.Vector3.new(0.6, 0.8, 0.7)
	character:FindFirstChild("LeftHand").Size = s.roblox.Vector3.new(0.6, 0.8, 0.7)
	return character
end

-- Distance of the left fingers from the haft axis, and where along it (studs from the right fist toward the blade).
local function fingersOnHaft(s: any, rig: any, character: any): (number, number)
	local pose = {}
	for part, joint in pairs(character.joints) do
		pose[part] = joint.Transform
	end
	local f = GuardRigs.frames(s.roblox, rig, pose, s.grips.get("axe"))
	local at = f.handle:PointToObjectSpace(f.LeftHand * rig.fingers)
	return math.sqrt(at.X ^ 2 + at.Y ^ 2), f.gripZ - at.Z
end

case(
	"client: haft hand puts the left fingers on the haft, yields to harvest, and lets go on unequip",
	function(s)
		local rig =
			GuardRigs.fromBody(s.roblox, s.load("src/server/KitManifest.luau", {}).body, "dwarf", { "Dwarf" })
		local world, other = watching(s, nil, "Dwarf")
		fittedCharacter(s, other, rig)
		other.hold("AxeDwarfBearded").Grip = s.roblox.CFrame.new(0, 0, 0.55)
			* s.roblox.CFrame.Angles(math.rad(-70), 0, 0)
		world.frames(60)
		local off, at = fingersOnHaft(s, rig, other)
		assert(off < 0.25, string.format("fingers %.3f off the haft axis", off))
		local range = s.modules.HaftHand.HAFTS.axe2h
		assert(at >= range.min - 0.05 and at <= range.max + 0.05, string.format("grip at %.2f", at))
		-- The row alone (the layer is skipped) is what the left arm does when a harvest clip runs.
		local writer = world.CharacterJointWriter.forCharacter(other)
		local harvest = writer:addLayer({
			order = 80,
			tag = "harvest",
			joints = {},
			apply = function(_: any, below: any): any
				return below
			end,
		})
		world.frames(45)
		for _, part in ipairs({ "LeftUpperArm", "LeftLowerArm", "LeftHand" }) do
			local frame = toCFrame(s, s.guard.get("Dwarf", "axe2h")[part])
			assert(angleBetween(frame, other.joints[part].Transform) < 0.2, "yielded to harvest: " .. part)
		end
		writer:removeLayer(harvest)
		world.frames(30)
		off = fingersOnHaft(s, rig, other)
		assert(off < 0.25, "back on the haft after the harvest")
		other.hold(nil)
		world.frames(60)
		expectRest(s, other, "unequipped")
		eq(world.signal:connectionCount(), 0, "the layers are gone")
	end
)

-- Frames `count` frames and returns the largest turn of one left arm joint between two frames, in degrees.
local LEFT_ARM = { "LeftUpperArm", "LeftLowerArm", "LeftHand" }
-- The fades (0.09 s, 0.1 s on a yield) turn a joint by 17 % of the way per 60 fps frame: 18.6 degrees of the 117 degrees of
-- the hand on this body (measured). The old layer dropped the whole way (117 degrees) in one frame.
local LEFT_STEP_MAX = 30
local function leftSteps(world: any, character: any, count: number): number
	local last = {}
	for _, part in ipairs(LEFT_ARM) do
		last[part] = character.joints[part].Transform
	end
	local worst = 0
	for _ = 1, count do
		world.frames(1)
		for _, part in ipairs(LEFT_ARM) do
			local now = character.joints[part].Transform
			worst = math.max(worst, angleBetween(last[part], now))
			last[part] = now
		end
	end
	return worst
end

-- A dwarf kit body holding the two-handed axe, settled in the guard; `grip` sets the grip of any Tool held later.
local function haftWorld(s: any): (any, any, any, (string?) -> any)
	local rig =
		GuardRigs.fromBody(s.roblox, s.load("src/server/KitManifest.luau", {}).body, "dwarf", { "Dwarf" })
	local world, other = watching(s, nil, "Dwarf")
	fittedCharacter(s, other, rig)
	local function hold(itemId: string?): any
		local tool = other.hold(itemId)
		if tool then
			tool.Grip = s.roblox.CFrame.new(0, 0, 0.55) * s.roblox.CFrame.Angles(math.rad(-70), 0, 0)
		end
		return tool
	end
	hold("AxeDwarfBearded")
	world.frames(60)
	return world, other, rig, hold
end

local function expectSmooth(world: any, other: any, count: number, label: string)
	local worst = leftSteps(world, other, count)
	assert(
		worst <= LEFT_STEP_MAX,
		string.format("%s: the left arm turned %.1f degrees in one frame", label, worst)
	)
end

case(
	"client: haft hand fades out on unequip, a swap to a one-handed weapon and a yield without a jump",
	function(s)
		local world, other, rig, hold = haftWorld(s)
		-- unequip: the arm must not drop to the baked row in one frame
		hold(nil)
		expectSmooth(world, other, 60, "unequip")
		expectRest(s, other, "unequipped")
		-- 2h -> 1h and back
		hold("AxeDwarfBearded")
		world.frames(60)
		hold("IronSword")
		expectSmooth(world, other, 60, "2h to 1h")
		hold("AxeDwarfBearded")
		expectSmooth(world, other, 60, "1h to 2h")
		assert((fingersOnHaft(s, rig, other)) < 0.25, "on the haft again")
		-- yield to a harvest clip and release
		local writer = world.CharacterJointWriter.forCharacter(other)
		local harvest = writer:addLayer({
			order = 80,
			tag = "harvest",
			joints = {},
			apply = function(_: any, below: any): any
				return below
			end,
		})
		expectSmooth(world, other, 45, "yield")
		for _, part in ipairs(LEFT_ARM) do
			local frame = toCFrame(s, s.guard.get("Dwarf", "axe2h")[part])
			assert(angleBetween(frame, other.joints[part].Transform) < 0.2, "faded to the row: " .. part)
		end
		writer:removeLayer(harvest)
		expectSmooth(world, other, 30, "release")
		assert((fingersOnHaft(s, rig, other)) < 0.25, "on the haft after the release")
	end
)

case(
	"client: haft hand crossfades 2h/2h swaps, a re-measure, a re-equip mid-fade and replaced joints",
	function(s)
		local world, other, rig, hold = haftWorld(s)
		hold("SwordOrcSlab")
		expectSmooth(world, other, 60, "axe to sword2h")
		hold("HammerOrcMaul")
		expectSmooth(world, other, 60, "sword2h to hammer2h")
		hold("AxeDwarfBearded")
		world.frames(60)
		-- the fade of an unequip is still running when the next weapon is drawn
		hold(nil)
		world.frames(4)
		hold("AxeDwarfBearded")
		expectSmooth(world, other, 60, "re-equip mid-fade")
		assert((fingersOnHaft(s, rig, other)) < 0.25, "on the haft after the re-equip")
		-- a changed grip is measured again
		local tool = other:FindFirstChildOfClass("Tool")
		tool.Grip = s.roblox.CFrame.new(0, 0, 0.9) * s.roblox.CFrame.Angles(math.rad(-55), 0, 0)
		expectSmooth(world, other, 60, "re-measure")
		-- a replaced joint restarts the guard; the haft hand carries its weight and its last arm over
		local part = other:FindFirstChild("RightUpperArm")
		local old = other.joints.RightUpperArm
		local joint = addJoint(s, part, "RightShoulder")
		joint.C0, joint.C1 = old.C0, old.C1
		detach(old)
		other.joints.RightUpperArm = joint
		expectSmooth(world, other, 60, "replaced joint")
		eq(world.signal:connectionCount(), 1, "one connection, no second guard")
		hold(nil)
		expectSmooth(world, other, 60, "unequip after the replacement")
		expectRest(s, other, "unequipped")
	end
)

return exported
