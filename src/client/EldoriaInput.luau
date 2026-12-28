--[[
	Eldoria - the one client input layer (docs/CONTROLS.md). ModuleScript; requiring it does nothing, the first call of
	on, trigger or registerPanel starts it for the rest of the session.

	The key map is InputMap, the decisions are InputRules and MouseAim. This module creates the Input Action System
	instances (InputContext, InputAction, InputBinding; Sink = false, so Tools and the default scripts keep their input)
	and turns the contexts on and off:
	  EldoriaGameplay  off while a panel tagged EldoriaCursorPanel or a registered panel is open, a text box has the
	                   focus, the Roblox menu is open or a button is selected with the gamepad
	  EldoriaMenus     off only for a text box and the Roblox menu, so a key can close its own panel; its D-pad shortcuts
	                   are actions of their own ("<name>Pad") and also off while a button is selected
	  EldoriaBack      ButtonB, on only while a registered panel is open
	  EldoriaItems     ButtonX, ButtonY, L1 and R1, on only while an items panel is open. L1 and R1 move the selection
	                   between the open items panels. With a gamepad the proximity prompts are off meanwhile, because
	                   they use the same buttons: this module is the only writer of ProximityPromptService.Enabled.

	  on(name, pressed, released?)   several listeners per action; returns { Disconnect }. released(interrupted) follows
	                                 every press once: interrupted = true when the context went off or the window lost the
	                                 focus while the key was held. The key has to be pressed again then.
	  trigger(name)                  for on-screen buttons: runs the listeners as one short press; false when not allowed
	  registerPanel({ frame, close, first?, items? })  Back closes the panel opened last; with a gamepad `first` is
	                                 selected, or else its first button in reading order. items = true: an inventory,
	                                 equipment or loot window; opening one leaves a selection inside another alone.
	                                 Returns { Disconnect }; a destroyed frame unregisters itself.
	  bindButton(name, button)       an on-screen button of an action, down as long as the finger is on it. Hiding the button
	                                 interrupts the action. Returns { Disconnect }.
	  latch(name, button)            a tap presses the action, the next tap releases it (sprint, bow draw). Everything that
	                                 interrupts a held key interrupts it too, and so does hiding the button.
	  isHeld(name), interrupt(name)  the action is pressed; end it as interrupted (tool change, death, a refused draw)
	  listened(name)                 a script listens to the action, so a button for it does something
	  gameplayAllowed()              actions of EldoriaGameplay may start
	  windowOpen()                   a tagged or registered panel is open
	  onChanged(fn)                  runs after mode(), gameplayAllowed() or windowOpen() changed; returns { Disconnect }
	  mode()                         "mouse" | "gamepad" | "touch" (UserInputService.PreferredInput)
	  panelOpen(), cursorLocked()    the cursor rule of EldoriaMovement
	  aimReady()                     a cast, throw or shot may aim now (MouseAim.aimReady)

	Leaving touch (PreferredInput) interrupts what was pressed in touch mode. Keyboard use was smoke-tested in Studio;
	a real gamepad and a real touch screen are UNVERIFIED.
]]

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local InputMap = require(Eldoria:WaitForChild("InputMap"))
local InputRules = require(Eldoria:WaitForChild("InputRules"))
local MouseAim = require(Eldoria:WaitForChild("MouseAim"))

local CURSOR_TAG = "EldoriaCursorPanel"
-- Above the default scripts. Gameplay is handled before Back: the ButtonB that closes a panel must not also dodge.
local PRIORITY = {
	[InputMap.GAMEPLAY] = 2002,
	[InputMap.MENUS] = 2001,
	[InputMap.BACK] = 2000,
	[InputMap.ITEMS] = 1999,
}

local EldoriaInput = {}

local started = false
local contexts = {} -- [context name] = InputContext
local inputs = {} -- [action name] = InputAction, without the D-pad shortcuts
local padShortcuts = {} -- InputActions of the D-pad in EldoriaMenus
local listeners = {} -- [action name] = { { pressed, released } }
local held = {} -- [action name] = context name, from the press to the release
local touched = {} -- [action name] = true: held, pressed in touch mode
local changeListeners = {}
local shownState = nil -- mode, gameplay and window as last told to changeListeners
local openPanels = {} -- registered panels that are visible, oldest first
local robloxMenu = false -- the Roblox menu is open
local leftBox = nil -- the text box that is just losing the focus: GetFocusedTextBox may still name it
local selected = nil -- GuiService.SelectedObject as last seen
local promptsBefore = nil -- ProximityPromptService.Enabled before it was switched off here; nil = not switched off

-- ========================= State =========================

function EldoriaInput.mode()
	return MouseAim.mode(UserInputService.PreferredInput.Name, UserInputService.MouseEnabled)
end

