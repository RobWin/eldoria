--!strict
-- Rotating sky definitions (BB-066 slice, ADR-0006, FR-002). Pure: no requires, no Instances, no clocks.
-- Skybox textures only (six faces per sky); no sun, moon or CelestialBodies properties. Content is validated by
-- the injected DefinitionRegistry plus the cross rules below. Every model id needs a row in
-- assets/catalog/roblox-asset-ids.md (source, creator, licence); a test checks it.
--
--   SkyDefs.content()                       -> envelope (fresh table each call)
--   SkyDefs.pools()                         -> pools (fresh table each call)
--   SkyDefs.build(DR, envelope?, pools?)    -> (Set?, { Problem })   never throws; nil Set means "skip the sky"
--   SkyDefs.poolKey(role, realmName)        -> pool name
--   SkyDefs.pickBase(set, poolKey, roll)    -> sky id        weighted, repeats allowed, roll in [0, 1]
--   SkyDefs.rainSky(set, poolKey)           -> sky id?       the sky shown in rain, or nil (base sky stays)
-- Set = { registry, byId, ids (ordered), pools = { [name]: { entries, total, rainSky } } }
export type Sky = {
	id: string,
	order: number,
	model: number?,
	SkyboxBk: string?,
	SkyboxDn: string?,
	SkyboxFt: string?,
	SkyboxLf: string?,
	SkyboxRt: string?,
	SkyboxUp: string?,
}

export type Entry = { id: string, weight: number }
export type Pool = { entries: { Entry }, total: number, rainSky: string? }

export type Set = {
	registry: any,
	byId: { [string]: Sky },
	ids: { string },
	pools: { [string]: Pool },
}

local SkyDefs = {}

SkyDefs.REGISTRY_NAME = "skies"
SkyDefs.SCHEMA_VERSION = 1
SkyDefs.ORIGINAL = "Original"
SkyDefs.DEFAULT_POOL = "Humans"
SkyDefs.HUB_POOL = "Hub"
-- Replicated attribute on the weather state instance (the sky id every client shows).
SkyDefs.ATTR = "SkyId"
-- Sky property names, in a fixed order.
SkyDefs.FACES = table.freeze({ "SkyboxBk", "SkyboxDn", "SkyboxFt", "SkyboxLf", "SkyboxRt", "SkyboxUp" })
-- Defined but in no pool and never a rain sky.
SkyDefs.UNPOOLED = table.freeze({ Epoch = true })
-- Seconds before a changed base sky may be re-rolled around rain (WeatherService).
SkyDefs.REROLL_SECONDS = 600

function SkyDefs.spec(): any
	local fields: { [string]: any } = {
		order = { type = "integer", required = true, min = 1, max = 64, doc = "stable listing order" },
		model = { type = "integer", min = 1, max = 9007199254740991, doc = "Creator Store model id" },
	}
	for _, face in ipairs(SkyDefs.FACES) do
		fields[face] = { type = "string" }
	end
	return { name = SkyDefs.REGISTRY_NAME, schemaVersion = SkyDefs.SCHEMA_VERSION, fields = fields }
end

function SkyDefs.content(): any
	local function sky(id: string, order: number, model: number?, faces: { number }?): any
		local row: any = { id = id, order = order, model = model }
		if faces ~= nil then
			for index, face in ipairs(SkyDefs.FACES) do
				row[face] = "rbxassetid://" .. tostring(faces[index])
			end
		end
		return row
	end
	-- Face order: Bk, Dn, Ft, Lf, Rt, Up.
	return {
		schemaVersion = SkyDefs.SCHEMA_VERSION,
		definitions = {
			sky("Original", 1, nil, nil),
			sky(
				"Morning",
				2,
				15536039403,
				{ 15535934988, 15535938129, 15535947049, 15535940609, 15535950697, 15535948838 }
			),
			sky(
				"Sunset",
				3,
				15502909197,
				{ 15502892381, 15502893468, 15502891255, 15502892833, 15502891930, 15502893103 }
			),
			sky(
				"Gloomy",
				4,
				18703352112,
				{ 18703245834, 18703243349, 18703240532, 18703237556, 18703235430, 18703232671 }
			),
			sky("Epoch", 5, 75444278559944, {
				84484851579895,
				94870482217003,
				105801051497873,
				121839593485448,
				88521201497458,
				96144369779261,
			}),
		},
	}
end

function SkyDefs.pools(): any
	return {
		Humans = { rainSky = "Gloomy", entries = { { "Morning", 50 }, { "Original", 25 }, { "Sunset", 25 } } },
		Hub = { rainSky = "Gloomy", entries = { { "Morning", 50 }, { "Original", 25 }, { "Sunset", 25 } } },
		Elves = { entries = { { "Sunset", 50 }, { "Morning", 50 } } },
		Dwarves = { entries = { { "Morning", 60 }, { "Gloomy", 40 } } },
		Orcs = { entries = { { "Gloomy", 1 } } },
	}
