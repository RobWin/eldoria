--!strict
-- Fire and smoke effect for FireAnchor_* and SmokeAnchor_* markers (client presentation only, no damage).
-- One invisible anchored part at the marker position holds the emitters and the PointLight. The caller
-- (EldoriaFx) owns selection, the folder and the single flicker connection.
--   create(ctx, info) -> Handle
-- ctx  = { folder, defs, logic, rateScale }      info = { key, category, size, cframe, look }
-- look = "store" | "fallback" (Fire only; anything but "store" builds the built-in sprites)

local FxCommon = require(script.Parent:WaitForChild("FxCommon"))

local FireSmoke = {}

-- Store fire: one child part per distinct (volume, offsetY), every layer an emitter on its part.
local function buildLayers(ctx: any, root: Part, spec: any, position: Vector3)
	local parts: { [string]: Part } = {}
	for index, layer in ipairs(spec.layers) do
		local volume = layer.volume or { x = 1, y = 1, z = 1 }
		local offsetY = layer.offsetY or 0
		local id = string.format("%.4f,%.4f,%.4f,%.4f", volume.x, volume.y, volume.z, offsetY)
		local part = parts[id]
		if part == nil then
			part = FxCommon.newPart(
				"Layers_" .. tostring(index),
				CFrame.new(position + Vector3.new(0, offsetY, 0)),
				Vector3.new(math.max(0.001, volume.x), math.max(0.001, volume.y), math.max(0.001, volume.z)),
				root
			)
			parts[id] = part
		end
		FxCommon.newEmitter(
			layer.name or ("Layer" .. tostring(index)),
			layer,
			ctx.defs.textures,
			ctx.rateScale,
			part
		)
	end
end

function FireSmoke.create(ctx: any, info: any): FxCommon.Handle
	local defs = ctx.defs
	local part = FxCommon.newPart(
		"Fx_" .. info.key,
		CFrame.new(info.cframe.Position),
		Vector3.new(1, 1, 1),
		ctx.folder
	)
	local handle: FxCommon.Handle = {
		destroy = function()
			part:Destroy()
		end,
		light = nil,
		lightBase = 0,
		lightAmplitude = 0,
		seed = ctx.logic.seedOf(info.key),
	}
	if info.category == "Fire" then
		local spec = defs.fire[info.size] or defs.fire[defs.DEFAULT_SIZE]
		if info.look == "store" then
			buildLayers(ctx, part, spec, info.cframe.Position)
		else
			FxCommon.newEmitter("Flames", spec.fallback.flames, defs.textures, ctx.rateScale, part)
			FxCommon.newEmitter("Embers", spec.fallback.embers, defs.textures, ctx.rateScale, part)
			FxCommon.newEmitter("Smoke", spec.fallback.smoke, defs.textures, ctx.rateScale, part)
		end
		local light = FxCommon.newLight("FireLight", spec.light, part)
		handle.light = light
		handle.lightBase = spec.light.brightness
		handle.lightAmplitude = spec.light.flicker
	else
		local spec = defs.smoke[info.size] or defs.smoke[defs.DEFAULT_SIZE]
		FxCommon.newEmitter("Smoke", spec.smoke, defs.textures, ctx.rateScale, part)
	end
	return handle
end

return FireSmoke
