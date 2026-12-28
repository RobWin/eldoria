--!strict
-- Tests for the display of the weapon condition: WeaponConditionView (pure), the change signal of
-- WeaponConditionState and WeaponConditionClient, UiKit (loaded with a small fake Instance), the whole grid module over
-- that UiKit, the decoration block of the grid and the render block of the hotbar run with fakes, and source pins.
-- Lune only: nothing is rendered.
-- subject = { view, state, protocol, theme, layout, instances, weaponDefs, shieldDefs, inventoryProtocol, read, load }.
type Case = { name: string, run: (any) -> () }

local GRID = "src/client/EldoriaInventoryGrid.luau"
local HOTBAR = "src/client/EldoriaHotbar.client.luau"
local KIT = "src/client/UiKit.luau"
local CLIENT = "src/client/WeaponConditionClient.luau"
local VIEW = "src/shared/Eldoria/WeaponConditionView.luau"
local DAGGER = "DaggerBanditBoot"
local SWORD = "SwordHumanArming"
local LEGACY = "IronSword" -- not rolled; Uncommon in the fake ItemData below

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

local function slice(text: string, first: string, last: string): string
	local from = string.find(text, first, 1, true)
	check(from, "missing " .. first)
	local to = string.find(text, last, (from :: number) + #first, true)
	check(to, "missing " .. last .. " after " .. first)
	return string.sub(text, from :: number, (to :: number) - 1)
end

local function rec(rarity: string, durability: number, maxDurability: number, broken: boolean?): any
	return {
		rarity = rarity,
		durability = durability,
		maxDurability = maxDurability,
		broken = broken == true,
		damage = 10,
	}
end

-- "Rare 0.5 used mixed"; "-" for what is missing.
local function show(r: any): string
	local wear = if r.wear then r.wear.fraction .. " " .. r.wear.tier else "-"
	return (r.rarity or "-") .. " " .. wear .. (if r.mixed then " mixed" else "")
end

local function message(rev: number, items: any): any
	return { t = "weaponCondition", rev = rev, items = items }
end

-- A signal that never fires.
local function newSignal(): any
	return {
		Connect = function(): any
			return { Disconnect = function() end }
		end,
	}
end

-- Fake Instance: signals of a button, FindFirstChild, GetChildren, IsA, Destroy, Parent and child access by name.
local function newInstanceApi(): any
	local api = {}
	local signals = {
		Activated = true,
		InputBegan = true,
		InputChanged = true,
		MouseLeave = true,
		MouseButton1Click = true,
		SelectionGained = true,
		SelectionLost = true,
	}
	function api.new(className: string): any
		local children: { any } = {}
		local props: any = { ClassName = className, Name = className }
		local inst: any = {}
		local methods: any = {}
		function methods.FindFirstChild(_: any, name: string): any
			for _, child in ipairs(children) do
				if child.Name == name then
					return child
				end
			end
			return nil
		end
		function methods.GetChildren(): { any }
			return table.clone(children)
		end
		function methods.IsA(_: any, class: string): boolean
			return class == className
				or (
					class == "GuiObject"
					and (className == "Frame" or className == "TextLabel" or className == "ImageLabel")
				)
		end
		function methods.GetPropertyChangedSignal(): any
			return newSignal()
		end
		function methods.Destroy()
			inst.Parent = nil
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
				elseif signals[key] then
					return newSignal()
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
				props[key] = value
			end,
		})
	end
	return api
end

