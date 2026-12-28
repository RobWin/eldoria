--!strict
-- The HUD icon atlas: rectangles against atlas.json and the PNG, the image id against its catalog row, the race fallback,
-- and every tile name the HUD scripts use. Nothing is rendered.
-- Subject: { atlas = HudIconAtlas, frames = UiFrameImages, races = RaceData ids, read = fs.readFile, json }.
type Case = { name: string, run: (any) -> () }

local FOLDER = "assets/ui/hud-icons/"
local RACE_FOLDERS: { [string]: string } = {
	Human = FOLDER,
	Elf = FOLDER .. "elf/",
	Dwarf = FOLDER .. "dwarf/",
	Orc = FOLDER .. "orc/",
}

local cases: { Case } = {
	{
		name = "hud icon atlas: rectangles and size equal atlas.json and the PNG",
		run = function(s)
			for race, folder in pairs(RACE_FOLDERS) do
				local json = s.json(s.read(folder .. "atlas.json"))
				assert(json.width == s.atlas.WIDTH and json.height == s.atlas.HEIGHT, race .. " size")
				assert(json.tile == s.atlas.TILE, race .. " tile")
				for name, rect in pairs(json.rects) do
					local own = assert(s.atlas.RECTS[name], race .. ": module lacks " .. name)
					for _, key in ipairs({ "x", "y", "w", "h" }) do
						assert(own[key] == rect[key], race .. " " .. name .. ": " .. key)
					end
				end
				for name in pairs(s.atlas.RECTS) do
					assert(json.rects[name], race .. ": atlas.json lacks " .. name)
				end
				local png = s.read(folder .. "atlas.png")
				assert(string.sub(png, 2, 4) == "PNG", race .. " PNG")
				local w, h = string.unpack(">I4I4", png, 17)
				assert(w == s.atlas.WIDTH and h == s.atlas.HEIGHT, race .. " PNG size")
			end
		end,
	},
	{
		name = "hud icon atlas: a race without its own set uses the human one; ids are valid and catalogued",
		run = function(s)
			local human = s.atlas.IMAGES.Human
			for _, race in ipairs({ "Elf", "Dwarf", "Orc", "nobody", "" }) do
				assert(s.atlas.imageFor(race) == (s.atlas.IMAGES[race] or human), race)
			end
			assert(s.atlas.imageFor(nil) == human and s.atlas.imageFor(5) == human, "no race")
			local catalog = s.read("assets/catalog/ui-race-asset-ids.md")
			for race, image in pairs(s.atlas.IMAGES) do
				assert(s.races[race], race .. " is no race id")
				assert(s.frames.valid(image), race .. " id")
				local id = string.match(image, "%d+$") :: string
				local folder = assert(RACE_FOLDERS[race], race .. " has no folder")
				assert(
					string.find(catalog, "| " .. id .. " | " .. folder .. "atlas.png |", 1, true),
					race .. " catalog row names " .. folder
				)
			end
			for race in pairs(RACE_FOLDERS) do
				assert(s.atlas.IMAGES[race], race .. " has an uploaded id")
			end
		end,
	},
	{
		name = "hud icon atlas: every tile name in the HUD scripts exists",
		run = function(s)
			local seen = 0
			for _, script in ipairs({ "TouchHud", "Health", "Sprint", "Hotbar" }) do
				local source = s.read("src/client/Eldoria" .. script .. ".client.luau")
				for name in string.gmatch(source, '"(%a+%-[%a%-]+)"') do
					if string.find(name, "^ring%-") or string.find(name, "^icon%-") then
						seen += 1
						assert(s.atlas.RECTS[name], script .. " uses " .. name)
					end
				end
			end
			assert(seen >= 12, "the scan found the names")
		end,
	},
}

return cases
