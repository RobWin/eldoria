--!strict
-- Mini tutorial of the starter mission (#443): TutorialRules (pure, injected time), TutorialSetting (the server switch on
-- RobloxFakes) and the REAL client scripts EldoriaFirstSuccess and TutorialGuide on small fake Instances defined here.
-- The damage multipliers are in PortMovementCases. NOT covered: rendering, streaming, the Input Action System and
-- replication of the engine; nothing here ran in Studio.
-- subject = { roblox = @lune/roblox, fakes = RobloxFakes, loadPure(path, name), load(path, env), read(path) }
type Case = { name: string, run: (any) -> () }

local SHARED = "src/shared/Eldoria/"

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function eq(got: any, want: any, message: string)
	if got ~= want then
		error(string.format("%s: expected %s, got %s", message, tostring(want), tostring(got)), 2)
	end
end

local function rulesOf(s: any): any
	return s.loadPure(SHARED .. "TutorialRules.luau", "TutorialRules")
end

-- A decision with defaults: in the guard step, far away, healthy, just begun.
local function decide(rules: any, change: any): any
	local input = {
		enabled = true,
		step = "guard",
		moved = true,
		distance = 30,
		healthFraction = 1,
		canHeal = false,
		inventoryOpened = false,
		extracting = false,
		seconds = 0,
	}
	for key, value in pairs(change) do
		(input :: any)[key] = value
	end
	return rules.decide(input)
end

-- ===== fake Instances for the client scripts =====

