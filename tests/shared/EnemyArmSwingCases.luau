--!strict
-- Weapon arm swing of armed factory enemies: the pure curve (CreatureCue.SampleArm) plus the real joints. The real
-- CreatureFactory.BuildEnemy and the attachEnemyWeapon source of EldoriaServer run on Lune's Roblox Instances, and the
-- frames follow from the Motor6D rule Part1 = Part0 * C0 * Transform * C1:Inverse(). No Studio execution.
-- Subject: { cue, factory, weapons, defs, grips, roblox, read }.
type Case = { name: string, run: (any) -> () }

local CLIENT = "src/client/EldoriaCreatureAnim.client.luau"
local SERVER = "src/server/EldoriaServer.server.luau"
local ARMED = { "Goblin", "Kobold", "Bandit", "Skeleton", "FireImp", "OrcRaider", "DwarfOutlaw", "ElfRogue" }
local SHORT = {
	SwordGoblinRusty = true,
	SwordUndeadGrave = true,
	HammerGoblinClubhammer = true,
	HammerBanditMace = true,
	HammerUndeadGravemaul = true,
}
-- Hold a weapon without an arm joint. part = the factory part that is the hand (the +X one of the pair).
local GIANTS = {
	{ Template = "ForestGuardian", Name = "Forest Guardian", part = "Claw", item = "HammerElfOakmace" },
	{ Template = "StoneCreature", Name = "Stone Creature", part = "Arm", item = "HammerDwarfGreathammer" },
}
local WINDUP = 0.35
local HIT = WINDUP -- the damage lands at the end of the wind-up

local function check(condition: any, message: string)
	assert(condition, message)
end

local function near(actual: number, expected: number, tolerance: number, message: string)
	check(math.abs(actual - expected) <= tolerance, message .. ": " .. actual .. " instead of " .. expected)
end

local function slice(text: string, from: string, to: string): string
	local first = string.find(text, from, 1, true)
	assert(first, "missing: " .. from)
	local last = string.find(text, to, first, true)
	assert(last, "missing end of: " .. from)
	return string.sub(text, first, last)
end

local function count(text: string, needle: string): number
	local total, from = 0, 1
	while true do
		local index = string.find(text, needle, from, true)
		if not index then
			return total
		end
		total += 1
		from = index + #needle
	end
end

local function sameFrame(s: any, a: any, b: any, message: string)
	check((a.Position - b.Position).Magnitude < 1e-3, message .. " (position)")
	for _, axis in ipairs({ s.roblox.Vector3.xAxis, s.roblox.Vector3.yAxis, s.roblox.Vector3.zAxis }) do
		local delta = a:VectorToWorldSpace(axis) - b:VectorToWorldSpace(axis)
		check(delta.Magnitude < 1e-3, message .. " (rotation)")
	end
end

local function rotation(s: any, degrees: number): any
	return s.roblox.CFrame.Angles(math.rad(degrees), 0, 0)
end

local function driven(motor: any, transform: any): any
	return motor.Part0.CFrame * motor.C0 * transform * motor.C1:Inverse()
end

local function build(s: any, kind: string): any
	return s.factory.BuildEnemy(kind, 1, s.roblox.Vector3.new(12, 3, -7))
end

local function gripFor(s: any, itemId: string): any
	local CFrame = s.roblox.CFrame
	local g = s.grips.getForItem(s.defs.byId[itemId].weaponType, itemId)
	return CFrame.new(g.gripPosX, g.gripPosY, g.gripPosZ) * rotation(s, g.gripPitchDeg)
end

-- The real attachEnemyWeapon with a one-part weapon; returns the style, the item id and the grip.
local function attach(s: any, model: any, config: any, fail: boolean?): (string?, string, any)
	local usedId, usedGrip = "", nil
	local source = slice(s.read(SERVER), "local function attachEnemyWeapon(", "\nend\n")
	local grips = slice(s.read(SERVER), "local function gripRotation(", "\nlocal function prototypeGrip(")
	local run = s.load(grips .. source .. "end\nreturn attachEnemyWeapon", {
		WeaponGrips = s.grips,
		Instance = s.roblox.Instance,
		CFrame = s.roblox.CFrame,
		EnemyWeapons = s.weapons,
		WeaponDefs = s.defs,
		warn = function() end,
		buildEnemyWeapon = function(holder: any, itemId: string): (any, any)
			if fail then
				return nil, nil
			end
			local handle = s.roblox.Instance.new("Part")
			handle.Name = "Handle"
			handle.CFrame = s.roblox.CFrame.new(4, 5, 6)
			handle.Parent = holder
			usedId, usedGrip = itemId, gripFor(s, itemId)
			return handle, usedGrip
		end,
	})
	local style =
		run(model, model:FindFirstChild("HumanoidRootPart"), config, s.roblox.Vector3.new(12, 3, -7))
	-- The NPC pitch of daggers and short weapons, stated here on its own.
	if usedGrip and (s.defs.byId[usedId].weaponType == "dagger" or SHORT[usedId]) then
		usedGrip = s.roblox.CFrame.new(usedGrip.Position) * rotation(s, -25)
	end
	return style, usedId, usedGrip
