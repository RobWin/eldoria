--[[
	Eldoria navigation - client composition root (presentation and intent only, no remotes).
	Keybind M (Input Action System, own InputContext) and EldoriaInput.trigger("map") toggle the map; a compass bar sits at the
	top centre. The mode comes from the SERVER as the player attribute "EldoriaNavMode"; until it arrives or
	if it is not a known id the rules fall back to HARDCORE (fail closed). The client never writes the mode.
	While the grid of the realm is empty it is taken from ReplicatedStorage.NavigationTerrain (server survey).
	Waypoints are client-local presentation state for the raid (kept across respawns, validated with
	NavigationMath.validateWaypoint). Hardcore: no own position on the map, no compass dot, no beam, no
	distance (NavigationRules); the position is only used on map open to reveal nearby landmark names.
	Places: map data per place (NavRealmData.forPlace); the hub and realms without data build nothing.
	Exits: during a run the published extraction points are drawn on the map in both modes and clicks snap
	to them; the waypoint is handed to the run HUD as the client-only attribute "EldoriaNavWaypoint".
	Party: server-validated pings (Ctrl+click on the open map; Ctrl+right click clears yours), identity by slot
	colour and symbol (NavigationParty.APPEARANCES). Teammate positions are only used when the mode rules allow.
	Enemy marks (#345): middle mouse sends the aimed enemy as intent; the badges (EnemyMarkBadges) follow the
	server's snapshots and live outside build(), so a mode change keeps them.
	Rebinding: set the player attribute "EldoriaNavMapKey" to an Enum.KeyCode name (default "M").
	Player settings: "EldoriaNavDistance" (default ON; false hides the readout) and "EldoriaNavBeam" (default off, Normal only).
	Lifecycle: everything is torn down and rebuilt when the mode attribute changes; the compass
	RenderStepped connection exists only while the compass is shown. Runtime behaviour is UNVERIFIED in Studio.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local NavigationRules = require(Eldoria:WaitForChild("NavigationRules"))
local NavigationMath = require(Eldoria:WaitForChild("NavigationMath"))
local NavigationRealm = require(Eldoria:WaitForChild("NavigationRealm"))
local NavRealmData = require(Eldoria:WaitForChild("NavRealmData"))
local UiTheme = require(Eldoria:WaitForChild("UiTheme"))
local Compass = require(script.Parent:WaitForChild("NavigationCompass"))
local MapView = require(script.Parent:WaitForChild("NavigationMapView"))
local NavigationParty = require(Eldoria:WaitForChild("NavigationParty"))
local NavigationShapes = require(script.Parent:WaitForChild("NavigationShapes"))
local EnemyMarkBadges = require(script.Parent:WaitForChild("EnemyMarkBadges"))
local PartyConfig = require(Eldoria:WaitForChild("PartyConfig"))
local NavigationIcons = require(Eldoria:WaitForChild("NavigationIcons"))
local partyConfig = PartyConfig.resolve(nil)
local PingOutbox = require(Eldoria:WaitForChild("PingOutbox"))
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local EldoriaInput = require(script.Parent:WaitForChild("EldoriaInput"))
local ExpeditionNav = require(Eldoria:WaitForChild("ExpeditionNav"))
local ExpeditionConfig = require(Eldoria:WaitForChild("ExpeditionConfig"))

local player = Players.LocalPlayer

local realm =
	NavRealmData.forPlace(PlaceConfig.role(game.PlaceId, game.GameId), PlaceConfig.realmOf(game.PlaceId))
if realm == nil then
	return -- hub and realms without map data: no map, no compass, player list untouched
end
local valid, reason = NavigationRealm.validate(realm, NavigationMath.validExtents)
if not valid then
	warn("[Eldoria] Navigation disabled, bad realm data: " .. tostring(reason))
	return
end

-- ===== raid-lifetime client state (survives respawn and mode rebuilds) =====
local waypoint = nil -- { x = number, z = number } | nil
local discovered = {} -- [poiId] = true
local visiblePois = {} -- reused
local team = {} -- [slot] = { x, z } teammate positions (server-sent; only filled when the rules allow)
local pings = {} -- [slot] = { x, z, expiresAt } party pings (server-sent, validated server-side)
local pingBearings = {} -- reused per frame
local mySlot = nil
local pingRemote: RemoteEvent? = nil
local outbox = PingOutbox.new(partyConfig.pingIntervalSeconds)
local outboxTimer: thread? = nil
local currentRules = NavigationRules.forMode(nil)
local state = {
	x = nil,
	z = nil,
	heading = nil,
	waypoint = nil,
	pois = visiblePois,
	poiCount = 0,
	team = team,
	pings = pings,
	exits = {}, -- published extraction points of the run; empty without a run
}

-- Exits are public (the server publishes all of them during a run); parsed only when they change.
local function refreshExits()
	state.exits = ExpeditionNav.parse(player:GetAttribute("ExpeditionExtractPoints"), function(json)
		return HttpService:JSONDecode(json)
	end)
end
local exitsChanged = player:GetAttributeChangedSignal("ExpeditionExtractPoints"):Connect(refreshExits)
refreshExits()

-- Hand-over to the run HUD (EldoriaExpedition): a client-set attribute, never replicated or read by the server.
local function publishWaypoint()
	player:SetAttribute("EldoriaNavWaypoint", if waypoint then Vector2.new(waypoint.x, waypoint.z) else nil)
end

local function waypointOnExit(): boolean
	return waypoint ~= nil
		and ExpeditionNav.onPoint(
				state.exits,
				waypoint.x,
				waypoint.z,
				ExpeditionConfig.EXTRACT_RADIUS_STUDS
			)
			~= nil
end

local enemyMarks = EnemyMarkBadges.create(player:WaitForChild("PlayerGui"), {
	NavigationParty = NavigationParty,
	NavigationIcons = NavigationIcons,
	NavigationShapes = NavigationShapes,
	SightRay = require(Eldoria:WaitForChild("SightRay")),
})

-- Party remotes arrive asynchronously (the server creates them); the client only sends intent.
task.spawn(function()
	local pingEvent = ReplicatedStorage:WaitForChild("NavigationPingEvent", 30)
	local teamEvent = ReplicatedStorage:WaitForChild("NavigationTeam", 30)
	local remote = ReplicatedStorage:WaitForChild("NavigationPing", 30)
	if remote ~= nil and remote:IsA("RemoteEvent") then
		pingRemote = remote
	end
	if pingEvent ~= nil and pingEvent:IsA("RemoteEvent") then
		pingEvent.OnClientEvent:Connect(function(message: any)
			if type(message) == "table" and message.kind == "marks" then
				enemyMarks.render(message.marks)
				return
			end
			if
				type(message) ~= "table"
				or type(message.slot) ~= "number"
				or NavigationParty.appearance(message.slot) == nil
			then
				return
			end
			if message.kind == "ping" then
				local ok, x, z = NavigationMath.validateWaypoint(realm.extents, message.x, message.z)
				local life = if type(message.expiresIn) == "number"
					then math.clamp(message.expiresIn, 1, 3600)
					else 60
				if ok then
					pings[message.slot] = { x = x, z = z, expiresAt = os.clock() + life }
				end
			elseif message.kind == "clear" then
				pings[message.slot] = nil
			elseif message.kind == "reset" then
				table.clear(pings)
				table.clear(team)
				enemyMarks.render(nil)
				mySlot = nil
				PingOutbox.reset(outbox)
			end
		end)
	end
	if teamEvent ~= nil and teamEvent:IsA("RemoteEvent") then
		teamEvent.OnClientEvent:Connect(function(message: any)
			if type(message) ~= "table" or type(message.members) ~= "table" then
				return
			end
			mySlot = if NavigationParty.appearance(message.mine) ~= nil then message.mine else nil -- 0 = no party
			table.clear(team)
			for _, member in ipairs(message.members) do
				local slot = if type(member) == "table" then member.slot else nil
				if NavigationParty.appearance(slot) ~= nil and currentRules.mapShowsTeammates then -- Hardcore ignores positions
					local ok, x, z = NavigationMath.validateWaypoint(realm.extents, member.x, member.z)
					if ok and slot ~= mySlot then
						team[slot] = { x = x, z = z }
					end
				end
			end
		end)
	end
end)

-- Every party message (ping or clear, from click, Ctrl+click, right click, Ctrl+right click) goes through one
-- latest-wins outbox: the server drops any message inside its rate-limit interval.
local function flushOutbox()
	outboxTimer = nil
	local message = PingOutbox.due(outbox, os.clock())
	if message ~= nil and pingRemote ~= nil then
		pingRemote:FireServer(message)
	end
	local wait = PingOutbox.delay(outbox, os.clock())
	if wait ~= nil and outboxTimer == nil then
		outboxTimer = task.delay(wait + 0.05, flushOutbox)
	end
end
local function sendParty(message: any)
	if pingRemote == nil then
		return
	end
	local now = os.clock()
	local direct = PingOutbox.submit(outbox, message, now)
	if direct ~= nil then
		pingRemote:FireServer(direct) -- intent only; the server validates and rate limits
	elseif outboxTimer == nil then
		outboxTimer = task.delay((PingOutbox.delay(outbox, now) or 0) + 0.05, flushOutbox)
	end
end

local function expirePings()
	local now = os.clock()
	for slot, ping in pairs(pings) do
		if ping.expiresAt <= now then
			pings[slot] = nil
		end
	end
end

-- Tab opens the map, so the engine player list is switched off (retried: the call can fail early in startup).
task.spawn(function()
	for _ = 1, 8 do
		if pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.PlayerList, false) then
			return
		end
		task.wait(1)
	end
end)

local gui = Instance.new("ScreenGui")
gui.Name = "EldoriaNavigation"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.ScreenInsets = Enum.ScreenInsets.None -- input positions match AbsolutePosition
gui.DisplayOrder = 5
gui.Parent = player:WaitForChild("PlayerGui")

-- ===== character root (respawn safe) =====
local rootPart: BasePart? = nil
local function bindCharacter(character: Model?)
	rootPart = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end
local characterAdded = player.CharacterAdded:Connect(function(character)
	bindCharacter(character)
	-- HumanoidRootPart can arrive after the model; refresh once it exists.
	if rootPart == nil then
		rootPart = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	end
end)
bindCharacter(player.Character)

local function ownPosition(): (number?, number?)
	local part = rootPart
	if part ~= nil and part.Parent ~= nil then
		local p = part.Position
		return p.X, p.Z
	end
	return nil, nil
end

-- ===== mode-dependent part =====
local session = nil -- { destroy = function }
local lastHardcoreDiscover: number? = nil
local HARDCORE_DISCOVER_INTERVAL = 30

local function teardown()
	if session ~= nil then
		session.destroy()
		session = nil
	end
end

local function build()
	teardown()
	local mode = player:GetAttribute("EldoriaNavMode")
	local rules = NavigationRules.forMode(mode) -- unknown or missing -> hardcore
	currentRules = rules
	table.clear(team)
	local debug = game:GetService("RunService"):IsStudio()
		and player:GetAttribute("EldoriaNavDebug") == true
		and not (rules.mapShowsPlayer == false)
	local connections = {}
	local compass = nil
	local renderConnection = nil
	local beam: Part? = nil

	-- Cached; recomputed only when a setting attribute changes (no per-frame allocation).
	local effectiveCache = nil
	local function recomputeEffective()
		effectiveCache = NavigationRules.effective(rules, {
			distance = player:GetAttribute("EldoriaNavDistance") ~= false,
			beam = player:GetAttribute("EldoriaNavBeam") == true,
		})
	end
	recomputeEffective()
	table.insert(
		connections,
		player:GetAttributeChangedSignal("EldoriaNavDistance"):Connect(recomputeEffective)
	)
	table.insert(connections, player:GetAttributeChangedSignal("EldoriaNavBeam"):Connect(recomputeEffective))

	local function fillState()
		if rules.mapShowsPlayer then
			local x, z = ownPosition()
			state.x, state.z = x, z
			local camera = workspace.CurrentCamera
			state.heading = if camera
				then NavigationMath.headingFromLook(camera.CFrame.LookVector.X, camera.CFrame.LookVector.Z)
				else nil
			if x ~= nil and z ~= nil and rules.discoverWhileOpen then
				NavigationRealm.discover(realm, discovered, x, z, rules.maxDiscoverRadius)
			end
		else
			state.x, state.z, state.heading = nil, nil, nil -- Hardcore: never handed to the map view
		end
		state.waypoint = waypoint
		expirePings()
		state.poiCount =
			math.min(NavigationRealm.visiblePois(realm, discovered, rules.poiMode, visiblePois), 64)
	end

	local mapView = MapView.create(gui, {
		NavigationMath = NavigationMath,
		NavigationParty = NavigationParty,
		NavigationShapes = NavigationShapes,
		onPing = function(x, z)
			local ok, vx, vz = NavigationMath.validateWaypoint(realm.extents, x, z)
			if ok then
				sendParty({ x = vx, z = vz })
			end
		end,
		onClearPing = function()
			sendParty({ clear = true })
		end,
		NavigationRealm = NavigationRealm,
		UiTheme = UiTheme,
		realm = realm,
		rules = rules,
		getEffective = function()
			return effectiveCache
		end,
		debug = debug,
		getState = function()
			fillState()
			return state
		end,
		onSetWaypoint = function(x, z)
			local ok, vx, vz = NavigationMath.validateWaypoint(realm.extents, x, z)
			if ok then
				waypoint = { x = vx, z = vz }
				publishWaypoint()
				if mySlot ~= nil then
					sendParty({ x = vx, z = vz }) -- the team sees the waypoint too
				end
			end
		end,
		onClearWaypoint = function()
			waypoint = nil
			publishWaypoint()
			if mySlot ~= nil then
				sendParty({ clear = true })
			end
		end,
		getWaypointIcon = function()
			local character = player.Character
			return NavigationIcons.assetFor(if character then character:GetAttribute("RaceId") else nil)
		end,
		onRequestClose = function()
			if session ~= nil then
				session.close()
			end
		end,
	})

	-- ===== compass =====
	if rules.compass ~= "off" then
		compass = Compass.create(gui, NavigationMath, UiTheme, {
			NavigationParty = NavigationParty,
			NavigationShapes = NavigationShapes,
		})
		local lastHeading = 0
		local compassShown = true
		-- Bound just AFTER the camera script, so the heading read here is the one drawn this frame (a plain
		-- RenderStepped connection can see last frame's camera: the bar then lags and jumps when turning fast).
		local stepName = "EldoriaCompass"
		RunService:UnbindFromRenderStep(stepName)
		renderConnection = {
			Disconnect = function()
				RunService:UnbindFromRenderStep(stepName)
			end,
		}
		RunService:BindToRenderStep(stepName, Enum.RenderPriority.Camera.Value + 1, function()
			local camera = workspace.CurrentCamera
			if camera == nil then
				return
			end
			-- The open map covers the top of the screen: hide the compass meanwhile and skip its work.
			local wantShown = not mapView.isOpen()
			if wantShown ~= compassShown then
				compassShown = wantShown
				compass.setVisible(wantShown)
			end
			if not wantShown then
				return
			end
			local look = camera.CFrame.LookVector
			lastHeading = NavigationMath.headingFromLook(look.X, look.Z) or lastHeading
			local bearing = nil
			local showDot = false
			-- The position is read for the compass ONLY when the rules allow a waypoint dot.
			if rules.compassWaypointDot and waypoint ~= nil then -- bearing/dot only when the rules allow it
				local x, z = ownPosition()
				if x ~= nil and z ~= nil then
					bearing = NavigationMath.bearingTo(x, z, waypoint.x, waypoint.z)
					showDot = bearing ~= nil
				end
			end
			compass.setIcon(
				NavigationIcons.assetFor(
					if player.Character then player.Character:GetAttribute("RaceId") else nil
				)
			)
			compass.update(lastHeading, bearing, showDot)
			-- Party ping dots: only where the rules allow them on the compass (Normal).
			if rules.partyPingOnCompass then
				expirePings()
				local px, pz = ownPosition()
				for slot = 1, 4 do
					local ping = pings[slot]
					pingBearings[slot] = if ping ~= nil
							and px ~= nil
							and pz ~= nil
						then NavigationMath.bearingTo(px, pz, ping.x, ping.z)
						else nil
				end
				compass.setPings(lastHeading, pingBearings)
			end
			-- Distance readout (every mode, owner decision). Only reads the position when a waypoint exists.
			if waypoint ~= nil and effectiveCache.showDistance then
				local x, z = ownPosition()
				compass.setDistance(
					if x ~= nil and z ~= nil
						then NavigationMath.distance(x, z, waypoint.x, waypoint.z)
						else nil
				)
			else
				compass.setDistance(nil)
			end

			-- On an exit the run HUD already draws a beam there.
			if effectiveCache.showBeam and showDot and bearing ~= nil and not waypointOnExit() then
				local inView = NavigationMath.compassOffset(lastHeading, bearing, 90)
				if inView then
					if beam == nil then
						beam = Instance.new("Part")
						beam.Name = "EldoriaNavBeam"
						beam.Anchored = true
						beam.CanCollide = false
						beam.CanQuery = false
						beam.CanTouch = false
						beam.CastShadow = false
						beam.Material = Enum.Material.Neon
						beam.Color = Color3.fromRGB(230, 200, 90)
						beam.Transparency = 0.8
						beam.Size = Vector3.new(0.5, 400, 0.5)
						beam.Parent = workspace.CurrentCamera
					end
					local part = rootPart
					beam.Position = Vector3.new(waypoint.x, if part then part.Position.Y else 0, waypoint.z)
					beam.Transparency = 0.8
				elseif beam ~= nil then
					beam.Transparency = 1
				end
			elseif beam ~= nil then
				beam.Transparency = 1
			end
		end)
	end

	-- ===== input: InputContext + InputActions =====
	local context = Instance.new("InputContext")
	context.Name = "EldoriaNavigationContext"
	context.Enabled = true
	context.Sink = false
	context.Parent = ReplicatedStorage

	local toggle = Instance.new("InputAction")
	toggle.Name = "ToggleMap"
	toggle.Type = Enum.InputActionType.Bool
	toggle.Parent = context
	local toggleBinding = Instance.new("InputBinding")
	toggleBinding.Parent = toggle
	local tabBinding = Instance.new("InputBinding") -- Tab opens the map too (player list is disabled below)
	tabBinding.Parent = toggle

	local function applyKey()
		local name = player:GetAttribute("EldoriaNavMapKey")
		local ok, key = pcall(function()
			return Enum.KeyCode[name :: string]
		end)
		toggleBinding.KeyCode = if ok and key ~= nil and type(name) == "string" then key else Enum.KeyCode.M
		-- No duplicate when the player rebinds the main key to Tab.
		tabBinding.KeyCode = if toggleBinding.KeyCode == Enum.KeyCode.Tab
			then Enum.KeyCode.None
			else Enum.KeyCode.Tab
	end
	applyKey()
	table.insert(connections, player:GetAttributeChangedSignal("EldoriaNavMapKey"):Connect(applyKey))

	local close = Instance.new("InputAction")
	close.Name = "CloseMap"
	close.Type = Enum.InputActionType.Bool
	close.Parent = context
	local closeBinding = Instance.new("InputBinding")
	closeBinding.KeyCode = Enum.KeyCode.Escape
	closeBinding.Parent = close

	local markEnemy = Instance.new("InputAction")
	markEnemy.Name = "MarkEnemy"
	markEnemy.Type = Enum.InputActionType.Bool
	markEnemy.Parent = context
	local markBinding = Instance.new("InputBinding")
	markBinding.KeyCode = Enum.KeyCode.MouseMiddleButton
	markBinding.Parent = markEnemy
	table.insert(
		connections,
		markEnemy.Pressed:Connect(function()
			if mapView.isOpen() or pingRemote == nil or mySlot == nil then
				return
			end
			local enemy = enemyMarks.pick(partyConfig.markRangeStuds)
			if enemy ~= nil then
				-- Not through the ping outbox: marks have their own server timer.
				pingRemote:FireServer({ kind = "mark", enemy = enemy })
			end
		end)
	)

	table.insert(connections, EldoriaInput.registerPanel({ frame = mapView.frame, close = mapView.close }))
	local function toggleMap()
		if UserInputService:GetFocusedTextBox() ~= nil then
			return -- typing in chat or another text box: M/Tab must not toggle the map
		end
		if mapView.isOpen() then
			mapView.close()
		else
			if not rules.discoverWhileOpen then
				-- Hardcore: landmark names are revealed once, at the moment the map is opened.
				local x, z = ownPosition()
				local now = os.clock()
				if
					x ~= nil
					and z ~= nil
					and NavigationRealm.canDiscoverNow(lastHardcoreDiscover, now, HARDCORE_DISCOVER_INTERVAL)
				then
					lastHardcoreDiscover = now
					NavigationRealm.discover(realm, discovered, x, z, rules.maxDiscoverRadius)
				end
			end
			mapView.open()
		end
	end
	table.insert(connections, toggle.Pressed:Connect(toggleMap))
	table.insert(connections, EldoriaInput.on("map", toggleMap))
	table.insert(
		connections,
		close.Pressed:Connect(function()
			mapView.close()
		end)
	)

	session = {
		redraw = mapView.redraw,
		close = function()
			mapView.close()
		end,
		destroy = function()
			for _, c in ipairs(connections) do
				c:Disconnect()
			end
			if renderConnection ~= nil then
				renderConnection:Disconnect()
			end
			mapView.destroy()
			if compass ~= nil then
				compass.destroy()
			end
			if beam ~= nil then
				beam:Destroy()
			end
			context:Destroy()
		end,
	}
end

build()
player:GetAttributeChangedSignal("EldoriaNavMode"):Connect(build)

-- No baked grid: wait for the server's terrain survey (it stays in `realm`, so mode rebuilds keep it).
if realm.gridWidth == 0 then
	task.spawn(function()
		local value = ReplicatedStorage:WaitForChild("NavigationTerrain", 120)
		if
			value ~= nil
			and value:IsA("StringValue")
			and NavigationRealm.applyGrid(realm, value.Value, NavigationMath.validExtents)
			and session ~= nil
		then
			session.redraw()
		end
	end)
end

script.Destroying:Connect(function()
	characterAdded:Disconnect()
	exitsChanged:Disconnect()
	teardown()
	enemyMarks.destroy()
	gui:Destroy()
end)
