--!nocheck
-- Dwarf mountain gate scene (VR test): the in-game look of the ironpeak "scene-target-gate" design, built in Edit mode at
-- X=3000, Z=0 as one Model Workspace.DwarfGateScene. Everything anchored. Run in the command bar of the saved test place:
--   local T = loadstring(<this file>)() ; print(T.build()) ; T.mood() ; T.shot()      -- later: T.unmood() ; T.remove()
-- Kit pieces come from ServerStorage.VR_ToyDwarfLib (bundle 1), statue and rock walls are searched by name in
-- Workspace.ToyDwarfLandscape (bundle 2, no manifest). Parapets, lamp posts, brazier, gate slot and castle come from
-- ServerStorage.ZwergenBaukasten (vr_dwarf_kit_library.luau): without it they are left out and only recorded as fallbacks.
-- The mountains are the RobelioR snow ridges ENV-706..709 (19 placements) and the gate rock ENV-710..715 (7 placements),
-- loaded with InsertService and cached in ServerStorage.RidgeLib, which remove() keeps. A module that does not load is a
-- box (ridges) or a box of the listed size (gate rock) and a fallback entry. Ids (visual and collision) are recorded in
-- assets/catalog/roblox-volcano-asset-ids.md (gate rock: v3). The v3 ids come from the upload record, not from a commit; the
-- commit f2b6036f on the local, unpushed branch feat/gate-cliffs-match holds geometry only. Sidecars and sources are on that
-- branch and on fix/rock-colour-snow, not in this one. The meshes carry colour and snow themselves.
-- Every gate rock gets its uploaded collision model at the same place, invisible and solid; when that does not load, an
-- invisible solid box of the listed size (coarser than the rock). The visual gate rock and the ridges have CanCollide false.
-- Status 2026-12-29 (throwaway scratch place, deleted afterwards): the cc1c49e9 version built with ok=true, no errors or
-- fallbacks; 17 gate collision MeshParts were present; a blockcast through the tunnel z -60..-130 hit no rock. Not
-- walk-tested; the newest edit was not run in Studio.
-- Water, fire and smoke are particle emitters. Other missing pieces fall back to Parts. Fallbacks and errors are listed in
-- the build report. The bundle 3 modules and the ridges have no collision here. Terrain (snow
-- ground, river) lives only in REGION (4 stud grid); remove() clears exactly that box, and only with proof of ownership:
-- the marker ServerStorage.DwarfGateTerrainMarker, set before the first fill. A Workspace.DwarfGateScene without the marker is
-- not ours: build() and remove() refuse and change nothing. build() also refuses when the box holds terrain without the marker.
local M = {}

local ServerStorage = game:GetService("ServerStorage")
local Lighting = game:GetService("Lighting")
local InsertService = game:GetService("InsertService")

local SCENE, LIB, BACKUP, TAG = "DwarfGateScene", "VR_ToyDwarfLib", "DwarfGateMoodBackup", "DwarfGateMood"
local MARKER, CAMERA_BACKUP = "DwarfGateTerrainMarker", "DwarfGateCameraBackup"
local OX = 3000
local PINES = { 116196814404331, 93009795501826, 110407609743758 }
local REGION = { x0 = OX - 240, x1 = OX + 240, y0 = -16, y1 = 48, z0 = -280, z1 = 92 }

local STONE = Color3.fromRGB(96, 98, 116)
local STONE_D = Color3.fromRGB(72, 74, 92)
local STONE_L = Color3.fromRGB(118, 120, 138)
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

-- ---------------------------------------------------------------------------------------------- moving water, fire, smoke

-- Invisible carrier of an effect. Water, fire and smoke are particles, never still plates.
local function fxPart(parent, name, cx, cy, cz, sx, sy, sz)
	return new("Part", {
		Name = name,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Transparency = 1,
		Size = Vector3.new(sx, sy, sz),
		CFrame = CFrame.new(OX + cx, cy, cz),
	}, parent)
end

local function seq(points)
	local keys = {}
	for _, p in points do
		table.insert(keys, NumberSequenceKeypoint.new(p[1], p[2]))
	end
	return NumberSequence.new(keys)
end

local SMOKE_TEX = "rbxasset://textures/particles/smoke_main.dds"

