--!strict
-- Flowing sheets: waterfall, river, lava surface and lava fall (client presentation only).
-- Beams with native TextureSpeed carry the motion, so there is no per-frame UV or CFrame work.
--
-- Marker convention (a BasePart; an Attachment gets a default 8 x 8 x 16 extent, see EldoriaFx):
--   River / LavaSurface: width = Size.X, length = Size.Z, flow direction = the part's LookVector (-Z).
--     The ribbon lies on the top face (Size.Y / 2 above the centre, plus a hair).
--   Waterfall / LavaFall: width = Size.X, height = Size.Y, the water always falls straight down. Only the yaw
--     of the CFrame matters (the sheet faces the horizontal LookVector); the CFrame position is the centre of the
--     fall, the base (foam, mist, splash, glow) sits Size.Y / 2 below it.
--   create(ctx, info) -> Handle     ctx = { folder, defs, logic, realm, rateScale, flowScale }
--   info = { key, category, cframe, extent }

local FxCommon = require(script.Parent:WaitForChild("FxCommon"))

local FlowSheet = {}

local LIFT = 0.06 -- studs above the top face so the ribbon does not z-fight with the backing part

-- Right-handed attachment orientation whose chosen local axis (X | Y | Z) is the ribbon width.
local function attachmentOrientation(axis: string, flow: Vector3, width: Vector3): (Vector3, Vector3, Vector3)
	if axis == "X" then
		return width, flow, width:Cross(flow)
	elseif axis == "Z" then
		return flow, width:Cross(flow), width
	end
	return flow, width, flow:Cross(width)
end

local function fadeSequence(transparency: number, edge: number): NumberSequence
	local e = math.clamp(edge, 0.01, 0.45)
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(e, transparency),
		NumberSequenceKeypoint.new(1 - e, transparency),
		NumberSequenceKeypoint.new(1, 1),
	})
end

function FlowSheet.create(ctx: any, info: any): FxCommon.Handle
	local defs = ctx.defs
	local spec = defs.flow[info.category]
	local tint = defs.tints[defs.resolveRealm(ctx.realm)][spec.kind]
	local extent: Vector3 = info.extent
	local cframe: CFrame = info.cframe
	local width = math.max(extent.X, 0.5)

	local rootCFrame: CFrame
	local rootSize: Vector3
	local startWorld: Vector3
	local endWorld: Vector3
	local flow: Vector3
	local widthDirection: Vector3
	local length: number
	if spec.vertical then
		length = math.max(extent.Y, 1)
		local look = Vector3.new(cframe.LookVector.X, 0, cframe.LookVector.Z)
		look = if look.Magnitude > 1e-4 then look.Unit else Vector3.new(0, 0, -1)
		local base = cframe.Position - Vector3.new(0, length / 2, 0)
		rootCFrame = CFrame.lookAt(base, base + look)
		rootSize = Vector3.new(width, 0.5, math.max(width * 0.4, 2))
		startWorld = base + Vector3.new(0, length, 0) + look * 0.05
		endWorld = base + look * 0.05
		flow = Vector3.new(0, -1, 0)
		widthDirection = rootCFrame.RightVector
	else
		length = math.max(extent.Z, 1)
		local up = cframe.UpVector
		local look = cframe.LookVector
		local center = cframe.Position + up * (extent.Y / 2 + LIFT)
		rootCFrame = CFrame.fromMatrix(center, cframe.RightVector, up)
		rootSize = Vector3.new(width, 0.2, length)
		startWorld = center - look * (length / 2)
		endWorld = center + look * (length / 2)
		flow = look
		widthDirection = cframe.RightVector
	end

	local root = FxCommon.newPart("Fx_" .. info.key, rootCFrame, rootSize, ctx.folder)
	local handle: FxCommon.Handle = {
		destroy = function()
			root:Destroy()
		end,
		light = nil,
		lightBase = 0,
		lightAmplitude = 0,
		seed = ctx.logic.seedOf(info.key),
	}

	local function attachment(name: string, position: Vector3): Attachment
		local axisX, axisY, axisZ = attachmentOrientation(defs.beamWidthAxis, flow, widthDirection)
		local world = CFrame.fromMatrix(position, axisX, axisY, axisZ)
		local item = Instance.new("Attachment")
		item.Name = name
		item.CFrame = rootCFrame:ToObjectSpace(world)
		item.Parent = root
		return item
	end

	for index, layer in ipairs(spec.layers) do
		for stripIndex, strip in ipairs(ctx.logic.stripLayout(width * layer.widthScale, spec.strips, index)) do
			local shift = widthDirection * strip.offset
			local beam = Instance.new("Beam")
			beam.Name = "Layer" .. index .. "_" .. stripIndex
			beam.Attachment0 = attachment("FlowStart", startWorld + shift)
			beam.Attachment1 = attachment("FlowEnd", endWorld + shift)
			beam.FaceCamera = false
			-- Transparency is sampled per segment vertex: a single segment would only see the faded ends (invisible).
			beam.Segments = 20
			beam.Texture = defs.textures[layer.texture]
			beam.TextureMode = Enum.TextureMode.Wrap
			beam.TextureLength = layer.textureLength * strip.lengthScale
			beam.TextureSpeed = layer.textureSpeed * strip.speedScale * ctx.flowScale
			beam.Width0 = strip.width
			beam.Width1 = strip.width
			beam.Color = ColorSequence.new(FxCommon.color(tint[layer.role]))
			beam.Transparency = fadeSequence(layer.transparency, spec.edgeFade)
			beam.LightEmission = layer.lightEmission
			beam.LightInfluence = layer.lightInfluence
			beam.ZOffset = -0.01 * index
			beam.Parent = root
		end
	end

	-- Scale emission with the size of the marker so a wide fall or a big lake is not thin.
	local scale = ctx.rateScale
		* math.clamp(if spec.vertical then width / 10 else (width * length) / 400, 0.5, 4)
	local function emitter(name: string, emitterSpec: any?)
		if emitterSpec ~= nil then
			FxCommon.newEmitter(name, emitterSpec, defs.textures, scale, root)
		end
	end
	emitter("Foam", spec.foam)
	emitter("Mist", spec.mist)
	emitter("Splash", spec.splash)
	emitter("Embers", spec.embers)
	emitter("Smoke", spec.smoke)
	if spec.glow ~= nil then
		local glow = FxCommon.newLight("Glow", spec.glow, root)
		glow.Color = FxCommon.color(tint.glow)
		handle.light = glow
		handle.lightBase = spec.glow.brightness
		handle.lightAmplitude = spec.glow.flicker
	end
	return handle
end

return FlowSheet
