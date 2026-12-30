--!strict
-- Roblox wiring of the gated extraction-run TEST slice (EXPEDITION-DESIGN section 5a, owner
-- 2026-12-22; INTERIM, non-durable, test place only). The pure rules live in RunController and
-- ExpeditionStash; this module only connects them to the world: two prompts on parts that already
-- exist in Studio, the live inventory ports and the player attributes the HUD reads.
--
-- Two modes, chosen by PlaceConfig.runSliceEnabled(deps.role, ExpeditionConfig.ENABLED):
--   * sandbox: only with ENABLED (false as shipped). Start and extraction prompts sit on the Studio
--     parts START_PART_NAME / EXTRACT_PART_NAME.
--   * realm: always on. Every new character is placed at a start of the run layout (RealmLayout; without
--     one near a SpawnZone) and its run starts without a prompt (RealmEntry); extraction prompts sit at
--     the layout's extraction points (without any at every free ExtractionPoint) and the range is
--     horizontal (RealmWorld).
-- Otherwise start() creates NOTHING: no prompt, no attribute, no connection, no timer. It also starts no
-- run (with one warning) when the markers do not exist; this module never edits the world. A realm without
-- markers still places characters on the ground and still lets them go home.
--
-- Leaving a realm: the client may send one intent, "start" or "cancel" (RealmExit). With an active run it
-- drives the abort channel of RunController; without one the player goes straight back to the hub.
--
-- Nothing is saved: the stash is server memory. In a realm it goes back to the hub with the player once the
-- run has ended (RealmReturn, Transit, ADR 0024). A player who disconnects there is treated like a dead one:
-- captureLeave stores the stash and the worn gear for the next join of a hub (RealmLeave). The death path
-- is unchanged: the existing death hook drains the inventory into a ground bag and only then calls
-- handle.markDead. In the normal mode the drain leaves worn gear on. After a death
-- in a realm the player respawns there with it and RealmEntry starts the next run, so the bag can be fetched. The
-- 60-minute timeout kills the character so that the same path runs, but then the player returns to the hub.
-- Timeout, abort and "Return to hub" send the worn gear home in the stash (normal mode only).
--
-- deps (all supplied by EldoriaServer):
--   role -> "hub" | "realm" | "sandbox"            PlaceConfig role of this place
--   whenLoaded(player, fn) -> cancel               runs fn once when the load state is Ready
--   onInventoryChanged(fn(player)) -> connection   after every inventory sync
--   projection(player) -> { [itemId] = count }     live inventory
--   isLoaded(player) -> boolean
--   remove(player, itemId, count) -> boolean       removes exactly `count` or false
--   restore(player, itemId, count) -> boolean      add-back, false when it does not fit
--   spill(player, itemId, count) -> ()             last resort, becomes a ground bag
--   wornCount(player) -> number                    worn equipment pieces
--   wornItems(player), detachWorn(player), equipArrived(player, slot, itemId)   worn equipment on a journey
--   mode() -> "normal" | "hardcore"                 GameMode, the same source as the death drain
--   destroyTools(player, itemId) -> ()             the Tools follow what is still worn
--   discardCarried(player) -> ()                   destroys everything beyond the starter kit, no bag
--   resync(player) -> ()                           push the changed inventory to the client
--   notify(player, message, color?) -> ()   message: a string, or { key, args } of the Loc catalog
--   transit -> Transit instance, realm only
--   grant(player, itemId, count)           realm: loadout from the travelling stash into the backpack; also the
--                                          bandages of the visit (RealmRation)
--   order(basket) -> ids                   realm: delivery order of the loadout
--   importWeapons, exportWeapons, clearWeapons   realm: the weapon records of that stash
--   firstSuccess?  { bind, onRunStarted, onRunEnded, onLeave, extractPoint }   the starter mission (FirstSuccessWorld);
--                                          every call is pcall wrapped. bind({ requestExtract, pointChanged }) hands it
--                                          the one extraction request; onRunEnded(player, outcome, lots) gets the lots
--                                          of an extraction; extractPoint(player) is an extra point for this player
--                                          alone (MissionPoint)

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))
local Config = require(Eldoria:WaitForChild("ExpeditionConfig"))
local HealingUse = require(Eldoria:WaitForChild("HealingUse"))
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local ExpeditionRun = require(script.Parent.ExpeditionRun)
local ExpeditionStash = require(script.Parent.ExpeditionStash)
local MissionPoint = require(script.Parent.MissionPoint)
local RealmEntry = require(script.Parent.RealmEntry)
local RealmExit = require(script.Parent.RealmExit)
local RealmLayout = require(script.Parent.RealmLayout)
local RealmLeave = require(script.Parent.RealmLeave)
local RealmRation = require(script.Parent.RealmRation)
local RealmReturn = require(script.Parent.RealmReturn)
local RealmRules = require(script.Parent.RealmRules)
local RealmWorld = require(script.Parent.RealmWorld)
local RunController = require(script.Parent.RunController)
local LiveConfig = require(script.Parent.LiveConfig)
local Tuning = require(script.Parent.Tuning)

