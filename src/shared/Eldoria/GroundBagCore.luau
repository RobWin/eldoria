--!strict
--[[
	Eldoria-owned ground bags, pure core (L7b-1, ADR 0021). No Roblox types or services: nothing is
	spawned here. A basket is a map itemId -> positive integer count. Rules: a full bag REFUSES (the
	remainder stays in the bag), there is no hidden overflow, nothing is created or lost by these
	functions, and every function iterates in sorted item-id order so results are deterministic.
	Callers inject the effects (grantFn / removeFn); this module never touches an inventory.
]]

local GroundBagCore = {}

GroundBagCore.MAX_BAGS = 40
GroundBagCore.MAX_ENTRIES = 64
GroundBagCore.TTL_DEATH = 600 -- assumption of the orchestrator (2026-12-25), not an owner decision
GroundBagCore.TTL_DROP = 120
GroundBagCore.TTL_SPILL = 120
GroundBagCore.TTL_THROWN = 300 -- a thrown spear (owner decision: it must not be lost)
-- Owner-only window of a DEATH bag (owner decision 2026-12-23, "Erst nur ich"; 120 s -> 300 s by owner decision 2026-12-25): from creation only
-- the fallen player may loot it, then anyone. Must stay shorter than TTL_DEATH.
GroundBagCore.OWNER_ONLY_SECONDS = 300

type Basket = { [string]: number }

