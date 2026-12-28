--!strict
-- The Orc's shield block per direction (OrcSwordPoses.blocks, EldoriaBlockDir) through the REAL EldoriaMovementPose,
-- EldoriaRaceGuard, EldoriaStrafe, ShieldWatch and CharacterJointWriter. Lune only, no Studio run. Subject: the one of
-- SwordGuardCases. The control fighter blocks without a direction: today's block.
type Case = { name: string, run: (any) -> () }

local kit = (require("./MovementPoseCases") :: any).kit
local stance = (require("./LegStanceCases") :: any).kit
local shield = (require("./ShieldPoseCases") :: any).kit

local BLOCK, DIRECTION, SNEAK = "EldoriaBlocking", "EldoriaBlockDir", "EldoriaSneaking"
local LEGS = {
	"LeftUpperLeg",
	"LeftLowerLeg",
	"LeftFoot",
	"RightUpperLeg",
	"RightLowerLeg",
	"RightFoot",
}
local ARMS_AND_HEAD = {
	"Head",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
}
local SETTLE = 8 -- frames of 1/60 s that hold TURN_TIME (0.12 s)
local POP = 60 -- degrees per joint and frame, the limit of the sword guards
-- Every change from one direction to another, in one round.
local ROUND = {
	"right",
	"left",
	"right",
	"overhead",
	"left",
	"thrust",
	"left",
	"overhead",
	"thrust",
	"overhead",
	"right",
	"thrust",
	"right",
}
-- Clearances in studs: the limits of OrcSwordPoseCases, and the disc against the body (`trunk`: torso, head and legs).
local LIMITS: { [string]: number } = {
	ground = 0.6,
	body = 0.2,
	head = 0.05,
	disc = 0.1,
	arm = 0.25,
	right = 0.1,
	rightArm = 0.15,
	trunk = 0.05,
}
-- Measured below those: the worst of all bodies and gaits by phase, just under the measured value so that any worsening
-- fails.
-- hold: the approved poses themselves (the blade grazes the head, the pommel comes near the hip). The turns between `left`
-- (blade down across the front) and `overhead` or `right` take the blade past the head and, standing, the ground.
local KNOWN: { [string]: { [string]: number } } = {
	["hold left"] = { body = 0.178 },
	["hold overhead"] = { head = -0.126 },
	["raise left"] = { body = 0.178, ground = -0.334 },
	["raise overhead"] = { head = -0.19 },
	["lower left"] = { ground = -0.35 },
	["lower overhead"] = { head = -0.119 },
	["left to overhead"] = { arm = 0.175, body = 0.185, ground = -0.468, head = -0.486 },
	["overhead to left"] = { arm = 0.208, body = 0.176, ground = -0.513, head = -0.506 },
	["left to right"] = { head = -0.276 },
	["right to left"] = { body = 0.178, head = -0.248 },
	["left to thrust"] = { body = 0.179 },
	["thrust to left"] = { body = 0.178 },
	["overhead to right"] = { head = -0.12 },
	["right to overhead"] = { head = -0.126 },
	["overhead to thrust"] = { head = -0.127 },
	["thrust to overhead"] = { head = -0.132 },
}

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function angle(a: any, b: any): number
	local _, turn = (a.Rotation:Inverse() * b.Rotation):ToAxisAngle()
	turn = math.deg(math.abs(turn))
	return if turn ~= turn then 0 else math.min(turn, 360 - turn)
end

local function toCFrame(s: any, pose: any): any
	return s.CFrame.new(pose.x or 0, pose.y or 0, pose.z or 0) * s.pose.limb(pose)
end

-- Orientation of the chest in root space, drawn and shown.
local function chestOf(s: any, direction: string): any
	local pose = s.orc.blocks[direction]
	return toCFrame(s, pose.LowerTorso).Rotation * s.pose.limb(pose.UpperTorso)
end
local function chest(transforms: any): any
	return transforms.LowerTorso.Rotation * transforms.UpperTorso.Rotation
end

local function fighter(s: any, race: string, shielded: boolean, body: any?): any
	local character = stance.newFighter(s, race, body or stance.bodyOf(s, stance.BODIES[1]))
	if shielded then
		shield.wear(character, "WoodenShield")
	end
	return character
end

