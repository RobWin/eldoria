--!strict
-- Roblox wiring of the gated extraction-run TEST slice (EXPEDITION-DESIGN section 5a, owner
-- 2026-12-22; INTERIM, non-durable, test place only). The pure rules live in RunController and
-- ExpeditionStash; this module only connects them to the world: two prompts on parts that already
-- exist in Studio, the live inventory ports and the player attributes the HUD reads.
--
-- Two modes, chosen by PlaceConfig.runSliceEnabled(deps.role, ExpeditionConfig.ENABLED):
--   * sandbox: only with ENABLED (false as shipped). Start and extraction prompts sit on the Studio
--     parts START_PART_NAME / EXTRACT_PART_NAME.
--   * realm: always on. Every new character is placed at a SpawnZone and its run starts without a
--     prompt (RealmEntry); extraction prompts sit at every ExtractionPoint with Kind "Free" and the
--     range is horizontal (RealmWorld).
-- Otherwise start() creates NOTHING: no prompt, no attribute, no connection, no timer. It also stays
-- inert (with one warning) when the markers do not exist; this module never edits the world.
--
-- Nothing is saved: the stash is server memory and is lost when the player leaves. In a realm it goes
-- back to the hub with the player once the run has ended (RealmReturn, Transit, ADR 0024). The death path
-- is unchanged: the existing death hook drains the inventory into a ground bag and only then calls
-- handle.markDead. The 60-minute timeout kills the character so that the same path runs.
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
--   destroyTools(player, itemId) -> ()             materialized Tools of an item
--   resync(player) -> ()                           push the changed inventory to the client
--   notify(player, text, color?) -> ()
--   transit -> Transit instance, realm only

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))
local Config = require(Eldoria:WaitForChild("ExpeditionConfig"))
local PlaceConfig = require(Eldoria:WaitForChild("PlaceConfig"))
local ExpeditionRun = require(script.Parent.ExpeditionRun)
local ExpeditionStash = require(script.Parent.ExpeditionStash)
local RealmEntry = require(script.Parent.RealmEntry)
local RealmReturn = require(script.Parent.RealmReturn)
local RealmRules = require(script.Parent.RealmRules)
local RealmWorld = require(script.Parent.RealmWorld)
local RunController = require(script.Parent.RunController)

local START_PART_NAME = "ExpeditionStart"
local EXTRACT_PART_NAME = "ExpeditionExtract"

local ExpeditionWorld = {}

export type Handle = {
	markDead: (player: any) -> (),
	onLeave: (player: any) -> (),
	shutdown: () -> (),
	enabled: boolean,
}

local function inertHandle(): Handle
	return {
		markDead = function(_player: any) end,
		onLeave = function(_player: any) end,
		shutdown = function() end,
		enabled = false,
	}
end

local REFUSAL_TEXT: { [string]: string } = {
	cooldown = "Please wait a moment",
	already_running = "A run is already active",
	not_loaded = "Your inventory is still loading",
	dead = "You cannot do that right now",
	worn_equipment = "Take off your equipment before starting a run",
	not_empty = "Drop everything except your starter kit before starting a run",
	no_run = "Start a run first",
	channelling = "Already extracting",
	out_of_range = "Move into the extraction zone",
	expired = "The run time is over",
	nothing_to_extract = "Nothing to extract yet",
	illegal_state = "Not possible right now",
	returning = "You are on your way back to the hub",
}

