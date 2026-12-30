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
			assert(count(s.icons.specs) == 107, "expected 107 icon specs, got " .. count(s.icons.specs))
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
			assert(
				known.Legendary and s.theme.rarityColors.Legendary ~= nil,
				"Legendary is known client-side"
			)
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
			for name, c in pairs(s.theme.rarityTextColors) do
				check("text " .. name, c)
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
		name = "uikit rarity colours are the exact WoW border colours; text tokens are lightened",
		run = function(s)
			local exact = {
				Common = { 255, 255, 255 },
				Uncommon = { 30, 255, 0 },
				Rare = { 0, 112, 221 },
				Epic = { 163, 53, 238 },
				Legendary = { 255, 128, 0 },
			}
			local text = {
				Common = { 255, 255, 255 },
				Uncommon = { 80, 255, 60 },
				Rare = { 95, 170, 255 },
				Epic = { 200, 130, 255 },
				Legendary = { 255, 150, 40 },
			}
			for name, want in pairs(exact) do
				local got = s.theme.rarityColors[name]
				assert(
					got[1] == want[1] and got[2] == want[2] and got[3] == want[3],
					"border colour " .. name
				)
				local tc = s.theme.rarityTextColors[name]
				assert(
					tc[1] == text[name][1] and tc[2] == text[name][2] and tc[3] == text[name][3],
					"text " .. name
				)
				assert(s.theme.rarityTextColor(name) == tc, "rarityTextColor returns it")
			end
			assert(
				s.theme.rarityTextColor("Mythic") == s.theme.rarityTextColors.Common,
				"unknown text -> Common"
			)
			assert(s.theme.rarityTextColor(nil) == s.theme.rarityTextColors.Common, "nil text -> Common")
			assert(#s.theme.rarities == 5, "five rarities")
		end,
	},
	{
		name = "uikit rarity text tokens pass 4.5:1 on backgroundDeep and panelLight",
		run = function(s)
			local p = s.theme.palette
			for _, r in ipairs(s.theme.rarities) do
				local tc = s.theme.rarityTextColors[r]
				assert(tc ~= nil, "text token for " .. r)
				assert(s.theme.contrastRatio(tc, p.backgroundDeep) >= 4.5, r .. " text on backgroundDeep")
				assert(s.theme.contrastRatio(tc, p.panelLight) >= 4.5, r .. " text on panelLight")
			end
			for _, name in ipairs({ "bronze", "bronzeDark", "bronzeLight" }) do
				local c = p[name]
				assert(c ~= nil and #c == 3, name .. " bronze token")
			end
		end,
	},
	{
		name = "uikit client rarity names match the server ItemRules rarity names",
		run = function(s)
			local text = s.read("src/server/ItemRules.luau")
			local block = string.match(text, "ItemRules%.Rarities = (%b{})")
			assert(block ~= nil, "found the Rarities table")
			local server = {}
			for name in string.gmatch(block, 'name = "(%w+)"') do
				table.insert(server, name)
			end
			assert(#server == #s.theme.rarities, "same number of rarities")
			for i, name in ipairs(server) do
				assert(s.theme.rarities[i] == name, "rarity " .. i .. " is " .. name)
				assert(s.theme.rarityColors[name] ~= nil, "client colour for " .. name)
				assert(s.theme.rarityPips[name] == i - 1, "pips follow the rarity order for " .. name)
			end
		end,
	},
	{
		name = "uikit cellStyle is complete for every rarity and state; unknown input is Common/normal",
		run = function(s)
			local t = s.theme
			for _, r in ipairs(t.rarities) do
				for _, state in ipairs(t.cellStates) do
					local c = t.cellStyle(r, state)
					assert(c.rarity == r and c.state == state, "names")
					assert(c.borderColor == t.rarityColors[r] and c.glowColor == t.rarityColors[r], "colours")
					assert(c.textColor == t.rarityTextColors[r], "text colour")
					assert(type(c.thickness) == "number" and c.thickness >= 1, "thickness")
					assert(c.borderTransparency >= 0 and c.borderTransparency <= 1, "border transparency")
					assert(c.glowTransparency >= 0 and c.glowTransparency <= 1, "glow transparency")
					assert(c.pips >= 0 and c.pips <= 4 and c.pips == t.rarityPips[r], "pips")
					assert(type(c.innerRing) == "boolean", "inner ring flag")
				end
			end
			local function shape(state: string)
				local c = t.cellStyle("Rare", state)
				return c.thickness, c.glowTransparency, c.innerRing, c.borderTransparency
			end
			local a: number, b: number, c2: boolean, d: number = shape("normal")
			assert(a == 2 and b == 0.88 and not c2 and d == 0, "normal 2 / 0.88 / none")
			a, b, c2, d = shape("hover")
			assert(a == 2 and b == 0.65 and not c2 and d == 0, "hover 2 / 0.65 / none")
			a, b, c2, d = shape("selected")
			assert(a == 3 and b == 0.55 and c2 and d == 0, "selected 3 / 0.55 / inner ring")
			a, b, c2, d = shape("locked")
			assert(a == 1 and b == 1 and not c2 and d == 0.6, "locked 1 / 1 / none, border 0.6")
			-- State never changes colour or pips; rarity never changes thickness or glow.
			for _, state in ipairs(t.cellStates) do
				assert(t.cellStyle("Legendary", state).pips == 4, "pips depend on rarity only")
			end
			assert(t.cellStyle("Mythic", "normal").rarity == "Common", "unknown rarity -> Common")
			assert(t.cellStyle(nil, "normal").pips == 0, "nil rarity -> Common, no pips")
			assert(t.cellStyle(42, "normal").rarity == "Common", "non-string rarity -> Common")
			assert(t.cellStyle("Rare", "bogus").state == "normal", "unknown state -> normal")
			assert(t.cellStyle("Rare", nil).state == "normal", "nil state -> normal")
		end,
	},
	{
		name = "uikit all 20 rarity x state combinations are decodable without colour",
		run = function(s)
			local t = s.theme
			local seen: { [string]: string } = {}
			local n = 0
			for _, r in ipairs(t.rarities) do
				for _, state in ipairs(t.cellStates) do
					local c = t.cellStyle(r, state)
					-- Only non-colour cues: pip count, border width, glow strength, inner ring, border fade.
					local key = table.concat({
						tostring(c.pips),
						tostring(c.thickness),
						tostring(c.glowTransparency),
						tostring(c.innerRing),
						tostring(c.borderTransparency),
					}, "|")
					assert(
						seen[key] == nil,
						r .. "/" .. state .. " is indistinguishable from " .. tostring(seen[key])
					)
					seen[key] = r .. "/" .. state
					n += 1
				end
			end
			assert(n == 20, "20 combinations")
		end,
	},
	{
		name = "uikit cell rings lie inside the cell footprint and derive strokeOverflow",
		run = function(s)
			local t = s.theme
			for _, state in ipairs(t.cellStates) do
				local rings = t.cellRings(state)
				assert(#rings == (if state == "selected" then 3 else 2), "ring count for " .. state)
				local overflow = 0
				local style = t.cellStyle("Rare", state)
				for _, ring in ipairs(rings) do
					-- The stroke is drawn outside its frame, so the ring spans [inset - thickness, inset].
					assert(
						ring.inset - ring.thickness >= 0,
						state .. " " .. ring.name .. " stays inside the cell"
					)
					overflow = math.max(overflow, ring.thickness - ring.inset)
				end
				assert(t.strokeOverflow(state) == overflow, "strokeOverflow is derived from the rings")
				assert(rings[1].thickness == style.thickness, "border ring has the style thickness")
				assert(rings[1].inset == style.thickness, "border inset equals its thickness")
				for _, gap in ipairs({ 2, 3 }) do
					assert(t.strokeOverflow(state) < gap, "overflow is smaller than the grid gap " .. gap)
					-- Adjacent cells: each outer ring edge sits at >= 0 inside its own cell, so the gap stays empty.
					assert(rings[1].inset - rings[1].thickness + gap > 0, "neighbouring borders do not touch")
				end
			end
			assert(t.strokeOverflow("bogus") == 0, "unknown state falls back to normal")
		end,
	},
	{
		name = "uikit pipLayout keeps pips inside the cell and clear of the key label and count",
		run = function(s)
			local t = s.theme
			for _, side in ipairs({ 28, 32, 56, 84 }) do
				local size = math.max(3, math.floor(side / 10))
				local pips = t.pipLayout(side, 4)
				assert(#pips == 4, "four pips at " .. side)
				local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
				for _, p in ipairs(pips) do
					assert(p.size == size, "size at " .. side)
					assert(
						p.x >= 0 and p.y >= 0 and p.x + p.size <= side and p.y + p.size <= side,
						"inside at " .. side
					)
					minX, maxX = math.min(minX, p.x), math.max(maxX, p.x + p.size)
					minY, maxY = math.min(minY, p.y), math.max(maxY, p.y + p.size)
				end
				assert(maxX - minX <= 0.4 * side and maxY - minY <= 0.4 * side, "block <= 40% of " .. side)
				assert(side - maxX >= 4 and minY >= 4, "4 px margin to the top-right corner at " .. side)
				-- 2x2 block, no overlap (gap 1).
				for i = 1, #pips do
					for j = i + 1, #pips do
						local a, b = pips[i], pips[j]
						local apart = a.x + a.size <= b.x
							or b.x + b.size <= a.x
							or a.y + a.size <= b.y
							or b.y + b.size <= a.y
						assert(apart, "pips do not overlap at " .. side)
					end
				end
				-- Hotbar slots are 32 px or larger: key label box (x 6-18, y 4-18 in the slot) and the count
				-- text (bottom 13 px of the inner area) stay clear of the pips.
				if side >= 32 then
					assert(minX >= 18, "clear of the key label at " .. side)
					assert(maxY < side - 3 - 2 - 13, "clear of the stack count at " .. side)
				end
			end
			assert(#t.pipLayout(56, 0) == 0 and #t.pipLayout(56, 1) == 1, "pip count follows rarity")
			assert(#t.pipLayout(56, 9) == 4, "at most four pips")
			assert(t.pipLayout(56, 2)[1].y == t.pipLayout(56, 2)[2].y, "first row fills first")
			-- A wide footprint puts the block at its right edge.
			assert(t.pipLayout(56, 1, 120)[1].x > t.pipLayout(56, 1)[1].x, "width places the block")
		end,
	},
	{
		name = "uikit styleCell source guard: one applier, named children, z layers, no tweens or connections",
		run = function(s)
			local kit = s.read("src/client/UiKit.luau")
			local body = string.match(kit, "function UiKit%.styleCell%(.-\nend\n") or ""
			assert(body ~= "", "found styleCell")
			for _, name in ipairs({ "RarityBorder", "RarityGlow", "RaritySelected", '"Pip"' }) do
				assert(has(kit, name), "named child " .. name)
			end
			assert(has(kit, "function UiKit.rarityOf("), "rarityOf for the loot panel")
			assert(
				has(kit, "local Z_BORDER, Z_GLOW, Z_SELECTED, Z_PIP = 3, 4, 5, 6"),
				"z layers 3-8 (above Inner 2, below Hit 9)"
			)
			assert(not has(kit, "TweenService") and not has(kit, ":Connect("), "no tweens, no connections")
			assert(
				not has(kit, "UIScale") and not has(body, "ImageLabel"),
				"no UIScale, no image in the cell styling (images only in drawIcon)"
			)
			for _, path in ipairs({
				"src/client/EldoriaInventoryGrid.luau",
				"src/client/EldoriaLootPanel.luau",
				"src/client/EldoriaEquipmentPanel.luau",
			}) do
				local text = s.read(path)
				assert(has(text, "kit.styleCell("), path .. " styles cells with kit.styleCell")
				assert(
					not has(text, "UIStroke"),
					path .. " draws no stroke of its own (rings stay inside the cell)"
				)
			end
			local grid = s.read("src/client/EldoriaInventoryGrid.luau")
			local _, moves = string.gsub(grid, "hitLayer%.InputChanged:Connect", "")
			assert(moves == 1, "stack hover reuses the one InputChanged handler")
			assert(
				has(grid, "stackFrames = {}") and has(grid, "setHoveredStack(nil)"),
				"hover state is cleared"
			)
			local loot = s.read("src/client/EldoriaLootPanel.luau")
			local _, steps = string.gsub(loot, "RenderStepped:Connect", "")
			assert(steps == 1, "the loot panel keeps exactly one RenderStepped connection")
			assert(has(loot, "kit.rarityOf("), "loot panel reads rarity through the kit")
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
				ImageLabel = true,
				TextButton = true,
				ScreenGui = true,
				UICorner = true,
				UIStroke = true,
				UIGradient = true,
				UIPadding = true,
				UITextSizeConstraint = true,
				UIListLayout = true,
				UIAspectRatioConstraint = true,
				-- U3 (character sheet, crafting, and the old EldoriaClient panels)
				ViewportFrame = true,
				Camera = true,
				ScrollingFrame = true,
				UIGridLayout = true,
			}
			local enums = {
				ApplyStrokeMode = true,
				AutomaticSize = true,
				CoreGuiType = true,
				FillDirection = true,
				Font = true,
				HorizontalAlignment = true,
				KeyCode = true,
				ScreenInsets = true,
				ScaleType = true,
				SortOrder = true,
				TextXAlignment = true,
				TextYAlignment = true,
				ZIndexBehavior = true,
			}
			local seenClasses = 0
			local seenEnums = 0
			for _, path in ipairs({
				"src/client/UiKit.luau",
				"tools/studio/ui-icon-gallery.luau",
				"src/client/EldoriaHotbar.client.luau",
				"src/client/EldoriaSurvival.client.luau",
				"src/client/EldoriaSprint.client.luau",
				"src/client/EldoriaClient.client.luau",
				"src/client/EldoriaCharacterSheet.luau",
				"src/client/EldoriaAvatarPortrait.luau",
			}) do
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
			assert(seenClasses >= 15, "the scan found the Instance creations")
			assert(seenEnums >= 15, "the scan found the enum uses")
		end,
	},
	{
		name = "uikit hud layout: hotbar slot size follows 54/64 and shrinks to 32",
		run = function(s)
			local l = s.layout
			assert(l.hotbarSlotSize(1280, 6, false) == 54, "PC slot 54")
			assert(l.hotbarSlotSize(1280, 6, true) == 64, "touch slot 64")
			assert(l.hotbarSlotSize(150, 6, false) == 32, "never below 32")
			assert(l.hotbarSlotSize(0 / 0, 6, false) == 32, "NaN width is safe")
			assert(l.hotbarSlotSize(1280, 0, false) == 54, "zero count treated as 1")
			local mid = l.hotbarSlotSize(420, 6, false)
			assert(mid >= 32 and mid <= 54, "shrinks in between")
			local hud = l.hud(1280, 6, false, true)
			assert(hud.slotSize == 54 and hud.hotbarWidth == 6 * 54 + 5 * 6, "hotbar width")
			assert(
				hud.hotbarBottom == 12 and hud.nameBottom == 12 + 54 + 6,
				"name label sits above the hotbar"
			)
			local normal = l.hud(1280, 6, false, false)
			assert(
				normal.hotbarWidth == hud.hotbarWidth and normal.nameBottom == hud.nameBottom,
				"hotbar is mode independent"
			)
			assert(hud.blocks.vitals.bottom >= hud.blocks.nameLabel.top, "vitals above the item name")
		end,
	},
	{
		name = "uikit hud layout: every element is centred or clear, nothing overlaps across viewports",
		run = function(s)
			local l = s.layout
			local function overlap(a: any, b: any): boolean
				return a.left < b.right and b.left < a.right and a.bottom < b.top and b.bottom < a.top
			end
			local TOP_BAR = 58 -- device pixels of the top bar; the mission banner lies below it
			local b = l.hud(1280, 6, false, true, 720).blocks
			assert(b.buttons.left == 14 and b.buttons.right == 262, "button row x 14-262 (EldoriaClient)")
			assert(b.buttons.bottom == 14 and b.buttons.top == 50, "button row 14-50 px (EldoriaClient)")
			local views = {
				{ 1920, 1080 },
				{ 1280, 720 },
				{ 1024, 768 },
				{ 1180, 820 },
				{ 932, 430 },
				{ 844, 390 },
				{ 750, 369 },
				{ 667, 375 },
				{ 640, 360 },
				{ 568, 320 },
			}
			for _, view in ipairs(views) do
				local w, h = view[1], view[2]
				for _, survival in ipairs({ false, true }) do
					for _, touch in ipairs({ false, true }) do
						local at = `{w}x{h} touch={touch} survival={survival}: `
						local all: { [string]: any } = {}
						if touch then
							local rects = l.touchHud(w, h, survival)
							for _, name in
								{
									"vitals",
									"health",
									"stamina",
									"hunger",
									"thirst",
									"heal",
									"weapon",
									"healingUse",
									"air",
									"spellName",
									"bossBar",
									"attack",
									"block",
									"sprint",
									"dodge",
									"sneak",
									"special",
									"nextSpell",
									"jump",
								}
							do
								local r = rects[name]
								if r then
									all[name] = {
										left = r.x,
										right = r.x + r.w,
										bottom = h - r.y - r.h,
										top = h - r.y,
									}
								end
							end
						else
							local hud = l.hud(w, 9, false, survival, h)
							for name, block in hud.blocks do
								all[name] = block
							end
							for name, block in hud.transients do
								all[name] = block
							end
						end
						local mission = l.missionLayout(w, touch, 0).banner
						local bottom = h - (mission.y + TOP_BAR + mission.h)
						-- A mouse window below 375 px height has no room for the stack under the mission banner.
						if touch or h >= 375 then
							all.mission = {
								left = mission.x,
								right = mission.x + mission.w,
								bottom = bottom,
								top = bottom + mission.h,
							}
						end
						assert(
							math.abs((all.vitals.left + all.vitals.right) / 2 - w / 2) <= 0.5,
							at .. "vitals centred"
						)
						local bars = { health = true, stamina = true, hunger = true, thirst = true }
						local names = {}
						for name, block in all do
							table.insert(names, name)
							assert(block.left >= 0 and block.right <= w, at .. name .. " inside x")
							assert(block.bottom >= 0 and block.top <= h, at .. name .. " inside y")
							if bars[name] then
								local v = all.vitals
								assert(
									block.left >= v.left
										and block.right <= v.right
										and block.bottom >= v.bottom
										and block.top <= v.top,
									at .. name .. " inside the panel"
								)
							end
						end
						table.sort(names)
						for i, first in names do
							for j = i + 1, #names do
								local second = names[j]
								local inPanel = first == "vitals" and bars[second]
									or second == "vitals" and bars[first]
								-- Below 1060 px nine hotbar slots reach over the button row (as before this change).
								local row = w < 1060
									and (
										first == "buttons" and second == "hotbar"
										or first == "hotbar" and second == "buttons"
									)
								if not inPanel and not row then
									assert(
										not overlap(all[first], all[second]),
										at .. first .. " and " .. second
									)
								end
							end
						end
						assert((all.stamina.top - all.stamina.bottom) >= 10, at .. "stamina shown")
					end
				end
			end
		end,
	},
	{
		name = "uikit top stack: notifications start below the panel that shows",
		run = function(s)
			local L = s.layout
			assert(L.notificationTop(false, false) == L.NOTIFY_TOP, "idle: at the top")
			assert(
				L.notificationTop(true, false) >= L.RUN_PANEL_TOP + L.RUN_PANEL_HEIGHT,
				"below the run panel"
			)
			assert(
				L.EXIT_PROGRESS_TOP >= L.RUN_PANEL_TOP + L.RUN_PANEL_HEIGHT - 1,
				"progress below the panel"
			)
			assert(
				L.notificationTop(true, true) >= L.EXIT_PROGRESS_TOP + L.EXIT_PROGRESS_HEIGHT,
				"below both"
			)
			for path, needle in pairs({
				["src/client/EldoriaExpeditionHud.client.luau"] = "UiLayout.RUN_PANEL_TOP)",
				["src/client/EldoriaRealmExit.client.luau"] = "UiLayout.EXIT_PROGRESS_TOP)",
				["src/client/EldoriaClient.client.luau"] = "UiLayout.notificationTop(",
			}) do
				assert(has(s.read(path), needle), path)
			end
		end,
	},
	{
		name = "uikit hud source guards: HUD files load UiKit safely and add no remotes",
		run = function(s)
			local hotbar = s.read("src/client/EldoriaHotbar.client.luau")
			local survival = s.read("src/client/EldoriaSurvival.client.luau")
			local sprint = s.read("src/client/EldoriaSprint.client.luau")
			for name: string, text: string in pairs({ hotbar = hotbar, survival = survival, sprint = sprint }) do
				assert(
					has(text, 'WaitForChild("UiKit", 10)'),
					name .. ": UiKit via WaitForChild with timeout"
				)
				assert(has(text, "pcall("), name .. ": UI load is wrapped in pcall")
				assert(
					has(text, "ScreenInsets.DeviceSafeInsets"),
					name .. ": one shared ScreenInsets setting"
				)
				assert(has(text, "ZIndexBehavior.Sibling"), name .. ": Sibling z-order")
				assert(not has(text, "rbxassetid"), name .. ": no asset ids")
				local _, guis = string.gsub(text, 'Instance%.new%("ScreenGui"%)', "")
				assert(guis == 1, name .. ": exactly one ScreenGui")
			end
			assert(has(hotbar, "task.spawn("), "hotbar loads UiKit asynchronously")
			assert(has(hotbar, 'Instance.new("TextButton")'), "hotbar slot has a TextButton overlay")
			assert(
				has(hotbar, "pressSlot(i)") and has(hotbar, "selectRemote:FireServer(index)"),
				"overlay keeps the select intent (through pressSlot)"
			)
			assert(has(hotbar, "kitFailed"), "hotbar has a fallback flag")
			assert(has(hotbar, "Enum.CoreGuiType.Backpack, true"), "fallback re-enables the Backpack")
			assert(has(hotbar, "if not kitFailed then"), "Backpack hiding and 1-9 keys honour kitFailed")
			assert(has(hotbar, "UiKit.tooltip("), "hotbar tooltip")
			assert(has(hotbar, "UiKit.slot("), "hotbar uses UiKit slots")
			-- The synchronous tail (Backpack hide + state request) comes before the async kit load.
			local tail = string.find(hotbar, "requestRemote:FireServer()", 1, true)
			local spawn = string.find(hotbar, "task.spawn(", 1, true)
			assert(tail and spawn and tail < spawn, "state request runs before the async UiKit load")
			local kitLoad = string.find(hotbar, 'WaitForChild("UiKit", 10)', 1, true)
			assert(kitLoad and tail < kitLoad, "UiKit is not required before the tail")
			assert(has(survival, "UiKit.bar(") and has(sprint, "UiKit.bar("), "bars use UiKit")
			local inputEnd = string.find(sprint, "-- ========================= Stamina bar", 1, true)
			local kitAt = string.find(sprint, 'WaitForChild("UiKit", 10)', 1, true)
			assert(inputEnd and kitAt and kitAt > inputEnd, "sprint loads UiKit after the input section")
			for name: string, text: string in pairs({ hotbar = hotbar, survival = survival, sprint = sprint }) do
				local _, remotesMade = string.gsub(text, 'Instance%.new%("RemoteEvent"%)', "")
				assert(remotesMade == 0, name .. ": creates no remotes")
			end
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
		name = "uikit item icon images: every spec has a well-formed, unique, catalogued image",
		run = function(s)
			local images = s.images.IMAGES
			local catalog = s.read("assets/catalog/roblox-asset-ids.md")
			local seen = {}
			-- Placeholder items without a rendered icon yet: UiKit.drawIcon keeps the code-drawn one.
			local pending = {
				BowElfYew = true,
				BowOrcHorn = true,
				CrossbowDwarfHeavy = true,
				StaffElfMoonwood = true,
				StaffHumanArchmage = true,
				ShieldHumanHeater = true,
				ShieldElfLeaf = true,
				ShieldDwarfIronbound = true,
				ShieldOrcScrapwood = true,
			}
			for id in pairs(s.icons.specs) do
				assert(
					(images[id] == nil) == (pending[id] == true),
					"missing image or stale pending entry: " .. id
				)
			end
			for id, image in pairs(images) do
				assert(s.icons.specs[id] ~= nil, "image for an item without a spec: " .. id)
				assert(s.images.valid(image), "malformed image id for " .. id)
				assert(
					seen[image] == nil,
					"duplicate image id " .. image .. " for " .. id .. " and " .. tostring(seen[image])
				)
				seen[image] = id
				assert(
					has(
						catalog,
						"| " .. id .. " | `" .. image .. "` | `assets/ui/item-icons/" .. id .. ".png` |"
					),
					"catalog row missing or different for " .. id
				)
				assert(has(s.read("assets/ui/item-icons/" .. id .. ".png"), "PNG"), "source png for " .. id)
			end
			assert(s.images.imageFor("Arrow") == images.Arrow, "imageFor a known item")
			assert(
				s.images.imageFor("NoSuchItem") == nil and s.images.imageFor(5) == nil,
				"unknown gives nil"
			)
			assert(s.images.imageFor("A", { A = "bad" }) == nil, "malformed gives nil")
			assert(
				has(catalog, "no commercial release before review"),
				"the licence caveat is in the catalog"
			)
			local kit = s.read("src/client/UiKit.luau")
			assert(has(kit, "ItemIconImages.imageFor("), "drawIcon asks ItemIconImages")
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