function EldoriaInput.panelOpen()
	local flags = {}
	for _, instance in ipairs(CollectionService:GetTagged(CURSOR_TAG)) do
		if instance:IsA("GuiObject") then
			table.insert(flags, instance.Visible)
		end
	end
	return MouseAim.anyVisible(flags)
end

local function altHeld()
	return UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt)
end

function EldoriaInput.cursorLocked()
	return MouseAim.shouldLockCursor(EldoriaInput.mode() == "mouse", altHeld(), EldoriaInput.panelOpen())
end

function EldoriaInput.aimReady()
	return MouseAim.aimReady(EldoriaInput.mode(), altHeld(), EldoriaInput.panelOpen())
end

local function itemsOpen()
	for _, panel in ipairs(openPanels) do
		if panel.items then
			return true
		end
	end
	return false
end

local function updatePrompts()
	local block = itemsOpen() and EldoriaInput.mode() == "gamepad"
	if block and promptsBefore == nil then
		promptsBefore = ProximityPromptService.Enabled
		ProximityPromptService.Enabled = false
	elseif not block and promptsBefore ~= nil then
		ProximityPromptService.Enabled = promptsBefore
		promptsBefore = nil
	end
end

local function currentState()
	local box = UserInputService:GetFocusedTextBox()
	return {
		typing = box ~= nil and box ~= leftBox,
		robloxMenu = robloxMenu,
		cursorPanel = EldoriaInput.panelOpen(),
		registeredPanel = #openPanels > 0,
		itemsPanel = itemsOpen(),
		selection = GuiService.SelectedObject ~= nil,
	}
end

function EldoriaInput.gameplayAllowed()
	return InputRules.allowed(InputMap, InputMap.GAMEPLAY, currentState())
end

function EldoriaInput.windowOpen()
	return #openPanels > 0 or EldoriaInput.panelOpen()
end

local function tellChanges()
	local state = table.concat({
		EldoriaInput.mode(),
		tostring(EldoriaInput.gameplayAllowed()),
		tostring(EldoriaInput.windowOpen()),
	}, " ")
	if state == shownState then
		return
	end
	shownState = state
	for _, fn in ipairs(table.clone(changeListeners)) do
		task.spawn(fn)
	end
end

-- ========================= Actions =========================

local function tell(name, event, argument)
	for _, listener in ipairs(table.clone(listeners[name] or {})) do
		if listener[event] then
			task.spawn(listener[event], argument) -- one failing listener does not stop the others
		end
	end
end

local function release(name, interrupted)
	if held[name] then
		held[name] = nil
		touched[name] = nil
		tell(name, "released", interrupted)
	end
end

-- The state is asked again here: a signal that turns the context off may come later than the key.
local function press(name, context, isShortcut)
	local state = currentState()
	if held[name] or not InputRules.allowed(InputMap, context, state) or (isShortcut and state.selection) then
		return
	end
	held[name] = context
	touched[name] = EldoriaInput.mode() == "touch" or nil
	tell(name, "pressed")
end

local function refresh()
	local state = currentState()
	for name, context in pairs(contexts) do
		local on = InputRules.allowed(InputMap, name, state)
		if not on then
			for action, owner in pairs(table.clone(held)) do
				if owner == name then
					release(action, true)
				end
			end
		end
		context.Enabled = on
	end
	for _, shortcut in ipairs(padShortcuts) do
		shortcut.Enabled = not state.selection
	end
	updatePrompts()
	tellChanges()
end

local function newAction(action, name, keys, isShortcut)
	local input = Instance.new("InputAction")
	input.Name = name
	input.Type = Enum.InputActionType.Bool
	for _, key in ipairs(keys) do
		local binding = Instance.new("InputBinding")
		binding.Name = key
		binding.KeyCode = Enum.KeyCode[key]
		binding.Parent = input
	end
	input.Pressed:Connect(function()
		press(action.name, action.context, isShortcut)
	end)
	input.Released:Connect(function()
		release(action.name, false)
	end)
	input.Parent = contexts[action.context]
	if isShortcut then
		table.insert(padShortcuts, input)
	else
		inputs[action.name] = input
	end
end

local function createActions()
	for name, priority in pairs(PRIORITY) do
		local context = Instance.new("InputContext")
		context.Name = name
		context.Priority = priority
		context.Sink = false
		context.Enabled = false
		contexts[name] = context
	end
	for _, action in ipairs(InputMap.ACTIONS) do
		if contexts[action.context] then
			local isShortcut = action.context == InputMap.MENUS and InputRules.isDPad(action.gamepad)
			local keys = {}
			if action.keyboard then
				table.insert(keys, action.keyboard)
			end
			if action.gamepad and not isShortcut then
				table.insert(keys, action.gamepad)
			end
			if #keys > 0 or action.touch then
				newAction(action, action.name, keys, false)
			end
			if isShortcut then
				newAction(action, action.name .. "Pad", { action.gamepad }, true)
			end
		end
	end
	for _, context in pairs(contexts) do
		context.Parent = ReplicatedStorage
	end