local CANCEL_TEXT: { [string]: string } = {
	out_of_range = "you left the zone",
	nothing_to_extract = "you have nothing to extract yet",
	error = "something went wrong",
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
	local zones = RealmWorld.spawnZones()
	local extraction = RealmWorld.freeExtractionPoints()
	if #zones == 0 or #extraction == 0 then
		warn(
			string.format(
				"[Expedition] realm has %d SpawnZone and %d free ExtractionPoint markers; staying off",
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
	if realm and deps.transit then
		returns = RealmReturn.new({
			extracted = function(player: any): { [string]: number }
				return if stash then stash:totals(player) else {}
			end,
			dropExtracted = function(player: any)
				if stash then
					stash:dropOwner(player)
				end
			end,
			canTravel = function(): boolean
				return not RunService:IsStudio()
			end,
			depart = function(player: any): (boolean, string)
				return deps.transit.depart(player, PlaceConfig.HUB_PLACE_ID, { persistent = true })
			end,
			delay = cancellableDelay,
			tell = deps.notify,
		})
	end
	local found = if realm then realmAnchors() else studioAnchors()
	if returns then
		deps.transit.setHolder({
			freeze = returns.freeze,
			release = returns.release,
			import = function(player: any, items: any, id: string): boolean
				local ok = returns.import(player, items, id)
				if found == nil then
					returns.runEnded(player) -- no run is possible here: straight back
				end
				return ok
			end,
		})
	end
	if found == nil then
		local inert = inertHandle()
		if returns then
			inert.onLeave = returns.leave
		end
		return inert
	end
	local anchors: Anchors = found
	-- The controller sees the effective switch; the shipped constant stays false.
	local config: any = table.clone(Config)
	config.ENABLED = true
	table.freeze(config)

	local controller: any = nil

	local function rootPosition(player: any): Vector3?
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root.Position else nil
	end

	-- Extraction point shown in the HUD: the one nearest to the player when the state is published.
	local function extractionTarget(player: any): Vector3
		local from = rootPosition(player)
		local index = if from then RealmRules.nearest(anchors.extraction, from.X, from.Z) else nil
		return anchors.extraction[index or 1].position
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
		player:SetAttribute("ExpeditionExtractPos", if info then extractionTarget(player) else nil)
	end

	stash = ExpeditionStash.new({
		held = function(player: any)
			return deps.projection(player)
		end,
		remove = function(player: any, itemId: string, count: number): boolean
			if deps.remove(player, itemId, count) ~= true then
				return false
			end
			-- Destroy materialized Tools only when no unit of the item is left (a starter tool stays).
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
	})

	local function text(player: any, message: string, color: string?)
		deps.notify(player, message, color)
	end

	controller = RunController.new({
		ExpeditionRun = ExpeditionRun,
		stash = stash,
		config = config,
		deathDrop = function(projection: any)
			return Adapter.deathDrop(projection, Adapter.STARTER_TOOLS)
		end,
		now = function(): number
			return workspace:GetServerTimeNow()
		end,
		delay = cancellableDelay,
		newId = function(): string
			return HttpService:GenerateGUID(false)
		end,
		ports = {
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
			inRange = function(player: any): boolean
				local position = rootPosition(player)
				return position ~= nil and anchors.inRange(position)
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
					text(player, "Run started: gather loot, then reach the extraction zone", "green")
				elseif kind == "extract_started" then
					text(player, "Extracting: stay inside the zone", "yellow")
				elseif kind == "extract_cancelled" then
					local reason = if type(data) == "table" then data.reason else nil
					text(player, "Extraction cancelled: " .. (CANCEL_TEXT[reason] or "try again"), "yellow")
				elseif kind == "extracted" then
					text(
						player,
						if returns
							then "Extracted: your loot goes to the settlement chest (not saved)"
							else "Extracted to the TEST stash (not saved, lost when you leave)",
						"green"
					)
					deps.resync(player)
				elseif kind == "extract_rejected" then
					text(player, "Extraction failed: your items stay with you", "red")
					deps.resync(player)
				elseif kind == "dead" then
					text(player, "Your run has ended", "red")
				elseif kind == "timeout_kill_failed" then
					warn("[Expedition] timeout kill failed for " .. player.Name .. "; retrying")
				end
				publish(player)
				if returns and (kind == "extracted" or kind == "dead") then
					returns.runEnded(player)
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
		text(player, REFUSAL_TEXT[code] or "Not possible right now", "yellow")
		publish(player)
	end

	local connections: { RBXScriptConnection } = {}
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
		makePrompt(parent, "Extract", "Extraction point", function(player)
			refuse(player, controller:requestExtract(player))
		end)
		if parent:IsA("Attachment") then
			table.insert(created, parent) -- made for this prompt, removed with it
		end
	end

	local entry: any = nil
	local characterConnections: { [any]: RBXScriptConnection } = {}
	local function unwatch(player: any)
		local connection = characterConnections[player]
		characterConnections[player] = nil
		if connection then
			connection:Disconnect()
		end
		if entry then
			entry.leave(player)
		end
	end
	if anchors.zones then
		local zones = anchors.zones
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
				return controller:start(player)
			end,
			delay = cancellableDelay,
			refused = function(player: any, code: string)
				refuse(player, { ok = false, code = code })
			end,
			warn = function(message: string)
				warn("[Expedition] realm entry: " .. message)
			end,
		})
		local function watch(player: any)
			characterConnections[player] = player.CharacterAdded:Connect(function(character)
				entry.enter(player, character)
			end)
			if player.Character then
				task.spawn(entry.enter, player, player.Character)
			end
		end
		table.insert(connections, Players.PlayerAdded:Connect(watch))
		for _, player in ipairs(Players:GetPlayers()) do
			watch(player)
		end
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
		markDead = function(player: any)
			controller:markDead(player)
			publish(player)
		end,
		onLeave = function(player: any)
			if returns then
				returns.leave(player)
			end
			unwatch(player)
			controller:onLeave(player)
		end,
		shutdown = function()
			for _, connection in ipairs(connections) do
				connection:Disconnect()
			end
			for _, instance in ipairs(created) do
				instance:Destroy()
			end
			for _, player in ipairs(Players:GetPlayers()) do
				unwatch(player)
				controller:onLeave(player)
				publish(player)
			end
		end,
	}
	return handle
end

return ExpeditionWorld
