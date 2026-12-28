--!strict
--[[
	The one server authority over loot containers: treasure chests (EldoriaLootChests) and the containers in houses
	(HouseContainers) and placed by hand (PlacedContainers). ContainerAccess decides from where a player may take something. Per container it owns the state (WorldGrantRules), asks the guards of the site (CampGuards),
	grants through the EldoriaGrantItem bridge and refills after REFILL_SECONDS. Clients only trigger a prompt.
	Fail closed: without the bridge, with living guards or after a refused grant the loot stays in the container.
	The state is local to the closure and never an attribute: attributes replicate.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local ItemData = require(ReplicatedStorage.Eldoria.ItemData)
local WorldGrantRules = require(ReplicatedStorage.Eldoria.WorldGrantRules)
local CampGuards = require(script.Parent.CampGuards)
local ContainerAccess = require(script.Parent.ContainerAccess)
local Remotes = ReplicatedStorage.Eldoria.Remotes

export type Spec = {
	prompt: any, -- ProximityPrompt inside a BasePart
	container: Instance, -- the whole model, registered in ContainerAccess
	guard: string?, -- id of the guarded site the container belongs to
	roll: () -> { WorldGrantRules.Roll }, -- what one fill holds; {} = empty
	label: string, -- "chest": used in the messages
	isOpen: (() -> boolean)?, -- a lid the player has to open first
	onEmptied: (() -> ())?,
	onRefilled: (() -> ())?,
	-- Only this player may use the container (a one-time chest of one player). Asked before anything is said about
	-- the content and again before every grant; nil = everybody.
	allowed: ((player: any) -> boolean)?,
	noRefill: boolean?, -- a one-time container: once emptied it is never refilled
}

local LootContainerService = {}

LootContainerService.REFILL_SECONDS = 180
local REACH_SLACK = 4 -- studs added to the prompt distance for latency

-- The world grant bridge (BindableFunction created by EldoriaServer). Until it is found nothing can be searched.
local grantBridge: any = nil
local started = false

function LootContainerService.start()
	if started then
		return
	end
	started = true
	task.spawn(function()
		grantBridge = ServerStorage:WaitForChild("EldoriaGrantItem", 30)
		if not grantBridge then
			warn("[Eldoria] EldoriaGrantItem missing: loot containers stay closed")
		end
	end)
end

local function inReach(player: any, prompt: any): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local host = prompt.Parent
	if not (humanoid and humanoid.Health > 0 and root and host) then
		return false
	end
	return (root.Position - host.Position).Magnitude <= prompt.MaxActivationDistance + REACH_SLACK
end

-- Returns the detach: afterwards the container answers nobody any more.
function LootContainerService.attach(spec: Spec): () -> ()
	local prompt = spec.prompt
	local state = WorldGrantRules.newContainer()
	local function notify(player: any, message: any, color: string) -- a string or { key, args } of the Loc catalog
		Remotes.Notify:FireClient(player, message, color)
	end
	local function usable(player: any): boolean
		return inReach(player, prompt)
			and (spec.isOpen == nil or spec.isOpen())
			and (spec.allowed == nil or spec.allowed(player) == true)
	end
	local triggered = prompt.Triggered:Connect(function(player: any)
		if not usable(player) then
			return
		end
		-- Before anything is said about the content: nobody learns through a wall that a container is empty.
		local refusal = ContainerAccess.refusal(player, spec.container)
		if refusal then
			notify(player, refusal, "red")
			return
		end
		if not state.open then
			notify(player, "The " .. spec.label .. " is empty. It may refill later...", "yellow")
			return
		end
		if CampGuards.locked(spec.guard) then
			notify(player, "Die Wachen leben noch. Besiege sie zuerst!", "red")
			return
		end
		if not grantBridge then
			return
		end
		local result = WorldGrantRules.search(state, spec.roll, function(roll)
			-- The bridge may yield, so the player is checked again for every item. What is refused stays inside.
			if refusal or not usable(player) then
				return false, "unavailable"
			end
			refusal = ContainerAccess.refusal(player, spec.container)
			if refusal then
				return false, "unavailable"
			end
			local id, count = roll.itemId, roll.count
			return WorldGrantRules.normalize(pcall(grantBridge.Invoke, grantBridge, player, id, count))
		end)
		for _, roll in ipairs(result.dropped) do
			warn("[Eldoria] loot roll dropped: " .. tostring(roll.itemId) .. " x" .. tostring(roll.count))
		end
		if #result.granted > 0 then
			local names = {}
			for _, roll in ipairs(result.granted) do
				table.insert(names, roll.count .. "x " .. ItemData.Get(roll.itemId).Name)
			end
			notify(player, { key = "loot.found", args = { items = table.concat(names, ", ") } }, "green")
			if refusal then
				notify(player, refusal, "red")
			end
		elseif refusal then
			notify(player, refusal, "red")
		elseif result.outcome == "empty" then
			notify(player, "The " .. spec.label .. " is empty. It may refill later...", "yellow")
		end
		-- Still open: "full" (the bridge sent the notice) or "unavailable"; what is left stays in the container.
		if state.open then
			return
		end
		if spec.onEmptied then
			spec.onEmptied()
		end
		if spec.noRefill == true then
			return
		end
		task.delay(LootContainerService.REFILL_SECONDS, function()
			if prompt.Parent then
				WorldGrantRules.refill(state)
				if spec.onRefilled then
					spec.onRefilled()
				end
			end
		end)
	end)
	return function()
		triggered:Disconnect()
	end
end

return LootContainerService
