--!strict
-- Tests for the ornate UI frame art (issue #2): image ids and catalog rows, PNG sizes and slice margins, slice rects and
-- scales for small controls, source pins of UiFrames and the two windows, and the Loc keys they use (en and de).
-- Subject: { frames = UiFrameImages, loc, items = ItemData, questDefs, read = fs.readFile, json }.
type Case = { name: string, run: (any) -> () }

local SETTLEMENT = "src/client/EldoriaSettlement.client.luau"
local QUESTS = "src/client/EldoriaQuests.client.luau"
local FRAMES = "src/client/UiFrames.luau"

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function pngSize(data: string): (number, number)
	assert(string.sub(data, 2, 4) == "PNG", "not a PNG")
	local w1, w2, w3, w4, h1, h2, h3, h4 = string.byte(data, 17, 24)
	return ((w1 * 256 + w2) * 256 + w3) * 256 + w4, ((h1 * 256 + h2) * 256 + h3) * 256 + h4
end

-- Every statically written Loc key of a source text: L("key"... and localised("key"...
local function staticKeys(source: string): { string }
	local keys = {}
	for _, pattern in ipairs({
		'L%("([%w_%.%-]+)"',
		'localised%(%s*"([%w_%.%-]+)"',
		'Loc%.format%("([%w_%.%-]+)"',
	}) do
		for key in string.gmatch(source, pattern) do
			table.insert(keys, key)
		end
	end
	return keys
end

local function checkKey(loc: any, key: string)
	local entry = loc.CATALOG[key]
	assert(entry ~= nil, "Loc key missing: " .. key)
	assert(type(entry.en) == "string" and entry.en ~= "", "en text missing: " .. key)
	assert(type(entry.de) == "string" and entry.de ~= "", "de text missing: " .. key)
end

local cases: { Case } = {
	{
		name = "ui frames: ids are valid, unique and catalogued; PNG sizes and margins match slices.json",
		run = function(s)
			local frames = s.frames
			local catalog = s.read("assets/catalog/roblox-asset-ids.md")
			local slices = s.json(s.read("tools/gen/ui/slices.json"))
			local seen = {}
			local n = 0
			for name, image in pairs(frames.IMAGES) do
				n += 1
				assert(frames.valid(image), "malformed id for " .. name)
				assert(seen[image] == nil, "duplicate id " .. image)
				seen[image] = name
				assert(
					has(
						catalog,
						"| " .. name .. " | `" .. image .. "` | `assets/ui/frames/" .. name .. ".png` |"
					),
					"catalog row missing or different for " .. name
				)
				local slice = frames.SLICES[name]
				assert(slice ~= nil, "no slice for " .. name)
				local w, h = pngSize(s.read("assets/ui/frames/" .. name .. ".png"))
				assert(w == slice.width and h == slice.height, name .. " PNG size differs from SLICES")
				local json = slices[name .. ".png"]
				assert(json ~= nil, "slices.json lacks " .. name)
				assert(
					json.left == slice.left
						and json.top == slice.top
						and json.right == slice.right
						and json.bottom == slice.bottom
						and json.size[1] == slice.width
						and json.size[2] == slice.height,
					name .. ": SLICES differs from slices.json"
				)
			end
			assert(n == 7, "seven uploaded frames, got " .. n)
			assert(frames.imageFor("window") == frames.IMAGES.window, "imageFor a known frame")
			assert(frames.imageFor("nope") == nil and frames.imageFor(5) == nil, "unknown gives nil")
			assert(frames.imageFor("a", { a = "bad" }) == nil, "malformed gives nil")
		end,
	},
	{
		name = "ui frames: slice rects stay inside the art and the scale keeps margins inside small controls",
		run = function(s)
			local frames = s.frames
			for name, slice in pairs(frames.SLICES) do
				local x0, y0, x1, y1 = frames.centerRect(name)
				assert(x0 and y0 and x1 and y1, name .. " rect")
				assert(x0 >= 0 and y0 >= 0 and x1 <= slice.width and y1 <= slice.height, name .. " inside")
				assert(x1 - x0 >= 2 and y1 - y0 >= 2, name .. " keeps a centre band")
				if not slice.horizontalOnly then
					assert(x0 == slice.left and y0 == slice.top, name .. " margins are the rect")
					assert(
						x1 == slice.width - slice.right and y1 == slice.height - slice.bottom,
						name .. " far margins"
					)
				end
				for _, size in ipairs({
					{ 20, 20 },
					{ 44, 30 },
					{ 52, 52 },
					{ 150, 48 },
					{ 400, 70 },
					{ 920, 530 },
				}) do
					local scale = frames.sliceScale(name, size[1], size[2])
					assert(scale >= frames.MIN_SCALE, name .. " scale range")
					local sideX = (slice.left + slice.right) * scale
					assert(
						sideX <= size[1],
						string.format("%s %dx%d: side margins %.1f too wide", name, size[1], size[2], sideX)
					)
					if not slice.horizontalOnly then
						local sideY = (slice.top + slice.bottom) * scale
						assert(
							sideY <= size[2],
							string.format("%s %dx%d: margins %.1f too tall", name, size[1], size[2], sideY)
						)
						assert(scale <= frames.MAX_SCALE, name .. " never above MAX_SCALE")
					end
				end
			end
			assert(frames.centerRect("nope") == nil, "unknown name")
			for _, bad in ipairs({ 0, -4, 0 / 0, math.huge }) do
				assert(frames.sliceScale("button", bad, 40) == frames.MIN_SCALE, "bad width")
				assert(frames.sliceScale("button", 40, bad) == frames.MIN_SCALE, "bad height")
			end
			assert(frames.sliceScale("button", "x", 40) == frames.MIN_SCALE, "non-number")
			assert(frames.sliceScale("nope", 40, 40) == frames.MIN_SCALE, "unknown name")
			-- A 40 px high button gets about 9 px margins, a big window the maximum.
			assert(math.abs(frames.sliceScale("button", 200, 40) * 46 - 8.0) < 0.5, "button margin")
			assert(frames.sliceScale("window", 920, 530) == frames.MAX_SCALE, "window uses the maximum")
			-- The banner follows its height.
			assert(math.abs(frames.sliceScale("banner", 460, 76) - 76 / 160) < 1e-9, "banner scale")
		end,
	},
	{
		name = "ui frames source pins: nine-slice ImageLabels, sibling frames behind TextButtons, never ImageButton",
		run = function(s)
			local frames = s.read(FRAMES)
			for _, needle in ipairs({
				"ScaleType.Slice",
				"SliceCenter",
				"SliceScale",
				"function UiFrames.behind(",
			}) do
				assert(has(frames, needle), "UiFrames lacks " .. needle)
			end
			assert(has(frames, "object.ZIndex - 1"), "the image is a sibling with a lower ZIndex")
			assert(has(frames, 'GetPropertyChangedSignal("Visible")'), "Visible stays in step")
			assert(not has(frames, "rbxassetid"), "no asset id in UiFrames")
			for _, path in ipairs({ FRAMES, SETTLEMENT, QUESTS }) do
				assert(not has(s.read(path), "ImageButton"), path .. " must not use ImageButton")
			end
			-- UiKit.panel stays as it was: no frame art in it.
			assert(not has(s.read("src/client/UiKit.luau"), "UiFrames"), "UiKit does not use UiFrames")
			local settlement = s.read(SETTLEMENT)
			for _, needle in ipairs({
				'"Take"',
				'"Store"',
				'list("Stash"',
				'list("Depositable"',
				'list("StashGrid"',
			}) do
				assert(has(settlement, needle), "settlement lacks " .. needle)
			end
			local quests = s.read(QUESTS)
			assert(has(quests, "Enum.ZIndexBehavior.Sibling"), "quests set ZIndexBehavior explicitly")
			assert(has(quests, "UIScale"), "quests fit with a UIScale")
			assert(has(quests, "QuestDefs.get("), "quests read the defs by id")
		end,
	},
	{
		name = "ui frames loc: every key of the settlement and quest windows exists in en and de",
		run = function(s)
			local loc = s.loc
			for _, path in ipairs({ SETTLEMENT, QUESTS }) do
				local keys = staticKeys(s.read(path))
				assert(#keys >= 8, path .. ": the scan found the keys")
				for _, key in ipairs(keys) do
					if string.sub(key, -1) ~= "." then -- a prefix of a key built at run time: checked below
						checkKey(loc, key)
					end
				end
			end
			for _, id in ipairs({ "stash", "bench", "hideout" }) do
				checkKey(loc, "settle.tab." .. id)
			end
			for _, status in ipairs({ "pending", "active", "ready", "done" }) do
				checkKey(loc, "quests.status." .. status)
			end
			for _, verb in ipairs({ "kill", "craft", "gather", "use", "build", "clear", "other" }) do
				checkKey(loc, "quests.verb." .. verb)
			end
			for _, stage in ipairs({ "campfire", "tent", "house" }) do
				checkKey(loc, "hideout.stage." .. stage)
			end
			-- Every code the settlement session can answer with a plain sentence has a German text (materials-lost keeps the server text).
			local session = s.read("src/shared/Eldoria/SettlementSession.luau")
			local codes = 0
			for code in string.gmatch(session, '\t%["?([%w%-]+)"?%] = "[^"]+",') do
				if
					code ~= "materials-lost"
					and code ~= "refreshed"
					and code ~= "purchased"
					and code ~= "purchases-unavailable"
				then
					codes += 1
					checkKey(loc, "settle.msg." .. code)
				end
			end
			assert(codes >= 20, "the scan found the session messages, got " .. codes)
			assert(loc.format("settle.tab.bench", nil, "de-de") == "Werkbank", "German first")
			assert(loc.format("settle.tab.bench", nil, "en-us") == "Workbench", "English")
		end,
	},
	{
		name = "ui frames loc: quests, recipes and costs are localised; item names fall back to ItemData",
		run = function(s)
			local loc = s.loc
			local itemIds: { [string]: boolean } = {}
			for _, def in ipairs(s.questDefs.Defs) do
				checkKey(loc, "quests." .. def.id .. ".name")
				checkKey(loc, "quests." .. def.id .. ".desc")
				for _, objective in ipairs(def.objectives) do
					if s.items.Get(objective.target) then
						itemIds[objective.target] = true
					else
						checkKey(loc, "quests.target." .. objective.target)
					end
				end
				for _, reward in ipairs(def.rewards) do
					itemIds[reward.item] = true
				end
			end
			for product, recipe in pairs(s.items.Recipes) do
				itemIds[product] = true
				for ingredient in pairs(recipe.Ingredients) do
					itemIds[ingredient] = true
				end
			end
			for _, stage in ipairs({ "campfire", "tent", "house" }) do
				for itemId in pairs(s.hideoutCosts and s.hideoutCosts[stage] or {}) do
					itemIds[itemId] = true
				end
			end
			for _, cost in pairs(s.settlementCosts or {}) do
				for itemId in pairs(cost) do
					itemIds[itemId] = true
				end
			end
			for itemId in pairs(itemIds) do
				checkKey(loc, "item." .. itemId)
			end
			assert(loc.itemName("Wood", "Wood", "de-de") == "Holz", "German item name")
			assert(loc.itemName("Wood", "Wood", "en-us") == "Wood", "English item name")
			assert(loc.itemName("NoSuchItem", "Fallback", "de-de") == "Fallback", "ItemData name as fallback")
			assert(loc.itemName("NoSuchItem", nil, "de-de") == "NoSuchItem", "the id as the last resort")
		end,
	},
}

return cases