local START_PART_NAME = "ExpeditionStart"
local EXTRACT_PART_NAME = "ExpeditionExtract"
local EXIT_REMOTE_NAME = "RealmExitRequest" -- client -> server: "start" or "cancel" (EldoriaRealmExit)

local ExpeditionWorld = {}

-- The starter mission hooks must never break a run: a throw is only warned.
local function mission(deps: any, hook: string, player: any, ...: any)
	local target = deps.firstSuccess
	if target == nil then
		return
	end
	local ok, err = pcall(target[hook], player, ...)
	if not ok then
		warn("[FirstSuccess] " .. hook .. ": " .. tostring(err))
	end
end

export type Handle = {
	markDead: (player: any) -> (),
	captureLeave: (player: any) -> (), -- before the inventory of a leaving player is forgotten; onLeave comes later
	onLeave: (player: any) -> (),
	shutdown: () -> (),
	isLeaving: (player: any) -> boolean, -- on the way back to the hub: no ground bag any more
	enabled: boolean,
}

local function inertHandle(): Handle
	return {
		markDead = function(_player: any) end,
		captureLeave = function(_player: any) end,
		onLeave = function(_player: any) end,
		shutdown = function() end,
		isLeaving = function(_player: any): boolean
			return false
		end,
		enabled = false,
	}
end

-- Message keys of the catalog (Loc): the client translates them.
local REFUSAL_KEY: { [string]: string } = {
	cooldown = "refusal.cooldown",
	already_running = "refusal.already_running",
	not_loaded = "refusal.not_loaded",
	dead = "refusal.dead",
	worn_equipment = "refusal.worn_equipment",
	not_empty = "refusal.not_empty",
	no_run = "refusal.no_run",
	channelling = "refusal.channelling",
	out_of_range = "refusal.out_of_range",
	expired = "refusal.expired",
	nothing_to_extract = "refusal.nothing_to_extract",
	illegal_state = "refusal.illegal_state",
	returning = "refusal.returning",
	aborting = "refusal.aborting",
	in_combat = "refusal.in_combat",
	grant_pending = "refusal.grant_pending",
	no_markers = "refusal.no_markers",
	no_spawn = "refusal.no_spawn",
}

local ABORT_CANCEL_KEY: { [string]: string } = {
	damage = "cancel.damage",
	dead = "cancel.dead",
	cancelled = "cancel.stay",
	error = "cancel.error",
}

local CANCEL_KEY: { [string]: string } = {
	out_of_range = "cancel.out_of_range",
	nothing_to_extract = "cancel.nothing_to_extract",
	error = "cancel.error",
}

-- Where a run begins and ends in this place. zones == nil means a start prompt on startPart.
type Anchors = {
	startPart: BasePart?,
	zones: { any }?,
	extraction: { any }, -- { x, z, position } per usable extraction point
	inRange: (position: Vector3) -> boolean,
	promptParents: () -> { Instance },
}

local function studioAnchors(): Anchors?
	local startPart = workspace:FindFirstChild(START_PART_NAME, true)
	local extractPart = workspace:FindFirstChild(EXTRACT_PART_NAME, true)
	if not (startPart and startPart:IsA("BasePart") and extractPart and extractPart:IsA("BasePart")) then
		warn(
			"[Expedition] test slice is on but the Studio parts "
				.. START_PART_NAME
				.. " and "
				.. EXTRACT_PART_NAME
				.. " were not found; staying off"
		)
		return nil
	end
	local extractBase = extractPart :: BasePart
	local position = extractBase.Position
	return {
		startPart = startPart :: BasePart,
		zones = nil,
		extraction = { { x = position.X, z = position.Z, position = position } },
		inRange = function(from: Vector3): boolean
			return (from - extractBase.Position).Magnitude <= Config.EXTRACT_RADIUS_STUDS
		end,
		promptParents = function()
			return { extractBase :: Instance }
		end,
	}
