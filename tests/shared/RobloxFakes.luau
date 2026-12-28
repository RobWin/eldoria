--!strict
-- Minimal fake Roblox environment for loading REAL server modules in Lune (no Studio, no engine).
-- Lune only: these fakes model just the members the loaded modules touch, not engine semantics
-- (no replication, no physics, no property-changed signals on plain field writes, no yielding).
--
-- newSignal()                       Connect/Disconnect/Fire(...)/connectionCount()
-- newClock(start?)                  controllable clock: now, advance(dt), read() (use as os.clock)
-- newRemoteEvent()                  OnServerEvent signal; :Fire(player, ...) simulates a client send
-- newHumanoid() / newCharacter(h?) / newPlayer(name)   fake instances with attributes and signals
-- newModel(name)                    fake Model (attributes, GetPivot, destroyCount); no descendants
-- newEnvironment(clock?, absent?)   fake game/Players/RunService/Workspace/ReplicatedStorage/
--                                   CollectionService/Enum/os/typeof/task
-- node(path) / makeRequire(map, label)   `script.Parent.X` path nodes and a require that serves fakes
-- treeNode(path, absent?, children?) container node with WaitForChild/FindFirstChild (ReplicatedStorage);
--                                   `children` maps a joined child path to a concrete fake (e.g. a folder)
-- newFolder(name)                   concrete container: add/GetChildren/FindFirstChild/WaitForChild/Destroy
-- isInstance(value)                 true for the fakes above; env.typeof answers "Instance" for them
--
-- The vendor Inventory/Crafting fake in tests/run.luau and the joint fakes in
-- CharacterJointWriterCases.luau predate this module and are intentionally left unchanged (duplication
-- noted in docs/TEST-STRATEGY.md).

local RobloxFakes = {}

-- Every fake instance (humanoid, character, player, remote, folder) is registered here so the fake
-- `typeof` answers "Instance" for it, as the engine would (weak keys: no leak between cases).
local instances: { [any]: boolean } = setmetatable({} :: any, { __mode = "k" })

function RobloxFakes.isInstance(value: any): boolean
	return type(value) == "table" and instances[value] == true
end

export type Clock = { now: number, advance: (self: Clock, dt: number) -> (), read: () -> number }

function RobloxFakes.newSignal(): any
	local signal: any = { connections = {} }
	function signal.Connect(_self: any, fn: (...any) -> ()): any
		local connection: any = { Connected = true }
		function connection.Disconnect(conn: any)
			if conn.Connected then
				conn.Connected = false
				local index = table.find(signal.connections, conn)
				if index then
					table.remove(signal.connections, index)
				end
			end
		end
		connection.fn = fn
		table.insert(signal.connections, connection)
		return connection
	end
	function signal.Fire(self: any, ...: any)
		for _, connection in ipairs(table.clone(self.connections)) do
			if connection.Connected then
				connection.fn(...)
			end
		end
	end
	function signal.connectionCount(self: any): number
		return #self.connections
	end
	return signal
end

function RobloxFakes.newClock(start: number?): Clock
	local clock: any = { now = start or 1000 }
	function clock.advance(self: any, dt: number)
		self.now += dt
	end
	clock.read = function(): number
		return clock.now
	end
	return clock
end

-- Attribute store shared by every fake instance (GetAttribute/SetAttribute/GetAttributeChangedSignal).
local function withAttributes(inst: any): any
	local attributes: { [string]: any } = {}
	local changed: { [string]: any } = {}
	instances[inst] = true
	inst.attributeWrites = 0
	inst.AttributeChanged = RobloxFakes.newSignal() -- fires (key) after every SetAttribute
	function inst.GetAttribute(_self: any, key: string): any
		return attributes[key]
	end
	function inst.SetAttribute(self: any, key: string, value: any)
		self.attributeWrites += 1
		attributes[key] = value
		local signal = changed[key]
		if signal then
			signal:Fire()
		end
		self.AttributeChanged:Fire(key)
	end
	function inst.GetAttributeChangedSignal(_self: any, key: string): any
		local signal = changed[key]
		if signal == nil then
			signal = RobloxFakes.newSignal()
			changed[key] = signal
		end
		return signal
	end
	function inst.GetAttributes(_self: any): { [string]: any }
		return table.clone(attributes)
	end
	return inst
end

-- Detaches a fake instance from its fake parent folder (if any) and clears Parent, like Destroy.
local function destroy(inst: any)
	local parent = inst.Parent
	if type(parent) == "table" and type(parent.children) == "table" then
		local index = table.find(parent.children, inst)
		if index then
			table.remove(parent.children, index)
		end
	end
	inst.Parent = nil
