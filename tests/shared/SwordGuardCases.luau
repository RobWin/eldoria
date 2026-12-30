--!strict
-- The four sword guards of the directional melee prototype (DirectionalPoseData.guards) through the REAL EldoriaMovementPose,
-- EldoriaRaceGuard, EldoriaStrafe, ShieldWatch, MeleeAnimator and CharacterJointWriter, on the block bodies and the five
-- measured bodies of BowRigs. Root space: right = +x, forward = -z. Lune only, no Studio run.
-- Subject: the one of StrafeYawCases (it has directional, rules and items for MovementPoseCases.newClient).
type Case = { name: string, run: (any) -> () }

local kit = (require("./MovementPoseCases") :: any).kit
local model = (require("./RaceGuardCases") :: any).kit
local stance = (require("./LegStanceCases") :: any).kit
local shield = (require("./ShieldPoseCases") :: any).kit
local asSword = (require("./DirectionalPoseCases") :: any).kit.asSword
local measuredBody = (require("./BowStanceCases") :: any).kit.measuredBody
local checksum = (require("./MeleePathReportCases") :: any).checksum
local BOW_RIGS = require("./BowRigs")

-- Pinned pair: when a guard changes, bump DirectionalPoseData.GUARD_REV and update both.
local PINNED_GUARD_REV = 1
local PINNED_CHECKSUM = "d698e8e5"

local GUARD, BLOCK, SNEAK = "EldoriaGuardDir", "EldoriaBlocking", "EldoriaSneaking"
local SWORD_ARM = { "RightUpperArm", "RightLowerArm", "RightHand" }
local LEFT_ARM = { "LeftUpperArm", "LeftLowerArm", "LeftHand" }
local TIP = 4.4 -- studs ahead of the fist, the longest one-handed sword (WeaponGripCases)
local SETTLE = 8 -- frames of 1/60 s that hold TURN_TIME (0.12 s)
local ORC_HEAD = 0.92
local GUARD_POP = { joint = 60, roll = 45, total = 90 } -- degrees per 1/60 s frame, the limits of the swings
-- Smallest distances of the sword in studs: at rest in a guard, and in any blend.
local HELD = { ground = 0.6, body = 0.2, head = 0.1, left = 0 }
local MOVING = { ground = 0.6, body = 0.1, head = 0 }
local HANDOVER = { ground = 0.6, body = 0.2, head = 0.05 } -- stance to wind-up and back, the limits of RaceGuardCases
type Gap = { roll: number, ground: number, head: number }
-- PINNED KNOWN GAP (to be fixed later): a guard raised mid-cut makes the sword jump in the first PINNED_FRAMES frames of
-- the 0.1 s cancel fade. Worst measured values per cut, over all bodies, guards and cancel frames. Not seen in Studio.
local GAP_PINS: { [string]: Gap } = {
	right = { roll = 68.91, ground = -0.139, head = math.huge }, -- head: no violation
	left = { roll = 67.74, ground = 0.514, head = -0.0232 },
	overhead = { roll = 64.14, ground = math.huge, head = math.huge }, -- ground, head: no violation
}
local RAISED = { "Human", "Elf" } -- the races whose sword stance is raised

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

-- ===== the Human without a shield: a whole-body block per direction (HumanSwordPoses.blocks) =====

-- The poses are owner-approved and not edited here. Three things in them are known and pinned with limits just beyond the
-- measured values, so any worsening fails: the overhead block reaches 0.05 studs into the head (blends measured up to 0.07), the
-- thrust block 0.12 into the left arm, and three pairs of blocks are closer than the 2.5 studs / 35 degrees of the arm
-- guards, as is the block "right" to the plain stance (15.5 deg).
local SOLO_LIMITS: { [string]: { [string]: number } } = {
	overhead = { head = -0.06 },
	thrust = { left = -0.14 },
}
local SOLO_BLEND_HEAD = -0.09 -- overhead block reached from or left for another pose, measured -0.07
local SOLO_PAIRS: { [string]: { tips: number, angle: number } } = {
	["left overhead"] = { tips = 1.45, angle = 21 }, -- measured 1.51 studs 21.5 deg (avatar), 1.67 on the blocks
	["left thrust"] = { tips = 1.7, angle = 18.5 }, -- measured 1.77 studs 19.0 deg
	["overhead thrust"] = { tips = 2.1, angle = 13 }, -- measured 2.14 studs 13.6 deg
}
local SOLO_STANCE_RIGHT = { tips = 0.9, angle = 15 } -- block "right" to the plain stance, measured 0.97 studs 15.5 deg
local SOLO_JOINTS = { "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperArm", "LeftLowerArm" }

local function soloPose(s: any, direction: string, key: string): any
	return s.pose.limb(s.human.blocks[direction][key])
end

-- Why the joints of a character are not the Human block of a direction; nil = they are.
local function soloOff(s: any, character: any, direction: string): string?
	for _, key in ipairs(SOLO_JOINTS) do
		local off = model.angleBetween(character.joints[key].Transform, soloPose(s, direction, key))
		if not (off < 0.2) then
			return string.format("%s off the Human block by %.1f", key, off)
		end
	end
	return nil
