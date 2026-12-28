--!strict
-- RaceSwordPoses: the table of races with own directional sword poses. The Orc and the Human (blocks without a shield only,
-- HumanSwordPoses) have an entry; variant choice and grips of every other race are unchanged. Subject: the one of
-- OrcSwordPoseCases ({ raceSword, orc, human, driver, grips, rules, CFrame }).
type Case = { name: string, run: (any) -> () }

local TYPE = "swordDirectional"

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "race sword poses: " .. name, run = run })
end

case("only the Orc and the Human have an entry and the Orc reads the Orc data", function(s)
	local names = {}
	for raceId in pairs(s.raceSword.byRace) do
		table.insert(names, raceId)
	end
	table.sort(names)
	expect(table.concat(names, ",") == "Human,Orc", "entries: " .. table.concat(names, ","))
	local entry = s.raceSword.get("Orc")
	expect(entry.variant == "orcShield" and s.raceSword.byVariant("orcShield") == entry, "variant")
	expect(entry.poseRev == s.orc.POSE_REV, "poseRev")
	expect(entry.shieldClips == s.orc.clips and entry.shieldBlocks == s.orc.blocks, "clips and blocks")
	expect(entry.swordClips == nil and entry.swordBlocks == nil, "no unshielded data yet")
	expect(entry.grip.gripPitchDeg == -50 and entry.grip.gripPosZByItem.SwordUndeadGrave == 1.75, "grip")
	for _, other in ipairs({ "Elf", "Dwarf", "", "orc" }) do
		expect(s.raceSword.get(other) == nil, other .. " has no entry")
	end
	expect(s.raceSword.get(nil) == nil and s.raceSword.get(5) == nil, "non-string")
	expect(s.raceSword.byVariant("shield") == nil and s.raceSword.byVariant(nil) == nil, "other variants")
end)

case("variant selection is unchanged for every race", function(s)
	local driver = s.driver
	for step = 1, 4 do
		expect(driver.variant(TYPE, step, true, "Orc") == "orcShield", "Orc " .. step)
		expect(driver.variant(TYPE, step, false, "Orc") == nil, "Orc without shield " .. step)
		for _, race in ipairs({ "Human", "Elf", "Dwarf", "none" }) do
			expect(
				driver.variant(TYPE, step, true, race) == driver.variant(TYPE, step, true),
				race .. " " .. step
			)
			expect(driver.variant(TYPE, step, false, race) == nil, race .. " without shield " .. step)
		end
	end
end)

local function toCFrame(s: any, pose: any): any
	return s.CFrame.fromEulerAnglesYXZ(math.rad(pose.rx or 0), math.rad(pose.ry or 0), math.rad(pose.rz or 0))
end

local function angle(a: any, b: any): number
	local _, turn = (a:Inverse() * b):ToAxisAngle()
	turn = math.deg(math.abs(turn))
	return if turn ~= turn then 0 else math.min(turn, 360 - turn)
end

local DIRECTION_OF = { solo_r = "right", solo_l = "left", solo_o = "overhead", solo_t = "thrust" }

case(
	"the Human entry has sword blocks, no grip, and raceOverride gives nil for a grip-less entry",
	function(s)
		local entry = s.raceSword.get("Human")
		expect(
			entry.swordBlocks == s.human.blocks and entry.poseRev == s.human.POSE_REV,
			"reads the Human data"
		)
		expect(
			entry.shieldBlocks == nil and entry.shieldClips == nil and entry.swordClips == nil,
			"nothing else"
		)
		expect(entry.grip == nil, "no grip")
		expect(s.raceSword.byVariant("humanSolo") == entry, "variant")
		expect(s.grips.raceOverride("Human", "IronSword") == nil, "Human keeps the shared grip")
		expect(s.grips.raceOverride("Orc", "IronSword").gripPitchDeg == -50, "Orc unchanged")
		-- the game holds a one-handed sword at -70; the wrist correction of the poses is made for it
		expect(s.grips.getForItem("sword", "IronSword").gripPitchDeg == -70, "game pitch")
		expect(s.human.AUTHORED_PITCH_DEG == -50 and s.human.WRIST_CORRECTION_DEG == -20, "correction")
	end
)

