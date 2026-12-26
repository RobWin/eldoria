--!strict
--[[
	WorldGrantRules (G2b-2b-2): pure rules for world grants (pickups, loot chests, the
	EldoriaGrantItem bridge). No Roblox Instances, no clock of its own: callers pass `now` and the
	tables they own, so every rule runs in Lune with a fake clock.

	The Port contract is all or nothing: `true` or `false, "full" | "invalid" | "unavailable"`.
	A refused grant leaves the item in the world (no hidden overflow).
]]

local WorldGrantRules = {}

WorldGrantRules.MAX_COUNT = 99
WorldGrantRules.RETRY_SECONDS = 1.5
WorldGrantRules.FULL_NOTIFY_SECONDS = 2

local KNOWN_CODES = { full = true, invalid = true, unavailable = true }

-- Count accepted by the grant bridge: an integer 1..MAX_COUNT (NaN and infinity fail).
function WorldGrantRules.validCount(count: any): boolean
	return type(count) == "number"
		and count == count
		and count >= 1
		and count <= WorldGrantRules.MAX_COUNT
		and math.floor(count) == count
end

-- Normalises `pcall(bridge.Invoke, bridge, ...)` into (ok, code). Fails closed: only a successful
-- call whose first result is exactly `true` is a grant; an error, nil or a non-boolean is a refusal
-- with code "unavailable"; an unknown code becomes "unavailable".
function WorldGrantRules.normalize(callOk: any, result: any, code: any): (boolean, string?)
	if callOk ~= true then
		return false, "unavailable"
	end
	if result == true then
		return true, nil
	end
	if type(code) == "string" and KNOWN_CODES[code] then
		return false, code
	end
	return false, "unavailable"
end

-- ===== per-(player, key) retry window (pickups) =====
-- readyAt: { [player]: { [key]: number } }, owned by the caller.

function WorldGrantRules.canTry(
	readyAt: { [any]: { [any]: number } },
	player: any,
	key: any,
	now: number
): boolean
	local perPlayer = readyAt[player]
	local ready = perPlayer and perPlayer[key]
	return ready == nil or now >= ready
end

function WorldGrantRules.markRefused(
	readyAt: { [any]: { [any]: number } },
	player: any,
	key: any,
	now: number,
	window: number?
)
	local perPlayer = readyAt[player]
	if perPlayer == nil then
		perPlayer = {}
		readyAt[player] = perPlayer
	end
	perPlayer[key] = now + (window or WorldGrantRules.RETRY_SECONDS)
end

function WorldGrantRules.clearRetry(readyAt: { [any]: { [any]: number } }, player: any, key: any)
	local perPlayer = readyAt[player]
	if perPlayer ~= nil then
		perPlayer[key] = nil
		if next(perPlayer) == nil then
			readyAt[player] = nil
		end
	end
end

-- ===== notify throttle ("Inventory full" at most once per interval per player) =====
-- readyAt: { [player]: number }, owned by the caller and cleared on PlayerRemoving.

function WorldGrantRules.allowNotify(
	readyAt: { [any]: number },
	player: any,
	now: number,
	interval: number?
): boolean
	local ready = readyAt[player]
	if ready ~= nil and now < ready then
		return false
	end
	readyAt[player] = now + (interval or WorldGrantRules.FULL_NOTIFY_SECONDS)
	return true
end

-- ===== loot container state machine (treasure chests and house containers) =====
-- A container keeps what it rolled (pending, one entry per roll) until a player can take it: a full inventory keeps
-- the container open and the roll; an invalid roll is dropped; the last granted roll closes it until the refill. A
-- roll without items (empty container) closes it at once and asks nobody for a grant. paid = something of this fill was
-- granted already, so a rest that is dropped later closes the container instead of rolling again.

export type Roll = { itemId: string, count: number }
export type Container = { open: boolean, busy: boolean, pending: { Roll }?, paid: boolean }
export type Search = {
	outcome: string, -- "closed" | "busy" | "empty" | "granted" (at least one) | "kept" | "dropped"
	granted: { Roll },
	dropped: { Roll },
}

function WorldGrantRules.newContainer(): Container
	return { open = true, busy = false, pending = nil, paid = false }
end

-- One search. `roll` is asked only when nothing is pending; `grant` once per pending roll and returns (ok, code) like
-- normalize; it must not throw. A granted or dropped roll leaves `pending` before the next one is tried, so no roll is granted twice.
function WorldGrantRules.search(
	container: Container,
	roll: () -> { Roll },
	grant: (Roll) -> (boolean, string?)
): Search
	local result: Search = { outcome = "closed", granted = {}, dropped = {} }
	if not container.open then
		return result
	elseif container.busy then
		result.outcome = "busy"
		return result
	end
	local pending = container.pending or table.clone(roll())
	container.pending = pending
	if #pending == 0 then
		container.open = false
		container.pending = nil
		result.outcome = "empty"
		return result
	end
	container.busy = true
	local index = 1
	while index <= #pending do
		local ok, code = grant(pending[index])
		if ok == true then
			container.paid = true
			table.insert(result.granted, table.remove(pending, index) :: Roll)
		elseif code == "invalid" then
			table.insert(result.dropped, table.remove(pending, index) :: Roll)
		else
			index += 1
		end
	end
	container.busy = false
	if #pending == 0 then
		container.pending = nil
		-- Only dropped rolls: the container stays open and the next search rolls again.
		container.open = not container.paid
	end
	result.outcome = if #result.granted > 0
		then "granted"
		elseif #result.dropped > 0 then "dropped"
		else "kept"
	return result
end

function WorldGrantRules.refill(container: Container)
	container.open = true
	container.paid = false
end

return WorldGrantRules
