--!strict
-- The input layer: the pure key map (InputMap) and rules (InputRules), and the REAL EldoriaInput on fake input contexts
-- (InputFakes; Lune only, no Studio run), plus how the panels of the game are closed without a keyboard.
-- Subject: { map, rules, aim, fakes = RobloxFakes, roblox, load(path, environment), read, list }.
type Case = { name: string, run: (any) -> () }

local InputFakes = require("./InputFakes") :: any

local function eq(actual: any, expected: any, label: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)), 2)
	end
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

-- What the scripts bound before the input layer; a new keyboard key is a decision, not an accident.
local KEYBOARD = {
	sprint = "LeftShift",
	stance = "LeftControl",
	dodge = "V",
	throwSpear = "X",
	castSpell = "Q",
	combo = "Z",
	nextSpell = "T",
	hotbar1 = "One",
	hotbar2 = "Two",
	hotbar3 = "Three",
	hotbar4 = "Four",
	hotbar5 = "Five",
	hotbar6 = "Six",
	hotbar7 = "Seven",
	hotbar8 = "Eight",
	hotbar9 = "Nine",
	hotbarPrevious = "R",
	hotbarNext = "F",
	inventory = "B",
	crafting = "C",
	quickHeal = "G",
	quests = "L",
	character = "K",
	achievements = "J",
	realmExit = "H",
	tutorial = "Y",
	map = "M",
}
local GAMEPAD = {
	block = "ButtonL2",
	sprint = "ButtonL3",
	stance = "ButtonR3",
	dodge = "ButtonB",
	special = "DPadUp",
	combo = "ButtonX",
	nextSpell = "DPadRight",
	bowDraw = "ButtonR2",
	hotbarPrevious = "ButtonL1",
	hotbarNext = "ButtonR1",
	inventory = "DPadDown",
	quickHeal = "DPadLeft",
	back = "ButtonB",
	itemsUse = "ButtonX",
	itemsRotate = "ButtonY",
	itemsPrevious = "ButtonL1",
	itemsNext = "ButtonR1",
	useOrInventory = "ButtonY",
}

-- A client with the real module. client.log lists what the listeners got; watch(name) adds one.
local function newClient(s: any, space: any?): any
	local signal = s.fakes.newSignal
	local client: any = { log = {}, panels = {}, alt = false, textBox = nil }
	local input: any = {
		MouseEnabled = true,
		IsKeyDown = function(_: any, key: any): boolean
			return key == s.roblox.Enum.KeyCode.LeftAlt and client.alt
		end,
		GetFocusedTextBox = function(): any
			return client.textBox
		end,
	}
	local added, removed = signal(), signal()
	client.controls = InputFakes.install({
		load = s.load,
		newSignal = signal,
		enum = s.roblox.Enum,
		modules = { InputMap = s.map, InputRules = s.rules, MouseAim = s.aim },
		input = input,
		workspace = space,
		collection = {
			GetTagged = function(): { any }
				return client.panels
			end,
			GetInstanceAddedSignal = function(): any
				return added
			end,
			GetInstanceRemovedSignal = function(): any
				return removed
			end,
		},
	})
	client.module, client.input = client.controls.module, input

	-- A GuiObject; buttons = positions of its buttons. `tagged` = with the tag EldoriaCursorPanel.
	function client.frame(visible: boolean, buttons: { { number } }?, tagged: boolean?): any
		local changed = signal()
		local data: any = { Visible = visible, Destroying = signal(), children = {} }
		function data.IsA(_: any, class: string): boolean
			return class == "GuiObject"
		end
		function data.GetPropertyChangedSignal(): any
			return changed
		end
		function data.GetDescendants(): { any }
			return data.children
		end
		local frame: any = setmetatable({}, {
			__index = data,
			__newindex = function(_: any, key: string, value: any)
				if data[key] ~= value then
					data[key] = value
					changed:Fire()
				end
			end,
		})
		for _, at in ipairs(buttons or {}) do
			local button: any = {
				Visible = true,
				Selectable = true,
				Parent = frame,
				AbsolutePosition = { X = at[1], Y = at[2] },
			}
			function button.IsA(_: any, class: string): boolean
				return class == "GuiObject" or class == "GuiButton"
			end
			function button.IsDescendantOf(_: any, ancestor: any): boolean
				return button.Parent == ancestor
			end
			table.insert(data.children, button)
		end
		if tagged then
			table.insert(client.panels, frame)
			added:Fire(frame)
		end
		return frame
	end
	function client.watch(name: string)
		client.module.on(name, function()
			table.insert(client.log, name .. "+")
		end, function(interrupted: boolean)
			table.insert(client.log, name .. if interrupted then "!" else "-")
		end)
	end
	function client.take(): string
		local text = table.concat(client.log, " ")
		client.log = {}
		return text
	end
	return client
end

