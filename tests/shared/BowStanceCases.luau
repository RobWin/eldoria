--!strict
-- Ready stances with bow and crossbow (RaceGuard.bows) and their hand-over to the draw: geometry on the race bodies and the
-- REAL EldoriaBow, EldoriaRaceGuard, EldoriaMovementPose, MeleeAnimator and CharacterJointWriter together. Lune only, no
-- Studio run. Subject: the one of LegStanceCases plus { ranged = RangedPoseData, parts = RangedWeaponParts, roblox,
-- bowModules }.
type Case = { name: string, run: (any) -> () }

local InputFakes = require("./InputFakes") :: any

local kit = (require("./MovementPoseCases") :: any).kit
local model = (require("./RaceGuardCases") :: any).kit
local stance = (require("./LegStanceCases") :: any).kit
local shield = (require("./ShieldPoseCases") :: any).kit
local BOW_RIGS = require("./BowRigs")

local ITEMS: { [string]: string } = { bow = "Shortbow", crossbow = "HuntingCrossbow" }
local KINDS = { "bow", "crossbow" }
local ARM = { "LeftUpperArm", "LeftLowerArm", "LeftHand" }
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
local LEGS = { "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg" }
local POP = 60 -- degrees per joint and 1/60 s frame, as for swings
local ORC_HEAD = 0.92 -- HeadScale of the Orc in EldoriaRaceSystem
local CORE = 0.8 -- the limbs are rounded; the block corners of an arm may sink in a little

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

-- ===== the real scripts with the bow client =====

local function instanceOf(className: string): any
	local inst = kit.newInstance(className, className)
	inst.ChildAdded = kit.newSignal()
	return inst
end

-- One own fighter with the item in hand, 1.5 s later. world: press, release, cancel and the frames. more: client scripts
-- loaded after the others (StrafeYawCases).
local function newWorld(
	s: any,
	race: string,
	body: any?,
	itemId: string?,
	shieldId: string?,
	more: { string }?
): any
	local character = stance.newFighter(s, race, body)
	character.humanoid.Died = kit.newSignal()
	for key, pose in pairs(s.melee.NEUTRAL) do -- the Animator holds a Tool in front
		if string.find(key, "^Right") then
			character.joints[key].Transform = s.pose.limb(pose)
		end
	end
	if shieldId then
		shield.wear(character, shieldId)
	end
	local remotes: any = instanceOf("Folder")
	remotes.Name = "SurvivorCoreRemotes"
	local sent = {}
	for _, name in ipairs({ "BowDraw", "BowRelease", "BowState", "BowShot" }) do
		local remote = kit.newInstance("RemoteEvent", name)
		remote.OnClientEvent = kit.newSignal()
		function remote.FireServer()
			table.insert(sent, name)
		end
		kit.attach(remote, remotes)
	end
	local Enum = s.roblox.Enum
	local input: any = {
		MouseEnabled = true,
		IsKeyDown = function(): boolean
			return false
		end,
		GetFocusedTextBox = function() end,
	}
	for _, name in ipairs({ "InputBegan", "InputEnded", "WindowFocusReleased", "TextBoxFocused" }) do
		input[name] = kit.newSignal()
	end
	local modules = table.clone(s.race.modules)
	modules.MovementPose, modules.RaceGuard = nil, nil -- already there
	for name, module in pairs(s.bowModules) do
		modules[name] = module
	end
	local player = kit.newPlayer(character)
	local gui = kit.newInstance("PlayerGui", "PlayerGui")
	function player.WaitForChild(): any
		return gui
	end
	local time: any = nil
	local eye = s.Vector3.new(0, 5, 10)
	local camera: any = {
		CFrame = { Position = eye, LookVector = s.Vector3.new(0, 0, -1) },
		ViewportSize = { X = 800, Y = 600 },
	}
	function camera.ViewportPointToRay(): any
		return { Origin = eye, Direction = camera.CFrame.LookVector }
	end
	local scripts = { "src/client/EldoriaRaceGuard.client.luau", "src/client/EldoriaBow.client.luau" }
	for _, path in ipairs(more or {}) do
		table.insert(scripts, path)
	end
	local client = kit.newClient(s, { player }, {
		modules = modules,
		storage = { remotes },
		client = {
			EldoriaInput = InputFakes.stub(),
			SoundHub = { play = function() end },
			BowAmmo = {
				count = function(): any
					return nil
				end,
				known = function(): boolean
					return false
				end,
				revision = function(): number
					return 0
				end,
			},
			BowArrowView = {
				start = function(): any
					return { show = function() end, predict = function() end, clear = function() end }
				end,
			},
			ShotLead = {
				drop = function() end,
				released = function() end,
				accepted = function() end,
			},
			BowStringView = {
				start = function(): any
					return {
						show = function() end,
						hide = function() end,
						nocked = function(): any
							return s.CFrame.new()
						end,
					}
				end,
			},
		},
		services = {
			RunService = { Heartbeat = kit.newSignal() },
			UserInputService = input,
			CollectionService = {
				GetTagged = function(): any
					return {}
				end,
			},
			Workspace = {
				CurrentCamera = camera,
				Raycast = function() end,
				GetServerTimeNow = function(): number
					return time()
				end,
			},
		},
		globals = {
			Enum = Enum,
			Vector3 = s.roblox.Vector3,
			Vector2 = s.roblox.Vector2,
			UDim2 = s.roblox.UDim2,
			Color3 = s.roblox.Color3,
			RaycastParams = {
				new = function(): any
					return {}
				end,
			},
			Instance = { new = instanceOf },
		},
		scripts = scripts,
	})
	time = function(): number
		return client.time
	end
	local world: any = { client = client, character = character, sent = sent }
	-- Pitch of the camera in degrees, up is positive.
	function world.look(degrees: number)
		local a = math.rad(degrees)
		camera.CFrame = { Position = eye, LookVector = s.Vector3.new(0, math.sin(a), -math.cos(a)) }
	end
	local button = { UserInputType = Enum.UserInputType.MouseButton1 }
	function world.state(state: string)
		remotes:FindFirstChild("BowState").OnClientEvent:fire({ state = state })
	end
	function world.draw()
		input.InputBegan:fire(button, false)
		world.state("drawing")
	end
	function world.release()
		input.InputEnded:fire(button)
		world.state("fired")
	end
	function world.cancel()
		input.WindowFocusReleased:fire()
		world.state("cancelled")
	end
	function world.now(): any
		return kit.transformsOf(character)
	end
	-- Plays frames; no joint may turn more than POP in one of them. Returns the largest turn.
	function world.smooth(label: string, count: number, each: ((any) -> ())?): number
		local largest = 0
		local before = world.now()
		for frame = 1, count do
			client.frames(1)
			local now = world.now()
			for _, key in ipairs(PARTS) do
				local turned = model.angleBetween(before[key], now[key])
				largest = math.max(largest, turned)
				if turned > POP then
					error(string.format("%s: %s turned %.1f deg in frame %d", label, key, turned, frame), 2)
				end
			end
			if each then
				each(now)
			end
			before = now
		end
		return largest
	end
	character.hold(itemId)
	client.frames(90)
	return world
