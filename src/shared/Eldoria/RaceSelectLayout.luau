--!strict
--[[
	Eldoria race selection screen: the pure rules of EldoriaRaceUI.client.luau (no Roblox types, no services).

	* compute(viewW, viewH, closable) -> rectangles in pixels of the screen area (top-left origin) for a phone
	  in landscape or portrait, a tablet and a desktop window: title, divider, the 2 x 2 race cards (portrait,
	  name plate and check badge inside each), the "Continue" button, an optional close button and the region
	  of the large figure. Every touch target is at least MIN_TOUCH px, text sizes are at least MIN_TEXT, nothing
	  overlaps or leaves the screen. The figure region is a picture: the close button floats over its corner.
	* navigation(mode, closable) -> the explicit gamepad neighbours (NextSelectionUp/Down/Left/Right).
	* confirm(role, current, pick) -> what "Continue" does: "send" (fire SelectRace once), "close" (hub, the pick
	  is the race the player already has: nothing is sent, the screen just closes) or "nothing".
	* portraitFit(...) -> the camera of a card portrait that keeps the whole head in the picture, with perspective.
	* figureCamera(...) -> how far and where the hall camera stands so that the figure fills its region.
]]

local RaceSelectLayout = {}

export type Rect = { x: number, y: number, w: number, h: number }
export type CardLayout = { rect: Rect, portrait: Rect, plate: Rect, badge: Rect }
export type TextSizes = { title: number, name: number, button: number }
export type Layout = {
	mode: string, -- "landscape" | "portrait"
	viewW: number,
	viewH: number,
	margin: number,
	title: Rect,
	divider: Rect,
	cards: { CardLayout },
	figure: Rect,
	continueButton: Rect,
	closeButton: Rect?,
	textSizes: TextSizes,
}
export type Neighbours = { up: string?, down: string?, left: string?, right: string? }
export type FigureCamera = { distance: number, right: number, up: number, pitch: number, eyeHeight: number }

-- Card order, reading left to right, top to bottom (as in the design: Mensch/Elf above Zwerg/Ork).
RaceSelectLayout.ORDER = { "Human", "Elf", "Dwarf", "Orc" }
RaceSelectLayout.DEFAULT_RACE = "Human"
RaceSelectLayout.MIN_TOUCH = 44
RaceSelectLayout.MIN_TEXT = 14
RaceSelectLayout.FALLBACK_W = 1280
RaceSelectLayout.FALLBACK_H = 720

local MIN_VIEW = 240

local function finite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function clamp(value: number, low: number, high: number): number
	return math.max(low, math.min(high, value))
end

local function round(value: number): number
	return math.floor(value + 0.5)
end

local function rect(x: number, y: number, w: number, h: number): Rect
	return { x = x, y = y, w = w, h = h }
end

function RaceSelectLayout.isRace(raceId: any): boolean
	return type(raceId) == "string" and table.find(RaceSelectLayout.ORDER, raceId) ~= nil
end

-- The pick a screen starts with: the player's current race, else the default race.
function RaceSelectLayout.initialPick(current: any): string
	if RaceSelectLayout.isRace(current) then
		return current :: string
	end
	return RaceSelectLayout.DEFAULT_RACE
end

-- A close button exists only in the hub and only when the player already has a race to go back to.
function RaceSelectLayout.closable(role: any, current: any): boolean
	return role == "hub" and RaceSelectLayout.isRace(current)
end

export type Confirm = "send" | "close" | "nothing"

-- What "Continue" does. role: "hub" | "sandbox" | "realm"; current: the race the player has (or nil).
-- send: fire SelectRace once with the pick; close: the hub keeps the current race, nothing is sent;
-- nothing: invalid pick, a realm, or a sandbox that already has a race (the screen is gone there).
function RaceSelectLayout.confirm(role: any, current: any, pick: any): Confirm
	if role ~= "hub" and role ~= "sandbox" then
		return "nothing"
	end
	if not RaceSelectLayout.isRace(pick) then
		return "nothing"
	end
	if role == "hub" then
		return if current == pick then "close" else "send"
	end
	return if current == nil then "send" else "nothing"
