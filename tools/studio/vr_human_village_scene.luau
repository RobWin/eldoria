--[[
	Eldoria - look-development scene "human village": a cottage village with wheat field, signpost banner, arched bridge, stream and
	waterwheel mill, a far castle on a hill with a waterfall. Target picture: human-scene-village-mill-bridge-2026-12-29 (design
	sheet, not in the repo). Studio tool for Edit mode, NOT shipped, not mapped in any project file. A mood study, not game evidence.
	Has run in Studio (look-dev only, composition tuned after the first screenshots). See docs/HUMAN-VILLAGE-SCENE.md.

	ONLY in a disposable LOCAL, UNPUBLISHED place (game.PlaceId == 0). Every entry point refuses first in any other place.

	  local V = require(game.ServerStorage.HumanVillageScene:Clone())   -- this file as a ModuleScript
	  return V.build()            loads the uploads, builds workspace.HumanVillageScene and the terrain below it
	  return V.build(Vector3.new(x, y, z))   somewhere else; x, y, z must lie on the 4 stud grid
	  return V.mood()             GLOBAL: Lighting, Atmosphere, Clouds, terrain colours, water look (backed up)
	  return V.camera()           edit camera on the reference view (spawn, looking north)
	  return V.clear()            deletes the scene and puts the terrain back that was there before build
	  return V.unmood()           restores what mood changed

	MOUNT for the houses: ServerStorage._VR_Tools.CrownSwap = vr_crownswap.luau, ServerStorage._VR_Tools.CrownHouseData =
	crown_house_data.luau. Needs the Studio login of the asset owner (LoadAsset).
	BUILD OVERWRITES all terrain in the box X -260..260, Y -24..96, Z -300..132 around the origin (T.box); it first copies the box to
	ServerStorage.HumanVillage_TerrainBackup and clear pastes it back (terrain edits made after build are lost). A copy from
	another origin or of another box size stops build before it changes anything (run clear first). Axes: X right, Z towards the camera, the path runs along -Z.
]]

local M = {}

local SCENE, BACKUP, MOOD = "HumanVillageScene", "HumanVillage_TerrainBackup", "HumanVillage_MoodBackup"
local TAG = "HumanVillage"

-- ------------------------------------------------------------------------------------------------ tunables
local T = {
	box = { -260, -24, -300, 260, 96, 132 }, -- x0 y0 z0 x1 y1 z1 around the origin, 4 stud grid
	seed = 20261229,
	waterLevel = -0.7,
	bedDepth = -3.6,
	streamHalf = 8,
	pathWidth = 13,
	wheat = { x0 = -62, z0 = -25, x1 = -14, z1 = 20, spacing = 1.6, maxStalks = 1100, height = 3.5 },
	oak = { x = -46, z = -4, height = 62, trunkClear = 8 }, -- 62 = 0.65 x the 95 stud ancient oak,
	hillHeight = 34,
	hillPines = 150,
	rockScale = { 0.3, 0.68 }, -- boulder modules are about 13.5 studs wide at scale 1
	pines = 70,
	oaks = 12,
	rocks = 26,
	tufts = 110,
	flowers = 40,
	clouds = 7,
	bridge = { from = { 8, -36 }, to = { 44, -33 }, rise = 4.2, width = 7, segments = 10 },
	wheel = { x = 28, z = -57, yaw = 20 }, -- yaw turns the disc from facing -X towards the camera (+Z)
	camera = { eye = { 0, 6.5, 34 }, look = { 16, 11, -60 }, fov = 70 },
	wheelSize = { 8.6, 14.9, 14.9 },
	wheelTolerance = 1.4,
	wheelSpeed = 0.35, -- rad/s, only turns in Play mode (HingeConstraint motor)
}

-- ------------------------------------------------------------------------------------------------ data (ids: assets/catalog)
-- [key] = { id, height = target height in studs (optional scale), collide = "box" | "trunk" | nil, fit = box factor }
local ASSETS = {
	banner = { id = 130353706558051, height = 11 },
	barrel = { id = 97523117695885, collide = "box" },
	handcart = { id = 91278565464695, collide = "box" },
	hayBales = { id = 108794627691496, collide = "box" },
	lantern = { id = 114990229756773, collide = "trunk" },
	fence = { id = 132056274952668, collide = "box", fit = 0.9 },
	fenceCorner = { id = 117762765776193 },
	wallLow = { id = 73813410032773 },
	wall = { id = 76627094273104 },
	gate = { id = 109552535963752 },
	towerBase = { id = 131776719458081 },
	towerMid = { id = 107484724777992 },
	towerCrown = { id = 121278465452980 },
	towerRoof = { id = 85272304693235 },
	sheep = { id = 128274815488680, height = 4.2 },
	oakAncient = { id = 78255882957280, height = 95, collide = "trunk" }, -- env-veg-oak-ancient-v2
	oakA = { id = 71152783196400, height = 34, collide = "trunk" }, -- env-veg-oak-a-v2
	spruceLarge = { id = 108531999537579, collide = "trunk" }, -- env-veg-spruce-large
	spruceSmall = { id = 89526317735217 }, -- toy spruce-small-a
	spruce = { id = 102842833502354 }, -- toy spruce-a
	grass = { id = 92699923201286 }, -- toy grass-tuft-a
	tallGrass = { id = 95382416520857 },
	daisy = { id = 84155504849219 },
	flowerWhite = { id = 80271967214604 },
	boulder = { id = 81686797221258, collide = "box", fit = 0.75 },
	rockGroup = { id = 98440846072262, collide = "box", fit = 0.7 },
	bushFlowering = { id = 110351329945803 },
	reeds = { id = 135073839870093 },
}
M.assets = ASSETS
M.waterwheelId = 125789794255765 -- env-greenvale-willowmill, only wheel / flume / tail-race are kept

