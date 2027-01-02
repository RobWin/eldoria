--!strict
-- Runs the REAL src/client/EldoriaBow.client.luau and EldoriaCombat.client.luau with the real CharacterJointWriter and
-- pose modules in a small fake client world (fake Instances, signals, input, remotes and clock; Lune's Roblox datatypes).
-- Not engine semantics: signals fire at once, nothing replicates, the camera is a fixed value.
-- subject = { roblox, load(path, environment), fakes = RobloxFakes, modules = { [name] = real shared module }, read }
type Case = { name: string, run: (any) -> () }

local BOW = "src/client/EldoriaBow.client.luau"
local COMBAT = "src/client/EldoriaCombat.client.luau"
local ARROW_VIEW = "src/client/BowArrowView.luau"
local SHOT_LEAD = "src/client/ShotLead.luau"
local STRING_VIEW = "src/client/BowStringView.luau"
local BOW_AMMO = "src/client/BowAmmo.luau"
local THROW = "src/client/EldoriaSpearThrow.client.luau"
local SPEAR_VIEW = "src/client/SpearFlightView.luau"
local THROW_POSE_VIEW = "src/client/ThrowPoseView.luau"
local WEAPON_CACHE = "src/client/WeaponVisualCache.luau"
local SPELL_CAST = "src/client/EldoriaSpellCast.client.luau"

local InputFakes = require("./InputFakes") :: any
local blockBody = (require("./MovementPoseCases") :: any).kit.measured

local function eq(actual: any, expected: any, label: string)
	assert(
		actual == expected,
		string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
	)
end

local function newWorld(s: any): any
	local roblox = s.roblox
	local Vector3, CFrame, Enum = roblox.Vector3, roblox.CFrame, roblox.Enum
	local clock = s.fakes.newClock(100)
	local signal = s.fakes.newSignal
	local world: any = { clock = clock, sent = {}, waits = {}, created = {}, casts = {}, delayed = {} }

	local function instance(className: string, name: string): any
		local children: { any } = {}
		local attributes: { [string]: any } = {}
		local signals: { [string]: any } = {}
		local data: any = { ClassName = className, Name = name }
		local inst: any = {}
		for _, event in ipairs({
			"ChildAdded",
			"ChildRemoved",
			"AncestryChanged",
			"Died",
			"Activated",
			"InputBegan",
			"InputEnded",
			"Unequipped",
			"Destroying",
			"OnClientEvent",
		}) do
			data[event] = signal()
		end
		data.children = children
		function data.IsA(_: any, class: string): boolean
			return class == className
				or (class == "BasePart" and className == "Part")
				or (class == "GuiObject" and className == "Frame")
		end
		function data.IsDescendantOf(_: any, ancestor: any): boolean
			local above = data.Parent
			while above and above ~= ancestor do
				above = above.Parent
			end
			return above ~= nil
		end
		function data.FindFirstChild(_: any, childName: string): any
			for _, child in ipairs(children) do
				if child.Name == childName then
					return child
				end
			end
			return nil
		end
		function data.WaitForChild(self: any, childName: string): any
			table.insert(world.waits, childName)
			local child = self:FindFirstChild(childName)
			assert(child, "would wait for " .. childName)
			return child
		end
		function data.FindFirstChildOfClass(_: any, class: string): any
			for _, child in ipairs(children) do
				if child.ClassName == class then
					return child
				end
			end
			return nil
		end
		function data.GetChildren(): { any }
			return table.clone(children)
		end
		function data.GetDescendants(): { any }
			local out = {}
			for _, child in ipairs(children) do
				table.insert(out, child)
				for _, below in ipairs(child:GetDescendants()) do
					table.insert(out, below)
				end
			end
			return out
		end
		function data.GetAttribute(_: any, key: string): any
			return attributes[key]
		end
		function data.GetAttributeChangedSignal(_: any, key: string): any
			signals[key] = signals[key] or signal()
			return signals[key]
		end
		local changed: { [string]: any } = {}
		function data.GetPropertyChangedSignal(_: any, key: string): any
			changed[key] = changed[key] or signal()
			return changed[key]
		end
		function data.SetAttribute(self: any, key: string, value: any)
			attributes[key] = value
			self:GetAttributeChangedSignal(key):Fire()
		end
		function data.Clone(_: any): any
			local copy = instance(className, data.Name)
			for key, value in pairs(data) do
				if key ~= "children" and key ~= "Parent" and type(value) ~= "function" and not copy[key] then
					copy[key] = value
				end
			end
			for key, value in pairs(attributes) do
				copy:SetAttribute(key, value)
			end
			for _, child in ipairs(children) do
				child:Clone().Parent = copy
			end
			return copy
		end
		function data.Destroy(self: any)
			data.destroyed = true
			self.Parent = nil
		end
		function data.FireServer(_: any, ...: any)
			table.insert(world.sent, { name = data.Name, args = table.pack(...) })
		end
		return setmetatable(inst, {
			__index = data,
			__newindex = function(_: any, key: string, value: any)
				local old = data.Parent
				local differs = data[key] ~= value
				data[key] = value
				if differs and changed[key] then
					changed[key]:Fire()
				end
				if key ~= "Parent" or old == value then
					return
				end
				if old then
					table.remove(old.children, table.find(old.children, inst) :: number)
					old.ChildRemoved:Fire(inst)
				end
				if value then
					table.insert(value.children, inst)
					value.ChildAdded:Fire(inst)
				end
				data.AncestryChanged:Fire(inst, value)
			end,
		})
	end
	world.instance = instance

	local workspace = instance("Workspace", "Workspace")
	workspace.CurrentCamera = {
		CFrame = CFrame.new(2, 5, 12),
		ViewportSize = { X = 800, Y = 600 },
		ViewportPointToRay = function(_: any, x: number, y: number): any
			eq(x, 400, "screen centre x")
			eq(y, 300, "screen centre y")
			return { Origin = Vector3.new(2, 5, 12), Direction = Vector3.new(0, 0, -1) }
		end,
	}
	function workspace.Raycast(_: any, from: any, span: any, params: any): any
		table.insert(world.casts, { from = from, span = span, exclude = params.FilterDescendantsInstances })
		return world.hit
	end
	function workspace.GetServerTimeNow(): number
		return clock.now + 5000
	end
	world.workspace = workspace

	-- A character with the joints of the real part list, a root, an Animator and optional extras.
	function world.newCharacter(position: any): any
		local character = instance("Model", "Character")
		local root = instance("Part", "HumanoidRootPart")
		root.Position = position or Vector3.new(0, 3, 0)
		root.Parent = character
		local humanoid = instance("Humanoid", "Humanoid")
		humanoid.Health = 100
		humanoid.CameraOffset = Vector3.zero
		humanoid.MoveDirection = Vector3.zero
		humanoid.Parent = character
		local animator = instance("Animator", "Animator")
		animator.EvaluationThrottled = false
		animator.Parent = humanoid
		local body = blockBody(CFrame, 1)
		for _, entry in ipairs(s.modules.MovementPose.PARTS) do
			local part = instance("Part", entry.key)
			local size = body[entry.key]
			part.Size = Vector3.new(size.width, size.height, size.depth)
			part.Parent = character
			local joint = instance("Motor6D", entry.joint)
			joint.Part1 = part
			joint.Transform = CFrame.identity
			joint.C0, joint.C1 = size.c0, size.c1
			joint.Parent = part
		end
		character.Parent = workspace
		return character
	end
	function world.newTool(itemId: string): any
		local tool = instance("Tool", itemId)
		tool:SetAttribute("_ItemId", itemId)
		return tool
	end
	function world.newPlayer(name: string): any
		local player = instance("Player", name)
		player.CharacterAdded, player.CharacterRemoving = signal(), signal()
		return player
	end
	function world.spawn(player: any, position: any): any
		local character = world.newCharacter(position)
		player.Character = character
		player.CharacterAdded:Fire(character)
		return character
	end

	local localPlayer = world.newPlayer("Me")
	instance("PlayerGui", "PlayerGui").Parent = localPlayer
	world.player = localPlayer
	local list = { localPlayer }
	local players = {
		LocalPlayer = localPlayer,
		PlayerAdded = signal(),
		PlayerRemoving = signal(),
		GetPlayers = function(): { any }
			return table.clone(list)
		end,
		GetPlayerFromCharacter = function(_: any, character: any): any
			for _, player in ipairs(list) do
				if player.Character == character then
					return player
				end
			end
			return nil
		end,
	}
	world.players = players
	function world.join(name: string, position: any): (any, any)
		local other = world.newPlayer(name)
		table.insert(list, other)
		players.PlayerAdded:Fire(other)
		return other, world.spawn(other, position)
	end

	local storage = instance("ReplicatedStorage", "ReplicatedStorage")
	world.storage = storage
	local eldoria = instance("Folder", "Eldoria")
	local moduleOf: { [any]: any } = {}
	for name, module in pairs(s.modules) do
		local node = instance("ModuleScript", name)
		moduleOf[node] = module
		node.Parent = eldoria
		eldoria[name] = node
	end
	local gameRemotes = instance("Folder", "Remotes")
	local syncRemote = instance("RemoteEvent", "SyncInventory")
	syncRemote.Parent = gameRemotes
	gameRemotes.Parent = eldoria
	world.gameRemotes = gameRemotes
	-- The projection of the server: itemId -> count, items at 0 are absent.
	-- EldoriaClient's first listener feeds BowAmmo with the payload; a world without the remote has no such listener.
	function world.sync(inventory: any)
		syncRemote.OnClientEvent:Fire(inventory)
		if gameRemotes.Parent ~= nil then
			world.ammo.set(inventory)
		end
	end
	eldoria.Parent = storage
	storage.Eldoria = eldoria
	function world.addRemotes(names: { string }): any
		local folder = storage:FindFirstChild("SurvivorCoreRemotes")
		if not folder then
			folder = instance("Folder", "SurvivorCoreRemotes")
			folder.Parent = storage
		end
		for _, name in ipairs(names) do
			instance("RemoteEvent", name).Parent = folder
		end
		return folder
	end

	local input: any = { MouseEnabled = true, alt = false, textBox = nil }
	for _, event in ipairs({
		"InputBegan",
		"InputEnded",
		"InputChanged",
		"WindowFocusReleased",
		"WindowFocused",
		"TextBoxFocused",
	}) do
		input[event] = signal()
	end
	input.keys = {} -- [KeyCode] = true: the keys held now, besides Alt
	function input.IsKeyDown(_: any, key: any): boolean
		if key == Enum.KeyCode.LeftAlt then
			return input.alt
		end
		return input.keys[key] == true
	end
	function input.GetFocusedTextBox(): any
		return input.textBox
	end
	world.mouse = { X = 0, Y = 0 } -- what GetMouseDelta reports in every frame
	function input.GetMouseDelta(): any
		return world.mouse
	end
	world.input = input
	world.panels = {}
	local runService =
		{ Heartbeat = signal(), PreSimulation = signal(), RenderStepped = signal(), PreRender = signal() }
	world.runService = runService
	local services: any = {
		Players = players,
		ReplicatedStorage = storage,
		RunService = runService,
		UserInputService = input,
		Workspace = workspace,
		CollectionService = {
			GetTagged = function(): { any }
				return world.panels
			end,
		},
	}
	local scripts = instance("Folder", "PlayerScripts")
	local environment: any = {
		game = {
			GetService = function(_: any, name: string): any
				return assert(services[name], "no fake service " .. name)
			end,
		},
		workspace = workspace,
		script = { Parent = scripts },
		os = { clock = clock.read },
		task = {
			delay = function(seconds: number, fn: () -> ())
				table.insert(world.delayed, { at = clock.now + seconds, fn = fn })
			end,
		},
		Enum = Enum,
		Vector3 = Vector3,
		Vector2 = roblox.Vector2,
		UDim2 = roblox.UDim2,
		Color3 = roblox.Color3,
		CFrame = CFrame,
		ColorSequence = roblox.ColorSequence,
		NumberSequence = roblox.NumberSequence,
		RaycastParams = {
			new = function(): any
				return {}
			end,
		},
		Instance = {
			new = function(className: string): any
				local inst = instance(className, className)
				table.insert(world.created, inst)
				return inst
			end,
		},
		warn = function() end,
		print = function() end,
	}
	environment.require = function(node: any): any
		return assert(moduleOf[node], "unknown module")
	end
	world.services, world.environment = services, environment -- other case files may add what their scripts need
	local writerNode = instance("ModuleScript", "CharacterJointWriter")
	moduleOf[writerNode] = s.load("src/client/CharacterJointWriter.luau", environment)
	writerNode.Parent = scripts
	local soundNode = instance("ModuleScript", "SoundHub")
	moduleOf[soundNode] = s.load("src/client/SoundHub.luau", environment)
	soundNode.Parent = scripts
	world.sounds = {}
	moduleOf[soundNode].install({
		play = function(_: any, cueId: string, position: any, range: number?): boolean
			table.insert(world.sounds, { cue = cueId, position = position, range = range })
			return true
		end,
	})
	local leadNode = instance("ModuleScript", "ShotLead")
	moduleOf[leadNode] = s.load(SHOT_LEAD, environment)
	leadNode.Parent = scripts
	world.shotLead = moduleOf[leadNode]
	local ammoNode = instance("ModuleScript", "BowAmmo")
	moduleOf[ammoNode] = s.load(BOW_AMMO, environment)
	ammoNode.Parent = scripts
	world.ammo = moduleOf[ammoNode]
	world.notes = {} -- Loc keys of the HUD notes the bow asked EldoriaClient for
	world.ammo.install(function(key: string)
		table.insert(world.notes, key)
	end)
	local viewNode = instance("ModuleScript", "BowArrowView")
	moduleOf[viewNode] = s.load(ARROW_VIEW, environment)
	viewNode.Parent = scripts
	world.view = moduleOf[viewNode]
	local stringViewNode = instance("ModuleScript", "BowStringView")
	moduleOf[stringViewNode] = s.load(STRING_VIEW, environment)
	stringViewNode.Parent = scripts
	local spearViewNode = instance("ModuleScript", "SpearFlightView")
	moduleOf[spearViewNode] = s.load(SPEAR_VIEW, environment)
	spearViewNode.Parent = scripts
	world.spearView = moduleOf[spearViewNode]
	local throwPoseNode = instance("ModuleScript", "ThrowPoseView")
	moduleOf[throwPoseNode] = s.load(THROW_POSE_VIEW, environment)
	throwPoseNode.Parent = scripts
	local cacheNode = instance("ModuleScript", "WeaponVisualCache")
	moduleOf[cacheNode] = s.load(WEAPON_CACHE, environment)
	cacheNode.Parent = scripts
	world.weaponCache = moduleOf[cacheNode]
	-- The real input layer; world.controls plays the keys and the gamepad (InputFakes).
	world.controls = InputFakes.install({
		load = s.load,
		newSignal = signal,
		enum = Enum,
		modules = s.modules,
		input = input,
		collection = services.CollectionService,
	})
	local inputNode = instance("ModuleScript", "EldoriaInput")
	moduleOf[inputNode] = world.controls.module
	inputNode.Parent = scripts
	world.moduleOf, world.scripts = moduleOf, scripts
	if s.modules.SpellCastRules then
		local manaNode = instance("ModuleScript", "ManaHud")
		moduleOf[manaNode] = s.load("src/client/ManaHud.luau", environment)
		manaNode.Parent = scripts
		world.mana = moduleOf[manaNode]
	end
	world.waits = {} -- loading the modules above is not part of the scripts under test

	function world.run(path: string)
		s.load(path, environment)
	end
	function world.loadScript(name: string, path: string): any
		local node = instance("ModuleScript", name)
		moduleOf[node] = s.load(path, environment)
		node.Parent = scripts
		return moduleOf[node]
	end
	-- One rendered frame: clock, timers, input watch, joint writers, late placement.
	function world.frame(seconds: number?)
		clock:advance(seconds or 1 / 60)
		for index = #world.delayed, 1, -1 do
			if world.delayed[index].at <= clock.now then
				local timer: any = table.remove(world.delayed, index)
				timer.fn()
			end
		end
		runService.RenderStepped:Fire(0)
		runService.Heartbeat:Fire(0)
		runService.PreSimulation:Fire(0)
		runService.PreRender:Fire(0) -- of the next frame: the first one that shows what PreSimulation wrote
	end
	function world.button(down: boolean, processed: boolean?)
		local event = if down then input.InputBegan else input.InputEnded
		event:Fire({ UserInputType = Enum.UserInputType.MouseButton1 }, processed == true)
	end
	function world.state(state: string, reason: string?)
		storage
			:FindFirstChild("SurvivorCoreRemotes")
			:FindFirstChild("BowState").OnClientEvent
			:Fire({ state = state, reason = reason })
	end
	-- Names of everything sent since the last call; a BowRelease without a target is "abort".
	function world.take(): string
		local names = {}
		for _, call in ipairs(world.sent) do
			local name = call.name
			if name == "BowRelease" then
				name = if call.args[1] == nil then "abort" else "fire"
			end
			table.insert(names, name)
		end
		world.lastSent = world.sent[#world.sent]
		world.sent = {}
		return table.concat(names, " ")
	end
	-- True while a joint of the draw is turned away from the Animator pose.
	function world.posed(character: any): boolean
		return character:FindFirstChild("LeftUpperArm"):FindFirstChild("LeftShoulder").Transform
			~= CFrame.identity
	end
	function world.reticle(): any
		return localPlayer:FindFirstChild("PlayerGui"):FindFirstChild("EldoriaBowReticle")
	end
	return world
end

local SPEAR_REMOTES = { "SpearThrow", "SpearShot", "CombatResult" }
local BOW_REMOTES = { "BowDraw", "BowRelease", "BowState", "BowShot" }

-- World with the running spear client, a living own character and the given item in hand; withMelee: also the real melee
-- client and MeleeAnimator.
local function throwing(s: any, itemId: string, withMelee: boolean?): (any, any, any)
	local world = newWorld(s)
	local folder = world.addRemotes(SPEAR_REMOTES)
	world.player.UserId = 1
	world.players.GetPlayerByUserId = function(_: any, userId: number): any
		for _, player in ipairs(world.players.GetPlayers()) do
			if player.UserId == userId then
				return player
			end
		end
		return nil
	end
	if withMelee then
		world.addRemotes({ "CombatSwing" })
		world.loadScript("ShieldWatch", "src/client/ShieldWatch.luau")
		world.loadScript("MeleeAnimator", "src/client/MeleeAnimator.luau")
		world.run(COMBAT)
	end
	world.run(THROW)
	-- Past the release (0.2 s).
	function world.wind()
		world.frame(0.1)
		world.frame(0.11)
	end
	function world.answer(payload: any)
		folder:FindFirstChild("CombatResult").OnClientEvent:Fire(payload)
	end
	-- A SpearShot along -Z from (0, 5, 0), 45 studs long.
	function world.thrown(userId: any)
		local V = s.roblox.Vector3
		folder:FindFirstChild("SpearShot").OnClientEvent:Fire({
			path = { V.new(0, 5, 0), V.new(0, 5, -45) },
			speed = 90,
			itemId = "SpearHuman",
			userId = userId,
		})
	end
	function world.joints(who: any): { [string]: any }
		local out = {}
		for _, entry in ipairs(s.modules.MovementPose.PARTS) do
			local joint = who:FindFirstChild(entry.key):FindFirstChild(entry.joint)
			out[entry.key] = joint and joint.Transform
		end
		return out
	end
	function world.atRest(who: any): boolean
		for _, transform in pairs(world.joints(who)) do
			if transform ~= s.roblox.CFrame.identity then
				return false
			end
		end
		return true
	end
	local character = world.spawn(world.player)
	character:FindFirstChild("RightHand").Position = s.roblox.Vector3.new(1.5, 3, -1)
	local tool = world.newTool(itemId)
	-- Not named Handle: the melee trail would measure it.
	local shaft = world.instance("Part", "Shaft")
	shaft.Parent = tool
	world.instance("Part", "Head").Parent = shaft -- nested, as a welded mesh may be
	tool.Parent = character
	function world.key(name: string?)
		world.controls.tap(name or "X")
	end
	-- True when the spear is invisible on this client; its two parts are always alike.
	function world.hidden(which: any): boolean
		local count, hidden = 0, 0
		for _, part in ipairs(which:GetDescendants()) do
			if part:IsA("BasePart") then
				count += 1
				hidden += if part.LocalTransparencyModifier == 1 then 1 else 0
			end
		end
		assert(count == 2 and (hidden == 0 or hidden == count), "the whole spear or nothing")
		return hidden == count
	end
	function world.dot(): boolean
		return world.player:FindFirstChild("PlayerGui"):FindFirstChild("EldoriaSpearDot").Enabled
	end
	return world, character, tool
end

-- An own throw released at root (0, 3, 0) and hand (1.5, 4.5, -1); the body then moves on for `latency` seconds and the
-- SpearShot with `path` arrives. Returns the world, middle() of the flying spear (nil when it is gone) and the hand.
local function movingThrow(s: any, velocity: any, latency: number, path: { any }): (any, () -> any, any)
	local V = s.roblox.Vector3
	local world, character = throwing(s, "SpearHuman")
	local hand, root = character:FindFirstChild("RightHand"), character:FindFirstChild("HumanoidRootPart")
	root.Position, hand.Position = V.new(0, 3, 0), V.new(1.5, 4.5, -1)
	world.key()
	world.wind()
	eq(world.take(), "SpearThrow", "sent")
	root.Position += velocity * latency
	hand.Position += velocity * latency
	world.frame(latency)
	world.storage:FindFirstChild("SurvivorCoreRemotes"):FindFirstChild("SpearShot").OnClientEvent:Fire({
		path = path,
		speed = 90,
		itemId = "SpearHuman",
		userId = 1,
	})
	local spec = s.modules.WeaponDefs.prototypeParts(s.modules.WeaponDefs.byId.SpearHuman)[1]
	return world,
		function(): any
			local model = world.workspace:FindFirstChild("EldoriaSpearShot")
			return model and (model:GetChildren()[1].CFrame * s.roblox.CFrame.new(0, 0, -spec.z)).Position
		end,
		hand
end

-- World with the running spell cast client (real MeleeAnimator and joint writer, recording effect modules), a floor at
-- y = 0 and the Elder Staff in hand.
local function casting(s: any, withRemotes: boolean?): (any, any, any)
	local world = newWorld(s)
	local Vector3 = s.roblox.Vector3
	world.effects = {}
	local tip = Vector3.new(0, 6, -1)
	local function addScript(name: string, module: any)
		local node = world.instance("ModuleScript", name)
		world.moduleOf[node] = module
		node.Parent = world.scripts
	end
	addScript("SpellFxCore", {
		tipPosition = function(): any
			return tip
		end,
	})
	world.preloaded = {}
	addScript("SpellFxTextures", {
		preload = function(ids: { string })
			for _, id in ipairs(ids) do
				table.insert(world.preloaded, id)
			end
		end,
	})
	addScript("SpellFxSpells", {
		playSpell = function(id: string, context: any)
			table.insert(world.effects, { id = id, context = context })
		end,
	})
	world.loadScript("ShieldWatch", "src/client/ShieldWatch.luau")
	world.loadScript("MeleeAnimator", "src/client/MeleeAnimator.luau")
	world.player.UserId = 1
	world.players.GetPlayerByUserId = function(_: any, userId: number): any
		for _, player in ipairs(world.players.GetPlayers()) do
			if player.UserId == userId then
				return player
			end
		end
		return nil
	end
	-- Downward rays hit the floor, all others world.hit.
	world.workspace.Raycast = function(_: any, from: any, span: any): any
		if span.Y < 0 and span.X == 0 and span.Z == 0 then
			if world.noFloor or from.Y + span.Y > 0 then
				return nil
			end
			local floor = world.instance("Part", "Floor")
			floor.FindFirstAncestorWhichIsA = function() end
			return { Position = Vector3.new(from.X, 0, from.Z), Instance = floor }
		end
		return world.hit
	end
	function world.addSpellRemotes()
		local folder = world.instance("Folder", "EldoriaSpellCast")
		world.instance("RemoteEvent", "Cast").Parent = folder
		world.shown = world.instance("RemoteEvent", "Shown")
		world.shown.Parent = folder
		folder.Parent = world.storage
	end
	if withRemotes ~= false then
		world.addSpellRemotes()
	end
	world.run(SPELL_CAST)
	local nameGui = world.player:FindFirstChild("PlayerGui"):FindFirstChild("EldoriaSpellName")
	if nameGui then
		nameGui.AbsoluteSize = { X = 844, Y = 390 }
	end
	local function dress(character: any): any
		character:FindFirstChild("HumanoidRootPart").AssemblyLinearVelocity = Vector3.zero
		local tool = world.newTool("ElderStaff")
		world.instance("Part", "Blade").Parent = tool
		world.instance("Trail", "EldoriaMeleeTrail").Parent = tool:FindFirstChild("Blade")
		tool.Parent = character
		return tool
	end
	world.dress = dress
	local character = world.spawn(world.player)
	world.key = world.controls.tap
	function world.show(userId: number, spellId: string?, aim: any?)
		world.shown.OnClientEvent:Fire({
			userId = userId,
			spellId = spellId or "ember_lance",
			aim = aim or Vector3.new(0, 1, -30),
			seed = 9,
		})
	end
	function world.casts(who: any): boolean
		return who:FindFirstChild("RightUpperArm"):FindFirstChild("RightShoulder").Transform
			~= s.roblox.CFrame.identity
	end
	function world.frames(count: number)
		for _ = 1, count do
			world.frame()
		end
	end
	return world, character, dress(character)
end

-- World with the running client, a living own character and the given item in hand.
local function equipped(s: any, itemId: string): (any, any, any)
	local world = newWorld(s)
	world.addRemotes(BOW_REMOTES)
	world.run(BOW)
	local character = world.spawn(world.player)
	local tool = world.newTool(itemId)
	tool.Parent = character
	return world, character, tool
end

local function drawing(s: any): (any, any, any)
	local world, character, tool = equipped(s, "Shortbow")
	world.button(true)
	world.state("drawing")
	for _ = 1, 30 do
		world.frame()
	end
	eq(world.take(), "BowDraw", "setup: one BowDraw")
	assert(world.posed(character), "setup: the draw is shown")
	return world, character, tool
end

-- How far above the Handle centre the arrow lies on this body.
local function liftOf(s: any, character: any): number
	return s.modules.BowIK.arrowHeight(character:FindFirstChild("RightHand").Size)
end

-- Gives a bow Tool its Handle and String and the body its left grip: what the drawn string needs.
local function stringed(s: any, world: any, character: any, tool: any)
	local handle, rest = world.instance("Part", "Handle"), world.instance("Part", "String")
	handle.Position = s.roblox.Vector3.new(0, 4, -3)
	handle.CFrame = s.roblox.CFrame.new(0, 4, -3)
	tool.Grip = s.roblox.CFrame.new(0, 0, 0.2)
	rest.Size = s.roblox.Vector3.new(0.05, 3.9, 0.05) -- String of RangedWeaponParts.byType.bow
	rest.CFrame = handle.CFrame * s.roblox.CFrame.new(0, 0, 0.45)
	rest.Color = s.roblox.Color3.fromRGB(236, 228, 205)
	rest.Material, rest.MaterialVariant = s.roblox.Enum.Material.Fabric, "Twine"
	rest.Reflectance, rest.CastShadow = 0.05, true
	rest.Transparency = 0.1
	handle.Parent, rest.Parent = tool, tool
	local hand = character:FindFirstChild("LeftHand")
	if not hand:FindFirstChild("LeftGripAttachment") then
		local turned = s.roblox.CFrame.new(0, -0.15, 0)
			* s.roblox.CFrame.fromEulerAnglesYXZ(math.rad(-90), 0, 0)
		local grip = world.instance("Attachment", "LeftGripAttachment")
		grip.WorldPosition = s.roblox.Vector3.new(0, 4 + liftOf(s, character), -1)
		grip.CFrame = turned
		grip.Parent = hand
		local right = world.instance("Attachment", "RightGripAttachment")
		right.CFrame = turned
		right.Parent = character:FindFirstChild("RightHand")
	end
end

-- Whether the static string of this Tool is replaced by the drawn one.
local function strung(tool: any): boolean
	local transparency = tool:FindFirstChild("String").Transparency
	assert(transparency == 1 or transparency == 0.1, "the static string has its own transparency back")
	return transparency == 1
end

-- Nocked arrows in the Workspace; every one has the two halves of its string with it. bare: strings without an arrow.
local function arrows(world: any, bare: number?): number
	local count, halves = 0, 0
	for _, child in ipairs(world.workspace:GetChildren()) do
		count += if child.Name == "EldoriaNockedArrow" then 1 else 0
		halves += if child.Name == "EldoriaBowString" then 1 else 0
	end
	eq(halves, (count + (bare or 0)) * 2, "two string halves per arrow")
	return count
end

-- Own archer with a complete bow, `seconds` into the 1 s draw.
local function stringing(s: any, seconds: number): (any, any, any)
	local world, character, tool = equipped(s, "Shortbow")
	stringed(s, world, character, tool)
	world.button(true)
	world.state("drawing")
	world.frame(seconds)
	return world, character, tool
end

local function settle(world: any)
	for _ = 1, 60 do
		world.frame()
	end
end

-- Arrows in flight, oldest first.
local function inFlight(world: any): { any }
	local out = {}
	for _, child in ipairs(world.workspace:GetChildren()) do
		if child.Name == "EldoriaBowShot" then
			table.insert(out, child)
		end
	end
	return out
end

local function sendShot(world: any, path: { any }, speed: number)
	world.storage
		:FindFirstChild("SurvivorCoreRemotes")
		:FindFirstChild("BowShot").OnClientEvent
		:Fire({ path = path, speed = speed })
end

-- Own archer (root at (0, 3, 0)) that released after `seconds` of the 1 s draw at a wall 100 studs ahead.
local function released(s: any, seconds: number): (any, any, any)
	local world, character, tool = stringing(s, seconds)
	world.hit = { Position = s.roblox.Vector3.new(0, 4.5, -100) }
	world.button(false)
	return world, character, tool
end

local function close(actual: any, expected: any, label: string)
	assert(
		(actual - expected).Magnitude < 1e-2,
		string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual))
	)