local function newWorld(s: any): any
	local R, F = s.roblox, s.fakes
	local world: any = { clock = 100, sent = {}, made = {}, timers = {}, preferred = "KeyboardAndMouse" }
	local instances: { [any]: boolean } = setmetatable({} :: any, { __mode = "k" })
	local enums: { [string]: any } = {}
	local Enum: any = setmetatable({}, {
		__index = function(_: any, group: string): any
			enums[group] = enums[group]
				or setmetatable({}, {
					__index = function(items: any, name: string): any
						local item = { Name = name, Value = 2000 }
						rawset(items, name, item)
						return item
					end,
				})
			return enums[group]
		end,
	})
	world.Enum = Enum

	local PARTS = { Part = true }
	local GUI = { Frame = true, TextLabel = true, TextButton = true }
	local EVENTS = { Activated = true, Pressed = true, Destroying = true, CharacterRemoving = true }
	local methods: any = {}
	function methods.GetChildren(self: any): { any }
		return table.clone(self._children)
	end
	function methods.GetDescendants(self: any): { any }
		local all = {}
		for _, child in ipairs(self._children) do
			table.insert(all, child)
			for _, below in ipairs(child:GetDescendants()) do
				table.insert(all, below)
			end
		end
		return all
	end
	function methods.FindFirstChild(self: any, name: string): any
		for _, child in ipairs(self._children) do
			if child.Name == name then
				return child
			end
		end
		return nil
	end
	methods.WaitForChild = methods.FindFirstChild
	function methods.FindFirstChildOfClass(self: any, class: string): any
		for _, child in ipairs(self._children) do
			if child.ClassName == class then
				return child
			end
		end
		return nil
	end
	function methods.IsA(self: any, class: string): boolean
		return class == self.ClassName
			or class == "Instance"
			or (class == "BasePart" and PARTS[self.ClassName] == true)
			or (class == "GuiObject" and GUI[self.ClassName] == true)
	end
	function methods.GetAttribute(self: any, key: string): any
		return self._attributes[key]
	end
	local function signalOf(self: any, key: string): any
		if self._signals[key] == nil then
			local signal = F.newSignal()
			signal.Once = signal.Connect -- none of the signals used with Once fires twice here
			self._signals[key] = signal
		end
		return self._signals[key]
	end
	function methods.SetAttribute(self: any, key: string, value: any)
		if self._attributes[key] ~= value then
			self._attributes[key] = value
			signalOf(self, "@" .. key):Fire()
		end
	end
	function methods.GetAttributeChangedSignal(self: any, key: string): any
		return signalOf(self, "@" .. key)
	end
	function methods.GetPropertyChangedSignal(self: any, key: string): any
		return signalOf(self, "." .. key)
	end
	function methods.GetBoundingBox(self: any): any
		return { Position = self.At }
	end
	function methods.FireServer(_self: any, ...: any)
		table.insert(world.sent, { ... })
	end
	function methods.Destroy(self: any)
		for _, child in ipairs(table.clone(self._children)) do
			child:Destroy()
		end
		self.Parent = nil
		self._props.Destroyed = true
	end
	function world.new(class: string, props: any?): any
		local inst: any = {
			_children = {},
			_attributes = {},
			_signals = {},
			_props = {
				ClassName = class,
				Name = class,
				Visible = true,
				Enabled = true,
				Transparency = 0,
				Text = "",
			},
		}
		instances[inst] = true
		setmetatable(inst, {
			__index = function(self: any, key: string): any
				if EVENTS[key] then
					return signalOf(self, key)
				end
				local value = self._props[key]
				return if value ~= nil then value else methods[key]
			end,
			__newindex = function(self: any, key: string, value: any)
				if key == "Parent" then
					local old = self._props.Parent
					if old then
						table.remove(old._children, table.find(old._children, self) :: number)
					end
					if value then
						table.insert(value._children, self)
					end
				end
				self._props[key] = value
			end,
		})
		for key, value in pairs(props or {}) do
			inst[key] = value
		end
		table.insert(world.made, inst)
		return inst
	end

	local V = R.Vector3
	world.workspace = world.new("Workspace")
	world.camera = world.new("Camera", { CFrame = { LookVector = V.new(0, 0, -1) } })
	world.onScreen = false
	world.camera.WorldToViewportPoint = function(): (any, boolean)
		return V.new(0, 0, 0), world.onScreen
	end
	world.workspace.CurrentCamera = world.camera
	world.enemies = world.new("Folder", { Name = "Enemies", Parent = world.workspace })

	local storage = world.new("ReplicatedStorage")
	local eldoria = world.new("Folder", { Name = "Eldoria", Parent = storage })
	world.new("RemoteEvent", { Name = "SetTutorial", Parent = eldoria })
	local scripts = world.new("Folder")
	local script = world.new("LocalScript", { Parent = scripts })
	world.script = script
	world.player = world.new("Player", { UserId = 7, LocaleId = "en-us" })
	world.playerGui = world.new("Folder", { Name = "PlayerGui", Parent = world.player })

	local modules: { [string]: any } = {}
	for _, name in ipairs({
		"FirstSuccessRules",
		"FirstSuccessConfig",
		"Loc",
		"UiLayout",
		"ExpeditionNav",
		"HealingUse",
		"InputMap",
		"TutorialRules",
	}) do
		modules[name] = s.loadPure(SHARED .. name .. ".luau", name)
		world.new("ModuleScript", { Name = name, Parent = eldoria })
	end
	world.heals, world.cooldown = 0, 0
	modules.QuickHeal = {
		count = function(): number
			return world.heals
		end,
		cooldownFraction = function(): number
			return world.cooldown
		end,
	}
	-- The input layer is EldoriaInput's own test (InputMapCases); here only which actions the script listens to.
	world.listeners = {}
	modules.EldoriaInput = {
		on = function(name: string, pressed: () -> ()): any
			world.listeners[name] = pressed
			return {
				Disconnect = function()
					world.listeners[name] = nil
				end,
			}
		end,
	}
	modules.SampleMood = {
		new = function(): any
			return { poll = function() end, stop = function() end }
		end,
	}
	for _, name in ipairs({ "EldoriaInput", "QuickHeal", "SampleMood", "TutorialGuide" }) do
		world.new("ModuleScript", { Name = name, Parent = scripts })
	end

	world.input = world.new("UserInputService", { TouchEnabled = false })
	setmetatable(world.input._props, {
		__index = function(_: any, key: string): any
			return if key == "PreferredInput" then Enum.PreferredInput[world.preferred] else nil
		end,
	})
	world.input.GetStringForKeyCode = function(_self: any, key: any): string
		return (({ Y = "Z", One = "1" } :: any)[key.Name] or key.Name) -- a German keyboard
	end
	world.input.GetFocusedTextBox = function(): any
		return world.textBox
	end
	world.guiService = world.new("GuiService")
	world.panels = {}
	local run = { RenderStepped = F.newSignal(), Heartbeat = F.newSignal() }
	world.run = run
	local services: { [string]: any } = {
		CollectionService = {
			GetTagged = function(): { any }
				return world.panels
			end,
		},
		GuiService = world.guiService,
		HttpService = {
			JSONDecode = function(_self: any, json: string): any
				local x, y, z = string.match(json, "([%d%-]+),([%d%-]+),([%d%-]+)")
				return { { tonumber(x), tonumber(y), tonumber(z) } }
			end,
		},
		Lighting = world.new("Lighting"),
		Players = { LocalPlayer = world.player },
		ReplicatedStorage = storage,
		RunService = run,
		UserInputService = world.input,
	}
	world.storage = storage

	local env: any = {
		game = {
			GetService = function(_self: any, name: string): any
				return services[name] or error("unknown service " .. name)
			end,
		},
		workspace = world.workspace,
		script = script,
		Enum = Enum,
		Instance = {
			new = function(class: string): any
				local inst = world.new(class)
				if class == "ScreenGui" then
					inst.AbsoluteSize = R.Vector2.new(1280, 720)
				end
				return inst
			end,
		},
		typeof = function(value: any): string
			return if instances[value] then "Instance" else typeof(value)
		end,
		require = function(module: any): any
			return modules[module.Name] or error("unknown module " .. tostring(module.Name))
		end,
		os = {
			clock = function(): number
				return world.clock
			end,
		},
		task = {
			delay = function(seconds: number, fn: () -> ())
				table.insert(world.timers, { at = world.clock + seconds, fn = fn })
			end,
		},
		Vector3 = R.Vector3,
		Vector2 = R.Vector2,
		UDim = R.UDim,
		UDim2 = R.UDim2,
		Color3 = R.Color3,
		ColorSequence = R.ColorSequence,
		NumberSequence = R.NumberSequence,
		-- Only what TutorialGuide calls: the fake keeps the two points. It proves WHAT is passed, not how the engine turns the
		-- Part or where the Top-face canvas points on screen (not verified in Studio).
		CFrame = {
			lookAt = function(at: any, towards: any): any
				return { Position = at, Target = towards }
			end,
		},
	}
	modules.TutorialGuide = s.load("src/client/TutorialGuide.luau", env)

	function world.spawn(x: number, z: number): any
		local character = world.new("Model", { Name = "Character", Parent = world.workspace })
		world.new("Part", { Name = "HumanoidRootPart", Position = V.new(x, 3, z), Parent = character })
		world.new("Humanoid", { Health = 100, MaxHealth = 100, Parent = character })
		world.player.Character = character
		return character
	end
	function world.model(name: string, at: any, transparency: number, parent: any): any
		local model = world.new("Model", { Name = name, At = at, Parent = parent })
		world.new(
			"Part",
			{ Name = "HumanoidRootPart", Position = at, Transparency = transparency, Parent = model }
		)
		return model
	end
	-- Time passes: due timers, then one frame.
	function world.advance(seconds: number)
		world.clock += seconds
		for index = #world.timers, 1, -1 do
			if world.timers[index].at <= world.clock then
				local timer: any = table.remove(world.timers, index)
				timer.fn()
			end
		end
		run.RenderStepped:Fire(seconds)
	end
	function world.step(step: any, target: any)
		world.player:SetAttribute("EldoriaMissionTarget", target)
		world.player:SetAttribute("EldoriaMissionStep", step)
	end
	function world.start()
		s.load("src/client/EldoriaFirstSuccess.client.luau", env)
	end
	function world.card(): any
		return world.playerGui:FindFirstChild("EldoriaFirstSuccess"):FindFirstChild("Objective")
	end
	function world.hint(): string
		return world.card():FindFirstChild("Last").Text
	end
	function world.aids(): any
		return world.workspace:FindFirstChild("EldoriaTutorial")
	end
	function world.highlighted(): any
		local highlight = world.aids() and world.aids():FindFirstChild("Highlight")
		return if highlight and highlight.Enabled then highlight.Adornee else nil
	end
	-- Nothing of the tutorial is left: no folder, no arrow, no attachment, no per-frame work.
	function world.clean(message: string)
		eq(world.aids(), nil, message .. ": world")
		eq(world.playerGui:FindFirstChild("EldoriaTutorial"), nil, message .. ": arrow")
		eq(run.RenderStepped:connectionCount(), 0, message .. ": frames")
		for _, inst in ipairs(world.made) do
			if inst.Name == "GroundArrow" then
				check(inst.Destroyed, message .. ": ground arrow")
			end
		end
	end
	-- The key press of an InputMap action, as EldoriaInput delivers it to the listener.
	function world.press(name: string)
		local listener = world.listeners[name]
		if listener then
			listener()
		end
	end
	return world
