--!strict
-- The library sword cuts: CombatClips (retiming of the REAL converted clips), the choice of the clip in the REAL
-- MeleeAnimator on fake characters, and the server switch. Lune only, no Studio run.
-- Subject: the one of ShieldStrikeCases plus { combat = CombatClips, sample = PoseSample }.
type Case = { name: string, run: (any) -> () }

local kit = (require("./MovementPoseCases") :: any).kit
local angleBetween = (require("./RaceGuardCases") :: any).kit.angleBetween
local stance = (require("./LegStanceCases") :: any).kit
local shield = (require("./ShieldPoseCases") :: any).kit
local checksum = (require("./MeleePathReportCases") :: any).checksum
local sword = (require("./SwordGuardCases") :: any).kit

local SERVER = "src/server/EldoriaLibraryCombat.server.luau"
local SWITCH = "EldoriaLibraryCombat"
local CLIPS = { "CombatSliceDiagonal", "CombatSliceHorizontal", "CombatChop" }
local DIRECTIONAL = "swordDirectional"
local DIRECTIONAL_CLIPS = { "CombatSwordRight", "CombatSwordLeft", "CombatSwordOverhead" }
local DIRECTIONAL_LEAD = { 0.2, 0.2, 0.32 } -- seconds; the overhead cut starts furthest from the guard
-- Pinned pairs: when the retimed clips change, bump CombatClips.REV / DIRECTIONAL_REV and update both.
local PINNED = { rev = 101, checksum = "4b4d0007" }
local PINNED_DIRECTIONAL = { rev = 103, checksum = "7f8369d9" }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "library cuts: " .. name, run = run })
end

local function cframe(s: any, pose: any): any
	return s.CFrame.new(pose.x, pose.y, pose.z)
		* s.CFrame.fromEulerAnglesYXZ(math.rad(pose.rx), math.rad(pose.ry), math.rad(pose.rz))
end

-- What the client shows for a sample.
local function shown(s: any, sample: any): any
	return cframe(s, sample.from):Lerp(cframe(s, sample.to), sample.alpha)
end

