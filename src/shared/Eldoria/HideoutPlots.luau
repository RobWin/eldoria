--!strict
--[[
	Eldoria - Hub plot allocator (pure, PROVISIONAL, session-only; slice B1).
	One land plot per player: the first free candidate whose size is at least MIN_SIZE. No services, no requires.

	  HideoutPlots.new(candidates)  -> allocator; candidates = { { id = string, size = number } } in preference order
	  allocator.reserve(key)        -> plot id, or nil when none is free; the same key gets the same plot (idempotent)
	  allocator.release(key)        -> () (a key without a plot changes nothing)
	  allocator.plotOf(key)         -> plot id or nil
	  allocator.freeCount()         -> number of free fitting plots

	The key is the userId. A refused reservation changes nothing; the caller keeps the stage and the grid and
	retries on the next arrival (the chest works without a plot).
]]

local HideoutPlots = {}

HideoutPlots.MIN_SIZE = 96

function HideoutPlots.new(candidates: { any }): any
	local self: any = {}
	local plots: { string } = {}
	for _, candidate in ipairs(candidates) do
		if
			type(candidate) == "table"
			and type(candidate.id) == "string"
			and candidate.id ~= ""
			and type(candidate.size) == "number"
			and candidate.size >= HideoutPlots.MIN_SIZE
			and not table.find(plots, candidate.id)
		then
			table.insert(plots, candidate.id)
		end
	end
	local owner: { [string]: any } = {} -- plot id -> key
	local plotOf: { [any]: string } = {} -- key -> plot id

	function self.reserve(key: any): string?
		if key == nil then
			return nil
		end
		if plotOf[key] ~= nil then
			return plotOf[key]
		end
		for _, id in ipairs(plots) do
			if owner[id] == nil then
				owner[id] = key
				plotOf[key] = id
				return id
			end
		end
		return nil
	end

	function self.release(key: any)
		local id = if key ~= nil then plotOf[key] else nil
		if id ~= nil then
			owner[id] = nil
			plotOf[key] = nil
		end
	end

	function self.plotOf(key: any): string?
		return if key ~= nil then plotOf[key] else nil
	end

	function self.freeCount(): number
		local n = 0
		for _, id in ipairs(plots) do
			if owner[id] == nil then
				n += 1
			end
		end
		return n
	end

	return self
end

return table.freeze(HideoutPlots)
