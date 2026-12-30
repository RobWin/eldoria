--!strict
-- The overhead strike of a one-handed sword behind a worn shield: sword_3_shield (MeleePoseData.shieldAnimations) and
-- directional_overhead_shield (DirectionalPoseData.shieldClips) through the real MeleePoseDriver, on the offline models of
-- WeaponGripCases, RaceGuardCases and ShieldPoseCases and through the REAL client scripts. Lune only, no Studio run.
-- Subject: the one of ShieldPoseCases.
type Case = { name: string, run: (any) -> () }

local kit = (require("./MovementPoseCases") :: any).kit
local race = (require("./RaceGuardCases") :: any).kit
local model = (require("./WeaponGripCases") :: any).model
local stance = (require("./LegStanceCases") :: any).kit
local shield = (require("./ShieldPoseCases") :: any).kit
local direct = (require("./DirectionalPoseCases") :: any).kit
local checksum = (require("./MeleePathReportCases") :: any).checksum

-- Pinned: when a clip changes, bump its SHIELD_REV and update both numbers.
local PINNED = {
	sword = { rev = 1, checksum = "5eb457d1" },
	swordDirectional = { rev = 2, checksum = "df79a9e7" },
}

local TYPES = { "sword", "swordDirectional" }
local STEP = 3 -- sword_3, and overhead in DirectionalSwing.STEPS
local FRAME = 1 / 60
local WALKING = { false, true }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function report(failures: { string })
	expect(#failures == 0, table.concat(failures, "; "))
end

local function clipOf(s: any, weaponType: string): any
	return if weaponType == "sword"
		then s.melee.shieldAnimations.sword[STEP]
		else s.directional.shieldClips[STEP]
end
local function normalOf(s: any, weaponType: string): any
	return if weaponType == "sword" then s.melee.get("sword", STEP) else s.directional.get(STEP)
end

local function eachClip(s: any, run: (string, any, boolean, string) -> ())
	for _, weaponType in ipairs(TYPES) do
		for _, walking in ipairs(WALKING) do
			local label = weaponType .. (if walking then " walking" else " standing")
			run(weaponType, clipOf(s, weaponType), walking, label)
		end
	end
end

-- The subject of RaceGuardCases whose driver plays the shield variant of `weaponType` for every step.
local function asVariant(s: any, weaponType: string): any
	local driver = table.clone(s.driver)
	for _, name in ipairs({ "markers", "stepDuration", "swingSide" }) do
		driver[name] = function(): any
			return s.driver[name](weaponType, STEP, s.driver.SHIELD)
		end
	end
	driver.evaluate = function(_: any, _: any, t: number): any
		return s.driver.evaluate(weaponType, STEP, t, s.driver.SHIELD)
	end
	return setmetatable({ driver = driver }, { __index = s.race })
end

-- Blade elevation carried on through the vertical: 90 = up, 180 = level backward, more = hanging down behind.
local function elevation(blade: { number }): number
	local up = math.deg(math.asin(math.clamp(blade[2], -1, 1)))
	if blade[3] <= 0 then
		return up
	end
	return 180 - up
end

-- One key pose on the model: blade elevation, fist in the frame of the chest (its centre; +X right, -Z ahead).
local function keyPose(s: any, clip: any, index: number, walking: boolean): (number, { number }, any)
	local _, blade, f = direct.swordAt(s.race, clip, clip.keyframes[index].time, walking)
	return elevation(blade), model.point(model.inv(f.upper), f.sword.p), f
end

local function keyAt(clip: any, time: number): number
	for index, keyframe in ipairs(clip.keyframes) do
		if keyframe.time == time then
			return index
		end
	end
	error("no key at " .. time)
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "shield strike: " .. name, run = run })
end