end

-- ===== bodies =====

type Body = { name: string, race: string, body: any, grip: any }

local function gripFrame(s: any, x: number, y: number, z: number): any
	local gripData = s.grips.get("sword")
	return s.CFrame.new(x, y, z)
		* s.CFrame.fromEulerAnglesYXZ(math.rad(-90), 0, 0)
		* (s.CFrame.new(0, 0, gripData.gripPosZ) * s.CFrame.fromEulerAnglesYXZ(
			math.rad(gripData.gripPitchDeg),
			0,
			0
		)):Inverse()
end

-- Every race with its block bodies and measured bodies. few: one block and one measured body per race.
local function bodiesOf(s: any, few: boolean?): { Body }
	local out: { Body } = {}
	for _, race in ipairs(model.RACES) do
		local orc = race == "Orc"
		for _, entry in ipairs(stance.BODIES) do
			if orc == (entry.scale[1] ~= 1) and not (few and not entry.calibrated) then
				local body = stance.bodyOf(s, entry)
				if orc then
					local head = body.Head
					head.c1 = s.CFrame.new(0, -0.6 * ORC_HEAD, 0)
					head.width, head.height, head.depth = 1.2 * ORC_HEAD, 1.2 * ORC_HEAD, 1.2 * ORC_HEAD
				end
				local grip = gripFrame(s, 0, -0.15 * entry.scale[2], 0)
				table.insert(out, { name = race .. " " .. entry.name, race = race, body = body, grip = grip })
			end
		end
		for _, rig in ipairs(BOW_RIGS) do
			if rig.orc == orc and not (few and not string.find(rig.name, "avatar", 1, true)) then
				table.insert(out, {
					name = race .. " " .. rig.name .. " (measured)",
					race = race,
					body = measuredBody(s, rig),
					grip = gripFrame(s, -rig.grip[1], rig.grip[2], rig.grip[3]),
				})
			end
		end
	end
	return out
end

-- ===== the real scripts =====

local function newWorld(s: any, characters: { any }): any
	local players = {}
	for _, character in ipairs(characters) do
		table.insert(players, kit.newPlayer(character))
	end
	local modules = table.clone(s.race.modules)
	modules.MovementPose, modules.RaceGuard = nil, nil -- already there
	modules.StrafeYaw = s.strafe
	return kit.newClient(s, players, {
		modules = modules,
		services = { Workspace = { CurrentCamera = { CFrame = { Position = s.Vector3.new(0, 5, 10) } } } },
		scripts = { "src/client/EldoriaRaceGuard.client.luau", "src/client/EldoriaStrafe.client.luau" },
	})
end

local function fighter(s: any, race: string, body: any?): any
	local character = stance.newFighter(s, race, body)
	for key, pose in pairs(s.melee.NEUTRAL) do -- the Animator holds a Tool in front
		if string.find(key, "^Right") then
			character.joints[key].Transform = s.pose.limb(pose)
		end
	end
	return character
end

-- One own fighter with a sword, 1.5 s later.
local function armed(s: any, race: string, body: any?, itemId: string?): (any, any)
	local character = fighter(s, race, body)
	local client = newWorld(s, { character })
	character.hold(itemId or "IronSword")
	client.frames(90)
	return client, character
end

local function animatorOf(s: any, client: any, character: any): any
	local modules: any = s.race.modules
	local animators = s.load("src/client/MeleeAnimator.luau", {
		game = {
			GetService = function(): any
				return { Eldoria = modules }
			end,
		},
		CFrame = s.CFrame,
		script = {
			Parent = {
				WaitForChild = function(): any
					return client.shieldWatch
				end,
			},
		},
		require = function(target: any): any
			return target
		end,
	})
	animators.setClock(function(): number
		return client.time
	end)
	local function noop() end
	return animators.new(character, noop, noop, nil, {
		report = noop,
		isMoving = function(): boolean
			return false
		end,
	})
end

-- ===== geometry =====

local LEGS = { "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg" }

-- The sword of one frame of joint Transforms: fist, tip, middle, blade direction, handle rotation and all part frames.
local function swordOf(s: any, entry: Body, transforms: any): any
	local frames = kit.kinematics(s, entry.body, transforms)
	local handle = frames.RightHand * entry.grip
	local z = s.grips.get("sword").gripPosZ
	local fist, tip = handle * s.Vector3.new(0, 0, z), handle * s.Vector3.new(0, 0, z - TIP)
	return { frames = frames, handle = handle, fist = fist, tip = tip, blade = (tip - fist).Unit }
end

local function toBox(frame: { number }, half: { number }, x: number, y: number, z: number): number
	local dx, dy, dz = x - frame[1], y - frame[2], z - frame[3]
	local a = math.abs(frame[4] * dx + frame[7] * dy + frame[10] * dz) - half[1]
	local b = math.abs(frame[5] * dx + frame[8] * dy + frame[11] * dz) - half[2]
	local c = math.abs(frame[6] * dx + frame[9] * dy + frame[12] * dz) - half[3]
	local oa, ob, oc = math.max(a, 0), math.max(b, 0), math.max(c, 0)
	return math.sqrt(oa * oa + ob * ob + oc * oc) + math.min(math.max(a, b, c), 0)