-- falling water over one step: streaks dropping from the edge and spray where they land
local function waterfall(parent, cx, topY, bottomY, cz, width)
	local edge = fxPart(parent, "FallFx", cx, topY, cz, width, 0.4, 1)
	new("ParticleEmitter", {
		Texture = SMOKE_TEX,
		Rate = 70,
		Lifetime = NumberRange.new(
			math.sqrt(math.max(topY - bottomY, 1) / 15),
			math.sqrt(math.max(topY - bottomY, 1) / 15) + 0.1
		),
		Speed = NumberRange.new(2, 3),
		EmissionDirection = Enum.NormalId.Back,
		Acceleration = Vector3.new(0, -30, 0),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Size = seq({ { 0, 2.2 }, { 1, 3.2 } }),
		Squash = seq({ { 0, 0.8 }, { 1, 1.4 } }),
		Transparency = seq({ { 0, 0.25 }, { 0.8, 0.4 }, { 1, 1 } }),
		Color = ColorSequence.new(Color3.fromRGB(196, 232, 255)),
		LightEmission = 0.25,
		Shape = Enum.ParticleEmitterShape.Box,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
	}, edge)
	local foot = fxPart(parent, "SplashFx", cx, bottomY + 0.3, cz + 2, width, 0.4, 2.5)
	new("ParticleEmitter", {
		Texture = SMOKE_TEX,
		Rate = 30,
		Lifetime = NumberRange.new(0.6, 1.1),
		Speed = NumberRange.new(2, 5),
		SpreadAngle = Vector2.new(55, 55),
		Acceleration = Vector3.new(0, -8, 0),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-40, 40),
		Size = seq({ { 0, 0.8 }, { 1, 3 } }),
		Transparency = seq({ { 0, 0.35 }, { 1, 1 } }),
		Color = ColorSequence.new(Color3.fromRGB(236, 248, 255)),
		Shape = Enum.ParticleEmitterShape.Box,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
	}, foot)
end

local function flames(parent, cx, cy, cz, size, smoke)
	local seat = fxPart(parent, "FireFx", cx, cy, cz, size, 0.3, size)
	new("ParticleEmitter", {
		Texture = "rbxasset://textures/particles/fire_main.dds",
		Rate = 28,
		Lifetime = NumberRange.new(0.5, 0.9),
		Speed = NumberRange.new(size * 1.2, size * 2),
		SpreadAngle = Vector2.new(12, 12),
		Rotation = NumberRange.new(-20, 20),
		RotSpeed = NumberRange.new(-60, 60),
		Size = seq({ { 0, size * 1.1 }, { 0.6, size * 0.7 }, { 1, 0.1 } }),
		Transparency = seq({ { 0, 0.1 }, { 0.7, 0.35 }, { 1, 1 } }),
		Color = ColorSequence.new(Color3.fromRGB(255, 214, 90), Color3.fromRGB(232, 84, 24)),
		LightEmission = 0.8,
		Shape = Enum.ParticleEmitterShape.Box,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
	}, seat)
	if smoke then
		new("ParticleEmitter", {
			Texture = SMOKE_TEX,
			Rate = 7,
			Lifetime = NumberRange.new(4, 6),
			Speed = NumberRange.new(3, 4.5),
			SpreadAngle = Vector2.new(10, 10),
			Acceleration = Vector3.new(0.6, 0.4, 0),
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-20, 20),
			Size = seq({ { 0, size }, { 1, size * 4 } }),
			Transparency = seq({ { 0, 1 }, { 0.15, 0.55 }, { 1, 1 } }),
			Color = ColorSequence.new(Color3.fromRGB(92, 92, 108), Color3.fromRGB(170, 170, 186)),
		}, seat)
	end
	light(seat, Color3.fromRGB(255, 160, 70), size * 10, 2)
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
		if floor + 4 > 1 then
			-- rock banks hold the raised water
			terrainBlock(Enum.Material.Slate, RIVER.x0 - 6, RIVER.x0, 0, floor + 3, z0, z1)
			terrainBlock(Enum.Material.Slate, RIVER.x1, RIVER.x1 + 6, 0, floor + 3, z0, z1)
		end
		terrainBlock(Enum.Material.Water, RIVER.x0, RIVER.x1, floor, floor + 4, z0, z1)
		S.report.terrainBlocks += 1
		-- the small fall at the upstream edge of every step below the highest
		if index < #STEPS then
			local top, bottom = STEPS[index + 1][3] + 4, floor + 4
			waterfall(S.root, (RIVER.x0 + RIVER.x1) / 2, top, bottom, z0 + 0.6, RIVER.x1 - RIVER.x0 - 2)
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
	local FLOOR = Color3.fromRGB(112, 116, 136)
	for _, span in { { -200, RIVER.x0 - 5 }, { RIVER.x1 + 5, 220 } } do
		box(
			root,
			"RockFloor",
			(span[1] + span[2]) / 2,
			-2,
			-95,
			span[2] - span[1],
			4,
			310,
			FLOOR,
			Enum.Material.Slate
		)
	end
	for z = 34, -46, -5 do
		for _, x in { -5.6, 17.8 } do
			box(
				root,
				"EdgeSnow",
				x + rnd(-0.3, 0.3),
				0.45,
				z,
				rnd(1, 2.2),
				rnd(0.4, 0.8),
				rnd(3, 5.5),
				SNOW,
				Enum.Material.Snow,
				rnd(-0.2, 0.2)
			).CanCollide =
				false
		end
	end
	for _ = 1, 16 do
		local x, z = rnd(-120, 130), rnd(-70, 36)
		if not (x > -12 and x < 24) and not (x > RIVER.x0 - 6 and x < RIVER.x1 + 6) then
			box(root, "Drift", x, 0.2, z, rnd(5, 11), 0.5, rnd(4, 8), SNOW, Enum.Material.Snow, rnd(0, 3)).CanCollide =
				false
		end
	end
	for _ = 1, 44 do
		local x, z = rnd(-110, 130), rnd(-70, 30)
		if not (x > -15 and x < 27) and not (x > RIVER.x0 - 8 and x < RIVER.x1 + 8) then
			rock(x, z, rnd(5, 13), root)
		end
	end
