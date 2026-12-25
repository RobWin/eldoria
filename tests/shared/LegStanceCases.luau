--!strict
-- Combat legs per race (RaceGuard.stances through the foot IK of MovementPose): the pure solve on the block body and the
-- REAL EldoriaMovementPose, EldoriaRaceGuard, MeleeAnimator and CharacterJointWriter together. Lune only, no Studio run.
-- Subject: { race = subject of RaceGuardCases, guard, pose, dash, driver, melee, animations, trail, combo, pathReport,
-- grips, defs, CFrame, Vector3, load, read }.
type Case = { name: string, run: (any) -> () }

local kit = (require("./MovementPoseCases") :: any).kit
local model = (require("./RaceGuardCases") :: any).kit

local RACES: { string } = model.RACES
local SIDES = { "Left", "Right" }
local ITEMS: { [string]: string } = {
	sword = "IronSword",
	axe2h = "AxeDwarfBearded",
	spear2h = "SpearHalberd",
}
-- Race bodies: the block body, the shorter legs measured in Studio, and both at the Orc scales.
local BODIES: { { name: string, calibrated: boolean, scale: { number } } } = {
	{ name = "block", calibrated = false, scale = { 1, 1, 1 } },
	{ name = "calibrated", calibrated = true, scale = { 1, 1, 1 } },
	{ name = "orc", calibrated = false, scale = { 1.25, 1.1, 1.15 } },
	{ name = "orc calibrated", calibrated = true, scale = { 1.25, 1.1, 1.15 } },
}

-- Largest change of a leg joint (degrees) and of the pelvis height (studs) per 1/60 s frame outside a roll. The crouch
-- itself starts with 15 degrees; measured maxima: 32 (Elf into the crouch, nearly straight knee) and 0.18 (walking off).
local POP = { turn = 35, height = 0.2 }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function bodyOf(s: any, entry: any): any
	return if entry.calibrated
		then kit.calibratedBody(s, entry.scale)
		else kit.measured(s.CFrame, entry.scale)
end

local function eachBody(s: any, run: (string, any, any, any) -> ())
	for _, race in ipairs(RACES) do
		for _, entry in ipairs(BODIES) do
			if race == "Orc" or entry.scale[1] == 1 then
				local body = bodyOf(s, entry)
				run(race, entry, body, s.pose.rig(body))
			end
		end
	end
end

-- Lowest corner of each foot above the standing sole.
local function footHeights(s: any, body: any, rig: any, transforms: any): (number, number, any)
	local frames = kit.kinematics(s, body, transforms)
	local left = kit.cornersLow(s, frames.LeftFoot, body.LeftFoot) - rig.soleY
	local right = kit.cornersLow(s, frames.RightFoot, body.RightFoot) - rig.soleY
	return left, right, frames
end

local function over(s: any, solved: any, below: any): any
	local out = {}
	for _, part in ipairs(s.pose.PARTS) do
		out[part.key] = s.pose.applyCrouch(solved, part.key, below[part.key] or s.CFrame.identity)
	end
	return out
end

local function kneeDegrees(transform: any): number
	local rx = transform:ToEulerAnglesYXZ()
	return math.deg(rx)
end

local function legJump(a: any, b: any): (number, number)
	local turn = 0
	for _, side in ipairs(SIDES) do
		for _, limb in ipairs({ "UpperLeg", "LowerLeg", "Foot" }) do
			turn = math.max(turn, model.angleBetween(a[side .. limb], b[side .. limb]))
		end
	end
	return turn, math.abs(a.LowerTorso.Y - b.LowerTorso.Y)
end

-- ===== the real scripts =====

local function newFighter(s: any, race: string, body: any): any
	local character = kit.newCharacter(s, body)
	character.attributes.RaceId = race
	character.root.Position = s.Vector3.new(0, 3, 0)
	character.humanoid.Sit = false
	character.humanoid.FloorMaterial = { Name = "Grass" }
	character.state = "Running"
	function character.humanoid.GetState(): any
		return { Name = character.state }
	end
	function character.hold(itemId: string?)
		local old = character:FindFirstChildOfClass("Tool")
		if old then
			table.remove(character.children, table.find(character.children, old))
			old.Parent = nil
			character.ChildRemoved:fire(old)
		end
		if itemId then
			local tool = kit.newInstance("Tool", itemId)
			function tool.GetAttribute(_: any, name: string): any
				return if name == "_ItemId" then itemId else nil
			end
			kit.attach(tool, character)
			character.ChildAdded:fire(tool)
		end
	end
	function character.go(x: number, y: number, z: number)
		character.root.AssemblyLinearVelocity = { X = x, Y = y, Z = z }
	end
	return character