-- The real UiKit over fakes, the fake Instance and the environment. rgb tables stay readable: Color3.fromRGB returns
-- "r,g,b".
local function loadKit(s: any): (any, any, any)
	local instances = newInstanceApi()
	local modules: any = {
		UiTheme = s.theme,
		UiLayout = s.layout,
		ShieldDefs = s.shieldDefs,
		ItemIconImages = {
			imageFor = function(id: any): any
				return if id == "MappedItem" then "rbxassetid://1" else nil
			end,
		},
		ItemIcons = {
			get = function(): any
				return { archetype = "generic", tint = { 1, 1, 1 }, accent = { 2, 2, 2 } }
			end,
		},
		ItemData = {
			Get = function(id: string): any
				if id == DAGGER then
					return { Name = "Boot Dagger", Type = "Tool", rarity = "Common", Damage = 13 }
				end
				return if id == LEGACY then { Name = id, Type = "Tool", rarity = "Uncommon" } else nil
			end,
		},
		HealingUse = {
			describe = function(): any
				return nil
			end,
		},
	}
	local folder = {
		WaitForChild = function(_: any, name: string): any
			return modules[name]
		end,
	}
	local function udim2(sx: number, ox: number, sy: number, oy: number): any
		return { X = { Scale = sx, Offset = ox }, Y = { Scale = sy, Offset = oy } }
	end
	local environment = {
		game = {
			GetService = function(): any
				return {
					WaitForChild = function(): any
						return folder
					end,
				}
			end,
		},
		require = function(module: any): any
			return module
		end,
		Instance = instances,
		Color3 = {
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
	return s.load(s.read(KIT), environment), instances, environment
end

local function rgb(t: any): string
	return t[1] .. "," .. t[2] .. "," .. t[3]
end

-- What a cell shows: "?" or the rarity name of its border.
local function cellLook(s: any, frame: any): string
	local border = frame.RarityBorder.Stroke.Color
	local cue = frame:FindFirstChild("MixedCue")
	if cue and cue.Visible then
		return if border == rgb(s.theme.palette.border) then "?" else "? with a rarity colour"
	end
	for name, value in pairs(s.theme.rarityColors) do
		if rgb(value) == border then
			return name
		end
	end
	return "unknown"
end

-- The whole grid module over the real UiKit. pause = where the condition load waits: "wait" (WaitForChild), "require"
-- or nil (nowhere); p.arrive() lets it go on. missing = the client module never appears.
local function newPanel(s: any, pause: string?, missing: boolean?): any
	local p: any = { records = {}, listeners = {}, conditionWarnings = 0, rev = 0 }
	local kit, instances, environment = loadKit(s)
	local modules: any = {
		InventoryProtocol = s.inventoryProtocol,
		UiLayout = s.layout,
		UiTheme = s.theme,
		Loc = { format = function() end }, -- the gamepad hint line only
		ShieldDefs = s.shieldDefs,
		WeaponConditionView = s.view,
	}
	local client = {
		get = function(itemId: string): any
			return p.records[itemId] or {}
		end,
		getStack = function(): (any, boolean)
			return nil, false -- a server without stacks: the rule per itemId
		end,
		onChanged = function(fn: any): any
			table.insert(p.listeners, fn)
			return function()
				table.remove(p.listeners, table.find(p.listeners, fn) :: number)
			end
		end,
	}
	local folder = {
		WaitForChild = function(_: any, name: string): any
			return modules[name]
		end,
	}
	local service = {
		WaitForChild = function(): any
			return folder
		end,
		FindFirstChild = function(): any
			return nil
		end,
		AddTag = function() end,
		DescendantAdded = newSignal(),
		InputBegan = newSignal(),
	}
	local thread: thread? = nil
	local env = table.clone(environment)
	env.game = {
		GetService = function(): any
			return service
		end,
	}
	env.script = {
		Parent = {
			FindFirstChild = function(): any
				return nil
			end,
			-- Only the condition client is awaited (and may pause); the optional sibling panels are absent here.
			WaitForChild = function(_: any, name: string): any
				if name ~= "WeaponConditionClient" then
					return nil
				end
				if pause == "wait" then
					coroutine.yield()
				end
				return if missing then nil else client
			end,
		},
	}
	env.require = function(module: any): any
		if module == client and pause == "require" then
			coroutine.yield()
		end
		return module
	end
	env.task = {
		spawn = function(fn: any)
			thread = coroutine.create(fn)
			assert(coroutine.resume(thread :: thread))
		end,
	}
	env.warn = function(text: string)
		if has(text, "[InventoryGrid] weapon condition") then
			p.conditionWarnings += 1
		end
	end
	local gui = instances.new("ScreenGui")
	gui.AbsoluteSize = { X = 1280, Y = 720 }
	p.controller = s.load(s.read(GRID), env).init({ gui = gui, kit = kit })
	function p.arrive()
		assert(coroutine.resume(thread :: thread))
		eq(coroutine.status(thread :: thread), "dead", "the load has ended")
	end
	-- One 1x1 stack per item id, sent as a server snapshot.
	function p.snapshot(itemIds: { string })
		p.rev += 1
		local stacks = {}
		for i, itemId in ipairs(itemIds) do
			table.insert(stacks, {
				instanceId = "s" .. i,
				itemId = itemId,
				quantity = 1,
				secured = false,
				x = i - 1,
				y = 0,
				rotated = false,
				w = 1,
				h = 1,
			})
		end
		p.controller.onServerMessage({ t = "snapshot", rev = p.rev, w = 6, h = 4, stacks = stacks })
	end
	function p.looks(): string
		local out = {}
		for _, frame in ipairs(gui.InventoryGridPanel.Content.Grid.Stacks:GetChildren()) do
			table.insert(out, cellLook(s, frame))
		end
		return table.concat(out, ", ")
	end
	return p
end

-- The decoration block of the grid with a recording kit. g.records[itemId] is what the client knows; g.stacks[stackId]
-- likewise, nil = a server without stacks.
local function newGrid(s: any): any
	local g: any = { records = {}, log = {}, bars = {}, warnings = 0, fail = false, info = nil }
	g.model = { hasSnapshot = true, selectedId = nil, stacks = {} }
	local source = s.read(GRID)
	local block = "local rootFrame, stackLayer = {}, {}\n"
		.. slice(source, "-- Rarity look per stack", "local function redrawStacks()")
		.. [[
return {
	frames = function(value) stackFrames = value end,
	decorate = decorateConditions,
	refresh = refreshConditions,
	hover = setHoveredStack,
	noLayer = function() stackLayer = nil end,
}]]
	g.api = s.load(block, {
		model = g.model,
		isRolled = s.shieldDefs.isConditioned,
		ConditionView = s.view,
		ConditionClient = {
			get = function(itemId: string): any
				if g.fail then
					error("no data")
				end
				return g.records[itemId] or {}
			end,
			getStack = function(stackId: string): (any, boolean)
				if g.stacks == nil then
					return nil, false
				end
				return g.stacks[stackId], true
			end,
		},
		kit = {
			styleCell = function(frame: any, rarity: string, state: string)
				g.log[frame] = rarity .. " " .. state
			end,
			styleMixedCell = function(frame: any, state: string)
				g.log[frame] = "mixed " .. state
			end,
			wearBar = function(frame: any, fraction: number?, tier: string?)
				g.bars[frame] = if fraction then fraction .. " " .. tostring(tier) else nil
			end,
		},
		setInfo = function(text: string)
			g.info = text
		end,
		infoForSelection = function(): string
			return "info"
		end,
		warn = function()
			g.warnings += 1
		end,
	})
	-- Fresh frames like redrawStacks makes them; the frame of a stack is its id.
	function g.draw(stacks: { { any } })
		g.model.stacks = {}
		local frames = {}
		for _, e in ipairs(stacks) do
			table.insert(g.model.stacks, { instanceId = e[1], itemId = e[2], quantity = e[3] or 1 })
			frames[e[1]] = {
				frame = e[1],
				itemId = e[2],
				baseRarity = "Common",
				rarity = "Common",
				mixed = false,
			}
		end
		table.clear(g.log)
		table.clear(g.bars)
		g.api.frames(frames)
		g.api.decorate()
	end
	return g
end

-- The render block of the hotbar with fake slots, or with the given real ones. h.records = nil means that nothing is
-- loaded yet.
local function newHotbar(s: any, realSlots: any): any
	local h: any = { records = nil, items = {}, draws = {}, bars = {}, tip = nil }
	local block = [[
local conditionClient, conditionView = nil, nil
]] .. slice(
		s.read(HOTBAR),
		"-- Rarity and wear of the worn piece in a slot",
		"local function moveTooltip()"
	) .. [[
return {
	render = render,
	load = function(client, view) conditionClient, conditionView = client, view end,
}]]
	local slots = {}
	for i = 1, 2 do
		h.draws[i] = {}
		slots[i] = {
			frame = i,
			setItem = function(itemId: string?, rarity: string?)
				table.insert(h.draws[i], tostring(itemId) .. " " .. tostring(rarity))
			end,
			setSelected = function() end,
		}
	end
	h.api = s.load(block, {
		kitReady = true,
		slots = realSlots or slots,
		shownItem = {},
		current = { selected = 1, ids = { "g1", "g2" } },
		kindIcons = {},
		SlotKinds = { HEAL_SLOT = 4 },
		hovered = 1,
		nameLabel = {},
		ShieldDefs = s.shieldDefs,
		ItemData = {
			Get = function(id: string): any
				return { Name = id }
			end,
		},
		itemAt = function(i: number): string?
			return h.items[i]
		end,
		tooltip = {
			setItem = function(itemId: string, lines: { string }?, rarity: any)
				h.tip = itemId .. " / " .. table.concat(lines or {}, "; ") .. " / " .. tostring(rarity)
			end,
			show = function() end,
			hide = function()
				h.tip = nil
			end,
		},
		UiKit = {
			wearBar = function(frame: any, fraction: number?, tier: string?)
				h.bars[frame] = if fraction then fraction .. " " .. tostring(tier) else nil
			end,
		},
	})
	function h.load()
		h.records = {}
		h.api.load({
			getStack = function(id: string): (any, boolean)
				return h.records[id], true
			end,
		}, s.view)
	end
	return h
end

local cases: { Case } = {
	{
		name = "weapon condition view: resolve names only what holds for every stack of the item",
		run = function(s)
			local rare, epic = rec("Rare", 50, 100), rec("Epic", 100, 100)
			local rows: { { any } } = {
				-- records, units, rolled, not rolled
				{ "one unit", { rare }, 1, "Rare 0.5 used" },
				{ "two of one rarity", { rare, rec("Rare", 1, 100) }, 2, "Rare -" },
				{ "two rarities", { epic, rare }, 2, "- - mixed" },
				{ "more units than records", { rare }, 2, "- - mixed" },
				{ "fewer units than records", { rare, rare }, 1, "- - mixed" },
				{ "records but no unit", { rare }, 0, "- - mixed" },
				{ "no records", {}, 1, "- - mixed", "- -" },
				{ "no records, two units", {}, 2, "- - mixed", "- -" },
				{ "nothing at all", {}, 0, "- - mixed", "- -" },
				{ "rarity unknown to UiTheme", { rec("Mythic", 50, 100) }, 1, "- 0.5 used mixed" },
			}
			for _, row in ipairs(rows) do
				eq(show(s.view.resolve(row[2], row[3], true)), row[4], row[1])
				eq(show(s.view.resolve(row[2], row[3], false)), row[5] or row[4], row[1] .. ", not rolled")
			end
		end,
	},
	{
		name = "weapon condition view: isRolled is exactly the WeaponDefs rows, isConditioned adds the shields",
		run = function(s)
			for _, row in ipairs(s.weaponDefs.rows) do
				eq(s.weaponDefs.isRolled(row.id), true, row.id)
				eq(s.shieldDefs.isConditioned(row.id), true, row.id)
			end
			for _, id in ipairs({ LEGACY, "Wood", "LeatherCap", "" }) do
				eq(s.weaponDefs.isRolled(id), false, id)
				eq(s.shieldDefs.isConditioned(id), false, id)
			end
			eq(s.weaponDefs.isRolled("WoodenShield"), false, "a shield is no weapon row")
			eq(s.shieldDefs.isConditioned("WoodenShield"), true, "but has a condition")
			eq(s.weaponDefs.isRolled(nil), false, "an empty slot")
			eq(s.shieldDefs.isConditioned(nil), false, "an empty slot")
		end,
	},
	{
		name = "weapon condition view: wear tiers, inclusive thresholds, broken flag and a zero maximum",
		run = function(s)
			local V = s.view
			eq(V.NEW_FROM, 0.9, "new threshold")
			eq(V.WORN_UNTIL, s.instances.LOW_DURABILITY, "worn = the share at which the server warns")
			local rows: { { any } } = {
				{ 100, 100, false, "Rare 1 new" },
				{ 90, 100, false, "Rare 0.9 new" },
				{ 89, 100, false, "Rare 0.89 used" },
				{ 26, 100, false, "Rare 0.26 used" },
				{ 25, 100, false, "Rare 0.25 worn" },
				{ 1, 100, false, "Rare 0.01 worn" },
				{ 0, 100, true, "Rare 0 broken" },
				{ 60, 100, true, "Rare 0 broken" }, -- the flag decides
				{ 0, 100, false, "Rare 0 worn" },
				{ 0, 0, false, "Rare -" },
				{ 0, 0, true, "Rare 0 broken" },
				{ 5, -1, false, "Rare -" },
			}
			for _, row in ipairs(rows) do
				local r = V.resolve({ rec("Rare", row[1], row[2], row[3]) }, 1, true)
				eq(show(r), row[4], row[1] .. "/" .. row[2])
			end
		end,
	},
	{
		name = "weapon condition view: stackCount sums the quantity of the item over all stacks",
		run = function(s)
			local stacks = {
				{ itemId = DAGGER, quantity = 2 },
				{ itemId = SWORD, quantity = 1 },
				{ itemId = DAGGER, quantity = 3 },
			}
			eq(s.view.stackCount(stacks, DAGGER), 5, "2 + 3")
			eq(s.view.stackCount(stacks, SWORD), 1, "one")
			eq(s.view.stackCount(stacks, "Wood"), 0, "none")
			eq(s.view.stackCount({}, DAGGER), 0, "empty grid")
			local two = { rec("Rare", 1, 2), rec("Rare", 2, 2) }
			local units = s.view.stackCount({ { itemId = DAGGER, quantity = 2 } }, DAGGER)
			eq(show(s.view.resolve(two, units, true)), "Rare -", "one stack of two units")
		end,
	},
	{
		name = "weapon condition view: heldView is the look of one record",
		run = function(s)
			local function held(own: any): string
				local v = s.view.heldView(own)
				return if v then show(v) .. " / " .. table.concat(v.lines, "; ") else "nil"
			end
			eq(held(nil), "nil", "nothing known")
			eq(held(rec("Rare", 20, 100)), "Rare 0.2 worn / Rare, 20/100 (worn)", "worn")
			eq(held(rec("Epic", 0, 80, true)), "Epic 0 broken / Epic, 0/80 (broken)", "broken")
			eq(held(rec("Rare", 0, 0)), "Rare - / Rare", "no maximum")
			eq(held(rec("Mythic", 0, 0)), "- - / ", "nothing to say")
		end,
	},
	{
		name = "weapon condition view: tooltipLines counts rarities and adds the condition of a single unit only",
		run = function(s)
			local function lines(records: any, units: number): string
				return table.concat(s.view.tooltipLines(records, units), "; ")
			end
			eq(lines({}, 1), "", "nothing known")
			eq(lines({ rec("Rare", 20, 100) }, 1), "Rare x1; Condition 20/100 (worn)", "one unit")
			eq(lines({ rec("Rare", 0, 100, true) }, 1), "Rare x1; Condition 0/100 (broken)", "broken")
			eq(lines({ rec("Rare", 0, 0) }, 1), "Rare x1", "no maximum")
			eq(
				lines({ rec("Common", 9, 9), rec("Rare", 1, 9), rec("Common", 1, 9) }, 3),
				"Rare x1, Common x2",
				"best rarity first, no condition"
			)
			eq(lines({ rec("Rare", 1, 9), rec("Common", 1, 9) }, 1), "Rare x1, Common x1", "late data")
			eq(lines({ rec("Rare", 1, 9) }, 2), "Rare x1", "late data, two units")
			eq(lines({ rec("Rare", 1, 9) }, 0), "Rare x1", "no unit")
		end,
	},
	{
		name = "weapon condition state: onChanged fires after each accepted revision, not for stale ones",
		run = function(s)
			local state = s.state.new()
			local seen = {}
			local disconnect = state.onChanged(function()
				table.insert(seen, #state.get(DAGGER))
			end)
			local later = 0
			local stop: any = nil
			state.onChanged(function()
				stop() -- removes a listener that has not run yet in this round
			end)
			stop = state.onChanged(function()
				later += 1
			end)
			state.apply(message(2, { [DAGGER] = { rec("Rare", 1, 2) } }))
			state.apply(message(2, {}))
			state.apply(message(1, {}))
			eq(table.concat(seen, ","), "1", "once, with the new content readable")
			eq(later, 0, "a listener removed during the round is not called")
			state.apply(message(3, {}))
			eq(table.concat(seen, ","), "1,0", "again")
			disconnect()
			disconnect()
			state.apply(message(4, {}))
			eq(#seen, 2, "disconnected; a second disconnect is harmless")
		end,
	},
	{
		name = "weapon condition client: listeners before the remote, accepted updates only, isolated, disconnect",
		run = function(s)
			local spawned, handler, warnings = nil :: any, nil :: any, 0
			local modules: any = { WeaponConditionProtocol = s.protocol, WeaponConditionState = s.state }
			local remote = {
				IsA = function(): boolean
					return true
				end,
				OnClientEvent = {
					Connect = function(_: any, fn: any)
						handler = fn
					end,
				},
			}
			local folder = {
				WaitForChild = function(_: any, name: string): any
					return modules[name]
				end,
			}
			local client = s.load(s.read(CLIENT), {
				game = {
					GetService = function(): any
						return {
							WaitForChild = function(_: any, name: string): any
								return if name == "Eldoria" then folder else remote
							end,
						}
					end,
				},
				require = function(module: any): any
					return module
				end,
				task = {
					spawn = function(fn: any)
						spawned = fn
					end,
				},
				warn = function()
					warnings += 1
				end,
			})
			local calls = 0
			client.onChanged(function()
				error("broken listener")
			end)
			local disconnect = client.onChanged(function()
				calls += #client.get(DAGGER)
			end)
			client.start()
			spawned()
			eq(calls, 0, "no data, no call")
			handler(message(1, { [DAGGER] = { rec("Rare", 1, 2) } }))
			eq(calls, 1, "a listener from before the remote is called although an earlier one throws")
			eq(warnings, 1, "the failure is reported")
			handler(message(1, { [DAGGER] = { rec("Rare", 1, 2) } }))
			handler("junk")
			eq(calls, 1, "stale and invalid messages do not fire")
			disconnect()
			handler(message(2, { [DAGGER] = { rec("Rare", 1, 2) } }))
			eq(calls, 1, "disconnected")
		end,
	},
	{
		name = "weapon condition kit: mixed is its own look and a named rarity removes it",
		run = function(s)
			local kit, instances = loadKit(s)
			local frame = instances.new("Frame")
			frame.Size = { X = { Offset = 56 }, Y = { Offset = 56 } }
			local neutral = rgb(s.theme.palette.border)
			for name, value in pairs(s.theme.rarityColors) do
				check(rgb(value) ~= neutral, "the mixed colour is not the one of " .. name)
			end
			kit.styleCell(frame, "Rare", "normal")
			eq(frame:FindFirstChild("MixedCue"), nil, "no cue without mixed")
			check(frame.Pip1.Visible, "Rare has pips")
			kit.styleMixedCell(frame, "selected")
			check(frame.MixedCue.Visible and not frame.Pip1.Visible, "cue instead of pips")
			eq(frame.RarityBorder.Stroke.Color, neutral, "border")
			eq(frame.RarityGlow.Stroke.Color, neutral, "glow")
			check(frame.RaritySelected.Visible, "the state still shows")
			local children = #frame:GetChildren()
			kit.styleMixedCell(frame, "hover")
			eq(#frame:GetChildren(), children, "idempotent")
			kit.styleCell(frame, "Rare", "normal")
			check(not frame.MixedCue.Visible and frame.Pip1.Visible, "the cue is reset")
			eq(frame.RarityBorder.Stroke.Color, rgb(s.theme.rarityColors.Rare), "the rarity colour is back")
		end,
	},
	{
		name = "weapon condition kit: drawIcon shows the uploaded image for a mapped id and the drawn icon otherwise",
		run = function(s)
			local kit, instances = loadKit(s)
			local container = instances.new("Frame")
			local clear = kit.drawIcon(container, "MappedItem")
			local children = container:GetChildren()
			eq(#children, 1, "one child for a mapped id")
			eq(children[1].ClassName, "ImageLabel", "an ImageLabel")
			eq(children[1].Image, "rbxassetid://1", "the mapped image")
			eq(children[1].BackgroundTransparency, 1, "transparent background")
			eq(children[1].ScaleType, "ScaleType.Fit", "fit")
			eq(children[1].Active, false, "no input")
			clear()
			eq(#container:GetChildren(), 0, "cleared")
			kit.drawIcon(container, "UnmappedItem")
			check(#container:GetChildren() > 0, "the drawn fallback has parts")
			for _, child in ipairs(container:GetChildren()) do
				check(child.ClassName ~= "ImageLabel", "no image for an unmapped id")
			end
		end,
	},
	{
		name = "weapon condition kit: one wear bar per cell, removed by nil",
		run = function(s)
			local kit, instances = loadKit(s)
			local frame = instances.new("Frame")
			local colors = {}
			for _, tier in ipairs({ "new", "used", "worn", "broken" }) do
				local bar = kit.wearBar(frame, 0.5, tier)
				eq(#frame:GetChildren(), 1, "the old bar is replaced")
				eq(frame:FindFirstChild("WearBar"), bar, "named child")
				eq(bar.Fill.Size.X.Scale, 0.5, "length")
				check(not colors[bar.Fill.BackgroundColor3], tier .. " has its own colour")
				colors[bar.Fill.BackgroundColor3] = true
			end
			eq(kit.wearBar(frame, 7, "new").Fill.Size.X.Scale, 1, "clamped")
			eq(kit.wearBar(frame, nil, nil), nil, "nothing to draw")
			eq(#frame:GetChildren(), 0, "removed")
			kit.wearBar(frame, nil, nil)
		end,
	},
	{
		name = "weapon condition kit: tooltip rarity is optional; false names none",
		run = function(s)
			local kit, instances = loadKit(s)
			local tip = kit.tooltip({ parent = instances.new("Frame") })
			local function look(): string
				return tip.frame.Line2.Text .. " / " .. tip.frame.Line1.TextColor3
			end
			tip.setItem(DAGGER)
			eq(look(), "Common Tool / " .. rgb(s.theme.rarityTextColors.Common), "as before")
			tip.setItem(DAGGER, { "extra" }, "Epic")
			eq(look(), "Epic Tool / " .. rgb(s.theme.rarityTextColors.Epic), "override")
			eq(tip.frame.Line4.Text, "Damage: 13\nextra", "extra lines")
			tip.setItem(DAGGER, nil, false)
			eq(look(), "Tool / " .. rgb(s.theme.palette.text), "unknown")
		end,
	},
	{
		name = "weapon condition kit: a hotbar slot takes the override and goes back to Common when emptied",
		run = function(s)
			local kit, instances = loadKit(s)
			local slot = kit.slot({ parent = instances.new("Frame") })
			slot.setItem(DAGGER, "Epic")
			eq(slot.frame.RarityBorder.Stroke.Color, rgb(s.theme.rarityColors.Epic), "override")
			slot.setItem(nil)
			eq(slot.frame.RarityBorder.Stroke.Color, rgb(s.theme.rarityColors.Common), "empty")
		end,
	},
	{
		name = "weapon condition kit: a slot set to false is mixed, keeps it through selection, and drops it again",
		run = function(s)
			local kit, instances = loadKit(s)
			local slot = kit.slot({ parent = instances.new("Frame") })
			local function shows(expected: string, what: string)
				eq(cellLook(s, slot.frame), expected, what)
			end
			slot.setItem(DAGGER)
			shows("Common", "nil is the definition")
			slot.setItem(DAGGER, false)
			shows("?", "unknown")
			slot.setSelected(true)
			shows("?", "selected")
			check(slot.frame.RaritySelected.Visible, "the selection still shows")
			slot.setSelected(false)
			shows("?", "deselected")
			slot.setItem(DAGGER, "Epic")
			shows("Epic", "a named rarity clears it")
			slot.setSelected(true)
			shows("Epic", "and it does not come back")
			slot.setItem(DAGGER, false)
			slot.setItem(nil)
			shows("Common", "emptied")
			slot.setSelected(false)
			shows("Common", "still empty")
			slot.setItem(DAGGER, false)
			slot.setItem(LEGACY)
			shows("Uncommon", "another item with its definition")
		end,
	},
	{
		name = "weapon condition hotbar: real slots show ? for a rolled weapon until its record is known",
		run = function(s)
			local kit, instances = loadKit(s)
			local parent = instances.new("Frame")
			local real = { kit.slot({ parent = parent }), kit.slot({ parent = parent }) }
			local h = newHotbar(s, real)
			local function looks(): string
				h.api.render()
				return cellLook(s, real[1].frame) .. ", " .. cellLook(s, real[2].frame)
			end
			h.items = { DAGGER, LEGACY }
			eq(looks(), "?, Uncommon", "before the modules are loaded")
			h.load()
			eq(looks(), "?, Uncommon", "loaded, no record")
			h.records.g1 = rec("Rare", 50, 100)
			eq(looks(), "Rare, Uncommon", "late data")
			h.records = {}
			eq(looks(), "?, Uncommon", "record gone")
			h.items = {}
			eq(looks(), "Common, Common", "emptied")
		end,
	},
	{
		name = "weapon condition grid: redrawStacks shows ? for rolled weapons before the load; arrival refreshes",
		run = function(s)
			for _, pause in ipairs({ "wait", "require" }) do
				local p = newPanel(s, pause)
				p.records[DAGGER] = { rec("Rare", 50, 100) }
				p.snapshot({ DAGGER, SWORD, LEGACY, "Wood" })
				eq(p.looks(), "?, ?, Uncommon, Common", pause .. ": first redraw")
				p.snapshot({ LEGACY, DAGGER })
				eq(p.looks(), "Uncommon, ?", pause .. ": next redraw")
				eq(#p.listeners, 0, pause .. ": still waiting")
				p.arrive()
				eq(p.looks(), "Uncommon, Rare", pause .. ": the arrival refreshes without a snapshot")
				eq(#p.listeners, 1, pause .. ": one listener")
				p.records = {}
				p.listeners[1]()
				eq(p.looks(), "Uncommon, ?", pause .. ": record gone")
				p.records[DAGGER] = { rec("Epic", 50, 100) }
				p.listeners[1]()
				eq(p.looks(), "Uncommon, Epic", pause .. ": late data replaces the cue")
				p.controller.destroy()
				eq(#p.listeners, 0, pause .. ": teardown disconnects")
				eq(p.conditionWarnings, 0, pause .. ": no warning")
			end
		end,
	},
	{
		name = "weapon condition grid: a load before the first snapshot is harmless; a failed one keeps ?",
		run = function(s)
			local early = newPanel(s)
			eq(#early.listeners, 1, "loaded at once, nothing to refresh yet")
			early.snapshot({ DAGGER, LEGACY })
			eq(early.looks(), "?, Uncommon", "no record")
			eq(early.conditionWarnings, 0, "no warning")
			local failed = newPanel(s, "wait", true)
			failed.snapshot({ DAGGER, LEGACY })
			failed.arrive()
			eq(failed.conditionWarnings, 1, "reported")
			eq(failed.looks(), "?, Uncommon", "after the failure")
			failed.snapshot({ LEGACY, DAGGER })
			eq(failed.looks(), "Uncommon, ?", "and in later redraws")
		end,
	},
	{
		name = "weapon condition grid: a load that ends after destroy leaves no listener",
		run = function(s)
			for _, pause in ipairs({ "wait", "require" }) do
				local p = newPanel(s, pause)
				p.snapshot({ DAGGER })
				p.controller.destroy()
				p.arrive()
				eq(#p.listeners, 0, pause)
				eq(p.conditionWarnings, 0, pause .. ": not an error")
			end
		end,
	},
	{
		name = "weapon condition grid: override, mixed and wear per item; hover keeps them",
		run = function(s)
			local g = newGrid(s)
			g.records = {
				[DAGGER] = { rec("Epic", 9, 10), rec("Common", 9, 10) },
				[SWORD] = { rec("Rare", 1, 4) },
			}
			local stacks: { { any } } =
				{ { "a", DAGGER }, { "b", DAGGER }, { "c", SWORD }, { "d", "Wood", 7 } }
			g.draw(stacks)
			eq(g.log.a, "mixed normal", "a")
			eq(g.log.b, "mixed normal", "b")
			eq(g.log.c, "Rare normal", "c")
			eq(g.log.d, "Common normal", "not rolled: the definition")
			eq(g.bars.c, "0.25 worn", "bar of the single unit")
			check(not g.bars.a and not g.bars.b and not g.bars.d, "no other bars")
			g.api.hover("c")
			eq(g.log.c, "Rare hover", "hover keeps the override")
			g.api.hover("a")
			eq(g.log.c, "Rare normal", "hover left")
			eq(g.log.a, "mixed hover", "hover keeps mixed")
			-- One dagger is dropped: the other becomes certain, and hover is not lost by the refresh.
			table.remove(g.model.stacks, 2)
			g.records[DAGGER] = { rec("Epic", 9, 10) }
			g.api.refresh()
			eq(g.log.a, "Epic hover", "left mixed, still hovered")
			eq(g.bars.a, "0.9 new", "now with a bar")
			eq(g.info, "info", "the info line follows")
			g.records = {}
			g.api.refresh()
			eq(g.log.a, "mixed hover", "no records any more: mixed, not the definition")
			eq(g.bars.a, nil, "bar removed")
			eq(g.warnings, 0, "no error")
		end,
	},
	{
		name = "weapon condition grid: with stacks each cell shows its own record, ? without one, no stale cell",
		run = function(s)
			local g = newGrid(s)
			g.records = { [DAGGER] = { rec("Epic", 9, 10), rec("Common", 2, 10) } }
			g.stacks = { a = rec("Common", 2, 10), b = rec("Epic", 9, 10), gone = rec("Rare", 1, 4) }
			local drawn: { { any } } =
				{ { "a", DAGGER }, { "b", DAGGER }, { "c", DAGGER }, { "d", "Wood", 7 }, { "e", LEGACY } }
			g.draw(drawn)
			eq(g.log.a, "Common normal", "a")
			eq(g.log.b, "Epic normal", "b")
			eq(g.log.c, "mixed normal", "a rolled weapon that the message does not name")
			eq(g.log.d, "Common normal", "not rolled: the definition")
			eq(g.log.e, "Common normal", "legacy: the definition")
			eq(g.bars.a, "0.2 worn", "a bar although there are several units")
			eq(g.bars.b, "0.9 new", "bar of b")
			check(not g.bars.c and not g.bars.d and not g.bars.e, "no other bars")
			g.stacks = nil
			g.api.refresh()
			eq(g.log.a, "mixed normal", "without stacks: the rule per itemId")
			eq(g.bars.a, nil, "and no bar")
			eq(g.warnings, 0, "no error")
		end,
	},
	{
		name = "weapon condition grid: the info text is about the selected stack only",
		run = function(s)
			local stacks: any = { a = rec("Common", 2, 10), b = rec("Epic", 9, 10) }
			local model: any = {
				stacks = {
					{ instanceId = "a", itemId = DAGGER, quantity = 1 },
					{ instanceId = "b", itemId = DAGGER, quantity = 1 },
				},
			}
			local perStack = true
			local source = s.read(GRID)
			local text = s.load(
				slice(source, "local function conditionText(stack)", "\tlocal function infoForSelection()")
					.. "\nreturn conditionText",
				{
					model = model,
					ConditionView = s.view,
					ConditionClient = {
						get = function(): any
							return { rec("Epic", 9, 10), rec("Common", 2, 10) }
						end,
						getStack = function(id: string): (any, boolean)
							return if perStack then stacks[id] else nil, perStack
						end,
					},
				}
			)
			local a, b = model.stacks[1], model.stacks[2]
			eq(text(a), " - Common, Condition 2/10 (worn)", "the worn one")
			eq(text(b), " - Epic, Condition 9/10 (new)", "the best one, still two units")
			stacks.a = nil
			eq(text(a), "", "no record: nothing is claimed")
			perStack = false
			eq(text(a), " - Epic x1, Common x1", "without stacks: the counts of the itemId")
			perStack = true
			table.remove(model.stacks, 1)
			eq(text(b), " - Epic, Condition 9/10 (new)", "a single unit")
		end,
	},
	{
		name = "weapon condition grid: refresh is a no-op without snapshot or layer; an error is contained",
		run = function(s)
			local g = newGrid(s)
			g.model.hasSnapshot = false
			g.api.refresh()
			eq(g.info, nil, "before the first snapshot")
			g.model.hasSnapshot = true
			g.fail = true
			g.draw({ { "a", DAGGER } })
			eq(g.warnings, 1, "reported, not raised")
			g.api.noLayer()
			g.api.refresh()
			eq(g.warnings, 1, "no layer, no work")
			eq(g.info, nil, "and no info text")
		end,
	},
	{
		name = "weapon condition hotbar: the own record per slot, redrawn only on a change, cleared when empty",
		run = function(s)
			local h = newHotbar(s)
			h.items = { DAGGER, "Wood" }
			h.api.render()
			eq(table.concat(h.draws[1], ", "), DAGGER .. " false", "before the load: no guessed rarity")
			eq(table.concat(h.draws[2], ", "), "Wood nil", "not rolled: the definition")
			eq(h.tip, DAGGER .. " /  / false", "the tooltip names no rarity it does not know")
			h.load()
			h.api.render()
			eq(#h.draws[1], 1, "no records: nothing changes")
			h.records.g1 = rec("Rare", 50, 100)
			h.api.render()
			h.api.render()
			eq(#h.draws[1], 2, "one redraw")
			eq(h.draws[1][2], DAGGER .. " Rare", "override")
			eq(h.bars[1], "0.5 used", "bar")
			eq(h.tip, DAGGER .. " / Rare, 50/100 (used) / Rare", "tooltip")
			h.records.g1 = rec("Rare", 49, 100)
			h.api.render()
			eq(h.bars[1], "0.49 used", "wear alone redraws")
			h.records.g1 = rec("Epic", 49, 100)
			h.api.render()
			eq(h.draws[1][4], DAGGER .. " Epic", "rarity alone redraws")
			eq(#h.draws[2], 1, "the other slot is not redrawn")
			h.items[1] = nil
			h.api.render()
			eq(h.draws[1][5], "nil nil", "emptied without override")
			eq(h.bars[1], nil, "bar removed")
			eq(h.tip, nil, "tooltip hidden")
		end,
	},
	{
		name = "weapon condition wiring: grid decorates at the end of every redraw and disconnects on teardown",
		run = function(s)
			local grid = s.read(GRID)
			local redraw = slice(grid, "\tlocal function redrawStacks()", "\n\tend\n")
			local last = "\n\t\tdecorateConditions()"
			eq(string.sub(redraw, -#last), last, "the last statement of redrawStacks")
			check(has(grid, "pcall(decorateConditionsUnsafe)"), "in a pcall")
			local refresh = slice(grid, "\tlocal function refreshConditions()", "\n\tend\n")
			check(has(refresh, "if not (model.hasSnapshot and rootFrame and stackLayer) then"), "guarded")
			check(not has(refresh, "redrawStacks"), "no redraw, so no hover reset")
			local load = slice(grid, "\t-- Weapon condition: optional, in its own thread", "\n\tend)\n")
			local at = 1
			for _, needle in ipairs({
				"task.spawn(function()",
				"pcall(function()",
				'loadShared("WeaponConditionView")',
				'script.Parent:WaitForChild("WeaponConditionClient", LOAD_TIMEOUT)',
				"require(clientModule)",
				"if destroyed then",
				"table.insert(connections, { Disconnect = client.onChanged(refreshConditions) })",
				"refreshConditions()",
			}) do
				local found = string.find(load, needle, at, true)
				check(found, "missing or out of order: " .. needle)
				at = (found :: number) + #needle
			end
			local before = slice(grid, "local LOAD_TIMEOUT", "function Grid.init(opts)")
			check(not has(before, '"WeaponCondition'), "requiring the grid does not wait for the condition")
			check(has(before, 'pcall(loadShared, "ShieldDefs")'), "the predicate does not wait for it either")
			check(
				not has(grid, "byId") and not has(s.read(HOTBAR), "byId"),
				"one predicate: ShieldDefs.isConditioned"
			)
			local destroy = slice(grid, "function controller.destroy()", "\n\tend\n")
			check(has(destroy, "ipairs(connections)") and has(destroy, "c:Disconnect()"), "teardown")
			local info = slice(grid, "\tlocal function infoForSelection()", "\n\tend\n")
			check(has(info, "conditionText(sel) .. hint"), "the condition comes before the hint")
			check(has(grid, "ConditionView.tooltipLines("), "info text from the view")
		end,
	},
	{
		name = "weapon condition wiring: hotbar loads in its own thread after UiKit and subscribes render",
		run = function(s)
			local hotbar = s.read(HOTBAR)
			local _, threads = string.gsub(hotbar, "task%.spawn%(", "")
			eq(threads, 4, "UiKit, the condition, the touch ring and the quick heal, one thread each")
			local own = slice(hotbar, "-- Weapon condition: optional, in its own thread", "\nend)\n")
			local at = 1
			for _, needle in ipairs({
				"task.spawn(function()",
				"pcall(function()",
				'script.Parent:WaitForChild("WeaponConditionClient", 10)',
				"conditionClient.onChanged(render)",
				"\t\trender()",
			}) do
				local found = string.find(own, needle, at, true)
				check(found, "missing or out of order: " .. needle)
				at = (found :: number) + #needle
			end
			local before = string.sub(hotbar, 1, string.find(hotbar, own, 1, true) :: number)
			check(not has(before, 'WaitForChild("WeaponCondition'), "nothing waits for it earlier")
			check(has(hotbar, "if shownItem[i] ~= key then"), "the skip compares the signature")
		end,
	},
	{
		name = "weapon condition wiring: the view is pure and takes its rarity names from UiTheme",
		run = function(s)
			local source = s.read(VIEW)
			for _, needle in ipairs({ "game:", "Instance.new", "task.", "os.clock", "Color3", "Enum." }) do
				check(not has(source, needle), "must not contain " .. needle)
			end
			for _, name in ipairs(s.theme.rarities) do
				check(not has(source, '"' .. name .. '"'), "no own copy of " .. name)
			end
			local kit = s.read(KIT)
			check(not has(kit, '"Mixed"'), "mixed is never passed off as a rarity name")
		end,
	},
}

return cases