end

-- Largest angle of the joints in `keys` from the poses (degrees).
local function off(s: any, now: any, poses: any, keys: { string }?): number
	local largest = 0
	for _, key in ipairs(keys or PARTS) do
		largest = math.max(largest, model.angleBetween(now[key], s.pose.limb(poses[key])))
	end
	return largest
end

local function fullDraw(s: any, kind: string, race: string): any
	local keys = s.ranged.get(s.ranged.forRace(kind, race)).draw.keyframes
	return keys[#keys].poses
end

-- ===== geometry =====

-- Smallest distances of the weapon and of the arms (forearms and hands) to torso, head and legs, and of the weapon to
-- the floor. hold: left fist to the fore-end of the crossbow.
local function measure(s: any, body: any, transforms: any, kind: string): any
	local frames = kit.kinematics(s, body, transforms)
	local function box(key: string, core: number): any
		local e = body[key]
		return shield.boxOf(frames[key], e.width * core, e.height, e.depth * core)
	end
	local solid = { box("Head", 1), box("UpperTorso", 1), box("LowerTorso", 1) }
	for _, key in ipairs(LEGS) do
		table.insert(solid, box(key, 1))
	end
	local grip = s.grips.get(kind)
	local function fist(side: string): any
		return frames[side .. "Hand"] * s.CFrame.new(0, -0.15 * body[side .. "Hand"].height / 0.3, 0)
	end
	local handle = fist("Right")
		* s.CFrame.fromEulerAnglesYXZ(math.rad(-90 - grip.gripPitchDeg), 0, 0)
		* s.CFrame.new(0, 0, -grip.gripPosZ)
	local out = { weapon = math.huge, arms = math.huge, floor = math.huge, hold = 0 }
	local ground = s.pose.rig(body).soleY
	for _, part in ipairs(s.parts.byType[kind]) do
		local p, r, size = part.position, part.rotation, part.size
		local frame = handle
			* s.CFrame.new(p.x, p.y, p.z)
			* s.CFrame.fromEulerAnglesYXZ(math.rad(r.x), math.rad(r.y), math.rad(r.z))
		local piece = shield.boxOf(frame, size.x, size.y, size.z)
		for _, point in ipairs(piece.points) do
			out.floor = math.min(out.floor, point[2] - ground)
		end
		for _, other in ipairs(solid) do
			out.weapon = math.min(out.weapon, shield.boxToBox(piece, other))
		end
	end
	for _, key in ipairs({ "RightLowerArm", "RightHand", "LeftLowerArm", "LeftHand" }) do
		local limb = box(key, CORE)
		for _, other in ipairs(solid) do
			out.arms = math.min(out.arms, shield.boxToBox(limb, other))
		end
	end
	out.hold = (fist("Left").Position - handle * s.CFrame.new(0, 0, -0.45).Position).Magnitude
	out.fist = fist("Right").Position
	out.aim = handle:VectorToWorldSpace(s.Vector3.new(0, 0, -1))
	return out
end

local function eachBody(s: any, run: (string, string, any) -> ())
	for _, race in ipairs(model.RACES) do
		for _, entry in ipairs(stance.BODIES) do
			if race == "Orc" or entry.scale[1] == 1 then
				local body = stance.bodyOf(s, entry)
				if entry.scale[1] ~= 1 then -- the Orc head has its own scale; the body scales would make it too large
					local head = body.Head
					head.c1 = s.CFrame.new(0, -0.6 * ORC_HEAD, 0)
					head.width, head.height, head.depth = 1.2 * ORC_HEAD, 1.2 * ORC_HEAD, 1.2 * ORC_HEAD
				end
				run(race, race .. " " .. entry.name, body)
			end
		end
	end
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "bow stance: " .. name, run = run })
end