end

local function newWorld(s: any, characters: { any }): any
	local players = {}
	for _, character in ipairs(characters) do
		table.insert(players, kit.newPlayer(character))
	end
	local modules = table.clone(s.race.modules)
	modules.MovementPose, modules.RaceGuard = nil, nil -- already there
	return kit.newClient(s, players, {
		modules = modules,
		services = { Workspace = { CurrentCamera = { CFrame = { Position = s.Vector3.new(0, 5, 10) } } } },
		scripts = { "src/client/EldoriaRaceGuard.client.luau" },
	})
end

-- One swing of a fighter, standing unless `moving`; frame(transforms, seconds) after every frame until 0.3 s after its end.
local function play(
	s: any,
	client: any,
	character: any,
	weaponType: string,
	step: number,
	frame: (any, number) -> (),
	moving: boolean?
)
	local modules: any = s.race.modules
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
			return moving == true
		end,
	})
	local writer = client.writers.forCharacter(character)
	expect(animator:playRemote(kit.newInstance("Tool", "Weapon"), weaponType, step, writer), "swing started")
	local started = client.time
	while client.time - started < s.driver.stepDuration(weaponType, step) + 0.3 do
		client.frames(1)
		frame(kit.transformsOf(character), client.time - started)
	end
	animator:destroy()
end

-- A fighter in full guard and stance. The guard layer is a stand-in with the real data where no item of the type exists.
local function fighter(s: any, race: string, weaponType: string, body: any): (any, any)
	local character = newFighter(s, race, body)
	local client = newWorld(s, { character })
	local item = ITEMS[weaponType]
	if item then
		character.hold(item)
	else
		local guard = model.guardFrames(s.race, race, weaponType)
		local joints, parts = {}, {}
		for key in pairs(guard) do
			joints[key], parts[key] = character.joints[key], true
		end
		client.writers.forCharacter(character):addLayer({
			order = s.guard.ORDER,
			joints = joints,
			guard = function(): any
				return parts
			end,
			stance = function(): any
				return s.guard.legs(race, weaponType)
			end,
			apply = function(key: string): any
				return guard[key]
			end,
		})
	end
	client.frames(90)
	return client, character
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "leg stance: " .. name, run = run })
end

case(
	"data: four races, unknown = Human, no guard = no legs, the foot under the forward shoulder leads",
	function(s)
		for _, race in ipairs(RACES) do
			local stance = s.guard.stances[race]
			expect(stance.drop > 0.05 and stance.drop < 0.6, race .. " drop")
			for _, foot in ipairs({ stance.lead, stance.rear }) do
				expect(math.abs(foot.x) <= 0.6 and math.abs(foot.z) <= 0.7, race .. " offsets")
				expect(
					foot.turn >= 0 and foot.turn <= 70 and foot.heel >= 0 and foot.heel <= 35,
					race .. " angles"
				)
			end
			for _, weaponType in ipairs(model.TYPES) do
				local legs = s.guard.legs(race, weaponType)
				local rightAhead = legs.feet[2].z < legs.feet[1].z
				local ry = s.guard.get(race, weaponType).UpperTorso.ry or 0
				expect(rightAhead == (ry > 0), race .. " " .. weaponType .. " leading foot")
			end
		end
		expect(s.guard.legs("Goblin", "sword").drop == s.guard.stances.Human.drop, "fallback")
		expect(s.guard.legs(nil, "sword") and not s.guard.legs("Orc", "staff"), "no race, no guard")
	end
)

