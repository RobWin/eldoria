--!strict
-- Region atmosphere controller (combined place "four" only, FR-002): particle layers around the player, a small pool of
-- falling leaves, bloom, sun rays and the global wind, all blended by the region weights of the local position.
-- Only the layers named in defs.ACTIVE_LAYERS get a slot (createLayer is not called for the others) and the leaf pool
-- exists only when defs.LEAVES_ENABLED is not false; bloom, sun rays, wind and night lift run as before. A slot keeps
-- the index of its layer in defs.layers, because mix.rates is positional by that index.
-- Never writes Atmosphere, Clouds, Brightness, Sky or ClockTime (WeatherApplier, SkyApplier and the server own them).
-- It is the writer of the client Lighting ExposureCompensation, OutdoorAmbient and Ambient (apart from the temporary
-- SampleMood, which starts only after the run has begun and this controller captured its base (client attribute
-- EldoriaAtmosphereReady), and restores them): a night lift
-- (AtmosphereDefs.nightLift of the clock, own ramp 16:30-18:00 / 6:00-7:30) blends them from the values captured at
-- start towards moonlit targets, per channel max(base, target), independent of region and camera, written only when
-- changed and restored by stop().
--
-- Every INTERVAL (5 Hz) the mix is computed and written; between updates only visible leaves move, and that path creates
-- no tables. Pools are created once in start(). The particle budget is enforced with a ledger: what each layer emitted
-- is counted until its longest lifetime has passed, and rates are scaled down so the sum cannot pass PARTICLES_MAX.
-- A teleport or reset() clears particles, leaves and ledger. While submerged nothing is emitted, leaves and post
-- effects are off; the wind stays. stop() destroys everything and restores the wind.
--
-- No requires and no engine globals; everything is injected so Lune can test it with fakes:
-- deps = {
--   defs        = AtmosphereDefs
--   weights     = (x, z) -> region weights (RealmRegions.weights)
--   focus       = () -> (cameraX, cameraY, cameraZ, feetX, feetY, feetZ)   nothing while there is no camera
--   clockTime   = () -> number,  isSubmerged = () -> boolean,  scale = () -> number   0..1, reduced motion
--   random      = () -> number                0..1
--   createLayer = (layer) -> { setRate(n), place(x, y, z), clear(), destroy() }
--   createLeaves= (count) -> { show(i, rgb), hide(i), move(i, x, y, z, turn), flush(), destroy() }
--   createPost  = () -> { apply(bloom, rays), setEnabled(boolean), destroy() }?
--   wind        = { get: () -> any, set: (x, y, z) -> (), restore: (any) -> () }
--   lighting    = { get: () -> { exposure, outdoor = {r,g,b}, ambient = {r,g,b} } (colours 0..255),
--                   set: (exposure, outR, outG, outB, ambR, ambG, ambB) -> (), restore: (any) -> () }
--   connectStep = ((dt) -> ()) -> () -> (),  warn = (string) -> () optional
-- }
export type Controller = {
	stop: (self: Controller) -> (),
	reset: (self: Controller) -> (),
	alive: (self: Controller) -> number, -- upper bound of living particles plus visible leaves
}

local RegionAtmosphere = {}

local WIND_EPSILON = 0.05
local RATE_EPSILON = 0.02
local LIGHT_EPSILON = 0.001 -- exposure; colour channels (0..255) use 100 times this

