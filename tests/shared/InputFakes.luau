--!strict
-- The Input Action System side of a fake client: runs the REAL src/client/EldoriaInput.luau on fake contexts, actions
-- and bindings, and plays the engine (keys fire the actions of enabled contexts; turning a context or action off releases
-- what is held in it, as measured in Studio). Not engine semantics beyond that: signals fire at once.
--
-- install({ load, newSignal, enum, modules = { InputMap, InputRules, MouseAim }, input, collection?, storage?, spawn? })
--   input = the fake UserInputService: MouseEnabled, IsKeyDown, GetFocusedTextBox and its signals; missing ones are added
--   (also GetConnectedGamepads / GetGamepadState; .stick(x, y, pad?) deflects the left stick, Gamepad1 by default)
--   workspace? = what EldoriaInput sees as workspace (GetDescendants, DescendantAdded, DescendantRemoving)
--   controls.heldFires = true: a context turned on while a key is down fires Pressed (engine variant)
--   controls.beganLast = true: InputBegan arrives after the actions, not before
-- returns { module, gui (fake GuiService), prompts (fake ProximityPromptService), finger(button, down) (InputBinding.UIButton), key(name, down), tap(name), prefer(name), select(object), listeners(action),
--   contexts, flush() (runs what was deferred), stick(x, y, pad?) }
-- stub(overrides?)  an EldoriaInput for scripts whose input is not under test; .press(name), .release(name, interrupted)

local InputFakes = {}

local MODULE = "src/client/EldoriaInput.luau"

-- Runs `fn` after every real change of a property.
local function observed(data: any, changed: (key: string) -> ()): any
	return setmetatable({}, {
		__index = data,
		__newindex = function(_: any, key: string, value: any)
			if data[key] ~= value then
				data[key] = value
				changed(key)
			end
		end,
	})
end