case(
	"both feet stand on the ground at their targets, knees bend forward, for every race and body",
	function(s)
		eachBody(s, function(race, entry, body, rig)
			for _, weaponType in ipairs({ "sword", "axe2h" }) do
				local stance = s.guard.legs(race, weaponType)
				local label = race .. " " .. entry.name .. " " .. weaponType
				for step = 0, 20 do -- crouch weight over the full stance: the feet never leave the ground
					local solved = s.pose.solveCrouch(rig, step / 20, nil, stance, 1)
					expect(math.abs(solved.weight - 1) < 1e-9, "full weight")
					local pose = over(s, solved, {})
					local left, right = footHeights(s, body, rig, pose)
					expect(
						math.abs(left) < 2e-3 and math.abs(right) < 2e-3,
						string.format("%s crouch %.2f: feet %.3f %.3f", label, step / 20, left, right)
					)
					for _, side in ipairs(SIDES) do
						local knee = kneeDegrees(pose[side .. "LowerLeg"])
						expect(knee < -3 and knee > -140, label .. " knee " .. knee)
					end
				end
				local pose = over(s, s.pose.solveCrouch(rig, 0, nil, stance, 1), {})
				local frames = kit.kinematics(s, body, pose)
				local rest = kit.kinematics(s, body, {})
				for index, side in ipairs(SIDES) do
					local foot = stance.feet[index]
					-- The toe edge is where the solver puts it, the heel turns around it.
					local function toe(all: any): any
						local size = body[side .. "Foot"]
						return all[side .. "Foot"] * s.CFrame.new(0, -size.height / 2, -size.depth / 2)
					end
					local ankle = rest[side .. "Foot"] * body[side .. "Foot"].c1
					local turned =
						s.CFrame.fromEulerAnglesYXZ(0, (if side == "Left" then 1 else -1) * foot.turn, 0)
					local ahead =
						turned:VectorToWorldSpace(s.Vector3.new(0, 0, -body[side .. "Foot"].depth / 2))
					local sign = if side == "Left" then -1 else 1
					local x = ankle.X + sign * foot.x * rig.unit + ahead.X
					local z = ankle.Z + foot.z * rig.unit + ahead.Z
					local at = toe(frames)
					expect(
						math.abs(at.X - x) < 0.01 and math.abs(at.Z - z) < 0.01,
						string.format("%s %s toe off by %.3f %.3f", label, side, at.X - x, at.Z - z)
					)
				end
				expect(pose.UpperTorso == s.CFrame.identity, "the stance leaves the torso alone")
			end
		end)
	end
)

case("partly faded in over the bent idle legs a foot is at most 0.1 studs off the ground", function(s)
	eachBody(s, function(race, entry, body, rig)
		local below: { [string]: any } = { LowerTorso = s.CFrame.new(0, -0.09 * rig.unit, 0) }
		for _, side in ipairs(SIDES) do
			for limb, degrees in pairs({ UpperLeg = 18, LowerLeg = -33, Foot = 15 }) do
				below[side .. limb] = s.CFrame.fromEulerAnglesYXZ(math.rad(degrees), 0, 0)
			end
		end
		for step = 0, 10 do
			local solved = s.pose.solveCrouch(rig, 0, nil, s.guard.legs(race, "sword"), step / 10)
			local left, right = footHeights(s, body, rig, over(s, solved, below))
			expect(
				math.min(left, right) > -0.1 and math.min(left, right) < 0.06 and math.max(left, right) < 0.16,
				string.format("%s %s w=%.1f: %.3f %.3f", race, entry.name, step / 10, left, right)
			)
		end
	end)
end)

case(
	"the four stances differ clearly: Human stride, Elf narrow, Dwarf widest and square, Orc long and low",
	function(s)
		local body = kit.measured(s.CFrame, 1)
		local rig = s.pose.rig(body)
		local seen: { [string]: any } = {}
		for _, race in ipairs(RACES) do
			local solved = s.pose.solveCrouch(rig, 0, nil, s.guard.legs(race, "axe2h"), 1)
			local frames = kit.kinematics(s, body, over(s, solved, {}))
			seen[race] = {
				width = frames.RightFoot.X - frames.LeftFoot.X,
				length = frames.RightFoot.Z - frames.LeftFoot.Z,
				drop = solved.drop,
			}
		end
		local h, e, d, o = seen.Human, seen.Elf, seen.Dwarf, seen.Orc
		expect(h.length > 0.6 and h.width > 1 and h.width < 1.4, "Human: one foot ahead")
		expect(e.width < 0.75 and e.length > 0.6 and e.drop < 0.2, "Elf: narrow, tall")
		expect(d.width > 1.7 and math.abs(d.length) < 0.4 and d.drop > 0.35, "Dwarf: wide, square, low")
		expect(o.width > 1.45 and o.length > 0.8 and o.drop > 0.35, "Orc: wide, long, low")
		for i = 1, 4 do
			for j = i + 1, 4 do
				local a, b = seen[RACES[i]], seen[RACES[j]]
				local score = math.abs(a.width - b.width) / 0.25
					+ math.abs(a.length - b.length) / 0.35
					+ math.abs(a.drop - b.drop) / 0.15
				expect(score > 2, string.format("%s and %s: %.2f", RACES[i], RACES[j], score))
			end
		end
	end
)