end

-- ========================= Gamepad selection =========================

-- Shown inside the panel: the object and everything between it and the panel is visible.
local function shownIn(object, frame)
	while object ~= frame do
		if object == nil or (object:IsA("GuiObject") and not object.Visible) then
			return false
		end
		object = object.Parent
	end
	return true
end

-- `first` of the panel or its first shown button in reading order; nil when nothing in it can be selected.
local function firstButton(panel)
	if panel.first then
		return panel.first
	end
	local buttons, positions = {}, {}
	for _, object in ipairs(panel.frame:GetDescendants()) do
		if object:IsA("GuiButton") and object.Selectable and shownIn(object, panel.frame) then
			table.insert(buttons, object)
			table.insert(positions, { x = object.AbsolutePosition.X, y = object.AbsolutePosition.Y })
		end
	end
	local first = InputRules.first(positions)
	return first and buttons[first]
end

-- The open items panel with the selection, nil when it is elsewhere or on a button that is hidden or switched off.
local function itemsPanelWithSelection()
	local object = GuiService.SelectedObject
	for _, panel in ipairs(openPanels) do
		if
			panel.items
			and object
			and object:IsDescendantOf(panel.frame)
			and object.Selectable
			and shownIn(object, panel.frame)
		then
			return panel
		end
	end
	return nil
end

-- Deferred, because most panels become visible before they are filled. Items panels open side by side: the first one
-- gets the selection although another one opened after it, and a selection inside any of them stays.
local function selectFirst(panel)
	if EldoriaInput.mode() ~= "gamepad" then
		return
	end
	task.defer(function()
		local top = InputRules.top(openPanels)
		local beside = top and top.items and panel.items and table.find(openPanels, panel)
		if (top ~= panel and not beside) or EldoriaInput.mode() ~= "gamepad" then
			return
		end
		if panel.items and itemsPanelWithSelection() then
			return
		end
		local button = firstButton(panel)
		if button then
			GuiService.SelectedObject = button
		end
	end)
end

