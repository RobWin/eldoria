--!strict
-- The touch HUD: the pure rectangles (UiLayout.touchHud, touchMenu), the quest panel choice (QuestDefs.focus), the German
-- texts, and source guards of the scripts that place themselves with it. No device and no Studio run.
-- Subject: { layout = UiLayout, quests = QuestDefs, loc = Loc, map = InputMap, read, list }.
-- world = the subject of BowClientCases for the cases that run the real script in its fake client world.
type Case = { name: string, run: (any) -> () }

local kit = (require("./BowClientCases") :: any).kit

local HUD = "src/client/EldoriaTouchHud.client.luau"
local PHONES = { { 844, 390 }, { 750, 369 }, { 667, 375 }, { 640, 360 }, { 932, 430 }, { 568, 320 } }
local TABLETS = { { 1024, 768 }, { 1180, 820 } }
local TOP_BAR = 58 -- GuiService inset of the current Roblox top bar: default-inset GUIs start there
local COMPASS_WIDTH, COMPASS_BOTTOM = 520, 68 -- NavigationCompass

-- Only shown, never touched: may lie on the thumbstick zone (all but the mission card only below TOUCH_NARROW).
local DISPLAY: { [string]: boolean } = {
	mission = true,
	vitals = true,
	health = true,
	stamina = true,
	healingUse = true,
	spellName = true,
	air = true,
}

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function overlap(a: any, b: any): boolean
	return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

local function addUDim(env: any)
	env.UDim = env.UDim
		or {
			new = function(scale: number, offset: number): any
				return { Scale = scale, Offset = offset }
			end,
		}
end

-- The real HUD in the fake client world: touch mode, 844x390, a living character. hud.button(name), hud.menu(name).
local function newHud(s: any, melee: boolean?): (any, any)
	local world = kit.newWorld(s.world)
	local env = world.environment
	addUDim(env)
	env.task.spawn = function(fn: any, ...: any)
		fn(...)
	end
	local new = env.Instance.new
	env.Instance.new = function(class: string): any
		local inst = new(class)
		if class == "ScreenGui" then
			inst.AbsoluteSize = { X = 844, Y = 390 }
			inst.Enabled = true
		elseif inst.Visible == nil then
			inst.Visible = true
		end
		return inst
	end
	world.services.CollectionService.AddTag = function(_: any, inst: any)
		table.insert(world.panels, inst)
	end
	world.services.HttpService = {
		JSONDecode = function(_: any, raw: string): any
			assert(raw == "log", "bad JSON")
			return world.questLog
		end,
	}
	world.loadScript("HudIcons", "src/client/HudIcons.luau")
	world.loadScript("QuickHeal", "src/client/QuickHeal.luau")
	if melee then
		world.addRemotes({ "MeleeIntent" })
		world.loadScript("ShieldWatch", "src/client/ShieldWatch.luau")
		world.directionInput = world.loadScript("DirectionInput", "src/client/DirectionInput.luau")
	end
	world.spawn(world.player)
	world.controls.prefer("Touch")
	world.log = {}
	for _, action in ipairs({ "block", "sprint", "inventory", "quests", "quickHeal", "stance" }) do
		world.controls.module.on(action, function()
			table.insert(world.log, action .. "+")
		end, function(interrupted: boolean)
			table.insert(world.log, action .. if interrupted then "!" else "-")
		end)
	end
	function world.told(): string
		local text = table.concat(world.log, " ")
		world.log = {}
		return text
	end
	world.run(HUD)
	local playerGui = world.player:FindFirstChild("PlayerGui")
	local hud: any = { gui = playerGui:FindFirstChild("EldoriaTouchHud") }
	hud.menuGui = playerGui:FindFirstChild("EldoriaMenu")
	hud.list = hud.menuGui:FindFirstChild("MenuList")
	function hud.button(name: string): any
		return assert(hud.gui:FindFirstChild(name), name)
	end
	-- Counts Tool:Activate() of the attack button.
	function hud.equip(itemId: string): any
		local tool = world.newTool(itemId)
		tool.activations = 0
		tool.Activate = function()
			tool.activations += 1
		end
		tool.Parent = world.player.Character
		return tool
	end
	return hud, world
end

-- The real stamina bar in the fake client world: mouse and keyboard, 844x390, full energy. Time is a fake clock.
local function newSprint(s: any): (any, any, any)
	local world = kit.newWorld(s.world)
	local env = world.environment
	addUDim(env)
	local now = 0
	env.os = {
		clock = function(): number
			return now
		end,
	}
	local new = env.Instance.new
	env.Instance.new = function(class: string): any
		local inst = new(class)
		if class == "ScreenGui" then
			inst.AbsoluteSize = { X = 844, Y = 390 }
		elseif inst.Visible == nil then
			inst.Visible = true
		end
		return inst
	end
	world.addRemotes({ "SprintIntent" })
	world.loadScript("UiKit", "src/client/UiKit.luau")
	world.loadScript("HudIcons", "src/client/HudIcons.luau")
	world.spawn(world.player)
	world.controls.prefer("KeyboardAndMouse")
	world.player:SetAttribute("Energy", s.world.modules.SurvivorCoreAdapter.ENERGY_MAX)
	world.run("src/client/EldoriaSprint.client.luau")
	local gui = world.player:FindFirstChild("PlayerGui"):FindFirstChild("EldoriaSprint")
	local bar = gui:FindFirstChild("Energy")
	local function wait(seconds: number)
		now += seconds
		world.frame(seconds)
	end
	return world, bar, wait
