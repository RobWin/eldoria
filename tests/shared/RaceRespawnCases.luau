--!strict
-- The real EldoriaRaceSystem script against fakes that reproduce the order measured in Studio: CharacterAdded,
-- clothes added, CharacterAppearanceLoaded, body colors reset, character parented. The engine itself is not run.
-- subject = { load(path, env), roblox, lookData, playerLooks, gate, visualDefs, resolver }
type Case = { name: string, run: (any) -> () }

local RACE = "src/server/EldoriaRaceSystem.server.luau"

local function expect(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function newSignal(): any
	local signal: any = { connections = {} }
	function signal.Connect(_: any, fn: any): any
		local connection: any = { fn = fn }
		function connection.Disconnect(self: any)
			local index = table.find(signal.connections, self)
			if index then
				table.remove(signal.connections, index)
			end
		end
		table.insert(signal.connections, connection)
		return connection
	end
	-- Every handler gets its own thread, as in the engine: a handler may yield.
	function signal.fire(_: any, ...: any)
		for _, connection in ipairs(table.clone(signal.connections)) do
			if table.find(signal.connections, connection) then
				local thread = coroutine.create(connection.fn)
				local ok, err = coroutine.resume(thread, ...)
				assert(ok, tostring(err))
			end
		end
	end
	return signal
end

local function newInstance(className: string, name: string?, parent: any): any
	local state: any = { Parent = parent }
	local children: { any } = {}
	local attributes: any = {}
	local inst: any = { ClassName = className, Name = name or className, children = children }
	function inst.IsA(_: any, class: string): boolean
		return class == className
			or (class == "BasePart" and (className == "Part" or className == "MeshPart"))
	end
	function inst.FindFirstChild(_: any, childName: string): any
		for _, child in ipairs(children) do
			if child.Name == childName then
				return child
			end
		end
		return nil
	end
	function inst.FindFirstChildOfClass(_: any, class: string): any
		for _, child in ipairs(children) do
			if child.ClassName == class then
				return child
			end
		end
		return nil
	end
	function inst.GetChildren(_: any): { any }
		return table.clone(children)
	end
	function inst.GetDescendants(_: any): { any }
		local found = {}
		for _, child in ipairs(children) do
			table.insert(found, child)
			for _, deeper in ipairs(child:GetDescendants()) do
				table.insert(found, deeper)
			end
		end
		return found
	end
	function inst.IsDescendantOf(self: any, ancestor: any): boolean
		local at = self.Parent
		while at and at ~= ancestor do
			at = at.Parent
		end
		return at ~= nil
	end
	function inst.SetAttribute(_: any, key: string, value: any)
		attributes[key] = value
	end
	function inst.GetAttribute(_: any, key: string): any
		return attributes[key]
	end
	function inst.Destroy(self: any)
		self.Parent = nil
	end
	setmetatable(
		inst,
		{
			__index = function(_: any, key: string): any
				return state[key]
			end,
			__newindex = function(self: any, key: string, value: any)
				if key ~= "Parent" then
					rawset(self, key, value)
					return
				end
				local old = state.Parent
				local index = old and table.find(old.children, self)
				if index then
					table.remove(old.children, index)
				end
				state.Parent = value
				if value then
					table.insert(value.children, self)
				end
			end,
		} :: any
	)
	if parent then
		table.insert(parent.children, inst)
	end
	return inst
end

local function countNamed(character: any, name: string): number
	local n = 0
	for _, child in ipairs(character.children) do
		if child.Name == name then
			n += 1
		end
	end
	return n
end

-- FigureLibrary and CharacterKitWear as the race script sees them. Without options.figures no figure exists and
-- everything is settled. world.settle(ids) builds these presets and ends the loading.
local function figureFakes(s: any, world: any, config: any): (any, any)
	local built: any, settled, waiting = {}, not config.figures, {}
	local library: any = {
		PLAYER_RACES = {
			Elf = { "robelior_elf_m", "elf_f" },
			Orc = { "robelior_orc" },
			Dwarf = { "robelior_dwarf" },
		},
		RACE_KITS = { Human = { m = "Human_m", f = "Human_f" }, Orc = { default = "robelior_orc" } },
	}
	-- A kit is "built" once world.settle names it: kit_human_m, kit_human_f, kit_robelior_orc.
	world.kitChoices = {}
	function library.kitId(raceId: string, body: string?): string?
		local bodies = library.RACE_KITS[raceId]
		local id = bodies and bodies[body or "default"]
		if id and library.PLAYER_RACES[raceId] and settled and not built["kit_" .. id] then
			return nil -- the ready-made figure is worn then
		end
		return id
	end
	function library.kitReady(raceId: string, body: string?): boolean
		if body == nil and raceId == "Human" then
			return built.kit_human_m == true or built.kit_human_f == true
		end
		local id = library.kitId(raceId, body)
		return id ~= nil and built["kit_" .. string.lower(id)] == true
	end
	function library.kitPlan(raceId: string, choice: any): (any, any)
		local body = choice and choice.body
		local id = library.kitId(raceId, body)
		if not (id and library.kitReady(raceId, body)) then
			return nil, nil
		end
		table.insert(world.kitChoices, choice or "first preset")
		return { id = "kit_" .. string.lower(id) }, "kit library"
	end
	function library.librarySettled(): boolean
		return settled
	end
	function library.awaitLibrarySettled()
		while not settled do
			table.insert(waiting, coroutine.running())
			coroutine.yield()
		end
	end
	function library.isBuilt(id: any): boolean
		return built[id] == true
	end
	function library.playerPreset(raceId: string, chosen: any): string?
		local slots = s.lookData.RACES[raceId]
		if not (slots and slots.figure) then
			return nil
		end
		if built[chosen] then
			return chosen
		end
		if not settled then
			return nil
		end
		for _, option in slots.figure.options do
			if built[option.id] then
				return option.id
			end
		end
		return nil
	end
	function library.wearPlan(id: string): (any, any)
		return { id = id }, "template"
	end
	-- The library as while it loads again, with only these presets built.
	function world.load(ids: { string })
		table.clear(built)
		for _, id in ids do
			built[id] = true
		end
		settled = false
	end
	function world.settle(ids: { string })
		for _, id in ids do
			built[id] = true
		end
		settled = true
		for _, thread in table.clone(waiting) do
			table.remove(waiting, 1)
			local ok, err = coroutine.resume(thread)
			assert(ok, tostring(err))
		end
		world.advance(0)
	end

	world.worn, world.wears, world.released = {}, {}, {}
	local wear: any = {}
	-- Hides the head, moves the grip and adds the layer folder, as the real one does.
	function wear.wear(character: any, plan: any): (boolean, string?)
		if world.wearFails then
			if world.rollbackFails then
				world.worn[character] = plan.id
				character:FindFirstChild("Head").Transparency = 1
				newInstance("Folder", "CharacterKitLayers", character)
			end
			return false, "refused"
		end
		table.insert(world.wears, plan.id)
		world.worn[character] = plan.id
		character:FindFirstChild("Head").Transparency = 1
		newInstance("Folder", "CharacterKitLayers", character)
		local hand = character:FindFirstChild("RightHand")
		if hand then
			hand:FindFirstChild("RightGripAttachment").CFrame = "figure grip"
		end
		return true, nil
	end
	function wear.restore(character: any): (boolean, string?)
		if not world.worn[character] then
			return false, "no kit worn"
		end
		if world.restoreFails then
			return false, "restore incomplete"
		end
		world.worn[character] = nil
		character:FindFirstChild("Head").Transparency = 0
		character:FindFirstChild("CharacterKitLayers"):Destroy()
		local hand = character:FindFirstChild("RightHand")
		if hand then
			hand:FindFirstChild("RightGripAttachment").CFrame = "avatar grip"
		end
		return true, nil
	end
	function wear.release(character: any)
		table.insert(world.released, character)
	end
	return library, wear
end

-- options.present: a player who joined before the script ran; options.approved: races have a body description.
-- What the outfit of each race brings along, as far as the look cases need it.
local OUTFITS: any = {
	Krieger = { { "Hair", "Hair_Swept" }, { "Faces", "Brows_Stern" } },
	Silberwacht = { { "Hair", "Elf_Hair_Long" }, { "Faces", "Elf_Ears" } },
	Aschenkrieger = {
		{ "Hair", "Orc_Topknot" },
		{ "Hair", "Orc_Braid" },
		{ "Faces", "Orc_Tusks" },
		{ "Faces", "Orc_BrowRidge" },
	},
}

local function newPiece(character: any, name: string, setName: string): any
	local accessory = newInstance("Accessory", name, character)
	accessory:SetAttribute("EldoriaOutfit", setName)
	local handle = newInstance("MeshPart", "Handle", accessory)
	handle.Transparency = 0
	return accessory
end

-- options.outfit: the outfit adds its pieces.
local function newWorld(s: any, options: any?): any
	local config: any = options or {}
	local world: any = { looks = {}, warnings = {}, now = 0, timers = {}, missing = {} }
	local white = s.roblox.Color3.new(1, 1, 1)

	local function resume(thread: any, ...: any)
		local ok, err = coroutine.resume(thread, ...)
		assert(ok, tostring(err))
	end
	local fakeTask: any = {}
	function fakeTask.spawn(target: any, ...: any): any
		local thread = if type(target) == "thread" then target else coroutine.create(target)
		resume(thread, ...)
		return thread
	end
	function fakeTask.delay(seconds: number, fn: any): any
		local thread = coroutine.create(fn)
		table.insert(world.timers, { at = world.now + seconds, thread = thread })
		return thread
	end
	function fakeTask.wait(): any
		table.insert(world.timers, { at = world.now, thread = coroutine.running() })
		return coroutine.yield()
	end
	function fakeTask.cancel(thread: any)
		assert(coroutine.status(thread) == "suspended", "cannot cancel thread")
		for index, timer in ipairs(world.timers) do
			if timer.thread == thread then
				table.remove(world.timers, index)
				break
			end
		end
		coroutine.close(thread)
	end
	-- Runs everything that is due; advance(0) finishes the yields of the current frame.
	function world.advance(seconds: number)
		world.now += seconds
		for _ = 1, 100 do
			local due
			for index, timer in ipairs(world.timers) do
				if timer.at <= world.now then
					due = table.remove(world.timers, index)
					break
				end
			end
			if not due then
				return
			end
			resume(due.thread)
		end
		error("timers never settle")
	end

	world.workspace = newInstance("Workspace")
	world.playerList = {}
	local players: any = { PlayerAdded = newSignal(), PlayerRemoving = newSignal() }
	function players.GetPlayers(): any
		return table.clone(world.playerList)
	end
	function players.GetPlayerFromCharacter(_: any, character: any): any
		for _, player in ipairs(world.playerList) do
			if character and player.Character == character then
				return player
			end
		end
		return nil
	end

	local replicated, storage = newInstance("ReplicatedStorage"), newInstance("ServerStorage")
	world.storage = storage
	local eldoria = newInstance("Folder", "Eldoria", replicated)
	replicated.Eldoria = eldoria
	world.eldoria = eldoria
	for key, value in
		{
			LookData = s.lookData,
			HumanKitClothes = s.clothes,
			CooldownGate = s.gate,
		} :: any
	do
		eldoria[key] = value
	end
	for key, value in
		{
			RaceData = {
				Get = function(raceId: string): any
					local health = ({ Elf = 90, Orc = 150, Human = 100, Dwarf = 150 } :: any)[raceId]
					return health
						and {
							Name = raceId,
							MaxHealth = health,
							WalkSpeedMult = 1,
							DamageMult = 1,
							HarvestBonus = 0,
						}
				end,
			},
			LoadReadiness = {
				RACE_ATTRIBUTE = "EldoriaRace",
				isReady = function(state: any): boolean
					return state == "Ready"
				end,
			},
			PlaceConfig = {
				role = function(): string
					return "sandbox"
				end,
			},
			EquipmentVisualDefs = {
				isRaceFeature = function(): boolean
					return false
				end,
			},
			Remotes = {
				SelectRace = { OnServerEvent = newSignal() },
				Notify = { FireClient = function() end },
			},
			-- Same steps as the real one: remove the avatar's clothes, recolor, yield, add procedural parts.
			CreatureFactory = {
				AttachHair = function(character: any, color: any)
					local hair = newInstance("Part", "Hair", character)
					hair.Color, hair.Transparency = color, 0
				end,
				ApplyRaceAppearance = function(character: any, raceId: string)
					table.insert(world.looks, { character = character, race = raceId })
					for _, child in ipairs(character:GetChildren()) do
						if child.ClassName == "Shirt" or child.ClassName == "Accessory" then
							child:Destroy()
						elseif child:IsA("BasePart") then
							child.Color = raceId
						end
					end
					fakeTask.wait()
					local hair = newInstance("Part", "Hair", character)
					hair.Color, hair.Transparency = raceId, 0
				end,
			},
		} :: any
	do
		eldoria[key] = value
	end
	storage.EldoriaAssets = newInstance("Folder", "EldoriaAssets", storage)
	storage.EldoriaAssets.AssetLibrary = {
		GetBody = function(raceId: string): any
			return if config.approved and raceId == "Orc" then "OrcBody" else nil
		end,
		GetOutfitTemplates = function(): any
			return {}
		end,
		ApplyOutfit = function(character: any, setName: string): any
			local applied = {}
			if config.outfit then
				for _, child in ipairs(character:GetChildren()) do
					if child:GetAttribute("EldoriaOutfit") ~= nil then
						child:Destroy()
					end
				end
				for _, entry in ipairs(OUTFITS[setName] or {}) do
					newPiece(character, entry[2], setName):FindFirstChild("Handle").Color = white
					table.insert(applied, { Name = entry[2], Folder = entry[1] })
				end
			end
			return { applied = applied }
		end,
		GetPiece = function(_: string, name: string): any
			return if world.missing[name] then nil else true
		end,
		AttachPiece = function(character: any, _: string, name: string, setName: string): any
			if world.missing[name] then
				return nil, "missing"
			end
			local accessory = newPiece(character, name, setName)
			accessory:FindFirstChild("Handle").Color = white
			return accessory
		end,
		ClearOutfit = function() end,
	}

	local services: any = { Players = players, ReplicatedStorage = replicated, ServerStorage = storage }

	function world.join(): any
		local player: any = newInstance("Player")
		player.CharacterAdded, player.CharacterRemoving = newSignal(), newSignal()
		player.CharacterAppearanceLoaded = newSignal()
		player.appearanceLoaded = false
		function player.HasAppearanceLoaded(): boolean
			return player.appearanceLoaded
		end
		player:SetAttribute("EldoriaLoadState", "Ready")
		table.insert(world.playerList, player)
		players.PlayerAdded:fire(player)
		return player
	end
	function world.leave(player: any)
		players.PlayerRemoving:fire(player)
		table.remove(world.playerList, table.find(world.playerList, player))
	end
	function world.spawn(player: any): any
		if player.Character then
			player.CharacterRemoving:fire(player.Character)
			player.Character.Parent = nil
		end
		local character = newInstance("Model", "Character")
		character.AncestryChanged = newSignal()
		newInstance("MeshPart", "Head", character).Color = "default"
		local humanoid = newInstance("Humanoid", "Humanoid", character)
		humanoid.Health, humanoid.MaxHealth = 100, 100
		humanoid.RigType = s.roblox.Enum.HumanoidRigType.R15
		humanoid.Died = newSignal()
		humanoid.description = "default"
		function humanoid.GetAppliedDescription(): any
			return humanoid.description
		end
		function humanoid.ApplyDescriptionResetAsync(_: any, description: any)
			fakeTask.wait()
			humanoid.description = description
		end
		character.humanoid = humanoid
		player.Character, player.appearanceLoaded = character, false
		player.CharacterAdded:fire(character)
		return character
	end
	function world.dress(player: any, character: any)
		newInstance("Shirt", "Shirt", character)
		newInstance("Accessory", "Hat", character)
		character.humanoid.description = "avatar"
		player.appearanceLoaded = true
		player.CharacterAppearanceLoaded:fire(character)
		character:FindFirstChild("Head").Color = "avatar"
	end
	function world.parent(character: any)
		character.Parent = world.workspace
		character.AncestryChanged:fire(character, world.workspace)
	end
	function world.finish(player: any, character: any)
		world.dress(player, character)
		world.parent(character)
		world.advance(0)
	end
	function world.setRace(player: any, raceId: string)
		storage:FindFirstChild("EldoriaSetRace").Event:fire(player, raceId)
	end
	function world.setLook(player: any, raceId: string, look: any)
		storage:FindFirstChild("EldoriaSetLook").Event:fire(player, raceId, look)
	end
	function world.getLook(player: any): any
		return storage:FindFirstChild("EldoriaGetLook").OnInvoke(player)
	end

	-- The bridge of the Port; world.items[player] = { [slot] = itemId }.
	function world.bridge()
		world.items = {}
		local bridge = newInstance("BindableFunction", "EldoriaGetWorn", storage)
		function bridge.Invoke(_: any, player: any): any
			if world.bridgeFails then
				error("bridge broken")
			end
			return table.clone(world.items[player] or {})
		end
	end
	-- What the equipment owner's hook does after a change of the worn items.
	function world.wearItems(player: any, items: any)
		world.items[player] = items
		storage:FindFirstChild("EldoriaWornChanged").Event:fire(player)
		world.advance(0)
	end

	-- One look request, after the cooldown of the one before.
	function world.select(player: any, raceId: any, slot: any, optionId: any)
		world.advance(0.5)
		eldoria
			:FindFirstChild("LookRemotes")
			:FindFirstChild("SelectLook").OnServerEvent
			:fire(player, raceId, slot, optionId)
	end

	local library, wear = figureFakes(s, world, config)
	world.previewStarts = 0
	function world.start()
		s.load(RACE, {
			game = {
				PlaceId = 0,
				GameId = 0,
				GetService = function(_: any, name: string): any
					return services[name]
				end,
			},
			workspace = world.workspace,
			script = {
				Parent = {
					PlayerLooks = s.playerLooks,
					FigureLibrary = library,
					CharacterKitWear = wear,
					-- MouthCases covers it.
					MouthLibrary = {
						dress = function(): boolean
							return false
						end,
					},
					PreviewFigurePublisher = {
						start = function()
							world.previewStarts += 1
						end,
					},
				},
			},
			require = function(module: any): any
				return module
			end,
			task = fakeTask,
			os = {
				clock = function(): number
					return world.now
				end,
			},
			warn = function(message: string)
				table.insert(world.warnings, message)
			end,
			typeof = function(value: any): string
				return if type(value) == "table" then "Instance" else type(value)
			end,
			Instance = {
				new = function(className: string): any
					local inst = newInstance(className)
					if className == "RemoteEvent" then
						inst.OnServerEvent = newSignal()
					elseif className == "BindableEvent" then
						inst.Event = newSignal()
						function inst.Fire(_: any, ...: any)
							inst.Event:fire(...)
						end
					end
					return inst
				end,
			},
			Enum = s.roblox.Enum,
			Color3 = s.roblox.Color3,
			UDim2 = s.roblox.UDim2,
			Vector3 = s.roblox.Vector3,
		})
	end
	if not config.late then
		world.start()
	end
	return world
end

local function names(character: any): string
	local found = {}
	for _, child in ipairs(character:GetChildren()) do
		if child.Name ~= "RaceTitle" then
			table.insert(found, child.Name)
		end
	end
	table.sort(found)
	return table.concat(found, ",")
end

-- Fires the look remote without moving the clock (advance would finish a running apply).
local function eldoriaSelect(world: any, player: any, raceId: string, slot: string, optionId: string)
	world.eldoria
		:FindFirstChild("LookRemotes")
		:FindFirstChild("SelectLook").OnServerEvent
		:fire(player, raceId, slot, optionId)
end

local function checkLook(character: any, raceId: string)
	expect(countNamed(character, "Shirt") == 0 and countNamed(character, "Hat") == 0, "avatar clothes gone")
	expect(character:FindFirstChild("Head").Color == raceId, "race body color")
	expect(countNamed(character, "Hair") == 1, "procedural parts exactly once")
	expect(character:FindFirstChild("Hair").Color == raceId, "procedural parts of this race")
	expect(character:GetAttribute("RaceId") == raceId, "RaceId")
end

local function checkIdle(world: any, character: any)
	expect(#world.timers == 0, "no timer left")
	expect(#character.AncestryChanged.connections == 0, "no AncestryChanged connection left")
	expect(#character.humanoid.Died.connections == 0, "no Died connection left")
	expect(#world.warnings == 0, "no warnings: " .. tostring(world.warnings[1]))
end

local cases: { Case } = {
	{
		name = "race look: waits for the loaded and parented avatar on first join and every respawn; stats at once",
		run = function(s)
			local world = newWorld(s)
			local player = world.join()
			for life = 1, 4 do
				local character = world.spawn(player)
				if life == 1 then
					world.setRace(player, "Elf") -- the profile arrives while the avatar loads
				end
				expect(character:GetAttribute("RaceId") == "Elf", "RaceId does not wait")
				expect(character.humanoid.MaxHealth == 90, "health does not wait")
				world.advance(0)
				world.dress(player, character)
				world.advance(0)
				expect(#world.looks == life - 1, "loaded but not parented: no look yet")
				world.parent(character)
				world.advance(0)
				expect(#world.looks == life, "one look per life")
				checkLook(character, "Elf")
				expect(character:GetAttribute("EldoriaAppearanceRev") == 1, "revision bumped once")
				checkIdle(world, character)
			end
			expect(#player.CharacterAppearanceLoaded.connections == 1, "connected once per player")
		end,
	},
	{
		name = "race look: a player with a finished avatar at script start or race choice does not wait",
		run = function(s)
			local world = newWorld(s, { late = true })
			local player = world.join()
			local character = world.spawn(player)
			world.finish(player, character)
			expect(world.previewStarts == 0, "preview publisher not started before the script")
			world.start()
			expect(world.previewStarts == 1, "preview publisher started exactly once")
			world.setRace(player, "Elf")
			world.advance(0)
			checkLook(character, "Elf")
			world.setRace(player, "Orc")
			world.advance(0)
			checkLook(character, "Orc")
			expect(#world.looks == 2, "one look per choice")
			checkIdle(world, character)
		end,
	},
	{
		name = "race look: after 5 s it is applied anyway; a late avatar repeats the look once, without healing",
		run = function(s)
			local world = newWorld(s)
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Elf")
			world.advance(4.9)
			expect(#world.looks == 0, "still waiting")
			world.advance(0.2)
			expect(#world.looks == 1, "applied after the timeout")
			checkLook(character, "Elf")
			character.humanoid.Health, character.humanoid.WalkSpeed = 40, 5
			world.finish(player, character)
			checkLook(character, "Elf")
			expect(#world.looks == 2, "repeated")
			expect(character.humanoid.Health == 40 and character.humanoid.WalkSpeed == 5, "stats untouched")
			world.finish(player, character)
			expect(#world.looks == 2, "at most once")
			character:FindFirstChild("Shirt"):Destroy()
			character:FindFirstChild("Hat"):Destroy()
			checkIdle(world, character)
		end,
	},
	{
		name = "race look: the avatar remembered for a race change is the loaded one, also after a late load",
		run = function(s)
			for _, late in ipairs({ false, true }) do
				local world = newWorld(s, { approved = true })
				local player = world.join()
				local character = world.spawn(player)
				world.setRace(player, "Orc")
				if late then
					world.advance(5)
					expect(character.humanoid.description == "OrcBody", "timeout applies the body")
				end
				world.finish(player, character)
				expect(character.humanoid.description == "OrcBody", "race body")
				world.setRace(player, "Elf")
				world.advance(0)
				expect(character.humanoid.description == "avatar", "the loaded avatar is restored")
				checkLook(character, "Elf")
				checkIdle(world, character)
			end
		end,
	},
	{
		name = "race look: death during the wait ends it; a dead body is not dressed or healed",
		run = function(s)
			local world = newWorld(s)
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Elf")
			character.humanoid.Health = 0
			character.humanoid.Died:fire()
			expect(#world.timers == 0 and #character.humanoid.Died.connections == 0, "wait ended at once")
			world.finish(player, character)
			world.advance(10)
			expect(#world.looks == 0 and character.humanoid.Health == 0, "nothing applied")
			local following = world.spawn(player)
			world.finish(player, following)
			checkLook(following, "Elf")
			checkIdle(world, following)
		end,
	},
	{
		name = "race look: rapid race changes run one after the other and the latest wins",
		run = function(s)
			local world = newWorld(s)
			local player = world.join()
			local character = world.spawn(player)
			for _, raceId in ipairs({ "Elf", "Orc", "Elf", "Orc" }) do
				world.setRace(player, raceId)
				expect(character:GetAttribute("RaceId") == raceId, "stats follow at once while waiting")
				expect(#world.timers == 1, "one wait at a time")
			end
			world.finish(player, character)
			expect(#world.looks == 1, "only the last race is drawn")
			checkLook(character, "Orc")
			expect(character.humanoid.MaxHealth == 150, "stats of the last race")
			-- While a look is being applied (it yields): the new race follows after it.
			world.setRace(player, "Elf")
			world.setRace(player, "Orc")
			world.setRace(player, "Elf")
			world.setRace(player, "Orc")
			expect(#world.looks == 2, "the running look is not doubled")
			world.advance(0)
			checkLook(character, "Orc")
			world.setRace(player, "Elf")
			world.setRace(player, "Elf")
			world.advance(0)
			checkLook(character, "Elf")
			checkIdle(world, character)
			-- A change after the timeout, then the late avatar.
			local following = world.spawn(player)
			world.advance(5)
			world.setRace(player, "Orc")
			world.advance(0)
			checkLook(following, "Orc")
			world.finish(player, following)
			checkLook(following, "Orc")
			checkIdle(world, following)
		end,
	},
	{
		name = "race look: respawn or leaving during the wait ends it and closes every connection",
		run = function(s)
			local world = newWorld(s)
			local player = world.join()
			local first = world.spawn(player)
			world.setRace(player, "Elf")
			local second = world.spawn(player)
			expect(#world.timers == 1, "only the wait of the second character")
			expect(#first.AncestryChanged.connections == 0, "first character not watched")
			expect(#first.humanoid.Died.connections == 0, "first humanoid not watched")
			player.CharacterAppearanceLoaded:fire(first) -- a late event of the old character
			world.parent(second)
			world.advance(0)
			expect(#world.looks == 0, "it does not count for the new character")
			player.CharacterAppearanceLoaded:fire(second)
			world.advance(0)
			checkLook(second, "Elf")
			expect(
				#world.looks == 1 and world.looks[1].character == second,
				"the old character is never dressed"
			)
			checkIdle(world, second)

			local third = world.spawn(player)
			expect(#world.timers == 1, "waiting again")
			world.leave(player)
			checkIdle(world, third)
			for _, name in ipairs({ "CharacterAdded", "CharacterRemoving", "CharacterAppearanceLoaded" }) do
				expect(#player[name].connections == 0, name .. " closed on leave")
			end
			world.setRace(player, "Elf") -- a profile answer after leaving
			world.advance(10)
			expect(#world.looks == 1, "nothing applied after leaving")
			expect(#third.AncestryChanged.connections == 0, "nothing watched after leaving")
		end,
	},
	{
		name = "look: a player who never chose keeps exactly today's result",
		run = function(s)
			local world = newWorld(s, { outfit = true })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Elf")
			world.finish(player, character)
			checkIdle(world, character)
			expect(
				names(character) == "Elf_Ears,Elf_Hair_Long,Head,Humanoid",
				"outfit only: " .. names(character)
			)
			expect(character:FindFirstChild("Head").Color == "Elf", "skin untouched")
			expect(player:GetAttribute("EldoriaLookHair") == nil, "nothing published")
			expect(character:GetAttribute("EldoriaAppearanceRev") == 1, "one revision")
		end,
	},
	{
		name = "look: a change redraws only the look, survives respawn and a late avatar",
		run = function(s)
			local world = newWorld(s, { outfit = true })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Human")
			world.finish(player, character)
			character.humanoid.Health, character.humanoid.WalkSpeed = 40, 5
			local tool = newInstance("Tool", "Sword", character)
			world.select(player, "Human", "hair", "short")
			local function check(body: any)
				expect(
					countNamed(body, "Hair_Short") == 1 and countNamed(body, "Hair_Swept") == 0,
					names(body)
				)
				expect(countNamed(body, "Brows_Stern") == 1 and countNamed(body, "Hair") == 0, "face kept")
				expect(body:FindFirstChild("Hair_Short"):GetAttribute("EldoriaOutfit") == "Krieger", "tagged")
			end
			check(character)
			expect(character:GetAttribute("EldoriaAppearanceRev") == 2, "revision bumped")
			expect(character.humanoid.Health == 40 and character.humanoid.WalkSpeed == 5, "stats untouched")
			expect(tool.Parent == character, "tool untouched")
			expect(player:GetAttribute("EldoriaLookHair") == "short", "published")
			local second = world.spawn(player)
			world.finish(player, second)
			check(second)
			local third = world.spawn(player)
			world.advance(5)
			check(third)
			world.finish(player, third)
			check(third)
			checkIdle(world, third)
		end,
	},
	{
		name = "look: a choice during a running apply is only stored; the running apply draws it once",
		run = function(s)
			local world = newWorld(s, { outfit = true })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Human")
			world.dress(player, character)
			world.parent(character) -- applyRace now sits in the yield of the appearance step
			eldoriaSelect(world, player, "Human", "hair", "none")
			expect(character:GetAttribute("EldoriaAppearanceRev") == nil, "not redrawn from the remote")
			world.advance(0)
			expect(countNamed(character, "Hair_Swept") == 0 and countNamed(character, "Hair") == 0, "no hair")
			expect(character:GetAttribute("EldoriaAppearanceRev") == 1, "one revision")
			checkIdle(world, character)
		end,
	},
	{
		name = "look: kept per race through a race change and back",
		run = function(s)
			local world = newWorld(s, { outfit = true })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Human")
			world.finish(player, character)
			world.select(player, "Human", "hair", "braid")
			world.setRace(player, "Elf")
			world.advance(0)
			expect(player:GetAttribute("EldoriaLookHair") == nil, "no choice for elves")
			expect(countNamed(character, "Hair_Braid") == 0, "human hair gone")
			world.setRace(player, "Human")
			world.advance(0)
			expect(player:GetAttribute("EldoriaLookHair") == "braid", "published again")
			expect(
				countNamed(character, "Hair_Braid") == 1 and countNamed(character, "Hair_Swept") == 0,
				"drawn"
			)
			checkIdle(world, character)
		end,
	},
	{
		name = "look: the dwarf gets the chosen hair colour, and none removes the procedural parts",
		run = function(s)
			local world = newWorld(s)
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Dwarf")
			world.finish(player, character)
			newInstance("Part", "Beard", character)
			world.select(player, "Dwarf", "hair", "red")
			expect(countNamed(character, "Hair") == 1, "one hair cap")
			expect(
				character:FindFirstChild("Hair").Color == s.roblox.Color3.fromRGB(140, 62, 32),
				"chosen colour"
			)
			expect(countNamed(character, "Beard") == 1, "the unchosen face slot is untouched")
			world.select(player, "Dwarf", "face", "none")
			world.select(player, "Dwarf", "hair", "none")
			expect(
				countNamed(character, "Hair") == 0 and countNamed(character, "Beard") == 0,
				names(character)
			)
		end,
	},
	{
		name = "look: every refused request leaves character and attributes unchanged; leaving clears",
		run = function(s)
			local world = newWorld(s, { outfit = true })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Human")
			world.finish(player, character)
			local before = names(character)
			local function refused(why: string, ...: any)
				world.select(player, ...)
				expect(names(character) == before, why .. ": " .. names(character))
				expect(player:GetAttribute("EldoriaLookHair") == nil, why .. ": published")
				expect(character:GetAttribute("EldoriaAppearanceRev") == 1, why .. ": revision")
			end
			refused("unknown option", "Human", "hair", "long")
			refused("other race", "Elf", "hair", "long")
			refused("wrong types", 1, nil, {})
			player:SetAttribute("EldoriaLoadState", "Loading")
			refused("not ready", "Human", "hair", "short")
			player:SetAttribute("EldoriaLoadState", "Ready")
			character.humanoid.Health = 0
			refused("dead", "Human", "hair", "short")
			character.humanoid.Health = 100
			world.missing.Hair_Short = true
			refused("missing template", "Human", "hair", "short")
			world.missing.Hair_Short = nil
			world.select(player, "Human", "hair", "short")
			-- A piece that disappears later: the next apply changes nothing and warns.
			world.missing.Hair_Short = true
			local second = world.spawn(player)
			world.finish(player, second)
			expect(
				countNamed(second, "Hair_Swept") == 1 and #world.warnings == 1,
				"today's look and a warning"
			)
			world.leave(player)
			local again = world.join()
			world.missing.Hair_Short = nil
			local third = world.spawn(again)
			world.setRace(again, "Human")
			world.finish(again, third)
			expect(countNamed(third, "Hair_Swept") == 1 and countNamed(third, "Hair_Short") == 0, "cleared")
		end,
	},
	{
		name = "look: skin tone paints the bare parts; a custom body and skin pieces are tinted and restore",
		run = function(s)
			local world = newWorld(s, { outfit = true })
			local player = world.join()
			local bodies = newInstance("Folder", "BodyMeshes", world.storage.EldoriaAssets)
			local orc = newInstance("Folder", "Orc", bodies)
			orc:SetAttribute("ReviewStatus", "Approved")
			newInstance("MeshPart", "Head", orc)
			local character = world.spawn(player)
			local head = character:FindFirstChild("Head")
			local meshes = {}
			function head.ApplyMesh(_: any, source: any)
				table.insert(meshes, source)
			end
			function head.Clone(): any
				return "original head"
			end
			local torso = newInstance("MeshPart", "UpperTorso", character)
			world.setRace(player, "Orc")
			world.finish(player, character)
			expect(character:GetAttribute("EldoriaCustomBody") == true, "custom body")
			local tint = s.roblox.Color3.new(92 / 112, 112 / 132, 66 / 78)
			world.select(player, "Orc", "skin", "moss")
			world.select(player, "Orc", "skin", "moss")
			local ridge = character:FindFirstChild("Orc_BrowRidge"):FindFirstChild("Handle")
			expect(head.Color == tint and torso.Color == tint, "whole custom body tinted")
			expect(ridge.Color == tint, "brow ridge tinted once, not darkened again")
			expect(
				character:FindFirstChild("Orc_Tusks"):FindFirstChild("Handle").Color
					== s.roblox.Color3.new(1, 1, 1),
				"tusks"
			)
			world.setRace(player, "Elf")
			world.advance(0)
			expect(meshes[#meshes] == "original head", "the body is still restored")
			expect(head.Color == "Elf", "no orc tint left")
			world.select(player, "Elf", "skin", "deep")
			local deep = s.roblox.Color3.fromRGB(140, 108, 86)
			expect(head.Color == deep, "standard body painted")
			expect(torso.Color ~= deep, "cloth untouched")
			expect(
				character:FindFirstChild("Elf_Ears"):FindFirstChild("Handle").Color
					== s.roblox.Color3.new(140 / 238, 108 / 219, 86 / 198),
				"ears tinted"
			)
		end,
	},
	{
		name = "human kit: the default is worn on spawn; a change is worn without healing and survives respawn",
		run = function(s)
			local world = newWorld(s, { figures = true, outfit = true })
			world.settle({ "kit_human_m" })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Human")
			world.finish(player, character)
			expect(character:GetAttribute("EldoriaFigure") == "kit_human_m", "worn")
			expect(names(character) == "CharacterKitLayers,Head,Humanoid", names(character))
			local first = world.kitChoices[1]
			expect(first.outfit == "none" and first.beard == "human_m_beard_boxed", "default")
			expect(first.headgear == "none" and first.skinTone == "human_fair", "default head")
			character.humanoid.Health, character.humanoid.WalkSpeed = 40, 5
			world.select(player, "Human", "kitBeard", "human_m_beard_full")
			world.advance(0)
			world.select(player, "Human", "kitHairColor", "red")
			world.advance(0)
			local latest = world.kitChoices[#world.kitChoices]
			expect(#world.kitChoices == 3 and latest.beard == "human_m_beard_full", "chosen beard kept")
			expect(latest.hair[1] == 138 and latest.hairSide[1] == 138, "hair colour")
			expect(player:GetAttribute("EldoriaLookKitBeard") == "human_m_beard_full", "published")
			expect(character:GetAttribute("EldoriaAppearanceRev") == 3, "revisions")
			expect(countNamed(character, "CharacterKitLayers") == 1, "one kit")
			expect(character.humanoid.Health == 40 and character.humanoid.WalkSpeed == 5, "stats untouched")
			local second = world.spawn(player)
			world.finish(player, second)
			expect(second:GetAttribute("EldoriaFigure") == "kit_human_m", "respawn")
			expect(world.kitChoices[#world.kitChoices].beard == "human_m_beard_full", "survives respawn")
			expect(#world.looks == 0, "no procedural look")
			checkIdle(world, second)
		end,
	},
	{
		name = "dwarf figure: a late load swaps the legacy look once; a failed load keeps it and its slots",
		run = function(s)
			for _, mode in ipairs({ "late", "failed" }) do
				local world = newWorld(s, { figures = true })
				local player = world.join()
				local character = world.spawn(player)
				world.setRace(player, "Dwarf")
				world.finish(player, character)
				checkLook(character, "Dwarf")
				world.select(player, "Dwarf", "figure", "robelior_dwarf_v1")
				expect(player:GetAttribute("EldoriaLookFigure") == nil, "refused while not loaded")
				character.humanoid.Health = 40
				world.settle(if mode == "late" then { "robelior_dwarf_v1" } else {})
				expect(character.humanoid.Health == 40, mode .. ": not healed")
				if mode == "late" then
					expect(character:GetAttribute("EldoriaFigure") == "robelior_dwarf_v1", "swapped")
					expect(#world.wears == 1 and #world.looks == 1, "once")
				else
					checkLook(character, "Dwarf")
					expect(character:GetAttribute("EldoriaFigure") == nil and #world.wears == 0, "legacy")
					world.select(player, "Dwarf", "hair", "red")
					expect(player:GetAttribute("EldoriaLookHair") == "red", "legacy slot works")
				end
				checkIdle(world, character)
			end
		end,
	},
	{
		name = "human kit: worn on spawn, the body changes the kit; a body that is not loaded is refused",
		run = function(s)
			local world = newWorld(s, { figures = true })
			world.settle({ "kit_human_m" })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Human")
			world.finish(player, character)
			expect(character:GetAttribute("EldoriaFigure") == "kit_human_m", "man worn")
			world.select(player, "Human", "kitBody", "f")
			world.advance(0)
			expect(player:GetAttribute("EldoriaLookKitBody") == nil, "refused while not loaded")
			world.settle({ "kit_human_f" })
			world.select(player, "Human", "kitHair", "human_m_swept")
			world.advance(0)
			expect(world.kitChoices[#world.kitChoices].hairstyle == "human_m_swept", "hair")
			world.select(player, "Human", "kitBody", "f")
			world.advance(0)
			expect(character:GetAttribute("EldoriaFigure") == "kit_human_f", "woman worn")
			local latest = world.kitChoices[#world.kitChoices]
			expect(latest.hairstyle == "human_f_braids" and latest.beard == nil, "her own hair, no beard")
			expect(latest.outfit == "none" and latest.legs == "none", "underwear")
			expect(countNamed(character, "CharacterKitLayers") == 1, "one kit")
			checkIdle(world, character)
		end,
	},
	{
		name = "human kit: worn items dress the figure, once per real change, through look change and respawn",
		run = function(s)
			local world = newWorld(s, { figures = true })
			world.bridge()
			world.settle({ "kit_human_m", "kit_human_f" })
			local player = world.join()
			world.items[player] = { chest = "LeatherJerkin" } -- restored before the first wear
			local character = world.spawn(player)
			world.setRace(player, "Human")
			world.wearItems(player, { chest = "LeatherJerkin" }) -- still waits for the avatar
			world.finish(player, character)
			local function last(): any
				return world.kitChoices[#world.kitChoices]
			end
			expect(#world.wears == 1 and last().outfit == "trapper" and last().legs == "none", "arrival")
			character.humanoid.Health = 40
			world.wearItems(player, { chest = "LeatherJerkin", head = "IronHelm", feet = "TravelBoots" })
			expect(#world.wears == 2 and last().headgear == "human_m_kettle", "helmet")
			expect(last().footwear == "boots" and last().shins == "none", "boots")
			expect(character.humanoid.Health == 40, "not healed")
			-- Nothing the kit shows changed: no new wear.
			world.wearItems(player, {
				chest = "LeatherJerkin",
				head = "IronHelm",
				feet = "TravelBoots",
				hands = "LeatherGloves",
				offhand = "WoodenShield",
			})
			expect(#world.wears == 2, "gloves and shield do not dress again")
			world.select(player, "Human", "kitBody", "f")
			world.advance(0)
			expect(
				last().headgear == "human_f_kettle" and last().outfit == "trapper",
				"look change keeps them"
			)
			local second = world.spawn(player)
			world.finish(player, second)
			expect(last().headgear == "human_f_kettle" and last().footwear == "boots", "respawn keeps them")
			local wears = #world.wears
			world.wearItems(player, {})
			expect(#world.wears == wears + 1, "undressed")
			expect(last().headgear == "none" and last().outfit == "none", "underwear")
			expect(countNamed(second, "CharacterKitLayers") == 1 and #world.looks == 0, "one kit")
			-- A dead body is left alone.
			second.humanoid.Health = 0
			world.wearItems(player, { legs = "PaddedTrousers" })
			expect(#world.wears == wears + 1, "dead")
			checkIdle(world, second)
			world.leave(player)
			world.wearItems(player, {})
			expect(#world.warnings == 0, table.concat(world.warnings, "; "))
		end,
	},
	{
		name = "human kit: without or with a failing worn bridge the figure stands in underwear",
		run = function(s)
			for _, mode in ipairs({ "missing", "failing" }) do
				local world = newWorld(s, { figures = true })
				if mode == "failing" then
					world.bridge()
					world.bridgeFails = true
				end
				world.settle({ "kit_human_m" })
				local player = world.join()
				local character = world.spawn(player)
				world.setRace(player, "Human")
				world.finish(player, character)
				expect(character:GetAttribute("EldoriaFigure") == "kit_human_m", mode .. ": worn")
				expect(world.kitChoices[1].outfit == "none", mode .. ": underwear")
				expect(#world.warnings == (if mode == "failing" then 1 else 0), mode .. ": warnings")
				table.clear(world.warnings)
				checkIdle(world, character)
			end
		end,
	},
	{
		name = "dwarf figure: worn items do not dress it again; old kit slots are refused",
		run = function(s)
			local world = newWorld(s, { figures = true })
			world.bridge()
			world.settle({ "robelior_dwarf_v1" })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Dwarf")
			world.finish(player, character)
			world.wearItems(player, { head = "IronHelm", chest = "LeatherJerkin" })
			expect(#world.wears == 1, "not again")
			world.select(player, "Dwarf", "kitBeard", "beard_full")
			world.advance(0)
			expect(player:GetAttribute("EldoriaLookKitBeard") == nil and #world.wears == 1, "no kit slot")
			expect(#world.kitChoices == 0, "no kit")
			expect(character:GetAttribute("EldoriaFigure") == "robelior_dwarf_v1", "still worn")
			checkIdle(world, character)
		end,
	},
	{
		name = "human kit: a failed load keeps today's look and its slots",
		run = function(s)
			local world = newWorld(s, { figures = true })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Human")
			world.finish(player, character)
			world.settle({})
			checkLook(character, "Human")
			expect(character:GetAttribute("EldoriaFigure") == nil and #world.wears == 0, "legacy")
			world.select(player, "Human", "kitFace", "human_m_scarred")
			expect(player:GetAttribute("EldoriaLookKitFace") == nil, "kit slot refused")
			world.select(player, "Human", "hair", "short")
			expect(player:GetAttribute("EldoriaLookHair") == "short", "legacy slot works")
			checkIdle(world, character)
		end,
	},
	{
		name = "dwarf figure: worn on spawn, after Orc and after a respawn; foreign and old options are refused",
		run = function(s)
			local world = newWorld(s, { figures = true, outfit = true })
			world.settle({ "robelior_dwarf_v1", "robelior_orc_v1" })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Dwarf")
			world.finish(player, character)
			expect(character:GetAttribute("EldoriaFigure") == "robelior_dwarf_v1", "worn")
			expect(names(character) == "CharacterKitLayers,Head,Humanoid", names(character))
			expect(#world.looks == 0 and #world.kitChoices == 0, "no procedural look, no kit")
			world.select(player, "Dwarf", "figure", "robelior_dwarf_v1")
			world.advance(0)
			expect(player:GetAttribute("EldoriaLookFigure") == "robelior_dwarf_v1", "published")
			world.setRace(player, "Orc")
			world.advance(0)
			expect(character:GetAttribute("EldoriaFigure") == "robelior_orc_v1", "orc figure")
			expect(player:GetAttribute("EldoriaLookFigure") == nil, "not published for the orc")
			world.setRace(player, "Dwarf")
			world.advance(0)
			expect(character:GetAttribute("EldoriaFigure") == "robelior_dwarf_v1", "dwarf again")
			expect(player:GetAttribute("EldoriaLookFigure") == "robelior_dwarf_v1", "choice kept")
			local wears = #world.wears
			world.select(player, "Dwarf", "figure", "robelior_orc_v1")
			world.select(player, "Dwarf", "figure", "dwarf_elder_v1")
			world.select(player, "Dwarf", "kitOutfit", "elder")
			world.advance(0)
			expect(#world.wears == wears, "refused")
			expect(countNamed(character, "CharacterKitLayers") == 1, "one figure")
			checkIdle(world, character)
			local second = world.spawn(player)
			world.finish(player, second)
			expect(second:GetAttribute("EldoriaFigure") == "robelior_dwarf_v1", "respawn")
			checkIdle(world, second)
		end,
	},
	{
		name = "orc kit: worn once it is built, also by an early joiner; without it the orc keeps the ready-made figure",
		run = function(s)
			for _, mode in { "built", "failed" } do
				local world = newWorld(s, { figures = true, outfit = true })
				world.load({ "robelior_orc_v1" }) -- the figure is there first, the kit still loads
				local player = world.join()
				local character = world.spawn(player)
				world.setRace(player, "Orc")
				world.finish(player, character)
				expect(#world.wears == 0, mode .. ": waits for the kit")
				world.settle(if mode == "built" then { "kit_robelior_orc" } else {})
				local expected = if mode == "built" then "kit_robelior_orc" else "robelior_orc_v1"
				expect(character:GetAttribute("EldoriaFigure") == expected, mode .. ": worn")
				expect(#world.wears == 1 and world.wears[1] == expected, mode .. ": once")
				if mode == "built" then
					expect(world.kitChoices[1] == "first preset", "no choice: the default of the kit")
				end
				world.select(player, "Orc", "figure", "robelior_orc_v1")
				world.advance(0)
				expect(character:GetAttribute("EldoriaFigure") == expected, mode .. ": the option keeps it")
				local second = world.spawn(player)
				world.finish(player, second)
				expect(second:GetAttribute("EldoriaFigure") == expected, mode .. ": respawn")
				checkIdle(world, second)
			end
		end,
	},
	{
		name = "figure: the first built one is worn on first spawn and respawn instead of the race look",
		run = function(s)
			local world = newWorld(s, { figures = true, outfit = true })
			world.settle({ "robelior_elf_m_v1", "elf_f_moonblade_v1" })
			local player = world.join()
			for life = 1, 2 do
				local character = world.spawn(player)
				if life == 1 then
					world.setRace(player, "Elf")
				end
				world.finish(player, character)
				expect(character:GetAttribute("EldoriaFigure") == "robelior_elf_m_v1", "default figure")
				expect(character:GetAttribute("EldoriaVisualStatus") == "Approved", "approved")
				expect(character:GetAttribute("EldoriaCustomBody") == false, "no custom body")
				expect(names(character) == "CharacterKitLayers,Head,Humanoid", names(character))
				expect(character:FindFirstChild("Head"):FindFirstChild("RaceTitle"), "race title")
				expect(character:GetAttribute("EldoriaAppearanceRev") == 1, "one revision")
				expect(character.humanoid.MaxHealth == 90, "race stats")
				expect(#world.looks == 0 and #world.wears == life, "no procedural look")
				checkIdle(world, character)
			end
			expect(#world.released == 1, "the first character was released")
		end,
	},
	{
		name = "figure: a chosen one is worn at once without healing and survives respawn",
		run = function(s)
			local world = newWorld(s, { figures = true })
			world.settle({ "robelior_elf_m_v1", "elf_f_moonblade_v1" })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Elf")
			world.finish(player, character)
			character.humanoid.Health, character.humanoid.WalkSpeed = 40, 5
			world.select(player, "Elf", "figure", "elf_f_moonblade_v1")
			world.advance(0)
			expect(character:GetAttribute("EldoriaFigure") == "elf_f_moonblade_v1", "chosen")
			expect(player:GetAttribute("EldoriaLookFigure") == "elf_f_moonblade_v1", "published")
			expect(character:GetAttribute("EldoriaAppearanceRev") == 2, "revision")
			expect(countNamed(character, "CharacterKitLayers") == 1, "one kit")
			expect(character.humanoid.Health == 40 and character.humanoid.WalkSpeed == 5, "stats untouched")
			local second = world.spawn(player)
			world.finish(player, second)
			expect(second:GetAttribute("EldoriaFigure") == "elf_f_moonblade_v1", "survives respawn")
			checkIdle(world, second)
		end,
	},
	{
		name = "figure: a choice during the wait for the avatar is worn after the running apply",
		run = function(s)
			local world = newWorld(s, { figures = true })
			world.settle({ "robelior_elf_m_v1", "elf_f_moonblade_v1" })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Elf")
			eldoriaSelect(world, player, "Elf", "figure", "elf_f_moonblade_v1")
			world.finish(player, character)
			expect(character:GetAttribute("EldoriaFigure") == "elf_f_moonblade_v1", "chosen")
			expect(countNamed(character, "CharacterKitLayers") == 1, "one kit")
			checkIdle(world, character)
		end,
	},
	{
		name = "figure: assets that load late replace the look once, without healing",
		run = function(s)
			local world = newWorld(s, { figures = true })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Elf")
			world.finish(player, character)
			checkLook(character, "Elf")
			character.humanoid.Health, character.humanoid.WalkSpeed = 40, 5
			world.settle({ "elf_f_moonblade_v1" })
			expect(character:GetAttribute("EldoriaFigure") == "elf_f_moonblade_v1", "swapped")
			expect(#world.wears == 1 and #world.looks == 1, "once, no second race look")
			expect(character:GetAttribute("EldoriaAppearanceRev") == 2, "revision")
			expect(character.humanoid.Health == 40 and character.humanoid.WalkSpeed == 5, "stats untouched")
			checkIdle(world, character)
		end,
	},
	{
		name = "figure: a failed load or wear leaves today's look",
		run = function(s)
			for _, mode in ipairs({ "load", "wear" }) do
				local world = newWorld(s, { figures = true })
				world.wearFails = mode == "wear"
				local player = world.join()
				local character = world.spawn(player)
				world.setRace(player, "Elf")
				world.finish(player, character)
				checkLook(character, "Elf")
				world.settle(if mode == "wear" then { "robelior_elf_m_v1" } else {})
				checkLook(character, "Elf")
				expect(character:GetAttribute("EldoriaFigure") == nil, mode .. ": no figure")
				expect(character:GetAttribute("EldoriaVisualStatus") == "Prototype", mode .. ": status")
				expect(#world.wears == 0 and #world.timers == 0, mode .. ": done")
				expect((#world.warnings > 0) == (mode == "wear"), mode .. ": warnings")
			end
		end,
	},
	{
		name = "figure: a chosen one that is still loading is waited for, not replaced by the default",
		run = function(s)
			local world = newWorld(s, { figures = true })
			world.settle({ "robelior_elf_m_v1", "elf_f_moonblade_v1" })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Elf")
			world.finish(player, character)
			world.select(player, "Elf", "figure", "elf_f_moonblade_v1")
			world.advance(0)
			world.load({ "robelior_elf_m_v1" })
			local second = world.spawn(player)
			world.finish(player, second)
			checkLook(second, "Elf")
			world.settle({ "elf_f_moonblade_v1" })
			expect(second:GetAttribute("EldoriaFigure") == "elf_f_moonblade_v1", "chosen")
			checkIdle(world, second)
		end,
	},
	{
		name = "figure: stripping restores a failed rollback; the attribute stays only when a restore fails",
		run = function(s)
			local world = newWorld(s, { figures = true })
			world.settle({ "robelior_elf_m_v1" })
			world.wearFails, world.rollbackFails = true, true
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Elf")
			world.finish(player, character)
			expect(character:GetAttribute("EldoriaFigure") == nil, "not worn")
			world.setRace(player, "Human")
			world.advance(0)
			expect(world.worn[character] == nil, "restored without the attribute")
			expect(countNamed(character, "CharacterKitLayers") == 0, "kit gone")
			expect(#world.warnings == 1, "only the refused wear: " .. #world.warnings)

			world.wearFails = false
			world.setRace(player, "Elf")
			world.advance(0)
			world.restoreFails = true
			world.setRace(player, "Human")
			world.advance(0)
			expect(character:GetAttribute("EldoriaFigure") == "robelior_elf_m_v1", "kept")
			expect(#world.warnings == 2, "warned")
		end,
	},
	{
		name = "figure: a change to Human takes it off and draws the human look",
		run = function(s)
			local world = newWorld(s, { figures = true })
			world.settle({ "robelior_elf_m_v1" })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Elf")
			world.finish(player, character)
			world.setRace(player, "Human")
			world.advance(0)
			checkLook(character, "Human")
			expect(character:GetAttribute("EldoriaFigure") == nil, "attribute cleared")
			expect(character:FindFirstChild("Head").Transparency == 0, "body visible")
			expect(countNamed(character, "CharacterKitLayers") == 0, "kit gone")
			checkIdle(world, character)
		end,
	},
	{
		name = "figure: leaving or dying while the assets load does nothing",
		run = function(s)
			for _, mode in ipairs({ "leave", "death" }) do
				local world = newWorld(s, { figures = true })
				local player = world.join()
				local character = world.spawn(player)
				world.setRace(player, "Elf")
				world.finish(player, character)
				if mode == "leave" then
					world.leave(player)
				else
					character.humanoid.Health = 0
				end
				world.settle({ "robelior_elf_m_v1" })
				expect(#world.wears == 0 and #world.looks == 1, mode .. ": nothing applied")
				expect(character:GetAttribute("EldoriaAppearanceRev") == 1, mode .. ": revision")
				checkIdle(world, character)
			end
		end,
	},
	{
		name = "figure: another race's figure is refused; hair is only stored while a figure is worn",
		run = function(s)
			local world = newWorld(s, { figures = true })
			world.settle({ "robelior_orc_v1", "robelior_elf_m_v1" })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Elf")
			world.finish(player, character)
			local before = names(character)
			world.select(player, "Elf", "figure", "robelior_orc_v1")
			world.select(player, "Orc", "figure", "robelior_orc_v1")
			world.select(player, "Elf", "figure", "elf_f_moonblade_v1") -- not built
			expect(player:GetAttribute("EldoriaLookFigure") == nil and #world.wears == 1, "refused")
			world.select(player, "Elf", "skin", "deep")
			expect(player:GetAttribute("EldoriaLookSkin") == "deep", "stored")
			expect(names(character) == before, "not drawn: " .. names(character))
			expect(character:FindFirstChild("Head").Color == "avatar", "skin not painted")
			expect(character:GetAttribute("EldoriaAppearanceRev") == 1, "no redraw")
			checkIdle(world, character)
		end,
	},
	{
		name = "figure: a held tool's grip weld is reseated after putting it on and taking it off",
		run = function(s)
			local world = newWorld(s, { figures = true })
			world.settle({ "robelior_orc_v1" })
			local player = world.join()
			local character = world.spawn(player)
			local hand = newInstance("MeshPart", "RightHand", character)
			newInstance("Attachment", "RightGripAttachment", hand).CFrame = "avatar grip"
			local grip = newInstance("Weld", "RightGrip", hand)
			grip.C0 = "avatar grip"
			world.setRace(player, "Orc")
			world.finish(player, character)
			expect(grip.C0 == "figure grip", "on the figure grip: " .. tostring(grip.C0))
			world.setRace(player, "Human")
			world.advance(0)
			expect(grip.C0 == "avatar grip", "back: " .. tostring(grip.C0))
		end,
	},
	{
		name = "look: with a helmet the new hair stays hidden, shows without it, and the armour stays",
		run = function(s)
			local world = newWorld(s, { outfit = true })
			local visuals = s.load("src/server/EquipmentVisuals.luau", {
				Instance = {
					new = function(className: string): any
						return newInstance(className)
					end,
				},
				Vector3 = s.roblox.Vector3,
				CFrame = s.roblox.CFrame,
				Color3 = s.roblox.Color3,
				Enum = s.roblox.Enum,
			})
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Human")
			world.finish(player, character)
			local head = character:FindFirstChild("Head")
			head.Size, head.CFrame = s.roblox.Vector3.new(2, 1, 1), s.roblox.CFrame.new()
			local helm = { { slot = "head", instanceId = "1", itemId = "IronHelm" } }
			local function rebuild(worn: any)
				visuals.apply(character, worn, s.visualDefs, s.resolver)
			end
			local function hair(name: string): number
				return character:FindFirstChild(name):FindFirstChild("Handle").Transparency
			end
			rebuild(helm)
			expect(hair("Hair_Swept") == 1, "default hair hidden")
			world.select(player, "Human", "hair", "short")
			rebuild(helm) -- the engine does this on the appearance revision
			expect(hair("Hair_Short") == 1, "new hair hidden under the helmet")
			local armor = character:FindFirstChild("EldoriaArmor")
			expect(armor and armor:FindFirstChild("Armor_head"), "armour stays")
			rebuild({})
			expect(hair("Hair_Short") == 0, "visible without the helmet")
		end,
	},
	{
		name = "travelled look: stored before the race, drawn on the first dress and after a respawn",
		run = function(s)
			local world = newWorld(s, { outfit = true })
			local player = world.join()
			local character = world.spawn(player)
			world.setLook(player, "Human", { hair = "short" })
			expect(world.getLook(player) == nil, "no race yet")
			world.setRace(player, "Human")
			expect(world.getLook(player).hair == "short", "readable for the next departure")
			expect(player:GetAttribute("EldoriaLookHair") == "short", "published")
			world.finish(player, character)
			expect(countNamed(character, "Hair_Short") == 1, names(character))
			expect(countNamed(character, "Hair_Swept") == 0, "default replaced")
			expect(character:GetAttribute("EldoriaAppearanceRev") == 1, "one dress")
			local second = world.spawn(player)
			world.finish(player, second)
			expect(countNamed(second, "Hair_Short") == 1, "respawn")
			checkIdle(world, second)
		end,
	},
	{
		name = "travelled look: a late one re-dresses an active race without healing; the player's choice wins",
		run = function(s)
			local world = newWorld(s, { outfit = true })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Human")
			world.finish(player, character)
			world.select(player, "Human", "hair", "braid")
			character.humanoid.Health, character.humanoid.WalkSpeed = 40, 5
			world.setLook(player, "Human", { hair = "short", skin = "deep" })
			world.advance(0)
			expect(countNamed(character, "Hair_Braid") == 1, "own hair kept: " .. names(character))
			expect(countNamed(character, "Hair_Short") == 0, "travelled hair ignored")
			expect(player:GetAttribute("EldoriaLookSkin") == "deep", "unset slot filled")
			expect(
				character:FindFirstChild("Head").Color == s.roblox.Color3.fromRGB(104, 72, 52),
				"re-dressed"
			)
			expect(character.humanoid.Health == 40 and character.humanoid.WalkSpeed == 5, "stats untouched")
			checkIdle(world, character)
		end,
	},
	{
		name = "travelled look: another race is only stored; a departed player is ignored",
		run = function(s)
			local world = newWorld(s, { outfit = true })
			local player = world.join()
			local character = world.spawn(player)
			world.setRace(player, "Human")
			world.finish(player, character)
			local rev = character:GetAttribute("EldoriaAppearanceRev")
			world.setLook(player, "Elf", { skin = "deep" })
			world.advance(0)
			expect(character:GetAttribute("EldoriaAppearanceRev") == rev, "not re-dressed")
			expect(player:GetAttribute("EldoriaLookSkin") == nil, "not published")
			world.setRace(player, "Elf")
			world.advance(0)
			expect(player:GetAttribute("EldoriaLookSkin") == "deep", "used with that race")
			world.leave(player)
			world.setLook(player, "Human", { hair = "short" })
			local again = world.join()
			world.setRace(again, "Human")
			expect(world.getLook(again) == nil, "nothing kept")
		end,
	},
}

return cases
