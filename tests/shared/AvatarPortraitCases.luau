--!strict
-- Tests for the avatar portrait: the pure placement (UiLayout.portraitRect, equipPanelWidth) and source
-- guards for EldoriaAvatarPortrait.luau and its wiring in the grid, loot and equipment panels.
-- Subject: { layout, read = fs.readFile }.
type Case = { name: string, run: (any) -> () }

local PORTRAIT = "src/client/EldoriaAvatarPortrait.luau"
local SHEET = "src/client/EldoriaCharacterSheet.luau"
local GRID = "src/client/EldoriaInventoryGrid.luau"
local LOOT = "src/client/EldoriaLootPanel.luau"
local EQUIP = "src/client/EldoriaEquipmentPanel.luau"

local MARGIN, GAP = 8, 12

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

-- Real window rects, derived from the modules' own constants and formulas (kept in sync by hand):
-- grid = EldoriaInventoryGrid.buildFrame (cell from UiLayout.cellSizeFor), equipment = EldoriaEquipmentPanel
-- (size DERIVED from UiLayout.characterWindowLayout over the real EquipmentView cells, the panel's numbers
-- below), loot = EldoriaLootPanel.buildFrame.
local EQUIP_EXTRA = { headerH = 28, footerH = 80, figureGap = 8 } -- TITLE_H, ARMOR_H, FIGURE_GAP of the panel
local function equipWindow(s: any, ringTwo: boolean?): any
	local core = if ringTwo then s.create({ ringSlots = 2 }) else s.core
	return s.layout.characterWindowLayout(s.view.slotLayout(core), 190, 300, 56, 6, 10, EQUIP_EXTRA)
end
local LOOT_W = 10 + (6 * 44 + 5 * 3) + 16 + (10 * 28 + 9 * 2) + 10 -- 613
local LOOT_H = (28 + 10 + 20 + math.max(6 * 44 + 5 * 3, 6 * 28 + 5 * 2) + 10) + 26 + 2 * 20 + 10 -- 423
local function windows(
	s: any,
	vw: number,
	vh: number,
	gridVisible: boolean,
	lootOpen: boolean,
	ringTwo: boolean?
): (any, any, any)
	local L = s.layout
	local cell = L.cellSizeFor(math.min(540, vw - 40), math.max(0, vh - 260), 10, 6, 3, 32, 52)
	local gridW, gridH = 10 * cell + 9 * 3, 6 * cell + 5 * 3
	local panelW, panelH = gridW + 20, 28 + 10 + gridH + 10 + 30 + 20 + 10
	local gridY = vh / 2 - panelH / 2
	local grid = if gridVisible then { x = 16, y = gridY, w = panelW, h = panelH } else nil
	local equip = nil
	if gridVisible and not lootOpen then
		local win = equipWindow(s, ringTwo)
		local eW, eH = win.w, win.h
		equip = {
			x = math.max(0, math.min(16 + panelW + 12, vw - eW)),
			y = math.max(0, math.min(gridY, vh - eH)),
			w = eW,
			h = eH,
		}
	end
	local loot = nil
	if lootOpen then
		local x = L.lootPanelX(vw, LOOT_W, 16 + panelW, gridVisible)
		loot = { x = x, y = vh / 2 - LOOT_H / 2, w = LOOT_W, h = LOOT_H }
	end
	return grid, equip, loot
end

local function apart(a: any, o: any): boolean
	local e = 1e-9
	return a.x + a.w + GAP <= o.x + e
		or o.x + o.w + GAP <= a.x + e
		or a.y + a.h + GAP <= o.y + e
		or o.y + o.h + GAP <= a.y + e
end

