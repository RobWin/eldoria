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

HideoutPlots.SLOTS = 16 -- fixed ids "plot-1".."plot-16"; positions are resolved later by the wiring

-- The fixed candidate list (all fitting), so that an allocator can exist before the world is read.
function HideoutPlots.slotCandidates(count: number?): { any }
	local list = {}
	for i = 1, count or HideoutPlots.SLOTS do
		table.insert(list, { id = "plot-" .. i, size = HideoutPlots.MIN_SIZE })
	end
	return list
end

-- Which parts qualify as plots, in assignment order. parts = { { plotId = string?, name = string, sizeX, sizeZ } };
-- returns the indices into parts: min(sizeX, sizeZ) >= MIN_SIZE, sorted by plotId (parts without one last), then
-- by name, then by the input order. Pure.
function HideoutPlots.select(parts: { any }): { number }
	local picked: { number } = {}
	for index, part in ipairs(parts) do
		if
			type(part) == "table"
			and type(part.sizeX) == "number"
			and type(part.sizeZ) == "number"
			and math.min(part.sizeX, part.sizeZ) >= HideoutPlots.MIN_SIZE
		then
			table.insert(picked, index)
		end
	end
	local function key(index: number): string
		local part = parts[index]
		return if type(part.plotId) == "string" and part.plotId ~= "" then part.plotId else "\255"
	end
	table.sort(picked, function(a, b)
		local ka, kb = key(a), key(b)
		if ka ~= kb then
			return ka < kb
		end
		local na, nb = tostring(parts[a].name), tostring(parts[b].name)
		if na ~= nb then
			return na < nb
		end
		return a < b
	end)
	return picked
end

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