end

-- One more client script of the bottom row in the fake world, mouse and keyboard, 844x390. Returns world and its GUI.
local function newRow(s: any, script: string, guiName: string, kitLoads: boolean): (any, any)
	local world = kit.newWorld(s.world)
	local env = world.environment
	addUDim(env)
	env.task.spawn = function(fn: any, ...: any)
		if kitLoads then
			fn(...)
		end
	end
	local new = env.Instance.new
	env.Instance.new = function(class: string): any
		local inst = new(class)
		if class == "ScreenGui" then
			inst.AbsoluteSize = { X = 844, Y = 390 }
		elseif inst.Visible == nil then
			inst.Visible = true
		end
		return inst
	end
	world.services.StarterGui = { SetCoreGuiEnabled = function() end }
	world.services.GuiService = world.controls.gui
	local remotes = world.instance("Folder", "HotbarRemotes")
	for _, name in ipairs({ "SelectSlot", "CycleSlot", "RequestState", "HotbarState" }) do
		world.instance("RemoteEvent", name).Parent = remotes
	end
	remotes.Parent = world.storage.Eldoria
	world.hotbarState = remotes:FindFirstChild("HotbarState")
	world.loadScript("UiKit", "src/client/UiKit.luau")
	world.loadScript("HudIcons", "src/client/HudIcons.luau")
	world.spawn(world.player)
	world.controls.prefer("KeyboardAndMouse")
	local humanoid = world.player.Character:FindFirstChild("Humanoid")
	humanoid.MaxHealth = 120
	humanoid.HealthChanged = s.world.fakes.newSignal()
	world.workspace.CurrentCamera.GetPropertyChangedSignal = s.world.fakes.newSignal
	world.run("src/client/" .. script .. ".client.luau")
	return world, world.player:FindFirstChild("PlayerGui"):FindFirstChild(guiName)
end

local function fillColor(bar: any): string
	return tostring(bar:FindFirstChild("Fill").BackgroundColor3)
end

-- Loads (or unloads) every atlas image below a GUI, as the engine reports it.
local function loadAtlas(gui: any, loaded: boolean)
	for _, inst in ipairs(gui:GetDescendants()) do
		if inst.ClassName == "ImageLabel" then
			inst.IsLoaded = loaded
		end
	end
end

local function tile(s: any, image: any): string
	for name, rect in pairs(s.world.modules.HudIconAtlas.RECTS) do
		if image.ImageRectOffset.X == rect.x and image.ImageRectOffset.Y == rect.y then
			return name
		end
	end
	return "none"
end

