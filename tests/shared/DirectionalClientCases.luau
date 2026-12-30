--!strict
-- Directional melee prototype, client half: the pure DirectionalSwing, and the REAL DirectionInput, EldoriaCombat,
-- EldoriaBlock and MeleeAnimator in the fake client world of BowClientCases (Lune only: signals fire at once, nothing
-- replicates, no Studio run). Subject: the one of BowClientCases.
type Case = { name: string, run: (any) -> () }

local kit = (require("./BowClientCases") :: any).kit

local COMBAT = "src/client/EldoriaCombat.client.luau"
local BLOCK = "src/client/EldoriaBlock.client.luau"
local INPUT = "src/client/DirectionInput.luau"
local SWING, GUARD = "EldoriaDirSwing", "EldoriaGuardDir"

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function contains(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

-- World with the prototype open (unless `off`), its client modules and a living own character.
local function newWorld(s: any, off: boolean?): any
	local world = kit.newWorld(s)
	world.addRemotes({ "CombatSwing", "CombatResult", "BlockIntent" })
	if not off then
		world.addRemotes({ "MeleeIntent" })
	end
	world.loadScript("ShieldWatch", "src/client/ShieldWatch.luau")
	world.directionInput = world.loadScript("DirectionInput", INPUT)
	world.loadScript("MeleeAnimator", "src/client/MeleeAnimator.luau")
	-- Hold exactly these keys (names of Enum.KeyCode) from now on; no frame runs.
	function world.hold(names: { string })
		world.input.keys = {}
		for _, name in ipairs(names) do
			world.input.keys[s.roblox.Enum.KeyCode[name]] = true
		end
	end
	-- Hold the key of this direction (A left, D right, W middle, nil none) and run one frame.
	function world.aim(direction: string?, seconds: number?)
		local keys = { left = { "A" }, right = { "D" }, middle = { "W" } }
		world.hold(if direction then keys[direction] else {})
		world.frame(seconds)
	end
	function world.frames(count: number)
		for _ = 1, count do
			world.frame()
		end
	end
	-- Everything sent since the last call, with the arguments and their number.
	function world.log(): string
		local out = {}
		for _, call in ipairs(world.sent) do
			local parts = { call.name }
			for index = 1, call.args.n do
				table.insert(parts, tostring(call.args[index]))
			end
			table.insert(out, table.concat(parts, " "))
		end
		world.sent = {}
		return table.concat(out, ", ")
	end
	function world.result(payload: any)
		world.storage
			:FindFirstChild("SurvivorCoreRemotes")
			:FindFirstChild("CombatResult").OnClientEvent
			:Fire(payload)
	end
	function world.marker(): any
		return world.player:FindFirstChild("PlayerGui"):FindFirstChild("EldoriaMeleeDirection")
	end
	function world.wearShield(character: any)
		local folder = world.instance("Folder", "EldoriaArmor")
		folder.Parent = character
		local model = world.instance("Model", "Armor_offhand")
		model:SetAttribute("ItemId", next(s.modules.ShieldDefs.byId))
		model.Parent = folder
	end
	return world
end

local function fighting(s: any, itemId: string, off: boolean?): (any, any, any)
	local world = newWorld(s, off)
	world.run(COMBAT)
	local character = world.spawn(world.player)
	local tool = world.newTool(itemId)
	tool.Parent = character
	world.frame()
	return world, character, tool
end

local function blocking(s: any, off: boolean?): (any, any, (boolean) -> ())
	local world = newWorld(s, off)
	world.run(BLOCK)
	local character = world.spawn(world.player)
	return world,
		character,
		function(down: boolean)
			local event = if down then world.input.InputBegan else world.input.InputEnded
			event:Fire({ UserInputType = s.roblox.Enum.UserInputType.MouseButton2 }, false)
		end
end

local cases: { Case } = {
	{
		name = "directional swing: every direction has a clip of its own that runs 1:1 with the time since the click",
		run = function(s)
			local D, driver = s.modules.DirectionalSwing, s.modules.MeleePoseDriver
			local seen = {}
			for _, direction in ipairs(s.modules.DirectionalMeleeRules.DIRECTIONS) do
				local step = D.stepFor(direction, "sword")
				assert(step and not seen[step], direction .. " shares no clip")
				seen[step] = true
				eq(
					driver.markers(D.WEAPON_TYPE, step).Hit,
					s.modules.DirectionalMeleeRules.WINDUP,
					direction .. " hits at the end of the wind-up"
				)
			end
			eq((D :: any).warp, nil, "no time warp")
			eq(D.stepFor("middle", "sword"), D.STEPS.overhead, "middle of a sword")
			eq(D.stepFor("middle", "spear"), D.STEPS.thrust, "middle of a spear")
			eq(D.stepFor("front", "sword"), nil, "front is no attack")
			local world, character, tool = fighting(s, "IronSword")
			world.aim("middle")
			tool.Activated:Fire()
			local previous =
				character:FindFirstChild("RightUpperArm"):FindFirstChild("RightShoulder").Transform
			for frame = 1, 28 do -- until the strike at 0.48 s
				world.frame()
				local now =
					character:FindFirstChild("RightUpperArm"):FindFirstChild("RightShoulder").Transform
				assert(now ~= previous, "still in frame " .. frame)
				previous = now
			end
		end,
	},
	{
		name = "directional combat: a click for middle with a worn shield plays the shield clip, without one the normal clip",
		run = function(s)
			local D, driver = s.modules.DirectionalSwing, s.modules.MeleePoseDriver
			local CFrame = s.roblox.CFrame
			for _, shielded in ipairs({ true, false }) do
				local world, character, tool = fighting(s, "IronSword")
				if shielded then
					world.wearShield(character)
				end
				world.aim("middle")
				tool.Activated:Fire()
				eq(world.log(), "MeleeIntent middle", "sent")
				world.frames(24)
				local step = D.STEPS.overhead
				local variant = if shielded then driver.SHIELD else nil
				local checked = 0
				for _, sample in ipairs(driver.evaluate(D.WEAPON_TYPE, step, 24 / 60, variant)) do
					if sample.part == "RightLowerArm" then
						local shown =
							character:FindFirstChild("RightLowerArm"):FindFirstChild("RightElbow").Transform
						local wanted = CFrame.fromEulerAnglesYXZ(math.rad(sample.rx), 0, 0)
						local _, turn = (wanted:Inverse() * shown):ToAxisAngle()
						assert(
							math.abs(turn) < math.rad(0.2),
							"elbow of the clip, shield " .. tostring(shielded)
						)
						checked += 1
					end
				end
				eq(checked, 1, "elbow keyed")
			end
		end,
	},
	{
		name = "directional swing: the attribute starts each sequence once; gone early = cancel, gone at the end = landed",
		run = function(s)
			local D, R = s.modules.DirectionalSwing, s.modules.DirectionalMeleeRules
			local state = D.newState(R.pack(4, "left", 100, 0.6))
			eq(D.observe(state, R.pack(4, "left", 100, 0.6), 100.1), nil, "already there at first sight")
			eq(D.observe(state, nil, 100.2), "cancel", "early")
			eq(D.observe(state, nil, 100.3), nil, "once")
			local event, swing = D.observe(state, R.pack(5, "middle", 101, 0.6), 101)
			eq(event, "start", "new sequence")
			eq(swing.direction, "middle", "direction")
			eq(D.observe(state, nil, 101.56), nil, "inside the tolerance")
			D.observe(state, R.pack(6, "left", 102, 0.6), 102)
			eq(D.observe(state, nil, 102.54), "cancel", "just before the tolerance")
			D.observe(state, R.pack(7, "left", 103, 0.6), 103)
			eq(D.observe(state, nil, 103.7), nil, "landed")
			eq(D.observe(D.newState(nil), "7|up|1|1", 1), nil, "malformed")
		end,
	},
	{
		name = "directional combat: gamepad and touch attack with the default direction, not while a panel is open",
		run = function(s)
			for _, device in ipairs({ "Gamepad", "Touch" }) do
				local world, _, tool = fighting(s, "IronSword")
				local panel = world.instance("Frame", "Panel")
				panel.Visible = true
				world.panels = { panel }
				world.controls.prefer(device)
				world.frame()
				tool.Activated:Fire()
				eq(world.log(), "", device .. ": open panel")
				panel.Visible = false
				tool.Activated:Fire()
				eq(world.log(), "MeleeIntent " .. "middle", device)
			end
		end,
	},
	{
		name = "direction input: nothing before start; WASD gives the direction while the cursor is locked, nothing otherwise",
		run = function(s)
			local world = newWorld(s)
			local input = world.directionInput
			eq(world.runService.RenderStepped:connectionCount(), 0, "no work on require")
			eq(#world.created, 0, "no marker on require")
			local character = world.spawn(world.player)
			input.start()
			input.start()
			eq(world.runService.RenderStepped:connectionCount(), 1, "one listener")
			eq(input.direction(), "right", "a direction at once")
			for _, want in ipairs({ "left", "middle", "right", "middle" }) do
				world.aim(want, 0.2)
				eq(input.direction(), want, "keys " .. want)
			end
			local function lost(label: string, lose: () -> (), regain: () -> ())
				lose()
				world.aim("left")
				eq(input.direction(), nil, label .. ": no direction")
				regain()
				world.aim("left")
				eq(input.direction(), "left", label .. ": back")
			end
			lost("alt", function()
				world.input.alt = true
			end, function()
				world.input.alt = false
			end)
			local panel = world.instance("Frame", "Panel")
			world.panels = { panel }
			lost("panel", function()
				panel.Visible = true
			end, function()
				panel.Visible = false
			end)
			lost("gamepad", function()
				world.controls.prefer("Gamepad")
			end, function()
				world.controls.prefer("KeyboardAndMouse")
			end)
			lost("focus", function()
				world.input.WindowFocusReleased:Fire()
				eq(input.direction(), nil, "at once")
			end, function()
				world.input.WindowFocused:Fire()
			end)
			lost("death", function()
				character:FindFirstChild("Humanoid").Health = 0
			end, function()
				world.spawn(world.player)
			end)
			world.spawn(world.player)
			world.aim(nil)
			eq(input.direction(), "right", "a new character: no key, right")
			eq(world.input.MouseBehavior, nil, "MouseBehavior is left alone")
		end,
	},
	{
		name = "gamepad and touch attacks have the first direction, none with a selected button or an open panel",
		run = function(s)
			local world = newWorld(s)
			local input = world.directionInput
			world.spawn(world.player)
			input.start()
			for _, device in ipairs({ "Gamepad", "Touch" }) do
				world.controls.prefer(device)
				eq(input.attackDirection(), "middle", device)
			end
			world.controls.prefer("Gamepad")
			world.controls.select({})
			eq(input.attackDirection(), nil, "selected button")
			world.controls.select(nil)
			eq(input.attackDirection(), "middle", "again")
			local panel = world.instance("Frame", "Panel")
			world.panels = { panel }
			panel.Visible = true
			eq(input.attackDirection(), nil, "panel")
		end,
	},
	{
		name = "direction marker: only with a one-handed sword and a locked mouse; hidden while blocking with a worn shield",
		run = function(s)
			local world = newWorld(s)
			local input = world.directionInput
			local character = world.spawn(world.player)
			input.start()
			local gui = world.marker()
			eq(gui.Enabled, false, "empty hand")
			local tool = world.newTool("IronSword")
			tool.Parent = character
			world.aim("left")
			eq(gui.Enabled, true, "sword")
			-- 600 pixels high: 0.11 of it is below the smallest radius.
			local function ring(radius: number, chosen: string)
				eq(#gui:GetChildren(), 3, "three marks")
				local sides: { [string]: { number } } =
					{ left = { -1, 0 }, right = { 1, 0 }, middle = { 0, -1 } }
				for _, mark in ipairs(gui:GetChildren()) do
					local label = mark.Name .. " at " .. radius
					local position, side = mark.Position, sides[mark.Name]
					eq(position.X.Scale, 0.5, label .. " centred")
					assert(math.abs(position.X.Offset - side[1] * radius) <= 1, label .. " x")
					assert(math.abs(position.Y.Offset - side[2] * radius) <= 1, label .. " y")
					local isChosen = mark.Name == chosen
					eq(mark.Size.X.Offset, if isChosen then 26 else 18, label .. " size")
					eq(#mark:GetChildren(), 4, label .. ": two arms with outline")
					for _, name in ipairs({ "Left", "Right" }) do
						local bar = mark:FindFirstChild(name)
						eq(bar.BackgroundTransparency, if isChosen then 0 else 0.65, label)
						eq(bar.BackgroundColor3.B < 0.5, isChosen, label .. ": gold only when chosen")
						assert(
							mark:FindFirstChild("Outline" .. name).ZIndex < bar.ZIndex,
							label .. " outline"
						)
					end
				end
			end
			ring(70, "left")
			world.workspace.CurrentCamera.ViewportSize = { X = 1920, Y = 1080 }
			world.frame()
			ring(118.8, "left")
			world.workspace.CurrentCamera.ViewportSize = { X = 3840, Y = 2160 }
			world.aim("right", 0.2)
			ring(130, "right")
			world.aim(nil, 0.2)
			input.setGuarding(true)
			world.frame()
			eq(gui.Enabled, true, "the sword guard has a direction")
			ring(130, "front") -- no mark is chosen
			world.aim("left")
			ring(130, "left")
			world.aim("middle")
			ring(130, "middle")
			world.hold({ "A", "D" })
			world.frame()
			ring(130, "front") -- A+D without W has no direction
			world.hold({ "A", "D", "W" })
			world.frame()
			ring(130, "middle")
			world.aim("left")
			world.wearShield(character)
			world.frame()
			eq(gui.Enabled, false, "the shield has none")
			character:SetAttribute("RaceId", "Orc")
			world.frame()
			eq(gui.Enabled, true, "the shield block of an Orc shows one")
			character:SetAttribute("EldoriaSneaking", true)
			world.frame()
			eq(gui.Enabled, false, "not while he sneaks")
			character:SetAttribute("EldoriaSneaking", nil)
			character:SetAttribute("RaceId", "Human")
			input.setGuarding(false)
			world.frame()
			eq(gui.Enabled, true, "an attack has one, with or without a shield")
			world.input.alt = true
			world.frame()
			eq(gui.Enabled, false, "free cursor")
			world.input.alt = false
			tool.Parent = nil
			world.newTool("StoneAxe").Parent = character
			world.frame()
			eq(gui.Enabled, false, "axe")
		end,
	},
	{
		name = "directional combat: without the remote the sword swings as before and nothing of the prototype runs",
		run = function(s)
			local world, character, tool = fighting(s, "IronSword", true)
			tool.Activated:Fire()
			world.frames(12)
			eq(world.log(), "CombatSwing", "legacy swing")
			eq(#world.sounds, 1, "sound with the send")
			eq(world.marker(), nil, "no marker")
			eq(world.runService.RenderStepped:connectionCount(), 0, "no sampler")
			eq(character:GetAttribute(SWING), nil, "no attribute")
		end,
	},
	{
		name = "directional combat: a sword click sends only the direction, never CombatSwing, and respects the swing time",
		run = function(s)
			local world, _, tool = fighting(s, "IronSword")
			world.aim("left")
			tool.Activated:Fire()
			eq(world.log(), "MeleeIntent left", "one argument")
			tool.Activated:Fire()
			world.frames(57) -- 0.95 s
			tool.Activated:Fire()
			eq(world.log(), "", "inside the swing time plus jitter: nothing, not even the legacy swing")
			world.frames(4)
			world.aim("middle", 0.2)
			tool.Activated:Fire()
			eq(world.log(), "MeleeIntent middle", "ready again")
			world.frames(70)
			world.input.alt = true
			world.frame()
			tool.Activated:Fire()
			world.frames(70)
			eq(world.log(), "", "free cursor: nothing")
			world.input.alt = false
			world.frame()
			tool.Parent = nil
			local greatsword = nil
			for itemId, item in pairs(s.modules.ItemData.Items) do
				if item.weaponType == "sword" and item.twoHanded == true then
					greatsword = itemId
				end
			end
			assert(greatsword, "a two-handed sword exists")
			for _, itemId in ipairs({ "StoneAxe", greatsword }) do
				local other = world.newTool(itemId)
				other.Parent = world.player.Character
				world.frames(80)
				other.Activated:Fire()
				world.frames(20)
				eq(world.log(), "CombatSwing", itemId .. " stays legacy")
				other.Parent = nil
			end
		end,
	},
	{
		name = "directional combat: the own spear throw blocks the sword intent; its swing time delays the next click",
		run = function(s)
			for _, result in ipairs({
				{ ok = true, source = "throw" },
				{ ok = false, source = "throw", reason = "not_thrown" },
			}) do
				local world, character, tool = fighting(s, "IronSword")
				character:SetAttribute("EldoriaThrowing", true)
				tool.Activated:Fire()
				world.frames(12)
				eq(world.log(), "", "during the throw: nothing")
				eq(#world.sounds, 0, "no sound either")
				world.result(result)
				character:SetAttribute("EldoriaThrowing", nil)
				world.frames(88) -- 1.47 s
				tool.Activated:Fire()
				eq(world.log(), "", "inside the 1.5 s of the throw")
				world.frames(8) -- 1.6 s
				tool.Activated:Fire()
				eq(world.log(), "MeleeIntent right", "ready again")
			end
			local world, character, tool = fighting(s, "IronSword")
			character:SetAttribute("EldoriaThrowing", true)
			world.result({ ok = false, source = "throw", reason = "no_weapon" })
			character:SetAttribute("EldoriaThrowing", nil)
			tool.Activated:Fire()
			eq(world.log(), "MeleeIntent right", "a refusal costs no swing time")
		end,
	},
	{
		name = "directional combat: the sound comes with the strike; an early cancel stops the swing, a landed one finishes",
		run = function(s)
			local world, character, tool = fighting(s, "IronSword")
			local rules = s.modules.DirectionalMeleeRules
			local sequence = 0
			local function swing()
				tool.Activated:Fire()
				sequence += 1
				character:SetAttribute(
					SWING,
					rules.pack(sequence, "right", world.workspace.GetServerTimeNow(), rules.WINDUP)
				)
			end
			swing()
			world.frames(6)
			assert(world.posed(character), "the wind-up shows at once")
			world.frames(22) -- 0.467 s
			eq(#world.sounds, 0, "silent wind-up")
			world.frames(2) -- 0.5 s
			eq(#world.sounds, 1, "strike")
			world.frames(6)
			character:SetAttribute(SWING, nil)
			assert(world.posed(character), "landed: goes on")
			world.frames(60)
			eq(world.posed(character), false, "ends by itself")
			eq(#world.sounds, 1, "one sound")

			swing()
			world.frames(12)
			character:SetAttribute(SWING, nil)
			local arm = character:FindFirstChild("RightUpperArm"):FindFirstChild("RightShoulder")
			local before = arm.Transform
			world.frame()
			local _, turn = (before:Inverse() * arm.Transform):ToAxisAngle()
			assert(world.posed(character) and turn > 0 and turn < math.rad(40), "fades, no snap")
			world.frames(6) -- 0.117 s
			eq(world.posed(character), false, "cancelled by the server")
			world.frames(60)
			eq(#world.sounds, 1, "no strike, no sound")
			swing()
			world.frames(12)
			character:SetAttribute(GUARD, "left")
			world.frames(7)
			eq(world.posed(character), false, "a raised sword guard ends it")
			world.frames(70)
			world.log()
			tool.Activated:Fire()
			eq(world.log(), "", "no attack behind the guard")
		end,
	},
	{
		name = "directional combat: a body without the pose joints still sends its intent and falls back to the slash",
		run = function(s)
			local world, character, tool = fighting(s, "IronSword")
			character:FindFirstChild("RightUpperArm").Parent = nil
			tool.Activated:Fire()
			eq(world.log(), "MeleeIntent right", "sent")
			assert(tool:FindFirstChild("toolanim"), "default slash")
			tool.Activated:Fire()
			eq(world.log(), "", "the swing time counts")
		end,
	},
	{
		name = "directional block: without the remote exactly one argument and no repeat",
		run = function(s)
			local world, _, press = blocking(s, true)
			press(true)
			world.aim("left", 0.2)
			world.aim("middle", 0.2)
			press(false)
			eq(world.log(), "BlockIntent true, BlockIntent false", "as before")
			eq(world.marker(), nil, "no marker")
		end,
	},
	{
		name = "directional block: direction on press and on change, at most every 0.1 s, the last change always goes out",
		run = function(s)
			local world, _, press = blocking(s)
			press(true)
			eq(world.log(), "BlockIntent true front", "press without a key")
			world.aim("left", 0.03)
			world.aim("middle", 0.03)
			eq(world.log(), "", "too early")
			world.frame(0.05)
			eq(world.log(), "BlockIntent true middle", "only the last one")
			world.frame(0.2)
			eq(world.log(), "", "no repeat without a change")
			world.aim("right", 0.2)
			eq(world.log(), "BlockIntent true right", "later change at once")
			world.aim("left", 0.02)
			world.aim("right", 0.02)
			world.frame(0.2)
			eq(world.log(), "", "there and back inside the interval")
			press(false)
			eq(world.log(), "BlockIntent false", "release carries nothing")
			eq(world.runService.Heartbeat:connectionCount(), 0, "no watch while released")
			world.aim(nil, 0.2)
			press(true)
			eq(
				world.log(),
				"BlockIntent true front",
				"the last direction does not carry over to the next press"
			)
			press(false)
			world.aim("left", 0.02)
			world.log()
			press(true)
			eq(world.log(), "BlockIntent true left", "a key held at the press counts")
			press(false)
			world.log()
			world.input.alt = true
			world.frame()
			press(true)
			eq(world.log(), "BlockIntent true front", "free cursor: front, not the side of the key")
			eq(s.modules.DirectionalMeleeRules.MIN_GUARD_CHANGE_INTERVAL, 0.1, "same interval as the server")
		end,
	},
	{
		name = "directional block: release, focus loss, panel, death and respawn drop a waiting change",
		run = function(s)
			local world, character, press = blocking(s)
			local panel = world.instance("Frame", "Panel")
			world.panels = { panel }
			local function check(label: string, drop: () -> ())
				world.frame(0.3)
				press(true)
				world.aim("left", 0.02)
				world.aim("left", 0.02)
				eq(world.directionInput.direction(), "left", label .. ": changed")
				eq(world.log(), "BlockIntent true front", label .. ": waiting")
				drop()
				world.frame(0.02)
				eq(world.log(), "BlockIntent false", label .. ": lowered")
				world.frame(0.3)
				world.frame(0.3)
				eq(world.log(), "", label .. ": nothing after it")
				press(false)
				panel.Visible = false
				world.input.WindowFocused:Fire()
				world.aim(nil)
				world.frame()
			end
			check("release", function()
				press(false)
			end)
			check("focus", function()
				world.input.WindowFocusReleased:Fire()
			end)
			check("panel", function()
				panel.Visible = true
			end)
			check("respawn", function()
				character = world.spawn(world.player)
			end)
			check("death", function()
				local humanoid = character:FindFirstChild("Humanoid")
				humanoid.Health = 0
				humanoid.Died:Fire()
			end)
		end,
	},
	{
		name = "direction input: the whole key table for attack and guard, read at the call without a frame in between",
		run = function(s)
			local world = newWorld(s)
			local input = world.directionInput
			world.spawn(world.player)
			input.start()
			world.frame()
			-- { keys, attack, guard }
			local rows: { { any } } = {
				{ {}, "right", "front" },
				{ { "A" }, "left", "left" },
				{ { "D" }, "right", "right" },
				{ { "W" }, "middle", "middle" },
				{ { "W", "A" }, "left", "left" },
				{ { "W", "D" }, "right", "right" },
				{ { "A", "D" }, "right", "front" },
				{ { "A", "D", "W" }, "middle", "middle" },
				{ { "S" }, "right", "front" },
				{ { "S", "A" }, "left", "left" },
				{ { "S", "D" }, "right", "right" },
				{ { "S", "W" }, "middle", "middle" },
				{ { "S", "A", "D" }, "right", "front" },
			}
			input.setGuarding(true)
			for _, row in ipairs(rows) do
				local label = table.concat(row[1], "+")
				world.hold(row[1]) -- no frame: the keys count at once
				eq(input.attackDirection(), row[2], "attack " .. label)
				eq(input.direction(), row[2], "direction " .. label)
				eq(input.guardDirection(), row[3], "guard " .. label)
			end
			world.hold({ "A" })
			world.input.alt = true
			world.frame()
			eq(input.attackDirection(), nil, "free cursor: no attack")
			eq(input.guardDirection(), "front", "free cursor: the guard is front")
			world.input.alt = false
			input.setGuarding(false)
			eq(input.guardDirection(), nil, "not guarding")
		end,
	},
	{
		name = "direction input: a focused TextBox swallows the keys, attack right and guard front",
		run = function(s)
			local world = newWorld(s)
			local input = world.directionInput
			world.spawn(world.player)
			input.start()
			world.frame()
			input.setGuarding(true)
			world.hold({ "W", "A" })
			eq(input.attackDirection(), "left", "keys count without a text box")
			world.input.textBox = world.instance("TextBox", "Chat")
			eq(input.attackDirection(), "right", "attack with a text box")
			eq(input.direction(), "right", "direction with a text box")
			eq(input.guardDirection(), "front", "guard with a text box")
			world.input.textBox = nil
			eq(input.guardDirection(), "left", "keys count again")
		end,
	},
	{
		name = "directional combat: A and the click in the same frame send left; W overhead; no key right; S ignored",
		run = function(s)
			local rows: { { any } } = {
				{ { "A" }, "left" },
				{ { "D" }, "right" },
				{ { "W" }, "middle" },
				{ { "W", "A" }, "left" },
				{ { "A", "D" }, "right" },
				{ { "A", "D", "W" }, "middle" },
				{ { "S" }, "right" },
				{ {}, "right" },
			}
			for _, row in ipairs(rows) do
				local world, _, tool = fighting(s, "IronSword")
				world.hold(row[1]) -- after the last frame, before the click
				tool.Activated:Fire()
				eq(world.log(), "MeleeIntent " .. row[2], table.concat(row[1], "+"))
			end
			local world, _, tool = fighting(s, "IronSword")
			world.hold({ "A" })
			world.input.textBox = world.instance("TextBox", "Chat")
			tool.Activated:Fire()
			eq(world.log(), "MeleeIntent right", "text box: right")
		end,
	},
	{
		name = "directional block: a key at the press counts without a frame; releasing it guards front; Alt guards front",
		run = function(s)
			local world, _, press = blocking(s)
			world.hold({ "A" })
			press(true)
			eq(world.log(), "BlockIntent true left", "A at the press")
			world.hold({ "A", "D" })
			world.frame(0.2)
			eq(world.log(), "BlockIntent true front", "A+D without W: front")
			world.hold({ "A", "D", "W" })
			world.frame(0.2)
			eq(world.log(), "BlockIntent true middle", "A+D+W")
			world.hold({})
			world.frame(0.2)
			eq(world.log(), "BlockIntent true front", "key released: front")
			world.hold({ "D" })
			world.frame(0.2)
			eq(world.log(), "BlockIntent true right", "D")
			world.input.alt = true
			world.frame(0.2)
			eq(world.log(), "BlockIntent true front", "Alt frees the cursor: front, not the old side")
			world.input.alt = false
			press(false)
			eq(world.log(), "BlockIntent false", "release")
		end,
	},
	{
		name = "direction intent: stick and swipe thresholds, explicit directions are kept for a while and ignore bad input",
		run = function(s)
			local I = s.modules.DirectionIntent
			eq(I.stick(-0.9, 0), "left", "stick left")
			eq(I.stick(0.9, 0.1), "right", "stick right")
			eq(I.stick(0, 0.8), "middle", "stick up")
			eq(I.stick(0, -0.9), nil, "stick down")
			eq(I.stick(0.4, 0.4), nil, "inside the threshold")
			eq(I.stick(0.5, 0), nil, "exactly the threshold")
			eq(I.stick(0 / 0, 1), nil, "NaN")
			eq(I.swipe(-25, 3), "left", "swipe left")
			eq(I.swipe(30, -10), "right", "swipe right")
			eq(I.swipe(2, -40), "middle", "swipe up")
			eq(I.swipe(0, 40), "middle", "swipe down")
			eq(I.swipe(15, 15), nil, "inside 20 px")
			eq(I.swipe(math.huge, 0), nil, "inf")
			local sampler = I.new()
			eq(I.explicit(sampler, 0), nil, "nothing chosen")
			I.set(sampler, "left", 10)
			eq(I.explicit(sampler, 10.3), "left", "kept")
			eq(I.explicit(sampler, 10.5), nil, "gone after KEEP")
			I.reset(sampler)
			I.set(sampler, "up", 10)
			eq(I.explicit(sampler, 10.1), nil, "invalid direction")
			I.set(sampler, "right", 10, math.huge)
			eq(I.explicit(sampler, 9999), "right", "until cleared")
			I.clearExplicit(sampler)
			eq(I.explicit(sampler, 10), nil, "cleared")
			I.set(sampler, "middle", 10)
			I.reset(sampler)
			eq(I.explicit(sampler, 10), nil, "reset forgets it")
		end,
	},
	{
		name = "direction input: the left stick chooses the attack direction, kept briefly, no cursor lock needed; mouse unchanged",
		run = function(s)
			local world, _, tool = fighting(s, "IronSword")
			local input = world.directionInput
			world.controls.prefer("Gamepad")
			local function stick(x: number, y: number)
				world.controls.stick(x, y)
				world.frame(0.02)
			end
			world.frame()
			eq(input.attackDirection(), "middle", "no deflection: middle")
			stick(-0.9, 0)
			world.frames(3) -- frames without a cursor lock must not clear it
			eq(input.attackDirection(), "left", "left")
			tool.Activated:Fire()
			eq(world.log(), "MeleeIntent left", "sent")
			world.frame(0.3)
			world.frame(0.3)
			eq(input.attackDirection(), "left", "held still beyond KEEP")
			stick(0, 0)
			world.frame(0.3)
			eq(input.attackDirection(), "left", "kept shortly")
			world.frame(0.3)
			eq(input.attackDirection(), "middle", "back to the default")
			stick(0.2, 0.2)
			eq(input.attackDirection(), "middle", "inside the threshold chooses nothing")
			stick(0, 0.9)
			eq(input.attackDirection(), "middle", "up")
			stick(0.9, 0)
			eq(input.attackDirection(), "right", "right")
			input.setGuarding(true)
			eq(input.guardDirection(), "right", "guard follows the stick")
			stick(0, 0)
			world.frame(0.5)
			eq(input.guardDirection(), "front", "guard default is front")
			input.set("left", math.huge)
			world.frame(2)
			eq(input.guardDirection(), "left", "set without the lock")
			input.setGuarding(false)
			eq(input.guardDirection(), nil, "not guarding")
			eq(input.attackDirection(), "middle", "the guard end clears it")
			input.set("right")
			eq(input.attackDirection(), "right", "explicit set")
			world.input.WindowFocusReleased:Fire()
			world.frame()
			eq(input.attackDirection(), "middle", "focus loss forgets it")
			-- Mouse mode ignores the stick.
			world.input.WindowFocused:Fire()
			world.controls.prefer("KeyboardAndMouse")
			world.frame()
			world.frame()
			stick(-0.9, 0)
			eq(input.direction(), "right", "the stick does not move the keyboard aim")
			world.aim("left", 0.2)
			eq(input.attackDirection(), "left", "keys")
		end,
	},
	{
		name = "direction input: a stick on the second gamepad chooses the direction too",
		run = function(s)
			local world = fighting(s, "IronSword")
			world.controls.prefer("Gamepad")
			world.controls.stick(0, 0)
			world.controls.stick(-0.9, 0, "Gamepad2")
			world.frame()
			world.frame(0.5)
			eq(world.directionInput.attackDirection(), "left", "Gamepad2, held still")
		end,
	},
	{
		name = "directional client sources: the remote is never waited for, one click listener, the cursor keeps its owner",
		run = function(s)
			local combat, block, input = s.read(COMBAT), s.read(BLOCK), s.read(INPUT)
			for label: string, source: string in pairs({ combat = combat, block = block, input = input }) do
				assert(
					not contains(source, 'WaitForChild("MeleeIntent"'),
					label .. " never waits for MeleeIntent"
				)
				assert(not string.find(source, "MouseBehavior%s*="), label .. " never writes MouseBehavior")
			end
			for label: string, source: string in pairs({ combat = combat, block = block }) do
				assert(
					contains(source, 'remotes:FindFirstChild("MeleeIntent")'),
					label .. " asks at use time"
				)
			end
			eq(select(2, string.gsub(combat, "Activated:Connect", "")), 1, "one Activated listener")
			assert(not contains(combat, "MouseButton1"), "no second button listener")
			assert(not contains(input, "FireServer"), "the sampler sends nothing")
			local pure = s.read("src/shared/Eldoria/DirectionalSwing.luau")
			for _, needle in ipairs({ "GetService", "Instance.new", "os.clock", "task." }) do
				assert(not contains(pure, needle), "DirectionalSwing must not use " .. needle)
			end
		end,
	},
}

return cases
