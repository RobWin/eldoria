--!strict
-- Strafe hips: the pure StrafeYaw and the REAL EldoriaStrafe next to the real movement, guard, bow, swing and writer scripts.
-- Most client cases play the same thing in two worlds, with and without the strafe script: from the chest up nothing may
-- differ. Lune only, no Studio run. Subject: the one of BowStanceCases plus { strafe = StrafeYaw }.
type Case = { name: string, run: (any) -> () }

local kit = (require("./MovementPoseCases") :: any).kit
local model = (require("./RaceGuardCases") :: any).kit
local stance = (require("./LegStanceCases") :: any).kit
local bows = (require("./BowStanceCases") :: any).kit
local BOW_RIGS = require("./BowRigs")

local SCRIPT = "src/client/EldoriaStrafe.client.luau"
local CHEST = {
	"UpperTorso",
	"Head",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
}
local SPEED = 16
local STEP = 360 / 60 -- degrees the hips may turn in one frame at 60 fps

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function near(a: number, b: number, tolerance: number): boolean
	return math.abs(a - b) <= tolerance
end

local function euler(s: any, x: number, y: number, z: number): any
	return s.CFrame.fromEulerAnglesYXZ(math.rad(x), math.rad(y), math.rad(z))
end

-- Yaw of a joint value in degrees, left positive.
local function yawOf(frame: any): number
	local _, ry = frame:ToEulerAnglesYXZ()
	return math.deg(ry)
end

-- A client with the pose scripts, with or without the strafe script; the first character is the own one.
local function newWorld(s: any, characters: { any }, strafing: boolean): any
	local players = {}
	for _, character in ipairs(characters) do
		table.insert(players, kit.newPlayer(character))
	end
	local modules = table.clone(s.race.modules)
	modules.MovementPose, modules.RaceGuard = nil, nil -- already there
	modules.StrafeYaw = s.strafe
	local scripts = { "src/client/EldoriaRaceGuard.client.luau" }
	if strafing then
		table.insert(scripts, SCRIPT)
	end
	local client = kit.newClient(s, players, {
		modules = modules,
		services = { Workspace = { CurrentCamera = { CFrame = { Position = s.Vector3.new(0, 5, 10) } } } },
		scripts = scripts,
	})
	client.players.all = players
	return client
end

-- What an Animator would write in this frame: a run cycle with a leaning, swaying and shifted pelvis.
local function animate(s: any, character: any, t: number)
	local wave = math.sin(t * 9)
	local joints = character.joints
	joints.LowerTorso.Transform = s.CFrame.new(0.05 * wave, -0.12 + 0.05 * wave, -0.06)
		* euler(s, -11, 7 * wave, 5 * wave)
	joints.UpperTorso.Transform = s.CFrame.new(0, 0.02, 0) * euler(s, -4, -9 * wave, 3)
	joints.Head.Transform = euler(s, 6, 0, 0)
	for side, sign in pairs({ Left = 1, Right = -1 } :: { [string]: number }) do
		joints[side .. "UpperArm"].Transform = euler(s, -35 * wave * sign, 0, 0)
		joints[side .. "UpperLeg"].Transform = euler(s, 40 * wave * sign, 0, 0)
		joints[side .. "LowerLeg"].Transform = euler(s, -30, 0, 0)
	end
end

-- Largest difference (studs in the parts' frames, rotation entries included) of everything the chest carries.
local function chestDifference(s: any, body: any, one: any, two: any): number
	local a, b = kit.kinematics(s, body, one), kit.kinematics(s, body, two)
	local most = 0
	for _, key in ipairs(CHEST) do
		local p, q = { a[key]:GetComponents() }, { b[key]:GetComponents() }
		for index, value in ipairs(p) do
			most = math.max(most, math.abs(value - q[index]))
		end
	end
	return most
end

-- The strafe layer of a character, and whether it adds nothing now.
local function idle(client: any, character: any): boolean
	for _, layer in ipairs(client.writers.forCharacter(character).layers) do
		if layer.order == 107 then
			return layer.skip("Root") and layer.skip("Waist")
		end
	end
	error("no strafe layer")
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "strafe hips: " .. name, run = run })
end