function RegionAtmosphere.start(deps: any): Controller
	local defs = deps.defs
	local warnFn = deps.warn or function(_: string) end
	local interval: number, leafDefs = defs.INTERVAL, defs.leaf
	local running = true
	local clock = 0
	local sinceUpdate = interval -- the first frame updates at once
	local lastTick = 0
	local submerged = false
	local warned = false
	local mix = defs.newMix()
	local lastX: number?, lastZ: number? = nil, nil

	-- Particle layers and the emission ledger (ring buffers, one entry per update).
	type Slot = {
		handle: any,
		layer: any,
		index: number, -- position of the layer in defs.layers (and in mix.rates)
		life: number,
		rate: number,
		expires: { number },
		counts: { number },
		head: number,
		alive: number,
	}
	local slots: { Slot } = {}
	local active = defs.ACTIVE_LAYERS or {}
	for index, layer in ipairs(defs.layers) do
		if active[layer.key] == true then
			local life = layer.emitter.lifetime.max
			local size = math.ceil(life / interval) + 2
			table.insert(slots, {
				handle = deps.createLayer(layer),
				layer = layer,
				index = index,
				life = life,
				rate = 0,
				expires = table.create(size, 0),
				counts = table.create(size, 0),
				head = 0,
				alive = 0,
			})
		end
	end

	local function account(slot: Slot, elapsed: number)
		local head = slot.head % #slot.counts + 1
		slot.head = head
		slot.counts[head] = slot.rate * elapsed
		slot.expires[head] = clock + slot.life
		local alive = 0
		for i, count in ipairs(slot.counts) do
			if slot.expires[i] > clock then
				alive += count
			end
		end
		slot.alive = alive
	end

	local function setRate(slot: Slot, rate: number)
		if rate == slot.rate then
			return
		end
		-- Lower rates are always written (the budget relies on it); tiny increases are skipped.
		if rate < slot.rate or rate - slot.rate > RATE_EPSILON * slot.rate then
			slot.rate = rate
			slot.handle.setRate(rate)
		end
	end

	-- Leaves: plain number arrays, index = pool slot.
	-- With LEAVES_ENABLED false there is no pool at all (maxLeaves 0, inert handle).
	local leavesOn = defs.LEAVES_ENABLED ~= false
	local maxLeaves: number = if leavesOn then defs.LEAVES_MAX else 0
	local function noop() end
	local leaves = if leavesOn
		then deps.createLeaves(maxLeaves)
		else { show = noop, hide = noop, move = noop, flush = noop, destroy = noop }
	local shown = table.create(maxLeaves, false)
	local lx, ly, lz = table.create(maxLeaves, 0), table.create(maxLeaves, 0), table.create(maxLeaves, 0)
	local fall, phase = table.create(maxLeaves, 0), table.create(maxLeaves, 0)
	local visible = 0
	local wantedLeaves = 0
	local centreX, feetY, centreZ = 0, 0, 0
	local weights: any = nil

	local function hideLeaf(i: number)
		if shown[i] then
			shown[i] = false
			visible -= 1
			leaves.hide(i)
		end
	end

	-- `spread` true: anywhere in the column (first fill), false: from the top.
	local function spawnLeaf(i: number, spread: boolean)
		local colour = defs.leafColour(weights, deps.random())
		if colour == nil then
			hideLeaf(i)
			return
		end
		local angle, distance = deps.random() * 2 * math.pi, math.sqrt(deps.random()) * leafDefs.radius
		local top = leafDefs.minHeight + deps.random() * (leafDefs.maxHeight - leafDefs.minHeight)
		lx[i] = centreX + math.cos(angle) * distance
		lz[i] = centreZ + math.sin(angle) * distance
		ly[i] = feetY + (if spread then top * deps.random() else top)
		fall[i] = leafDefs.fallMin + deps.random() * (leafDefs.fallMax - leafDefs.fallMin)
		phase[i] = deps.random() * 2 * math.pi
		if not shown[i] then
			shown[i] = true
			visible += 1
		end
		leaves.show(i, colour)
	end

	local function moveLeaves(dt: number)
		if visible == 0 then
			return
		end
		local driftX, driftZ = mix.wind.x * leafDefs.windShare, mix.wind.z * leafDefs.windShare
		local limit = (leafDefs.radius * 1.5) ^ 2
		for i = 1, maxLeaves do
			if shown[i] then
				local swing = clock * 1.7 + phase[i]
				lx[i] += (driftX + math.cos(swing) * leafDefs.sway) * dt
				lz[i] += (driftZ + math.sin(swing * 0.8) * leafDefs.sway) * dt
				ly[i] -= fall[i] * dt
				local dx, dz = lx[i] - centreX, lz[i] - centreZ
				if ly[i] < feetY + leafDefs.floor or dx * dx + dz * dz > limit then
					-- A leaf above the wanted count finishes its fall and is then not reused.
					if visible > wantedLeaves then
						hideLeaf(i)
					else
						spawnLeaf(i, false)
					end
				end
				if shown[i] then
					leaves.move(i, lx[i], ly[i], lz[i], swing)
				end
			end
		end
		leaves.flush()
	end

	local post: any = nil
	do
		local ok, result = pcall(deps.createPost)
		if ok then
			post = result
		else
			warnFn("[Eldoria] RegionAtmosphere post effects not created: " .. tostring(result))
		end
	end

	local savedWind = deps.wind.get()
	local windSet = false
	local windX, windY, windZ = 0, 0, 0
	local function applyWind()
		local wind = mix.wind
		if
			not windSet
			or math.abs(wind.x - windX) > WIND_EPSILON
			or math.abs(wind.y - windY) > WIND_EPSILON
			or math.abs(wind.z - windZ) > WIND_EPSILON
		then
			windSet = true
			windX, windY, windZ = wind.x, wind.y, wind.z
			deps.wind.set(windX, windY, windZ)
		end
	end

	-- Night lift of ExposureCompensation, OutdoorAmbient and Ambient: from the values captured at start towards the
	-- NIGHT_LIGHT targets, per channel max(base, target) so a brighter baseline is never darkened. Independent of region.
	local light = deps.lighting
	local savedLight = light.get()
	local nightLight = defs.NIGHT_LIGHT
	local base = {
		savedLight.exposure,
		savedLight.outdoor.r,
		savedLight.outdoor.g,
		savedLight.outdoor.b,
		savedLight.ambient.r,
		savedLight.ambient.g,
		savedLight.ambient.b,
	}
	local target = {
		nightLight.exposure,
		nightLight.outdoor.r,
		nightLight.outdoor.g,
		nightLight.outdoor.b,
		nightLight.ambient.r,
		nightLight.ambient.g,
		nightLight.ambient.b,
	}
	local written, wanted = table.clone(base), table.create(7, 0)
	local lightSet = false
	local function applyLight(clockTime: number)
		local lift = defs.nightLift(clockTime)
		local changed = false
		for i = 1, 7 do
			local value = base[i] + math.max(0, target[i] - base[i]) * lift
			wanted[i] = value
			if math.abs(value - written[i]) > (if i == 1 then LIGHT_EPSILON else LIGHT_EPSILON * 100) then
				changed = true
			end
		end
		if changed then
			table.move(wanted, 1, 7, 1, written)
			lightSet = true
			light.set(written[1], written[2], written[3], written[4], written[5], written[6], written[7])
		end
	end

	local function clear()
		lastTick = clock -- what was emitted since the last update is gone too
		for _, slot in ipairs(slots) do
			slot.handle.clear()
			slot.alive = 0
			for i in ipairs(slot.counts) do
				slot.counts[i] = 0
			end
		end
		for i = 1, maxLeaves do
			hideLeaf(i)
		end
	end

	local function setSubmerged(value: boolean)
		if submerged == value then
			return
		end
		submerged = value
		if value then
			for _, slot in ipairs(slots) do
				setRate(slot, 0)
			end
			clear()
		end
		if post ~= nil then
			post.setEnabled(not value)
		end
	end

	local function update(elapsed: number)
		for _, slot in ipairs(slots) do
			account(slot, elapsed)
		end
		applyLight(deps.clockTime())
		setSubmerged(deps.isSubmerged() == true)
		local cx, cy, cz, fx, fy, fz = deps.focus()
		if cx == nil then
			return
		end
		if lastX ~= nil and lastZ ~= nil and (cx - lastX) ^ 2 + (cz - lastZ) ^ 2 > defs.JUMP ^ 2 then
			clear()
		end
		lastX, lastZ = cx, cz
		centreX, feetY, centreZ = fx, fy, fz
		weights = deps.weights(fx, fz)
		if not defs.mix(weights, deps.clockTime(), mix) then
			for _, slot in ipairs(slots) do
				setRate(slot, 0)
			end
			wantedLeaves = 0
			return
		end
		applyWind()
		if post ~= nil then
			post.apply(mix.bloom, mix.rays)
		end
		if submerged then
			return
		end
		local share = math.clamp(deps.scale(), 0, 1)
		local alive, planned = 0, 0
		for _, slot in ipairs(slots) do
			alive += slot.alive
			planned += mix.rates[slot.index] * share * defs.RESERVE
		end
		local room = math.max(0, defs.PARTICLES_MAX - alive)
		if planned > room then
			share *= room / planned
		end
		for _, slot in ipairs(slots) do
			local layer = slot.layer
			local ground = layer.follow == "ground"
			slot.handle.place(
				(if ground then fx else cx) - mix.wind.x * layer.lead,
				(if ground then fy else cy) + layer.offsetY,
				(if ground then fz else cz) - mix.wind.z * layer.lead
			)
			setRate(slot, mix.rates[slot.index] * share)
		end
		wantedLeaves = math.min(maxLeaves, math.floor(mix.leaves * math.clamp(deps.scale(), 0, 1) + 0.5))
		local i = 1
		while visible < wantedLeaves and i <= maxLeaves do
			if not shown[i] then
				spawnLeaf(i, true)
			end
			i += 1
		end
	end

	local function step(dt: number)
		if not running then
			return
		end
		clock += dt
		sinceUpdate += dt
		local ok, err = true, nil
		if sinceUpdate >= interval then
			sinceUpdate = 0
			local elapsed = clock - lastTick
			lastTick = clock
			ok, err = pcall(update, elapsed)
		end
		if ok then
			ok, err = pcall(moveLeaves, dt)
		end
		if not ok and not warned then
			warned = true
			warnFn("[Eldoria] RegionAtmosphere update failed: " .. tostring(err))
		end
	end

	local disconnect = deps.connectStep(step)

	local controller = {} :: Controller
	function controller.reset(_: Controller)
		if running then
			clear()
		end
	end
	function controller.alive(_: Controller): number
		local total = visible
		for _, slot in ipairs(slots) do
			total += slot.alive + slot.rate * (clock - lastTick)
		end
		return total
	end
	function controller.stop(_: Controller)
		if not running then
			return
		end
		running = false
		disconnect()
		for _, slot in ipairs(slots) do
			pcall(slot.handle.destroy)
		end
		pcall(leaves.destroy)
		if post ~= nil then
			pcall(post.destroy)
		end
		if windSet then
			deps.wind.restore(savedWind)
		end
		if lightSet then
			light.restore(savedLight)
		end
	end
	return controller
end

return table.freeze(RegionAtmosphere)
