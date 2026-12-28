--[[
	Eldoria - race selection hall: the castle hall behind the large figure of the race selection screen.

	ModuleScript used by EldoriaRaceUI.client.luau. build(parent) fills a ViewportFrame (or any container) with
	Anchored Parts only: warm stone walls with a beam, a gold-and-navy carpet with a lion, and movable pieces: an
	arched window with a castle silhouette, a banner and a heater shield with a lion emblem, a weapon rack with
	swords, an armour stand, a barrel, lanterns. No uploaded or loaded assets, no lights (a ViewportFrame renders
	none) and no SurfaceGuis (they do not render there): glow is faked with Neon and transparent parts.
	The lion is a heraldic head of pointed mane locks, ears, brow and muzzle (about 50 parts each, three on screen at most).
	arrange(hall, slots, ...) puts each movable piece where RaceSelectLayout.hallSlots says it is visible (clear
	of the cards, the title and Continue) for the current screen size; pieces without a slot are taken out.
	aim(camera, ...) places the camera so that a figure standing at the origin (feet on the floor, facing -Z)
	fills a screen region; the camera never turns, only moves, so every region of the screen shows hall.

	Coordinates: the figure stands at x = 0, z = 0, the back wall is at z = WALL_Z, the camera looks along +Z.
	"sx" is the screen-right coordinate at the wall (world x = -sx). Studio rendering is UNVERIFIED.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RaceSelectLayout = require(ReplicatedStorage.Eldoria.RaceSelectLayout)

local RaceSelectHall = {}

RaceSelectHall.FIELD_OF_VIEW = RaceSelectLayout.HALL_FOV

local WALL_Z = 10 -- front face of the back wall

local STONE = Color3.fromRGB(150, 124, 100)
local STONE_DARK = Color3.fromRGB(104, 84, 70)
local MORTAR = Color3.fromRGB(78, 62, 52)
local WOOD = Color3.fromRGB(148, 94, 48)
local WOOD_DARK = Color3.fromRGB(92, 58, 32)
local IRON = Color3.fromRGB(58, 52, 50)
local STEEL = Color3.fromRGB(184, 184, 190)
local NAVY = Color3.fromRGB(34, 48, 122)
local GOLD = Color3.fromRGB(240, 186, 62)
local GOLD_LIGHT = Color3.fromRGB(255, 214, 110)
local FLOOR = Color3.fromRGB(128, 104, 84)
local FLAME = Color3.fromRGB(255, 176, 72)
local PLANE_Z = RaceSelectLayout.WALL_PLANE_Z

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

-- A heraldic lion head from flat parts, looking out of local -Z of `frame` (so it faces the camera on a wall and,
-- turned by CFrame.Angles(90 deg, 0, 0), lies on the floor): pointed mane locks that sweep sideways and down (the
-- top stays low), two ears, a tall brow and a broad muzzle with nose, mouth and angry eyes. No round face disc.
local function lion(parent: Instance, frame: CFrame, size: number, mane: Color3, face: Color3, dark: Color3)
	local function bar(w: number, h: number, x: number, y: number, z: number, angle: number, color: Color3)
		return part(
			parent,
			Vector3.new(w, h, 0.05),
			frame * CFrame.new(x * size, y * size, z) * CFrame.Angles(0, 0, angle),
			color
		)
	end
	-- Shadowed mane core so the gaps between the locks are not empty.
	cylinder(parent, size * 0.52, 0.05, frame * CFrame.new(0, -size * 0.04, 0.02), mane:Lerp(dark, 0.45), "z")
	-- Locks: { angle in degrees (0 = right, 90 = up), length factor }. Wide at the root, a narrow tip beyond.
	local locks = {
		{ 8, 0.9 },
		{ -18, 1.0 },
		{ -42, 1.05 },
		{ -66, 1.15 },
		{ -90, 1.2 },
		{ -114, 1.15 },
		{ -138, 1.05 },
		{ -162, 1.0 },
		{ 188, 0.9 },
		{ 38, 0.7 },
		{ 142, 0.7 },
		{ 62, 0.5 },
		{ 118, 0.5 },
	}
	for _, lock in ipairs(locks) do
		local angle = math.rad(lock[1])
		local len = lock[2]
		local dx, dy = math.cos(angle), math.sin(angle)
		local rootR = 0.3 * size
		local rootLen, tipLen = 0.26 * size * len, 0.2 * size * len
		for step = 1, 2 do
			local r = if step == 1 then rootR + rootLen / 2 else rootR + rootLen + tipLen / 2 - 0.02 * size
			local w = if step == 1 then 0.17 * size else 0.08 * size
			local l = if step == 1 then rootLen else tipLen
			part(
				parent,
				Vector3.new(l, w, 0.05),
				frame * CFrame.new(dx * r, dy * r, -0.01 * step) * CFrame.Angles(0, 0, angle),
				mane
			)
		end
	end
	-- Ears.
	for _, side in ipairs({ -1, 1 }) do
		cylinder(
			parent,
			size * 0.17,
			0.05,
			frame * CFrame.new(side * size * 0.2, size * 0.27, -0.03),
			mane,
			"z"
		)
		cylinder(
			parent,
			size * 0.08,
			0.05,
			frame * CFrame.new(side * size * 0.2, size * 0.27, -0.05),
			dark,
			"z"
		)
	end
	-- Brow and bridge: a tall light block, then the broad muzzle (two cheeks) below it.
	bar(0.3 * size, 0.42 * size, 0, 0.07, -0.04, 0, face)
	for _, side in ipairs({ -1, 1 }) do
		cylinder(
			parent,
			size * 0.2,
			0.05,
			frame * CFrame.new(side * size * 0.09, -size * 0.17, -0.05),
			face,
			"z"
		)
		-- Angry eyes: slanted dark slits under a heavy brow.
		bar(0.11 * size, 0.035 * size, side * 0.09, 0.1, -0.07, side * math.rad(-20), dark)
		bar(0.13 * size, 0.03 * size, side * 0.1, 0.16, -0.07, side * math.rad(-12), dark)
	end
	-- Nose (a dark diamond pointing down), a mouth stem and a small chin.
	diamond(parent, size * 0.12, frame * CFrame.new(0, -size * 0.09, -0.07), dark)
	bar(0.03 * size, 0.07 * size, 0, -0.17, -0.07, 0, dark)
	for _, side in ipairs({ -1, 1 }) do
		bar(0.1 * size, 0.03 * size, side * 0.05, -0.215, -0.07, side * math.rad(-18), dark)
	end
	bar(0.14 * size, 0.05 * size, 0, -0.29, -0.04, 0, face)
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
					math.clamp(150 + shade, 0, 255),
					math.clamp(124 + shade, 0, 255),
					math.clamp(100 + shade, 0, 255)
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
	-- Emblem: the lion, a small gold diamond under it.
	lion(parent, CFrame.new(-sx, clothTop - length * 0.4, z - 0.09), width * 0.86, GOLD, GOLD_LIGHT, NAVY)
	diamond(parent, width * 0.16, at(sx, clothTop - length * 0.8, z - 0.08), GOLD)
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
end

-- A heater shield: gold rim, navy face, lion. Box: 2.6 wide, y 0 (tip) to 3.4.
local function buildShield(parent: Instance)
	local z = WALL_Z - 1
	part(parent, Vector3.new(2.6, 2.1, 0.12), at(0, 2.35, z), GOLD)
	diamond(parent, 2.6 * 0.7071, at(0, 1.3, z), GOLD).Size = Vector3.new(2.6 * 0.7071, 2.6 * 0.7071, 0.12)
	part(parent, Vector3.new(2.2, 2.05, 0.14), at(0, 2.375, z - 0.03), NAVY, Enum.Material.Fabric)
	diamond(parent, 2.2 * 0.7071, at(0, 1.35, z - 0.03), NAVY).Size =
		Vector3.new(2.2 * 0.7071, 2.2 * 0.7071, 0.14)
	lion(parent, at(0, 2.1, z - 0.12), 1.35, GOLD, GOLD_LIGHT, NAVY)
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
	-- The lion on the carpet, flat on the floor to the right of the figure (screen right is -X).
	lion(
		parent,
		CFrame.new(-3.1, 0.075, 3.6) * CFrame.Angles(math.rad(90), 0, 0),
		3.4,
		GOLD,
		Color3.fromRGB(250, 200, 84),
		NAVY
	)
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

-- The movable pieces. Each is a Model built around the local origin (x = 0, feet/base at y = 0) with its pivot
-- at the decoration plane, so that ScaleTo and PivotTo place it where a slot says. Sizes: RaceSelectLayout.HALL_ITEMS.
local BUILDERS: { [string]: (Instance) -> () } = {
	Banner = function(p)
		buildBanner(p, 0, 12.4, 2, 7.6)
	end,
	Window = function(p)
		buildWindow(p, 0)
	end,
	Shield = buildShield,
	Armour = function(p)
		buildArmourStand(p, 0, WALL_Z - 1.8)
	end,
	Rack = function(p)
		buildRack(p, 0)
	end,
	Barrel = function(p)
		buildBarrel(p, 0, WALL_Z - 2.2)
	end,
	Lantern = function(p)
		buildLantern(p, 0, 0)
	end,
}

local pieces: { [Instance]: { [string]: Model } } = setmetatable({}, { __mode = "k" }) :: any

-- Fills `parent` with the hall. Returns the model that holds it (destroying it removes the hall). The movable
-- pieces stay out of it until arrange() gives them a slot.
function RaceSelectHall.build(parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = "RaceSelectHall"
	buildFloor(model)
	buildWall(model)
	local own: { [string]: Model } = {}
	for _, item in ipairs(RaceSelectLayout.HALL_ITEMS) do
		local piece = Instance.new("Model")
		piece.Name = item.id
		piece.WorldPivot = CFrame.new(0, 0, PLANE_Z)
		BUILDERS[item.item](piece)
		own[item.id] = piece
	end
	pieces[model] = own
	model.Parent = parent
	return model
end

-- Puts every piece at its slot (pixels of the area `region` and `slots` were computed for, shifted by `offset`
-- into the pixels of `view`, the full camera view) and removes the pieces without one. The pieces keep their
-- place while the camera moves for a taller or shorter figure.
function RaceSelectHall.arrange(
	model: Model,
	slots: { RaceSelectLayout.HallSlot },
	view: Vector2,
	region: RaceSelectLayout.Rect,
	offset: Vector2
)
	local own = pieces[model]
	if not own then
		return
	end
	local height, fov = RaceSelectLayout.REF_FIGURE_HEIGHT, RaceSelectLayout.HALL_FOV
	local framing = RaceSelectLayout.figureCamera(view.X, view.Y, region, height, fov)
	local pose = RaceSelectLayout.pose(view.X, view.Y, framing, height, fov)
	local used: { [string]: boolean } = {}
	for _, slot in ipairs(slots) do
		local piece = own[slot.id]
		if piece then
			used[slot.id] = true
			local x, y = RaceSelectLayout.unproject(pose, slot.x + offset.X, slot.y + offset.Y, PLANE_Z)
			piece:ScaleTo(slot.k)
			local pivotY = if slot.standing then 0 else y - slot.centerY * slot.k
			piece:PivotTo(CFrame.new(x, pivotY, PLANE_Z))
			piece.Parent = model
		end
	end
	for id, piece in pairs(own) do
		if not used[id] then
			piece.Parent = nil
		end
	end
end

-- Places `camera` so that a figure `figureHeight` studs tall, standing on the floor at the origin, fills
-- `region` (pixels of the full view, top-left origin) in a view of `view` pixels. The camera moves and, on portrait views, tilts down.
function RaceSelectHall.aim(
	camera: Camera,
	view: Vector2,
	region: RaceSelectLayout.Rect,
	figureHeight: number,
	figureWidth: number?
)
	camera.FieldOfView = RaceSelectHall.FIELD_OF_VIEW
	local framing =
		RaceSelectLayout.figureCamera(view.X, view.Y, region, figureHeight, camera.FieldOfView, figureWidth)
	local target = Vector3.new(0, figureHeight / 2, 0)
	-- Facing +Z, pitched down by framing.pitch; never turned sideways.
	local turned = CFrame.lookAt(Vector3.zero, Vector3.new(0, 0, 1))
		* CFrame.Angles(-math.rad(framing.pitch), 0, 0)
	local position = target
		- turned:VectorToWorldSpace(Vector3.new(framing.right, framing.up, -framing.distance))
	camera.CFrame = CFrame.new(position) * turned.Rotation
end

return RaceSelectHall
