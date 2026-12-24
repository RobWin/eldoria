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
	if spec.sizeKeys ~= nil then
		emitter.Size = FxCommon.sequence(spec.sizeKeys)
	else
		emitter.Size = NumberSequence.new(spec.size0, spec.size1)
	end
	if spec.transparencyKeys ~= nil then
		emitter.Transparency = FxCommon.sequence(spec.transparencyKeys)
	else
		emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.12, spec.transparency0),
			NumberSequenceKeypoint.new(1, spec.transparency1),
		})
	end
	emitter.Color = ColorSequence.new(FxCommon.color(spec.color0), FxCommon.color(spec.color1))
	emitter.LightEmission = spec.lightEmission
	emitter.LightInfluence = spec.lightInfluence
	emitter.Acceleration = Vector3.new(spec.accel.x, spec.accel.y, spec.accel.z)
	emitter.Rotation = NumberRange.new(0, 360)
	if spec.rotSpeed ~= nil then
		emitter.RotSpeed = NumberRange.new(spec.rotSpeed.min, spec.rotSpeed.max)
	end
	emitter.EmissionDirection = Enum.NormalId.Top
	FxCommon.applyOptional(emitter, spec)
	emitter.Parent = parent
	return emitter
end

-- { { time, value } } -> NumberSequence (FxDefs.validate guarantees ascending times from 0 to 1).
function FxCommon.sequence(keys: { { time: number, value: number } }): NumberSequence
	local points = {}
	for _, key in ipairs(keys) do
		table.insert(points, NumberSequenceKeypoint.new(key.time, key.value))
	end
	return NumberSequence.new(points)
end

-- Optional store-fire fields; every unset field leaves the emitter exactly as newEmitter built it.
function FxCommon.applyOptional(emitter: ParticleEmitter, spec: any)
	local enums: any = Enum
	if spec.rotation ~= nil then
		emitter.Rotation = NumberRange.new(spec.rotation.min, spec.rotation.max)
	end
	if spec.brightness ~= nil then
		emitter.Brightness = spec.brightness
	end
	if spec.timeScale ~= nil then
		emitter.TimeScale = spec.timeScale
	end
	if spec.squash ~= nil then
		emitter.Squash = NumberSequence.new(spec.squash)
	end
	if spec.flipbook ~= nil then
		emitter.FlipbookLayout = enums.ParticleFlipbookLayout[spec.flipbook.layout]
		emitter.FlipbookMode = enums.ParticleFlipbookMode[spec.flipbook.mode]
		emitter.FlipbookFramerate = NumberRange.new(spec.flipbook.framerate.min, spec.flipbook.framerate.max)
	end
	if spec.orientation ~= nil then
		emitter.Orientation = enums.ParticleOrientation[spec.orientation]
	end
	if spec.shapeStyle ~= nil then
		emitter.ShapeStyle = enums.ParticleEmitterShapeStyle[spec.shapeStyle]
	end
	if spec.lockedToPart ~= nil then
		emitter.LockedToPart = spec.lockedToPart
	end
	if spec.velocityInheritance ~= nil then
		emitter.VelocityInheritance = spec.velocityInheritance
	end
	-- Spell-set extras (ember_lance): air drag, layering, emission side and a multi-stop colour.
	if spec.drag ~= nil then
		emitter.Drag = spec.drag
	end
	if spec.zOffset ~= nil then
		emitter.ZOffset = spec.zOffset
	end
	if spec.direction ~= nil then
		emitter.EmissionDirection = enums.NormalId[spec.direction]
	end
	if spec.colorKeys ~= nil then
		local points = {}
		for _, key in ipairs(spec.colorKeys) do
			table.insert(points, ColorSequenceKeypoint.new(key.time, FxCommon.color(key.color)))
		end
		emitter.Color = ColorSequence.new(points)
	end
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
