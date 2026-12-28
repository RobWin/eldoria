--!strict
--[[
	Race UI kit (humans): image name -> Roblox image id, the nine-slice margins of the stretchable parts and the glow
	padding of the selected slot. Sources: assets/ui-race/human/{kit,icons}/*.png, margins in kit/slices.json (a test pins
	them). Ids, files and moderation note: assets/catalog/ui-race-asset-ids.md; provenance: docs/UI-RACE-PARTS.md.
	Separate from UiFrameImages (the older frame set, which keeps exactly its own names). Pure: no Roblox types.
	src/client/UiRaceSkin.luau draws with it.
]]

local UiRaceFrameImages = {}
-- Stretchable parts (nine-slice).
UiRaceFrameImages.IMAGES = {
	button = "rbxassetid://80598856470933",
	["button-menu-highlighted"] = "rbxassetid://107224788452109",
	["button-primary"] = "rbxassetid://107520161673333",
	divider = "rbxassetid://83450615800381",
	focus = "rbxassetid://119590024761156",
	header = "rbxassetid://88899346075184",
	panel = "rbxassetid://95669694918455",
	["quest-card"] = "rbxassetid://123832170742883",
	["quest-card-active"] = "rbxassetid://84711342338829",
	["ring-common"] = "rbxassetid://111418355350977",
	["ring-epic"] = "rbxassetid://118884591572084",
	["ring-legendary"] = "rbxassetid://100485227673143",
	["ring-rare"] = "rbxassetid://119549172834429",
	["ring-uncommon"] = "rbxassetid://78750485178259",
	slot = "rbxassetid://103260949759490",
	["slot-selected"] = "rbxassetid://129100588884595",
	tab = "rbxassetid://98711286369011",
	["tab-active"] = "rbxassetid://97029519102912",
	window = "rbxassetid://81559235634555",
} :: { [string]: string }

-- Drawn at a fixed aspect ratio, never sliced.
UiRaceFrameImages.ICONS = {
	backpack = "rbxassetid://114287824634923",
	bracket = "rbxassetid://110202595926442",
	chest = "rbxassetid://80616689265239",
	close = "rbxassetid://119877358774917",
	gear = "rbxassetid://74877345136068",
	lock = "rbxassetid://88321048513668",
	pennant = "rbxassetid://101283180503642",
	play = "rbxassetid://133298766265573",
	scroll = "rbxassetid://94507630332539",
} :: { [string]: string }

export type Slice = {
	left: number,
	top: number,
	right: number,
	bottom: number,
	width: number,
	height: number,
	horizontalOnly: boolean?,
}

-- Margins in source pixels (left, top, right, bottom) and the size of the PNG.
UiRaceFrameImages.SLICES = {
	button = { left = 48, top = 44, right = 48, bottom = 44, width = 384, height = 128 },
	["button-menu-highlighted"] = { left = 48, top = 44, right = 48, bottom = 44, width = 384, height = 128 },
	["button-primary"] = { left = 48, top = 44, right = 48, bottom = 44, width = 384, height = 128 },
	divider = { left = 24, top = 0, right = 24, bottom = 0, width = 256, height = 16, horizontalOnly = true },
	focus = { left = 34, top = 34, right = 34, bottom = 34, width = 128, height = 128 },
	header = { left = 48, top = 40, right = 48, bottom = 40, width = 384, height = 112 },
	panel = { left = 32, top = 32, right = 32, bottom = 32, width = 192, height = 192 },
	["quest-card"] = { left = 40, top = 34, right = 208, bottom = 34, width = 512, height = 128 },
	["quest-card-active"] = { left = 40, top = 34, right = 208, bottom = 34, width = 512, height = 128 },
	["ring-common"] = { left = 38, top = 38, right = 38, bottom = 38, width = 128, height = 128 },
	["ring-epic"] = { left = 38, top = 38, right = 38, bottom = 38, width = 128, height = 128 },
	["ring-legendary"] = { left = 38, top = 38, right = 38, bottom = 38, width = 128, height = 128 },
	["ring-rare"] = { left = 38, top = 38, right = 38, bottom = 38, width = 128, height = 128 },
	["ring-uncommon"] = { left = 38, top = 38, right = 38, bottom = 38, width = 128, height = 128 },
	slot = { left = 30, top = 30, right = 30, bottom = 30, width = 128, height = 128 },
	["slot-selected"] = { left = 40, top = 40, right = 40, bottom = 40, width = 148, height = 148 },
	tab = { left = 40, top = 36, right = 40, bottom = 36, width = 320, height = 96 },
	["tab-active"] = { left = 40, top = 36, right = 40, bottom = 36, width = 320, height = 96 },
	window = { left = 60, top = 60, right = 60, bottom = 60, width = 256, height = 256 },
} :: { [string]: Slice }

-- slot-selected carries its glow outside the frame: draw it GLOW_PAD * SliceScale larger on every side.
UiRaceFrameImages.GLOW_PAD = 10

return UiRaceFrameImages
