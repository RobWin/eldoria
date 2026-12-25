--!strict
--[[
	Quick heal (client, ModuleScript, one instance per client). The ONE path that uses the best healing item: the G key
	(EldoriaClient) and hotbar slot 4 (EldoriaHotbar) both call use(). It sends an intent through the same remote as a
	click in the inventory (UseItemRequest); the server decides everything and has no rule of its own for this.

	EldoriaClient owns the inventory state and calls install and setInventory; the hotbar only reads count() and calls
	use(). Without install, count is 0 and use does nothing.

	deps: healing (HealingUse), items (ItemData.Items), humanoid() -> the living-or-dead local Humanoid or nil,
	fire(itemId), notify(message, colorName). Optional, for the cooldown display: readyAt() -> the end of the shared
	cooldown in server time (the player attribute HealingUse.READY_ATTRIBUTE) or nil, now() -> server time.
	EldoriaClient calls refreshCooldown() when that attribute changes. The display never decides anything: the server
	refuses a use during the cooldown.
]]

local QuickHeal = {}

local deps: any = nil
local inventory: { [string]: number } = {}
local listeners: { () -> () } = {}

local function changed()
	for _, listener in table.clone(listeners) do
		local ok, err = pcall(listener)
		if not ok then
			warn("[QuickHeal] listener failed: " .. tostring(err))
		end
	end
end

function QuickHeal.install(d: any)
	deps = d
	changed()
end

-- The local mirror of the server inventory (item id -> count).
function QuickHeal.setInventory(inv: any)
	inventory = if type(inv) == "table" then inv else {}
	changed()
end

-- The listeners are told that the cooldown end changed (the attribute is read from the world, not stored here).
function QuickHeal.refreshCooldown()
	changed()
end

-- Fraction of the shared healing cooldown still running: 0 = ready (also without a source or for an unusable value),
-- 1 = just started.
function QuickHeal.cooldownFraction(): number
	if deps == nil or deps.readyAt == nil or deps.now == nil then
		return 0
	end
	local seconds = deps.healing.COOLDOWN_SECONDS
	local readyAt = deps.readyAt()
	local now = deps.now()
	if
		type(seconds) ~= "number"
		or seconds ~= seconds
		or seconds <= 0
		or type(readyAt) ~= "number"
		or type(now) ~= "number"
		or readyAt ~= readyAt
		or now ~= now
	then
		return 0
	end
	local fraction = (readyAt - now) / seconds
	if fraction ~= fraction then
		return 0
	end
	return math.clamp(fraction, 0, 1)
end

-- Total number of healing items held.
function QuickHeal.count(): number
	if deps == nil then
		return 0
	end
	local total = 0
	for itemId, count in inventory do
		if type(count) == "number" and count >= 1 and deps.healing.isHealing(deps.items[itemId]) then
			total += math.floor(count)
		end
	end
	return total
end

-- Uses the best healing item for the current health. Returns "used" (an intent was sent), "none" (nothing held, the
-- player is told), "dead" (no living character) or "off" (not installed).
function QuickHeal.use(): string
	if deps == nil then
		return "off"
	end
	local humanoid = deps.humanoid()
	if not humanoid or humanoid.Health <= 0 then
		return "dead"
	end
	local itemId = deps.healing.pick(inventory, deps.items, humanoid.Health, humanoid.MaxHealth)
	if itemId then
		deps.fire(itemId)
		return "used"
	end
	deps.notify("You carry no healing item.", "yellow")
	return "none"
end

-- Returns the function that removes the listener again.
function QuickHeal.onChanged(listener: () -> ()): () -> ()
	table.insert(listeners, listener)
	return function()
		local at = table.find(listeners, listener)
		if at then
			table.remove(listeners, at)
		end
	end
end

return QuickHeal