end

-- Side of the shield-shaped check badge and how far it overhangs the card's top edge (and, bounded by the gap,
-- the right edge) so that it overlaps the corner.
local function badgeSizeFor(cardW: number): number
	return clamp(round(cardW * 0.15), 24, 40)
end

local function badgeOverhang(cardW: number): number
	return round(badgeSizeFor(cardW) * 0.4)
end

local function cardRects(x0: number, y0: number, cardW: number, cardH: number, gap: number): { CardLayout }
	local plateH = clamp(round(cardH * 0.2), 28, 56)
	local badgeSize = badgeSizeFor(cardW)
	local overUp = math.min(badgeOverhang(cardW), gap - 1)
	local overRight = overUp
	local cards: { CardLayout } = {}
	for i = 1, #RaceSelectLayout.ORDER do
		local column = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		local x = x0 + column * (cardW + gap)
		local y = y0 + row * (cardH + gap)
		table.insert(cards, {
			rect = rect(x, y, cardW, cardH),
			portrait = rect(x, y, cardW, cardH - plateH),
			plate = rect(x, y + cardH - plateH, cardW, plateH),
			badge = rect(x + cardW - badgeSize + overRight, y - overUp, badgeSize, badgeSize),
		})
	end
	return cards
end

local function textSizes(titleH: number, cardH: number, buttonH: number): TextSizes
	local plateH = clamp(round(cardH * 0.2), 28, 56)
	return {
		title = clamp(math.floor(titleH * 0.62), 20, 56),
		name = clamp(math.floor(plateH * 0.55), RaceSelectLayout.MIN_TEXT, 28),
		button = clamp(math.floor(buttonH * 0.45), 18, 36),
	}
end

-- Rectangles for a screen area of viewW x viewH pixels. Bad sizes fall back to 1280 x 720, tiny ones are raised
-- to 240. closable adds the close button (top right) and keeps the title clear of it in portrait.
function RaceSelectLayout.compute(viewW: any, viewH: any, closable: any): Layout
	local w = if finite(viewW) and (viewW :: number) >= 1
		then viewW :: number
		else RaceSelectLayout.FALLBACK_W
	local h = if finite(viewH) and (viewH :: number) >= 1
		then viewH :: number
		else RaceSelectLayout.FALLBACK_H
	w = math.max(MIN_VIEW, math.floor(w))
	h = math.max(MIN_VIEW, math.floor(h))
	local hasClose = closable == true
	local short = math.min(w, h)
	local closeSize = RaceSelectLayout.MIN_TOUCH + 4
	local dividerH = 10

	if w >= h then
		local m = clamp(round(short * 0.035), 8, 40)
		local g = clamp(round(short * 0.02), 6, 16)
		local titleH = clamp(round(h * 0.12), 32, 84)
		local buttonW = clamp(round(w * 0.17), 120, 300)
		local buttonH = clamp(round(h * 0.14), 48, 84)
		local colMaxW = math.floor(w * 0.4) - m
		local reserve = badgeOverhang(math.floor((colMaxW - g) / 2)) -- room for the badges above the first row
		local cardsAvailH = h - 2 * m - titleH - dividerH - 2 * g - reserve
		local cardW = math.floor((colMaxW - g) / 2)
		local cardH = math.floor((cardsAvailH - g) / 2)
		cardH = math.min(cardH, math.floor(cardW * 0.95))
		cardW = math.min(cardW, math.floor(cardH * 1.5))
		local colW = 2 * cardW + g
		local groupH = titleH + g + dividerH + g + reserve + 2 * cardH + g
		local groupY = m + math.max(0, math.floor((h - 2 * m - groupH) / 2))
		local title = rect(m, groupY, colW, titleH)
		local divider = rect(m, groupY + titleH + g, colW, dividerH)
		local cards = cardRects(m, groupY + titleH + g + dividerH + g + reserve, cardW, cardH, g)
		local continueButton = rect(w - m - buttonW, h - m - buttonH, buttonW, buttonH)
		-- The figure runs the full height, beside Continue (left of it) instead of above it.
		local figureX = m + colW + m
		-- It is shrunk from the top (headroom above the head): about 75-80 % of the screen height.
		local fullH = h - 2 * m
		local figureH = math.floor(fullH * 0.84)
		local figure = rect(figureX, m + fullH - figureH, continueButton.x - g - figureX, figureH)
		return {
			mode = "landscape",
			viewW = w,
			viewH = h,
			margin = m,
			title = title,
			divider = divider,
			cards = cards,
			figure = figure,
			continueButton = continueButton,
			closeButton = if hasClose then rect(w - m - closeSize, m, closeSize, closeSize) else nil,
			textSizes = textSizes(titleH, cardH, buttonH),
		}
	end

	local m = clamp(round(w * 0.04), 8, 32)
	local g = clamp(round(w * 0.02), 6, 14)
	local titleH = clamp(round(h * 0.06), 32, 56)
	local buttonH = clamp(round(h * 0.07), 48, 72)
	local buttonW = math.min(w - 2 * m, 420)
	local titleW = w - 2 * m - (if hasClose then closeSize + g else 0)
	local top = m + titleH + g + dividerH + g
	local continueButton = rect(math.floor((w - buttonW) / 2), h - m - buttonH, buttonW, buttonH)
	local cardsBottom = continueButton.y - g - 4
	local cardW = math.floor((math.min(w, 640) - 2 * m - g) / 2)
	local figureMin = math.floor(h * 0.3)
	local cardH = math.min(math.floor(cardW * 0.85), math.floor((cardsBottom - top - figureMin - g) / 2))
	cardH = math.max(cardH, RaceSelectLayout.MIN_TOUCH + 16)
	local cardsH = 2 * cardH + g
	local cardsTop = cardsBottom - cardsH
	local x0 = math.floor((w - (2 * cardW + g)) / 2)
	return {
		mode = "portrait",
		viewW = w,
		viewH = h,
		margin = m,
		title = rect(m, m, titleW, titleH),
		divider = rect(m, m + titleH + g, titleW, dividerH),
		cards = cardRects(x0, cardsTop, cardW, cardH, g),
		figure = rect(m, top, w - 2 * m, cardsTop - g - top),
		continueButton = continueButton,
		closeButton = if hasClose then rect(w - m - closeSize, m, closeSize, closeSize) else nil,
		textSizes = textSizes(titleH, cardH, buttonH),
	}