case(
	"continuous in every weight, during the raise of an axe swing and while the leading foot changes",
	function(s)
		eachBody(s, function(race, entry, body, rig)
			local label = race .. " " .. entry.name
			local previous: any = nil
			local function check(solved: any, turn: number, height: number, name: string)
				local pose = over(s, solved, {})
				if previous then
					local turned, moved = legJump(previous, pose)
					expect(
						turned < turn and moved < height,
						string.format("%s %s: %.1f deg, %.3f studs", label, name, turned, moved)
					)
				end
				previous = pose
			end
			local stance = s.guard.legs(race, "sword")
			for step = 0, 100 do
				check(s.pose.solveCrouch(rig, 0, nil, stance, step / 100), 3, 0.03, "stance weight")
			end
			for step = 0, 100 do
				check(s.pose.solveCrouch(rig, step / 100, nil, stance, 1), 3, 0.03, "crouch weight")
			end
			previous = nil
			local gait = s.pose.newGait()
			for frame = 0, 90 do
				local swing = if frame > 0 and frame < 30 then { weaponType = "axe", moving = false } else nil
				s.pose.stepRaise(gait, swing, 1 / 60)
				local solved = s.pose.solveCrouch(rig, 0, gait, stance, 1)
				check(solved, POP.turn, POP.height, "raise")
				local left, right = footHeights(s, body, rig, previous)
				expect(
					math.abs(left) < 2e-3 and math.abs(right) < 2e-3,
					label .. ": feet planted during the raise"
				)
				if frame >= 6 and frame < 30 then
					expect(solved.drop < 0.185, label .. ": pelvis up, drop " .. solved.drop)
				end
			end
			previous = nil
			local shown: any = stance
			for _ = 1, 60 do
				shown = s.pose.approachStance(shown, s.guard.legs(race, "sword2h"), 1 / 60, 0.07)
				check(s.pose.solveCrouch(rig, 0, nil, shown, 1), 25, 0.05, "leading foot")
			end
		end)
		local target = s.guard.legs("Elf", "sword")
		expect(s.pose.approachStance(nil, target, 0, 0.07) == target, "nothing shown yet: no blend")
	end
)