end

function RobloxFakes.newRemoteEvent(name: string?): any
	local remote: any = {
		ClassName = "RemoteEvent",
		Name = name or "RemoteEvent",
		Parent = nil,
		OnServerEvent = RobloxFakes.newSignal(),
		sentToClients = {},
	}
	instances[remote] = true
	function remote.IsA(_self: any, class: string): boolean
		return class == "RemoteEvent" or class == "Instance"
	end
	function remote.Destroy(self: any)
		destroy(self)
	end
	function remote.Fire(self: any, player: any, ...: any)
		self.OnServerEvent:Fire(player, ...)
	end
	function remote.FireClient(self: any, player: any, ...: any)
		table.insert(self.sentToClients, { player = player, args = table.pack(...) })
	end
	return remote
end

-- Enum stand-ins: unique values compared by identity, as the engine enums are.
RobloxFakes.Enum = {
	HumanoidStateType = {
		Running = { Name = "Running" },
		Jumping = { Name = "Jumping" },
		Swimming = { Name = "Swimming" },
		Dead = { Name = "Dead" },
	},
}

function RobloxFakes.newHumanoid(): any
	local humanoid: any = withAttributes({
		ClassName = "Humanoid",
		Name = "Humanoid",
		Parent = nil,
		Health = 100,
		MaxHealth = 100,
		WalkSpeed = 16,
		JumpPower = 50,
		UseJumpPower = false,
		Jump = false,
		MoveDirection = { Magnitude = 0 },
		state = RobloxFakes.Enum.HumanoidStateType.Running,
		enabledStates = {},
		Died = RobloxFakes.newSignal(),
		Jumping = RobloxFakes.newSignal(),
		StateChanged = RobloxFakes.newSignal(),
		propertySignals = {},
	})
	function humanoid.IsA(_self: any, class: string): boolean
		return class == "Humanoid" or class == "Instance"
	end
	function humanoid.GetState(self: any): any
		return self.state
	end
	function humanoid.SetStateEnabled(self: any, state: any, enabled: boolean)
		self.enabledStates[state] = enabled
	end
	function humanoid.GetPropertyChangedSignal(self: any, property: string): any
		local signal = self.propertySignals[property]
		if signal == nil then
			signal = RobloxFakes.newSignal()
			self.propertySignals[property] = signal
		end
		return signal
	end
	-- Test helper: moving (MoveDirection magnitude 1) or standing still.
	function humanoid.setMoving(self: any, moving: boolean)
		self.MoveDirection = { Magnitude = if moving then 1 else 0 }
	end
	-- Test helper: kill (Health 0 plus Died), as the engine would.
	function humanoid.kill(self: any)
		self.Health = 0
		self.Died:Fire()
	end
	return humanoid
end

function RobloxFakes.newCharacter(humanoid: any?): any
	local character: any = withAttributes({ ClassName = "Model", Name = "Character", Parent = nil })
	character.humanoid = humanoid
	if humanoid then
		humanoid.Parent = character
	end
	function character.IsA(_self: any, class: string): boolean
		return class == "Model" or class == "Instance"
	end
	function character.FindFirstChildOfClass(self: any, class: string): any
		local h = self.humanoid
		if class == "Humanoid" and h ~= nil and h.Parent == self then
			return h
		end
		return nil
	end
	-- No yielding in Lune: WaitForChild returns what exists now (or nil, as a timeout would).
	function character.WaitForChild(self: any, name: string, _timeout: number?): any
		if name == "Humanoid" then
			return self:FindFirstChildOfClass("Humanoid")
		end
		return nil
	end
	-- Children: the Humanoid, and the HumanoidRootPart once a test sets character.root.
	function character.FindFirstChild(self: any, name: string): any
		if name == "Humanoid" then
			return self:FindFirstChildOfClass("Humanoid")
		elseif name == "HumanoidRootPart" then
			return self.root
		end
		return nil
	end
	return character
end

-- World model without descendants (e.g. a ResourceNode). Destroy detaches it and counts the calls.
function RobloxFakes.newModel(name: string?, position: any?): any
	local model: any =
		withAttributes({ ClassName = "Model", Name = name or "Model", Parent = nil, destroyCount = 0 })
	local pivot = { Position = position or { X = 0, Y = 0, Z = 0 } }
	function model.IsA(_self: any, class: string): boolean
		return class == "Model" or class == "PVInstance" or class == "Instance"
	end
	function model.GetPivot(_self: any): any
		return pivot
	end
	function model.FindFirstChild(_self: any, _name: string): any
		return nil
	end
	function model.Destroy(self: any)
		self.destroyCount += 1
		destroy(self)
	end
	return model
