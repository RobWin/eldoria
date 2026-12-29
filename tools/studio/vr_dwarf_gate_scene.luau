--!nocheck
-- Dwarf mountain gate scene (VR test): the in-game look of the ironpeak "scene-target-gate" design, built in Edit mode at
-- X=3000, Z=0 as one Model Workspace.DwarfGateScene. Everything anchored. Run in the command bar of the saved test place:
--   local T = loadstring(<this file>)() ; print(T.build()) ; T.mood() ; T.shot()      -- later: T.unmood() ; T.remove()
-- Kit pieces come from ServerStorage.VR_ToyDwarfLib (bundle 1), statue and rock walls are searched by name in
-- Workspace.ToyDwarfLandscape (bundle 2, no manifest), everything else is Parts. Missing pieces fall back to Parts and are
-- listed in the build report. Terrain (snow ground, river) lives only in REGION (4 stud grid); remove() clears exactly that
-- box, and only with proof of ownership: the marker ServerStorage.DwarfGateTerrainMarker (set before the first fill) or the
-- legacy model Workspace.DwarfGateScene. build() refuses, without any fill, when the box holds terrain and neither exists.
local M = {}

local ServerStorage = game:GetService("ServerStorage")
local Lighting = game:GetService("Lighting")
local InsertService = game:GetService("InsertService")

local SCENE, LIB, BACKUP, TAG = "DwarfGateScene", "VR_ToyDwarfLib", "DwarfGateMoodBackup", "DwarfGateMood"
local MARKER, CAMERA_BACKUP = "DwarfGateTerrainMarker", "DwarfGateCameraBackup"
local OX = 3000
local PINES = { 116196814404331, 93009795501826, 110407609743758 }
local REGION = { x0 = OX - 240, x1 = OX + 240, y0 = -16, y1 = 48, z0 = -280, z1 = 92 }

local STONE = Color3.fromRGB(138, 140, 158)
local STONE_D = Color3.fromRGB(106, 108, 128)
local STONE_L = Color3.fromRGB(160, 162, 178)
local SNOW = Color3.fromRGB(240, 245, 252)
local GOLD = Color3.fromRGB(240, 178, 60)
local NAVY = Color3.fromRGB(32, 50, 112)
local WOOD = Color3.fromRGB(142, 92, 52)
local WOOD_D = Color3.fromRGB(94, 60, 34)
local WARM = Color3.fromRGB(255, 190, 90)

local S: any = nil -- state of the running build

local seed = 20261229
local function rnd(a: number, b: number): number
	seed = (seed * 1103515245 + 12345) % 2147483648
	return a + (b - a) * (seed / 2147483648)
end

local function new(class: string, props: any, parent: any): any
	local inst = Instance.new(class)
	for key, value in props do
		inst[key] = value
	end
	inst.Parent = parent
	return inst
end

-- Block in scene coordinates (x, z relative to the origin), centre based, optional yaw/roll in radians.
local function box(parent, name, cx, cy, cz, sx, sy, sz, color, material, yaw, roll): any
	local cf = CFrame.new(OX + cx, cy, cz) * CFrame.Angles(0, yaw or 0, roll or 0)
	return new("Part", {
		Name = name,
		Anchored = true,
		Size = Vector3.new(sx, sy, sz),
		CFrame = cf,
		Color = color,
		Material = material or Enum.Material.Concrete,
	}, parent)
end

local function glowPart(parent, name, cx, cy, cz, sx, sy, sz, color, yaw, roll): any
	local p = box(parent, name, cx, cy, cz, sx, sy, sz, color, Enum.Material.Neon, yaw, roll)
	p.CastShadow = false
	p.CanCollide = false
	return p
end

local function light(parent, color, range, brightness)
	return new(
		"PointLight",
		{ Color = color, Range = range, Brightness = brightness, Shadows = false },
		parent
	)
end

local function fallback(name: string)
	S.fallbacks[name] = (S.fallbacks[name] or 0) + 1
end

local function anchorAll(inst: any)
	for _, d in inst:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			if d:IsA("MeshPart") then
				d.Color = Color3.new(1, 1, 1)
			end
		end
	end
	if inst:IsA("BasePart") then
		inst.Anchored = true
	end
end

-- Puts a model with its bottom centre at (x, y, z); optional uniform scale first.
local function seat(model: any, x: number, y: number, z: number, yaw: number?, scale: number?)
	if scale and scale ~= 1 then
		pcall(function()
			model:ScaleTo(scale)
		end)
	end
	if yaw and yaw ~= 0 then
		model:PivotTo(model:GetPivot() * CFrame.Angles(0, yaw, 0))
	end
	local cf, size = model:GetBoundingBox()
	model:PivotTo(model:GetPivot() + Vector3.new(OX + x - cf.X, y - (cf.Y - size.Y / 2), z - cf.Z))
end

-- ---------------------------------------------------------------------------------------------- sources

local function lib()
	return ServerStorage:FindFirstChild(LIB)
end

-- A kit module placed with its pivot (floor centre) at (x, y, z). Part fallback when the module is missing.
local function kit(name: string, x, y, z, yaw, scale, parent, fb)
	local source = lib() and lib():FindFirstChild(name)
	if source then
		local made
		local ok, err = pcall(function()
			local m = source:Clone()
			made = m
			m.Parent = parent
			anchorAll(m)
			if scale and scale ~= 1 then
				m:ScaleTo(scale)
			end
			m:PivotTo(CFrame.new(OX + x, y, z) * CFrame.Angles(0, yaw or 0, 0))
		end)
		if ok then
			return true
		end
		if made then
			made:Destroy()
		end
		S.errors[name] = string.sub(tostring(err), 1, 120)
	end
	fallback(name)
	if fb then
		fb()
	end
	return false
end

-- First model or mesh in the bundle 2 landscape whose lower-case name contains all words.
local function waveFind(words: { string }): any
	local root = workspace:FindFirstChild("ToyDwarfLandscape")
	if root == nil then
		return nil
	end
	for _, d in root:GetDescendants() do
		if d:IsA("Model") or d:IsA("BasePart") then
			local lower, hit = string.lower(d.Name), true
			for _, w in words do
				hit = hit and string.find(lower, w, 1, true) ~= nil
			end
			if hit then
				return d
			end
		end
	end
	return nil
end