case(
	"client: own and remote fighters stand in their stance, walking and jumping give the legs back",
	function(s)
		local own, other = newFighter(s, "Dwarf"), newFighter(s, "Orc")
		local client = newWorld(s, { own, other })
		local rig = s.pose.rig(own.body)
		own.hold("IronSword")
		other.hold("IronSword")
		client.frames(90)
		local function inStance(character: any, race: string, label: string)
			local expected = over(s, s.pose.solveCrouch(rig, 0, nil, s.guard.legs(race, "sword"), 1), {})
			local turn, height = legJump(expected, kit.transformsOf(character))
			expect(turn < 0.2 and height < 2e-3, string.format("%s: %.2f deg %.3f", label, turn, height))
		end
		local function atRest(character: any, label: string)
			for _, part in ipairs(s.pose.PARTS) do
				if part.lower then
					expect(
						character.joints[part.key].Transform == s.CFrame.identity,
						label .. ": " .. part.key
					)
				end
			end
		end
		inStance(own, "Dwarf", "own")
		inStance(other, "Orc", "remote")
		expect(#client.signal.connections == 2, "one frame connection per character")
		-- Eases out and in, never jumps.
		local function smooth(count: number, label: string)
			local before = { kit.transformsOf(own), kit.transformsOf(other) }
			for _ = 1, count do
				client.frames(1)
				for index, character in ipairs({ own, other }) do
					local now = kit.transformsOf(character)
					local turn, height = legJump(before[index], now)
					expect(
						turn < POP.turn and height < POP.height,
						string.format("%s: %.1f deg %.3f", label, turn, height)
					)
					before[index] = now
				end
			end
		end
		own.go(0, 0, -16)
		other.go(5, 0, 0)
		smooth(60, "walking off")
		atRest(own, "running")
		atRest(other, "strafing")
		own.go(0, 0, 0)
		other.go(0, 0, 0)
		smooth(60, "stopping")
		inStance(own, "Dwarf", "stopped")
		-- A standing jump of a remote player: only the vertical speed tells, also at its top.
		other.go(0, 40, 0)
		smooth(10, "take-off")
		local function bent(): number
			return model.angleBetween(other.joints.RightUpperLeg.Transform, s.CFrame.identity)
		end
		local rising = bent()
		other.go(0, 0, 0)
		client.frames(3)
		expect(rising > 0 and bent() < rising, "still fading at the top of the jump")
		other.go(0, -40, 0)
		smooth(40, "falling")
		atRest(other, "falling")
		other.go(0, 0, 0)
		smooth(60, "landed")
		inStance(other, "Orc", "landed")
		-- Own states; a remote Freefall state or missing FloorMaterial is not trusted.
		other.state, other.humanoid.FloorMaterial = "Freefall", { Name = "Air" }
		client.frames(60)
		inStance(other, "Orc", "remote state ignored")
		for _, state in ipairs({ "Swimming", "Climbing", "Seated", "Jumping", "Freefall" }) do
			own.state = state
			client.frames(60)
			atRest(own, state)
		end
		own.state, own.humanoid.FloorMaterial = "Running", { Name = "Air" }
		client.frames(60)
		atRest(own, "no floor")
		own.humanoid.FloorMaterial, own.humanoid.Sit = { Name = "Grass" }, true
		client.frames(60)
		atRest(own, "seated")
		own.humanoid.Sit = false
		client.frames(60)
		inStance(own, "Dwarf", "back")
		-- A quick change of the weapon hand keeps the layers; put away: everything goes.
		other.hold(nil)
		client.frames(24) -- the legs are down, the guard still fades
		other.hold("AxeDwarfBearded")
		smooth(60, "drawn again")
		expect(other.joints.LeftFoot.Transform ~= s.CFrame.identity, "stance after a quick redraw")
		own.hold(nil)
		other.hold(nil)
		smooth(90, "put away")
		atRest(own, "no weapon")
		expect(#client.signal.connections == 0, "no layer left")
	end
)

case("client: stance, crouch, roll and stance again without a pop; feet stay down", function(s)
	for _, race in ipairs(RACES) do
		local character = newFighter(s, race)
		local client = newWorld(s, { character })
		local rig = s.pose.rig(character.body)
		character.hold("IronSword")
		client.frames(90)
		local before = kit.transformsOf(character)
		local function run(count: number, label: string, grounded: boolean)
			for frame = 1, count do
				client.frames(1)
				local now = kit.transformsOf(character)
				local turn, height = legJump(before, now)
				local allowed = if grounded then { POP.turn, POP.height } else { 75, 0.9 } -- the tuck itself is this fast
				expect(
					turn < allowed[1] and height < allowed[2],
					string.format("%s %s frame %d: %.1f deg %.3f", race, label, frame, turn, height)
				)
				if grounded then
					local left, right = footHeights(s, character.body, rig, now)
					expect(
						math.abs(left) < 3e-3 and math.abs(right) < 3e-3,
						string.format("%s %s frame %d: feet %.3f %.3f", race, label, frame, left, right)
					)
				end
				before = now
			end
		end
		character.set("EldoriaSneaking", true)
		run(60, "sneaking", true)
		expect(character.joints.LowerTorso.Transform.Y < -0.7, race .. " crouched")
		character.set("EldoriaSneaking", false)
		run(60, "standing up", true)
		-- The first roll frame continues the stance (roll takes the solved legs like the crouch).
		kit.dodge(client, character, 1, 0.25)
		run(1, "roll start", false)
		local low = math.huge
		for _ = 1, 26 do
			run(1, "roll", false)
			local frames = kit.kinematics(s, character.body, before)
			for _, key in ipairs({ "Head", "UpperTorso", "LowerTorso", "LeftFoot", "RightFoot" }) do
				low = math.min(low, kit.cornersLow(s, frames[key], character.body[key]) - rig.soleY)
			end
		end
		expect(low > -0.1, race .. " sinks during the roll: " .. low)
		run(60, "after the roll", false)
		local left, right = footHeights(s, character.body, rig, before)
		expect(math.abs(left) < 2e-3 and math.abs(right) < 2e-3, race .. " back on the ground")
		expect(character.joints.LowerTorso.Transform.Y < -0.1, race .. " back in the stance")
	end
end)

-- Weapon to ground and to torso, thighs and shins. Guards keep the bounds of the guard model (0.3 and 0 above its error of
-- 0.42). Swings: the body limit of the hand-over in RaceGuardCases; the longest axe skims the ground (measured 0.12, without
-- the stance 0.06). Legs per 1/60 s frame: the raise of an axe swing straightens the low stances (measured 29 deg, 0.15).
local GUARD = { ground = 0.72, body = 0.42 }
local SWING = { ground = 0.1, body = 0.2 }
case(
	"client: guards and all swings with stance legs clear ground, thighs and shins; the legs do not pop",
	function(s)
		local failures: { string }, swings = {}, 0
		eachBody(s, function(race, entry, body, rig)
			if not entry.calibrated then
				return -- the weapon model has the ground of the calibrated body
			end
			local scale = if entry.scale[1] == 1 then model.DEFAULT_SCALE else model.ORC_SCALE
			for _, weaponType in ipairs(model.TYPES) do
				local client, character = fighter(s, race, weaponType, body)
				local function measure(transforms: any): (number, number)
					local frames = kit.kinematics(s, body, transforms)
					local shins = {}
					for _, side in ipairs(SIDES) do
						local size = body[side .. "LowerLeg"]
						table.insert(shins, {
							frames[side .. "LowerLeg"],
							{ size.width / 2, size.height / 2, size.depth / 2 },
						})
					end
					local f = model.bodyFrames(s.race, transforms, weaponType, scale, shins)
					local ground, trunk = model.clearance(s.race, f, weaponType, scale)
					return ground, trunk
				end
				local label = string.format("%s %s %s", race, entry.name, weaponType)
				local stance = kit.transformsOf(character)
				local left, right = footHeights(s, body, rig, stance)
				expect(math.abs(left) < 2e-3 and math.abs(right) < 2e-3, label .. " feet in the guard")
				local ground, trunk = measure(stance)
				if not (ground >= GUARD.ground and trunk >= GUARD.body) then
					table.insert(failures, string.format("%s guard %.3f %.3f", label, ground, trunk))
				end
				for step in ipairs(s.animations.weapons[weaponType].steps) do
					swings += 1
					local lowest, nearest, turned, moved = math.huge, math.huge, 0, 0
					local before = stance
					play(s, client, character, weaponType, step, function(now)
						local g, b = measure(now)
						lowest, nearest = math.min(lowest, g), math.min(nearest, b)
						local turn, height = legJump(before, now)
						turned, moved = math.max(turned, turn), math.max(moved, height)
						-- Without the melee root twist and lunge both feet stay planted: their joints keep the solved pose.
						local flat = table.clone(now)
						flat.LowerTorso = s.CFrame.new(0, now.LowerTorso.Y, 0)
						local a, c = footHeights(s, body, rig, flat)
						expect(
							math.abs(a) < 3e-3 and math.abs(c) < 3e-3,
							string.format("%s_%d feet %.3f %.3f", label, step, a, c)
						)
						before = now
					end)
					if
						not (
							lowest >= SWING.ground
							and nearest >= SWING.body
							and turned <= POP.turn
							and moved <= POP.height
						)
					then
						table.insert(
							failures,
							string.format(
								"%s_%d %.3f %.3f %.1f %.3f",
								label,
								step,
								lowest,
								nearest,
								turned,
								moved
							)
						)
					end
					client.frames(60)
					local turn, height = legJump(stance, kit.transformsOf(character))
					expect(turn < 0.2 and height < 2e-3, label .. " back in the stance")
				end
			end
		end)
		expect(#failures == 0, table.concat(failures, "; "))
		expect(swings == 115, "23 steps for 5 race bodies, got " .. swings)
	end
)

case("source guards: one leg solver, the guard script never writes legs", function(s)
	local movement = s.read("src/client/EldoriaMovementPose.client.luau")
	expect(string.find(movement, "writer:stance()", 1, true), "takes the stance from the guard layer")
	expect(string.find(movement, "MovementPose.LOWER_ORDER", 1, true), "legs over the melee swing")
	local guardSource = s.read("src/client/EldoriaRaceGuard.client.luau")
	for _, needle in ipairs({ "solveCrouch", "UpperLeg", "LowerTorso" }) do
		expect(not string.find(guardSource, needle, 1, true), "guard client must not use " .. needle)
	end
end)

-- The race bodies and the client world for ShieldPoseCases; the runner only iterates the list part.
local exported: any = cases
exported.kit = { BODIES = BODIES, bodyOf = bodyOf, newFighter = newFighter, newWorld = newWorld, play = play }

return exported
