--!strict
-- Client sky applier (rotating skies, FR-002). The ONLY writer of the Sky Skybox* properties. Reads the sky id
-- the server publishes (the root may remap it per client: in the combined place "four" it passes the region sky of
-- the local position via SkyDefs.skyFor; elsewhere all clients show the same one), preloads the six textures, then writes them. "Original"
-- (or an unknown or missing id) restores the values captured from the place's own Sky before the first write;
-- if this applier had to create the Sky, Original removes it again. No crossfade: the swap is a single write.
-- Local writes stay on this client; the server never writes these properties.
--
-- No requires and no engine globals; everything is injected so Lune can test it with fakes:
-- deps = {
--   defs        = SkyDefs module (ATTR, ORIGINAL, FACES),   skies = SkyDefs set (byId: id -> row with the faces)
--   readSkyId   = () -> any                 raw attribute value (nil while the server has not published one)
--   find        = () -> any?                the Sky in Lighting, nil while missing
--   create      = () -> any                 creates a Sky in Lighting (called only after CREATE_AFTER seconds)
--   destroy     = (sky: any) -> ()          removes a Sky this applier created
--   preload     = (ids: { string }, done: (any?) -> ()) -> ()   calls done(err?) when loaded or failed
--   connectStep = ((dt: number) -> ()) -> () -> ()   per-frame hook, returns a disconnect function
--   warn        = (string) -> ()  optional
-- }
export type Applier = { stop: (self: Applier) -> (), applied: (self: Applier) -> string? }

local SkyApplier = {}

SkyApplier.FIND_TIMEOUT = 30 -- seconds of per-step lookups for the Sky, then retries every FIND_RETRY seconds
SkyApplier.FIND_RETRY = 5
SkyApplier.CREATE_AFTER = 30 -- a Sky is created only after this many seconds without finding one
SkyApplier.PRELOAD_TIMEOUT = 15 -- a preload that has not finished by then is applied anyway

function SkyApplier.start(deps: any): Applier
	local defs = deps.defs
	local original: string = defs.ORIGINAL
	local faces: { string } = defs.FACES
	local warnFn = deps.warn or function(_: string) end
	local running = true
	local elapsed = 0

	local sky: any = nil
	local created = false
	local captured: { [string]: any }? = nil
	local lastLookup: number? = nil
	local warnedUnknown: { [string]: boolean } = {}

	local requested: string? = nil -- latest wanted id
	local token = 0 -- identifies the latest preload request
	local ready = false -- the latest request may be applied
	local preloadSince = 0
	local appliedId: string? = nil

	local function normalize(raw: any): string
		if type(raw) == "string" and (raw == original or deps.skies.byId[raw] ~= nil) then
			return raw
		end
		if raw ~= nil and type(raw) == "string" and not warnedUnknown[raw] then
			warnedUnknown[raw] = true
			warnFn("[Eldoria] SkyApplier: unknown sky id " .. raw .. ", using " .. original)
		end
		return original
	end

	local function markReady(forToken: number)
		if running and forToken == token then
			ready = true
		end
	end

	local function startPreload(id: string)
		token += 1
		local mine = token
		if id == original then
			ready = true
			return
		end
		ready = false
		preloadSince = elapsed
		local ids: { string } = {}
		local row = deps.skies.byId[id]
		for _, face in ipairs(faces) do
			table.insert(ids, row[face])
		end
		local ok = pcall(deps.preload, ids, function(failure: any?)
			if failure ~= nil and running and mine == token then
				warnFn("[Eldoria] SkyApplier: preload of " .. id .. " failed, applying anyway")
			end
			markReady(mine)
		end)
		if not ok then
			warnFn("[Eldoria] SkyApplier: preload of " .. id .. " threw, applying anyway")
			markReady(mine)
		end
	end

	-- Lookups every step until FIND_TIMEOUT, then every FIND_RETRY seconds.
	local function resolve()
		if sky ~= nil then
			return
		end
		if
			lastLookup ~= nil
			and elapsed >= SkyApplier.FIND_TIMEOUT
			and elapsed - lastLookup < SkyApplier.FIND_RETRY
		then
			return
		end
		lastLookup = elapsed
		sky = deps.find()
	end

	local function write(values: { [string]: any })
		for _, face in ipairs(faces) do
			(sky :: any)[face] = values[face]
		end
	end

	local function apply(id: string)
		if id == original then
			if sky == nil then
				appliedId = id
				return
			end
			if created then
				deps.destroy(sky)
				sky = nil
				created = false
				lastLookup = nil
			elseif captured ~= nil then
				write(captured)
			end
			appliedId = id
			return
		end
		if sky == nil then
			if elapsed < SkyApplier.CREATE_AFTER then
				return -- keep waiting for the place's own Sky
			end
			sky = deps.find() -- one last look before creating
			if sky == nil then
				sky = deps.create()
				created = true
			end
		end
		if sky ~= nil and captured == nil and not created then
			local values: { [string]: any } = {}
			for _, face in ipairs(faces) do
				values[face] = sky[face]
			end
			captured = values
		end
		write(deps.skies.byId[id])
		appliedId = id
	end

	local function step(dt: number)
		if not running then
			return
		end
		elapsed += dt
		local wanted = normalize(deps.readSkyId())
		if wanted ~= requested then
			requested = wanted
			startPreload(wanted)
		end
		if not ready and elapsed - preloadSince >= SkyApplier.PRELOAD_TIMEOUT then
			ready = true
		end
		if appliedId ~= requested and ready then
			if sky == nil then
				resolve()
			end
			apply(wanted)
		elseif sky == nil then
			resolve()
		end
	end

	local disconnect = deps.connectStep(step)

	local applier = {} :: Applier
	function applier.stop(_: Applier)
		if running then
			running = false
			disconnect()
		end
	end
	function applier.applied(_: Applier): string?
		return appliedId
	end
	return applier
end

return table.freeze(SkyApplier)
