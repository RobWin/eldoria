--!strict
-- Data tests of the race UI art (inventory, equipment, loot and hideout windows): image ids and catalog rows, PNG sizes
-- and slice margins against kit/slices.json, slice scales at the sizes the windows use, and the text contrast of
-- UiTheme.kitPalette. The drawing behaviour is in RarityPanelsCases. Lune only: nothing is rendered.
-- Subject: { race = UiRaceFrameImages, frames = UiFrameImages, theme, read = fs.readFile, json }.
type Case = { name: string, run: (any) -> () }

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function pngSize(data: string): (number, number)
	assert(string.sub(data, 2, 4) == "PNG", "not a PNG")
	local w1, w2, w3, w4, h1, h2, h3, h4 = string.byte(data, 17, 24)
	return ((w1 * 256 + w2) * 256 + w3) * 256 + w4, ((h1 * 256 + h2) * 256 + h3) * 256 + h4
end

local cases: { Case } = {
	{
		name = "ui race art: ids are valid, unique and catalogued with their file",
		run = function(s)
			local catalog = s.read("assets/catalog/ui-race-asset-ids.md")
			local seen: { [string]: boolean } = {}
			local n = 0
			for folder, images in pairs({ kit = s.race.IMAGES, icons = s.race.ICONS }) do
				for name, image in pairs(images) do
					n += 1
					assert(s.frames.valid(image), "malformed id for " .. name)
					assert(not seen[image], "duplicate id " .. image)
					seen[image] = true
					local digits = string.match(image, "%d+$") :: string
					-- The six icons live in icons/, the fixed-size kit parts (close, bracket, pennant) in kit/.
					local file = if folder == "kit" or has(catalog, "| kit/" .. name .. ".png |")
						then "kit/" .. name .. ".png"
						else "icons/" .. name .. ".png"
					assert(
						has(catalog, "| " .. name .. " | " .. digits .. " | " .. file .. " |"),
						"catalog row missing or different for " .. name
					)
					assert(has(s.read("assets/ui-race/human/" .. file), "PNG"), "source png for " .. name)
				end
			end
			local rows = 0
			for _ in string.gmatch(catalog, "| [%a%-]+ | %d+ | %a+/") do
				rows += 1
			end
			assert(n == rows, string.format("%d ids in the module, %d catalog rows", n, rows))
		end,
	},
	{
		name = "ui race art: PNG sizes and margins equal kit/slices.json, and every stretchable part is listed",
		run = function(s)
			local json = s.json(s.read("assets/ui-race/human/kit/slices.json"))
			for name, part in pairs(json) do
				local slice = s.race.SLICES[name]
				assert(slice ~= nil and s.race.IMAGES[name] ~= nil, "module lacks " .. name)
				for _, key in ipairs({ "left", "top", "right", "bottom", "width", "height" }) do
					assert(slice[key] == part[key], name .. ": " .. key .. " differs")
				end
				assert(
					(slice.horizontalOnly == true) == (part.horizontalOnly == true),
					name .. ": horizontalOnly"
				)
				local w, h = pngSize(s.read("assets/ui-race/human/kit/" .. name .. ".png"))
				assert(w == slice.width and h == slice.height, name .. " PNG size differs")
			end
			for name in pairs(s.race.SLICES) do
				assert(json[name] ~= nil, "slices.json lacks " .. name)
			end
			for name in pairs(s.race.IMAGES) do
				assert(s.race.SLICES[name] ~= nil, "no slice for " .. name)
			end
			assert(s.race.GLOW_PAD == json["slot-selected"].glowPad, "glow padding")
		end,
	},
	{
		name = "ui race art: slice scales keep the margins inside 26, 32 and 52 px cells and the windows",
		run = function(s)
			local frames, slices = s.frames, s.race.SLICES
			local sizes = { { 26, 26 }, { 32, 32 }, { 52, 52 }, { 367, 390 }, { 560, 420 }, { 920, 530 } }
			for name, slice in pairs(slices) do
				local x0, y0, x1, y1 = frames.centerRect(name, slices)
				assert(x0 and x1 - x0 >= 2 and y1 - y0 >= 2, name .. " keeps a centre band")
				for _, size in ipairs(sizes) do
					local scale = frames.sliceScale(name, size[1], size[2], slices)
					assert(scale >= frames.MIN_SCALE, name .. " below MIN_SCALE")
					assert((slice.left + slice.right) * scale <= 0.8 * size[1] + 1e-9, name .. " too wide")
					if not slice.horizontalOnly then
						assert(scale <= frames.MAX_SCALE, name .. " above MAX_SCALE")
						assert(
							(slice.top + slice.bottom) * scale <= 0.8 * size[2] + 1e-9,
							name .. " too tall"
						)
					end
				end
			end
			assert(
				frames.sliceScale("window", 560, 420, slices) == frames.MAX_SCALE,
				"window uses the maximum"
			)
			assert(frames.centerRect("header") == nil, "the race names are unknown without their slices")
			assert(frames.sliceScale("slot", 52, 52) ~= nil, "the default slices stay")
		end,
	},
	{
		name = "ui race art: kit text colours contrast at least 4.5 with every navy background",
		run = function(s)
			local palette = s.theme.kitPalette
			for _, text in ipairs({ "gold", "text", "textDim", "good", "bad" }) do
				for _, back in ipairs({ "window", "cell", "button" }) do
					local ratio = s.theme.contrastRatio(palette[text], palette[back])
					assert(ratio >= 4.5, string.format("%s on %s: %.2f", text, back, ratio))
				end
			end
		end,
	},
}

return cases
