--!strict
-- Server owner of a repair kit use: instant, one kit restores one weapon or the worn shield. It checks the player and
-- tells the result; the target, the rule and the order of kit and repair are WeaponInstances.repair. All world access is
-- injected, nothing here yields. docs/WEAPON-ITEMS.md "Repair".
--
-- deps:
--   store                                    the weapon record store, nil when the layer is disabled
--   isAlive(player) -> boolean
--   canAct(player) -> boolean                false while rolling, recovering, blocking or guard broken
--   consume(player, itemId) -> boolean       removes exactly one unit or answers false; no inventory sync in it
--   completed(player, itemId)                counters and inventory sync, after the repair
--   changed(player)                          the shown condition is outdated
--   itemName(itemId) -> string
--   notify(player, text, color)

local RepairService = {}

RepairService.ITEM = "RepairKit"

function RepairService.new(deps: any): any
	local self: any = {}
	-- Leaving a run or travelling. Injected by setAwayCheck once those systems exist; closed until then.
	local isAway: (player: any) -> boolean = function(_player)
		return true
	end

	function self.setAwayCheck(fn: (player: any) -> boolean)
		isAway = fn
	end

	local function refuse(player: any, text: string, code: string): (boolean, string)
		deps.notify(player, text, "yellow")
		return false, code
	end

	-- Uses one kit. Returns true, or false and a code; a refusal keeps the kit.
	function self.use(player: any): (boolean, string?)
		if not deps.isAlive(player) then
			return false, "dead"
		elseif isAway(player) then
			return refuse(player, "You cannot repair while leaving.", "away")
		elseif not deps.canAct(player) then
			return refuse(player, "You cannot repair right now.", "busy")
		elseif deps.store == nil then
			return refuse(player, "Nothing to repair.", "nothing")
		end
		local record, result = deps.store.repair(player, function(): boolean
			return deps.consume(player, RepairService.ITEM) == true
		end)
		if record == nil then
			local text = if result == "nothing" then "Nothing to repair." else "The repair failed."
			return refuse(player, text, result)
		end
		deps.changed(player)
		deps.completed(player, RepairService.ITEM)
		deps.notify(
			player,
			string.format("Repaired %s (+%d durability)", deps.itemName(record.itemId), result),
			"green"
		)
		return true, nil
	end

	return self
end

return RepairService