case("the yaw points along the travel: right negative, left positive, at most 55, backward 0", function(s)
	local function target(degrees: number, speed: number?): number -- degrees to the right of straight ahead
		local a, v = math.rad(degrees), speed or SPEED
		return s.strafe.target(s.strafe.new(), v * math.sin(a), -v * math.cos(a))
	end
	for _, sample in ipairs({
		{ 0, 0 },
		{ 30, -30 },
		{ 45, -45 },
		{ 90, -55 },
		{ -45, 45 },
		{ -90, 55 },
		{ 135, 0 },
		{ -135, 0 },
		{ 180, 0 },
	}) do
		local got = target(sample[1])
		expect(near(got, sample[2], 1e-3), string.format("travel %d: yaw %.2f", sample[1], got))
	end
	expect(target(90, 1) == 0 and near(target(90, 2), -27.5, 1e-3), "fades in with the speed")
	-- The sign is the one of a yaw on the look direction and of toRootSpace.
	local move = s.pose.toRootSpace({ x = 0, z = SPEED }, { x = 1, z = 0 }) -- looking along +X, +Z is right
	local yaw = s.strafe.target(s.strafe.new(), move.x, move.z)
	expect((euler(s, 0, yaw, 0) * s.Vector3.new(0, 0, -1)).X > 0.5, "hips look to the right")
	for _, bad in ipairs({ 0 / 0, math.huge }) do
		local state = s.strafe.new()
		expect(s.strafe.step(state, bad, 0, 1 / 60, 1) == 0, "bad velocity")
		expect(s.strafe.step(state, SPEED, 0, 0 / 0, 1) == 0, "bad time")
		expect(s.strafe.step(state, SPEED, 0, 1 / 60, 0 / 0) == 0, "bad share")
	end
end)

case("hysteresis: travel that wavers around the sideways/back boundary never flips the hips", function(s)
	local function at(state: any, degrees: number): number
		local a = math.rad(degrees)
		return s.strafe.target(state, SPEED * math.sin(a), -SPEED * math.cos(a))
	end
	for _, side in ipairs({ 1, -1 }) do
		local state = s.strafe.new()
		at(state, side * 90)
		for _, degrees in ipairs({ 95, 109, 101, 109 }) do
			expect(near(at(state, side * degrees), -side * 55, 1e-3), "still sideways at " .. degrees)
		end
		expect(at(state, side * 111) == 0, "backward")
		for _, degrees in ipairs({ 101, 109, 101 }) do
			expect(at(state, side * degrees) == 0, "still backward at " .. degrees)
		end
		expect(near(at(state, side * 99), -side * 55, 1e-3), "sideways again")
	end
end)

case("360 degrees per second whatever the frame rate, bounded in a hitch", function(s)
	for _, fps in ipairs({ 30, 60, 144 }) do
		local state = s.strafe.new()
		for _ = 1, fps / 10 do
			s.strafe.step(state, SPEED, 0, 1 / fps, 1)
		end
		expect(near(state.yaw, -36 * math.floor(fps / 10) / (fps / 10), 1e-6), fps .. " fps: " .. state.yaw)
	end
	expect(near(s.strafe.step(s.strafe.new(), SPEED, 0, 5, 1), -36, 1e-6), "hitch")
	local state = s.strafe.new()
	for _ = 1, 60 do
		s.strafe.step(state, SPEED, 0, 1 / 60, 1)
	end
	expect(state.yaw == -55, "arrives")
	for _ = 1, 60 do
		s.strafe.step(state, 0, 0, 1 / 60, 1)
	end
	expect(state.yaw == 0, "and ends at exactly 0")
end)

