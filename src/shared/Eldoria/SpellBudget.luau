--!strict
-- Budget admission of the spell set (pure, no requires, no engine globals): a cap per owner plus a total cost
-- limit. When a new effect does not fit, that owner's oldest effects go first, then the oldest of the owner with
-- the most effects. The local player's effects are never evicted for someone else's effect. The plan is computed on a
-- copy, so a rejected request evicts nothing. See docs/FX-KIT.md (section "Spell set").

export type Item = { id: number, owner: any, startedAt: number, cost: number }
export type Limits = { maxPerOwner: number, maxTotalCost: number }
export type Plan = { admitted: boolean, evict: { number } }

local SpellBudget = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function older(a: Item, b: Item): boolean
	if a.startedAt ~= b.startedAt then
		return a.startedAt < b.startedAt
	end
	return a.id < b.id
end

-- `items` are the running (non-virtual) effects. `owner` and `cost` describe the new effect; `localOwner` is the
-- owner whose effects are protected from other owners' requests (nil = nobody is protected).
function SpellBudget.plan(items: { Item }, owner: any, cost: any, limits: Limits, localOwner: any): Plan
	local rejected: Plan = { admitted = false, evict = {} }
	if
		not isFinite(cost)
		or (cost :: number) <= 0
		or not isFinite(limits.maxTotalCost)
		or not isFinite(limits.maxPerOwner)
	then
		return rejected
	end
	local newCost = cost :: number
	if newCost > limits.maxTotalCost then
		return rejected
	end
	local perOwner = math.max(1, math.floor(limits.maxPerOwner))
	local pool: { Item } = table.clone(items)
	table.sort(pool, older)
	local evict: { number } = {}

	local function remove(item: Item)
		local at = table.find(pool, item)
		if at ~= nil then
			table.remove(pool, at)
		end
		table.insert(evict, item.id)
	end
	local function countOf(who: any): number
		local n = 0
		for _, item in ipairs(pool) do
			if item.owner == who then
				n += 1
			end
		end
		return n
	end
	local function oldestOf(who: any): Item?
		for _, item in ipairs(pool) do -- the pool is sorted oldest first
			if item.owner == who then
				return item
			end
		end
		return nil
	end
	local function total(): number
		local sum = 0
		for _, item in ipairs(pool) do
			sum += item.cost
		end
		return sum
	end

	while countOf(owner) + 1 > perOwner do
		local victim = oldestOf(owner)
		if victim == nil then
			break
		end
		remove(victim)
	end

	while total() + newCost > limits.maxTotalCost do
		local victim = oldestOf(owner)
		if victim == nil then
			-- Nothing of the requester's left: the owner with the most effects loses its oldest one.
			local best: Item? = nil
			local bestCount = 0
			for _, item in ipairs(pool) do
				local protected = localOwner ~= nil and item.owner == localOwner and owner ~= localOwner
				if not protected then
					local n = countOf(item.owner)
					local candidate = oldestOf(item.owner)
					if
						candidate ~= nil
						and (n > bestCount or (n == bestCount and best ~= nil and older(candidate, best)))
					then
						best, bestCount = candidate, n
					end
				end
			end
			victim = best
		end
		if victim == nil then
			return rejected
		end
		remove(victim)
	end
	return { admitted = true, evict = evict }
end

return SpellBudget