end

-- ENV-706..709: snow ridge straight A, straight B, bend, pass flank
local RIDGE_IDS = { 72058334050157, 87289802036224, 91997393184823, 139353437960604 }

local function failed(name: string, err: any)
	S.errors[name] = string.sub(tostring(err), 1, 120)
end

-- Module `name` from ServerStorage.RidgeLib, loaded into it on first use; a failed load is tried once per build.
-- The cache entry is called `key` (default: name); errors are recorded under `name`.
local function cachedSource(name: string, id: number, key: string?): any
	local entry = key or name
	local cache = ServerStorage:FindFirstChild("RidgeLib")
	local found = cache and cache:FindFirstChild(entry)
	if found or S.errors[name] then
		return found
	end
	local ok, result = pcall(function()
		return InsertService:LoadAsset(id)
	end)
	if not ok or result == nil then
		failed(name, if ok then "LoadAsset returned nothing" else result)
		return nil
	end
	result.Name = entry
	result.Parent = cache or new("Folder", { Name = "RidgeLib" }, ServerStorage)
	return result
end

local function ridgeSource(n: number): any
	return cachedSource("ENV" .. (705 + n), RIDGE_IDS[n])
end

-- Gate rock modules ENV-710..715, v3: visual and collision id. The cache key carries the id, so an older cached version
-- (plain ENV710 etc.) is never reused; ridges keep ENV706..709.
local GATE_IDS = {
	ENV710 = { 101208276334443, 94337464046665 },
	ENV711 = { 93737300522578, 139715761856790 },
	ENV712 = { 82937033451029, 108667552959176 },
	ENV713 = { 133986453894361, 114153190516811 },
	ENV714 = { 75672342232156, 100246175744615 },
	ENV715 = { 136743908321484, 80464705052982 },
}

