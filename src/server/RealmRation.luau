--!strict
-- Starter safety of a realm run: once per run the carried bandages are topped up to HealingUse.RATION_COUNT.
-- The extraction never takes that many out (HealingUse.keepRation), so repeated runs gain nothing. Pure.
--
-- ports: runId(player) -> string?      nil = no active run
--        ready(player) -> boolean      starter kit handed out and inventory loaded
--        held(player) -> number        carried bandages
--        grant(player, count)          as many as fit

local RealmRation = {}

function RealmRation.new(rules: any, ports: any): any
	local self: any = {}
	local served: { [any]: string } = {} -- run that already had its top-up

	-- Call after anything that may make the player ready, and after the carried gear was handed out.
	function self.supply(player: any)
		local runId = ports.runId(player)
		if runId == nil or served[player] == runId or not ports.ready(player) then
			return
		end
		served[player] = runId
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