case("steps 1 to 3 are the three clips and pass MeleePoseData.validate", function(s)
	for step, name in ipairs(CLIPS) do
		local clip = s.combat.get("sword", step)
		expect(clip.name == name, "step " .. step .. " is " .. tostring(clip.name))
		local config = s.animations.weapons.sword.steps[step]
		local errors = s.melee.validate("sword", step, clip, config.hitDelay, config.duration)
		expect(#errors == 0, table.concat(errors, "; "))
		local first, last = clip.keyframes[1], clip.keyframes[#clip.keyframes]
		expect(first.neutral == true and last.neutral == true, name .. " neutral ends")
		expect(s.combat.get("sword", step) == clip, "built once")
	end
	expect(s.combat.get("sword", 4) == nil and s.combat.get("sword", nil) == nil, "no other step")
	expect(s.combat.get("axe", 1) == nil and s.combat.get("sword2h", 1) == nil, "no other weapon")
end)

case("markers and duration are exactly those of the replaced clip, and Hit shows the source Hit", function(s)
	for step in ipairs(CLIPS) do
		local source, normal = s.combat.SOURCES[step], s.melee.get("sword", step)
		local got = s.driver.markers("sword", step, s.driver.LIBRARY)
		local anchors = s.combat.anchors(source, normal.markers)
		for _, name in ipairs(s.melee.MARKER_ORDER) do
			expect(got[name] == normal.markers[name], step .. " " .. name)
			if name ~= "End" then
				expect(s.combat.warp(anchors, source.markers[name]) == got[name], step .. " warp " .. name)
			end
		end
		expect(
			s.driver.stepDuration("sword", step, s.driver.LIBRARY) == s.driver.stepDuration("sword", step),
			"duration"
		)
	end
end)

case("retimed(warp(t)) equals source(t) for every part, also between sparse keys", function(s)
	local subjects: { any } = {}
	for step, name in ipairs(CLIPS) do
		table.insert(
			subjects,
			{ name = name, source = s.combat.SOURCES[step], clip = s.combat.get("sword", step) }
		)
	end
	for step, name in ipairs(DIRECTIONAL_CLIPS) do
		local cut = s.combat.DIRECTIONAL[step]
		local clip = s.combat.retime(cut.source, cut.markers, cut.timing) -- before its corrections
		table.insert(subjects, { name = name, source = cut.source, clip = clip, timing = cut.timing })
	end
	for _, subject in ipairs(subjects) do
		local name, source, clip = subject.name, subject.source, subject.clip
		local parts = s.melee.partsUsed(source)
		expect(#parts == 15, name .. " keys " .. #parts .. " parts")
		local anchors = s.combat.anchors(source, clip.markers, subject.timing)
		local previous = -1
		for index = 0, 700 do
			local t = source.duration * index / 700
			local at = s.combat.warp(anchors, t)
			expect(at > previous, "the warp increases")
			previous = at
			local want = s.sample.keyframes(source.keyframes, parts, t)
			local got = s.sample.keyframes(clip.keyframes, parts, at)
			expect(#want == #parts and #got == #parts, "all parts")
			for i, sample in ipairs(want) do
				local a, b = shown(s, sample), shown(s, got[i])
				local label = string.format("%s %s t=%.3f", name, sample.part, t)
				expect(angleBetween(a, b) < 0.1, label .. " turn")
				expect((a.Position - b.Position).Magnitude < 1e-3, label .. " position")
			end
		end
	end
end)

case("a sparse part is split at the anchors; the inputs stay as they were", function(s)
	local source = {
		name = "Sparse",
		description = "",
		markers = { TrailOn = 0.4, Hit = 0.5, TrailOff = 0.6, End = 1 },
		keyframes = {
			{ time = 0, easing = "Linear", poses = { Head = { ry = 0 } } },
			{ time = 1, easing = "Linear", poses = { Head = { ry = 100 } } },
		},
	}
	local markers = { TrailOn = 0.1, Hit = 0.12, TrailOff = 0.3, End = 0.5 }
	local clip = s.combat.retime(source, markers)
	expect(#clip.keyframes == 7, "two neutral keys and five anchors, got " .. #clip.keyframes)
	for index, degrees in ipairs({ 0, 40, 50, 60, 100 }) do
		local key = clip.keyframes[index + 1]
		expect(math.abs(key.poses.Head.ry - degrees) < 1e-6, "anchor " .. index)
	end
	expect(#source.keyframes == 2 and source.keyframes[1].poses.Head.ry == 0, "source unchanged")
	expect(clip.markers ~= markers, "markers copied")
	local late = s.combat.retime(source, markers, { lead = 0.05, tail = 0.15 })
	expect(late.keyframes[2].time == 0.05 and late.keyframes[6].time == 0.35, "lead and tail are data")
	local anchors = {
		{ source = 0.2, target = 0.05 },
		{ source = 0.4, target = 0.1 },
		{ source = 0.5, target = 0.12 },
		{ source = 0.6, target = 0.3 },
		{ source = 1, target = 0.4 },
	}
	expect(s.combat.anchors(source, markers, { anchors = anchors }) == anchors, "the anchor list is data")
	expect(
		not pcall(s.combat.retime, source, { TrailOn = 0.02, Hit = 0.1, TrailOff = 0.2, End = 0.5 }),
		"order"
	)
end)

case("driver: the variant exists for the sword only and leaves every other lookup alone", function(s)
	local driver = s.driver
	expect(driver.LIBRARY_SWITCH == SWITCH, "switch name")
	for step = 1, 3 do
		expect(driver.libraryVariant("sword", step) == driver.LIBRARY, "sword " .. step)
		expect(not driver.ownsBody("sword", step, driver.LIBRARY), "keeps the grip turn of the race")
	end
	for _, weaponType in ipairs({ "swordDirectional", "sword2h", "axe", "dagger", "spear" }) do
		expect(driver.libraryVariant(weaponType, 1) == nil, weaponType)
	end
	expect(driver.libraryVariant("sword", 4) == nil and driver.libraryVariant(nil, nil) == nil, "no step")
	expect(driver.poseRev("sword", driver.LIBRARY) == s.combat.REV, "revision")
	expect(driver.poseRev("sword") == s.melee.POSE_REV, "normal revision")
	expect(driver.variant("sword", 1, false, "Human") == nil, "the shield rule does not know it")
end)

case("the retimed clips are pinned to their revisions by checksums", function(s)
	local combo, directional = {}, {}
	for step = 1, 3 do
		combo[step] = s.combat.get("sword", step)
		directional[step] = s.combat.getDirectional(DIRECTIONAL, step)
	end
	local a, b = checksum(combo), checksum(directional)
	expect(s.combat.REV == PINNED.rev and a == PINNED.checksum, "combo clips changed, checksum=" .. a)
	expect(
		s.combat.DIRECTIONAL_REV == PINNED_DIRECTIONAL.rev and b == PINNED_DIRECTIONAL.checksum,
		"directional clips changed, checksum=" .. b
	)
end)

-- ===== the directional cuts =====

case("directional: right, left and overhead are valid clips with Hit at the end of the wind-up", function(s)
	local steps = s.race.modules.DirectionalSwing.STEPS
	expect(steps.right == 1 and steps.left == 2 and steps.overhead == 3 and steps.thrust == 4, "steps")
	for step, name in ipairs(DIRECTIONAL_CLIPS) do
		local source = s.combat.DIRECTIONAL[step].source
		local clip = s.combat.getDirectional(DIRECTIONAL, step)
		expect(clip.name == name and source.name == name, "step " .. step .. " is " .. tostring(clip.name))
		expect(s.combat.getDirectional(DIRECTIONAL, step) == clip, "built once")
		local errors = s.directional.validate(clip)
		expect(#errors == 0, name .. ": " .. table.concat(errors, "; "))

		local got, from = s.driver.markers(DIRECTIONAL, step, s.driver.DIRECTIONAL_LIBRARY), source.markers
		expect(got.Hit == s.rules.WINDUP, name .. " Hit")
		expect(got.End <= 0.87, name .. " End")
		expect(math.abs((got.Hit - got.TrailOn) - (from.Hit - from.TrailOn)) < 1e-9, name .. " TrailOn")
		expect(math.abs((got.TrailOff - got.Hit) - (from.TrailOff - from.Hit)) < 1e-9, name .. " TrailOff")
		expect(
			s.driver.stepDuration(DIRECTIONAL, step, s.driver.DIRECTIONAL_LIBRARY) == got.End,
			name .. " duration"
		)
		local keys = clip.keyframes
		expect(math.abs(keys[2].time - DIRECTIONAL_LEAD[step]) < 1e-9, name .. " lead")
		expect(got.End - keys[#keys - 1].time > 0.15, name .. " has a blend back to the guard")
	end
end)

case(
	"directional: no part turns more than 15 degrees per frame in the blends from and to the guard",
	function(s)
		local variant = s.driver.DIRECTIONAL_LIBRARY
		for step, name in ipairs(DIRECTIONAL_CLIPS) do
			local keys = s.combat.getDirectional(DIRECTIONAL, step).keyframes
			for _, span in ipairs({ { 0, keys[2].time }, { keys[#keys - 1].time, keys[#keys].time } }) do
				local previous = nil
				for index = 0, 40 do
					local time = span[1] + (span[2] - span[1]) * index / 40
					local now = s.driver.evaluate(DIRECTIONAL, step, time, variant)
					for i, sample in ipairs(previous or {}) do
						local turn = angleBetween(shown(s, sample), shown(s, now[i]))
						local perFrame = turn / ((span[2] - span[1]) / 40) / 60
						expect(
							perFrame < 15,
							string.format("%s %s %.1f at %.3f", name, sample.part, perFrame, time)
						)
					end
					previous = now
				end
			end
		end
	end
)

case(
	"directional: the thrust falls back to the normal clip; the variant belongs to the directional sword only",
	function(s)
		local driver = s.driver
		local variant = driver.DIRECTIONAL_LIBRARY
		for step = 1, 3 do
			expect(driver.directionalLibraryVariant(DIRECTIONAL, step) == variant, "step " .. step)
			expect(
				driver.poseRev(DIRECTIONAL, variant, step) == s.combat.DIRECTIONAL_REV,
				"revision " .. step
			)
			expect(driver.libraryVariant(DIRECTIONAL, step) == nil, "not through the switch of the combo")
			expect(not driver.ownsBody(DIRECTIONAL, step, variant), "owns no body")
		end
		expect(driver.directionalLibraryVariant(DIRECTIONAL, 4) == nil, "no thrust")
		expect(driver.directionalLibraryVariant("sword", 1) == nil, "no combo sword")
		expect(driver.directionalLibraryVariant(nil, nil) == nil, "no step")
		expect(driver.poseRev(DIRECTIONAL, variant, 4) == s.directional.POSE_REV, "thrust revision")
		expect(driver.poseRev(DIRECTIONAL, variant) == s.directional.POSE_REV, "without a step")
		expect(driver.poseRev("sword", variant, 1) == s.melee.POSE_REV, "combo revision")
		for weaponType, step in pairs({ [DIRECTIONAL] = 4, sword = 1 }) do
			local got, normal = driver.markers(weaponType, step, variant), driver.markers(weaponType, step)
			for _, name in ipairs(s.melee.MARKER_ORDER) do
				expect(got[name] == normal[name], weaponType .. " " .. name)
			end
			expect(
				checksum(driver.evaluate(weaponType, step, 0.3, variant))
					== checksum(driver.evaluate(weaponType, step, 0.3)),
				weaponType .. " pose"
			)
		end
	end
)

-- ===== the corrections of the directional cuts =====

local DIRECTIONS = { "right", "left", "overhead" }
local CLEAR = 0.3 -- studs of the sword to ground, trunk and legs, head and left arm
local WINDOW = { 0.2, 0.71 } -- seconds: from the first pose of the clip (overhead: during the blend) to the last one
local FRAME = 4 -- samples of 1/240 s in a frame of 1/60 s
local POP = { joint = 60, roll = 45, total = 90 } -- degrees per frame, the limits of the swings
local WRIST = 62 -- degrees between hand and lower arm while the clip shows, the smallest maximum of the converted clips
local TURN = { 18, 42, 32 } -- largest correction of a joint per cut, degrees: measured 17, 41 and 31
-- Blade direction at Hit in root space (right = +x, up = +y, forward = -z), without and with the corrections.
local HIT_BLADE: { { { number } } } = {
	{ { -0.25, 0.05, -0.97 }, { -0.23, 0.05, -0.97 } },
	{ { 0.25, -0.16, -0.95 }, { 0.26, -0.16, -0.95 } },
	{ { -0.05, -0.01, -1 }, { 0.02, 0.11, -0.99 } },
}
local LEAD_SPEED = 150 -- studs/s, highest speed of the tip before the overhead clip starts: measured 145 (Dwarf), 245 with a lead of 0.2 s

local measured: { any }? = nil

local function rows(frame: any): any
	local _, _, _, a, b, c, d, e, f, g, h, i = frame:GetComponents()
	return { { a, b, c }, { d, e, f }, { g, h, i } }
end

-- The Tool as the server hands it to an Orc: the REAL RaceToolGrip turns Tool.Grip and publishes EldoriaGripTurn. Returns
-- the body entry whose sword is held by that Tool.Grip.
local function turnGrip(s: any, client: any, tool: any, entry: any): any
	local module = s.load("src/server/RaceToolGrip.luau", {
		game = {
			GetService = function(): any
				return { Eldoria = { WeaponGrips = s.grips } }
			end,
		},
		CFrame = s.CFrame,
		require = function(target: any): any
			return target
		end,
	})
	local attributes: { [string]: any } = { _ItemId = "IronSword", EldoriaVisualStatus = "Prototype" }
	function tool.GetAttribute(_: any, name: string): any
		return attributes[name]
	end
	function tool.SetAttribute(_: any, name: string, value: any)
		attributes[name] = value
	end
	local grip = s.grips.get("sword")
	local base = s.CFrame.new(0, 0, grip.gripPosZ) * s.CFrame.Angles(math.rad(grip.gripPitchDeg), 0, 0)
	tool.Grip = base
	module.remember(tool, entry.race)
	expect(attributes[module.TURN_ATTRIBUTE] == 20, "turn published")
	expect(math.abs(angleBetween(base, tool.Grip) - 20) < 0.01, "Tool.Grip turned with it")
	tool:GetAttributeChangedSignal(module.TURN_ATTRIBUTE):fire()
	client.frames(90)
	local turned = table.clone(entry)
	turned.name = entry.name .. " turned grip"
	turned.grip = entry.grip * base * tool.Grip:Inverse() -- Handle = hand * attachment * Grip:Inverse()
	return turned
end

-- Every directional cut on a block and a measured body of every race, standing, through the real scripts and the real choice
-- of the clip: guard below, race lean, stance legs. The Orc also with his turned grip. Measured once for all cases.
local function measure(s: any): { any }
	if measured then
		return measured
	end
	local out = {}
	local subjects: { any } = {}
	for _, entry in ipairs(sword.bodiesOf(s, true)) do
		table.insert(subjects, { entry = entry, turned = false })
		if entry.race == "Orc" then
			table.insert(subjects, { entry = entry, turned = true })
		end
	end
	for _, subject in ipairs(subjects) do
		for step, direction in ipairs(DIRECTIONS) do
			local entry = subject.entry
			local client, character = sword.armed(s, entry.race, entry.body)
			local animator = sword.animatorOf(s, client, character)
			local tool = character:FindFirstChildOfClass("Tool")
			if subject.turned then
				entry = turnGrip(s, client, tool, entry)
			end
			local writer = client.writers.forCharacter(character)
			expect(animator:playDirectional(tool, direction, 0, s.rules.WINDUP, writer), "started")
			local run = animator.procedural
			expect(run.variant == s.driver.DIRECTIONAL_LIBRARY, entry.name .. " plays the library cut")
			expect((run.gripTurn ~= nil) == subject.turned, entry.name .. " wrist turn")
			local result: any = {
				name = entry.name .. " " .. direction,
				step = step,
				low = {},
				at = {},
				joint = 0,
				roll = 0,
				total = 0,
				bend = 0,
				lead = 0,
			}
			local clip = s.combat.getDirectional(DIRECTIONAL, step)
			local first, last = clip.keyframes[2].time, clip.keyframes[#clip.keyframes - 1].time
			local history: { any } = {}
			for index = 0, math.ceil((clip.markers.End + s.driver.FADE_OUT) * 60 * FRAME) do
				if index > 0 then
					client.frames(1, 1 / (60 * FRAME))
				end
				local time = index / (60 * FRAME)
				local joints = kit.transformsOf(character)
				local now = sword.swordOf(s, entry, joints)
				history[index] = { joints = joints, handle = rows(now.handle), tip = now.tip }
				if time >= WINDOW[1] - 1e-6 and time <= WINDOW[2] + 1e-6 then
					for group, distance in pairs(sword.clearance(s, entry, now)) do
						if distance < (result.low[group] or math.huge) then
							result.low[group], result.at[group] = distance, time
						end
					end
				end
				if math.abs(time - s.rules.WINDUP) < 1e-6 then
					result.blade = now.blade
				end
				if time >= first and time <= last then
					local hand, arm = now.frames.RightHand.UpVector, now.frames.RightLowerArm.UpVector
					result.bend = math.max(result.bend, math.deg(math.acos(math.clamp(hand:Dot(arm), -1, 1))))
				end
				if index > 0 and time <= first then
					local moved = (now.tip - history[index - 1].tip).Magnitude * 60 * FRAME
					result.lead = math.max(result.lead, moved)
				end
				local before = history[index - FRAME]
				if before then
					for part, joint in pairs(joints) do
						if string.find(part, "Arm") or string.find(part, "Hand") or part == "Head" then
							local turned = angleBetween(before.joints[part], joint)
							result.joint = math.max(result.joint, math.min(turned, 360 - turned))
						end
					end
					local roll, total = s.race.model.handleTurn(before.handle, history[index].handle)
					result.roll, result.total = math.max(result.roll, roll), math.max(result.total, total)
				end
			end
			animator:destroy()
			table.insert(out, result)
		end
	end
	measured = out
	return out
end

case("directional corrections: turns on top of the retimed clip, nothing else changes", function(s)
	for step, name in ipairs(DIRECTIONAL_CLIPS) do
		local cut = s.combat.DIRECTIONAL[step]
		local bare = s.combat.retime(cut.source, cut.markers, cut.timing)
		local untouched = checksum(bare)
		local clip = s.combat.correct(bare, cut.corrections)
		expect(checksum(bare) == untouched, name .. " input unchanged")
		expect(
			checksum(clip) == checksum(s.combat.getDirectional(DIRECTIONAL, step)),
			name .. " is what the driver gets"
		)
		expect(checksum(s.combat.correct(bare, {})) == untouched, name .. " without corrections")
		expect(#clip.keyframes == #bare.keyframes and clip.markers == bare.markers, name .. " times")

		local corrected: { [string]: boolean } = {}
		local previous = 0
		for _, correction in ipairs(cut.corrections) do
			expect(correction.time > previous, name .. " corrections in order")
			previous = correction.time
			for part, turn in pairs(correction.turns) do
				corrected[part] = true
				local _, angle =
					cframe(s, { x = 0, y = 0, z = 0, rx = turn[1], ry = turn[2], rz = turn[3] }):ToAxisAngle()
				local label = string.format("%s %s %.3f: %.1f", name, part, correction.time, math.deg(angle))
				expect(math.deg(angle) <= TURN[step], label)
			end
		end
		local parts = s.melee.partsUsed(clip)
		for index, key in ipairs(clip.keyframes) do
			expect(key.time == bare.keyframes[index].time, name .. " key time")
			local want = s.sample.keyframes(bare.keyframes, parts, key.time)
			local got = s.sample.keyframes(clip.keyframes, parts, key.time)
			for i, sample in ipairs(want) do
				local turned = angleBetween(shown(s, sample), shown(s, got[i]))
				local limit = if corrected[sample.part] and not key.neutral then TURN[step] else 0
				local label = string.format("%s %s at %.3f: %.1f", name, sample.part, key.time, turned)
				expect(turned <= limit + 0.1, label)
				expect((shown(s, sample).Position - shown(s, got[i]).Position).Magnitude < 1e-6, label)
				if corrected[sample.part] then
					expect(key.poses[sample.part], label .. " has a key of its own")
				end
			end
		end
	end
end)

case("directional corrections: linear between the entries, held outside them, per part", function(s)
	local keyframes: { any } = {
		{ time = 0, easing = "Linear", poses = { Head = {}, RightHand = {} }, neutral = true },
		{ time = 0.1, easing = "Linear", poses = { Head = { ry = 10 }, RightHand = { rx = 5 } } },
		{ time = 0.2, easing = "Linear", poses = { RightHand = { rx = 5 } } },
		{ time = 0.3, easing = "Linear", poses = { RightHand = { rx = 5 } } },
		{ time = 0.4, easing = "Linear", poses = { RightHand = { rx = 5 } } },
		{ time = 0.5, easing = "Linear", poses = { Head = { ry = 50 }, RightHand = { rx = 5 } } },
		{ time = 0.6, easing = "Linear", poses = { Head = {}, RightHand = {} }, neutral = true },
	}
	local bare = {
		name = "Sparse",
		description = "",
		markers = { TrailOn = 0.2, Hit = 0.3, TrailOff = 0.4, End = 0.6 },
		keyframes = keyframes,
	}
	local corrections: { any } = {
		{ time = 0.2, turns = { Head = { 0, 4, 0 }, RightHand = { 1, 0, 0 } } },
		{ time = 0.3, turns = { RightHand = { 9, 0, 0 } } },
		{ time = 0.4, turns = { Head = { 0, 8, 0 } } },
	}
	local clip = s.combat.correct(bare, corrections)
	for index, want in ipairs({ { 0, 0 }, { 14, 6 }, { 24, 6 }, { 36, 14 }, { 48, 14 }, { 58, 14 }, { 0, 0 } }) do
		local poses = clip.keyframes[index].poses
		expect(math.abs((poses.Head.ry or 0) - want[1]) < 1e-6, "Head " .. index)
		expect(math.abs((poses.RightHand.rx or 0) - want[2]) < 1e-6, "RightHand " .. index)
	end
	expect(bare.keyframes[3].poses.Head == nil, "input unchanged")
end)

case(
	"directional corrections: standing, the sword stays 0.3 studs off ground, body, head and left arm, all races",
	function(s)
		local failures: { string } = {}
		local results = measure(s)
		expect(#results == 30, "3 cuts for 4 races on 2 bodies, the Orc with both grips, got " .. #results)
		for _, result in ipairs(results) do
			for _, group in ipairs({ "ground", "body", "head", "left" }) do
				if not (result.low[group] >= CLEAR) then
					table.insert(
						failures,
						string.format(
							"%s %s %.2f at %.3f",
							result.name,
							group,
							result.low[group],
							result.at[group]
						)
					)
				end
			end
		end
		expect(#failures == 0, table.concat(failures, "; "))
	end
)

case("directional corrections: the blade at Hit points where the clip points it", function(s)
	local function off(a: any, b: { number }): number
		return math.deg(math.acos(math.clamp(a:Dot(s.Vector3.new(b[1], b[2], b[3]).Unit), -1, 1)))
	end
	for _, result in ipairs(measure(s)) do
		local wanted = HIT_BLADE[result.step]
		local blade = result.blade
		local text = string.format("%s: %.2f %.2f %.2f", result.name, blade.X, blade.Y, blade.Z)
		expect(off(blade, wanted[2]) < 2, text .. " moved off the pinned direction")
		expect(off(blade, wanted[1]) < 10, text .. " is too far from the clip")
	end
end)

case(
	"directional corrections: no pop in the whole swing, no wrist beyond the clips, a calmer overhead lead",
	function(s)
		for _, result in ipairs(measure(s)) do
			local text = string.format(
				"%s joint %.1f roll %.1f total %.1f wrist %.1f lead %.0f",
				result.name,
				result.joint,
				result.roll,
				result.total,
				result.bend,
				result.lead
			)
			expect(result.joint <= POP.joint and result.roll <= POP.roll and result.total < POP.total, text)
			expect(result.bend <= WRIST, text)
			expect(result.step ~= 3 or result.lead <= LEAD_SPEED, text)
		end
	end
)

-- ===== the real MeleeAnimator =====

-- options: { on, shield, sneaking, race, noWorkspace, noWatch }. The animator, its character, tool and world.
local function fighter(s: any, options: any): any
	local race = options.race or "Human"
	local character = stance.newFighter(s, race, nil)
	if options.shield then
		shield.wear(character, "WoodenShield")
	end
	character.attributes.EldoriaSneaking = options.sneaking
	local client = stance.newWorld(s, { character })
	character.hold("IronSword")
	client.frames(90)
	local world: any = { on = options.on, reports = {}, client = client, character = character }
	local modules: any = s.race.modules
	local animators = s.load("src/client/MeleeAnimator.luau", {
		game = {
			GetService = function(): any
				return { Eldoria = modules }
			end,
		},
		workspace = if options.noWorkspace
			then nil
			else {
				GetAttribute = function(_: any, name: string): any
					expect(name == SWITCH, "reads " .. name)
					return world.on
				end,
			},
		CFrame = s.CFrame,
		script = {
			Parent = {
				WaitForChild = function(): any
					return if options.noWatch then nil else client.shieldWatch
				end,
			},
		},
		require = function(target: any): any
			return target
		end,
		os = {
			clock = function(): number
				return client.time
			end,
		},
		task = { delay = function() end },
	})
	local function noop() end
	world.writer = client.writers.forCharacter(character)
	world.tool = character:FindFirstChildOfClass("Tool")
	world.animator = animators.new(character, noop, noop, world.writer, {
		report = function(info: any)
			table.insert(world.reports, info)
		end,
		isMoving = function(): boolean
			return false
		end,
	})
	return world
end

local function started(world: any, weaponType: string, step: number): string?
	expect(world.animator:playRemote(world.tool, weaponType, step, world.writer), "started")
	return world.animator.procedural.variant
end

case("off, absent or not exactly true: the normal clips, for the own swing and other players", function(s)
	for _, options in
		ipairs({ {}, { on = false }, { on = "yes" }, { on = 1 }, { noWorkspace = true } } :: { any })
	do
		local world = fighter(s, options)
		for step = 1, 3 do
			expect(started(world, "sword", step) == nil, "remote step " .. step)
			world.client.frames(50)
		end
		for step = 1, 3 do
			expect(world.animator:swing(world.tool, "sword", 0.6), "handled")
			local run = world.animator.procedural
			expect(run.stepIndex == step and run.variant == nil, "own step " .. step)
			expect(world.reports[step].poseRev == s.melee.POSE_REV, "revision")
			world.client.frames(50)
		end
		world.animator:destroy()
	end
end)

case("on: own swings and those of other players play the library cuts, latched per swing", function(s)
	for _, race in ipairs({ "Human", "Elf", "Dwarf", "Orc" }) do
		local world = fighter(s, { on = true, race = race })
		local character, client = world.character, world.client
		for step = 1, 3 do
			expect(started(world, "sword", step) == s.driver.LIBRARY, race .. " remote " .. step)
			client.frames(50)
		end
		for step = 1, 3 do
			expect(world.animator:swing(world.tool, "sword", 0.6), "handled")
			local run = world.animator.procedural
			expect(run.stepIndex == step and run.variant == s.driver.LIBRARY, race .. " own " .. step)
			expect(world.reports[step].poseRev == s.combat.REV, "revision")
			world.on = false -- latched
			client.frames(math.floor(run.markers.Hit * 60 + 0.5))
			expect(run.variant == s.driver.LIBRARY, "latched")
			for _, sample in ipairs(s.driver.evaluate("sword", step, run.elapsed, s.driver.LIBRARY)) do
				if sample.part == "RightLowerArm" then
					local joint = character.joints.RightLowerArm.Transform
					expect(angleBetween(shown(s, sample), joint) < 0.2, race .. " elbow " .. step)
				end
			end
			world.on = true
			client.frames(50)
		end
		world.animator:destroy()
	end
end)

case("on: shield clip, sneaking and other weapons are unchanged", function(s)
	local driver = s.driver
	local shielded = fighter(s, { on = true, shield = true })
	expect(started(shielded, "sword", 3) == driver.SHIELD, "shield clip wins")
	expect(started(shielded, "sword", 1) == driver.LIBRARY, "a step without a shield clip")
	shielded.animator:destroy()

	local sneaking = fighter(s, { on = true, sneaking = true })
	for step = 1, 3 do
		expect(started(sneaking, "sword", step) == nil, "sneaking " .. step)
	end
	sneaking.animator:destroy()

	local world = fighter(s, { on = true })
	for _, weaponType in ipairs({ "axe", "dagger", "sword2h" }) do
		expect(started(world, weaponType, 1) == nil, weaponType)
	end
	world.animator:destroy()
end)

case("every part leaves the pose below and is back in it after the swing, combo and directional", function(s)
	for _, weaponType in ipairs({ "sword", DIRECTIONAL }) do
		local world = fighter(s, { on = true })
		local before = kit.transformsOf(world.character)
		for step = 1, 3 do
			local variant = started(world, weaponType, step)
			expect(variant == s.driver.LIBRARY or variant == s.driver.DIRECTIONAL_LIBRARY, "library cut")
			local run = world.animator.procedural
			world.client.frames(1)
			for part in pairs(run.joints) do
				local blend = run.blends[part]
				expect(blend and blend.from == nil, weaponType .. " " .. part .. " starts in the pose below")
			end
			expect(run.blends.LeftUpperLeg and run.blends.RightHand, "legs and arms")
			world.client.frames(66)
			expect(world.animator.procedural == nil, "over")
			for part, transform in pairs(kit.transformsOf(world.character)) do
				local label = string.format("%s %d %s is back", weaponType, step, part)
				expect(angleBetween(before[part], transform) < 1, label)
			end
		end
		world.animator:destroy()
	end
end)

-- ===== the real choice of the directional cuts =====

-- Starts a directional swing and checks its variant and the revision it reports.
local function swings(s: any, world: any, direction: string, wanted: string?, label: string)
	local step = s.race.modules.DirectionalSwing.STEPS[direction]
	label ..= " " .. direction
	expect(world.animator:playDirectional(world.tool, direction, 0, s.rules.WINDUP, world.writer), label)
	local run, report = world.animator.procedural, world.reports[#world.reports]
	expect(run.stepIndex == step and run.variant == wanted, label .. " plays " .. tostring(run.variant))
	expect(report.poseRev == s.driver.poseRev(DIRECTIONAL, wanted, step), label .. " revision")
end

case(
	"directional: right, left and overhead play the library cuts for every race, whatever the switch",
	function(s)
		for _, race in ipairs({ "Human", "Elf", "Dwarf", "Orc" }) do
			for _, on in ipairs({ false, true }) do
				local world = fighter(s, { on = on, race = race })
				for _, direction in ipairs(DIRECTIONS) do
					swings(s, world, direction, s.driver.DIRECTIONAL_LIBRARY, race)
					expect(
						world.reports[#world.reports].poseRev == s.combat.DIRECTIONAL_REV,
						"library revision"
					)
					expect(world.animator.procedural.ownsBody == false, "does not own the body")
					world.character.attributes.EldoriaSneaking = true -- latched
					world.client.frames(36)
					expect(world.animator.procedural.variant == s.driver.DIRECTIONAL_LIBRARY, "latched")
					world.character.attributes.EldoriaSneaking = nil
					world.client.frames(60)
				end
				swings(s, world, "thrust", nil, race)
				world.animator:destroy()
			end
		end
	end
)

case("directional: sneaking, a worn shield or no ShieldWatch keep the clips from before", function(s)
	local sneaking = fighter(s, { sneaking = true })
	local blind = fighter(s, { noWatch = true })
	local shielded = fighter(s, { shield = true })
	local orc = fighter(s, { shield = true, race = "Orc" })
	for direction in pairs(s.race.modules.DirectionalSwing.STEPS) do
		swings(s, sneaking, direction, nil, "sneaking")
		swings(s, blind, direction, nil, "no ShieldWatch")
		swings(s, shielded, direction, if direction == "overhead" then s.driver.SHIELD else nil, "shield")
		swings(s, orc, direction, s.driver.ORC_SHIELD, "Orc with a shield")
	end
	for _, world in ipairs({ sneaking, blind, shielded, orc }) do
		world.animator:destroy()
	end
end)

case("directional: a corrected direction goes on in the library cut of the new one", function(s)
	local world = fighter(s, {})
	local strikes = 0
	local function onStrike()
		strikes += 1
	end
	world.animator:playDirectional(world.tool, "right", 0, s.rules.WINDUP, world.writer, onStrike)
	world.client.frames(12)
	expect(not world.animator:correctDirectional(world.tool, "right", 0.2), "the shown one stays")
	expect(world.animator:correctDirectional(world.tool, "left", 0.2), "corrected")
	local run = world.animator.procedural
	expect(run.stepIndex == 2 and run.variant == s.driver.DIRECTIONAL_LIBRARY, "the left library cut")
	expect(world.reports[#world.reports].poseRev == s.combat.DIRECTIONAL_REV, "revision")
	world.client.frames(24)
	expect(math.abs(run.elapsed - 0.6) < 1e-6, "at the time already passed: " .. run.elapsed)
	world.client.frames(1)
	expect(run.fired.Hit, "Hit")
	expect(strikes == 1, "one strike sound")
	world.client.frames(30)
	world.animator:playDirectional(world.tool, "overhead", 0, s.rules.WINDUP, world.writer)
	world.client.frames(6)
	expect(world.animator:correctDirectional(world.tool, "thrust", 0.1), "to the thrust")
	run = world.animator.procedural
	expect(run.stepIndex == 4 and run.variant == nil, "which has its own clip")
	world.animator:destroy()
end)

case("server: mirrors only true to Workspace, off by default", function(s)
	local changed = kit.newSignal()
	local value: any = nil
	local mirrored: any = "unset"
	local services: any = {
		ReplicatedStorage = {
			WaitForChild = function(): any
				return {
					WaitForChild = function(_: any, name: string): any
						assert(name == "CombatClips", name)
						return s.combat
					end,
				}
			end,
		},
		ServerStorage = {
			GetAttribute = function(_: any, name: string): any
				return if name == SWITCH then value else nil
			end,
			GetAttributeChangedSignal = function(_: any, name: string): any
				assert(name == SWITCH, name)
				return changed
			end,
		},
		Workspace = {
			SetAttribute = function(_: any, name: string, new: any)
				assert(name == SWITCH, name)
				mirrored = new
			end,
		},
	}
	s.load(SERVER, {
		game = {
			GetService = function(_: any, name: string): any
				return services[name]
			end,
		},
		require = function(module: any): any
			return module
		end,
	})
	expect(mirrored == nil, "default off")
	for _, new in ipairs({ true, "yes", true, false } :: { any }) do
		value = new
		changed:fire()
		expect(mirrored == (if new == true then true else nil), "mirror of " .. tostring(value))
	end
end)

return cases