case(
	"chest position and rotation stay for a tilted, turned and shifted Root and turned joint frames",
	function(s)
		local c0, c1 =
			s.CFrame.new(0.1, -1, 0.05) * euler(s, 3, 0, 0), s.CFrame.new(0, -0.2, 0.1) * euler(s, 0, 8, 0)
		local waistC0, waistC1 = s.CFrame.new(0, 0.25, -0.1) * euler(s, 0, 0, 6), s.CFrame.new(0, -0.8, 0)
		local link = s.strafe.link(c1, waistC0)
		for _, root in ipairs({
			s.CFrame.identity,
			s.CFrame.new(0.2, -0.3, -0.4) * euler(s, -20, 30, 12),
			euler(s, 25, -40, -15),
		}) do
			for _, yaw in ipairs({ -55, -20, 55 }) do
				local waist = s.CFrame.new(0, 0.05, 0) * euler(s, -15, 40, 5)
				local turned = s.strafe.root(yaw, root)
				expect((turned.Position - root.Position).Magnitude < 1e-6, "the pelvis keeps its place")
				expect(
					near(model.angleBetween(turned.Rotation, root.Rotation), math.abs(yaw), 0.05),
					"yaw size"
				)
				local held = s.strafe.waist(link, root, turned, waist)
				local before = c0 * root * c1:Inverse() * waistC0 * waist * waistC1:Inverse()
				local after = c0 * turned * c1:Inverse() * waistC0 * held * waistC1:Inverse()
				for index, value in ipairs({ before:GetComponents() }) do
					expect(near(value, ({ after:GetComponents() })[index], 1e-5), "chest moved")
				end
			end
		end
	end
)

