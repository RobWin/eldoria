--!strict
-- Pure shape data of the usable containers and the plain furnishings inside the wooden houses (no Roblox services, no
-- Instances). HouseLayout places them, src/server/HouseContainers.luau builds them. Studs; the origin is the floor point
-- under the middle of the piece, y up, front = +Z. Every part lies inside w x h x d while the piece is closed.
-- Parts named Leaf* move (docs/OPENABLES.md): `hinge` is the turning point, `axis` the turning axis, `sign` the
-- direction; `slide` pulls the leaf that many studs to the front instead. PLACEHOLDER looks until there are meshes.

export type Vec = { number }
export type PartSpec = {
	name: string,
	size: Vec, -- cylinder: { diameter, height, diameter }, standing
	at: Vec,
	look: string, -- key of LOOKS
	cylinder: boolean?,
	hinge: Vec?,
	axis: ("x" | "y")?,
	sign: number?,
	slide: number?,
}
export type Piece = {
	label: string,
	w: number,
	h: number,
	d: number,
	lift: number?, -- hangs on the wall this far above the floor
	openAngle: number?,
	openSeconds: number?,
	parts: { PartSpec },
}

local HousePieces = {}

-- Enum.KeyCode name of the container Search prompt; E opens and closes, G is quick heal (HealingUse.KEY_NAME).
HousePieces.SEARCH_KEY_NAME = "N"

HousePieces.MAX_PARTS = 8

-- Colour and Enum.Material name.
HousePieces.LOOKS = {
	wood = { 116, 82, 52, "WoodPlanks" },
	dark = { 78, 54, 35, "WoodPlanks" },
	pale = { 156, 122, 80, "Wood" },
	iron = { 84, 84, 88, "Metal" },
	clay = { 150, 92, 66, "Slate" },
	straw = { 196, 164, 92, "Fabric" },
	hollow = { 26, 20, 16, "SmoothPlastic" },
	water = { 62, 92, 104, "Glass" },
} :: { [string]: { any } }