local PATH = {
	{ 2, 40 },
	{ 2, 10 },
	{ 4, -20 },
	{ 6, -50 },
	{ 8, -80 },
	{ 10, -112 },
	{ 8, -146 },
	{ -2, -182 },
	{ -6, -206 },
}
local BRANCH = { { 4, -38 }, { 8, -36 }, { 26, -35 }, { 44, -33 }, { 58, -40 } }
local STREAM = {
	{ 28, -170 },
	{ 28, -130 },
	{ 28, -100 },
	{ 28, -72 },
	{ 27, -56 },
	{ 26, -44 },
	{ 26, -34 },
	{ 31, -20 },
	{ 50, -4 },
	{ 86, 10 },
	{ 124, 22 },
	{ 170, 32 },
	{ 220, 40 },
	{ 260, 44 },
}
local CASTLE = { x = 20, z = -238 }
local SPAWN = { 0, 34 } -- camera position (x, z)
-- sight lines from the spawn camera that trees and boulders keep clear: mill, bridge, castle
local VIEW = { { SPAWN, { 52, -50 } }, { SPAWN, { 26, -36 } }, { SPAWN, { CASTLE.x, CASTLE.z + 10 } } }
-- flat pads for the buildings: x, z, radius
local PADS = {
	{ x = -30, z = -40, r = 15 }, -- cottage with the blue roof
	{ x = -66, z = -84, r = 16 }, -- smithy
	{ x = -30, z = -118, r = 14 }, -- small barn
	{ x = 52, z = -55, r = 24 }, -- mill
	{ x = 84, z = -96, r = 15 }, -- cottage beyond the stream
	{ x = CASTLE.x, z = CASTLE.z, r = 40 },
}
-- house kinds are keys of crown_house_data.houses; yaw: degrees about +Y, the front (door) is +Z at yaw 0
-- (a -X window faces the camera at yaw 90, a +X window at yaw -90, the back window at yaw 180)
local HOUSES = {
	{ kind = "hut", x = -30, z = -40, yaw = 80, name = "CottageLeft" },
	{ kind = "smithy", x = -66, z = -84, yaw = 100, name = "Smithy" },
	{ kind = "barn_small", x = -30, z = -118, yaw = 180, name = "CottageFar" },
	{ kind = "barn", x = 52, z = -55, yaw = 180, name = "MillHouse" },
	{ kind = "hut", x = 84, z = -96, yaw = 180, name = "CottageRight" },
}
M.data = {
	path = PATH,
	branch = BRANCH,
	stream = STREAM,
	pads = PADS,
	view = VIEW,
	houses = HOUSES,
	castle = CASTLE,
	assets = ASSETS,
	tunables = T,
}

-- ------------------------------------------------------------------------------------------------ pure terrain shape
local function clamp(v, a, b)
	return math.max(a, math.min(b, v))
