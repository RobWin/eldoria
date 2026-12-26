--!strict
-- Combat poses with a shield (RaceGuard.shields, RaceGuard.blocks, MovementPose.shieldBlock): geometry of the worn disc on
-- the bodies of MovementPoseCases and the REAL EldoriaMovementPose, EldoriaRaceGuard, ShieldWatch, MeleeAnimator and
-- CharacterJointWriter together. Lune only, no Studio run. Subject: the one of LegStanceCases plus { visualDefs, shieldDefs }.
type Case = { name: string, run: (any) -> () }

local kit = (require("./MovementPoseCases") :: any).kit
local model = (require("./RaceGuardCases") :: any).kit
local stance = (require("./LegStanceCases") :: any).kit

-- ===== geometry =====

-- Plain number frames { x, y, z, r00 .. r22 }: the sweeps below test millions of points.
type Frame = { number }
type Box = { frame: Frame, half: { number }, points: { { number } }, reach: number }

local function pack(frame: any): Frame
	return { frame:GetComponents() }
end

local function toWorld(f: Frame, x: number, y: number, z: number): (number, number, number)
	return f[1] + f[4] * x + f[5] * y + f[6] * z,
		f[2] + f[7] * x + f[8] * y + f[9] * z,
		f[3] + f[10] * x + f[11] * y + f[12] * z
end

local function toLocal(f: Frame, x: number, y: number, z: number): (number, number, number)
	local dx, dy, dz = x - f[1], y - f[2], z - f[3]
	return f[4] * dx + f[7] * dy + f[10] * dz,
		f[5] * dx + f[8] * dy + f[11] * dz,
		f[6] * dx + f[9] * dy + f[12] * dz
end

-- Signed distances from a point (negative inside).
local function toBox(box: Box, p: { number }): number
	local x, y, z = toLocal(box.frame, p[1], p[2], p[3])
	local a, b, c = math.abs(x) - box.half[1], math.abs(y) - box.half[2], math.abs(z) - box.half[3]
	local oa, ob, oc = math.max(a, 0), math.max(b, 0), math.max(c, 0)
	return math.sqrt(oa * oa + ob * ob + oc * oc) + math.min(math.max(a, b, c), 0)
end

-- The disc: a cylinder about its X axis; half = { half thickness, radius }.
local function toDisc(disc: Box, p: { number }): number
	local x, y, z = toLocal(disc.frame, p[1], p[2], p[3])
	local a, b = math.abs(x) - disc.half[1], math.sqrt(y * y + z * z) - disc.half[2]
	local oa, ob = math.max(a, 0), math.max(b, 0)
	return math.sqrt(oa * oa + ob * ob) + math.min(math.max(a, b), 0)
end

local GRID = { -1, -0.5, 0, 0.5, 1 }
local function boxOf(frame: any, width: number, height: number, depth: number): Box
	local f = pack(frame)
	local half = { width / 2, height / 2, depth / 2 }
	local points = {}
	for _, x in ipairs(GRID) do
		for _, y in ipairs(GRID) do
			for _, z in ipairs(GRID) do
				if math.max(math.abs(x), math.abs(y), math.abs(z)) == 1 then
					table.insert(points, { toWorld(f, x * half[1], y * half[2], z * half[3]) })
				end
			end
		end
	end
	return {
		frame = f,
		half = half,
		points = points,
		reach = math.sqrt(half[1] ^ 2 + half[2] ^ 2 + half[3] ^ 2),
	}
end

local function discOf(frame: any, thickness: number, radius: number): Box
	local f = pack(frame)
	local points = {}
	for _, side in ipairs({ -thickness / 2, thickness / 2 }) do
		table.insert(points, { toWorld(f, side, 0, 0) })
		for ring = 1, 3 do
			for step = 1, 8 * ring do
				local angle = 2 * math.pi * step / (8 * ring)
				local r = radius * ring / 3
				table.insert(points, { toWorld(f, side, r * math.cos(angle), r * math.sin(angle)) })
			end
		end
	end
	return { frame = f, half = { thickness / 2, radius }, points = points, reach = radius + thickness / 2 }
