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

-- ===== loot chest state machine =====
-- A chest keeps its rolled loot (pendingRoll) until a player can take it: a full inventory keeps
-- the chest open and the roll; an invalid roll is dropped; success closes the chest until refill.

export type Roll = { itemId: string, count: number }
export type Chest = { open: boolean, busy: boolean, pendingRoll: Roll? }

function WorldGrantRules.newChest(): Chest
	return { open = true, busy = false, pendingRoll = nil }
end

-- Returns the roll to grant, or nil when the chest is closed or a grant is in flight. Rolls only
-- when no roll is pending.
function WorldGrantRules.chestBegin(chest: Chest, roll: () -> (string, number)): Roll?
	if not chest.open or chest.busy then
		return nil
	end
	if chest.pendingRoll == nil then
		local itemId, count = roll()
		chest.pendingRoll = { itemId = itemId, count = count }
	end
	chest.busy = true
	return chest.pendingRoll
end

-- Applies the grant result. Returns "granted" | "kept" | "dropped".
function WorldGrantRules.chestFinish(chest: Chest, ok: boolean, code: string?): string
	chest.busy = false
	if ok then
		chest.open = false
		chest.pendingRoll = nil
		return "granted"
	end
	if code == "invalid" then
		chest.pendingRoll = nil
		return "dropped"
	end
	return "kept"
end

function WorldGrantRules.chestRefill(chest: Chest)
	chest.open = true
end

-- ===== personal loot chest (owner decision: containers give personal loot per player) =====
-- One Chest state per UserId plus its refill time, so every player opens a chest once per cooldown. The
-- caller injects `now` (fake clock in tests). A closed entry is kept until its refill time, also across
-- leave and rejoin, and pruned after; an open entry (possibly with a pending roll) is pruned on leave.

export type PersonalEntry = { chest: Chest, refillAt: number?, left: boolean }
export type PersonalChest = { entries: { [number]: PersonalEntry } }

function WorldGrantRules.newPersonalChest(): PersonalChest
	return { entries = {} }
end

-- Removes closed entries whose refill time has passed (they equal an absent entry).
function WorldGrantRules.personalPrune(personal: PersonalChest, now: number)
	for userId, entry in pairs(personal.entries) do
		if
			not entry.chest.open
			and entry.refillAt ~= nil
			and now >= entry.refillAt
			and not entry.chest.busy
		then
			personal.entries[userId] = nil
		end
	end
end

-- True when the user may open the chest now (never opened, refilled, or an open entry).
function WorldGrantRules.personalIsOpen(personal: PersonalChest, userId: number, now: number): boolean
	local entry = personal.entries[userId]
	if entry == nil then
		return true
	end
	if entry.chest.open then
		return true
	end
	return entry.refillAt ~= nil and now >= entry.refillAt
end

-- Like chestBegin for one user. Returns the roll to grant, or nil (closed, cooling down or busy).
function WorldGrantRules.personalBegin(
	personal: PersonalChest,
	userId: number,
	now: number,
	roll: () -> (string, number)
): Roll?
	WorldGrantRules.personalPrune(personal, now)
	local entry = personal.entries[userId]
	if entry == nil then
		entry = { chest = WorldGrantRules.newChest(), refillAt = nil, left = false }
		personal.entries[userId] = entry
	end
	local current = entry :: PersonalEntry
	if not current.chest.open and current.refillAt ~= nil and now >= current.refillAt then
		WorldGrantRules.chestRefill(current.chest)
		current.refillAt = nil
	end
	current.left = false
	return WorldGrantRules.chestBegin(current.chest, roll)
end

-- Applies the grant result for one user (see chestFinish). A success starts the cooldown.
function WorldGrantRules.personalFinish(
	personal: PersonalChest,
	userId: number,
	now: number,
	ok: boolean,
	code: string?,
	cooldown: number
): string
	local entry = personal.entries[userId]
	if entry == nil then
		return "dropped"
	end
	local outcome = WorldGrantRules.chestFinish(entry.chest, ok, code)
	if outcome == "granted" then
		entry.refillAt = now + cooldown
	elseif entry.left and entry.chest.open then
		personal.entries[userId] = nil -- the player left while the grant was in flight
	end
	return outcome
end

-- PlayerRemoving: an open entry (and its pending roll) goes; a closed one stays until its refill.
function WorldGrantRules.personalLeave(personal: PersonalChest, userId: number)
	local entry = personal.entries[userId]
	if entry == nil then
		return
	end
	if entry.chest.busy then
		entry.left = true
	elseif entry.chest.open then
		personal.entries[userId] = nil
	end
end

return WorldGrantRules