end

-- Element ids of the gamepad graph: card1..card4 (ORDER), "continue" and "close".
RaceSelectLayout.CLOSE_ID = "close"
RaceSelectLayout.CONTINUE_ID = "continue"

function RaceSelectLayout.cardId(index: number): string
	return "card" .. tostring(index)
end

-- Explicit neighbours for NextSelectionUp/Down/Left/Right. A missing entry means "stay". The close button
-- is only a target when closable, so the selection never moves onto a hidden object.
function RaceSelectLayout.navigation(mode: any, closable: any): { [string]: Neighbours }
	local hasClose = closable == true
	local close = if hasClose then "close" else nil
	local nav: { [string]: Neighbours }
	if mode == "portrait" then
		nav = {
			card1 = { up = close, down = "card3", right = "card2" },
			card2 = { up = close, down = "card4", left = "card1" },
			card3 = { up = "card1", down = "continue", right = "card4" },
			card4 = { up = "card2", down = "continue", left = "card3" },
			continue = { up = "card3" },
		}
		if hasClose then
			nav.close = { down = "card2", left = "card1" }
		end
	else
		nav = {
			card1 = { down = "card3", right = "card2" },
			card2 = { up = close, down = "card4", left = "card1", right = "continue" },
			card3 = { up = "card1", right = "card4" },
			card4 = { up = "card2", left = "card3", right = "continue" },
			continue = { up = close or "card2", left = "card4" },
		}
		if hasClose then
			nav.close = { down = "continue", left = "card2" }
		end
	end
	return nav
end

---------------------------------------------------------------------------------------------------
-- Card portraits: head and shoulders, the whole head in the picture
---------------------------------------------------------------------------------------------------