-- A workspace with prompts for EldoriaInput: node(name, parent, class) and add/remove as the engine tells them.
local function newWorld(s: any): any
	local world: any = { list = {} }
	world.space = {
		DescendantAdded = s.fakes.newSignal(),
		DescendantRemoving = s.fakes.newSignal(),
		GetDescendants = function(): { any }
			return table.clone(world.list)
		end,
	}
	function world.node(name: string, parent: any, class: string?): any
		local signals: any, attributes: any = {}, {}
		local function signal(key: string): any
			signals[key] = signals[key] or s.fakes.newSignal()
			return signals[key]
		end
		local data: any = { Name = name, Parent = parent, Enabled = true, tags = {} }
		local node: any = setmetatable({}, {
			__index = data,
			__newindex = function(_: any, key: string, value: any)
				if data[key] ~= value then
					data[key] = value
					signal(key):Fire()
				end
			end,
		})
		function data.IsA(_: any, wanted: string): boolean
			return wanted == class
		end
		function data.GetPropertyChangedSignal(_: any, key: string): any
			return signal(key)
		end
		function data.GetAttributeChangedSignal(_: any, key: string): any
			return signal("@" .. key)
		end
		function data.GetAttribute(_: any, key: string): any
			return attributes[key]
		end
		function data.SetAttribute(_: any, key: string, value: any)
			attributes[key] = value
			signal("@" .. key):Fire()
		end
		function data.IsDescendantOf(_: any, ancestor: any): boolean
			local at = data.Parent
			while at and at ~= ancestor do
				at = at.Parent
			end
			return at == ancestor
		end
		return node
	end
	function world.add(node: any)
		table.insert(world.list, node)
		world.space.DescendantAdded:Fire(node)
	end
	function world.remove(node: any)
		world.space.DescendantRemoving:Fire(node)
		table.remove(world.list, table.find(world.list, node) :: number)
		node.Parent = nil
	end
	return world
end

-- A client with that workspace, a gamepad, one items panel (closed) and the inventory wired to open it.
local function newPad(s: any): (any, any)
	local world = newWorld(s)
	local c = newClient(s, world.space)
	c.controls.prefer("Gamepad")
	local window = c.frame(false, { { 0, 0 } })
	c.module.registerPanel({
		frame = window,
		items = true,
		close = function()
			window.Visible = false
		end,
	})
	c.module.on("inventory", function()
		window.Visible = true
	end)
	c.watch("itemsRotate")
	c.window = window
	return c, world
end

