--!strict
-- Starter safety of a realm visit: the carried bandages are topped up to HealingUse.RATION_COUNT once, in the
-- first run. A death does not end the visit: the bandages lie in the bag, and a second top-up would double them.
-- The extraction never takes that many out (HealingUse.keepRation), so repeated runs gain nothing. Pure.
--
-- ports: runId(player) -> string?      nil = no active run
--        ready(player) -> boolean      starter kit handed out and inventory loaded
--        held(player) -> number        carried bandages
--        grant(player, count)          as many as fit

local RealmRation = {}

function RealmRation.new(rules: any, ports: any): any
	local self: any = {}
	local served: { [any]: boolean } = {} -- players of this visit that had their top-up

	-- Call after anything that may make the player ready, and after the carried gear was handed out.
	function self.supply(player: any)
		if served[player] or ports.runId(player) == nil or not ports.ready(player) then
			return
		end
		served[player] = true
		local missing = rules.rationMissing(ports.held(player))
		if missing > 0 then
			ports.grant(player, missing)
		end
	end

	function self.leave(player: any)
		served[player] = nil
	end

	return self
end

return RealmRation