-- Clone of gate rock model `id` with its pivot at `at`: visible without collision, or (solid) invisible with collision.
-- False when it does not load or holds no part; the error is recorded, a failed load under `name`.
local function gateModel(root, name: string, id: number, at: any, solid: boolean): boolean
	local source = cachedSource(name, id, name .. "_" .. id)
	if source == nil then
		return false
	end
	local made
	local ok, err = pcall(function()
		made = source:Clone()
		made.Name = name
		local parts = 0
		for _, p in made:GetDescendants() do
			if p:IsA("BasePart") then
				parts += 1
				p.CFrame = at * p.CFrame
				p.Color = Color3.fromRGB(255, 255, 255)
				p.Anchored = true
				p.CanCollide = solid
				if solid then
					p.Transparency = 1
				end
			end
		end
		assert(parts > 0, "the model holds no part")
		made.Parent = root
	end)
	if not ok then
		if made then
			made:Destroy()
		end
		failed("gate rock " .. name, err)
	end
	return ok
end

-- Module `name` at (x, y, z) with its pivot (footprint centre, underside) there, turned by yaw degrees (plus the 180 degrees
-- LoadAsset needs), and its collision model at the same place. Without an asset a box of the listed width x depth x height
-- stands in: a visible one without collision for the rock, an invisible solid one for the collision model.
local function gateRock(
	root,
	name: string,
	x: number,
	y: number,
	z: number,
	yaw: number,
	w: number,
	d: number,
	h: number
)
	local at = CFrame.new(OX + x, y, z) * CFrame.Angles(0, math.rad(yaw) + math.pi, 0)
	for index, id in GATE_IDS[name] do
		local solid = index == 2
		local model = if solid then name .. "Collision" else name
		if not gateModel(root, model, id, at, solid) then
			fallback("gate-rock:" .. model)
			local stand = box(
				root,
				model .. "Box",
				x,
				y + h / 2,
				z,
				w,
				h,
				d,
				STONE_D,
				Enum.Material.Slate,
				math.rad(yaw)
			)
			stand.CanCollide = solid
			stand.Transparency = if solid then 1 else 0
		end
	end
end

local function ridge(root, n, x, z, base, scale, yaw)
	local source = ridgeSource(n)
	if source then
		local made
		local ok, err = pcall(function()
			local m = source:Clone()
			made = m
			m.Parent = root
			m:ScaleTo(scale)
			local height = m:GetExtentsSize().Y
			m:PivotTo(CFrame.new(OX + x, base + height / 2, z) * CFrame.Angles(0, yaw, 0))
			for _, p in m:GetDescendants() do
				if p:IsA("BasePart") then
					p.Color = Color3.fromRGB(255, 255, 255)
					p.CanCollide = false
					p.Anchored = true
				end
			end
		end)
		if ok then
			return
		end
		if made then
			made:Destroy()
		end
		failed("ridge ENV" .. (705 + n), err)
	end
	fallback("ridge")
	box(
		root,
		"Ridge",
		x,
		base + 20 * scale,
		z,
		40 * scale,
		40 * scale,
		40 * scale,
		STONE_D,
		Enum.Material.Slate,
		yaw
	)
end

local function road(root)
	-- 24 studs of stone: env-toydwarf-tile-paving modules in staggered rows
	local row = 0
	for z = 36, -44, -8 do
		for _, x in { -2, 6, 14 } do
			kit(
				"env-toydwarf-tile-paving",
				x,
				0.35,
				z,
				if row % 2 == 0 then 0 else math.pi,
				1,
				root,
				function()
					box(root, "Slab", x, 0.5, z, 7.8, 0.4, 7.8, STONE, Enum.Material.Slate)
				end
			)
			row += 1
		end
		row += 1
	end
	for _, child in root:GetChildren() do
		if child.Name == "env-toydwarf-tile-paving" then
			for _, p in child:GetDescendants() do
				if p:IsA("BasePart") then
					p.Color = Color3.fromRGB(148, 150, 170)
				end
			end
		end
	end
	box(root, "RoadBed", 6, 0.05, -5, 24, 0.3, 100, STONE_D, Enum.Material.Slate)
end

local function gateSteps(root)
	for step = 1, 4 do
		local z = -46 - step * 2.6
		box(
			root,
			"GateStep",
			6,
			0.6 + step * 0.22,
			z,
			22 - step * 0.4,
			0.45 + step * 0.44,
			2.6,
			Color3.fromRGB(146, 150, 170),
			Enum.Material.Slate
		)
	end
end

