--!nocheck
-- Dwarf viaduct bridge scene (VR test): paved bridge deck over a gorge with a rune shrine, a far gate, a crag castle and two
-- waterfalls, built in Edit mode at X=5000, Z=0 as one Model Workspace.DwarfBridgeScene. Everything anchored. Run in the
-- command bar of the saved test place:
--   local T = loadstring(<this file>)() ; print(T.build()) ; T.shot()      -- later: T.restoreCamera() ; T.remove()
-- Lighting: this tool changes none. The prototype screenshot used mood() of vr_dwarf_gate_scene.luau (undo: its unmood()).
-- Sources: bridge, castle and lamp modules from ServerStorage.ZwergenBaukasten (vr_dwarf_kit_library.luau; a missing module
-- is left out), snow rocks from ServerStorage.VR_ToyDwarfLib, pines and the snow ridges ENV-706..709 with InsertService
-- (missing: Parts instead). Ridges are cached in ServerStorage.RidgeLib, shared with the gate scene; remove() keeps it.
-- Fallbacks and errors are listed in the build report.
-- Status: 2026-12-29, throwaway scratch place (deleted afterwards): the cc1c49e9 version built with ok=true, no errors or
-- fallbacks. Not walk-tested; the newest edit (shrine landing, six steps, parapet opening, hero yaw) was not run in Studio.
-- Also tested on lune stubs. The ridges have no collision.
-- Water is Terrain water plus particle emitters, fire and smoke are emitters. Terrain lives only in REGION (4 stud grid,
-- clear of the gate scene at X=3000); remove() clears exactly that box, and only with proof of ownership: the marker
-- ServerStorage.DwarfBridgeTerrainMarker, set before the first fill. A Workspace.DwarfBridgeScene without the marker is not
-- ours: build() and remove() refuse and change nothing. build() also refuses when the box holds terrain without the marker.
local M = {}

local ServerStorage = game:GetService("ServerStorage")
local InsertService = game:GetService("InsertService")

local SCENE, LIB, KIT = "DwarfBridgeScene", "VR_ToyDwarfLib", "ZwergenBaukasten"
local MARKER, CAMERA_BACKUP = "DwarfBridgeTerrainMarker", "DwarfBridgeCameraBackup"
local OX = 5000
local DECK = 22 -- top of the bridge
local PINES = { 116196814404331, 93009795501826, 110407609743758 }
local RIDGE_IDS = { 72058334050157, 87289802036224, 91997393184823, 139353437960604 } -- ENV-706..709
local REGION = { x0 = OX - 200, x1 = OX + 200, y0 = -24, y1 = 48, z0 = -272, z1 = 64 }

local STONE = Color3.fromRGB(96, 98, 116)
local STONE_D = Color3.fromRGB(72, 74, 92)
local STONE_L = Color3.fromRGB(118, 120, 138)
local SNOW = Color3.fromRGB(240, 245, 252)
local GOLD = Color3.fromRGB(240, 178, 60)
local NAVY = Color3.fromRGB(32, 50, 112)
local IRON = Color3.fromRGB(60, 62, 76)
local WOOD_D = Color3.fromRGB(94, 60, 34)
local RED = Color3.fromRGB(176, 40, 44)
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

local function failed(name: string, err: any)
	S.errors[name] = string.sub(tostring(err), 1, 120)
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

-- ---------------------------------------------------------------------------------------------- sources

-- Clones `source` into `parent` and lets `seat` place it. Nil when there is no source or placing it fails (recorded).
local function clonePiece(name: string, source: any, parent: any, seat: (any) -> ()): any
	if source == nil then
		return nil
	end
	local made
	local ok, err = pcall(function()
		made = source:Clone()
		made.Parent = parent
		seat(made)
	end)
	if ok then
		return made
	end
	if made then
		made:Destroy()
	end
	failed(name, err)
	return nil
end

-- Uploaded model `id`; a failed load is recorded under `name` and tried once per build.
local function load(name: string, id: number): any
	if S.errors[name] then
		return nil
	end
	local ok, result = pcall(function()
		return InsertService:LoadAsset(id)
	end)
	if ok and result then
		return result
	end
	failed(name, if ok then "LoadAsset returned nothing" else result)
	return nil
end

