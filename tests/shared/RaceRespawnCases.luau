--!strict
-- The real EldoriaRaceSystem script against fakes that reproduce the order measured in Studio: CharacterAdded,
-- clothes added, CharacterAppearanceLoaded, body colors reset, character parented. The engine itself is not run.
-- subject = { load(path, env), roblox }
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

-- options.present: a player who joined before the script ran; options.approved: races have a body description.
local function newWorld(s: any, options: any?): any
	local config: any = options or {}
	local world: any = { looks = {}, warnings = {}, now = 0, timers = {} }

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
	replicated.Eldoria = {
		RaceData = {
			Get = function(raceId: string): any
				local health = ({ Elf = 90, Orc = 150 } :: any)[raceId]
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
		LoadReadiness = { RACE_ATTRIBUTE = "EldoriaRace" },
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
		Remotes = { SelectRace = { OnServerEvent = newSignal() }, Notify = { FireClient = function() end } },
		-- Same steps as the real one: remove the avatar's clothes, recolor, yield, add procedural parts.
		CreatureFactory = {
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
				newInstance("Part", "Hair", character).Color = raceId
			end,
		},
	}
	storage.EldoriaAssets = newInstance("Folder", "EldoriaAssets", storage)
	storage.EldoriaAssets.AssetLibrary = {
		GetBody = function(raceId: string): any
			return if config.approved and raceId == "Orc" then "OrcBody" else nil
		end,
		GetOutfitTemplates = function(): any
			return {}
		end,
		ApplyOutfit = function(): any
			return { applied = {} }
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
			script = {},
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
					if className == "BindableEvent" then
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
			world.start()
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
}

return cases