-- The narrowest width / height a card's picture has in compute() (less the frame around it).
RaceSelectLayout.MIN_PORTRAIT_ASPECT = 1.18
local PORTRAIT_MARGIN = 1.06

export type Point = { x: number, y: number, z: number }
export type PortraitHead = { x: number, y: number, z: number, h: number } -- centre and height of the skull
export type PortraitCamera = { position: Point, target: Point }

-- A mesh of a published figure that sits on the head: "Skin_Head", "Skin_Head__2" or a kit's "Skin_..__Head__..".
function RaceSelectLayout.isHeadMesh(name: any): boolean
	if type(name) ~= "string" then
		return false
	end
	return name == "Skin_Head"
		or string.find(name, "^Skin_Head__%d+$") ~= nil
		or string.find(name, "^Skin_.+__Head__") ~= nil
end

-- For the generated rig, which has no head meshes: does a loose part (hat, hair, horn, ear, eye) belong to the head?
-- Its centre is above the chin and near the head's axis, and it is not large. Quivers, weapons and packs are not.
function RaceSelectLayout.isHeadPiece(head: PortraitHead, centre: Point, largest: number): boolean
	return centre.y > head.y - head.h / 2
		and math.abs(centre.x - head.x) <= head.h * 1.5
		and math.abs(centre.z - head.z) <= head.h * 1.5
		and largest <= head.h * 3
end

-- The camera of a card portrait. boxes: the 8 world corners of every mesh on the head (front is -Z); figureTop: the
-- highest point of the figure; fov: vertical, in degrees; aspect: width / height of the picture.
-- The picture reaches from the upper chest to 1.1 head heights above the skull's centre (or the figure's top), and
-- every corner of every box is inside it as projected, so that pieces nearer than the head are not cut. What hangs
-- below the chin (long beards, braids) does not move the camera back: a box wholly below it is ignored, others are
-- cut off at the chin.
function RaceSelectLayout.portraitFit(
	head: PortraitHead,
	boxes: { { Point } },
	figureTop: number?,
	fov: number,
	aspect: number
): PortraitCamera
	-- The look direction, its right and its up, as CFrame.lookAt builds them.
	local length = math.sqrt(0.08 ^ 2 + 0.02 ^ 2 + 1)
	local fx, fy, fz = -0.08 / length, -0.02 / length, 1 / length
	local flat = math.sqrt(fx * fx + fz * fz)
	local rx, rz = -fz / flat, fx / flat
	local ux, uy, uz = -rz * fy, rz * fx - rx * fz, rx * fy

	local top = head.y + head.h * 1.1
	if figureTop then
		top = math.min(top, figureTop)
	end
	local chin = head.y - head.h / 2
	local points: { Point } = {
		{ x = head.x, y = top, z = head.z },
		{ x = head.x, y = head.y - head.h * 1.45, z = head.z },
	}
	for _, box in boxes do
		local highest = -math.huge
		for _, p in box do
			highest = math.max(highest, p.y)
		end
		if highest > chin then
			for _, p in box do
				table.insert(points, { x = p.x, y = math.max(p.y, chin), z = p.z })
			end
		end
	end

	-- A point is inside when |up| <= v * depth and |right| <= v * aspect * depth. With the target raised by t above
	-- the skull's centre and the camera `distance` behind it, every bound is linear in t and distance.
	local v = math.tan(math.rad(fov) / 2) / PORTRAIT_MARGIN
	local above, below = -math.huge, -math.huge
	for _, p in points do
		local x, y, z = p.x - head.x, p.y - head.y, p.z - head.z
		local up, forward = x * ux + y * uy + z * uz, x * fx + y * fy + z * fz
		above = math.max(above, up / v - forward)
		below = math.max(below, -up / v - forward)
	end
	local slopeAbove, slopeBelow = uy / v - fy, uy / v + fy
	local t = (above - below) / (slopeAbove + slopeBelow)
	local distance = above - t * slopeAbove
	for _, p in points do
		local x, y, z = p.x - head.x, p.y - head.y, p.z - head.z
		local right, forward = x * rx + z * rz, x * fx + y * fy + z * fz
		distance = math.max(distance, math.abs(right) / (v * aspect) - forward + t * fy)
	end
	local target = { x = head.x, y = head.y + t, z = head.z }
	return {
		target = target,
		position = {
			x = target.x - fx * distance,
			y = target.y - fy * distance,
			z = target.z - fz * distance,
		},
	}
