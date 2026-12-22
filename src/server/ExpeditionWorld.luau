--!strict
-- Roblox wiring of the gated extraction-run TEST slice (EXPEDITION-DESIGN section 5a, owner
-- 2026-12-22; INTERIM, non-durable, test place only). The pure rules live in RunController and
-- ExpeditionStash; this module only connects them to the world: two prompts on parts that already
-- exist in Studio, the live inventory ports and the player attributes the HUD reads.
--
-- With ExpeditionConfig.ENABLED false (the shipped default) start() creates NOTHING: no prompt, no
-- attribute, no connection, no timer. It also stays inert (with one warning) when the Studio parts
-- named START_PART_NAME / EXTRACT_PART_NAME do not exist; this module never edits the world.
--
-- Nothing is saved: the stash is server memory and is lost when the player leaves. The death path
-- is unchanged: the existing death hook drains the inventory into a ground bag and only then calls
-- handle.markDead. The 60-minute timeout kills the character so that the same path runs.
--
-- deps (all supplied by EldoriaServer):
--   projection(player) -> { [itemId] = count }     live inventory
--   isLoaded(player) -> boolean
--   remove(player, itemId, count) -> boolean       removes exactly `count` or false
--   restore(player, itemId, count) -> boolean      add-back, false when it does not fit
--   spill(player, itemId, count) -> ()             last resort, becomes a ground bag
--   wornCount(player) -> number                    worn equipment pieces
--   destroyTools(player, itemId) -> ()             materialized Tools of an item
--   resync(player) -> ()                           push the changed inventory to the client
--   notify(player, text, color?) -> ()

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Eldoria = ReplicatedStorage:WaitForChild("Eldoria")
local Adapter = require(Eldoria:WaitForChild("SurvivorCoreAdapter"))
local Config = require(Eldoria:WaitForChild("ExpeditionConfig"))
local ExpeditionRun = require(script.Parent.ExpeditionRun)
local ExpeditionStash = require(script.Parent.ExpeditionStash)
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
}

local CANCEL_TEXT: { [string]: string } = {
	out_of_range = "you left the zone",
	nothing_to_extract = "you have nothing to extract yet",
	error = "something went wrong",
}

function ExpeditionWorld.start(deps: any): Handle
	if Config.ENABLED ~= true then
		return inertHandle()
	end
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
		return inertHandle()
	end
	local startBase = startPart :: BasePart
	local extractBase = extractPart :: BasePart

	local controller: any = nil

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
	end

	local stash = ExpeditionStash.new({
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
		config = Config,
		deathDrop = function(projection: any)
			return Adapter.deathDrop(projection, Adapter.STARTER_TOOLS)
		end,
		now = function(): number
			return workspace:GetServerTimeNow()
		end,
		delay = function(seconds: number, fn: () -> ()): () -> ()
			local thread = task.delay(seconds, fn)
			return function()
				pcall(task.cancel, thread)
			end
		end,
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
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if not (root and root:IsA("BasePart")) then
					return false
				end
				return ((root :: BasePart).Position - extractBase.Position).Magnitude
					<= Config.EXTRACT_RADIUS_STUDS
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
					text(player, "Extracted to the TEST stash (not saved, lost when you leave)", "green")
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

	local function makePrompt(part: BasePart, action: string, object: string, onTrigger: (any) -> ())
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = action
		prompt.ObjectText = object
		prompt.HoldDuration = 0.5
		prompt.RequiresLineOfSight = false
		prompt.MaxActivationDistance = 10
		prompt.Parent = part
		return prompt, prompt.Triggered:Connect(onTrigger)
	end

	local startPrompt, startConnection = makePrompt(startBase, "Start run", "Expedition", function(player)
		refuse(player, controller:start(player))
	end)
	local extractPrompt, extractConnection = makePrompt(
		extractBase,
		"Extract",
		"Extraction point",
		function(player)
			refuse(player, controller:requestExtract(player))
		end
	)

	local handle: Handle = {
		enabled = true,
		markDead = function(player: any)
			controller:markDead(player)
			publish(player)
		end,
		onLeave = function(player: any)
			controller:onLeave(player)
		end,
		shutdown = function()
			startConnection:Disconnect()
			extractConnection:Disconnect()
			startPrompt:Destroy()
			extractPrompt:Destroy()
			for _, player in ipairs(Players:GetPlayers()) do
				controller:onLeave(player)
				publish(player)
			end
		end,
	}
	return handle
end

return ExpeditionWorld