end

-- Lower bound of the distance from the bounding spheres; far pairs need no closer look.
local FAR = 0.4
local function apart(a: Box, b: Box): number
	local f, g = a.frame, b.frame
	return math.sqrt((f[1] - g[1]) ^ 2 + (f[2] - g[2]) ^ 2 + (f[3] - g[3]) ^ 2) - a.reach - b.reach
end

local function discToBox(disc: Box, box: Box): number
	local low = apart(disc, box)
	if low > FAR then
		return low
	end
	low = math.huge
	for _, p in ipairs(disc.points) do
		low = math.min(low, toBox(box, p))
	end
	for _, p in ipairs(box.points) do
		low = math.min(low, toDisc(disc, p))
	end
	return low
end

local function boxToBox(a: Box, b: Box): number
	local low = apart(a, b)
	if low > FAR then
		return low
	end
	low = math.huge
	for _, p in ipairs(a.points) do
		low = math.min(low, toBox(b, p))
	end
	for _, p in ipairs(b.points) do
		low = math.min(low, toBox(a, p))
	end
	return low
end

-- C0 of the WoodenShield weld as EquipmentVisuals builds it, and the disc's thickness and larger radius.
local function shieldPart(s: any, body: any): (any, number, number)
	local p = s.visualDefs.get("WoodenShield").parts[1]
	assert(p.attachTo == "LeftLowerArm" and p.shape == "Cylinder", "the shield is a disc on the left forearm")
	local limb = body.LeftLowerArm
	local c0 = s.CFrame.new(p.offset.x * limb.width, p.offset.y * limb.height, p.offset.z * limb.depth)
		* s.CFrame.Angles(math.rad(p.rotation.x), math.rad(p.rotation.y), math.rad(p.rotation.z))
	return c0, p.size.x * limb.width, math.max(p.size.y * limb.height, p.size.z * limb.depth) / 2
end

local TWO_BASE: { [string]: string } =
	{ sword2h = "sword", axe2h = "axe", spear2h = "spear", hammer2h = "hammer" }

-- The shield arm and the disc of `transforms` on the torso of `frames`, into `scene`.
local function leftOf(s: any, body: any, frames: any, transforms: any, scene: any): any
	local out: any = scene
	out.left = {}
	local parent = frames.UpperTorso
	local forearm: any = nil
	for _, key in ipairs({ "LeftUpperArm", "LeftLowerArm", "LeftHand" }) do
		local entry = body[key]
		parent = parent * entry.c0 * (transforms[key] or s.CFrame.identity) * entry.c1:Inverse()
		table.insert(out.left, boxOf(parent, entry.width, entry.height, entry.depth))
		forearm = if key == "LeftLowerArm" then parent else forearm
	end
	local c0, thickness, radius = shieldPart(s, body)
	out.disc = discOf(forearm * c0, thickness, radius)
	local n = forearm:VectorToWorldSpace(s.Vector3.new(0, 0, -1))
	out.normal = { n.X, n.Y, n.Z }
	out.angle = math.deg(math.acos(math.clamp(-n.Z, -1, 1)))
	return out
end

-- Everything a shield can touch, for one frame of joint Transforms, in root space.
local function sceneOf(s: any, body: any, transforms: any, weaponType: string?, gripOverride: any?): any
	local frames = kit.kinematics(s, body, transforms)
	local function box(key: string): Box
		local entry = body[key]
		return boxOf(frames[key], entry.width, entry.height, entry.depth)
	end
	local out: any = { frames = frames, trunk = {}, legs = {}, right = {}, left = {}, weapon = {} }
	out.head = box("Head")
	for _, key in ipairs({ "UpperTorso", "LowerTorso" }) do
		table.insert(out.trunk, box(key))
	end
	for _, key in ipairs({ "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg" }) do
		table.insert(out.legs, box(key))
	end
	for _, key in ipairs({ "RightLowerArm", "RightHand" }) do
		table.insert(out.right, box(key))
	end
	leftOf(s, body, frames, transforms, out)
	if weaponType then
		local grip = gripOverride or s.grips.get(TWO_BASE[weaponType] or weaponType)
		local handle = frames.RightHand
			* s.CFrame.new(0, -0.15 * body.RightHand.height / 0.3, 0)
			* s.CFrame.fromEulerAnglesYXZ(math.rad(-90), 0, 0)
			* (s.CFrame.new(0, 0, grip.gripPosZ) * s.CFrame.fromEulerAnglesYXZ(
				math.rad(grip.gripPitchDeg),
				0,
				0
			)):Inverse()
		local f = pack(handle)
		for _, sample in ipairs(model.envelope(s.race, weaponType, grip.gripPosZ)) do
			local x, y, z = toWorld(f, sample.p[1], sample.p[2], sample.p[3])
			table.insert(out.weapon, { x, y, z, sample.r })
		end
	end
	return out
