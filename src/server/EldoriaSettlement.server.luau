--[[
	Eldoria - Settlement chest (server wiring, issue #2). SESSION-ONLY test slice: nothing is saved.
	All rules live in ReplicatedStorage.Eldoria.SettlementSession; this script supplies the world
	reads, the chest with its ProximityPrompt and the remotes. What lies in the chest are entries of the item
	ledger (ADR 0027 slice 4a), reached through the SurvivorCore port; a withdrawal runs through the one world grant
	bridge (ServerStorage.EldoriaGrantItem), which tells telemetry and the client.
	See docs/evaluation/SETTLEMENT-PLAYTEST.md.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
-- No settlement chest in a realm: a deposit there would bypass the extraction rule.
if not require(Eldoria:WaitForChild("PlaceConfig")).boot(game.PlaceId, game.GameId).settlementChest then
	return
end
local placeBoot = require(Eldoria.PlaceConfig).boot(game.PlaceId, game.GameId)
local GridInventory = require(Eldoria:WaitForChild("GridInventory"))
local Hideout = require(Eldoria:WaitForChild("Hideout"))
local HideoutPlots = require(Eldoria:WaitForChild("HideoutPlots"))
local Loc = require(Eldoria:WaitForChild("Loc"))
local FallDamage = require(script.Parent.FallDamage)
local HideoutRules = require(script.Parent.HideoutRules)
local ItemData = require(Eldoria:WaitForChild("ItemData"))
local WeaponDefs = require(Eldoria:WaitForChild("WeaponDefs"))
local Settlement = require(Eldoria:WaitForChild("Settlement"))
local SettlementSession = require(Eldoria:WaitForChild("SettlementSession"))
local ShieldDefs = require(Eldoria:WaitForChild("ShieldDefs"))
local StarterTools = require(Eldoria:WaitForChild("SurvivorCoreAdapter")).STARTER_TOOLS
local WorldGrantRules = require(Eldoria:WaitForChild("WorldGrantRules"))
local Port = require(script.Parent.EldoriaSurvivorCorePort) -- started by EldoriaServer

local PROMPT_DISTANCE = 10
local USE_DISTANCE = 14 -- a little more than the prompt, so a step back does not break the panel
local REFRESH_DELAY = 0.2 -- inventory changes within this time give one state update
local CHEST_SIZE = Vector3.new(4, 2.5, 2.5)
local FALLBACK_POSITION = Vector3.new(0, 10, 0)

-- Remotes are created at runtime in their own folder (the Remotes folder is Studio-authored).
local folder = Eldoria:FindFirstChild("SettlementRemotes")
if not folder then
	folder = Instance.new("Folder")
	folder.Name = "SettlementRemotes"
	folder.Parent = Eldoria
end
local function remote(name)
	local r = folder:FindFirstChild(name)
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name = name
		r.Parent = folder
	end
	return r
end
local requestRemote = remote("SettlementRequest") -- client -> server: one intent
local updateRemote = remote("SettlementUpdate") -- server -> client: open or result, with state
local gotoRemote = remote("HideoutGoto") -- client -> server: "go to my hideout" (no arguments are read)

local grantBridge = ServerStorage:WaitForChild("EldoriaGrantItem", 30)
if not grantBridge then
	warn("[Eldoria] settlement: EldoriaGrantItem missing; withdrawals will be refused.")
end

local chest = nil

-- ===== Hideout wiring (slice B2; session-only, stages are paid with materials and gold, never Robux) =====
-- The allocator exists before the world is read: fixed ids "plot-N". buildChest resolves their positions later; an
-- id without a position is not offered (reserve answers nil = 'no-plot').
local plotAllocator = HideoutPlots.new(HideoutPlots.slotCandidates())
local plotPositions = {} -- [plot id] = Vector3, set by resolvePlots
local plotGround = {} -- [plot id] = y of the top of the plot part, set by resolvePlots
local plotFacade = {
	reserve = function(key)
		local id = plotAllocator.reserve(key)
		if id ~= nil and plotPositions[id] == nil then
			plotAllocator.release(key)
			return nil
		end
		return id
	end,
	release = plotAllocator.release,
	plotOf = plotAllocator.plotOf,
	freeCount = plotAllocator.freeCount,
}

-- Slice C: the builder is fed by the direct `changed` callback of the session (below) and exists before the session
-- and before the transit holder is set, so an arriving stage is built at once. openStash is filled in further down.
local openStash = nil
-- The uploaded hideout models (Blender); the builder keeps the Part recipe until they are loaded and verified, and for
-- good when they are not. Started here, after the realm early return above, so a realm never loads them.
local hideoutModels = require(script.Parent.HideoutModelLibrary).new()
local builder = require(script.Parent.HideoutBuilder).new({
	models = hideoutModels,
	plotPosition = function(id)
		return plotPositions[id]
	end,
	plotGround = function(id)
		return plotGround[id]
	end,
	openStash = function(player, position)
		if openStash then
			openStash(player, position)
		end
	end,
	warn = function(text)
		warn(text)
	end,
})

hideoutModels.start()

-- ===== Arrival at the hideout (one-time, after a transit or recovery import only) =====
-- The state object exists before the transit holder is set and before the session: an import can run before the goto
-- rules below exist. `goHome` is filled in with them; until then the arrival waits (hasPlot is false).
local ARRIVAL_WINDOW = 60 -- seconds from character-ready in which the arrival may still fire
local ARRIVAL_MAX_WALK = 30 -- studs the player may have moved from where they spawned
local ARRIVAL_STREAM_TIMEOUT = 8 -- seconds to wait for streaming around the hideout
local transitWorld = if placeBoot.transit then require(script.Parent.TransitWorld).get() else nil
local goHome = nil
local session = nil

local function travelling(player)
	-- isTravelling may be absent (older transit object): then nothing is travelling.
	local check = if transitWorld ~= nil then transitWorld.isTravelling else nil
	return type(check) == "function" and check(player) == true
end

-- The same alive test as the session uses.
local function isAlive(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return player.Parent == Players
		and character ~= nil
		and character.Parent ~= nil
		and humanoid ~= nil
		and humanoid.Health > 0
end

local function rootPosition(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else nil
end

local arrival = HideoutRules.newArrival({
	clock = os.clock,
	window = ARRIVAL_WINDOW,
	alive = isAlive,
	travelling = travelling,
	position = rootPosition,
	character = function(player)
		return player.Character
	end,
	walked = function(player, origin)
		local now = rootPosition(player)
		return now == nil or origin == nil or (now - origin).Magnitude > ARRIVAL_MAX_WALK
	end,
	stage = function(player)
		return if session ~= nil then session.stage(player) else nil
	end,
	hasPlot = function(player)
		return goHome ~= nil and builder.plotOf(player) ~= nil
	end,
	go = function(player, guard)
		return goHome(player, guard)
	end,
	noHideout = function(player)
		local text = Loc.format("hideout.arrive_none", nil, player.LocaleId)
		Eldoria.Remotes.Notify:FireClient(
			player,
			text or "You have no hideout yet. Build a campfire to get one.",
			"yellow"
		)
	end,
	spawn = task.spawn,
	delay = function(seconds, fn)
		local thread = task.delay(seconds, fn)
		return function()
			task.cancel(thread)
		end
	end,
})

-- Others listen: (player, stage, plot id or nil). Fires for every stage or plot change, also silent imports, and
-- announces a removal (stage, nil) before the plot is given on.
local hideoutChanged = ServerStorage:FindFirstChild("EldoriaHideoutChanged")
if not hideoutChanged then
	hideoutChanged = Instance.new("BindableEvent")
	hideoutChanged.Name = "EldoriaHideoutChanged"
	hideoutChanged.Parent = ServerStorage
end
-- Plot id -> world position (nil while unknown).
local plotPositionOf = ServerStorage:FindFirstChild("EldoriaHideoutPlotPosition")
if not plotPositionOf then
	plotPositionOf = Instance.new("BindableFunction")
	plotPositionOf.Name = "EldoriaHideoutPlotPosition"
	plotPositionOf.Parent = ServerStorage
end
plotPositionOf.OnInvoke = function(id)
	return plotPositions[id]
end

local GRID_CAPS = { weapon = Settlement.STASH_WEAPON_CAP, shield = Settlement.STASH_SHIELD_CAP }
local function classifyItem(itemId)
	if ShieldDefs.byId[itemId] ~= nil then
		return "shield"
	elseif WeaponDefs.isRolled(itemId) then
		return "weapon"
	end
	return nil
end

local LiveConfig = require(script.Parent.LiveConfig)
local Tuning = require(script.Parent.Tuning)

session = SettlementSession.new(Settlement, ItemData.Get, {
	hideout = Hideout,
	plots = plotFacade,
	userId = function(player)
		return player.UserId
	end,
	canPurchase = function()
		return HideoutRules.canPurchase(placeBoot)
	end,
	-- Shown by the crafting panel only; the craft gate asks the session itself (Port.setWorkbenchLevel below).
	workbenchChanged = function(player, level)
		player:SetAttribute("EldoriaWorkbenchLevel", level)
	end,
	grid = function(_player, stage)
		local w, h = Hideout.grid(stage)
		if w == nil or h == nil then
			return nil -- no stage: the plain list
		end
		return {
			inventory = GridInventory,
			width = w,
			height = h,
			defs = ItemData.Get,
			classify = classifyItem,
			caps = GRID_CAPS,
		}
	end,
	changed = function(player, stage, plot)
		builder.changed(player, stage, plot) -- direct and non-yielding; it pcalls and warns its own errors
		hideoutChanged:Fire(player, stage, plot)
		pcall(arrival.poke, player) -- a plot may now exist for a waiting arrival
		-- State based quest objective (build a campfire): emitted for every announced stage of campfire or
		-- higher, also an import; nothing is remembered here. Below campfire the port emits nothing.
		Port.buildStage(player, stage)
	end,
	-- Live tuning (epic #1): capacity of a NEW section, from the GLOBAL snapshot. setStage later sets W*H.
	stashCapacity = function()
		return LiveConfig.getGlobal(Tuning.KEYS.STASH_CAPACITY)
	end,
	projection = Port.projection,
	pay = Port.stashPay,
	stash = {
		entries = Port.stashEntries,
		-- The weapon records move with the units (inside Port.stashDeposit, and Port.stashGrant).
		deposit = Port.stashDeposit,
		withdraw = function(player, itemId, count, change)
			if not grantBridge then
				return false, "unavailable"
			end
			return Port.stashGrant(player, itemId, count, function()
				return WorldGrantRules.normalize(
					pcall(grantBridge.Invoke, grantBridge, player, itemId, count, "stash", change)
				)
			end)
		end,
		import = Port.stashImport,
		clear = Port.stashClear,
	},
	-- Only items with a rolled record, so that moving other stacks does not redraw the panel.
	stackIds = function(player)
		local ids = Port.stackIds(player)
		for itemId in pairs(ids) do
			if not ShieldDefs.isConditioned(itemId) then
				ids[itemId] = nil
			end
		end
		return ids
	end,
	order = Port.addOrder,
	worn = Port.wornItems,
	detachWorn = Port.stashWorn,
	equipArrived = Port.equipArrived,
	exportWeapons = Port.exportWeapons,
	importWeapons = Port.importWeapons,
	clearWeapons = Port.clearWeapons,
	isLoaded = Port.isLoaded,
	alive = function(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return player.Parent == Players
			and character ~= nil
			and character.Parent ~= nil
			and humanoid ~= nil
			and humanoid.Health > 0
	end,
	-- The hub chest, or the stash chest of the player's OWN building (never somebody else's).
	inRange = function(player)
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root == nil then
			return false
		end
		if
			chest ~= nil
			and chest.Parent ~= nil
			and (root.Position - chest.Position).Magnitude <= USE_DISTANCE
		then
			return true
		end
		local own = builder.stashPositionOf(player)
		return own ~= nil and (root.Position - own).Magnitude <= USE_DISTANCE
	end,
	clock = os.clock,
	-- Hub: every known item. Elsewhere the Studio list.
	depositRule = if placeBoot.openDeposits
		then function(itemId)
			return ItemData.Get(itemId) ~= nil
		end
		else nil,
	-- The starter kit comes again with every join, so one of each tool stays; only a surplus is stored.
	keep = function(itemId)
		return if table.find(StarterTools, itemId) then 1 else 0
	end,
	-- Set by EldoriaServer once the kit is in the inventory; arrived loot goes in after it.
	lootReady = function(player)
		return player:GetAttribute("EldoriaStarterKit") == true
	end,
	notify = function(player, text, color)
		Eldoria.Remotes.Notify:FireClient(player, text, color)
	end,
	isStudio = function()
		return RunService:IsStudio()
	end,
	warn = function(text)
		warn(text)
	end,
})

-- Recipes with a workbenchLevel. Without this (a realm, or an early stop of this script) they stay refused.
Port.setWorkbenchLevel(session.workbenchLevel)
-- The stage a quest with a build objective reads when it starts (a realm never gets here, so it never emits).
Port.setBuildStage(session.stage)

-- Studio-only test save of the hub (ADR 0028); no other place hands the session out.
local StudioTestSave = require(script.Parent.StudioTestSave)
if StudioTestSave.isActive(RunService:IsStudio(), placeBoot.role) then
	StudioTestSave.provide({ session = session })
end

-- [player] = { view = last state sent, queued }; created only by the prompt.
local watched = {}

-- Shown numbers follow the inventory. The event can fire inside a running withdraw, so this only marks the
-- player; the view is read later.
local function queueView(player)
	local entry = watched[player]
	if entry == nil or entry.queued then
		return
	end
	entry.queued = true
	task.delay(REFRESH_DELAY, function()
		if watched[player] ~= entry then
			return -- left, or opened the chest again
		end
		entry.queued = false
		local view = session.view(player)
		if view == nil or SettlementSession.sameView(entry.view, view) then
			return
		end
		entry.view = view
		updateRemote:FireClient(player, { kind = "state", state = view })
	end)
end

-- Character-ready starts the arrival window; a death cancels it. Both are no-ops for a player who is not armed.
local hooked = {} -- [player] = the character already hooked (repeats are ignored)
local function hookCharacter(player, character)
	if hooked[player] == character then
		return
	end
	hooked[player] = character
	task.spawn(function()
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid == nil or player.Character ~= character then
			return
		end
		humanoid.Died:Connect(function()
			arrival.cancel(player)
		end)
		-- CharacterAdded fires before the character is parented and placed at its spawn.
		HideoutRules.awaitPlaced({
			parented = function()
				return character:IsDescendantOf(workspace)
			end,
			onParented = function(fn)
				local connection = character.AncestryChanged:Connect(fn)
				return function()
					connection:Disconnect()
				end
			end,
			current = function()
				return player.Character == character and player.Parent == Players
			end,
			onGone = function(fn)
				local connections = {
					player.CharacterAdded:Connect(fn),
					player.CharacterRemoving:Connect(fn),
					Players.PlayerRemoving:Connect(function(leaving)
						if leaving == player then
							fn()
						end
					end),
				}
				return function()
					for _, connection in ipairs(connections) do
						connection:Disconnect()
					end
				end
			end,
			defer = function(fn)
				task.spawn(function()
					task.wait() -- one step for the spawn placement
					fn()
				end)
			end,
			ready = function()
				return humanoid.Health > 0 and character:WaitForChild("HumanoidRootPart", 10) ~= nil
			end,
			delay = function(seconds, fn)
				local thread = task.delay(seconds, fn)
				return function()
					pcall(task.cancel, thread)
				end
			end,
			cap = 60,
			warn = function(text)
				warn(text)
			end,
		}, function()
			arrival.characterReady(player)
			arrival.poke(player)
		end)
	end)
end

local function watch(player)
	session.join(player)
	player.CharacterAdded:Connect(function(character)
		hookCharacter(player, character)
	end)
	if player.Character ~= nil then
		hookCharacter(player, player.Character)
	end
	for _, attribute in ipairs({ "EldoriaStarterKit", "EldoriaLoadState" }) do
		player:GetAttributeChangedSignal(attribute):Connect(function()
			session.deliverLoot(player)
			queueView(player)
		end)
	end
end
Players.PlayerRemoving:Connect(session.leave)
Players.PlayerRemoving:Connect(function(player)
	watched[player] = nil
end)
Players.PlayerRemoving:Connect(arrival.forget)
Players.PlayerRemoving:Connect(function(player)
	hooked[player] = nil
end)
Players.PlayerAdded:Connect(watch)
for _, player in ipairs(Players:GetPlayers()) do
	watch(player)
end

-- The chest content travels with the player between hub and realms (ADR 0024). After a disconnect in a realm the same
-- import adds the recovered content to a chest that may already be in use, also up to a minute after the join.
if placeBoot.transit then
	require(script.Parent.TransitWorld).get().setHolder({
		freeze = session.freeze,
		release = function(player, travelled)
			session.release(player, travelled)
			queueView(player)
		end,
		import = function(player, stash, id, extras)
			if player.Parent ~= Players then
				return false
			end
			session.join(player)
			queueView(player)
			local stored = session.import(player, stash, id, extras)
			if stored then
				-- Only a claimed transit or recovery record arms the one-time go home; a join without one never does.
				arrival.arm(player)
				arrival.poke(player)
			end
			return stored
		end,
	})
end

requestRemote.OnServerEvent:Connect(function(player, request)
	local result = session.handle(player, request)
	result.kind = "result"
	if result.state and watched[player] then
		watched[player].view = result.state
	end
	updateRemote:FireClient(player, result)
end)

local inventoryChanged = ServerStorage:WaitForChild("EldoriaInventoryChanged", 30)
if inventoryChanged then
	inventoryChanged.Event:Connect(queueView)
else
	warn("[Eldoria] settlement: EldoriaInventoryChanged missing; the panel updates on actions only.")
end

-- ========================= CHEST =========================

-- At the part tagged SettlementChestAnchor, else beside the Studio-authored StashChest, else beside a
-- SpawnLocation, else a fixed position.
local function findAnchor()
	for _, marker in CollectionService:GetTagged("SettlementChestAnchor") do
		if marker:IsA("BasePart") and marker:IsDescendantOf(workspace) then
			return marker.Position, marker
		end
	end
	local pois = workspace:WaitForChild("GreenvalePOIs", 10)
	local homeBase = pois and pois:WaitForChild("HomeBase", 5)
	local stashChest = homeBase and homeBase:WaitForChild("StashChest", 5)
	if stashChest and stashChest:IsA("PVInstance") then
		return stashChest:GetPivot().Position + Vector3.new(7, 0, 0), stashChest
	end
	local spawnPart = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	if spawnPart then
		return spawnPart.Position + Vector3.new(10, 0, 0), spawnPart
	end
	return FALLBACK_POSITION, nil
end

local function buildChest()
	local position, anchor = findAnchor()
	local ignore = { anchor }
	for _, player in ipairs(Players:GetPlayers()) do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = ignore
	-- Starts only a little above the anchor, so a roof is not taken for the ground.
	local hit = workspace:Raycast(position + Vector3.new(0, 5, 0), Vector3.new(0, -60, 0), params)
	local ground = if hit then hit.Position else position

	local part = Instance.new("Part")
	part.Name = "SettlementChest"
	part.Size = CHEST_SIZE
	part.Position = ground + Vector3.new(0, CHEST_SIZE.Y / 2, 0)
	part.Anchored = true
	part.Material = Enum.Material.WoodPlanks
	part.Color = Color3.fromRGB(140, 95, 50)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Open"
	prompt.ObjectText = "Settlement Chest"
	prompt.HoldDuration = 0.5
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = PROMPT_DISTANCE
	prompt.Parent = part
	prompt.Triggered:Connect(function(player)
		if player.Parent ~= Players then
			return
		end
		local view = session.view(player)
		watched[player] = { view = view, queued = false }
		updateRemote:FireClient(
			player,
			{ kind = "open", state = view, position = part.Position, range = USE_DISTANCE }
		)
	end)

	chest = part
	part.Parent = workspace
	print("[Eldoria] Settlement chest online at " .. tostring(part.Position) .. " (session-only, not saved).")
end

buildChest()

-- The stash chest of an own building: the same panel, but the client measures its distance from THIS chest. The
-- builder has already checked owner and distance; the position comes from the server's own building.
openStash = function(player, position)
	if player.Parent ~= Players then
		return
	end
	local view = session.view(player)
	watched[player] = { view = view, queued = false }
	updateRemote:FireClient(
		player,
		{ kind = "open", state = view, position = position, range = USE_DISTANCE }
	)
end

-- Plots: parts tagged HomePlot at least 96 studs wide, in PlotId order. Without them, in Studio or in a hub that has no
-- HomePlot at all (HideoutRules.useFallbackPlots), a few code-made 96x96 fallback plots in a row on the +Z side of the
-- chest, 110 studs apart. Positions only; release and re-reserve live in the session.
local function resolvePlots()
	local parts, list = {}, {}
	for _, part in CollectionService:GetTagged("HomePlot") do
		if part:IsA("BasePart") and part:IsDescendantOf(workspace) then
			table.insert(parts, part)
			table.insert(list, {
				plotId = part:GetAttribute("PlotId"),
				name = part:GetFullName(),
				sizeX = part.Size.X,
				sizeZ = part.Size.Z,
			})
		end
	end
	local picked = HideoutPlots.select(list)
	for order, index in ipairs(picked) do
		plotPositions["plot-" .. order] = parts[index].Position
		plotGround["plot-" .. order] = parts[index].Position.Y + parts[index].Size.Y / 2
	end
	if chest ~= nil and HideoutRules.useFallbackPlots(placeBoot, RunService:IsStudio(), #parts, #picked) then
		for i = 1, 4 do
			local part = Instance.new("Part")
			part.Name = "FallbackHomePlot" .. i
			part.Size = Vector3.new(96, 1, 96)
			part.Position = chest.Position + Vector3.new(0, -1, 110 * i)
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.Transparency = 0.85
			part:SetAttribute("PlotId", string.format("fallback-%02d", i))
			CollectionService:AddTag(part, "HomePlot")
			part.Parent = workspace
			plotPositions["plot-" .. i] = part.Position
			plotGround["plot-" .. i] = part.Position.Y + part.Size.Y / 2
			print("[Eldoria] fallback home plot " .. i .. " at " .. tostring(part.Position))
		end
	end
end
resolvePlots()
-- Imports may have arrived before the positions existed: give those players a plot and announce it.
session.refreshPlots()

-- ===== "Go to my hideout" (client button; the server decides) =====
local GOTO_INTERVAL = 3 -- seconds between two uses per player
local gotoRules = HideoutRules.newGoto({
	interval = GOTO_INTERVAL,
	clock = os.clock,
	alive = isAlive,
	hasPlot = function(player)
		return builder.plotOf(player) ~= nil
	end,
	travelling = travelling,
	landing = function(player)
		return builder.landingOf(player)
	end,
	refuse = function(player)
		local text = Loc.format("hideout.go_refused", nil, player.LocaleId)
		Eldoria.Remotes.Notify:FireClient(
			player,
			text or "You cannot go to your hideout right now.",
			"yellow"
		)
	end,
	-- Streaming can take a while; HideoutRules reads alive, plot, travelling and the landing point again after it.
	stream = function(player, target)
		player:RequestStreamAroundAsync(target.Position)
	end,
	-- The arrival waits for streaming at most ARRIVAL_STREAM_TIMEOUT seconds, then goes on (the teleport still checks).
	streamQuiet = function(player, target)
		local thread = coroutine.running()
		local done, waiting = false, false
		local function finish()
			if not done then
				done = true
				if waiting then
					task.spawn(thread)
				end
			end
		end
		task.spawn(function()
			pcall(player.RequestStreamAroundAsync, player, target.Position)
			finish()
		end)
		task.delay(ARRIVAL_STREAM_TIMEOUT, finish)
		if not done then
			waiting = true
			coroutine.yield()
		end
	end,
	teleport = function(player, landing)
		local character = player.Character
		if character ~= nil then
			FallDamage.moved(character)
			character:PivotTo(landing)
		end
	end,
})

Players.PlayerRemoving:Connect(gotoRules.forget)

-- From here the arrival can move a player; anybody who waited for the goto rules gets one more look.
goHome = gotoRules.silent
for _, player in ipairs(Players:GetPlayers()) do
	arrival.poke(player)
end

gotoRemote.OnServerEvent:Connect(function(player)
	-- The decisions (rate limit, plot, alive, travel, re-check after streaming) live in HideoutRules.
	task.spawn(gotoRules.request, player)
end)