-- L1 and R1: the selection moves to the next open items panel, from left to right on the screen. A panel in which
-- nothing can be selected (the grid moved off a small screen) is left out.
local function switchItemsPanel(step)
	if EldoriaInput.mode() ~= "gamepad" then
		return
	end
	local list = {}
	for order, panel in ipairs(openPanels) do
		local button = panel.items and firstButton(panel)
		if button then
			local x = panel.frame.AbsolutePosition.X
			table.insert(list, { panel = panel, button = button, x = x, order = order })
		end
	end
	table.sort(list, function(a, b)
		if a.x ~= b.x then
			return a.x < b.x
		end
		return a.order < b.order
	end)
	local with, current = itemsPanelWithSelection(), nil
	for index, entry in ipairs(list) do
		if entry.panel == with then
			current = index
		end
	end
	local index = InputRules.cycle(#list, current, step)
	if index and index ~= current then
		GuiService.SelectedObject = list[index].button
	end
end

local function clearSelection(panel)
	local object = GuiService.SelectedObject
	if object and object:IsDescendantOf(panel.frame) then
		GuiService.SelectedObject = nil
	end
end

local function onSelection()
	local before = selected
	selected = GuiService.SelectedObject
	refresh()
	-- The selected button was destroyed, for example by a redraw of the panel. A player who ends the selection himself
	-- leaves the button in place, and nothing is selected again. Not only in the top panel: items panels are open side by
	-- side. A destroyed button is a descendant of none.
	local top = InputRules.top(openPanels)
	if not top or not before or selected then
		return
	end
	for _, panel in ipairs(openPanels) do
		if (panel == top or panel.items) and before:IsDescendantOf(panel.frame) then
			return
		end
	end
	selectFirst(top)
end

local function onPreferredInput()
	updatePrompts()
	if EldoriaInput.mode() ~= "touch" then
		for name in pairs(table.clone(touched)) do
			release(name, true)
		end
	end
	local top = InputRules.top(openPanels)
	if top and EldoriaInput.mode() ~= "gamepad" then
		for _, panel in ipairs(table.clone(openPanels)) do
			clearSelection(panel)
		end
	elseif top and not GuiService.SelectedObject then
		selectFirst(top)
	end
	tellChanges()
end

-- ========================= Start =========================

local function watchTagged(instance)
	if instance:IsA("GuiObject") then
		instance:GetPropertyChangedSignal("Visible"):Connect(refresh) -- ends with the instance
	end
	refresh()
end

local function start()
	if started then
		return
	end
	started = true
	createActions()
	EldoriaInput.on("back", function()
		local top = InputRules.top(openPanels)
		if top then
			top.close()
		end
	end)
	EldoriaInput.on("itemsPrevious", function()
		switchItemsPanel(-1)
	end)
	EldoriaInput.on("itemsNext", function()
		switchItemsPanel(1)
	end)
	CollectionService:GetInstanceAddedSignal(CURSOR_TAG):Connect(watchTagged)
	CollectionService:GetInstanceRemovedSignal(CURSOR_TAG):Connect(refresh)
	for _, instance in ipairs(CollectionService:GetTagged(CURSOR_TAG)) do
		watchTagged(instance)
	end
	UserInputService.TextBoxFocused:Connect(function()
		leftBox = nil
		refresh()
	end)
	UserInputService.TextBoxFocusReleased:Connect(function(box)
		leftBox = box
		refresh()
	end)
	UserInputService.WindowFocusReleased:Connect(function()
		for name in pairs(table.clone(held)) do
			release(name, true)
		end
	end)
	GuiService.MenuOpened:Connect(function()
		robloxMenu = true
		refresh()
	end)
	GuiService.MenuClosed:Connect(function()
		robloxMenu = false
		refresh()
	end)
	GuiService:GetPropertyChangedSignal("SelectedObject"):Connect(onSelection)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(onPreferredInput)
	robloxMenu, selected = GuiService.MenuIsOpen, GuiService.SelectedObject
	refresh()
end

-- ========================= Interface =========================

function EldoriaInput.on(name, pressed, released)
	assert(InputMap.get(name), "unknown input action " .. tostring(name))
	start()
	local listener = { pressed = pressed, released = released }
	listeners[name] = listeners[name] or {}
	table.insert(listeners[name], listener)
	return {
		Disconnect = function()
			local at = table.find(listeners[name], listener)
			if at then
				table.remove(listeners[name], at)
			end
		end,
	}
end

function EldoriaInput.trigger(name)
	local action = InputMap.get(name)
	assert(action, "unknown input action " .. tostring(name))
	start()
	if
		held[name]
		or #(listeners[name] or {}) == 0
		or not InputRules.allowed(InputMap, action.context, currentState())
	then
		return false
	end
	tell(name, "pressed")
	tell(name, "released", false)
	return true
end

function EldoriaInput.isHeld(name)
	return held[name] ~= nil
end

function EldoriaInput.interrupt(name)
	release(name, true)
end

function EldoriaInput.listened(name)
	return #(listeners[name] or {}) > 0
end

function EldoriaInput.onChanged(fn)
	start()
	table.insert(changeListeners, fn)
	return {
		Disconnect = function()
			local at = table.find(changeListeners, fn)
			if at then
				table.remove(changeListeners, at)
			end
		end,
	}
end

local function interruptWhenHidden(name, button)
	return button:GetPropertyChangedSignal("Visible"):Connect(function()
		if not button.Visible then
			release(name, true)
		end
	end)
end

function EldoriaInput.bindButton(name, button)
	start()
	local input = assert(inputs[name], "no input action for a button: " .. tostring(name))
	local binding = Instance.new("InputBinding")
	binding.Name = "Button"
	binding.UIButton = button
	binding.Parent = input
	local hidden = interruptWhenHidden(name, button)
	return {
		Disconnect = function()
			hidden:Disconnect()
			binding:Destroy()
			release(name, true)
		end,
	}
end

function EldoriaInput.latch(name, button)
	local action = assert(InputMap.get(name), "unknown input action " .. tostring(name))
	start()
	local tapped = button.Activated:Connect(function()
		if held[name] then
			release(name, false)
		else
			press(name, action.context, false)
		end
	end)
	local hidden = interruptWhenHidden(name, button)
	return {
		Disconnect = function()
			tapped:Disconnect()
			hidden:Disconnect()
			release(name, true)
		end,
	}
end

function EldoriaInput.registerPanel(options)
	start()
	local panel = {
		frame = options.frame,
		close = options.close,
		first = options.first,
		items = options.items == true,
	}
	local connections = {}
	local isOpen = false

	local function setOpen(open)
		if open == isOpen then
			return
		end
		isOpen = open
		if open then
			InputRules.open(openPanels, panel)
			selectFirst(panel)
		else
			InputRules.close(openPanels, panel)
			clearSelection(panel)
			local below = InputRules.top(openPanels)
			if below then
				selectFirst(below)
			end
		end
		refresh()
	end

	local function disconnect()
		for _, connection in ipairs(connections) do
			connection:Disconnect()
		end
		table.clear(connections)
		setOpen(false)
	end

	connections = {
		panel.frame:GetPropertyChangedSignal("Visible"):Connect(function()
			setOpen(panel.frame.Visible)
		end),
		panel.frame.Destroying:Connect(disconnect),
	}
	setOpen(panel.frame.Visible)
	return { Disconnect = disconnect }
end

return EldoriaInput
