--!strict
-- Tests for hand-placed containers: the real PlacedContainers, ContainerUse, ContainerAccess, LootContainerService and
-- CampGuards on fake instances with real CFrames. No Studio execution: prompts, raycasts and tags are fakes.
type Case = { name: string, run: (any) -> () }

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function signal(): any
	local slots: { [any]: any } = {}
	return {
		Connect = function(_self: any, run: any): any
			local connection: any = {}
			slots[connection] = run
			function connection.Disconnect()
				slots[connection] = nil
			end
			return connection
		end,
		fire = function(...: any)
			for _, run in pairs(table.clone(slots)) do
				run(...)
			end
		end,
		count = function(): number
			local n = 0
			for _ in pairs(slots) do
				n += 1
			end
			return n
		end,
	}
end

local function newWorld(s: any): any
	local Vector3, CFrame = s.roblox.Vector3, s.roblox.CFrame
	local w: any =
		{ warned = {}, granted = {}, notices = {}, kinds = {}, sites = {}, prompts = {}, blocked = false }

	local function node(class: string, name: string, parent: any): any
		local inst: any =
			{ ClassName = class, Name = name, attributes = {}, tags = {}, kids = {}, changed = {} }
		inst.AncestryChanged = signal()
		function inst.IsA(_self: any, wanted: string): boolean
			return class == wanted or (wanted == "BasePart" and class == "Part")
		end
		function inst.GetAttribute(_self: any, key: string): any
			return inst.attributes[key]
		end
		function inst.SetAttribute(_self: any, key: string, value: any)
			inst.attributes[key] = value
			if inst.changed[key] then
				inst.changed[key].fire()
			end
		end
		function inst.GetAttributeChangedSignal(_self: any, key: string): any
			inst.changed[key] = inst.changed[key] or signal()
			return inst.changed[key]
		end
		function inst.GetDescendants(_self: any): { any }
			local out = {}
			for _, kid in ipairs(inst.kids) do
				table.insert(out, kid)
				for _, deeper in ipairs(kid:GetDescendants()) do
					table.insert(out, deeper)
				end
			end
			return out
		end
		function inst.IsDescendantOf(_self: any, root: any): boolean
			local at = inst.Parent
			while at do
				if at == root then
					return true
				end
				at = at.Parent
			end
			return false
		end
		function inst.GetFullName(_self: any): string
			return name
		end
		function inst.GetPivot(_self: any): any
			return inst.pivot
		end
		function inst.FindFirstChild(_self: any, wanted: string): any
			for _, kid in ipairs(inst.kids) do
				if kid.Name == wanted then
					return kid
				end
			end
			return nil
		end
		function inst.FindFirstChildOfClass(_self: any, wanted: string): any
			for _, kid in ipairs(inst.kids) do
				if kid.ClassName == wanted then
					return kid
				end
			end
			return nil
		end
		inst.Parent = parent
		if parent then
			table.insert(parent.kids, inst)
		end
		return inst
	end
	w.node = node
	w.workspace = node("Workspace", "Workspace", nil)
	w.storage = node("ServerStorage", "ServerStorage", nil)

	function w.part(name: string, cframe: any, size: any, parent: any): any
		local part = node("Part", name, parent)
		part.CFrame, part.Size, part.Position = cframe, size, cframe.Position
		return part
	end

	local added, removed = signal(), signal()
	local all: { any } = {}
	w.added, w.removed = added, removed
	local collection = {
		HasTag = function(_self: any, inst: any, tag: string): boolean
			return inst.tags[tag] == true
		end,
		GetTagged = function(_self: any, tag: string): { any }
			local out = {}
			for _, inst in ipairs(all) do
				if inst.tags[tag] then
					table.insert(out, inst)
				end
			end
			return out
		end,
		GetInstanceAddedSignal = function(): any
			return added
		end,
		GetInstanceRemovedSignal = function(): any
			return removed
		end,
	}

	-- A 4 x 3 x 2 container whose pivot is its floor point. options: at, parent, attributes, leaf, openable.
	function w.container(name: string, options: any?): any
		local o: any = options or {}
		local model = node("Model", name, o.parent or w.workspace)
		model.pivot = o.at or CFrame.new(0, 0, 0)
		w.part("Body", model.pivot * CFrame.new(0, 1.5, 0), Vector3.new(4, 3, 2), model)
		if o.leaf then
			w.part("LeafLid", model.pivot * CFrame.new(0, 2.9, 0), Vector3.new(4, 0.2, 2), model)
		end
		for key, value in pairs(o.attributes or {}) do
			model.attributes[key] = value
		end
		model.tags.EldoriaPlacedContainer = true
		model.tags.EldoriaOpenable = o.openable
		table.insert(all, model)
		return model
	end

	function w.player(position: any): any
		local character = node("Model", "Player", w.workspace)
		w.part("HumanoidRootPart", CFrame.new(position), Vector3.one, character)
		w.part("Head", CFrame.new(position + Vector3.new(0, 1.6, 0)), Vector3.one, character)
		node("Humanoid", "Humanoid", character).Health = 100
		return { Character = character }
	end

	local eldoria: any = {
		HouseLayout = s.layout,
		HousePieces = s.pieces,
		OpenableRules = s.openable,
		WorldGrantRules = s.rules,
		ItemData = {
			Get = function(id: string): any
				return { Name = id }
			end,
		},
		Remotes = {
			Notify = {
				FireClient = function(_self: any, _player: any, message: any)
					table.insert(w.notices, message)
				end,
			},
		},
	}
	local services: any = {
		CollectionService = collection,
		ReplicatedStorage = { Eldoria = eldoria },
		ServerStorage = {
			WaitForChild = function(): any
				return {
					Invoke = function(_self: any, _player: any, id: string): any
						table.insert(w.granted, id)
						return true
					end,
				}
			end,
		},
	}
	local modules: any = {
		CampGuards = s.load("src/server/CampGuards.luau", {}),
		RealmLayout = {
			guardOfHouse = function(plan: any, inst: any): string?
				check(plan == "plan", "the plan is passed on")
				return w.sites[inst.Name]
			end,
		},
	}
	local env = {
		game = {
			GetService = function(_self: any, name: string): any
				return services[name]
			end,
		},
		workspace = w.workspace,
		script = { Parent = modules },
		require = function(module: any): any
			return module
		end,
		typeof = typeof,
		Vector3 = Vector3,
		Vector2 = s.roblox.Vector2,
		CFrame = CFrame,
		Enum = { KeyCode = { N = "N", ButtonY = "ButtonY" }, RaycastFilterType = { Exclude = "Exclude" } },
		RaycastParams = {
			new = function(): any
				return {}
			end,
		},
		Instance = {
			new = function(class: string): any
				local prompt: any = { ClassName = class, Triggered = signal() }
				function prompt.Destroy(self: any)
					self.Parent = nil
				end
				table.insert(w.prompts, prompt)
				return prompt
			end,
		},
		task = {
			spawn = function(run: any)
				run()
			end,
			delay = function() end,
		},
		warn = function(text: string)
			table.insert(w.warned, text)
		end,
		print = function() end,
	}
	function w.workspace.Raycast(): any
		return if w.blocked then { Instance = node("Part", "Wall", nil) } else nil
	end
	for _, name in ipairs({ "ContainerAccess", "LootContainerService", "ContainerUse", "PlacedContainers" }) do
		modules[name] = s.load("src/server/" .. name .. ".luau", env)
	end
	w.modules = modules
	modules.LootContainerService.start()
	function w.start()
		modules.PlacedContainers.start({
			plan = function(): any
				return "plan"
			end,
			roll = function(kind: any): any
				table.insert(w.kinds, kind or "none")
				return { { itemId = "Wood", count = 1 } }
			end,
		})
	end
	function w.promptOf(model: any): any
		for _, prompt in ipairs(w.prompts) do
			if prompt.Parent and prompt.Parent:IsDescendantOf(model) then
				return prompt
			end
		end
		return nil
	end
	return w