end
local function smooth(a, b, v)
	local t = clamp((v - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end
local function noise(x, z)
	return math.sin(x * 0.045 + 1.3) * math.cos(z * 0.037 + 0.4) * 0.5
		+ math.sin(x * 0.11 + z * 0.09) * 0.25
		+ math.sin(z * 0.07 - x * 0.05 + 2) * 0.25
end
local function segDistance(points, x, z)
	local best = math.huge
	for i = 1, #points - 1 do
		local ax, az, bx, bz = points[i][1], points[i][2], points[i + 1][1], points[i + 1][2]
		local dx, dz = bx - ax, bz - az
		local t = clamp(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0, 1)
		best = math.min(best, math.sqrt((x - ax - t * dx) ^ 2 + (z - az - t * dz) ^ 2))
	end
	return best
end
local function baseHeight(x, z)
	local rise = clamp((-z - 90) / 150, 0, 1)
	local side = clamp((math.abs(x) - 100) / 70, 0, 1)
	local dx, dz = (x - CASTLE.x) / 58, (z - CASTLE.z) / 44
	local hill = 24 * (1 - smooth(0.55, 1, math.sqrt(dx * dx + dz * dz)))
	return rise * rise * 18 + side * side * 20 + hill
end
-- Rolling hills: a ring of ridges towards the box edge (crest about 60 studs inside, lower at the very edge so the cut face
-- stays behind the crest) plus low swells farther from the village. Masked around path, pads, stream, spawn and sight lines.
local function hillAmount(x, z)
	local b = T.box
	local d = math.min(x - b[1], b[4] - x, z - b[3], b[6] - z)
	local ring = smooth(0, 50, d) * (1 - smooth(70, 170, d))
	local swell = 0.5 + 0.5 * math.sin(x * 0.028 + 0.5) * math.sin(z * 0.024 + 1.1)
	local amount = T.hillHeight * ring * (0.7 + 0.3 * math.sin(x * 0.031 - z * 0.027 + 0.8))
		+ 12 * swell * swell
	local gap = math.huge
	for _, pad in PADS do
		gap = math.min(gap, math.sqrt((x - pad.x) ^ 2 + (z - pad.z) ^ 2) - pad.r)
	end
	local core = math.min(segDistance(PATH, x, z), segDistance(BRANCH, x, z), gap + 8)
	local mask = smooth(30, 75, core) * smooth(14, 36, segDistance(STREAM, x, z))
	mask = math.min(mask, smooth(35, 80, math.sqrt((x - SPAWN[1]) ^ 2 + (z - SPAWN[2]) ^ 2)))
	for _, line in VIEW do
		mask = math.min(mask, smooth(14, 45, segDistance(line, x, z)))
	end
	return amount * mask
end
M.hill = hillAmount

-- height of the ground, water level (nil on dry land), path weight 0..1
local function shape(x, z)
	local rise = clamp((-z - 90) / 150, 0, 1)
	local h = baseHeight(x, z) + noise(x, z) * (1.5 + 5 * rise) + hillAmount(x, z)
	for _, pad in PADS do
		local t = 1 - smooth(pad.r, pad.r + 10, math.sqrt((x - pad.x) ^ 2 + (z - pad.z) ^ 2))
		if t > 0 then
			h += (baseHeight(pad.x, pad.z) - h) * t
		end
	end
	local dp = math.min(segDistance(PATH, x, z), segDistance(BRANCH, x, z) + 3)
	local pathT = 1 - smooth(T.pathWidth / 2, T.pathWidth / 2 + 5, dp)
	h += (baseHeight(x, z) - h) * pathT
	local ds = segDistance(STREAM, x, z)
	local level = nil
	local bank = 1 - smooth(T.streamHalf, T.streamHalf + 9, ds)
	if bank > 0 then
		h += (math.min(T.bedDepth, baseHeight(x, z) + T.bedDepth) - h) * bank
		if ds < T.streamHalf + 2 then
			level = T.waterLevel
		end
	end
	return h, level, pathT
end
M.shape = shape

-- ------------------------------------------------------------------------------------------------ guard and helpers
local ctx

-- First line of every mutating entry point: only a local, unpublished place.
local function guard()
	if game.PlaceId ~= 0 then
		error(
			"HumanVillageScene refuses: game.PlaceId is "
				.. tostring(game.PlaceId)
				.. ", not 0. Use a disposable LOCAL unpublished place. Nothing was changed.",
			0
		)
	end
end
M.guard = guard

local function svc(name)
	return game:GetService(name)
end

local function make(class, props, parent)
	local inst = Instance.new(class)
	for key, value in props do
		inst[key] = value
	end
	inst.Parent = parent
	return inst
end

local function part(props, parent)
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		p[key] = value
	end
	p.Parent = parent
	return p
end

local function ghost(props, parent) -- invisible, no collision, no shadow
	props.Transparency = 1
	props.CanCollide = false
	props.CanQuery = false
	props.CanTouch = false
	props.CastShadow = false
	return part(props, parent)
end

local function folder(name)
	return make("Folder", { Name = name }, ctx.model)
end

local function ground(x, z)
	return (shape(x, z))
end

local function world(x, y, z)
	return ctx.origin + Vector3.new(x, y, z)
end

local function fetch(id)
	local ok, result = pcall(function()
		return svc("InsertService"):LoadAsset(id)
	end)
	if not ok or result == nil then
		error("cannot load asset " .. tostring(id) .. ": " .. tostring(result), 0)
	end
	for _, d in result:GetDescendants() do
		if d:IsA("LuaSourceContainer") then
			d:Destroy()
		end
	end
	return result
end

local function template(key)
	local t = ctx.templates[key]
	if t == nil then
		t = fetch(ASSETS[key].id)
		ctx.templates[key] = t
	end
	return t
end

-- Anchors, whitens the vertex-coloured meshes (glass stays), switches collision off. Returns the model.
local function prepare(model)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
			if d:IsA("MeshPart") and d.Material ~= Enum.Material.Glass then
				d.Color = Color3.new(1, 1, 1)
			end
		end
	end
	return model
end

-- Imports look to -Z: yaw is the facing in the convention of the data (front +Z), so half a turn is added.
local function place(key, x, z, yaw, parent, opts)
	opts = opts or {}
	local spec = ASSETS[key]
	local m = prepare(template(key):Clone())
	m.Name = opts.name or key
	m.Parent = parent
	local height = opts.height or spec.height
	if height then
		local _, size = m:GetBoundingBox()
		m:ScaleTo(m:GetScale() * height / size.Y)
	elseif opts.scale then
		m:ScaleTo(m:GetScale() * opts.scale)
	end
	m:PivotTo(CFrame.new(world(x, 0, z)) * CFrame.Angles(0, math.rad((yaw or 0) + 180), 0))
	local cf, size = m:GetBoundingBox()
	local y = (opts.y or ground(x, z)) + (opts.sink or 0)
	m:PivotTo(m:GetPivot() + Vector3.new(0, ctx.origin.Y + y - (cf.Position.Y - size.Y / 2), 0))
	cf, size = m:GetBoundingBox()
	local collide = opts.collide
	if collide == nil then
		collide = spec.collide
	end
	if collide == "box" then
		local f = opts.fit or spec.fit or 0.8
		ghost({ Name = "Collider", Size = size * Vector3.new(f, 1, f), CFrame = cf }, m).CanCollide = true
	elseif collide == "trunk" then
		local d = math.max(1, math.min(size.X, size.Z) * 0.14)
		local h = math.min(size.Y, 12)
		local c = ghost({
			Name = "Collider",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(h, d, d),
			CFrame = CFrame.new(cf.Position.X, cf.Position.Y - size.Y / 2 + h / 2, cf.Position.Z)
				* CFrame.Angles(0, 0, math.pi / 2),
		}, m)
		c.CanCollide = true
	end
	return m, cf, size
end

-- Pieces along a polyline, each as long as the measured module (long horizontal axis).
local function along(key, points, parent, gap)
	local tpl = prepare(template(key):Clone())
	local _, size = tpl:GetBoundingBox()
	tpl:Destroy()
	local length = math.max(size.X, size.Z) + (gap or 0)
	local count = 0
	for i = 1, #points - 1 do
		local a, b =
			Vector3.new(points[i][1], 0, points[i][2]), Vector3.new(points[i + 1][1], 0, points[i + 1][2])
		local steps = math.max(1, math.floor((b - a).Magnitude / length))
		local dir = (b - a).Unit
		-- yaw of the long axis: imports are rotated 180 degrees, the long axis is X when X >= Z
		local yaw = math.deg(math.atan2(-dir.Z, dir.X))
		if size.X < size.Z then
			yaw += 90
		end
		for s = 0, steps - 1 do
			local p = a + dir * ((s + 0.5) * (b - a).Magnitude / steps)
			place(key, p.X, p.Z, yaw - 180, parent, { name = key .. "_" .. i .. "_" .. s })
			count += 1
		end
	end
	return count
end

-- ------------------------------------------------------------------------------------------------ terrain
local function boxCorner()
	local b, o = T.box, ctx.origin
	return Vector3int16.new((o.X + b[1]) / 4, (o.Y + b[2]) / 4, (o.Z + b[3]) / 4)
end

local function boxSize()
	local b = T.box
	return Vector3.new(b[4] - b[1], b[5] - b[2], b[6] - b[3])
end

local function checkBackup()
	local old = svc("ServerStorage"):FindFirstChild(BACKUP)
	local c = boxCorner()
	if old and old:GetAttribute("corner") ~= Vector3.new(c.X, c.Y, c.Z) then
		error(BACKUP .. " belongs to another corner: run clear there first. Nothing was changed.", 0)
	end
	if old and old:GetAttribute("size") ~= boxSize() then
		error(BACKUP .. " belongs to another box size: run clear first. Nothing was changed.", 0)
	end
end

local function terrain()
	local t, b, o = workspace.Terrain, T.box, ctx.origin
	local storage = svc("ServerStorage")
	if not storage:FindFirstChild(BACKUP) then
		local corner = boxCorner()
		local far = Vector3int16.new((o.X + b[4]) / 4 - 1, (o.Y + b[5]) / 4 - 1, (o.Z + b[6]) / 4 - 1)
		local old = t:CopyRegion(Region3int16.new(corner, far))
		old.Name = BACKUP
		old:SetAttribute("corner", Vector3.new(corner.X, corner.Y, corner.Z))
		old:SetAttribute("size", boxSize())
		old.Parent = storage
	end
	local X0, Y0, Z0, X1, Y1, Z1 = b[1], b[2], b[3], b[4], b[5], b[6]
	local ny, nz = (Y1 - Y0) / 4, (Z1 - Z0) / 4
	for bx = X0, X1 - 1, 40 do
		local width = math.min(40, X1 - bx)
		local nx = width / 4
		local mat, solid, liquid, h, level, pathT = {}, {}, {}, {}, {}, {}
		for i = 0, nx + 1 do
			h[i], level[i], pathT[i] = {}, {}, {}
			for k = 0, nz + 1 do
				h[i][k], level[i][k], pathT[i][k] = shape(bx + i * 4 - 2, Z0 + k * 4 - 2)
			end
		end
		for i = 1, nx do
			mat[i], solid[i], liquid[i] = {}, {}, {}
			for j = 1, ny do
				local mj, sj, lj = {}, {}, {}
				local bottom = Y0 + (j - 1) * 4
				for k = 1, nz do
					local top = h[i][k] - 2 -- a full voxel shows its surface half a voxel above its top
					local steep =
						math.max(math.abs(h[i + 1][k] - h[i - 1][k]), math.abs(h[i][k + 1] - h[i][k - 1]))
					local occ = clamp((top - bottom) / 4, 0, 1)
					local wet = level[i][k]
					sj[k] = occ
					if occ <= 0 then
						mj[k] = Enum.Material.Air
					elseif wet and top + 2 < wet + 0.6 then
						mj[k] = Enum.Material.Sand
					elseif steep > 11 or top - bottom > 8 then
						mj[k] = Enum.Material.Concrete
					elseif pathT[i][k] > 0.55 and top - bottom <= 4 then
						mj[k] = Enum.Material.Ground
					else
						mj[k] = Enum.Material.Grass
					end
					lj[k] = if wet and occ < 1 then clamp((wet - bottom) / 4, 0, 1) else 0
				end
				mat[i][j], solid[i][j], liquid[i][j] = mj, sj, lj
			end
		end
		t:WriteVoxelChannels(
			Region3.new(o + Vector3.new(bx, Y0, Z0), o + Vector3.new(bx + width, Y1, Z1)),
			4,
			{ SolidMaterial = mat, SolidOccupancy = solid, LiquidOccupancy = liquid }
		)
		task.wait()
	end
end

-- ------------------------------------------------------------------------------------------------ placeholders
local function person(name, x, z, yaw, colours, parent)
	local m = make("Model", { Name = name }, parent)
	local y = ground(x, z)
	local base = CFrame.new(world(x, y, z)) * CFrame.Angles(0, math.rad(yaw), 0)
	local function box(n, size, at, colour)
		part({ Name = n, Size = size, CFrame = base * CFrame.new(at), Color = colour, CanCollide = false }, m)
	end
	box("LegL", Vector3.new(0.9, 2.2, 1), Vector3.new(-0.5, 1.1, 0), colours[3])
	box("LegR", Vector3.new(0.9, 2.2, 1), Vector3.new(0.5, 1.1, 0), colours[3])
	box("Torso", Vector3.new(2, 2.2, 1), Vector3.new(0, 3.3, 0), colours[1])
	box("ArmL", Vector3.new(0.8, 2.1, 0.8), Vector3.new(-1.4, 3.3, 0), colours[1])
	box("ArmR", Vector3.new(0.8, 2.1, 0.8), Vector3.new(1.4, 3.3, 0), colours[1])
	box("Head", Vector3.new(1.6, 1.6, 1.6), Vector3.new(0, 5.2, 0), Color3.fromRGB(226, 178, 140))
	box("Hat", Vector3.new(2.4, 0.4, 2.4), Vector3.new(0, 6.1, 0), colours[2])
	m:SetAttribute("Placeholder", true)
	return m
end

local function signpost(x, z, parent)
	local m = make("Model", { Name = "Signpost" }, parent)
	local y = ground(x, z)
	local wood = Color3.fromRGB(104, 66, 38)
	part({
		Name = "Post",
		Size = Vector3.new(1.8, 24, 1.8),
		CFrame = CFrame.new(world(x, y + 12, z)),
		Color = wood,
		Material = Enum.Material.Wood,
	}, m)
	part({
		Name = "Beam",
		Size = Vector3.new(11, 1.3, 1.3),
		CFrame = CFrame.new(world(x + 5.5, y + 23, z)),
		Color = wood,
		Material = Enum.Material.Wood,
	}, m)
	part({
		Name = "Foot",
		Size = Vector3.new(5, 3, 5),
		CFrame = CFrame.new(world(x, y + 1.5, z)),
		Color = Color3.fromRGB(128, 126, 130),
		Material = Enum.Material.Cobblestone,
	}, m)
	m:SetAttribute("Placeholder", true)
	local banner = place("banner", x + 6, z, 0, m, { y = y + 11.5 + 0.3, collide = false })
	return m, banner
end

local function bridge(parent)
	local b = T.bridge
	local m = make("Model", { Name = "Bridge" }, parent)
	local a = Vector3.new(b.from[1], 0, b.from[2])
	local c = Vector3.new(b.to[1], 0, b.to[2])
	local ya, yc = ground(a.X, a.Z), ground(c.X, c.Z)
	local wood, dark = Color3.fromRGB(150, 98, 54), Color3.fromRGB(104, 66, 38)
	local function at(t)
		local p = a:Lerp(c, t)
		local y = ya + (yc - ya) * t + b.rise * (1 - (2 * t - 1) ^ 2) + 2.2
		return Vector3.new(p.X, y, p.Z)
	end
	local side = (c - a).Unit:Cross(Vector3.yAxis) * (b.width / 2 - 0.4)
	for i = 0, b.segments - 1 do
		local p0, p1 = at(i / b.segments), at((i + 1) / b.segments)
		local mid, len = (p0 + p1) / 2, (p1 - p0).Magnitude
		local look = CFrame.lookAt(world(mid.X, mid.Y, mid.Z), world(p1.X, p1.Y, p1.Z))
		part({
			Name = "Deck",
			Size = Vector3.new(b.width, 0.8, len + 0.2),
			CFrame = look,
			Color = wood,
			Material = Enum.Material.WoodPlanks,
		}, m)
		for _, s in { -1, 1 } do
			local off = side * s
			part({
				Name = "Rail",
				Size = Vector3.new(0.7, 0.7, len + 0.2),
				CFrame = look * CFrame.new(off.X, 3, 0),
				Color = dark,
				Material = Enum.Material.Wood,
				CanCollide = false,
			}, m)
			part({
				Name = "RailLow",
				Size = Vector3.new(0.5, 0.5, len + 0.2),
				CFrame = look * CFrame.new(off.X, 1.8, 0),
				Color = dark,
				Material = Enum.Material.Wood,
				CanCollide = false,
			}, m)
			part({
				Name = "Post",
				Size = Vector3.new(0.9, 3.6, 0.9),
				CFrame = look * CFrame.new(off.X, 1.6, len / 2),
				Color = dark,
				Material = Enum.Material.Wood,
			}, m)
		end
		part({
			Name = "Beam",
			Size = Vector3.new(b.width - 1, 0.7, len),
			CFrame = look * CFrame.new(0, -0.8, 0),
			Color = dark,
			Material = Enum.Material.Wood,
			CanCollide = false,
		}, m)
	end
	for _, t in { 0, 1 } do
		local p = at(t)
		local dirOut = (c - a).Unit * (if t == 0 then -1 else 1)
		local foot = p + dirOut * 2
		part({
			Name = "Abutment",
			Size = Vector3.new(b.width + 2, 5, 5),
			CFrame = CFrame.lookAt(
				world(foot.X, p.Y - 2.4, foot.Z),
				world(foot.X + dirOut.X, p.Y - 2.4, foot.Z + dirOut.Z)
			),
			Color = Color3.fromRGB(130, 128, 134),
			Material = Enum.Material.Cobblestone,
		}, m)
	end
	m:SetAttribute("Placeholder", true)
	return m
end

local function wheat(parent)
	local w = T.wheat
	local rng = ctx.rng
	local count = 0
	local gold, ear = Color3.fromRGB(212, 156, 40), Color3.fromRGB(246, 200, 62)
	local function loose(props)
		props.Material = Enum.Material.SmoothPlastic
		props.CanCollide = false
		props.CanQuery = false
		props.CastShadow = false
		return part(props, parent)
	end
	local x = w.x0
	while x <= w.x1 do
		local z = w.z0
		while z <= w.z1 do
			local px, pz = x + rng:NextNumber(-0.6, 0.6), z + rng:NextNumber(-0.6, 0.6)
			-- the oak trunk and the fence line stay free of stalks
			local clear = (px - T.oak.x) ^ 2 + (pz - T.oak.z) ^ 2 > T.oak.trunkClear ^ 2
			if clear and count < w.maxStalks then
				local base = CFrame.new(world(px, ground(px, pz), pz))
					* CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)
					* CFrame.Angles(rng:NextNumber(-0.12, 0.12), 0, rng:NextNumber(-0.12, 0.12))
				local tall = w.height * rng:NextNumber(0.85, 1.1)
				loose({
					Name = "Stalk",
					Size = Vector3.new(0.2, tall - 1, 0.2),
					CFrame = base * CFrame.new(0, (tall - 1) / 2 - 0.3, 0),
					Color = gold,
				})
				loose({
					Name = "Ear",
					Size = Vector3.new(0.55, 1.5, 0.55),
					CFrame = base * CFrame.new(0, tall - 1.3, 0),
					Color = ear,
				})
				count += 1
			end
			z += w.spacing
		end
		x += w.spacing
	end
	return count
end

-- ------------------------------------------------------------------------------------------------ water
local function beam(props, a, b, parent)
	local base = {
		Attachment0 = a,
		Attachment1 = b,
		FaceCamera = false,
		Segments = 12,
		LightInfluence = 0.6,
		LightEmission = 0.15,
	}
	for key, value in props do
		base[key] = value
	end
	return make("Beam", base, parent)
end

-- A falling sheet of water from lip to foot (world positions).
local function waterfall(name, lip, foot, width, parent)
	local holder = ghost({ Name = name, Size = Vector3.one, CFrame = CFrame.new(lip) }, parent)
	local out = Vector3.new(foot.X - lip.X, 0, foot.Z - lip.Z)
	out = if out.Magnitude > 0.1 then out.Unit else Vector3.zAxis
	local side = out:Cross(Vector3.yAxis)
	local function pair(shift)
		local a, b = make("Attachment", {}, holder), make("Attachment", {}, holder)
		a.WorldCFrame = CFrame.fromMatrix(lip + side * shift, out, side, out:Cross(side))
		b.WorldCFrame =
			CFrame.fromMatrix(foot + side * shift, -Vector3.yAxis, side, (-Vector3.yAxis):Cross(side))
		return a, b
	end
	local a, b = pair(0)
	beam({
		Width0 = width,
		Width1 = width * 1.1,
		CurveSize0 = 1.5,
		CurveSize1 = (lip.Y - foot.Y) * 0.5,
		Color = ColorSequence.new(Color3.fromRGB(118, 190, 232), Color3.fromRGB(74, 152, 214)),
		Transparency = NumberSequence.new(0.15),
	}, a, b, holder)
	for _ = 1, math.max(1, math.floor(width / 2.4)) do
		local sa, sb = pair(ctx.rng:NextNumber(-width / 2 + 0.6, width / 2 - 0.6))
		beam({
			Width0 = 0.6,
			Width1 = 0.9,
			CurveSize0 = 1.5,
			CurveSize1 = (lip.Y - foot.Y) * 0.5,
			Color = ColorSequence.new(Color3.fromRGB(214, 238, 250)),
			Transparency = NumberSequence.new(ctx.rng:NextNumber(0.2, 0.5)),
		}, sa, sb, holder)
	end
	local spray = ghost({
		Name = "Spray",
		Size = Vector3.new(width, 1, 3),
		CFrame = CFrame.new(foot + Vector3.new(0, 0.6, 0)),
	}, parent)
	make("ParticleEmitter", {
		Name = "Foam",
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(244, 251, 255)),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 2.6) }),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.3),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Lifetime = NumberRange.new(0.8, 1.5),
		Rate = 4 * width,
		Speed = NumberRange.new(1.5, 3.5),
		SpreadAngle = Vector2.new(50, 50),
		EmissionDirection = Enum.NormalId.Top,
		LightInfluence = 0.7,
	}, spray)