local cases: { Case } = {
	{
		name = "input Y: without a prompt Y opens the inventory once and does not rotate or take all, in both engine variants",
		run = function(s)
			for _, variant in ipairs({ { false, false }, { true, false }, { false, true }, { true, true } }) do
				local c = newPad(s)
				c.controls.heldFires, c.controls.beganLast = variant[1], variant[2]
				c.controls.key("ButtonY", true)
				eq(c.window.Visible, true, "opened")
				eq(c.take(), "", "the same press does not reach the window")
				c.controls.key("ButtonY", false)
				c.controls.tap("ButtonY")
				eq(c.take(), "itemsRotate+ itemsRotate-", "the next press does")
				-- the window closes while Y is held (take all): no inventory from that press
				c.controls.key("ButtonY", true)
				eq(c.take(), "itemsRotate+", "held in the window")
				c.window.Visible = false
				eq(c.window.Visible, false, "stays closed")
				c.controls.key("ButtonY", false)
				eq(c.take(), "itemsRotate!", "nothing else")
				c.controls.tap("ButtonY")
				eq(c.window.Visible, true, "a new press opens again")
			end
		end,
	},
	{
		name = "input Y: a shown prompt owns the press, also beside a tagged panel; a lost release never leaves Y dead",
		run = function(s)
			for _, heldFires in ipairs({ false, true }) do
				local c, world = newPad(s)
				c.controls.heldFires = heldFires
				local prompt = world.node("SearchPrompt", world.node("Part", world.space), "ProximityPrompt")
				world.add(prompt)
				eq(prompt.GamepadKeyCode, s.roblox.Enum.KeyCode.ButtonY, "triangle")
				c.controls.prompts.PromptShown:Fire(prompt)
				c.controls.tap("ButtonY")
				eq(c.window.Visible, false, "the prompt, not the inventory")
				local crafting = c.frame(true, nil, true)
				c.controls.key("ButtonY", true)
				c.window.Visible = true -- the search opens the loot window while Y is held
				crafting.Visible = false
				eq(c.take(), "", "no take all")
				c.controls.key("ButtonY", false)
				c.window.Visible = false
				prompt.Enabled = false
				c.controls.tap("ButtonY")
				eq(c.window.Visible, true, "a disabled prompt does not count")
				c.window.Visible = false
				prompt.Enabled = true
				c.controls.prompts.PromptHidden:Fire(prompt)
				c.controls.tap("ButtonY")
				eq(c.window.Visible, true, "a hidden prompt does not count")
				c.window.Visible = false
				for label, lose in pairs({
					focus = function()
						c.input.WindowFocusReleased:Fire()
					end,
					menu = function()
						c.controls.gui.MenuOpened:Fire()
						c.controls.gui.MenuClosed:Fire()
					end,
					gamepad = function()
						c.input.GamepadDisconnected:Fire()
					end,
				}) do
					c.controls.prompts.PromptShown:Fire(prompt)
					c.input.InputBegan:Fire({ KeyCode = s.roblox.Enum.KeyCode.ButtonY }, true)
					c.controls.prompts.PromptHidden:Fire(prompt)
					lose()
					c.controls.tap("ButtonY")
					eq(c.window.Visible, true, label)
					c.window.Visible = false
				end
			end
		end,
	},
	{
		name = "input Y: with a gamepad the lid prompt of an open searchable container is off, and comes back",
		run = function(s)
			local world = newWorld(s)
			local model = world.node("Chest", world.space, "Model")
			model:SetAttribute("Open", false)
			local inner = world.node("LidModel", model, "Model")
			local lid = world.node("EldoriaOpenablePrompt", world.node("Leaf1", inner), "ProximityPrompt")
			local search = world.node("SearchPrompt", world.node("Body", model), "ProximityPrompt")
			search.Enabled = false
			table.insert(world.list, lid) -- there before the input layer starts
			local c = newClient(s, world.space)
			c.controls.prefer("Gamepad")
			c.watch("inventory")
			eq(lid.GamepadKeyCode, s.roblox.Enum.KeyCode.ButtonY, "an existing prompt")
			world.add(search)
			eq(lid.Enabled, true, "closed")
			model:SetAttribute("Open", true)
			eq(lid.Enabled, true, "no search yet")
			search.Enabled = true
			eq(lid.Enabled, false, "open and searchable")
			for _, name in ipairs({ "KeyboardAndMouse", "Touch" }) do
				c.controls.prefer(name)
				eq(lid.Enabled, true, name)
				c.controls.prefer("Gamepad")
				eq(lid.Enabled, false, "gamepad again")
			end
			search.Enabled = false
			eq(lid.Enabled, true, "search off")
			search.Enabled = true
			model:SetAttribute("Open", false)
			eq(lid.Enabled, true, "closed again")
			model:SetAttribute("Open", true)
			world.remove(search)
			eq(lid.Enabled, true, "search destroyed")
		end,
	},
	{
		name = "input map: the keyboard keys are the ones of the game before it, the gamepad buttons the agreed ones",
		run = function(s)
			local KeyCode = s.roblox.Enum.KeyCode
			local seen = 0
			for _, action in ipairs(s.map.ACTIONS) do
				eq(action.keyboard, (KEYBOARD :: any)[action.name], action.name .. " keyboard")
				eq(action.gamepad, (GAMEPAD :: any)[action.name], action.name .. " gamepad")
				for _, key in ipairs({ action.keyboard or action.gamepad, action.gamepad or action.keyboard }) do
					eq(KeyCode[key].Name, key, "a KeyCode")
				end
				eq(s.map.get(action.name), action, "get")
				seen += 1
			end
			eq(seen, 37, "actions")
			eq(s.map.get("attack").touch, true, "attack is for the touch button only")
			eq(s.map.get("nothing"), nil, "unknown")
			eq(
				s.read("src/shared/Eldoria/HealingUse.luau"):match('KEY_NAME = "(%a+)"'),
				"G",
				"HealingUse shows it"
			)
			local spells = s.read("src/shared/Eldoria/SpellCastRules.luau")
			eq(spells:match('CAST_KEY = "(%a+)"'), KEYBOARD.castSpell, "SpellCastRules cast")
			eq(spells:match('NEXT_KEY = "(%a+)"'), KEYBOARD.nextSpell, "SpellCastRules next")
		end,
	},
	{
		name = "input map: no key twice in contexts that can be on together, no reserved button; the check finds both",
		run = function(s)
			local map = s.map
			eq(table.concat(map.problems(map.ACTIONS), "; "), "", "the map")
			local function problems(...: any): string
				return table.concat(map.problems({ ... }), "; ")
			end
			local a = { name = "a", context = map.GAMEPLAY, keyboard = "Q", gamepad = "ButtonB" }
			eq(
				problems(a, { name = "b", context = map.GAMEPLAY, keyboard = "Q" }),
				"a and b share Q",
				"one context"
			)
			eq(
				problems(a, { name = "b", context = map.MENUS, keyboard = "Q" }),
				"a and b share Q",
				"two contexts"
			)
			eq(problems(a, { name = "b", context = map.BACK, gamepad = "ButtonB" }), "", "never on together")
			eq(
				problems({ name = "a", context = map.MENUS, gamepad = "DPadUp" }, {
					name = "b",
					context = map.BACK,
					gamepad = "DPadUp",
				}),
				"a and b share DPadUp",
				"menus and back"
			)
			eq(problems(a, { name = "a", context = map.MENUS, keyboard = "Z" }), "a is listed twice", "name")
			eq(problems({ name = "a", context = map.MENUS }), "a has no key", "no key")
			eq(problems({ name = "a", context = map.GAMEPLAY, touch = true }), "", "touch-only")
			eq(
				problems({ name = "a", context = map.GAMEPLAY, touch = true, keyboard = "Q" }),
				"a is touch-only and has a key",
				"touch-only with a key"
			)
			for _, button in ipairs({ "ButtonX", "ButtonY", "ButtonStart", "ButtonSelect", "ButtonA" }) do
				eq(
					problems({ name = "a", context = map.MENUS, gamepad = button }),
					"a uses " .. button,
					button
				)
				for _, context in ipairs({ map.GAMEPLAY, map.BACK, map.MAP }) do
					eq(
						problems({ name = "a", context = context, gamepad = button }),
						"a uses " .. button,
						button .. " in " .. context
					)
				end
			end
			eq(problems({ name = "a", context = map.ITEMS, gamepad = "ButtonX" }), "", "X in an items panel")
			eq(problems({ name = "a", context = map.ITEMS, gamepad = "ButtonY" }), "", "Y in an items panel")
			eq(problems({ name = map.USE_ACTION, context = map.GAMEPLAY, gamepad = "ButtonY" }), "", "use")
			eq(
				problems({ name = map.USE_ACTION, context = map.GAMEPLAY, gamepad = "ButtonX" }),
				"useOrInventory uses ButtonX",
				"X is for the combo only"
			)
			eq(
				problems({ name = map.COMBO_ACTION, context = map.GAMEPLAY, gamepad = "ButtonX" }),
				"",
				"combo"
			)
			eq(
				problems({ name = map.COMBO_ACTION, context = map.MENUS, gamepad = "ButtonX" }),
				"combo uses ButtonX",
				"only in Gameplay"
			)
			eq(
				problems({ name = map.COMBO_ACTION, context = map.GAMEPLAY, gamepad = "ButtonY" }),
				"combo uses ButtonY",
				"only X"
			)
			eq(
				problems({ name = "a", context = map.ITEMS, gamepad = "ButtonA" }),
				"a uses ButtonA",
				"A selects"
			)
			eq(
				problems(a, { name = "b", context = map.ITEMS, gamepad = "ButtonB" }),
				"",
				"an items panel turns gameplay off"
			)
			eq(
				problems({ name = "a", context = map.BACK, gamepad = "ButtonL1" }, {
					name = "b",
					context = map.ITEMS,
					gamepad = "ButtonL1",
				}),
				"a and b share ButtonL1",
				"back and items are on together"
			)
		end,
	},
	{
		name = "input rules: when a context is on, the panel order and the first button",
		run = function(s)
			local R, map = s.rules, s.map
			local off = {
				typing = false,
				robloxMenu = false,
				cursorPanel = false,
				registeredPanel = false,
				itemsPanel = false,
				selection = false,
			}
			local function allowed(change: string?): string
				local state: any = table.clone(off)
				if change then
					state[change] = true
				end
				return (if R.allowed(map, map.GAMEPLAY, state) then "G" else "-")
					.. (if R.allowed(map, map.MENUS, state) then "M" else "-")
					.. (if R.allowed(map, map.BACK, state) then "B" else "-")
					.. (if R.allowed(map, map.ITEMS, state) then "I" else "-")
			end
			eq(allowed(), "GM--", "playing")
			eq(allowed("typing"), "----", "typing")
			eq(allowed("robloxMenu"), "----", "Roblox menu")
			eq(allowed("cursorPanel"), "-M--", "a panel that Back does not know")
			eq(allowed("registeredPanel"), "-MB-", "a registered panel")
			eq(allowed("itemsPanel"), "GM-I", "an items panel (always registered as well)")
			eq(allowed("selection"), "-M--", "gamepad selection")

			assert(R.isDPad("DPadUp") and not R.isDPad("ButtonB") and not R.isDPad(nil), "D-pad")
			local stack = {}
			eq(R.top(stack), nil, "empty")
			R.open(stack, "a")
			R.open(stack, "b")
			R.open(stack, "a")
			eq(table.concat(stack, " "), "b a", "opened again = on top, once")
			R.close(stack, "a")
			R.close(stack, "missing")
			eq(R.top(stack), "b", "the one below")
			eq(R.cycle(0, nil, 1), nil, "nothing to go through")
			eq(R.cycle(3, nil, 1), 1, "from outside forward")
			eq(R.cycle(3, nil, -1), 3, "from outside backward")
			eq(R.cycle(3, 3, 1), 1, "around the end")
			eq(R.cycle(3, 1, -1), 3, "around the start")
			eq(R.cycle(1, 1, 1), 1, "alone")
			eq(R.first({}), nil, "no button")
			eq(R.first({ { x = 5, y = 20 }, { x = 90, y = 10 }, { x = 10, y = 10 } }), 3, "reading order")
		end,
	},
	{
		name = "input: requiring does nothing; the first use creates four contexts that sink nothing",
		run = function(s)
			local c = newClient(s)
			eq(#c.controls.contexts, 0, "no import side effect")
			c.watch("dodge")
			c.watch("dodge")
			eq(#c.controls.contexts, 4, "once")
			local priority: any, keys = {}, 0
			for _, context in ipairs(c.controls.contexts) do
				eq(context.Sink, false, context.Name .. " sinks nothing")
				priority[context.Name] = context.Priority
				for _, action in ipairs(context.children) do
					keys += #action.children
				end
			end
			assert(
				priority[s.map.GAMEPLAY] > priority[s.map.BACK],
				"the B that closes a panel does not dodge"
			)
			assert(priority[s.map.ITEMS] < priority[s.map.GAMEPLAY], "L1 and R1: gameplay first, as for B")
			local expected = 0
			for _, action in ipairs(s.map.ACTIONS) do
				if action.context ~= s.map.MAP then
					expected += (if action.keyboard then 1 else 0) + (if action.gamepad then 1 else 0)
				end
			end
			eq(keys, expected, "one binding per key of the map")
			assert(not pcall(c.module.on, "nothing", function() end), "an unknown action is an error")
			assert(not pcall(c.module.trigger, "nothing"), "also to trigger")
			local source = s.read("src/client/EldoriaInput.luau")
			assert(not has(source, ":Fire(") and not has(source, "ContextActionService"), "no Fire, no CAS")
		end,
	},
	{
		name = "input: keyboard and gamepad press and release every listener; Disconnect ends one",
		run = function(s)
			local c = newClient(s)
			c.watch("sprint")
			local extra = 0
			local connection = c.module.on("sprint", function()
				extra += 1
			end)
			c.controls.key("LeftShift", true)
			eq(c.take(), "sprint+", "press")
			c.controls.key("LeftShift", false)
			eq(c.take(), "sprint-", "release")
			c.controls.tap("ButtonL3")
			eq(c.take(), "sprint+ sprint-", "gamepad")
			eq(extra, 2, "second listener")
			connection.Disconnect()
			connection.Disconnect()
			c.controls.tap("LeftShift")
			eq(extra, 2, "gone")
			eq(c.take(), "sprint+ sprint-", "the first one stays")
		end,
	},
	{
		name = "input: panel, text box, Roblox menu, selection and lost focus interrupt a held key, which must be pressed again",
		run = function(s)
			local c = newClient(s)
			c.watch("block")
			c.watch("quests")
			local panel = c.frame(false, nil, true)
			local selection = c.frame(true, { { 0, 0 } }).children[1]
			local input, gui = c.input, c.controls.gui
			local box = {}
			local ways: { any } = {
				{
					label = "panel",
					on = function()
						panel.Visible = true
					end,
					off = function()
						panel.Visible = false
					end,
					menus = true,
				},
				{
					label = "text box",
					on = function()
						c.textBox = box
						input.TextBoxFocused:Fire(box)
					end,
					off = function()
						input.TextBoxFocusReleased:Fire(box) -- GetFocusedTextBox still names it here
					end,
				},
				{
					label = "Roblox menu",
					on = function()
						gui.MenuOpened:Fire()
					end,
					off = function()
						gui.MenuClosed:Fire()
					end,
				},
				{
					label = "selection",
					on = function()
						c.controls.select(selection)
					end,
					off = function()
						c.controls.select(nil)
					end,
					menus = true,
				},
			}
			for _, way in ipairs(ways) do
				local label = way.label
				c.controls.key("ButtonL2", true)
				eq(c.take(), "block+", label .. ": held")
				way.on()
				eq(c.take(), "block!", label .. ": interrupted once")
				c.controls.tap("ButtonL2")
				eq(c.take(), "", label .. ": off")
				c.controls.tap("L")
				eq(c.take(), if way.menus then "quests+ quests-" else "", label .. ": menu key")
				way.off()
				eq(c.take(), "", label .. ": over, nothing pressed by itself")
				c.controls.tap("ButtonL2")
				eq(c.take(), "block+ block-", label .. ": pressed again")
			end
			c.controls.key("ButtonL2", true)
			input.WindowFocusReleased:Fire()
			eq(c.take(), "block+ block!", "window")
			c.controls.key("ButtonL2", false)
			eq(c.take(), "", "the late release is not a second one")
		end,
	},
	{
		name = "input: the state is asked again when a key arrives before the signal that turns the context off",
		run = function(s)
			local c = newClient(s)
			c.watch("dodge")
			c.textBox = {}
			c.controls.tap("V")
			eq(c.take(), "", "typing")
			c.textBox = nil
			local late = c.frame(true)
			table.insert(c.panels, late) -- tagged, signal not delivered yet
			c.controls.tap("V")
			eq(c.take(), "", "panel")
		end,
	},
	{
		name = "input: Back closes the panel opened last, does not dodge, and is off without a registered panel",
		run = function(s)
			local c = newClient(s)
			c.watch("dodge")
			local function panel(): any
				local frame = c.frame(false)
				c.module.registerPanel({
					frame = frame,
					close = function()
						frame.Visible = false
					end,
				})
				return frame
			end
			local first, second = panel(), panel()
			c.controls.tap("ButtonB")
			eq(c.take(), "dodge+ dodge-", "no panel: dodge")
			second.Visible = true
			first.Visible = true
			c.controls.tap("ButtonB")
			eq(first.Visible, false, "the last one closes")
			eq(second.Visible, true, "the other stays")
			c.controls.tap("ButtonB")
			eq(second.Visible, false, "then the other")
			eq(c.take(), "", "no dodge from closing")
			c.controls.tap("ButtonB")
			eq(c.take(), "dodge+ dodge-", "dodge again")
			first.Visible = true
			first.Destroying:Fire()
			c.controls.tap("ButtonB")
			eq(c.take(), "dodge+ dodge-", "a destroyed panel is no longer open")
		end,
	},
	{
		name = "input: with a gamepad an opening panel selects its first button, closing clears it, a redraw selects again",
		run = function(s)
			local c = newClient(s)
			local gui = c.controls.gui
			local frame = c.frame(false, { { 50, 40 }, { 10, 40 }, { 0, 0 } })
			frame.children[3].Visible = false
			local handle = c.module.registerPanel({ frame = frame, close = function() end })
			frame.Visible = true
			c.controls.flush()
			eq(gui.SelectedObject, nil, "not with a mouse")
			c.controls.prefer("Gamepad")
			c.controls.flush()
			eq(gui.SelectedObject, frame.children[2], "first visible button once the gamepad is used")
			c.controls.prefer("KeyboardAndMouse")
			eq(gui.SelectedObject, nil, "cleared for the mouse")
			c.controls.prefer("Gamepad")
			c.controls.flush()
			-- a redraw destroys the selected button
			frame.children[2].Parent = nil
			table.remove(frame.children, 2)
			c.controls.select(nil)
			c.controls.flush()
			eq(gui.SelectedObject, frame.children[1], "selected again")
			c.controls.select(nil)
			c.controls.flush()
			eq(gui.SelectedObject, nil, "a selection the player ended stays ended")
			c.controls.select(frame.children[1])
			frame.Visible = false
			eq(gui.SelectedObject, nil, "cleared on close")
			handle.Disconnect()
			frame.Visible = true
			c.controls.flush()
			eq(gui.SelectedObject, nil, "not registered any more")

			local below = c.frame(true, { { 0, 0 } })
			c.module.registerPanel({ frame = below, close = function() end })
			local dialog = c.frame(true, { { 0, 0 }, { 50, 0 } })
			c.module.registerPanel({ frame = dialog, close = function() end, first = dialog.children[2] })
			c.controls.flush()
			eq(gui.SelectedObject, dialog.children[2], "a button chosen by the panel")
			dialog.Visible = false
			c.controls.flush()
			eq(gui.SelectedObject, below.children[1], "back to the panel below")
		end,
	},
	{
		name = "input: items panels: a selection in one stays when another opens; L1 and R1 go round, X and Y only there",
		run = function(s)
			local c = newClient(s)
			local gui = c.controls.gui
			c.controls.prefer("Gamepad")
			for _, name in ipairs({ "itemsUse", "itemsRotate", "hotbarNext", "hotbarPrevious" }) do
				c.watch(name)
			end
			local function panel(x: number, buttons: any, items: boolean): any
				local frame = c.frame(false, buttons)
				frame.AbsolutePosition = { X = x, Y = 0 }
				c.module.registerPanel({ frame = frame, close = function() end, items = items })
				return frame
			end
			local right = panel(500, { { 510, 0 }, { 510, 40 } }, true)
			local left = panel(0, { { 10, 0 }, { 10, 40 } }, true)
			local empty = panel(900, {}, true)
			local other = panel(0, { { 0, 0 } }, false)
			c.controls.tap("ButtonX")
			c.controls.tap("ButtonY")
			c.controls.tap("ButtonR1")
			eq(c.take(), "hotbarNext+ hotbarNext-", "no items panel")

			left.Visible = true
			right.Visible = true -- opened together, as grid and equipment
			c.controls.flush()
			eq(gui.SelectedObject, left.children[1], "the first one gets the selection")
			c.controls.tap("ButtonX")
			c.controls.tap("ButtonY")
			eq(c.take(), "itemsUse+ itemsUse- itemsRotate+ itemsRotate-", "items keys")
			c.controls.tap("ButtonR1")
			eq(gui.SelectedObject, right.children[1], "R1: to the right")
			c.controls.tap("ButtonR1")
			eq(gui.SelectedObject, left.children[1], "R1: around")
			c.controls.tap("ButtonL1")
			eq(gui.SelectedObject, right.children[1], "L1: around the other way")
			eq(c.take(), "", "no hotbar with a panel")
			empty.Visible = true
			c.controls.flush()
			eq(gui.SelectedObject, right.children[1], "opening another one does not take the selection")
			c.controls.tap("ButtonR1")
			eq(gui.SelectedObject, left.children[1], "a panel without a button is left out")

			-- the player ends the selection in a panel that is not the top one: it stays ended
			c.controls.select(nil)
			c.controls.flush()
			eq(gui.SelectedObject, nil, "ended")
			c.controls.tap("ButtonL1")
			eq(gui.SelectedObject, right.children[1], "L1 without a selection: the last one")
			empty.Visible = false
			-- a redraw destroys the selected button and restores the selection by itself
			local fresh = right.children[2]
			right.children[1].Parent = nil
			table.remove(right.children, 1)
			c.controls.select(nil)
			c.controls.select(fresh)
			c.controls.flush()
			eq(gui.SelectedObject, fresh, "the restored selection wins")
			fresh.Selectable = false
			left.Visible = false
			left.Visible = true
			c.controls.flush()
			eq(gui.SelectedObject, left.children[1], "a selection on a switched off button does not count")
			other.Visible = true
			c.controls.flush()
			eq(gui.SelectedObject, other.children[1], "any other panel takes the selection as before")
			other.Visible = false
			c.controls.flush()
			c.controls.select(left.children[2])
			c.controls.prefer("KeyboardAndMouse")
			eq(gui.SelectedObject, nil, "the mouse clears it in every panel, not only the top one")
		end,
	},
	{
		name = "input: prompts are off only with a gamepad and an open items panel, and get their old value back",
		run = function(s)
			local c = newClient(s)
			local prompts = c.controls.prompts
			local function panel(items: boolean): any
				local frame = c.frame(false, { { 0, 0 } })
				c.module.registerPanel({ frame = frame, close = function() end, items = items })
				return frame
			end
			local items, second, other = panel(true), panel(true), panel(false)
			items.Visible = true
			eq(prompts.Enabled, true, "mouse")
			c.controls.prefer("Gamepad")
			eq(prompts.Enabled, false, "the gamepad is used while it is open")
			c.controls.prefer("Touch")
			eq(prompts.Enabled, true, "touch")
			c.controls.prefer("Gamepad")
			second.Visible = true
			items.Visible = false
			eq(prompts.Enabled, false, "one is still open")
			second.Visible = false
			eq(prompts.Enabled, true, "closed")
			other.Visible = true
			eq(prompts.Enabled, true, "not for another panel")
			items.Visible = true
			eq(prompts.Enabled, false, "open again")
			items.Destroying:Fire()
			eq(prompts.Enabled, true, "destroyed")
			prompts.Enabled = false -- somebody else had them off before
			second.Visible = true
			second.Visible = false
			eq(prompts.Enabled, false, "the previous value, not true")
			for _, path in ipairs(s.list("src")) do
				if path ~= "src/client/EldoriaInput.luau" then
					assert(not has(s.read(path), "ProximityPromptService"), path .. ": EldoriaInput owns it")
				end
			end
		end,
	},
	{
		name = "input: D-pad shortcuts are off while a button is selected, their keyboard keys are not",
		run = function(s)
			local c = newClient(s)
			c.watch("inventory")
			c.controls.tap("DPadDown")
			eq(c.take(), "inventory+ inventory-", "shortcut")
			c.controls.select(c.frame(true, { { 0, 0 } }).children[1])
			c.controls.tap("DPadDown")
			eq(c.take(), "", "moves the selection")
			c.controls.tap("B")
			eq(c.take(), "inventory+ inventory-", "keyboard")
		end,
	},
	{
		name = "input: a bound button is down while the finger is; hiding it, a panel or leaving touch interrupts it",
		run = function(s)
			local c = newClient(s)
			c.controls.prefer("Touch")
			local M = c.module
			c.watch("attack")
			c.watch("block")
			local attack, block = c.frame(true), c.frame(true)
			M.bindButton("attack", attack)
			local handle = M.bindButton("block", block)
			c.controls.finger(attack, true)
			c.controls.finger(attack, false)
			eq(c.take(), "attack+ attack-", "keyless action")
			c.controls.finger(block, true)
			assert(M.isHeld("block"), "held")
			block.Visible = false
			eq(c.take(), "block+ block!", "hidden")
			c.controls.finger(block, false)
			block.Visible = true
			eq(c.take(), "", "no second release")
			local panel = c.frame(false, nil, true)
			c.controls.finger(block, true)
			panel.Visible = true
			eq(c.take(), "block+ block!", "panel")
			assert(not M.gameplayAllowed() and M.windowOpen(), "state")
			c.controls.finger(block, false)
			c.controls.finger(block, true)
			eq(c.take(), "", "off")
			c.controls.finger(block, false)
			panel.Visible = false
			c.controls.finger(block, true)
			c.controls.prefer("Gamepad")
			eq(c.take(), "block+ block!", "touch is over")
			c.controls.finger(block, false)
			c.controls.key("ButtonL2", true)
			c.controls.prefer("KeyboardAndMouse")
			c.controls.key("ButtonL2", false)
			eq(c.take(), "block+ block-", "a key does not end with the mode")
			handle.Disconnect()
			c.controls.finger(block, true)
			eq(c.take(), "", "unbound")
			assert(not pcall(M.bindButton, "map", block), "the map has no action here")
		end,
	},
	{
		name = "input: from touch to gamepad with items panels open: the finger ends, prompts go off, one change is told",
		run = function(s)
			local c = newClient(s)
			c.controls.prefer("Touch")
			local M, prompts = c.module, c.controls.prompts
			c.watch("inventory")
			local button = c.frame(true)
			M.bindButton("inventory", button) -- its context stays on beside an open panel
			local grid, loot = c.frame(false, { { 0, 0 } }), c.frame(false, { { 500, 0 } })
			for _, frame in ipairs({ grid, loot }) do
				M.registerPanel({ frame = frame, close = function() end, items = true })
				frame.Visible = true
			end
			c.controls.flush()
			local told = {}
			M.onChanged(function()
				table.insert(told, M.mode() .. " " .. tostring(prompts.Enabled))
			end)
			c.controls.finger(button, true)
			c.controls.prefer("Gamepad")
			eq(c.take(), "inventory+ inventory!", "the finger")
			eq(table.concat(told, ", "), "gamepad false", "prompts are off when the change is told")
			c.controls.flush()
			assert(c.controls.gui.SelectedObject ~= nil, "a button is selected")
			c.controls.select(grid.children[1]) -- not in the panel opened last
			c.controls.prefer("Touch")
			eq(c.controls.gui.SelectedObject, nil, "no selection with touch")
			eq(prompts.Enabled, true, "prompts are back")
			eq(told[#told], "touch true", "touch is told")
		end,
	},
	{
		name = "input: a latch presses on the first tap, releases on the second, and is interrupted like a held key",
		run = function(s)
			local c = newClient(s)
			c.controls.prefer("Touch")
			local M = c.module
			c.watch("sprint")
			local button = c.frame(true)
			rawset(button, "Activated", s.fakes.newSignal())
			local handle = M.latch("sprint", button)
			local function tap()
				button.Activated:Fire()
			end
			tap()
			eq(c.take(), "sprint+", "on")
			assert(M.isHeld("sprint"), "held")
			tap()
			eq(c.take(), "sprint-", "off")
			local panel = c.frame(false, nil, true)
			for label, stop in pairs({
				panel = function()
					panel.Visible = true
					panel.Visible = false
				end,
				focus = function()
					c.input.WindowFocusReleased:Fire()
				end,
				hidden = function()
					button.Visible = false
					button.Visible = true
				end,
				["tool change or death"] = function()
					M.interrupt("sprint")
				end,
				["no touch any more"] = function()
					c.controls.prefer("KeyboardAndMouse")
					c.controls.prefer("Touch")
				end,
			}) do
				tap()
				stop()
				eq(c.take(), "sprint+ sprint!", label)
				assert(not M.isHeld("sprint"), label .. ": not held")
			end
			panel.Visible = true
			tap()
			eq(c.take(), "", "not with a panel")
			panel.Visible = false
			tap()
			handle.Disconnect()
			tap()
			eq(c.take(), "sprint+ sprint!", "disconnected")
		end,
	},
	{
		name = "input: onChanged tells the mode, gameplay and window changes once each; listened knows the listeners",
		run = function(s)
			local c = newClient(s)
			local M, told = c.module, 0
			local handle = M.onChanged(function()
				told += 1
			end)
			told = 0
			c.controls.prefer("Touch")
			eq(told, 1, "mode")
			local panel = c.frame(false, nil, true)
			eq(told, 1, "a hidden panel changes nothing")
			panel.Visible = true
			eq(told, 2, "open")
			panel.Visible = false
			eq(told, 3, "closed")
			c.controls.select(c.frame(true, { { 0, 0 } }).children[1])
			eq(told, 4, "selection")
			assert(not M.gameplayAllowed() and not M.windowOpen(), "a selection is no window")
			handle.Disconnect()
			c.controls.select(nil)
			eq(told, 4, "gone")
			assert(not M.listened("quests"), "nobody")
			c.watch("quests")
			assert(M.listened("quests"), "somebody")
		end,
	},
	{
		name = "input: trigger is one short press under the rules of its context, also for the map",
		run = function(s)
			local c = newClient(s)
			eq(c.module.trigger("inventory"), false, "nobody listens")
			c.watch("inventory")
			c.watch("special")
			c.watch("map")
			eq(c.module.trigger("inventory"), true, "menus")
			eq(c.module.trigger("map"), true, "map")
			eq(c.module.trigger("special"), true, "gameplay")
			eq(c.take(), "inventory+ inventory- map+ map- special+ special-", "listeners")
			c.controls.select(c.frame(true, { { 0, 0 } }).children[1])
			eq(c.module.trigger("inventory"), true, "a menu button works while something is selected")
			eq(c.module.trigger("special"), false, "gameplay is off then")
			c.controls.select(nil)
			c.textBox = {}
			eq(c.module.trigger("map"), false, "typing")
			c.textBox = nil
			c.controls.key("DPadUp", true)
			eq(c.module.trigger("special"), false, "already held")
		end,
	},
	{
		name = "input: mode, cursor and aim follow PreferredInput; no script asks GetLastInputType any more",
		run = function(s)
			local c = newClient(s)
			local M = c.module
			eq(M.mode(), "mouse", "keyboard and mouse")
			assert(M.cursorLocked() and M.aimReady(), "locked")
			c.alt = true
			assert(not M.cursorLocked() and not M.aimReady(), "Alt frees the cursor")
			for name, mode in pairs({ Gamepad = "gamepad", MicroGamepad = "gamepad", Touch = "touch" }) do
				c.controls.prefer(name)
				eq(M.mode(), mode, name)
				assert(not M.cursorLocked(), name .. ": no cursor to lock")
				assert(M.aimReady(), name .. ": aims without one, Alt or not")
			end
			local panel = c.frame(true, nil, true)
			assert(M.panelOpen() and not M.aimReady(), "not with a panel")
			panel.Visible = false
			assert(M.aimReady(), "closed")
			c.controls.prefer("KeyboardAndMouse")
			c.input.MouseEnabled = false
			eq(M.mode(), "touch", "a keyboard without a mouse")
			for _, path in ipairs(s.list("src/client")) do
				assert(not has(s.read(path), "GetLastInputType"), path .. " uses EldoriaInput.mode")
			end
		end,
	},
	{
		name = "input: every action has a listener, and a converted script reads no key by itself",
		run = function(s)
			local all = ""
			for _, path in ipairs(s.list("src/client")) do
				if
					path ~= "src/client/EldoriaInput.luau"
					and path ~= "src/client/EldoriaTouchHud.client.luau"
				then
					all ..= s.read(path)
				end
			end
			-- The touch HUD only follows the other actions; the touch-only ones are its own.
			local touchHud = s.read("src/client/EldoriaTouchHud.client.luau")
			for _, action in ipairs(s.map.ACTIONS) do
				if action.touch then
					assert(
						has(touchHud, 'EldoriaInput.on("' .. action.name .. '"'),
						action.name .. " has no listener"
					)
				-- back, itemsPrevious, itemsNext and useOrInventory are handled in EldoriaInput itself.
				elseif
					not action.name:match("^hotbar%d$")
					and not table.find(
						{ "back", "itemsPrevious", "itemsNext", "useOrInventory" },
						action.name
					)
				then
					assert(
						has(all, 'EldoriaInput.on("' .. action.name .. '"'),
						action.name .. " has no listener"
					)
				end
			end
			assert(has(all, 'EldoriaInput.on("hotbar" .. slot'), "hotbar slots")
			for _, name in ipairs({
				"Dodge.client",
				"Sprint.client",
				"Stance.client",
				"SpearThrow.client",
				"SpellCast.client",
				"Hotbar.client",
				"Client.client",
				"Quests.client",
				"CharacterSheet",
				"Achievements.client",
				"RealmExit.client",
			}) do
				local source = s.read("src/client/Eldoria" .. name .. ".luau")
				assert(not has(source, "InputBegan") and not has(source, "KeyCode"), name .. " reads a key")
			end
		end,
	},
	{
		name = "panels: everything a menu can open has a close that needs no keyboard: a button and Back",
		run = function(s)
			local grid = 'if child.Name == "InventoryGridPanel" or child.Name == "EquipmentPanel" then'
			-- panel -> its file, the wiring of its close button, its registration for Back
			local panels: { [string]: { string } } = {
				inventory = { "EldoriaClient.client", "{ invPanel, invClose }", grid },
				loot = { "EldoriaClient.client", "invGridCtl.closeLoot()", 'child.Name == "LootPanel" then' },
				["crafting, fallback"] = {
					"EldoriaClient.client",
					"{ craftPanel, craftClose }",
					"frame = panel, close = close",
				},
				crafting = {
					"EldoriaCharacterSheet",
					"craftClose.MouseButton1Click:Connect(closeCraft)",
					"frame = craft, close = closeCraft",
				},
				character = {
					"EldoriaCharacterSheet",
					"sheetClose.MouseButton1Click:Connect(closeSheet)",
					"frame = sheet, close = closeSheet",
				},
				look = {
					"EldoriaLookPanel",
					"close.MouseButton1Click:Connect(hide)",
					"frame = panel, close = hide",
				},
				quests = {
					"EldoriaQuests.client",
					"closeButton.Activated:Connect(close)",
					"frame = panel, close = close",
				},
				achievements = {
					"EldoriaAchievements.client",
					"closeButton.Activated:Connect(close)",
					"frame = panel, close = close",
				},
				["realm exit"] = { "EldoriaRealmExit.client", '"Stay"', "frame = dialog" },
				settlement = { "EldoriaSettlement.client", "close", "frame = panel, close = close" },
				map = {
					"EldoriaNavigation.client",
					"MapView.create(",
					"frame = mapView.frame, close = mapView.close",
				},
			}
			for name, entry in pairs(panels) do
				local source = s.read("src/client/" .. entry[1] .. ".luau")
				assert(has(source, "EldoriaInput.registerPanel({"), name .. ": Back")
				assert(has(source, entry[2]), name .. ": close button")
				assert(has(source, entry[3]), name .. ": registration")
			end
			local map = s.read("src/client/NavigationMapView.luau")
			assert(has(map, "self.frame = backdrop"), "map frame")
			assert(
				map:match("[Cc]lose%w*%.Activated:Connect") or map:match("[Cc]lose%w*%.MouseButton1Click"),
				"map X"
			)
			assert(
				s.read("src/client/EldoriaInventoryGrid.luau"):match("[Cc]lose"),
				"the grid has its own button"
			)
			-- The only close of the achievements window that is not a key: at least 44 px for a finger.
			local width, height = s.read("src/client/EldoriaAchievements.client.luau")
				:match("closeButton%.Size = UDim2%.fromOffset%((%d+), (%d+)%)")
			assert(tonumber(width) >= 44 and tonumber(height) >= 44, "touch size")
		end,
	},
}

return cases
