--!strict
-- Tests for UI slice U3: pure character-sheet/crafting helpers in UiLayout and source guards for
-- EldoriaCharacterSheet.luau and the EldoriaClient changes.
-- Subject: { layout, read = fs.readFile } (the UiKit subject also works).
type Case = { name: string, run: (any) -> () }

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

local function finiteNumber(x: any): boolean
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local MODULE_PATH = "src/client/EldoriaCharacterSheet.luau"
local CLIENT_PATH = "src/client/EldoriaClient.client.luau"

local cases: { Case } = {
	{
		name = "charsheet statLines: ordered honest rows, '--' for missing values",
		run = function(s)
			local fields = {
				health = 80,
				maxHealth = 100,
				race = "Elf of Silverwood",
				walkSpeed = 20,
				damageMult = 1.25,
				harvestBonus = 1,
				hunger = 75,
				thirst = 50.4,
				energy = 100,
			}
			local expected = {
				{ "Health", "80 / 100" },
				{ "Race", "Elf of Silverwood" },
				{ "Walk speed (base)", "20" },
				{ "Damage", "x1.25" },
				{ "Harvest bonus", "+1" },
				{ "Hunger", "75%" },
				{ "Thirst", "50%" },
				{ "Energy", "100%" },
			}
			-- Hardcore: all 8 rows. Normal: Hunger and Thirst rows are left out (6 rows, Energy last).
			local normalExpected = {}
			for _, e in ipairs(expected) do
				if e[1] ~= "Hunger" and e[1] ~= "Thirst" then
					table.insert(normalExpected, e)
				end
			end
			assert(#normalExpected == 6, "normal mode has 6 rows")
			for mode, want in
				pairs({ hardcore = expected, normal = normalExpected } :: { [string]: { { string } } })
			do
				local lines = s.layout.statLines(fields, mode == "hardcore")
				assert(#lines == #want, mode .. " row count")
				for i, e in ipairs(want) do
					assert(lines[i].label == e[1], mode .. " label " .. i .. ": " .. lines[i].label)
					assert(lines[i].value == e[2], mode .. " " .. e[1] .. " value: " .. lines[i].value)
				end
			end
		end,
	},
	{
		name = "charsheet statLines: nil, NaN, inf and wrong types never invent a value",
		run = function(s)
			local function allMissing(lines: any, survival: boolean)
				assert(#lines == (if survival then 8 else 6), "all rows kept")
				for _, line in ipairs(lines) do
					assert(line.value == "--", line.label .. " should be '--', got " .. line.value)
				end
			end
			local nan = 0 / 0
			for _, survival in ipairs({ true, false }) do
				allMissing(s.layout.statLines(nil, survival), survival)
				allMissing(s.layout.statLines({}, survival), survival)
				allMissing(s.layout.statLines("x", survival), survival)
				allMissing(
					s.layout.statLines({
						health = nan,
						maxHealth = nan,
						race = 5,
						walkSpeed = math.huge,
						damageMult = nan,
						harvestBonus = -math.huge,
						hunger = "50",
						thirst = nan,
						energy = {},
					}, survival),
					survival
				)
			end
			local halfHealth = s.layout.statLines({ health = 50 }, true)
			assert(halfHealth[1].value == "--", "health needs both values")
			local zeroMax = s.layout.statLines({ health = 5, maxHealth = 0 }, true)
			assert(zeroMax[1].value == "--", "max health 0 is not shown")
			local blank = s.layout.statLines({ race = "" }, true)
			assert(blank[2].value == "--", "empty race name")
		end,
	},
	{
		name = "charsheet sheetRect: clear of every HUD block, centred and clamped",
		run = function(s)
			local l = s.layout
			local function overlap(a: any, b: any): boolean
				return a.left < b.right and b.left < a.right and a.bottom < b.top and b.bottom < a.top
			end
			for _, survival in ipairs({ true, false }) do
				for _, view in ipairs({ { 1280, 720 }, { 1920, 1080 }, { 1280, 800 }, { 1600, 900 } }) do
					local vw, vh = view[1], view[2]
					local r = l.sheetRect(vw, vh, survival)
					assert(r.w > 0 and r.h > 0, "sheet has a size at " .. vw)
					assert(
						r.x >= 0 and r.y >= 0 and r.x + r.w <= vw and r.y + r.h <= vh,
						"inside view at " .. vw
					)
					assert(math.abs(r.x + r.w / 2 - vw / 2) < 1e-9, "horizontally centred at " .. vw)
					local sheet = { left = r.x, right = r.x + r.w, bottom = vh - r.y - r.h, top = vh - r.y }
					for _, touch in ipairs({ false, true }) do
						for _, n in ipairs({ 1, 6, 9 }) do
							for _, mana in ipairs({ false, true }) do
								for name, block in pairs(l.hud(vw, n, touch, survival, vh, mana).blocks) do
									assert(
										not overlap(sheet, block),
										"sheet overlaps " .. name .. " at " .. vw .. "x" .. vh
									)
								end
							end
						end
					end
				end
			end
			local full = l.sheetRect(1920, 1080, true)
			assert(full.w == l.SHEET_WIDTH and full.h == l.SHEET_HEIGHT, "full size on a large view")
			local fullNormal = l.sheetRect(1920, 1080, false)
			assert(
				fullNormal.y + fullNormal.h <= 1080 - l.hud(1920, 6, false, false, 1080).blocks.vitals.top,
				"normal sheet clears the vitals"
			)
		end,
	},
	{
		name = "charsheet sheetRect: the HUD stack of the full screen height, not of the shorter window view",
		run = function(s)
			local l = s.layout
			for _, survival in ipairs({ true, false }) do
				for screenH = 440, 520 do
					local viewH = screenH - l.TOP_BAR -- the sheet GUI starts below the top bar; the bottoms are equal
					local r = l.sheetRect(1280, viewH, survival, screenH)
					local sheet =
						{ left = r.x, right = r.x + r.w, bottom = viewH - r.y - r.h, top = viewH - r.y }
					for _, mana in ipairs({ false, true }) do
						for name, b in pairs(l.hud(1280, 6, false, survival, screenH, mana).blocks) do
							local apart = sheet.right <= b.left
								or b.right <= sheet.left
								or sheet.bottom >= b.top
							assert(apart, name .. " at " .. screenH)
						end
					end
					assert(r.y >= 0 and r.y + r.h <= viewH, "inside the view at " .. screenH)
				end
			end
		end,
	},
	{
		name = "charsheet sheetRect: small, zero and non-finite views stay finite and non-negative",
		run = function(s)
			local l = s.layout
			local small = l.sheetRect(320, 240, false)
			assert(small.w <= 320 - 2 * l.SHEET_MARGIN and small.h >= 0, "small view clamps")
			assert(small.y >= 0 and small.y + small.h <= 240, "small view stays inside")
			for _, bad in ipairs({ 0, -10, 0 / 0, math.huge, -math.huge }) do
				for _, r in ipairs({
					l.sheetRect(bad, 720, true),
					l.sheetRect(1280, bad, false),
					l.sheetRect(bad, bad, true),
				}) do
					assert(
						finiteNumber(r.x) and finiteNumber(r.y) and finiteNumber(r.w) and finiteNumber(r.h),
						"finite rect for " .. tostring(bad)
					)
					assert(
						r.w >= 0 and r.h >= 0 and r.x >= 0 and r.y >= 0,
						"non-negative for " .. tostring(bad)
					)
				end
			end
			assert(l.sheetRect("x" :: any, nil :: any, false).w == 0, "wrong types give an empty rect")
		end,
	},
	{
		name = "charsheet viewportCameraDistance: finite and positive for all inputs, grows with size",
		run = function(s)
			local l = s.layout
			local bad: { any } = { 0 / 0, math.huge, -math.huge, 0, -5, "x", false }
			for _, a in ipairs(bad) do
				for _, b in ipairs(bad) do
					for _, f in ipairs(bad) do
						local d = l.viewportCameraDistance(a, b, f)
						assert(finiteNumber(d) and d > 0, "finite positive distance")
					end
				end
			end
			assert(finiteNumber(l.viewportCameraDistance(nil, nil, nil)), "all nil")
			assert(
				l.viewportCameraDistance(4, 6, 35) < l.viewportCameraDistance(8, 12, 35),
				"bigger is farther"
			)
			assert(
				l.viewportCameraDistance(4, 6, 20) > l.viewportCameraDistance(4, 6, 60),
				"narrow fov is farther"
			)
			assert(finiteNumber(l.viewportCameraDistance(4, 6, 0)), "fov 0 is clamped")
			assert(finiteNumber(l.viewportCameraDistance(4, 6, 1000)), "huge fov is clamped")
		end,
	},
	{
		name = "charsheet recipeOrder: sorted by display name, nil and empty safe",
		run = function(s)
			local l = s.layout
			local recipes = { Zed = {}, Alpha = {}, Beta = {}, Gamma = {} }
			local names: { [string]: string } = { Zed = "Apple", Alpha = "Zebra", Beta = "Mango" }
			local order = l.recipeOrder(recipes, function(id: string): string?
				return names[id]
			end)
			assert(
				table.concat(order, ",") == "Zed,Gamma,Beta,Alpha",
				"name order, id fallback: " .. table.concat(order, ",")
			)
			local same = l.recipeOrder({ B = {}, A = {} }, function()
				return "Same"
			end)
			assert(same[1] == "A" and same[2] == "B", "ties by id")
			assert(#l.recipeOrder(nil, nil) == 0, "nil recipes")
			assert(#l.recipeOrder({}, nil) == 0, "empty recipes")
			assert(#l.recipeOrder("x", nil) == 0, "non-table recipes")
			local withNan = l.recipeOrder({ A = {}, B = {} }, function()
				return 0 / 0
			end)
			assert(#withNan == 2 and withNan[1] == "A", "non-string names fall back to the id")
			local throwing = l.recipeOrder({ A = {}, B = {} }, function()
				error("boom")
			end)
			assert(#throwing == 2, "a throwing nameOf is tolerated")
			local mixed = l.recipeOrder({ A = {}, [1] = {} }, nil)
			assert(#mixed == 1 and mixed[1] == "A", "non-string keys are ignored")
		end,
	},
	{
		name = "charsheet recipeLock: hub-only without a settlement, else the needed level until it is reached",
		run = function(s)
			local lock = s.layout.recipeLock
			local open, gated = { Ingredients = {} }, { workbenchLevel = 2, Ingredients = {} }
			assert(lock(open, nil, false) == nil and lock(open, nil, true) == nil, "ungated")
			local key, level = lock(gated, 3, false)
			assert(key == "craft.hub_only" and level == 2, "realm")
			for _, unknown in ipairs({ 1, "2", 0 / 0 } :: { any }) do
				local needsKey, needsLevel = lock(gated, unknown, true)
				assert(needsKey == "craft.needs_level" and needsLevel == 2, "too low or unreadable")
			end
			assert(lock(gated, nil, true) == "craft.needs_level", "not known yet")
			assert(lock(gated, 2, true) == nil and lock(gated, 3, true) == nil, "reached")
			assert(lock(nil, 1, true) == nil, "no recipe")
			local sheet = s.read("src/client/EldoriaCharacterSheet.luau")
			assert(
				string.find(
					sheet,
					"lock == nil and UiLayout.canCraft(recipe, inventory) and onCraft",
					1,
					true
				),
				"a locked recipe sends nothing"
			)
		end,
	},
	{
		name = "charsheet canCraft: needs every ingredient, nil/NaN/empty safe",
		run = function(s)
			local l = s.layout
			local recipe = { Ingredients = { Stone = 3, Wood = 2 } }
			assert(l.canCraft(recipe, { Stone = 3, Wood = 2 }), "exact counts")
			assert(l.canCraft(recipe, { Stone = 9, Wood = 9, Other = 1 }), "more than enough")
			assert(not l.canCraft(recipe, { Stone = 3, Wood = 1 }), "one short")
			assert(not l.canCraft(recipe, { Stone = 3 }), "missing ingredient")
			assert(not l.canCraft(recipe, {}), "empty inventory")
			assert(not l.canCraft(recipe, nil), "nil counts")
			assert(not l.canCraft(recipe, "x"), "non-table counts")
			assert(not l.canCraft(recipe, { Stone = 0 / 0, Wood = 2 }), "NaN owned")
			assert(not l.canCraft(recipe, { Stone = "3", Wood = 2 }), "string owned")
			assert(
				not l.canCraft(recipe, { Stone = math.huge, Wood = 2 }),
				"infinite owned is not a valid count"
			)
			assert(not l.canCraft(nil, { Stone = 3 }), "nil recipe")
			assert(not l.canCraft({}, { Stone = 3 }), "no Ingredients")
			assert(not l.canCraft({ Ingredients = {} }, { Stone = 3 }), "empty Ingredients never craft")
			assert(not l.canCraft({ Ingredients = { Stone = 0 / 0 } }, { Stone = 3 }), "NaN need")
			assert(not l.canCraft({ Ingredients = { Stone = 0 } }, { Stone = 3 }), "zero need")
			assert(not l.canCraft({ Ingredients = { Stone = -1 } }, { Stone = 3 }), "negative need")
		end,
	},
	{
		name = "charsheet source guards: the module draws only, no per-frame work, no remotes",
		run = function(s)
			local text = s.read(MODULE_PATH)
			assert(not has(text, "RunService"), "no RunService")
			assert(not has(text, "RenderStepped") and not has(text, "Heartbeat"), "no per-frame events")
			assert(not has(text, "Stepped"), "no Stepped")
			assert(
				not has(text, "FireServer") and not has(text, "InvokeServer"),
				"no remote calls in the module"
			)
			assert(not has(text, "Remotes"), "the module does not touch Remotes")
			assert(not has(text, "RemoteEvent"), "creates no remotes")
			assert(not has(text, "rbxassetid"), "no asset ids")
			assert(not has(text, "DataStore"), "no persistence")
			assert(not has(text, 'Instance.new("ScreenGui")'), "creates no ScreenGui")
			assert(has(text, "onCraft"), "the craft intent comes in through options")
			assert(has(text, 'EldoriaInput.on("character", toggleSheet)'), "opens on K (InputMapCases)")
			assert(not has(text, "KeyCode." .. "L"), "never the L key (quests)")
			assert(not has(text, "InputBegan"), "typing and the Roblox menu are the business of EldoriaInput")
			assert(has(text, "LuaSourceContainer"), "destroys scripts in the clone")
			assert(has(text, "Archivable"), "sets Archivable for the clone")
			for _, word in ipairs({
				'"Tool"',
				'"Animator"',
				'"ForceField"',
				'"BillboardGui"',
				'"Sound"',
				"Anchored = true",
			}) do
				assert(has(text, word), "sanitising covers " .. word)
			end
			assert(has(text, "CharacterAppearanceLoaded"), "rebuilds on appearance load")
			assert(has(text, "CharacterRemoving"), "closes when the character goes away")
			for _, attribute in ipairs({ "RaceId", "EldoriaCustomBody", "EldoriaVisualStatus" }) do
				assert(has(text, attribute), "watches " .. attribute)
			end
			assert(has(text, "Disconnect()"), "connections are dropped")
			assert(has(text, "viewportCameraDistance"), "uses the pure camera helper")
			assert(has(text, "UiLayout.sheetRect"), "uses the pure sheet rect")
			assert(has(text, "UiLayout.statLines"), "stats come from the pure helper")
			assert(has(text, "WalkSpeedMult"), "base speed from RaceData")
			assert(has(text, "SURVIVAL_STATS"), "survival names from the adapter")
			assert(not has(text, "Level") and not has(text, "XP"), "no fake progression rows")
			assert(
				not has(string.lower(text), "armor") and not has(string.lower(text), "armour"),
				"no armour"
			)
		end,
	},
	{
		name = "charsheet source guards: EldoriaClient keeps its synchronous paths and loads the kit safely",
		run = function(s)
			local text = s.read(CLIENT_PATH)
			local module = s.read(MODULE_PATH)
			for name: string, source: string in pairs({ client = text, module = module }) do
				assert(not has(source, "rbxassetid"), name .. ": no asset ids")
				assert(has(source, "ZIndexBehavior.Sibling") or name == "module", name .. ": Sibling z-order")
			end
			local _, guis = string.gsub(text, 'Instance%.new%("ScreenGui"%)', "")
			assert(guis == 1, "EldoriaClient keeps exactly one ScreenGui")
			local _, remotesMade = string.gsub(text, 'Instance%.new%("RemoteEvent"%)', "")
			assert(remotesMade == 0, "EldoriaClient creates no remotes")
			assert(has(text, 'WaitForChild("UiKit", 10)'), "UiKit via WaitForChild with timeout")
			assert(
				has(text, 'WaitForChild("EldoriaCharacterSheet", 10)'),
				"module via WaitForChild with timeout"
			)
			assert(has(text, "pcall("), "kit load wrapped in pcall")
			assert(has(text, "kitFailed"), "has the fallback flag")
			assert(has(text, "task.spawn("), "kit loads asynchronously")
			-- Everything synchronous (listeners, buttons, keys) is registered before the async kit load.
			local spawnAt = string.find(text, "task.spawn(", 1, true)
			for _, needle in ipairs({
				"Remotes.Notify.OnClientEvent:Connect(",
				"Remotes.SyncInventory.OnClientEvent:Connect(",
				'EldoriaInput.on("inventory"',
				'EldoriaInput.on("crafting"',
				'makeToggleButton("Inventory [B]"',
				'makeToggleButton("Crafting [C]"',
			}) do
				local at = string.find(text, needle, 1, true)
				assert(at and spawnAt and at < spawnAt, needle .. " runs before the async kit load")
			end
			assert(
				not has(text, 'makeToggleButton("Character'),
				"no third toggle button (it would overlap the hotbar)"
			)
			assert(not has(text, 'EldoriaInput.on("character"'), "K is owned by the module")
			assert(not has(text, "Enum.KeyCode.E "), "E belongs to the world prompts")
			assert(has(text, "Remotes.UseItemRequest:FireServer(itemId)"), "inventory click intent unchanged")
			local _, crafts = string.gsub(text, "Remotes%.CraftRequest:FireServer%(recipeId%)", "")
			assert(crafts == 2, "the old and the new panel fire the same craft remote, got " .. crafts)
			assert(has(text, "invPanel"), "the B inventory panel is still the old one")
		end,
	},
}

return cases
