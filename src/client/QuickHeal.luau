--!strict
--[[
	Quick heal (client, ModuleScript, one instance per client). The ONE path that uses the best healing item: the G key
	(EldoriaClient) and hotbar slot 4 (EldoriaHotbar) both call use(). It sends an intent through the same remote as a
	click in the inventory (UseItemRequest); the server decides everything and has no rule of its own for this.

	EldoriaClient owns the inventory state and calls install and setInventory; the hotbar only reads count() and calls
	use(). Without install, count is 0 and use does nothing.

	deps: healing (HealingUse), items (ItemData.Items), humanoid() -> the living-or-dead local Humanoid or nil,
	fire(itemId), notify(message, colorName).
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