HousePieces.CONTAINERS = {
	chest = {
		label = "Chest",
		w = 3.2,
		h = 2,
		d = 2,
		openAngle = 75,
		openSeconds = 0.5,
		parts = {
			{ name = "Base", size = { 3.2, 0.2, 1.94 }, at = { 0, 0.1, -0.03 }, look = "dark" },
			{ name = "Front", size = { 3.2, 1.3, 0.2 }, at = { 0, 0.85, 0.84 }, look = "wood" },
			{ name = "Back", size = { 3.2, 1.3, 0.2 }, at = { 0, 0.85, -0.9 }, look = "wood" },
			{ name = "Left", size = { 0.2, 1.3, 1.54 }, at = { -1.5, 0.85, -0.03 }, look = "wood" },
			{ name = "Right", size = { 0.2, 1.3, 1.54 }, at = { 1.5, 0.85, -0.03 }, look = "wood" },
			{ name = "Band", size = { 0.5, 1.3, 0.06 }, at = { 0, 0.85, 0.97 }, look = "iron" },
			{
				name = "LeafLid",
				size = { 3.2, 0.5, 1.94 },
				at = { 0, 1.75, -0.03 },
				look = "dark",
				hinge = { 0, 1.5, -1 },
				axis = "x",
				sign = -1,
			},
			{
				name = "LeafLatch",
				size = { 0.4, 0.4, 0.06 },
				at = { 0, 1.6, 0.97 },
				look = "iron",
				hinge = { 0, 1.5, -1 },
				axis = "x",
				sign = -1,
			},
		},
	},
	crate = {
		label = "Crate",
		w = 2.4,
		h = 2.2,
		d = 2.4,
		openAngle = 70,
		openSeconds = 0.45,
		parts = {
			{ name = "Base", size = { 2.4, 0.2, 2.4 }, at = { 0, 0.1, 0 }, look = "pale" },
			{ name = "Front", size = { 2.4, 1.8, 0.2 }, at = { 0, 1.1, 1.1 }, look = "pale" },
			{ name = "Back", size = { 2.4, 1.8, 0.2 }, at = { 0, 1.1, -1.1 }, look = "pale" },
			{ name = "Left", size = { 0.2, 1.8, 2 }, at = { -1.1, 1.1, 0 }, look = "pale" },
			{ name = "Right", size = { 0.2, 1.8, 2 }, at = { 1.1, 1.1, 0 }, look = "pale" },
			{ name = "Straw", size = { 2, 0.4, 2 }, at = { 0, 0.4, 0 }, look = "straw" },
			{
				name = "LeafLid",
				size = { 2.4, 0.2, 2.4 },
				at = { 0, 2.1, 0 },
				look = "wood",
				hinge = { 0, 2, -1.2 },
				axis = "x",
				sign = -1,
			},
		},
	},
	barrel = {
		label = "Barrel",
		w = 2.2,
		h = 3,
		d = 2.2,
		openAngle = 65,
		openSeconds = 0.45,
		parts = {
			{ name = "Body", size = { 2, 2.7, 2 }, at = { 0, 1.35, 0 }, look = "wood", cylinder = true },
			{
				name = "HoopLow",
				size = { 2.12, 0.18, 2.12 },
				at = { 0, 0.6, 0 },
				look = "iron",
				cylinder = true,
			},
			{
				name = "HoopHigh",
				size = { 2.12, 0.18, 2.12 },
				at = { 0, 2.1, 0 },
				look = "iron",
				cylinder = true,
			},
			{
				name = "Hollow",
				size = { 1.7, 0.04, 1.7 },
				at = { 0, 2.71, 0 },
				look = "hollow",
				cylinder = true,
			},
			{
				name = "LeafLid",
				size = { 2.1, 0.2, 2.1 },
				at = { 0, 2.85, 0 },
				look = "dark",
				cylinder = true,
				hinge = { 0, 2.75, -1.05 },
				axis = "x",
				sign = -1,
			},
		},
	},
	cupboard = {
		label = "Cupboard",
		w = 3.6,
		h = 6.4,
		d = 1.8,
		openAngle = 105,
		openSeconds = 0.5,
		parts = {
			{ name = "Back", size = { 3.6, 6.4, 0.2 }, at = { 0, 3.2, -0.8 }, look = "dark" },
			{ name = "Left", size = { 0.2, 6.4, 1.5 }, at = { -1.7, 3.2, 0.05 }, look = "wood" },
			{ name = "Right", size = { 0.2, 6.4, 1.5 }, at = { 1.7, 3.2, 0.05 }, look = "wood" },
			{ name = "Top", size = { 3.2, 0.2, 1.5 }, at = { 0, 6.3, 0.05 }, look = "wood" },
			{ name = "Bottom", size = { 3.2, 0.3, 1.5 }, at = { 0, 0.15, 0.05 }, look = "wood" },
			{ name = "Shelf", size = { 3.2, 0.15, 1.4 }, at = { 0, 3.2, 0 }, look = "pale" },
			{
				name = "LeafLeft",
				size = { 1.78, 6.4, 0.1 },
				at = { -0.91, 3.2, 0.85 },
				look = "dark",
				hinge = { -1.8, 3.2, 0.85 },
				axis = "y",
				sign = -1,
			},
			{
				name = "LeafRight",
				size = { 1.78, 6.4, 0.1 },
				at = { 0.91, 3.2, 0.85 },
				look = "dark",
				hinge = { 1.8, 3.2, 0.85 },
				axis = "y",
				sign = 1,
			},
		},
	},
	drawers = {
		label = "Drawers",
		w = 3,
		h = 3.2,
		d = 1.8,
		openSeconds = 0.4,
		parts = {
			{ name = "Top", size = { 3, 0.2, 1.8 }, at = { 0, 3.1, 0 }, look = "dark" },
			{ name = "Left", size = { 0.2, 3, 1.6 }, at = { -1.4, 1.5, -0.1 }, look = "wood" },
			{ name = "Right", size = { 0.2, 3, 1.6 }, at = { 1.4, 1.5, -0.1 }, look = "wood" },
			{ name = "Back", size = { 2.6, 3, 0.2 }, at = { 0, 1.5, -0.8 }, look = "wood" },
			{ name = "LowerFront", size = { 2.6, 1.9, 0.2 }, at = { 0, 0.95, 0.6 }, look = "wood" },
			{
				name = "LeafFront",
				size = { 2.56, 0.96, 0.2 },
				at = { 0, 2.46, 0.7 },
				look = "pale",
				slide = 1.2,
			},
			{ name = "LeafTray", size = { 2.3, 0.6, 1.2 }, at = { 0, 2.4, 0 }, look = "dark", slide = 1.2 },
			{
				name = "LeafKnob",
				size = { 0.5, 0.16, 0.1 },
				at = { 0, 2.46, 0.85 },
				look = "iron",
				slide = 1.2,
			},
		},
	},
} :: { [string]: Piece }