function InputFakes.install(p: any): any
	local Enum = p.enum
	local controls: any = { contexts = {} }
	local deferred: { () -> () } = {}
	local down: { [any]: boolean } = {} -- pressed InputActions
	local keysDown: { [any]: boolean? } = {}
	local counts: { [string]: number } = {}

	local function properties(target: any)
		local signals: any = {}
		function target.GetPropertyChangedSignal(_: any, name: string): any
			signals[name] = signals[name] or p.newSignal()
			return signals[name]
		end
	end

	local function letGo(action: any)
		if down[action] then
			down[action] = nil
			action.Released:Fire()
		end
	end

	local function newInstance(className: string): any
		local data: any = { ClassName = className, Name = className, Enabled = true, children = {} }
		if className == "InputAction" then
			data.Pressed, data.Released = p.newSignal(), p.newSignal()
		end
		local inst: any
		inst = observed(data, function(key: string)
			if key == "Parent" then
				table.insert(
					if className == "InputContext" then controls.contexts else data.Parent.children,
					inst
				)
			elseif key == "Enabled" and not data.Enabled then
				for _, action in ipairs(if className == "InputContext" then data.children else { inst }) do
					letGo(action)
				end
			elseif key == "Enabled" and className == "InputContext" and controls.heldFires then
				for _, action in ipairs(data.children) do
					for _, binding in ipairs(action.children) do
						if keysDown[binding.KeyCode] and action.Enabled and not down[action] then
							down[action] = true
							action.Pressed:Fire()
						end
					end
				end
			end
		end)
		function data.Destroy()
			local siblings = data.Parent and data.Parent.children
			local at = siblings and table.find(siblings, inst)
			if at then
				table.remove(siblings, at)
			end
		end
		return inst
	end

	local input = p.input
	properties(input)
	input.PreferredInput = input.PreferredInput or Enum.PreferredInput.KeyboardAndMouse
	for _, name in ipairs({
		"TextBoxFocused",
		"TextBoxFocusReleased",
		"WindowFocusReleased",
		"InputBegan",
		"InputEnded",
		"GamepadDisconnected",
	}) do
		input[name] = input[name] or p.newSignal()
	end
	local guiData: any = { MenuIsOpen = false, MenuOpened = p.newSignal(), MenuClosed = p.newSignal() }
	properties(guiData)
	-- Gamepad state: a pad is connected once its stick was set; GetGamepadState lists only that stick.
	local pads: { any } = {}
	local sticks: { [any]: any } = {}
	input.GetConnectedGamepads = input.GetConnectedGamepads
		or function(): { any }
			return table.clone(pads)
		end
	input.GetGamepadState = input.GetGamepadState
		or function(_: any, pad: any): { any }
			return { sticks[pad] }
		end
	function controls.stick(x: number, y: number, name: string?)
		local pad = Enum.UserInputType[name or "Gamepad1"]
		if not sticks[pad] then
			table.insert(pads, pad)
		end
		sticks[pad] = { KeyCode = Enum.KeyCode.Thumbstick1, Position = { X = x, Y = y } }
	end
	local gui = observed(guiData, function(key: string)
		guiData:GetPropertyChangedSignal(key):Fire()
	end)
	controls.gui = gui
	controls.prompts = p.prompts or { Enabled = true }
	controls.prompts.PromptShown = controls.prompts.PromptShown or p.newSignal()
	controls.prompts.PromptHidden = controls.prompts.PromptHidden or p.newSignal()
	local world = p.workspace
		or {
			GetDescendants = function(): { any }
				return {}
			end,
			DescendantAdded = p.newSignal(),
			DescendantRemoving = p.newSignal(),
		}
	local collection = p.collection or {
		GetTagged = function(): { any }
			return {}
		end,
	}
	collection.GetInstanceAddedSignal = collection.GetInstanceAddedSignal or p.newSignal
	collection.GetInstanceRemovedSignal = collection.GetInstanceRemovedSignal or p.newSignal
	collection.HasTag = collection.HasTag
		or function(_: any, instance: any, tag: string): boolean
			return instance.tags ~= nil and instance.tags[tag] == true
		end

	local folder = {
		WaitForChild = function(_: any, name: string): any
			return assert(p.modules[name], "no shared module " .. name)
		end,
	}
	local services: any = {
		CollectionService = collection,
		GuiService = gui,
		ProximityPromptService = controls.prompts,
		ReplicatedStorage = {
			WaitForChild = function(): any
				return folder
			end,
		},
		UserInputService = input,
	}
	local module = p.load(MODULE, {
		game = {
			GetService = function(_: any, name: string): any
				return assert(services[name], "no fake service " .. name)
			end,
		},
		require = function(node: any): any
			return node
		end,
		Enum = Enum,
		workspace = world,
		Instance = { new = newInstance },
		task = {
			spawn = function(fn: any, ...: any)
				fn(...)
			end,
			defer = function(fn: any)
				table.insert(deferred, fn)
			end,
		},
	})
	local on = module.on
	function module.on(name: string, ...: any): any
		counts[name] = (counts[name] or 0) + 1
		return on(name, ...)
	end
	controls.module = module

	function controls.flush()
		local due = deferred
		deferred = {}
		for _, fn in ipairs(due) do
			fn()
		end
	end
	function controls.listeners(name: string): number
		return counts[name] or 0
	end
	-- A key or button goes down or up; the contexts see it in the order of their priority.
	function controls.key(name: string, isDown: boolean)
		local code = Enum.KeyCode[name]
		local order = table.clone(controls.contexts)
		table.sort(order, function(a: any, b: any): boolean
			return a.Priority > b.Priority
		end)
		keysDown[code] = isDown or nil
		if isDown and not controls.beganLast then
			input.InputBegan:Fire({ KeyCode = code }, false)
		end
		local actions = {}
		for _, context in ipairs(order) do
			for _, action in ipairs(context.children) do
				for _, binding in ipairs(action.children) do
					if binding.KeyCode == code and (not isDown or (context.Enabled and action.Enabled)) then
						table.insert(actions, { action = action, context = context })
					end
				end
			end
		end
		for _, entry in ipairs(actions) do
			if not isDown then
				letGo(entry.action)
			elseif entry.context.Enabled and entry.action.Enabled and not down[entry.action] then
				down[entry.action] = true
				entry.action.Pressed:Fire()
			end
		end
		if isDown and controls.beganLast then
			input.InputBegan:Fire({ KeyCode = code }, false)
		elseif not isDown then
			input.InputEnded:Fire({ KeyCode = code }, false)
		end
	end
	function controls.finger(button: any, isDown: boolean)
		for _, context in ipairs(controls.contexts) do
			for _, action in ipairs(context.children) do
				for _, binding in ipairs(action.children) do
					if binding.UIButton ~= button then
						continue
					elseif not isDown then
						letGo(action)
					elseif context.Enabled and action.Enabled and not down[action] then
						down[action] = true
						action.Pressed:Fire()
					end
				end
			end
		end
	end
	function controls.tap(name: string)
		controls.key(name, true)
		controls.key(name, false)
	end
	function controls.prefer(name: string)
		input.PreferredInput = Enum.PreferredInput[name]
		input:GetPropertyChangedSignal("PreferredInput"):Fire()
	end
	function controls.select(object: any)
		gui.SelectedObject = object
	end
	return controls
end

function InputFakes.stub(overrides: any?): any
	local stub: any = { handlers = {}, panels = {} }
	function stub.on(name: string, pressed: any, released: any): any
		stub.handlers[name] = { pressed = pressed, released = released }
		return { Disconnect = function() end }
	end
	function stub.press(name: string)
		stub.handlers[name].pressed()
	end
	function stub.release(name: string, interrupted: boolean?)
		stub.handlers[name].released(interrupted == true)
	end
	function stub.registerPanel(options: any): any
		table.insert(stub.panels, options)
		return { Disconnect = function() end }
	end
	for _, name in ipairs({ "onChanged", "bindButton", "latch" }) do
		stub[name] = function(): any
			return { Disconnect = function() end }
		end
	end
	function stub.interrupt() end
	function stub.isHeld(): boolean
		return false
	end
	function stub.gameplayAllowed(): boolean
		return true
	end
	function stub.windowOpen(): boolean
		return false
	end
	function stub.mode(): string
		return "mouse"
	end
	function stub.panelOpen(): boolean
		return false
	end
	function stub.cursorLocked(): boolean
		return true
	end
	function stub.aimReady(): boolean
		return true
	end
	for key, value in pairs(overrides or {}) do
		stub[key] = value
	end
	return stub
end

return InputFakes
