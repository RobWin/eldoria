--!strict
-- Directional melee prototype, client half: the pure DirectionalSwing, and the REAL EldoriaCombat,
-- EldoriaBlock and MeleeAnimator in the fake client world of BowClientCases (Lune only: signals fire at once, nothing
-- replicates, no Studio run). Subject: the one of BowClientCases.
type Case = { name: string, run: (any) -> () }

local kit = (require("./BowClientCases") :: any).kit

local COMBAT = "src/client/EldoriaCombat.client.luau"
local BLOCK = "src/client/EldoriaBlock.client.luau"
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
	local animator = world.loadScript("MeleeAnimator", "src/client/MeleeAnimator.luau")
	-- Every directional clip that starts, as "direction elapsed".
	world.played = {}
	local play = animator.playDirectional
	function animator.playDirectional(self: any, tool: any, direction: any, elapsed: any, ...: any): any
		table.insert(world.played, string.format("%s %.2f", direction, elapsed))
		return play(self, tool, direction, elapsed, ...)
	end
	function world.clips(): string
		local text = table.concat(world.played, ", ")
		table.clear(world.played)
		return text
	end
	-- The server publishes an accepted swing of the own character that began `ago` seconds before now.
	local sequence = 0
	function world.serve(direction: string, ago: number?)
		sequence += 1
		local start = world.workspace.GetServerTimeNow() - (ago or 0)
		local R = s.modules.DirectionalMeleeRules
		world.player.Character:SetAttribute(SWING, R.pack(sequence, direction, start, R.WINDUP))
	end
	function world.unserve()
		world.player.Character:SetAttribute(SWING, nil)
	end
	-- Hold exactly these keys (names of Enum.KeyCode) from now on; no frame runs.
	function world.hold(names: { string })
		world.input.keys = {}
		for _, name in ipairs(names) do
			world.input.keys[s.roblox.Enum.KeyCode[name]] = true
		end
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
			world.serve("left") -- the overhead follows
			world.unserve()
			tool.Activated:Fire()
			eq(world.clips(), "middle 0.00", "overhead")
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
		name = "directional combat: the overhead with a worn shield plays the shield clip, without one the library cut",
		run = function(s)
			local D, driver = s.modules.DirectionalSwing, s.modules.MeleePoseDriver
			local CFrame = s.roblox.CFrame
			for _, shielded in ipairs({ true, false }) do
				local world, character, tool = fighting(s, "IronSword")
				if shielded then
					world.wearShield(character)
				end
				world.serve("left") -- the overhead follows
				world.unserve()
				tool.Activated:Fire()
				eq(world.log(), "MeleeIntent", "sent")
				world.frames(24)
				local step = D.STEPS.overhead
				local variant = if shielded then driver.SHIELD else driver.DIRECTIONAL_LIBRARY
				local checked = 0
				for _, sample in ipairs(driver.evaluate(D.WEAPON_TYPE, step, 24 / 60, variant)) do
					if sample.part == "RightLowerArm" then
						local shown =
							character:FindFirstChild("RightLowerArm"):FindFirstChild("RightElbow").Transform
						local function turned(pose: any): any
							return CFrame.fromEulerAnglesYXZ(
								math.rad(pose.rx),
								math.rad(pose.ry),
								math.rad(pose.rz)
							)
						end
						local wanted = turned(sample.from):Lerp(turned(sample.to), sample.alpha)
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
		name = "directional combat: gamepad and touch attack like the mouse, not while a panel is open",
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
				eq(world.log(), "MeleeIntent", device)
			end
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
			eq(world.clips(), "", "no directional clip")
			eq(world.runService.RenderStepped:connectionCount(), 0, "no gate")
			eq(character:GetAttribute(SWING), nil, "no attribute")
		end,
	},
	{
		name = "directional combat: a sword click sends an intent without arguments, never CombatSwing, and respects the swing time",
		run = function(s)
			local world, _, tool = fighting(s, "IronSword")
			tool.Activated:Fire()
			eq(world.log(), "MeleeIntent", "no argument")
			tool.Activated:Fire()
			world.frames(57) -- 0.95 s
			tool.Activated:Fire()
			eq(world.log(), "", "inside the swing time plus jitter: nothing, not even the legacy swing")
			world.frames(4)
			tool.Activated:Fire()
			eq(world.log(), "MeleeIntent", "ready again")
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
				eq(world.log(), "MeleeIntent", "ready again")
			end
			local world, character, tool = fighting(s, "IronSword")
			character:SetAttribute("EldoriaThrowing", true)
			world.result({ ok = false, source = "throw", reason = "no_weapon" })
			character:SetAttribute("EldoriaThrowing", nil)
			tool.Activated:Fire()
			eq(world.log(), "MeleeIntent", "a refusal costs no swing time")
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
			local driver = s.modules.MeleePoseDriver
			local strike = driver.markers("swordDirectional", 1, driver.DIRECTIONAL_LIBRARY).TrailOn
			assert(strike > 31 / 60 and strike < 33 / 60, "the library cut strikes at 0.533 s")
			world.frames(25) -- 0.517 s
			eq(#world.sounds, 0, "silent wind-up")
			world.frames(2) -- 0.55 s
			eq(#world.sounds, 1, "strike")
			world.frames(3) -- 0.6 s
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
			eq(world.log(), "MeleeIntent", "sent")
			assert(tool:FindFirstChild("toolanim"), "default slash")
			tool.Activated:Fire()
			eq(world.log(), "", "the swing time counts")
		end,
	},
	{
		name = "directional block: one boolean per press and release, never a direction, with and without the prototype",
		run = function(s)
			for _, off in ipairs({ true, false }) do
				local world, _, press = blocking(s, off)
				world.hold({ "A" })
				press(true)
				eq(world.log(), "BlockIntent true", "press with a key held")
				world.hold({ "W" })
				world.frame(0.2)
				eq(world.log(), "", "keys send nothing")
				press(false)
				eq(world.log(), "BlockIntent false", "release")
				eq(world.runService.Heartbeat:connectionCount(), 0, "no watch while released")
				eq(world.runService.RenderStepped:connectionCount(), 0, "nothing of the attack")
			end
		end,
	},
	{
		name = "directional block: focus loss, panel, death and respawn lower it once",
		run = function(s)
			local world, character, press = blocking(s)
			local panel = world.instance("Frame", "Panel")
			world.panels = { panel }
			local function check(label: string, drop: () -> ())
				world.frame(0.3)
				press(true)
				world.frame(0.02)
				eq(world.log(), "BlockIntent true", label .. ": raised")
				drop()
				world.frame(0.02)
				eq(world.log(), "BlockIntent false", label .. ": lowered")
				world.frame(0.3)
				eq(world.log(), "", label .. ": nothing after it")
				press(false)
				panel.Visible = false
				world.input.WindowFocused:Fire()
				world.frame()
			end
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
		name = "attack cycle on the client: right, left, overhead from the server's last swing; keys do not choose",
		run = function(s)
			local world, _, tool = fighting(s, "IronSword")
			local keys: { { string } } = { { "A" }, { "W" }, { "D" }, { "A", "W" }, {}, { "S" } }
			for index, want in ipairs({ "right", "left", "middle", "right", "left", "middle" }) do
				world.hold(keys[index])
				tool.Activated:Fire()
				eq(world.log(), "MeleeIntent", "sent " .. index)
				world.frames(3)
				world.serve(want, 0.02)
				world.frames(33)
				world.unserve()
				eq(world.clips(), want .. " 0.00", "one clip, no correction " .. index)
				world.frames(27)
			end
			tool.Activated:Fire()
			eq(world.clips(), "right 0.00", "seventh")
			world.frames(63)
			tool.Activated:Fire()
			eq(world.clips(), "right 0.00", "a swing the server never published does not count")
		end,
	},
	{
		name = "attack cycle on the client: the pause counts in server time from the earliest next swing; a new character starts at right",
		run = function(s)
			local R = s.modules.DirectionalMeleeRules
			local cooldown = s.modules.ItemData.Get("IronSword").weaponCooldown or 0.6
			local limit = R.nextSwingTime(0, cooldown) + R.CYCLE_PAUSE
			for _, row in ipairs({ { -0.02, "left" }, { 0.02, "right" } } :: { { any } }) do
				local world, _, tool = fighting(s, "IronSword")
				world.serve("right")
				world.unserve()
				world.frame(limit + row[1])
				tool.Activated:Fire()
				eq(world.clips(), row[2] .. " 0.00", string.format("%+.2f s", row[1]))
			end
			local world, _, tool = fighting(s, "IronSword")
			world.serve("right")
			world.unserve()
			tool.Parent = nil
			local character = world.spawn(world.player)
			tool.Parent = character
			world.frame()
			tool.Activated:Fire()
			eq(world.clips(), "right 0.00", "new character")
		end,
	},
	{
		name = "attack correction: another direction from the server replaces the clip once; one send, one sound, same swing time",
		run = function(s)
			for _, row in ipairs({ { 6, 0.05, "left 0.05" }, { 32, 0.5, "left 0.50" } } :: { { any } }) do
				local world, character, tool = fighting(s, "IronSword")
				tool.Activated:Fire()
				eq(world.clips(), "right 0.00", "predicted")
				world.frames(row[1])
				world.serve("left", row[2])
				eq(world.clips(), row[3], "corrected at the time already over")
				world.frame()
				assert(world.posed(character), "still swinging")
				character:SetAttribute(SWING, character:GetAttribute(SWING))
				eq(world.clips(), "", "once")
				world.frames(55 - row[1])
				eq(#world.sounds, 1, "one strike sound, frame " .. row[1])
				tool.Activated:Fire()
				eq(world.log(), "MeleeIntent", "sent once, still inside the swing time")
				world.frames(7)
				tool.Activated:Fire()
				eq(world.log(), "MeleeIntent", "the correction did not lengthen it")
				eq(world.clips(), "middle 0.00", "and the cycle goes on from the server's swing")
			end
		end,
	},
	{
		name = "attack correction: not behind a guard or lock, without the Tool, for a fading swing or without an own one",
		run = function(s)
			local ways: { [string]: (any, any, any) -> () } = {
				guard = function(_, character)
					character:SetAttribute(GUARD, "front")
				end,
				lock = function(world, character)
					character:SetAttribute("EldoriaActionLockUntil", world.workspace.GetServerTimeNow() + 1)
				end,
				tool = function(_, _, tool)
					tool.Parent = nil
				end,
				fading = function(world)
					world.serve("right")
					world.unserve()
				end,
			}
			for label, act in pairs(ways) do
				local world, character, tool = fighting(s, "IronSword")
				tool.Activated:Fire()
				world.frames(6)
				act(world, character, tool)
				world.clips()
				world.serve("left", 0.05)
				eq(world.clips(), "", label)
			end
			local world = fighting(s, "IronSword")
			world.serve("left", 0.05)
			eq(world.clips(), "", "no own swing runs")
		end,
	},
	{
		name = "attack gate: no attack with a free cursor, a panel, a selected button, dead or without focus, nor from the click that returns",
		run = function(s)
			for _, device in ipairs({ "KeyboardAndMouse", "Gamepad", "Touch" }) do
				local world, character, tool = fighting(s, "IronSword")
				world.controls.prefer(device)
				world.frame()
				local panel = world.instance("Frame", "Panel")
				panel.Visible = false
				world.panels = { panel }
				local humanoid = character:FindFirstChild("Humanoid")
				local function refused(label: string)
					tool.Activated:Fire()
					eq(world.log(), "", device .. ": " .. label)
				end
				world.input.WindowFocusReleased:Fire()
				refused("focus lost, at once")
				world.frame()
				refused("without focus")
				world.input.WindowFocused:Fire()
				refused("the click that brings the focus back")
				world.frame()
				panel.Visible = true
				refused("panel, at once")
				world.frame()
				refused("panel")
				panel.Visible = false
				if device == "KeyboardAndMouse" then
					refused("the click that closes the panel")
					world.frame()
					world.input.alt = true
					refused("free cursor")
					world.input.alt = false
				elseif device == "Gamepad" then
					world.controls.select({})
					refused("selected button")
					world.controls.select(nil)
				end
				world.frame()
				humanoid.Health = 0
				world.frame()
				refused("dead")
				humanoid.Health = 100
				world.frame()
				eq(world.clips(), "", device .. ": nothing was shown")
				tool.Activated:Fire()
				eq(world.log(), "MeleeIntent", device .. ": open again")
			end
		end,
	},
	{
		name = "directional client sources: the remote is never waited for, one click listener, the cursor keeps its owner",
		run = function(s)
			local combat, block = s.read(COMBAT), s.read(BLOCK)
			for label: string, source: string in pairs({ combat = combat, block = block }) do
				assert(
					not contains(source, 'WaitForChild("MeleeIntent"'),
					label .. " never waits for MeleeIntent"
				)
				assert(not string.find(source, "MouseBehavior%s*="), label .. " never writes MouseBehavior")
			end
			assert(contains(combat, 'remotes:FindFirstChild("MeleeIntent")'), "asks at use time")
			assert(not contains(block, 'MeleeIntent")'), "blocking does not ask")
			eq(select(2, string.gsub(combat, "Activated:Connect", "")), 1, "one Activated listener")
			assert(not contains(combat, "MouseButton1"), "no second button listener")
			local pure = s.read("src/shared/Eldoria/DirectionalSwing.luau")
			for _, needle in ipairs({ "GetService", "Instance.new", "os.clock", "task." }) do
				assert(not contains(pure, needle), "DirectionalSwing must not use " .. needle)
			end
		end,
	},
}

return cases
