--!strict
-- Tests for the rarity look of rolled weapons outside grid and hotbar (docs/WEAPON-ITEMS.md "Weapon condition"):
-- UiKit.shownRarity, the character sheet with the crafting panel, the loot window behind the real grid, and the
-- settlement chest panel. The real modules run over the real UiKit with fake Instances and services, plus source pins.
-- The quest window (read-only) runs in the same fake client. Lune only: nothing is rendered.
-- subject = { view, theme, layout, weaponDefs, shieldDefs, inventoryProtocol, itemData, itemIcons, raceData, gameMode, adapter,
-- equipmentCore, equipmentView, characterStats, settlementSession, inputMap, inputRules, mouseAim, roblox, read, load }.
type Case = { name: string, run: (any) -> () }

local InputFakes = require("./InputFakes") :: any

local KIT = "src/client/UiKit.luau"
local SHEET = "src/client/EldoriaCharacterSheet.luau"
local GRID = "src/client/EldoriaInventoryGrid.luau"
local LOOT = "src/client/EldoriaLootPanel.luau"
local EQUIPMENT = "src/client/EldoriaEquipmentPanel.luau"
local SETTLEMENT = "src/client/EldoriaSettlement.client.luau"
local QUESTS = "src/client/EldoriaQuests.client.luau"
local FRAMES = "src/client/UiFrames.luau"
local SKIN = "src/client/UiRaceSkin.luau"
local DAGGER = "DaggerBanditBoot"
local SWORD = "SwordHumanArming"
local LEGACY = "IronSword" -- not rolled, Uncommon

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function eq(actual: any, expected: any, message: string)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", message, tostring(expected), tostring(actual)), 2)
	end
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function count(text: string, needle: string): number
	return #string.split(text, needle) - 1
end

local function rec(rarity: string, durability: number?, maxDurability: number?): any
	return {
		rarity = rarity,
		durability = durability or 50,
		maxDurability = maxDurability or 100,
		broken = durability == 0,
	}
end

-- A row of a snapshot or of the chest state.
local function units(itemId: string, quantity: number): any
	return { itemId, quantity } :: { any }
end

local function newSignal(): any
	local handlers: { any } = {}
	local signal = {}
	function signal.Connect(_: any, fn: any): any
		table.insert(handlers, fn)
		return {
			Disconnect = function()
				local at = table.find(handlers, fn)
				if at then
					table.remove(handlers, at)
				end
			end,
		}
	end
	function signal.fire(...: any)
		for _, fn in ipairs(table.clone(handlers)) do
			fn(...)
		end
	end
	function signal.Fire(_: any, ...: any) -- as RobloxFakes, for InputFakes
		signal.fire(...)
	end
	return signal
end

-- Called with every destroyed instance; set by newPad, where a destroyed button loses the gamepad selection.
local onDestroyed: ((any) -> ())? = nil

local SIGNALS = {
	Activated = true,
	CharacterAdded = true,
	InputBegan = true,
	InputChanged = true,
	InputEnded = true,
	MouseLeave = true,
	SelectionGained = true,
	SelectionLost = true,
	MouseButton1Click = true,
	MouseButton2Click = true,
	CharacterAppearanceLoaded = true,
	CharacterRemoving = true,
	ChildAdded = true,
	ChildRemoved = true,
	DescendantAdded = true,
	Destroying = true,
}