end

local cases: { Case } = {
	{
		name = "tutorial rules: ground arrow only beyond the hint range, on the same ground distance; zero length shows nothing",
		run = function(s)
			local r = rulesOf(s)
			eq(r.hideRange("guard"), r.ATTACK_RANGE, "guard")
			eq(r.hideRange("chest"), r.CHEST_RANGE, "chest")
			eq(r.hideRange("exit"), nil, "no pointer")
			local shown, x, z = r.arrowOffset(30, 0, 16)
			check(shown and x == r.ARROW_AHEAD and z == 0, "towards +X")
			shown, x, z = r.arrowOffset(0, -40, 16)
			check(shown and x == 0 and z == -r.ARROW_AHEAD, "towards -Z")
			shown, x, z = r.arrowOffset(3, 4, 4)
			check(
				shown
					and math.abs(x - 0.6 * r.ARROW_AHEAD) < 1e-9
					and math.abs(z - 0.8 * r.ARROW_AHEAD) < 1e-9,
				"unit"
			)
			for _, row in
				ipairs({ { 16, 0 }, { 0, 10 }, { 0, 0 }, { 0 / 0, 1 }, { math.huge, 0 } } :: { { number } })
			do
				local range = if row[1] == 0 and row[2] == 10 then r.CHEST_RANGE else r.ATTACK_RANGE
				shown, x, z = r.arrowOffset(row[1], row[2], range)
				check(
					not shown and x == 0 and z == 0,
					"hidden at " .. tostring(row[1]) .. "," .. tostring(row[2])
				)
			end
			-- Same boundary as the hints: follow exactly while the arrow shows.
			for _, row in
				ipairs({
					{ "guard", 15.9 },
					{ "guard", 16 },
					{ "guard", 16.1 },
					{ "chest", 10 },
					{ "chest", 10.1 },
				} :: { { any } })
			do
				local kind, distance = row[1], row[2]
				local advice = decide(r, { step = kind, distance = distance })
				local visible = r.arrowOffset(distance, 0, r.hideRange(kind))
				eq(advice.hint == "follow", visible, kind .. " " .. tostring(distance))
			end
		end,
	},
	{
		name = "tutorial rules: one hint per situation; off or without a step nothing at all",
		run = function(s)
			local r = rulesOf(s)
			local rows: { { any } } = {
				{ "move", "guard", { moved = false } },
				{ "follow", "guard", {} },
				{ "follow", "guard", { distance = 16.5 } },
				{ "attack", "guard", { distance = 16 } },
				{ "attack", "guard", { distance = 5, moved = false } },
				{ "heal", "guard", { distance = 5, healthFraction = 0.4, canHeal = true } },
				{ "attack", "guard", { distance = 5, healthFraction = 0.4 } }, -- nothing to heal with
				{ "attack", "guard", { distance = 5, healthFraction = 0.5, canHeal = true } },
				{ "attack", "guard", { distance = 5, healthFraction = 0, canHeal = true } }, -- dead
				{ "follow", "chest", { step = "chest" } },
				{ "open", "chest", { step = "chest", distance = 10 } },
				{ "follow", "chest", { step = "chest", distance = false } }, -- unknown (see below)
				{ "inventory", nil, { step = "exit" } },
				{ "bridge", nil, { step = "exit", inventoryOpened = true } },
				{ "bridge", nil, { step = "exit", seconds = 30 } }, -- never opened: goes on all the same
				{ "exit_far", nil, { step = "exit_far", inventoryOpened = true } },
				{ "extract", nil, { step = "exit", distance = 12 } },
				{ "stay", nil, { step = "exit", distance = 5, extracting = true } },
			}
			for index, row in ipairs(rows) do
				local change = row[3]
				local unknown = change.distance == false
				if unknown then
					change.distance = nil
				end
				local advice = if unknown
					then r.decide({
						enabled = true,
						step = "chest",
						moved = true,
						distance = nil,
						healthFraction = nil,
						canHeal = true,
						inventoryOpened = false,
						extracting = false,
						seconds = 0,
					})
					else decide(r, change)
				eq(advice.hint, row[1], "row " .. index)
				eq(advice.target, row[2], "target of row " .. index)
			end
			for _, change in
				ipairs({
					{ enabled = false },
					{ enabled = "true" },
					{ step = "done" },
					{ step = false },
				} :: { any })
			do
				local advice = decide(r, change)
				check(advice.hint == nil and advice.target == nil and not advice.emphasised, "nothing")
			end
		end,
	},
	{
		name = "tutorial rules: the hint is emphasised after 20 s in the step",
		run = function(s)
			local r = rulesOf(s)
			eq(decide(r, { seconds = 19.9 }).emphasised, false, "before")
			eq(decide(r, { seconds = 20 }).emphasised, true, "after")
			eq(decide(r, { seconds = 100, enabled = false }).emphasised, false, "off")
		end,
	},
	{
		name = "tutorial rules: chest by the server's target, sample before built, never a transparent or distant one",
		run = function(s)
			local r = rulesOf(s)
			local function chest(x: number, sample: boolean, visible: boolean): any
				return { x = x, y = 0, z = 0, sample = sample, visible = visible }
			end
			local pick = r.pickChest
			eq(pick({ chest(0, true, true), chest(0, false, false) }, 0, 0, 0), 1, "sample path")
			eq(pick({ chest(1, false, true), chest(2, true, true) }, 0, 0, 0), 2, "sample preferred")
			eq(
				pick({ chest(200, true, true), chest(0, false, true) }, 0, 0, 0),
				2,
				"sample held by somebody else"
			)
			eq(pick({ chest(0, false, false) }, 0, 0, 0), nil, "transparent only")
			eq(pick({ chest(7, true, true) }, 0, 0, 0), nil, "existence alone is not enough")
			eq(pick({ chest(3, false, true), chest(-1, false, true) }, 0, 0, 0), 2, "nearest")
			eq(pick({}, 0, 0, 0), nil, "none")
		end,
	},
	{
		name = "tutorial rules: the edge arrow follows the direction and stays in its box",
		run = function(s)
			local r = rulesOf(s)
			local nav = s.loadPure(SHARED .. "ExpeditionNav.luau", "ExpeditionNav")
			local function at(dx: number, dz: number, w: number?, h: number?): (number, number)
				return r.edgePoint(dx, dz, 0, -1, w or 1000, h or 800, 100, 200, 100)
			end
			local x, y = at(0, -50)
			check(x == 500 and y == 200 and nav.arrow(0, -50, 0, -1) == "↑", "ahead: top")
			x, y = at(0, 50)
			check(x == 500 and y == 700 and nav.arrow(0, 50, 0, -1) == "↓", "behind: bottom")
			x, y = at(50, 0)
			check(x == 900 and y == 450 and nav.arrow(50, 0, 0, -1) == "→", "right")
			x, y = at(-50, 0)
			check(x == 100 and y == 450 and nav.arrow(-50, 0, 0, -1) == "←", "left")
			for degrees = 0, 359, 7 do
				local a = math.rad(degrees)
				x, y = at(math.sin(a), math.cos(a))
				check(x >= 100 - 1e-6 and x <= 900 + 1e-6, "inside, x")
				check(y >= 200 - 1e-6 and y <= 700 + 1e-6, "inside, y")
			end
			x, y = at(0, 0)
			check(x == 500 and y == 200, "on the spot")
			x, y = at(3, 4, 120, 200)
			check(x == 60 and y == 100, "a tiny view: its centre")
		end,
	},
	{
		name = "tutorial texts: every hint for every device in German and English, all placeholders known",
		run = function(s)
			local r = rulesOf(s)
			local loc = s.loadPure(SHARED .. "Loc.luau", "Loc")
			local args = {
				keys = "WASD",
				weapon = "1",
				attack = "R2",
				heal = "G",
				slot = "4",
				use = "E",
				inventory = "B",
				select = "View",
			}
			local keys = {
				"mission.tutorial.switch_on",
				"mission.tutorial.switch_off",
				"mission.tutorial.switch_gamepad",
				"mission.tutorial.target_guard",
				"mission.tutorial.target_chest",
			}
			for _, hint in ipairs(r.HINTS) do
				for _, device in ipairs({ "mouse", "touch", "gamepad" }) do
					table.insert(keys, r.locKey(hint, device))
				end
			end
			for _, key in ipairs(keys) do
				local entry = loc.CATALOG[key]
				check(entry and entry.en and entry.de, "German and English: " .. key)
				for _, locale in ipairs({ "en-us", "de-de" }) do
					check(
						not string.find(loc.format(key, args, locale), "?", 1, true),
						"placeholder: " .. key
					)
				end
			end
			eq(r.locKey("attack", nil), r.locKey("attack", "mouse"), "unknown device")
			eq(r.locKey("follow", "touch"), "mission.tutorial.follow", "one text")
			eq(r.keyLabel("ButtonSquare", "ButtonX"), "Square", "the connected pad")
			eq(r.keyLabel("", "ButtonX"), "X", "no string")
			eq(r.keyLabel(" ", "Space"), "Space", "blank")
			eq(r.keyLabel("Z", "Y"), "Z", "keyboard layout")
			eq(r.keyLabel("DPadUp", "DPadUp"), "D-Pad ↑", "pad")
			local pad = { heal = "D-Pad ←", inventory = "D-Pad ↓", weapon = "R1", select = "View/Select" }
			eq(
				loc.format("mission.tutorial.heal_gamepad", pad, "en-us"),
				"Low health! Step back, then press D-Pad ← to heal (no button selected).",
				"pad heal"
			)
			eq(
				loc.format("mission.tutorial.inventory_gamepad", pad, "en-us"),
				"Press D-Pad ↓ to see your new cap in the inventory (no button selected).",
				"pad inventory"
			)
		end,
	},
	{
		name = "tutorial card: text and switch side by side in the band, a finger's size, desktop and phone",
		run = function(s)
			local L = s.loadPure(SHARED .. "UiLayout.luau", "UiLayout")
			local views: { { any } } =
				{ { 1920, false }, { 1280, false }, { 800, true }, { 667, true }, { 360, true } }
			for _, view in ipairs(views) do
				local band = L.missionLayout(view[1], view[2], 0).banner
				for _, hints in ipairs({ true, false }) do
					local card = L.missionObjective(band.w, hints)
					local button = card.switch
					local where = `{view[1]} {hints}`
					check(button.w >= 44 and button.h >= 44, where .. ": size")
					check(button.y >= 0 and button.y + button.h <= L.RUN_PANEL_HEIGHT, where .. ": band")
					check(button.x + button.w <= band.w, where .. ": inside")
					check(card.textWidth >= 50 and 6 + card.textWidth < button.x, where .. ": no overlap")
					local rows = card.rows
					check(rows.last.y >= rows.title.y + rows.title.h, where .. ": rows")
					check(rows.last.y + rows.last.h <= L.RUN_PANEL_HEIGHT, where .. ": last row")
					check(not (hints and rows.sub), where .. ": the hint takes the sub-line's room")
				end
			end
			check(L.missionObjective(0 / 0, true).textWidth == 0, "bad input stays finite")
		end,
	},
	{
		name = "tutorial setting: on at join, one boolean from the client, rate limited, nothing left after stop",
		run = function(s)
			local F = s.fakes
			local config = s.loadPure(SHARED .. "FirstSuccessConfig.luau", "FirstSuccessConfig")
			local modules = {
				["ReplicatedStorage/Eldoria/CooldownGate"] = s.loadPure(
					SHARED .. "CooldownGate.luau",
					"CooldownGate"
				),
				["ReplicatedStorage/Eldoria/FirstSuccessConfig"] = config,
			}
			local clock = F.newClock()
			local players: any = { PlayerAdded = F.newSignal(), PlayerRemoving = F.newSignal(), list = {} }
			function players.GetPlayers(self: any): { any }
				return self.list
			end
			local early = F.newPlayer("Early")
			early.Parent = players
			table.insert(players.list, early)
			local remote: any = nil
			local setting = s.load("src/server/TutorialSetting.luau", {
				game = {
					GetService = function(): any
						return F.treeNode({ "ReplicatedStorage" })
					end,
				},
				require = F.makeRequire(modules, "TutorialSetting"),
				Instance = {
					new = function(class: string): any
						eq(class, "RemoteEvent", "only the remote")
						remote = F.newRemoteEvent()
						return remote
					end,
				},
			})
			local folder = F.newFolder("Eldoria")
			local stop = setting.start({ players = players, parent = folder, now = clock.read })
			eq(remote.Name, "SetTutorial", "remote")
			eq(remote.Parent, folder, "parented")
			eq(early:GetAttribute("EldoriaTutorial"), true, "already here")
			local player = F.newPlayer("Late")
			player.Parent = players
			players.PlayerAdded:Fire(player)
			local function on(): any
				return player:GetAttribute("EldoriaTutorial")
			end
			eq(on(), true, "default on")
			for _, bad in ipairs({ 0, "false", {}, 0 / 0 } :: { any }) do
				remote:Fire(player, bad)
			end
			remote:Fire(player)
			eq(on(), true, "only booleans")
			remote:Fire(player, true) -- no change: starts no cooldown
			remote:Fire(player, false)
			eq(on(), false, "off")
			remote:Fire(player, true)
			eq(on(), false, "too soon")
			remote:Fire(early, false)
			eq(early:GetAttribute("EldoriaTutorial"), false, "one gate per player")
			clock:advance(0.31)
			remote:Fire(player, true)
			eq(on(), true, "on again")
			players.PlayerRemoving:Fire(player)
			player.Parent = nil
			clock:advance(1)
			remote:Fire(player, false)
			eq(on(), true, "a departed player changes nothing")
			stop()
			eq(remote.OnServerEvent:connectionCount(), 0, "disconnected")
			eq(players.PlayerAdded:connectionCount() + players.PlayerRemoving:connectionCount(), 0, "players")
			eq(remote.Parent, nil, "remote gone")
		end,
	},
	{
		name = "tutorial factors: 1 and 1 except for a quest guard with the tutorial on; the guard is a normal bandit",
		run = function(s)
			local c = s.loadPure(SHARED .. "FirstSuccessConfig.luau", "FirstSuccessConfig")
			local function both(tutorial: any, owner: any): string
				local taken, dealt = c.tutorialFactors(tutorial, owner)
				return taken .. " " .. dealt
			end
			eq(both(true, 7), "0.5 2", "on")
			local pairsOff: { { any } } =
				{ { false, 7 }, { "true", 7 }, { 1, 7 }, { true, "7" }, { true, false } }
			for _, pair in ipairs(pairsOff) do
				eq(both(pair[1], pair[2]), "1 1", "unmodified")
			end
			eq(both(nil, nil), "1 1", "absent")
			check(c.TUTORIAL_DAMAGE_TAKEN <= 1, "IncomingDamage clamps above the raw damage")
			check(c.GUARD_HEALTH == 60 and c.GUARD_DAMAGE == 12, "normal bandit")
			local server = s.read("src/server/EldoriaServer.server.luau")
			check(
				string.find(server, 'Name = "Bandit",\n\tHealth = 60,\n\tDamage = 12,', 1, true),
				"the same values as the archetype"
			)
		end,
	},
	{
		name = "tutorial wiring: the server publishes the target with the step and clears it with the chest",
		run = function(s)
			local world = s.read("src/server/FirstSuccessWorld.luau")
			for _, needle in
				{
					"setTarget(encounter.player, target)\n\t\tsetStep(encounter.player, step)",
					"target = key:GetBoundingBox().Position",
					"encounter.accessKey = nil\n\t\tend\n\t\tsetTarget(encounter.player, nil)",
					'publishStep(encounter, "chest")',
					"publishStep(encounter, rules.state(player))",
					"publishStep(encounter, FirstSuccessRules.stepAfterLoot(opened and hasExit == true))",
					"model:SetAttribute(FirstSuccessConfig.GUARD_OWNER_ATTRIBUTE, player.UserId)",
					"stopTutorial()",
				}
			do
				check(string.find(world, needle, 1, true), needle)
			end
			check(
				(string.find(world, "return inertHandle()", 1, true) or 0)
					< (string.find(world, "TutorialSetting.start(", 1, true) or 0),
				"with the mission off there is no setting"
			)
			-- The keys the hints name come from InputMap; these scripts listen to exactly those actions.
			for _, pair in
				{
					{ "src/client/EldoriaClient.client.luau", 'EldoriaInput.on("inventory", function()' },
					{ "src/client/EldoriaClient.client.luau", 'EldoriaInput.on("quickHeal", function()' },
					{ "src/client/EldoriaHotbar.client.luau", 'EldoriaInput.on("hotbarNext", function()' },
					{
						"src/client/EldoriaHotbar.client.luau",
						'EldoriaInput.on("hotbar" .. slot, function()',
					},
				} :: { { string } }
			do
				check(string.find(s.read(pair[1]), pair[2], 1, true), pair[1] .. ": " .. pair[2])
			end
		end,
	},
	{
		name = "tutorial client: move, follow, attack with the real keys; ground arrow, highlight and edge arrow for the own guard",
		run = function(s)
			local w = newWorld(s)
			local V = s.roblox.Vector3
			w.player:SetAttribute("EldoriaTutorial", true)
			local character = w.spawn(0, 0)
			w.start()
			w.clean("no mission")
			w.step("guard", V.new(30, 3, 0))
			eq(w.hint(), "WASD: walk, mouse: look around. Follow the small orange arrow.", "move")
			eq(w.card():FindFirstChild("TutorialSwitch").Text, "Tutorial: On\n[Z]", "key of the layout")
			check(w.aids() and w.highlighted() == nil, "not streamed in: the position alone")
			local arrow = w.playerGui:FindFirstChild("EldoriaTutorial")
			check(arrow.Enabled, "off screen: arrow")
			eq(arrow:FindFirstChild("EdgeArrow"):FindFirstChild("Arrow").Text, "→", "to the right")
			eq(arrow:FindFirstChild("EdgeArrow"):FindFirstChild("Name").Text, "Bandit", "name")
			w.onScreen = true
			w.advance(0.01)
			check(not arrow.Enabled, "in view: no arrow")

			local other = w.model("Bandit", V.new(20, 3, 0), 0, w.enemies)
			other:SetAttribute("EldoriaQuestGuardOwner", 8)
			w.advance(0.3)
			eq(w.highlighted(), nil, "somebody else's guard")
			local guard = w.model("Bandit", V.new(28, 3, 0), 0, w.enemies)
			guard:SetAttribute("EldoriaQuestGuardOwner", 7)
			w.advance(0.3)
			eq(w.highlighted(), guard, "streamed in")
			eq(#guard:GetChildren(), 1, "the model is not touched")
			local ground = w.aids():FindFirstChild("GroundArrow")
			local gui = ground:FindFirstChildOfClass("SurfaceGui")
			check(gui.Enabled, "far away: the arrow")
			eq(ground.CFrame.Position.X, 3.5, "a few studs ahead, towards the guard")
			eq(ground.CFrame.Position.Y, 1.5, "knee height: root 3 - 1.5")
			eq(ground.CFrame.Position.Z, 0, "on the line to him")
			eq(ground.CFrame.Target.X, 28, "looks at him")
			eq(ground.CFrame.Target.Y, 1.5, "at the same height")
			eq(gui.Face.Name, "Top", "Top face")
			check(
				gui.AlwaysOnTop and not ground.CanCollide and not ground.CanQuery and not ground.CanTouch,
				"inert"
			)
			eq(ground.Anchored, true, "anchored")
			eq(w.aids():FindFirstChild("Beam"), nil, "no beam")
			eq(w.aids():FindFirstChildOfClass("Attachment"), nil, "no attachment")
			guard:FindFirstChild("HumanoidRootPart").Position = V.new(15, 3, 0)
			w.advance(0.01)
			check(not gui.Enabled, "within 16 studs of him: no arrow, the attack hint")

			w.advance(0.3)
			eq(w.hint(), "Press 1 for your weapon, left-click to attack.", "in range")
			w.heals = 1
			character:FindFirstChildOfClass("Humanoid").Health = 30
			w.advance(0.3)
			eq(w.hint(), "Low health! Step back, then press G to heal.", "heal")
			w.cooldown = 0.5
			w.advance(0.3)
			eq(w.hint(), "Press 1 for your weapon, left-click to attack.", "healing on cooldown")
			guard:FindFirstChild("HumanoidRootPart").Position = V.new(40, 3, 0)
			character:FindFirstChild("HumanoidRootPart").Position = V.new(5, 3, 0)
			w.advance(0.3)
			eq(w.hint(), "Follow the small orange arrow.", "walked")
			check(gui.Enabled, "far again: the arrow is back with the follow hint")
			guard:Destroy()
			w.advance(0.3)
			eq(w.highlighted(), nil, "streamed out")
			eq(ground.CFrame.Target.X, 30, "back to the post")
		end,
	},
	{
		name = "tutorial client: the chest at the target, then inventory, bridge and staying; no pointer after the chest",
		run = function(s)
			local w = newWorld(s)
			local V = s.roblox.Vector3
			w.player:SetAttribute("EldoriaTutorial", true)
			w.spawn(0, 0)
			w.start()
			local realm = w.new("Folder", { Name = "VierReiche", Parent = w.workspace })
			local area = w.new("Model", { Name = "StartSample", Parent = realm })
			local sample = w.model("SampleChest", V.new(200, 0, 0), 0, area)
			local root = w.new("Folder", { Name = "FirstSuccess", Parent = w.workspace })
			local own = w.new("Folder", { Name = "FirstSuccess_7", Parent = root })
			local built = w.model("FirstSuccessChest", V.new(20, 0, 0), 0, own)
			w.step("chest", V.new(20, 0, 0))
			eq(w.highlighted(), built, "the sample area belongs to somebody else")
			sample.At = V.new(20, 0, 0)
			built:FindFirstChild("HumanoidRootPart").Transparency = 1
			w.step("chest", V.new(20, 0, 0.5))
			eq(w.highlighted(), sample, "sample path")
			w.player.Character:FindFirstChild("HumanoidRootPart").Position = V.new(15, 0, 0)
			w.advance(0.3)
			eq(w.hint(), "Hold E at the chest.", "open")
			w.advance(20)
			local chestGround = w.aids():FindFirstChild("GroundArrow")
			check(chestGround.Size.X > 3, "emphasised after 20 s: larger")
			check(
				not chestGround:FindFirstChildOfClass("SurfaceGui").Enabled,
				"within 10 studs of the chest: no arrow"
			)

			w.player:SetAttribute("ExpeditionExtractPoints", "[[15,0,90]]")
			w.step("exit", nil)
			eq(w.aids(), nil, "text only from here on")
			check(not w.card().Visible, "the banner first")
			w.advance(6)
			check(w.card().Visible, "then the card")
			eq(w.hint(), "Press B to see your new cap in the inventory.", "inventory")
			local panel = w.new("Frame", { Name = "InventoryGridPanel", Visible = false })
			w.panels = { panel }
			w.advance(0.3)
			eq(w.hint(), "Press B to see your new cap in the inventory.", "closed")
			panel.Visible = true
			w.advance(0.3)
			panel.Visible = false
			w.advance(0.3)
			eq(w.hint(), "Follow the lanterns to the Lantern Bridge.", "seen once is enough")
			w.player.Character:FindFirstChild("HumanoidRootPart").Position = V.new(15, 0, 85)
			w.advance(0.3)
			eq(w.hint(), "Hold E here to extract.", "at the bridge")
			w.player:SetAttribute("ExpeditionChannelEndsAt", 5)
			w.advance(0.3)
			eq(w.hint(), "Stay close until the time is up.", "countdown")
			eq(#w.sent, 0, "nothing was sent")
			w.step(nil, nil)
			w.clean("mission over")
		end,
	},
	{
		name = "tutorial client: the switch asks the server; off removes every aid and keeps the card; respawn and device",
		run = function(s)
			local w = newWorld(s)
			local V = s.roblox.Vector3
			w.player:SetAttribute("EldoriaTutorial", true)
			local first = w.spawn(0, 0)
			w.start()
			w.press("tutorial")
			eq(#w.sent, 0, "no mission, no request")
			w.step("guard", V.new(30, 3, 0))
			w.press("tutorial")
			eq(#w.sent, 1, "one request")
			check(#w.sent[1] == 1 and w.sent[1][1] == false, "one boolean")
			check(w.aids(), "the server decides, not the key")
			w.press("tutorial")
			eq(#w.sent, 2, "the key again")

			w.player:SetAttribute("EldoriaTutorial", false)
			w.clean("off")
			local button = w.card():FindFirstChild("TutorialSwitch")
			check(w.card().Visible and button.Visible and button.Selectable, "the switch stays reachable")
			eq(button.Text, "Tutorial: Off\n[Z]", "off")
			eq(w.hint(), "", "no hint")
			button.Activated:Fire()
			eq(w.sent[3][1], true, "asks for on")
			w.player:SetAttribute("EldoriaTutorial", true)
			check(w.aids(), "on again")

			-- Respawn: nothing stays on the old character, the new one gets its own arrow.
			w.player.CharacterRemoving:Fire(first)
			eq(w.aids(), nil, "character gone")
			first:Destroy()
			w.player.Character = nil
			w.advance(0.3)
			eq(w.aids(), nil, "nobody to guide")
			w.spawn(0, 0)
			w.advance(0.3)
			eq(w.aids():FindFirstChild("GroundArrow").CFrame.Position.X, 3.5, "the new character")

			w.preferred = "Gamepad"
			w.input:GetPropertyChangedSignal("PreferredInput"):Fire()
			eq(button.Text, "Tutorial: On\n[View/Select, then A]", "pad: the selectable button")
			w.preferred = "Touch"
			w.input:GetPropertyChangedSignal("PreferredInput"):Fire()
			eq(button.Text, "Tutorial: On", "touch: no key")
			w.step(nil, nil)
			w.clean("run over")
			w.press("tutorial")
			eq(#w.sent, 3, "no step: no request")
			w.script.Destroying:Fire()
			eq(next(w.listeners), nil, "the listener goes with the script")
		end,
	},
	{
		name = "tutorial client: the switch is the InputMap action tutorial (Y); the D-Pad is not a tutorial key; no own input instances",
		run = function(s)
			local map = s.loadPure(SHARED .. "InputMap.luau", "InputMap")
			local action = map.get("tutorial")
			check(action ~= nil, "action exists")
			eq(action.keyboard, "Y", "keyboard")
			eq(action.gamepad, nil, "no gamepad key")
			eq(action.context, map.MENUS, "context")
			check(#map.problems(map.ACTIONS) == 0, "no clash")
			local w = newWorld(s)
			w.player:SetAttribute("EldoriaTutorial", true)
			w.spawn(0, 0)
			w.start()
			w.step("guard", s.roblox.Vector3.new(30, 3, 0))
			local names = {}
			for name in pairs(w.listeners) do
				table.insert(names, name)
			end
			eq(table.concat(names, ","), "tutorial", "the only action the script listens to")
			-- DPadUp is the action "special" (cast, throw): the tutorial does not react to it, to no pad button at all.
			w.press("special")
			eq(#w.sent, 0, "special does not switch")
			for _, inst in ipairs(w.made) do
				check(
					inst.ClassName ~= "InputContext"
						and inst.ClassName ~= "InputBinding"
						and inst.ClassName ~= "InputAction",
					"no own input instance: " .. inst.ClassName
				)
			end
			local source = s.read("src/client/EldoriaFirstSuccess.client.luau")
			for _, word in ipairs({ "InputContext", "InputBinding", "InputAction", "DPadUp", "KeyCode.Y" }) do
				check(not string.find(source, word, 1, true), "the script does not mention " .. word)
			end
		end,
	},
}

return cases