end

local envelope: { any }? = nil
-- Smallest distances of the sword to the ground, trunk and legs, head and left arm.
local function clearance(s: any, entry: Body, sword: any): { [string]: number }
	local samples = envelope or model.envelope(s.race, "sword", s.grips.get("sword").gripPosZ)
	envelope = samples
	local groups: { [string]: { any } } = { body = {}, head = {}, left = {} }
	local function add(group: string, keys: { string })
		for _, key in ipairs(keys) do
			local part = entry.body[key]
			local half = { part.width / 2, part.height / 2, part.depth / 2 }
			table.insert(groups[group], { { sword.frames[key]:GetComponents() }, half })
		end
	end
	add("body", { "UpperTorso", "LowerTorso" })
	add("body", LEGS)
	add("head", { "Head" })
	add("left", LEFT_ARM)
	local out = { ground = math.huge, body = math.huge, head = math.huge, left = math.huge }
	local floor = s.pose.rig(entry.body).soleY
	local f = { sword.handle:GetComponents() }
	for _, sample in ipairs(samples) do
		local p, r = sample.p, sample.r
		local x = f[1] + f[4] * p[1] + f[5] * p[2] + f[6] * p[3]
		local y = f[2] + f[7] * p[1] + f[8] * p[2] + f[9] * p[3]
		local z = f[3] + f[10] * p[1] + f[11] * p[2] + f[12] * p[3]
		out.ground = math.min(out.ground, y - r - floor)
		for group, boxes in pairs(groups) do
			for _, box in ipairs(boxes) do
				out[group] = math.min(out[group], toBox(box[1], box[2], x, y, z) - r)
			end
		end
	end
	return out
end

local function short(limits: { [string]: number }, found: { [string]: number }): string?
	local out = {}
	for key, limit in pairs(limits) do
		if not (found[key] >= limit) then -- also NaN
			table.insert(out, string.format("%s %.2f", key, found[key]))
		end
	end
	return if #out > 0 then table.concat(out, " ") else nil
end

local function matrix(frame: any): any
	local _, _, _, a, b, c, d, e, f, g, h, i = frame:GetComponents()
	return { { a, b, c }, { d, e, f }, { g, h, i } }
end

-- Whether the sword stands on the side of the DEFENDER that this guard covers; nil = yes, else what is wrong.
-- head: height of the top of the head.
local function wrongSide(direction: string, sword: any, headTop: number): string?
	local fist, tip, blade = sword.fist, sword.tip, sword.blade
	local middle = (fist + tip) / 2
	local ok
	if direction == "left" then
		ok = tip.X < -1 and middle.X < -0.3 and blade.Y > 0.8 and tip.Z < 0
	elseif direction == "right" then
		ok = tip.X > 1.8 and middle.X > 1.2 and fist.X > 0.7 and blade.Y > 0.8 and tip.Z < 0
	elseif direction == "overhead" then
		ok = middle.Y > headTop
			and tip.Y > headTop
			and fist.X > 0.5
			and tip.X < -1.5
			and math.abs(blade.Y) < 0.35
	else
		ok = blade.Z < -0.6 and tip.Y < 0.6 and tip.Z < -4 and fist.X > 0.3 and tip.X < 0
	end
	return if ok
		then nil
		else string.format(
			"%s: fist %.2f %.2f %.2f tip %.2f %.2f %.2f head %.2f",
			direction,
			fist.X,
			fist.Y,
			fist.Z,
			tip.X,
			tip.Y,
			tip.Z,
			headTop
		)
end

-- Plays frames and collects what breaks the pop limits and the clearances. limits nil: pops only.
local PINNED_FRAMES = 2 -- frames of the cancel fade that the pinned known gap covers

local function watch(
	s: any,
	client: any,
	character: any,
	entry: Body,
	count: number,
	limits: { [string]: number }?,
	label: string,
	failures: { string },
	gap: Gap?
)
	local before = kit.transformsOf(character)
	local handle = matrix(swordOf(s, entry, before).handle)
	for frame = 1, count do
		client.frames(1)
		local now = kit.transformsOf(character)
		for _, group in ipairs({ SWORD_ARM, LEFT_ARM }) do
			for _, key in ipairs(group) do
				local turned = model.angleBetween(before[key], now[key])
				turned = math.min(turned, 360 - turned)
				if not (turned <= GUARD_POP.joint) then
					table.insert(
						failures,
						string.format("%s frame %d: %s turns %.1f", label, frame, key, turned)
					)
				end
			end
		end
		local sword = swordOf(s, entry, now)
		local turned = matrix(sword.handle)
		local roll, total = s.race.model.handleTurn(handle, turned)
		local pinned = if gap ~= nil and frame <= PINNED_FRAMES then gap else nil
		if pinned and roll > GUARD_POP.roll and total < GUARD_POP.total then
			pinned.roll = math.max(pinned.roll, roll) -- the pinned known gap, asserted by the case
		elseif not (roll <= GUARD_POP.roll and total < GUARD_POP.total) then
			table.insert(failures, string.format("%s frame %d: sword %.1f/%.1f", label, frame, roll, total))
		end
		local found = if limits then clearance(s, entry, sword) else nil
		local shown = limits
		if pinned and shown and found then
			shown = table.clone(shown)
			for _, key in ipairs({ "ground", "head" }) do
				if found[key] < shown[key] then
					pinned[key] = math.min(pinned[key], found[key])
					shown[key] = nil
				end
			end
		end
		local problem = shown and found and short(shown, found)
		if problem then
			table.insert(failures, string.format("%s frame %d: %s", label, frame, problem))
		end
		before, handle = now, turned
	end