local function newWorld(s: any, characters: { any }, items: { string }?): any
	local players = {}
	for _, character in ipairs(characters) do
		table.insert(players, kit.newPlayer(character))
	end
	local modules = table.clone(s.race.modules)
	modules.MovementPose, modules.RaceGuard = nil, nil -- already there
	modules.StrafeYaw = s.strafe
	local client = kit.newClient(s, players, {
		modules = modules,
		services = { Workspace = { CurrentCamera = { CFrame = { Position = s.Vector3.new(0, 5, 10) } } } },
		scripts = { "src/client/EldoriaRaceGuard.client.luau", "src/client/EldoriaStrafe.client.luau" },
	})
	for index, character in ipairs(characters) do
		character.hold(if items then items[index] else "IronSword")
	end
	client.frames(90)
	return client
end

local function block(character: any, direction: string?)
	character.set(DIRECTION, direction)
	character.set(BLOCK, true)
end

local function release(character: any)
	character.set(DIRECTION, nil)
	character.set(BLOCK, false)
end

-- An Orc with sword and shield and his control, both blocking for a second; only the first one has a direction.
local function pair(s: any, direction: string?, body: any?): (any, any, any)
	local orc, control = fighter(s, "Orc", true, body), fighter(s, "Orc", true, body)
	local client = newWorld(s, { orc, control })
	block(orc, direction)
	block(control, nil)
	client.frames(60)
	return client, orc, control
end

local function off(a: any, b: any, parts: { string }?): number
	local most = 0
	for key, value in pairs(a) do
		if not parts or table.find(parts, key) then
			most = math.max(most, angle(value, b[key]), (value.Position - b[key].Position).Magnitude * 10)
		end
	end
	return most
end

local function same(one: any, two: any, label: string)
	local most = off(kit.transformsOf(one), kit.transformsOf(two))
	expect(most < 0.2, string.format("%s: %.2f off", label, most))
end

-- Standing in the pose of a direction.
local function settled(s: any, character: any, direction: string, label: string)
	local now, wanted = kit.transformsOf(character), {}
	for key, pose in pairs(s.orc.blocks[direction]) do
		wanted[key] = toCFrame(s, pose)
	end
	local most = off(wanted, now)
	expect(most < 0.2, string.format("%s %s: %.2f off", label, direction, most))
end

-- Plays frames and fails on a joint that jumps.
local function smooth(client: any, character: any, count: number, label: string)
	local before = kit.transformsOf(character)
	for frame = 1, count do
		client.frames(1)
		local now = kit.transformsOf(character)
		for key, value in pairs(now) do
			local turned = angle(before[key], value)
			expect(turned <= POP, string.format("%s frame %d: %s turns %.1f", label, frame, key, turned))
		end
		before = now
	end
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "orc block: " .. name, run = run })
end

case(
	"standing, every direction shows its whole pose; a change takes 0.12 s, also when it turns back",
	function(s)
		local client, orc = pair(s, ROUND[1])
		settled(s, orc, ROUND[1], "raised")
		for index = 2, #ROUND do
			local from, to = ROUND[index - 1], ROUND[index]
			orc.set(DIRECTION, to)
			smooth(client, orc, 3, from .. " to " .. to)
			orc.set(DIRECTION, from)
			smooth(client, orc, 3, to .. " turned back")
			orc.set(DIRECTION, to)
			smooth(client, orc, SETTLE, from .. " to " .. to)
			settled(s, orc, to, "after 0.12 s")
		end
	end
)

