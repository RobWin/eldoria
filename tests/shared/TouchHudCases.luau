--!strict
-- The touch HUD: the pure rectangles (UiLayout.touchHud, touchMenu), the quest panel choice (QuestDefs.focus), the German
-- texts, and source guards of the scripts that place themselves with it. No device and no Studio run.
-- Subject: { layout = UiLayout, quests = QuestDefs, loc = Loc, map = InputMap, read, list }.
type Case = { name: string, run: (any) -> () }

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

local cases: { Case } = {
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