-- Fake Instance: properties, children by name, attributes, and signals that can be fired.
local function newInstance(className: string): any
	local children: { any } = {}
	local props: any = {
		ClassName = className,
		Name = className,
		AbsolutePosition = { X = 0, Y = 0 },
		AbsoluteSize = { X = 0, Y = 0 },
	}
	if className == "TextButton" then
		props.Selectable = true
	end
	if className ~= "Player" and className ~= "Model" then
		props.Visible = true
	end
	local attributes: any = {}
	local signals: any = {}
	local inst: any = {}
	local methods: any = {}
	local function signal(name: string): any
		signals[name] = signals[name] or newSignal()
		return signals[name]
	end
	function methods.FindFirstChild(_: any, name: string, deep: boolean?): any
		for _, child in ipairs(children) do
			if child.Name == name then
				return child
			end
			local found = deep and child:FindFirstChild(name, true)
			if found then
				return found
			end
		end
		return nil
	end
	function methods.FindFirstChildOfClass(_: any, class: string): any
		for _, child in ipairs(children) do
			if child.ClassName == class then
				return child
			end
		end
		return nil
	end
	function methods.WaitForChild(_: any, name: string): any
		return methods.FindFirstChild(inst, name)
	end
	function methods.GetChildren(): { any }
		return table.clone(children)
	end
	function methods.IsA(_: any, class: string): boolean
		return class == className
			or (class == "GuiButton" and className == "TextButton")
			or (
				class == "GuiObject"
				and (
					className == "Frame"
					or className == "TextLabel"
					or className == "TextButton"
					or className == "ScrollingFrame"
					or className == "ImageLabel"
				)
			)
	end
	function methods.GetDescendants(): { any }
		local out = {}
		for _, child in ipairs(children) do
			table.insert(out, child)
			table.move(child:GetDescendants(), 1, #child:GetDescendants(), #out + 1, out)
		end
		return out
	end
	function methods.IsDescendantOf(_: any, ancestor: any): boolean
		local parent = props.Parent
		return parent ~= nil and (parent == ancestor or parent:IsDescendantOf(ancestor))
	end
	function methods.GetAttribute(_: any, name: string): any
		return attributes[name]
	end
	function methods.SetAttribute(_: any, name: string, value: any)
		attributes[name] = value
	end
	function methods.GetPropertyChangedSignal(_: any, name: string): any
		return signal("property " .. name)
	end
	function methods.GetAttributeChangedSignal(_: any, name: string): any
		return signal("attribute " .. name)
	end
	function methods.Destroy()
		-- Like the engine: Destroying fires on the instance and every descendant; descendants stay parented and
		-- keep their other listeners (so a leaked listener can still act on a destroyed frame).
		local function announce(instance: any)
			instance.Destroying.fire()
			for _, child in ipairs(instance:GetChildren()) do
				announce(child)
			end
		end
		announce(inst)
		inst.Parent = nil
		props.destroyed = true
		if onDestroyed then
			onDestroyed(inst)
		end
	end
	function methods._add(_: any, child: any)
		table.insert(children, child)
	end
	function methods._remove(_: any, child: any)
		table.remove(children, table.find(children, child) :: number)
	end
	return setmetatable(inst, {
		__index = function(_: any, key: string): any
			if methods[key] then
				return methods[key]
			elseif props[key] ~= nil then
				return props[key]
			elseif SIGNALS[key] then
				return signal(key)
			end
			return methods.FindFirstChild(inst, key)
		end,
		__newindex = function(_: any, key: string, value: any)
			if key == "Parent" then
				if props.Parent then
					props.Parent:_remove(inst)
				end
				if value then
					value:_add(inst)
				end
			end
			local changed = props[key] ~= value
			props[key] = value
			if (key == "IsLoaded" or key == "Visible") and changed and signals["property " .. key] then
				signals["property " .. key].fire()
			end
			if key == "Parent" and value and className == "Frame" and value.ClassName == "ScreenGui" then
				value.ChildAdded.fire(inst)
			end
		end,
	})
end

-- One fake client: services, shared modules, the real UiKit and a condition client that holds w.records.
-- pause = true: the condition modules arrive only with w.arrive().
-- queued = server messages already waiting for the InventoryCommand remote: the remote exists from the start and its
-- OnClientEvent:Connect delivers them synchronously (like the engine does for events queued during a yield).
-- bare = true: the client has no race art module (UiRaceSkin), as for a client where it failed to load.
-- Set by a case that needs the grid to build its equipment panel sibling (off by default: it adds listeners).
local equipSibling = false
-- true: the real EldoriaInput on fake contexts (InputFakes) instead of the stub, and the real Enum (newPad).
local realInput = false

local function newWorld(s: any, pause: boolean?, queued: { any }?, bare: boolean?): any
	-- loaded: IsLoaded of every new ImageLabel; set it to false before building for images still on their way.
	local w: any =
		{ records = {}, listeners = {}, warnings = {}, sent = {}, fired = {}, fail = false, loaded = true }
	local threads: { thread } = {}
	w.client = {
		get = function(itemId: string): any
			if w.fail then
				error("no data")
			end
			return w.records[itemId] or {}
		end,
		getStack = function(stackId: string): (any, boolean)
			if w.stacks == nil then
				return nil, false -- a server without stacks: the rule per itemId
			end
			return w.stacks[stackId], true
		end,
		onChanged = function(fn: any): any
			table.insert(w.listeners, fn)
			return function()
				table.remove(w.listeners, table.find(w.listeners, fn) :: number)
			end
		end,
	}
	-- New data from the server.
	function w.update(records: any)
		w.records = records
		for _, fn in ipairs(table.clone(w.listeners)) do
			fn()
		end
	end

	w.itemData = table.clone(s.itemData)
	w.requestRemote = {
		FireServer = function(_: any, request: any)
			table.insert(w.sent, request)
		end,
	}
	w.updateRemote = { OnClientEvent = newSignal() }
	local remotes: any = { SettlementRequest = w.requestRemote, SettlementUpdate = w.updateRemote }
	local modules: any = {
		UiTheme = s.theme,
		UiLayout = s.layout,
		ItemIcons = s.itemIcons,
		ItemIconImages = {
			imageFor = function(): any
				return nil
			end,
		},
		ItemData = w.itemData,
		ShieldDefs = s.shieldDefs,
		EquipmentCore = s.equipmentCore,
		EquipmentView = s.equipmentView,
		SlotKinds = s.slotKinds,
		CharacterStats = s.characterStats,
		WeaponConditionView = s.view,
		HealingUse = {
			describe = function(): any
				return nil
			end,
		},
		InventoryProtocol = s.inventoryProtocol,
		RaceData = s.raceData,
		GameMode = s.gameMode,
		SurvivorCoreAdapter = s.adapter,
		SettlementSession = s.settlementSession,
		Settlement = s.load(s.read("src/shared/Eldoria/Settlement.luau"), {}),
		UiFrameImages = s.load(s.read("src/shared/Eldoria/UiFrameImages.luau"), {}),
		UiRaceFrameImages = s.load(s.read("src/shared/Eldoria/UiRaceFrameImages.luau"), {}),
		QuestDefs = s.load(s.read("src/shared/Eldoria/QuestDefs.luau"), {}),
		Hideout = s.hideout,
		Loc = s.loc,
		LoadReadiness = s.loadReadiness,
		PlaceConfig = {
			boot = function(): any
				return { settlementChest = true }
			end,
		},
		SettlementRemotes = {
			WaitForChild = function(_: any, name: string): any
				return remotes[name]
			end,
		},
	}
	local folder = {
		WaitForChild = function(_: any, name: string): any
			return modules[name]
		end,
	}
	w.player = newInstance("Player")
	w.playerGui = newInstance("PlayerGui")
	w.playerGui.Parent = w.player
	w.playerGui.Name = "PlayerGui"
	w.gui = newInstance("ScreenGui")
	w.gui.AbsoluteSize = { X = 1280, Y = 720 }
	w.gui.Parent = w.playerGui
	w.input = newInstance("UserInputService")
	local services: any = {
		ReplicatedStorage = {
			WaitForChild = function(): any
				return folder
			end,
			FindFirstChild = function(_: any, name: string): any
				if queued and name == "InventoryCommand" then
					return {
						IsA = function(_: any, class: string): boolean
							return class == "RemoteEvent"
						end,
						FireServer = function(_: any, cmd: any)
							table.insert(w.fired, cmd)
						end,
						OnClientEvent = {
							Connect = function(_: any, fn: any): any
								for _, message in ipairs(queued) do
									fn(message)
								end
								return { Disconnect = function() end }
							end,
						},
					}
				end
				return nil
			end,
			DescendantAdded = newSignal(),
		},
		Players = { LocalPlayer = w.player },
		UserInputService = w.input,
		CollectionService = {
			AddTag = function() end,
			GetInstanceAddedSignal = function()
				return { Connect = function() end }
			end,
			GetTagged = function()
				return {}
			end,
		},
		RunService = { RenderStepped = newSignal() },
		GuiService = {
			GetGuiInset = function(): (any, any)
				return { X = 0, Y = 0 }, { X = 0, Y = 0 }
			end,
		},
		HttpService = {
			GenerateGUID = function(): string
				return "op" .. (#w.sent + 1)
			end,
			-- The quest log decodes to whatever the test put into w.questLog.
			JSONDecode = function(): any
				return w.questLog
			end,
		},
		Workspace = {},
	}
	w.controls = InputFakes.stub()
	if realInput then
		w.input.MouseEnabled = true
		w.input.IsKeyDown = function(): boolean
			return false
		end
		w.input.GetFocusedTextBox = function(): any
			return nil
		end
		w.controls = InputFakes.install({
			load = function(path: string, environment: any): any
				return s.load(s.read(path), environment)
			end,
			newSignal = newSignal,
			enum = s.roblox.Enum,
			modules = { InputMap = s.inputMap, InputRules = s.inputRules, MouseAim = s.mouseAim },
			input = w.input,
		})
		local getGuiInset = services.GuiService.GetGuiInset
		services.GuiService = w.controls.gui
		services.GuiService.GetGuiInset = getGuiInset
	end
	local clientModules: any = { EldoriaInput = if realInput then w.controls.module else w.controls }
	local function udim2(sx: number?, ox: number?, sy: number?, oy: number?): any
		return { X = { Scale = sx or 0, Offset = ox or 0 }, Y = { Scale = sy or 0, Offset = oy or 0 } }
	end
	local environment: any = {
		game = {
			PlaceId = 1,
			GameId = 1,
			GetService = function(_: any, name: string): any
				return services[name]
			end,
		},
		script = {
			Parent = {
				FindFirstChild = function(_: any, name: string): any
					return clientModules[name]
				end,
				WaitForChild = function(_: any, name: string): any
					if name == "WeaponConditionClient" and pause then
						coroutine.yield()
					end
					return clientModules[name]
				end,
			},
		},
		require = function(module: any): any
			return module
		end,
		task = {
			spawn = function(fn: any)
				local thread = coroutine.create(fn)
				table.insert(threads, thread)
				assert(coroutine.resume(thread))
			end,
			delay = function() end,
			wait = function()
				coroutine.yield()
			end,
		},
		warn = function(text: string)
			if has(text, "] weapon condition") then
				table.insert(w.warnings, text)
			end
		end,
		Instance = {
			new = function(className: string): any
				local instance = newInstance(className)
				if className == "ImageLabel" then
					instance.IsLoaded = w.loaded
				end
				return instance
			end,
		},
		Rect = {
			new = function(x0: number, y0: number, x1: number, y1: number): any
				return { Min = { X = x0, Y = y0 }, Max = { X = x1, Y = y1 } }
			end,
		},
		NumberSequence = { new = function() end },
		Color3 = {
			new = function() end,
			fromRGB = function(r: number, g: number, b: number): string
				return r .. "," .. g .. "," .. b
			end,
		},
		ColorSequence = { new = function() end },
		UDim = { new = function() end },
		Vector2 = {
			new = function(x: number, y: number): any
				return { X = x, Y = y }
			end,
		},
		UDim2 = {
			new = udim2,
			fromOffset = function(x: number, y: number): any
				return udim2(0, x, 0, y)
			end,
			fromScale = function(x: number, y: number): any
				return udim2(x, 0, y, 0)
			end,
		},
		Enum = setmetatable({}, {
			__index = function(_: any, enum: string): any
				return setmetatable({}, {
					__index = function(_: any, item: string): string
						return enum .. "." .. item
					end,
				})
			end,
		}),
	}
	if realInput then
		environment.Enum = s.roblox.Enum
	end
	function w.run(path: string): any
		return s.load(s.read(path), environment)
	end
	w.kit = w.run(KIT)
	clientModules.UiKit = w.kit
	clientModules.UiFrames = w.run(FRAMES)
	if not bare then
		clientModules.UiRaceSkin = w.run(SKIN)
		w.skin = clientModules.UiRaceSkin
	end
	clientModules.WeaponConditionClient = w.client
	clientModules.EldoriaLootPanel = w.run(LOOT)
	if equipSibling then
		clientModules.EldoriaEquipmentPanel = w.run(EQUIPMENT)
	end
	-- Lets the waiting condition load go on.
	function w.arrive()
		pause = false
		for _, thread in ipairs(threads) do
			if coroutine.status(thread) == "suspended" then
				assert(coroutine.resume(thread))
			end
		end
	end
	-- What a cell shows: "?" or the rarity name of its border.
	function w.look(frame: any): string
		local cue = frame:FindFirstChild("MixedCue")
		if cue and cue.Visible then
			return "?"
		end
		for name, value in pairs(s.theme.rarityColors) do
			if table.concat(value, ",") == frame.RarityBorder.Stroke.Color then
				return name
			end
		end
		return "unknown"
	end
	return w
end

-- ----- character sheet -----

local function newSheet(s: any, pause: boolean?): any
	local w = newWorld(s, pause)
	w.previews = 0
	local character = newInstance("Model")
	character.Clone = nil
	w.character = setmetatable({
		Clone = function()
			w.previews += 1
			return nil
		end,
	}, {
		__index = character,
		__newindex = function(_: any, key: string, value: any)
			character[key] = value
		end,
	})
	w.player.Character = w.character
	w.sheet = w.run(SHEET).init({ gui = w.gui, kit = w.kit })
	-- Takes a Tool in hand; nil = empty hand.
	function w.hold(itemId: string?)
		local old = character:FindFirstChildOfClass("Tool")
		if old then
			old:Destroy()
			character.ChildRemoved.fire(old)
		end
		if itemId then
			local tool = newInstance("Tool")
			tool:SetAttribute("ItemId", itemId)
			tool:SetAttribute("InstanceId", "g1")
			tool.Parent = character
			character.ChildAdded.fire(tool)
		end
	end
	function w.hand(): string
		return w.look(w.gui.CharacterSheet.Content.MainHand)
	end
	return w
end

-- ----- loot window behind the real grid -----

local function newLoot(s: any, pause: boolean?, bare: boolean?, queued: { any }?): any
	local w = newWorld(s, pause, queued, bare)
	w.grid = w.run(GRID).init({ gui = w.gui, kit = w.kit })
	w.rev = 0
	-- One stack per { itemId, quantity }, as a server snapshot.
	function w.snapshot(entries: { any })
		w.rev += 1
		local stacks = {}
		for i, entry in ipairs(entries) do
			table.insert(stacks, {
				instanceId = "s" .. i,
				itemId = entry[1],
				quantity = entry[2] or 1,
				secured = false,
				x = i - 1,
				y = 0,
				rotated = false,
				w = 1,
				h = 1,
			})
		end
		w.grid.onServerMessage({ t = "snapshot", rev = w.rev, w = 6, h = 4, stacks = stacks })
	end
	function w.bag(itemIds: { string })
		w.rev += 1
		local items = {}
		for _, itemId in ipairs(itemIds) do
			table.insert(items, { itemId = itemId, count = 1, w = 1, h = 1 })
		end
		w.grid.onServerMessage({ t = "loot", bagId = 1, rev = w.rev, items = items })
	end
	local function frames(parent: any, name: string): { any }
		local out = {}
		for _, child in ipairs(parent:GetChildren()) do
			if child.Name == name then
				table.insert(out, child)
			end
		end
		return out
	end
	local function looks(list: { any }): string
		local out = {}
		for _, frame in ipairs(list) do
			table.insert(out, w.look(frame))
		end
		return table.concat(out, ", ")
	end
	function w.entries(): { any }
		return frames(w.gui.LootPanel.Container, "Entry")
	end
	function w.own(): { any }
		return frames(w.gui.LootPanel.OwnGrid, "Stack")
	end
	function w.bagLooks(): string
		return looks(w.entries())
	end
	function w.ownLooks(): string
		return looks(w.own())
	end
	return w
end

-- ----- settlement chest panel -----

local function newChest(s: any, pause: boolean?): any
	local w = newWorld(s, pause)
	w.run(SETTLEMENT)
	local content = w.playerGui.EldoriaSettlement.SettlementPanel.Content
	w.panel = w.playerGui.EldoriaSettlement.SettlementPanel
	-- stash and bag = { { itemId, count, stackIds? }, ... }
	local function state(stash: { any }, bag: { any }): any
		local function list(entries: { any }): { any }
			local out = {}
			for _, entry in ipairs(entries) do
				table.insert(out, { itemId = entry[1], count = entry[2], stackIds = entry[3] })
			end
			return out
		end
		return {
			revision = 1,
			workbenchLevel = 1,
			maxLevel = 2,
			stash = list(stash),
			stacks = #stash,
			capacity = 10,
			depositable = list(bag),
			depositEnabled = true,
		}
	end
	function w.message(kind: string, stash: { any }, bag: { any })
		w.updateRemote.OnClientEvent.fire({ kind = kind, state = state(stash, bag) })
	end
	local function look(list: string, itemId: string): string
		return w.look(content[list][itemId].Slot)
	end
	function w.stash(itemId: string): string
		return look("Stash", itemId)
	end
	function w.held(itemId: string): string
		return look("Depositable", itemId)
	end
	function w.row(itemId: string): any
		return content.Depositable[itemId]
	end
	return w
end

-- ----- race art (UiRaceSkin) -----

local function childrenNamed(parent: any, name: string): { any }
	local out = {}
	for _, child in ipairs(parent:GetChildren()) do
		if child.Name == name then
			table.insert(out, child)
		end
	end
	return out
end

local function gridOf(w: any): any
	return w.gui.InventoryGridPanel.Content.Grid
end

local function stacksOf(w: any): { any }
	return childrenNamed(gridOf(w).Stacks, "Stack")
end

-- The pointer over grid cell (cx, 0) of the fake grid (52 px cells, 3 px gap).
local function at(cx: number, kind: string): any
	return { UserInputType = { Name = kind }, Position = { X = cx * 55 + 10, Y = 10 } }
end

local function oneEach(frame: any, message: string)
	eq(#childrenNamed(frame, "KitSlot"), 1, message .. ": one slot image")
	eq(#childrenNamed(frame, "KitRing"), 1, message .. ": one ring image")
end

-- ----- gamepad (the real input layer, grid, equipment and loot window, wired as in EldoriaClient) -----

-- The pad world is dynamic; only the two stack builders are typed, so that mixed { itemId, count } literals check.
type Pad = { [string]: any, snapshot: ({ { any } }, any?) -> (), bag: ({ { any } }) -> () }

local function newPad(s: any, view: any?): Pad
	realInput, equipSibling = true, true
	local ok, w = pcall(newWorld, s, false, {})
	realInput, equipSibling = false, false
	assert(ok, w)
	w.gui.AbsoluteSize = view or w.gui.AbsoluteSize
	-- The value preview of the equipment writes these two colours as hex; the fake colours are plain strings.
	local color = w.skin.color
	w.skin.color = function(name: string): any
		if name == "good" or name == "bad" then
			return {
				ToHex = function(): string
					return name
				end,
			}
		end
		return color(name)
	end
	local gui = w.controls.gui
	-- The engine: the selection fires the signals of the buttons, and a destroyed button is not selected any more.
	local before: any = nil
	gui:GetPropertyChangedSignal("SelectedObject"):Connect(function()
		local old, new = before, gui.SelectedObject
		before = new
		if old then
			old.SelectionLost.fire()
		end
		if new then
			new.SelectionGained.fire()
		end
	end)
	onDestroyed = function(instance: any)
		local object = gui.SelectedObject
		if object and (object == instance or object:IsDescendantOf(instance)) then
			gui.SelectedObject = nil
		end
	end
	-- The registration block and the two listeners of the real EldoriaClient.
	local client = s.read("src/client/EldoriaClient.client.luau")
	local register = client:match("\n(gui%.ChildAdded:Connect%(function%(child%).-\nend%))\n")
	local listen = client:match('\n(EldoriaInput%.on%("itemsUse".-)EldoriaInput%.on%("crafting"')
	assert(register and listen, "the wiring in EldoriaClient")
	-- invGridCtl through a proxy: the grid is made after the listeners, as in the game.
	local wiring: any = {
		gui = w.gui,
		EldoriaInput = w.controls.module,
		invGridCtl = setmetatable({}, {
			__index = function(_: any, key: string): any
				return w.grid[key]
			end,
		}),
	}
	s.load(register .. "\n" .. listen, wiring)
	w.used = {}
	w.grid = w.run(GRID).init({
		gui = w.gui,
		kit = w.kit,
		onUse = function(itemId: string)
			table.insert(w.used, itemId)
		end,
	})
	w.controls.prefer("Gamepad")
	-- stacks = { { itemId, quantity?, w?, h? } } next to each other in row 0.
	w.rev = 0
	function w.snapshot(entries: { any }, equipment: any?)
		w.rev += 1
		local stacks, x = {}, 0
		for i, entry in ipairs(entries) do
			table.insert(stacks, {
				instanceId = "s" .. i,
				itemId = entry[1],
				quantity = entry[2] or 1,
				secured = false,
				x = x,
				y = 0,
				rotated = false,
				w = entry[3] or 1,
				h = entry[4] or 1,
			})
			x += entry[3] or 1
		end
		w.grid.onServerMessage({
			t = "snapshot",
			rev = w.rev,
			w = 6,
			h = 4,
			stacks = stacks,
			equipment = equipment,
		})
	end
	-- items = { { itemId, count } }
	function w.bag(items: { any })
		w.rev += 1
		local list = {}
		for _, entry in ipairs(items) do
			table.insert(list, { itemId = entry[1], count = entry[2], w = 1, h = 1 })
		end
		w.grid.onServerMessage({ t = "loot", bagId = 1, rev = w.rev, items = list })
		w.controls.flush()
	end
	function w.closed()
		w.rev += 1
		w.grid.onServerMessage({ t = "lootClosed", bagId = 1, rev = w.rev })
		w.controls.flush()
	end
	function w.show(visible: boolean)
		w.grid.setVisible(visible)
		w.controls.flush()
	end
	function w.cells(): { any }
		return childrenNamed(gridOf(w), "PadCell")
	end
	function w.cell(cx: number, cy: number): any
		return w.cells()[cy * 6 + cx + 1]
	end
	-- ButtonA on the selected button, as the engine reports it.
	function w.buttonA()
		local object = gui.SelectedObject
		object.Activated.fire({ UserInputType = s.roblox.Enum.UserInputType.Gamepad1 })
		object.MouseButton1Click.fire()
		w.controls.flush()
	end
	function w.tap(name: string)
		w.controls.tap(name)
		w.controls.flush()
	end
	function w.last(): any
		return w.fired[#w.fired]
	end
	return w
end

local cases: { Case } = {
	{
		name = "gamepad grid: one target per cell, A is a click on it, the selection shows the preview",
		run = function(s)
			local w = newPad(s)
			local gui = w.controls.gui
			w.snapshot({ { "Wood", 3 }, { "Bandage", 2 } })
			w.show(true)
			eq(#w.cells(), 24, "one per cell")
			eq(gridOf(w).Hit.Selectable, false, "not the hit layer")
			check(w.cell(0, 0).ZIndex < gridOf(w).Hit.ZIndex, "below the hit layer")
			eq(
				gui.SelectedObject,
				w.cell(0, 0),
				"opening selects the first cell, not the equipment beside it"
			)
			local targets = w.cells()
			local hover = gridOf(w).Hover
			eq(hover.Visible, true, "preview of the stack under the selection")
			w.cell(0, 0).Activated.fire({ UserInputType = s.roblox.Enum.UserInputType.MouseButton1 })
			w.cell(0, 0).Activated.fire({ UserInputType = s.roblox.Enum.UserInputType.Touch })
			check(has(w.gui.InventoryGridPanel.Info.Text, "Click an item"), "only a gamepad activates a cell")
			w.buttonA()
			check(has(w.gui.InventoryGridPanel.Info.Text, "Wood"), "A selects the stack")
			gui.SelectedObject = w.cell(3, 2)
			eq(hover.Visible, true, "preview of the move")
			eq(hover.Position.X.Offset, w.cell(3, 2).Position.X.Offset, "at the cell")
			w.buttonA()
			eq(w.last().op, "move", "A on a free cell moves")
			eq(w.last().x, 3, "x")
			eq(w.last().y, 2, "y")
			eq(hover.Visible, true, "the redraw keeps the preview, no pointer brings it back")
			w.snapshot({ { "Wood", 3 }, { "Bandage", 2 } })
			w.controls.flush()
			eq(w.cells()[1], targets[1], "a redraw builds no new targets")
			eq(gui.SelectedObject, w.cell(3, 2), "and keeps the selection")
			gui.SelectedObject = w.gui.InventoryGridPanel["UseButton"]
			eq(hover.Visible, false, "no preview outside the grid")
		end,
	},
	{
		name = "gamepad grid: X uses or equips the selected stack, Y rotates it, B closes grid and equipment",
		run = function(s)
			local w = newPad(s)
			w.snapshot({ { "Bandage", 2 }, { DAGGER, 1, 1, 2 } })
			w.show(true)
			w.tap("ButtonX")
			eq(#w.used + #w.fired, 0, "nothing selected")
			w.buttonA()
			w.tap("ButtonX")
			eq(table.concat(w.used, ","), "Bandage", "X uses")
			w.controls.select(w.cell(1, 0))
			w.buttonA()
			w.tap("ButtonX")
			eq(w.last().op, "equip", "X equips")
			w.controls.select(w.cell(3, 1))
			local hover = gridOf(w).Hover
			local wide = hover.Size.X.Offset
			w.tap("ButtonY")
			check(has(w.gui.InventoryGridPanel.Info.Text, "rotated"), "Y rotates")
			check(hover.Size.X.Offset > wide, "the preview turns with it")
			eq(w.controls.prompts.Enabled, false, "prompts off")
			w.tap("ButtonB")
			eq(w.gui.InventoryGridPanel.Visible, false, "B closes the grid")
			eq(w.gui.EquipmentPanel.Visible, false, "and the equipment")
			eq(w.controls.gui.SelectedObject, nil, "nothing selected")
			eq(w.controls.prompts.Enabled, true, "prompts back")
			eq(w.controls.module.trigger("back"), false, "no hidden panel is left open for Back")
			local fired = #w.fired
			w.tap("ButtonX")
			w.tap("ButtonY")
			eq(#w.fired + #w.used, fired + 1, "the keys are off with the windows")
		end,
	},
	{
		name = "gamepad equipment: L1/R1 switch, a redraw keeps the slot, B closes, loot hides the panel",
		run = function(s)
			local w = newPad(s)
			local gui = w.controls.gui
			w.snapshot({ { DAGGER } })
			w.show(true)
			w.gui.EquipmentPanel.AbsolutePosition = { X = 400, Y = 0 }
			w.tap("ButtonR1")
			check(gui.SelectedObject:IsDescendantOf(w.gui.EquipmentPanel), "R1: equipment")
			local slot = w.gui.EquipmentPanel.Doll.Slot_offhand
			gui.SelectedObject = slot
			w.snapshot({ { DAGGER } })
			w.controls.flush()
			check(slot.destroyed, "the slot was built anew")
			eq(gui.SelectedObject, w.gui.EquipmentPanel.Doll.Slot_offhand, "same slot selected")
			w.tap("ButtonL1")
			eq(gui.SelectedObject, w.cell(0, 0), "L1: back to the grid")
			w.tap("ButtonR1")
			w.bag({ { "Wood", 3 } })
			eq(w.gui.EquipmentPanel.Visible, false, "the loot window hides the equipment")
			eq(gui.SelectedObject, childrenNamed(w.gui.LootPanel.Container, "Entry")[1], "selection moves on")
			w.gui.LootPanel.AbsolutePosition = { X = 400, Y = 0 }
			w.tap("ButtonR1")
			eq(gui.SelectedObject, w.cell(0, 0), "the hidden equipment is not in the ring")
			w.closed()
			eq(w.gui.EquipmentPanel.Visible, true, "back after the loot")
			w.tap("ButtonR1")
			w.tap("ButtonB")
			eq(w.gui.InventoryGridPanel.Visible, false, "B in the equipment closes the grid too")
		end,
	},
	{
		name = "gamepad loot: A takes the stack, X one, Y all, the selection stays at its place, B asks to close",
		run = function(s)
			local w = newPad(s)
			local gui = w.controls.gui
			w.snapshot({ { "Bandage", 2 } })
			w.bag({ { "Wood", 3 }, { "Stone", 2 }, { "Bread", 2 } })
			local function entry(index: number): any
				return childrenNamed(w.gui.LootPanel.Container, "Entry")[index]
			end
			eq(gui.SelectedObject, entry(1), "first entry")
			eq(w.gui.LootPanel.Container.Selectable, false, "not the list itself")
			for _, one in ipairs(childrenNamed(w.gui.LootPanel.Container, "TakeOne")) do
				eq(one.Selectable, false, "not the small button")
			end
			check(has(w.gui.LootPanel.Hint.Text, "△ Take all"), "hint")
			w.buttonA()
			eq(w.last().op, "lootTake", "A")
			eq(w.last().n, nil, "the whole stack")
			gui.SelectedObject = entry(3)
			w.tap("ButtonX")
			eq(w.last().itemId, "Bread", "X: the selected entry")
			eq(w.last().n, 1, "one")
			w.bag({ { "Wood", 3 }, { "Stone", 2 }, { "Bread", 1 } })
			eq(gui.SelectedObject, entry(3), "kept after the redraw")
			w.bag({ { "Wood", 3 }, { "Stone", 2 } })
			eq(gui.SelectedObject, entry(2), "the last one was taken: the one before")
			w.tap("ButtonY")
			eq(w.last().op, "lootTakeAll", "Y")
			w.bag({})
			check(
				gui.SelectedObject and gui.SelectedObject:IsDescendantOf(w.gui.LootPanel),
				"empty: a button"
			)
			local fired = #w.fired
			w.tap("ButtonX")
			eq(#w.fired, fired, "X without an entry")
			w.tap("ButtonB")
			eq(w.last().op, "lootClose", "B asks the server")
			eq(w.gui.LootPanel.Visible, true, "open until it answers")
			w.closed()
			eq(w.gui.LootPanel.Visible, false, "closed")
			eq(w.controls.prompts.Enabled, true, "prompts back")
		end,
	},
	{
		name = "gamepad loot: beside the open grid X and Y follow the selection; on a small screen the grid is out",
		run = function(s)
			local w = newPad(s)
			local gui = w.controls.gui
			w.snapshot({ { "Bandage", 2 } })
			w.show(true)
			w.buttonA()
			w.bag({ { "Wood", 3 } })
			eq(gui.SelectedObject, w.cell(0, 0), "the selection in the grid stays")
			w.tap("ButtonX")
			eq(#w.used, 1, "X uses in the grid")
			eq(#w.fired, 0, "and takes nothing")

			local small = newPad(s, { X = 801, Y = 355 })
			gui = small.controls.gui
			small.snapshot({ { "Bandage", 2 } })
			small.show(true)
			eq(gui.SelectedObject, small.cell(0, 0), "grid")
			small.bag({ { "Wood", 3 } })
			local entry = small.gui.LootPanel.Container.Entry
			eq(small.cell(0, 0).Selectable, false, "cells off the screen")
			eq(small.gui.InventoryGridPanel.UseButton.Selectable, false, "buttons too")
			eq(gui.SelectedObject, entry, "the loot window takes the selection")
			small.tap("ButtonR1")
			eq(gui.SelectedObject, entry, "R1 does not leave the screen")
			small.closed()
			eq(small.cell(0, 0).Selectable, true, "back on the screen")
			eq(gui.SelectedObject, small.cell(0, 0), "and selected")
		end,
	},
	{
		name = "gamepad hint: one more row in the grid only with a gamepad; mouse and touch keep their layout",
		run = function(s)
			local w = newPad(s)
			w.controls.prefer("KeyboardAndMouse")
			w.snapshot({ { "Wood", 3 } })
			w.show(true)
			local height = w.gui.InventoryGridPanel.Size.Y.Offset
			eq(w.gui.InventoryGridPanel:FindFirstChild("PadHint"), nil, "no hint with a mouse")
			eq(w.controls.gui.SelectedObject, nil, "no selection with a mouse")
			w.bag({ { "Wood", 3 } })
			eq(w.gui.LootPanel.Hint.Text, s.layout.LOOT_TAKE_HINT, "mouse hint")
			local size = w.gui.LootPanel.Size.Y.Offset
			w.closed()
			w.show(false)
			w.controls.prefer("Gamepad")
			w.player.LocaleId = "de-de"
			w.show(true)
			local panel = w.gui.InventoryGridPanel
			eq(#childrenNamed(w.gui, "InventoryGridPanel"), 1, "one frame")
			eq(panel.PadHint.Text, "□ Benutzen  △ Drehen  L1/R1 Wechseln  ○ Schließen", "German")
			eq(panel.Size.Y.Offset, height + 20, "one row")
			eq(w.controls.gui.SelectedObject, w.cell(0, 0), "the new frame is registered and selected")
			w.bag({ { "Wood", 3 } })
			check(has(w.gui.LootPanel.Hint.Text, "□ Eins nehmen"), "loot hint")
			eq(w.gui.LootPanel.Size.Y.Offset, size, "same loot window")
			w.closed()
			w.show(false)
			w.controls.prefer("Touch")
			w.show(true)
			eq(w.gui.InventoryGridPanel:FindFirstChild("PadHint"), nil, "no hint on touch")
		end,
	},
	{
		name = "small screens: loot window fitted and centred, grid moved away, restored; desktop unchanged",
		run = function(s)
			local w = newLoot(s)
			w.gui.DisplayOrder = 3
			w.gui.AbsoluteSize = { X = 801, Y = 355 }
			w.snapshot({ { LEGACY } })
			w.grid.setVisible(true)
			-- Pretend the grid is drawn wide: the desktop loot window must clear it, the compact one ignores it.
			local gridPanel = w.gui.InventoryGridPanel
			gridPanel.AbsolutePosition = { X = 16, Y = 0 }
			gridPanel.AbsoluteSize = { X = 600, Y = 300 }
			eq(gridPanel.Position.X.Offset, 16, "grid at x = 16 while no loot is open")
			eq(gridPanel.ZIndex, 10, "grid is above the sibling buttons")
			eq(w.gui.DisplayOrder, 27, "gui raised while the grid is open")
			w.bag({ "Wood" })
			local loot = w.gui.LootPanel
			local scale = loot:FindFirstChildOfClass("UIScale")
			eq(scale ~= nil, true, "loot window has a UIScale")
			eq(scale.Scale > 0 and scale.Scale <= 1, true, "scale in (0, 1]")
			local panelW, panelH = loot.Size.X.Offset, loot.Size.Y.Offset
			eq(loot.AnchorPoint.X, 0, "pixel anchor x")
			eq(loot.AnchorPoint.Y, 0, "pixel anchor y")
			eq(
				loot.Position.X.Offset,
				math.max(0, (801 - panelW * scale.Scale) / 2),
				"centred, grid edge ignored"
			)
			eq(loot.Position.Y.Offset, math.max(0, (355 - panelH * scale.Scale) / 2), "centred vertically")
			eq(panelW * scale.Scale <= 801 and panelH * scale.Scale <= 355, true, "fits the view")
			eq(loot.ZIndex, 10, "loot above the sibling buttons")
			eq(gridPanel.Visible, true, "grid stays Visible for the state logic")
			eq(gridPanel.Position.X.Offset >= 801, true, "grid moved off-screen while loot is open")
			eq(w.gui.DisplayOrder, 27, "gui stays raised")
			w.rev += 1
			w.grid.onServerMessage({ t = "lootClosed", bagId = 1, rev = w.rev })
			eq(gridPanel.Position.X.Offset, 16, "grid back at x = 16 after the loot closed")
			eq(w.gui.DisplayOrder, 27, "grid still open: still raised")
			w.grid.setVisible(false)
			eq(w.gui.DisplayOrder, 3, "previous DisplayOrder restored")
			-- Desktop: no UIScale, the loot window clears the grid, the grid never moves.
			w.grid.setVisible(true)
			w.gui.AbsoluteSize = { X = 1280, Y = 720 }
			w.bag({ "Wood" })
			eq(w.gui.LootPanel:FindFirstChildOfClass("UIScale"), nil, "no UIScale on desktop")
			eq(w.gui.LootPanel.ZIndex, 1, "ZIndex restored on desktop")
			eq(w.gui.LootPanel.Position.X.Offset, 632, "desktop: right of the grid by the margin")
			eq(gridPanel.Position.X.Offset, 16, "desktop: grid stays")
			eq(gridPanel.ZIndex, 1, "desktop: grid ZIndex restored")
			eq(w.gui.DisplayOrder, 3, "desktop: DisplayOrder untouched")
		end,
	},
	{
		name = "small screens: equipment panel fitted beside the grid via setVisible, restored on desktop",
		run = function(s)
			equipSibling = true
			local w = newLoot(s)
			equipSibling = false
			w.gui.AbsoluteSize = { X = 801, Y = 355 }
			w.snapshot({ { LEGACY } })
			w.grid.setVisible(true)
			local gridPanel = w.gui.InventoryGridPanel
			local equip = w.gui.EquipmentPanel
			local scale = equip:FindFirstChildOfClass("UIScale")
			eq(scale ~= nil, true, "equipment panel has a UIScale on a small screen")
			eq(scale.Scale > 0 and scale.Scale < 1, true, "scale in (0, 1)")
			eq(equip.ZIndex, 10, "equipment above the sibling buttons")
			local fullW, fullH = equip.Size.X.Offset, equip.Size.Y.Offset
			eq(equip.Position.X.Offset, 16 + gridPanel.Size.X.Offset + 12, "right of the grid by the gap")
			local x, y = equip.Position.X.Offset, equip.Position.Y.Offset
			local drawnW, drawnH = fullW * scale.Scale, fullH * scale.Scale
			eq(x >= 0 and y >= 0 and x + drawnW <= 801 and y + drawnH <= 355, true, "inside the view")
			eq(drawnW < fullW and drawnH < fullH, true, "drawn smaller than the layout size")
			-- Desktop: no UIScale, ZIndex back to the base.
			w.gui.AbsoluteSize = { X = 1280, Y = 720 }
			w.gui:GetPropertyChangedSignal("AbsoluteSize").fire()
			eq(equip:FindFirstChildOfClass("UIScale"), nil, "no UIScale on desktop")
			eq(equip.ZIndex, 1, "ZIndex back to base")
			eq(equip.Position.X.Offset, 16 + gridPanel.Size.X.Offset + 12, "desktop: still beside the grid")
		end,
	},
	{
		name = "small screens: settlement window refits when its own gui is resized",
		run = function(s)
			local w = newWorld(s)
			w.run(SETTLEMENT)
			local gui = w.playerGui.EldoriaSettlement
			local scale = gui.SettlementPanel:FindFirstChildOfClass("UIScale")
			eq(scale ~= nil, true, "settlement panel has a UIScale")
			gui.AbsoluteSize = { X = 801, Y = 355 }
			gui:GetPropertyChangedSignal("AbsoluteSize").fire()
			local small = scale.Scale
			eq(small < 0.6 and small >= 0.4, true, "scaled down for the small screen")
			gui.AbsoluteSize = { X = 1920, Y = 1080 }
			gui:GetPropertyChangedSignal("AbsoluteSize").fire()
			eq(scale.Scale, 1, "back to full size")
		end,
	},
	{
		name = "race art grid: hover, select and deselect keep one slot and one ring; redraws add no images",
		run = function(s)
			local w = newLoot(s)
			w.snapshot({ { LEGACY }, units("Wood", 5) })
			local images = w.skin.art.IMAGES
			local hit = gridOf(w).Hit
			local function first(): any
				return stacksOf(w)[1]
			end
			oneEach(first(), "start")
			eq(first().KitSlot.Image, images.slot, "plain slot")
			eq(first().KitRing.Image, images["ring-uncommon"], "ring of the rarity")
			eq(first().Pip1.Visible, false, "the ring replaces the pips")
			eq(first().Count, nil, "no count on a single item")
			for _ = 1, 3 do
				hit.InputChanged.fire(at(0, "MouseMovement"))
				hit.MouseLeave.fire()
			end
			hit.InputChanged.fire(at(0, "MouseMovement"))
			oneEach(first(), "hover")
			eq(first().RarityGlow.Visible, true, "hover keeps its glow")
			hit.MouseLeave.fire()
			eq(first().RarityGlow.Visible, false, "and drops it")

			hit.InputBegan.fire(at(0, "MouseButton1"))
			eq(first().KitSlot.Image, images["slot-selected"], "glowing slot")
			check(first().KitSlot.Position.X.Offset < 0, "the glow reaches outside the cell")
			eq(first().ZIndex, 2, "raised above its neighbours")
			eq(first().KitRing, nil, "selected: the glow, no ring")
			check(first().Pip1.Visible, "so the pips show the rarity")
			hit.InputBegan.fire(at(1, "MouseButton1"))
			eq(first().KitSlot.Image, images.slot, "deselected")
			eq(first().ZIndex, 1, "lowered")
			oneEach(first(), "deselected")
			eq(first().KitRing.Visible, true, "ring back")
			for _ = 1, 3 do
				w.snapshot({ { LEGACY }, units("Wood", 5) })
				w.update({})
			end
			for _, frame in ipairs(stacksOf(w)) do
				eq(#childrenNamed(frame, "KitSlot"), 1, "one slot image after redraws")
				check(#childrenNamed(frame, "KitRing") <= 1, "at most one ring after redraws")
			end
			for _, cell in ipairs(childrenNamed(gridOf(w), "Cell")) do
				eq(#childrenNamed(cell, "KitSlot"), 1, "empty cells have one slot image")
				eq(cell.KitRing, nil, "and no ring")
			end
			local panel = w.gui.InventoryGridPanel
			eq(#childrenNamed(panel, "KitWindow"), 1, "one window image")
			eq(panel.KitWindow.Image, images.window, "the window art")
			eq(panel.BackgroundColor3, "34,39,60", "on opaque navy")
			eq(panel.InnerFrame.Visible, false, "wood trim hidden")
			eq(panel["CloseButton [Esc]Frame"], nil, "no stray image")
			eq(panel["Close [Esc]ButtonFrame"].Image, images.button, "button art")
		end,
	},
	{
		name = "race art grid: a mixed stack has no rarity ring; an arriving record adds one",
		run = function(s)
			local w = newLoot(s)
			w.snapshot({ { DAGGER } })
			local frame = stacksOf(w)[1]
			eq(w.look(frame), "?", "mixed")
			eq(frame.KitRing, nil, "no ring")
			w.update({ [DAGGER] = { rec("Rare") } })
			eq(frame.KitRing.Image, w.skin.art.IMAGES["ring-rare"], "ring of the record")
			w.update({})
			eq(frame.KitRing.Visible, false, "unknown again: hidden")
			oneEach(frame, "reused")
		end,
	},
	{
		name = "race art loot and equipment: entries are skinned, the own grid is not, slot labels stay readable",
		run = function(s)
			local w = newLoot(s)
			w.snapshot({ { LEGACY } })
			w.bag({ LEGACY })
			w.bag({ LEGACY })
			local entry = w.entries()[1]
			oneEach(entry, "entry")
			eq(w.own()[1].KitSlot, nil, "plain cell styling in the own grid")
			check(w.own()[1].Pip1.Visible, "with its pips")

			local e = newWorld(s)
			e.stacks = { e1 = rec("Rare", 85, 170) }
			local panel = e.run(EQUIPMENT).init({ gui = e.gui, kit = e.kit, skin = e.skin })
			panel.onOwnModel({
				stacks = {},
				equipment = { { slot = "offhand", instanceId = "e1", itemId = "WoodenShield" } },
			})
			panel.onOwnModel({
				stacks = {},
				equipment = { { slot = "offhand", instanceId = "e1", itemId = "WoodenShield" } },
			})
			local doll = e.gui.EquipmentPanel.Doll
			check(doll.Slot_head.Text ~= "", "slot label kept")
			eq(doll.Slot_head.KitSlot, nil, "the art is behind the button, not over its text")
			eq(doll.Slot_headKitSlotFrame.Image, e.skin.art.IMAGES.slot, "as a sibling")
			eq(doll.Slot_headKitSlotFrame.BackgroundTransparency, 0, "opaque backing")
			eq(doll.Slot_head.RarityBorder.Visible, false, "an empty cell has no rarity border")
			eq(doll.Slot_offhand.KitRing.Image, e.skin.art.IMAGES["ring-rare"], "worn item ring")
			eq(#childrenNamed(doll.Slot_offhand, "KitRing"), 1, "one ring")
		end,
	},
	{
		name = "race art not loaded: the code look stays until each image arrives, then follows the latest state",
		run = function(s)
			local w = newLoot(s)
			w.loaded = false
			w.snapshot({ { LEGACY }, units("Wood", 5) })
			local hit = gridOf(w).Hit
			local frame, slot, ring
			-- A click redraws the stacks, so the frame and its images are fetched again.
			local function fetch()
				frame = stacksOf(w)[1]
				slot, ring = frame.KitSlot, frame:FindFirstChild("KitRing")
			end
			fetch()
			local function code(thickness: number, message: string)
				eq(frame.RarityBorder.Stroke.Thickness, thickness, message .. ": border")
				check(frame.RarityBorder.Visible, message .. ": border shown")
				check(frame.RarityGlow.Visible, message .. ": glow")
			end
			check(frame.Pip1.Visible, "pips while the ring is missing")
			code(2, "unloaded")
			-- State changes before any signal.
			hit.InputBegan.fire(at(0, "MouseButton1"))
			fetch()
			check(frame.RaritySelected.Visible and frame.Pip1.Visible, "selected: code ring and pips")
			code(3, "selected, unloaded")
			hit.InputBegan.fire(at(1, "MouseButton1"))
			fetch()
			local mark = frame:FindFirstChild("RaritySelected")
			check(mark == nil or not mark.Visible, "deselected")
			check(frame.Pip1.Visible, "still the pips")

			slot.IsLoaded = true
			check(frame.Pip1.Visible, "the pips wait for the ring")
			code(2, "slot only")
			ring.IsLoaded = true
			eq(frame.Pip1.Visible, false, "ring arrived")
			eq(frame.RarityBorder.Stroke.Thickness, 1, "thin border")
			eq(frame.RarityGlow.Visible, false, "no glow")
			ring.IsLoaded = false
			check(frame.Pip1.Visible, "gone again: pips back")
			code(2, "gone again")

			-- Selected while the slot art is missing, then it arrives: the listener uses the latest state.
			hit.InputBegan.fire(at(0, "MouseButton1"))
			fetch()
			check(frame.RaritySelected.Visible, "code selection ring")
			slot.IsLoaded = true
			eq(frame.RaritySelected.Visible, false, "the glowing slot took over")
			eq(frame.RarityBorder.Stroke.Thickness, 2, "selected art border")
			check(frame.Pip1.Visible, "selected keeps the pips")
		end,
	},
	{
		name = "race art not loaded: a rarity change before the signal decides the pips",
		run = function(s)
			local w = newLoot(s)
			w.loaded = false
			w.snapshot({ { DAGGER } })
			local frame = stacksOf(w)[1]
			w.update({ [DAGGER] = { rec("Epic") } })
			w.update({ [DAGGER] = { rec("Uncommon") } })
			check(frame.Pip1.Visible, "pips of the record")
			frame.KitSlot.IsLoaded = true
			frame.KitRing.IsLoaded = true
			for i = 1, 3 do
				check(
					frame:FindFirstChild("Pip" .. i) == nil or not frame["Pip" .. i].Visible,
					"no pip " .. i
				)
			end
			frame.KitRing.IsLoaded = false
			check(frame.Pip1.Visible, "the latest rarity")
			check(not frame.Pip2.Visible and not frame.Pip3.Visible, "not the earlier one")
		end,
	},
	{
		name = "race art not loaded: the equipment sibling image brings the art in when it arrives",
		run = function(s)
			local e = newWorld(s)
			e.loaded = false
			e.stacks = { e1 = rec("Rare", 85, 170) }
			local panel = e.run(EQUIPMENT).init({ gui = e.gui, kit = e.kit, skin = e.skin })
			panel.onOwnModel({
				stacks = {},
				equipment = { { slot = "offhand", instanceId = "e1", itemId = "WoodenShield" } },
			})
			local doll = e.gui.EquipmentPanel.Doll
			local cell = doll.Slot_offhand
			check(cell.Pip1.Visible and cell.Pip2.Visible, "pips")
			eq(cell.RarityBorder.Stroke.Thickness, 2, "code border")
			cell.KitRing.IsLoaded = true
			eq(cell.Pip1.Visible, false, "ring arrived")
			eq(cell.RarityBorder.Stroke.Thickness, 2, "the slot art is still missing")
			doll.Slot_offhandKitSlotFrame.IsLoaded = true
			eq(cell.RarityBorder.Stroke.Thickness, 1, "both arrived")
			eq(cell.RarityGlow.Visible, false, "no glow")
		end,
	},
	{
		name = "race art destroyed images: a late IsLoaded change does not touch the destroyed cell (slot, ring)",
		run = function(s)
			local w = newLoot(s)
			w.snapshot({ { LEGACY } })
			local frame = stacksOf(w)[1]
			local slot, ring = frame.KitSlot, frame.KitRing
			check(slot.IsLoaded and ring.IsLoaded, "art loaded")
			eq(frame.Pip1.Visible, false, "ring shown: pips hidden")
			eq(frame.RarityBorder.Stroke.Thickness, 1, "thin border")
			frame:Destroy()
			ring.IsLoaded = false
			eq(frame.Pip1.Visible, false, "ring: pips stay hidden")
			slot.IsLoaded = false
			eq(frame.RarityBorder.Stroke.Thickness, 1, "slot: border stays")
		end,
	},
	{
		name = "race art destroyed images: the equipment sibling slot image is released too",
		run = function(s)
			local e = newWorld(s)
			e.stacks = { e1 = rec("Rare", 85, 170) }
			local panel = e.run(EQUIPMENT).init({ gui = e.gui, kit = e.kit, skin = e.skin })
			panel.onOwnModel({
				stacks = {},
				equipment = { { slot = "offhand", instanceId = "e1", itemId = "WoodenShield" } },
			})
			local doll = e.gui.EquipmentPanel.Doll
			local cell = doll.Slot_offhand
			local sibling = doll.Slot_offhandKitSlotFrame
			check(sibling.IsLoaded and cell.KitRing.IsLoaded, "art loaded")
			eq(cell.RarityBorder.Stroke.Thickness, 1, "thin border")
			sibling:Destroy()
			sibling.IsLoaded = false
			eq(cell.RarityBorder.Stroke.Thickness, 1, "border stays")
		end,
	},
	{
		name = "settlement primary buttons: cream text with the window-coloured solid outline, enabled and disabled",
		run = function(s)
			local w = newChest(s)
			local function open(have: number)
				w.updateRemote.OnClientEvent.fire({
					kind = "open",
					state = {
						revision = 1,
						workbenchLevel = 1,
						maxLevel = 3,
						cost = { { itemId = "Wood", count = 10, have = have } },
						stash = {},
						stacks = 0,
						capacity = 10,
						depositable = {},
						depositEnabled = true,
					},
				})
			end
			open(0)
			local button = w.panel.Content.Upgrade
			for _, have in ipairs({ 10, 0 }) do
				button.TextColor3 = "1,2,3"
				button.TextStrokeColor3 = "1,2,3"
				button.TextStrokeTransparency = 0.9
				open(have)
				local label = if have >= 10 then "enabled" else "disabled"
				eq(button.TextTransparency, if have >= 10 then 0 else 0.5, label .. ": text transparency")
				eq(button.TextColor3, w.skin.color("text"), label .. ": cream text")
				eq(button.TextStrokeColor3, w.skin.color("window"), label .. ": window outline")
				eq(button.TextStrokeTransparency, 0, label .. ": solid outline")
			end
		end,
	},
	{
		name = "race art missing or malformed ids: no art, the code-drawn rarity stays, backgrounds stay navy",
		run = function(s)
			for _, images in ipairs({ {}, { slot = "bad", window = "rbxassetid://", button = 5 } }) do
				local w = newLoot(s)
				w.skin.art = { IMAGES = images, SLICES = w.skin.art.SLICES, GLOW_PAD = 10 }
				w.snapshot({ { LEGACY } })
				w.bag({ LEGACY })
				local frame = stacksOf(w)[1]
				eq(frame.KitSlot, nil, "no slot image")
				eq(frame.KitRing, nil, "no ring")
				check(frame.Pip1.Visible and frame.RarityBorder.Visible, "code rarity look")
				eq(frame.BackgroundColor3, "43,48,74", "navy cell")
				eq(w.gui.InventoryGridPanel.KitWindow, nil, "no window image")
				eq(w.gui.InventoryGridPanel.BackgroundColor3, "34,39,60", "navy window")
				eq(w.look(w.entries()[1]), "Uncommon", "loot still shows the rarity")
			end
		end,
	},
	{
		name = "race art absent: grid, loot, equipment and chest work with the code-drawn look",
		run = function(s)
			local w = newLoot(s, false, true)
			w.snapshot({ { LEGACY } })
			w.bag({ LEGACY })
			eq(stacksOf(w)[1].KitSlot, nil, "no art")
			check(stacksOf(w)[1].Pip1.Visible, "pips")
			eq(w.look(w.entries()[1]), "Uncommon", "loot")
			local c = newWorld(s, false, nil, true)
			c.run(SETTLEMENT)
			local content = c.playerGui.EldoriaSettlement.SettlementPanel.Content
			eq(content.Tabstash.Font, "Font.Fondamento", "the older look")
		end,
	},
	{
		name = "race art chest: navy window, header and swapped tab images; rows keep one ring",
		run = function(s)
			local w = newChest(s)
			local images = w.skin.art.IMAGES
			w.records = { [DAGGER] = { rec("Rare") } }
			w.message("open", { units("Wood", 3) }, { units(DAGGER, 1) })
			local panel = w.panel
			eq(panel.WindowFrame.Image, images.window, "window")
			eq(panel.Content.TitleBanner.Image, images.header, "title plate")
			local banner, tab = panel.Content.TitleBanner, panel.Content.TabstashFrame
			check(
				banner.Position.Y.Offset + banner.Size.Y.Offset <= tab.Position.Y.Offset,
				"banner clears tabs"
			)
			eq(panel.Content.TabstashFrame.Image, images["tab-active"], "selected tab")
			eq(panel.Content.TabbenchFrame.Image, images.tab, "other tab")
			panel.Content.Tabbench.Activated.fire()
			eq(panel.Content.TabbenchFrame.Image, images["tab-active"], "swapped")
			eq(panel.Content.TabstashFrame.Image, images.tab, "and back to plain")
			eq(panel.Content.TabstashFrame.ImageColor3, nil, "not tinted")
			local slot = w.row(DAGGER).Slot
			for _ = 1, 3 do
				w.update({ [DAGGER] = { rec("Rare") } })
			end
			oneEach(slot, "row slot")
			eq(slot.KitRing.Image, images["ring-rare"], "ring")
			eq(slot.Inner.BackgroundTransparency, 1, "the art shows through")
		end,
	},
	{
		name = "rarity panels helper: shownRarity is false for exactly the rolled weapons and shields, else nil",
		run = function(s)
			local kit = newWorld(s).kit
			for _, row in ipairs(s.weaponDefs.rows) do
				eq(kit.shownRarity(row.id), false, row.id)
			end
			eq(kit.shownRarity("WoodenShield"), false, "a shield is rolled too")
			for itemId in pairs(s.itemData.Items) do
				if not s.shieldDefs.isConditioned(itemId) then
					eq(kit.shownRarity(itemId), nil, itemId)
				end
			end
			eq(kit.shownRarity("NoSuchItem"), nil, "unknown id")
			eq(kit.shownRarity(nil), nil, "no item")
		end,
	},
	{
		name = "rarity panels sheet: the hand shows ? until the record of its piece is known, then follows it",
		run = function(s)
			local w = newSheet(s, true)
			w.records = { [DAGGER] = { rec("Epic"), rec("Rare") } }
			w.stacks = { g0 = rec("Epic"), g1 = rec("Rare") }
			w.hold(DAGGER)
			w.sheet.toggleSheet()
			eq(w.hand(), "?", "modules not loaded")
			w.arrive()
			eq(w.hand(), "Rare", "the arrival shows the own record, not the best one")
			w.stacks = { g1 = rec("Epic") }
			w.update({})
			eq(w.hand(), "Epic", "change")
			w.stacks = {}
			w.update({})
			eq(w.hand(), "?", "record gone: not the definition")
			w.hold(LEGACY)
			eq(w.hand(), "Uncommon", "not rolled: the definition")
			w.hold(nil)
			eq(w.hand(), "Common", "empty slot")
			w.fail = true
			w.hold(DAGGER)
			eq(w.hand(), "?", "an error falls back")
			eq(table.concat(w.warnings, "; "), "", "no warning")
		end,
	},
	{
		name = "rarity panels sheet: one listener however often it opens; an update touches the open hand slot only",
		run = function(s)
			local w = newSheet(s, true)
			for _ = 1, 3 do
				w.sheet.toggleSheet()
				w.sheet.toggleSheet()
			end
			eq(#w.listeners, 0, "still waiting")
			w.arrive()
			for _ = 1, 3 do
				w.sheet.toggleSheet()
				w.sheet.toggleSheet()
			end
			eq(#w.listeners, 1, "one listener")
			w.hold(DAGGER)
			w.sheet.toggleSheet()
			eq(w.hand(), "?", "open")
			local previews = w.previews
			w.stacks = { g1 = rec("Rare") }
			w.update({})
			eq(w.hand(), "Rare", "open: follows")
			eq(w.previews, previews, "the preview is not rebuilt")
			w.sheet.toggleSheet()
			w.stacks = { g1 = rec("Epic") }
			w.update({})
			eq(w.hand(), "Rare", "closed: no work")
			w.sheet.toggleSheet()
			eq(w.hand(), "Epic", "the next open is up to date")
		end,
	},
	{
		name = "rarity panels crafting: a rolled ingredient or result shows ?, everything else its definition",
		run = function(s)
			local w = newSheet(s)
			w.records = { [DAGGER] = { rec("Rare") } }
			w.itemData.Recipes = {
				[SWORD] = { Ingredients = { [DAGGER] = 1 } },
				[LEGACY] = { Ingredients = { Wood = 1 } },
			}
			w.sheet.toggleCraft()
			local recipes = w.gui.CraftingPanel.Content.Recipes
			local rolled, plain = recipes["Recipe_" .. SWORD], recipes["Recipe_" .. LEGACY]
			eq(w.look(rolled.Ingredient1), "?", "rolled ingredient")
			eq(w.look(rolled.Result), "?", "rolled result")
			eq(w.look(plain.Ingredient1), "Common", "Wood")
			eq(w.look(plain.Result), "Uncommon", "legacy result")
			for product, recipe in pairs(s.itemData.Recipes) do
				-- The shield is the one rolled product: its result slot shows "?", since the craft rolls the rarity.
				eq(
					s.shieldDefs.isConditioned(product),
					product == "WoodenShield",
					"rolled product " .. product
				)
				for itemId in pairs(recipe.Ingredients) do
					check(not s.shieldDefs.isConditioned(itemId), "no recipe uses one today: " .. itemId)
				end
			end
		end,
	},
	{
		name = "rarity panels loot: the container never names a rolled rarity; the own inventory uses the records",
		run = function(s)
			local w = newLoot(s, true)
			w.records = { [DAGGER] = { rec("Rare") }, [SWORD] = { rec("Epic"), rec("Common") } }
			w.snapshot({ { DAGGER }, { SWORD }, { SWORD }, { LEGACY }, units("Wood", 5) })
			w.bag({ DAGGER, LEGACY, "Wood" })
			eq(w.bagLooks(), "?, Uncommon, Common", "container")
			eq(w.ownLooks(), "?, ?, ?, Uncommon, Common", "own, before the load")
			w.arrive()
			eq(w.ownLooks(), "Rare, ?, ?, Uncommon, Common", "own, loaded: two swords disagree")
			w.bag({ DAGGER, LEGACY, "Wood" })
			eq(w.bagLooks(), "?, Uncommon, Common", "the held record says nothing about the container")
			eq(#w.listeners, 1, "the grid is the only listener")
			w.grid.destroy()
			eq(#w.listeners, 0, "and it disconnects")
			eq(table.concat(w.warnings, "; "), "", "no warning")
		end,
	},
	{
		name = "rarity panels loot: a taken weapon shows ? until its record arrives, on the same frames",
		run = function(s)
			local w = newLoot(s)
			w.snapshot({ { LEGACY } })
			w.bag({ DAGGER, "Wood" })
			w.snapshot({ { LEGACY }, { DAGGER } })
			w.bag({ "Wood" })
			eq(w.ownLooks(), "Uncommon, ?", "taken, no record yet")
			local own, entry = w.own()[2], w.entries()[1]
			w.update({ [DAGGER] = { rec("Rare") } })
			eq(w.ownLooks(), "Uncommon, Rare", "record arrived")
			check(w.own()[2] == own and w.entries()[1] == entry, "restyled, not rebuilt")
			w.snapshot({ { DAGGER }, { DAGGER } })
			eq(w.ownLooks(), "?, ?", "a second unit without its record")
			w.update({ [DAGGER] = { rec("Rare"), rec("Rare") } })
			eq(w.ownLooks(), "Rare, Rare", "both agree")
			w.grid.onServerMessage({ t = "lootClosed", bagId = 1 })
			w.update({})
			w.bag({})
			eq(w.ownLooks(), "?, ?", "a change while closed shows at the next open")
		end,
	},
	{
		name = "touch buttons: grid action row is 48 px high on a touch device and rebuilds both ways",
		run = function(s)
			local w = newLoot(s, nil, nil, {})
			w.gui.AbsoluteSize = { X = 667, Y = 317 }
			w.input.PreferredInput = "PreferredInput.Touch"
			w.snapshot({ { LEGACY } })
			w.grid.setVisible(true)
			local panel = w.gui.InventoryGridPanel
			eq(panel["Close [Esc]Button"].Size.Y.Offset, 48, "touch: close button 48 px")
			eq(panel["Close [Esc]Button"].Text, "Close", "touch: no key hint")
			eq(panel["Rotate [T]Button"].Text, "Rotate", "touch: rotate label")
			eq(panel["Drop [Q]Button"].Text, "Drop", "touch: drop label")
			eq(panel["Rotate [T]Button"].TextSize, 16, "touch: text 16")
			eq(panel.Size.Y.Offset <= 317, true, "touch: the grid fits the phone view")
			eq(panel.Info.Visible, false, "touch: selection hint hidden")
			eq(#childrenNamed(w.gui, "InventoryGridPanel"), 1, "one grid frame")
			w.input.PreferredInput = nil
			w.gui:GetPropertyChangedSignal("AbsoluteSize").fire()
			w.grid.setVisible(true)
			local desk = w.gui.InventoryGridPanel
			eq(#childrenNamed(w.gui, "InventoryGridPanel"), 1, "old frame destroyed on rebuild")
			eq(desk["Close [Esc]Button"].Size.Y.Offset, 26, "desktop button height back")
			eq(desk["Close [Esc]Button"].Text, "Close [Esc]", "desktop label back")
			eq(desk.Info.Visible, true, "desktop: hint back")
			w.input.PreferredInput = "PreferredInput.Touch"
			w.grid.setVisible(true)
			eq(w.gui.InventoryGridPanel["Close [Esc]Button"].Size.Y.Offset, 48, "desktop to touch rebuilds")
		end,
	},
	{
		name = "touch buttons: loot footer buttons at least 48 px on screen, Take one toggle sends n = 1 and resets",
		run = function(s)
			local w = newLoot(s, nil, nil, {})
			w.gui.AbsoluteSize = { X = 667, Y = 317 }
			w.input.PreferredInput = "PreferredInput.Touch"
			w.input.IsKeyDown = function(): boolean
				return false
			end
			w.snapshot({ { LEGACY } })
			w.grid.setVisible(true)
			local function bag(id: number, qty: number)
				w.rev += 1
				w.grid.onServerMessage({
					t = "loot",
					bagId = id,
					rev = w.rev,
					items = { { itemId = "Wood", count = qty, w = 1, h = 1 } },
				})
			end
			bag(1, 3)
			local loot = w.gui.LootPanel
			local scale = loot:FindFirstChildOfClass("UIScale")
			local close = loot["Close [Esc]Button"]
			eq(close.Size.Y.Offset > 48, true, "design height grows to compensate the scale")
			eq(close.Size.Y.Offset * scale.Scale >= 47, true, "button about 48 px on screen")
			eq(loot["Take oneButton"] ~= nil, true, "Take one toggle exists")
			eq(loot.Container:FindFirstChild("TakeOne"), nil, "no per-entry [1] button on touch")
			eq(has(loot.Hint.Text, "Shift"), false, "touch hint has no Shift")
			local function entry(): any
				return loot.Container:FindFirstChild("Entry")
			end
			entry().MouseButton1Click.fire()
			eq(w.fired[#w.fired].op, "lootTake", "tap takes")
			eq(w.fired[#w.fired].n, nil, "tap takes the whole entry")
			loot["Take oneButton"].MouseButton1Click.fire()
			entry().MouseButton1Click.fire()
			eq(w.fired[#w.fired].n, 1, "toggle on: tap takes one")
			bag(2, 3)
			entry().MouseButton1Click.fire()
			eq(w.fired[#w.fired].n, nil, "new bag resets the toggle")
			loot["Take oneButton"].MouseButton1Click.fire()
			w.rev += 1
			w.grid.onServerMessage({ t = "lootClosed", bagId = 2, rev = w.rev })
			bag(3, 3)
			entry().MouseButton1Click.fire()
			eq(w.fired[#w.fired].n, nil, "lootClosed resets the toggle")
			-- desktop again: rebuild, old frame gone, footer 26, [1] button back, no toggle
			w.input.PreferredInput = nil
			w.gui:GetPropertyChangedSignal("AbsoluteSize").fire()
			eq(#childrenNamed(w.gui, "LootPanel"), 1, "old loot frame destroyed")
			local desk = w.gui.LootPanel
			eq(desk["Close [Esc]Button"].Size.Y.Offset, 26, "desktop footer height")
			eq(desk["Take oneButton"], nil, "no toggle on desktop")
			eq(desk.Container:FindFirstChild("TakeOne") ~= nil, true, "[1] button back on desktop")
			-- and back to touch
			w.input.PreferredInput = "PreferredInput.Touch"
			w.gui:GetPropertyChangedSignal("AbsoluteSize").fire()
			eq(w.gui.LootPanel["Take oneButton"] ~= nil, true, "touch again rebuilds the toggle")
		end,
	},
	{
		name = "rarity panels grid: a snapshot queued for the remote is applied at connect, not lost to a nil handler",
		run = function(s)
			local snapshot = {
				t = "snapshot",
				rev = 1,
				w = 6,
				h = 4,
				stacks = {
					{
						instanceId = "s1",
						itemId = LEGACY,
						quantity = 1,
						secured = false,
						x = 0,
						y = 0,
						rotated = false,
						w = 1,
						h = 1,
					},
				},
			}
			local w = newWorld(s, false, { snapshot })
			local grid = w.run(GRID).init({ gui = w.gui, kit = w.kit }) -- errors with a nil onServerMessage
			eq(grid.hasSnapshot(), true, "the queued snapshot was applied during init")
			-- The same control without a queue: no snapshot until the server sends one.
			local empty = newWorld(s, false)
			eq(
				empty.run(GRID).init({ gui = empty.gui, kit = empty.kit }).hasSnapshot(),
				false,
				"nothing queued"
			)
		end,
	},
	{
		name = "rarity panels loot: a failing or missing resolver falls back and the controls still refresh",
		run = function(s)
			for _, resolver in
				ipairs({
					function()
						error("broken")
					end,
					function()
						return nil
					end,
					false,
				} :: { any })
			do
				local w = newWorld(s)
				local panel = w.run(LOOT).init({
					gui = w.gui,
					kit = w.kit,
					resolveCondition = resolver or nil,
				})
				panel.onOwnModel({
					stacks = {
						{ itemId = DAGGER, quantity = 1, x = 0, y = 0, w = 1, h = 1 },
						{ itemId = LEGACY, quantity = 1, x = 1, y = 0, w = 1, h = 1 },
					},
					cols = 6,
					rows = 4,
					hasSnapshot = true,
				})
				panel.onLoot({ t = "loot", bagId = 1, rev = 1, items = {} })
				local looks = {}
				for _, child in ipairs(w.gui.LootPanel.OwnGrid:GetChildren()) do
					if child.Name == "Stack" then
						table.insert(looks, w.look(child))
					end
				end
				eq(table.concat(looks, ", "), "?, Uncommon", "fallback")
				eq(w.gui.LootPanel.Status.Text, "Empty", "refreshControls ran")
				panel.refreshOwnRarity()
				panel.destroy()
				panel.refreshOwnRarity()
			end
		end,
	},
	{
		name = "rarity panels chest: the stash shows ?, the inventory list the records that hold for every unit",
		run = function(s)
			local w = newChest(s, true)
			w.records = { [DAGGER] = { rec("Rare") }, [SWORD] = { rec("Epic"), rec("Common") } }
			local stash, bag =
				{ units(DAGGER, 1), units(LEGACY, 1) },
				{ units(DAGGER, 1), units(SWORD, 2), units("Wood", 5) }
			w.message("open", stash, bag)
			eq(w.held(DAGGER), "?", "modules not loaded")
			w.arrive()
			eq(w.held(DAGGER), "Rare", "loaded")
			eq(w.held(SWORD), "?", "two rarities")
			eq(w.held("Wood"), "Common", "not rolled")
			w.message("state", stash, bag)
			eq(w.held(DAGGER), "Rare", "rendered again with the records")
			eq(w.stash(DAGGER), "?", "a held record says nothing about the chest")
			eq(w.stash(LEGACY), "Uncommon", "legacy in the chest")
			w.fail = true
			w.message("state", stash, bag)
			eq(w.held(DAGGER), "?", "an error falls back")
			for _ = 1, 3 do
				w.message("open", stash, bag)
			end
			eq(#w.listeners, 1, "one listener however often it opens")
			eq(table.concat(w.warnings, "; "), "", "no warning")
		end,
	},
	{
		name = "rarity panels chest: deposit and take show ? until the records arrive; no button is rebuilt",
		run = function(s)
			local w = newChest(s)
			w.records = { [DAGGER] = { rec("Rare"), rec("Common") } }
			w.message("open", {}, { units(DAGGER, 2) })
			eq(w.held(DAGGER), "?", "two rarities")
			w.message("result", { units(DAGGER, 1) }, { units(DAGGER, 1) })
			eq(w.held(DAGGER), "?", "deposited one, the records still name two")
			local row = w.row(DAGGER)
			local button = row.Store
			w.update({ [DAGGER] = { rec("Rare") } })
			eq(w.held(DAGGER), "Rare", "records arrived")
			eq(w.stash(DAGGER), "?", "the chest stays unknown")
			check(w.row(DAGGER) == row and row.Store == button, "restyled, not rendered again")
			button.Activated.fire()
			eq(#w.sent, 1, "the button still works")
			eq(w.sent[1].kind .. " " .. w.sent[1].itemId, "deposit " .. DAGGER, "same intent")
			w.message("result", {}, { units(DAGGER, 1), units(SWORD, 1) })
			eq(w.held(SWORD), "?", "taken, no record yet")
			w.update({ [DAGGER] = { rec("Rare") }, [SWORD] = { rec("Epic") } })
			eq(w.held(SWORD), "Epic", "then its rarity")
		end,
	},
	{
		name = "rarity panels chest: destroyed rows are forgotten and a closed panel does no work",
		run = function(s)
			local w = newChest(s)
			w.message("open", {}, { units(DAGGER, 1) })
			local old = w.row(DAGGER).Slot
			w.message("state", {}, { units(DAGGER, 1) })
			w.update({ [DAGGER] = { rec("Rare") } })
			eq(w.look(old), "?", "the old slot is not touched")
			eq(w.held(DAGGER), "Rare", "the new one is")
			w.panel.Visible = false
			w.update({ [DAGGER] = { rec("Epic") } })
			eq(w.held(DAGGER), "Rare", "closed: no work")
			w.message("open", {}, { units(DAGGER, 1) })
			eq(w.held(DAGGER), "Epic", "the next open is up to date")
		end,
	},
	{
		name = "rarity panels equipment: the worn shield shows the record of its instance id, rings and wear bar",
		run = function(s)
			local w = newWorld(s)
			w.stacks = { e1 = rec("Rare", 85, 170), g1 = rec("Epic", 220, 220) }
			local panel = w.run(EQUIPMENT).init({ gui = w.gui, kit = w.kit })
			local cap = { slot = "head", instanceId = "e2", itemId = "LeatherCap" }
			local shield = { slot = "offhand", instanceId = "e1", itemId = "WoodenShield" }
			panel.onOwnModel({ stacks = {}, equipment = { shield, cap } })
			local function cell(slot: string): any
				return w.gui.EquipmentPanel.Doll["Slot_" .. slot]
			end
			eq(w.look(cell("offhand")), "Rare", "its own record, not the best one")
			eq(cell("offhand").WearBar.Fill.Size.X.Scale, 0.5, "half worn")
			eq(w.look(cell("head")), "Common", "other armor: the definition")
			check(cell("head"):FindFirstChild("WearBar") == nil, "and no bar")
			w.stacks = { e1 = rec("Rare", 0, 170) }
			w.update({})
			eq(cell("offhand").WearBar.Fill.Size.X.Scale, 0, "broken: an empty bar")
			w.stacks = {}
			w.update({})
			eq(w.look(cell("offhand")), "?", "no record: no guess")
			check(cell("offhand"):FindFirstChild("WearBar") == nil, "and no bar")
			w.stacks = nil
			w.update({})
			eq(w.look(cell("offhand")), "?", "a server without stacks")
			panel.destroy()
			eq(#w.listeners, 0, "disconnected")
			eq(table.concat(w.warnings, "; "), "", "no warning")
		end,
	},
	{
		name = "rarity panels equipment: a worn item shows the inventory icon and a name label, no button text, nothing stacks on rerender",
		run = function(s)
			local w = newWorld(s)
			w.stacks = { e1 = rec("Rare", 85, 170) }
			local panel = w.run(EQUIPMENT).init({ gui = w.gui, kit = w.kit })
			local shield = { slot = "offhand", instanceId = "e1", itemId = "WoodenShield" }
			local cap = { slot = "head", instanceId = "e2", itemId = "LeatherCap" }
			local function cell(slot: string): any
				return w.gui.EquipmentPanel.Doll["Slot_" .. slot]
			end
			local function named(parent: any, name: string): number
				local n = 0
				for _, child in ipairs(parent:GetChildren()) do
					if child.Name == name then
						n += 1
					end
				end
				return n
			end
			panel.onOwnModel({ stacks = {}, equipment = { shield, cap } })
			local c = cell("offhand")
			eq(c.Text, "", "no text on an item cell")
			local icon = c:FindFirstChild("Icon")
			check(icon ~= nil and icon:IsA("Frame"), "icon frame")
			eq(icon.Size.X.Offset, icon.Size.Y.Offset, "square")
			check(icon.Size.X.Offset >= 16, "readable")
			check(#icon:GetChildren() > 0, "drawIcon filled it")
			check(icon.Active == false, "the icon does not take clicks")
			local label = c:FindFirstChild("ItemName")
			check(label ~= nil and label.Text ~= "" and label.Active == false, "name label, not clickable")
			check(label.ZIndex > icon.ZIndex, "label above the icon")
			check(c:FindFirstChild("WearBar") ~= nil, "wear bar kept")
			-- Rerender with the same item: still exactly one icon and one label.
			w.update({})
			c = cell("offhand")
			eq(named(c, "Icon"), 1, "one icon after a rerender")
			eq(named(c, "ItemName"), 1, "one label after a rerender")
			-- A different item in the slot: the new item's icon, the old state gone.
			panel.onOwnModel({
				stacks = {},
				equipment = { { slot = "offhand", instanceId = "e3", itemId = "LeatherCap" } },
			})
			c = cell("offhand")
			eq(named(c, "Icon"), 1, "one icon after a change")
			eq(c:FindFirstChild("ItemName").Text ~= label.Text, true, "the new name")
			-- Emptied: label text again, no icon, no item name.
			panel.onOwnModel({ stacks = {}, equipment = {} })
			c = cell("offhand")
			check(c.Text ~= "", "empty cell shows its slot label")
			check(
				c:FindFirstChild("Icon") == nil and c:FindFirstChild("ItemName") == nil,
				"no icon on an empty cell"
			)
			panel.destroy()
		end,
	},
	{
		name = "rarity panels chest: without stack ids a worn and a carried shield show ? (the list counts the worn one)",
		run = function(s)
			local w = newChest(s)
			w.records = { WoodenShield = { rec("Rare"), rec("Rare") } }
			w.message("open", {}, { units("WoodenShield", 1) })
			eq(w.held("WoodenShield"), "?", "two records, one carried unit")
			w.update({ WoodenShield = { rec("Rare") } })
			eq(w.held("WoodenShield"), "Rare", "only the carried one")
		end,
	},
	{
		name = "rarity panels chest: with stack ids a row shows the rarity its carried stacks share",
		run = function(s)
			local w = newChest(s)
			w.records = { WoodenShield = { rec("Epic"), rec("Rare") }, [SWORD] = { rec("Rare") } }
			w.stacks =
				{ worn = rec("Epic"), g1 = rec("Rare"), a = rec("Rare"), b = rec("Rare"), c = rec("Common") }
			local function bag(...: any): { any }
				local shield: { any } = { "WoodenShield", 1 :: any, { "g1" } :: any }
				local swords: { any } = { SWORD, select("#", ...) :: any, { ... } :: any }
				return { shield, swords }
			end
			w.message("open", { units("WoodenShield", 1) }, bag("a", "b"))
			eq(w.held("WoodenShield"), "Rare", "the carried one, not the better worn one")
			eq(w.held(SWORD), "Rare", "both agree")
			eq(w.stash("WoodenShield"), "?", "the chest side stays unknown")
			w.message("state", {}, bag("a", "c"))
			eq(w.held(SWORD), "?", "they disagree")
			w.message("state", {}, bag("a", "new"))
			eq(w.held(SWORD), "?", "one without its record")
			local row = w.row(SWORD)
			w.stacks.new = rec("Rare")
			w.update({})
			eq(w.held(SWORD), "Rare", "the record arrived")
			check(w.row(SWORD) == row, "restyled, not rendered again")
			w.message("state", {}, { { SWORD, 2, { "a" } } :: { any } })
			eq(w.held(SWORD), "?", "a cell without an id is unknown")
			w.stacks = nil
			w.update({ [SWORD] = { rec("Common"), rec("Common") } })
			eq(w.held(SWORD), "Common", "a server without stacks: the rule per item")
			eq(table.concat(w.warnings, "; "), "", "no warning")
		end,
	},
	{
		name = "rarity panels wiring: one helper for the new sites, one listener per owner, no bars",
		run = function(s)
			local sheet, loot, chest = s.read(SHEET), s.read(LOOT), s.read(SETTLEMENT)
			for path, text in pairs({ [SHEET] = sheet, [LOOT] = loot, [SETTLEMENT] = chest }) do
				check(has(string.lower(text), "kit.shownrarity("), path .. " uses the helper")
				check(not has(text, "wearBar("), path .. " draws no wear bar")
			end
			for _, bare in ipairs({ "setItem(itemId)", "setItem(recipeId)" }) do
				check(not has(sheet, bare), "sheet: " .. bare .. " would show the definition")
			end
			check(not has(chest, "setItem(entry.itemId)"), "chest: the same")
			eq(count(sheet, ".onChanged("), 1, "sheet: one subscription")
			eq(count(chest, ".onChanged("), 1, "chest: one subscription")
			check(not has(loot, "onChanged(") and not has(loot, "WeaponConditionClient"), "loot: none")
			check(has(loot, "pcall(resolveCondition, "), "the resolver is guarded")
			local from = string.find(chest, "local function refreshHeld()", 1, true) :: number
			local to = string.find(chest, "\nend\n", from, true) :: number
			check(not has(string.sub(chest, from, to), "\trender()"), "chest: restyle, no render")
			local grid = s.read(GRID)
			check(
				has(grid, "resolveCondition = controller.resolveCondition,"),
				"the grid passes its resolver"
			)
			check(has(grid, "lootPanel.refreshOwnRarity()"), "and forwards changes")
		end,
	},
	{
		name = "settlement window: tabs toggle sibling Visible only; lists hold rows only; old rows are removed",
		run = function(s)
			local w = newChest(s)
			w.player.LocaleId = "de-de"
			w.message("open", { units("Wood", 3) }, { units("Wood", 2), units("Stone", 1) })
			local content = w.panel.Content
			for _, name in ipairs({ "Stash", "Depositable", "StashGrid" }) do
				local frame = content:FindFirstChild(name)
				check(frame ~= nil, name .. " is a direct child of Content")
				for _, child in ipairs(frame:GetChildren()) do
					check(child.ClassName ~= "ImageLabel", name .. ": no frame image inside a list")
				end
			end
			eq(#content.Depositable:GetChildren(), 3, "two rows plus the layout")
			eq(content.Depositable.Wood.Store.Text, "Einlagern", "German first")
			check(content.Depositable.Wood.StoreFrame ~= nil, "the frame image sits next to the button")
			check(content.Depositable.Wood.StoreFrame.ClassName == "ImageLabel", "as an ImageLabel behind it")
			check(content.Depositable.Wood.Store.ClassName == "TextButton", "the button stays a TextButton")
			for _ = 1, 3 do
				w.message("state", { units("Wood", 3) }, { units("Wood", 2), units("Stone", 1) })
			end
			eq(#content.Depositable:GetChildren(), 3, "re-rendered rows replace the old ones")
			w.message("state", {}, {})
			eq(#content.Depositable:GetChildren(), 2, "empty list: the layout and the hint")
			check(content.Depositable.Empty ~= nil, "empty text")
			w.message("state", {}, { units("Wood", 1) })
			check(content.Depositable.Empty == nil and content.Depositable.Wood ~= nil, "hint gone, row back")
			eq(content.Stash.Visible, true, "chest tab")
			eq(content.Level.Visible, false, "bench hidden")
			eq(content.HideoutBuy.Visible, false, "hideout hidden")
			content.Tabbench.Activated.fire()
			eq(content.Stash.Visible, false, "bench tab hides the lists")
			eq(content.Depositable.Visible, false, "also the bag")
			eq(content.Level.Visible, true, "bench shown")
			eq(content.Upgrade.Visible, true, "upgrade button shown")
			check(
				content.Message.Visible ~= false and content.TestNotice.Visible ~= false,
				"message on every tab"
			)
			content.Tabhideout.Activated.fire()
			eq(content.Level.Visible, false, "bench hidden again")
			eq(content.HideoutBuy.Visible, true, "hideout shown")
			check(
				content.Message.Visible ~= false and content.TestNotice.Visible ~= false,
				"message on every tab"
			)
			content.Tabstash.Activated.fire()
			eq(content.Stash.Visible, true, "back to the chest")
			-- The grid mode keeps the same rule.
			w.updateRemote.OnClientEvent.fire({
				kind = "state",
				state = {
					revision = 2,
					workbenchLevel = 1,
					maxLevel = 3,
					stash = {},
					stacks = 0,
					capacity = 150,
					depositable = {},
					depositEnabled = true,
					stashGrid = { width = 10, height = 15, cells = {}, unplaced = {} },
				},
			})
			eq(content.Stash.Visible, false, "grid mode: list hidden")
			eq(content.StashGrid.Visible, true, "grid mode: grid shown")
			check(content.StashGrid:FindFirstChild("LineV0") ~= nil, "grid lines")
		end,
	},
	{
		name = "settlement window: cost chips show have/need with check or cross only where the server supplies have",
		run = function(s)
			local w = newChest(s)
			w.player.LocaleId = "de-de"
			local state: any = {
				revision = 1,
				workbenchLevel = 1,
				maxLevel = 3,
				cost = {
					{ itemId = "Wood", count = 10, have = 10 },
					{ itemId = "Stone", count = 5, have = 2 },
				},
				stash = {},
				stacks = 0,
				capacity = 10,
				depositable = {},
				depositEnabled = true,
				hideout = {
					stage = "none",
					revision = 0,
					canPurchase = true,
					cost = {
						{ itemId = "Wood", count = 6, have = 6 },
						{ itemId = "Stone", count = 3, have = 0 },
					},
				},
			}
			w.updateRemote.OnClientEvent.fire({ kind = "open", state = state })
			local content = w.panel.Content
			local bench, hideout = content.BenchCards, content.HideoutCards
			eq(bench.Cost1Count.Text, "✓ 10 / 10", "enough")
			eq(bench.Cost2Count.Text, "× 2 / 5", "short")
			eq(bench.Cost1Name.Text, "Holz", "German item name")
			eq(content.Cost.Text, "Ausbau auf Stufe 2", "next level title")
			eq(bench.Level2Status.Text, "Als Nächstes", "next level card")
			eq(bench.Level1Status.Text, "✓ freigeschaltet", "unlocked card")
			eq(bench.Level3Status.Text, "Gesperrt", "locked card")
			check(
				bench.Level2Recipe1 ~= nil and bench.Level2Recipe1.Text == "Eisenhelm",
				"level 2 unlocks from the recipes"
			)
			check(bench.Level3Recipe2 ~= nil, "level 3 lists its recipes")
			eq(hideout.Stage1Chip1Count.Text, "✓ 6 / 6", "next stage: have and need")
			eq(hideout.Stage1Chip2Count.Text, "× 0 / 3", "next stage: short")
			eq(hideout.Stage2Chip1Count.Text, "x4", "later stage: cost without a count")
			check(not string.find(hideout.Stage3Chip1Count.Text, "/", 1, true), "later stage: no have")
			eq(content.HideoutCost.Text, "Es fehlt: Stein 3", "the missing line")
			content.Tabhideout.Activated.fire()
			eq(content.HideoutCost.Visible, true, "missing line visible on the hideout tab")
			check(content.HideoutCost.ZIndex > content.HideoutCards.ZIndex, "missing line above the cards")
			check(
				content.HideoutCost.Position.Y.Offset + content.HideoutCost.Size.Y.Offset
					<= content.HideoutHint.Position.Y.Offset,
				"missing line ends above the hint"
			)
			eq(content.HideoutBuy.Text, "Lagerfeuer bauen", "button text")
			eq(content.HideoutBuy:GetAttribute("Next"), "campfire", "next stage")
			content.HideoutBuy.Activated.fire()
			eq(#w.sent, 1, "one request")
			eq(w.sent[1].kind .. " " .. w.sent[1].toStage, "purchase campfire", "intent")
			-- A rebuild replaces the cards instead of adding to them.
			local before = #bench:GetChildren()
			w.updateRemote.OnClientEvent.fire({ kind = "state", state = state })
			eq(#bench:GetChildren(), before, "same number of card instances after a redraw")
		end,
	},
	{
		name = "quest window: read-only cards in German, progress, rewards, L toggles, a redraw leaves no old cards",
		run = function(s)
			local w = newWorld(s)
			w.player.LocaleId = "de-de"
			w.questLog = {
				v = 1,
				active = { gathering_supplies = { p = { 6, 5 } } },
				ready = {},
				done = { goblin_trouble = true },
			}
			w.player:SetAttribute("QuestLog", "{}")
			w.run(QUESTS)
			local defs = w.run("src/shared/Eldoria/QuestDefs.luau").Defs
			local panel = w.playerGui.EldoriaQuests.QuestPanel
			eq(panel.Visible, false, "closed at the start")
			local function cards(): number
				local n = 0
				for _, child in ipairs(w.playerGui.EldoriaQuests.QuestPanel.QuestList:GetChildren()) do
					if child.ClassName == "Frame" then
						n += 1
					end
				end
				return n
			end
			w.controls.press("quests")
			eq(panel.Visible, true, "L opens")
			eq(cards(), #defs, "one card per quest")
			local list = panel.QuestList
			eq(list.Card_goblin_trouble.QuestName.Text, "✓ Goblin-Ärger", "done quest, German")
			eq(list.Card_gathering_supplies.Objective1.Text, "Holz sammeln", "objective verb and item name")
			eq(list.Card_gathering_supplies.Count1.Text, "6/10", "progress")
			eq(list.Card_gathering_supplies.Count2.Text, "5/5", "second objective")
			check(list.Card_gathering_supplies.Track1.Fill ~= nil, "progress bar")
			eq(list.Card_gathering_supplies.Track1.BackgroundColor3, "222,200,150", "light track colour")
			local trackStroke = list.Card_gathering_supplies.Track1:FindFirstChildOfClass("UIStroke")
			check(trackStroke ~= nil, "track outline")
			eq(trackStroke.Color, "70,50,30", "dark brown outline")
			eq(trackStroke.Thickness, 1, "one pixel outline")
			check(
				list.Card_goblin_trouble.RewardSlot1 ~= nil and list.Card_goblin_trouble.RewardSlot2 ~= nil,
				"reward icons"
			)
			eq(list.Card_goblin_trouble.RewardAmount2.Text, "x5", "reward amount")
			eq(panel.Title.Text, "Aufgaben (1/6)", "title with the count")
			w.player:SetAttribute("QuestLog", "{ }")
			w.player:GetAttributeChangedSignal("QuestLog").fire()
			eq(cards(), #defs, "a redraw removes every old card")
			panel.Close.Activated.fire()
			eq(panel.Visible, false, "the close button closes")
			w.controls.press("quests")
			w.controls.press("quests")
			eq(panel.Visible, false, "L toggles")
			w.player.LocaleId = "en-us"
			w.controls.press("quests")
			eq(list.Card_goblin_trouble.QuestName.Text, "✓ Goblin Trouble", "English fallback language")
			eq(#w.sent, 0, "read-only: nothing is sent")
		end,
	},
	{
		name = "quest window: closes while the chest panel is open and L is blocked until it closes",
		run = function(s)
			local w = newWorld(s)
			w.run(QUESTS)
			local panel = w.playerGui.EldoriaQuests.QuestPanel
			w.controls.press("quests")
			eq(panel.Visible, true, "L opens")
			w.player:SetAttribute("EldoriaChestPanelOpen", true)
			w.player:GetAttributeChangedSignal("EldoriaChestPanelOpen").fire()
			eq(panel.Visible, false, "an open window closes when the chest opens")
			w.controls.press("quests")
			eq(panel.Visible, false, "L is blocked while the chest is open")
			w.player:SetAttribute("EldoriaChestPanelOpen", false)
			w.player:GetAttributeChangedSignal("EldoriaChestPanelOpen").fire()
			w.controls.press("quests")
			eq(panel.Visible, true, "L works after the chest closed")
		end,
	},
}

return cases