local function wave(words, x, y, z, yaw, scale, parent, fb)
	local source = waveFind(words)
	if source then
		local made
		local ok, err = pcall(function()
			local m = source:Clone()
			if m:IsA("BasePart") then
				local wrap = Instance.new("Model")
				m.Parent = wrap
				m = wrap
			end
			made = m
			m.Parent = parent
			anchorAll(m)
			seat(m, x, y, z, yaw, scale)
		end)
		if ok then
			return true
		end
		if made then
			made:Destroy()
		end
		S.errors[table.concat(words, "-")] = string.sub(tostring(err), 1, 120)
	end
	fallback("wave3:" .. table.concat(words, "-"))
	if fb then
		fb()
	end
	return false
end

local function pineSource(id: number): any
	if S.pines[id] == nil then
		local ok, result = pcall(function()
			return InsertService:LoadAsset(id)
		end)
		S.pines[id] = if ok and result then result else false
	end
	return S.pines[id]
end

-- Snowy pine: upload when loadable (scaled to `height`), else a blocky Part tree with snow on the tiers.
local function pine(x, z, height, parent, y)
	y = y or 0
	local id = PINES[1 + (S.pineCount % #PINES)]
	S.pineCount += 1
	local source = pineSource(id)
	if source then
		local made
		local ok = pcall(function()
			local m = source:Clone()
			made = m
			m.Parent = parent
			anchorAll(m)
			local _, size = m:GetBoundingBox()
			m:ScaleTo(height / math.max(size.Y, 0.1))
			seat(m, x, y, z, rnd(0, 6.28), nil)
		end)
		if ok then
			return
		end
		if made then
			made:Destroy()
		end
	end
	fallback("pine")
	local f = height / 18
	box(parent, "PineTrunk", x, y + 1.5 * f, z, 2.4 * f, 3 * f, 2.4 * f, WOOD_D, Enum.Material.Wood)
	for tier = 0, 2 do
		local w = (11 - tier * 3.2) * f
		local cy = y + (5 + tier * 4.2) * f
		box(
			parent,
			"PineTier",
			x,
			cy,
			z,
			w,
			4.4 * f,
			w,
			Color3.fromRGB(46, 112, 58),
			Enum.Material.Grass,
			tier * 0.5
		)
		box(
			parent,
			"PineSnow",
			x,
			cy + 2.3 * f,
			z,
			w * 0.86,
			0.9 * f,
			w * 0.86,
			SNOW,
			Enum.Material.Snow,
			tier * 0.5
		)
	end
end

local function rock(x, z, size, parent, y)
	y = y or 0
	local yaw = rnd(0, 6.28)
	local name = if size > 7 then "env-toydwarf-rock-snow-large" else "env-toydwarf-rock-snow-small"
	kit(name, x, y, z, yaw, size / 14, parent, function()
		box(
			parent,
			"Rock",
			x,
			y + size * 0.4,
			z,
			size,
			size * 0.8,
			size * 0.85,
			STONE,
			Enum.Material.Slate,
			yaw
		)
		box(
			parent,
			"RockSnow",
			x,
			y + size * 0.82,
			z,
			size * 0.9,
			size * 0.22,
			size * 0.76,
			SNOW,
			Enum.Material.Snow,
			yaw
		)
	end)
end

-- ---------------------------------------------------------------------------------------------- terrain

local function terrainBlock(material, x0, x1, y0, y1, z0, z1)
	workspace.Terrain:FillBlock(
		CFrame.new(OX + (x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2),
		Vector3.new(x1 - x0, y1 - y0, z1 - z0),
		material
	)
end

local RIVER = { x0 = -42, x1 = -20 }
local STEPS = { -- z range, channel floor
	{ 10, 90, -5 },
	{ -15, 10, -2 },
	{ -35, -15, 1 },
	{ -52, -35, 4 },
}

local function terrain()
	terrainBlock(Enum.Material.Snow, -200, 220, -16, -4, -250, 60)
	for index, step in STEPS do
		local z0, z1, floor = step[1], step[2], step[3]
		if floor < 0 then
			terrainBlock(Enum.Material.Air, RIVER.x0, RIVER.x1, floor, 0.5, z0, z1)
		else
			terrainBlock(Enum.Material.Slate, RIVER.x0 - 4, RIVER.x1 + 4, 0, floor, z0, z1)
		end
		if floor + 1.5 > 0 then
			terrainBlock(Enum.Material.Snow, RIVER.x0 - 5, RIVER.x0, 0, floor + 1.5, z0, z1)
			terrainBlock(Enum.Material.Snow, RIVER.x1, RIVER.x1 + 5, 0, floor + 1.5, z0, z1)
		end
		terrainBlock(Enum.Material.Water, RIVER.x0, RIVER.x1, floor, floor + 4, z0, z1)
		S.report.terrainBlocks += 1
		-- the small fall at the upstream edge of every step below the highest
		if index < #STEPS then
			local top, drop = floor + 4, STEPS[index + 1][3] - floor
			local sheet = box(
				S.root,
				"Fall" .. index,
				(RIVER.x0 + RIVER.x1) / 2,
				top - 0.5 + drop / 2 + 1,
				z0 - 0.6,
				RIVER.x1 - RIVER.x0 - 1,
				drop + 3,
				1.4,
				Color3.fromRGB(150, 208, 242),
				Enum.Material.Glass
			)
			sheet.Transparency = 0.35
			sheet.CanCollide = false
			box(
				S.root,
				"Foam" .. index,
				(RIVER.x0 + RIVER.x1) / 2,
				top + 0.2,
				z0 + 1.2,
				RIVER.x1 - RIVER.x0 - 2,
				0.5,
				2.2,
				SNOW,
				Enum.Material.Snow
			).CanCollide =
				false
		end
	end
end

-- First non-air terrain cell in REGION as text, or nil when the whole box is empty.
local function terrainBusy(): string?
	local r = REGION
	local grid = workspace.Terrain:ReadVoxels(
		Region3.new(Vector3.new(r.x0, r.y0, r.z0), Vector3.new(r.x1, r.y1, r.z1)),
		4
	)
	local size = grid.Size
	for ix = 1, size.X do
		for iy = 1, size.Y do
			local row = grid[ix][iy]
			for iz = 1, size.Z do
				if row[iz] ~= Enum.Material.Air then
					return string.format(
						"%s at x %d, y %d, z %d",
						tostring(row[iz]),
						r.x0 + (ix - 1) * 4,
						r.y0 + (iy - 1) * 4,
						r.z0 + (iz - 1) * 4
					)
				end
			end
		end
	end
	return nil
end

local function clearTerrain()
	local r = REGION
	workspace.Terrain:FillBlock(
		CFrame.new((r.x0 + r.x1) / 2, (r.y0 + r.y1) / 2, (r.z0 + r.z1) / 2),
		Vector3.new(r.x1 - r.x0, r.y1 - r.y0, r.z1 - r.z0),
		Enum.Material.Air
	)
end

-- ---------------------------------------------------------------------------------------------- small builders

local function banner(parent, x, y, z, yaw, w, h)
	local m = new("Model", { Name = "Banner" }, parent)
	local c = CFrame.new(OX + x, y, z) * CFrame.Angles(0, yaw, 0)
	local function piece(name, off, size, color, material, roll, neon)
		local p = new("Part", {
			Name = name,
			Anchored = true,
			Size = size,
			CFrame = c * CFrame.new(off) * CFrame.Angles(0, 0, roll or 0),
			Color = color,
			Material = material,
			CanCollide = false,
		}, m)
		if neon then
			p.CastShadow = false
		end
		return p
	end
	piece(
		"Pole",
		Vector3.new(0, h / 2 + 0.5, 0.3),
		Vector3.new(w + 2.4, 0.7, 0.7),
		WOOD_D,
		Enum.Material.Wood
	)
	piece("Cloth", Vector3.zero, Vector3.new(w, h, 0.35), NAVY, Enum.Material.Fabric)
	local tip = w * 0.707
	piece(
		"Tip",
		Vector3.new(0, -h / 2, 0),
		Vector3.new(tip, tip, 0.35),
		NAVY,
		Enum.Material.Fabric,
		math.rad(45)
	)
	piece("EdgeL", Vector3.new(-w / 2 + 0.25, 0, 0.2), Vector3.new(0.5, h, 0.3), GOLD, Enum.Material.Metal)
	piece("EdgeR", Vector3.new(w / 2 - 0.25, 0, 0.2), Vector3.new(0.5, h, 0.3), GOLD, Enum.Material.Metal)
	piece("EdgeTop", Vector3.new(0, h / 2 - 0.25, 0.2), Vector3.new(w, 0.5, 0.3), GOLD, Enum.Material.Metal)
	-- crossed pickaxes and a diamond
	local len = math.min(w * 0.9, h * 0.4)
	piece(
		"Pick1",
		Vector3.new(0, h * 0.18, 0.3),
		Vector3.new(0.7, len, 0.3),
		GOLD,
		Enum.Material.Metal,
		math.rad(40)
	)
	piece(
		"Pick2",
		Vector3.new(0, h * 0.18, 0.3),
		Vector3.new(0.7, len, 0.3),
		GOLD,
		Enum.Material.Metal,
		math.rad(-40)
	)
	piece(
		"Gem",
		Vector3.new(0, -h * 0.2, 0.3),
		Vector3.new(w * 0.26, w * 0.26, 0.3),
		GOLD,
		Enum.Material.Metal,
		math.rad(45)
	)
	return m
end

local function lantern(parent, x, y, z, range)
	box(parent, "LanternBase", x, y + 0.3, z, 1.6, 0.6, 1.6, WOOD_D, Enum.Material.Metal)
	local core = glowPart(parent, "LanternGlow", x, y + 1.6, z, 1.3, 1.6, 1.3, WARM)
	box(parent, "LanternRoof", x, y + 2.8, z, 2, 0.5, 2, WOOD, Enum.Material.Metal)
	box(parent, "LanternTop", x, y + 3.3, z, 0.8, 0.6, 0.8, WOOD, Enum.Material.Metal)
	for _, dx in { -0.7, 0.7 } do
		for _, dz in { -0.7, 0.7 } do
			box(parent, "LanternPost", x + dx, y + 1.6, z + dz, 0.2, 1.6, 0.2, GOLD, Enum.Material.Metal)
		end
	end
	light(core, WARM, range or 26, 2.6)
end

local function pillar(parent, x, z, w, h, lamp)
	box(parent, "Pillar", x, h / 2, z, w, h, w, STONE, Enum.Material.Concrete)
	box(parent, "PillarCap", x, h + 0.25, z, w + 0.8, 0.6, w + 0.8, STONE_L, Enum.Material.Concrete)
	box(parent, "PillarSnow", x, h + 0.8, z, w + 0.4, 0.6, w + 0.4, SNOW, Enum.Material.Snow)
	if lamp then
		lantern(parent, x, h + 1.1, z)
	end
end

local function wallRun(parent, x, z0, z1, height, thick)
	local len = math.abs(z1 - z0)
	local mid = (z0 + z1) / 2
	box(parent, "LowWall", x, height / 2, mid, thick, height, len, STONE, Enum.Material.Concrete)
	box(parent, "LowWallCap", x, height + 0.25, mid, thick + 0.5, 0.5, len, STONE_L, Enum.Material.Concrete)
	box(parent, "LowWallSnow", x, height + 0.7, mid, thick + 0.2, 0.5, len - 0.5, SNOW, Enum.Material.Snow)
end

local function dwarf(parent, x, y, z, yaw, hero)
	local m = new("Model", { Name = if hero then "HeroDwarf" else "GateGuard" }, parent)
	local c = CFrame.new(OX + x, y, z) * CFrame.Angles(0, yaw, 0) -- front is local -Z
	local function piece(name, off, size, color, material, roll)
		return new("Part", {
			Name = name,
			Anchored = true,
			CanCollide = false,
			Size = size,
			CFrame = c * CFrame.new(off) * CFrame.Angles(0, 0, roll or 0),
			Color = color,
			Material = material or Enum.Material.SmoothPlastic,
		}, m)
	end
	local skin, hair = Color3.fromRGB(226, 160, 118), Color3.fromRGB(176, 72, 28)
	local boots = Color3.fromRGB(96, 58, 40)
	local coat = Color3.fromRGB(70, 74, 88)
	for _, sx in { -0.95, 0.95 } do
		piece("Leg", Vector3.new(sx, 1.2, 0), Vector3.new(1.8, 2.4, 1.8), boots)
	end
	piece("Torso", Vector3.new(0, 4.1, 0), Vector3.new(4, 3.6, 2.2), coat)
	piece("Belt", Vector3.new(0, 2.7, 0), Vector3.new(4.1, 0.6, 2.3), WOOD_D)
	piece("Buckle", Vector3.new(0, 2.7, -1.2), Vector3.new(0.8, 0.6, 0.2), GOLD, Enum.Material.Metal)
	piece("Head", Vector3.new(0, 7, 0), Vector3.new(2.6, 2.4, 2.4), skin)
	piece("Beard", Vector3.new(0, 5.9, -1.1), Vector3.new(2.6, 2.2, 0.9), hair)
	piece("Helmet", Vector3.new(0, 8.5, 0), Vector3.new(2.9, 1, 2.7), STONE_L, Enum.Material.Metal)
	if hero then
		piece("Hair", Vector3.new(0, 7.4, 1.4), Vector3.new(2.8, 2.8, 0.9), hair)
		piece("Braid", Vector3.new(0.7, 5.2, 1.5), Vector3.new(0.8, 3.4, 0.8), hair)
		piece(
			"Scarf",
			Vector3.new(0, 5.7, 0.3),
			Vector3.new(3.4, 1, 2.8),
			Color3.fromRGB(176, 40, 44),
			Enum.Material.Fabric
		)
		piece(
			"Cape",
			Vector3.new(0, 3.4, 1.3),
			Vector3.new(3.4, 3.4, 0.4),
			Color3.fromRGB(176, 40, 44),
			Enum.Material.Fabric
		)
		piece("ArmL", Vector3.new(-2.6, 4.4, -0.8), Vector3.new(1.5, 3.2, 1.5), coat, nil, math.rad(-25))
		piece("ArmR", Vector3.new(2.6, 4.4, 0.8), Vector3.new(1.5, 3.2, 1.5), coat, nil, math.rad(25))
	else
		piece("ArmL", Vector3.new(-2.7, 4.1, 0), Vector3.new(1.5, 3.2, 1.5), coat)
		piece("ArmR", Vector3.new(2.9, 6, 0), Vector3.new(1.5, 3.2, 1.5), coat, nil, math.rad(-20))
		piece("Hand", Vector3.new(3.4, 7.8, 0), Vector3.new(1.4, 1.2, 1.4), skin)
	end
	return m
end

-- ---------------------------------------------------------------------------------------------- scene parts

local function ground(root)
	-- snow floor with top at y 0, river channel left open
	local FLOOR = Color3.fromRGB(206, 220, 242)
	for _, span in { { -200, RIVER.x0 - 5 }, { RIVER.x1 + 5, 220 } } do
		box(
			root,
			"SnowFloor",
			(span[1] + span[2]) / 2,
			-2,
			-95,
			span[2] - span[1],
			4,
			310,
			FLOOR,
			Enum.Material.Snow
		)
	end
	for _ = 1, 70 do
		local x, z = rnd(-120, 130), rnd(-70, 36)
		if not (x > -4 and x < 16) and not (x > RIVER.x0 - 6 and x < RIVER.x1 + 6) then
			box(root, "Drift", x, 0.25, z, rnd(5, 14), 0.6, rnd(4, 9), SNOW, Enum.Material.Snow, rnd(0, 3)).CanCollide =
				false
		end
	end
	for _ = 1, 22 do
		local x, z = rnd(-110, 130), rnd(-70, 30)
		if not (x > -6 and x < 18) and not (x > RIVER.x0 - 8 and x < RIVER.x1 + 8) then
			rock(x, z, rnd(5, 12), root)
		end
	end
end

local function road(root)
	-- stone slab road x -1..13, z 40 .. -50, staggered rows
	local z = 40
	local row = 0
	while z > -50 do
		local depth = rnd(4.2, 6.4)
		local x = -1
		local cols = if row % 2 == 0 then { 4.6, 5, 4.4 } else { 3, 5.2, 5.8 }
		for _, width in cols do
			local tone = rnd(0.9, 1.08)
			local color = Color3.fromRGB(
				math.min(255, 126 * tone),
				math.min(255, 134 * tone),
				math.min(255, 160 * tone)
			)
			box(
				root,
				"Slab",
				x + width / 2,
				0.6,
				z - depth / 2,
				width - 0.25,
				0.3,
				depth - 0.25,
				color,
				Enum.Material.Cobblestone
			)
			x += width
		end
		z -= depth
		row += 1
	end
	box(root, "RoadBed", 6, 0.05, -5, 14, 0.2, 100, STONE_D, Enum.Material.Slate)
end

local function parapets(root)
	-- low walls with snow caps on both sides of the road and corner lantern pillars
	wallRun(root, -3, 34, -48, 3, 2.6)
	wallRun(root, 15, 34, -40, 3, 2.6)
	for _, z in { 30, 12, -6, -24, -40 } do
		pillar(root, -3, z, 3.6, 4.6, z == 12 or z == -24)
	end
	for _, z in { 30, 12, -6, -24 } do
		pillar(root, 15, z, 3.6, 4.6, false)
	end
	pillar(root, -3, -48, 4, 5, true)
	pillar(root, 15, -48, 4, 5, true)
	-- bigger snowy blocks in front of the camera, as in the target
	box(root, "FrontBlockL", -4.5, 3, 36, 6, 6, 5, STONE, Enum.Material.Concrete)
	box(root, "FrontBlockLSnow", -4.5, 6.3, 36, 6.4, 0.9, 5.4, SNOW, Enum.Material.Snow)
	box(root, "FrontBlockR", 16.5, 2.4, 36, 5, 4.8, 5, STONE, Enum.Material.Concrete)
	box(root, "FrontBlockRSnow", 16.5, 5.1, 36, 5.4, 0.9, 5.4, SNOW, Enum.Material.Snow)
end

local function gateFallbackBody(root)
	box(root, "GateBody", 6, 19, -70, 32, 32, 16, STONE, Enum.Material.Concrete)
	box(root, "GateOpening", 6, 12, -62.5, 14, 18, 1, Color3.fromRGB(34, 28, 24), Enum.Material.Slate)
end

local function stripDoors(model)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local lower = string.lower(d.Name)
			if string.find(lower, "door", 1, true) or string.find(lower, "col", 1, true) == 1 then
				d:Destroy()
			end
		end
	end
end

local function gate(root)
	local PY = 3 -- platform top
	-- platform, steps and snowy slopes up to it
	box(root, "Platform", 6, PY / 2, -68, 44, PY, 28, STONE_D, Enum.Material.Slate)
	for i = 1, 3 do
		box(
			root,
			"Step",
			6,
			PY * (4 - i) / 4 - 0.1 + 0.1,
			-50.5 - i * 1.6,
			14,
			PY * (4 - i) / 4 + 0.1,
			1.6,
			STONE_L,
			Enum.Material.Concrete
		)
	end
	box(root, "StepSideL", -3, 1.5, -54, 4, 3, 10, STONE, Enum.Material.Concrete)
	box(root, "StepSideR", 15.5, 1.5, -54, 5, 3, 10, STONE, Enum.Material.Concrete)
	box(root, "StepSideRSnow", 15.5, 3.2, -54, 5.4, 0.6, 10.4, SNOW, Enum.Material.Snow)
	-- gate and flanking cliff modules, three high
	local placed = kit("env-toydwarf-cliff-hall-gate", 6, PY, -70, 0, 1, root, function()
		gateFallbackBody(root)
	end)
	if placed then
		for _, m in root:GetChildren() do
			if m.Name == "env-toydwarf-cliff-hall-gate" then
				stripDoors(m)
			end
		end
	end
	for _, cx in { -26, 38, 70 } do
		for level = 0, 1 do
			local name = if level == 0 then "env-toydwarf-cliff-wall-a" else "env-toydwarf-cliff-wall-b"
			kit(name, cx, PY + level * 16, -70, 0, 1, root, function()
				box(root, "CliffFace", cx, PY + level * 16 + 8, -70, 32, 16, 16, STONE, Enum.Material.Slate)
			end)
		end
	end
	for _, cx in { -26, 38, 70 } do
		kit("env-toydwarf-cliff-cap-snow", cx, PY + 32, -70, 0, 1.4, root, function()
			box(root, "CliffSnow", cx, PY + 34, -70, 32, 3, 16, SNOW, Enum.Material.Snow)
		end)
	end
	kit("env-toydwarf-cliff-cap-snow", 6, PY + 32, -70, 0, 1.4, root, function()
		box(root, "GateSnow", 6, PY + 34, -70, 32, 3, 16, SNOW, Enum.Material.Snow)
	end)
	-- mountain body behind the gate: side blocks leave the tunnel open, the block above closes it at y 16
	local ROCK =
		{ Color3.fromRGB(112, 114, 126), Color3.fromRGB(128, 130, 142), Color3.fromRGB(98, 100, 114) }
	local function crag(x, baseY, z, w, h, d)
		box(
			root,
			"Crag",
			x,
			baseY + h / 2,
			z,
			w,
			h,
			d,
			ROCK[1 + math.floor(rnd(0, 2.99))],
			Enum.Material.Slate,
			rnd(-0.12, 0.12)
		)
		box(root, "CragSnow", x, baseY + h + 0.8, z, w * 0.9, 1.8, d * 0.9, SNOW, Enum.Material.Snow, 0)
	end
	-- stepped mountain: three terraces of irregular crags, tunnel (x -1..13, up to y 16) stays open
	for x = -86, 110, 12 do
		if x < -10 or x > 22 then
			crag(x + rnd(-3, 3), 0, -90 + rnd(-6, 4), rnd(13, 19), rnd(30, 50), rnd(18, 26))
		end
		crag(
			x + rnd(-4, 4),
			if x > -16 and x < 28 then 36 else 26,
			-108 + rnd(-6, 4),
			rnd(14, 22),
			rnd(24, 44),
			rnd(18, 26)
		)
		crag(x + rnd(-4, 4), 40, -128 + rnd(-8, 6), rnd(18, 28), rnd(38, 72), 22)
	end
	box(root, "TunnelLintel", 6, 26, -88, 34, 20, 14, ROCK[3], Enum.Material.Slate)
	for i = 1, 8 do
		local x = -50 + i * 16
		local h = rnd(14, 34)
		box(
			root,
			"RidgeRock",
			x,
			96 + h / 2,
			rnd(-86, -72),
			rnd(14, 24),
			h,
			rnd(12, 20),
			STONE_D,
			Enum.Material.Slate,
			rnd(0, 3)
		)
		box(
			root,
			"RidgeSnow",
			x,
			96 + h + 0.8,
			rnd(-86, -72),
			rnd(11, 20),
			2.4,
			rnd(10, 16),
			SNOW,
			Enum.Material.Snow,
			rnd(0, 3)
		)
	end
	-- raised golden portcullis in the arch
	for i = -4, 4 do
		box(root, "PortBar", 6 + i * 1.45, PY + 15.5, -66.2, 0.5, 5.6, 0.5, GOLD, Enum.Material.Metal)
	end
	for i = 0, 2 do
		box(root, "PortRail", 6, PY + 13.4 + i * 1.9, -66, 13.2, 0.55, 0.6, GOLD, Enum.Material.Metal)
	end
	for i = -4, 4, 2 do
		glowPart(root, "PortStud", 6 + i * 1.45, PY + 14.2, -65.8, 0.45, 0.45, 0.2, WARM)
	end
	-- lit tunnel
	box(root, "TunnelFloor", 6, PY - 0.2, -105, 12.4, 0.5, 54, STONE_D, Enum.Material.Cobblestone)
	box(root, "TunnelWallL", -0.3, PY + 6, -105, 1, 12, 54, Color3.fromRGB(70, 66, 80), Enum.Material.Slate)
	box(root, "TunnelWallR", 12.3, PY + 6, -105, 1, 12, 54, Color3.fromRGB(70, 66, 80), Enum.Material.Slate)
	box(root, "TunnelRoof", 6, PY + 12.5, -105, 14, 1, 54, Color3.fromRGB(60, 56, 70), Enum.Material.Slate)
	glowPart(root, "TunnelFar", 6, PY + 6, -131, 12, 12, 0.5, Color3.fromRGB(255, 205, 130))
	for i, z in { -82, -96, -110, -124 } do
		for _, x in { 1.2, 10.8 } do
			box(root, "RibPost", x, PY + 5.5, z, 0.9, 11, 0.9, WOOD, Enum.Material.Wood)
		end
		box(root, "RibBeam", 6, PY + 11.3, z, 12.4, 0.9, 0.9, WOOD, Enum.Material.Wood)
		if i % 2 == 1 then
			lantern(root, 1.2, PY + 6.6, z, 22)
			lantern(root, 10.8, PY + 6.6, z - 6, 22)
		end
	end
	local floorLight = new("Part", {
		Name = "TunnelLight",
		Anchored = true,
		CanCollide = false,
		Transparency = 1,
		Size = Vector3.new(2, 1, 2),
		CFrame = CFrame.new(OX + 6, PY + 8, -100),
	}, root)
	light(floorLight, WARM, 40, 2.2)
	kit("env-toydwarf-ore-cart", 8, PY, -100, 0, 0.7, root, function()
		box(root, "Cart", 8, PY + 2, -100, 4, 2.4, 5.6, WOOD_D, Enum.Material.Metal)
	end)
	banner(root, 6, PY + 8, -88, 0, 3.6, 7.5)
	-- guardians on plinths, flanking
	for _, side in { -1, 1 } do
		local x = 6 + side * 18.5
		box(root, "PlinthBase", x, PY + 2.2, -57.5, 10, 4.4, 7, STONE, Enum.Material.Concrete)
		box(root, "PlinthSnow", x, PY + 4.7, -57.5, 10.4, 0.6, 7.4, SNOW, Enum.Material.Snow)
		glowPart(root, "PlinthGem", x, PY + 2.4, -54, 3, 3, 0.4, GOLD, 0, math.rad(45))
		wave({ "statue" }, x, PY + 5, -57.5, 0, 0.5, root, function()
			box(root, "StatueBody", x, PY + 11, -57.5, 7, 12, 5, STONE_L, Enum.Material.Slate)
			box(root, "StatueHead", x, PY + 18.5, -57.5, 4.4, 4.2, 4.4, STONE_L, Enum.Material.Slate)
			box(root, "StatueBeard", x, PY + 16, -55, 3.6, 4.5, 1.2, STONE_L, Enum.Material.Slate)
			box(root, "StatueHelm", x, PY + 21, -57.5, 5, 1.6, 5, STONE, Enum.Material.Slate)
			box(root, "StatueSnow", x, PY + 22, -57.5, 4.6, 0.7, 4.6, SNOW, Enum.Material.Snow)
		end)
	end
	-- gold rune pillars on the gate piers (Neon sparingly)
	for _, side in { -1, 1 } do
		local x = 6 + side * 11.2
		for i, y in { 14, 20, 26 } do
			glowPart(root, "RuneBar", x, PY + y - 1, -61.3, 0.5, 4.2, 0.3, GOLD)
			glowPart(
				root,
				"RuneArm",
				x + side * 0.9,
				PY + y,
				-61.3,
				0.5,
				2.4,
				0.3,
				GOLD,
				0,
				math.rad(40 * (if i == 2 then -1 else 1))
			)
		end
	end
	glowPart(root, "KeystoneEmblem", 6, PY + 29, -61.6, 4.4, 4.4, 0.3, GOLD, 0, math.rad(45))
	box(
		root,
		"KeystoneBack",
		6,
		PY + 29,
		-61.8,
		6.4,
		6.4,
		0.5,
		STONE_L,
		Enum.Material.Concrete,
		0,
		math.rad(45)
	)
	-- banners and fence, crates
	banner(root, -33, PY + 22, -61.4, 0, 8, 19)
	banner(root, 45, PY + 22, -61.4, 0, 8, 19)
	for i = 0, 4 do
		box(root, "FencePost", 14 + i * 3.2, PY + 1.6, -52, 0.7, 3.2, 0.7, WOOD, Enum.Material.Wood)
	end
	box(root, "FenceRail1", 20.4, PY + 2.6, -52, 13.4, 0.5, 0.5, WOOD, Enum.Material.Wood)
	box(root, "FenceRail2", 20.4, PY + 1.4, -52, 13.4, 0.5, 0.5, WOOD, Enum.Material.Wood)
	dwarf(root, 20, PY, -59, math.pi, false)
	-- lantern lamp posts on the platform corners
	lantern(root, -4, PY + 0.2, -48, 28)
end

local function props(root)
	-- crates, barrel, sack, pickaxe (right of the road)
	local c1 = box(root, "CrateA", 24, 2.6, -14, 5.4, 5.2, 5.4, WOOD, Enum.Material.WoodPlanks, 0.3)
	box(root, "CrateABand", 24, 2.6, -14, 5.6, 0.5, 5.6, WOOD_D, Enum.Material.Wood, 0.3)
	box(root, "CrateB", 24.6, 7.5, -13.6, 5, 4.8, 5, WOOD, Enum.Material.WoodPlanks, 0.15)
	box(root, "CrateBSnow", 24.6, 10, -13.6, 5.2, 0.7, 5.2, SNOW, Enum.Material.Snow, 0.15)
	box(root, "CrateC", 29, 2.2, -10.5, 4.6, 4.4, 4.6, WOOD, Enum.Material.WoodPlanks, -0.2)
	box(root, "Barrel", 19.5, 2.4, -10, 4.2, 4.8, 4.2, WOOD, Enum.Material.Wood, 0.8)
	box(
		root,
		"BarrelBand1",
		19.5,
		1.2,
		-10,
		4.5,
		0.4,
		4.5,
		Color3.fromRGB(60, 60, 70),
		Enum.Material.Metal,
		0.8
	)
	box(
		root,
		"BarrelBand2",
		19.5,
		3.6,
		-10,
		4.5,
		0.4,
		4.5,
		Color3.fromRGB(60, 60, 70),
		Enum.Material.Metal,
		0.8
	)
	box(root, "BarrelSnow", 19.5, 4.9, -10, 3.6, 0.5, 3.6, SNOW, Enum.Material.Snow, 0.8)
	box(root, "Sack", 31.5, 2, -16, 3.6, 4, 3.4, Color3.fromRGB(196, 168, 118), Enum.Material.Fabric, 0.4)
	box(
		root,
		"SackTop",
		31.5,
		4.4,
		-16,
		1.6,
		1.4,
		1.6,
		Color3.fromRGB(196, 168, 118),
		Enum.Material.Fabric,
		0.4
	)
	box(root, "PickHandle", 28, 3.4, -8, 0.5, 6.4, 0.5, WOOD, Enum.Material.Wood, 0, math.rad(-20))
	box(
		root,
		"PickHead",
		28.5,
		6.4,
		-8,
		3.6,
		0.6,
		0.6,
		Color3.fromRGB(70, 72, 84),
		Enum.Material.Metal,
		0,
		math.rad(-20)
	)
	c1.CanCollide = true
end

local function riverBanks(root)
	-- snowy rocks along both banks and a rock cliff the river springs from
	for _ = 1, 26 do
		local z = rnd(-50, 40)
		rock(RIVER.x0 - rnd(2, 7), z, rnd(5, 11), root, 0)
		rock(RIVER.x1 + rnd(2, 5), z + rnd(-2, 2), rnd(4, 9), root, 0)
	end
	for _, step in STEPS do
		local top = step[3] + 4
		if top > 1 then
			box(
				root,
				"BankL",
				RIVER.x0 - 3,
				(top + 1) / 2,
				(step[1] + step[2]) / 2,
				5,
				top + 1,
				step[2] - step[1],
				STONE,
				Enum.Material.Slate
			)
			box(
				root,
				"BankR",
				RIVER.x1 + 3,
				(top + 1) / 2,
				(step[1] + step[2]) / 2,
				5,
				top + 1,
				step[2] - step[1],
				STONE,
				Enum.Material.Slate
			)
			box(
				root,
				"BankLSnow",
				RIVER.x0 - 3,
				top + 1.3,
				(step[1] + step[2]) / 2,
				5.4,
				0.7,
				step[2] - step[1],
				SNOW,
				Enum.Material.Snow
			)
			box(
				root,
				"BankRSnow",
				RIVER.x1 + 3,
				top + 1.3,
				(step[1] + step[2]) / 2,
				5.4,
				0.7,
				step[2] - step[1],
				SNOW,
				Enum.Material.Snow
			)
		end
	end
	-- rocky spring at the river head: staggered snow-capped crags
	for n = -2, 2 do
		local cx = (RIVER.x0 + RIVER.x1) / 2 + n * 8
		local cz = -60 + (n % 2) * 3
		local h = 10 + math.abs(n) * 5 + rnd(0, 3)
		box(
			root,
			"SourceCrag",
			cx,
			h / 2,
			cz,
			9,
			h,
			10,
			Color3.fromRGB(112, 118, 134),
			Enum.Material.Slate,
			n * 0.17
		)
		box(root, "SourceCragSnow", cx, h + 0.8, cz, 8, 1.6, 9, SNOW, Enum.Material.Snow, n * 0.17)
	end
	-- stones in the water
	for _ = 1, 10 do
		local x, z = rnd(RIVER.x0 + 3, RIVER.x1 - 3), rnd(-30, 80)
		local floor = 4
		for _, step in STEPS do
			if z >= step[1] and z <= step[2] then
				floor = step[3]
			end
		end
		box(
			root,
			"RiverStone",
			x,
			floor + 3.5,
			z,
			rnd(3, 5),
			1.8,
			rnd(3, 4),
			STONE,
			Enum.Material.Slate,
			rnd(0, 3)
		)
		box(root, "RiverStoneSnow", x, floor + 4.5, z, 2.4, 0.4, 2.4, SNOW, Enum.Material.Snow)
	end
end

local function fortress(root)
	local X, H = -66, 20
	box(root, "FortWall", X, H / 2, -95, 6, H, 130, STONE, Enum.Material.Concrete)
	box(root, "FortWalkway", X + 1.2, H + 0.4, -95, 3.4, 0.8, 130, STONE_L, Enum.Material.Concrete)
	for z = -30, -160, -5 do
		box(root, "Merlon", X + 2.6, H + 1.8, z, 1.6, 3.2, 3, STONE_L, Enum.Material.Concrete)
		box(root, "MerlonSnow", X + 2.6, H + 3.6, z, 1.8, 0.5, 3.2, SNOW, Enum.Material.Snow)
	end
	for z = -36, -156, -12 do
		glowPart(root, "WallWindow", X + 3.05, 12 + rnd(-1, 1), z, 0.3, 2.6, 1.6, WARM)
	end
	for i, z in { -42, -88, -132, -168 } do
		local th = if i == 3 then 34 else 28
		box(root, "Tower", X, th / 2, z, 12, th, 12, STONE_D, Enum.Material.Concrete)
		box(root, "TowerLedge", X, th + 0.6, z, 14.4, 1.2, 14.4, STONE_L, Enum.Material.Concrete)
		for _, dx in { -5.6, 0, 5.6 } do
			for _, dz in { -5.6, 5.6 } do
				box(
					root,
					"TowerMerlon",
					X + dx,
					th + 2.6,
					z + dz,
					2.6,
					2.6,
					2.6,
					STONE_L,
					Enum.Material.Concrete
				)
			end
		end
		for _, dz in { -2.8, 2.8 } do
			box(
				root,
				"TowerMerlonS",
				X + 5.6,
				th + 2.6,
				z + dz,
				2.6,
				2.6,
				2.6,
				STONE_L,
				Enum.Material.Concrete
			)
			box(
				root,
				"TowerMerlonN",
				X - 5.6,
				th + 2.6,
				z + dz,
				2.6,
				2.6,
				2.6,
				STONE_L,
				Enum.Material.Concrete
			)
		end
		box(root, "TowerSnow", X, th + 1.4, z, 12, 0.5, 12, SNOW, Enum.Material.Snow)
		glowPart(root, "TowerWindow", X + 6.05, th - 8, z, 0.3, 3.2, 1.8, WARM)
		glowPart(root, "TowerWindow2", X + 6.05, th - 14, z, 0.3, 3.2, 1.8, WARM)
		if i == 3 then
			box(root, "BeaconBowl", X, th + 3, z, 5, 1.2, 5, WOOD_D, Enum.Material.Metal)
			local fire =
				glowPart(root, "BeaconFire", X, th + 5.2, z, 3.6, 4, 3.6, Color3.fromRGB(255, 150, 40))
			glowPart(root, "BeaconCore", X, th + 6.2, z, 2, 3, 2, Color3.fromRGB(255, 220, 110))
			light(fire, Color3.fromRGB(255, 160, 70), 60, 3.5)
		end
	end
	banner(root, X + 3.3, 13, -66, math.pi / 2, 5, 11)
	banner(root, X + 3.3, 13, -110, math.pi / 2, 5, 11)
	banner(root, X + 6.4, 16, -88, math.pi / 2, 4, 9)
end

local function peaks(root)
	local function peak(x, z, h, w)
		local yaw = rnd(0, 3)
		for tier = 0, 3 do
			local k = 1 - tier * 0.22
			local th = h / 4
			local color = if tier < 2 then Color3.fromRGB(104, 112, 142) else SNOW
			box(
				root,
				"Peak",
				x,
				th * tier + th / 2,
				z,
				w * k,
				th + 0.2,
				w * k,
				color,
				if tier < 2 then Enum.Material.Slate else Enum.Material.Snow,
				yaw + tier * 0.3
			)
		end
	end
	for i = 0, 12 do
		peak(-300 + i * 55 + rnd(-10, 10), rnd(-250, -200), rnd(120, 190), rnd(70, 110))
	end
	for i = 0, 5 do
		peak(-190 + i * 40, rnd(-190, -170), rnd(70, 120), rnd(50, 70))
	end
	for i = 1, 6 do
		peak(100 + i * 25, rnd(-150, -120), rnd(60, 100), rnd(40, 60))
	end
end

local function forestNear(root)
	local spots = {
		{ -46, 24, 20 },
		{ -54, -8, 17 },
		{ -58, 30, 26 },
		{ -52, 6, 22 },
		{ -60, -20, 24 },
		{ -52, -34, 18 },
		{ 46, 24, 24 },
		{ 44, 2, 20 },
		{ 58, -10, 26 },
		{ 40, -30, 22 },
		{ 62, 24, 22 },
		{ 80, 6, 28 },
		{ 96, -20, 24 },
		{ 74, -40, 22 },
		{ 100, 20, 26 },
		{ -90, 20, 26 },
		{ -80, -10, 22 },
		{ -100, -40, 24 },
		{ -30, 52, 20 },
		{ 10, 58, 20 },
		{ 60, 50, 24 },
		{ -70, 50, 22 },
	}
	for _, spot in spots do
		pine(spot[1], spot[2], spot[3], root)
	end
end

-- ---------------------------------------------------------------------------------------------- API

-- Clears the terrain first, then the model, the marker last: a failed clear keeps the proof of ownership.
local function cleanup(): boolean
	local model, marker = workspace:FindFirstChild(SCENE), ServerStorage:FindFirstChild(MARKER)
	if model == nil and marker == nil then
		return false
	end
	clearTerrain()
	if model then
		model:Destroy()
	end
	if marker then
		marker:Destroy()
	end
	return model ~= nil
end

function M.remove()
	local model, marker = workspace:FindFirstChild(SCENE), ServerStorage:FindFirstChild(MARKER)
	if model == nil and marker == nil then
		return {
			ok = true,
			removed = false,
			cleared = false,
			note = "no marker and no scene: terrain left alone",
		}
	end
	return { ok = true, removed = cleanup(), cleared = true }
end

function M.build()
	local own = workspace:FindFirstChild(SCENE) ~= nil or ServerStorage:FindFirstChild(MARKER) ~= nil
	if not own then
		local busy = terrainBusy()
		if busy then
			return {
				ok = false,
				error = "the terrain box x "
					.. REGION.x0
					.. ".."
					.. REGION.x1
					.. ", z "
					.. REGION.z0
					.. ".."
					.. REGION.z1
					.. " is not empty ("
					.. busy
					.. ") and there is no own scene: nothing changed",
			}
		end
	end
	cleanup()
	-- ownership proof before the first fill; lives in ServerStorage, not on the scene model
	new("Folder", { Name = MARKER }, ServerStorage):SetAttribute(
		"Region",
		string.format("%d,%d,%d,%d,%d,%d", REGION.x0, REGION.y0, REGION.z0, REGION.x1, REGION.y1, REGION.z1)
	)
	local root = new("Model", { Name = SCENE }, workspace)
	S = {
		root = root,
		fallbacks = {},
		errors = {},
		pines = {},
		pineCount = 0,
		report = { terrainBlocks = 0 },
	}
	seed = 20261229
	local ok, err = pcall(function()
		terrain()
		ground(root)
		road(root)
		parapets(root)
		gate(root)
		props(root)
		riverBanks(root)
		fortress(root)
		peaks(root)
		forestNear(root)
		dwarf(root, 4.5, 0, 18, 0, true)
		banner(root, 33, 9, -14, 0, 5, 11) -- on the right snow bank, quiet corner
	end)
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	local report = S.report
	report.ok = ok
	report.error = if ok then nil else tostring(err)
	report.fallbacks = S.fallbacks
	report.errors = S.errors
	report.parts = #root:GetDescendants()
	report.usedLibrary = lib() ~= nil
	S = nil
	if not ok then
		local cleaned, cleanErr = pcall(cleanup)
		if not cleaned then
			report.cleanupError = tostring(cleanErr) -- the marker stays, so remove() can retry
		end
	end
	return report
end

-- Hero camera: behind the walking dwarf, gate ahead right of centre, river left, fortress back left.
function M.shot()
	local cam = workspace.CurrentCamera
	if cam == nil then
		return false
	end
	if ServerStorage:FindFirstChild(CAMERA_BACKUP) == nil then
		local saved = new("Folder", { Name = CAMERA_BACKUP }, ServerStorage)
		new("StringValue", { Name = "Type", Value = cam.CameraType.Name }, saved)
		new("NumberValue", { Name = "FieldOfView", Value = cam.FieldOfView }, saved)
		new("CFrameValue", { Name = "CFrame", Value = cam.CFrame }, saved)
	end
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = 68
	cam.CFrame = CFrame.lookAt(Vector3.new(OX + 1, 14, 36), Vector3.new(OX - 7, 9, -40))
	return true
end

-- cold blue evening with warm lantern lights; saves what it changes --------------------------------------------------
local LIGHT = {
	ClockTime = 16.4,
	Brightness = 1.6,
	Ambient = Color3.fromRGB(96, 94, 108),
	OutdoorAmbient = Color3.fromRGB(128, 128, 144),
	ColorShift_Top = Color3.fromRGB(255, 206, 150),
	ExposureCompensation = -0.15,
	EnvironmentDiffuseScale = 1,
	EnvironmentSpecularScale = 0.5,
}
local EFFECTS = {
	{
		"Atmosphere",
		{
			Density = 0.26,
			Offset = 0.1,
			Color = Color3.fromRGB(184, 196, 224),
			Decay = Color3.fromRGB(150, 130, 160),
			Glare = 0.2,
			Haze = 1,
		},
	},
	{ "Sky", { CelestialBodiesShown = true } },
	{
		"ColorCorrectionEffect",
		{ Brightness = 0.02, Contrast = 0.1, Saturation = 0.12, TintColor = Color3.fromRGB(255, 244, 232) },
	},
	{ "ColorGradingEffect", {} },
	{ "BloomEffect", { Intensity = 0.4, Size = 24, Threshold = 1.8 } },
}

function M.mood()
	if ServerStorage:FindFirstChild(BACKUP) then
		M.unmood()
	end
	local backup = new("Folder", { Name = BACKUP }, ServerStorage)
	local values = new("Configuration", { Name = "Values" }, backup)
	for key, value in LIGHT do
		local ok, old = pcall(function()
			return Lighting[key]
		end)
		if ok then
			values:SetAttribute(key, old)
			Lighting[key] = value
		end
	end
	for _, entry in EFFECTS do
		for _, child in Lighting:GetChildren() do
			if child.ClassName == entry[1] then
				child.Parent = backup
			end
		end
		local ok, inst = pcall(function()
			return new(entry[1], entry[2], Lighting)
		end)
		if ok then
			inst:SetAttribute(TAG, true)
		end
	end
	return "mood set"
end

local function restoreCamera(): boolean
	local saved, cam = ServerStorage:FindFirstChild(CAMERA_BACKUP), workspace.CurrentCamera
	if saved == nil or cam == nil then
		return false
	end
	cam.CFrame = saved.CFrame.Value
	cam.FieldOfView = saved.FieldOfView.Value
	cam.CameraType = Enum.CameraType[saved.Type.Value]
	saved:Destroy()
	return true
end

function M.unmood()
	local cameraBack = restoreCamera()
	local backup = ServerStorage:FindFirstChild(BACKUP)
	if backup == nil then
		return if cameraBack then "camera restored" else "no mood to undo"
	end
	for _, child in Lighting:GetChildren() do
		if child:GetAttribute(TAG) then
			child:Destroy()
		end
	end
	for key, value in backup.Values:GetAttributes() do
		pcall(function()
			Lighting[key] = value
		end)
	end
	for _, child in backup:GetChildren() do
		if child.Name ~= "Values" then
			child.Parent = Lighting
		end
	end
	backup:Destroy()
	return "mood undone"
end

return M