end

-- ------------------------------------------------------------------------------------------------ houses and waterwheel
local function mounted(name, file)
	local tools = svc("ServerStorage"):FindFirstChild("_VR_Tools")
	local module = tools and tools:FindFirstChild(name)
	if module == nil then
		error("mount tools/studio/" .. file .. " as ServerStorage._VR_Tools." .. name, 0)
	end
	return (require :: any)(module)
end

local function houses(parent)
	local C = mounted("CrownSwap", "vr_crownswap.luau")
	if C.readModule == nil or C.assemble == nil then
		error("ServerStorage._VR_Tools.CrownSwap is an old copy: mount the current vr_crownswap.luau", 0)
	end
	local L = { data = mounted("CrownHouseData", "crown_house_data.luau"), eaves = 2.2 }
	local modules, loaded = {}, {}
	local function drop()
		for _, m in loaded do
			m:Destroy()
		end
	end
	local ok, message = pcall(function()
		for _, house in HOUSES do
			local data = L.data.houses[house.kind]
			if data == nil then
				error("no house kind " .. house.kind, 0)
			end
			for _, placement in data.placements do
				local asset = L.data.modules[placement.module].asset
				if modules[asset] == nil then
					local source = fetch(C.assets[asset].id)
					table.insert(loaded, source)
					modules[asset] = C.readModule(asset, source)
				end
			end
		end
		for _, house in HOUSES do
			local at = CFrame.new(world(house.x, ground(house.x, house.z), house.z))
				* CFrame.Angles(0, math.rad(house.yaw), 0)
			local model = C.assemble(L, modules, { kind = house.kind, frame = at })
			model.Name = house.name
			model.Parent = parent
		end
	end)
	drop()
	if not ok then
		error(message, 0)
	end
