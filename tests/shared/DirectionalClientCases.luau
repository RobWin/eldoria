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
	-- One frame with this mouse movement.
	function world.move(x: number, y: number, seconds: number?)
		world.mouse = { X = x, Y = y }
		world.frame(seconds)
		world.mouse = { X = 0, Y = 0 }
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
		name = "directional swing: the clip starts at once, holds strictly before TrailOn and hits at the end of the wind-up",
		run = function(s)
			local D, driver = s.modules.DirectionalSwing, s.modules.MeleePoseDriver
			local windup = s.modules.DirectionalMeleeRules.WINDUP
			for _, direction in ipairs(s.modules.DirectionalMeleeRules.DIRECTIONS) do
				local markers = driver.markers(D.WEAPON_TYPE, D.STEPS[direction])
				local function at(t: number): number
					return D.warp(t, windup, markers)
				end
				eq(at(0), 0, direction .. " start")
				eq(at(0.03), 0.03, direction .. " normal speed")
				local strike = windup - markers.Hit + markers.TrailOn
				for _, t in ipairs({ 0.1, 0.3, strike - 0.002 }) do
					assert(at(t) < markers.TrailOn and at(t) > markers.TrailOn - 0.01, direction .. " holds")
				end
				assert(at(strike + 1e-6) >= markers.TrailOn, direction .. " strike")
				assert(math.abs(at(windup) - markers.Hit) < 1e-9, direction .. " hit")
				assert(math.abs(at(windup + 0.1) - markers.Hit - 0.1) < 1e-9, direction .. " follow-through")
				local last = 0
				for frame = 0, 90 do
					local now = at(frame / 60)
					assert(now >= last, direction .. " never runs back")
					last = now
				end
			end
			eq(D.warp(0.3, 0, { TrailOn = 0.07, Hit = 0.12 }), 0.3, "no wind-up: the clip as it is")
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
			local event, swing = D.observe(state, R.pack(5, "thrust", 101, 0.6), 101)
			eq(event, "start", "new sequence")
			eq(swing.direction, "thrust", "direction")
			eq(D.observe(state, nil, 101.56), nil, "inside the tolerance")
			D.observe(state, R.pack(6, "left", 102, 0.6), 102)
			eq(D.observe(state, nil, 102.54), "cancel", "just before the tolerance")
			D.observe(state, R.pack(7, "left", 103, 0.6), 103)
			eq(D.observe(state, nil, 103.7), nil, "landed")
			eq(D.observe(D.newState(nil), "7|up|1|1", 1), nil, "malformed")
		end,
	},
	{
		name = "direction input: nothing before start; a locked mouse gives the direction; the first frame after a relock is skipped",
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
			local moves: { { x: number, y: number, want: string } } = {
				{ x = -30, y = 0, want = "left" },
				{ x = 0, y = -60, want = "overhead" },
				{ x = 60, y = 0, want = "right" },
				{ x = 0, y = 60, want = "thrust" },
			}
			for _, move in ipairs(moves) do
				world.move(move.x, move.y, 0.2)
				eq(input.direction(), move.want, "mouse " .. move.want)
			end
			local function lost(label: string, lose: () -> (), regain: () -> ())
				lose()
				world.move(-90, 0)
				eq(input.direction(), nil, label .. ": no direction")
				regain()
				world.move(-90, 0)
				eq(input.direction(), "right", label .. ": forgotten, first frame skipped")
				world.move(-90, 0)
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
				world.input.last = s.roblox.Enum.UserInputType.Gamepad1
			end, function()
				world.input.last = s.roblox.Enum.UserInputType.MouseMovement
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
			world.frame()
			eq(input.direction(), "right", "a new character forgets it without a death")
			eq(world.input.MouseBehavior, nil, "MouseBehavior is left alone")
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
			world.move(-60, 0)
			eq(gui.Enabled, true, "sword")
			eq(#gui:GetChildren(), 4, "four marks")
			for _, mark in ipairs(gui:GetChildren()) do
				eq(mark.BackgroundTransparency == 0, mark.Name == "left", mark.Name)
			end
			input.setGuarding(true)
			world.frame()
			eq(gui.Enabled, true, "the sword guard has a direction")
			world.wearShield(character)
			world.frame()
			eq(gui.Enabled, false, "the shield has none")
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
			world.move(-60, 0)
			tool.Activated:Fire()
			eq(world.log(), "MeleeIntent left", "one argument")
			tool.Activated:Fire()
			world.frames(57) -- 0.95 s
			tool.Activated:Fire()
			eq(world.log(), "", "inside the swing time plus jitter: nothing, not even the legacy swing")
			world.frames(4)
			world.move(0, 60, 0.2)
			tool.Activated:Fire()
			eq(world.log(), "MeleeIntent thrust", "ready again")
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
			world.frames(26) -- 0.53 s
			eq(#world.sounds, 0, "silent wind-up")
			world.frames(2) -- 0.567 s
			eq(#world.sounds, 1, "strike")
			world.frames(3)
			character:SetAttribute(SWING, nil)
			assert(world.posed(character), "landed: goes on")
			world.frames(60)
			eq(world.posed(character), false, "ends by itself")
			eq(#world.sounds, 1, "one sound")

			swing()
			world.frames(12)
			character:SetAttribute(SWING, nil)
			eq(world.posed(character), false, "cancelled by the server")
			world.frames(60)
			eq(#world.sounds, 1, "no strike, no sound")
			swing()
			world.frames(12)
			character:SetAttribute(GUARD, "left")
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
			world.move(-60, 0, 0.2)
			world.move(0, 60, 0.2)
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
			eq(world.log(), "BlockIntent true right", "press")
			world.move(-60, 0, 0.03)
			world.move(0, -200, 0.03)
			eq(world.log(), "", "too early")
			world.frame(0.05)
			eq(world.log(), "BlockIntent true overhead", "only the last one")
			world.frame(0.2)
			eq(world.log(), "", "no repeat without a change")
			world.move(0, 200, 0.2)
			eq(world.log(), "BlockIntent true thrust", "later change at once")
			world.move(0, -500, 0.02)
			world.move(0, 900, 0.02)
			world.frame(0.2)
			eq(world.log(), "", "there and back inside the interval")
			press(false)
			eq(world.log(), "BlockIntent false", "release carries nothing")
			eq(world.runService.Heartbeat:connectionCount(), 0, "no watch while released")
			world.input.alt = true
			world.frame()
			press(true)
			eq(world.log(), "BlockIntent true", "free cursor: the server keeps the last direction")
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
				world.move(-60, 0, 0.02) -- the frame after the press may be the skipped one
				world.move(-60, 0, 0.02)
				eq(world.directionInput.direction(), "left", label .. ": changed")
				eq(world.log(), "BlockIntent true right", label .. ": waiting")
				drop()
				world.frame(0.02)
				eq(world.log(), "BlockIntent false", label .. ": lowered")
				world.frame(0.3)
				world.frame(0.3)
				eq(world.log(), "", label .. ": nothing after it")
				press(false)
				panel.Visible = false
				world.input.WindowFocused:Fire()
				world.input.alt = true -- forget the direction for the next round
				world.frame()
				world.input.alt = false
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