case(
	"only a standing Orc with a one-handed sword and a worn shield; everything else keeps today's block",
	function(s)
		for _, entry in ipairs({
			{ "Human", "IronSword", "shield" },
			{ "Elf", "IronSword", "shield" },
			{ "Dwarf", "IronSword", "shield" },
			{ "Orc", "StoneAxe", "shield" },
			{ "Orc", "IronSword", "none" },
		}) do
			local race, item, shielded = entry[1], entry[2], entry[3] == "shield"
			local one, control = fighter(s, race, shielded), fighter(s, race, shielded)
			local client = newWorld(s, { one, control }, { item, item })
			for _, direction in ipairs(s.rules.POSES) do
				block(one, direction)
				block(control, nil)
				client.frames(20)
				same(one, control, `{race} {item} shield={shielded} {direction}`)
			end
			local layers = client.writers.forCharacter(one).layers
			expect(#layers == #client.writers.forCharacter(control).layers, race .. " no further layer")
		end
		local client, orc, control = pair(s, "sideways")
		same(orc, control, "unknown direction")
		-- Sneaking keeps the crouch legs and today's block; standing up brings the pose back.
		for _, direction in ipairs(s.rules.POSES) do
			orc.set(DIRECTION, direction)
			client.frames(60)
			settled(s, orc, direction, "before")
			for _, character in ipairs({ orc, control }) do
				character.set(SNEAK, true)
			end
			smooth(client, orc, 60, direction .. " into the crouch")
			same(orc, control, direction .. " sneaking")
			for _, character in ipairs({ orc, control }) do
				character.set(SNEAK, false)
			end
			smooth(client, orc, 60, direction .. " out of the crouch")
			settled(s, orc, direction, "standing again")
		end
		-- An axe drawn behind the raised shield.
		orc.hold("StoneAxe")
		control.hold("StoneAxe")
		client.frames(90)
		same(orc, control, "axe in the hand")
	end
)

case(
	"strafing and walking: the chest stays on the aim, arms in the pose, legs are the ones of the walk",
	function(s)
		for _, direction in ipairs(s.rules.POSES) do
			local client, orc, control = pair(s, direction)
			for _, velocity in ipairs({
				{ 3, 0 },
				{ -3, 0 },
				{ 8, 0 },
				{ -16, 0 },
				{ 10, -10 },
				{ 0, -8 },
				{ 0, 8 },
			}) do
				local label = `{direction} at {velocity[1]} {velocity[2]}`
				orc.go(velocity[1], 0, velocity[2])
				control.go(velocity[1], 0, velocity[2])
				smooth(client, orc, 90, label)
				local now, plain = kit.transformsOf(orc), kit.transformsOf(control)
				if velocity[2] == 0 then
					expect(angle(now.LowerTorso, s.CFrame.new()) > 20, label .. ": the hips turn")
				end
				expect(angle(chest(now), chestOf(s, direction)) < 0.2, label .. ": chest off the aim")
				for _, key in ipairs(ARMS_AND_HEAD) do
					local wanted = s.pose.limb(s.orc.blocks[direction][key])
					expect(angle(now[key], wanted) < 0.2, label .. ": " .. key)
				end
				expect(
					off(plain, now, LEGS) < 0.2 and off(plain, now, { "LowerTorso" }) < 0.2,
					label .. ": legs"
				)
			end
			orc.go(0, 0, 0)
			smooth(client, orc, 90, direction .. " stopping")
			settled(s, orc, direction, "standing again")
		end
	end
)

case("a roll turns chest and shield arm with the body and hands back", function(s)
	for _, direction in ipairs(s.rules.POSES) do
		local client, orc = pair(s, direction)
		kit.dodge(client, orc, 1, 0.25)
		local turned = 0
		for frame = 1, 40 do
			client.frames(1)
			local now = kit.transformsOf(orc)
			turned = math.max(turned, angle(now.LowerTorso, s.CFrame.new()))
			local waist = angle(now.UpperTorso, s.CFrame.new())
			expect(waist < 60, string.format("%s frame %d: waist %.1f", direction, frame, waist))
		end
		expect(turned > 150, "rolled")
		client.frames(60)
		settled(s, orc, direction, "after the roll")
	end
end)

case(
	"a late direction joins the running block, a missing one leaves it, the last one stays in the fade-out",
	function(s)
		local client, orc, control = pair(s, nil)
		same(orc, control, "no direction yet")
		for _, sent in ipairs({ "front", "middle" }) do
			orc.set(DIRECTION, sent)
			client.frames(60)
			settled(s, orc, "overhead", sent)
		end
		orc.set(DIRECTION, "thrust")
		smooth(client, orc, 60, "late")
		settled(s, orc, "thrust", "late")
		orc.set(DIRECTION, nil)
		smooth(client, orc, 60, "missing")
		same(orc, control, "direction gone, block up")

		release(orc)
		client.frames(90)
		local rest, layers = kit.transformsOf(orc), #client.writers.forCharacter(orc).layers
		block(orc, "overhead")
		client.frames(60)
		local held = kit.transformsOf(orc)
		expect(#client.writers.forCharacter(orc).layers == layers + 2, "two layers")
		release(orc)
		for frame = 1, 60 do
			client.frames(1)
			local weight = math.exp(-frame / 60 / 0.07)
			for _, key in ipairs({ "RightLowerArm", "RightHand", "Head" }) do
				local way = rest[key]:Lerp(held[key], weight)
				expect(angle(orc.joints[key].Transform, way) < 1, `{key} frame {frame} leaves the way`)
			end
		end
		expect(off(rest, kit.transformsOf(orc)) < 0.2, "back in the stance")
		expect(#client.writers.forCharacter(orc).layers == layers, "both layers gone")
	end
)

case("replaced joints keep weight, direction and a running turn", function(s)
	local function replace(character: any, key: string)
		local part, old = character:FindFirstChild(key), character.joints[key]
		table.clear(part.children)
		old.Parent = nil
		local joint = kit.newInstance("Motor6D", old.Name)
		joint.Part1, joint.C0, joint.C1, joint.Transform = part, old.C0, old.C1, s.CFrame.identity
		kit.attach(joint, part)
		character.joints[key] = joint
	end
	local client, orc = pair(s, "left")
	replace(orc, "LeftLowerArm")
	client.frames(2)
	settled(s, orc, "left", "in the hold")
	local twin = fighter(s, "Orc", true)
	local world = newWorld(s, { twin })
	block(twin, "left")
	world.frames(60)
	for _, entry in ipairs({ { client, orc }, { world, twin } } :: { any }) do
		entry[2].set(DIRECTION, "overhead")
		entry[1].frames(3)
	end
	replace(orc, "RightUpperArm")
	client.frames(2) -- the frame that notices it writes with the new layers one frame later
	world.frames(1)
	local early = off(kit.transformsOf(twin), kit.transformsOf(orc))
	world.frames(1)
	local late = off(kit.transformsOf(twin), kit.transformsOf(orc))
	expect(math.min(early, late) < 0.2, string.format("turn goes on: %.2f %.2f", early, late))
	client.frames(SETTLE)
	settled(s, orc, "overhead", "after the turn")
end)

case(
	"clearance: every Orc body, standing and walking, held and in every turn: sword, disc, arms and body",
	function(s)
		local look = s.grips.raceOverride("Orc", "IronSword")
		local grip =
			{ gripPitchDeg = look.gripPitchDeg, gripPosZ = look.gripPosZ or s.grips.get("sword").gripPosZ }
		local failures: { string } = {}
		local worst: { [string]: { [string]: number } } = {}
		for _, entry in ipairs(stance.BODIES) do
			local body = stance.bodyOf(s, entry)
			local sole = s.pose.rig(body).soleY
			for _, gait in ipairs({ "standing", "walking" }) do
				local orc = fighter(s, "Orc", true, body)
				local client = newWorld(s, { orc })
				if gait == "walking" then
					orc.go(0, 0, -8)
					client.frames(90)
				end
				local function sample(phase: string, count: number)
					local low = worst[phase] or {}
					worst[phase] = low
					local function lower(key: string, value: number)
						low[key] = math.min(low[key] or math.huge, value)
					end
					for _ = 1, count do
						client.frames(1)
						local scene = shield.sceneOf(s, body, kit.transformsOf(orc), "sword", grip)
						local found = shield.measure(scene)
						lower("trunk", found.body)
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
				end
				for _, direction in ipairs(s.rules.POSES) do
					block(orc, direction)
					sample("raise " .. direction, 30)
					client.frames(30)
					sample("hold " .. direction, 1)
					release(orc)
					sample("lower " .. direction, 30)
					client.frames(30)
				end
				block(orc, ROUND[1])
				client.frames(60)
				for index = 2, #ROUND do
					orc.set(DIRECTION, ROUND[index])
					sample(ROUND[index - 1] .. " to " .. ROUND[index], SETTLE)
				end
			end
		end
		for phase, low in pairs(worst) do
			for key, limit in pairs(LIMITS) do
				if not (low[key] >= ((KNOWN[phase] or {})[key] or limit)) then
					table.insert(failures, string.format("%s: %s %.3f", phase, key, low[key]))
				end
			end
		end
		table.sort(failures)
		expect(#failures == 0, table.concat(failures, "\n"))
	end
)

return cases
