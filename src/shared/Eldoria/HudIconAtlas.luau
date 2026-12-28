--!strict
--[[
	HUD icon atlas of the phone HUD: tile name -> rectangle in the image, race -> image id. Sources:
	assets/ui/hud-icons/atlas.png and atlas.json (a test pins the rectangles), drawn by tools/gen/hud_icons.py. Id, hash and
	moderation note: assets/catalog/ui-race-asset-ids.md. Pure: no Roblox types. src/client/HudIcons.luau draws with it.
	Every race set has the same rectangles. An unknown race uses the human set; the elf, dwarf and orc sets are in assets/ui/hud-icons/{elf,dwarf,orc}/.
]]

local HudIconAtlas = {}

export type Rect = { x: number, y: number, w: number, h: number }

HudIconAtlas.WIDTH = 960
HudIconAtlas.HEIGHT = 960
HudIconAtlas.TILE = 160
HudIconAtlas.DEFAULT_RACE = "Human"

-- Keys are the race ids of RaceData (player attribute EldoriaRace).
HudIconAtlas.IMAGES = {
	Human = "rbxassetid://76755259575127",
	Elf = "rbxassetid://106986428806487",
	Dwarf = "rbxassetid://70893264077160",
	Orc = "rbxassetid://89426469077880",
} :: { [string]: string }

-- Row by row from the top left. "-dark" is the glyph for the gold ring-active.
local NAMES = {
	"ring-attack",
	"ring-active",
	"ring-normal",
	"icon-attack",
	"icon-attack-dark",
	"icon-block",
	"icon-block-dark",
	"icon-sprint",
	"icon-sprint-dark",
	"icon-dodge",
	"icon-dodge-dark",
	"icon-jump",
	"icon-jump-dark",
	"icon-sneak",
	"icon-sneak-dark",
	"icon-heal",
	"icon-cast",
	"icon-cast-dark",
	"icon-next-spell",
	"icon-next-spell-dark",
	"icon-throw",
	"icon-throw-dark",
	"icon-draw",
	"icon-draw-dark",
	"icon-shoot",
	"icon-shoot-dark",
	"icon-menu",
	"icon-menu-dark",
	"icon-heart",
	"icon-stamina",
	"icon-quest",
}

HudIconAtlas.RECTS = {} :: { [string]: Rect }
for index, name in ipairs(NAMES) do
	local columns = HudIconAtlas.WIDTH // HudIconAtlas.TILE
	HudIconAtlas.RECTS[name] = {
		x = (index - 1) % columns * HudIconAtlas.TILE,
		y = (index - 1) // columns * HudIconAtlas.TILE,
		w = HudIconAtlas.TILE,
		h = HudIconAtlas.TILE,
	}
end

function HudIconAtlas.imageFor(race: any): string
	return HudIconAtlas.IMAGES[race] or HudIconAtlas.IMAGES[HudIconAtlas.DEFAULT_RACE]
end

-- Sizes as a fraction of the button. The disc of ring-attack fills 81 % of its tile (the rest is glow), so the tile is
-- drawn larger: the disc covers the button and only the glow reaches over its edge.
function HudIconAtlas.ringScale(ring: string): number
	return if ring == "ring-attack" then 1.2 else 1
end

function HudIconAtlas.iconScale(ring: string?): number
	if ring == nil then
		return 1
	end
	return if ring == "ring-attack" then 0.8 else 0.72
end

return HudIconAtlas