local cases: { Case } = {
	{
		name = "portrait equipPanelWidth: doll plus padding on both sides, bad input safe",
		run = function(s)
			local L = s.layout
			assert(L.equipPanelWidth(180, 10) == 200, "180 + 2 * 10")
			assert(
				L.equipPanelWidth(318, 10) == 338,
				"the character window: 2 cells + 2 gaps + figure, plus pads"
			)
			assert(L.equipPanelWidth(0 / 0, 10) == 20, "NaN doll width counts as 0")
			assert(L.equipPanelWidth("x", nil) == 0, "wrong types are 0")
			assert(L.equipPanelWidth(180, -5) == 180, "negative padding counts as 0")
		end,
	},
	{
		name = "portrait placement: never intersects a window (12 px gap) and stays inside the screen",
		run = function(s)
			local L = s.layout
			local placedCount = 0
			for _, size in ipairs({ { 1280, 720 }, { 1366, 768 }, { 1920, 1080 } }) do
				local vw, vh = size[1], size[2]
				for _, lootOpen in ipairs({ false, true }) do
					for _, gridVisible in ipairs({ false, true }) do
						local grid, equip, loot = windows(s, vw, vh, gridVisible, lootOpen)
						local label = vw
							.. "x"
							.. vh
							.. " loot="
							.. tostring(lootOpen)
							.. " grid="
							.. tostring(gridVisible)
						local r = L.portraitRect(vw, vh, 0.6, 250, 96, grid, equip, loot)
						if grid == nil and loot == nil then
							assert(r == nil, label .. ": nothing open, no portrait")
						elseif r ~= nil then
							placedCount += 1
							assert(r.x >= MARGIN and r.y >= MARGIN, label .. ": inside (top left)")
							assert(
								r.x + r.w <= vw - MARGIN and r.y + r.h <= vh - MARGIN,
								label .. ": inside (bottom right)"
							)
							assert(
								r.w >= 64 and r.h >= 96 and r.h <= 250 + 1e-9,
								label .. ": height in range"
							)
							assert(math.abs(r.w - r.h * 0.6) < 1e-9, label .. ": aspect kept")
							for _, o in ipairs({ grid or false, equip or false, loot or false }) do
								if o then
									assert(apart(r, o), label .. ": clear of a window")
								end
							end
						end
					end
				end
			end
			assert(placedCount >= 8, "the portrait fits in most cases (" .. placedCount .. ")")
		end,
	},
	{
		name = "portrait placement: grid and equipment open puts it right of them, vertically centred",
		run = function(s)
			local L = s.layout
			local grid, equip, loot = windows(s, 1920, 1080, true, false)
			local r = L.portraitRect(1920, 1080, 0.6, 250, 96, grid, equip, loot)
			assert(r ~= nil, "fits")
			local eW = (equip :: any).w
			assert(eW == equipWindow(s).w and eW == 338, "equipment window width is derived: " .. eW)
			assert(r.x == 585 + eW + GAP and r.h == 250 and r.w == 150, "candidate (a), preferred size")
			assert(math.abs(r.y - (1080 - 250) / 2) < 1e-9, "vertically centred")
		end,
	},
	{
		name = "portrait placement: beside grid + character window (loot closed), both cores, small screens degrade",
		run = function(s)
			local L = s.layout
			for _, ringTwo in ipairs({ false, true }) do
				for _, size in ipairs({ { 1280, 720 }, { 1366, 768 }, { 1920, 1080 } }) do
					local vw, vh = size[1], size[2]
					local label = vw .. "x" .. vh .. " ring2=" .. tostring(ringTwo)
					local grid, equip = windows(s, vw, vh, true, false, ringTwo)
					assert(grid ~= nil and equip ~= nil, label .. ": windows exist")
					assert(
						equip.x + equip.w <= vw and equip.y + equip.h <= vh,
						label .. ": the window is inside the screen"
					)
					local r = L.portraitRect(vw, vh, 0.6, 250, 96, grid, equip, nil)
					assert(r ~= nil, label .. ": the portrait still fits beside grid and window")
					assert(r.w >= L.PORTRAIT_MIN_W and r.h >= L.PORTRAIT_MIN_H, label .. ": no sliver")
					assert(apart(r, grid) and apart(r, equip), label .. ": clear of both windows")
					assert(
						r.x >= MARGIN
							and r.y >= MARGIN
							and r.x + r.w <= vw - MARGIN
							and r.y + r.h <= vh - MARGIN,
						label .. ": inside the screen"
					)
				end
			end
			-- Graceful degradation: on a screen too narrow for grid + window + portrait the portrait shrinks,
			-- moves to a band or is hidden (nil), but never overlaps a window or leaves the screen.
			for _, vw in ipairs({ 1000, 900, 800, 700 }) do
				local vh = 720
				local grid, equip = windows(s, vw, vh, true, false, true)
				local r = L.portraitRect(vw, vh, 0.6, 250, 96, grid, equip, nil)
				if r ~= nil then
					assert(apart(r, grid) and apart(r, equip), vw .. ": no overlap when it fits")
					assert(r.x >= MARGIN and r.x + r.w <= vw - MARGIN, vw .. ": inside horizontally")
					assert(r.y >= MARGIN and r.y + r.h <= vh - MARGIN, vw .. ": inside vertically")
					assert(r.w >= L.PORTRAIT_MIN_W and r.h >= L.PORTRAIT_MIN_H, vw .. ": no sliver")
				end
			end
		end,
	},
	{
		name = "portrait placement: loot open at 1920 stays right of the loot window or left of it",
		run = function(s)
			local L = s.layout
			local grid, equip, loot = windows(s, 1920, 1080, true, true)
			local r = L.portraitRect(1920, 1080, 0.6, 250, 96, grid, equip, loot)
			assert(r ~= nil and loot ~= nil, "fits")
			assert(r.x >= loot.x + loot.w + GAP or r.x + r.w + GAP <= loot.x, "beside the loot window")
		end,
	},
	{
		name = "portrait placement: a tight screen takes the largest fitting candidate (no sliver) or hides",
		run = function(s)
			local L = s.layout
			-- 1280x720, grid + REAL loot window (613 x 423): the right side leaves 58 px (a sliver, rejected by
			-- the minimum width), the left side is blocked by the grid. The larger of the two equal bands
			-- (above and below, 125.5 px tall) wins, the earlier one: the band ABOVE the windows.
			local grid, equip, loot = windows(s, 1280, 720, true, true)
			assert(loot ~= nil and loot.w == 613 and loot.h == 423, "real loot size")
			local r = L.portraitRect(1280, 720, 0.6, 250, 96, grid, equip, loot)
			assert(r ~= nil, "fits in the band")
			assert(math.abs(r.h - 125.5) < 1e-6 and math.abs(r.w - 75.3) < 1e-6, "band size 75.3 x 125.5")
			assert(math.abs(r.y - 8) < 1e-9, "top of the band, 8 px margin")
			assert(r.y + r.h + GAP <= (grid :: any).y and r.y + r.h + GAP <= loot.y, "above both windows")
			assert(r.w >= L.PORTRAIT_MIN_W, "no sliver")
			-- 1366x768 with the loot window open has room right of it.
			local g2, e2, l2 = windows(s, 1366, 768, true, true)
			local r2 = L.portraitRect(1366, 768, 0.6, 250, 96, g2, e2, l2)
			assert(
				r2 ~= nil and r2.x >= (l2 :: any).x + (l2 :: any).w + GAP and r2.w >= 64,
				"right of the loot window"
			)
			-- A shrunk screen sliver on the right is dropped for a bigger band.
			local sliver =
				L.portraitRect(1280, 720, 0.6, 250, 96, nil, nil, { x = 600, y = 150, w = 613, h = 423 })
			assert(sliver ~= nil and sliver.w >= 64, "no portrait narrower than the minimum width")
			-- A taller grid leaves no band: the portrait is hidden instead of overlapping.
			local tall = { x = 16, y = 20, w = 557, h = 680 }
			local wide = { x = 589, y = 20, w = 620, h = 680 }
			assert(L.portraitRect(1280, 720, 0.6, 250, 96, tall, nil, wide) == nil, "hidden when no room")
		end,
	},
	{
		name = "portrait placement: invalid input returns nil",
		run = function(s)
			local L = s.layout
			local grid = { x = 16, y = 100, w = 400, h = 300 }
			local nan = 0 / 0
			assert(L.portraitRect(nan, 720, 0.6, 250, 96, grid, nil, nil) == nil, "NaN width")
			assert(L.portraitRect(1280, math.huge, 0.6, 250, 96, grid, nil, nil) == nil, "inf height")
			assert(L.portraitRect(1280, 720, 0, 250, 96, grid, nil, nil) == nil, "zero aspect")
			assert(L.portraitRect(1280, 720, 0.6, nan, 96, grid, nil, nil) == nil, "NaN preferred height")
			assert(L.portraitRect(1280, 720, 0.6, 250, -1, grid, nil, nil) == nil, "negative minimum")
			assert(L.portraitRect(0, 0, 0.6, 250, 96, grid, nil, nil) == nil, "empty screen")
			assert(L.portraitRect("a", 720, 0.6, 250, 96, grid, nil, nil) == nil, "wrong type")
			assert(
				L.portraitRect(1280, 720, 0.6, 250, 96, { x = nan, y = 0, w = 1, h = 1 }, nil, nil) == nil,
				"NaN rect"
			)
			assert(L.portraitRect(1280, 720, 0.6, 250, 96, "grid", nil, nil) == nil, "rect not a table")
			assert(
				L.portraitRect(1280, 720, 0.6, 250, 96, nil, nil, { x = 0, y = 0, w = -1, h = 5 }) == nil,
				"negative size"
			)
			assert(L.portraitRect(1280, 720, 0.6, 250, 96, nil, nil, nil) == nil, "no obstacle")
		end,
	},
	{
		name = "portrait source: no per-frame work, no drag detector, no WorldModel, no asset ids",
		run = function(s)
			local text = s.read(PORTRAIT)
			for _, bad in ipairs({
				"RunService",
				"Heartbeat",
				"RenderStepped",
				"Stepped",
				"UIDragDetector",
				"WorldModel",
				"rbxassetid",
				"FireServer",
				"OnClientEvent",
				"SetAsync",
				"\r",
				"Level",
				"XP",
			}) do
				assert(not has(text, bad), "forbidden text in the portrait module: " .. bad)
			end
			assert(
				string.find(text, "Color3%.fromRGB%(%s*[%d%-%.]") == nil,
				"colours come from UiTheme.palette"
			)
			assert(has(text, "UiTheme.palette") and has(text, "kit.panel("), "palette and UiKit panel")
			assert(not has(text, 'Instance.new("ScreenGui")'), "creates no ScreenGui")
			for name in string.gmatch(text, 'Instance%.new%("(%w+)"') do
				assert(
					name == "ViewportFrame"
						or name == "Camera"
						or name == "TextLabel"
						or name == "UICorner"
						or name == "Folder",
					"class not expected: " .. name
				)
			end
		end,
	},
	{
		name = "portrait held gear retains only inert visual parts of the actual Tool",
		run = function(s)
			local text = s.read(PORTRAIT)
			local first =
				assert(string.find(text, "local function keepHeldVisual", 1, true), "visual extraction")
			local finish =
				assert(string.find(text, "local function sanitisedClone", first, true), "clone boundary")
			local keep = s.loadVisual(string.sub(text, first, finish - 1) .. "\nreturn keepHeldVisual")
			local new = s.roblox.Instance.new
			local host = new("Folder")
			local avatar = new("Model")
			avatar.Name = "PreviewAvatar"
			avatar.Parent = host
			local tool = new("Tool")
			tool:SetAttribute("ItemId", "IronSword")
			tool.Parent = avatar
			local handle = new("Part")
			handle.Parent = tool
			local decoration = new("SpecialMesh")
			decoration.Parent = handle
			local scriptInstance = new("Script")
			scriptInstance.Parent = handle
			local prompt = new("ProximityPrompt")
			prompt.Parent = handle
			keep(avatar)
			local holder = assert(avatar:FindFirstChild("HeldPreviewVisual"), "visual holder")
			assert(handle.Parent == holder and decoration.Parent == handle, "preserve the existing mesh")
			assert(
				not handle.CanCollide and not handle.CanTouch and not handle.CanQuery,
				"no physical interaction"
			)
			assert(
				scriptInstance.Parent == nil and prompt.Parent == nil,
				"exclude executable and interactive children"
			)
			tool:Destroy()
			assert(handle.Parent == holder, "held look survives removal of the cloned Tool")
			avatar:Destroy()
			assert(host:FindFirstChild("PreviewAvatar") == nil, "destroy preview subtree")
			host:Destroy()
		end,
	},
	{
		name = "portrait source: debounced rebuild with cancel token and the full trigger set",
		run = function(s)
			local text = s.read(PORTRAIT)
			assert(has(text, "task.delay(REBUILD_DELAY") and has(text, "0.3"), "task.delay debounce")
			assert(has(text, "rebuildToken") and has(text, "token == rebuildToken"), "cancel token")
			assert(has(text, "player.CharacterAppearanceLoaded"), "CharacterAppearanceLoaded")
			assert(
				has(text, "player.CharacterAdded") and has(text, "player.CharacterRemoving"),
				"character lifecycle"
			)
			for _, name in ipairs({
				"RaceId",
				"EldoriaCustomBody",
				"EldoriaVisualStatus",
				"EldoriaAppearanceRev",
			}) do
				assert(has(text, '"' .. name .. '"'), "watches attribute " .. name)
			end
			assert(
				has(text, '"EldoriaArmor"')
					and has(text, "character.ChildAdded")
					and has(text, "character.ChildRemoved"),
				"armor folder"
			)
			assert(has(text, ':IsA("Folder")'), "armor filter checks the Folder class")
			assert(has(text, "connection:Disconnect()"), "connections are disconnected")
			assert(
				has(text, "unhookCharacter()") and has(text, "function controller.destroy"),
				"dropped on removal and destroy"
			)
			assert(has(text, "cancelRebuild()"), "hide and destroy cancel a pending rebuild")
			assert(has(text, "if not wanted then"), "no rebuild while hidden")
		end,
	},
	{
		name = "portrait source: visible placeholder on failure, ZIndex below the loot drag ghost",
		run = function(s)
			local text = s.read(PORTRAIT)
			assert(
				has(text, "Preview unavailable") and has(text, "placeholder.Visible = true"),
				"placeholder text on failure"
			)
			assert(
				has(text, "player:HasAppearanceLoaded()") and has(text, 'LOADING_TEXT = "Loading..."'),
				"half-loaded character shows a placeholder"
			)
			assert(not has(text, "character.HasAppearanceLoaded"), "HasAppearanceLoaded is a Player method")
			assert(
				has(text, "pcall(buildUnsafe)") and has(text, "pcall(refreshUnsafe)"),
				"build and refresh never throw"
			)
			local base = string.match(text, "PORTRAIT_Z = (%d+)")
			assert(
				base ~= nil and tonumber(base :: string) :: number + 10 < 100,
				"base ZIndex well below 100"
			)
			for z in string.gmatch(text, "ZIndex = (%d+)") do
				assert((tonumber(z) :: number) < 100, "literal ZIndex below 100")
			end
			assert(
				has(text, "frame.Active = false") and has(text, "viewport.Active = false"),
				"never takes input"
			)
		end,
	},
	{
		name = "portrait source: the sanitise class list equals the character sheet's (duplicated debt)",
		run = function(s)
			local sheet = s.read(SHEET)
			local first = string.find(sheet, "local function sanitisedClone", 1, true)
			local last = string.find(sheet, "return clone", first :: number, true)
			assert(first ~= nil and last ~= nil, "found the sheet's sanitisedClone")
			local sheetClasses: { [string]: boolean } = {}
			local sheetCount = 0
			for name in string.gmatch(string.sub(sheet, first :: number, last :: number), 'IsA%("(%w+)"%)') do
				if name ~= "BasePart" then
					sheetClasses[name] = true
					sheetCount += 1
				end
			end
			local text = s.read(PORTRAIT)
			local list = string.match(text, "SANITISE_CLASSES = {(.-)}")
			assert(list ~= nil, "found SANITISE_CLASSES")
			local portraitCount = 0
			for name in string.gmatch(list :: string, '"(%w+)"') do
				portraitCount += 1
				assert(sheetClasses[name], "sheet does not destroy: " .. name)
			end
			assert(portraitCount == sheetCount and portraitCount >= 6, "same number of classes")
			assert(
				has(text, 'descendant:IsA("BasePart")') and has(text, "descendant.Anchored = true"),
				"anchors parts"
			)
		end,
	},
	{
		name = "portrait wiring: grid creates it like the panels, rects from Position/Size, guards intact",
		run = function(s)
			local grid = s.read(GRID)
			assert(has(grid, "EldoriaAvatarPortrait") and has(grid, "pcall"), "guarded require")
			assert(
				has(grid, "UiLayout.portraitRect(")
					and has(grid, "portrait.setTarget(")
					and has(grid, "portrait.setActive("),
				"placement"
			)
			assert(has(grid, "lootPanel.rect()") and has(grid, "equipPanel.rect()"), "obstacle rects")
			assert(has(grid, "portrait.destroy()"), "destroyed with the grid")
			assert(has(grid, "pcall(syncPortraitUnsafe)"), "portrait sync cannot throw into the grid")
			assert(has(grid, 'gui:GetPropertyChangedSignal("AbsoluteSize")'), "re-places on gui size change")
			local first = string.find(grid, "local function gridScreenRect", 1, true)
			local last = string.find(grid, "local function syncPortrait", 1, true)
			assert(first ~= nil and last ~= nil, "found gridScreenRect")
			assert(
				not has(string.sub(grid, first :: number, last :: number), "AbsolutePosition"),
				"no stale AbsolutePosition"
			)
			assert(not has(grid, "RunService") and not has(grid, "UIDragDetector"), "grid guards stay")
			for _, path in ipairs({ LOOT, EQUIP }) do
				local text = s.read(path)
				local from = string.find(text, "function controller.rect()", 1, true)
				assert(from ~= nil, path .. ": rect accessor")
				local to = string.find(text, "\n\tend\n", from :: number, true)
				local body = string.sub(text, from :: number, to :: number)
				assert(not has(body, "AbsolutePosition"), path .. ": rect never reads AbsolutePosition")
			end
			local equip = s.read(EQUIP)
			assert(has(equip, "UiLayout.characterWindowLayout("), "one layout helper for size and cells")
			assert(
				not has(equip, "DOLL_W") and not has(equip, "PANEL_W") and not has(equip, "PANEL_H"),
				"no second width or height formula"
			)
			assert(not has(equip, "+ 2 * PAD"), "no hand-made padding sum")
			assert(
				has(equip, "layout.w") and has(equip, "layout.h") and not has(equip, "local panelW"),
				"build, place and rect share the layout size"
			)
			assert(
				not has(equip, "ViewportFrame") and not has(equip, "EldoriaAvatarPortrait"),
				"the panel only offers a host frame, it knows nothing of the portrait"
			)
			assert(
				has(equip, "function controller.figureHost()") and has(equip, "FigureHost"),
				"host accessor"
			)
			-- slice 3b: one setter, dock iff the panel is shown, undock before the panel is destroyed
			local portrait = s.read(PORTRAIT)
			assert(
				has(portrait, "function controller.setTarget(") and not has(portrait, "controller.setRect"),
				"one setter"
			)
			local refreshFrom = string.find(portrait, "local function refreshUnsafe", 1, true) :: number
			local early = string.find(portrait, "if nowWanted == wanted then", refreshFrom, true) :: number
			local reparent = string.find(portrait, "viewport.Parent = dockHost", refreshFrom, true) :: number
			local visible = string.find(portrait, "viewport.Visible = nowWanted", refreshFrom, true) :: number
			assert(reparent < early and visible < early, "reparent and visibility before the early return")
			assert(
				has(portrait, "viewport:Destroy()") and has(portrait, "placeholder:Destroy()"),
				"explicit destroy"
			)
			assert(
				has(grid, "equipPanel.figureHost()") and has(grid, "if equipPanel and equipRect then"),
				"dock iff shown"
			)
			local dp = string.find(grid, "portrait.destroy()", 1, true) :: number
			local de = string.find(grid, "equipPanel.destroy()", 1, true) :: number
			assert(dp < de, "portrait destroyed before the equipment panel")
			local se = string.find(grid, "local function syncEquip", 1, true) :: number
			local body = string.sub(grid, se, string.find(grid, "\n\tend\n", se, true) :: number)
			local pl = string.find(body, "equipPanel.place(rootFrame)", 1, true)
			local sp = string.find(body, "syncPortrait()", 1, true)
			assert(pl ~= nil and sp ~= nil and pl < sp, "syncEquip places the panel before syncPortrait()")
		end,
	},
}

return cases
