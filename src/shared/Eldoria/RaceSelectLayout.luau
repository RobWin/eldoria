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

local function cardRects(x0: number, y0: number, cardW: number, cardH: number, gap: number): { CardLayout }
	local plateH = clamp(round(cardH * 0.2), 28, 56)
	local badgeSize = clamp(round(cardW * 0.15), 24, 40)
	local inset = clamp(round(cardW * 0.03), 4, 8)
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
			badge = rect(x + cardW - badgeSize - inset, y + inset, badgeSize, badgeSize),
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
		local buttonW = clamp(round(w * 0.2), 120, 320)
		local buttonH = clamp(round(h * 0.14), 48, 84)
		local colMaxW = math.floor(w * 0.48) - m
		local cardsAvailH = h - 2 * m - titleH - dividerH - 2 * g
		local cardW = math.floor((colMaxW - g) / 2)
		local cardH = math.floor((cardsAvailH - g) / 2)
		cardH = math.min(cardH, math.floor(cardW * 1.05))
		cardW = math.min(cardW, math.floor(cardH * 1.5))
		local colW = 2 * cardW + g
		local groupH = titleH + g + dividerH + g + 2 * cardH + g
		local groupY = m + math.max(0, math.floor((h - 2 * m - groupH) / 2))
		local title = rect(m, groupY, colW, titleH)
		local divider = rect(m, groupY + titleH + g, colW, dividerH)
		local cards = cardRects(m, groupY + titleH + g + dividerH + g, cardW, cardH, g)
		local continueButton = rect(w - m - buttonW, h - m - buttonH, buttonW, buttonH)
		local figureX = m + colW + m
		local figure = rect(figureX, m, w - m - figureX, continueButton.y - g - m)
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

RaceSelectLayout.PORTRAIT_PITCH_DEGREES = 8

-- Camera of the hall (a pinhole camera looking along the hall's depth axis, tilted down by `pitch` degrees
-- on portrait views and never turned sideways; eyeHeight is the camera height in studs): the distance
-- at which a figure of figureHeight studs (width about 0.75 of it) fills `region`, and the camera-space
-- offsets (right, up, studs at that distance) of the figure centre so that it appears in the middle of
-- `region` on a view of viewW x viewH pixels. fov is the vertical field of view in degrees.
function RaceSelectLayout.figureCamera(
	viewW: any,
	viewH: any,
	region: Rect,
	figureHeight: any,
	fov: any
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
	local byWidth = height * 0.75 * 1.06 * vh / (2 * half * regionW)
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

return RaceSelectLayout