end

-- Smallest distances of the disc and of the shield arm for one scene. body: disc to torso, head, thighs and shins.
local function measure(scene: any): { [string]: number }
	local out = {
		body = math.huge,
		weapon = math.huge,
		right = math.huge,
		armWeapon = math.huge,
		armRight = math.huge,
	}
	out.body = discToBox(scene.disc, scene.head)
	for _, group in ipairs({ scene.trunk, scene.legs }) do
		for _, box in ipairs(group) do
			out.body = math.min(out.body, discToBox(scene.disc, box))
		end
	end
	for _, p in ipairs(scene.weapon) do
		out.weapon = math.min(out.weapon, toDisc(scene.disc, p) - p[4])
		for _, box in ipairs(scene.left) do
			out.armWeapon = math.min(out.armWeapon, toBox(box, p) - p[4])
		end
	end
	for _, right in ipairs(scene.right) do
		out.right = math.min(out.right, discToBox(scene.disc, right))
		for _, box in ipairs(scene.left) do
			out.armRight = math.min(out.armRight, boxToBox(box, right))
		end
	end
	return out
end

-- ===== limits =====

local ARM = { "LeftUpperArm", "LeftLowerArm", "LeftHand" }
local ONE_HANDED = { "sword", "axe", "spear", "hammer", "dagger" }
-- Largest angle between the disc and the look direction in ROOT space, outside swings (degrees).
local GUARD_ANGLE: { [string]: number } = { Human = 6, Elf = 18, Dwarf = 12, Orc = 32 }
local BLOCK_ANGLE = 10
-- Smallest distances in studs (keys of measure). Frozen a little below the measured minima.
local GUARD = { body = 0.2, weapon = 0.1, right = 0.15, armWeapon = 0.25, armRight = 0.2 }
local SWING = { body = 0.05, weapon = 0.1, right = 0.1, armWeapon = 0.25, armRight = 0.15 }
local BLOCK = { body = 0.25, weapon = 0.07, right = 0.3, armWeapon = 0.3, armRight = 0.35 }

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function short(limits: { [string]: number }, found: { [string]: number }): string?
	local out = {}
	for key, limit in pairs(limits) do
		if not (found[key] >= limit) then
			table.insert(out, string.format("%s %.3f", key, found[key]))
		end
	end
	return if #out > 0 then table.concat(out, " ") else nil
end

local function lower(into: { [string]: number }, found: { [string]: number })
	for key, value in pairs(found) do
		into[key] = math.min(into[key] or math.huge, value)
	end
end

-- ===== a fighter with a shield =====

-- An item of the type that the real scripts play with exactly this type.
local function itemOf(s: any, weaponType: string): string
	local modules = s.race.modules
	for _, row in ipairs(s.defs.rows) do
		if modules.SwingObserver.weaponType(row.id, modules.ItemData.Get(row.id)) == weaponType then
			return row.id
		end
	end
	error("no item for " .. weaponType)
end