end

local function realmAnchors(): Anchors?
	local plan = RealmLayout.get()
	local zones = RealmLayout.zones(plan, RealmWorld.spawnZones())
	local extraction = if #plan.extraction > 0
		then RealmWorld.planExtractionPoints(plan.extraction)
		else RealmWorld.freeExtractionPoints()
	if #zones == 0 or #extraction == 0 then
		warn(
			string.format(
				"[Expedition] realm has %d start zones and %d extraction points; staying off",
				#zones,
				#extraction
			)
		)
		return nil
	end
	return {
		startPart = nil,
		zones = zones,
		extraction = extraction,
		inRange = function(from: Vector3): boolean
			local _, distance = RealmRules.nearest(extraction, from.X, from.Z)
			return distance <= Config.EXTRACT_RADIUS_STUDS
		end,
		promptParents = function()
			local holders: { Instance } = {}
			for _, point in ipairs(extraction) do
				table.insert(holders, RealmWorld.promptHolder(point))
			end
			return holders
		end,
	}
end

local function cancellableDelay(seconds: number, fn: () -> ()): () -> ()
	local thread = task.delay(seconds, fn)
	return function()
		pcall(task.cancel, thread)
	end
end

function ExpeditionWorld.start(deps: any): Handle
	if not PlaceConfig.runSliceEnabled(deps.role, Config.ENABLED) then
		return inertHandle()
	end
	local realm = deps.role == "realm"
	local stash: any = nil
	local returns: any = nil
	local controller: any = nil -- stays nil where no run is possible
	if realm and deps.transit then
		returns = RealmReturn.new({
			extracted = function(player: any): { [string]: number }
				return if stash then stash:totals(player) else {}
			end,
			equipped = function(player: any): { [string]: string }
				return if stash then stash:equipped(player) else {}
			end,
			worn = deps.wornItems,
			equipArrived = deps.equipArrived,
			mode = deps.mode,
			packWorn = function(key: string, payload: any): string
				return if stash then stash.grantor(key, payload) else "rejected"
			end,
			dropExtracted = function(player: any)
				if stash then
					stash:dropOwner(player)
				end
			end,
			canTravel = function(player: any): boolean
				return deps.transit.canTeleport(player)
			end,
			isLoaded = deps.isLoaded,
			projection = deps.projection,
			grant = deps.grant,
			order = deps.order,
			-- Only into a run: without one (no spawn, refused start) "Return to hub" would lose the loadout.
			lootReady = function(player: any): boolean
				return player:GetAttribute("EldoriaStarterKit") == true
					and controller ~= nil
					and controller:info(player) ~= nil
			end,
			importWeapons = deps.importWeapons,
			exportWeapons = deps.exportWeapons,
			clearWeapons = deps.clearWeapons,
			depart = function(player: any): (boolean, string)
				return deps.transit.depart(player, PlaceConfig.HUB_PLACE_ID, { persistent = true })
			end,
			delay = cancellableDelay,
			tell = deps.notify,
		})
	end
	local leaving: any = nil
	if returns then
		leaving = RealmLeave.new({
			arrivalUnresolved = deps.transit.arrivalUnresolved,
			isTravelling = deps.transit.isTravelling,
			leave = deps.transit.leave,
			recoveriesPending = deps.transit.recoveriesPending,
			recover = function(player: any, items: any, extras: any)
				deps.transit.recover(player, items, extras, PlaceConfig.HUB_PLACE_ID)
			end,
			canTravel = deps.transit.canTeleport,
			isReturning = returns.isReturning,
			packWorn = function(player: any)
				if stash == nil then
					return -- a realm without markers handed nothing out
				end
				local info = controller and controller:info(player)
				returns.packWorn(player, if info then info.runId else HttpService:GenerateGUID(false))
			end,
			freeze = returns.freeze,
			spawn = task.spawn,
			now = os.clock,
			sleep = task.wait,
			warn = function(message: string)
				warn("[Expedition] " .. message)
			end,
		})
		game:BindToClose(function()
			leaving.close(Players:GetPlayers())
		end)
	end
	-- Bandages of a visit, after the carried gear so that it counts.
	local ration: any = if returns
		then RealmRation.new(HealingUse, {
			runId = function(player: any): string?
				local info = controller and controller:info(player)
				return info and info.runId
			end,
			ready = function(player: any): boolean
				return player:GetAttribute("EldoriaStarterKit") == true and deps.isLoaded(player)
			end,
			held = function(player: any): number
				return deps.projection(player)[HealingUse.RATION_ITEM] or 0
			end,
			grant = function(player: any, count: number)
				local before = deps.projection(player)[HealingUse.RATION_ITEM] or 0
				deps.grant(player, HealingUse.RATION_ITEM, count)
				if (deps.projection(player)[HealingUse.RATION_ITEM] or 0) > before then
					local key = HealingUse.KEY_NAME
					deps.notify(player, { key = "run.bandages", args = { button = key } }, "green")
				end
			end,
		})
		else nil
	local function supply(player: any)
		returns.deliver(player)
		ration.supply(player)
	end
	local found = if realm then realmAnchors() else studioAnchors()
	if returns then
		deps.transit.setHolder({
			freeze = returns.freeze,
			release = returns.release,
			import = function(player: any, items: any, id: string, extras: any): boolean
				if found == nil then
					-- Nothing is handed out.
					extras = if extras
						then { weapons = extras.weapons, stage = extras.stage, workbench = extras.workbench }
						else nil
				end
				local ok = returns.import(player, items, id, extras)
				if found == nil then
					returns.runEnded(player) -- no run is possible here: straight back
				end
				ration.supply(player)
				return ok
			end,
		})
	end
	local connections: { RBXScriptConnection } = {}

	local function tellRefusal(player: any, code: string)
		deps.notify(player, { key = REFUSAL_KEY[code] or "refusal.illegal_state" }, "yellow")
	end

	-- The one client intent of a realm. It is wired before the marker check below, so a player can go home
	-- even from a realm without usable markers.
	local exit: any = nil
	if returns then
		-- The loadout follows the starter kit and the run, never before the join default inventory.
		local function watchKit(player: any)
			for _, attribute in ipairs({ "EldoriaStarterKit", "EldoriaLoadState" }) do
				table.insert(
					connections,
					player:GetAttributeChangedSignal(attribute):Connect(function()
						supply(player)
					end)
				)
			end
		end
		table.insert(connections, Players.PlayerAdded:Connect(watchKit))
		for _, player in ipairs(Players:GetPlayers()) do
			watchKit(player)
		end
		exit = RealmExit.new({
			now = os.clock,
			isLoaded = deps.isLoaded,
			isReturning = returns.isReturning,
			hasRun = function(player: any): boolean
				return controller ~= nil and controller:info(player) ~= nil
			end,
			requestAbort = function(player: any): any
				return controller:requestAbort(player)
			end,
			cancelAbort = function(player: any)
				if controller then
					controller:cancelAbort(player)
				end
			end,
			goHome = function(player: any)
				-- No stash (a realm without markers): nothing was handed out, so there is nothing to pack.
				returns.runEnded(player, if stash then HttpService:GenerateGUID(false) else nil)
			end,
			refused = tellRefusal,
		}, Config.REQUEST_COOLDOWN_SECONDS)
		local remote = Instance.new("RemoteEvent")
		remote.Name = EXIT_REMOTE_NAME
		table.insert(connections, remote.OnServerEvent:Connect(exit.handle))
		remote.Parent = Eldoria
	end

	local entry: any = nil
	local characterConnections: { [any]: RBXScriptConnection } = {}
	local healthConnections: { [any]: RBXScriptConnection } = {}

	local function unwatchHealth(player: any)
		local connection = healthConnections[player]
		healthConnections[player] = nil
		if connection then
			connection:Disconnect()
		end
	end

	-- Reports every decrease of health to the controller (abort channel and lock).
	local function watchHealth(player: any, character: any)
		unwatchHealth(player)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid == nil or player.Parent ~= Players or player.Character ~= character then
			return
		end
		local health = humanoid.Health
		unwatchHealth(player)
		healthConnections[player] = humanoid.HealthChanged:Connect(function(now: number)
			if now < health and controller then
				controller:noteDamage(player)
			end
			health = now
		end)
	end

	local function unwatch(player: any)
		local connection = characterConnections[player]
		characterConnections[player] = nil
		if connection then
			connection:Disconnect()
		end
		unwatchHealth(player)
		if entry then
			entry.leave(player)
		end
	end

	-- Every character of a realm is placed on the ground first; `start` then begins its run.
	local function wireEntry(zones: { any }, start: (any) -> any)
		entry = RealmEntry.new({
			hold = function(_player: any, character: any): boolean
				return RealmWorld.hold(character)
			end,
			release = function(_player: any, character: any)
				RealmWorld.release(character)
			end,
			pickPoint = function()
				return RealmWorld.pickSpawn(zones)
			end,
			groundBelow = RealmWorld.groundBelow,
			stream = RealmWorld.stream,
			isCurrent = function(player: any, character: any): boolean
				local humanoid = character:FindFirstChildOfClass("Humanoid")
				return player.Parent == Players
					and player.Character == character
					and humanoid ~= nil
					and humanoid.Health > 0
			end,
			place = function(_player: any, character: any, point: any)
				RealmWorld.place(character, point)
			end,
			whenLoaded = deps.whenLoaded,
			start = function(player: any)
				if returns and returns.isReturning(player) then
					return { ok = false, code = "returning" }
				end
				local result = start(player)
				if returns and result.ok then
					supply(player) -- now that the run exists; a later kit or arrival is covered above
				end
				if result.ok then
					mission(deps, "onRunStarted", player)
				end
				return result
			end,
			delay = cancellableDelay,
			refused = tellRefusal,
			warn = function(message: string)
				warn("[Expedition] realm entry: " .. message)
			end,
		})
		local function watch(player: any)
			characterConnections[player] = player.CharacterAdded:Connect(function(character)
				task.spawn(watchHealth, player, character)
				entry.enter(player, character)
			end)
			if player.Character then
				task.spawn(watchHealth, player, player.Character)
				task.spawn(entry.enter, player, player.Character)
			end
		end
		table.insert(connections, Players.PlayerAdded:Connect(watch))
		for _, player in ipairs(Players:GetPlayers()) do
			watch(player)
		end
	end

	if found == nil then
		local inert = inertHandle()
		if returns then
			wireEntry(RealmWorld.spawnZones(), function(_player: any): any
				return { ok = false, code = "no_markers" }
			end)
			inert.isLeaving = returns.isReturning
			inert.captureLeave = leaving.capture
			inert.onLeave = function(player: any)
				returns.leave(player)
				ration.leave(player)
				exit.leave(player)
				unwatch(player)
			end
		end
		return inert
	end
	local anchors: Anchors = found
	-- The controller sees the effective switch; the shipped constant stays false.
	local config: any = table.clone(Config)
	config.ENABLED = true
	config.CARRY_GEAR = realm
	table.freeze(config)

	-- Every extraction point of this place as JSON [[x, y, z], ...], for the direction display and a map.
	local list = {}
	for _, point in ipairs(anchors.extraction) do
		table.insert(list, { point.position.X, point.position.Y, point.position.Z })
	end
	local globalPoints = HttpService:JSONEncode(list)

	-- The mission's own point of this player; a throw means no point.
	local function missionPoint(player: any): MissionPoint.Point?
		local point, err = MissionPoint.read(deps.firstSuccess, player)
		if err then
			warn("[FirstSuccess] extractPoint: " .. err)
		end
		return point
	end

	local function publishedPoints(player: any): string
		local point = missionPoint(player)
		return if point then HttpService:JSONEncode(MissionPoint.with(list, point)) else globalPoints
	end

	local function rootPosition(player: any): Vector3?
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root.Position else nil
	end

	local function humanoidOf(player: any): Humanoid?
		local character = player.Character
		return character and character:FindFirstChildOfClass("Humanoid")
	end

	-- HUD contract: read-only player attributes (state, server-time deadlines).
	local function publish(player: any)
		if player.Parent ~= Players or controller == nil then
			return
		end
		local info = controller:info(player)
		player:SetAttribute("ExpeditionState", if info then info.state else nil)
		player:SetAttribute("ExpeditionEndsAt", if info then info.endsAt else nil)
		player:SetAttribute("ExpeditionChannelEndsAt", if info then info.channelEndsAt else nil)
		player:SetAttribute("ExpeditionAbortEndsAt", if info then info.abortEndsAt else nil)
		local extractPoints = publishedPoints(player)
		player:SetAttribute("ExpeditionExtractPoints", if info then extractPoints else nil)
	end

	stash = ExpeditionStash.new({
		held = function(player: any)
			return deps.projection(player)
		end,
		remove = function(player: any, itemId: string, count: number): boolean
			if deps.remove(player, itemId, count) ~= true then
				return false
			end
			-- Only worn pieces have Tools; checked when no unit of the item is left in the grid.
			local left = deps.projection(player)[itemId]
			if left == nil or left < 1 then
				deps.destroyTools(player, itemId)
			end
			return true
		end,
		restore = function(player: any, itemId: string, count: number): boolean
			return deps.restore(player, itemId, count) == true
		end,
		spill = function(player: any, itemId: string, count: number)
			deps.spill(player, itemId, count)
		end,
		warn = function(message: string)
			warn(message)
		end,
		worn = deps.wornItems,
		detachWorn = deps.detachWorn,
		equipArrived = deps.equipArrived,
	})

	local function text(player: any, message: any, color: string?)
		deps.notify(player, message, color)
	end

	-- For the texts only. A throw here must not skip the return at the end of a run.
	local function wornStays(): boolean
		local ok, mode = pcall(deps.mode)
		return ok and mode == "normal"
	end

	controller = RunController.new({
		ExpeditionRun = ExpeditionRun,
		stash = stash,
		config = config,
		deathDrop = function(projection: any)
			local plan = Adapter.deathDrop(projection, Adapter.STARTER_TOOLS)
			-- The bandages of the run stay in the realm: neither a reason to extract nor something to collect.
			return if realm then HealingUse.keepRation(plan) else plan
		end,
		now = function(): number
			return workspace:GetServerTimeNow()
		end,
		delay = cancellableDelay,
		newId = function(): string
			return HttpService:GenerateGUID(false)
		end,
		ports = {
			-- Live tuning (epic #1): read once when a run starts, which is the experiment exposure.
			runLimits = function(player: any)
				return {
					timeoutSeconds = LiveConfig.getPlayer(player, Tuning.KEYS.RUN_TIMEOUT_SECONDS),
					extractChannelSeconds = LiveConfig.getPlayer(player, Tuning.KEYS.EXTRACT_CHANNEL_SECONDS),
				}
			end,
			projection = function(player: any)
				return deps.projection(player)
			end,
			isLoaded = function(player: any): boolean
				return deps.isLoaded(player) == true
			end,
			isAlive = function(player: any): boolean
				local humanoid = humanoidOf(player)
				return player.Parent == Players and humanoid ~= nil and humanoid.Health > 0
			end,
			wornCount = function(player: any): number
				return deps.wornCount(player)
			end,
			wornItems = deps.wornItems,
			inRange = function(player: any): boolean
				local position = rootPosition(player)
				if position == nil then
					return false
				end
				return anchors.inRange(position)
					or MissionPoint.inRange(
						missionPoint(player),
						position.X,
						position.Z,
						Config.EXTRACT_RADIUS_STUDS
					)
			end,
			kill = function(player: any)
				local humanoid = humanoidOf(player)
				if humanoid == nil then
					error("no character to kill") -- only a throw is retried by the controller
				end
				humanoid.Health = 0
			end,
			notify = function(player: any, kind: string, data: any)
				if kind == "started" then
					text(player, { key = "run.started" }, "green")
				elseif kind == "extract_started" then
					text(player, { key = "run.extracting" }, "yellow")
				elseif kind == "extract_cancelled" then
					local reason = if type(data) == "table" then data.reason else nil
					text(player, {
						key = "run.extract_cancelled",
						args = { reason = { key = CANCEL_KEY[reason] or "cancel.retry" } },
					}, "yellow")
				elseif kind == "extracted" then
					text(
						player,
						if returns then { key = "run.extracted_hub" } else { key = "run.extracted_test" },
						"green"
					)
					deps.resync(player)
				elseif kind == "extract_rejected" then
					text(player, { key = "run.extract_failed" }, "red")
					deps.resync(player)
				elseif kind == "dead" then
					local ending = "run.dead"
					if returns and data.timedOut then
						ending = if wornStays() then "run.timeout_lost_worn_kept" else "run.timeout_lost"
					elseif returns then
						ending = if wornStays() then "run.dead_lost_worn_kept" else "run.dead_lost"
					end
					text(player, { key = ending }, "red")
				elseif kind == "abort_started" then
					text(player, { key = "run.leaving" }, "yellow")
				elseif kind == "abort_cancelled" then
					local reason = if type(data) == "table" then data.reason else nil
					text(player, {
						key = "run.abort_cancelled",
						args = { reason = { key = ABORT_CANCEL_KEY[reason] or "cancel.retry" } },
					}, "yellow")
				elseif kind == "aborted" then
					text(player, { key = if wornStays() then "run.aborted" else "run.aborted_lost" }, "red")
				elseif kind == "timeout_kill_failed" then
					warn("[Expedition] timeout kill failed for " .. player.Name .. "; retrying")
				end
				publish(player)
				if kind == "extracted" or kind == "dead" or kind == "aborted" then
					local lots = if kind == "extracted" and type(data) == "table" then data.lots else nil
					mission(deps, "onRunEnded", player, kind, lots)
				end
				-- A death stays in the realm: the respawned character gets the next run (RealmEntry).
				local timedOut = kind == "dead" and data.timedOut
				if returns and (kind == "extracted" or kind == "aborted" or timedOut) then
					returns.runEnded(player, if kind == "extracted" then nil else data.runId)
				end
				if kind == "aborted" then
					-- After runEnded: the worn gear is packed, and a failure here cannot stop the return.
					deps.discardCarried(player)
				end
			end,
		},
	})

	local function refuse(player: any, result: any)
		if result.ok then
			publish(player)
			return
		end
		local code = result.code or "illegal_state"
		tellRefusal(player, code)
		publish(player)
	end

	-- The one request of every extraction prompt, the mission's included.
	local function requestExtract(player: any)
		refuse(player, controller:requestExtract(player))
	end
	mission(deps, "bind", { requestExtract = requestExtract, pointChanged = publish })

	local created: { Instance } = {}

	local function makePrompt(parent: Instance, action: string, object: string, onTrigger: (any) -> ())
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = action
		prompt.ObjectText = object
		prompt.HoldDuration = 0.5
		prompt.RequiresLineOfSight = false
		prompt.MaxActivationDistance = 10
		prompt.Parent = parent
		table.insert(created, prompt)
		table.insert(connections, prompt.Triggered:Connect(onTrigger))
	end

	if anchors.startPart then
		makePrompt(anchors.startPart, "Start run", "Expedition", function(player)
			refuse(player, controller:start(player))
		end)
	end
	for _, parent in ipairs(anchors.promptParents()) do
		makePrompt(parent, "Extract", "Extraction point", requestExtract)
		if parent:IsA("Attachment") then
			table.insert(created, parent) -- made for this prompt, removed with it
		end
	end

	if anchors.zones then
		wireEntry(anchors.zones, function(player: any): any
			return controller:start(player)
		end)
		table.insert(
			connections,
			deps.onInventoryChanged(function(player: any)
				-- Deferred: the change that fired this may still be part of a larger inventory step.
				task.defer(entry.inventoryChanged, player)
			end)
		)
	end

	local handle: Handle = {
		enabled = true,
		isLeaving = function(player: any): boolean
			return returns ~= nil and returns.isReturning(player)
		end,
		captureLeave = function(player: any)
			if leaving then
				leaving.capture(player)
			end
		end,
		markDead = function(player: any)
			controller:markDead(player)
			publish(player)
		end,
		onLeave = function(player: any)
			if returns then
				returns.leave(player)
				ration.leave(player)
				exit.leave(player)
			end
			unwatch(player)
			controller:onLeave(player)
			mission(deps, "onLeave", player)
		end,
		shutdown = function()
			for _, connection in ipairs(connections) do
				connection:Disconnect()
			end
			for _, instance in ipairs(created) do
				instance:Destroy()
			end
			for _, player in ipairs(Players:GetPlayers()) do
				if leaving then
					leaving.capture(player) -- before the controller drops the stash
				end
				unwatch(player)
				controller:onLeave(player)
				mission(deps, "onLeave", player)
				publish(player)
			end
			mission(deps, "shutdown", nil)
		end,
	}
	return handle
end

return ExpeditionWorld
