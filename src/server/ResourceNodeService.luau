--!nonstrict
--[[
	ResourceNode prompts, server service (Layer 3b, BB-011; issues #156 and #157). Owns the prompt
	handler, the refusal notices and the deplete/respawn visuals of Eldoria's Studio-authored
	ResourceNode models. The harvest itself (yield, grant, _HP) stays with SurvivorCore Harvesting
	behind the Port.

	No top-level game/service access and no import side effects: every effect is injected through
	`deps`; the production wiring is in EldoriaServer.server.luau.

	deps:
	  adoptNode(node) -> (true) | (false, reason)
	  hasInventory(player) -> boolean     the session inventory exists
	  harvestYield(base, toolBonus, raceBonus) -> integer
	  setYield(node, amount)
	  harvest(node, player) -> hit, granted, code?   code: 'full' | 'invalid' | 'unavailable'
	  resync(player)                      re-project and push the inventory after a measured change
	  harvested(player, itemType, granted) telemetry, after the committed harvest
	  itemName(itemType) -> string
	  notify(player, text, color)
	  notifyFull(player)                  the shared, already throttled "Inventory full" notice
	  allowNotify(readyAt, player, now) -> boolean   WorldGrantRules.allowNotify
	  now() -> seconds
	  delay(seconds, fn)
	  isAlive(player) -> boolean
	  rootPosition(player) -> Vector3 | nil
	  warn(text)
]]

local ResourceNodeService = {}
ResourceNodeService.__index = ResourceNodeService

-- Studs added to the prompt's own MaxActivationDistance, for latency and character movement.
ResourceNodeService.RANGE_SLACK = 4
ResourceNodeService.DEFAULT_RESPAWN_SECONDS = 60

-- Refusal notices, each throttled per player and reason. "full" uses deps.notifyFull instead.
ResourceNodeService.MESSAGES = {
	loading = "Your inventory is not ready yet. Try again in a moment.",
	dead = "You cannot harvest right now.",
	range = "You are too far away.",
	depleted = "This resource is depleted.",
	refused = "This resource is not available right now.",
}

local DEPS = {
	"adoptNode",
	"hasInventory",
	"harvestYield",
	"setYield",
	"harvest",
	"resync",
	"harvested",
	"itemName",
	"notify",
	"notifyFull",
	"allowNotify",
	"now",
	"delay",
	"isAlive",
	"rootPosition",
	"warn",
}

local function finite(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function finitePosition(p: any): boolean
	local kind = type(p)
	return (kind == "table" or kind == "vector") and finite(p.X) and finite(p.Y) and finite(p.Z)
end

-- True when `root` is at most maxDistance + RANGE_SLACK from `target`. Fails closed: a missing or
-- non-finite value is out of range.
function ResourceNodeService.inRange(root: any, target: any, maxDistance: any): boolean
	if not (finitePosition(root) and finitePosition(target) and finite(maxDistance)) then
		return false
	end
	local dx, dy, dz = root.X - target.X, root.Y - target.Y, root.Z - target.Z
	return math.sqrt(dx * dx + dy * dy + dz * dz) <= maxDistance + ResourceNodeService.RANGE_SLACK
end

-- World position the engine shows the prompt at: its parent, read at trigger time. The node's own pivot
-- can be far from it (tall trees). nil when there is no usable parent; inRange then refuses.
local function promptPosition(prompt: any): any
	local parent = prompt.Parent
	if parent == nil then
		return nil
	elseif parent:IsA("Attachment") then
		return parent.WorldPosition -- Attachment.Position is relative to its part
	elseif parent:IsA("BasePart") then
		return parent.Position
	elseif parent:IsA("Model") then
		return parent:GetPivot().Position
	end
	return nil
end

function ResourceNodeService.new(deps: any)
	assert(type(deps) == "table", "deps required")
	for _, name in DEPS do
		assert(deps[name] ~= nil, "ResourceNodeService dependency missing: " .. name)
	end
	local self = setmetatable({}, ResourceNodeService)
	self.deps = deps
	self.nodes = {} -- [node] = true once wired; cleared when the node is destroyed
	self.noticeAt = {} -- [reason] = { [player] = time of the next allowed notice }
	for reason in ResourceNodeService.MESSAGES do
		self.noticeAt[reason] = {}
	end
	return self
end

function ResourceNodeService:_refuse(player: any, reason: string)
	local deps = self.deps
	if deps.allowNotify(self.noticeAt[reason], player, deps.now()) then
		deps.notify(player, ResourceNodeService.MESSAGES[reason], "yellow")
	end
end

-- Hides the node and schedules one respawn. Each part's look and collision are recorded here, just
-- before hiding, so the respawn puts back exactly what was there (issue #157).
function ResourceNodeService:_deplete(node: any, prompt: any)
	prompt.Enabled = false
	local hidden = {}
	for _, part in ipairs(node:GetDescendants()) do
		if part:IsA("BasePart") then
			table.insert(
				hidden,
				{ part = part, transparency = part.Transparency, canCollide = part.CanCollide }
			)
			part.Transparency = 1
			part.CanCollide = false
		end
	end
	self.deps.delay(
		node:GetAttribute("RespawnSeconds") or ResourceNodeService.DEFAULT_RESPAWN_SECONDS,
		function()
			for _, entry in ipairs(hidden) do
				entry.part.Transparency = entry.transparency
				entry.part.CanCollide = entry.canCollide
			end
			-- _HP is the depletion authority (vendor Harvesting refuses hits at _HP <= 0).
			node:SetAttribute("_HP", 1)
			prompt.Enabled = true
		end
	)
end

function ResourceNodeService:_trigger(node: any, prompt: any, player: any)
	local deps = self.deps
	if not deps.hasInventory(player) then
		self:_refuse(player, "loading")
		return
	end
	local root = if deps.isAlive(player) then deps.rootPosition(player) else nil
	if root == nil then
		self:_refuse(player, "dead")
		return
	end
	if not ResourceNodeService.inRange(root, promptPosition(prompt), prompt.MaxActivationDistance) then
		self:_refuse(player, "range")
		return
	end
	-- The Port answers a depleted node without a code, so it is told apart here.
	if (node:GetAttribute("_HP") or 0) <= 0 then
		self:_refuse(player, "depleted")
		return
	end

	local itemType = node:GetAttribute("ItemType")
	-- Harvest bonus from the equipped tool and the player's race
	local char = player.Character
	local equipped = char and char:FindFirstChildOfClass("Tool")
	local amount = deps.harvestYield(
		node:GetAttribute("YieldAmount"),
		equipped and equipped:GetAttribute("HarvestBonus"),
		char and char:GetAttribute("HarvestBonus")
	)
	deps.setYield(node, amount)

	local hit, granted, code = deps.harvest(node, player)
	if granted ~= 0 then
		deps.resync(player)
	end
	if not hit then
		if code == "full" then
			deps.notifyFull(player)
		else
			self:_refuse(player, if code == "unavailable" then "loading" else "refused")
		end
		return
	end
	deps.harvested(player, itemType, granted)
	deps.notify(player, "+" .. granted .. " " .. deps.itemName(itemType), "green")

	if (node:GetAttribute("_HP") or 0) <= 0 then
		self:_deplete(node, prompt)
	end
end

-- Wires one ResourceNode. Returns true when it was wired by this call; a node that is already wired
-- (tag removed and added again) is left alone, so it never gets a second handler or an early _HP reset.
function ResourceNodeService:setupNode(node: any): boolean
	if self.nodes[node] or not node:IsA("Model") then
		return false
	end
	-- Recursive: the authored prompts sit under a part (Trunk, Bush, Vein, ...), not under the Model.
	-- FindFirstChildOfClass has no recursive parameter.
	local prompt = node:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then
		return false
	end
	local adopted, reason = self.deps.adoptNode(node)
	if not adopted then
		self.deps.warn("[Eldoria] ResourceNode " .. node:GetFullName() .. " skipped: " .. tostring(reason))
		return false
	end
	self.nodes[node] = true
	node.Destroying:Connect(function()
		self.nodes[node] = nil
	end)
	prompt.Triggered:Connect(function(player)
		self:_trigger(node, prompt, player)
	end)
	return true
end

function ResourceNodeService:forgetPlayer(player: any)
	for _, readyAt in self.noticeAt do
		readyAt[player] = nil
	end
end

return ResourceNodeService