end

local cases: { Case } = {
	{
		name = "bow client: inert without the remotes (no wait, no input, no gui) and started by the last one",
		run = function(s)
			local world = newWorld(s)
			world.run(BOW)
			local folder =
				world.addRemotes({ "CombatSwing", "CombatResult", "BowDraw", "BowRelease", "BowState" })
			eq(#world.waits, 0, "nothing is waited for")
			eq(#world.created, 0, "no gui")
			eq(world.input.InputBegan:connectionCount(), 0, "no input")
			eq(world.players.PlayerAdded:connectionCount(), 0, "no players")
			eq(folder.ChildAdded:connectionCount(), 1, "one listener")
			eq(world.storage.ChildAdded:connectionCount(), 0, "folder listener done")
			world.addRemotes({ "BowShot" })
			-- two listeners: the bow and the input layer it starts (the owner of ButtonY)
			eq(world.input.InputBegan:connectionCount(), 2, "started")
			eq(folder.ChildAdded:connectionCount(), 0, "listener done")
			world.addRemotes({ "BowShot" })
			eq(world.input.InputBegan:connectionCount(), 2, "started once")
			for missing = 1, #BOW_REMOTES do
				local three = table.clone(BOW_REMOTES)
				local name = BOW_REMOTES[missing]
				table.remove(three, missing)
				local partial = newWorld(s)
				partial.addRemotes(three)
				partial.run(BOW)
				eq(partial.input.InputBegan:connectionCount(), 0, "three of four does not start: no " .. name)
				eq(#partial.waits, 0, "nothing is waited for without " .. name)
			end
			-- the remotes are already there when the script starts
			local late = newWorld(s)
			late.addRemotes(BOW_REMOTES)
			late.run(BOW)
			eq(late.input.InputBegan:connectionCount(), 2, "started at once")
			eq(
				late.storage:FindFirstChild("SurvivorCoreRemotes").ChildAdded:connectionCount(),
				0,
				"no listener"
			)
		end,
	},
	{
		name = "bow client: draw, pose on the ack only, one shot at the ray point, pose handed back",
		run = function(s)
			local V = s.roblox.Vector3
			local world, character = equipped(s, "Shortbow")
			world.button(true)
			world.frame(0.1)
			eq(world.take(), "BowDraw", "press")
			eq(world.posed(character), false, "nothing shown before the ack")
			world.state("drawing")
			world.frame(0.5)
			assert(world.posed(character), "drawing")
			eq(world.runService.PreSimulation:connectionCount(), 1, "one writer drives it")
			world.button(false)
			eq(world.take(), "fire", "release")
			local target = world.lastSent.args[1]
			assert((target - V.new(2, 5, -300)).Magnitude < 1e-2, "maximum range from the character on")
			assert((world.casts[1].from - V.new(2, 5, 0)).Magnitude < 1e-3, "starts at the character")
			eq(world.casts[1].exclude[1], character, "own character excluded")
			world.state("fired")
			settle(world)
			eq(world.posed(character), false, "back to the Animator")
			eq(world.runService.PreSimulation:connectionCount(), 0, "no layer left")
			eq(world.runService.Heartbeat:connectionCount(), 0, "no watch left")
			world.hit = { Position = V.new(1, 2, -40) }
			world.button(true)
			world.state("drawing")
			world.button(false)
			eq(world.take(), "BowDraw fire", "second shot")
			eq(world.lastSent.args[1], V.new(1, 2, -40), "hit point")
		end,
	},
	{
		name = "bow client: a tap shoots at once at the aim of the button up, for bow and crossbow; its drawing is swallowed",
		run = function(s)
			local V = s.roblox.Vector3
			for _, entry in
				ipairs({
					{ item = "Shortbow", cooldown = 0.35, arrows = 1 },
					{ item = "HuntingCrossbow", cooldown = 1, arrows = 0 },
				} :: { any })
			do
				for _, again in ipairs({ false, true }) do
					local item = entry.item
					local world, character, tool = equipped(s, item)
					stringed(s, world, character, tool)
					world.sync({ Arrow = 5, CrossbowBolt = 5 })
					world.button(true)
					world.frame(0.1)
					world.hit = { Position = V.new(0, 4.5, -100) }
					world.button(false)
					eq(world.take(), "BowDraw fire", item .. ": before any answer")
					eq(world.lastSent.args[1], V.new(0, 4.5, -100), item .. ": aim at the button up")
					eq(#inFlight(world), entry.arrows, item .. ": own arrow")
					eq(#world.sounds, 1, item .. ": sound at once")
					world.hit = { Position = V.new(50, 4.5, -100) } -- looks elsewhere until the answer
					if again then
						world.button(true)
					end
					world.frame(0.2)
					world.state("drawing")
					world.frame()
					eq(world.take(), "", item .. ": nothing more is sent")
					eq(world.posed(character), false, item .. ": a tap shows no draw")
					world.state("fired")
					eq(#world.sounds, 1, item .. ": one sound")
					world.button(false)
					world.frame(entry.cooldown + 0.05)
					eq(world.take(), "", item .. ": a press while closing is lost")
					world.button(true)
					world.state("drawing")
					world.frame(0.6)
					assert(world.posed(character), item .. ": the next draw is a normal one")
					world.button(false)
					eq(world.take(), "BowDraw fire", item .. ": and its release")
				end
			end
		end,
	},
	{
		name = "bow client: a tap in the cooldown sends no release and is ended for free, for bow and crossbow; then hold takes it over",
		run = function(s)
			for _, item in ipairs({ "Shortbow", "HuntingCrossbow" }) do
				local world, character = equipped(s, item)
				world.button(true)
				world.button(false)
				world.state("drawing")
				world.state("fired")
				eq(world.take(), "BowDraw fire", item .. ": first shot")
				world.frame(0.1)
				world.sounds = {}
				world.button(true)
				world.button(false)
				eq(world.take(), "BowDraw", item .. ": cooling, no release")
				world.state("drawing")
				eq(world.take(), "abort", item .. ": ended for free")
				world.state("cancelled", "invalid_aim")
				eq(#world.sounds, 0, item .. ": silent")
				world.frame(0.11)
				world.button(true)
				world.button(false)
				world.button(true)
				world.state("drawing")
				world.frame(1)
				assert(world.posed(character), item .. ": tap then hold is drawn")
				world.button(false)
				eq(world.take(), "BowDraw fire", item .. ": one draw, one release")
			end
		end,
	},
	{
		name = "bow client: a release in the local cooldown is silent; accepted all the same it sounds once, refused never",
		run = function(s)
			for _, outcome in ipairs({ "fired", "cancelled" }) do
				local world, character, tool = equipped(s, "Shortbow")
				stringed(s, world, character, tool)
				world.button(true)
				world.button(false)
				world.state("drawing")
				world.state("fired")
				world.sounds = {}
				world.button(true)
				world.state("drawing")
				world.frame(0.3)
				world.button(false)
				eq(world.take(), "BowDraw fire BowDraw fire", "released in the cooldown")
				eq(#world.sounds, 0, "silent")
				world.frame(0.1) -- the cooldown is over when the answer comes
				world.state(outcome, "cooldown")
				eq(#world.sounds, if outcome == "fired" then 1 else 0, outcome)
				world.state("fired")
				eq(#world.sounds, if outcome == "fired" then 1 else 0, outcome .. ": never twice")
			end
		end,
	},
	{
		name = "bow client: a press cancelled or unusable before the answer sends no release at the button up",
		run = function(s)
			local ends: { [string]: (any, any, any) -> () } = {
				swap = function(world, character, tool)
					tool.Parent = nil
					world.newTool("HuntingCrossbow").Parent = character
				end,
				window = function(world)
					world.input.WindowFocusReleased:Fire()
				end,
				textbox = function(world)
					world.input.TextBoxFocused:Fire()
				end,
				alt = function(world)
					world.input.alt = true
				end,
				altForAWhile = function(world)
					world.input.alt = true
					world.frame()
					world.input.alt = false
				end,
				block = function(_, character)
					character:SetAttribute("EldoriaBlocking", true)
				end,
				death = function(_, character)
					local humanoid = character:FindFirstChildOfClass("Humanoid")
					humanoid.Health = 0
					humanoid.Died:Fire()
				end,
				respawn = function(world)
					local body = world.spawn(world.player)
					world.newTool("Shortbow").Parent = body
				end,
			}
			for name, act in pairs(ends) do
				local world, character, tool = equipped(s, "Shortbow")
				world.button(true)
				act(world, character, tool)
				world.button(false)
				eq(world.take(), "BowDraw", name .. ": no release")
				eq(#world.sounds, 0, name .. ": silent")
				world.state("drawing")
				eq(world.take(), "abort", name .. ": the draw is ended for free")
			end
		end,
	},
	{
		name = "bow client: taps while one is unanswered are lost; rejected and the timeout free the press",
		run = function(s)
			local world = equipped(s, "Shortbow")
			world.button(true)
			world.button(false)
			world.button(true)
			world.button(false)
			eq(world.take(), "BowDraw fire", "blocked while unanswered")
			world.frame(1.1)
			world.button(true)
			eq(world.take(), "BowDraw", "free after the timeout")
			world.state("rejected", "no_bow")
			world.button(false)
			eq(world.take(), "", "nothing to release")
			world.button(true)
			eq(world.take(), "BowDraw", "free after rejected")
			world.button(false)
			world.state("rejected", "no_bow") -- of a tap
			world.button(true)
			eq(world.take(), "fire BowDraw", "free after a rejected tap")
			world.button(false)
			world.frame(1.1)
			world.state("drawing") -- later than the timeout
			eq(world.take(), "fire abort", "a late drawing is ended")
		end,
	},
	{
		name = "bow client: unequip, death, respawn, focus loss, free cursor, block and action lock end the draw once",
		run = function(s)
			local ends: { [string]: (any, any, any) -> () } = {
				unequip = function(_, _, tool)
					tool.Parent = nil
				end,
				swap = function(world, character, tool)
					tool.Parent = nil
					world.newTool("Shortbow").Parent = character
				end,
				death = function(_, character)
					local humanoid = character:FindFirstChildOfClass("Humanoid")
					humanoid.Health = 0
					humanoid.Died:Fire()
				end,
				removing = function(world, character)
					world.player.CharacterRemoving:Fire(character)
					character.Parent = nil
				end,
				respawn = function(world)
					world.spawn(world.player)
				end,
				window = function(world)
					world.input.WindowFocusReleased:Fire()
				end,
				textbox = function(world)
					world.input.TextBoxFocused:Fire()
				end,
				alt = function(world)
					world.input.alt = true
				end,
				panel = function(world)
					local panel = world.instance("Frame", "Panel")
					panel.Visible = true
					world.panels = { panel }
				end,
				block = function(_, character)
					character:SetAttribute("EldoriaBlocking", true)
				end,
				lock = function(world, character)
					character:SetAttribute("EldoriaActionLockUntil", world.workspace:GetServerTimeNow() + 5)
				end,
			}
			for name, act in pairs(ends) do
				local world, character, tool = drawing(s)
				act(world, character, tool)
				local sent = world.take()
				if name == "removing" or name == "respawn" then
					eq(sent, "abort", name .. ": at once")
					eq(
						world.runService.PreSimulation:connectionCount(),
						0,
						name .. ": old pose dropped at once"
					)
				end
				world.frame()
				eq(sent .. world.take(), "abort", name)
				world.button(false)
				eq(world.take(), "", name .. ": button up afterwards")
				world.state("cancelled", name)
				world.state("fired") -- stale
				settle(world)
				if name ~= "death" and name ~= "removing" then -- a dead body keeps its pose
					eq(world.posed(character), false, name .. ": pose ended")
				end
				eq(world.runService.PreSimulation:connectionCount(), 0, name .. ": no layer left")
				eq(world.runService.Heartbeat:connectionCount(), 0, name .. ": no watch left")
				local usable = name == "swap" or name == "window" or name == "textbox"
				world.button(true)
				eq(world.take(), if usable then "BowDraw" else "", name .. ": next press")
			end
		end,
	},
	{
		name = "bow client: a draw the server cancels while the button is held ends; button up sends nothing",
		run = function(s)
			for _, reason in ipairs({ "expired", "dodged" }) do
				local world, character = drawing(s)
				world.state("cancelled", reason)
				settle(world)
				eq(world.posed(character), false, reason .. ": pose ended")
				eq(world.runService.PreSimulation:connectionCount(), 0, reason .. ": no layer left")
				world.button(false)
				eq(world.take(), "", reason .. ": no BowRelease")
				world.button(true)
				eq(world.take(), "BowDraw", reason .. ": next press")
			end
		end,
	},
	{
		name = "bow client: the camera offset of the old body is reset on respawn and removal",
		run = function(s)
			for _, removal in ipairs({ true, false }) do
				local world, character = equipped(s, "Shortbow")
				local humanoid = character:FindFirstChildOfClass("Humanoid")
				assert(humanoid.CameraOffset ~= s.roblox.Vector3.zero, "offset set")
				if removal then
					world.player.CharacterRemoving:Fire(character)
				else
					world.spawn(world.player)
				end
				eq(humanoid.CameraOffset, s.roblox.Vector3.zero, "removal " .. tostring(removal))
			end
		end,
	},
	{
		name = "bow client: a repeated signal for the same remote draw does not move it forward",
		run = function(s)
			local world = newWorld(s)
			world.addRemotes(BOW_REMOTES)
			world.run(BOW)
			local arms, bodies = {}, {}
			for index = 1, 2 do
				local _, character = world.join("Other" .. index)
				world.newTool("Shortbow").Parent = character
				character:SetAttribute("EldoriaBowDrawStart", world.workspace:GetServerTimeNow())
				arms[index] = character:FindFirstChild("LeftUpperArm"):FindFirstChild("LeftShoulder")
				bodies[index] = character
			end
			world.frame(0.3)
			bodies[1].AncestryChanged:Fire(bodies[1], bodies[1].Parent) -- moved inside the Workspace
			world.frame(0.1)
			assert(world.posed(bodies[2]), "both draw")
			eq(arms[1].Transform, arms[2].Transform, "still in step")
		end,
	},
	{
		name = "bow client: with 8 remote draws running, one of them can start again; the own draw takes no slot",
		run = function(s)
			local world = drawing(s) -- the own draw stays open
			local last
			for index = 1, 8 do
				local _, character = world.join("A" .. index)
				world.newTool("Shortbow").Parent = character
				character:SetAttribute("EldoriaBowDrawStart", world.workspace:GetServerTimeNow())
				world.frame(0.1)
				assert(world.posed(character), "archer " .. index)
				last = character
			end
			last:SetAttribute("EldoriaBowDrawStart", nil)
			world.frame(0.05) -- in the recoil
			last:SetAttribute("EldoriaBowDrawStart", world.workspace:GetServerTimeNow())
			settle(world)
			assert(world.posed(last), "next draw of a body that already has a slot")
		end,
	},
	{
		name = "bow client: gamepad R2 draws and shoots without a locked cursor; a panel ends the draw without a shot",
		run = function(s)
			local world = equipped(s, "Shortbow")
			local panel = world.instance("Frame", "Panel")
			panel.Visible = false
			world.panels = { panel }
			world.controls.prefer("Gamepad")
			world.controls.key("ButtonR2", true)
			eq(world.take(), "BowDraw", "R2 draws")
			world.state("drawing")
			world.frame(0.5)
			world.controls.key("ButtonR2", false)
			eq(world.take(), "fire", "letting go shoots")
			world.state("fired")
			settle(world)
			world.frame(5)
			world.controls.key("ButtonR2", true)
			world.state("drawing")
			eq(world.take(), "BowDraw", "again")
			panel.Visible = true
			world.controls.gui.MenuOpened:Fire() -- any signal that turns the context off
			eq(world.take(), "abort", "interrupted: no shot")
			world.state("cancelled")
			world.controls.gui.MenuClosed:Fire()
			world.controls.key("ButtonR2", false)
			eq(world.take(), "", "the release afterwards does nothing")
			world.controls.key("ButtonR2", true)
			eq(world.take(), "", "no draw with an open panel")
			world.controls.key("ButtonR2", false)
			world.controls.prefer("Touch")
			panel.Visible = false
			world.frame(5)

			-- The latch of the touch button: tap, tap; a refused press does not stay on.
			local input = world.controls.module
			local shown = s.fakes.newSignal()
			local button = {
				Visible = true,
				Activated = s.fakes.newSignal(),
				GetPropertyChangedSignal = function()
					return shown
				end,
			}
			input.latch("bowDraw", button)
			button.Activated:Fire()
			eq(world.take(), "BowDraw", "first tap draws")
			world.state("drawing")
			world.frame(0.5)
			assert(input.isHeld("bowDraw"), "latched")
			button.Activated:Fire()
			eq(world.take(), "fire", "second tap shoots")
			world.state("fired")
			settle(world)
			world.frame(5)
			button.Activated:Fire()
			eq(world.take(), "BowDraw", "drawn again")
			world.state("rejected")
			assert(not input.isHeld("bowDraw"), "rejected by the server")
			settle(world)
			world.frame(5)
			world.player.Character:SetAttribute("EldoriaBlocking", true)
			button.Activated:Fire()
			assert(not input.isHeld("bowDraw"), "refused while blocking")
			eq(world.take(), "", "nothing sent")
			world.player.Character:SetAttribute("EldoriaBlocking", nil)
			world.frame(5)
			world.button(true)
			eq(world.take(), "BowDraw", "touch needs no locked cursor either")
		end,
	},
	{
		name = "bow client: the touch latch follows one rule: on exactly while the intent holds a draw",
		run = function(s)
			local world = equipped(s, "Shortbow")
			world.controls.prefer("Touch")
			world.frame(5)
			local input = world.controls.module
			local shown = s.fakes.newSignal()
			local button = {
				Visible = true,
				Activated = s.fakes.newSignal(),
				GetPropertyChangedSignal = function()
					return shown
				end,
			}
			input.latch("bowDraw", button)
			button.Activated:Fire()
			eq(world.take(), "BowDraw", "tap draws")
			world.state("drawing")
			world.state("rejected", "cooldown")
			assert(input.isHeld("bowDraw"), "a rejected during an open draw keeps it")
			world.state("fired")
			assert(not input.isHeld("bowDraw"), "never on after fired")
			settle(world)
			world.frame(5)
			world.take()
			button.Activated:Fire()
			eq(world.take(), "BowDraw", "again")
			world.player.Character:SetAttribute("EldoriaBlocking", true)
			world.state("drawing")
			assert(not input.isHeld("bowDraw"), "drawing while it can no longer shoot ends the latch")
			eq(world.take(), "abort", "and aborts")
			world.state("cancelled")
			world.player.Character:SetAttribute("EldoriaBlocking", nil)
			settle(world)
			world.frame(5)
			button.Activated:Fire()
			eq(world.take(), "BowDraw", "requested")
			world.state("rejected")
			assert(not input.isHeld("bowDraw"), "a rejected that ends the request ends the latch")
		end,
	},
	{
		name = "bow client: a release while the cursor is free or a press handled by the UI never shoots",
		run = function(s)
			local world = drawing(s)
			world.input.alt = true
			world.button(false) -- before the next frame
			eq(world.take(), "abort", "release with a free cursor")
			world = equipped(s, "Shortbow")
			world.button(true, true)
			eq(world.take(), "", "gameProcessed")
			world.input.textBox = {}
			world.button(true)
			eq(world.take(), "", "text box")
		end,
	},
	{
		name = "bow client: reticle and camera offset only with a ranged Tool; dim while drawing and cooling down",
		run = function(s)
			local zero = s.roblox.Vector3.zero
			local world, character, tool = equipped(s, "Shortbow")
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			local mark = world.reticle().children[1]
			local clear = mark.BackgroundTransparency
			eq(world.reticle().Enabled, true, "bow")
			assert(humanoid.CameraOffset ~= zero, "shoulder offset")
			world.button(true)
			assert(mark.BackgroundTransparency > clear, "dim while drawing")
			world.state("drawing")
			world.button(false)
			world.state("fired")
			assert(mark.BackgroundTransparency > clear, "dim in the cooldown")
			world.frame(0.4)
			eq(mark.BackgroundTransparency, clear, "clear again")
			tool.Parent = nil
			eq(world.reticle().Enabled, false, "unequipped")
			eq(humanoid.CameraOffset, zero, "offset reset")
			world.newTool("IronSword").Parent = character
			eq(world.reticle().Enabled, false, "sword")
			world.take()
			world.button(true)
			eq(world.take(), "", "a sword draws nothing")
			world, character = equipped(s, "Shortbow")
			humanoid = character:FindFirstChildOfClass("Humanoid")
			humanoid.Health = 0
			humanoid.Died:Fire()
			eq(world.reticle().Enabled, false, "dead")
			eq(humanoid.CameraOffset, zero, "offset reset at death")
		end,
	},
	{
		name = "bow string: parts from both tips to the hand, looking like the string at rest, and an arrow from half the draw on; release snaps it back",
		run = function(s)
			local V = s.roblox.Vector3
			local world, character, tool = stringing(s, 0.4)
			local up = 4 + liftOf(s, character) -- the nock is over the bow hand, not at the middle of the bow
			assert(up > 4.2, "over the hand")
			eq(strung(tool), false, "lifting: the static string")
			eq(world.runService.PreRender:connectionCount(), 0, "no frame work yet")
			world.frame(0.15)
			eq(strung(tool), true, "nocked")
			eq(arrows(world), 1, "arrow on the string")
			eq(world.runService.PreRender:connectionCount(), 1, "one listener")
			local rest = tool:FindFirstChild("String")
			local ends = {}
			for _, child in ipairs(world.workspace:GetChildren()) do
				if child.Name == "EldoriaBowString" then
					local half = child.Size.Z / 2
					local tip = child.CFrame * V.new(0, 0, half)
					assert(
						(child.CFrame * V.new(0, 0, -half) - V.new(0, up, -1)).Magnitude < 1e-3,
						"to the fingers"
					)
					assert(math.abs(tip.X) < 1e-3 and math.abs(tip.Z + 2.55) < 1e-3, "in the string plane")
					table.insert(ends, math.round((tip.Y - 4) * 100))
					for _, look in ipairs({
						"Color",
						"Material",
						"MaterialVariant",
						"Reflectance",
						"CastShadow",
					}) do
						eq(child[look], rest[look], "same " .. look)
					end
					eq(child.Transparency, 0.1, "its transparency before the draw")
					assert(
						child.Anchored and not (child.CanCollide or child.CanQuery or child.CanTouch),
						"inert"
					)
				end
			end
			table.sort(ends)
			eq(table.concat(ends, " "), "-195 195", "the limb tips")
			local arrow = world.workspace:FindFirstChild("EldoriaNockedArrow")
			for _, property in ipairs({ "CanCollide", "CanQuery", "CanTouch" }) do
				eq(arrow[property], false, property)
			end
			eq(arrow.Anchored, true, "Anchored")
			assert((arrow.CFrame.Position - V.new(0, up, -2.3)).Magnitude < 1e-3, "tail on the string")
			assert((arrow.CFrame.LookVector - V.new(0, 0, -1)).Magnitude < 1e-3, "level over the grip")
			character:FindFirstChild("LeftHand"):FindFirstChild("LeftGripAttachment").WorldPosition =
				V.new(0, up, 0)
			world.frame(1)
			eq(strung(tool), true, "held")
			eq(arrows(world), 1, "not built again each frame")
			eq(#tool:FindFirstChild("Handle"):GetChildren(), 0, "nothing in the Tool")
			assert((arrow.CFrame.Position - V.new(0, up, -1.3)).Magnitude < 1e-3, "follows the hand")
			-- A short draw: the middle of the arrow is past the grip, the arrow still points ahead.
			character:FindFirstChild("LeftHand"):FindFirstChild("LeftGripAttachment").WorldPosition =
				V.new(0, up, -2.5)
			world.frame()
			assert((arrow.CFrame.LookVector - V.new(0, 0, -1)).Magnitude < 1e-3, "not turned round")
			world.button(false)
			eq(strung(tool), false, "snaps back at once, before the next frame")
			eq(arrows(world), 0, "the arrow is gone")
			eq(world.runService.PreRender:connectionCount(), 0, "no listener left")
			world.state("fired")
			settle(world)
			eq(strung(tool), false, "stays")
		end,
	},
	{
		name = "bow client: an Orc draws to its own full draw, everybody else to the shared one",
		run = function(s)
			for race, id in pairs({ Orc = "bow/Orc", Elf = "bow" }) do
				local world, character = equipped(s, "Shortbow")
				character:SetAttribute("RaceId", race)
				world.button(true)
				world.state("drawing")
				world.frame(0.5)
				world.frame(1)
				world.frame(0.1)
				local keys = s.modules.RangedPoseData.get(id).draw.keyframes
				local pose = keys[#keys].poses.UpperTorso
				local shown = character:FindFirstChild("UpperTorso"):FindFirstChild("Waist").Transform
				local _, ry = shown:ToEulerAnglesYXZ()
				assert(math.abs(math.deg(ry) - pose.ry) < 0.1, race .. " " .. math.deg(ry))
			end
		end,
	},
	{
		name = "bow string: without a fit to the body the arrow stays at the height of the grip, where the keys hold it",
		run = function(s)
			local V = s.roblox.Vector3
			local world, character, tool = equipped(s, "Shortbow")
			stringed(s, world, character, tool)
			local hand = character:FindFirstChild("LeftHand")
			hand:FindFirstChild("LeftGripAttachment").WorldPosition = V.new(0, 4, -1)
			local wrist = character:FindFirstChild("RightHand"):FindFirstChild("RightWrist")
			wrist.C0 = wrist.C0 * s.roblox.CFrame.fromEulerAnglesYXZ(0, 1, 0) -- not a body BowIK knows
			world.button(true)
			world.state("drawing")
			world.frame(0.6)
			local arrow = world.workspace:FindFirstChild("EldoriaNockedArrow")
			assert((arrow.CFrame.LookVector - V.new(0, 0, -1)).Magnitude < 1e-3, "level")
			assert(math.abs(arrow.CFrame.Position.Y - 4) < 1e-3, "at the grip")
		end,
	},
	{
		name = "bow client: the own draw follows the camera pitch, another player's does not; a missing camera changes nothing",
		run = function(s)
			local function play(degrees: number): (any, any, any)
				local world, character, tool = equipped(s, "Shortbow")
				stringed(s, world, character, tool)
				local other, body = world.join("Other")
				local bow = world.newTool("Shortbow")
				stringed(s, world, body, bow)
				bow.Parent = body
				assert(other.Character == body, "joined")
				local camera = world.workspace.CurrentCamera
				camera.CFrame *= s.roblox.CFrame.fromEulerAnglesYXZ(math.rad(degrees), 0, 0)
				body:SetAttribute("EldoriaBowDrawStart", world.workspace:GetServerTimeNow())
				world.button(true)
				world.state("drawing")
				for _ = 1, 90 do
					world.frame()
				end
				local function arm(who: any): any
					return who:FindFirstChild("RightUpperArm"):FindFirstChild("RightShoulder").Transform
				end
				return arm(character), arm(body), world
			end
			local function apart(a: any, b: any): number
				return (a.LookVector - b.LookVector).Magnitude + (a.UpVector - b.UpVector).Magnitude
			end
			local own, others = play(0)
			assert(apart(own, others) < 1e-3, "level: alike")
			for _, degrees in ipairs({ -30, 30 }) do
				local pitched, still = play(degrees)
				assert(apart(pitched, own) > 0.3, "the own arm goes with " .. degrees)
				assert(apart(still, others) < 1e-3, "the other one stays level at " .. degrees)
			end
			assert(apart((play(30)), (play(80))) < 1e-3, "30 degrees at most")
			local _, _, world = play(30)
			local shoulder =
				world.player.Character:FindFirstChild("RightUpperArm"):FindFirstChild("RightShoulder")
			local before = shoulder.Transform
			world.workspace.CurrentCamera = nil
			world.frame()
			assert(apart(shoulder.Transform, before) < 1e-3, "no camera")
		end,
	},
	{
		name = "bow client: the reticle closes with the draw and opens again in every ending",
		run = function(s)
			local ends: { [string]: (any, any, any) -> () } = {
				shot = function(world)
					world.button(false)
				end,
				cancel = function(world)
					world.input.WindowFocusReleased:Fire()
				end,
				unequip = function(_, _, tool)
					tool.Parent = nil
				end,
				death = function(_, character)
					character:FindFirstChildOfClass("Humanoid").Health = 0
				end,
				respawn = function(world)
					world.spawn(world.player)
				end,
			}
			for _, item in ipairs({ "Shortbow", "HuntingCrossbow" }) do
				for name, act in pairs(ends) do
					local world, character, tool = equipped(s, item)
					local marks = world.reticle().children
					local function gap(): number
						local x = marks[3].Position.X.Offset
						eq(marks[2].Position.X.Offset, -x, "left")
						eq(marks[4].Position.Y.Offset, -x, "above")
						eq(marks[5].Position.Y.Offset, x, "below")
						eq(marks[1].Position.X.Offset, 0, "dot")
						return x
					end
					local open = gap()
					world.button(true)
					world.frame()
					eq(gap(), open, "not before the answer")
					world.state("drawing")
					local last = open
					for _ = 1, 130 do
						world.frame()
						assert(gap() <= last, "only closes")
						last = gap()
					end
					assert(last > 4 and last < open, item .. " closed at full draw, the lines off the dot")
					act(world, character, tool)
					world.frame()
					eq(gap(), open, item .. " open after " .. name)
				end
			end
		end,
	},
	{
		name = "bow string: early release, cancel, unequip, swap, death, respawn and a server cancel restore the bow",
		run = function(s)
			local ends: { [string]: (any, any, any) -> () } = {
				["early release"] = function(world)
					world.button(false)
				end,
				cancel = function(world)
					world.input.WindowFocusReleased:Fire()
				end,
				server = function(world)
					world.state("cancelled", "expired")
				end,
				unequip = function(_, _, tool)
					tool.Parent = nil
				end,
				death = function(_, character)
					local humanoid = character:FindFirstChildOfClass("Humanoid")
					humanoid.Health = 0
					humanoid.Died:Fire()
				end,
				respawn = function(world)
					world.spawn(world.player)
				end,
				removing = function(world, character)
					world.player.CharacterRemoving:Fire(character)
				end,
			}
			for name, act in pairs(ends) do
				local world, character, tool = stringing(s, 0.6)
				eq(strung(tool), true, name .. ": drawn")
				act(world, character, tool)
				eq(strung(tool), false, name .. ": at once")
				eq(arrows(world), 0, name .. ": no arrow")
				eq(world.runService.PreRender:connectionCount(), 0, name .. ": no listener")
				settle(world)
				eq(strung(tool), false, name .. ": stays")
			end
			-- released before the nock: nothing was ever shown
			local world, _, tool = stringing(s, 0.3)
			world.button(false)
			settle(world)
			eq(strung(tool), false, "tap")
			-- the old bow is restored, the next one draws its own string
			local second, character, old = stringing(s, 0.6)
			old.Parent = nil
			local new = second.newTool("Shortbow")
			stringed(s, second, character, new)
			new.Parent = character
			second.state("cancelled", "unequipped")
			eq(strung(old) or strung(new), false, "swap: neither")
			second.button(false)
			second.button(true)
			second.state("drawing")
			second.frame(0.6)
			eq(strung(old), false, "the old bow stays at rest")
			eq(strung(new), true, "the new one is drawn")
			eq(arrows(second), 1, "one arrow")
		end,
	},
	{
		name = "bow string: a throttled Animator shows the static string; missing parts are skipped; never the crossbow",
		run = function(s)
			local world, character, tool = stringing(s, 0.6)
			local animator = character:FindFirstChildOfClass("Humanoid"):FindFirstChildOfClass("Animator")
			animator.EvaluationThrottled = true
			world.frame()
			eq(strung(tool), false, "the arm is not posed")
			eq(arrows(world), 0, "no arrow")
			animator.EvaluationThrottled = false
			world.frame()
			eq(strung(tool), true, "posed again")
			for _, missing in ipairs({ "Handle", "String", "LeftGripAttachment" }) do
				local bare, body, bow = equipped(s, "Shortbow")
				stringed(s, bare, body, bow)
				local part = bow:FindFirstChild(missing)
					or body:FindFirstChild("LeftHand"):FindFirstChild(missing)
				local home = part.Parent
				part.Parent = nil
				bare.button(true)
				bare.state("drawing")
				bare.frame(0.6)
				assert(bare.posed(body), missing .. ": the pose still plays")
				eq(arrows(bare), 0, missing .. ": no arrow")
				eq(bare.runService.PreRender:connectionCount(), 0, missing .. ": no listener")
				part.Parent = home
				eq(strung(bow), false, missing .. ": untouched")
				bare.frame()
				eq(strung(bow), true, missing .. ": looked up again")
			end
			local other, archer, crossbow = equipped(s, "HuntingCrossbow")
			stringed(s, other, archer, crossbow)
			other.button(true)
			other.state("drawing")
			other.frame(1.5)
			other.frame(1)
			assert(other.posed(archer), "aiming")
			eq(strung(crossbow), false, "the crossbow keeps its string")
			eq(arrows(other), 0, "and shows no arrow")
		end,
	},
	{
		name = "bow string: other players' draws show it too, one arrow each, and give it back in every ending",
		run = function(s)
			local world = newWorld(s)
			world.addRemotes(BOW_REMOTES)
			world.run(BOW)
			local ends: { (any, any, any) -> () } = {
				function(character)
					character:SetAttribute("EldoriaBowDrawStart", nil)
				end,
				function(_, tool)
					tool.Parent = nil -- the attribute may clear later
				end,
				function(character)
					character.Parent = nil
				end,
				function(character)
					character:FindFirstChildOfClass("Humanoid").Health = 0
				end,
				function(_, _, other)
					world.players.PlayerRemoving:Fire(other)
				end,
			}
			local archers = {}
			for index = 1, #ends do
				local other, character = world.join("Other" .. index)
				local tool = world.newTool("Shortbow")
				stringed(s, world, character, tool)
				tool.Parent = character
				-- the first is seen in the middle of the draw, the others from its beginning
				local early = if index == 1 then 0.7 else 0
				character:SetAttribute("EldoriaBowDrawStart", world.workspace:GetServerTimeNow() - early)
				archers[index] = { player = other, character = character, tool = tool }
			end
			world.frame(0.05)
			eq(strung(archers[1].tool), false, "seen late: the hand is still on its way")
			world.frame(0.1)
			eq(strung(archers[1].tool), true, "then at the string")
			eq(strung(archers[2].tool), false, "own clock")
			world.frame(0.5)
			-- Their arms are fitted to the body like the own ones: no longer the keys.
			local key = s.modules.RangedPoseData.get("bow").draw.keyframes[5].poses.LeftLowerArm
			local elbow =
				archers[1].character:FindFirstChild("LeftLowerArm"):FindFirstChild("LeftElbow").Transform
			assert(math.abs(math.deg((elbow:ToEulerAnglesYXZ())) - key.rx) > 5, "fitted to the body")
			eq(arrows(world), #ends, "one arrow each")
			eq(world.runService.PreRender:connectionCount(), 1, "one listener for all")
			for index, act in ipairs(ends) do
				local archer = archers[index]
				eq(strung(archer.tool), true, "drawn " .. index)
				act(archer.character, archer.tool, archer.player)
				world.frame()
				eq(strung(archer.tool), false, "restored " .. index)
				eq(arrows(world), #ends - index, "arrows after " .. index)
			end
			eq(world.runService.PreRender:connectionCount(), 0, "no listener left")
			eq(world.take(), "", "nothing is sent")
		end,
	},
	{
		name = "bow string source guards: presentation only, no joint, no remote, no loop",
		run = function(s)
			local code = string.gsub(string.gsub(s.read(STRING_VIEW), "%-%-%[%[.-%]%]", ""), "%-%-[^\n]*", "")
			for _, needle in ipairs({
				".Transform",
				"PreSimulation",
				"Heartbeat",
				"RenderStepped",
				"BindToRenderStep",
				"FireServer",
				"OnClientEvent",
				"SetAttribute",
				"TakeDamage",
				"Raycast",
				"IsStudio",
				"task.",
			}) do
				assert(not string.find(code, needle, 1, true), "must not contain " .. needle)
			end
			local _, writes = string.gsub(code, "%.CFrame%s*=[^=]", "")
			eq(writes, 2, "two CFrame writes")
			assert(string.find(code, "entry.arrow.CFrame = ", 1, true), "the arrow")
			assert(string.find(code, "half.part.CFrame = ", 1, true), "and the string")
		end,
	},
	{
		name = "bow client: the crossbow sends the same intents, shows the reticle and its own pose on the ack, then hands it back",
		run = function(s)
			local world, character = equipped(s, "HuntingCrossbow")
			eq(world.reticle().Enabled, true, "reticle")
			world.button(true)
			eq(world.posed(character), false, "nothing shown before the ack")
			world.state("drawing")
			world.frame(0.5)
			assert(world.posed(character), "drawing shows the crossbow pose")
			eq(world.runService.PreSimulation:connectionCount(), 1, "one writer drives it")
			world.button(false)
			eq(world.take(), "BowDraw fire", "intents")
			world.state("fired")
			settle(world)
			eq(world.posed(character), false, "back to the Animator")
			eq(world.runService.PreSimulation:connectionCount(), 0, "no layer left")
		end,
	},
	{
		name = "bow client: another player's draw follows the attribute through the writer, recoils and ends",
		run = function(s)
			local world = newWorld(s)
			world.addRemotes(BOW_REMOTES)
			world.run(BOW)
			local other, character = world.join("Other")
			local tool = world.newTool("Shortbow")
			tool.Parent = character
			character:SetAttribute("EldoriaBowDrawStart", world.workspace:GetServerTimeNow() - 10)
			world.frame(0.02)
			local arm = character:FindFirstChild("LeftUpperArm"):FindFirstChild("LeftShoulder")
			local early = arm.Transform
			assert(world.posed(character), "shown")
			world.frame(0.1)
			assert(arm.Transform ~= early, "a draw seen late is faded in")
			local hold = arm.Transform
			world.frame(1)
			eq(arm.Transform, hold, "held since the server time says so")
			eq(world.runService.Heartbeat:connectionCount(), 0, "no own loop for remote draws")
			character:SetAttribute("EldoriaBowDrawStart", nil)
			world.frame(0.05)
			assert(world.posed(character), "recoil")
			settle(world)
			eq(world.posed(character), false, "ended")
			eq(world.runService.PreSimulation:connectionCount(), 0, "no layer left")
			eq(world.take(), "", "nothing is sent for others")
			-- next draw, then the character goes away and the player leaves
			character:SetAttribute("EldoriaBowDrawStart", world.workspace:GetServerTimeNow())
			world.frame(0.3)
			eq(world.runService.PreSimulation:connectionCount(), 1, "second draw")
			character.Parent = nil
			eq(world.runService.PreSimulation:connectionCount(), 0, "despawn")
			world.players.PlayerRemoving:Fire(other)
			eq(
				character:GetAttributeChangedSignal("EldoriaBowDrawStart"):connectionCount(),
				0,
				"listener gone"
			)
		end,
	},
	{
		name = "bow client: at most 8 remote draws, none beyond 150 studs, a slot is free again after leaving",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newWorld(s)
			world.addRemotes(BOW_REMOTES)
			world.run(BOW)
			local function archer(name: string, position: any): (any, any)
				local other, character = world.join(name, position)
				world.newTool("Shortbow").Parent = character
				character:SetAttribute("EldoriaBowDrawStart", world.workspace:GetServerTimeNow())
				world.frame(0.3)
				return other, character
			end
			local _, far = archer("Far", V.new(0, 0, -200))
			eq(world.posed(far), false, "too far")
			local first, firstCharacter = archer("A1")
			for index = 2, 8 do
				local _, character = archer("A" .. index)
				assert(world.posed(character), "archer " .. index)
			end
			local _, ninth = archer("A9")
			eq(world.posed(ninth), false, "ninth")
			world.players.PlayerRemoving:Fire(first)
			eq(world.posed(firstCharacter), false, "a leaving player gives up the pose")
			local _, tenth = archer("A10")
			assert(world.posed(tenth), "slot free again")
			tenth:FindFirstChild("HumanoidRootPart").Position = V.new(0, 0, -200)
			world.frame()
			eq(world.posed(tenth), false, "walked away")
			local _, eleventh = archer("A11")
			assert(world.posed(eleventh), "eighth again")
			eleventh.Parent = nil -- streamed out, the player stays
			local _, twelfth = archer("A12")
			assert(world.posed(twelfth), "a streamed-out character gives up its slot")
		end,
	},
	{
		name = "melee client: a ranged Tool neither swings nor slashes; a sword still does both",
		run = function(s)
			local world = newWorld(s)
			world.addRemotes({ "CombatSwing", "CombatResult" })
			local swings = {}
			local animatorNode = world.instance("ModuleScript", "MeleeAnimator")
			world.moduleOf[animatorNode] = {
				new = function(): any
					return {
						swing = function(_: any, tool: any): boolean
							table.insert(swings, tool.Name)
							return false
						end,
						recordSend = function() end,
						cancel = function() end,
						destroy = function() end,
					}
				end,
			}
			animatorNode.Parent = world.scripts
			world.run(COMBAT)
			local character = world.spawn(world.player)
			for _, itemId in ipairs({ "Shortbow", "HuntingCrossbow", "IronSword" }) do
				local tool = world.newTool(itemId)
				tool.Parent = character
				tool.Activated:Fire()
				local melee = itemId == "IronSword"
				eq(world.take(), if melee then "CombatSwing" else "", itemId .. " sends")
				eq(tool:FindFirstChild("toolanim") ~= nil, melee, itemId .. " slash")
			end
			eq(table.concat(swings, " "), "IronSword", "animator calls")
		end,
	},
	{
		name = "melee client: the held item's weaponCooldown reaches the swing and the recorded send; no reach or damage is sent",
		run = function(s)
			local world = newWorld(s)
			world.addRemotes({ "CombatSwing", "CombatResult" })
			local seen = {}
			local animatorNode = world.instance("ModuleScript", "MeleeAnimator")
			world.moduleOf[animatorNode] = {
				new = function(): any
					return {
						swing = function(_: any, _: any, _: any, cooldown: any): boolean
							table.insert(seen, "swing " .. tostring(cooldown))
							return false
						end,
						recordSend = function(_: any, cooldown: any)
							table.insert(seen, "send " .. tostring(cooldown))
						end,
						cancel = function() end,
						destroy = function() end,
					}
				end,
			}
			animatorNode.Parent = world.scripts
			world.run(COMBAT)
			local character = world.spawn(world.player)
			for _, itemId in ipairs({ "HammerOrcMaul", "DaggerHuman", "IronSword" }) do
				local tool = world.newTool(itemId)
				tool.Parent = character
				tool.Activated:Fire()
			end
			eq(
				table.concat(seen, ", "),
				"swing 0.95, send 0.95, swing 0.45, send 0.45, swing nil, send nil",
				"cooldowns"
			)
			assert(
				string.find(s.read(COMBAT), "swingRemote:FireServer()", 1, true),
				"CombatSwing carries no value"
			)
		end,
	},
	{
		name = "bow shots: a sent path is shown without a bow in hand, flies on Heartbeat along the path and is destroyed at the end",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newWorld(s)
			world.addRemotes(BOW_REMOTES)
			world.run(BOW)
			local remote = world.storage:FindFirstChild("SurvivorCoreRemotes"):FindFirstChild("BowShot")
			eq(remote.OnClientEvent:connectionCount(), 1, "one listener")
			eq(world.runService.Heartbeat:connectionCount(), 0, "idle: no frame work")
			local start, corner, impact = V.new(0, 5, 0), V.new(0, 5, -40), V.new(0, -35, -40)
			remote.OnClientEvent:Fire({ path = { start, corner, impact }, speed = 80 })
			local part = world.workspace:FindFirstChild("EldoriaBowShot")
			assert(part, "shown at once")
			eq(part.CFrame.Position, start, "first frame at the start")
			eq(part.Anchored, true, "Anchored")
			for _, property in ipairs({ "CanCollide", "CanQuery", "CanTouch" }) do
				eq(part[property], false, property)
			end
			eq(world.runService.Heartbeat:connectionCount(), 1, "one frame listener")
			world.frame(0.25)
			assert((part.CFrame.Position - V.new(0, 5, -20)).Magnitude < 1e-3, "20 studs after 0.25 s")
			assert((part.CFrame.LookVector - V.new(0, 0, -1)).Magnitude < 1e-3, "looks along the path")
			world.frame(0.5)
			assert((part.CFrame.Position - V.new(0, -15, -40)).Magnitude < 1e-3, "after the corner")
			assert((part.CFrame.LookVector - V.new(0, -1, 0)).Magnitude < 1e-3, "looks straight down")
			world.frame(0.3)
			eq(part.destroyed, true, "destroyed at the impact")
			eq(world.workspace:FindFirstChild("EldoriaBowShot"), nil, "gone")
			eq(world.runService.Heartbeat:connectionCount(), 0, "no frame listener left")
			eq(world.take(), "", "nothing is sent back")
		end,
	},
	{
		name = "bow shots: unusable payloads and paths far from the camera show nothing; the path counts, not the start",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newWorld(s)
			local view = world.view.start()
			local near, far = V.new(0, 5, 0), V.new(0, 5, -400)
			for _, payload in
				ipairs({
					"x",
					{},
					{ path = { near }, speed = 80 },
					{ path = { near, far }, speed = 0 },
					{ path = { near, V.new(0 / 0, 0, 0) }, speed = 80 },
					{ path = { near, near }, speed = 80 },
					{ path = { far, V.new(0, 5, -900) }, speed = 80 },
				} :: { any })
			do
				view.show(payload)
			end
			view.show(nil)
			eq(#world.created, 0, "nothing created")
			eq(world.runService.Heartbeat:connectionCount(), 0, "no frame work")
			view.show({ path = { far, near }, speed = 80 })
			eq(#world.created, 1, "a far shot that lands here is shown")
			world.workspace.CurrentCamera = nil
			view.show({ path = { far, near }, speed = 80 })
			eq(#world.created, 1, "no camera, nothing shown")
		end,
	},
	{
		name = "bow shots: at most 16 at once, one more reuses the oldest part; stop removes all and stays off",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newWorld(s)
			eq(world.runService.Heartbeat:connectionCount(), 0, "requiring the view does nothing")
			local view = world.view.start()
			local function shoot(x: number)
				view.show({ path = { V.new(x, 5, 0), V.new(x, 5, -100) }, speed = 100 })
			end
			for index = 1, 16 do
				shoot(index)
				world.frame(0.01)
			end
			eq(#world.created, 16, "16 parts")
			shoot(17)
			eq(#world.created, 16, "no 17th part")
			eq(world.created[1].CFrame.Position, V.new(17, 5, 0), "the oldest part starts the new shot")
			shoot(18)
			eq(world.created[2].CFrame.Position, V.new(18, 5, 0), "then the next oldest")
			eq(world.runService.Heartbeat:connectionCount(), 1, "one frame listener for all")
			world.frame(0.01)
			assert(world.created[1].CFrame.Position.Z < -0.5, "the reused part flies")
			view.stop()
			for index, part in ipairs(world.created) do
				eq(part.destroyed, true, "destroyed " .. index)
			end
			eq(world.runService.Heartbeat:connectionCount(), 0, "listener removed")
			shoot(1)
			view.stop()
			eq(#world.created, 16, "off after stop")
		end,
	},
	{
		name = "own arrow: leaves the string at the release, the BowShot takes the same part over, it never goes back and ends in time",
		run = function(s)
			local V = s.roblox.Vector3
			local world, character = stringing(s, 1)
			world.hit = { Position = V.new(0, 4.5, -100) }
			local nocked = world.workspace:FindFirstChild("EldoriaNockedArrow").CFrame.Position
			world.button(false)
			eq(arrows(world), 0, "gone from the string")
			eq(#inFlight(world), 1, "in the air in the same frame")
			local part = inFlight(world)[1]
			close(part.CFrame.Position, nocked, "where it lay on the string")
			eq(world.casts[2].from, nocked, "an own ray looks for obstacles")
			eq(world.casts[2].exclude[1], character, "not for the archer")
			world.frame(0.1)
			local way = (V.new(0, 4.5, -100) - nocked).Unit
			close(part.CFrame.Position, nocked + way * 18, "full draw: 180 studs/s")
			world.state("fired")
			sendShot(world, { V.new(0, 4.5, 0), V.new(0, 4.5, -100) }, 180)
			eq(#inFlight(world), 1, "no second arrow")
			close(part.CFrame.Position, nocked + way * 18, "no jump")
			local last = part.CFrame.Position.Z
			for _ = 1, 44 do -- up to 0.54 s of the 0.556
				world.frame(0.01)
				assert(part.CFrame.Position.Z <= last + 1e-4, "never backwards")
				last = part.CFrame.Position.Z
			end
			close(part.CFrame.Position, V.new(0, 4.5, -97.2), "on the server's path and clock")
			world.frame(0.02)
			eq(part.destroyed, true, "over when the path is")
			eq(world.runService.Heartbeat:connectionCount(), 0, "no frame listener left")
			eq(world.take(), "BowDraw fire", "the intents are unchanged")
		end,
	},
	{
		name = "own arrow: a shot of a moving archer is adopted within 12 studs of the release, not beyond",
		run = function(s)
			local V = s.roblox.Vector3
			for _, entry in
				ipairs({
					{ V.new(0, 4.5, 7), 1 },
					{ V.new(-9, 4.5, 6), 1 },
					{ V.new(0, 8, 0), 1 },
					{ V.new(0, 4.5, 13), 2 },
				} :: { any })
			do
				local world, character = released(s, 1)
				world.frame(0.2)
				character:FindFirstChild("HumanoidRootPart").Position = V.new(0, 3, -5) -- walked on
				world.state("fired")
				sendShot(world, { entry[1], V.new(0, 4.5, -100) }, 180)
				eq(#inFlight(world), entry[2], "arrows for " .. tostring(entry[1]))
				local before = inFlight(world)[1].CFrame.Position.Z
				world.frame(0.01)
				assert(inFlight(world)[1].CFrame.Position.Z <= before, "not back to the archer")
				world.frame(1.5)
				eq(#inFlight(world), 0, "all gone")
			end
		end,
	},
	{
		name = "own arrow: it waits at an obstacle; the end of the server's path removes it, also when that is over already",
		run = function(s)
			local V = s.roblox.Vector3
			local world = stringing(s, 1)
			world.hit = { Position = V.new(0, 4.5, -20) }
			world.button(false)
			world.frame(0.3)
			local part = inFlight(world)[1]
			close(part.CFrame.Position, V.new(0, 4.5, -20), "stops there")
			world.state("fired")
			-- The server's arrow flew past that obstacle.
			sendShot(world, { V.new(0, 4.5, 0), V.new(0, 4.5, -90) }, 180)
			world.frame(0.1)
			assert(part.CFrame.Position.Z < -60, "goes on")
			world.frame(0.11)
			eq(part.destroyed, true, "path end")
			-- The server's path ended before the answer came, and closer.
			world = released(s, 1)
			world.frame(0.3)
			world.state("fired")
			sendShot(world, { V.new(0, 4.5, 0), V.new(0, 4.5, -30) }, 180)
			eq(#inFlight(world), 0, "lead = duration")
			-- Beyond the impact, but the path is not over yet: hold, then go.
			world = released(s, 1)
			world.frame(0.1)
			part = inFlight(world)[1]
			local ahead = part.CFrame.Position
			world.state("fired")
			sendShot(world, { V.new(0, 4.5, 0), V.new(0, 4.5, -19) }, 180)
			world.frame(0.004)
			eq(part.CFrame.Position, ahead, "holds")
			world.frame(0.01)
			eq(#inFlight(world), 0, "removed")
		end,
	},
	{
		name = "own arrow: cancelled, rejected, 1 s and a new body remove it; unequip keeps it for the answer; a late shot is a normal one",
		run = function(s)
			local V = s.roblox.Vector3
			local path = { V.new(0, 4.5, 0), V.new(0, 4.5, -100) }
			for _, state in ipairs({ "cancelled", "rejected" }) do
				local world = released(s, 1)
				world.state(state, "ammo")
				eq(#inFlight(world), 0, state)
				eq(world.runService.Heartbeat:connectionCount(), 1, state .. ": only the input watch")
				world.frame()
				eq(world.runService.Heartbeat:connectionCount(), 0, state .. ": none")
			end
			for _, leave in ipairs({ "respawn", "removing" }) do
				local world, character = released(s, 1)
				if leave == "respawn" then
					world.spawn(world.player)
				else
					world.player.CharacterRemoving:Fire(character)
				end
				eq(#inFlight(world), 0, leave)
				world.state("fired")
				sendShot(world, path, 180)
				close(inFlight(world)[1].CFrame.Position, path[1], leave .. ": drawn from its start")
			end
			local world, _, tool = released(s, 1)
			world.frame(0.1)
			tool.Parent = nil
			world.input.WindowFocusReleased:Fire()
			world.frame(0.1)
			eq(#inFlight(world), 1, "kept after unequip and cancel")
			world.state("fired")
			sendShot(world, path, 180)
			eq(#inFlight(world), 1, "and adopted")
			world = released(s, 1)
			world.frame(0.99)
			eq(#inFlight(world), 1, "waits")
			world.frame(0.02)
			eq(#inFlight(world), 0, "given up after 1 s")
			world.state("fired")
			sendShot(world, path, 180)
			close(inFlight(world)[1].CFrame.Position, path[1], "late: lead 0")
		end,
	},
	{
		name = "own arrow: none for an abort, without an aim, in the cooldown, for the crossbow or without a bow model",
		run = function(s)
			local V = s.roblox.Vector3
			local world = stringing(s, 1)
			world.input.WindowFocusReleased:Fire()
			eq(#inFlight(world), 0, "abort")
			world = stringing(s, 1)
			world.hit = { Position = V.new(0 / 0, 0, 0) }
			world.button(false)
			eq(world.take(), "BowDraw abort", "no aim point")
			eq(#inFlight(world), 0, "no aim")
			world = equipped(s, "Shortbow")
			world.button(true)
			world.state("drawing")
			world.frame(0.6)
			world.button(false)
			eq(#inFlight(world), 0, "no model")
			local crossbow, archer, tool = equipped(s, "HuntingCrossbow")
			stringed(s, crossbow, archer, tool)
			crossbow.button(true)
			crossbow.state("drawing")
			crossbow.frame(1)
			crossbow.button(false)
			eq(#inFlight(crossbow), 0, "crossbow")
			crossbow.frame(0.1)
			crossbow.state("fired")
			sendShot(crossbow, { V.new(0, 4.5, 0), V.new(0, 4.5, -100) }, 180)
			close(inFlight(crossbow)[1].CFrame.Position, V.new(0, 4.5, 0), "crossbow: from the start, lead 0")
			world = released(s, 1)
			world.state("fired")
			sendShot(world, { V.new(0, 4.5, 0), V.new(0, 4.5, -1) }, 180)
			world.frame(0.05)
			eq(#inFlight(world), 0, "first shot over")
			world.button(true)
			world.state("drawing")
			world.frame(0.2)
			world.button(false)
			eq(#inFlight(world), 0, "cooldown (0.35 s)")
		end,
	},
	{
		name = "own arrow: a short draw starts over the grip and is slow; the same shot again gets its own lead",
		run = function(s)
			local V = s.roblox.Vector3
			local world, character = released(s, 0.2)
			local from = V.new(0, 4 + liftOf(s, character), -3)
			local part = inFlight(world)[1]
			close(part.CFrame.Position, from, "grip and height of the arrow")
			world.frame(0.1)
			local speed = 180 * (0.3 + 0.7 * 0.2)
			assert(
				math.abs((part.CFrame.Position - from).Magnitude - speed * 0.1) < 1e-2,
				"speed of a fifth of the draw"
			)
			local path = { V.new(0, 4.5, 0), V.new(0, 4.5, -100) }
			world = released(s, 1)
			for _, lead in ipairs({ 0.1, 0.3 }) do
				world.frame(lead)
				world.state("fired")
				sendShot(world, path, 180)
				eq(#inFlight(world), 1, "one arrow")
				world.frame(100 / 180 - lead - 0.01)
				eq(#inFlight(world), 1, "not yet, lead " .. lead)
				world.frame(0.02)
				eq(#inFlight(world), 0, "arrived, lead " .. lead)
				world.button(true)
				world.state("drawing")
				world.frame(1)
				world.button(false)
			end
		end,
	},
	{
		name = "own arrow: the draw counts from the sent BowDraw, not from the answer; a request taken over keeps its first one",
		run = function(s)
			-- Speed of the shown arrow against the server's formula (BowShotCases compares that one with Combat).
			local function check(world: any, held: number, label: string)
				world.hit = { Position = s.roblox.Vector3.new(0, 4.5, -100) }
				world.button(false)
				local part = inFlight(world)[1]
				local from = part.CFrame.Position
				world.frame(0.05)
				local speed = (part.CFrame.Position - from).Magnitude / 0.05
				local wanted = s.modules.ShotPath.launchSpeed(180, nil, held, 1)
				assert(math.abs(speed - wanted) < 0.1, `{label}: {speed}, wanted {wanted}`)
			end
			local function archer(): any
				local world, character, tool = equipped(s, "Shortbow")
				stringed(s, world, character, tool)
				return world
			end
			for _, roundTrip in ipairs({ 0, 0.15, 0.3 }) do
				local world = archer()
				world.button(true)
				world.frame(roundTrip)
				world.state("drawing")
				world.frame(0.1)
				check(world, roundTrip + 0.1, "round trip " .. roundTrip)
			end
			local world = archer()
			world.button(true)
			world.frame(0.05)
			world.input.WindowFocusReleased:Fire()
			world.button(false)
			world.frame(0.05)
			world.button(true)
			world.frame(0.1)
			world.state("drawing")
			world.frame(0.1)
			eq(world.take(), "BowDraw", "one draw")
			check(world, 0.3, "cancelled, then hold")
			-- The next draw has its own start.
			world.state("fired")
			world.frame(2)
			world.button(true)
			world.state("drawing")
			world.frame(0.2)
			check(world, 0.2, "second draw")
			-- A tap: the time between the two sends.
			world = archer()
			world.button(true)
			world.frame(0.1)
			check(world, 0.1, "tap")
		end,
	},
	{
		name = "empty quiver: the own string is drawn without an arrow, frame by frame; another player's arrow stays",
		run = function(s)
			local world = stringing(s, 0.6)
			eq(arrows(world), 1, "unknown count: an arrow")
			world.sync({ CrossbowBolt = 3 })
			world.frame()
			eq(arrows(world, 1), 0, "empty: only the string")
			world.sync({ Arrow = 1 })
			world.frame()
			eq(arrows(world), 1, "picked up in the draw")
			world.button(false)
			world.state("cancelled", "ammo")
			world.frame(1)
			world.button(true)
			world.state("drawing")
			world.frame(0.6)
			eq(arrows(world, 1), 0, "a remembered refusal counts too")
			local _, body = world.join("Other")
			local bow = world.newTool("Shortbow")
			stringed(s, world, body, bow)
			bow.Parent = body
			body:SetAttribute("EldoriaBowDrawStart", world.workspace:GetServerTimeNow())
			world.frame(0.6)
			eq(arrows(world, 1), 1, "the quiver of others is not known")
			world.button(false)
			eq(arrows(world), 1, "the own string snaps back")
		end,
	},
	{
		name = "empty quiver: a tap is sent, silent and without an arrow; one note per 3 s, at the press or at the refusal",
		run = function(s)
			for _, entry in
				ipairs({
					{ item = "Shortbow", inventory = { CrossbowBolt = 1 }, note = "combat.no_arrows" },
					{ item = "HuntingCrossbow", inventory = { Arrow = 1 }, note = "combat.no_bolts" },
				} :: { any })
			do
				local item = entry.item
				local world, character, tool = equipped(s, item)
				stringed(s, world, character, tool)
				world.sync(entry.inventory)
				world.button(true)
				eq(table.concat(world.notes, " "), entry.note, item .. ": at the press")
				world.button(false)
				eq(world.take(), "BowDraw fire", item .. ": sent all the same")
				eq(#world.sounds, 0, item .. ": silent")
				eq(#inFlight(world), 0, item .. ": no arrow")
				world.state("drawing")
				world.state("cancelled", "ammo")
				world.state("rejected", "ammo")
				eq(#world.sounds, 0, item .. ": refused")
				world.button(true)
				eq(#world.notes, 1, item .. ": throttled")
				world.button(false)
				world.state("cancelled", "ammo")
				world.frame(3)
				world.button(true)
				eq(#world.notes, 2, item .. ": again after 3 s")
				eq(
					s.modules.Loc.resolve({ key = entry.note }, "en-us"),
					if item == "Shortbow" then "No arrows" else "No bolts",
					"text"
				)

				-- Unknown count: only the refusal tells.
				world, character, tool = equipped(s, item)
				stringed(s, world, character, tool)
				world.button(true)
				world.button(false)
				world.state("drawing")
				eq(#world.notes, 0, item .. ": not known yet")
				world.state("cancelled", "ammo")
				eq(table.concat(world.notes, " "), entry.note, item .. ": at the refusal")
				world.state("cancelled", "unequipped")
				eq(#world.notes, 1, item .. ": no other reason")
			end
			local client = s.read("src/client/EldoriaClient.client.luau")
			local hook = string.match(client, "BowAmmo%.install(%b())")
			assert(hook, "EldoriaClient shows the note")
			assert(string.find(hook, "Loc.resolve({ key = key }, player.LocaleId)", 1, true), "translated")
			assert(string.find(hook, "pushNotification(shown,", 1, true), "as a text")
		end,
	},
	{
		name = "empty quiver: absent after a sync = none, no sync = unknown; the release is sent, silent and without an arrow",
		run = function(s)
			for _, entry in
				ipairs({
					{ label = "no sync", arrows = 1 },
					{ label = "no remote", noRemote = true, arrows = 1 },
					{ label = "malformed", inventory = "x", arrows = 1 },
					{ label = "arrows", inventory = { Arrow = 3 }, arrows = 1 },
					{ label = "absent key", inventory = { Wood = 5, CrossbowBolt = 9 }, arrows = 0 },
					{ label = "zero", inventory = { Arrow = 0 }, arrows = 0 },
				} :: { any })
			do
				local label = entry.label
				local world = newWorld(s)
				if entry.noRemote then
					world.gameRemotes.Parent = nil
				end
				world.run(BOW)
				world.sync(entry.inventory) -- before the bow remotes exist
				world.addRemotes(BOW_REMOTES)
				local character = world.spawn(world.player)
				local tool = world.newTool("Shortbow")
				stringed(s, world, character, tool)
				tool.Parent = character
				world.button(true)
				world.state("drawing")
				world.frame(1)
				world.button(false)
				eq(world.take(), "BowDraw fire", label .. ": sent")
				eq(#inFlight(world), entry.arrows, label .. ": arrow")
				eq(#world.sounds, entry.arrows, label .. ": sound")
				-- The refusal is remembered without a sync; the next sync counts again.
				world.state("cancelled", "ammo")
				world.state("rejected", "ammo")
				world.state("fired") -- stale
				eq(#world.sounds, entry.arrows, label .. ": no sound after the refusal")
				for _, again in ipairs({ 0, 1 }) do
					if again == 1 then
						world.sync({ Arrow = 1 })
					end
					world.sounds = {}
					world.frame(1)
					world.button(true)
					world.state("drawing")
					world.frame(1)
					world.button(false)
					local shown = if entry.noRemote then 0 else again
					eq(#inFlight(world), shown, label .. ": arrow, next " .. again)
					eq(#world.sounds, shown, label .. ": sound, next " .. again)
					world.state("cancelled", "unequipped")
				end
			end
		end,
	},
	{
		name = "bow ammo: the bow connects no SyncInventory listener, so the join sync stays queued for EldoriaClient",
		run = function(s)
			local world = newWorld(s)
			world.run(BOW)
			world.addRemotes(BOW_REMOTES)
			local sync = world.gameRemotes:FindFirstChild("SyncInventory")
			eq(sync.OnClientEvent:connectionCount(), 0, "the bow listens to nothing")
			-- A later first listener (EldoriaClient) still gets the payload.
			local got: any = nil
			sync.OnClientEvent:Connect(function(inventory: any)
				got = inventory
			end)
			world.sync({ Arrow = 2 })
			eq(got and got.Arrow, 2, "the first listener gets the payload")
			local code = string.gsub(string.gsub(s.read(BOW), "%-%-%[%[.-%]%]", ""), "%-%-[^\n]*", "")
			assert(
				not string.find(code, "SyncInventory", 1, true),
				"the bow source never names SyncInventory"
			)
			local client = s.read("src/client/EldoriaClient.client.luau")
			local first =
				string.find(client, "Remotes.SyncInventory.OnClientEvent:Connect(function(inv)", 1, true)
			assert(first, "first listener")
			local feed = string.find(client, "BowAmmo.set(inv)", 1, true)
			assert(feed and feed > first and feed < first + 200, "the first listener feeds the bow's ammo")
			local _, listeners = string.gsub(client, "BowAmmo%.set%(", "")
			eq(listeners, 1, "fed once")
		end,
	},
	{
		name = "bow ammo: known after an empty sync, the local zero never touches the fed table and the next sync clears it",
		run = function(s)
			local world, character, tool = equipped(s, "Shortbow")
			stringed(s, world, character, tool)
			local fed = { Arrow = 3 }
			world.sync(fed)
			world.button(true)
			world.state("drawing")
			world.frame(1)
			world.button(false)
			eq(#inFlight(world), 1, "arrows: predicted")
			world.state("cancelled", "ammo")
			eq(fed.Arrow, 3, "the refusal does not mutate the table")
			eq(world.ammo.count("Arrow"), 3, "nor the module's copy")
			world.frame(1)
			world.button(true)
			world.state("drawing")
			world.frame(1)
			world.button(false)
			eq(#inFlight(world), 0, "the local zero holds without a sync")
			world.state("cancelled", "unequipped")
			world.sync({ Arrow = 3 })
			world.frame(1)
			world.button(true)
			world.state("drawing")
			world.frame(1)
			world.button(false)
			eq(#inFlight(world), 1, "the next sync clears it")
			local empty = newWorld(s)
			empty.ammo.set({})
			eq(empty.ammo.known(), true, "an empty sync is known")
			eq(empty.ammo.count("Arrow"), nil, "absent")
		end,
	},
	{
		name = "empty quiver: a stale 0 that is fired gives one sound and a normal shot with lead 0; the crossbow asks for bolts",
		run = function(s)
			local V = s.roblox.Vector3
			local path = { V.new(0, 4.5, 0), V.new(0, 4.5, -100) }
			for _, entry in
				ipairs({
					{ item = "Shortbow", inventory = {}, sounds = 0 },
					{ item = "Shortbow", inventory = { CrossbowBolt = 1 }, sounds = 0 },
					{ item = "HuntingCrossbow", inventory = { Arrow = 1 }, sounds = 0 },
					{ item = "HuntingCrossbow", inventory = { CrossbowBolt = 1 }, sounds = 1 },
				} :: { any })
			do
				local world, character, tool = equipped(s, entry.item)
				stringed(s, world, character, tool)
				world.sync(entry.inventory)
				world.button(true)
				world.state("drawing")
				world.frame(2)
				world.button(false)
				eq(#world.sounds, entry.sounds, entry.item .. ": at the release")
				eq(#inFlight(world), 0, entry.item .. ": nothing predicted")
				world.frame(0.1)
				world.state("fired")
				eq(#world.sounds, 1, entry.item .. ": one sound")
				eq(world.sounds[1].cue, "bowRelease", "its cue")
				sendShot(world, path, 180)
				eq(#inFlight(world), 1, entry.item .. ": the server's arrow")
				close(inFlight(world)[1].CFrame.Position, path[1], entry.item .. ": lead 0")
				local lead, own = world.shotLead.of(path, 180)
				assert(own and lead == 0, entry.item .. ": the own shot")
				world.state("fired")
				eq(#world.sounds, 1, entry.item .. ": never twice")
			end
		end,
	},
	{
		name = "empty quiver: the owed sound is dropped by a refusal, the timeout, a new body and the next release",
		run = function(s)
			local function silent(): any
				local world = equipped(s, "Shortbow")
				world.sync({})
				world.button(true)
				world.state("drawing")
				world.frame(1)
				world.button(false)
				eq(#world.sounds, 0, "silent release")
				return world
			end
			local ends: { [string]: (any) -> () } = {
				cancelled = function(world)
					world.state("cancelled", "unequipped")
				end,
				rejected = function(world)
					world.state("rejected", "cooldown")
				end,
				timeout = function(world)
					world.frame(1.01)
				end,
				respawn = function(world)
					world.spawn(world.player)
				end,
			}
			for name, act in pairs(ends) do
				local world = silent()
				act(world)
				world.state("fired")
				eq(#world.sounds, 0, name)
			end
			local world = silent()
			world.frame(1.01)
			world.sync({ Arrow = 1 })
			world.button(true)
			world.state("drawing")
			world.frame(1)
			world.button(false)
			eq(#world.sounds, 1, "the next release has its own sound")
			world.state("fired")
			eq(#world.sounds, 1, "and no owed one")
		end,
	},
	{
		name = "own arrow: a shot before the own fired is somebody else's; when its part was taken the path still starts at the lead",
		run = function(s)
			local V = s.roblox.Vector3
			local path = { V.new(0, 4.5, 0), V.new(0, 4.5, -100) }
			local world = released(s, 1)
			world.frame(0.1)
			sendShot(world, path, 180)
			eq(#inFlight(world), 2, "drawn beside the own arrow")
			close(inFlight(world)[2].CFrame.Position, path[1], "from its start")
			world.state("fired")
			sendShot(world, { V.new(1, 4.5, 0), path[2] }, 180)
			eq(#inFlight(world), 2, "the own shot after it is adopted")
			world = released(s, 1)
			for index = 1, 16 do
				sendShot(world, { V.new(index, 5, 0), V.new(index, 5, -200) }, 180)
			end
			eq(#inFlight(world), 16, "the own arrow gave its part away")
			world.frame(0.1)
			world.state("fired")
			sendShot(world, path, 180)
			eq(#inFlight(world), 16, "still 16")
			local own = 0
			for _, part in ipairs(inFlight(world)) do
				own += if (part.CFrame.Position - V.new(0, 4.5, -18)).Magnitude < 1e-2 then 1 else 0
			end
			eq(own, 1, "at the lead")
			world = released(s, 1)
			for index = 1, 16 do
				sendShot(world, { V.new(index, 5, 0), V.new(index, 5, -200) }, 180)
			end
			world.state("rejected")
			eq(#inFlight(world), 16, "a refusal does not touch the new owner of the part")
		end,
	},
	{
		name = "bow shots: an arrow seen before its path never moves backwards on straight and curved paths and lands with it",
		run = function(s)
			local V = s.roblox.Vector3
			local arc = {}
			for index = 0, 30 do
				local t = index / 30
				table.insert(arc, V.new(0, 4.5 + 40 * t - 40 * t * t, -60 * t))
			end
			for _, path in ipairs({ arc, { V.new(0, 4.5, 0), V.new(0, 4.5, -60) } }) do
				for _, seen in ipairs({ V.new(1, 5, -4), V.new(3, 5, 6), V.new(0, 5, -25) }) do
					for _, lead in ipairs({ 0, 0.1, 0.4 }) do
						local world = newWorld(s)
						local view = world.view.start()
						view.show({ path = path, speed = 100 }, lead, s.roblox.CFrame.new(seen))
						local part = world.created[1]
						close(part.CFrame.Position, seen, "starts where it was seen")
						local before = seen
						local spent = 0
						while not part.destroyed do
							world.frame(0.005)
							spent += 0.005
							local moved = part.CFrame.Position - before
							assert(moved:Dot(part.CFrame.LookVector) >= -0.01, "never backwards")
							before = part.CFrame.Position
							assert(spent < 1.5, "ends")
						end
						local _, _, done = s.modules.ShotPath.positionAt(path, 100, lead + spent)
						local _, _, early = s.modules.ShotPath.positionAt(path, 100, lead + spent - 0.011)
						assert(done and not early, "with the path")
					end
				end
			end
		end,
	},
	{
		name = "bow shots: another player's arrow leaves the string it was seen on, before or after the draw ended; once, near, never the own",
		run = function(s)
			local V = s.roblox.Vector3
			local function archer(world: any): any
				local _, body = world.join("Other", V.new(0, 3, 0))
				local bow = world.newTool("Shortbow")
				stringed(s, world, body, bow)
				bow.Parent = body
				body:SetAttribute("EldoriaBowDrawStart", world.workspace:GetServerTimeNow())
				world.frame(1)
				return body
			end
			local path = { V.new(0, 4.5, 0), V.new(0, 4.5, -100) }
			for _, endedFor in ipairs({ -1, 0, 0.4, 0.6 }) do
				local world = newWorld(s)
				world.addRemotes(BOW_REMOTES)
				world.run(BOW)
				local body = archer(world)
				local nocked = world.workspace:FindFirstChild("EldoriaNockedArrow").CFrame.Position
				if endedFor >= 0 then
					body:SetAttribute("EldoriaBowDrawStart", nil)
					world.frame(endedFor)
				end
				sendShot(world, path, 180)
				local start = if endedFor < 0.5 then nocked else path[1]
				close(inFlight(world)[1].CFrame.Position, start, "ended for " .. endedFor)
				if endedFor < 0 then
					body:SetAttribute("EldoriaBowDrawStart", nil)
				end
				sendShot(world, { path[1], V.new(0, 4.5, -90) }, 180)
				close(inFlight(world)[2].CFrame.Position, path[1], "one arrow, one shot")
			end
			local world = newWorld(s)
			world.addRemotes(BOW_REMOTES)
			world.run(BOW)
			archer(world)
			sendShot(world, { V.new(0, 4.5, 15), path[2] }, 180)
			close(inFlight(world)[1].CFrame.Position, V.new(0, 4.5, 15), "too far from the string")
			world = stringing(s, 1)
			sendShot(world, path, 180)
			close(inFlight(world)[1].CFrame.Position, path[1], "not from the own string")
			eq(arrows(world), 1, "which keeps its arrow")
		end,
	},
	{
		name = "shot lead: the first question decides for all; only an accepted, near and recent release is the own shot",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newWorld(s)
			local lead = world.shotLead
			local origin = V.new(0, 4.5, 0)
			local path, full =
				{ origin, V.new(0, 4.5, -50) }, { origin, V.new(0, 4.5, -20), V.new(0, 4.5, -50) }
			local function ask(own: boolean?): (number, boolean)
				return lead.of(path, 100, own)
			end
			eq((ask()), 0, "no release")
			lead.released(origin, true)
			world.frame(0.2)
			local result = { source = "bow", path = full, speed = 100 }
			assert(math.abs(lead.wait(result) - 0.3) < 1e-6, "the result alone proves the shot")
			local seconds, own = ask()
			assert(own and math.abs(seconds - 0.2) < 1e-6, "the thinned path afterwards: the same")
			world.frame(0.5)
			eq(lead.wait(result), 0, "never negative")
			lead.released(origin, true)
			world.frame(0.2)
			eq((ask()), 0, "not accepted yet")
			lead.accepted()
			assert(math.abs(lead.wait(result) - 0.5) < 1e-6, "and it stays so for the others")
			lead.released(origin, false)
			lead.accepted()
			world.frame(0.2)
			seconds, own = ask()
			assert(own and seconds == 0, "own, but nothing was predicted")
			for name, spoil in
				pairs({
					late = function()
						world.frame(1)
					end,
					dropped = lead.drop,
				} :: { [string]: () -> () })
			do
				lead.released(origin, true)
				lead.accepted()
				spoil()
				seconds, own = ask(true)
				assert(not own and seconds == 0, name)
			end
			lead.released(origin, true)
			eq(
				lead.wait({ source = "throw", path = path, speed = 100 }),
				0.5,
				"a spear waits its full flight"
			)
			eq(lead.wait({ source = "bow" }), 0, "no path")
		end,
	},
	{
		name = "bow shots source guards: Heartbeat only, no remote, no physics, no decision, no wait outside the module load",
		run = function(s)
			local code = string.gsub(string.gsub(s.read(ARROW_VIEW), "%-%-%[%[.-%]%]", ""), "%-%-[^\n]*", "")
			local function has(needle: string): boolean
				return string.find(code, needle, 1, true) ~= nil
			end
			assert(has("RunService.Heartbeat:Connect("), "Heartbeat")
			for _, needle in ipairs({
				"RenderStepped",
				"BindToRenderStep",
				"PreSimulation",
				"PreRender",
				".Transform",
				"AutoRotate",
				"MouseBehavior",
				"HumanoidRootPart",
				"Character",
				"FireServer",
				"OnClientEvent",
				"SurvivorCoreRemotes",
				"TakeDamage",
				"Raycast",
				"BowConfig",
				"IsStudio",
				"task.",
				"LinearVelocity",
				"AssemblyLinearVelocity",
			}) do
				assert(not has(needle), "must not contain " .. needle)
			end
			local _, writes = string.gsub(code, "%.CFrame%s*=[^=]", "")
			eq(writes, 1, "one CFrame write")
			assert(has("shot.part.CFrame = "), "and it is the placeholder part")
		end,
	},
	{
		name = "spear client: inert until SpearThrow, SpearShot and CombatResult exist, then started once",
		run = function(s)
			local world = newWorld(s)
			world.run(THROW)
			local folder = world.addRemotes({ "CombatSwing", "CombatResult" })
			eq(#world.waits, 0, "nothing is waited for")
			eq(folder:FindFirstChild("CombatResult").OnClientEvent:connectionCount(), 0, "no answer listener")
			eq(#world.created, 0, "no gui")
			eq(world.controls.listeners("throwSpear"), 0, "no input")
			world.addRemotes({ "SpearThrow" })
			eq(world.controls.listeners("throwSpear"), 0, "SpearThrow alone does not start it")
			eq(#world.created, 0, "still no gui")
			world.addRemotes({ "SpearShot" })
			eq(world.controls.listeners("throwSpear"), 1, "started")
			eq(folder:FindFirstChild("SpearShot").OnClientEvent:connectionCount(), 1, "one flight listener")
			eq(folder.ChildAdded:connectionCount(), 0, "listener done")
			local late = newWorld(s)
			late.addRemotes({ "SpearShot" })
			late.run(THROW)
			eq(late.controls.listeners("throwSpear"), 0, "SpearShot alone does not start it")
			late.addRemotes({ "SpearThrow" })
			eq(late.controls.listeners("throwSpear"), 0, "nor without CombatResult")
			late.addRemotes({ "CombatResult" })
			eq(late.controls.listeners("throwSpear"), 1, "started by the last one")
			local ready = newWorld(s)
			ready.addRemotes(SPEAR_REMOTES)
			ready.run(THROW)
			eq(ready.controls.listeners("throwSpear"), 1, "started at once")
		end,
	},
	{
		name = "spear throw: nothing before 0.2 s, then exactly one request with the aim of that moment",
		run = function(s)
			local V = s.roblox.Vector3
			local world, character = throwing(s, "SpearHuman")
			world.key("Z")
			world.button(true)
			eq(character:GetAttribute("EldoriaThrowing"), nil, "other input")
			world.hit = { Position = V.new(9, 9, 9) }
			world.key()
			eq(character:GetAttribute("EldoriaThrowing"), true, "marked for the melee client")
			world.key()
			for _ = 1, 11 do
				world.frame()
				world.key()
			end
			eq(world.take(), "", "nothing during the wind-up, also for more key presses")
			eq(#world.casts, 0, "not even aimed yet")
			assert(world.posed(character), "the wind-up is shown")
			world.hit = { Position = V.new(1, 2, -20) }
			world.frame(0.02)
			eq(world.take(), "SpearThrow", "one request at the release")
			eq(world.lastSent.args.n, 1, "one argument")
			eq(world.lastSent.args[1], V.new(1, 2, -20), "the aim of the release")
			eq(world.casts[1].exclude[1], character, "own character excluded")
			world.key()
			world.frame(0.3)
			eq(world.take(), "", "no second one while the answer is open")
			world.answer({ ok = false, source = "throw", reason = "cooldown" })
			world.hit = nil
			world.key()
			world.wind()
			eq(world.take(), "SpearThrow", "again after a refusal")
			assert((world.lastSent.args[1] - V.new(2, 5, -60)).Magnitude < 1e-2, "end of the aim range")
		end,
	},
	{
		name = "spear throw: silent for a text box, free cursor, block, action lock, death and other weapons",
		run = function(s)
			local world, character, tool = throwing(s, "SpearHuman")
			local function silent(label: string, on: () -> (), off: () -> ())
				on()
				world.key()
				eq(character:GetAttribute("EldoriaThrowing"), nil, label .. ": not started")
				off()
				world.wind()
				eq(world.take(), "", label)
				world.key()
				world.wind()
				eq(world.take(), "SpearThrow", label .. " over")
				world.answer({ ok = false, source = "throw", reason = "no_root" })
				settle(world)
			end
			silent("text box", function()
				world.input.textBox = {}
			end, function()
				world.input.textBox = nil
			end)
			silent("Alt", function()
				world.input.alt = true
			end, function()
				world.input.alt = false
			end)
			silent("block", function()
				character:SetAttribute("EldoriaBlocking", true)
			end, function()
				character:SetAttribute("EldoriaBlocking", nil)
			end)
			silent("sword guard", function()
				character:SetAttribute("EldoriaGuardDir", "left")
			end, function()
				character:SetAttribute("EldoriaGuardDir", nil)
			end)
			silent("action lock", function()
				character:SetAttribute("EldoriaActionLockUntil", world.clock.now + 5001)
			end, function()
				world.clock:advance(2)
			end)
			eq(world.dot(), true, "dot with a spear")
			silent("unequipped", function()
				tool.Parent = nil
				eq(world.dot(), false, "no dot")
			end, function()
				tool.Parent = character
				eq(world.dot(), true, "dot again")
			end)
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			humanoid.Health = 0
			humanoid.Died:Fire()
			world.key()
			world.wind()
			eq(world.take(), "", "dead")
			eq(world.dot(), false, "no dot when dead")
			for _, id in ipairs({ "SpearHalberd", "SwordHumanArming", "Shortbow" }) do
				local other = throwing(s, id)
				other.key()
				other.wind()
				eq(other.take(), "", id)
				eq(other.dot(), false, id .. ": no dot")
			end
		end,
	},
	{
		name = "spear throw: every reason to stop in the wind-up sends nothing, clears the mark and gives the joints back",
		run = function(s)
			local reasons: { [string]: (any, any, any) -> () } = {
				["Tool gone"] = function(_, _, tool)
					tool.Parent = nil
				end,
				["another spear"] = function(world, character, tool)
					tool.Parent = nil
					world.newTool("SpearElf").Parent = character
				end,
				["Tool gone and back"] = function(_, character, tool)
					tool.Parent = nil
					tool.Parent = character
				end,
				block = function(_, character)
					character:SetAttribute("EldoriaBlocking", true)
				end,
				["a short block"] = function(_, character)
					character:SetAttribute("EldoriaBlocking", true)
					character:SetAttribute("EldoriaBlocking", nil)
				end,
				["sword guard"] = function(_, character)
					character:SetAttribute("EldoriaGuardDir", "thrust")
				end,
				["a short sword guard"] = function(_, character)
					character:SetAttribute("EldoriaGuardDir", "thrust")
					character:SetAttribute("EldoriaGuardDir", nil)
				end,
				["action lock"] = function(world, character)
					character:SetAttribute("EldoriaActionLockUntil", world.workspace.GetServerTimeNow() + 1)
				end,
				["free cursor"] = function(world)
					world.input.alt = true
				end,
				["text box"] = function(world)
					world.input.textBox = {}
				end,
				["no camera"] = function(world)
					world.workspace.CurrentCamera = nil
				end,
				removal = function(world, character)
					world.player.CharacterRemoving:Fire(character)
					character.Parent = nil
				end,
			}
			for name, stop in pairs(reasons) do
				local world, character, tool = throwing(s, "SpearHuman")
				world.key()
				world.frame(0.05)
				world.frame(0.05)
				assert(world.posed(character), name .. ": the wind-up is shown")
				stop(world, character, tool)
				settle(world)
				eq(world.take(), "", name .. ": nothing sent")
				eq(character:GetAttribute("EldoriaThrowing"), nil, name .. ": mark cleared")
				eq(world.runService.PreSimulation:connectionCount(), 0, name .. ": no layer left")
				eq(world.atRest(character), true, name .. ": every joint given back")
			end
			-- A dead body keeps its last pose for the ragdoll.
			local world, character = throwing(s, "SpearHuman")
			world.key()
			world.frame(0.1)
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			humanoid.Health = 0
			humanoid.Died:Fire()
			settle(world)
			eq(world.take(), "", "death: nothing sent")
			eq(character:GetAttribute("EldoriaThrowing"), nil, "death: mark cleared")
			eq(world.runService.PreSimulation:connectionCount(), 0, "death: no layer left")
		end,
	},
	{
		name = "throw pose view: the own throw holds at the release until accept, then follows through; accept again is a no-op",
		run = function(s)
			local world, character = throwing(s, "SpearHuman")
			local view
			for node, module in pairs(world.moduleOf) do
				if node.Name == "ThrowPoseView" then
					view = module.new()
				end
			end
			eq(view.start(character), true, "started")
			world.frame(0.1)
			world.frame(0.11)
			local held = world.joints(character).RightUpperArm
			world.frame(0.3)
			eq(world.joints(character).RightUpperArm, held, "the pose holds")
			view.accept(character)
			world.frame()
			local arm = world.joints(character).RightUpperArm
			assert(arm ~= held and arm ~= s.roblox.CFrame.identity, "follow-through, no jump")
			world.frame(0.2)
			assert(world.posed(character), "still following through 0.22 s later")
			view.accept(character)
			world.frame(0.1)
			eq(world.atRest(character), true, "over 0.3 s after the first accept")
			eq(world.runService.PreSimulation:connectionCount(), 0, "no layer left")
		end,
	},
	{
		name = "spear throw: the pose holds and the spear stays in the hand until the own SpearShot, then both release",
		run = function(s)
			local world, character, tool = throwing(s, "SpearHuman")
			world.key()
			world.wind()
			eq(world.take(), "SpearThrow", "sent")
			eq(world.hidden(tool), false, "still in the hand")
			local held = world.joints(character).RightUpperArm
			world.frame(0.1)
			eq(world.joints(character).RightUpperArm, held, "the pose holds")
			world.thrown(1)
			assert(world.workspace:FindFirstChild("EldoriaSpearShot"), "the flight starts")
			eq(world.hidden(tool), true, "no second spear in the hand")
			world.frame()
			local arm = world.joints(character).RightUpperArm
			assert(arm ~= held and arm ~= s.roblox.CFrame.identity, "follow-through, no jump")
			tool.Parent = nil
			world.frame(0.2)
			assert(world.posed(character), "still following through 0.22 s later")
			world.answer({ ok = true, source = "bow" })
			world.answer({ ok = true })
			world.answer(nil)
			eq(character:GetAttribute("EldoriaThrowing"), true, "other answers do not count")
			world.frame(0.1)
			eq(world.atRest(character), true, "over 0.3 s after the shot")
			eq(world.runService.PreSimulation:connectionCount(), 0, "no layer left")
			eq(character:GetAttribute("EldoriaThrowing"), true, "still open")
			world.key()
			world.frame(0.1)
			eq(world.atRest(character), true, "X starts nothing while it is open")
			world.answer({ ok = true, source = "throw", hit = false, path = {} })
			eq(character:GetAttribute("EldoriaThrowing"), nil, "closed")
			world.frame()
			eq(world.atRest(character), true, "the late accept starts no second follow-through")
			world.wind()
			eq(world.take(), "", "one request in all")
		end,
	},
	{
		name = "spear throw: a Tool destroyed before the shot leaves a copy in the hand until the throw is answered",
		run = function(s)
			local function setup(): (any, any, any, () -> any)
				local world, character, tool = throwing(s, "SpearHuman")
				local anchor = world.instance("Attachment", "RightGripAttachment")
				anchor.CFrame = s.roblox.CFrame.new(0, -0.1, 0)
				anchor.Parent = character:FindFirstChild("RightHand")
				tool.Grip = s.roblox.CFrame.new(0, 0, 2)
				world.weaponCache.get = function(_: string): any
					local part = world.instance("Part", "Handle")
					part.Anchored = true
					return part
				end
				world.key()
				world.wind()
				return world,
					character,
					tool,
					function(): any
						return character:FindFirstChild("ThrownSpearCopy")
					end
			end
			local world, character, tool, copy = setup()
			tool.Parent = nil
			local part = copy()
			assert(part, "a copy in the hand")
			eq(part.Anchored, false, "unanchored")
			local weld = part:FindFirstChildOfClass("Weld")
			eq(weld.Part0, character:FindFirstChild("RightHand"), "welded to the hand")
			eq(weld.C1, s.roblox.CFrame.new(0, 0, 2), "the saved Tool.Grip")
			world.thrown(1)
			eq(copy(), nil, "gone with the shot")
			for _, answer in ipairs({ { ok = false, source = "throw" }, { ok = true, source = "throw" } }) do
				world, character, tool, copy = setup()
				tool.Parent = nil
				world.answer(answer)
				eq(copy(), nil, "gone with the answer")
			end
			world, character, tool, copy = setup()
			tool.Parent = nil
			world.frame(0.61)
			eq(copy(), nil, "gone after the timeout")
			world, character, tool, copy = setup()
			tool.Parent = nil
			world.player.CharacterRemoving:Fire(character)
			eq(copy(), nil, "gone with the character")
			world, character, tool, copy = setup()
			tool.Parent = nil
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			humanoid.Health = 0
			humanoid.Died:Fire()
			eq(copy(), nil, "gone on death")
			world, character, tool, copy = setup()
			tool.Parent = world.instance("Folder", "Backpack")
			eq(copy(), nil, "a Tool put away leaves no copy")
		end,
	},
	{
		name = "spear throw: an accept without a SpearShot ends the held pose and hides the spear",
		run = function(s)
			local world, character, tool = throwing(s, "SpearHuman")
			world.key()
			world.wind()
			world.answer({ ok = true, source = "throw" })
			eq(world.hidden(tool), true, "thrown")
			eq(character:GetAttribute("EldoriaThrowing"), nil, "closed")
			world.frame(0.4)
			eq(world.atRest(character), true, "the pose is over")
			eq(world.runService.PreSimulation:connectionCount(), 0, "no layer left")
		end,
	},
	{
		name = "spear throw: the own SpearShot hides the spear without joints and after the timeout; unanswered it stays thrown",
		run = function(s)
			local world, character, tool = throwing(s, "SpearHuman")
			character:FindFirstChild("RightHand"):FindFirstChild("RightWrist"):Destroy()
			world.key()
			world.wind()
			eq(world.hidden(tool), false, "no pose: still in the hand")
			world.thrown(1)
			eq(world.hidden(tool), true, "hidden without a pose")
			world.frame(0.61)
			eq(world.hidden(tool), true, "the missing answer brings no second spear back")
			eq(character:GetAttribute("EldoriaThrowing"), nil, "closed")
			world, character, tool = throwing(s, "SpearHuman")
			world.key()
			world.wind()
			world.frame(0.61)
			eq(world.hidden(tool), false, "timeout: shown")
			world.thrown(1)
			eq(world.hidden(tool), true, "a late shot still hides it")
		end,
	},
	{
		name = "spear throw: an accept in the follow-through does not restart it",
		run = function(s)
			local answered, answeredBody = throwing(s, "SpearHuman")
			local silent, silentBody = throwing(s, "SpearHuman")
			for _, world in ipairs({ answered, silent }) do
				world.key()
				world.wind()
				world.thrown(1)
				world.frame(0.1)
			end
			answered.answer({ ok = true, source = "throw" })
			for _ = 1, 11 do
				answered.frame()
				silent.frame()
				local expected = silent.joints(silentBody)
				for part, transform in pairs(answered.joints(answeredBody)) do
					eq(transform, expected[part], part .. " as without the answer")
				end
			end
			answered.frame(0.03)
			eq(answered.atRest(answeredBody), true, "over 0.3 s after the release")
		end,
	},
	{
		name = "spear throw: a refusal and a missing answer end the held pose and keep the spear; a late answer changes nothing",
		run = function(s)
			local function sent(): (any, any, any)
				local world, character, tool = throwing(s, "SpearHuman")
				world.key()
				world.answer({ ok = true, source = "throw" }) -- of an earlier throw: not waiting yet
				eq(character:GetAttribute("EldoriaThrowing"), true, "not closed by it")
				world.frame(0.1)
				world.wind()
				eq(world.take(), "SpearThrow", "sent")
				eq(world.hidden(tool), false, "in the hand while waiting")
				return world, character, tool
			end
			local world, character, tool = sent()
			world.answer({ ok = false, source = "throw", reason = "cooldown" })
			eq(character:GetAttribute("EldoriaThrowing"), nil, "refused: closed")
			eq(world.hidden(tool), false, "refused: still the spear")
			world.frame(0.1)
			assert(world.posed(character), "still fading")
			world.frame(0.06)
			eq(world.atRest(character), true, "faded in 0.15 s")
			world, character, tool = sent()
			world.frame(0.5)
			eq(character:GetAttribute("EldoriaThrowing"), true, "waiting")
			eq(world.hidden(tool), false, "the spear waits in the hand")
			assert(world.posed(character), "the pose is held")
			world.frame(0.11)
			eq(character:GetAttribute("EldoriaThrowing"), nil, "timeout after 0.6 s")
			eq(world.hidden(tool), false, "timeout: shown")
			world.frame(0.05)
			world.answer({ ok = true, source = "throw" })
			eq(world.hidden(tool), false, "a late answer hides nothing")
			world.frame(0.11)
			eq(world.atRest(character), true, "a late answer starts no follow-through")
			world.key()
			world.wind()
			eq(world.take(), "SpearThrow", "the next throw is possible")
		end,
	},
	{
		name = "spear throw: accepted keeps the spear hidden until it leaves the character; put away, death and removal show it",
		run = function(s)
			local function sent(): (any, any, any)
				local world, character, tool = throwing(s, "SpearHuman")
				world.key()
				world.wind()
				world.thrown(1)
				eq(world.hidden(tool), true, "hidden")
				return world, character, tool
			end
			-- The answer before the removal of the Tool.
			local world, character, tool = sent()
			world.answer({ ok = true, source = "throw" })
			eq(world.hidden(tool), true, "accepted: still hidden")
			world.frame(0.7)
			eq(world.hidden(tool), true, "the timeout of an answered throw shows nothing")
			world.instance("Part", "Hat").Parent = character
			eq(world.hidden(tool), true, "nor does another child")
			tool.Parent = nil
			eq(world.hidden(tool), false, "a Tool that left keeps no trace")
			local nextTool = world.newTool("SpearHuman")
			for _, name in ipairs({ "Shaft", "Head" }) do
				world.instance("Part", name).Parent = nextTool
			end
			nextTool.Parent = character
			eq(world.hidden(nextTool), false, "the next spear is seen")
			-- Put away while the answer is open, taken out again, then refused.
			world, character, tool = sent()
			tool.Parent = nil
			eq(world.hidden(tool), false, "put away: shown")
			tool.Parent = character
			world.answer({ ok = false, source = "throw", reason = "cooldown" })
			eq(world.hidden(tool), false, "and stays so")
			world, character, tool = sent()
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			humanoid.Health = 0
			humanoid.Died:Fire()
			eq(world.hidden(tool), false, "death: shown")
			-- Removal, before and after the answer.
			for _, accepted in ipairs({ false, true }) do
				world, character, tool = sent()
				if accepted then
					world.answer({ ok = true, source = "throw" })
				end
				world.player.CharacterRemoving:Fire(character)
				eq(world.hidden(tool), false, "removal: shown")
				eq(character:GetAttribute("EldoriaThrowing"), nil, "removal: closed")
			end
		end,
	},
	{
		name = "spear flight: the own spear leaves the current hand, with the wide limit once and only while the throw is open",
		run = function(s)
			local V = s.roblox.Vector3
			local world, character = throwing(s, "SpearHuman")
			local other, body = world.join("Other", V.new(8, 3, 0))
			other.UserId = 2
			local hand, root =
				character:FindFirstChild("RightHand"), character:FindFirstChild("HumanoidRootPart")
			body:FindFirstChild("RightHand").Position = V.new(-1, 5, 0)
			-- The newest spear starts with its middle 2 studs ahead of the hand at `expected`.
			local function startsAt(expected: any, userId: number, label: string)
				world.thrown(userId)
				local children = world.workspace:GetChildren()
				local shaft = children[#children]:GetChildren()[1]
				local spec = s.modules.WeaponDefs.prototypeParts(s.modules.WeaponDefs.byId.SpearHuman)[1]
				local middle = shaft.CFrame.Position - V.new(0, 0, spec.z)
				assert((middle - (expected + V.new(0, 0, -2))).Magnitude < 1e-3, label)
			end
			local function release()
				root.Position, hand.Position = V.new(0, 3, 0), V.new(1.5, 6, -1)
				world.key()
				world.wind()
				eq(world.take(), "SpearThrow", "sent")
				hand.Position = V.new(0.5, 3, -11) -- 9 studs off the path: only the own release may be
			end
			release()
			startsAt(V.new(-1, 5, 0), 2, "another player's spear leaves that player's hand")
			startsAt(V.new(0.5, 3, -11), 1, "the own hand of the moment")
			world.thrown(1)
			local children = world.workspace:GetChildren()
			local spec = s.modules.WeaponDefs.prototypeParts(s.modules.WeaponDefs.byId.SpearHuman)[1]
			local second = children[#children]:GetChildren()[1].CFrame.Position
			assert((second - V.new(0, 5, spec.z)).Magnitude < 1e-3, "used once: then from the path")
			hand.Position = V.new(0.5, 3, -1.5)
			-- A closed throw has the 6 stud limit again: a hand 9 studs off is ignored.
			local function fromPath(label: string)
				world.thrown(1)
				local shown = world.workspace:GetChildren()
				local at = shown[#shown]:GetChildren()[1].CFrame.Position
				assert((at - V.new(0, 5, spec.z)).Magnitude < 1e-3, label)
			end
			world.answer({ ok = false, source = "throw", reason = "cooldown" })
			release()
			world.answer({ ok = false, source = "throw", reason = "cooldown" })
			fromPath("a refused throw leaves no wide limit")
			release()
			world.frame(0.61)
			fromPath("nor does a timeout")
		end,
	},
	{
		name = "spear throw: after an accepted or a lost throw X waits until the release lies 1.5 s later",
		run = function(s)
			for _, answer in ipairs({ { ok = true }, { ok = false, reason = "not_thrown" } } :: { any }) do
				local world = throwing(s, "SpearHuman")
				answer.source = "throw"
				world.key()
				world.wind()
				world.answer(answer)
				eq(world.take(), "SpearThrow", "first")
				world.frame(1.25)
				world.key()
				world.wind()
				eq(world.take(), "", "would be released too early")
				world.key()
				world.wind()
				eq(world.take(), "SpearThrow", "second")
			end
		end,
	},
	{
		name = "spear throw: a body without the joints throws all the same, without a pose",
		run = function(s)
			local world, character = throwing(s, "SpearHuman")
			local hand = character:FindFirstChild("RightHand")
			hand:FindFirstChild("RightWrist"):Destroy()
			world.key()
			world.frame(0.1)
			eq(world.posed(character), false, "no pose")
			world.wind()
			eq(world.take(), "SpearThrow", "sent")
			world.answer({ ok = true, source = "throw" })
			eq(character:GetAttribute("EldoriaThrowing"), nil, "closed")
			eq(world.runService.PreSimulation:connectionCount(), 0, "no layer")
		end,
	},
	{
		name = "spear throw and melee: X is ignored in a swing; clicks in the throw and for its 1.5 s send nothing",
		run = function(s)
			local world, character, tool = throwing(s, "SpearHuman", true)
			tool.Activated:Fire()
			world.frame()
			world.key()
			eq(character:GetAttribute("EldoriaThrowing"), nil, "X during a swing")
			world.frame(0.3)
			eq(world.take(), "CombatSwing", "the swing goes on")
			-- A click 0.35 s before the spear is ready again is buffered; X then takes its place.
			world.frame(0.4)
			tool.Activated:Fire()
			eq(#world.delayed, 1, "buffered")
			world.frame()
			world.key()
			eq(character:GetAttribute("EldoriaThrowing"), true, "started")
			for _ = 1, 11 do
				world.frame()
				tool.Activated:Fire()
			end
			world.frame(0.02)
			eq(world.take(), "SpearThrow", "neither the buffered nor a new click swings")
			tool.Activated:Fire()
			world.frame(0.3)
			eq(world.take(), "", "nor one before the answer")
			world.answer({ ok = true, source = "throw" })
			tool.Parent = nil
			local sword = world.newTool("IronSword")
			sword.Parent = character
			settle(world) -- 1 s
			sword.Activated:Fire()
			world.frame(0.2)
			eq(world.take(), "", "the server would drop a swing now")
			eq(sword:FindFirstChild("toolanim"), nil, "no slash either")
			world.frame(0.5)
			world.take()
			world.frame(1)
			sword.Activated:Fire()
			world.frame(0.2)
			eq(world.take(), "CombatSwing", "swings again after the swing time")
			-- A spear that could not land costs the swing time too.
			local lost, _, kept = throwing(s, "SpearHuman", true)
			lost.key()
			lost.wind()
			lost.answer({ ok = false, source = "throw", reason = "not_thrown" })
			lost.frame(0.5)
			kept.Activated:Fire()
			lost.frame(0.3)
			eq(lost.take(), "SpearThrow", "no swing after not_thrown")
			-- Refused without cost: a click right after it swings.
			local free, _, spear = throwing(s, "SpearHuman", true)
			free.key()
			free.wind()
			free.answer({ ok = false, source = "throw", reason = "no_weapon" })
			eq(free.take(), "SpearThrow", "sent")
			spear.Activated:Fire()
			free.frame(0.3)
			eq(free.take(), "CombatSwing", "no swing time for a refusal")
		end,
	},
	{
		name = "spear throw: the SpearShot of another player shows the throw on that character, blended in, nothing is sent",
		run = function(s)
			local V = s.roblox.Vector3
			local world, character = throwing(s, "SpearHuman")
			local other, body = world.join("Other", V.new(8, 3, 0))
			other.UserId = -2 -- test players of Studio have negative ids
			local tool = world.newTool("SpearHuman")
			tool.Parent = body
			world.thrown(-2)
			assert(world.workspace:FindFirstChild("EldoriaSpearShot"), "the flight starts at once")
			world.frame()
			local first = world.joints(body).RightUpperArm
			assert(first ~= s.roblox.CFrame.identity, "posed")
			local function turned(frame: any): number
				local _, angle = frame:ToAxisAngle()
				return math.deg(angle)
			end
			assert(turned(first) < 30, "blended in from the live pose")
			tool.Parent = nil
			world.frame(0.06)
			assert(turned(world.joints(body).RightUpperArm) > 60, "the arm is up although the Tool is gone")
			eq(world.posed(character), false, "not the own character")
			eq(body:GetAttribute("EldoriaThrowing"), nil, "no mark on others")
			world.frame(0.2)
			world.frame(0.15)
			eq(world.atRest(body), true, "over at End")
			world.thrown(-2)
			world.frame()
			body:SetAttribute("EldoriaBlocking", true)
			world.frame(0.01)
			world.frame(0.16)
			eq(world.atRest(body), true, "a raised shield fades it out, long before End")
			body:SetAttribute("EldoriaBlocking", nil)
			world.thrown(-2)
			world.frame()
			body:SetAttribute("EldoriaGuardDir", "left")
			world.frame(0.01)
			world.frame(0.16)
			eq(world.atRest(body), true, "a sword guard too")
			body:SetAttribute("EldoriaGuardDir", nil)
			world.thrown(-2)
			world.frame(0.05)
			body.Parent = nil
			eq(world.runService.PreSimulation:connectionCount(), 0, "streamed out")
			world.thrown(-2)
			settle(world)
			eq(world.take(), "", "nothing is sent")
		end,
	},
	{
		name = "spear throw: unknown, missing or malformed throwers, far ones and more than 8 get no pose; the flight is shown",
		run = function(s)
			local V = s.roblox.Vector3
			local world, character = throwing(s, "SpearHuman")
			for _, userId in ipairs({ 99, 1.5, 0 / 0, math.huge, "1", {}, false } :: { any }) do
				world.thrown(userId)
				local flight = world.workspace:FindFirstChild("EldoriaSpearShot")
				assert(flight, tostring(userId) .. ": flight")
				world.frame()
				eq(world.runService.PreSimulation:connectionCount(), 0, tostring(userId) .. ": no pose")
				world.frame(2)
			end
			world.thrown(1)
			world.frame()
			eq(world.posed(character), false, "the own throw is not replayed from the message")
			local far, distant = world.join("Far", V.new(0, 3, 200))
			far.UserId = 50
			world.thrown(50)
			world.frame()
			eq(world.posed(distant), false, "farther than 150 studs")
			local _, bare = world.join("Bare", V.new(5, 3, 0))
			world.players.GetPlayers()[3].UserId = 51
			bare:FindFirstChild("RightUpperArm"):FindFirstChild("RightShoulder"):Destroy()
			world.thrown(51)
			world.frame()
			eq(world.posed(bare), false, "no joints")
			local shown = 0
			local bodies = {}
			for index = 1, 9 do
				local player, body = world.join("P" .. index, V.new(index, 3, 0))
				player.UserId = 100 + index
				bodies[index] = body
				world.thrown(player.UserId)
			end
			world.frame(0.05)
			for _, body in ipairs(bodies) do
				shown += if world.posed(body) then 1 else 0
			end
			eq(shown, 8, "at most 8 at once")
		end,
	},
	{
		name = "spear flight: it leaves the throwing hand, joins the path within 12 studs and ends where the server said",
		run = function(s)
			local V = s.roblox.Vector3
			local world, character = throwing(s, "SpearHuman")
			local hand = character:FindFirstChild("RightHand")
			local function shaft(): any
				return world.workspace:FindFirstChild("EldoriaSpearShot"):GetChildren()[1]
			end
			local specs = s.modules.WeaponDefs.prototypeParts(s.modules.WeaponDefs.byId.SpearHuman)
			local function middle(): any
				return shaft().CFrame.Position - V.new(0, 0, specs[1].z)
			end
			hand.Position = V.new(1.5, 6, -1)
			world.thrown(1)
			assert(
				(middle() - V.new(1.5, 6, -3)).Magnitude < 1e-3,
				"the hand holds it 2 studs behind the middle"
			)
			assert((shaft().CFrame.LookVector - V.new(0, 0, -1)).Magnitude < 1e-3, "direction of the path")
			world.frame(6 / 90)
			assert((middle() - V.new(0.75, 5.5, -7.5)).Magnitude < 1e-2, "half the offset after 6 studs")
			world.frame(6 / 90)
			assert((middle() - V.new(0, 5, -12)).Magnitude < 1e-2, "on the path after 12 studs")
			world.frame(33 / 90 + 0.001)
			eq(world.workspace:FindFirstChild("EldoriaSpearShot"), nil, "same duration")
			eq(world.sounds[1].position, V.new(0, 5, -45), "same end")
			for label, position in
				pairs({ far = V.new(0, 13, -2), nan = V.new(0 / 0, 0, 0), text = "x" } :: { [string]: any })
			do
				hand.Position = position
				world.thrown(1)
				assert((middle() - V.new(0, 5, 0)).Magnitude < 1e-3, label .. " hand: from the path")
				world.frame(1)
			end
		end,
	},
	{
		name = "spear flight: thrown on the move it starts at the hand, stays ahead of it and never flies below half speed",
		run = function(s)
			local V = s.roblox.Vector3
			for label, velocity in
				pairs({
					forward = V.new(0, 0, -30),
					sideways = V.new(30, 0, 0),
					backwards = V.new(0, 0, 30),
					standing = V.new(0, 0, 0),
				} :: { [string]: any })
			do
				local world, middle, hand =
					movingThrow(s, velocity, 0.25, { V.new(0, 4.5, 0), V.new(0, 4.5, -60) })
				local last = middle()
				assert((last - (hand.Position + V.new(0, 0, -2))).Magnitude < 1e-3, label .. ": at the hand")
				local frames = 0
				while true do
					hand.Position += velocity / 60
					world.frame()
					local now = middle()
					if not now then
						break
					end
					frames += 1
					assert(last.Z - now.Z > 45 / 60 - 1e-3, label .. ": at least 45 studs/s ahead")
					assert(now.Z <= hand.Position.Z - 2 + 1e-3, label .. ": never behind the hand")
					assert(math.abs(now.X) <= math.abs(last.X) + 1e-3, label .. ": only towards the path")
					last = now
				end
				assert(frames >= 38, label .. ": the full flight was checked")
				eq(world.sounds[1].position, V.new(0, 4.5, -60), label .. ": same end")
			end
		end,
	},
	{
		name = "spear flight: on a short path the end point wins, without a step back",
		run = function(s)
			local V = s.roblox.Vector3
			for _, length in ipairs({ 5, 10, 20 }) do
				local label = length .. " studs"
				local world, middle =
					movingThrow(s, V.new(0, 0, -30), 0.25, { V.new(0, 4.5, 0), V.new(0, 4.5, -length) })
				local last = middle()
				-- The hand is 10.5 studs ahead; at most half the path is used.
				assert((last - V.new(1.5, 4.5, -length / 2)).Magnitude < 1e-3, label .. ": start")
				local step = 1 / 240
				for _ = 1, math.floor((length / 90 - 1e-3) / step) do
					world.frame(step)
					local now = middle()
					assert(last.Z - now.Z > 45 * step - 1e-3, label .. ": never slower than half")
					assert(now.Z >= -length - 1e-3, label .. ": never past the end")
					last = now
				end
				assert((last - V.new(0, 4.5, -length)).Magnitude < 0.6, label .. ": arrives at the end")
				world.frame(0.01)
				eq(middle(), nil, label .. ": same duration")
				eq(world.sounds[1].position, V.new(0, 4.5, -length), label .. ": same end")
			end
		end,
	},
	{
		name = "spear flight: a steep arc joins once and stays on the path; only the own release may be 14 studs off",
		run = function(s)
			local V = s.roblox.Vector3
			-- Up 40 studs and down again, 8 studs away: the end is near the start.
			local arc, length = {}, 0
			for index = 0, 40 do
				local share = index / 40
				arc[index + 1] = V.new(0, 4.5 + 160 * share * (1 - share), -8 * share)
				if index > 0 then
					length += (arc[index + 1] - arc[index]).Magnitude
				end
			end
			local world, middle = movingThrow(s, V.new(0, 0, -30), 0.25, arc)
			local offset = V.new(1.5, 0, -8.5) + (arc[2] - arc[1]).Unit * 2
			assert((middle() - arc[1] - offset).Magnitude < 1e-3, "at the hand")
			local off, seconds = offset.Magnitude, 0
			local join = 2 * off
			while true do
				world.frame()
				seconds += 1 / 60
				local now = middle()
				if not now then
					break
				end
				local onPath = s.modules.ShotPath.positionAt(arc, 90, seconds)
				local rest = (now - onPath).Magnitude
				assert(
					math.abs(rest - math.max(0, off * (1 - 90 * seconds / join))) < 1e-2,
					"fades along the arc"
				)
			end
			assert(seconds > length / 90 - 1e-3, "the full flight was checked")

			local straight = { V.new(0, 4.5, 0), V.new(0, 4.5, -60) }
			local _, near = movingThrow(s, V.new(0, 0, -30), 0.35, straight)
			assert((near() - V.new(1.5, 4.5, -13.5)).Magnitude < 1e-3, "13.6 studs: still the hand")
			local _, late = movingThrow(s, V.new(0, 0, -30), 0.45, straight)
			assert((late() - straight[1]).Magnitude < 1e-3, "more latency: from the path")
			local _, teleported = movingThrow(s, V.new(400, 0, 0), 0.25, straight)
			assert((teleported() - straight[1]).Magnitude < 1e-3, "teleport: from the path")
			-- Without a place of the release the limit stays 6 studs.
			local plain, character = throwing(s, "SpearHuman")
			character:FindFirstChild("RightHand").Position = V.new(1.5, 5, -6)
			plain.thrown(1)
			local shaft = plain.workspace:FindFirstChild("EldoriaSpearShot"):GetChildren()[1]
			local spec = s.modules.WeaponDefs.prototypeParts(s.modules.WeaponDefs.byId.SpearHuman)[1]
			assert((shaft.CFrame.Position - V.new(0, 5, spec.z)).Magnitude < 1e-3, "8 studs: from the path")
		end,
	},
	{
		name = "spear flight: a sent throw shows the spear of the item without one in hand, tip first, and ends with one hit sound",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newWorld(s)
			world.addRemotes(SPEAR_REMOTES)
			world.run(THROW)
			local remote = world.storage:FindFirstChild("SurvivorCoreRemotes"):FindFirstChild("SpearShot")
			eq(world.runService.Heartbeat:connectionCount(), 0, "idle: no frame work")
			local start, corner, impact = V.new(0, 5, 0), V.new(0, 5, -45), V.new(0, -40, -45)
			-- SpearGoblin and SpearBandit have a mesh; never seen in a hand, the flight shows the prototype parts.
			for _, id in ipairs({ "SpearHuman", "SpearGoblin", "SpearBandit" }) do
				world.sounds = {}
				local payload = { path = { start, corner, impact }, speed = 90, itemId = id }
				remote.OnClientEvent:Fire(payload)
				local model = world.workspace:FindFirstChild("EldoriaSpearShot")
				assert(model, id .. ": shown at once")
				local specs = s.modules.WeaponDefs.prototypeParts(s.modules.WeaponDefs.byId[id])
				local parts = model:GetChildren()
				eq(#parts, #specs, id .. ": parts")
				for index, part in ipairs(parts) do
					local spec = specs[index]
					eq(part.Name, spec.name, "name")
					eq(part.Size, V.new(spec.size.x, spec.size.y, spec.size.z), "size")
					assert((part.CFrame.Position - V.new(0, 5, spec.z)).Magnitude < 1e-3, "at the start")
					eq(part.Anchored, true, "Anchored")
					eq(part.Massless, true, "Massless")
					for _, property in ipairs({ "CanCollide", "CanQuery", "CanTouch" }) do
						eq(part[property], false, property)
					end
				end
				eq(parts[1].Color, s.modules.ItemData.Get(id).Color, "people colour")
				assert(specs[2].z < 0, "the head is in front")
				world.frame(0.25)
				local at = parts[1].CFrame
				assert((at.Position - V.new(0, 5, -22.5)).Magnitude < 1e-3, "90 studs/s")
				assert((at.LookVector - V.new(0, 0, -1)).Magnitude < 1e-3, "looks along the path")
				world.frame(0.5)
				assert((parts[1].CFrame.Position - V.new(0, -17.5, -45)).Magnitude < 1e-3, "after the corner")
				local head = V.new(0, -17.5 + specs[2].z, -45)
				assert((parts[2].CFrame.Position - head).Magnitude < 1e-3, "the head leads, now downwards")
				eq(#world.sounds, 0, "no sound in flight")
				world.frame(0.3)
				eq(model.destroyed, true, "destroyed at the impact")
				eq(world.workspace:FindFirstChild("EldoriaSpearShot"), nil, "nothing stays stuck")
				eq(world.runService.Heartbeat:connectionCount(), 0, "no frame listener left")
				eq(#world.sounds, 1, "one sound")
				eq(world.sounds[1].cue, "arrowHit", "the existing cue")
				eq(world.sounds[1].position, impact, "at the impact")
			end
			eq(world.take(), "", "nothing is sent back")
		end,
	},
	{
		name = "spear flight: the mesh seen in a hand flies, stripped, also with a late Handle; a prototype is never copied",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newWorld(s)
			world.addRemotes(SPEAR_REMOTES)
			local character = world.spawn(world.player)
			world.run(THROW)
			local function held(id: string, status: string): any
				local tool = world.newTool(id)
				tool:SetAttribute("EldoriaVisualStatus", status)
				tool.Parent = character
				local handle = world.instance("Part", "Handle")
				handle.Size = V.new(0.3, 0.3, 6)
				handle.LocalTransparencyModifier = 1
				for _, class in ipairs({
					"Trail",
					"Attachment",
					"WeldConstraint",
					"Script",
					"SurfaceAppearance",
				}) do
					world.instance(class, class).Parent = handle
				end
				handle.Parent = tool -- after the Tool, as replication may
				return handle
			end
			held("SpearHuman", "Prototype")
			eq(world.weaponCache.get("SpearHuman"), nil, "no prototype")
			local handle = held("SpearGoblin", "CodeMesh")
			local remote = world.storage:FindFirstChild("SurvivorCoreRemotes"):FindFirstChild("SpearShot")
			handle.Parent.Parent = nil -- the server removes the Tool before the shot
			remote.OnClientEvent:Fire({
				path = { V.new(0, 5, 0), V.new(0, 5, -45) },
				speed = 90,
				itemId = "SpearGoblin",
			})
			local model = world.workspace:FindFirstChild("EldoriaSpearShot")
			local parts = model:GetChildren()
			eq(#parts, 1, "the mesh alone")
			local part = parts[1]
			assert(part ~= handle, "a copy")
			eq(part.Size, V.new(0.3, 0.3, 6), "size")
			eq(part.Anchored, true, "Anchored")
			for _, property in ipairs({ "CanCollide", "CanQuery", "CanTouch" }) do
				eq(part[property], false, property)
			end
			eq(part.LocalTransparencyModifier, 0, "visible")
			eq(#part:GetChildren(), 1, "stripped")
			eq(part:GetChildren()[1].ClassName, "SurfaceAppearance", "the surface stays")
			assert((part.CFrame.Position - V.new(0, 5, 0)).Magnitude < 1e-3, "its middle on the path")
		end,
	},
	{
		name = "melee trail span: only the outer blade, narrower than before, ending at the tip",
		run = function(s)
			-- Old width: 0.385 x the part's diagonal. Sizes: IronSword mesh Handle, prototype sword Blade.
			for _, blade in ipairs({
				{ name = "IronSword", x = 0.339, y = 1.599, z = 4.696 },
				{ name = "prototype", x = 0.12, y = 0.3, z = 3.4 },
			}) do
				local old = 0.385 * math.sqrt(blade.x ^ 2 + blade.y ^ 2 + blade.z ^ 2)
				local base, tip = s.modules.TrailMarkers.bladeSpan(blade.z)
				assert(tip == blade.z / 2, blade.name .. ": ends at the tip")
				assert(tip - base > 0 and tip - base < old, blade.name .. ": narrower than before")
				assert(math.abs(tip - base - 1) < 1e-9, blade.name .. ": capped at 1 stud")
			end
			local base, tip = s.modules.TrailMarkers.bladeSpan(2)
			assert(math.abs(tip - base - 0.7) < 1e-9 and tip == 1, "short blade: 35%")
		end,
	},
	{
		name = "IronSword trail spans the registered blade and follows the existing marker window",
		run = function(s)
			local markers = s.modules.TrailMarkers
			local base, tip = markers.ironSwordSpan(4.696)
			assert(
				math.abs(base - -0.9017034221) < 1e-6 and math.abs(tip - 2.348) < 1e-9,
				"IronSword trail spans the registered blade from guard to tip"
			)
			local on = markers.next(false, "TrailOn")
			assert(on and markers.next(on, "Hit"), "Hit preserves the same trail")
			assert(not markers.next(on, "TrailOff") and not markers.next(on, "Stopped"), "stop closes window")
		end,
	},
	{
		name = "spear flight: a blocked spear lands without the hit sound, each flight for itself; only true counts",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newWorld(s)
			world.addRemotes(SPEAR_REMOTES)
			world.run(THROW)
			local remote = world.storage:FindFirstChild("SurvivorCoreRemotes"):FindFirstChild("SpearShot")
			local function sent(x: number, blocked: any)
				remote.OnClientEvent:Fire({
					path = { V.new(x, 5, 0), V.new(x, 5, -45) },
					speed = 90,
					itemId = "SpearHuman",
					blocked = blocked,
				})
			end
			sent(1, true)
			assert(world.workspace:FindFirstChild("EldoriaSpearShot"), "a blocked spear is shown")
			world.frame(1)
			eq(world.workspace:FindFirstChild("EldoriaSpearShot"), nil, "and lands")
			eq(#world.sounds, 0, "without the hit sound")
			for index, open in ipairs({ false, "true", 1 } :: { any }) do
				sent(1, open)
				world.frame(1)
				eq(#world.sounds, index, "not blocked: " .. tostring(open))
				eq(world.sounds[index].cue, "arrowHit", "the hit sound")
			end
			world.sounds = {}
			sent(1, true)
			sent(2, false)
			world.frame(1)
			eq(#world.sounds, 1, "two in the air: one sound")
			eq(world.sounds[1].position, V.new(2, 5, -45), "of the open one")
			world.player.UserId = 1
			for userId, range in pairs({ [1] = s.modules.SoundDefs.OWN_RANGE, [2] = false } :: { any }) do
				world.sounds = {}
				world.players.GetPlayerByUserId = function() end
				remote.OnClientEvent:Fire({
					path = { V.new(1, 5, 0), V.new(1, 5, -45) },
					speed = 90,
					itemId = "SpearHuman",
					userId = userId,
				})
				world.frame(1)
				eq(
					world.sounds[1].range,
					range or nil,
					"only the own spear is heard from afar, thrower " .. userId
				)
			end
		end,
	},
	{
		name = "spear flight: unusable payloads, unknown items, other weapons and far paths show nothing",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newWorld(s)
			local view = world.spearView.start()
			local near, far = V.new(0, 5, 0), V.new(0, 5, -400)
			local good = { near, V.new(0, 5, -30) }
			local function points(count: number): { any }
				local path = {}
				for index = 1, count do
					path[index] = V.new(0, 5, -index)
				end
				return path
			end
			local function ignored(label: string, payload: any)
				view.show(payload)
				eq(#world.created, 0, label .. ": nothing created")
				eq(world.runService.Heartbeat:connectionCount(), 0, label .. ": no frame work")
			end
			ignored("nil", nil)
			ignored("text", "x")
			ignored("empty", {})
			local id = "SpearHuman"
			local bad: { [string]: any } = {
				["no path"] = { speed = 90, itemId = id },
				["one point"] = { path = { near }, speed = 90, itemId = id },
				["49 points"] = { path = points(49), speed = 90, itemId = id },
				["NaN point"] = { path = { near, V.new(0 / 0, 0, 0) }, speed = 90, itemId = id },
				["infinite point"] = { path = { near, V.new(0, math.huge, 0) }, speed = 90, itemId = id },
				["absurd point"] = { path = { near, V.new(0, 0, -2e6) }, speed = 90, itemId = id },
				["text point"] = { path = { near, "x" }, speed = 90, itemId = id },
				["speed 0"] = { path = good, speed = 0, itemId = id },
				["NaN speed"] = { path = good, speed = 0 / 0, itemId = id },
				["infinite speed"] = { path = good, speed = math.huge, itemId = id },
				["no length"] = { path = { near, near }, speed = 90, itemId = id },
				["far away"] = { path = { far, V.new(0, 5, -900) }, speed = 90, itemId = id },
				["no item"] = { path = good, speed = 90 },
			}
			for label, payload in pairs(bad) do
				ignored(label, payload)
			end
			local items: { any } =
				{ "NoSuchItem", "", 5, true, {}, 0 / 0, "SpearHalberd", "SwordHumanArming", "Shortbow" }
			for _, itemId in ipairs(items) do
				ignored("item " .. tostring(itemId), { path = good, speed = 90, itemId = itemId })
			end
			local camera = world.workspace.CurrentCamera
			world.workspace.CurrentCamera = nil
			ignored("no camera", { path = good, speed = 90, itemId = id })
			world.workspace.CurrentCamera = camera
			view.show({ path = points(48), speed = 90, itemId = id })
			assert(#world.created > 0, "control: 48 points are shown")
			world.frame(2)
			eq(world.workspace:FindFirstChild("EldoriaSpearShot"), nil, "ends without an impact callback")
		end,
	},
	{
		name = "spear flight: at most 8 at once, one more removes the oldest silently; stop removes all and stays off",
		run = function(s)
			local V = s.roblox.Vector3
			local world = newWorld(s)
			eq(world.runService.Heartbeat:connectionCount(), 0, "requiring the view does nothing")
			local landed = {}
			local view = world.spearView.start(function(position: any)
				table.insert(landed, position)
			end)
			local function flying(): { any }
				local out = {}
				for _, child in ipairs(world.workspace:GetChildren()) do
					if child.Name == "EldoriaSpearShot" then
						table.insert(out, child)
					end
				end
				return out
			end
			local function throw(x: number)
				local path = { V.new(x, 5, 0), V.new(x, 5, -90) }
				view.show({ path = path, speed = 90, itemId = "SpearHuman" })
			end
			for index = 1, 8 do
				throw(index)
				world.frame(0.01)
			end
			local first = flying()
			eq(#first, 8, "8 spears")
			throw(9)
			throw(10)
			eq(#flying(), 8, "never more than 8")
			assert(
				first[1].destroyed and first[2].destroyed and not first[3].destroyed,
				"the oldest two left"
			)
			eq(#landed, 0, "a removed one did not land")
			eq(world.runService.Heartbeat:connectionCount(), 1, "one frame listener for all")
			world.frame(2)
			eq(#flying(), 0, "all landed")
			eq(#landed, 8, "each once")
			throw(1)
			throw(2)
			view.stop()
			eq(#flying(), 0, "stop removes all")
			eq(world.runService.Heartbeat:connectionCount(), 0, "listener removed")
			throw(3)
			view.stop()
			eq(#flying(), 0, "off after stop")
			eq(#landed, 8, "stop is no landing")
		end,
	},
	{
		name = "spear flight: the own character leaving clears the sky without a sound; the next throw is shown again",
		run = function(s)
			local V = s.roblox.Vector3
			local world, character = throwing(s, "SpearHuman")
			local remote = world.storage:FindFirstChild("SurvivorCoreRemotes"):FindFirstChild("SpearShot")
			local function sent()
				local path = { V.new(0, 5, 0), V.new(0, 5, -45) }
				remote.OnClientEvent:Fire({ path = path, speed = 90, itemId = "SpearElf" })
			end
			world.key()
			eq(world.workspace:FindFirstChild("EldoriaSpearShot"), nil, "no local prediction")
			sent()
			local model = world.workspace:FindFirstChild("EldoriaSpearShot")
			assert(model, "shown")
			world.player.CharacterRemoving:Fire(character)
			eq(model.destroyed, true, "cleared")
			eq(world.runService.Heartbeat:connectionCount(), 0, "no frame listener")
			world.frame(1)
			eq(#world.sounds, 0, "no sound")
			world.spawn(world.player)
			sent()
			assert(world.workspace:FindFirstChild("EldoriaSpearShot"), "shown after the respawn")
			eq(remote.OnClientEvent:connectionCount(), 1, "still one listener")
		end,
	},
	{
		name = "spear flight source guards: Heartbeat only, no remote, no physics, no decision, no pickup",
		run = function(s)
			local code = string.gsub(string.gsub(s.read(SPEAR_VIEW), "%-%-%[%[.-%]%]", ""), "%-%-[^\n]*", "")
			local function has(needle: string): boolean
				return string.find(code, needle, 1, true) ~= nil
			end
			assert(has("RunService.Heartbeat:Connect("), "Heartbeat")
			for _, needle in ipairs({
				"RenderStepped",
				"BindToRenderStep",
				"PreSimulation",
				".Transform",
				"HumanoidRootPart",
				"Character",
				"FireServer",
				"OnClientEvent",
				"SurvivorCoreRemotes",
				"TakeDamage",
				"Raycast(",
				"BowConfig",
				"IsStudio",
				"task.",
				"LinearVelocity",
				"ProximityPrompt",
				'"Tool"',
				"SetAttribute",
			}) do
				assert(not has(needle), "must not contain " .. needle)
			end
			local _, writes = string.gsub(code, "%.CFrame%s*=[^=]", "")
			eq(writes, 1, "one CFrame write")
			assert(has("entry.part.CFrame = "), "and it is a spear part")
		end,
	},
	{
		name = "spear client source guards: one intent, the answer is only read, no yield before the start",
		run = function(s)
			local code = string.gsub(string.gsub(s.read(THROW), "%-%-%[%[.-%]%]", ""), "%-%-[^\n]*", "")
			for _, needle in ipairs({
				"CombatSwing",
				"TakeDamage",
				"BowConfig",
				"IsStudio",
				"MouseBehavior",
				"task.wait",
				"shotRemote:FireServer",
				"resultRemote:FireServer",
				".Transform",
				"PreSimulation",
				"CharacterJointWriter.new",
			}) do
				assert(not string.find(code, needle, 1, true), "must not contain " .. needle)
			end
			local _, sends = string.gsub(code, ":FireServer%(", "")
			eq(sends, 1, "one intent, no cosmetic event")
			assert(string.find(code, "throwRemote:FireServer(point)", 1, true), "only the aim point")
			-- Deliberate since the throw pose: CombatResult is listened to, for the pose and the swing time.
			local _, answers = string.gsub(code, "resultRemote%.OnClientEvent:Connect%(", "")
			eq(answers, 1, "one answer listener")
			local _, results = string.gsub(code, "CombatResult", "")
			eq(results, 1, "and only the remote itself is looked up")
			assert(
				string.find(code, "shotRemote.OnClientEvent:Connect(function(payload)", 1, true)
					and string.find(code, "flights.show(payload, ", 1, true),
				"the flight comes from the server's message"
			)
			local outside = string.gsub(code, "\nlocal function start%(.-\nend\n", "\n")
			assert(#outside < #code, "start found")
			assert(not string.find(outside, "WaitForChild", 1, true), "no wait before the start")
			assert(not string.find(outside, "require(", 1, true), "nothing loaded before the start")
		end,
	},
	{
		name = "throw pose view source guards: the shared writer only, no remote, no decision, no frame loop of its own",
		run = function(s)
			local code =
				string.gsub(string.gsub(s.read(THROW_POSE_VIEW), "%-%-%[%[.-%]%]", ""), "%-%-[^\n]*", "")
			local function has(needle: string): boolean
				return string.find(code, needle, 1, true) ~= nil
			end
			assert(has("CharacterJointWriter.forCharacter("), "shared writer")
			local _, layers = string.gsub(code, ":addLayer%(", "")
			eq(layers, 1, "one layer")
			assert(not string.find(code, "swing%s*="), "no swing field: the layer is no melee swing")
			for _, needle in ipairs({
				"CharacterJointWriter.new",
				".Transform",
				"PreSimulation",
				"Heartbeat",
				"RenderStepped",
				"FireServer",
				"OnClientEvent",
				"SurvivorCoreRemotes",
				"SetAttribute",
				"task.",
				"AutoRotate",
				"IsStudio",
			}) do
				assert(not has(needle), "must not contain " .. needle)
			end
			assert(not string.find(code, "%.CFrame%s*=[^=]"), "no part is moved")
		end,
	},
	{
		name = "bow client source guards: shared writer, no wait for the remotes, no second rotation, no melee or hit logic",
		run = function(s)
			local code = string.gsub(string.gsub(s.read(BOW), "%-%-%[%[.-%]%]", ""), "%-%-[^\n]*", "")
			local function has(needle: string): boolean
				return string.find(code, needle, 1, true) ~= nil
			end
			assert(has("CharacterJointWriter.forCharacter("), "shared writer")
			for _, needle in ipairs({
				"CharacterJointWriter.new",
				".Transform",
				"PreSimulation",
				"RenderStepped",
				"BindToRenderStep",
				"AutoRotate",
				"MouseBehavior",
				"CombatSwing",
				"CombatResult",
				"TakeDamage",
				"BowConfig",
				"IsStudio",
				":WaitForChild(REMOTES_FOLDER",
				'WaitForChild("BowDraw',
				'WaitForChild("BowRelease',
				'WaitForChild("BowState',
				'WaitForChild("BowShot',
				"task.wait",
			}) do
				assert(not has(needle), "must not contain " .. needle)
			end
			assert(not string.find(code, "%.CFrame%s*=[^=]"), "no rotation writer")
			-- everything outside start() runs in production and must not yield
			local outside = string.gsub(code, "\nlocal function start%(.-\nend\n", "\n")
			assert(#outside < #code, "start found")
			assert(not string.find(outside, "WaitForChild", 1, true), "no wait before the start")
			assert(not string.find(outside, "require(", 1, true), "nothing loaded before the start")
		end,
	},
	{
		name = "spell cast client: inert without the remote folder, starts when it appears",
		run = function(s)
			local world = casting(s, false)
			world.key("Q")
			world.key("T")
			eq(#world.sent, 0, "nothing sent")
			eq(#world.created, 0, "no gui")
			eq(world.controls.listeners("castSpell"), 0, "no input listener")
			world.addSpellRemotes()
			world.key("Q")
			eq(#world.sent, 1, "one cast after the folder appeared")
		end,
	},
	{
		name = "spell cast client: Q sends spell and clamped aim, shows nothing by itself, waits between casts",
		run = function(s)
			local world, character = casting(s)
			world.key("Q")
			world.key("Q")
			eq(#world.sent, 1, "one cast")
			eq(world.sent[1].name, "Cast", "remote")
			eq(world.sent[1].args[1], "ember_lance", "first spell")
			local root = character:FindFirstChild("HumanoidRootPart").Position
			assert((world.sent[1].args[2] - root).Magnitude <= 120.01, "inside the range")
			eq(#world.effects, 0, "the effect waits for the server")
			world.frame(1.7)
			world.key("Q")
			eq(#world.sent, 2, "after the interval")
		end,
	},
	{
		name = "spell cast client: start preloads exactly the ember_lance own texture ids and the shared spell texture ids",
		run = function(s)
			local world = casting(s)
			local wanted = {}
			for _, id in pairs(s.modules.SpellEmberDefs.ownTextures) do
				table.insert(wanted, id)
			end
			assert(#wanted > 0, "own textures exist")
			for _, id in pairs(s.modules.SpellTextureDefs.textures) do
				table.insert(wanted, id)
			end
			assert(#wanted == 7 + 19, "7 ember ids and 19 shared ids")
			local got = table.clone(world.preloaded)
			table.sort(wanted)
			table.sort(got)
			eq(#got, #wanted, "same count")
			for index, id in ipairs(wanted) do
				eq(got[index], id, "preloaded id " .. index)
			end
		end,
	},
	{
		name = "spell cast client: T selects and names the next spell; ground spells land on the floor, wards on the caster",
		run = function(s)
			local world, character = casting(s)
			local gui = world.player:FindFirstChild("PlayerGui"):FindFirstChild("EldoriaSpellName")
			local label = gui:FindFirstChild("TextLabel")
			eq(gui.Enabled, false, "hidden")
			local root = character:FindFirstChild("HumanoidRootPart").Position
			for _, id in ipairs(s.modules.SpellCatalog.IDS) do
				world.frame(2)
				world.key("Q")
				local call = world.sent[#world.sent]
				eq(call.args[1], id, "cast")
				local mode = s.modules.SpellCastRules.AIM[id]
				if mode == "ground" then
					assert(math.abs(call.args[2].Y) < 0.01, id .. " on the floor")
				elseif mode == "self" then
					eq(call.args[2], root, id .. " at the caster")
				end
				world.key("T")
				eq(gui.Enabled, true, "name shown")
			end
			eq(label.Text, "Ember Lance", "back at the first")
			eq(#world.sent, 13, "T sends nothing")
			world.key("T")
			world.frame(1)
			world.key("T")
			world.frame(1)
			eq(gui.Enabled, true, "the newer name stays its full time")
			world.frame(0.6)
			eq(gui.Enabled, false, "then goes")
			world.noFloor = true
			world.frame(2)
			world.key("Q")
			eq(#world.sent, 14, "no floor: still a cast at the aim point")
		end,
	},
	{
		name = "spell cast client: keys are ignored while typing, with a panel, Alt, no staff, block, lock or death",
		run = function(s)
			local world, character, tool = casting(s)
			local function silent(label: string)
				world.key("Q")
				world.key("T")
				eq(#world.sent, 0, label)
				eq(world.created[1].Enabled, false, label .. ": no name")
			end
			world.input.textBox = {}
			silent("text box")
			world.input.textBox = nil
			world.input.alt = true
			silent("Alt")
			world.input.alt = false
			local panel = world.instance("Frame", "Panel")
			panel.Visible = true
			world.panels = { panel }
			silent("panel")
			panel.Visible = false
			tool.Parent = nil
			world.newTool("IronSword").Parent = character
			silent("no staff")
			character:FindFirstChildOfClass("Tool").Parent = nil
			tool.Parent = character
			character:SetAttribute("EldoriaBlocking", true)
			world.key("Q")
			character:SetAttribute("EldoriaBlocking", nil)
			character:SetAttribute("EldoriaActionLockUntil", world.workspace.GetServerTimeNow() + 1)
			world.key("Q")
			eq(#world.sent, 0, "block and action lock")
			world.frame(2)
			character:FindFirstChildOfClass("Humanoid").Health = 0
			silent("dead")
			character:FindFirstChildOfClass("Humanoid").Health = 100
			world.key("Q")
			eq(#world.sent, 1, "works again")
		end,
	},
	{
		name = "special: D-pad up casts with a staff and throws with a spear, also without a mouse, not with an open panel",
		run = function(s)
			local world = casting(s)
			world.controls.prefer("Gamepad")
			local panel = world.instance("Frame", "Panel")
			panel.Visible = true
			world.panels = { panel }
			world.key("DPadUp")
			eq(#world.sent, 0, "open panel")
			panel.Visible = false
			world.key("DPadUp")
			eq(#world.sent, 1, "cast")
			world.key("DPadRight")
			world.frame(1.7)
			world.key("DPadUp")
			assert(world.sent[2].args[1] ~= world.sent[1].args[1], "D-pad right selects the next spell")
			local other = throwing(s, "SpearHuman")
			other.controls.prefer("Gamepad")
			other.key("DPadUp")
			other.wind()
			eq(other.take(), "SpearThrow", "throw")
		end,
	},
	{
		name = "spell cast client: a broadcast plays effect and pose for the own and another character, bad ones nothing",
		run = function(s)
			local world, character, tool = casting(s)
			local other, body = world.join("Other", s.roblox.Vector3.new(8, 3, 0))
			other.UserId = 2
			local staff = world.dress(body)
			world.show(1)
			world.show(2, "grove_bloom")
			world.frames(6)
			assert(world.casts(character) and world.casts(body), "both posed")
			local mine, theirs = world.effects[1].context, world.effects[2].context
			eq(mine.owner, 1, "owner")
			eq(mine.seed, 9, "seed")
			eq(mine.from, tool, "from the staff")
			eq(mine.groundY, 0, "ground")
			eq(theirs.owner, 2, "other owner")
			eq(theirs.from, staff, "other staff")
			eq(#theirs.targets, 2, "the caster and the near own player")
			world.frames(80) -- the ember_lance clip is 1.2 s plus its fade-out
			assert(not world.casts(character) and not world.casts(body), "both released")
			eq(#world.sent, 0, "a pose sends nothing")
			eq(#world.sounds, 0, "and makes no sound")
			world.shown.OnClientEvent:Fire(nil)
			world.show(1, "nope")
			eq(#world.effects, 2, "malformed")
		end,
	},
	{
		name = "spell cast client: every spell plays its own clip (spellCast), ember_lance as step 1, storm_thread as step 2",
		run = function(s)
			local world, character = casting(s)
			local writer =
				world.moduleOf[world.scripts:FindFirstChild("CharacterJointWriter")].forCharacter(character)
			world.show(1)
			local run = writer:swing()
			assert(run ~= nil, "posed")
			eq(run.weaponType, "spellCast", "ember_lance clip")
			eq(run.stepIndex, 1, "its step")
			world.frames(40) -- 0.67 s: past the release at 0.55 s, the clip still runs (the generic cast is over at 0.5 s)
			assert(world.casts(character), "still casting")
			world.frames(60)
			assert(not world.casts(character), "over")
			eq(writer:swing(), nil, "no layer left")
			world.show(1, "storm_thread")
			run = writer:swing()
			assert(run ~= nil, "posed")
			eq(run.weaponType, "spellCast", "storm_thread has its own clip too")
			eq(run.stepIndex, 2, "its step")
			eq(run.duration, 0.9, "its duration (Hit 0.3 s + 0.6 s)")
		end,
	},
	{
		name = "spell cast client: a missing caster, character or Tool never raises; placed spells still show",
		run = function(s)
			local world, character, tool = casting(s)
			world.show(99)
			eq(#world.effects, 0, "unknown player: no lance")
			world.show(99, "shard_rain")
			eq(#world.effects, 1, "but the rain")
			tool.Parent = nil
			world.show(1)
			eq(
				world.effects[2].context.from,
				character:FindFirstChild("HumanoidRootPart").Position,
				"no Tool"
			)
			world.frames(3)
			assert(not world.casts(character), "no Tool, no pose")
			character.Parent = nil
			world.show(1)
			eq(#world.effects, 2, "streamed out")
		end,
	},
	{
		name = "spell cast client: tool removal, block, action lock and death end the pose, removal ends the session",
		run = function(s)
			local ends: { [string]: (any, any, any) -> () } = {
				tool = function(_world, _character, tool)
					tool.Parent = nil
				end,
				block = function(_world, character)
					character:SetAttribute("EldoriaBlocking", true)
				end,
				lock = function(world, character)
					character:SetAttribute("EldoriaActionLockUntil", world.workspace.GetServerTimeNow() + 1)
				end,
				death = function(_world, character)
					character:FindFirstChildOfClass("Humanoid").Health = 0
				end,
				removal = function(world, character)
					world.player.CharacterRemoving:Fire(character)
					character.Parent = nil
				end,
			}
			for name, stop in pairs(ends) do
				local world, character, tool = casting(s)
				world.show(1)
				world.frames(6)
				assert(world.casts(character), name .. ": posed")
				stop(world, character, tool)
				world.frame()
				eq(world.runService.PreSimulation:connectionCount(), 0, name .. ": no layer left")
				if name == "removal" then
					eq(world.player.CharacterRemoving:connectionCount(), 0, "session connections gone")
				end
			end
			local world, character = casting(s)
			character:SetAttribute("EldoriaBlocking", true)
			world.show(1)
			world.frames(6)
			assert(not world.casts(character), "no pose behind a shield")
			eq(#world.effects, 1, "the effect still plays")
		end,
	},
	{
		name = "spell cast client: a melee swing wins over the cast pose in both orders and keeps its trail",
		run = function(s)
			local world, character, tool = casting(s)
			local scripts = world.scripts
			local writers = world.moduleOf[scripts:FindFirstChild("CharacterJointWriter")]
			local animators = world.moduleOf[scripts:FindFirstChild("MeleeAnimator")]
			local writer = writers.forCharacter(character)
			local swing = animators.new(
				character,
				function() end,
				function() end,
				nil,
				{ report = function() end }
			)
			local trail = tool:FindFirstChild("Blade"):FindFirstChild("EldoriaMeleeTrail")

			-- LMB during a cast: the swing layer lies above at once; the server's counter then ends the cast.
			world.show(1)
			world.frames(6)
			swing:playRemote(tool, "staff", 1, writer)
			eq(#writer.layers, 2, "cast and swing")
			local running = writer:swing()
			eq(running, swing.procedural, "the swing is on top")
			world.frames(7)
			eq(trail.Enabled, true, "swing trail on")
			character:SetAttribute("EldoriaSwingSeq", 1)
			eq(#writer.layers, 1, "cast gone")
			eq(writer:swing(), running, "swing goes on")
			eq(trail.Enabled, true, "its trail too")

			-- A cast during the swing: effect, but no pose.
			world.show(1)
			eq(#writer.layers, 1, "no cast layer")
			eq(writer:swing(), running, "still the swing")
			eq(#world.effects, 2, "both effects")
			world.frames(60)
			eq(#writer.layers, 0, "swing over")
			world.show(1)
			eq(#writer.layers, 1, "the next cast is posed again")
		end,
	},
	{
		name = "bow ammo: the chosen arrow lies on the string and flies as its mesh, the server's id wins",
		run = function(s)
			local world, character, tool = equipped(s, "Shortbow")
			stringed(s, world, character, tool)
			local meshes = world.instance("Folder", "EldoriaAmmoMeshes")
			for id, length in pairs({ Arrow = 2.7, WarArrow = 2.8 }) do
				local mesh = world.instance("Part", id)
				mesh.Size = s.roblox.Vector3.new(0.1, 0.1, length)
				mesh.Anchored = true
				mesh.Parent = meshes
			end
			meshes.Parent = world.storage
			local function long(part: any, length: number, label: string)
				assert(math.abs(part.Size.Z - length) < 1e-3, label .. ": " .. tostring(part.Size.Z))
			end
			world.player:SetAttribute("EldoriaTestArrow", "WarArrow")
			world.button(true)
			world.state("drawing")
			world.frame(0.6)
			long(world.workspace:FindFirstChild("EldoriaNockedArrow"), 2.8, "on the string")
			world.frame(1)
			world.button(false)
			eq(#inFlight(world), 1, "predicted")
			long(inFlight(world)[1], 2.8, "predicted")

			local view = world.view.start()
			local V = s.roblox.Vector3
			local path = { V.new(0, 5, 0), V.new(0, 5, -100) }
			local before = #inFlight(world)
			local shot = view.predict(s.roblox.CFrame.new(0, 5, 0), V.new(0, 5, -100), 50, 1, "WarArrow")
			view.show({ path = path, speed = 50, ammoId = "Arrow" }, 0, nil, shot)
			eq(#inFlight(world), before + 1, "one arrow")
			long(shot.part, 2.7, "corrected")
			view.show({ path = path, speed = 50, ammoId = "FireArrow" }, 0)
			long(inFlight(world)[before + 2], 2.6, "no mesh: the wooden arrow")
			view.show({ path = path, speed = 50 }, 0)
			long(inFlight(world)[before + 3], 2.6, "no id: the wooden arrow")
			view.stop()
		end,
	},
}

-- The fake client world for other case files (DirectionalClientCases); the runner only iterates the list part.
local exported: any = cases
exported.kit = { newWorld = newWorld }

return exported