-- A module of the dwarf kit library with the middle of its bounding box over (cx, cz) and its underside at `bottom`.
-- Nil (recorded, no Part stand-in) when missing.
local function place(name: string, cx, bottom, cz, yaw, scale, parent): any
	local library = ServerStorage:FindFirstChild(KIT)
	local source = library and library:FindFirstChild(name, true)
	local made = clonePiece(name, source, parent, function(m)
		if scale ~= 1 then
			m:ScaleTo(scale)
		end
		m:PivotTo(CFrame.Angles(0, yaw, 0))
		local cf, size = m:GetBoundingBox()
		m:PivotTo(m:GetPivot() + (Vector3.new(OX + cx, bottom + size.Y / 2, cz) - cf.Position))
	end)
	if made == nil then
		fallback(name)
	end
	return made
end

-- Snowy pine: upload when loadable (scaled to `height`), else a blocky Part tree with snow on the tiers.
local function pine(x, z, height, parent, y)
	local id = PINES[1 + (S.pineCount % #PINES)]
	S.pineCount += 1
	S.pines[id] = S.pines[id] or load("pine " .. id, id)
	local made = clonePiece("pine placement", S.pines[id], parent, function(m)
		anchorAll(m)
		local _, size = m:GetBoundingBox()
		m:ScaleTo(height / math.max(size.Y, 0.1))
		m:PivotTo(m:GetPivot() * CFrame.Angles(0, rnd(0, 6.28), 0))
		local cf, scaled = m:GetBoundingBox()
		m:PivotTo(m:GetPivot() + Vector3.new(OX + x - cf.X, y - (cf.Y - scaled.Y / 2), z - cf.Z))
	end)
	if made then
		return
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

local function rock(x, z, size, parent)
	local yaw = rnd(0, 6.28)
	local name = if size > 7 then "env-toydwarf-rock-snow-large" else "env-toydwarf-rock-snow-small"
	local library = ServerStorage:FindFirstChild(LIB)
	local source = library and library:FindFirstChild(name)
	local made = clonePiece(name, source, parent, function(m)
		anchorAll(m)
		m:ScaleTo(size / 14)
		m:PivotTo(CFrame.new(OX + x, 0, z) * CFrame.Angles(0, yaw, 0))
	end)
	if made then
		return
	end
	fallback(name)
	box(parent, "Rock", x, size * 0.4, z, size, size * 0.8, size * 0.85, STONE, Enum.Material.Slate, yaw)
	box(
		parent,
		"RockSnow",
		x,
		size * 0.82,
		z,
		size * 0.9,
		size * 0.22,
		size * 0.76,
		SNOW,
		Enum.Material.Snow,
		yaw
	)
end

-- Snow ridge n (1..4 = ENV-706..709) from ServerStorage.RidgeLib, loaded into it on first use. No collision.
local function ridge(root, n, x, z, base, scale, yaw)
	local name = "ENV" .. (705 + n)
	local cache = ServerStorage:FindFirstChild("RidgeLib")
	local source = cache and cache:FindFirstChild(name)
	if source == nil then
		source = load(name, RIDGE_IDS[n])
		if source then
			source.Name = name
			source.Parent = cache or new("Folder", { Name = "RidgeLib" }, ServerStorage)
		end
	end
	local made = clonePiece("ridge " .. name, source, root, function(m)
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
	if made then
		return
	end
	fallback("ridge")
	local side = 40 * scale
	box(root, "Ridge", x, base + side / 2, z, side, side, side, STONE_D, Enum.Material.Slate, yaw)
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

local function flames(parent, cx, cy, cz, size)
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
	local function piece(name, off, size, color, material, roll)
		new("Part", {
			Name = name,
			Anchored = true,
			Size = size,
			CFrame = c * CFrame.new(off) * CFrame.Angles(0, 0, roll or 0),
			Color = color,
			Material = material,
			CanCollide = false,
		}, m)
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
end

-- The walking dwarf of the picture, front is local -Z.
local function dwarf(parent, x, y, z, yaw)
	local m = new("Model", { Name = "HeroDwarf" }, parent)
	local c = CFrame.new(OX + x, y, z) * CFrame.Angles(0, yaw, 0)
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
	piece("Hair", Vector3.new(0, 7.4, 1.4), Vector3.new(2.8, 2.8, 0.9), hair)
	piece("Braid", Vector3.new(0.7, 5.2, 1.5), Vector3.new(0.8, 3.4, 0.8), hair)
	piece("Scarf", Vector3.new(0, 5.7, 0.3), Vector3.new(3.4, 1, 2.8), RED, Enum.Material.Fabric)
	piece("Cape", Vector3.new(0, 3.4, 1.3), Vector3.new(3.4, 3.4, 0.4), RED, Enum.Material.Fabric)
	piece("ArmL", Vector3.new(-2.6, 4.4, -0.8), Vector3.new(1.5, 3.2, 1.5), coat, nil, math.rad(-25))
	piece("ArmR", Vector3.new(2.6, 4.4, 0.8), Vector3.new(1.5, 3.2, 1.5), coat, nil, math.rad(25))
end

-- ---------------------------------------------------------------------------------------------- scene parts

local function deck(root)
	-- five viaduct bays with piers, two spans side by side
	for i = 0, 4 do
		local z = 32 - i * 32
		for _, x in { -8.4, 8.4 } do
			place("env-toydwarf-viaduct-span", x, DECK - 21.4, z, math.pi / 2, 1, root)
		end
		for _, x in { -9, 9 } do
			place("env-toydwarf-viaduct-pier", x, DECK - 23, z - 16, math.pi / 2, 1, root)
		end
	end
	box(root, "DeckBase", 0, DECK - 0.3, -32, 33, 0.8, 164, STONE, Enum.Material.Slate)
	-- landing in the parapet opening to the shrine steps: x -16..-19.5, z -49..-15, top at DECK + 0.1 like the deck base
	box(root, "ShrineLanding", -17.75, DECK - 0.3, -32, 3.5, 0.8, 34, STONE, Enum.Material.Slate)
	local row = 0
	for z = 46, -110, -8 do
		for _, x in { -12, -4, 4, 12 } do
			local yaw = if row % 2 == 0 then 0 else math.pi
			local tile = place("env-toydwarf-tile-paving", x, DECK, z, yaw, 1, root)
			if tile then
				for _, p in tile:GetDescendants() do
					if p:IsA("BasePart") then
						p.Color = Color3.fromRGB(150, 146, 152)
					end
				end
			end
		end
		row += 1
	end
	for _, side in { -1, 1 } do
		local x = side * 16.6
		for z = 40, -104, -16 do
			-- left side: the shrine steps (z -42..-26) open the parapet at z -24 and -40; the landing replaces it
			if not (side == -1 and (z == -24 or z == -40)) then
				place("env-toydwarf-parapet-straight", x, DECK, z, math.pi / 2, 1.15, root)
				banner(root, side * 14.9, DECK + 0.6, z, -side * math.pi / 2, 3, 6)
			end
			-- the merlon at z-8 stays except in the opening (z -32); the one at z -48 carries a deck lamp
			if not (side == -1 and z == -24) then
				box(root, "Merlon", x, DECK + 2.8, z - 8, 3.2, 5.6, 3.2, STONE_L, Enum.Material.Slate)
				box(root, "MerlonSnow", x, DECK + 5.9, z - 8, 3.5, 0.7, 3.5, SNOW, Enum.Material.Snow)
			end
		end
		for z = 24, -104, -32 do
			if place("env-toydwarf-lamp-post", x, DECK + 5.6, z - 8, 0, 0.4, root) then
				light(fxPart(root, "LampLight", side * 15.5, DECK + 9, z - 8, 1, 1, 1), WARM, 16, 1.6)
			end
		end
		for z = 44, -108, -6 do
			local drift = box(
				root,
				"Drift",
				side * rnd(13.6, 14.8),
				DECK + 0.45,
				z,
				rnd(2, 3.5),
				0.4,
				rnd(3, 6),
				SNOW,
				Enum.Material.Snow,
				rnd(-0.4, 0.4)
			)
			drift.CanCollide = false
		end
	end
end

local function shrine(root)
	-- rune shrine with brazier, left of the deck, up a flight of steps
	local X, Z = -34, -34
	box(root, "ShrineBase", X, DECK / 2 - 0.5, Z, 30, DECK - 1, 30, STONE_D, Enum.Material.Slate)
	-- six steps between the landing edge (x -19.5) and the floor edge (x -25) make seven equal rises from the landing top
	-- (DECK + 0.1) to the floor top (DECK + 6.8); each step is a block from below the landing up to its tread
	local top = DECK + 6.8
	local rise = (top - (DECK + 0.1)) / 7
	local depth = 5.5 / 6
	for i = 1, 6 do
		local tread = DECK + 0.1 + i * rise
		local bottom = DECK - 0.7
		box(
			root,
			"ShrineStep",
			-19.5 - (i - 0.5) * depth,
			(tread + bottom) / 2,
			Z,
			depth,
			tread - bottom,
			16,
			STONE_L,
			Enum.Material.Concrete
		)
	end
	box(root, "ShrineFloor", X - 2, top - 3.4, Z, 22, 6.8, 26, STONE, Enum.Material.Concrete)
	place("env-toypeak-gate-slot-a", X - 7, top, Z, math.pi / 2, 0.55, root)
	if place("env-toydwarf-brazier", X + 1, top, Z, 0, 1, root) then
		flames(root, X + 1, top + 9, Z, 3)
	end
	box(root, "ShrineRoof", X - 7, top + 27.5, Z, 9.6, 2, 36, STONE_D, Enum.Material.Slate)
	box(root, "ShrineRoofSnow", X - 7, top + 29.6, Z, 10.6, 1.2, 38.6, SNOW, Enum.Material.Snow)
	for _, dz in { -10, 10 } do
		banner(root, X + 2, top + 13, Z + dz, math.pi / 2, 4, 8)
		place("env-toydwarf-lamp-post", -19, DECK, Z + dz, 0, 0.75, root)
	end
end

local function farGate(root)
	-- gate with a closed portcullis at the end of the deck, a tower on either side
	place("env-toypeak-gate-slot-a", 0, DECK, -116, 0, 0.62, root)
	for i = -4, 4 do
		box(root, "PortBar", i * 1.5, DECK + 6.5, -115, 0.45, 13, 0.45, IRON, Enum.Material.Metal)
	end
	for i = 1, 5 do
		box(root, "PortRail", 0, DECK + i * 2.4, -114.8, 13.4, 0.4, 0.5, IRON, Enum.Material.Metal)
	end
	for _, side in { -1, 1 } do
		place("env-toypeak-castle-tower-a", side * 24, 0, -120, 0, 0.75, root)
		banner(root, side * 10.5, DECK + 9, -112, 0, 3.4, 7)
		place("env-toydwarf-lamp-post", side * 12, DECK, -106, 0, 0.8, root)
	end
end

local function crag(root)
	-- small castle with a smoking chimney on a crag behind the gate
	local X, Z, Y = 20, -168, 56
	ridge(root, 2, X + 6, Z - 12, -12, 1.35, 0.2)
	box(root, "CragRock", X, Y / 2 - 4, Z, 26, Y - 4, 24, STONE, Enum.Material.Slate)
	box(root, "CragTop", X, Y - 5, Z, 36, 3, 32, SNOW, Enum.Material.Snow)
	place("env-toypeak-turret-a", X - 3, Y - 4, Z, 0, 0.45, root)
	place("env-toypeak-castle-tower-a", X + 9, Y - 4, Z - 4, 0, 0.45, root)
	box(root, "Chimney", X + 9, Y + 18, Z - 4, 3, 8, 3, STONE_D, Enum.Material.Slate)
	flames(root, X + 9, Y + 23, Z - 4, 1.4)
	for _, dx in { -17, 17 } do
		banner(root, X + dx, Y + 5, Z + 16, 0, 3.6, 9)
	end
end

local function bigFall(root, x, top, z, width)
	-- moving water: a terrain water core plus falling streaks and spray (no visible parts)
	terrainBlock(Enum.Material.Water, x - width / 2 + 1, x + width / 2 - 1, 0, top, z - 5, z - 1)
	terrainBlock(Enum.Material.Water, x - width / 2, x + width / 2, top - 3, top + 1, z - 16, z - 1)
	local life = math.sqrt(top / 18)
	for k, layer in { { 1, 0, 1.6 }, { 0.6, 0.8, 1.1 }, { 0.3, 1.4, 0.7 } } do
		local share, forward, size = layer[1], layer[2], layer[3]
		local edge = fxPart(root, "BigFallFx", x + (k - 2) * 1.5, top, z + forward, width * share, 0.4, 0.6)
		new("ParticleEmitter", {
			Texture = SMOKE_TEX,
			Rate = 160 * share,
			Lifetime = NumberRange.new(life, life + 0.15),
			Speed = NumberRange.new(0.5, 1.5),
			EmissionDirection = Enum.NormalId.Bottom,
			Acceleration = Vector3.new(0, -36, 0),
			Orientation = Enum.ParticleOrientation.FacingCameraWorldUp,
			Size = seq({ { 0, 2 * size }, { 1, 3.2 * size } }),
			Squash = seq({ { 0, 1.2 }, { 1, 1.8 } }),
			Transparency = seq({ { 0, 0.15 }, { 0.85, 0.3 }, { 1, 1 } }),
			Color = ColorSequence.new(Color3.fromRGB(225, 244, 255)),
			LightEmission = 0.3,
			Shape = Enum.ParticleEmitterShape.Box,
			ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
		}, edge)
	end
	waterfall(root, x, 3, 0, z + 3, width + 6)
end

local function cliffs(root)
	-- gorge walls and the far range: ridge number, x, z, base, scale, yaw
	for _, r in
		{
			{ 4, -74, 6, -14, 1.2, 1.5 },
			{ 1, -82, -48, -12, 1.5, 0.3 },
			{ 3, -96, -104, -10, 1.7, -0.2 },
			{ 2, 66, 10, -14, 1.1, -1.5 },
			{ 3, 82, -30, -14, 1.3, -0.4 },
			{ 1, 72, -122, -14, 1.2, 0.8 },
			{ 4, 88, -150, -10, 2.0, -0.6 },
			{ 2, -130, -150, -10, 2.2, 0.5 },
			{ 3, 30, -215, -10, 2.6, 0 },
			{ 1, -90, -250, -10, 2.8, 0.2 },
			{ 2, 140, -230, -10, 2.6, -0.3 },
			{ 4, -150, -40, -10, 1.8, 1.4 },
			{ 1, 150, -60, -10, 1.8, -1.4 },
		}
	do
		ridge(root, r[1], r[2], r[3], r[4], r[5], r[6])
	end
	for _ = 1, 26 do
		local side = if rnd(0, 1) < 0.5 then -1 else 1
		local z = rnd(-130, 40)
		rock(side * rnd(34, 52), z, rnd(6, 13), root)
	end
	for _ = 1, 34 do
		local side = if rnd(0, 1) < 0.5 then -1 else 1
		pine(side * rnd(48, 66), rnd(-130, 40), rnd(12, 22), root, rnd(0, 6))
	end
	-- the far fall left of the gate
	waterfall(root, -30, 46, 0, -150, 14)
	ridge(root, 2, -52, -170, -6, 1.25, 0.1)
	ridge(root, 4, -8, -186, -6, 1.2, -0.1)
	box(root, "FallLedge", -30, 45, -158, 18, 3, 14, STONE, Enum.Material.Slate)
	box(root, "FallLedgeSnow", -30, 47, -160, 18, 1, 10, SNOW, Enum.Material.Snow)
	-- the big fall right of the bridge: it pours out of the rock modules into the gorge
	ridge(root, 2, 46, -96, -8, 1.25, -0.4)
	ridge(root, 4, 58, -76, -10, 1.0, -1.2)
	bigFall(root, 32, 40, -74, 11)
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
	S = { fallbacks = {}, errors = {}, pines = {}, pineCount = 0 }
	seed = 20261229
	local ok, err = pcall(function()
		terrainBlock(Enum.Material.Snow, -190, 190, -20, -8, -270, 60)
		terrainBlock(Enum.Material.Water, -60, 60, -8, 0, -200, 60) -- the river in the gorge
		deck(root)
		shrine(root)
		farGate(root)
		crag(root)
		cliffs(root)
		dwarf(root, -2, DECK + 0.6, 18, 0)
	end)
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	local report: any = {
		ok = ok,
		error = if ok then nil else tostring(err),
		fallbacks = S.fallbacks,
		errors = S.errors,
		parts = #root:GetDescendants(),
	}
	S = nil
	if not ok then
		local cleaned, cleanErr = pcall(cleanup)
		if not cleaned then
			report.cleanupError = tostring(cleanErr) -- the marker stays, so remove() can retry
		end
	end
	return report
end

-- Hero camera: on the deck behind the walking dwarf, shrine left, far gate ahead, big fall right. Saves the camera once.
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
	cam.FieldOfView = 70
	cam.CFrame = CFrame.lookAt(Vector3.new(OX + 5, DECK + 15, 40), Vector3.new(OX - 5, DECK + 9, -40))
	return true
end

-- Puts back the camera that shot() saved; false when there is nothing to restore.
function M.restoreCamera(): boolean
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

return M