-- Only to look at: no collision, no prompt, no loot.
HousePieces.FURNISHINGS = {
	crockery = {
		label = "Shelf with crockery",
		w = 3.2,
		h = 1.5,
		d = 1,
		lift = 4.2,
		parts = {
			{ name = "Board", size = { 3.2, 0.15, 1 }, at = { 0, 0.5, 0 }, look = "wood" },
			{ name = "BracketLeft", size = { 0.15, 0.42, 0.7 }, at = { -1.2, 0.21, -0.15 }, look = "dark" },
			{ name = "BracketRight", size = { 0.15, 0.42, 0.7 }, at = { 1.2, 0.21, -0.15 }, look = "dark" },
			{
				name = "Jug",
				size = { 0.55, 0.8, 0.55 },
				at = { -1.1, 0.975, 0 },
				look = "clay",
				cylinder = true,
			},
			{
				name = "Bowl",
				size = { 0.75, 0.28, 0.75 },
				at = { -0.2, 0.715, 0 },
				look = "pale",
				cylinder = true,
			},
			{
				name = "Plates",
				size = { 0.8, 0.16, 0.8 },
				at = { 0.7, 0.655, 0 },
				look = "clay",
				cylinder = true,
			},
			{
				name = "Cup",
				size = { 0.32, 0.4, 0.32 },
				at = { 1.35, 0.775, 0.1 },
				look = "iron",
				cylinder = true,
			},
		},
	},
	tools = {
		label = "Tool rack",
		w = 2.8,
		h = 2.2,
		d = 0.4,
		lift = 3.6,
		parts = {
			{ name = "Rail", size = { 2.8, 0.3, 0.12 }, at = { 0, 2, -0.14 }, look = "dark" },
			{ name = "HammerHandle", size = { 0.14, 1.5, 0.14 }, at = { -1, 1.15, 0.02 }, look = "pale" },
			{ name = "HammerHead", size = { 0.7, 0.3, 0.3 }, at = { -1, 1.75, 0.03 }, look = "iron" },
			{ name = "SawBlade", size = { 0.45, 1.4, 0.05 }, at = { 0, 0.95, 0 }, look = "iron" },
			{ name = "SawGrip", size = { 0.5, 0.4, 0.16 }, at = { 0, 1.8, 0 }, look = "wood" },
			{ name = "AxeHandle", size = { 0.14, 1.9, 0.14 }, at = { 1, 0.97, 0.02 }, look = "pale" },
			{ name = "AxeHead", size = { 0.6, 0.45, 0.12 }, at = { 1.05, 1.65, 0.12 }, look = "iron" },
		},
	},
	bucket = {
		label = "Bucket and broom",
		w = 1.9,
		h = 4.2,
		d = 1.1,
		parts = {
			{
				name = "Bucket",
				size = { 1, 0.95, 1 },
				at = { -0.4, 0.475, 0 },
				look = "wood",
				cylinder = true,
			},
			{
				name = "Hoop",
				size = { 1.06, 0.12, 1.06 },
				at = { -0.4, 0.7, 0 },
				look = "iron",
				cylinder = true,
			},
			{
				name = "Water",
				size = { 0.82, 0.04, 0.82 },
				at = { -0.4, 0.96, 0 },
				look = "water",
				cylinder = true,
			},
			{ name = "Stick", size = { 0.12, 3.4, 0.12 }, at = { 0.6, 2.5, -0.3 }, look = "pale" },
			{ name = "Twigs", size = { 0.6, 0.9, 0.3 }, at = { 0.6, 0.45, -0.3 }, look = "straw" },
		},
	},
} :: { [string]: Piece }

return HousePieces
