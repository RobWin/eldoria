--!strict
-- Tests for the UI foundation: UiTheme, ItemIcons, UiLayout (pure) and source guards for UiKit/gallery.
-- Subject: { icons, theme, layout, items = ItemData.Items, read = fs.readFile }.
type Case = { name: string, run: (any) -> () }

local function count(t: { [any]: any }): number
	local n = 0
	for _ in pairs(t) do
		n += 1
	end
	return n
end

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function inside(pos: { x: number, y: number }, w: number, h: number, vw: number, vh: number): boolean
	return pos.x >= 0 and pos.y >= 0 and pos.x + w <= vw and pos.y + h <= vh
end

local cases: { Case } = {
	{
		name = "uikit icons cover exactly the ItemData ids",
		run = function(s)
			for id in pairs(s.items) do
				assert(s.icons.specs[id] ~= nil, "missing icon for " .. id)
			end
			for id in pairs(s.icons.specs) do
				assert(s.items[id] ~= nil, "icon for unknown item " .. id)
			end
			assert(count(s.icons.specs) == 29, "expected 29 icon specs, got " .. count(s.icons.specs))
		end,
	},
	{
		name = "uikit icon specs validate and get never returns nil",
		run = function(s)
			local problems = s.icons.validate()
			assert(#problems == 0, "validate: " .. table.concat(problems, "; "))
			assert(s.icons.get("NoSuchItem").archetype == "generic", "unknown id is generic")
			assert(s.icons.get(nil).archetype == "generic", "nil id is generic")
			assert(s.icons.get(42).archetype == "generic", "non-string id is generic")
		end,
	},
	{
		name = "uikit icon validate reports bad data",
		run = function(s)
			s.icons.specs.__Bad = { archetype = "nope", tint = { 300, 0, 0 }, accent = { 1, 2 } }
			local problems = s.icons.validate()
			s.icons.specs.__Bad = nil
			assert(#problems >= 3, "expected archetype, tint and accent problems, got " .. #problems)
			assert(#s.icons.validate() == 0, "cleanup restores a clean state")
		end,
	},
	{
		name = "uikit every item rarity is known and has a colour",
		run = function(s)
			local known = {}
			for _, r in ipairs(s.theme.rarities) do
				known[r] = true
				local c = s.theme.rarityColors[r]
				assert(c ~= nil and #c == 3, "colour for " .. r)
				assert(s.theme.rarityColor(r) == c, "rarityColor returns it")
			end
			for id, def in pairs(s.items) do
				assert(known[def.rarity], "unknown rarity on " .. id)
			end
			assert(s.theme.rarityColor("Mythic") == s.theme.rarityColors.Common, "unknown -> Common")
			assert(s.theme.rarityColor(nil) == s.theme.rarityColors.Common, "nil -> Common")
			assert(s.items.IronSword.rarity == "Uncommon", "IronSword Uncommon")
			assert(s.items.ElderStaff.rarity == "Rare", "ElderStaff Rare")
			assert(s.items.Wood.rarity == "Common", "Wood Common")
		end,
	},
	{
		name = "uikit palette values are valid colours and contrast is readable",
		run = function(s)
			local function check(name: string, c: { number })
				assert(#c == 3, name .. " has 3 channels")
				for _, v in ipairs(c) do
					assert(v >= 0 and v <= 255 and v == math.floor(v), name .. " channel in 0-255")
				end
			end
			for name, c in pairs(s.theme.palette) do
				check(name, c)
			end
			for name, c in pairs(s.theme.rarityColors) do
				check(name, c)
			end
			local p = s.theme.palette
			assert(s.theme.contrastRatio(p.text, p.background) >= 4.5, "text on background")
			assert(s.theme.contrastRatio(p.text, p.panel) >= 4.5, "text on panel")
			assert(s.theme.contrastRatio(p.accent, p.background) >= 3, "accent on background")
			assert(s.theme.contrastRatio({ 0, 0, 0 }, { 255, 255, 255 }) > 20.9, "black on white is 21")
			assert(math.abs(s.theme.contrastRatio(p.text, p.text) - 1) < 1e-9, "same colour is 1")
		end,
	},
	{
		name = "uikit layout clamps fractions and bars safely",
		run = function(s)
			local l = s.layout
			assert(l.clampFraction(0.5) == 0.5, "inside")
			assert(l.clampFraction(-1) == 0, "negative")
			assert(l.clampFraction(5) == 1, "above one")
			assert(l.clampFraction(0 / 0) == 0, "NaN")
			assert(l.clampFraction(math.huge) == 1, "+inf")
			assert(l.clampFraction(-math.huge) == 0, "-inf")
			assert(l.clampFraction("x") == 0, "non-number")
			assert(l.barFraction(50, 100) == 0.5, "half")
			assert(l.barFraction(150, 100) == 1, "over max")
			assert(l.barFraction(10, 0) == 0, "zero max")
			assert(l.barFraction(10, -5) == 0, "negative max")
			assert(l.barFraction(0 / 0, 100) == 0, "NaN value")
			assert(l.barFraction(10, math.huge) == 0, "inf max")
		end,
	},
	{
		name = "uikit layout grid cells and rows",
		run = function(s)
			local l = s.layout
			local c = l.gridCell(1, 4, 56, 6)
			assert(c.col == 0 and c.row == 0 and c.x == 0 and c.y == 0, "first cell")
			c = l.gridCell(6, 4, 56, 6)
			assert(c.col == 1 and c.row == 1 and c.x == 62 and c.y == 62, "wraps to next row")
			c = l.gridCell(3, 0, 10, 2)
			assert(c.col == 0 and c.row == 2, "0 columns treated as 1")
			c = l.gridCell(0 / 0, 4, 10, 2)
			assert(c.col == 0 and c.row == 0, "NaN index")
			assert(l.gridRows(0, 4) == 0, "no rows")
			assert(l.gridRows(4, 4) == 1, "exact row")
			assert(l.gridRows(5, 4) == 2, "partial row")
			assert(l.gridRows(7, 0) == 7, "0 columns treated as 1")
			assert(l.gridRows(math.huge, 4) == 0, "inf count safe")
			assert(l.gridRows(-3, 4) == 0, "negative count")
		end,
	},
	{
		name = "uikit layout tooltip stays inside the viewport at every edge",
		run = function(s)
			local l = s.layout
			local vw, vh, w, h = 800, 600, 220, 140
			local points = {
				{ 0, 0 },
				{ vw, 0 },
				{ 0, vh },
				{ vw, vh },
				{ vw - 5, 300 },
				{ 400, vh - 5 },
				{ 400, 300 },
				{ -50, -50 },
				{ vw + 500, vh + 500 },
			}
			for _, p in ipairs(points) do
				local pos = l.tooltipPosition(p[1], p[2], w, h, vw, vh, 12)
				assert(inside(pos, w, h, vw, vh), "inside at " .. p[1] .. "," .. p[2])
			end
			local mid = l.tooltipPosition(100, 100, w, h, vw, vh, 12)
			assert(mid.x == 112 and mid.y == 112, "normal placement is right/below the cursor")
			local flip = l.tooltipPosition(vw - 10, vh - 10, w, h, vw, vh, 12)
			assert(flip.x < vw - 10 and flip.y < vh - 10, "flips left/up")
			local nan = l.tooltipPosition(0 / 0, 0 / 0, w, h, vw, vh, 12)
			assert(inside(nan, w, h, vw, vh), "NaN mouse")
			-- Non-finite sizes must still give a finite position (treated as an empty tooltip / viewport).
			for _, bad in ipairs({ 0 / 0, math.huge, -math.huge }) do
				local a = l.tooltipPosition(100, 100, bad, h, vw, vh, 12)
				local b = l.tooltipPosition(100, 100, w, bad, vw, vh, 12)
				local c = l.tooltipPosition(100, 100, w, h, bad, vh, 12)
				local d = l.tooltipPosition(100, 100, w, h, vw, bad, 12)
				for _, pos in ipairs({ a, b, c, d }) do
					assert(
						pos.x == pos.x
							and pos.y == pos.y
							and math.abs(pos.x) ~= math.huge
							and math.abs(pos.y) ~= math.huge,
						"finite position for non-finite size " .. tostring(bad)
					)
				end
			end
		end,
	},
	{
		name = "uikit source guards: only valid Roblox classes and enums are created",
		run = function(s)
			-- Nothing renders in Lune, so a typo such as UIAspectRatio (the real class is
			-- UIAspectRatioConstraint) would only fail in Studio. Keep the used names on an explicit allowlist.
			local classes = {
				Frame = true,
				TextLabel = true,
				ScreenGui = true,
				UICorner = true,
				UIStroke = true,
				UIGradient = true,
				UIPadding = true,
				UIListLayout = true,
				UIAspectRatioConstraint = true,
			}
			local enums = {
				ApplyStrokeMode = true,
				AutomaticSize = true,
				Font = true,
				SortOrder = true,
				TextXAlignment = true,
				TextYAlignment = true,
				ZIndexBehavior = true,
			}
			local seenClasses = 0
			local seenEnums = 0
			for _, path in ipairs({ "src/client/UiKit.luau", "tools/studio/ui-icon-gallery.luau" }) do
				local text = s.read(path)
				for _, pattern in ipairs({ 'make%("(%w+)"', 'Instance%.new%("(%w+)"' }) do
					for name in string.gmatch(text, pattern) do
						seenClasses += 1
						assert(classes[name], path .. ": class not on the allowlist (typo?): " .. name)
					end
				end
				for name in string.gmatch(text, "Enum%.(%w+)%.") do
					seenEnums += 1
					assert(enums[name], path .. ": enum not on the allowlist (typo?): " .. name)
				end
			end
			assert(seenClasses >= 10, "the scan found the Instance creations")
			assert(seenEnums >= 5, "the scan found the enum uses")
		end,
	},
	{
		name = "uikit layout count and key labels",
		run = function(s)
			local l = s.layout
			assert(l.formatCount(1) == "", "1 hidden")
			assert(l.formatCount(0) == "", "0 hidden")
			assert(l.formatCount(2) == "2", "2")
			assert(l.formatCount(999) == "999", "999")
			assert(l.formatCount(1000) == "1k", "1000")
			assert(l.formatCount(1500) == "1.5k", "1500")
			assert(l.formatCount(99999) == "99k", "99999")
			assert(l.formatCount(2500000) == "2m", "millions")
			assert(l.formatCount(0 / 0) == "", "NaN")
			assert(l.formatCount(math.huge) == "", "inf")
			assert(l.formatCount("7") == "", "non-number")
			assert(l.slotKeyLabel(1) == "1" and l.slotKeyLabel(9) == "9", "1-9")
			assert(l.slotKeyLabel(10) == "0", "10 is 0")
			assert(l.slotKeyLabel(0) == "" and l.slotKeyLabel(11) == "", "out of range")
			assert(l.slotKeyLabel(0 / 0) == "", "NaN")
		end,
	},
	{
		name = "uikit source guards: UiKit is client-only drawing code",
		run = function(s)
			local kit = s.read("src/client/UiKit.luau")
			assert(not has(kit, "rbxassetid"), "no asset ids")
			assert(not has(kit, "RunService") and not has(kit, "RenderStepped"), "no per-frame work")
			assert(not has(kit, "Heartbeat") and not has(kit, "Stepped"), "no per-frame events")
			assert(not has(kit, "FireServer") and not has(kit, "InvokeServer"), "no remote calls")
			assert(not has(kit, "Remotes"), "no remotes")
			assert(not has(kit, "DataStore"), "no persistence")
			assert(has(kit, "WaitForChild("), "loads shared modules with WaitForChild")
			assert(has(kit, "LOAD_TIMEOUT"), "with a timeout")
			assert(
				has(kit, "UiTheme") and has(kit, "ItemIcons") and has(kit, "UiLayout"),
				"uses shared modules"
			)
			assert(not has(kit, "LocalPlayer"), "no player access at require time")
			local gallery = s.read("tools/studio/ui-icon-gallery.luau")
			assert(not has(gallery, "rbxassetid"), "gallery has no asset ids")
			assert(not has(gallery, "FireServer"), "gallery has no remotes")
		end,
	},
	{
		name = "uikit shared modules are pure data without Roblox types",
		run = function(s)
			for _, name in ipairs({ "UiTheme", "ItemIcons", "UiLayout" }) do
				local text = s.read("src/shared/Eldoria/" .. name .. ".luau")
				for _, word in ipairs({
					"Color3",
					"Vector2",
					"Vector3",
					"UDim",
					"Enum.",
					"Instance.new",
					"game:",
				}) do
					assert(not has(text, word), name .. " must not contain " .. word)
				end
				assert(not has(text, "rbxassetid"), name .. " no asset ids")
			end
		end,
	},
}

return cases