end

local nextUserId = 1
function RobloxFakes.newPlayer(name: string): any
	local player: any = withAttributes({ ClassName = "Player", Name = name, UserId = nextUserId })
	nextUserId += 1
	-- Parent stays nil until players:join (the fake Players service), as for a not-yet-joined player.
	function player.IsA(_self: any, class: string): boolean
		return class == "Player" or class == "Instance"
	end
	player.Character = nil
	player.CharacterAdded = RobloxFakes.newSignal()
	player.CharacterRemoving = RobloxFakes.newSignal()
	return player
end

-- `script` path node: script.Parent pops a segment, any other key pushes one (matches the run.luau vendor
-- Inventory fake). makeRequire serves fakes by the joined path and fails loudly on anything unknown.
function RobloxFakes.node(path: { string }): any
	return setmetatable({ _path = path }, {
		__index = function(_: any, key: string): any
			local nextPath = table.clone(path)
			if key == "Parent" then
				table.remove(nextPath)
			else
				table.insert(nextPath, key)
			end
			return RobloxFakes.node(nextPath)
		end,
	})
end

-- Container node (e.g. ReplicatedStorage): WaitForChild(name)/FindFirstChild(name) return a child container
-- node, or nil when the joined child path is listed in `absent` (no yielding: WaitForChild answers like a
-- timeout). Any other key is a child path node, so `require(node.a.b)` keys as "a/b" in makeRequire.
function RobloxFakes.treeNode(
	path: { string },
	absent: { [string]: boolean }?,
	children: { [string]: any }?
): any
	local missing: { [string]: boolean } = absent or {}
	local concrete: { [string]: any } = children or {}
	local function child(name: string): any
		local nextPath = table.clone(path)
		table.insert(nextPath, name)
		local key = table.concat(nextPath, "/")
		if missing[key] then
			return nil
		end
		if concrete[key] ~= nil then
			return concrete[key]
		end
		return RobloxFakes.treeNode(nextPath, missing, concrete)
	end
	local methods: { [string]: any } = {
		WaitForChild = function(_self: any, name: string, _timeout: number?): any
			return child(name)
		end,
		FindFirstChild = function(_self: any, name: string): any
			return child(name)
		end,
	}
	return setmetatable({ _path = path }, {
		__index = function(_: any, key: string): any
			if methods[key] then
				return methods[key]
			end
			local nextPath = table.clone(path)
			if key == "Parent" then
				table.remove(nextPath)
			else
				table.insert(nextPath, key)
			end
			return RobloxFakes.treeNode(nextPath, missing, concrete)
		end,
	})
end

-- Concrete fake container (e.g. SurvivorCoreRemotes): children are real fake instances with Parent links.
function RobloxFakes.newFolder(name: string): any
	local folder: any = { ClassName = "Folder", Name = name, Parent = nil, children = {} }
	instances[folder] = true
	function folder.IsA(_self: any, class: string): boolean
		return class == "Folder" or class == "Instance"
	end
	function folder.add(self: any, inst: any): any
		destroy(inst)
		inst.Parent = self
		table.insert(self.children, inst)
		return inst
	end
	function folder.GetChildren(self: any): { any }
		return table.clone(self.children)
	end
	function folder.FindFirstChild(self: any, childName: string): any
		for _, inst in ipairs(self.children) do
			if inst.Name == childName then
				return inst
			end
		end
		return nil
	end
	function folder.WaitForChild(self: any, childName: string, _timeout: number?): any
		return self:FindFirstChild(childName)
	end
	function folder.Destroy(self: any)
		destroy(self)
	end
	return folder
end

function RobloxFakes.makeRequire(map: { [string]: any }, label: string): (any) -> any
	return function(target: any): any
		local key = table.concat(target._path, "/")
		local fake = map[key]
		assert(fake ~= nil, label .. " requires an unknown module: " .. key)
		return fake
	end
end