-- A module of the dwarf kit library, front +Z at yaw 0, pivot = floor centre. Nil (recorded, no Part stand-in) when missing.
local function zk(name, x, y, z, yaw, scale, parent): any
	local library = ServerStorage:FindFirstChild("ZwergenBaukasten")
	local source = library and library:FindFirstChild(name, true)
	if source then
		local made
		local ok, err = pcall(function()
			made = source:Clone()
			made.Parent = parent
			if scale and scale ~= 1 then
				made:ScaleTo(scale)
			end
			made:PivotTo(CFrame.new(OX + x, y, z) * CFrame.Angles(0, yaw or 0, 0))
		end)
		if ok then
			return made
		end
		if made then
			made:Destroy()
		end
		failed(name, err)
	end
	fallback(name)
	return nil
end

local function lampPost(x, y, z, parent)
	local made = zk("env-toydwarf-lamp-post", x, y, z, 0, 0.75, parent)
	if made then
		local holder = new("Part", {
			Name = "LampLight",
			Anchored = true,
			CanCollide = false,
			Transparency = 1,
			Size = Vector3.one,
			CFrame = CFrame.new(OX + x, y + 7.5, z),
		}, parent)
		light(holder, WARM, 18, 1.6)
	end
end

local function parapets(root)
	-- parapet modules on both sides of the road, lamp posts between them
	for z = 26, -38, -16 do
		zk("env-toydwarf-parapet-straight", -7.4, 0, z, math.pi / 2, 1, root)
		zk("env-toydwarf-parapet-straight", 19.4, 0, z, math.pi / 2, 1, root)
	end
	for _, z in { 34, 18, -14, -46 } do
		lampPost(-7.4, 0, z, root)
		lampPost(19.4, 0, z, root)
	end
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