end

-- The +X part of a left/right pair of the built model.
local function rightPart(model: any, body: any, name: string): any
	local found
	for _, item in ipairs(model:GetChildren()) do
		if item.Name == name and body.CFrame:PointToObjectSpace(item.CFrame.Position).X > 0 then
			check(found == nil, name .. ": one right part")
			found = item
		end
	end
	assert(found, "missing right " .. name)
	return found
end

local CONFIGS = {
	{ Template = "Goblin", Name = "Goblin" },
	{ Template = "Kobold", Name = "Kobold" },
	{ Template = "Bandit", Name = "Bandit" },
	{ Template = "Skeleton", Name = "Skeleton" },
	{ Template = "FireImp", Name = "Fire Imp" },
	{ Template = "OrcRaider", Name = "Orc Raider" },
	{ Template = "DwarfOutlaw", Name = "Dwarf Outlaw" },
	{ Template = "ElfRogue", Name = "Elf Rogue" },
	{ Template = "Bandit", Name = "Bandit Captain", Boss = true },
	{ Template = "Goblin", Name = "Goblin Warlord", Boss = true },
	{ Template = "Skeleton", Name = "Grave Knight", Boss = true },
}

local cases: { Case } = {
	{
		name = "armswing: joint math gives the sign: positive X raises the hanging arm forward and the blade up",
		run = function(s)
			local Vector3 = s.roblox.Vector3
			local down = rotation(s, 30):VectorToWorldSpace(Vector3.new(0, -1, 0))
			check(down.Z < -0.4, "a hanging limb moves to the front (-Z)")
			local forward = rotation(s, 30):VectorToWorldSpace(Vector3.new(0, 0, -1))
			near(s.cue.Elevation(forward.Y, forward.Z), 30, 1e-3, "a level blade rises")
			near(s.cue.Elevation(1, 0), 90, 1e-9, "up")
			near(s.cue.Elevation(0, -1), 0, 1e-9, "front")
			-- And on the real shoulder joint.
			local model = build(s, "Goblin")
			local body = model:FindFirstChild("Body")
			local motor = model:FindFirstChild("WeaponArm", true)
			local arm = driven(motor, rotation(s, 90))
			local half = motor.Part1.Size.X / 2
			local shoulder = (body.CFrame * motor.C0).Position
			local reach = arm.Position - shoulder
			near(reach.Z, -half, 1e-3, "at +90 the arm points forward")
			near(reach.Y, 0, 1e-3, "at +90 the arm is level")
		end,
	},
	{
		name = "armswing: only armed humanoids get the WeaponArm joint; rest pose, Root and welds are kept",
		run = function(s)
			for _, kind in ipairs(s.factory.ListTemplates()) do
				local model = build(s, kind)
				local body = model:FindFirstChild("Body")
				local motor = model:FindFirstChild("WeaponArm", true)
				check((motor ~= nil) == (table.find(ARMED, kind) ~= nil), kind .. ": WeaponArm only if armed")
				check(body:FindFirstChild("Root"):IsA("Motor6D"), kind .. ": Root joint")
				local arm = motor and motor.Part1
				if motor then
					check(motor.Part0 == body and arm.Name == "Arm", kind .. ": Body to Arm")
					check(body.CFrame:PointToObjectSpace(arm.CFrame.Position).X > 0, kind .. ": right arm")
					sameFrame(s, driven(motor, s.roblox.CFrame.new()), arm.CFrame, kind .. " arm at rest")
					local top = body.CFrame:PointToObjectSpace((body.CFrame * motor.C0).Position)
					near(top.Y, 0.4 * body.Size.Y, 1e-3, kind .. ": pivot at the upper end of the arm")
				end
				for _, part in ipairs(model:GetChildren()) do
					if part:IsA("BasePart") and part ~= body and part.Name ~= "HumanoidRootPart" then
						local joints = {}
						for _, child in ipairs(part:GetChildren()) do
							if child:IsA("WeldConstraint") or child:IsA("Motor6D") then
								table.insert(joints, child)
							end
						end
						check(#joints == 1, kind .. "." .. part.Name .. ": exactly one joint")
						local anchor = if arm and table.find(s.weapons.BUILT_IN_PARTS, part.Name)
							then arm
							else body
						check(
							joints[1].Part0 == anchor,
							kind .. "." .. part.Name .. ": joined to the right part"
						)
					end
				end
			end
		end,
	},
	{
		name = "armswing: attached weapons rest as before and turn about the fist with the right elevation",
		run = function(s)
			local CFrame, Vector3 = s.roblox.CFrame, s.roblox.Vector3
			for _, config in ipairs(CONFIGS) do
				local model = build(s, config.Template)
				local body = model:FindFirstChild("Body")
				local style, itemId, grip = attach(s, model, config)
				local spear = s.defs.byId[itemId].weaponType == "spear"
				check(style == (if spear then "thrust" else "swing"), config.Name .. ": style")
				local shoulder = model:FindFirstChild("WeaponArm", true)
				local wrist = model:FindFirstChild("WeaponWrist", true)
				local handle = wrist.Part1
				check(wrist.Part0 == shoulder.Part1, config.Name .. ": weapon on the arm")
				check(
					handle:FindFirstChildOfClass("WeldConstraint") == nil,
					config.Name .. ": no weld to Body"
				)
				local fist = body.CFrame * CFrame.new(body.Size.X / 2 + 0.25, -0.4 * body.Size.Y, 0)
				sameFrame(s, handle.CFrame, fist * grip:Inverse(), config.Name .. " placed as before")
				sameFrame(s, driven(wrist, CFrame.new()), handle.CFrame, config.Name .. " weapon at rest")
				for _, name in ipairs(s.weapons.BUILT_IN_PARTS) do
					check(model:FindFirstChild(name) == nil, config.Name .. ": built-in weapon removed")
				end

				-- As the client derives it.
				local blade = wrist.C1:VectorToObjectSpace(Vector3.new(0, 0, -1))
				local rest = s.cue.Elevation(blade.Y, blade.Z)
				local short = s.defs.byId[itemId].weaponType == "dagger" or SHORT[itemId]
				near(
					rest,
					if spear then 20 elseif short then 25 else 70,
					1e-2,
					config.Name .. ": rest elevation"
				)
				for step = 0, 80 do
					local t = step * 0.01
					local a, b = s.cue.SampleArm(style, t, WINDUP, rest)
					local arm = driven(shoulder, rotation(s, a))
					local weapon = arm * wrist.C0 * rotation(s, b) * wrist.C1:Inverse()
					local hand = (shoulder.Part1.CFrame:Inverse() * fist).Position
					local held = weapon * grip.Position
					check(
						(held - arm * hand).Magnitude < 1e-3,
						config.Name .. ": grip point stays in the fist at " .. t
					)
					local direction =
						body.CFrame:VectorToObjectSpace(weapon:VectorToWorldSpace(Vector3.new(0, 0, -1)))
					local expected = math.rad(rest + a + b)
					near(direction.Y, math.sin(expected), 1e-3, config.Name .. ": blade height at " .. t)
					near(direction.Z, -math.cos(expected), 1e-3, config.Name .. ": blade depth at " .. t)
				end
			end
		end,
	},
	{
		name = "armswing: the FireImp swings the shiv on the arm joints",
		run = function(s)
			local model = build(s, "FireImp")
			check(model:FindFirstChild("Dagger") ~= nil, "built-in weapon of the factory")
			local style, itemId = attach(s, model, { Template = "FireImp", Name = "Fire Imp" })
			check(style == "swing" and itemId == "DaggerGoblinShiv", "swings the shiv")
			local shoulder = model:FindFirstChild("WeaponArm", true)
			local wrist = model:FindFirstChild("WeaponWrist", true)
			check(shoulder ~= nil and shoulder:IsA("Motor6D"), "WeaponArm")
			check(wrist ~= nil and wrist:IsA("Motor6D") and wrist.Part0 == shoulder.Part1, "WeaponWrist")
			check(model:FindFirstChild("Dagger") == nil, "built-in weapon replaced")
		end,
	},
	{
		name = "armswing: a figure holds a spear level, other weapons and player grips are unchanged",
		run = function(s)
			local CFrame, Instance = s.roblox.CFrame, s.roblox.Instance
			local server = s.read(SERVER)
			local source = slice(server, "local function gripRotation(", "\nlocal function prototypeGrip(")
				.. slice(server, "local function attachFigureWeapon(", "\nend\n")
			local function held(itemId: string): (any, any)
				local model = Instance.new("Model")
				local hand = Instance.new("Part")
				hand.Name = "RightHand"
				hand.CFrame = CFrame.new(1, 2, 3)
				hand.Parent = model
				local anchor = Instance.new("Attachment")
				anchor.Name = "RightGripAttachment"
				anchor.CFrame = rotation(s, -90)
				anchor.Parent = hand
				local run = s.load(source .. "end\nreturn attachFigureWeapon", {
					Instance = Instance,
					CFrame = CFrame,
					WeaponGrips = s.grips,
					WeaponDefs = s.defs,
					EnemyWeapons = {
						pick = function()
							return itemId
						end,
					},
					warn = function() end,
					buildEnemyWeapon = function(holder: any): (any, any)
						local handle = Instance.new("Part")
						handle.Name = "Handle"
						handle.Parent = holder
						return handle, gripFor(s, itemId)
					end,
				})
				run(model, { Template = "OrcRaider" }, s.roblox.Vector3.new(0, 0, 0))
				local handle = model:FindFirstChild("Handle", true)
				local joint = handle:FindFirstChild("RightGrip")
				sameFrame(
					s,
					handle.CFrame,
					hand.CFrame * anchor.CFrame * joint.C1:Inverse(),
					itemId .. " placed"
				)
				return joint.C1, gripFor(s, itemId)
			end
			for _, itemId in ipairs({ "SpearOrc", "SpearDwarf", "SpearElf" }) do
				local grip, player = held(itemId)
				sameFrame(s, grip, CFrame.new(0, 0, 1) * rotation(s, -100), itemId .. " level")
				sameFrame(s, player, CFrame.new(0, 0, 2) * rotation(s, -20), itemId .. " player grip")
			end
			for _, itemId in ipairs({ "DaggerOrc", "HammerOrcMaul" }) do
				local grip, player = held(itemId)
				sameFrame(s, grip, player, itemId .. " unchanged")
			end
		end,
	},
	{
		name = "armswing: a bandit captain figure holds the boss mace, a bandit figure a weapon of its spawn",
		run = function(s)
			local server = s.read(SERVER)
			local source = slice(server, "local function gripRotation(", "\nlocal function prototypeGrip(")
				.. slice(server, "local function attachFigureWeapon(", "\nend\n")
			local function held(config: any, x: number): string
				local model, used = s.roblox.Instance.new("Model"), ""
				local hand = s.roblox.Instance.new("Part")
				hand.Name = "RightHand"
				hand.Parent = model
				local anchor = s.roblox.Instance.new("Attachment")
				anchor.Name = "RightGripAttachment"
				anchor.Parent = hand
				s.load(source .. "end\nreturn attachFigureWeapon", {
					Instance = s.roblox.Instance,
					CFrame = s.roblox.CFrame,
					WeaponGrips = s.grips,
					WeaponDefs = s.defs,
					EnemyWeapons = s.weapons,
					warn = error,
					buildEnemyWeapon = function(holder: any, itemId: string): (any, any)
						used = itemId
						local handle = s.roblox.Instance.new("Part")
						handle.Name = "Handle"
						handle.Parent = holder
						return handle, gripFor(s, itemId)
					end,
				})(model, config, s.roblox.Vector3.new(x, 0, 5))
				check(model:FindFirstChild("RightGrip", true), "welded to the hand")
				return used
			end
			for x = 0, 200, 10 do
				local captain = { Template = "Bandit", Name = "Bandit Captain", Boss = true }
				check(held(captain, x) == "HammerBanditMace", "captain at " .. x)
				local bandit = held({ Template = "Bandit", Name = "Bandit" }, x)
				check(table.find(s.weapons.BY_TEMPLATE.Bandit, bandit), "bandit at " .. x)
			end
		end,
	},
	{
		name = "armswing: the giants hold the weapon in the right Claw or Arm, welded to Body, without a swing",
		run = function(s)
			for _, giant in ipairs(GIANTS) do
				local label = giant.Template
				local model = build(s, label)
				local body = model:FindFirstChild("Body")
				local handPart = rightPart(model, body, giant.part)
				local center = body.CFrame:PointToObjectSpace(handPart.CFrame.Position)
				local hand = s.weapons.HAND_BY_TEMPLATE[label]
				near(hand.x, center.X, 1e-4, label .. ": table x")
				near(hand.y, center.Y, 1e-4, label .. ": table y")
				near(hand.z, center.Z, 1e-4, label .. ": table z")

				local style, itemId, grip = attach(s, model, giant)
				check(style == nil, label .. ": no swing style")
				check(itemId == giant.item, label .. ": holds " .. giant.item)
				check(model:FindFirstChild("WeaponArm", true) == nil, label .. ": no arm joint")
				check(model:FindFirstChild("WeaponWrist", true) == nil, label .. ": no wrist joint")

				local handle = model:FindFirstChild("Handle", true)
				local held = handle.CFrame * grip.Position
				check(
					(held - handPart.CFrame.Position).Magnitude < 1e-3,
					label .. ": grip point in the hand centre"
				)
				local humanoidFist = body.CFrame
					* s.roblox.Vector3.new(body.Size.X / 2 + 0.25, -0.4 * body.Size.Y, 0)
				check(
					(humanoidFist - handPart.CFrame.Position).Magnitude > handPart.Size.X / 2,
					label .. ": the humanoid fist would miss the hand"
				)
				local weld = handle:FindFirstChildOfClass("WeldConstraint")
				check(
					weld ~= nil and weld.Part0 == body and weld.Part1 == handle,
					label .. ": welded to Body"
				)
			end
		end,
	},
	{
		name = "armswing: a failed build keeps the part weapon; a model without WeaponArm keeps the weld to Body",
		run = function(s)
			local model = build(s, "Goblin")
			check(attach(s, model, CONFIGS[1], true) == nil, "no style")
			check(model:FindFirstChild("Dagger") ~= nil, "part weapon kept")
			check(model:FindFirstChild("WeaponWrist", true) == nil, "no wrist left behind")

			model = build(s, "Goblin")
			model:FindFirstChild("WeaponArm", true):Destroy()
			check(attach(s, model, CONFIGS[1]) == nil, "no style without the arm joint")
			local handle = model:FindFirstChild("Handle", true)
			local weld = handle:FindFirstChildOfClass("WeldConstraint")
			check(weld.Part0 == model:FindFirstChild("Body") and weld.Part1 == handle, "welded to Body")
		end,
	},
	{
		name = "armswing: swing goes from overhead to level at the moment of the damage",
		run = function(s)
			local rest = 70
			local a, b = s.cue.SampleArm("swing", WINDUP * s.cue.DrawFraction, WINDUP, rest)
			near(a, 150, 1e-6, "hand overhead")
			local elevation = rest + a + b
			check(elevation > 120 and elevation <= 180, "blade behind the hand")
			for _, t in ipairs({ HIT, HIT + 0.06, HIT + s.cue.Strike - 1e-6 }) do
				a, b = s.cue.SampleArm("swing", t, WINDUP, rest)
				near(a, 60, 1e-2, "shoulder at the hit and in the hold")
				near(rest + a + b, 0, 1e-2, "blade level at the hit and in the hold")
			end
			local previous = math.huge
			for step = 0, 20 do
				local t = WINDUP * (s.cue.DrawFraction + (1 - s.cue.DrawFraction) * step / 20)
				a, b = s.cue.SampleArm("swing", t, WINDUP, rest)
				check(rest + a + b < previous + 1e-9, "the blade only comes down in the strike")
				previous = rest + a + b
			end
		end,
	},
	{
		name = "armswing: thrust keeps the blade level from the draw to the end of the hold",
		run = function(s)
			local rest = 20
			local drawEnd = WINDUP * s.cue.DrawFraction
			local a = s.cue.SampleArm("thrust", drawEnd, WINDUP, rest)
			near(a, -40, 1e-6, "arm drawn back")
			a = s.cue.SampleArm("thrust", HIT, WINDUP, rest)
			near(a, 70, 1e-6, "arm forward at the hit")
			for step = 0, 20 do
				local t = drawEnd + (HIT + s.cue.Strike - drawEnd) * step / 20
				local shoulder, wrist = s.cue.SampleArm("thrust", t, WINDUP, rest)
				near(rest + shoulder + wrist, 0, 1e-6, "level at " .. t)
			end
		end,
	},
	{
		name = "armswing: built-in part weapons use the shoulder only and end pointing forward",
		run = function(s)
			for _, entry in ipairs({
				{ "Goblin", "Dagger" },
				{ "Bandit", "SwordBlade" },
				{ "Skeleton", "SwordBlade" },
			}) do
				local model = build(s, entry[1])
				local body = model:FindFirstChild("Body")
				local blade = model:FindFirstChild(entry[2])
				local motor = model:FindFirstChild("WeaponArm", true)
				local offset = motor.Part1.CFrame:ToObjectSpace(blade.CFrame)
				local function elevationAt(t: number): number
					local a, b = s.cue.SampleArm("builtin", t, WINDUP, 0)
					check(b == 0, "no wrist angle")
					local frame = driven(motor, rotation(s, a)) * offset
					local up =
						body.CFrame:VectorToObjectSpace(frame:VectorToWorldSpace(s.roblox.Vector3.yAxis))
					return s.cue.Elevation(up.Y, up.Z)
				end
				local rest = elevationAt(0)
				check(rest > 100 and rest < 115, entry[2] .. " rests tilted back: " .. rest)
				check(elevationAt(WINDUP * s.cue.DrawFraction) > rest + 30, entry[2] .. " is drawn back")
				local hit = elevationAt(HIT)
				check(hit > 45 and hit < 70, entry[2] .. " points forward at the hit: " .. hit)
			end
		end,
	},
	{
		name = "armswing: zero at rest and for bad input; continuous; the return ends with the body cue",
		run = function(s)
			for _, style in ipairs({ "swing", "thrust", "builtin" }) do
				for _, w in ipairs({ 0.3, 0.35, 0.6 }) do
					local total = s.cue.Duration(w)
					for _, t in ipairs({ -1, 0, total, total + 1, 0 / 0, math.huge }) do
						local a, b = s.cue.SampleArm(style, t, w, 70)
						check(a == 0 and b == 0, style .. " at rest outside the attack")
					end
					local lastA, lastB = 0, 0
					for step = 1, math.ceil(total * 1000) + 5 do
						local a, b = s.cue.SampleArm(style, step / 1000, w, 70)
						check(a == a and b == b, "finite")
						check(
							math.abs(a - lastA) < 5 and math.abs(b - lastB) < 5,
							style .. " jumps at " .. step
						)
						lastA, lastB = a, b
					end
				end
			end
			local bad: { { any } } = { { "dance", 70 }, { 5, 70 }, { "swing", 0 / 0 } }
			for _, args in ipairs(bad) do
				local a, b = s.cue.SampleArm(args[1], 0.2, WINDUP, args[2])
				check(a == 0 and b == 0, "unknown style or bad rest elevation")
			end
			local none = s.cue.SampleArm(nil, 0.2, WINDUP, 70)
			check(none == 0, "nil style")
		end,
	},
	{
		name = "armswing client: one write per motor and frame, optional joints, reset (source pins)",
		run = function(s)
			local client = s.read(CLIENT)
			local step = slice(client, "local function stepBody(", "\nend\n")
			local reset = slice(client, "local function resetTransforms(", "\nend\n")
			for _, name in ipairs({ "armMotor", "wristMotor" }) do
				check(count(step, name .. ".Transform =") == 1, name .. ": one write in stepBody")
				check(count(reset, name .. ".Transform = CFrame.identity") == 1, name .. ": reset")
				check(count(client, name .. ".Transform =") == 2, name .. ": no other write")
			end
			check(count(step, "motor.Transform =") == 1, "one Root write")
			check(count(step, "resetTransforms(state)") == 1, "reset when culled")
			check(count(step, "health == nil or health > 0") == 1, "no arm swing after death")
			local untrack = slice(client, "local function untrack(", "\nend\n")
			check(count(untrack, "resetTransforms(state)") == 1, "reset on removal")
			local resolve = slice(client, "local function resolve(", "\nend\n")
			check(count(resolve, "resolveArmMotors(state)") == 1, "late joints are looked up again")
			check(count(client, "FireServer") == 0, "no remotes")
		end,
	},
}

return cases