end

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- Validates the sky rows through the registry, then the cross rules the registry cannot express.
function SkyDefs.build(DR: any, envelope: any?, rawPools: any?): (Set?, { any })
	local registry, specProblems = DR.new(SkyDefs.spec())
	if registry == nil then
		return nil, specProblems
	end
	local ok, problems = registry:load(envelope or SkyDefs.content())
	if not ok then
		return nil, problems
	end
	local rows: { Sky } = registry:all()
	table.sort(rows, function(a: Sky, b: Sky)
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.id < b.id
	end)
	local extra: { any } = {}
	local function report(code: string, message: string)
		table.insert(extra, { registry = SkyDefs.REGISTRY_NAME, code = code, message = message })
	end

	local byId: { [string]: Sky } = {}
	local ids: { string } = {}
	for _, row in ipairs(rows) do
		byId[row.id] = row
		table.insert(ids, row.id)
		local present = 0
		for _, face in ipairs(SkyDefs.FACES) do
			local value = (row :: any)[face]
			if value ~= nil then
				present += 1
				if type(value) ~= "string" or string.match(value, "^rbxassetid://%d+$") == nil then
					report("bad-face", row.id .. "." .. face .. " must be rbxassetid://<number>")
				end
			end
		end
		if row.id == SkyDefs.ORIGINAL then
			if present > 0 then
				report("original-has-faces", "Original must have no faces")
			end
		elseif present ~= #SkyDefs.FACES then
			report("partial-faces", row.id .. " needs exactly six faces, has " .. tostring(present))
		end
	end
	if byId[SkyDefs.ORIGINAL] == nil then
		report("missing-original", "sky " .. SkyDefs.ORIGINAL .. " is not defined")
	end

	local pools: { [string]: Pool } = {}
	local source = rawPools or SkyDefs.pools()
	if type(source) ~= "table" then
		report("bad-pools", "pools must be a table")
		source = {}
	end
	if source[SkyDefs.DEFAULT_POOL] == nil then
		report("missing-pool", "pool " .. SkyDefs.DEFAULT_POOL .. " is not defined")
	end
	for name, raw in pairs(source) do
		if type(name) ~= "string" or type(raw) ~= "table" or type(raw.entries) ~= "table" then
			report("bad-pool", "pool " .. tostring(name) .. " is malformed")
			continue
		end
		local entries: { Entry } = {}
		local total = 0
		for _, pair in ipairs(raw.entries) do
			local id, weight = pair[1], pair[2]
			if type(id) ~= "string" or byId[id] == nil then
				report("unknown-sky", "pool " .. name .. " names unknown sky " .. tostring(id))
			elseif SkyDefs.UNPOOLED[id] then
				report("unpooled-sky", "pool " .. name .. " must not contain " .. id)
			elseif not isFiniteNumber(weight) or weight < 0 then
				report("bad-weight", "pool " .. name .. " has a bad weight for " .. id)
			else
				table.insert(entries, { id = id, weight = weight })
				total += weight
			end
		end
		if total <= 0 then
			report("zero-total-weight", "pool " .. name .. " needs a positive total weight")
		end
		local rainSky = raw.rainSky
		if rainSky ~= nil then
			if type(rainSky) ~= "string" or byId[rainSky] == nil then
				report("unknown-sky", "pool " .. name .. " has unknown rainSky " .. tostring(rainSky))
				rainSky = nil
			elseif SkyDefs.UNPOOLED[rainSky] then
				report("unpooled-sky", "pool " .. name .. " must not use " .. rainSky .. " as rainSky")
				rainSky = nil
			end
		end
		pools[name] = { entries = entries, total = total, rainSky = rainSky }
	end
	if #extra > 0 then
		return nil, extra
	end
	return { registry = registry, byId = byId, ids = ids, pools = pools }, {}
end

-- realm -> its realm pool, hub -> Hub, anything else (sandbox, unknown realm) -> Humans.
function SkyDefs.poolKey(role: any, realmName: any): string
	if role == "realm" and type(realmName) == "string" then
		if realmName == "Humans" or realmName == "Elves" or realmName == "Dwarves" or realmName == "Orcs" then
			return realmName
		end
		return SkyDefs.DEFAULT_POOL
	elseif role == "hub" then
		return SkyDefs.HUB_POOL
	end
	return SkyDefs.DEFAULT_POOL
end

local function poolOf(set: Set, key: any): Pool
	return (if type(key) == "string" then set.pools[key] else nil) or set.pools[SkyDefs.DEFAULT_POOL]
end

function SkyDefs.pickBase(set: Set, key: string, roll: number): string
	local pool = poolOf(set, key)
	local scaled = math.clamp(roll, 0, 1) * pool.total
	local last = pool.entries[1].id
	for _, entry in ipairs(pool.entries) do
		if entry.weight > 0 then
			last = entry.id
			if scaled < entry.weight then
				return entry.id
			end
			scaled -= entry.weight
		end
	end
	return last
end

function SkyDefs.rainSky(set: Set, key: string): string?
	return poolOf(set, key).rainSky
end

return table.freeze(SkyDefs)
