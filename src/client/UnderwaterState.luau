--!strict
-- Tiny shared state between the underwater module (writer) and its readers: the WeatherApplier fog overlay
-- and the rain emitter. No requires and no engine globals. Alpha 0 means "not underwater": overlay() is nil.
--   set(alpha, fog)   alpha 0..1, fog = { Density, Haze, Glare } the fully submerged atmosphere values
--   alpha() / isSubmerged() / overlay()   overlay() -> nil or { alpha, Atmosphere }
--   onChanged(fn)             called on every change (alpha or fog); returns a disconnect function
--   onSubmergedChanged(fn)    called when isSubmerged flips; fn(submerged)

export type Fog = { Density: number, Haze: number, Glare: number }
export type Overlay = { alpha: number, Atmosphere: Fog }

local UnderwaterState = {}

local currentAlpha = 0
local currentFog: Fog? = nil
type Entry = { fn: any, alive: boolean }
local changed: { Entry } = {}
local flipped: { Entry } = {}

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function connect(list: { Entry }, fn: any): () -> ()
	local entry: Entry = { fn = fn, alive = true }
	table.insert(list, entry)
	return function()
		entry.alive = false
		local at = table.find(list, entry)
		if at ~= nil then
			table.remove(list, at)
		end
	end
end

local function sameFog(a: Fog?, b: Fog?): boolean
	if a == nil or b == nil then
		return a == b
	end
	return a.Density == b.Density and a.Haze == b.Haze and a.Glare == b.Glare
end

function UnderwaterState.alpha(): number
	return currentAlpha
end

function UnderwaterState.isSubmerged(): boolean
	return currentAlpha > 0
end

function UnderwaterState.overlay(): Overlay?
	local fog = currentFog
	if currentAlpha <= 0 or fog == nil then
		return nil
	end
	return { alpha = currentAlpha, Atmosphere = { Density = fog.Density, Haze = fog.Haze, Glare = fog.Glare } }
end

function UnderwaterState.set(alpha: number, fog: Fog?)
	local nextAlpha = if finite(alpha) then math.clamp(alpha, 0, 1) else 0
	local nextFog = currentFog
	if nextAlpha <= 0 then
		nextFog = nil
	elseif fog ~= nil and finite(fog.Density) and finite(fog.Haze) and finite(fog.Glare) then
		nextFog = { Density = fog.Density, Haze = fog.Haze, Glare = fog.Glare }
	end
	local wasSubmerged = currentAlpha > 0
	local fogChanged = not sameFog(nextFog, currentFog)
	if nextAlpha == currentAlpha and not fogChanged then
		return
	end
	currentAlpha = nextAlpha
	currentFog = nextFog
	for _, entry in ipairs(table.clone(changed)) do
		if entry.alive then
			pcall(entry.fn)
		end
	end
	if wasSubmerged ~= (nextAlpha > 0) then
		for _, entry in ipairs(table.clone(flipped)) do
			if entry.alive then
				pcall(entry.fn, nextAlpha > 0)
			end
		end
	end
end

function UnderwaterState.onChanged(fn: () -> ()): () -> ()
	return connect(changed, fn)
end

function UnderwaterState.onSubmergedChanged(fn: (boolean) -> ()): () -> ()
	return connect(flipped, fn)
end

return UnderwaterState
