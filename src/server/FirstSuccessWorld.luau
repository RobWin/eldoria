--!strict
--[[
	Roblox wiring of the starter mission "Erster Erfolg" (issue #443, first slice). A player who has just started a
	run in a realm place finds, 30 to 36 studs away, a cart with a bandit beside it and a chest behind it. The
	bandit dies, the chest opens for this player alone and gives one fixed reward (no roll, once per player and
	server session). The pure state is FirstSuccessRules, the spots are FirstSuccessPlacement; this module only
	makes the instances, connects them and removes every one of them again.

	Driven by ExpeditionWorld (a pcall wrapped hook each): onRunStarted when a run begins, onRunEnded when it ends
	(extracted, dead, aborted), onLeave when the player leaves. One encounter per player; everything of it (guard,
	chest, cart, ContainerAccess entry, lock, connections) goes with the run. With the mission off (FirstSuccessConfig)
	start() returns an inert handle and creates nothing at all.

	deps:
	  role, isStudio
	  makeEnemy(config, position, post) -> (model?, adoptFailed?, noGround?)    EldoriaServer.makeEnemy
	  isAlive(model) -> boolean                       EldoriaServer.isAliveEnemy (the 1 s guard watch)
	  bandit                                          the Bandit archetype; never changed, a copy is made
	  figuresSettled(template) -> boolean             FigureLibrary.settled
	  now() -> number                                 monotonic seconds (os.clock)
	  log(text)
	  equipArrived(player, slot, itemId) -> boolean   SurvivorCorePort.equipArrived (puts the reward on; optional)
	After the loot the way home appears: the Lantern Bridge (FirstSuccessPlacement.exit) with lanterns on the way. Its
	prompt sends the same request as every other extraction point (bind) and extractPoint(player) makes ExpeditionWorld
	accept the place for the owner alone; nothing is granted or saved here. Without a free spot there is no bridge.

	The client reads three player attributes: EldoriaMissionStep ("guard" | "chest" | "exit" | "exit_far" | nil),
	EldoriaMissionTarget (Vector3: the guard post, then the chest this player opens; nil otherwise) and
	EldoriaMissionResult (the item id that left with an extraction, until the next run start).
	The switch of the mini tutorial (attribute EldoriaTutorial, its remote) is TutorialSetting, started here.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local FirstSuccessConfig = require(Eldoria:WaitForChild("FirstSuccessConfig"))
local FirstSuccessRules = require(Eldoria:WaitForChild("FirstSuccessRules"))
local LoadReadiness = require(Eldoria:WaitForChild("LoadReadiness"))
local Loc = require(Eldoria:WaitForChild("Loc"))
local CampGuards = require(script.Parent.CampGuards)
local ContainerAccess = require(script.Parent.ContainerAccess)
local FallDamage = require(script.Parent.FallDamage)
local FirstSuccessGuardWatch = require(script.Parent.FirstSuccessGuardWatch)
local FirstSuccessPlacement = require(script.Parent.FirstSuccessPlacement)
local GroundProbe = require(script.Parent.GroundProbe)
local LootContainerService = require(script.Parent.LootContainerService)
local RealmLayout = require(script.Parent.RealmLayout)
local RealmRules = require(script.Parent.RealmRules)
local RealmWorld = require(script.Parent.RealmWorld)
local TutorialSetting = require(script.Parent.TutorialSetting)

local STEP_ATTRIBUTE = "EldoriaMissionStep"
local RESULT_ATTRIBUTE = "EldoriaMissionResult"
local TARGET_ATTRIBUTE = FirstSuccessConfig.TARGET_ATTRIBUTE
local FIGURE_POLL_SECONDS = 0.25
local CHEST_REMOVE_DELAY = 3
local GUARD_POST_RADIUS = 14
local RESERVE_CHEST_RADIUS = 3
local RESERVE_CART_RADIUS = 4
local RESERVE_GUARD_RADIUS = 3
local RESERVE_EXIT_RADIUS = 8
local WOOD = Color3.fromRGB(112, 78, 48)
local DARK_WOOD = Color3.fromRGB(78, 54, 34)
local LANTERN_GLOW = Color3.fromRGB(255, 190, 95)

export type Handle = {
	enabled: boolean,
	bind: (ports: any) -> (), -- { requestExtract(player), pointChanged(player) } of ExpeditionWorld
	onRunStarted: (player: any) -> (),
	onRunEnded: (player: any, outcome: any?, lots: any?) -> (),
	extractPoint: (player: any) -> any, -- { x, y, z } of this player's Lantern Bridge, or nil
	onLeave: (player: any) -> (),
	shutdown: () -> (),
}

local FirstSuccessWorld = {}

local function inertHandle(): Handle
	return {
		enabled = false,
		bind = function(_ports: any) end,
		onRunStarted = function(_player: any) end,
		onRunEnded = function(_player: any, _outcome: any?, _lots: any?) end,
		extractPoint = function(_player: any): any
			return nil
		end,
		onLeave = function(_player: any) end,
		shutdown = function() end,
	}
end

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.Parent = parent
	return p
end

-- The cart from simple parts: bed, side boards, two wheels, a shaft and two sacks. `frame` stands on the ground
-- with its X axis across and its Z axis along the long side.
local function buildCart(frame: CFrame): Model
	local cart = Instance.new("Model")
	cart.Name = "FirstSuccessCart"
	local wood, dark = WOOD, DARK_WOOD
	part(cart, "Bed", Vector3.new(3.6, 0.5, 6), frame * CFrame.new(0, 1.9, 0), wood, Enum.Material.WoodPlanks)
	for _, side in ipairs({ -1, 1 }) do
		part(
			cart,
			"Side",
			Vector3.new(0.3, 1.2, 6),
			frame * CFrame.new(side * 1.65, 2.75, 0),
			dark,
			Enum.Material.WoodPlanks
		)
		local wheel = part(
			cart,
			"Wheel",
			Vector3.new(0.4, 3.2, 3.2),
			frame * CFrame.new(side * 2, 1.6, 0.4),
			dark,
			Enum.Material.Wood
		)
		wheel.Shape = Enum.PartType.Cylinder
		part(
			cart,
			"Shaft",
			Vector3.new(0.3, 0.3, 3.4),
			frame * CFrame.new(side * 0.9, 1.7, -4.4),
			dark,
			Enum.Material.Wood
		)
	end
	part(
		cart,
		"Sack",
		Vector3.new(1.6, 1.4, 1.6),
		frame * CFrame.new(-0.7, 3.3, 1.2),
		Color3.fromRGB(150, 128, 92),
		Enum.Material.Fabric
	)
	part(
		cart,
		"Sack",
		Vector3.new(1.4, 1.2, 1.4),
		frame * CFrame.new(0.8, 3.2, -1),
		Color3.fromRGB(140, 118, 84),
		Enum.Material.Fabric
	)
	return cart
end

type ChestBuilt = { model: Model, body: Part, lid: Part, prompt: ProximityPrompt }

local function buildChest(bottom: Vector3, facing: Vector3, localeId: any): ChestBuilt
	local chest = Instance.new("Model")
	chest.Name = "FirstSuccessChest"
	local centre = bottom + Vector3.new(0, 1.25, 0)
	-- Its front (+Z) looks toward the start.
	local frame = CFrame.lookAt(centre, centre - facing)
	local body = part(
		chest,
		"Body",
		Vector3.new(4.5, 2.5, 3),
		frame,
		Color3.fromRGB(105, 70, 45),
		Enum.Material.WoodPlanks
	)
	local lid = part(
		chest,
		"Lid",
		Vector3.new(4.7, 1.1, 3.2),
		frame * CFrame.new(0, 1.8, 0),
		Color3.fromRGB(80, 52, 32),
		Enum.Material.WoodPlanks
	)
	part(chest, "Band", Vector3.new(1, 2.7, 3.2), frame, Color3.fromRGB(160, 130, 60), Enum.Material.Metal)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = Loc.format("mission.first.chest_action", nil, localeId) or "Open"
	prompt.ObjectText = Loc.format("mission.first.chest_object", nil, localeId) or "Treasure chest"
	prompt.HoldDuration = 0.8
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 8
	prompt.Parent = body
	return { model = chest, body = body, lid = lid, prompt = prompt }
end

-- Scenery that never blocks a step, a ray or a hit.
local function ghost(p: BasePart)
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
end

local function glow(parent: Instance, position: Vector3, size: number, range: number)
	local glass =
		part(parent, "Lantern", Vector3.one * size, CFrame.new(position), LANTERN_GLOW, Enum.Material.Neon)
	ghost(glass)
	local light = Instance.new("PointLight")
	light.Color = LANTERN_GLOW
	light.Brightness = 1.6
	light.Range = range
	light.Parent = glass
	local cap = part(
		parent,
		"LanternCap",
		Vector3.new(size + 0.3, 0.25, size + 0.3),
		CFrame.new(position + Vector3.new(0, size / 2 + 0.1, 0)),
		DARK_WOOD,
		Enum.Material.Wood
	)
	ghost(cap)
end

-- A small lantern on a post, beside the way.
local function buildPathLantern(parent: Instance, ground: Vector3)
	ghost(
		part(
			parent,
			"LanternPost",
			Vector3.new(0.35, 3.6, 0.35),
			CFrame.new(ground + Vector3.new(0, 1.7, 0)),
			DARK_WOOD,
			Enum.Material.Wood
		)
	)
	glow(parent, ground + Vector3.new(0, 3.9, 0), 0.8, 16)
end

local function textLabel(parent: Instance, text: string)
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.Text = text
	label.TextColor3 = Color3.fromRGB(255, 226, 160)
	label.TextStrokeTransparency = 0.4
	label.TextScaled = true
	label.TextWrapped = true
	label.Parent = parent
end

-- The sign near the start; its written side (front, -Z) looks at `start`.
local function buildSign(ground: Vector3, start: Vector3, text: string): Model
	local sign = Instance.new("Model")
	sign.Name = "FirstSuccessSign"
	local frame = CFrame.lookAt(ground, Vector3.new(start.X, ground.Y, start.Z))
	ghost(
		part(
			sign,
			"Post",
			Vector3.new(0.4, 4, 0.4),
			frame * CFrame.new(0, 1.9, 0.3),
			DARK_WOOD,
			Enum.Material.Wood
		)
	)
	local board = part(
		sign,
		"Board",
		Vector3.new(5, 2, 0.3),
		frame * CFrame.new(0, 3.4, 0),
		WOOD,
		Enum.Material.WoodPlanks
	)
	ghost(board)
	local surface = Instance.new("SurfaceGui")
	surface.Face = Enum.NormalId.Front
	surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surface.PixelsPerStud = 60
	surface.Parent = board
	textLabel(surface, text)
	return sign
end

-- The Lantern Bridge: a low deck, two arches with four lanterns, the name above it and the one prompt.
local function buildExit(exit: FirstSuccessPlacement.Exit, localeId: any): (Model, ProximityPrompt)
	local model = Instance.new("Model")
	model.Name = "LanternBridge"
	local at = exit.position
	local ground = Vector3.new(at.x, at.y, at.z)
	local frame = CFrame.lookAt(ground, ground + Vector3.new(exit.heading.x, 0, exit.heading.z))
	local halfLength = FirstSuccessPlacement.EXIT_HALF_LENGTH
	-- The deck reaches down to the lowest ground, so it never floats.
	local top, bottom = 0.35, exit.lowest - at.y - 0.3
	part(
		model,
		"Deck",
		Vector3.new(6, top - bottom, halfLength * 2),
		frame * CFrame.new(0, (top + bottom) / 2, 0),
		WOOD,
		Enum.Material.WoodPlanks
	)
	for _, along in ipairs({ -1, 1 }) do
		local z = along * (halfLength - 0.5)
		for _, side in ipairs({ -1, 1 }) do
			part(
				model,
				"Post",
				Vector3.new(0.6, 8 - bottom, 0.6),
				frame * CFrame.new(side * 3, (8 + bottom) / 2, z),
				DARK_WOOD,
				Enum.Material.Wood
			)
			glow(model, (frame * CFrame.new(side * 2.2, 6.6, z)).Position, 0.9, 20)
		end
		part(
			model,
			"Beam",
			Vector3.new(7.4, 0.6, 0.7),
			frame * CFrame.new(0, 8, z),
			DARK_WOOD,
			Enum.Material.Wood
		)
	end
	for _, side in ipairs({ -1, 1 }) do
		part(
			model,
			"Rail",
			Vector3.new(0.3, 0.3, halfLength * 2 - 1.6),
			frame * CFrame.new(side * 3, 2.6, 0),
			DARK_WOOD,
			Enum.Material.Wood
		)
	end
	local spot = part(
		model,
		"ExitSpot",
		Vector3.one,
		frame * CFrame.new(0, 3, 0),
		LANTERN_GLOW,
		Enum.Material.SmoothPlastic
	)
	spot.Transparency = 1
	ghost(spot)
	local name = Loc.format("mission.first.exit_name", nil, localeId) or "Lantern Bridge"
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromScale(12, 2.2)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 7.5, 0)
	billboard.LightInfluence = 0
	billboard.MaxDistance = 180
	billboard.Parent = spot
	textLabel(billboard, name)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = Loc.format("mission.first.exit_action", nil, localeId) or "Extract"
	prompt.ObjectText = name
	prompt.HoldDuration = 0.5
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 10
	prompt.Parent = spot
	return model, prompt
end

type Sample = {
	model: Instance,
	start: BasePart,
	chest: Model,
	bandit: BasePart,
	startY: number,
	banditY: number,
}

type Encounter = {
	player: Player,
	id: number,
	guardId: string,
	folder: Folder?,
	chest: Model?,
	guard: Model?,
	guardPost: Vector3?,
	release: (() -> ())?,
	-- The static sample area (nil on the old path). character/holding: the anchor this mission set and still holds.
	sample: Sample?,
	character: Model?,
	holding: boolean,
	-- What ContainerAccess and the loot service know the chest by: the static SampleChest, else the built chest.
	accessKey: Instance?,
	stopWatch: (() -> ())?,
	-- Where the encounter began and which way it leads; the Lantern Bridge once it stands.
	origin: FirstSuccessPlacement.Vec?,
	heading: FirstSuccessPlacement.Heading?,
	exit: FirstSuccessPlacement.Exit?,
	reserved: { FirstSuccessPlacement.Circle },
	connections: { RBXScriptConnection },
	closed: boolean,
}

function FirstSuccessWorld.start(deps: any): Handle
	if not FirstSuccessConfig.enabled(deps.role, deps.isStudio == true) then
		return inertHandle()
	end
	local rules = FirstSuccessRules.new()
	local encounters: { [any]: Encounter } = {}
	local connections: { RBXScriptConnection } = {}
	local avoidList: { FirstSuccessPlacement.Circle }? = nil
	local expedition: any = nil -- { requestExtract, pointChanged }, handed over by bind
	local sampleClaim: Encounter? = nil -- exactly one claimant of the static sample area at a time
	local stopTutorial = TutorialSetting.start({ players = Players, parent = Eldoria, now = deps.now })
	local rootFolder = Instance.new("Folder")
	rootFolder.Name = "FirstSuccess"
	rootFolder.Parent = workspace
	local function log(text: string)
		deps.log("[FirstSuccess] " .. text)
	end

	local function setStep(player: Player, step: string?)
		if player.Parent == Players then
			player:SetAttribute(STEP_ATTRIBUTE, step)
		end
	end

	local function setTarget(player: Player, position: Vector3?)
		if player.Parent == Players then
			player:SetAttribute(TARGET_ATTRIBUTE, position)
		end
	end

	-- The step of an open encounter with the place it is about. The chest is the one this player really opens
	-- (accessKey): the static SampleChest for the claimant of the sample area, else the built one. The target goes first,
	-- so a client that sees the step already has it.
	local function publishStep(encounter: Encounter, step: string)
		local target: Vector3? = nil
		if step == "guard" then
			target = encounter.guardPost
		elseif step == "chest" then
			local key = encounter.accessKey
			if key and key:IsA("Model") then
				target = key:GetBoundingBox().Position
			end
		end
		setTarget(encounter.player, target)
		setStep(encounter.player, step)
	end

	-- The published extraction points of the player follow the bridge.
	local function pointChanged(player: Player)
		if expedition then
			local ok, err = pcall(expedition.pointChanged, player)
			if not ok then
				warn("[FirstSuccess] pointChanged: " .. tostring(err))
			end
		end
	end

	-- Everything of one encounter; safe to call twice.
	local function close(encounter: Encounter)
		if encounter.closed then
			return
		end
		encounter.closed = true
		for _, connection in ipairs(encounter.connections) do
			connection:Disconnect()
		end
		table.clear(encounter.connections)
		if encounter.stopWatch then
			encounter.stopWatch()
			encounter.stopWatch = nil
		end
		encounter.reserved = {}
		if encounter.release then
			encounter.release()
			encounter.release = nil
		end
		-- The anchor goes only while this mission still holds it (place already unanchors).
		if encounter.holding then
			encounter.holding = false
			if encounter.character then
				RealmWorld.release(encounter.character)
			end
		end
		local accessKey = encounter.accessKey
		if accessKey then
			ContainerAccess.unregister(accessKey)
			encounter.accessKey = nil
		end
		setTarget(encounter.player, nil)
		local guard = encounter.guard
		if guard and guard.Parent then
			guard:Destroy()
		end
		if encounter.folder then
			encounter.folder:Destroy()
		end
		if encounters[encounter.player] == encounter then
			encounters[encounter.player] = nil
		end
		if encounter.exit then
			encounter.exit = nil
			pointChanged(encounter.player)
		end
		-- Last: the sample is free for the next claimant only once the access entry is unregistered.
		if sampleClaim == encounter then
			sampleClaim = nil
		end
	end

	-- Start points, start zones, extraction points and camps stay clear. Read once; the markers are baked.
	local function baseAvoid(): { FirstSuccessPlacement.Circle }
		if avoidList then
			return avoidList
		end
		local list: { FirstSuccessPlacement.Circle } = {}
		local plan = RealmLayout.get()
		for _, start in ipairs(plan.starts) do
			table.insert(list, { x = start.x, z = start.z, radius = 6 })
		end
		for _, zone in ipairs(RealmWorld.spawnZones()) do
			table.insert(list, { x = zone.x, z = zone.z, radius = RealmRules.spawnRadius(zone.radius) + 6 })
		end
		for _, point in ipairs(plan.extraction) do
			table.insert(list, { x = point.x, z = point.z, radius = 12 })
		end
		for _, camp in ipairs(plan.camps) do
			table.insert(list, { x = camp.x, z = camp.z, radius = 8 })
		end
		avoidList = list
		return list
	end

	-- The baked markers plus the circles other encounters have reserved; always a fresh list.
	local function avoid(): { FirstSuccessPlacement.Circle }
		local list = table.clone(baseAvoid())
		for _, other in pairs(encounters) do
			for _, circle in ipairs(other.reserved) do
				table.insert(list, circle)
			end
		end
		return list
	end

	local function probes(): FirstSuccessPlacement.Probes
		return {
			terrainAt = GroundProbe.terrainAt,
			firstSolidIsTerrain = GroundProbe.firstSolidIsTerrain,
			clearBox = function(centre, size): boolean
				local params = OverlapParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				local ignored: { Instance } = { workspace.Terrain }
				for _, other in ipairs(Players:GetPlayers()) do
					if other.Character then
						table.insert(ignored, other.Character)
					end
				end
				params.FilterDescendantsInstances = ignored
				local box = CFrame.new(centre.x, centre.y, centre.z)
				for _, found in
					ipairs(workspace:GetPartBoundsInBox(box, Vector3.new(size.x, size.y, size.z), params))
				do
					if found.CanCollide then
						return false
					end
				end
				return true
			end,
		}
	end

	local function rootOf(player: Player): BasePart?
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root else nil
	end

	-- The static start area of the place (not in the repo): StartSample with its markers and the SampleChest, and
	-- terrain under the Start, Chest and Bandit markers. All or nothing; nothing of it is ever changed.
	local function findSample(): Sample?
		local realm = workspace:FindFirstChild("VierReiche")
		local model = realm and realm:FindFirstChild(FirstSuccessConfig.SAMPLE_MODEL)
		if model == nil then
			return nil
		end
		local function marker(name: string): BasePart?
			local found = model:FindFirstChild(name)
			return if found and found:IsA("BasePart") then found else nil
		end
		local start, chestMarker, bandit =
			marker(FirstSuccessConfig.SAMPLE_START),
			marker(FirstSuccessConfig.SAMPLE_CHEST),
			marker(FirstSuccessConfig.SAMPLE_BANDIT)
		local chest = model:FindFirstChild(FirstSuccessConfig.SAMPLE_CHEST_MODEL)
		if start == nil or chestMarker == nil or bandit == nil or chest == nil or not chest:IsA("Model") then
			return nil
		end
		local startY = GroundProbe.terrainAt(start.Position.X, start.Position.Z)
		local chestY = GroundProbe.terrainAt(chestMarker.Position.X, chestMarker.Position.Z)
		local banditY = GroundProbe.terrainAt(bandit.Position.X, bandit.Position.Z)
		if not FirstSuccessConfig.sampleUsable(startY, chestY, banditY) then
			return nil
		end
		return {
			model = model,
			start = start,
			chest = chest,
			bandit = bandit,
			startY = startY :: number,
			banditY = banditY :: number,
		}
	end

	local function guardGone(encounter: Encounter)
		if encounter.closed then
			return
		end
		local player = encounter.player
		local ok = rules.guardGone(player, encounter.id, deps.now())
		if not ok then
			return
		end
		local snapshot = rules.snapshot(player)
		log(
			string.format(
				"%s: guard gone %.1f s after the run start",
				player.Name,
				(snapshot.killedAt or 0) - (snapshot.startedAt or 0)
			)
		)
		publishStep(encounter, "chest")
	end

	-- The way home, once the cap is looted. True when the bridge stands; without a free spot nothing is made.
	local function openExit(encounter: Encounter): boolean
		local origin, heading, folder = encounter.origin, encounter.heading, encounter.folder
		if expedition == nil or origin == nil or heading == nil or folder == nil or encounter.closed then
			return false
		end
		local player = encounter.player
		local found = FirstSuccessPlacement.exit(origin, heading, probes(), avoid())
		if found == nil then
			log(player.Name .. ": no free spot for the Lantern Bridge; the normal extraction points stay")
			return false
		end
		local spots = FirstSuccessPlacement.lanterns(origin, found, probes())
		local model, prompt = buildExit(found, player.LocaleId)
		for _, spot in ipairs(spots) do
			buildPathLantern(model, Vector3.new(spot.x, spot.y, spot.z))
		end
		table.insert(encounter.reserved, {
			x = found.position.x,
			z = found.position.z,
			radius = RESERVE_EXIT_RADIUS,
		})
		-- The same request as every other extraction point. Only the owner can extract here; for anyone else the prompt does
		-- nothing, the refusal "Move into the extraction zone" would be wrong for somebody who stands on the bridge.
		table.insert(
			encounter.connections,
			prompt.Triggered:Connect(function(who)
				if who == player then
					expedition.requestExtract(who)
				end
			end)
		)
		model.Parent = folder
		encounter.exit = found
		log(
			string.format(
				"%s: Lantern Bridge at %.0f, %.0f, %.0f (%.0f studs from the start, %d lanterns)",
				player.Name,
				found.position.x,
				found.position.y,
				found.position.z,
				found.distance,
				#spots
			)
		)
		pointChanged(player)
		return true
	end

	local function looted(encounter: Encounter, body: Part, lid: Part, model: Model)
		local player = encounter.player
		-- The grant has gone through: finished for this UserId whatever happens to this encounter (a stale chest of
		-- an abandoned encounter can not pay out again).
		rules.finishUser(player)
		local ok = rules.looted(player, encounter.id, deps.now())
		if not ok then
			return
		end
		local snapshot = rules.snapshot(player)
		log(
			string.format(
				"%s: chest looted %.1f s after the run start",
				player.Name,
				(snapshot.lootedAt or 0) - (snapshot.startedAt or 0)
			)
		)
		local opened, hasExit = pcall(openExit, encounter)
		if not opened then
			warn("[FirstSuccess] Lantern Bridge failed: " .. tostring(hasExit))
		end
		publishStep(encounter, FirstSuccessRules.stepAfterLoot(opened and hasExit == true)) -- no target any more
		-- Gone for good: no refill, no access entry. The lid opens for a moment first.
		lid.CFrame = body.CFrame * CFrame.new(0, 2.4, -1.2) * CFrame.Angles(math.rad(-70), 0, 0)
		if encounter.accessKey then
			ContainerAccess.unregister(encounter.accessKey)
			encounter.accessKey = nil
		end
		local prompt = body:FindFirstChildOfClass("ProximityPrompt")
		if prompt then
			prompt.Enabled = false
		end
		task.delay(CHEST_REMOVE_DELAY, function()
			if not encounter.closed and model.Parent then
				model:Destroy()
				encounter.chest = nil
			end
		end)
		-- Last: wear the reward. equipArrived only fills an EMPTY slot (never swaps a worn piece), puts nothing on
		-- without the item in the backpack, and a failure here changes nothing of the mission.
		if deps.equipArrived and not encounter.closed then
			local worn, err = pcall(
				deps.equipArrived,
				player,
				FirstSuccessConfig.REWARD_SLOT,
				FirstSuccessConfig.REWARD_ITEM
			)
			if not worn then
				log(string.format("%s: reward not put on: %s", player.Name, tostring(err)))
			end
		end
	end

	local function build(encounter: Encounter)
		local player = encounter.player
		local function abandon(reason: string)
			log(string.format("%s: %s; running without the mission", player.Name, reason))
			rules.abandon(player, encounter.id)
			setStep(player, nil)
			close(encounter)
		end
		local guardPoint: FirstSuccessPlacement.Vec
		local chestBottom: Vector3
		local facing: Vector3
		local distance: number
		local cartFrame: CFrame? = nil
		local sample = encounter.sample
		if sample then
			-- The hand-built start area: the character is moved there by the server, the chest and the guard stand
			-- at its markers, the cart is the static model. Nothing of the sample is changed.
			local character = player.Character
			if character == nil then
				return abandon("no character")
			end
			encounter.character = character
			local function stale(): boolean
				return encounter.closed
					or player.Parent ~= Players
					or player.Character ~= character
					or rules.isFinished(player)
					or sample.model.Parent == nil
			end
			encounter.holding = true
			local held = RealmWorld.hold(character)
			if encounter.closed then
				RealmWorld.release(character) -- close() ran while hold anchored
				return
			end
			if not held or stale() then
				return abandon("the character is gone before the start area")
			end
			local startPoint = { x = sample.start.Position.X, y = sample.startY, z = sample.start.Position.Z }
			pcall(RealmWorld.stream, player, startPoint)
			if stale() then
				if encounter.closed then
					return
				end
				return abandon("the character is gone before the start area")
			end
			RealmWorld.place(character, startPoint)
			encounter.holding = false -- place unanchored it
			local look = sample.start.CFrame.LookVector
			local flat = Vector3.new(look.X, 0, look.Z)
			if flat.Magnitude > 0.1 and character.Parent then
				local position = character:GetPivot().Position
				FallDamage.moved(character)
				character:PivotTo(CFrame.lookAt(position, position + flat))
			end
			local box, boxSize = sample.chest:GetBoundingBox()
			chestBottom = Vector3.new(box.X, box.Y - boxSize.Y / 2, box.Z)
			local front = sample.chest:GetPivot().ZVector -- the front (+Z) looks toward the start
			facing = Vector3.new(front.X, 0, front.Z)
			if facing.Magnitude < 0.1 then
				local toStart = sample.start.Position - chestBottom
				facing = Vector3.new(toStart.X, 0, toStart.Z)
			end
			if facing.Magnitude < 0.1 then
				facing = Vector3.new(0, 0, 1)
			end
			facing = facing.Unit
			guardPoint = { x = sample.bandit.Position.X, y = sample.banditY, z = sample.bandit.Position.Z }
			distance = (Vector3.new(box.X, 0, box.Z) - Vector3.new(startPoint.x, 0, startPoint.z)).Magnitude
			-- The way home leads on along the look of the Start marker (without one: past the chest).
			encounter.origin = startPoint
			encounter.heading = if flat.Magnitude > 0.1
				then { x = flat.X, z = flat.Z }
				else { x = box.X - startPoint.x, z = box.Z - startPoint.z }
		else
			local root = rootOf(player)
			if root == nil then
				return abandon("no character")
			end
			-- The start point is where the run began: taken before the figure wait.
			local origin = { x = root.Position.X, y = root.Position.Y, z = root.Position.Z }

			-- One plan, then cart and chest at once (no yield before the figure wait); the circles are reserved right away.
			local plan =
				FirstSuccessPlacement.plan(origin, (player.UserId % 360) * math.pi / 180, probes(), avoid())
			if plan == nil then
				return abandon("no free place 30 to 36 studs from the start")
			end
			encounter.reserved = {
				{ x = plan.chest.x, z = plan.chest.z, radius = RESERVE_CHEST_RADIUS },
				{ x = plan.cart.x, z = plan.cart.z, radius = RESERVE_CART_RADIUS },
				{ x = plan.guard.x, z = plan.guard.z, radius = RESERVE_GUARD_RADIUS },
			}
			guardPoint = plan.guard
			chestBottom = Vector3.new(plan.chest.x, plan.chest.y, plan.chest.z)
			facing = Vector3.new(plan.chestFacing.x, 0, plan.chestFacing.z)
			distance = plan.distance
			-- The way home leads on past the chest, away from the start.
			encounter.origin = origin
			encounter.heading = { x = -plan.chestFacing.x, z = -plan.chestFacing.z }
			-- The long side (Z) runs along the line from the start to the chest, as the placement assumed.
			local cartPosition = Vector3.new(plan.cart.x, plan.cart.y, plan.cart.z)
			cartFrame = CFrame.lookAt(cartPosition, cartPosition + facing)
		end

		local folder = Instance.new("Folder")
		folder.Name = "FirstSuccess_" .. player.UserId
		folder.Parent = rootFolder
		encounter.folder = folder

		local chestBuilt = buildChest(chestBottom, facing, player.LocaleId)
		chestBuilt.model.Parent = folder
		encounter.chest = chestBuilt.model
		if sample then
			-- Only the prompt and the hitbox of the static chest: invisible, never in the way of a ray or a step.
			for _, descendant in ipairs(chestBuilt.model:GetDescendants()) do
				if descendant:IsA("BasePart") then
					descendant.Transparency = 1
					descendant.CanCollide = false
					descendant.CanQuery = false
				end
			end
			encounter.accessKey = sample.chest
		else
			encounter.accessKey = chestBuilt.model
		end
		if cartFrame then
			buildCart(cartFrame).Parent = folder
		end
		local origin, heading = encounter.origin, encounter.heading
		if origin and heading then
			local spot = FirstSuccessPlacement.sign(origin, heading, probes())
			if spot then
				buildSign(
					Vector3.new(spot.x, spot.y, spot.z),
					Vector3.new(origin.x, origin.y, origin.z),
					Loc.format("mission.first.sign", nil, player.LocaleId) or ""
				).Parent =
					folder
			end
		end

		local accessKey: Instance = encounter.accessKey or chestBuilt.model
		ContainerAccess.register(accessKey, { frame = chestBuilt.body.CFrame, size = chestBuilt.body.Size })
		-- The chest stays locked until the guard is gone for whatever reason; only its owner may open it.
		encounter.release = CampGuards.hold(encounter.guardId, function(): boolean
			local state = rules.state(player)
			return encounters[player] == encounter and (state == "chest" or state == "done")
		end)
		if encounter.release == nil then
			return abandon("guard id already in use")
		end
		LootContainerService.attach({
			prompt = chestBuilt.prompt,
			container = accessKey,
			guard = encounter.guardId,
			roll = function()
				return { { itemId = FirstSuccessConfig.REWARD_ITEM, count = FirstSuccessConfig.REWARD_COUNT } }
			end,
			label = "chest",
			allowed = function(who: any): boolean
				return who == player
					and not encounter.closed
					and rules.state(player) ~= "idle"
					and not rules.isFinished(player)
			end,
			noRefill = true,
			onEmptied = function()
				looted(encounter, chestBuilt.body, chestBuilt.lid, chestBuilt.model)
			end,
		})

		-- The bandit figures: a short wait only (the chest and the cart already stand); without the figures the guard
		-- is made all the same.
		local waited = 0
		while not deps.figuresSettled("Bandit") and waited < FirstSuccessConfig.FIGURE_WAIT_SECONDS do
			task.wait(FIGURE_POLL_SECONDS)
			waited += FIGURE_POLL_SECONDS
			if encounter.closed then
				return
			end
		end
		if encounter.closed then
			return
		end
		if rootOf(player) == nil then
			return abandon("no character")
		end

		-- The guard: a normal bandit of rank Normal with a short sight, a sentry at its own post.
		local config: any = table.clone(deps.bandit)
		config.Rank = "Normal"
		config.Health = FirstSuccessConfig.GUARD_HEALTH
		config.Damage = FirstSuccessConfig.GUARD_DAMAGE
		config.AggroRange = FirstSuccessConfig.GUARD_AGGRO_RANGE
		config.MobOverrides = { AggroRange = FirstSuccessConfig.GUARD_AGGRO_RANGE }
		local post = {
			group = encounter.guardId,
			index = 1, -- the first duty of a bandit is sentry
			x = guardPoint.x,
			y = guardPoint.y,
			z = guardPoint.z,
			radius = GUARD_POST_RADIUS,
			round = {},
			loop = true,
		}
		local model, adoptFailed =
			deps.makeEnemy(config, Vector3.new(guardPoint.x, guardPoint.y, guardPoint.z), post)
		if encounter.closed then
			if model and model.Parent then
				model:Destroy()
			end
			return
		end
		if model == nil then
			return abandon(
				if adoptFailed then "the guard could not be adopted" else "the guard could not be made"
			)
		end
		encounter.guard = model
		encounter.guardPost = Vector3.new(guardPoint.x, guardPoint.y, guardPoint.z)
		-- Marks a quest guard for the tutorial multipliers of the port and for the owner's client.
		model:SetAttribute(FirstSuccessConfig.GUARD_OWNER_ATTRIBUTE, player.UserId)
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		local function gone()
			guardGone(encounter)
		end
		if humanoid then
			table.insert(encounter.connections, humanoid.Died:Connect(gone))
		end
		table.insert(
			encounter.connections,
			model.AncestryChanged:Connect(function(_child, parent)
				if parent == nil then
					gone()
				end
			end)
		)
		if humanoid == nil or humanoid.Health <= 0 or model.Parent == nil then
			gone()
		end
		-- A husk (parts fell below FallenPartsDestroyHeight, model still parented) fires neither event.
		if not encounter.closed then
			encounter.stopWatch = FirstSuccessGuardWatch.start({
				guard = model,
				isAlive = deps.isAlive,
				schedule = function(seconds: number, fn: () -> ()): () -> ()
					local thread = task.delay(seconds, fn)
					return function()
						pcall(task.cancel, thread)
					end
				end,
				onGone = gone,
			})
		end
		publishStep(encounter, rules.state(player))
		log(string.format("%s: encounter ready at %.0f studs", player.Name, distance))
	end

	local function onRunStarted(player: any)
		if player.Parent == Players then
			player:SetAttribute(RESULT_ATTRIBUTE, nil)
		end
		local ok, code, id = rules.start(player, deps.now())
		if not ok or id == nil then
			if code == "active" then
				return
			end
			return -- done (once per session) or a bad clock
		end
		local encounter: Encounter = {
			player = player,
			id = id,
			guardId = string.format("FirstSuccess-%d-%d", player.UserId, id),
			folder = nil,
			chest = nil,
			guard = nil,
			guardPost = nil,
			release = nil,
			sample = nil,
			character = nil,
			holding = false,
			accessKey = nil,
			stopWatch = nil,
			origin = nil,
			heading = nil,
			exit = nil,
			reserved = {},
			connections = {},
			closed = false,
		}
		-- The hand-built start area, when it is all there and free; otherwise the old placement runs unchanged.
		if sampleClaim == nil then
			encounter.sample = findSample()
			if encounter.sample then
				sampleClaim = encounter
			end
		end
		encounters[player] = encounter
		task.spawn(function()
			local built, err = pcall(build, encounter)
			if not built then
				warn("[FirstSuccess] encounter failed: " .. tostring(err))
				rules.abandon(player, id)
				setStep(player, nil)
				close(encounter)
			end
		end)
	end

	local function onRunEnded(player: any, outcome: any?, lots: any?)
		local encounter = encounters[player]
		local snapshot = rules.snapshot(player)
		-- Only what this run's extraction really carried out is claimed; nothing on death, abort or leaving.
		local item = FirstSuccessRules.extractedItem(
			encounter ~= nil and snapshot.state == "done" and snapshot.id == encounter.id,
			outcome,
			lots,
			FirstSuccessConfig.REWARD_ITEM
		)
		if item and player.Parent == Players then
			player:SetAttribute(RESULT_ATTRIBUTE, item)
		end
		if encounter then
			rules.abandon(player, encounter.id) -- before the loot: armed again for the next run
			close(encounter)
		end
		-- A finished mission keeps no objective line; its banner has been shown.
		if snapshot.state ~= "idle" or encounter then
			setStep(player, nil)
		end
	end

	-- Studio only: a realm opened directly has no race selection, so no starter kit and no sword. The existing
	-- EldoriaSetRace path gives a Human, after the load is Ready, with no arrival pending and no race set.
	local function studioFallback(player: Player)
		if deps.isStudio ~= true then
			return
		end
		local function tryOnce(): boolean
			if player.Parent ~= Players then
				return true
			end
			if player:GetAttribute(LoadReadiness.ATTRIBUTE) ~= LoadReadiness.READY then
				return false
			end
			if player:GetAttribute(LoadReadiness.ARRIVAL_PENDING_ATTRIBUTE) == true then
				return false
			end
			if player:GetAttribute(LoadReadiness.RACE_ATTRIBUTE) ~= nil then
				return true
			end
			local setRace = ServerStorage:FindFirstChild("EldoriaSetRace")
			if setRace and setRace:IsA("BindableEvent") then
				setRace:Fire(player, FirstSuccessConfig.STUDIO_FALLBACK_RACE)
				log(
					player.Name
						.. ": Studio direct start, race "
						.. FirstSuccessConfig.STUDIO_FALLBACK_RACE
						.. " set"
				)
			end
			return true
		end
		if tryOnce() then
			return
		end
		local pending: { RBXScriptConnection } = {}
		local function finish()
			for _, connection in ipairs(pending) do
				connection:Disconnect()
			end
			table.clear(pending)
		end
		for _, attribute in ipairs({ LoadReadiness.ATTRIBUTE, LoadReadiness.ARRIVAL_PENDING_ATTRIBUTE }) do
			table.insert(
				pending,
				player:GetAttributeChangedSignal(attribute):Connect(function()
					if tryOnce() then
						finish()
					end
				end)
			)
		end
		table.insert(
			pending,
			player.AncestryChanged:Connect(function(_child, parent)
				if parent == nil then
					finish()
				end
			end)
		)
	end
	table.insert(connections, Players.PlayerAdded:Connect(studioFallback))
	for _, player in ipairs(Players:GetPlayers()) do
		studioFallback(player)
	end

	local function onLeave(player: any)
		onRunEnded(player)
		rules.forget(player)
	end

	return {
		enabled = true,
		bind = function(ports: any)
			expedition = ports
		end,
		onRunStarted = onRunStarted,
		onRunEnded = onRunEnded,
		extractPoint = function(player: any): any
			local encounter = encounters[player]
			return if encounter
					and not encounter.closed
					and encounter.exit
				then encounter.exit.position
				else nil
		end,
		onLeave = onLeave,
		shutdown = function()
			for _, connection in ipairs(connections) do
				connection:Disconnect()
			end
			stopTutorial()
			for _, encounter in pairs(table.clone(encounters)) do
				close(encounter)
			end
			rootFolder:Destroy()
		end,
	}
end

return FirstSuccessWorld