end

local function near(size, want)
	local s = { size.X, size.Y, size.Z }
	table.sort(s)
	local w = table.clone(want)
	table.sort(w)
	for i = 1, 3 do
		if math.abs(s[i] - w[i]) > math.max(T.wheelTolerance, w[i] * 0.1) then
			return false
		end
	end
	return true
end

-- Keeps only wheel, headrace flume and tail race of the willowmill upload; the wheel is found by its size.
local function waterwheel(parent)
	local x, z = T.wheel.x, T.wheel.z
	local source = fetch(M.waterwheelId)
	local wheels, flumes, tails = {}, {}, {}
	for _, p in source:GetDescendants() do
		if p:IsA("MeshPart") then
			if near(p.Size, T.wheelSize) then
				table.insert(wheels, p)
			elseif near(p.Size, { 8, 21, 26 }) then
				table.insert(flumes, p)
			elseif near(p.Size, { 4, 9, 32 }) then
				table.insert(tails, p)
			end
		end
	end
	if #wheels == 0 then
		local names = {}
		for _, p in source:GetDescendants() do
			if p:IsA("MeshPart") then
				table.insert(names, p.Name .. " " .. tostring(p.Size))
			end
		end
		source:Destroy()
		error(
			"waterwheel not found by size in asset "
				.. M.waterwheelId
				.. "; meshes: "
				.. table.concat(names, "; "),
			0
		)
	end
	local main = wheels[1]
	local centre = world(x, T.waterLevel + 4.2, z)
	local turn = CFrame.Angles(0, math.rad(T.wheel.yaw), 0)
	local frame = CFrame.new(centre) * turn * CFrame.Angles(0, math.pi, 0) -- axis along X, half turn like every import
	local m = make("Model", { Name = "Waterwheel" }, parent)
	local function copy(p, kind)
		local c = p:Clone()
		c:ClearAllChildren()
		c.Color = Color3.new(1, 1, 1)
		c.CFrame = frame * main.CFrame:ToObjectSpace(p.CFrame)
		c.Anchored = kind == "static"
		c.CanCollide = kind == "static"
		c.CanTouch = false
		c.Name = kind .. "_" .. p.Name
		c.Parent = m
		return c
	end
	local axle = ghost({ Name = "Axle", Size = Vector3.one, CFrame = frame }, m)
	local spin = copy(main, "wheel")
	for i = 2, #wheels do
		local c = copy(wheels[i], "wheel")
		make("WeldConstraint", { Part0 = spin, Part1 = c }, c)
	end
	for _, p in flumes do
		copy(p, "static")
	end
	for _, p in tails do
		copy(p, "static")
	end
	local a0 = make("Attachment", {}, axle)
	local a1 = make("Attachment", {}, spin)
	a1.CFrame = spin.CFrame:ToObjectSpace(frame)
	make("HingeConstraint", {
		Attachment0 = a0,
		Attachment1 = a1,
		ActuatorType = Enum.ActuatorType.Motor,
		AngularVelocity = T.wheelSpeed,
		MotorMaxTorque = 1e6,
	}, axle)
	source:Destroy()
	local lip = centre + turn:VectorToWorldSpace(Vector3.new(0, 8.4, 3))
	waterfall("FlumeFall", lip, centre + turn:VectorToWorldSpace(Vector3.new(0, 0.6, 3)), 3, parent)
	m:SetAttribute(
		"Warnings",
		string.format("wheel %d, flume %d, tail race %d meshes", #wheels, #flumes, #tails)
	)
	return m
end

-- ------------------------------------------------------------------------------------------------ castle
local function stack(keys, x, z, parent)
	local y = ground(x, z)
	for _, key in keys do
		local _, cf, size = place(key, x, z, 0, parent, { y = y, collide = false })
		y = cf.Position.Y + size.Y / 2 - ctx.origin.Y
	end
	return y
end

local function castle(parent)
	local f = make("Folder", { Name = "Castle" }, parent)
	local cx, cz = CASTLE.x, CASTLE.z
	for _, dx in { -26, 26 } do
		for _, dz in { -14, 14 } do
			local top = stack({ "towerBase", "towerMid", "towerCrown", "towerRoof" }, cx + dx, cz + dz, f)
			place("banner", cx + dx, cz + dz, 0, f, { y = top, height = 14, collide = false })
		end
	end
	along("wall", { { cx - 26, cz + 14 }, { cx - 8, cz + 14 } }, f)
	along("wall", { { cx + 8, cz + 14 }, { cx + 26, cz + 14 } }, f)
	place("gate", cx, cz + 14, 0, f)
	along("wall", { { cx - 26, cz - 14 }, { cx + 26, cz - 14 } }, f)
	return f
end

-- ------------------------------------------------------------------------------------------------ scatter
local function free(x, z, margin)
	margin = margin or 0
	if
		segDistance(PATH, x, z) < T.pathWidth / 2 + 3 + margin
		or segDistance(BRANCH, x, z) < T.pathWidth / 2 + 3 + margin
	then
		return false
	end
	if segDistance(STREAM, x, z) < T.streamHalf + 3 + margin then
		return false
	end
	for _, pad in PADS do
		if (x - pad.x) ^ 2 + (z - pad.z) ^ 2 < (pad.r + 4 + margin) ^ 2 then
			return false
		end
	end
	local w = T.wheat
	return not (x > w.x0 - 6 and x < w.x1 + 6 and z > w.z0 - 6 and z < w.z1 + 6)
end

local function inView(x, z, radius)
	for _, line in VIEW do
		if segDistance(line, x, z) < radius then
			return true
		end
	end
	return false
end

local function scatter()
	local rng = ctx.rng
	local f = folder("Nature")
	local n = 0
	local function random(zmin, zmax, xmax)
		return rng:NextNumber(-xmax, xmax), rng:NextNumber(zmin, zmax)
	end
	local tries = 0
	local function spread(count, key, zmin, zmax, xmax, margin, opts)
		local done = 0
		while done < count and tries < 20000 do
			tries += 1
			local x, z = random(zmin, zmax, xmax)
			if
				free(x, z, margin)
				and (not opts.dry or shape(x, z) > 0.5)
				and not (opts.view and inView(x, z, opts.view))
			then
				local o = {
					height = opts.h and rng:NextNumber(opts.h[1], opts.h[2]) or nil,
					scale = opts.s and rng:NextNumber(opts.s[1], opts.s[2]) or nil,
					collide = opts.collide,
				}
				place(key, x, z, rng:NextNumber(0, 360), f, o)
				done += 1
				n += 1
			end
		end
	end
	spread(T.pines, "spruceLarge", -250, -60, 165, 6, { h = { 26, 44 }, dry = true, view = 14 })
	spread(T.pines // 2, "spruce", -230, -90, 165, 6, { h = { 18, 30 }, collide = false })
	spread(T.oaks, "oakA", -150, -20, 150, 10, { h = { 22, 34 }, view = 16 })
	spread(T.tufts, "grass", -150, 60, 150, 0, { s = { 1.2, 2.2 }, collide = false })
	spread(T.flowers, "daisy", -110, 50, 100, 0, { s = { 1.2, 1.8 }, collide = false })
	-- pines on the hills around the village, never in the sight lines or on the sunny meadow
	local b = T.box
	local pines = 0
	for _ = 1, 9000 do
		if pines >= T.hillPines then
			break
		end
		local x = rng:NextNumber(b[1] + 14, b[4] - 14)
		local z = rng:NextNumber(b[3] + 14, 50)
		if hillAmount(x, z) > 7 and free(x, z, 4) and not inView(x, z, 16) then
			local big = rng:NextNumber() < 0.65
			place(
				if big then "spruceLarge" else "spruceSmall",
				x,
				z,
				rng:NextNumber(0, 360),
				f,
				{ height = rng:NextNumber(26, 46), collide = if big then nil else false }
			)
			pines += 1
			n += 1
		end
	end
	-- small boulders on the stream banks only, none in the sight lines to mill and bridge, none at the pads
	local span = { T.bridge.from, T.bridge.to }
	local rocks = 0
	for _ = 1, T.rocks * 12 do
		if rocks >= T.rocks then
			break
		end
		local p = STREAM[rng:NextInteger(1, #STREAM - 1)]
		local x = p[1] + rng:NextNumber(-1, 1) * (T.streamHalf + 8)
		local z = p[2] + rng:NextNumber(-10, 10)
		local ds = segDistance(STREAM, x, z)
		local clearOfPads = true
		for _, pad in PADS do
			clearOfPads = clearOfPads and (x - pad.x) ^ 2 + (z - pad.z) ^ 2 > (pad.r + 3) ^ 2
		end
		if
			ds > T.streamHalf + 0.5
			and ds < T.streamHalf + 5
			and clearOfPads
			and segDistance(PATH, x, z) > T.pathWidth / 2 + 2
			and segDistance(span, x, z) > 14
			and not inView(x, z, 10)
		then
			place(
				rng:NextNumber() < 0.5 and "boulder" or "rockGroup",
				x,
				z,
				rng:NextNumber(0, 360),
				f,
				{ scale = rng:NextNumber(T.rockScale[1], T.rockScale[2]) }
			)
			rocks += 1
			n += 1
		end
	end
	-- flowers, grass, bushes, barrels and hay close to every house
	for _, house in HOUSES do
		for i = 1, 9 do
			local a = rng:NextNumber(0, 6.28)
			local r = rng:NextNumber(12, 18)
			local x, z = house.x + math.cos(a) * r, house.z + math.sin(a) * r
			if
				segDistance(PATH, x, z) > T.pathWidth / 2 + 2
				and segDistance(BRANCH, x, z) > T.pathWidth / 2 + 2
				and segDistance(STREAM, x, z) > T.streamHalf + 3
			then
				local key = ({ "daisy", "flowerWhite", "tallGrass", "bushFlowering" })[i % 4 + 1]
				place(
					key,
					x,
					z,
					rng:NextNumber(0, 360),
					f,
					{ scale = rng:NextNumber(1.2, 1.8), collide = false }
				)
				n += 1
			end
		end
	end
	return n
end

-- ------------------------------------------------------------------------------------------------ scene
local function clouds(parent)
	local f = make("Folder", { Name = "BlockClouds" }, parent)
	for _ = 1, T.clouds do
		local x, y, z =
			ctx.rng:NextNumber(-260, 260), ctx.rng:NextNumber(150, 190), ctx.rng:NextNumber(-420, -240)
		for i = 1, 4 do
			part({
				Name = "Cloud",
				Size = Vector3.new(
					ctx.rng:NextNumber(30, 60),
					ctx.rng:NextNumber(8, 14),
					ctx.rng:NextNumber(18, 30)
				),
				CFrame = CFrame.new(world(x + i * 14, y + (i % 2) * 5, z)),
				Color = Color3.new(1, 1, 1),
				Material = Enum.Material.SmoothPlastic,
				Transparency = 0.1,
				CanCollide = false,
				CanQuery = false,
				CanTouch = false,
				CastShadow = false,
			}, f)
		end
	end
end

local function removeScene()
	local old = workspace:FindFirstChild(SCENE)
	if old then
		old:Destroy()
	end
	return old ~= nil
end

function M.build(origin)
	guard()
	origin = origin or Vector3.zero
	assert(
		origin.X % 4 == 0 and origin.Y % 4 == 0 and origin.Z % 4 == 0,
		"the origin must lie on the 4 stud grid"
	)
	local saved = ctx
	ctx = { origin = origin }
	checkBackup()
	removeScene()
	ctx = {
		origin = origin,
		rng = Random.new(T.seed),
		templates = {},
		model = make("Model", { Name = SCENE }, nil),
	}
	local model = ctx.model
	local ok, message = pcall(function()
		terrain()
		model.Parent = workspace
		local props = folder("Props")
		houses(folder("Houses"))
		local wheelModel = waterwheel(folder("Mill"))
		local n = scatter()
		local stalks = wheat(folder("WheatField"))
		along("fence", { { -9, 22 }, { -9, -22 } }, folder("Fences"))
		place("oakAncient", T.oak.x, T.oak.z, 0, props, { height = T.oak.height })
		signpost(-8, -32, props)
		place("handcart", 14, -58, 25, props)
		place("hayBales", 14, -58, 25, props, { y = ground(14, -58) + 2.6, scale = 0.7, collide = false })
		place("hayBales", -14, -45, 70, props)
		place("hayBales", 62, -42, 20, props, { scale = 0.8 })
		for _, at in { { -17, -31 }, { -52, -70 }, { 68, -44 }, { 74, -47 }, { 84, -80 }, { -20, -108 } } do
			place("barrel", at[1], at[2], (at[1] * 7 + at[2] * 3) % 360, props)
		end
		for _, at in
			{
				{ -12, -56 },
				{ 12, -96 },
				{ -3, -42 },
				{ 56, -38 },
				{ -50, -76 },
				{ 14, -128 },
				{ 6, -22 },
				{ 74, -80 },
			}
		do
			place("lantern", at[1], at[2], 0, props)
		end
		for i, s in { { -16, -98 }, { -8, -104 }, { 58, -128 }, { -48, -130 }, { 66, -120 } } do
			place("sheep", s[1], s[2], 40 * i, props)
		end
		bridge(folder("BridgeGroup"))
		place("banner", 44, -44.4, 0, props, { y = ground(44, -44.4) + 5, height = 12, collide = false })
		person(
			"Farmer",
			-2,
			-14,
			200,
			{ Color3.fromRGB(110, 78, 52), Color3.fromRGB(216, 184, 96), Color3.fromRGB(76, 60, 44) },
			props
		)
		person(
			"Villager",
			12,
			-48,
			90,
			{ Color3.fromRGB(60, 90, 160), Color3.fromRGB(240, 236, 224), Color3.fromRGB(150, 70, 60) },
			props
		)
		castle(folder("FarCastle"))
		local falls = folder("Water")
		for _, f in { { 46, -214, 7 }, { -6, -214, 5 } } do
			waterfall(
				"CastleFall",
				world(f[1], ground(f[1], f[2]) + 2, f[2]),
				world(f[1], ground(f[1], f[2]) - 14, f[2] + 8),
				f[3],
				falls
			)
		end
		clouds(folder("Sky"))
		make("SpawnLocation", {
			Name = "Spawn",
			Size = Vector3.new(6, 1, 6),
			CFrame = CFrame.new(world(0, 0.6, 30)),
			Anchored = true,
			Transparency = 1,
			CanCollide = false,
			Neutral = true,
			Duration = 0,
		}, model)
		model:SetAttribute(
			"Result",
			string.format("%d scatter, %d wheat stalks, %s", n, stalks, wheelModel:GetAttribute("Warnings"))
		)
	end)
	ctx.templates = ctx.templates or {}
	for _, t in ctx.templates do
		t:Destroy()
	end
	local result = model:GetAttribute("Result")
	if not ok then
		ctx = saved
		error("build failed (terrain stays backed up, run clear to restore): " .. tostring(message), 0)
	end
	ctx = saved
	return "built: " .. tostring(result) .. ", " .. #model:GetDescendants() .. " instances"
end

function M.clear()
	guard()
	local had = removeScene()
	local old = svc("ServerStorage"):FindFirstChild(BACKUP)
	if old then
		local c = old:GetAttribute("corner")
		workspace.Terrain:PasteRegion(old, Vector3int16.new(c.X, c.Y, c.Z), true)
		old:Destroy()
	end
	return if had or old then "cleared" else "nothing to clear"
end
M.remove = M.clear

-- ------------------------------------------------------------------------------------------------ mood and camera
local function makeLook()
	local LOOK = {
		Lighting = {
			ClockTime = 14.2,
			GeographicLatitude = 40,
			Brightness = 3,
			Ambient = Color3.fromRGB(140, 150, 160),
			OutdoorAmbient = Color3.fromRGB(170, 176, 186),
			ColorShift_Top = Color3.fromRGB(255, 236, 204),
			ExposureCompensation = 0.1,
			GlobalShadows = true,
		},
		Terrain = {
			WaterColor = Color3.fromRGB(48, 136, 196),
			WaterTransparency = 0.55,
			WaterReflectance = 0.4,
			WaterWaveSize = 0.15,
			WaterWaveSpeed = 8,
		},
		Effects = {
			{
				"Atmosphere",
				{
					Density = 0.18,
					Offset = 0.1,
					Color = Color3.fromRGB(190, 214, 240),
					Decay = Color3.fromRGB(240, 230, 210),
					Glare = 0.3,
					Haze = 0.8,
				},
			},
			{
				"ColorCorrectionEffect",
				{
					Brightness = 0.02,
					Contrast = 0.1,
					Saturation = 0.18,
					TintColor = Color3.fromRGB(255, 250, 240),
				},
			},
			{ "BloomEffect", { Intensity = 0.3, Size = 24, Threshold = 1.6 } },
			{ "SunRaysEffect", { Intensity = 0.08, Spread = 0.8 } },
		},
		Colors = {
			{ Enum.Material.Grass, Color3.fromRGB(104, 168, 60) },
			{ Enum.Material.Ground, Color3.fromRGB(150, 108, 72) },
			{ Enum.Material.Concrete, Color3.fromRGB(122, 122, 128) },
			{ Enum.Material.Sand, Color3.fromRGB(186, 170, 136) },
		},
	}
	return LOOK
end

function M.mood()
	guard()
	local LOOK = makeLook()
	local storage, lighting, t = svc("ServerStorage"), svc("Lighting"), workspace.Terrain
	if storage:FindFirstChild(MOOD) then
		M.unmood()
	end
	local old = make("Folder", { Name = MOOD }, storage)
	local saved = make("Configuration", { Name = "Values" }, old)
	for key, value in LOOK.Lighting do
		saved:SetAttribute("L_" .. key, lighting[key])
		lighting[key] = value
	end
	for key, value in LOOK.Terrain do
		saved:SetAttribute("T_" .. key, t[key])
		t[key] = value
	end
	for _, entry in LOOK.Colors do
		saved:SetAttribute("C_" .. entry[1].Name, t:GetMaterialColor(entry[1]))
		t:SetMaterialColor(entry[1], entry[2])
	end
	for _, entry in LOOK.Effects do
		for _, child in lighting:GetChildren() do
			if child.ClassName == entry[1] then
				child.Parent = old
			end
		end
		make(entry[1], entry[2], lighting):SetAttribute(TAG, true)
	end
	for _, child in t:GetChildren() do
		if child:IsA("Clouds") then
			child.Parent = old
		end
	end
	make("Clouds", { Cover = 0.35, Density = 0.45, Color = Color3.new(1, 1, 1) }, t):SetAttribute(TAG, true)
	return "mood set"
end

function M.unmood()
	guard()
	local lighting, t = svc("Lighting"), workspace.Terrain
	local old = svc("ServerStorage"):FindFirstChild(MOOD)
	if not old then
		return "no mood to undo"
	end
	for _, home in { lighting, t } do
		for _, child in home:GetChildren() do
			if child:GetAttribute(TAG) then
				child:Destroy()
			end
		end
	end
	for key, value in old.Values:GetAttributes() do
		local kind, name = key:match("^(%u)_(.+)$")
		if kind == "L" then
			lighting[name] = value
		elseif kind == "T" then
			t[name] = value
		else
			t:SetMaterialColor(Enum.Material[name], value)
		end
	end
	for _, child in old:GetChildren() do
		if child.Name ~= "Values" then
			child.Parent = if child:IsA("Clouds") then t else lighting
		end
	end
	old:Destroy()
	return "mood undone"
end

function M.camera(origin)
	guard()
	origin = origin or Vector3.zero
	local c, cam = T.camera, workspace.CurrentCamera
	cam.FieldOfView = c.fov
	cam.CFrame = CFrame.lookAt(
		origin + Vector3.new(c.eye[1], c.eye[2], c.eye[3]),
		origin + Vector3.new(c.look[1], c.look[2], c.look[3])
	)
	return "camera set"
end

return M