end

RaceSelectLayout.PORTRAIT_PITCH_DEGREES = 8

-- Camera of the hall (a pinhole camera looking along the hall's depth axis, tilted down by `pitch` degrees
-- on portrait views and never turned sideways; eyeHeight is the camera height in studs): the distance
-- at which a figure of figureHeight studs (figureWidth wide, at least 0.75 of the height) fills `region`, and the camera-space
-- offsets (right, up, studs at that distance) of the figure centre so that it appears in the middle of
-- `region` on a view of viewW x viewH pixels. fov is the vertical field of view in degrees.
function RaceSelectLayout.figureCamera(
	viewW: any,
	viewH: any,
	region: Rect,
	figureHeight: any,
	fov: any,
	figureWidth: any?
): FigureCamera
	local vw = if finite(viewW) and (viewW :: number) > 0
		then viewW :: number
		else RaceSelectLayout.FALLBACK_W
	local vh = if finite(viewH) and (viewH :: number) > 0
		then viewH :: number
		else RaceSelectLayout.FALLBACK_H
	local height = if finite(figureHeight) and (figureHeight :: number) > 0
		then figureHeight :: number
		else 5.5
	local degrees = if finite(fov) then clamp(fov :: number, 10, 120) else 40
	local half = math.tan(math.rad(degrees) / 2)
	local regionW = math.max(1, region.w)
	local regionH = math.max(1, region.h)
	local byHeight = height * 1.06 * vh / (2 * half * regionH)
	local width = height * 0.75
	if finite(figureWidth) then
		width = math.max(width, figureWidth :: number)
	end
	local byWidth = width * 1.06 * vh / (2 * half * regionW)
	local distance = math.max(byHeight, byWidth, 1)
	local cx = region.x + region.w / 2
	local cy = region.y + region.h / 2
	local up = -(cy - vh / 2) / (vh / 2) * half * distance
	-- Portrait views stand close to the floor: tilt the camera down so it does not end up below it.
	local pitch = if vh > vw then RaceSelectLayout.PORTRAIT_PITCH_DEGREES else 0
	local pitchRad = math.rad(pitch)
	-- The figure centre keeps its camera-space offset; the camera looks along (0, -sin, cos).
	local eyeHeight = height / 2 - up * math.cos(pitchRad) + distance * math.sin(pitchRad)
	return {
		distance = distance,
		right = (cx - vw / 2) / (vh / 2) * half * distance,
		up = up,
		pitch = pitch,
		eyeHeight = eyeHeight,
	}
end

---------------------------------------------------------------------------------------------------
-- The hall camera as plain numbers, and the hall decoration slots
---------------------------------------------------------------------------------------------------

RaceSelectLayout.HALL_FOV = 40
RaceSelectLayout.REF_FIGURE_HEIGHT = 5.6 -- the decoration is placed for a figure of this height
RaceSelectLayout.WALL_PLANE_Z = 8.8 -- depth of the plane the decoration hangs in (the figure stands at z = 0)
RaceSelectLayout.FIGURE_ASPECT = 0.75

export type Pose = {
	x: number,
	y: number,
	z: number,
	sp: number,
	cp: number,
	half: number,
	vw: number,
	vh: number,
}

-- The camera that figureCamera describes: it looks along (0, -sin, cos), its right is -X, its up (0, cos, sin).
function RaceSelectLayout.pose(
	viewW: number,
	viewH: number,
	framing: FigureCamera,
	figureHeight: number,
	fov: number
): Pose
	local pitch = math.rad(framing.pitch)
	local sp, cp = math.sin(pitch), math.cos(pitch)
	return {
		x = framing.right,
		y = figureHeight / 2 - framing.up * cp + framing.distance * sp,
		z = -framing.up * sp - framing.distance * cp,
		sp = sp,
		cp = cp,
		half = math.tan(math.rad(fov) / 2),
		vw = viewW,
		vh = viewH,
	}
