--!strict
-- Shared instance factories of the FX kit: invisible anchored parts, emitters, lights and colour helpers.
-- Every part is Anchored, invisible, non-colliding, non-queryable and casts no shadow (docs/FX-KIT.md).

local FxCommon = {}

function FxCommon.color(c: { r: number, g: number, b: number }): Color3
	return Color3.new(c.r, c.g, c.b)
end

function FxCommon.newPart(name: string, cframe: CFrame, size: Vector3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Massless = true
	part.Locked = true
	part.Size = size
	part.CFrame = cframe
	part.Parent = parent
	return part
end

-- spec: FxDefs.EmitterSpec; rateScale multiplies the rate (reduced motion, width/area scaling).
function FxCommon.newEmitter(
	name: string,
	spec: any,
	textures: { [string]: string },
	rateScale: number,
	parent: Instance
): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = name
	emitter.Texture = textures[spec.texture]
	emitter.Rate = spec.rate * rateScale
	emitter.Lifetime = NumberRange.new(spec.lifetime.min, spec.lifetime.max)
	emitter.Speed = NumberRange.new(spec.speed.min, spec.speed.max)
	emitter.SpreadAngle = Vector2.new(spec.spread, spec.spread)
	emitter.Size = NumberSequence.new(spec.size0, spec.size1)
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.12, spec.transparency0),
		NumberSequenceKeypoint.new(1, spec.transparency1),
	})
	emitter.Color = ColorSequence.new(FxCommon.color(spec.color0), FxCommon.color(spec.color1))
	emitter.LightEmission = spec.lightEmission
	emitter.LightInfluence = spec.lightInfluence
	emitter.Acceleration = Vector3.new(spec.accel.x, spec.accel.y, spec.accel.z)
	emitter.Rotation = NumberRange.new(0, 360)
	if spec.rotSpeed ~= nil then
		emitter.RotSpeed = NumberRange.new(spec.rotSpeed.min, spec.rotSpeed.max)
	end
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Parent = parent
	return emitter
end

function FxCommon.newLight(name: string, spec: any, parent: Instance): PointLight
	local light = Instance.new("PointLight")
	light.Name = name
	light.Range = spec.range
	light.Brightness = spec.brightness
	light.Color = FxCommon.color(spec.color)
	light.Shadows = false
	light.Parent = parent
	return light
end

-- Handle returned by every effect factory.
export type Handle = {
	destroy: () -> (),
	light: PointLight?, -- flickering light, if any
	lightBase: number,
	lightAmplitude: number,
	seed: number,
}

return FxCommon
