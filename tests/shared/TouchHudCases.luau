--!strict
-- The touch HUD: the pure rectangles (UiLayout.touchHud, touchMenu), the quest panel choice (QuestDefs.focus), the German
-- texts, and source guards of the scripts that place themselves with it. No device and no Studio run.
-- Subject: { layout = UiLayout, quests = QuestDefs, loc = Loc, map = InputMap, read, list }.
-- world = the subject of BowClientCases for the cases that run the real script in its fake client world.
type Case = { name: string, run: (any) -> () }

local kit = (require("./BowClientCases") :: any).kit

local HUD = "src/client/EldoriaTouchHud.client.luau"
local PHONES = { { 844, 390 }, { 750, 369 }, { 667, 375 }, { 640, 360 }, { 932, 430 } }
local TABLETS = { { 1024, 768 }, { 1180, 820 } }
local TOP_BAR = 58 -- GuiService inset of the current Roblox top bar: default-inset GUIs start there
local COMPASS_WIDTH, COMPASS_BOTTOM = 520, 68 -- NavigationCompass

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function overlap(a: any, b: any): boolean
	return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

-- The real HUD in the fake client world: touch mode, 844x390, a living character. hud.button(name), hud.menu(name).
local function newHud(s: any): (any, any)
	local world = kit.newWorld(s.world)
	local env = world.environment
	env.UDim = env.UDim
		or {
			new = function(scale: number, offset: number): any
				return { Scale = scale, Offset = offset }
			end,
		}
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

local function fillColor(bar: any): string
	return tostring(bar:FindFirstChild("Fill").BackgroundColor3)
end

local cases: { Case } = {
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
				bar.Position.X.Offset == rect.x + s.layout.ICON_COL and bar.Position.Y.Offset == rect.y,
				"touch place"
			)
			assert(fillColor(bar) ~= energy, "touch: blue")
			world.controls.prefer("KeyboardAndMouse")
			assert(not bar.Visible, "back to the mouse: still hidden, not re-shown by the mode change")
			assert(fillColor(bar) == energy, "mouse colour again")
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
						-- The mission card is only shown, touches pass through it to the thumbstick.
						local allowed = a == "mission" and b == "thumbstick"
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
				for _, name in ipairs({ "devShop", "devTools", "runChip" }) do
					assert(v[name], name)
					assert(
						not overlap(v[name], v.menu) and v[name].y >= v.menu.y + v.menu.h,
						name .. " below Menu"
					)
				end
				assert(not overlap(v.devShop, v.devTools) and not overlap(v.devTools, v.runChip), "stacked")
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
			for _, size in ipairs({ PHONES[1], PHONES[3], TABLETS[1] }) do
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
					"previous",
					"slot",
					"next",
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
			for _, size in ipairs({ { 568, 320 }, { 0, 0 }, { 0 / 0, math.huge }, { "x" } } :: { any }) do
				for name, rect in pairs(s.layout.touchHud(size[1], size[2])) do
					for _, value in ipairs({ rect.x, rect.y, rect.w, rect.h }) do
						assert(value == value and math.abs(value) < 1e6, name)
					end
					assert(rect.w >= 0 and rect.h >= 0, name)
				end
			end
			local v = s.layout.touchHud(568, 320)
			assert(not overlap(v.next, v.sprint) and not overlap(v.next, v.attack), "arrow")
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
				Hotbar = "EldoriaInput.bindButton(entry[2], arrow)",
				Client = "EldoriaInput.onChanged(showToggleButtons)",
			}) do
				local text = s.read("src/client/Eldoria" .. name .. ".client.luau")
				assert(has(text, needle) and has(text, "EldoriaInput.onChanged("), name)
			end
		end,
	},
}

return cases
