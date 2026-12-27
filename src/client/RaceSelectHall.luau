--[[
	Eldoria - race selection hall: the castle hall behind the large figure of the race selection screen.

	ModuleScript used by EldoriaRaceUI.client.luau. build(parent) fills a ViewportFrame (or any container) with
	Anchored Parts only: stone walls with an arched window, blue banners with a gold emblem, lanterns, a weapon rack
	with swords, an armour stand, a barrel, a carpet. No uploaded or loaded assets, no lights (a ViewportFrame
	renders none) and no SurfaceGuis (they do not render there): glow is faked with Neon and transparent parts.
	aim(camera, ...) places the camera so that a figure standing at the origin (feet on the floor, facing -Z)
	fills a screen region; the camera never turns, only moves, so every region of the screen shows hall.

	Coordinates: the figure stands at x = 0, z = 0, the back wall is at z = WALL_Z, the camera looks along +Z.
	"sx" is the screen-right coordinate at the wall (world x = -sx). Studio rendering is UNVERIFIED.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RaceSelectLayout = require(ReplicatedStorage.Eldoria.RaceSelectLayout)

local RaceSelectHall = {}

RaceSelectHall.FIELD_OF_VIEW = 40

local WALL_Z = 10 -- front face of the back wall

local STONE = Color3.fromRGB(112, 102, 96)
local STONE_DARK = Color3.fromRGB(78, 70, 68)
local MORTAR = Color3.fromRGB(58, 52, 50)
local WOOD = Color3.fromRGB(118, 78, 44)
local WOOD_DARK = Color3.fromRGB(72, 48, 30)
local IRON = Color3.fromRGB(48, 46, 50)
local STEEL = Color3.fromRGB(176, 180, 190)
local NAVY = Color3.fromRGB(30, 42, 108)
local GOLD = Color3.fromRGB(226, 174, 54)
local FLOOR = Color3.fromRGB(92, 84, 78)
local FLAME = Color3.fromRGB(255, 176, 72)

local function part(
	parent: Instance,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	transparency: number?
): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Transparency = transparency or 0
	p.Parent = parent
	return p
end

-- A part standing at screen-right coordinate sx (world x = -sx).
local function at(sx: number, y: number, z: number): CFrame
	return CFrame.new(-sx, y, z)
end

-- A cylinder whose axis runs along world Y (upright) or Z (a disc facing the camera).
local function cylinder(
	parent: Instance,
	diameter: number,
	length: number,
	cframe: CFrame,
	color: Color3,
	axis: string,
	material: Enum.Material?,
	transparency: number?
): Part
	local p = part(parent, Vector3.new(length, diameter, diameter), cframe, color, material, transparency)
	p.Shape = Enum.PartType.Cylinder
	-- A cylinder's axis is its X axis: turn it up for "y" and towards the viewer for "z".
	if axis == "y" then
		p.CFrame = cframe * CFrame.Angles(0, 0, math.rad(90))
	else
		p.CFrame = cframe * CFrame.Angles(0, math.rad(90), 0)
	end
	return p
end

local function ball(
	parent: Instance,
	diameter: number,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?
)
	local p = part(parent, Vector3.new(diameter, diameter, diameter), cframe, color, material)
	p.Shape = Enum.PartType.Ball
	return p
end

-- A flat gold diamond (a square turned 45 degrees) facing the camera.
local function diamond(parent: Instance, side: number, cframe: CFrame, color: Color3): Part
	return part(
		parent,
		Vector3.new(side, side, 0.06),
		cframe * CFrame.Angles(0, 0, math.rad(45)),
		color,
		Enum.Material.SmoothPlastic
	)
end

local function glow(parent: Instance, diameter: number, cframe: CFrame, transparency: number)
	local halo = cylinder(parent, diameter, 0.04, cframe, FLAME, "z", Enum.Material.Neon, transparency)
	return halo
end

local function buildWall(parent: Instance)
	-- Mortar behind everything, stone blocks in front in running bond (the window pane sits in front of them).
	part(parent, Vector3.new(160, 60, 2), CFrame.new(0, 24, WALL_Z + 1.2), MORTAR, Enum.Material.Concrete)
	local random = Random.new(7)
	local rowHeight, blockWidth = 1.5, 3
	for row = 0, 11 do
		local offset = if row % 2 == 0 then 0 else blockWidth / 2
		for column = -9, 9 do
			local sx = column * blockWidth + offset
			local y = row * rowHeight + rowHeight / 2 - 0.5
			do
				local shade = random:NextNumber(-10, 10)
				local color = Color3.fromRGB(
					math.clamp(112 + shade, 0, 255),
					math.clamp(102 + shade, 0, 255),
					math.clamp(96 + shade, 0, 255)
				)
				part(
					parent,
					Vector3.new(blockWidth - 0.14, rowHeight - 0.14, 0.5),
					at(sx, y, WALL_Z - 0.2),
					color,
					Enum.Material.Cobblestone
				)
			end
		end
	end
	-- A heavy beam under the ceiling and a stone pillar either side of the window area.
	part(parent, Vector3.new(160, 0.9, 1.2), CFrame.new(0, 13.2, WALL_Z - 0.8), WOOD_DARK, Enum.Material.Wood)
	part(
		parent,
		Vector3.new(160, 0.5, 1.4),
		CFrame.new(0, 12.6, WALL_Z - 0.9),
		STONE_DARK,
		Enum.Material.Cobblestone
	)
end

local function buildWindow(parent: Instance, sx: number)
	local width, rectHeight, bottom = 3.8, 5.6, 2.8
	local top = bottom + rectHeight
	-- Stone surround: a block and an arch disc, a little larger than the glass.
	part(
		parent,
		Vector3.new(width + 1.2, rectHeight, 0.5),
		at(sx, bottom + rectHeight / 2, WALL_Z - 0.55),
		STONE_DARK,
		Enum.Material.Cobblestone
	)
	cylinder(parent, width + 1.2, 0.5, at(sx, top, WALL_Z - 0.55), STONE_DARK, "z", Enum.Material.Cobblestone)
	part(
		parent,
		Vector3.new(width + 2, 0.5, 0.7),
		at(sx, bottom - 0.25, WALL_Z - 0.7),
		STONE,
		Enum.Material.Cobblestone
	)
	-- Sky: a pale lower band and a bluer upper one, in front of the surround.
	local skyZ = WALL_Z - 1
	part(
		parent,
		Vector3.new(width, rectHeight / 2, 0.1),
		at(sx, bottom + rectHeight / 4, skyZ),
		Color3.fromRGB(206, 226, 242),
		Enum.Material.SmoothPlastic
	)
	part(
		parent,
		Vector3.new(width, rectHeight / 2, 0.1),
		at(sx, bottom + rectHeight * 0.75, skyZ),
		Color3.fromRGB(148, 188, 232),
		Enum.Material.SmoothPlastic
	)
	cylinder(
		parent,
		width,
		0.1,
		at(sx, top, skyZ),
		Color3.fromRGB(128, 172, 226),
		"z",
		Enum.Material.SmoothPlastic
	)
	-- Distant castle: two towers with wedge roofs and a wall, muted blue-grey.
	local far = Color3.fromRGB(128, 140, 170)
	local roof = Color3.fromRGB(82, 96, 140)
	local farZ = skyZ - 0.1
	part(
		parent,
		Vector3.new(2.6, 0.9, 0.05),
		at(sx + 0.1, bottom + 0.45, farZ),
		far,
		Enum.Material.SmoothPlastic
	)
	for _, tower in ipairs({ { dx = -0.7, h = 2.2 }, { dx = 0.9, h = 1.6 } }) do
		local x = sx + tower.dx
		part(
			parent,
			Vector3.new(0.6, tower.h, 0.05),
			at(x, bottom + tower.h / 2, farZ),
			far,
			Enum.Material.SmoothPlastic
		)
		local left = Instance.new("WedgePart")
		left.Anchored, left.CanCollide, left.CanQuery, left.CanTouch, left.CastShadow =
			true, false, false, false, false
		left.Size = Vector3.new(0.05, 0.8, 0.35)
		left.Color = roof
		left.CFrame = at(x - 0.15, bottom + tower.h + 0.4, farZ) * CFrame.Angles(0, math.rad(90), 0)
		left.Parent = parent
		local right = left:Clone()
		right.CFrame = at(x + 0.15, bottom + tower.h + 0.4, farZ) * CFrame.Angles(0, math.rad(-90), 0)
		right.Parent = parent
	end
	-- Mullions: one upright, two bars, and the arch rib.
	local barZ = WALL_Z - 1.15
	part(
		parent,
		Vector3.new(0.16, rectHeight + width / 2, 0.12),
		at(sx, bottom + (rectHeight + width / 2) / 2, barZ),
		WOOD_DARK,
		Enum.Material.Wood
	)
	for _, y in ipairs({ bottom + rectHeight * 0.38, bottom + rectHeight * 0.76 }) do
		part(parent, Vector3.new(width, 0.14, 0.12), at(sx, y, barZ), WOOD_DARK, Enum.Material.Wood)
	end
end

local function buildBanner(parent: Instance, sx: number, topY: number, width: number, length: number)
	local z = WALL_Z - 1
	part(parent, Vector3.new(width + 1, 0.22, 0.22), at(sx, topY, z - 0.1), WOOD_DARK, Enum.Material.Wood)
	ball(parent, 0.4, at(sx - (width + 1) / 2, topY, z - 0.1), GOLD, Enum.Material.SmoothPlastic)
	ball(parent, 0.4, at(sx + (width + 1) / 2, topY, z - 0.1), GOLD, Enum.Material.SmoothPlastic)
	local clothTop = topY - 0.15
	-- Gold trim first (slightly larger, behind), then the navy cloth in front.
	part(
		parent,
		Vector3.new(width + 0.3, length, 0.05),
		at(sx, clothTop - length / 2, z),
		GOLD,
		Enum.Material.SmoothPlastic
	)
	local tipSide = (width + 0.3) * 0.7071
	diamond(parent, tipSide, at(sx, clothTop - length, z), GOLD)
	part(
		parent,
		Vector3.new(width, length, 0.07),
		at(sx, clothTop - length / 2, z - 0.02),
		NAVY,
		Enum.Material.Fabric
	)
	diamond(parent, width * 0.7071, at(sx, clothTop - length, z - 0.02), NAVY).Size =
		Vector3.new(width * 0.7071, width * 0.7071, 0.07)
	-- Emblem: a gold diamond with a navy centre, a crown bar above and a vertical line.
	local emblemY = clothTop - length * 0.42
	diamond(parent, width * 0.62, at(sx, emblemY, z - 0.07), GOLD)
	diamond(parent, width * 0.34, at(sx, emblemY, z - 0.1), NAVY)
	diamond(parent, width * 0.16, at(sx, emblemY, z - 0.13), GOLD)
	part(
		parent,
		Vector3.new(width * 0.5, 0.12, 0.06),
		at(sx, emblemY + width * 0.4, z - 0.07),
		GOLD,
		Enum.Material.SmoothPlastic
	)
	part(
		parent,
		Vector3.new(0.1, length * 0.2, 0.06),
		at(sx, clothTop - length * 0.85, z - 0.07),
		GOLD,
		Enum.Material.SmoothPlastic
	)
end

local function buildLantern(parent: Instance, sx: number, y: number)
	local z = WALL_Z - 1.4
	part(parent, Vector3.new(0.12, 0.12, 1.2), at(sx, y + 0.9, WALL_Z - 0.9), IRON, Enum.Material.Metal)
	part(parent, Vector3.new(0.9, 0.16, 0.9), at(sx, y + 0.55, z), IRON, Enum.Material.Metal)
	part(parent, Vector3.new(0.7, 0.9, 0.7), at(sx, y, z), FLAME, Enum.Material.Neon, 0.15)
	for _, dx in ipairs({ -0.38, 0.38 }) do
		for _, dz in ipairs({ -0.38, 0.38 }) do
			part(
				parent,
				Vector3.new(0.08, 1.0, 0.08),
				CFrame.new(-sx + dx, y, z + dz),
				IRON,
				Enum.Material.Metal
			)
		end
	end
	part(parent, Vector3.new(0.9, 0.14, 0.9), at(sx, y - 0.5, z), IRON, Enum.Material.Metal)
	part(parent, Vector3.new(0.5, 0.14, 0.5), at(sx, y + 0.7, z), IRON, Enum.Material.Metal)
	-- Fake glow: soft transparent neon discs and a ball around the flame.
	ball(parent, 2.6, at(sx, y, z), FLAME, Enum.Material.Neon).Transparency = 0.88
	glow(parent, 5.5, at(sx, y, WALL_Z - 0.46), 0.9)
	glow(parent, 3, at(sx, y, WALL_Z - 0.44), 0.82)
end

local function buildArmourStand(parent: Instance, sx: number, z: number)
	part(parent, Vector3.new(2, 0.25, 2), at(sx, 0.125, z), WOOD_DARK, Enum.Material.Wood)
	part(parent, Vector3.new(0.3, 3.4, 0.3), at(sx, 1.9, z), WOOD, Enum.Material.Wood)
	part(parent, Vector3.new(1.9, 2.2, 1.1), at(sx, 4.0, z), STEEL, Enum.Material.Metal)
	part(
		parent,
		Vector3.new(1.9, 0.5, 1.15),
		at(sx, 3.0, z),
		Color3.fromRGB(120, 78, 44),
		Enum.Material.Leather
	)
	for _, side in ipairs({ -1, 1 }) do
		ball(parent, 1.1, at(sx + side * 1.15, 4.9, z), Color3.fromRGB(150, 154, 164), Enum.Material.Metal)
		part(parent, Vector3.new(0.7, 1.8, 0.7), at(sx + side * 1.35, 3.7, z), STEEL, Enum.Material.Metal)
	end
	ball(parent, 1.3, at(sx, 5.7, z), Color3.fromRGB(150, 154, 164), Enum.Material.Metal)
	part(parent, Vector3.new(0.9, 0.12, 0.1), at(sx, 5.65, z - 0.62), IRON, Enum.Material.Metal)
	part(parent, Vector3.new(0.14, 0.7, 0.2), at(sx, 6.4, z), GOLD, Enum.Material.SmoothPlastic)
end

local function buildBarrel(parent: Instance, sx: number, z: number)
	cylinder(parent, 2.2, 2.6, at(sx, 1.3, z), WOOD, "y", Enum.Material.Wood)
	for _, y in ipairs({ 0.55, 2.05 }) do
		cylinder(parent, 2.32, 0.2, at(sx, y, z), IRON, "y", Enum.Material.Metal)
	end
	cylinder(parent, 2.0, 0.1, at(sx, 2.62, z), Color3.fromRGB(146, 100, 58), "y", Enum.Material.Wood)
end

local function buildRack(parent: Instance, sx: number)
	local z = WALL_Z - 1.2
	for _, side in ipairs({ -1, 1 }) do
		part(parent, Vector3.new(0.3, 4.6, 0.3), at(sx + side * 1.7, 2.3, z), WOOD_DARK, Enum.Material.Wood)
	end
	part(parent, Vector3.new(3.7, 0.3, 0.4), at(sx, 3.3, z), WOOD, Enum.Material.Wood)
	part(parent, Vector3.new(3.7, 0.3, 0.4), at(sx, 1.2, z), WOOD, Enum.Material.Wood)
	for i = -1, 1 do
		local x = sx + i * 0.9
		part(
			parent,
			Vector3.new(0.22, 2.6, 0.07),
			at(x, 2.2, z - 0.1),
			Color3.fromRGB(206, 210, 218),
			Enum.Material.Metal
		)
		part(parent, Vector3.new(1.0, 0.16, 0.18), at(x, 3.62, z - 0.1), GOLD, Enum.Material.SmoothPlastic)
		part(parent, Vector3.new(0.14, 0.7, 0.14), at(x, 4.0, z - 0.1), WOOD_DARK, Enum.Material.Wood)
		ball(parent, 0.3, at(x, 4.4, z - 0.1), GOLD, Enum.Material.SmoothPlastic)
	end
	-- A wall shield above: gold rim, navy face, gold diamond.
	local shieldZ = WALL_Z - 0.8
	cylinder(parent, 2.7, 0.12, at(sx, 7.6, shieldZ), GOLD, "z", Enum.Material.SmoothPlastic)
	cylinder(parent, 2.3, 0.14, at(sx, 7.6, shieldZ - 0.04), NAVY, "z", Enum.Material.SmoothPlastic)
	diamond(parent, 1.0, at(sx, 7.6, shieldZ - 0.12), GOLD)
end

local function buildPillar(parent: Instance, sx: number)
	part(parent, Vector3.new(1.6, 14, 1.6), at(sx, 6.5, WALL_Z - 0.9), STONE_DARK, Enum.Material.Cobblestone)
	part(parent, Vector3.new(2.2, 0.6, 2.2), at(sx, 0.3, WALL_Z - 0.9), STONE, Enum.Material.Cobblestone)
	part(parent, Vector3.new(2.2, 0.6, 2.2), at(sx, 11.2, WALL_Z - 0.9), STONE, Enum.Material.Cobblestone)
end

local function buildFloor(parent: Instance)
	part(parent, Vector3.new(160, 1, 90), CFrame.new(0, -0.5, -25), FLOOR, Enum.Material.Slate)
	-- Joints of the flagstones: lines along the depth and across it, so the perspective reads.
	for i = -16, 16 do
		part(parent, Vector3.new(0.1, 0.02, 90), CFrame.new(i * 4, 0.01, -25), MORTAR, Enum.Material.Slate)
	end
	for i = -8, 6 do
		part(
			parent,
			Vector3.new(160, 0.02, 0.1),
			CFrame.new(0, 0.011, i * 4 - 2),
			MORTAR,
			Enum.Material.Slate
		)
	end
	-- Carpet along the depth axis, with gold borders and diamonds; the figure stands on it.
	part(parent, Vector3.new(9, 0.05, 60), CFrame.new(0, 0.03, -20), NAVY, Enum.Material.Fabric)
	for _, edge in ipairs({ -4.1, 4.1 }) do
		part(
			parent,
			Vector3.new(0.3, 0.06, 60),
			CFrame.new(edge, 0.035, -20),
			GOLD,
			Enum.Material.SmoothPlastic
		)
		part(
			parent,
			Vector3.new(0.1, 0.06, 60),
			CFrame.new(edge * 0.86, 0.035, -20),
			GOLD,
			Enum.Material.SmoothPlastic
		)
	end
	for _, z in ipairs({ -26, -14, -3, 6 }) do
		local d = part(
			parent,
			Vector3.new(2.2, 0.06, 2.2),
			CFrame.new(0, 0.04, z) * CFrame.Angles(0, math.rad(45), 0),
			GOLD,
			Enum.Material.SmoothPlastic
		)
		d.Transparency = 0.1
		part(
			parent,
			Vector3.new(1.2, 0.07, 1.2),
			CFrame.new(0, 0.045, z) * CFrame.Angles(0, math.rad(45), 0),
			NAVY,
			Enum.Material.Fabric
		)
	end
	-- Window light on the floor: a pale, mostly transparent neon patch.
	part(
		parent,
		Vector3.new(3, 0.02, 7),
		CFrame.new(-1.6, 0.06, 3.5) * CFrame.Angles(0, math.rad(-12), 0),
		Color3.fromRGB(255, 236, 190),
		Enum.Material.Neon,
		0.9
	)
end

-- Fills `parent` with the hall. Returns the model that holds it (destroying it removes the hall).
function RaceSelectHall.build(parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = "RaceSelectHall"
	local windowSx = 2.8
	buildFloor(model)
	buildWall(model)
	buildWindow(model, windowSx)
	buildPillar(model, -4.6)
	buildPillar(model, 11)
	buildBanner(model, -2.3, 12.4, 2, 7.6)
	buildBanner(model, -12.5, 12.4, 2, 7.6)
	buildBanner(model, 12.6, 12.4, 2, 7.6)
	buildLantern(model, 7.6, 10.6)
	buildLantern(model, -7.4, 7.6)
	buildLantern(model, -16, 7.2)
	buildArmourStand(model, -8.2, WALL_Z - 1.8)
	buildBarrel(model, -10.9, WALL_Z - 2.2)
	buildBarrel(model, -12.4, WALL_Z - 1.4)
	buildRack(model, 7.6)
	model.Parent = parent
	return model
end

-- Places `camera` so that a figure `figureHeight` studs tall, standing on the floor at the origin, fills
-- `region` (pixels of the full view, top-left origin) in a view of `view` pixels. The camera moves and, on portrait views, tilts down.
function RaceSelectHall.aim(
	camera: Camera,
	view: Vector2,
	region: RaceSelectLayout.Rect,
	figureHeight: number
)
	camera.FieldOfView = RaceSelectHall.FIELD_OF_VIEW
	local framing = RaceSelectLayout.figureCamera(view.X, view.Y, region, figureHeight, camera.FieldOfView)
	local target = Vector3.new(0, figureHeight / 2, 0)
	-- Facing +Z, pitched down by framing.pitch; never turned sideways.
	local turned = CFrame.lookAt(Vector3.zero, Vector3.new(0, 0, 1))
		* CFrame.Angles(-math.rad(framing.pitch), 0, 0)
	local position = target
		- turned:VectorToWorldSpace(Vector3.new(framing.right, framing.up, -framing.distance))
	camera.CFrame = CFrame.new(position) * turned.Rotation
end

return RaceSelectHall