local function ridgeRange(root)
	-- near wall: flanks frame the gate, the centre sits higher so the tunnel stays open
	for _, r in
		{
			{ 1, -66, -146, -6, 1.7, 0.3 },
			{ 3, -106, -128, -6, 2.3, -0.2 },
			{ 4, 92, -96, -6, 1.8, -0.4 },
			{ 2, 80, -134, -6, 2.3, 0.2 },
			{ 1, 14, -208, -6, 2.5, 3.1 },
			{ 3, 72, -124, -6, 1.6, 1.2 },
			{ 4, -56, -100, -4, 1.45, 0.2 },
			{ 1, 76, -108, -4, 1.55, -0.3 },
			{ 2, 6, -118, 28, 1.6, 0 },
			{ 2, -104, -82, -4, 1.3, 0.9 },
			{ 4, 112, -70, -4, 1.3, -1.1 },
			{ 3, 128, -10, -4, 1.0, -1.6 },
			{ 4, -124, -20, -6, 1.0, 1.5 },
			-- far range: tall peaks
			{ 1, -170, -200, -8, 2.3, 0.4 },
			{ 3, -60, -225, -8, 2.7, 0 },
			{ 2, 55, -215, -8, 2.4, -0.5 },
			{ 1, 165, -190, -8, 2.5, 3.0 },
			{ 3, -250, -110, -8, 2.0, 1.4 },
			{ 2, 240, -80, -8, 2.0, -1.4 },
		}
	do
		ridge(root, r[1], r[2], r[3], r[4], r[5], r[6])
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
			22,
			PY * (4 - i) / 4 + 0.1,
			1.6,
			STONE_L,
			Enum.Material.Concrete
		)
	end
	box(root, "StepSideL", -7.6, 1.5, -54, 4, 3, 10, STONE, Enum.Material.Concrete)
	box(root, "StepSideR", 19.6, 1.5, -54, 5, 3, 10, STONE, Enum.Material.Concrete)
	box(root, "StepSideRSnow", 19.6, 3.2, -54, 5.4, 0.6, 10.4, SNOW, Enum.Material.Snow)
	-- hall gate behind the gate slot front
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
	-- gate rock modules (pivot = footprint centre, underside); the lintel ENV-715 is at z -90, y 16
	for _, c in
		{
			{ "ENV710", -33.5, 0, -76, 0, 20, 28, 60 },
			{ "ENV711", 54, 0, -75, 0, 40, 26, 60 },
			{ "ENV714", -21, 0, -94, 0, 40, 32, 51 },
			{ "ENV714", 33, 0, -94, 180, 40, 32, 51 },
			{ "ENV715", 6, 16, -90, 0, 30, 32, 35 },
			{ "ENV712", 5, 50, -76, 0, 63, 28, 30 },
			{ "ENV713", 15, 79, -79, 0, 24, 20, 12 },
		}
	do
		gateRock(root, c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8])
	end
	-- mountain range behind the gate: ridge modules, visual only here; the tunnel stays open
	ridgeRange(root)
	zk("env-toypeak-gate-slot-a", 6, PY, -69.5, 0, 1, root)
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
		local x = 6 + side * 22.5
		box(root, "PlinthBase", x, PY + 2.2, -57.5, 10, 4.4, 7, STONE, Enum.Material.Concrete)
		box(root, "PlinthSnow", x, PY + 4.7, -57.5, 10.4, 0.6, 7.4, SNOW, Enum.Material.Snow)
		wave({ "statue" }, x, PY + 5, -57.5, 0, 0.5, root, function()
			box(root, "StatueBody", x, PY + 11, -57.5, 7, 12, 5, STONE_L, Enum.Material.Slate)
			box(root, "StatueHead", x, PY + 18.5, -57.5, 4.4, 4.2, 4.4, STONE_L, Enum.Material.Slate)
			box(root, "StatueBeard", x, PY + 16, -55, 3.6, 4.5, 1.2, STONE_L, Enum.Material.Slate)
			box(root, "StatueHelm", x, PY + 21, -57.5, 5, 1.6, 5, STONE, Enum.Material.Slate)
			box(root, "StatueSnow", x, PY + 22, -57.5, 4.6, 0.7, 4.6, SNOW, Enum.Material.Snow)
		end)
	end
	-- fence and guard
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
	local c1 = box(root, "CrateA", 31, 2.6, -14, 5.4, 5.2, 5.4, WOOD, Enum.Material.WoodPlanks, 0.3)
	box(root, "CrateABand", 31, 2.6, -14, 5.6, 0.5, 5.6, WOOD_D, Enum.Material.Wood, 0.3)
	box(root, "CrateB", 31.6, 7.5, -13.6, 5, 4.8, 5, WOOD, Enum.Material.WoodPlanks, 0.15)
	box(root, "CrateBSnow", 31.6, 10, -13.6, 5.2, 0.7, 5.2, SNOW, Enum.Material.Snow, 0.15)
	box(root, "CrateC", 36, 2.2, -10.5, 4.6, 4.4, 4.6, WOOD, Enum.Material.WoodPlanks, -0.2)
	box(root, "Barrel", 26.5, 2.4, -10, 4.2, 4.8, 4.2, WOOD, Enum.Material.Wood, 0.8)
	box(
		root,
		"BarrelBand1",
		26.5,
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
		26.5,
		3.6,
		-10,
		4.5,
		0.4,
		4.5,
		Color3.fromRGB(60, 60, 70),
		Enum.Material.Metal,
		0.8
	)
	box(root, "BarrelSnow", 26.5, 4.9, -10, 3.6, 0.5, 3.6, SNOW, Enum.Material.Snow, 0.8)
	box(root, "Sack", 38.5, 2, -16, 3.6, 4, 3.4, Color3.fromRGB(196, 168, 118), Enum.Material.Fabric, 0.4)
	box(
		root,
		"SackTop",
		38.5,
		4.4,
		-16,
		1.6,
		1.4,
		1.6,
		Color3.fromRGB(196, 168, 118),
		Enum.Material.Fabric,
		0.4
	)
	box(root, "PickHandle", 35, 3.4, -8, 0.5, 6.4, 0.5, WOOD, Enum.Material.Wood, 0, math.rad(-20))
	box(
		root,
		"PickHead",
		35.5,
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
	-- boulders along the raised banks
	for _, step in STEPS do
		local top = step[3] + 4
		if top > 1 then
			for z = step[1] + 2, step[2], 5 do
				rock(RIVER.x0 - 3, z, rnd(5, 8), root, top - 2)
				rock(RIVER.x1 + 3, z + 2, rnd(4, 7), root, top - 2)
			end
		end
	end
	-- rocky spring at the river head: small ridge modules
	ridge(root, 4, RIVER.x0 + 4, -66, -2, 0.55, 0.4)
	ridge(root, 1, RIVER.x1 - 6, -68, -2, 0.45, -0.3)
	-- boulders in the water
	for _ = 1, 9 do
		local x, z = rnd(RIVER.x0 + 3, RIVER.x1 - 3), rnd(-30, 40)
		local floor = 4
		for _, step in STEPS do
			if z >= step[1] and z <= step[2] then
				floor = step[3]
			end
		end
		rock(x, z, rnd(3, 5), root, floor + 2)
	end
end

local function fortress(root)
	-- castle wall on the left, facing the road (+X): wall and tower modules, a fire on the middle tower
	local X, SCALE = -66, 0.75
	for i = 0, 10 do
		local z = -30 - i * 12
		if i % 5 == 0 then
			zk("env-toypeak-castle-tower-a", X, 0, z, math.pi / 2, SCALE, root)
		else
			zk("env-toypeak-castle-wall-a", X, 0, z, math.pi / 2, SCALE, root)
		end
	end
	zk("env-toypeak-turret-a", X - 10, 0, -96, math.pi / 2, 0.7, root)
	if zk("env-toydwarf-brazier", X, 23, -54, 0, 1.3, root) then
		flames(root, X, 29, -54, 4.5, true)
	end
	for _, side in { -1, 1 } do
		flames(root, 6 + side * 10.5, 8.2, -61, 1.1, false)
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

-- A scene model without the terrain marker is not proven to be ours: error text, else nil.
local function foreignScene(): string?
	if workspace:FindFirstChild(SCENE) and not ServerStorage:FindFirstChild(MARKER) then
		return `Workspace.{SCENE} exists without ServerStorage.{MARKER}, so it is not proven to be ours: nothing changed`
	end
	return nil
end

-- Clears the terrain first, then the model, the marker last: a failed clear keeps the proof of ownership.
-- Without the marker it does nothing.
local function cleanup(): boolean
	local model, marker = workspace:FindFirstChild(SCENE), ServerStorage:FindFirstChild(MARKER)
	if marker == nil then
		return false
	end
	clearTerrain()
	if model then
		model:Destroy()
	end
	marker:Destroy()
	return model ~= nil
end

function M.remove()
	local foreign = foreignScene()
	if foreign then
		return { ok = false, removed = false, cleared = false, error = foreign }
	end
	if not ServerStorage:FindFirstChild(MARKER) then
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
	local foreign = foreignScene()
	if foreign then
		return { ok = false, error = foreign }
	end
	if not ServerStorage:FindFirstChild(MARKER) then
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
					.. ") and there is no terrain marker of ours: nothing changed",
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
		gateSteps(root)
		gate(root)
		props(root)
		riverBanks(root)
		fortress(root)
		forestNear(root)
		dwarf(root, 3, 0.5, -6, 0, true)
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
	cam.FieldOfView = 60
	cam.CFrame = CFrame.lookAt(Vector3.new(OX + 12, 15, 24), Vector3.new(OX - 12, 14, -60))
	return true
end

-- cold blue evening with warm lantern lights; saves what it changes --------------------------------------------------
local LIGHT = {
	ClockTime = 17.1,
	Brightness = 1.05,
	Ambient = Color3.fromRGB(86, 94, 132),
	OutdoorAmbient = Color3.fromRGB(122, 134, 178),
	ColorShift_Top = Color3.fromRGB(226, 190, 196),
	ExposureCompensation = -0.55,
	EnvironmentDiffuseScale = 1,
	EnvironmentSpecularScale = 0.5,
}
local EFFECTS = {
	{
		"Atmosphere",
		{
			Density = 0.26,
			Offset = 0.1,
			Color = Color3.fromRGB(176, 180, 232),
			Decay = Color3.fromRGB(122, 112, 176),
			Glare = 0.2,
			Haze = 1,
		},
	},
	{ "Sky", { CelestialBodiesShown = true } },
	{
		"ColorCorrectionEffect",
		{ Brightness = 0.02, Contrast = 0.1, Saturation = 0.12, TintColor = Color3.fromRGB(236, 238, 255) },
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