case("data: four races, both weapons, in bounds; no melee guard, no shield arm, unknown = Human", function(s)
	local guard = s.guard
	local ok, reason = guard.validate(model.RACES, KINDS, guard.bows)
	expect(ok, tostring(reason))
	for _, race in ipairs(model.RACES) do
		for _, kind in ipairs(KINDS) do
			expect(guard.bow(race, kind) == guard.bows[race][kind], race .. " " .. kind)
			expect(guard.get(race, kind) == nil, "no guard for swings")
			expect(guard.shield(race, kind) == nil, "both hands work: no shield arm")
		end
		expect(guard.bow(race, "sword") == nil and guard.bow(race, "staff") == nil, "nothing else")
	end
	expect(guard.bow("Troll", "bow") == guard.bows.Human.bow, "unknown race")
	expect(guard.bow(nil, "bow") == guard.bows.Human.bow, "no race")
	expect(guard.bow("Elf", nil) == nil and guard.bow("Elf", 3) == nil, "bad type")
	expect(guard.BOWS.bow == 1 and guard.BOWS.crossbow == 0, "only the crossbow keeps the left hand")
	-- The shield stays nil by its own rule, not only because get() knows no bow.
	expect(
		string.find(s.read("src/shared/Eldoria/RaceGuard.luau"), "or RaceGuard.BOWS[weaponType]", 1, true),
		"rule"
	)
end)

case("the torso turns the way of the draw and the same foot leads", function(s)
	for _, race in ipairs(model.RACES) do
		local seen = {}
		for _, kind in ipairs(KINDS) do
			local ready, drawn = s.guard.bow(race, kind).UpperTorso.ry, fullDraw(s, kind, race).UpperTorso.ry
			expect(ready * drawn > 0, race .. " " .. kind .. " torso side")
			local feet = s.guard.legs(race, kind).feet
			seen[kind] = feet[1].z < feet[2].z -- left foot ahead
		end
		expect(seen.bow == false, race .. ": right foot ahead with the bow")
		expect(seen.crossbow == true, race .. ": left foot ahead with the crossbow")
	end
end)