end

-- World point -> (pixel x, pixel y, depth along the view direction).
function RaceSelectLayout.project(pose: Pose, x: number, y: number, z: number): (number, number, number)
	local vy, vz = y - pose.y, z - pose.z
	local depth = -vy * pose.sp + vz * pose.cp
	local right = -(x - pose.x)
	local up = vy * pose.cp + vz * pose.sp
	local scale = (pose.vh / 2) / (depth * pose.half)
	return pose.vw / 2 + right * scale, pose.vh / 2 - up * scale, depth
end

-- Pixel -> the world point where its ray meets the plane z = planeZ: (x, y, depth).
function RaceSelectLayout.unproject(
	pose: Pose,
	px: number,
	py: number,
	planeZ: number
): (number, number, number)
	local ndcX = (px - pose.vw / 2) / (pose.vh / 2)
	local ndcY = (pose.vh / 2 - py) / (pose.vh / 2)
	local dirX = -ndcX * pose.half
	local dirY = -pose.sp + ndcY * pose.half * pose.cp
	local dirZ = pose.cp + ndcY * pose.half * pose.sp
	local t = (planeZ - pose.z) / dirZ
	return pose.x + dirX * t, pose.y + dirY * t, t
end

export type HallItem = {
	id: string,
	item: string, -- the builder in RaceSelectHall
	w: number, -- studs
	h: number,
	bottom: number, -- local height of the lowest point
	standing: boolean, -- stands on the floor; else hangs on the wall
	fx: number, -- preferred centre, fraction of the view
	fy: number,
}
export type HallSlot = {
	id: string,
	item: string,
	x: number, -- pixel centre of the item's box
	y: number,
	w: number, -- pixel box
	h: number,
	k: number, -- scale against the item's natural size
	centerY: number, -- local height of the box centre (studs, unscaled)
	standing: boolean,
}

-- In placement order. Sizes are the boxes of the builders in RaceSelectHall.
RaceSelectLayout.HALL_ITEMS = {
	{ id = "shield", item = "Shield", w = 2.6, h = 3.4, bottom = 0, standing = false, fx = 0.9, fy = 0.3 },
	{ id = "banner", item = "Banner", w = 3.4, h = 9, bottom = 3.5, standing = false, fx = 0.55, fy = 0.22 },
	{
		id = "window",
		item = "Window",
		w = 5.8,
		h = 8.6,
		bottom = 2.3,
		standing = false,
		fx = 0.74,
		fy = 0.28,
	},
	{ id = "armour", item = "Armour", w = 3.6, h = 6.75, bottom = 0, standing = true, fx = 0.47, fy = 0.5 },
	{ id = "rack", item = "Rack", w = 4, h = 4.6, bottom = 0, standing = true, fx = 0.93, fy = 0.5 },
	{ id = "barrel", item = "Barrel", w = 2.4, h = 2.7, bottom = 0, standing = true, fx = 0.53, fy = 0.5 },
	{
		id = "lantern",
		item = "Lantern",
		w = 1.1,
		h = 1.55,
		bottom = -0.57,
		standing = false,
		fx = 0.96,
		fy = 0.08,
	},
	{
		id = "lantern2",
		item = "Lantern",
		w = 1.1,
		h = 1.55,
		bottom = -0.57,
		standing = false,
		fx = 0.43,
		fy = 0.1,
	},
} :: { HallItem }

local HALL_SCALES = { 1, 0.8, 0.65, 0.5, 0.4, 0.3 }
local HALL_MIN_HEIGHT = 36 -- px: smaller than this is not worth showing
local HALL_MAX_FIGURE_OVERLAP = 0.35

local function overlaps(a: Rect, b: Rect): boolean
	return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

local function overlapArea(a: Rect, b: Rect): number
	local w = math.min(a.x + a.w, b.x + b.w) - math.max(a.x, b.x)
	local h = math.min(a.y + a.h, b.y + b.h) - math.max(a.y, b.y)
	if w <= 0 or h <= 0 then
		return 0
	end
	return w * h