-- Puts a new EldoriaArmor folder on the character like EquipmentVisuals.apply: the old one is destroyed first.
local function wear(character: any, itemId: string?, late: boolean?): any
	local old = character:FindFirstChild("EldoriaArmor")
	if old then
		table.remove(character.children, table.find(character.children, old))
		old.Parent = nil
		character.ChildRemoved:fire(old)
	end
	local folder = kit.newInstance("Folder", "EldoriaArmor")
	folder.ChildAdded, folder.ChildRemoved = kit.newSignal(), kit.newSignal()
	local function put()
		if itemId then
			local shown = kit.newInstance("Model", "Armor_offhand")
			function shown.GetAttribute(_: any, name: string): any
				return if name == "ItemId" then itemId else nil
			end
			kit.attach(shown, folder)
			folder.ChildAdded:fire(shown)
		end
	end
	if not late then
		put()
	end
	kit.attach(folder, character)
	character.ChildAdded:fire(folder)
	return put
end

local function newFighter(s: any, race: string, body: any?, weaponType: string?, shield: string?): (any, any)
	local character = stance.newFighter(s, race, body)
	-- The Animator holds a drawn Tool in front (MeleePoseData.NEUTRAL).
	for key, pose in pairs(s.melee.NEUTRAL) do
		if string.find(key, "^Right") and weaponType then
			character.joints[key].Transform = s.pose.limb(pose)
		end
	end
	if shield then
		wear(character, shield)
	end
	local client = stance.newWorld(s, { character })
	if weaponType then
		character.hold(itemOf(s, weaponType))
	end
	client.frames(90)
	return client, character
end

local function eachBody(s: any, race: string, run: (string, any) -> ())
	for _, entry in ipairs(stance.BODIES) do
		if race == "Orc" or entry.scale[1] == 1 then
			run(race .. " " .. entry.name, stance.bodyOf(s, entry))
		end
	end
end

local function armOff(s: any, transforms: any, target: any): number
	local off = 0
	for _, key in ipairs(ARM) do
		off = math.max(off, model.angleBetween(transforms[key], s.pose.limb(target[key])))
	end
	return off
end

local cases: { Case } = {}
local function case(name: string, run: (any) -> ())
	table.insert(cases, { name = "shield pose: " .. name, run = run })
end

