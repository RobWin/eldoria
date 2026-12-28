--!strict
-- Sample mood (client presentation only, issue #443): while the local character is near the hand-built start area
-- workspace.VierReiche.StartSample (it exists only in the place), a sunny late-morning look is written over the
-- weather and zone mood, and the original values come back when the character leaves.
-- Pure logic: no requires, no Instances, no clocks; the composition root (EldoriaFirstSuccess.client.luau) injects
-- the world.
--
-- Rules:
--   * Inactive until the run has begun AND RegionAtmosphere captured its light base (attribute EldoriaAtmosphereReady,
--     so the night lift never captures sample values; both in runBegun) and only when the area is found (lazy lookup
--     of the SampleSpot_Start part, content streams; the centre is cached once found).
--   * Active inside ENTER_RADIUS, inactive beyond LEAVE_RADIUS (hysteresis).
--   * Active: written every render step at the last priority. The external value of each property (what the other
--     owners write: day/night clock, weather, night lift) is tracked by comparing the current value with the value
--     READ BACK after our own last write (properties are float32, a literal never compares equal).
--   * On leave: the latest external value is written back, the step is unbound and the own grade is destroyed.
--
-- deps:
--   runBegun() -> boolean                run begun and the atmosphere base captured
--   position() -> Vector3-like {X, Z}?   the local character
--   lookup() -> Vector3-like {X, Z}?     position of the start marker part, nil while it has not streamed in
--   now() -> number
--   find(class) -> Instance?             "Lighting" | "Atmosphere" | "Clouds"
--   color(r, g, b) -> Color3-like        0..255
--   createGrade() -> { destroy: () -> () }
--   bind(step) -> () -> ()               render step at the last priority; returns the unbind
--   onActive(active: boolean)            published to the sky applier

local SampleMood = {}

SampleMood.ENTER_RADIUS = 120
SampleMood.LEAVE_RADIUS = 150
SampleMood.LOOKUP_SECONDS = 1 -- the lazy lookup and the enter check while inactive
SampleMood.EPSILON = 1e-4
SampleMood.SKY_ID = "Morning"

export type Target = { class: string, property: string, number: number?, color: { number }? }

-- Written through one generic property loop (the only writer rules of the other appliers forbid literal writes).
SampleMood.TARGETS = table.freeze({
	{ class = "Lighting", property = "ClockTime", number = 11 },
	{ class = "Lighting", property = "GeographicLatitude", number = 35 },
	{ class = "Lighting", property = "Brightness", number = 2.6 },
	{ class = "Lighting", property = "ExposureCompensation", number = 0.15 },
	{ class = "Lighting", property = "Ambient", color = { 135, 125, 120 } },
	{ class = "Lighting", property = "OutdoorAmbient", color = { 170, 165, 165 } },
	{ class = "Lighting", property = "ColorShift_Top", color = { 255, 232, 190 } },
	{ class = "Atmosphere", property = "Density", number = 0.27 },
	{ class = "Atmosphere", property = "Haze", number = 0.4 },
	{ class = "Atmosphere", property = "Color", color = { 180, 210, 255 } },
	{ class = "Atmosphere", property = "Decay", color = { 110, 160, 245 } },
	{ class = "Clouds", property = "Cover", number = 0.45 },
	{ class = "Clouds", property = "Density", number = 0.5 },
} :: { Target })

-- Numbers by distance, colours by channel (anything with R, G and B).
function SampleMood.same(a: any, b: any): boolean
	if type(a) == "number" and type(b) == "number" then
		return math.abs(a - b) <= SampleMood.EPSILON
	end
	if type(a) == "number" or type(b) == "number" or a == nil or b == nil then
		return false
	end
	return math.abs(a.R - b.R) <= SampleMood.EPSILON
		and math.abs(a.G - b.G) <= SampleMood.EPSILON
		and math.abs(a.B - b.B) <= SampleMood.EPSILON
end

function SampleMood.distance(a: any, b: any): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

type Entry = { target: Target, external: any, readBack: any, seen: boolean }

function SampleMood.new(deps: any): any
	local self = {}
	local active = false
	local centre: any = nil
	local nextCheck = -math.huge
	local unbind: (() -> ())? = nil
	local grade: any = nil
	local entries: { Entry } = {}
	for _, target in ipairs(SampleMood.TARGETS) do
		table.insert(entries, { target = target, external = nil, readBack = nil, seen = false })
	end

	local function valueOf(target: Target): any
		if target.color then
			return deps.color(target.color[1], target.color[2], target.color[3])
		end
		return target.number
	end

	-- One property: remember the external value, write ours when it differs, read it back.
	local function applyEntry(entry: Entry)
		local instance = deps.find(entry.target.class)
		if instance == nil then
			return
		end
		local property = entry.target.property
		local object: any = instance
		local current = object[property]
		if not entry.seen then
			entry.seen = true
			entry.external = current
		elseif entry.readBack ~= nil and not SampleMood.same(current, entry.readBack) then
			entry.external = current
		end
		local wanted = valueOf(entry.target)
		if not SampleMood.same(current, wanted) then
			object[property] = wanted
			entry.readBack = object[property]
		else
			entry.readBack = current
		end
	end

	local function restoreEntry(entry: Entry)
		if entry.seen then
			local instance = deps.find(entry.target.class)
			if instance ~= nil then
				local property = entry.target.property
				local object: any = instance
				local current = object[property]
				if entry.readBack ~= nil and not SampleMood.same(current, entry.readBack) then
					entry.external = current
				end
				if not SampleMood.same(current, entry.external) then
					object[property] = entry.external
				end
			end
		end
		entry.seen = false
		entry.external = nil
		entry.readBack = nil
	end

	local function render()
		for _, entry in ipairs(entries) do
			applyEntry(entry)
		end
	end

	local function activate()
		active = true
		grade = deps.createGrade()
		unbind = deps.bind(render)
		deps.onActive(true)
		render()
	end

	local function deactivate()
		active = false
		if unbind then
			unbind()
			unbind = nil
		end
		for _, entry in ipairs(entries) do
			restoreEntry(entry)
		end
		if grade then
			grade.destroy()
			grade = nil
		end
		deps.onActive(false)
	end

	-- Called every frame (cheap): detects entering and leaving.
	function self.poll()
		local position = deps.position()
		if active then
			if
				position == nil
				or not deps.runBegun()
				or (centre ~= nil and SampleMood.distance(position, centre) > SampleMood.LEAVE_RADIUS)
			then
				deactivate()
			end
			return
		end
		local now = deps.now()
		if now < nextCheck or position == nil or not deps.runBegun() then
			return
		end
		nextCheck = now + SampleMood.LOOKUP_SECONDS
		if centre == nil then
			centre = deps.lookup()
		end
		if centre ~= nil and SampleMood.distance(position, centre) <= SampleMood.ENTER_RADIUS then
			activate()
		end
	end

	function self.isActive(): boolean
		return active
	end

	function self.stop()
		if active then
			deactivate()
		end
	end

	return self
end

return SampleMood