end

local cases: { Case } = {
	{
		name = "placed container: a search-only one is always searchable from its front (-Z) and is looted once",
		run = function(s)
			local V = s.roblox.Vector3.new
			local w = newWorld(s)
			local sack = w.container("Sack", {
				at = s.roblox.CFrame.new(50, 10, 0) * s.roblox.CFrame.Angles(0, math.rad(90), 0),
				attributes = { ContainerKind = "sack", ContainerLabel = "Grain sack" },
			})
			w.start()
			local prompt = w.promptOf(sack)
			check(prompt.Enabled == true and prompt.ObjectText == "Grain sack", "prompt")
			check(prompt.MaxActivationDistance == 6, "range")
			-- Turned by 90 degrees: local -Z is world -X.
			prompt.Triggered.fire(w.player(V(53, 13, 0)))
			check(#w.granted == 0 and w.notices[1] == w.modules.ContainerAccess.MESSAGES.front, "behind it")
			prompt.Triggered.fire(w.player(V(50, 13, 3)))
			check(#w.granted == 0, "beside it")
			w.blocked = true
			prompt.Triggered.fire(w.player(V(47, 13, 0)))
			check(#w.granted == 0, "a wall in between")
			w.blocked = false
			prompt.Triggered.fire(w.player(V(47, 13, 0)))
			prompt.Triggered.fire(w.player(V(47, 13, 0)))
			check(#w.granted == 1 and w.kinds[1] == "sack" and #w.kinds == 1, "one roll by its kind")
			check(has(w.notices[#w.notices], "grain sack is empty"), "label in the message")
		end,
	},
	{
		name = "placed container: ContainerFront turns the front, an unusable one is refused",
		run = function(s)
			local V = s.roblox.Vector3.new
			local w = newWorld(s)
			local shelf = w.container("Shelf", { attributes = { ContainerFront = V(5, 0, 0) } })
			for index, bad in ipairs({ V(0, 0, 0), V(0 / 0, 0, 0), V(0, 1, 0), "left" } :: { any }) do
				w.container("Bad" .. index, { attributes = { ContainerFront = bad } })
			end
			w.container("Lying", { at = s.roblox.CFrame.Angles(math.rad(-90), 0, 0) })
			w.start()
			check(#w.warned == 5 and w.modules.ContainerUse.used() == 1, "five refused")
			check(w.promptOf(shelf).ObjectText == "Container", "label without an attribute")
			local access = w.modules.ContainerAccess
			check(access.refusal(w.player(V(3, 3, 0)), shelf) == nil, "+X side")
			check(access.refusal(w.player(V(1.9, 3, 0)), shelf) == access.MESSAGES.front, "not deep enough")
			check(access.refusal(w.player(V(0, 3, -3)), shelf) == access.MESSAGES.front, "-Z side")
		end,
	},
	{
		name = "placed container: one with a lid is searchable only while open and never counts as a door",
		run = function(s)
			local V = s.roblox.Vector3.new
			local w = newWorld(s)
			local chest = w.container(
				"Chest",
				{ leaf = true, openable = true, attributes = { ContainerLabel = "Orc chest", Range = 8 } }
			)
			w.start()
			check(
				chest.attributes.Doorway == false and chest.attributes.Label == "Orc chest",
				"lid attributes"
			)
			check(chest.attributes.Range == 8, "own range stays")
			local prompt = w.promptOf(chest)
			check(prompt.Enabled == false and prompt.Parent.Name == "Body", "closed, prompt on the body")
			local player = w.player(V(0, 3, -3))
			prompt.Triggered.fire(player)
			check(#w.granted == 0 and #w.notices == 0, "closed lid")
			chest:SetAttribute("Open", true)
			check(prompt.Enabled == true, "open")
			prompt.Triggered.fire(player)
			check(#w.granted == 1, "looted")
			chest:SetAttribute("Open", false)
			check(prompt.Enabled == false, "closed again")
		end,
	},
	{
		name = "placed container: Leaf parts without the openable tag, the tag without Leaf parts and no parts are refused",
		run = function(s)
			local w = newWorld(s)
			w.container("NoTag", { leaf = true })
			local noLeaf = w.container("NoLeaf", { openable = true })
			w.container("Empty").kids = {}
			w.start()
			check(#w.warned == 3 and #w.prompts == 0 and w.modules.ContainerUse.used() == 0, "refused")
			check(noLeaf.attributes.Doorway == false, "stays shut")
		end,
	},
	{
		name = "placed container: living guards lock it, by its own site or by the house around it",
		run = function(s)
			local V = s.roblox.Vector3.new
			local w = newWorld(s)
			w.sites.Camp, w.sites.Hut = "camp", "hut"
			local hut = w.node("Model", "Hut", w.workspace)
			hut.attributes.House = "house-a"
			local own = w.container("Camp", { parent = hut })
			local inside = w.container("Basket", { parent = w.node("Folder", "Loot", hut) })
			w.start()
			local player = w.player(V(0, 3, -3))
			local cleared: any = {}
			w.modules.CampGuards.register(function(guard: string): boolean
				return cleared[guard] == true
			end)
			local first, second = w.promptOf(own), w.promptOf(inside)
			first.Triggered.fire(player)
			second.Triggered.fire(player)
			check(#w.granted == 0 and has(w.notices[2], "Die Wachen leben noch"), "both locked")
			cleared.camp = true
			first.Triggered.fire(player)
			second.Triggered.fire(player)
			check(#w.granted == 1, "only the site that is cleared")
			cleared.hut = true
			second.Triggered.fire(player)
			check(#w.granted == 2, "the house is cleared")
		end,
	},
	{
		name = "placed container: the cap is shared with the houses and a refused one is named",
		run = function(s)
			local w = newWorld(s)
			for index = 1, 151 do
				w.container("Box" .. index)
			end
			w.start()
			local use = w.modules.ContainerUse
			check(use.used() == 150 and s.layout.allowance(use.used()) == 0, "150, nothing left for houses")
			check(#w.warned == 1 and has(w.warned[1], "Box151") and has(w.warned[1], "cap"), "warned")
			local houses = s.read("src/server/HouseContainers.luau")
			check(has(houses, "HouseLayout.allowance(ContainerUse.used())"), "houses count the placed ones")
			local chests = s.read("src/server/EldoriaLootChests.server.luau")
			local placed = string.find(chests, "PlacedContainers.start({", 1, true)
			local realm = string.find(chests, "\tplaceRealmChests()\n\tplaceHouseContainers()", 1, true)
			check(placed and realm and placed < realm, "placed ones first")
		end,
	},
	{
		name = "placed container: tagged later, untagged, removed and moved out of the world",
		run = function(s)
			local V = s.roblox.Vector3.new
			local w = newWorld(s)
			local template = w.container("Template", { parent = w.storage })
			w.start()
			local use, access = w.modules.ContainerUse, w.modules.ContainerAccess
			check(use.used() == 0 and #w.warned == 0, "a template is no container")
			local crate = w.container("Crate", { leaf = true, openable = true })
			w.added.fire(crate)
			w.added.fire(crate)
			check(use.used() == 1, "tagged later, once")
			local prompt = w.promptOf(crate)
			local player = w.player(V(0, 3, -3))
			check(access.refusal(player, crate) == nil, "usable")
			crate:SetAttribute("Open", true)
			w.removed.fire(crate)
			w.removed.fire(crate)
			check(use.used() == 0 and prompt.Parent == nil, "the place under the cap is free again")
			check(access.refusal(player, crate) == access.MESSAGES.sight, "unregistered")
			check(prompt.Triggered.count() == 0 and crate.changed.Open.count() == 0, "disconnected")
			check(crate.AncestryChanged.count() == 0, "no longer watched")
			template.Parent = w.workspace
			template.AncestryChanged.fire()
			check(use.used() == 1, "moved into the world")
			template.Parent = w.storage
			template.AncestryChanged.fire()
			check(use.used() == 0, "and out again")
		end,
	},
	{
		name = "placed container loot: known kinds use the house table, unknown kinds never hold gear",
		run = function(s)
			local function rare(): string?
				return "IronSword"
			end
			local function high(): number
				return 0.995
			end
			check(s.loot.rollsFor("Chest", high, rare)[1].itemId == "IronSword", "gear kind")
			for _, kind in ipairs({ "sack", "whatever", 7, false } :: { any }) do
				local found = s.loot.rollsFor(kind, high, rare)
				check(#found == 1 and found[1].itemId ~= "IronSword", "plain " .. tostring(kind))
			end
			check(#s.loot.rollsFor(nil, function(): number
				return 0
			end, rare) == 0, "can be empty")
		end,
	},
	{
		name = "placed container wiring: the doors prepare the lid before they read it",
		run = function(s)
			local doors = s.read("src/server/EldoriaDoors.server.luau")
			local prepare = string.find(doors, "ContainerUse.prepareLid(model)", 1, true)
			local read = string.find(doors, 'model:GetAttribute("Label")', 1, true)
			check(prepare and read and prepare < read, "order")
		end,
	},
}

return cases