case(
	"data: every race has bounded shield arms for one-handed weapons and a block; two hands have none",
	function(s)
		local guard = s.guard
		for _, race in ipairs(model.RACES) do
			for _, weaponType in ipairs(model.TYPES) do
				local arm = guard.shield(race, weaponType)
				expect((arm == nil) == (guard.TWO_HANDED[weaponType] == true), race .. " " .. weaponType)
				if arm then
					local problems = guard.validateShieldArm(race .. "." .. weaponType, arm)
					expect(#problems == 0, table.concat(problems, " "))
				end
			end
			local problems = guard.validateShieldArm(race .. ".block", guard.block(race))
			expect(#problems == 0, table.concat(problems, " "))
			for key in pairs(guard.shields[race]) do
				expect(key == "default" or table.find(ONE_HANDED, key), "row " .. key)
			end
		end
		expect(guard.shield("Goblin", "sword") == guard.shield("Human", "sword"), "unknown race")
		expect(guard.block(nil) == guard.blocks.Human, "no race")
		expect(not guard.shield("Orc", "staff") and not guard.shield("Orc", nil), "no guard, no shield arm")
		local bad = { LeftUpperArm = { rx = 0 / 0 }, LeftLowerArm = { ry = 5 }, Head = {} }
		local found = table.concat(guard.validateShieldArm("x", bad), " ")
		expect(
			found
				== "missing-part:x.LeftHand out-of-range:x.LeftLowerArm.ry out-of-range:x.LeftUpperArm.rx unknown-part:x.Head",
			found
		)
		expect(
			guard.SHIELD_ORDER > 110 and guard.SHIELD_ORDER < s.pose.BLOCK_ORDER,
			"over the swing and the legs, under the block"
		)
	end
)

case(
	"client: in every one-handed guard the disc faces forward and touches neither body nor weapon",
	function(s)
		local failures: { string } = {}
		for _, race in ipairs(model.RACES) do
			eachBody(s, race, function(label, body)
				for _, weaponType in ipairs(ONE_HANDED) do
					local _, character = newFighter(s, race, body, weaponType, "WoodenShield")
					local now = kit.transformsOf(character)
					expect(armOff(s, now, s.guard.shield(race, weaponType)) < 0.2, label .. " shield arm")
					local expected = model.guardFrames(s.race, race, weaponType)
					for _, key in ipairs({
						"UpperTorso",
						"Head",
						"RightUpperArm",
						"RightLowerArm",
						"RightHand",
					}) do
						expect(
							model.angleBetween(now[key], expected[key]) < 0.2,
							label .. " keeps the guard: " .. key
						)
					end
					local scene = sceneOf(s, body, now, weaponType)
					local found = measure(scene)
					local problem = short(GUARD, found)
					if problem or scene.angle > GUARD_ANGLE[race] then
						table.insert(
							failures,
							string.format("%s %s %.1f deg %s", label, weaponType, scene.angle, problem or "")
						)
					end
				end
			end)
		end
		expect(#failures == 0, table.concat(failures, "; "))
	end
)

case(
	"client: the shield arm holds through every combo step; weapon and right hand never cut disc or arm",
	function(s)
		local failures: { string }, swings = {}, 0
		for _, race in ipairs(model.RACES) do
			for _, entry in ipairs(stance.BODIES) do
				if not entry.calibrated or (race ~= "Orc" and entry.scale[1] ~= 1) then
					continue
				end
				local body = stance.bodyOf(s, entry)
				for _, weaponType in ipairs(ONE_HANDED) do
					local client, character = newFighter(s, race, body, weaponType, "WoodenShield")
					local arm = s.guard.shield(race, weaponType)
					for step in ipairs(s.animations.weapons[weaponType].steps) do
						swings += 1
						local low = {}
						stance.play(s, client, character, weaponType, step, function(now)
							expect(armOff(s, now, arm) < 0.2, race .. " " .. weaponType .. step .. " lets go")
							lower(low, measure(sceneOf(s, body, now, weaponType)))
						end)
						local problem = short(SWING, low)
						if problem then
							table.insert(
								failures,
								string.format("%s %s %s_%d %s", race, entry.name, weaponType, step, problem)
							)
						end
					end
				end
			end
		end
		expect(#failures == 0, table.concat(failures, "; "))
		expect(swings == 65, "13 steps for 5 race bodies, got " .. swings)
	end
)

case(
	"client: the shield block faces forward and clears the body, unguarded, guarded, crouched and running",
	function(s)
		local failures: { string } = {}
		for _, race in ipairs(model.RACES) do
			eachBody(s, race, function(label, body)
				for index = 1, #model.TYPES + 1 do
					local weaponType = model.TYPES[index] -- nil after the last one: empty hands
					local client, character = newFighter(s, race, body, weaponType, "WoodenShield")
					local function check(state: string)
						local now = kit.transformsOf(character)
						local scene = sceneOf(s, body, now, weaponType)
						local found = measure(scene)
						-- The left hand leaves the haft of a two-handed weapon; its haft can touch the disc (known limit).
						local limits: any = BLOCK
						if weaponType and s.guard.TWO_HANDED[weaponType] then
							limits = { body = BLOCK.body, weapon = -0.3 }
						end
						local problem = short(limits, found)
						if problem or scene.angle > BLOCK_ANGLE then
							table.insert(
								failures,
								string.format(
									"%s %s %s %.1f deg %s",
									label,
									weaponType or "none",
									state,
									scene.angle,
									problem or ""
								)
							)
						end
					end
					character.set("EldoriaBlocking", true)
					client.frames(60)
					check("standing")
					character.go(0, 0, -8)
					client.frames(60)
					check("walking")
					character.go(0, 0, 0)
					client.frames(60)
					character.set("EldoriaSneaking", true)
					for _ = 1, 12 do
						client.frames(3)
						check("into the crouch")
					end
					client.frames(40)
					check("crouched")
				end
			end)
		end
		expect(#failures == 0, table.concat(failures, "; "))
	end
)

case(
	"negative controls: the guard's own left arm, the plain block and a crossing arm all fail the same checks",
	function(s)
		local body = stance.bodyOf(s, stance.BODIES[2])
		-- The disc of the guard without a shield arm points up or aside.
		for _, race in ipairs(model.RACES) do
			local scene = sceneOf(s, body, model.guardFrames(s.race, race, "sword"), "sword")
			expect(scene.angle > 45, string.format("%s guard arm %.1f deg", race, scene.angle))
		end
		-- The plain block is forward from the torso only.
		local pose = model.guardFrames(s.race, "Elf", "sword")
		for _, key in ipairs(ARM) do
			pose[key] = s.pose.applyBlock(1, key, s.CFrame.identity)
		end
		expect(sceneOf(s, body, pose, "sword").angle > 30, "plain block on the turned torso")
		-- The Human shield arm on the Dwarf body: the weapon across the chest goes through it.
		local crossing = model.guardFrames(s.race, "Dwarf", "sword")
		for key, data in pairs(s.guard.shield("Human", "spear")) do
			crossing[key] = s.pose.limb(data)
		end
		expect(short(GUARD, measure(sceneOf(s, body, crossing, "sword"))) ~= nil, "foreign arm")
	end
)

case(
	"the four shield guards differ: Human ahead, Dwarf low behind the disc, Elf beside, Orc widest and turned out",
	function(s)
		local seen: { [string]: any } = {}
		local body = stance.bodyOf(s, stance.BODIES[2])
		for _, race in ipairs(model.RACES) do
			local _, character = newFighter(s, race, body, "sword", "WoodenShield")
			local scene = sceneOf(s, body, kit.transformsOf(character), "sword")
			seen[race] = {
				x = scene.disc.frame[1],
				y = scene.disc.frame[2],
				z = scene.disc.frame[3],
				angle = scene.angle,
			}
		end
		expect(seen.Human.x > -0.9 and seen.Human.z < -1.4, "Human: in front of the chest")
		expect(
			seen.Dwarf.y < seen.Human.y - 0.4 and seen.Dwarf.z < -1.6,
			"Dwarf: low and ahead of the bent body"
		)
		expect(seen.Elf.x < -1.4 and seen.Elf.z > -1, "Elf: beside the body")
		expect(seen.Orc.x < -1.8 and seen.Orc.angle > 20, "Orc: wide and turned out")
	end
)

case("the block follows the composed torso of the same frame, whatever the joint order", function(s)
	local CFrame = s.CFrame
	local function turn(rx: number, ry: number): any
		return CFrame.fromEulerAnglesYXZ(math.rad(rx), math.rad(ry), 0)
	end
	local character = kit.newCharacter(s)
	character.attributes.RaceId = "Orc"
	wear(character, "WoodenShield")
	local client = kit.newClient(s, { kit.newPlayer(character) })
	character.set("EldoriaBlocking", true) -- first: the arm joints are held before the waist
	local writer = client.writers.forCharacter(character)
	local waist, root, composed = turn(0, 0), turn(0, 0), 0
	writer:addLayer({
		order = 40,
		joints = { Waist = character.joints.UpperTorso, Root = character.joints.LowerTorso },
		apply = function(key: string): any
			composed += 1
			return if key == "Waist" then waist else root
		end,
	})
	client.frames(90)
	for _, angles in ipairs({ { 0, 34, 0, 0 }, { -34, -48, 8, 20 }, { 12, 0, -10, -30 } }) do
		waist, root = turn(angles[1], angles[2]), turn(angles[3], angles[4])
		composed = 0
		client.frames(1)
		expect(composed == 2, "each joint is composed once per frame, got " .. composed)
		local frames = kit.kinematics(s, character.body, kit.transformsOf(character))
		local normal = frames.LeftLowerArm:VectorToWorldSpace(s.Vector3.new(0, 0, -1))
		expect(-normal.Z > math.cos(math.rad(BLOCK_ANGLE)), "forward in the very frame, z " .. normal.Z)
	end
	-- A joint no layer holds: the Animator's own value.
	local neck = character.joints.Head
	neck.Transform = turn(9, 9)
	expect(writer:composed(neck) == neck.Transform, "unheld joint")
end)

case("client: without a shield the block and the guard stay as they were", function(s)
	for _, itemId in ipairs({ "none", "LeatherCap" }) do
		local client, character = newFighter(s, "Elf", nil, "sword", if itemId == "none" then nil else itemId)
		local now = kit.transformsOf(character)
		for key, frame in pairs(model.guardFrames(s.race, "Elf", "sword")) do
			expect(model.angleBetween(now[key], frame) < 0.2, "guard " .. key)
		end
		character.set("EldoriaBlocking", true)
		client.frames(60)
		now = kit.transformsOf(character)
		for _, key in ipairs(ARM) do
			local plain = s.pose.applyBlock(1, key, s.CFrame.identity)
			expect(model.angleBetween(now[key], plain) < 0.2, "plain block " .. key)
		end
	end
end)

case("client: running keeps the shield up; two hands ignore it; sneaking, death and the roll win", function(s)
	local client, character = newFighter(s, "Dwarf", nil, "axe", "WoodenShield")
	local arm = s.guard.shield("Dwarf", "axe")
	local function off(): number
		return armOff(s, kit.transformsOf(character), arm)
	end
	character.go(0, 0, -16)
	client.frames(90)
	expect(off() < 0.2, "held while running, " .. off())
	character.go(0, 0, 0)
	character.hold(itemOf(s, "axe2h"))
	client.frames(90)
	local held = model.guardFrames(s.race, "Dwarf", "axe2h")
	for _, key in ipairs(ARM) do
		expect(
			model.angleBetween(character.joints[key].Transform, held[key]) < 0.2,
			"left hand on the haft: " .. key
		)
	end
	character.hold(itemOf(s, "axe"))
	client.frames(90)
	expect(off() < 0.2, "one hand again")
	kit.dodge(client, character, 1, 0.25)
	client.frames(12)
	expect(off() > 20, "the roll wins")
	client.frames(60)
	expect(off() < 0.2, "and hands back")
	character.set("EldoriaSneaking", true)
	client.frames(2)
	local fading = off()
	expect(fading > 1 and fading < 90, "fades with the guard")
	client.frames(90)
	local crouched = s.pose.solveCrouch(s.pose.rig(character.body), 1)
	local lowered = s.pose.applyCrouch(crouched, "LeftUpperArm", s.CFrame.identity)
	expect(
		model.angleBetween(character.joints.LeftUpperArm.Transform, lowered) < 0.2,
		"sneaking: no shield arm"
	)
	character.set("EldoriaSneaking", false)
	client.frames(90)
	expect(off() < 0.2, "standing again")
	character.humanoid.Health = 0
	client.frames(5)
	expect(off() < 0.2 and #client.signal.connections == 0, "death keeps the last pose and drops the layers")
end)

case("client: putting the shield on, off and changing race or weapon blends without a jump", function(s)
	local client, character = newFighter(s, "Human", nil, "sword", nil)
	local before = kit.transformsOf(character)
	local function smooth(label: string, race: string, weaponType: string, shielded: boolean)
		for frame = 1, 60 do
			client.frames(1)
			local now = kit.transformsOf(character)
			for _, key in ipairs(ARM) do
				local turned = model.angleBetween(before[key], now[key])
				expect(turned <= 60, string.format("%s: %s %.1f deg in frame %d", label, key, turned, frame))
			end
			before = now
		end
		local target = if shielded then s.guard.shield(race, weaponType) else s.guard.get(race, weaponType)
		expect(armOff(s, before, target) < 0.2, label .. " target")
	end
	wear(character, "WoodenShield")
	client.runDelayed()
	smooth("shield on", "Human", "sword", true)
	character.set("RaceId", "Orc")
	smooth("race", "Orc", "sword", true)
	character.set("RaceId", "Dwarf")
	character.hold(itemOf(s, "hammer"))
	smooth("race and weapon", "Dwarf", "hammer", true)
	character.set("EldoriaBlocking", true)
	client.frames(3)
	before = kit.transformsOf(character)
	wear(character, nil) -- broken or taken off in the middle of a block
	client.runDelayed()
	character.set("EldoriaBlocking", false)
	smooth("shield off", "Dwarf", "hammer", false)
end)

case("client: a rebuilt armor folder does not restart the pose; late models and other items", function(s)
	local client, character = newFighter(s, "Orc", nil, "sword", "WoodenShield")
	local arm = s.guard.shield("Orc", "sword")
	local writer = client.writers.forCharacter(character)
	local layers = table.clone(writer.layers)
	for _ = 1, 3 do
		wear(character, "WoodenShield") -- EquipmentVisuals.apply after any other slot changed
		client.frames(2)
		expect(armOff(s, kit.transformsOf(character), arm) < 0.2, "held through the rebuild")
	end
	client.runDelayed()
	for _ = 1, 10 do
		client.frames(1)
		expect(armOff(s, kit.transformsOf(character), arm) < 0.2, "no new blend")
	end
	for index, layer in ipairs(layers) do
		expect(writer.layers[index] == layer, "the same layers")
	end
	wear(character, "NoSuchShield")
	client.runDelayed()
	client.frames(90)
	expect(armOff(s, kit.transformsOf(character), s.guard.get("Orc", "sword")) < 0.2, "not in ShieldDefs")
	local arrive = wear(character, "WoodenShield", true)
	client.runDelayed()
	client.frames(10)
	expect(armOff(s, kit.transformsOf(character), arm) > 5, "folder without its models")
	arrive()
	client.runDelayed()
	client.frames(90)
	expect(armOff(s, kit.transformsOf(character), arm) < 0.2, "late model")
end)

case("client: leaving disconnects the shield watch, also with a pending check", function(s)
	local client, character = newFighter(s, "Elf", nil, "sword", "WoodenShield")
	local player = client.players.GetPlayers()[1]
	wear(character, "WoodenShield")
	expect(next(client.delayed) ~= nil, "check pending")
	player.CharacterRemoving:fire(character)
	client.players.PlayerRemoving:fire(player)
	expect(next(client.delayed) == nil, "cancelled")
	local folder = character:FindFirstChild("EldoriaArmor")
	for _, signal in ipairs({
		character.ChildAdded,
		character.ChildRemoved,
		folder.ChildAdded,
		folder.ChildRemoved,
	}) do
		expect(#signal.connections == 0, "connection left")
	end
end)

case("source guards: the watch reads only, both clients use it", function(s)
	local watch = s.read("src/client/ShieldWatch.luau")
	for _, needle in ipairs({ "FireServer", "SetAttribute", "task.wait", "while ", "RunService", "Transform" }) do
		expect(not string.find(watch, needle, 1, true), "ShieldWatch must not use " .. needle)
	end
	for _, name in ipairs({ "EldoriaMovementPose", "EldoriaRaceGuard" }) do
		local source = s.read("src/client/" .. name .. ".client.luau")
		expect(string.find(source, "ShieldWatch.watch(character", 1, true), name .. " watches")
		expect(string.find(source, "session.shield.disconnect()", 1, true), name .. " cleans up")
	end
	-- The names EquipmentVisuals gives to what the watch reads.
	local visuals = s.read("src/server/EquipmentVisuals.luau")
	for _, needle in ipairs({
		'"EldoriaArmor"',
		'"Armor_" .. item.slot',
		'SetAttribute("ItemId", item.itemId)',
	}) do
		expect(string.find(visuals, needle, 1, true), "EquipmentVisuals changed: " .. needle)
	end
	expect(s.visualDefs.get("WoodenShield").slot == "offhand", "slot name")
end)

local exported: any = cases
exported.kit = {
	sceneOf = sceneOf,
	measure = measure,
	boxOf = boxOf,
	boxToBox = boxToBox,
	discToBox = discToBox,
	leftOf = leftOf,
	toBox = toBox,
	wear = wear,
	itemOf = itemOf,
}

return exported
