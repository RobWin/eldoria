--!strict
--[[
	SpillRules (G2b-2b-3a): pure rules for value that did not fit a player's inventory and is turned
	into 'spill' ground bags (enemy loot remainder, quest payout.missing, the load overflow of
	Port.replace). No Roblox objects, no clock, no randomness: callers inject the bag spawn and the
	item check, so every rule runs in Lune.

	Owner rules: a full inventory refuses; there is no hidden overflow ledger; spill bags are lost when
	the server ends; anyone may loot a spill bag (ownerUserId is metadata only). Every unit of input
	ends in exactly one place: placed in the inventory, inside a spawned bag, in the per-player queue
	(waiting for a live character), or reported lost (unknown ids, a dropped queue).

	A basket is a map itemId -> positive integer count.
]]

local SpillRules = {}

SpillRules.MAX_ENTRIES = 64

type Basket = { [string]: number }

local function finite(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function wholeCount(v: any): number
	if not finite(v) then
		return 0
	end
	local n = math.floor(v)
	return if n >= 1 then n else 0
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

local function addTo(basket: Basket, id: any, n: number)
	if type(id) == "string" and id ~= "" and n >= 1 then
		basket[id] = (basket[id] or 0) + n
	end
end

-- Units of `count` that were not placed: count - clamp(floor(placed), 0, count). An invalid count
-- is 0; an invalid placed counts as 0 placed.
function SpillRules.remainder(count: any, placed: any): number
	local n = wholeCount(count)
	local p = if finite(placed) then math.clamp(math.floor(placed), 0, n) else 0
	return n - p
end

-- Basket from a quest payout.missing list ({ item, count } entries). Invalid entries are skipped.
function SpillRules.fromMissing(missing: any): Basket
	local out: Basket = {}
	if type(missing) ~= "table" then
		return out
	end
	for _, entry in ipairs(missing) do
		if type(entry) == "table" then
			addTo(out, entry.item, wholeCount(entry.count))
		end
	end
	return out
end

-- Basket from a Port.takeLoadOverflow list ({ itemId, qty, reason } entries). Invalid entries are
-- skipped.
function SpillRules.fromOverflow(list: any): Basket
	local out: Basket = {}
	if type(list) ~= "table" then
		return out
	end
	for _, entry in ipairs(list) do
		if type(entry) == "table" then
			addTo(out, entry.itemId, wholeCount(entry.qty))
		end
	end
	return out
end

-- Sum of two baskets (no cap; invalid entries skipped). Neither input is mutated.
function SpillRules.merge(a: any, b: any): Basket
	local out: Basket = {}
	for _, basket in { a, b } do
		if type(basket) == "table" then
			for id, n in basket do
				addTo(out, id, wholeCount(n))
			end
		end
	end
	return out
end

-- Splits a basket into (kept, unknown): ids for which isKnown(id) is not exactly true (or errors)
-- are unknown. GroundBagCore.normalize would drop them silently, so the caller reports them.
function SpillRules.filterKnown(basket: any, isKnown: (string) -> boolean): (Basket, Basket)
	local kept: Basket = {}
	local unknown: Basket = {}
	local clean = SpillRules.merge(basket, nil)
	for _, id in sortedIds(clean) do
		local ok, known = pcall(isKnown, id)
		if ok and known == true then
			kept[id] = clean[id]
		else
			unknown[id] = clean[id]
		end
	end
	return kept, unknown
end

-- List of baskets with at most `maxEntries` ids each (default MAX_ENTRIES), in sorted id order.
-- An empty basket yields an empty list.
function SpillRules.chunk(basket: any, maxEntries: number?): { Basket }
	local limit = SpillRules.MAX_ENTRIES
	if maxEntries ~= nil and finite(maxEntries) and maxEntries >= 1 then
		limit = math.floor(maxEntries)
	end
	local clean = SpillRules.merge(basket, nil)
	local chunks: { Basket } = {}
	local current: Basket = {}
	local n = 0
	for _, id in sortedIds(clean) do
		if n >= limit then
			table.insert(chunks, current)
			current = {}
			n = 0
		end
		current[id] = clean[id]
		n += 1
	end
	if n > 0 then
		table.insert(chunks, current)
	end
	return chunks
end

-- Spawns `basket` as spill bags. spawn(chunk) -> (ok, cut) like GroundBagService:spawnBag (errors
-- count as a failed spawn). Returns { bags, requeue, unknown }: `bags` lists the chunks that were
-- spawned (minus their cut entries), `requeue` holds failed chunks plus cut entries (the caller
-- queues them), `unknown` holds ids isKnown rejected (the caller reports them lost).
function SpillRules.flush(
	basket: any,
	isKnown: (string) -> boolean,
	spawn: (Basket) -> (any, any)
): { bags: { Basket }, requeue: Basket, unknown: Basket }
	local kept, unknown = SpillRules.filterKnown(basket, isKnown)
	local bags: { Basket } = {}
	local requeue: Basket = {}
	for _, piece in SpillRules.chunk(kept, SpillRules.MAX_ENTRIES) do
		local okCall, ok, cut = pcall(spawn, table.clone(piece))
		if not okCall or ok ~= true then
			requeue = SpillRules.merge(requeue, piece)
		else
			local spawned = table.clone(piece)
			if type(cut) == "table" then
				for id, raw in cut do
					local n = if type(id) == "string" then math.min(wholeCount(raw), piece[id] or 0) else 0
					if n > 0 then
						requeue[id] = (requeue[id] or 0) + n
						local left = spawned[id] - n
						spawned[id] = if left > 0 then left else nil
					end
				end
			end
			if next(spawned) ~= nil then
				table.insert(bags, spawned)
			end
		end
	end
	return { bags = bags, requeue = requeue, unknown = unknown }
end

-- Per-player queue: losses waiting for a live character. Keys are opaque (the Player).
function SpillRules.newQueue(): { [any]: Basket }
	return {}
end

-- Bound on one player's queue (G2b-2b-3b): at most MAX_QUEUE_ENTRIES distinct ids (four full bags).
-- A refused spill (bag cap reached, only death bodies left) re-queues its chunk, so without this cap
-- the queue could grow with every loss event while the world is full of death bodies.
SpillRules.MAX_QUEUE_ENTRIES = 256

-- Adds `basket` to the key's queued basket (merged) and returns the basket that did NOT fit the
-- queue cap ({} normally). Already queued ids always stay (their counts add up); new ids are added
-- in sorted id order while fewer than MAX_QUEUE_ENTRIES ids are queued, the rest is returned and
-- the caller MUST report it lost (warn). An empty basket or a nil key changes nothing; a nil key
-- returns the cleaned basket as lost.
function SpillRules.enqueue(queue: { [any]: Basket }, key: any, basket: any): Basket
	local incoming = SpillRules.merge(basket, nil)
	if key == nil then
		return incoming
	end
	local merged = SpillRules.merge(queue[key], nil)
	local size = 0
	for _ in merged do
		size += 1
	end
	local lost: Basket = {}
	for _, id in sortedIds(incoming) do
		if merged[id] ~= nil then
			merged[id] += incoming[id]
		elseif size < SpillRules.MAX_QUEUE_ENTRIES then
			merged[id] = incoming[id]
			size += 1
		else
			lost[id] = incoming[id]
		end
	end
	if next(merged) ~= nil then
		queue[key] = merged
	end
	return lost
end

-- Removes and returns the key's queued basket ({} when nothing is queued).
function SpillRules.take(queue: { [any]: Basket }, key: any): Basket
	if key == nil then
		return {}
	end
	local basket = queue[key]
	queue[key] = nil
	return basket or {}
end

-- Like take, for a player who left: the returned basket is LOST (saves are off) and must be reported.
function SpillRules.drop(queue: { [any]: Basket }, key: any): Basket
	return SpillRules.take(queue, key)
end

-- Total units in a basket (diagnostics and warnings).
function SpillRules.total(basket: any): number
	local n = 0
	if type(basket) == "table" then
		for _, v in basket do
			n += wholeCount(v)
		end
	end
	return n
end

return SpillRules