case(
	"data: two valid clips with the times of the normal ones, no left-arm or leg keys, the same lunge",
	function(s)
		local step = s.animations.weapons.sword.steps[STEP]
		local errors = s.melee.validate("sword", STEP, clipOf(s, "sword"), step.hitDelay, step.duration)
		expect(#errors == 0, table.concat(errors, "; "))
		errors = s.directional.validate(clipOf(s, "swordDirectional"))
		expect(#errors == 0, table.concat(errors, "; "))
		for _, weaponType in ipairs(TYPES) do
			local clip, normal = clipOf(s, weaponType), normalOf(s, weaponType)
			for name, time in pairs(normal.markers) do
				expect(clip.markers[name] == time, weaponType .. " marker " .. name)
			end
			for _, keyframe in ipairs(clip.keyframes) do
				for part in pairs(keyframe.poses) do
					expect(
						string.find(part, "^Right[ULH]") and not string.find(part, "Leg")
							or part == "UpperTorso"
							or part == "LowerTorso"
							or part == "Head",
						weaponType .. " keys " .. part
					)
				end
			end
			for _, name in ipairs({ "TrailOn", "Hit", "TrailOff" }) do
				local at = clip.markers[name]
				local mine = clip.keyframes[keyAt(clip, at)].poses.LowerTorso
				local theirs = normal.keyframes[keyAt(normal, at)].poses.LowerTorso
				for _, field in ipairs(s.melee.POSE_FIELDS) do
					expect(
						(mine[field] or 0) == (theirs[field] or 0),
						weaponType .. " lunge " .. name .. field
					)
				end
			end
		end
	end
)

case(
	"driver: the variant exists for this one step and only with a shield; every lookup follows it",
	function(s)
		local driver = s.driver
		for weaponType, weapon in pairs(s.animations.weapons) do
			for step in ipairs(weapon.steps) do
				local wanted = if weaponType == "sword" and step == STEP then driver.SHIELD else nil
				expect(driver.variant(weaponType, step, true) == wanted, weaponType .. step)
				expect(
					driver.variant(weaponType, step, false) == nil,
					weaponType .. step .. " without a shield"
				)
			end
		end
		for direction, step in pairs(s.race.modules.DirectionalSwing.STEPS) do
			local wanted = if direction == "overhead" then driver.SHIELD else nil
			expect(driver.variant("swordDirectional", step, true) == wanted, direction)
		end
		expect(driver.variant(nil, nil, true) == nil and driver.variant("sword", 9, true) == nil, "nothing")
		expect(driver.poseRev("sword", driver.SHIELD) == s.melee.SHIELD_REV, "sword revision")
		expect(driver.poseRev("swordDirectional", driver.SHIELD) == s.directional.SHIELD_REV, "clip revision")
		expect(driver.poseRev("sword") == s.melee.POSE_REV, "normal revision")
		for _, weaponType in ipairs(TYPES) do
			expect(driver.swingSide(weaponType, STEP, driver.SHIELD) == 1, "right shoulder forward")
			local clip = clipOf(s, weaponType)
			for _, sample in ipairs(driver.evaluate(weaponType, STEP, clip.markers.Hit, driver.SHIELD)) do
				local pose = clip.keyframes[keyAt(clip, clip.markers.Hit)].poses[sample.part]
				expect(math.abs(sample.rx - (pose.rx or 0)) < 1e-9, "contact pose " .. sample.part)
			end
			expect(
				#driver.evaluate(weaponType, 1, 0.1, driver.SHIELD) > 0,
				"a step without one plays its clip"
			)
		end
	end
)

case(
	"key poses: folded behind the head, hand first, blade upright over a leading hand, arm nearly straight",
	function(s)
		eachClip(s, function(_, clip, walking, label)
			local key = clip.keyframes
			local wind, hit = keyAt(clip, clip.markers.TrailOn), keyAt(clip, clip.markers.Hit)
			local off = keyAt(clip, clip.markers.TrailOff)
			expect(
				hit == wind + 3 and #key == off + 2,
				label .. ": two keys inside the strike, one in the recovery"
			)
			local function inner(index: number): number
				return 180 - key[index].poses.RightLowerArm.rx
			end
			local function check(
				index: number,
				name: string,
				blade: { number },
				elbow: { number }
			): { number }
				local up, fist = keyPose(s, clip, index, walking)
				local text = string.format(
					"%s %s: blade %.0f elbow %.0f fist %.2f %.2f %.2f",
					label,
					name,
					up,
					inner(index),
					fist[1],
					fist[2],
					fist[3]
				)
				expect(up >= blade[1] and up <= blade[2], text)
				expect(inner(index) >= elbow[1] and inner(index) <= elbow[2], text)
				return fist
			end
			-- The head box of the model reaches from 0.8 to 2.0 above the centre of the chest.
			local chamber = check(wind, "chamber", { 200, 250 }, { 45, 60 })
			expect(chamber[2] > 1 and chamber[2] < 2.1 and chamber[3] > -0.1, label .. ": beside the head")
			local lead = check(wind + 1, "hand first", { 155, 195 }, { 60, 105 })
			expect(lead[2] > 0.5 and lead[2] < 1.35 and lead[3] < -0.7, label .. ": ahead of the face")
			local upright = check(wind + 2, "upright", { 75, 100 }, { 90, 145 })
			expect(upright[2] < 0.95 and upright[3] < -1.2, label .. ": in front of the chest")
			local contact = check(hit, "contact", { 20, 30 }, { 160, 170 })
			expect(contact[2] < 0.6 and contact[3] < -1.5, label .. ": reaches out")
			local torso = key[hit].poses.UpperTorso
			expect(
				torso.rx <= -15 and torso.rx >= -20 and torso.ry >= 10,
				label .. ": lean, right shoulder ahead"
			)
			for _, keyframe in ipairs(key) do
				expect(
					math.abs(keyframe.poses.UpperTorso.ry or 0) <= 15,
					label .. ": the shield stays in front"
				)
			end
			-- Recovery: longer than the strike, the elbow folds before the point drops into the guard.
			local back = clip.markers.End - clip.markers.TrailOff
			expect(back > clip.markers.Hit - clip.markers.TrailOn, label .. ": slow recovery")
			local up, fist = keyPose(s, clip, off + 1, walking)
			local _, out = keyPose(s, clip, hit, walking)
			expect(
				inner(off + 1) <= 110 and fist[3] > out[3] and up >= 45,
				label .. ": hand first on the way back"
			)
		end)
	end
)

case(
	"the cut: tip falls at least 50 deg below level, straight ahead, edge first, without a rebound",
	function(s)
		eachClip(s, function(_, clip, walking, label)
			local m = model.cutMetrics(s.melee.NEUTRAL, clip, walking)
			for i = 1, 2 do -- last frame before and first frame after the contact
				local text = string.format(
					"%s: %.0f below, %.0f aside, edge %.0f",
					label,
					m.below[i],
					m.sagittal[i],
					m.edge[i]
				)
				expect(m.below[i] >= 50 and m.sagittal[i] <= 20 and m.edge[i] <= 25, text)
			end
			expect(m.edgeAtContact <= 25, label .. " edge " .. m.edgeAtContact)
			expect(m.tipRebound <= 0.1 and m.elevationRebound <= 5, label .. " rebound " .. m.tipRebound)
			expect(m.tipAtHit - m.tipAtOff >= 0.3, label .. " cuts through")
			expect(m.bend <= 70, label .. " wrist " .. m.bend)
			for _, keyframe in ipairs(clip.keyframes) do
				local hand = keyframe.poses.RightHand
				expect(math.abs(hand.ry or 0) <= 45 and math.abs(hand.rz or 0) <= 45, label .. " wrist turn")
			end
		end)
	end
)

-- A swing does not start on a frame boundary, so every 1/60 s window counts, in steps of a quarter frame.
case("no pop: joints <= 60, handle roll <= 45 and total < 90 deg in any 1/60 s from every stance", function(s)
	local failures: { string } = {}
	for _, weaponType in ipairs(TYPES) do
		local v = asVariant(s, weaponType)
		for _, raceId in ipairs(race.RACES) do
			local poses, handles = {}, {}
			for i = 0, math.ceil((v.driver.stepDuration() + s.driver.FADE_OUT) * 240) do
				local pose = race.swingFrames(v, raceId, "sword", STEP, i / 240)
				local handle = race.bodyFrames(v, pose, "sword", race.DEFAULT_SCALE).handle.R
				poses[i], handles[i] = pose, handle
				if i < 4 then
					continue
				end
				local label = string.format("%s %s at %.3f s", raceId, weaponType, i / 240)
				for part, value in pairs(pose) do
					-- The first frames of a guard have no LowerTorso.
					local turn = race.angleBetween(poses[i - 4][part] or s.CFrame.identity, value)
					if math.min(turn, 360 - turn) > 60 then
						table.insert(failures, string.format("%s: %s %.1f", label, part, turn))
					end
				end
				local roll, total = model.handleTurn(handles[i - 4], handle)
				if not (roll <= 45 and total < 90) then
					table.insert(failures, string.format("%s: %.1f/%.1f", label, roll, total))
				end
			end
		end
	end
	report(failures)
end)

case("model: from the neutral hold the clearances of the sword cuts, standing and walking", function(s)
	local E = model.MODEL_E
	eachClip(s, function(_, clip, walking, label)
		local c = model.cutClearance(s.melee.NEUTRAL, clip.keyframes, walking, model.CUT_PROTOTYPE)
		local text = string.format(
			"%s: ground %.2f torso %.2f thighs %.2f head %.2f arms %.2f %.2f",
			label,
			c.ground,
			c.torso,
			c.thighs,
			c.head,
			c.rightArm,
			c.leftArm
		)
		expect(c.ground >= 0.3 + E and c.torso >= 0.2 + E and c.thighs >= 0.2 + E, text)
		expect(c.head >= E and c.rightArm >= E and c.leftArm >= E, text)
	end)
end)

case("model: from the stance of every race and back the sword clears ground, body and head", function(s)
	local failures: { string } = {}
	for _, weaponType in ipairs(TYPES) do
		local v = asVariant(s, weaponType)
		for _, raceId in ipairs(race.RACES) do
			for _, scale in
				ipairs(
					if raceId == "Orc" then { race.DEFAULT_SCALE, race.ORC_SCALE } else { race.DEFAULT_SCALE }
				)
			do
				for _, walking in ipairs(WALKING) do
					local ground, body, head = math.huge, math.huge, math.huge
					for i = 0, math.floor(v.driver.stepDuration() * 120) do
						local pose = race.swingFrames(v, raceId, "sword", STEP, i / 120)
						if walking then
							pose.LowerTorso = nil
						end
						local g, b, h =
							race.clearance(v, race.bodyFrames(v, pose, "sword", scale), "sword", scale)
						ground, body, head = math.min(ground, g), math.min(body, b), math.min(head, h)
					end
					if ground < 0.6 or body < 0.2 or head < 0.05 then
						table.insert(
							failures,
							string.format(
								"%s %s walking=%s %.2f %.2f %.2f",
								raceId,
								weaponType,
								tostring(walking),
								ground,
								body,
								head
							)
						)
					end
				end
			end
		end
	end
	report(failures)
end)

case("directional: far from the other wind-ups, steady coil, strike at least 3 times as fast", function(s)
	local clips = table.clone(s.directional.clips)
	clips[STEP] = clipOf(s, "swordDirectional")
	local clip = clips[STEP]
	for _, walking in ipairs(WALKING) do
		for _, limit in ipairs({ { 0.48, 4 }, { 0.25, 2 } }) do
			local t = limit[1]
			local gap = direct.tipGap(s.race, clips, { t, t, t, t }, walking)
			expect(gap >= limit[2], string.format("%.2f s walking=%s: %.2f", t, tostring(walking), gap))
		end
	end
	local key = clip.keyframes
	expect(key[2].time == 0.2 and key[3].time == 0.48, "key times")
	expect(key[1].easing == "Linear" and key[2].easing == "Linear", "linear")
	local function share(part: string): number
		local function turn(index: number): number
			local from, to = s.pose.limb(key[1].poses[part]), s.pose.limb(key[index].poses[part])
			local angle = race.angleBetween(from, to)
			return math.min(angle, 360 - angle)
		end
		return turn(2) / turn(3)
	end
	local torso, arm = share("UpperTorso"), share("RightUpperArm")
	expect(arm > 0.6 and arm < 0.8, "arm share " .. arm)
	expect(torso > arm + 0.1 and torso < 0.95, "torso share " .. torso)
	local guards = s.guard.guards
	for name, start in pairs({ NEUTRAL = s.melee.NEUTRAL, Human = guards.Human.sword, Elf = guards.Elf.sword }) do
		for _, walking in ipairs(WALKING) do
			local label = string.format("from %s walking=%s", name, tostring(walking))
			local coil = direct.tipSpeed(s.race, clip, 0, 0.48, walking, start)
			local strike = direct.tipSpeed(s.race, clip, 0.48, 0.6, walking, start)
			expect(strike >= 3 * coil, string.format("%s: strike %.1f coil %.1f", label, strike, coil))
			for frame = 1, 28 do
				local speed =
					direct.tipSpeed(s.race, clip, (frame - 1) * FRAME, frame * FRAME, walking, start)
				expect(speed >= 2, string.format("%s stops in frame %d: %.2f", label, frame, speed))
			end
		end
	end
end)

-- ===== the real client scripts =====

-- A fighter in the race stance with a sword and (unless itemId is "none") a shield, 1.5 s later.
local function fighter(s: any, raceId: string, body: any, itemId: string): (any, any)
	local character = stance.newFighter(s, raceId, body)
	for key, pose in pairs(s.melee.NEUTRAL) do -- the Animator holds a drawn Tool in front
		character.joints[key].Transform = s.pose.limb(pose)
	end
	if itemId ~= "none" then
		shield.wear(character, itemId)
	end
	local client = stance.newWorld(s, { character })
	character.hold("IronSword")
	client.frames(90)
	return client, character
end

local STATES = { "standing", "walking", "crouched", "crouched walking" }
local function into(state: string, client: any, character: any)
	if string.find(state, "walking", 1, true) then
		character.go(0, 0, -8)
	end
	if string.find(state, "crouched", 1, true) then
		character.set("EldoriaSneaking", true)
	end
	client.frames(90)
end

-- Smallest distances in studs. disc, arm = shield and shield arm to the blade; right... = to forearm and hand of the sword
-- arm: the swing limits of ShieldPoseCases and the race limits above. The same for a crouched body, whose shield arm hangs
-- free (sneaking has no shield pose).
local LIMITS: { [string]: number } =
	{ ground = 0.6, body = 0.2, head = 0.05, disc = 0.1, arm = 0.25, right = 0.1, rightArm = 0.15 }

case(
	"client: every race and body, standing, walking and crouched: sword and arm clear of shield and body",
	function(s)
		local failures: { string }, swings = {}, 0
		for _, raceId in ipairs(race.RACES) do
			for _, entry in ipairs(stance.BODIES) do
				if raceId ~= "Orc" and entry.scale[1] ~= 1 then
					continue
				end
				local body = stance.bodyOf(s, entry)
				for _, state in ipairs(STATES) do
					local client, character = fighter(s, raceId, body, "WoodenShield")
					into(state, client, character)
					for _, weaponType in ipairs(TYPES) do
						local crouched = string.find(state, "crouched", 1, true) ~= nil
						if raceId == "Orc" and weaponType == "swordDirectional" and not crouched then
							continue -- upright he plays his own clip, measured by the clearance case of OrcSwordPoseCases
						end
						swings += 1
						local low: { [string]: number } = {}
						local function lower(key: string, value: number)
							low[key] = math.min(low[key] or math.huge, value)
						end
						local rest = kit.transformsOf(character)
						stance.play(s, client, character, weaponType, STEP, function(now)
							for _, key in ipairs({ "LeftUpperArm", "LeftLowerArm", "LeftHand" }) do
								local off = race.angleBetween(rest[key], now[key])
								expect(
									math.min(off, 360 - off) < 0.2,
									string.format("%s %s moves %s", state, weaponType, key)
								)
							end
							local scene = shield.sceneOf(s, body, now, "sword")
							local found = shield.measure(scene)
							lower("disc", found.weapon)
							lower("arm", found.armWeapon)
							lower("right", found.right)
							lower("rightArm", found.armRight)
							local sole = s.pose.rig(body).soleY
							for _, p in ipairs(scene.weapon) do
								lower("ground", p[2] - p[4] - sole)
								lower("head", shield.toBox(scene.head, p) - p[4])
								for _, group in ipairs({ scene.trunk, scene.legs }) do
									for _, box in ipairs(group) do
										lower("body", shield.toBox(box, p) - p[4])
									end
								end
							end
						end, string.find(state, "walking", 1, true) ~= nil)
						client.frames(30)
						for key, limit in pairs(LIMITS) do
							if not (low[key] >= limit) then
								table.insert(
									failures,
									string.format(
										"%s %s %s %s: %s %.3f",
										raceId,
										entry.name,
										state,
										weaponType,
										key,
										low[key]
									)
								)
							end
						end
					end
				end
			end
		end
		report(failures)
		expect(swings == 72, "2 clips in 4 states for 10 race bodies without the upright Orc, got " .. swings)
	end
)

-- The real MeleeAnimator in the world of `client`; watch = its ShieldWatch (nil = the module is missing).
local function animatorOf(s: any, client: any, character: any, watch: any): (any, { any })
	local modules: any, reports = s.race.modules, {}
	local animators = s.load("src/client/MeleeAnimator.luau", {
		game = {
			GetService = function(): any
				return { Eldoria = modules }
			end,
		},
		CFrame = s.CFrame,
		script = {
			Parent = {
				WaitForChild = function(_: any, name: string): any
					expect(name == "ShieldWatch", "waits for " .. name)
					return watch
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
	local writer = client.writers.forCharacter(character)
	return animators.new(character, noop, noop, writer, {
		report = function(info: any)
			table.insert(reports, info)
		end,
		isMoving = function(): boolean
			return false
		end,
	}),
		reports
end

case(
	"client: own swing, other players and the directional swing latch the same variant and report its revision",
	function(s)
		local rules, driver = s.rules, s.driver
		for _, itemId in ipairs({ "WoodenShield", "LeatherCap", "none" }) do
			local variant = if itemId == "WoodenShield" then driver.SHIELD else nil
			-- Without a shield the directional sword plays the library cuts, the thrust has none.
			local function directionalVariant(step: number): string?
				if itemId == "WoodenShield" then
					return if step == STEP then variant else nil
				end
				return driver.directionalLibraryVariant("swordDirectional", step)
			end
			local client, character = fighter(s, "Human", nil, itemId)
			local tool = character:FindFirstChildOfClass("Tool")
			tool.Grip = nil
			local writer = client.writers.forCharacter(character)
			local animator, reports = animatorOf(s, client, character, client.shieldWatch)
			local function shows(weaponType: string, step: number, wanted: string?, label: string)
				local run = animator.procedural
				expect(run and run.stepIndex == step and run.variant == wanted, itemId .. " " .. label)
				expect(writer:swing() == run, "the race lean sees the variant")
				local at = driver.markers(weaponType, step, wanted).TrailOn
				client.frames(math.floor(at * 60 + 0.5))
				for _, sample in ipairs(driver.evaluate(weaponType, step, run.elapsed, wanted)) do
					if sample.part == "RightLowerArm" and not (sample.fromNeutral or sample.toNeutral) then
						local from, to = s.pose.limb(sample.from), s.pose.limb(sample.to)
						local shown = character.joints.RightLowerArm.Transform
						expect(race.angleBetween(from:Lerp(to, sample.alpha), shown) < 0.2, label .. " elbow")
					end
				end
			end
			for step = 1, STEP do -- the combo
				expect(animator:swing(tool, "sword", 0.6), "handled")
				local wanted = if step == STEP then variant else nil
				expect(
					reports[step].poseRev == driver.poseRev("sword", wanted),
					itemId .. " reported " .. step
				)
				shows("sword", step, wanted, "own step " .. step)
				client.frames(50)
			end
			expect(animator:playRemote(tool, "sword", STEP, writer) == true, "remote")
			shows("sword", STEP, variant, "remote")
			for direction, step in pairs(s.race.modules.DirectionalSwing.STEPS) do
				expect(animator:playDirectional(tool, direction, 0, rules.WINDUP, writer) == true, direction)
				local wanted = directionalVariant(step)
				expect(
					reports[#reports].poseRev == driver.poseRev("swordDirectional", wanted, step),
					itemId .. " reported " .. direction
				)
				shows("swordDirectional", step, wanted, direction)
			end
			-- A failed start names the clip it tried.
			animator:playDirectional(tool, "overhead", 0, rules.WINDUP, nil)
			expect(
				reports[#reports].poseRev
						== driver.poseRev("swordDirectional", directionalVariant(STEP), STEP)
					and string.find(reports[#reports].category, "no-writer", 1, true),
				"failure report"
			)
			animator:destroy()
		end
	end
)

case(
	"client: a shield taken off or put on during the swing changes only the next one, without a pop",
	function(s)
		for _, weaponType in ipairs(TYPES) do
			for _, first in ipairs({ "WoodenShield", "none" }) do
				local client, character = fighter(s, "Human", nil, first)
				local writer = client.writers.forCharacter(character)
				local tool = character:FindFirstChildOfClass("Tool")
				local animator = animatorOf(s, client, character, client.shieldWatch)
				local function start()
					if weaponType == "sword" then
						animator:playRemote(tool, "sword", STEP, writer)
					else
						animator:playDirectional(tool, "overhead", 0, s.rules.WINDUP, writer)
					end
				end
				start()
				local latched = animator.procedural.variant
				local bare = if weaponType == "sword" then nil else s.driver.DIRECTIONAL_LIBRARY
				expect(latched == (if first == "none" then bare else s.driver.SHIELD), "at the start")
				local before = kit.transformsOf(character)
				for frame = 1, 40 do
					if frame == 5 then
						shield.wear(character, if first == "none" then "WoodenShield" else nil)
						client.runDelayed()
					end
					client.frames(1)
					local now = kit.transformsOf(character)
					if animator.procedural then
						expect(animator.procedural.variant == latched, "latched")
					end
					for _, key in ipairs({ "RightUpperArm", "RightLowerArm", "RightHand", "UpperTorso" }) do
						local turn = race.angleBetween(before[key], now[key])
						turn = math.min(turn, 360 - turn)
						expect(turn <= 60, string.format("%s frame %d %s %.1f", weaponType, frame, key, turn))
					end
					before = now
				end
				client.frames(60)
				start()
				expect(animator.procedural.variant ~= latched, "the next swing")
				animator:destroy()
			end
		end
	end
)

case("client: without the ShieldWatch module the normal clips play", function(s)
	local client, character = fighter(s, "Human", nil, "WoodenShield")
	local tool = character:FindFirstChildOfClass("Tool")
	local animator = animatorOf(s, client, character, nil)
	expect(animator:playRemote(tool, "sword", STEP, client.writers.forCharacter(character)), "plays")
	expect(animator.procedural.variant == nil, "normal clip")
	animator:destroy()
end)

case("client: the race lean turns to the side of the variant, for every race", function(s)
	for _, weaponType in ipairs(TYPES) do
		local v = asVariant(s, weaponType)
		for _, raceId in ipairs(race.RACES) do
			if raceId == "Orc" and weaponType == "swordDirectional" then
				continue -- a clip of his own without the race lean (OrcSwordPoseCases)
			end
			local client, character = fighter(s, raceId, nil, "WoodenShield")
			stance.play(s, client, character, weaponType, STEP, function(now, t)
				if t > v.driver.stepDuration() then
					return
				end
				local wanted = race.swingFrames(v, raceId, "sword", STEP, t)
				for _, key in ipairs({ "UpperTorso", "RightUpperArm", "RightLowerArm", "RightHand" }) do
					local off = race.angleBetween(wanted[key], now[key])
					off = math.min(off, 360 - off)
					expect(off < 0.5, string.format("%s %s %.3f s %s %.2f", raceId, weaponType, t, key, off))
				end
			end)
		end
	end
end)

-- The tip of the wind-up must not swing far out to the side (it was 3.6 studs at the hand-first key, 0.7 at contact).
case(
	"directional: the tip stays within 3.2 studs of the body line from the chamber to the contact",
	function(s)
		local clip = clipOf(s, "swordDirectional")
		for _, walking in ipairs(WALKING) do
			local peak = 0
			for i = 0, 480 do
				local t = clip.markers.TrailOn + (clip.markers.Hit - clip.markers.TrailOn) * i / 480
				local tip = direct.swordAt(s.race, clip, t, walking)
				peak = math.max(peak, math.abs(tip[1]))
			end
			expect(peak <= 3.2, string.format("walking=%s: lateral peak %.2f", tostring(walking), peak))
		end
	end
)

case("the clips are pinned to their SHIELD_REV by checksums", function(s)
	for weaponType, pin in pairs(PINNED) do
		local actual = checksum(clipOf(s, weaponType))
		local rev = if weaponType == "sword" then s.melee.SHIELD_REV else s.directional.SHIELD_REV
		expect(
			rev == pin.rev and actual == pin.checksum,
			weaponType .. " changed: bump SHIELD_REV and update the pinned pair, checksum=" .. actual
		)
	end
end)

return cases