case("client: own and remote hips turn over a run cycle, everything from the chest up stays", function(s)
	local function pair(strafing: boolean): any
		local own, other = stance.newFighter(s, "Human"), stance.newFighter(s, "Elf")
		return { client = newWorld(s, { own, other }, strafing), own = own, other = other }
	end
	local with, without = pair(true), pair(false)
	for _, world in ipairs({ with, without }) do
		world.own.hold("IronSword")
		world.own.go(SPEED, 0, 0)
		world.other.go(-SPEED, 0, 0)
	end
	local seen = { own = 0, other = 0 }
	for frame = 1, 120 do
		for _, world in ipairs({ with, without }) do
			animate(s, world.own, frame / 60)
			animate(s, world.other, frame / 60)
			world.client.frames(1)
		end
		for name, sign in pairs({ own = -1, other = 1 } :: { [string]: number }) do
			local now, plain = kit.transformsOf(with[name]), kit.transformsOf(without[name])
			local moved = chestDifference(s, with[name].body, now, plain)
			expect(moved < 1e-4, string.format("%s frame %d: chest off by %.5f", name, frame, moved))
			local yaw = yawOf(now.LowerTorso * plain.LowerTorso:Inverse())
			expect(yaw * sign >= -1e-3 and yaw * sign < 55.1, name .. " yaw " .. yaw)
			expect((now.LowerTorso.Position - plain.LowerTorso.Position).Magnitude < 1e-5, "pelvis place")
			for _, leg in ipairs({ "LeftUpperLeg", "RightLowerLeg" }) do
				expect(model.angleBetween(now[leg], plain[leg]) < 0.05, "the cycle is Animate's")
			end
			seen[name] = yaw
		end
	end
	expect(
		near(seen.own, -55, 0.1) and near(seen.other, 55, 0.1),
		"full yaw " .. seen.own .. " " .. seen.other
	)
	expect(#with.client.signal.connections == 2, "one frame connection per character")
end)

case(
	"client: a layer above that lowers the pelvis takes the chest along by the drop, not by the yaw",
	function(s)
		local character = stance.newFighter(s, "Human")
		local client = newWorld(s, { character }, true)
		character.go(SPEED, 0, 0)
		client.frames(30)
		local before = kit.kinematics(s, character.body, kit.transformsOf(character))
		client.writers.forCharacter(character):addLayer({
			order = 110,
			joints = { Root = character.joints.LowerTorso },
			apply = function(_: string, below: any): any
				return s.CFrame.new(0, -0.6, 0) * below
			end,
		})
		client.frames(1)
		local after = kit.kinematics(s, character.body, kit.transformsOf(character))
		for _, key in ipairs(CHEST) do
			local moved = after[key].Position - before[key].Position
			expect((moved - s.Vector3.new(0, -0.6, 0)).Magnitude < 1e-4, key .. " follows the drop")
			expect(model.angleBetween(after[key], before[key]) < 0.05, key .. " is not turned")
		end
		expect(near(yawOf(after.LowerTorso), -55, 0.05), "hips stay turned")
	end
)

case(
	"client: the combat stance and the crouch hand over to the strafe and back without a pop, chest as without it",
	function(s)
		for _, race in ipairs(model.RACES) do
			local worlds = {}
			for index, strafing in ipairs({ true, false }) do
				local character = stance.newFighter(s, race)
				local client = newWorld(s, { character }, strafing)
				character.hold("IronSword")
				client.frames(90)
				worlds[index] = { client = client, character = character }
			end
			local with = worlds[1]
			expect(idle(with.client, with.character), race .. ": no yaw in the stance")
			local before = kit.transformsOf(with.character)
			local function run(label: string, count: number, x: number, z: number, wanted: number)
				for frame = 1, count do
					for _, world in ipairs(worlds) do
						world.character.go(x, 0, z)
						world.client.frames(1)
					end
					local now = kit.transformsOf(with.character)
					local where = string.format("%s %s frame %d: ", race, label, frame)
					local turned = math.abs(yawOf(now.LowerTorso) - yawOf(before.LowerTorso))
					expect(turned <= STEP + 0.05, where .. "hips " .. turned)
					for key in pairs(now) do
						local limit = if string.find(key, "Leg") or string.find(key, "Foot") then 35 else 60
						local jump = model.angleBetween(now[key], before[key])
						expect(jump <= limit, where .. key .. " " .. jump)
					end
					local plain = kit.transformsOf(worlds[2].character)
					local shift = now.LowerTorso.Position - plain.LowerTorso.Position
					expect(shift.Magnitude < 1e-4, where .. "pelvis place")
					local moved = chestDifference(s, with.character.body, now, plain)
					expect(moved < 1e-4, where .. "chest off by " .. moved)
					before = now
				end
				local yaw = yawOf(before.LowerTorso)
				expect(near(yaw, wanted, 0.05), string.format("%s %s ends at %.2f", race, label, yaw))
			end
			run("strafe right", 40, SPEED, 0, -55)
			run("strafe left", 40, -SPEED, 0, 55)
			run("forward left", 40, -SPEED, -SPEED, 45)
			run("back left", 40, -SPEED, SPEED, 0)
			run("back", 40, 0, SPEED, 0)
			run("strafe right again", 40, SPEED, 0, -55)
			run("stop", 60, 0, 0, 0)
			expect(idle(with.client, with.character), race .. ": stance again")
			run("off", 40, SPEED, 0, -55)
			for _, world in ipairs(worlds) do
				world.character.set("EldoriaSneaking", true)
			end
			run("sneak sideways", 60, 8, 0, 0)
			expect(idle(with.client, with.character), race .. ": the crouch has its own strafe")
			for _, world in ipairs(worlds) do
				world.character.set("EldoriaSneaking", false)
			end
			run("up", 60, SPEED, 0, -55)
		end
	end
)

case("client: off in the air, seated, swimming, climbing and in a roll, back afterwards", function(s)
	local own, other = stance.newFighter(s, "Human"), stance.newFighter(s, "Human")
	local client = newWorld(s, { own, other }, true)
	local function turned(character: any): boolean
		return near(yawOf(character.joints.LowerTorso.Transform), -55, 0.05)
	end
	local function reset(label: string)
		for _, character in ipairs({ own, other }) do
			character.go(SPEED, 0, 0)
			character.state, character.humanoid.Sit = "Running", false
			character.humanoid.FloorMaterial = { Name = "Grass" }
		end
		client.frames(40)
		expect(turned(own) and turned(other), label .. ": strafing")
	end
	reset("start")
	own.go(SPEED, 40, 0)
	other.go(SPEED, 40, 0)
	client.frames(1)
	expect(not idle(client, own) and not idle(client, other), "fades, no snap")
	client.frames(12)
	expect(idle(client, own) and idle(client, other), "jump: also seen on other players")
	reset("landed")
	for _, state in ipairs({ "Swimming", "Climbing", "Seated", "Freefall", "Jumping" }) do
		own.state = state
		client.frames(12)
		expect(idle(client, own), state)
		reset(state)
	end
	other.state, other.humanoid.FloorMaterial = "Freefall", { Name = "Air" }
	client.frames(12)
	expect(turned(other), "state and floor of other players are not trusted")
	own.humanoid.FloorMaterial = { Name = "Air" }
	client.frames(12)
	expect(idle(client, own), "no floor")
	reset("floor")
	own.humanoid.Sit = true
	client.frames(12)
	expect(idle(client, own), "seated")
	reset("up")
	kit.dodge(client, own, 1, 0.25)
	client.frames(12)
	expect(idle(client, own), "roll")
	client.frames(6)
	expect(idle(client, own), "until its end")
	client.frames(40)
	expect(turned(own), "after the roll")
end)

case(
	"client: standing and running straight write nothing; no Waist joint, no yaw; joints are found again",
	function(s)
		local character = stance.newFighter(s, "Human")
		local client = newWorld(s, { character }, true)
		for _, z in ipairs({ 0, -SPEED, SPEED }) do
			character.go(0, 0, z)
			client.frames(30)
			for key, joint in pairs(character.joints) do
				expect(joint.Transform == s.CFrame.identity, key .. " untouched at " .. z)
			end
		end
		character.go(SPEED, 0, 0)
		client.frames(30)
		local part = character:FindFirstChild("UpperTorso")
		local waist = character.joints.UpperTorso
		table.clear(part.children)
		waist.Parent = nil
		client.frames(30)
		expect(
			character.joints.LowerTorso.Transform == s.CFrame.identity,
			"the Root goes back with the Waist"
		)
		expect(#character.DescendantAdded.connections == 1, "waits for the body")
		kit.attach(waist, part)
		character.DescendantAdded:fire()
		client.runDelayed()
		client.frames(30)
		expect(near(yawOf(character.joints.LowerTorso.Transform), -55, 0.05), "turned again")
		expect(#character.DescendantAdded.connections == 0, "wait ended")
		character.humanoid.Health = 0
		local fallen = kit.transformsOf(character)
		client.frames(5)
		for key, value in pairs(kit.transformsOf(character)) do
			expect(value == fallen[key], "a dead body keeps its pose: " .. key)
		end
		expect(#client.signal.connections == 0, "death ends the layer")

		local gone = stance.newFighter(s, "Human")
		local second = newWorld(s, { gone }, true)
		gone.go(SPEED, 0, 0)
		second.frames(30)
		local parent = gone.Parent
		gone.Parent = nil
		gone.AncestryChanged:fire()
		expect(#second.signal.connections == 0, "streamed out")
		gone.Parent = parent
		gone.AncestryChanged:fire()
		second.frames(30)
		expect(near(yawOf(gone.joints.LowerTorso.Transform), -55, 0.05), "and in again")
		second.players.PlayerRemoving:fire(second.players.all[1])
		expect(#second.signal.connections == 0, "leaving ends it")
		expect(gone.joints.LowerTorso.Transform == s.CFrame.identity, "restored")
	end
)

case("client: every melee swing keeps its path in the chest while the hips are turned", function(s)
	local swings = 0
	for _, weaponType in ipairs({ "sword", "axe", "spear", "hammer", "dagger", "sword2h", "swordDirectional" }) do
		local steps = s.animations.weapons[weaponType]
		for step = 1, if steps then #steps.steps else 4 do
			swings += 1
			local paths: { { any } } = {}
			local body
			for index, strafing in ipairs({ true, false }) do
				local character = stance.newFighter(s, "Orc")
				body = character.body
				local client = newWorld(s, { character }, strafing)
				character.hold("IronSword")
				character.go(SPEED, 0, 0)
				client.frames(60)
				paths[index] = {}
				stance.play(s, client, character, weaponType, step, function(now)
					table.insert(paths[index], now)
				end)
			end
			local label = weaponType .. "_" .. step
			expect(#paths[1] == #paths[2] and #paths[1] > 20, label .. " frames")
			for frame, now in ipairs(paths[1]) do
				local plain = paths[2][frame]
				local moved = chestDifference(s, body, now, plain)
				expect(moved < 1e-4, string.format("%s frame %d off by %.5f", label, frame, moved))
				expect(
					model.angleBetween(now.LowerTorso, plain.LowerTorso) > 50,
					label .. ": hips stay turned"
				)
			end
		end
	end
	expect(swings == 20, "all steps, got " .. swings)
end)

case("client: the fitted bow draw keeps cheek and arrow while strafing, over a turned pelvis too", function(s)
	for _, rig in ipairs(BOW_RIGS) do
		for _, direction in ipairs({ 1, -1 }) do
			for _, pelvis in ipairs({ 0, 15 }) do
				local race = if rig.orc then "Orc" else "Human"
				local body = bows.measuredBody(s, rig)
				local worlds = {}
				for index, scripts in ipairs({ { SCRIPT }, {} }) do
					local world = bows.newWorld(s, race, body, "Shortbow", nil, scripts)
					bows.armed(s, world, rig)
					world.character.joints.LowerTorso.Transform = euler(s, 0, pelvis, 0)
					world.character.go(direction * SPEED, 0, 0)
					world.client.frames(30)
					world.draw()
					worlds[index] = world
				end
				local label = string.format("%s to %d pelvis %d", rig.name, direction, pelvis)
				for frame = 1, 90 do
					if frame == 66 then
						local miss, angle = bows.shot(s, rig, body, worlds[1].now())
						expect(
							miss <= 0.15 and angle <= 3,
							string.format("%s: miss %.3f, arrow %.1f", label, miss, angle)
						)
						worlds[1].release()
						worlds[2].release()
					end
					worlds[1].client.frames(1)
					worlds[2].client.frames(1)
					local moved = chestDifference(s, body, worlds[1].now(), worlds[2].now())
					expect(moved < 1e-4, string.format("%s frame %d off by %.5f", label, frame, moved))
				end
				local yaw = yawOf(worlds[1].now().LowerTorso)
				expect(near(yaw, pelvis - direction * 55, 0.1), label .. ": hips " .. yaw)
			end
		end
	end
end)

case("source guards: pure rule, one writer, layer order, presentation only", function(s)
	expect(s.strafe.ORDER > s.guard.CHARACTER_ORDER and s.strafe.ORDER < s.pose.LOWER_ORDER, "order")
	local pure = s.read("src/shared/Eldoria/StrafeYaw.luau")
	for _, needle in ipairs({ "require(", "game:", "Instance.new", "workspace", "task." }) do
		expect(not string.find(pure, needle, 1, true), "StrafeYaw must not use " .. needle)
	end
	local client = s.read(SCRIPT)
	for _, needle in ipairs({
		"FireServer",
		"SetAttribute",
		"WalkSpeed",
		".Transform",
		".C0 =",
		"RunService",
		"task.wait",
		"CharacterJointWriter.new(",
		":destroy()",
		"AdjustSpeed",
		"rbxassetid",
	}) do
		expect(not string.find(client, needle, 1, true), "client must not use " .. needle)
	end
end)

return cases