-- A fresh fake engine world. `env` is meant to be passed (extended with script/require) as the
-- luau.load environment; `players`/`runService`/`clock` are the test-side handles.
-- `absent` (optional): ReplicatedStorage child paths that do not exist (see treeNode).
-- `children` (optional): ReplicatedStorage child paths served as concrete fakes (see treeNode).
function RobloxFakes.newEnvironment(
	clock: Clock?,
	absent: { [string]: boolean }?,
	children: { [string]: any }?
): any
	local theClock: Clock = clock or RobloxFakes.newClock()
	local playerList: { any } = {}
	local players: any = {
		PlayerAdded = RobloxFakes.newSignal(),
		PlayerRemoving = RobloxFakes.newSignal(),
	}
	function players.GetPlayers(_self: any): { any }
		return table.clone(playerList)
	end
	-- Test helpers: join, spawn a (new) character, leave.
	-- Engine lookup: the joined player whose Character is exactly this model, else nil.
	function players.GetPlayerFromCharacter(_self: any, character: any): any
		for _, player in ipairs(playerList) do
			if character ~= nil and player.Character == character then
				return player
			end
		end
		return nil
	end
	function players.join(self: any, player: any)
		player.Parent = self
		table.insert(playerList, player)
		self.PlayerAdded:Fire(player)
	end
	function players.spawn(_self: any, player: any, character: any)
		player.Character = character
		player.CharacterAdded:Fire(character)
	end
	function players.leave(self: any, player: any)
		self.PlayerRemoving:Fire(player)
		local index = table.find(playerList, player)
		if index then
			table.remove(playerList, index)
		end
		player.Parent = nil -- PlayerRemoving fires while still parented, as in the engine
	end
	local runService: any = { Heartbeat = RobloxFakes.newSignal(), server = true }
	function runService.IsServer(self: any): boolean
		return self.server
	end
	function runService.IsStudio(self: any): boolean
		return self.studio == true -- default a live server: the bow stays closed (SC-03)
	end
	function runService.IsClient(self: any): boolean
		return not self.server
	end
	-- Test helper: advance the clock by dt, then fire one Heartbeat(dt).
	function runService.step(self: any, dt: number)
		theClock:advance(dt)
		self.Heartbeat:Fire(dt)
	end
	local workspace: any = { serverTimeOffset = 5000 }
	function workspace.GetServerTimeNow(self: any): number
		return self.serverTimeOffset + theClock.now
	end
	local replicatedStorage = RobloxFakes.treeNode({}, absent, children)
	-- CollectionService stand-in: one tag set per world, empty until AddTag; tag signals never fire.
	local collectionService: any = {}
	local tagged: { [string]: { any } } = {}
	function collectionService.AddTag(_self: any, inst: any, tag: string)
		local list = tagged[tag] or {}
		tagged[tag] = list
		if not table.find(list, inst) then
			table.insert(list, inst)
		end
	end
	function collectionService.GetTagged(_self: any, tag: string): { any }
		return table.clone(tagged[tag] or {})
	end
	function collectionService.HasTag(_self: any, inst: any, tag: string): boolean
		return table.find(tagged[tag] or {}, inst) ~= nil
	end
	function collectionService.GetInstanceAddedSignal(_self: any, _tag: string): any
		return RobloxFakes.newSignal()
	end
	local serverStorage = withAttributes({ ClassName = "ServerStorage", Name = "ServerStorage" })
	-- Instance.new for bridges only: plain tables, found in ServerStorage by name once their Parent is set.
	local created: { any } = {}
	function serverStorage.FindFirstChild(self: any, name: string): any
		for _, inst in ipairs(created) do
			if inst.Parent == self and inst.Name == name then
				return inst
			end
		end
		return nil
	end
	local instance = {
		new = function(className: string): any
			assert(className == "BindableFunction", "fake Instance.new knows no " .. className)
			local inst: any = { ClassName = className, Name = className }
			table.insert(created, inst)
			return inst
		end,
	}
	local services: { [string]: any } = {
		Players = players,
		RunService = runService,
		Workspace = workspace,
		ReplicatedStorage = replicatedStorage,
		CollectionService = collectionService,
		ServerStorage = serverStorage,
		HttpService = {
			GenerateGUID = function(): string
				return "00000000-1111-2222-3333-444444444444"
			end,
		},
	}
	local game: any = {}
	function game.GetService(_self: any, name: string): any
		local service = services[name]
		assert(service ~= nil, "fake game has no service " .. name)
		return service
	end
	local deferred: { () -> () } = {}
	local task: any = {
		spawn = function(fn: (...any) -> (), ...: any)
			fn(...)
		end,
		defer = function(fn: () -> ())
			table.insert(deferred, fn)
		end,
		wait = function(): number
			error("task.wait would yield; fakes do not yield")
		end,
		deferred = deferred,
	}
	local env: any = {
		game = game,
		workspace = workspace,
		Enum = RobloxFakes.Enum,
		Instance = instance,
		task = task,
		typeof = function(value: any): string
			if RobloxFakes.isInstance(value) then
				return "Instance"
			end
			return typeof(value)
		end,
		os = { clock = theClock.read, time = os.time, date = os.date },
	}
	return {
		env = env,
		players = players,
		runService = runService,
		workspace = workspace,
		collectionService = collectionService,
		serverStorage = serverStorage,
		clock = theClock,
	}
end

return RobloxFakes
