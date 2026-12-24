--!strict
--[[
	Studio-only bow test kit (docs/RANGED-ANIMATION.md section 9, slice 3b): kit list and grant rules.
	Pure: every effect is injected, so all rules run in Lune with a fake scheduler. The only wiring is
	src/server/EldoriaBowTestKit.server.luau; clients must not read this module.

	One grant per player and server session, started by the load state (Ready), never by a spawn: a death
	drains the kit into a ground bag, so a per-spawn grant or a ledger count would hand out a second kit.
	Hub and realm: a player who arrived by teleport carries a transit nonce and gets no second kit there.
	REMOVE the kit before issue #12 enables save writes: a saved kit would be granted again every session.
]]

local BowConfig = require(script.Parent.BowConfig)

export type Entry = { itemId: string, count: number }
export type Deps = {
	-- Runs apply at most once when decide allows it; returns cancel() (LoadReadiness.drive).
	drive: (player: any, apply: () -> ()) -> () -> (),
	-- Canonical all-or-nothing grant: true, or false plus a reason code.
	grant: (player: any, itemId: string, count: number) -> (boolean, string?),
	delay: (seconds: number, fn: () -> ()) -> any,
	cancel: (handle: any) -> (),
	warn: (message: string) -> (),
}
type Session = {
	cancelLoad: (() -> ())?,
	retry: any,
	nextEntry: number,
	tries: number,
	warned: boolean,
}

local BowTestKit = {}

BowTestKit.KIT = table.freeze({
	table.freeze({ itemId = "Shortbow", count = 1 }),
	table.freeze({ itemId = "HuntingCrossbow", count = 1 }),
	table.freeze({ itemId = "WoodenShield", count = 1 }),
	table.freeze({ itemId = "SpearHuman", count = 1 }), -- one-handed spear: tests the spear throw (docs/RANGED-ANIMATION.md section 13)
	table.freeze({ itemId = "ElderStaff", count = 1 }), -- spell cast preview (docs/CASTING-ANIMATION.md); two-handed: refused while a shield is worn
	table.freeze({ itemId = "Arrow", count = 40 }),
	table.freeze({ itemId = "WarArrow", count = 40 }),
	table.freeze({ itemId = "FireArrow", count = 40 }),
	table.freeze({ itemId = "CrossbowBolt", count = 40 }),
}) :: { Entry }

BowTestKit.MAX_TRIES = 10 -- "unavailable" answers per player, over the whole kit
BowTestKit.RETRY_SECONDS = 0.5

-- Same switch as the bow remotes: false in every live server.
function BowTestKit.shouldGrant(isStudio: boolean): boolean
	return BowConfig.isEnabled(isStudio)
end

-- role = PlaceConfig.role; joinNonce = TransitWorld.joinNonce(player), nil for a fresh join.
-- Carried gear blocks neither a hub gate nor a realm run (CARRY_GEAR). Only the sandbox run slice (off as
-- shipped) refuses a start with the kit in the inventory ("not_empty").
-- The nonce only avoids a second kit after a teleport; it is no idempotency between places.
function BowTestKit.grantsFor(role: any, joinNonce: any): boolean
	if role == "sandbox" then
		return true
	end
	return (role == "hub" or role == "realm") and joinNonce == nil
end

-- Whether the kit runs in this place at all (a fresh join gets it).
function BowTestKit.grantsInRole(role: any): boolean
	return BowTestKit.grantsFor(role, nil)
end

function BowTestKit.newGranter(deps: Deps)
	-- The session entry IS the "already granted" flag; it lives until release (PlayerRemoving).
	local sessions: { [any]: Session } = {}

	local function warnOnce(session: Session, itemId: string, code: string?)
		if not session.warned then
			session.warned = true
			deps.warn("bow test kit incomplete: " .. itemId .. " (" .. tostring(code) .. ")")
		end
	end

	-- Continues at the first entry not handled yet, so a retry never grants an entry twice.
	local function run(player: any, session: Session)
		session.retry = nil
		while session.nextEntry <= #BowTestKit.KIT do
			local entry = BowTestKit.KIT[session.nextEntry]
			local ok, code = deps.grant(player, entry.itemId, entry.count)
			if not ok and code == "unavailable" then
				session.tries += 1
				if session.tries >= BowTestKit.MAX_TRIES then
					warnOnce(session, entry.itemId, code)
					return
				end
				session.retry = deps.delay(BowTestKit.RETRY_SECONDS, function()
					run(player, session)
				end)
				return
			end
			if not ok then
				warnOnce(session, entry.itemId, code) -- "full" or an error: skip this entry, keep the rest
			end
			session.nextEntry += 1
		end
	end

	local granter = {}

	-- Idempotent per player until release.
	function granter.watch(player: any)
		if sessions[player] then
			return
		end
		local session: Session = { cancelLoad = nil, retry = nil, nextEntry = 1, tries = 0, warned = false }
		sessions[player] = session
		session.cancelLoad = deps.drive(player, function()
			run(player, session)
		end)
	end

	function granter.release(player: any)
		local session = sessions[player]
		sessions[player] = nil
		if not session then
			return
		end
		if session.cancelLoad then
			session.cancelLoad()
		end
		if session.retry ~= nil then
			deps.cancel(session.retry)
			session.retry = nil
		end
	end

	return granter
end

return table.freeze(BowTestKit)