case("client: ready pose on every race body clears torso, head, legs and floor", function(s)
	local failures: { string } = {}
	eachBody(s, function(race, label, body)
		for _, kind in ipairs(KINDS) do
			local world = newWorld(s, race, body, ITEMS[kind])
			local now = world.now()
			expect(off(s, now, s.guard.bow(race, kind)) < 0.2, label .. " shows its stance")
			local found = measure(s, body, now, kind)
			local held = kind == "bow"
				or found.hold < (if label == "Orc block" or label == "Orc calibrated" then 0.75 else 0.1)
			if found.weapon < 0.15 or found.arms < -0.15 or found.floor < 0.15 or not held then
				table.insert(
					failures,
					string.format(
						"%s %s weapon %.2f arms %.2f floor %.2f hold %.2f",
						label,
						kind,
						found.weapon,
						found.arms,
						found.floor,
						found.hold
					)
				)
			end
		end
	end)
	expect(#failures == 0, table.concat(failures, "; "))
end)

case(
	"client: the way into the full draw and back pops nowhere and keeps the weapon out of the body",
	function(s)
		local failures: { string } = {}
		eachBody(s, function(race, label, body)
			for _, kind in ipairs(KINDS) do
				local world = newWorld(s, race, body, ITEMS[kind])
				local ready = s.guard.bow(race, kind)
				local legs = world.now()
				local low = { weapon = math.huge, arms = math.huge }
				local function check(now: any)
					local found = measure(s, body, now, kind)
					low.weapon = math.min(low.weapon, found.weapon)
					low.arms = math.min(low.arms, found.arms)
					for _, key in ipairs(LEGS) do
						expect(model.angleBetween(now[key], legs[key]) < 0.2, label .. " legs stay: " .. key)
					end
				end
				world.draw()
				world.smooth(label .. " " .. kind .. " draw", 125, check)
				-- No race part in the shot: the full draw is the data, the aim direction with it.
				expect(
					off(s, world.now(), fullDraw(s, kind, race)) < 0.2,
					label .. " " .. kind .. " full draw unchanged"
				)
				world.release()
				world.smooth(label .. " " .. kind .. " release", 60, check)
				expect(off(s, world.now(), ready) < 0.2, label .. " " .. kind .. " ready again")
				if low.weapon < 0 or low.arms < -0.3 then
					table.insert(
						failures,
						string.format("%s %s weapon %.2f arms %.2f", label, kind, low.weapon, low.arms)
					)
				end
			end
		end)
		expect(#failures == 0, table.concat(failures, "; "))
	end
)

case(
	"client: a draw starts at the ready pose, also when released or cancelled in its first segment",
	function(s)
		for _, race in ipairs(model.RACES) do
			for _, kind in ipairs(KINDS) do
				local label = race .. " " .. kind
				for _, ending in ipairs({ "release", "cancel" }) do
					for _, frames in ipairs({ 0, 1, 2, 4, 8, 14 }) do
						local world = newWorld(s, race, nil, ITEMS[kind])
						local ready = s.guard.bow(race, kind)
						world.draw()
						if frames > 0 then
							world.client.frames(1)
							-- One frame is 1/60 of about 1 s: with the neutral hold as start it would jump far off.
							expect(
								off(s, world.now(), ready) < 12,
								label .. " first frame near the ready pose"
							)
							world.smooth(label .. " draw", frames - 1)
						end
						local at = off(s, world.now(), ready)
						world[ending]()
						world.smooth(label .. " " .. ending .. " after " .. frames, 60, function(now)
							-- The recoil adds at most 18 degrees; nothing swings through the neutral or full pose.
							expect(
								off(s, now, ready) < at + 25,
								label .. " early " .. ending .. " after " .. frames
							)
						end)
						expect(off(s, world.now(), ready) < 0.2, label .. " ready after an early " .. ending)
					end
				end
			end
		end
	end
)

case("client: drawing again in the recoil and in the fade goes on from the shown pose", function(s)
	for _, race in ipairs(model.RACES) do
		for _, kind in ipairs(KINDS) do
			for _, ending in ipairs({ "release", "cancel" }) do
				for _, pause in ipairs({ 1, 4, 9, 14, 17, 20, 24 }) do
					local world = newWorld(s, race, nil, ITEMS[kind])
					local label = string.format("%s %s again %d after %s", race, kind, pause, ending)
					world.draw()
					world.smooth(label .. " first", 50)
					world[ending]()
					world.smooth(label .. " end", pause)
					local before = world.now()
					world.draw()
					world.client.frames(1)
					for _, key in ipairs(PARTS) do
						local turned = model.angleBetween(before[key], world.now()[key])
						expect(turned < 35, string.format("%s: %s %.1f deg", label, key, turned))
					end
					world.smooth(label, 125)
					expect(off(s, world.now(), fullDraw(s, kind, race)) < 0.2, label .. " full draw")
				end
			end
		end
	end
end)

case(
	"a draw seen late, even at full draw, blends in from the shown pose on the clock of this client",
	function(s)
		local pose, sample = s.bowModules.RangedPose, s.bowModules.PoseSample
		local under = sample.fullPose({ rx = 30, ry = 20 })
		for _, state in ipairs({ "drawing", "holding" }) do
			for _, from in ipairs({ false, { LeftUpperArm = under } } :: { any }) do
				local before: any = nil
				for frame = 0, 12 do
					local result = pose.evaluate("bow", state, 0.9, 1, from or nil, frame / 60)
					for _, entry in ipairs(result.samples) do
						if entry.part == "LeftUpperArm" then
							local now = s.pose.limb(pose.resolve(entry, result.weight, under))
							local last = before or s.pose.limb(under)
							local turned = model.angleBetween(last, now)
							expect(
								turned < POP and (frame > 0 or turned < 0.1),
								state .. " pops by " .. turned
							)
							before = now
						end
					end
				end
				local settled = pose.evaluate("bow", state, 0.9, 1)
				for _, entry in ipairs(settled.samples) do
					if entry.part == "LeftUpperArm" then
						local target = s.pose.limb(pose.resolve(entry, 1, under))
						expect(model.angleBetween(before, target) < 0.1, state .. " arrives")
					end
				end
			end
		end
	end
)

case("client: running with the bow, sneaking and death", function(s)
	local world = newWorld(s, "Elf", nil, ITEMS.bow)
	local character, client = world.character, world.client
	local bow, crossbow = s.guard.bow("Elf", "bow"), s.guard.bow("Elf", "crossbow")
	character.go(0, 0, -16)
	world.smooth("running", 90)
	expect(off(s, world.now(), bow, ARM) > 5, "the free hand swings along")
	character.hold(ITEMS.crossbow)
	world.smooth("crossbow while running", 90)
	expect(off(s, world.now(), crossbow, ARM) < 0.2, "both hands stay on the crossbow")
	character.go(0, 0, 0)
	world.smooth("stop", 60)
	character.set("EldoriaSneaking", true)
	world.smooth("sneak", 60)
	expect(off(s, world.now(), crossbow) > 5, "no stance while sneaking")
	world.draw()
	world.smooth("draw in the crouch", 130)
	world.release()
	world.smooth("release in the crouch", 60)
	character.set("EldoriaSneaking", false)
	world.smooth("up", 90)
	expect(off(s, world.now(), crossbow) < 0.2, "ready again")
	character.humanoid.Health = 0
	client.frames(5)
	expect(#client.signal.connections == 0, "death drops the layers")
end)

case(
	"client: from sword and shield to a bow or two hands nothing pops, the left arm is free at once",
	function(s)
		for _, race in ipairs(model.RACES) do
			for _, speed in ipairs({ 0, -16 }) do
				for _, target in ipairs({ "bow", "crossbow", "axe2h" }) do
					local world = newWorld(s, race, nil, shield.itemOf(s, "sword"), "WoodenShield")
					local character = world.character
					local label = string.format("%s to %s at %d", race, target, speed)
					character.go(0, 0, speed)
					world.client.frames(90)
					expect(
						off(s, world.now(), s.guard.shield(race, "sword"), ARM) < 0.2,
						label .. " shield up"
					)
					local before = world.now()
					character.hold(ITEMS[target] or shield.itemOf(s, target))
					world.client.frames(1)
					for _, key in ipairs(ARM) do
						local turned = model.angleBetween(before[key], world.now()[key])
						expect(turned < 40, string.format("%s: %s %.1f deg", label, key, turned))
					end
					if ITEMS[target] then
						world.draw() -- the draw owns the left arm at once
						world.smooth(label .. " draw", 125)
						expect(off(s, world.now(), fullDraw(s, target, race)) < 0.2, label .. " full draw")
						world.release()
					end
					world.smooth(label, 90)
					character.go(0, 0, 0)
					world.smooth(label .. " stop", 90)
					local ready = s.guard.bow(race, target) or s.guard.get(race, target)
					expect(off(s, world.now(), ready) < 0.2, label .. " target")
					character.hold(shield.itemOf(s, "sword"))
					world.smooth(label .. " back", 90)
					expect(
						off(s, world.now(), s.guard.shield(race, "sword"), ARM) < 0.2,
						label .. " shield again"
					)
				end
			end
		end
	end
)

-- Seconds until the joints in `keys` stay within `limit` degrees of the poses, over 0.6 s from now.
local function arrival(s: any, world: any, poses: any, keys: { string }, limit: number, label: string): number
	local late = 0
	for frame = 1, 36 do
		world.smooth(label, 1)
		if off(s, world.now(), poses, keys) > limit then
			late = frame
		end
	end
	return late / 60
end

case(
	"client: after a swap from sword and shield the left arm does not lag behind the weapon hand",
	function(s)
		local failures: { string } = {}
		for _, race in ipairs(model.RACES) do
			for _, target in ipairs({ "bow", "crossbow", "sword2h", "axe2h", "hammer2h", "spear2h" }) do
				local ready = s.guard.bow(race, target) or s.guard.get(race, target)
				local item = ITEMS[target] or shield.itemOf(s, target)
				-- gap: frames with empty hands, when the old Tool leaves first. The whole guard fades in them and comes back,
				-- so only the comparison with the weapon hand counts there.
				for _, gap in ipairs({ 0, 1, 3 }) do
					local arrived = {}
					for name, keys in pairs({
						left = ARM,
						right = { "RightUpperArm", "RightLowerArm", "RightHand" },
					}) do
						local world = newWorld(s, race, nil, shield.itemOf(s, "sword"), "WoodenShield")
						if gap > 0 then
							world.character.hold(nil)
							world.client.frames(gap)
						end
						world.character.hold(item)
						local label = string.format("%s to %s, %d frames empty", race, target, gap)
						arrived[name] = arrival(s, world, ready, keys, 10, label)
					end
					if arrived.left > (if gap == 0 then 0.15 else arrived.right + 0.05) then
						table.insert(
							failures,
							string.format(
								"%s %s gap %d: left %.2f s, right %.2f s",
								race,
								target,
								gap,
								arrived.left,
								arrived.right
							)
						)
					end
				end
			end
		end
		expect(#failures == 0, table.concat(failures, "; "))
	end
)

case("client: swapping again before the left arm has arrived goes on from the shown pose", function(s)
	for _, race in ipairs(model.RACES) do
		for _, pause in ipairs({ 1, 4, 8, 12 }) do
			local world = newWorld(s, race, nil, shield.itemOf(s, "sword"), "WoodenShield")
			local label = string.format("%s after %d frames", race, pause)
			for _, weapon in ipairs({ ITEMS.bow, shield.itemOf(s, "axe2h"), shield.itemOf(s, "axe") }) do
				local before = world.now()
				world.character.hold(weapon)
				world.client.frames(1)
				for _, key in ipairs(ARM) do
					local turned = model.angleBetween(before[key], world.now()[key])
					expect(turned < 40, string.format("%s: %s %.1f deg", label, key, turned))
				end
				world.smooth(label, pause - 1)
			end
			world.smooth(label, 90)
			expect(off(s, world.now(), s.guard.shield(race, "axe"), ARM) < 0.2, label .. " shield up")
		end
	end
end)

case("client: sword to axe with a shield, the old Tool leaves first: the shield arm never dips", function(s)
	for _, race in ipairs(model.RACES) do
		for _, speed in ipairs({ 0, -16 }) do
			for _, gap in ipairs({ 0, 1, 3 }) do
				local world = newWorld(s, race, nil, shield.itemOf(s, "sword"), "WoodenShield")
				local character = world.character
				character.go(0, 0, speed)
				world.client.frames(90)
				local label = string.format("%s at %d, %d frames empty", race, speed, gap)
				local target = s.guard.shield(race, "axe")
				local start = off(s, world.now(), target, ARM)
				character.hold(nil)
				world.smooth(label, gap)
				character.hold(shield.itemOf(s, "axe"))
				-- Empty hands let the whole guard fade a little (1 - e^(-t / 0.09)); in the same frame nothing may.
				local dip = if gap == 0 then 0.5 else 180 * (1 - math.exp(-gap / 60 / 0.09)) + 5
				world.smooth(label, 90, function(now)
					local turned = off(s, now, target, ARM)
					expect(turned <= start + dip, string.format("%s: %.1f of %.1f deg", label, turned, start))
				end)
				expect(off(s, world.now(), target, ARM) < 0.2, label .. " target")
			end
		end
	end
end)

case("client: the block arm rolls with the body, without turning against the roll", function(s)
	local world = newWorld(s, "Elf", nil, shield.itemOf(s, "sword"), "WoodenShield")
	local character, client = world.character, world.client
	character.set("EldoriaBlocking", true)
	client.frames(60)
	local blocked = world.now()
	local function torso(): any
		return kit.kinematics(s, character.body, world.now()).UpperTorso
	end
	local upright = torso()
	-- The pose of the block layer itself, before the roll above it takes the arm.
	local writer = client.writers.forCharacter(character)
	local largest, rolled = 0, 0
	for _, layer in ipairs(writer.layers) do
		if layer.order == s.pose.BLOCK_ORDER then
			local apply = layer.apply
			function layer.apply(key: string, below: any): any
				local out = apply(key, below)
				if key == "LeftUpperArm" then
					largest = math.max(largest, model.angleBetween(out, blocked[key]))
				end
				return out
			end
		end
	end
	kit.dodge(client, character, 1, 0.25)
	for _ = 1, 40 do
		client.frames(1)
		rolled = math.max(rolled, model.angleBetween(torso(), upright))
	end
	expect(rolled > 150, "the body turned over, " .. rolled)
	-- What is left is the arm keeping its place while the back curls (measured 50).
	expect(largest > 0 and largest < 60, string.format("block arm turned %.1f deg by the roll", largest))
end)

-- A body of BowRigs with the joints and grips of an engine character, the prototype bow in hand.
local function measuredBody(s: any, rig: any): any
	local body = {}
	for part, data in pairs(rig.parts) do
		local c0, c1, size = data[1], data[2], data[3]
		body[part] = {
			c0 = s.CFrame.new(c0[1], c0[2], c0[3]),
			c1 = s.CFrame.new(c1[1], c1[2], c1[3]),
			width = size[1],
			height = size[2],
			depth = size[3],
		}
	end
	return body
end

local function gripOf(s: any, rig: any, side: number): any
	return s.CFrame.new(side * rig.grip[1], rig.grip[2], rig.grip[3])
		* s.CFrame.fromEulerAnglesYXZ(math.rad(-90), 0, 0)
end

local function armed(s: any, world: any, rig: any)
	local character = world.character
	local toolGrip = s.CFrame.new(0, 0, s.grips.get("bow").gripPosZ)
	for part, joint in pairs(character.joints) do
		function joint.IsA(_: any, class: string): boolean
			return class == "AnimationConstraint"
		end
		joint.Attachment0 = { CFrame = joint.C0, Parent = character }
		joint.Attachment1 = { CFrame = joint.C1, Parent = character:FindFirstChild(part) }
		joint.C0, joint.C1 = nil, nil
	end
	local left = kit.newInstance("Attachment", "LeftGripAttachment")
	left.CFrame = gripOf(s, rig, 1)
	kit.attach(left, character:FindFirstChild("LeftHand"))
	local weld = kit.newInstance("Weld", "RightGrip")
	weld.C0, weld.C1 = gripOf(s, rig, -1), toolGrip
	kit.attach(weld, character:FindFirstChild("RightHand"))
	local tool = character:FindFirstChildOfClass("Tool")
	local handle, rest = kit.newInstance("Part", "Handle"), kit.newInstance("Part", "String")
	handle.CFrame, rest.CFrame = s.CFrame.new(), s.CFrame.new(0, 0, 0.45) -- String of RangedWeaponParts.byType.bow
	kit.attach(handle, tool)
	kit.attach(rest, tool)
end

-- Miss of the cheek anchor (studs) and angle between the arrow, over the bow hand, and the aim: straight ahead of the
-- HumanoidRootPart, `pitch` degrees up.
local function shot(s: any, rig: any, body: any, transforms: any, pitch: number?): (number, number)
	local frames = kit.kinematics(s, body, transforms)
	local handle = frames.RightHand * gripOf(s, rig, -1) * s.CFrame.new(0, 0, -s.grips.get("bow").gripPosZ)
	local fingers = (frames.LeftHand * gripOf(s, rig, 1)).Position
	local head = body.Head
	local cheek = frames.Head * s.Vector3.new(-head.width / 3, -head.height / 3, -head.depth * 0.725)
	local lift = s.bowModules.BowIK.arrowHeight({ Z = body.RightHand.depth })
	local along = (handle * s.Vector3.new(0, lift, 0) - fingers).Unit
	local a = math.rad(pitch or 0)
	local aim = s.Vector3.new(0, math.sin(a), -math.cos(a))
	return (cheek - fingers).Magnitude, math.deg(math.acos(math.clamp(along:Dot(aim), -1, 1)))
end

case("client: measured bodies draw to the cheek and straight ahead out of every race's stance", function(s)
	for _, race in ipairs(model.RACES) do
		for _, rig in ipairs(BOW_RIGS) do
			if rig.orc ~= (race == "Orc") then
				continue
			end
			for _, yaw in ipairs({ 0, 15 }) do -- the bow does not hold the pelvis: the Animator may turn it
				local body = measuredBody(s, rig)
				local world = newWorld(s, race, body, ITEMS.bow)
				armed(s, world, rig)
				local label = string.format("%s %s pelvis %d", race, rig.name, yaw)
				local function full(when: string)
					local miss, angle = shot(s, rig, body, world.now())
					expect(
						miss <= 0.15 and angle <= 3,
						string.format("%s %s: miss %.3f, arrow %.1f", label, when, miss, angle)
					)
				end
				world.character.joints.LowerTorso.Transform = s.CFrame.fromEulerAnglesYXZ(0, math.rad(yaw), 0)
				world.client.frames(1)
				world.draw()
				world.smooth(label .. " draw", 65)
				full("full draw")
				world.release()
				world.smooth(label .. " release", 20)
				world.draw()
				world.smooth(label .. " again", 65)
				full("again")
				world.cancel()
				world.smooth(label .. " cancel", 40)
				expect(off(s, world.now(), s.guard.bow(race, "bow")) < 0.2, label .. " ready again")
			end
		end
	end
end)

case(
	"client: measured bodies aim up and down with the camera, through jumps, release and the next draw",
	function(s)
		for _, race in ipairs({ "Human", "Orc" }) do
			for _, rig in ipairs(BOW_RIGS) do
				if rig.orc ~= (race == "Orc") then
					continue
				end
				for _, first in ipairs({ -30, 30 }) do
					local body = measuredBody(s, rig)
					local world = newWorld(s, race, body, ITEMS.bow)
					armed(s, world, rig)
					local label = string.format("%s %s first %d", race, rig.name, first)
					local function aims(when: string, pitch: number)
						local miss, angle = shot(s, rig, body, world.now(), pitch)
						expect(
							miss <= 0.15 and angle <= 3,
							string.format("%s %s: miss %.3f, arrow %.1f", label, when, miss, angle)
						)
					end
					world.look(first)
					world.draw()
					world.smooth(label .. " draw", 65)
					aims("full draw", first)
					world.look(-3 * first) -- past the limit
					world.smooth(label .. " jump", 40)
					aims("after the jump", -first)
					local held = world.now()
					world.release()
					world.smooth(label .. " release", 1)
					expect(
						model.angleBetween(held.RightUpperArm, world.now().RightUpperArm) < 6,
						label .. " recoil"
					)
					world.smooth(label .. " recoil", 8)
					world.look(0)
					world.draw()
					world.smooth(label .. " again", 65)
					aims("again", 0)
					world.cancel()
					world.smooth(label .. " cancel", 40)
					expect(off(s, world.now(), s.guard.bow(race, "bow")) < 0.2, label .. " ready again")
				end
			end
		end
	end
)

case(
	"client: a changed body is measured again at the next draw; without the string part the keys stay",
	function(s)
		local rig = BOW_RIGS[1]
		local world = newWorld(s, "Human", measuredBody(s, rig), ITEMS.bow)
		armed(s, world, rig)
		world.draw()
		world.smooth("first", 65)
		world.release()
		world.client.frames(3) -- the layer of the first draw still lives
		local other = BOW_RIGS[5]
		local body = measuredBody(s, other)
		for part, joint in pairs(world.character.joints) do
			joint.Attachment0.CFrame, joint.Attachment1.CFrame = body[part].c0, body[part].c1
			local entry = body[part]
			world.character:FindFirstChild(part).Size = { X = entry.width, Y = entry.height, Z = entry.depth }
		end
		world.character:FindFirstChild("LeftHand"):FindFirstChild("LeftGripAttachment").CFrame =
			gripOf(s, other, 1)
		world.character:FindFirstChild("RightHand"):FindFirstChild("RightGrip").C0 = gripOf(s, other, -1)
		world.draw()
		world.client.frames(65)
		local miss, angle = shot(s, other, body, world.now())
		expect(miss <= 0.15 and angle <= 3, string.format("new body: miss %.3f, arrow %.1f", miss, angle))
		world.cancel()
		world.client.frames(30)
		local tool = world.character:FindFirstChildOfClass("Tool")
		table.remove(tool.children, table.find(tool.children, tool:FindFirstChild("String")))
		world.draw()
		world.client.frames(65)
		expect(off(s, world.now(), fullDraw(s, "bow", "Human")) < 0.2, "another bow model keeps the keys")
	end
)

case("the four stances differ: Elf upright and side-on, Dwarf low, Orc wide, Human between", function(s)
	local seen: { [string]: any } = {}
	local body = stance.bodyOf(s, stance.BODIES[1])
	for _, race in ipairs(model.RACES) do
		local now = newWorld(s, race, body, ITEMS.bow).now()
		seen[race] = {
			pose = s.guard.bow(race, "bow"),
			drop = now.LowerTorso.Y,
			left = kit.kinematics(s, body, now).LeftHand.Position,
			fist = measure(s, body, now, "bow").fist,
		}
		for other, entry in pairs(seen) do
			if other ~= race then
				expect(off(s, now, entry.pose) > 15, race .. " and " .. other .. " look alike")
			end
		end
	end
	expect(seen.Elf.pose.UpperTorso.ry > seen.Human.pose.UpperTorso.ry + 10, "Elf side-on")
	expect(seen.Elf.pose.UpperTorso.rx > 0 and seen.Elf.drop > seen.Dwarf.drop, "Elf upright")
	expect(seen.Dwarf.pose.UpperTorso.rx < -20, "Dwarf bent")
	expect(seen.Orc.fist.X - seen.Orc.left.X > seen.Human.fist.X - seen.Human.left.X + 0.8, "Orc arms wide")
end)

-- The world with all pose scripts and the armed measured bodies for StrafeYawCases; the runner only iterates the list part.
local exported: any = cases
exported.kit = { newWorld = newWorld, measuredBody = measuredBody, armed = armed, shot = shot }

return exported
