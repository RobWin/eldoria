--!strict
-- Fire and smoke effect for FireAnchor_* and SmokeAnchor_* markers (client presentation only, no damage).
-- One invisible anchored part at the marker position holds the emitters and the PointLight. The caller
-- (EldoriaFx) owns selection, the folder and the single flicker connection.
--   create(ctx, info) -> Handle
-- ctx  = { folder, defs, logic, rateScale }      info = { key, category, size, cframe }

local FxCommon = require(script.Parent:WaitForChild("FxCommon"))

local FireSmoke = {}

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
		FxCommon.newEmitter("Flames", spec.flames, defs.textures, ctx.rateScale, part)
		FxCommon.newEmitter("Embers", spec.embers, defs.textures, ctx.rateScale, part)
		FxCommon.newEmitter("Smoke", spec.smoke, defs.textures, ctx.rateScale, part)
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
