--!strict
-- The Orc's own sword and shield clips (OrcSwordPoses) and his sword grip (WeaponGrips.raceOverride, RaceToolGrip): the
-- data, the choice of the clip, and the REAL MeleeAnimator, EldoriaRaceGuard, EldoriaMovementPose and CharacterJointWriter
-- together. Lune only, no Studio run. Subject: the one of ShieldPoseCases plus { orc }.
type Case = { name: string, run: (any) -> () }

local kit = (require("./MovementPoseCases") :: any).kit
local stance = (require("./LegStanceCases") :: any).kit
local shield = (require("./ShieldPoseCases") :: any).kit
local checksum = (require("./MeleePathReportCases") :: any).checksum

local TYPE = "swordDirectional"
-- Pinned: when a clip changes, bump POSE_REV and update both numbers.
local PINNED = { rev = 1, checksum = "8c125411 8f1fa02a e40058f7 9a8fcede" }
local HITS = { "right_c", "left_c", "over_c", "thrust_c" }
local LEFT = { "LeftUpperArm", "LeftLowerArm", "LeftHand" }
local LEGS = { "LowerTorso", "LeftUpperLeg", "LeftLowerLeg", "RightUpperLeg", "RightLowerLeg" }

-- Clearances in studs: the limits of ShieldStrikeCases (LIMITS there).
local LIMITS: { [string]: number } =
	{ ground = 0.6, body = 0.2, head = 0.05, disc = 0.1, arm = 0.25, right = 0.1, rightArm = 0.15 }
-- Measured below those, by "body|gait|clip", just under the measured value so that any worsening fails. ground: the
-- owner-approved ground contact of the standing overhead follow-through. head: left cut and thrust pass close by.
local KNOWN: { [string]: { [string]: number } } = {
	["block|standing|over_c"] = { ground = -0.335 },
	["calibrated|standing|over_c"] = { ground = -0.765 },
	["orc|standing|over_c"] = { ground = -0.184 },
	["orc calibrated|standing|over_c"] = { ground = -0.657 },
	["block|standing|left_c"] = { head = -0.032 },
	["block|walking|left_c"] = { head = -0.038 },
	["block|standing|thrust_c"] = { head = -0.010 },
	["block|walking|thrust_c"] = { head = -0.027 },
	["calibrated|standing|left_c"] = { head = -0.032 },
	["calibrated|walking|left_c"] = { head = -0.038 },
	["calibrated|standing|thrust_c"] = { head = -0.010 },
	["calibrated|walking|thrust_c"] = { head = -0.027 },
}

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function toCFrame(s: any, pose: any): any
	return s.CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0)
		* s.CFrame.fromEulerAnglesYXZ(math.rad(pose.rx or 0), math.rad(pose.ry or 0), math.rad(pose.rz or 0))
end

local function angle(a: any, b: any): number
	local _, turn = (a:Inverse() * b):ToAxisAngle()
	turn = math.deg(math.abs(turn))
	return if turn ~= turn then 0 else math.min(turn, 360 - turn)
end

local function sampleOf(s: any, step: number, part: string, t: number, variant: string?): any
	for _, sample in ipairs(s.driver.evaluate(TYPE, step, t, variant)) do
		if sample.part == part then
			return toCFrame(s, sample.from):Lerp(toCFrame(s, sample.to), sample.alpha)
		end
	end
	error("no sample of " .. part)
end

-- A fighter with a sword (and a shield) in his full stance. turn: EldoriaGripTurn of the Tool.
local function armed(s: any, race: string, shielded: boolean, turn: number?, body: any?): (any, any, any)
	local character = stance.newFighter(s, race, body or stance.bodyOf(s, stance.BODIES[1]))
	if shielded then
		shield.wear(character, "WoodenShield")
	end
	local client = stance.newWorld(s, { character })
	character.hold("IronSword")
	local tool = character:FindFirstChildOfClass("Tool")
	function tool.GetAttribute(_: any, name: string): any
		return if name == "_ItemId" then "IronSword" elseif name == "EldoriaGripTurn" then turn else nil
	end
	tool:GetAttributeChangedSignal("EldoriaGripTurn"):fire()
	client.frames(90)
	return client, character, tool
end