end

-- The area the figure itself covers inside its region (what the camera fits into it).
function RaceSelectLayout.figureBody(layout: Layout): Rect
	local f = layout.figure
	local tall = math.min(f.h / 1.06, f.w / (RaceSelectLayout.FIGURE_ASPECT * 1.06))
	local wide = tall * RaceSelectLayout.FIGURE_ASPECT
	return rect(f.x + f.w / 2 - wide / 2, f.y + f.h / 2 - tall / 2, wide, tall)
end

-- Screen positions (pixels of the layout's area) of the hall decoration. Every slot lies on screen, apart from
-- the cards (with their badges), the title, the divider, Continue and the close button, apart from the other
-- slots, and at most 35 % behind the figure. Standing items stand on the wall's floor line; hanging ones above
-- it. Items that find no room at any size are left out (small phones in portrait show fewer).
function RaceSelectLayout.hallSlots(layout: Layout): { HallSlot }
	local vw, vh = layout.viewW, layout.viewH
	local height, fov = RaceSelectLayout.REF_FIGURE_HEIGHT, RaceSelectLayout.HALL_FOV
	local framing = RaceSelectLayout.figureCamera(vw, vh, layout.figure, height, fov)
	local pose = RaceSelectLayout.pose(vw, vh, framing, height, fov)
	local _, floorY, depth = RaceSelectLayout.project(pose, 0, 0, RaceSelectLayout.WALL_PLANE_Z)
	local pxPerStud = (vh / 2) / (depth * pose.half)

	local occupied: { Rect } = { layout.title, layout.divider, layout.continueButton }
	if layout.closeButton then
		table.insert(occupied, layout.closeButton)
	end
	for _, card in ipairs(layout.cards) do
		table.insert(occupied, card.badge)
		table.insert(occupied, card.rect)
	end
	local body = RaceSelectLayout.figureBody(layout)

	local slots: { HallSlot } = {}
	local placed: { Rect } = {}
	for _, item in ipairs(RaceSelectLayout.HALL_ITEMS) do
		for _, k in ipairs(HALL_SCALES) do
			local pw, ph = item.w * pxPerStud * k, item.h * pxPerStud * k
			if ph < HALL_MIN_HEIGHT then
				break
			end
			if pw > vw or ph > vh then
				continue
			end
			local best: Rect? = nil
			local bestScore = math.huge
			local rows = if item.standing then 0 else 24
			for i = 0, 40 do
				local cx = pw / 2 + (vw - pw) * i / 40
				for j = 0, rows do
					local cy = if item.standing then floorY - ph / 2 else ph / 2 + (vh - ph) * j / 24
					local r = rect(cx - pw / 2, cy - ph / 2, pw, ph)
					local ok = r.y >= 0 and r.y + r.h <= vh
					if ok and not item.standing then
						ok = r.y + r.h <= floorY - 0.3 * pxPerStud
					end
					if ok then
						for _, other in ipairs(occupied) do
							if overlaps(r, other) then
								ok = false
								break
							end
						end
					end
					if ok then
						for _, other in ipairs(placed) do
							if overlaps(rect(r.x - 4, r.y - 4, r.w + 8, r.h + 8), other) then
								ok = false
								break
							end
						end
					end
					if ok and overlapArea(r, body) > HALL_MAX_FIGURE_OVERLAP * r.w * r.h then
						ok = false
					end
					if ok then
						local dx = cx / vw - item.fx
						local dy = if item.standing then 0 else cy / vh - item.fy
						local score = dx * dx + dy * dy
						if score < bestScore then
							best, bestScore = r, score
						end
					end
				end
			end
			if best then
				table.insert(placed, best)
				table.insert(slots, {
					id = item.id,
					item = item.item,
					x = math.clamp(best.x + best.w / 2, best.w / 2, vw - best.w / 2), -- exact edges: no float overshoot
					y = best.y + best.h / 2,
					w = best.w,
					h = best.h,
					k = k,
					centerY = item.bottom + item.h / 2,
					standing = item.standing,
				})
				break
			end
		end
	end
	return slots
end

return RaceSelectLayout