case("Human block data: valid, own bounds exactly five wider than the Orc, Orc bounds untouched", function(s)
	local errors = s.human.validate()
	expect(#errors == 0, table.concat(errors, "; "))
	local wider = {}
	for part, bounds in pairs(s.human.BOUNDS) do
		for field, limit in pairs(bounds) do
			local orcLimit = s.orc.BOUNDS[part][field]
			expect(limit >= orcLimit, part .. "." .. field .. " narrower")
			if limit ~= orcLimit then
				table.insert(wider, part .. "." .. field)
			end
		end
	end
	table.sort(wider)
	expect(
		table.concat(wider, ",") == "Head.ry,RightFoot.rx,RightFoot.rz,RightUpperArm.ry,RightUpperArm.rz",
		"wider: " .. table.concat(wider, ",")
	)
	-- the Orc would reject exactly those five values
	local orcErrors = s.orc.validatePoses(s.human.blocks)
	expect(#orcErrors == 5, "Orc bounds reject " .. #orcErrors)
	-- a broken pose is found
	local broken = table.clone(s.human.blocks.right)
	broken.RightHand = { rx = 200 }
	broken.Head = nil
	broken.Tail = {}
	expect(#s.human.validatePoses({ right = broken }) == 3, "bounds, missing and unknown part")
end)

case(
	"Human blocks: the approved values, by guard direction (attack left is stopped by guard right)",
	function(s)
		for _, direction in ipairs({ "left", "right", "overhead", "thrust" }) do
			expect(s.human.blocks[direction] ~= nil, direction)
			expect(s.rules.guardClipFor(direction, "sword") == direction, "pose key " .. direction)
		end
		for _, guard in ipairs({ "left", "right", "middle", "front" }) do
			expect(
				s.human.blocks[s.rules.guardClipFor(guard, "sword")] ~= nil,
				"a pose for the guard " .. guard
			)
		end
		-- solo_r guards the attack "left" of the attacker, so it is the guard "right"
		expect(s.rules.mirror("left") == "right" and DIRECTION_OF.solo_r == "right", "solo_r")
		expect(s.rules.mirror("right") == "left" and DIRECTION_OF.solo_l == "left", "solo_l")
		local b = s.human.blocks
		expect(b.right.RightUpperArm.ry == 115.9 and b.right.Head.ry == 62.1, "solo_r")
		expect(b.left.RightUpperArm.rz == -93.5 and b.left.UpperTorso.ry == 33, "solo_l")
		expect(b.overhead.RightUpperArm.rx == 150.8 and b.overhead.LowerTorso.y == -0.45, "solo_o")
		expect(b.thrust.RightUpperArm.ry == 124.3 and b.thrust.RightFoot.rx == 60.9, "solo_t")
		-- twist-free forearms, as given
		expect(b.right.RightLowerArm.ry == 34 and b.thrust.RightLowerArm.rz == -5.4, "plain forearms")
		expect(s.human.guard.RightLowerArm.rz == -98.8 and s.human.guard.LeftLowerArm.rx == 65, "guard")
		expect(s.human.POSE_REV == 1, "pinned revision")
	end
)

case("Human wrist correction: baked Rx(-20) keeps the blade as authored at pitch -50", function(s)
	local poses: { [string]: string } =
		{ solo_r = "right", solo_l = "left", solo_o = "overhead", solo_t = "thrust" }
	local worst = 0
	for name, direction in pairs(poses) do
		local authored = s.human.AUTHORED_HAND[name]
		local baked = s.human.blocks[direction].RightHand
		local game = s.grips.getForItem("sword", "IronSword").gripPitchDeg
		-- the handle follows the hand by the inverse of the grip
		local wanted = toCFrame(s, authored) * s.CFrame.Angles(math.rad(-s.human.AUTHORED_PITCH_DEG), 0, 0)
		local shown = toCFrame(s, baked) * s.CFrame.Angles(math.rad(-game), 0, 0)
		local off = angle(wanted, shown)
		worst = math.max(worst, off)
		expect(off < 0.1, name .. " blade off by " .. off)
		-- not vacuous: without the correction the blade is 20 degrees off
		local plain = toCFrame(s, authored) * s.CFrame.Angles(math.rad(-game), 0, 0)
		expect(math.abs(angle(wanted, plain) - 20) < 0.1, name .. " uncorrected")
	end
	local guard = toCFrame(s, s.human.guard.RightHand)
		* s.CFrame.Angles(math.rad(-s.grips.getForItem("sword", "IronSword").gripPitchDeg), 0, 0)
	local guardWanted = toCFrame(s, s.human.AUTHORED_HAND.solo_guard)
		* s.CFrame.Angles(math.rad(-s.human.AUTHORED_PITCH_DEG), 0, 0)
	expect(angle(guard, guardWanted) < 0.1, "guard")
end)

local function state(over: any?): any
	local base = {
		blockDirection = nil,
		shielding = false,
		shieldEquipped = false,
		guardDirection = "right",
		oneHandedSword = true,
		sneaking = false,
	}
	for key, value in pairs(over or {}) do
		base[key] = value
	end
	return base
end

case(
	"block choice: a Human without a shield shows the sword block; shield, Orc and sneaking are unchanged",
	function(s)
		local function choice(race: any, over: any?): string
			local kind, direction = s.raceSword.blockChoice(race, state(over))
			return tostring(kind) .. "/" .. tostring(direction)
		end
		for _, direction in ipairs({ "left", "right", "overhead", "thrust" }) do
			expect(
				choice("Human", { guardDirection = direction }) == "sword/" .. direction,
				"Human " .. direction
			)
		end
		expect(choice("Human", { sneaking = true }) == "nil/nil", "sneaking")
		expect(choice("Human", { oneHandedSword = false }) == "nil/nil", "no one-handed sword")
		expect(choice("Human", { guardDirection = false }) == "nil/nil", "no guard (prototype off)")
		expect(choice("Human", { guardDirection = "diagonal" }) == "nil/nil", "unknown direction")
		expect(choice("Human", { guardDirection = 3 }) == "nil/nil", "non-string direction")
		-- with a shield: the old block, and a Human has no shield blocks
		local shielded = { shieldEquipped = true, shielding = true, blockDirection = "left" }
		expect(choice("Human", shielded) == "nil/nil", "Human with shield")
		expect(choice("Human", { shieldEquipped = true }) == "nil/nil", "Human, shield worn, not raised")
		-- Orc: the shield block as before, no sword blocks
		expect(choice("Orc", shielded) == "shield/left", "Orc shield block")
		expect(
			choice("Orc", { shieldEquipped = true, shielding = true, blockDirection = "diagonal" })
				== "nil/nil",
			"dir"
		)
		expect(
			choice("Orc", { shieldEquipped = true, shielding = false, blockDirection = "left" }) == "nil/nil",
			"idle"
		)
		expect(
			choice("Orc", { shieldEquipped = false, shielding = true, blockDirection = "left" }) == "nil/nil",
			"shield gone"
		)
		expect(
			choice(
				"Orc",
				{ sneaking = true, shieldEquipped = true, shielding = true, blockDirection = "left" }
			) == "nil/nil",
			"Orc sneaking"
		)
		expect(choice("Orc", {}) == "nil/nil", "Orc without shield keeps the plain guard")
		for _, race in ipairs({ "Elf", "Dwarf", "none", "", 5 } :: { any }) do
			expect(choice(race, {}) == "nil/nil" and choice(race, shielded) == "nil/nil", tostring(race))
		end
		expect(choice(nil, {}) == "nil/nil", "no race yet")
	end
)

return cases