-- Starts a swing on the character's writer; options.moving is read every frame.
local function swing(s: any, client: any, character: any, tool: any, step: number, options: any): any
	local modules = s.race.modules
	local animators = s.load("src/client/MeleeAnimator.luau", {
		game = {
			GetService = function(): any
				return { Eldoria = modules }
			end,
		},
		CFrame = s.CFrame,
		script = { Parent = {
			WaitForChild = function(): any
				return client.shieldWatch
			end,
		} },
		require = function(target: any): any
			return target
		end,
	})
	animators.setClock(function(): number
		return client.time
	end)
	local function noop() end
	local animator = animators.new(character, noop, noop, nil, {
		report = noop,
		isMoving = function(): boolean
			return options.moving == true
		end,
	})
	local writer = client.writers.forCharacter(character)
	expect(animator:playRemote(tool, options.weaponType or TYPE, step, writer), "swing started")
	return animator
end

-- Largest turn of a joint in one frame.
local function largest(a: any, b: any, parts: { string }): number
	local most = 0
	for _, part in ipairs(parts) do
		most = math.max(most, angle(a[part], b[part]))
	end
	return most
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "orc sword: " .. name, run = run })
end

case("poses, blocks and clips are valid; the validator sees mistakes; the clips are pinned", function(s)
	local errors = s.orc.validate()
	expect(#errors == 0, table.concat(errors, "; "))
	local count = 0
	for _ in pairs(s.orc.poses) do
		count += 1
	end
	expect(count == 13, "13 attack keys")
	for _, direction in ipairs(s.rules.POSES) do
		expect(s.orc.blocks[direction], "block " .. direction)
	end
	local broken = table.clone(s.orc.poses.guard)
	broken.LeftUpperArm = { rz = -84.1 }
	broken.Head = nil
	expect(#s.orc.validatePoses({ guard = broken }) == 2, "bounds and a missing part")
	local clip = table.clone(s.orc.clips[1])
	clip.markers = table.clone(clip.markers)
	clip.markers.Hit = 0.5
	expect(#s.orc.validateClip(clip) == 1, "moved marker")
	local all = {}
	for _, entry in ipairs(s.orc.clips) do
		table.insert(all, checksum(entry))
	end
	local actual = table.concat(all, " ")
	expect(
		s.orc.POSE_REV == PINNED.rev and actual == PINNED.checksum,
		"clips changed: bump POSE_REV and pin " .. actual
	)
end)

case("the forearms bend like an elbow and turn only about their own axis", function(s)
	for _, set in ipairs({ s.orc.poses, s.orc.blocks }) do
		for name, poses in pairs(set) do
			for _, part in ipairs({ "RightLowerArm", "LeftLowerArm" }) do
				local along = toCFrame(s, poses[part]).UpVector
				expect(math.abs(along.X) < 0.01, name .. " " .. part .. " bends sideways")
			end
		end
	end
end)

case("a clip hits at 0.6 s, its body runs ahead of the arms, and the baking follows the easing", function(s)
	for step, name in ipairs(HITS) do
		local pose = s.orc.poses[name]
		local hit = sampleOf(s, step, "RightUpperArm", 0.6, "orcShield")
		expect(angle(hit, toCFrame(s, pose.RightUpperArm)) < 0.1, name .. " arm")
		local torso = sampleOf(s, step, "UpperTorso", 0.6 - s.orc.LEAD, "orcShield")
		expect(angle(torso, toCFrame(s, pose.UpperTorso)) < 0.1, name .. " torso")
	end
	-- u * u between 0.48 and 0.6 s
	local from = toCFrame(s, s.orc.poses.right_w.RightUpperArm)
	local to = toCFrame(s, s.orc.poses.right_c.RightUpperArm)
	for _, t in ipairs({ 0.5, 0.52, 0.54, 0.56, 0.58 }) do
		local u = (t - 0.48) / 0.12
		local off = angle(sampleOf(s, 1, "RightUpperArm", t, "orcShield"), from:Lerp(to, u * u))
		expect(off < 3, string.format("%.2f s is %.1f deg off", t, off))
	end
end)

case("only a directional swing of an Orc with a shield takes the clip", function(s)
	local driver = s.driver
	for step = 1, 4 do
		expect(driver.variant(TYPE, step, true, "Orc") == "orcShield", "Orc")
		expect(driver.variant(TYPE, step, false, "Orc") == nil, "no shield")
		expect(driver.ownsBody(TYPE, step, "orcShield"), "owns the body")
		expect(driver.markers(TYPE, step, "orcShield").Hit == s.rules.WINDUP, "server hit time")
		for _, race in ipairs({ "Human", "Elf", "Dwarf", "none" }) do
			local variant = driver.variant(TYPE, step, true, race)
			expect(variant == driver.variant(TYPE, step, true), race .. " unchanged")
			expect(variant == (if step == 3 then "shield" else nil), race .. " clip")
			expect(not driver.ownsBody(TYPE, step, variant), race .. " does not own the body")
		end
	end
	expect(driver.variant("sword", 3, true, "Orc") == "shield", "combo clips unchanged")
	expect(driver.variant("axe", 1, true, "Orc") == nil, "axe unchanged")
	expect(driver.poseRev(TYPE, "orcShield") == s.orc.POSE_REV, "own revision")
	expect(driver.poseRev(TYPE) == s.directional.POSE_REV, "the others keep theirs")
	local markers = driver.markers(TYPE, 1, "orcShield")
	expect(driver.ownShare(0.15, markers) == 0 and driver.ownShare(0.3, markers) == 1, "eases in")
	expect(driver.ownShare(0.72, markers) == 1 and driver.ownShare(0.95, markers) == 0, "eases out")
end)

case("standing, the clip owns arm, legs and pelvis over shield and stance, and gives them back", function(s)
	for step, name in ipairs(HITS) do
		local client, character, tool = armed(s, "Orc", true)
		local rest = kit.transformsOf(character)
		local animator = swing(s, client, character, tool, step, {})
		local before = rest
		for frame = 1, 75 do
			client.frames(1)
			local now = kit.transformsOf(character)
			local jump = math.max(largest(before, now, LEFT), largest(before, now, LEGS))
			expect(jump < 45, string.format("%s frame %d jumps %.1f deg", name, frame, jump))
			before = now
			if frame == 36 then
				for _, part in ipairs(LEFT) do
					local off = angle(now[part], toCFrame(s, s.orc.poses[name][part]))
					expect(off < 0.2, string.format("%s %s %.2f deg off", name, part, off))
				end
				for _, part in ipairs(LEGS) do
					local off = angle(now[part], sampleOf(s, step, part, 0.6, "orcShield"))
					expect(off < 0.2, string.format("%s %s %.2f deg off", name, part, off))
				end
				local turned = angle(now.UpperTorso, sampleOf(s, step, "UpperTorso", 0.6, "orcShield"))
				expect(turned < 0.2, "no race lean on top")
			end
		end
		expect(largest(rest, before, LEFT) < 1 and largest(rest, before, LEGS) < 1, name .. " returns")
		animator:destroy()
	end
end)

case(
	"walking off in the middle hands the legs over without a jump; the shield arm stays in the clip",
	function(s)
		local client, character, tool = armed(s, "Orc", true)
		local options = { moving = false }
		local animator = swing(s, client, character, tool, 4, options)
		client.frames(28)
		options.moving = true
		local before = kit.transformsOf(character)
		for _ = 1, 9 do
			client.frames(1)
			local now = kit.transformsOf(character)
			expect(largest(before, now, LEGS) < 30, "legs jump")
			before = now
		end
		local run = client.writers.forCharacter(character):swing()
		expect(run.ownLegs < 0.01 and run.ownArm > 0.99, "legs free, arm held")
		character.attributes.EldoriaSneaking = true
		client.frames(10)
		expect(run.ownArm < 0.01, "sneaking gives the arm back too")
		animator:destroy()
		expect(client.writers.forCharacter(character):swing() == nil, "ended")
	end
)

case("a cancelled swing fades its shares; sneaking and other races play the old clips", function(s)
	local client, character, tool = armed(s, "Orc", true)
	local animator = swing(s, client, character, tool, 1, {})
	client.frames(30)
	local run = client.writers.forCharacter(character):swing()
	expect(run.variant == "orcShield" and run.ownArm > 0.99, "full")
	run.windup = 0.6
	expect(animator:cancelDirectional(), "cancelled")
	client.frames(3)
	expect(run.ownArm > 0.2 and run.ownArm < 0.8 and run.ownLegs < 0.8, "fades")
	client.frames(6)
	expect(client.writers.forCharacter(character):swing() == nil, "over")
	character.set("EldoriaSneaking", true)
	animator = swing(s, client, character, tool, 3, {})
	expect(client.writers.forCharacter(character):swing().variant == "shield", "sneaking")
	animator:destroy()
	for _, race in ipairs({ "Human", "Elf", "Dwarf" }) do
		local world, fighter, sword = armed(s, race, true)
		local rest = kit.transformsOf(fighter)
		local other = swing(s, world, fighter, sword, 1, {})
		world.frames(36)
		expect(world.writers.forCharacter(fighter):swing().variant == nil, race .. " clip")
		expect(largest(rest, kit.transformsOf(fighter), LEFT) < 0.5, race .. " keeps the shield arm")
		other:destroy()
	end
end)

case(
	"the grip override: Orcs only (the Human entry has no grip), one turn on top of the base grip, back for another race",
	function(s)
		for _, race in ipairs({ "Human", "Elf", "Dwarf", "none" }) do
			expect(s.grips.raceOverride(race, "IronSword") == nil, race)
		end
		expect(s.grips.raceOverride(nil, "IronSword") == nil, "no race yet")
		local plain = s.grips.raceOverride("Orc", "IronSword")
		expect(plain.gripPitchDeg == -50 and plain.turnDeg == 20 and plain.gripPosZ == nil, "sword")
		expect(s.grips.raceOverride("Orc", "SwordUndeadGrave").gripPosZ == 1.75, "grave sword")
		expect(s.grips.getForItem("sword", "SwordUndeadGrave").gripPitchDeg == -70, "enemies unchanged")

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
		local function newTool(itemId: string, grip: any): any
			local tool: any = { Grip = grip, attributes = { _ItemId = itemId } }
			function tool.GetAttribute(_: any, name: string): any
				return tool.attributes[name]
			end
			function tool.SetAttribute(_: any, name: string, value: any)
				tool.attributes[name] = value
			end
			return tool
		end
		local base = s.CFrame.new(0, 0.1, 1.436) * s.CFrame.Angles(math.rad(-70), 0, 0)
		local grave, template = newTool("SwordUndeadGrave", base), newTool("OldSword", base)
		module.remember(grave, nil)
		expect(grave.Grip == base and grave.attributes.EldoriaGripTurn == nil, "RaceId comes later")
		local changed: any = nil
		local character: any = { race = nil }
		function character.GetAttribute(): any
			return character.race
		end
		function character.GetAttributeChangedSignal(): any
			return {
				Connect = function(_: any, fn: any)
					changed = fn
				end,
			}
		end
		module.watch(character, function(): any
			return { grave, template }
		end)
		character.race = "Orc"
		changed()
		changed() -- never adds up
		local wanted = s.CFrame.new(0, 0.1, 1.75) * s.CFrame.Angles(math.rad(-50), 0, 0)
		expect(angle(grave.Grip, wanted) < 0.01, "pitch -50")
		expect((grave.Grip.Position - wanted.Position).Magnitude < 1e-4, "over the position of the mesh")
		expect(grave.attributes.EldoriaGripTurn == 20, "published")
		expect(template.Grip == base and template.attributes.EldoriaGripTurn == nil, "not remembered")
		character.race = "Human"
		changed()
		expect(grave.Grip == base and grave.attributes.EldoriaGripTurn == nil, "restored")

		local prototype = newTool("SwordUndeadGrave", base)
		prototype.attributes.EldoriaVisualStatus = "Prototype"
		module.remember(prototype, "Orc")
		local kept = s.CFrame.new(0, 0.1, 1.436) * s.CFrame.Angles(math.rad(-50), 0, 0)
		expect(angle(prototype.Grip, kept) < 0.01, "prototype pitch -50")
		expect((prototype.Grip.Position - kept.Position).Magnitude < 1e-4, "prototype keeps its own position")
		expect(prototype.attributes.EldoriaGripTurn == 20, "prototype published")
	end
)

case(
	"the wrist takes the grip turn back in guard, sword block and the other clips, not in the Orc's",
	function(s)
		local turn = s.CFrame.Angles(math.rad(20), 0, 0)
		local _, plain = armed(s, "Orc", false)
		local client, character, tool = armed(s, "Orc", false, 20)
		local function wrist(from: any): any
			return from.joints.RightHand.Transform
		end
		expect(angle(wrist(plain) * turn, wrist(character)) < 0.1, "guard")
		for step = 1, 4 do
			local animator = swing(s, client, character, tool, step, {})
			client.frames(36)
			local variant = client.writers.forCharacter(character):swing().variant
			expect(variant == s.driver.directionalLibraryVariant(TYPE, step), "variant " .. step)
			local wanted = sampleOf(s, step, "RightHand", 0.6, variant) * turn
			expect(angle(wanted, wrist(character)) < 0.2, "clip " .. step)
			animator:destroy()
			client.frames(60)
		end
		for _, direction in ipairs(s.rules.POSES) do
			character.set("EldoriaGuardDir", direction)
			client.frames(60)
			local pose = s.pose.limb(s.directional.guards[direction].RightHand)
			expect(angle(pose * turn, wrist(character)) < 0.2, "sword block " .. direction)
		end
		local world, orc, sword = armed(s, "Orc", true, 20)
		local animator = swing(s, world, orc, sword, 1, {})
		world.frames(36)
		expect(angle(toCFrame(s, s.orc.poses.right_c.RightHand), wrist(orc)) < 0.2, "own clip")
		animator:destroy()
	end
)

case("a grip that arrives after the Tool refreshes the guard", function(s)
	local client, character, tool = armed(s, "Orc", false)
	local before = character.joints.RightHand.Transform
	function tool.GetAttribute(_: any, name: string): any
		return if name == "_ItemId" then "IronSword" elseif name == "EldoriaGripTurn" then 20 else nil
	end
	tool:GetAttributeChangedSignal("EldoriaGripTurn"):fire()
	client.frames(60)
	local wanted = before * s.CFrame.Angles(math.rad(20), 0, 0)
	expect(angle(wanted, character.joints.RightHand.Transform) < 0.1, "guard follows")
end)

case(
	"server wiring (source pins): swords only, authored templates stay, race changes reach every Tool",
	function(s)
		local server = s.read("src/server/EldoriaServer.server.luau")
		for _, needle in ipairs({
			'local ownGrip = not weaponTemplate or tool:GetAttribute("BladeAlongHandleY") == true',
			'if ownGrip and data.weaponType == "sword" and data.twoHanded ~= true then',
			"handToolDeps.tools(player)",
			"watchRaceGrip(character)",
			"watchRaceGrip(player.Character)",
		}) do
			expect(string.find(server, needle, 1, true), needle)
		end
	end
)

case("clearance: every Orc body, standing and walking: sword and arm clear of shield and body", function(s)
	local base = s.grips.get("sword")
	local look = s.grips.raceOverride("Orc", "IronSword")
	local grip = { gripPitchDeg = look.gripPitchDeg, gripPosZ = look.gripPosZ or base.gripPosZ }
	local failures: { string } = {}
	for _, entry in ipairs(stance.BODIES) do
		local body = stance.bodyOf(s, entry)
		local sole = s.pose.rig(body).soleY
		for _, walking in ipairs({ false, true }) do
			for step, name in ipairs(HITS) do
				local client, character, tool = armed(s, "Orc", true, look.turnDeg, body)
				if walking then
					character.go(0, 0, -8)
					client.frames(90)
				end
				local low: { [string]: number } = {}
				local function lower(key: string, value: number)
					low[key] = math.min(low[key] or math.huge, value)
				end
				local animator = swing(s, client, character, tool, step, { moving = walking })
				local started = client.time
				while client.time - started < s.driver.stepDuration(TYPE, step) + 0.3 do
					client.frames(1)
					local scene = shield.sceneOf(s, body, kit.transformsOf(character), "sword", grip)
					local found = shield.measure(scene)
					lower("disc", found.weapon)
					lower("arm", found.armWeapon)
					lower("right", found.right)
					lower("rightArm", found.armRight)
					for _, p in ipairs(scene.weapon) do
						lower("ground", p[2] - p[4] - sole)
						lower("head", shield.toBox(scene.head, p) - p[4])
						for _, group in ipairs({ scene.trunk, scene.legs }) do
							for _, box in ipairs(group) do
								lower("body", shield.toBox(box, p) - p[4])
							end
						end
					end
				end
				animator:destroy()
				for key, limit in pairs(LIMITS) do
					local floor = (
						KNOWN[`{entry.name}|{if walking then "walking" else "standing"}|{name}`] or {}
					)[key] or limit
					if not (low[key] >= floor) then
						table.insert(
							failures,
							string.format(
								"%s walking=%s %s: %s %.3f",
								entry.name,
								tostring(walking),
								name,
								key,
								low[key]
							)
						)
					end
				end
			end
		end
	end
	expect(#failures == 0, table.concat(failures, "; "))
end)

return cases