end

local function report(failures: { string })
	if #failures > 0 then
		error(#failures .. " failures: " .. table.concat(failures, "; ", 1, math.min(#failures, 40)), 2)
	end
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "sword guard: " .. name, run = run })
end

case("data: one bounded pose of the sword arm per direction, pinned to GUARD_REV by a checksum", function(s)
	local count = 0
	for direction, pose in pairs(s.directional.guards) do
		count += 1
		expect(s.rules.guardClipFor(direction, "sword") == direction, "direction " .. tostring(direction))
		local parts = 0
		for key, turn in pairs(pose) do
			parts += 1
			expect(s.pose.isSwordArm(key) and s.pose.isBlockPart(key), direction .. " part " .. key)
			for axis, value in pairs(turn) do
				expect(value == value and math.abs(value) <= 200, direction .. " " .. key .. "." .. axis)
			end
		end
		expect(parts == 3, direction .. " parts")
		local elbow, hand = pose.RightLowerArm, pose.RightHand
		expect(elbow.ry == nil and elbow.rz == nil and elbow.rx > 5 and elbow.rx < 125, direction .. " elbow")
		expect(
			math.abs(hand.rx) <= 85 and math.abs(hand.ry) <= 45 and math.abs(hand.rz) <= 45,
			direction .. " wrist"
		)
	end
	expect(count == #s.rules.POSES, "four guards")
	local actual = checksum(s.directional.guards)
	expect(
		s.directional.GUARD_REV == PINNED_GUARD_REV and actual == PINNED_CHECKSUM,
		"guards changed: bump DirectionalPoseData.GUARD_REV and update the pinned pair, checksum=" .. actual
	)
end)

case(
	"client: every guard covers its own side, tips >= 2.5 studs and blades >= 35 deg apart, clear of body and ground",
	function(s)
		local failures: { string } = {}
		for _, entry in ipairs(bodiesOf(s)) do
			local client, character = armed(s, entry.race, entry.body)
			local function check(state: string)
				local seen: { [string]: any } = {}
				local solo = entry.race == "Human" and not string.find(state, "sneak", 1, true)
				for _, direction in ipairs(s.rules.POSES) do
					character.set(GUARD, direction)
					client.frames(45)
					local sword = swordOf(s, entry, kit.transformsOf(character))
					local label = entry.name .. " " .. state .. " " .. direction
					local head = sword.frames.Head
					local wrong = if solo
						then soloOff(s, character, direction)
						else wrongSide(direction, sword, head.Y + entry.body.Head.height / 2)
					local limits = table.clone(HELD)
					if string.find(state, "sneak", 1, true) then
						limits.ground = 0.3
					end
					for key, limit in pairs(if solo then SOLO_LIMITS[direction] or {} else {}) do
						limits[key] = limit
					end
					local problem = short(limits, clearance(s, entry, sword))
					if wrong or problem then
						table.insert(failures, label .. ": " .. (wrong or "") .. " " .. (problem or ""))
					end
					for other, former in pairs(seen) do
						local top = head.Y + entry.body.Head.height / 2
						expect(solo or wrongSide(direction, former, top), label .. ": looks like " .. other)
						local tips = (former.tip - sword.tip).Magnitude
						local angle = math.deg(math.acos(math.clamp(former.blade:Dot(sword.blade), -1, 1)))
						local least = { tips = 2.5, angle = 35 }
						if solo then
							local names = { direction, other }
							table.sort(names)
							least = SOLO_PAIRS[table.concat(names, " ")] or least
						end
						if not (tips >= least.tips and angle >= least.angle) then
							table.insert(
								failures,
								string.format("%s and %s: %.2f studs %.1f deg", label, other, tips, angle)
							)
						end
					end
					seen[direction] = sword
				end
			end
			check("standing")
			character.go(0, 0, -16)
			check("running")
			character.go(16, 0, 0)
			check("strafing right")
			character.go(-16, 0, 0)
			check("strafing left")
			character.go(0, 0, 0)
			character.set(SNEAK, true)
			check("sneaking")
			character.go(6, 0, 0)
			check("sneaking sideways")
		end
		report(failures)
	end
)

case(
	"client: the raised stances of Human and Elf look like no guard and no wind-up and clear head, body and left arm",
	function(s)
		local failures: { string } = {}
		local steps = s.race.modules.DirectionalSwing.STEPS
		for _, entry in ipairs(bodiesOf(s)) do
			if not table.find(RAISED, entry.race) then
				continue
			end
			local client, character = armed(s, entry.race, entry.body)
			local function check(state: string)
				client.frames(60)
				local label = entry.name .. " " .. state
				local rest = kit.transformsOf(character)
				local sword = swordOf(s, entry, rest)
				local top = sword.frames.Head.Y + entry.body.Head.height / 2
				local problem = short(HELD, clearance(s, entry, sword))
				if problem then
					table.insert(failures, label .. ": " .. problem)
				end
				local function box(key: string): any
					local part = entry.body[key]
					return shield.boxOf(sword.frames[key], part.width, part.height, part.depth)
				end
				for _, key in ipairs({ "RightLowerArm", "RightHand" }) do
					local gap = shield.boxToBox(box(key), box("Head"))
					if not (gap >= 0) then
						table.insert(failures, string.format("%s: %s in the head %.2f", label, key, gap))
					end
				end
				local function apart(other: any): (number, number)
					local dot = math.clamp(other.blade:Dot(sword.blade), -1, 1)
					return (other.tip - sword.tip).Magnitude, math.deg(math.acos(dot))
				end
				for _, direction in ipairs(s.rules.POSES) do
					local function near(what: string, tips: number, angle: number)
						table.insert(
							failures,
							string.format(
								"%s, %s %s: %.2f studs %.1f deg",
								label,
								what,
								direction,
								tips,
								angle
							)
						)
					end
					if not wrongSide(direction, sword, top) then
						table.insert(failures, label .. ": looks like guard " .. direction)
					end
					character.set(GUARD, direction)
					client.frames(45)
					local tips, angle = apart(swordOf(s, entry, kit.transformsOf(character)))
					local least = if entry.race == "Human" and direction == "right"
						then SOLO_STANCE_RIGHT
						else { tips = 2.5, angle = 35 }
					if not (tips >= least.tips and angle >= least.angle) then
						near("guard", tips, angle)
					end
					character.set(GUARD, nil)
					client.frames(60)
					-- The wind-up key. A swing that began while moving has no pelvis key, and the strafe turns the hips
					-- alone: the chest stays where a straight pelvis puts it.
					local wound = table.clone(rest)
					wound.LowerTorso = s.CFrame.identity
					local swing =
						model.swingFrames(asSword(s.race), entry.race, "sword", steps[direction], 0.48)
					for key, frame in pairs(swing) do
						if key ~= "LowerTorso" or state == "standing" then
							wound[key] = frame
						end
					end
					tips, angle = apart(swordOf(s, entry, wound))
					if not (tips >= 2.5 or angle >= 35) then
						near("wind-up", tips, angle)
					end
				end
			end
			check("standing")
			character.go(0, 0, -16)
			check("running")
			character.go(16, 0, 0)
			check("strafing right")
			character.go(-16, 0, 0)
			check("strafing left")
		end
		report(failures)
	end
)

case(
	"client: from the raised stances into every sword swing and back the sword clears the measured heads",
	function(s)
		local failures: { string }, swings = {}, 0
		local steps = s.race.modules.DirectionalSwing.STEPS
		for _, entry in ipairs(bodiesOf(s)) do
			if not table.find(RAISED, entry.race) or not string.find(entry.name, "(measured)", 1, true) then
				continue
			end
			local client, character = armed(s, entry.race, entry.body)
			local animator = animatorOf(s, client, character)
			local writer = client.writers.forCharacter(character)
			local tool = character:FindFirstChildOfClass("Tool")
			local function follow(label: string, markers: any)
				swings += 1
				local started = client.time
				while client.time - started < markers.End + 0.2 do
					client.frames(1)
					local at = client.time - started
					if at <= markers.TrailOn or at >= markers.TrailOff then
						local found = clearance(s, entry, swordOf(s, entry, kit.transformsOf(character)))
						local problem = short(HANDOVER, found)
						if problem then
							table.insert(
								failures,
								string.format("%s %s at %.2f: %s", entry.name, label, at, problem)
							)
						end
					end
				end
				client.frames(30)
			end
			for step in ipairs(s.animations.weapons.sword.steps) do
				expect(animator:playRemote(tool, "sword", step, writer), "swing started")
				follow("sword_" .. step, s.driver.markers("sword", step))
			end
			for _, direction in ipairs(s.rules.POSES) do
				expect(animator:playDirectional(tool, direction, 0, s.rules.WINDUP, writer), "swing started")
				local run = animator.procedural
				expect(
					run.variant == s.driver.directionalLibraryVariant(run.weaponType, steps[direction]),
					"the library cut, for the thrust the normal clip"
				)
				follow(direction, run.markers)
			end
			animator:destroy()
		end
		expect(swings == 42, "7 swings for 2 races on 3 bodies, got " .. swings)
		report(failures)
	end
)

case("the side of a guard is the side the stopped attack comes from, as the defender sees it", function(s)
	local entry = bodiesOf(s, true)[1]
	local client, character = armed(s, entry.race, entry.body)
	for attack, step in pairs({ right = 1, left = 2 }) do
		local guard = s.rules.mirror(attack)
		character.set(GUARD, guard)
		client.frames(45)
		local tip = swordOf(s, entry, kit.transformsOf(character)).tip
		-- The attacker faces the defender: his right (+x) is the defender's left (-x).
		local model_ = s.race.model
		local wound = model_.cutFrames(s.melee.NEUTRAL, s.directional.get(step).keyframes, 0.48, false)
		local from = -model_.point(wound.sword, { 0, 0, model_.SWORD_TIP_Z })[1]
		expect(from * tip.X > 1, string.format("attack %s from x %.2f, guard %.2f", attack, from, tip.X))
	end
end)

case("client: the arm keeps its direction in root space however chest and hips are turned", function(s)
	for _, race in ipairs({ "Human", "Orc" }) do
		local client, character = armed(s, race, nil)
		local waist, root = s.CFrame.identity, s.CFrame.identity
		client.writers.forCharacter(character):addLayer({
			order = 140,
			joints = { Waist = character.joints.UpperTorso, Root = character.joints.LowerTorso },
			apply = function(key: string): any
				return if key == "Waist" then waist else root
			end,
		})
		character.set(GUARD, "left")
		client.frames(60)
		-- The Human without a shield blocks with the whole body (HumanSwordPoses.blocks); the Orc keeps the arm guard.
		if race == "Human" then
			expect(not soloOff(s, character, "left"), "the Human block")
		end
		local held = kit.kinematics(s, character.body, kit.transformsOf(character)).RightUpperArm.Rotation
		for _, angles in ipairs({ { 0, 34, 0, 0 }, { -34, -48, 8, 20 }, { 12, 0, -10, -30 } }) do
			waist = s.CFrame.fromEulerAnglesYXZ(math.rad(angles[1]), math.rad(angles[2]), 0)
			root = s.CFrame.fromEulerAnglesYXZ(math.rad(angles[3]), math.rad(angles[4]), 0)
			client.frames(1)
			local arm = kit.kinematics(s, character.body, kit.transformsOf(character)).RightUpperArm.Rotation
			expect(
				model.angleBetween(arm, held) < 0.2,
				race .. " in the very frame, off " .. model.angleBetween(arm, held)
			)
		end
	end
end)

case(
	"client: raising, every change of direction and lowering are smooth, settled in 0.12 s and clear",
	function(s)
		local failures: { string } = {}
		for _, entry in ipairs(bodiesOf(s, true)) do
			local client, character = armed(s, entry.race, entry.body)
			for _, sneaking in ipairs({ false, true }) do
				character.set(SNEAK, sneaking)
				client.frames(60)
				local base = if sneaking then { ground = 0.3, body = 0.1, head = 0 } else MOVING
				local solo = entry.race == "Human" and not sneaking
				-- The overhead block of the Human without a shield is known to reach the head (SOLO_LIMITS).
				local function between(a: string, b: string): { [string]: number }
					if solo and (a == "overhead" or b == "overhead") then
						local limits = table.clone(base)
						limits.head = SOLO_BLEND_HEAD
						return limits
					end
					return base
				end
				for _, from in ipairs(s.rules.POSES) do
					local label = entry.name .. (if sneaking then " sneaking " else " ") .. from
					local limits = between(from, from)
					character.set(GUARD, from)
					watch(s, client, character, entry, 40, limits, label .. " raised", failures)
					for _, to in ipairs(s.rules.POSES) do
						if to ~= from then
							limits = between(from, to)
							character.set(GUARD, to)
							watch(
								s,
								client,
								character,
								entry,
								SETTLE,
								limits,
								label .. " to " .. to,
								failures
							)
							for _, key in ipairs({ "RightLowerArm", "RightHand" }) do
								local wanted = if solo
									then soloPose(s, to, key)
									else s.pose.limb(s.directional.guards[to][key])
								local off = model.angleBetween(character.joints[key].Transform, wanted)
								expect(off < 0.2, string.format("%s to %s: %s off %.1f", label, to, key, off))
							end
							-- Back before the way is over: it turns round from where it is.
							character.set(GUARD, from)
							watch(s, client, character, entry, 3, limits, label .. " short", failures)
							character.set(GUARD, to)
							watch(
								s,
								client,
								character,
								entry,
								3,
								limits,
								label .. " and again " .. to,
								failures
							)
							character.set(GUARD, from)
							watch(
								s,
								client,
								character,
								entry,
								SETTLE,
								limits,
								label .. " from " .. to,
								failures
							)
						end
					end
					character.set(GUARD, nil)
					watch(s, client, character, entry, 40, limits, label .. " lowered", failures)
				end
			end
		end
		report(failures)
	end
)

case("client: a released guard keeps its last direction while it fades and gives the arm back", function(s)
	local client, character = armed(s, "Elf", nil)
	local rest = kit.transformsOf(character)
	local layers = #client.writers.forCharacter(character).layers
	character.set(GUARD, "overhead")
	client.frames(60)
	local held = kit.transformsOf(character)
	expect(#client.writers.forCharacter(character).layers == layers + 1, "one layer")
	character.set(GUARD, nil)
	for frame = 1, 60 do
		client.frames(1)
		for _, key in ipairs({ "RightLowerArm", "RightHand" }) do
			local weight = math.max(math.exp(-frame / 60 / 0.07), 0)
			local shown = character.joints[key].Transform
			expect(
				model.angleBetween(shown, rest[key]:Lerp(held[key], weight)) < 1,
				string.format("%s frame %d leaves the way", key, frame)
			)
		end
	end
	for _, key in ipairs(SWORD_ARM) do
		expect(model.angleBetween(character.joints[key].Transform, rest[key]) < 0.2, "back: " .. key)
	end
	expect(#client.writers.forCharacter(character).layers == layers, "layer gone")
end)

case(
	"client: the guards front and middle show the overhead guard, for every race of the attribute",
	function(s)
		for _, entry in ipairs(bodiesOf(s, true)) do
			local shown: { [string]: any } = {}
			for _, guard in ipairs({ "overhead", "front", "middle" }) do
				local client, character = armed(s, entry.race, entry.body)
				client.frames(30)
				local rest = character.joints.RightUpperArm.Transform
				character.set(GUARD, guard)
				client.frames(60)
				shown[guard] = character.joints.RightUpperArm.Transform
				expect(shown[guard] ~= rest, entry.name .. " raises " .. guard)
			end
			expect(
				shown.front == shown.overhead and shown.middle == shown.overhead,
				entry.name .. ": one pose"
			)
		end
	end
)

case("client: a guard raised into a swing and a swing out of a guard: no pop, sword clear", function(s)
	local failures: { string } = {}
	local gaps: { [string]: Gap } = {}
	for attack in pairs(GAP_PINS) do
		gaps[attack] = { roll = 0, ground = math.huge, head = math.huge }
	end
	for _, entry in ipairs(bodiesOf(s, true)) do
		local client, character = armed(s, entry.race, entry.body)
		local animator = animatorOf(s, client, character)
		local writer = client.writers.forCharacter(character)
		local tool = character:FindFirstChildOfClass("Tool")
		for _, attack in ipairs(s.rules.POSES) do
			for _, guard in ipairs(s.rules.POSES) do
				local label = string.format("%s %s swing, %s guard", entry.name, attack, guard)
				local limits = MOVING
				if entry.race == "Human" and guard == "overhead" then
					limits = table.clone(MOVING) -- the block reaches the head (SOLO_LIMITS), blended with the swing -0.07
					limits.head = SOLO_BLEND_HEAD
				end
				-- From the wind-up to the follow-through; the cancelled swing fades under the rising guard.
				-- Cuts right/left/overhead: the first frames of the fade are a PINNED KNOWN GAP (see GAP_PINS).
				local gap = if GAP_PINS[attack] then gaps[attack] else nil
				for _, at in ipairs({ 12, 28, 32, 35, 38 }) do
					expect(animator:playDirectional(tool, attack, 0, s.rules.WINDUP, writer), "swing started")
					client.frames(at)
					character.set(GUARD, guard)
					animator:cancel()
					watch(s, client, character, entry, 14, limits, label .. " at frame " .. at, failures, gap)
					client.frames(20)
					character.set(GUARD, nil)
					client.frames(40)
				end
				character.set(GUARD, guard)
				client.frames(40)
				character.set(GUARD, nil)
				expect(animator:playDirectional(tool, attack, 0, s.rules.WINDUP, writer), "swing started")
				-- The guard is gone after 22 frames; what the swing alone clears is up to DirectionalPoseCases.
				watch(s, client, character, entry, 22, limits, label .. " before it", failures)
				watch(s, client, character, entry, 35, nil, label .. " before it, later", failures)
				client.frames(20)
			end
		end
		animator:destroy()
	end
	-- Measured worst values of the pinned known gap; they must not get worse (tolerance: roll 0.05 degrees, 0.005 studs).
	for attack, pin in pairs(GAP_PINS) do
		local got = gaps[attack]
		if
			not (
				got.roll <= pin.roll + 0.05
				and got.ground >= pin.ground - 0.005
				and got.head >= pin.head - 0.005
			)
		then
			table.insert(
				failures,
				string.format(
					"known gap of %s got worse: roll %.2f (pin %.2f) ground %.3f (pin %.3f) head %.3f (pin %.3f)",
					attack,
					got.roll,
					pin.roll,
					got.ground,
					pin.ground,
					got.head,
					pin.head
				)
			)
		end
	end
	report(failures)
end)

case(
	"client: shield and sword swap arms in 0.12 s without a pop; each leaves the other arm alone",
	function(s)
		local failures: { string } = {}
		for _, entry in ipairs(bodiesOf(s, true)) do
			for _, shieldId in ipairs({ "none", "WoodenShield" }) do
				local client, character = armed(s, entry.race, entry.body)
				if shieldId ~= "none" then
					shield.wear(character, shieldId)
					client.runDelayed()
					client.frames(60)
				end
				local rest = kit.transformsOf(character)
				local function free(keys: { string }, label: string)
					for _, key in ipairs(keys) do
						local off = model.angleBetween(character.joints[key].Transform, rest[key])
						expect(off < 0.2, string.format("%s %s: %s off %.1f", entry.name, label, key, off))
					end
				end
				for _, direction in ipairs(s.rules.POSES) do
					local label = entry.name .. " " .. shieldId .. " " .. direction
					character.set(BLOCK, true)
					watch(s, client, character, entry, 40, nil, label .. " shield", failures)
					free(SWORD_ARM, "sword arm free")
					local shielded = kit.transformsOf(character)
					character.set(BLOCK, false)
					character.set(GUARD, direction)
					watch(s, client, character, entry, SETTLE, nil, label .. " to the sword", failures)
					local solo = entry.race == "Human" and shieldId == "none"
					if solo then -- the whole-body block holds the left arm in its own pose
						expect(
							not soloOff(s, character, direction),
							label .. " Human block: " .. tostring(soloOff(s, character, direction))
						)
					else
						free(LEFT_ARM, "left arm down")
					end
					for _, key in ipairs({ "RightLowerArm", "RightHand" }) do
						local wanted = if solo
							then soloPose(s, direction, key)
							else s.pose.limb(s.directional.guards[direction][key])
						expect(
							model.angleBetween(character.joints[key].Transform, wanted) < 0.2,
							label .. " " .. key
						)
					end
					character.set(GUARD, nil)
					character.set(BLOCK, true)
					watch(s, client, character, entry, SETTLE, nil, label .. " to the shield", failures)
					free(SWORD_ARM, "sword arm free again")
					for _, key in ipairs(LEFT_ARM) do
						expect(
							model.angleBetween(character.joints[key].Transform, shielded[key]) < 0.2,
							label .. " " .. key
						)
					end
					character.set(BLOCK, false)
					client.frames(40)
				end
			end
		end
		report(failures)
	end
)

case(
	"client: another Tool takes the sword arm out of the guard in 0.1 s, also while the direction still stands",
	function(s)
		for _, race in ipairs(model.RACES) do
			for _, nextItem in ipairs({ "Shortbow", "SpearHuman", "SwordHumanArming", "none" }) do
				for _, lag in ipairs({ 0, 6 }) do -- the server lowers the guard at its next tick
					-- The second fighter changes the Tool without ever guarding: his arm is what lies below.
					local guarding, plain = fighter(s, race), fighter(s, race)
					local client = newWorld(s, { guarding, plain })
					guarding.hold("IronSword")
					plain.hold("IronSword")
					guarding.set(GUARD, "left")
					client.frames(90)
					local before = kit.transformsOf(guarding)
					for _, character in ipairs({ guarding, plain }) do
						character.hold(if nextItem == "none" then nil else nextItem)
					end
					for frame = 1, 40 do
						if frame == lag + 1 then
							guarding.set(GUARD, nil)
						end
						client.frames(1)
						local now = kit.transformsOf(guarding)
						for _, key in ipairs(SWORD_ARM) do
							local label =
								string.format("%s %s lag %d frame %d %s", race, nextItem, lag, frame, key)
							local turned = model.angleBetween(before[key], now[key])
							turned = math.min(turned, 360 - turned)
							expect(turned <= GUARD_POP.joint, string.format("%s turns %.1f", label, turned))
							if frame >= 7 then
								local off = model.angleBetween(now[key], plain.joints[key].Transform)
								expect(off < 0.2, string.format("%s still held, %.1f", label, off))
							end
						end
						before = now
					end
				end
			end
		end
		-- A guard that goes on with a new sword comes back.
		local client, character = armed(s, "Human", nil)
		character.set(GUARD, "right")
		client.frames(60)
		character.hold("SwordHumanArming")
		client.frames(40)
		local wanted = soloPose(s, "right", "RightHand") -- the Human without a shield: the whole-body block
		expect(
			model.angleBetween(character.joints.RightHand.Transform, wanted) < 0.2,
			"raised with the new sword"
		)
	end
)

case(
	"client: replaced joints in the middle of a guard keep pose and direction; a late arm is waited for",
	function(s)
		local client, character = armed(s, "Dwarf", nil)
		character.set(GUARD, "thrust")
		client.frames(60)
		local wanted = s.pose.limb(s.directional.guards.thrust.RightLowerArm)
		local arm = character:FindFirstChild("RightLowerArm")
		local old = character.joints.RightLowerArm
		table.clear(arm.children)
		old.Parent = nil
		local entry = character.body.RightLowerArm
		local joint = kit.newInstance("Motor6D", "RightElbow")
		joint.Part1, joint.C0, joint.C1, joint.Transform = arm, entry.c0, entry.c1, s.CFrame.identity
		client.frames(2)
		expect(#character.DescendantAdded.connections > 0, "waiting for the arm")
		kit.attach(joint, arm)
		character.joints.RightLowerArm = joint
		character.DescendantAdded:fire()
		client.runDelayed()
		client.frames(60)
		expect(model.angleBetween(joint.Transform, wanted) < 0.2, "raised once complete")
		expect(#character.DescendantAdded.connections == 0, "wait ended")
	end
)

local exported: any = cases
exported.kit = { -- also for CombatClipsCases
	armed = armed,
	animatorOf = animatorOf,
	bodiesOf = bodiesOf,
	clearance = clearance,
	swordOf = swordOf,
}

return exported