local cases: { Case } = {
	{
		name = "touch hud atlas: the drawn look stays until the image is loaded, then ring and icon replace it; not for the gamepad",
		run = function(s)
			local hud, world = newHud(s)
			local menu = hud.menuGui:FindFirstChild("Menu")
			local attack, heal = hud.button("attack"), hud.button("heal")
			local objective = hud.button("Objective")
			local function drawn(button: any): boolean
				local shown = button.TextTransparency ~= 1
				assert((button.BackgroundTransparency ~= 1) == shown, button.Name .. " background")
				assert(
					(button:FindFirstChildOfClass("UIStroke").Enabled ~= false) == shown,
					button.Name .. " border"
				)
				return shown
			end
			assert(drawn(attack) and drawn(heal) and drawn(menu), "not loaded")
			assert(attack:FindFirstChild("Icon").Visible, "drawn sword")
			loadAtlas(hud.gui, true)
			loadAtlas(hud.menuGui, true)
			for _, name in ipairs({ "attack", "bow", "block", "sprint", "dodge", "sneak", "special", "heal" }) do
				assert(not drawn(hud.button(name)), name)
			end
			assert(not drawn(menu) and not attack:FindFirstChild("Icon").Visible, "atlas")
			assert(objective:FindFirstChild("Goal").Position.X.Offset == 29, "room for the diamond")
			local count = heal:FindFirstChild("Count")
			assert(count.Visible and count.Text == "0", "the count stays readable")
			world.player:SetAttribute(
				s.world.modules.HealingUse.READY_ATTRIBUTE,
				world.workspace:GetServerTimeNow() + 7
			)
			local seconds: string = count.Text
			assert(seconds == "7 s" and count.Visible, "the cooldown too " .. seconds)
			world.controls.prefer("Gamepad")
			assert(menu.Visible and drawn(menu) and drawn(attack) and drawn(heal), "gamepad: as before")
			assert(not menu:FindFirstChild("AtlasRing").Visible and not count.Visible, "no atlas")
			assert(attack:FindFirstChild("Icon").Visible, "drawn sword again")
			assert(objective:FindFirstChild("Goal").Position.X.Offset == 8, "text back")
			world.controls.prefer("Touch")
			assert(not drawn(menu) and menu:FindFirstChild("AtlasRing").Visible, "touch again")
		end,
	},
	{
		name = "touch hud atlas: an active button gets the gold ring and the dark icon, bow and spear their own icons",
		run = function(s)
			local hud, world = newHud(s)
			local function look(name: string): string
				local button = hud.button(name)
				return tile(s, button:FindFirstChild("AtlasRing"))
					.. " "
					.. tile(s, button:FindFirstChild("AtlasIcon"))
			end
			assert(look("sprint") == "ring-normal icon-sprint", look("sprint"))
			hud.button("sprint").Activated:Fire()
			assert(look("sprint") == "ring-active icon-sprint-dark", look("sprint"))
			hud.button("sprint").Activated:Fire()
			assert(look("sprint") == "ring-normal icon-sprint", "off")
			world.player.Character:SetAttribute("EldoriaSneaking", true)
			assert(look("sneak") == "ring-active icon-sneak-dark", look("sneak"))
			assert(look("attack") == "ring-attack icon-attack", look("attack"))
			hud.equip("Shortbow")
			assert(look("bow") == "ring-attack icon-draw", look("bow"))
			hud.button("bow").Activated:Fire()
			assert(look("bow") == "ring-active icon-shoot-dark", look("bow"))
		end,
	},
	{
		name = "touch hud atlas: a pressed button dims ring and icon, every way a finger ends restores them",
		run = function(s)
			local hud, world = newHud(s)
			local Enum = world.environment.Enum
			loadAtlas(hud.gui, true)
			loadAtlas(hud.menuGui, true)
			local function finger(): any
				local changed = s.world.fakes.newSignal()
				local input: any =
					{ UserInputType = Enum.UserInputType.Touch, UserInputState = Enum.UserInputState.Begin }
				function input.GetPropertyChangedSignal(_: any, _key: string): any
					return changed
				end
				function input.set(state: any)
					input.UserInputState = state
					changed:Fire()
				end
				return input
			end
			local white = world.environment.Color3.new(1, 1, 1)
			local function dark(image: any): boolean
				return image.ImageColor3 ~= nil and image.ImageColor3 ~= white -- nil: never touched
			end
			local function dimmed(button: any): boolean
				local ring, icon = button:FindFirstChild("AtlasRing"), button:FindFirstChild("AtlasIcon")
				assert(dark(ring) == dark(icon), "ring and icon together")
				return dark(ring)
			end
			local menu = hud.menuGui:FindFirstChild("Menu")
			for _, button in ipairs({ hud.button("attack"), hud.button("dodge"), hud.button("heal"), menu }) do
				local touch = finger()
				button.InputBegan:Fire(touch)
				assert(dimmed(button), button.Name .. " pressed")
				touch.set(Enum.UserInputState.End)
				assert(not dimmed(button), button.Name .. " released")
				local slid = finger()
				button.InputBegan:Fire(slid)
				slid.set(Enum.UserInputState.Cancel)
				assert(not dimmed(button), button.Name .. " cancelled (finger slid off)")
				local other = finger()
				button.InputBegan:Fire(other)
				button.InputEnded:Fire(finger())
				assert(dimmed(button), button.Name .. ": another finger ends nothing")
				button.InputEnded:Fire(other)
				assert(not dimmed(button), button.Name .. " ended on the button")
			end
			local attack = hud.button("attack")
			attack.InputBegan:Fire(finger())
			attack.Visible = false
			assert(not dimmed(attack), "hidden")
			attack.Visible = true
			attack.InputBegan:Fire(finger())
			world.controls.prefer("Gamepad")
			assert(not dimmed(attack), "mode change")
			world.controls.prefer("Touch")
			assert(not dimmed(attack), "still clear")
			local sprint = hud.button("sprint")
			sprint.InputBegan:Fire(finger())
			assert(not dimmed(sprint), "buttons with a ring-active state keep their look")
		end,
	},
	{
		name = "touch hud atlas: a race change swaps the image and shows the drawn look until the new one is loaded",
		run = function(s)
			local atlas = s.world.modules.HudIconAtlas
			local hud, world = newHud(s)
			local block = hud.button("block")
			local ring = block:FindFirstChild("AtlasRing")
			assert(ring.Image == atlas.IMAGES.Human, "no race yet: human")
			loadAtlas(hud.gui, true)
			world.player:SetAttribute("EldoriaRace", "Orc")
			assert(ring.Image == atlas.imageFor("Orc"), "orc or its fallback")
			loadAtlas(hud.gui, false)
			assert(block.TextTransparency == 0 and block.BackgroundTransparency < 1, "loading: drawn look")
			loadAtlas(hud.gui, true)
			assert(block.TextTransparency == 1, "loaded")
		end,
	},
	{
		name = "touch hud atlas: heart, bolt and weapon ring only with touch; the item name stays",
		run = function(s)
			local world, gui = newRow(s, "EldoriaHealth", "EldoriaHealth", true)
			local heart = gui:FindFirstChild("HealthRow"):FindFirstChild("HeartIcon")
			local function solid(icon: any): boolean
				return icon:FindFirstChild("Frame").BackgroundTransparency ~= 1
			end
			loadAtlas(gui, true)
			assert(solid(heart) and not heart:FindFirstChild("AtlasIcon").Visible, "mouse: drawn heart")
			world.controls.prefer("Touch")
			assert(not solid(heart) and heart:FindFirstChild("AtlasIcon").Visible, "touch: atlas heart")
			world.controls.prefer("KeyboardAndMouse")
			assert(solid(heart) and not heart:FindFirstChild("AtlasIcon").Visible, "mouse again")

			local sprintWorld = newSprint(s)
			local sprintGui = sprintWorld.player:FindFirstChild("PlayerGui"):FindFirstChild("EldoriaSprint")
			local bolt = sprintGui:FindFirstChild("BoltIcon")
			loadAtlas(sprintGui, true)
			sprintWorld.controls.prefer("Touch")
			assert(bolt.Visible and not solid(bolt), "touch: atlas bolt")
			sprintWorld.controls.prefer("Gamepad")
			assert(not bolt.Visible and solid(bolt), "gamepad")

			local barWorld, barGui = newRow(s, "EldoriaHotbar", "EldoriaHotbar", true)
			local button = barGui:FindFirstChild("WeaponButton")
			loadAtlas(button, true)
			assert(button.BackgroundTransparency < 1, "mouse")
			barWorld.controls.prefer("Touch")
			local ring = button:FindFirstChild("AtlasRing")
			local name = button:FindFirstChild("ItemName")
			assert(
				ring.Visible and name.ClassName == "TextLabel" and name.Parent == button,
				"name is a child label"
			)
			assert(name.ZIndex > ring.ZIndex and name.Visible ~= false, "name above the ring")
			assert(button.Text == "" and name.Text == "Waffe", "name on the label, not on the button")
			assert(button.BackgroundTransparency == 1 and name.TextTransparency ~= 1, "name stays")
			assert(not button:FindFirstChild("AtlasIcon"), "ring only")
			barWorld.controls.prefer("KeyboardAndMouse")
			assert(button.BackgroundTransparency < 1 and not ring.Visible, "mouse again")
		end,
	},
	{
		name = "stamina bar: a mode or window change re-places, re-colours and keeps a full hidden bar hidden",
		run = function(s)
			local world, bar, wait = newSprint(s)
			assert(bar.Visible, "shown for a while after the first value")
			wait(30)
			assert(not bar.Visible, "full: hidden")
			local energy = fillColor(bar)
			world.controls.prefer("Touch")
			assert(bar.Visible, "touch: always shown")
			local rect = s.layout.touchHud(844, 390).stamina
			assert(
				bar.Position.X.Offset == rect.x + s.layout.TOUCH_ICON_COL and bar.Position.Y.Offset == rect.y,
				"touch place"
			)
			assert(fillColor(bar) ~= energy, "touch: blue")
			assert(bar:FindFirstChild("Value").Text == "100/100", "touch: amount")
			assert(not bar:FindFirstChild("Label").Visible, "touch: no word")
			world.controls.prefer("KeyboardAndMouse")
			assert(not bar.Visible, "back to the mouse: still hidden, not re-shown by the mode change")
			assert(fillColor(bar) == energy, "mouse colour again")
			assert(
				bar:FindFirstChild("Value").Text == "100%" and bar:FindFirstChild("Label").Visible,
				"mouse text"
			)
			assert(bar.Position.X.Offset == s.layout.HUD_LEFT + s.layout.ICON_COL, "mouse place")
			world.player:SetAttribute("Energy", 10)
			assert(bar.Visible, "an energy change shows it")
			local low = fillColor(bar)
			world.controls.prefer("Touch")
			assert(fillColor(bar) == low, "low stays red on touch")
			world.controls.prefer("KeyboardAndMouse")
			assert(fillColor(bar) == low, "and on the mouse")
		end,
	},
	{
		name = "touch vitals: the health bar moves into the slim panel with its maximum and back",
		run = function(s)
			local world, gui = newRow(s, "EldoriaHealth", "EldoriaHealth", true)
			local panel, row = gui:FindFirstChild("VitalsPanel"), gui:FindFirstChild("HealthRow")
			local bar = row:FindFirstChild("Health")
			local function text(): string
				return bar:FindFirstChild("Value").Text
			end
			assert(not panel.Visible and text() == "100", "mouse: as before " .. text())
			local width = bar.Size.X.Offset
			world.controls.prefer("Touch")
			local v = s.layout.touchHud(844, 390)
			assert(panel.Visible and panel.Size.Y.Offset == 34 and gui.DisplayOrder < 0, "panel behind")
			assert(panel.Position.Y.Offset + 34 == 390, "flush with the bottom")
			assert(row.Position.X.Offset == v.health.x and text() == "100/120", text())
			world.controls.prefer("Gamepad")
			assert(not panel.Visible and gui.DisplayOrder == 0, "gamepad")
			assert(text() == "100" and bar.Size.X.Offset == width, "as before")
			assert(bar.Position.X.Offset == s.layout.ICON_COL, "column")
		end,
	},
	{
		name = "touch weapon button: one button with the held item, a tap only cycles, no slots; gone with the mouse",
		run = function(s)
			local world, gui = newRow(s, "EldoriaHotbar", "EldoriaHotbar", false)
			local button, slots = gui:FindFirstChild("WeaponButton"), gui:FindFirstChild("Bar")
			assert(slots.Visible and not button.Visible, "mouse")
			world.controls.prefer("Touch")
			assert(button.Visible and not slots.Visible, "touch")
			assert(not gui:FindFirstChild("SelectedName").Visible, "the button names it")
			assert(button.Size.X.Offset == 44 and button.Size.Y.Offset == 44, "44 px")
			local function text(): string
				return button:FindFirstChild("ItemName").Text
			end
			assert(text() == "Waffe", "empty hand")
			local state = { size = 5, slots = { "IronSword", "", "", "", "" }, ids = {}, selected = 1 }
			world.hotbarState.OnClientEvent:Fire(state)
			assert(text() == "Iron\nSword", text())
			world.sent = {}
			world.controls.finger(button, true)
			world.controls.finger(button, false)
			assert(#world.sent == 1, "one intent per tap")
			assert(world.sent[1].name == "CycleSlot" and world.sent[1].args[1] == 1, "next")
			world.controls.prefer("KeyboardAndMouse")
			assert(slots.Visible and not button.Visible, "mouse again")
		end,
	},
	{
		name = "touch weapon button: the short name is the last two words",
		run = function(s)
			local short = s.layout.shortItemName
			assert(short("Dwarven Heavy Crossbow") == "Heavy\nCrossbow", "three")
			assert(short("Old Sword") == "Old\nSword" and short("Shortbow") == "Shortbow", "two and one")
			assert(short("") == "" and short(nil) == "", "none")
		end,
	},
	{
		name = "touch hud client: attack activates the held Tool, a ranged Tool swaps in the draw button",
		run = function(s)
			local hud, world = newHud(s)
			assert(hud.gui.Enabled, "shown")
			assert(world.player:FindFirstChild("PlayerGui").ScreenOrientation, "landscape")
			local attack, bow = hud.button("attack"), hud.button("bow")
			world.controls.finger(attack, true)
			world.controls.finger(attack, false)
			local sword = hud.equip("IronSword")
			world.controls.finger(attack, true)
			world.controls.finger(attack, false)
			assert(sword.activations == 1, "one swing per press")
			assert(not hud.button("special").Visible and not hud.button("nextSpell").Visible, "no staff")
			sword.Parent = nil
			local shortbow = hud.equip("Shortbow")
			assert(bow.Visible and not attack.Visible, "bow")
			local function label(): string
				return bow.Text
			end
			assert(label() == "Spannen", label())
			bow.Activated:Fire()
			assert(world.controls.module.isHeld("bowDraw") and label() == "Schuss", label())
			shortbow.Parent = nil
			assert(not world.controls.module.isHeld("bowDraw"), "putting it away ends the draw")
			assert(attack.Visible and not bow.Visible, "attack again")
		end,
	},
	{
		name = "touch hud client: sprint is a toggle, block a hold; sneak, death and a window end them",
		run = function(s)
			local hud, world = newHud(s)
			local input = world.controls.module
			local sprint, block, sneak = hud.button("sprint"), hud.button("block"), hud.button("sneak")
			local plain = sprint.BackgroundColor3
			sprint.Activated:Fire()
			assert(sprint.BackgroundColor3 ~= plain, "shows on")
			assert(world.told() == "sprint+", "on")
			sprint.Activated:Fire()
			assert(world.told() == "sprint-", "off")
			sprint.Activated:Fire()
			world.controls.finger(sneak, true)
			world.controls.finger(sneak, false)
			assert(not input.isHeld("sprint"), "sneaking ends the sprint")
			world.told()
			world.controls.finger(block, true)
			assert(input.isHeld("block"), "hold")
			world.controls.finger(block, false)
			assert(world.told() == "block+ block-", "let go")
			sprint.Activated:Fire()
			world.player.Character:FindFirstChild("Humanoid").Died:Fire()
			assert(world.told() == "sprint+ sprint!", "death")
			sprint.Activated:Fire()
			hud.menuGui:FindFirstChild("Menu").Activated:Fire()
			assert(world.told() == "sprint+ sprint!", "window")
			assert(not hud.gui.Enabled, "hidden behind the window")
		end,
	},
	{
		name = "touch hud client: the menu lists what exists here, opens it, closes with Back and stays for the gamepad",
		run = function(s)
			local hud, world = newHud(s)
			local menu, list = hud.menuGui:FindFirstChild("Menu"), hud.list
			assert(menu.Visible and menu.Selectable and not list.Visible, "button")
			menu.Activated:Fire()
			assert(list.Visible and not menu.Visible, "open")
			assert(list:FindFirstChild("quests").Visible, "quests")
			assert(not list:FindFirstChild("map").Visible, "no map in this place")
			assert(list:FindFirstChild("inventory").Text == "Inventar", "German")
			list:FindFirstChild("inventory").Activated:Fire()
			assert(world.told() == "inventory+ inventory-", "triggered")
			assert(not list.Visible and hud.gui.Enabled, "closed again")
			world.controls.prefer("Gamepad")
			assert(menu.Visible and not hud.gui.Enabled, "gamepad: only the menu button")
			world.controls.select(menu)
			assert(menu.Visible, "stays while it is selected")
			menu.Activated:Fire()
			world.controls.tap("ButtonB")
			assert(not list.Visible, "Back")
			menu.Activated:Fire()
			world.controls.prefer("KeyboardAndMouse")
			assert(not menu.Visible and not list.Visible, "mouse")
		end,
	},
	{
		name = "touch hud client: heal button and quest panel follow the attributes",
		run = function(s)
			local hud, world = newHud(s)
			hud.button("heal").Activated:Fire()
			assert(world.told() == "quickHeal+ quickHeal-", "heal")
			local objective = hud.button("Objective")
			assert(not objective.Visible, "no quest")
			world.questLog = { active = { torfestung = { p = { 1 } } } }
			world.player:SetAttribute("QuestLog", "log")
			assert(objective.Visible, "quest")
			local goal = objective:FindFirstChild("Goal").Text
			assert(goal == "Besiege die Banditen (1/4)", goal)
			world.player:SetAttribute("QuestLog", "broken")
			assert(not objective.Visible, "bad JSON")
		end,
	},
	{
		name = "touch hud: nothing overlaps or leaves the screen on phones and tablets in landscape",
		run = function(s)
			local L = s.layout
			local sizes = table.clone(PHONES)
			table.move(TABLETS, 1, #TABLETS, #sizes + 1, sizes)
			for _, size in ipairs(sizes) do
				local w, h = size[1], size[2]
				local at = w .. "x" .. h .. " "
				local rects: any = L.touchHud(w, h)
				rects.compass =
					{ x = (w - COMPASS_WIDTH) / 2, y = 14, w = COMPASS_WIDTH, h = COMPASS_BOTTOM - 14 }
				local mission = L.missionLayout(w, true, 0).banner
				rects.mission = { x = mission.x, y = mission.y + TOP_BAR, w = mission.w, h = mission.h }
				local names = {}
				for name, rect in pairs(rects) do
					table.insert(names, name)
					assert(rect.x >= 0 and rect.y >= 0, at .. name .. " left or top")
					assert(rect.x + rect.w <= w and rect.y + rect.h <= h, at .. name .. " right or bottom")
				end
				table.sort(names)
				for i, a in ipairs(names) do
					for j = i + 1, #names do
						local b = names[j]
						-- Touches pass through what is only shown.
						local shown = if a == "thumbstick" then b elseif b == "thumbstick" then a else ""
						local allowed = shown == "mission"
							or DISPLAY[shown] and w < L.TOUCH_NARROW
							or b == "vitals" and (a == "health" or a == "stamina") -- its bars
							-- The compass is 520 wide: at 568 px the Menu button lies on its end.
							or w < 2 * (44 + 8) + COMPASS_WIDTH and a == "compass" and b == "menu"
						assert(allowed or not overlap(rects[a], rects[b]), at .. a .. " and " .. b)
					end
				end
			end
		end,
	},
	{
		name = "touch hud: the Studio shop buttons and the run chip sit under the Menu button and stay off every control",
		run = function(s)
			for _, size in ipairs(PHONES) do
				local v = s.layout.touchHud(size[1], size[2])
				assert(not overlap(v.runChip, v.special) and not overlap(v.runChip, v.sneak), "chip")
				for _, name in ipairs({ "devShop", "devTools", "runChip" }) do
					assert(v[name], name)
					assert(
						not overlap(v[name], v.menu) and v[name].y >= v.menu.y + v.menu.h,
						name .. " below Menu"
					)
				end
				assert(not overlap(v.devShop, v.devTools) and not overlap(v.devTools, v.runChip), "apart")
				assert(not overlap(v.devShop, v.runChip) and not overlap(v.runChip, v.objective), "apart")
				assert(v.devShop.y >= COMPASS_BOTTOM, "below the compass")
			end
			local view = s.read("src/client/DevShopView.luau")
			assert(has(view, 'input.mode() == "touch"') and has(view, "options.input.onChanged(fit)"), "view")
			assert(has(s.read("src/client/EldoriaDevShop.client.luau"), "input = require("), "consumer")
			assert(has(s.read("src/client/EldoriaExpedition.client.luau"), ".runChip"), "chip")
		end,
	},
	{
		name = "touch hud: every button has at least 44 px; attack is the largest, up and left of the jump button",
		run = function(s)
			for _, size in ipairs({ PHONES[1], PHONES[3], PHONES[6], TABLETS[1] }) do
				local v = s.layout.touchHud(size[1], size[2])
				for _, name in ipairs({
					"attack",
					"block",
					"sprint",
					"dodge",
					"sneak",
					"special",
					"nextSpell",
					"heal",
					"weapon",
					"menu",
				}) do
					assert(v[name].w >= 44 and v[name].h >= 44, name)
					assert(name == "attack" or v[name].w < v.attack.w, name .. " smaller than attack")
				end
				assert(v.attack.x < v.jump.x and v.attack.y < v.jump.y, "attack")
			end
		end,
	},
	{
		name = "touch hud: a tiny, empty or invalid view keeps finite rectangles and the row off the action buttons",
		run = function(s)
			for _, size in ipairs({ { 480, 270 }, { 0, 0 }, { 0 / 0, math.huge }, { "x" } } :: { any }) do
				for name, rect in pairs(s.layout.touchHud(size[1], size[2])) do
					for _, value in ipairs({ rect.x, rect.y, rect.w, rect.h }) do
						assert(value == value and math.abs(value) < 1e6, name)
					end
					assert(rect.w >= 0 and rect.h >= 0, name)
				end
			end
			local v = s.layout.touchHud(480, 270)
			assert(not overlap(v.weapon, v.sprint) and not overlap(v.weapon, v.attack), "weapon button")
		end,
	},
	{
		name = "touch hud: the bottom centre is one low row: slim vitals, heal and weapon buttons",
		run = function(s)
			local L = s.layout
			for _, size in ipairs(PHONES) do
				local w, h = size[1], size[2]
				local v = L.touchHud(w, h)
				local at = w .. "x" .. h .. " "
				assert(v.vitals.h == 34 and v.vitals.y + v.vitals.h == h, at .. "flush")
				assert(v.vitals.w >= 70 and v.vitals.w <= 200, at .. "width " .. v.vitals.w)
				for _, name in ipairs({ "health", "stamina" }) do
					local r, p = v[name], v.vitals
					assert(r.x >= p.x and r.x + r.w <= p.x + p.w, at .. name .. " inside")
					assert(r.y >= p.y and r.y + r.h <= p.y + p.h, at .. name .. " inside")
				end
				for _, name in ipairs({ "heal", "weapon" }) do
					assert(v[name].w == 44 and v[name].h == 44 and v[name].y >= h - 48, at .. name)
					assert(not overlap(v[name], v.thumbstick), at .. name .. " off the thumbstick")
				end
				local between = v.heal.x < v.vitals.x and v.vitals.x < v.weapon.x
				assert(between == (w >= L.TOUCH_NARROW), at .. "order")
			end
		end,
	},
	{
		name = "touch menu: the list fits a phone, its cells are apart and inside",
		run = function(s)
			for count = 1, 8 do
				local menu = s.layout.touchMenu(640, 340, count)
				local p = menu.panel
				assert(p.x >= 0 and p.y >= 0 and p.x + p.w <= 640 and p.y + p.h <= 340, "panel " .. count)
				assert(#menu.cells == count, "cells")
				for i, a in ipairs(menu.cells) do
					assert(a.h >= 44 and a.x + a.w <= p.w and a.y + a.h <= p.h, "cell " .. i)
					for j = i + 1, count do
						assert(not overlap(a, menu.cells[j]), i .. " and " .. j)
					end
				end
			end
		end,
	},
	{
		name = "quest panel: the first begun active quest, else the first active one, with its open objective",
		run = function(s)
			local Q = s.quests
			local function focus(log: any): string
				local row, index = Q.focus(Q.view(Q.Defs, log))
				return if row then row.id .. " " .. tostring(index) else "none"
			end
			assert(focus(nil) == "none", "no log")
			local log: any = { active = { goblin_trouble = { p = { 0 } }, torfestung = { p = { 0 } } } }
			assert(focus(log) == "goblin_trouble 1", "def order")
			log.active.torfestung.p = { 2 }
			assert(focus(log) == "torfestung 1", "begun first")
			log.done = { torfestung = true }
			assert(focus(log) == "goblin_trouble 1", "done")
			log = { active = { gathering_supplies = { p = { 10, 2 } } } }
			assert(focus(log) == "gathering_supplies 2", "the open objective")
			assert(focus({ ready = { goblin_trouble = true } }) == "none", "ready")
		end,
	},
	{
		name = "touch hud: every text of the panel, the buttons and the menu exists in German",
		run = function(s)
			local function check(key: string)
				assert(s.loc.CATALOG[key] and s.loc.CATALOG[key].de, key)
			end
			for _, def in ipairs(s.quests.Defs) do
				check("quest." .. def.id .. ".name")
				for index in ipairs(def.objectives) do
					check("quest." .. def.id .. ".goal" .. index)
				end
			end
			local source, seen = s.read(HUD), 0
			for key in string.gmatch(source, '"(touch%.%a+)"') do
				check(key)
				seen += 1
			end
			assert(seen >= 12, "the scan found the keys")
			local menu = assert(string.match(source, "local MENU = {(.-)}"), "MENU")
			for action in string.gmatch(menu, '"(%a+)"') do
				check("touch." .. action)
				assert(s.map.get(action), action)
			end
		end,
	},
	{
		name = "touch hud sources: one touch criterion, landscape only, tap toggles for sprint and bow, default controls kept",
		run = function(s)
			for _, path in ipairs(s.list("src/client")) do
				assert(not has(s.read(path), "TouchEnabled"), path .. " asks EldoriaInput.mode")
			end
			local source = s.read(HUD)
			for _, needle in ipairs({
				"Enum.ScreenOrientation.LandscapeSensor",
				"Enum.ScreenInsets.DeviceSafeInsets",
				'EldoriaInput.latch("sprint"',
				'EldoriaInput.latch("bowDraw"',
				"EldoriaInput.mode()",
				"EldoriaInput.gameplayAllowed()",
				"EldoriaInput.registerPanel({ frame = list, close = closeMenu })",
				"heldTool:Activate()",
				"humanoid.Died:Connect(interruptAll)",
			}) do
				assert(has(source, needle), needle)
			end
			for _, banned in ipairs({ "FireServer", "TouchGui", "UserInputService", "rbxassetid" }) do
				assert(not has(source, banned), banned)
			end
			for name: string, needle: string in pairs({
				Health = "touchHud(gui.AbsoluteSize.X, gui.AbsoluteSize.Y).health",
				Sprint = "touchHud(gui.AbsoluteSize.X, gui.AbsoluteSize.Y).stamina",
				Healing = "touchHud(gui.AbsoluteSize.X, gui.AbsoluteSize.Y).healingUse",
				Hotbar = 'EldoriaInput.bindButton("hotbarNext", weaponButton)',
				Client = "EldoriaInput.onChanged(showToggleButtons)",
			}) do
				local text = s.read("src/client/Eldoria" .. name .. ".client.luau")
				assert(has(text, needle) and has(text, "EldoriaInput.onChanged("), name)
			end
		end,
	},
	{
		name = "touch hud directional melee: swipe attack fires on release or after 120 ms, interrupted never swings, block swipe guards",
		run = function(s)
			local hud, world = newHud(s, true)
			local Enum = world.environment.Enum
			local input = world.controls.module
			local attack, block = hud.button("attack"), hud.button("block")
			local sword = hud.equip("IronSword")
			local function finger(x: number, y: number): any
				local changed = s.world.fakes.newSignal()
				local touch: any = { UserInputType = Enum.UserInputType.Touch, Position = { X = x, Y = y } }
				function touch.GetPropertyChangedSignal(_: any, _key: string): any
					return changed
				end
				function touch.move(nx: number, ny: number)
					touch.Position = { X = nx, Y = ny }
					changed:Fire()
				end
				return touch
			end
			local function down(button: any, touch: any)
				button.InputBegan:Fire(touch)
				world.controls.finger(button, true)
			end
			local function up(button: any)
				world.controls.finger(button, false)
			end
			local function counted(): number
				return sword.activations
			end
			-- No swipe: middle, on release, not on press.
			local touch = finger(100, 100)
			down(attack, touch)
			assert(counted() == 0, "not on press")
			up(attack)
			assert(counted() == 1, "on release")
			assert(world.directionInput.attackDirection() == "middle", "no swipe is middle")
			world.frame(1)
			-- Swipe left beyond 20 px.
			touch = finger(100, 100)
			down(attack, touch)
			touch.move(70, 105)
			up(attack)
			assert(counted() == 2, "swipe release")
			assert(world.directionInput.attackDirection() == "left", "swipe left")
			world.frame(1)
			-- Inside the threshold stays middle.
			touch = finger(100, 100)
			down(attack, touch)
			touch.move(112, 100)
			up(attack)
			assert(world.directionInput.attackDirection() == "middle", "12 px is no swipe")
			world.frame(1)
			-- Held for 120 ms fires without release, once.
			touch = finger(100, 100)
			down(attack, touch)
			touch.move(140, 100)
			world.frame(0.05)
			assert(counted() == 3, "not yet")
			world.frame(0.1)
			assert(counted() == 4, "after the hold")
			assert(world.directionInput.attackDirection() == "right", "direction at the hold")
			up(attack)
			assert(counted() == 4, "release after the hold does not fire again")
			world.frame(1)
			-- Interrupted release never swings.
			touch = finger(100, 100)
			down(attack, touch)
			input.interrupt("attack")
			up(attack) -- the finger lifts after the interruption
			world.frame(0.5)
			assert(counted() == 4, "interrupted")
			world.frame(1)
			-- Block swipe chooses the guard side, back inside the threshold is front.
			touch = finger(200, 200)
			down(block, touch)
			world.directionInput.setGuarding(true)
			assert(world.directionInput.guardDirection() == "front", "front without a swipe")
			touch.move(200, 160)
			assert(world.directionInput.guardDirection() == "middle", "swipe up guards middle")
			touch.move(230, 200)
			assert(world.directionInput.guardDirection() == "right", "swipe right")
			world.frame(2)
			assert(world.directionInput.guardDirection() == "right", "kept while held")
			touch.move(205, 202)
			assert(world.directionInput.guardDirection() == "front", "back to front")
			up(block)
			world.directionInput.setGuarding(false)
			-- Another weapon and the gamepad keep fire-on-press.
			sword.Parent = nil
			local axe = hud.equip("StoneAxe")
			down(attack, finger(100, 100))
			assert(axe.activations == 1, "axe fires on press")
			up(attack)
			assert(axe.activations == 1, "and not again")
			axe.Parent = nil
			sword.Parent = world.player.Character
			world.controls.prefer("Gamepad")
			world.controls.finger(attack, true)
			assert(counted() == 5, "gamepad fires on press")
			world.controls.finger(attack, false)
		end,
	},
	{
		name = "touch hud directional melee: a tool swap cancels a pending swipe attack, another child does not",
		run = function(s)
			local hud, world = newHud(s, true)
			local Enum = world.environment.Enum
			local attack = hud.button("attack")
			local function down()
				local changed = s.world.fakes.newSignal()
				local touch: any =
					{ UserInputType = Enum.UserInputType.Touch, Position = { X = 100, Y = 100 } }
				function touch.GetPropertyChangedSignal(_: any, _key: string): any
					return changed
				end
				attack.InputBegan:Fire(touch)
				world.controls.finger(attack, true)
			end
			local first = hud.equip("IronSword")
			down()
			local folder = world.environment.Instance.new("Folder")
			folder.Parent = world.player.Character
			world.controls.finger(attack, false)
			assert(first.activations == 1, "a Folder does not cancel")
			world.frame(1)
			down()
			first.Parent = nil
			local second = hud.equip("IronSword")
			world.frame(0.5)
			world.controls.finger(attack, false)
			assert(first.activations == 1 and second.activations == 0, "the swap cancels")
		end,
	},
	{
		name = "touch hud directional melee: without the MeleeIntent remote the sword attack fires on press as before",
		run = function(s)
			local hud, world = newHud(s)
			local sword = hud.equip("IronSword")
			world.controls.finger(hud.button("attack"), true)
			assert(sword.activations == 1, "on press")
			world.controls.finger(hud.button("attack"), false)
			assert(sword.activations == 1, "once")
		end,
	},
}

return cases