local function finite(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function sortedIds(basket: { [any]: any }): { string }
	local ids: { string } = {}
	for id in basket do
		if type(id) == "string" then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	return ids
end

-- Keeps the first MAX_ENTRIES ids (sorted order); returns (kept, rest).
local function cap(basket: Basket): (Basket, Basket)
	local kept: Basket = {}
	local rest: Basket = {}
	local n = 0
	for _, id in sortedIds(basket) do
		if n < GroundBagCore.MAX_ENTRIES then
			kept[id] = basket[id]
			n += 1
		else
			rest[id] = basket[id]
		end
	end
	return kept, rest
end

local function clean(basket: any, isKnown: ((string) -> boolean)?): Basket
	local out: Basket = {}
	if type(basket) ~= "table" then
		return out
	end
	for id, raw in basket do
		if type(id) == "string" and id ~= "" and finite(raw) then
			local n = math.floor(raw)
			if n >= 1 then
				local known = true
				if isKnown ~= nil then
					local ok, result = pcall(isKnown, id)
					known = ok and result == true
				end
				if known then
					out[id] = n
				end
			end
		end
	end
	return out
end

-- Drops zero/negative/non-finite/non-integer-floored/unknown entries, floors counts and caps the
-- entries at MAX_ENTRIES (smallest ids kept). The second result holds entries cut by the cap.
function GroundBagCore.normalize(basket: any, isKnown: ((string) -> boolean)?): (Basket, Basket)
	return cap(clean(basket, isKnown))
end

-- Sum of two baskets, capped at MAX_ENTRIES. The second result holds entries cut by the cap, so a
-- caller can keep them elsewhere (nothing is silently lost).
function GroundBagCore.merge(a: any, b: any): (Basket, Basket)
	local sum = clean(a, nil)
	for id, n in clean(b, nil) do
		sum[id] = (sum[id] or 0) + n
	end
	return cap(sum)
end

-- grantFn(itemId, n) returns how many were actually granted (clamped to 0..n; errors and invalid
-- results count as 0). Returns { taken, remainder, emptied }; taken + remainder == basket.
function GroundBagCore.applyPickup(
	basket: any,
	grantFn: (string, number) -> number
): { taken: Basket, remainder: Basket, emptied: boolean }
	local source = clean(basket, nil)
	local taken: Basket = {}
	local remainder: Basket = {}
	for _, id in sortedIds(source) do
		local n = source[id]
		local ok, result = pcall(grantFn, id, n)
		local granted = 0
		if ok and finite(result) then
			granted = math.clamp(math.floor(result), 0, n)
		end
		if granted > 0 then
			taken[id] = granted
		end
		if n - granted > 0 then
			remainder[id] = n - granted
		end
	end
	return { taken = taken, remainder = remainder, emptied = next(remainder) == nil }
end

function GroundBagCore.ttlFor(kind: any): number
	if kind == "death" then
		return GroundBagCore.TTL_DEATH
	elseif kind == "spill" then
		return GroundBagCore.TTL_SPILL
	elseif kind == "thrown" then
		return GroundBagCore.TTL_THROWN
	end
	return GroundBagCore.TTL_DROP
end

-- Seconds (> 0) the bag is still owner-only at `now`; 0 once the window is over (at exactly
-- OWNER_ONLY_SECONDS it is over). Invalid input fails open to 0 (no lock) so a bad clock cannot
-- strand loot; createdAt in the future counts as a full window.
-- `window` (optional, seconds) is the window stored on the bag at creation; absent or invalid = the default.
function GroundBagCore.ownerOnlyRemaining(createdAt: any, now: any, window: any?): number
	if not finite(createdAt) or not finite(now) then
		return 0
	end
	local seconds = if finite(window) and (window :: number) >= 0
		then window :: number
		else GroundBagCore.OWNER_ONLY_SECONDS
	local elapsed = math.max(0, (now :: number) - (createdAt :: number))
	local left = seconds - elapsed
	if left > 0 then
		return left
	end
	return 0
end

-- bag = { kind, createdAt }. An invalid bag is expired (safe to clean up); an invalid `now` is not.
function GroundBagCore.isExpired(bag: any, now: any): boolean
	if type(bag) ~= "table" or not finite(bag.createdAt) then
		return true
	end
	if not finite(now) then
		return false
	end
	return (now :: number) - (bag.createdAt :: number) >= GroundBagCore.ttlFor(bag.kind)
end

local function idBefore(a: any, b: any): boolean
	local ta, tb = type(a), type(b)
	if ta ~= tb then
		return ta < tb
	end
	if ta == "number" or ta == "string" then
		return a < b
	end
	return tostring(a) < tostring(b)
end

-- Eviction rank per kind (G2b-2b-3a): spill bags go first, then drop bags, then thrown spears, then death bodies, so a
-- burst of spill bags cannot evict another player's death body. Since G2b-2b-3b a spill or drop bag
-- never evicts a death body at all (mayEvict below). A missing or unknown kind ranks like "drop"
-- (ttlFor treats it the same way).
local EVICT_RANK = { spill = 1, drop = 2, thrown = 3, death = 4 }

local function evictRank(kind: any): number
	return EVICT_RANK[kind] or 2
end

-- Which kinds a new bag may evict (G2b-2b-3b): a non-death bag NEVER evicts a death body. A new
-- spill bag evicts only spill bags; a new drop bag (or a missing/unknown kind) evicts spill, then
-- drop bags; a thrown spear also older thrown ones; a new death body may evict every kind, death bodies last.
local function mayEvict(newKind: any, victimKind: any): boolean
	local newRank = evictRank(newKind)
	return evictRank(victimKind) <= newRank
end

-- bags = list of { id, createdAt, kind? }. Returns the ids to evict so that adding newBag keeps the
-- count at or below MAX_BAGS: by kind (spill, drop, thrown, death), within a kind oldest first
-- (createdAt, then id as a deterministic tie-break). A bag with the same id as newBag is not counted
-- (it is replaced, not added). The new bag itself is never evicted.
-- Refusal (G2b-2b-3b): when the bags the new kind may evict (see mayEvict) are too few to make room,
-- nothing is evicted and the result is (nil, "refused"); the caller must not spawn the new bag and
-- keeps its basket (a spill re-queues it, a drop rolls back). On success the second result is nil.
function GroundBagCore.planEviction(bags: any, newBag: any): ({ any }?, string?)
	local live: { any } = {}
	local newId = if type(newBag) == "table" then newBag.id else nil
	if type(bags) == "table" then
		for _, bag in bags do
			if type(bag) == "table" and bag.id ~= nil and (newId == nil or bag.id ~= newId) then
				table.insert(live, bag)
			end
		end
	end
	table.sort(live, function(a, b)
		local ra, rb = evictRank(a.kind), evictRank(b.kind)
		if ra ~= rb then
			return ra < rb
		end
		local ca = if finite(a.createdAt) then a.createdAt else -math.huge
		local cb = if finite(b.createdAt) then b.createdAt else -math.huge
		if ca ~= cb then
			return ca < cb
		end
		return idBefore(a.id, b.id)
	end)
	local evict: { any } = {}
	local excess = #live + 1 - GroundBagCore.MAX_BAGS
	if excess <= 0 then
		return evict, nil
	end
	local newKind = if type(newBag) == "table" then newBag.kind else nil
	-- live is sorted by rank, so the evictable bags form a prefix of it.
	for i = 1, excess do
		local victim = live[i]
		if victim == nil or not mayEvict(newKind, victim.kind) then
			return nil, "refused"
		end
		table.insert(evict, victim.id)
	end
	return evict, nil
end

-- The basket of what was really removed: only positive integer counts, capped at MAX_ENTRIES. The
-- second result holds entries cut by the cap, so the caller keeps them (nothing is silently lost).
function GroundBagCore.buildDeathBasket(removed: any): (Basket, Basket)
	return cap(clean(removed, nil))
end

-- removeFn(itemId, n) is all-or-nothing and returns a boolean. Only successful removals enter the
-- returned basket; failures and errors are skipped. Never throws.
function GroundBagCore.drainWithRemove(entries: any, removeFn: (string, number) -> boolean): Basket
	-- Only the first MAX_ENTRIES ids are drained; the rest stays in the inventory (nothing is lost).
	local source = cap(clean(entries, nil))
	local removed: Basket = {}
	for _, id in sortedIds(source) do
		local ok, result = pcall(removeFn, id, source[id])
		if ok and result == true then
			removed[id] = source[id]
		end
	end
	return removed
end

return GroundBagCore
